// Ported from reader_macos/Reader macOS and visionOS/PDFReaderWindow.swift
// on 10 Dec 2026 (Frode: "merge Origami Text into Reader"). Reader's window
// opened a library card by its record id, or a loose file by its URL; here
// every PDF is a loose file, remembered by a security-scoped bookmark in the
// Recent PDFs list, and the window is opened on that entry — so a window
// restored at launch can still reach its file.
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// What a reader window is opened on: an entry in the Recent PDFs list and,
/// when the caller has a place in mind, the page to land on.
///
/// Equal by entry alone: asking for a PDF already open brings its window
/// forward rather than opening it twice.
struct PDFReaderTarget: Codable, Hashable {
    let entryID: String
    /// 1-based, as people count pages. Nil opens at the start.
    var page: Int?

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.entryID == rhs.entryID }
    func hash(into hasher: inout Hasher) { hasher.combine(entryID) }
}

// MARK: - Recent PDFs

/// The PDFs this app has opened, newest first, each with a bookmark that
/// reaches its file again after a relaunch (security-scoped on the Mac) —
/// File ▸ Open Recent PDF and the sidebar's PDFs read this. Kept modest: the
/// last thirty.
@MainActor
@Observable
final class PDFRecents {
    static let shared = PDFRecents()

    nonisolated struct Entry: Codable, Identifiable, Hashable, Sendable {
        var id: String
        var bookmark: Data
        /// Where the file was, for display and as a last resort.
        var path: String
        var title: String
        /// SHA-256 of its bytes, once read — the key of its marks.
        var contentHash: String?
        var doi: String?
        var opened: Date
    }

    private static let defaultsKey = "pdfRecentDocuments"
    private static let limit = 30

    private(set) var entries: [Entry] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = decoded
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }

    /// Remembers a PDF just opened and answers with its entry's id: the same
    /// file keeps its entry (moved to the top), a new one gets its own.
    /// Nil when no bookmark could be made — the file cannot be reached
    /// again, so it cannot be opened in a window that might outlive this
    /// moment.
    func register(_ url: URL) -> String? {
        let url = url.standardizedFileURL
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let bookmark = Self.bookmark(for: url) else { return nil }
        if let index = entries.firstIndex(where: { $0.path == url.path }) {
            var entry = entries.remove(at: index)
            entry.bookmark = bookmark
            entry.opened = .now
            entries.insert(entry, at: 0)
            persist()
            return entry.id
        }
        let entry = Entry(id: UUID().uuidString, bookmark: bookmark, path: url.path,
                          title: url.deletingPathExtension().lastPathComponent,
                          opened: .now)
        entries.insert(entry, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
        persist()
        return entry.id
    }

    /// Read-write where the file allows it (11 Dec 2026): metadata found
    /// online can be appended to the PDF when the reader asks for that.
    /// Read-only otherwise.
    private static func bookmark(for url: URL) -> Data? {
        #if os(macOS)
        if let data = try? url.bookmarkData(options: [.withSecurityScope],
                                            includingResourceValuesForKeys: nil, relativeTo: nil) {
            return data
        }
        if let data = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                            includingResourceValuesForKeys: nil, relativeTo: nil) {
            return data
        }
        #endif
        return try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// The file an entry names, its bookmark refreshed if it went stale.
    /// The caller starts (and later stops) its security scope.
    func resolve(_ id: String) -> URL? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        var stale = false
        #if os(macOS)
        let options: URL.BookmarkResolutionOptions = [.withSecurityScope]
        #else
        let options: URL.BookmarkResolutionOptions = []
        #endif
        guard let url = (try? URL(resolvingBookmarkData: entries[index].bookmark, options: options,
                                  relativeTo: nil, bookmarkDataIsStale: &stale))
            ?? (try? URL(resolvingBookmarkData: entries[index].bookmark, options: [],
                         relativeTo: nil, bookmarkDataIsStale: &stale))
        else { return nil }
        if stale {
            let scoped = url.startAccessingSecurityScopedResource()
            if let fresh = Self.bookmark(for: url) { entries[index].bookmark = fresh }
            if scoped { url.stopAccessingSecurityScopedResource() }
            entries[index].path = url.path
            persist()
        }
        return url
    }

    /// What the reading found the PDF to be: its title, its hash, its DOI.
    func identified(_ id: String, as work: PDFWork) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].title = work.title
        entries[index].contentHash = work.contentHash
        entries[index].doi = work.doi
        persist()
        #if os(macOS)
        // The library's PDFs: this one opened, and — new to it, or its
        // metadata just added — read again.
        let library = PDFLibrary.shared
        library.noteOpened(contentHash: work.contentHash)
        if !library.items.contains(where: { $0.contentHash == work.contentHash && $0.title == work.title }) {
            library.refresh()
        }
        #endif
    }

    /// The entry a document identity names — a DOI or a content hash, in
    /// any of the forms DocumentIdentity reads — so a citation copied from
    /// a PDF opens it again.
    func entry(forIdentity identity: String) -> Entry? {
        let wanted = DocumentIdentity.normalised(identity)
        guard !wanted.isEmpty else { return nil }
        return entries.first { entry in
            if let hash = entry.contentHash,
               DocumentIdentity.normalised(DocumentIdentity.canonical(contentHash: hash)) == wanted {
                return true
            }
            if let doi = entry.doi,
               DocumentIdentity.normalised(DocumentIdentity.canonical(doi: doi)) == wanted {
                return true
            }
            return false
        }
    }

    func remove(_ id: String) {
        entries.removeAll { $0.id == id }
        persist()
    }

    func clear() {
        entries.removeAll()
        persist()
    }
}

// MARK: - Opening

/// The ways a PDF reaches a reader window: the File menu, the Finder or
/// Dock, a drop, a citation, a search hit — all of them ending here.
@MainActor
enum PDFOpening {
    /// The scene id shared by the window group and every open.
    static let windowID = "pdf-reader"

    /// Opens a window on a target. Set at launch from the menu bar's
    /// `openWindow` (PDFReaderCommands), which lives at the app level and
    /// so works with no window open at all.
    static var openWindow: ((PDFReaderTarget) -> Void)? {
        didSet { flushPending() }
    }
    private static var pending: [PDFReaderTarget] = []

    /// Whether a URL names a PDF, by its type or, failing that, its extension.
    nonisolated static func isPDF(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        if url.pathExtension.lowercased() == "pdf" { return true }
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType {
            return type.conforms(to: .pdf)
        }
        return false
    }

    /// Opens a PDF in a reader window of its own, at a page when one is
    /// given; a file already open is brought forward rather than opened
    /// twice. False when the file cannot be reached.
    @discardableResult
    static func open(_ url: URL, page: Int? = nil) -> Bool {
        guard let id = PDFRecents.shared.register(url) else { return false }
        open(PDFReaderTarget(entryID: id, page: page))
        return true
    }

    static func open(_ target: PDFReaderTarget) {
        if let openWindow {
            openWindow(target)
        } else {
            pending.append(target)
        }
    }

    private static func flushPending() {
        guard let openWindow, !pending.isEmpty else { return }
        let waiting = pending
        pending = []
        waiting.forEach(openWindow)
    }

    #if os(macOS)
    /// File ▸ Open PDF…: the standard open panel, PDFs only.
    static func chooseAndOpen() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choose PDFs to read"
        panel.prompt = "Open"
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { open(url) }
    }
    #endif
}

// MARK: - The window

/// A PDF in its own window: resolves the entry's file, holds its security
/// scope while it is read, and shows the reading.
struct PDFReaderWindow: View {
    let target: PDFReaderTarget?

    @State private var resolved: URL?
    @State private var accessed: URL?
    @State private var failed = false

    var body: some View {
        content
            .task(id: target?.entryID) { resolve() }
            .onDisappear { release() }
            #if os(macOS)
            .background(PDFWindowMarker())
            #endif
    }

    @ViewBuilder private var content: some View {
        if let resolved, let target {
            PDFReaderDocumentView(url: resolved, initialPage: target.page) { work in
                PDFRecents.shared.identified(target.entryID, as: work)
            }
            .id(resolved)
        } else if failed || target == nil {
            ContentUnavailableView("PDF Unavailable", systemImage: "doc",
                                   description: Text("This PDF could not be found where it was. It may have been moved or deleted — open it again from the File menu."))
                .frame(minWidth: 420, minHeight: 300)
        } else {
            ProgressView()
                .frame(minWidth: 420, minHeight: 300)
        }
    }

    private func resolve() {
        release()
        failed = false
        guard let target, let url = PDFRecents.shared.resolve(target.entryID) else {
            failed = true
            return
        }
        if url.startAccessingSecurityScopedResource() { accessed = url }
        resolved = url
    }

    private func release() {
        accessed?.stopAccessingSecurityScopedResource()
        accessed = nil
    }
}

#if os(macOS)
/// The windows reading a PDF, so the app's own key handling — Escape as
/// full screen, ⌘0 as Library — can stand aside for the reading's (Escape
/// is the two-page layout there, ⌘0 Actual Size).
enum PDFWindowRegistry {
    private static let windows = NSHashTable<NSWindow>.weakObjects()

    static func register(_ window: NSWindow) { windows.add(window) }
    static func contains(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return windows.contains(window)
    }
}

/// Reports the hosting window to `PDFWindowRegistry` the moment it joins.
private struct PDFWindowMarker: NSViewRepresentable {
    final class MarkerView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { PDFWindowRegistry.register(window) }
        }
    }

    func makeNSView(context: Context) -> NSView { MarkerView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
#endif
