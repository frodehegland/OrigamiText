//
//  HypertextCity.swift
//  Origami Text Vision
//
//  The ACM Hypertext Conference, 1987–2026, as an Information City (14 Dec
//  2026, Frode) — from Mark Anderson's citation dataset
//  (https://www.shoantel.com/citevis/index-ht.html): every proceedings item
//  a building, every conference a district, laid out from the centre in
//  the order the conferences were held, so the old town is 1987 and the
//  city grows outward year by year.
//
//  A paper's storeys are its pages; its footprint, how much it draws on
//  (its reference count); its links in the sky, its citations within the
//  conference. Keynotes are halls, panels and workshops meeting houses,
//  posters and demos stalls. A paper the reader holds on the shelf (by
//  DOI) stands lit.
//
//  The two files are fetched when the reader first chooses this city —
//  never at launch — and kept in Caches, so it opens offline after that.
//

import Foundation

nonisolated enum HypertextCity {
    static let source = URL(string: "https://www.shoantel.com/citevis/index-ht.html")!
    static let credit = "Data: Mark Anderson, ACM Hypertext Conference citation data, 1987\u{2013}2026 \u{00B7} shoantel.com/citevis"
    private static let base = "https://www.shoantel.com/citevis/data/"
    private static let files = ["All_HT_Conf_Items.json", "All_HT_Confs.json"]

    enum LoadError: LocalizedError {
        case unreadable
        var errorDescription: String? { "The Hypertext dataset could not be read." }
    }

    /// The facts the city needs from the reader's own library, gathered on
    /// the main actor.
    struct Shelf: Sendable {
        /// Bare lowercase DOI → the shelf record's id.
        let held: [String: String]
        let tags: OrigamiTags
    }

    /// The dataset's two files: from Caches when kept, else fetched and
    /// kept. `refresh` fetches them again.
    static func load(refresh: Bool = false) async throws -> (items: Data, confs: Data) {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("InformationCity", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var loaded: [Data] = []
        for name in files {
            let kept = folder.appendingPathComponent(name)
            if !refresh, let data = try? Data(contentsOf: kept), !data.isEmpty {
                loaded.append(data)
                continue
            }
            let (data, response) = try await URLSession.shared.data(from: URL(string: base + name)!)
            guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { throw LoadError.unreadable }
            try? data.write(to: kept, options: .atomic)
            loaded.append(data)
        }
        return (loaded[0], loaded[1])
    }

    /// The city, built from the dataset's files off the main actor.
    static func build(items itemsData: Data, confs confsData: Data, shelf: Shelf) throws -> CityData {
        guard let items = try JSONSerialization.jsonObject(with: itemsData) as? [[String: Any]],
              let confs = try JSONSerialization.jsonObject(with: confsData) as? [[String: Any]]
        else { throw LoadError.unreadable }

        // The conferences, in the order they were held: their short titles
        // name the districts, their places stand under the names.
        struct Conference { let name: String; let place: String; let start: String }
        var conferences: [String: Conference] = [:]
        for conf in confs {
            let id = string(conf["id"])
            guard !id.isEmpty else { continue }
            let short = string(conf["shorttitle"])
            let year = string(conf["year"])
            let location = string(conf["location"])
            // "Chapel Hill, North Carolina, USA" → "Chapel Hill"; a virtual
            // year says so.
            var place = location.split(separator: ",").first.map(String.init) ?? location
            if (conf["virtual"] as? Bool) == true { place += " (virtual)" }
            conferences[id] = Conference(name: short.isEmpty ? year : short, place: place,
                                         start: string(conf["startdate"]).isEmpty ? year : string(conf["startdate"]))
        }

        let roofs = RoofMatcher(shelf.tags)
        let ids = items.map { string($0["id"]) }
        let indexOf = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var books: [CityBook] = []
        var order: [String] = []
        for item in items {
            let id = string(item["id"])
            let title = string(item["articletitle"])
            let type = string(item["articletype"])
            let year = Int(string(item["year"]))
            let conference = conferences[string(item["conferenceid"])]
            let authors = (item["authors"] as? [Any] ?? []).map { string($0) }.filter { !$0.isEmpty }
            let keywords = (item["keywordlist"] as? [Any] ?? []).map { string($0) }
            let pages = Int(string(item["numpages"])) ?? 0
            let references = (item["refcount"] as? Int) ?? Int(string(item["refcount"])) ?? 0
            let cites = (item["cites"] as? [Any] ?? []).map { string($0) }
            let citedBy = (item["citedby"] as? [Any] ?? []).map { string($0) }
            let doiURL = string(item["doiurl"])
            let doi = bareDOI(doiURL)
            var abstract = string(item["abstract"])
            if abstract.hasPrefix("[") { abstract = "" }
            let shape = Shape(type)
            let held = doi.flatMap { shelf.held[$0.lowercased()] }

            var storeys = min(max(pages, 1), CityData.maxStoreys)
            if let cap = shape.storeyCap { storeys = min(storeys, cap) }
            // Footprint by references, the square root so the long lists
            // do not swamp the city.
            let side = min(max(0.014 + 0.0024 * Float(Double(references).squareRoot()), 0.016), 0.05) * shape.width

            var book = CityBook(
                id: id, title: title, author: authors.joined(separator: ", "),
                authors: authors, year: year,
                district: conference?.name ?? (year.map(String.init) ?? "Unknown"),
                words: 0, storeys: storeys,
                // A paper the reader holds stands lit, every storey.
                litStoreys: held == nil ? [] : Set(0..<storeys),
                roofColors: roofs.colors(keywords: keywords, title: title, abstract: abstract),
                house: false, pinned: false, toRead: false,
                inDegree: citedBy.count)
            book.linksTo = cites.compactMap { indexOf[$0] }.sorted()
            book.linkedFrom = citedBy.compactMap { indexOf[$0] }.sorted()
            book.side = side
            book.kind = type.isEmpty ? nil : type
            book.doi = doi
            book.abstract = abstract.isEmpty ? nil : abstract
            book.heldID = held
            books.append(book)
            // Within a conference: by its order in the proceedings.
            order.append("\(conference?.start ?? string(item["year"]))-\(String(format: "%05d", Int(string(item["articlenumber"])) ?? 0))")
        }

        let districtOrder = conferences.values.sorted { $0.start < $1.start }.map(\.name)
        let details = Dictionary(conferences.values.map { ($0.name, $0.place) }, uniquingKeysWith: { first, _ in first })
        return CityData.assemble(books, order: order, districtOrder: districtOrder,
                                 districtDetails: details,
                                 // A conference's landmark is a paper cited ten
                                 // times or more within the series.
                                 districtLandmarkMinimum: 10)
    }

    /// The tags' matching as `OrigamiTags.matching` reads it — a tag word
    /// standing whole in the keywords, title or abstract — done with word
    /// sets rather than a regular expression per word (that took forty
    /// seconds over the 1,696 items).
    private struct RoofMatcher {
        let tags: [(color: String, words: [[Substring]], phrases: Set<String>)]

        init(_ tags: OrigamiTags) {
            self.tags = tags.tags.filter(\.isOn).map { tag in
                let words = tag.words.map { Self.tokens($0.lowercased()) }.filter { !$0.isEmpty }
                return (tag.color, words, Set(tag.words.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }))
            }
        }

        func colors(keywords: [String], title: String, abstract: String) -> [String] {
            let keywordSet = Set(keywords.map { $0.lowercased().trimmingCharacters(in: .whitespaces) })
            // Every run of one to four words in the text and the keywords.
            var runs: Set<String> = []
            for text in [title + "\n" + abstract] + keywords {
                let words = Self.tokens(text.lowercased())
                for start in words.indices {
                    for length in 1...4 where start + length <= words.count {
                        runs.insert(words[start..<(start + length)].joined(separator: " "))
                    }
                }
            }
            return tags.filter { tag in
                !tag.phrases.isDisjoint(with: keywordSet)
                    || tag.words.contains { runs.contains($0.joined(separator: " ")) }
            }.map(\.color)
        }

        private static func tokens(_ text: String) -> [Substring] {
            text.split { !($0.isLetter || $0.isNumber) }
        }
    }

    /// What kind of building an item is: its width and its storey cap.
    private struct Shape {
        let width: Float
        let storeyCap: Int?

        init(_ type: String) {
            switch type.lowercased() {
            case "keynote", "invited talk":
                // A civic hall: broad and low.
                width = 1.7; storeyCap = 3
            case "panel", "workshop", "tutorial", "technical briefing", "cultural briefing", "case study":
                // A meeting house.
                width = 1.35; storeyCap = 2
            case "poster", "demo", "video", "late abstract", "extended abstract",
                 "consortium abstract", "posters and demos", "exhibit", "addendum":
                // A stall in the market.
                width = 0.8; storeyCap = 1
            default:
                width = 1; storeyCap = nil
            }
        }
    }

    /// "https://dl.acm.org/doi/10.1145/317426.317427" → "10.1145/317426.317427".
    static func bareDOI(_ url: String) -> String? {
        guard let range = url.range(of: "10.") else { return nil }
        let doi = String(url[range.lowerBound...]).trimmingCharacters(in: .whitespaces)
        return doi.isEmpty ? nil : doi
    }

    private static func string(_ value: Any?) -> String {
        switch value {
        case let text as String: return text.trimmingCharacters(in: .whitespacesAndNewlines)
        case let number as NSNumber: return number.stringValue
        default: return ""
        }
    }
}
