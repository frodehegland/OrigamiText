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

    func chooseFolder() {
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
        guard !isRunning, let folder, !items.isEmpty else { return }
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
            var refreshed = 0
            for index in items.indices {
                if Task.isCancelled { break }
                guard items[index].stage != .done else { continue }
                await analyse(index, community: community)
                // The library's own copy read again, with its references.
                if refresh, model.epubRecords.contains(where: { $0.folder == items[index].folder }) {
                    model.clearReadingDocFailure(for: items[index].folder)
                    refreshed += 1
                }
            }
            if refreshed > 0 { model.rebuildEPUBIndex() }
            let done = items.filter { $0.stage == .done }.count
            let failed = items.filter { if case .failed = $0.stage { true } else { false } }.count
            finishedNote = Task.isCancelled
                ? String(localized: "Stopped. Start again to go on from where it stopped.")
                : String(format: String(localized: "%d of %d books given both depths%@."), done, items.count,
                         failed > 0 ? String(format: String(localized: "; %d need another try"), failed) : "")
        }
    }

    func stop() {
        task?.cancel()
    }

    /// One book: read it, then Who is talking, then Time.
    private func analyse(_ index: Int, community: URL?) async {
        let url = items[index].id
        let folderName = items[index].folder
        items[index].stage = .reading
        phase = String(format: String(localized: "Reading %@…"), items[index].title)
        // Unpacked and read off the main actor, into a folder of its own
        // that goes when done; the shelf's store is never touched.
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
            return
        }
        items[index].title = result.title
        items[index].references = result.references.count
        let elements = DepthAnalysisJob.elements(of: result.body)

        // Who is talking: from the marks, at once.
        items[index].stage = .quotes
        var quotes = DepthAnalysis.byQuotes(elements: elements)
        quotes.includeInExport = DepthAnalysisJob.earlier(book: folderName, basis: .quotes)?.includeInExport ?? true
        DepthAnalysisJob.save(quotes, bookID: bookID, folder: folderName, community: community)
        items[index].madeQuotes = true

        // Time: the model, passage by passage, only what changed since a
        // run before.
        if Task.isCancelled { items[index].stage = .waiting; return }
        items[index].stage = .time(0)
        let title = result.title
        let found = await DepthAnalysis.run(
            title: title, elements: elements,
            earlier: DepthAnalysisJob.earlier(book: folderName, basis: .time),
            ask: { prompt in await Self.ask(prompt) },
            progress: { [weak self] text, fraction in
                await MainActor.run {
                    guard let self, self.items.indices.contains(index) else { return }
                    self.items[index].stage = .time(fraction)
                    self.phase = "\(title): \(text)"
                }
            })
        guard var found else {
            items[index].stage = Task.isCancelled ? .waiting
                : .failed(String(localized: "The model did not answer. Check Settings ▸ Models."))
            return
        }
        found.model = OrigamiLLM.shared.selectedDisplayName
        DepthAnalysisJob.save(found, bookID: bookID, folder: folderName, community: community)
        items[index].madeTime = true
        items[index].timeNote = found.isDraft ? String(localized: "rough draft") : nil
        items[index].stage = .done
    }
}

extension DepthBatchJob {
    /// The model chosen in Settings, asked; no answer is nil.
    static func ask(_ prompt: String) async -> String? {
        guard let answer = try? await OrigamiLLM.shared.respond(instructions: nil, to: prompt,
                                                                transformingContent: true),
              !answer.text.isEmpty else { return nil }
        return answer.text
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
                Button("Choose Folder…") { job.chooseFolder() }
                    .disabled(job.isRunning)
            }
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
                } else {
                    Button("Analyse \(job.items.count) Books") { job.start(model: model) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(job.items.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 720, minHeight: 520)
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
            stage(item.stage)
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
