import Foundation
import CoreGraphics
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
    /// Taille longue par défaut (2200 px garde l'écriture cursive au crayon bien lisible).
    static let defaultMaxLongEdge: CGFloat = 2200
    static let defaultJPEGQuality: CGFloat = 0.84
    /// Plafond de taille du PDF assemblé avant encodage base64 (+33 % → ~26 Mo max, < 50 Mo).
    static let defaultMaxPDFBytes: Int = 20_000_000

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

    /// Assemble une liste ordonnée de pages en un unique PDF multi-pages,
    /// avec réduction adaptative si la taille dépasse `maxPDFBytes`.
    static func package(
        pages: [PackagedPage],
        maxPDFBytes: Int = defaultMaxPDFBytes
    ) -> PackagedDocument? {
        guard !pages.isEmpty else { return nil }

        if let pdf = buildPDF(from: pages), pdf.count <= maxPDFBytes {
            return PackagedDocument(pdfData: pdf, pages: pages)
        }

        // Si le PDF dépasse le plafond (ex. beaucoup de pages), on compresse par paliers.
        let tiers: [(CGFloat, CGFloat)] = [
            (1800, 0.75),
            (1400, 0.65),
            (1100, 0.58)
        ]
        for (edge, q) in tiers {
            let recompressed = pages.compactMap { page in
                normalizeImage(page.jpegData, label: page.label, maxLongEdge: edge, quality: q, preservingID: page.id)
            }
            guard recompressed.count == pages.count, let pdf = buildPDF(from: recompressed) else { continue }
            if pdf.count <= maxPDFBytes || edge == tiers.last?.0 {
                return PackagedDocument(pdfData: pdf, pages: recompressed)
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

    /// Prépare des JPEG plus légers (1600 px) pour la passe Vision multimodale
    /// afin d'accélérer l'envoi tout en gardant les annotations manuscrites lisibles.
    static func visionJPEGs(from document: PackagedDocument, maxLongEdge: CGFloat = 1600, quality: CGFloat = 0.80) -> [Data] {
        document.pages.map { page in
            if max(page.width, page.height) <= Int(maxLongEdge) {
                return page.jpegData
            }
            return normalizeImage(page.jpegData, label: page.label, maxLongEdge: maxLongEdge, quality: quality)?.jpegData ?? page.jpegData
        }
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
