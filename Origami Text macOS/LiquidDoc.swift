import Foundation
import CryptoKit
import NaturalLanguage

/// An in-memory Origami Document (`.origamitext`), either a text document
/// (`body`) or a sidecar wrapping an external file (`wraps`).
///
/// Document ids are short human-readable strings (see LiquidAddress) that

/// One voice for turning a person's name around — the exporter, the
/// importers, and any future reader of "Family, Given" agree here
/// rather than each keeping a private copy that drifts.
enum PersonName {
    /// "Given Family" → "Family, Given" — the canonical stored form.
    /// A comma'd name stays as written; a trailing parenthesized word
    /// (an acronym, "(DFG)") never masquerades as a family name.
    static func familyFirst(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.contains(","), trimmed.contains(" ") else { return trimmed }
        let words = trimmed.split(separator: " ").map(String.init)
        guard let family = words.last, !family.hasPrefix("(") else { return trimmed }
        return "\(family), \(words.dropLast().joined(separator: " "))"
    }

    /// "Family, Given" → "Given Family" — as ACM prints a reference
    /// author. A literal name without a comma prints as it stands; an
    /// "(Eds.)" suffix keeps its place at the end.
    static func givenFirst(_ name: String) -> String {
        var body = name
        var suffix = ""
        if body.hasSuffix(" (Eds.)") {
            suffix = " (Eds.)"
            body = String(body.dropLast(suffix.count))
        }
        let parts = body.components(separatedBy: ", ")
        guard parts.count > 1, let given = parts.last, !given.isEmpty else { return name }
        // A corporate author stands as written: in "Cunningham &
        // Cunningham, Inc." what follows the comma is a legal suffix,
        // not a given name.
        let corporate: Set<String> = ["Inc.", "Inc", "Ltd.", "Ltd", "LLC",
                                      "Co.", "Corp.", "GmbH", "AG"]
        if corporate.contains(given) || body.contains("&") { return name }
        let family = parts.dropLast().joined(separator: ", ")
        return given + " " + family + suffix
    }
}

/// BCP 47 language tags for metadata values (profile §5.5): what a value
/// is written in, how it is transliterated, and how a writer names its
/// own section headings in that language. Machine keys never pass
/// through here — only values and presentation.
nonisolated enum LanguageTag {
    /// The language of `text`, as a BCP 47 tag with the script where the
    /// script is what tells two apart ("zh-Hans" / "zh-Hant"). Nil when
    /// there is too little text to say.
    static func detect(_ text: String) -> String? {
        let sample = String(text.prefix(4000))
        guard sample.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let language = recognizer.dominantLanguage, language != .undetermined else { return nil }
        return language.rawValue
    }

    /// The language subtag alone: "zh" for "zh-Hans".
    static func base(_ tag: String) -> String {
        String(tag.split(separator: "-").first ?? Substring(tag)).lowercased()
    }

    /// Whether values in this language are normally written in Latin
    /// script — what a transliteration is for, and what pdfLaTeX can set.
    static func isLatinScript(_ tag: String) -> Bool {
        let parts = tag.split(separator: "-").map { $0.lowercased() }
        if parts.contains("latn") { return true }
        if parts.contains(where: { ["cyrl", "hans", "hant", "arab", "hebr", "grek", "jpan", "kore", "deva", "thai"].contains($0) }) {
            return false
        }
        return !["zh", "ja", "ko", "ru", "uk", "bg", "be", "mk", "ar", "fa", "ur", "he",
                 "yi", "el", "hi", "mr", "ne", "bn", "ta", "te", "th", "ka", "hy", "am"]
            .contains(base(tag))
    }

    /// The Latin-script tag for a transliteration of a value in `tag`:
    /// "zh-Hans" → "zh-Latn", "sr-Cyrl" → "sr-Latn".
    static func latin(of tag: String) -> String { base(tag) + "-Latn" }

    /// A Latin-script transliteration of `value`, without tone marks —
    /// 王小明 → "Wang Xiao Ming", Пространство → "Prostranstvo". Nil when
    /// the value is already Latin or nothing could be done.
    static func transliterated(_ value: String) -> String? {
        guard let latin = value.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false) else { return nil }
        let result = latin.split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
        return result == value ? nil : result
    }

    /// The babel name acmart's `language=` option and \translatedtitle
    /// take, for the languages pdfLaTeX sets in its default fonts.
    static func babelName(for tag: String) -> String? {
        [
            "en": "english", "fr": "french", "de": "ngerman", "es": "spanish",
            "it": "italian", "pt": "portuguese", "nl": "dutch", "sv": "swedish",
            "da": "danish", "nb": "norsk", "no": "norsk", "nn": "nynorsk",
            "fi": "finnish", "pl": "polish", "cs": "czech", "tr": "turkish",
            "ca": "catalan", "ro": "romanian", "hu": "magyar", "is": "icelandic",
        ][base(tag)]
    }

    /// The name of a language in the person's own language, for labels:
    /// "zh-Hans" → "Chinese, Simplified".
    static func displayName(_ tag: String) -> String {
        Locale.current.localizedString(forIdentifier: tag) ?? tag
    }

    /// Headings a writer adds of its own — "Abstract", "References" —
    /// in the publication's language, so a Chinese paper does not close
    /// on an English heading. English where the language is not listed.
    static func heading(_ key: String, in tag: String?) -> String {
        let english = ["abstract": "Abstract", "keywords": "Keywords",
                       "references": "References", "notes": "Notes",
                       "contents": "Contents"]
        let table: [String: [String: String]] = [
            "zh": ["abstract": "摘要", "keywords": "关键词", "references": "参考文献",
                   "notes": "注释", "contents": "目录"],
            "ja": ["abstract": "概要", "keywords": "キーワード", "references": "参考文献",
                   "notes": "注", "contents": "目次"],
            "ko": ["abstract": "초록", "keywords": "주제어", "references": "참고문헌",
                   "notes": "주", "contents": "목차"],
            "ru": ["abstract": "Аннотация", "keywords": "Ключевые слова",
                   "references": "Список литературы", "notes": "Примечания", "contents": "Содержание"],
            "ar": ["abstract": "الملخص", "keywords": "الكلمات المفتاحية", "references": "المراجع",
                   "notes": "الحواشي", "contents": "المحتويات"],
            "fr": ["abstract": "Résumé", "keywords": "Mots-clés", "references": "Références",
                   "notes": "Notes", "contents": "Table des matières"],
            "de": ["abstract": "Zusammenfassung", "keywords": "Schlüsselwörter",
                   "references": "Literatur", "notes": "Anmerkungen", "contents": "Inhalt"],
            "es": ["abstract": "Resumen", "keywords": "Palabras clave", "references": "Referencias",
                   "notes": "Notas", "contents": "Índice"],
            "it": ["abstract": "Sommario", "keywords": "Parole chiave", "references": "Bibliografia",
                   "notes": "Note", "contents": "Indice"],
            "pt": ["abstract": "Resumo", "keywords": "Palavras-chave", "references": "Referências",
                   "notes": "Notas", "contents": "Sumário"],
            "nb": ["abstract": "Sammendrag", "keywords": "Nøkkelord", "references": "Referanser",
                   "notes": "Noter", "contents": "Innhold"],
            "no": ["abstract": "Sammendrag", "keywords": "Nøkkelord", "references": "Referanser",
                   "notes": "Noter", "contents": "Innhold"],
        ]
        let chinese = tag.map { $0.lowercased().contains("hant") || $0.lowercased().hasSuffix("-tw") } ?? false
        if chinese, key == "keywords" { return "關鍵詞" }
        if chinese, key == "notes" { return "註釋" }
        if chinese, key == "contents" { return "目錄" }
        if chinese, key == "references" { return "參考文獻" }
        return tag.flatMap { table[base($0)]?[key] } ?? english[key] ?? key
    }

    /// A BCP 47 tag from what a BibTeX `language`/`langid` field or a
    /// package's `dc:language` says — "chinese", "Russian", "zh_CN", "de".
    static func normalized(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
        guard !trimmed.isEmpty else { return nil }
        let names = ["english": "en", "american": "en-US", "british": "en-GB", "french": "fr",
                     "german": "de", "ngerman": "de", "spanish": "es", "italian": "it",
                     "portuguese": "pt", "brazilian": "pt-BR", "dutch": "nl", "russian": "ru",
                     "ukrainian": "uk", "chinese": "zh", "japanese": "ja", "korean": "ko",
                     "arabic": "ar", "hebrew": "he", "greek": "el", "polish": "pl",
                     "czech": "cs", "swedish": "sv", "danish": "da", "norwegian": "no",
                     "norsk": "nb", "finnish": "fi", "turkish": "tr", "hindi": "hi"]
        if let tag = names[trimmed.lowercased()] { return tag }
        return trimmed.range(of: #"^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$"#, options: .regularExpression) != nil
            ? trimmed : nil
    }
}

/// How a publication's BibTeX is written (profile §11.1) — the choices
/// BibTeX leaves open and tools make differently: whether names are
/// "Family, Given" or "Given Family", how a month and a date are
/// written, how a page range is dashed, whether accents are TeX escapes
/// or UTF-8, which dialect's fields are used, how keys are formed, and
/// which fields are not standard BibTeX at all. Declared in the semantic
/// record; checked against the file itself.
nonisolated struct BibTeXConventions: Hashable, Sendable {
    /// "bibtex" or "biblatex" — `journal`/`address`/`year` against
    /// `journaltitle`/`location`/`date`.
    var dialect: String? = nil
    /// "utf-8", "latex" (accents as TeX escapes), "ascii", or "mixed".
    var encoding: String? = nil
    /// "family-given", "given-family", or "mixed".
    var nameOrder: String? = nil
    /// The string between names — " and " in every standard tool.
    var nameSeparator: String? = nil
    /// "year-month" (BibTeX's fields) or "date" (biblatex's one field).
    var dateFields: String? = nil
    /// How `date` is written when it is used: "YYYY-MM-DD", "YYYY-MM", "YYYY".
    var dateFormat: String? = nil
    /// How `month` is written: "number" (9), "macro" (sep), "name"
    /// ({September}), or "mixed".
    var monthFormat: String? = nil
    /// How a page range is dashed: "--", "en-dash" (–), "hyphen" (-), or "mixed".
    var pageRange: String? = nil
    /// "uuid", "author-year", or "other".
    var keys: String? = nil
    /// "as-published", "sentence", or "title" — only a declaration can
    /// say; the file cannot show it.
    var titleCase: String? = nil
    /// Fields that are no standard BibTeX or biblatex field, as the file
    /// uses them — a consumer knows to keep or drop them.
    var nonStandardFields: [String] = []
    /// "declared", "inspected", or "declared-and-inspected".
    var source: String? = nil

    var isEmpty: Bool {
        [dialect, encoding, nameOrder, nameSeparator, dateFields, dateFormat, monthFormat,
         pageRange, keys, titleCase].allSatisfy { $0 == nil } && nonStandardFields.isEmpty
    }

    /// The convention's keys, as the record writes them — invariant,
    /// never localized (§5.5).
    static let keysInOrder = ["dialect", "encoding", "nameOrder", "nameSeparator", "dateFields",
                              "dateFormat", "monthFormat", "pageRange", "keys", "titleCase"]

    private func value(_ key: String) -> String? {
        switch key {
        case "dialect": dialect
        case "encoding": encoding
        case "nameOrder": nameOrder
        case "nameSeparator": nameSeparator
        case "dateFields": dateFields
        case "dateFormat": dateFormat
        case "monthFormat": monthFormat
        case "pageRange": pageRange
        case "keys": keys
        case "titleCase": titleCase
        default: nil
        }
    }

    private mutating func set(_ key: String, _ newValue: String?) {
        switch key {
        case "dialect": dialect = newValue
        case "encoding": encoding = newValue
        case "nameOrder": nameOrder = newValue
        case "nameSeparator": nameSeparator = newValue
        case "dateFields": dateFields = newValue
        case "dateFormat": dateFormat = newValue
        case "monthFormat": monthFormat = newValue
        case "pageRange": pageRange = newValue
        case "keys": keys = newValue
        case "titleCase": titleCase = newValue
        default: break
        }
    }

    /// The record's `bibliography.conventions` object.
    init?(record raw: Any?) {
        guard let object = raw as? [String: Any] else { return nil }
        for key in Self.keysInOrder {
            if let text = object[key] as? String, !text.isEmpty { set(key, text) }
        }
        nonStandardFields = (object["nonStandardFields"] as? [String]) ?? []
        source = object["source"] as? String
        if isEmpty { return nil }
    }

    init() {}

    /// The record's object: only the conventions that are known.
    var record: [String: Any] {
        var out: [String: Any] = [:]
        for key in Self.keysInOrder { if let text = value(key) { out[key] = text } }
        if !nonStandardFields.isEmpty { out["nonStandardFields"] = nonStandardFields }
        if let source { out["source"] = source }
        return out
    }

    /// What the declaration says, checked against what the file shows:
    /// the file wins where they disagree, since it is what a consumer
    /// will parse, and each disagreement is named.
    func reconciled(withDeclared declared: BibTeXConventions?) -> (BibTeXConventions, [String]) {
        guard let declared else {
            var out = self
            out.source = isEmpty ? nil : "inspected"
            return (out, [])
        }
        var out = self
        var disagreements: [String] = []
        for key in Self.keysInOrder {
            let seen = value(key), said = declared.value(key)
            if let seen, let said, seen != said {
                disagreements.append("\(key): declared \(said), the file has \(seen)")
            } else if seen == nil, let said {
                out.set(key, said)
            }
        }
        if out.nonStandardFields.isEmpty { out.nonStandardFields = declared.nonStandardFields }
        out.source = isEmpty ? "declared" : "declared-and-inspected"
        return (out, disagreements)
    }

    /// Standard BibTeX and biblatex fields, plus the handful every tool
    /// writes (doi, url, isbn, issn, abstract, keywords).
    private static let standardFields: Set<String> = [
        "address", "annote", "author", "booktitle", "chapter", "crossref", "edition", "editor",
        "howpublished", "institution", "journal", "key", "month", "note", "number",
        "organization", "pages", "publisher", "school", "series", "title", "type", "volume",
        "year", "doi", "url", "isbn", "issn", "abstract", "keywords", "language",
        "journaltitle", "location", "date", "langid", "eprint", "eprinttype", "eprintclass",
        "urldate", "subtitle", "titleaddon", "origtitle", "origlanguage", "translator",
        "maintitle", "booksubtitle", "issue", "pagetotal", "addendum", "pubstate", "file",
    ]
    private static let biblatexOnly: Set<String> = [
        "journaltitle", "location", "date", "langid", "eprinttype", "eprintclass", "urldate",
        "titleaddon", "origtitle", "origlanguage", "maintitle", "booksubtitle", "pagetotal",
        "addendum", "pubstate",
    ]

    /// What a BibTeX text shows about how it is written. A convention the
    /// text does not exercise stays nil — an empty file says nothing.
    static func inspected(_ bibtex: String) -> BibTeXConventions {
        var out = BibTeXConventions()
        let entries = BibTeXParser.parse(bibtex)
        guard !entries.isEmpty else { return out }
        func verdict(_ seen: Set<String>) -> String? {
            seen.count > 1 ? "mixed" : seen.first
        }
        var names = Set<String>(), months = Set<String>(), pages = Set<String>()
        var keys = Set<String>(), extra = Set<String>(), dateFormats = Set<String>()
        var sawBiblatex = false, sawDate = false, sawYear = false
        for entry in entries {
            for field in entry.fields.keys {
                if biblatexOnly.contains(field) { sawBiblatex = true }
                if !standardFields.contains(field) { extra.insert(field) }
            }
            for field in ["author", "editor"] {
                for name in BibTeXParser.authorNames(inRaw: entry.raw, field: field) where !name.isLiteral {
                    let text = name.name.trimmingCharacters(in: .whitespaces)
                    if text.contains(",") { names.insert("family-given") }
                    else if text.contains(" ") { names.insert("given-family") }
                }
            }
            if let month = entry.fields["month"]?.trimmingCharacters(in: .whitespaces), !month.isEmpty {
                let bare = entry.raw.range(of: #"month\s*=\s*[A-Za-z]{3}\s*[,}\n]"#,
                                           options: .regularExpression) != nil
                months.insert(Int(month) != nil ? "number" : bare ? "macro" : "name")
            }
            if let range = entry.fields["pages"], range.contains(where: { "-–".contains($0) }) {
                pages.insert(range.contains("--") ? "--" : range.contains("–") ? "en-dash" : "hyphen")
            }
            if entry.fields["year"] != nil { sawYear = true }
            if let date = entry.fields["date"]?.trimmingCharacters(in: .whitespaces) {
                sawDate = true
                let pattern = [#"^\d{4}-\d{2}-\d{2}$"#: "YYYY-MM-DD", #"^\d{4}-\d{2}$"#: "YYYY-MM",
                               #"^\d{4}$"#: "YYYY"]
                dateFormats.insert(pattern.first { date.range(of: $0.key, options: .regularExpression) != nil }?
                    .value ?? "other")
            }
            let key = entry.key
            keys.insert(key.range(of: #"^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$"#,
                                  options: .regularExpression) != nil ? "uuid"
                        : key.range(of: #"^[A-Za-z]+[:_-]?\d{4}"#, options: .regularExpression) != nil
                            ? "author-year" : "other")
        }
        out.nameOrder = verdict(names)
        out.nameSeparator = entries.contains { ($0.fields["author"] ?? "").contains(" and ") } ? " and " : nil
        out.monthFormat = verdict(months)
        out.pageRange = verdict(pages)
        out.keys = verdict(keys)
        out.dateFields = sawDate && !sawYear ? "date" : sawYear && !sawDate ? "year-month"
            : sawDate ? "mixed" : nil
        out.dateFormat = verdict(dateFormats)
        out.dialect = sawBiblatex ? "biblatex" : "bibtex"
        let escapes = bibtex.range(of: #"\\['"`^~=.uvHckbdrt]\s*\{?[A-Za-z]|\{\\[a-zA-Z]"#,
                                   options: .regularExpression) != nil
        let unicode = bibtex.unicodeScalars.contains { $0.value > 127 }
        out.encoding = escapes && unicode ? "mixed" : escapes ? "latex" : unicode ? "utf-8" : "ascii"
        out.nonStandardFields = extra.sorted()
        return out
    }

    /// The conventions in words, for the Format sheet: "names Family,
    /// Given · months as numbers · pages 13-18 · UTF-8".
    var summary: String {
        var parts: [String] = []
        switch nameOrder {
        case "family-given": parts.append("names Family, Given")
        case "given-family": parts.append("names Given Family")
        case "mixed": parts.append("names in both orders")
        default: break
        }
        switch (dateFields, monthFormat) {
        case ("date", _): parts.append("dates as \(dateFormat ?? "ISO 8601")")
        case (_, "number"): parts.append("months as numbers")
        case (_, "macro"): parts.append("months as jan–dec macros")
        case (_, "name"): parts.append("months as names")
        case (_, "mixed"): parts.append("months written several ways")
        default: break
        }
        switch pageRange {
        case "--": parts.append("pages 13--18")
        case "en-dash": parts.append("pages 13–18")
        case "hyphen": parts.append("pages 13-18")
        case "mixed": parts.append("page ranges dashed several ways")
        default: break
        }
        if let encoding { parts.append(encoding == "latex" ? "accents as TeX escapes" : encoding.uppercased()) }
        if let dialect, dialect != "bibtex" { parts.append(dialect) }
        if !nonStandardFields.isEmpty {
            parts.append("non-standard fields: " + nonStandardFields.joined(separator: ", "))
        }
        return parts.joined(separator: " \u{00B7} ")
    }
}

/// double as the file name; legacy UUID ids are accepted as opaque strings.
nonisolated struct LiquidDoc: Identifiable, Hashable, Sendable {
    let format: String
    let id: String
    /// Settable so a rendering can correct it (the export sheet) without
    /// touching the stored document.
    var title: String
    let author: String
    let created: Date
    /// Settable so a conversion can move front matter out of the body
    /// into its fields (Profile 1.0 §5.3).
    var body: [Paragraph]?
    let links: [Link]
    let wraps: Wrapped?
    /// People this document is addressed to — "for the attention of".
    /// Plain names, readable by any person or system.
    var attention: [String] = []
    /// Human-assigned date (meeting date, historical date). When present it
    /// is what the document is listed, sorted, and filtered by; `created`
    /// remains the immutable timestamp the id derives from.
    var date: LiquidDate? = nil
    /// Produced by an AI on behalf of the author, who reviewed it and
    /// stands by it. `author` stays the human name — the one to cite and
    /// the one accountable.
    var aiOnBehalf: Bool = false
    /// Whose words these are, when they are not the author's own — the
    /// speaker a statement was lifted from a transcript for. `author`
    /// stays the person who made and exported the document; the named
    /// person is the one to credit for the content ("Exported by
    /// *author* on behalf of *name*").
    var onBehalfOf: String? = nil
    /// What kind of document this is, declared by the author at export so
    /// readers can triage without opening it. A lowercase token with an
    /// open vocabulary, like link rels: `DocumentType` names the
    /// recommended values, but unknown tokens are preserved verbatim,
    /// never dropped. Absent means unspecified.
    var documentType: String? = nil
    /// Where the document was made, when the producing device or app
    /// recorded it — a place name, free-form. Notes captured on the move
    /// (some by voice, outside Origami Text) carry one.
    var location: String? = nil
    /// Where the document came from, when it was imported from an online
    /// system — the canonical origin URL (a Seed hm:// address, a web
    /// page). Copy to Cite emits it as a rendition source (`vm-source-*`)
    /// so a citation can point back at the origin, at the paragraph.
    var sourceURL: String? = nil
    /// The paper's subtitle, when the source declares one apart from
    /// the title (LaTeX's \subtitle) — shown under the title in the
    /// exported front matter, carried through Visual-Meta.
    var subtitle: String? = nil
    /// The journal or proceedings the document is part of, when it
    /// declares one — "37th ACM Conference on Hypertext". Captured at
    /// import (LaTeX's \acmJournal/\acmConference, an EPUB's own
    /// metadata) and carried into the EPUB export's Visual-Meta, so
    /// the Library's Journals view can group by it.
    var publication: String? = nil
    /// The journal the paper is published in, when it goes to one rather
    /// than (or as well as) a proceedings. Set in the Format sheet; it
    /// makes the self-citation an `@article` with a `journal` field.
    var journal: String? = nil
    /// The document's own DOI, bare form ("10.1145/…"), when the source
    /// declared one (LaTeX's \acmDOI, an EPUB's Visual-Meta) — written
    /// into the EPUB export's Visual-Meta document info.
    var doi: String? = nil
    /// The authors' affiliations as printed — "Institution, City,
    /// Country" lines for the exported front matter — carried through
    /// the EPUB export's Visual-Meta.
    var affiliations: [String] = []
    /// The paper's own ACM Reference Format block, verbatim from the
    /// camera PDF — the publisher's self-citation, carried through
    /// Visual-Meta and printed in the exported front matter.
    var acmReference: String? = nil
    /// Each author's ORCID, keyed by name — rendered as the iD link on
    /// the exported author lines, carried through Visual-Meta.
    var authorORCIDs: [String: String] = [:]
    /// Each author's email, keyed by name — live mailto links on the
    /// exported author lines, carried through Visual-Meta.
    var authorEmails: [String: String] = [:]
    /// Each author's printed affiliation line, keyed by name — lets the
    /// exported front matter group name, affiliation and contact as the
    /// paper prints them.
    var authorAffiliations: [String: String] = [:]
    /// Every author of record, in printed order. `author` stays the
    /// single display string a list shows; this is what a front matter
    /// needs in order to place an affiliation against a person.
    var authors: [String] = []
    /// The abstract, as its own text rather than a body paragraph — so a
    /// renderer can place it where its template wants it.
    var abstract: String? = nil
    var keywords: [String] = []
    var isbn: String? = nil
    /// ACM CCS concepts, one per entry, as printed. Metadata for the
    /// same reason the abstract is: a two-column renderer has to *place*
    /// this block, and it cannot place a paragraph it can only find by
    /// looking for text that begins "CCS Concepts:".
    var ccsConcepts: [String] = []
    /// The paper's license and copyright block, as page 1 prints it
    /// lower left — the CC BY boilerplate with the paper's own DOI on
    /// its last line. Carried through Visual-Meta; the export renders
    /// it under the front matter with the CC badge.
    var license: String? = nil
    /// The licence as a URI — `dcterms:license` (profile §4.8). This is
    /// the actionable half: it can be compared and resolved, where the
    /// prose in `license` can only be read. Nil when the publication
    /// states its terms in words only, which pre-1.0 files always do.
    var licenseURI: String? = nil
    /// Defined Concepts — the document's glossary: a shared pool of
    /// nodes (id, name, definition) that spatial layouts arrange and
    /// citations attach to. Books and papers carry them; the EPUB
    /// export writes them into Visual-Meta.
    var concepts: [Concept] = []
    /// Named spatial arrangements of the concept/citation pool —
    /// positions only, x/y/z (z from XR sessions). How a node renders
    /// belongs to the reader, never the document.
    var layouts: [Layout] = []
    /// Connections between nodes of the concept/citation pool, as drawn
    /// on the source Map. Without them a layout is dots without lines.
    var mapConnections: [MapConnection] = []
    /// External citation records — see `Reference`.
    var references: [Reference] = []
    /// Live tables the body refers to by `Paragraph.tableID`. Values are
    /// pre-computed by the producer, so a read-only reader shows them
    /// as-is; formulas travel too, for the interactive path (see
    /// `Table.laTable()` → `LATable.recalculate()`).
    var tables: [Table] = []
    /// Binary assets (images) the body refers to by a markdown image marker
    /// `![alt](asset:<id>)`. Held with the document so authoring survives
    /// the text editor; the EPUB export writes each into `content/images/`
    /// and turns the marker into a `<figure><img>`.
    var assets: [Asset] = []
    /// The language and script the document's own values are written
    /// in, as a BCP 47 tag ("zh-Hans", "ru", "sr-Cyrl") — `dc:language`
    /// and the semantic record's `document.language`. Nil when the source
    /// never said; the exporter then detects it rather than assuming "en".
    var language: String? = nil
    /// Other representations of a front-matter value — a transliterated
    /// or translated title, a translated abstract — keyed by the value's
    /// invariant property name ("title", "subtitle", "abstract",
    /// "publication"). The value itself stays in its field, in the
    /// source's own language and script: an alternate never replaces it.
    var forms: [String: LanguageForms] = [:]
    /// The same for each author's name, keyed by the name as printed —
    /// "王小明" with "Wang Xiaoming" as its transliteration.
    var authorForms: [String: LanguageForms] = [:]
    /// How the incoming publication declared its BibTeX is written
    /// (profile §11.1), when it did. The exporter checks it against the
    /// BibTeX it writes and declares what that actually is.
    var bibliographyConventions: BibTeXConventions? = nil
    let fileURL: URL          // where it was loaded from (not part of JSON)

    /// A human-language value's language, and the other forms it has
    /// (Origami EPUB Profile 1.0 §5.5). Machine keys never change with
    /// the language; only values carry one.
    struct LanguageForms: Hashable, Sendable {
        /// The BCP 47 tag of the value itself, when it differs from, or
        /// is more exact than, the document's language.
        var lang: String? = nil
        var alternate: [Alternate] = []

        var isEmpty: Bool { (lang ?? "").isEmpty && alternate.isEmpty }

        /// One other representation and why it exists.
        struct Alternate: Hashable, Sendable {
            var value: String
            var lang: String?
            /// "transliteration", "translation" or "display" — an open
            /// vocabulary; an unknown relation is kept as written.
            var relation: String
        }

        /// The first alternate with this relation, optionally in this
        /// language.
        func first(_ relation: String, lang wanted: String? = nil) -> Alternate? {
            alternate.first { alternate in
                alternate.relation == relation
                    && (wanted == nil || alternate.lang == wanted)
            }
        }

        /// Sets (or, given an empty value, removes) the alternate with this
        /// relation and language, keeping every other one.
        mutating func set(_ value: String, lang: String?, relation: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            let index = alternate.firstIndex {
                $0.relation == relation && ($0.lang ?? "") == (lang ?? "")
            }
            if trimmed.isEmpty {
                if let index { alternate.remove(at: index) }
            } else if let index {
                alternate[index].value = trimmed
            } else {
                alternate.append(Alternate(value: trimmed, lang: lang, relation: relation))
            }
        }
    }

    /// The front-matter properties that can carry alternate forms.
    static let multilingualProperties = ["title", "subtitle", "abstract", "publication", "journal"]

    /// The instant the document is listed, sorted, and filtered by.
    var listedDate: Date { date?.sortDate ?? created }

    /// The date shown in bylines and rows.
    var listedDateText: String {
        date?.displayText ?? created.formatted(date: .abbreviated, time: .omitted)
    }

    /// Who the document files under wherever documents are grouped by
    /// person — author lists, circles, weaves, profiles. A letter posted
    /// on someone's behalf belongs to that someone; the poster stays the
    /// `author` of record, and identity logic (matching, muting, unread)
    /// keeps using the plain `author`.
    var creditedAuthor: String {
        if let onBehalfOf, !onBehalfOf.trimmingCharacters(in: .whitespaces).isEmpty,
           onBehalfOf.caseInsensitiveCompare(author) != .orderedSame {
            return onBehalfOf
        }
        return author
    }

    /// The byline as a reader should see it: AI production is never
    /// silent. Identity logic (matching, muting, attention) keeps using
    /// the plain `author`.
    var displayAuthor: String {
        if aiOnBehalf { return "AI on behalf of \(author)" }
        // One's own words need no declaration: a self-referential name
        // (the author lifted their own statement) stays silent.
        if let onBehalfOf, onBehalfOf.caseInsensitiveCompare(author) != .orderedSame {
            return "\(author) on behalf of \(onBehalfOf)"
        }
        return author
    }

    /// The recommended `documentType` vocabulary. Raw values are the
    /// lowercase tokens written to JSON and Visual-Meta; the vocabulary
    /// is open, so tokens beyond these are valid and kept as-is.
    enum DocumentType: String, CaseIterable, Hashable, Sendable {
        // Letters are the core kind: authored pieces in the community's
        // correspondence. A transcript is letters between people in a
        // meeting, assigned at import; an extract is a statement lifted
        // out of a transcript, assigned at lift; a letter is assigned at
        // export. The acts name the kinds — the author never files.
        // External is text from outside the community — an article, a
        // pasted email — declared when the document is created, optionally
        // on the original author's behalf.
        // A note is the desk's quickest kind: the author's own, often
        // captured in the moment — sometimes by voice, outside the app —
        // carrying a location where the capture had one.
        // A book is the long form: authored like a letter but living a
        // longer life, with its own place in the sidebar.
        case letter, note, book, rfc, personal, project, meeting, transcript, extract, article, external

        var displayName: String {
            switch self {
            case .letter: "Letter"
            case .note: "Note"
            case .book: "Book"
            case .rfc: "RFC"
            case .personal: "Personal"
            case .project: "Project"
            case .meeting: "Meeting"
            case .transcript: "Transcript"
            case .extract: "Extract"
            case .article: "Article"
            case .external: "External"
            }
        }
    }

    struct Paragraph: Identifiable, Hashable, Sendable {
        let id: String
        let heading: Int?
        var text: String
        /// Who said this — transcript attribution. The name also leads the
        /// text ("Name: …"), so a plain-text reader loses nothing; a reader
        /// with this field styles the name and hides the prefix, exactly as
        /// heading levels pair with # prefixes.
        var speaker: String? = nil
        /// When this element is a table, the identifier of the `Table` in
        /// the document's `tables` pool it stands for. The paragraph's
        /// `text` holds a pipe-table rendering as a plain-text fallback,
        /// so a reader without table support (or the raw editor) still
        /// shows the values; a reader with support renders the grid.
        var tableID: String? = nil
        /// The stretchtext block this paragraph folds into, when it is
        /// contracted detail rather than running text — consecutive
        /// paragraphs sharing an id fold together behind one `»` toggle.
        /// Recovered from the EPUB's `aside.ot-stretchtext-content`.
        var stretchID: String? = nil
        /// Groups consecutive paragraphs into one framed box — the
        /// print's tcolorbox/promptbox asides. The export wraps the
        /// group in <aside class="ot-box">.
        var boxID: String? = nil
        /// Where this paragraph came from (a transcription's page, a
        /// speaker's turn), when the document says.
        var provenance: String? = nil

        /// A copy with different words (and, when given, a different
        /// heading level) — the Editor's change. The id and every rider
        /// travel unchanged; the id above all, since annotations and
        /// citations anchor to it.
        func replacing(text newText: String,
                       heading newHeading: Int?? = nil) -> Paragraph {
            var copy = Paragraph(id: id,
                                 heading: newHeading ?? heading,
                                 text: newText)
            copy.speaker = speaker
            copy.tableID = tableID
            copy.stretchID = stretchID
            copy.provenance = provenance
            return copy
        }
    }

    /// One live table: a row-major grid of cells, each a pre-computed
    /// `value` and an optional spreadsheet `formula`. Mirrors the
    /// Visual-Meta `tables` entry and Author's `LATable`, but as a value
    /// type so `LiquidDoc` stays `Hashable`/`Sendable`. Bridge to the
    /// shared evaluator with `laTable()` when a cell is edited.
    struct Table: Identifiable, Hashable, Sendable {
        struct Cell: Hashable, Sendable {
            var value: String
            var formula: String? = nil
            /// A cell spanning this many columns (a header over a group);
            /// the cells it covers stay in the row, empty, so the grid
            /// stays rectangular. Nil is one column.
            var columnSpan: Int? = nil
        }
        /// Matches `Paragraph.tableID` and the body `<table data-table-id>`.
        let identifier: String
        var rowCount: Int
        var columnCount: Int
        /// Row-major: `cells[row][column]`.
        var cells: [[Cell]]
        /// How the writer showed it in a headset (13 Dec 2026, profile
        /// §7.6): "table" or "cube", and the cube's visual settings as JSON
        /// (`data-table-display`, `data-table-view`).
        var display: String? = nil
        var view: String? = nil
        var id: String { identifier }

        /// Columns of numbers or dates below the header — what a data cube
        /// can plot; two or more, and it can stand as one.
        var plottableColumns: Int {
            guard cells.count > 1 else { return 0 }
            let rows = cells.dropFirst().prefix(500)
            return (0..<columnCount).filter { column in
                let values = rows.compactMap { column < $0.count ? $0[column].value.trimmingCharacters(in: .whitespaces) : nil }
                    .filter { !$0.isEmpty }
                return !values.isEmpty && values.allSatisfy { Double($0) != nil || DatasetTable.decimalYear($0) != nil }
            }.count
        }
    }

    struct Link: Hashable, Sendable {
        let to: String
        let fragment: String?
        let rel: String?
        /// The citation's full BibTeX record — the link carries its own
        /// provenance (emitted into the Visual-Meta @{references} block).
        var bibtex: String? = nil
        /// Span scope, after Ted Nelson: the exact words within the target
        /// paragraph this link points at — the finest rung of the scope
        /// ladder (document, paragraph, span). Readers highlight the span
        /// where it occurs; where it doesn't, the paragraph scope stands.
        var span: String? = nil
    }

    struct Wrapped: Hashable, Sendable {
        let file: String
        let sha256: String
        let mediaType: String?
    }

    /// A binary asset (an image) carried with the document. The body refers
    /// to it by `![alt](asset:<id>)`; the id is stable so the reference and
    /// the exported file line up.
    struct Asset: Identifiable, Hashable, Sendable {
        let id: String
        /// The file name used inside the EPUB's `content/images/`.
        var filename: String
        /// e.g. "image/jpeg".
        var mediaType: String
        /// The bytes, base64-encoded so the asset lives in the JSON draft.
        var dataBase64: String
        /// Alt text, when known.
        var alt: String?
        /// The address a figure made from a view opens — the `href` of
        /// the `<a>` wrapping its `<img>` (ORIGAMI-FIGURE-LINKS-SPEC).
        /// Opaque: kept exactly as written, XML-unescaped and nothing
        /// more, so parameters this app doesn't know pass through.
        var link: String? = nil
        /// That `<a>`'s `data-citation-key`: the figure's own entry in
        /// the bibliography. Used for Show Reference, never to decide
        /// where the figure opens.
        var citationKey: String? = nil

        var data: Data? { Data(base64Encoded: dataBase64) }

        /// The link as a URL the system can open, when there is one.
        var linkURL: URL? {
            guard let link, !link.isEmpty else { return nil }
            return URL(string: link)
        }

        /// Whether the link names Interatlas: its link host (outside
        /// Liquid's `/liquid/` path on the same domain) or its own
        /// `interatlas:` scheme. Any other link is just a link.
        var linkOpensInteratlas: Bool { link.map(Self.opensInteratlas) ?? false }

        /// The figure's badge and menu item for its link.
        var linkActionTitle: String { Self.linkActionTitle(for: link ?? "") }

        /// The accessibility hint for a linked figure.
        var linkAccessibilityHint: String {
            linkOpensInteratlas ? "Opens in Interatlas" : "Opens link"
        }

        static func opensInteratlas(_ link: String) -> Bool {
            guard let url = URL(string: link) else { return false }
            if url.scheme?.lowercased() == "interatlas" { return true }
            return url.host?.lowercased() == "link.augmentedtext.com"
                && !url.path.lowercased().hasPrefix("/liquid/")
        }

        static func linkActionTitle(for link: String) -> String {
            opensInteratlas(link) ? "Open in Interatlas" : "Open Link"
        }

        /// True for a figure's packaged scene dataset —
        /// `data/<scene-id>.liquidinfo.json` (spec §2.4) — rather than
        /// an image the body shows.
        var isLiquidSceneResource: Bool {
            filename.lowercased().hasSuffix(".liquidinfo.json")
        }
    }

    /// The image media type an asset's file extension names — the
    /// importers' shared table (moved here from WordImporter so the
    /// visionOS target's EPUB import compiles).
    static func mediaType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "tif", "tiff": return "image/tiff"
        case "bmp": return "image/bmp"
        default: return "application/octet-stream"
        }
    }

    /// A spatial figure: the 3D model a body paragraph points at, with
    /// every fact the Origami EPUB states about it (the reading spec,
    /// `ORIGAMI-3D-MODEL-READ-SPEC.md`, 23 September 2026). The model's
    /// bytes never ride in the document — `path` points into the
    /// unpacked package and the published file stays where it is, so an
    /// extracted copy can be the writer's own bytes.
    struct SpatialFigure: Hashable, Sendable {
        /// `data-model-src`, relative to the unpacked package.
        var path: String
        /// The figure's words: its `<figcaption>`, or the poster's `alt`
        /// where there is no caption. Empty when the writer wrote no
        /// description — and empty is then what a reader must show, for
        /// a file name is not a description (spec §9).
        var alt: String = ""
        /// The poster asset standing as the figure's resting state.
        var posterID: String?
        /// `data-model-id` (`M-<uuid>`) — the model's own handle. The
        /// addressable anchor is the figure paragraph's id, not this.
        var modelID: String?
        /// One of the three media types Author emits (spec §2).
        var mediaType: String = "application/octet-stream"
        /// `data-model-filename`: the writer's own name for the file,
        /// and the name an extracted copy must carry (spec §10). The
        /// name inside the package (`model1.usdz`) is not it.
        var filename: String?
        /// The size of the file as published.
        var bytes: Int?
        /// `Y` or `Z`, trusted as stated rather than defaulted (§4.1) —
        /// a model arriving on its side is this area's commonest bug.
        var upAxis: String = "Y"
        /// Only ever `m`, and only ever alongside `extent` (§4.2).
        var units: String?
        /// The real-world bounding size in metres, `[x, y, z]`.
        var extent: [Double]?
        /// What the exporter reduced, in terms a reader can weigh.
        var reduced: String?
        /// The unreduced original's size in bytes.
        var sourceBytes: Int?
        /// Where the full-resolution original lives (a DOI or a URL).
        var source: String?

        /// Whether the document states a real-world size. Units and
        /// extent travel together or not at all, so a reader must never
        /// scale from one alone: telling a reader "metres" about a
        /// centimetre model builds a 100× object, which is the one
        /// failure worse than no scale at all.
        var statesRealWorldSize: Bool { units == "m" && extent?.count == 3 }

        /// The longest stated side, when the size is stated at all.
        var longestStatedSide: Double? {
            statesRealWorldSize ? extent?.max() : nil
        }

        /// Whether Apple's own 3D frameworks read these bytes. USD and
        /// Reality, yes. glTF is a published format they do not read, so
        /// it keeps its poster and says why, rather than standing an
        /// empty stage in the page (§11.5).
        var isNativelyRenderable: Bool {
            mediaType == "model/vnd.usdz+zip" || mediaType == "application/x-reality"
        }
    }

    /// The media type a model file's extension names — the three Author
    /// emits (spec §2), and `application/octet-stream` for anything
    /// else, which a reader treats as "cannot display" and keeps the
    /// poster for. Used only where the file states no media type; where
    /// it states one, that is what counts.
    static func modelMediaType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "usdz": return "model/vnd.usdz+zip"
        case "reality": return "application/x-reality"
        case "glb": return "model/gltf-binary"
        default: return "application/octet-stream"
        }
    }

    /// The one-line marker a spatial figure rides as in the body —
    /// `![caption](model:<path>?poster=…&up=Y&…)` — written by the EPUB
    /// importer and read back by `modelReference(in:)`. It degrades to
    /// plain text in anything that knows neither, which is the rule
    /// every marker in this format follows.
    static func modelMarker(for figure: SpatialFigure) -> String {
        var fields: [(String, String)] = []
        if let posterID = figure.posterID { fields.append(("poster", posterID)) }
        if let modelID = figure.modelID { fields.append(("id", modelID)) }
        fields.append(("type", figure.mediaType))
        if let filename = figure.filename { fields.append(("file", filename)) }
        if let bytes = figure.bytes { fields.append(("bytes", String(bytes))) }
        fields.append(("up", figure.upAxis))
        // Units and extent are written together or not at all, exactly
        // as the file states them.
        if figure.statesRealWorldSize, let extent = figure.extent {
            fields.append(("units", "m"))
            fields.append(("extent", extent.map { String(format: "%g", $0) }
                                           .joined(separator: " ")))
        }
        if let reduced = figure.reduced { fields.append(("reduced", reduced)) }
        if let sourceBytes = figure.sourceBytes {
            fields.append(("sourceBytes", String(sourceBytes)))
        }
        if let source = figure.source { fields.append(("source", source)) }
        let query = fields
            .map { "\($0.0)=\(markerEscaped($0.1))" }
            .joined(separator: "&")
        return "![\(figure.alt)](model:\(markerEscaped(figure.path, keeping: "/"))?\(query))"
    }

    /// Marker values are percent-escaped, so a file name carrying an
    /// ampersand cannot break the line it rides on.
    private static func markerEscaped(_ value: String, keeping extra: String = "") -> String {
        let allowed = CharacterSet.alphanumerics
            .union(CharacterSet(charactersIn: "-._~" + extra))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// The spatial figure a body paragraph points at, when the paragraph
    /// is a lone `![alt](model:…)` marker. Keys this reader does not
    /// know are ignored rather than refused, so a later Author can state
    /// more facts without breaking a reader already shipped (§12.1); a
    /// marker written before those facts existed still reads, its media
    /// type taken from the file's extension.
    static func modelReference(in text: String) -> SpatialFigure? {
        // Nearly every paragraph is words: only one opening "![" can be a
        // figure, so the rest never meet the regex (compiled per call).
        guard opensAsFigure(text) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(
            pattern: "^!\\[(.*)\\]\\(model:([^)?]+)(?:\\?([^)]*))?\\)$",
            options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(
                in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let altRange = Range(match.range(at: 1), in: trimmed),
              let pathRange = Range(match.range(at: 2), in: trimmed) else { return nil }
        var fields: [String: String] = [:]
        if let queryRange = Range(match.range(at: 3), in: trimmed) {
            for pair in trimmed[queryRange].split(separator: "&") {
                let halves = pair.split(separator: "=", maxSplits: 1)
                guard halves.count == 2 else { continue }
                let value = String(halves[1])
                fields[String(halves[0])] = value.removingPercentEncoding ?? value
            }
        }
        let path = String(trimmed[pathRange])
        let decodedPath = path.removingPercentEncoding ?? path
        let extent = fields["extent"]?
            .split(whereSeparator: \.isWhitespace)
            .compactMap { Double($0) }
        let statesSize = fields["units"] == "m" && extent?.count == 3
        return SpatialFigure(
            path: decodedPath,
            alt: String(trimmed[altRange]),
            posterID: fields["poster"],
            modelID: fields["id"],
            mediaType: fields["type"]
                ?? modelMediaType(forExtension: (decodedPath as NSString).pathExtension),
            filename: fields["file"],
            bytes: fields["bytes"].flatMap { Int($0) },
            upAxis: fields["up"] == "Z" ? "Z" : "Y",
            units: statesSize ? "m" : nil,
            extent: statesSize ? extent : nil,
            reduced: fields["reduced"],
            sourceBytes: fields["sourceBytes"].flatMap { Int($0) },
            source: fields["source"])
    }

    /// The asset id a body paragraph's text points at, when the paragraph is
    /// a lone image marker `![alt](asset:<id>)`. Returns the alt text too.
    static func imageReference(in text: String) -> (id: String, alt: String)? {
        guard opensAsFigure(text) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The alt is greedy: a caption may itself carry brackets (a
        // [cite:key] token from a figure credit) — the trailing
        // `](asset:…)` anchor disambiguates.
        guard let regex = try? NSRegularExpression(
            pattern: "^!\\[(.*)\\]\\(asset:([^)]+)\\)$",
            options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(
                in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let altRange = Range(match.range(at: 1), in: trimmed),
              let idRange = Range(match.range(at: 2), in: trimmed) else { return nil }
        return (String(trimmed[idRange]), String(trimmed[altRange]))
    }

    /// Whether the text, past any leading white space, opens "![" — the
    /// start every image and model reference shares, checked without
    /// trimming or a regex.
    // MARK: Datasets (profile §7.13, 4 Dec 2026)

    /// A dataset a body paragraph points at: a large table carried whole
    /// as its own file in the package — its title, size and columns as the
    /// writer stated them. Read only.
    struct DatasetFigure: Hashable, Sendable {
        struct Field: Hashable, Sendable, Codable {
            var name: String
            /// `number`, `date` or `text`.
            var kind: String
        }
        /// Relative to the unpacked package, as a model's is.
        var path: String
        var title: String
        /// `D-<UUID>`.
        var datasetID: String?
        var mediaType: String = "text/csv"
        var filename: String?
        var bytes: Int?
        var rows: Int?
        var fields: [Field] = []
        var source: String?
        /// The data's full citation as BibTeX, and as one line a person
        /// reads (profile §7.13.1, 5 Dec 2026: `data-dataset-citation`,
        /// `data-dataset-reference`).
        var citation: String?
        var reference: String?
        /// How the writer saved it to be seen — the cube's visual settings
        /// as JSON, by column name (`data-dataset-view`, 5 Dec 2026).
        var view: String?

        var isTabSeparated: Bool { mediaType == "text/tab-separated-values" || path.lowercased().hasSuffix(".tsv") }

        /// Whose data it is, in one line for the card and the cube: the
        /// writer's reference, else where it comes from.
        var credit: String? {
            if let reference, !reference.isEmpty { return reference }
            if let source, !source.isEmpty { return "Source: " + source }
            return nil
        }
    }

    /// The paragraph that stands for a dataset: `![title](dataset:path?…)`.
    static func datasetMarker(for figure: DatasetFigure) -> String {
        var fields: [(String, String)] = []
        if let id = figure.datasetID { fields.append(("id", id)) }
        fields.append(("type", figure.mediaType))
        if let filename = figure.filename { fields.append(("file", filename)) }
        if let bytes = figure.bytes { fields.append(("bytes", String(bytes))) }
        if let rows = figure.rows { fields.append(("rows", String(rows))) }
        if let json = try? JSONEncoder().encode(figure.fields), let text = String(data: json, encoding: .utf8) {
            fields.append(("fields", text))
        }
        if let source = figure.source { fields.append(("source", source)) }
        if let citation = figure.citation { fields.append(("citation", citation)) }
        if let reference = figure.reference { fields.append(("reference", reference)) }
        if let view = figure.view { fields.append(("view", view)) }
        let query = fields.map { "\($0.0)=\(markerEscaped($0.1))" }.joined(separator: "&")
        let title = figure.title.replacingOccurrences(of: "]", with: ")")
        return "![\(title)](dataset:\(markerEscaped(figure.path, keeping: "/"))?\(query))"
    }

    /// The dataset a paragraph is, when it is a lone dataset marker.
    static func datasetReference(in text: String) -> DatasetFigure? {
        guard opensAsFigure(text) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(
            pattern: "^!\\[(.*)\\]\\(dataset:([^)?]+)(?:\\?([^)]*))?\\)$",
            options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let titleRange = Range(match.range(at: 1), in: trimmed),
              let pathRange = Range(match.range(at: 2), in: trimmed) else { return nil }
        var fields: [String: String] = [:]
        if let queryRange = Range(match.range(at: 3), in: trimmed) {
            for pair in trimmed[queryRange].split(separator: "&") {
                let halves = pair.split(separator: "=", maxSplits: 1)
                guard halves.count == 2 else { continue }
                let value = String(halves[1])
                fields[String(halves[0])] = value.removingPercentEncoding ?? value
            }
        }
        let path = String(trimmed[pathRange])
        let columns = fields["fields"].flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode([DatasetFigure.Field].self, from: $0) } ?? []
        return DatasetFigure(
            path: path.removingPercentEncoding ?? path,
            title: String(trimmed[titleRange]),
            datasetID: fields["id"],
            mediaType: fields["type"] ?? "text/csv",
            filename: fields["file"],
            bytes: fields["bytes"].flatMap { Int($0) },
            rows: fields["rows"].flatMap { Int($0) },
            fields: columns,
            source: fields["source"],
            citation: fields["citation"],
            reference: fields["reference"],
            view: fields["view"])
    }

    static func opensAsFigure(_ text: String) -> Bool {
        var scalars = text.unicodeScalars.makeIterator()
        while let scalar = scalars.next() {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            return scalar == "!" && scalars.next() == "["
        }
        return false
    }

    /// A citation record: one work this document rests on, carried as
    /// verbatim BibTeX under a stable id that concepts'
    /// `citationIdentifiers`, spatial layouts, and the EPUB's citation
    /// pool all reference. Citations of *library* documents ride on
    /// `links` (which know their address); these are the external ones
    /// — books, papers, web pages.
    struct Reference: Identifiable, Hashable, Sendable {
        let id: String
        var bibtex: String
        /// The citation's display text as the author wrote it inline —
        /// "(Hegland 2025)" — carried by the EPUB import so the reader
        /// can show citations as written.
        var citedAs: String? = nil
        /// The entry's number in the source's visible reference list,
        /// when the file carries one — the numbered citation styles use it.
        var number: Int? = nil
        /// The cited work's language and its title's other forms — the
        /// BibTeX keeps the title in its own script; a translation or
        /// transliteration rides here (profile §9.5).
        var forms: LanguageForms? = nil
    }

    /// A Defined Concept: one node in the document's glossary. Ids are
    /// stable UUID strings — layouts and citations reference them.
    struct Concept: Identifiable, Hashable, Sendable {
        let id: String
        var name: String
        var description: String = ""
        /// User-written definition — separate from the AI description,
        /// compatible with Author's Defined Concept definition field.
        var userDefinition: String? = nil
        var tag: String? = nil
        /// Citation identifiers this concept rests on — citation node
        /// ids or origami addresses.
        var citationIdentifiers: [String] = []
        var urls: [String] = []
        /// The words the author's glossary links mark for this concept
        /// when they differ from its name ("accessible" for
        /// "Cognitive Accessibility") — found by following each link to
        /// the glossary entry, so the definition attaches where the
        /// author put it, not only where the name recurs.
        var markedForms: [String] = []
    }

    /// One named spatial arrangement of the shared node pool:
    /// featherweight, ids paired with coordinates and nothing else.
    struct Layout: Hashable, Sendable {
        struct Position: Hashable, Sendable {
            let id: String
            var x: Double
            var y: Double
            var z: Double
        }
        /// Referenced by inline `<n>` markers in body text.
        var index: Int
        var name: String
        var positions: [Position] = []
        /// The saved View's own identity in the source document, when it
        /// has one — exporters keep it rather than substituting indices.
        var sourceID: String? = nil
        /// A knowledge chandelier the author hung in this view (Author,
        /// 26 Nov 2026): the view record's `diagram.chandelier`.
        var chandelier: Chandelier? = nil
        /// The series' other volumes the author stood round this book
        /// (Author, 11 Dec 2026): the view record's `diagram.volumes`.
        var volumes: Volumes? = nil

        /// Each volume of the series, as the author stood it: metres from
        /// the reading's middle — x right, y up, z toward the reader — and
        /// a turn about the upright (its front along (sin yaw, 0, cos yaw)),
        /// with what the volume holds, so it reads without the volume here.
        struct Volumes: Hashable, Sendable {
            struct Volume: Hashable, Sendable {
                let id: String
                var documentID: String?
                var title: String
                var series: String?
                var number: Int?
                var year: String?
                var authors: [String]
                var articles: [String]
                var themes: [String]
                var themesByAI: Bool
                var citationCount: Int
                /// "Author, Title, Year".
                var citations: [String]
                var x: Double
                var y: Double
                var z: Double
                var yaw: Double
                /// "book", "card" or "block".
                var shape: String
                /// "#RRGGBB".
                var color: String
            }
            var volumes: [Volume]
        }

        /// Sections and concepts hung from the ceiling on lines, in
        /// metres from the crown — the point on the ceiling over the
        /// middle: x right and z toward the reader as the author hung it,
        /// `drop` down from the ceiling to the pendant's middle.
        struct Chandelier: Hashable, Sendable {
            struct Pendant: Hashable, Sendable {
                let id: String
                /// "concept" or "section".
                let kind: String
                /// The concept's id, or the section heading's stable id.
                let ref: String
                var x: Double
                var z: Double
                var drop: Double
                /// Another pendant's id; nil: the ceiling.
                var hangsFrom: String?
            }
            var ceiling: Double
            var pendants: [Pendant]
        }
    }

    /// One drawn connection between two nodes of the shared pool.
    struct MapConnection: Hashable, Sendable {
        let from: String
        let to: String
    }

    /// A copy with a different body (and, when given, a corrected
    /// title) — the Editor's working surface becoming a document again.
    /// Identity and every other field travel unchanged. When the struct
    /// gains a stored property, carry it here too: this is the one
    /// place a document is rebuilt around new content.
    func replacingBody(_ newBody: [Paragraph],
                       title newTitle: String? = nil) -> LiquidDoc {
        var copy = LiquidDoc(format: format, id: id,
                             title: newTitle ?? title, author: author,
                             created: created, body: newBody, links: links,
                             wraps: wraps, fileURL: fileURL)
        copy.attention = attention
        copy.date = date
        copy.aiOnBehalf = aiOnBehalf
        copy.onBehalfOf = onBehalfOf
        copy.documentType = documentType
        copy.location = location
        copy.sourceURL = sourceURL
        copy.publication = publication
        copy.doi = doi
        copy.concepts = concepts
        copy.layouts = layouts
        copy.mapConnections = mapConnections
        copy.references = references
        copy.tables = tables
        copy.assets = assets
        copy.language = language
        copy.forms = forms
        copy.authorForms = authorForms
        copy.bibliographyConventions = bibliographyConventions
        // The front matter (23 Oct 2026 — these had been left behind,
        // so a published copy lost its abstract and authors' details).
        copy.subtitle = subtitle
        copy.journal = journal
        copy.affiliations = affiliations
        copy.acmReference = acmReference
        copy.authorORCIDs = authorORCIDs
        copy.authorEmails = authorEmails
        copy.authorAffiliations = authorAffiliations
        copy.authors = authors
        copy.abstract = abstract
        copy.keywords = keywords
        copy.isbn = isbn
        copy.ccsConcepts = ccsConcepts
        copy.license = license
        copy.licenseURI = licenseURI
        return copy
    }

    static let knownFormat = "origami/0.1"
    /// The document file extension; also appears in user-facing text, so
    /// change the spots the compiler can't see when changing this.
    static let fileExtension = "origamitext"

    var isSidecar: Bool { wraps != nil }

    /// An `origami/0.x` version other than the one this app was written
    /// against. Still opened, but flagged with a warning badge.
    var hasUnfamiliarFormatVersion: Bool { format != Self.knownFormat }
}

nonisolated enum LiquidDocError: LocalizedError {
    case invalidJSON(String)
    case missingField(String)
    case unsupportedFormat(String)
    case invalidID(String)
    case invalidDate(String)
    case bothBodyAndWraps
    case missingBodyOrWraps
    case malformedParagraph(Int)

    var errorDescription: String? {
        switch self {
        case .invalidJSON(let detail): "Not valid JSON: \(detail)"
        case .missingField(let name): "Missing required field “\(name)”"
        case .unsupportedFormat(let format): "Unsupported format “\(format)”"
        case .invalidID(let value): "“\(value)” is not a valid document id"
        case .invalidDate(let value): "“\(value)” is not a valid ISO 8601 date"
        case .bothBodyAndWraps: "A document may have “body” or “wraps”, not both"
        case .missingBodyOrWraps: "A document needs either “body” or “wraps”"
        case .malformedParagraph(let index): "Paragraph \(index + 1) is missing its “id” or “text”"
        }
    }
}

extension LiquidDoc.Table {

    /// The shared, mutable `LATable` for this grid — the interactive path:
    /// edit a cell, `recalculate()`, then map back with `init(_:)`.
    func laTable() -> LATable {
        let table = LATable(identifier: identifier,
                            rows: max(1, rowCount),
                            columns: max(1, columnCount))
        for (rowIndex, row) in cells.enumerated() {
            for (columnIndex, cell) in row.enumerated() {
                table.setValue(cell.value, row: rowIndex, column: columnIndex)
                table.setFormula(cell.formula, row: rowIndex, column: columnIndex)
            }
        }
        return table
    }

    /// Snapshots a (possibly recomputed) `LATable` back into the value model.
    init(_ table: LATable) {
        self.init(identifier: table.identifier,
                  rowCount: table.rowCount,
                  columnCount: table.columnCount,
                  cells: table.cells.map { row in
                      row.map { Cell(value: $0.value, formula: $0.formula) }
                  })
    }
}

extension LiquidDoc {

    /// Tolerant decoding: unknown keys anywhere are ignored, `links` defaults
    /// to empty, and links whose `to` is not a usable id are skipped.
    nonisolated static func decode(data: Data, fileURL: URL) throws -> LiquidDoc {
        let raw: RawDoc
        do {
            raw = try JSONDecoder().decode(RawDoc.self, from: data)
        } catch {
            throw LiquidDocError.invalidJSON(error.localizedDescription)
        }

        guard let format = raw.format else { throw LiquidDocError.missingField("format") }
        guard format.hasPrefix("origami/0") else { throw LiquidDocError.unsupportedFormat(format) }
        guard let rawID = raw.id else { throw LiquidDocError.missingField("id") }
        let id = LiquidAddress.canonical(rawID)
        guard LiquidAddress.isValid(id) else { throw LiquidDocError.invalidID(rawID) }
        guard let title = raw.title else { throw LiquidDocError.missingField("title") }
        guard let author = raw.author else { throw LiquidDocError.missingField("author") }
        guard let createdString = raw.created else { throw LiquidDocError.missingField("created") }
        guard let created = parseISO8601(createdString) else { throw LiquidDocError.invalidDate(createdString) }

        switch (raw.body, raw.wraps) {
        case (.some, .some): throw LiquidDocError.bothBodyAndWraps
        case (nil, nil): throw LiquidDocError.missingBodyOrWraps
        default: break
        }

        let body: [Paragraph]? = try raw.body.map { rawParagraphs in
            try rawParagraphs.enumerated().map { index, rawParagraph in
                guard let paragraphID = rawParagraph.id, let text = rawParagraph.text else {
                    throw LiquidDocError.malformedParagraph(index)
                }
                // 0 is a Part (11 Dec 2026), the level above a chapter.
                let heading = rawParagraph.heading.map { min(max($0, 0), 3) }
                let speaker = rawParagraph.speaker?.trimmingCharacters(in: .whitespaces)
                let tableID = rawParagraph.tableID.flatMap { $0.isEmpty ? nil : $0 }
                return Paragraph(id: paragraphID, heading: heading, text: text,
                                 speaker: (speaker?.isEmpty ?? true) ? nil : speaker,
                                 tableID: tableID)
            }
        }

        let links: [Link] = (raw.links ?? []).compactMap { rawLink in
            guard let toString = rawLink.to else { return nil }
            let to = LiquidAddress.canonical(toString)
            guard LiquidAddress.isValid(to) else { return nil }
            return Link(to: to, fragment: rawLink.fragment, rel: rawLink.rel,
                        bibtex: rawLink.bibtex, span: rawLink.span)
        }

        var wraps: Wrapped?
        if let rawWraps = raw.wraps {
            guard let file = rawWraps.file else { throw LiquidDocError.missingField("wraps.file") }
            guard let sha256 = rawWraps.sha256 else { throw LiquidDocError.missingField("wraps.sha256") }
            wraps = Wrapped(file: file, sha256: sha256, mediaType: rawWraps.mediaType)
        }

        let attention = (raw.attention ?? [])
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        // Tolerant: an unparseable date is dropped, not fatal.
        let date = raw.date.flatMap(LiquidDate.init(isoString:))

        let onBehalfOf = raw.onBehalfOf
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { $0.isEmpty ? nil : $0 }

        // Open vocabulary: any token is kept, so a type this app has
        // never heard of survives a round trip through it.
        let documentType = raw.documentType
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .flatMap { $0.isEmpty ? nil : $0 }

        let location = raw.location
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { $0.isEmpty ? nil : $0 }

        let publication = raw.publication
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { $0.isEmpty ? nil : $0 }

        let sourceURL = raw.sourceURL
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { $0.isEmpty ? nil : $0 }

        // Tolerant, like links: a concept or position missing its
        // essentials is skipped, never fatal.
        let concepts: [Concept] = (raw.concepts ?? []).compactMap { rawConcept in
            guard let conceptID = rawConcept.id, let name = rawConcept.name else { return nil }
            return Concept(id: conceptID, name: name,
                           description: rawConcept.description ?? "",
                           tag: rawConcept.tag,
                           citationIdentifiers: rawConcept.citationIdentifiers ?? [],
                           urls: rawConcept.urls ?? [])
        }
        let layouts: [Layout] = (raw.layouts ?? []).enumerated().map { position, rawLayout in
            let positions = (rawLayout.positions ?? []).compactMap { rawPosition -> Layout.Position? in
                guard let positionID = rawPosition.id else { return nil }
                return Layout.Position(id: positionID, x: rawPosition.x ?? 0,
                                       y: rawPosition.y ?? 0, z: rawPosition.z ?? 0)
            }
            return Layout(index: rawLayout.index ?? position + 1,
                          name: rawLayout.name ?? "Layout \(position + 1)",
                          positions: positions,
                          sourceID: rawLayout.id)
        }

        let mapConnections: [MapConnection] = (raw.connections ?? []).compactMap { rawConnection in
            guard let from = rawConnection.from, let to = rawConnection.to else { return nil }
            return MapConnection(from: from, to: to)
        }

        let references: [Reference] = (raw.references ?? []).compactMap { rawReference in
            guard let referenceID = rawReference.id,
                  let bibtex = rawReference.bibtex?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !bibtex.isEmpty else { return nil }
            return Reference(id: referenceID, bibtex: bibtex)
        }

        let tables: [Table] = (raw.tables ?? []).compactMap { rawTable in
            guard let identifier = rawTable.identifier, !identifier.isEmpty else { return nil }
            let cells = (rawTable.cells ?? []).map { row in
                row.map { Table.Cell(value: $0.value ?? "", formula: $0.formula) }
            }
            return Table(identifier: identifier,
                         rowCount: rawTable.rowCount ?? cells.count,
                         columnCount: rawTable.columnCount ?? (cells.first?.count ?? 0),
                         cells: cells)
        }

        let assets: [Asset] = (raw.assets ?? []).compactMap { rawAsset in
            guard let assetID = rawAsset.id, !assetID.isEmpty,
                  let dataBase64 = rawAsset.dataBase64, !dataBase64.isEmpty else { return nil }
            return Asset(id: assetID,
                         filename: rawAsset.filename ?? "\(assetID)",
                         mediaType: rawAsset.mediaType ?? "application/octet-stream",
                         dataBase64: dataBase64,
                         alt: rawAsset.alt,
                         link: rawAsset.link,
                         citationKey: rawAsset.citationKey)
        }

        return LiquidDoc(format: format, id: id, title: title, author: author,
                         created: created, body: body, links: links, wraps: wraps,
                         attention: attention, date: date,
                         aiOnBehalf: raw.aiOnBehalf ?? false,
                         onBehalfOf: onBehalfOf,
                         documentType: documentType,
                         location: location,
                         sourceURL: sourceURL,
                         publication: publication,
                         concepts: concepts,
                         layouts: layouts,
                         mapConnections: mapConnections,
                         references: references,
                         tables: tables,
                         assets: assets,
                         fileURL: fileURL)
    }

    /// Some producers emit fractional seconds; try both. The formatters
    /// are made once — construction goes through ICU and this parser
    /// runs inside launch-time loops; ISO8601DateFormatter is
    /// thread-safe once configured.
    nonisolated(unsafe) private static let isoPlain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    nonisolated(unsafe) private static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated static func parseISO8601(_ string: String) -> Date? {
        Self.isoPlain.date(from: string) ?? Self.isoFractional.date(from: string)
    }

    // Raw shapes with every field optional so unknown keys and missing
    // fields surface as our own errors rather than DecodingError noise.
    private nonisolated struct RawDoc: Decodable {
        var format: String?
        var id: String?
        var title: String?
        var author: String?
        var created: String?
        var body: [RawParagraph]?
        var links: [RawLink]?
        var wraps: RawWrapped?
        var attention: [String]?
        var date: String?
        var aiOnBehalf: Bool?
        var onBehalfOf: String?
        var documentType: String?
        var location: String?
        var sourceURL: String?
        var publication: String?
        var concepts: [RawConcept]?
        var layouts: [RawLayout]?
        var connections: [RawConnection]?
        var references: [RawReference]?
        var tables: [RawTable]?
        var assets: [RawAsset]?
    }

    private nonisolated struct RawTable: Decodable {
        var identifier: String?
        var rowCount: Int?
        var columnCount: Int?
        var cells: [[RawTableCell]]?
    }

    private nonisolated struct RawTableCell: Decodable {
        var value: String?
        var formula: String?
    }

    private nonisolated struct RawAsset: Decodable {
        var id: String?
        var filename: String?
        var mediaType: String?
        var dataBase64: String?
        var alt: String?
        var link: String?
        var citationKey: String?
    }

    private nonisolated struct RawConnection: Decodable {
        var from: String?
        var to: String?
    }

    private nonisolated struct RawReference: Decodable {
        var id: String?
        var bibtex: String?
    }

    private nonisolated struct RawParagraph: Decodable {
        var id: String?
        var heading: Int?
        var text: String?
        var speaker: String?
        var tableID: String?
    }

    private nonisolated struct RawLink: Decodable {
        var to: String?
        var fragment: String?
        var rel: String?
        var bibtex: String?
        var span: String?
    }

    private nonisolated struct RawWrapped: Decodable {
        var file: String?
        var sha256: String?
        var mediaType: String?
    }

    private nonisolated struct RawConcept: Decodable {
        var id: String?
        var name: String?
        var description: String?
        var tag: String?
        var citationIdentifiers: [String]?
        var urls: [String]?
    }

    private nonisolated struct RawLayout: Decodable {
        struct RawPosition: Decodable {
            var id: String?
            var x: Double?
            var y: Double?
            var z: Double?
        }
        var index: Int?
        var name: String?
        var positions: [RawPosition]?
        var id: String?
    }
}

/// A concept aggregated across every document in the library — the same
/// name merges into one entry so the Concept Space shows one card per idea
/// regardless of how many documents discuss it.
///
/// Compatible in field shape with Author's Defined Concept: name,
/// description (AI), userDefinition (user's own words), category (tag).
struct MergedConcept: Identifiable, Hashable, Sendable {
    /// Stable key: name lowercased and trimmed — used as the ID.
    let id: String
    var name: String
    /// Best AI description found across source documents.
    var aiDescription: String
    /// User-written definition, persisted in ConceptOverrideStore.
    var userDefinition: String?
    /// Category: user override first, then the source tag.
    var category: String?
    var citationIdentifiers: [String]
    var urls: [String]
    /// The document IDs that contain this concept.
    var sourceDocIDs: [String]
    /// Keys of concepts that co-appear in ≥1 shared document.
    var relatedConceptIDs: [String]

    static func key(for name: String) -> String {
        name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Display name for a related-concept key.
    static func displayName(forKey key: String) -> String {
        guard let first = key.first else { return key }
        return first.uppercased() + key.dropFirst()
    }
}

nonisolated enum FileHasher {
    static func sha256Hex(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - A dataset's data (4 Dec 2026)

/// A dataset read from its file (profile §7.13): the header's names, the
/// rows as strings, and each column read as numbers where it is numbers
/// (a date column as decimal years), so a table can sort and a cube can
/// place without reading the strings again. Read off the main actor; read
/// only.
nonisolated final class DatasetTable: @unchecked Sendable {
    let fields: [LiquidDoc.DatasetFigure.Field]
    /// Row-major, every row as long as the header.
    let rows: [[String]]
    /// Per column: each row's value as a number, nil where it is none.
    let numbers: [[Double?]]

    var columnCount: Int { fields.count }

    init(fields: [LiquidDoc.DatasetFigure.Field], rows: [[String]]) {
        self.fields = fields
        self.rows = rows
        self.numbers = fields.indices.map { column in
            let isDate = fields[column].kind == "date"
            return rows.map { row in
                let value = row[column].trimmingCharacters(in: .whitespaces)
                if let number = Double(value) { return number }
                return isDate ? DatasetTable.decimalYear(value) : nil
            }
        }
    }

    /// The same table with some columns' numbers tried otherwise — a
    /// reader's what-if (profile §7.13.3, 5 Dec 2026): shown, never saved,
    /// the rows' words untouched.
    init(trying numbers: [[Double?]], in table: DatasetTable) {
        self.fields = table.fields
        self.rows = table.rows
        self.numbers = numbers
    }

    /// Each column's range and whether it is numeric, worked out once
    /// (8 Dec 2026): the cube's edge titles, axis labels and choosers ask
    /// on every redraw, and each answer walked the whole column. The table
    /// never changes once made, so neither does any answer.
    private let answersLock = NSLock()
    private var ranges: [Int: ClosedRange<Double>?] = [:]
    private var numeric: [Int: Bool] = [:]

    /// The column's numbers' least and greatest, nil when it has none.
    func range(of column: Int) -> ClosedRange<Double>? {
        answersLock.lock()
        if let known = ranges[column] { answersLock.unlock(); return known }
        answersLock.unlock()
        var low = Double.infinity, high = -Double.infinity
        for case let value? in numbers[column] {
            low = min(low, value)
            high = max(high, value)
        }
        let range = low <= high ? low...high : nil
        answersLock.lock()
        ranges[column] = .some(range)
        answersLock.unlock()
        return range
    }

    /// Whether a column can stand on an axis: numbers or dates.
    func isNumeric(_ column: Int) -> Bool {
        answersLock.lock()
        if let known = numeric[column] { answersLock.unlock(); return known }
        answersLock.unlock()
        var answer = fields[column].kind == "number" || fields[column].kind == "date"
        if !answer {
            var present = 0, missing = 0
            for value in numbers[column] {
                if value == nil { missing += 1 } else { present += 1 }
            }
            answer = present > 0 && missing < rows.count / 10
        }
        answersLock.lock()
        numeric[column] = answer
        answersLock.unlock()
        return answer
    }

    /// An ISO date as a decimal year: "2020-07" is 2020.5.
    static func decimalYear(_ text: String) -> Double? {
        let parts = text.prefix(10).split(separator: "-").compactMap { Double($0) }
        guard let year = parts.first, (1000...3000).contains(year) else { return nil }
        let month = parts.count > 1 ? parts[1] : 1
        let day = parts.count > 2 ? parts[2] : 1
        return year + (month - 1) / 12 + (day - 1) / 365
    }

    /// Reads a dataset's file: the header names it, every row after is
    /// data (RFC 4180 quoting; comma, or tab for a TSV). Columns the
    /// writer named are kept with the writer's kinds; a file without them
    /// is read for its own.
    static func load(url: URL, figure: LiquidDoc.DatasetFigure) -> DatasetTable? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { return nil }
        var records = parse(text, separator: figure.isTabSeparated ? "\t" : ",")
        guard !records.isEmpty else { return nil }
        let header = records.removeFirst().map { $0.trimmingCharacters(in: .whitespaces) }
        let width = header.count
        let rows = records.map { row -> [String] in
            row.count == width ? row : Array((row + Array(repeating: "", count: max(0, width - row.count))).prefix(width))
        }
        let fields: [LiquidDoc.DatasetFigure.Field] = header.enumerated().map { column, name in
            if column < figure.fields.count { return figure.fields[column] }
            let values = rows.prefix(2000).map { $0[column].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let kind = !values.isEmpty && values.allSatisfy({ Double($0) != nil }) ? "number" : "text"
            return .init(name: name.isEmpty ? "Column \(column + 1)" : name, kind: kind)
        }
        return DatasetTable(fields: fields, rows: rows)
    }

    /// Records of fields, quote-aware; a blank line is no record.
    static func parse(_ text: String, separator: Character) -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var quoted = false
        var iterator = (text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text).makeIterator()
        var pending: Character?
        func endRecord() {
            record.append(field)
            field = ""
            if !(record.count == 1 && record[0].isEmpty) { records.append(record) }
            record = []
        }
        while let c = pending ?? iterator.next() {
            pending = nil
            if quoted {
                if c == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(c)
                }
            } else if c == "\"" && field.isEmpty {
                quoted = true
            } else if c == separator {
                record.append(field)
                field = ""
            } else if c == "\n" || c == "\r\n" {
                endRecord()
            } else if c != "\r" {
                field.append(c)
            }
        }
        if !field.isEmpty || !record.isEmpty { endRecord() }
        return records
    }
}
