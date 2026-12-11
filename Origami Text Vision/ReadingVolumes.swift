//
//  ReadingVolumes.swift
//  Origami Text Vision
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  The series' other volumes as the author stood them round this book in
//  Author for visionOS (11 Dec 2026, Frode, for The Future of Text Vol 7):
//  carried in the EPUB as a map view's `diagram.volumes`, stood here again
//  round the reading — closed books (or cards, or blocks) in the author's
//  colours, each holding what its volume contains: authors, articles,
//  themes, citations. The reader needs none of the other volumes to see
//  them; a volume the reader has opens from its card. The reader may
//  carry them about, turn the whole or bring it to where they stand; the
//  author's arrangement is never changed. Schema: Author's VOLUMES_SPACE.md.
//

import SwiftUI
import RealityKit
import simd

@MainActor
final class ReadingVolumes {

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
    private weak var model: VisionModel?

    /// The room's head pose, from the Map's own tracker.
    var headPose: () -> (position: SIMD3<Float>, forward: SIMD3<Float>)? = { nil }

    private var volumes: [LiquidDoc.Layout.Volumes.Volume] = []
    private var holders: [String: Entity] = [:]
    private var card: Entity?
    private var bar: Entity?
    private var selectedID: String?
    /// Where places are measured from: the reading's middle, as near as
    /// the room knows it — in front of the reader at about eye height,
    /// +z toward them.
    private var origin: SIMD3<Float> = .zero
    private var turn: Float = 0
    /// The reader's own moves, never the author's.
    private var moved: [String: SIMD3<Float>] = [:]
    private var dragStart: SIMD3<Float>?
    private var needsLayout = true

    /// A book's size, metres: spine width, height, depth — as Author's.
    private static let book = SIMD3<Float>(0.055, 0.25, 0.18)
    private static let block = SIMD3<Float>(0.1, 0.07, 0.07)
    private static let cardWidth: Float = 0.2

    func install(in content: RealityViewContent) {
        guard root == nil else { return }
        let made = Entity()
        made.name = "reading.volumes"
        made.isEnabled = false
        content.add(made)
        root = made
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    // MARK: Standing them

    func handle(_ request: Request?, model: VisionModel) {
        guard let request else { return }
        guard let index = request.layoutIndex, let doc = model.document(request.docID),
              doc.layouts.indices.contains(index), let stood = doc.layouts[index].volumes else {
            close()
            return
        }
        self.model = model
        show(stood, docID: request.docID)
    }

    func close() {
        root?.children.removeAll()
        root?.isEnabled = false
        holders = [:]
        card = nil
        bar = nil
        volumes = []
        moved = [:]
        selectedID = nil
        shownDocID = nil
    }

    private func show(_ stood: LiquidDoc.Layout.Volumes, docID: String) {
        close()
        guard let root else { return }
        shownDocID = docID
        volumes = stood.volumes
        placeOrigin()
        for volume in volumes {
            let holder = Entity()
            holder.name = "reading.volumes." + volume.id
            let color = UIColor(volumeHex: volume.color)
            switch volume.shape {
            case "card":
                break
            default:
                let size = volume.shape == "block" ? Self.block : Self.book
                let body = ModelEntity(mesh: .generateBox(size: size, cornerRadius: 0.004),
                                       materials: [SimpleMaterial(color: color, roughness: 0.55, isMetallic: false)])
                // Its front — the spine — at the place, the rest behind.
                body.position = [0, 0, -size.z / 2]
                holder.addChild(body)
            }
            let label = Entity()
            label.components.set(ViewAttachmentComponent(rootView: ReadingVolumeFace(
                volume: volume,
                tap: { [weak self] in self?.select(volume.id) },
                drag: { [weak self] travel, ended in self?.drag(volume.id, by: travel, ended: ended) })))
            holder.addChild(label)
            holder.isEnabled = false
            root.addChild(holder)
            holders[volume.id] = holder
        }

        let controls = Entity()
        controls.components.set(ViewAttachmentComponent(rootView: ReadingVolumesControls(
            count: volumes.count,
            turn: { [weak self] degrees in self?.turnBy(degrees) },
            here: { [weak self] in self?.bringHere() },
            putBack: { [weak self] in self?.putBack() },
            close: { [weak model] in model?.volumesRequest = Request(docID: docID, layoutIndex: nil) })))
        root.addChild(controls)
        bar = controls
        root.isEnabled = true
        needsLayout = true
    }

    /// The reading's middle, as near as the room knows it: 1.1 m in front
    /// of the reader, a little under the eye, turned so +z faces them.
    private func placeOrigin() {
        guard let pose = headPose() else { return }
        var forward = SIMD3<Float>(pose.forward.x, 0, pose.forward.z)
        forward = simd_length(forward) > 0.01 ? simd_normalize(forward) : [0, 0, -1]
        origin = pose.position + forward * 1.1 - [0, 0.1, 0]
        turn = atan2(-forward.x, -forward.z)
        needsLayout = true
    }

    private var rotation: simd_quatf { simd_quatf(angle: turn, axis: [0, 1, 0]) }

    func turnBy(_ degrees: Float) {
        turn += degrees * .pi / 180
        needsLayout = true
    }

    func bringHere() { placeOrigin() }

    /// Every volume back where the author stood it.
    func putBack() {
        moved = [:]
        needsLayout = true
    }

    // MARK: By hand

    private func select(_ id: String) {
        selectedID = selectedID == id ? nil : id
        card?.removeFromParent()
        card = nil
        if let selectedID, let volume = volumes.first(where: { $0.id == selectedID }), let root {
            let made = Entity()
            let owned = model?.ownedVolume(volume)
            made.components.set(ViewAttachmentComponent(rootView: ReadingVolumeCard(
                volume: volume,
                canOpen: owned != nil,
                open: { [weak self] in
                    guard let owned, let model = self?.model else { return }
                    model.openInRoom(owned)
                },
                close: { [weak self] in self?.select(id) })))
            made.components.set(BillboardComponent())
            root.addChild(made)
            card = made
        }
        needsLayout = true
    }

    private func drag(_ id: String, by travel: SIMD3<Float>, ended: Bool) {
        let start = dragStart ?? moved[id] ?? .zero
        dragStart = start
        moved[id] = start + rotation.inverse.act(travel)
        if ended { dragStart = nil }
        needsLayout = true
    }

    // MARK: Each frame

    private func tick() {
        guard let root, root.isEnabled, needsLayout else { return }
        needsLayout = false
        let head = headPose()?.position
        for volume in volumes {
            guard let holder = holders[volume.id] else { continue }
            let local = SIMD3<Float>(Float(volume.x), Float(volume.y), Float(volume.z)) + (moved[volume.id] ?? .zero)
            let position = origin + rotation.act(local)
            holder.position = position
            holder.orientation = rotation * simd_quatf(angle: Float(volume.yaw), axis: [0, 1, 0])
            if let label = holder.children.first(where: { $0.components.has(ViewAttachmentComponent.self) }) {
                if !fit(label, shape: volume.shape) { needsLayout = true }
            }
            holder.isEnabled = true
        }
        // The opened volume's card beside it, toward the reader.
        if let card, let selectedID, let volume = volumes.first(where: { $0.id == selectedID }),
           let holder = holders[selectedID] {
            var toward = (head ?? origin + rotation.act([0, 0, 1])) - holder.position
            toward.y = 0
            toward = simd_length(toward) > 0.01 ? simd_normalize(toward) : rotation.act([0, 0, 1])
            let right = simd_cross([0, 1, 0], toward)
            let side: Float = volume.x < 0 ? 1 : -1
            card.position = holder.position + right * side * 0.3 + toward * 0.12 + [0, 0.05, 0]
            let width = card.visualBounds(relativeTo: card).extents.x
            if width > 0.0001 { card.scale = .one * (0.4 / width) } else { needsLayout = true }
        }
        // The controls: under the volumes' middle, toward the reader.
        if let bar {
            bar.position = origin + rotation.act([0, -0.45, 0.25])
            bar.orientation = rotation
            let width = bar.visualBounds(relativeTo: bar).extents.x
            if width > 0.0001 { bar.scale = .one * (0.45 / width) } else { needsLayout = true }
        }
    }

    /// The face sized to its shape; false until it can be measured.
    private func fit(_ label: Entity, shape: String) -> Bool {
        let natural = label.visualBounds(relativeTo: label).extents
        guard natural.x > 0.0001, natural.y > 0.0001 else { return false }
        switch shape {
        case "card":
            label.scale = .one * (Self.cardWidth / natural.x)
            label.position = [0, 0, 0.002]
        case "block":
            let scale = 0.16 / natural.x
            label.scale = .one * scale
            label.position = [0, -Self.block.y / 2 - natural.y * scale / 2 - 0.012, -Self.block.z / 2]
        default:
            label.scale = .one * min((Self.book.x - 0.006) / natural.x, (Self.book.y - 0.01) / natural.y)
            label.position = [0, 0, 0.002]
        }
        return true
    }
}

extension VisionModel {
    /// The reader's own copy of a volume: by its documentID, then by series
    /// and volume, then by title.
    func ownedVolume(_ volume: LiquidDoc.Layout.Volumes.Volume) -> EPUBRecord? {
        func fold(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
        }
        if let id = volume.documentID {
            let bare = id.replacingOccurrences(of: "urn:uuid:", with: "").lowercased()
            if let found = epubRecords.first(where: {
                $0.id.lowercased().contains(bare) || ($0.packageIdentifier?.lowercased().contains(bare) ?? false)
            }) { return found }
        }
        if let series = volume.series, let number = volume.number {
            if let found = epubRecords.first(where: { record in
                guard let bound = boundVolume(for: record)?.series else { return false }
                return bound.volume == number && fold(bound.name) == fold(series)
            }) { return found }
        }
        let title = fold(volume.title)
        return epubRecords.first { fold($0.title) == title || fold($0.originalFilename ?? "").hasPrefix(title) }
    }
}

extension UIColor {
    /// "#7A1F2B" → the colour; grey if it isn't one.
    convenience init(volumeHex hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else {
            self.init(white: 0.35, alpha: 1)
            return
        }
        self.init(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    var isLightVolume: Bool {
        var white: CGFloat = 0
        getWhite(&white, alpha: nil)
        return white > 0.7
    }
}

/// A volume's face: its spine, its card, or its name under the block.
private struct ReadingVolumeFace: View {
    let volume: LiquidDoc.Layout.Volumes.Volume
    let tap: () -> Void
    let drag: (SIMD3<Float>, Bool) -> Void
    @Environment(\.physicalMetrics) private var metrics

    var body: some View {
        let color = UIColor(volumeHex: volume.color)
        let ink: Color = color.isLightVolume ? .black : .white
        Group {
            switch volume.shape {
            case "card":
                VStack(alignment: .leading, spacing: 8) {
                    Text(volume.title).font(.system(size: 34, weight: .semibold, design: .serif)).lineLimit(3)
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.system(size: 24)).foregroundStyle(.secondary)
                    }
                    Text("\(volume.articles.count) articles · \(volume.authors.count) authors")
                        .font(.system(size: 22)).foregroundStyle(.secondary)
                }
                .foregroundStyle(.black)
                .padding(28)
                .frame(width: 460, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white))
                .overlay(alignment: .leading) {
                    Rectangle().fill(Color(uiColor: color)).frame(width: 12)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18))
                }
            case "block":
                Text(volume.number.map { "Vol \($0)" } ?? shortTitle)
                    .font(.system(size: 30, weight: .semibold))
                    .padding(.horizontal, 22).padding(.vertical, 10)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .foregroundStyle(.white)
            default:
                VStack(spacing: 18) {
                    Text(volume.number.map(String.init) ?? "·")
                        .font(.system(size: 64, weight: .bold, design: .serif))
                    Text(shortTitle)
                        .font(.system(size: 40, weight: .semibold, design: .serif))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(width: 640, height: 80)
                        .rotationEffect(.degrees(-90))
                        .frame(width: 80, height: 640)
                }
                .foregroundStyle(ink)
                .frame(width: 130, height: 820)
                .background(Color(uiColor: color))
            }
        }
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 12, style: .continuous))
        .hoverEffect(.highlight)
        .onTapGesture(perform: tap)
        .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .immersiveSpace)
            .onChanged { drag(travel($0.translation3D), false) }
            .onEnded { drag(travel($0.translation3D), true) })
        .accessibilityLabel(volume.title)
    }

    private var subtitle: String {
        [volume.number.map { "Vol \($0)" }, volume.year].compactMap { $0 }.joined(separator: " · ")
    }

    /// The title without its "Vol 3": the number is on the spine already.
    private var shortTitle: String {
        let trimmed = volume.title.replacingOccurrences(of: #"(?i)\s*\bvol(ume)?\.?\s*([0-9]+|[ivxlc]+)\b.*$"#,
                                                        with: "", options: .regularExpression)
        return trimmed.isEmpty ? volume.title : trimmed
    }

    private func travel(_ t: Vector3D) -> SIMD3<Float> {
        let m = { (v: Double) in Float(metrics.convert(CGFloat(v), to: .meters)) }
        return [m(t.x), -m(t.y), m(t.z)]
    }
}

/// The opened volume: what it holds, and Open when the reader has it.
private struct ReadingVolumeCard: View {
    let volume: LiquidDoc.Layout.Volumes.Volume
    let canOpen: Bool
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(volume.title).font(.system(size: 30, weight: .semibold, design: .serif))
                Spacer()
                if canOpen { Button("Open", action: open) }
                Button(action: close) { Image(systemName: "xmark") }.accessibilityLabel("Close")
            }
            let line = [volume.number.map { "Vol \($0)" }, volume.year,
                        "\(volume.articles.count) articles", "\(volume.citationCount) citations"]
                .compactMap { $0 }.joined(separator: " · ")
            Text(line).font(.system(size: 20)).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !volume.themes.isEmpty {
                        heading(volume.themesByAI ? "Themes (some from AI)" : "Themes")
                        Text(volume.themes.joined(separator: " · ")).font(.system(size: 20))
                    }
                    if !volume.authors.isEmpty {
                        heading("Authors")
                        Text(volume.authors.joined(separator: ", ")).font(.system(size: 20))
                    }
                    if !volume.articles.isEmpty {
                        heading("Articles")
                        ForEach(Array(volume.articles.prefix(60).enumerated()), id: \.offset) { _, title in
                            Text(title).font(.system(size: 18))
                        }
                    }
                    if !volume.citations.isEmpty {
                        heading("Citations")
                        ForEach(Array(volume.citations.prefix(40).enumerated()), id: \.offset) { _, cited in
                            Text(cited).font(.system(size: 18)).foregroundStyle(.secondary)
                        }
                        if volume.citationCount > 40 {
                            Text("and \(volume.citationCount - 40) more").font(.system(size: 18)).foregroundStyle(.tertiary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 460)
        }
        .padding(28)
        .frame(width: 560)
        .glassBackgroundEffect()
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 16, weight: .semibold)).textCase(.uppercase).foregroundStyle(.secondary)
    }
}

private struct ReadingVolumesControls: View {
    let count: Int
    let turn: (Float) -> Void
    let here: () -> Void
    let putBack: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 22) {
            Text("\(count) Volumes").fontWeight(.semibold)
            Button { turn(-30) } label: { Image(systemName: "arrow.counterclockwise") }
                .accessibilityLabel("Turn Left")
            Button { turn(30) } label: { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel("Turn Right")
            Button("Here", action: here)
            Button("As the Author Stood Them", action: putBack)
            Button("Close", action: close)
        }
        .font(.system(size: 26))
        .buttonStyle(.plain)
        .padding(.horizontal, 30)
        .padding(.vertical, 14)
        .glassBackgroundEffect()
    }
}
