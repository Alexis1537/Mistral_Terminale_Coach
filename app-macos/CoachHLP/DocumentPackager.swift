import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Page normalisée (orientation EXIF appliquée, redimensionnée en JPEG propre).
struct PackagedPage: Identifiable, Equatable {
    let id: UUID
    let label: String
    let jpegData: Data
    let width: Int
    let height: Int

    init(id: UUID = UUID(), label: String, jpegData: Data, width: Int, height: Int) {
        self.id = id
        self.label = label
        self.jpegData = jpegData
        self.width = width
        self.height = height
    }
}

/// Document multi-pages prêt pour Mistral OCR (PDF unique) et Mistral Vision (images par page).
struct PackagedDocument: Equatable {
    let pdfData: Data
    let pages: [PackagedPage]

    var pageCount: Int { pages.count }
    var totalPDFBytes: Int { pdfData.count }
}

/// Normalise n'importe quelle combinaison de photos iPhone (HEIC/JPEG/PNG/TIFF)
/// et de fichiers PDF (1 ou plusieurs pages) en un PDF multi-pages unique,
/// correctement orienté et compressé pour rester bien sous la limite API Mistral (50 Mo).
enum DocumentPackager {
    /// Taille longue conservée par page pour les zooms marge haute netteté.
    static let defaultMaxLongEdge: CGFloat = 2200
    static let defaultJPEGQuality: CGFloat = 0.84
    /// Résolution optimale du PDF envoyé à `/v1/ocr` (divise par ~2.5 le poids base64 sans perte OCR — #80).
    static let ocrPDFMaxLongEdge: CGFloat = 1650
    static let ocrPDFJPEGQuality: CGFloat = 0.76
    /// Plafond de taille du PDF assemblé avant encodage base64 (+33 % → ~26 Mo max, < 50 Mo).
    static let defaultMaxPDFBytes: Int = 20_000_000

    /// Contexte CoreImage partagé (évite de réallouer un pipeline Metal/GPU à chaque page — #80).
    private static let sharedCIContext = CIContext(options: [.cacheIntermediates: false])

    /// Extrait une ou plusieurs pages normalisées depuis des octets bruts (image HEIC/JPEG/PNG ou PDF).
    static func extractPages(
        from rawData: Data,
        label: String = "Page",
        maxLongEdge: CGFloat = defaultMaxLongEdge,
        quality: CGFloat = defaultJPEGQuality
    ) -> [PackagedPage] {
        guard !rawData.isEmpty else { return [] }
        if isPDF(rawData) {
            return extractPDFPages(from: rawData, baseLabel: label, maxLongEdge: maxLongEdge, quality: quality)
        }
        guard let page = normalizeImage(rawData, label: label, maxLongEdge: maxLongEdge, quality: quality) else {
            return []
        }
        return [page]
    }

    /// Assemble une liste ordonnée de pages en un unique PDF multi-pages optimisé pour `/v1/ocr`
    /// (1650 px Q 0.76 : upload ~60 % plus léger et OCR plus rapide), tout en gardant `pages`
    /// en haute résolution (2200 px) pour des zooms marge gauche ultra-nets (#80).
    static func package(
        pages: [PackagedPage],
        maxPDFBytes: Int = defaultMaxPDFBytes
    ) -> PackagedDocument? {
        guard !pages.isEmpty else { return nil }

        let ocrPages = pages.map { page -> PackagedPage in
            if max(page.width, page.height) <= Int(ocrPDFMaxLongEdge) {
                return page
            }
            return normalizeImage(
                page.jpegData,
                label: page.label,
                maxLongEdge: ocrPDFMaxLongEdge,
                quality: ocrPDFJPEGQuality,
                preservingID: page.id
            ) ?? page
        }

        if let pdf = buildPDF(from: ocrPages), pdf.count <= maxPDFBytes {
            return PackagedDocument(pdfData: pdf, pages: pages)
        }

        // Si le PDF dépasse encore le plafond (ex. beaucoup de pages), on compresse par paliers.
        let tiers: [(CGFloat, CGFloat)] = [
            (1400, 0.70),
            (1150, 0.62)
        ]
        for (edge, q) in tiers {
            let recompressed = pages.compactMap { page in
                normalizeImage(page.jpegData, label: page.label, maxLongEdge: edge, quality: q, preservingID: page.id)
            }
            guard recompressed.count == pages.count, let pdf = buildPDF(from: recompressed) else { continue }
            if pdf.count <= maxPDFBytes || edge == tiers.last?.0 {
                return PackagedDocument(pdfData: pdf, pages: pages)
            }
        }
        return nil
    }

    /// Raccourci tout-en-un : accepte des éléments bruts (photos HEIC/JPEG/PNG et/ou PDFs)
    /// dans l'ordre choisi et retourne le document multi-pages assemblé.
    static func packageRawItems(
        _ items: [(label: String, data: Data)],
        maxLongEdge: CGFloat = defaultMaxLongEdge,
        quality: CGFloat = defaultJPEGQuality,
        maxPDFBytes: Int = defaultMaxPDFBytes
    ) -> PackagedDocument? {
        var pages: [PackagedPage] = []
        for (index, item) in items.enumerated() {
            let fallbackLabel = item.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Page \(index + 1)"
                : item.label
            pages.append(contentsOf: extractPages(from: item.data, label: fallbackLabel, maxLongEdge: maxLongEdge, quality: quality))
        }
        return package(pages: pages, maxPDFBytes: maxPDFBytes)
    }

    /// Tailles optimisées pour la passe Vision parallèle (#80) :
    /// - Page complète à 1500 px / Q 0.75 (~45 % de patchs Vision en moins qu'à 1900 px) ;
    /// - Zoom marge gauche découpé depuis la pleine résolution (2200 px) puis plafonné à 1650 px / Q 0.80
    ///   avec contraste renforcé pour garder le crayon gris parfaitement net tout en accélérant l'envoi.
    static let visionMaxLongEdge: CGFloat = 1500
    static let visionJPEGQuality: CGFloat = 0.75
    static let marginMaxLongEdge: CGFloat = 1650
    static let marginJPEGQuality: CGFloat = 0.80

    /// Prépare les images optimisées (1500 px) pour la passe Vision multimodale parallèle,
    /// accompagnées :
    /// - d'un zoom contrasté de la marge gauche (0–34 % de la largeur) découpé depuis la page pleine résolution (2200 px) ;
    /// - et, sur la Page 1, d'un zoom couleur de l'en-tête supérieur (0–28 % de la hauteur) afin de lire
    ///   avec une fiabilité maximale la note (/20, encre rouge/bleue ou crayon, coin haut gauche ou haut droit)
    ///   et l'appréciation générale (#80 / #83).
    static func visionPageInputs(from document: PackagedDocument) -> [(fullJPEG: Data, leftMarginJPEG: Data?, topHeaderJPEG: Data?)] {
        document.pages.enumerated().map { idx, page in
            let compactFull = normalizeImage(
                page.jpegData,
                label: page.label,
                maxLongEdge: visionMaxLongEdge,
                quality: visionJPEGQuality,
                preservingID: page.id
            )?.jpegData ?? page.jpegData
            let marginCrop = enhancedLeftMarginJPEG(from: page.jpegData)
            let headerCrop = (idx == 0) ? enhancedTopHeaderJPEG(from: page.jpegData) : nil
            return (fullJPEG: compactFull, leftMarginJPEG: marginCrop, topHeaderJPEG: headerCrop)
        }
    }

    /// Conservé pour compatibilité : renvoie les JPEG pleine résolution (2200 px) sans perte inutile.
    static func visionJPEGs(from document: PackagedDocument) -> [Data] {
        document.pages.map(\.jpegData)
    }

    /// Extrait la bande de marge gauche (34 % de la largeur) depuis l'image pleine résolution,
    /// renforce le contraste (désaturation douce) et plafonne la hauteur à `marginMaxLongEdge`
    /// pour allier rapidité d'upload et netteté de l'écriture cursive au crayon (#80).
    static func enhancedLeftMarginJPEG(from jpegData: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(jpegData as CFData, nil),
              let full = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let cropWidth = max(120, Int(Double(full.width) * 0.34))
        let cropRect = CGRect(x: 0, y: 0, width: min(cropWidth, full.width), height: full.height)
        guard let cropped = full.cropping(to: cropRect) else { return nil }

        var ciImage = CIImage(cgImage: cropped)
        let longEdge = max(ciImage.extent.width, ciImage.extent.height)
        if longEdge > marginMaxLongEdge, longEdge > 0 {
            let scale = marginMaxLongEdge / longEdge
            ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }

        let enhanced: CIImage
        if let filter = CIFilter(name: "CIColorControls") {
            filter.setValue(ciImage, forKey: kCIInputImageKey)
            filter.setValue(1.34, forKey: kCIInputContrastKey)
            filter.setValue(0.02, forKey: kCIInputBrightnessKey)
            filter.setValue(0.25, forKey: kCIInputSaturationKey)
            enhanced = filter.outputImage ?? ciImage
        } else {
            enhanced = ciImage
        }

        guard let outCG = sharedCIContext.createCGImage(enhanced, from: enhanced.extent) else {
            return encodeJPEG(cropped, quality: marginJPEGQuality)
        }
        return encodeJPEG(outCG, quality: marginJPEGQuality)
    }

    /// Extrait l'en-tête supérieur (28 % de la hauteur, pleine largeur) de la Page 1 depuis la pleine résolution,
    /// en PRÉSERVANT et renforçant légèrement les couleurs (encre rouge/bleue du professeur) afin de lire
    /// sans jamais la manquer la note (/20, barème ou chiffre entouré) et l'appréciation d'en-tête (#83).
    static func enhancedTopHeaderJPEG(from jpegData: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(jpegData as CFData, nil),
              let full = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let cropHeight = max(140, Int(Double(full.height) * 0.28))
        let cropRect = CGRect(x: 0, y: 0, width: full.width, height: min(cropHeight, full.height))
        guard let cropped = full.cropping(to: cropRect) else { return nil }

        var ciImage = CIImage(cgImage: cropped)
        let longEdge = max(ciImage.extent.width, ciImage.extent.height)
        if longEdge > marginMaxLongEdge, longEdge > 0 {
            let scale = marginMaxLongEdge / longEdge
            ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }

        let enhanced: CIImage
        if let filter = CIFilter(name: "CIColorControls") {
            filter.setValue(ciImage, forKey: kCIInputImageKey)
            filter.setValue(1.22, forKey: kCIInputContrastKey)
            filter.setValue(0.01, forKey: kCIInputBrightnessKey)
            filter.setValue(1.15, forKey: kCIInputSaturationKey)
            enhanced = filter.outputImage ?? ciImage
        } else {
            enhanced = ciImage
        }

        guard let outCG = sharedCIContext.createCGImage(enhanced, from: enhanced.extent) else {
            return encodeJPEG(cropped, quality: 0.84)
        }
        return encodeJPEG(outCG, quality: 0.84)
    }

    /// Calcule un score d'en-tête pour identifier la vraie Page 1 d'une copie même lorsque les photos
    /// sont sélectionnées dans le désordre (ex. Page 2, Page 3, Page 1) (#88).
    private static func coverPageScore(for draft: String) -> Int {
        let lower = draft.lowercased()
        let head = String(lower.prefix(450))
        let firstLine = lower.split(separator: "\n").first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        var score = 0
        if head.contains("page 1") || head.contains("p. 1") || head.contains("1/2") || head.contains("1/3") || head.contains("1/4") || head.contains("1 sur ") || firstLine == "1" {
            score += 8
        }
        if head.contains("dst") || head.contains("devoir") || head.contains("bac blanc") {
            score += 5
        }
        if head.contains("tle") || head.contains("terminale") || head.contains("classe") || head.contains("philosophie") || head.contains("philo") || head.contains("hlp") {
            score += 3
        }
        if head.contains("sujet") || head.contains("dissertation") || head.contains("explication de texte") {
            score += 3
        }
        // Pénalise explicitement les pages intérieures identifiées comme Page 2, 3, 4...
        for n in 2...8 {
            if head.contains("page \(n)") || head.contains("p. \(n)") || head.contains("p.\(n)") || head.contains("\(n)/3") || head.contains("\(n)/4") || head.contains("\(n) sur ") || firstLine == "\(n)" {
                score -= 10
            }
        }
        return score
    }

    /// Produit les 5 zooms dédiés à la lecture de la note manuscrite pour **une seule page** :
    /// - 3 tuiles haute fidélité (Lanczos sans accentuation artificielle) couvrant le haut (`0–22 %` hauteur : gauche `0–36 %`, centre `32–68 %`, droite `64–100 %`, ×1.8, max `1050 px`) ;
    /// - 1 bandeau complémentaire (`16–35 %` hauteur, pleine largeur, max `1200 px`) couvrant le reste du tiers supérieur sans angle mort ;
    /// - 1 vue entière compacte (`1200 px`, couleurs naturelles brutes) donnant au modèle Vision le contexte complet de la page (en-tête, titre, agrafe, marge).
    static func gradeBoxCropsForSinglePage(
        _ page: PackagedPage,
        pageNumber: Int
    ) -> [(label: String, jpeg: Data)] {
        var crops: [(label: String, jpeg: Data)] = []
        if let topLeft = colorEnhancedCrop(
            from: page.jpegData,
            xRatio: 0.0, yRatio: 0.0, wRatio: 0.36, hRatio: 0.22,
            maxLongEdge: 1050, upscaleFactor: 1.8, preserveRawColors: false, quality: 0.92
        ) {
            crops.append((label: "Photo \(pageNumber) — zoom serré tiers supérieur gauche (0–36 % × 0–22 %)", jpeg: topLeft))
        }
        if let topCenter = colorEnhancedCrop(
            from: page.jpegData,
            xRatio: 0.32, yRatio: 0.0, wRatio: 0.36, hRatio: 0.22,
            maxLongEdge: 1050, upscaleFactor: 1.8, preserveRawColors: false, quality: 0.90
        ) {
            crops.append((label: "Photo \(pageNumber) — zoom serré tiers supérieur centre (32–68 % × 0–22 %)", jpeg: topCenter))
        }
        if let topRight = colorEnhancedCrop(
            from: page.jpegData,
            xRatio: 0.64, yRatio: 0.0, wRatio: 0.36, hRatio: 0.22,
            maxLongEdge: 1050, upscaleFactor: 1.8, preserveRawColors: false, quality: 0.90
        ) {
            crops.append((label: "Photo \(pageNumber) — zoom serré tiers supérieur droit (64–100 % × 0–22 %)", jpeg: topRight))
        }
        if let lowerTopThird = colorEnhancedCrop(
            from: page.jpegData,
            xRatio: 0.0, yRatio: 0.16, wRatio: 1.0, hRatio: 0.19,
            maxLongEdge: 1200, upscaleFactor: 1.2, preserveRawColors: false, quality: 0.88
        ) {
            crops.append((label: "Photo \(pageNumber) — bandeau bas du tiers supérieur (0–100 % × 16–35 %)", jpeg: lowerTopThird))
        }
        if let fullPage = colorEnhancedCrop(
            from: page.jpegData,
            xRatio: 0.0, yRatio: 0.0, wRatio: 1.0, hRatio: 1.0,
            maxLongEdge: 1200, upscaleFactor: 1.0, preserveRawColors: true, quality: 0.80
        ) {
            crops.append((label: "Photo \(pageNumber) — vue entière (contexte en-tête / page)", jpeg: fullPage))
        }
        return crops
    }

    /// Zooms photographiques propres (Lanczos ×2.5, couleurs 100 % naturelles, SANS filtre de netteté ni
    /// contraste excessif qui créaient des halos blancs/noirs autour des petits traits manuscrits) sur les
    /// coins supérieurs (gauche 0–25 %, centre-gauche 15–45 %, droit 75–100 %, hauteur 0–18 %) (#89 / #90).
    static func gradeCornerCropsForSinglePage(
        _ page: PackagedPage,
        pageNumber: Int
    ) -> [(label: String, jpeg: Data)] {
        let tiles: [(x: Double, w: Double, side: String)] = [
            (0.0, 0.25, "gauche"),
            (0.15, 0.30, "centre-gauche"),
            (0.75, 0.25, "droite"),
        ]
        var crops: [(label: String, jpeg: Data)] = []
        for (x, w, side) in tiles {
            if let crop = colorEnhancedCrop(
                from: page.jpegData,
                xRatio: x, yRatio: 0.0, wRatio: w, hRatio: 0.18,
                maxLongEdge: 1150, upscaleFactor: 2.5, preserveRawColors: true, quality: 0.92
            ) {
                crops.append((
                    label: "Photo \(pageNumber) — zoom naturel coin haut \(side) (\(Int(x * 100))–\(Int((x + w) * 100)) % × 0–18 %)",
                    jpeg: crop
                ))
            }
        }
        return crops
    }

    /// Payload de départage DISTINCT (utilisé uniquement si la passe large et la passe coins divergent) :
    /// associe les 2 coins supérieurs en zoom Lanczos naturel (gauche & droit) à la vue entière brute
    /// pour combiner précision du trait et contexte complet de la copie (#90).
    static func gradeTieBreakerCropsForSinglePage(
        _ page: PackagedPage,
        pageNumber: Int
    ) -> [(label: String, jpeg: Data)] {
        var crops: [(label: String, jpeg: Data)] = []
        if let left = colorEnhancedCrop(
            from: page.jpegData,
            xRatio: 0.0, yRatio: 0.0, wRatio: 0.25, hRatio: 0.18,
            maxLongEdge: 1150, upscaleFactor: 2.5, preserveRawColors: true, quality: 0.92
        ) {
            crops.append((label: "Photo \(pageNumber) — départage coin haut gauche naturel (0–25 % × 0–18 %)", jpeg: left))
        }
        if let right = colorEnhancedCrop(
            from: page.jpegData,
            xRatio: 0.75, yRatio: 0.0, wRatio: 0.25, hRatio: 0.18,
            maxLongEdge: 1150, upscaleFactor: 2.5, preserveRawColors: true, quality: 0.92
        ) {
            crops.append((label: "Photo \(pageNumber) — départage coin haut droite naturel (75–100 % × 0–18 %)", jpeg: right))
        }
        if let full = colorEnhancedCrop(
            from: page.jpegData,
            xRatio: 0.0, yRatio: 0.0, wRatio: 1.0, hRatio: 1.0,
            maxLongEdge: 1400, upscaleFactor: 1.0, preserveRawColors: true, quality: 0.84
        ) {
            crops.append((label: "Photo \(pageNumber) — départage vue entière naturelle (contexte complet)", jpeg: full))
        }
        return crops
    }

    /// Renvoie les indices des pages candidates à inspecter individuellement pour la note manuscrite
    /// (jusqu'à 4 pages : couvre ainsi TOUTES les pages d'une copie de 1 à 4 pages quel que soit l'ordre
    /// de sélection des photos, sans jamais manquer la vraie Page 1) (#88).
    static func gradeCandidatePageIndices(
        for document: PackagedDocument,
        pageDrafts: [String] = [],
        limit: Int = 4
    ) -> [Int] {
        guard !document.pages.isEmpty else { return [] }
        let lastIdx = document.pages.count - 1
        var scored: [(idx: Int, score: Int)] = document.pages.indices.map { idx in
            let draft = idx < pageDrafts.count ? pageDrafts[idx] : ""
            return (idx: idx, score: coverPageScore(for: draft))
        }
        scored.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            let aEdge = (a.idx == 0 ? 2 : (a.idx == lastIdx ? 1 : 0))
            let bEdge = (b.idx == 0 ? 2 : (b.idx == lastIdx ? 1 : 0))
            if aEdge != bEdge { return aEdge > bEdge }
            return a.idx < b.idx
        }
        return Array(scored.prefix(max(1, limit)).map(\.idx))
    }

    /// Compatibilité / accès direct aux 5 zooms haute netteté de la page d'en-tête prioritaire (#84 / #88).
    static func gradeBoxCrops(
        from document: PackagedDocument,
        pageDrafts: [String] = []
    ) -> [(label: String, jpeg: Data)] {
        guard let firstIdx = gradeCandidatePageIndices(for: document, pageDrafts: pageDrafts, limit: 1).first else {
            return []
        }
        return gradeBoxCropsForSinglePage(document.pages[firstIdx], pageNumber: firstIdx + 1)
    }

    /// Découpe une zone normalisée (coordonnées CGImage : origine en haut à gauche) avec mise à l'échelle
    /// propre `CILanczosScaleTransform` et fidélité couleur naturelle (sans `CISharpenLuminance`, qui créait
    /// des halos blancs/noirs autour des petits chiffres manuscrits) (#84 / #88 / #90).
    private static func colorEnhancedCrop(
        from jpegData: Data,
        xRatio: Double,
        yRatio: Double,
        wRatio: Double,
        hRatio: Double,
        maxLongEdge: CGFloat?,
        upscaleFactor: CGFloat = 1.0,
        preserveRawColors: Bool = false,
        quality: CGFloat
    ) -> Data? {
        guard let src = CGImageSourceCreateWithData(jpegData as CFData, nil),
              let full = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let fw = Double(full.width)
        let fh = Double(full.height)
        let x = max(0, min(full.width - 1, Int((fw * xRatio).rounded(.down))))
        let y = max(0, min(full.height - 1, Int((fh * yRatio).rounded(.down))))
        let w = max(64, min(full.width - x, Int((fw * wRatio).rounded(.up))))
        let h = max(64, min(full.height - y, Int((fh * hRatio).rounded(.up))))
        guard let cropped = full.cropping(to: CGRect(x: x, y: y, width: w, height: h)) else { return nil }

        var ciImage = CIImage(cgImage: cropped)
        let baseLongEdge = max(ciImage.extent.width, ciImage.extent.height)
        var targetScale: CGFloat = max(0.01, upscaleFactor)
        if let cap = maxLongEdge, baseLongEdge > 0, baseLongEdge * targetScale > cap {
            targetScale = cap / baseLongEdge
        }
        if abs(targetScale - 1.0) > 0.01 {
            if let lanczos = CIFilter(name: "CILanczosScaleTransform") {
                lanczos.setValue(ciImage, forKey: kCIInputImageKey)
                lanczos.setValue(targetScale, forKey: kCIInputScaleKey)
                lanczos.setValue(1.0, forKey: kCIInputAspectRatioKey)
                ciImage = lanczos.outputImage ?? ciImage
            } else {
                ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: targetScale, y: targetScale))
            }
        }
        if !preserveRawColors, let filter = CIFilter(name: "CIColorControls") {
            filter.setValue(ciImage, forKey: kCIInputImageKey)
            filter.setValue(1.08, forKey: kCIInputContrastKey)
            filter.setValue(0.0, forKey: kCIInputBrightnessKey)
            filter.setValue(1.10, forKey: kCIInputSaturationKey)
            ciImage = filter.outputImage ?? ciImage
        }
        guard let outCG = sharedCIContext.createCGImage(ciImage, from: ciImage.extent) else {
            return encodeJPEG(cropped, quality: quality)
        }
        return encodeJPEG(outCG, quality: quality)
    }

    static func isPDF(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(4))
        return bytes.count >= 4 && bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46
    }

    // MARK: - Internes

    private static func normalizeImage(
        _ data: Data,
        label: String,
        maxLongEdge: CGFloat,
        quality: CGFloat,
        preservingID: UUID? = nil
    ) -> PackagedPage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxLongEdge.rounded())
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        guard let jpeg = encodeJPEG(cgImage, quality: quality) else { return nil }
        return PackagedPage(
            id: preservingID ?? UUID(),
            label: label,
            jpegData: jpeg,
            width: cgImage.width,
            height: cgImage.height
        )
    }

    private static func extractPDFPages(
        from pdfData: Data,
        baseLabel: String,
        maxLongEdge: CGFloat,
        quality: CGFloat
    ) -> [PackagedPage] {
        guard let doc = PDFDocument(data: pdfData), doc.pageCount > 0 else { return [] }
        var result: [PackagedPage] = []
        let cs = CGColorSpaceCreateDeviceRGB()
        let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let longEdge = max(bounds.width, bounds.height)
            guard longEdge > 0 else { continue }
            let scale = min(maxLongEdge / longEdge, 3.0)
            let width = max(1, Int((bounds.width * scale).rounded()))
            let height = max(1, Int((bounds.height * scale).rounded()))

            guard let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }

            ctx.setFillColor(white)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
            page.draw(with: .mediaBox, to: ctx)

            guard let cgImage = ctx.makeImage(),
                  let jpeg = encodeJPEG(cgImage, quality: quality) else { continue }

            let pageLabel = doc.pageCount == 1 ? baseLabel : "\(baseLabel) — p. \(i + 1)"
            result.append(PackagedPage(label: pageLabel, jpegData: jpeg, width: width, height: height))
        }
        return result
    }

    private static func encodeJPEG(_ cgImage: CGImage, quality: CGFloat) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    private static func buildPDF(from pages: [PackagedPage]) -> Data? {
        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out) else { return nil }
        var defaultBox = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let pdfCtx = CGContext(consumer: consumer, mediaBox: &defaultBox, nil) else { return nil }

        var wrotePage = false
        for page in pages {
            guard let src = CGImageSourceCreateWithData(page.jpegData as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
            var box = CGRect(x: 0, y: 0, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
            let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size)
            let pageInfo: [CFString: Any] = [kCGPDFContextMediaBox: boxData as CFData]
            pdfCtx.beginPDFPage(pageInfo as CFDictionary)
            pdfCtx.draw(cgImage, in: box)
            pdfCtx.endPDFPage()
            wrotePage = true
        }
        pdfCtx.closePDF()
        return wrotePage ? (out as Data) : nil
    }
}
