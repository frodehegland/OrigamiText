//
//  ReadingDepthElements.swift
//  Origami Text Vision
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  Depth's elements (8 Dec 2026, Frode): everything the book's AI Analysis
//  found (ReadingAnalysis) stands round the Depth stage — people on the
//  left, places on the right, organisations above, everything else
//  beneath. Pinch one and it is shown in the depth: where it stands in the
//  text, its placeholder strokes give way to its words, in its part's
//  colour, at the depth of their layer. Edit, at the bottom left, says
//  which part stands on which side, or none; kept across readings.
//

#if os(visionOS)
import SwiftUI
import RealityKit
import UIKit

/// Where a part of the Analysis stands round the stage.
enum DepthElementSide: String, CaseIterable, Identifiable {
    case left = "Left"
    case right = "Right"
    case top = "Top"
    case bottom = "Bottom"
    case hidden = "Hidden"
    var id: String { rawValue }
}

@MainActor @Observable
final class DepthElements {
    static let shared = DepthElements()

    /// An element shown in the depth: its part and its item.
    struct Pick: Hashable {
        let part: String
        let item: ReadingAnalysis.Item
    }

    /// The open reading's analysis; nil when its book carries none.
    private(set) var analysis: ReadingAnalysis?
    private(set) var picks: [Pick] = []
    var editing = false
    /// Each part's side, by its title; a part not named stands where it
    /// first did.
    private(set) var sides: [String: DepthElementSide] = DepthElements.savedSides

    private static let sidesKey = "depthElementSides"
    private static var savedSides: [String: DepthElementSide] {
        (UserDefaults.standard.dictionary(forKey: sidesKey) as? [String: String] ?? [:])
            .compactMapValues(DepthElementSide.init(rawValue:))
    }

    func load(docID: String, model: VisionModel) {
        analysis = ReadingAnalysis.read(docID: docID, model: model)
        picks = []
        editing = false
    }

    func reset() {
        analysis = nil
        picks = []
        editing = false
    }

    // MARK: Sides

    /// People on the left, places on the right, organisations above,
    /// everything else beneath.
    static func defaultSide(of part: String) -> DepthElementSide {
        switch part {
        case "People": .left
        case "Places": .right
        case "Organisations": .top
        default: .bottom
        }
    }

    func side(of part: String) -> DepthElementSide {
        sides[part] ?? Self.defaultSide(of: part)
    }

    func setSide(_ side: DepthElementSide, of part: String) {
        sides[part] = side == Self.defaultSide(of: part) ? nil : side
        UserDefaults.standard.set(sides.mapValues(\.rawValue), forKey: Self.sidesKey)
        // A part put away takes its shown elements with it.
        if side == .hidden { picks.removeAll { $0.part == part } }
    }

    func parts(on side: DepthElementSide) -> [ReadingAnalysis.Part] {
        (analysis?.parts ?? []).filter { self.side(of: $0.title) == side }
    }

    // MARK: Picking

    func isPicked(_ item: ReadingAnalysis.Item) -> Bool {
        picks.contains { $0.item == item }
    }

    /// Shown in the depth, or put back to strokes.
    func toggle(_ item: ReadingAnalysis.Item, part: ReadingAnalysis.Part) {
        if let index = picks.firstIndex(where: { $0.item == item }) {
            picks.remove(at: index)
        } else {
            picks.append(Pick(part: part.title, item: item))
        }
    }

    func colour(ofPart title: String) -> UIColor {
        analysis?.parts.first { $0.title == title }?.colour ?? .white
    }

    // MARK: Where an element stands in the text

    /// One place an element is named: its section and the words naming it.
    struct Occurrence {
        let section: Int
        let words: Range<Int>
    }

    /// A word as compared: lower case, letters and digits only.
    nonisolated static func token(_ word: String) -> String {
        word.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init).joined()
    }

    /// Every run of the text's words that reads as the phrase, within one
    /// paragraph — at most `limit` of them.
    nonisolated static func occurrences(of phrase: String, in text: DepthText, limit: Int = 400) -> [Occurrence] {
        let needle = phrase.split(whereSeparator: \.isWhitespace).map { token(String($0)) }.filter { !$0.isEmpty }
        guard let first = needle.first else { return [] }
        var found: [Occurrence] = []
        for (sectionIndex, section) in text.sections.enumerated() {
            let words = section.words
            var index = 0
            while index + needle.count <= words.count {
                defer { index += 1 }
                guard token(words[index].text) == first else { continue }
                let paragraph = words[index].paragraph
                var matches = true
                for offset in 1..<max(needle.count, 1) where offset < needle.count {
                    let word = words[index + offset]
                    if word.paragraph != paragraph || token(word.text) != needle[offset] {
                        matches = false
                        break
                    }
                }
                guard matches else { continue }
                found.append(Occurrence(section: sectionIndex, words: index..<(index + needle.count)))
                if found.count >= limit { return found }
            }
        }
        return found
    }
}

// MARK: - Round the stage

/// One side's parts: a column (left, right) or a row of columns (top,
/// bottom), each element a chip to pinch.
struct DepthElementsSidePanel: View {
    let side: DepthElementSide
    @PhysicalMetric(from: .meters) private var pointsPerMeter = 1.0

    private var elements: DepthElements { DepthElements.shared }

    /// The panels' sizes in metres, shared with where the room puts them.
    static let columnWidth: Float = 0.22
    static let topHeight: Float = 0.16
    static let bottomHeight: Float = 0.26

    var body: some View {
        let parts = elements.parts(on: side)
        Group {
            switch side {
            case .left, .right:
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(parts) { part in group(part) }
                    }
                    .padding(14)
                }
                .frame(width: CGFloat(Self.columnWidth) * pointsPerMeter,
                       height: CGFloat(DepthOverviewLayout.height) * pointsPerMeter)
            case .top, .bottom:
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 18) {
                        ForEach(parts) { part in
                            ScrollView { group(part).padding(.vertical, 4) }
                                .frame(width: 260)
                        }
                        if side == .bottom, elements.analysis == nil {
                            Text("This book carries no AI Analysis.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(14)
                }
                .frame(width: CGFloat(DepthOverviewLayout.width) * pointsPerMeter,
                       height: CGFloat(side == .top ? Self.topHeight : Self.bottomHeight) * pointsPerMeter)
            case .hidden:
                EmptyView()
            }
        }
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 22), displayMode: parts.isEmpty && !(side == .bottom && elements.analysis == nil) ? .never : .always)
        .opacity(parts.isEmpty && !(side == .bottom && elements.analysis == nil) ? 0 : 1)
        .allowsHitTesting(!parts.isEmpty)
    }

    private func group(_ part: ReadingAnalysis.Part) -> some View {
        let colour = Color(uiColor: part.colour)
        return VStack(alignment: .leading, spacing: 6) {
            Label(part.title, systemImage: part.symbol)
                .font(.headline)
                .foregroundStyle(colour)
            ForEach(part.items) { item in
                let picked = elements.isPicked(item)
                Button {
                    elements.toggle(item, part: part)
                    // Shown on the Overview, where the whole reading stands.
                    ReadingDepthRoom.shared.section = nil
                } label: {
                    Text(item.title)
                        .font(.callout)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(picked ? Color.black : Color.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(picked ? colour : Color.white.opacity(0.08)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .help(item.detail.isEmpty ? "Show \(item.title) in the depth" : item.detail)
            }
        }
    }
}

/// Edit, at the bottom left: which part stands on which side, or none.
struct DepthElementsEditPanel: View {
    private var elements: DepthElements { DepthElements.shared }

    static let width: CGFloat = 380
    static let height: CGFloat = 640

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer(minLength: 0)
            if elements.editing, let parts = elements.analysis?.parts {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Where each part stands")
                        .font(.headline)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(parts) { part in
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(part.title, systemImage: part.symbol)
                                        .foregroundStyle(Color(uiColor: part.colour))
                                    Picker(part.title, selection: Binding(
                                        get: { elements.side(of: part.title) },
                                        set: { elements.setSide($0, of: part.title) })) {
                                        ForEach(DepthElementSide.allCases) { side in
                                            Text(side.rawValue).tag(side)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                    .labelsHidden()
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 22))
            }
            Button {
                elements.editing.toggle()
            } label: {
                Label(elements.editing ? "Done" : "Edit", systemImage: elements.editing ? "checkmark" : "slider.horizontal.3")
                    .padding(.horizontal, 6)
            }
            .disabled(elements.analysis == nil)
            .glassBackgroundEffect(in: Capsule())
            .help("Choose which elements stand on which side of Depth")
        }
        .frame(width: Self.width, height: Self.height, alignment: .bottomLeading)
    }
}

// MARK: - In the depth

/// An element's words over their strokes: a bar in its part's colour on
/// each word's stroke, and the words themselves above the first, readable,
/// at the depth of their layer — children of the layer entities, so spread,
/// focus and Show / Hide carry them.
@MainActor
enum DepthElementOverlays {
    static let fontSize: CGFloat = 0.011

    static func make(picks: [DepthElements.Pick], text: DepthText, layout: DepthOverviewLayout,
                     layers: [Entity?], colour: (String) -> UIColor) -> [Entity] {
        var made: [Entity] = []
        var meshes: [String: MeshResource] = [:]
        for pick in picks {
            let tint = colour(pick.part)
            var bar = UnlitMaterial(color: tint.withAlphaComponent(0.9))
            bar.blending = .transparent(opacity: 0.9)
            let words = UnlitMaterial(color: tint)
            var backing = UnlitMaterial(color: .black)
            backing.blending = .transparent(opacity: 0.78)
            for occurrence in DepthElements.occurrences(of: pick.item.phrase, in: text) {
                guard layout.wordStrokes.indices.contains(occurrence.section) else { continue }
                let section = text.sections[occurrence.section]
                let strokes = layout.wordStrokes[occurrence.section]
                // A bar on each word's stroke, in its own layer.
                for index in occurrence.words where strokes.indices.contains(index) {
                    let stroke = strokes[index]
                    guard stroke.width > 0, let layer = layers[section.words[index].layer] else { continue }
                    let plane = ModelEntity(mesh: .generatePlane(width: stroke.width, height: layout.strokeHeight * 1.6),
                                            materials: [bar])
                    plane.position = [stroke.x + stroke.width / 2, stroke.y - layout.strokeHeight / 2, 0.0015]
                    layer.addChild(plane)
                    made.append(plane)
                }
                // The words, as the text writes them, above the first word.
                let first = occurrence.words.lowerBound
                guard strokes.indices.contains(first), let layer = layers[section.words[first].layer] else { continue }
                let written = occurrence.words.map { section.words[$0].text }.joined(separator: " ")
                let mesh: MeshResource
                if let cached = meshes[written] {
                    mesh = cached
                } else {
                    mesh = MeshResource.generateText(written, extrusionDepth: 0.0002,
                                                     font: .systemFont(ofSize: fontSize, weight: .semibold))
                    meshes[written] = mesh
                }
                let bounds = mesh.bounds
                let label = Entity()
                let stroke = strokes[first]
                label.position = [stroke.x, stroke.y + 0.002, 0.003]
                let glyphs = ModelEntity(mesh: mesh, materials: [words])
                glyphs.position = [-bounds.min.x + 0.002, -bounds.min.y + 0.001, 0.0005]
                let back = ModelEntity(mesh: .generatePlane(width: bounds.extents.x + 0.004,
                                                            height: bounds.extents.y + 0.002, cornerRadius: 0.001),
                                       materials: [backing])
                back.position = [(bounds.extents.x + 0.004) / 2, (bounds.extents.y + 0.002) / 2, 0]
                label.addChild(back)
                label.addChild(glyphs)
                layer.addChild(label)
                made.append(label)
            }
        }
        return made
    }
}
#endif
