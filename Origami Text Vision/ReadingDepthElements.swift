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

    /// The sentence a run of words stands in: back to the word after the
    /// last full stop, question or exclamation mark, on to the next one,
    /// within its paragraph — and no further than 60 words either way.
    nonisolated static func sentence(around range: Range<Int>, in section: DepthSection) -> Range<Int> {
        let words = section.words
        guard !range.isEmpty, range.upperBound <= words.count else { return range }
        let paragraph = words[range.lowerBound].paragraph
        let closers = CharacterSet(charactersIn: "\"'\u{201D}\u{2019}\u{00BB})]")
        func ends(_ word: String) -> Bool {
            let bare = word.trimmingCharacters(in: closers)
            return bare.hasSuffix(".") || bare.hasSuffix("?") || bare.hasSuffix("!") || bare.hasSuffix("\u{2026}")
        }
        var start = range.lowerBound
        while start > 0, words[start - 1].paragraph == paragraph, !ends(words[start - 1].text),
              range.lowerBound - start < 60 {
            start -= 1
        }
        var end = range.upperBound
        while !ends(words[end - 1].text), end < words.count, words[end].paragraph == paragraph,
              end - range.upperBound < 60 {
            end += 1
        }
        return start..<end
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

/// Edit, right under the left column (8 Dec 2026, Frode), as Settings
/// stands under the right: which part stands on which side, or none —
/// opening downwards, clear of the column.
struct DepthElementsEditPanel: View {
    private var elements: DepthElements { DepthElements.shared }

    static let width: CGFloat = 380
    static let height: CGFloat = 640

    var body: some View {
        VStack(spacing: 10) {
            Button {
                elements.editing.toggle()
            } label: {
                Label(elements.editing ? "Done" : "Edit", systemImage: elements.editing ? "checkmark" : "slider.horizontal.3")
                    .padding(.horizontal, 6)
            }
            .disabled(elements.analysis == nil)
            .glassBackgroundEffect(in: Capsule())
            .help("Choose which elements stand on which side of Depth")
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
            Spacer(minLength: 0)
        }
        .frame(width: Self.width, height: Self.height, alignment: .top)
    }
}

// MARK: - In the depth

/// An element's words over their strokes: a bar in its part's colour on
/// each word's stroke, and the words themselves above the first, readable,
/// at the depth of their layer — children of the layer entities, so spread,
/// focus and Show / Hide carry them.
@MainActor
enum DepthElementOverlays {
    /// Smaller than first made, and in serif (8 Dec 2026, Frode: "do not
    /// show it as large as it does now, and make it a serif font").
    static let fontSize: CGFloat = 0.006

    /// The system's serif (New York), semibold, at the words' size.
    static var font: UIFont {
        let plain = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        return plain.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: fontSize) } ?? plain
    }

    /// `labels`: the element's words over the first of them; off when the
    /// sentences stand instead (DepthElementSentences).
    static func make(picks: [DepthElements.Pick], text: DepthText, layout: DepthOverviewLayout,
                     layers: [Entity?], labels: Bool = true, colour: (String) -> UIColor) -> [Entity] {
        var made: [Entity] = []
        var meshes: [String: MeshResource] = [:]
        let font = Self.font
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
                guard labels else { continue }
                let first = occurrence.words.lowerBound
                guard strokes.indices.contains(first), let layer = layers[section.words[first].layer] else { continue }
                let written = occurrence.words.map { section.words[$0].text }.joined(separator: " ")
                let mesh: MeshResource
                if let cached = meshes[written] {
                    mesh = cached
                } else {
                    mesh = MeshResource.generateText(written, extrusionDepth: 0.0002,
                                                     font: font)
                    meshes[written] = mesh
                }
                let bounds = mesh.bounds
                let label = Entity()
                let stroke = strokes[first]
                label.position = [stroke.x, stroke.y + 0.002, 0.003]
                let glyphs = ModelEntity(mesh: mesh, materials: [words])
                glyphs.position = [-bounds.min.x + 0.002, -bounds.min.y + 0.001, 0.0005]
                let back = ModelEntity(mesh: .generatePlane(width: bounds.extents.x + 0.003,
                                                            height: bounds.extents.y + 0.002, cornerRadius: 0.0008),
                                       materials: [backing])
                back.position = [(bounds.extents.x + 0.003) / 2, (bounds.extents.y + 0.002) / 2, 0]
                label.addChild(back)
                label.addChild(glyphs)
                layer.addChild(label)
                made.append(label)
            }
        }
        return made
    }
}

// MARK: - Its sentences

/// Unless the depth is time (8 Dec 2026, Frode): a picked element's
/// sentences in full, standing in front of the Overview's strokes (which
/// step back) where each one is in the text — only the element's own
/// words coloured, the rest plain.
@MainActor
enum DepthElementSentences {
    /// How far the strokes step back while sentences stand, in metres.
    static let strokesBack: Float = 0.05
    /// How far in front of its layer a sentence stands.
    static let forward: Float = 0.03
    /// At most this many sentences at once, so the room stays readable.
    static let limit = 40

    /// One sentence standing: its entity, its layer, and where it stands
    /// on the Overview (x, y in its metres).
    struct Standing {
        let entity: Entity
        let layer: Int
        let point: SIMD2<Float>
    }

    static func make(picks: [DepthElements.Pick], text: DepthText, layout: DepthOverviewLayout,
                     colour: (String) -> UIColor) -> [Standing] {
        var made: [Standing] = []
        // One card per sentence: every pick's words in it coloured.
        struct Key: Hashable { let section: Int; let start: Int; let end: Int }
        var sentences: [Key: [(range: Range<Int>, colour: UIColor)]] = [:]
        var order: [Key] = []
        for pick in picks {
            let tint = colour(pick.part)
            for occurrence in DepthElements.occurrences(of: pick.item.phrase, in: text) {
                let section = text.sections[occurrence.section]
                let span = DepthElements.sentence(around: occurrence.words, in: section)
                let key = Key(section: occurrence.section, start: span.lowerBound, end: span.upperBound)
                if sentences[key] == nil {
                    guard order.count < limit else { continue }
                    order.append(key)
                }
                sentences[key, default: []].append((occurrence.words, tint))
            }
        }
        for key in order {
            guard layout.wordStrokes.indices.contains(key.section) else { continue }
            let section = text.sections[key.section]
            let marks = sentences[key] ?? []
            // Where it stands: over its element's first word.
            guard let first = marks.first?.range.lowerBound,
                  layout.wordStrokes[key.section].indices.contains(first) else { continue }
            let stroke = layout.wordStrokes[key.section][first]
            let words = (key.start..<key.end).map { index -> DepthSentenceCard.Word in
                let mark = marks.first { $0.range.contains(index) }
                return .init(text: section.words[index].text, colour: mark.map { Color(uiColor: $0.colour) })
            }
            let entity = Entity()
            entity.name = "depth.sentence"
            entity.components.set(ViewAttachmentComponent(rootView: DepthSentenceCard(words: words)))
            made.append(Standing(entity: entity, layer: section.words[first].layer,
                                 point: [stroke.x, stroke.y + 0.03]))
        }
        return made
    }
}

/// A sentence in serif on a dark card: the element's words in their
/// part's colour, the others plain.
struct DepthSentenceCard: View {
    struct Word {
        let text: String
        let colour: Color?
    }
    let words: [Word]

    private var sentence: AttributedString {
        var out = AttributedString()
        for (index, word) in words.enumerated() {
            var run = AttributedString((index == 0 ? "" : " ") + word.text)
            if let colour = word.colour {
                run.foregroundColor = colour
                run.font = .system(size: 11, weight: .bold, design: .serif)
            } else {
                run.foregroundColor = .white.opacity(0.88)
            }
            out += run
        }
        return out
    }

    var body: some View {
        Text(sentence)
            .font(.system(size: 11, design: .serif))
            .multilineTextAlignment(.leading)
            .frame(width: 300, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.72)))
    }
}
#endif
