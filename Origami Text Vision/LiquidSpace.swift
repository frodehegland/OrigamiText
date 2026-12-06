//
//  LiquidSpace.swift
//  Origami Text Vision
//
//  Liquid Space (6 Dec 2026, Frode: "a sculpture of knowledge, like a
//  literal sculpture in front of me … a store of concepts and documents
//  which is curated by the user … quickly accessible from anywhere I am").
//  The architecture is LIQUID-SPACE-ARCHITECTURE.md at the repository's
//  root; this is its first step — the store and the gathering.
//
//  The store: `<community>/Liquid Space/`, every device's one Liquid Space,
//  with a mirror in Application Support so the headset works when the
//  folder is slow. One file per entry, `entries/<id>.json`, an append-only
//  log of events (added, relabelled, removed, restored) in the concept
//  library's manner: two devices' copies merge by uniting their events, so
//  nothing is lost when both add at once. An entry REFERS — to a reading,
//  a paragraph and its words, a Defined Concept's term, a place — and keeps
//  a snapshot of what it showed, never the thing itself.
//
//  Foundation only but for the room's root entity, so the format can move
//  to the Mac (and the LiquidKit package) unchanged.
//

#if os(visionOS)
import Foundation
import Observation
import SwiftUI
import RealityKit

// MARK: - The format

/// What an entry is and refers to. Open: every field but `type` and `title`
/// may be missing, and a type this build does not know shows as its title.
nonisolated struct LiquidEntryContent: Codable, Hashable, Sendable {
    /// document, concept, passage, note, place, dataset, picture, link, person.
    var type: String
    /// What the entry shows as: a title, a term, the words, a name.
    var title: String
    /// The reading it came from or is: its id in the library, its title,
    /// its DOI where it has one.
    var docID: String?
    var documentTitle: String?
    var doi: String?
    /// A passage: its paragraph and words, with a little either side.
    var paragraph: String?
    var quote: String?
    var prefix: String?
    var suffix: String?
    /// A Defined Concept: its definition as it read, and where that came from.
    var definition: String?
    var source: String?
    /// A place.
    var latitude: Double?
    var longitude: Double?
    /// A link, or a picture's path.
    var url: String?
    /// A note's own words.
    var text: String?
}

/// One thing that happened to an entry.
nonisolated struct LiquidEntryEvent: Codable, Hashable, Sendable {
    /// added, relabelled, removed, restored.
    var kind: String
    var at: Date
    var device: String?
    /// For added: what it is. For relabelled: the new label.
    var entry: LiquidEntryContent?
    var label: String?
    /// For added: where it was taken from (selection, card, bar, aside,
    /// globe, map…).
    var origin: String?
}

/// An entry's file: its id and its events.
nonisolated struct LiquidEntryRecord: Codable, Sendable {
    var id: String
    var events: [LiquidEntryEvent]

    /// The two copies' events as one, each once, in time order.
    func merged(with other: LiquidEntryRecord) -> LiquidEntryRecord {
        var seen = Set<LiquidEntryEvent>()
        let all = (events + other.events).filter { seen.insert($0).inserted }.sorted { $0.at < $1.at }
        return LiquidEntryRecord(id: id, events: all)
    }

    /// The entry as its events leave it; nil before it was added.
    var current: LiquidEntry? {
        var content: LiquidEntryContent?
        var label: String?
        var added = Date.distantPast
        var origin: String?
        var removed = false
        for event in events.sorted(by: { $0.at < $1.at }) {
            switch event.kind {
            case "added":
                if content == nil { added = event.at; origin = event.origin }
                content = event.entry ?? content
            case "relabelled": label = event.label
            case "removed": removed = true
            case "restored": removed = false
            default: break
            }
        }
        guard let content else { return nil }
        return LiquidEntry(id: id, content: content, label: label, added: added, origin: origin, removed: removed)
    }
}

/// An entry as it stands now.
nonisolated struct LiquidEntry: Identifiable, Hashable, Sendable {
    let id: String
    let content: LiquidEntryContent
    var label: String?
    let added: Date
    let origin: String?
    var removed: Bool

    var title: String { label ?? content.title }

    /// The symbol each kind wears.
    var symbol: String {
        switch content.type {
        case "document": "doc.text"
        case "concept": "capsule"
        case "passage": "text.quote"
        case "note": "note.text"
        case "place": "mappin.and.ellipse"
        case "dataset": "cube.transparent"
        case "picture": "photo"
        case "link": "link"
        case "person": "person"
        default: "circle"
        }
    }

    /// A line under the title: where it is from.
    var detail: String? {
        switch content.type {
        case "passage", "place": content.documentTitle
        case "concept": content.definition
        case "document": content.doi
        default: content.documentTitle
        }
    }

    /// The same thing gathered twice: the same reading, the same words, the
    /// same term, the same place.
    func isSame(as other: LiquidEntryContent) -> Bool {
        let a = content
        guard a.type == other.type else { return false }
        switch a.type {
        case "document": return a.docID != nil && a.docID == other.docID
        case "passage": return a.docID == other.docID && a.quote == other.quote
        case "concept", "person": return a.title.lowercased() == other.title.lowercased()
        case "place": return a.title.lowercased() == other.title.lowercased() && a.docID == other.docID
        default: return a == other
        }
    }
}

// MARK: - The store

@MainActor
@Observable
final class LiquidSpace {
    static let shared = LiquidSpace()

    /// Everything Liquid Space stands in the room under — added once, never
    /// cleared with a journal's room (as the cubes' root is).
    @ObservationIgnored let root = Entity()
    static let rootName = "liquidSpace"

    /// Every entry, newest first, removed ones included (the Tray hides them).
    private(set) var entries: [LiquidEntry] = []
    /// The entries shown: not removed.
    var shown: [LiquidEntry] { entries.filter { !$0.removed } }

    /// The community folder — set by the room.
    @ObservationIgnored var community: () -> URL? = { nil }
    @ObservationIgnored private var records: [String: LiquidEntryRecord] = [:]

    static let folderName = "Liquid Space"
    static let device = "Vision Pro"

    private init() {
        root.name = Self.rootName
    }

    // MARK: Reading

    /// Both copies read, each entry's events united; off the main thread.
    func reload() {
        let shared = community()
        Task { @MainActor in
            let read = await Task.detached(priority: .utility) { () -> [String: LiquidEntryRecord] in
                var merged = Self.readAll(in: Self.mirrorFolder)
                if let shared {
                    let scoped = shared.startAccessingSecurityScopedResource()
                    defer { if scoped { shared.stopAccessingSecurityScopedResource() } }
                    for (id, record) in Self.readAll(in: Self.folder(in: shared)) {
                        merged[id] = merged[id].map { $0.merged(with: record) } ?? record
                    }
                }
                return merged
            }.value
            // What was added here meanwhile stays.
            for (id, record) in read {
                records[id] = records[id].map { $0.merged(with: record) } ?? record
            }
            publish()
        }
    }

    nonisolated private static func readAll(in folder: URL) -> [String: LiquidEntryRecord] {
        let entries = folder.appendingPathComponent("entries", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: entries, includingPropertiesForKeys: nil) else {
            return [:]
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var out: [String: LiquidEntryRecord] = [:]
        for file in files where file.pathExtension == "json" {
            var coordinationError: NSError?
            var data: Data?
            NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &coordinationError) { url in
                data = try? Data(contentsOf: url)
            }
            if let data, let record = try? decoder.decode(LiquidEntryRecord.self, from: data) {
                out[record.id] = out[record.id].map { $0.merged(with: record) } ?? record
            }
        }
        return out
    }

    nonisolated static func folder(in community: URL) -> URL {
        community.appendingPathComponent(folderName, isDirectory: true)
    }

    nonisolated static var mirrorFolder: URL {
        URL.applicationSupportDirectory.appendingPathComponent(folderName, isDirectory: true)
    }

    private func publish() {
        entries = records.values.compactMap(\.current).sorted { $0.added > $1.added }
        // The sculpture, standing, follows what is gathered.
        LiquidSculpture.shared.rebuild()
    }

    // MARK: Gathering

    /// Adds a thing — or, gathered already, brings it back if it was
    /// removed. Nothing is asked. Returns the entry.
    @discardableResult
    func add(_ content: LiquidEntryContent, from origin: String) -> LiquidEntry? {
        if let existing = entries.first(where: { $0.isSame(as: content) }) {
            if existing.removed { record(existing.id, LiquidEntryEvent(kind: "restored", at: .now, device: Self.device)) }
            return entries.first { $0.id == existing.id }
        }
        let id = "e." + UUID().uuidString.lowercased()
        record(id, LiquidEntryEvent(kind: "added", at: .now, device: Self.device, entry: content, origin: origin))
        return entries.first { $0.id == id }
    }

    func remove(_ id: String) {
        record(id, LiquidEntryEvent(kind: "removed", at: .now, device: Self.device))
    }

    func restore(_ id: String) {
        record(id, LiquidEntryEvent(kind: "restored", at: .now, device: Self.device))
    }

    func relabel(_ id: String, _ label: String) {
        record(id, LiquidEntryEvent(kind: "relabelled", at: .now, device: Self.device, label: label))
    }

    /// Whether a thing is gathered already (and not removed).
    func holds(_ content: LiquidEntryContent) -> Bool {
        entries.contains { !$0.removed && $0.isSame(as: content) }
    }

    /// One event added to an entry, shown at once and written to both copies.
    private func record(_ id: String, _ event: LiquidEntryEvent) {
        var record = records[id] ?? LiquidEntryRecord(id: id, events: [])
        record.events.append(event)
        records[id] = record
        publish()
        let shared = community()
        Task.detached(priority: .utility) { Self.write(record, shared: shared) }
    }

    nonisolated private static func write(_ record: LiquidEntryRecord, shared: URL?) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        func save(in folder: URL) {
            let entries = folder.appendingPathComponent("entries", isDirectory: true)
            try? FileManager.default.createDirectory(at: entries, withIntermediateDirectories: true)
            let file = entries.appendingPathComponent(record.id + ".json")
            // Another device's events kept: what is on disk is united first.
            var merged = record
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(writingItemAt: file, options: .forMerging, error: &coordinationError) { url in
                if let data = try? Data(contentsOf: url),
                   let disk = try? { () throws -> LiquidEntryRecord in
                       let decoder = JSONDecoder()
                       decoder.dateDecodingStrategy = .iso8601
                       return try decoder.decode(LiquidEntryRecord.self, from: data)
                   }() {
                    merged = merged.merged(with: disk)
                }
                if let data = try? encoder.encode(merged) { try? data.write(to: url, options: .atomic) }
            }
            // Who made it, once.
            let space = folder.appendingPathComponent("space.json")
            if !FileManager.default.fileExists(atPath: space.path) {
                let head = #"{"format": "liquid-space/0.1", "title": "My Liquid Space", "note": "Made by Origami Text. See LIQUID-SPACE-ARCHITECTURE.md."}"#
                try? Data(head.utf8).write(to: space, options: .atomic)
            }
        }
        save(in: mirrorFolder)
        if let shared {
            let scoped = shared.startAccessingSecurityScopedResource()
            defer { if scoped { shared.stopAccessingSecurityScopedResource() } }
            save(in: folder(in: shared))
        }
    }

    // MARK: The Tray in the room

    /// Whether the Tray stands.
    private(set) var trayOpen = false
    @ObservationIgnored private var tray: Entity?
    /// Where the reader's head is and faces — set by the room.
    @ObservationIgnored var headPose: () -> (position: SIMD3<Float>, forward: SIMD3<Float>)? = { nil }
    /// What a pinched entry does — set by the room (open its reading at its
    /// paragraph, lit; show its place).
    @ObservationIgnored var unfurl: (LiquidEntry) -> Void = { _ in }

    /// The Tray before the reader — a little left of ahead and below the
    /// eyes — or put away.
    func toggleTray(head: (position: SIMD3<Float>, forward: SIMD3<Float>)?) {
        if trayOpen {
            tray?.removeFromParent()
            tray = nil
            trayOpen = false
            return
        }
        reload()
        let panel = Entity()
        panel.name = "liquidSpaceTray"
        panel.components.set(ViewAttachmentComponent(rootView: LiquidSpaceTray()))
        panel.components.set(BillboardComponent())
        var forward = head?.forward ?? [0, 0, -1]
        forward.y = 0
        forward = simd_length(forward) > 1e-3 ? simd_normalize(forward) : [0, 0, -1]
        let left = SIMD3<Float>(forward.z, 0, -forward.x)
        panel.position = (head?.position ?? [0, 1.5, 0]) + forward * 0.65 + left * 0.3 + [0, -0.15, 0]
        root.addChild(panel)
        tray = panel
        trayOpen = true
    }
}
#endif
