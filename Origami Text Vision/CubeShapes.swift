//
//  CubeShapes.swift
//  Origami Text Vision
//
//  The cube's Shapes (5 Dec 2026, Frode: "add tab to the panel in the Cube:
//  Data Display (as we have now) and Sculptures … to allow for many types of
//  display" — named Shapes the same day). Twelve forms from "Walk-in 3D data
//  representations: prompts for Claude in Xcode" (5 Dec 2026); built in the
//  order Frode is to test them — Scatter (the cube as it was), Terrain,
//  Galaxy, True Scale — the rest listed, dimmed, until they are made.
//
//  Built here rather than as the document's separate "DataSpace" package
//  (a package would mean editing the project file): the cube's DatasetTable
//  is the DataTable, its VisualSettings the EncodingSpec.
//

#if os(visionOS)
import Foundation
import RealityKit
import SwiftUI
import UIKit

/// One way the cube shows its data.
enum CubeForm: String, CaseIterable, Codable, Identifiable {
    // In the order to be tried.
    case scatter, terrain, galaxy, trueScale, globe, map
    case axisRods, timeCube, city, corridor, shelves, lifelines, morph, web

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scatter: "Scatter"
        case .terrain: "Terrain"
        case .galaxy: "Galaxy"
        case .trueScale: "True Scale"
        case .globe: "Globe"
        case .map: "Map"
        case .axisRods: "Grabbable Axes"
        case .timeCube: "Space-Time Cube"
        case .city: "Data City"
        case .corridor: "Parallel Corridor"
        case .shelves: "Small Multiples"
        case .lifelines: "Lifelines"
        case .morph: "Tilt and Morph"
        case .web: "Hyperbolic Network"
        }
    }

    var blurb: String {
        switch self {
        case .scatter: "Three columns on the axes, colour, size and shape — a point per row."
        case .terrain: "Two columns form the floor; the height is how many rows fall there (or the mean of Y)."
        case .galaxy: "Many columns at once: their three principal components on the axes."
        case .trueScale: "Each row a box at its real size, in a hall, beside a person and a metre rule."
        case .globe: "Each row at its latitude and longitude on the Earth — colour, size and shape from Data Display."
        case .map: "Each row on a flat map of just its area — a town, a region — from Apple Maps; colour and size from Data Display."
        case .axisRods: "Each column a rod to pick up and combine."
        case .timeCube: "Two columns on the floor, time rising through the room."
        case .city: "Categories as districts, groups as buildings."
        case .corridor: "Each column a pane to walk through, each row a line threading them."
        case .shelves: "One small plot per category, on a curved wall."
        case .lifelines: "Each row a line from its start to its end."
        case .morph: "One dataset turning between scatter, terrain and city as it is tilted."
        case .web: "Linked rows as a network in a hyperbolic ball."
        }
    }

    var systemImage: String {
        switch self {
        case .scatter: "circle.grid.3x3"
        case .terrain: "chart.bar.xaxis"
        case .galaxy: "sparkles"
        case .trueScale: "ruler"
        case .globe: "globe.europe.africa"
        case .map: "map"
        case .axisRods: "line.3.crossed.swirl.circle"
        case .timeCube: "clock"
        case .city: "building.2"
        case .corridor: "rectangle.split.3x1"
        case .shelves: "square.grid.2x2"
        case .lifelines: "line.diagonal"
        case .morph: "arrow.triangle.2.circlepath"
        case .web: "point.3.connected.trianglepath.dotted"
        }
    }

    /// Made, and offered; the rest are listed and dimmed.
    var isBuilt: Bool { [.scatter, .terrain, .galaxy, .trueScale, .globe, .map].contains(self) }
}

/// True Scale's unit for the columns it reads.
enum TrueScaleUnit: String, CaseIterable, Codable {
    case m, cm, mm
    var metres: Float {
        switch self {
        case .m: 1
        case .cm: 0.01
        case .mm: 0.001
        }
    }
}

enum CubeShapes {

    // MARK: Galaxy — principal components

    struct Galaxy: Sendable {
        /// Per row, its place on each of the three components (nil: none).
        let coordinates: [[Double?]]
        /// Per component, the columns weighing most in it, strongest first.
        let leading: [[(name: String, weight: Double)]]
        /// How much of the spread each component carries (0…1).
        let explained: [Double]
    }

    /// The columns standardised (missing values at the column's mean), their
    /// covariance taken over at most 20,000 rows, and its three leading
    /// eigenvectors found by power iteration with deflation; every row then
    /// placed on them.
    nonisolated static func galaxy(_ table: DatasetTable, columns: [Int]) -> Galaxy? {
        let k = columns.count
        guard k >= 3 else { return nil }
        let n = table.rows.count
        var means = [Double](repeating: 0, count: k)
        var deviations = [Double](repeating: 1, count: k)
        for (j, column) in columns.enumerated() {
            var sum = 0.0, count = 0.0
            for case let v? in table.numbers[column] { sum += v; count += 1 }
            let mean = count > 0 ? sum / count : 0
            var squares = 0.0
            for case let v? in table.numbers[column] { squares += (v - mean) * (v - mean) }
            means[j] = mean
            deviations[j] = count > 1 ? max(1e-12, (squares / (count - 1)).squareRoot()) : 1
        }
        func z(_ row: Int, _ j: Int) -> Double {
            guard let v = table.numbers[columns[j]][row] else { return 0 }
            return (v - means[j]) / deviations[j]
        }
        // Covariance over a sample.
        let step = max(1, n / 20_000)
        var covariance = [Double](repeating: 0, count: k * k)
        var sampled = 0.0
        var row = 0
        var values = [Double](repeating: 0, count: k)
        while row < n {
            for j in 0..<k { values[j] = z(row, j) }
            for a in 0..<k {
                let va = values[a]
                for b in a..<k { covariance[a * k + b] += va * values[b] }
            }
            sampled += 1
            row += step
        }
        guard sampled > 1 else { return nil }
        for a in 0..<k {
            for b in a..<k {
                covariance[a * k + b] /= sampled
                covariance[b * k + a] = covariance[a * k + b]
            }
        }
        let total = (0..<k).reduce(0.0) { $0 + covariance[$1 * k + $1] }
        var components: [[Double]] = []
        var explained: [Double] = []
        var deflated = covariance
        for c in 0..<3 {
            var vector = (0..<k).map { _ in Double.random(in: 0.5...1.5) }
            var eigenvalue = 0.0
            for _ in 0..<200 {
                var next = [Double](repeating: 0, count: k)
                for a in 0..<k {
                    var sum = 0.0
                    for b in 0..<k { sum += deflated[a * k + b] * vector[b] }
                    next[a] = sum
                }
                let norm = next.reduce(0) { $0 + $1 * $1 }.squareRoot()
                guard norm > 1e-12 else { break }
                eigenvalue = norm
                vector = next.map { $0 / norm }
            }
            components.append(vector)
            explained.append(total > 0 ? eigenvalue / total : 0)
            for a in 0..<k {
                for b in 0..<k { deflated[a * k + b] -= eigenvalue * vector[a] * vector[b] }
            }
            _ = c
        }
        var coordinates = [[Double?]](repeating: [Double?](repeating: nil, count: n), count: 3)
        for row in 0..<n {
            // A row with none of the chosen values stands nowhere.
            var any = false
            for j in 0..<k where table.numbers[columns[j]][row] != nil { any = true; break }
            guard any else { continue }
            for j in 0..<k { values[j] = z(row, j) }
            for c in 0..<3 {
                var sum = 0.0
                for j in 0..<k { sum += values[j] * components[c][j] }
                coordinates[c][row] = sum
            }
        }
        let leading = components.map { vector in
            vector.enumerated()
                .sorted { abs($0.element) > abs($1.element) }
                .prefix(3)
                .map { (name: table.fields[columns[$0.offset]].name, weight: $0.element) }
        }
        return Galaxy(coordinates: coordinates, leading: leading, explained: explained)
    }

    /// The columns Galaxy takes by default: the best-filled number columns,
    /// those at least a tenth filled, up to twenty — and never fewer than
    /// three while there are three (sparse data, such as life-history
    /// tables where each species has a few of thirty measures, fills no
    /// column by half).
    nonisolated static func galaxyDefaults(_ table: DatasetTable) -> [Int] {
        let filled = table.fields.indices
            .filter { table.isNumeric($0) }
            .map { column in (column, table.numbers[column].reduce(0) { $1 == nil ? $0 : $0 + 1 }) }
            .sorted { $0.1 > $1.1 }
        let enough = filled.filter { Double($0.1) >= Double(table.rows.count) * 0.1 }.prefix(20).map(\.0)
        return enough.count >= 3 ? enough : Array(filled.prefix(3).map(\.0))
    }

    // MARK: Terrain — a landscape of counts

    /// Two columns binned into a grid on the floor; a bar per cell as high as
    /// its count (or the mean of a third column), log height for heavy tails;
    /// bars coloured by height, one mesh per colour band.
    @MainActor static func terrain(_ table: DatasetTable, x: Int, z: Int, y: Int?, bins: Int,
                                   logHeight: Bool, side: Float) -> (entity: Entity, summary: String) {
        let root = Entity()
        root.name = "points"
        guard let xr = table.range(of: x), let zr = table.range(of: z) else { return (root, "No numbers to bin") }
        let n = max(4, min(bins, 120))
        var counts = [Double](repeating: 0, count: n * n)
        var sums = [Double](repeating: 0, count: n * n)
        var filled = [Double](repeating: 0, count: n * n)
        func cell(_ v: Double, _ r: ClosedRange<Double>) -> Int {
            let span = r.upperBound - r.lowerBound
            guard span > 0 else { return n / 2 }
            return min(n - 1, max(0, Int((v - r.lowerBound) / span * Double(n))))
        }
        for row in table.rows.indices {
            guard let xv = table.numbers[x][row], let zv = table.numbers[z][row] else { continue }
            let i = cell(xv, xr) * n + cell(zv, zr)
            counts[i] += 1
            if let y, let yv = table.numbers[y][row] {
                sums[i] += yv
                filled[i] += 1
            }
        }
        var heights = [Double](repeating: 0, count: n * n)
        for i in heights.indices {
            if y != nil {
                heights[i] = filled[i] > 0 ? sums[i] / filled[i] : .nan
            } else {
                heights[i] = counts[i] > 0 ? counts[i] : .nan
            }
        }
        let present = heights.filter { !$0.isNaN }
        guard let low = present.min(), let high = present.max() else { return (root, "No cell holds a row") }
        func lift(_ v: Double) -> Double {
            let shifted = v - (y == nil ? 0 : low)
            return logHeight ? log1p(max(0, shifted)) : max(0, shifted)
        }
        let top = max(1e-12, lift(high))
        let half = side / 2 * 0.96
        let cellSize = side * 0.96 / Float(n)
        let barWidth = cellSize * 0.86
        let tallest = side * 0.92
        let bands = 8
        var positions = [[SIMD3<Float>]](repeating: [], count: bands)
        var indices = [[UInt32]](repeating: [], count: bands)
        let faces: [UInt32] = [0, 2, 6, 0, 6, 4, 1, 5, 7, 1, 7, 3, 0, 4, 5, 0, 5, 1,
                               2, 3, 7, 2, 7, 6, 0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5]
        for i in 0..<(n * n) where !heights[i].isNaN {
            let t = Float(lift(heights[i]) / top)
            let h = max(0.002, t * tallest)
            let cx = -half + (Float(i / n) + 0.5) * cellSize
            let cz = -half + (Float(i % n) + 0.5) * cellSize
            let band = min(bands - 1, Int(t * Float(bands)))
            let base = UInt32(positions[band].count)
            let w = barWidth / 2
            for c in 0..<8 {
                positions[band].append([cx + (c & 1 == 0 ? -w : w), -half + (c & 2 == 0 ? 0 : h), cz + (c & 4 == 0 ? -w : w)])
            }
            indices[band].append(contentsOf: faces.map { base + $0 })
        }
        for band in 0..<bands where !positions[band].isEmpty {
            var descriptor = MeshDescriptor(name: "terrain\(band)")
            descriptor.positions = MeshBuffers.Positions(positions[band])
            descriptor.primitives = .triangles(indices[band])
            guard let mesh = try? MeshResource.generate(from: [descriptor]) else { continue }
            var material = UnlitMaterial(color: DataCubes.rangeColour(Double(band) / Double(bands - 1)))
            material.faceCulling = .none
            root.addChild(ModelEntity(mesh: mesh, materials: [material]))
        }
        let what = y.map { "mean \(table.fields[$0].name)" } ?? "rows"
        let summary = "\(n) × \(n) cells · height: \(what)\(logHeight ? ", log" : "") · highest \(DataCubeAxisLabel.short(high))"
        return (root, summary)
    }

    // MARK: True Scale — each row at its real size

    /// A box per row, its width, height and depth the chosen columns at 1:1
    /// in metres (a missing one takes the width's); ordered by a column, laid
    /// side by side along a hall that turns a row back every 8 m; at most 400,
    /// an even sample past that. A person of 1.75 m and a metre rule stand at
    /// its start. Never scaled.
    @MainActor static func trueScale(_ table: DatasetTable, width: Int?, height: Int?, depth: Int?,
                                     unit: TrueScaleUnit, order: Int?, colours: [UIColor]?,
                                     colourOfRow: ((Int) -> Int)?) -> (entity: Entity, summary: String) {
        let root = Entity()
        root.name = "points"
        let given = [width, height, depth].compactMap { $0 }
        guard let first = given.first else { return (root, "Give True Scale a width, height or depth column") }
        let toMetres = Double(unit.metres)
        var rows: [(row: Int, w: Float, h: Float, d: Float)] = []
        for row in table.rows.indices {
            func size(_ column: Int?) -> Double? { column.flatMap { table.numbers[$0][row] } }
            guard let lead = size(first) ?? size(width) ?? size(height) ?? size(depth), lead > 0 else { continue }
            let w = size(width) ?? lead, h = size(height) ?? lead, d = size(depth) ?? lead
            rows.append((row, Float(w * toMetres), Float(h * toMetres), Float(d * toMetres)))
        }
        if let order {
            rows.sort { (table.numbers[order][$0.row] ?? -.infinity) < (table.numbers[order][$1.row] ?? -.infinity) }
        }
        let limit = 400
        if rows.count > limit {
            let stride = Double(rows.count) / Double(limit)
            rows = (0..<limit).map { rows[Int(Double($0) * stride)] }
        }
        let faces: [UInt32] = [0, 2, 6, 0, 6, 4, 1, 5, 7, 1, 7, 3, 0, 4, 5, 0, 5, 1,
                               2, 3, 7, 2, 7, 6, 0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5]
        var positions: [Int: [SIMD3<Float>]] = [:]
        var indices: [Int: [UInt32]] = [:]
        let gap: Float = 0.05
        let hallLength: Float = 8
        var x: Float = 0.6   // after the person and the rule
        var zRow: Float = 0
        var rowDepth: Float = 0
        for item in rows {
            if x + item.w > hallLength, x > 0.6 {
                x = 0.6
                zRow -= rowDepth + 0.4
                rowDepth = 0
            }
            let group = colourOfRow?(item.row) ?? 0
            let base = UInt32(positions[group]?.count ?? 0)
            for c in 0..<8 {
                positions[group, default: []].append([x + (c & 1 == 0 ? 0 : item.w),
                                                      c & 2 == 0 ? 0 : item.h,
                                                      zRow - (c & 4 == 0 ? 0 : item.d)])
            }
            indices[group, default: []].append(contentsOf: faces.map { base + $0 })
            x += item.w + gap
            rowDepth = max(rowDepth, item.d)
        }
        let plain = UIColor(red: 0.45, green: 0.8, blue: 1, alpha: 1)
        for (group, points) in positions {
            var descriptor = MeshDescriptor(name: "trueScale\(group)")
            descriptor.positions = MeshBuffers.Positions(points)
            descriptor.primitives = .triangles(indices[group] ?? [])
            guard let mesh = try? MeshResource.generate(from: [descriptor]) else { continue }
            let colour = colours.flatMap { $0.indices.contains(group) ? $0[group] : nil } ?? plain
            var material = UnlitMaterial(color: colour.withAlphaComponent(0.85))
            material.blending = .transparent(opacity: .init(floatLiteral: 0.85))
            material.faceCulling = .none
            root.addChild(ModelEntity(mesh: mesh, materials: [material]))
        }
        // The person and the rule, for scale.
        var grey = UnlitMaterial(color: UIColor(white: 0.75, alpha: 1))
        grey.faceCulling = .none
        let person = Entity()
        let body = ModelEntity(mesh: .generateBox(size: [0.42, 1.45, 0.22], cornerRadius: 0.1), materials: [grey])
        body.position = [0.2, 0.725, -0.12]
        let head = ModelEntity(mesh: .generateSphere(radius: 0.12), materials: [grey])
        head.position = [0.2, 1.62, -0.12]
        person.addChild(body)
        person.addChild(head)
        root.addChild(person)
        let rule = ModelEntity(mesh: .generateBox(size: [0.012, 1.0, 0.012]), materials: [UnlitMaterial(color: .white)])
        rule.position = [0.48, 0.5, -0.12]
        root.addChild(rule)
        for tick in 0...10 {
            let mark = ModelEntity(mesh: .generateBox(size: [tick % 5 == 0 ? 0.05 : 0.025, 0.003, 0.003]),
                                   materials: [UnlitMaterial(color: .white)])
            mark.position = [0.48, Float(tick) * 0.1, -0.12]
            root.addChild(mark)
        }
        let names = [width, height, depth].map { $0.map { table.fields[$0].name } ?? "—" }
        let summary = "\(rows.count.formatted()) boxes at 1:1 (\(unit.rawValue)) · width \(names[0]) · height \(names[1]) · depth \(names[2])"
        return (root, summary)
    }

    // MARK: Ask — the model sets the mapping

    /// What the model is told: the columns, and the one JSON object to answer
    /// with — the cube's own settings line, so whatever it says is applied as
    /// a pasted one is.
    nonisolated static func askInstructions(for table: DatasetTable, countryColumns: Set<Int>) -> String {
        let columns = table.fields.indices.map { column -> String in
            let kind = table.isNumeric(column) ? "number" : (countryColumns.contains(column) ? "countries" : "text")
            return "- \(table.fields[column].name) (\(kind))"
        }.joined(separator: "\n")
        return """
        You set up a 3D data view for a reader. The data has these columns:
        \(columns)

        Answer with ONE JSON object and nothing else. Keys (all optional; use column names exactly as listed):
        "form": one of "scatter", "terrain", "galaxy", "trueScale", "globe", "map" (map: a small area — a town, a region)
        "x", "y", "z": number columns for the axes (scatter; terrain uses x and z as its floor and y, if given, as the height's mean)
        "size": a number column; "colour": any column; "shape": any column; "flag": a countries column
        "soft": a number column of uncertainty (an error, a ± range) shown as soft halos round the points
        "lines": any column whose rows are joined into series (e.g. each country through the years); "linePlane": "space", "xy", "xz" or "yz" (flattened onto that plane)
        "terrainBins": 10 to 80; "terrainLog": true or false
        "galaxy": a list of number columns for the principal components
        "trueWidth", "trueHeight", "trueDepth": number columns of real sizes; "trueUnit": "m", "cm" or "mm"; "trueOrder": a number column
        "lat", "lon": number columns of latitude and longitude in degrees (globe: each row a point on the Earth)
        "place": a text column of countries, cities or regions (globe, when there are no latitude and longitude columns)
        Choose what best answers the reader's request.
        """
    }
}

// MARK: - The Shapes tab

/// The Edit panel's Shapes tab: the forms, the chosen one's settings, and
/// Ask, which hands the reader's words to the model.
struct CubeShapesTab: View {
    let id: String
    let cube: DataCubes.Cube
    @State private var request = ""

    var body: some View {
        let cubes = DataCubes.shared
        let table = cube.table
        let numeric = table.fields.indices.filter { table.isNumeric($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(CubeForm.allCases) { form in
                        Button {
                            cubes.setForm(id, form)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: form.systemImage).frame(width: 18)
                                Text(form.title).lineLimit(1)
                                Spacer(minLength: 0)
                                if !form.isBuilt {
                                    Text("coming").font(.system(size: 9)).foregroundStyle(.secondary)
                                }
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(cube.form == form ? Color.accentColor : Color.white.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .hoverEffect(.highlight)
                        .disabled(!form.isBuilt)
                        .opacity(form.isBuilt ? 1 : 0.4)
                    }
                }
                Text(cube.form.blurb)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                settings(numeric: numeric)
                if !cube.formSummary.isEmpty {
                    Text(cube.formSummary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                // Ask: the model sets the mapping from the reader's words.
                Text("Ask").font(.system(size: 13, weight: .semibold))
                HStack(spacing: 6) {
                    TextField("e.g. body mass across, longevity up, colour by class", text: $request)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .onSubmit { cubes.ask(id, request) }
                    Button {
                        cubes.ask(id, request)
                    } label: {
                        if cube.asking { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.up.circle.fill") }
                    }
                    .disabled(cube.asking || request.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if !cube.askNote.isEmpty {
                    Text(cube.askNote).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
        .frame(height: 760)
    }

    @ViewBuilder private func settings(numeric: [Int]) -> some View {
        let cubes = DataCubes.shared
        let table = cube.table
        switch cube.form {
        case .scatter:
            Text("Uses the columns given in Data Display.").font(.system(size: 12)).foregroundStyle(.secondary)
        case .terrain:
            VStack(alignment: .leading, spacing: 8) {
                Text("Floor: \(table.fields[cube.axes[0]].name) × \(table.fields[cube.axes[2]].name) (X and Z in Data Display)")
                    .font(.system(size: 12))
                HStack(spacing: 8) {
                    Text("Cells").font(.system(size: 12, weight: .semibold))
                    Button { cubes.updateForm(id) { $0.terrainBins = max(6, $0.terrainBins - 6) } } label: { Image(systemName: "minus") }
                    Text("\(cube.terrainBins) × \(cube.terrainBins)").font(.system(size: 12)).monospacedDigit()
                    Button { cubes.updateForm(id) { $0.terrainBins = min(120, $0.terrainBins + 6) } } label: { Image(systemName: "plus") }
                }
                .buttonBorderShape(.circle)
                .controlSize(.small)
                HStack(spacing: 6) {
                    Text("Height").font(.system(size: 12, weight: .semibold))
                    chip("Rows", on: !cube.terrainMean) { cubes.updateForm(id) { $0.terrainMean = false } }
                    chip("Mean of \(table.fields[cube.axes[1]].name)", on: cube.terrainMean) { cubes.updateForm(id) { $0.terrainMean = true } }
                }
                chip("Log height", on: cube.terrainLog) { cubes.updateForm(id) { $0.terrainLog.toggle() } }
            }
        case .galaxy:
            VStack(alignment: .leading, spacing: 6) {
                Text("Columns in the components (\(cube.galaxyColumns.count))").font(.system(size: 12, weight: .semibold))
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(numeric, id: \.self) { column in
                            Button {
                                cubes.toggleGalaxyColumn(id, column)
                            } label: {
                                HStack {
                                    Image(systemName: cube.galaxyColumns.contains(column) ? "checkmark.square.fill" : "square")
                                    Text(table.fields[column].name).lineLimit(1)
                                    Spacer()
                                }
                                .font(.system(size: 12))
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .hoverEffect(.highlight)
                        }
                    }
                }
                .frame(height: min(CGFloat(numeric.count) * 24 + 4, 260))
                if let galaxy = cube.galaxy {
                    ForEach(0..<3, id: \.self) { c in
                        Text("PC\(c + 1) (\(Int((galaxy.explained[c] * 100).rounded()))%): " + galaxy.leading[c].map { "\($0.name) \($0.weight >= 0 ? "+" : "−")" }.joined(separator: ", "))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        case .trueScale:
            VStack(alignment: .leading, spacing: 8) {
                columnRow("Width", selected: cube.trueWidth, numeric: numeric) { c in cubes.updateForm(id) { $0.trueWidth = c } }
                columnRow("Height", selected: cube.trueHeight, numeric: numeric) { c in cubes.updateForm(id) { $0.trueHeight = c } }
                columnRow("Depth", selected: cube.trueDepth, numeric: numeric) { c in cubes.updateForm(id) { $0.trueDepth = c } }
                HStack(spacing: 6) {
                    Text("Unit").font(.system(size: 12, weight: .semibold))
                    ForEach(TrueScaleUnit.allCases, id: \.self) { unit in
                        chip(unit.rawValue, on: cube.trueUnit == unit) { cubes.updateForm(id) { $0.trueUnit = unit } }
                    }
                }
                columnRow("Order", selected: cube.trueOrder, numeric: numeric) { c in cubes.updateForm(id) { $0.trueOrder = c } }
                Text("At 1:1 — the cube cannot be scaled in this shape. Colour from Data Display.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        case .globe, .map:
            VStack(alignment: .leading, spacing: 8) {
                columnRow("Latitude", selected: cube.globeLat, numeric: numeric) { c in cubes.updateForm(id) { $0.globeLat = c } }
                columnRow("Longitude", selected: cube.globeLon, numeric: numeric) { c in cubes.updateForm(id) { $0.globeLon = c } }
                // Or by name, where there are no coordinates (5 Dec 2026).
                columnRow("Or Place", selected: cube.globePlace,
                          numeric: table.fields.indices.filter { !table.isNumeric($0) }) { c in
                    cubes.updateForm(id) { $0.globePlace = c }
                }
                Text("A column of countries, cities or regions places each row by name when latitude or longitude is None.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                if cube.form == .map {
                    HStack(spacing: 6) {
                        Text("Map").font(.system(size: 12, weight: .semibold)).frame(width: 52, alignment: .leading)
                        chip("Standard", on: cube.mapStyle == .standard) { cubes.updateForm(id) { $0.mapStyle = .standard } }
                        chip("Satellite", on: cube.mapStyle == .imagery) { cubes.updateForm(id) { $0.mapStyle = .imagery } }
                        chip("Hybrid", on: cube.mapStyle == .hybrid) { cubes.updateForm(id) { $0.mapStyle = .hybrid } }
                        chip(cube.mapFlat ? "Stand Up" : "Lay Flat", on: false) { cubes.updateForm(id) { $0.mapFlat.toggle() } }
                    }
                    Text("Apple Maps, fetched as it opens. Pinch a mark for its place.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Text("Turned by the hands as the cube is. Open Interatlas, on the arm, carries it there as it stands.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        default:
            EmptyView()
        }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(on ? Color.accentColor : Color.white.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
    }

    /// A role's column, chosen from a row of chips (no menus open on a room
    /// attachment): None, then every number column.
    private func columnRow(_ title: String, selected: Int?, numeric: [Int], choose: @escaping (Int?) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold)).frame(width: 52, alignment: .leading)
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    chip("None", on: selected == nil) { choose(nil) }
                    ForEach(numeric, id: \.self) { column in
                        chip(cube.table.fields[column].name, on: selected == column) { choose(column) }
                    }
                }
            }
        }
    }
}

// MARK: - Two pinches in the air

/// Two pinches held in the air, made together — scale and turn every cube
/// about its centre, wherever the reader stands (5 Dec 2026, Frode: the cube
/// larger than the person, so nothing about it is aimed at). The thumb and
/// index tips of both hands are tracked; a pinch closes under 2 cm and opens
/// past 3.5. Both must close within a fifth of a second of each other — a
/// chit's pinch is one hand, the fists carry, and the room's dust asks for
/// the left a quarter second or more before the right. Spreading or closing
/// the hands scales; turning them round each other turns, past 10°.
@MainActor
final class CubeAirPinch {
    private var tips: [(thumb: AnchorEntity, index: AnchorEntity)] = []
    private var pinched = [false, false]
    private var began: [CFTimeInterval] = [0, 0]
    private var holding = false
    private var startDistance: Float = 0
    private var startAngle: Float = 0
    private var turning = false
    private var subscription: EventSubscription?
    static let together: CFTimeInterval = 0.2
    static let deadZone: Float = 10 * .pi / 180

    func install(in content: RealityViewContent) {
        guard subscription == nil else { return }
        for chirality in [AnchoringComponent.Target.Chirality.left, .right] {
            let thumb = AnchorEntity(.hand(chirality, location: .joint(for: .thumbTip)), trackingMode: .predicted)
            let index = AnchorEntity(.hand(chirality, location: .joint(for: .indexFingerTip)), trackingMode: .predicted)
            content.add(thumb)
            content.add(index)
            tips.append((thumb, index))
        }
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func pinchPoint(_ hand: Int) -> SIMD3<Float>? {
        let (thumb, index) = tips[hand]
        guard thumb.isAnchored, index.isAnchored else { return nil }
        return (thumb.position(relativeTo: nil) + index.position(relativeTo: nil)) / 2
    }

    /// What two pinches take: the cubes while one stands, else Depth's
    /// stage (8 Dec 2026, Frode: "re-size the full view with two hand
    /// pinch … as normal").
    private enum Target { case cubes, depth }
    private var target: Target = .cubes

    private func begin(_ on: Bool) {
        switch target {
        case .cubes: DataCubes.shared.airPinch(begin: on)
        case .depth: ReadingDepthRoom.shared.airPinch(begin: on)
        }
    }

    private func tick() {
        let cubes = DataCubes.shared
        let depth = ReadingDepthRoom.shared
        guard tips.count == 2, cubes.isShowing || depth.isShowing else {
            if holding { holding = false; begin(false) }
            return
        }
        let now = CACurrentMediaTime()
        for hand in 0..<2 {
            let (thumb, index) = tips[hand]
            guard thumb.isAnchored, index.isAnchored else {
                pinched[hand] = false
                continue
            }
            let gap = simd_distance(thumb.position(relativeTo: nil), index.position(relativeTo: nil))
            if !pinched[hand], gap < 0.02 {
                pinched[hand] = true
                began[hand] = now
            } else if pinched[hand], gap > 0.035 {
                pinched[hand] = false
            }
        }
        if holding {
            guard pinched[0], pinched[1], let a = pinchPoint(0), let b = pinchPoint(1) else {
                holding = false
                begin(false)
                return
            }
            let distance = max(0.01, simd_distance(a, b))
            var angle = atan2(b.x - a.x, b.z - a.z) - startAngle
            angle = remainder(angle, 2 * .pi)
            if !turning, abs(angle) >= Self.deadZone { turning = true }
            let yaw = turning ? angle - (angle > 0 ? Self.deadZone : -Self.deadZone) : 0
            // The same sense as the hands: a turn about the upright by θ
            // moves the hands' bearing (atan2 x, z) by θ too.
            switch target {
            case .cubes: cubes.airPinch(factor: distance / startDistance, yaw: yaw)
            case .depth: depth.airPinch(factor: distance / startDistance, yaw: yaw)
            }
        } else if pinched[0], pinched[1], abs(began[0] - began[1]) <= Self.together,
                  let a = pinchPoint(0), let b = pinchPoint(1) {
            holding = true
            turning = false
            startDistance = max(0.01, simd_distance(a, b))
            startAngle = atan2(b.x - a.x, b.z - a.z)
            target = cubes.isShowing ? .cubes : .depth
            begin(true)
        }
    }
}

// MARK: - The What If tab

/// Values tried, shown as such, never saved (profile §7.13.3; 5 Dec 2026,
/// Frode): a number column raised or lowered by a percentage, for every row
/// or one Colour group; several at once; the cube shows the tried values
/// with the real ones as ghosts, and a badge says so.
struct CubeWhatIfTab: View {
    let id: String
    let cube: DataCubes.Cube

    var body: some View {
        let cubes = DataCubes.shared
        let table = cube.table
        let numeric = table.fields.indices.filter { table.isNumeric($0) }
        let groups = cube.colourKey.map(\.label)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Try values: a column raised or lowered, for every row or one colour group. Shown in the cube, never saved — folding the cube ends them.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(cube.whatIfs) { whatIf in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(table.fields[whatIf.column].name)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            Spacer()
                            Button { cubes.removeWhatIf(id, whatIf.id) } label: { Image(systemName: "xmark") }
                                .buttonBorderShape(.circle)
                                .controlSize(.mini)
                        }
                        HStack(spacing: 6) {
                            step("−10", -10, whatIf)
                            step("−1", -1, whatIf)
                            Text(whatIf.percent == 0 ? "as it is" : "\(whatIf.percent > 0 ? "+" : "−")\(Int(abs(whatIf.percent)))%")
                                .font(.system(size: 14, weight: .semibold))
                                .monospacedDigit()
                                .frame(minWidth: 70)
                            step("+1", 1, whatIf)
                            step("+10", 10, whatIf)
                        }
                        if cube.colour != nil, !groups.isEmpty {
                            ScrollView(.horizontal) {
                                HStack(spacing: 4) {
                                    chip("Every row", on: whatIf.group == nil) { cubes.setWhatIfGroup(id, whatIf.id, group: nil) }
                                    ForEach(groups, id: \.self) { group in
                                        chip(group, on: whatIf.group == group) { cubes.setWhatIfGroup(id, whatIf.id, group: group) }
                                    }
                                }
                            }
                        }
                    }
                    .padding(8)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                }
                Text("Try a column").font(.system(size: 13, weight: .semibold))
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(numeric, id: \.self) { column in
                            chip(table.fields[column].name, on: false) { cubes.addWhatIf(id, column: column) }
                        }
                    }
                }
                if !cube.whatIfs.isEmpty {
                    Button("Reset — back to the data as it is") { cubes.resetWhatIfs(id) }
                        .controlSize(.small)
                }
                if cube.colour == nil {
                    Text("Give a column Colour in Data Display to try values for one group only.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                if cube.form == .galaxy {
                    Text("Galaxy shows the data as it is; tried values show in Scatter, Terrain and True Scale.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 2)
        }
        .frame(height: 760)
    }

    private func step(_ title: String, _ amount: Double, _ whatIf: DataCubes.WhatIf) -> some View {
        Button(title) { DataCubes.shared.nudgeWhatIf(id, whatIf.id, by: amount) }
            .font(.system(size: 12, weight: .semibold))
            .controlSize(.small)
            .buttonBorderShape(.capsule)
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(minHeight: 30)
                .background(on ? Color.accentColor : Color.white.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
    }
}
#endif
