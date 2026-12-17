import AVFoundation
import CryptoKit
import Speech
import Foundation
import NaturalLanguage
import SwiftUI

// Ported from Knowledge Space's OrigamiReading.swift (itself from
// Augmented Library) — the Origami reading mode's UI-free
// underpinnings: the view styles a document can be read in, the
// context-menu actions a reader can invoke, the section structure
// derived from a body's headings, and the citation a paragraph travels
// as when copied. All value types, every piece testable without a
// window. Origami Text adaptations: no excerptOf (this library keeps
// whole books), and BibTeX records bridge through this app's own
// BibTeXParser. Keep the shared parts synced; a fix here should be
// carried back.

/// A BibTeX entry parsed just enough to read it — entry type, key, and
/// the display fields; the verbatim text remains the record. Bridged
/// from this app's BibTeXParser so both speak the same grammar.
nonisolated struct BibTeXRecord: Sendable {
    let raw: String
    let entryType: String
    let key: String
    let fields: [String: String]

    // Display accessors are TeX-cleaned: the raw record keeps its
    // accents as commands (F\'elix), but no screen ever shows one —
    // every surface reading a cited work through this bridge (citation
    // cards, the Books shelf, Lineage) gets "Félix".
    var author: String {
        BibTeXParser.displayText(fields["author"] ?? fields["editor"] ?? "")
    }
    var title: String { BibTeXParser.displayText(fields["title"] ?? "") }
    var year: String { BibTeXParser.displayText(fields["year"] ?? "") }

    /// True for the book-shaped entry types.
    var isBook: Bool { entryType.localizedCaseInsensitiveContains("book") }

    /// The Books shelf's rule: a book as the record says, or a work
    /// with an ISBN and no DOI.
    var shelvesAsBook: Bool {
        if isBook { return true }
        return fields["isbn"] != nil && fields["doi"] == nil
    }

    /// Authors as "First Last, First Last" for display; BibTeX's
    /// "Last, First" and "First Last" forms both read correctly.
    var displayAuthors: String {
        author.components(separatedBy: " and ")
            .map { name -> String in
                let parts = name.components(separatedBy: ",")
                guard parts.count == 2 else {
                    return name.trimmingCharacters(in: .whitespaces)
                }
                let last = parts[0].trimmingCharacters(in: .whitespaces)
                let first = parts[1].trimmingCharacters(in: .whitespaces)
                return first.isEmpty ? last : "\(first) \(last)"
            }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    /// The record's own way out to the work on the web: its DOI, else
    /// its URL field.
    var webURL: URL? {
        if let doi = fields["doi"], !doi.isEmpty {
            return URL(string: doi.hasPrefix("http") ? doi : "https://doi.org/\(doi)")
        }
        return fields["url"].flatMap(URL.init(string:))
    }

    /// The citation sentence for this record (without an address).
    var citationSentence: String {
        var sentence = "\u{201C}\(title.isEmpty ? "Untitled" : title)\u{201D}"
        let credit = [displayAuthors, year].filter { !$0.isEmpty }.joined(separator: ", ")
        if !credit.isEmpty { sentence += " (\(credit))" }
        return sentence
    }

    /// Every entry found in a text — tolerant: what does not parse is
    /// skipped.
    static func records(in text: String) -> [BibTeXRecord] {
        BibTeXParser.parse(text.trimmingCharacters(in: .whitespacesAndNewlines)).map {
            BibTeXRecord(raw: $0.raw, entryType: $0.type, key: $0.key, fields: $0.fields)
        }
    }
}

/// How the document is laid out for reading. The raw values are the
/// persisted form (`@AppStorage`), shared across platforms so a style
/// chosen on the Mac greets the reader on the Vision Pro.
nonisolated enum OrigamiReadingStyle: String, CaseIterable, Identifiable, Sendable {
    /// The classic flow: headings and paragraphs in order, one measure.
    case article
    /// The document by its structure: sections fold and unfold under
    /// their headings — read the skeleton first, open what matters.
    case outline
    /// One section at a time, large measure, nothing else on screen —
    /// previous/next moves through the document.
    case focus
    /// Speaker-labelled turns for meetings and interviews; documents
    /// without speakers read as the article flow.
    case transcript

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .article: "Article"
        case .outline: "Outline"
        case .focus: "Focus"
        case .transcript: "Transcript"
        }
    }

    var systemImage: String {
        switch self {
        case .article: "doc.text"
        case .outline: "list.bullet.indent"
        case .focus: "rectangle.center.inset.filled"
        case .transcript: "person.2.wave.2"
        }
    }

    /// One line for pickers and settings, saying what the style is for.
    var blurb: String {
        switch self {
        case .article: "The document as written, in one flow."
        case .outline: "Sections fold under their headings."
        case .focus: "One section at a time, nothing else."
        case .transcript: "Turns grouped by who is speaking."
        }
    }
}

/// Everything the reading context menu can offer. Which of these appear —
/// and in what order — is the reader's own choice, persisted through
/// `encodeList`/`decodeList` so both platforms honour the same setting.
nonisolated enum OrigamiContextAction: String, CaseIterable, Identifiable, Sendable {
    /// The paragraph's words onto the clipboard, plain.
    case copyText
    /// The paragraph as a quotation: the words, then the document's
    /// citation sentence and address — paste-ready provenance.
    case copyCitation
    /// The view itself as a citation: the paragraph's address plus
    /// every variable needed to re-create the view, as a viewspec
    /// JSON document any app can read.
    case copyViewSpec
    /// A W3C highlight on the paragraph, kept in the reader's sidecar,
    /// never in the document.
    case highlight
    /// A comment anchored to the paragraph, same store.
    case comment
    /// The document's own concept definitions that this paragraph
    /// mentions — the glossary the author shipped inside the document.
    case concepts
    /// The document's reference list, resolved and readable.
    case references
    /// Where this paragraph came from (the transcription's page, the
    /// speaker's turn) when the document says.
    case provenance

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .copyText: "Copy Text"
        case .copyCitation: "Copy as Citation"
        case .copyViewSpec: "Copy View Specification"
        case .highlight: "Highlight"
        case .comment: "Comment…"
        case .concepts: "Concepts Here"
        case .references: "Show References"
        case .provenance: "Provenance"
        }
    }

    var systemImage: String {
        switch self {
        case .copyText: "doc.on.doc"
        case .copyCitation: "quote.opening"
        case .copyViewSpec: "viewfinder.rectangular"
        case .highlight: "highlighter"
        case .comment: "text.bubble"
        case .concepts: "lightbulb"
        case .references: "list.bullet.rectangle"
        case .provenance: "signature"
        }
    }

    /// One line for the settings pane.
    var blurb: String {
        switch self {
        case .copyText: "The paragraph's words, plain."
        case .copyCitation: "The words plus the document's citation and address."
        case .copyViewSpec: "The address plus every view variable, as a viewspec any app can restore."
        case .highlight: "Mark the paragraph; kept in your library, not the document."
        case .comment: "Attach a note to the paragraph."
        case .concepts: "Definitions the document carries for terms in this paragraph."
        case .references: "The document's reference list."
        case .provenance: "Where the paragraph came from, when the document says."
        }
    }

    /// What a fresh install shows.
    static let defaultActions: [OrigamiContextAction] =
        [.copyText, .copyCitation, .copyViewSpec, .highlight, .comment, .concepts, .references]

    /// The persisted form: raw values, comma-joined, order kept.
    static func encodeList(_ actions: [OrigamiContextAction]) -> String {
        actions.map(\.rawValue).joined(separator: ",")
    }

    /// The stored string back into actions — unknown tokens (an older or
    /// newer app's actions) are dropped, order and duplicates-first kept.
    static func decodeList(_ stored: String?) -> [OrigamiContextAction] {
        guard let stored else { return defaultActions }
        var seen: Set<OrigamiContextAction> = []
        return stored.split(separator: ",")
            .compactMap { OrigamiContextAction(rawValue: String($0)) }
            .filter { seen.insert($0).inserted }
    }
}

/// How open stretchtext reads: set apart as a callout behind a quiet
/// rule, or inline as ordinary paragraphs in the flow. The raw value
/// is the persisted form (`@AppStorage` under "stretchtextDisplay"),
/// shared across platforms.
nonisolated enum StretchtextDisplay: String, CaseIterable, Identifiable, Sendable {
    case callout
    case inline

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .callout: "Callout"
        case .inline: "Inline"
        }
    }

    /// One line for the settings pane.
    var blurb: String {
        switch self {
        case .callout: "Opened stretchtext reads set apart, inset behind a quiet rule."
        case .inline: "Opened stretchtext reads as ordinary paragraphs in the flow."
        }
    }
}

/// How Author's ==Marked== text shows — its six styles carried across,
/// colour for colour, the raw values Author's own popup tags. Stored
/// under "markedTextStyle", shared across platforms.
nonisolated enum MarkedTextStyle: Int, CaseIterable, Identifiable, Sendable {
    case orange = 0
    case boldOrange = 1
    case boldHighContrast = 2
    case highContrast = 3
    case blue = 4
    case boldBlue = 5

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .orange: "Orange"
        case .boldOrange: "Bold Orange"
        case .boldHighContrast: "Bold High Contrast"
        case .highContrast: "High Contrast"
        case .blue: "Blue"
        case .boldBlue: "Bold Blue"
        }
    }

    /// Author bolds styles 1, 2, and 5.
    var isBold: Bool {
        switch self {
        case .boldOrange, .boldHighContrast, .boldBlue: true
        case .orange, .highContrast, .blue: false
        }
    }

    /// The mark's ink, from Author's assets, per appearance.
    func color(for scheme: ColorScheme) -> Color {
        switch self {
        case .orange, .boldOrange:
            return scheme == .dark
                ? XRColourRoles.markOrangeDark.color
                : OrigamiReading.markColor
        case .highContrast, .boldHighContrast:
            return scheme == .dark
                ? XRColourRoles.markHighContrastDark.color
                : OrigamiReading.markColor
        case .blue, .boldBlue:
            return XRColourRoles.markBlue.color
        }
    }
}

/// How the document's glossary shows on its terms in the body: not at
/// all, the definition in brackets after the term, or a dagger the
/// reader opens and closes. The raw value is the persisted form
/// (`@AppStorage` under "glossaryDisplay"), shared across platforms.
nonisolated enum GlossaryDisplay: String, CaseIterable, Identifiable, Sendable {
    /// Terms read as plain text; definitions stay in the context menu.
    case hidden
    /// The definition follows its term in brackets, always visible.
    case bracketed
    /// A `]` follows the term; clicking it opens the definition inline
    /// in brackets, and a click in the brackets closes it.
    case icon
    /// Terms hide until the Tab key: the text greys, every term shows
    /// Marked (Author's orange); a click opens its definition in
    /// brackets, Tab again returns to normal reading.
    case tab

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .hidden: "Hidden"
        case .bracketed: "Bracketed"
        case .icon: "Icon"
        case .tab: "TAB"
        }
    }

    /// One line for the settings pane.
    var blurb: String {
        switch self {
        case .hidden: "Glossary terms read as plain text; definitions stay in the context menu."
        case .bracketed: "Each term's definition follows it in brackets."
        case .icon: "A ] follows each term; click it to open the definition inline, click the brackets to close."
        case .tab: "Press Tab while reading: the text greys and every term shows Marked; click a term for its definition, Tab again to return."
        }
    }
}

/// How citations read in the body: the author–date parenthesis, the
/// numbered bracket, or the number raised superscript — only the
/// displayed text changes; the citation's click, and the source it
/// reveals, are the same in every style. Stored under
/// "origamiCitationStyle", shared across platforms.
nonisolated enum OrigamiCitationStyle: String, CaseIterable, Identifiable, Sendable {
    /// (Hegland 2025) — who and when, inline, as the author wrote it.
    case authorDate
    /// [3] — the entry's number in the source's reference list.
    case numeric
    /// ³ — the same number, raised and small.
    case superscript

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .authorDate: "(Author Date)"
        case .numeric: "[Number]"
        case .superscript: "Superscript"
        }
    }

    /// One line for the settings pane.
    var blurb: String {
        switch self {
        case .authorDate: "Citations read as (Hegland 2025) — who and when, inline, as the author wrote them."
        case .numeric: "Citations read as [3] — the entry's number in the source's reference list."
        case .superscript: "Citations read as ³ — the entry's number, raised and small."
        }
    }
}

extension Notification.Name {
    /// visionOS groundwork: a reader asked to lift a figure into the
    /// room. userInfo carries "docID" and "assetID" (both String). The
    /// vision scene observes this to stand the image in its own volume
    /// beside the reading window; on the Mac the figure popover is the
    /// whole story and nothing posts it yet.
    static let origamiLiftImage = Notification.Name("origamiLiftImage")
}

/// How endnote and footnote marks read in the body: the note's printed
/// number raised superscript (as the paper prints it — the default),
/// bracketed, or one quiet mark. Only the displayed text changes; the
/// click reveals the note the same way in every style. Stored under
/// "origamiNoteStyle", shared across platforms. A raised number must
/// mean exactly one thing: the settings pane never lets citations and
/// notes both read superscript.
nonisolated enum ReaderNoteStyle: String, CaseIterable, Identifiable, Sendable {
    /// ²⁴ — the note's printed number, raised and small.
    case superscript
    /// [24] — the same number, bracketed.
    case bracketed
    /// ‡ — one quiet mark for every note.
    case dagger
    /// [] — stretchtext's offer: in the Faithful view a click unfolds
    /// the note's words in place, [ before and ] after.
    case fold

    static let defaultsKey = "origamiNoteStyle"
    /// Whether a note opens in a popup over the page (the default) or in
    /// place in the text. The [] fold always opens in place — that is
    /// what the fold is.
    static let popupKey = "notesOpenAsPopup"
    static var opensAsPopup: Bool {
        current != .fold && (UserDefaults.standard.object(forKey: popupKey) as? Bool ?? true)
    }

    /// The reader's choice, read where rendering has no view state.
    static var current: ReaderNoteStyle {
        ReaderNoteStyle(rawValue:
            UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .superscript
    }

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .superscript: "Superscript"
        case .bracketed: "[Number]"
        case .dagger: "Mark (\u{2021})"
        case .fold: "Fold [ ]"
        }
    }
}

/// The document sliced by its headings: each section is a heading (or the
/// untitled opening) and the paragraphs under it, in order. The outline
/// and focus styles read this; building it is pure.
nonisolated struct OrigamiSection: Identifiable, Hashable, Sendable {
    /// The heading paragraph, nil for the opening run before any heading.
    let heading: LiquidDoc.Paragraph?
    let paragraphs: [LiquidDoc.Paragraph]

    var id: String { heading?.id ?? paragraphs.first?.id ?? "empty" }

    /// The section's name as a table of contents shows it.
    var title: String { heading?.text ?? "Opening" }

    var level: Int { heading?.heading ?? 1 }

    /// The body split at every heading. Content before the first heading
    /// becomes an untitled opening section; an empty body yields nothing.
    static func build(from doc: LiquidDoc) -> [OrigamiSection] {
        build(from: doc.body ?? [])
    }

    /// The same, over a list a reader has already chosen — the body
    /// with the Visual-Meta appendix left out, say.
    ///
    /// The split is on `effectiveHeading`, so a document whose producer
    /// wrote "# Heading" in the text rather than setting the structured
    /// field still has sections. That is the same test the reader uses
    /// to decide what *looks* like a heading, and sections that
    /// disagreed with the page would be worse than none.
    static func build(from paragraphs: [LiquidDoc.Paragraph]) -> [OrigamiSection] {
        guard !paragraphs.isEmpty else { return [] }
        var sections: [OrigamiSection] = []
        var heading: LiquidDoc.Paragraph?
        var run: [LiquidDoc.Paragraph] = []
        func flush() {
            guard heading != nil || !run.isEmpty else { return }
            sections.append(OrigamiSection(heading: heading, paragraphs: run))
        }
        for paragraph in paragraphs {
            if paragraph.effectiveHeading != nil {
                flush()
                heading = paragraph
                run = []
            } else {
                run.append(paragraph)
            }
        }
        flush()
        return sections
    }

    /// A section with something of its own to read — words, a figure, a
    /// table. A bare heading has none, and never takes a column alone.
    var hasBody: Bool {
        // An image's reference is words on the line too, so any text but
        // white space is a body — told without trimming a copy.
        paragraphs.contains { paragraph in
            paragraph.tableID != nil
                || paragraph.text.unicodeScalars.contains {
                    !CharacterSet.whitespacesAndNewlines.contains($0)
                }
        }
    }

    /// How much of a column this section asks for.
    var columnWeight: Int {
        paragraphs.reduce(0) { $0 + $1.columnWeight }
    }
}

extension LiquidDoc.Paragraph {

    /// How much of a column this paragraph asks for, in words.
    ///
    /// A figure, a table or a 3D figure is not words at all, but each
    /// takes a good part of a column — and its marker text is a dozen
    /// characters, so counting words would let five figures share one
    /// column and overflow it.
    nonisolated var columnWeight: Int { columnWeight(figureWeight: Self.figureColumnWeight) }

    /// The same, with a figure weighed as the page it stands on asks —
    /// a third of a Spread column, or of a whole Focus page.
    nonisolated func columnWeight(figureWeight: Int) -> Int {
        if tableID != nil { return figureWeight }
        if LiquidDoc.imageReference(in: text) != nil
            || LiquidDoc.modelReference(in: text) != nil {
            return figureWeight
        }
        // Words counted in one pass, nothing allocated — a long book's
        // pages weigh every paragraph each time they are laid out.
        var count = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                inWord = false
            } else if !inWord {
                inWord = true
                count += 1
            }
        }
        return count
    }

    /// Roughly a third of a column.
    nonisolated static var figureColumnWeight: Int { 100 }
}

/// Everything the reader has done to shape the view of a document: the
/// style it is read in, the outline sections folded closed, the
/// stretchtext blocks opened, the focused section. A citation copied
/// while any of this is in effect carries it — one readable line and a
/// restorable address fragment.
nonisolated struct OrigamiViewState: Equatable, Sendable {
    var style: OrigamiReadingStyle
    /// The heading ids of sections folded closed (the outline style).
    var closedSections: [String]
    /// The stretch block ids opened (closed is stretchtext's default).
    var openStretch: [String]
    /// The heading id of the section in view (the focus style).
    var focusSectionID: String?

    init(style: OrigamiReadingStyle,
         closedSections: [String] = [],
         openStretch: [String] = [],
         focusSectionID: String? = nil) {
        self.style = style
        self.closedSections = closedSections
        self.openStretch = openStretch
        self.focusSectionID = focusSectionID
    }

    /// The plain article with nothing applied — a citation from it
    /// carries no view note.
    var isDefault: Bool {
        style == .article && closedSections.isEmpty && openStretch.isEmpty
    }

    /// The state as queries after the address's paragraph fragment:
    /// `?view=outline&closed=a,b&open=c&focus=d`. Empty when default.
    var fragmentSuffix: String {
        guard !isDefault else { return "" }
        var parts = ["view=" + style.rawValue]
        if !closedSections.isEmpty {
            parts.append("closed=" + closedSections.map(Self.escape).joined(separator: ","))
        }
        if !openStretch.isEmpty {
            parts.append("open=" + openStretch.map(Self.escape).joined(separator: ","))
        }
        if let focusSectionID {
            parts.append("focus=" + Self.escape(focusSectionID))
        }
        return "?" + parts.joined(separator: "&")
    }

    /// The suffix back into a state — how a reader following the
    /// citation restores the view. Nil when no view query is present.
    static func parse(fragmentSuffix: String) -> OrigamiViewState? {
        guard let question = fragmentSuffix.firstIndex(of: "?") else { return nil }
        var values: [String: String] = [:]
        for pair in fragmentSuffix[fragmentSuffix.index(after: question)...]
            .split(separator: "&") {
            let sides = pair.split(separator: "=", maxSplits: 1)
            guard sides.count == 2 else { continue }
            values[String(sides[0])] = String(sides[1])
        }
        guard let style = values["view"].flatMap(OrigamiReadingStyle.init) else { return nil }
        func list(_ name: String) -> [String] {
            (values[name] ?? "").split(separator: ",")
                .compactMap { String($0).removingPercentEncoding }
        }
        return OrigamiViewState(style: style,
                                closedSections: list("closed"),
                                openStretch: list("open"),
                                focusSectionID: values["focus"]?.removingPercentEncoding)
    }

    /// One line for the quotation block: "Viewed as Outline — “Method”
    /// folded closed; 1 stretchtext open". Nil when default.
    func readableLine(in doc: LiquidDoc) -> String? {
        guard !isDefault else { return nil }
        func title(_ headingID: String) -> String {
            doc.body?.first { $0.id == headingID }.map { "\u{201C}\($0.text)\u{201D}" } ?? headingID
        }
        var clauses: [String] = []
        if style == .focus, let focusSectionID {
            clauses.append("Viewed in Focus on \(title(focusSectionID))")
        } else {
            clauses.append("Viewed as \(style.displayName)")
        }
        if !closedSections.isEmpty {
            clauses.append(closedSections.map(title).joined(separator: ", ") + " folded closed")
        }
        if !openStretch.isEmpty {
            clauses.append("\(openStretch.count) stretchtext\(openStretch.count == 1 ? "" : "s") open")
        }
        return clauses.joined(separator: "; ")
    }

    private static func escape(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"))
            ?? id
    }
}

/// The body flow as the reader walks it: plain paragraphs interleaved
/// with stretch blocks — consecutive paragraphs sharing a `stretchID`,
/// folded together behind one `›` toggle.
nonisolated enum OrigamiFlowItem: Identifiable, Hashable, Sendable {
    case paragraph(LiquidDoc.Paragraph)
    case stretch(id: String, paragraphs: [LiquidDoc.Paragraph])

    var id: String {
        switch self {
        case .paragraph(let paragraph): paragraph.id
        case .stretch(let id, _): "stretch:" + id
        }
    }

    /// A paragraph run grouped into flow items.
    static func build(_ paragraphs: [LiquidDoc.Paragraph]) -> [OrigamiFlowItem] {
        var items: [OrigamiFlowItem] = []
        for paragraph in paragraphs {
            if let stretchID = paragraph.stretchID {
                if case .stretch(let lastID, let run) = items.last, lastID == stretchID {
                    items[items.count - 1] = .stretch(id: stretchID,
                                                      paragraphs: run + [paragraph])
                } else {
                    items.append(.stretch(id: stretchID, paragraphs: [paragraph]))
                }
            } else {
                items.append(.paragraph(paragraph))
            }
        }
        return items
    }
}

/// How a paragraph travels when copied as a citation, and which of the
/// document's concepts a paragraph touches.
nonisolated enum OrigamiReading {

    // MARK: - Spatial figures

    /// A 3D figure's published bytes under the writer's own name, ready
    /// to hand out. Nothing is transcoded, recompressed or rewritten: a
    /// hard link where the file system allows one, a plain copy
    /// otherwise (the reading spec, §10). The name inside the package
    /// (`model1.usdz`) is not the writer's name, and the writer's is the
    /// one an extracted file must carry.
    ///
    /// Shared, because both readers offer the same act and an extraction
    /// that differed by platform would be a bug waiting to happen.
    static func extractURL(for figure: LiquidDoc.SpatialFigure,
                           modelURL url: URL) -> URL? {
        let manager = FileManager.default
        let wanted = (figure.filename as NSString?)?.lastPathComponent
            ?? url.lastPathComponent
        guard !wanted.isEmpty, wanted != url.lastPathComponent else { return url }
        // A folder of its own per figure, because two books may each
        // carry a `brain.usdz` and handing out the other one's bytes
        // under this one's name would be a quiet lie.
        let key = (figure.modelID ?? figure.path)
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "model"
        let folder = manager.temporaryDirectory
            .appendingPathComponent("origami-models", isDirectory: true)
            .appendingPathComponent(key, isDirectory: true)
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(wanted)
        // A book re-exported under the same id leaves a stale link
        // behind; a size that no longer matches is enough to catch it.
        let sourceSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        let heldSize = (try? target.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        if heldSize != nil, heldSize != sourceSize {
            try? manager.removeItem(at: target)
        }
        if !manager.fileExists(atPath: target.path) {
            do {
                try manager.linkItem(at: url, to: target)
            } catch {
                try? manager.copyItem(at: url, to: target)
            }
        }
        return manager.fileExists(atPath: target.path) ? target : url
    }

    /// What a document states about a 3D figure, as lines for a panel:
    /// the file's own name, its published size, its real-world size
    /// where the document states one, the up-axis, and any reduction
    /// with what it was before. Shared, so both readers say the same
    /// things in the same words.
    static func facts(for figure: LiquidDoc.SpatialFigure) -> [(String, String)] {
        var rows: [(String, String)] = []
        // Shown as a label. That is a different thing from claiming the
        // file name as the figure's description (§9).
        rows.append(("File", figure.filename
                     ?? (figure.path as NSString).lastPathComponent))
        if let bytes = figure.bytes {
            rows.append(("Size", Int64(bytes).formatted(.byteCount(style: .file))))
        }
        if figure.statesRealWorldSize, let extent = figure.extent {
            rows.append(("Real size", extent.map { String(format: "%g", $0 * 100) }
                            .joined(separator: " × ") + " cm"))
        } else {
            // Author does not know it and will not invent one, so
            // neither does this (§4.2).
            rows.append(("Real size", "not stated"))
        }
        rows.append(("Up axis", figure.upAxis))
        if let reduced = figure.reduced {
            rows.append(("Reduced", reduced))
            if let was = figure.sourceBytes {
                rows.append(("Was", Int64(was).formatted(.byteCount(style: .file))))
            }
        }
        return rows
    }

    // MARK: - Horizontal's columns

    /// A column's worth of reading, in words.
    ///
    /// A measure, not a promise: a column scrolls, and type size and
    /// window width are the reader's. It is set to about what a page's
    /// column holds at the reading's default size, which is the size at
    /// which "one column" means anything.
    static let wordsPerColumn = 300

    /// **Horizontal's columns — the one rule, for every platform.**
    ///
    /// One section per column: a heading with no body of its own never
    /// takes a column alone, it rides atop the section that follows, and
    /// bare headings at the very end stay with the last column.
    ///
    /// And then the part that makes Horizontal mean something for
    /// heading-poor reading — a transcript, a letter, a paper whose
    /// producer never marked its sections: **a section longer than a
    /// column carries on into the next one.** The break is by measure,
    /// at a paragraph boundary, and the continuation carries no heading
    /// because it is not a new section — it is the same one, still
    /// going. Without this a heading-less document was a single column
    /// the width of the page and the height of a scroll, which is
    /// Horizontal doing nothing at all.
    ///
    /// A single paragraph longer than a column is never split: it takes
    /// its own column and scrolls. Splitting inside a paragraph would
    /// break selection, citation and annotation anchoring, all of which
    /// are per-paragraph.
    static func horizontalColumns(_ sections: [OrigamiSection],
                                  wordsPerColumn: Int = wordsPerColumn) -> [[OrigamiSection]] {
        // A figure takes about a third of whatever page it stands on.
        let figureWeight = max(wordsPerColumn / 3, 1)
        var columns: [[OrigamiSection]] = []
        // Headings waiting for a body to ride atop.
        var pending: [OrigamiSection] = []
        for (position, section) in sections.enumerated() {
            // A Part (11 Dec 2026): a page of its own, as EPUB's part divider
            // is — even with no words under its title — and nothing waiting
            // rides onto it; what waits goes with the page before.
            if section.heading?.isPart == true {
                if !pending.isEmpty {
                    if columns.isEmpty { columns.append(pending) } else { columns[columns.count - 1] += pending }
                    pending = []
                }
                let pieces = section.hasBody
                    ? broken(section, wordsPerColumn: wordsPerColumn, figureWeight: figureWeight)
                    : [section]
                for piece in pieces { columns.append([piece]) }
                continue
            }
            guard section.hasBody, !leadsIn(section, to: sections, after: position) else {
                pending.append(section)
                continue
            }
            for (index, part) in broken(section, wordsPerColumn: wordsPerColumn,
                                        figureWeight: figureWeight).enumerated() {
                if index == 0 {
                    columns.append(pending + [part])
                    pending = []
                } else {
                    columns.append([part])
                }
            }
        }
        if !pending.isEmpty {
            if columns.isEmpty {
                columns.append(pending)
            } else {
                columns[columns.count - 1] += pending
            }
        }
        return columns
    }

    /// A section that only leads into its own first subsection — an
    /// article's title over its contributor's name, in a volume of many
    /// hands — rides atop it rather than standing on a page of its own
    /// (Frode, 21 Nov 2026: never cut right below the title). Short, so
    /// a real section with words of its own keeps its page; and only into
    /// a deeper heading, so one article's last short words never ride
    /// into the next article.
    private static func leadsIn(_ section: OrigamiSection, to sections: [OrigamiSection],
                                after position: Int) -> Bool {
        guard let heading = section.heading,
              position + 1 < sections.count,
              let next = sections[position + 1].heading else { return false }
        let level = heading.effectiveHeading ?? 1
        let nextLevel = next.effectiveHeading ?? 1
        guard nextLevel > level else { return false }
        let words = section.paragraphs.reduce(0) { $0 + $1.columnWeight(figureWeight: leadInWords + 1) }
        return words <= leadInWords
    }

    /// The most a lead-in may carry: a name or two, an affiliation, a
    /// date line.
    private static let leadInWords = 40

    /// One section as the column-fulls it needs: the first keeping the
    /// heading, each continuation carrying none.
    private static func broken(_ section: OrigamiSection,
                               wordsPerColumn: Int,
                               figureWeight: Int) -> [OrigamiSection] {
        // Each paragraph weighed once — the section's total and the
        // breaks below both read these.
        let weights = section.paragraphs.map { $0.columnWeight(figureWeight: figureWeight) }
        guard wordsPerColumn > 0, weights.reduce(0, +) > wordsPerColumn else {
            return [section]
        }
        var parts: [OrigamiSection] = []
        var run: [LiquidDoc.Paragraph] = []
        var weight = 0
        func flush() {
            guard !run.isEmpty else { return }
            parts.append(OrigamiSection(heading: parts.isEmpty ? section.heading : nil,
                                        paragraphs: run))
            run = []
            weight = 0
        }
        for (paragraph, paragraphWeight) in zip(section.paragraphs, weights) {
            if !run.isEmpty, weight + paragraphWeight > wordsPerColumn {
                flush()
            }
            run.append(paragraph)
            weight += paragraphWeight
        }
        flush()
        return parts
    }

    /// The quotation block: the words, the document's citation sentence,
    /// and its address — everything a paste needs to stay traceable.
    /// When the reader has shaped the view (a style, folded sections,
    /// opened stretchtext), the block also carries it: one readable
    /// line, and the state on the address fragment so a reader
    /// following the citation can restore the view exactly.
    /// `quote` narrows the quoted words to the reader's selection;
    /// nil quotes the paragraph whole.
    static func citation(for paragraph: LiquidDoc.Paragraph,
                         in doc: LiquidDoc,
                         view state: OrigamiViewState? = nil,
                         quote: String? = nil) -> String {
        var line = "\u{201C}\(doc.title.isEmpty ? "Untitled" : doc.title)\u{201D}"
        let credit = [doc.displayAuthor, doc.listedDateText]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
        if !credit.isEmpty { line += " (\(credit))" }
        let address = doc.id + "#" + paragraph.id
        var block = (quote ?? paragraph.text) + "\n\u{2014} " + line
        if let viewLine = state?.readableLine(in: doc) {
            block += "\n" + viewLine
        }
        return block + "\n" + address + (state?.fragmentSuffix ?? "")
    }

    /// Author's citation payload for a paragraph: the quoted words
    /// plain, and a full BibTeX entry for the cited work whose `vm-id`
    /// carries the document's address with the paragraph fragment, so
    /// a citation exported onward (Author's EPUB) still opens the
    /// original at the right place.
    static func authorCitationPayload(for paragraph: LiquidDoc.Paragraph,
                                      in doc: LiquidDoc,
                                      quote quoted: String? = nil,
                                      annotation: String? = nil,
                                      sourceFile: String? = nil,
                                      doi: String? = nil,
                                      author: String? = nil)
        -> (content: String, bibtex: String) {
        let quote = plainQuote(quoted ?? paragraph.text, in: doc)
        let bibtex = bibTeXEntry(for: doc, fragment: paragraph.id,
                                 quote: quote.isEmpty ? nil : quote,
                                 annotation: annotation,
                                 sourceFile: sourceFile,
                                 doi: doi,
                                 author: author)
        return (content: quote, bibtex: bibtex)
    }

    /// One pure BibTeX entry — the form every Copy to Cite / Copy as
    /// Quote variant puts on the clipboard, readable by Author,
    /// reference managers, and anything else that speaks BibTeX.
    /// Standard fields: `pages` for paragraph ID, `howpublished` for the
    /// source filename ("citing by name"), `url` for the HTTPS carrier URL,
    /// `doi` for the work's format-independent identity.
    /// Extra fields: `quote` for the cited words, `annotation` for the
    /// reader's note, `vm-id` for the full address that reopens the
    /// original at the right paragraph, and one `vm-source-<kind>` per
    /// rendition the citing document knows about (epub, seed, pdf, web) —
    /// each an address with its own high-resolution anchor, so a future
    /// reader chooses which original to open. All additions here must be
    /// additive: Author and the tests rely on the existing fields.
    static func bibTeXEntry(title: String, author: String, year: String?,
                            publication: String? = nil, quote: String? = nil,
                            annotation: String? = nil, address: String,
                            sourceFile: String? = nil,
                            doi: String? = nil,
                            renditions: [(kind: String, address: String)] = [],
                            printPage: String? = nil) -> String {
        var fields: [(String, String)] = []
        if !author.isEmpty { fields.append(("author", author)) }
        fields.append(("title", title))
        if let year, !year.isEmpty { fields.append(("year", year)) }
        if let publication, !publication.isEmpty { fields.append(("journal", publication)) }
        if let quote, !quote.isEmpty { fields.append(("quote", quote)) }
        // The print page the quoted words stand on. `pages` carries the
        // paragraph address (the Origami and Author convention), so the
        // printed page has its own field.
        if let printPage, !printPage.isEmpty { fields.append(("printpage", printPage)) }
        if let annotation, !annotation.isEmpty { fields.append(("annotation", annotation)) }
        // Split address into document ID and optional paragraph fragment —
        // at the first #, so a `path#id` paragraph stays whole (3 Dec 2026).
        let hash = address.firstIndex(of: "#")
        let sourceID = hash.map { String(address[..<$0]) } ?? address
        let paragraphID = hash.map { String(address[address.index(after: $0)...]) }
        // pages: paragraph ID stored in the standard BibTeX field.
        if let paragraphID, !paragraphID.isEmpty {
            fields.append(("pages", paragraphID))
        }
        // vm-id: full Origami address (docID#paragraphID) for OT-to-OT navigation.
        fields.append(("vm-id", address))
        // howpublished: source filename — "citing by document name".
        if let sourceFile, !sourceFile.isEmpty {
            fields.append(("howpublished", sourceFile))
        }
        // url: the open link, quote and paragraph — origamitext://, never
        // the https carrier, which no associated domain answers (3 Dec 2026).
        fields.append(("url", OrigamiCitation.openLink(to: sourceID, fragment: paragraphID, quote: quote)
                       ?? "origamitext://open/\(sourceID)"))
        // doi: the work, independent of any rendition.
        if let doi, !doi.isEmpty { fields.append(("doi", doi)) }
        // vm-source-*: the renditions, each with its own anchor.
        for rendition in renditions where !rendition.address.isEmpty {
            fields.append(("vm-source-\(rendition.kind)", rendition.address))
        }

        let key = "ot" + String(stableHash(of: address).prefix(10))
        var bibtex = "@misc{\(key),\n"
        for (name, value) in fields {
            bibtex += " \(name) = {\(bibValue(value))},\n"
        }
        bibtex += "}"
        return bibtex
    }

    /// The document-level convenience: year from the document's own
    /// date (or its creation), the venue as `journal`, the address with
    /// an optional paragraph fragment.
    static func bibTeXEntry(for doc: LiquidDoc, fragment: String? = nil,
                            quote: String? = nil, annotation: String? = nil,
                            sourceFile: String? = nil, doi: String? = nil,
                            author: String? = nil) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let year = doc.date?.yearText ?? String(calendar.component(.year, from: doc.created))
        let suffix = fragment.map { "#\($0)" } ?? ""
        let address = doc.id + suffix
        // Every rendition this document knows itself in, each with the
        // paragraph-level anchor. The EPUB address is always one; a
        // document imported from an online system also names its origin
        // (a Seed-imported doc's paragraph IDs ARE its block IDs, so the
        // same fragment anchors both).
        var renditions: [(kind: String, address: String)] = [("epub", address)]
        if let origin = doc.sourceURL, !origin.isEmpty, !origin.contains("#") {
            let kind = (origin.hasPrefix("hm://") || origin.contains("/hm/")) ? "seed" : "web"
            renditions.append((kind, origin + suffix))
        }
        // An article's own authors, when the cited words stand in one.
        return bibTeXEntry(title: doc.title, author: author ?? doc.displayAuthor, year: year,
                           publication: doc.publication, quote: quote,
                           annotation: annotation,
                           address: address,
                           sourceFile: sourceFile,
                           doi: doi,
                           renditions: renditions)
    }

    /// A paragraph's words with the reading conventions resolved away —
    /// citations in author–date words, note daggers and mark/emphasis
    /// syntax gone — fit for a quotation field.
    static func plainQuote(_ text: String, in doc: LiquidDoc) -> String {
        var out = addressCitationsResolved(
            citationsResolved(text, in: doc, style: .authorDate), in: doc)
        if let regex = try? NSRegularExpression(pattern: #"\[i?note:[^\]]+\]"#) {
            let ns = out as NSString
            out = regex.stringByReplacingMatches(
                in: out, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        for marker in ["==", "**", "*", "`"] {
            out = out.replacingOccurrences(of: marker, with: "")
        }
        return out.replacingOccurrences(of: #"\s+"#, with: " ",
                                        options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A value safe inside one BibTeX brace pair — braces and newlines
    /// would break the receiving parsers.
    private static func bibValue(_ value: String) -> String {
        value.replacingOccurrences(of: "{", with: "(")
            .replacingOccurrences(of: "}", with: ")")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    /// The document's concepts whose names appear in the paragraph —
    /// whole-word, case-insensitive — in the order the document lists them.
    static func concepts(in paragraph: LiquidDoc.Paragraph,
                         of doc: LiquidDoc) -> [LiquidDoc.Concept] {
        guard !doc.concepts.isEmpty else { return [] }
        let words = Set(normalize(paragraph.text)
            .split(separator: " ").map(String.init))
        return doc.concepts.filter { concept in
            ([concept.name] + concept.markedForms).contains { form in
                let name = normalize(form)
                    .split(separator: " ").map(String.init)
                return !name.isEmpty && name.allSatisfy { words.contains($0) }
            }
        }
    }

    /// Case- and diacritic-folded words, punctuation dropped — the
    /// concept matcher's common ground.
    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                  locale: Locale(identifier: "en_US_POSIX"))
        let kept = folded.map { $0.isLetter || $0.isNumber ? $0 : " " }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    /// A SHA-256 of a string, as lowercase hex — a stable identity for
    /// derived documents.
    static func stableHash(of string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Author's marked-text orange (#BB6A26), the colour marked spans
    /// paint in when a document reads back.
    static let markColor = XRColourRoles.markOrangeLight.color

    /// A paragraph's text with the format's inline conventions rendered:
    /// markdown (`**bold**`, `*italic*`, backticks, links) through the
    /// system parser, and the `==marked==` convention — Author's Mark —
    /// painted in the chosen style with the markers stripped.
    static func inlineAttributed(_ text: String,
                                 markStyle: MarkedTextStyle? = .orange,
                                 appearance: ColorScheme = .light) -> AttributedString {
        func parsed(_ part: String) -> AttributedString {
            (try? AttributedString(
                markdown: part,
                options: AttributedString.MarkdownParsingOptions(
                    interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(part)
        }
        let parts = text.components(separatedBy: "==")
        // Marks come in pairs; anything else is literal text.
        guard parts.count >= 3, parts.count % 2 == 1 else { return parsed(text) }
        var out = AttributedString()
        for (index, part) in parts.enumerated() {
            var piece = parsed(part)
            // No style: the marks read as the text around them (a book
            // published with its marks hidden, profile §7.2).
            if index % 2 == 1, let markStyle {
                piece.foregroundColor = markStyle.color(for: appearance)
                if markStyle.isBold {
                    let ranges = piece.runs.map { ($0.range, $0.inlinePresentationIntent) }
                    for (range, intent) in ranges {
                        piece[range].inlinePresentationIntent =
                            (intent ?? []).union(.stronglyEmphasized)
                    }
                }
            }
            out += piece
        }
        return out
    }

    /// A paragraph's text rendered for a document: its `[cite:key]`
    /// tokens resolved to the reader's chosen citation form first — each
    /// a link carrying the `origami-cite:` scheme, so a tap can show the
    /// source's card — its `[note:id]` endnote tokens as clickable
    /// daggers, then the inline conventions as `inlineAttributed(_:)`
    /// renders them.
    static func inlineAttributed(_ text: String, in doc: LiquidDoc,
                                 citations style: OrigamiCitationStyle,
                                 markStyle: MarkedTextStyle? = .orange,
                                 appearance: ColorScheme = .light) -> AttributedString {
        inlineAttributed(noteTokensResolved(
            addressCitationsResolved(
                citationsResolved(text, in: doc, style: style, linked: true),
                in: doc, linked: true)),
            markStyle: markStyle, appearance: appearance)
    }

    /// Typed-address citations — `[cites:address#paragraph]`, the form a
    /// letter writes to cite a library document by identity — resolved
    /// to readable words instead of the raw token: the author–date from
    /// the link's own BibTeX where the document carries it, the cited
    /// work's clipped title next, a plain → when nothing is known. Each
    /// links on the citation scheme; the readers' cards resolve an
    /// address key through `doc.links`.
    static func addressCitationsResolved(_ text: String, in doc: LiquidDoc,
                                         linked: Bool = false) -> String {
        guard text.contains("[cites:") else { return text }
        guard let regex = try? NSRegularExpression(pattern: #"\[cites:([^\]\s]+)\]"#) else {
            return text
        }
        var out = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: out.length))
        for match in matches.reversed() {
            let target = out.substring(with: match.range(at: 1))
            let base = target.components(separatedBy: "#").first ?? target
            let record = (doc.links.first { $0.to == base }?.bibtex
                ?? doc.references.first { $0.id == base }?.bibtex)
                .flatMap { BibTeXRecord.records(in: $0).first }
            var label = record.flatMap(authorDateLabel).map { "(\($0))" }
                ?? record.flatMap { $0.title.isEmpty ? nil : "(\(clippedLabel($0.title)))" }
                ?? "\u{2192}"
            if linked {
                let escaped = base.addingPercentEncoding(withAllowedCharacters: keyAllowed) ?? base
                label = "[\(label)](\(citationScheme):\(escaped))"
            }
            out = out.replacingCharacters(in: match.range, with: label) as NSString
        }
        return out as String
    }

    /// The URL scheme the stretchtext toggles carry: the closed `»`,
    /// the open frame's `‹` and `›`, and the revealed words themselves —
    /// a click on any of them folds the stretch.
    static let stretchScheme = "origami-stretch"

    /// Revealed stretchtext made clickable-to-close: every run that is
    /// not already a link gains the stretch's own link, and `closing`
    /// appends the frame's `›`. The caller sets the opening `‹`.
    static func stretchRevealed(_ attributed: AttributedString,
                                id: String, closing: Bool) -> AttributedString {
        var out = attributed
        guard let url = URL(string: stretchScheme + ":" + id) else { return out }
        let plainRanges = out.runs.compactMap { $0.link == nil ? $0.range : nil }
        for range in plainRanges { out[range].link = url }
        if closing {
            var mark = AttributedString(" \u{203A}")   // ›
            mark.link = url
            out += mark
        }
        return out
    }

    /// The URL scheme an endnote's dagger carries; the readers catch it
    /// and show the note in a pop-up, its links live.
    static let noteScheme = "origami-note"

    /// The endnote id a dagger points at — nil for other URLs.
    static func noteID(from url: URL) -> String? {
        guard url.scheme == noteScheme else { return nil }
        let raw = String(url.absoluteString.dropFirst(noteScheme.count + 1))
        return raw.removingPercentEncoding ?? raw
    }

    /// The endnote a dagger reveals: the body paragraph carrying the
    /// note's id (the import files endnotes under a Notes heading).
    ///
    /// The dagger's href carries a bare fragment — `en-1` — because that
    /// is what the content document wrote, while the note may be filed
    /// under its canonical address, `content/paper.html#en-1`. Older
    /// imports of chaptered books prefixed ids per chapter instead
    /// (`s2-en-1`). All three forms resolve here, so a note opens
    /// whichever era the publication comes from.
    static func endnote(withID id: String, in doc: LiquidDoc) -> LiquidDoc.Paragraph? {
        doc.body?.first { $0.id == id }
            ?? doc.body?.first { $0.id.hasSuffix("#" + id) }
            ?? doc.body?.first { $0.id.hasSuffix("-" + id) }
    }

    /// `[note:id]` tokens as markdown daggers on the note scheme.
    static func noteTokensResolved(_ text: String) -> String {
        guard text.contains("[note:") else { return text }
        guard let regex = try? NSRegularExpression(pattern: #"\[note:([^\]]+)\]"#) else {
            return text
        }
        var out = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: out.length))
        for match in matches.reversed() {
            let id = out.substring(with: match.range(at: 1))
            let escaped = id.addingPercentEncoding(withAllowedCharacters: keyAllowed) ?? id
            // The note's printed number, superscript, as the EPUB
            // export renders the same token — the number the PDF
            // printed (fn24 → ²⁴), ‡ only when the id carries none.
            out = out.replacingCharacters(in: match.range,
                                          with: "[\(noteMark(for: id))](\(noteScheme):\(escaped))") as NSString
        }
        return out as String
    }

    /// The code inside a fenced block paragraph (```lang⏎…⏎```) — nil
    /// for anything else. The fence is the format's block-code
    /// convention: the LaTeX import writes listings this way, Seed
    /// blocks arrive this way, and the EPUB round-trips through <pre>.
    static func fencedCode(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```"), trimmed.hasSuffix("```"), trimmed.count > 6,
              let fenceEnd = trimmed.firstIndex(of: "\n") else { return nil }
        return String(trimmed[trimmed.index(after: fenceEnd)...].dropLast(3))
            .trimmingCharacters(in: .newlines)
    }

    /// The visible mark for a note id, in the reader's chosen style
    /// (Settings ▸ Reading): its trailing digits raised (fn24 → ²⁴,
    /// en-3 → ³), bracketed, or the quiet ‡ — which is also the
    /// fallback for an id that carries no number.
    static func noteMark(for id: String) -> String {
        let digits = String(id.reversed().prefix { $0.isNumber }.reversed())
        guard !digits.isEmpty else { return "\u{2021}" }
        switch ReaderNoteStyle.current {
        case .superscript:
            // A raised number means exactly one thing: when citations
            // already read superscript, notes yield to brackets —
            // whichever surface set the styles.
            if UserDefaults.standard.string(forKey: "origamiCitationStyle")
                == OrigamiCitationStyle.superscript.rawValue {
                return "[\(digits)]"
            }
            let superscripts: [Character: Character] = [
                "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
                "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
            ]
            return String(digits.map { superscripts[$0] ?? $0 })
        case .bracketed:
            return "[\(digits)]"
        case .dagger:
            return "\u{2021}"
        case .fold:
            return "[]"
        }
    }

    /// The URL scheme an inline note's fold carries: closed, the []
    /// standing at the note's mark; open, the bracketed words
    /// themselves — a click on any of them folds the note back.
    static let inlineNoteScheme = "origami-inote"

    /// The inline note id a fold points at — nil for other URLs.
    static func inlineNoteID(from url: URL) -> String? {
        guard url.scheme == inlineNoteScheme else { return nil }
        let raw = String(url.absoluteString.dropFirst(inlineNoteScheme.count + 1))
        return raw.removingPercentEncoding ?? raw
    }

    /// `[inote:id]` tokens — inline notes travelling as stretchtext —
    /// resolved on the rendered text. Closed, the token stands as []
    /// on the fold's own scheme; open, the note's words continue the
    /// sentence in place, [ opening them and ] closing them, every
    /// part a click to fold. The words come from the note filed with
    /// the endnotes under the token's id.
    static func inlineNotesResolved(_ attributed: AttributedString,
                                    in doc: LiquidDoc,
                                    open: Set<String>,
                                    citations style: OrigamiCitationStyle,
                                    markStyle: MarkedTextStyle? = .orange,
                                    appearance: ColorScheme = .light) -> AttributedString {
        var out = attributed
        // Each pass resolves the first remaining token; the cap is a
        // guard against a note whose own words carry a token.
        for _ in 0..<64 {
            let plain = String(out.characters)
            guard let match = plain.range(of: #"\[inote:[^\]]+\]"#,
                                          options: .regularExpression),
                  let attributedRange = Range(match, in: out) else { break }
            let id = String(plain[match].dropFirst("[inote:".count).dropLast())
            let escaped = id.addingPercentEncoding(withAllowedCharacters: keyAllowed) ?? id
            guard let url = URL(string: inlineNoteScheme + ":" + escaped) else { break }
            var replacement = AttributedString()
            if open.contains(id), let note = endnote(withID: id, in: doc) {
                var opening = AttributedString("[")
                opening.link = url
                replacement += opening
                var words = inlineAttributed(note.text, in: doc, citations: style,
                                             markStyle: markStyle, appearance: appearance)
                // The words fold the note like the brackets do — except
                // where they already link somewhere of their own.
                let plainRuns = words.runs.compactMap { $0.link == nil ? $0.range : nil }
                for range in plainRuns { words[range].link = url }
                replacement += words
                var closing = AttributedString("]")
                closing.link = url
                replacement += closing
            } else {
                var mark = AttributedString("[]")
                mark.link = url
                replacement = mark
            }
            out.replaceSubrange(attributedRange, with: replacement)
        }
        return out
    }

    /// The URL scheme a rendered citation link carries. The readers
    /// catch it in an `OpenURLAction` and show the source's card.
    static let citationScheme = "origami-cite"

    /// The reference key a citation link points at, percent-decoded —
    /// nil for any other URL, which should open normally.
    static func citationKey(from url: URL) -> String? {
        guard url.scheme == citationScheme else { return nil }
        let raw = String(url.absoluteString.dropFirst(citationScheme.count + 1))
        return raw.removingPercentEncoding ?? raw
    }

    /// The characters a reference key may carry into its link unescaped.
    private static let keyAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// The text with its citation tokens — `[cite:key]`, the key naming
    /// an entry in the document's reference pool — resolved to the
    /// chosen form: the citation as its author wrote it ("(Hegland
    /// 2025)"), or its number in the source's reference list, bracketed
    /// or superscript. With `linked`, each becomes a markdown link on
    /// the `origami-cite:` scheme. The raw token is never shown: a key
    /// the pool does not know reads as the bracketed key, still legible
    /// and still honest about the gap.
    static func citationsResolved(_ text: String, in doc: LiquidDoc,
                                  style: OrigamiCitationStyle,
                                  linked: Bool = false) -> String {
        guard text.contains("[cite:") else { return text }
        guard let regex = try? NSRegularExpression(pattern: #"\[cite:([^\]]+)\]"#) else {
            return text
        }
        var out = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: out.length))
        for match in matches.reversed() {
            let key = out.substring(with: match.range(at: 1))
            let index = doc.references.firstIndex(where: { $0.id == key })
            let reference = index.map { doc.references[$0] }
            // The display text the author wrote, carried on the record
            // by the EPUB import.
            let citedAs = (reference?.citedAs).flatMap { text -> String? in
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }
            // The file's own number first (it agrees with the source's
            // visible reference list where one travels); the pool's
            // position stands in when the file carries none, so the
            // numbered styles always have a number to show.
            let number = reference?.number ?? index.map { $0 + 1 }
            // As written only when what was written reads as an inline
            // citation — a pasted passage or a long title is a record,
            // not a label.
            let inline = citedAs.flatMap { $0.count <= 80 ? $0 : nil }
            let record = reference.flatMap { BibTeXRecord.records(in: $0.bibtex).first }
            var label: String
            switch style {
            case .authorDate:
                // As written first — read, never re-derived; the
                // BibTeX author–date next; the work's title, clipped,
                // when the record names no author; a number last.
                label = inline
                    ?? authorDateLabel(of: record).map { "(\($0))" }
                    ?? record.flatMap { $0.title.isEmpty ? nil : $0.title }
                        .map { "(\(clippedLabel($0)))" }
                    ?? number.map { "[\($0)]" }
                    ?? "[\(key)]"
            case .numeric:
                label = number.map { "[\($0)]" } ?? inline ?? "[\(key)]"
            case .superscript:
                label = number.map(superscriptDigits) ?? inline ?? "[\(key)]"
            }
            if linked, reference != nil {
                let escaped = key.addingPercentEncoding(withAllowedCharacters: keyAllowed) ?? key
                label = "[\(label)](\(citationScheme):\(escaped))"
            }
            out = out.replacingCharacters(in: match.range, with: label) as NSString
        }
        return out as String
    }

    /// A title short enough to sit inline — clipped at a word break.
    private static func clippedLabel(_ text: String) -> String {
        guard text.count > 60 else { return text }
        let cut = text.prefix(60)
        let broken = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return broken + "\u{2026}"
    }

    /// 12 as ¹² — the raised small digits `<sup>` asks for, carried by
    /// the characters themselves so selection, links, and every view
    /// render them alike.
    private static func superscriptDigits(_ number: Int) -> String {
        let raised: [Character: Character] = [
            "0": "\u{2070}", "1": "\u{00B9}", "2": "\u{00B2}", "3": "\u{00B3}",
            "4": "\u{2074}", "5": "\u{2075}", "6": "\u{2076}", "7": "\u{2077}",
            "8": "\u{2078}", "9": "\u{2079}", "-": "\u{207B}"]
        return String(String(number).map { raised[$0] ?? $0 })
    }

    /// "Hegland 2025", "Nelson & Engelbart 1968", "Bush et al. 1945" —
    /// surnames from the entry's author field, the year when it has one.
    private static func authorDateLabel(of record: BibTeXRecord?) -> String? {
        guard let record else { return nil }
        let surnames = record.author
            .components(separatedBy: " and ")
            .map { name -> String in
                // BibTeX's "Last, First" names its surname outright;
                // "First Last" ends with it.
                if let comma = name.firstIndex(of: ",") {
                    return String(name[..<comma]).trimmingCharacters(in: .whitespaces)
                }
                return name.components(separatedBy: " ")
                    .last { !$0.isEmpty }?
                    .trimmingCharacters(in: .whitespaces) ?? ""
            }
            .filter { !$0.isEmpty }
        guard let first = surnames.first else { return nil }
        let names = switch surnames.count {
        case 1: first
        case 2: "\(first) & \(surnames[1])"
        default: "\(first) et al."
        }
        return record.year.isEmpty ? names : "\(names) \(record.year)"
    }

    /// The URL scheme a glossary dagger (and its opened brackets)
    /// carries; the readers catch it and toggle the definition.
    static let glossaryScheme = "origami-gloss"

    /// The concept id a glossary link points at — nil for other URLs.
    static func glossaryConceptID(from url: URL) -> String? {
        guard url.scheme == glossaryScheme else { return nil }
        let raw = String(url.absoluteString.dropFirst(glossaryScheme.count + 1))
        return raw.removingPercentEncoding ?? raw
    }

    /// A rendered paragraph with the document's glossary shown on its
    /// terms: after the first whole-word occurrence of each concept's
    /// name, the definition in brackets (`.bracketed`), or a clickable
    /// dagger whose definition opens inline when its id is in `open`
    /// (`.icon`) — the opened brackets carry the same link, so a click
    /// in them closes. `.hidden` returns the text untouched.
    static func glossaryAnnotated(_ attributed: AttributedString,
                                  in doc: LiquidDoc,
                                  display: GlossaryDisplay,
                                  open: Set<String> = []) -> AttributedString {
        guard display == .bracketed || display == .icon,
              !doc.concepts.isEmpty else { return attributed }
        let plain = String(attributed.characters)
        guard !plain.isEmpty else { return attributed }

        func isWordCharacter(_ character: Character) -> Bool {
            character.isLetter || character.isNumber
        }

        // Where each concept's definition attaches: after the first
        // whole-word occurrence of its name, as a character offset.
        var insertions: [(offset: Int, piece: AttributedString)] = []
        for concept in doc.concepts where !concept.description.isEmpty && !concept.name.isEmpty {
            var found: Range<String.Index>?
            // The name, and the words the author's glossary links marked
            // for it — whichever comes first in the paragraph.
            for form in [concept.name] + concept.markedForms where !form.isEmpty {
                var searchStart = plain.startIndex
                while let range = plain.range(of: form,
                                              options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                              range: searchStart..<plain.endIndex) {
                    let openOK = range.lowerBound == plain.startIndex
                        || !isWordCharacter(plain[plain.index(before: range.lowerBound)])
                    let closeOK = range.upperBound == plain.endIndex
                        || !isWordCharacter(plain[range.upperBound])
                    if openOK && closeOK {
                        if found.map({ range.lowerBound < $0.lowerBound }) ?? true { found = range }
                        break
                    }
                    searchStart = range.upperBound
                }
            }
            guard let found else { continue }

            let link = URL(string: glossaryScheme + ":"
                + (concept.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
                   ?? concept.id))
            var piece = AttributedString()
            switch display {
            case .bracketed:
                var definition = AttributedString(" [\(concept.description)]")
                definition.foregroundColor = .secondary
                piece = definition
            case .icon:
                if open.contains(concept.id) {
                    // Open, the ] marker gives way to the definition
                    // framed in brackets, in the body's own ink — a
                    // click anywhere in it closes.
                    var definition = AttributedString(" [\(concept.description)]")
                    definition.link = link
                    piece = definition
                } else {
                    var marker = AttributedString("]")
                    marker.link = link
                    piece = marker
                }
            case .hidden, .tab:
                break
            }
            insertions.append((plain.distance(from: plain.startIndex, to: found.upperBound),
                               piece))
        }
        guard !insertions.isEmpty else { return attributed }

        // Rebuilt in one pass, the pieces spliced in at their offsets.
        var result = AttributedString()
        var last = attributed.startIndex
        for (offset, piece) in insertions.sorted(by: { $0.offset < $1.offset }) {
            let cut = attributed.characters.index(attributed.startIndex, offsetBy: offset)
            guard cut >= last else { continue }   // overlapping names: first wins
            result += AttributedString(attributed[last..<cut])
            result += piece
            last = cut
        }
        result += AttributedString(attributed[last...])
        return result
    }

    /// The Tab overview of a paragraph: everything reads slightly grey
    /// except the glossary's terms, each Marked in Author's orange and
    /// clickable; an open term's definition follows its first
    /// occurrence in brackets, in full ink, itself a link so a click
    /// in the brackets closes it.
    static func glossaryOverviewed(_ attributed: AttributedString,
                                   in doc: LiquidDoc,
                                   open: Set<String> = []) -> AttributedString {
        var work = attributed
        work.foregroundColor = .secondary
        guard !doc.concepts.isEmpty else { return work }
        let plain = String(work.characters)
        guard !plain.isEmpty else { return work }

        func isWordCharacter(_ character: Character) -> Bool {
            character.isLetter || character.isNumber
        }

        var insertions: [(offset: Int, piece: AttributedString)] = []
        for concept in doc.concepts where !concept.description.isEmpty && !concept.name.isEmpty {
            let link = URL(string: glossaryScheme + ":"
                + (concept.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
                   ?? concept.id))
            var isFirst = true
            // The name, and the words the author's glossary links marked.
            for form in [concept.name] + concept.markedForms where !form.isEmpty {
            var searchStart = plain.startIndex
            while let range = plain.range(of: form,
                                          options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                          range: searchStart..<plain.endIndex) {
                searchStart = range.upperBound
                let openOK = range.lowerBound == plain.startIndex
                    || !isWordCharacter(plain[plain.index(before: range.lowerBound)])
                let closeOK = range.upperBound == plain.endIndex
                    || !isWordCharacter(plain[range.upperBound])
                guard openOK && closeOK else { continue }
                if let attributedRange = Range(range, in: work) {
                    work[attributedRange].foregroundColor = markColor
                    work[attributedRange].link = link
                }
                if isFirst, open.contains(concept.id) {
                    var definition = AttributedString(" [\(concept.description)]")
                    definition.link = link
                    insertions.append((plain.distance(from: plain.startIndex,
                                                      to: range.upperBound), definition))
                }
                isFirst = false
            }
            }
        }
        guard !insertions.isEmpty else { return work }

        var result = AttributedString()
        var last = work.startIndex
        for (offset, piece) in insertions.sorted(by: { $0.offset < $1.offset }) {
            let cut = work.characters.index(work.startIndex, offsetBy: offset)
            guard cut >= last else { continue }
            result += AttributedString(work[last..<cut])
            result += piece
            last = cut
        }
        result += AttributedString(work[last...])
        return result
    }

    // MARK: - Folding

    /// The fullwidth sentence enders — 。！？ end their sentence on
    /// their own; CJK text puts no space after them.
    static let fullwidthSentenceMarks: Set<Character> = ["\u{3002}", "\u{FF01}", "\u{FF1F}"]
    /// Closers that ride with the mark before them: a quote's or
    /// bracket's close belongs to the sentence it ends.
    static let trailingClosers: Set<Character> =
        ["\u{300D}", "\u{300F}", "\u{FF09}", "\u{3009}", "\u{300B}",
         "\u{3011}", "\u{3015}", "\u{FF5D}", ")", "\u{201D}", "\u{2019}"]

    /// The text split into sentences: a `.`, `!`, or `?` at a word's
    /// end (decimals and abbreviations mid-word do not break), or a
    /// fullwidth 。！？ anywhere — no following space required, a
    /// closing quote or bracket joining the sentence it ends.
    static func sentences(of text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        var iterator = text.makeIterator()
        var pending = iterator.next()
        var closeAfterCloser = false
        func close() {
            let sentence = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty { sentences.append(sentence) }
            current = ""
        }
        while let character = pending {
            let next = iterator.next()
            current.append(character)
            if closeAfterCloser {
                closeAfterCloser = false
                close()
            } else if character == "." || character == "!" || character == "?" {
                if next == nil || next?.isWhitespace == true {
                    close()
                }
            } else if fullwidthSentenceMarks.contains(character) {
                if let next, trailingClosers.contains(next) {
                    closeAfterCloser = true
                } else {
                    close()
                }
            }
            pending = next
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { sentences.append(tail) }
        return sentences
    }

    /// How far a document folds: 1 is the headings with their first
    /// sentences, 2 the headings alone, and one step more for every
    /// finer heading rank that can drop away. 0 for an empty body.
    static func maxFoldLevel(of doc: LiquidDoc) -> Int {
        guard let body = doc.body, !body.isEmpty else { return 0 }
        let ranks = Set(body.compactMap(\.heading))
        guard !ranks.isEmpty else { return 1 }
        return ranks.count + 1
    }

    /// The body folded to a level. Level 1: every heading, the first
    /// sentence of the paragraph that follows it, and every sentence
    /// carrying Author's ==Mark==. Level 2: the headings alone. Each
    /// level beyond drops the finest heading rank still showing.
    /// A heading id in `expanded` opens its whole subtree — everything
    /// under it, unfolded, until the next heading of its rank or
    /// coarser. Level 0 returns nil — the document unfolded.
    static func folded(_ doc: LiquidDoc, level: Int,
                       expanded: Set<String> = []) -> [LiquidDoc.Paragraph]? {
        guard level > 0, let body = doc.body, !body.isEmpty else { return nil }
        let clamped = min(level, maxFoldLevel(of: doc))
        let ranks = Set(body.compactMap(\.heading)).sorted()
        let cutoff = clamped <= 2
            ? (ranks.last ?? 1)
            : (ranks.dropLast(clamped - 2).last ?? ranks.first ?? 1)

        var out: [LiquidDoc.Paragraph] = []
        var awaitingFirst = true          // the section's opening sentence
        var expandedRank: Int?            // inside an opened subtree
        for paragraph in body {
            if let rank = paragraph.heading {
                if let openRank = expandedRank, rank <= openRank {
                    expandedRank = nil    // the opened subtree has ended
                }
                if expandedRank != nil {
                    out.append(paragraph)
                    continue
                }
                guard clamped == 1 || rank <= cutoff else { continue }
                out.append(paragraph)
                awaitingFirst = true
                if expanded.contains(paragraph.id) {
                    expandedRank = rank
                }
                continue
            }
            if expandedRank != nil {
                out.append(paragraph)     // opened section: everything, whole
                continue
            }
            guard clamped == 1 else { continue }
            guard paragraph.stretchID == nil, paragraph.tableID == nil,
                  paragraph.text != "---",
                  LiquidDoc.imageReference(in: paragraph.text) == nil else { continue }
            var chosen: [String] = []
            if awaitingFirst, let first = sentences(of: paragraph.text).first {
                chosen.append(first)
                awaitingFirst = false
            }
            // Marked sentences always surface — the author flagged them.
            for sentence in sentences(of: paragraph.text)
            where sentence.components(separatedBy: "==").count >= 3
                && !chosen.contains(sentence) {
                chosen.append(sentence)
            }
            if !chosen.isEmpty {
                out.append(LiquidDoc.Paragraph(id: paragraph.id, heading: nil,
                                               text: chosen.joined(separator: " ")))
            }
        }
        return out
    }

    /// The body folded to a find: every heading — the document's
    /// skeleton — and, in place, the full sentences carrying the term,
    /// so every match reads in its own context. Case- and diacritic-
    /// insensitive, the format's matching. Nil when the term is blank
    /// or nothing matches at all.
    static func folded(_ doc: LiquidDoc, matching term: String) -> [LiquidDoc.Paragraph]? {
        let wanted = term.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty, let body = doc.body, !body.isEmpty else { return nil }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        var out: [LiquidDoc.Paragraph] = []
        for paragraph in body {
            if paragraph.heading != nil {
                out.append(paragraph)
                continue
            }
            guard paragraph.text.range(of: wanted, options: options) != nil else { continue }
            let hits = sentences(of: paragraph.text)
                .filter { $0.range(of: wanted, options: options) != nil }
            guard !hits.isEmpty else { continue }
            out.append(LiquidDoc.Paragraph(id: paragraph.id, heading: nil,
                                           text: hits.joined(separator: " ")))
        }
        return out.contains(where: { $0.heading == nil }) ? out : nil
    }

    /// The reference list as readable sentences: each BibTeX entry
    /// parsed into "“Title” (Authors, Year)", the raw entry standing in
    /// when parsing fails. Pairs with the entry id for anchoring.
    static func readableReferences(of doc: LiquidDoc) -> [(id: String, text: String)] {
        doc.references.map { reference in
            let text = BibTeXRecord.records(in: reference.bibtex).first?.citationSentence
                ?? reference.bibtex
            return (reference.id, text)
        }
    }
}

// MARK: - Copy to Cite: the citation value

// Lives here, not beside CitationClipboard in ReaderQuote.swift: that file
// is Mac-only (AppKit pasteboard) while this value is pure Foundation and
// the visionOS target's EPUB import reads webCarrierPrefix.

/// One "Copy to Cite" citation. Written to the clipboard in three flavours
/// (private JSON, HTML hyperlink, plain quoted text) so the same command is a
/// usable paste in Word and a full-fidelity link in Origami Text / Author.
nonisolated struct OrigamiCitation: Codable, Sendable {
    /// The target document's address — the EPUB's OPF `dc:identifier` (e.g.
    /// `urn:uuid:…`). Author stores this as `citation.source`; Origami Text
    /// uses it to find the book in its library when a back-link is clicked.
    var to: String
    /// The paragraph id within the target, when the cite is paragraph- or
    /// span-scoped.
    var fragment: String?
    /// Link kind; defaults to `cites`.
    var rel: String?
    /// The quoted words (a selection) or the document title (a whole-doc cite)
    /// — what appears in quotation marks.
    var quotedText: String
    var author: String
    var year: String
    /// The citation's BibTeX, when known — carried for full provenance.
    var bibtex: String?
    /// The source document's title (from `<dc:title>` in the OPF). Author
    /// stores this as `citation.title` for its panel and bibliography.
    var documentTitle: String?
    /// The leaf filename of the source EPUB (e.g. "My Paper.epub"). Author
    /// stores this as `citation.filename`; the EPUB exporter writes a typed
    /// `{medium:"epub"}` source entry so Origami Text can open the file by
    /// name when the id lookup alone would fail.
    var documentFilename: String?
    /// Margin note or reader annotation attached to this citation — travels
    /// in Author's Annotation field and as a BibTeX `annotation` field.
    var annotation: String? = nil
    /// The print page the quoted words stand on, when the book records
    /// its pages — shown as "p. 12" in the visible citation.
    var page: String? = nil

    /// The identity carrier host. The link's *path* is the document id — never
    /// a filesystem location — so a citation resolves by identity inside the
    /// user's folder. The `https://` shape exists only so foreign editors
    /// (Pages especially) keep the hyperlink; nothing is ever fetched from it.
    /// Cross-app contract: Author writes and parses this prefix; EPUBReaderView
    /// intercepts it as a back-link. Change it in both apps together.
    static let webCarrierPrefix = "https://origamitext.app/o/"

    /// `origamitext://open/<edition>#<address>` — the link that opens a
    /// passage in whatever library has the edition. The address may itself
    /// be a canonical `path#id`, so its `#` is escaped (URLComponents
    /// decodes it again).
    static func openURL(edition: String, address: String?) -> String? {
        var pathAllowed = CharacterSet.urlPathAllowed
        pathAllowed.remove(charactersIn: "#?")
        var fragmentAllowed = CharacterSet.urlFragmentAllowed
        fragmentAllowed.remove(charactersIn: "#")
        guard !edition.isEmpty,
              let path = edition.addingPercentEncoding(withAllowedCharacters: pathAllowed)
        else { return nil }
        guard let address, !address.isEmpty else { return "origamitext://open/\(path)" }
        guard let tail = address.addingPercentEncoding(withAllowedCharacters: fragmentAllowed)
        else { return nil }
        return "origamitext://open/\(path)#\(tail)"
    }

    /// The address as written in the body: `to` or `to#fragment`.
    var address: String { to + (fragment.map { "#\($0)" } ?? "") }

    /// The in-app URL used inside the EPUB body and the reader:
    /// `origamitext://open/<to>?q=<quoted>#<fragment>`. Also what the
    /// clipboard's hyperlink and the BibTeX `url` carry now: the https
    /// carrier has no associated domain behind it, so nothing would ever
    /// open it (3 Dec 2026).
    var url: String {
        Self.openLink(to: to, fragment: fragment, quote: quotedText) ?? "origamitext://open/\(to)"
    }

    /// `origamitext://open/<to>?q=<quote>#<paragraph>` — the one form a
    /// paragraph citation's link takes, wherever Origami writes it. A
    /// `path#id` paragraph travels as `path%23id` (3 Dec 2026).
    static func openLink(to: String, fragment: String?, quote: String?) -> String? {
        guard var link = openURL(edition: to, address: nil) else { return nil }
        if let quote, !quote.isEmpty {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+#?")
            link += "?q=" + (quote.addingPercentEncoding(withAllowedCharacters: allowed) ?? quote)
        }
        if let fragment, !fragment.isEmpty {
            var allowed = CharacterSet.urlFragmentAllowed
            allowed.remove(charactersIn: "#")
            link += "#" + (fragment.addingPercentEncoding(withAllowedCharacters: allowed) ?? fragment)
        }
        return link
    }

    /// Splits an Origami open link — `origamitext://open/<to>?q=…#<para>`,
    /// or the older `https://origamitext.app/o/…` carrier, still read — into
    /// the book, the paragraph (percent-decoded, so `path%23id` reads as
    /// `path#id`) and the quoted words. Nil for any other URL (3 Dec 2026).
    static func parseOpenLink(_ href: String) -> (to: String, fragment: String?, quote: String?)? {
        var rest: String
        if let range = href.range(of: "origamitext://open/", options: .caseInsensitive) {
            rest = String(href[range.upperBound...])
        } else if href.hasPrefix(webCarrierPrefix) {
            rest = String(href.dropFirst(webCarrierPrefix.count))
        } else {
            return nil
        }
        var fragment: String?
        if let hash = rest.firstIndex(of: "#") {
            let raw = String(rest[rest.index(after: hash)...])
            fragment = raw.removingPercentEncoding ?? raw
            rest = String(rest[..<hash])
        }
        var quote: String?
        if let mark = rest.firstIndex(of: "?") {
            for pair in rest[rest.index(after: mark)...].split(separator: "&") {
                let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
                guard parts.first == "q" else { continue }
                let raw = parts.count == 2 ? parts[1] : ""
                quote = raw.removingPercentEncoding ?? raw
                break
            }
            rest = String(rest[..<mark])
        }
        let to = rest.removingPercentEncoding ?? rest
        guard !to.isEmpty else { return nil }
        return (to, fragment?.isEmpty == false ? fragment : nil, quote?.isEmpty == false ? quote : nil)
    }

    /// Where a citation's BibTeX says it opens: the book, the paragraph and
    /// the quoted words. `vm-id` first (`<to>#<para>`) — never a creation
    /// date, which older Visual-Meta put there — then the `url`/`weburl`
    /// open link, whose paragraph also fills in a vm-id naming only the
    /// book, then `origami-source-id`. The words: the `quote` field, else
    /// the link's `?q=` (3 Dec 2026).
    static func openTarget(bibtexFields fields: [String: String])
        -> (to: String, fragment: String?, quote: String?, sourceFile: String?)? {
        func field(_ name: String) -> String? {
            let value = fields[name]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? nil : value
        }
        let link = ["url", "weburl"].lazy.compactMap { field($0) }.compactMap(parseOpenLink).first
        var to: String?
        var fragment: String?
        if let vmID = field("vm-id"), LiquidDoc.parseISO8601(vmID) == nil {
            if let hash = vmID.firstIndex(of: "#") {
                to = String(vmID[..<hash])
                fragment = String(vmID[vmID.index(after: hash)...])
            } else {
                to = vmID
            }
        }
        if let link, to == nil || to == link.to {
            to = link.to
            fragment = fragment ?? link.fragment
        }
        to = to ?? field("origami-source-id")
        guard let to, !to.isEmpty else { return nil }
        return (to, fragment?.isEmpty == false ? fragment : nil,
                field("quote") ?? link?.quote, field("origami-source-file"))
    }

    /// Where a citation in `doc` opens, by its key: the reference's BibTeX
    /// (or, for an internal citation keyed by its address, the link's),
    /// read by `openTarget`; a link carrying no BibTeX names its book and
    /// paragraph itself. Nil for a citation naming no Origami document
    /// (3 Dec 2026).
    static func openTarget(ofCitation key: String, in doc: LiquidDoc)
        -> (to: String, fragment: String?, quote: String?, sourceFile: String?)? {
        let link = doc.links.first { $0.to == key }
        if let bibtex = doc.references.first(where: { $0.id == key })?.bibtex ?? link?.bibtex,
           let fields = BibTeXParser.first(bibtex)?.fields,
           let target = openTarget(bibtexFields: fields) {
            return target
        }
        if let link { return (link.to, link.fragment, link.span, nil) }
        return nil
    }

    /// The paragraph a citation lands on: its id as given, the same element
    /// in the other form (bare id ↔ `path#id`), and — when the id is gone
    /// or was never written — the paragraph carrying the quoted words.
    /// Nil when nothing matches (3 Dec 2026).
    static func landingParagraphID(fragment: String?, quote: String?,
                                   in paragraphs: [LiquidDoc.Paragraph]) -> String? {
        if let fragment, !fragment.isEmpty {
            if paragraphs.contains(where: { $0.id == fragment }) { return fragment }
            if let same = AnnotationAnchor.sameElement(fragment, in: paragraphs) { return same.id }
        }
        let words = (quote ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return nil }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        func flattened(_ text: String) -> String {
            text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        // The whole quote first; then its opening words, which survive
        // a quote that ran across paragraphs or was trimmed in the citing.
        for probe in [words.joined(separator: " "), words.prefix(8).joined(separator: " ")]
        where probe.count >= 12 || probe == words.joined(separator: " ") {
            if let hit = paragraphs.first(where: { flattened($0.text).range(of: probe, options: options) != nil }) {
                return hit.id
            }
        }
        return nil
    }

    /// The Pages/Word-safe carrier written to the clipboard hyperlink:
    /// `https://origamitext.app/o/<to>?q=<quoted>#<fragment>`. Identity in the
    /// path; resolved locally, not over the network.
    var webURL: String { appendingQuoteAndFragment(to: Self.webCarrierPrefix + to) }

    /// Appends the hidden quote (`?q=`) and paragraph (`#fragment`) to a base
    /// URL — shared by the in-app and carrier forms so they never drift.
    private func appendingQuoteAndFragment(to base: String) -> String {
        var string = base
        if !quotedText.isEmpty {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+#?")
            let encoded = quotedText.addingPercentEncoding(withAllowedCharacters: allowed) ?? quotedText
            string += "?q=\(encoded)"
        }
        if let fragment, !fragment.isEmpty { string += "#\(fragment)" }
        return string
    }

    /// The visible citation marker shown in Word/Pages and as plain text:
    /// `(Author, Year)`, or `(source)` when neither is known. The quoted words
    /// are never shown — they live in the link — so the citation reads as one
    /// tidy package the user is unlikely to edit apart.
    var marker: String {
        let inside = [author, year, page.map { "p. \($0)" } ?? ""]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
        return inside.isEmpty ? "(source)" : "(\(inside))"
    }

    /// The clean, visible sentence — “Quoted” (Author, Year) — kept for the
    /// native Origami/Author draft editors, which show the quote in full.
    var displaySentence: String {
        "“\(quotedText)” (\(author), \(year)\(page.map { ", p. \($0)" } ?? ""))"
    }

    /// The form inserted into an Origami/Author draft: the sentence plus the
    /// bracketed address, so the editor makes a span-scoped `cites` link on
    /// save (the quotation before the address becomes the span).
    var insertionText: String { "\(displaySentence) [\(address)]" }

    /// The entry synthesized when the writer supplied no richer BibTeX —
    /// the quoted words (or title), author, year, and the vm-id address:
    /// still one valid entry.
    var fallbackBibTeX: String {
        OrigamiReading.bibTeXEntry(title: quotedText, author: author,
                                   year: year, address: address)
    }
}

// MARK: - Context engine
//
// The context panel's engine, shared by the Mac, iPhone and Vision Pro
// (stage A of CONTEXT-PANEL-PLAN.md). A selection becomes a
// `ContextQuery` — the words and what kind of thing they look like —
// offline and cheaply, so it is ready by the time the selection dot
// appears. `ContextPaperFindings` then answers it from the open paper
// alone (ring 1), and gives the one-line quick answer the dot's menu
// shows before anything is opened. The library, the reader's notes and
// the online rings belong to each platform's panel.

// MARK: - The query

struct ContextQuery: Hashable {
    /// What the words look like, decided in this order (plan §3).
    enum Kind: String, Hashable {
        case citation, identifier, figureOrTable, name, number, symbol, term, claim, passage

        var label: String {
            switch self {
            case .citation: "Citation"
            case .identifier: "Identifier"
            case .figureOrTable: "Figure or Table"
            case .name: "Name"
            case .number: "Number"
            case .symbol: "Symbol"
            case .term: "Term"
            case .claim: "Claim"
            case .passage: "Passage"
            }
        }
    }

    /// The selected words, trimmed.
    let text: String
    let kind: Kind
    /// A citation: the reference the words are the inline form of.
    var reference: LiquidDoc.Reference?
    /// An identifier: where it resolves (doi.org, the URL, arXiv).
    var identifierURL: URL?
    /// A figure, table or equation: its label as written ("Figure 3").
    var label: String?

    /// Classifies the words. `isKnownName` asks the platform whether a
    /// person, place or organisation is known (the Mac's People).
    static func make(text raw: String, doc: LiquidDoc?,
                     isKnownName: (String) -> Bool = { _ in false }) -> ContextQuery {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let bare = text.trimmingCharacters(in: CharacterSet(charactersIn: "()[]{}.,;:"))
        // 1. Citation: the words are the inline form of a reference.
        if let doc, let reference = reference(citedAs: text, in: doc) {
            return ContextQuery(text: text, kind: .citation, reference: reference)
        }
        // 2. Identifier: a DOI, URL, arXiv id or ISBN.
        if let url = identifierURL(for: bare) {
            return ContextQuery(text: text, kind: .identifier, identifierURL: url)
        }
        // 3. Figure, table or equation, by its label.
        if let match = bare.range(of: #"^(fig(ure)?|tab(le)?|eq(uation)?)\.?\s*\d+[a-z]?"#,
                                  options: [.regularExpression, .caseInsensitive]),
           match.lowerBound == bare.startIndex {
            return ContextQuery(text: text, kind: .figureOrTable, label: String(bare[match]))
        }
        let words = text.split(whereSeparator: \.isWhitespace)
        // 4. A name the platform knows.
        if words.count <= 5, text.count <= 80, isKnownName(bare) {
            return ContextQuery(text: text, kind: .name)
        }
        // 5. A number, with or without its unit.
        if text.count <= 24,
           bare.range(of: #"^[~≈<>≤≥±−-]?\s*\d[\d,.\s]*\s*(%|[A-Za-zµΩ°/]{1,5})?$"#,
                      options: .regularExpression) != nil {
            return ContextQuery(text: text, kind: .number)
        }
        // 6. A symbol: a token of a character or two, or Greek.
        if words.count == 1, bare.count <= 3, !bare.isEmpty,
           bare.count == 1 || bare.unicodeScalars.contains(where: { (0x0370...0x03FF).contains($0.value) }) {
            return ContextQuery(text: text, kind: .symbol)
        }
        // 7. A term: one to five words.
        if words.count <= 5, text.count <= 80 {
            return ContextQuery(text: text, kind: .term)
        }
        // 8. A claim: a sentence, or words that claim.
        let claimWords = #"\b(we (show|find|found|demonstrate|argue|propose)|results? (show|indicate|suggest)|significant(ly)?|evidence|suggests?|demonstrates?)\b"#
        if words.count <= 60,
           text.last.map({ ".!?".contains($0) }) == true
            || text.range(of: claimWords, options: [.regularExpression, .caseInsensitive]) != nil {
            return ContextQuery(text: text, kind: .claim)
        }
        return ContextQuery(text: text, kind: .passage)
    }

    /// The reference whose inline form the words are: "[3]" or "3" by
    /// the source's own numbering, "(Hegland 2025)" or "Hegland 2025" by
    /// the citation as written.
    static func reference(citedAs text: String, in doc: LiquidDoc) -> LiquidDoc.Reference? {
        let folded = plainKey(text)
        guard !folded.isEmpty, folded.count <= 80 else { return nil }
        if let number = Int(folded) {
            return doc.references.first { $0.number == number }
        }
        // Author-year needs a year in the words, or every surname would
        // read as a citation.
        guard folded.range(of: #"\b(1[5-9]|20)\d\d[a-z]?\b"#, options: .regularExpression) != nil
        else { return nil }
        return doc.references.first { reference in
            guard let cited = reference.citedAs.map(plainKey), !cited.isEmpty else { return false }
            // An author–date import shows only the year (9 Dec 2026,
            // AuthorDateReferences): a bare year is that reference only
            // alone, or with its first author's surname beside it — never
            // any words that happen to hold the year.
            if cited.range(of: #"^\d{4}[a-z]?$"#, options: .regularExpression) != nil {
                if folded == cited { return true }
                guard folded.contains(cited),
                      let author = BibTeXParser.first(reference.bibtex)?.fields["author"],
                      let surname = author.split(separator: ",").first.map({ plainKey(String($0)) }),
                      !surname.isEmpty else { return false }
                return folded.contains(surname)
            }
            return cited == folded || cited.contains(folded) || folded.contains(cited)
        }
    }

    /// Lowercased, brackets and edge punctuation away, spaces single.
    private static func plainKey(_ text: String) -> String {
        text.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "()[] .,;:"))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    static func identifierURL(for text: String) -> URL? {
        guard !text.contains(" ") else { return nil }
        if let range = text.range(of: #"10\.\d{4,9}/\S+"#, options: .regularExpression) {
            return URL(string: "https://doi.org/" + text[range])
        }
        if text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://") {
            return URL(string: text)
        }
        if let range = text.range(of: #"^(arxiv:)?\d{4}\.\d{4,5}(v\d+)?$"#,
                                   options: [.regularExpression, .caseInsensitive]) {
            let id = text[range].replacingOccurrences(of: "arxiv:", with: "", options: .caseInsensitive)
            return URL(string: "https://arxiv.org/abs/" + id)
        }
        let digits = text.filter { $0.isNumber || $0 == "X" || $0 == "x" }
        if text.range(of: #"^(isbn[:\s]*)?[\d-]{9,17}[\dXx]$"#,
                      options: [.regularExpression, .caseInsensitive]) != nil,
           digits.count == 10 || digits.count == 13 {
            return URL(string: "https://openlibrary.org/isbn/" + digits)
        }
        return nil
    }

    /// A body paragraph's words as a reader sees them: citation tokens,
    /// link targets, image markup and emphasis marks taken out. Keep in
    /// step with ReadingAnalyzer.plainSentenceText on the Mac.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: #"\[cites?:[^\]]+\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"!\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: #"(?<![\w*])\*(?!\s)|(?<!\s)\*(?![\w*])"#, with: "",
                                  options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Ring 1: this paper

/// What the open paper itself says about the words.
struct ContextPaperFindings {
    /// How many times the paper uses the words, case aside.
    var uses = 0
    /// The first and last sentences using them (last nil when the same).
    var firstUse: String?
    var lastUse: String?
    /// The paper's own glossary entry (its Defined Concepts).
    var definition: (name: String, description: String)?
    /// A citation: the reference as one readable line, and where it is.
    var citationLine: String?
    var citationURL: URL?
    /// A figure or table: its caption, where it stands, how often the
    /// paper discusses it.
    var caption: String?
    var captionParagraphID: String?
    var mentions = 0
    /// A symbol: the sentence where the paper says what it stands for.
    var symbolDefinition: String?

    static func gather(for query: ContextQuery, in doc: LiquidDoc) -> ContextPaperFindings {
        var found = ContextPaperFindings()
        let words = query.text
        let paragraphs = (doc.body ?? []).filter { !doc.visualMetaParagraphIDs.contains($0.id) }
        if words.count <= 80 {
            found.uses = occurrences(of: words, in: paragraphs)
            let uses = firstAndLastUse(of: words, in: paragraphs)
            found.firstUse = uses.first
            found.lastUse = uses.last
            found.definition = definition(of: words, in: doc)
        }
        switch query.kind {
        case .citation:
            if let reference = query.reference {
                found.citationLine = line(for: reference)
                found.citationURL = url(for: reference)
            }
        case .figureOrTable:
            if let label = query.label {
                let figure = caption(labelled: label, in: paragraphs)
                found.caption = figure?.caption
                found.captionParagraphID = figure?.paragraphID
                found.mentions = max(occurrences(of: label, in: paragraphs) - (figure == nil ? 0 : 1), 0)
            }
        case .symbol:
            found.symbolDefinition = symbolDefinition(of: words, in: paragraphs)
        default:
            break
        }
        return found
    }

    /// The single line the dot's menu shows before anything is opened —
    /// nil when the paper has nothing better to say than the words.
    /// `definition` is the platform's own glossary answer, which wins.
    func quickAnswer(for query: ContextQuery,
                     definition outside: (name: String, description: String)? = nil) -> String? {
        let line: String?
        if let citationLine {
            line = citationLine
        } else if query.kind == .identifier, let host = query.identifierURL?.host() {
            line = "Opens at \(host)"
        } else if let caption {
            line = mentions > 0 ? "\(caption) · discussed \(Self.times(mentions))" : caption
        } else if let defined = outside ?? definition, !defined.description.isEmpty {
            line = defined.description
        } else if let symbolDefinition {
            line = symbolDefinition
        } else if query.kind == .claim || query.kind == .passage {
            line = nil
        } else if uses > 1 {
            line = "Used \(Self.times(uses)) in this paper"
        } else if uses == 1 {
            line = "Only here in this paper"
        } else {
            line = nil
        }
        return line.map { Self.clipped($0, to: 90) }
    }

    /// The findings as words, kept as a comment on the selection.
    func keptText(for query: ContextQuery,
                  definition outside: (name: String, description: String)? = nil,
                  extra: [String] = []) -> String {
        var lines = ["Context (\(query.kind.label.lowercased()))"]
        if let defined = outside ?? definition {
            lines.append("Definition: \(defined.name) — \(defined.description)")
        }
        if let citationLine { lines.append("Reference: \(citationLine)") }
        if let url = citationURL ?? query.identifierURL { lines.append(url.absoluteString) }
        if let caption { lines.append("\(caption) (discussed \(Self.times(mentions)))") }
        if let symbolDefinition { lines.append("Defined: \(symbolDefinition)") }
        if uses > 0 { lines.append("Used \(Self.times(uses)) in this paper.") }
        if let firstUse { lines.append("First: \(firstUse)") }
        if let lastUse { lines.append("Last: \(lastUse)") }
        lines.append(contentsOf: extra)
        return lines.joined(separator: "\n")
    }

    static func times(_ count: Int) -> String {
        switch count {
        case 1: "once"
        case 2: "twice"
        default: "\(count) times"
        }
    }

    static func clipped(_ text: String, to length: Int) -> String {
        let flat = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard flat.count > length else { return flat }
        return String(flat.prefix(length - 1)).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }

    // MARK: Lookups

    static func occurrences(of words: String, in paragraphs: [LiquidDoc.Paragraph]) -> Int {
        let needle = words.lowercased()
        guard !needle.isEmpty else { return 0 }
        var count = 0
        for paragraph in paragraphs {
            var text = ContextQuery.plain(paragraph.text).lowercased()[...]
            while let range = text.range(of: needle) {
                count += 1
                text = text[range.upperBound...]
            }
        }
        return count
    }

    static func firstAndLastUse(of words: String, in paragraphs: [LiquidDoc.Paragraph])
        -> (first: String?, last: String?) {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let using = paragraphs
            .filter { $0.heading == nil }
            .map { ContextQuery.plain($0.text) }
            .filter { $0.range(of: words, options: options) != nil }
        func sentences(of text: String) -> [String] {
            let tokenizer = NLTokenizer(unit: .sentence)
            tokenizer.string = text
            return tokenizer.tokens(for: text.startIndex..<text.endIndex)
                .map { String(text[$0]).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.range(of: words, options: options) != nil }
        }
        guard let first = using.first.flatMap({ sentences(of: $0).first }) else { return (nil, nil) }
        let last = using.last.flatMap { sentences(of: $0).last }
        return (first, last == first ? nil : last)
    }

    /// The paper's Defined Concept named (or marked) by the words.
    static func definition(of words: String, in doc: LiquidDoc) -> (name: String, description: String)? {
        let key = words.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "“”\"'‘’.,;:!?()[] "))
        guard !key.isEmpty else { return nil }
        guard let concept = doc.concepts.first(where: { concept in
            concept.name.lowercased() == key
                || concept.markedForms.contains { $0.lowercased() == key }
        }) else { return nil }
        let text = concept.userDefinition?.isEmpty == false
            ? concept.userDefinition ?? "" : concept.description
        return text.isEmpty ? nil : (concept.name, text)
    }

    /// "Hegland, F. (2025). The Title. Venue." from the reference's BibTeX.
    static func line(for reference: LiquidDoc.Reference) -> String {
        let fields = BibTeXParser.first(reference.bibtex)?.fields ?? [:]
        func field(_ name: String) -> String? {
            fields[name].map { $0.replacingOccurrences(of: #"[{}]"#, with: "", options: .regularExpression) }
                .flatMap { $0.isEmpty ? nil : $0 }
        }
        var head = ""
        if let author = field("author") {
            let names = author.components(separatedBy: " and ")
            head = names.count > 2 ? names[0] + " et al." : names.joined(separator: " & ")
        }
        if let year = field("year") { head += head.isEmpty ? year : " (\(year))" }
        let parts = [head, field("title"), field("journal") ?? field("booktitle") ?? field("publisher")]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? (reference.citedAs ?? reference.id)
            : parts.map { $0.hasSuffix(".") ? $0 : $0 + "." }.joined(separator: " ")
    }

    static func url(for reference: LiquidDoc.Reference) -> URL? {
        let fields = BibTeXParser.first(reference.bibtex)?.fields ?? [:]
        if let doi = fields["doi"], !doi.isEmpty {
            return URL(string: doi.hasPrefix("http") ? doi : "https://doi.org/" + doi)
        }
        return fields["url"].flatMap(URL.init(string:))
    }

    /// The caption paragraph that begins with the label ("Figure 3:"),
    /// figure markup or plain caption alike.
    static func caption(labelled label: String, in paragraphs: [LiquidDoc.Paragraph])
        -> (caption: String, paragraphID: String)? {
        let number = label.filter { $0.isNumber || $0.isLetter && $0.isLowercase && label.last == $0 }
        let stem = label.lowercased().hasPrefix("t") ? "tab(le)?"
            : label.lowercased().hasPrefix("e") ? "eq(uation)?" : "fig(ure)?"
        let pattern = #"^\s*"# + stem + #"\.?\s*"# + NSRegularExpression.escapedPattern(for: number) + #"\b"#
        for paragraph in paragraphs {
            let text = ContextQuery.plain(paragraph.text)
            if text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return (clipped(text, to: 160), paragraph.id)
            }
        }
        return nil
    }

    /// The sentence that says what a symbol stands for: "where k is…",
    /// "k denotes…", "let k be…".
    static func symbolDefinition(of symbol: String, in paragraphs: [LiquidDoc.Paragraph]) -> String? {
        let s = NSRegularExpression.escapedPattern(for: symbol)
        let pattern = #"(where|let)\s+"# + s + #"\s+(is|be|denotes|represents|stands for)\b|(?<!\w)"#
            + s + #"\s+(denotes|represents|stands for|is defined as)\b"#
        for paragraph in paragraphs where paragraph.heading == nil {
            let text = ContextQuery.plain(paragraph.text)
            guard let hit = text.range(of: pattern, options: .regularExpression) else { continue }
            let tokenizer = NLTokenizer(unit: .sentence)
            tokenizer.string = text
            if let sentence = tokenizer.tokens(for: text.startIndex..<text.endIndex)
                .first(where: { $0.overlaps(hit) }) {
                return clipped(String(text[sentence]), to: 200)
            }
        }
        return nil
    }
}

// MARK: - Ring 2 helpers: your library

extension ContextPaperFindings {
    /// The library's papers whose reference lists name this one — by DOI
    /// when both carry one, else by normalised title.
    static func papers(citing doc: LiquidDoc, among library: [LiquidDoc]) -> [LiquidDoc] {
        func key(_ title: String) -> String {
            title.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        let title = key(doc.title)
        let doi = doc.doi?.lowercased()
        guard title.count > 8 || doi != nil else { return [] }
        return library.filter { other in
            other.id != doc.id && other.references.contains { reference in
                let fields = BibTeXParser.first(reference.bibtex)?.fields ?? [:]
                if let doi, let cited = fields["doi"]?.lowercased(), cited.hasSuffix(doi) { return true }
                return key(BibTeXParser.displayText(fields["title"] ?? "")) == title
            }
        }
    }

    /// The library's papers with the person among their authors.
    static func papers(by name: String, among library: [LiquidDoc]) -> [LiquidDoc] {
        let needle = name.lowercased()
        return library.filter { doc in
            (doc.authors + [doc.displayAuthor]).contains { $0.lowercased().contains(needle) }
        }
    }
}

// MARK: - Ring 3: the scholarly record (online, only when the panel opens)

/// The online providers, each answering from one free, keyless source and
/// each with its own switch (Settings), "Local only" turning all of them
/// off. Nothing here runs at launch: only an open context panel asks, and
/// what it sends is the selected words. Answers are kept for the session.
enum ContextOnline {
    static let localOnlyKey = "contextLocalOnly"
    static let conceptKey = "contextOnlineWikipedia"
    static let worksKey = "contextOnlineOpenAlex"
    static let passagesKey = "contextOnlineSemanticScholar"

    static func isOn(_ key: String) -> Bool {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: localOnlyKey) else { return false }
        return defaults.object(forKey: key) as? Bool ?? true
    }

    struct Concept: Hashable, Sendable {
        var title: String
        var extract: String
        var url: URL?
        /// Wikidata's short description ("American computer scientist"),
        /// as Wikipedia's summary carries it (29 Nov 2026).
        var detail: String? = nil
        /// The article's lead picture, small.
        var thumbnail: URL? = nil
    }

    struct Work: Hashable, Sendable {
        var title: String
        var authors: String
        var year: Int?
        var doi: String?
        var url: URL? { doi.flatMap { URL(string: $0.hasPrefix("http") ? $0 : "https://doi.org/" + $0) } }
    }

    struct Passage: Hashable, Sendable {
        var text: String
        var title: String
        var url: URL?
    }

    /// Which providers answer which kinds (plan §4).
    static func asksConcept(_ kind: ContextQuery.Kind) -> Bool { [.term, .name].contains(kind) }
    static func asksWorks(_ kind: ContextQuery.Kind) -> Bool {
        [.term, .claim, .passage, .identifier, .citation].contains(kind)
    }
    static func asksPassages(_ kind: ContextQuery.Kind) -> Bool { [.claim, .passage, .term].contains(kind) }

    // MARK: Session cache

    @MainActor private static var conceptCache: [String: Concept?] = [:]
    @MainActor private static var worksCache: [String: [Work]] = [:]
    @MainActor private static var passagesCache: [String: [Passage]] = [:]

    private static func get(_ url: URL) async -> Any? {
        // Short: the panel is read now or not at all.
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("OrigamiText/1.1 (https://github.com/frodehegland/OrigamiText)",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
    }

    /// Wikipedia's summary of the term: the article it redirects to, else
    /// the first search hit.
    @MainActor static func concept(for term: String) async -> Concept? {
        if let cached = conceptCache[term.lowercased()] { return cached }
        func summary(_ title: String) async -> Concept? {
            let path = title.replacingOccurrences(of: " ", with: "_")
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
            guard let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/" + path),
                  let object = await get(url) as? [String: Any],
                  (object["type"] as? String) != "disambiguation",
                  let extract = object["extract"] as? String, !extract.isEmpty else { return nil }
            let page = ((object["content_urls"] as? [String: Any])?["desktop"] as? [String: Any])?["page"] as? String
            let thumbnail = (object["thumbnail"] as? [String: Any])?["source"] as? String
            return Concept(title: object["title"] as? String ?? title, extract: extract,
                           url: page.flatMap(URL.init(string:)),
                           detail: (object["description"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                           thumbnail: thumbnail.flatMap(URL.init(string:)))
        }
        var found = await summary(term)
        if found == nil,
           let url = URL(string: "https://en.wikipedia.org/w/api.php?action=query&list=search&format=json&srlimit=1&srsearch=" + encoded(term)),
           let object = await get(url) as? [String: Any],
           let first = ((object["query"] as? [String: Any])?["search"] as? [[String: Any]])?.first,
           let title = first["title"] as? String {
            found = await summary(title)
        }
        conceptCache[term.lowercased()] = found
        return found
    }

    /// OpenAlex's works for the words — a DOI looked up directly.
    @MainActor static func works(for text: String, doi: String? = nil) async -> [Work] {
        let cacheKey = (doi ?? text).lowercased()
        if let cached = worksCache[cacheKey] { return cached }
        let select = "&select=title,publication_year,doi,authorships"
        let url: URL? = if let doi {
            URL(string: "https://api.openalex.org/works/doi:" + encoded(doi) + "?" + select.dropFirst())
        } else {
            URL(string: "https://api.openalex.org/works?per-page=4&search=" + encoded(String(text.prefix(300))) + select)
        }
        var out: [Work] = []
        if let url, let object = await get(url) as? [String: Any] {
            let results = (object["results"] as? [[String: Any]]) ?? (object["title"] != nil ? [object] : [])
            out = results.compactMap { work in
                guard let title = work["title"] as? String, !title.isEmpty else { return nil }
                let names = (work["authorships"] as? [[String: Any]] ?? [])
                    .compactMap { ($0["author"] as? [String: Any])?["display_name"] as? String }
                let authors = names.count > 2 ? names[0] + " et al." : names.joined(separator: " & ")
                return Work(title: title, authors: authors, year: work["publication_year"] as? Int,
                            doi: (work["doi"] as? String)?.replacingOccurrences(of: "https://doi.org/", with: ""))
            }
        }
        worksCache[cacheKey] = out
        return out
    }

    /// Semantic Scholar's passages from open-access papers using the words
    /// — nil when the service would not answer (its shared tier is often
    /// busy), which is not remembered, so the next opening asks again.
    @MainActor static func passages(for text: String) async -> [Passage]? {
        let cacheKey = text.lowercased()
        if let cached = passagesCache[cacheKey] { return cached }
        guard let url = URL(string: "https://api.semanticscholar.org/graph/v1/snippet/search?limit=3&query="
                            + encoded(String(text.prefix(300)))),
              let object = await get(url) as? [String: Any] else { return nil }
        var out: [Passage] = []
        if let data = object["data"] as? [[String: Any]] {
            out = data.compactMap { hit in
                guard let snippet = (hit["snippet"] as? [String: Any])?["text"] as? String else { return nil }
                let title = (hit["paper"] as? [String: Any])?["title"] as? String ?? "A paper"
                let search = URL(string: "https://www.semanticscholar.org/search?q=" + encoded(title))
                return Passage(text: ContextPaperFindings.clipped(snippet, to: 320), title: title, url: search)
            }
        }
        passagesCache[cacheKey] = out
        return out
    }
}

/// The online ring in a context panel — shared by the Mac and Vision Pro.
/// Each source says what it sends; a switched-off source says so rather
/// than vanishing, so the reader knows what was and was not asked.
struct ContextOnlineSection: View {
    let query: ContextQuery
    /// The reader's preferred reading size for excerpts.
    var excerptSize: CGFloat = 15
    @State private var concept: ContextOnline.Concept?
    @State private var works: [ContextOnline.Work] = []
    @State private var passages: [ContextOnline.Passage] = []
    @State private var passagesBusy = false
    /// The sources still being asked, by their Settings key — each its own
    /// spinner, so a slow one (Semantic Scholar, often) holds only its own
    /// (3 Dec 2026, Frode: the spinner took very long to stop).
    @State private var asking: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if ContextOnline.asksConcept(query.kind) {
                source("Wikipedia", key: ContextOnline.conceptKey) {
                    if let concept {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(concept.title).font(.body.weight(.semibold))
                            Text(ContextPaperFindings.clipped(concept.extract, to: 360))
                                .font(.system(size: excerptSize))
                            if let url = concept.url {
                                Link("Read on Wikipedia", destination: url).font(.callout)
                            }
                        }
                    } else if !asking.contains(ContextOnline.conceptKey) {
                        quiet("Nothing found.")
                    }
                }
            }
            if ContextOnline.asksWorks(query.kind) {
                source("Related Works \u{00B7} OpenAlex", key: ContextOnline.worksKey) {
                    if works.isEmpty, !asking.contains(ContextOnline.worksKey) { quiet("Nothing found.") }
                    ForEach(works, id: \.self) { work in
                        VStack(alignment: .leading, spacing: 1) {
                            if let url = work.url {
                                Link(work.title, destination: url)
                                    .font(.system(size: excerptSize, weight: .medium))
                                    .multilineTextAlignment(.leading)
                            } else {
                                Text(work.title).font(.system(size: excerptSize, weight: .medium))
                            }
                            Text([work.authors, work.year.map(String.init) ?? ""]
                                .filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if ContextOnline.asksPassages(query.kind) {
                source("Who Else Says This \u{00B7} Semantic Scholar", key: ContextOnline.passagesKey) {
                    if passagesBusy {
                        quiet("Semantic Scholar is busy \u{2014} try again shortly.")
                    } else if passages.isEmpty, !asking.contains(ContextOnline.passagesKey) {
                        quiet("Nothing found.")
                    }
                    ForEach(passages, id: \.self) { passage in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\u{201C}\(passage.text)\u{201D}").font(.system(size: excerptSize))
                            if let url = passage.url {
                                Link(passage.title, destination: url).font(.caption)
                            } else {
                                Text(passage.title).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .task(id: query) { await ask() }
    }

    @ViewBuilder private func source<Content: View>(_ name: String, key: String,
                                                    @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(name.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if asking.contains(key), ContextOnline.isOn(key) { ProgressView().controlSize(.mini) }
            }
            if ContextOnline.isOn(key) {
                content()
            } else {
                quiet("Off in Settings \u{2014} nothing sent.")
            }
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.tertiary)
    }

    private func ask() async {
        concept = nil; works = []; passages = []; passagesBusy = false
        let words = query.text
        let wanted = [ContextOnline.conceptKey, ContextOnline.worksKey, ContextOnline.passagesKey].filter {
            ContextOnline.isOn($0) && (($0 == ContextOnline.conceptKey && ContextOnline.asksConcept(query.kind))
                || ($0 == ContextOnline.worksKey && ContextOnline.asksWorks(query.kind))
                || ($0 == ContextOnline.passagesKey && ContextOnline.asksPassages(query.kind)))
        }
        asking = Set(wanted)
        defer { asking = [] }
        // A selection still settling is not asked about.
        try? await Task.sleep(for: .milliseconds(400))
        if Task.isCancelled { return }
        let doi = query.identifierURL?.host() == "doi.org"
            ? String(query.identifierURL?.path().dropFirst() ?? "") : nil
        // All three at once, each shown the moment it answers.
        await withTaskGroup(of: Void.self) { group in
            for key in wanted {
                group.addTask { @MainActor in
                    switch key {
                    case ContextOnline.conceptKey:
                        let found = await ContextOnline.concept(for: words)
                        if !Task.isCancelled { concept = found }
                    case ContextOnline.worksKey:
                        let found = await ContextOnline.works(for: words, doi: doi)
                        if !Task.isCancelled { works = found }
                    default:
                        let answer = await ContextOnline.passages(for: words)
                        if !Task.isCancelled {
                            passages = answer ?? []
                            passagesBusy = answer == nil
                        }
                    }
                    asking.remove(key)
                }
            }
        }
    }
}

/// The online switches, for either platform's Settings.
struct ContextOnlineSettings: View {
    @AppStorage(ContextOnline.localOnlyKey) private var localOnly = false
    @AppStorage(ContextOnline.conceptKey) private var concept = true
    @AppStorage(ContextOnline.worksKey) private var works = true
    @AppStorage(ContextOnline.passagesKey) private var passages = true

    var body: some View {
        Toggle("Local only", isOn: $localOnly)
        Toggle("Wikipedia \u{2014} definitions of terms and names", isOn: $concept)
            .disabled(localOnly)
        Toggle("OpenAlex \u{2014} related works", isOn: $works)
            .disabled(localOnly)
        Toggle("Semantic Scholar \u{2014} who else says this", isOn: $passages)
            .disabled(localOnly)
    }
}

// MARK: - The dot

/// The chrome ball: a polished sphere, lit from the upper left. Drawn the
/// same on the Mac and Vision Pro.
struct SelectionDot: View {
    var size: CGFloat = 18
    var lifted = false

    var body: some View {
        ZStack {
            // Chrome reflects its room: bright sky above, the dark horizon
            // band just below the middle, the lit floor at the foot.
            Circle()
                .fill(LinearGradient(stops: [
                    .init(color: Color(white: 0.97), location: 0.0),
                    .init(color: Color(white: 0.86), location: 0.30),
                    .init(color: Color(white: 0.62), location: 0.50),
                    .init(color: Color(white: 0.30), location: 0.60),
                    .init(color: Color(white: 0.55), location: 0.75),
                    .init(color: Color(white: 0.88), location: 0.95),
                ], startPoint: .top, endPoint: .bottom))
            // Curvature: the edge falls away into shadow.
            Circle()
                .fill(RadialGradient(colors: [.clear, .clear, Color.black.opacity(0.35)],
                                     center: UnitPoint(x: 0.45, y: 0.40),
                                     startRadius: 0, endRadius: size * 0.58))
            // The window's highlight, upper left.
            Ellipse()
                .fill(Color.white)
                .frame(width: size * 0.42, height: size * 0.26)
                .blur(radius: size * 0.035)
                .offset(x: -size * 0.12, y: -size * 0.24)
            Circle()
                .strokeBorder(Color.black.opacity(0.22), lineWidth: 0.6)
        }
        .frame(width: size, height: size)
        .compositingGroup()
        .shadow(color: .black.opacity(lifted ? 0.35 : 0.25), radius: lifted ? 3 : 1.5,
                x: 0, y: lifted ? 2 : 1)
        .scaleEffect(lifted ? 1.15 : 1)
        .animation(.easeOut(duration: 0.12), value: lifted)
    }
}

// MARK: - Abstract links

/// Links from a paper's abstract into its body (16 Nov 2026, Frode — an
/// experiment): each sentence of the abstract, or of the first paragraph
/// when there is no abstract, gains a small "→ Section" link to the one or
/// two paragraphs that take up what it says, so a reader can go from the
/// abstract to the part of the paper they want — not only by the table of
/// contents. Worked out on the device, from the words alone: content words
/// reduced to their lemmas, weighed by how rare they are in the paper
/// (TF-IDF), each sentence matched to the paragraphs that share its rare
/// words most. Nothing is stored; nothing leaves the device.
nonisolated enum AbstractLinks {
    static let scheme = "origami-abstract"

    /// Whether the links are drawn: the readers' Linked Abstract word
    /// (16 Nov 2026, Frode), off until turned on.
    static let defaultsKey = "origamiAbstractLinks"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: defaultsKey) }

    /// The paragraph a link names, from the link.
    static func target(from url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        let raw = String(url.absoluteString.dropFirst(scheme.count + 1))
        return raw.removingPercentEncoding ?? raw
    }

    /// The abstract's paragraph in the body: the paragraph saying the
    /// document's own abstract, else the one after an "Abstract" heading,
    /// else the first paragraph of prose.
    static func source(in doc: LiquidDoc) -> LiquidDoc.Paragraph? {
        let body = doc.body ?? []
        if let abstract = doc.abstract?.trimmingCharacters(in: .whitespacesAndNewlines), abstract.count > 40 {
            let opening = String(abstract.prefix(60)).lowercased()
            if let match = body.first(where: { $0.heading == nil && $0.text.lowercased().contains(opening) }) {
                return match
            }
        }
        if let heading = body.firstIndex(where: {
            $0.heading != nil && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                .trimmingCharacters(in: .punctuationCharacters) == "abstract"
        }), let next = body[(heading + 1)...].first(where: { isProse($0) }) {
            return next
        }
        return body.first(where: { isProse($0) && words(in: $0.text) >= 25 })
    }

    /// The abstract paragraph's text with its links written in, as the
    /// readers' inline markdown — nil for any other paragraph, or when
    /// nothing in the paper takes up the abstract.
    static func linkedText(for paragraph: LiquidDoc.Paragraph, in doc: LiquidDoc) -> String? {
        guard isOn, paragraph.heading == nil else { return nil }
        let key = "\(doc.id)|\(doc.body?.count ?? 0)|\(paragraph.id)|\(paragraph.text.hashValue)"
        if let known = cache.value(key) { return known.isEmpty ? nil : known }
        guard let source = source(in: doc), source.id == paragraph.id else {
            cache.set(key, "")
            return nil
        }
        let text = link(source, in: doc)
        cache.set(key, text ?? "")
        return text
    }

    // MARK: The matching

    private static func link(_ source: LiquidDoc.Paragraph, in doc: LiquidDoc) -> String? {
        let body = doc.body ?? []
        // The paragraphs to point at: the paper's own prose, after the
        // abstract, and before its notes and references.
        var candidates: [(paragraph: LiquidDoc.Paragraph, section: String)] = []
        var section = ""
        var past = false
        for paragraph in body {
            if paragraph.id == source.id { past = true; continue }
            if paragraph.heading != nil {
                let title = paragraph.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let lowered = title.lowercased()
                if paragraph.id == "notes" || ["references", "bibliography", "works cited", "notes", "endnotes",
                                               "acknowledgements", "acknowledgments"].contains(lowered) { break }
                section = title
                continue
            }
            guard past, isProse(paragraph), words(in: paragraph.text) >= 12 else { continue }
            candidates.append((paragraph, section))
        }
        guard candidates.count >= 2 else { return nil }

        let bags = candidates.map { terms(in: $0.paragraph.text) }
        var documentFrequency: [String: Int] = [:]
        for bag in bags { for term in bag.keys { documentFrequency[term, default: 0] += 1 } }
        let count = Double(bags.count)
        func idf(_ term: String) -> Double {
            log((count + 1) / (Double(documentFrequency[term] ?? 0) + 1)) + 1
        }
        let vectors: [[String: Double]] = bags.map { bag in
            var vector: [String: Double] = [:]
            for (term, n) in bag { vector[term] = (1 + log(Double(n))) * idf(term) }
            return vector
        }
        let norms = vectors.map { sqrt($0.values.reduce(0) { $0 + $1 * $1 }) }

        // The abstract, sentence by sentence.
        let text = source.text
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var sentences: [Range<String.Index>] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            sentences.append(range)
            return true
        }
        var insertions: [(at: String.Index, links: String)] = []
        for range in sentences {
            let bag = terms(in: String(text[range]))
            guard bag.count >= 3 else { continue }
            var query: [String: Double] = [:]
            for term in bag.keys where documentFrequency[term] != nil { query[term] = idf(term) }
            let queryNorm = sqrt(query.values.reduce(0) { $0 + $1 * $1 })
            guard queryNorm > 0 else { continue }
            var scored: [(index: Int, score: Double, shared: Int)] = []
            for (index, vector) in vectors.enumerated() where norms[index] > 0 {
                var dot = 0.0, shared = 0
                for (term, weight) in query {
                    if let other = vector[term] { dot += weight * other; shared += 1 }
                }
                guard shared >= 2 else { continue }
                scored.append((index, dot / (queryNorm * norms[index]), shared))
            }
            scored.sort { $0.score > $1.score }
            // The best, and a second only from another part of the paper
            // and nearly as good.
            guard let best = scored.first, best.score >= threshold else { continue }
            var chosen = [best.index]
            if let second = scored.dropFirst().first(where: {
                candidates[$0.index].section != candidates[best.index].section
            }), second.score >= max(threshold, best.score * 0.8) {
                chosen.append(second.index)
            }
            let links = chosen.map { index -> String in
                let candidate = candidates[index]
                let label = shortLabel(candidate.section, ordinal: index + 1)
                let id = candidate.paragraph.id.addingPercentEncoding(withAllowedCharacters: idAllowed)
                    ?? candidate.paragraph.id
                // Braced, arrow and all (16 Nov 2026, Frode): {→ Section}.
                return "[{\u{2192}\u{00A0}\(label)}](\(scheme):\(id))"
            }.joined(separator: " ")
            // After the sentence's own words, before the space that follows.
            var end = range.upperBound
            while end > range.lowerBound, text[text.index(before: end)].isWhitespace { end = text.index(before: end) }
            insertions.append((end, " " + links))
        }
        guard !insertions.isEmpty else { return nil }
        var out = text
        for insertion in insertions.reversed() { out.insert(contentsOf: insertion.links, at: insertion.at) }
        return out
    }

    /// How alike a sentence and a paragraph must be to be linked — set by
    /// eye on the Future of Text papers; the experiment's one knob.
    private static let threshold = 0.12

    /// A section's name, short: its first four words — or, under no
    /// heading, the paragraph's place.
    private static func shortLabel(_ section: String, ordinal: Int) -> String {
        let clean = section.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
            .replacingOccurrences(of: "*", with: "")
        let parts = clean.split(separator: " ")
        guard !parts.isEmpty else { return "\u{00B6}\(ordinal)" }
        let short = parts.prefix(4).joined(separator: "\u{00A0}")
        return parts.count > 4 ? short + "\u{2026}" : short
    }

    private static func isProse(_ paragraph: LiquidDoc.Paragraph) -> Bool {
        guard paragraph.heading == nil else { return false }
        let text = paragraph.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && !text.hasPrefix("![") && !text.hasPrefix("```") && !text.hasPrefix("|")
            && text != "---"
    }

    private static func words(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    /// Content words, as lemmas, counted — markup tokens and short or
    /// common words left out.
    private static func terms(in text: String) -> [String: Int] {
        let plain = text.replacingOccurrences(of: #"\[[a-z]+:[^\]]*\]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\]\([^)]*\)"#, with: "] ", options: .regularExpression)
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = plain
        var counts: [String: Int] = [:]
        tagger.enumerateTags(in: plain.startIndex..<plain.endIndex, unit: .word, scheme: .lemma,
                             options: [.omitWhitespace, .omitPunctuation, .omitOther]) { tag, range in
            let word = (tag?.rawValue ?? String(plain[range])).lowercased()
            guard word.count > 3, !stopwords.contains(word), word.contains(where: \.isLetter) else { return true }
            counts[word, default: 0] += 1
            return true
        }
        return counts
    }

    private static let stopwords: Set<String> = [
        "this", "that", "these", "those", "with", "from", "into", "onto", "upon", "about", "which", "what",
        "when", "where", "while", "there", "their", "they", "them", "then", "than", "have", "been", "were",
        "will", "would", "could", "should", "also", "such", "some", "more", "most", "many", "much", "very",
        "only", "other", "each", "both", "over", "under", "between", "through", "within", "without", "here",
        "being", "does", "doing", "make", "made", "just", "like", "even", "well", "however", "because",
        "paper", "article", "chapter", "section", "work", "present", "discuss", "describe", "show", "find",
        "use", "using", "used", "include", "including", "provide", "first", "second", "number", "different",
    ]

    private static let idAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))

    private final class Cache: @unchecked Sendable {
        private var values: [String: String] = [:]
        private let lock = NSLock()
        func value(_ key: String) -> String? { lock.withLock { values[key] } }
        func set(_ key: String, _ value: String) {
            lock.withLock {
                if values.count > 200 { values.removeAll() }
                values[key] = value
            }
        }
    }
    private static let cache = Cache()
}


// MARK: - A note's recording (26 Nov 2026, Frode)

/// A note spoken in Author carries its voice: the EPUB's note holds an
/// `<audio>` player, which the importer keeps as a link in the note's
/// words — `[▶ Recording](origami-media:<path in the book>)` — and the
/// note's views show as a Play button, here and on the headset.
extension OrigamiReading {
    private nonisolated static let recordingWord = "\u{25B6} Recording"

    nonisolated static func recordingLink(_ path: String) -> String {
        "[\(recordingWord)](origami-media:\(path))"
    }

    /// The book path of a note's recording, if it has one.
    nonisolated static func recordingPath(in text: String) -> String? {
        guard let start = text.range(of: "[\(recordingWord)](origami-media:") else { return nil }
        guard let end = text[start.upperBound...].firstIndex(of: ")") else { return nil }
        return String(text[start.upperBound..<end])
    }

    /// The note's words without the recording's link.
    nonisolated static func withoutRecording(_ text: String) -> String {
        guard let path = recordingPath(in: text) else { return text }
        return text.replacingOccurrences(of: recordingLink(path), with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// What the recordings in a book's notes say (10 Dec 2026, Frode: Author's
/// yellow notes, "which may have both audio and text", findable by search
/// on the Mac and the headset). A book exported by Author since then
/// carries each recording's words in the note itself; for one exported
/// before, the device reading it transcribes the recordings on the device
/// and keeps the words in the unpacked book, `origami-note-transcripts.json`
/// — the import then adds them to the note's words, so every Find and
/// search that reads notes reads them too.
nonisolated enum NoteTranscripts {
    static let fileName = "origami-note-transcripts.json"
    /// How a note shows what its recording says — as Author writes it.
    static let label = "Recording:"

    /// The words known for each recording, by its path in the book.
    static func load(in folder: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(fileName)),
              let map = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return map
    }

    private static func save(_ map: [String: String], in folder: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(map) else { return }
        try? data.write(to: folder.appendingPathComponent(fileName), options: .atomic)
    }

    /// Whether a note already says what its recording says — Author's
    /// own transcript travelling in it.
    private static func carriesTranscript(_ text: String) -> Bool {
        text.contains(label)
    }

    /// The notes with each transcribed recording's words before its Play
    /// link.
    static func applied(to body: [LiquidDoc.Paragraph], in folder: URL) -> [LiquidDoc.Paragraph] {
        let known = load(in: folder)
        guard !known.isEmpty else { return body }
        return body.map { paragraph in
            guard let path = OrigamiReading.recordingPath(in: paragraph.text),
                  !carriesTranscript(paragraph.text),
                  let words = known[path]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !words.isEmpty else { return paragraph }
            var changed = paragraph
            let written = OrigamiReading.withoutRecording(paragraph.text)
            changed.text = [written, "\(label) \(words)", OrigamiReading.recordingLink(path)]
                .filter { !$0.isEmpty }.joined(separator: " ")
            return changed
        }
    }

    /// The recordings in a built book's notes still waiting for their words.
    static func pending(in doc: LiquidDoc, folder: URL) -> [String] {
        let known = load(in: folder)
        return (doc.body ?? []).compactMap { paragraph in
            guard let path = OrigamiReading.recordingPath(in: paragraph.text),
                  known[path] == nil, !carriesTranscript(paragraph.text) else { return nil }
            return path
        }
    }

    /// Transcribes the waiting recordings, keeping the words beside the
    /// book; true when any were added, so the book is built again. A
    /// recording that could not be transcribed now is tried another time;
    /// one in which nothing could be heard is remembered as such.
    static func transcribe(_ paths: [String], in folder: URL) async -> Bool {
        var known = load(in: folder)
        var added = false
        for path in paths where known[path] == nil {
            let file = folder.appendingPathComponent(path.removingPercentEncoding ?? path)
            guard FileManager.default.fileExists(atPath: file.path),
                  let words = await words(inRecordingAt: file) else { continue }
            known[path] = words
            save(known, in: folder)
            added = true
        }
        return added
    }

    /// The words of one recording, on this device; nil when it cannot say
    /// now. Speech recognition the reader has turned off is respected.
    static func words(inRecordingAt url: URL) async -> String? {
        let status = SFSpeechRecognizer.authorizationStatus()
        guard status != .denied, status != .restricted, SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) else { return nil }
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        do {
            if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await install.downloadAndInstall()
            }
            let file = try AVAudioFile(forReading: url)
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let collecting = Task { () -> String in
                var words = ""
                for try await result in transcriber.results where result.isFinal {
                    let piece = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !piece.isEmpty { words += (words.isEmpty ? "" : " ") + piece }
                }
                return words
            }
            if let end = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            return try await collecting.value
        } catch {
            return nil
        }
    }
}

/// Play ↔ Stop for a note's recording.
struct NoteRecordingButton: View {
    let url: URL?
    @State private var player: AVAudioPlayer?
    @State private var playing = false

    var body: some View {
        Button {
            toggle()
        } label: {
            Label(playing ? "Stop" : "Play Recording", systemImage: playing ? "stop.fill" : "play.fill")
        }
        .disabled(url == nil)
        .help(url == nil ? "The recording isn't in this book" : "The note as it was spoken")
        .onDisappear { player?.stop() }
    }

    private func toggle() {
        if let player, player.isPlaying {
            player.stop()
            playing = false
            return
        }
        guard let url, let made = try? AVAudioPlayer(contentsOf: url) else { return }
        #if os(visionOS) || os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        player = made
        made.play()
        playing = true
        let duration = made.duration
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration + 0.1))
            if player === made, !made.isPlaying { playing = false }
        }
    }
}
