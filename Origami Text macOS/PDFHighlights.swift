// Ported from reader_macos/Reader macOS and visionOS/Highlights.swift on
// 10 Dec 2026 (Frode: "merge Origami Text into Reader"). Its types carry a
// PDF prefix here — the shelf already has a PageNote, and this app's EPUB
// marks are W3C annotations of their own. The store is keyed by the PDF's
// content (SHA-256) in Application Support/PDF Marks rather than by a
// library card in a Record Store, so the same PDF anywhere keeps its marks.
import SwiftUI
import PDFKit

#if canImport(UIKit)
import UIKit
typealias PDFPlatformColor = UIColor
#elseif canImport(AppKit)
import AppKit
typealias PDFPlatformColor = NSColor
#endif

/// The kinds of highlight the reader can lay down. These mirror the old
/// Reader's highlight categories (the "View" submenu), each with the single
/// keyboard letter that made it and a colour. `highlight` is the plain
/// yellow marker; the rest carry meaning.
nonisolated enum PDFHighlightType: String, CaseIterable, Codable, Identifiable, Sendable {
    case highlight, important, quotable, great, disagree, languageIssue, problematic, whatIsThis

    var id: String { rawValue }

    var title: String {
        switch self {
        case .highlight: "Highlight"
        case .important: "Important"
        case .quotable: "Quotable"
        case .great: "Great"
        case .disagree: "Disagree"
        case .languageIssue: "Language Issue"
        case .problematic: "Problematic"
        case .whatIsThis: "What is this?"
        }
    }

    /// The single-key shortcut the old Reader used for this category.
    var key: String {
        switch self {
        case .highlight: "H"
        case .important: "I"
        case .quotable: "Q"
        case .great: "G"
        case .disagree: "D"
        case .languageIssue: "L"
        case .problematic: "P"
        case .whatIsThis: "/"
        }
    }

    /// The colour the category is *named* by — used for the inspector's dot,
    /// where a saturated swatch reads better than the pastel on the page.
    var color: Color {
        switch self {
        case .highlight: .yellow
        case .important: .red
        case .quotable: .green
        case .great: .blue
        case .disagree: .orange
        case .languageIssue: .purple
        case .problematic: .pink
        case .whatIsThis: .teal
        }
    }

    /// The colour written into the PDF, and painted on the page.
    ///
    /// Deliberately an **opaque pastel**, not a translucent saturated colour.
    /// Legacy Reader 6.7 wrote opaque pastels and let the annotation's
    /// appearance stream multiply them over the text — PDFKit emits
    /// `/BM /Multiply` for a highlight itself — so the words underneath stay
    /// crisp. Handing PDFKit a 35%-alpha colour instead fades the mark twice
    /// and reads nothing like a file marked up in the old app.
    ///
    /// Two of these are the exact values recovered from a 6.7-annotated PDF
    /// (`great` and `disagree`); the rest are pastels of the same hue, kept
    /// far enough apart in RGB that an imported colour can be matched back
    /// to its category.
    var markColor: PDFMarkColor {
        switch self {
        case .highlight:     PDFMarkColor(red: 1.000, green: 0.953, blue: 0.659)
        case .important:     PDFMarkColor(red: 1.000, green: 0.761, blue: 0.761)
        case .quotable:      PDFMarkColor(red: 0.761, green: 0.937, blue: 0.784)
        case .great:         PDFMarkColor(red: 0.776, green: 0.859, blue: 1.000)
        case .disagree:      PDFMarkColor(red: 1.000, green: 0.796, blue: 0.643)
        case .languageIssue: PDFMarkColor(red: 0.867, green: 0.788, blue: 0.961)
        case .problematic:   PDFMarkColor(red: 1.000, green: 0.788, blue: 0.894)
        case .whatIsThis:    PDFMarkColor(red: 0.722, green: 0.918, blue: 0.902)
        }
    }

    /// The platform colour PDFKit paints the annotation with.
    var annotationColor: PDFPlatformColor { markColor.platformColor }

    /// The category whose pastel is nearest `color`, or nil when nothing is
    /// close enough — a mark made in Preview or Adobe keeps its own colour
    /// rather than being forced into a category it never had.
    static func nearest(to color: PDFMarkColor, tolerance: Double = 0.22) -> PDFHighlightType? {
        let ranked = allCases
            .map { (type: $0, distance: color.distance(to: $0.markColor)) }
            .min { $0.distance < $1.distance }
        guard let ranked, ranked.distance <= tolerance else { return nil }
        return ranked.type
    }
}

nonisolated extension PDFMarkColor {
    /// The platform colour for this mark colour, fully opaque.
    var platformColor: PDFPlatformColor {
        PDFPlatformColor(red: red, green: green, blue: blue, alpha: 1)
    }

    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }

    /// Reads a platform colour back into plain sRGB components.
    init?(platformColor: PDFPlatformColor) {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = platformColor.cgColor.converted(to: srgb, intent: .defaultIntent,
                                                              options: nil),
              let parts = converted.components, parts.count >= 3
        else { return nil }
        self.init(red: Double(parts[0]), green: Double(parts[1]), blue: Double(parts[2]))
    }
}

/// One highlight the user made: the text it covers, its category, an
/// optional note, and where it sits — a rect per line, each tagged with its
/// page so a multi-line or multi-page selection re-draws faithfully.
nonisolated struct PDFHighlight: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var typeID: String
    var text: String
    var note: String?
    var regions: [Region]
    var createdAt = Date()
    /// Overrides the category's colour — either a mark the user picked a
    /// colour for themselves, or one that came out of the PDF itself
    /// carrying a colour that matches no category (a Preview or Adobe
    /// highlight, kept as it was rather than recoloured). Stored under the
    /// wire name `importedColor` so a sidecar written before the user could
    /// choose one still decodes with no migration.
    var customColor: PDFMarkColor?
    /// Whether this mark was read out of the PDF's own annotation layer or
    /// made here. Read marks are shown as belonging to the file.
    var fromDocument = false

    struct Region: Codable, Hashable, Sendable {
        var page: Int
        var rect: CGRect
    }

    private enum CodingKeys: String, CodingKey {
        case id, typeID, text, note, regions, createdAt
        case customColor = "importedColor"
        case fromDocument
    }

    init(id: UUID = UUID(), typeID: String, text: String, note: String? = nil,
         regions: [Region], createdAt: Date = Date(),
         customColor: PDFMarkColor? = nil, fromDocument: Bool = false) {
        self.id = id
        self.typeID = typeID
        self.text = text
        self.note = note
        self.regions = regions
        self.createdAt = createdAt
        self.customColor = customColor
        self.fromDocument = fromDocument
    }

    /// Decoded tolerantly so sidecars written before imported marks existed
    /// still open.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        typeID = try c.decodeIfPresent(String.self, forKey: .typeID) ?? PDFHighlightType.highlight.rawValue
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note)
        regions = try c.decodeIfPresent([Region].self, forKey: .regions) ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        customColor = try c.decodeIfPresent(PDFMarkColor.self, forKey: .customColor)
        fromDocument = try c.decodeIfPresent(Bool.self, forKey: .fromDocument) ?? false
    }

    var type: PDFHighlightType { PDFHighlightType(rawValue: typeID) ?? .highlight }
    var pageIndex: Int { regions.map(\.page).min() ?? 0 }

    // The reserved type ids — marks that are not a coloured category. The
    // last two exist so underlines and squiggly underlines made in another
    // reader survive a round trip rather than arriving as highlights.
    static let strikethroughTypeID = "strikethrough"
    static let underlineTypeID = "underline"
    static let squigglyTypeID = "squiggly"

    var isStrikethrough: Bool { typeID == Self.strikethroughTypeID }

    /// The kind of PDF annotation this mark is.
    var markKind: PDFMarkKind {
        switch typeID {
        case Self.strikethroughTypeID: .strikeOut
        case Self.underlineTypeID:     .underline
        case Self.squigglyTypeID:      .squiggly
        default:                       .highlight
        }
    }

    /// The PDFKit annotation subtype this mark draws as.
    var subtype: PDFAnnotationSubtype {
        switch markKind {
        case .strikeOut: .strikeOut
        case .underline: .underline
        case .squiggly:  PDFAnnotationSubtype(rawValue: "/Squiggly")
        default:         .highlight
        }
    }

    /// The colour written into the PDF and painted on the page: whatever the
    /// file said if this mark came from the file, else the category's pastel.
    /// A strikeout or underline is a line rather than a wash, so it keeps a
    /// saturated colour.
    var markColor: PDFMarkColor {
        if let customColor { return customColor }
        switch markKind {
        case .strikeOut, .underline, .squiggly:
            return PDFMarkColor(red: 0.85, green: 0.15, blue: 0.15)
        default:
            return type.markColor
        }
    }

    var drawColor: PDFPlatformColor { markColor.platformColor }

    /// The colour for the inspector's category dot.
    var swatch: Color {
        if let customColor { return customColor.swiftUIColor }
        return isStrikethrough ? .red : type.color
    }

    /// How the mark is named in a list — the category, or what it came in as.
    var kindTitle: String {
        switch typeID {
        case Self.strikethroughTypeID: "Strikethrough"
        case Self.underlineTypeID:     "Underline"
        case Self.squigglyTypeID:      "Squiggly"
        default:                       type.title
        }
    }
}

/// A note about the whole work rather than a place in it. Legacy Reader kept
/// these as `/Text` annotations parked off the page; Reader keeps them in the
/// sidecar and shows them in the reader's Info panel.
nonisolated struct PDFDocumentNote: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var text: String
    var createdAt = Date()
    /// True when the note was read out of the PDF rather than typed here.
    var fromDocument = false

    private enum CodingKeys: String, CodingKey { case id, text, createdAt, fromDocument }

    init(id: UUID = UUID(), text: String, createdAt: Date = Date(), fromDocument: Bool = false) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.fromDocument = fromDocument
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        fromDocument = try c.decodeIfPresent(Bool.self, forKey: .fromDocument) ?? false
    }
}

/// A note pinned to a point on a page — a real PDF `/Text` annotation, as
/// Preview or Acrobat place one. Distinct from `DocumentAnnotations`' own
/// whole-document/passage notes, which are W3C Web Annotations kept in a
/// JSON-LD sidecar, not a PDF-native mark.
nonisolated struct PDFPageNote: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var page: Int
    var point: CGPoint
    var text: String
    var createdAt = Date()

    private enum CodingKeys: String, CodingKey { case id, page, point, text, createdAt }

    init(id: UUID = UUID(), page: Int, point: CGPoint, text: String, createdAt: Date = Date()) {
        self.id = id
        self.page = page
        self.point = point
        self.text = text
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        page = try c.decodeIfPresent(Int.self, forKey: .page) ?? 0
        point = try c.decodeIfPresent(CGPoint.self, forKey: .point) ?? .zero
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

/// A drawing laid on a page with the markup tools — Preview's sketch,
/// shapes, text boxes and signatures (10 Dec 2026, Frode: "build all of
/// the capabilities currently missing"). Kept in the sidecar like every
/// other mark, so the PDF itself is never written to; Save Annotated Copy
/// and Export bake them in as the PDF's own `/Ink`, `/Square`, `/Circle`,
/// `/Line` and `/FreeText` annotations, which any reader shows.
nonisolated struct PDFDrawing: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case ink, rectangle, oval, line, arrow, text, signature
    }

    var id = UUID()
    var kind: Kind
    var page: Int
    /// Page space: the box the drawing stands in.
    var bounds: CGRect
    /// Ink and signatures: each stroke's points, in page space. A line or
    /// an arrow: one stroke of two points, start and end.
    var strokes: [[CGPoint]] = []
    var stroke: PDFMarkColor
    var fill: PDFMarkColor?
    var lineWidth: Double = 2
    /// A text box's words.
    var text: String?
    var fontSize: Double = 14
    var createdAt = Date()
    /// Read out of the PDF's own annotation layer rather than drawn here.
    var fromDocument = false

    private enum CodingKeys: String, CodingKey {
        case id, kind, page, bounds, strokes, stroke, fill, lineWidth, text, fontSize, createdAt, fromDocument
    }

    init(id: UUID = UUID(), kind: Kind, page: Int, bounds: CGRect, strokes: [[CGPoint]] = [],
         stroke: PDFMarkColor, fill: PDFMarkColor? = nil, lineWidth: Double = 2,
         text: String? = nil, fontSize: Double = 14, createdAt: Date = Date(),
         fromDocument: Bool = false) {
        self.id = id
        self.kind = kind
        self.page = page
        self.bounds = bounds
        self.strokes = strokes
        self.stroke = stroke
        self.fill = fill
        self.lineWidth = lineWidth
        self.text = text
        self.fontSize = fontSize
        self.createdAt = createdAt
        self.fromDocument = fromDocument
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .ink
        page = try c.decodeIfPresent(Int.self, forKey: .page) ?? 0
        bounds = try c.decodeIfPresent(CGRect.self, forKey: .bounds) ?? .zero
        strokes = try c.decodeIfPresent([[CGPoint]].self, forKey: .strokes) ?? []
        stroke = try c.decodeIfPresent(PDFMarkColor.self, forKey: .stroke)
            ?? PDFMarkColor(red: 0.85, green: 0.15, blue: 0.15)
        fill = try c.decodeIfPresent(PDFMarkColor.self, forKey: .fill)
        lineWidth = try c.decodeIfPresent(Double.self, forKey: .lineWidth) ?? 2
        text = try c.decodeIfPresent(String.self, forKey: .text)
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 14
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        fromDocument = try c.decodeIfPresent(Bool.self, forKey: .fromDocument) ?? false
    }

    /// The same drawing moved by an offset on its page.
    func offsetBy(dx: CGFloat, dy: CGFloat) -> PDFDrawing {
        var moved = self
        moved.bounds = bounds.offsetBy(dx: dx, dy: dy)
        moved.strokes = strokes.map { $0.map { CGPoint(x: $0.x + dx, y: $0.y + dy) } }
        return moved
    }

    var title: String {
        switch kind {
        case .ink:       "Sketch"
        case .rectangle: "Rectangle"
        case .oval:      "Oval"
        case .line:      "Line"
        case .arrow:     "Arrow"
        case .text:      "Text"
        case .signature: "Signature"
        }
    }
}

/// A page kept to come back to — Preview's Bookmarks (⌘D).
nonisolated struct PDFBookmark: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var page: Int
    var title: String
    var createdAt = Date()

    private enum CodingKeys: String, CodingKey { case id, page, title, createdAt }

    init(id: UUID = UUID(), page: Int, title: String, createdAt: Date = Date()) {
        self.id = id
        self.page = page
        self.title = title
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        page = try c.decodeIfPresent(Int.self, forKey: .page) ?? 0
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

/// Where one page of the reading comes from, once the reader has taken
/// pages out, put blank ones in, brought pages in from another PDF or moved
/// them about (Preview's page editing, 10 Dec 2026). The PDF itself is
/// never rewritten: the reading is rebuilt from this list each time it
/// opens, and Export writes the result as a PDF of its own.
nonisolated struct PDFPageSource: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case original, blank, inserted }

    var kind: Kind
    /// The page's index in the original PDF, or in the inserted file.
    var index: Int = 0
    /// A blank page's size, in points.
    var size: CGSize?
    /// The inserted pages' file, by name, in PDF Marks/Inserted Pages.
    var file: String?

    static func original(_ index: Int) -> PDFPageSource { PDFPageSource(kind: .original, index: index) }
    static func blank(_ size: CGSize) -> PDFPageSource { PDFPageSource(kind: .blank, size: size) }
    static func inserted(_ file: String, _ index: Int) -> PDFPageSource {
        PDFPageSource(kind: .inserted, index: index, file: file)
    }

    /// Where pages brought in from other PDFs are kept, each file a copy
    /// taken when it was brought in.
    static var insertedFolder: URL {
        PDFHighlightStore.folder.appendingPathComponent("Inserted Pages", isDirectory: true)
    }

    /// Rebuilds `pdf`'s pages in `order`. The original's pages are taken
    /// as they are (their own annotations with them); a blank page is made
    /// at its size; an inserted page is read from its kept copy. A source
    /// that can no longer be found is left out rather than failing the open.
    static func apply(_ order: [PDFPageSource], to pdf: PDFDocument) {
        let originals = (0..<pdf.pageCount).compactMap { pdf.page(at: $0) }
        var insertedFiles: [String: PDFDocument] = [:]
        var pages: [PDFPage] = []
        for source in order {
            switch source.kind {
            case .original:
                if source.index >= 0, source.index < originals.count { pages.append(originals[source.index]) }
            case .blank:
                let page = PDFPage()
                let size = source.size ?? CGSize(width: 612, height: 792)
                page.setBounds(CGRect(origin: .zero, size: size), for: .mediaBox)
                pages.append(page)
            case .inserted:
                guard let name = source.file else { continue }
                if insertedFiles[name] == nil {
                    insertedFiles[name] = PDFDocument(url: insertedFolder.appendingPathComponent(name))
                }
                if let page = insertedFiles[name]?.page(at: source.index)?.copy() as? PDFPage {
                    pages.append(page)
                }
            }
        }
        guard !pages.isEmpty else { return }
        while pdf.pageCount > 0 { pdf.removePage(at: pdf.pageCount - 1) }
        for (index, page) in pages.enumerated() { pdf.insert(page, at: index) }
    }
}

/// Everything the reader remembers about one work's markup.
nonisolated struct PDFMarkup: Codable, Sendable, Equatable {
    var highlights: [PDFHighlight] = []
    var notes: [PDFDocumentNote] = []
    var pageNotes: [PDFPageNote] = []
    /// Sketches, shapes, text boxes and signatures (the markup tools).
    var drawings: [PDFDrawing] = []
    var bookmarks: [PDFBookmark] = []
    /// A page turned the reader's way, by its 0-based index (as a string,
    /// for plain JSON): the page's whole rotation in degrees. Shown each
    /// time the PDF opens; the file itself is never turned.
    var rotations: [String: Int] = [:]
    /// A page cropped the reader's way: its new crop box, in page space.
    var crops: [String: CGRect] = [:]
    /// The reading's pages, once the reader has rearranged them; nil while
    /// they are the PDF's own, in its own order. Every page index above
    /// counts pages in this order.
    var pageOrder: [PDFPageSource]?

    var isEmpty: Bool {
        highlights.isEmpty && notes.isEmpty && pageNotes.isEmpty && drawings.isEmpty
            && bookmarks.isEmpty && rotations.isEmpty && crops.isEmpty && pageOrder == nil
    }

    private enum CodingKeys: String, CodingKey {
        case highlights, notes, pageNotes, drawings, bookmarks, rotations, crops, pageOrder
    }

    init(highlights: [PDFHighlight] = [], notes: [PDFDocumentNote] = [], pageNotes: [PDFPageNote] = []) {
        self.highlights = highlights
        self.notes = notes
        self.pageNotes = pageNotes
    }

    /// Any key may be missing — a sidecar written before page notes existed
    /// holds no `pageNotes` key, and must not fail to decode.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        highlights = try c.decodeIfPresent([PDFHighlight].self, forKey: .highlights) ?? []
        notes = try c.decodeIfPresent([PDFDocumentNote].self, forKey: .notes) ?? []
        pageNotes = try c.decodeIfPresent([PDFPageNote].self, forKey: .pageNotes) ?? []
        drawings = try c.decodeIfPresent([PDFDrawing].self, forKey: .drawings) ?? []
        bookmarks = try c.decodeIfPresent([PDFBookmark].self, forKey: .bookmarks) ?? []
        rotations = try c.decodeIfPresent([String: Int].self, forKey: .rotations) ?? [:]
        crops = try c.decodeIfPresent([String: CGRect].self, forKey: .crops) ?? [:]
        pageOrder = try c.decodeIfPresent([PDFPageSource].self, forKey: .pageOrder)
    }

    /// The markup after the pages were rearranged: `newIndex` answers where
    /// an old page now stands, or nil for a page taken out — whose marks go
    /// with it.
    func remapped(_ newIndex: (Int) -> Int?) -> PDFMarkup {
        var result = self
        result.highlights = highlights.compactMap { highlight in
            var moved = highlight
            moved.regions = highlight.regions.compactMap { region in
                newIndex(region.page).map { PDFHighlight.Region(page: $0, rect: region.rect) }
            }
            return moved.regions.isEmpty ? nil : moved
        }
        result.pageNotes = pageNotes.compactMap { note in
            guard let page = newIndex(note.page) else { return nil }
            var moved = note
            moved.page = page
            return moved
        }
        result.drawings = drawings.compactMap { drawing in
            guard let page = newIndex(drawing.page) else { return nil }
            var moved = drawing
            moved.page = page
            return moved
        }
        result.bookmarks = bookmarks.compactMap { bookmark in
            guard let page = newIndex(bookmark.page) else { return nil }
            var moved = bookmark
            moved.page = page
            return moved
        }
        func remapKeys<Value>(_ dictionary: [String: Value]) -> [String: Value] {
            var out: [String: Value] = [:]
            for (key, value) in dictionary {
                if let old = Int(key), let page = newIndex(old) { out[String(page)] = value }
            }
            return out
        }
        result.rotations = remapKeys(rotations)
        result.crops = remapKeys(crops)
        return result
    }
}

/// Where a PDF's highlights are kept: a plain-JSON sidecar
/// `<sha256>.highlights.json` in Application Support/PDF Marks, named by the
/// SHA-256 of the PDF's bytes — the same hex Reader used for a card's
/// `contentHash`, so a sidecar copied over from Reader's Record Store is
/// found as it is (10 Dec 2026). The PDF itself is never touched —
/// highlights are re-applied to the in-memory document each time it opens,
/// and only written into a PDF when the reader explicitly asks for a copy
/// with the annotations baked in (see `PDFAnnotationBridge.export`).
nonisolated enum PDFHighlightStore {
    /// Application Support/PDF Marks — the marks and the whole-document
    /// notes (`<sha256>.annotations.jsonld`) both live here.
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("PDF Marks", isDirectory: true)
    }

    static func url(for contentHash: String, in storeFolder: URL = folder) -> URL {
        storeFolder.appendingPathComponent(contentHash + ".highlights.json")
    }

    /// Loads a PDF's markup. Sidecars written before document notes existed
    /// hold a bare array of highlights, so both shapes are accepted.
    ///
    /// Dates are read as ISO 8601, the way `save` writes them. Reader read
    /// them back with the default (numeric) strategy, which fails on every
    /// sidecar holding a mark — so the plain decoder is kept only as the
    /// fallback for files written some other way (10 Dec 2026).
    static func load(for contentHash: String, in storeFolder: URL = folder) -> PDFMarkup {
        let fileURL = url(for: contentHash, in: storeFolder)
        guard let data = try? Data(contentsOf: fileURL) else { return PDFMarkup() }
        let iso = JSONDecoder()
        iso.dateDecodingStrategy = .iso8601
        for decoder in [iso, JSONDecoder()] {
            if let markup = try? decoder.decode(PDFMarkup.self, from: data) {
                return markup
            }
            if let highlights = try? decoder.decode([PDFHighlight].self, from: data) {
                return PDFMarkup(highlights: highlights)
            }
        }
        return PDFMarkup()
    }

    /// Writes a PDF's markup, or removes the sidecar when nothing is left.
    /// **False when the marks did not reach the disk.** The caller owes the
    /// reader that truth: a highlight that silently fails to save is a
    /// highlight lost.
    @discardableResult
    static func save(_ markup: PDFMarkup, for contentHash: String, in storeFolder: URL = folder) -> Bool {
        let fileURL = url(for: contentHash, in: storeFolder)
        do {
            try FileManager.default.createDirectory(at: storeFolder, withIntermediateDirectories: true)
            guard !markup.isEmpty else {
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    try FileManager.default.removeItem(at: fileURL)
                }
                return true
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(markup)
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
