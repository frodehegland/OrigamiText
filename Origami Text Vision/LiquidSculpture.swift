//
//  LiquidSculpture.swift
//  Origami Text Vision
//
//  The Sculpture (6 Dec 2026, Frode: "consider it a variation on the cube,
//  with interactions like the map, where items will have a central core and
//  will extend from it, with many different ways to view it but some items
//  can float in space but that is a special mode"). Step 2 of
//  LIQUID-SPACE-ARCHITECTURE.md.
//
//  One object in the room, as a cube is: a holder under Liquid Space's own
//  root, summoned before the reader from the Tray and furled again. At its
//  centre the CORE — a glass sphere, the Space's title over it, its
//  controls under it; pinched and drawn, the whole sculpture goes with the
//  hand. Every entry extends from the core: a card on a thin line from it,
//  laid round the core on a sphere, kinds kept together (Radial) — or where
//  the reader's hand put it (the Sculpted place, kept, never moved by
//  anything but the hand; Return All to Radial lets every place go, with
//  Undo). Cards read from either side. A pinch on a card chooses it: Open
//  and Take Out stand under it — a pinch never opens anything on its own,
//  as in Author's Map. Step Back puts the rest of the room away while it
//  stands.
//
//  Kept in `sculptures/main.json` in Liquid Space's folder and its mirror:
//  the hand-placed places (metres about the core) and the sculpture's
//  scale, newest wins.
//

#if os(visionOS)
import SwiftUI
import RealityKit

@MainActor
@Observable
final class LiquidSculpture {
    static let shared = LiquidSculpture()

    /// At most this many cards stand live (a room crashed at ~900 live
    /// attachments); the newest first.
    static let cardLimit = 150
    static let entryPrefix = "liquidEntry:"
    static let coreName = "liquidCore"

    private(set) var isShowing = false
    /// The chosen card, if any.
    private(set) var chosen: String?
    /// Whether the rest of the room has stepped back.
    private(set) var steppedBack = false
    /// Hand-placed places, about the core, in metres.
    private(set) var placed: [String: SIMD3<Float>] = [:]
    private(set) var scale: Float = 1
    /// What Return All to Radial let go, for Undo.
    private(set) var undoPlaced: [String: SIMD3<Float>]?

    @ObservationIgnored private var holder: Entity?
    @ObservationIgnored private var cards: [String: Entity] = [:]
    @ObservationIgnored private var lines: [String: ModelEntity] = [:]
    @ObservationIgnored private var dragStart: [String: SIMD3<Float>] = [:]
    @ObservationIgnored private var tick: EventSubscription?

    /// Where the reader's head is, and the room put away or back — set by
    /// the room.
    @ObservationIgnored var headPosition: () -> SIMD3<Float>? = { nil }
    @ObservationIgnored var stepBackRoom: (Bool) -> Void = { _ in }

    private init() {}

    func install(in content: RealityViewContent) {
        tick = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.showFacingSides() }
        }
    }

    // MARK: Summoning

    func toggle(head: (position: SIMD3<Float>, forward: SIMD3<Float>)?) {
        isShowing ? furl() : stand(head: head)
    }

    /// The sculpture before the reader: a metre ahead, a hand below the eyes.
    func stand(head: (position: SIMD3<Float>, forward: SIMD3<Float>)?) {
        guard !isShowing else { return }
        readKept()
        let holder = Entity()
        holder.name = "liquidSculpture"
        var forward = head?.forward ?? [0, 0, -1]
        forward.y = 0
        forward = simd_length(forward) > 1e-3 ? simd_normalize(forward) : [0, 0, -1]
        let at = (head?.position ?? [0, 1.5, 0]) + forward * 1.0 + [0, -0.1, 0]
        holder.position = at
        holder.orientation = simd_quatf(angle: atan2(-forward.x, -forward.z), axis: [0, 1, 0])
        holder.scale = SIMD3<Float>(repeating: scale)
        LiquidSpace.shared.root.addChild(holder)
        self.holder = holder
        isShowing = true
        buildCore()
        rebuild()
    }

    /// Folded away, the room brought back if it stepped back.
    func furl() {
        guard isShowing else { return }
        writeKept()
        if steppedBack { stepBack(false) }
        holder?.removeFromParent()
        holder = nil
        cards = [:]
        lines = [:]
        chosen = nil
        isShowing = false
    }

    func stepBack(_ on: Bool) {
        steppedBack = on
        stepBackRoom(on)
    }

    // MARK: Building

    private func buildCore() {
        guard let holder else { return }
        var glass = PhysicallyBasedMaterial()
        glass.baseColor = .init(tint: UIColor(red: 0.75, green: 0.88, blue: 1, alpha: 1))
        glass.roughness = 0.05
        glass.clearcoat = .init(floatLiteral: 1)
        glass.blending = .transparent(opacity: 0.45)
        let core = ModelEntity(mesh: .generateSphere(radius: 0.045), materials: [glass])
        core.name = Self.coreName
        core.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.05)]))
        core.components.set(InputTargetComponent())
        core.components.set(HoverEffectComponent())
        holder.addChild(core)
        let title = Entity()
        title.name = "liquidCoreTitle"
        title.components.set(ViewAttachmentComponent(rootView: LiquidCoreTitle()))
        title.components.set(BillboardComponent())
        title.position = [0, 0.085, 0]
        holder.addChild(title)
        let controls = Entity()
        controls.name = "liquidCoreControls"
        controls.components.set(ViewAttachmentComponent(rootView: LiquidCoreControls()))
        controls.components.set(BillboardComponent())
        controls.position = [0, -0.1, 0]
        holder.addChild(controls)
    }

    /// The cards stood again from the entries: new ones made, gone ones
    /// taken away, every one at its place.
    func rebuild() {
        guard let holder, isShowing else { return }
        let entries = Array(LiquidSpace.shared.shown.prefix(Self.cardLimit))
        let wanted = Set(entries.map(\.id))
        for (id, card) in cards where !wanted.contains(id) {
            card.removeFromParent()
            cards[id] = nil
            lines.removeValue(forKey: id)?.removeFromParent()
        }
        let radial = Self.radial(entries)
        for entry in entries {
            let card = cards[entry.id] ?? makeCard(entry)
            if card.parent == nil { holder.addChild(card) }
            cards[entry.id] = card
            card.position = placed[entry.id] ?? radial[entry.id] ?? .zero
            layLine(entry.id)
        }
    }

    /// Round the core on a sphere — the kinds kept together along its
    /// spiral, documents first — wider the more there are.
    static func radial(_ entries: [LiquidEntry]) -> [String: SIMD3<Float>] {
        let order = ["document", "concept", "passage", "place", "note", "person", "dataset", "picture", "link"]
        let sorted = entries.sorted { a, b in
            let ia = order.firstIndex(of: a.content.type) ?? order.count
            let ib = order.firstIndex(of: b.content.type) ?? order.count
            return ia != ib ? ia < ib : a.added < b.added
        }
        let n = max(sorted.count, 1)
        let radius = 0.3 + 0.025 * Float(n).squareRoot()
        let golden = Float.pi * (3 - Float(5).squareRoot())
        var out: [String: SIMD3<Float>] = [:]
        for (i, entry) in sorted.enumerated() {
            // From near the top to near the bottom, never quite at the poles.
            let y = 1 - (Float(i) + 0.5) / Float(n) * 2
            let r = (1 - y * y).squareRoot()
            let theta = golden * Float(i)
            out[entry.id] = SIMD3<Float>(cos(theta) * r, y * 0.8, sin(theta) * r) * radius
        }
        return out
    }

    private func makeCard(_ entry: LiquidEntry) -> Entity {
        let card = Entity()
        card.name = Self.entryPrefix + entry.id
        // A face each way, the one toward the reader shown.
        for (name, turn) in [("front", simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)),
                             ("back", simd_quatf(angle: .pi, axis: [0, 1, 0]))] {
            let face = Entity()
            face.name = name
            face.orientation = turn
            face.components.set(ViewAttachmentComponent(rootView: LiquidEntryCard(id: entry.id)))
            face.isEnabled = name == "front"
            card.addChild(face)
        }
        card.components.set(CollisionComponent(shapes: [.generateBox(size: [0.17, 0.06, 0.012])]))
        card.components.set(InputTargetComponent())
        // Its verbs, under it — outside its hit box, so they take the pinch.
        let verbs = Entity()
        verbs.name = "verbs"
        verbs.components.set(ViewAttachmentComponent(rootView: LiquidEntryVerbs(id: entry.id)))
        verbs.position = [0, -0.06, 0.004]
        verbs.isEnabled = false
        card.addChild(verbs)
        return card
    }

    /// The thin line from the core to an entry, from its surface to the card.
    private func layLine(_ id: String) {
        guard let holder, let card = cards[id] else { return }
        let end = card.position
        let length = simd_length(end)
        guard length > 0.06 else { lines[id]?.isEnabled = false; return }
        let line = lines[id] ?? {
            var material = UnlitMaterial(color: .white)
            material.blending = .transparent(opacity: 0.35)
            let made = ModelEntity(mesh: .generateCylinder(height: 1, radius: 0.0008), materials: [material])
            holder.addChild(made)
            lines[id] = made
            return made
        }()
        line.isEnabled = true
        let direction = end / length
        let from = direction * 0.045
        line.position = (from + end) / 2
        line.scale = [1, length - 0.045, 1]
        line.orientation = simd_quatf(from: [0, 1, 0], to: direction)
    }

    /// Each card shows the face toward the reader (the edge titles' way).
    private func showFacingSides() {
        guard isShowing, let head = headPosition() else { return }
        for card in cards.values {
            let facing = simd_dot(card.convert(direction: [0, 0, 1], to: nil),
                                  head - card.position(relativeTo: nil)) >= 0
            for face in card.children where face.name == "front" || face.name == "back" {
                let show = (face.name == "front") == facing
                if face.isEnabled != show { face.isEnabled = show }
            }
        }
    }

    // MARK: The hands

    func owns(_ entity: Entity) -> Bool {
        entity.name == Self.coreName || entity.name.hasPrefix(Self.entryPrefix)
    }

    /// A card or the core drawn by the hand: a card to its own place (kept),
    /// the core taking the whole sculpture.
    func drag(_ entity: Entity, travel: SIMD3<Float>) {
        guard let holder else { return }
        if entity.name == Self.coreName {
            let start = dragStart[Self.coreName] ?? holder.position(relativeTo: nil)
            dragStart[Self.coreName] = start
            holder.setPosition(start + travel, relativeTo: nil)
            return
        }
        guard entity.name.hasPrefix(Self.entryPrefix) else { return }
        let id = String(entity.name.dropFirst(Self.entryPrefix.count))
        guard let card = cards[id] else { return }
        let start = dragStart[id] ?? card.position
        dragStart[id] = start
        // The hand's travel in the sculpture's own space (its turn and size).
        let local = holder.convert(position: travel, from: nil) - holder.convert(position: .zero, from: nil)
        card.position = start + local
        layLine(id)
    }

    func endDrag(_ entity: Entity) {
        if entity.name == Self.coreName {
            dragStart[Self.coreName] = nil
            return
        }
        guard entity.name.hasPrefix(Self.entryPrefix) else { return }
        let id = String(entity.name.dropFirst(Self.entryPrefix.count))
        dragStart[id] = nil
        if let card = cards[id] {
            placed[id] = card.position
            undoPlaced = nil
            writeKept()
        }
    }

    /// A pinch on a card: chosen, its verbs under it — or let go.
    func tap(_ entity: Entity) {
        guard entity.name.hasPrefix(Self.entryPrefix) else { return }
        let id = String(entity.name.dropFirst(Self.entryPrefix.count))
        choose(chosen == id ? nil : id)
    }

    func choose(_ id: String?) {
        if let chosen { cards[chosen]?.findEntity(named: "verbs")?.isEnabled = false }
        chosen = id
        if let id { cards[id]?.findEntity(named: "verbs")?.isEnabled = true }
    }

    /// The fists' carry: the sculpture goes with the room.
    func carry(by delta: SIMD3<Float>) {
        guard let holder else { return }
        holder.setPosition(holder.position(relativeTo: nil) + delta, relativeTo: nil)
    }

    func resize(by factor: Float) {
        scale = min(max(scale * factor, 0.3), 4)
        holder?.scale = SIMD3<Float>(repeating: scale)
        writeKept()
    }

    /// Every hand-placed place let go — the radial again, Undo for a moment.
    func returnAllToRadial() {
        undoPlaced = placed
        placed = [:]
        rebuild()
        writeKept()
    }

    func undoReturn() {
        guard let undo = undoPlaced else { return }
        placed = undo
        undoPlaced = nil
        rebuild()
        writeKept()
    }

    // MARK: Kept

    private struct Kept: Codable {
        var placed: [String: [Float]]
        var scale: Float
        var modified: Date
    }

    private static let fileName = "sculptures/main.json"

    private func readKept() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        func read(_ folder: URL) -> Kept? {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(Self.fileName)) else { return nil }
            return try? decoder.decode(Kept.self, from: data)
        }
        var best = read(LiquidSpace.mirrorFolder)
        if let shared = LiquidSpace.shared.community() {
            let scoped = shared.startAccessingSecurityScopedResource()
            defer { if scoped { shared.stopAccessingSecurityScopedResource() } }
            if let theirs = read(LiquidSpace.folder(in: shared)), theirs.modified > (best?.modified ?? .distantPast) {
                best = theirs
            }
        }
        guard let best else { return }
        placed = best.placed.compactMapValues { $0.count == 3 ? SIMD3<Float>($0[0], $0[1], $0[2]) : nil }
        scale = min(max(best.scale, 0.3), 4)
    }

    private func writeKept() {
        let kept = Kept(placed: placed.mapValues { [$0.x, $0.y, $0.z] }, scale: scale, modified: .now)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(kept) else { return }
        let shared = LiquidSpace.shared.community()
        Task.detached(priority: .utility) {
            func save(_ folder: URL) {
                let file = folder.appendingPathComponent(LiquidSculpture.fileName)
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
            save(LiquidSpace.mirrorFolder)
            if let shared {
                let scoped = shared.startAccessingSecurityScopedResource()
                defer { if scoped { shared.stopAccessingSecurityScopedResource() } }
                save(LiquidSpace.folder(in: shared))
            }
        }
    }
}

// MARK: - The views

/// The Space's title over the core.
private struct LiquidCoreTitle: View {
    var body: some View {
        VStack(spacing: 2) {
            Text("My Liquid Space").font(.system(size: 20, weight: .semibold))
            Text("\(LiquidSpace.shared.shown.count) entries")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassBackgroundEffect(in: Capsule())
    }
}

/// The sculpture's own controls, under the core.
private struct LiquidCoreControls: View {
    var body: some View {
        let sculpture = LiquidSculpture.shared
        HStack(spacing: 8) {
            Button { sculpture.resize(by: 1 / 1.25) } label: { Image(systemName: "minus") }
                .help("Smaller")
            Button { sculpture.resize(by: 1.25) } label: { Image(systemName: "plus") }
                .help("Larger")
            Button(sculpture.steppedBack ? "Bring Room Back" : "Step Back") {
                sculpture.stepBack(!sculpture.steppedBack)
            }
            if sculpture.undoPlaced != nil {
                Button("Undo") { sculpture.undoReturn() }
            } else {
                Button("Return All to Radial") { sculpture.returnAllToRadial() }
                    .disabled(sculpture.placed.isEmpty)
            }
            Button { sculpture.furl() } label: { Image(systemName: "xmark") }
                .help("Furl the sculpture")
        }
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .padding(8)
        .glassBackgroundEffect(in: Capsule())
    }
}

/// One entry standing in the sculpture.
private struct LiquidEntryCard: View {
    let id: String
    var body: some View {
        let entry = LiquidSpace.shared.entries.first { $0.id == id }
        let chosen = LiquidSculpture.shared.chosen == id
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: entry?.symbol ?? "circle")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.map { $0.content.type == "passage" ? "\u{201C}\($0.title)\u{201D}" : $0.title } ?? "")
                    .font(.system(size: 13, weight: entry?.content.type == "passage" ? .regular : .semibold))
                    .lineLimit(3)
                if let detail = entry?.detail, !detail.isEmpty {
                    Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 220, alignment: .leading)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(chosen ? Color.accentColor : .white.opacity(0.25), lineWidth: chosen ? 2 : 1))
    }
}

/// A chosen entry's verbs: open where it came from, or take it out.
private struct LiquidEntryVerbs: View {
    let id: String
    var body: some View {
        HStack(spacing: 6) {
            Button("Open") {
                if let entry = LiquidSpace.shared.entries.first(where: { $0.id == id }) {
                    LiquidSpace.shared.unfurl(entry)
                }
            }
            Button("Take Out") {
                LiquidSculpture.shared.choose(nil)
                LiquidSpace.shared.remove(id)
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.mini)
        .padding(6)
        .glassBackgroundEffect(in: Capsule())
    }
}
#endif
