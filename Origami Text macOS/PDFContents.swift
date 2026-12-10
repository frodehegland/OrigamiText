// Ported from reader_macos/AugmentedLibraryCore/DocumentContents.swift on
// 10 Dec 2026 (Frode: "merge Origami Text into Reader"). Its types carry a
// PDF prefix here: the EPUB importer already has a TOCEntry of its own.
import Foundation
import PDFKit

// A document's table of contents, from whichever source the document offers.
//
// Two sources, in order of trust:
//
//  1. the PDF's own `/Outlines` tree — the standard bookmark outline, which
//     already carries a destination per entry, so jumping is exact;
//  2. Visual-Meta's `@{document-headings}` section — a flat run of `@heading`
//     records that Author writes at the back of every document it exports.
//     These carry no destination, so each heading's page is found by looking
//     for its text in the body.
//
// The model is deliberately neutral about format so the Origami/EPUB reader
// can produce the same tree from its own headings when it is ported.

// MARK: - Model

/// One line of a table of contents.
nonisolated struct PDFTOCEntry: Identifiable, Sendable, Hashable {
    var id: UUID
    var title: String
    /// 1-based depth, so a chapter is 1 and its sections are 2.
    var level: Int
    /// Where it starts, or nil when the source gave no resolvable place.
    var pageIndex: Int?
    var children: [PDFTOCEntry]
    /// An author's note attached to the heading — Visual-Meta's `note` field.
    var note: String?

    init(id: UUID = UUID(), title: String, level: Int, pageIndex: Int? = nil,
                children: [PDFTOCEntry] = [], note: String? = nil) {
        self.id = id
        self.title = title
        self.level = level
        self.pageIndex = pageIndex
        self.children = children
        self.note = note
    }

    /// The entry and all its descendants, depth first — for a flat list view.
    var flattened: [PDFTOCEntry] {
        [self] + children.flatMap(\.flattened)
    }
}

/// Where a table of contents came from, so the reader can say so rather than
/// leaving the user guessing why one document has contents and another doesn't.
nonisolated enum PDFTOCSource: String, Sendable {
    case pdfOutline
    case visualMeta
    case none

    var label: String {
        switch self {
        case .pdfOutline: "Table of Contents"
        case .visualMeta: "Headings (Visual-Meta)"
        case .none:       "No Contents"
        }
    }
}

/// A document's contents and where they were found.
nonisolated struct PDFDocumentTOC: Sendable {
    let entries: [PDFTOCEntry]
    let source: PDFTOCSource

    static let empty = PDFDocumentTOC(entries: [], source: .none)
    var isEmpty: Bool { entries.isEmpty }
}

// MARK: - Extraction

nonisolated enum PDFContents {

    /// The best contents the PDF offers: its outline if it has one, else its
    /// Visual-Meta headings, else nothing. Text extraction makes this slow
    /// enough to deserve a background queue on a long document.
    static func contents(of pdf: PDFDocument,
                               visualMeta: PDFVisualMeta.Harvest? = nil) -> PDFDocumentTOC {
        let outline = outlineContents(of: pdf)
        if !outline.isEmpty { return outline }

        let harvest = visualMeta ?? PDFVisualMeta.harvest(in: pdf)
        if let harvest {
            let headings = visualMetaContents(from: harvest, in: pdf)
            if !headings.isEmpty { return headings }
        }
        return .empty
    }

    // MARK: PDF outline

    /// The `/Outlines` tree, which most typeset papers and books carry.
    static func outlineContents(of pdf: PDFDocument) -> PDFDocumentTOC {
        guard let root = pdf.outlineRoot, root.numberOfChildren > 0 else { return .empty }
        let entries = children(of: root, in: pdf, level: 1)
        return entries.isEmpty ? .empty : PDFDocumentTOC(entries: entries, source: .pdfOutline)
    }

    private static func children(of node: PDFOutline, in pdf: PDFDocument,
                                 level: Int) -> [PDFTOCEntry] {
        // Outlines can nest arbitrarily deep, and a malformed one can nest
        // absurdly; stop well before that becomes a stack problem.
        guard level <= 12 else { return [] }
        var entries: [PDFTOCEntry] = []
        for index in 0..<node.numberOfChildren {
            guard let child = node.child(at: index) else { continue }
            let title = (child.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let page = child.destination?.page.map { pdf.index(for: $0) }
            let nested = children(of: child, in: pdf, level: level + 1)
            guard !title.isEmpty || !nested.isEmpty else { continue }
            entries.append(PDFTOCEntry(title: title.isEmpty ? "Untitled" : title,
                                    level: level, pageIndex: page, children: nested))
        }
        return entries
    }

    // MARK: Visual-Meta headings

    /// The `@{document-headings}` section, nested by its `level1`…`level6`
    /// fields and given pages by finding each heading's text in the body.
    static func visualMetaContents(from harvest: PDFVisualMeta.Harvest,
                                          in pdf: PDFDocument) -> PDFDocumentTOC {
        let records = harvest.headingRecords
        guard !records.isEmpty else { return .empty }

        let flat: [(title: String, level: Int, note: String?)] = records.compactMap { record in
            let name = record.fields["name"]?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { return nil }
            return (name, headingLevel(record.fields["level"]), record.fields["note"])
        }
        guard !flat.isEmpty else { return .empty }

        let pages = resolvePages(for: flat.map(\.title), in: pdf)
        let entries = nest(flat.enumerated().map { index, heading in
            PDFTOCEntry(title: heading.title, level: heading.level,
                     pageIndex: pages[index], note: heading.note)
        })
        return entries.isEmpty ? .empty : PDFDocumentTOC(entries: entries, source: .visualMeta)
    }

    /// `level3` → 3. A bare `3` reads too, and anything unreadable is a
    /// top-level heading rather than a dropped one.
    private static func headingLevel(_ value: String?) -> Int {
        guard let value else { return 1 }
        let digits = value.filter(\.isNumber)
        return min(max(Int(digits) ?? 1, 1), 6)
    }

    /// Turns a flat, level-tagged run into a tree. A heading that jumps
    /// inward by more than one level (a document that skips `level2`) simply
    /// nests under its nearest open ancestor rather than being dropped.
    static func nest(_ flat: [PDFTOCEntry]) -> [PDFTOCEntry] {
        var roots: [PDFTOCEntry] = []
        // The path of indices from the root down to the current entry.
        var stack: [PDFTOCEntry] = []

        func attach(_ entry: PDFTOCEntry) {
            if stack.isEmpty {
                roots.append(entry)
            } else {
                stack[stack.count - 1].children.append(entry)
            }
        }
        // Rebuild by unwinding the stack: the last-closed subtree gets folded
        // into its parent before the next sibling opens.
        func unwind(to level: Int) {
            while let last = stack.last, last.level >= level {
                stack.removeLast()
                attach(last)
            }
        }

        for entry in flat {
            unwind(to: entry.level)
            stack.append(entry)
        }
        unwind(to: 1)
        return roots
    }

    /// Each heading's first page in the body. Headings are matched in order
    /// and the search only ever moves forward, which both keeps the contents
    /// monotonic and stops a heading matching its own copy in the
    /// Visual-Meta appendix at the back of the document.
    private static func resolvePages(for titles: [String], in pdf: PDFDocument) -> [Int?] {
        // Whitespace is stripped from both sides of the comparison so a
        // heading broken across two lines by the typesetter still matches.
        let pages: [String] = (0..<pdf.pageCount).map { index in
            squashed(pdf.page(at: index)?.string ?? "")
        }
        var result: [Int?] = []
        var from = 0
        for title in titles {
            let needle = squashed(title)
            guard !needle.isEmpty else { result.append(nil); continue }
            if let found = pages[from...].firstIndex(where: { $0.contains(needle) }) {
                result.append(found)
                from = found
            } else if let found = pages.firstIndex(where: { $0.contains(needle) }) {
                result.append(found)
            } else {
                result.append(nil)
            }
        }
        return result
    }

    /// Lowercased with every space, newline, and PDF extraction artefact
    /// removed — the form used only for matching, never for display.
    private static func squashed(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "\u{FFFC}", with: "")
            .replacingOccurrences(of: "\u{00B6}", with: "")
            .filter { !$0.isWhitespace }
    }
}
