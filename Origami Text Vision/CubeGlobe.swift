//
//  CubeGlobe.swift
//  Origami Text Vision
//
//  Globe (5 Dec 2026, Frode: "putting all of Interatlas (at least the
//  globe to start) into Origami Text visionos … so that any geographic
//  data … any reader can summon"; then "when user executes 'Open
//  Interatlas' then all current settings need to be carried across. This
//  option needs to be on the users arm when the globe is shown").
//
//  A data cube's Shape that sets each row at its latitude and longitude on
//  an Earth filling the frame — Interatlas's own conventions (longitude 0
//  toward +Z, north up, the Blue Marble wrapped from longitude −180), so a
//  view carried across lands the same. Colour, size, shape and flags come
//  from Data Display, as in Scatter.
//
//  Open Interatlas hands the globe over whole: every point as drawn (its
//  colour, size and shape), the title and credit, and the place on the
//  Earth facing the reader — one Interatlas Link, `interatlas://…/v1/custom`,
//  whose `data` is an `.iadataset` (Interatlas's own file, CustomDataset.swift
//  there), zlib'd and base64url'd. Interatlas saves it in its library,
//  shows it alone in its Custom level and turns that place to the front.
//  The mirror types below must keep in step with Interatlas's
//  CustomDataset.swift; the three per-point columns (rgb, scale, shape) are
//  Origami's additions there, optional so older files still read.
//

#if os(visionOS)
import SwiftUI
import RealityKit

/// A globe's points as drawn, row by row — what Open Interatlas carries.
struct GlobeExport {
    var lat: [Double] = []
    var lon: [Double] = []
    /// Each point's colour, r g b interleaved, 0…1.
    var rgb: [Double] = []
    /// Each point's size against the plain point.
    var scale: [Double] = []
    /// Each point's shape: an index into `DataCubes.pointShapes`.
    var shape: [Double] = []
    /// The Size column's value, NaN where none.
    var value: [Double] = []
    var labels: [String] = []
    /// Each point's row in the table, and its place on the globe (in the
    /// globe's own space) — what a pinched point is found by.
    var rows: [Int] = []
    var places: [SIMD3<Float>] = []
    var title = ""
    var credit: String?
    var valueName: String?
    /// The plain point against Interatlas's own default dot.
    var pointSize: Double = 1
}

extension DataCubes {

    // MARK: The Earth

    /// Interatlas's GlobeMath.unitVector: longitude 0 toward +Z, north +Y.
    static func unitVector(lat: Double, lon: Double) -> SIMD3<Float> {
        let la = lat * .pi / 180, lo = lon * .pi / 180
        return SIMD3<Float>(Float(cos(la) * sin(lo)), Float(sin(la)), Float(cos(la) * cos(lo)))
    }

    /// The middle of the data's longitudes, read round the circle (so
    /// points either side of 180° meet in the Pacific, not at Greenwich).
    static func middleLongitude(_ lons: [Double]) -> Double {
        guard !lons.isEmpty else { return 0 }
        var x = 0.0, z = 0.0
        for lon in lons {
            x += sin(lon * .pi / 180)
            z += cos(lon * .pi / 180)
        }
        return abs(x) + abs(z) < 1e-9 ? 0 : atan2(x, z) * 180 / .pi
    }

    /// The column naming each point, for Interatlas's labels: a words
    /// column called name, place, city, country, site, station or title —
    /// else the first words column.
    nonisolated static func labelColumn(_ table: DatasetTable) -> Int? {
        let words = table.fields.indices.filter { !table.isNumeric($0) }
        let names = ["name", "place", "city", "country", "site", "station", "title", "location"]
        return words.first { column in names.contains { table.fields[column].name.lowercased().contains($0) } }
            ?? words.first
    }

    /// A unit sphere wrapped as the Blue Marble is: u from longitude −180
    /// west to east, v from the south pole up (Interatlas's GlobeMath.uv).
    private static let earthMesh: MeshResource? = {
        let across = 96, down = 48
        var positions: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        for j in 0...down {
            let lat = -90 + 180 * Double(j) / Double(down)
            for i in 0...across {
                let lon = -180 + 360 * Double(i) / Double(across)
                positions.append(unitVector(lat: lat, lon: lon))
                uvs.append([Float(i) / Float(across), Float(j) / Float(down)])
            }
        }
        let row = UInt32(across + 1)
        for j in 0..<UInt32(down) {
            for i in 0..<UInt32(across) {
                let a = j * row + i, b = a + 1, c = a + row, d = c + 1
                indices += [a, b, d, a, d, c]
            }
        }
        var descriptor = MeshDescriptor(name: "dataCubeEarth")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(positions)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }()

    /// The Blue Marble, read once and off the main thread; nil until then.
    private static var earthTexture: TextureResource?
    private static var earthTextureLoading = false

    /// The Earth at `radius`. Until its picture is read it stands plain
    /// grey, and `then` is called once it is, to draw it again.
    static func earth(radius: Float, then: @escaping @MainActor () -> Void) -> Entity {
        var material = UnlitMaterial(color: UIColor(white: 0.35, alpha: 1))
        if let earthTexture {
            material = UnlitMaterial()
            material.color = .init(tint: .white, texture: .init(earthTexture))
        } else if !earthTextureLoading, let url = Bundle.main.url(forResource: "globe-earth", withExtension: "jpg") {
            earthTextureLoading = true
            Task { @MainActor in
                earthTexture = try? await TextureResource(contentsOf: url)
                if earthTexture != nil { then() }
            }
        }
        let earth = ModelEntity(mesh: earthMesh ?? .generateSphere(radius: 1), materials: [material])
        earth.name = "earth"
        earth.scale = SIMD3<Float>(repeating: radius)
        return earth
    }

    // MARK: Open Interatlas

    /// The first globe standing: Interatlas shows one dataset at a time.
    var firstGlobeID: String? {
        cubes.values.filter { $0.form == .globe }.map(\.id).sorted().first
    }

    /// Hands the globe to Interatlas, settings and all, and says whether
    /// Interatlas took it.
    func openInInteratlas(head: SIMD3<Float>?, done: @escaping @MainActor (Bool) -> Void) {
        guard let id = firstGlobeID, let export = globeExports[id], !export.lat.isEmpty else {
            done(false)
            return
        }
        let facing = globeFacing(id, head: head)
        Task { @MainActor in
            let url = await Task.detached(priority: .userInitiated) {
                InteratlasHandoff.link(for: export, datasetID: id, facing: facing)
            }.value
            guard let url else { done(false); return }
            NSLog("Open Interatlas: %d points, link %d characters", export.lat.count, url.absoluteString.count)
            UIApplication.shared.open(url) { opened in
                MainActor.assumeIsolated { done(opened) }
            }
        }
    }
}

/// The word over a pinched point.
struct GlobePointNote: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassBackgroundEffect(in: Capsule())
    }
}

// MARK: - Interatlas's dataset file, as it reads it

/// Writes a globe as Interatlas's `.iadataset` — "IADS", version 1, the
/// manifest's length, the manifest as JSON, the content as a binary
/// property list — and wraps it in an Interatlas Link. Field names and
/// shapes mirror Interatlas's CustomDataset.swift exactly; keep in step.
nonisolated enum InteratlasHandoff {

    struct PackedDoubles: Encodable {
        var values: [Double]
        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(values.withUnsafeBufferPointer { Data(buffer: $0) })
        }
    }

    struct Style: Encodable {
        var ramp = "single"
        var colorHex = "#73CCFF"
        var pointSize: Double = 1
        var sizeByValue = false
        var sizeInverted = false
        var extrude = false
        var lineWidth: Double = 1
        var drapeOpacity: Double = 0.85
    }

    struct Manifest: Encodable {
        var schema = 1
        var id: String
        var title: String
        var credit: String
        var licence: String
        var notes: String
        var sourceFormat = "Origami Text"
        var sourceFileName: String
        var created = Date()
        var frame = "earth"
        var style: Style
        var valueName: String?
        var valueMin: Double?
        var valueMax: Double?
        var timeStart: Double?
        var timeEnd: Double?
        var pointCount: Int
        var lineCount = 0
        var polygonCount = 0
        var trackCount = 0
        var orbitCount = 0
        var hasDrape = false
    }

    struct Points: Encodable {
        var lat: PackedDoubles
        var lon: PackedDoubles
        var value: PackedDoubles
        var time: PackedDoubles
        var labels: [String]
        // Origami's additions (optional in Interatlas).
        var rgb: PackedDoubles
        var scale: PackedDoubles
        var shape: PackedDoubles
    }

    /// An empty list's element — lines, areas, tracks and orbits are none.
    struct Nothing: Encodable {}

    struct Content: Encodable {
        var points: Points
        var lines: [Nothing] = []
        var polygons: [Nothing] = []
        var tracks: [Nothing] = []
        var orbits: [Nothing] = []
    }

    static let linkHost = "link.augmentedtext.com"

    static func file(for export: GlobeExport, datasetID: String) throws -> Data {
        let values = export.value.filter(\.isFinite)
        let count = export.lat.count
        let manifest = Manifest(
            id: "origami:" + datasetID,
            title: export.title.isEmpty ? "Dataset" : export.title,
            credit: export.credit ?? "Not stated in the document",
            licence: "As stated by the source",
            notes: "From Origami Text's globe, with its colours, sizes and shapes.",
            sourceFileName: export.title,
            style: Style(pointSize: export.pointSize),
            valueName: export.valueName,
            valueMin: values.min(),
            valueMax: values.max(),
            pointCount: count)
        let content = Content(points: Points(
            lat: .init(values: export.lat), lon: .init(values: export.lon),
            value: .init(values: export.value), time: .init(values: Array(repeating: .nan, count: count)),
            labels: export.labels,
            rgb: .init(values: export.rgb), scale: .init(values: export.scale), shape: .init(values: export.shape)))
        let json = JSONEncoder()
        json.dateEncodingStrategy = .iso8601
        json.outputFormatting = [.sortedKeys]
        let head = try json.encode(manifest)
        let plist = PropertyListEncoder()
        plist.outputFormat = .binary
        let body = try plist.encode(content)
        var out = Data("IADS".utf8)
        for word in [UInt32(1), UInt32(head.count)] {
            var little = word.littleEndian
            withUnsafeBytes(of: &little) { out.append(contentsOf: $0) }
        }
        out.append(head)
        out.append(body)
        return out
    }

    /// The link: `interatlas://link.augmentedtext.com/v1/custom?data=…`,
    /// with the place facing the reader as `lat` and `lon` — Interatlas
    /// turns it to the front, as its own links do.
    static func link(for export: GlobeExport, datasetID: String, facing: (lat: Double, lon: Double)?) -> URL? {
        guard let file = try? file(for: export, datasetID: datasetID),
              let packed = try? (file as NSData).compressed(using: .zlib) as Data else { return nil }
        let data = packed.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        var text = "interatlas://\(linkHost)/v1/custom?data=\(data)"
        if let facing {
            text += String(format: "&lat=%.2f&lon=%.2f", facing.lat, facing.lon)
        }
        return URL(string: text)
    }
}
#endif
