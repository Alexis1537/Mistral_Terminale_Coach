import Foundation
import Vision
import PDFKit
import ImageIO

let MISTRAL_OCR_MODEL = "mistral-ocr-latest"
let VOXTRAL_TTS_MODEL = "voxtral-mini-tts-3-0"

enum OCREngineUsed: String, Equatable {
    case mistralHybrid = "Mistral OCR + Vision"
    case mistralOCR = "Mistral OCR"
    case visionFallback = "Vision (local)"
}

struct MultiPageOCRResult: Equatable {
    let documentText: String
    let teacherAnnotations: String
    let pageCount: Int
    let engine: OCREngineUsed
    let warning: String?

    var hasContent: Bool {
        !documentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !teacherAnnotations.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Texte structuré envoyé au Coach (copie complète + annotations manuscrites du professeur).
    var combinedForCoach: String {
        let corps = documentText.trimmingCharacters(in: .whitespacesAndNewlines)
        let annotations = teacherAnnotations.trimmingCharacters(in: .whitespacesAndNewlines)
        if annotations.isEmpty {
            return corps
        }
        if corps.isEmpty {
            return "[Annotations manuscrites du professeur]\n\(annotations)"
        }
        return """
        [Texte extrait des \(pageCount) page\(pageCount > 1 ? "s" : "")]
        \(corps)

        [Annotations manuscrites et corrections du professeur déchiffrées sur les pages]
        \(annotations)
        """
    }
}

enum OCRService {
    /// Extraction simple (1 fichier image ou PDF) — rétrocompatible avec les appelants existants.
    /// Normalise automatiquement les photos iPhone (HEIC/EXIF) avant l'envoi à Mistral OCR.
    static func extract(data: Data, mode: String, apiKey: String?) async -> String {
        if let packaged = DocumentPackager.packageRawItems([(label: "Page 1", data: data)]) {
            let res = await extractDocument(
                packaged,
                mode: mode,
                apiKey: apiKey,
                analyzeHandwriting: false
            )
            if res.hasContent {
                return res.documentText
            }
        }
        // Dernier recours si les octets bruts n'ont pas pu être normalisés (ex. données synthétiques en test).
        let useMistral = shouldUseMistral(mode: mode, apiKey: apiKey)
        if useMistral {
            do {
                let texte = try await APIMode.client(apiKey: apiKey, model: MISTRAL_OCR_MODEL).ocrDocument(data: data)
                if !texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return texte
                }
            } catch {
                // repli sur Vision (on-device)
            }
        }
        return ocrVision(data)
    }

    /// Pipeline complet pour un document multi-pages assemblé en PDF unique :
    /// 1. Mistral OCR (`mistral-ocr-latest`) sur le PDF multi-pages ;
    /// 2. Passe Vision Mistral (`decipherMarkedHomework`) pour déchiffrer l'écriture manuscrite
    ///    du professeur (marges, interlignes, accolades) et ancrer chaque remarque au passage visé ;
    /// 3. Repli transparent sur Vision on-device (page par page) si hors ligne ou sans clé API.
    static func extractDocument(
        _ document: PackagedDocument,
        mode: String,
        apiKey: String?,
        visionModel: String = "mistral-large-4-0",
        analyzeHandwriting: Bool = true,
        onProgress: (@Sendable (String) async -> Void)? = nil
    ) async -> MultiPageOCRResult {
        let pageLabel = "\(document.pageCount) page\(document.pageCount > 1 ? "s" : "")"
        let useMistral = shouldUseMistral(mode: mode, apiKey: apiKey)
        var fallbackWarning: String?

        if useMistral {
            await onProgress?("Lecture par Mistral OCR (\(pageLabel))…")
            let ocrClient = APIMode.client(apiKey: apiKey, model: MISTRAL_OCR_MODEL)
            do {
                let texte = try await ocrClient.ocrDocument(data: document.pdfData)
                let cleanedText = texte.trimmingCharacters(in: .whitespacesAndNewlines)

                var annotations = ""
                var visionWarning: String?
                if analyzeHandwriting && !document.pages.isEmpty {
                    await onProgress?("Déchiffrage des annotations manuscrites du professeur…")
                    let visionClient = APIMode.client(apiKey: apiKey, model: visionModel)
                    let inputs = DocumentPackager.visionPageInputs(from: document)
                    let visionOut = await runVisionHandwritingBatches(
                        client: visionClient,
                        pageInputs: inputs,
                        ocrDraft: cleanedText
                    )
                    annotations = visionOut.text
                    visionWarning = visionOut.warning
                }

                if !cleanedText.isEmpty || !annotations.isEmpty {
                    let engine: OCREngineUsed = annotations.isEmpty ? .mistralOCR : .mistralHybrid
                    return MultiPageOCRResult(
                        documentText: cleanedText,
                        teacherAnnotations: annotations,
                        pageCount: document.pageCount,
                        engine: engine,
                        warning: visionWarning
                    )
                }
                fallbackWarning = "Mistral OCR n'a retourné aucun texte — repli sur Vision local."
            } catch {
                fallbackWarning = "Mistral OCR indisponible (\(error.localizedDescription)) — repli sur Vision local."
            }
        } else if mode != "vision" {
            fallbackWarning = "Aucune clé API Mistral enregistrée — lecture locale (Vision), l'écriture manuscrite sera moins précise."
        }

        await onProgress?("Lecture locale (\(pageLabel))…")
        let visionText = ocrVisionPages(document.pages)
        return MultiPageOCRResult(
            documentText: visionText,
            teacherAnnotations: "",
            pageCount: document.pageCount,
            engine: .visionFallback,
            warning: fallbackWarning
        )
    }

    private static func shouldUseMistral(mode: String, apiKey: String?) -> Bool {
        guard mode != "vision" else { return false }
        if APIMode.override != nil { return true }
        let hasKey = apiKey.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
        return (mode == "mistral" || mode == "auto") && hasKey
    }

    private static func runVisionHandwritingBatches(
        client: CoachAPI,
        pageInputs: [(fullJPEG: Data, leftMarginJPEG: Data?)],
        ocrDraft: String
    ) async -> (text: String, warning: String?) {
        // 3 pages par lot (chacune accompagnée de son zoom marge gauche contrasté → max 6 images/appel).
        let batchSize = 3
        var parts: [String] = []
        var firstError: String?
        var offset = 0
        while offset < pageInputs.count {
            let end = min(offset + batchSize, pageInputs.count)
            var batchImages: [Data] = []
            for item in pageInputs[offset..<end] {
                batchImages.append(item.fullJPEG)
                if let margin = item.leftMarginJPEG {
                    batchImages.append(margin)
                }
            }
            do {
                let res = try await client.decipherMarkedHomework(
                    pageJPEGs: batchImages,
                    ocrDraft: ocrDraft,
                    startingPage: offset + 1
                ).trimmingCharacters(in: .whitespacesAndNewlines)
                if !res.isEmpty {
                    parts.append(res)
                }
            } catch {
                if firstError == nil {
                    firstError = "Lecture Vision des marges indisponible (\(error.localizedDescription)) — seul le texte OCR a été transmis."
                }
            }
            offset = end
        }
        return (parts.joined(separator: "\n\n"), parts.isEmpty ? firstError : nil)
    }

    static func mimeTypeOf(_ data: Data) -> String {
        let bytes = [UInt8](data.prefix(12))
        if bytes.count >= 4 && bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46 {
            return "application/pdf"
        }
        if bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
            return "image/jpeg"
        }
        if bytes.count >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 {
            return "image/png"
        }
        if bytes.count >= 12 && bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70 {
            let brand = String(bytes: bytes[8..<12], encoding: .ascii) ?? ""
            if brand == "avif" || brand == "avis" { return "image/avif" }
            if brand.hasPrefix("hei") || brand.hasPrefix("mif") { return "image/heic" }
        }
        return "image/jpeg"
    }

    static func ocrVisionPages(_ pages: [PackagedPage]) -> String {
        var sections: [String] = []
        for (idx, page) in pages.enumerated() {
            let t = ocrVisionSingleImage(page.jpegData).trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty {
                if pages.count == 1 {
                    sections.append(t)
                } else {
                    sections.append("### Page \(idx + 1)\n\(t)")
                }
            }
        }
        return sections.joined(separator: "\n\n---\n\n")
    }

    static func ocrVision(_ data: Data) -> String {
        if DocumentPackager.isPDF(data) {
            let pages = DocumentPackager.extractPages(from: data, label: "Page")
            return ocrVisionPages(pages)
        }
        return ocrVisionSingleImage(data)
    }

    private static func ocrVisionSingleImage(_ data: Data) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return ""
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2200
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return ""
        }
        var texte = ""
        let request = VNRecognizeTextRequest { req, _ in
            let observations = req.results as? [VNRecognizedTextObservation] ?? []
            texte = observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["fr-FR", "en-US"]
        request.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: cgImage).perform([request])
        return texte
    }
}
