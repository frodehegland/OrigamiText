//
//  ReadingChandelier.swift
//  Origami Text Vision
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  The knowledge chandelier an author hung in Author for visionOS (26 Nov
//  2026, after Eric): carried in the EPUB as a map view's
//  `diagram.chandelier`, hung here again under the reader's own ceiling —
//  the paper's sections and concepts on lines, from the ceiling or from
//  the pendant each belongs under, about 1.4 m in front of the reader.
//  The reader can turn it, raise or lower it, and bring it to where they
//  stand; a pendant tapped opens its words. The author's arrangement is
//  never changed.
//

import SwiftUI
import RealityKit
import simd

@MainActor
final class ReadingChandelier {

    /// Asked for from a reading's foot bar.
    struct Request: Equatable {
        let docID: String
        /// The view's index in the document's layouts; nil: put away.
        let layoutIndex: Int?
        let stamp = UUID()
    }

    private var root: Entity?
    private var subscription: EventSubscription?
    private(set) var shownDocID: String?

    /// The room's head pose and ceiling, from the Map's own trackers.
    var headPose: () -> (position: SIMD3<Float>, forward: SIMD3<Float>)? = { nil }
    var ceilingHeight: () -> Float? = { nil }

    private var chandelier: LiquidDoc.Layout.Chandelier?
    private var pendants: [String: Entity] = [:]
    private var lines: [String: ModelEntity] = [:]
    private var bar: Entity?
    private var rose: ModelEntity?
    private var crown: SIMD3<Float> = .zero
    private var turn: Float = 0
    /// One size for every pendant, from the first one measured.
    private var unit: Float?
    private var needsLines = true

    private static let conceptHeight: Float = 0.045
    private static let sectionHeight: Float = 0.06

    func install(in content: RealityViewContent) {
        guard root == nil else { return }
        let made = Entity()
        made.name = "reading.chandelier"
        made.isEnabled = false
        content.add(made)
        root = made
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    // MARK: Hanging it

    func handle(_ request: Request?, model: VisionModel) {
        guard let request else { return }
        guard let index = request.layoutIndex, let doc = model.document(request.docID),
              doc.layouts.indices.contains(index), let hung = doc.layouts[index].chandelier else {
            close()
            return
        }
        let others = doc.layouts.enumerated().filter { $0.element.chandelier != nil }
            .map { (index: $0.offset, name: $0.element.name) }
        show(hung, name: doc.layouts[index].name, doc: doc, docID: request.docID, others: others, model: model)
    }

    func close() {
        root?.children.removeAll()
        root?.isEnabled = false
        pendants = [:]
        lines = [:]
        bar = nil
        rose = nil
        chandelier = nil
        shownDocID = nil
    }

    private func show(_ hung: LiquidDoc.Layout.Chandelier, name: String, doc: LiquidDoc, docID: String,
                      others: [(index: Int, name: String)], model: VisionModel) {
        close()
        guard let root else { return }
        shownDocID = docID
        unit = nil
        needsLines = true
        placeCrown()

        // The reader's ceiling lower than the author's: the whole raised by
        // the difference, so it never hangs into the floor — the drops
        // between pendants kept.
        var adjusted = hung
        let shift = max(0, Float(hung.ceiling) - crown.y)
        let top = Float(hung.pendants.map(\.drop).min() ?? 0)
        let lift = Double(min(shift, max(0, top - 0.15)))
        for index in adjusted.pendants.indices { adjusted.pendants[index].drop -= lift }
        chandelier = adjusted

        let ids = Set(adjusted.pendants.map(\.id))
        for pendant in adjusted.pendants {
            let words = Self.words(for: pendant, in: doc)
            let entity = Entity()
            entity.name = "reading.chandelier.pendant." + pendant.id
            entity.components.set(ViewAttachmentComponent(rootView: ChandelierPendantLabel(
                title: words.title, detail: words.detail, isSection: pendant.kind == "section")))
            entity.components.set(BillboardComponent())
            entity.isEnabled = false
            root.addChild(entity)
            pendants[pendant.id] = entity
            // What hung from a pendant this book doesn't carry hangs from
            // the ceiling instead.
            if let parent = pendant.hangsFrom, !ids.contains(parent),
               let at = chandelier?.pendants.firstIndex(where: { $0.id == pendant.id }) {
                chandelier?.pendants[at].hangsFrom = nil
            }
        }

        let disc = ModelEntity(mesh: .generateCylinder(height: 0.012, radius: 0.07),
                               materials: [UnlitMaterial(color: UIColor(white: 0.85, alpha: 0.9))])
        root.addChild(disc)
        rose = disc

        let controls = Entity()
        controls.components.set(ViewAttachmentComponent(rootView: ChandelierControls(
            name: name, others: others,
            choose: { [weak model] index in
                model?.chandelierRequest = Request(docID: docID, layoutIndex: index)
            },
            turn: { [weak self] degrees in self?.turnBy(degrees) },
            raise: { [weak self] metres in self?.raise(by: metres) },
            here: { [weak self] in self?.bringHere() },
            close: { [weak model] in model?.chandelierRequest = Request(docID: docID, layoutIndex: nil) })))
        controls.components.set(BillboardComponent())
        root.addChild(controls)
        bar = controls
        root.isEnabled = true
    }

    /// A pendant's words: a concept's name and definition, a section's
    /// heading and its first lines.
    private static func words(for pendant: LiquidDoc.Layout.Chandelier.Pendant,
                              in doc: LiquidDoc) -> (title: String, detail: String) {
        if pendant.kind == "section" {
            let body = doc.body ?? []
            let wanted = [pendant.ref, "H-" + pendant.ref]
            guard let index = body.firstIndex(where: { paragraph in
                paragraph.effectiveHeading != nil
                    && wanted.contains { paragraph.id == $0 || paragraph.id.hasSuffix("#" + $0) }
            }) else { return ("Section", "") }
            var detail = ""
            for paragraph in body[(index + 1)...] {
                if paragraph.effectiveHeading != nil || detail.count > 360 { break }
                detail += (detail.isEmpty ? "" : " ") + paragraph.displayText
            }
            return (body[index].displayText, String(detail.prefix(420)))
        }
        guard let concept = doc.concepts.first(where: { $0.id == pendant.ref }) else { return ("Concept", "") }
        return (concept.name, concept.userDefinition ?? concept.description)
    }

    /// 1.4 m in front of the reader, under their ceiling — never higher
    /// than 1.6 m over the head, nor lower than half a metre over it.
    private func placeCrown() {
        guard let pose = headPose() else { return }
        var forward = SIMD3<Float>(pose.forward.x, 0, pose.forward.z)
        forward = simd_length(forward) > 0.01 ? simd_normalize(forward) : [0, 0, -1]
        let found = ceilingHeight() ?? 2.6
        let ceiling = min(max(found, pose.position.y + 0.5), pose.position.y + 1.6)
        let middle = pose.position + forward * 1.4
        crown = SIMD3<Float>(middle.x, ceiling, middle.z)
        // Its +z toward the reader.
        turn = atan2(-forward.x, -forward.z)
        needsLines = true
    }

    private var rotation: simd_quatf { simd_quatf(angle: turn, axis: [0, 1, 0]) }

    func turnBy(_ degrees: Float) {
        turn += degrees * .pi / 180
        needsLines = true
    }

    func raise(by metres: Float) {
        guard var hung = chandelier else { return }
        let top = Float(hung.pendants.map(\.drop).min() ?? 0)
        let change = Double(min(metres, top - 0.15))
        guard abs(change) > 0.001 else { return }
        for index in hung.pendants.indices { hung.pendants[index].drop -= change }
        chandelier = hung
        needsLines = true
    }

    func bringHere() { placeCrown() }

    // MARK: Each frame

    private func tick() {
        guard let chandelier, let root, root.isEnabled else { return }
        // Sized once the first pendant can be measured.
        if unit == nil {
            for pendant in chandelier.pendants {
                guard let entity = pendants[pendant.id] else { continue }
                let height = entity.visualBounds(relativeTo: entity).extents.y
                guard height > 0.0001 else { continue }
                unit = (pendant.kind == "section" ? Self.sectionHeight : Self.conceptHeight) / height
                break
            }
            guard unit != nil else { return }
            needsLines = true
        }
        guard needsLines, let unit else { return }
        needsLines = false

        var tops: [String: SIMD3<Float>] = [:]
        var bottoms: [String: SIMD3<Float>] = [:]
        for pendant in chandelier.pendants {
            guard let entity = pendants[pendant.id] else { continue }
            let nominal = pendant.kind == "section" ? Self.sectionHeight : Self.conceptHeight
            let position = crown + rotation.act([Float(pendant.x), -Float(pendant.drop), Float(pendant.z)])
            let height = entity.visualBounds(relativeTo: entity).extents.y * unit
            // It grows down from its top as its words open.
            let top = position.y + nominal / 2
            entity.position = SIMD3<Float>(position.x, top - height / 2, position.z)
            entity.scale = SIMD3<Float>(repeating: unit)
            entity.isEnabled = true
            tops[pendant.id] = SIMD3<Float>(position.x, top, position.z)
            bottoms[pendant.id] = SIMD3<Float>(position.x, top - height, position.z)
        }
        for pendant in chandelier.pendants {
            guard let lower = tops[pendant.id] else { continue }
            let upper = pendant.hangsFrom.flatMap { bottoms[$0] }
                ?? crown + rotation.act([Float(pendant.x), 0, Float(pendant.z)])
            drawLine(pendant.id, from: upper, to: lower)
        }
        rose?.position = crown

        // The controls: toward the reader, a little under the eye.
        if let bar, let pose = headPose() {
            var toward = pose.position - crown
            toward.y = 0
            toward = simd_length(toward) > 0.01 ? simd_normalize(toward) : rotation.act([0, 0, 1])
            let reach = chandelier.pendants.map { simd_length(SIMD2<Float>(Float($0.x), Float($0.z))) }.max() ?? 0.4
            let distance = simd_length(SIMD2<Float>(pose.position.x - crown.x, pose.position.z - crown.z))
            var place = crown + toward * min(reach + 0.3, max(0.3, distance - 0.45))
            place.y = pose.position.y - 0.42
            bar.position = place
            bar.scale = SIMD3<Float>(repeating: unit * 0.9)
        }
    }

    /// Its words opened or closed: the lines follow its new height.
    func relayout() { needsLines = true }

    private func drawLine(_ id: String, from upper: SIMD3<Float>, to lower: SIMD3<Float>) {
        guard let root else { return }
        let line: ModelEntity
        if let existing = lines[id] {
            line = existing
        } else {
            line = ModelEntity(mesh: .generateCylinder(height: 1, radius: 0.0011),
                               materials: [UnlitMaterial(color: UIColor(white: 0.9, alpha: 0.75))])
            root.addChild(line)
            lines[id] = line
        }
        let span = upper - lower
        let length = simd_length(span)
        guard length > 0.001 else { line.isEnabled = false; return }
        line.transform = Transform(scale: [1, length, 1],
                                   rotation: simd_quatf(from: [0, 1, 0], to: span / length),
                                   translation: (upper + lower) / 2)
        line.isEnabled = true
    }
}

/// The room's Chandelier Sculpture (27 Nov 2026, Author's knowledge
/// chandelier brought to the Map): the room hangs its papers in a ring
/// from the ceiling, as Author hangs a document's sections; here, under
/// each paper on lines of its own, the concepts it names — a little apart
/// and staggered, following the paper wherever it is carried. A tap opens
/// a concept's definition.
@MainActor
final class RoomChandelierConcepts {

    struct Concept: Hashable {
        let title: String
        let detail: String
    }

    private var root: Entity?
    private var subscription: EventSubscription?
    private let cardQuery = EntityQuery(where: .has(EPUBNodeIDComponent.self))
    /// By paper (card) id.
    private var concepts: [String: [Concept]] = [:]
    private var pendants: [String: [Entity]] = [:]
    private var lines: [String: [ModelEntity]] = [:]
    /// Where each paper stood when its concepts were last hung.
    private var lastPlace: [String: SIMD3<Float>] = [:]
    /// How far below its middle each paper's lower edge hangs, measured
    /// now and then — a paper opening grows downward.
    private var drops: [String: (drop: Float, frame: Int)] = [:]
    private var unit: Float?
    private var frame = 0
    private var needsLayout = true

    private static let conceptHeight: Float = 0.045

    func install(in content: RealityViewContent) {
        guard root == nil else { return }
        let made = Entity()
        made.name = "room.chandelier.concepts"
        content.add(made)
        root = made
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.tick(scene: event.scene) }
        }
    }

    /// Each paper's concepts, by card id; empty when the room leaves the
    /// Chandelier.
    func hang(_ wanted: [String: [Concept]]) {
        guard wanted != concepts else { return }
        for id in Array(pendants.keys) where wanted[id] != concepts[id] { remove(id) }
        for (id, list) in wanted where pendants[id] == nil { make(id, list) }
        concepts = wanted
        needsLayout = true
    }

    /// A concept's words opened or closed: the lines follow its height.
    func relayout() { needsLayout = true }

    private func make(_ id: String, _ list: [Concept]) {
        guard let root else { return }
        var made: [Entity] = []
        var strings: [ModelEntity] = []
        for concept in list {
            let entity = Entity()
            entity.name = "room.chandelier.concept." + id
            entity.components.set(ViewAttachmentComponent(rootView: ChandelierPendantLabel(
                title: concept.title, detail: concept.detail, isSection: false)))
            entity.components.set(BillboardComponent())
            entity.isEnabled = false
            root.addChild(entity)
            made.append(entity)
            let line = ModelEntity(mesh: .generateCylinder(height: 1, radius: 0.0011),
                                   materials: [UnlitMaterial(color: UIColor(white: 0.9, alpha: 0.75))])
            line.isEnabled = false
            root.addChild(line)
            strings.append(line)
        }
        pendants[id] = made
        lines[id] = strings
    }

    private func remove(_ id: String) {
        pendants[id]?.forEach { $0.removeFromParent() }
        lines[id]?.forEach { $0.removeFromParent() }
        pendants[id] = nil
        lines[id] = nil
        lastPlace[id] = nil
        drops[id] = nil
    }

    private func hide(_ id: String) {
        pendants[id]?.forEach { $0.isEnabled = false }
        lines[id]?.forEach { $0.isEnabled = false }
        lastPlace[id] = nil
    }

    private func tick(scene: RealityKit.Scene) {
        frame &+= 1
        guard !pendants.isEmpty else { return }
        // One size for every concept, from the first one measured.
        if unit == nil {
            for entity in pendants.values.joined() {
                let height = entity.visualBounds(relativeTo: entity).extents.y
                guard height > 0.0001 else { continue }
                unit = Self.conceptHeight / height
                break
            }
            guard unit != nil else { return }
        }
        guard let unit else { return }
        let relayAll = needsLayout
        needsLayout = false
        var seen: Set<String> = []
        for card in scene.performQuery(cardQuery) {
            guard let id = card.components[EPUBNodeIDComponent.self]?.id, let hung = pendants[id] else { continue }
            guard card.isEnabledInHierarchy else { continue }
            seen.insert(id)
            let place = card.position(relativeTo: nil)
            var changed = relayAll
            if drops[id].map({ frame - $0.frame > 45 }) ?? true {
                let drop = max(place.y - card.visualBounds(relativeTo: nil).min.y, 0)
                if abs(drop - (drops[id]?.drop ?? -1)) > 0.001 { changed = true }
                drops[id] = (drop, frame)
            }
            if let last = lastPlace[id] {
                if simd_distance(last, place) > 0.001 { changed = true }
            } else {
                changed = true
            }
            guard changed else { continue }
            lastPlace[id] = place
            let bottom = place - SIMD3<Float>(0, drops[id]?.drop ?? 0, 0)
            let count = hung.count
            // Round the paper's foot, a little apart and staggered, as
            // Author hangs a section's concepts.
            let spread: Float = count == 1 ? 0 : 0.12
            for (index, entity) in hung.enumerated() {
                let angle = Float(index) / Float(max(count, 1)) * 2 * .pi
                let top = SIMD3<Float>(bottom.x + spread * sin(angle),
                                       bottom.y - 0.18 - Float(index % 2) * 0.09,
                                       bottom.z + spread * cos(angle))
                let height = entity.visualBounds(relativeTo: entity).extents.y * unit
                entity.position = SIMD3<Float>(top.x, top.y - height / 2, top.z)
                entity.scale = SIMD3<Float>(repeating: unit)
                entity.isEnabled = true
                if let line = lines[id]?[index] { draw(line, from: bottom, to: top) }
            }
        }
        // A paper out of sight this frame takes its concepts with it.
        for id in pendants.keys where !seen.contains(id) && lastPlace[id] != nil { hide(id) }
    }

    private func draw(_ line: ModelEntity, from upper: SIMD3<Float>, to lower: SIMD3<Float>) {
        let span = upper - lower
        let length = simd_length(span)
        guard length > 0.001 else { line.isEnabled = false; return }
        line.transform = Transform(scale: [1, length, 1],
                                   rotation: simd_quatf(from: [0, 1, 0], to: span / length),
                                   translation: (upper + lower) / 2)
        line.isEnabled = true
    }
}

/// One pendant: a section on a dark card, a concept on a capsule; a tap
/// opens its words below.
private struct ChandelierPendantLabel: View {
    let title: String
    let detail: String
    let isSection: Bool
    @State private var open = false

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.system(size: isSection ? 40 : 34, weight: isSection ? .semibold : .medium))
                .multilineTextAlignment(.center)
                .lineLimit(isSection ? 2 : 1)
                .frame(maxWidth: isSection ? 560 : 420)
                .fixedSize(horizontal: false, vertical: true)
            if open, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 24))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 520, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, isSection ? 30 : 26)
        .padding(.vertical, isSection ? 20 : 14)
        .modifier(PendantGround(isSection: isSection))
        .onTapGesture {
            open.toggle()
            ReadingChandelierRelayout.post()
        }
    }
}

/// A pendant's ground, lit when looked at.
private struct PendantGround: ViewModifier {
    let isSection: Bool

    func body(content: Content) -> some View {
        if isSection {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            content
                .background(shape.fill(.black.opacity(0.55)))
                .glassBackgroundEffect(in: shape)
                .contentShape(.hoverEffect, shape)
                .hoverEffect(.highlight)
        } else {
            // A concept: solid #2A2A2A under white words (3 Dec 2026, Frode:
            // a background and high-contrast text), not grey glass.
            content
                .background(Capsule().fill(Color(red: 0x2A / 255, green: 0x2A / 255, blue: 0x2A / 255)))
                .contentShape(.hoverEffect, Capsule())
                .hoverEffect(.highlight)
        }
    }
}

/// A pendant opened or closed: the chandelier redraws its lines.
enum ReadingChandelierRelayout {
    static let name = Notification.Name("ReadingChandelierRelayout")
    static func post() { NotificationCenter.default.post(name: name, object: nil) }
}

/// Under the chandelier, toward the reader.
private struct ChandelierControls: View {
    let name: String
    let others: [(index: Int, name: String)]
    let choose: (Int) -> Void
    let turn: (Float) -> Void
    let raise: (Float) -> Void
    let here: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 22) {
            if others.count > 1 {
                Menu {
                    ForEach(others, id: \.index) { other in
                        Button(other.name) { choose(other.index) }
                    }
                } label: {
                    Text(name).fontWeight(.semibold)
                }
            } else {
                Text(name).fontWeight(.semibold)
            }
            Button { turn(-30) } label: { Image(systemName: "arrow.counterclockwise") }
                .accessibilityLabel("Turn Left")
            Button { turn(30) } label: { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel("Turn Right")
            Button { raise(0.1) } label: { Image(systemName: "arrow.up") }
                .accessibilityLabel("Higher")
            Button { raise(-0.1) } label: { Image(systemName: "arrow.down") }
                .accessibilityLabel("Lower")
            Button("Here", action: here)
            Button("Close", action: close)
        }
        .font(.system(size: 26))
        .buttonStyle(.plain)
        .padding(.horizontal, 30)
        .padding(.vertical, 14)
        .glassBackgroundEffect()
    }
}
