#if os(visionOS)
import SwiftUI

// MARK: - Spatial card plane

/// Persists a spatial arrangement — every card's x, y, and z — one file
/// per named layout, so each space is where you left it, across sessions.
///
/// The file IS a Visual-Meta map: one named View over node refs with
/// x/y/z positions, byte-compatible with the `map.views` section the
/// EPUB exporter writes and Author reads. An arrangement made here is
/// Author's-Map data from the moment it is saved — exportable, openable
/// in Author, and one day carried inside documents. Files written by the
/// earlier private format (a bare id → position dictionary) still load.
nonisolated enum SpatialLayoutStore {

    /// The Visual-Meta `map` shape, as the exporter writes it.
    private struct MapFile: Codable {
        struct Map: Codable {
            var views: [View]
        }
        struct View: Codable {
            struct Space: Codable { var units: String }
            struct Node: Codable {
                var ref: String
                var x: Double
                var y: Double
                var z: Double
            }
            var id: String
            var name: String
            var space: Space
            var nodes: [Node]
        }
        var map: Map
    }

    private static func fileURL(for name: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("\(name).json")
    }

    static func load(_ name: String) -> [String: SIMD3<Double>] {
        guard let data = try? Data(contentsOf: fileURL(for: name)) else { return [:] }
        if let file = try? JSONDecoder().decode(MapFile.self, from: data) {
            let view = file.map.views.first { $0.name == name } ?? file.map.views.first
            var positions: [String: SIMD3<Double>] = [:]
            for node in view?.nodes ?? [] {
                positions[node.ref] = SIMD3(node.x, node.y, node.z)
            }
            return positions
        }
        // A file from before the Visual-Meta shape: the bare dictionary.
        return (try? JSONDecoder().decode([String: SIMD3<Double>].self, from: data)) ?? [:]
    }

    static func save(_ name: String, _ positions: [String: SIMD3<Double>]) {
        let nodes = positions
            .sorted { $0.key < $1.key }
            .map { MapFile.View.Node(ref: $0.key, x: $0.value.x, y: $0.value.y, z: $0.value.z) }
        let file = MapFile(map: MapFile.Map(views: [
            MapFile.View(id: "view-" + name, name: name,
                         space: MapFile.View.Space(units: "points"),
                         nodes: nodes),
        ]))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(file) else { return }
        try? data.write(to: fileURL(for: name), options: .atomic)
    }
}

/// A thread drawn between two cards, following them through the volume.
/// Colors shade from one end to the other (the Weave's author-to-author
/// threads); width carries weight (the Circle's document counts).
struct SpatialCardConnection {
    let from: String
    let to: String
    var fromColor: Color = .white.opacity(0.28)
    var toColor: Color = .white.opacity(0.28)
    var width: Double = 1.2
}

/// How a layout first arranges its cards on the z = 0 plane.
enum SpatialCardSeed {
    case grid(spacing: CGSize)
    case circle
}

/// Author's Map logic, generalized: any collection of identifiable items
/// laid out as cards in a volume. Cards seed flat — z starts at zero;
/// depth is the reader's to give — and the same pinch that moves a card
/// on the plane pulls it toward you or pushes it away in Z. Each card
/// reads from the front and the back. The arrangement persists per
/// layout name, and every placement is kept: the space is where you left
/// it, next session included.
struct SpatialCardPlane<Item: Identifiable, CardFace: View, Extras: View>: View where Item.ID == String {
    private let layoutName: String
    private let items: [Item]
    private let countNoun: String
    private let seed: SpatialCardSeed
    private let connections: [SpatialCardConnection]
    private let resolveID: (String) -> String
    private let onOpen: ((Item) -> Void)?
    private let onSelect: ((Item) -> Void)?
    private let cardFace: (Item) -> CardFace
    private let extraOrnament: () -> Extras

    @State private var positions: [String: SIMD3<Double>] = [:]
    @State private var dragStart: [String: SIMD3<Double>] = [:]

    /// - Parameters:
    ///   - layoutName: The persistence key; each space keeps its own file.
    ///   - countNoun: What the ornament counts — "documents", "authors".
    ///   - resolveID: Follows a stored id to its current form (revision
    ///     chains), so an edit elsewhere does not cost a card its place.
    init(layoutName: String,
         items: [Item],
         countNoun: String,
         seed: SpatialCardSeed = .grid(spacing: CGSize(width: 220, height: 120)),
         connections: [SpatialCardConnection] = [],
         resolveID: @escaping (String) -> String = { $0 },
         onOpen: ((Item) -> Void)? = nil,
         onSelect: ((Item) -> Void)? = nil,
         @ViewBuilder cardFace: @escaping (Item) -> CardFace,
         @ViewBuilder extraOrnament: @escaping () -> Extras) {
        self.layoutName = layoutName
        self.items = items
        self.countNoun = countNoun
        self.seed = seed
        self.connections = connections
        self.resolveID = resolveID
        self.onOpen = onOpen
        self.onSelect = onSelect
        self.cardFace = cardFace
        self.extraOrnament = extraOrnament
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                connectionThreads
                ForEach(items) { item in
                    card(for: item)
                        .hoverEffect()
                        .position(planePoint(for: item.id, in: geometry.size))
                        .offset(z: positions[item.id]?.z ?? 0)
                        .gesture(drag(for: item.id))
                        .onTapGesture(count: 2) { onOpen?(item) }
                        .onTapGesture { onSelect?(item) }
                }
            }
            .onAppear {
                restorePositions()
                seedPositions(in: geometry.size)
            }
            .onChange(of: items.map(\.id)) { seedPositions(in: geometry.size) }
        }
        .ornament(attachmentAnchor: .scene(.bottom)) {
            HStack(spacing: 12) {
                Text("\(items.count) \(countNoun)")
                    .foregroundStyle(.secondary)
                extraOrnament()
                Button {
                    positions.removeAll()
                    seedPositions(in: nil)
                    SpatialLayoutStore.save(layoutName, positions)
                } label: {
                    Label("Re-lay Out", systemImage: "square.grid.3x3")
                }
            }
            .padding(10)
            .glassBackgroundEffect()
        }
    }

    // MARK: Cards

    /// Front and back faces, so the card reads from either side of the
    /// volume — the back is the same face turned around.
    private func card(for item: Item) -> some View {
        ZStack {
            cardFace(item)
            cardFace(item)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .offset(z: -1)
        }
    }

    // MARK: Layout and movement

    /// The arrangement as last left, with stored ids followed to their
    /// current form before a position is claimed.
    private func restorePositions() {
        guard positions.isEmpty else { return }
        let stored = SpatialLayoutStore.load(layoutName)
        for (id, position) in stored {
            let current = resolveID(id)
            if positions[current] == nil {
                positions[current] = position
            }
        }
    }

    /// First arrangement, essentially 2D, as Author's Map begins: a
    /// centered grid, or a circle starting at the top — no rotation, the
    /// circle holds still. Only unplaced items are seeded.
    private func seedPositions(in size: CGSize?) {
        let size = size ?? CGSize(width: 1200, height: 800)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        switch seed {
        case .grid(let spacing):
            let columns = max(1, Int(Double(items.count).squareRoot().rounded(.up)))
            let rows = (items.count + columns - 1) / columns
            let origin = CGPoint(x: center.x - Double(columns - 1) * spacing.width / 2,
                                 y: center.y - Double(rows - 1) * spacing.height / 2)
            for (index, item) in items.enumerated() where positions[item.id] == nil {
                let column = index % columns
                let row = index / columns
                positions[item.id] = SIMD3(origin.x + Double(column) * spacing.width,
                                           origin.y + Double(row) * spacing.height,
                                           0)
            }
        case .circle:
            let radius = min(size.width, size.height) / 2 - 130
            let count = max(items.count, 1)
            for (index, item) in items.enumerated() where positions[item.id] == nil {
                let angle = -Double.pi / 2 + Double(index) / Double(count) * 2 * .pi
                positions[item.id] = SIMD3(center.x + cos(angle) * radius,
                                           center.y + sin(angle) * radius,
                                           0)
            }
        }
    }

    private func planePoint(for id: String, in size: CGSize) -> CGPoint {
        let p = positions[id] ?? SIMD3(size.width / 2, size.height / 2, 0)
        return CGPoint(x: p.x, y: p.y)
    }

    /// visionOS drags carry all three dimensions: the same pinch moves a
    /// card on the plane and pulls or pushes it in Z.
    private func drag(for id: String) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                let start = dragStart[id] ?? positions[id] ?? .zero
                if dragStart[id] == nil { dragStart[id] = start }
                positions[id] = SIMD3(start.x + value.translation3D.x,
                                      start.y + value.translation3D.y,
                                      start.z + value.translation3D.z)
            }
            .onEnded { _ in
                dragStart[id] = nil
                SpatialLayoutStore.save(layoutName, positions)
            }
    }

    // MARK: Connections

    /// Threads between cards, run through the volume in all three
    /// dimensions: a card pulled toward you or pushed away keeps its
    /// threads attached, meeting it at its true depth.
    private var connectionThreads: some View {
        ForEach(Array(connections.enumerated()), id: \.offset) { _, connection in
            // Only between placed cards — never to a default point.
            if let pa = positions[connection.from],
               let pb = positions[connection.to] {
                thread(connection, from: pa, to: pb)
            }
        }
    }

    /// One thread: a capsule of the segment's true 3D length, laid along
    /// the x-axis, rotated in one turn about the axis perpendicular to
    /// both so its x-axis carries a → b, then placed at the midpoint.
    /// All vectors are in view coordinates (x right, y down, z toward
    /// the viewer) — the same frame rotation3DEffect rotates in, so the
    /// cross/dot products line up with what it does.
    @ViewBuilder
    private func thread(_ connection: SpatialCardConnection,
                        from pa: SIMD3<Double>, to pb: SIMD3<Double>) -> some View {
        let d = pb - pa
        let length = (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
        if length > 1 {
            let u = d / length
            let angle = acos(max(-1, min(1, u.x)))
            // x̂ × u; for u ∥ x̂ any perpendicular axis serves (angle is
            // 0 or π, and the capsule is symmetric about its length).
            let raw = SIMD3<Double>(0, -u.z, u.y)
            let axisLength = (raw.y * raw.y + raw.z * raw.z).squareRoot()
            let axis = axisLength > 1e-6 ? raw / axisLength : SIMD3<Double>(0, 1, 0)
            Capsule()
                .fill(LinearGradient(colors: [connection.fromColor, connection.toColor],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: length, height: max(connection.width, 1))
                .rotation3DEffect(.radians(angle), axis: (x: axis.x, y: axis.y, z: axis.z))
                .position(x: (pa.x + pb.x) / 2, y: (pa.y + pb.y) / 2)
                .offset(z: (pa.z + pb.z) / 2)
                .allowsHitTesting(false)
        }
    }
}

extension SpatialCardPlane where Extras == EmptyView {
    init(layoutName: String,
         items: [Item],
         countNoun: String,
         seed: SpatialCardSeed = .grid(spacing: CGSize(width: 220, height: 120)),
         connections: [SpatialCardConnection] = [],
         resolveID: @escaping (String) -> String = { $0 },
         onOpen: ((Item) -> Void)? = nil,
         onSelect: ((Item) -> Void)? = nil,
         @ViewBuilder cardFace: @escaping (Item) -> CardFace) {
        self.init(layoutName: layoutName,
                  items: items,
                  countNoun: countNoun,
                  seed: seed,
                  connections: connections,
                  resolveID: resolveID,
                  onOpen: onOpen,
                  onSelect: onSelect,
                  cardFace: cardFace,
                  extraOrnament: { EmptyView() })
    }
}

// MARK: - Knowledge Space

/// The Knowledge Space: the library laid out on Author's Map logic — an
/// essentially 2D arrangement in a volume, where the hand can pull a card
/// toward you or push it away in Z. Every document is a small card, title
/// then author, readable from the front and the back. Links draw as
/// threads through the volume, staying attached to their cards at any
/// depth. Double-tap a card to open the full article; pinch-drag to
/// move it in all three dimensions.
///
/// The mechanics — seeding, dragging, persistence — live in
/// SpatialCardPlane above; this view supplies the documents, their card
/// face, and the link threads. Layout persists under the same file as
/// before, so arrangements made in earlier versions carry over.
struct KnowledgeSpaceView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage("xrMaxTitleLines") private var maxTitleLines = 2
    @AppStorage("xrMaxAuthorLines") private var maxAuthorLines = 1
    @State private var showingSettings = false
    /// The selected card: its threads brighten while the rest fall back,
    /// so a document's relationships read at a glance. Tap again to
    /// release.
    @State private var selectedDocID: String?

    private var docs: [LiquidDoc] { model.index.timeline.map(\.doc) }

    /// Links as threads, with targets followed through revision chains —
    /// an edit on the Mac does not break a thread. A selected card's
    /// threads run bright; the rest fall back while it holds.
    private var connections: [SpatialCardConnection] {
        let ids = Set(docs.map(\.id))
        var result: [SpatialCardConnection] = []
        for doc in docs {
            for link in doc.links {
                let target = model.index.latestRevision(of: LiquidAddress.canonical(link.to))
                guard ids.contains(target), target != doc.id else { continue }
                let isLit = selectedDocID.map { doc.id == $0 || target == $0 } ?? false
                let dimmed = selectedDocID != nil && !isLit
                let opacity = isLit ? 0.95 : (dimmed ? 0.06 : 0.28)
                result.append(SpatialCardConnection(from: doc.id, to: target,
                                                    fromColor: .white.opacity(opacity),
                                                    toColor: .white.opacity(opacity),
                                                    width: isLit ? 2 : 1.2))
            }
        }
        return result
    }

    var body: some View {
        SpatialCardPlane(layoutName: "KnowledgeSpaceLayout",
                         items: docs,
                         countNoun: "documents",
                         connections: connections,
                         resolveID: { model.index.latestRevision(of: $0) },
                         onOpen: { openWindow(id: "reader", value: $0.id) },
                         onSelect: { doc in
            selectedDocID = selectedDocID == doc.id ? nil : doc.id
        },
                         cardFace: { doc in cardFace(for: doc) },
                         extraOrnament: {
            Button {
                showingSettings = true
            } label: {
                Label("Card Settings", systemImage: "slider.horizontal.3")
            }
        })
        .overlay {
            if docs.isEmpty {
                ContentUnavailableView("Nothing in the Space",
                                       systemImage: "circle.hexagongrid",
                                       description: Text("Choose a community folder in the library window."))
            }
        }
        .sheet(isPresented: $showingSettings) { cardSettings }
    }

    private func cardFace(for doc: LiquidDoc) -> some View {
        let isSelected = doc.id == selectedDocID
        return VStack(spacing: 5) {
            Text(doc.title)
                .font(AppFonts.body(15, weight: .semibold))
                .lineLimit(maxTitleLines)
            Text(doc.displayAuthor)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(maxAuthorLines)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 190)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
        )
    }

    // MARK: Settings

    private var cardSettings: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Title: up to \(maxTitleLines) \(maxTitleLines == 1 ? "line" : "lines")",
                            value: $maxTitleLines, in: 1...6)
                    Stepper("Author: up to \(maxAuthorLines) \(maxAuthorLines == 1 ? "line" : "lines")",
                            value: $maxAuthorLines, in: 1...4)
                } header: {
                    Text("Cards")
                } footer: {
                    Text("Cards show the document's title, then its author, on both faces. Double-tap any card to open the full article.")
                }
            }
            .toolbar {
                Button("Done") { showingSettings = false }
            }
        }
        .frame(width: 420, height: 300)
    }
}

// MARK: - Concept Space (visionOS)

/// Unified node in the Concept Space — either a concept card or a document
/// card that orbits the selected concept.
struct ConceptSpaceNode: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case concept(MergedConcept)
        case document(docID: String, forConceptID: String)
    }
    let id: String
    var kind: Kind
}

/// The Concept Space: all library concepts as draggable 3D cards in a
/// volume. Single-tap reveals connection lines and document orbit cards;
/// double-tap opens the full concept sheet. Layout persists per room.
struct ConceptSpatialView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var overrides = ConceptOverrideStore()
    @State private var selectedConceptID: String?
    @State private var openedConcept: MergedConcept?
    @AppStorage("currentConceptRoom") private var currentRoom = "Default"

    private var concepts: [MergedConcept] {
        var merged = ConceptAggregator.aggregate(from: Array(model.index.byID.values))
        // Merge AI-extracted paper topics from macOS analysis, read from the shared
        // _publication-analyses.json in the community folder.
        var byKey: [String: Int] = Dictionary(uniqueKeysWithValues: merged.enumerated().map { ($1.id, $0) })
        for (recordID, topics) in model.allPaperTopics {
            guard let entry = model.index.byID[recordID] else { continue }
            for topic in topics where !topic.isEmpty {
                let key = MergedConcept.key(for: topic)
                if let idx = byKey[key] {
                    if !merged[idx].sourceDocIDs.contains(entry.doc.id) {
                        merged[idx].sourceDocIDs.append(entry.doc.id)
                    }
                } else {
                    let concept = MergedConcept(
                        id: key,
                        name: MergedConcept.displayName(forKey: key),
                        aiDescription: "",
                        userDefinition: nil,
                        category: "AI Topics",
                        citationIdentifiers: [],
                        urls: [],
                        sourceDocIDs: [entry.doc.id],
                        relatedConceptIDs: [])
                    byKey[key] = merged.count
                    merged.append(concept)
                }
            }
        }
        return merged.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // Concepts worked out once per pass (8 Dec 2026): each read of
    // `concepts` aggregates the whole library and sorts it, and a pass read
    // it five times.
    private func items(_ concepts: [MergedConcept]) -> [ConceptSpaceNode] {
        var nodes = concepts.map { ConceptSpaceNode(id: "c_" + $0.id, kind: .concept($0)) }
        if let selID = selectedConceptID,
           let concept = concepts.first(where: { $0.id == selID }) {
            for docID in concept.sourceDocIDs {
                nodes.append(ConceptSpaceNode(id: "d_\(docID)_\(selID)",
                                              kind: .document(docID: docID, forConceptID: selID)))
            }
        }
        return nodes
    }

    private func connections(_ concepts: [MergedConcept]) -> [SpatialCardConnection] {
        guard let selID = selectedConceptID,
              let concept = concepts.first(where: { $0.id == selID })
        else { return [] }
        var result: [SpatialCardConnection] = []
        let conceptIDs = Set(concepts.map(\.id))
        for relatedID in concept.relatedConceptIDs where conceptIDs.contains(relatedID) {
            result.append(SpatialCardConnection(
                from: "c_" + selID, to: "c_" + relatedID,
                fromColor: XRColourRoles.ksConcept.color(opacity: 0.55), toColor: XRColourRoles.ksConcept.color(opacity: 0.28)))
        }
        for docID in concept.sourceDocIDs {
            result.append(SpatialCardConnection(
                from: "c_" + selID, to: "d_\(docID)_\(selID)",
                fromColor: XRColourRoles.ksDocument.color(opacity: 0.45), toColor: XRColourRoles.ksDocument.color(opacity: 0.22)))
        }
        return result
    }

    private var layoutName: String { "ConceptSpace-\(currentRoom)" }

    var body: some View {
        let concepts = self.concepts
        SpatialCardPlane(
            layoutName: layoutName,
            items: items(concepts),
            countNoun: "concepts",
            seed: .grid(spacing: CGSize(width: 180, height: 120)),
            connections: connections(concepts),
            onOpen: { node in
                switch node.kind {
                case .concept(let c): openedConcept = c
                case .document(let docID, _): openWindow(id: "reader", value: docID)
                }
            },
            onSelect: { node in
                if case .concept(let c) = node.kind {
                    selectedConceptID = selectedConceptID == c.id ? nil : c.id
                }
            },
            cardFace: { node in conceptCard(for: node) },
            extraOrnament: { ConceptRoomPicker(currentRoom: $currentRoom) }
        )
        .sheet(item: $openedConcept) { c in
            ConceptInfoSheet(concept: c, overrides: overrides)
                .environment(model)
        }
        .overlay {
            if concepts.isEmpty {
                ContentUnavailableView {
                    Label("No Concepts", systemImage: "sparkles.rectangle.stack")
                } description: {
                    Text("AI-extracted concepts from your EPUBs appear here. Open a journal and run AI Analyse.")
                }
            }
        }
    }

    @ViewBuilder
    private func conceptCard(for node: ConceptSpaceNode) -> some View {
        switch node.kind {
        case .concept(let c):
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(.yellow).font(.system(size: 13))
                    Text(c.name).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                }
                if let cat = overrides.category(for: c.id) ?? c.category {
                    Text(cat).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                if !c.aiDescription.isEmpty {
                    Text(c.aiDescription)
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(3)
                }
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    Image(systemName: "doc.text").font(.system(size: 10))
                    Text("\(c.sourceDocIDs.count)").font(.system(size: 10))
                }
                .foregroundStyle(selectedConceptID == c.id ? XRColourRoles.ksConcept.color(opacity: 0.8) : Color.secondary)
            }
            .padding(10)
            .frame(width: 160, height: 100)
            .background(selectedConceptID == c.id ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.thinMaterial))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selectedConceptID == c.id
                                  ? XRColourRoles.ksConcept.color(opacity: 0.65) : Color.clear, lineWidth: 2))

        case .document(let docID, _):
            if let entry = model.index.byID[docID] {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.doc.title)
                        .font(.system(size: 12, weight: .medium)).lineLimit(2)
                    Text(entry.doc.displayAuthor)
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(8)
                .frame(width: 140, height: 72)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(XRColourRoles.ksDocument.color(opacity: 0.4), lineWidth: 1))
            } else {
                Color.clear.frame(width: 140, height: 72)
            }
        }
    }
}

/// Full concept detail sheet, shown on double-tap in the Concept Space.
struct ConceptInfoSheet: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let concept: MergedConcept
    let overrides: ConceptOverrideStore
    @State private var definitionText = ""

    var body: some View {
        NavigationStack {
            Form {
                if let cat = overrides.category(for: concept.id) ?? concept.category {
                    Section("Category") { Label(cat, systemImage: "tag") }
                }
                if !concept.aiDescription.isEmpty {
                    Section("AI Description") { Text(concept.aiDescription) }
                }
                Section("Your Definition") {
                    TextField("Add your definition…", text: $definitionText, axis: .vertical)
                        .lineLimit(3...)
                        .onChange(of: definitionText) {
                            overrides.set(definition: definitionText, for: concept.id)
                        }
                }
                if !concept.sourceDocIDs.isEmpty {
                    Section("Documents (\(concept.sourceDocIDs.count))") {
                        ForEach(concept.sourceDocIDs, id: \.self) { docID in
                            if let entry = model.index.byID[docID] {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.doc.title)
                                        Text(entry.doc.displayAuthor)
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Open in Hallway") {
                                        model.openDocIDs.insert(docID)
                                        model.readingDeskDocID = docID
                                        dismiss()
                                    }
                                    .buttonStyle(.bordered).controlSize(.small)
                                }
                            }
                        }
                    }
                }
                if !concept.relatedConceptIDs.isEmpty {
                    Section("Related Concepts") {
                        ForEach(concept.relatedConceptIDs.prefix(12), id: \.self) { key in
                            Label(MergedConcept.displayName(forKey: key), systemImage: "lightbulb")
                        }
                    }
                }
            }
            .navigationTitle(concept.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
        .frame(minWidth: 440, minHeight: 500)
        .onAppear { definitionText = overrides.definition(for: concept.id) ?? "" }
    }
}

/// Location picker in the Concept Space ornament: saves layouts per named
/// room so a different arrangement can live at work, home, or a coffee shop.
struct ConceptRoomPicker: View {
    @Binding var currentRoom: String
    @AppStorage("conceptSpaceRooms") private var roomsRaw = "Default"
    @State private var addingRoom = false
    @State private var newRoomName = ""

    private var rooms: [String] {
        roomsRaw.components(separatedBy: "|").filter { !$0.isEmpty }
    }

    var body: some View {
        Menu("📍 \(currentRoom)") {
            ForEach(rooms, id: \.self) { room in
                Button(room) { currentRoom = room }
            }
            Divider()
            Button("Add Location…") { addingRoom = true }
        }
        .menuStyle(.button)
        .alert("New Location", isPresented: $addingRoom) {
            TextField("Location name", text: $newRoomName)
            Button("Add") {
                let name = newRoomName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, !rooms.contains(name) else { return }
                roomsRaw = (rooms + [name]).joined(separator: "|")
                currentRoom = name
                newRoomName = ""
            }
            Button("Cancel", role: .cancel) { newRoomName = "" }
        }
    }
}
#endif
