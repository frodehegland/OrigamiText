// Ported from reader_macos/Reader macOS and visionOS/AnnotationBridge.swift
// on 10 Dec 2026 (Frode: "merge Origami Text into Reader"). The sidecar it
// speaks of is now the one in Application Support/PDF Marks, keyed by the
// PDF's SHA-256; nothing else changed.
import Foundation
import PDFKit

/// Moves markup between Reader's sidecar model and a PDF's own annotation
/// layer, in the shape legacy Reader 6.7 used.
///
/// The sidecar stays the source of truth — the PDFs being read are never
/// written to, which is what lets them live in a read-only or iCloud
/// folder. This type is the two doors in that wall:
///
///  * `imported(from:)` reads what a file already carries, so a PDF marked
///    up in Reader 6.7 (or in Preview, or Adobe) opens with its marks in
///    place rather than looking blank;
///  * `export(_:of:to:)` writes a copy with the marks baked in, for sharing
///    or for round-tripping back into Author.
nonisolated enum PDFAnnotationBridge {

    // MARK: - Importing

    /// The markup a PDF already carries, as Reader's own model.
    ///
    /// Categories are recovered from colour, because that is the only place
    /// legacy Reader recorded them. A colour that matches no category is kept
    /// verbatim on the mark instead of being snapped to the nearest one, so a
    /// yellow Preview highlight stays a yellow Preview highlight.
    static func imported(from pdf: PDFDocument) -> PDFMarkup {
        var markup = PDFMarkup()
        for mark in PDFMarkReader.marks(in: pdf) {
            switch mark.kind {
            case .note:
                markup.notes.append(PDFDocumentNote(text: mark.text,
                                                 createdAt: mark.date ?? Date(),
                                                 fromDocument: true))
            case .highlight, .underline, .strikeOut, .squiggly:
                if let highlight = highlight(from: mark) {
                    markup.highlights.append(highlight)
                }
            }
        }
        return markup
    }

    /// One text mark as a `PDFHighlight`.
    private static func highlight(from mark: PDFMark) -> PDFHighlight? {
        guard !mark.quads.isEmpty else { return nil }

        let typeID: String
        var customColor: PDFMarkColor?

        switch mark.kind {
        case .strikeOut: typeID = PDFHighlight.strikethroughTypeID
        case .underline: typeID = PDFHighlight.underlineTypeID
        case .squiggly:  typeID = PDFHighlight.squigglyTypeID
        default:
            // A highlight's colour *is* its category, so far as the file says.
            if let color = mark.color, let matched = PDFHighlightType.nearest(to: color) {
                typeID = matched.rawValue
            } else {
                typeID = PDFHighlightType.highlight.rawValue
                customColor = mark.color
            }
        }

        return PDFHighlight(typeID: typeID,
                         text: mark.text,
                         regions: mark.quads.map { .init(page: $0.page, rect: $0.rect) },
                         createdAt: mark.date ?? Date(),
                         customColor: customColor,
                         fromDocument: true)
    }

    /// Folds a PDF's own markup into what Reader already has for the work.
    ///
    /// The sidecar wins on conflict — it is the source of truth and the user
    /// has been editing it — so a mark already known is left alone and only
    /// genuinely new ones are added. Without this, every open would duplicate
    /// every imported mark.
    static func merging(_ existing: PDFMarkup, with fromFile: PDFMarkup) -> PDFMarkup {
        var result = existing

        let knownMarks = Set(existing.highlights.map(identity))
        for highlight in fromFile.highlights where !knownMarks.contains(identity(highlight)) {
            result.highlights.append(highlight)
        }

        let knownNotes = Set(existing.notes.map { squashed($0.text) })
        for note in fromFile.notes where !knownNotes.contains(squashed(note.text)) {
            result.notes.append(note)
        }
        // `fromFile` never carries page notes — `imported(from:)` has no
        // case for a user-placed sticky, so `result.pageNotes` is simply
        // `existing.pageNotes`, carried over with the rest of `result`.

        // Drawings read out of the file (the Mac's markup tools take a
        // PDF's own sketches, shapes and text boxes in) join the same way:
        // only those Reader does not already hold.
        let knownDrawings = Set(existing.drawings.map(identity))
        for drawing in fromFile.drawings where !knownDrawings.contains(identity(drawing)) {
            result.drawings.append(drawing)
        }
        return result
    }

    /// What makes two marks "the same mark": the kind, the words, and the
    /// places. Ids cannot be used — a mark read from the file gets a fresh
    /// one on every open.
    private static func identity(_ highlight: PDFHighlight) -> String {
        let places = highlight.regions
            .map { "\($0.page):\(Int($0.rect.minX)),\(Int($0.rect.minY)),\(Int($0.rect.width))" }
            .joined(separator: "|")
        return "\(highlight.typeID)#\(squashed(highlight.text))#\(places)"
    }

    private static func identity(_ drawing: PDFDrawing) -> String {
        let box = drawing.bounds
        return "\(drawing.kind.rawValue)#\(drawing.page):\(Int(box.minX)),\(Int(box.minY)),\(Int(box.width)),\(Int(box.height))#\(squashed(drawing.text ?? ""))"
    }

    private static func squashed(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - Exporting

    /// Writes a copy of the PDF at `source` with `markup` baked into its
    /// annotation layer, in legacy Reader's shape.
    ///
    /// A note attached to a highlight is written as a `/Text` annotation
    /// anchored at that highlight's first line — better than legacy, which
    /// parked every note off-page — while a document-level note keeps the
    /// legacy off-page position so the old app reads it the same way. Both
    /// carry the `@annotation: ` prefix that marks them as Reader's.
    ///
    /// The copy's annotation layer is made to mirror the sidecar exactly: the
    /// marks already in the file are cleared first, then Reader's are written.
    /// Anything that is not a mark — links, form fields, the page content
    /// itself — is untouched.
    ///
    /// Clearing first matters for two reasons. A mark deleted in Reader would
    /// otherwise come back, because the source file still holds it and an
    /// add-only export cannot take anything away. And a legacy file's
    /// duplicated notes would be carried over wholesale instead of being
    /// tidied into the one note they always meant.
    @discardableResult
    static func export(_ markup: PDFMarkup, of source: URL, to destination: URL,
                       author: String?) throws -> Int {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }

        guard let pdf = PDFDocument(url: source) else {
            throw PDFAnnotationExportError.cannotOpenSource
        }
        PDFMarkWriter.removeMarks(from: pdf)
        let written = PDFMarkWriter.apply(marks(for: markup, author: author), to: pdf)
        guard pdf.write(to: destination) else {
            throw PDFAnnotationExportError.cannotWriteDestination
        }
        return written
    }

    /// Reader's markup as PDF marks, notes included.
    static func marks(for markup: PDFMarkup, author: String?) -> [PDFMark] {
        var marks: [PDFMark] = []

        for highlight in markup.highlights {
            let quads = highlight.regions.map { PDFMark.Quad(page: $0.page, rect: $0.rect) }
            guard !quads.isEmpty else { continue }
            marks.append(PDFMark(kind: highlight.markKind,
                                 quads: quads,
                                 text: highlight.text,
                                 color: highlight.markColor,
                                 author: author,
                                 date: highlight.createdAt,
                                 pageIndex: highlight.pageIndex))

            // A note on a highlight rides along as its own anchored note.
            if let note = highlight.note?.trimmingCharacters(in: .whitespacesAndNewlines),
               !note.isEmpty {
                marks.append(PDFMark(kind: .note,
                                     quads: quads,
                                     text: note,
                                     author: author,
                                     date: highlight.createdAt,
                                     isDocumentLevel: false,
                                     pageIndex: highlight.pageIndex))
            }
        }

        for note in markup.notes {
            let text = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            marks.append(PDFMark(kind: .note, text: text, author: author,
                                 date: note.createdAt, isDocumentLevel: true))
        }

        // A sticky note, anchored at its own point on its own page — unlike
        // the notes above, which are either parked off-page or anchored to
        // a highlight's own quads. Reopening an exported copy cannot tell
        // this apart from an ordinary on-page note (both are `/Text` with
        // no further marker), so it comes back as one — the same way a
        // highlight's own note already does.
        for sticky in markup.pageNotes {
            let text = sticky.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let quad = PDFMark.Quad(page: sticky.page,
                                    rect: CGRect(origin: sticky.point, size: CGSize(width: 24, height: 24)))
            marks.append(PDFMark(kind: .note, quads: [quad], text: text, author: author,
                                 date: sticky.createdAt, isDocumentLevel: false, pageIndex: sticky.page))
        }
        return marks
    }
}

nonisolated enum PDFAnnotationExportError: LocalizedError {
    case cannotOpenSource
    case cannotWriteDestination

    var errorDescription: String? {
        switch self {
        case .cannotOpenSource:      "Reader could not open this document to copy it."
        case .cannotWriteDestination: "Reader could not write the annotated copy."
        }
    }
}
