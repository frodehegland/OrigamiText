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

/// The room, faded away while the 3D Lineage stands (4 Dec 2026, Frode:
/// "on showing lineage hide everything else") and back when it closes —
/// and likewise while the Information City stands (14 Dec 2026).
struct RoomUnlessLineage<Room: View>: View {
    @Environment(VisionModel.self) private var model
    @ViewBuilder let room: () -> Room

    var body: some View {
        room()
            .opacity(model.roomCleared ? 0 : 1)
            .allowsHitTesting(!model.roomCleared)
            .animation(.easeInOut(duration: 0.4), value: model.roomCleared)
    }
}

struct VisionLineageVolume: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    /// Points to metres, to fit the web inside the volume it was given.
    @Environment(\.physicalMetrics) private var metrics

    @State private var graph: LineageGraph?
    /// Bumped each time the graph is rebuilt, so the scene knows to lay it
    /// out again.
    @State private var graphToken = 0
    @State private var selected: Int?
    @State private var scene = LineageScene()

    var body: some View {
        GeometryReader3D { proxy in
            lineage(fitting: SIMD2<Float>(Float(metrics.convert(proxy.size.width, to: .meters)),
                                          Float(metrics.convert(proxy.size.height, to: .meters))))
        }
    }

    /// The web, scaled to the volume visionOS actually gave (4 Dec 2026,
    /// Frode: "the lineage is now cropped, it only goes between 2004
    /// roughly and 2023") — the 3.4 m asked for is not always granted.
    @ViewBuilder private func lineage(fitting volume: SIMD2<Float>) -> some View {
        RealityView { content, attachments in
            content.add(scene.root)
            if let card = attachments.entity(for: "card") {
                scene.attach(card: card)
            }
            if let close = attachments.entity(for: "close") {
                scene.attach(close: close)
            }
        } update: { _, _ in
            scene.fit(volume)
            if let graph { scene.show(graph, token: graphToken) }
            scene.select(selected)
        } attachments: {
            Attachment(id: "card") { card }
            // Close, left of the years (4 Dec 2026, Frode): the room and the
            // Library come back.
            Attachment(id: "close") {
                Button {
                    model.lineageShown = false
                    openWindow(id: "library")
                    dismissWindow(id: "lineage3d")
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 28, weight: .semibold))
                        .frame(width: 64, height: 64)
                }
                .buttonBorderShape(.circle)
                .glassBackgroundEffect(in: Circle())
                .accessibilityLabel("Close Lineage")
                .help("Close the Lineage")
            }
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
        // Over the top (4 Dec 2026, Frode: "the grab bar doesn't seem to
        // like being grabbed"): at the foot it lay over the window's own bar
        // and took the pinches meant for it.
        .ornament(attachmentAnchor: .scene(.topFront)) {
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
        // Everything else away while it stands, however it was opened.
        .onAppear { model.lineageShown = true }
        .onDisappear { model.lineageShown = false }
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
                        // The standard open document in the room (4 Dec
                        // 2026, Frode: the reader window's toolbar was "a
                        // strange mess"): the Lineage closes, the room
                        // returns, and the paper opens there as the
                        // Library opens it.
                        Button("Open") {
                            model.lineageShown = false
                            if let record = model.epubRecords.first(where: { $0.id == node.id }) {
                                model.openInRoom(record)
                            } else {
                                model.roomReadingRequest = node.id
                            }
                            dismissWindow(id: "lineage3d")
                        }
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
    /// The shelf's own books are never smaller than this (4 Dec 2026,
    /// Frode: "show current documents as medium dots though they have of
    /// course not been cited yet").
    private static let shelfRadius: Float = 0.009
    /// The citations' widths, thin (4 Dec 2026, Frode: "the connections
    /// thinner").
    private static let restingWidth: Float = 0.0012
    private static let bloomWidth: Float = 0.0045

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
    /// The intro, as the flat view's: years pop in left to right, each
    /// year's citations following. Played once per window.
    private var introTask: Task<Void, Never>?
    private var introPlayed = false

    init() {
        root.addChild(web)
        root.addChild(bloom)
        root.addChild(years)
    }

    /// The whole web scaled down to fit the volume's width and height, with
    /// room for the close button, the years and the card.
    func fit(_ volume: SIMD2<Float>) {
        guard volume.x > 0.1, volume.y > 0.1 else { return }
        let needed = SIMD2<Float>(Self.width + 0.34, Self.height + 0.3)
        let scale = min(1, volume.x / needed.x, volume.y / needed.y)
        if abs(root.scale.x - scale) > 0.001 { root.scale = SIMD3<Float>(repeating: scale) }
    }

    /// The close button, left of the years along the foot.
    func attach(close: Entity) {
        close.position = [-Self.width / 2 - 0.1, -Self.height / 2 - 0.005, Self.shelfZ]
        root.addChild(close)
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
        introTask?.cancel()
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
            let radius = Self.smallestRadius + (Self.largestRadius - Self.smallestRadius) * share
            return node.onShelf ? max(radius, Self.shelfRadius) : radius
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

        // The resting web: every citation a faint curve, one mesh per year
        // of the citing work, so the intro can bring each year's in turn.
        let rank = Dictionary(uniqueKeysWithValues: graph.years.enumerated().map { ($1, $0) })
        let byYear = Dictionary(grouping: graph.edges) { rank[graph.nodes[$0.source].year] ?? 0 }
        var edgeGroups: [(rank: Int, entity: Entity)] = []
        for (yearRank, edges) in byYear {
            guard let mesh = ribbons(edges.map { (source: $0.source, target: $0.target) },
                                     width: Self.restingWidth) else { continue }
            var material = UnlitMaterial(color: Self.color(LineageStyle.graphiteDark))
            material.blending = .transparent(opacity: .init(floatLiteral: 0.3))
            let entity = ModelEntity(mesh: mesh, materials: [material])
            web.addChild(entity)
            edgeGroups.append((yearRank, entity))
        }
        if !introPlayed, !UIAccessibility.isReduceMotionEnabled {
            introPlayed = true
            playIntro(ranks: graph.nodes.map { rank[$0.year] ?? 0 },
                      edgeGroups: edgeGroups, years: graph.years.count)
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
            web.isEnabled = true
            card?.isEnabled = false
            return
        }
        let trace = LineageTrace.trace(from: index, in: graph)
        for node in graph.nodes {
            let material: RealityKit.Material
            if let found = trace.nodes[node.index] {
                material = Self.bloomMaterial(direction: found.direction, depth: found.depth, onShelf: node.onShelf)
            } else {
                material = node.onShelf
                    ? Self.silver(UIColor(white: 0.6, alpha: 1), opacity: 0.25)
                    : Self.glass(Self.color(LineageStyle.graphiteDark), opacity: 0.12)
            }
            dots[node.index].model?.materials = [material]
        }
        // The rest of the web steps back while a lineage is shown.
        web.isEnabled = false
        for direction in [-1, 1] {
            for depth in 1...LineageTrace.maxDepth {
                let edges = trace.edges.filter { $0.direction == direction && $0.depth == depth }
                    .map { (source: $0.source, target: $0.target) }
                guard !edges.isEmpty,
                      let mesh = ribbons(edges, width: Self.bloomWidth * Float(LineageStyle.edgeWidth[depth]))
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

    // MARK: Intro

    /// The flat view's intro in the room: years 230 ms apart (squeezed past
    /// eight seconds), each year's dots popping with a little overshoot,
    /// its citations fading in after.
    private func playIntro(ranks: [Int], edgeGroups: [(rank: Int, entity: Entity)], years: Int) {
        introTask?.cancel()
        let stagger = min(0.23, 8.0 / Double(max(years, 1)))
        let total = stagger * Double(max(years - 1, 0)) + 0.84
        let dots = self.dots
        func apply(_ elapsed: TimeInterval) {
            for (index, dot) in dots.enumerated() where ranks.indices.contains(index) {
                let scale = Self.pop((elapsed - stagger * Double(ranks[index])) / 0.38)
                dot.scale = SIMD3<Float>(repeating: max(scale, 0.0001))
            }
            for group in edgeGroups {
                let progress = (elapsed - stagger * Double(group.rank) - 0.12) / 0.72
                group.entity.components.set(OpacityComponent(opacity: Float(min(max(progress, 0), 1))))
            }
        }
        apply(0)
        let start = Date()
        introTask = Task { @MainActor in
            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSince(start)
                apply(elapsed)
                if elapsed > total + 0.1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            for dot in dots { dot.scale = .one }
            for group in edgeGroups { group.entity.components.remove(OpacityComponent.self) }
        }
    }

    /// 0 before its start, overshooting past 1 a moment, then 1.
    private static func pop(_ progress: Double) -> Float {
        if progress <= 0 { return 0 }
        if progress >= 1 { return 1 }
        let c1 = 1.70158, c3 = c1 + 1
        return Float(1 + c3 * pow(progress - 1, 3) + c1 * pow(progress - 1, 2))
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

    /// The dots are glass (4 Dec 2026, Frode: "make the spheres in the
    /// Lineage glass"): clear, glossy, the room seen through them, tinted
    /// by what they are.
    /// A paper in the reader's collection is a silver sphere; a work known
    /// only from the references is glass (4 Dec 2026, Frode).
    private static func restingMaterial(onShelf: Bool) -> RealityKit.Material {
        onShelf ? silver(UIColor(white: 0.85, alpha: 1))
                : glass(color(LineageStyle.graphiteDark), opacity: 0.35)
    }

    private static func bloomMaterial(direction: Int, depth: Int, onShelf: Bool) -> RealityKit.Material {
        if direction == 0 {
            return onShelf ? silver(.white) : glass(.white, opacity: 0.9)
        }
        let alpha = Float(LineageStyle.nodeAlpha[min(depth, LineageStyle.nodeAlpha.count - 1)])
        let tint = color(direction < 0 ? LineageStyle.roots : LineageStyle.influence)
        // The collection's own stay silver, tinted by the lineage's colour.
        return onShelf ? silver(tint, opacity: 0.4 + 0.6 * alpha)
                       : glass(tint, opacity: 0.25 + 0.6 * alpha)
    }

    /// Polished metal, as the room's silver sphere.
    private static func silver(_ tint: UIColor, opacity: Float = 1) -> RealityKit.Material {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: tint)
        material.metallic = .init(floatLiteral: 1)
        material.roughness = .init(floatLiteral: 0.12)
        material.clearcoat = .init(floatLiteral: 0.6)
        if opacity < 1 { material.blending = .transparent(opacity: .init(floatLiteral: opacity)) }
        return material
    }

    private static func glass(_ tint: UIColor, opacity: Float) -> RealityKit.Material {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: tint)
        material.metallic = .init(floatLiteral: 0)
        material.roughness = .init(floatLiteral: 0.04)
        material.specular = .init(floatLiteral: 1)
        material.clearcoat = .init(floatLiteral: 1)
        material.clearcoatRoughness = .init(floatLiteral: 0.02)
        material.blending = .transparent(opacity: .init(floatLiteral: opacity))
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
