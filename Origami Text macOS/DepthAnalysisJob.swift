//
//  DepthAnalysisJob.swift
//  Origami Text
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  Analyse Depth… (7 Dec 2026, Frode: "we also need it for Origami for
//  texts not produced in Author, to be kept as an associated JSON"). A
//  book's row menu runs the same depth analysis as Author's AI Analysis
//  (DepthAnalysis.swift) with the model chosen in Settings, and keeps the
//  result beside the book, never inside it: the record a reader needs at
//  <community>/Depth/<book folder>.depth.json, so the headset's Depth finds
//  it (ReadingDepth.swift reads it when the book carries no depth record of
//  its own), and the whole analysis, answers and all, on this Mac, so
//  analysing again asks only about what changed.
//

import SwiftUI
import UniformTypeIdentifiers

/// Where a book's associated depth record is kept. Keep in step with
/// `DepthText.associatedRecord` on the headset (ReadingDepth.swift).
/// One file per basis (9 Dec 2026, Frode: both kinds of depth kept side by
/// side): time in <folder>.depth.json, as before; who is talking in
/// <folder>.depth-quotes.json.
nonisolated enum DepthSidecar {
    static let folderName = "Depth"

    private static func kind(_ basis: DepthBasis) -> String { basis == .quotes ? "depth-quotes" : "depth" }
    static func recordFileName(book folder: String, basis: DepthBasis) -> String {
        folder + "." + kind(basis) + ".json"
    }
    static func analysisFileName(book folder: String, basis: DepthBasis) -> String {
        folder + "." + kind(basis) + "-analysis.json"
    }

    /// In the community folder, for every device.
    static func communityURL(_ community: URL, book folder: String, basis: DepthBasis) -> URL {
        community.appendingPathComponent(folderName, isDirectory: true)
            .appendingPathComponent(recordFileName(book: folder, basis: basis))
    }

    /// The other copies of a book in the community folder that a record fits
    /// (10 Dec 2026, Frode): Author sends a letter again and again, each
    /// copy its own file and its own shelf entry on the headset, and the
    /// headset finds a record by the copy's own name — so a record made for
    /// one copy left the others flat. A copy is one with the same
    /// dc:identifier in which nearly every paragraph the record names
    /// (98 %) is found; a re-export from Author gives its paragraphs new ids
    /// and is left to an analysis of its own. Folder names, as the shelves
    /// give them.
    static func copies(of folder: String, record data: Data, in community: URL) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assignments = json["assignments"] as? [[String: Any]] else { return [] }
        let refs = Set(assignments.compactMap { $0["ref"] as? String })
        guard !refs.isEmpty else { return [] }
        let epubs = ((try? FileManager.default.contentsOfDirectory(at: community, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "epub" }
        func identifier(_ zip: ZipReader) -> String? {
            guard let opf = zip.entryNames.first(where: { $0.lowercased().hasSuffix(".opf") }),
                  let text = zip.entry(opf).flatMap({ String(data: $0, encoding: .utf8) }),
                  let open = text.range(of: "<dc:identifier"),
                  let start = text.range(of: ">", range: open.upperBound..<text.endIndex),
                  let end = text.range(of: "</dc:identifier>", range: start.upperBound..<text.endIndex)
            else { return nil }
            return text[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let own = epubs.first(where: { DepthBatchJob.folderName(for: $0) == folder }),
              let ownZip = try? ZipReader(url: own), let book = identifier(ownZip) else { return [] }
        let idPattern = try? NSRegularExpression(pattern: #"\bid="([^"]+)""#)
        var found: [String] = []
        for url in epubs {
            let name = DepthBatchJob.folderName(for: url)
            guard name != folder, let zip = try? ZipReader(url: url), identifier(zip) == book else { continue }
            var ids = Set<String>()
            for entry in zip.entryNames where [".html", ".xhtml", ".htm"].contains(where: { entry.lowercased().hasSuffix($0) }) {
                guard let text = zip.entry(entry).flatMap({ String(data: $0, encoding: .utf8) }) else { continue }
                let range = NSRange(text.startIndex..., in: text)
                idPattern?.enumerateMatches(in: text, range: range) { match, _, _ in
                    if let match, let r = Range(match.range(at: 1), in: text) { ids.insert(String(text[r])) }
                }
            }
            if Double(refs.filter(ids.contains).count) >= 0.98 * Double(refs.count) { found.append(name) }
        }
        return found
    }

    /// Associated JSON… (a book's row menu, 9 Dec 2026, Frode: "allow the
    /// user to choose the JSON and origami renames it and moves it"). A
    /// depth record made elsewhere is checked, named for the book and the
    /// basis it says it has (or, from before bases were written, quotes
    /// when it has a "quotes" layer), and moved into the community folder's
    /// Depth folder — asking first before it replaces one there. Said
    /// plainly how it went.
    @MainActor
    static func associate(with record: EPUBRecord, community: URL?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Associate")
        panel.message = String(format: String(localized: "Choose a depth record (.json) for “%@”."), record.title)
        guard panel.runModal() == .OK, let source = panel.url else { return }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        func tell(_ title: String, _ text: String, style: NSAlert.Style = .informational) {
            let alert = NSAlert()
            alert.alertStyle = style
            alert.messageText = title
            alert.informativeText = text
            alert.runModal()
        }
        guard let data = try? Data(contentsOf: source),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["format"] as? String == "origami-depth",
              let layers = json["layers"] as? [[String: Any]], !layers.isEmpty else {
            tell(String(localized: "Not a Depth Record"),
                 String(localized: "This file is not an Origami depth record: it needs \"format\": \"origami-depth\" and its layers."),
                 style: .warning)
            return
        }
        let basis: DepthBasis
        if let named = json["basis"] as? String {
            basis = named == DepthBasis.quotes.rawValue ? .quotes : .time
        } else {
            basis = layers.contains { $0["id"] as? String == "quotes" } ? .quotes : .time
        }
        guard let community else {
            tell(String(localized: "No Community Folder"),
                 String(localized: "Choose the community folder first (File ▸ Choose Community Folder…): the headset reads depth records from there."),
                 style: .warning)
            return
        }
        let communityScoped = community.startAccessingSecurityScopedResource()
        defer { if communityScoped { community.stopAccessingSecurityScopedResource() } }
        let target = communityURL(community, book: record.folder, basis: basis)
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: target.path), target.standardizedFileURL != source.standardizedFileURL {
            let alert = NSAlert()
            alert.messageText = String(format: String(localized: "Replace the %@ depth already kept for this book?"),
                                       basis == .quotes ? DepthBasis.quotes.title : DepthBasis.time.title)
            alert.informativeText = target.lastPathComponent
            alert.addButton(withTitle: String(localized: "Replace"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        try? fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinationError: NSError?
        var written = false
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordinationError) { url in
            written = (try? data.write(to: url, options: .atomic)) != nil
        }
        guard written else {
            tell(String(localized: "Could Not Keep It"),
                 coordinationError?.localizedDescription ?? String(localized: "The community folder could not be written to."),
                 style: .warning)
            return
        }
        // Moved: the chosen file goes once its copy is safely kept.
        if target.standardizedFileURL != source.standardizedFileURL { try? fileManager.removeItem(at: source) }
        let placed = (json["assignments"] as? [Any])?.count ?? 0
        tell(String(localized: "Associated"),
             String(format: String(localized: "Kept for “%@” as its %@ depth (%d passages placed): %@ in the community folder. Open Depth on the headset to see it."),
                    record.title, basis.title, placed, folderName + "/" + target.lastPathComponent))
    }
}

@MainActor @Observable
final class DepthAnalysisJob {
    static let shared = DepthAnalysisJob()

    private(set) var record: EPUBRecord?
    private(set) var isRunning = false
    private(set) var phase = ""
    private(set) var progress = 0.0
    private(set) var problem: String?
    private(set) var result: DepthAnalysisResult?
    /// Where the record was last written, for the window to say.
    private(set) var savedTo: String?
    /// What depth is based on (8 Dec 2026, Frode, as in Author): time,
    /// read by the model, or quotes, read from the marks. Remembered.
    var basis: DepthBasis = DepthBasis(rawValue: UserDefaults.standard.string(forKey: "DepthBasis") ?? "") ?? .time {
        didSet {
            UserDefaults.standard.set(basis.rawValue, forKey: "DepthBasis")
            // Each basis has its own analysis: show the one made before.
            if basis != oldValue, !isRunning, let record { select(record) }
        }
    }

    private var task: Task<Void, Never>?

    /// This Mac's copies, beside the shelf.
    static var localFolder: URL {
        AppModel.annotationsRootURL.deletingLastPathComponent()
            .appendingPathComponent(DepthSidecar.folderName, isDirectory: true)
    }

    /// The book to analyse; what was found before, if anything.
    func select(_ record: EPUBRecord) {
        guard !isRunning else { return }
        self.record = record
        problem = nil
        savedTo = nil
        progress = 0
        result = Self.earlier(book: record.folder, basis: basis)
    }

    func start(model: AppModel) {
        guard !isRunning, let record else { return }
        guard let body = model.searchableDoc(for: record)?.body, !body.isEmpty else {
            problem = String(localized: "This book has not been read into the library yet. Open it once, then try again.")
            return
        }
        let elements = Self.elements(of: body)
        let title = record.title
        let earlier = result
        let community = model.index.folderURL
        // By quotes: read from the marks at once — no model asked.
        if basis == .quotes {
            problem = nil
            var found = DepthAnalysis.byQuotes(elements: elements)
            found.includeInExport = earlier?.includeInExport ?? true
            result = found
            savedTo = Self.save(found, bookID: record.id, folder: record.folder, community: community)
            return
        }
        isRunning = true
        problem = nil
        task = Task {
            defer {
                isRunning = false
                phase = ""
            }
            let found = await DepthAnalysis.run(
                title: title, elements: elements, earlier: earlier,
                ask: { [weak self] prompt in await self?.ask(prompt) },
                progress: { [weak self] text, fraction in await self?.report(text, fraction) })
            guard var found else {
                if problem == nil && !Task.isCancelled {
                    problem = String(localized: "The model did not answer. Check Settings ▸ Models.")
                }
                return
            }
            found.model = OrigamiLLM.shared.selectedDisplayName
            result = found
            savedTo = Self.save(found, bookID: record.id, folder: record.folder, community: community)
        }
    }

    func stop() {
        task?.cancel()
    }

    /// The chosen model is small — Apple's, one built in, or one on this
    /// Mac or the local network — so Depth says so before it runs, as
    /// Author does (7 Dec 2026).
    var modelIsLimited: Bool {
        // By quotes no model is asked.
        basis == .time && Self.selectedModelIsLimited
    }

    /// The model chosen in Settings is a small one (the folder batch asks
    /// too). Judged by its size, not by where it runs (9 Dec 2026, Frode:
    /// Qwen 3.5 122B on this Mac was called small): Apple's built-in model
    /// is; one of Origami's own is when it is below the 35B; a model on
    /// this Mac or the local network (Ollama) is when its name says fewer
    /// than 30 billion parameters, or says no size at all; a model online
    /// is not.
    static var selectedModelIsLimited: Bool {
        let id = OrigamiLLM.shared.selectedID
        if id == "apple" { return true }
        if id.hasPrefix(OrigamiLLM.localPrefix) {
            let choice = LocalModelChoice.ladder.first { OrigamiLLM.localID($0) == id }
            return (choice?.minRAMGB ?? 0) < 32
        }
        guard id.hasPrefix("endpoint|") else { return false }
        let parts = id.split(separator: "|", maxSplits: 2).map(String.init)
        let base = parts.count > 1 ? parts[1] : ""
        let host = URL(string: base)?.host?.lowercased() ?? ""
        let nearby = host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".local")
            || host.hasPrefix("192.168.") || host.hasPrefix("10.")
        guard nearby else { return false }
        let name = parts.count > 2 ? parts[2] : ""
        return (parameterBillions(in: name) ?? 0) < 30
    }

    /// The size a model's name gives, in billions: "qwen3:32b" 32,
    /// "llama3.3:70b-instruct" 70, "mixtral:8x22b" 176, "gemma3:27b" 27.
    static func parameterBillions(in name: String) -> Double? {
        let lower = name.lowercased()
        guard let match = lower.range(of: #"(\d+x)?\d+(\.\d+)?b(?![a-z])"#, options: .regularExpression)
        else { return nil }
        let token = String(lower[match].dropLast())
        let pieces = token.split(separator: "x").compactMap { Double($0) }
        return pieces.count == 2 ? pieces[0] * pieces[1] : pieces.first
    }

    private func report(_ text: String, _ fraction: Double) {
        phase = text
        progress = fraction
    }

    private func ask(_ prompt: String) async -> String? {
        do {
            let answer = try await OrigamiLLM.shared.respond(instructions: nil, to: prompt, transformingContent: true)
            return answer.text.isEmpty ? nil : answer.text
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    // MARK: - Keeping it

    /// A book's analysis of a basis made before on this Mac, if any.
    static func earlier(book folder: String, basis: DepthBasis) -> DepthAnalysisResult? {
        let url = localFolder.appendingPathComponent(DepthSidecar.analysisFileName(book: folder, basis: basis))
        // Before 9 Dec 2026 one file held whichever basis was run last.
        let legacy = localFolder.appendingPathComponent(folder + ".depth-analysis.json")
        for candidate in [url, legacy] {
            guard let data = try? Data(contentsOf: candidate),
                  let found = try? JSONDecoder().decode(DepthAnalysisResult.self, from: data),
                  (found.basis ?? .time) == basis else { continue }
            return found
        }
        return nil
    }

    /// The whole analysis on this Mac; the record, in the community folder
    /// (and here too, for a Mac without one) — one file per basis. Returns
    /// where it went, for a window to say. Shared with the folder batch.
    @discardableResult
    static func save(_ result: DepthAnalysisResult, bookID: String, folder: String, community: URL?) -> String {
        let basis = result.basis ?? .time
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: localFolder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(result) {
            try? data.write(to: localFolder.appendingPathComponent(DepthSidecar.analysisFileName(book: folder, basis: basis)),
                            options: .atomic)
        }
        let about = (result.basis == .quotes
            ? "Made by Reader's Analyse Depth from who is talking — quotation marks, citations and endnotes (no AI); not reviewed by the author."
            : "Made by Reader's Analyse Depth with \(result.model); not reviewed by the author.")
            + (result.isDraft ? " A rough draft: " + (result.quality?.reasons.joined(separator: " ") ?? "") : "")
        let onlyHere = String(localized: "Kept on this Mac only: choose a community folder to share it with the headset.")
        guard let data = result.recordJSON(describes: bookID, generator: "Reader for macOS", about: about)
        else { return onlyHere }
        try? data.write(to: localFolder.appendingPathComponent(DepthSidecar.recordFileName(book: folder, basis: basis)),
                        options: .atomic)

        guard let community else { return onlyHere }
        let scoped = community.startAccessingSecurityScopedResource()
        defer { if scoped { community.stopAccessingSecurityScopedResource() } }
        let url = DepthSidecar.communityURL(community, book: folder, basis: basis)
        try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinationError: NSError?
        var written = false
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
            written = (try? data.write(to: target, options: .atomic)) != nil
        }
        guard written else { return onlyHere }
        // The same record beside every other copy of the book it fits (10 Dec
        // 2026), marked as copied — so a copy's own analysis, unmarked, is
        // never written over, and a copy is brought up to date when the
        // book is analysed again.
        var copied = 0
        if var marked = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            marked["copiedFrom"] = folder
            if let copyData = try? JSONSerialization.data(withJSONObject: marked, options: [.prettyPrinted, .sortedKeys]) {
                for copy in DepthSidecar.copies(of: folder, record: data, in: community) {
                    let target = DepthSidecar.communityURL(community, book: copy, basis: basis)
                    if let existing = try? Data(contentsOf: target),
                       let old = try? JSONSerialization.jsonObject(with: existing) as? [String: Any],
                       old["copiedFrom"] == nil { continue }
                    var ok = false
                    NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordinationError) { url in
                        ok = (try? copyData.write(to: url, options: .atomic)) != nil
                    }
                    if ok { copied += 1 }
                }
            }
        }
        let saved = String(format: String(localized: "Saved beside the book: %@ in the community folder."),
                           DepthSidecar.folderName + "/" + DepthSidecar.recordFileName(book: folder, basis: basis))
        guard copied > 0 else { return saved }
        return saved + " " + String(format: String(localized: "Also beside %d other copies of the book."), copied)
    }

    // MARK: - The text

    /// The reading's paragraphs as the headset numbers them
    /// (`DepthText.make`): ids after the "#", headings of level 1–3 opening
    /// sections, tables left out; an id seen before is not placed twice.
    static func elements(of body: [LiquidDoc.Paragraph]) -> [DepthAnalysisElement] {
        func letters(_ ordinal: Int) -> String {
            var n = ordinal, out = ""
            while n > 0 {
                out = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + out
                n = (n - 1) / 26
            }
            return out
        }
        var out: [DepthAnalysisElement] = []
        var seen = Set<String>()
        var section = 0
        var ordinal = 1
        for paragraph in body where paragraph.tableID == nil {
            var text = paragraph.text
            var level = paragraph.heading
            if let markdown = LiquidDoc.markdownHeading(in: text) {
                level = level ?? markdown.level
                text = markdown.text
            }
            text = text.replacingOccurrences(of: "**", with: "")
            // A block quotation (8 Dec 2026): by quotes, in front whole.
            let isQuotation = text.hasPrefix("> ")
            if isQuotation { text.removeFirst(2) }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let address: String
            if let level, (1...3).contains(level) {
                section += 1
                ordinal = 1
                address = "\(section)"
            } else {
                if section == 0 { section = 1; ordinal = 1 }
                ordinal += 1
                address = "\(section)\(letters(ordinal))"
            }
            let ref = paragraph.id.split(separator: "#").last.map(String.init) ?? paragraph.id
            guard !text.isEmpty, seen.insert(ref).inserted else { continue }
            // An endnote, in the Notes section the importer closes the
            // body with, under its "en-" id: by quotes, behind the page.
            out.append(DepthAnalysisElement(ref: ref, address: address, text: text, headingLevel: level,
                                            isNote: ref.hasPrefix("en-"), isQuotation: isQuotation))
        }
        return out
    }
}

// MARK: - The window

/// Analyse Depth: the book, the model, the run, and what it found.
struct DepthAnalysisView: View {
    @Environment(AppModel.self) private var model
    private var job: DepthAnalysisJob { DepthAnalysisJob.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            Divider()
            if let result = job.result {
                found(result)
            } else if !job.isRunning {
                ContentUnavailableView {
                    Label("Not Analysed Yet", systemImage: "square.3.layers.3d")
                } description: {
                    Text("Depth places the text in layers along z for the headset: for a story, the past of the tale behind the page and prophecy in front of it. The model chooses the layers, then reads the book in passages. A long book takes a while.")
                }
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 480)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(job.record?.title ?? String(localized: "No book chosen"))
                    .font(.title2.weight(.semibold))
                Text(job.basis == .quotes ? String(localized: "From quotation marks, citations and endnotes: no model asked")
                                          : String(localized: "Model: \(OrigamiLLM.shared.selectedDisplayName)"))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            // What depth is based on (8 Dec 2026, Frode).
            Picker("Based on", selection: Binding(get: { job.basis }, set: { job.basis = $0 })) {
                ForEach(DepthBasis.allCases) { basis in
                    Text(basis.title).tag(basis)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .disabled(job.isRunning)
            .help(job.basis.detail)
            if job.isRunning {
                Button("Stop") { job.stop() }
            } else {
                Button(job.result == nil ? "Analyse" : "Analyse Again") { job.start(model: model) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(job.record == nil || (job.basis == .time && !OrigamiLLM.shared.canRespond))
            }
        }
    }

    private func found(_ result: DepthAnalysisResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(result.axisName) · behind: \(result.behind) · in front: \(result.front)")
                .font(.headline)
            if let quality = result.quality, quality.isRough {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Rough draft").font(.callout.weight(.semibold))
                        ForEach(quality.reasons, id: \.self) { reason in
                            Text(reason).font(.caption).foregroundStyle(.secondary)
                        }
                        Text("Depth on the headset shows it as a draft. A larger model, chosen in Settings, does much better.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
            }
            if result.isMeaningful {
                List {
                    ForEach(result.layers.sorted { $0.position < $1.position }) { layer in
                        let count = result.assignments.filter { $0.layer == layer.id }.count
                        HStack {
                            Circle().fill(Color(depthHex: layer.color)).frame(width: 10, height: 10)
                            VStack(alignment: .leading) {
                                Text(layer.label)
                                Text(layer.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(layer.id == result.defaultLayer ? String(localized: "the rest") : "\(count)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(minHeight: 200)
                Text("\(result.assignments.count) passages stand off the page.")
                    .foregroundStyle(.secondary)
            } else {
                Text(result.basis == .quotes ? "Nothing in this book is in quotation marks or cites a source, and it has no endnotes: it stands on the page."
                                             : "The model found nothing in this book that calls for depth: it stands on the page.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if job.isRunning {
                ProgressView(value: job.progress) { Text(job.phase) }
            } else if job.modelIsLimited {
                Label(DepthAnalysis.limitedModelWarning, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem = job.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if let savedTo = job.savedTo {
                Label(savedTo, systemImage: "checkmark.circle").foregroundStyle(.secondary)
            }
            Text("Kept beside the book as an associated record, never written into the EPUB. The headset uses it before any depth record the book carries, even one made in Author.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private extension Color {
    /// "#RRGGBB".
    init(depthHex hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x999999
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}
