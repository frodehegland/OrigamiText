//
//  ReadingDepth.swift
//  Origami Text Vision
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  Depth on the bar under a reading (7 Dec 2026, Frode: "put this into a
//  form so that this can be spawned from an EPUB in Origami Text"), from
//  Odyssey in Space and Traces in Space. The text keeps its reading order in
//  the xy plane; each word stands in a layer, and each layer at its own
//  depth: the past of a story behind the page, prophecy in front of it.
//  The layers come from the book's depth record (`origami:depth`,
//  depth.json; ORIGAMI-DEPTH-RECORD.md); a book without one stands flat.
//
//  This file: the record and the text it places. ReadingDepthLayout lays it
//  out, ReadingDepthRender draws it, ReadingDepthRoom puts it in the room,
//  ReadingDepthViews holds its controls and cards.
//

#if os(visionOS)
import CoreGraphics
import Foundation

// MARK: - The text, in layers

/// One depth: where it stands, as a fraction of the spread, and its colour.
nonisolated struct DepthLayer: Sendable, Identifiable, Hashable {
    let id: String
    let index: Int
    let label: String
    let detail: String
    /// 0 is the text plane; negative behind it, positive in front.
    let position: Float
    /// Where it stands in the whole depth: its position over the span of
    /// all the layers' positions, so the deepest stands the full depth
    /// behind the frontmost (8 Dec 2026, Frode: depth in true metres).
    var depthFraction: Float = 0
    let rgb: SIMD3<Float>

    var color: CGColor { CGColor(srgbRed: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: 1) }
}

nonisolated struct DepthWord: Sendable {
    let text: String
    let layer: Int
    /// Index of the paragraph within its section.
    let paragraph: Int
}

nonisolated struct DepthParagraph: Sendable {
    /// The reading's paragraph id (`path#id`), to turn the reading there.
    let id: String
    /// The positional address, for people ("8C").
    let address: String
    let isHeading: Bool
    let words: Range<Int>
    let note: String?
}

/// From one heading (a Part, or level 1–3) to the next, as the addresses count them.
nonisolated struct DepthSection: Sendable, Identifiable {
    let id: Int
    let title: String
    let address: String
    let words: [DepthWord]
    let paragraphs: [DepthParagraph]
    /// Word counts by layer index.
    let layerCounts: [Int]
}

nonisolated struct DepthText: Sendable {
    let docID: String
    let axisName: String
    let behind: String
    let front: String
    let about: String
    let layers: [DepthLayer]
    /// The layer on the text plane: ghost marks and margin addresses go there.
    let planeLayer: Int
    /// The main wall: the record's default layer, the one most of the text
    /// stands in (mid-grey). Picked elements' sentences stand just before it.
    let mainLayer: Int
    let suggestedSpread: Float
    let sections: [DepthSection]
    /// Whether the book carries a depth record at all.
    let hasRecord: Bool
    /// The record says it is a rough draft.
    let isDraft: Bool
    /// Assignments that could not be applied.
    let issues: [String]
    /// The record places the text by time in the text (the AI's reading of
    /// when what is told happens) — not quotes, and not flat.
    let isTimeBased: Bool

    var totalWords: Int { sections.reduce(0) { $0 + $1.words.count } }

    func layerCounts() -> [Int] {
        sections.reduce(into: Array(repeating: 0, count: layers.count)) { total, section in
            for (index, count) in section.layerCounts.enumerated() { total[index] += count }
        }
    }

    /// Where a reading's paragraph is: section and paragraph index.
    func locate(paragraphID: String) -> (section: Int, paragraph: Int)? {
        for section in sections {
            if let index = section.paragraphs.firstIndex(where: { $0.id == paragraphID }) {
                return (section.id, index)
            }
        }
        return nil
    }
}

// MARK: - The record (ORIGAMI-DEPTH-RECORD.md)

nonisolated struct DepthRecord: Decodable, Sendable {
    struct Axis: Decodable, Sendable {
        let name: String?
        let behind: String?
        let front: String?
    }
    struct Layer: Decodable, Sendable {
        let id: String
        let label: String
        let detail: String?
        let position: Float
        let color: String?
    }
    struct Split: Decodable, Sendable {
        let at: String
        let layer: String
    }
    struct Assignment: Decodable, Sendable {
        /// The element's id; may be missing in a record made outside
        /// Origami for a book whose paragraphs have none (9 Dec 2026).
        let ref: String?
        /// The element's opening words, exactly: found by them when `ref`
        /// names no element.
        let starts: String?
        let address: String?
        let layer: String
        let scope: String?
        let splits: [Split]?
        let note: String?
    }

    let format: String
    let version: String?
    let about: String?
    /// What the depth is based on: "time" or "quotes" (8 Dec 2026); a
    /// record made before says nothing — time, unless its layers are the
    /// quotes analysis's own.
    let basis: String?
    /// A rough draft: the AI answered poorly and no one checked it.
    let draft: Bool?
    let axis: Axis?
    let spread: Float?
    let layers: [Layer]
    let `default`: String
    let assignments: [Assignment]
}

extension DepthText {
    /// Colours for layers the record leaves without one.
    nonisolated private static let fallbackColors = ["#ECE8DF", "#FF6B45", "#5FB3FF", "#F2B237", "#3FD0B0",
                                         "#9B8CFF", "#FF7AC8", "#C6F26B", "#B7C4D6"]

    /// What a depth is based on, as the headset offers it (9 Dec 2026,
    /// Frode: both kinds made for every book, a switch to choose).
    enum Basis: String, CaseIterable, Identifiable {
        case time
        case quotes
        var id: String { rawValue }
        var title: String {
            switch self {
            case .time: "Time"
            case .quotes: "Who is talking"
            }
        }
    }

    /// The reading's text and its book's depth record of that basis, read
    /// leniently: a record missing or unreadable leaves the text flat, on
    /// one layer.
    @MainActor
    static func read(docID: String, model: VisionModel, basis: Basis) -> DepthText? {
        guard let doc = model.document(docID), let body = doc.body, !body.isEmpty else { return nil }
        return make(docID: docID, body: body, record: records(docID: docID, model: model)[basis])
    }

    /// The book's depth records, one per basis: those kept beside it by
    /// the Mac's Analyse Depth come first — even for a book made in Author
    /// (8 Dec 2026, Frode: "make origami visionos use depth from origami
    /// macos if available") — then the book's own (Author's). Each is
    /// filed under what it says it is based on, whichever file it is in.
    @MainActor
    static func records(docID: String, model: VisionModel) -> [Basis: DepthRecord] {
        let bookID = BoundVolume.split(articleDocID: docID)?.volume ?? docID
        guard let entry = model.epubRecords.first(where: { $0.id == bookID }) else { return [:] }
        let folder = VisionModel.epubsRoot.appendingPathComponent(entry.folder, isDirectory: true)
        // One that will not read gives way to the next.
        func decoded(_ data: Data?) -> DepthRecord? {
            guard let data, let record = try? JSONDecoder().decode(DepthRecord.self, from: data),
                  record.format == "origami-depth", !record.layers.isEmpty else { return nil }
            return record
        }
        let candidates = [associatedRecord(book: entry.folder, kind: "depth", model: model),
                          associatedRecord(book: entry.folder, kind: "depth-quotes", model: model),
                          OrigamiEPUBImporter.recordData(inUnpackedFolder: folder, properties: "origami:depth",
                                                         fileName: "depth.json")].compactMap(decoded)
        var found: [Basis: DepthRecord] = [:]
        for record in candidates {
            let basis: Basis = isTimeBased(record) ? .time : .quotes
            if found[basis] == nil { found[basis] = record }
        }
        return found
    }

    /// A book's associated depth record (7 Dec 2026): written by the Mac's
    /// Analyse Depth to <community>/Depth/<book folder>.<kind>.json — kind
    /// "depth" for time, "depth-quotes" for who is talking (9 Dec 2026) —
    /// for any book, Author's too. Keep in step with DepthSidecar on the Mac.
    @MainActor
    static func associatedRecord(book folder: String, kind: String, model: VisionModel) -> Data? {
        let name = folder + "." + kind + ".json"
        if let community = model.index.folderURL {
            let scoped = community.startAccessingSecurityScopedResource()
            defer { if scoped { community.stopAccessingSecurityScopedResource() } }
            let url = community.appendingPathComponent("Depth", isDirectory: true).appendingPathComponent(name)
            var read: Data?
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { target in
                read = try? Data(contentsOf: target)
            }
            if let read { return read }
        }
        let local = VisionModel.epubsRoot.appendingPathComponent("Depth", isDirectory: true).appendingPathComponent(name)
        return try? Data(contentsOf: local)
    }

    nonisolated static func make(docID: String, body: [LiquidDoc.Paragraph], record: DepthRecord?) -> DepthText {
        // Layers: the record's, or one on the plane.
        let rawLayers = record?.layers ?? [DepthRecord.Layer(id: "text", label: "Text", detail: "The text as written",
                                                             position: 0, color: nil)]
        let positions = rawLayers.map(\.position)
        let span = (positions.max() ?? 0) - (positions.min() ?? 0)
        // The default layer — the one most of the text stands in — is
        // mid-grey, whatever colour the record gives it (8 Dec 2026, Frode);
        // with no default named, the one nearest the plane.
        let plane = rawLayers.firstIndex { $0.id == record?.default }
            ?? rawLayers.indices.min { abs(rawLayers[$0].position) < abs(rawLayers[$1].position) }
        let layers = rawLayers.enumerated().map { index, layer in
            var made = DepthLayer(id: layer.id, index: index, label: layer.label, detail: layer.detail ?? "",
                                  position: layer.position,
                                  rgb: index == plane ? [0.5, 0.5, 0.5]
                                      : rgb(hex: layer.color ?? fallbackColors[index % fallbackColors.count]))
            made.depthFraction = span > 0 ? layer.position / span : 0
            return made
        }
        let layerIndex = Dictionary(layers.map { ($0.id, $0.index) }, uniquingKeysWith: { first, _ in first })
        let defaultLayer = record.flatMap { layerIndex[$0.default] }
            ?? layers.min { abs($0.position) < abs($1.position) }?.index ?? 0
        let planeLayer = layers.min { abs($0.position) < abs($1.position) }?.index ?? 0

        var issues: [String] = []
        var elementAssignments: [String: DepthRecord.Assignment] = [:]
        var sectionAssignments: [String: DepthRecord.Assignment] = [:]
        /// An element's stable id: the part of `path#id` after the `#`.
        func ref(of paragraph: LiquidDoc.Paragraph) -> String {
            paragraph.id.split(separator: "#").last.map(String.init) ?? paragraph.id
        }

        // An element named by its opening words (9 Dec 2026, Frode: a
        // record Claude made for a Gutenberg book, whose paragraphs carry
        // no ids): found reading on from the last one found, so a speaker's
        // name that opens many paragraphs lands on the right one; failing
        // that, anywhere.
        func tokens(_ text: String) -> [String] {
            text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        }
        let bodyKeys = Set(body.map(ref(of:)))
        let byOpening = (record?.assignments ?? []).filter { assignment in
            assignment.scope != "section" && !(assignment.ref.map(bodyKeys.contains) ?? false)
                && !(assignment.starts ?? "").isEmpty
        }
        var openingKeys: [Int: String] = [:]   // index in byOpening → element key
        if !byOpening.isEmpty {
            let openings = body.filter { $0.tableID == nil }.map { paragraph -> (key: String, tokens: [String]) in
                var text = paragraph.text
                if let markdown = LiquidDoc.markdownHeading(in: text) { text = markdown.text }
                return (ref(of: paragraph), tokens(plain(text)))
            }
            var cursor = 0
            var taken = Set<String>()
            for (index, assignment) in byOpening.enumerated() {
                let wanted = Array(tokens(assignment.starts ?? "").prefix(8))
                guard !wanted.isEmpty else { continue }
                func begins(_ at: Int) -> Bool {
                    let have = openings[at].tokens
                    let length = min(wanted.count, have.count)
                    return length > 0 && !taken.contains(openings[at].key)
                        && Array(have.prefix(length)) == Array(wanted.prefix(length))
                        && (length == wanted.count || length == have.count)
                }
                if let found = (cursor..<openings.count).first(where: begins) ?? (0..<cursor).first(where: begins) {
                    openingKeys[index] = openings[found].key
                    taken.insert(openings[found].key)
                    cursor = found + 1
                }
            }
        }
        var openingIndex = 0
        for assignment in record?.assignments ?? [] {
            var key = assignment.ref ?? ""
            if assignment.scope != "section", !bodyKeys.contains(key), !(assignment.starts ?? "").isEmpty {
                defer { openingIndex += 1 }
                guard let found = openingKeys[openingIndex] else {
                    issues.append("“\(assignment.starts ?? "")”: no paragraph begins so")
                    continue
                }
                key = found
            }
            if assignment.scope == "section" {
                sectionAssignments[key] = assignment
            } else {
                elementAssignments[key] = assignment
            }
        }
        var used = Set<String>()
        func letters(_ ordinal: Int) -> String {
            var n = ordinal, out = ""
            while n > 0 {
                out = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + out
                n = (n - 1) / 26
            }
            return out
        }

        var sections: [DepthSection] = []
        var words: [DepthWord] = []
        var paragraphs: [DepthParagraph] = []
        var counts = Array(repeating: 0, count: layers.count)
        var sectionTitle = ""
        var sectionAddress = "1"
        var sectionNumber = 0
        var ordinal = 1
        /// Section-scoped layers in force, by heading level.
        var scopes: [(level: Int, layer: Int)] = []

        func closeSection() {
            guard !paragraphs.isEmpty else { return }
            sections.append(DepthSection(id: sections.count, title: sectionTitle, address: sectionAddress,
                                         words: words, paragraphs: paragraphs, layerCounts: counts))
            words = []
            paragraphs = []
            counts = Array(repeating: 0, count: layers.count)
        }

        for paragraph in body where paragraph.tableID == nil {
            var text = paragraph.text
            var level = paragraph.heading
            if let markdown = LiquidDoc.markdownHeading(in: text) {
                level = level ?? markdown.level
                text = markdown.text
            }
            text = plain(text)
            let key = ref(of: paragraph)

            // Addresses as the exporter counts them (OrigamiEPUB.addressedBody).
            let address: String
            // A Part (level 0, 11 Dec 2026) opens a section too, as the
            // exporters count it.
            if let level, (0...3).contains(level) {
                closeSection()
                sectionNumber += 1
                ordinal = 1
                address = "\(sectionNumber)"
                sectionTitle = text
                sectionAddress = address
            } else {
                if sectionNumber == 0 { sectionNumber = 1; ordinal = 1; sectionTitle = "" }
                ordinal += 1
                address = "\(sectionNumber)\(letters(ordinal))"
            }

            if let level {
                scopes.removeAll { $0.level >= level }
                if let assignment = sectionAssignments[key] {
                    used.insert(key)
                    if let layer = layerIndex[assignment.layer] {
                        scopes.append((level, layer))
                    } else {
                        issues.append("\(assignment.address ?? key): unknown layer “\(assignment.layer)”")
                    }
                }
            }
            guard !text.isEmpty else { continue }

            // Layer boundaries in this paragraph: (from where in the text, layer).
            var boundaries: [(String.Index, Int)] = [(text.startIndex, scopes.last?.layer ?? defaultLayer)]
            let assignment = elementAssignments[key]
            if let assignment {
                used.insert(key)
                if let layer = layerIndex[assignment.layer] {
                    boundaries = [(text.startIndex, layer)]
                } else {
                    issues.append("\(assignment.address ?? key): unknown layer “\(assignment.layer)”")
                }
                var searchFrom = text.startIndex
                for split in assignment.splits ?? [] {
                    guard let layer = layerIndex[split.layer] else {
                        issues.append("\(assignment.address ?? key): unknown layer “\(split.layer)”")
                        continue
                    }
                    // Exactly, else with any run of spaces or line breaks
                    // between its words (9 Dec 2026: a record made outside
                    // Origami from the source's wrapped lines).
                    let loose = split.at.split(whereSeparator: \.isWhitespace)
                        .map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s+")
                    guard let range = text.range(of: split.at, range: searchFrom..<text.endIndex)
                            ?? text.range(of: split.at)
                            ?? text.range(of: loose, options: .regularExpression, range: searchFrom..<text.endIndex)
                            ?? text.range(of: loose, options: .regularExpression) else {
                        issues.append("\(assignment.address ?? key): phrase not found “\(split.at)”")
                        continue
                    }
                    boundaries.append((range.lowerBound, layer))
                    searchFrom = range.lowerBound
                }
                boundaries.sort { $0.0 < $1.0 }
            }

            let first = words.count
            var boundary = 0
            for token in text.split(whereSeparator: \.isWhitespace) {
                while boundary + 1 < boundaries.count && token.startIndex >= boundaries[boundary + 1].0 {
                    boundary += 1
                }
                let layer = boundaries[boundary].1
                words.append(DepthWord(text: String(token), layer: layer, paragraph: paragraphs.count))
                counts[layer] += 1
            }
            paragraphs.append(DepthParagraph(id: paragraph.id, address: address, isHeading: level != nil,
                                             words: first..<words.count, note: assignment?.note))
        }
        closeSection()

        let unknown = Set(elementAssignments.keys).union(sectionAssignments.keys).subtracting(used)
        for key in unknown.sorted() {
            let address = elementAssignments[key]?.address ?? sectionAssignments[key]?.address
            issues.append("\(address ?? key): no element with this id")
        }

        return DepthText(docID: docID, axisName: record?.axis?.name ?? "Depth",
                         behind: record?.axis?.behind ?? "Behind", front: record?.axis?.front ?? "In front",
                         about: record?.about ?? "", layers: layers, planeLayer: planeLayer, mainLayer: plane ?? planeLayer,
                         suggestedSpread: record == nil ? 0 : DepthGeometry.defaultSpread,
                         sections: sections, hasRecord: record != nil, isDraft: record?.draft == true,
                         issues: issues, isTimeBased: isTimeBased(record))
    }

    /// Time-based: said so, or — a record from before the basis was
    /// written — any record but the quotes analysis's (its "quotes" layer).
    private nonisolated static func isTimeBased(_ record: DepthRecord?) -> Bool {
        guard let record else { return false }
        if let basis = record.basis { return basis == "time" }
        return !record.layers.contains { $0.id == "quotes" }
    }

    /// The paragraph's words without the reading's light markup.
    private nonisolated static func plain(_ text: String) -> String {
        var out = text.replacingOccurrences(of: "**", with: "")
        if out.hasPrefix("> ") { out.removeFirst(2) }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func rgb(hex: String) -> SIMD3<Float> {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = UInt32(digits, radix: 16) ?? 0xECE8DF
        return [Float((value >> 16) & 0xFF) / 255, Float((value >> 8) & 0xFF) / 255, Float(value & 0xFF) / 255]
    }
}

// MARK: - Depth and opacity

/// The only place that knows how layers map to z and opacity.
nonisolated enum DepthGeometry {
    /// The spread is the whole depth, frontmost layer to deepest, in
    /// metres: 1 m to start, up to 4 m (8 Dec 2026, Frode).
    static let maxSpread: Float = 4.0
    static let defaultSpread: Float = 1.0
    /// Opacity of layers far from the depth in focus.
    static let faintOpacity: Float = 0.12
    /// How far (in layer positions) a focus reaches.
    static let focusWidth: Float = 0.12

    static func z(for layer: DepthLayer, spread: Float) -> Float {
        layer.depthFraction * spread
    }

    /// With no focus every layer is fully visible; with one, layers near it stay bright.
    static func opacity(for layer: DepthLayer, focus: Float?) -> Float {
        guard let focus else { return 1 }
        let distance = abs(layer.position - focus)
        return max(faintOpacity, 1 - distance / focusWidth * (1 - faintOpacity))
    }

    static func letters(_ text: String) -> Int {
        text.unicodeScalars.count
    }

    static let muted = CGColor(srgbRed: 0xA9 / 255, green: 0xA5 / 255, blue: 0xB3 / 255, alpha: 1)
    static let ghost = CGColor(srgbRed: 0xA9 / 255, green: 0xA5 / 255, blue: 0xB3 / 255, alpha: 0.55)
}
#endif
