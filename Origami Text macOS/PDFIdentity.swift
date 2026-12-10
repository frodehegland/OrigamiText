// Ported from reader_macos/AugmentedLibraryCore/PDFIdentity.swift on 10 Dec
// 2026 (Frode: "merge Origami Text into Reader"). The DOI scraping it took
// from the OrigamiFormat package is carried here in a few lines rather
// than adding the package; the arXiv and ISBN readers stayed behind, as
// nothing in the PDF reading asks for them yet.
import Foundation
import PDFKit
import CryptoKit

/// A PDF's stable identity and the DOI scraped from it. Reading only —
/// nothing here writes to the PDF.
nonisolated enum PDFIdentity {

    /// A SHA-256 of the file's bytes, as lowercase hex. This is the PDF's
    /// identity: it survives a rename or move, and two copies of the same
    /// work resolve to one set of marks — the key of the sidecars in
    /// Application Support/PDF Marks (10 Dec 2026).
    static func contentHash(ofFileAt url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// A SHA-256 of a string, as lowercase hex.
    static func hash(of string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// A DOI as it appears in text: `10.` then a registrant and a suffix.
    /// The suffix is greedy, so trailing sentence punctuation is trimmed.
    private static let doiPattern = #"10\.\d{4,9}/[^\s"'<>&]+"#

    /// The first DOI found in a string, normalized (lowercased, trailing
    /// punctuation removed), or nil.
    static func extractDOI(from text: String) -> String? {
        guard let range = text.range(of: doiPattern, options: [.regularExpression, .caseInsensitive])
        else { return nil }
        var doi = String(text[range])
        while let last = doi.last, ".,;:)]}>".contains(last) { doi.removeLast() }
        let normalised = doi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalised.isEmpty ? nil : normalised
    }

    /// The DOI from an already-open document: the Visual-Meta value, then
    /// the keywords attribute, then a scan of the opening and closing pages.
    static func doi(in pdf: PDFDocument, visualMetaDOI: String?) -> String? {
        if let fromMeta = visualMetaDOI, let doi = extractDOI(from: fromMeta) ?? normalize(fromMeta) {
            return doi
        }
        if let keywords = pdf.documentAttributes?[PDFDocumentAttribute.keywordsAttribute] as? String,
           let doi = extractDOI(from: keywords) {
            return doi
        }
        // The DOI usually sits on the first page or the references at the back.
        let front = (0..<min(pdf.pageCount, 2)).compactMap { pdf.page(at: $0)?.string }
        let back = (max(0, pdf.pageCount - 2)..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }
        for text in front + back {
            if let doi = extractDOI(from: text) { return doi }
        }
        return nil
    }

    private static func normalize(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "https://doi.org/", with: "")
            .replacingOccurrences(of: "http://dx.doi.org/", with: "")
            .lowercased()
        return trimmed.hasPrefix("10.") ? trimmed : nil
    }
}
