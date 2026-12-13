import CryptoKit
import Foundation

/// Export as an Origami Text EPUB, conforming to the Origami EPUB
/// Profile 1.0 (ORIGAMI-EPUB-PROFILE-1.0.md): a standard EPUB 3 with one
/// semantic content document, a navigation document, a stylesheet, and
/// three metadata records beside the package document —
/// `visual-meta.json` (the semantic record, §9), `origami.json` (the
/// interaction record: tables and Map layouts, §10) and `references.bib`
/// (the bibliography record, canonical for every cited work, §11). Each
/// is declared by `<link rel="record" properties="origami:…">` and is
/// never a manifest item (§4.4.1). The package declares the profile
/// (`dcterms:conformsTo`, §4.2) and the work (`dcterms:isVersionOf`).
///
/// The content document ends with the visible Visual-Meta colophon
/// (§8.4) — what the metadata is, the paper's own citation as BibTeX,
/// where the records are, and the rights — generated from the same
/// values as the package, so the prose cannot drift from it. An exact
/// copy of the semantic record also rides in the hidden `#visual-meta`
/// section between `@visual-meta-start` / `@visual-meta-end` (§12.2).
///
/// Two identity systems (§6.2): every element's `id` is its stable id
/// — the paragraph's own, or a heading's Map-node UUID — made a valid
/// XML name (`P-`, `H-`, `E-` before a bare UUID), which is how Map
/// views and annotations keep pointing at the right things across
/// re-exports; the human-speakable positional address (section 3's
/// heading is "3", the elements beneath it "3B", "3C", …) rides in
/// `data-origami-address`. Citations link to `#bib-<key>`, where the key
/// is the BibTeX key in `references.bib` and the citation's id in the
/// semantic record.
///
/// Pre-1.0 exports (the HT '26 proceedings) put the address in `id`,
/// the stable id in `data-id`, BibTeX in `data-bibtex`, and everything in
/// one manifest-listed `visual-meta.json`; the importer still reads them.
/// The link schemes a book's words carry as real anchors: the web, and
/// the network hypermedia protocols the reader opens itself rather than
/// handing to a browser — Seed's `hm://` and Gemini's `gemini://` (see
/// EPUBReaderView's navigation policy). The exporter writes them and the
/// importer reads them back from this one list, so a link that leaves as
/// an anchor returns as the same markdown it left as.
nonisolated enum OrigamiEPUBLinks {
    static let anchorSchemes = ["https", "http", "gemini", "hm"]

    /// The list as a regex alternation, for the inline markdown converter.
    static let schemePattern = "(?:" + anchorSchemes.joined(separator: "|") + ")"

    static func isAnchored(href: String) -> Bool {
        anchorSchemes.contains(href.prefix { $0 != ":" }.lowercased())
    }
}

nonisolated enum OrigamiEPUBExportError: LocalizedError {
    /// A generated XHTML document is not well-formed — export is refused so
    /// a broken EPUB (one that shows the reader an error page) never ships.
    case malformedContent(file: String, line: Int, column: Int, detail: String)
    /// An internal anchor points at an id no element carries — export is
    /// refused so a dead link (a footnote dagger that goes nowhere in a
    /// standard reader, the HT '26 lesson) never ships.
    case danglingAnchor(file: String, target: String)
    /// A referential-integrity failure Origami EPUB Profile 1.0 §18.1
    /// says a writer must refuse to export: a broken publication, not
    /// merely an inconsistent one.
    case profileViolation(String)

    var errorDescription: String? {
        switch self {
        case let .malformedContent(file, line, column, detail):
            "The exported \(file) was not valid XML (line \(line), column \(column): \(detail)). "
                + "This is a bug in Reader — please report it; the document was not exported."
        case let .danglingAnchor(file, target):
            "The exported \(file) links to #\(target), but no element carries that id. "
                + "This is a bug in Reader — please report it; the document was not exported."
        case let .profileViolation(detail):
            detail + " The document was not exported, because the EPUB would be broken."
        }
    }
}

nonisolated enum OrigamiEPUBExporter {

    // MARK: The records (Profile 1.0 §9–§11)

    /// Where the profile's identifiers live: the public repository, whose
    /// `profile/1.0` folder resolves to the specification (§4.2).
    static let profileBase = "https://github.com/frodehegland/OrigamiText/tree/main/profile/"

    /// The profile this writer conforms to (§4.2, §16.1).
    static let profileURI = profileBase + "1.0"

    /// The `origami:` prefix's vocabulary (§4.1).
    static let vocabularyURI = "https://github.com/frodehegland/OrigamiText/blob/main/profile/vocab.md#"

    /// The identifier exports declared before 8 October 2026, under a
    /// domain that was never registered. Those publications still name
    /// this profile, so a reader treats the two alike (§4.2).
    static let legacyProfileBase = "https://origamitext.org/profile/"

    /// Whether a `dcterms:conformsTo` value names this profile, at any
    /// version, under either identifier.
    static func namesProfile(_ value: String) -> Bool {
        value.hasPrefix(profileBase) || value.hasPrefix(legacyProfileBase)
    }

    /// The package-relative path of the one content document — the path
    /// half of every canonical address (§6.1).
    private static let contentPath = "content/paper.html"

    /// The semantic record, `visual-meta.json` (§9). Encoded with
    /// JSONEncoder rather than JSONSerialization: floats keep their
    /// shortest round-trip form (-570.28, never -570.27999999999997), and
    /// slashes are escaped so "</script>" can never appear in the
    /// embedded copy. It holds no tables, map or models (§10.0) — those
    /// are the interaction record's.
    private struct VisualMetaDocument: Encodable {
        enum CodingKeys: String, CodingKey {
            case info = "visual-meta"
            case document, structure, concepts, citations, equations, bibliography
        }

        /// How the bibliography record's BibTeX is written (§11.1), so a
        /// consumer parses it without guessing: name order, dates, page
        /// dashes, encoding, dialect, keys, non-standard fields.
        struct Bibliography: Encodable {
            struct Conventions: Encodable {
                var dialect, encoding, nameOrder, nameSeparator, dateFields, dateFormat,
                    monthFormat, pageRange, keys, titleCase: String?
                var nonStandardFields: [String]?
                var source: String?

                init(_ conventions: BibTeXConventions) {
                    dialect = conventions.dialect
                    encoding = conventions.encoding
                    nameOrder = conventions.nameOrder
                    nameSeparator = conventions.nameSeparator
                    dateFields = conventions.dateFields
                    dateFormat = conventions.dateFormat
                    monthFormat = conventions.monthFormat
                    pageRange = conventions.pageRange
                    keys = conventions.keys
                    titleCase = conventions.titleCase
                    nonStandardFields = conventions.nonStandardFields.isEmpty
                        ? nil : conventions.nonStandardFields
                    source = conventions.source
                }
            }
            /// The record described — `references.bib` — and, as the same
            /// conventions govern it, the colophon's self-citation.
            let href: String?
            let conventions: Conventions
        }

        /// Self-identification (§9.1): a record extracted from its
        /// publication still says what it is and what it describes.
        struct Info: Encodable {
            let format = "visual-meta"
            let version = "1.1"
            let profile = OrigamiEPUBExporter.profileURI
            /// The publication's `dc:identifier`.
            let describes: String
            let generator: String
            let introduction: String
        }

        struct DocumentInfo: Encodable {
            enum CodingKeys: String, CodingKey {
                case title, subtitle, authors, date, identifier, work, modified
                case origamiID = "origami-id"
                case abstract, keywords, ccsConcepts, isbn, doi, publication, journal
                case acmReference  // Profile 1.0 §5.4; exports before it wrote "acm-reference"
                case rights, license, defaultDocument
                case language
            }

            /// Another representation of a value, and why it exists
            /// (§5.5): a transliteration, a translation, a display form.
            struct Alternate: Encodable {
                let value: String
                var lang: String? = nil
                let relation: String
            }

            /// A human-language value as the record states it (§5.5): what
            /// the source says, the language and script it says it in, and
            /// each other form with why it exists. The shape is the same for
            /// every such value, so a parser always meets the same keys.
            struct Value: Encodable {
                let value: String
                let lang: String
                var alternate: [Alternate]? = nil

                /// `text` in `forms`' language, else the publication's.
                init(_ text: String, forms: LiquidDoc.LanguageForms?, publication: String) {
                    value = text
                    lang = forms?.lang.flatMap { $0.isEmpty ? nil : $0 } ?? publication
                    let alternates = (forms?.alternate ?? []).map {
                        Alternate(value: $0.value, lang: $0.lang, relation: $0.relation)
                    }
                    alternate = alternates.isEmpty ? nil : alternates
                }
            }

            /// A value's language and alternates without the value — what a
            /// citation entry carries for its work, whose title stays in
            /// the bibliography record (§9.5).
            struct Forms {
                var lang: String? = nil
                var alternate: [Alternate]? = nil

                init?(_ forms: LiquidDoc.LanguageForms?) {
                    guard let forms, !forms.isEmpty else { return nil }
                    lang = forms.lang.flatMap { $0.isEmpty ? nil : $0 }
                    let alternates = forms.alternate.map {
                        Alternate(value: $0.value, lang: $0.lang, relation: $0.relation)
                    }
                    alternate = alternates.isEmpty ? nil : alternates
                }
            }

            /// One person, as Profile 1.0 §5.2 has it. Keys without a
            /// value are omitted rather than written empty.
            struct Author: Encodable {
                /// The name as printed, in its language and script, with its
                /// other forms — "王小明" with "Wang Xiaoming" as its
                /// transliteration.
                let name: Value
                var affiliation: String? = nil
                var email: String? = nil
                var orcid: String? = nil
            }

            let title: Value
            /// The paper's subtitle, apart from the title.
            var subtitle: Value? = nil
            /// One entry per person, in printed order (§5.2) — never
            /// several names joined into one, and never the pre-1.0
            /// name-keyed dictionaries.
            let authors: [Author]
            let date: String
            /// The edition (`dc:identifier`), the work
            /// (`dcterms:isVersionOf`) and the release
            /// (`dcterms:modified`) — derived from the package, which
            /// governs (§12.4).
            let identifier: String
            let work: String
            let modified: String
            /// The paper's ACM Reference Format, verbatim.
            var acmReference: String? = nil
            /// The rights as a person reads them (§4.7.2)…
            var rights: String? = nil
            /// …and the licence as a URI.
            var license: String? = nil
            /// The journal or proceedings the document is part of, when
            /// it declares one — the reader's Journals view groups by it.
            var publication: Value? = nil
            /// The journal the paper is published in, apart from any
            /// proceedings — what makes its self-citation an article.
            var journal: Value? = nil
            /// The document's library address, carried openly so a
            /// receiving Origami Text can keep the book's identity —
            /// citations to it then resolve wherever it arrives.
            let origamiID: String
            var abstract: Value? = nil
            var keywords: [String]? = nil
            var ccsConcepts: [String]? = nil
            var isbn: String? = nil
            var doi: String? = nil
            /// What the record's bare fragments resolve against (§9.2).
            let defaultDocument = OrigamiEPUBExporter.contentPath
            /// The BCP 47 tag of the document's own values (§5.5) —
            /// the same tag as `dc:language`.
            var language: String? = nil
        }

        struct Structure: Encodable {
            struct Heading: Encodable {
                let address: String
                /// The heading's published `id`…
                let id: String
                /// …and its canonical address (§6.1).
                let href: String
                /// The heading's rank — h1 is 1 (profile §9.3).
                let level: Int
                let text: String
                /// "part" or "chapter" in a text with Parts (11 Dec 2026, as
                /// Author's AuthorKit writes them); absent otherwise.
                var kind: String? = nil
                /// The Part a heading stands in: that Part's `id`.
                var part: String? = nil
            }
            let headings: [Heading]
        }

        struct ConceptNode: Encodable {
            let id: String
            let name: String
            let description: String
            let tag: String
            let urls: [String]
            let citationIdentifiers: [String]
            let address: String?
        }

        /// Where a citation sits and what it points at (§9.5). The work
        /// itself — authors, title, abstract, DOI — is the bibliography
        /// record's, under the same key, and is never copied here.
        struct CitationNode: Encodable {
            let id: String
            let number: Int
            let href: String
            /// The cited work's language, and its title's other forms —
            /// what BibTeX has no place for (§5.5, §9.5). The title itself
            /// stays in the bibliography record, in its own script.
            var lang: String? = nil
            var alternate: [DocumentInfo.Alternate]? = nil
        }

        /// The equation index (§7.7.1): the TeX each display equation was
        /// set from, for citing and copying. The MathML governs.
        struct EquationNode: Encodable {
            enum CodingKeys: String, CodingKey {
                case id, href, display, format, tex
                case texSHA256 = "tex-sha256"
            }
            let id: String
            let href: String
            let display = "block"
            let format = "mathml"
            let tex: String
            let texSHA256: String
        }

        let info: Info
        let document: DocumentInfo
        let structure: Structure
        let concepts: [ConceptNode]
        let citations: [CitationNode]
        let equations: [EquationNode]?
        var bibliography: Bibliography? = nil
    }

    /// The interaction record, `origami.json` (§10): what the writer
    /// authored beyond the text — live tables and Map layouts. Never a
    /// semantic member (§10.0), never reader state.
    private struct InteractionDocument: Encodable {
        enum CodingKeys: String, CodingKey {
            case info = "origami"
            case tables, map
        }

        /// Self-identification (§10.1).
        struct Info: Encodable {
            let format = "origami-text"
            let version = "1.0"
            let profile = OrigamiEPUBExporter.profileURI
            let describes: String
            let created: String
            let generator: String
        }

        struct Map: Encodable {
            struct Node: Encodable {
                let id: String
                let label: String
                let kind: String
            }
            struct Connection: Encodable {
                let from: String
                let to: String
            }
            struct View: Encodable {
                struct Space: Encodable {
                    let units: String
                    let convention = "right-handed-y-up"
                }
                struct Position: Encodable {
                    let ref: String
                    let x: Double
                    let y: Double
                    let z: Double
                }
                let id: String
                let name: String
                let space: Space
                let nodes: [Position]
            }
            let nodes: [Node]
            let connections: [Connection]
            let views: [View]
        }

        /// One live table: values and formulas both, so the reader's
        /// grid recomputes — the same shape the importer reads back —
        /// and `href`, the address of the element that places it (§10.2).
        struct TableNode: Encodable {
            struct Cell: Encodable {
                let value: String
                let formula: String?
                /// Columns the cell spans, when more than one.
                var columnSpan: Int? = nil
            }
            let identifier: String
            let href: String?
            let rowCount: Int
            let columnCount: Int
            let cells: [[Cell]]
            /// How it is to be shown (13 Dec 2026, §7.6).
            var display: String? = nil
            var view: JSONValue? = nil
        }

        let info: Info
        /// Omitted, not written empty, when the document has none.
        let tables: [TableNode]?
        let map: Map?
    }

    // MARK: The one citation model behind the visible line and the record

    private struct Citation {
        let number: Int          // [n] in body text
        let nodeID: String       // stable id in the Visual-Meta node pool
        /// The citation's key (§7.3, §11): the BibTeX key, the id in
        /// the semantic record, and — as `bib-<key>` — the reference
        /// line's `id`. The node id itself wherever that makes a valid
        /// XML name, which is almost always.
        var key = ""
        let address: String?     // origami address, for internal citations
        let title: String
        let authors: [String]    // "Family, Given"
        let year: String
        let publication: String
        let doi: String
        let url: String?
        let bibtex: String?      // verbatim, when the link carried one
        /// The work's language and its title's other forms (§5.5).
        var forms: LiquidDoc.LanguageForms? = nil

        var formatted: String {
            var parts: [String] = []
            if !authors.isEmpty { parts.append(authors.joined(separator: "; ")) }
            if !year.isEmpty { parts.append("(\(year)).") }
            if !title.isEmpty { parts.append("\(title).") }
            if !publication.isEmpty { parts.append("\(publication).") }
            if !doi.isEmpty { parts.append("https://doi.org/\(doi)") }
            else if let url { parts.append(url) }
            else if let address { parts.append("[\(address)]") }
            return parts.joined(separator: " ")
        }

        /// A BibTeX record even when the source link carried none, so
        /// the bibliography record is never missing an entry (§18.1).
        var bibtexRecord: String {
            if let bibtex { return bibtex }
            var fields = ["title = {\(title)}"]
            if !authors.isEmpty { fields.append("author = {\(authors.joined(separator: " and "))}") }
            if !year.isEmpty { fields.append("year = {\(year)}") }
            if !publication.isEmpty { fields.append("publisher = {\(publication)}") }
            if !doi.isEmpty { fields.append("doi = {\(doi)}") }
            if let url { fields.append("url = {\(url)}") }
            return "@misc{\(nodeID),\n\(fields.joined(separator: ",\n"))\n}"
        }

        /// The entry as `references.bib` carries it (§11): keyed by the
        /// citation's key, and — for a citation of another Origami
        /// document — naming that document's address in
        /// `origami-source-id`, which is how the importer turns it back
        /// into a live link. Otherwise verbatim.
        var bibliographyEntry: String {
            var record = OrigamiEPUBExporter.rekeyed(bibtexRecord, as: key)
            if let address, BibTeXParser.first(record)?.fields["origami-source-id"] == nil,
               let closing = record.lastIndex(of: "}") {
                var head = String(record[..<closing]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !head.hasSuffix(",") { head += "," }
                record = head + "\n  origami-source-id = {\(address)}\n}"
            }
            return record
        }

        /// The entry in the semantic record's citations (§9.5).
        var node: VisualMetaDocument.CitationNode {
            let forms = VisualMetaDocument.DocumentInfo.Forms(forms)
            return VisualMetaDocument.CitationNode(
                id: key, number: number,
                href: "\(OrigamiEPUBExporter.contentPath)#bib-\(key)",
                lang: forms?.lang, alternate: forms?.alternate)
        }
    }

    /// The record with its key — whatever stands between the entry's "{"
    /// and its first comma — replaced by `key`. A record without that
    /// shape is left as it is.
    fileprivate static func rekeyed(_ bibtex: String, as key: String) -> String {
        guard let open = bibtex.firstIndex(of: "{") else { return bibtex }
        let rest = bibtex[bibtex.index(after: open)...]
        guard let comma = rest.firstIndex(of: ","),
              !rest[..<comma].contains("=") else { return bibtex }
        return String(bibtex[...open]) + key + String(rest[comma...])
    }

    // MARK: The addressed body (spec §2, §3.1)

    /// One body element with its assigned address: headings carry the
    /// bare section number, the elements beneath them letters — "3",
    /// then "3B", "3C", … The heading itself is implicitly "A".
    private struct AddressedElement {
        let paragraph: LiquidDoc.Paragraph
        let address: String
        let headingLevel: Int?   // resolved level, when this is a heading
        let text: String         // text with any markdown heading stripped
        let opensSection: Bool
        /// The element's published `id` (§6.2), assigned once the whole
        /// body is known so that every one is unique.
        var htmlID = ""
    }

    // MARK: Published ids (§6.2)

    /// Whether `id` is a valid XML name without colons (an NCName, in
    /// the ASCII range this writer emits) — what every `id` must be; a
    /// bare UUID starting with a digit is not.
    private static func isNCName(_ id: String) -> Bool {
        id.range(of: "^[A-Za-z_][A-Za-z0-9._-]*$", options: .regularExpression) != nil
    }

    /// The id half of an address: an element read back from a 1.0
    /// publication carries `content/paper.html#P-…`, and its published
    /// id is what follows the `#`.
    private static func fragment(of id: String) -> String {
        guard let hash = id.lastIndex(of: "#") else { return id }
        let rest = String(id[id.index(after: hash)...])
        return rest.isEmpty ? id : rest
    }

    /// `id` with anything an NCName cannot hold replaced by "-" — for
    /// ids that follow a fixed prefix (`bib-`, `fnref-`).
    private static func nameSafe(_ id: String) -> String {
        String(id.map { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) ? $0 : "-" })
    }

    /// A stable id as an element's published `id`: kept exactly when it
    /// is already a valid name; a bare UUID takes the registered prefix
    /// (`P-`, `H-`, `E-`, `st-`), as the profile writes them; anything
    /// else is made name-safe behind the prefix. Deterministic, so a
    /// re-export publishes the same ids — and an id read back from a
    /// 1.0 publication (already prefixed) is published unchanged.
    private static func publishedID(for stableID: String, prefix: String) -> String {
        let id = fragment(of: stableID)
        let isUUID = id.range(of: "^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$",
                              options: .regularExpression) != nil
        if isNCName(id), !isUUID { return id }
        let safe = nameSafe(id)
        if isUUID || !isNCName(safe) { return "\(prefix)-\(safe)" }
        return safe
    }

    /// The ids one content document has already given out — XHTML
    /// allows each once (§6.3, §18.1). A second claim on the same id
    /// gets a numbered variant rather than a duplicate.
    private final class PublishedIDs {
        var taken: Set<String>
        init(reserved: Set<String>) { taken = reserved }
        func claim(_ id: String) -> String {
            var candidate = id
            var ordinal = 2
            while taken.contains(candidate) {
                candidate = "\(id)-\(ordinal)"
                ordinal += 1
            }
            taken.insert(candidate)
            return candidate
        }
    }

    private static func addressedBody(of doc: LiquidDoc) -> [AddressedElement] {
        var elements: [AddressedElement] = []
        var sectionNumber = 0
        var elementOrdinal = 1   // the heading is element "A"

        func letters(_ ordinal: Int) -> String {
            var n = ordinal
            var out = ""
            while n > 0 {
                out = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + out
                n = (n - 1) / 26
            }
            return out
        }

        for paragraph in doc.body ?? [] {
            var text = paragraph.text
            var level = paragraph.heading
            if let markdown = LiquidDoc.markdownHeading(in: text) {
                level = level ?? markdown.level
                text = markdown.text
            }
            // 0 is a Part (11 Dec 2026), above a chapter.
            if let level, (0...3).contains(level) {
                sectionNumber += 1
                elementOrdinal = 1
                elements.append(AddressedElement(
                    paragraph: paragraph, address: "\(sectionNumber)",
                    headingLevel: level, text: text, opensSection: true))
            } else {
                let opens = sectionNumber == 0
                if opens { sectionNumber = 1; elementOrdinal = 1 }
                elementOrdinal += 1
                elements.append(AddressedElement(
                    paragraph: paragraph,
                    address: "\(sectionNumber)\(letters(elementOrdinal))",
                    headingLevel: nil, text: text, opensSection: opens))
            }
        }
        return elements
    }

    // MARK: Entry point

    /// Writes `doc` as a `.epub` at `url`. `resolve` answers an origami
    /// address with the library's document, so internal citations gain
    /// their titles and authors.
    /// A publisher's house style for the EPUB itself: how the references
    /// read, and a stylesheet layer over the Origami one. The document,
    /// its addresses and its records are identical in every style — only
    /// what a person sees changes. ACM is the default, as before.
    enum HouseStyle: String, Sendable, CaseIterable {
        case acm, ieee, lncs, elsevier, preprint

        /// Read while writing; set by `write(doc:resolve:to:houseStyle:)`.
        @TaskLocal static var current: HouseStyle = .acm

        var css: String {
            switch self {
            case .acm: ""
            case .ieee: """

                /* IEEE house style */
                body { font-family: "Times New Roman", Times, "Nimbus Roman", serif; }
                header, header h1 { text-align: center; }
                h2 { font-variant: small-caps; font-size: 1.05em; letter-spacing: 0.02em; text-align: center; }
                h3 { font-style: italic; font-weight: normal; }
                #references ol { font-size: 0.9em; }
                """
            case .lncs: """

                /* Springer LNCS house style */
                body { font-family: "Latin Modern Roman", "Computer Modern", "CMU Serif", Georgia, serif; }
                header, header h1 { text-align: center; }
                h2, h3 { font-weight: bold; }
                #references ol { font-size: 0.9em; }
                """
            case .elsevier: """

                /* Elsevier house style */
                body { font-family: Charter, "Bitstream Charter", Georgia, serif; }
                header h1 { font-weight: normal; }
                h2, h3 { font-family: "Helvetica Neue", Helvetica, Arial, sans-serif; }
                #references ol { font-size: 0.9em; }
                """
            case .preprint: """

                /* Preprint house style */
                body { font-family: "Latin Modern Roman", "CMU Serif", Georgia, serif; }
                header, header h1 { text-align: center; }
                """
            }
        }
    }

    /// Whether the content document ends with the visible Visual-Meta
    /// colophon (§8.4). Every export does, except a publisher's edition
    /// written by Import to Format with "Keep the Visual-Meta colophon"
    /// left off. The records and the hidden Visual-Meta copy are written
    /// either way; only what a person reads is withheld.
    @TaskLocal static var writesColophon = true

    /// Whether the header is the title alone — no authors, affiliations
    /// or date — in the heading face at its usual size, mid-grey. For a
    /// document with no house title of its own (the introduction); every
    /// paper keeps its full front matter.
    @TaskLocal static var writesTitleOnly = false

    /// How much of the front matter the header carries, by Author's
    /// three names (`ExportSettings.FrontMatter`, as a string so this
    /// shared file needs nothing of the Mac's): "plain" is the title
    /// alone, "basic" the title and the authors' names, anything else
    /// the paper's full front matter. The record states everything
    /// whichever is chosen; this is what a person sees on the page.
    @TaskLocal static var frontMatterStyle = "full"

    /// Writes the EPUB in a publisher's house style.
    static func write(doc: LiquidDoc, resolve: (String) -> LiquidDoc?, to url: URL,
                      houseStyle: HouseStyle, colophon: Bool = true) throws {
        try HouseStyle.$current.withValue(houseStyle) {
            try $writesColophon.withValue(colophon) {
                try write(doc: doc, resolve: resolve, to: url)
            }
        }
    }

    /// The publication's language while it is being written — the tag in
    /// `dc:language`, on the root elements, and the language the writer's
    /// own headings are set in.
    @TaskLocal static var writingLanguage = "und"

    static func write(doc source: LiquidDoc, resolve: (String) -> LiquidDoc?, to url: URL) throws {
        var resolved = source
        resolved.language = publicationLanguage(of: source)
        try $writingLanguage.withValue(resolved.language ?? "und") {
            try writePackage(doc: resolved, resolve: resolve, to: url)
        }
    }

    /// The language the document's own values are written in (§5.5): as
    /// it states, else as its text reads — never assumed to be English.
    /// "und" (undetermined) when there is no text to tell from.
    static func publicationLanguage(of doc: LiquidDoc) -> String {
        if let stated = doc.language.flatMap(LanguageTag.normalized) { return stated }
        var sample = [doc.title, doc.abstract ?? ""]
        for paragraph in (doc.body ?? []).prefix(40) where paragraph.heading == nil {
            sample.append(paragraph.text)
        }
        return LanguageTag.detect(sample.joined(separator: "\n")) ?? "und"
    }

    private static func writePackage(doc source: LiquidDoc, resolve: (String) -> LiquidDoc?,
                                     to url: URL) throws {
        // A colophon read back from an earlier export belongs to that
        // publication: this one writes its own (§8.4), so the old copy
        // leaves the body rather than printing twice.
        let doc = withoutImportedColophon(source)
        var citations = gatherCitations(from: doc, resolve: resolve)
        var body = addressedBody(of: doc)

        // Headings resolve to their stable ids through the concept pool:
        // Author's heading-concepts reuse the headings' Map-node UUIDs.
        var headingID: [String: String] = [:]
        for concept in doc.concepts where concept.tag == "heading" {
            headingID[concept.name.trimmingCharacters(in: .whitespaces).lowercased()] = concept.id
        }
        func stableID(for element: AddressedElement) -> String {
            headingID[element.text.trimmingCharacters(in: .whitespaces).lowercased()]
                ?? element.paragraph.id
        }

        // Every citation's key (§7.3, §11): its node id wherever that
        // stands as a name behind `bib-` — an origami address or a BibTeX
        // key always does — made name-safe otherwise, and never two alike.
        var usedKeys: Set<String> = []
        var keyByNodeID: [String: String] = [:]
        for index in citations.indices {
            let base = nameSafe(citations[index].nodeID).isEmpty
                ? "ref\(citations[index].number)" : nameSafe(citations[index].nodeID)
            var key = base
            var ordinal = 2
            while usedKeys.contains(key) {
                key = "\(base)-\(ordinal)"
                ordinal += 1
            }
            usedKeys.insert(key)
            citations[index].key = key
            if keyByNodeID[citations[index].nodeID] == nil {
                keyByNodeID[citations[index].nodeID] = key
            }
        }

        // Every element's published id, unique across the document. The
        // exporter's own section ids and the reference lines are claimed
        // first, so no paragraph can take one.
        let ids = PublishedIDs(reserved: Set(
            ["references", "origami-publication-info", "visual-meta", "visual-meta-payload"]
                + citations.map { "bib-\($0.key)" }))
        for index in body.indices {
            let element = body[index]
            let prefix = element.headingLevel != nil ? "H"
                : OrigamiMath.displayTeX(in: element.paragraph.text) != nil ? "E" : "P"
            body[index].htmlID = ids.claim(publishedID(for: stableID(for: element), prefix: prefix))
        }

        // Levels are ranks (h1 = 1), as the page shows them; with Parts
        // (11 Dec 2026) each says what it is and which Part holds it.
        let hasParts = body.contains { $0.headingLevel == 0 }
        var currentPart: String?
        let headings = body.filter { $0.headingLevel != nil }.map { element -> VisualMetaDocument.Structure.Heading in
            let level = element.headingLevel ?? 1
            var heading = VisualMetaDocument.Structure.Heading(
                address: element.address, id: element.htmlID,
                href: "\(contentPath)#\(element.htmlID)",
                level: level + 1, text: element.text)
            if level == 0 {
                heading.kind = "part"
                currentPart = element.htmlID
            } else if hasParts {
                if level == 1 { heading.kind = "chapter" }
                heading.part = currentPart
            }
            return heading
        }
        // A heading-concept's positional address, by its stable id.
        var addressByStableID: [String: String] = [:]
        for element in body where element.headingLevel != nil {
            addressByStableID[stableID(for: element)] = element.address
        }

        // Identity (§4.3): the edition and the work, both derived from
        // the document's origami address so every export of it names the
        // same ones; the release is this moment.
        let edition = identifier(of: doc)
        let work = workIdentifier(of: doc)
        let timestamp = ISO8601DateFormatter()
        timestamp.formatOptions = [.withInternetDateTime]
        let modified = timestamp.string(from: Date())

        // The Map's node pool is the concepts and citations themselves —
        // same ids, so view positions resolve (spec J3–J4). A citation is
        // named by its key, as everywhere else.
        func mapRef(_ id: String) -> String { keyByNodeID[id] ?? id }
        var nodes: [InteractionDocument.Map.Node] = doc.concepts.map { concept in
            InteractionDocument.Map.Node(
                id: concept.id, label: concept.name,
                kind: concept.tag == "heading" ? "heading" : "concept")
        }
        nodes.append(contentsOf: citations.map {
            InteractionDocument.Map.Node(id: $0.key, label: $0.title, kind: "citation")
        })
        let map = InteractionDocument.Map(
            nodes: nodes,
            connections: doc.mapConnections.map {
                InteractionDocument.Map.Connection(from: mapRef($0.from), to: mapRef($0.to))
            },
            views: doc.layouts.map { layout in
                InteractionDocument.Map.View(
                    id: layout.sourceID ?? stableUUID(from: "\(doc.id):view:\(layout.index)"),
                    name: layout.name,
                    space: InteractionDocument.Map.View.Space(units: "points"),
                    nodes: layout.positions.map {
                        InteractionDocument.Map.View.Position(ref: mapRef($0.id), x: $0.x, y: $0.y, z: $0.z)
                    })
            })

        // Where each live table stands in the flow (§10.2's href).
        var tablePlacement: [String: String] = [:]
        for element in body {
            if let tableID = element.paragraph.tableID, tablePlacement[tableID] == nil {
                tablePlacement[tableID] = "\(contentPath)#\(element.htmlID)"
            }
        }

        // The equation index (§7.7.1): every display equation set as
        // MathML — the same test element(for:) applies — with the TeX it
        // was set from.
        let tablesByID = Set(doc.tables.map(\.identifier))
        let equations: [VisualMetaDocument.EquationNode] = body.compactMap { element in
            let paragraph = element.paragraph
            guard LiquidDoc.imageReference(in: paragraph.text) == nil,
                  !(paragraph.tableID.map(tablesByID.contains) ?? false),
                  let tex = OrigamiMath.displayTeX(in: paragraph.text),
                  TeXMathML.mathElement(for: tex, display: true, id: nil) != nil else { return nil }
            return VisualMetaDocument.EquationNode(
                id: element.htmlID, href: "\(contentPath)#\(element.htmlID)",
                tex: tex, texSHA256: OrigamiMath.sha256Hex(tex))
        }

        // The BibTeX, and how it is written (§11.1): the self-citation
        // follows the bibliography's name order, and the declaration is
        // read from both as written — what the incoming publication
        // declared is kept where the text cannot show it, and set right
        // where the text shows otherwise.
        let bibliography = citations.map(\.bibliographyEntry)
        let declared = bibliographyConventions(of: doc, entries: bibliography)
        let selfCitation = declared.selfCitation
        let visualMeta = VisualMetaDocument(
            info: VisualMetaDocument.Info(
                describes: edition,
                generator: "Reader for macOS",
                introduction: "This is Visual-Meta: the document's intellectual structure — its concepts, its citations, and any spatial layouts — carried with the document itself, readable by people and machines alike. See https://visual-meta.info."),
            document: VisualMetaDocument.DocumentInfo(
                title: value(doc.title, "title", of: doc),
                subtitle: doc.subtitle.flatMap { $0.isEmpty ? nil : value($0, "subtitle", of: doc) },
                authors: authorEntries(of: doc),
                date: documentDate(of: doc),
                identifier: edition,
                work: work,
                modified: modified,
                acmReference: doc.acmReference,
                rights: packageRights(of: doc),
                license: packageLicenseURI(of: doc),
                publication: doc.publication.flatMap { $0.isEmpty ? nil : value($0, "publication", of: doc) },
                journal: doc.journal.flatMap { $0.isEmpty ? nil : value($0, "journal", of: doc) },
                origamiID: doc.id,
                abstract: doc.abstract.flatMap { $0.isEmpty ? nil : value($0, "abstract", of: doc) },
                keywords: doc.keywords.isEmpty ? nil : doc.keywords,
                ccsConcepts: doc.ccsConcepts.isEmpty ? nil : doc.ccsConcepts,
                isbn: doc.isbn.flatMap { $0.isEmpty ? nil : $0 },
                doi: doc.doi.flatMap { $0.isEmpty ? nil : $0 },
                language: doc.language),
            structure: VisualMetaDocument.Structure(headings: headings),
            concepts: doc.concepts.map { concept in
                VisualMetaDocument.ConceptNode(
                    id: concept.id, name: concept.name,
                    description: concept.description,
                    tag: concept.tag ?? "concept",
                    urls: concept.urls,
                    citationIdentifiers: concept.citationIdentifiers.map(mapRef),
                    address: concept.tag == "heading" ? addressByStableID[concept.id] : nil)
            },
            citations: citations.map(\.node),
            equations: equations.isEmpty ? nil : equations,
            bibliography: declared.conventions.isEmpty ? nil : VisualMetaDocument.Bibliography(
                href: citations.isEmpty ? nil : "references.bib",
                conventions: .init(declared.conventions)))

        let interaction = InteractionDocument(
            info: InteractionDocument.Info(
                describes: edition, created: modified, generator: "Reader for macOS"),
            tables: doc.tables.isEmpty ? nil : doc.tables.map { table in
                InteractionDocument.TableNode(
                    identifier: table.identifier,
                    href: tablePlacement[table.identifier],
                    rowCount: table.rowCount,
                    columnCount: table.columnCount,
                    cells: table.cells.map { row in
                        row.map { InteractionDocument.TableNode.Cell(value: $0.value,
                                                                     formula: $0.formula,
                                                                     columnSpan: $0.columnSpan) }
                    },
                    display: table.display,
                    view: table.view.flatMap { $0.data(using: .utf8) }
                        .flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
                        .flatMap { if case .object = $0 { return $0 } else { return nil } })
            },
            map: nodes.isEmpty && map.connections.isEmpty && map.views.isEmpty ? nil : map)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let visualMetaData = try encoder.encode(visualMeta)
        let visualMetaText = String(decoding: visualMetaData, as: UTF8.self)
        let interactionData = try encoder.encode(interaction)

        // §18.1: every citation's key must have its record, under that key.
        for (citation, entry) in zip(citations, bibliography)
        where BibTeXParser.first(entry)?.key != citation.key {
            throw OrigamiEPUBExportError.profileViolation(
                "The reference \"\(citation.title)\" has no BibTeX record under its key \(citation.key).")
        }

        // The records, in one list: the package's <link rel="record">
        // declarations, the colophon's access map and the archive's
        // entries are all generated from it, so none can drift from the
        // others (§8.4.3). Every record sits beside the package document,
        // never in META-INF (§4.4.2). A document citing nothing carries
        // no bibliography record rather than an empty one.
        var records = [
            MetadataRecord(href: "visual-meta.json", mediaType: "application/json",
                           properties: "origami:visual-meta",
                           label: "Bibliographic and structural identity", data: visualMetaData),
            MetadataRecord(href: "origami.json", mediaType: "application/json",
                           properties: "origami:interaction",
                           label: "Authored interaction and layout", data: interactionData),
        ]
        if !citations.isEmpty {
            records.append(MetadataRecord(
                href: "references.bib", mediaType: "application/x-bibtex",
                properties: "origami:bibliography", label: "Bibliography",
                data: Data((bibliography.joined(separator: "\n\n") + "\n").utf8)))
        }

        guard BibTeXParser.first(selfCitation) != nil else {
            throw OrigamiEPUBExportError.profileViolation(
                "The colophon's self-citation is not valid BibTeX.")
        }
        let colophon = writesColophon
            ? colophonHTML(doc: doc, edition: edition, records: records,
                           selfCitation: selfCitation)
            : ""

        // Images the body actually references become files in the package
        // and items in the manifest; the markers become <figure><img>.
        let assetsByID = Dictionary(doc.assets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var referencedAssets: [LiquidDoc.Asset] = []
        var seenAssetIDs: Set<String> = []
        // Drives the schema:alternativeText / accessModeSufficient=textual
        // claims: one rendered <img> without a non-empty alt withdraws both.
        var allImagesHaveAltText = true
        for element in body {
            guard let reference = LiquidDoc.imageReference(in: element.paragraph.text),
                  let asset = assetsByID[reference.id] else { continue }
            // The same alt the <figure><img> will carry — see element(for:).
            let alt = reference.alt.isEmpty ? (asset.alt ?? "") : reference.alt
            if alt.trimmingCharacters(in: .whitespaces).isEmpty { allImagesHaveAltText = false }
            guard seenAssetIDs.insert(asset.id).inserted else { continue }
            referencedAssets.append(asset)
        }

        let html = paperHTML(doc: doc, body: body, citations: citations,
                             stableID: stableID, ids: ids, colophon: colophon,
                             visualMetaText: visualMetaText,
                             assetsByID: assetsByID)
        let nav = navHTML(doc: doc, headings: headings)

        // Self-check: the content documents are served as XHTML, so a stray
        // unescaped character would show the reader an error page. Refuse to
        // ship one — validate before writing anything. The same bar for
        // anchors: every internal href must land on a real id, in this
        // document and from the navigation document into it.
        try assertWellFormed(html, file: contentPath)
        try assertWellFormed(nav, file: "content/nav.html")
        try assertAnchorsResolve(in: html, file: contentPath)
        // Structure the profile promises, which valid XHTML can still break.
        for warning in profileWarnings(in: html) {
            NSLog("Origami EPUB export: %@", warning)
        }
        try assertAnchorsResolve(in: nav, file: "content/nav.html", targetsIn: html)

        // Derived from the actual output, never boilerplate: escaped text
        // renders "<math" as "&lt;math", so the substring only matches a
        // real MathML element.
        let accessibility = AccessibilityFacts(
            hasImages: !referencedAssets.isEmpty,
            allImagesHaveAltText: allImagesHaveAltText,
            contentHasMathML: html.contains("<math"),
            hasSectionHeadings: !headings.isEmpty)

        var zip = ZipWriter()
        // The mimetype must be the first entry, uncompressed — every
        // entry here is stored, which is legal EPUB and keeps the
        // writer honest and small.
        zip.add("mimetype", Data("application/epub+zip".utf8))
        zip.add("META-INF/container.xml", Data(containerXML.utf8))
        zip.add("package.opf", Data(packageOPF(doc: doc, images: referencedAssets,
                                               facts: accessibility, edition: edition,
                                               work: work, modified: modified,
                                               records: records).utf8))
        zip.add(contentPath, Data(html.utf8))
        zip.add("content/nav.html", Data(nav.utf8))
        var css = styleCSS
        let embedsFaces = HouseStyle.current == .acm
        if embedsFaces, !embeddedFonts.isEmpty {
            css += "\n"
            for font in embeddedFonts {
                zip.add("content/fonts/\(font.file)", font.data)
                css += "@font-face { font-family: \"\(font.family)\"; "
                    + "src: url(\"fonts/\(font.file)\") format(\"woff2\"); "
                    + "font-weight: \(font.weight); font-style: \(font.style); }\n"
            }
            css += fontFamilyCSS
        }
        // The house layer last, so its faces and headings win.
        css += HouseStyle.current.css
        zip.add("content/style.css", Data(css.utf8))
        for asset in referencedAssets {
            if let data = asset.data { zip.add("content/images/\(asset.filename)", data) }
        }
        if doc.license?.contains("Creative Commons") == true,
           let badge = Data(base64Encoded: ccBadgePNGBase64) {
            zip.add("content/images/cc-by.png", badge)
        }
        for record in records {
            zip.add(record.href, record.data)
        }
        try zip.finished().write(to: url, options: .atomic)
    }

    /// The document's date as YYYY-MM-DD: the human-assigned date when
    /// there is one, the creation date otherwise.
    private static func documentDate(of doc: LiquidDoc) -> String {
        if let date = doc.date { return date.isoString }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return String(formatter.string(from: doc.created).prefix(10))
    }

    /// A stable urn:uuid identifier (spec P6), derived deterministically
    /// from the document's origami address so the same document exports
    /// to the same identifier every time.
    private static func identifier(of doc: LiquidDoc) -> String {
        "urn:uuid:\(stableUUID(from: doc.id))"
    }

    /// The work every edition of this document belongs to
    /// (`dcterms:isVersionOf`, §4.3): a urn:uuid fixed by the document's
    /// origami address, so it is generated once and never changes.
    private static func workIdentifier(of doc: LiquidDoc) -> String {
        "urn:uuid:\(stableUUID(from: "\(doc.id):work"))"
    }

    // MARK: The records and the colophon (§4.4, §8.4)

    /// One metadata record: where it sits beside the package document,
    /// what kind it is, and how the colophon names it to a person.
    private struct MetadataRecord {
        let href: String
        let mediaType: String
        let properties: String
        let label: String
        let data: Data
    }

    /// The colophon's heading — also how an earlier export's colophon is
    /// recognised when that export is read back and written again.
    static let colophonHeading = "Visual-Meta Colophon"

    /// The document without a colophon read back from an earlier export:
    /// the heading "Visual-Meta Colophon" and everything under it until a
    /// heading of the same rank or higher. Only that exact heading — a
    /// paper's own section about Visual-Meta is its text, never removed.
    private static func withoutImportedColophon(_ source: LiquidDoc) -> LiquidDoc {
        guard var body = source.body else { return source }
        func level(_ paragraph: LiquidDoc.Paragraph) -> Int? {
            paragraph.heading ?? LiquidDoc.markdownHeading(in: paragraph.text)?.level
        }
        func title(_ paragraph: LiquidDoc.Paragraph) -> String {
            (LiquidDoc.markdownHeading(in: paragraph.text)?.text ?? paragraph.text)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let start = body.firstIndex(where: {
                  level($0) != nil
                      && title($0).caseInsensitiveCompare(colophonHeading) == .orderedSame
              }),
              let rank = level(body[start]) else { return source }
        let end = body[(start + 1)...].firstIndex { (level($0) ?? Int.max) <= rank } ?? body.count
        body.removeSubrange(start..<end)
        var doc = source
        doc.body = body
        return doc
    }

    /// The rights as a person reads them — `dc:rights`, the record's
    /// `document.rights`, and the colophon's Rights, all from this one
    /// value (§4.7, §8.4.4).
    private static func packageRights(of doc: LiquidDoc) -> String? {
        guard let rights = doc.license?
            .components(separatedBy: .newlines)
            .map({ $0.trimmingCharacters(in: .whitespaces) })
            .filter({ !$0.isEmpty })
            .joined(separator: " "), !rights.isEmpty else { return nil }
        return rights
    }

    /// The licence as a URI — `dcterms:license`, `document.license` and
    /// the colophon's link. A value that is not a URI is not a licence
    /// identifier (§4.7.1): it is left out, with a warning, rather than
    /// declared as one.
    private static func packageLicenseURI(of doc: LiquidDoc) -> String? {
        guard let uri = doc.licenseURI?.trimmingCharacters(in: .whitespacesAndNewlines),
              !uri.isEmpty else { return nil }
        guard uri.contains("://") || uri.hasPrefix("urn:") else {
            NSLog("Origami EPUB export: the licence \"%@\" is not a URI, so it is not declared as one.", uri)
            return nil
        }
        return uri
    }

    /// Whom reuse must credit, where a Creative Commons licence asks for
    /// attribution (`cc:attributionName`, §4.7.1) — the authors, named
    /// as the byline names them.
    private static func attributionName(of doc: LiquidDoc) -> String? {
        guard packageLicenseURI(of: doc)?.contains("creativecommons.org") == true else { return nil }
        let names = doc.authors.isEmpty ? [doc.displayAuthor] : doc.authors
        let credit = acmNameList(names.filter { !$0.isEmpty })
        return credit.isEmpty ? nil : credit
    }

    /// A licence URI as a person names it: "Creative Commons Attribution
    /// 4.0", "CC0 1.0 Universal" — else the URI itself.
    private static func licenceName(for uri: String) -> String {
        let parts = uri.lowercased().split(separator: "/").map(String.init)
        if let index = parts.firstIndex(of: "licenses"), index + 1 < parts.count {
            let words = ["by": "Attribution", "sa": "ShareAlike",
                         "nc": "NonCommercial", "nd": "NoDerivatives"]
            let terms = parts[index + 1].split(separator: "-").compactMap { words[String($0)] }
            if !terms.isEmpty {
                let version = index + 2 < parts.count ? " " + parts[index + 2] : ""
                return "Creative Commons " + terms.joined(separator: "-") + version
            }
        }
        if let index = parts.firstIndex(of: "zero") {
            let version = index + 1 < parts.count ? " " + parts[index + 1] : ""
            return "CC0" + version + " Universal"
        }
        return uri
    }

    /// The paper's own citation as the colophon prints it (§8.4.2):
    /// valid BibTeX agreeing with the package — the same title, the same
    /// creators, the same year — keyed by a slug a person can retype
    /// (surname, year, first word of the title), and carrying only the
    /// fields the document states.
    /// How the publication's BibTeX is written (§11.1), as this writer
    /// will write it: the bibliography's entries and the colophon's
    /// self-citation read together, reconciled with what the incoming
    /// publication declared. `notes` names each place the declaration and
    /// the text disagree — the text wins, since it is what will be parsed.
    static func bibliographyConventions(of doc: LiquidDoc, entries: [String])
        -> (conventions: BibTeXConventions, notes: [String], selfCitation: String) {
        let references = entries.joined(separator: "\n\n")
        // The self-citation follows the references' name order, and the
        // declared order when there are none; BibTeX's unambiguous
        // "Family, Given" otherwise.
        let order = BibTeXConventions.inspected(references).nameOrder
            ?? doc.bibliographyConventions?.nameOrder
        // The month likewise, so the colophon does not make the declared
        // conventions "mixed".
        let months = BibTeXConventions.inspected(references).monthFormat
            ?? doc.bibliographyConventions?.monthFormat
        let selfCitation = selfCitationBibTeX(for: doc, givenFirst: order == "given-family",
                                              monthFormat: months)
        // Everything but the key style is read from both; keys describe
        // references.bib alone — the self-citation's key is its own.
        var inspected = BibTeXConventions.inspected(references + "\n\n" + selfCitation)
        inspected.keys = BibTeXConventions.inspected(references).keys
        let (conventions, notes) = inspected.reconciled(withDeclared: doc.bibliographyConventions)
        return (conventions, notes, selfCitation)
    }

    /// The same, for a document about to be written — what the Format
    /// sheet shows before anything is rendered.
    static func bibliographyConventions(of doc: LiquidDoc)
        -> (conventions: BibTeXConventions, notes: [String]) {
        let entries = gatherCitations(from: doc, resolve: { _ in nil }).map(\.bibtexRecord)
        let result = bibliographyConventions(of: doc, entries: entries)
        return (result.conventions, result.notes)
    }

    private static func selfCitationBibTeX(for doc: LiquidDoc, givenFirst: Bool = false,
                                           monthFormat: String? = nil) -> String {
        func value(_ text: String) -> String {
            text.replacingOccurrences(of: "{", with: "(")
                .replacingOccurrences(of: "}", with: ")")
                .components(separatedBy: .newlines).joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
        }
        let names = (doc.authors.isEmpty ? [doc.displayAuthor] : doc.authors).filter { !$0.isEmpty }
        let date = documentDate(of: doc)
        let year = String(date.prefix(4))
        let venue = doc.publication.map(value) ?? ""
        // A journal makes it an @article, a proceedings an @inproceedings,
        // neither a @misc — BibTeX's @article requires a journal. When
        // both are stated the journal wins, since @article has no
        // booktitle.
        let journal = doc.journal.map(value) ?? ""
        var fields: [(String, String)] = []
        if !names.isEmpty {
            let ordered = names.map { givenFirst ? PersonName.givenFirst($0) : PersonName.familyFirst($0) }
            fields.append(("author", ordered.map(value).joined(separator: " and ")))
        }
        fields.append(("title", value(doc.title)))
        if !journal.isEmpty {
            fields.append(("journal", journal))
        } else if !venue.isEmpty {
            fields.append(("booktitle", venue))
        }
        fields.append(("year", year))
        // Macros are written bare (`month = sep`); numbers and names braced.
        var bareFields: Set<String> = []
        let monthDigits = date.dropFirst(5).prefix(2)
        if monthDigits.count == 2, let month = Int(monthDigits), (1...12).contains(month) {
            switch monthFormat {
            case "macro":
                fields.append(("month", ["jan", "feb", "mar", "apr", "may", "jun", "jul",
                                         "aug", "sep", "oct", "nov", "dec"][month - 1]))
                bareFields.insert("month")
            case "name":
                fields.append(("month", Calendar(identifier: .gregorian).monthSymbols[month - 1]))
            default:
                fields.append(("month", String(month)))
            }
        }
        if let doi = doc.doi.map(value), !doi.isEmpty {
            fields.append(("doi", doi))
            fields.append(("url", "https://doi.org/" + doi))
        }
        if let isbn = doc.isbn.map(value), !isbn.isEmpty { fields.append(("isbn", isbn)) }

        func letters(_ text: Substring) -> String {
            text.lowercased().filter { $0.isASCII && $0.isLetter }
        }
        let surname = names.first.map { name -> String in
            name.contains(",")
                ? letters(name.split(separator: ",").first ?? "")
                : letters(name.split(separator: " ").last ?? "")
        } ?? ""
        let minor: Set<String> = ["the", "and", "for", "with", "from", "into", "onto", "about",
                                  "towards", "toward", "what", "when", "this", "that", "their"]
        let word = doc.title.split(separator: " ").map(letters)
            .first { $0.count > 2 && !minor.contains($0) } ?? ""
        let key = (surname.isEmpty ? "paper" : surname) + year + word
        let width = fields.map(\.0.count).max() ?? 0
        let body = fields.map { name, text in
            "  " + name.padding(toLength: width, withPad: " ", startingAt: 0)
                + (bareFields.contains(name) ? " = \(text)" : " = {\(text)}")
        }
        let type = !journal.isEmpty ? "article" : venue.isEmpty ? "misc" : "inproceedings"
        return "@\(type){\(key),\n"
            + body.joined(separator: ",\n") + "\n}"
    }

    /// The rendered Visual-Meta colophon (§8.4), in the order the profile
    /// sets: what Visual-Meta is, the paper's own citation, where the
    /// machine-readable records are — listed from the very records the
    /// package declares — and the rights, from the values the package
    /// declares. Plain XHTML: it survives printing, pasting and any
    /// reader that has never heard of the profile.
    private static func colophonHTML(doc: LiquidDoc, edition: String,
                                     records: [MetadataRecord], selfCitation: String) -> String {
        var lines = [
            "<section epub:type=\"colophon\" id=\"origami-publication-info\">",
            "<h2>\(escaped(colophonHeading))</h2>",
            "<p>This document includes Visual-Meta to enable permanent self-citation, "
                + "metadata preservation, and seamless reference management across digital, "
                + "Web, and printed formats.</p>",
            "<h3>Self-citation record</h3>",
            "<pre>\(escaped(selfCitation))</pre>",
        ]
        // The publisher's own reference, verbatim, where there is one —
        // it is what the publisher asks the paper to be cited by.
        if let reference = doc.acmReference, !reference.isEmpty {
            lines.append("<p>The publisher asks that this work be cited as: \(escaped(reference))</p>")
        }
        lines.append("<h3>Embedded machine-readable metadata</h3>")
        lines.append("<p>Structured metadata records are declared in this publication's package "
            + "document and stored inside the EPUB container:</p>")
        lines.append("<ul>")
        for record in records {
            lines.append("<li>\(escaped(record.label)): <code>\(escaped(record.href))</code></li>")
        }
        lines.append("</ul>")
        lines.append("<p>To inspect the raw records, open this publication in a Visual-Meta-aware "
            + "reader, or change the <code>.epub</code> extension to <code>.zip</code> and "
            + "unpack the archive.</p>")
        let rights = packageRights(of: doc)
        let licence = packageLicenseURI(of: doc)
        if rights != nil || licence != nil {
            var sentences: [String] = []
            if let rights { sentences.append(escaped(rights)) }
            if let licence {
                sentences.append("Licensed under <a href=\"\(attributeEscaped(licence))\">"
                    + "\(escaped(licenceName(for: licence)))</a>.")
            }
            if let credit = attributionName(of: doc) {
                sentences.append("When reusing this work, credit \(escaped(credit)).")
            }
            lines.append("<h3>Rights</h3>")
            lines.append("<p>\(sentences.joined(separator: " "))</p>")
        }
        lines.append("<p>This publication is <code>\(escaped(edition))</code> and conforms to the "
            + "Origami Text 1.0 profile (\(profileURI)).</p>")
        lines.append("</section>")
        return lines.joined(separator: "\n")
    }

    private static func stableUUID(from seed: String) -> String {
        var bytes = Array(SHA256.hash(data: Data("origami-text:\(seed)".utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50   // version 5-style
        bytes[8] = (bytes[8] & 0x3F) | 0x80   // RFC 4122 variant
        let hex = bytes.map { String(format: "%02X", $0) }.joined()
        func slice(_ from: Int, _ to: Int) -> Substring {
            hex[hex.index(hex.startIndex, offsetBy: from)..<hex.index(hex.startIndex, offsetBy: to)]
        }
        return "\(slice(0, 8))-\(slice(8, 12))-\(slice(12, 16))-\(slice(16, 20))-\(slice(20, 32))"
    }

    // MARK: Citations

    /// One citation per cited document, numbered by first appearance in
    /// the body; links the body never mentions follow after.
    private static func gatherCitations(from doc: LiquidDoc,
                                        resolve: (String) -> LiquidDoc?) -> [Citation] {
        var appearance: [String] = []
        for paragraph in doc.body ?? [] {
            for match in LiquidAddress.matches(in: paragraph.text)
            where !appearance.contains(match.id) {
                appearance.append(match.id)
            }
        }
        // A linked work that already stands in the reference list is one
        // work — the reference keeps its printed number. Minting a second
        // citation for the link doubled a round-tripped reference list
        // (32 entries came back as 63): the import rebuilds links from
        // resolvable citation anchors, and each carried the same BibTeX
        // its reference already holds.
        let referenceBibs = Set(doc.references.map { normalizedBibTeX($0.bibtex) })
        var targets: [String] = []
        for link in doc.links where !targets.contains(link.to) {
            if let bibtex = link.bibtex,
               referenceBibs.contains(normalizedBibTeX(bibtex)) { continue }
            targets.append(link.to)
        }
        targets.sort { lhs, rhs in
            let left = appearance.firstIndex(of: lhs) ?? .max
            let right = appearance.firstIndex(of: rhs) ?? .max
            return left == right ? lhs < rhs : left < right
        }

        var citations: [Citation] = targets.enumerated().map { position, target in
            let bibtex = doc.links.first { $0.to == target && $0.bibtex != nil }?.bibtex
            if let bibtex, let entry = BibTeXParser.parse(bibtex).first {
                // The address is the stable id — never a fresh UUID, so
                // re-exports keep their identities (spec §2).
                return citation(number: position + 1, nodeID: target,
                                address: target, entry: entry, bibtex: bibtex)
            }
            let resolved = resolve(target)
            return Citation(
                number: position + 1,
                nodeID: target,
                address: target,
                title: resolved?.title ?? target,
                authors: resolved.map { [PersonName.familyFirst($0.author)] } ?? [],
                year: resolved.map { String(Calendar.current.component(.year, from: $0.created)) } ?? "",
                publication: "",
                doi: "",
                url: nil,
                bibtex: nil)
        }

        // The document's own citation records join the pool after the
        // linked ones, keeping their stable ids — concepts'
        // citationIdentifiers and Map view positions point at these.
        for reference in doc.references {
            guard let entry = BibTeXParser.parse(reference.bibtex).first else { continue }
            var cited = citation(number: citations.count + 1,
                                 nodeID: reference.id,
                                 address: nil,
                                 entry: entry,
                                 bibtex: reference.bibtex)
            // The work's language: what the reference says, else what its
            // BibTeX says (`language`, biblatex's `langid`).
            var forms = reference.forms ?? LiquidDoc.LanguageForms()
            if (forms.lang ?? "").isEmpty {
                forms.lang = (entry.fields["langid"] ?? entry.fields["language"])
                    .flatMap(LanguageTag.normalized)
            }
            cited.forms = forms.isEmpty ? nil : forms
            citations.append(cited)
        }
        return citations
    }

    private static func citation(number: Int, nodeID: String, address: String?,
                                 entry: BibTeXEntry, bibtex: String) -> Citation {
        // Display fields are TeX-cleaned here, at the source: the visible
        // reference line, the Visual-Meta pool, and the CSL-JSON all read
        // "Luís Borges" while data-bibtex keeps the raw record verbatim.
        // A braced literal name ({Resemble AI}) prints whole, as the
        // paper does — inverting it misnames the organisation.
        func displayNames(field: String) -> [String] {
            let literalAware = BibTeXParser.authorNames(inRaw: bibtex, field: field)
            let names = literalAware.isEmpty
                ? (entry.fields[field] ?? "")
                    .components(separatedBy: " and ")
                    .map { PersonName.familyFirst(BibTeXParser.displayText($0)) }
                    .filter { !$0.isEmpty }
                : literalAware
                    .map { name in
                        let display = BibTeXParser.displayText(name.name)
                        return name.isLiteral ? display : PersonName.familyFirst(display)
                    }
                    .filter { !$0.isEmpty }
            return names
        }
        var authors = displayNames(field: "author")
        // An edited volume has no authors — the editors stand in, marked
        // as print marks them ("Jessica Rubart and Claus Atzenbeck
        // (Eds.)"); without this the line opened bare at the year.
        if authors.isEmpty {
            authors = displayNames(field: "editor")
            if !authors.isEmpty {
                authors[authors.count - 1] += " (Eds.)"
            }
        }
        return Citation(
            number: number,
            nodeID: nodeID,
            address: address,
            title: BibTeXParser.displayText(entry.title ?? nodeID),
            authors: authors,
            year: BibTeXParser.displayText(entry.year ?? ""),
            publication: BibTeXParser.displayText(
                entry.fields["journal"] ?? entry.fields["booktitle"]
                    ?? entry.fields["publisher"] ?? ""),
            doi: entry.fields["doi"]?.trimmingCharacters(in: .whitespaces) ?? "",
            url: entry.fields["url"]?.trimmingCharacters(in: .whitespaces),
            bibtex: bibtex)
    }

    /// One work, one identity: BibTeX compared with its whitespace
    /// flowed, so a re-wrapped copy of the same record still matches.
    private static func normalizedBibTeX(_ bibtex: String) -> String {
        bibtex.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// "Frode Hegland" → "Hegland, Frode"; "Hegland, Frode" stays.
    /// "Deutsche Forschungsgemeinschaft (DFG)" stays too — a
    /// parenthesized last word is an acronym, not a family name, and
    /// inverting once printed "(DFG), Deutsche Forschungsgemeinschaft".

    // MARK: The content document (spec §3)

    private static func paperHTML(doc: LiquidDoc, body: [AddressedElement],
                                  citations: [Citation],
                                  stableID: (AddressedElement) -> String,
                                  ids: PublishedIDs,
                                  colophon: String,
                                  visualMetaText: String,
                                  assetsByID: [String: LiquidDoc.Asset]) -> String {
        var lines: [String] = []
        lines.append("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="\(attributeEscaped(writingLanguage))" lang="\(attributeEscaped(writingLanguage))">
        <head>
          <meta charset="utf-8" />
          <title>\(escaped(doc.title))</title>
          <link rel="stylesheet" type="text/css" href="style.css" />
        </head>
        <body>
        \(headerHTML(for: doc))
        <main>
        """)

        // Every element's published id, by its stable id: a note dagger
        // or a jump must point at the id a standard reader resolves. A
        // stable id read back from a 1.0 publication is an address
        // (`content/paper.html#fn1`) while the tokens citing it carry the
        // bare id, so each is filed under its fragment as well.
        var publishedIDs: [String: String] = [:]
        for element in body {
            let stable = stableID(element)
            if publishedIDs[stable] == nil { publishedIDs[stable] = element.htmlID }
            let bare = fragment(of: stable)
            if publishedIDs[bare] == nil { publishedIDs[bare] = element.htmlID }
        }

        // Every endnote's printed number, in the order the body first
        // cites it: the trailing digits of its stable id (fn24 → 24,
        // en-3 → 3) — the number the PDF printed — else its position
        // in citation order. The mark shows this number, never a
        // generic ‡; the note paragraph opens with it as a back link
        // to the first citing mark (a note can be cited many times;
        // the first instance is the one that carries the fnref id).
        var noteNumbers: [String: String] = [:]
        for element in body {
            var rest = element.text[...]
            while let range = rest.range(of: #"\[note:([A-Za-z0-9._:-]+)\]"#,
                                         options: .regularExpression) {
                let id = String(rest[range].dropFirst("[note:".count).dropLast())
                if noteNumbers[id] == nil {
                    let digits = id.reversed().prefix { $0.isNumber }.reversed()
                    noteNumbers[id] = digits.isEmpty
                        ? String(noteNumbers.count + 1) : String(digits)
                }
                rest = rest[range.upperBound...]
            }
        }
        let anchoredNoteRefs = NoteRefAnchors()

        // Concepts are not marked in the text: the reader maps their terms
        // live from the record and the glossary (profile §7.4).
        let tablesByID = Dictionary(doc.tables.map { ($0.identifier, $0) },
                                    uniquingKeysWith: { first, _ in first })
        var sectionOpen = false
        // The ACM Reference Format block and the copyright box ride the
        // front matter's tail: right after the Keywords paragraph, as the
        // printed column reads — or, keywordless, at the first section's
        // end before the body.
        let frontMatterTail = [acmReferenceHTML(for: doc), licenseHTML(for: doc)]
            .compactMap { $0 }.joined(separator: "\n")
        var pendingACMReference: String? = frontMatterTail.isEmpty || headerCarriesFrontMatter(doc)
            ? nil : frontMatterTail
        // Stretchtext ships as Author writes it: the contracted detail —
        // consecutive paragraphs sharing a stretchID — wrapped in a
        // hidden <aside class="ot-stretchtext-content">, with the »»
        // marker anchor riding at the end of the host paragraph before
        // it. Plain readers show just the marker; Origami readers (and
        // this app's own WebView script) make it a live fold.
        var openStretchID: String?
        func closeStretch() {
            if openStretchID != nil {
                lines.append("</aside>")
                openStretchID = nil
            }
        }
        var openBoxID: String?
        func closeBox() {
            if openBoxID != nil {
                lines.append("</aside>")
                openBoxID = nil
            }
        }
        // A bulleted or numbered run becomes one real list, so a reading
        // system — and a screen reader — knows it is a list, and each item
        // keeps its own address.
        var openListTag: String?
        func closeList() {
            if let tag = openListTag {
                lines.append("</\(tag)>")
                openListTag = nil
            }
        }
        for element in body {
            let stretchID = element.paragraph.stretchID
            if stretchID != openStretchID { closeStretch() }
            if element.paragraph.boxID != openBoxID { closeBox() }
            if element.opensSection {
                closeList()
                closeBox()
                closeStretch()
                if sectionOpen {
                    if let pending = pendingACMReference {
                        lines.append(pending)
                        pendingACMReference = nil
                    }
                    lines.append("</section>")
                }
                // A Part (11 Dec 2026): EPUB's part, its title the h1.
                lines.append(element.headingLevel == 0 ? "<section epub:type=\"part\" role=\"doc-part\">" : "<section>")
                sectionOpen = true
            }
            let html = self.element(for: element, citations: citations,
                                    stableID: stableID, assetsByID: assetsByID,
                                    tablesByID: tablesByID,
                                    publishedIDs: publishedIDs,
                                    noteNumbers: noteNumbers,
                                    anchoredNoteRefs: anchoredNoteRefs)
            if let stretchID, stretchID != openStretchID {
                // The aside's id is published like any other (§6.2, §7.10).
                let escapedID = attributeEscaped(ids.claim(publishedID(for: stretchID, prefix: "st")))
                let marker = "<a class=\"ot-stretchtext\" href=\"#\(escapedID)\""
                    + " role=\"button\" aria-controls=\"\(escapedID)\""
                    + " aria-expanded=\"false\">\u{00BB}\u{00BB}</a>"
                // The toggle rides inline at the end of the paragraph the
                // stretch follows — where Author writes it. A stretch with
                // no host paragraph carries the marker on a line of its own.
                if let lastIndex = lines.indices.last, lines[lastIndex].hasSuffix("</p>") {
                    lines[lastIndex] = String(lines[lastIndex].dropLast("</p>".count))
                        + " " + marker + "</p>"
                } else {
                    lines.append("<p>\(marker)</p>")
                }
                lines.append("<aside class=\"ot-stretchtext-content\" id=\"\(escapedID)\" hidden=\"hidden\">")
                openStretchID = stretchID
            }
            if let boxID = element.paragraph.boxID, boxID != openBoxID {
                lines.append("<aside class=\"ot-box\" data-box-id=\"\(attributeEscaped(boxID))\">")
                openBoxID = boxID
            }
            // A table's caption — the "Table N:" paragraph standing
            // directly over it — prints bold, as the paper prints it.
            // A run of items is one list. Opened when the first item
            // arrives, closed by anything that is not an item — including
            // a new section, a box, or the end of the body.
            if html.hasPrefix("<li ") {
                let ordered = Self.listItem(of: element.text)?.ordered ?? false
                if openListTag == nil {
                    openListTag = ordered ? "ol" : "ul"
                    lines.append("<\(openListTag!)>")
                } else if openListTag != (ordered ? "ol" : "ul") {
                    closeList()
                    openListTag = ordered ? "ol" : "ul"
                    lines.append("<\(openListTag!)>")
                }
            } else {
                closeList()
            }
            if html.hasPrefix("<table"), let lastIndex = lines.indices.last {
                let previous = lines[lastIndex]
                if previous.range(of: "^<p [^>]*>Table \\d",
                                  options: .regularExpression) != nil {
                    lines[lastIndex] = previous.replacingOccurrences(
                        of: "<p ", with: "<p class=\"table-caption\" ")
                }
            }
            lines.append(html)
            if let pending = pendingACMReference,
               element.text.drop(while: { !$0.isLetter })
                   .lowercased().hasPrefix("keywords") {
                lines.append(pending)
                pendingACMReference = nil
            }
        }
        closeList()
        closeBox()
        closeStretch()
        if let pending = pendingACMReference { lines.append(pending) }
        if sectionOpen { lines.append("</section>") }
        lines.append("</main>")

        // The reference list (§8.2): each line addressed as `bib-<key>`,
        // the key its BibTeX record carries in references.bib — the one
        // canonical copy, never repeated in attributes here (§11).
        if !citations.isEmpty {
            lines.append("<section id=\"references\" epub:type=\"bibliography\" role=\"doc-bibliography\">")
            lines.append("<h2>\(escaped(LanguageTag.heading("references", in: writingLanguage)))</h2>")
            lines.append("<ol>")
            for citation in citations {
                lines.append("<li id=\"bib-\(attributeEscaped(citation.key))\">\(referenceHTML(for: citation))</li>")
            }
            lines.append("</ol>")
            lines.append("</section>")
        }

        // The rendered Visual-Meta colophon (§8.4) — end matter, visible,
        // and never withheld by a reader.
        lines.append(colophon)

        // An exact copy of the semantic record (§12.2), for a reader that
        // has only this document: the same bytes as visual-meta.json, and
        // saying so in data-origami-derived-from. It is wrapped in CDATA:
        // paper.html is served as XHTML, where <script> content is parsed,
        // so a bare & or < in the Visual-Meta (e.g. a heading "Further
        // reading & resources") would otherwise break well-formedness. Any
        // literal "]]>" in the JSON is split so it cannot close the section
        // early. The id stays last in the tag: readers find the copy by
        // `id="visual-meta-payload">`.
        let safePayload = visualMetaText.replacingOccurrences(of: "]]>", with: "]]]]><![CDATA[>")
        lines.append("""
        <section id="visual-meta" hidden="hidden">
        <h2>Visual-Meta</h2>
        <p>The following is the metadata for this document, presented here for robust, long term preservation.</p>
        <p>@visual-meta-start</p>
        <script type="application/json" data-origami-derived-from="visual-meta.json" id="visual-meta-payload">
        <![CDATA[
        \(safePayload)
        ]]>
        </script>
        <p>@visual-meta-end</p>
        </section>
        </body>
        </html>
        """)
        return lines.joined(separator: "\n")
    }

    private static func byline(for doc: LiquidDoc) -> String {
        var parts = [doc.displayAuthor]
        parts.append(doc.date?.displayText
            ?? doc.created.formatted(date: .long, time: .omitted))
        if let location = doc.location { parts.append(location) }
        return parts.joined(separator: " · ")
    }

    /// The front matter as the paper prints it: the title, each author
    /// on a line, the affiliations, then venue and date — centered by
    /// the stylesheet, as LaTeX centers the title block. The names
    /// split from the joined author string only when every chunk reads
    /// as a full name — "Doe, John" stays one line.
    private static func headerHTML(for doc: LiquidDoc) -> String {
        if writesTitleOnly || frontMatterStyle == "plain" {
            return """
            <header class="title-only">
            <h1\(languageAttributes(doc.forms["title"]?.lang))>\(escaped(doc.title))</h1>
            </header>
            """
        }
        var lines = ["<header>",
                     "<h1\(languageAttributes(doc.forms["title"]?.lang))>\(escaped(doc.title))</h1>"]
        // The title's other forms stand under it, each in its own
        // language (§5.5) — the original stays the heading.
        lines.append(contentsOf: alternateLines(doc.forms["title"], className: "title-alternate"))
        // The subtitle stands under the title, as the paper prints it —
        // never in the body's flow.
        if let subtitle = doc.subtitle, !subtitle.isEmpty {
            lines.append("<p class=\"subtitle\"\(languageAttributes(doc.forms["subtitle"]?.lang))>\(escaped(subtitle))</p>")
            lines.append(contentsOf: alternateLines(doc.forms["subtitle"], className: "subtitle-alternate"))
        }
        let display = doc.displayAuthor
        var authors = doc.authors.isEmpty ? [display] : doc.authors
        if doc.authors.isEmpty, !display.contains(" on behalf of ") {
            let chunks = display.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if chunks.count > 1, chunks.allSatisfy({ $0.contains(" ") }) {
                authors = chunks
            }
        }
        // The affiliations the per-author lines place; whatever no
        // author claims still prints in the shared block below.
        var unplaced = doc.affiliations
        // The byline columns as the paper prints them: one author full
        // width, two side by side, four in a two-by-two, three or five
        // and more across three columns that wrap. A reader without
        // flex stacks the blocks — the plain look.
        let columns = authors.count == 4 ? 2 : min(max(authors.count, 1), 3)
        lines.append("<div class=\"authors authors-\(columns)\">")
        for author in authors {
            lines.append("<div class=\"author-block\">")
            // A name's other forms follow it, quieter — "王小明 Wang
            // Xiaoming" — each marked with its language.
            let nameForms = doc.authorForms[author]
            let alternates = (nameForms?.alternate ?? []).map {
                "<span class=\"name-alternate\"\(languageAttributes($0.lang, always: true))"
                    + " data-origami-relation=\"\(attributeEscaped($0.relation))\">\(escaped($0.value))</span>"
            }
            lines.append("<p class=\"author\"\(languageAttributes(nameForms?.lang))>\(escaped(author))"
                + (alternates.isEmpty ? "" : " " + alternates.joined(separator: " "))
                + "</p>")
            // The affiliation directly under the name, as the paper
            // groups its byline columns — then the contact line.
            if let affiliation = doc.authorAffiliations[author], !affiliation.isEmpty {
                lines.append("<p class=\"affiliation\">\(escaped(affiliation))</p>")
                unplaced.removeAll { $0 == affiliation }
            }
            // The email and the ORCID, written out and live, on a quiet
            // line under the name — as the page prints them.
            var details: [String] = []
            if let email = doc.authorEmails[author], !email.isEmpty {
                details.append("<a href=\"mailto:\(attributeEscaped(email))\">\(escaped(email))</a>")
            }
            if let orcid = doc.authorORCIDs[author], !orcid.isEmpty {
                // ORCID's display guidelines: the full https URL, shown
                // and linked — the record keeps the bare id.
                let link = "https://orcid.org/" + orcid
                details.append("<a class=\"orcid\" href=\"\(attributeEscaped(link))\">\(escaped(link))</a>")
            }
            if !details.isEmpty {
                lines.append("<p class=\"author-detail\">\(details.joined(separator: " \u{00B7} "))</p>")
            }
            lines.append("</div>")
        }
        lines.append("</div>")
        for affiliation in unplaced {
            lines.append("<p class=\"affiliation\">\(escaped(affiliation))</p>")
        }
        // A paper with an ACM Reference Format block states its venue,
        // dates, and location there — the print has no byline under the
        // authors, and neither does the page. Everything else keeps its
        // venue-and-date line.
        if doc.acmReference == nil {
            var parts: [String] = []
            if let publication = doc.publication, !publication.isEmpty {
                parts.append(publication)
            }
            parts.append(doc.date?.displayText
                ?? doc.created.formatted(date: .long, time: .omitted))
            if let location = doc.location { parts.append(location) }
            if !parts.isEmpty {
                lines.append("<p class=\"byline\">\(escaped(parts.joined(separator: " · ")))</p>")
            }
        }
        // The abstract and keywords, generated from their fields, for a
        // paper that carries them as metadata (§5). A paper converted
        // from print that still holds them as body text shows them there
        // instead, so this only appears when the body has no Abstract.
        if headerCarriesFrontMatter(doc), let abstract = doc.abstract {
            lines.append("<section class=\"abstract\" epub:type=\"abstract\" role=\"doc-abstract\">")
            lines.append("<h2>\(escaped(LanguageTag.heading("abstract", in: writingLanguage)))</h2>")
            for paragraph in abstract.components(separatedBy: "\n\n") where !paragraph.isEmpty {
                lines.append("<p>\(escaped(paragraph))</p>")
            }
            lines.append("</section>")
            if !doc.ccsConcepts.isEmpty {
                lines.append("<p class=\"ccs\"><strong>CCS Concepts:</strong> "
                    + escaped(doc.ccsConcepts.map { "\u{2022} " + $0 }.joined(separator: "; ")) + ".</p>")
            }
            if !doc.keywords.isEmpty {
                lines.append("<p class=\"keywords\"><strong>\(escaped(LanguageTag.heading("keywords", in: writingLanguage)))\(["zh", "ja"].contains(LanguageTag.base(writingLanguage)) ? "\u{FF1A}" : ":")</strong> "
                    + escaped(doc.keywords.joined(separator: ", ")) + "</p>")
            }
            // The ACM Reference Format and the rights box follow the
            // keywords here, as they would in the body's front matter.
            lines.append(contentsOf: [acmReferenceHTML(for: doc), licenseHTML(for: doc)]
                .compactMap { $0 })
        }
        // A translated abstract is its own block, headed in its own
        // language, after the original (§5.5).
        for alternate in doc.forms["abstract"]?.alternate ?? [] {
            lines.append("<section class=\"abstract abstract-alternate\"\(languageAttributes(alternate.lang, always: true))"
                + " data-origami-relation=\"\(attributeEscaped(alternate.relation))\">")
            lines.append("<h2>\(escaped(LanguageTag.heading("abstract", in: alternate.lang)))</h2>")
            for paragraph in alternate.value.components(separatedBy: "\n\n") where !paragraph.isEmpty {
                lines.append("<p>\(escaped(paragraph))</p>")
            }
            lines.append("</section>")
        }
        lines.append("</header>")
        return lines.joined(separator: "\n")
    }

    /// ` lang="…" xml:lang="…"` for a value in another language than the
    /// publication's — nothing when it is the same, or unknown, unless
    /// `always`.
    private static func languageAttributes(_ tag: String?, always: Bool = false) -> String {
        guard let tag, !tag.isEmpty, always || tag != writingLanguage else { return "" }
        let value = attributeEscaped(tag)
        return " lang=\"\(value)\" xml:lang=\"\(value)\""
    }

    /// A header line for each alternate form of a value, in its language
    /// and saying why it exists.
    private static func alternateLines(_ forms: LiquidDoc.LanguageForms?,
                                       className: String) -> [String] {
        (forms?.alternate ?? []).map {
            "<p class=\"\(className)\"\(languageAttributes($0.lang, always: true))"
                + " data-origami-relation=\"\(attributeEscaped($0.relation))\">\(escaped($0.value))</p>"
        }
    }

    /// The cited work's title as a reference line shows it: in its own
    /// language, marked as such, with a translation after it in brackets
    /// — "数字文本与知识组织 [Digital Text and Knowledge Organization]" —
    /// as the citation styles set a work in another language.
    private static func titleMarkup(_ citation: Citation) -> String {
        guard !citation.title.isEmpty else { return "" }
        let attributes = languageAttributes(citation.forms?.lang)
        var out = attributes.isEmpty ? escaped(citation.title)
            : "<span\(attributes)>\(escaped(citation.title))</span>"
        if let translation = citation.forms?.first("translation") {
            out += " [<span\(languageAttributes(translation.lang, always: true))>\(escaped(translation.value))</span>]"
        }
        return out
    }

    /// Whether the header sets the abstract (and keywords, and the
    /// front-matter tail) from their fields — true when the paper states
    /// an abstract and its body has no Abstract section of its own.
    private static func headerCarriesFrontMatter(_ doc: LiquidDoc) -> Bool {
        guard let abstract = doc.abstract, !abstract.isEmpty else { return false }
        return !(doc.body ?? []).contains {
            $0.heading != nil && $0.text.trimmingCharacters(in: .whitespaces)
                .caseInsensitiveCompare("Abstract") == .orderedSame
        }
    }

    /// The record's author entries: one per person, fields only where
    /// the document states them.
    private static func authorEntries(of doc: LiquidDoc) -> [VisualMetaDocument.DocumentInfo.Author] {
        let names = doc.authors.isEmpty ? [doc.displayAuthor] : doc.authors
        return names.map { name in
            func stated(_ value: String?) -> String? {
                guard let value, !value.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                return value
            }
            return .init(name: .init(name, forms: doc.authorForms[name],
                                     publication: writingLanguage),
                         affiliation: stated(doc.authorAffiliations[name]
                             ?? (names.count == 1 ? doc.affiliations.first : nil)),
                         email: stated(doc.authorEmails[name]),
                         orcid: stated(doc.authorORCIDs[name]))
        }
    }

    /// A front-matter value as the record states it (§5.5), with the
    /// language and alternate forms the document holds for `property`.
    private static func value(_ text: String, _ property: String,
                              of doc: LiquidDoc) -> VisualMetaDocument.DocumentInfo.Value {
        .init(text, forms: doc.forms[property], publication: writingLanguage)
    }

    /// The license and copyright box — the CC badge, the boilerplate
    /// lines, the paper's DOI live. It follows the ACM Reference Format
    /// at the front matter's tail.
    private static func licenseHTML(for doc: LiquidDoc) -> String? {
        guard let license = doc.license, !license.isEmpty else { return nil }
        var lines2: [String] = []
        if license.contains("Creative Commons") {
            lines2.append("<img class=\"cc-badge\" src=\"images/cc-by.png\" alt=\"Creative Commons Attribution 4.0\" />")
        }
        let body = license
            .components(separatedBy: "\n")
            .map { line -> String in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("https://doi.org/") {
                    return "<a href=\"\(attributeEscaped(trimmed))\">\(escaped(trimmed))</a>"
                }
                return escaped(trimmed)
            }
            .joined(separator: "<br/>")
        lines2.append(body)
        return "<p class=\"license\">\(lines2.joined(separator: "<br/>"))</p>"
    }

    /// The publisher's self-citation, exactly as page 1 prints it — the
    /// reference this paper asks to be cited by. It stands where the
    /// column reads it: after the Keywords, before the Introduction.
    private static func acmReferenceHTML(for doc: LiquidDoc) -> String? {
        guard let reference = doc.acmReference, !reference.isEmpty else { return nil }
        // The DOI at the block's end is a live link.
        var block = escaped(reference)
        if let range = reference.range(of: "https://doi.org/") {
            let url = String(reference[range.lowerBound...])
            block = escaped(String(reference[..<range.lowerBound]))
                + "<a href=\"\(attributeEscaped(url))\">\(escaped(url))</a>"
        }
        return "<p class=\"acm-reference\"><strong>ACM Reference Format:</strong><br/>\(block)</p>"
    }

    /// The note ids whose citing mark already carries the `fnref-` id —
    /// only the first mark does (ids are unique), and the note's back
    /// link points there.
    private final class NoteRefAnchors {
        var seen: Set<String> = []
    }

    /// The id of a note's first citing mark — where the note's back link
    /// returns — made a valid name however the note's id is spelled.
    private static func noteRefID(_ noteID: String) -> String {
        "fnref-" + nameSafe(fragment(of: noteID))
    }

    /// One element, carrying its published id — the stable id, the
    /// paragraph's own or the heading's Map-node UUID when the concept
    /// pool knows it, as a valid name (§6.2) — and its positional address
    /// in `data-origami-address`.
    private static func element(for element: AddressedElement,
                                citations: [Citation],
                                stableID: (AddressedElement) -> String,
                                assetsByID: [String: LiquidDoc.Asset],
                                tablesByID: [String: LiquidDoc.Table] = [:],
                                publishedIDs: [String: String] = [:],
                                noteNumbers: [String: String] = [:],
                                anchoredNoteRefs: NoteRefAnchors? = nil) -> String {
        let paragraph = element.paragraph
        let trimmed = paragraph.text.trimmingCharacters(in: .whitespaces)
        let anchors = "id=\"\(attributeEscaped(element.htmlID))\""
            + " data-origami-address=\"\(attributeEscaped(element.address))\""
        // An image marker `![alt](asset:id)` becomes a <figure><img>, its
        // bytes written alongside as content/images/<file>.
        if let reference = LiquidDoc.imageReference(in: paragraph.text),
           let asset = assetsByID[reference.id] {
            let alt = reference.alt.isEmpty ? (asset.alt ?? "") : reference.alt
            // The caption is visible words, not only an alt attribute —
            // a browser never shows alt; a <figcaption> every reader does.
            let caption = alt.isEmpty ? "" : "<figcaption>\(escaped(alt))</figcaption>"
            var img = "<img src=\"images/\(attributeEscaped(asset.filename))\" alt=\"\(attributeEscaped(alt))\" />"
            // A figure made from a view keeps its plain <a href> around
            // the <img>, so the published figure still opens the view
            // (ORIGAMI-FIGURE-LINKS-SPEC) — never a biblioref.
            if let link = asset.link, !link.isEmpty {
                let key = asset.citationKey.map {
                    " data-citation-key=\"\(attributeEscaped($0))\""
                } ?? ""
                img = "<a href=\"\(attributeEscaped(link))\"\(key)>\(img)</a>"
            }
            return "<figure \(anchors)>\(img)\(caption)</figure>"
        }
        // A live table renders as a real grid, its `data-table-id` tying
        // the placement to the Visual-Meta tables entry (values and
        // formulas) so the import recovers it whole; the paragraph's
        // pipe-text stays behind only for readers without table support.
        if let tableID = paragraph.tableID, let table = tablesByID[tableID] {
            let rows = table.cells.enumerated().map { rowIndex, row -> String in
                let tag = rowIndex == 0 && table.cells.count > 1 ? "th" : "td"
                // A spanning cell is one cell with colspan; the cells it
                // covers are not written.
                var cells = ""
                var covered = 0
                for cell in row {
                    if covered > 0 { covered -= 1; continue }
                    let span = max(cell.columnSpan ?? 1, 1)
                    covered = span - 1
                    let colspan = span > 1 ? " colspan=\"\(span)\"" : ""
                    cells += "<\(tag)\(colspan)>\(citedCellHTML(cell.value, citations: citations))</\(tag)>"
                }
                return "<tr>\(cells)</tr>"
            }
            // How it is to be shown (13 Dec 2026, §7.6): flat or a cube,
            // and the cube's settings when they are a JSON object.
            var facts = "data-table-id=\"\(attributeEscaped(table.identifier))\""
            if let display = table.display, display == "table" || display == "cube" {
                facts += " data-table-display=\"\(display)\""
            }
            if let view = table.view, let data = view.data(using: .utf8),
               (try? JSONSerialization.jsonObject(with: data)) is [String: Any] {
                facts += " data-table-view=\"\(attributeEscaped(view))\""
            }
            return "<table \(anchors) \(facts)>"
                + rows.joined() + "</table>"
        }
        if trimmed.count >= 3, trimmed.allSatisfy({ $0 == "-" }) {
            return "<hr \(anchors) />"
        }
        // A display equation (`$$⏎tex⏎$$`) is MathML, as the profile
        // makes it authoritative (§7.7): the element's id and address on
        // the <math> itself, the TeX as alttext and derived data-latex.
        // TeX the converter declines stays readable words, as before.
        if let tex = OrigamiMath.displayTeX(in: paragraph.text) {
            if let math = TeXMathML.mathElement(
                for: tex, display: true, id: element.htmlID,
                extraAttributes: " data-origami-address=\"\(attributeEscaped(element.address))\"") {
                return math
            }
            return "<p \(anchors) class=\"equation\">\(escaped(OrigamiMath.readableTeX(tex)))</p>"
        }
        // A fenced code block (```lang⏎…⏎```) is a real <pre> — words
        // exactly as written, monospace, never markdown-converted (code
        // is full of asterisks and brackets that mean nothing here).
        // The fence's language rides in data-language for the round trip.
        if trimmed.hasPrefix("```"), trimmed.hasSuffix("```"), trimmed.count > 6,
           let fenceEnd = trimmed.firstIndex(of: "\n") {
            let language = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 3)..<fenceEnd]
                .trimmingCharacters(in: .whitespaces)
            let code = trimmed[trimmed.index(after: fenceEnd)...].dropLast(3)
                .trimmingCharacters(in: .newlines)
            let languageAttribute = language.isEmpty
                ? "" : " data-language=\"\(attributeEscaped(language))\""
            // `class="language-…"` is the profile's convention (and what
            // every highlighter reads); `data-language` stays for the round
            // trip. The code itself is untouched — no styling spans, no
            // escaping beyond XML's own: the reader paints it.
            let codeClass = language.isEmpty
                ? "" : " class=\"language-\(attributeEscaped(language.lowercased()))\""
            return "<pre \(anchors)\(languageAttribute)><code\(codeClass)>\(escaped(code))</code></pre>"
        }
        let inline = inlineHTML(from: element.text, citations: citations,
                                publishedIDs: publishedIDs,
                                noteNumbers: noteNumbers,
                                anchoredNoteRefs: anchoredNoteRefs)
        if let level = element.headingLevel {
            return "<h\(level + 1) \(anchors)>\(inline)</h\(level + 1)>"
        }
        // A quotation, written "> …" as Markdown and gemtext write it,
        // is a real <blockquote>: the marker is the reader's to draw.
        if trimmed.hasPrefix("> "), trimmed.count > 2 {
            let quoted = inlineHTML(from: String(trimmed.dropFirst(2)), citations: citations,
                                    publishedIDs: publishedIDs,
                                    noteNumbers: noteNumbers,
                                    anchoredNoteRefs: anchoredNoteRefs)
            return "<blockquote \(anchors)>\(quoted)</blockquote>"
        }
        // A bulleted or numbered paragraph is an item of a list, not a
        // paragraph that happens to start with a dot. The marker is the
        // list's to draw, so it is dropped from the words; the item keeps
        // the paragraph's own id, so every item stays addressable.
        if element.headingLevel == nil, let item = listItem(of: element.text) {
            let marked = inlineHTML(from: item.text, citations: citations,
                                    publishedIDs: publishedIDs,
                                    noteNumbers: noteNumbers,
                                    anchoredNoteRefs: anchoredNoteRefs)
            return "<li \(anchors)>\(marked)</li>"
        }
        // An endnote opens with its printed number as a back link to
        // the first mark that cites it. The number may already lead the
        // text (a re-imported export keeps it as words) — then it is
        // wrapped, never doubled.
        // The note is found by its stable id, or by that id's fragment
        // when the paragraph was read back from a 1.0 publication — the
        // tokens citing it carry the bare id.
        let stable = stableID(element)
        let noteID = noteNumbers[stable] != nil ? stable : fragment(of: stable)
        if element.headingLevel == nil, let number = noteNumbers[noteID] {
            let back = "<a class=\"ot-note-back\" role=\"doc-backlink\""
                + " href=\"#\(attributeEscaped(noteRefID(noteID)))\">\(number).</a>"
            var words = inline
            if words.hasPrefix("\(number).") {
                words = String(words.dropFirst("\(number).".count))
                    .trimmingCharacters(in: .whitespaces)
            }
            return "<p \(anchors) epub:type=\"endnote\" role=\"note\">\(back) \(words)</p>"
        }
        if let speaker = paragraph.speaker, element.text.hasPrefix("\(speaker):") {
            let rest = inlineHTML(from: String(element.text.dropFirst(speaker.count + 1)),
                                  citations: citations, publishedIDs: publishedIDs,
                                  noteNumbers: noteNumbers,
                                  anchoredNoteRefs: anchoredNoteRefs)
            return "<p \(anchors)><strong class=\"speaker\">\(escaped(speaker)):</strong>\(rest)</p>"
        }
        return "<p \(anchors)>\(inline)</p>"
    }

    /// Whether a paragraph is written as a list item, and what it says
    /// without its marker. `•`, `-` and `*` make an unordered list; `1.`,
    /// `2)` and the like an ordered one.
    static func listItem(of text: String) -> (ordered: Bool, text: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > 2 else { return nil }
        for marker in ["• ", "· ", "– ", "— ", "- ", "* "] where trimmed.hasPrefix(marker) {
            let rest = String(trimmed.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : (false, rest)
        }
        // "1. ", "2) " — a number, a dot or bracket, a space.
        if let match = trimmed.range(of: "^\\d{1,3}[.)] ", options: .regularExpression) {
            let rest = String(trimmed[match.upperBound...]).trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : (true, rest)
        }
        return nil
    }

    /// Escapes the text, then layers the inline conventions: markdown
    /// code/bold/italic/links, and bracketed origami addresses as the
    /// profile's numbered citation markers, linked to References with
    /// their stable citation id (spec C6).
    private static func inlineHTML(from text: String, citations: [Citation],
                                   publishedIDs: [String: String] = [:],
                                   noteNumbers: [String: String] = [:],
                                   anchoredNoteRefs: NoteRefAnchors? = nil) -> String {
        let stash = stashingInlineMath(text)
        var html = escaped(stash.text)
        html = html.replacingOccurrences(of: "`([^`]+)`", with: "<code>$1</code>",
                                         options: .regularExpression)
        // A strong run may hold italic ones (***i1* Illegal Hate
        // Speech.**, **designing *experiences*** — ht26-34): the
        // content is plain words or COMPLETE *em* pairs, so the em
        // converted next always nests inside, never across. The atomic
        // group is load-bearing: without it, a paragraph full of stars
        // with no closing ** backtracks exponentially.
        html = html.replacingOccurrences(of: "\\*\\*((?>[^*]+|\\*[^*]+\\*)+)\\*\\*",
                                         with: "<strong>$1</strong>",
                                         options: .regularExpression)
        html = html.replacingOccurrences(of: "\\*([^*]+)\\*", with: "<em>$1</em>",
                                         options: .regularExpression)
        // ==Marked== text (Author's Mark, read back from <mark>) is a real
        // <mark> again, so a re-export keeps what the author marked.
        html = html.replacingOccurrences(of: "==(?=\\S)([^=\\n]+?)(?<=\\S)==", with: "<mark>$1</mark>",
                                         options: .regularExpression)
        html = html.replacingOccurrences(
            of: "\\[([^\\]]+)\\]\\((\(OrigamiEPUBLinks.schemePattern)://[^)\\s]+)\\)",
            with: "<a href=\"$2\">$1</a>", options: .regularExpression)
        html = linkifyingBareURLs(in: html)
        // In-document jumps — the import's resolved \\ref links: a real
        // anchor to the target's exported address (what any reader
        // follows), the stable id in data-target-id for the round trip
        // and the reading views' figure popover. A target the address
        // map does not know degrades to its words.
        while let range = html.range(of: #"\[([^\]\[]+)\]\(origami-jump:([A-Za-z0-9:._-]+)\)"#,
                                     options: .regularExpression) {
            let match = String(html[range])
            let words = String(match.dropFirst().prefix { $0 != "]" })
            let id = match.range(of: "origami-jump:").map {
                String(match[$0.upperBound...].dropLast())
            } ?? ""
            let replacement: String
            if let address = publishedIDs[id] {
                replacement = "<a class=\"ot-jump\" data-target-id=\"\(attributeEscaped(id))\""
                    + " href=\"#\(attributeEscaped(address))\">\(words)</a>"
            } else {
                replacement = words
            }
            html.replaceSubrange(range, with: replacement)
        }
        // Note tokens become dagger anchors, their href carrying the
        // note's stable id: [inote:] the in-place stretchtext kind
        // (class ot-inline-note), [note:] the plain endnote mark. Both
        // point at the Notes paragraphs the body closes with; the
        // importer reads the fragment back into the same token.
        // The href must carry the note element's EXPORTED id — its
        // purple number — because standard readers resolve ids, not
        // data-ids; the token's own id rides in data-note-id so a
        // re-import recovers the token exactly (fn1, never 60B).
        func resolveNoteTokens(_ token: String, extraClass: String) {
            let pattern = "\\[\(token):([A-Za-z0-9._:-]+)\\]"
            while let range = html.range(of: pattern, options: .regularExpression) {
                let id = String(html[range].dropFirst(token.count + 2).dropLast())
                let target = publishedIDs[id] ?? id
                // An endnote mark shows the note's printed number, as
                // the PDF did — ‡ only when no number is known (inline
                // stretchtext notes, which fold in place). The first
                // mark citing a note carries the fnref- id the note's
                // back link returns to.
                var mark = "\u{2021}"
                var anchorID = ""
                if token == "note", let number = noteNumbers[id] {
                    mark = "<sup>\(number)</sup>"
                    if let anchored = anchoredNoteRefs, !anchored.seen.contains(id) {
                        anchored.seen.insert(id)
                        anchorID = " id=\"\(attributeEscaped(noteRefID(id)))\""
                    }
                }
                html.replaceSubrange(range, with:
                    "<a\(extraClass)\(anchorID) role=\"doc-noteref\""
                    + " data-note-id=\"\(attributeEscaped(id))\""
                    + " href=\"#\(attributeEscaped(target))\">\(mark)</a>")
            }
        }
        resolveNoteTokens("inote", extraClass: " class=\"ot-inline-note\"")
        resolveNoteTokens("note", extraClass: "")
        for citation in citations {
            guard let address = citation.address else {
                // An external reference, cited by its BibTeX key — the
                // LaTeX import's `[cite:key]` tokens. The anchor is the
                // profile's numbered marker, linked to the References
                // entry, its key carried in data-citation-id so a
                // re-import recovers the token.
                let pattern = "\\[cite:\(NSRegularExpression.escapedPattern(for: citation.nodeID))\\]"
                html = html.replacingOccurrences(
                    of: pattern,
                    with: "<a class=\"citation\" epub:type=\"biblioref\" role=\"doc-biblioref\" href=\"#bib-\(attributeEscaped(citation.key))\" data-citation-id=\"\(attributeEscaped(citation.key))\">[\(citation.number)]</a>",
                    options: .regularExpression)
                continue
            }
            // The anchor keeps the reference exactly as written —
            // typed rel and #fragment included — in data-origami-ref,
            // so a reader restores the full-resolution address.
            let pattern = "\\[([a-z-]+:)?\(NSRegularExpression.escapedPattern(for: address))(#[A-Za-z0-9._-]+)?\\]"
            html = html.replacingOccurrences(
                of: pattern,
                with: "<a class=\"citation\" epub:type=\"biblioref\" role=\"doc-biblioref\" href=\"#bib-\(attributeEscaped(citation.key))\" data-citation-id=\"\(attributeEscaped(citation.key))\" data-origami-ref=\"$1\(address)$2\">[\(citation.number)]</a>",
                options: [.regularExpression, .caseInsensitive])
        }
        // A cite token whose key the pool does not know degrades to the
        // bracketed key — legible, and honest about the gap.
        html = html.replacingOccurrences(of: "\\[cite:([^\\]]+)\\]", with: "[$1]",
                                         options: .regularExpression)
        for (index, math) in stash.math.enumerated() {
            html = html.replacingOccurrences(of: mathPlaceholder(index), with: math)
        }
        return html
    }

    /// Inline TeX — `$…$` by Pandoc's rule: no space just inside either
    /// dollar, no digit straight after the closing one, never `\$` — as
    /// MathML, held out of the markdown passes behind placeholders so its
    /// `*` and `_` are never read as emphasis. TeX the converter declines
    /// stays as written, dollars and all; code spans keep theirs.
    private static func stashingInlineMath(_ text: String) -> (text: String, math: [String]) {
        var out = text
        var math: [String] = []
        // Back to front, so each replacement leaves the earlier ranges
        // valid; the placeholders count up in reading order all the same.
        let spans = OrigamiMath.inlineMath(in: text)
            .compactMap { span in
                TeXMathML.mathElement(for: span.tex, display: false, id: nil).map { (span.range, $0) }
            }
        for (offset, span) in spans.enumerated().reversed() {
            out.replaceSubrange(span.0, with: mathPlaceholder(offset))
        }
        math = spans.map(\.1)
        return (out, math)
    }

    /// Private-use characters no text carries, and no markdown pass reads.
    private static func mathPlaceholder(_ index: Int) -> String {
        "\u{E000}\(index)\u{E001}"
    }

    /// A table cell's text with its citation tokens resolved to the
    /// visible [n] links — the grid path never went through the
    /// paragraph's inline conversion, so "[cite:sora2024]" printed
    /// literally in six papers' tables where the PDF shows "[58]".
    /// The Visual-Meta tables entry keeps the raw value, so a round
    /// trip still recovers the token.
    private static func citedCellHTML(_ value: String, citations: [Citation]) -> String {
        // A cell's inline TeX is set as MathML, as a paragraph's is.
        let stash = stashingInlineMath(value)
        func restored(_ html: String) -> String {
            var out = html
            for (index, math) in stash.math.enumerated() {
                out = out.replacingOccurrences(of: mathPlaceholder(index), with: math)
            }
            return out
        }
        var html = escaped(stash.text)
        guard html.contains("[cite:") else { return restored(html) }
        for citation in citations where citation.address == nil {
            let pattern = "\\[cite:\(NSRegularExpression.escapedPattern(for: citation.nodeID))\\]"
            html = html.replacingOccurrences(
                of: pattern,
                with: "<a class=\"citation\" epub:type=\"biblioref\" role=\"doc-biblioref\" href=\"#bib-\(attributeEscaped(citation.key))\""
                    + " data-citation-id=\"\(attributeEscaped(citation.key))\">[\(citation.number)]</a>",
                options: .regularExpression)
        }
        // A key the pool does not know degrades to the bracketed key.
        return restored(html.replacingOccurrences(of: "\\[cite:([^\\]]+)\\]", with: "[$1]",
                                                  options: .regularExpression))
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// A bare address written into the words becomes a real anchor.
    ///
    /// A reader who pastes a link means a link: without this, a book's
    /// own URL — a `.epub` on a share service, a capsule page, a DOI —
    /// prints as dead characters no click can follow, and the whole point
    /// of an address in a reading system is that it is followable. The
    /// reader opens the ones it can itself (see `AppModel.claimLink`),
    /// which is why a linked book downloads and opens here rather than
    /// being handed to a browser.
    ///
    /// Only the schemes the app follows are touched, and only in the
    /// words: an address already inside an anchor — a markdown link's
    /// href, converted just above, or a citation's — is left exactly as
    /// it is, so no anchor ever nests inside another.
    private static func linkifyingBareURLs(in html: String) -> String {
        guard html.contains("://") else { return html }
        let text = html as NSString
        let whole = NSRange(location: 0, length: text.length)

        // Where anchors already stand, including their attributes and
        // their words.
        var taken: [NSRange] = []
        if let anchors = try? NSRegularExpression(pattern: "<a\\b[^>]*>.*?</a>",
                                                  options: [.dotMatchesLineSeparators,
                                                            .caseInsensitive]) {
            taken = anchors.matches(in: html, range: whole).map(\.range)
        }
        // And any remaining tag, so an address inside an attribute (an
        // image's src, a data- value) is never rewritten.
        if let tags = try? NSRegularExpression(pattern: "<[^>]+>") {
            taken += tags.matches(in: html, range: whole).map(\.range)
        }

        let pattern = "\(OrigamiEPUBLinks.schemePattern)://[^\\s<>\"']+"
        guard let urls = try? NSRegularExpression(pattern: pattern,
                                                  options: [.caseInsensitive]) else {
            return html
        }
        var out = html
        // Back to front, so earlier ranges stay valid as the string grows.
        for match in urls.matches(in: html, range: whole).reversed() {
            guard !taken.contains(where: { NSIntersectionRange($0, match.range).length > 0 })
            else { continue }
            var url = text.substring(with: match.range)
            // Sentence punctuation is the sentence's, not the address's:
            // "see https://example.org/book.epub." ends in a full stop,
            // and a closing bracket belongs to the prose unless the
            // address opened one itself.
            var trimmed = 0
            while let last = url.last {
                if ".,!?".contains(last)
                    || (last == ")" && !url.contains("(")) {
                    url.removeLast()
                    trimmed += 1
                } else {
                    break
                }
            }
            guard url.contains("://"), url.hasSuffix("/") || url.count > 10 else { continue }
            let range = NSRange(location: match.range.location,
                                length: match.range.length - trimmed)
            // The address is already XML-escaped (&amp; and friends),
            // which is exactly how an href carries it.
            out = (out as NSString).replacingCharacters(
                in: range, with: "<a href=\"\(url)\">\(url)</a>")
        }
        return out
    }

    /// Throws unless `xhtml` is well-formed XML — the guarantee that an
    /// exported content document never shows the reader an XML error page.
    /// Uses `XMLParser` (Foundation, every platform), which reports the
    /// offending line and column on failure.
    /// What in this export contradicts the Origami profile.
    ///
    /// Not well-formedness — that is `assertWellFormed`'s job and it
    /// refuses to ship. These are the claims the profile makes about a
    /// document's *structure*, which a file can break while remaining
    /// perfectly valid XHTML: a section-sized paragraph that no reader can
    /// address, a bullet list that is only bullet characters, a title that
    /// lives nowhere in the content document, code that never says what
    /// language it is. The September 2026 article shipped with the first
    /// three, which is why this exists.
    ///
    /// Returned rather than thrown: a warning belongs in front of the
    /// writer, not in the way of their export.
    static func profileWarnings(in xhtml: String) -> [String] {
        var warnings: [String] = []

        // A paragraph that carries several paragraphs' worth of words, with
        // the breaks written as whitespace HTML will collapse.
        let paragraphs = matches(of: "<p\\b[^>]*>(.*?)</p>", in: xhtml)
        var runOn = 0
        var unaddressed = 0
        for paragraph in paragraphs {
            let words = paragraph.replacingOccurrences(of: "<[^>]+>", with: " ",
                                                       options: .regularExpression)
                .split(whereSeparator: \.isWhitespace).count
            let breaks = paragraph.contains("\n") || paragraph.contains("\t")
            if words > 150, breaks { runOn += 1 }
        }
        for tag in matches(of: "<p\\b[^>]*>", in: xhtml) where !tag.contains(" id=") {
            unaddressed += 1
        }
        if runOn > 0 {
            warnings.append("\(runOn) paragraph\(runOn == 1 ? "" : "s") over 150 words "
                + "contain line breaks written as whitespace — HTML collapses those, so the "
                + "breaks will not show and the words are one addressable unit.")
        }
        if unaddressed > 0 {
            warnings.append("\(unaddressed) paragraph\(unaddressed == 1 ? "" : "s") carry no id, "
                + "so nothing can cite them.")
        }

        // Bullets that are characters rather than lists — whether the
        // paragraph opens with one, or carries them inside it (which is
        // what a run-on paragraph does with a list the writer typed).
        let opening = matches(of: "<p\\b[^>]*>\\s*[•·]\\s", in: xhtml).count
        let buried = paragraphs.reduce(0) { total, paragraph in
            total + matches(of: "[\\n\\r][ \\t]*[•·][ \\t]", in: paragraph).count
        }
        let bulleted = opening + buried
        if bulleted > 0 {
            warnings.append("\(bulleted) bullet\(bulleted == 1 ? "" : "s") "
                + "\(bulleted == 1 ? "is a character" : "are characters") rather than list "
                + "\(bulleted == 1 ? "item" : "items") — a screen reader will not announce a list.")
        }

        // The document's own name, in the document.
        if !xhtml.contains("<h1") {
            warnings.append("The content document has no <h1>: its title is declared only in the "
                + "package document, so the heading tree has no root.")
        }

        // Code that does not say what it is.
        for tag in matches(of: "<pre\\b[^>]*>(?:\\s*<code\\b[^>]*>)?", in: xhtml)
        where !tag.contains("language-") && !tag.contains("data-language") {
            warnings.append("A code block names no language, so no reader can colour it.")
            break
        }

        return warnings
    }

    /// Every match of a pattern, as written.
    private static func matches(of pattern: String, in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let range = NSRange(text.startIndex..., in: text)
        return expression.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }
    }

    private static func assertWellFormed(_ xhtml: String, file: String) throws {
        let parser = XMLParser(data: Data(xhtml.utf8))
        parser.shouldResolveExternalEntities = false
        if !parser.parse() {
            throw OrigamiEPUBExportError.malformedContent(
                file: file,
                line: parser.lineNumber,
                column: parser.columnNumber,
                detail: parser.parserError?.localizedDescription ?? "not well-formed")
        }
    }

    /// The visible reference line, ACM-shaped: authors, year, title
    /// roman, the venue in italic, and the way out — DOI, else URL —
    /// live as a link, never inert text.
    /// Names joined as ACM joins them: "A and B"; "A, B, and C".
    private static func acmNameList(_ names: [String]) -> String {
        let flipped = names.map(PersonName.givenFirst)
        switch flipped.count {
        case 0: return ""
        case 1: return flipped[0]
        case 2: return flipped[0] + " and " + flipped[1]
        default: return flipped.dropLast().joined(separator: ", ")
            + ", and " + flipped.last!
        }
    }

    /// "Family, Given Middle" → "G. M. Family" (spaced) or "G.M. Family".
    private static func initialed(_ name: String, spaced: Bool, familyFirst: Bool = false) -> String {
        let pieces = name.components(separatedBy: ",")
        guard pieces.count >= 2 else { return name.trimmingCharacters(in: .whitespaces) }
        let family = pieces[0].trimmingCharacters(in: .whitespaces)
        let given = pieces[1...].joined(separator: " ")
        let initials = given.split(separator: " ").map { word -> String in
            word.split(separator: "-").compactMap { part in
                part.first.map { String($0) + "." }
            }.joined(separator: "-")
        }.joined(separator: spaced ? " " : "")
        guard !initials.isEmpty else { return family }
        return familyFirst ? "\(family), \(initials)" : "\(initials) \(family)"
    }

    private static func doiLink(_ citation: Citation) -> String? {
        if !citation.doi.isEmpty {
            let link = citation.doi.hasPrefix("10.5555/")
                ? "https://dl.acm.org/doi/\(citation.doi)"
                : "https://doi.org/\(citation.doi)"
            return "<a href=\"\(attributeEscaped(link))\">\(escaped(link))</a>"
        }
        if let url = citation.url, !url.isEmpty {
            return "<a href=\"\(attributeEscaped(url))\">\(escaped(url))</a>"
        }
        if let address = citation.address { return escaped("[\(address)]") }
        return nil
    }

    /// One reference in the publisher's own cadence. The fields are the
    /// same everywhere; only their order and punctuation differ.
    private static func houseReferenceHTML(for citation: Citation, style: HouseStyle) -> String {
        let title = titleMarkup(citation)
        let venue = escaped(citation.publication)
        let year = escaped(citation.year)
        let link = doiLink(citation)
        switch style {
        case .ieee:
            // A. B. Family, C. Family, and D. Family, “Title,” Venue, Year.
            var names = citation.authors.map { initialed($0, spaced: true) }
            if names.count > 6 { names = [names[0] + " et al."] }
            let who = names.count <= 2 ? names.joined(separator: " and ")
                : names.dropLast().joined(separator: ", ") + ", and " + names.last!
            var out = who.isEmpty ? "" : escaped(who) + ", "
            if !title.isEmpty { out += "\u{201C}\(title),\u{201D} " }
            if !venue.isEmpty { out += "<em>\(venue)</em>, " }
            if !year.isEmpty { out += year + "." } else if out.hasSuffix(", ") { out = String(out.dropLast(2)) + "." }
            if let link { out += " " + link }
            return out
        case .lncs:
            // Family, G.M., Family, C.: Title. Venue (Year). link
            let who = citation.authors.map { initialed($0, spaced: false, familyFirst: true) }
                .joined(separator: ", ")
            var out = who.isEmpty ? "" : escaped(who) + ": "
            if !title.isEmpty { out += title + ". " }
            if !venue.isEmpty { out += venue + " " }
            if !year.isEmpty { out += "(\(year))" }
            out = out.trimmingCharacters(in: .whitespaces)
            if !out.hasSuffix(".") { out += "." }
            if let link { out += " " + link }
            return out
        case .elsevier:
            // G.M. Family, C. Family, Title, Venue (Year). link
            let who = citation.authors.map { initialed($0, spaced: false) }.joined(separator: ", ")
            var fields: [String] = []
            if !who.isEmpty { fields.append(escaped(who)) }
            if !title.isEmpty { fields.append(title) }
            var tail = venue
            if !year.isEmpty { tail += tail.isEmpty ? "(\(year))" : " (\(year))" }
            if !tail.isEmpty { fields.append(tail) }
            var out = fields.joined(separator: ", ") + "."
            if let link { out += " " + link }
            return out
        case .preprint:
            // G. M. Family and C. Family. Title. Venue, Year. link
            let names = citation.authors.map { initialed($0, spaced: true) }
            let who = names.count <= 2 ? names.joined(separator: " and ")
                : names.dropLast().joined(separator: ", ") + ", and " + names.last!
            var parts: [String] = []
            if !who.isEmpty { parts.append(escaped(who) + ".") }
            if !title.isEmpty { parts.append(title + ".") }
            let venueYear = [venue.isEmpty ? nil : "<em>\(venue)</em>", year.isEmpty ? nil : year]
                .compactMap { $0 }.joined(separator: ", ")
            if !venueYear.isEmpty { parts.append(venueYear + ".") }
            if let link { parts.append(link) }
            return parts.joined(separator: " ")
        case .acm:
            return ""
        }
    }

    private static func referenceHTML(for citation: Citation) -> String {
        if HouseStyle.current != .acm {
            return houseReferenceHTML(for: citation, style: HouseStyle.current)
        }
        var parts: [String] = []
        if !citation.authors.isEmpty {
            // ACM's cadence: "Authors. Year. Title." — never a double
            // period after a name that already ends in one.
            var names = escaped(acmNameList(citation.authors))
            if !names.hasSuffix(".") { names += "." }
            parts.append(names)
        }
        if !citation.year.isEmpty { parts.append("\(escaped(citation.year)).") }
        if !citation.title.isEmpty { parts.append("\(titleMarkup(citation)).") }
        if !citation.publication.isEmpty {
            parts.append("<em>\(escaped(citation.publication))</em>.")
        }
        if !citation.doi.isEmpty {
            // ACM's 10.5555 prefix is a Digital Library identifier, not
            // a registered DOI — doi.org answers 404; the DL answers.
            let link = citation.doi.hasPrefix("10.5555/")
                ? "https://dl.acm.org/doi/\(citation.doi)"
                : "https://doi.org/\(citation.doi)"
            parts.append("<a href=\"\(attributeEscaped(link))\">\(escaped(link))</a>")
        } else if let url = citation.url, !url.isEmpty {
            parts.append("<a href=\"\(attributeEscaped(url))\">\(escaped(url))</a>")
        } else if let address = citation.address {
            parts.append(escaped("[\(address)]"))
        }
        return parts.joined(separator: " ")
    }

    /// Throws unless every internal anchor resolves — an `href` fragment
    /// whose id no element carries is a dead link in every standard
    /// reader (the HT '26 footnote lesson: daggers pointed at data-ids
    /// only this app's readers consult). Same-document fragments check
    /// against the document itself; the navigation document's
    /// `paper.html#…` links check against the content document.
    private static func assertAnchorsResolve(in xhtml: String, file: String,
                                             targetsIn idSource: String? = nil) throws {
        let source = idSource ?? xhtml
        var ids = Set<String>()
        var rest = source[...]
        // The attribute must stand alone: `data-note-id="fn9"` contains
        // the characters `id="fn9"`, and matching those would let a dead
        // anchor mask itself behind the very attribute that names it.
        while let range = rest.range(of: ##"(?<=[\s<])id="([^"]+)""##,
                                     options: .regularExpression) {
            ids.insert(String(source[range].dropFirst(4).dropLast()))
            rest = rest[range.upperBound...]
        }
        for prefix in ["href=\"#", "href=\"paper.html#"] {
            var rest = xhtml[...]
            while let open = rest.range(of: prefix) {
                rest = rest[open.upperBound...]
                guard let close = rest.firstIndex(of: "\"") else { break }
                let target = String(rest[..<close])
                guard ids.contains(target) else {
                    throw OrigamiEPUBExportError.danglingAnchor(file: file,
                                                                target: target)
                }
                rest = rest[rest.index(after: close)...]
            }
        }
    }

    private static func attributeEscaped(_ text: String) -> String {
        escaped(text)
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "\n", with: "&#10;")
    }

    // MARK: Package scaffolding

    private static let containerXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
      <rootfiles>
        <rootfile full-path="package.opf" media-type="application/oebps-package+xml"/>
      </rootfiles>
    </container>
    """

    /// The EPUB 3 navigation document (spec §5), from the headings.
    private static func navHTML(doc: LiquidDoc,
                                headings: [VisualMetaDocument.Structure.Heading]) -> String {
        var entries = headings.isEmpty
            ? ["<li><a href=\"paper.html\">\(escaped(doc.title))</a></li>"]
            : headings.map {
                // Emphasis markers are body notation — a contents label
                // printed "**Networks with no central gravity**" raw.
                let label = $0.text.replacingOccurrences(of: "*", with: "")
                return "<li><a href=\"paper.html#\(attributeEscaped($0.id))\">\(escaped(label))</a></li>"
            }
        // The reference list is the exporter's own section — the body's
        // headings never carry it, so the contents must add it.
        if !doc.references.isEmpty {
            entries.append("<li><a href=\"paper.html#references\">\(escaped(LanguageTag.heading("references", in: writingLanguage)))</a></li>")
        }
        // So is the colophon, which every export ends with (§8.4) unless
        // a publisher's edition leaves it off.
        if writesColophon {
            entries.append("<li><a href=\"paper.html#origami-publication-info\">\(escaped(colophonHeading))</a></li>")
        }
        let items = entries.joined(separator: "\n")
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="\(attributeEscaped(writingLanguage))" lang="\(attributeEscaped(writingLanguage))">
        <head>
          <meta charset="utf-8" />
          <title>\(escaped(doc.title))</title>
        </head>
        <body>
        <nav epub:type="toc" role="doc-toc">
        <h1>\(escaped(LanguageTag.heading("contents", in: writingLanguage)))</h1>
        <ol>
        \(items)
        </ol>
        </nav>
        </body>
        </html>
        """
    }

    /// What the export actually contains, tracked so the accessibility
    /// claims in the OPF stay truthful per-document rather than
    /// boilerplate. One shared helper for every conversion path — mirrors
    /// Author's `OrigamiTextExporter.buildOPF`.
    struct AccessibilityFacts {
        var hasImages = false
        /// One `<img>` without a non-empty alt withdraws both the
        /// `alternativeText` feature and `accessModeSufficient=textual`.
        var allImagesHaveAltText = true
        var contentHasMathML = false
        /// Body headings mapped to `<h2>`… in nested `<section>`s —
        /// required before claiming `structuralNavigation`.
        var hasSectionHeadings = false
        /// True of this exporter's output: nav.html is a real
        /// `nav epub:type="toc"`. A conversion path that skips the nav
        /// must set this false to withdraw the `tableOfContents` claim.
        var hasTocNav = true
        /// True of this exporter's output: the nav carries
        /// `role="doc-toc"` and note marks carry `role="doc-noteref"`.
        var hasDPUBARIARoles = true
    }

    /// EPUB Accessibility 1.1 discovery metadata (schema.org vocabulary —
    /// the `schema:` prefix is reserved in EPUB 3, no declaration needed),
    /// one `<meta>` per line, indented for the OPF `<metadata>` block.
    /// Thorium ≥ 2.2 and the W3C display guide surface these; every claim
    /// is derived from `facts`, what this export really contains.
    static func accessibilityMetadataXML(_ facts: AccessibilityFacts) -> String {
        var lines = ["<meta property=\"schema:accessMode\">textual</meta>"]
        if facts.hasImages {
            lines.append("<meta property=\"schema:accessMode\">visual</meta>")
        }
        // "textual" alone is sufficient only when nothing visual is left
        // undescribed — no images, or every image carries alt text.
        if !facts.hasImages || facts.allImagesHaveAltText {
            lines.append("<meta property=\"schema:accessModeSufficient\">textual</meta>")
        }
        if facts.hasImages {
            lines.append("<meta property=\"schema:accessModeSufficient\">textual,visual</meta>")
        }
        var features: [String] = []
        if facts.hasTocNav { features.append("tableOfContents") }
        features.append("readingOrder")
        if facts.hasSectionHeadings { features.append("structuralNavigation") }
        if facts.hasDPUBARIARoles { features.append("ARIA") }
        if facts.hasImages && facts.allImagesHaveAltText { features.append("alternativeText") }
        if facts.contentHasMathML { features.append("MathML") }
        for feature in features {
            lines.append("<meta property=\"schema:accessibilityFeature\">\(feature)</meta>")
        }
        // Static text output — revisit if a conversion ever embeds
        // video, audio, or animation.
        lines.append("<meta property=\"schema:accessibilityHazard\">none</meta>")
        var summary: String
        if facts.hasSectionHeadings {
            summary = "Reflowable text with full structural navigation: "
                + "a table of contents, nested section headings, and ARIA landmarks."
        } else if facts.hasTocNav {
            summary = "Reflowable text with a table of contents in a single reading order."
        } else {
            summary = "Reflowable text in a single reading order."
        }
        if facts.contentHasMathML { summary += " Mathematics is expressed in MathML." }
        if facts.hasImages {
            summary += facts.allImagesHaveAltText
                ? " All images have alternative text."
                : " Some images lack alternative text."
        }
        lines.append("<meta property=\"schema:accessibilitySummary\">\(escaped(summary))</meta>")
        return lines.map { "    " + $0 }.joined(separator: "\n")
    }

    /// The package's share of the front matter (Profile 1.0 §4.7, §5.1):
    /// one dc:creator per person, the venue, the DOI as a second
    /// identifier, one dc:subject per keyword, and the rights — prose in
    /// dc:rights, the licence as a URI in dcterms:license.
    private static func packageFrontMatterXML(_ doc: LiquidDoc) -> String {
        var lines: [String] = []
        for name in doc.authors.isEmpty ? [doc.displayAuthor] : doc.authors {
            lines.append("    <dc:creator>\(escaped(name))</dc:creator>")
        }
        // A paper can be part of a proceedings and a journal both; each
        // is its own dcterms:isPartOf.
        for venue in [doc.publication, doc.journal].compactMap({ $0 })
            .reduce(into: [String](), { if !$1.isEmpty && !$0.contains($1) { $0.append($1) } }) {
            lines.append("    <meta property=\"dcterms:isPartOf\">\(escaped(venue))</meta>")
        }
        if let doi = doc.doi, !doi.isEmpty {
            lines.append("    <dc:identifier>\(escaped(doi))</dc:identifier>")
        }
        for keyword in doc.keywords where !keyword.isEmpty {
            lines.append("    <dc:subject>\(escaped(keyword))</dc:subject>")
        }
        if let rights = packageRights(of: doc) {
            lines.append("    <dc:rights>\(escaped(rights))</dc:rights>")
        }
        if let uri = packageLicenseURI(of: doc) {
            lines.append("    <meta property=\"dcterms:license\">\(escaped(uri))</meta>")
        }
        // Creative Commons licences require attribution: the name to
        // credit, and where to point (§4.7.1).
        if let credit = attributionName(of: doc) {
            lines.append("    <meta property=\"cc:attributionName\">\(escaped(credit))</meta>")
            if let doi = doc.doi, !doi.isEmpty {
                lines.append("    <meta property=\"cc:attributionURL\">\(escaped("https://doi.org/" + doi))</meta>")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// The package document. Beside the ordinary EPUB metadata it
    /// declares the profile, the work, and — as `<link rel="record">`,
    /// never as manifest items (§4.4.1) — each metadata record, its kind
    /// in `properties`. The `origami:` prefix is declared because those
    /// properties use it; `cc:` only when the attribution does.
    private static func packageOPF(doc: LiquidDoc, images: [LiquidDoc.Asset],
                                   facts: AccessibilityFacts, edition: String, work: String,
                                   modified: String, records: [MetadataRecord]) -> String {
        var imageItems = images.enumerated().map { index, asset in
            "        <item id=\"img\(index + 1)\" href=\"content/images/\(attributeEscaped(asset.filename))\" media-type=\"\(asset.mediaType)\"/>"
        }.joined(separator: "\n")
        if doc.license?.contains("Creative Commons") == true {
            imageItems += (imageItems.isEmpty ? "" : "\n")
                + "        <item id=\"ccby\" href=\"content/images/cc-by.png\" media-type=\"image/png\"/>"
        }
        for (index, font) in (HouseStyle.current == .acm ? embeddedFonts : []).enumerated() {
            imageItems += (imageItems.isEmpty ? "" : "\n")
                + "        <item id=\"font\(index + 1)\" href=\"content/fonts/\(font.file)\" media-type=\"font/woff2\"/>"
        }
        var prefixes = "origami: \(vocabularyURI)"
        if attributionName(of: doc) != nil { prefixes += " cc: http://creativecommons.org/ns#" }
        let recordLinks = records.map { record in
            "    <link rel=\"record\" href=\"\(attributeEscaped(record.href))\""
                + " media-type=\"\(record.mediaType)\" properties=\"\(record.properties)\"/>"
        }.joined(separator: "\n")
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="pub-id" xml:lang="\(attributeEscaped(writingLanguage))" prefix="\(prefixes)">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="pub-id">\(escaped(edition))</dc:identifier>
            <dc:title>\(escaped(doc.title))</dc:title>
        \(packageFrontMatterXML(doc))
            <dc:language>\(escaped(writingLanguage))</dc:language>
            <dc:date>\(documentDate(of: doc))</dc:date>
            <meta property="dcterms:modified">\(modified)</meta>
            <meta property="dcterms:conformsTo">\(profileURI)</meta>
            <meta property="dcterms:isVersionOf">\(escaped(work))</meta>
        \(accessibilityMetadataXML(facts))
        \(recordLinks)
          </metadata>
          <manifest>
            <item id="paper" href="\(contentPath)" media-type="application/xhtml+xml"\(facts.contentHasMathML ? " properties=\"mathml\"" : "")/>
            <item id="nav" href="content/nav.html" media-type="application/xhtml+xml" properties="nav"/>
            <item id="css" href="content/style.css" media-type="text/css"/>
        \(imageItems)
          </manifest>
          <spine>
            <itemref idref="paper"/>
          </spine>
        </package>
        """
    }

    /// The page's faces — Libertinus (SIL OFL), the living continuation
    /// of Linux Libertine/Biolinum, the family acmart sets its pages in:
    /// Sans bold for the title and headings, Serif for the body. Bundled
    /// with the app and embedded per book; a build without a resource
    /// simply exports without that face (the CSS falls back).
    private static let embeddedFonts: [(file: String, family: String,
                                        weight: String, style: String, data: Data)] = {
        let faces = [
            ("LibertinusSans-Bold", "Libertinus Sans", "bold", "normal"),
            ("LibertinusSerif-Regular", "Libertinus Serif", "normal", "normal"),
            ("LibertinusSerif-Italic", "Libertinus Serif", "normal", "italic"),
            ("LibertinusSerif-Bold", "Libertinus Serif", "bold", "normal"),
        ]
        return faces.compactMap { name, family, weight, style in
            Bundle.main.url(forResource: name, withExtension: "woff2")
                .flatMap { try? Data(contentsOf: $0) }
                .map { (name + ".woff2", family, weight, style, $0) }
        }
    }()

    /// Joined onto styleCSS only when the faces ride in the package.
    private static let fontFamilyCSS = """
    body { font-family: "Libertinus Serif", "Linux Libertine O", Georgia, serif; }
    header h1, h2, h3, h4 { font-family: "Libertinus Sans", "Linux Biolinum O", sans-serif; }
    """

    /// The optional presentation layer: relative units only, nothing
    /// the profile forbids.
    private static let styleCSS = """
    body { font-family: Georgia, serif; line-height: 1.5; margin: 6% 12%; }
    header { text-align: center; margin-bottom: 2.5em; }
    header h1 { font-size: 1.7em; margin-bottom: 0.6em; }
    header.title-only h1 { color: #808080; }
    .subtitle { font-size: 1.2em; color: #555555; margin: -0.3em 0 0.8em; }
    .title-alternate { font-size: 1.1em; color: #555555; margin: -0.4em 0 0.8em; }
    .subtitle-alternate { color: #555555; margin: -0.6em 0 0.8em; }
    .name-alternate { color: #555555; font-size: 0.9em; }
    .authors { display: flex; flex-wrap: wrap; justify-content: center; margin: 0.4em 0; }
    .author-block { margin: 0.3em 0; }
    .authors-1 .author-block { width: 100%; }
    .authors-2 .author-block { width: 46%; }
    .authors-3 .author-block { width: 31%; }
    @media (max-width: 30em) { .authors-2 .author-block, .authors-3 .author-block { width: 100%; } }
    .author { font-size: 1.1em; margin: 0.1em 0; }
    .affiliation { color: #555555; margin: 0.1em 0; }
    .byline { color: #555555; font-style: italic; margin-top: 0.5em; margin-bottom: 0; }
    .license { text-align: left; font-size: 0.85em; color: #555555; max-width: 34em; margin: 1.4em auto 0; }
    .cc-badge { width: 88px; height: auto; }
    .acm-reference { text-align: left; font-size: 0.85em; color: #555555; max-width: 34em; margin: 1.4em auto 0; }
    .author-detail { font-size: 0.8em; color: #555555; margin: 0 0 0.3em; }
    .ot-box { border: 1.5px solid #444444; border-radius: 4px; padding: 0.2em 1em 0.7em; margin: 1.2em 0; }
    .table-caption { font-weight: bold; text-align: center; }
    .author-detail a { color: inherit; }
    h2 { font-size: 1.4em; margin-top: 1.6em; }
    h3 { font-size: 1.2em; }
    h4 { font-size: 1.05em; }
    .speaker { font-weight: bold; }
    figure { margin-left: 0; margin-right: 0; }
    figure img { max-width: 100%; height: auto; display: block; margin: 0 auto; }
    figcaption { font-size: 0.9em; color: #555555; margin-top: 0.4em; font-weight: bold; text-align: center; }
    table { border-collapse: collapse; margin: 1.2em auto; border-top: 1px solid; border-bottom: 1px solid; }
    th { text-align: left; border-bottom: 0.5px solid; padding: 0.3em 1.2em 0.3em 0; }
    td { text-align: left; vertical-align: top; padding: 0.25em 1.2em 0.25em 0; }
    th:last-child, td:last-child { padding-right: 0; }
    pre { background: rgba(127, 127, 127, 0.12); padding: 0.8em 1em; border-radius: 4px; overflow-x: auto; }
    pre code { font-size: 0.85em; white-space: pre-wrap; }
    a, a:link, a:visited { color: inherit; }
    a.citation { text-decoration: none; }
    #references li { margin-bottom: 0.6em; }
    #visual-meta { font-size: 0.8em; color: #777777; margin-top: 3em; }
    #origami-publication-info { font-size: 0.9em; margin-top: 3em; border-top: 0.1em solid #cccccc; }
    #origami-publication-info pre { font-size: 0.85em; white-space: pre-wrap; }
    hr { border: 0; border-top: 0.1em solid #cccccc; margin: 2em 0; }
    """
}

extension OrigamiEPUBExporter {
    /// The Creative Commons BY badge (375×131 PNG, from ACM's page 1),
    /// shipped into content/images/cc-by.png whenever a document's
    /// license names Creative Commons — embedded here so the exporter
    /// needs no bundle resource.
    static let ccBadgePNGBase64 = "iVBORw0KGgoAAAANSUhEUgAAAXcAAACDCAYAAAB2tFtFAAAAGXRFWHRTb2Z0d2FyZQBBZG9iZSBJbWFnZVJlYWR5ccllPAAAAydpVFh0WE1MOmNvbS5hZG9iZS54bXAAAAAAADw/eHBhY2tldCBiZWdpbj0i77u/IiBpZD0iVzVNME1wQ2VoaUh6cmVTek5UY3prYzlkIj8+IDx4OnhtcG1ldGEgeG1sbnM6eD0iYWRvYmU6bnM6bWV0YS8iIHg6eG1wdGs9IkFkb2JlIFhNUCBDb3JlIDEwLjAtYzAwMCA3OS5kMjBlNDY2MzAsIDIwMjUvMTIvMDktMDI6MTE6MjMgICAgICAgICI+IDxyZGY6UkRGIHhtbG5zOnJkZj0iaHR0cDovL3d3dy53My5vcmcvMTk5OS8wMi8yMi1yZGYtc3ludGF4LW5zIyI+IDxyZGY6RGVzY3JpcHRpb24gcmRmOmFib3V0PSIiIHhtbG5zOnhtcD0iaHR0cDovL25zLmFkb2JlLmNvbS94YXAvMS4wLyIgeG1sbnM6eG1wTU09Imh0dHA6Ly9ucy5hZG9iZS5jb20veGFwLzEuMC9tbS8iIHhtbG5zOnN0UmVmPSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvc1R5cGUvUmVzb3VyY2VSZWYjIiB4bXA6Q3JlYXRvclRvb2w9IkFkb2JlIFBob3Rvc2hvcCAyMDI2IE1hY2ludG9zaCIgeG1wTU06SW5zdGFuY2VJRD0ieG1wLmlpZDo2NzdDQTEwM0E1MDAxMUYxOTgyNkNBQTRFOEFFODEzOSIgeG1wTU06RG9jdW1lbnRJRD0ieG1wLmRpZDo2NzdDQTEwNEE1MDAxMUYxOTgyNkNBQTRFOEFFODEzOSI+IDx4bXBNTTpEZXJpdmVkRnJvbSBzdFJlZjppbnN0YW5jZUlEPSJ4bXAuaWlkOjY3N0NBMTAxQTUwMDExRjE5ODI2Q0FBNEU4QUU4MTM5IiBzdFJlZjpkb2N1bWVudElEPSJ4bXAuZGlkOjY3N0NBMTAyQTUwMDExRjE5ODI2Q0FBNEU4QUU4MTM5Ii8+IDwvcmRmOkRlc2NyaXB0aW9uPiA8L3JkZjpSREY+IDwveDp4bXBtZXRhPiA8P3hwYWNrZXQgZW5kPSJyIj8+cgzWUwAAJvpJREFUeNrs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"
}

// MARK: - Repacking an unpacked book

extension OrigamiEPUBExporter {
    /// Packs an unpacked EPUB folder back into one `.epub`: the mimetype
    /// first (stored, per the spec), then every file under the folder at
    /// its relative path. The inverse of the importer's unpack — how the
    /// Mac publishes its shelf into the community folder, so every
    /// device reading that folder shows the same books.
    static func pack(unpackedFolder folder: URL) throws -> Data {
        var zip = ZipWriter()
        zip.add("mimetype", Data("application/epub+zip".utf8))
        var files: [(relative: String, url: URL)] = []
        // Both sides with their symlinks resolved the same way: a folder
        // under /var enumerates as /private/var, and the prefix must match
        // or every entry is named by its absolute path (24 Oct 2026).
        let base = folder.resolvingSymlinksInPath().path
        if let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator {
                guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?
                    .isRegularFile == true else { continue }
                let relative = url.resolvingSymlinksInPath().path
                    .replacingOccurrences(of: base + "/", with: "")
                guard relative != "mimetype" else { continue }
                files.append((relative, url))
            }
        }
        for file in files.sorted(by: { $0.relative < $1.relative }) {
            guard let data = try? Data(contentsOf: file.url) else { continue }
            zip.add(file.relative, data)
        }
        return zip.finished()
    }
}

// MARK: - The container

/// A minimal store-only ZIP writer — everything EPUB needs and nothing
/// more. Store-only is legal EPUB, keeps the writer verifiable, and the
/// profile's contents are small text files. The mimetype entry must be
/// added first.
struct ZipWriter {

    private struct Entry {
        let name: Data
        let crc: UInt32
        let size: UInt32
        let offset: UInt32
    }

    private var body = Data()
    private var entries: [Entry] = []

    mutating func add(_ name: String, _ contents: Data) {
        let nameBytes = Data(name.utf8)
        let entry = Entry(name: nameBytes,
                          crc: Self.crc32(contents),
                          size: UInt32(contents.count),
                          offset: UInt32(body.count))
        entries.append(entry)
        body.appendLE32(0x0403_4b50)          // local file header
        body.appendLE16(20)                   // version needed
        body.appendLE16(0)                    // flags
        body.appendLE16(0)                    // method: store
        body.appendLE16(0)                    // DOS time
        body.appendLE16(0x21)                 // DOS date (1980-01-01)
        body.appendLE32(entry.crc)
        body.appendLE32(entry.size)           // compressed
        body.appendLE32(entry.size)           // uncompressed
        body.appendLE16(UInt16(nameBytes.count))
        body.appendLE16(0)                    // extra length
        body.append(nameBytes)
        body.append(contents)
    }

    func finished() -> Data {
        var out = body
        let directoryOffset = UInt32(out.count)
        for entry in entries {
            out.appendLE32(0x0201_4b50)       // central directory header
            out.appendLE16(20)                // version made by
            out.appendLE16(20)                // version needed
            out.appendLE16(0)                 // flags
            out.appendLE16(0)                 // method: store
            out.appendLE16(0)                 // DOS time
            out.appendLE16(0x21)              // DOS date
            out.appendLE32(entry.crc)
            out.appendLE32(entry.size)
            out.appendLE32(entry.size)
            out.appendLE16(UInt16(entry.name.count))
            out.appendLE16(0)                 // extra
            out.appendLE16(0)                 // comment
            out.appendLE16(0)                 // disk number
            out.appendLE16(0)                 // internal attributes
            out.appendLE32(0)                 // external attributes
            out.appendLE32(entry.offset)
            out.append(entry.name)
        }
        let directorySize = UInt32(out.count) - directoryOffset
        out.appendLE32(0x0605_4b50)           // end of central directory
        out.appendLE16(0)                     // this disk
        out.appendLE16(0)                     // directory disk
        out.appendLE16(UInt16(entries.count))
        out.appendLE16(UInt16(entries.count))
        out.appendLE32(directorySize)
        out.appendLE32(directoryOffset)
        out.appendLE16(0)                     // comment length
        return out
    }

    /// Standard CRC-32 (the ZIP/zlib polynomial), table-driven.
    private static let crcTable: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1
        }
        return value
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func appendLE16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func appendLE32(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
