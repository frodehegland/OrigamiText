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

    /// A double pinch (8 Dec 2026, Frode): this one alone in the depth,
    /// every other put back to strokes.
    func showOnly(_ item: ReadingAnalysis.Item, part: ReadingAnalysis.Part) {
        picks = [Pick(part: part.title, item: item)]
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
        // Longer or shorter with the Overview's size, never larger type.
        let size = CGFloat(ReadingDepthRoom.shared.size)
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
                       height: CGFloat(DepthOverviewLayout.height) * size * pointsPerMeter)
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
                .frame(width: CGFloat(DepthOverviewLayout.width) * size * pointsPerMeter,
                       height: CGFloat(side == .top ? Self.topHeight : Self.bottomHeight) * pointsPerMeter)
            case .hidden:
                EmptyView()
            }
        }
        // Much more see-through than glass, its elements as they were,
        // and a hairline of white round it (8 Dec 2026, Frode).
        .background(RoundedRectangle(cornerRadius: 22).fill(Color.black.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.white.opacity(0.85), lineWidth: 0.75))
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
                // A pinch shows or hides it in the depth; a double pinch
                // shows it alone (8 Dec 2026, Frode). Either on the
                // Overview, where the whole reading stands.
                Text(item.title)
                    .font(.callout)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(picked ? Color.black : Color.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(picked ? colour : Color.white.opacity(0.08)))
                    .contentShape(.hoverEffect, Capsule())
                    .contentShape(Capsule())
                    .hoverEffect(.highlight)
                    .onTapGesture(count: 2) {
                        elements.showOnly(item, part: part)
                        ReadingDepthRoom.shared.section = nil
                    }
                    .onTapGesture {
                        elements.toggle(item, part: part)
                        ReadingDepthRoom.shared.section = nil
                    }
                    .help(item.detail.isEmpty ? "Show \(item.title) in the depth" : item.detail)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(item.title)
                    .accessibilityHint("Double tap to show only this one in the depth")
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

// MARK: - Its sentences

/// A picked element's sentences in full, written word for word in place of
/// their strokes (8 Dec 2026, Frode: "the elements chosen from one of the
/// panels needs to replace the line representing the text and not appear
/// in front … and only be twice the height of the placeholder lines").
/// Each word stands where its stroke was, twice the strokes' height,
/// all on one baseline and narrowed evenly to the strokes' measure; the
/// words all 1 cm in front of the main wall (8 Dec 2026, Frode: "make
/// any shown text be 1cm in front of the main wall"), so spread, focus and
/// Show / Hide of that layer carry them. Only the element's own words
/// coloured, the rest white. Small until the view is made large.
@MainActor
enum DepthElementSentences {
    /// At most this many sentences at once, so the room stays readable.
    static let limit = 40

    /// One word of the text: its section and index.
    struct WordKey: Hashable {
        let section: Int
        let word: Int
    }

    /// One word written: its entity (placed in its layer's space) and the
    /// layer it stands before — the main wall.
    struct Standing {
        let entity: Entity
        let layer: Int
    }

    /// The system's serif (New York) at a size in metres.
    private static func font(size: CGFloat, bold: Bool) -> UIFont {
        let plain = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        return plain.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? plain
    }

    /// How far in front of the main wall the words stand, in metres.
    static let forward: Float = 0.01

    static func make(picks: [DepthElements.Pick], text: DepthText, layout: DepthOverviewLayout,
                     colour: (String) -> UIColor) -> (standing: [Standing], replaced: Set<WordKey>) {
        var made: [Standing] = []
        var replaced: Set<WordKey> = []
        // The sentences, in order found; every pick's words in them coloured.
        struct Key: Hashable { let section: Int; let start: Int; let end: Int }
        var marks: [WordKey: UIColor] = [:]
        var order: [Key] = []
        var seen: Set<Key> = []
        for pick in picks {
            let tint = colour(pick.part)
            for occurrence in DepthElements.occurrences(of: pick.item.phrase, in: text) {
                let section = text.sections[occurrence.section]
                let span = DepthElements.sentence(around: occurrence.words, in: section)
                let key = Key(section: occurrence.section, start: span.lowerBound, end: span.upperBound)
                if !seen.contains(key) {
                    guard order.count < limit else { continue }
                    seen.insert(key)
                    order.append(key)
                }
                for index in occurrence.words { marks[WordKey(section: occurrence.section, word: index)] = tint }
            }
        }

        // Twice the strokes' height, glyphs centred on where the stroke was.
        let height = layout.strokeHeight * 2
        let plainFont = font(size: CGFloat(height), bold: false)
        let boldFont = font(size: CGFloat(height), bold: true)
        var meshes: [String: MeshResource] = [:]
        var materials: [UIColor: UnlitMaterial] = [:]
        func material(_ colour: UIColor) -> UnlitMaterial {
            if let made = materials[colour] { return made }
            let made = UnlitMaterial(color: colour)
            materials[colour] = made
            return made
        }
        let plain = UIColor(white: 0.95, alpha: 1)
        // One baseline for every word: placed by the font's own measure,
        // never by a word's ink (which rises and falls with its letters).
        // Its x-height is centred where the strokes ran.
        let reference = MeshResource.generateText("x", extrusionDepth: 0.00005, font: plainFont).bounds
        let baselineY = -layout.strokeHeight / 2 - (reference.min.y + reference.max.y) / 2
        // One narrowing for every word: the font's mean letter to the
        // strokes' letter unit, so the text keeps the strokes' measure
        // evenly instead of word by word.
        let alphabet = MeshResource.generateText("the quick brown fox jumps over a lazy dog",
                                                 extrusionDepth: 0.00005, font: plainFont).bounds
        // 33 letters and 8 spaces, a space about half a letter.
        let perLetter = alphabet.extents.x / 37
        let squeeze = perLetter > 0 ? min(1, layout.letterUnit / perLetter) : 1
        let gap = layout.letterUnit * DepthOverviewLayout.wordGapLetters

        for key in order {
            guard layout.wordStrokes.indices.contains(key.section) else { continue }
            let section = text.sections[key.section]
            let strokes = layout.wordStrokes[key.section]
            for index in key.start..<key.end where strokes.indices.contains(index) && section.words.indices.contains(index) {
                let wordKey = WordKey(section: key.section, word: index)
                guard replaced.insert(wordKey).inserted else { continue }
                let stroke = strokes[index]
                guard stroke.width > 0 else { continue }
                let word = section.words[index].text
                let tint = marks[wordKey]
                let cacheKey = (tint == nil ? "r:" : "b:") + word
                let mesh: MeshResource
                if let cached = meshes[cacheKey] {
                    mesh = cached
                } else {
                    mesh = MeshResource.generateText(word, extrusionDepth: 0.00005,
                                                     font: tint == nil ? plainFont : boldFont)
                    meshes[cacheKey] = mesh
                }
                let bounds = mesh.bounds
                guard bounds.extents.x > 0 else { continue }
                // The even narrowing, and a little more only where a long
                // word would reach into the next.
                let fit = min(squeeze, (stroke.width + gap * 0.8) / bounds.extents.x)
                let glyphs = ModelEntity(mesh: mesh, materials: [material(tint ?? plain)])
                glyphs.name = "depth.sentence.word"
                glyphs.scale = [fit, 1, 1]
                glyphs.position = [stroke.x - bounds.min.x * fit, stroke.y + baselineY, forward]
                made.append(Standing(entity: glyphs, layer: text.mainLayer))
            }
        }
        return (made, replaced)
    }
}
#endif
