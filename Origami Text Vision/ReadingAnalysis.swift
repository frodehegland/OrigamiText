//
//  ReadingAnalysis.swift
//  Origami Text Vision
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  Author's AI Analysis, read on the headset (7 Dec 2026, Frode: "move all
//  of this AI Analysis to Origami Text visionOS now") — the same as Author
//  visionOS's (AIAnalysisPanel, AnalysisCards; keep in step). The book's
//  Visual-Meta record carries Author's `analysis` (AuthorKit's
//  OrigamiDocument.Analysis): Analysis on the bar under a reading puts its
//  panel in the room, in front of the reading — the people, places, terms,
//  dates and the rest, each with every place it is in the text. A row
//  pinched and held, then pulled, comes out as a card between the reading
//  and the reader's head; let go, it stays, selected. A card shows only its
//  term; a double tap shows all of it, its ✕ too. A tap selects it or lets
//  it go; selected, a line in its own shade of its part's colour curves
//  from just behind it to every paragraph on the page that names it —
//  never across the card. Dragged, it moves, turning to the reader; let
//  go, it is kept between the reading and the head.
//
//  Lines meet a paragraph's first line, not the word: the page's
//  paragraphs say where they stand (onGeometryChange), as an endnote's
//  mark does.
//

#if os(visionOS)
import SwiftUI
import RealityKit
import UIKit

// MARK: - The record

/// The `analysis` object of a book's Visual-Meta record, as AuthorKit
/// writes it, read leniently: any key may be missing.
struct ReadingAnalysis {

    struct Item: Hashable, Identifiable {
        let phrase: String
        let title: String
        let detail: String
        var id: String { title + "|" + phrase }
    }

    struct Part: Identifiable {
        let title: String
        let symbol: String
        let items: [Item]
        var id: String { title }

        /// Its cards' and lines' colour in the room — Author's.
        var colour: UIColor {
            switch title {
            case "People": .systemBlue
            case "Places": .systemGreen
            case "Organisations": .systemOrange
            case "Artifacts": .systemBrown
            case "Events": .systemPurple
            case "Keywords": .systemTeal
            case "Concepts": .systemYellow
            case "Acronyms": .systemPink
            case "Dates": .systemIndigo
            case "Amounts": .systemMint
            case "Links & IDs": .systemCyan
            default: .systemGray
            }
        }
    }

    var sentence = ""
    var summary = ""
    var facts: [(String, String)] = []
    var words = 0
    var readingMinutes = 0
    var grade: Double?
    var parts: [Part] = []

    var isEmpty: Bool { parts.isEmpty && sentence.isEmpty && summary.isEmpty }

    /// The open book's analysis, from its unpacked folder; nil if it has none.
    @MainActor
    static func read(docID: String, model: VisionModel) -> ReadingAnalysis? {
        let bookID = BoundVolume.split(articleDocID: docID)?.volume ?? docID
        guard let record = model.epubRecords.first(where: { $0.id == bookID }) else { return nil }
        let folder = VisionModel.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
        guard let data = OrigamiEPUBImporter.recordData(inUnpackedFolder: folder,
                                                        properties: "origami:visual-meta",
                                                        fileName: "visual-meta.json"),
              let meta = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let analysis = meta["analysis"] as? [String: Any] else { return nil }
        let made = ReadingAnalysis(analysis, concepts: meta["concepts"] as? [[String: Any]] ?? [])
        return made.isEmpty ? nil : made
    }

    init(_ record: [String: Any], concepts: [[String: Any]]) {
        func text(_ key: String, in dictionary: [String: Any] = record) -> String {
            (dictionary[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        func list(_ key: String) -> [[String: Any]] { record[key] as? [[String: Any]] ?? [] }

        sentence = text("sentence")
        summary = text("summary")
        facts = [("Genre", text("genre")), ("Audience", text("audience")), ("Tone", text("tone"))]
            .filter { !$0.1.isEmpty }
        let counts = record["counts"] as? [String: Any] ?? [:]
        words = (counts["words"] as? NSNumber)?.intValue ?? 0
        readingMinutes = (counts["readingMinutes"] as? NSNumber)?.intValue ?? 0
        grade = ((record["readability"] as? [String: Any])?["fleschKincaidGrade"] as? NSNumber)?.doubleValue

        let kinds: [(String, String, String)] = [
            ("person", "People", "person"), ("place", "Places", "mappin.and.ellipse"),
            ("organization", "Organisations", "building.2"), ("artifact", "Artifacts", "cube"),
            ("event", "Events", "calendar.badge.clock"),
        ]
        let entities = list("entities")
        for (kind, title, symbol) in kinds {
            let items = entities.filter { ($0["kind"] as? String) == kind }.compactMap { entity -> Item? in
                let name = text("name", in: entity)
                return name.isEmpty ? nil : Item(phrase: name, title: name, detail: text("description", in: entity))
            }
            if !items.isEmpty { parts.append(Part(title: title, symbol: symbol, items: items)) }
        }
        let keywords = (record["keywords"] as? [String] ?? []).filter { !$0.isEmpty }
            .map { Item(phrase: $0, title: $0, detail: "") }
        // The concepts the analysis suggested, by id among the book's own.
        let conceptIDs = Set(record["exportConcepts"] as? [String] ?? [])
        let suggested = concepts.filter { ($0["id"] as? String).map(conceptIDs.contains) ?? false }
            .compactMap { concept -> Item? in
                let name = text("name", in: concept)
                return name.isEmpty ? nil : Item(phrase: name, title: name, detail: text("description", in: concept))
            }
        func mentions(_ key: String) -> [Item] {
            list(key).compactMap { entry in
                let words = text("text", in: entry)
                return words.isEmpty ? nil : Item(phrase: words, title: words, detail: text("value", in: entry))
            }
        }
        let groups: [(String, String, [Item])] = [
            ("Keywords", "tag", keywords),
            ("Concepts", "circle.hexagongrid", suggested),
            ("Acronyms", "textformat.abc", list("acronyms").compactMap { entry in
                let short = text("short", in: entry)
                return short.isEmpty ? nil : Item(phrase: short, title: short, detail: text("expansion", in: entry))
            }),
            ("Dates", "calendar", mentions("dates")),
            ("Amounts", "number", mentions("quantities")),
            ("Links & IDs", "link", list("identifiers").compactMap { entry in
                let value = text("value", in: entry)
                return value.isEmpty ? nil : Item(phrase: value, title: value, detail: text("kind", in: entry).uppercased())
            }),
            ("Sections", "list.bullet.indent", list("sections").compactMap { entry in
                let heading = text("heading", in: entry)
                return heading.isEmpty ? nil : Item(phrase: heading, title: heading, detail: text("text", in: entry))
            }),
        ]
        for (title, symbol, items) in groups where !items.isEmpty {
            parts.append(Part(title: title, symbol: symbol, items: items))
        }
    }

    // MARK: Places

    struct Place: Identifiable {
        let paragraphID: String
        let heading: String
        let sentence: String
        var id: String { paragraphID }
    }

    /// Every paragraph naming the phrase as a whole word, any case, with
    /// the sentence it is in and the heading it is under.
    @MainActor
    static func places(of phrase: String, docID: String, model: VisionModel) -> [Place] {
        let needle = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, let doc = model.document(docID) else { return [] }
        // Asked in a panel's body, so on every redraw (8 Dec 2026): found
        // once per phrase and version of the text — its paragraphs' count,
        // ends and length — and kept.
        let body = doc.body ?? []
        let length = body.reduce(0) { $0 + $1.text.utf16.count }
        let key = [docID, needle, String(body.count), body.first?.id ?? "", body.last?.id ?? "",
                   String(length)].joined(separator: "\u{1F}")
        if let known = placesCache[key] { return known }
        let found = search(needle, in: doc)
        if placesCache.count > 64 { placesCache.removeAll() }
        placesCache[key] = found
        return found
    }

    @MainActor private static var placesCache: [String: [Place]] = [:]

    @MainActor
    private static func search(_ needle: String, in doc: LiquidDoc) -> [Place] {
        guard let pattern = try? NSRegularExpression(
                pattern: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: needle) + "(?![\\p{L}\\p{N}])",
                options: [.caseInsensitive]) else { return [] }
        var places: [Place] = []
        var heading = ""
        for paragraph in VisionReaderView.readable(of: doc) {
            let plain = ContextQuery.plain(paragraph.text)
            if paragraph.effectiveHeading != nil {
                heading = plain.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let string = plain as NSString
            guard let match = pattern.firstMatch(in: plain, range: NSRange(location: 0, length: string.length)) else { continue }
            var sentence = match.range
            string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .bySentences) { _, range, _, stop in
                if NSLocationInRange(match.range.location, range) {
                    sentence = range
                    stop.pointee = true
                }
            }
            places.append(Place(paragraphID: paragraph.id, heading: heading,
                                sentence: string.substring(with: sentence).trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return places
    }
}

// MARK: - In the room

@MainActor @Observable
final class ReadingAnalysisRoom {
    static let shared = ReadingAnalysisRoom()

    struct Card: Identifiable {
        let id: String
        let docID: String
        let title: String
        let detail: String
        let part: String
        let paragraphIDs: [String]
        let colour: UIColor
    }

    /// The reading whose Analysis panel stands; nil, none.
    private(set) var panelDocID: String?
    private(set) var cards: [Card] = []
    private(set) var selected: Set<String> = []
    private(set) var expanded: Set<String> = []

    @ObservationIgnored private var content: RealityViewContent?
    @ObservationIgnored private weak var model: VisionModel?
    @ObservationIgnored private weak var readerPanels: ReaderPanels?
    @ObservationIgnored private var tick: EventSubscription?
    @ObservationIgnored private let root: Entity = {
        let entity = Entity()
        entity.name = "analysis.room"
        return entity
    }()
    @ObservationIgnored private var panelEntity: Entity?
    @ObservationIgnored private var panelPlace: Transform?
    @ObservationIgnored private var panelDragStart: SIMD3<Float>?
    @ObservationIgnored private var cardEntities: [String: Entity] = [:]
    @ObservationIgnored private var places: [String: Transform] = [:]
    @ObservationIgnored private var dragStart: [String: SIMD3<Float>] = [:]
    @ObservationIgnored private var pullingID: String?
    @ObservationIgnored private var pullStart: SIMD3<Float>?
    @ObservationIgnored private var lines: [String: Line] = [:]

    /// Where each watched paragraph stands on its page, by "docID|paragraphID".
    @ObservationIgnored private var frames: [String: CGRect] = [:]

    func install(in content: RealityViewContent, model: VisionModel, readerPanels: ReaderPanels) {
        self.content = content
        self.model = model
        self.readerPanels = readerPanels
        root.removeFromParent()
        content.add(root)
        tick = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.frame() }
        }
    }

    // MARK: State

    func isPanelOpen(_ docID: String) -> Bool { panelDocID == docID }

    func togglePanel(_ docID: String) {
        if panelDocID == docID {
            closePanel()
        } else {
            panelEntity?.removeFromParent()
            panelEntity = nil
            panelPlace = nil
            panelDocID = docID
        }
    }

    func closePanel() {
        panelEntity?.removeFromParent()
        panelEntity = nil
        panelDocID = nil
    }

    func isSelected(_ id: String) -> Bool { selected.contains(id) }
    func isExpanded(_ id: String) -> Bool { expanded.contains(id) }

    func toggleSelected(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    func toggleExpanded(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    func close(_ id: String) {
        cards.removeAll { $0.id == id }
        selected.remove(id)
        expanded.remove(id)
        places[id] = nil
        cardEntities[id]?.removeFromParent()
        cardEntities[id] = nil
    }

    /// The reading asks where this paragraph stands: a selected card names it.
    func watches(_ docID: String, _ paragraphID: String) -> Bool {
        cards.contains { $0.docID == docID && selected.contains($0.id) && $0.paragraphIDs.contains(paragraphID) }
    }

    func note(_ docID: String, _ paragraphID: String, frame: CGRect) {
        frames[docID + "|" + paragraphID] = frame
    }

    // MARK: Cards out

    func card(_ item: ReadingAnalysis.Item, part: ReadingAnalysis.Part, docID: String, model: VisionModel) -> Card {
        Card(id: docID + "|" + item.id, docID: docID, title: item.title, detail: item.detail, part: part.title,
             paragraphIDs: ReadingAnalysis.places(of: item.phrase, docID: docID, model: model).map(\.paragraphID),
             colour: part.colour)
    }

    /// Its lines a shade of their own: its part's colour, lighter, turned a
    /// little for each card of that part already out (Author's).
    private func shaded(_ card: Card) -> Card {
        let siblings = cards.filter { $0.part == card.part }.count
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        guard card.colour.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else { return card }
        let steps: [CGFloat] = [0, 0.045, -0.045, 0.09, -0.09]
        let turned = (hue + steps[siblings % steps.count] + 1).truncatingRemainder(dividingBy: 1)
        let colour = UIColor(hue: turned, saturation: saturation * 0.8, brightness: min(1, brightness * 1.12 + 0.05), alpha: 1)
        return Card(id: card.id, docID: card.docID, title: card.title, detail: card.detail, part: card.part,
                    paragraphIDs: card.paragraphIDs, colour: colour)
    }

    /// Into the Room, without a pull: between the reading and the head.
    func add(_ card: Card) {
        if !cards.contains(where: { $0.id == card.id }) { cards.append(shaded(card)) }
        places[card.id] = startPlace(docID: card.docID).map { position in
            Transform(scale: .one, rotation: facingHead(from: position) ?? simd_quatf(), translation: position)
        }
        selected.insert(card.id)
    }

    /// A row pulled out of the panel: the card made between the reading and
    /// the head, then following the hand's travel; let go, kept there,
    /// selected.
    func pull(_ make: () -> Card, id: String, docID: String, travel: SIMD3<Float>, ended: Bool) {
        if pullingID != id {
            pullingID = id
            pullStart = startPlace(docID: docID)
            if !cards.contains(where: { $0.id == id }) { cards.append(shaded(make())) }
        }
        if let start = pullStart {
            var position = start + travel
            if ended { position = betweenReadingAndHead(position, docID: docID) }
            places[id] = Transform(scale: .one, rotation: facingHead(from: position) ?? simd_quatf(), translation: position)
        }
        if ended {
            pullingID = nil
            pullStart = nil
            selected.insert(id)
        }
    }

    func drag(_ id: String, by travel: SIMD3<Float>, ended: Bool) {
        guard let entity = cardEntities[id], let card = cards.first(where: { $0.id == id }) else { return }
        let start = dragStart[id] ?? entity.position(relativeTo: nil)
        dragStart[id] = start
        var position = start + travel
        if ended {
            dragStart[id] = nil
            position = betweenReadingAndHead(position, docID: card.docID)
        }
        places[id] = Transform(scale: .one, rotation: facingHead(from: position) ?? entity.orientation(relativeTo: nil),
                               translation: position)
    }

    func dragPanel(by travel: SIMD3<Float>, ended: Bool) {
        guard let entity = panelEntity, let docID = panelDocID else { return }
        let start = panelDragStart ?? entity.position(relativeTo: nil)
        panelDragStart = start
        var position = start + travel
        if ended {
            panelDragStart = nil
            position = betweenReadingAndHead(position, docID: docID, by: 0.3)
        }
        panelPlace = Transform(scale: .one, rotation: facingHead(from: position) ?? entity.orientation(relativeTo: nil),
                               translation: position)
    }

    // MARK: Where things stand

    private func page(_ docID: String) -> Entity? {
        guard let page = readerPanels?.page(docID: docID), page.isEnabled, page.scene != nil else { return nil }
        return page
    }

    private func head() -> SIMD3<Float>? { readerPanels?.headPose()?.position }

    private func facingHead(from position: SIMD3<Float>) -> simd_quatf? {
        guard let head = head() else { return nil }
        let toward = head - position
        guard simd_length(toward) > 0.01 else { return nil }
        let direction = simd_normalize(toward)
        let yaw = simd_quatf(angle: atan2(direction.x, direction.z), axis: [0, 1, 0])
        let pitch = simd_quatf(angle: -asin(max(-1, min(1, direction.y))), axis: [1, 0, 0])
        return yaw * pitch
    }

    /// Kept between the reading and the head: at least `margin` in front of
    /// the page's face, at least 35 cm short of the head; a head too near
    /// for both, halfway.
    private func betweenReadingAndHead(_ position: SIMD3<Float>, docID: String, by margin: Float = 0.25) -> SIMD3<Float> {
        guard let page = page(docID) else { return position }
        let out = simd_normalize(page.convert(direction: [0, 0, 1], to: nil))
        let bounds = page.visualBounds(relativeTo: nil)
        let front = max(simd_dot(page.position(relativeTo: nil), out), simd_dot(bounds.min, out), simd_dot(bounds.max, out))
        let depth = simd_dot(position, out)
        var minimum = front + margin
        var maximum = Float.greatestFiniteMagnitude
        if let head = head() {
            maximum = simd_dot(head, out) - 0.35
            if maximum < minimum {
                minimum = (front + simd_dot(head, out)) / 2
                maximum = minimum
            }
        }
        let clamped = min(max(depth, minimum), maximum)
        return position + out * (clamped - depth)
    }

    /// Halfway along the look from the head to the reading.
    private func startPlace(docID: String) -> SIMD3<Float>? {
        guard let page = page(docID) else {
            guard let pose = readerPanels?.headPose() else { return nil }
            return pose.position + simd_normalize(pose.forward) * 0.6
        }
        guard let head = head() else { return betweenReadingAndHead(page.position(relativeTo: nil), docID: docID) }
        return betweenReadingAndHead(simd_mix(head, page.position(relativeTo: nil), SIMD3<Float>(repeating: 0.5)), docID: docID)
    }

    // MARK: Each frame

    private func frame() {
        guard let model else { return }
        // The panel, in front of its reading, a little to the right.
        if let docID = panelDocID {
            if let page = page(docID) {
                if panelEntity == nil {
                    let entity = Entity()
                    entity.components.set(ViewAttachmentComponent(rootView: ReadingAnalysisPanelInRoom(model: model, docID: docID)))
                    root.addChild(entity)
                    panelEntity = entity
                }
                if panelPlace == nil {
                    let right = simd_normalize(page.convert(direction: [1, 0, 0], to: nil))
                    let width = page.visualBounds(relativeTo: nil).extents.x
                    let position = betweenReadingAndHead(page.position(relativeTo: nil) + right * (width * 0.3), docID: docID, by: 0.3)
                    panelPlace = Transform(scale: .one, rotation: facingHead(from: position) ?? page.orientation(relativeTo: nil),
                                           translation: position)
                }
                if let panelPlace { panelEntity?.setTransformMatrix(panelPlace.matrix, relativeTo: nil) }
            } else {
                // The reading put away: its panel with it.
                closePanel()
            }
        }

        // The cards: their reading put away, they go too.
        for card in cards where page(card.docID) == nil && model.openDocIDs.contains(card.docID) == false {
            close(card.id)
        }
        for card in cards {
            let entity = cardEntities[card.id] ?? {
                let made = Entity()
                made.components.set(ViewAttachmentComponent(rootView: ReadingAnalysisCardView(card: card)))
                root.addChild(made)
                cardEntities[card.id] = made
                return made
            }()
            if places[card.id] == nil, let position = startPlace(docID: card.docID) {
                places[card.id] = Transform(scale: .one, rotation: facingHead(from: position) ?? simd_quatf(), translation: position)
            }
            if let place = places[card.id] { entity.setTransformMatrix(place.matrix, relativeTo: nil) }
        }

        drawLines()
    }

    // MARK: Lines

    private final class Line {
        let entity = Entity()
        var segments: [ModelEntity] = []
        let born = Date()
    }

    private static let segmentCount = 24
    private static let thickness: Float = 0.0015
    private static let drawTime: TimeInterval = 1.0

    /// From just behind each selected card, back toward the reading, to the
    /// first line of each paragraph on the page that names it.
    private func drawLines() {
        var seen = Set<String>()
        let now = Date()
        for card in cards where selected.contains(card.id) {
            guard let entity = cardEntities[card.id], let page = page(card.docID),
                  let pageSize = model?.figureGeometry.size(ofPage: card.docID),
                  pageSize.width > 1, pageSize.height > 1 else { continue }
            let width = page.visualBounds(relativeTo: page).extents.x
            guard width.isFinite, width > 0.01 else { continue }
            let perPoint = width / Float(pageSize.width)
            let world = Transform(matrix: entity.transformMatrix(relativeTo: nil))
            let back = -simd_normalize(world.rotation.act([0, 0, 1]))
            let from = (position: world.translation + back * 0.012, out: back, reach: Float(0.06))
            let pageOut = simd_normalize(page.convert(direction: [0, 0, 1], to: nil))
            for paragraphID in card.paragraphIDs.prefix(200) {
                guard let rect = frames[card.docID + "|" + paragraphID] else { continue }
                let y = rect.minY + 14
                // Scrolled off the page: no line to nowhere.
                guard y > 0, y < pageSize.height, rect.minX >= 0, rect.minX < pageSize.width else { continue }
                let local = SIMD3<Float>(Float(rect.minX - pageSize.width / 2) * perPoint,
                                         Float(pageSize.height / 2 - y) * perPoint, 0.004)
                let to = (position: page.convert(position: local, to: nil), out: pageOut, reach: Float(0.08))
                let key = card.id + "|" + paragraphID
                seen.insert(key)
                let line = lines[key] ?? makeLine(key, colour: card.colour)
                draw(line, from: from, to: to, now: now)
            }
        }
        for (key, line) in lines where !seen.contains(key) {
            line.entity.removeFromParent()
            lines[key] = nil
        }
    }

    private func makeLine(_ key: String, colour: UIColor) -> Line {
        let line = Line()
        let mesh = MeshResource.generateBox(width: Self.thickness, height: Self.thickness, depth: 1)
        let material = UnlitMaterial(color: colour)
        for _ in 0..<Self.segmentCount {
            let segment = ModelEntity(mesh: mesh, materials: [material])
            segment.isEnabled = false
            line.entity.addChild(segment)
            line.segments.append(segment)
        }
        root.addChild(line.entity)
        lines[key] = line
        return line
    }

    private typealias End = (position: SIMD3<Float>, out: SIMD3<Float>, reach: Float)

    private static func curve(_ a: End, _ b: End, _ t: Float) -> SIMD3<Float> {
        let c1 = a.position + a.out * a.reach, c2 = b.position + b.out * b.reach
        let u = 1 - t
        return u * u * u * a.position + 3 * u * u * t * c1 + 3 * u * t * t * c2 + t * t * t * b.position
    }

    /// Drawn out over a second when it first appears, then following.
    private func draw(_ line: Line, from a: End, to b: End, now: Date) {
        let x = min(now.timeIntervalSince(line.born) / Self.drawTime, 1)
        let progress = Float(x * x * (3 - 2 * x))
        let shown = Int((progress * Float(Self.segmentCount)).rounded(.up))
        for (index, segment) in line.segments.enumerated() {
            guard index < shown else {
                if segment.isEnabled { segment.isEnabled = false }
                continue
            }
            let start = Self.curve(a, b, Float(index) / Float(Self.segmentCount))
            let end = Self.curve(a, b, Float(index + 1) / Float(Self.segmentCount))
            let step = end - start
            let length = simd_length(step)
            guard length > 0 else { continue }
            segment.setPosition((start + end) / 2, relativeTo: nil)
            segment.setOrientation(simd_quatf(from: [0, 0, 1], to: step / length), relativeTo: nil)
            segment.setScale(SIMD3(1, 1, length), relativeTo: nil)
            if !segment.isEnabled { segment.isEnabled = true }
        }
    }
}

/// Points in the room's space (y down) to metres, y up.
private func roomTravel(_ t: Vector3D, _ metrics: PhysicalMetricsConverter) -> SIMD3<Float> {
    let m = { (v: Double) in Float(metrics.convert(CGFloat(v), to: .meters)) }
    return [m(t.x), -m(t.y), m(t.z)]
}

// MARK: - The panel

/// The panel in the room: the analysis's parts, each item's places, a ✕,
/// and a grab bar under it.
struct ReadingAnalysisPanelInRoom: View {
    let model: VisionModel
    let docID: String
    @Environment(\.physicalMetrics) private var metrics

    var body: some View {
        VStack(spacing: 14) {
            ReadingAnalysisPanel(model: model, docID: docID)
                .frame(width: 760, height: 820)
                .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button {
                        ReadingAnalysisRoom.shared.closePanel()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 36, height: 36)
                            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .padding(18)
                    .accessibilityLabel("Close Analysis")
                }
            Capsule()
                .fill(.white.opacity(0.55))
                .frame(width: 180, height: 10)
                .padding(.vertical, 12)
                .padding(.horizontal, 40)
                .contentShape(Rectangle())
                .hoverEffect(.highlight)
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .immersiveSpace)
                    .onChanged { ReadingAnalysisRoom.shared.dragPanel(by: roomTravel($0.translation3D, metrics), ended: false) }
                    .onEnded { ReadingAnalysisRoom.shared.dragPanel(by: roomTravel($0.translation3D, metrics), ended: true) })
                .accessibilityLabel("Move Analysis")
        }
    }
}

struct ReadingAnalysisPanel: View {
    let model: VisionModel
    let docID: String
    @State private var chosen: ReadingAnalysis.Item?
    @State private var analysis: ReadingAnalysis?
    @State private var loaded = false
    @Environment(\.physicalMetrics) private var metrics

    var body: some View {
        NavigationSplitView {
            if let analysis, !analysis.isEmpty {
                List(selection: $chosen) {
                    overview(analysis)
                    ForEach(analysis.parts) { part in
                        Section {
                            ForEach(part.items) { item in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                    if !item.detail.isEmpty {
                                        Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                .tag(item)
                                // Pinched and held, then pulled: out into the
                                // room as a card. A plain drag still scrolls.
                                .simultaneousGesture(
                                    LongPressGesture(minimumDuration: 0.35)
                                        .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .immersiveSpace))
                                        .onChanged { value in pull(item, part: part, value, ended: false) }
                                        .onEnded { value in pull(item, part: part, value, ended: true) }
                                )
                                .contextMenu {
                                    Button("Into the Room", systemImage: "rectangle.portrait.and.arrow.forward") {
                                        let room = ReadingAnalysisRoom.shared
                                        room.add(room.card(item, part: part, docID: docID, model: model))
                                    }
                                }
                            }
                        } header: {
                            Label("\(part.title) (\(part.items.count))", systemImage: part.symbol)
                        }
                    }
                }
                .navigationTitle("Analysis")
            } else {
                ContentUnavailableView(loaded ? "No Analysis" : "Reading…", systemImage: "sparkle.magnifyingglass",
                                       description: Text(loaded ? "This book carries no AI Analysis. In Author, Export ▸ EPUB ▸ AI Analysis… puts one in." : ""))
                    .navigationTitle("Analysis")
            }
        } detail: {
            if let chosen, let part = analysis?.parts.first(where: { $0.items.contains(chosen) }) {
                ReadingAnalysisPlaces(model: model, docID: docID, item: chosen, part: part)
            } else {
                ContentUnavailableView("Choose Something", systemImage: "hand.point.left",
                                       description: Text("Every place it is in the book shows here."))
            }
        }
        .task(id: docID) {
            analysis = ReadingAnalysis.read(docID: docID, model: model)
            loaded = true
        }
    }

    @ViewBuilder private func overview(_ analysis: ReadingAnalysis) -> some View {
        if !analysis.sentence.isEmpty || !analysis.summary.isEmpty || !analysis.facts.isEmpty {
            Section {
                if !analysis.sentence.isEmpty { Text(analysis.sentence).font(.headline) }
                if !analysis.summary.isEmpty { Text(analysis.summary).font(.callout).foregroundStyle(.secondary) }
                ForEach(analysis.facts, id: \.0) { fact in
                    LabeledContent(fact.0, value: fact.1)
                }
                if analysis.words > 0 {
                    LabeledContent("Length", value: "\(analysis.words) words · \(analysis.readingMinutes) min")
                }
                if let grade = analysis.grade {
                    LabeledContent("Reading Level", value: String(format: "Grade %.1f", grade))
                }
            } header: {
                Label("Overview", systemImage: "text.alignleft")
            }
        }
    }

    private func pull(_ item: ReadingAnalysis.Item, part: ReadingAnalysis.Part,
                      _ value: SequenceGesture<LongPressGesture, DragGesture>.Value, ended: Bool) {
        guard case .second(true, let drag?) = value else { return }
        let room = ReadingAnalysisRoom.shared
        room.pull({ room.card(item, part: part, docID: docID, model: model) }, id: docID + "|" + item.id, docID: docID,
                  travel: roomTravel(drag.translation3D, metrics), ended: ended)
    }
}

/// Where a chosen item is: each paragraph naming it, under its heading; a
/// pinch turns the reading there and lights it.
private struct ReadingAnalysisPlaces: View {
    let model: VisionModel
    let docID: String
    let item: ReadingAnalysis.Item
    let part: ReadingAnalysis.Part

    var body: some View {
        let places = ReadingAnalysis.places(of: item.phrase, docID: docID, model: model)
        List {
            Section {
                if !item.detail.isEmpty {
                    Text(item.detail).foregroundStyle(.secondary)
                }
                Button("Into the Room", systemImage: "rectangle.portrait.and.arrow.forward") {
                    let room = ReadingAnalysisRoom.shared
                    room.add(room.card(item, part: part, docID: docID, model: model))
                }
            } header: {
                Text(item.title).font(.title2).textCase(nil)
            }
            Section(places.isEmpty ? "Not found in the text" : "\(places.count) \(places.count == 1 ? "paragraph" : "paragraphs")") {
                ForEach(places) { place in
                    Button {
                        go(to: place.paragraphID)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            if !place.heading.isEmpty {
                                Text(place.heading).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(place.sentence).lineLimit(4)
                        }
                    }
                }
            }
        }
        .navigationTitle(item.title)
    }

    /// The reading turned to the paragraph, lit for three seconds — as a
    /// place pinched on a globe is.
    private func go(to paragraph: String) {
        model.readerJump[docID] = paragraph
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.easeIn(duration: 0.25)) { model.placeFlash[docID] = paragraph }
            try? await Task.sleep(for: .seconds(3))
            guard model.placeFlash[docID] == paragraph else { return }
            withAnimation(.easeOut(duration: 0.6)) { model.placeFlash[docID] = nil }
        }
    }
}

// MARK: - A card

/// Only its term; a double tap for all of it and its ✕. A tap selects or
/// lets go; a drag moves it.
struct ReadingAnalysisCardView: View {
    let card: ReadingAnalysisRoom.Card
    @Environment(\.physicalMetrics) private var metrics

    var body: some View {
        let room = ReadingAnalysisRoom.shared
        let selected = room.isSelected(card.id)
        let open = room.isExpanded(card.id)
        let colour = Color(uiColor: card.colour)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        Group {
            if open {
                HStack(alignment: .top, spacing: 14) {
                    Circle().fill(colour).frame(width: 14, height: 14).padding(.top, 9)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.part.uppercased())
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(card.title)
                            .font(.system(size: 26, weight: .semibold))
                            .lineLimit(2)
                        if !card.detail.isEmpty {
                            Text(card.detail)
                                .font(.system(size: 17))
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                        Text(card.paragraphIDs.count == 1 ? "1 paragraph" : "\(card.paragraphIDs.count) paragraphs")
                            .font(.system(size: 15))
                            .foregroundStyle(selected ? colour : .secondary)
                    }
                    Spacer(minLength: 0)
                    Button {
                        room.close(card.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 32, height: 32)
                            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .accessibilityLabel("Put the card away")
                }
                .padding(20)
                .frame(width: 400, alignment: .leading)
            } else {
                Text(card.title)
                    .font(.system(size: 26, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
            }
        }
        .glassBackgroundEffect(in: shape)
        .overlay(shape.strokeBorder(selected ? colour : .white.opacity(0.25), lineWidth: selected ? 3 : 1))
        .contentShape(.hoverEffect, shape)
        .hoverEffect(.highlight)
        .onTapGesture(count: 2) { room.toggleExpanded(card.id) }
        .onTapGesture { room.toggleSelected(card.id) }
        .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .immersiveSpace)
            .onChanged { room.drag(card.id, by: roomTravel($0.translation3D, metrics), ended: false) }
            .onEnded { room.drag(card.id, by: roomTravel($0.translation3D, metrics), ended: true) })
        .accessibilityLabel("\(card.part): \(card.title)")
        .accessibilityHint(open ? "Double tap to show only the term" : "Double tap to show all of it")
    }
}
#endif
