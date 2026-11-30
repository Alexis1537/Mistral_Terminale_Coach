import Foundation
import Vision

let MISTRAL_OCR_MODEL = "mistral-ocr-latest"
let VOXTRAL_TTS_MODEL = "voxtral-mini-tts-3-0"

enum OCRService {
    static func extract(data: Data, mode: String, apiKey: String?) async -> String {
        let useMistral = (mode == "mistral") || (mode == "auto" && apiKey.map { !$0.isEmpty } ?? false)
        if useMistral, let key = apiKey, !key.isEmpty {
            do {
                let texte = try await APIMode.client(apiKey: key, model: MISTRAL_OCR_MODEL).ocrDocument(data: data)
                if !texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return texte
                }
            } catch {
                // repli sur Vision (on-device)
            }
        }
        return ocrVision(data)
    }

    static func mimeTypeOf(_ data: Data) -> String {
        let bytes = [UInt8](data.prefix(8))
        if bytes.count >= 4 && bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46 {
            return "application/pdf"
        }
        if bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
            return "image/jpeg"
        }
        if bytes.count >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 {
            return "image/png"
        }
        return "image/jpeg"
    }

    static func ocrVision(_ data: Data) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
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
