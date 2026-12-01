#if os(visionOS)
//
//  FloatingLayout.swift
//  Origami Text Vision
//
//  Floating (30 Nov 2026, Frode): an experimental room — every volume's
//  articles and the concepts they name, some on a cylinder round the
//  reader (context), some at the room's centre (sculpture), the centre
//  laid out by one of Author's Map shapes. The shapes follow Author's
//  Animate shapes (AnalysisView / MapAnimateLayouts, Author 8bcf35b) over
//  Origami's own graph of mentions: a concept and the articles naming it,
//  two concepts named by the same articles, two articles sharing concepts
//  or citing each other.
//

import Foundation
import simd

/// Author's Animate shapes, as Floating offers them on the arms.
enum FloatingShape: String, CaseIterable {
    case yourMap, clusters, magnetic, islands, spine, orbits, timeline, neighborhoods

    var title: String {
        switch self {
        case .yourMap: "Your Map"
        case .clusters: "Clusters"
        case .magnetic: "Magnetic Center"
        case .islands: "Islands"
        case .spine: "Spine"
        case .orbits: "Orbits"
        case .timeline: "Timeline"
        case .neighborhoods: "Neighborhoods"
        }
    }
}

/// What Floating keeps between rebuilds of the room: where each kind
/// stands, the shapes, how many concepts, the places worked out and those
/// the hand has given — never the room's own saved places.
@MainActor
final class FloatingState {
    var articlesCentre = false
    var conceptsCentre = true
    var articleShape: FloatingShape = .neighborhoods
    var conceptShape: FloatingShape = .clusters
    var conceptLimit = 150
    /// Drawn simply, in Cynapse's look: glowing dots and threads.
    var cynapse = false
    /// Part Focus (30 Nov 2026, Frode), in place of Lines: no threads from
    /// what is chosen — everything not joined to it fades instead.
    var partFocus = false
    /// Hyperbolic (the toolbar's toggle): each thing's place in the
    /// Poincaré ball with the series at its centre, what they were laid
    /// for, the point brought to the middle, and where the ball stands —
    /// its centre and the reader's right and forward when it was raised.
    var hyperbolicBase: [String: SIMD3<Double>] = [:]
    var hyperbolicKey = ""
    var hyperbolicCentre = SIMD3<Double>.zero
    var ball: (centre: SIMD3<Float>, right: SIMD3<Float>, forward: SIMD3<Float>)?
    /// A Gather in Hyperbolic (30 Nov 2026, Frode): the papers drawn in
    /// round the concept stand here, over the ball's places, until it ends.
    var gatheredPlaces: [String: SIMD3<Float>] = [:]
    /// Traversal (1 Dec 2026, Frode): the concept at the centre — nil while
    /// the wall of every concept stands — the wall's places and what they
    /// were laid for, and the suggestions asked of a concept by two
    /// pinches (nil while none are), with the model's work.
    var traversalCentre: String?
    var traversalWall: [String: SIMD3<Float>] = [:]
    var traversalWallKey = ""
    /// A name traversed from outside the room's concepts — a library
    /// concept, a Wikipedia entry — and the articles whose words carry it.
    var traversalExtra: (name: String, articles: Set<String>)?
    var suggestionsFor: String?
    var suggestions: [String] = []
    var suggestionsWork: Task<Void, Never>?
    /// Why no suggestions stand: no model, nothing new, a failure.
    var suggestionsNote: String?
    /// Which arm's shapes are unfolded: "articles", "concepts" or nil.
    var shapesOpen: String?
    /// The places worked out for the present arrangement, by item id.
    var targets: [String: SIMD3<Float>] = [:]
    /// Places the hand has given since, by item id.
    var placed: [String: SIMD3<Float>] = [:]
    /// What the present arrangement was worked out for.
    var laidKey = ""
    /// Each concept item's articles — the mentions graph.
    var conceptArticles: [String: Set<String>] = [:]
}

/// The arrangement's maths: pure functions over ids and index pairs.
enum FloatingLayout {
    /// One node of a kind's graph: its group (volume, concept kind) and an
    /// order (a year, or how many articles name it).
    struct Node {
        let id: String
        let group: String
        let order: Double
    }

    // MARK: Shapes, in their own units

    /// A shape's points for the nodes, in arbitrary units, centred near 0.
    static func points(_ shape: FloatingShape, nodes: [Node], edges: [(Int, Int)]) -> [SIMD2<Float>] {
        guard !nodes.isEmpty else { return [] }
        switch shape {
        case .yourMap: return sunflower(nodes.count)
        case .clusters: return clusters(count: nodes.count, edges: edges)
        case .magnetic: return magnetic(count: nodes.count, edges: edges)
        case .islands: return islands(count: nodes.count, edges: edges)
        case .spine: return spine(nodes)
        case .orbits: return orbits(count: nodes.count, edges: edges)
        case .timeline: return timeline(nodes)
        case .neighborhoods: return neighborhoods(nodes, edges: edges)
        }
    }

    /// Evenly spread from the middle out (the golden angle) — Your Map, as
    /// there is no map of the reader's own here.
    static func sunflower(_ count: Int) -> [SIMD2<Float>] {
        (0..<count).map { i in
            let r = Float(i).squareRoot()
            let a = Float(i) * 2.399963
            return SIMD2(r * cos(a), r * sin(a))
        }
    }

    private static func degrees(_ count: Int, _ edges: [(Int, Int)]) -> [Int] {
        var degree = [Int](repeating: 0, count: count)
        for (a, b) in edges { degree[a] += 1; degree[b] += 1 }
        return degree
    }

    /// Clusters: a force layout — linked nodes drawn together, all pushed
    /// apart, the most linked at the heart of each cluster.
    static func clusters(count: Int, edges: [(Int, Int)]) -> [SIMD2<Float>] {
        var p = sunflower(count)
        guard count > 1 else { return p }
        let area = Float(count)
        let k = (area / Float(count)).squareRoot() * 1.2
        var temperature: Float = Float(count).squareRoot() * 0.5
        let steps = count > 300 ? 120 : 220
        for _ in 0..<steps {
            var move = [SIMD2<Float>](repeating: .zero, count: count)
            for i in 0..<count {
                for j in (i + 1)..<count {
                    var d = p[i] - p[j]
                    var length = simd_length(d)
                    if length < 0.01 { d = SIMD2(0.01, 0.0); length = 0.01 }
                    let push = d / length * (k * k / length)
                    move[i] += push
                    move[j] -= push
                }
            }
            for (a, b) in edges {
                let d = p[a] - p[b]
                let length = max(simd_length(d), 0.01)
                let pull = d / length * (length * length / k)
                move[a] -= pull
                move[b] += pull
            }
            for i in 0..<count {
                // A gentle pull to the middle keeps lone nodes near.
                move[i] -= p[i] * 0.02
                let length = simd_length(move[i])
                if length > 0 { p[i] += move[i] / length * min(length, temperature) }
            }
            temperature *= 0.97
        }
        return p
    }

    /// Magnetic Center: rings by how linked each node is, the most linked
    /// at the middle.
    static func magnetic(count: Int, edges: [(Int, Int)]) -> [SIMD2<Float>] {
        let degree = degrees(count, edges)
        let levels = Array(Set(degree)).sorted(by: >)
        var rings: [Int: [Int]] = [:]
        for i in 0..<count { rings[levels.firstIndex(of: degree[i]) ?? 0, default: []].append(i) }
        var p = [SIMD2<Float>](repeating: .zero, count: count)
        var radius: Float = 0
        for ring in 0..<levels.count {
            guard let members = rings[ring] else { continue }
            // Each ring wide enough for its members, a step out from the last.
            radius = max(radius + 1, Float(members.count) / (2 * .pi))
            if ring == 0, members.count == 1 { radius = 0 }
            for (n, i) in members.enumerated() {
                let a = 2 * Float.pi * Float(n) / Float(members.count)
                p[i] = SIMD2(radius * cos(a), radius * sin(a))
            }
        }
        return p
    }

    /// The connected groups, largest first; lone nodes last, each alone.
    static func components(count: Int, edges: [(Int, Int)]) -> [[Int]] {
        var parent = Array(0..<count)
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x { parent[x] = parent[parent[x]]; x = parent[x] }
            return x
        }
        for (a, b) in edges { parent[find(a)] = find(b) }
        var groups: [Int: [Int]] = [:]
        for i in 0..<count { groups[find(i), default: []].append(i) }
        return groups.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0[0] < $1[0] }
    }

    /// Islands: each connected group its own small Magnetic Center, on a
    /// grid, the largest first; the lone nodes in a band beneath.
    static func islands(count: Int, edges: [(Int, Int)]) -> [SIMD2<Float>] {
        let groups = components(count: count, edges: edges)
        let isles = groups.filter { $0.count > 1 }
        let lone = groups.filter { $0.count == 1 }.flatMap { $0 }
        var p = [SIMD2<Float>](repeating: .zero, count: count)
        let columns = max(Int(Float(isles.count).squareRoot().rounded(.up)), 1)
        // A cell as wide as the largest island.
        var cell: Float = 3
        var laid: [[SIMD2<Float>]] = []
        for isle in isles {
            let index = Dictionary(uniqueKeysWithValues: isle.enumerated().map { ($1, $0) })
            let local = edges.compactMap { e -> (Int, Int)? in
                guard let a = index[e.0], let b = index[e.1] else { return nil }
                return (a, b)
            }
            let shape = magnetic(count: isle.count, edges: local)
            let reach = shape.map { simd_length($0) }.max() ?? 0
            cell = max(cell, reach * 2 + 2)
            laid.append(shape)
        }
        for (n, isle) in isles.enumerated() {
            let middle = SIMD2<Float>(Float(n % columns) * cell, -Float(n / columns) * cell)
            for (k, i) in isle.enumerated() { p[i] = middle + laid[n][k] }
        }
        let rows = (isles.count + columns - 1) / max(columns, 1)
        let bandTop = -Float(rows) * cell
        let perRow = max(columns * Int(cell), 8)
        for (n, i) in lone.enumerated() {
            p[i] = SIMD2(Float(n % perRow), bandTop - Float(n / perRow))
        }
        return p
    }

    /// Spine: a column in order (by date, or by how many name a concept),
    /// running on into further columns.
    static func spine(_ nodes: [Node]) -> [SIMD2<Float>] {
        let order = nodes.indices.sorted { nodes[$0].order < nodes[$1].order }
        let perColumn = 14
        var p = [SIMD2<Float>](repeating: .zero, count: nodes.count)
        for (n, i) in order.enumerated() {
            p[i] = SIMD2(Float(n / perColumn) * 3, -Float(n % perColumn))
        }
        return p
    }

    /// Orbits: the most linked nodes are hubs, each with the nodes linked
    /// to it on a ring round it; the hubs on a grid, the rest beneath.
    static func orbits(count: Int, edges: [(Int, Int)]) -> [SIMD2<Float>] {
        let degree = degrees(count, edges)
        let threshold = max(2, degree.sorted(by: >).dropFirst(max(count / 8, 1) - 1).first ?? 2)
        let hubs = (0..<count).filter { degree[$0] >= threshold }.sorted { degree[$0] > degree[$1] }.prefix(12)
        let hubSet = Set(hubs)
        guard !hubs.isEmpty else { return magnetic(count: count, edges: edges) }
        var neighbours = [[Int]](repeating: [], count: count)
        for (a, b) in edges { neighbours[a].append(b); neighbours[b].append(a) }
        var satellites: [Int: [Int]] = [:]
        var free: [Int] = []
        for i in 0..<count where !hubSet.contains(i) {
            if let hub = neighbours[i].filter(hubSet.contains).max(by: { degree[$0] < degree[$1] }) {
                satellites[hub, default: []].append(i)
            } else {
                free.append(i)
            }
        }
        var p = [SIMD2<Float>](repeating: .zero, count: count)
        let columns = max(Int(Float(hubs.count).squareRoot().rounded(.up)), 1)
        let cell: Float = 5
        for (n, hub) in hubs.enumerated() {
            let middle = SIMD2<Float>(Float(n % columns) * cell, -Float(n / columns) * cell)
            p[hub] = middle
            let ring = satellites[hub] ?? []
            let radius = max(1.2, Float(ring.count) / (2 * .pi) * 0.9)
            for (k, i) in ring.enumerated() {
                let a = 2 * Float.pi * Float(k) / Float(max(ring.count, 1))
                p[i] = middle + SIMD2(radius * cos(a), radius * sin(a))
            }
        }
        let rows = (hubs.count + columns - 1) / columns
        let bandTop = -Float(rows) * cell
        let perRow = max(columns * 5, 8)
        for (n, i) in free.enumerated() {
            p[i] = SIMD2(Float(n % perRow), bandTop - Float(n / perRow))
        }
        return p
    }

    /// Timeline: a column per year (or per count), oldest at the left.
    static func timeline(_ nodes: [Node]) -> [SIMD2<Float>] {
        let years = Array(Set(nodes.map { Int($0.order) })).sorted()
        var stack: [Int: Int] = [:]
        return nodes.map { node in
            let column = years.firstIndex(of: Int(node.order)) ?? 0
            let row = stack[column, default: 0]
            stack[column] = row + 1
            return SIMD2(Float(column) * 2.5, -Float(row))
        }
    }

    /// Neighborhoods: a block for each group (volume, concept kind), the
    /// most linked first within it; the blocks in rows.
    static func neighborhoods(_ nodes: [Node], edges: [(Int, Int)]) -> [SIMD2<Float>] {
        let degree = degrees(nodes.count, edges)
        let groups = Dictionary(grouping: nodes.indices, by: { nodes[$0].group })
        let names = groups.keys.sorted()
        var p = [SIMD2<Float>](repeating: .zero, count: nodes.count)
        let blocksPerRow = max(Int(Float(names.count).squareRoot().rounded(.up)), 1)
        var rowTop: Float = 0
        var x: Float = 0
        var rowHeight: Float = 0
        for (n, name) in names.enumerated() {
            if n > 0, n % blocksPerRow == 0 {
                rowTop -= rowHeight + 1.5
                x = 0
                rowHeight = 0
            }
            let members = (groups[name] ?? []).sorted { degree[$0] > degree[$1] }
            let columns = max(Int(Float(members.count).squareRoot().rounded(.up)), 1)
            for (k, i) in members.enumerated() {
                p[i] = SIMD2(x + Float(k % columns), rowTop - Float(k / columns))
            }
            let rows = (members.count + columns - 1) / columns
            rowHeight = max(rowHeight, Float(rows))
            x += Float(columns) + 1.5
        }
        return p
    }

    // MARK: Into the room

    /// A shape's points fitted into a width and height (metres), centred,
    /// its proportions kept; a single point stands at the middle.
    static func fitted(_ points: [SIMD2<Float>], width: Float, height: Float) -> [SIMD2<Float>] {
        guard let first = points.first else { return [] }
        var low = first, high = first
        for p in points { low = simd_min(low, p); high = simd_max(high, p) }
        let span = high - low
        let middle = (low + high) / 2
        let scale = min(span.x > 0 ? width / span.x : .infinity, span.y > 0 ? height / span.y : .infinity)
        let s = scale.isFinite ? scale : 0
        return points.map { ($0 - middle) * s }
    }

    /// Places on a cylinder round a point: as many to a row as fit at the
    /// pitch, rows going down from the top of the band, starting straight
    /// ahead and going round.
    static func cylinder(count: Int, around centre: SIMD3<Float>, facing forward: SIMD3<Float>,
                         radius: Float, top: Float, pitch: Float, rowGap: Float) -> [SIMD3<Float>] {
        guard count > 0 else { return [] }
        let perRow = max(Int(2 * Float.pi * radius / pitch), 1)
        let start = atan2(forward.z, forward.x)
        return (0..<count).map { n in
            let row = n / perRow
            let inRow = min(perRow, count - row * perRow)
            let a = start + 2 * Float.pi * Float(n % perRow) / Float(inRow)
            return SIMD3(centre.x + radius * cos(a), top - Float(row) * rowGap, centre.z + radius * sin(a))
        }
    }

    /// The strongest links of each node, at most `keep` of them — so a
    /// shape reads its real neighbourhoods, not a hairball.
    static func strongest(_ weights: [Int: [Int: Int]], keep: Int) -> [(Int, Int)] {
        var pairs = Set<[Int]>()
        for (a, row) in weights {
            for (b, _) in row.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).prefix(keep) {
                pairs.insert([min(a, b), max(a, b)])
            }
        }
        return pairs.map { ($0[0], $0[1]) }
    }
}
#endif
