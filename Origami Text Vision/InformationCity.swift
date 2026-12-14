//
//  InformationCity.swift
//  Origami Text Vision
//
//  The whole library as a city (14 Dec 2026, Frode: "let's try this" —
//  INFORMATION-CITY-PLAN.md, after Dieberger's Information City, Bernstein,
//  Hooper and Anderson's "Back To The Information City" (HT 2025) and
//  CodeCity). Opened from the Library's city button, beside Lineage, as a
//  volume standing like a model railway on a table.
//
//  A building is a book: one storey per chapter (its top level of
//  headings), its footprint by its length (√ words), its storeys lit warm
//  where the reader has highlighted or noted something (read wear), its
//  roof in its tags' colours. Older books stand in stone tones, newer in
//  blue glass tones; letters and meeting transcripts are low houses. A
//  pinned book carries a lantern, a To Read book scaffolding. Districts
//  are the books' publications (or tags), each a loose neighbourhood with
//  its name at a plaza on its front edge; within one, the oldest stand at
//  the centre and the newest at the edge, where it grows. The most linked
//  to stand as landmarks, a spire and a name. Pinching a building raises
//  its name into the sky and draws its links as arcs over the rooftops;
//  pinching it again opens it. Find fades whatever does not match to glass.
//

import SwiftUI
import RealityKit
import UIKit

/// Which book a building is.
struct CityBuildingComponent: Component {
    let index: Int
}

/// The city's ground: pinched, the choice is let go; dragged, the city turns.
struct CityGroundComponent: Component {}

// MARK: - Data

/// One book's facts as the Library holds them, gathered on the main actor.
nonisolated struct CityInput: Sendable {
    let id: String
    let title: String
    let author: String
    /// Every author, in order.
    let authors: [String]
    let dateKey: String
    let year: Int?
    let venue: String?
    let tagName: String?
    let roofColors: [String]
    let house: Bool
    let pinned: Bool
    let toRead: Bool
    let doc: LiquidDoc?
    /// The paragraphs the reader has highlighted or noted.
    let annotated: Set<String>
    /// The books that link to this one.
    let linkedFrom: Set<String>
}

/// A book as the city builds it.
nonisolated struct CityBook: Sendable, Identifiable {
    let id: String
    let title: String
    let author: String
    let authors: [String]
    let year: Int?
    let district: String
    let words: Int
    let storeys: Int
    let litStoreys: Set<Int>
    let roofColors: [String]
    let house: Bool
    let pinned: Bool
    let toRead: Bool
    /// How many documents link to it, on the shelf or not.
    let inDegree: Int
    /// Indices of the shelf's books it links to, and that link to it.
    var linksTo: [Int] = []
    var linkedFrom: [Int] = []
    var landmark = false
    /// The footprint's side when the source sets it (a dataset's paper by
    /// its references); 0 lets the city size it by words.
    var side: Float = 0
    /// A dataset's paper: what kind of item it is, its DOI, its abstract,
    /// and the shelf's own copy when the reader holds it.
    var kind: String? = nil
    var doi: String? = nil
    var abstract: String? = nil
    var heldID: String? = nil

    /// The authors as the city names them (14 Dec 2026, Frode: "max two
    /// author names"): one or two, then "et al.".
    var byline: String {
        let names = authors.isEmpty ? [author] : authors
        let shown = names.prefix(2).joined(separator: " & ")
        return names.count > 2 ? shown + " et al." : shown
    }
}

nonisolated struct CityPlan: Sendable {
    struct District: Sendable {
        let name: String
        /// Under the name on its sign — a conference's place.
        var detail: String? = nil
        var centre: SIMD2<Float>
        let radius: Float
        var gate: SIMD2<Float> { centre + SIMD2<Float>(0, radius + 0.02) }
    }
    /// Each book's ground place (x, z), and its footprint's side.
    var places: [SIMD2<Float>]
    var sides: [Float]
    var districts: [District]
    /// Half the city's width, from its centre.
    var extent: Float
}

nonisolated struct CityData: Sendable {
    let books: [CityBook]
    let plan: CityPlan

    /// The most chapters any one book has.
    var tallest: Int { books.map(\.storeys).max() ?? 1 }

    static let maxStoreys = 60

    static func build(_ inputs: [CityInput]) -> CityData {
        // Districts: a publication shared by two books or more, else the
        // first tag, else unfiled. Letters and meetings live together.
        var venueCount: [String: Int] = [:]
        for input in inputs { if let venue = input.venue { venueCount[venue, default: 0] += 1 } }
        func district(_ input: CityInput) -> String {
            if input.house { return "Letters & Meetings" }
            if let venue = input.venue, venueCount[venue, default: 0] >= 2 { return venue }
            if let tag = input.tagName { return tag }
            return "Unfiled"
        }

        var books = inputs.map { input -> CityBook in
            let (words, storeys, lit) = measure(input.doc, annotated: input.annotated)
            return CityBook(
                id: input.id, title: input.title, author: input.author,
                authors: input.authors, year: input.year,
                district: district(input), words: words,
                storeys: input.house ? 1 : storeys,
                litStoreys: input.house ? (lit.isEmpty ? [] : [0]) : lit,
                roofColors: input.roofColors, house: input.house,
                pinned: input.pinned, toRead: input.toRead,
                inDegree: input.linkedFrom.count)
        }

        // Links between books on the shelf.
        let indexOf = Dictionary(books.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (index, input) in inputs.enumerated() {
            books[index].linkedFrom = input.linkedFrom.compactMap { indexOf[$0] }.filter { $0 != index }.sorted()
            let targets = Set(input.doc?.links.map(\.to) ?? [])
            books[index].linksTo = targets.compactMap { indexOf[$0] }.filter { $0 != index }.sorted()
        }

        return assemble(books, order: inputs.map(\.dateKey))
    }

    /// Landmarks marked and the city laid out, whatever the books came
    /// from. `districtOrder` lays the districts in that order from the
    /// centre out (a conference series, oldest first); without it the
    /// largest stand in the middle.
    static func assemble(_ books: [CityBook], order: [String],
                         districtOrder: [String]? = nil,
                         districtDetails: [String: String] = [:],
                         districtLandmarkMinimum: Int = 1) -> CityData {
        var books = books
        // Landmarks: the most linked to across the city (five at most),
        // and each district's most linked to or pinned.
        let citywide = books.indices.filter { books[$0].inDegree > 0 }
            .sorted { books[$0].inDegree > books[$1].inDegree }.prefix(5)
        for index in citywide { books[index].landmark = true }
        for members in Dictionary(grouping: books.indices, by: { books[$0].district }).values {
            let score = { (i: Int) in books[i].inDegree * 2 + (books[i].pinned ? 3 : 0) }
            if let best = members.max(by: { score($0) < score($1) }),
               score(best) >= districtLandmarkMinimum * 2 || books[best].pinned {
                books[best].landmark = true
            }
        }
        var plan = lay(books, order: order, districtOrder: districtOrder)
        for index in plan.districts.indices {
            plan.districts[index].detail = districtDetails[plan.districts[index].name]
        }
        return CityData(books: books, plan: plan)
    }

    /// Words, storeys (one per top-level section) and the storeys whose
    /// paragraphs the reader has marked.
    private static func measure(_ doc: LiquidDoc?, annotated: Set<String>) -> (Int, Int, Set<Int>) {
        guard let body = doc?.body, !body.isEmpty else { return (0, 1, annotated.isEmpty ? [] : [0]) }
        // The book's top level of headings, Parts (level 0) aside.
        let level = body.compactMap(\.heading).filter { $0 > 0 }.min()
        var words = 0
        var storey = 0
        var started = false
        var lit: Set<Int> = []
        for paragraph in body {
            if let level, paragraph.heading == level {
                // Text before the first heading belongs to the first storey.
                if started { storey += 1 }
                started = true
            }
            words += paragraph.text.split(whereSeparator: \.isWhitespace).count
            if annotated.contains(paragraph.id) { lit.insert(min(storey, maxStoreys - 1)) }
        }
        return (words, min(storey + 1, maxStoreys), lit)
    }

    /// A footprint's side, in metres before the city is fitted to its
    /// volume: the area grows with the book's length.
    static func side(_ book: CityBook) -> Float {
        if book.side > 0 { return book.side }
        let base: Float = book.house ? 0.024 : 0.014
        return min(max(base + 0.0011 * sqrt(Float(book.words) / 100), 0.016), 0.055)
    }

    /// The districts as loose neighbourhoods: within one, its books on a
    /// sunflower spiral, oldest at the centre, nudged apart where they
    /// touch; the districts themselves set round the largest, streets
    /// between them. Irregular, never a grid (Bernstein: sight lines).
    private static func lay(_ books: [CityBook], order: [String], districtOrder: [String]?) -> CityPlan {
        let street: Float = 0.012
        let avenue: Float = 0.07
        let sides = books.map(side)
        var places = [SIMD2<Float>](repeating: .zero, count: books.count)
        let groups = Dictionary(grouping: books.indices, by: { books[$0].district })
        var names = groups.keys.sorted {
            let a = groups[$0]!.count, b = groups[$1]!.count
            return a != b ? a > b : $0 < $1
        }
        if let districtOrder {
            // The given order first; any district it does not name after.
            let given = districtOrder.filter { groups[$0] != nil }
            names = given + names.filter { !given.contains($0) }
        }

        var districts: [CityPlan.District] = []
        for name in names {
            let members = groups[name]!.sorted { order[$0] < order[$1] }
            let mean = members.map { sides[$0] }.reduce(0, +) / Float(members.count)
            let spacing = (mean + street) * 1.25
            var local = members.enumerated().map { k, index -> SIMD2<Float> in
                let r = spacing * 0.564 * sqrt(Float(k) + 0.3)
                let theta = Float(k) * 2.39996
                let jitter = SIMD2<Float>(Float(stableHash(books[index].id) % 1000) / 1000 - 0.5,
                                          Float(stableHash(books[index].id + "z") % 1000) / 1000 - 0.5) * spacing * 0.3
                return SIMD2<Float>(r * cos(theta), r * sin(theta)) + jitter
            }
            // Nudged apart where two would touch.
            for _ in 0..<24 {
                var moved = false
                for i in local.indices {
                    for j in (i + 1)..<local.count {
                        let need = (sides[members[i]] + sides[members[j]]) / 2 * 1.42 + street
                        var apart = local[j] - local[i]
                        let distance = simd_length(apart)
                        guard distance < need else { continue }
                        if distance < 1e-5 { apart = SIMD2<Float>(1, 0) }
                        let push = simd_normalize(apart) * (need - distance) / 2
                        local[i] -= push
                        local[j] += push
                        moved = true
                    }
                }
                if !moved { break }
            }
            var radius: Float = 0.03
            for (k, index) in members.enumerated() {
                places[index] = local[k]
                radius = max(radius, simd_length(local[k]) + sides[index] * 0.71 + 0.01)
            }
            // Set round those already placed, as near the centre as it fits.
            var centre = SIMD2<Float>.zero
            if !districts.isEmpty {
                for step in 1..<4000 {
                    let t = Float(step) * 0.31
                    let candidate = SIMD2<Float>(cos(t), sin(t)) * (0.003 * Float(step))
                    if districts.allSatisfy({ simd_length(candidate - $0.centre) >= $0.radius + radius + avenue }) {
                        centre = candidate
                        break
                    }
                }
            }
            for index in members { places[index] += centre }
            districts.append(.init(name: name, centre: centre, radius: radius))
        }

        // The city centred on its middle.
        var low = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
        var high = -low
        for district in districts {
            low = simd_min(low, district.centre - district.radius)
            high = simd_max(high, district.centre + district.radius + SIMD2<Float>(0, 0.03))
        }
        let middle = districts.isEmpty ? .zero : (low + high) / 2
        for index in places.indices { places[index] -= middle }
        for index in districts.indices { districts[index].centre -= middle }
        let extent = districts.isEmpty ? 0.3 : max(high.x - low.x, high.y - low.y) / 2
        return CityPlan(places: places, sides: sides, districts: districts, extent: extent)
    }

    /// A hash that is the same every launch, for the little irregularities.
    static func stableHash(_ text: String) -> UInt64 {
        text.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
}

// MARK: - The volume

/// What the city is built from (14 Dec 2026, Frode): the reader's own
/// library, or the ACM Hypertext Conference's forty years (HypertextCity).
enum CitySource: String, CaseIterable {
    case library, hypertext

    var title: String {
        switch self {
        case .library: "Your Library"
        case .hypertext: "ACM Hypertext"
        }
    }
}

struct VisionInformationCity: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.physicalMetrics) private var metrics

    @State private var city: CityData?
    @State private var token = 0
    @State private var selected: Int?
    @State private var findText = ""
    @State private var allNames = false
    @State private var scene = CityScene()
    @State private var turnAtStart: Float?
    /// Two hands pinching: the city grows or shrinks between them, and the
    /// one-hand turn waits until they let go.
    @State private var magnifying = false
    /// Whether the city has been scaled or turned, so Reset View shows.
    @State private var viewMoved = false
    @AppStorage("informationCitySource") private var sourceRaw = CitySource.library.rawValue
    private var source: CitySource { CitySource(rawValue: sourceRaw) ?? .library }
    /// Why the dataset's city could not be built, with Try Again.
    @State private var loadError: String?
    @State private var attempt = 0

    var body: some View {
        GeometryReader3D { proxy in
            cityView(fitting: SIMD3<Float>(metres(proxy.size.width),
                                           metres(proxy.size.height),
                                           metres(proxy.size.depth)))
        }
    }

    private func metres(_ points: CGFloat) -> Float {
        Float(metrics.convert(points, to: .meters))
    }

    /// The books Find keeps solid; nil while nothing is asked.
    private var matches: Set<Int>? {
        let query = findText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty, let city else { return nil }
        return Set(city.books.indices.filter {
            let book = city.books[$0]
            return book.title.lowercased().contains(query)
                || book.author.lowercased().contains(query)
                || book.district.lowercased().contains(query)
        })
    }

    @ViewBuilder private func cityView(fitting volume: SIMD3<Float>) -> some View {
        RealityView { content in
            content.add(scene.root)
        } update: { _ in
            if let city { scene.show(city, token: token) }
            scene.fit(volume)
            scene.select(selected)
            scene.find(matches)
            scene.showAllNames(allNames)
        }
        .gesture(
            SpatialTapGesture()
                .targetedToAnyEntity()
                .onEnded { value in
                    guard let building = value.entity.components[CityBuildingComponent.self] else {
                        selected = nil
                        return
                    }
                    // A second pinch on the chosen building opens it.
                    if selected == building.index {
                        open(building.index)
                    } else {
                        selected = building.index
                    }
                })
        .simultaneousGesture(
            DragGesture()
                .targetedToAnyEntity()
                .onChanged { value in
                    guard !magnifying else { return }
                    let start = turnAtStart ?? scene.turn
                    turnAtStart = start
                    scene.turn = start + Float(value.translation.width) * 0.006
                    viewMoved = true
                }
                .onEnded { _ in turnAtStart = nil })
        // Two hands pinch and pull apart or together (14 Dec 2026, Frode):
        // the city scales about the point between them, which stays put.
        .simultaneousGesture(
            MagnifyGesture()
                .targetedToAnyEntity()
                .onChanged { value in
                    if !magnifying {
                        magnifying = true
                        turnAtStart = nil
                        scene.beginZoom(at: value.convert(value.startLocation3D, from: .local, to: .scene))
                    }
                    scene.zoom(by: Float(value.magnification))
                    viewMoved = true
                }
                .onEnded { _ in
                    magnifying = false
                    scene.endZoom()
                })
        .overlay {
            if let loadError {
                VStack(spacing: 12) {
                    Text(loadError)
                    Button("Try Again") { attempt += 1 }
                }
                .padding(24)
                .glassBackgroundEffect()
            } else if city == nil {
                ProgressView(source == .hypertext
                             ? "Building forty years of Hypertext\u{2026}"
                             : "Building the city\u{2026}")
                    .padding(24)
                    .glassBackgroundEffect()
            } else if city?.books.isEmpty == true {
                Text("Nothing to build yet \u{2014} open some books first.")
                    .padding(24)
                    .glassBackgroundEffect()
            }
        }
        // Over the top, as the Lineage's: at the foot it would lie over
        // the window's own bar.
        .ornament(attachmentAnchor: .scene(.topFront)) { bar }
        // The room away while the city stands, however it was opened.
        .onAppear { model.informationCityShown = true }
        .onDisappear { model.informationCityShown = false }
        // Another source: the old city goes at once, and what was chosen
        // or asked for with it.
        .onChange(of: sourceRaw) {
            city = nil
            selected = nil
            findText = ""
            loadError = nil
        }
        .task(id: "\(sourceRaw)-\(attempt)-\(model.epubRecords.count)-\(model.index.revision)-\(model.annotationsStamp)") {
            let built: CityData
            switch source {
            case .library:
                let inputs = gather()
                built = await Task.detached(priority: .userInitiated) {
                    CityData.build(inputs)
                }.value
            case .hypertext:
                let shelf = HypertextCity.Shelf(
                    held: Dictionary(model.epubRecords.compactMap { record in
                        record.doi.map { ($0.lowercased(), record.id) }
                    }, uniquingKeysWith: { first, _ in first }),
                    tags: model.tags)
                do {
                    let files = try await HypertextCity.load()
                    built = try await Task.detached(priority: .userInitiated) {
                        try HypertextCity.build(items: files.items, confs: files.confs, shelf: shelf)
                    }.value
                    loadError = nil
                } catch is CancellationError {
                    return
                } catch {
                    loadError = "The Hypertext dataset could not be fetched \u{2014} \(error.localizedDescription)"
                    return
                }
            }
            guard !Task.isCancelled else { return }
            if let chosen = selected, chosen >= built.books.count { selected = nil }
            city = built
            token += 1
        }
    }

    // MARK: The bar

    private var bar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Text("Information City").font(.headline)
                Picker("City", selection: $sourceRaw) {
                    ForEach(CitySource.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                if let city {
                    Text("\(city.books.count) \(source == .library ? "books" : "items") \u{00B7} \(city.plan.districts.count) \(source == .library ? "districts" : "conferences")")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                TextField("Find", text: $findText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                Toggle("All Names", isOn: $allNames)
                    .toggleStyle(.button)
                if viewMoved {
                    Button("Reset View", systemImage: "arrow.counterclockwise") {
                        scene.resetView()
                        viewMoved = false
                    }
                }
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonBorderShape(.circle)
                .accessibilityLabel("Close Information City")
                .help("Close the Information City")
            }
            // The mapping, stated (CodeCity's lesson).
            switch source {
            case .library:
                Text("Height: chapters \u{00B7} Footprint: length \u{00B7} Lit floors: annotated \u{00B7} Roof: tags \u{00B7} Stone to glass: older to newer \u{00B7} Lantern: pinned \u{00B7} Scaffolding: to read \u{00B7} Drag to turn \u{00B7} Two hands to scale")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .hypertext:
                Text("District: a conference, 1987 at the centre \u{00B7} Height: pages \u{00B7} Footprint: references \u{00B7} Spire: most cited within the series \u{00B7} Halls: keynotes \u{00B7} Low houses: panels and workshops \u{00B7} Stalls: posters and demos \u{00B7} Lit: on your shelf \u{00B7} Roof: tags \u{00B7} Drag to turn \u{00B7} Two hands to scale")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // Mark Anderson's dataset, credited by name.
                Link(HypertextCity.credit, destination: HypertextCity.source)
                    .font(.caption)
            }
            if let city, let index = selected, city.books.indices.contains(index) {
                chosen(city.books[index], index: index)
            }
        }
        .padding(16)
        .frame(width: 820)
        .glassBackgroundEffect()
    }

    private func chosen(_ book: CityBook, index: Int) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title).font(.title3.weight(.semibold)).lineLimit(2)
                Text([book.byline, book.year.map(String.init) ?? "", book.district]
                    .filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 12) {
                    if source == .library {
                        Text("\(book.storeys) \(book.storeys == 1 ? "storey" : "storeys")")
                        Text("\(book.words.formatted()) words")
                        Text("\(book.litStoreys.count) annotated")
                    } else {
                        if let kind = book.kind { Text(kind) }
                        Text("\(book.storeys) \(book.storeys == 1 ? "page" : "pages")")
                        if book.heldID != nil { Text("On your shelf") }
                    }
                    Label("\(book.linksTo.count) \(source == .library ? "links out" : "cited")", systemImage: "arrow.up.right")
                        .foregroundStyle(Color(uiColor: LineageScene.color(LineageStyle.roots)))
                    Label("\(book.linkedFrom.count) \(source == .library ? "in" : "citing it")", systemImage: "arrow.down.left")
                        .foregroundStyle(Color(uiColor: LineageScene.color(LineageStyle.influence)))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let abstract = book.abstract {
                    Text(abstract)
                        .font(.caption)
                        .lineLimit(3)
                }
                // Each author's buildings across the city: their name, found.
                if source == .hypertext, !book.authors.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(book.authors.prefix(6), id: \.self) { name in
                            Button(name) { findText = name }
                                .font(.caption)
                                .buttonStyle(.bordered)
                        }
                    }
                }
            }
            Spacer()
            if source == .library || book.heldID != nil {
                Button("Open") { open(index) }
            } else if book.doi != nil {
                Button("Open DOI") { open(index) }
            }
            Button {
                selected = nil
            } label: {
                Image(systemName: "xmark")
            }
            .buttonBorderShape(.circle)
            .accessibilityLabel("Let Go")
        }
    }

    // MARK: Acting

    /// The book opens in the room as the Library opens it; the city goes.
    /// A dataset's paper the reader does not hold opens at its DOI, the
    /// city left standing.
    private func open(_ index: Int) {
        guard let city, city.books.indices.contains(index) else { return }
        let book = city.books[index]
        if source == .hypertext, book.heldID == nil {
            if let doi = book.doi, let url = URL(string: "https://doi.org/" + doi) { openURL(url) }
            return
        }
        let id = book.heldID ?? book.id
        model.informationCityShown = false
        if let record = model.epubRecords.first(where: { $0.id == id }) {
            model.openInRoom(record)
        } else {
            model.roomReadingRequest = id
        }
        dismissWindow(id: "informationCity")
    }

    private func close() {
        model.informationCityShown = false
        openWindow(id: "library")
        dismissWindow(id: "informationCity")
    }

    /// A book's authors, one by one: its list when it keeps one, else its
    /// single author of record split where it plainly names several.
    private static func authors(of record: EPUBRecord) -> [String] {
        let list = record.authorList.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard list.count == 1, let one = list.first else { return list }
        var names = one.replacingOccurrences(of: " and ", with: ";")
            .replacingOccurrences(of: " & ", with: ";")
            .split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        // "A Name, B Name, C Name" — but never "Surname, Given".
        if names.count == 1 {
            let parts = one.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count > 1, parts.allSatisfy({ $0.contains(" ") }) { names = parts }
        }
        return names.filter { !$0.isEmpty }
    }

    /// Every book's facts, read from the Library on the main actor.
    private func gather() -> [CityInput] {
        let tags = model.tags.tags.filter(\.isOn)
        return model.epubRecords.map { record in
            let doc = model.index.byID[record.id]?.doc
            let colors = model.tagColors(forDocID: record.id, title: record.title)
            var annotated: Set<String> = []
            for annotation in model.annotations(forAddress: record.id) {
                for selector in annotation.target.selectors {
                    if case .fragment(let value, _) = selector { annotated.insert(value) }
                }
            }
            let year = record.dateISO.flatMap { Int($0.prefix(4)) }
            let dateKey = record.dateISO ?? record.openedAt.ISO8601Format()
            return CityInput(
                id: record.id, title: record.title, author: record.author,
                authors: Self.authors(of: record),
                dateKey: dateKey, year: year ?? Calendar.current.component(.year, from: record.openedAt),
                venue: record.venue,
                tagName: colors.first.flatMap { color in tags.first { $0.color == color }?.name },
                roofColors: colors, house: record.isLetter || record.dialogue != nil,
                pinned: model.pinnedIDs.contains(record.id), toRead: model.isToRead(record.id),
                doc: doc, annotated: annotated,
                linkedFrom: Set((model.index.backlinks[record.id] ?? []).map(\.fromID)))
        }
    }
}

// MARK: - The scene

/// A name standing over the city, turned to the reader.
private struct CityLabelView: View {
    let title: String
    let detail: String?
    let size: CGFloat

    var body: some View {
        VStack(spacing: 2) {
            Text(title.count > 64 ? String(title.prefix(62)) + "\u{2026}" : title)
                .font(.system(size: size, weight: .semibold))
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: size * 0.72))
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, size * 0.6)
        .padding(.vertical, size * 0.3)
        .glassBackgroundEffect(in: Capsule())
        .fixedSize()
        .allowsHitTesting(false)
    }
}

@MainActor
final class CityScene {
    /// Fitted to the volume and set on its floor.
    let root = Entity()
    /// Turned by a drag.
    private let city = Entity()
    private let sky = Entity()
    private let names = Entity()
    private var data: CityData?
    private var shownToken = -1
    private var shownSelection: Int?? = .none
    private var shownMatches: Set<Int>?? = .none
    private var buildings: [ModelEntity] = []
    private var tops: [Float] = []
    /// Labels that keep their size whatever the city's scale.
    private var upright: [Entity] = []
    private var drifting: Entity?
    private var namesMade = false
    private var volume = SIMD3<Float>(repeating: 0)
    /// The scale that fits the city to the volume, the reader's two-hand
    /// zoom on top of it, and the two together as the root wears them.
    private var fitted: Float = 1
    private var zoomFactor: Float = 1
    private var scale: Float = 1
    /// Where the city stands on the floor once scaled about a point
    /// between the hands.
    private var pan = SIMD3<Float>(repeating: 0)
    private var zoomAtStart: Float?
    private var focusInCity: SIMD3<Float>?
    private var focusInScene: SIMD3<Float>?
    private var storeyHeight: Float = 0.012

    var turn: Float = 0 {
        didSet { city.orientation = simd_quatf(angle: turn, axis: SIMD3<Float>(0, 1, 0)) }
    }

    init() {
        root.addChild(city)
        city.addChild(sky)
        city.addChild(names)
        names.isEnabled = false
    }

    /// The city scaled to the volume visionOS gave, standing on its floor.
    func fit(_ volume: SIMD3<Float>) {
        guard volume.x > 0.1, volume.y > 0.1, volume.z > 0.1 else { return }
        self.volume = volume
        guard let data else { return }
        let across = 2 * data.plan.extent + 0.08
        let tall = Float(data.tallest) * storeyHeight + 0.14
        fitted = min(volume.x / across, volume.z / across, volume.y * 0.85 / tall, 3)
        applyScale()
        root.position = [0, -volume.y / 2 + 0.01, 0]
    }

    private func applyScale() {
        let wanted = fitted * zoomFactor
        guard abs(scale - wanted) > 0.0001 || root.scale.x != wanted else { return }
        scale = wanted
        root.scale = SIMD3<Float>(repeating: wanted)
        // Names keep their size however large the city stands.
        for label in upright { label.scale = SIMD3<Float>(repeating: 1 / wanted) }
    }

    // MARK: Scaling with two hands

    /// The hands begin to pinch: the city's point between them is noted,
    /// so it stays under them as the city scales.
    func beginZoom(at sceneLocation: SIMD3<Float>) {
        zoomAtStart = zoomFactor
        focusInScene = sceneLocation
        focusInCity = city.convert(position: sceneLocation, from: nil)
    }

    /// From a fifth of its fitted size to eight times it; beyond the
    /// volume's bounds the city is cut off, as a map seen close.
    func zoom(by magnification: Float) {
        guard let start = zoomAtStart else { return }
        zoomFactor = min(max(start * magnification, 0.2), 8)
        applyScale()
        // Slid along the floor so the pinched point stays where it was.
        if let focusInCity, let focusInScene, scale > 0 {
            let now = city.convert(position: focusInCity, to: nil)
            let drift = focusInScene - now
            pan.x += drift.x / scale
            pan.z += drift.z / scale
            city.position = pan
        }
    }

    func endZoom() {
        zoomAtStart = nil
        focusInCity = nil
        focusInScene = nil
    }

    /// The city as it first stood: fitted, centred, unturned.
    func resetView() {
        endZoom()
        zoomFactor = 1
        pan = .zero
        city.position = .zero
        turn = 0
        applyScale()
    }

    // MARK: Building

    func show(_ data: CityData, token: Int) {
        guard token != shownToken else { return }
        shownToken = token
        shownSelection = .none
        shownMatches = .none
        self.data = data
        for building in buildings { building.removeFromParent() }
        buildings = []
        upright = []
        drifting = nil
        city.children.removeAll()
        sky.children.removeAll()
        names.children.removeAll()
        city.addChild(sky)
        city.addChild(names)
        guard !data.books.isEmpty else { return }

        // Storeys the same height across the city, so heights compare.
        storeyHeight = min(0.012, 0.45 / Float(max(data.tallest, 1)))
        let plan = data.plan

        // The ground, and each district a faint neighbourhood on it.
        let groundSide = 2 * plan.extent + 0.1
        let ground = ModelEntity(mesh: .generateBox(width: groundSide, height: 0.002, depth: groundSide,
                                                    cornerRadius: 0.001),
                                 materials: [Self.matte(UIColor(white: 0.16, alpha: 1), opacity: 0.85)])
        ground.position.y = -0.001
        ground.components.set(CollisionComponent(shapes: [.generateBox(width: groundSide, height: 0.004, depth: groundSide)]))
        ground.components.set(InputTargetComponent())
        ground.components.set(CityGroundComponent())
        city.addChild(ground)
        for district in plan.districts {
            let plate = ModelEntity(mesh: .generateCylinder(height: 0.0015, radius: district.radius),
                                    materials: [Self.matte(UIColor(white: 0.3, alpha: 1), opacity: 0.55)])
            plate.position = [district.centre.x, 0.0008, district.centre.y]
            city.addChild(plate)
            // The plaza at its front edge, carrying its name — the only
            // permanent text besides the landmarks.
            let plaza = ModelEntity(mesh: .generateCylinder(height: 0.002, radius: 0.022),
                                    materials: [Self.matte(UIColor(red: 0.72, green: 0.68, blue: 0.6, alpha: 1))])
            plaza.position = [district.gate.x, 0.001, district.gate.y]
            city.addChild(plaza)
            let sign = label(district.name, detail: district.detail, size: 22)
            sign.position = [district.gate.x, 0.04, district.gate.y]
            city.addChild(sign)
        }

        // The buildings.
        let years = data.books.compactMap(\.year)
        let oldest = years.min() ?? 2000, newest = years.max() ?? 2000
        tops = []
        for (index, book) in data.books.enumerated() {
            let age = newest > oldest ? Float((book.year ?? newest) - oldest) / Float(newest - oldest) : 1
            let entity = building(book, side: plan.sides[index], age: age)
            let place = plan.places[index]
            entity.position = [place.x, 0, place.y]
            entity.components.set(CityBuildingComponent(index: index))
            city.addChild(entity)
            buildings.append(entity)
            let top = Float(book.storeys) * storeyHeight
            tops.append(top)
            if book.landmark {
                let name = label(book.title, detail: book.byline, size: 14)
                name.position = [place.x, top + 0.1, place.y]
                city.addChild(name)
            }
        }
        namesMade = false
        if volume.x > 0 { fit(volume) }
    }

    /// One book's building as one mesh: the dark core between the floors,
    /// the storeys (lit where annotated), the roof bands, and its marks —
    /// spire, lantern, scaffolding.
    private func building(_ book: CityBook, side: Float, age: Float) -> ModelEntity {
        let half = side / 2
        let height = Float(book.storeys) * storeyHeight
        var core = BoxMesh(), dark = BoxMesh(), lit = BoxMesh(), marks = BoxMesh(), glow = BoxMesh()
        core.box(min: [-half * 0.92, 0, -half * 0.92], max: [half * 0.92, height, half * 0.92])
        for storey in 0..<book.storeys {
            let bottom = Float(storey) * storeyHeight + storeyHeight * 0.16
            let top = Float(storey + 1) * storeyHeight
            if book.litStoreys.contains(storey) {
                lit.box(min: [-half, bottom, -half], max: [half, top, half])
            } else {
                dark.box(min: [-half, bottom, -half], max: [half, top, half])
            }
        }
        // The roof, a band per tag colour.
        let colours = book.roofColors.isEmpty ? ["#8A8F98"] : Array(book.roofColors.prefix(4))
        var roofs: [BoxMesh] = []
        let band = side / Float(colours.count)
        for (k, _) in colours.enumerated() {
            var roof = BoxMesh()
            let left = -half + band * Float(k)
            roof.box(min: [left, height, -half], max: [left + band, height + 0.003, half])
            roofs.append(roof)
        }
        // A landmark's spire, seen from anywhere.
        if book.landmark {
            marks.box(min: [-0.0025, height + 0.003, -0.0025], max: [0.0025, height + 0.085, 0.0025])
        }
        // A To Read book is still being built: scaffolding round it.
        if book.toRead {
            let out = half + 0.004
            let pole: Float = 0.0012
            for x in [-out, out] {
                for z in [-out, out] {
                    marks.box(min: [x - pole, 0, z - pole], max: [x + pole, height + 0.012, z + pole])
                }
            }
            var y: Float = storeyHeight * 1.5
            while y < height + 0.01 {
                marks.box(min: [-out, y - pole / 2, out - pole], max: [out, y + pole / 2, out + pole])
                marks.box(min: [-out, y - pole / 2, -out - pole], max: [out, y + pole / 2, -out + pole])
                marks.box(min: [out - pole, y - pole / 2, -out], max: [out + pole, y + pole / 2, out])
                marks.box(min: [-out - pole, y - pole / 2, -out], max: [-out + pole, y + pole / 2, out])
                y += storeyHeight * 3
            }
        }
        // A pinned book's lantern on the roof.
        if book.pinned {
            let lift = height + 0.003 + (book.landmark ? 0.088 : 0.004)
            glow.box(min: [-0.004, lift, -0.004], max: [0.004, lift + 0.008, 0.004])
        }

        var descriptors: [MeshDescriptor] = []
        var materials: [RealityKit.Material] = [
            Self.matte(UIColor(white: 0.07, alpha: 1)),
            Self.storeyMaterial(age: age),
            Self.litMaterial,
            Self.matte(UIColor(red: 0.78, green: 0.7, blue: 0.52, alpha: 1)),
            Self.litMaterial,
        ]
        for (k, mesh) in [core, dark, lit, marks, glow].enumerated() {
            if let descriptor = mesh.descriptor(material: UInt32(k)) { descriptors.append(descriptor) }
        }
        for (k, roof) in roofs.enumerated() {
            materials.append(Self.roofMaterial(colours[k]))
            if let descriptor = roof.descriptor(material: UInt32(5 + k)) { descriptors.append(descriptor) }
        }
        let mesh = (try? MeshResource.generate(from: descriptors)) ?? .generateBox(size: side)
        let entity = ModelEntity(mesh: mesh, materials: materials)
        entity.components.set(CollisionComponent(shapes: [
            ShapeResource.generateBox(width: max(side, 0.02), height: max(height, 0.01) + 0.004, depth: max(side, 0.02))
                .offsetBy(translation: [0, (max(height, 0.01) + 0.004) / 2, 0])]))
        entity.components.set(InputTargetComponent())
        entity.components.set(HoverEffectComponent())
        return entity
    }

    private func label(_ title: String, detail: String?, size: CGFloat) -> Entity {
        let entity = Entity()
        entity.components.set(ViewAttachmentComponent(
            rootView: CityLabelView(title: title, detail: detail, size: size)))
        entity.components.set(BillboardComponent())
        entity.scale = SIMD3<Float>(repeating: 1 / scale)
        upright.append(entity)
        return entity
    }

    // MARK: Choosing and finding

    /// Every other building's name, made the first time it is asked for —
    /// a city of a thousand and more would otherwise carry them all unseen.
    func showAllNames(_ on: Bool) {
        if on, !namesMade, let data {
            namesMade = true
            for (index, book) in data.books.enumerated() where !book.landmark {
                let place = data.plan.places[index]
                let name = label(book.title, detail: nil, size: 11)
                name.position = [place.x, tops[index] + 0.025, place.y]
                names.addChild(name)
            }
        }
        if names.isEnabled != on { names.isEnabled = on }
    }

    /// The chosen building's name drifts up into the sky over it (FLUID),
    /// and its links arc over the rooftops: ultramarine to what it links
    /// to, ochre from what links to it.
    func select(_ index: Int?) {
        guard let data, !buildings.isEmpty else { return }
        if case .some(let shown) = shownSelection, shown == index { return }
        shownSelection = .some(index)
        drifting?.removeFromParent()
        if let drifting, let at = upright.firstIndex(where: { $0 === drifting }) { upright.remove(at: at) }
        drifting = nil
        sky.children.removeAll()
        applyOpacity()
        guard let index, data.books.indices.contains(index) else { return }
        let book = data.books[index]
        let place = data.plan.places[index]
        let top = tops[index] + (book.landmark ? 0.1 : 0)

        let name = label(book.title, detail: book.byline, size: 15)
        name.position = [place.x, top + 0.02, place.y]
        sky.addChild(name)
        drifting = name
        var raised = name.transform
        raised.translation.y = top + 0.07
        name.move(to: raised, relativeTo: sky, duration: 0.9, timingFunction: .easeOut)

        func roof(_ i: Int) -> SIMD3<Float> {
            SIMD3<Float>(data.plan.places[i].x, tops[i] + 0.004, data.plan.places[i].y)
        }
        let out = book.linksTo.map { (roof(index), roof($0)) }
        let into = book.linkedFrom.map { (roof($0), roof(index)) }
        for (arcs, hex) in [(out, LineageStyle.roots), (into, LineageStyle.influence)] {
            guard let mesh = Self.arcs(arcs) else { continue }
            var material = UnlitMaterial(color: LineageScene.color(hex))
            material.blending = .transparent(opacity: .init(floatLiteral: 0.85))
            sky.addChild(ModelEntity(mesh: mesh, materials: [material]))
        }
    }

    /// Find: whatever does not match fades to glass.
    func find(_ matches: Set<Int>?) {
        if case .some(let shown) = shownMatches, shown == matches { return }
        shownMatches = .some(matches)
        applyOpacity()
    }

    private func applyOpacity() {
        let matches: Set<Int>? = {
            if case .some(let shown) = shownMatches { return shown }
            return nil
        }()
        for (index, building) in buildings.enumerated() {
            let faded = matches.map { !$0.contains(index) } ?? false
            if faded {
                building.components.set(OpacityComponent(opacity: 0.12))
            } else {
                building.components.remove(OpacityComponent.self)
            }
        }
    }

    // MARK: Drawing

    /// Links as arcs over the rooftops, each two crossed ribbons so it
    /// reads from any side — one mesh.
    private static func arcs(_ pairs: [(SIMD3<Float>, SIMD3<Float>)]) -> MeshResource? {
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        let half: Float = 0.0016
        let steps = 18
        for (a, b) in pairs {
            let distance = simd_length(SIMD2<Float>(b.x - a.x, b.z - a.z))
            let peak = max(a.y, b.y) + 0.05 + distance * 0.35
            var control = (a + b) / 2
            control.y = 2 * peak - (a.y + b.y) / 2
            var previous = a
            for step in 1...steps {
                let t = Float(step) / Float(steps)
                let u = 1 - t
                let point = u * u * a + 2 * u * t * control + t * t * b
                let along = point - previous
                guard simd_length(along) > 1e-6 else { continue }
                var flat = simd_cross(along, SIMD3<Float>(0, 1, 0))
                if simd_length(flat) < 1e-6 { flat = SIMD3<Float>(1, 0, 0) }
                flat = simd_normalize(flat)
                let upright = simd_normalize(simd_cross(flat, along))
                for side in [flat * half, upright * half] {
                    let base = UInt32(positions.count)
                    positions += [previous - side, previous + side, point + side, point - side]
                    indices += [base, base + 1, base + 2, base, base + 2, base + 3,
                                base, base + 2, base + 1, base, base + 3, base + 2]
                }
                previous = point
            }
        }
        guard !positions.isEmpty else { return nil }
        var descriptor = MeshDescriptor(name: "city-links")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }

    private static func matte(_ colour: UIColor, opacity: Float = 1) -> RealityKit.Material {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: colour)
        material.roughness = .init(floatLiteral: 0.85)
        material.metallic = .init(floatLiteral: 0)
        if opacity < 1 { material.blending = .transparent(opacity: .init(floatLiteral: opacity)) }
        return material
    }

    /// Unlit storeys by age: older in warm stone, newer in blue glass —
    /// in eight steps, each made once.
    private static var storeyMaterials: [Int: RealityKit.Material] = [:]
    private static func storeyMaterial(age: Float) -> RealityKit.Material {
        let step = Int((min(max(age, 0), 1) * 7).rounded())
        if let made = storeyMaterials[step] { return made }
        let t = CGFloat(step) / 7
        let stone = (r: 0.47, g: 0.43, b: 0.37), glass = (r: 0.28, g: 0.36, b: 0.45)
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(red: stone.r + (glass.r - stone.r) * t,
                                                 green: stone.g + (glass.g - stone.g) * t,
                                                 blue: stone.b + (glass.b - stone.b) * t, alpha: 1))
        material.roughness = .init(floatLiteral: Float(0.85 - 0.65 * t))
        material.metallic = .init(floatLiteral: Float(0.4 * t))
        material.clearcoat = .init(floatLiteral: Float(0.8 * t))
        storeyMaterials[step] = material
        return material
    }

    /// Annotated storeys, lit warm from within.
    private static let litMaterial: RealityKit.Material =
        UnlitMaterial(color: UIColor(red: 1, green: 0.78, blue: 0.42, alpha: 1))

    private static var roofMaterials: [String: RealityKit.Material] = [:]
    private static func roofMaterial(_ hex: String) -> RealityKit.Material {
        if let made = roofMaterials[hex] { return made }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: EPUBMapView.uiColor(hex: hex))
        material.roughness = .init(floatLiteral: 0.5)
        roofMaterials[hex] = material
        return material
    }
}

/// Boxes gathered into one mesh part, faces lit by their normals.
private struct BoxMesh {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var indices: [UInt32] = []

    mutating func box(min a: SIMD3<Float>, max b: SIMD3<Float>) {
        let faces: [(SIMD3<Float>, [SIMD3<Float>])] = [
            ([0, 0, 1], [[a.x, a.y, b.z], [b.x, a.y, b.z], [b.x, b.y, b.z], [a.x, b.y, b.z]]),
            ([0, 0, -1], [[b.x, a.y, a.z], [a.x, a.y, a.z], [a.x, b.y, a.z], [b.x, b.y, a.z]]),
            ([1, 0, 0], [[b.x, a.y, b.z], [b.x, a.y, a.z], [b.x, b.y, a.z], [b.x, b.y, b.z]]),
            ([-1, 0, 0], [[a.x, a.y, a.z], [a.x, a.y, b.z], [a.x, b.y, b.z], [a.x, b.y, a.z]]),
            ([0, 1, 0], [[a.x, b.y, b.z], [b.x, b.y, b.z], [b.x, b.y, a.z], [a.x, b.y, a.z]]),
            ([0, -1, 0], [[a.x, a.y, a.z], [b.x, a.y, a.z], [b.x, a.y, b.z], [a.x, a.y, b.z]]),
        ]
        for (normal, corners) in faces {
            let base = UInt32(positions.count)
            positions += corners
            normals += Array(repeating: normal, count: 4)
            indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
    }

    func descriptor(material: UInt32) -> MeshDescriptor? {
        guard !positions.isEmpty else { return nil }
        var descriptor = MeshDescriptor(name: "city")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)
        descriptor.materials = .allFaces(material)
        return descriptor
    }
}
