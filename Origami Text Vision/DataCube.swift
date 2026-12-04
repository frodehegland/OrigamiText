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
//  its edges with their ranges. Taken by hand it moves; two hands scale it.
//  Edit, at its bottom-left corner, shows − and + for the frame's size, ✕,
//  and a chooser on three of its sides — the right side for X (across),
//  the top for Y (up), the front for Z (depth) — each listing the columns
//  that are numbers or dates; one chosen, the points move to it. The data
//  is read only.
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
        let table: DatasetTable
        /// Column per axis: x, y, z.
        var axes: [Int]
        /// The frame's side, in metres.
        var side: Float = 0.6
        var editing = false
        /// Which axis's chooser is open: 0, 1, 2.
        var choosing: Int?
        var shown: Int = 0
    }
    private(set) var cubes: [String: Cube] = [:]
    /// Cubes still being read: their titles.
    private(set) var loading: [String: String] = [:]

    @ObservationIgnored private var holders: [String: Entity] = [:]
    @ObservationIgnored private var pointsEntities: [String: ModelEntity] = [:]

    private init() {
        root.name = "dataCubes"
    }

    // MARK: Opening

    /// Reads the dataset and stands its cube at `place`, facing `toward`
    /// (the reader's head). One already standing for the dataset is moved
    /// there instead.
    func open(id: String, figure: LiquidDoc.DatasetFigure, url: URL,
              at place: SIMD3<Float>, toward head: SIMD3<Float>?) {
        if let holder = holders[id] {
            stand(holder, at: place, toward: head)
            return
        }
        guard loading[id] == nil else { return }
        loading[id] = figure.title
        let placeholder = Entity()
        placeholder.components.set(ViewAttachmentComponent(rootView: DataCubeLoading(title: figure.title)))
        root.addChild(placeholder)
        stand(placeholder, at: place, toward: head)
        Task { @MainActor in
            let table = await Task.detached(priority: .userInitiated) {
                DatasetTable.load(url: url, figure: figure)
            }.value
            placeholder.removeFromParent()
            loading[id] = nil
            guard let table, !table.rows.isEmpty else { return }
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
            cubes[id] = Cube(id: id, title: figure.title.isEmpty ? (figure.filename ?? "Dataset") : figure.title,
                             table: table, axes: axes)
            build(id, at: place, toward: head)
        }
    }

    func close(_ id: String) {
        holders.removeValue(forKey: id)?.removeFromParent()
        pointsEntities[id] = nil
        cubes[id] = nil
    }

    // MARK: Editing

    func toggleEditing(_ id: String) {
        cubes[id]?.editing.toggle()
        cubes[id]?.choosing = nil
        refreshFaces(id)
    }

    func choose(axis: Int, column: Int, for id: String) {
        guard var cube = cubes[id], cube.axes.indices.contains(axis) else { return }
        cube.axes[axis] = column
        cube.choosing = nil
        cubes[id] = cube
        plot(id)
    }

    func toggleChooser(_ axis: Int, for id: String) {
        cubes[id]?.choosing = cubes[id]?.choosing == axis ? nil : axis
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
        // The hands: moved by one, scaled and turned by two; put down, it
        // stays where it is put.
        var manipulation = ManipulationComponent()
        manipulation.releaseBehavior = .stay
        manipulation.dynamics.inertia = .zero
        holder.components.set(manipulation)
        holder.components.set(InputTargetComponent())
        holder.components.set(HoverEffectComponent())

        let controls = Entity()
        controls.name = "controls"
        controls.components.set(ViewAttachmentComponent(rootView: DataCubeControls(id: id)))
        holder.addChild(controls)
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
            }
        }
        holder.addChild(frame)
        holder.components.set(CollisionComponent(shapes: [.generateBox(size: [s, s, s])]))
        // Edit at the bottom-left front corner, just outside it.
        holder.findEntity(named: "controls")?.position = [-h, -h - 0.05, h + 0.02]
        // The axes named along their edges: X under the front's foot, Y up
        // the front's left edge, Z along the floor's left edge.
        holder.findEntity(named: "label0")?.position = [0, -h - 0.05, h + 0.01]
        holder.findEntity(named: "label1")?.position = [-h - 0.12, 0, h + 0.01]
        if let z = holder.findEntity(named: "label2") {
            z.position = [-h - 0.02, -h - 0.02, 0]
            z.orientation = simd_quatf(angle: -.pi / 2, axis: [0, 1, 0])
        }
    }

    /// The choosers on their sides, only while editing: X on the right
    /// side, Y lying on the top, Z on the front.
    private func refreshFaces(_ id: String) {
        guard let cube = cubes[id], let holder = holders[id] else { return }
        let h = cube.side / 2
        for axis in 0..<3 {
            guard let chooser = holder.findEntity(named: "chooser\(axis)") else { continue }
            chooser.isEnabled = cube.editing
            switch axis {
            case 0:
                chooser.position = [h + 0.012, 0, 0]
                chooser.orientation = simd_quatf(angle: .pi / 2, axis: [0, 1, 0])
            case 1:
                chooser.position = [0, h + 0.012, 0]
                chooser.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
            default:
                chooser.position = [0, -h * 0.55, h + 0.012]
                chooser.orientation = simd_quatf()
            }
        }
    }

    /// A point for each row (an even sample past the limit), each at its
    /// three columns' places within the frame — one mesh of small
    /// octahedra, drawn in one call.
    private func plot(_ id: String) {
        guard var cube = cubes[id], let holder = holders[id] else { return }
        let table = cube.table
        let ranges = cube.axes.map { table.range(of: $0) ?? 0...1 }
        let half = cube.side / 2 * 0.96
        let stride = max(1, (table.rows.count + Self.pointLimit - 1) / Self.pointLimit)
        let r = max(0.0018, cube.side * 0.004)
        let corners: [SIMD3<Float>] = [[r, 0, 0], [-r, 0, 0], [0, r, 0], [0, -r, 0], [0, 0, r], [0, 0, -r]]
        let faces: [UInt32] = [0, 2, 4, 2, 1, 4, 1, 3, 4, 3, 0, 4, 2, 0, 5, 1, 2, 5, 3, 1, 5, 0, 3, 5]
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity(min(table.rows.count, Self.pointLimit) * 6)
        var shown = 0
        var row = 0
        while row < table.rows.count {
            defer { row += stride }
            var place = SIMD3<Float>()
            var ok = true
            for axis in 0..<3 {
                guard let value = table.numbers[cube.axes[axis]][row] else { ok = false; break }
                let range = ranges[axis]
                let span = range.upperBound - range.lowerBound
                let t = span > 0 ? Float((value - range.lowerBound) / span) : 0.5
                place[axis] = (t * 2 - 1) * half
            }
            guard ok else { continue }
            let base = UInt32(positions.count)
            positions += corners.map { place + $0 }
            indices += faces.map { base + $0 }
            shown += 1
        }
        cube.shown = shown
        cubes[id] = cube
        pointsEntities[id]?.removeFromParent()
        guard !positions.isEmpty else { return }
        var descriptor = MeshDescriptor(name: "dataCubePoints")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        guard let mesh = try? MeshResource.generate(from: [descriptor]) else { return }
        let points = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: UIColor(red: 0.45, green: 0.8, blue: 1, alpha: 1))])
        points.name = "points"
        holder.addChild(points)
        pointsEntities[id] = points
    }
}

// MARK: - The cube's views

/// While the file is read.
private struct DataCubeLoading: View {
    let title: String
    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text("Reading \(title)…").font(.headline)
        }
        .padding(18)
        .glassBackgroundEffect()
    }
}

/// Edit at the bottom-left corner; editing, − and + for the frame, and ✕.
private struct DataCubeControls: View {
    let id: String

    var body: some View {
        let cubes = DataCubes.shared
        if let cube = cubes.cubes[id] {
            HStack(spacing: 10) {
                Button(cube.editing ? "Done" : "Edit") { cubes.toggleEditing(id) }
                    .font(.system(size: 22, weight: .semibold))
                if cube.editing {
                    Button { cubes.resize(id, by: 1 / 1.25) } label: { Image(systemName: "minus") }
                        .help("A smaller frame")
                    Button { cubes.resize(id, by: 1.25) } label: { Image(systemName: "plus") }
                        .help("A larger frame")
                    Button { cubes.close(id) } label: { Image(systemName: "xmark") }
                        .help("Put the cube away")
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(cube.title).font(.system(size: 18, weight: .semibold)).lineLimit(1)
                    Text("\(cube.shown.formatted()) of \(cube.table.rows.count.formatted()) rows")
                        .font(.system(size: 14)).foregroundStyle(.secondary)
                }
            }
            .buttonBorderShape(.capsule)
            .padding(10)
            .glassBackgroundEffect()
            // Its left edge at the corner.
            .frame(width: 900, alignment: .leading)
            .offset(x: 450)
        }
    }
}

/// An axis's name and its range, along its edge.
private struct DataCubeAxisLabel: View {
    let id: String
    let axis: Int

    var body: some View {
        let cubes = DataCubes.shared
        if let cube = cubes.cubes[id] {
            let column = cube.axes[axis]
            let range = cube.table.range(of: column)
            VStack(spacing: 2) {
                Text("\(["X", "Y", "Z"][axis]) · \(cube.table.fields[column].name)")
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

    static func short(_ value: Double) -> String {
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
