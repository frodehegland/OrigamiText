//
//  DepthBatch.swift
//  Origami Text
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  File ▸ Analyse Depth of a Folder… (9 Dec 2026, Frode: "a batch analysis
//  tool … to be given a folder and spend the time it needs to on any
//  documents in there, doing both the types of depth"). Every EPUB in the
//  folder and its subfolders, in the library or not, is read and given
//  both depths — Who is talking at once, from the text's own marks, then
//  Time, asked of the model chosen in Settings passage by passage, for as
//  long as it takes. Each record is kept as Analyse Depth keeps one
//  (DepthAnalysisJob.save), under the book's folder name — the name its
//  file gives it, as both shelves name a book — so the headset finds both
//  once the book is on its shelf, and its Depth offers Based on: Time or
//  Who is talking.
//
//  Checked the moment the folder is chosen (9 Dec 2026, Frode: "show the
//  warning before processing … the user will likely leave the computer"):
//  each EPUB's own identity is read, so a file whose name matches a
//  library book that is another work is named at once and left out —
//  its depth would land on the wrong paragraphs — and books analysed
//  before are marked, to skip or analyse again.
//
//  Parse references: the import now reads author–date references as
//  Author does (AuthorDateReferences) beside numbered ones, so every book
//  read here has its citations live; chosen, the library's own copies of
//  the books are read again at the end, so its readers show them now
//  rather than at the next launch.
//

import AppKit
import SwiftUI

@MainActor @Observable
final class DepthBatchJob {
    static let shared = DepthBatchJob()

    /// One EPUB of the folder, and how far it has come.
    struct Item: Identifiable {
        enum Stage: Equatable {
            case waiting
            case reading
            case quotes
            case time(Double)
            case done
            case failed(String)
            /// Left out before the run: why.
            case skipped(String)
        }
        let id: URL
        var title: String
        /// The book's folder name, as the shelves name it.
        var folder: String
        var stage: Stage = .waiting
        /// What was made: Who is talking, Time.
        var madeQuotes = false
        var madeTime = false
        /// References the import found in it.
        var references = 0
        var timeNote: String?
        /// The library book of the same folder name that is another work —
        /// its title; this file is left out.
        var collision: String?
        /// Both depths were made for it before, on this Mac.
        var analysedBefore = false
    }

    /// What to do with books analysed before. Remembered.
    enum Again: String, CaseIterable, Identifiable {
        case skip
        case analyse
        var id: String { rawValue }
        var title: String {
            switch self {
            case .skip: String(localized: "Skip Books Already Analysed")
            case .analyse: String(localized: "Analyse Them Again")
            }
        }
    }
    var again = Again(rawValue: UserDefaults.standard.string(forKey: "DepthBatchAgain") ?? "") ?? .skip {
        didSet { UserDefaults.standard.set(again.rawValue, forKey: "DepthBatchAgain") }
    }
    /// True while the folder's books are being checked, before any run.
    private(set) var isChecking = false

    var collisions: [Item] { items.filter { $0.collision != nil } }
    var analysedBefore: [Item] { items.filter { $0.analysedBefore && $0.collision == nil } }
    /// The books a run would take.
    var toAnalyse: [Item] {
        items.filter { $0.collision == nil && !(again == .skip && $0.analysedBefore) && $0.stage != .done }
    }

    private(set) var folder: URL?
    private(set) var items: [Item] = []
    private(set) var isRunning = false
    private(set) var phase = ""
    private(set) var finishedNote: String?
    /// Read references and refresh the library's copies. Remembered.
    var parseReferences = UserDefaults.standard.object(forKey: "DepthBatchParseReferences") as? Bool ?? true {
        didSet { UserDefaults.standard.set(parseReferences, forKey: "DepthBatchParseReferences") }
    }

    private var task: Task<Void, Never>?

    // MARK: Choosing

    func chooseFolder(model: AppModel) {
        guard !isRunning else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Choose")
        panel.message = String(localized: "Choose a folder: every EPUB in it, and in its folders, is given both depths.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folder = url
        finishedNote = nil
        items = Self.epubs(in: url).map {
            Item(id: $0, title: $0.deletingPathExtension().lastPathComponent, folder: Self.folderName(for: $0))
        }
        check(model: model)
    }

    /// Before any run: each file's own identity and title, read from its
    /// package (metadata only), against the library book of its folder
    /// name; and whether both depths were made for it before.
    private func check(model: AppModel) {
        guard let folder else { return }
        isChecking = true
        let urls = items.map(\.id)
        let library = Dictionary(model.epubRecords.map { ($0.folder, $0) }, uniquingKeysWith: { first, _ in first })
        Task {
            defer { isChecking = false }
            let read = await Task.detached(priority: .userInitiated) { () -> [URL: (id: String, identity: String, title: String)] in
                let scoped = folder.startAccessingSecurityScopedResource()
                defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
                var out: [URL: (id: String, identity: String, title: String)] = [:]
                for url in urls {
                    let working = FileManager.default.temporaryDirectory
                        .appendingPathComponent("OrigamiDepthBatch", isDirectory: true)
                        .appendingPathComponent(UUID().uuidString, isDirectory: true)
                    defer { try? FileManager.default.removeItem(at: working) }
                    guard let unpacked = try? OrigamiEPUBImporter.unpack(at: url, into: working) else { continue }
                    let meta = OrigamiEPUBImporter.importMetadata(inUnpackedFolder: working)
                    let name = url.deletingPathExtension().lastPathComponent
                    let identity = LiquidDoc.identityKeyID(inFileName: name) ?? name
                    out[url] = (meta.origamiID ?? identity, identity, unpacked.title)
                }
                return out
            }.value
            guard self.folder == folder else { return }
            for index in items.indices {
                let url = items[index].id
                if let found = read[url] {
                    items[index].title = found.title
                    // The same folder name, another work: not this book.
                    if let shelved = library[items[index].folder],
                       shelved.id != found.id, shelved.id != found.identity {
                        items[index].collision = shelved.title
                        items[index].stage = .skipped(String(localized: "Another book in the library has this name"))
                    }
                }
                let local = DepthAnalysisJob.localFolder
                let folderName = items[index].folder
                items[index].analysedBefore = [DepthBasis.quotes, .time].allSatisfy {
                    FileManager.default.fileExists(atPath: local.appendingPathComponent(
                        DepthSidecar.analysisFileName(book: folderName, basis: $0)).path)
                }
            }
        }
    }

    /// Every EPUB under a folder, in name order; hidden files left out.
    nonisolated static func epubs(in folder: URL) -> [URL] {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [] }
        var found: [URL] = []
        for case let url as URL in walker where url.pathExtension.lowercased() == "epub" {
            found.append(url)
        }
        return found.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// The name both shelves give a book's folder: its file's identity key,
    /// else its file name, with "/" and ":" made safe. Keep in step with
    /// AppModel's and VisionModel's imports.
    nonisolated static func folderName(for url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let identity = LiquidDoc.identityKeyID(inFileName: name) ?? name
        return identity.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
    }

    // MARK: Running

    func start(model: AppModel) {
        guard !isRunning, !isChecking, let folder, !toAnalyse.isEmpty else { return }
        let chosen = Set(toAnalyse.map(\.id))
        isRunning = true
        finishedNote = nil
        let community = model.index.folderURL
        let refresh = parseReferences
        task = Task {
            // The Mac stays awake for as long as it takes.
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled],
                reason: "Analysing depth for a folder of books")
            defer {
                ProcessInfo.processInfo.endActivity(activity)
                isRunning = false
                phase = ""
            }
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            // Who is talking for every book first (9 Dec 2026, Frode: a
            // book stuck in Time must not lose the rest): it asks no model,
            // so all of it is made before Time can stall.
            for index in items.indices where chosen.contains(items[index].id) {
                if Task.isCancelled { break }
                guard let book = await read(index) else { continue }
                whoIsTalking(index, book: book, community: community)
                if !Task.isCancelled { items[index].stage = .waiting }
            }
            // The model loaded before Time asks anything, with all the time
            // a large one needs (9 Dec 2026: a 74 GB model loading inside
            // the first book's request ran out its clock, and the next's).
            var refreshed = 0
            if !Task.isCancelled, await warmUp() {
                // Then Time, a book at a time, for as long as it takes; a
                // book that failed is tried once more at the end.
                var pending = items.indices.filter { chosen.contains(items[$0].id) && items[$0].madeQuotes }
                for pass in 0..<2 {
                    for index in pending {
                        if Task.isCancelled { break }
                        guard let book = await read(index) else { continue }
                        if pass == 1 { phase = String(format: String(localized: "Trying %@ again…"), book.title) }
                        await time(index, book: book, community: community)
                        // The library's own copy read again, with its references.
                        if refresh, items[index].stage == .done,
                           model.epubRecords.contains(where: { $0.folder == items[index].folder }) {
                            model.clearReadingDocFailure(for: items[index].folder)
                            refreshed += 1
                        }
                    }
                    pending = pending.filter { if case .failed = items[$0].stage { true } else { false } }
                    if pending.isEmpty || Task.isCancelled { break }
                }
            }
            if refreshed > 0 { model.rebuildEPUBIndex() }
            let done = items.filter { chosen.contains($0.id) && $0.stage == .done }.count
            let failed = items.filter { if case .failed = $0.stage { true } else { false } }.count
            finishedNote = Task.isCancelled
                ? String(localized: "Stopped. Start again to go on from where it stopped.")
                : String(format: String(localized: "%d of %d books given both depths%@."), done, chosen.count,
                         failed > 0 ? String(format: String(localized: "; %d need another try"), failed) : "")
        }
    }

    func stop() {
        task?.cancel()
    }

    /// A book read for analysis: its elements, its id and its title.
    private struct Book {
        let elements: [DepthAnalysisElement]
        let bookID: String
        let title: String
    }

    /// Unpacked and read off the main actor, into a folder of its own that
    /// goes when done; the shelf's store is never touched.
    private func read(_ index: Int) async -> Book? {
        let url = items[index].id
        items[index].stage = .reading
        phase = String(format: String(localized: "Reading %@…"), items[index].title)
        let read = await Task.detached(priority: .userInitiated) { () -> (OrigamiEPUBImporter.ImportResult, String)? in
            let working = FileManager.default.temporaryDirectory
                .appendingPathComponent("OrigamiDepthBatch", isDirectory: true)
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: working) }
            guard (try? OrigamiEPUBImporter.unpack(at: url, into: working)) != nil,
                  let result = try? OrigamiEPUBImporter.importDocument(inUnpackedFolder: working) else { return nil }
            let meta = OrigamiEPUBImporter.importMetadata(inUnpackedFolder: working)
            let name = url.deletingPathExtension().lastPathComponent
            let bookID = meta.origamiID ?? LiquidDoc.identityKeyID(inFileName: name) ?? name
            return (result, bookID)
        }.value
        guard let (result, bookID) = read, !result.body.isEmpty else {
            items[index].stage = .failed(String(localized: "Could not be read"))
            return nil
        }
        items[index].title = result.title
        items[index].references = result.references.count
        return Book(elements: DepthAnalysisJob.elements(of: result.body), bookID: bookID, title: result.title)
    }

    /// Who is talking: from the marks, at once.
    private func whoIsTalking(_ index: Int, book: Book, community: URL?) {
        let folderName = items[index].folder
        items[index].stage = .quotes
        var quotes = DepthAnalysis.byQuotes(elements: book.elements)
        quotes.includeInExport = DepthAnalysisJob.earlier(book: folderName, basis: .quotes)?.includeInExport ?? true
        DepthAnalysisJob.save(quotes, bookID: book.bookID, folder: folderName, community: community)
        items[index].madeQuotes = true
    }

    /// Time: the model, passage by passage, only what changed since a run
    /// before. A passage the model does not answer within the time allowed
    /// is left unanswered and the book goes on; three in a row and the
    /// model is taken to have stuck — the book's other passages are passed
    /// over, what it did answer is kept (a rough draft, finished by a run
    /// again), and the batch goes on to the next book.
    private func time(_ index: Int, book: Book, community: URL?) async {
        let folderName = items[index].folder
        items[index].stage = .time(0)
        timeouts = 0
        letGo = false
        problem = nil
        let title = book.title
        let found = await DepthAnalysis.run(
            title: title, elements: book.elements,
            earlier: DepthAnalysisJob.earlier(book: folderName, basis: .time),
            ask: { [weak self] prompt in await self?.ask(prompt) },
            progress: { [weak self] text, fraction in
                await MainActor.run {
                    guard let self, self.items.indices.contains(index) else { return }
                    self.items[index].stage = .time(fraction)
                    self.phase = "\(title): \(text)"
                }
            })
        guard var found else {
            items[index].stage = Task.isCancelled ? .waiting
                : .failed(letGo ? String(localized: "The model stopped answering")
                          : problem ?? String(localized: "The model's answers could not be read as layers"))
            return
        }
        found.model = OrigamiLLM.shared.selectedDisplayName
        DepthAnalysisJob.save(found, bookID: book.bookID, folder: folderName, community: community)
        items[index].madeTime = true
        items[index].timeNote = letGo ? String(localized: "partly — the model stuck")
            : found.isDraft ? String(localized: "rough draft") : nil
        items[index].stage = .done
    }

    /// How long one passage may take the model before it is passed over.
    static let answerTimeLimit: Duration = .seconds(6 * 60)
    /// Requests over the limit in a row, this book; and whether the book
    /// has been let go.
    private var timeouts = 0
    private var letGo = false
    /// Why the model last failed this book, in its own words.
    private var problem: String?

    /// The model asked, within the time allowed.
    private func ask(_ prompt: String) async -> String? {
        if letGo { return nil }
        switch await Self.ask(prompt, within: Self.answerTimeLimit) {
        case .answer(let text):
            timeouts = 0
            return text
        case .failed(let why):
            timeouts = 0
            problem = why
            return nil
        case .timedOut:
            timeouts += 1
            problem = String(localized: "The model took longer than six minutes on a passage")
            if timeouts >= 3 {
                letGo = true
                phase = String(localized: "The model stopped answering: going on to the next book.")
            }
            return nil
        }
    }

    /// The model loaded and answering before Time begins — loading a large
    /// one from disk takes minutes, and must not count against a passage.
    /// Not loaded in half an hour, or failing: every book waiting is told
    /// why, and Time is not begun.
    private func warmUp() async -> Bool {
        phase = String(format: String(localized: "Loading %@ — a large model takes some minutes…"),
                       OrigamiLLM.shared.selectedDisplayName)
        let why: String
        switch await Self.ask("Reply with the single word: ready", within: .seconds(30 * 60)) {
        case .answer: return true
        case .failed(let reason): why = reason
        case .timedOut: why = String(localized: "The model did not load within half an hour")
        }
        if Task.isCancelled { return false }
        for index in items.indices where items[index].madeQuotes && !items[index].madeTime && items[index].stage == .waiting {
            items[index].stage = .failed(why)
        }
        return false
    }
}

extension DepthBatchJob {
    /// What asking the model came to.
    enum Reply {
        case answer(String)
        /// It answered with nothing, or said why it could not.
        case failed(String)
        case timedOut
    }

    /// The model chosen in Settings, asked within `limit`. An answer that
    /// has not come is given up on and its request cancelled.
    static func ask(_ prompt: String, within limit: Duration) async -> Reply {
        // A race the clock can win even if the request never ends: whichever
        // finishes first answers, the other's word is ignored. (A task
        // group would wait for a request that will not stop.)
        let once = AnswerOnce()
        return await withCheckedContinuation { (answer: CheckedContinuation<Reply, Never>) in
            let request = Task {
                let reply: Reply
                do {
                    let text = try await OrigamiLLM.shared.respond(instructions: nil, to: prompt,
                                                                   transformingContent: true).text
                    reply = text.isEmpty ? .failed(String(localized: "The model gave an empty answer")) : .answer(text)
                } catch {
                    reply = .failed(error.localizedDescription)
                }
                if once.claim() { answer.resume(returning: reply) }
            }
            Task {
                try? await Task.sleep(for: limit)
                if once.claim() {
                    request.cancel()
                    answer.resume(returning: .timedOut)
                }
            }
        }
    }
}

/// Only the first of two to finish may answer.
private final class AnswerOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}

// MARK: - The window

/// Analyse Depth of a Folder: the folder, the choice, the run, each book.
struct DepthBatchView: View {
    @Environment(AppModel.self) private var model
    private var job: DepthBatchJob { DepthBatchJob.shared }

    var body: some View {
        @Bindable var job = job
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.folder?.lastPathComponent ?? String(localized: "No folder chosen"))
                        .font(.title2.weight(.semibold))
                    Text("Time asked of: \(OrigamiLLM.shared.selectedDisplayName)")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Choose Folder…") { job.chooseFolder(model: model) }
                    .disabled(job.isRunning)
            }
            warnings
            Toggle("Parse references, as Author does, and read the library's copies again", isOn: $job.parseReferences)
                .disabled(job.isRunning)
                .help("Numbered and author–date citations become live citations. Every book read here has them; chosen, the library's own copies of these books are read again at the end, so its readers show them now.")
            if DepthAnalysisJob.selectedModelIsLimited {
                Label("The model chosen is a small one: Time from it may be rough. A larger model, chosen in Settings ▸ Models, reads a book better.",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            Divider()
            if job.items.isEmpty {
                ContentUnavailableView {
                    Label(job.folder == nil ? "Choose a Folder" : "No EPUBs Here", systemImage: "folder")
                } description: {
                    Text("Every EPUB in the folder and its folders is given both depths for the headset: Who is talking, from quotation marks, citations and endnotes, at once; and Time, read by the model a passage at a time — a long book takes a while, and the Mac stays awake until all are done.")
                }
            } else {
                List(job.items) { item in
                    row(item)
                }
            }
            HStack {
                if job.isRunning {
                    ProgressView().controlSize(.small)
                    Text(job.phase).lineLimit(1).foregroundStyle(.secondary)
                } else if let note = job.finishedNote {
                    Text(note).foregroundStyle(.secondary)
                }
                Spacer()
                if job.isRunning {
                    Button("Stop") { job.stop() }
                } else if job.isChecking {
                    ProgressView().controlSize(.small)
                    Text("Checking the books…").foregroundStyle(.secondary)
                } else {
                    Button("Analyse \(job.toAnalyse.count) Books") { job.start(model: model) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(job.toAnalyse.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 720, minHeight: 520)
    }

    /// Everything the run would meet, said before it starts — the reader
    /// is likely to leave the Mac to it.
    @ViewBuilder
    private var warnings: some View {
        @Bindable var job = job
        if !job.collisions.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Label("\(job.collisions.count) of these files share a name with another book in the library, and will be left out: their depth would land on that book's paragraphs. Rename the file to analyse it.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                ForEach(job.collisions) { item in
                    Text("\(item.id.lastPathComponent) — the library's “\(item.collision ?? "")”")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 26)
                }
            }
        }
        if !job.analysedBefore.isEmpty {
            HStack {
                Text("\(job.analysedBefore.count) books were given both depths before.")
                Picker("Books analysed before", selection: $job.again) {
                    ForEach(DepthBatchJob.Again.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(job.isRunning)
            }
        }
    }

    private func row(_ item: DepthBatchJob.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1)
                Text(item.references > 0 ? "\(item.folder) · \(item.references) references" : item.folder)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            mark("Who is talking", made: item.madeQuotes)
            mark(item.timeNote.map { "Time (\($0))" } ?? "Time", made: item.madeTime)
            Group {
                if item.stage == .waiting, item.analysedBefore, job.again == .skip {
                    Text("Analysed before").foregroundStyle(.secondary)
                } else {
                    stage(item.stage)
                }
            }
            .frame(width: 150, alignment: .trailing)
        }
    }

    private func mark(_ title: String, made: Bool) -> some View {
        Label(title, systemImage: made ? "checkmark.circle.fill" : "circle")
            .font(.caption)
            .foregroundStyle(made ? Color.green : Color.secondary)
    }

    @ViewBuilder
    private func stage(_ stage: DepthBatchJob.Item.Stage) -> some View {
        switch stage {
        case .waiting: Text("Waiting").foregroundStyle(.secondary)
        case .reading: Text("Reading…")
        case .quotes: Text("Who is talking…")
        case .time(let fraction): ProgressView(value: fraction) { Text("Time") }.controlSize(.small)
        case .done: Text("Done").foregroundStyle(.green)
        case .failed(let why): Text(why).foregroundStyle(.red).lineLimit(2).help(why)
        case .skipped(let why): Text("Left out").foregroundStyle(.orange).help(why)
        }
    }
}

/// File ▸ Analyse Depth of a Folder…
struct DepthBatchCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Button("Analyse Depth of a Folder\u{2026}") {
                openWindow(id: "depthBatch")
            }
        }
    }
}
