import Foundation
import Vision
import PDFKit
import ImageIO
import OSLog

private let ocrPerfLog = Logger(subsystem: "com.alexisarmstrong.coachhlp", category: "CoachPerf")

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
    var detectedGrade: Double? = nil
    var detectedGradeRaw: String? = nil
    var detectedGradeLocation: String? = nil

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

/// Zooms « large » (tiers supérieur) + zooms naturels des coins + départage combiné pour une page candidate (#89 / #90).
private struct PerPageGradeCrops {
    let pageNumber: Int
    let crops: [(label: String, jpeg: Data)]
    let cornerCrops: [(label: String, jpeg: Data)]
    let tieBreakerCrops: [(label: String, jpeg: Data)]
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
        skipGradeDetection: Bool = false,
        onProgress: (@Sendable (String) async -> Void)? = nil
    ) async -> MultiPageOCRResult {
        let pageLabel = "\(document.pageCount) page\(document.pageCount > 1 ? "s" : "")"
        let useMistral = shouldUseMistral(mode: mode, apiKey: apiKey)
        var fallbackWarning: String?

        if useMistral {
            await onProgress?("Lecture Mistral OCR (\(pageLabel))…")
            let ocrClient = APIMode.client(apiKey: apiKey, model: MISTRAL_OCR_MODEL)
            let visionClient = APIMode.client(apiKey: apiKey, model: visionModel)
            let shouldRunVision = analyzeHandwriting && !document.pages.isEmpty

            // 1. Prépare les images Vision & zooms marge en tâche de fond pendant l'appel Mistral OCR
            // (0 ms d'attente CPU supplémentaire quand l'OCR revient — #80).
            let visionPrepTask: Task<[(fullJPEG: Data, leftMarginJPEG: Data?, topHeaderJPEG: Data?)], Never>? = shouldRunVision
                ? Task.detached(priority: .userInitiated) {
                    DocumentPackager.visionPageInputs(from: document)
                }
                : nil

            // Exécute Mistral OCR (PDF compact 1650 px, ~2–3 s) afin de disposer du texte exact
            // de chaque page pour ancrer la passe Vision et repérer la vraie Page 1 même si les photos sont dans le désordre.
            let tPipelineStart = Date()
            let tOCRStart = Date()
            let ocrResult: Result<String, Error>
            do {
                let texte = try await ocrClient.ocrDocument(data: document.pdfData)
                ocrResult = .success(texte.trimmingCharacters(in: .whitespacesAndNewlines))
            } catch {
                ocrResult = .failure(error)
            }
            let ocrMs = Int(Date().timeIntervalSince(tOCRStart) * 1000)

            // 2. Exécute ensuite EN PARALLÈLE avec Mistral Large 4 (`reasoning_effort: "low"`) :
            // - le déchiffrage Vision page par page pour les marges,
            // - le lecteur dédié haute résolution (priorité à la vraie Page 1 d'abord pour éviter la congestion 6-appels) (#84 / #86 / #88).
            let visionOut: (text: String, warning: String?, gradeReading: DetectedGradeReading?)
            if shouldRunVision, let visionPrepTask {
                await onProgress?("Déchiffrage des annotations et de la note du professeur (\(pageLabel))…")
                let tVisionStart = Date()
                let pageInputs = await visionPrepTask.value
                let pageDrafts: [String]
                switch ocrResult {
                case .success(let cleanedText):
                    pageDrafts = Self.splitOCRPages(cleanedText, expectedCount: document.pages.count)
                case .failure:
                    pageDrafts = document.pages.map { ocrVisionSingleImage($0.jpegData).trimmingCharacters(in: .whitespacesAndNewlines) }
                }
                let candidateIndices = skipGradeDetection
                    ? []
                    : DocumentPackager.gradeCandidatePageIndices(for: document, pageDrafts: pageDrafts, limit: 4)
                let perPageGradeCrops: [PerPageGradeCrops] = await Task.detached(priority: .userInitiated) {
                    candidateIndices.map { idx in
                        PerPageGradeCrops(
                            pageNumber: idx + 1,
                            crops: DocumentPackager.gradeBoxCropsForSinglePage(document.pages[idx], pageNumber: idx + 1),
                            cornerCrops: DocumentPackager.gradeCornerCropsForSinglePage(document.pages[idx], pageNumber: idx + 1),
                            tieBreakerCrops: DocumentPackager.gradeTieBreakerCropsForSinglePage(document.pages[idx], pageNumber: idx + 1)
                        )
                    }
                }.value
                let perPageCrops = perPageGradeCrops.map { (pageNumber: $0.pageNumber, crops: $0.crops) }
                let perPageCornerCrops = perPageGradeCrops.map { (pageNumber: $0.pageNumber, crops: $0.cornerCrops) }
                let perPageTieBreakerCrops = perPageGradeCrops.map { (pageNumber: $0.pageNumber, crops: $0.tieBreakerCrops) }
                async let marginTimed: ((text: String, warning: String?), Int) = {
                    let t0 = Date()
                    let res = await runVisionHandwritingParallel(
                        client: visionClient,
                        pageInputs: pageInputs,
                        pageDrafts: pageDrafts
                    )
                    return (res, Int(Date().timeIntervalSince(t0) * 1000))
                }()
                async let gradeTimed: (DetectedGradeReading?, Int) = {
                    if skipGradeDetection { return (nil, 0) }
                    let t0 = Date()
                    let res = await runPerPageGradeDetection(
                        client: visionClient,
                        perPageCrops: perPageCrops,
                        perPageCornerCrops: perPageCornerCrops,
                        perPageTieBreakerCrops: perPageTieBreakerCrops
                    )
                    return (res, Int(Date().timeIntervalSince(t0) * 1000))
                }()
                let ((marginRes, marginMs), (gradeReading, gradeMs)) = await (marginTimed, gradeTimed)
                let totalMs = Int(Date().timeIntervalSince(tPipelineStart) * 1000)
                let visionMs = Int(Date().timeIntervalSince(tVisionStart) * 1000)
                ocrPerfLog.notice("ocrPipeline pages=\(document.pageCount) ocrMs=\(ocrMs) marginMs=\(marginMs) gradeMs=\(gradeMs) visionWallMs=\(visionMs) totalMs=\(totalMs) grade=\(gradeReading.map { String(format: "%.2f", $0.grade) } ?? "none", privacy: .public)")
                var mergedAnnotations = marginRes.text
                if let g = gradeReading {
                    let formatted = formatGradeOutOf20(g.grade)
                    let loc = g.location.isEmpty ? "" : " (\(g.location))"
                    let headerLine = "Note détectée : \(formatted)\(loc)"
                    if !mergedAnnotations.lowercased().contains("note détectée") {
                        mergedAnnotations = mergedAnnotations.isEmpty
                            ? headerLine
                            : "\(headerLine)\n\(mergedAnnotations)"
                    }
                }
                visionOut = (mergedAnnotations, marginRes.warning, gradeReading)
            } else {
                visionOut = ("", nil, nil)
            }

            switch ocrResult {
            case .success(let cleanedText):
                let annotations = visionOut.text
                if !cleanedText.isEmpty || !annotations.isEmpty {
                    let engine: OCREngineUsed = annotations.isEmpty ? .mistralOCR : .mistralHybrid
                    return MultiPageOCRResult(
                        documentText: cleanedText,
                        teacherAnnotations: annotations,
                        pageCount: document.pageCount,
                        engine: engine,
                        warning: visionOut.warning,
                        detectedGrade: visionOut.gradeReading?.grade,
                        detectedGradeRaw: visionOut.gradeReading?.raw,
                        detectedGradeLocation: visionOut.gradeReading?.location
                    )
                }
                fallbackWarning = "Mistral OCR n'a retourné aucun texte — repli sur Vision local."
            case .failure(let error):
                if !visionOut.text.isEmpty {
                    let visionLocal = ocrVisionPages(document.pages)
                    return MultiPageOCRResult(
                        documentText: visionLocal,
                        teacherAnnotations: visionOut.text,
                        pageCount: document.pageCount,
                        engine: .mistralHybrid,
                        warning: "Mistral OCR indisponible (\(error.localizedDescription)) — texte local complété par les annotations Vision.",
                        detectedGrade: visionOut.gradeReading?.grade,
                        detectedGradeRaw: visionOut.gradeReading?.raw,
                        detectedGradeLocation: visionOut.gradeReading?.location
                    )
                }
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

    /// Découpe le Markdown renvoyé par Mistral OCR (`### Page 1 ... --- ### Page 2 ...`) en un tableau
    /// aligné sur les pages du document afin de fournir à chaque appel Vision son brouillon exact.
    static func splitOCRPages(_ text: String, expectedCount: Int) -> [String] {
        guard expectedCount > 0 else { return [] }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Array(repeating: "", count: expectedCount) }
        if expectedCount == 1 {
            return [trimmed]
        }

        // Format produit par MistralClient.ocr : "### Page N\n..." séparé par "\n\n---\n\n"
        var pages = Array(repeating: "", count: expectedCount)
        let pattern = #"(?m)^###\s*Page\s+(\d+)\s*$"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = trimmed as NSString
            let matches = regex.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                for (i, match) in matches.enumerated() {
                    let pageNumStr = ns.substring(with: match.range(at: 1))
                    let pageIndex = (Int(pageNumStr) ?? (i + 1)) - 1
                    let bodyStart = match.range.location + match.range.length
                    let bodyEnd = (i + 1 < matches.count) ? matches[i + 1].range.location : ns.length
                    guard bodyStart <= bodyEnd else { continue }
                    var body = ns.substring(with: NSRange(location: bodyStart, length: bodyEnd - bodyStart))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if body.hasSuffix("---") {
                        body = String(body.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    if pageIndex >= 0 && pageIndex < expectedCount {
                        pages[pageIndex] = body
                    }
                }
                if pages.contains(where: { !$0.isEmpty }) {
                    return pages
                }
            }
        }

        // Repli : découpe sur le séparateur "---" si présent en nombre cohérent, sinon brouillon commun.
        let parts = trimmed.components(separatedBy: "\n\n---\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if parts.count == expectedCount {
            return parts
        }
        return Array(repeating: trimmed, count: expectedCount)
    }

    /// Déchiffre chaque page en parallèle (1 appel = page 1900 px + zoom marge gauche pleine résolution
    /// + brouillon OCR de la page) pour combiner rapidité et fidélité maximale.
    private static func runVisionHandwritingParallel(
        client: CoachAPI,
        pageInputs: [(fullJPEG: Data, leftMarginJPEG: Data?, topHeaderJPEG: Data?)],
        pageDrafts: [String]
    ) async -> (text: String, warning: String?) {
        let indexedResults: [(Int, String?, Error?)] = await withTaskGroup(of: (Int, String?, Error?).self) { group in
            for (idx, item) in pageInputs.enumerated() {
                let draft = idx < pageDrafts.count ? pageDrafts[idx] : ""
                group.addTask {
                    var images = [item.fullJPEG]
                    if let margin = item.leftMarginJPEG {
                        images.append(margin)
                    }
                    do {
                        let res = try await client.decipherMarkedHomework(
                            pageJPEGs: images,
                            ocrDraft: draft,
                            startingPage: idx + 1
                        ).trimmingCharacters(in: .whitespacesAndNewlines)
                        return (idx, res.isEmpty ? nil : res, nil)
                    } catch {
                        return (idx, nil, error)
                    }
                }
            }
            var collected: [(Int, String?, Error?)] = []
            for await r in group {
                collected.append(r)
            }
            return collected.sorted { $0.0 < $1.0 }
        }

        let parts = indexedResults.compactMap(\.1)
        let firstError = indexedResults.compactMap(\.2).first.map {
            "Lecture Vision des marges indisponible (\($0.localizedDescription)) — seul le texte OCR a été transmis."
        }
        return (parts.joined(separator: "\n\n"), parts.isEmpty ? firstError : nil)
    }

    /// `true` si la lecture est une fraction explicite (`9/20`, `9 sur 20`) — sans ambiguïté,
    /// contrairement à un chiffre seul manuscrit qui peut être confondu (9 ↔ 5) (#89).
    static func isExplicitGradeFraction(_ raw: String) -> Bool {
        let r = raw.lowercased()
        return r.contains("/20") || r.contains("/ 20") || r.contains("sur 20")
    }

    /// Deux lectures désignent la même note (tolérance d'un centième, ex. 9 vs 9,0).
    static func sameGradeReading(_ a: DetectedGradeReading, _ b: DetectedGradeReading) -> Bool {
        abs(a.grade - b.grade) < 0.01
    }

    private static func confidenceRank(_ r: DetectedGradeReading) -> Int {
        switch r.confidence.lowercased() {
        case "high": return 3
        case "medium": return 2
        case "low": return 1
        default: return 0
        }
    }

    /// Vote majoritaire sur des lectures de note : majorité STRICTE sur des buckets au quart de point
    /// (ex. [9, 5, 9] → 9 gagne 2 contre 1) ; à défaut de majorité stricte, renvoie la lecture de
    /// confiance la plus haute. Renvoie nil si aucune lecture (#89).
    static func majorityGradeVote(_ readings: [DetectedGradeReading]) -> DetectedGradeReading? {
        let valid = readings.filter { $0.grade >= 0 && $0.grade <= 20 }
        guard !valid.isEmpty else { return nil }
        let groups = Dictionary(grouping: valid) { Int(round($0.grade * 4)) }
        let ranked = groups.sorted { a, b in
            if a.value.count != b.value.count { return a.value.count > b.value.count }
            return confidenceRank(a.value[0]) > confidenceRank(b.value[0])
        }
        if let best = ranked.first, best.value.count * 2 > valid.count {
            return best.value.max { confidenceRank($0) < confidenceRank($1) }
        }
        return valid.max { confidenceRank($0) < confidenceRank($1) }
    }

    /// Inspecte en 2 temps pour combiner vitesse et indépendance à l'ordre des photos (#88 / #89 / #90) :
    /// 1. Page d'en-tête prioritaire (`rank == 0`) : une fraction explicite « high » (ex. `11,5/20`)
    ///    termine immédiatement ; un CHIFFRE NU ou une confiance < high est confirmé par 1 lecture
    ///    sur les zooms naturels des coins. En cas de désaccord (ou d'un seul vote), un 3e appel
    ///    DISTINCT (coins naturels + vue entière contexte) départage par vote majoritaire sans jamais
    ///    biaisier le scrutin en renvoyant deux fois le même payload coins ;
    /// 2. Si la page 0 reste sans note majoritaire, inspecte les autres pages en parallèle
    ///    avec arrêt anticipé dès fraction explicite « high ».
    static func runPerPageGradeDetection(
        client: CoachAPI,
        perPageCrops: [(pageNumber: Int, crops: [(label: String, jpeg: Data)])],
        perPageCornerCrops: [(pageNumber: Int, crops: [(label: String, jpeg: Data)])] = [],
        perPageTieBreakerCrops: [(pageNumber: Int, crops: [(label: String, jpeg: Data)])] = []
    ) async -> DetectedGradeReading? {
        guard !perPageCrops.isEmpty else { return nil }

        var readings: [(rank: Int, reading: DetectedGradeReading)] = []

        // Phase 1 : page d'en-tête prioritaire + confirmation par coins naturels + départage distinct.
        if let primary = perPageCrops.first, !primary.crops.isEmpty {
            let wide = try? await client.detectHomeworkGrade(crops: primary.crops)
            if let w = wide, w.confidence.lowercased() == "high", isExplicitGradeFraction(w.raw) {
                return w
            }
            let corners = perPageCornerCrops.first?.crops ?? []
            let tieBreaker = perPageTieBreakerCrops.first?.crops ?? []
            var votes: [DetectedGradeReading] = []
            if let w = wide { votes.append(w) }
            if !corners.isEmpty {
                if let t1 = try? await client.detectHomeworkGrade(crops: corners) { votes.append(t1) }
                // 3e avis DISTINCT dès qu'il y a désaccord ou un seul vote (timeout, etc.)
                let needsThird = votes.count < 2 || !votes.allSatisfy({ sameGradeReading($0, votes[0]) })
                let thirdPayload = tieBreaker.isEmpty ? corners : tieBreaker
                if needsThird, let t2 = try? await client.detectHomeworkGrade(crops: thirdPayload) {
                    votes.append(t2)
                }
            }
            if let winner = majorityGradeVote(votes) {
                let agree = votes.filter { sameGradeReading($0, winner) }.count
                if agree >= 2 || (winner.confidence.lowercased() == "high" && isExplicitGradeFraction(winner.raw)) {
                    return winner
                }
                readings.append((0, winner))
            }
        }

        // Phase 2 : si la page 0 n'a pas donné de note majoritaire (ex. photos dans le désordre), inspecte les autres pages.
        let remaining = Array(perPageCrops.dropFirst())
        if !remaining.isEmpty {
            let extra: [(rank: Int, reading: DetectedGradeReading)] = await withTaskGroup(
                of: (Int, DetectedGradeReading?).self
            ) { group in
                for (offset, entry) in remaining.enumerated() where !entry.crops.isEmpty {
                    let rank = offset + 1
                    group.addTask {
                        let reading = try? await client.detectHomeworkGrade(crops: entry.crops)
                        return (rank, reading)
                    }
                }
                var found: [(Int, DetectedGradeReading)] = []
                for await (rank, reading) in group {
                    if let reading {
                        found.append((rank, reading))
                        if reading.confidence.lowercased() == "high", isExplicitGradeFraction(reading.raw) {
                            group.cancelAll()
                            break
                        }
                    }
                }
                return found
            }
            readings.append(contentsOf: extra)
        }

        guard !readings.isEmpty else { return nil }
        func score(_ item: (rank: Int, reading: DetectedGradeReading)) -> Int {
            confScore(item.reading) + (isExplicitGradeFraction(item.reading.raw) ? 5 : 0) - item.rank
        }
        return readings.max(by: { score($0) < score($1) })?.reading
    }

    private static func confScore(_ r: DetectedGradeReading) -> Int {
        confidenceRank(r) * 10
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
