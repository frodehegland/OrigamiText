// PDFs as a place of the library (11 Dec 2026, Frode: "'PDF' in the list in
// the library should also have an inbox, pinned, authors, etc. options, as
// far as the metadata allows. The Papers should have all PDF, listed in the
// same way as EPUBs").
//
// The PDFs are those in the PDF library folder (Settings ▸ Library) and those
// opened from anywhere (Recent PDFs). Each is read once, in the background —
// its Visual-Meta, else the metadata the reader added (`.reader.json`), else
// what the file declares — and remembered by path, size and date, so a
// later look only reads what changed. A PDF is known by its contents
// (`pdf:<sha256>`), so a copy under another name is one PDF, and pins and
// "opened" follow the PDF wherever it moves.
#if os(macOS)
import SwiftUI
import PDFKit
import AppKit

@MainActor
@Observable
final class PDFLibrary {
    static let shared = PDFLibrary()

    /// One PDF of the library: what the reading knows of it.
    nonisolated struct Item: Codable, Identifiable, Hashable, Sendable {
        /// "pdf:" + the SHA-256 of its bytes.
        var id: String
        var path: String
        var title: String
        var authors: [String]
        /// The work's own date (Visual-Meta's year and month, else the
        /// date the file declares), as ISO 8601.
        var dateISO: String?
        var venue: String?
        var doi: String?
        var contentHash: String
        /// When the PDF came into the library: the file's creation date.
        var added: Date
        /// Whether its metadata is the PDF's own Visual-Meta, the reader's
        /// added record, or only what the file declares.
        var metadataSource: String
        // The file as it was read, to tell when it must be read again.
        var fileSize: Int
        var fileModified: Date

        var url: URL { URL(fileURLWithPath: path) }
        var author: String { authors.joined(separator: ", ") }
        var date: Date? { dateISO.flatMap { ISO8601DateFormatter().date(from: $0) } }
        var year: String? { dateISO.map { String($0.prefix(4)) } }
        /// The first author's family name, for the Author sort.
        var surname: String {
            let first = authors.first ?? ""
            return (first.split(separator: " ").last.map(String.init) ?? first)
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        }
    }

    private(set) var items: [Item] = []
    private(set) var isScanning = false
    /// The PDF library folder, handed over by AppModel, whose security
    /// scope it holds for the session.
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var scanAgain = false

    private static let pinnedKey = "pdfLibraryPinned"
    private static let openedKey = "pdfLibraryOpened"
    private static let setAsideKey = "pdfLibrarySetAside"
    private(set) var pinned: Set<String>
    private(set) var opened: Set<String>
    private(set) var setAside: Set<String>

    private init() {
        let defaults = UserDefaults.standard
        pinned = Set(defaults.stringArray(forKey: Self.pinnedKey) ?? [])
        opened = Set(defaults.stringArray(forKey: Self.openedKey) ?? [])
        setAside = Set(defaults.stringArray(forKey: Self.setAsideKey) ?? [])
        items = Self.loadIndex().values.sorted { $0.added > $1.added }
    }

    // MARK: State

    func isPinned(_ item: Item) -> Bool { pinned.contains(item.id) }
    func isOpened(_ item: Item) -> Bool { opened.contains(item.id) }
    func isSetAside(_ item: Item) -> Bool { setAside.contains(item.id) }

    func togglePin(_ item: Item) {
        if pinned.contains(item.id) { pinned.remove(item.id) } else { pinned.insert(item.id) }
        UserDefaults.standard.set(Array(pinned), forKey: Self.pinnedKey)
    }

    func toggleSetAside(_ item: Item) {
        if setAside.contains(item.id) { setAside.remove(item.id) } else { setAside.insert(item.id) }
        UserDefaults.standard.set(Array(setAside), forKey: Self.setAsideKey)
    }

    /// A PDF was read — from the library or anywhere else — by its contents.
    func noteOpened(contentHash: String) {
        guard !contentHash.isEmpty, opened.insert("pdf:" + contentHash).inserted else { return }
        UserDefaults.standard.set(Array(opened), forKey: Self.openedKey)
    }

    // MARK: Lists

    /// The PDFs not set aside.
    var shown: [Item] { items.filter { !setAside.contains($0.id) } }

    /// The Inbox: what came in within the last month — never fewer than the
    /// twenty newest — newest first, bold until opened, as the EPUBs' Inbox.
    var inbox: [Item] {
        let newest = shown.sorted { $0.added > $1.added }
        let cutoff = Date.now.addingTimeInterval(-30 * 24 * 3600)
        let recent = newest.filter { $0.added >= cutoff }
        return recent.count >= 20 ? recent : Array(newest.prefix(20))
    }

    var authors: [(name: String, count: Int, items: [Item])] {
        var byName: [String: (name: String, items: [Item])] = [:]
        for item in shown {
            for name in item.authors where !name.isEmpty {
                let key = name.lowercased()
                byName[key, default: (name, [])].items.append(item)
            }
        }
        return byName.values.map { ($0.name, $0.items.count, $0.items) }
    }

    var venues: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in shown { if let venue = item.venue, !venue.isEmpty { counts[venue, default: 0] += 1 } }
        return counts.map { ($0.key, $0.value) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func items(byAuthor name: String) -> [Item] {
        shown.filter { $0.authors.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }
    }

    func items(inVenue name: String) -> [Item] {
        shown.filter { $0.venue == name }
    }

    /// Whether Find's words are in a PDF's title, authors or venue.
    static func matches(_ item: Item, query: String) -> Bool {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return item.title.range(of: words, options: options) != nil
            || item.authors.contains { $0.range(of: words, options: options) != nil }
            || item.venue?.range(of: words, options: options) != nil
    }

    // MARK: Opening

    func open(_ item: Item) {
        if let entry = PDFRecents.shared.entries.first(where: { $0.contentHash == item.contentHash || $0.path == item.path }) {
            PDFOpening.open(PDFReaderTarget(entryID: entry.id))
        } else {
            PDFOpening.open(item.url)
        }
        noteOpened(contentHash: item.contentHash)
    }

    func open(id: String) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        open(item)
    }

    // MARK: Reading the PDFs

    /// The PDF library folder, from AppModel (whose scope stays open).
    func setFolder(_ url: URL?) {
        folder = url
        refresh()
    }

    /// Reads what is new or changed, in the background; the lists fill as
    /// it goes.
    func refresh() {
        guard !isScanning else {
            scanAgain = true
            return
        }
        isScanning = true
        let folder = folder
        let recents = PDFRecents.shared.entries.map { (id: $0.id, path: $0.path) }
        let known = Self.loadIndex()
        Task.detached(priority: .utility) {
            // Every PDF: the folder's, then the recent ones (each reached
            // through its own bookmark).
            var files: [URL] = folder.map(Self.pdfFiles(in:)) ?? []
            var scoped: [URL] = []
            for recent in recents {
                guard let url = await PDFRecents.shared.resolve(recent.id) else { continue }
                if url.startAccessingSecurityScopedResource() { scoped.append(url) }
                if !files.contains(where: { $0.path == url.path }) { files.append(url) }
            }
            var index: [String: Item] = [:]   // by path
            var fresh = 0
            for file in files {
                let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .creationDateKey])
                let size = values?.fileSize ?? 0
                let modified = values?.contentModificationDate ?? .distantPast
                if let old = known[file.path], old.fileSize == size, old.fileModified == modified {
                    index[file.path] = old
                    continue
                }
                guard let item = Self.read(file, size: size, modified: modified,
                                           added: values?.creationDate ?? modified) else { continue }
                index[file.path] = item
                fresh += 1
                // The lists fill as the reading goes.
                if fresh % 25 == 0 {
                    let partial = index
                    await MainActor.run { PDFLibrary.shared.publish(partial, merging: known) }
                }
            }
            for url in scoped { url.stopAccessingSecurityScopedResource() }
            let final = index
            await MainActor.run { PDFLibrary.shared.finish(final) }
        }
    }

    private func publish(_ partial: [String: Item], merging known: [String: Item]) {
        items = Self.unique(Array(known.merging(partial) { $1 }.values))
    }

    private func finish(_ index: [String: Item]) {
        items = Self.unique(Array(index.values))
        Self.saveIndex(index)
        isScanning = false
        if scanAgain {
            scanAgain = false
            refresh()
        }
    }

    /// One PDF per contents: a copy under another name is the same PDF.
    private static func unique(_ all: [Item]) -> [Item] {
        var seen = Set<String>()
        return all.sorted { $0.added > $1.added }.filter { seen.insert($0.id).inserted }
    }

    /// Every PDF in a folder and the folders inside it.
    nonisolated private static func pdfFiles(in folder: URL) -> [URL] {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [] }
        return walker.compactMap { $0 as? URL }.filter { $0.pathExtension.lowercased() == "pdf" }
    }

    /// What one PDF says of itself.
    nonisolated private static func read(_ url: URL, size: Int, modified: Date, added: Date) -> Item? {
        guard let hash = PDFIdentity.contentHash(ofFileAt: url), let pdf = PDFDocument(url: url) else { return nil }
        let harvest = PDFVisualMeta.harvest(in: pdf)
        let added_ = PDFReaderSidecar.harvest(forPDFAt: url, contentHash: hash)
        let meta = harvest ?? added_
        let attributes = pdf.documentAttributes ?? [:]
        func attribute(_ key: PDFDocumentAttribute) -> String? {
            let value = (attributes[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        func field(_ name: String) -> String? {
            let value = meta?.record.fields[name].map(BibTeXParser.displayText)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        let title = meta?.resolvedTitle.map(BibTeXParser.displayText) ?? attribute(.titleAttribute)
            ?? url.deletingPathExtension().lastPathComponent
        var authors: [String] = []
        if let meta, !meta.record.author.isEmpty {
            authors = meta.record.author.components(separatedBy: " and ").map { name in
                let parts = name.components(separatedBy: ",")
                guard parts.count == 2 else { return name.trimmingCharacters(in: .whitespaces) }
                return "\(parts[1].trimmingCharacters(in: .whitespaces)) \(parts[0].trimmingCharacters(in: .whitespaces))"
            }
        } else if let declared = attribute(.authorAttribute) {
            authors = declared.components(separatedBy: CharacterSet(charactersIn: ";"))
                .flatMap { $0.components(separatedBy: " and ") }
        }
        authors = authors.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var dateISO: String?
        if let year = field("year").flatMap({ Int($0.prefix(4)) }) {
            let monthName = field("month").map(PDFVisualMeta.monthName) ?? ""
            let month = (Calendar(identifier: .gregorian).standaloneMonthSymbols.firstIndex(of: monthName) ?? 0) + 1
            dateISO = String(format: "%04d-%02d-01T00:00:00Z", year, month)
        } else if let created = attributes[PDFDocumentAttribute.creationDateAttribute] as? Date {
            dateISO = ISO8601DateFormatter().string(from: created)
        }
        let doi = meta?.record.fields["doi"] ?? PDFIdentity.doi(in: pdf, visualMetaDOI: nil)
        return Item(id: "pdf:" + hash, path: url.path, title: title, authors: authors, dateISO: dateISO,
                    venue: field("journal") ?? field("booktitle") ?? field("publisher"), doi: doi,
                    contentHash: hash, added: added,
                    metadataSource: harvest != nil ? "visual-meta" : (added_ != nil ? "added" : "file"),
                    fileSize: size, fileModified: modified)
    }

    // MARK: The index on disk

    nonisolated private static var indexURL: URL {
        PDFHighlightStore.folder.appendingPathComponent("PDF Library Index.json")
    }

    nonisolated private static func loadIndex() -> [String: Item] {
        guard let data = try? Data(contentsOf: indexURL),
              let items = try? JSONDecoder().decode([Item].self, from: data) else { return [:] }
        return Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { $1 })
    }

    nonisolated private static func saveIndex(_ index: [String: Item]) {
        try? FileManager.default.createDirectory(at: PDFHighlightStore.folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Array(index.values)) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}

// MARK: - Views

/// Which PDFs a list shows.
enum PDFListMode: Hashable {
    case inbox, pinned, all, setAside
    case author(String)
    case venue(String)
}

/// A list of PDFs, laid out as the EPUB lists are: the first page at the
/// head of each row, the title (bold until opened), its authors and year,
/// pinned ones first; a click opens the PDF in its own window.
struct PDFLibraryListView: View {
    @Environment(AppModel.self) private var model
    let mode: PDFListMode
    @State private var library = PDFLibrary.shared
    @State private var selection: Set<String> = []
    @AppStorage("pdfListSortKey") private var sortKey = "date"
    @AppStorage("pdfListSortAscending") private var ascending = false

    private var items: [PDFLibrary.Item] {
        let base: [PDFLibrary.Item]
        switch mode {
        case .inbox: return library.inbox.filter { PDFLibrary.matches($0, query: model.searchText) }
        case .pinned: base = library.shown.filter(library.isPinned)
        case .all: base = library.shown
        case .setAside: base = library.items.filter(library.isSetAside)
        case .author(let name): base = library.items(byAuthor: name)
        case .venue(let name): base = library.items(inVenue: name)
        }
        let found = base.filter { PDFLibrary.matches($0, query: model.searchText) }
        let sorted = PDFLibraryListView.sorted(found, key: sortKey, ascending: ascending)
        // Pinned first, as in every EPUB list.
        return sorted.filter(library.isPinned) + sorted.filter { !library.isPinned($0) }
    }

    static func sorted(_ items: [PDFLibrary.Item], key: String, ascending: Bool) -> [PDFLibrary.Item] {
        let result: [PDFLibrary.Item]
        switch key {
        case "title":
            result = items.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case "author":
            result = items.sorted { $0.surname == $1.surname
                ? $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending : $0.surname < $1.surname }
        default:
            result = items.sorted { ($0.date ?? $0.added) < ($1.date ?? $1.added) }
        }
        return ascending ? result : result.reversed()
    }

    var body: some View {
        VStack(spacing: 0) {
            if mode != .inbox {
                AuthorSortTabs(key: $sortKey, ascending: $ascending, tabs: SortTab.works)
            }
            List(selection: Binding(get: { selection }, set: { ids in
                selection = ids
                if ids.count == 1, let id = ids.first { library.open(id: id) }
            })) {
                header
                ForEach(items) { item in
                    PDFLibraryRow(item: item, bold: !library.isOpened(item))
                }
            }
            .contentMargins(.top, 0, for: .scrollContent)
            .overlay {
                if items.isEmpty {
                    ContentUnavailableView {
                        Label(library.isScanning ? "Reading the PDFs…" : emptyTitle, systemImage: "doc.richtext")
                    } description: {
                        Text(emptyDescription)
                    }
                }
            }
        }
        .task { if library.items.isEmpty { library.refresh() } }
    }

    @ViewBuilder private var header: some View {
        switch mode {
        case .author(let name):
            Button { model.sidebarSelection = .pdfsAuthors } label: {
                Label(name, systemImage: "chevron.left").font(.headline)
            }
            .buttonStyle(.plain)
            .selectionDisabled()
        case .venue(let name):
            Button { model.sidebarSelection = .pdfsVenues } label: {
                Label(name, systemImage: "chevron.left").font(.headline)
            }
            .buttonStyle(.plain)
            .selectionDisabled()
        default:
            EmptyView()
        }
    }

    private var emptyTitle: String {
        switch mode {
        case .inbox: "Nothing New"
        case .pinned: "Nothing Pinned"
        case .setAside: "Nothing Set Aside"
        default: "No PDFs"
        }
    }

    private var emptyDescription: String {
        switch mode {
        case .pinned: "Right-click a PDF and choose Pin — it gathers here and floats first in every list."
        case .setAside: "Right-click a PDF and choose Set Aside to tuck it out of the lists."
        default: "PDFs in your PDF library folder (Settings ▸ Library) and the PDFs you open appear here."
        }
    }
}

/// One PDF in a list.
struct PDFLibraryRow: View {
    let item: PDFLibrary.Item
    var bold: Bool
    @State private var library = PDFLibrary.shared
    @AppStorage(AppSettings.listTitleFontKey) private var listTitleFamily = ""

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            PDFFirstPageThumbnail(path: item.path)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(EmberIconLabelStyle.ember)
                        .opacity(library.isPinned(item) ? 1 : 0)
                    Text(item.title)
                        .font(listTitleFamily.isEmpty ? .body : Font.custom(listTitleFamily, size: 13))
                        .fontWeight(bold ? .bold : .regular)
                        .lineLimit(2)
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "pin.fill").font(.caption).opacity(0)
                    HStack(spacing: 6) {
                        Text(item.author.isEmpty ? "PDF" : item.author)
                        if let year = item.year { Text("· \(year)") }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .tag(item.id)
        .draggable(item.url)
        .contextMenu {
            Button("Open") { library.open(item) }
            Button(library.isPinned(item) ? "Unpin" : "Pin") { library.togglePin(item) }
            Button(library.isSetAside(item) ? "Put Back" : "Set Aside") { library.toggleSetAside(item) }
            Divider()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            if let doi = item.doi {
                Button("Copy DOI") { pdfCopyToClipboard(doi) }
            }
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .help(item.path)
    }
}

/// A PDF's first page, small, drawn once and remembered.
struct PDFFirstPageThumbnail: View {
    let path: String
    var width: CGFloat = 30
    @State private var image: NSImage?

    private static let cache = NSCache<NSString, NSImage>()

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: 2).fill(.quaternary)
            }
        }
        .frame(width: width, height: width * 4 / 3)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .shadow(color: .black.opacity(0.15), radius: 1, y: 0.5)
        .task(id: path) {
            if let cached = Self.cache.object(forKey: path as NSString) {
                image = cached
                return
            }
            let size = CGSize(width: width * 3, height: width * 4)
            let drawn = await Task.detached(priority: .utility) { () -> NSImage? in
                PDFDocument(url: URL(fileURLWithPath: path))?.page(at: 0)?.thumbnail(of: size, for: .cropBox)
            }.value
            if let drawn {
                Self.cache.setObject(drawn, forKey: path as NSString)
                image = drawn
            }
        }
    }
}

/// The PDFs' authors, as the EPUBs' Authors list: name, how many, sorted.
struct PDFAuthorsListView: View {
    @Environment(AppModel.self) private var model
    @State private var library = PDFLibrary.shared
    @AppStorage("pdfAuthorsSortKey") private var sortKey = "name"
    @AppStorage("pdfAuthorsSortAscending") private var ascending = true

    private var rows: [(name: String, count: Int, items: [PDFLibrary.Item])] {
        let query = model.searchText.trimmingCharacters(in: .whitespaces)
        let all = library.authors.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        func surname(_ name: String) -> String { name.split(separator: " ").last.map(String.init)?.lowercased() ?? name }
        let sorted: [(name: String, count: Int, items: [PDFLibrary.Item])]
        switch sortKey {
        case "papers": sorted = all.sorted { $0.count < $1.count }
        case "date":
            func first(_ items: [PDFLibrary.Item]) -> Date { items.compactMap(\.date).min() ?? .distantFuture }
            sorted = all.sorted { first($0.items) < first($1.items) }
        default: sorted = all.sorted { surname($0.name) < surname($1.name) }
        }
        return ascending ? sorted : sorted.reversed()
    }

    var body: some View {
        VStack(spacing: 0) {
            AuthorSortTabs(key: $sortKey, ascending: $ascending)
            List {
                ForEach(rows, id: \.name) { row in
                    Button { model.sidebarSelection = .pdfAuthor(row.name) } label: {
                        HStack {
                            Text(row.name)
                            Spacer()
                            Text("\(row.count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView("No Authors", systemImage: "person",
                                           description: Text("Authors come from each PDF's Visual-Meta, the metadata added to it, or what the file declares."))
                }
            }
        }
        .task { if library.items.isEmpty { library.refresh() } }
    }
}

/// The PDFs' journals and proceedings, as far as their metadata names them.
struct PDFVenuesListView: View {
    @Environment(AppModel.self) private var model
    @State private var library = PDFLibrary.shared

    var body: some View {
        let query = model.searchText.trimmingCharacters(in: .whitespaces)
        let rows = library.venues.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        List {
            ForEach(rows, id: \.name) { row in
                Button { model.sidebarSelection = .pdfVenue(row.name) } label: {
                    HStack {
                        Text(row.name)
                        Spacer()
                        Text("\(row.count)").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .overlay {
            if rows.isEmpty {
                ContentUnavailableView("No Journals", systemImage: "newspaper",
                                       description: Text("A PDF names its journal, proceedings or publisher in its Visual-Meta or the metadata added to it."))
            }
        }
        .task { if library.items.isEmpty { library.refresh() } }
    }
}
#endif
