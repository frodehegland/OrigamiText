import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#endif

// Serialization and editing-text conversions for authoring.
extension LiquidDoc {

    /// Serializes to canonical `.origamitext` JSON.
    nonisolated func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Output(self))
    }

    /// Suggested file name: a short title slug for human eyes, then the
    /// document id — "meeting-summary--f.hegla.093000k.origamitext". The id
    /// is the address citations use and never changes with the title; the
    /// slug is naming convenience only. Readers take the id from the file's
    /// contents, so a renamed file still resolves.
    nonisolated var suggestedExportFileName: String {
        let slug = Self.fileSlug(from: title)
        let ext = Self.fileExtension
        return slug.isEmpty ? "\(id).\(ext)" : "\(slug)--\(id).\(ext)"
    }

    /// The Visual-Meta ecosystem file name — the full title, then the
    /// identity key: "Title(Author-Name-2026-07-11T09_32_52Z).ext".
    /// Author, title, and moment are all present, so the name stays
    /// unique in practice and, as long as it is not renamed, the
    /// deterministic address derives straight from it
    /// (`identityKeyID(inFileName:)` is the inverse).
    nonisolated func identityFileName(extension ext: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let stamp = formatter.string(from: created)
            .replacingOccurrences(of: ":", with: "_")
        let authorKey = author.split(separator: " ").joined(separator: "-")
        // The title travels whole; only filesystem-hostile characters go.
        var cleanTitle = title.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        if cleanTitle.isEmpty { cleanTitle = "Untitled" }
        // Stay comfortably inside filename limits, identity key intact.
        let identity = "(\(authorKey)-\(stamp))"
        let room = 240 - identity.count - ext.count - 1
        if cleanTitle.count > room { cleanTitle = String(cleanTitle.prefix(room)) }
        return "\(cleanTitle)\(identity).\(ext)"
    }

    /// The deterministic address a Visual-Meta ecosystem file name
    /// carries — "Title(Author-Name-2026-07-11T09_32_52Z).ext" — or nil
    /// when the name has no identity key.
    nonisolated static func identityKeyID(inFileName name: String) -> String? {
        let pattern = "\\((.+?)-(\\d{4}-\\d{2}-\\d{2}T\\d{2}_\\d{2}_\\d{2}Z)\\)"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let slugRange = Range(match.range(at: 1), in: name),
              let stampRange = Range(match.range(at: 2), in: name),
              let created = parseISO8601(
                  name[stampRange].replacingOccurrences(of: "_", with: ":"))
        else { return nil }
        let author = name[slugRange].replacingOccurrences(of: "-", with: " ")
        return LiquidAddress.makeID(author: author, created: created)
    }

    /// Lowercased, hyphen-joined title words, whole words up to ~24
    /// characters. "Untitled" earns no slug.
    nonisolated static func fileSlug(from title: String) -> String {
        guard title.caseInsensitiveCompare("Untitled") != .orderedSame else { return "" }
        let words = title.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
        var slug = ""
        for word in words {
            let candidate = slug.isEmpty ? word : "\(slug)-\(word)"
            if candidate.count > 24 { break }
            slug = candidate
        }
        // A single over-long first word is still better than nothing.
        if slug.isEmpty, let first = words.first { slug = String(first.prefix(24)) }
        return slug
    }

    /// The body as editable text: one paragraph per line, with `#`, `##`,
    /// or `###` prefixes marking heading levels.
    nonisolated var bodyEditingText: String {
        guard let body else { return "" }
        return body.map { paragraph in
            let prefix: String = switch paragraph.heading {
            case 1: "# "
            case 2: "## "
            case 3: "### "
            default: ""
            }
            return prefix + paragraph.text
        }
        .joined(separator: "\n\n")
    }

    /// Inverse of `bodyEditingText`. Paragraph ids are assigned sequentially
    /// (p1, p2, …) on every parse.
    nonisolated static func parseBody(from text: String) -> [Paragraph] {
        var paragraphs: [Paragraph] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let markdown = markdownHeading(in: trimmed)
            paragraphs.append(Paragraph(id: "p\(paragraphs.count + 1)",
                                        heading: markdown?.level,
                                        text: markdown?.text ?? trimmed))
        }
        return paragraphs
    }

    /// Finds document references (a UUID, optionally with #fragment) in body
    /// text, so a pasted citation becomes a structured `cites` link on save.
    nonisolated static func detectedLinks(in body: [Paragraph]) -> [Link] {
        var links: [Link] = []
        var seen: Set<String> = []
        for paragraph in body {
            for match in LiquidAddress.matches(in: paragraph.text) {
                // Person addresses are navigational, not document links.
                guard !LiquidAddress.isPersonAddress(match.id) else { continue }
                let key = "\(match.id)#\(match.fragment ?? "")"
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                // A paragraph-scoped citation preceded by a quotation takes
                // the quoted words as its span (§4 citation convention).
                let span = match.fragment == nil
                    ? nil
                    : precedingQuote(in: paragraph.text, before: match.range)
                links.append(Link(to: match.id, fragment: match.fragment,
                                  rel: match.rel ?? "cites", span: span))
            }
        }
        return links
    }

    /// The quoted words a citation cites: the nearest “…" quotation whose
    /// closing quote sits within 80 characters of the address — the shape
    /// the citation text convention produces (“Quote” (Author, Year)
    /// [address#p3]). The quote may be the cited passage or the work's
    /// title; readers treat the span as scope only where it occurs in the
    /// target paragraph, so a title-quote degrades to paragraph scope.
    private nonisolated static func precedingQuote(in text: String, before range: NSRange) -> String? {
        let nsText = text as NSString
        let prefix = nsText.substring(to: min(range.location, nsText.length))
        guard let closing = prefix.range(of: "”", options: .backwards) else { return nil }
        let between = prefix[closing.upperBound...]
        guard between.count <= 80, !between.contains("“"), !between.contains("”") else { return nil }
        guard let opening = prefix.range(of: "“", options: .backwards,
                                         range: prefix.startIndex..<closing.lowerBound) else { return nil }
        let quote = String(prefix[opening.upperBound..<closing.lowerBound])
            .trimmingCharacters(in: .whitespaces)
        return quote.isEmpty ? nil : quote
    }

    /// Detects a markdown ATX heading prefix ("# ", "## ", "### ") and
    /// returns its level with the prefix stripped.
    nonisolated static func markdownHeading(in text: String) -> (level: Int, text: String)? {
        for level in (1...3).reversed() {
            let prefix = String(repeating: "#", count: level) + " "
            if text.hasPrefix(prefix) {
                return (level, String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    // Encodable mirror so the stored model can keep its non-JSON `fileURL`
    // and emit lowercase UUIDs and ISO 8601 dates.
    // (Display-side markdown handling lives on Paragraph below.)
    private nonisolated struct Output: Encodable {
        let doc: LiquidDoc
        init(_ doc: LiquidDoc) { self.doc = doc }

        enum CodingKeys: String, CodingKey { case format, id, title, author, created, date, body, links, wraps, attention, aiOnBehalf, onBehalfOf, documentType, location, sourceURL, publication, concepts, layouts, connections, references, tables, assets }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(doc.format, forKey: .format)
            try container.encode(doc.id, forKey: .id)
            try container.encode(doc.title, forKey: .title)
            try container.encode(doc.author, forKey: .author)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            try container.encode(formatter.string(from: doc.created), forKey: .created)
            if let date = doc.date {
                try container.encode(date.isoString, forKey: .date)
            }
            if let body = doc.body {
                try container.encode(body.map(OutputParagraph.init), forKey: .body)
            }
            if !doc.links.isEmpty {
                try container.encode(doc.links.map(OutputLink.init), forKey: .links)
            }
            if let wraps = doc.wraps {
                try container.encode(OutputWrapped(wraps), forKey: .wraps)
            }
            if !doc.attention.isEmpty {
                try container.encode(doc.attention, forKey: .attention)
            }
            if doc.aiOnBehalf {
                try container.encode(true, forKey: .aiOnBehalf)
            }
            if let onBehalfOf = doc.onBehalfOf {
                try container.encode(onBehalfOf, forKey: .onBehalfOf)
            }
            if let documentType = doc.documentType {
                try container.encode(documentType, forKey: .documentType)
            }
            if let location = doc.location {
                try container.encode(location, forKey: .location)
            }
            if let sourceURL = doc.sourceURL {
                try container.encode(sourceURL, forKey: .sourceURL)
            }
            if let publication = doc.publication {
                try container.encode(publication, forKey: .publication)
            }
            if !doc.concepts.isEmpty {
                try container.encode(doc.concepts.map(OutputConcept.init), forKey: .concepts)
            }
            if !doc.layouts.isEmpty {
                try container.encode(doc.layouts.map(OutputLayout.init), forKey: .layouts)
            }
            if !doc.mapConnections.isEmpty {
                try container.encode(doc.mapConnections.map(OutputConnection.init), forKey: .connections)
            }
            if !doc.references.isEmpty {
                try container.encode(doc.references.map(OutputReference.init), forKey: .references)
            }
            if !doc.tables.isEmpty {
                try container.encode(doc.tables.map(OutputTable.init), forKey: .tables)
            }
            if !doc.assets.isEmpty {
                try container.encode(doc.assets.map(OutputAsset.init), forKey: .assets)
            }
        }
    }

    private nonisolated struct OutputAsset: Encodable {
        let asset: Asset
        init(_ asset: Asset) { self.asset = asset }

        enum CodingKeys: String, CodingKey { case id, filename, mediaType, dataBase64, alt, link, citationKey }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(asset.id, forKey: .id)
            try container.encode(asset.filename, forKey: .filename)
            try container.encode(asset.mediaType, forKey: .mediaType)
            try container.encode(asset.dataBase64, forKey: .dataBase64)
            try container.encodeIfPresent(asset.alt, forKey: .alt)
            try container.encodeIfPresent(asset.link, forKey: .link)
            try container.encodeIfPresent(asset.citationKey, forKey: .citationKey)
        }
    }

    private nonisolated struct OutputTable: Encodable {
        let table: Table
        init(_ table: Table) { self.table = table }

        enum CodingKeys: String, CodingKey { case identifier, rowCount, columnCount, cells }

        struct OutputCell: Encodable {
            let cell: Table.Cell
            init(_ cell: Table.Cell) { self.cell = cell }

            enum CodingKeys: String, CodingKey { case value, formula }

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(cell.value, forKey: .value)
                try container.encodeIfPresent(cell.formula, forKey: .formula)
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(table.identifier, forKey: .identifier)
            try container.encode(table.rowCount, forKey: .rowCount)
            try container.encode(table.columnCount, forKey: .columnCount)
            try container.encode(table.cells.map { $0.map(OutputCell.init) }, forKey: .cells)
        }
    }

    private nonisolated struct OutputReference: Encodable {
        let reference: Reference
        init(_ reference: Reference) { self.reference = reference }

        enum CodingKeys: String, CodingKey { case id, bibtex }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(reference.id, forKey: .id)
            try container.encode(reference.bibtex, forKey: .bibtex)
        }
    }

    private nonisolated struct OutputConcept: Encodable {
        let concept: Concept
        init(_ concept: Concept) { self.concept = concept }

        enum CodingKeys: String, CodingKey { case id, name, description, tag, citationIdentifiers, urls }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(concept.id, forKey: .id)
            try container.encode(concept.name, forKey: .name)
            if !concept.description.isEmpty {
                try container.encode(concept.description, forKey: .description)
            }
            try container.encodeIfPresent(concept.tag, forKey: .tag)
            if !concept.citationIdentifiers.isEmpty {
                try container.encode(concept.citationIdentifiers, forKey: .citationIdentifiers)
            }
            if !concept.urls.isEmpty {
                try container.encode(concept.urls, forKey: .urls)
            }
        }
    }

    private nonisolated struct OutputConnection: Encodable {
        let connection: MapConnection
        init(_ connection: MapConnection) { self.connection = connection }

        enum CodingKeys: String, CodingKey { case from, to }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(connection.from, forKey: .from)
            try container.encode(connection.to, forKey: .to)
        }
    }

    private nonisolated struct OutputLayout: Encodable {
        let layout: Layout
        init(_ layout: Layout) { self.layout = layout }

        enum CodingKeys: String, CodingKey { case index, name, positions, id }

        struct OutputPosition: Encodable {
            let id: String
            let x: Double
            let y: Double
            let z: Double
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(layout.index, forKey: .index)
            try container.encode(layout.name, forKey: .name)
            try container.encode(layout.positions.map {
                OutputPosition(id: $0.id, x: $0.x, y: $0.y, z: $0.z)
            }, forKey: .positions)
            if let sourceID = layout.sourceID {
                try container.encode(sourceID, forKey: .id)
            }
        }
    }

    private nonisolated struct OutputParagraph: Encodable {
        let paragraph: Paragraph
        init(_ paragraph: Paragraph) { self.paragraph = paragraph }

        enum CodingKeys: String, CodingKey { case id, heading, text, speaker, tableID }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(paragraph.id, forKey: .id)
            try container.encodeIfPresent(paragraph.heading, forKey: .heading)
            try container.encode(paragraph.text, forKey: .text)
            try container.encodeIfPresent(paragraph.speaker, forKey: .speaker)
            try container.encodeIfPresent(paragraph.tableID, forKey: .tableID)
        }
    }

    private nonisolated struct OutputLink: Encodable {
        let link: Link
        init(_ link: Link) { self.link = link }

        enum CodingKeys: String, CodingKey { case to, fragment, rel, bibtex, span }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(link.to, forKey: .to)
            try container.encodeIfPresent(link.fragment, forKey: .fragment)
            try container.encodeIfPresent(link.rel, forKey: .rel)
            try container.encodeIfPresent(link.bibtex, forKey: .bibtex)
            try container.encodeIfPresent(link.span, forKey: .span)
        }
    }

    private nonisolated struct OutputWrapped: Encodable {
        let wrapped: Wrapped
        init(_ wrapped: Wrapped) { self.wrapped = wrapped }

        enum CodingKeys: String, CodingKey { case file, sha256, mediaType }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(wrapped.file, forKey: .file)
            try container.encode(wrapped.sha256, forKey: .sha256)
            try container.encodeIfPresent(wrapped.mediaType, forKey: .mediaType)
        }
    }
}

// Display-side markdown interpretation: documents whose text carries literal
// markdown ("# Heading", **bold**, …) render correctly even when the
// structured `heading` field wasn't set by the producer.
extension LiquidDoc.Paragraph {

    /// The structured heading level, or one implied by a markdown prefix.
    nonisolated var effectiveHeading: Int? {
        heading ?? LiquidDoc.markdownHeading(in: text)?.level
    }

    /// A Part (11 Dec 2026): EPUB's part, the level above a chapter —
    /// heading level 0. Chapters stay level 1, so "level 1 is an article"
    /// holds as it always did.
    nonisolated var isPart: Bool { heading == 0 }

    /// The text to display: a markdown heading prefix is stripped because
    /// the level is conveyed by `effectiveHeading` instead, and a speaker
    /// prefix is stripped because the name is conveyed by `speaker`.
    nonisolated var displayText: String {
        if heading == nil, let markdown = LiquidDoc.markdownHeading(in: text) {
            return markdown.text
        }
        if let speaker, text.hasPrefix("\(speaker):") {
            return String(text.dropFirst(speaker.count + 1)).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    /// Inline markdown rendered, plus live links: bare web URLs, and Origami
    /// paragraph links ("<uuid>#<paragraphID>" or origamitext://open/… URLs),
    /// which route back into the app via the `origamitext` scheme.
    nonisolated var renderedText: AttributedString {
        var attributed = (try? AttributedString(
            markdown: displayText,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(displayText)
        Self.addDetectedLinks(&attributed)
        return attributed
    }

    private nonisolated static func addDetectedLinks(_ attributed: inout AttributedString) {
        let plain = String(attributed.characters)
        let fullRange = NSRange(plain.startIndex..., in: plain)

        // Bare web URLs and similar, unless markdown already linked them.
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for match in detector.matches(in: plain, options: [], range: fullRange) {
                guard let url = match.url,
                      let range = Range(match.range, in: attributed),
                      attributed[range].link == nil else { continue }
                attributed[range].link = url
            }
        }

        // Origami document addresses: [id#fragment] citations, origamitext://
        // URLs, and legacy bare UUIDs all become live origamitext:// links.
        for match in LiquidAddress.matches(in: plain) {
            guard let range = Range(match.range, in: attributed),
                  attributed[range].link == nil else { continue }
            var urlString = "origamitext://open/\(match.id)"
            if let fragment = match.fragment { urlString += "#\(fragment)" }
            if let url = URL(string: urlString) {
                attributed[range].link = url
            }
        }

        // Links read as body text with a quiet underline, not browser blue.
        let linkRanges = attributed.runs.compactMap { $0.link != nil ? $0.range : nil }
        for range in linkRanges {
            attributed[range].foregroundColor = .primary
            attributed[range].underlineStyle = .single
        }
    }
}

extension LiquidDoc {
    /// Ids of paragraphs belonging to the Visual-Meta appendix (from its
    /// heading onward), so the reader can render it unobtrusively.
    nonisolated var visualMetaParagraphIDs: Set<String> {
        guard let body,
              let start = body.firstIndex(where: {
                  $0.displayText.hasPrefix("Visual-Meta Appendix")
                      || $0.text.contains(VisualMeta.startMarker)
              })
        else { return [] }
        return Set(body[start...].map(\.id))
    }
}
// MARK: - Bot documents

/// A bot as an Origami document: the shelf lives in the community folder
/// itself, one `.origamitext` document per bot, self-describing and
/// readable by any Origami app — or person, or AI — that finds it. The
/// document records who the bot stands in for and its judgements, one
/// paragraph per judged document, each citing the document judged with a
/// discourse link (supports, disagrees-with, cites) — so the bot takes
/// its place in the document web, and syncs wherever the folder syncs.
nonisolated enum BotDocument {

    /// The `documentType` token; explained in the Visual-Meta field key.
    static let documentType = "bot"

    /// What a bot document declares about its bot. The document id is the
    /// bot's identity — one bot, one address.
    struct Identity: Sendable {
        let id: String
        let name: String
        let years: String
        let summary: String
        let created: Date
    }

    /// One judgement, as read from or written to a bot document.
    struct Judgement: Sendable {
        let docID: String
        let verdict: String   // agree | disagree | neutral
        let reason: String
    }

    /// Verdict spelling on the page, and the discourse rel its link
    /// carries — agreement supports, disagreement disagrees-with, and a
    /// neutral reading is still a citation.
    private static let verdicts: [(verdict: String, prefix: String, rel: String)] = [
        ("agree", "Would agree — ", "supports"),
        ("disagree", "Would disagree — ", "disagrees-with"),
        ("neutral", "Neutral — ", "cites"),
    ]

    /// The bot document's file name — the standard slug--id convention.
    static func fileName(title: String, id: String) -> String {
        let slug = LiquidDoc.fileSlug(from: title)
        let ext = LiquidDoc.fileExtension
        return slug.isEmpty ? "\(id).\(ext)" : "\(slug)--\(id).\(ext)"
    }

    /// Builds the bot's document, ready for the Visual-Meta appendix and
    /// serialization. Judgements are ordered by the judged document's id,
    /// so the same shelf state always writes the same document.
    static func build(identity: Identity, judgements: [Judgement], in folder: URL) -> LiquidDoc {
        var paragraphs: [LiquidDoc.Paragraph] = []
        var links: [LiquidDoc.Link] = []
        var counter = 0
        func add(_ text: String, heading: Int? = nil) {
            counter += 1
            paragraphs.append(LiquidDoc.Paragraph(id: "p\(counter)", heading: heading, text: text))
        }
        add(identity.years.isEmpty
            ? "An AI stand-in for \(identity.name)."
            : "An AI stand-in for \(identity.name) (\(identity.years)).")
        if !identity.summary.isEmpty {
            add(identity.summary)
        }
        add("This document is machine-written. It defines a bot — an AI stand-in bearing a well-known person's name, never mistaken for the person — and records the bot's judgements of this library's documents, one paragraph each, linking to the document judged. Every judgement is produced on-device from what is publicly known of the person's work and views; nothing here is the person's own words.")
        if !judgements.isEmpty {
            add("Judgements", heading: 2)
            for judgement in judgements.sorted(by: { $0.docID < $1.docID }) {
                guard let entry = verdicts.first(where: { $0.verdict == judgement.verdict })
                else { continue }
                add("\(entry.prefix)\(judgement.reason) [\(judgement.docID)]")
                links.append(LiquidDoc.Link(to: judgement.docID, fragment: nil, rel: entry.rel))
            }
        }
        let title = "\(identity.name) bot"
        return LiquidDoc(format: LiquidDoc.knownFormat,
                         id: identity.id,
                         title: title,
                         author: title,
                         created: identity.created,
                         body: paragraphs,
                         links: links,
                         wraps: nil,
                         documentType: documentType,
                         fileURL: folder.appendingPathComponent(fileName(title: title, id: identity.id)))
    }

    /// Reads a bot back from its document; nil when the document is not a
    /// bot document. Tolerant of hand edits: identity comes from the
    /// title and the stand-in line, judgements from their prefixes and
    /// the address each paragraph cites.
    static func parse(_ doc: LiquidDoc) -> (identity: Identity, judgements: [Judgement])? {
        guard doc.documentType == documentType else { return nil }
        let name = doc.title.hasSuffix(" bot") ? String(doc.title.dropLast(4)) : doc.title
        let appendixIDs = doc.visualMetaParagraphIDs
        var years = ""
        var summary = ""
        var judgements: [Judgement] = []
        for paragraph in (doc.body ?? []) where !appendixIDs.contains(paragraph.id) {
            let text = paragraph.displayText
            if let entry = verdicts.first(where: { text.hasPrefix($0.prefix) }) {
                guard let address = LiquidAddress.matches(in: text).last else { continue }
                var reason = String(text.dropFirst(entry.prefix.count))
                if let bracket = reason.range(of: " [", options: .backwards) {
                    reason = String(reason[..<bracket.lowerBound])
                }
                judgements.append(Judgement(docID: address.id, verdict: entry.verdict, reason: reason))
            } else if text.hasPrefix("An AI stand-in for ") {
                if let open = text.range(of: "("),
                   let close = text.range(of: ")", options: .backwards),
                   open.upperBound < close.lowerBound {
                    years = String(text[open.upperBound..<close.lowerBound])
                }
            } else if paragraph.heading == nil, summary.isEmpty, text != "---",
                      !text.hasPrefix("This document is machine-written") {
                summary = text
            }
        }
        let identity = Identity(id: doc.id, name: name, years: years,
                                summary: summary, created: doc.created)
        return (identity, judgements)
    }
}


// MARK: - The ACM two-column paper (acmart)

/// Writes a document as a LaTeX bundle for ACM's own `acmart` class, so
/// the two-column PDF is typeset by the class the publisher wrote rather
/// than approximated by us.
///
/// This is deliberately not a layout engine. Matching acmart by hand —
/// its column widths, its float placement, its reference format, the
/// copyright block on page one — is work without end, and the result
/// would always be nearly right. Emitting LaTeX makes the output exact
/// by construction, and it costs us a translator instead of a
/// typesetter.
///
/// The references are the reason this is cheap: every `LiquidDoc`
/// reference already carries its BibTeX verbatim, so `refs.bib` is
/// almost a copy and `ACM-Reference-Format.bst` does the formatting.
nonisolated enum ACMLaTeX {

    /// The bundle: everything needed to compile, with nothing outside it.
    struct Bundle: Sendable {
        /// `paper.tex`
        var latex: String
        /// `refs.bib` — empty when the document cites nothing.
        var bibtex: String
        /// Image bytes by the file name the LaTeX refers to.
        var images: [String: Data]
        /// How to compile it, for the README we leave beside it.
        static let recipe = """
        pdflatex paper && bibtex paper && pdflatex paper && pdflatex paper
        """

        /// A note left in the bundle, because the person who opens this
        /// folder in six months will not be the person who exported it.
        static func readme(for style: Style) -> String {
            """
            \(style.label) — \(style.columns)

            Generated by Origami Text from an Origami EPUB. This folder is
            everything needed to typeset the paper and nothing else:

              paper.tex    the paper, for ACM's acmart class
              refs.bib     the works it cites, as BibTeX
              images/      the figures, unmodified
              acmart.cls, ACM-Reference-Format.bst
                           ACM's current class and reference style,
                           fetched from CTAN by Origami Text so the
                           paper is set with the latest release whatever
                           TeX is installed. Not part of the upload:
                           ACM typesets with its own copy.

            To compile:

              \(recipe)

            That needs a TeX installation with acmart — TeX Live or MacTeX
            will do, and both include it. The four passes are not
            superstition: the first finds the citations, bibtex resolves
            them, and the last two settle the cross-references and the
            page numbers they move.

            The bibliography is set by ACM's own ACM-Reference-Format
            style, so the references will look as the publisher intends
            without being edited here.

            Editing paper.tex by hand is fine, but it is generated: a
            later export will overwrite it. Anything worth keeping belongs
            in the document this came from.
            """
        }
    }

    /// The usual places a TeX installation puts its binaries. A GUI
    /// application rarely inherits a PATH that includes any of them.
    private static let texCandidates = [
        "/Library/TeX/texbin/pdflatex",
        "/usr/local/texlive/bin/pdflatex",
        "/opt/homebrew/bin/pdflatex",
        "/usr/bin/pdflatex"
    ]

    /// What can be said about TeX on this machine. The three cases read
    /// very differently to a person, and conflating them produces the
    /// worst possible message: telling someone to install TeX when they
    /// already have it.
    ///
    /// Inside the App Sandbox a TeX installation is visible but not
    /// readable — `fileExists` says yes and `isExecutableFile` says no —
    /// so the distinction is not hypothetical. It is the normal case for
    /// a distributed build.
    enum TeX: Sendable {
        /// Reachable and runnable: the PDF can be produced here.
        case runnable(String)
        /// Installed, but behind the sandbox. The bundle is the answer,
        /// with the command to run by hand.
        case unreachable
        /// Not installed at all.
        case absent
    }

    static var tex: TeX {
        let fm = FileManager.default
        if let runnable = texCandidates.first(where: { fm.isExecutableFile(atPath: $0) }) {
            return .runnable(runnable)
        }
        if texCandidates.contains(where: { fm.fileExists(atPath: $0) }) {
            return .unreachable
        }
        return .absent
    }

    /// Whether the PDF can be produced here, rather than whether TeX
    /// exists somewhere on the machine: TeX runnable directly, or
    /// installed and reachable through the compile helper.
    static var isTeXAvailable: Bool {
        switch tex {
        case .runnable: return true
        case .unreachable:
            #if os(macOS)
            return isHelperInstalled
            #else
            return false
            #endif
        case .absent: return false
        }
    }

    #if os(macOS)
    // MARK: The compile helper — TeX from inside the sandbox

    /// The sandbox's one sanctioned way out: a script in the app's
    /// Application Scripts folder runs *outside* the sandbox through
    /// NSUserUnixTask. The app may not put it there itself — the person
    /// places it once, through a save panel aimed at that folder — and
    /// from then on the PDF is made in the same step as the bundle.
    static let helperName = "compile-acm-paper.sh"

    static var scriptsDirectory: URL? {
        try? FileManager.default.url(for: .applicationScriptsDirectory,
                                     in: .userDomainMask,
                                     appropriateFor: nil, create: true)
    }

    static var isHelperInstalled: Bool {
        guard let dir = scriptsDirectory else { return false }
        return FileManager.default.fileExists(
            atPath: dir.appendingPathComponent(helperName).path)
    }

    /// The helper's own version line: a helper saved before it learned to
    /// build acmart lacks it, and the sheet offers to replace it.
    static let helperMarker = "# origami-helper 2"

    /// Four passes, as `compile(in:)` runs them, with the usual TeX
    /// locations on PATH since a GUI app's PATH carries none of them.
    /// Given "acmart" as a second argument it instead builds acmart.cls
    /// from CTAN's source in that folder (docstrip, one `latex` run).
    static let helperScript = """
    #!/bin/sh
    # Installed by Origami Text. Compiles an exported ACM LaTeX bundle
    # (paper.tex, refs.bib) into paper.pdf. Runs outside the app's
    # sandbox, which is why it lives here. Safe to delete; the app will
    # offer to install it again.
    \(helperMarker)
    cd "$1" || exit 1
    PATH="/Library/TeX/texbin:/usr/local/texlive/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
    export PATH
    if [ "$2" = "acmart" ]; then
      latex -interaction=nonstopmode acmart.ins >/dev/null 2>&1
      test -f acmart.cls
      exit $?
    fi
    pdflatex -interaction=nonstopmode paper >/dev/null 2>&1
    bibtex paper >/dev/null 2>&1
    pdflatex -interaction=nonstopmode paper >/dev/null 2>&1
    pdflatex -interaction=nonstopmode paper >/dev/null 2>&1
    test -f paper.pdf
    """

    /// Places the helper: a save panel opened on the Application Scripts
    /// folder, which is what grants the write. Returns whether it landed.
    @MainActor
    static func installHelper() -> Bool {
        guard let dir = scriptsDirectory else { return false }
        let panel = NSSavePanel()
        panel.directoryURL = dir
        panel.nameFieldStringValue = helperName
        panel.message = "Save the compile helper here, so Reader can "
            + "make the PDF with your TeX installation. Keep the folder and "
            + "name as they are."
        panel.prompt = "Save"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try helperScript.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                                  ofItemAtPath: url.path)
        } catch {
            return false
        }
        return isHelperInstalled
    }

    /// Whether the saved helper is this version — able to build acmart.
    static var isHelperCurrent: Bool {
        guard let dir = scriptsDirectory,
              let script = try? String(contentsOf: dir.appendingPathComponent(helperName),
                                       encoding: .utf8)
        else { return false }
        return script.contains(helperMarker)
    }

    /// Builds acmart.cls from CTAN's acmart.dtx and acmart.ins in
    /// `folder` — docstrip, run by TeX directly or through the helper.
    static func buildACMartClass(in folder: URL) async -> Bool {
        let cls = folder.appendingPathComponent("acmart.cls")
        if case .runnable(let pdflatex) = tex {
            let latex = (pdflatex as NSString).deletingLastPathComponent + "/latex"
            return await Task.detached(priority: .userInitiated) { () -> Bool in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: latex)
                process.arguments = ["-interaction=nonstopmode", "acmart.ins"]
                process.currentDirectoryURL = folder
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch { return false }
                process.waitUntilExit()
                return FileManager.default.fileExists(atPath: cls.path)
            }.value
        }
        guard isHelperCurrent, let dir = scriptsDirectory,
              let task = try? NSUserUnixTask(url: dir.appendingPathComponent(helperName))
        else { return false }
        let ok: Bool = await withCheckedContinuation { continuation in
            task.execute(withArguments: [folder.path, "acmart"]) { error in
                continuation.resume(returning: error == nil)
            }
        }
        return ok && FileManager.default.fileExists(atPath: cls.path)
    }

    /// Runs the helper on a bundle folder; the PDF where it succeeded.
    static func compileWithHelper(in folder: URL) async -> URL? {
        guard let dir = scriptsDirectory,
              let task = try? NSUserUnixTask(
                url: dir.appendingPathComponent(helperName)) else { return nil }
        let ok: Bool = await withCheckedContinuation { continuation in
            task.execute(withArguments: [folder.path]) { error in
                continuation.resume(returning: error == nil)
            }
        }
        let pdf = folder.appendingPathComponent("paper.pdf")
        return ok && FileManager.default.fileExists(atPath: pdf.path) ? pdf : nil
    }

    /// The PDF by whichever route this machine allows.
    static func makePDF(in folder: URL) async -> URL? {
        if case .runnable = tex {
            return await Task.detached(priority: .userInitiated) {
                compile(in: folder)
            }.value
        }
        return await compileWithHelper(in: folder)
    }
    #endif

    /// Compiles a bundle in place, returning the PDF where TeX is
    /// reachable and nil where it is not.
    ///
    /// A sandboxed build cannot run a TeX installation it does not own,
    /// so this is a convenience rather than the deliverable: the bundle
    /// is what the export produces, and the README says how to build it
    /// by hand. The usual locations are searched because a TeX install
    /// is rarely on a GUI application's PATH.
    static func compile(in folder: URL) -> URL? {
        #if os(macOS)
        guard case .runnable(let latex) = tex else { return nil }
        let bin = (latex as NSString).deletingLastPathComponent
        let bibtex = "\(bin)/bibtex"

        func run(_ tool: String, _ arguments: [String]) -> Bool {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.currentDirectoryURL = folder
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return false }
            process.waitUntilExit()
            return true
        }

        // Four passes: find the citations, resolve them, then settle the
        // cross-references and the pages they moved.
        guard run(latex, ["-interaction=nonstopmode", "paper"]) else { return nil }
        _ = run(bibtex, ["paper"])
        _ = run(latex, ["-interaction=nonstopmode", "paper"])
        _ = run(latex, ["-interaction=nonstopmode", "paper"])

        let pdf = folder.appendingPathComponent("paper.pdf")
        return FileManager.default.fileExists(atPath: pdf.path) ? pdf : nil
        #else
        return nil
        #endif
    }

    static func bundle(for source: LiquidDoc, style: Style = .sigconf,
                       rights: Rights? = nil, event: Conference? = nil,
                       colophon: Bool = true) -> Bundle {
        let doc = colophon ? source : withoutColophon(source)
        var images: [String: Data] = [:]
        for asset in doc.assets {
            images[imageFileName(for: asset)] = asset.data
        }
        return Bundle(latex: latex(for: doc, style: style,
                                   rights: rights ?? Rights.stated(by: doc) ?? .ccBy,
                                   event: event, colophon: colophon),
                      bibtex: bibliography(for: doc),
                      images: images)
    }

    /// What may be done with the rendered paper — chosen in Origami Text
    /// when a paper is put into a publisher's format, because rights are
    /// the publisher's statement about an edition, not something the
    /// writing tool should decide. The cases are acmart's own
    /// `acmcopyrightmode` values that an author or small venue would
    /// plausibly pick; the government variants stay out of the chooser.
    enum Rights: String, Sendable, CaseIterable, Identifiable {
        case ccBy, ccBySA, ccByNC, ccByNCSA, ccByND, ccByNCND, rightsRetained, acmLicensed, acmCopyright, none

        var id: String { rawValue }

        var label: String {
            switch self {
            case .ccBy: "Creative Commons Attribution 4.0 (CC BY)"
            case .ccBySA: "CC BY-SA 4.0 (share alike)"
            case .ccByNC: "CC BY-NC 4.0 (non-commercial)"
            case .ccByNCSA: "CC BY-NC-SA 4.0 (non-commercial, share alike)"
            case .ccByND: "CC BY-ND 4.0 (no derivatives)"
            case .ccByNCND: "CC BY-NC-ND 4.0 (non-commercial, no derivatives)"
            case .rightsRetained: "Rights retained by the authors"
            case .acmLicensed: "Licensed to ACM (authors keep copyright)"
            case .acmCopyright: "Copyright transferred to ACM"
            case .none: "No rights statement"
            }
        }

        /// The value `\setcopyright` takes.
        var acmartMode: String {
            switch self {
            case .ccBy, .ccBySA, .ccByNC, .ccByNCSA, .ccByND, .ccByNCND: "cc"
            case .rightsRetained: "rightsretained"
            case .acmLicensed: "acmlicensed"
            case .acmCopyright: "acmcopyright"
            case .none: "none"
            }
        }

        /// The `\setcctype` argument for the Creative Commons cases.
        var ccType: String? {
            switch self {
            case .ccBy: "by"
            case .ccBySA: "by-sa"
            case .ccByNC: "by-nc"
            case .ccByNCSA: "by-nc-sa"
            case .ccByND: "by-nd"
            case .ccByNCND: "by-nc-nd"
            default: nil
            }
        }

        /// What the publication already says about itself, when it says
        /// anything recognisable — the chooser starts there, so a paper
        /// published under CC BY is rendered under CC BY unless someone
        /// deliberately changes it.
        static func stated(by doc: LiquidDoc) -> Rights? {
            let said = [doc.licenseURI, doc.license]
                .compactMap { $0?.lowercased() }
                .joined(separator: " ")
            guard !said.isEmpty else { return nil }
            // NC-ND and NC-SA first: each code contains NC's.
            if said.contains("by-nc-nd")
                || (said.contains("noncommercial") && said.contains("noderivatives")) {
                return .ccByNCND
            }
            if said.contains("by-nc-sa")
                || (said.contains("noncommercial") && said.contains("sharealike")) {
                return .ccByNCSA
            }
            if said.contains("by-nc") || said.contains("noncommercial") { return .ccByNC }
            if said.contains("by-nd") || said.contains("noderivatives") { return .ccByND }
            if said.contains("by-sa") || said.contains("sharealike") { return .ccBySA }
            if said.contains("creativecommons.org/licenses/by")
                || said.contains("creative commons attribution") { return .ccBy }
            if said.contains("licensed to acm") || said.contains("publication rights licensed") {
                return .acmLicensed
            }
            if said.contains("copyright held by the owner") || said.contains("rights retained") {
                return .rightsRetained
            }
            return nil
        }
    }

    /// acmart's own format names. All eleven that the class declares, so
    /// the list is the publisher's rather than ours — see the `format`
    /// choicekey in acmart.cls.
    ///
    /// Only `sigconf` is exercised end to end so far; the rest are
    /// declared because the class accepts them and a paper written once
    /// should be submittable anywhere. `supported` says which have been
    /// compiled and looked at, so the interface can be honest about the
    /// difference instead of offering eleven and meaning one.
    enum Style: String, Sendable, CaseIterable, Identifiable {
        case sigconf, sigplan, sigchi, siggraph, acmtog
        case acmsmall, acmlarge, manuscript
        case sigchiA = "sigchi-a"
        case acmengage, acmcp

        var id: String { rawValue }

        /// What a person choosing it would call it.
        var label: String {
            switch self {
            case .sigconf: "ACM conference proceedings"
            case .sigplan: "ACM SIGPLAN proceedings"
            case .sigchi: "ACM SIGCHI proceedings"
            case .siggraph: "ACM SIGGRAPH proceedings"
            case .acmtog: "ACM Transactions on Graphics"
            case .acmsmall: "ACM journal (small trim)"
            case .acmlarge: "ACM journal (large trim)"
            case .manuscript: "Manuscript, for submission and review"
            case .sigchiA: "SIGCHI extended abstract"
            case .acmengage: "ACM EngageCSEdu"
            case .acmcp: "ACM Computing Surveys article"
            }
        }

        /// Which formats acmart sets in two columns. Taken from the class
        /// itself: these are the ones whose `\@printtopmatter` emits the
        /// title block with `\twocolumn[...]`.
        var isTwoColumn: Bool {
            switch self {
            case .sigconf, .sigplan, .sigchi, .siggraph, .acmtog, .acmengage:
                true
            case .acmsmall, .acmlarge, .manuscript, .sigchiA, .acmcp:
                false
            }
        }

        var columns: String { isTwoColumn ? "two column" : "one column" }

        /// Verified by compiling and reading the result. The others are
        /// offered on the class's word rather than ours.
        var supported: Bool { self == .sigconf }

        /// A sentence for the chooser, so a person picks by what they are
        /// submitting to rather than by an acmart keyword.
        var note: String {
            switch self {
            case .sigconf: "The usual conference format — CHI, HT, CSCW and most others."
            case .sigplan: "PLDI, ICFP, OOPSLA and the other SIGPLAN venues."
            case .sigchi: "An older SIGCHI proceedings format; most CHI venues now use the conference format."
            case .siggraph: "SIGGRAPH and SIGGRAPH Asia proceedings."
            case .acmtog: "TOG, including the SIGGRAPH journal track."
            case .acmsmall: "Most ACM journals: TOCHI, TOIS, TODS and the like."
            case .acmlarge: "The larger journal trim, used by JACM among others."
            case .manuscript: "What a journal wants for review: one column, wide margins, line numbers available."
            case .sigchiA: "Extended abstracts, with a wide margin for notes and figures."
            case .acmengage: "The EngageCSEdu computing-education collection."
            case .acmcp: "Computing Surveys, whose articles carry a type — survey, review or tutorial."
            }
        }
    }

    // MARK: The document

    /// The ids of paragraphs that are notes rather than running text.
    /// The reader files endnotes into the body under a "Notes" heading,
    /// which is right for a screen and wrong for a printed page: on
    /// paper they become footnotes where they are referred to, so they
    /// must not also appear at the end.
    private static func noteIDs(in doc: LiquidDoc) -> Set<String> {
        var out: Set<String> = []
        var inNotes = false
        for paragraph in doc.body ?? [] {
            if let level = paragraph.heading {
                inNotes = level == 1 && paragraph.text
                    .trimmingCharacters(in: .whitespaces)
                    .caseInsensitiveCompare("Notes") == .orderedSame
                if inNotes { out.insert(paragraph.id) }
                continue
            }
            let bare = paragraph.id.components(separatedBy: "#").last ?? paragraph.id
            if inNotes || bare.hasPrefix("en-") || bare.hasPrefix("fn") {
                out.insert(paragraph.id)
            }
        }
        return out
    }

    static func latex(for source: LiquidDoc, style: Style = .sigconf,
                      rights: Rights = .ccBy, event: Conference? = nil,
                      colophon: Bool = false) -> String {
        let doc = withFrontMatterFromBody(source)
        var out: [String] = [
            "% Generated by Reader from \(doc.title).",
            "% Compile: \(Bundle.recipe)",
            "\\documentclass[\(style.rawValue)\(acmLanguageOptions(for: doc))]{acmart}",
            ""
        ]
        out.append(contentsOf: preamble(for: doc, rights: rights, event: event))
        out.append("\\begin{document}")
        out.append(contentsOf: frontMatter(for: doc))
        out.append("\\maketitle")
        out.append("")
        out.append(contentsOf: body(of: doc))
        // Figures float, and those TeX could not place yet were set after
        // the reference list, mixed in with it. The barrier sets every
        // figure still waiting before the references begin.
        out.append("")
        out.append("\\FloatBarrier")
        if !doc.references.isEmpty {
            out.append("")
            if doc.documentType == referenceListType { out.append("\\nocite{*}") }
            out.append("\\bibliographystyle{ACM-Reference-Format}")
            out.append("\\bibliography{refs}")
        }
        if colophon, !hasColophon(doc) {
            out.append(contentsOf: generatedColophon(for: doc))
        }
        out.append("")
        out.append("\\end{document}")
        return out.joined(separator: "\n") + "\n"
    }

    /// Characters a paper's text carries that pdfLaTeX's fonts have no
    /// slot for, mapped to what LaTeX sets them with. Shared by every
    /// class's preamble, acmart's included.
    private static let unicodeCharacterLines = [
        "\\usepackage{newunicodechar}",
        "\\newunicodechar{→}{\\ensuremath{\\rightarrow}}",
        "\\newunicodechar{←}{\\ensuremath{\\leftarrow}}",
        "\\newunicodechar{≈}{\\ensuremath{\\approx}}",
        "\\newunicodechar{≤}{\\ensuremath{\\leq}}",
        "\\newunicodechar{≥}{\\ensuremath{\\geq}}",
        "\\newunicodechar{×}{\\ensuremath{\\times}}",
        "\\newunicodechar{−}{\\ensuremath{-}}",
        "\\newunicodechar{•}{\\textbullet}",
    ]

    private static func preamble(for doc: LiquidDoc, rights: Rights,
                                 event given: Conference? = nil) -> [String] {
        var out: [String] = []
        // acmart loads hyperref, graphicx, booktabs and amsmath itself;
        // adding them again is how a template starts fighting its class.
        out.append("\\AtBeginDocument{%")
        out.append("  \\providecommand\\BibTeX{{Bib\\TeX}}}")
        // For \FloatBarrier before the references; acmart does not load it.
        out.append("\\usepackage{placeins}")
        // The characters pdfLaTeX has no glyph for — an ≈ in an abstract
        // was dropped from the page, with an error, without these.
        out.append(contentsOf: unicodeCharacterLines)
        out.append("")
        // A rule closing the title block, spanning the full text width so
        // it sits under *both* columns rather than inside one. acmart
        // builds the title, authors and teasers into \mktitle@bx and
        // emits it with \twocolumn[...], so the rule has to be appended
        // to that box before it is printed — patching \@maketitle does
        // nothing, because the class does not use it. This follows the
        // class's own idiom in \@mkteasers.
        let titleRule: [String] = [
            "\\makeatletter",
            "\\let\\origamiPrintTopMatter\\@printtopmatter",
            "\\renewcommand{\\@printtopmatter}{%",
            "  \\global\\setbox\\mktitle@bx=\\vbox{%",
            "    \\noindent\\unvbox\\mktitle@bx",
            "    \\par\\vspace{5pt}%",
            "    \\noindent\\rule{\\textwidth}{0.5pt}%",
            "    \\par}%",
            "  \\origamiPrintTopMatter}",
            "\\makeatother",
            ""
        ]
        out.append(contentsOf: titleRule)
        // The rights are the publisher's decision, made in Origami Text
        // at the moment of rendering (the Format sheet's Rights choice),
        // not written by the authoring tool. They drive \\setcopyright,
        // which is what puts the permission block on page one.
        out.append("\\setcopyright{\(rights.acmartMode)}")
        if let cc = rights.ccType {
            out.append("\\setcctype[4.0]{\(cc)}")
        }
        if rights != .none {
            out.append("\\copyrightyear{\(year(of: doc))}")
            out.append("\\acmYear{\(year(of: doc))}")
        }
        if let doi = doc.doi, !doi.isEmpty {
            out.append("\\acmDOI{\(escaped(doi))}")
        }
        if let isbn = doc.isbn ?? isbnFromLicence(doc), !isbn.isEmpty {
            out.append("\\acmISBN{\(escaped(isbn))}")
        }
        // An event stated in the export sheet wins; otherwise it is read
        // from the paper's own ACM Reference Format.
        if let event = given ?? conferenceFromReference(doc) {
            // The paper's own ACM Reference Format names the event in
            // full — "37th ACM Conference on Hypertext (HT ’26),
            // September 14–18, 2026, London, United Kingdom" — which is
            // exactly what acmart's four fields and its booktitle want.
            // Read from there, the running head, the rights block and
            // the reference line all match what ACM printed.
            out.append("\\acmConference[\(escaped(event.short))]{\(escaped(event.name))}"
                       + "{\(escaped(event.date))}{\(escaped(event.place))}")
            out.append("\\acmBooktitle{\(escaped(event.booktitle))}")
        } else if let venue = doc.publication, !venue.isEmpty {
            // acmart wants a short name, the full name, the date and the
            // place. We have the full name; the rest is left to the
            // class's defaults rather than invented.
            out.append("\\acmConference[\(escaped(shortVenue(venue)))]{\(escaped(venue))}{}{}")
        }
        if given != nil || conferenceFromReference(doc) != nil
            || !(doc.publication ?? "").isEmpty {
            out.append(contentsOf: eventJoinPatch)
        }
        out.append("")
        return out
    }

    /// acmart writes its running head, footer and rights-block venue as
    /// "short, date, place" with the commas in the class, so an event
    /// with no date or place printed "HUMAN Hypertext, ,". This joins
    /// only the parts that exist. The page styles are built at
    /// \begin{document}, so they are patched then and the style chosen
    /// again — fancyhdr copies a style's head when it is selected.
    private static let eventJoinPatch: [String] = [
        #"\makeatletter"#,
        #"\def\OT@event{\acmConference@shortname"#,
        #"  \ifx\acmConference@date\@empty\else, \acmConference@date\fi"#,
        #"  \ifx\acmConference@venue\@empty\else, \acmConference@venue\fi}"#,
        #"\def\OT@eventplace{\acmConference@shortname"#,
        #"  \ifx\acmConference@venue\@empty\else, \acmConference@venue\fi}"#,
        #"\def\OT@joinevent#1{\patchcmd#1{\acmConference@shortname, \acmConference@date, \acmConference@venue}{\OT@event}{\OT@joinevent#1}{}}"#,
        #"\patchcmd\maketitle{\acmConference@shortname, \acmConference@venue}{\OT@eventplace}{}{}"#,
        #"\AtBeginDocument{\OT@joinevent\ps@standardpagestyle\OT@joinevent\ps@firstpagestyle\pagestyle{standardpagestyle}}"#,
        #"\makeatother"#,
    ]

    /// The translations acmart can set beside the original (profile
    /// §5.5): each translated title and abstract whose language babel has
    /// under pdfLaTeX's fonts, and differs from the paper's own.
    private static func acmTranslations(of doc: LiquidDoc)
        -> [(babel: String, title: String?, abstract: String?)] {
        let own = doc.language.flatMap(LanguageTag.babelName)
        var out: [(babel: String, title: String?, abstract: String?)] = []
        for property in ["title", "abstract"] {
            for alternate in doc.forms[property]?.alternate ?? []
            where alternate.relation == "translation" {
                guard let babel = alternate.lang.flatMap(LanguageTag.babelName),
                      babel != own ?? "english" else { continue }
                let index = out.firstIndex { $0.babel == babel } ?? {
                    out.append((babel, nil, nil))
                    return out.count - 1
                }()
                if property == "title" { out[index].title = alternate.value }
                else { out[index].abstract = alternate.value }
            }
        }
        return out
    }

    /// acmart's `language=` options: the translations' languages, then
    /// the paper's own last — babel takes the last as the main language,
    /// which sets the "Abstract" and "Keywords" headings. Nothing for an
    /// English paper without translations, as before.
    private static func acmLanguageOptions(for doc: LiquidDoc) -> String {
        let own = doc.language.flatMap(LanguageTag.babelName) ?? "english"
        let translations = acmTranslations(of: doc).map(\.babel)
        guard !translations.isEmpty || own != "english" else { return "" }
        return (translations + [own]).map { ",language=\($0)" }.joined()
    }

    private static func frontMatter(for doc: LiquidDoc) -> [String] {
        // acmart sets the title again in the running head beside the
        // venue; a long one ran into it. The head takes a short title
        // (\title[short]{full}) — the page itself keeps the whole title.
        let short = runningTitle(doc.title)
        var out: [String] = [short.map { "\\title[\(inline($0, in: doc))]{\(inline(doc.title, in: doc))}" }
            ?? "\\title{\(inline(doc.title, in: doc))}"]
        if let subtitle = doc.subtitle, !subtitle.isEmpty {
            out.append("\\subtitle{\(inline(subtitle, in: doc))}")
        }
        let translations = acmTranslations(of: doc)
        for translation in translations {
            if let title = translation.title {
                out.append("\\translatedtitle{\(translation.babel)}{\(inline(title, in: doc))}")
            }
        }
        out.append("")
        for author in authorLines(of: doc) {
            out.append(contentsOf: author)
            out.append("")
        }
        if let abstract = doc.abstract, !abstract.isEmpty {
            out.append("\\begin{abstract}")
            out.append(inline(abstract, in: doc))
            out.append("\\end{abstract}")
            out.append("")
        }
        for translation in translations {
            if let abstract = translation.abstract {
                out.append("\\begin{translatedabstract}{\(translation.babel)}")
                out.append(inline(abstract, in: doc))
                out.append("\\end{translatedabstract}")
                out.append("")
            }
        }
        for concept in doc.ccsConcepts where !concept.isEmpty {
            // acmart spells a concept path with a literal ~; the document
            // spells it with an arrow, which is what a person reads. Each
            // segment is escaped, the separator is not — escaping the
            // whole path would turn the separator into
            // \textasciitilde{} and acmart would see one long segment.
            let path = concept
                .replacingOccurrences(of: "•", with: "")
                .replacingOccurrences(of: "→", with: "\u{1}")
                .split(separator: "\u{1}")
                .map { escaped($0.trimmingCharacters(in: .whitespaces)) }
                .joined(separator: "~")
            guard !path.isEmpty else { continue }
            out.append("\\ccsdesc[500]{\(path)}")
        }
        if !doc.keywords.isEmpty {
            out.append("\\keywords{\(doc.keywords.map(escaped).joined(separator: ", "))}")
        }
        out.append("")
        return out
    }

    /// One `\author` block per person. Affiliation, email and ORCID come
    /// from the structured author list where the document has one, and
    /// from the legacy name-keyed dictionaries where it does not.
    private static func authorLines(of doc: LiquidDoc) -> [[String]] {
        let names = doc.authors.isEmpty
            ? doc.displayAuthor
                .components(separatedBy: CharacterSet(charactersIn: ","))
                .flatMap { $0.components(separatedBy: " and ") }
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            : doc.authors
        return names.map { name -> [String] in
            var block = ["\\author{\(escaped(name))}"]
            if let orcid = doc.authorORCIDs[name], !orcid.isEmpty {
                block.append("\\orcid{\(escaped(orcid))}")
            }
            // ACM's own proceedings print the email under the name,
            // above the affiliation.
            if let email = doc.authorEmails[name], !email.isEmpty {
                block.append("\\email{\(escaped(email))}")
            }
            let affiliation = doc.authorAffiliations[name]
                ?? (doc.authors.count == 1 ? doc.affiliations.first : nil)
            if let affiliation, !affiliation.isEmpty {
                block.append(contentsOf: affiliationLines(affiliation))
            }
            return block
        }
    }

    /// An affiliation line as acmart wants it. The class **requires** a
    /// country and errors without one, which is not a formality: it is
    /// how ACM builds the author index.
    ///
    /// Real affiliation lines are written "University of Southampton,
    /// Southampton, UK" — institution, city, country — so they are read
    /// from the end, which is the only part whose position is reliable.
    /// Where the line names no country the field is left empty on
    /// purpose, so acmart says so rather than us inventing a country the
    /// document never claimed.
    static func affiliationLines(_ affiliation: String) -> [String] {
        let parts = affiliation
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var institution = affiliation
        var city: String?
        var country: String?
        switch parts.count {
        case 0, 1:
            break
        case 2:
            institution = parts[0]
            country = parts[1]
        default:
            institution = parts[0..<(parts.count - 2)].joined(separator: ", ")
            city = parts[parts.count - 2]
            country = parts[parts.count - 1]
        }
        var out = ["\\affiliation{%", "  \\institution{\(escaped(institution))}"]
        if let city { out.append("  \\city{\(escaped(city))}") }
        out.append("  \\country{\(escaped(country ?? ""))}")
        out.append("}")
        return out
    }

    // MARK: The body

    private static func body(of doc: LiquidDoc) -> [String] {
        var out: [String] = []
        var listOpen: String?
        let notes = noteIDs(in: doc)

        func closeList() {
            if let listOpen { out.append("\\end{\(listOpen)}") }
            listOpen = nil
        }

        // The first heading sets the section level — not the lowest
        // number anywhere, since an appended colophon may be an h1 below
        // a paper whose sections are h2s.
        let levelOffset = ((doc.body ?? [])
            .first { $0.heading != nil && !$0.isPart && !isFrontMatter($0, in: doc) }?
            .heading ?? 1) - 1
        var acksOpen = false
        func closeAcks() {
            if acksOpen { out.append("\\end{acks}") }
            acksOpen = false
        }

        // Paragraphs already set as part of a figure's caption.
        var captioned: Set<String> = []
        let paragraphs = doc.body ?? []
        // "Table 3: Results for…" set as a paragraph beside its table: the
        // table's own caption, by the table paragraph's id.
        var tableCaptions: [String: (text: String, id: String)] = [:]
        for (index, paragraph) in paragraphs.enumerated() where paragraph.tableID != nil {
            let before = index > 0 ? paragraphs[index - 1] : nil
            let after = index + 1 < paragraphs.count ? paragraphs[index + 1] : nil
            // Above the table first, as ACM sets it; below when not.
            for neighbour in [before, after].compactMap({ $0 })
            where tableCaption(in: neighbour.text) != nil
                && !captioned.contains(neighbour.id) && neighbour.tableID == nil {
                tableCaptions[paragraph.id] = (tableCaption(in: neighbour.text) ?? "", neighbour.id)
                captioned.insert(neighbour.id)
                break
            }
        }

        for (index, paragraph) in paragraphs.enumerated() {
            if captioned.contains(paragraph.id) { continue }
            let text = paragraph.text.trimmingCharacters(in: .whitespacesAndNewlines)

            // The abstract, the CCS line, the keywords and the ACM
            // reference are front matter, and acmart sets them itself.
            // Left in the body they would print twice.
            if isFrontMatter(paragraph, in: doc) { continue }
            if notes.contains(paragraph.id) { continue }

            if let level = paragraph.heading {
                closeList()
                closeAcks()
                // A heading converted from a printed paper keeps its
                // printed number ("2.1 Background"); acmart numbers
                // sections itself, so the number would print twice.
                let title = text.replacingOccurrences(
                    of: #"^\d+(\.\d+)*\.?\s+"#, with: "", options: .regularExpression)
                // ACM sets acknowledgments unnumbered, in its own
                // environment, which also keeps them out of anonymised
                // review copies.
                if ["acknowledgments", "acknowledgements", "acknowledgment",
                    "acknowledgement"].contains(title.lowercased()) {
                    out.append("")
                    out.append("\\begin{acks}")
                    acksOpen = true
                    continue
                }
                // The paper's highest heading level is its section level,
                // whatever number it wears: Author's EPUBs start sections
                // at h2 (h1 is the title), converted papers at level 1.
                // A Part (11 Dec 2026) is \part.
                let command = paragraph.isPart ? "part" : ["section", "section", "subsection", "subsubsection"][
                    min(max(level - levelOffset, 1), 3)]
                out.append("")
                out.append("\\\(command){\(inline(title, in: doc))}")
                out.append("\\label{\(label(for: paragraph.id))}")
                continue
            }

            if let identifier = paragraph.tableID,
               let table = doc.tables.first(where: { $0.identifier == identifier }) {
                closeList()
                out.append(contentsOf: tableLines(table, id: paragraph.id, in: doc,
                                                  caption: tableCaptions[paragraph.id]))
                continue
            }

            // The citations set under a figure name its source. A figure
            // floats in LaTeX and the paragraphs after it do not, so left
            // as body text they printed as lone "[2] [2]" pages away from
            // the image they belong to. They travel in its caption instead.
            // Pictures sharing one caption (the Word template's figure of
            // three images, the caption on the last): one figure, the
            // pictures side by side under the caption. Set apart, the
            // uncaptioned ones were figures LaTeX could not number, and a
            // "see Figure 1" aimed at the first printed "Figure 1 ??".
            if let group = figureGroup(startingAt: index, in: paragraphs, doc: doc) {
                closeList()
                let last = group[group.count - 1]
                let sources = figureSourceParagraphs(
                    after: paragraphs.firstIndex { $0.id == last.id } ?? index, in: paragraphs)
                out.append(contentsOf: groupedFigureLines(group, in: doc, citing: sources.keys))
                captioned.formUnion(group.map(\.id))
                captioned.formUnion(sources.ids)
                continue
            }
            let sources = figureSourceParagraphs(after: index, in: paragraphs)
            if let figure = figureLines(paragraph, in: doc,
                                        citing: sources.keys) {
                closeList()
                out.append(contentsOf: figure)
                captioned.formUnion(sources.ids)
                continue
            }

            if let code = OrigamiReading.fencedCode(in: text) {
                closeList()
                out.append("\\begin{verbatim}")
                out.append(code)
                out.append("\\end{verbatim}")
                continue
            }

            // A display equation: the TeX itself where the converter can
            // set it (so it uses nothing a paper's preamble would have to
            // define), its readable words otherwise.
            if let tex = OrigamiMath.displayTeX(in: text) {
                closeList()
                out.append("")
                if TeXMathML.mathML(for: tex, display: true) != nil {
                    out.append("\\[")
                    out.append(tex)
                    out.append("\\]")
                } else {
                    out.append(inline(OrigamiMath.readableTeX(tex), in: doc))
                }
                continue
            }

            // "• item" and "1. item" are the format's list conventions. A
            // paragraph may hold several lines — Author writes a list as
            // one paragraph, an item per line — so each line is read on
            // its own: prose stays prose, items become the list.
            let lines = text.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let segments = lines.contains(where: { listItem(in: $0) != nil }) ? lines : [text]
            for segment in segments {
                if let (kind, item) = listItem(in: segment) {
                    if listOpen != kind {
                        closeList()
                        out.append("\\begin{\(kind)}")
                        listOpen = kind
                    }
                    out.append("  \\item \(inline(item, in: doc))")
                    continue
                }
                closeList()
                guard !segment.isEmpty else { continue }
                out.append("")
                out.append(inline(segment, in: doc))
            }
        }
        closeList()
        closeAcks()
        return out
    }

    /// Whether this paragraph is front matter acmart will set itself.
    private static func isFrontMatter(_ paragraph: LiquidDoc.Paragraph,
                                      in doc: LiquidDoc) -> Bool {
        let text = paragraph.text.trimmingCharacters(in: .whitespaces)
        // The abstract may be several paragraphs, gathered from the body.
        if let abstract = doc.abstract, !abstract.isEmpty, !text.isEmpty,
           paragraph.heading == nil, abstract.contains(text) { return true }
        if let reference = doc.acmReference, !reference.isEmpty,
           text.contains(reference.prefix(40)) { return true }
        for marker in ["CCS Concepts:", "**CCS Concepts:**", "Keywords:", "**Keywords:**"]
        where text.hasPrefix(marker) { return true }
        if paragraph.heading != nil,
           text.caseInsensitiveCompare("Abstract") == .orderedSame { return true }
        return false
    }

    private static func listItem(in text: String) -> (kind: String, item: String)? {
        // "• " is the format's bullet; "- " and "* " are Markdown's, and
        // what the Word, OpenDocument and HTML readers write.
        for bullet in ["• ", "- ", "* "] where text.hasPrefix(bullet) {
            return ("itemize", String(text.dropFirst(bullet.count)))
        }
        guard let match = text.range(of: #"^\d+\.\s"#, options: .regularExpression)
        else { return nil }
        return ("enumerate", String(text[match.upperBound...]))
    }

    /// The paragraphs straight after a figure that hold nothing but
    /// citations — Author's way of naming an image's source — and the
    /// keys they cite, each once, in order. Emphasis and punctuation
    /// around the tokens do not count as words; any other text ends the
    /// run, so a sentence that cites is never pulled into a caption.
    private static func figureSourceParagraphs(
        after index: Int, in paragraphs: [LiquidDoc.Paragraph]
    ) -> (ids: [String], keys: [String]) {
        var ids: [String] = []
        var keys: [String] = []
        for paragraph in paragraphs.dropFirst(index + 1) {
            guard paragraph.heading == nil, paragraph.tableID == nil else { break }
            let text = paragraph.text
            let tokens = text.matches(of: /\[cite:([^\]]+)\]/).map { String($0.1) }
            guard !tokens.isEmpty else { break }
            let rest = text.replacing(/\[cites?:[^\]]+\]/, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines
                    .union(.punctuationCharacters).union(.symbols))
            guard rest.isEmpty else { break }
            ids.append(paragraph.id)
            for key in tokens where !keys.contains(key) { keys.append(key) }
        }
        return (ids, keys)
    }

    private static func figureLines(_ paragraph: LiquidDoc.Paragraph,
                                    in doc: LiquidDoc,
                                    citing sources: [String] = []) -> [String]? {
        // ![caption](asset:id) — the format's figure marker. A 3D model's
        // poster is what a printed page can show, so a model figure
        // prints its poster and says where the model is.
        guard let match = paragraph.text.range(
            of: #"!\[([^\]]*)\]\((asset|model):([^)?]+)"#, options: .regularExpression)
        else { return nil }
        let marker = String(paragraph.text[match])
        let caption = marker
            .components(separatedBy: "](").first?
            .replacingOccurrences(of: "![", with: "") ?? ""
        let reference = marker.components(separatedBy: ":").last ?? ""
        guard let asset = doc.assets.first(where: {
            $0.id == reference || imageFileName(for: $0).contains(reference)
        }) else { return nil }

        let cites = sources.isEmpty ? "" : "\\cite{\(sources.joined(separator: ","))}"
        let words = withoutFigureLabel(caption)
        let printed = [words.isEmpty ? "" : inline(words, in: doc), cites]
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        return ["",
                "\\begin{figure}[htbp]",
                "  \\centering",
                "  \\includegraphics[width=\\columnwidth]{images/\(imageFileName(for: asset))}",
                printed.isEmpty ? "" : "  \\caption{\(printed)}",
                "  \\Description{\(inline(caption.isEmpty ? "Figure" : caption, in: doc))}",
                "  \\label{\(label(for: paragraph.id))}",
                "\\end{figure}"].filter { !$0.isEmpty || $0 == "" }
    }

    /// The running head's title when the paper's own is too long for it
    /// (about 110 characters fit beside the venue in sigconf): the part
    /// before the colon, as authors shorten a title, else the title cut at
    /// a word with an ellipsis. Nil when the title fits as it is.
    static func runningTitle(_ title: String) -> String? {
        let limit = 100
        let whole = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard whole.count > limit else { return nil }
        let quotes = CharacterSet(charactersIn: "\"“”‘’' ")
        if let colon = whole.firstIndex(of: ":") {
            let head = whole[..<colon].trimmingCharacters(in: quotes)
            if (12...limit).contains(head.count) { return head }
        }
        var cut = ""
        for word in whole.split(separator: " ") {
            let next = cut.isEmpty ? String(word) : cut + " " + word
            if next.count > limit - 2 { break }
            cut = next
        }
        return cut.trimmingCharacters(in: CharacterSet(charactersIn: ",;:—– ")) + "…"
    }

    /// A table's printed caption — "Table 3: Results for…", bold or not —
    /// as its words alone; nil when the paragraph is not one. acmart
    /// numbers tables itself, so "Table 3:" would print twice.
    static func tableCaption(in text: String) -> String? {
        var line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Bold runs around the whole line or around the label alone.
        line = line.replacingOccurrences(of: #"^\*\*(Table\s+[\dIVXivx]+[.:])\*\*"#,
                                         with: "$1", options: .regularExpression)
        if line.hasPrefix("**"), line.hasSuffix("**"), line.count > 4 {
            line = String(line.dropFirst(2).dropLast(2))
        }
        guard let label = line.range(of: #"^Table\s+[\dIVXivx]+\s*[.:]\s*"#,
                                     options: .regularExpression) else { return nil }
        let words = line[label.upperBound...].trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? nil : words
    }

    /// A caption without its printed label — "Figure 1: Examples…" reads
    /// "Examples…" — since acmart numbers figures itself and would print
    /// "Figure 1: Figure 1: …".
    static func withoutFigureLabel(_ caption: String) -> String {
        caption.replacingOccurrences(
            of: #"^\s*(\*\*)?(Figure|Fig\.)\s*[\dIVXivx]+\s*[.:](\*\*)?\s*"#,
            with: "", options: .regularExpression)
    }

    /// The figure paragraph's caption and its asset, when it is one the
    /// rendering can print.
    private static func figureParts(_ paragraph: LiquidDoc.Paragraph,
                                    in doc: LiquidDoc) -> (caption: String, asset: LiquidDoc.Asset)? {
        guard let match = paragraph.text.range(
            of: #"!\[([^\]]*)\]\((asset|model):([^)?]+)"#, options: .regularExpression)
        else { return nil }
        let marker = String(paragraph.text[match])
        let caption = marker.components(separatedBy: "](").first?
            .replacingOccurrences(of: "![", with: "") ?? ""
        let reference = marker.components(separatedBy: ":").last ?? ""
        guard let asset = doc.assets.first(where: {
            $0.id == reference || imageFileName(for: $0).contains(reference)
        }) else { return nil }
        return (caption, asset)
    }

    /// Consecutive uncaptioned pictures ending in a captioned one — one
    /// figure in print. Nil for a lone picture (figureLines sets it).
    private static func figureGroup(startingAt index: Int, in paragraphs: [LiquidDoc.Paragraph],
                                    doc: LiquidDoc) -> [LiquidDoc.Paragraph]? {
        guard let first = figureParts(paragraphs[index], in: doc),
              first.caption.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        var group = [paragraphs[index]]
        var next = index + 1
        while next < paragraphs.count, let parts = figureParts(paragraphs[next], in: doc) {
            group.append(paragraphs[next])
            if !parts.caption.trimmingCharacters(in: .whitespaces).isEmpty { break }
            next += 1
        }
        return group.count > 1 ? group : nil
    }

    /// One figure holding several pictures: side by side, two to a row
    /// past three, under the group's one caption — every member's label
    /// answering, so a reference aimed at any of them resolves.
    private static func groupedFigureLines(_ group: [LiquidDoc.Paragraph], in doc: LiquidDoc,
                                           citing sources: [String]) -> [String] {
        let parts = group.compactMap { figureParts($0, in: doc) }
        let caption = parts.last?.caption ?? ""
        let perRow = parts.count <= 3 ? parts.count : 2
        let width = String(format: "%.2f", 0.98 / Double(perRow) - 0.01)
        var out = ["", "\\begin{figure}[htbp]", "  \\centering"]
        for (index, part) in parts.enumerated() {
            out.append("  \\includegraphics[width=\(width)\\columnwidth]{images/\(imageFileName(for: part.asset))}"
                       + ((index + 1) % perRow == 0 || index == parts.count - 1 ? "" : "\\hfill"))
            if (index + 1) % perRow == 0, index < parts.count - 1 { out.append("  \\par\\medskip") }
        }
        let cites = sources.isEmpty ? "" : "\\cite{\(sources.joined(separator: ","))}"
        let words = withoutFigureLabel(caption)
        let printed = [words.isEmpty ? "" : inline(words, in: doc), cites]
            .filter { !$0.isEmpty }.joined(separator: " ")
        if !printed.isEmpty { out.append("  \\caption{\(printed)}") }
        out.append("  \\Description{\(inline(caption.isEmpty ? "Figure" : caption, in: doc))}")
        for member in group { out.append("  \\label{\(label(for: member.id))}") }
        out.append("\\end{figure}")
        return out
    }

    private static func tableLines(_ table: LiquidDoc.Table, id: String,
                                   in doc: LiquidDoc,
                                   caption: (text: String, id: String)? = nil) -> [String] {
        let columns = String(repeating: "l", count: max(table.columnCount, 1))
        // The grid is set in a box and measured: wider than the column
        // (eleven columns of three-decimal figures, say), it is scaled
        // down to the column; narrower, it stands at its own size. Only
        // graphicx's \resizebox — no package beyond what every class here
        // already loads — so a table can never run into the margin.
        var out = ["",
                   "\\begin{table}[htbp]"]
        // ACM sets a table's caption above it — and its label there, so a
        // "see Table 3" written against the caption still resolves.
        if let caption {
            out.append("  \\caption{\(inline(caption.text, in: doc))}")
            out.append("  \\label{\(label(for: caption.id))}")
        }
        out += ["  \\centering",
                   "  \\sbox0{%",
                   "  \\begin{tabular}{\(columns)}",
                   "    \\toprule"]
        for (index, row) in table.cells.enumerated() {
            // A spanning cell is one \multicolumn, centred over the
            // columns it heads; the cells it covers are not set.
            var parts: [String] = []
            var covered = 0
            for cell in row {
                if covered > 0 { covered -= 1; continue }
                let span = max(cell.columnSpan ?? 1, 1)
                covered = span - 1
                parts.append(span > 1 ? "\\multicolumn{\(span)}{c}{\(escaped(cell.value))}"
                                      : escaped(cell.value))
            }
            let cells = parts.joined(separator: " & ")
            out.append("    \(cells) \\\\")
            if index == 0 { out.append("    \\midrule") }
        }
        out.append("    \\bottomrule")
        out.append("  \\end{tabular}}%")
        out.append("  \\ifdim\\wd0>\\columnwidth\\resizebox{\\columnwidth}{!}{\\usebox0}\\else\\usebox0\\fi")
        out.append("  \\label{\(label(for: id))}")
        out.append("\\end{table}")
        return out
    }

    // MARK: Inline

    /// The format's inline conventions as LaTeX. Citations become
    /// `\cite`, so the reference list is set by ACM's own style rather
    /// than by the text the document happens to carry.
    static func inline(_ text: String, in doc: LiquidDoc) -> String {
        // Inline TeX the converter can set is LaTeX already: held out of
        // the escaping, restored as written. TeX it declines (a paper's
        // own macros) prints escaped, as it always did, so it cannot stop
        // the document compiling.
        var source = text
        var mathSpans: [String] = []
        let accepted = OrigamiMath.inlineMath(in: text)
            .filter { TeXMathML.mathML(for: $0.tex, display: false) != nil }
        for (offset, span) in accepted.enumerated().reversed() {
            source.replaceSubrange(span.range, with: "\u{E000}\(offset)\u{E001}")
        }
        mathSpans = accepted.map { "$\($0.tex)$" }
        var out = escaped(source)

        // [cite:key] → \cite{key}. The escaper has turned nothing in a
        // key into anything else, since keys are UUIDs or slugs.
        out = replacing(#"\[cite:([^\]]+)\]"#, in: out) { "\\cite{\($0[0])}" }
        // A typed address citation has no BibTeX key to cite, so it
        // prints as what the author wrote.
        out = replacing(#"\[cites:([^\]]+)\]"#, in: out) { _ in "" }
        // [note:id] → \footnote{…}, the note's own words inlined. A
        // printed page has no pop-up to open.
        out = replacing(#"\[i?note:([^\]]+)\]"#, in: out) { groups in
            let id = groups[0]
            let note = (doc.body ?? []).first {
                $0.id == id || $0.id.hasSuffix("#" + id) || $0.id.hasSuffix("-" + id)
            }
            guard let note else { return "" }
            // A reader's note begins with its own number and a link back
            // to where it was called ("[1.](origami-jump:p19) …"). On
            // paper the footnote mark is that link, so both go.
            let words = note.text
                .replacingOccurrences(of: #"^\s*\[\d+\.?\]\(origami-jump:[^)]*\)\s*"#,
                                      with: "", options: .regularExpression)
                .replacingOccurrences(of: #"^\s*\d+\.\s+"#, with: "",
                                      options: .regularExpression)
            return "\\footnote{\(inline(words, in: doc))}"
        }
        // [text](origami-jump:target) → a cross-reference where the
        // target is a labelled element, and the words alone otherwise.
        out = replacing(#"\[([^\]]*)\]\(origami-jump:([^)]+)\)"#, in: out) { groups in
            // Only headings, figures and tables carry a \label. A jump
            // to anything else — a glossary term, a plain paragraph —
            // prints its words alone, or LaTeX prints "??".
            let target = groups[1]
            let labelled = (doc.body ?? []).contains { paragraph in
                (paragraph.id == target || paragraph.id.hasSuffix("#" + target))
                    && (paragraph.heading != nil || paragraph.tableID != nil
                        || paragraph.text.range(of: #"!\[[^\]]*\]\((asset|model):"#,
                                                options: .regularExpression) != nil)
            }
            guard labelled else { return groups[0] }
            // Words that are only the number: the number alone, LaTeX's.
            if groups[0].range(of: #"^\s*[\dIVXivx]+(\.\d+)*\s*$"#,
                               options: .regularExpression) != nil {
                return "\\ref{\(label(for: target))}"
            }
            // "Figure 1", "Table 3", "Section 2.1": LaTeX numbers the
            // target, so the printed number gives way to \ref — "Figure 1
            // 1" otherwise.
            if let number = groups[0].range(of: #"\s*[\dIVXivx]+(\.\d+)*\s*$"#,
                                            options: .regularExpression),
               number.lowerBound > groups[0].startIndex {
                let words = groups[0][..<number.lowerBound]
                return "\(words)~\\ref{\(label(for: target))}"
            }
            return "\(groups[0])~\\ref{\(label(for: target))}"
        }
        out = replacing(#"\[([^\]]*)\]\((https?://[^)]+)\)"#, in: out) { groups in
            "\\href{\(groups[1])}{\(groups[0])}"
        }
        // The remaining markers are the emphasis conventions.
        // ==Marked== has no core-LaTeX form; its words print as they are.
        out = replacing(#"==(?=\S)([^=\n]+?)(?<=\S)=="#, in: out) { $0[0] }
        out = replacing(#"\*\*([^*]+)\*\*"#, in: out) { "\\textbf{\($0[0])}" }
        out = replacing(#"(?<![\*\w])\*([^*]+)\*(?!\w)"#, in: out) { "\\emph{\($0[0])}" }
        out = replacing("`([^`]+)`", in: out) { "\\texttt{\($0[0])}" }
        for (offset, math) in mathSpans.enumerated() {
            out = out.replacingOccurrences(of: "\u{E000}\(offset)\u{E001}", with: math)
        }
        return out
    }

    private static func replacing(_ pattern: String, in text: String,
                                  _ body: ([String]) -> String) -> String {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return text }
        var out = text
        let whole = out as NSString
        for match in expression.matches(
            in: out, range: NSRange(location: 0, length: whole.length)).reversed() {
            var groups: [String] = []
            for index in 1..<match.numberOfRanges where match.range(at: index).location != NSNotFound {
                groups.append(whole.substring(with: match.range(at: index)))
            }
            out = (out as NSString).replacingCharacters(in: match.range, with: body(groups))
        }
        return out
    }

    /// LaTeX's ten special characters. Missed escaping is the single
    /// most common way a generated document fails to compile, so this
    /// runs over every piece of text that is not already LaTeX.
    static func escaped(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "\\": out += "\\textbackslash{}"
            case "{": out += "\\{"
            case "}": out += "\\}"
            case "$": out += "\\$"
            case "&": out += "\\&"
            case "#": out += "\\#"
            case "^": out += "\\textasciicircum{}"
            case "_": out += "\\_"
            case "~": out += "\\textasciitilde{}"
            case "%": out += "\\%"
            default: out.append(character)
            }
        }
        return out
    }

    // MARK: The bibliography

    /// Every cited work as BibTeX. The document already carries each
    /// record verbatim, so this is a copy with the keys made safe for
    /// LaTeX rather than a reformatting.
    static func bibliography(for doc: LiquidDoc) -> String {
        doc.references
            .map { reference in
                var record = reference.bibtex.trimmingCharacters(in: .whitespacesAndNewlines)
                if record.isEmpty {
                    record = "@misc{\(reference.id),\n  title = {\(reference.citedAs ?? reference.id)}\n}"
                }
                return bibtexDialect(record)
            }
            .joined(separator: "\n\n") + "\n"
    }

    /// A record in BibTeX's own field names, for ACM-Reference-Format.bst,
    /// which reads `journal`, `address` and `year` and silently ignores
    /// biblatex's `journaltitle`, `location` and `date` — so a journal
    /// article's journal went missing from the printed references. The
    /// stored record stays as written; only the bundle's copy speaks
    /// BibTeX, and a field the record already has is never doubled.
    static func bibtexDialect(_ record: String) -> String {
        func has(_ field: String) -> Bool {
            record.range(of: #"(?i)[,\n]\s*"# + field + #"\s*="#,
                         options: .regularExpression) != nil
        }
        var out = record
        for (biblatex, bibtex) in [("journaltitle", "journal"), ("location", "address")]
        where has(biblatex) && !has(bibtex) {
            out = out.replacingOccurrences(
                of: #"(?i)([,\n]\s*)"# + biblatex + #"(\s*=)"#,
                with: "$1" + bibtex + "$2", options: .regularExpression)
        }
        // A biblatex date carries the year BibTeX wants in its own field.
        if !has("year"),
           let match = out.range(of: #"(?i)[,\n]\s*date\s*=\s*[{"]?\s*(\d{4})"#,
                                 options: .regularExpression),
           let yearRange = out[match].range(of: #"\d{4}"#, options: .regularExpression),
           let close = out.lastIndex(of: "}") {
            let year = String(out[match][yearRange])
            let head = out[..<close].trimmingCharacters(in: .whitespacesAndNewlines)
            out = head + (head.hasSuffix(",") ? "" : ",") + "\n  year = {\(year)}\n}"
        }
        return out
    }

    // MARK: Odds and ends

    /// The image's file name in the bundle: the asset id made name-safe,
    /// with the extension of the image itself. An EPUB asset's id is an
    /// address (`content/paper.html#img1`), so a dot in the id is no
    /// extension — taken for one, the file went out as `….html-img1` and
    /// graphicx refused every figure ("Unknown graphics extension").
    private static func imageFileName(for asset: LiquidDoc.Asset) -> String {
        let stem = asset.id.replacingOccurrences(
            of: "[^A-Za-z0-9_-]", with: "-", options: .regularExpression)
        let named = (asset.filename as NSString).pathExtension.lowercased()
        let ext: String
        if !named.isEmpty {
            ext = named == "jpeg" ? "jpg" : named
        } else {
            switch asset.mediaType.lowercased() {
            case "image/jpeg", "image/jpg": ext = "jpg"
            case "application/pdf": ext = "pdf"
            default: ext = "png"
            }
        }
        return "\(stem).\(ext)"
    }

    /// A LaTeX label from an element address: `\label` and `\ref` accept
    /// far less than an address contains.
    static func label(for id: String) -> String {
        "ot:" + id.replacingOccurrences(
            of: "[^A-Za-z0-9]", with: "-", options: .regularExpression)
    }

    private static func year(of doc: LiquidDoc) -> String {
        Calendar.current.component(.year, from: doc.listedDate).description
    }

    private static func shortVenue(_ venue: String) -> String {
        // "37th ACM Conference on Hypertext and Social Media" → "HT". A
        // venue that states its own short name in brackets keeps it.
        if let open = venue.firstIndex(of: "("), let close = venue.firstIndex(of: ")"),
           open < close {
            return String(venue[venue.index(after: open)..<close])
        }
        let words = venue.split(separator: " ").filter { $0.first?.isUppercase == true }
        return words.count >= 2 ? words.prefix(2).joined(separator: " ") : venue
    }

    /// A paper converted from a printed proceedings carries its abstract,
    /// CCS concepts and keywords as body paragraphs — an "Abstract"
    /// heading, then "**CCS Concepts:** …" and "**Keywords:** …" — rather
    /// than as metadata. acmart sets all three itself, so where the
    /// metadata is empty they are read from the body; `isFrontMatter`
    /// then keeps them from printing twice.
    static func withFrontMatterFromBody(_ source: LiquidDoc) -> LiquidDoc {
        var doc = source
        let body = doc.body ?? []
        func strip(_ text: String, _ marker: String) -> String? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            for form in ["**\(marker):**", "\(marker):"] where trimmed.hasPrefix(form) {
                return String(trimmed.dropFirst(form.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return nil
        }
        func isMarker(_ text: String) -> Bool {
            ["CCS Concepts", "Keywords", "ACM Reference Format"].contains { strip(text, $0) != nil }
        }
        if doc.abstract?.isEmpty ?? true,
           let start = body.firstIndex(where: {
               $0.heading != nil
                   && $0.text.trimmingCharacters(in: .whitespaces)
                       .caseInsensitiveCompare("Abstract") == .orderedSame }) {
            let run = body[(start + 1)...]
                .prefix { $0.heading == nil && !isMarker($0.text) }
                .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !run.isEmpty { doc.abstract = run.joined(separator: "\n\n") }
        }
        if doc.ccsConcepts.isEmpty,
           let line = body.lazy.compactMap({ strip($0.text, "CCS Concepts") }).first {
            // "• Root → Leaf; • Root2 → Leaf2; Leaf3." — a leaf without
            // its own root belongs to the root before it.
            var root: String?
            var paths: [String] = []
            for raw in line.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                .components(separatedBy: ";") {
                let item = raw.replacingOccurrences(of: "•", with: "")
                    .trimmingCharacters(in: .whitespaces)
                guard !item.isEmpty else { continue }
                if let arrow = item.range(of: "→") {
                    root = item[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
                    paths.append(item)
                } else if let root {
                    paths.append("\(root) → \(item)")
                } else {
                    paths.append(item)
                }
            }
            doc.ccsConcepts = paths
        }
        if doc.keywords.isEmpty,
           let line = body.lazy.compactMap({ strip($0.text, "Keywords") }).first {
            doc.keywords = line.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                .components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        return doc
    }

    /// What ACM's CCS tool hands over, read into the CCS field's own
    /// form — one concept per line, levels joined with →. The tool gives
    /// the `\begin{CCSXML}<ccs2012>…</ccs2012>\end{CCSXML}` block and the
    /// `\ccsdesc[500]{Root~Leaf}` lines, together or apart; either is
    /// enough, and a concept both name appears once. Lines that are
    /// neither — concepts already typed — stay, in place, with a `~`
    /// read as →. Nil when the text carries none of ACM's markup, so
    /// ordinary typing is never rewritten.
    static func ccsConcepts(inPasted text: String) -> String? {
        let markers = ["<ccs2012", "CCSXML", "\\ccsdesc", "<concept_desc"]
        guard markers.contains(where: { text.contains($0) }) else { return nil }

        var concepts: [String] = []
        var seen = Set<String>()
        func add(_ raw: String) {
            let path = raw
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&apos;", with: "'")
                .replacingOccurrences(of: "•", with: "")
                .replacingOccurrences(of: "→", with: "~")
                .components(separatedBy: "~")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " \u{2192} ")
            guard !path.isEmpty, seen.insert(path.lowercased()).inserted else { return }
            concepts.append(path)
        }
        func matches(_ pattern: String, in source: String) -> [String] {
            guard let regex = try? NSRegularExpression(pattern: pattern,
                                                       options: [.dotMatchesLineSeparators]) else { return [] }
            let range = NSRange(source.startIndex..., in: source)
            return regex.matches(in: source, range: range).compactMap {
                Range($0.range(at: 1), in: source).map { String(source[$0]) }
            }
        }

        // Lines already in the field, kept ahead of the paste — with
        // the XML block and the \ccsdesc lines taken out first.
        var rest = text.replacingOccurrences(
            of: #"\\begin\{CCSXML\}.*?\\end\{CCSXML\}"#, with: "\n",
            options: .regularExpression)
        rest = rest.replacingOccurrences(of: #"<ccs2012>.*?</ccs2012>"#, with: "\n",
                                         options: .regularExpression)
        rest = rest.replacingOccurrences(of: #"\\ccsdesc(\[[^\]]*\])?\{[^}]*\}"#, with: "\n",
                                         options: .regularExpression)
        for line in rest.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Stray ends of a partly-copied block are not concepts.
            guard !trimmed.isEmpty, !trimmed.hasPrefix("<"), !trimmed.hasPrefix("\\") else { continue }
            add(trimmed)
        }
        // The printed lines first — they are what acmart sets — then any
        // concept only the XML names.
        for path in matches(#"\\ccsdesc(?:\[[^\]]*\])?\{([^}]*)\}"#, in: text) { add(path) }
        for path in matches(#"<concept_desc>(.*?)</concept_desc>"#, in: text) { add(path) }
        return concepts.joined(separator: "\n")
    }

    /// The document without the italic lines Author sets under a figure
    /// to credit it — an empty `*…*`, then "*Hegland, 2026.*" or the
    /// caption again with the credit after it ("*Origami Text in XR 1.
    /// Hegland, 2026.*"). A rendering prints the figure's own caption;
    /// these would print it twice. Only lines wholly in italics, straight
    /// after a figure, that are empty, repeat the caption, or read as a
    /// "Name, Year." credit are taken; the first other paragraph ends the
    /// run. A line that cites (`[cite:…]`) is left for the figure's
    /// caption to carry (`figureSourceParagraphs`).
    static func withoutFigureCreditLines(_ source: LiquidDoc) -> LiquidDoc {
        guard let body = source.body else { return source }
        var doc = source
        var kept: [LiquidDoc.Paragraph] = []
        var caption: String?
        var taken = 0
        for paragraph in body {
            if let figure = LiquidDoc.imageReference(in: paragraph.text) {
                let alt = figure.alt.isEmpty
                    ? (source.assets.first { $0.id == figure.id }?.alt ?? "") : figure.alt
                caption = alt
                taken = 0
                kept.append(paragraph)
                continue
            }
            if let current = caption, taken < 3, paragraph.heading == nil,
               isFigureCreditLine(paragraph.text, caption: current) {
                taken += 1
                continue
            }
            caption = nil
            kept.append(paragraph)
        }
        doc.body = kept
        return doc
    }

    private static func isFigureCreditLine(_ text: String, caption: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains("[cite:"), !trimmed.contains("[cites:") else { return false }
        // Wholly in italics: the line opens and closes on an emphasis mark.
        guard let first = trimmed.first, let last = trimmed.last,
              "*_".contains(first), "*_".contains(last) else { return false }
        let words = trimmed
            .replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1",
                                  options: .regularExpression)
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if words.isEmpty { return true }
        let plainCaption = caption
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if !plainCaption.isEmpty,
           words.lowercased().hasPrefix(plainCaption.lowercased()) { return true }
        // "Hegland, 2026." / "Shipman & Marshall, 1999" — a name, a year.
        return words.range(of: #"^[\p{L}][^.]{0,80}, (1[5-9]|20)\d\d\.?$"#,
                           options: .regularExpression) != nil
    }

    /// A name as ACM's upload uses it — `<proceeding_acronym>-<paper_ID>`
    /// — made safe for a file: no extension, no path characters, spaces
    /// as hyphens. Nil when nothing usable is left.
    static func uploadFileName(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasSuffix(".zip") { name = String(name.dropLast(4)) }
        name = name
            .replacingOccurrences(of: #"[/\\:*?"<>|]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return name.isEmpty ? nil : name
    }

    /// The upload name to offer: the source file's own name when it is
    /// already ACM's (`ht26-3`, as TAPS hands papers out), otherwise the
    /// event's acronym ("HUMAN '26" → `human26-`) waiting for the paper's
    /// ID, which only ACM's system knows.
    static func suggestedUploadName(sourceName: String, eventShort: String) -> String {
        if sourceName.range(of: #"^[A-Za-z]+\d{2,4}-[A-Za-z0-9]+$"#,
                            options: .regularExpression) != nil {
            return sourceName
        }
        let acronym = eventShort.lowercased().filter { $0.isLetter || $0.isNumber }
        return acronym.isEmpty ? "" : acronym + "-"
    }

    /// The rights block ACM's eRights form hands the author once the
    /// paper is accepted — `\copyrightyear`, `\acmYear`, `\setcopyright`,
    /// `\setcctype`, `\acmConference`, `\acmBooktitle`, `\acmDOI`,
    /// `\acmISBN` — read back into the Format sheet's own fields. Each
    /// member is nil when the paste does not state it, so a partial
    /// paste fills only what it names.
    struct PastedRights: Equatable {
        var copyrightYear: String?
        var rights: Rights?
        var conference: Conference?
        var doi: String?
        var isbn: String?

        /// The sheet's names for what was filled, for the confirmation.
        var filled: [String] {
            var out: [String] = []
            if let conference {
                out.append("venue")
                if !conference.short.isEmpty { out.append("short name") }
                if !conference.date.isEmpty { out.append("dates") }
                if !conference.place.isEmpty { out.append("place") }
            }
            if doi != nil { out.append("DOI") }
            if isbn != nil { out.append("ISBN") }
            if rights != nil { out.append("rights") }
            return out
        }
    }

    /// Nil when the text carries none of these macros, so ordinary
    /// typing in the paste box is never taken for a block.
    static func rightsBlock(inPasted text: String) -> PastedRights? {
        // A macro's braced arguments, balanced, in order — `\acmConference`
        // takes an optional [short] and three braced arguments.
        func arguments(of macro: String) -> (option: String?, values: [String])? {
            guard let start = text.range(of: "\\" + macro) else { return nil }
            var index = start.upperBound
            // The macro name must end here (\acmYear, not \acmYearX).
            if index < text.endIndex, text[index].isLetter { return nil }
            var option: String?
            var values: [String] = []
            func skipSpace() {
                while index < text.endIndex, text[index] == " " || text[index] == "\t" {
                    index = text.index(after: index)
                }
            }
            skipSpace()
            if index < text.endIndex, text[index] == "[",
               let close = text[index...].firstIndex(of: "]") {
                option = String(text[text.index(after: index)..<close])
                index = text.index(after: close)
            }
            while true {
                skipSpace()
                guard index < text.endIndex, text[index] == "{" else { break }
                var depth = 0
                var cursor = index
                var closing: String.Index?
                while cursor < text.endIndex {
                    if text[cursor] == "{" { depth += 1 }
                    if text[cursor] == "}" {
                        depth -= 1
                        if depth == 0 { closing = cursor; break }
                    }
                    cursor = text.index(after: cursor)
                }
                guard let closing else { break }
                values.append(String(text[text.index(after: index)..<closing]))
                index = text.index(after: closing)
            }
            return values.isEmpty && option == nil ? nil : (option, values)
        }
        // TeX's spellings, as a person reads them: -- an en dash, the
        // escaped characters bare.
        func plain(_ tex: String) -> String {
            tex.replacingOccurrences(of: "---", with: "\u{2014}")
                .replacingOccurrences(of: "--", with: "\u{2013}")
                .replacingOccurrences(of: "\\&", with: "&")
                .replacingOccurrences(of: "\\%", with: "%")
                .replacingOccurrences(of: "\\_", with: "_")
                .replacingOccurrences(of: "\\#", with: "#")
                .replacingOccurrences(of: "~", with: " ")
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        func first(_ macro: String) -> String? {
            arguments(of: macro)?.values.first.map(plain).flatMap { $0.isEmpty ? nil : $0 }
        }

        var out = PastedRights()
        out.copyrightYear = first("copyrightyear") ?? first("acmYear")
        out.doi = first("acmDOI").map {
            $0.replacingOccurrences(of: "https://doi.org/", with: "")
        }
        out.isbn = first("acmISBN")
        if let mode = first("setcopyright")?.lowercased() {
            switch mode {
            case "cc":
                // \setcctype[4.0]{by-nc} — the version option is ignored.
                switch first("setcctype")?.lowercased() ?? "by" {
                case "by-sa": out.rights = .ccBySA
                case "by-nc": out.rights = .ccByNC
                case "by-nc-sa": out.rights = .ccByNCSA
                case "by-nd": out.rights = .ccByND
                case "by-nc-nd": out.rights = .ccByNCND
                default: out.rights = .ccBy
                }
            case "rightsretained": out.rights = .rightsRetained
            case "acmlicensed": out.rights = .acmLicensed
            case "acmcopyright": out.rights = .acmCopyright
            case "none": out.rights = Rights.none
            default: break
            }
        }
        if let conference = arguments(of: "acmConference"), let name = conference.values.first {
            let values = conference.values.map(plain)
            out.conference = Conference(
                name: plain(name),
                short: conference.option.map(plain) ?? "",
                date: values.count > 1 ? values[1] : "",
                place: values.count > 2 ? values[2] : "",
                booktitle: first("acmBooktitle"))
        } else if let booktitle = first("acmBooktitle") {
            // A booktitle alone still names the event: "Name (SHORT),
            // Dates, Place" — the form ACM prints and builds.
            out.conference = conferenceFromBooktitle(booktitle)
        }
        return out == PastedRights() ? nil : out
    }

    /// "Name (SHORT), Month d–d, yyyy, Place" taken apart — the same
    /// reading `conferenceFromReference` gives an ACM Reference Format.
    private static func conferenceFromBooktitle(_ booktitle: String) -> Conference? {
        guard let open = booktitle.range(of: " ("),
              let close = booktitle.range(of: ")", range: open.upperBound..<booktitle.endIndex)
        else { return Conference(name: booktitle, short: "", date: "", place: "",
                                 booktitle: booktitle) }
        let name = String(booktitle[..<open.lowerBound])
        let short = String(booktitle[open.upperBound..<close.lowerBound])
        let rest = booktitle[close.upperBound...]
            .trimmingCharacters(in: CharacterSet(charactersIn: ", "))
        guard let year = rest.range(of: #"\b(19|20)\d\d\b"#, options: .regularExpression)
        else { return Conference(name: name, short: short, date: "", place: rest,
                                 booktitle: booktitle) }
        return Conference(name: name, short: short,
                          date: String(rest[..<year.upperBound]),
                          place: rest[year.upperBound...]
                              .trimmingCharacters(in: CharacterSet(charactersIn: ", ")),
                          booktitle: booktitle)
    }

    /// The front matter moved, not copied: the fields filled from the
    /// body as `withFrontMatterFromBody` does, and the body paragraphs
    /// they came from removed — what Profile 1.0 §5.3 asks of a writer
    /// converting a file that carries them as body text.
    static func movingFrontMatterOutOfBody(_ source: LiquidDoc) -> LiquidDoc {
        var doc = withFrontMatterFromBody(source)
        doc.body = (doc.body ?? []).filter { !isFrontMatter($0, in: doc) }
        return doc
    }

    // MARK: The Visual-Meta colophon

    /// The body's Visual-Meta colophon, when the paper carries one: a
    /// heading that is only the colophon's name — "Visual-Meta
    /// Colophon", "Visual-Meta", "Visual-Meta Appendix" — and everything
    /// under it until a heading of the same rank or higher. A heading
    /// that merely mentions Visual-Meta ("Building on Visual-Meta") is
    /// the paper's own text and stays.
    static func colophonRange(in body: [LiquidDoc.Paragraph]) -> Range<Int>? {
        guard let start = body.firstIndex(where: { paragraph in
            guard paragraph.heading != nil else { return false }
            let text = paragraph.text.lowercased()
            guard text.contains("visual-meta") || text.contains("visual meta") else { return false }
            let rest = text
                .replacingOccurrences(of: "visual-meta", with: "")
                .replacingOccurrences(of: "visual meta", with: "")
                .replacingOccurrences(of: "colophon", with: "")
                .replacingOccurrences(of: "appendix", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            return rest.isEmpty
        }), let level = body[start].heading else { return nil }
        let end = body[(start + 1)...].firstIndex { ($0.heading ?? Int.max) <= level } ?? body.count
        return start..<end
    }

    static func hasColophon(_ doc: LiquidDoc) -> Bool {
        colophonRange(in: doc.body ?? []) != nil
    }

    /// The paper without its Visual-Meta colophon — the export sheet's
    /// "Include the Visual-Meta colophon" left off.
    static func withoutColophon(_ source: LiquidDoc) -> LiquidDoc {
        var doc = source
        guard var body = doc.body, let range = colophonRange(in: body) else { return doc }
        body.removeSubrange(range)
        doc.body = body
        return doc
    }

    /// A Visual-Meta colophon for a paper that has none: the paper's own
    /// citation as BibTeX, written on the page between the markers, so
    /// the PDF carries its metadata in words a person and a machine can
    /// both read — the Visual-Meta approach.
    static func generatedColophon(for doc: LiquidDoc) -> [String] {
        var fields: [(String, String)] = []
        let names = doc.authors.isEmpty ? [doc.displayAuthor] : doc.authors
        fields.append(("author", names.joined(separator: " and ")))
        fields.append(("title", doc.title))
        fields.append(("year", String(Calendar.current.component(.year, from: doc.listedDate))))
        // As the EPUB colophon: a journal makes it an @article, else a
        // proceedings an @inproceedings, else a @misc.
        let journal = doc.journal ?? ""
        let venue = doc.publication ?? ""
        if !journal.isEmpty {
            fields.append(("journal", journal))
        } else if !venue.isEmpty {
            fields.append(("booktitle", venue))
        }
        if let doi = doc.doi, !doi.isEmpty {
            fields.append(("doi", doi))
            fields.append(("url", "https://doi.org/" + doi))
        }
        if let isbn = doc.isbn, !isbn.isEmpty { fields.append(("isbn", isbn)) }
        if !doc.keywords.isEmpty { fields.append(("keywords", doc.keywords.joined(separator: ", "))) }
        let family = names.first.map { name -> String in
            (name.split(separator: " ").last.map(String.init) ?? name).lowercased()
                .filter { $0.isLetter }
        } ?? "paper"
        let key = family + fields[2].1
        let type = !journal.isEmpty ? "article" : venue.isEmpty ? "misc" : "inproceedings"
        var record = ["@\(type){\(key),"]
        for (name, value) in fields {
            record.append("  \(name) = {\(value)},")
        }
        record.append("}")
        return [
            "",
            "\\section*{Visual-Meta}",
            "This paper carries its own metadata as Visual-Meta: the citation "
                + "below is how it asks to be cited, written in the document itself "
                + "so it survives printing, copying and conversion "
                + "(\\url{https://visual-meta.info}).",
            "",
            "{\\small",
            "\\begin{verbatim}",
            "@{visual-meta-start}",
        ] + record + [
            "@{visual-meta-end}",
            "\\end{verbatim}",
            "}",
        ]
    }

    /// The event as the paper's own ACM Reference Format names it:
    /// "… In 37th ACM Conference on Hypertext (HT ’26), September 14–18,
    /// 2026, London, United Kingdom. ACM, New York, NY, USA, …".
    struct Conference: Sendable, Equatable {
        let name, short, date, place, booktitle: String

        /// An event entered by hand. The booktitle is built the way ACM
        /// prints it: "Name (SHORT), Dates, Place".
        init(name: String, short: String, date: String, place: String,
             booktitle: String? = nil) {
            self.name = name
            self.short = short
            self.date = date
            self.place = place
            self.booktitle = booktitle ?? {
                var out = name
                if !short.isEmpty { out += " (\(short))" }
                for part in [date, place] where !part.isEmpty { out += ", " + part }
                return out
            }()
        }
    }

    static func conferenceFromReference(_ doc: LiquidDoc) -> Conference? {
        guard let reference = doc.acmReference,
              let inRange = reference.range(of: ". In "),
              let end = reference.range(of: ". ACM, ", range: inRange.upperBound..<reference.endIndex)
        else { return nil }
        let booktitle = String(reference[inRange.upperBound..<end.lowerBound])
        // "Name (SHORT), Month d–d, yyyy, Place"
        guard let open = booktitle.range(of: " ("),
              let close = booktitle.range(of: ")", range: open.upperBound..<booktitle.endIndex)
        else { return nil }
        let name = String(booktitle[..<open.lowerBound])
        let short = String(booktitle[open.upperBound..<close.lowerBound])
        let rest = booktitle[close.upperBound...]
            .trimmingCharacters(in: CharacterSet(charactersIn: ", "))
        // The date runs to the four-digit year; the place is what follows.
        guard let year = rest.range(of: #"\b(19|20)\d\d\b"#, options: .regularExpression)
        else { return Conference(name: name, short: short, date: "", place: rest,
                                 booktitle: booktitle) }
        let date = String(rest[..<year.upperBound])
        let place = rest[year.upperBound...]
            .trimmingCharacters(in: CharacterSet(charactersIn: ", "))
        return Conference(name: name, short: short, date: date, place: place,
                          booktitle: booktitle)
    }

    /// "ACM ISBN 979-8-4007-2564-7/26/09" in the paper's licence block.
    static func isbnFromLicence(_ doc: LiquidDoc) -> String? {
        guard let licence = doc.license,
              let match = licence.range(of: #"ISBN\s+([0-9Xx\-/]+)"#, options: .regularExpression)
        else { return nil }
        return licence[match].replacingOccurrences(of: #"ISBN\s+"#, with: "",
                                                   options: .regularExpression)
    }

    private static func creativeCommonsCode(for uri: String) -> String? {
        guard uri.contains("creativecommons.org") else { return nil }
        if uri.contains("/by/") { return "CC BY" }
        if uri.contains("/by-sa/") { return "CC BY-SA" }
        if uri.contains("/by-nc/") { return "CC BY-NC" }
        if uri.contains("/by-nc-nd/") { return "CC BY-NC-ND" }
        if uri.contains("/by-nc-sa/") { return "CC BY-NC-SA" }
        if uri.contains("/zero/") { return "CC0" }
        return "Creative Commons"
    }
}

// MARK: - Other publishers' formats

/// The same translation into other publishers' LaTeX classes. The body —
/// sections, figures, tables, footnotes, citations — is shared; what
/// differs is the class, the author block, where the abstract and
/// keywords go, and the bibliography style that formats the references.
/// Every class used here ships with TeX Live, so "installed" is the same
/// as "available" for anyone with a TeX installation.
extension ACMLaTeX {

    /// A document that is only a reference list (a .bib or CSL-JSON
    /// file): its entries are printed whether or not the text cites them.
    static let referenceListType = "bibliography"

    enum Publisher: String, Sendable, CaseIterable, Identifiable {
        case acm, ieee, lncs, elsevier, elsevierTwoColumn, preprint

        var id: String { rawValue }

        var label: String {
            switch self {
            case .acm: "ACM"
            case .ieee: "IEEE conference"
            case .lncs: "Springer LNCS"
            case .elsevier: "Elsevier journal — preprint"
            case .elsevierTwoColumn: "Elsevier journal — two column"
            case .preprint: "Preprint (arXiv style)"
            }
        }

        var note: String {
            switch self {
            case .acm: "ACM's acmart class, in the format chosen below."
            case .ieee: "IEEEtran in conference mode: two columns, IEEE reference style."
            case .lncs: "Lecture Notes in Computer Science: one column, splncs04 references."
            case .elsevier: "elsarticle for submission: one column, numbered references."
            case .elsevierTwoColumn: "elsarticle's final layout: two columns, Times, numbered references."
            case .preprint: "A plain article for arXiv or a repository: one column, numbered references."
            }
        }

        var columns: String {
            switch self {
            case .ieee, .elsevierTwoColumn: "two column"
            case .lncs, .elsevier, .preprint: "one column"
            case .acm: ""
            }
        }

        var documentClass: String {
            switch self {
            case .acm: "acmart"
            case .ieee: "\\documentclass[conference]{IEEEtran}"
            case .lncs: "\\documentclass[runningheads]{llncs}"
            case .elsevier: "\\documentclass[preprint,12pt]{elsarticle}"
            case .elsevierTwoColumn: "\\documentclass[final,5p,times,twocolumn]{elsarticle}"
            case .preprint: "\\documentclass[11pt]{article}"
            }
        }

        var bibliographyStyle: String {
            switch self {
            case .acm: "ACM-Reference-Format"
            case .ieee: "IEEEtran"
            case .lncs: "splncs04"
            case .elsevier, .elsevierTwoColumn: "elsarticle-num"
            case .preprint: "unsrt"
            }
        }

        /// How the matching EPUB sets its references.
        var houseStyle: OrigamiEPUBExporter.HouseStyle {
            switch self {
            case .acm: .acm
            case .ieee: .ieee
            case .lncs: .lncs
            case .elsevier, .elsevierTwoColumn: .elsevier
            case .preprint: .preprint
            }
        }

        /// The folder suffix a bundle is written under.
        var fileSuffix: String { rawValue }
    }

    /// The bundle for any publisher. ACM keeps its own path (and its
    /// eleven acmart formats); the others share `publisherLaTeX`.
    static func bundle(for source: LiquidDoc, publisher: Publisher, style: Style = .sigconf,
                       rights: Rights? = nil, event: Conference? = nil,
                       colophon: Bool = true) -> Bundle {
        guard publisher != .acm else {
            return bundle(for: source, style: style, rights: rights, event: event,
                          colophon: colophon)
        }
        let doc = colophon ? source : withoutColophon(source)
        var images: [String: Data] = [:]
        for asset in doc.assets {
            images[imageFileName(for: asset)] = asset.data
        }
        // biblatex's entry types (@online, @software, @dataset) are not
        // known to these classic .bst styles, which then drop the entry's
        // formatting; @misc is the type every one of them understands.
        let bibtex = bibliography(for: doc).replacingOccurrences(
            of: #"@(online|webpage|software|dataset|electronic)\s*\{"#, with: "@misc{",
            options: [.regularExpression, .caseInsensitive])
        return Bundle(latex: publisherLaTeX(for: doc, publisher: publisher,
                                            rights: rights ?? Rights.stated(by: doc) ?? .ccBy,
                                            event: event, colophon: colophon),
                      bibtex: bibtex,
                      images: images)
    }

    static func publisherLaTeX(for source: LiquidDoc, publisher: Publisher,
                               rights: Rights, event given: Conference?,
                               colophon: Bool = false) -> String {
        let doc = withFrontMatterFromBody(source)
        let event = given ?? conferenceFromReference(doc)
        var out: [String] = [
            "% Generated by Reader from \(doc.title).",
            "% Compile: \(Bundle.recipe)",
            publisher.documentClass,
            ""
        ]
        out.append(contentsOf: commonPreamble(for: publisher))
        out.append("\\begin{document}")
        out.append("")
        switch publisher {
        case .ieee: out.append(contentsOf: ieeeFrontMatter(doc))
        case .lncs: out.append(contentsOf: lncsFrontMatter(doc))
        case .elsevier, .elsevierTwoColumn: out.append(contentsOf: elsevierFrontMatter(doc, event: event))
        case .preprint, .acm: out.append(contentsOf: preprintFrontMatter(doc, event: event))
        }
        if let statement = rightsStatement(rights, doc: doc, event: event) {
            // An unmarked first-page footnote: where every one of these
            // classes lets a rights line sit without a class of its own.
            out.append("{\\renewcommand\\thefootnote{}\\footnotetext{\(escaped(statement))}}")
            out.append("")
        }
        out.append(contentsOf: body(of: doc))
        // Figures float, and those TeX could not place yet were set after
        // the reference list, mixed in with it. The barrier sets every
        // figure still waiting before the references begin.
        out.append("")
        out.append("\\FloatBarrier")
        if !doc.references.isEmpty {
            out.append("")
            if doc.documentType == referenceListType { out.append("\\nocite{*}") }
            out.append("\\bibliographystyle{\(publisher.bibliographyStyle)}")
            out.append("\\bibliography{refs}")
        }
        if colophon, !hasColophon(doc) {
            out.append(contentsOf: generatedColophon(for: doc))
        }
        out.append("")
        out.append("\\end{document}")
        return out.joined(separator: "\n") + "\n"
    }

    /// The packages acmart would have loaded for itself, and shims for
    /// the two acmart-only constructs the shared body emits
    /// (`\Description` on figures, the `acks` environment).
    private static func commonPreamble(for publisher: Publisher) -> [String] {
        var out = [
            "\\usepackage[T1]{fontenc}",
            "\\usepackage[utf8]{inputenc}"
        ]
        if publisher == .lncs || publisher == .preprint { out.append("\\usepackage{lmodern}") }
        if publisher == .preprint { out.append("\\usepackage[margin=1in]{geometry}") }
        out += [
            "\\usepackage{graphicx}",
            "\\usepackage{placeins}",
            "\\usepackage{booktabs}",
            "\\usepackage{amsmath,amssymb}",
            "\\usepackage{url}",
        ] + unicodeCharacterLines
        if publisher == .elsevier || publisher == .elsevierTwoColumn {
            // elsarticle and orcidlink both load hyperref already; asking
            // for it again with options is an option clash.
            out.append("\\usepackage{orcidlink}")
            out.append("\\hypersetup{hidelinks}")
        } else {
            out.append("\\usepackage[hidelinks]{hyperref}")
        }
        out += [
            "\\providecommand\\BibTeX{{Bib\\TeX}}",
            "\\providecommand\\Description[2][]{}",
            "\\newenvironment{acks}{\\section*{Acknowledgments}}{}",
            ""
        ]
        return out
    }

    // MARK: Authors, shared

    struct PersonLine {
        let name: String
        let institution: String?
        let city: String?
        let country: String?
        let email: String?
        let orcid: String?

        /// "Institution, City, Country" without the gaps.
        var place: String {
            [institution, city, country].compactMap { $0 }.filter { !$0.isEmpty }
                .joined(separator: ", ")
        }
    }

    static func people(of doc: LiquidDoc) -> [PersonLine] {
        let names = doc.authors.isEmpty
            ? doc.displayAuthor.components(separatedBy: ",")
                .flatMap { $0.components(separatedBy: " and ") }
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            : doc.authors
        return names.map { name in
            let affiliation = doc.authorAffiliations[name]
                ?? (names.count == 1 ? doc.affiliations.first : nil)
            let parts = affiliationParts(affiliation ?? "")
            return PersonLine(name: name, institution: parts.institution,
                              city: parts.city, country: parts.country,
                              email: doc.authorEmails[name].flatMap { $0.isEmpty ? nil : $0 },
                              orcid: doc.authorORCIDs[name].flatMap { $0.isEmpty ? nil : $0 })
        }
    }

    /// The affiliation read from the end, as `affiliationLines` does.
    static func affiliationParts(_ affiliation: String)
        -> (institution: String?, city: String?, country: String?) {
        let parts = affiliation.components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        switch parts.count {
        case 0: return (nil, nil, nil)
        case 1: return (parts[0], nil, nil)
        case 2: return (parts[0], nil, parts[1])
        default:
            return (parts[0..<(parts.count - 2)].joined(separator: ", "),
                    parts[parts.count - 2], parts[parts.count - 1])
        }
    }

    private static func titleLine(_ doc: LiquidDoc, subtitleCommand: Bool) -> [String] {
        var out = ["\\title{\(inline(doc.title, in: doc))}"]
        if let subtitle = doc.subtitle, !subtitle.isEmpty {
            if subtitleCommand {
                out.append("\\subtitle{\(inline(subtitle, in: doc))}")
            } else {
                out[0] = "\\title{\(inline(doc.title, in: doc))\\\\[0.3em]"
                    + "{\\large \(inline(subtitle, in: doc))}}"
            }
        }
        return out
    }

    private static func orcidLink(_ id: String) -> String {
        "\\href{https://orcid.org/\(id)}{\\url{https://orcid.org/\(id)}}"
    }

    // MARK: IEEE

    private static func ieeeFrontMatter(_ doc: LiquidDoc) -> [String] {
        var out = titleLine(doc, subtitleCommand: false)
        let blocks = people(of: doc).map { person -> String in
            var lines: [String] = []
            if let institution = person.institution { lines.append("\\textit{\(escaped(institution))}") }
            let town = [person.city, person.country].compactMap { $0 }.joined(separator: ", ")
            if !town.isEmpty { lines.append(escaped(town)) }
            if let email = person.email { lines.append("\\href{mailto:\(email)}{\(escaped(email))}") }
            if let orcid = person.orcid { lines.append(orcidLink(orcid)) }
            return "\\IEEEauthorblockN{\(escaped(person.name))}\n"
                + "\\IEEEauthorblockA{\(lines.joined(separator: "\\\\\n"))}"
        }
        out.append("\\author{\(blocks.joined(separator: "\n\\and\n"))}")
        out.append("")
        out.append("\\maketitle")
        out.append("")
        if let abstract = doc.abstract, !abstract.isEmpty {
            out += ["\\begin{abstract}", inline(abstract, in: doc), "\\end{abstract}", ""]
        }
        if !doc.keywords.isEmpty {
            out += ["\\begin{IEEEkeywords}", doc.keywords.map(escaped).joined(separator: ", "),
                    "\\end{IEEEkeywords}", ""]
        }
        return out
    }

    // MARK: Springer LNCS

    private static func lncsFrontMatter(_ doc: LiquidDoc) -> [String] {
        var out = titleLine(doc, subtitleCommand: true)
        let persons = people(of: doc)
        // Institutes numbered in first-appearance order; each author
        // points at theirs, and the institute carries their emails.
        var institutes: [String] = []
        var emails: [String: [String]] = [:]
        var marks: [String] = []
        for person in persons {
            var name = escaped(person.name)
            let place = person.place
            if !place.isEmpty {
                if !institutes.contains(place) { institutes.append(place) }
                name += "\\inst{\(institutes.firstIndex(of: place)! + 1)}"
                if let email = person.email { emails[place, default: []].append(email) }
            }
            if let orcid = person.orcid { name += "\\orcidID{\(escaped(orcid))}" }
            marks.append(name)
        }
        out.append("\\author{\(marks.joined(separator: " \\and "))}")
        let running = persons.map { person -> String in
            let words = person.name.split(separator: " ")
            guard words.count > 1, let initial = words.first?.first else { return person.name }
            return "\(initial). \(words.dropFirst().joined(separator: " "))"
        }
        out.append("\\authorrunning{\(escaped(running.count > 2 ? running[0] + " et al." : running.joined(separator: " and ")))}")
        if !institutes.isEmpty {
            let lines = institutes.map { place -> String in
                var line = escaped(place)
                if let list = emails[place], !list.isEmpty {
                    line += "\\\\\n\\email{\(list.map(escaped).joined(separator: ", "))}"
                }
                return line
            }
            out.append("\\institute{\(lines.joined(separator: " \\and\n"))}")
        }
        out.append("")
        out.append("\\maketitle")
        out.append("")
        if (doc.abstract?.isEmpty ?? true) == false || !doc.keywords.isEmpty {
            out.append("\\begin{abstract}")
            if let abstract = doc.abstract, !abstract.isEmpty { out.append(inline(abstract, in: doc)) }
            if !doc.keywords.isEmpty {
                out.append("\\keywords{\(doc.keywords.map(escaped).joined(separator: " \\and "))}")
            }
            out.append("\\end{abstract}")
            out.append("")
        }
        return out
    }

    // MARK: Elsevier

    private static func elsevierFrontMatter(_ doc: LiquidDoc, event: Conference?) -> [String] {
        var out: [String] = []
        // Elsevier's \journal names the journal; a stated one wins over
        // the venue it was otherwise filled from.
        let venue = doc.journal.flatMap { $0.isEmpty ? nil : $0 }
            ?? event?.name ?? doc.publication ?? ""
        if !venue.isEmpty { out.append("\\journal{\(escaped(venue))}") }
        out.append("")
        out.append("\\begin{frontmatter}")
        var title = inline(doc.title, in: doc)
        if let subtitle = doc.subtitle, !subtitle.isEmpty { title += ": " + inline(subtitle, in: doc) }
        out.append("\\title{\(title)}")
        let persons = people(of: doc)
        var places: [String] = []
        for person in persons {
            let place = person.place
            var key = ""
            if !place.isEmpty {
                if !places.contains(place) { places.append(place) }
                key = "[aff\(places.firstIndex(of: place)! + 1)]"
            }
            var name = escaped(person.name)
            if let orcid = person.orcid { name += "\\,\\orcidlink{\(escaped(orcid))}" }
            out.append("\\author\(key){\(name)}")
            if let email = person.email { out.append("\\ead{\(escaped(email))}") }
        }
        for (index, place) in places.enumerated() {
            let parts = affiliationParts(place)
            var fields: [String] = []
            if let institution = parts.institution { fields.append("organization={\(escaped(institution))}") }
            if let city = parts.city { fields.append("city={\(escaped(city))}") }
            if let country = parts.country { fields.append("country={\(escaped(country))}") }
            out.append("\\affiliation[aff\(index + 1)]{\(fields.joined(separator: ", "))}")
        }
        if let abstract = doc.abstract, !abstract.isEmpty {
            out += ["\\begin{abstract}", inline(abstract, in: doc), "\\end{abstract}"]
        }
        if !doc.keywords.isEmpty {
            out += ["\\begin{keyword}", doc.keywords.map(escaped).joined(separator: " \\sep "),
                    "\\end{keyword}"]
        }
        out.append("\\end{frontmatter}")
        out.append("")
        return out
    }

    // MARK: Preprint

    private static func preprintFrontMatter(_ doc: LiquidDoc, event: Conference?) -> [String] {
        var out = titleLine(doc, subtitleCommand: false)
        let blocks = people(of: doc).map { person -> String in
            var lines = [escaped(person.name)]
            if !person.place.isEmpty { lines.append("{\\small \(escaped(person.place))}") }
            if let email = person.email {
                lines.append("{\\small \\href{mailto:\(email)}{\\texttt{\(escaped(email))}}}")
            }
            if let orcid = person.orcid { lines.append("{\\small \(orcidLink(orcid))}") }
            return lines.joined(separator: "\\\\\n")
        }
        out.append("\\author{\(blocks.joined(separator: "\n\\and\n"))}")
        let dateText = doc.listedDate.formatted(.dateTime.day().month(.wide).year())
        let venue = event.map { $0.booktitle } ?? doc.publication ?? ""
        out.append("\\date{" + (venue.isEmpty ? "" : "\(escaped(venue))\\\\ ") + escaped(dateText) + "}")
        out.append("")
        out.append("\\maketitle")
        out.append("")
        if let abstract = doc.abstract, !abstract.isEmpty {
            out += ["\\begin{abstract}", inline(abstract, in: doc), "\\end{abstract}", ""]
        }
        if !doc.keywords.isEmpty {
            out += ["\\noindent\\textbf{Keywords:} \(doc.keywords.map(escaped).joined(separator: ", "))",
                    "\\medskip", ""]
        }
        return out
    }

    // MARK: Rights, in words

    /// The rights as a sentence, for classes that have no rights block of
    /// their own. Built from the same choice acmart receives.
    static func rightsStatement(_ rights: Rights, doc: LiquidDoc,
                                event: Conference?) -> String? {
        let year = Calendar.current.component(.year, from: doc.listedDate)
        var lines: [String]
        switch rights {
        case .none:
            return nil
        case .ccBy, .ccBySA, .ccByNC, .ccByNCSA, .ccByND, .ccByNCND:
            let (name, path): (String, String) = switch rights {
            case .ccBySA: ("Attribution-ShareAlike", "by-sa")
            case .ccByNC: ("Attribution-NonCommercial", "by-nc")
            case .ccByNCSA: ("Attribution-NonCommercial-ShareAlike", "by-nc-sa")
            case .ccByND: ("Attribution-NoDerivatives", "by-nd")
            case .ccByNCND: ("Attribution-NonCommercial-NoDerivatives", "by-nc-nd")
            default: ("Attribution", "by")
            }
            lines = ["This work is licensed under a Creative Commons \(name) 4.0 International "
                     + "License, https://creativecommons.org/licenses/\(path)/4.0/.",
                     "© \(year) Copyright held by the owner/author(s)."]
        case .rightsRetained:
            lines = ["© \(year) Copyright held by the owner/author(s)."]
        case .acmLicensed:
            lines = ["© \(year) Copyright held by the owner/author(s). Publication rights licensed to ACM."]
        case .acmCopyright:
            lines = ["© \(year) Association for Computing Machinery."]
        }
        if let event, !event.short.isEmpty {
            lines.append([event.short, event.place].filter { !$0.isEmpty }.joined(separator: ", "))
        }
        if let doi = doc.doi, !doi.isEmpty { lines.append("https://doi.org/\(doi)") }
        // One statement per line: the EPUB's rights box sets them so and
        // links the DOI line; LaTeX reads a newline as a space.
        return lines.joined(separator: "\n")
    }

    /// The README for a non-ACM bundle.
    static func readme(for publisher: Publisher) -> String {
        """
        \(publisher.label)\(publisher.columns.isEmpty ? "" : " — " + publisher.columns)

        Generated by Origami Text from an Origami EPUB. This folder is
        everything needed to typeset the paper and nothing else:

          paper.tex    the paper
          refs.bib     the works it cites, as BibTeX
          images/      the figures, unmodified

        To compile:

          \(Bundle.recipe)

        The class and the bibliography style (\(publisher.bibliographyStyle))
        both ship with TeX Live and MacTeX. The references are formatted by
        that style, as the publisher intends.

        Editing paper.tex by hand is fine, but it is generated: a later
        export will overwrite it. Anything worth keeping belongs in the
        document this came from.
        """
    }
}
