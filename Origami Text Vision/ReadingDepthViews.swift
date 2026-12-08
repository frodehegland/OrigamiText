//
//  ReadingDepthViews.swift
//  Origami Text Vision
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  Depth's controls and cards (ReadingDepth.swift): the panel at the
//  stage's right (sections, focus, spread, and Show / Hide / Only for each
//  layer), the passage card over the Overview, the word card over the Page,
//  and the clear surfaces that take a pinch and say where it fell.
//

#if os(visionOS)
import SwiftUI

/// A hand's travel in the room, from a gesture's points to metres.
private func depthRoomTravel(_ t: Vector3D, _ metrics: PhysicalMetricsConverter) -> SIMD3<Float> {
    let m = { (v: Double) in Float(metrics.convert(CGFloat(v), to: .meters)) }
    return [m(t.x), -m(t.y), m(t.z)]
}

// MARK: - The surfaces

/// A clear surface over the Overview or the Page: a pinch says where it
/// fell, in the surface's metres from its centre; on the Page, a drag scrolls.
struct DepthSurfaceInput: View {
    enum Kind { case overview, page }

    let size: SIMD2<Float>
    let kind: Kind

    @PhysicalMetric(from: .meters) private var pointsPerMeter = 1.0

    var body: some View {
        let width = CGFloat(size.x) * pointsPerMeter
        let height = CGFloat(size.y) * pointsPerMeter
        Color.clear
            .frame(width: width, height: height)
            .contentShape(.rect)
            .onTapGesture(coordinateSpace: .local) { location in
                let point = SIMD2<Float>(Float(location.x / pointsPerMeter) - size.x / 2,
                                         size.y / 2 - Float(location.y / pointsPerMeter))
                switch kind {
                case .overview: ReadingDepthRoom.shared.pickOverview(at: point)
                case .page: ReadingDepthRoom.shared.pickPage(at: point)
                }
            }
            .gesture(DragGesture(minimumDistance: 8)
                .onChanged { value in
                    guard kind == .page else { return }
                    ReadingDepthRoom.shared.scrollPage(by: -Float(value.translation.height / pointsPerMeter), ended: false)
                }
                .onEnded { value in
                    guard kind == .page else { return }
                    ReadingDepthRoom.shared.scrollPage(by: -Float(value.translation.height / pointsPerMeter), ended: true)
                })
            .accessibilityElement()
            .accessibilityLabel(kind == .overview ? "Depth overview" : "Depth page")
            .accessibilityHint(kind == .overview ? "Pinch a passage to read it" : "Pinch a word for its layer")
    }
}

// MARK: - The grab row

/// Under the stage, as under a reading (ReaderPadGrabRow): the grab bar
/// between two outline dots that open, looked at, into ✕ at the left
/// (close Depth; the reading comes back) and the angle at the right.
struct DepthGrabRow: View {
    @Namespace private var look
    @Environment(\.physicalMetrics) private var metrics

    private var room: ReadingDepthRoom { ReadingDepthRoom.shared }

    var body: some View {
        let group = HoverEffectGroup(look)
        HStack(spacing: 14) {
            ReaderPadCornerControl(symbol: "xmark", group: group) { room.close() }
                .help("Close Depth — the reading comes back")
                .accessibilityLabel("Close")
            Capsule()
                .strokeBorder(.white, lineWidth: 2)
                .background(Capsule().fill(.white.opacity(0.01)))
                .hoverEffect(in: group) { effect, isActive, _ in
                    effect.animation(.easeOut(duration: 0.15)) {
                        $0.opacity(isActive ? 0.9 : 0.35).scaleEffect(x: 1, y: isActive ? 1.2 : 1)
                    }
                }
                .frame(width: 260, height: 16)
                .padding(.vertical, 22)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .immersiveSpace)
                    .onChanged { room.dragStage(by: depthRoomTravel($0.translation3D, metrics), ended: false) }
                    .onEnded { room.dragStage(by: depthRoomTravel($0.translation3D, metrics), ended: true) })
                .accessibilityLabel("Move Depth")
            ReaderPadCornerControl(symbol: poseSymbol, group: group) { room.nextPose() }
                .help(poseHelp)
                .accessibilityLabel("Angle")
        }
        .hoverEffectGroup(group)
    }

    private var poseSymbol: String {
        switch room.pose {
        case .upright: "arrow.down.to.line.compact"
        case .tilted: "arrow.down.to.line"
        case .flat: "arrow.up.to.line.compact"
        }
    }

    private var poseHelp: String {
        switch room.pose {
        case .upright: "Lean Depth back like a drafting board"
        case .tilted: "Lay Depth flat"
        case .flat: "Stand Depth back up"
        }
    }
}

// MARK: - Settings

/// Right under the right column, as Edit stands under the left (8 Dec
/// 2026, Frode): shows the controls panel, or puts it away.
struct DepthSettingsButton: View {
    /// Its height in metres, for where the room puts it.
    static let height: Float = 0.05

    private var room: ReadingDepthRoom { ReadingDepthRoom.shared }

    var body: some View {
        Button {
            room.settingsShown.toggle()
        } label: {
            Label("Settings", systemImage: room.settingsShown ? "checkmark" : "gearshape")
                .padding(.horizontal, 6)
        }
        .glassBackgroundEffect(in: Capsule())
        .help(room.settingsShown ? "Put Depth's settings away" : "Depth's settings: sections, focus, spread and layers")
    }
}

// MARK: - A layer's title

/// A layer's name in the space, in its colour, over the Overview's top edge.
struct DepthLayerTitle: View {
    let layer: DepthLayer

    var body: some View {
        Text(layer.label)
            .font(.system(size: 13, weight: .semibold, design: .serif))
            .foregroundStyle(Color(cgColor: layer.color))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.black.opacity(0.45)))
            .allowsHitTesting(false)
    }
}

// MARK: - The controls

/// Beside the stage: sections, focus, spread and the layers.
struct DepthControlsPanel: View {
    @PhysicalMetric(from: .meters) private var pointsPerMeter = 1.0

    private var room: ReadingDepthRoom { ReadingDepthRoom.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let text = room.text {
                basisRow
                sectionRow(text)
                Divider()
                if text.isDraft {
                    Label("A rough draft: an AI's first reading, not checked.", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                if text.hasRecord {
                    focusRow(text)
                } else {
                    Text("This book carries no depth record, so its text stands on one plane.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                spreadRow
                Divider()
                layerList(text)
                if !text.issues.isEmpty {
                    Label("\(text.issues.count) assignments not applied", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help(text.issues.prefix(8).joined(separator: "\n"))
                }
            }
            if room.isLoading { ProgressView("Laying out…") }
            // No grab bar here (8 Dec 2026, Frode): the grab row under the
            // stage carries Depth.
        }
        .padding(24)
        .frame(width: 0.4 * pointsPerMeter)
        .glassBackgroundEffect()
    }

    /// Based on: Time or Who is talking (9 Dec 2026, Frode). Both always
    /// offered; one the book has no record of is dimmed, never hidden.
    private var basisRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Based on").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(DepthText.Basis.allCases) { basis in
                    Button {
                        room.switchBasis(to: basis)
                    } label: {
                        Text(basis.title)
                            .font(.callout.weight(room.basis == basis ? .semibold : .regular))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(room.basis == basis ? Color.white.opacity(0.25) : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .disabled(!room.bases.contains(basis))
                    .opacity(room.bases.contains(basis) ? 1 : 0.4)
                    .help(room.bases.contains(basis) ? "Depth based on \(basis.title.lowercased())"
                          : "No \(basis.title.lowercased()) depth for this book yet — Analyse Depth on the Mac")
                }
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Depth").font(.title2.weight(.semibold))
                if let text = room.text {
                    Text("\(text.axisName) · behind: \(text.behind.lowercased()), in front: \(text.front.lowercased())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            // Puts the panel away; Settings brings it back (8 Dec 2026).
            // Depth itself closes from its grab row's ✕.
            Button("Close", systemImage: "xmark") { room.settingsShown = false }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
        }
    }

    private func sectionRow(_ text: DepthText) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let index = room.section, text.sections.indices.contains(index) {
                let section = text.sections[index]
                Text(section.title.isEmpty ? "Section \(section.address)" : section.title)
                    .font(.headline)
                    .lineLimit(2)
            } else {
                Text("Overview · \(text.sections.count) sections, \(text.totalWords.formatted()) words")
                    .font(.headline)
            }
            HStack {
                Button("Previous", systemImage: "chevron.left") { room.stepSection(by: -1) }
                    .labelStyle(.iconOnly)
                    .disabled(room.section == 0)
                Button("Next", systemImage: "chevron.right") { room.stepSection(by: 1) }
                    .labelStyle(.iconOnly)
                    .disabled(room.section == text.sections.count - 1)
                Spacer()
                if room.section != nil {
                    Button("Overview", systemImage: "square.grid.3x3") { room.section = nil }
                }
            }
        }
    }

    private func focusedLayer(_ text: DepthText) -> DepthLayer? {
        guard let focus = room.focus else { return nil }
        return text.layers.min { abs($0.position - focus) < abs($1.position - focus) }
    }

    private func focusRow(_ text: DepthText) -> some View {
        @Bindable var room = room
        let focused = focusedLayer(text)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Focus")
                Spacer()
                Text(focused?.label ?? "All")
                    .foregroundStyle(focused.map { Color(cgColor: $0.color) } ?? .secondary)
                if room.focus != nil {
                    Button("All", systemImage: "circle.dotted") { room.focus = nil }
                        .labelStyle(.iconOnly)
                }
            }
            Slider(value: Binding(get: { room.focus ?? room.focusRange.upperBound }, set: { room.focus = $0 }),
                   in: room.focusRange) {
                Text("Focus")
            } minimumValueLabel: {
                Image(systemName: "arrow.down.backward")
            } maximumValueLabel: {
                Image(systemName: "arrow.up.forward")
            }
            .accessibilityValue(focused?.label ?? "All layers")
        }
    }

    private var spreadRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Depth")
                Spacer()
                Text("\(Int((room.spread * 100).rounded())) cm").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { room.spread }, set: { room.spread = $0 }), in: 0...DepthGeometry.maxSpread) {
                Text("Depth")
            } onEditingChanged: { editing in
                room.isAdjustingSpread = editing
            }
            .accessibilityValue("\(Int((room.spread * 100).rounded())) centimetres")
            HStack {
                Button("Flat") { room.spread = 0 }.disabled(room.spread == 0)
                Spacer()
                Button("1 m") { room.spread = 1 }.disabled(room.spread == 1)
            }
            .buttonStyle(.borderless)
        }
    }

    private func layerList(_ text: DepthText) -> some View {
        let counts = text.layerCounts()
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Layers").font(.headline)
                Spacer()
                Button("Show all") { room.visibility = [:] }
                    .buttonStyle(.borderless)
                    .disabled(room.visibility.isEmpty)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(text.layers.sorted { $0.position < $1.position }) { layer in
                        DepthLayerRow(layer: layer, count: counts[layer.index])
                    }
                }
            }
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One layer: its colour, name and words, and Show / Hide / Only.
private struct DepthLayerRow: View {
    let layer: DepthLayer
    let count: Int

    private var room: ReadingDepthRoom { ReadingDepthRoom.shared }

    var body: some View {
        HStack {
            Circle().fill(Color(cgColor: layer.color)).frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 1) {
                Text(layer.label)
                Text(layer.detail.isEmpty ? "\(count.formatted()) words" : "\(layer.detail) · \(count.formatted()) words")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .opacity(room.isVisible(layer.index) ? 1 : 0.45)
            Spacer(minLength: 8)
            Picker(layer.label, selection: Binding(get: { room.visibility(of: layer.index) },
                                                   set: { room.setVisibility($0, of: layer.index) })) {
                ForEach(ReadingDepthRoom.Visibility.allCases) { option in
                    Label(option.rawValue, systemImage: option.symbol).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 180)
        }
        .contextMenu {
            Button("Focus this layer", systemImage: "scope") { room.focus = layer.position }
        }
    }
}

// MARK: - Cards

/// A passage pinched in the Overview: its words, each in its layer's colour.
struct DepthPassageCard: View {
    let text: DepthText
    let section: Int
    let paragraph: Int

    private var room: ReadingDepthRoom { ReadingDepthRoom.shared }
    private var depthSection: DepthSection { text.sections[section] }
    private var passage: DepthParagraph { depthSection.paragraphs[paragraph] }

    /// The paragraph as one Text, coloured run by run where the layer changes.
    private var words: Text {
        var result = AttributedString()
        let words = depthSection.words[passage.words]
        var index = words.startIndex
        while index < words.endIndex {
            let layer = words[index].layer
            var end = index
            while end < words.endIndex && words[end].layer == layer { end += 1 }
            var run = AttributedString(words[index..<end].map(\.text).joined(separator: " ") + " ")
            run.foregroundColor = Color(cgColor: text.layers[layer].color)
            result += run
            index = end
        }
        return Text(result)
    }

    private var layersHere: [DepthLayer] {
        var seen: [Int] = []
        for word in depthSection.words[passage.words] where !seen.contains(word.layer) { seen.append(word.layer) }
        return seen.map { text.layers[$0] }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(depthSection.title.isEmpty ? "¶ \(passage.address)" : "\(depthSection.title) · ¶ \(passage.address)")
                        .font(.headline)
                        .lineLimit(2)
                    HStack(spacing: 10) {
                        ForEach(layersHere) { layer in
                            Label(layer.label, systemImage: "circle.fill")
                                .font(.caption)
                                .foregroundStyle(Color(cgColor: layer.color))
                        }
                    }
                }
                Spacer()
                Button("Close", systemImage: "xmark") { room.passage = nil }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
            }
            if let note = passage.note {
                Text(note)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                words
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 340)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Read in depth", systemImage: "square.3.layers.3d") {
                    room.openSection(section, atParagraph: paragraph)
                }
                Spacer()
                Button("Show in reading", systemImage: "book") {
                    room.showInReading(section: section, paragraph: paragraph)
                }
            }
        }
        .padding(24)
        .frame(width: 520)
        .glassBackgroundEffect()
    }
}

/// A word pinched on the Page: its layer, its passage and why it stands there.
struct DepthWordCard: View {
    let text: DepthText
    let section: Int
    let word: Int

    private var room: ReadingDepthRoom { ReadingDepthRoom.shared }
    private var depthWord: DepthWord { text.sections[section].words[word] }
    private var layer: DepthLayer { text.layers[depthWord.layer] }
    private var passage: DepthParagraph { text.sections[section].paragraphs[depthWord.paragraph] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(layer.label, systemImage: layer.position < 0 ? "arrow.down.backward"
                                              : layer.position > 0 ? "arrow.up.forward" : "circle.fill")
                    .font(.headline)
                    .foregroundStyle(Color(cgColor: layer.color))
                Spacer()
                Button("Close", systemImage: "xmark") { room.word = nil }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
            }
            Text(depthWord.text).font(.title2)
            if !layer.detail.isEmpty {
                Text(layer.detail).font(.subheadline).foregroundStyle(.secondary)
            }
            if let note = passage.note {
                Text(note).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text("¶ \(passage.address)").font(.caption.monospaced()).foregroundStyle(.secondary)
                Spacer()
                Button("Show in reading", systemImage: "book") {
                    room.showInReading(section: section, paragraph: depthWord.paragraph)
                }
                .font(.caption)
            }
        }
        .padding(20)
        .frame(width: 340)
        .glassBackgroundEffect()
        .accessibilityElement(children: .combine)
    }
}
#endif
