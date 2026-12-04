//
//  LineageVolume.swift
//  Origami Text Vision
//
//  Lineage in three dimensions (3 Dec 2026, Frode: "the lineage button in
//  the opening library view should be in 3D, not flat anymore"). The same
//  web as the flat view — LineageCore's graph and layout, every book on the
//  shelf and every work their references name — stood in a volume: years
//  run left to right as before, a year's works stacked up its column, and
//  depth added. The shelf's own books stand at the front; works known only
//  from the references stand behind, the most cited nearest. Citations are
//  faint curves between them. A dot pinched blooms its lineage —
//  ultramarine back to what it drew on, ochre forward to what built on
//  it, three steps, fading with distance — and its card stands over it,
//  with Open for a book on the shelf. The flat view is a pinch away.
//

import SwiftUI
import RealityKit
import UIKit

/// Which node of the web an entity is.
struct LineageNodeComponent: Component {
    let index: Int
}

struct VisionLineageVolume: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    @State private var graph: LineageGraph?
    /// Bumped each time the graph is rebuilt, so the scene knows to lay it
    /// out again.
    @State private var graphToken = 0
    @State private var selected: Int?
    @State private var scene = LineageScene()

    var body: some View {
        RealityView { content, attachments in
            content.add(scene.root)
            if let card = attachments.entity(for: "card") {
                scene.attach(card: card)
            }
        } update: { _, _ in
            if let graph { scene.show(graph, token: graphToken) }
            scene.select(selected)
        } attachments: {
            Attachment(id: "card") { card }
        }
        .gesture(
            SpatialTapGesture()
                .targetedToAnyEntity()
                .onEnded { value in
                    guard let node = value.entity.components[LineageNodeComponent.self] else { return }
                    selected = selected == node.index ? nil : node.index
                })
        .overlay {
            if graph == nil {
                ProgressView("Tracing the lineage\u{2026}")
                    .padding(24)
                    .glassBackgroundEffect()
            } else if graph?.nodes.isEmpty == true {
                Text("Nothing to trace yet \u{2014} open some papers first.")
                    .padding(24)
                    .glassBackgroundEffect()
            }
        }
        .ornament(attachmentAnchor: .scene(.bottomFront)) {
            HStack(spacing: 16) {
                if let graph {
                    Text("\(graph.shelfCount) on the shelf \u{00B7} \(graph.nodes.count - graph.shelfCount) cited \u{00B7} \(graph.edges.count) citations")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Button("Flat View", systemImage: "rectangle") {
                    openWindow(id: "lineage")
                }
            }
            .padding(14)
            .glassBackgroundEffect()
        }
        .task(id: model.epubRecords.map(\.id)) {
            let papers = LineagePaper.fromShelf(records: model.epubRecords,
                                                docs: model.index.byID.mapValues(\.doc))
            let built = await Task.detached(priority: .userInitiated) {
                LineageGraph.build(papers: papers, collectionName: "Lineage")
            }.value
            if let chosen = selected, chosen >= built.nodes.count { selected = nil }
            graph = built
            graphToken += 1
        }
    }

    /// The chosen work's card, over its dot.
    @ViewBuilder private var card: some View {
        if let graph, let index = selected, graph.nodes.indices.contains(index) {
            let node = graph.nodes[index]
            VStack(alignment: .leading, spacing: 6) {
                Text(node.title)
                    .font(.headline)
                    .lineLimit(3)
                Text([node.authorsShort, String(node.year)].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let venue = node.venue, !venue.isEmpty {
                    Text(venue).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 10) {
                    Label("\(node.cites.count) drawn on", systemImage: "arrow.left")
                        .foregroundStyle(Color(uiColor: LineageScene.color(LineageStyle.roots)))
                    Label("\(node.citedBy.count) built on it", systemImage: "arrow.right")
                        .foregroundStyle(Color(uiColor: LineageScene.color(LineageStyle.influence)))
                }
                .font(.caption)
                HStack {
                    if node.onShelf {
                        Button("Open") { openWindow(id: "reader", value: node.id) }
                    } else {
                        Text("Known from the shelf\u{2019}s references")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button {
                        selected = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Close")
                }
            }
            .padding(16)
            .frame(width: 340)
            .glassBackgroundEffect()
        }
    }
}

/// The volume's entities: the dots, the resting web, the bloom of a chosen
/// dot, the year labels, and the chosen card.
@MainActor
final class LineageScene {
    let root = Entity()

    /// The web's size in the volume, in metres, and how far the shelf
    /// stands in front of the cited works.
    /// Twice its first size (4 Dec 2026, Frode: "the model itself twice as
    /// large"): 3 m wide, its depth doubled with it.
    static let width: Float = 3.0
    static let height: Float = 1.56
    private static let points: CGFloat = 1000
    private static let shelfZ: Float = 0.28
    private static let citedBack: Float = -0.4
    private static let citedFront: Float = 0.12
    /// A dot's size by how often the shelf cites its work (4 Dec 2026,
    /// Frode): the most cited 3 cm across, the least 6 mm, between them by
    /// the square root of the count, so the middle stays readable.
    private static let largestRadius: Float = 0.015
    private static let smallestRadius: Float = 0.003

    private var shownToken = -1
    private var shownSelection: Int?? = .none
    private var graph: LineageGraph?
    private var places: [SIMD3<Float>] = []
    private var radii: [Float] = []
    private var dots: [ModelEntity] = []
    private let web = Entity()
    private let bloom = Entity()
    private let years = Entity()
    private var card: Entity?
    private var restingWeb: ModelEntity?

    init() {
        root.addChild(web)
        root.addChild(bloom)
        root.addChild(years)
    }

    func attach(card: Entity) {
        self.card = card
        card.isEnabled = false
        root.addChild(card)
    }

    // MARK: Laying out

    func show(_ graph: LineageGraph, token: Int) {
        guard token != shownToken else { return }
        shownToken = token
        shownSelection = .none
        self.graph = graph
        dots.forEach { $0.removeFromParent() }
        dots = []
        web.children.removeAll()
        bloom.children.removeAll()
        years.children.removeAll()
        guard !graph.nodes.isEmpty else { return }

        // The flat layout, in points over a 1000-wide plane, read as metres.
        let aspect = CGFloat(Self.height / Self.width)
        let size = CGSize(width: Self.points, height: Self.points * aspect)
        let layout = LineageLayout.layout(
            graph: graph, size: size,
            insets: .init(leading: 20, trailing: 20, top: 20, bottom: 50))
        let metre = Self.width / Float(Self.points)
        let maxWeight = Float(max(graph.nodes.map(\.weight).max() ?? 1, 1))
        places = graph.nodes.map { node in
            let point = layout.points[node.index]
            let x = (Float(point.x) - Float(size.width) / 2) * metre
            let y = (Float(size.height) / 2 - Float(point.y)) * metre
            let z: Float
            if node.onShelf {
                z = Self.shelfZ
            } else {
                // The more the shelf cites a work, the nearer it stands; a
                // little spread so a column's works do not hide one another.
                let share = sqrt(min(Float(node.weight) / maxWeight, 1))
                let spread = (Float(Self.stableHash(node.id) % 1000) / 1000 - 0.5) * 0.12
                z = Self.citedBack + (Self.citedFront - Self.citedBack) * share + spread
            }
            return SIMD3<Float>(x, y, z)
        }
        radii = graph.nodes.map { node in
            let share = sqrt(min(Float(node.weight) / maxWeight, 1))
            return Self.smallestRadius + (Self.largestRadius - Self.smallestRadius) * share
        }

        // The dots, one mesh per size in millimetres.
        var meshes: [Int: MeshResource] = [:]
        for node in graph.nodes {
            let radius = radii[node.index]
            let key = Int((radius * 1000).rounded())
            let mesh = meshes[key] ?? MeshResource.generateSphere(radius: Float(key) / 1000)
            meshes[key] = mesh
            let dot = ModelEntity(mesh: mesh, materials: [Self.restingMaterial(onShelf: node.onShelf)])
            dot.position = places[node.index]
            dot.components.set(LineageNodeComponent(index: node.index))
            dot.components.set(CollisionComponent(shapes: [.generateSphere(radius: max(radius, 0.015))]))
            dot.components.set(InputTargetComponent())
            dot.components.set(HoverEffectComponent())
            root.addChild(dot)
            dots.append(dot)
        }

        // The resting web: every citation a faint curve.
        let all = graph.edges.map { (source: $0.source, target: $0.target) }
        if let mesh = ribbons(all, width: 0.0024) {
            var material = UnlitMaterial(color: Self.color(LineageStyle.graphiteDark))
            material.blending = .transparent(opacity: .init(floatLiteral: 0.22))
            let entity = ModelEntity(mesh: mesh, materials: [material])
            web.addChild(entity)
            restingWeb = entity
        }

        // The years along the foot, as many as can be read.
        var lastX: Float = -.infinity
        for year in graph.years {
            guard let px = layout.xForYear[year] else { continue }
            let x = (Float(px) - Float(size.width) / 2) * metre
            guard x - lastX >= 0.09 else { continue }
            lastX = x
            let text = MeshResource.generateText(String(year), extrusionDepth: 0.0005,
                                                 font: .systemFont(ofSize: 0.032),
                                                 alignment: .center)
            var material = UnlitMaterial(color: Self.color(LineageStyle.inkDark))
            material.blending = .transparent(opacity: .init(floatLiteral: 0.7))
            let label = ModelEntity(mesh: text, materials: [material])
            let bounds = text.bounds
            label.position = [x - bounds.center.x, -Self.height / 2 - 0.02, Self.shelfZ]
            years.addChild(label)
        }
    }

    // MARK: Choosing

    func select(_ index: Int?) {
        guard let graph, !dots.isEmpty else { return }
        if case .some(let shown) = shownSelection, shown == index { return }
        shownSelection = .some(index)
        bloom.children.removeAll()
        guard let index, graph.nodes.indices.contains(index) else {
            for node in graph.nodes {
                dots[node.index].model?.materials = [Self.restingMaterial(onShelf: node.onShelf)]
            }
            restingWeb?.isEnabled = true
            card?.isEnabled = false
            return
        }
        let trace = LineageTrace.trace(from: index, in: graph)
        for node in graph.nodes {
            let material: RealityKit.Material
            if let found = trace.nodes[node.index] {
                material = Self.bloomMaterial(direction: found.direction, depth: found.depth)
            } else {
                var dim = UnlitMaterial(color: Self.color(LineageStyle.graphiteDark))
                dim.blending = .transparent(opacity: .init(floatLiteral: Float(LineageStyle.dimmedBaseAlpha)))
                material = dim
            }
            dots[node.index].model?.materials = [material]
        }
        // The rest of the web steps back while a lineage is shown.
        restingWeb?.isEnabled = false
        for direction in [-1, 1] {
            for depth in 1...LineageTrace.maxDepth {
                let edges = trace.edges.filter { $0.direction == direction && $0.depth == depth }
                    .map { (source: $0.source, target: $0.target) }
                guard !edges.isEmpty,
                      let mesh = ribbons(edges, width: 0.007 * Float(LineageStyle.edgeWidth[depth]))
                else { continue }
                var material = UnlitMaterial(color: Self.color(direction < 0 ? LineageStyle.roots : LineageStyle.influence))
                material.blending = .transparent(opacity: .init(floatLiteral: Float(LineageStyle.edgeAlpha[depth])))
                bloom.addChild(ModelEntity(mesh: mesh, materials: [material]))
            }
        }
        if let card {
            card.position = places[index] + SIMD3<Float>(0, radii[index] + 0.09, 0.03)
            card.isEnabled = true
        }
    }

    // MARK: Drawing

    /// The citations as thin ribbons along the flat view's bow, carried
    /// through depth from the citing work to the cited one — one mesh.
    private func ribbons(_ edges: [(source: Int, target: Int)], width: Float) -> MeshResource? {
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        let half = width / 2
        let steps = 10
        for edge in edges {
            guard places.indices.contains(edge.source), places.indices.contains(edge.target) else { continue }
            let a = places[edge.source], b = places[edge.target]
            // The bow: the flat view's control points, lifted off the plane
            // a little in the middle so the curves part in depth.
            let dx = a.x - b.x
            let mid = (a.y + b.y) / 2
            let bow = (mid > 0 ? 1 : -1) * min(abs(dx) * 0.12, 0.18)
            let c1 = SIMD3<Float>(a.x - dx * 0.42, a.y + bow, a.z + 0.04)
            let c2 = SIMD3<Float>(b.x + dx * 0.42, b.y + bow, b.z + 0.04)
            var previous = a
            for step in 1...steps {
                let t = Float(step) / Float(steps)
                let u = 1 - t
                let point = u * u * u * a + 3 * u * u * t * c1 + 3 * u * t * t * c2 + t * t * t * b
                let along = point - previous
                var side = simd_cross(along, SIMD3<Float>(0, 0, 1))
                if simd_length(side) < 1e-6 { side = SIMD3<Float>(0, 1, 0) }
                side = simd_normalize(side) * half
                let base = UInt32(positions.count)
                positions += [previous - side, previous + side, point + side, point - side]
                // Both faces, so a curve reads from behind as well.
                indices += [base, base + 1, base + 2, base, base + 2, base + 3,
                            base, base + 2, base + 1, base, base + 3, base + 2]
                previous = point
            }
        }
        guard !positions.isEmpty else { return nil }
        var descriptor = MeshDescriptor(name: "lineage")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }

    private static func restingMaterial(onShelf: Bool) -> RealityKit.Material {
        SimpleMaterial(color: color(onShelf ? LineageStyle.inkDark : LineageStyle.graphiteDark),
                       roughness: 0.6, isMetallic: false)
    }

    private static func bloomMaterial(direction: Int, depth: Int) -> RealityKit.Material {
        if direction == 0 {
            return UnlitMaterial(color: .white)
        }
        var material = UnlitMaterial(color: color(direction < 0 ? LineageStyle.roots : LineageStyle.influence))
        let alpha = Float(LineageStyle.nodeAlpha[min(depth, LineageStyle.nodeAlpha.count - 1)])
        if alpha < 1 { material.blending = .transparent(opacity: .init(floatLiteral: alpha)) }
        return material
    }

    static func color(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// A hash that is the same every launch, for the cited works' spread.
    private static func stableHash(_ text: String) -> UInt64 {
        text.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
}
