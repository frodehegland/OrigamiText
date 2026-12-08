//
//  DataCube.swift
//  Origami Text Vision
//
//  Datasets as data cubes (4 Dec 2026, Frode: "large datasets stored in
//  spreadsheets … extract to view as a data cube in Origami Text visionOS,
//  where the user can scale the frame of the data set (Edit, bottom left
//  corner) as well as when in Edit mode set which data dimension the data
//  set has to be used for X, Y or Z dimension, where the user taps on the
//  corresponding side to set this").
//
//  A dataset in a reading (profile §7.13) shows as a card: its title, its
//  size, its columns, and Open as Data Cube. The cube stands before the
//  reader: a light frame the shape of the data, a point for each row (at
//  most 20,000, an even sample past that), and its three axes named along
//  its edges with their ranges. Taken by hand it moves; two hands scale it;
//  it never turns, so its bottom stays at the bottom — except by a
//  vertical post, pinched and held with the other hand a fist, which
//  turns it about its upright.
//  The frame shows only while editing. Edit, small, at its bottom-right
//  corner and always turned to the reader, shows − and + for the frame's
//  size, ✕,
//  and a chooser on three of its sides — the right side for X (across),
//  the top for Y (up), the front for Z (depth) — each listing the columns
//  that are numbers or dates; one chosen, the points move to it. Beside
//  it, a Columns panel lists every column with X, Y, Z, Size, Colour and
//  Shape to give it (5 Dec 2026, Frode), and a key for what they mean. The
//  data is read only.
//

#if os(visionOS)
import SwiftUI
import RealityKit

// MARK: - The card in the reading

/// A dataset in the page: what it is, how big, its columns — and the way
/// out into the room.
struct VisionDatasetCard: View {
    let figure: LiquidDoc.DatasetFigure
    let docID: String
    let paragraphID: String
    @Environment(VisionModel.self) private var model: VisionModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "cube.transparent")
                    .font(.system(size: 30))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(figure.title.isEmpty ? (figure.filename ?? "Dataset") : figure.title)
                        .font(.headline)
                    Text(Self.size(of: figure))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if !figure.fields.isEmpty {
                        Text(figure.fields.map(\.name).joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(2)
                    }
                    // Whose data (5 Dec 2026).
                    if let credit = figure.credit {
                        Text(credit)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
            }
            Button("Open as Data Cube", systemImage: "cube.transparent") {
                model?.datasetRequest = .init(docID: docID, paragraphID: paragraphID)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model == nil)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    static func size(of figure: LiquidDoc.DatasetFigure) -> String {
        var parts = ["Dataset"]
        if let rows = figure.rows {
            parts.append("\(rows.formatted()) rows × \(figure.fields.count) columns")
        }
        parts.append(figure.isTabSeparated ? "TSV" : "CSV")
        return parts.joined(separator: " · ")
    }
}

// MARK: - The cubes in the room

@MainActor
@Observable
final class DataCubes {
    static let shared = DataCubes()

    /// Everything the cubes are, under one entity the room adds.
    @ObservationIgnored let root = Entity()
    /// At most this many points; past it, an even sample.
    static let pointLimit = 20_000

    /// One cube: its data, what stands on each axis, its size and whether
    /// it is being edited — what the attachments read.
    struct Cube: Identifiable {
        let id: String
        var title: String
        /// Whose data, in one line (`DatasetFigure.credit`).
        var credit: String?
        let table: DatasetTable
        /// Column per axis: x, y, z.
        var axes: [Int]
        /// The frame's side, in metres.
        var side: Float = 0.6
        var editing = false
        /// Which axis's chooser is open: 0, 1, 2.
        var choosing: Int?
        var shown: Int = 0
        /// The columns that set each point's size, colour and shape, if
        /// any (5 Dec 2026, Frode).
        var size: Int?
        var colour: Int?
        var shape: Int?
        /// The shape every point takes (5 Dec 2026, Frode: "change the shape
        /// of all nodes as a setting, unless other settings override"):
        /// an index into `pointShapes`. Object Shape's groups and Flag's
        /// countries override it.
        var pointShape = 0
        /// The column whose countries each point wears as its flag (5 Dec
        /// 2026, Frode), and the columns that name countries at all — the
        /// only ones offered Flag.
        var flag: Int?
        var countryColumns: Set<Int> = []
        /// Soft Edge (7 Dec 2026, Frode: "soft edges around nodes, to show
        /// not fully known values"): the column of each row's uncertainty —
        /// an error, a ± range — worn as a halo, wider and fainter the larger.
        var soft: Int?
        /// Lines (7 Dec 2026, Frode): the column whose values join rows into
        /// series (each country through the years), and where they are
        /// drawn — in space, or flattened onto one of the frame's planes.
        var lines: Int?
        var linePlane: CubeLinePlane = .space
        /// How many lines stand now, for the key.
        var lineCount = 0
        /// What the colours and shapes stand for now, for the key.
        var colourKey: [(label: String, color: UIColor)] = []
        var shapeKey: [String] = []
        /// The reader's own choices in the key (5 Dec 2026, Frode: "pinch
        /// on the suggested color or shape to choose another"), by the
        /// group's name: an index into `pickColours` or `pointShapes`.
        /// Cleared when another column takes colour or shape.
        var colourChoice: [String: Int] = [:]
        var shapeChoice: [String: Int] = [:]
        /// The key's group whose alternatives stand open, if any.
        var picking: Picking?
        /// Each column in a word: its range, or how many values it has.
        var summaries: [String] = []
        /// Copy Visual Settings was pressed: its note stands until OK.
        var copiedNotice = false
        /// How many rows wear a flag now, for the key.
        var flaggedRows = 0

        // The Shapes (5 Dec 2026, Frode): which form shows the data, and
        // each form's own settings.
        var form: CubeForm = .scatter
        /// The Edit panel's tab: Data Display, Shapes or What If.
        var shapesTab = false
        var whatIfTab = false
        /// What If (5 Dec 2026, Frode; profile §7.13.3): values tried,
        /// shown as such, never saved — and the table they make.
        var whatIfs: [WhatIf] = []
        var whatIfTable: DatasetTable?
        /// The table as shown: tried values where there are any.
        var shownTable: DatasetTable { whatIfTable ?? table }
        var terrainBins = 30
        var terrainLog = false
        /// Terrain's height: the count of rows (false) or the mean of Y.
        var terrainMean = false
        var galaxyColumns: [Int] = []
        var galaxy: CubeShapes.Galaxy?
        var galaxyWorking = false
        var trueWidth: Int?
        var trueHeight: Int?
        var trueDepth: Int?
        var trueOrder: Int?
        var trueUnit: TrueScaleUnit = .cm
        /// Globe (5 Dec 2026, Frode): the columns holding each row's
        /// latitude and longitude, in degrees.
        var globeLat: Int?
        var globeLon: Int?
        /// Or a column naming each row's place — a country, a city, a
        /// region — found in the gazetteer (5 Dec 2026), used when there
        /// are no latitude and longitude columns.
        var globePlace: Int?
        /// Map (6 Dec 2026, Frode: "draw maps in rectangles on the fly"):
        /// Apple Maps' look, and whether it lies flat like a paper map.
        var mapStyle: CubeMapStyle = .standard
        var mapFlat = false
        /// Whether the form puts rows on the Earth, by place.
        var isGeographic: Bool { form == .globe || form == .map }
        /// A line saying what the form shows now.
        var formSummary = ""
        /// Ask: the model working, and what it last said.
        var asking = false
        var askNote = ""

        /// What an axis is named and spans in the form shown now.
        func axisTitle(_ axis: Int) -> String {
            if form == .galaxy, let galaxy {
                let names = galaxy.leading[axis].map(\.name).joined(separator: ", ")
                return "PC\(axis + 1) \(Int((galaxy.explained[axis] * 100).rounded()))% · \(names)"
            }
            if form == .terrain, axis == 1 {
                return terrainMean ? "mean \(table.fields[axes[1]].name)" : "rows"
            }
            return table.fields[axes[axis]].name
        }

        func axisRange(_ axis: Int) -> ClosedRange<Double>? {
            if form == .galaxy, let galaxy {
                var low = Double.infinity, high = -Double.infinity
                for case let v? in galaxy.coordinates[axis] { low = min(low, v); high = max(high, v) }
                return low <= high ? low...high : nil
            }
            if form == .terrain, axis == 1, !terrainMean { return nil }
            return table.range(of: axes[axis])
        }
    }

    // MARK: Visual settings, carried to Author and back (5 Dec 2026, Frode)

    /// How a cube is seen, by column NAME so it fits the same data again
    /// (or other data with the same columns): its axes, size, colour and
    /// shape columns, the reader's colour and shape picks, and the frame's
    /// side. Copied in Edit as one line, pasted into the dataset's Notes in
    /// Author, carried in the EPUB as `data-dataset-view`, and worn by the
    /// cube when it opens.
    struct VisualSettings: Codable, Equatable {
        var v = 1
        var x: String?
        var y: String?
        var z: String?
        var size: String?
        var colour: String?
        var shape: String?
        var flag: String?
        var side: Float?
        var colourChoice: [String: Int]?
        var shapeChoice: [String: Int]?
        /// The shape every point takes.
        var pointShape: Int?
        // The Shapes (5 Dec 2026).
        var form: String?
        var terrainBins: Int?
        var terrainLog: Bool?
        var terrainMean: Bool?
        var galaxy: [String]?
        var trueWidth: String?
        var trueHeight: String?
        var trueDepth: String?
        var trueUnit: String?
        var trueOrder: String?
        // Globe (5 Dec 2026).
        var lat: String?
        var lon: String?
        var place: String?
        var mapStyle: String?
        var mapFlat: Bool?
        // Soft Edge and Lines (7 Dec 2026).
        var soft: String?
        var lines: String?
        var linePlane: String?
    }
    /// What the copied line begins with — what Author looks for in a Note.
    static let visualSettingsPrefix = "Origami Text cube view: "

    /// The cube's settings as the one line Copy Visual Settings writes.
    func visualSettingsLine(for id: String) -> String? {
        guard let cube = cubes[id] else { return nil }
        let names = cube.table.fields.map(\.name)
        func name(_ column: Int?) -> String? { column.flatMap { names.indices.contains($0) ? names[$0] : nil } }
        let settings = VisualSettings(
            x: name(cube.axes[0]), y: name(cube.axes[1]), z: name(cube.axes[2]),
            size: name(cube.size), colour: name(cube.colour), shape: name(cube.shape), flag: name(cube.flag),
            side: (cube.side * 100).rounded() / 100,
            colourChoice: cube.colourChoice.isEmpty ? nil : cube.colourChoice,
            shapeChoice: cube.shapeChoice.isEmpty ? nil : cube.shapeChoice,
            pointShape: cube.pointShape == 0 ? nil : cube.pointShape,
            form: cube.form == .scatter ? nil : cube.form.rawValue,
            terrainBins: cube.form == .terrain ? cube.terrainBins : nil,
            terrainLog: cube.form == .terrain ? cube.terrainLog : nil,
            terrainMean: cube.form == .terrain ? cube.terrainMean : nil,
            galaxy: cube.form == .galaxy ? cube.galaxyColumns.compactMap { name($0) } : nil,
            trueWidth: cube.form == .trueScale ? name(cube.trueWidth) : nil,
            trueHeight: cube.form == .trueScale ? name(cube.trueHeight) : nil,
            trueDepth: cube.form == .trueScale ? name(cube.trueDepth) : nil,
            trueUnit: cube.form == .trueScale ? cube.trueUnit.rawValue : nil,
            trueOrder: cube.form == .trueScale ? name(cube.trueOrder) : nil,
            lat: cube.isGeographic ? name(cube.globeLat) : nil,
            lon: cube.isGeographic ? name(cube.globeLon) : nil,
            place: cube.isGeographic ? name(cube.globePlace) : nil,
            mapStyle: cube.form == .map ? cube.mapStyle.rawValue : nil,
            mapFlat: cube.form == .map && cube.mapFlat ? true : nil,
            soft: name(cube.soft), lines: name(cube.lines),
            linePlane: cube.lines != nil && cube.linePlane != .space ? cube.linePlane.rawValue : nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(settings), let json = String(data: data, encoding: .utf8) else { return nil }
        return Self.visualSettingsPrefix + json
    }

    /// Copy Visual Settings: the line on the clipboard (Universal Clipboard
    /// carries it to the Mac), and the note saying where it goes.
    func copyVisualSettings(_ id: String) {
        guard let line = visualSettingsLine(for: id) else { return }
        UIPasteboard.general.string = line
        cubes[id]?.copiedNotice = true
    }

    func dismissCopiedNotice(_ id: String) {
        cubes[id]?.copiedNotice = false
    }

    /// Settings read back from a dataset's `view` (the JSON, with or
    /// without the line's prefix).
    nonisolated static func visualSettings(from text: String?) -> VisualSettings? {
        guard let text, let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let data = String(text[start...end]).data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(VisualSettings.self, from: data)
    }

    /// A cube put as its settings say: each named column that the data has
    /// takes its role (exact name first, then ignoring case); a name it
    /// lacks leaves the cube's own choice.
    static func apply(_ settings: VisualSettings, to cube: inout Cube) {
        let names = cube.table.fields.map(\.name)
        func column(_ name: String?) -> Int? {
            guard let name else { return nil }
            return names.firstIndex(of: name)
                ?? names.firstIndex { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
        let table = cube.table
        for (axis, name) in [settings.x, settings.y, settings.z].enumerated() {
            if let c = column(name), table.isNumeric(c) { cube.axes[axis] = c }
        }
        if let c = column(settings.size), table.isNumeric(c) { cube.size = c }
        if let c = column(settings.colour) { cube.colour = c }
        if let c = column(settings.shape) { cube.shape = c }
        if let c = column(settings.flag), cube.countryColumns.contains(c) { cube.flag = c }
        if let side = settings.side, side.isFinite { cube.side = min(max(side, 0.2), 3) }
        if cube.colour != nil, let picks = settings.colourChoice {
            cube.colourChoice = picks.filter { pickColours.indices.contains($0.value) }
        }
        if cube.shape != nil, let picks = settings.shapeChoice {
            cube.shapeChoice = picks.filter { pointShapes.indices.contains($0.value) }
        }
        if let shape = settings.pointShape, pointShapes.indices.contains(shape) { cube.pointShape = shape }
        // The Shapes.
        if let form = settings.form.flatMap(CubeForm.init(rawValue:)), form.isBuilt { cube.form = form }
        if let bins = settings.terrainBins { cube.terrainBins = min(max(bins, 6), 120) }
        if let log = settings.terrainLog { cube.terrainLog = log }
        if let mean = settings.terrainMean { cube.terrainMean = mean }
        if let names = settings.galaxy {
            let found = names.compactMap { column($0) }.filter { table.isNumeric($0) }
            if found.count >= 3 { cube.galaxyColumns = found; cube.galaxy = nil }
        }
        func numeric(_ name: String?) -> Int? { column(name).flatMap { table.isNumeric($0) ? $0 : nil } }
        if let c = numeric(settings.trueWidth) { cube.trueWidth = c }
        if let c = numeric(settings.trueHeight) { cube.trueHeight = c }
        if let c = numeric(settings.trueDepth) { cube.trueDepth = c }
        if let c = numeric(settings.trueOrder) { cube.trueOrder = c }
        if let unit = settings.trueUnit.flatMap(TrueScaleUnit.init(rawValue:)) { cube.trueUnit = unit }
        if let c = numeric(settings.lat) { cube.globeLat = c }
        if let c = numeric(settings.lon) { cube.globeLon = c }
        if let c = column(settings.place), !table.isNumeric(c) { cube.globePlace = c }
        if let style = settings.mapStyle.flatMap(CubeMapStyle.init(rawValue:)) { cube.mapStyle = style }
        if let flat = settings.mapFlat { cube.mapFlat = flat }
        if let c = numeric(settings.soft) { cube.soft = c }
        if let c = column(settings.lines) { cube.lines = c }
        if let plane = settings.linePlane.flatMap(CubeLinePlane.init(rawValue:)) { cube.linePlane = plane }
        if cube.isGeographic { guessGlobeColumns(&cube) }
    }

    /// Globe's columns, where none are chosen: a number column named for
    /// latitude (lat, latitude, decimalLatitude…) and one for longitude
    /// (lon, lng, long, longitude…), each with values that could be so.
    static func guessGlobeColumns(_ cube: inout Cube) {
        let table = cube.table
        func find(_ words: [String], prefixes: [String], limit: Double) -> Int? {
            let numeric = table.fields.indices.filter { column in
                guard table.isNumeric(column), let range = table.range(of: column) else { return false }
                return range.lowerBound >= -limit && range.upperBound <= limit
            }
            func key(_ column: Int) -> String {
                table.fields[column].name.lowercased().filter { $0.isLetter }
            }
            return numeric.first { words.contains(key($0)) }
                ?? numeric.first { column in prefixes.contains { key(column).hasPrefix($0) || key(column).hasSuffix($0) } }
        }
        if cube.globeLat == nil {
            cube.globeLat = find(["lat", "latitude", "decimallatitude"], prefixes: ["latitude", "lat"], limit: 90)
        }
        if cube.globeLon == nil {
            cube.globeLon = find(["lon", "lng", "long", "longitude", "decimallongitude"],
                                 prefixes: ["longitude", "lon", "lng"], limit: 180)
        }
        // No coordinates: a column of countries, or one named for places.
        if (cube.globeLat == nil || cube.globeLon == nil), cube.globePlace == nil {
            let words = table.fields.indices.filter { !table.isNumeric($0) }
            let placeWords = ["place", "city", "country", "location", "town", "region", "site", "state", "nation"]
            cube.globePlace = words.first { cube.countryColumns.contains($0) }
                ?? words.first { column in placeWords.contains { table.fields[column].name.lowercased().contains($0) } }
        }
    }

    /// One value tried: a number column raised or lowered by a percentage —
    /// for every row, or only the rows of one colour group.
    struct WhatIf: Identifiable, Equatable {
        let id = UUID()
        var column: Int
        var percent: Double = 0
        /// The Colour column's group it is tried for, nil for every row.
        var group: String?
    }

    /// A key entry being chosen for: a colour group's, or a shape group's.
    enum Picking: Equatable {
        case colour(String)
        case shape(String)
    }

    /// What a column can be given to.
    enum Role: CaseIterable, Identifiable {
        case x, y, z, size, colour, shape, flag, soft, lines
        var id: Self { self }
        var title: String {
            switch self {
            case .x: "X"
            case .y: "Y"
            case .z: "Z"
            case .size: "Size"
            case .colour: "Colour"
            // "Object Shape" (5 Dec 2026, Frode), apart from the Shapes tab.
            case .shape: "Object Shape"
            case .flag: "Flag"
            case .soft: "Soft Edge"
            case .lines: "Lines"
            }
        }
        /// Axes, size and soft edge need numbers; colour, shape and lines
        /// take anything — words by their values, numbers by ranges.
        var needsNumbers: Bool { ![.colour, .shape, .flag, .lines].contains(self) }
    }
    private(set) var cubes: [String: Cube] = [:]
    /// Cubes still being read: their titles.
    private(set) var loading: [String: String] = [:]

    @ObservationIgnored private var holders: [String: Entity] = [:]
    @ObservationIgnored private var pointsEntities: [String: Entity] = [:]
    /// Each globe's points as drawn, for Open Interatlas (CubeGlobe.swift).
    @ObservationIgnored var globeExports: [String: GlobeExport] = [:]
    /// Bumped each time a map's marks are drawn again — what its panel
    /// watches, the exports themselves being unobserved.
    var mapRevision: [String: Int] = [:]
    /// A map's word over a pinched mark: the mark, and what it says.
    var mapNotes: [String: (index: Int, text: String)] = [:]
    /// A mark pinched on a map — the room turns its reading (set by the room).
    @ObservationIgnored var markPinched: (String, Int) -> Void = { _, _ in }

    /// Whether any cube stands as a globe — the arm offers Open Interatlas.
    var anyGlobe: Bool { cubes.values.contains { $0.isGeographic } }

    /// Whether the room steps aside (5 Dec 2026, Frode: "leave the document
    /// open when the globe is open, only the data cube should close the
    /// document"): any cube but a globe — and a Places globe still being
    /// read is a globe already.
    var clearsRoom: Bool {
        guard isShowing else { return false }
        return cubes.values.contains { !$0.isGeographic }
            || loading.keys.contains { !$0.hasPrefix(Self.placesPrefix) }
    }
    /// The id a reading's Places globe takes: this, then the reading's id.
    static let placesPrefix = "places:"

    /// A globe's point the hand can pinch: its name, then its index in the
    /// globe's export.
    static let globePointPrefix = "globePoint:"
    /// Past this many points a globe gives them no targets of their own.
    static let globeTargetLimit = 3000

    /// The globe and the point a pinched entity is, if it is one.
    func globePoint(for entity: Entity) -> (id: String, index: Int)? {
        guard entity.name.hasPrefix(Self.globePointPrefix),
              let index = Int(entity.name.dropFirst(Self.globePointPrefix.count)),
              let holder = entity.parent?.parent, holder.name.hasPrefix("dataCube:") else { return nil }
        return (String(holder.name.dropFirst("dataCube:".count)), index)
    }

    /// A word over a pinched point — its name, and which mention — that
    /// stays until another point is pinched or the globe is drawn again.
    func showPointNote(_ id: String, index: Int, text: String) {
        if cubes[id]?.form == .map {
            mapNotes[id] = (index, text)
            return
        }
        guard let points = pointsEntities[id], let export = globeExports[id],
              export.places.indices.contains(index) else { return }
        points.findEntity(named: "globePointNote")?.removeFromParent()
        let note = Entity()
        note.name = "globePointNote"
        note.components.set(ViewAttachmentComponent(rootView: GlobePointNote(text: text)))
        note.components.set(BillboardComponent())
        let at = export.places[index]
        note.position = at + simd_normalize(at) * 0.03
        points.addChild(note)
    }

    /// The globe or map standing that shows the place some selected words
    /// name (6 Dec 2026, Frode: "Show on Globe"): the reading's own Places
    /// first, then any other; the words as a place's name, or a place's name
    /// as a word within them, the longest such.
    func geographicMatch(for text: String, docID: String?) -> (id: String, index: Int, isMap: Bool)? {
        let words = PlaceFinder.fold(PlaceFinder.clean(text))
        guard !words.isEmpty else { return nil }
        let own = docID.map { Self.placesPrefix + $0 }
        let order = cubes.values.filter(\.isGeographic).map(\.id).sorted { a, _ in a == own }
        for id in order {
            guard let export = globeExports[id], let cube = cubes[id] else { continue }
            let names = export.labels.map { PlaceFinder.fold($0) }
            if let exact = names.firstIndex(of: words) { return (id, exact, cube.form == .map) }
            let padded = " " + String(words.map { $0.isLetter || $0.isNumber ? $0 : " " }) + " "
            let within = names.indices.filter { names[$0].count > 1 && padded.contains(" " + names[$0] + " ") }
            if let best = within.max(by: { names[$0].count < names[$1].count }) { return (id, best, cube.form == .map) }
        }
        return nil
    }

    /// A place chosen from the reading (Show on Globe): on a globe the Earth
    /// turns to bring it before the cube's front, a yellow halo stands on it
    /// and its name over it; on a map its mark is ringed and named.
    func select(_ id: String, index: Int) {
        guard let export = globeExports[id], export.places.indices.contains(index), let cube = cubes[id] else { return }
        let name = export.labels.indices.contains(index) ? export.labels[index] : ""
        showPointNote(id, index: index, text: name)
        guard cube.form == .globe, let points = pointsEntities[id] else { return }
        points.findEntity(named: "globePointHalo")?.removeFromParent()
        let at = export.places[index]
        let r = max(0.0018, cube.side * 0.004)
        var material = UnlitMaterial(color: UIColor(red: 1, green: 0.85, blue: 0.2, alpha: 1))
        material.blending = .transparent(opacity: .init(floatLiteral: 0.55))
        let halo = ModelEntity(mesh: .generateSphere(radius: max(r * 3, 0.006)), materials: [material])
        halo.name = "globePointHalo"
        halo.position = at
        points.addChild(halo)
        // The Earth turned about its axis so the place faces the front.
        var turned = points.transform
        turned.rotation = simd_quatf(angle: -Float(export.lon[index] * .pi / 180), axis: [0, 1, 0])
        points.move(to: turned, relativeTo: points.parent, duration: 0.8, timingFunction: .easeInOut)
    }

    /// A row's words in a column, by name — what a pinched point reads.
    func value(_ id: String, row: Int, column name: String) -> String? {
        guard let cube = cubes[id], let column = cube.table.fields.firstIndex(where: { $0.name == name }),
              cube.table.rows.indices.contains(row) else { return nil }
        return cube.table.rows[row][column]
    }

    /// Where on the Earth faces the reader now — the point of a globe
    /// nearest `head` — as latitude and longitude in degrees.
    func globeFacing(_ id: String, head: SIMD3<Float>?) -> (lat: Double, lon: Double)? {
        guard let head, let points = pointsEntities[id] else { return nil }
        let local = points.convert(position: head, from: nil)
        guard simd_length(local) > 1e-4 else { return nil }
        let n = simd_normalize(local)
        return (asin(Double(min(max(n.y, -1), 1))) * 180 / .pi, atan2(Double(n.x), Double(n.z)) * 180 / .pi)
    }

    private init() {
        root.name = "dataCubes"
    }

    // MARK: Opening

    /// Reads the dataset and stands its cube at `place`, facing `toward`
    /// (the reader's head). One already standing stays where it is (5 Dec
    /// 2026, Frode: the fists, one then the other, are the only way to move
    /// it).
    func open(id: String, figure: LiquidDoc.DatasetFigure, url: URL,
              at place: SIMD3<Float>, toward head: SIMD3<Float>?, from origin: SIMD3<Float>? = nil) {
        open(id: id, title: figure.title.isEmpty ? (figure.filename ?? "Dataset") : figure.title,
             credit: figure.credit, view: figure.view, at: place, toward: head, from: origin) {
            DatasetTable.load(url: url, figure: figure)
        }
    }

    /// A cube stood from a table made some other way — the places a
    /// reading names (5 Dec 2026, PlaceFinder). `configure` sets it up
    /// before any saved settings; `emptyNote` says why nothing stands when
    /// the table comes back empty; `notePlace` is where the reading and
    /// that note stand, when not where the cube will (6 Dec 2026, Frode:
    /// "show the dialog in front of the document not behind it").
    func open(id: String, title: String, credit: String?, view: String? = nil,
              at place: SIMD3<Float>, toward head: SIMD3<Float>?, from origin: SIMD3<Float>? = nil,
              emptyNote: String? = nil, notePlace: SIMD3<Float>? = nil,
              configure: ((inout Cube) -> Void)? = nil, finally: ((inout Cube) -> Void)? = nil,
              load: @escaping @Sendable () async -> DatasetTable?) {
        if let origin { origins[id] = origin }
        if holders[id] != nil { return }
        guard loading[id] == nil else { return }
        loading[id] = title
        let placeholder = Entity()
        placeholder.components.set(ViewAttachmentComponent(rootView: DataCubeLoading(title: title)))
        root.addChild(placeholder)
        stand(placeholder, at: notePlace ?? place, toward: head)
        Task { @MainActor in
            let loaded = await Task.detached(priority: .userInitiated) { () -> (DatasetTable, [String], Set<Int>)? in
                guard let table = await load() else { return nil }
                let countries = Set(table.fields.indices.filter { !table.isNumeric($0) && CubeFlags.isCountryColumn(table, column: $0) })
                return (table, DataCubes.summaries(of: table), countries)
            }.value
            let table = loaded?.0
            // Put away while it was read (closeAll): it never stands.
            guard loading.removeValue(forKey: id) != nil else { placeholder.removeFromParent(); return }
            guard let table, !table.rows.isEmpty else {
                // Said, for a moment, rather than nothing at all.
                if let emptyNote {
                    placeholder.components.set(ViewAttachmentComponent(rootView: DataCubeLoading(title: title, note: emptyNote)))
                    try? await Task.sleep(for: .seconds(4))
                }
                placeholder.removeFromParent()
                return
            }
            placeholder.removeFromParent()
            // The most complete numeric columns first, so the fewest rows
            // go unplotted for want of a value (a blank GDP hid half of
            // OWID's countries); their order in the file breaks ties.
            var filled: [Int: Int] = [:]
            for column in table.fields.indices where table.isNumeric(column) {
                filled[column] = table.numbers[column].reduce(0) { $1 == nil ? $0 : $0 + 1 }
            }
            let numeric: [Int] = filled.keys.sorted { a, b in
                let fa = filled[a] ?? 0, fb = filled[b] ?? 0
                return fa != fb ? fa > fb : a < b
            }
            // A date (time) across where there is one, then the next two up
            // and in depth.
            var axes: [Int] = []
            if let date = numeric.first(where: { table.fields[$0].kind == "date" }) { axes.append(date) }
            for column in numeric where !axes.contains(column) && axes.count < 3 { axes.append(column) }
            while axes.count < 3 { axes.append(axes.last ?? 0) }
            var cube = Cube(id: id, title: title, table: table, axes: axes)
            cube.summaries = loaded?.1 ?? []
            cube.countryColumns = loaded?.2 ?? []
            cube.credit = credit
            configure?(&cube)
            // As the writer saved it to be seen, where the data allows.
            if let settings = Self.visualSettings(from: view) {
                Self.apply(settings, to: &cube)
            }
            // Then as it was last left in this space, which is newer.
            let saved = savedCube(id)
            if let saved {
                Self.apply(saved.settings, to: &cube)
                cube.shapesTab = saved.shapesTab ?? false
            }
            // What the reader asked for as they opened it wins over all.
            finally?(&cube)
            cubes[id] = cube
            build(id, at: place, toward: head)
            // Its size by the hands, as it was.
            if let saved, saved.scale.isFinite, abs(saved.scale - 1) > 0.001, let holder = holders[id] {
                holder.setScale(SIMD3<Float>(repeating: min(max(saved.scale, 0.15), 12)), relativeTo: nil)
                fitEdgeTitles(holder)
            }
        }
    }

    func close(_ id: String) {
        holders.removeValue(forKey: id)?.removeFromParent()
        pointsEntities[id] = nil
        turnSubscriptions[id]?.forEach { $0.cancel() }
        turnSubscriptions[id] = nil
        editPanels.removeValue(forKey: id)?.removeFromParent()
        columnsPanelStart[id] = nil
        origins[id] = nil
        cubes[id] = nil
    }

    /// Every cube put away — and any still being read never stands.
    func closeAll() {
        for id in Array(cubes.keys) {
            // Kept as it stands, however it is put away.
            // (Not while folding: it was kept before it shrank, and kept now
            // it would reopen at the size it shrank to.)
            if !folding { persist(id, now: true) }
            close(id)
        }
        root.children.removeAll()
        loading = [:]
    }

    // MARK: Editing

    func toggleEditing(_ id: String) {
        guard var cube = cubes[id] else { return }
        cube.editing.toggle()
        cube.choosing = nil
        cubes[id] = cube
        refreshFaces(id)
    }

    func choose(axis: Int, column: Int, for id: String) {
        guard var cube = cubes[id], cube.axes.indices.contains(axis) else { return }
        cube.axes[axis] = column
        cube.choosing = nil
        cubes[id] = cube
        plot(id)
    }

    /// A column given a role from the columns panel. An axis takes it in
    /// place of its own; size, colour and shape take it, or — tapped
    /// again — let it go.
    func assign(_ role: Role, column: Int, for id: String) {
        guard var cube = cubes[id], cube.table.fields.indices.contains(column) else { return }
        switch role {
        case .x: cube.axes[0] = column
        case .y: cube.axes[1] = column
        case .z: cube.axes[2] = column
        case .size: cube.size = cube.size == column ? nil : column
        case .colour:
            cube.colour = cube.colour == column ? nil : column
            cube.colourChoice = [:]
        case .shape:
            cube.shape = cube.shape == column ? nil : column
            cube.shapeChoice = [:]
        case .flag:
            cube.flag = cube.flag == column ? nil : column
        case .soft: cube.soft = cube.soft == column ? nil : column
        case .lines: cube.lines = cube.lines == column ? nil : column
        }
        cube.choosing = nil
        cube.picking = nil
        cubes[id] = cube
        plot(id)
    }

    /// A key entry pinched: its alternatives open, or close again.
    func togglePicking(_ picking: Picking, for id: String) {
        guard var cube = cubes[id] else { return }
        cube.picking = cube.picking == picking ? nil : picking
        cubes[id] = cube
    }

    /// Another colour chosen for a group: its points wear it.
    func choose(colour index: Int, for label: String, in id: String) {
        guard var cube = cubes[id], Self.pickColours.indices.contains(index) else { return }
        cube.colourChoice[label] = index
        cube.picking = nil
        cubes[id] = cube
        plot(id)
    }

    /// The shape every point takes, unless Object Shape or Flag says other.
    func setPointShape(_ id: String, _ shape: Int) {
        guard var cube = cubes[id], Self.pointShapes.indices.contains(shape) else { return }
        cube.pointShape = shape
        cubes[id] = cube
        plot(id)
    }

    /// Another shape chosen for a group.
    func choose(shape index: Int, for label: String, in id: String) {
        guard var cube = cubes[id], Self.pointShapes.indices.contains(index) else { return }
        cube.shapeChoice[label] = index
        cube.picking = nil
        cubes[id] = cube
        plot(id)
    }

    /// What a pinch on a key's colour may change it to: the eight word
    /// colours, then white, grey, a deep red and a navy.
    static let pickColours: [UIColor] = categoryColours + [
        UIColor(white: 0.95, alpha: 1),
        noneColour,
        UIColor(red: 0.62, green: 0.12, blue: 0.16, alpha: 1),
        UIColor(red: 0.16, green: 0.22, blue: 0.60, alpha: 1)
    ]

    /// Whether a column holds a role now.
    static func holds(_ role: Role, column: Int, in cube: Cube) -> Bool {
        switch role {
        case .x: cube.axes[0] == column
        case .y: cube.axes[1] == column
        case .z: cube.axes[2] == column
        case .size: cube.size == column
        case .colour: cube.colour == column
        case .shape: cube.shape == column
        case .flag: cube.flag == column
        case .soft: cube.soft == column
        case .lines: cube.lines == column
        }
    }

    /// Where the lines are drawn: in space, or flat on a plane of the frame.
    func setLinePlane(_ id: String, _ plane: CubeLinePlane) {
        guard var cube = cubes[id], cube.linePlane != plane else { return }
        cube.linePlane = plane
        cubes[id] = cube
        plot(id)
    }

    // MARK: Columns in groups — colour and shape

    /// Each row's group, and what each group is.
    struct Binning {
        var labels: [String]
        var perRow: [Int]
        /// Ranges of a number, in order — coloured light to dark, not apart.
        var isRange: Bool
    }

    /// A column in at most `most` groups. Words: the commonest values,
    /// the rest as Other. Numbers: each value its own group when there are
    /// few, else even ranges. Blank: None, last.
    nonisolated static func bins(_ table: DatasetTable, column: Int, most: Int) -> Binning {
        if table.isNumeric(column), let range = table.range(of: column) {
            let numbers = table.numbers[column]
            var distinct = Set<Double>()
            for case let value? in numbers {
                distinct.insert(value)
                if distinct.count > most { break }
            }
            let hasBlank = numbers.contains { $0 == nil }
            if distinct.count <= most - (hasBlank ? 1 : 0) {
                let values = distinct.sorted()
                let place = Dictionary(uniqueKeysWithValues: values.enumerated().map { ($1, $0) })
                let labels = values.map { DataCubeAxisLabel.short($0) } + (hasBlank ? ["None"] : [])
                let perRow = numbers.map { $0.flatMap { place[$0] } ?? values.count }
                return Binning(labels: labels, perRow: perRow, isRange: false)
            }
            let steps = max(2, most - (hasBlank ? 1 : 0))
            let span = range.upperBound - range.lowerBound
            var labels: [String] = (0..<steps).map { step in
                let low = range.lowerBound + span * Double(step) / Double(steps)
                let high = range.lowerBound + span * Double(step + 1) / Double(steps)
                return "\(DataCubeAxisLabel.short(low))–\(DataCubeAxisLabel.short(high))"
            }
            if hasBlank { labels.append("None") }
            let perRow = numbers.map { value -> Int in
                guard let value else { return steps }
                guard span > 0 else { return 0 }
                return min(steps - 1, Int((value - range.lowerBound) / span * Double(steps)))
            }
            return Binning(labels: labels, perRow: perRow, isRange: true)
        }
        var tally: [String: Int] = [:]
        let values = table.rows.map { row -> String in
            let value = row[column].trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? "None" : value
        }
        for value in values { tally[value, default: 0] += 1 }
        let commonest = tally.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        let kept = commonest.count <= most ? commonest : Array(commonest.prefix(most - 1))
        let place = Dictionary(uniqueKeysWithValues: kept.enumerated().map { ($1, $0) })
        let labels = kept + (commonest.count > most ? ["Other"] : [])
        let perRow = values.map { place[$0] ?? kept.count }
        return Binning(labels: labels, perRow: perRow, isRange: false)
    }

    /// Words apart: eight colours that differ, grey for None and Other.
    static let categoryColours: [UIColor] = [
        UIColor(red: 0.30, green: 0.65, blue: 1.00, alpha: 1),
        UIColor(red: 1.00, green: 0.60, blue: 0.20, alpha: 1),
        UIColor(red: 0.35, green: 0.85, blue: 0.45, alpha: 1),
        UIColor(red: 1.00, green: 0.35, blue: 0.40, alpha: 1),
        UIColor(red: 0.70, green: 0.50, blue: 1.00, alpha: 1),
        UIColor(red: 1.00, green: 0.88, blue: 0.30, alpha: 1),
        UIColor(red: 0.25, green: 0.85, blue: 0.85, alpha: 1),
        UIColor(red: 1.00, green: 0.50, blue: 0.80, alpha: 1)
    ]
    static let noneColour = UIColor(white: 0.6, alpha: 1)

    /// Ranges in order: deep blue through teal and green to yellow.
    static func rangeColour(_ t: Double) -> UIColor {
        let stops: [SIMD3<Double>] = [[0.27, 0.0, 0.33], [0.23, 0.32, 0.55], [0.13, 0.57, 0.55],
                                      [0.37, 0.79, 0.38], [0.99, 0.91, 0.14]]
        let x = min(max(t, 0), 1) * Double(stops.count - 1)
        let i = min(Int(x), stops.count - 2)
        let c = stops[i] + (stops[i + 1] - stops[i]) * (x - Double(i))
        return UIColor(red: c.x, green: c.y, blue: c.z, alpha: 1)
    }

    static func colours(for binning: Binning) -> [UIColor] {
        let real = binning.labels.filter { $0 != "None" && $0 != "Other" }.count
        return binning.labels.enumerated().map { index, label in
            if label == "None" || label == "Other" { return noneColour }
            if binning.isRange { return rangeColour(real > 1 ? Double(index) / Double(real - 1) : 0.5) }
            return categoryColours[index % categoryColours.count]
        }
    }

    /// The point shapes, and their key's symbols: diamond, cube, pyramid,
    /// slab.
    struct PointShape {
        let corners: [SIMD3<Float>]
        let faces: [UInt32]
        let symbol: String
    }
    static let pointShapes: [PointShape] = {
        let box: (SIMD3<Float>) -> [SIMD3<Float>] = { s in
            (0..<8).map { i in SIMD3<Float>(i & 1 == 0 ? -s.x : s.x, i & 2 == 0 ? -s.y : s.y, i & 4 == 0 ? -s.z : s.z) }
        }
        let boxFaces: [UInt32] = [0, 2, 6, 0, 6, 4, 1, 5, 7, 1, 7, 3, 0, 4, 5, 0, 5, 1,
                                  2, 3, 7, 2, 7, 6, 0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5]
        return [
            PointShape(corners: [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]],
                       faces: [0, 2, 4, 2, 1, 4, 1, 3, 4, 3, 0, 4, 2, 0, 5, 1, 2, 5, 3, 1, 5, 0, 3, 5],
                       symbol: "diamond.fill"),
            PointShape(corners: box([0.72, 0.72, 0.72]), faces: boxFaces, symbol: "square.fill"),
            PointShape(corners: [[1, 1, 1], [1, -1, -1], [-1, 1, -1], [-1, -1, 1]].map { $0 * 0.85 },
                       faces: [0, 1, 2, 0, 3, 1, 0, 2, 3, 1, 3, 2], symbol: "triangle.fill"),
            PointShape(corners: box([1.0, 0.3, 1.0]), faces: boxFaces, symbol: "rectangle.fill"),
            // A sphere (5 Dec 2026): an icosahedron, near enough at this size.
            PointShape(corners: { () -> [SIMD3<Float>] in
                let p: Float = (1 + Float(5).squareRoot()) / 2
                let raw: [SIMD3<Float>] = [[-1, p, 0], [1, p, 0], [-1, -p, 0], [1, -p, 0],
                                           [0, -1, p], [0, 1, p], [0, -1, -p], [0, 1, -p],
                                           [p, 0, -1], [p, 0, 1], [-p, 0, -1], [-p, 0, 1]]
                return raw.map { simd_normalize($0) * 0.9 }
            }(),
                       faces: [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2,
                               10, 7, 6, 7, 1, 8, 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5,
                               2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1],
                       symbol: "circle.fill")
        ]
    }()

    /// Each column in a word for the panel — read once, off the main thread.
    nonisolated static func summaries(of table: DatasetTable) -> [String] {
        table.fields.indices.map { column in
            if table.isNumeric(column), let range = table.range(of: column) {
                return "\(DataCubeAxisLabel.short(range.lowerBound)) – \(DataCubeAxisLabel.short(range.upperBound))"
            }
            var seen = Set<String>()
            for row in table.rows {
                let value = row[column].trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { seen.insert(value) }
                if seen.count > 999 { return "1,000+ values" }
            }
            return seen.count == 1 ? "1 value" : "\(seen.count) values"
        }
    }

    func toggleChooser(_ axis: Int, for id: String) {
        // Read, then write: reading `cubes` inside its own write is an
        // exclusivity violation (a crash).
        guard var cube = cubes[id] else { return }
        cube.choosing = cube.choosing == axis ? nil : axis
        cubes[id] = cube
    }

    /// The frame larger or smaller by a step: the points follow.
    func resize(_ id: String, by factor: Float) {
        guard var cube = cubes[id] else { return }
        cube.side = min(max(cube.side * factor, 0.2), 3)
        cubes[id] = cube
        frame(id)
        plot(id)
        refreshFaces(id)
    }

    // MARK: The Shapes (5 Dec 2026, Frode)

    func setShapesTab(_ id: String, _ shapes: Bool) {
        cubes[id]?.shapesTab = shapes
        cubes[id]?.whatIfTab = false
        persist(id)
    }

    func setWhatIfTab(_ id: String) {
        cubes[id]?.shapesTab = false
        cubes[id]?.whatIfTab = true
    }

    // MARK: What If (5 Dec 2026, Frode; profile §7.13.3)

    /// A number column to try: added at 0 %.
    func addWhatIf(_ id: String, column: Int) {
        guard var cube = cubes[id], cube.table.isNumeric(column) else { return }
        cube.whatIfs.append(WhatIf(column: column))
        cubes[id] = cube
    }

    /// Up or down by `step` percentage points (never below −100 %).
    func nudgeWhatIf(_ id: String, _ whatIf: UUID, by step: Double) {
        guard var cube = cubes[id], let at = cube.whatIfs.firstIndex(where: { $0.id == whatIf }) else { return }
        cube.whatIfs[at].percent = max(-100, cube.whatIfs[at].percent + step)
        cubes[id] = cube
        tryValues(id)
    }

    /// For every row, or one colour group's.
    func setWhatIfGroup(_ id: String, _ whatIf: UUID, group: String?) {
        guard var cube = cubes[id], let at = cube.whatIfs.firstIndex(where: { $0.id == whatIf }) else { return }
        cube.whatIfs[at].group = group
        cubes[id] = cube
        tryValues(id)
    }

    func removeWhatIf(_ id: String, _ whatIf: UUID) {
        cubes[id]?.whatIfs.removeAll { $0.id == whatIf }
        tryValues(id)
    }

    func resetWhatIfs(_ id: String) {
        cubes[id]?.whatIfs = []
        tryValues(id)
    }

    /// The tried table made again from the real one, and shown.
    private func tryValues(_ id: String) {
        guard var cube = cubes[id] else { return }
        let active = cube.whatIfs.filter { $0.percent != 0 }
        if active.isEmpty {
            cube.whatIfTable = nil
        } else {
            let base = cube.table
            var numbers = base.numbers
            // The Colour column's groups, read from the real values.
            let groups = cube.colour.map { Self.bins(base, column: $0, most: Self.categoryColours.count) }
            for whatIf in active {
                let factor = 1 + whatIf.percent / 100
                let wanted = whatIf.group.flatMap { label in groups?.labels.firstIndex(of: label) }
                if whatIf.group != nil && wanted == nil { continue }
                numbers[whatIf.column] = numbers[whatIf.column].enumerated().map { row, value in
                    guard let value else { return nil }
                    if let wanted, groups?.perRow[row] != wanted { return value }
                    return value * factor
                }
            }
            cube.whatIfTable = DatasetTable(trying: numbers, in: base)
        }
        cubes[id] = cube
        plot(id)
        if let holder = holders[id] {
            holder.findEntity(named: "whatIfBadge")?.isEnabled = cube.whatIfTable != nil
        }
    }

    /// What the badge says: every value tried.
    func whatIfSummary(_ cube: Cube) -> String {
        cube.whatIfs.filter { $0.percent != 0 }.map { whatIf in
            let sign = whatIf.percent > 0 ? "+" : "−"
            let amount = "\(sign)\(Int(abs(whatIf.percent).rounded()))%"
            let scope = whatIf.group.map { " (\($0))" } ?? ""
            return "\(cube.table.fields[whatIf.column].name) \(amount)\(scope)"
        }.joined(separator: " · ")
    }

    /// Another form for the data.
    func setForm(_ id: String, _ form: CubeForm) {
        guard form.isBuilt, var cube = cubes[id], cube.form != form else { return }
        cube.form = form
        if form == .galaxy, cube.galaxyColumns.count < 3 {
            cube.galaxyColumns = CubeShapes.galaxyDefaults(cube.table)
        }
        if form == .trueScale, cube.trueWidth == nil, cube.trueHeight == nil, cube.trueDepth == nil {
            // A first guess: the first numeric column whose name says size.
            let sizeWords = ["length", "svl", "height", "width", "size", "cm", "mm", "_m"]
            cube.trueWidth = cube.table.fields.indices.first { column in
                cube.table.isNumeric(column)
                    && sizeWords.contains { cube.table.fields[column].name.lowercased().contains($0) }
            }
            if let w = cube.trueWidth {
                let name = cube.table.fields[w].name.lowercased()
                cube.trueUnit = name.contains("mm") ? .mm : (name.contains("cm") ? .cm : .m)
            }
        }
        if form == .globe || form == .map { Self.guessGlobeColumns(&cube) }
        cubes[id] = cube
        plot(id)
    }

    func updateForm(_ id: String, _ change: (inout Cube) -> Void) {
        guard var cube = cubes[id] else { return }
        change(&cube)
        cubes[id] = cube
        plot(id)
    }

    /// Galaxy's components, worked out off the main thread.
    private func computeGalaxy(_ id: String) {
        guard var cube = cubes[id], !cube.galaxyWorking else { return }
        if cube.galaxyColumns.count < 3 { cube.galaxyColumns = CubeShapes.galaxyDefaults(cube.table) }
        guard cube.galaxyColumns.count >= 3 else {
            cube.formSummary = "Galaxy needs at least three number columns"
            cubes[id] = cube
            return
        }
        cube.galaxyWorking = true
        cube.formSummary = "Working out the components…"
        cubes[id] = cube
        let table = cube.table, columns = cube.galaxyColumns
        Task { @MainActor in
            let galaxy = await Task.detached(priority: .userInitiated) {
                CubeShapes.galaxy(table, columns: columns)
            }.value
            guard var cube = cubes[id] else { return }
            cube.galaxyWorking = false
            cube.galaxy = galaxy
            if galaxy == nil { cube.formSummary = "The components could not be found" }
            cubes[id] = cube
            if galaxy != nil { plot(id) }
        }
    }

    func toggleGalaxyColumn(_ id: String, _ column: Int) {
        guard var cube = cubes[id] else { return }
        if let at = cube.galaxyColumns.firstIndex(of: column) {
            cube.galaxyColumns.remove(at: at)
        } else {
            cube.galaxyColumns.append(column)
        }
        cube.galaxy = nil
        cubes[id] = cube
        if cube.form == .galaxy { plot(id) }
    }

    /// What each form shows of the cube itself: True Scale is at 1:1 —
    /// never scaled, its frame and axis titles away (5 Dec 2026, from the
    /// document: "No scaling is allowed in this mode").
    private func refreshForm(_ id: String) {
        guard let cube = cubes[id], let holder = holders[id] else { return }
        let trueScale = cube.form == .trueScale
        if var manipulation = holder.components[ManipulationComponent.self] {
            let wanted: ManipulationComponent.Dynamics.ScalingBehavior = trueScale ? .none : .unconstrained
            if manipulation.dynamics.scalingBehavior != wanted {
                manipulation.dynamics.scalingBehavior = wanted
                holder.components.set(manipulation)
            }
        }
        if trueScale, abs(holder.scale(relativeTo: nil).x - 1) > 0.001 {
            holder.setScale([1, 1, 1], relativeTo: nil)
        }
        // A globe has no axes: no titles on its edges, no choosers.
        let axes = !trueScale && !cube.isGeographic
        holder.findEntity(named: "edgeTitles")?.isEnabled = axes && !cube.editing
        holder.findEntity(named: "labels")?.isEnabled = axes && cube.editing
        for axis in 0..<3 {
            holder.findEntity(named: "chooser\(axis)")?.isEnabled = !cube.isGeographic && cube.editing
        }
        if trueScale {
            holder.findEntity(named: "frame")?.components.set(OpacityComponent(opacity: 0))
        }
    }

    // MARK: Ask (5 Dec 2026, Frode: the mapping for "whatever LLM is
    // available to the user in Origami visionOS")

    /// The reader's words to the model, which answers with the cube's own
    /// settings line; applied as a pasted one is.
    func ask(_ id: String, _ request: String) {
        let request = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty, var cube = cubes[id], !cube.asking else { return }
        cube.asking = true
        cube.askNote = "Asking…"
        cubes[id] = cube
        let instructions = CubeShapes.askInstructions(for: cube.table, countryColumns: cube.countryColumns)
        Task { @MainActor in
            var note: String
            do {
                let (text, model) = try await OrigamiLLM.shared.respond(instructions: instructions, to: request)
                if let settings = Self.visualSettings(from: text), var cube = cubes[id] {
                    Self.apply(settings, to: &cube)
                    cube.galaxy = nil
                    cubes[id] = cube
                    plot(id)
                    note = "Set by \(model)."
                } else {
                    note = "\(model) did not answer with settings."
                }
            } catch {
                note = error.localizedDescription
            }
            cubes[id]?.asking = false
            cubes[id]?.askNote = note
        }
    }

    // MARK: The columns panel carried by its bar (5 Dec 2026, Frode)

    @ObservationIgnored private var columnsPanelStart: [String: SIMD3<Float>] = [:]
    /// Each cube's Edit panel, standing in the room.
    @ObservationIgnored private var editPanels: [String: Entity] = [:]

    func moveColumnsPanel(_ id: String, travel: SIMD3<Float>) {
        guard let panel = editPanels[id] else { return }
        let start = columnsPanelStart[id] ?? panel.position(relativeTo: nil)
        columnsPanelStart[id] = start
        panel.setPosition(start + travel, relativeTo: nil)
    }

    /// The Edit panel before the reader: 80 cm ahead, a little to the left,
    /// its middle a hand below the eyes — or, with no head known, beside
    /// the cube.
    private func placeEditPanel(_ id: String, head: (position: SIMD3<Float>, forward: SIMD3<Float>)?) {
        guard let panel = editPanels[id] else { return }
        if let head {
            var forward = head.forward
            forward.y = 0
            forward = simd_length(forward) > 1e-3 ? simd_normalize(forward) : [0, 0, -1]
            let left = SIMD3<Float>(forward.z, 0, -forward.x)
            panel.setPosition(head.position + forward * 0.8 + left * 0.25 + [0, -0.12, 0], relativeTo: nil)
        } else if let holder = holders[id] {
            panel.setPosition(holder.position(relativeTo: nil) + [-0.7, 0, 0.3], relativeTo: nil)
        }
    }

    func endColumnsPanelMove(_ id: String) {
        columnsPanelStart[id] = nil
    }

    // MARK: Kept between openings (5 Dec 2026, Frode)

    /// "The settings for a layout of a cube needs to be stored in the
    /// Origami Text space, likely in JSON, so that when it is opened again it
    /// will look the same, same size etc": every cube's settings (the line
    /// Copy Visual Settings writes — columns, colours, shapes, flags, the
    /// Shape and its settings, the frame's side), its scale by the hands and
    /// the Edit panel's tab, by dataset id, in `origami-data-cubes.json` —
    /// in the community folder, so every headset opens it the same, and a
    /// copy in this one's own storage. Merged by date on writing, so another
    /// headset's newer cube stands. It reopens standing before the reader,
    /// as always, facing them.
    struct SavedCube: Codable {
        var settings: VisualSettings
        var scale: Float
        var shapesTab: Bool?
        var modified: Date
    }
    private struct CubeFile: Codable {
        var cubes: [String: SavedCube] = [:]
    }
    private static let fileName = "origami-data-cubes.json"

    /// The community folder — set by the room.
    @ObservationIgnored var community: () -> URL? = { nil }
    @ObservationIgnored private var pendingSave: [String: Task<Void, Never>] = [:]

    private static var mirrorURL: URL {
        let base = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent(fileName)
    }

    private static func withScope<T>(_ url: URL, _ body: (URL) -> T) -> T {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return body(url)
    }

    private static func readFile(_ url: URL) -> CubeFile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(CubeFile.self, from: data)
    }

    /// Both copies, the newer of each cube winning.
    private func readCubes() -> [String: SavedCube] {
        var merged = Self.readFile(Self.mirrorURL)?.cubes ?? [:]
        if let folder = community(),
           let shared = Self.withScope(folder, { Self.readFile($0.appendingPathComponent(Self.fileName)) }) {
            for (id, cube) in shared.cubes where (merged[id]?.modified ?? .distantPast) < cube.modified {
                merged[id] = cube
            }
        }
        return merged
    }

    private func savedCube(_ id: String) -> SavedCube? { readCubes()[id] }

    /// Kept a moment after the last change — or at once.
    func persist(_ id: String, now: Bool = false) {
        pendingSave[id]?.cancel()
        guard !now else { writeCube(id); return }
        pendingSave[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.writeCube(id)
        }
    }

    private func writeCube(_ id: String) {
        pendingSave[id] = nil
        guard let cube = cubes[id], let line = visualSettingsLine(for: id),
              let settings = Self.visualSettings(from: line) else { return }
        var all = readCubes()
        all[id] = SavedCube(settings: settings,
                            scale: holders[id]?.scale(relativeTo: nil).x ?? 1,
                            shapesTab: cube.shapesTab,
                            modified: Date())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(CubeFile(cubes: all)) else { return }
        try? data.write(to: Self.mirrorURL, options: .atomic)
        if let folder = community() {
            Self.withScope(folder) { try? data.write(to: $0.appendingPathComponent(Self.fileName), options: .atomic) }
        }
    }

    // MARK: Two pinches in the air (5 Dec 2026, Frode)

    /// Every cube scaled by `factor` of its size when the hands took it,
    /// and turned by `yaw` about its upright, its centre where it stood.
    func airPinch(begin: Bool) {
        for (id, holder) in holders {
            if begin {
                airStart[id] = (holder.scale(relativeTo: nil).x, Self.facing(holder.orientation(relativeTo: nil)))
            } else {
                airStart[id] = nil
                persist(id)
            }
        }
    }

    func airPinch(factor: Float, yaw: Float) {
        for (id, holder) in holders {
            guard let start = airStart[id], let cube = cubes[id] else { continue }
            // True Scale is at 1:1: it may be turned, never scaled.
            if cube.form != .trueScale {
                let scale = min(max(start.scale * factor, 0.15), 12)
                holder.setScale(SIMD3<Float>(repeating: scale), relativeTo: nil)
            }
            holder.setOrientation(simd_quatf(angle: start.yaw + yaw, axis: [0, 1, 0]), relativeTo: nil)
            fitEdgeTitles(holder)
        }
    }

    @ObservationIgnored private var airStart: [String: (scale: Float, yaw: Float)] = [:]

    // MARK: Turning by two hands (5 Dec 2026, Frode)

    /// The room's content, for the hands' events — set as the room adds
    /// the cubes.
    @ObservationIgnored private var content: RealityViewContent?
    @ObservationIgnored private var turnSubscriptions: [String: [EventSubscription]] = [:]
    /// Where each cube faced as the hands took it, and whether this hold's
    /// twist has yet passed the dead zone.
    @ObservationIgnored private var heldFacing: [String: Float] = [:]
    @ObservationIgnored private var turning: Set<String> = []
    /// Where each cube's centre stood as the hands took it.
    @ObservationIgnored private var heldCentre: [String: SIMD3<Float>] = [:]

    /// The fists' carry (5 Dec 2026): every cube moves by it.
    func carryAll(by delta: SIMD3<Float>) {
        for holder in holders.values {
            holder.setPosition(holder.position(relativeTo: nil) + delta, relativeTo: nil)
        }
    }
    /// A twist smaller than this turns nothing — a two-handed resize
    /// should not turn the cube; past it, the turn follows from there.
    static let turnDeadZone: Float = 10 * .pi / 180

    func install(in content: RealityViewContent) {
        self.content = content
        facingTick = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.showFacingTitles() }
        }
    }

    /// Where the reader's head is — set by the room.
    @ObservationIgnored var headPosition: () -> SIMD3<Float>? = { nil }
    @ObservationIgnored private var facingTick: EventSubscription?

    /// Each edge title shows the face turned toward the reader.
    private func showFacingTitles() {
        guard !holders.isEmpty, let head = headPosition() else { return }
        for holder in holders.values {
            guard let titles = holder.findEntity(named: "edgeTitles"), titles.isEnabled else { continue }
            for title in titles.children {
                let facing = simd_dot(title.convert(direction: [0, 0, 1], to: nil),
                                      head - title.position(relativeTo: nil)) >= 0
                for face in title.children {
                    let show = (face.name == "front") == facing
                    if face.isEnabled != show { face.isEnabled = show }
                }
            }
        }
    }

    // MARK: The room cleared while a cube stands (5 Dec 2026, Frode)

    /// A cube stands, or is being read: the room steps aside for it.
    var isShowing: Bool { (!cubes.isEmpty || !loading.isEmpty) && !folding }
    /// The cubes are flying home: the room is back already.
    private(set) var folding = false
    /// Where each cube came from — its reading, in the room — to fold back to.
    @ObservationIgnored private var origins: [String: SIMD3<Float>] = [:]

    /// Fold (5 Dec 2026, Frode: "on fold cube, animate it back to the
    /// document it came from"): the room returns, every cube shrinks as it
    /// flies to the reading it was opened from (or shrinks where it stands
    /// when that is not known), then is put away.
    func foldAll() {
        guard !cubes.isEmpty || !loading.isEmpty, !folding else { return }
        // Kept as it stands, before it goes.
        for id in cubes.keys { persist(id, now: true) }
        loading = [:]
        folding = true
        let duration: TimeInterval = 0.6
        for (id, holder) in holders {
            // Its panels and labels go first, so the cube flies bare.
            editPanels[id]?.isEnabled = false
            for name in ["labels", "edgeTitles", "chooser0", "chooser1", "chooser2"] {
                holder.findEntity(named: name)?.isEnabled = false
            }
            var home = holder.transform
            home.scale = SIMD3<Float>(repeating: 0.02)
            if let origin = origins[id] {
                let parentInverse = holder.parent?.transformMatrix(relativeTo: nil).inverse ?? matrix_identity_float4x4
                let local = parentInverse * SIMD4<Float>(origin, 1)
                home.translation = SIMD3<Float>(local.x, local.y, local.z)
            }
            holder.move(to: home, relativeTo: holder.parent, duration: duration, timingFunction: .easeIn)
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration + 0.05))
            closeAll()
            folding = false
        }
    }

    /// Edit, from the arm (5 Dec 2026): every cube into Edit, or all out.
    var anyEditing: Bool { cubes.values.contains { $0.editing } }
    func toggleEditingAll(head: (position: SIMD3<Float>, forward: SIMD3<Float>)? = nil) {
        let into = !anyEditing
        for id in cubes.keys where cubes[id]?.editing != into {
            if into { placeEditPanel(id, head: head) }
            toggleEditing(id)
        }
    }

    /// What the cube has put away, to be brought back as it was.
    @ObservationIgnored private var putAway: [ObjectIdentifier: Entity] = [:]
    @ObservationIgnored private var clearing: EventSubscription?

    /// "When a data cube is open hide all other elements, including all
    /// documents, concepts and main toolbar": every top-level piece of the
    /// room is put away but the cubes themselves, the arm menus and the
    /// hands' anchors (the fist and the chips ride them). Watched each
    /// frame, so what the room adds meanwhile goes too; off, only what was
    /// put away comes back.
    func clearRoom(_ on: Bool) {
        if on {
            guard clearing == nil, let content else { return }
            clearing = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
                MainActor.assumeIsolated { self?.putAwayTheRest() }
            }
            putAwayTheRest()
        } else {
            clearing?.cancel()
            clearing = nil
            for entity in putAway.values { entity.isEnabled = true }
            putAway = [:]
        }
    }

    private func putAwayTheRest() {
        guard let content else { return }
        for entity in content.entities where entity.isEnabled && !Self.staysWithCube(entity, root: root) {
            entity.isEnabled = false
            putAway[ObjectIdentifier(entity)] = entity
        }
    }

    private static func staysWithCube(_ entity: Entity, root: Entity) -> Bool {
        if entity === root || entity.name.hasPrefix("arm.menu") { return true }
        // Liquid Space stands through everything (6 Dec 2026).
        if entity.name == LiquidSpace.rootName { return true }
        // So does Find Data, to fetch the next while one stands (7 Dec 2026).
        if entity.name == FindData.rootName { return true }
        // Depth clears the room with this too (8 Dec 2026), and stands in it.
        if entity.name == ReadingDepthRoom.rootName { return true }
        if let anchor = entity as? AnchorEntity, case .hand = anchor.anchoring.target { return true }
        return false
    }

    /// The way a turn faces across the floor, as an angle round the upright.
    private static func facing(_ turn: simd_quatf) -> Float {
        var ahead = turn.act(SIMD3<Float>(0, 0, 1))
        ahead.y = 0
        if simd_length(ahead) < 1e-3 {
            var side = turn.act(SIMD3<Float>(1, 0, 0))
            side.y = 0
            return simd_length(side) > 1e-3 ? atan2(-side.z, side.x) : 0
        }
        return atan2(ahead.x, ahead.z)
    }

    /// After every move the hands make, the cube is stood straight again,
    /// keeping only its turn round the room's upright (as the standing 3D
    /// models are) — and only once the twist passes the dead zone, taken
    /// from there so it does not jump.
    private func keepUpright(_ holder: Entity, id: String) {
        guard let content else { return }
        let began = content.subscribe(to: ManipulationEvents.WillBegin.self, on: holder) { [weak self, weak holder] _ in
            MainActor.assumeIsolated {
                guard let self, let holder else { return }
                self.heldFacing[id] = Self.facing(holder.orientation(relativeTo: nil))
                self.heldCentre[id] = holder.position(relativeTo: nil)
                self.turning.remove(id)
            }
        }
        let moved = content.subscribe(to: ManipulationEvents.DidUpdateTransform.self, on: holder) { [weak self, weak holder] _ in
            MainActor.assumeIsolated {
                guard let self, let holder else { return }
                // Its centre stays where it stood, whatever the hands do.
                if let centre = self.heldCentre[id],
                   simd_distance(holder.position(relativeTo: nil), centre) > 0.0001 {
                    holder.setPosition(centre, relativeTo: nil)
                }
                self.fitEdgeTitles(holder)
                let now = Self.facing(holder.orientation(relativeTo: nil))
                let start = self.heldFacing[id] ?? now
                var twist = remainder(now - start, 2 * .pi)
                if !self.turning.contains(id) {
                    if abs(twist) < Self.turnDeadZone {
                        twist = 0
                    } else {
                        self.turning.insert(id)
                    }
                }
                if self.turning.contains(id) {
                    twist -= twist > 0 ? Self.turnDeadZone : -Self.turnDeadZone
                }
                let straight = simd_quatf(angle: start + twist, axis: [0, 1, 0])
                let current = holder.orientation(relativeTo: nil)
                if abs(simd_dot(current.vector, straight.vector)) < 0.99999 {
                    holder.setOrientation(straight, relativeTo: nil)
                }
            }
        }
        let ended = content.subscribe(to: ManipulationEvents.WillEnd.self, on: holder) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.heldFacing[id] = nil
                self?.heldCentre[id] = nil
                self?.turning.remove(id)
            }
        }
        turnSubscriptions[id] = [began, moved, ended]
    }

    // MARK: Turning by a post

    static let postName = "dataCubePost"

    /// A post held: whether it turns the cube (the other hand a fist when
    /// the pinch began) or carries it, and where things stood then.
    private struct PostHold {
        let id: String
        let turning: Bool
        let startPosition: SIMD3<Float>
        let startOrientation: simd_quatf
        let startAngle: Float
    }
    @ObservationIgnored private var postHold: PostHold?

    /// The cube whose post this is, if it is one.
    func cubeID(forPost entity: Entity) -> String? {
        guard entity.name == Self.postName,
              let holder = entity.parent?.parent,
              holder.name.hasPrefix("dataCube:") else { return nil }
        return String(holder.name.dropFirst("dataCube:".count))
    }

    /// The hand at `hand` (scene space) moves on a post. With a fist when
    /// the hold began, the cube turns about its upright as the hand goes
    /// round it — its bottom stays at the bottom; else it is carried by
    /// `travel`.
    func dragPost(_ entity: Entity, hand: SIMD3<Float>, travel: SIMD3<Float>, fist: Bool) {
        guard let id = cubeID(forPost: entity), let holder = holders[id] else { return }
        let centre = holder.position(relativeTo: nil)
        if postHold?.id != id {
            postHold = PostHold(id: id, turning: fist,
                                startPosition: centre,
                                startOrientation: holder.orientation(relativeTo: nil),
                                startAngle: atan2(hand.x - centre.x, hand.z - centre.z))
        }
        guard let hold = postHold else { return }
        // Turned with the other hand a fist; otherwise nothing — carrying
        // is the fists' (5 Dec 2026).
        guard hold.turning else { return }
        let angle = atan2(hand.x - hold.startPosition.x, hand.z - hold.startPosition.z)
        let turn = simd_quatf(angle: angle - hold.startAngle, axis: [0, 1, 0])
        holder.setOrientation(turn * hold.startOrientation, relativeTo: nil)
    }

    func endPost(_ entity: Entity) {
        if cubeID(forPost: entity) != nil { postHold = nil }
    }

    // MARK: Building

    private func stand(_ entity: Entity, at place: SIMD3<Float>, toward head: SIMD3<Float>?) {
        entity.setPosition(place, relativeTo: nil)
        if let head {
            var toHead = head - place
            toHead.y = 0
            if simd_length(toHead) > 0.01 {
                entity.setOrientation(simd_quatf(angle: atan2(toHead.x, toHead.z), axis: [0, 1, 0]), relativeTo: nil)
            }
        }
    }

    private func build(_ id: String, at place: SIMD3<Float>, toward head: SIMD3<Float>?) {
        let holder = Entity()
        holder.name = "dataCube:" + id
        root.addChild(holder)
        holders[id] = holder
        stand(holder, at: place, toward: head)
        // No hit box, nothing to pinch (5 Dec 2026, Frode: "it is expected
        // that the Cube will be larger than the person"): a box the cube's
        // size took every pinch meant for the arm and the panels once the
        // reader stood in or beside it. The fists carry it, one then both,
        // as everything in the room (`carryAll`); two pinches held in the
        // air scale it and turn it about its centre (`CubeAirPinch`); a
        // post, pinched with the other hand a fist, turns it.

        // Editing, one panel — the frame's controls at its head, then Data
        // Display and Shapes — standing in the ROOM, not in the cube (5 Dec
        // 2026, Frode: "I don't get the edit panel to open … it does not
        // show"): a child of the cube, it grew and moved with it, metres
        // away once the cube was room-sized. It opens before the reader
        // (`placeEditPanel`), at its own size whatever the cube's.
        let columns = Entity()
        columns.name = "columns:" + id
        columns.components.set(ViewAttachmentComponent(rootView: DataCubeColumnsPanel(id: id)))
        columns.components.set(BillboardComponent())
        columns.isEnabled = false
        root.addChild(columns)
        editPanels[id] = columns
        // What If's badge over the cube: tried values are said to be so.
        let badge = Entity()
        badge.name = "whatIfBadge"
        badge.components.set(ViewAttachmentComponent(rootView: DataCubeWhatIfBadge(id: id)))
        badge.components.set(BillboardComponent())
        badge.isEnabled = false
        holder.addChild(badge)
        let labels = Entity()
        labels.name = "labels"
        holder.addChild(labels)
        for axis in 0..<3 {
            let label = Entity()
            label.name = "label\(axis)"
            label.components.set(ViewAttachmentComponent(rootView: DataCubeAxisLabel(id: id, axis: axis)))
            labels.addChild(label)
            let chooser = Entity()
            chooser.name = "chooser\(axis)"
            chooser.components.set(ViewAttachmentComponent(rootView: DataCubeAxisChooser(id: id, axis: axis)))
            holder.addChild(chooser)
        }
        frame(id)
        plot(id)
        refreshFaces(id)
    }

    /// The frame's twelve edges, its collision for the hands, and where the
    /// controls and labels stand on it.
    private func frame(_ id: String) {
        guard let cube = cubes[id], let holder = holders[id] else { return }
        let s = cube.side, h = s / 2
        holder.findEntity(named: "frame")?.removeFromParent()
        let frame = Entity()
        frame.name = "frame"
        var material = UnlitMaterial(color: .white)
        material.blending = .transparent(opacity: .init(floatLiteral: 0.45))
        let bar: Float = 0.0015
        let mesh = (x: MeshResource.generateBox(size: [s, bar, bar]),
                    y: MeshResource.generateBox(size: [bar, s, bar]),
                    z: MeshResource.generateBox(size: [bar, bar, s]))
        for a in [-h, h] {
            for b in [-h, h] {
                let ex = ModelEntity(mesh: mesh.x, materials: [material]); ex.position = [0, a, b]
                let ey = ModelEntity(mesh: mesh.y, materials: [material]); ey.position = [a, 0, b]
                let ez = ModelEntity(mesh: mesh.z, materials: [material]); ez.position = [a, b, 0]
                for edge in [ex, ey, ez] { frame.addChild(edge) }
                // The vertical posts are handles of their own (5 Dec 2026,
                // Frode): pinched and held with the other hand a fist, the
                // cube turns about its upright; otherwise they carry it.
                ey.name = Self.postName
                ey.components.set(CollisionComponent(shapes: [.generateBox(size: [0.03, s, 0.03])]))
                ey.components.set(InputTargetComponent())
                ey.components.set(HoverEffectComponent())
            }
        }
        holder.addChild(frame)
        standEdgeTitles(id, in: holder, side: s)
        placeBadge(holder, side: s)
        // Edit at the bottom-right front corner, just outside it; the
        // frame's controls under it.

        // The axes named along their edges: X under the front's foot, Y up
        // the front's left edge, Z along the floor's left edge.
        holder.findEntity(named: "label0")?.position = [0, -h - 0.05, h + 0.01]
        holder.findEntity(named: "label1")?.position = [-h - 0.12, 0, h + 0.01]
        if let z = holder.findEntity(named: "label2") {
            z.position = [-h - 0.02, -h - 0.02, 0]
            z.orientation = simd_quatf(angle: -.pi / 2, axis: [0, 1, 0])
        }
    }

    // MARK: Titles where the edges are

    /// Which edges carry the dimensions' titles outside Edit (5 Dec 2026,
    /// Frode: "do not show the border but show titles of the dimensions on
    /// where the border is … we will likely need to experiment"). One
    /// switch, to try either.
    enum EdgeTitleLayout {
        /// Every edge: each title on the four edges running its way, the
        /// cube's outline drawn in words.
        case allEdges
        /// One corner's three: X along the front foot, Y up the front left,
        /// Z back along the left foot — as a chart's axes.
        case cornerAxes
    }
    static let edgeTitleLayout: EdgeTitleLayout = .allEdges
    /// Attachments lay out at 1360 points to the metre.
    static let pointsPerMetre: Float = 1360
    /// The edge titles' type, in points (18 pt ≈ 1.3 cm).
    static let edgeTitleSize: CGFloat = 18
    /// How much of the hands' scaling the edge titles take: the cube twice
    /// the size, the titles 2^0.3 ≈ 1.23 times — they stay readable, never
    /// grow with it.
    static let edgeTitleGrowth: Float = 0.3

    /// The edge titles held against the hands' scaling, but for a little.
    private func fitEdgeTitles(_ holder: Entity) {
        let scale = holder.scale(relativeTo: nil).x
        guard scale > 0, let titles = holder.findEntity(named: "edgeTitles") else { return }
        // Each title on its own, so each stays on its edge.
        let k = pow(scale, Self.edgeTitleGrowth - 1)
        for title in titles.children where abs(title.scale.x - k) > 0.001 {
            title.scale = SIMD3<Float>(repeating: k)
        }
    }

    /// The What If badge just above the cube's top.
    private func placeBadge(_ holder: Entity, side s: Float) {
        holder.findEntity(named: "whatIfBadge")?.position = [0, s / 2 + 0.08, 0]
    }

    /// The titles laid along the edges, each running the edge's way and
    /// turned out from its own side — made again when the frame is.
    private func standEdgeTitles(_ id: String, in holder: Entity, side s: Float) {
        holder.findEntity(named: "edgeTitles")?.removeFromParent()
        let titles = Entity()
        titles.name = "edgeTitles"
        let h = s / 2
        let out: Float = 0.003
        let turnY: (Float) -> simd_quatf = { simd_quatf(angle: $0, axis: [0, 1, 0]) }
        let upright = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        let all = Self.edgeTitleLayout == .allEdges
        func add(_ axis: Int, at position: SIMD3<Float>, _ orientation: simd_quatf) {
            // Two faces, back to back (5 Dec 2026, Frode: "labels on borders
            // should read correctly from front and back"): the one facing
            // the reader shows (`showFacingTitles`). The back is turned about
            // the text's upright for titles that lie along the floor and top
            // (so it reads left to right from behind), about the line of text
            // for those up the posts (so it still reads bottom to top).
            let title = Entity()
            title.position = position
            title.orientation = orientation
            let flip = simd_quatf(angle: .pi, axis: axis == 1 ? [1, 0, 0] : [0, 1, 0])
            for (name, turn) in [("front", simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)), ("back", flip)] {
                // Which way the numbers grow along this edge, as this face
                // reads: its reading direction against the axis.
                var increasing = SIMD3<Float>.zero
                increasing[axis] = 1
                let growsRight = simd_dot((orientation * turn).act([1, 0, 0]), increasing) > 0
                let face = Entity()
                face.name = name
                face.orientation = turn
                face.components.set(ViewAttachmentComponent(rootView: DataCubeEdgeTitle(id: id, axis: axis, side: s,
                                                                                          growsRight: growsRight)))
                face.isEnabled = name == "front"
                title.addChild(face)
            }
            titles.addChild(title)
        }
        for a in [-h, h] {
            for b in [-h, h] {
                // X: along the edges at height a, depth b — facing front or back.
                if all || (a < 0 && b > 0) {
                    add(0, at: [0, a, b + (b > 0 ? out : -out)], b > 0 ? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) : turnY(.pi))
                }
                // Y: up the posts at a, b — reading upward, facing front or back.
                if all || (a < 0 && b > 0) {
                    add(1, at: [a, 0, b + (b > 0 ? out : -out)], (b > 0 ? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) : turnY(.pi)) * upright)
                }
                // Z: along the side edges at a, height b — facing out of the side.
                if all || (a < 0 && b < 0) {
                    add(2, at: [a + (a > 0 ? out : -out), b, 0], turnY(a > 0 ? .pi / 2 : -.pi / 2))
                }
            }
        }
        holder.addChild(titles)
        fitEdgeTitles(holder)
    }

    /// The choosers on their sides, only while editing: X on the right
    /// side, Y lying on the top, Z on the front.
    private func refreshFaces(_ id: String) {
        guard let cube = cubes[id], let holder = holders[id] else { return }
        let h = cube.side / 2
        // The frame shows only while editing (5 Dec 2026, Frode). Unseen,
        // not gone: its posts still answer the hand, so a post with the
        // other hand a fist still turns the cube.
        holder.findEntity(named: "frame")?.components.set(OpacityComponent(opacity: cube.editing ? 1 : 0))
        editPanels[id]?.isEnabled = cube.editing
        // The cube takes no pinch in Edit, nor while walked in (5 Dec 2026,
        // Frode: Done on the arm "cannot be actioned", Size "very difficult
        // to tap"): its hit box is the whole cube, and a chit or button seen
        // through it — the arm inside an enlarged cube, the panel beyond it —
        // lost every pinch to the cube's own two-hand handling.
        // (Since 5 Dec 2026 the cube has no hit box at all — see `build`.)
        // Outside Edit the titles stand where the edges are; in Edit the
        // edges themselves, and the axis labels beside them.
        // A globe has no axes to title or choose.
        let axes = !cube.isGeographic
        holder.findEntity(named: "edgeTitles")?.isEnabled = axes && !cube.editing
        holder.findEntity(named: "labels")?.isEnabled = axes && cube.editing
        for axis in 0..<3 {
            guard let chooser = holder.findEntity(named: "chooser\(axis)") else { continue }
            chooser.isEnabled = axes && cube.editing
            switch axis {
            case 0:
                chooser.position = [h + 0.012, 0, 0]
                chooser.orientation = simd_quatf(angle: .pi / 2, axis: [0, 1, 0])
            case 1:
                chooser.position = [0, h + 0.012, 0]
                chooser.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
            default:
                chooser.position = [0, -h * 0.55, h + 0.012]
                chooser.orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            }
        }
    }

    /// A point for each row (an even sample past the limit), each at its
    /// three columns' places within the frame — one mesh of small
    /// octahedra, drawn in one call.
    private func plot(_ id: String) {
        guard var cube = cubes[id], let holder = holders[id] else { return }
        // Tried values where there are any (What If); the axes keep the real
        // ranges, so a tried change shows as a move.
        let table = cube.shownTable
        // The forms that are not a point per row (5 Dec 2026).
        switch cube.form {
        case .terrain:
            pointsEntities[id]?.removeFromParent()
            let made = CubeShapes.terrain(table, x: cube.axes[0], z: cube.axes[2],
                                          y: cube.terrainMean ? cube.axes[1] : nil,
                                          bins: cube.terrainBins, logHeight: cube.terrainLog, side: cube.side)
            holder.addChild(made.entity)
            pointsEntities[id] = made.entity
            cube.formSummary = made.summary
            cube.shown = table.rows.count
            cubes[id] = cube
            refreshForm(id)
            return
        case .trueScale:
            pointsEntities[id]?.removeFromParent()
            let colourBins = cube.colour.map { Self.bins(table, column: $0, most: Self.categoryColours.count) }
            let made = CubeShapes.trueScale(table, width: cube.trueWidth, height: cube.trueHeight,
                                            depth: cube.trueDepth, unit: cube.trueUnit, order: cube.trueOrder,
                                            colours: colourBins.map { Self.colours(for: $0) },
                                            colourOfRow: colourBins.map { bins in { bins.perRow[$0] } })
            // Its boxes start at the cube's bottom-left-front corner.
            let h = cube.side / 2
            made.entity.position = [-h, -h, h]
            holder.addChild(made.entity)
            pointsEntities[id] = made.entity
            cube.formSummary = made.summary
            cubes[id] = cube
            refreshForm(id)
            return
        case .galaxy where cube.galaxy == nil:
            computeGalaxy(id)
            return
        default:
            break
        }
        let ranges = (0..<3).map { cube.axisRange($0) ?? 0...1 }
        // Each axis's values: its column's — or, in Galaxy, its component's.
        let axisValues: [[Double?]] = cube.form == .galaxy && cube.galaxy != nil
            ? cube.galaxy!.coordinates
            : cube.axes.map { table.numbers[$0] }
        // What If: where each point really is, as faint ghosts.
        let ghostValues: [[Double?]]? = cube.whatIfTable != nil && cube.form == .scatter
            ? cube.axes.map { cube.table.numbers[$0] } : nil
        cube.formSummary = cube.form == .galaxy
            ? "\(cube.galaxyColumns.count) columns → 3 components (\(Int(((cube.galaxy?.explained.reduce(0, +) ?? 0) * 100).rounded()))% of the spread)"
            : ""
        let half = cube.side / 2 * 0.96
        let stride = max(1, (table.rows.count + Self.pointLimit - 1) / Self.pointLimit)
        let r = max(0.0018, cube.side * 0.004)
        // Colour, shape and size, when a column is given them: the points
        // gathered by colour and shape, one mesh for each pair.
        let colourBins = cube.colour.map { Self.bins(table, column: $0, most: Self.categoryColours.count) }
        // The suggested colours, each overridden by the reader's choice.
        let swatches: [UIColor] = colourBins.map { bins in
            zip(bins.labels, Self.colours(for: bins)).map { label, suggested in
                cube.colourChoice[label].map { Self.pickColours[$0] } ?? suggested
            }
        } ?? []
        let shapeBins = cube.shape.map { Self.bins(table, column: $0, most: Self.pointShapes.count) }
        // Each shape group's shape: its place in turn, or the reader's choice.
        let shapeForGroup: [Int] = shapeBins.map { bins in
            bins.labels.enumerated().map { index, label in
                cube.shapeChoice[label] ?? min(index, Self.pointShapes.count - 1)
            }
        } ?? []
        let sizeRange = cube.size.flatMap { cube.table.range(of: $0) }
        var positionsByGroup: [Int: [SIMD3<Float>]] = [:]
        var indicesByGroup: [Int: [UInt32]] = [:]
        // Flags (5 Dec 2026): each country's rows a quad wearing its flag,
        // one mesh per flag; a row whose value names no country (a region,
        // "World") stays a point.
        var flagForValue: [String: String?] = [:]
        var flagAspect: [String: Float] = [:]
        var flagPositions: [String: [SIMD3<Float>]] = [:]
        var flagUVs: [String: [SIMD2<Float>]] = [:]
        var flagIndices: [String: [UInt32]] = [:]
        var flagged = 0
        var shown = 0
        let plain = UIColor(red: 0.45, green: 0.8, blue: 1, alpha: 1)
        // Globe (5 Dec 2026, Frode): each row at its latitude and longitude
        // on an Earth filling the frame — and every point as drawn, kept for
        // Open Interatlas.
        let globe = cube.form == .globe
        // A map takes its rows as a globe does, then draws them flat.
        let geo = cube.isGeographic
        let globeRadius = cube.side / 2 * 0.9
        var export = GlobeExport()
        let labelColumn = geo ? (cube.globePlace ?? Self.labelColumn(table)) : nil
        var placeAt: [String: (lat: Double, lon: Double)?] = [:]
        // Soft Edge (7 Dec 2026): each row's uncertainty against the largest.
        let softMax: Double? = cube.soft.flatMap { column in
            cube.table.numbers[column].compactMap { $0.map(abs) }.max().flatMap { $0 > 0 ? $0 : nil }
        }
        var halos: [Halo] = []
        // Lines (7 Dec 2026): in the cube's own forms, never round the Earth.
        let lineColumn = geo ? nil : cube.lines
        let linePlane = cube.linePlane
        // A series runs along time where a date stands on one of its axes,
        // else along the plane's first axis.
        let orderAxis = (cube.form == .galaxy ? nil : linePlane.axes.first { table.fields[cube.axes[$0]].kind == "date" })
            ?? linePlane.firstAxis
        var stops: [LineStop] = []
        var row = 0
        while row < table.rows.count {
            defer { row += stride }
            var place = SIMD3<Float>()
            var latLon: (lat: Double, lon: Double)?
            if geo {
                var at: (lat: Double, lon: Double)?
                if let latColumn = cube.globeLat, let lonColumn = cube.globeLon {
                    if let lat = table.numbers[latColumn][row], let lon = table.numbers[lonColumn][row] { at = (lat, lon) }
                } else if let placeColumn = cube.globePlace {
                    // By name, each name looked for once.
                    let name = table.rows[row][placeColumn]
                    if let known = placeAt[name] {
                        at = known
                    } else {
                        let found = PlaceFinder.coordinate(for: name)
                        placeAt[name] = found
                        at = found
                    }
                }
                guard let at, abs(at.lat) <= 90, abs(at.lon) <= 360 else { continue }
                let lat = at.lat, lon = at.lon
                latLon = (lat, lon)
                place = Self.unitVector(lat: lat, lon: lon) * (globeRadius * 1.01)
            } else {
                var ok = true
                for axis in 0..<3 {
                    guard let value = axisValues[axis][row] else { ok = false; break }
                    let range = ranges[axis]
                    let span = range.upperBound - range.lowerBound
                    let t = span > 0 ? Float((value - range.lowerBound) / span) : 0.5
                    place[axis] = (t * 2 - 1) * half
                }
                guard ok else { continue }
            }
            let colour = colourBins?.perRow[row] ?? 0
            let shapeGroup = shapeBins?.perRow[row] ?? 0
            let shape = shapeForGroup.indices.contains(shapeGroup) ? shapeForGroup[shapeGroup] : cube.pointShape
            // Size: the smallest half the plain point, the largest 2.2×;
            // a row with no value the smallest.
            var scale: Float = 1
            if let column = cube.size, let range = sizeRange {
                let span = range.upperBound - range.lowerBound
                if let value = table.numbers[column][row] {
                    scale = 0.5 + 1.7 * Float(span > 0 ? (value - range.lowerBound) / span : 0.5)
                } else {
                    scale = 0.5
                }
            }
            if let latLon {
                let swatch = swatches.indices.contains(colour) ? swatches[colour] : plain
                var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
                swatch.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
                export.lat.append(latLon.lat)
                export.lon.append(latLon.lon)
                export.rgb += [Double(red), Double(green), Double(blue)]
                export.scale.append(Double(scale))
                export.shape.append(Double(shape))
                export.value.append(cube.size.flatMap { table.numbers[$0][row] } ?? .nan)
                export.labels.append(labelColumn.map { table.rows[row][$0].trimmingCharacters(in: .whitespaces) } ?? "")
                export.rows.append(row)
                export.places.append(place)
            }
            if let column = cube.soft, let most = softMax, let value = table.numbers[column][row] {
                let t = Float(min(1, abs(value) / most))
                if t > 0.02 {
                    halos.append(Halo(place: place, radius: r * scale * (1.8 + 4.2 * t), t: t, colour: colour))
                }
            }
            if let column = lineColumn {
                stops.append(LineStop(series: table.rows[row][column],
                                      order: axisValues[orderAxis][row] ?? Double(row), row: row,
                                      place: linePlane.flatten(place, half: half), colour: colour))
            }
            if let column = cube.flag {
                let value = table.rows[row][column]
                let code: String?
                if let known = flagForValue[value] {
                    code = known
                } else {
                    code = CubeFlags.code(for: value)
                    flagForValue[value] = code
                }
                if let code {
                    let aspect: Float
                    if let known = flagAspect[code] {
                        aspect = known
                    } else {
                        aspect = CubeFlags.texture(for: code)?.aspect ?? 1.5
                        flagAspect[code] = aspect
                    }
                    let w = r * scale * 3.4, h = w / max(aspect, 0.5)
                    let base = UInt32(flagPositions[code]?.count ?? 0)
                    // Upright before the reader in the cube; on a globe,
                    // lying on the Earth, north up.
                    var across: SIMD3<Float> = [1, 0, 0], up: SIMD3<Float> = [0, 1, 0]
                    if globe {
                        let out = simd_normalize(place)
                        let east = simd_cross([0, 1, 0], out)
                        across = simd_length(east) > 1e-4 ? simd_normalize(east) : [1, 0, 0]
                        up = simd_cross(out, across)
                    }
                    flagPositions[code, default: []].append(contentsOf: [
                        place - across * (w / 2) - up * (h / 2), place + across * (w / 2) - up * (h / 2),
                        place - across * (w / 2) + up * (h / 2), place + across * (w / 2) + up * (h / 2)])
                    // RealityKit's own planes: (0, 0) at the bottom left.
                    flagUVs[code, default: []].append(contentsOf: [[0, 0], [1, 0], [0, 1], [1, 1]])
                    flagIndices[code, default: []].append(contentsOf: [base, base + 1, base + 3, base, base + 3, base + 2])
                    flagged += 1
                    shown += 1
                    continue
                }
            }
            let group = colour * 16 + shape
            let pointShape = Self.pointShapes[shape]
            let base = UInt32(positionsByGroup[group]?.count ?? 0)
            positionsByGroup[group, default: []].append(contentsOf: pointShape.corners.map { place + $0 * (r * scale) })
            indicesByGroup[group, default: []].append(contentsOf: pointShape.faces.map { base + $0 })
            shown += 1
        }
        cube.shown = shown
        defer { refreshForm(id); persist(id) }
        cube.colourKey = colourBins.map { Array(zip($0.labels, swatches)).map { (label: $0.0, color: $0.1) } } ?? []
        cube.shapeKey = shapeBins?.labels ?? []
        cube.flaggedRows = flagged
        // The lines and halos, built here so the key can count them.
        let lineBuild = stops.isEmpty ? nil
            : Self.lineEntities(stops, width: max(0.0008, r * 0.45), swatches: swatches, plain: plain)
        cube.lineCount = lineBuild?.count ?? 0
        if geo {
            if let lat = cube.globeLat, let lon = cube.globeLon {
                cube.formSummary = "\(shown.formatted()) rows on the Earth · \(table.fields[lat].name), \(table.fields[lon].name)"
            } else if let place = cube.globePlace {
                let unfound = Set(placeAt.filter { $0.value == nil }.map(\.key)).count
                cube.formSummary = "\(shown.formatted()) rows on the Earth by \(table.fields[place].name)"
                    + (unfound > 0 ? " · \(unfound) names not found" : "")
            } else {
                cube.formSummary = "Choose the latitude and longitude columns, or a column of place names"
            }
            export.title = cube.title
            export.credit = cube.credit
            export.valueName = cube.size.map { table.fields[$0].name }
            export.pointSize = Double(r / globeRadius / 0.006)
            globeExports[id] = export
        } else {
            globeExports[id] = nil
        }
        cubes[id] = cube
        pointsEntities[id]?.removeFromParent()
        pointsEntities[id] = nil
        if cube.form == .map {
            // The map in a rectangle, standing in the cube's frame or lying
            // flat at its foot; its marks are SwiftUI's (CubeMap.swift).
            let panel = Entity()
            panel.name = "points"
            panel.components.set(ViewAttachmentComponent(rootView: CubeMapPanel(id: id)))
            if cube.mapFlat {
                panel.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
                panel.position = [0, -cube.side / 2, 0]
            }
            holder.addChild(panel)
            pointsEntities[id] = panel
            mapRevision[id, default: 0] += 1
            return
        }
        guard !positionsByGroup.isEmpty || !flagPositions.isEmpty || globe else { return }
        let points = Entity()
        points.name = "points"
        if globe {
            // The Earth, and the data's middle turned to the reader (the
            // cube faces them as it stands).
            points.addChild(Self.earth(radius: globeRadius, then: { [weak self] in self?.plot(id) }))
            points.orientation = simd_quatf(angle: -Float(Self.middleLongitude(export.lon) * .pi / 180), axis: [0, 1, 0])
            // Each point a target for the hand (5 Dec 2026, Frode: a place
            // pinched turns its reading to the passage) — where there are
            // few enough to hold one each.
            if export.places.count <= Self.globeTargetLimit {
                let reach = max(r * 2.5, 0.006)
                let shape = ShapeResource.generateSphere(radius: reach)
                for (index, at) in export.places.enumerated() {
                    let target = Entity()
                    target.name = Self.globePointPrefix + String(index)
                    target.position = at
                    target.components.set(CollisionComponent(shapes: [shape]))
                    target.components.set(InputTargetComponent())
                    points.addChild(target)
                }
            }
        }
        for (code, positions) in flagPositions {
            guard let flag = CubeFlags.texture(for: code) else { continue }
            var descriptor = MeshDescriptor(name: "dataCubeFlag-\(code)")
            descriptor.positions = MeshBuffers.Positions(positions)
            descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(flagUVs[code] ?? [])
            descriptor.primitives = .triangles(flagIndices[code] ?? [])
            guard let mesh = try? MeshResource.generate(from: [descriptor]) else { continue }
            var material = UnlitMaterial()
            material.color = .init(tint: .white, texture: .init(flag.texture))
            material.faceCulling = .none
            points.addChild(ModelEntity(mesh: mesh, materials: [material]))
        }
        for (group, positions) in positionsByGroup {
            var descriptor = MeshDescriptor(name: "dataCubePoints\(group)")
            descriptor.positions = MeshBuffers.Positions(positions)
            descriptor.primitives = .triangles(indicesByGroup[group] ?? [])
            guard let mesh = try? MeshResource.generate(from: [descriptor]) else { continue }
            let colour = group / 16
            var material = UnlitMaterial(color: swatches.indices.contains(colour) ? swatches[colour] : plain)
            // The shapes' faces wound either way: seen from both sides.
            material.faceCulling = .none
            points.addChild(ModelEntity(mesh: mesh, materials: [material]))
        }
        for entity in lineBuild?.entities ?? [] { points.addChild(entity) }
        for entity in Self.haloEntities(halos, swatches: swatches, plain: plain) { points.addChild(entity) }
        // What If: each moved point's real place, a faint small ghost, so the
        // tried change reads as a move from somewhere.
        if let ghostValues {
            let g = r * 0.7
            let corners: [SIMD3<Float>] = [[g, 0, 0], [-g, 0, 0], [0, g, 0], [0, -g, 0], [0, 0, g], [0, 0, -g]]
            let faces: [UInt32] = [0, 2, 4, 2, 1, 4, 1, 3, 4, 3, 0, 4, 2, 0, 5, 1, 2, 5, 3, 1, 5, 0, 3, 5]
            var ghostPositions: [SIMD3<Float>] = []
            var ghostIndices: [UInt32] = []
            var row = 0
            while row < table.rows.count {
                defer { row += stride }
                // Only the points the trying moved.
                var moved = false
                var place = SIMD3<Float>()
                var ok = true
                for axis in 0..<3 {
                    guard let real = ghostValues[axis][row] else { ok = false; break }
                    if axisValues[axis][row] != real { moved = true }
                    let range = ranges[axis]
                    let span = range.upperBound - range.lowerBound
                    let t = span > 0 ? Float((real - range.lowerBound) / span) : 0.5
                    place[axis] = (t * 2 - 1) * half
                }
                guard ok, moved else { continue }
                let base = UInt32(ghostPositions.count)
                ghostPositions += corners.map { place + $0 }
                ghostIndices += faces.map { base + $0 }
            }
            if !ghostPositions.isEmpty {
                var descriptor = MeshDescriptor(name: "dataCubeGhosts")
                descriptor.positions = MeshBuffers.Positions(ghostPositions)
                descriptor.primitives = .triangles(ghostIndices)
                if let mesh = try? MeshResource.generate(from: [descriptor]) {
                    var material = UnlitMaterial(color: .white)
                    material.blending = .transparent(opacity: .init(floatLiteral: 0.25))
                    material.faceCulling = .none
                    points.addChild(ModelEntity(mesh: mesh, materials: [material]))
                }
            }
        }
        holder.addChild(points)
        pointsEntities[id] = points
    }
}

// MARK: - The cube's views

/// While the file is read.
private struct DataCubeLoading: View {
    let title: String
    /// Said instead when nothing came of it.
    var note: String?
    var body: some View {
        HStack(spacing: 12) {
            if let note {
                Text(note).font(.headline)
            } else {
                ProgressView()
                Text("Reading \(title)…").font(.headline)
            }
        }
        .padding(18)
        .glassBackgroundEffect()
    }
}

/// While editing, at the bottom-right corner: − and + for the frame, ✕
/// (which folds the cube home), and what the cube is.
private struct DataCubeControls: View {
    let id: String

    var body: some View {
        let cubes = DataCubes.shared
        if let cube = cubes.cubes[id] {
          VStack(alignment: .trailing, spacing: 0) {
            HStack(spacing: 8) {
                Button { cubes.resize(id, by: 1 / 1.25) } label: { Image(systemName: "minus") }
                    .help("A smaller frame")
                Button { cubes.resize(id, by: 1.25) } label: { Image(systemName: "plus") }
                    .help("A larger frame")
                Button { cubes.foldAll() } label: { Image(systemName: "xmark") }
                    .help("Put the cube away")
                VStack(alignment: .leading, spacing: 0) {
                    Text(cube.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text("\(cube.shown.formatted()) of \(cube.table.rows.count.formatted()) rows")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    if let credit = cube.credit {
                        Text(credit).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                            .frame(maxWidth: 360, alignment: .leading)
                    }
                }
            }
            .controlSize(.small)
            .buttonBorderShape(.circle)
            // How it is seen, to keep with the data in Author (5 Dec 2026).
            Button {
                cubes.copyVisualSettings(id)
            } label: {
                Label("Copy Visual Settings", systemImage: "doc.on.doc")
                    .font(.system(size: 13, weight: .semibold))
            }
            .controlSize(.small)
            .buttonBorderShape(.capsule)
            .padding(.top, 6)
            // Its note, drawn here — no alert opens on a room attachment.
            if cube.copiedNotice {
                VStack(alignment: .leading, spacing: 10) {
                    Text("You can now paste these settings into the Notes field when you click on this data set in your document in Author on macOS.")
                        .font(.system(size: 14))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        Button("OK") { cubes.dismissCopiedNotice(id) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                }
                .padding(14)
                .frame(width: 320)
                .glassBackgroundEffect()
                .padding(.top, 6)
            }
          }
        }
    }
}

/// While editing, at the cube's left: every column, what it holds, and a
/// button for each role — X, Y, Z, Size, Colour, Shape. Tapped, the column
/// takes the role; Size, Colour or Shape tapped again lets it go. A key at
/// the foot says what the colours, shapes and sizes stand for.
private struct DataCubeColumnsPanel: View {
    let id: String
    @Environment(\.physicalMetrics) private var metrics

    var body: some View {
        let cubes = DataCubes.shared
        if let cube = cubes.cubes[id] {
            let table = cube.table
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    // The frame's controls, title and Copy Visual Settings,
                    // at the head of the panel (5 Dec 2026).
                    DataCubeControls(id: id)
                    // Two tabs (5 Dec 2026, Frode): the columns as they are
                    // shown, and the Shapes the data can take.
                    HStack(spacing: 6) {
                        tab("Data Display", selected: !cube.shapesTab && !cube.whatIfTab) { cubes.setShapesTab(id, false) }
                        tab("Shapes", selected: cube.shapesTab) { cubes.setShapesTab(id, true) }
                        tab("What If", selected: cube.whatIfTab) { cubes.setWhatIfTab(id) }
                        Spacer()
                        Text(cube.whatIfTab ? "not saved" : cube.shapesTab ? cube.form.title : "\(table.fields.count) columns")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                        // Done here too (5 Dec 2026): the panel can always be
                        // carried close by its bar.
                        Button("Done") { cubes.toggleEditingAll() }
                            .font(.system(size: 13, weight: .semibold))
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                    if cube.whatIfTab {
                        CubeWhatIfTab(id: id, cube: cube)
                    } else if cube.shapesTab {
                        CubeShapesTab(id: id, cube: cube)
                    } else {
                        // Every point's shape (5 Dec 2026, Frode).
                        HStack(spacing: 6) {
                            Text("Every point").font(.system(size: 13, weight: .semibold))
                            ForEach(DataCubes.pointShapes.indices, id: \.self) { shape in
                                Button {
                                    cubes.setPointShape(id, shape)
                                } label: {
                                    Image(systemName: DataCubes.pointShapes[shape].symbol)
                                        .font(.system(size: 16))
                                        .frame(width: 40, height: 32)
                                        .background(cube.pointShape == shape ? Color.accentColor : Color.white.opacity(0.08),
                                                    in: RoundedRectangle(cornerRadius: 8))
                                        .contentShape(RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                                .hoverEffect(.highlight)
                            }
                            Spacer(minLength: 0)
                        }
                        if cube.shape != nil || cube.flag != nil {
                            Text("Object Shape and Flag choose their own where they apply.")
                                .font(.system(size: 11)).foregroundStyle(.tertiary)
                        }
                        // Twice as tall as it was (5 Dec 2026, Frode): about
                        // fifteen columns before it scrolls.
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(table.fields.indices, id: \.self) { column in
                                    row(column, cube: cube)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .frame(height: min(CGFloat(table.fields.count) * 56 + 4, 880))
                        key(cube)
                    }
                }
                .padding(14)
                .frame(width: 520)
                .glassBackgroundEffect()
                // The grab bar under it (5 Dec 2026, Frode): the panel goes
                // where it is carried, and stays there.
                Capsule()
                    .fill(.white.opacity(0.55))
                    .frame(width: 140, height: 10)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 30)
                    .contentShape(Rectangle())
                    .hoverEffect(.highlight)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .immersiveSpace)
                            .onChanged { value in
                                let m = { (v: Double) in Float(metrics.convert(CGFloat(v), to: .meters)) }
                                let t = value.translation3D
                                cubes.moveColumnsPanel(id, travel: [m(t.x), -m(t.y), m(t.z)])
                            }
                            .onEnded { _ in cubes.endColumnsPanelMove(id) })
            }
        }
    }

    private func row(_ column: Int, cube: DataCubes.Cube) -> some View {
        let table = cube.table
        let numeric = table.isNumeric(column)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(table.fields[column].name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Text(cube.summaries.indices.contains(column) ? cube.summaries[column] : table.fields[column].kind)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            // In two rows since Soft Edge and Lines (7 Dec 2026): where it
            // stands, then how it looks.
            let roles = DataCubes.Role.allCases.filter { $0 != .flag || cube.countryColumns.contains(column) }
            HStack(spacing: 5) {
                ForEach(roles.filter { [.x, .y, .z, .size, .colour].contains($0) }) { role in
                    roleButton(role, column: column, cube: cube, numeric: numeric)
                }
            }
            HStack(spacing: 5) {
                ForEach(roles.filter { ![.x, .y, .z, .size, .colour].contains($0) }) { role in
                    roleButton(role, column: column, cube: cube, numeric: numeric)
                }
            }
        }
    }

    private func roleButton(_ role: DataCubes.Role, column: Int, cube: DataCubes.Cube, numeric: Bool) -> some View {
        let held = DataCubes.holds(role, column: column, in: cube)
        let allowed = numeric || !role.needsNumbers
        return Button {
            DataCubes.shared.assign(role, column: column, for: id)
        } label: {
            // Big enough to look at and pinch (5 Dec 2026, Frode:
            // Size was "very difficult to tap").
            Text(role.title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10)
                .frame(minHeight: 32)
                .background(held ? Color.accentColor : Color.white.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .disabled(!allowed)
        .opacity(allowed ? 1 : 0.35)
    }

    /// A tab at the panel's head.
    private func tab(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(selected ? Color.accentColor : Color.white.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
    }

    /// A key entry as a button: pinched, its alternatives open; open, it
    /// wears a faint ground.
    private func keyButton<Label: View>(open: Bool, action: @escaping () -> Void,
                                        @ViewBuilder label: () -> Label) -> some View {
        // Big enough to look at and pinch (7 Dec 2026, Frode: a colour or
        // shape in the key could not be pinched to choose another).
        Button(action: action) {
            HStack(spacing: 8) { label() }
                .padding(.horizontal, 10)
                .frame(minHeight: 36)
                .background(open ? Color.accentColor.opacity(0.45) : Color.white.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
    }

    /// The shape a shape group wears: the reader's choice, or its place.
    private func shapeIndex(_ label: String, at index: Int, in cube: DataCubes.Cube) -> Int {
        cube.shapeChoice[label] ?? min(index, DataCubes.pointShapes.count - 1)
    }

    /// What colour, shape and size stand for now.
    @ViewBuilder private func key(_ cube: DataCubes.Cube) -> some View {
        let fields = cube.table.fields
        if cube.colour != nil || cube.shape != nil || cube.size != nil || cube.flag != nil
            || cube.soft != nil || cube.lines != nil {
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                if let column = cube.colour {
                    Text("Colour · \(fields[column].name)").font(.system(size: 12, weight: .semibold))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(cube.colourKey.indices, id: \.self) { index in
                            let entry = cube.colourKey[index]
                            keyButton(open: cube.picking == .colour(entry.label)) {
                                DataCubes.shared.togglePicking(.colour(entry.label), for: id)
                            } label: {
                                Circle().fill(Color(uiColor: entry.color)).frame(width: 22, height: 22)
                                Text(entry.label).font(.system(size: 13)).lineLimit(1)
                            }
                        }
                    }
                    // A colour group pinched: the colours it may take instead.
                    if case .colour(let label) = cube.picking,
                       let current = cube.colourKey.first(where: { $0.label == label })?.color {
                        HStack(spacing: 6) {
                            ForEach(DataCubes.pickColours.indices, id: \.self) { index in
                                let colour = DataCubes.pickColours[index]
                                Button {
                                    DataCubes.shared.choose(colour: index, for: label, in: id)
                                } label: {
                                    Circle()
                                        .fill(Color(uiColor: colour))
                                        .frame(width: 30, height: 30)
                                        .overlay(Circle().stroke(.white, lineWidth: colour == current ? 3 : 0))
                                        .padding(3)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .hoverEffect(.highlight)
                            }
                        }
                        .padding(6)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                if let column = cube.shape {
                    Text("Object Shape · \(fields[column].name)").font(.system(size: 12, weight: .semibold))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(cube.shapeKey.indices, id: \.self) { index in
                            let label = cube.shapeKey[index]
                            keyButton(open: cube.picking == .shape(label)) {
                                DataCubes.shared.togglePicking(.shape(label), for: id)
                            } label: {
                                Image(systemName: DataCubes.pointShapes[shapeIndex(label, at: index, in: cube)].symbol)
                                    .font(.system(size: 17))
                                    .frame(width: 22)
                                Text(label).font(.system(size: 13)).lineLimit(1)
                            }
                        }
                    }
                    // A shape group pinched: the shapes it may take instead.
                    if case .shape(let label) = cube.picking,
                       let index = cube.shapeKey.firstIndex(of: label) {
                        let current = shapeIndex(label, at: index, in: cube)
                        HStack(spacing: 6) {
                            ForEach(DataCubes.pointShapes.indices, id: \.self) { shape in
                                Button {
                                    DataCubes.shared.choose(shape: shape, for: label, in: id)
                                } label: {
                                    Image(systemName: DataCubes.pointShapes[shape].symbol)
                                        .font(.system(size: 20))
                                        .frame(width: 42, height: 38)
                                        .background(shape == current ? Color.accentColor : Color.clear,
                                                    in: RoundedRectangle(cornerRadius: 8))
                                        .contentShape(RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                                .hoverEffect(.highlight)
                            }
                        }
                        .padding(6)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                if let column = cube.flag {
                    Label("Flag · \(fields[column].name) — \(cube.flaggedRows.formatted()) rows wear their country's flag; the rest stay points",
                          systemImage: "flag.fill")
                        .font(.system(size: 12, weight: .semibold))
                }
                if let column = cube.size {
                    let range = cube.table.range(of: column)
                    Text("Size · \(fields[column].name)\(range.map { "  \(DataCubeAxisLabel.short($0.lowerBound)) small – \(DataCubeAxisLabel.short($0.upperBound)) large" } ?? "")")
                        .font(.system(size: 12, weight: .semibold))
                }
                if let column = cube.soft {
                    let most = cube.table.numbers[column].compactMap { $0.map(abs) }.max()
                    Text("Soft Edge · \(fields[column].name) — the wider and fainter the halo, the larger the value\(most.map { " (0 – \(DataCubeAxisLabel.short($0)))" } ?? ""); none, no halo")
                        .font(.system(size: 12, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let column = cube.lines {
                    Text(cube.isGeographic
                         ? "Lines · \(fields[column].name) — drawn in the cube's own Shapes, not on the Earth"
                         : "Lines · \(fields[column].name) — \(cube.lineCount.formatted()) lines, each joining the rows that share a value")
                        .font(.system(size: 12, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        ForEach(CubeLinePlane.allCases) { plane in
                            keyButton(open: cube.linePlane == plane) {
                                DataCubes.shared.setLinePlane(id, plane)
                            } label: {
                                Text(plane == .space ? "In Space"
                                     : plane.axes.map { ["X", "Y", "Z"][$0] }.joined(separator: "–"))
                                    .font(.system(size: 13))
                            }
                            .help(plane == .space ? "Drawn where the points are"
                                  : "Flat on the frame's plane of \(plane.axes.map { cube.axisTitle($0) }.joined(separator: " and "))")
                        }
                    }
                }
                Text("Pinch a colour or shape above to choose another. Tap a chosen Size, Colour, Object Shape, Soft Edge or Lines again to let it go.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Outside Edit: a dimension's title on an edge, as long as the edge, its
/// range after it — the edge drawn in words, no box behind.
private struct DataCubeEdgeTitle: View {
    let id: String
    let axis: Int
    let side: Float
    /// Whether larger values lie to the title's right as it reads.
    let growsRight: Bool

    var body: some View {
        let cubes = DataCubes.shared
        if let cube = cubes.cubes[id] {
            let range = cube.axisRange(axis)
            // One size whatever the cube's (5 Dec 2026, Frode: "should not
            // scale too much, they are too large now"): about 1.3 cm tall;
            // a long title still shrinks to its edge.
            let size = DataCubes.edgeTitleSize
            // A short line either side (5 Dec 2026, Frode: "like ——— to the
            // left and right … to make it real easy to see which dimension
            // they are for"): the title reads as lying along its edge.
            let thickness = max(1.5, size * 0.09)
            let dash = Capsule()
                .fill(.white.opacity(0.6))
                .frame(width: size * 2.2, height: thickness)
            // The line on the side the numbers grow toward ends in an arrow
            // tip (5 Dec 2026, Frode: "an arrow tip pointing to the
            // direction of increasing number").
            let tip = EdgeArrowTip()
                .fill(.white.opacity(0.6))
                .frame(width: size * 0.55, height: size * 0.5)
            let leftLine = HStack(spacing: 0) {
                if !growsRight { tip.rotationEffect(.degrees(180)) }
                dash
            }
            let rightLine = HStack(spacing: 0) {
                dash
                if growsRight { tip }
            }
            HStack(alignment: .center, spacing: size * 0.5) {
                leftLine
                HStack(alignment: .firstTextBaseline, spacing: size * 0.5) {
                    Text(cube.axisTitle(axis))
                        .font(.system(size: size, weight: .semibold))
                    if let range {
                        Text("\(DataCubeAxisLabel.short(range.lowerBound)) – \(DataCubeAxisLabel.short(range.upperBound))")
                            .font(.system(size: size * 0.6))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                rightLine
            }
            .foregroundStyle(.white.opacity(0.9))
            .shadow(color: .black.opacity(0.6), radius: 2)
            .lineLimit(1)
            .minimumScaleFactor(0.3)
            .frame(width: CGFloat(side * 0.92 * DataCubes.pointsPerMetre))
        }
    }
}

/// Over the cube while values are tried: what, and that it is not saved.
private struct DataCubeWhatIfBadge: View {
    let id: String
    var body: some View {
        let cubes = DataCubes.shared
        if let cube = cubes.cubes[id], cube.whatIfTable != nil {
            Label("What if: \(cubes.whatIfSummary(cube)) — tried, not saved", systemImage: "wand.and.stars")
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.85), in: Capsule())
                .foregroundStyle(.black)
        }
    }
}

/// An arrow's tip, pointing right; turned for the left.
private struct EdgeArrowTip: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// An axis's name and its range, along its edge.
struct DataCubeAxisLabel: View {
    let id: String
    let axis: Int

    var body: some View {
        let cubes = DataCubes.shared
        if let cube = cubes.cubes[id] {
            let range = cube.axisRange(axis)
            VStack(spacing: 2) {
                Text("\(["X", "Y", "Z"][axis]) · \(cube.axisTitle(axis))")
                    .font(.system(size: 20, weight: .semibold))
                if let range {
                    Text("\(Self.short(range.lowerBound)) – \(Self.short(range.upperBound))")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color(white: 0.16).opacity(0.85), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    nonisolated static func short(_ value: Double) -> String {
        let magnitude = abs(value)
        if magnitude >= 1e9 { return String(format: "%.1fB", value / 1e9) }
        if magnitude >= 1e6 { return String(format: "%.1fM", value / 1e6) }
        if magnitude >= 1e4 { return String(format: "%.0fK", value / 1e3) }
        if value == value.rounded() { return String(Int(value)) }
        return String(format: "%.3g", value)
    }
}

/// On its side while editing: the axis and its column; tapped, the
/// columns to choose from.
private struct DataCubeAxisChooser: View {
    let id: String
    let axis: Int

    var body: some View {
        let cubes = DataCubes.shared
        if let cube = cubes.cubes[id] {
            let table = cube.table
            let numeric = table.fields.indices.filter { table.isNumeric($0) }
            VStack(spacing: 8) {
                Button {
                    cubes.toggleChooser(axis, for: id)
                } label: {
                    Label("\(["X", "Y", "Z"][axis]): \(table.fields[cube.axes[axis]].name)",
                          systemImage: cube.choosing == axis ? "chevron.up" : "chevron.down")
                        .font(.system(size: 22, weight: .semibold))
                }
                if cube.choosing == axis {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(numeric, id: \.self) { column in
                                Button {
                                    cubes.choose(axis: axis, column: column, for: id)
                                } label: {
                                    HStack {
                                        Image(systemName: "checkmark").opacity(cube.axes[axis] == column ? 1 : 0)
                                        Text(table.fields[column].name)
                                        Spacer()
                                        Text(table.fields[column].kind).foregroundStyle(.secondary).font(.caption)
                                    }
                                    .font(.system(size: 18))
                                    .padding(.vertical, 6).padding(.horizontal, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .hoverEffect(.highlight)
                            }
                        }
                    }
                    .frame(width: 380, height: min(CGFloat(numeric.count) * 40 + 8, 360))
                }
            }
            .padding(12)
            .glassBackgroundEffect()
        }
    }
}
#endif
