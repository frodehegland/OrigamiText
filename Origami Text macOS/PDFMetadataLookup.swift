// Metadata from online, for a PDF that carries no Visual-Meta (11 Dec 2026,
// Frode: "Build a system for checking online if it can find the metadata
// for a document that does not have visual-meta and ask user if it should be
// added. In settings this auto check should be possible to turn on and off
// and also whether it should be appended to the PDF or stored in JSON").
//
// What the PDF says of itself is looked for first — a DOI in its text, an
// arXiv id, else its title (the first page's largest type, or the title the
// file declares) — then asked of Crossref, arXiv and OpenAlex, as the old
// Reader asked them. A title is only trusted when the found work's title
// matches it closely and the years agree: a wrong record is worse than none.
//
// What is found is offered, never added unasked. Added, it is kept one of two
// ways (Settings ▸ PDF): as a Visual-Meta appendix page at the end of the PDF,
// as Reader 6.7 appended one — the PDF rewritten, a backup kept first, its
// marks carried to its new contents — or in the `<name>.reader.json` beside
// the PDF, the file the old Reader library kept for each PDF, merged with
// what it already holds. Either way the reading reads it back as Visual-Meta.
#if os(macOS)
import SwiftUI
import PDFKit
import AppKit

// MARK: - What was found

/// A work's metadata found online, as the BibTeX fields of a self-citation.
nonisolated struct PDFFoundMetadata: Sendable, Equatable, Identifiable {
    var id: String { entryType + (fields["doi"] ?? fields["title"] ?? "") }
    var entryType: String
    /// BibTeX field names: author ("A and B"), title, year, month, journal or
    /// booktitle, publisher, volume, number, pages, doi, url, isbn, issn,
    /// abstract.
    var fields: [String: String]
    /// Which service answered: Crossref, arXiv or OpenAlex.
    var source: String
    /// What the PDF was found by: its DOI, its arXiv id, or its title.
    var matchedBy: String

    var title: String { fields["title"] ?? "" }
    var authors: String { (fields["author"] ?? "").replacingOccurrences(of: " and ", with: ", ") }
    var venue: String? { fields["journal"] ?? fields["booktitle"] ?? fields["publisher"] }

    /// The citekey: the DOI when there is one (as Reader 6.7 keyed them),
    /// else the first author's family name and the year.
    var key: String {
        if let doi = fields["doi"], !doi.isEmpty { return doi }
        let family = (fields["author"] ?? "").components(separatedBy: " and ").first?
            .split(separator: " ").last.map(String.init) ?? "anon"
        return family.lowercased().filter { $0.isLetter } + (fields["year"] ?? "")
    }

    /// The self-citation, written as Visual-Meta writes it.
    var bibtex: String {
        let order = ["author", "editor", "title", "journal", "booktitle", "publisher", "year", "month",
                     "volume", "number", "pages", "doi", "url", "isbn", "issn", "abstract"]
        let names = order.filter { fields[$0]?.isEmpty == false }
            + fields.keys.filter { !order.contains($0) && fields[$0]?.isEmpty == false }.sorted()
        var lines = ["@\(entryType){\(key),"]
        for name in names {
            // Braces inside a value would end it early; none survive.
            let value = (fields[name] ?? "").replacingOccurrences(of: "{", with: "(")
                .replacingOccurrences(of: "}", with: ")")
            lines.append("\(name) = {\(value)},")
        }
        lines.append("}")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Looking it up

nonisolated enum PDFMetadataLookup {

    /// What the PDF says of itself that a service can be asked about.
    struct Identity: Sendable {
        var doi: String?
        var arxiv: String?
        var title: String?
        var year: String?
    }

    static let userAgent = "Reader/7.0 (https://futuretextlab.info; mailto:frode@hegland.com)"

    /// Read from the PDF, off the main thread.
    static func identity(of pdf: PDFDocument) -> Identity {
        var identity = Identity()
        identity.doi = PDFIdentity.doi(in: pdf, visualMetaDOI: nil)
        let opening = (0..<min(2, pdf.pageCount)).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
        // An arXiv download is named by its number ("2506.08872v1.pdf").
        let stem = pdf.documentURL?.deletingPathExtension().lastPathComponent ?? ""
        let named = stem.range(of: #"^\d{4}\.\d{4,5}(v\d+)?$"#, options: .regularExpression) != nil
            ? stem.replacingOccurrences(of: #"v\d+$"#, with: "", options: .regularExpression) : nil
        identity.arxiv = arxivID(in: opening) ?? named
        identity.title = layoutTitle(of: pdf) ?? declaredTitle(of: pdf)
        if let match = opening.range(of: #"\b(19|20)\d\d\b"#, options: .regularExpression) {
            identity.year = String(opening[match])
        }
        return identity
    }

    /// The work, found online; nil when nothing trustworthy turned up.
    static func lookUp(_ identity: Identity) async -> PDFFoundMetadata? {
        if let doi = identity.doi {
            if let found = await crossref(doi: doi) { return found }
            if let found = await openAlex(doi: doi) { return found }
        }
        if let arxiv = identity.arxiv, var found = await arxivRecord(arxiv) {
            // An arXiv paper since published: its journal record, by its DOI.
            if let doi = found.fields["doi"], let published = await crossref(doi: doi) {
                found = published
                found.matchedBy = "arXiv \(arxiv)"
            }
            return found
        }
        if let title = identity.title {
            if let found = await crossrefSearch(title: title, year: identity.year) { return found }
            if let found = await openAlexSearch(title: title, year: identity.year) { return found }
        }
        return nil
    }

    // MARK: Reading the PDF

    private static func arxivID(in text: String) -> String? {
        let patterns = [#"arXiv:\s*(\d{4}\.\d{4,5})(v\d+)?"#, #"arxiv\.org/abs/(\d{4}\.\d{4,5})"#]
        for pattern in patterns {
            guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { continue }
            return String(text[range])
        }
        return nil
    }

    /// The first page's largest type — on almost every paper, its title.
    private static func layoutTitle(of pdf: PDFDocument) -> String? {
        guard let attributed = pdf.page(at: 0)?.attributedString, attributed.length > 0 else { return nil }
        var largest: CGFloat = 0
        attributed.enumerateAttribute(.font, in: NSRange(location: 0, length: attributed.length)) { value, range, _ in
            guard let font = value as? NSFont else { return }
            let words = attributed.attributedSubstring(from: range).string
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if words.count >= 3, font.pointSize > largest { largest = font.pointSize }
        }
        guard largest > 0 else { return nil }
        var pieces: [String] = []
        var started = false
        attributed.enumerateAttribute(.font, in: NSRange(location: 0, length: attributed.length)) { value, range, stop in
            let size = (value as? NSFont)?.pointSize ?? 0
            let text = attributed.attributedSubstring(from: range).string
            if abs(size - largest) < 0.5 {
                pieces.append(text)
                started = true
            } else if started, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                stop.pointee = true
            }
        }
        let title = pieces.joined().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (12...300).contains(title.count) ? title : nil
    }

    /// The title the file declares, unless it is a word processor's or a
    /// file name's.
    private static func declaredTitle(of pdf: PDFDocument) -> String? {
        guard let title = (pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines), title.count >= 12 else { return nil }
        let lowered = title.lowercased()
        let junk = ["microsoft word", ".doc", ".pdf", ".tex", "untitled", "powerpoint"]
        return junk.contains(where: lowered.contains) ? nil : title
    }

    // MARK: Matching

    private static func tokens(_ text: String) -> Set<String> {
        Set(text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 })
    }

    /// The old Reader's test: the words of the two titles overlap closely
    /// (Jaccard ≥ 0.82), and the years, when both are known, within one.
    static func matches(_ wanted: String, _ found: String, wantedYear: String?, foundYear: String?) -> Bool {
        let a = tokens(wanted), b = tokens(found)
        guard !a.isEmpty, !b.isEmpty else { return false }
        let score = Double(a.intersection(b).count) / Double(a.union(b).count)
        guard score >= 0.82 else { return false }
        if let wantedYear, let foundYear, let w = Int(wantedYear), let f = Int(foundYear), abs(w - f) > 1 {
            // A year read from the first page is often a citation's: it
            // only rules out a match when the titles are less than certain.
            return score >= 0.95
        }
        return true
    }

    // MARK: Services

    private static func json(_ url: URL) async -> [String: Any]? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
    }

    private static func crossref(doi: String) async -> PDFFoundMetadata? {
        let path = doi.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? doi
        guard let url = URL(string: "https://api.crossref.org/works/\(path)?mailto=frode@hegland.com"),
              let message = await json(url)?["message"] as? [String: Any],
              var found = crossrefRecord(message) else { return nil }
        found.matchedBy = "DOI \(doi)"
        return found
    }

    private static func crossrefSearch(title: String, year: String?) async -> PDFFoundMetadata? {
        guard let url = URL(string: "https://api.crossref.org/works?query.bibliographic=\(encoded(title))&rows=5&mailto=frode@hegland.com"),
              let items = (await json(url)?["message"] as? [String: Any])?["items"] as? [[String: Any]] else { return nil }
        for item in items {
            guard var found = crossrefRecord(item),
                  matches(title, found.title, wantedYear: year, foundYear: found.fields["year"]) else { continue }
            found.matchedBy = "title"
            return found
        }
        return nil
    }

    private static func crossrefRecord(_ work: [String: Any]) -> PDFFoundMetadata? {
        func first(_ key: String) -> String? {
            (work[key] as? [String])?.first.map(clean) ?? (work[key] as? String).map(clean)
        }
        guard let title = first("title"), !title.isEmpty else { return nil }
        var fields: [String: String] = ["title": title]
        let authors = (work["author"] as? [[String: Any]] ?? []).compactMap { person -> String? in
            let name = [person["given"] as? String, person["family"] as? String].compactMap { $0 }.joined(separator: " ")
            return name.isEmpty ? person["name"] as? String : name
        }
        if !authors.isEmpty { fields["author"] = authors.joined(separator: " and ") }
        let issued = ((work["issued"] as? [String: Any])?["date-parts"] as? [[Int]])?.first
            ?? ((work["published"] as? [String: Any])?["date-parts"] as? [[Int]])?.first
        if let year = issued?.first { fields["year"] = String(year) }
        if let issued, issued.count > 1 { fields["month"] = String(issued[1]) }
        let type = work["type"] as? String ?? ""
        let entryType: String
        switch type {
        case "journal-article": entryType = "article"; fields["journal"] = first("container-title")
        case "proceedings-article": entryType = "inproceedings"; fields["booktitle"] = first("container-title")
        case "book", "monograph", "edited-book": entryType = "book"
        case "book-chapter", "book-section", "book-part": entryType = "incollection"; fields["booktitle"] = first("container-title")
        case "report": entryType = "techreport"
        case "dissertation": entryType = "phdthesis"
        default: entryType = "misc"; fields["howpublished"] = first("container-title")
        }
        fields["publisher"] = first("publisher")
        fields["volume"] = first("volume")
        fields["number"] = first("issue")
        fields["pages"] = first("page")
        fields["doi"] = first("DOI")
        fields["isbn"] = first("ISBN")
        fields["issn"] = first("ISSN")
        fields["url"] = first("URL")
        if let abstract = first("abstract") {
            fields["abstract"] = abstract.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        return PDFFoundMetadata(entryType: entryType, fields: fields.filter { !$0.value.isEmpty },
                                source: "Crossref", matchedBy: "")
    }

    private static func openAlex(doi: String) async -> PDFFoundMetadata? {
        guard let url = URL(string: "https://api.openalex.org/works/doi:\(encoded(doi))?mailto=frode@hegland.com"),
              let work = await json(url), var found = openAlexRecord(work) else { return nil }
        found.matchedBy = "DOI \(doi)"
        return found
    }

    private static func openAlexSearch(title: String, year: String?) async -> PDFFoundMetadata? {
        guard let url = URL(string: "https://api.openalex.org/works?search=\(encoded(title))&per-page=5&mailto=frode@hegland.com"),
              let results = await json(url)?["results"] as? [[String: Any]] else { return nil }
        for work in results {
            guard var found = openAlexRecord(work),
                  matches(title, found.title, wantedYear: year, foundYear: found.fields["year"]) else { continue }
            found.matchedBy = "title"
            return found
        }
        return nil
    }

    private static func openAlexRecord(_ work: [String: Any]) -> PDFFoundMetadata? {
        guard let title = (work["title"] as? String).map(clean), !title.isEmpty else { return nil }
        var fields: [String: String] = ["title": title]
        let authors = (work["authorships"] as? [[String: Any]] ?? []).compactMap {
            ($0["author"] as? [String: Any])?["display_name"] as? String
        }
        if !authors.isEmpty { fields["author"] = authors.joined(separator: " and ") }
        if let year = work["publication_year"] as? Int { fields["year"] = String(year) }
        if let doi = (work["doi"] as? String)?.replacingOccurrences(of: "https://doi.org/", with: "") { fields["doi"] = doi }
        let source = ((work["primary_location"] as? [String: Any])?["source"] as? [String: Any])?["display_name"] as? String
        let biblio = work["biblio"] as? [String: Any]
        fields["volume"] = biblio?["volume"] as? String
        fields["number"] = biblio?["issue"] as? String
        if let firstPage = biblio?["first_page"] as? String {
            fields["pages"] = [firstPage, biblio?["last_page"] as? String].compactMap { $0 }.joined(separator: "--")
        }
        let entryType: String
        switch work["type"] as? String ?? "" {
        case "article": entryType = (work["type_crossref"] as? String) == "proceedings-article" ? "inproceedings" : "article"
        case "book": entryType = "book"
        case "book-chapter": entryType = "incollection"
        case "dissertation": entryType = "phdthesis"
        default: entryType = "misc"
        }
        if let source { fields[entryType == "article" ? "journal" : "booktitle"] = source }
        return PDFFoundMetadata(entryType: entryType, fields: fields.filter { !$0.value.isEmpty },
                                source: "OpenAlex", matchedBy: "")
    }

    private static func arxivRecord(_ id: String) async -> PDFFoundMetadata? {
        guard let url = URL(string: "https://export.arxiv.org/api/query?id_list=\(id)&max_results=1") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        let xml = String(decoding: data, as: UTF8.self)
        guard let entryStart = xml.range(of: "<entry>") else { return nil }
        let entry = String(xml[entryStart.upperBound...])
        func tag(_ name: String, in text: String) -> String? {
            guard let open = text.range(of: "<\(name)"), let close = text.range(of: "</\(name)>", range: open.upperBound..<text.endIndex),
                  let end = text.range(of: ">", range: open.upperBound..<close.lowerBound) else { return nil }
            return clean(String(text[end.upperBound..<close.lowerBound]))
        }
        guard let title = tag("title", in: entry), !title.isEmpty else { return nil }
        var fields: [String: String] = ["title": title]
        var authors: [String] = []
        var rest = entry[...]
        while let open = rest.range(of: "<author>"), let close = rest.range(of: "</author>", range: open.upperBound..<rest.endIndex) {
            if let name = tag("name", in: String(rest[open.upperBound..<close.lowerBound])) { authors.append(name) }
            rest = rest[close.upperBound...]
        }
        if !authors.isEmpty { fields["author"] = authors.joined(separator: " and ") }
        if let published = tag("published", in: entry) {
            fields["year"] = String(published.prefix(4))
            let month = published.dropFirst(5).prefix(2)
            if let number = Int(month) { fields["month"] = String(number) }
        }
        fields["doi"] = tag("arxiv:doi", in: entry)
        fields["eprint"] = id
        fields["archiveprefix"] = "arXiv"
        fields["url"] = "https://arxiv.org/abs/\(id)"
        if let summary = tag("summary", in: entry) { fields["abstract"] = summary }
        return PDFFoundMetadata(entryType: "misc", fields: fields.filter { !$0.value.isEmpty },
                                source: "arXiv", matchedBy: "arXiv \(id)")
    }

    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Keeping it: the JSON beside the PDF

/// The `<name>.reader.json` beside a PDF — the file the old Reader library
/// kept for each PDF — carrying what the reader added. When the folder
/// cannot be written (Reader was given it read-only), Reader's own store
/// keeps it instead, by the PDF's contents.
nonisolated enum PDFReaderSidecar {
    static func besideURL(forPDFAt url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("reader.json")
    }

    static func storeURL(forContentHash hash: String) -> URL {
        PDFHighlightStore.folder.appendingPathComponent("\(hash).reader.json")
    }

    /// Writes the record; the place it went, or nil when neither could be
    /// written. Whatever the file already holds is kept.
    static func save(_ found: PDFFoundMetadata, forPDFAt url: URL, contentHash: String) -> URL? {
        for target in [besideURL(forPDFAt: url), storeURL(forContentHash: contentHash)] {
            var json = (try? Data(contentsOf: target))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            if json["schema"] == nil { json["schema"] = "reader-library-sidecar/0.2" }
            json["pdfFileName"] = url.lastPathComponent
            json["title"] = found.title
            if !found.authors.isEmpty { json["author"] = found.authors }
            if let year = found.fields["year"] { json["date"] = year }
            if let abstract = found.fields["abstract"] { json["abstract"] = abstract }
            json["bibtex"] = found.bibtex
            json["metadata"] = found.fields
            json["metadataSource"] = found.source
            json["matchedBy"] = found.matchedBy
            json["contentHash"] = contentHash
            json["addedBy"] = "Reader 7.0"
            json["addedAt"] = ISO8601DateFormatter().string(from: .now)
            guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) else { continue }
            try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? data.write(to: target, options: .atomic)) != nil { return target }
        }
        return nil
    }

    /// The record the reader added, read back as Visual-Meta: from beside
    /// the PDF, else from Reader's store. Only a record Reader wrote (one
    /// with `bibtex`) counts — the old library's cards were read from the
    /// PDF's own Visual-Meta, which the reading reads itself.
    static func harvest(forPDFAt url: URL, contentHash: String) -> PDFVisualMeta.Harvest? {
        for source in [besideURL(forPDFAt: url), storeURL(forContentHash: contentHash)] {
            guard let data = try? Data(contentsOf: source),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let bibtex = json["bibtex"] as? String,
                  let record = PDFVisualMeta.selfCitation(in: bibtex) else { continue }
            let from = (json["metadataSource"] as? String).map { "Added by the reader, from \($0)" }
                ?? "Added by the reader"
            return PDFVisualMeta.Harvest(record: record, annotations: [], fallbackTitle: nil, block: "",
                                         origin: "\(from) — kept in \(source.lastPathComponent)")
        }
        return nil
    }
}

// MARK: - Keeping it: appended to the PDF

/// A Visual-Meta appendix page added at the end of the PDF, in the shape
/// Reader 6.7 appended one: a heading, a word on what it is, and the block —
/// header and self-citation — set small. The PDF is rewritten in place after
/// a backup is taken, and read back to be sure the appendix is found.
nonisolated enum PDFVisualMetaAppender {
    enum Failure: LocalizedError {
        case unreadable, notWritable(String), notFoundAfterwards
        var errorDescription: String? {
            switch self {
            case .unreadable: "Reader could not read this PDF to add to it."
            case .notWritable(let detail): "Reader could not write the PDF (\(detail)). Open it again with File ▸ Open PDF… so Reader may change it — or choose \u{201C}In a JSON file beside the PDF\u{201D} in Settings ▸ PDF."
            case .notFoundAfterwards: "The appendix could not be read back from the PDF, so the PDF was put back as it was."
            }
        }
    }

    static func block(for found: PDFFoundMetadata) -> String {
        let citation = found.bibtex.components(separatedBy: "\n").map { $0.hasSuffix(",") ? $0 + "\u{00B6}" : $0 }
        return ([
            "@{visual-meta-start}",
            "@{visual-meta-header-start}",
            "@visual-meta{",
            "version = {1.1},\u{00B6}",
            "generator = {Reader 7.0},\u{00B6}",
            "appended-by-user-in = {Reader},\u{00B6}",
            "metadata-source = {\(found.source)},\u{00B6}",
            "}",
            "@{visual-meta-header-end}",
            "@{visual-meta-bibtex-self-citation-start}",
        ] + citation + [
            "@{visual-meta-bibtex-self-citation-end}",
            "@{visual-meta-end}",
        ]).joined(separator: "\n")
    }

    /// The appendix as PDF pages, the size of the document's last page.
    static func appendixPages(for found: PDFFoundMetadata, size: CGSize) -> PDFDocument? {
        let text = NSMutableAttributedString()
        let heading = NSFont(name: "Avenir-Medium", size: 18) ?? .boldSystemFont(ofSize: 18)
        let body = NSFont(name: "Avenir-Book", size: 10) ?? .systemFont(ofSize: 10)
        let small = NSFont(name: "Avenir-Book", size: 8) ?? .systemFont(ofSize: 8)
        text.append(NSAttributedString(string: "Visual-Meta Appendix\n\n", attributes: [.font: heading]))
        text.append(NSAttributedString(string: "This is where your document comes alive. The following small text is metadata added by the \u{2018}Reader\u{2019} software, found online (\(found.source)), so that this document carries a full citation of itself for any software that reads it. See Visual-Meta.info for more information.\n\n", attributes: [.font: body]))
        text.append(NSAttributedString(string: block(for: found), attributes: [.font: small]))

        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        let frameRect = box.insetBy(dx: 56, dy: 56)
        var location = 0
        repeat {
            context.beginPDFPage(nil)
            let path = CGPath(rect: frameRect, transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: location, length: 0), path, nil)
            CTFrameDraw(frame, context)
            let visible = CTFrameGetVisibleStringRange(frame)
            location += max(visible.length, 1)
            context.endPDFPage()
        } while location < text.length
        context.closePDF()
        return PDFDocument(data: data as Data)
    }

    /// Adds the appendix to the PDF at `url`. The PDF's bytes as they were
    /// go to Reader's store first; on any failure they are put back.
    static func append(_ found: PDFFoundMetadata, toPDFAt url: URL, contentHash: String) throws {
        guard let pdf = PDFDocument(url: url), let original = try? Data(contentsOf: url) else { throw Failure.unreadable }
        let size = pdf.page(at: pdf.pageCount - 1)?.bounds(for: .mediaBox).size ?? CGSize(width: 612, height: 792)
        guard let appendix = appendixPages(for: found, size: size) else { throw Failure.unreadable }
        for index in 0..<appendix.pageCount {
            if let page = appendix.page(at: index)?.copy() as? PDFPage { pdf.insert(page, at: pdf.pageCount) }
        }
        guard let data = pdf.dataRepresentation() else { throw Failure.unreadable }

        let backups = PDFHighlightStore.folder.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        try? original.write(to: backups.appendingPathComponent("\(contentHash).pdf"))
        do {
            // In place, not atomically: an atomic write needs the folder,
            // and Reader may only have been given the file.
            try data.write(to: url)
        } catch {
            throw Failure.notWritable(error.localizedDescription)
        }
        guard let written = PDFDocument(url: url), PDFVisualMeta.harvest(in: written) != nil else {
            try? original.write(to: url)
            throw Failure.notFoundAfterwards
        }
    }

    /// The marks, notes and page changes kept under the PDF's old contents
    /// carried to its new: every file in PDF Marks named for the old hash is
    /// copied under the new one (the old stay, harmless, for the backup).
    @MainActor
    static func carryMarks(from oldHash: String, to newHash: String) {
        let folder = PDFHighlightStore.folder
        guard oldHash != newHash,
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where name.hasPrefix(oldHash + ".") {
            let target = folder.appendingPathComponent(newHash + name.dropFirst(oldHash.count))
            guard !FileManager.default.fileExists(atPath: target.path) else { continue }
            try? FileManager.default.copyItem(at: folder.appendingPathComponent(name), to: target)
        }
        if let page = PDFReaderSettings.shared.lastPage(for: oldHash) {
            PDFReaderSettings.shared.setLastPage(page, for: newHash)
        }
    }
}

// MARK: - Asking

/// The question: here is what was found — shall it be added, and where?
struct PDFMetadataOfferView: View {
    let found: PDFFoundMetadata
    let onAdd: (_ intoPDF: Bool) -> Void
    let onDecline: (_ forever: Bool) -> Void

    @State private var intoPDF = PDFReaderSettings.shared.pdfMetadataIntoPDF
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Metadata Found Online").font(.headline)
            Text("This PDF carries no Visual-Meta. \(found.source) knows it, found by its \(found.matchedBy):")
                .font(.callout)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(found.title).font(.body.weight(.semibold))
                if !found.authors.isEmpty { Text(found.authors) }
                HStack(spacing: 6) {
                    if let year = found.fields["year"] { Text(year) }
                    if let venue = found.venue { Text(venue).italic() }
                }
                .foregroundStyle(.secondary)
                if let doi = found.fields["doi"] { Text("DOI \(doi)").font(.caption).foregroundStyle(.secondary) }
            }
            .textSelection(.enabled)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            Picker("Keep it", selection: $intoPDF) {
                Text("In a JSON file beside the PDF").tag(false)
                Text("In the PDF, as a Visual-Meta appendix page").tag(true)
            }
            .pickerStyle(.radioGroup)
            Text(intoPDF
                 ? "The PDF is rewritten with one page added at its end; a copy of it as it was is kept in Reader's store, and its highlights and notes go with it."
                 : "The PDF is left exactly as it is; the record goes in the \u{201C}.reader.json\u{201D} file of the same name beside it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Don\u{2019}t Ask for This PDF") { onDecline(true); dismiss() }
                Spacer()
                Button("Not Now", role: .cancel) { onDecline(false); dismiss() }
                Button("Add") { onAdd(intoPDF); dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
#endif
