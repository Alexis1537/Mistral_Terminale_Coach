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

    /// Extrait des zooms ultra-nets dédiés à la lecture de la note manuscrite (/20) en tenant compte
    /// du fait que les photos iPhone/Photos peuvent arriver dans le désordre (ex. Page 1 en dernier)
    /// et qu'un professeur peut inscrire la note **n'importe où dans le tiers supérieur** de la copie
    /// (haut-gauche près de l'agrafe, haut-centre sous le titre, haut-droit dans une case ou en marge) (#84 / #88) :
    /// - Détecte d'abord la vraie Page 1 via `pageDrafts` (ex. « Page 1 », date, DST, nom) ;
    /// - Sur la page d'en-tête prioritaire, découpe **tout le tiers supérieur (`0–34 %` de hauteur)** en
    ///   3 tuiles haute netteté avec recouvrement (gauche `0–38 %`, centre `31–69 %`, droite `62–100 %`, ×1.7 + netteté)
    ///   plus la vue entière (1500 px) — aucun angle mort dans le tiers supérieur ;
    /// - Sur la page de secours éventuelle (1re ou dernière page si différente), ajoute un bandeau tiers supérieur
    ///   complet (`0–100 % × 0–34 %`) accentué + la vue entière.
    static func gradeBoxCrops(
        from document: PackagedDocument,
        pageDrafts: [String] = []
    ) -> [(label: String, jpeg: Data)] {
        guard !document.pages.isEmpty else { return [] }

        // Repère la vraie Page 1 même si l'élève a sélectionné les photos dans le désordre.
        var priorityIndices: [Int] = []
        for (idx, draft) in pageDrafts.enumerated() where idx < document.pages.count {
            let lower = draft.lowercased()
            let looksLikeCover = lower.contains("page 1")
                || lower.contains("dst")
                || lower.contains("devoir surveillé")
                || lower.contains("devoir maison")
                || lower.contains("tle ")
                || lower.contains("terminale")
            if looksLikeCover {
                priorityIndices.append(idx)
            }
        }
        // Inclut toujours la 1re et la dernière page en couverture de sécurité (sans doublons).
        if !priorityIndices.contains(0) { priorityIndices.append(0) }
        let lastIdx = document.pages.count - 1
        if lastIdx > 0, !priorityIndices.contains(lastIdx) { priorityIndices.append(lastIdx) }

        var crops: [(label: String, jpeg: Data)] = []
        for (rank, idx) in priorityIndices.prefix(2).enumerated() {
            let page = document.pages[idx]
            let num = idx + 1
            if rank == 0 {
                // Couverture intégrale du tiers supérieur (0–34 % hauteur) en 3 zooms haute netteté avec recouvrement :
                // aucune zone aveugle, que le professeur écrive à gauche, au centre ou à droite.
                if let topLeft = colorEnhancedCrop(
                    from: page.jpegData,
                    xRatio: 0.0, yRatio: 0.0, wRatio: 0.38, hRatio: 0.34,
                    maxLongEdge: nil, upscaleFactor: 1.7, sharpen: true, quality: 0.90
                ) {
                    crops.append((label: "Photo \(num) — zoom tiers supérieur gauche (0–38 % × 0–34 %)", jpeg: topLeft))
                }
                if let topCenter = colorEnhancedCrop(
                    from: page.jpegData,
                    xRatio: 0.31, yRatio: 0.0, wRatio: 0.38, hRatio: 0.34,
                    maxLongEdge: nil, upscaleFactor: 1.7, sharpen: true, quality: 0.88
                ) {
                    crops.append((label: "Photo \(num) — zoom tiers supérieur centre (31–69 % × 0–34 %)", jpeg: topCenter))
                }
                if let topRight = colorEnhancedCrop(
                    from: page.jpegData,
                    xRatio: 0.62, yRatio: 0.0, wRatio: 0.38, hRatio: 0.34,
                    maxLongEdge: nil, upscaleFactor: 1.7, sharpen: true, quality: 0.88
                ) {
                    crops.append((label: "Photo \(num) — zoom tiers supérieur droit (62–100 % × 0–34 %)", jpeg: topRight))
                }
                if let fullPage = colorEnhancedCrop(
                    from: page.jpegData,
                    xRatio: 0.0, yRatio: 0.0, wRatio: 1.0, hRatio: 1.0,
                    maxLongEdge: 1500, upscaleFactor: 1.0, sharpen: false, quality: 0.80
                ) {
                    crops.append((label: "Photo \(num) — vue entière", jpeg: fullPage))
                }
            } else {
                // Page de secours : bandeau tiers supérieur complet + vue entière.
                if let topThirdBand = colorEnhancedCrop(
                    from: page.jpegData,
                    xRatio: 0.0, yRatio: 0.0, wRatio: 1.0, hRatio: 0.34,
                    maxLongEdge: 1600, upscaleFactor: 1.25, sharpen: true, quality: 0.86
                ) {
                    crops.append((label: "Photo \(num) — bandeau tiers supérieur complet (0–100 % × 0–34 %)", jpeg: topThirdBand))
                }
                if let fullPage = colorEnhancedCrop(
                    from: page.jpegData,
                    xRatio: 0.0, yRatio: 0.0, wRatio: 1.0, hRatio: 1.0,
                    maxLongEdge: 1400, upscaleFactor: 1.0, sharpen: false, quality: 0.78
                ) {
                    crops.append((label: "Photo \(num) — vue entière", jpeg: fullPage))
                }
            }
        }
        return crops
    }

    /// Découpe une zone normalisée (coordonnées CGImage : origine en haut à gauche) avec contraste,
    /// saturation et accentuation optionnelle de la netteté + agrandissement pour lire les petits chiffres manuscrits (#84 / #88).
    private static func colorEnhancedCrop(
        from jpegData: Data,
        xRatio: Double,
        yRatio: Double,
        wRatio: Double,
        hRatio: Double,
        maxLongEdge: CGFloat?,
        upscaleFactor: CGFloat = 1.0,
        sharpen: Bool = false,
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
        if upscaleFactor > 1.01 {
            ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: upscaleFactor, y: upscaleFactor))
        }
        if let cap = maxLongEdge {
            let longEdge = max(ciImage.extent.width, ciImage.extent.height)
            if longEdge > cap, longEdge > 0 {
                let scale = cap / longEdge
                ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            }
        }
        if let filter = CIFilter(name: "CIColorControls") {
            filter.setValue(ciImage, forKey: kCIInputImageKey)
            filter.setValue(sharpen ? 1.38 : 1.24, forKey: kCIInputContrastKey)
            filter.setValue(0.01, forKey: kCIInputBrightnessKey)
            filter.setValue(sharpen ? 1.35 : 1.22, forKey: kCIInputSaturationKey)
            ciImage = filter.outputImage ?? ciImage
        }
        if sharpen, let sharp = CIFilter(name: "CISharpenLuminance") {
            sharp.setValue(ciImage, forKey: kCIInputImageKey)
            sharp.setValue(0.65, forKey: kCIInputSharpnessKey)
            ciImage = sharp.outputImage ?? ciImage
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
