//
//  FindData.swift
//  Origami Text Vision
//
//  Find Data (7 Dec 2026, Frode: "in the cube, the user needs to be able to
//  load almost any data"): a panel summoned by the Find Data chit on the
//  left arm. One search across sources — Our World in Data's charts,
//  Wikidata's kinds of thing, the datasets saved before, a link — and
//  Ask Wikidata in Words, where the chosen model writes the query (only the
//  query: the numbers come from Wikidata, never from the model). Whatever
//  is fetched is saved as a CSV, with a record of whose it is and how it
//  was got, in Datasets/ in the community folder (and a mirror here), so
//  it reopens offline and the Mac sees it; then it stands as a data cube.
//

#if os(visionOS)
import SwiftUI
import RealityKit

// MARK: - What is found

/// One dataset found: where it is from, what it is, and how to fetch it.
nonisolated struct FoundData: Identifiable, Hashable, Sendable {
    enum Source: String, CaseIterable, Codable, Sendable {
        case owid, wikidata, saved, link, asked

        var title: String {
            switch self {
            case .owid: "Our World in Data"
            case .wikidata: "Wikidata"
            case .saved: "Saved"
            case .link: "Link"
            case .asked: "Asked of Wikidata"
            }
        }

        var symbol: String {
            switch self {
            case .owid: "globe.europe.africa"
            case .wikidata: "square.grid.3x3"
            case .saved: "tray.full"
            case .link: "link"
            case .asked: "text.bubble"
            }
        }

        /// The sources a search asks, each a chip in the panel.
        static let searched: [Source] = [.owid, .wikidata, .saved]
    }

    var id: String { source.rawValue + ":" + address }
    let source: Source
    var title: String
    var detail: String = ""
    /// A line under it: how much, whose.
    var note: String = ""
    /// How to fetch it: OWID's chart address, a Wikidata kind's Q-id, a
    /// saved file's name, a link.
    var address: String
}

/// How a saved dataset was got — beside its CSV in Datasets/.
nonisolated struct FoundDataRecord: Codable, Sendable {
    var title: String
    var source: FoundData.Source
    var address: String
    var credit: String
    /// The query that fetched it (Wikidata), to fetch it again.
    var query: String?
    /// The words asked, for Ask in Words.
    var asked: String?
    var retrieved: Date
    var rows: Int
    var columns: Int
}

/// A fetch's result, before it is saved and stood.
nonisolated struct FetchedData: Sendable {
    var title: String
    var credit: String
    var table: DatasetTable
    var query: String?
}

nonisolated enum FindDataError: LocalizedError, Sendable {
    case unreachable(String)
    case refused(String, String)
    case empty(String)

    var errorDescription: String? {
        switch self {
        case .unreachable(let host): "\(host) could not be reached."
        case .refused(let host, let why): "\(host) said: \(why)"
        case .empty(let what): what
        }
    }
}

// MARK: - The store

@MainActor
@Observable
final class FindData {
    static let shared = FindData()

    /// The panel stands under its own root, which a cube's clearing leaves.
    @ObservationIgnored let root = Entity()
    static let rootName = "findData"

    var query = ""
    /// The sources searched; every one offered, each can be set aside.
    var sources: Set<FoundData.Source> = Set(FoundData.Source.searched)
    var results: [FoundData] = []
    /// Per source, why nothing came (unreachable, nothing found).
    var sourceNotes: [FoundData.Source: String] = [:]
    var searching = false
    /// What is being fetched, said in the panel; and what went wrong.
    var working: String?
    var problem: String?
    /// The query the model wrote for Ask in Words, shown as it ran.
    var askedQuery: String?
    private(set) var panelOpen = false
    @ObservationIgnored private var panel: Entity?

    /// The community folder and the reader's head — set by the room.
    @ObservationIgnored var community: () -> URL? = { nil }
    @ObservationIgnored var headPose: () -> (position: SIMD3<Float>, forward: SIMD3<Float>)? = { nil }

    static let folderName = "Datasets"
    static let rowLimit = 50_000
    nonisolated static let userAgent = "OrigamiText/1.1 (https://github.com/frodehegland/OrigamiText; mailto:frode@hegland.com)"

    private init() {
        root.name = Self.rootName
    }

    // MARK: The panel

    /// The panel before the reader, a little right of ahead (the Tray
    /// stands left), or put away.
    func togglePanel() {
        if panelOpen {
            panel?.removeFromParent()
            panel = nil
            panelOpen = false
            return
        }
        let head = headPose()
        let entity = Entity()
        entity.name = "findDataPanel"
        entity.components.set(ViewAttachmentComponent(rootView: FindDataPanel()))
        entity.components.set(BillboardComponent())
        var forward = head?.forward ?? [0, 0, -1]
        forward.y = 0
        forward = simd_length(forward) > 1e-3 ? simd_normalize(forward) : [0, 0, -1]
        let right = SIMD3<Float>(-forward.z, 0, forward.x)
        entity.position = (head?.position ?? [0, 1.5, 0]) + forward * 0.7 + right * 0.3 + [0, -0.12, 0]
        root.addChild(entity)
        panel = entity
        panelOpen = true
        if results.isEmpty { Task { await search() } }
    }

    // MARK: Searching

    /// Every chosen source asked at once; the saved datasets always listed
    /// when nothing is typed.
    func search() async {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sources = sources
        let shared = community()
        searching = true
        problem = nil
        sourceNotes = [:]
        defer { searching = false }
        var found: [FoundData] = []
        if let link = URL(string: words), let scheme = link.scheme, ["http", "https"].contains(scheme.lowercased()) {
            found.append(FoundData(source: .link, title: link.lastPathComponent.isEmpty ? (link.host ?? words) : link.lastPathComponent,
                                   detail: "A table at this link: CSV, TSV or JSON", note: link.host ?? "", address: words))
        } else {
            async let owid: Result<[FoundData], Error> = sources.contains(.owid) && !words.isEmpty
                ? Self.capture { try await Self.searchOWID(words) } : .success([])
            async let wikidata: Result<[FoundData], Error> = sources.contains(.wikidata) && !words.isEmpty
                ? Self.capture { try await Self.searchWikidataKinds(words) } : .success([])
            async let saved = sources.contains(.saved) ? Self.savedDatasets(matching: words, shared: shared) : []
            for (source, result) in [(FoundData.Source.owid, await owid), (.wikidata, await wikidata)] {
                switch result {
                case .success(let items):
                    found += items
                    if items.isEmpty, sources.contains(source), !words.isEmpty { sourceNotes[source] = "Nothing found." }
                case .failure(let error):
                    sourceNotes[source] = error.localizedDescription
                }
            }
            let savedItems = await saved
            if savedItems.isEmpty, sources.contains(.saved) {
                sourceNotes[.saved] = words.isEmpty ? "Nothing saved yet." : "Nothing saved matches."
            }
            found += savedItems
        }
        // The typed words may have changed meanwhile: the latest search wins.
        guard words == query.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        results = found
    }

    @concurrent nonisolated private static func capture<T: Sendable>(_ work: @Sendable () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    // MARK: Opening

    /// Fetched (or read, when saved), saved, and stood as a cube.
    func open(_ found: FoundData) async {
        guard working == nil else { return }
        problem = nil
        working = found.source == .wikidata
            ? "Fetching every \(found.title) from Wikidata — this can take half a minute…"
            : "Fetching \(found.title)…"
        defer { working = nil }
        let shared = community()
        do {
            let fetched: FetchedData
            switch found.source {
            case .owid: fetched = try await Self.fetchOWID(found)
            case .wikidata: fetched = try await Self.fetchWikidataKind(found)
            case .link: fetched = try await Self.fetchLink(found)
            case .saved, .asked: fetched = try await Self.readSaved(found.address, shared: shared)
            }
            let name = found.source == .saved || found.source == .asked
                ? found.address : Self.fileName(for: found)
            if found.source != .saved && found.source != .asked {
                await Self.save(fetched, as: name, source: found.source, address: found.address,
                                asked: nil, shared: shared)
            }
            stand(fetched, name: name)
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Ask Wikidata in Words: the model writes a query, Wikidata answers;
    /// a query that fails or finds nothing goes back to the model with why,
    /// twice at most.
    func ask() async {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, working == nil else { return }
        problem = nil
        askedQuery = nil
        working = "Asking the model for a Wikidata query…"
        defer { working = nil }
        let shared = community()
        var prompt = "Data wanted: \(words)"
        var lastProblem = ""
        for _ in 0..<3 {
            let written: String
            let modelName: String
            do {
                let answer = try await OrigamiLLM.shared.respond(instructions: Self.sparqlInstructions, to: prompt)
                written = Self.sparqlFrom(answer.text)
                modelName = answer.modelName
            } catch {
                problem = "The model could not write a query: \(error.localizedDescription)"
                return
            }
            askedQuery = written
            working = "Running the model\u{2019}s query on Wikidata…"
            do {
                let table = try await Task.detached(priority: .userInitiated) {
                    try await Self.runSPARQL(written, names: [:], foldBy: nil)
                }.value
                guard !table.rows.isEmpty else {
                    lastProblem = "The query ran but found nothing."
                    prompt = "Data wanted: \(words)\n\nThis query found no rows:\n\(written)\n\nWrite a corrected query that finds the data."
                    working = "Nothing found; asking the model again…"
                    continue
                }
                let title = words.prefix(1).uppercased() + words.dropFirst()
                let fetched = FetchedData(
                    title: String(title),
                    credit: "Wikidata (CC0), by a query \(modelName) wrote for \u{201C}\(words)\u{201D}, retrieved \(Self.today)"
                        + Self.capNote(table),
                    table: table, query: written)
                let name = "asked-" + Self.slug(words)
                await Self.save(fetched, as: name, source: .asked, address: name, asked: words, shared: shared)
                stand(fetched, name: name)
                return
            } catch {
                lastProblem = error.localizedDescription
                prompt = "Data wanted: \(words)\n\nThis query failed:\n\(written)\n\nWikidata said: \(String(lastProblem.prefix(600)))\n\nWrite a corrected query."
                working = "The query failed; asking the model again…"
            }
        }
        problem = "No query found the data. \(lastProblem)"
    }

    /// Stood a metre before the reader, a little below the eyes, as a
    /// reading's dataset is; on a globe where it has coordinates.
    private func stand(_ fetched: FetchedData, name: String) {
        let head = headPose()
        var forward = head?.forward ?? [0, 0, -1]
        forward.y = 0
        forward = simd_length(forward) > 1e-3 ? simd_normalize(forward) : [0, 0, -1]
        let place = (head?.position ?? [0, 1.5, 0]) + forward * 1.1 + SIMD3<Float>(0, -0.2, 0)
        let table = fetched.table
        let id = "found:" + name
        // Fetched again: the standing cube makes way for the new table.
        DataCubes.shared.close(id)
        DataCubes.shared.open(id: id, title: fetched.title, credit: fetched.credit,
                              at: place, toward: head?.position,
                              emptyNote: "Nothing in \(fetched.title) to show",
                              configure: { cube in
                                  DataCubes.guessGlobeColumns(&cube)
                                  if cube.globeLat != nil, cube.globeLon != nil { cube.form = .globe }
                              }) { table }
        // Out of the way of the cube.
        if panelOpen { togglePanel() }
    }

    // MARK: Our World in Data

    nonisolated private struct OWIDSearch: Decodable {
        struct Hit: Decodable {
            var title: String
            var slug: String?
            var subtitle: String?
            var variantName: String?
            var source: String?
            var type: String?
            var availableEntities: [String]?
            var url: String?
        }
        var results: [Hit]
    }

    @concurrent nonisolated static func searchOWID(_ words: String) async throws -> [FoundData] {
        var components = URLComponents(string: "https://ourworldindata.org/api/search")!
        components.queryItems = [.init(name: "q", value: words), .init(name: "type", value: "charts")]
        let data = try await get(components.url!, host: "Our World in Data")
        let search = try JSONDecoder().decode(OWIDSearch.self, from: data)
        var seen = Set<String>()
        return search.results.compactMap { hit in
            guard let url = hit.url, seen.insert(url).inserted else { return nil }
            let places = hit.availableEntities?.count ?? 0
            let variant = (hit.variantName ?? "").isEmpty ? "" : " (\(hit.variantName!))"
            return FoundData(source: .owid, title: hit.title + variant,
                             detail: hit.subtitle ?? "",
                             note: [places > 0 ? "\(places) places" : nil, hit.source].compactMap { $0 }.joined(separator: " \u{00B7} "),
                             address: url)
        }
    }

    /// A chart's whole table, as OWID offers it: Entity, Code, Year (or
    /// Day), then the values.
    @concurrent nonisolated static func fetchOWID(_ found: FoundData) async throws -> FetchedData {
        guard var components = URLComponents(string: found.address) else { throw FindDataError.empty("Not a chart address.") }
        components.path += ".csv"
        components.queryItems = (components.queryItems ?? []) + [
            .init(name: "v", value: "1"), .init(name: "csvType", value: "full"),
            .init(name: "useColumnShortNames", value: "false")]
        guard let url = components.url else { throw FindDataError.empty("Not a chart address.") }
        let data = try await get(url, host: "Our World in Data")
        guard let table = tableFromText(String(decoding: data, as: UTF8.self), separator: ",") else {
            throw FindDataError.empty("Our World in Data sent no table for \(found.title).")
        }
        let source = found.note.components(separatedBy: " \u{00B7} ").last ?? ""
        return FetchedData(title: found.title,
                           credit: "Our World in Data (CC BY 4.0)\(source.isEmpty || source.hasSuffix("places") ? "" : " \u{2014} " + source) \u{2014} \(found.address), retrieved \(today)" + capNote(table),
                           table: table)
    }

    // MARK: Wikidata, by kind of thing

    nonisolated private struct WikidataSearch: Decodable {
        struct Hit: Decodable { var id: String; var label: String?; var description: String? }
        var search: [Hit]
    }

    /// Kinds of thing named so: mountain, painting, city, Nobel laureate…
    @concurrent nonisolated static func searchWikidataKinds(_ words: String) async throws -> [FoundData] {
        var components = URLComponents(string: "https://www.wikidata.org/w/api.php")!
        components.queryItems = [
            .init(name: "action", value: "wbsearchentities"), .init(name: "search", value: words),
            .init(name: "language", value: "en"), .init(name: "uselang", value: "en"),
            .init(name: "type", value: "item"), .init(name: "limit", value: "7"), .init(name: "format", value: "json")]
        let data = try await get(components.url!, host: "Wikidata")
        let search = try JSONDecoder().decode(WikidataSearch.self, from: data)
        return search.search.map { hit in
            let label = hit.label ?? hit.id
            return FoundData(source: .wikidata, title: label, detail: hit.description ?? "",
                             note: "Every \(label) on Wikidata with its numbers, dates and places \u{00B7} \(hit.id)",
                             address: hit.id)
        }
    }

    nonisolated private struct WikidataEntities: Decodable {
        struct Entity: Decodable {
            struct Claim: Decodable {
                struct Snak: Decodable { var datatype: String? }
                var mainsnak: Snak
            }
            var claims: [String: [Claim]]?
            var labels: [String: Label]?
        }
        struct Label: Decodable { var value: String }
        var entities: [String: Entity]
    }

    /// Every thing of a kind, with what most of them have: fifty are
    /// sampled for the properties they carry; the numbers, dates and place
    /// most of them have are fetched for up to 3,000 (the full count over
    /// every statement times Wikidata out).
    @concurrent nonisolated static func fetchWikidataKind(_ found: FoundData) async throws -> FetchedData {
        let kind = found.address
        let sample = try await sparqlJSON("SELECT ?item WHERE { ?item wdt:P31 wd:\(kind) } LIMIT 50")
        let ids = sample.bindings.compactMap { $0["item"]?.value.components(separatedBy: "/").last }
            .filter { $0.hasPrefix("Q") }
        guard !ids.isEmpty else {
            throw FindDataError.empty("Nothing on Wikidata is recorded as a \(found.title). Try a broader kind, or Ask in Words.")
        }
        var url = URLComponents(string: "https://www.wikidata.org/w/api.php")!
        url.queryItems = [.init(name: "action", value: "wbgetentities"), .init(name: "ids", value: ids.joined(separator: "|")),
                          .init(name: "props", value: "claims"), .init(name: "format", value: "json")]
        let entities = try JSONDecoder().decode(WikidataEntities.self, from: try await get(url.url!, host: "Wikidata"))
        var counts: [String: (type: String, count: Int)] = [:]
        for entity in entities.entities.values {
            for (property, claims) in entity.claims ?? [:] {
                guard let type = claims.first?.mainsnak.datatype else { continue }
                counts[property, default: (type, 0)].count += 1
            }
        }
        let sampled = Double(ids.count)
        let measures = counts.filter { ["quantity", "time"].contains($0.value.type) && Double($0.value.count) >= sampled * 0.15 }
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .prefix(6).map { (id: $0.key, type: $0.value.type, count: $0.value.count) }
        let hasCoordinates = Double(counts["P625"]?.count ?? 0) >= sampled * 0.1
        let hasCountry = Double(counts["P17"]?.count ?? 0) >= sampled * 0.25
        guard !measures.isEmpty || hasCoordinates else {
            throw FindDataError.empty("Wikidata holds no numbers, dates or places for most \(found.title) entries. Try Ask in Words.")
        }
        // The properties' names.
        url.queryItems = [.init(name: "action", value: "wbgetentities"), .init(name: "ids", value: measures.map(\.id).joined(separator: "|")),
                          .init(name: "props", value: "labels"), .init(name: "languages", value: "en"), .init(name: "format", value: "json")]
        var names: [String: String] = ["itemLabel": "Name", "item": "Wikidata", "countryLabel": "Country", "coord": ""]
        if !measures.isEmpty {
            let labels = try JSONDecoder().decode(WikidataEntities.self, from: try await get(url.url!, host: "Wikidata"))
            for (index, measure) in measures.enumerated() {
                let label = labels.entities[measure.id]?.labels?["en"]?.value ?? measure.id
                names["v\(index)"] = label.prefix(1).uppercased() + label.dropFirst()
            }
        }
        // Only things that have the commonest of them; a quantity in its
        // normalised (SI) unit where Wikidata has one, else as stated.
        let anchor = measures.max { $0.count < $1.count }.map { "wdt:\($0.id) []" }
            ?? "wdt:P625 []"
        var select = "?item ?itemLabel"
        var clauses = "  OPTIONAL { ?item rdfs:label ?itemLabel . FILTER(LANG(?itemLabel) = \"en\") }\n"
        for (index, measure) in measures.enumerated() {
            if measure.type == "quantity" {
                select += " (COALESCE(?n\(index), ?r\(index)) AS ?v\(index))"
                clauses += "  OPTIONAL { ?item p:\(measure.id)/psn:\(measure.id)/wikibase:quantityAmount ?n\(index) }\n"
                clauses += "  OPTIONAL { ?item wdt:\(measure.id) ?r\(index) }\n"
            } else {
                select += " ?v\(index)"
                clauses += "  OPTIONAL { ?item wdt:\(measure.id) ?v\(index) }\n"
            }
        }
        if hasCoordinates {
            select += " ?coord"
            clauses += "  OPTIONAL { ?item wdt:P625 ?coord }\n"
        }
        if hasCountry {
            select += " ?countryLabel"
            clauses += "  OPTIONAL { ?item wdt:P17 ?country . ?country rdfs:label ?countryLabel . FILTER(LANG(?countryLabel) = \"en\") }\n"
        }
        let query = """
            SELECT \(select) WHERE {
              { SELECT ?item WHERE { ?item wdt:P31 wd:\(kind) ; \(anchor) . } LIMIT 3000 }
            \(clauses)}
            """
        let table = try await runSPARQL(query, names: names, foldBy: "item")
        guard !table.rows.isEmpty else { throw FindDataError.empty("Wikidata sent nothing for \(found.title).") }
        return FetchedData(title: found.title.prefix(1).uppercased() + found.title.dropFirst(),
                           credit: "Wikidata (CC0) \u{2014} things that are a \(found.title) (wd:\(kind)), up to 3,000, retrieved \(today)",
                           table: table, query: query)
    }

    // MARK: Wikidata, asked in words

    static let sparqlInstructions = """
        You write SPARQL for the Wikidata Query Service. Reply with one query \
        and nothing else. The wd:, wdt:, p:, ps:, psn:, pq:, wikibase:, bd: and \
        rdfs: prefixes are already declared. Return one row per thing, with \
        columns that are numbers, dates, coordinates (wdt:P625) or names. Get \
        names with SERVICE wikibase:label { bd:serviceParam wikibase:language "en". } \
        and ?somethingLabel variables. End with LIMIT 3000 or less. Write a query \
        that runs quickly: never use wdt:P279* over a large class, and filter \
        early.
        """

    /// The query alone, out of whatever the model wrapped it in.
    nonisolated static func sparqlFrom(_ answer: String) -> String {
        var text = answer
        if let fence = text.range(of: "```") {
            text = String(text[fence.upperBound...])
            if let newline = text.firstIndex(of: "\n") { text = String(text[text.index(after: newline)...]) }
            if let end = text.range(of: "```") { text = String(text[..<end.lowerBound]) }
        }
        let upper = text.uppercased()
        if let start = ["PREFIX", "SELECT"].compactMap({ upper.range(of: $0)?.lowerBound }).min() {
            text = String(text[start...])
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.range(of: #"LIMIT\s+\d+"#, options: [.regularExpression, .caseInsensitive]) == nil {
            text += "\nLIMIT 3000"
        }
        return text
    }

    // MARK: SPARQL

    nonisolated struct SPARQLValue: Decodable, Sendable {
        var type: String
        var value: String
        var datatype: String?
    }

    nonisolated private struct SPARQLResults: Decodable {
        struct Head: Decodable { var vars: [String] }
        struct Results: Decodable { var bindings: [[String: SPARQLValue]] }
        var head: Head
        var results: Results
    }

    @concurrent nonisolated static func sparqlJSON(_ query: String) async throws -> (vars: [String], bindings: [[String: SPARQLValue]]) {
        var request = URLRequest(url: URL(string: "https://query.wikidata.org/sparql")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 75
        request.setValue("application/sparql-results+json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        var form = URLComponents()
        form.queryItems = [.init(name: "query", value: query)]
        // A '+' in the query must not read as a space.
        request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw FindDataError.refused("Wikidata", "the query took too long (over a minute).")
        } catch {
            throw FindDataError.unreachable("Wikidata")
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let text = String(decoding: data.prefix(4000), as: UTF8.self)
            // The Java exception's own words, where they say what is wrong.
            let why = text.components(separatedBy: "\n").first { $0.contains("Exception:") || $0.contains("Encountered") }
                ?? (http.statusCode == 429 ? "too many queries; wait a minute." : "error \(http.statusCode).")
            throw FindDataError.refused("Wikidata", why.trimmingCharacters(in: .whitespaces))
        }
        let results = try JSONDecoder().decode(SPARQLResults.self, from: data)
        return (results.head.vars, results.results.bindings)
    }

    /// A SPARQL answer as a table: a thing's link dropped where its name is
    /// asked for beside it (?x and ?xLabel), Wikidata links shortened to
    /// their Q-ids, coordinates split into Latitude and Longitude, dates as
    /// dates. `foldBy` keeps one row per value of that variable, the first
    /// value of each column (a mountain with two heights is one mountain).
    @concurrent nonisolated static func runSPARQL(_ query: String, names: [String: String], foldBy: String?) async throws -> DatasetTable {
        let (vars, bindings) = try await sparqlJSON(query)
        enum Shape { case plain, point, date }
        struct Column { var variable: String; var shape: Shape }
        var columns: [Column] = []
        for variable in vars {
            let values = bindings.compactMap { $0[variable] }
            // ?x beside ?xLabel: the name says it.
            if vars.contains(variable + "Label"), variable != foldBy || names[variable] == nil,
               values.allSatisfy({ $0.type == "uri" }) { continue }
            if values.contains(where: { $0.datatype?.hasSuffix("wktLiteral") == true }) {
                columns.append(Column(variable: variable, shape: .point))
            } else if values.contains(where: { $0.datatype?.hasSuffix("dateTime") == true }) {
                columns.append(Column(variable: variable, shape: .date))
            } else {
                columns.append(Column(variable: variable, shape: .plain))
            }
        }
        // The fold's own column goes last, as a reference.
        if let foldBy, let index = columns.firstIndex(where: { $0.variable == foldBy }) {
            columns.append(columns.remove(at: index))
        }
        let points = columns.filter { $0.shape == .point }.count
        var header: [String] = []
        var kinds: [String?] = []
        func name(_ variable: String) -> String {
            if let given = names[variable], !given.isEmpty { return given }
            var base = variable.hasSuffix("Label") ? String(variable.dropLast(5)) : variable
            // camelCase in words.
            base = base.replacingOccurrences(of: #"([a-z])([A-Z])"#, with: "$1 $2", options: .regularExpression)
            return base.prefix(1).uppercased() + base.dropFirst()
        }
        for column in columns {
            switch column.shape {
            case .point:
                let prefix = points > 1 ? name(column.variable) + " " : ""
                header += [prefix + "Latitude", prefix + "Longitude"]
                kinds += ["number", "number"]
            case .date:
                header.append(name(column.variable))
                kinds.append("date")
            case .plain:
                header.append(name(column.variable))
                kinds.append(nil)
            }
        }
        var rows: [[String]] = []
        var rowOf: [String: Int] = [:]
        for binding in bindings {
            var row: [String] = []
            for column in columns {
                let value = binding[column.variable]
                switch column.shape {
                case .point:
                    let point = value.flatMap { pointFrom($0.value) }
                    row += [point.map { String($0.lat) } ?? "", point.map { String($0.lon) } ?? ""]
                case .date:
                    var text = value?.value ?? ""
                    if text.hasPrefix("+") { text.removeFirst() }
                    row.append(String(text.prefix(text.hasPrefix("-") ? 11 : 10)))
                case .plain:
                    guard let value else { row.append(""); continue }
                    if value.type == "uri", value.value.hasPrefix("http://www.wikidata.org/entity/") {
                        row.append(String(value.value.dropFirst("http://www.wikidata.org/entity/".count)))
                    } else {
                        row.append(value.value)
                    }
                }
            }
            if let foldBy, let key = binding[foldBy]?.value {
                if let at = rowOf[key] {
                    for index in row.indices where rows[at][index].isEmpty { rows[at][index] = row[index] }
                    continue
                }
                rowOf[key] = rows.count
            }
            rows.append(row)
            if rows.count >= rowLimit { break }
        }
        return table(header: header, rows: rows, kinds: kinds)
    }

    /// "Point(lon lat)", Wikidata's way.
    nonisolated static func pointFrom(_ text: String) -> (lat: Double, lon: Double)? {
        guard let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")") else { return nil }
        let parts = text[text.index(after: open)..<close].split(separator: " ").compactMap { Double($0) }
        guard parts.count == 2, (-90...90).contains(parts[1]), (-180...180).contains(parts[0]) else { return nil }
        return (parts[1], parts[0])
    }

    // MARK: A link

    /// A table at a link: JSON (an array of records, or an object holding
    /// one), TSV or CSV.
    @concurrent nonisolated static func fetchLink(_ found: FoundData) async throws -> FetchedData {
        guard let url = URL(string: found.address) else { throw FindDataError.empty("Not a link.") }
        let host = url.host ?? "The link"
        let data = try await get(url, host: host)
        let text = String(decoding: data, as: UTF8.self)
        let table: DatasetTable?
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
            table = tableFromJSON(data)
        } else {
            let firstLine = trimmed.prefix { $0 != "\n" }
            table = tableFromText(text, separator: firstLine.contains("\t") ? "\t" : ",")
        }
        guard let table, !table.rows.isEmpty else {
            throw FindDataError.empty("No table at that link — it needs to be CSV, TSV or JSON records.")
        }
        let title = url.deletingPathExtension().lastPathComponent
        return FetchedData(title: title.isEmpty ? host : title,
                           credit: "\(found.address), retrieved \(today)" + capNote(table), table: table)
    }

    /// An array of records — or the first array of records an object
    /// holds — as rows; a nested value kept as its JSON.
    nonisolated static func tableFromJSON(_ data: Data) -> DatasetTable? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        func records(in value: Any) -> [[String: Any]]? {
            if let array = value as? [[String: Any]], !array.isEmpty { return array }
            if let dictionary = value as? [String: Any] {
                for key in dictionary.keys.sorted() {
                    if let found = records(in: dictionary[key]!) { return found }
                }
            }
            return nil
        }
        guard let records = records(in: object) else { return nil }
        var header: [String] = []
        for record in records.prefix(200) {
            for key in record.keys.sorted() where !header.contains(key) { header.append(key) }
        }
        let rows = records.prefix(rowLimit).map { record in
            header.map { key -> String in
                switch record[key] {
                case nil, is NSNull: return ""
                case let string as String: return string
                case let number as NSNumber: return number.stringValue
                case let other?:
                    return (try? JSONSerialization.data(withJSONObject: other)).map { String(decoding: $0, as: UTF8.self) } ?? ""
                }
            }
        }
        return table(header: header, rows: Array(rows), kinds: [])
    }

    // MARK: Tables

    nonisolated static func tableFromText(_ text: String, separator: Character) -> DatasetTable? {
        var records = DatasetTable.parse(text, separator: separator)
        guard !records.isEmpty else { return nil }
        let header = records.removeFirst().map { $0.trimmingCharacters(in: .whitespaces) }
        return table(header: header, rows: Array(records.prefix(rowLimit)), kinds: [])
    }

    /// Rows evened to the header; each column's kind as given, else a date
    /// where its name says so (Year, Day, Date), a number where every value
    /// is one, words otherwise.
    nonisolated static func table(header: [String], rows: [[String]], kinds: [String?]) -> DatasetTable {
        let width = header.count
        let even = rows.map { row -> [String] in
            row.count == width ? row : Array((row + Array(repeating: "", count: max(0, width - row.count))).prefix(width))
        }
        let fields: [LiquidDoc.DatasetFigure.Field] = header.enumerated().map { column, name in
            let title = name.isEmpty ? "Column \(column + 1)" : name
            if column < kinds.count, let kind = kinds[column] { return .init(name: title, kind: kind) }
            let values = even.prefix(2000).map { $0[column].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if ["year", "day", "date"].contains(title.lowercased()),
               !values.isEmpty, values.allSatisfy({ Double($0) != nil || DatasetTable.decimalYear($0) != nil }) {
                return .init(name: title, kind: "date")
            }
            let kind = !values.isEmpty && values.allSatisfy({ Double($0) != nil }) ? "number" : "text"
            return .init(name: title, kind: kind)
        }
        return DatasetTable(fields: fields, rows: even)
    }

    nonisolated static func csv(_ table: DatasetTable) -> String {
        func quoted(_ field: String) -> String {
            field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" })
                ? "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : field
        }
        var lines = [table.fields.map { quoted($0.name) }.joined(separator: ",")]
        lines.reserveCapacity(table.rows.count + 1)
        for row in table.rows { lines.append(row.map(quoted).joined(separator: ",")) }
        return lines.joined(separator: "\n") + "\n"
    }

    nonisolated static func capNote(_ table: DatasetTable) -> String {
        table.rows.count >= rowLimit ? " (the first \(rowLimit.formatted()) rows)" : ""
    }

    nonisolated static var today: String {
        Date.now.formatted(.dateTime.day().month(.abbreviated).year())
    }

    // MARK: Saved, in Datasets/

    nonisolated static func folder(in community: URL) -> URL {
        community.appendingPathComponent(folderName, isDirectory: true)
    }

    nonisolated static var mirrorFolder: URL {
        URL.applicationSupportDirectory.appendingPathComponent(folderName, isDirectory: true)
    }

    nonisolated static func slug(_ text: String) -> String {
        let words = text.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let joined = String(words).split(separator: "-").joined(separator: "-")
        return String(joined.prefix(60))
    }

    nonisolated static func fileName(for found: FoundData) -> String {
        switch found.source {
        case .owid:
            let path = URL(string: found.address)?.lastPathComponent ?? found.title
            let variant = URLComponents(string: found.address)?.query.map { "-" + String(slug($0).prefix(40)) } ?? ""
            return "owid-" + slug(path) + variant
        case .wikidata: return "wikidata-" + found.address + "-" + slug(found.title)
        case .link: return "link-" + slug(URL(string: found.address)?.deletingPathExtension().lastPathComponent ?? found.title)
        case .saved, .asked: return found.address
        }
    }

    /// The CSV and its record, in the community folder and the mirror.
    @concurrent nonisolated static func save(_ fetched: FetchedData, as name: String, source: FoundData.Source,
                                             address: String, asked: String?, shared: URL?) async {
        let record = FoundDataRecord(title: fetched.title, source: source, address: address,
                                     credit: fetched.credit, query: fetched.query, asked: asked,
                                     retrieved: .now, rows: fetched.table.rows.count,
                                     columns: fetched.table.columnCount)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let recordData = try? encoder.encode(record) else { return }
        let csvData = Data(csv(fetched.table).utf8)
        func write(in folder: URL) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (data, file) in [(csvData, folder.appendingPathComponent(name + ".csv")),
                                 (recordData, folder.appendingPathComponent(name + ".json"))] {
                var coordinationError: NSError?
                NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &coordinationError) { url in
                    try? data.write(to: url, options: .atomic)
                }
            }
        }
        write(in: mirrorFolder)
        if let shared {
            let scoped = shared.startAccessingSecurityScopedResource()
            defer { if scoped { shared.stopAccessingSecurityScopedResource() } }
            write(in: folder(in: shared))
        }
    }

    /// Every saved dataset — the shared folder's first, the mirror's for
    /// any not there — whose title has all the typed words.
    @concurrent nonisolated static func savedDatasets(matching words: String, shared: URL?) async -> [FoundData] {
        var found: [String: (FoundDataRecord?, String)] = [:]
        func read(_ folder: URL) {
            guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            for file in files where ["csv", "tsv"].contains(file.pathExtension.lowercased()) {
                let name = file.deletingPathExtension().lastPathComponent
                guard found[name] == nil else { continue }
                var record: FoundDataRecord?
                var coordinationError: NSError?
                NSFileCoordinator().coordinate(readingItemAt: folder.appendingPathComponent(name + ".json"),
                                               options: [], error: &coordinationError) { url in
                    record = (try? Data(contentsOf: url)).flatMap { try? decoder.decode(FoundDataRecord.self, from: $0) }
                }
                found[name] = (record, file.lastPathComponent)
            }
        }
        if let shared {
            let scoped = shared.startAccessingSecurityScopedResource()
            defer { if scoped { shared.stopAccessingSecurityScopedResource() } }
            read(folder(in: shared))
        }
        read(mirrorFolder)
        let terms = words.lowercased().split(separator: " ").map(String.init)
        return found.compactMap { name, entry -> (FoundData, Date)? in
            let (record, file) = entry
            let title = record?.title ?? name
            guard terms.allSatisfy({ title.lowercased().contains($0) || (record?.asked ?? "").lowercased().contains($0) }) else { return nil }
            let size = record.map { "\($0.rows.formatted()) rows \u{00B7} \($0.columns) columns \u{00B7} \($0.source.title)" } ?? file
            let retrieved = record?.retrieved ?? .distantPast
            return (FoundData(source: .saved, title: title,
                              detail: record?.asked.map { "\u{201C}\($0)\u{201D}" } ?? "",
                              note: size + (record.map { ", " + $0.retrieved.formatted(.dateTime.day().month(.abbreviated).year()) } ?? ""),
                              address: name), retrieved)
        }
        .sorted { $0.1 > $1.1 }
        .map(\.0)
    }

    /// A saved dataset, read back — from the shared folder, else the mirror.
    @concurrent nonisolated static func readSaved(_ name: String, shared: URL?) async throws -> FetchedData {
        func read(_ folder: URL) -> FetchedData? {
            var text: String?
            var recordData: Data?
            var coordinationError: NSError?
            for ext in ["csv", "tsv"] where text == nil {
                NSFileCoordinator().coordinate(readingItemAt: folder.appendingPathComponent(name + "." + ext),
                                               options: [], error: &coordinationError) { url in
                    text = (try? Data(contentsOf: url, options: .mappedIfSafe)).map { String(decoding: $0, as: UTF8.self) }
                }
                if let body = text, let table = tableFromText(body, separator: ext == "tsv" ? "\t" : ",") {
                    NSFileCoordinator().coordinate(readingItemAt: folder.appendingPathComponent(name + ".json"),
                                                   options: [], error: &coordinationError) { url in
                        recordData = try? Data(contentsOf: url)
                    }
                    let decoder = JSONDecoder()
                    decoder.dateDecodingStrategy = .iso8601
                    let record = recordData.flatMap { try? decoder.decode(FoundDataRecord.self, from: $0) }
                    return FetchedData(title: record?.title ?? name, credit: record?.credit ?? name, table: table, query: record?.query)
                }
            }
            return nil
        }
        if let shared {
            let scoped = shared.startAccessingSecurityScopedResource()
            defer { if scoped { shared.stopAccessingSecurityScopedResource() } }
            if let fetched = read(folder(in: shared)) { return fetched }
        }
        if let fetched = read(mirrorFolder) { return fetched }
        throw FindDataError.empty("\(name) could not be read.")
    }

    // MARK: Network

    @concurrent nonisolated static func get(_ url: URL, host: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw FindDataError.unreachable(host)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw FindDataError.refused(host, "error \(http.statusCode).")
        }
        return data
    }
}

// MARK: - The panel

struct FindDataPanel: View {
    @State private var showQuery = false

    var body: some View {
        @Bindable var store = FindData.shared
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "cube.transparent")
                Text("Find Data").font(.title3.weight(.semibold))
                Spacer()
                Button {
                    store.togglePanel()
                } label: { Image(systemName: "xmark") }
                    .buttonBorderShape(.circle)
                    .help("Put Find Data away")
            }
            HStack(spacing: 8) {
                TextField("Search for data, or describe what you want", text: $store.query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await store.search() } }
                Button("Search") { Task { await store.search() } }
                    .buttonBorderShape(.capsule)
                    .disabled(store.searching)
            }
            HStack(spacing: 6) {
                ForEach(FoundData.Source.searched, id: \.self) { source in
                    chip(source.title, on: store.sources.contains(source)) {
                        if store.sources.contains(source) { store.sources.remove(source) } else { store.sources.insert(source) }
                    }
                }
                Spacer()
                Button {
                    Task { await store.ask() }
                } label: {
                    Label("Ask Wikidata in Words", systemImage: "text.bubble")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonBorderShape(.capsule)
                .tint(.accentColor)
                .disabled(store.query.trimmingCharacters(in: .whitespaces).isEmpty || store.working != nil)
                .help("The model writes a Wikidata query for what you describe; Wikidata gives the data")
            }
            if let working = store.working {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(working).font(.callout).foregroundStyle(.secondary)
                }
            } else if store.searching {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Searching…").font(.callout).foregroundStyle(.secondary)
                }
            }
            if let problem = store.problem {
                Text(problem).font(.callout).foregroundStyle(.orange)
            }
            if let asked = store.askedQuery {
                DisclosureGroup("The query asked of Wikidata", isExpanded: $showQuery) {
                    ScrollView {
                        Text(asked)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                }
                .font(.callout)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach([FoundData.Source.link, .owid, .wikidata, .saved], id: \.self) { source in
                        section(source, store: store)
                    }
                }
            }
            .frame(maxHeight: 520)
            Text("Fetched data is saved in Datasets in the community folder, with whose it is.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .padding(20)
        .frame(width: 600)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 28))
    }

    @ViewBuilder
    private func section(_ source: FoundData.Source, store: FindData) -> some View {
        let items = store.results.filter { $0.source == source }
        if !items.isEmpty || store.sourceNotes[source] != nil {
            Text(source.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 8)
            if items.isEmpty, let note = store.sourceNotes[source] {
                Text(note).font(.system(size: 12)).foregroundStyle(.tertiary)
            }
            ForEach(items) { item in row(item, store: store) }
        }
    }

    private func row(_ item: FoundData, store: FindData) -> some View {
        Button {
            Task { await store.open(item) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: item.source.symbol)
                    .font(.system(size: 18))
                    .frame(width: 26)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                    if !item.detail.isEmpty {
                        Text(item.detail).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                    }
                    if !item.note.isEmpty {
                        Text(item.note).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .disabled(store.working != nil)
        .help("Stand it as a data cube")
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(on ? Color.accentColor : Color.white.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
    }
}
#endif
