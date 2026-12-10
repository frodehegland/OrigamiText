// Ported from reader_macos/AugmentedLibraryCore/PDFMarks.swift on 10 Dec
// 2026, when Reader's PDF reading came into this app (Frode: "merge Origami
// Text into Reader"). Unchanged but for dropping `public` — it lives in the
// app now, not in a package.
import Foundation
import PDFKit
import CoreGraphics

// The annotation layer of a PDF, read and written in the shape legacy
// Reader 6.7 used — so a document marked up in the old app opens with its
// marks intact, and a document marked up here stays readable there.
//
// Reverse-engineered from an annotated sample; the essentials are:
//
//  * a highlight is ONE `/Highlight` annotation per selection per page,
//    carrying a `/QuadPoints` run of four points per text line, so a
//    multi-line selection re-draws faithfully across line and column breaks;
//  * `/C` is an *opaque* pastel — the see-through look comes from the
//    appearance stream's `/BM /Multiply`, which PDFKit emits itself, not
//    from alpha. Passing a translucent colour double-fades the mark;
//  * `/T` is the author's display name, `/M` the timestamp, `/Contents` the
//    selected text verbatim (PDF line breaks and soft hyphens included);
//  * a note is a `/Text` annotation parked off-page whose `/Contents` is
//    prefixed `@annotation: `.
//
// One PDFKit trap is handled here in both directions: `quadrilateralPoints`
// is expressed *relative to the annotation's bounds origin*, while the
// `/QuadPoints` actually written to the file is in page space. PDFKit adds
// the origin on write and subtracts it on read; forget that and every
// imported mark lands in the wrong place.

// MARK: - Point boxing

// `quadrilateralPoints` is `[NSValue]`, and Foundation spells the boxing of a
// point differently on each platform: AppKit's NSGeometry gives `point:` and
// `pointValue`, UIKit's CoreGraphics bridge gives `cgPoint:` and
// `cgPointValue`. Neither spelling compiles on the other platform.

#if os(macOS)
private nonisolated func boxed(_ point: CGPoint) -> NSValue { NSValue(point: point) }
private nonisolated func unboxed(_ value: NSValue) -> CGPoint { value.pointValue }
#else
private nonisolated func boxed(_ point: CGPoint) -> NSValue { NSValue(cgPoint: point) }
private nonisolated func unboxed(_ value: NSValue) -> CGPoint { value.cgPointValue }
#endif

// MARK: - Model

/// The kinds of mark Reader understands in a PDF. Deliberately a small set:
/// link and widget annotations are the document's own furniture, not marks.
nonisolated enum PDFMarkKind: String, Codable, Sendable, CaseIterable {
    case highlight, underline, strikeOut, squiggly, note

    /// The kind for a PDFKit annotation type string ("Highlight", "Text", …),
    /// or nil for annotations that are not marks (links, popups, widgets).
    /// Popups are skipped deliberately: each one merely accompanies a `/Text`
    /// note that is imported in its own right.
    init?(annotationType: String) {
        switch annotationType.lowercased() {
        case "highlight":            self = .highlight
        case "underline":            self = .underline
        case "strikeout":            self = .strikeOut
        case "squiggly":             self = .squiggly
        case "text", "freetext":     self = .note
        default:                     return nil
        }
    }

    /// The PDFKit subtype this kind is written as. PDFKit ships no constant
    /// for a squiggly underline even though it reads them, so that one is
    /// built from its PDF subtype name.
    var subtype: PDFAnnotationSubtype {
        switch self {
        case .highlight: .highlight
        case .underline: .underline
        case .strikeOut: .strikeOut
        case .squiggly:  PDFAnnotationSubtype(rawValue: "/Squiggly")
        case .note:      .text
        }
    }

    /// Whether the kind marks a run of text (and so carries quads) rather
    /// than being a standalone note.
    var marksText: Bool { self != .note }
}

/// An annotation colour as the PDF stores it: plain opaque sRGB, no alpha.
nonisolated struct PDFMarkColor: Codable, Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// The `/C` array a PDF annotation dictionary wants.
    var components: [Double] { [red, green, blue] }

    /// Straight-line distance in RGB. Crude as colour science, but the only
    /// thing needed here: matching an imported `/C` back to the category
    /// whose swatch it was written from.
    func distance(to other: PDFMarkColor) -> Double {
        let dr = red - other.red, dg = green - other.green, db = blue - other.blue
        return (dr * dr + dg * dg + db * db).squareRoot()
    }
}

/// One mark in a PDF, in page space and free of any UI type — the currency
/// between a PDF's annotation layer and whatever model the app keeps.
nonisolated struct PDFMark: Identifiable, Codable, Sendable, Hashable {

    /// One line of marked text: which page, and the rect it covers in that
    /// page's own coordinates.
    struct Quad: Codable, Hashable, Sendable {
        var page: Int
        var rect: CGRect

        init(page: Int, rect: CGRect) {
            self.page = page
            self.rect = rect
        }
    }

    var id: UUID
    var kind: PDFMarkKind
    /// One quad per marked text line, in reading order. Empty for a note.
    var quads: [Quad]
    /// `/Contents` — the selected text for a mark, the note body for a note
    /// (with the legacy `@annotation: ` prefix already stripped).
    var text: String
    var color: PDFMarkColor?
    /// `/T`, the annotating author's display name.
    var author: String?
    /// `/M`, when the mark was last touched.
    var date: Date?
    /// True for a note parked outside the page box — legacy Reader's way of
    /// saying "this note is about the document, not about a place in it".
    var isDocumentLevel: Bool
    /// The page a note or mark belongs to, for ordering and for jumping to it.
    var pageIndex: Int

    init(id: UUID = UUID(), kind: PDFMarkKind, quads: [Quad] = [],
                text: String, color: PDFMarkColor? = nil, author: String? = nil,
                date: Date? = nil, isDocumentLevel: Bool = false, pageIndex: Int = 0) {
        self.id = id
        self.kind = kind
        self.quads = quads
        self.text = text
        self.color = color
        self.author = author
        self.date = date
        self.isDocumentLevel = isDocumentLevel
        self.pageIndex = pageIndex
    }

    /// The identity used to spot the same mark twice — legacy Reader re-added
    /// its notes on every save, so an imported file can carry three or four
    /// copies of one note, and re-exporting must not add a fifth.
    var dedupKey: String {
        let where_ = quads
            .map { "\($0.page):\(Int($0.rect.minX)),\(Int($0.rect.minY)),\(Int($0.rect.width)),\(Int($0.rect.height))" }
            .joined(separator: "|")
        let body = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return "\(kind.rawValue)#\(body)#\(where_)"
    }
}

// MARK: - Reading

/// Reads a PDF's marks out of its annotation layer.
nonisolated enum PDFMarkReader {

    /// The prefix legacy Reader put on every note's `/Contents`.
    static let notePrefix = "@annotation:"

    /// Every mark in the document, in page then reading order, de-duplicated.
    static func marks(in pdf: PDFDocument) -> [PDFMark] {
        var found: [PDFMark] = []
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            found.append(contentsOf: marks(on: page, pageIndex: index))
        }
        return deduplicated(found)
    }

    /// The marks on one page. `pageIndex` is passed in because a page does
    /// not know its own position without its document.
    static func marks(on page: PDFPage, pageIndex: Int) -> [PDFMark] {
        let pageBox = page.bounds(for: .cropBox)
        var found: [PDFMark] = []

        for annotation in page.annotations {
            guard let type = annotation.type,
                  let kind = PDFMarkKind(annotationType: type)
            else { continue }

            let raw = annotation.contents?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let body = kind == .note ? strippingNotePrefix(raw) : raw

            // A note with nothing in it is PDFKit furniture, not a mark. A
            // text mark with no contents is still real — the quads carry it.
            if kind == .note, body.isEmpty { continue }

            let quads = kind.marksText
                ? self.quads(of: annotation, pageIndex: pageIndex)
                : []
            if kind.marksText, quads.isEmpty { continue }

            found.append(PDFMark(
                kind: kind,
                quads: quads,
                text: body,
                color: color(of: annotation),
                author: annotation.userName?.isEmpty == false ? annotation.userName : nil,
                date: annotation.modificationDate,
                isDocumentLevel: kind == .note && !pageBox.intersects(annotation.bounds),
                pageIndex: pageIndex))
        }
        return found
    }

    /// `@annotation: Some note` → `Some note`. Left alone when absent, so a
    /// note written by Preview or Adobe imports just as happily.
    static func strippingNotePrefix(_ contents: String) -> String {
        guard contents.lowercased().hasPrefix(notePrefix) else { return contents }
        return String(contents.dropFirst(notePrefix.count))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The annotation's marked lines in page space. `quadrilateralPoints` is
    /// bounds-relative, so the bounds origin goes back on; four points make
    /// one line. Falls back to `bounds` for a mark written without quads.
    private static func quads(of annotation: PDFAnnotation, pageIndex: Int) -> [PDFMark.Quad] {
        let boxedPoints: [NSValue] = annotation.quadrilateralPoints ?? []
        let points = boxedPoints.map(unboxed)
        guard points.count >= 4 else {
            return annotation.bounds.isEmpty
                ? []
                : [PDFMark.Quad(page: pageIndex, rect: annotation.bounds)]
        }
        let origin = annotation.bounds.origin
        var result: [PDFMark.Quad] = []
        for start in stride(from: 0, to: points.count - 3, by: 4) {
            let corners = points[start..<(start + 4)].map {
                CGPoint(x: $0.x + origin.x, y: $0.y + origin.y)
            }
            let xs = corners.map(\.x), ys = corners.map(\.y)
            let rect = CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0,
                              width: (xs.max() ?? 0) - (xs.min() ?? 0),
                              height: (ys.max() ?? 0) - (ys.min() ?? 0))
            if !rect.isEmpty { result.append(PDFMark.Quad(page: pageIndex, rect: rect)) }
        }
        return result
    }

    /// The annotation's `/C` as plain sRGB. Read through CGColor so this stays
    /// free of AppKit and UIKit, and converted explicitly because a PDF may
    /// record its colour in any space.
    private static func color(of annotation: PDFAnnotation) -> PDFMarkColor? {
        let cg = annotation.color.cgColor
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = cg.converted(to: srgb, intent: .defaultIntent, options: nil),
              let components = converted.components, components.count >= 3
        else { return nil }
        // A fully transparent colour is PDFKit's "unset", not a real mark colour.
        if components.count >= 4, components[3] == 0 { return nil }
        return PDFMarkColor(red: Double(components[0]),
                            green: Double(components[1]),
                            blue: Double(components[2]))
    }

    /// Collapses repeats, keeping the earliest-dated copy of each — which is
    /// what makes a legacy file with four identical notes import as one.
    static func deduplicated(_ marks: [PDFMark]) -> [PDFMark] {
        var byKey: [String: PDFMark] = [:]
        var order: [String] = []
        for mark in marks {
            let key = mark.dedupKey
            guard let existing = byKey[key] else {
                byKey[key] = mark
                order.append(key)
                continue
            }
            let keepNew = (mark.date ?? .distantFuture) < (existing.date ?? .distantFuture)
            if keepNew { byKey[key] = mark }
        }
        return order.compactMap { byKey[$0] }
    }
}

// MARK: - Writing

/// Writes marks into a PDF's annotation layer in the legacy shape.
nonisolated enum PDFMarkWriter {

    /// Lays `marks` onto `pdf`, skipping any that are already there.
    ///
    /// Idempotent by design: re-running it does not accumulate duplicates,
    /// which is precisely the bug the legacy app had. Existing marks by other
    /// tools are left untouched — this only ever adds.
    @discardableResult
    static func apply(_ marks: [PDFMark], to pdf: PDFDocument) -> Int {
        var present = Set(PDFMarkReader.marks(in: pdf).map(\.dedupKey))
        var written = 0

        for mark in marks {
            guard !present.contains(mark.dedupKey) else { continue }
            present.insert(mark.dedupKey)
            written += write(mark, into: pdf) ? 1 : 0
        }
        return written
    }

    /// Takes every mark annotation out of an **in-memory** document, leaving
    /// links, form widgets, and everything else alone.
    ///
    /// Used right after importing: a PDF's own annotations are drawn by
    /// PDFKit, so once they have been read into the app's model the app has
    /// to become their only painter or every imported mark appears twice —
    /// once from the file and once from the model. Reader never saves over
    /// the library's PDFs, so this only ever affects the open copy.
    @discardableResult
    static func removeMarks(from pdf: PDFDocument) -> Int {
        var removed = 0
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            for annotation in page.annotations {
                guard let type = annotation.type else { continue }
                // Popups go too: each one is the companion of a `/Text` note
                // that has just been imported in its own right.
                let isPopup = type.caseInsensitiveCompare("popup") == .orderedSame
                guard isPopup || PDFMarkKind(annotationType: type) != nil else { continue }
                page.removeAnnotation(annotation)
                removed += 1
            }
        }
        return removed
    }

    /// Writes one mark, splitting it across pages if the selection did.
    private static func write(_ mark: PDFMark, into pdf: PDFDocument) -> Bool {
        guard mark.kind != .note else { return writeNote(mark, into: pdf) }

        var wrote = false
        // One annotation per page, carrying that page's lines as quads —
        // the shape legacy Reader used, and the shape PDF readers expect.
        let byPage = Dictionary(grouping: mark.quads, by: \.page)
        for (pageIndex, quads) in byPage.sorted(by: { $0.key < $1.key }) {
            guard pageIndex >= 0, pageIndex < pdf.pageCount,
                  let page = pdf.page(at: pageIndex)
            else { continue }
            let rects = quads.map(\.rect).filter { !$0.isEmpty }
            guard !rects.isEmpty else { continue }
            let bounds = rects.reduce(CGRect.null) { $0.union($1) }
            guard !bounds.isNull, !bounds.isEmpty else { continue }

            let annotation = PDFAnnotation(bounds: bounds, forType: mark.kind.subtype,
                                           withProperties: nil)
            annotation.quadrilateralPoints = quadValues(for: rects, relativeTo: bounds.origin)
            annotation.contents = mark.text
            stamp(annotation, from: mark)
            page.addAnnotation(annotation)
            wrote = true
        }
        return wrote
    }

    /// A note: a `/Text` annotation whose contents carry the `@annotation: `
    /// prefix, so legacy Reader recognises it. A note tied to a mark is
    /// parked at that mark's first line — better than legacy, which put every
    /// note off-page at the origin — and a document-level note keeps the
    /// legacy off-page position so the old app reads it the same way.
    private static func writeNote(_ mark: PDFMark, into pdf: PDFDocument) -> Bool {
        let pageIndex = min(max(mark.quads.first?.page ?? mark.pageIndex, 0),
                            max(pdf.pageCount - 1, 0))
        guard let page = pdf.page(at: pageIndex) else { return false }

        let anchor: CGRect
        if mark.isDocumentLevel || mark.quads.isEmpty {
            anchor = CGRect(x: 0, y: -24, width: 24, height: 24)
        } else if let first = mark.quads.first(where: { $0.page == pageIndex }) ?? mark.quads.first {
            anchor = CGRect(x: first.rect.minX, y: first.rect.maxY, width: 24, height: 24)
        } else {
            anchor = CGRect(x: 0, y: -24, width: 24, height: 24)
        }

        let note = PDFAnnotation(bounds: anchor, forType: .text, withProperties: nil)
        note.contents = "\(PDFMarkReader.notePrefix) \(mark.text)"
        stamp(note, from: mark)
        page.addAnnotation(note)

        // Legacy paired every note with a popup; reproduce it so the old
        // reader finds what it expects rather than synthesising its own.
        let popup = PDFAnnotation(bounds: CGRect(x: 4, y: 4, width: 72, height: 36),
                                  forType: .popup, withProperties: nil)
        popup.contents = note.contents
        page.addAnnotation(popup)
        return true
    }

    /// Author, date, and the opaque `/C`. The colour goes in as a plain
    /// number array via the annotation key, which keeps this file free of
    /// AppKit and UIKit (`PDFAnnotation.color` would demand a platform
    /// colour, and `setValue` refuses a CGColor).
    private static func stamp(_ annotation: PDFAnnotation, from mark: PDFMark) {
        if let author = mark.author, !author.isEmpty { annotation.userName = author }
        annotation.modificationDate = mark.date ?? Date()
        if let color = mark.color {
            annotation.setValue(color.components, forAnnotationKey: .color)
        }
    }

    /// Four corners per line, bounds-relative, in the order PDF expects:
    /// upper-left, upper-right, lower-left, lower-right.
    private static func quadValues(for rects: [CGRect], relativeTo origin: CGPoint) -> [NSValue] {
        rects.flatMap { rect -> [NSValue] in
            let r = rect.offsetBy(dx: -origin.x, dy: -origin.y)
            return [boxed(CGPoint(x: r.minX, y: r.maxY)),
                    boxed(CGPoint(x: r.maxX, y: r.maxY)),
                    boxed(CGPoint(x: r.minX, y: r.minY)),
                    boxed(CGPoint(x: r.maxX, y: r.minY))]
        }
    }
}
