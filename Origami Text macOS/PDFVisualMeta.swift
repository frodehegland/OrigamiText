// Ported from reader_macos/AugmentedLibraryCore/PDFVisualMeta.swift and
// VisualMetaRecords.swift on 10 Dec 2026 (Frode: "merge Origami Text into
// Reader"). The self-citation is parsed by this app's own BibTeXRecord
// (OrigamiReading.swift), which reads the same grammar; the tolerant
// section reader is renamed PDFVisualMetaRecords so it never meets a
// future Visual-Meta reader of the EPUB side.
import Foundation
import PDFKit

// Reads the Visual-Meta appendix out of a PDF — the self-describing
// metadata block Author writes at the back of the works it exports.
// Ported from Knowledge Space's Reader Library scanner. Nothing here
// touches the PDF: it is read, never written. The BibTeX self-citation
// is parsed by `BibTeXRecord` (OrigamiReading.swift).

// MARK: - Visual-Meta harvest

/// Reads the Visual-Meta self-citation out of a PDF, end-anchored as
/// the format instructs: the last `@{visual-meta-end}` is looked for
/// first — no end tag in the closing pages, no appendix, done — then
/// the nearest `@{visual-meta-start}` before it, and the self-citation
/// between them.
nonisolated enum PDFVisualMeta {

    static let startMarker = "@{visual-meta-start}"
    static let endMarker = "@{visual-meta-end}"
    /// The pre-1.0 spellings, still found in older PDFs (and read on the
    /// EPUB side): accepted too.
    static let legacyStartMarker = "@visual-meta-start"
    static let legacyEndMarker = "@visual-meta-end"

    /// Everything a PDF's Visual-Meta gives the library.
    struct Harvest: Sendable {
        let record: BibTeXRecord
        let annotations: [Annotation]
        /// The title rescued when the record itself carries none.
        let fallbackTitle: String?
        /// The whole appendix between the markers, kept so the reader can
        /// read sections the library scan has no use for — the headings that
        /// become a table of contents, the glossary, the generator.
        let block: String
        /// Where the record came from when it is not the PDF's own appendix
        /// — metadata the reader added from online, kept beside the PDF.
        var origin: String? = nil

        struct Annotation: Sendable {
            let text: String
            let locator: String?
        }

        /// The `@{document-headings}` records, in document order. Author
        /// writes these for every document it exports; they become the
        /// table of contents when the PDF carries no `/Outlines` tree.
        var headingRecords: [PDFVisualMetaRecord] {
            PDFVisualMetaRecords.records(inSection: "document-headings", of: block)
        }

        /// The `@{glossary}` records — the author's own concepts. Entries
        /// tagged `Title` are section labels rather than concepts, and
        /// `Person`/`Institution` are named entities, per the format.
        var glossaryRecords: [PDFVisualMetaRecord] {
            PDFVisualMetaRecords.records(inSection: "glossary", of: block)
        }

        /// The `@{references}` bibliography, as BibTeX.
        var referenceRecords: [BibTeXRecord] {
            guard let section = PDFVisualMetaRecords.section("references", in: block)
            else { return [] }
            return PDFVisualMeta.bibTeXRecords(in: section)
        }

        /// What wrote the appendix, e.g. "Author 9.0 (1214)", and the
        /// Visual-Meta version it claims — shown in the reader's Info panel
        /// so the provenance of the metadata is visible.
        var generator: String? { headerField("generator") }
        var visualMetaVersion: String? { headerField("version") }

        private func headerField(_ name: String) -> String? {
            let header = PDFVisualMetaRecords.records(inSection: "visual-meta-header", of: block)
            let value = header.first?.fields[name]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }

        var abstract: String? {
            let text = record.fields["abstract"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return text?.isEmpty == false ? text : nil
        }

        /// The work's title as best the PDF tells it.
        var resolvedTitle: String? {
            record.title.isEmpty ? fallbackTitle : record.title
        }
    }

    /// The PDF's Visual-Meta harvest, or nil when the PDF carries none.
    /// Pages are read from the end forward — the appendix lives at the
    /// back — and the look gives up quietly when the end tag has not
    /// shown within the closing pages.
    static func harvest(inPDFAt url: URL) -> Harvest? {
        guard let pdf = PDFDocument(url: url) else { return nil }
        return harvest(in: pdf)
    }

    /// The same harvest over an already-open document, so the scanner opens
    /// each PDF only once.
    static func harvest(in pdf: PDFDocument) -> Harvest? {
        var text = ""
        var pageIndex = pdf.pageCount - 1
        var pagesRead = 0
        var sawEnd = false
        while pageIndex >= 0, pagesRead < 24 {
            guard let page = pdf.page(at: pageIndex) else { break }
            text = (page.string ?? "") + text
            pagesRead += 1
            pageIndex -= 1
            if !sawEnd {
                if text.contains(endMarker) || text.contains(legacyEndMarker) {
                    sawEnd = true
                } else if pagesRead >= 4 {
                    return nil
                }
            }
            if sawEnd, text.contains(startMarker) || text.contains(legacyStartMarker) { break }
        }
        // The last end tag, in either spelling, and the nearest start tag
        // before it.
        let ends = [endMarker, legacyEndMarker].compactMap { text.range(of: $0, options: .backwards) }
        guard let end = ends.max(by: { $0.lowerBound < $1.lowerBound }) else { return nil }
        let starts = [startMarker, legacyStartMarker].compactMap {
            text.range(of: $0, options: .backwards, range: text.startIndex..<end.lowerBound)
        }
        guard let start = starts.max(by: { $0.lowerBound < $1.lowerBound }) else { return nil }
        // PDF text extraction can inject object-replacement characters.
        let block = String(text[start.upperBound..<end.lowerBound])
            .replacingOccurrences(of: "\u{FFFC}", with: "")
        guard let citationStart = block.range(of: "@{visual-meta-bibtex-self-citation-start}"),
              let citationEnd = block.range(of: "@{visual-meta-bibtex-self-citation-end}",
                                            range: citationStart.upperBound..<block.endIndex)
        else { return nil }
        let citation = String(block[citationStart.upperBound..<citationEnd.lowerBound])
        // Read tolerantly, as the old Reader read it (11 Dec 2026, Frode:
        // "make sure that Reader can read the visual-meta that the old
        // Reader could"): the strict BibTeX parser drops a record with no
        // title or author, and Author's pilcrows spoil every field name
        // after the first — FoT 1, 3 and 6 lost their Visual-Meta entirely.
        guard let record = selfCitation(in: citation) else { return nil }
        var fallbackTitle: String?
        if record.title.isEmpty {
            fallbackTitle = looseTitle(in: citation)
                ?? (pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)
                    .flatMap {
                        let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                        return trimmed.isEmpty ? nil : trimmed
                    }
        }
        return Harvest(record: record, annotations: annotations(in: block),
                       fallbackTitle: fallbackTitle, block: block)
    }

    /// A tolerant read of `title = {…}` for citations the strict parser
    /// lost to PDF extraction: nested braces honored, whitespace collapsed.
    private static func looseTitle(in citation: String) -> String? {
        guard let match = citation.range(of: #"(?<![a-zA-Z])title\s*=\s*\{"#,
                                         options: [.regularExpression, .caseInsensitive])
        else { return nil }
        var depth = 1
        var index = match.upperBound
        var value = ""
        while index < citation.endIndex, depth > 0 {
            let character = citation[index]
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
            if depth > 0 { value.append(character) }
            index = citation.index(after: index)
        }
        let title = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return title.isEmpty ? nil : title
    }

    /// Reader's margin, read generically: every `@{<name>-start}`…
    /// `@{<name>-end}` section whose name speaks of notes, annotations,
    /// highlights, or comments.
    private static func annotations(in block: String) -> [Harvest.Annotation] {
        var found: [Harvest.Annotation] = []
        for section in sections(in: block) {
            let name = section.name.lowercased()
            guard name.contains("note") || name.contains("annotation")
                    || name.contains("highlight") || name.contains("comment")
            else { continue }
            let entries = bibTeXRecords(in: section.content)
            if entries.isEmpty {
                let text = section.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    found.append(Harvest.Annotation(text: text, locator: nil))
                }
            } else {
                for entry in entries {
                    let text = entry.fields["text"] ?? entry.fields["quote"]
                        ?? entry.fields["comment"] ?? entry.fields["note"]
                        ?? entry.fields["content"] ?? ""
                    guard !text.isEmpty else { continue }
                    let locator = entry.fields["locator"]
                        ?? entry.fields["page"].map { "p. \($0)" }
                    found.append(Harvest.Annotation(text: text, locator: locator))
                }
            }
        }
        return found
    }

    /// The self-citation as a record. Its entry type and key come from its
    /// opening (`@book{key,`); its fields from the record itself, and then
    /// — for what PDF extraction scrambled out of it (FoT 6: a field's tail
    /// lands just after the key and closes the braces early) — from the
    /// whole citation, field by field, the record's own value first.
    static func selfCitation(in citation: String) -> BibTeXRecord? {
        let text = PDFVisualMetaRecords.normalized(citation)
        guard let at = text.firstIndex(of: "@"),
              let open = text[at...].firstIndex(of: "{") else { return nil }
        let written = text[text.index(after: at)..<open]
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard written.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        else { return nil }
        // The old Reader, appending Visual-Meta to a PDF, sometimes wrote
        // the record with no type at all — `@{key, …}`: read as misc.
        let type = written.isEmpty ? "misc" : written
        let afterOpen = text[text.index(after: open)...]
        let keyEnd = afterOpen.firstIndex(where: { $0 == "," || $0 == "\n" }) ?? afterOpen.endIndex
        let keyCandidate = afterOpen[..<keyEnd].trimmingCharacters(in: .whitespaces)
        let key = keyCandidate.contains("=") || keyCandidate.contains("}") ? "" : keyCandidate

        var fields = PDFVisualMetaRecords.records(in: text).first?.fields ?? [:]
        for (name, value) in PDFVisualMetaRecords.fields(in: String(afterOpen)) where fields[name] == nil {
            fields[name] = value
        }
        fields = fields.filter { !$0.key.isEmpty && !$0.value.isEmpty }
        guard !fields.isEmpty || !key.isEmpty else { return nil }
        return BibTeXRecord(raw: citation.trimmingCharacters(in: .whitespacesAndNewlines),
                            entryType: type, key: key, fields: fields)
    }

    /// Every BibTeX-shaped record in a section of the appendix — references,
    /// endnotes, notes — read tolerantly: keyless records, pilcrow-separated
    /// fields and records without a title or author all kept, as the old
    /// Reader kept them. BibTeX's @comment, @string and @preamble are not
    /// records.
    static func bibTeXRecords(in text: String) -> [BibTeXRecord] {
        PDFVisualMetaRecords.records(in: text).compactMap { record in
            guard !["comment", "string", "preamble"].contains(record.type), !record.fields.isEmpty
            else { return nil }
            return BibTeXRecord(raw: record.raw, entryType: record.type,
                                key: record.key ?? "", fields: record.fields)
        }
    }

    /// A BibTeX month — "dec", "December", "12" — as its full name; any
    /// other text as it is.
    static func monthName(_ month: String) -> String {
        let names = Calendar(identifier: .gregorian).standaloneMonthSymbols
        let trimmed = month.trimmingCharacters(in: .whitespacesAndNewlines)
        if let number = Int(trimmed), (1...12).contains(number) { return names[number - 1] }
        let prefix = trimmed.lowercased().prefix(3)
        return names.first { $0.lowercased().hasPrefix(prefix) && prefix.count == 3 } ?? trimmed
    }

    /// Every delimited section of the appendix, by name.
    private static func sections(in block: String) -> [(name: String, content: String)] {
        var result: [(String, String)] = []
        var search = block.startIndex
        while let start = block.range(of: "@{", range: search..<block.endIndex) {
            guard let close = block.range(of: "}", range: start.upperBound..<block.endIndex)
            else { break }
            let tag = String(block[start.upperBound..<close.lowerBound])
            search = close.upperBound
            guard tag.hasSuffix("-start") else { continue }
            let name = String(tag.dropLast("-start".count))
            guard let end = block.range(of: "@{\(name)-end}",
                                        range: close.upperBound..<block.endIndex)
            else { continue }
            result.append((name, String(block[close.upperBound..<end.lowerBound])))
            search = end.upperBound
        }
        return result
    }
}

// MARK: - The appendix's other sections

// A tolerant reader for the BibTeX-shaped records in a Visual-Meta appendix.
//
// `BibTeXRecord` (OrigamiReading.swift) reads real BibTeX: an entry type, a citekey,
// then fields. That is exactly right for the self-citation, which is the one
// section required to be a valid BibTeX entry. The appendix's *other*
// sections are not valid BibTeX and two things defeat the strict parser:
//
//  * they are **keyless** — `@heading{ name = {…}, level = {level1}, }` has
//    no citekey, so a parser that takes everything before the first comma as
//    the key swallows the first field instead;
//  * Author separates their fields with a **pilcrow** (`¶`, U+00B6) rather
//    than a newline, so the appendix survives being reflowed as page text.
//    Extracting it from a PDF therefore yields one long line of `¶`.
//
// Verified against Author 9.0's own output, e.g.
//
//     @heading{
//     name = {3. What is the project?},¶level = {level1},¶}
//
// Nothing here throws: an unreadable record is skipped, per the format's
// instruction to read tolerantly and ignore what you do not recognise.

/// One record from a Visual-Meta section, read loosely.
nonisolated struct PDFVisualMetaRecord: Sendable, Hashable {
    /// The entry type without its `@` — `heading`, `visual-meta`, `glossary`…
    let type: String
    /// The citekey, when the record has one (the self-citation does; a
    /// heading does not).
    let key: String?
    /// Field names lowercased, values with their outer braces removed.
    let fields: [String: String]
    /// The record as written, `@` to closing brace (pilcrows as newlines).
    let raw: String

    init(type: String, key: String?, fields: [String: String], raw: String = "") {
        self.type = type
        self.key = key
        self.fields = fields
        self.raw = raw
    }
}

nonisolated enum PDFVisualMetaRecords {

    /// Every record in a block of appendix text, in order.
    static func records(in block: String) -> [PDFVisualMetaRecord] {
        let text = normalized(block)
        var records: [PDFVisualMetaRecord] = []
        var index = text.startIndex

        while let at = text[index...].firstIndex(of: "@") {
            // `@{section-start}` markers are wrappers, not records.
            let afterAt = text.index(after: at)
            guard afterAt < text.endIndex else { break }
            if text[afterAt] == "{" {
                index = afterAt
                continue
            }
            guard let open = text[afterAt...].firstIndex(of: "{"),
                  let close = matchingBrace(in: text, openedAt: open)
            else { break }

            let type = text[afterAt..<open]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let inner = String(text[text.index(after: open)..<close])
            if !type.isEmpty, let record = record(type: type, inner: inner) {
                records.append(PDFVisualMetaRecord(type: record.type, key: record.key,
                                                   fields: record.fields,
                                                   raw: String(text[at...close])))
            }
            index = text.index(after: close)
        }
        return records
    }

    /// The records of one named section, e.g. `document-headings`.
    static func records(inSection name: String,
                               of block: String) -> [PDFVisualMetaRecord] {
        guard let section = section(name, in: block) else { return [] }
        return records(in: section)
    }

    /// The raw text of one `@{name-start}`…`@{name-end}` section.
    /// The *last* occurrence wins: Author's appendix quotes its own marker
    /// names in the explanatory preamble before the real sections begin.
    static func section(_ name: String, in block: String) -> String? {
        let text = normalized(block)
        guard let end = text.range(of: "@{\(name)-end}", options: .backwards),
              let start = text.range(of: "@{\(name)-start}", options: .backwards,
                                     range: text.startIndex..<end.lowerBound)
        else { return nil }
        return String(text[start.upperBound..<end.lowerBound])
    }

    // MARK: - Internals

    /// The `name = {value}` fields anywhere in a stretch of text, read as a
    /// record's innards are — for a self-citation whose braces PDF
    /// extraction broke.
    static func fields(in text: String) -> [String: String] {
        record(type: "fields", inner: normalized(text))?.fields ?? [:]
    }

    /// Pilcrows become newlines and PDF extraction's object-replacement
    /// characters go away, so the rest of the parser sees ordinary text.
    static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00B6}", with: "\n")
            .replacingOccurrences(of: "\u{FFFC}", with: "")
    }

    /// One record's innards: an optional leading citekey, then `name = {value}`
    /// fields in any order, separated by commas, newlines, or nothing at all.
    private static func record(type: String, inner: String) -> PDFVisualMetaRecord? {
        var fields: [String: String] = [:]
        var firstFieldStart: String.Index?
        var index = inner.startIndex

        while index < inner.endIndex {
            guard let equals = inner[index...].firstIndex(of: "=") else { break }
            // The field name is the run of name characters immediately before
            // the `=`, which is how a value containing an `=` stays safe.
            var nameStart = equals
            while nameStart > inner.startIndex {
                let previous = inner.index(before: nameStart)
                let character = inner[previous]
                if character.isLetter || character.isNumber
                    || character == "-" || character == "_" {
                    nameStart = previous
                } else if character.isWhitespace, nameStart == equals {
                    nameStart = previous   // allow "name = {…}"
                } else {
                    break
                }
            }
            let name = inner[nameStart..<equals]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()

            // The value: a braced group, or a bare run up to the next comma.
            var cursor = inner.index(after: equals)
            while cursor < inner.endIndex, inner[cursor].isWhitespace {
                cursor = inner.index(after: cursor)
            }
            guard cursor < inner.endIndex else { break }

            let value: String
            if inner[cursor] == "{", let close = matchingBrace(in: inner, openedAt: cursor) {
                value = String(inner[inner.index(after: cursor)..<close])
                index = inner.index(after: close)
            } else {
                let stop = inner[cursor...].firstIndex(where: { $0 == "," || $0 == "\n" })
                    ?? inner.endIndex
                value = String(inner[cursor..<stop])
                index = stop < inner.endIndex ? inner.index(after: stop) : stop
            }

            if !name.isEmpty {
                if firstFieldStart == nil { firstFieldStart = nameStart }
                fields[name] = value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // Anything before the first field, minus separators, is the citekey.
        var key: String?
        if let firstFieldStart {
            let candidate = inner[inner.startIndex..<firstFieldStart]
                .trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\r,{}"))
            if !candidate.isEmpty, !candidate.contains("=") { key = candidate }
        }
        guard !fields.isEmpty || key != nil else { return nil }
        return PDFVisualMetaRecord(type: type, key: key, fields: fields)
    }

    /// The `}` that closes the `{` at `openedAt`, honouring nesting — titles
    /// and notes routinely contain braced groups of their own.
    private static func matchingBrace(in text: String,
                                      openedAt open: String.Index) -> String.Index? {
        var depth = 0
        var index = open
        while index < text.endIndex {
            if text[index] == "{" { depth += 1 }
            if text[index] == "}" {
                depth -= 1
                if depth == 0 { return index }
            }
            index = text.index(after: index)
        }
        return nil
    }
}
