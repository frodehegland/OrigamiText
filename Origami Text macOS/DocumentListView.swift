import SwiftUI

/// The "All Documents" list: title/author/date rows, sidecar and duplicate
/// badges, and unreadable files greyed out at the bottom.
struct DocumentListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let entries = model.filteredEntries
        List(selection: model.listSelection) {
            ForEach(entries) { entry in
                DocumentRow(entry: entry)
                    .tag(entry.id)
                    .contextMenu {
                        DocumentRowMenu(entry: entry)
                    }
            }
            UnreadableFilesSection()
        }
        .overlay {
            if entries.isEmpty && model.index.unreadableFiles.isEmpty && !model.index.isScanning {
                ContentUnavailableView(
                    model.searchText.isEmpty ? "No Documents" : "No Results",
                    systemImage: "doc.text.magnifyingglass"
                )
            }
        }
    }
}

/// The ways through the Library shelf: everything, the unread, the
/// pinned, by date, by title, one folder's worth, or the books set
/// aside.
enum LibraryListMode: Hashable {
    case all
    case folder(String)
    case inbox
    /// The Inbox above the EPUB section: new EPUBs and PDFs together.
    case allInbox
    case topOfPile
    case timeline
    case alphabetical
    case setAside
    case myEPUBs
}

/// The pile actions every EPUB row's context menu offers: Pin (first
/// in every list), Set Aside (out of the lists, into the sidebar's Set
/// Aside shelf — or back), then Move to Trash.
struct EPUBPileMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let record: EPUBRecord

    private var exportTargets: [EPUBRecord] {
        let ids = model.epubListSelectionIDs
        guard ids.count > 1, ids.contains(record.id) else { return [record] }
        return model.epubRecords.filter { ids.contains($0.id) }
    }

    var body: some View {
        // A book is the most citable thing on the shelf, and the shelf is
        // where a reader reaches for its citation — the same verb, in the
        // same first place, as on a document row.
        Button("Copy to Cite") { model.copyCitation(book: record) }
        // Beside the book being read — two editions, a paper and its reply.
        if let open = model.openEPUB, open.id != record.folder {
            Button("Read Beside \u{201C}\(open.title)\u{201D}") {
                model.sideBySide = SideBySideRequest(left: open.id, right: record.folder)
            }
        }
        Divider()
        // To Read: back to it later, here or on the phone, iPad or headset.
        Button(model.isToRead(record) ? "Remove from To Read" : "To Read") {
            model.toggleToRead(record)
        }
        Toggle("Pin", systemImage: "pin", isOn: Binding(
            get: { model.isTopOfPile(record) },
            set: { _ in model.toggleTopOfPile(record) }))
        if model.isSetAside(record) {
            Button("Put Back", systemImage: "archivebox.fill") { model.bringBack(record) }
        } else {
            Button("Set Aside", systemImage: "archivebox") { model.setAside(record) }
        }
        Divider()
        // The document's own .epub, one click away — for inspection,
        // or to hand on. Every build, readers' included (28 Oct 2026).
        Button("Show in Finder") { model.revealEPUBInFinder(record) }
        #if DEBUG || EDITOR
        // The remaining file verbs are ours, not readers': a distributed
        // build has no Show PDF, Save a Copy or DOI-name export.
        // Reviewing aid: the camera-ready PDF from the paper's source
        // archive — the ground truth the conversion answers to.
        Button("Show PDF") { model.showSourcePDF(for: record) }
        Button("Save a Copy as EPUB…") { model.saveCopyOfEPUB(record) }
        // The papers file under their DOIs, as the ACM DL names its
        // files. Acts on the ⌘-click selection when the click lands
        // inside it, on this paper alone otherwise — the Finder's rule.
        Button(exportTargets.count > 1
               ? "Export \(exportTargets.count) with DOI Names…"
               : "Export with DOI Name…") {
            model.exportWithDOINames(exportTargets)
        }
        if model.isEditorModeOn {
            Divider()
            // The publisher's door (Editor Mode, a hidden defaults
            // flag, in publisher builds only): correcting the record
            // itself. Readers' builds do not carry this code.
            Button("Edit Document\u{2026}") {
                model.beginEdit(record)
                openWindow(id: "epub-editor")
            }
        }
        #endif
        // A volume bound from several works: any one of them, read alone.
        // Every book carries the menu; a book not bound has it dimmed.
        let bound = model.boundVolume(for: record)
        Menu("Read Article") {
            ForEach(bound?.articles ?? []) { article in
                Button(article.byline.isEmpty ? article.title
                       : "\(article.title) — \(article.byline)") {
                    model.openArticle(article, of: record)
                }
            }
        }
        .disabled(bound == nil)
        // Abstracts, keywords and Defined Concepts for every article of
        // the volume and its series — for the headset's cards and its
        // assistant. Dimmed, never hidden, for a book that is not bound.
        Button("Build Article Metadata\u{2026}") {
            ArticleEnrichment.shared.select(seriesOf: record, in: model)
            openWindow(id: "articleMetadata")
        }
        .disabled(bound == nil)
        // Depth for the headset (7 Dec 2026): the book's text in layers
        // along z, kept beside it (DepthAnalysisJob.swift). Any book.
        Button("Analyse Depth\u{2026}") {
            DepthAnalysisJob.shared.select(record)
            openWindow(id: "depthAnalysis")
        }
        // A depth record made elsewhere — by Claude, say — chosen and kept
        // beside the book, named as the headset looks for it (9 Dec 2026).
        Button("Associated JSON\u{2026}") {
            DepthSidecar.associate(with: record, community: model.index.folderURL)
        }
        .help("Choose a depth record made elsewhere for this book; Reader names it and keeps it where the headset finds it")
        // Who cites what across the volume's series — published beside
        // the books for the headset's cards. Dimmed for an unbound book.
        Button("Build Corpus Relations\u{2026}") {
            openWindow(id: "corpusRelations")
        }
        .disabled(bound == nil)
        // Binding (Origami Binding Profile, 24 Oct 2026): the whole book,
        // a selection of its articles, or a binder across books.
        BinderMenuItems(record: record)
        Divider()
        Button("Move to Trash", role: .destructive) { model.trashEPUB(record) }
    }
}

/// The Library shelf: opened EPUBs — all of them, the unread Inbox, the
/// Timeline (newest publication first), Alphabetical, or one folder's
/// worth. Rows reopen the rendered page; a context menu files them into
/// folders. Timeline and Alphabetical can narrow to unread via their
/// sidebar items' context menus.
struct EPUBLibraryListView: View {
    @Environment(AppModel.self) private var model
    var mode: LibraryListMode = .all
    @AppStorage("libraryTimelineUnreadOnly") private var timelineUnreadOnly = false
    @AppStorage("libraryAlphabeticalUnreadOnly") private var alphabeticalUnreadOnly = false
    @AppStorage(AppSettings.listTitleFontKey) private var listTitleFamily = ""
    /// The sort each sortable list keeps: "title" or "date", and its
    /// direction — Papers and the reader's own books each remember theirs.
    @AppStorage("papersSortKey") private var papersSortKey = "date"
    @AppStorage("papersSortAscending") private var papersSortAscending = false
    @AppStorage("mineSortKey") private var mineSortKey = "date"
    @AppStorage("mineSortAscending") private var mineSortAscending = false
    @AppStorage("pinnedSortKey") private var pinnedSortKey = "date"
    @AppStorage("pinnedSortAscending") private var pinnedSortAscending = false

    /// Whether this list offers the Title | Date tabs.
    private var isSortable: Bool {
        switch mode {
        case .timeline, .myEPUBs, .topOfPile: true
        default: false
        }
    }

    /// Records in the order the tabs ask for: by title A–Z, by the first
    /// author's surname A–Z, or by date newest first — each reversed by a
    /// second click on its tab.
    private func sortedByChoice(_ records: [EPUBRecord], key: String,
                                ascending: Bool) -> [EPUBRecord] {
        let sorted: [EPUBRecord]
        if key == "title" {
            sorted = records.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
            return ascending ? sorted : sorted.reversed()
        }
        if key == "author" {
            func surname(_ record: EPUBRecord) -> String {
                let first = record.authorList.first ?? record.author
                return (first.split(separator: " ").last.map(String.init) ?? first)
                    .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            }
            sorted = records.sorted {
                let a = surname($0), b = surname($1)
                return a == b ? $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending : a < b
            }
            return ascending ? sorted : sorted.reversed()
        }
        // Each date parsed once, not on every comparison — the list sorts
        // again on every redraw, and each click on a book redraws it.
        sorted = records.map { ($0, publicationDate($0)) }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
        return ascending ? sorted : sorted.reversed()
    }

    private var unsearchedRecords: [EPUBRecord] {
        switch mode {
        case .all:
            return model.pinnedFirst(model.epubRecords(inFolder: nil))
        case .folder(let name):
            return model.pinnedFirst(model.epubRecords(inFolder: name))
        case .inbox, .allInbox:
            return model.inboxEPUBRecords
        case .topOfPile:
            return sortedByChoice(model.epubRecords(inFolder: nil).filter { model.isTopOfPile($0) },
                                  key: pinnedSortKey, ascending: pinnedSortAscending)
        case .timeline:
            return model.pinnedFirst(sortedByChoice(
                model.epubRecords(inFolder: nil).filter { !timelineUnreadOnly || model.isUnread($0) },
                key: papersSortKey, ascending: papersSortAscending))
        case .alphabetical:
            return model.pinnedFirst(model.epubRecords(inFolder: nil)
                .filter { !alphabeticalUnreadOnly || model.isUnread($0) }
                .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending })
        case .setAside:
            return model.epubSetAsideRecords
        case .myEPUBs:
            return model.pinnedFirst(sortedByChoice(
                model.epubRecords(byAuthor: model.authorName),
                key: mineSortKey, ascending: mineSortAscending))
        }
    }

    /// The book's own date when it carries one, else when it arrived.
    private func publicationDate(_ record: EPUBRecord) -> Date {
        record.dateISO.flatMap(LiquidDoc.parseISO8601) ?? record.openedAt
    }

    private var inFolder: Bool {
        if case .folder = mode { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            if case .timeline = mode {
                AuthorSortTabs(key: $papersSortKey, ascending: $papersSortAscending, tabs: SortTab.works)
            } else if case .myEPUBs = mode {
                AuthorSortTabs(key: $mineSortKey, ascending: $mineSortAscending, tabs: SortTab.works)
            } else if case .topOfPile = mode {
                AuthorSortTabs(key: $pinnedSortKey, ascending: $pinnedSortAscending, tabs: SortTab.works)
            }
            bookList
            // A binder being made shows in its own window (BinderDialog,
            // EPUBBinderViews.swift), not in this column.
        }
    }

    private var bookList: some View {
        let query = model.searchText.trimmingCharacters(in: .whitespaces)
        let split = model.searchSplitEPUBs(unsearchedRecords)
        let records = split.named + split.inText.map(\.record)
        // Papers lists every PDF too, among the EPUBs (11 Dec 2026).
        let pdfs = papersPDFs(query: query)
        // Selection IS the open book: the row highlights natively, and
        // selecting a row opens it in the reader. While Find holds words,
        // any result opens already searching for them — at the first
        // place they stand, as Find inside the book does — whether it
        // was found by its title or in its text.
        let base = epubListSelection(model)
        let selection = Binding<Set<String>>(
            get: { base.wrappedValue },
            set: { ids in
                if ids.count == 1, let id = ids.first, !query.isEmpty, !id.hasPrefix("pdf:") {
                    if id == model.openEPUBRecordID {
                        model.requestReaderFind(query)
                    } else {
                        model.pendingBookFind = (id, query)
                    }
                }
                base.wrappedValue = ids
            })
        return ScrollViewReader { proxy in
          List(selection: selection) {
            if query.isEmpty || split.inText.isEmpty {
                if pdfs.isEmpty {
                    ForEach(split.named) { record in bookRow(record, match: nil) }
                } else {
                    ForEach(mode == .allInbox ? mergedInbox(split.named, pdfs)
                                              : mergedPapers(split.named, pdfs)) { paper in
                        switch paper {
                        case .epub(let record): bookRow(record, match: nil)
                        case .pdf(let item): PDFLibraryRow(item: item, bold: !PDFLibrary.shared.isOpened(item))
                        }
                    }
                }
            } else {
                // Title, author and venue first; the books that carry the
                // words only in their text below, each saying where.
                if !split.named.isEmpty || !pdfs.isEmpty {
                    Section("Title, Author or Venue") {
                        ForEach(split.named) { record in bookRow(record, match: nil) }
                        ForEach(pdfs) { item in
                            PDFLibraryRow(item: item, bold: !PDFLibrary.shared.isOpened(item))
                        }
                    }
                }
                Section("In the Text") {
                    ForEach(split.inText, id: \.record.id) { hit in
                        bookRow(hit.record, match: hit.match)
                    }
                }
            }
        }
        // The list starts right under the toolbar, no dead air.
        .contentMargins(.top, 0, for: .scrollContent)
        .overlay {
            if records.isEmpty && pdfs.isEmpty {
                ContentUnavailableView {
                    Label(emptyTitle, systemImage: "books.vertical")
                } description: {
                    Text(emptyDescription)
                }
            }
        }
        // A book just imported: scrolled to, its row already selected
        // (selection is the open book).
        .task(id: model.libraryRevealID) {
            guard let id = model.libraryRevealID else { return }
            // Let the list take in the new record before scrolling.
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation { proxy.scrollTo(id, anchor: .center) }
            model.libraryRevealID = nil
        }
        }
    }

    /// One paper in Papers: an EPUB or a PDF.
    enum Paper: Identifiable {
        case epub(EPUBRecord)
        case pdf(PDFLibrary.Item)
        var id: String {
            switch self {
            case .epub(let record): record.id
            case .pdf(let item): item.id
            }
        }
    }

    /// The PDFs Papers lists: all of them not set aside, Find's words in
    /// their title, authors or venue, and only those not yet opened while
    /// Papers is narrowed to unread.
    private func papersPDFs(query: String) -> [PDFLibrary.Item] {
        let library = PDFLibrary.shared
        // The Inbox above EPUB holds the newest PDFs among the EPUBs.
        if case .allInbox = mode {
            return library.inbox.filter { PDFLibrary.matches($0, query: query) }
        }
        guard case .timeline = mode else { return [] }
        return library.shown.filter {
            PDFLibrary.matches($0, query: query) && (!timelineUnreadOnly || !library.isOpened($0))
        }
    }

    /// EPUBs and PDFs as one list, in the order Papers' tabs ask for, the
    /// pinned and To Read first.
    private func mergedPapers(_ records: [EPUBRecord], _ pdfs: [PDFLibrary.Item]) -> [Paper] {
        func surname(_ name: String) -> String {
            (name.split(separator: " ").last.map(String.init) ?? name)
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        }
        typealias Keyed = (paper: Paper, title: String, surname: String, date: Date, pinned: Bool)
        var all: [Keyed] = records.map {
            (.epub($0), $0.title, surname($0.authorList.first ?? $0.author), publicationDate($0),
             model.isToRead($0) || model.isTopOfPile($0))
        }
        all += pdfs.map {
            (.pdf($0), $0.title, $0.surname, $0.date ?? $0.added, PDFLibrary.shared.isPinned($0))
        }
        let sorted: [Keyed]
        switch papersSortKey {
        case "title": sorted = all.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case "author": sorted = all.sorted { $0.surname == $1.surname
            ? $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending : $0.surname < $1.surname }
        default: sorted = all.sorted { $0.date < $1.date }
        }
        let ordered = papersSortAscending ? sorted : sorted.reversed()
        return (ordered.filter(\.pinned) + ordered.filter { !$0.pinned }).map(\.paper)
    }

    /// New EPUBs and PDFs as one Inbox, newest arrival first. The EPUBs
    /// keep the Inbox's own order (a conversation's letters together);
    /// each PDF slots in before the first EPUB that arrived earlier.
    private func mergedInbox(_ records: [EPUBRecord], _ pdfs: [PDFLibrary.Item]) -> [Paper] {
        var waiting = pdfs.sorted { $0.added > $1.added }[...]
        var out: [Paper] = []
        for record in records {
            while let pdf = waiting.first, pdf.added > record.openedAt {
                out.append(.pdf(pdf))
                waiting = waiting.dropFirst()
            }
            out.append(.epub(record))
        }
        out += waiting.map { .pdf($0) }
        return out
    }

    /// The passage with Find's words marked.
    private func marked(_ passage: String) -> AttributedString {
        var text = AttributedString(passage)
        let query = model.searchText.trimmingCharacters(in: .whitespaces)
        var searchStart = text.startIndex
        while !query.isEmpty,
              let range = text[searchStart...].range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].font = .caption.bold()
            text[range].foregroundColor = .primary
            searchStart = range.upperBound
        }
        return text
    }

    /// One book in the list; a text match carries where Find met it.
    @ViewBuilder
    private func bookRow(_ record: EPUBRecord, match: AppModel.EPUBTextMatch?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            // Its cover at the head of the row (8 Dec 2026).
            BookCoverThumbnail(record: record,
                               folder: AppModel.unpackedEPUBURL(inFolder: record.folder))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    // To Read's bookmark, else the pin — To Read leads the list.
                    Image(systemName: model.isToRead(record) ? "bookmark.fill" : "pin.fill")
                        .font(.caption)
                        .foregroundStyle(model.isToRead(record) ? Color.teal : EmberIconLabelStyle.ember)
                        .opacity(model.isToRead(record) || model.isTopOfPile(record) ? 1 : 0)
                    Text(record.title)
                        .font(listTitleFamily.isEmpty ? .body : Font.custom(listTitleFamily, size: 13))
                        .fontWeight(isBold(record) ? .bold : .regular)
                        .lineLimit(2)
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .opacity(0)
                    HStack(spacing: 6) {
                        Text(record.author)
                        if let filed = model.epubFolder(for: record.id), !inFolder {
                            Text("· \(filed)")
                        }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                // The reader's whole-document annotation, quiet
                // lines under the author.
                if let note = model.documentAnnotationNote(forRecordID: record.id) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .opacity(0)
                        Text(note)
                            .font(.caption)
                            .italic()
                            .foregroundStyle(.tertiary)
                            .lineLimit(2)
                    }
                }
                // A text match says where: the passage, the words in it
                // marked, and how many places in the book carry them.
                if let match {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .opacity(0)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(marked(match.passage))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                            Text(match.count == 1 ? "1 place" : "\(match.count) places")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .tag(record.id)
        // A row drags as the book's own .epub: onto the Binder window
        // (EPUBBinderViews.swift), or out to the Finder as a copy.
        .draggable(AppModel.storedEPUBURL(inFolder: record.folder))
        .contextMenu {
            Menu("File Under") {
                ForEach(model.epubFolders, id: \.self) { name in
                    Button(name) { model.fileEPUB(record.id, under: name) }
                }
                if !model.epubFolders.isEmpty { Divider() }
                Button("New Folder…") { model.promptNewEPUBFolder(fileAfter: record.id) }
            }
            if model.epubFolder(for: record.id) != nil {
                Button("Remove from Folder") { model.unfileEPUB(record.id) }
            }
            Divider()
            EPUBPileMenu(record: record)
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    /// Bold: in the Inbox, not yet opened (whoever wrote it); elsewhere,
    /// unread.
    private func isBold(_ record: EPUBRecord) -> Bool {
        if mode == .inbox || mode == .allInbox { return model.isUnopened(record) }
        return model.isUnread(record)
    }

    private var emptyTitle: String {
        switch mode {
        case .folder: "Empty Folder"
        case .inbox, .allInbox: "Nothing New"
        case .topOfPile: "Nothing Pinned"
        case .setAside: "Nothing Set Aside"
        case .myEPUBs: "No EPUBs by You"
        default: "No EPUBs Yet"
        }
    }

    private var emptyDescription: String {
        switch mode {
        case .folder(let name):
            "File EPUBs into \u{201C}\(name)\u{201D} from any book's context menu (File Under)."
        case .inbox:
            "Books you add appear here, newest first, in bold until you open them."
        case .allInbox:
            "EPUBs and PDFs you add appear here, newest first, in bold until you open them."
        case .topOfPile:
            "Right-click a book and choose Pin — it gathers here and floats first in every list."
        case .setAside:
            "Right-click a book and choose Set Aside to tuck it out of the lists — it waits here until brought back."
        case .myEPUBs:
            "EPUBs whose author field matches your name in Settings → Author will gather here."
        case .timeline where timelineUnreadOnly, .alphabetical where alphabeticalUnreadOnly:
            "Nothing unread — this list is narrowed to unread (right-click its sidebar item to show everything)."
        default:
            "Open an EPUB (⌘O) or drag one in, and it appears here."
        }
    }
}

/// The book lists' shared selection: the highlighted row is the book
/// open in the reader, and selecting a row opens it.
@MainActor
/// A list's selection when Find has text matches in it: choosing a book
/// Find met only in its text opens it already searching for the words,
/// as the Library's own list does.
/// A list's selection while its Find holds words: any result opens
/// already searching for them, as Find inside the book does — found by
/// title or in the text alike.
func epubFindSelection(_ model: AppModel, textIDs: Set<String>, query: String) -> Binding<Set<String>> {
    let base = epubListSelection(model)
    let words = query.trimmingCharacters(in: .whitespaces)
    return Binding(
        get: { base.wrappedValue },
        set: { ids in
            if ids.count == 1, let id = ids.first, !words.isEmpty {
                if id == model.openEPUBRecordID {
                    model.requestReaderFind(words)
                } else {
                    model.pendingBookFind = (id, words)
                }
            }
            base.wrappedValue = ids
        })
}

/// A book Find met only in its text: its row, then where — the passage
/// with the words marked, and how many places carry them.
struct EPUBTextMatchRow: View {
    let record: EPUBRecord
    let match: AppModel.EPUBTextMatch
    let query: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            EPUBRecordRow(record: record)
            Text(marked(match.passage))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            if match.count > 1 {
                Text("\(match.count) places in the text")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func marked(_ passage: String) -> AttributedString {
        var text = AttributedString(passage)
        let words = query.trimmingCharacters(in: .whitespaces)
        var start = text.startIndex
        while !words.isEmpty,
              let range = text[start...].range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].font = .caption.bold()
            text[range].foregroundColor = .primary
            start = range.upperBound
        }
        return text
    }
}

func epubListSelection(_ model: AppModel) -> Binding<Set<String>> {
    Binding(
        get: { model.epubListSelectionIDs },
        set: { ids in
            // A plain click lands one id and opens it, as always; a
            // ⌘-click gathers more without opening, so a set of papers
            // can be acted on together (Export with DOI Names…).
            model.epubListSelectionIDs = ids
            // A PDF among the papers (Papers lists them too): its own
            // reading window.
            if ids.count == 1, let id = ids.first, id.hasPrefix("pdf:") {
                PDFLibrary.shared.open(id: id)
                return
            }
            if ids.count == 1, let id = ids.first {
                if id != model.openEPUBRecordID {
                    model.openEPUBRecord(withID: id)
                }
                // A click means READ: while this venue's wide face (the
                // Map, a relation view) holds the window, hand it to the
                // reader — even for a book already open behind it, which
                // the re-open guard above would otherwise leave hidden.
                switch model.sidebarSelection {
                case .epubPublication, .epubPublicationAuthor, .epubPublicationTopic, .epubsTopOfPile:
                    if model.venueViewMode != .documents {
                        model.venueViewMode = .documents
                    }
                default:
                    break
                }
            }
        }
    )
}

/// One opened-EPUB row: title (bold while unread) and author, tagged so
/// its List selects — and thereby opens — it. Reused by the author and
/// venue lists; their Lists take `epubListSelection`.
struct EPUBRecordRow: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppSettings.listTitleFontKey) private var listTitleFamily = ""
    let record: EPUBRecord
    /// When shown inside a folder or author group, the redundant subtitle
    /// line can be dropped.
    var showsSubtitle: Bool = true

    /// The chosen book wears a bar at the list's right edge instead of
    /// the system's full-row fill (10 Oct 2026).
    private var isChosen: Bool { model.epubListSelectionIDs.contains(record.id) }

    var body: some View {
        // Set flush right, against the reading it opens beside, a point
        // larger than the system's list type.
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    // To Read's bookmark, else the pin — To Read leads the list.
                    Image(systemName: model.isToRead(record) ? "bookmark.fill" : "pin.fill")
                        .font(.caption)
                        .foregroundStyle(model.isToRead(record) ? Color.teal : EmberIconLabelStyle.ember)
                        .opacity(model.isToRead(record) || model.isTopOfPile(record) ? 1 : 0)
                    Text(record.title)
                        .font(listTitleFamily.isEmpty ? .system(size: 14) : Font.custom(listTitleFamily, size: 14))
                        .fontWeight(model.isUnread(record) ? .bold : .regular)
                        .lineLimit(2)
                }
                if showsSubtitle {
                    HStack(spacing: 4) {
                        // A letter from Author wears an envelope: the title
                        // above is its subject.
                        if record.isLetter {
                            Image(systemName: "envelope")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                        Text(record.author)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                // The reader's whole-document annotation, quiet lines
                // under the author.
                if let note = model.documentAnnotationNote(forRecordID: record.id) {
                    Text(note)
                        .font(.system(size: 11))
                        .italic()
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }
            // Its cover, flush right with the row (8 Dec 2026).
            BookCoverThumbnail(record: record,
                               folder: AppModel.unpackedEPUBURL(inFolder: record.folder))
                .padding(.top, 2)
        }
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        // The selection, quietly: a bar at the right edge.
        .overlay(alignment: .trailing) {
            if isChosen {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 3)
                    .padding(.vertical, 4)
            }
        }
        // No full-row fill, and the ink stays the page's own rather than
        // turning to the selection's white.
        .environment(\.backgroundProminence, .standard)
        .background(NoListSelectionFill())
        .tag(record.id)
        .contextMenu {
            EPUBPileMenu(record: record)
        }
        .accessibilityLabel({
            var parts = [record.title]
            if !record.author.isEmpty { parts.append("by \(record.author)") }
            if model.isUnread(record) { parts.append("unread") }
            return parts.joined(separator: ", ")
        }())
        .accessibilityHint("Double-tap to open")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

/// Turns off the list's own selection fill. A SwiftUI List on the Mac is
/// an AppKit table, and SwiftUI offers no way to restyle its selection;
/// the table itself can be told to draw none. Selection still works —
/// click, arrow keys, ⌘-click — only its paint is gone, so a row can show
/// its choice its own way.
private struct NoListSelectionFill: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.apply() }

    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        /// Walks up to the table the row lives in, once laid out.
        func apply() {
            DispatchQueue.main.async { [weak self] in
                var node = self?.superview
                while let current = node {
                    if let table = current as? NSTableView {
                        if table.selectionHighlightStyle != .none {
                            table.selectionHighlightStyle = .none
                        }
                        return
                    }
                    node = current.superview
                }
            }
        }
    }
}

/// Views ▸ Authors: the authors of record, names only, each with how
/// many books they authored here. Click a name for their documents.
/// Automatic — nothing the user curates.
struct AuthorsListView: View {
    @Environment(AppModel.self) private var model
    /// Name, Papers or Date (their oldest paper), and its direction —
    /// a second click on the chosen tab reverses it.
    @AppStorage("authorsSortKey") private var sortKey = "name"
    @AppStorage("authorsSortAscending") private var ascending = true
    @State private var showsSetAside = false

    /// The surname as a sort key: the last word, diacritics folded.
    private func surname(_ name: String) -> String {
        (name.components(separatedBy: .whitespaces).last ?? name)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    var body: some View {
        let counts = model.epubAuthorCounts
        let firstDates = model.epubAuthorFirstDates
        let pinned = Set(model.globalPinnedAuthors)
        let setAside = Set(model.globalSetAsideAuthors)
        let everyone = model.epubAuthors.filter(model.matchesFind)
        let sorted = everyone.filter { !setAside.contains($0) }.sorted { a, b in
            // Pinned people float first, whatever the order.
            let ap = pinned.contains(a), bp = pinned.contains(b)
            if ap != bp { return ap }
            let ordered: Bool
            switch sortKey {
            case "papers":
                let ca = counts[a.lowercased()] ?? 0, cb = counts[b.lowercased()] ?? 0
                ordered = ca == cb ? surname(a) < surname(b) : ca < cb
            case "date":
                let da = firstDates[a.lowercased()] ?? .distantFuture
                let db = firstDates[b.lowercased()] ?? .distantFuture
                ordered = da == db ? surname(a) < surname(b) : da < db
            default:
                let sa = surname(a), sb = surname(b)
                ordered = sa == sb ? a.localizedCaseInsensitiveCompare(b) == .orderedAscending : sa < sb
            }
            return ascending ? ordered : !ordered
        }
        let asideNames = everyone.filter { setAside.contains($0) }
        VStack(spacing: 0) {
            AuthorSortTabs(key: $sortKey, ascending: $ascending)
            List {
                ForEach(sorted, id: \.self) { author in
                    row(author, count: counts[author.lowercased()] ?? 0,
                        isPinned: pinned.contains(author), isAside: false)
                }
                if !asideNames.isEmpty {
                    Section {
                        if showsSetAside {
                            ForEach(asideNames, id: \.self) { author in
                                row(author, count: counts[author.lowercased()] ?? 0,
                                    isPinned: false, isAside: true)
                            }
                        }
                    } header: {
                        Button(showsSetAside ? "Hide Set Aside (\(asideNames.count))"
                                             : "Set Aside (\(asideNames.count))") {
                            showsSetAside.toggle()
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .overlay {
                if everyone.isEmpty {
                    ContentUnavailableView {
                        Label("No Authors Yet", systemImage: "person.2")
                    } description: {
                        Text("Open an EPUB and its author appears here.")
                    }
                }
            }
        }
    }

    private func row(_ author: String, count: Int, isPinned: Bool, isAside: Bool) -> some View {
        Button {
            model.sidebarSelection = .epubAuthor(author)
        } label: {
            HStack {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundStyle(EmberIconLabelStyle.ember)
                    .opacity(isPinned ? 1 : 0)
                Label(author, systemImage: "person")
                Spacer()
                Text("\(count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .opacity(isAside ? 0.55 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .contextMenu {
            if isAside {
                Button("Put Back", systemImage: "archivebox.fill") { model.bringBackGlobalAuthor(author) }
            } else {
                Button(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin") {
                    isPinned ? model.unpinGlobalAuthor(author) : model.pinGlobalAuthor(author)
                }
                Button("Set Aside", systemImage: "archivebox") { model.setAsideGlobalAuthor(author) }
            }
        }
    }
}

/// Name | Papers | Date above the Authors list — the Title | Date tabs'
/// behaviour: a click chooses, a second click on the chosen tab reverses.
/// Name starts A–Z by surname, Papers most first, Date oldest paper first.
struct AuthorSortTabs: View {
    @Binding var key: String
    @Binding var ascending: Bool
    /// The tabs: Authors' own by default; lists of works pass `.works`.
    var tabs: [SortTab] = SortTab.authors
    @AppStorage(AppSettings.readerThemeKey) private var themeRaw = ReaderTheme.highContrast.rawValue
    /// Edited theme colours repaint live.
    @AppStorage(ThemeColorOverrides.tickKey) private var themeTick = 0
    @Environment(\.colorScheme) private var colorScheme
    private var theme: ReaderTheme { ReaderTheme(rawValue: themeRaw) ?? .highContrast }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.value) { tab($0.title, value: $0.value, startsAscending: $0.startsAscending) }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.12)))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func tab(_ title: String, value: String, startsAscending: Bool) -> some View {
        let chosen = key == value
        return Button {
            if chosen { ascending.toggle() } else { key = value; ascending = startsAscending }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if chosen {
                    Image(systemName: ascending ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
            }
            .font(.callout)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .foregroundStyle(theme.textColor(for: colorScheme) ?? Color.primary)
            .background(RoundedRectangle(cornerRadius: 5)
                // The chosen tab wears the theme's own page, not the
                // system's white — High Contrast, untouched, keeps it.
                .fill(chosen ? (theme.background(for: colorScheme)
                                ?? Color(nsColor: .controlBackgroundColor)) : .clear)
                .shadow(color: .black.opacity(chosen ? 0.12 : 0), radius: 1, y: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(chosen ? "Click again to reverse" : "Sort by \(title.lowercased())")
    }
}

/// One tab of a list's sort: its label, its key, and which way it starts.
struct SortTab: Hashable {
    let title: String
    let value: String
    let startsAscending: Bool

    /// Authors: Name A–Z by surname, Papers most first, Date oldest first.
    static let authors = [SortTab(title: "Name", value: "name", startsAscending: true),
                          SortTab(title: "Papers", value: "papers", startsAscending: false),
                          SortTab(title: "Date", value: "date", startsAscending: true)]
    /// Lists of works — Papers, Pinned, Books: Title A–Z, Author A–Z by
    /// the first author's surname, Date newest first.
    static let works = [SortTab(title: "Title", value: "title", startsAscending: true),
                        SortTab(title: "Author", value: "author", startsAscending: true),
                        SortTab(title: "Date", value: "date", startsAscending: false)]
}

/// Views ▸ Authors ▸ one author: what they authored, newest first. The
/// header row leads back to the author list.
struct AuthorBooksListView: View {
    @Environment(AppModel.self) private var model
    let name: String

    var body: some View {
        List(selection: epubListSelection(model)) {
            Section {
                // The pinned books simply first, as in every list.
                ForEach(model.pinnedFirst(model.epubRecords(byAuthor: name))) { record in
                    EPUBRecordRow(record: record, showsSubtitle: false)
                }
            } header: {
                Button {
                    model.sidebarSelection = .authors
                } label: {
                    Label(name, systemImage: "chevron.backward")
                }
                .buttonStyle(.plain)
                .help("Back to Authors")
            }
        }
        // The list starts right under the toolbar, no dead air.
        .contentMargins(.top, 0, for: .scrollContent)
        .overlay {
            if model.epubRecords(byAuthor: name).isEmpty {
                ContentUnavailableView {
                    Label(name, systemImage: "person")
                } description: {
                    Text("Nothing by this author is in the library now.")
                }
            }
        }
    }
}

/// Library ▸ Journals (or Proceedings — Settings ▸ Layout chooses the
/// word): the venues the opened EPUBs are part of, names only, each
/// with how many books it holds here. Click a venue for its books.
/// Automatic — read from each book's Visual-Meta or package metadata.
struct JournalsListView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppSettings.venueLabelKey) private var venueLabel = "Journals"

    var body: some View {
        let venues = model.epubPublications.filter(model.matchesFind)
        // One pass over the shelf for every badge, not one per row.
        let counts = model.epubPublicationCounts
        List {
            ForEach(venues, id: \.self) { venue in
                Button {
                    model.sidebarSelection = .epubPublication(venue)
                } label: {
                    HStack {
                        Label(venue, systemImage: "newspaper")
                        Spacer()
                        Text("\(counts[venue.lowercased()] ?? 0)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .contextMenu {
                    // The AI reads every paper afresh — topics, people,
                    // technologies, places — overwriting what the corpus
                    // record holds. The Map's computed views draw on it.
                    Button("Re-Generate AI Analysis") {
                        Task {
                            await model.extractEntities(inPublication: venue,
                                                        force: true)
                            await model.analysePublication(venue)
                        }
                    }
                    Divider()
                    #if DEBUG || EDITOR
                    // The publisher's handoff: the venue's whole set,
                    // clean, to the Desktop — DOI-named files and a
                    // manifest. Parked with Editor Mode until the next
                    // proceedings pass.
                    Button("Export Proceedings") { model.exportProceedings(venue) }
                    Divider()
                    #endif
                    // Papers write the same venue slightly differently;
                    // declaring one the same as another folds them.
                    Menu("Is the Same As") {
                        ForEach(venues.filter {
                            $0.caseInsensitiveCompare(venue) != .orderedSame
                        }, id: \.self) { other in
                            Button(other) { model.mergeVenue(venue, into: other) }
                        }
                    }
                    let aliases = model.aliasesFiled(under: venue)
                    if !aliases.isEmpty {
                        Menu("Separate") {
                            ForEach(aliases, id: \.self) { alias in
                                Button(alias) { model.separateVenue(alias) }
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if venues.isEmpty {
                ContentUnavailableView {
                    Label("No \(venueLabel) Yet", systemImage: "newspaper")
                } description: {
                    Text("Books gather here when they declare the journal or proceedings they are part of — in their Visual-Meta or the EPUB's own metadata.")
                }
            }
        }
    }
}

/// Library ▸ Journals ▸ one venue: the books it holds here, the pinned
/// ones simply first. The header is the venue's name; the sidebar is
/// the way back. Books Set Aside stay hidden behind a pill at the foot
/// of the list, and unfold below it when asked.
struct JournalBooksListView: View {
    @Environment(AppModel.self) private var model
    let name: String
    /// The peek's narrow column asks for the papers alone — whatever
    /// wide face (Map, a relation view) the venue is showing behind,
    /// a 240-point strip is a list's width, not a map's.
    var listOnly = false
    /// The Set Aside books stay tucked behind the foot pill until asked.
    @State private var showsSetAside = false
    /// Find at the foot of the papers: matching titles and authors
    /// alone stand in the list while the field carries words.
    @State private var findText = ""
    /// The Map's own peek: hovering the map's left edge summons the
    /// journal's list as a floating column, the way the full-screen
    /// sidebar peeks. Fades once the pointer moves on.
    @State private var showsMapList = false
    @State private var mapListHideTask: Task<Void, Never>?

    var body: some View {
        if listOnly {
            // The full-screen peek's column: the papers with the same
            // Articles/Map faces above them — without the tabs, full
            // screen strands the reader with no way onto the Map.
            @Bindable var model = model
            VStack(spacing: 0) {
                Picker("View", selection: $model.venueViewMode) {
                    ForEach(VenueViewMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                documentsList
            }
        } else {
            facePicker
        }
    }

    @ViewBuilder private var facePicker: some View {
        // The face shown lives on the model (AppModel.venueViewMode):
        // wide faces move this view between ContentView's split-view
        // branches, and local @State would reset in the crossing.
        @Bindable var model = model
        VStack(spacing: 0) {
            // The Map fills the room alone — its way back rides on the
            // map itself, not a tab row above it.
            if model.venueViewMode != .map {
                Picker("View", selection: $model.venueViewMode) {
                    ForEach(VenueViewMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            if model.venueViewMode == .documents {
                documentsList
            } else if model.venueViewMode == .map {
                venueMap
            } else {
                VenueRelationsHost(venue: name, mode: model.venueViewMode)
            }
        }
    }

    /// The venue as a flat map — the hallway's plane, here on the desk.
    /// Set Aside books stand on it too, faded, so they can be brought
    /// back where they were left.
    /// The paper's abstract, read from under its Abstract heading —
    /// the same walk the hallway Map's card fronts use.
    private func abstractText(of record: EPUBRecord) -> String {
        guard let doc = model.index.byID[record.id]?.doc else { return "" }
        var collecting = false
        var parts: [String] = []
        for paragraph in doc.body ?? [] {
            if paragraph.heading != nil {
                if collecting { break }
                collecting = paragraph.text
                    .trimmingCharacters(in: .whitespaces)
                    .lowercased() == "abstract"
            } else if collecting {
                let text = paragraph.text
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { parts.append(text) }
            }
        }
        return parts.joined(separator: "\n\n")
    }

    private var venueMap: some View {
        let shown = model.pinnedFirst(model.epubRecords(inPublication: name))
        let aside = model.epubSetAsideRecords(inPublication: name)
        // The AI's short labels ride each card in — the computed views'
        // magnets: extracted concepts and keywords plus the title
        // topics, the people the text names, the technologies and
        // places it stands on.
        let titleTopics = model.publicationAnalyses[name]?.paperTopics ?? [:]
        func mapItem(_ record: EPUBRecord, isSetAside: Bool) -> ProceedingsMapView.Item {
            let extraction = model.documentExtractions[record.id]
            let standing = model.seriesStanding(forAuthors: record.author)
            return .init(
                id: record.id, key: record.folder, title: record.title,
                author: record.author,
                isPinned: !isSetAside && model.isTopOfPile(record),
                isSetAside: isSetAside,
                topics: (extraction?.concepts ?? []) + (extraction?.keywords ?? [])
                    + (titleTopics[record.id] ?? []),
                people: extraction?.people ?? [],
                entities: (extraction?.technologies ?? []) + (extraction?.places ?? []),
                seriesName: standing?.name,
                seriesCount: standing?.count ?? 0)
        }
        return ProceedingsMapView(
            // Set Aside books leave the plane entirely; the list's own
            // Set Aside pill at its foot is where they wait.
            items: shown.map { mapItem($0, isSetAside: false) },
            folder: model.index.folderURL,
            venue: name,
            open: { id in
                // The Map holds the whole window; opening returns to the
                // Articles face so the reading pane is there to show it.
                model.venueViewMode = .documents
                model.openEPUB(address: id, fragment: nil)
            },
            // Read at lift time, live: the background index build may
            // still be importing books when the plane first stands.
            abstractFor: { id in
                guard let record = (shown + aside).first(where: { $0.id == id })
                else { return "" }
                return abstractText(of: record)
            },
            togglePin: { model.toggleTopOfPile(id: $0) },
            toggleSetAside: { id in
                guard let record = (shown + aside).first(where: { $0.id == id })
                else { return }
                if model.isSetAside(record) {
                    model.bringBack(record)
                } else {
                    model.setAside(record)
                }
            },
            back: { model.venueViewMode = .documents },
            tick: { model.adoptStanding() })
            .overlay(alignment: .leading) { mapPeekList }
            // Opening a book from the peeked list hands the room to the
            // reader — the Articles face has the pane to show it.
            .onChange(of: model.current?.doc.id) {
                if model.current != nil, model.venueViewMode == .map {
                    model.venueViewMode = .documents
                }
            }
            // The Map's computed views live on the AI's labels: papers
            // the corpus record has not read yet get read now, quietly —
            // already-extracted ones are left in peace.
            .task(id: name) {
                // The Author Rank view reads the imported dataset's
                // standing — loaded once, off the list's way.
                model.loadSeriesAuthorsIfNeeded()
                let missing = shown.contains {
                    model.documentExtractions[$0.id]?.isEmpty != false
                }
                if missing { await model.extractEntities(inPublication: name) }
            }
    }

    /// The journal's list, summoned over the map by the left edge —
    /// hover in to browse or open, move on and it fades.
    private var mapPeekList: some View {
        HStack(spacing: 0) {
            if showsMapList {
                documentsList
                    .frame(width: 300)
                    .background(.regularMaterial)
                    .clipShape(UnevenRoundedRectangle(
                        topLeadingRadius: 0, bottomLeadingRadius: 0,
                        bottomTrailingRadius: 12, topTrailingRadius: 12))
                    .shadow(radius: 8, x: 2, y: 0)
                    .onHover { inside in
                        inside ? cancelMapListHide() : scheduleMapListHide()
                    }
                    // A fade, not a slide: the list and its material are
                    // platform-hosted, and a move transition sizing one
                    // mid-flush is the macOS 27 layout crash.
                    .transition(.opacity)
            }
            Color.clear
                .frame(width: 16)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside {
                        cancelMapListHide()
                        withAnimation(.easeOut(duration: 0.2)) { showsMapList = true }
                    } else {
                        scheduleMapListHide()
                    }
                }
        }
        .frame(maxHeight: .infinity)
    }

    /// The same grace the full-screen peek gives: the pointer can cross
    /// from the edge strip onto the panel without it vanishing under it.
    private func scheduleMapListHide() {
        mapListHideTask?.cancel()
        mapListHideTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { showsMapList = false }
        }
    }

    private func cancelMapListHide() { mapListHideTask?.cancel() }

    /// The foot Find's cut for the set-aside papers: title, author, or
    /// the words anywhere in the text.
    private func findFiltered(_ records: [EPUBRecord]) -> [EPUBRecord] {
        let query = findText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return records }
        return records.filter { record in
            record.title.localizedCaseInsensitiveContains(query)
                || record.author.localizedCaseInsensitiveContains(query)
                || (model.searchableDoc(for: record)?.body ?? []).contains {
                    $0.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }
        }
    }

    /// A meeting series or a correspondence reads as its timeline; a
    /// journal as its papers.
    @ViewBuilder private var documentsList: some View {
        if model.isDialogueSeries(name) {
            MeetingSeriesList(name: name)
        } else {
            papersList
        }
    }

    private var papersList: some View {
        // The foot Find alone cuts this list: the model-wide find bar
        // never stands over the papers now, and applying its text here
        // would empty the list with no visible cause.
        // A series reads in its own order (group-position), pinned first.
        // Find reads the papers' text too: title or author first, then
        // the papers that carry the words only in their text, each with
        // the passage — opening one opens it already searching.
        let query = findText.trimmingCharacters(in: .whitespaces)
        let split = model.searchSplitEPUBs(
            model.pinnedFirst(model.inSeriesOrder(model.epubRecords(inPublication: name))),
            query: query)
        let shown = split.named
        let textHits = split.inText
        let aside = findFiltered(model.epubSetAsideRecords(inPublication: name))
        return List(selection: epubFindSelection(model, textIDs: Set(textHits.map(\.record.id)),
                                                 query: query)) {
            Section {
                ForEach(shown) { record in
                    EPUBRecordRow(record: record)
                }
                if !aside.isEmpty {
                    setAsidePill(count: aside.count)
                    if showsSetAside {
                        ForEach(aside) { record in
                            EPUBRecordRow(record: record)
                                .opacity(0.55)
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: "moon.zzz")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                        }
                    }
                }
            } header: {
                Text(textHits.isEmpty ? name : "\(name) — Title or Author")
            }
            if !textHits.isEmpty {
                Section("In the Text") {
                    ForEach(textHits, id: \.record.id) { hit in
                        EPUBTextMatchRow(record: hit.record, match: hit.match, query: query)
                    }
                }
            }
        }
        // The list starts right under the toolbar, no dead air.
        .contentMargins(.top, 0, for: .scrollContent)
        .overlay {
            if shown.isEmpty, textHits.isEmpty, aside.isEmpty {
                ContentUnavailableView {
                    Label(name, systemImage: "newspaper")
                } description: {
                    Text(findText.isEmpty
                         ? "Nothing from this venue is in the library now."
                         : "No paper here carries “\(findText)”.")
                }
            }
        }
        // Find at the foot: the Map's own capsule, here under the papers.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Find", text: $findText)
                    .textFieldStyle(.plain)
                if !findText.isEmpty {
                    Button {
                        findText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.secondary.opacity(0.12)))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
            .overlay(alignment: .top) { Divider() }
        }
    }

    /// The pill at the foot of the articles: outlined while the Set
    /// Aside books rest hidden, filled while they stand revealed below.
    private func setAsidePill(count: Int) -> some View {
        HStack {
            Spacer()
            Button {
                withAnimation(.snappy) { showsSetAside.toggle() }
            } label: {
                Label("Set Aside", systemImage: "archivebox")
                    .font(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .foregroundStyle(showsSetAside
                                     ? AnyShapeStyle(Color.white)
                                     : AnyShapeStyle(.secondary))
                    .background(Capsule().fill(showsSetAside ? Color.accentColor : .clear))
                    .overlay {
                        if !showsSetAside {
                            Capsule().strokeBorder(.secondary.opacity(0.6))
                        }
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(showsSetAside
                  ? "Tuck the Set Aside books away again"
                  : "Reveal the \(count) Set Aside book\(count == 1 ? "" : "s") below")
            Spacer()
        }
        .listRowSeparator(.hidden)
        .padding(.vertical, 4)
    }

}

/// The sidebar's "To Acquire" list: books the Vision Pro headset asked for
/// from its Author Map citation cards. Each wish tells what it knows —
/// author, year, when it was asked for, and whatever the scholarly
/// services add (venue, abstract, an open-access copy) — and carries
/// the ways to go get it: DOI, an open copy, and searches of Google
/// Scholar, Google Books, and the Open Library.
struct AcquisitionsListView: View {
    @Environment(AppModel.self) private var model
    /// What the lookup services know about each wish, gathered as the
    /// rows appear — the same cache the citation cards read.
    @State private var enrichments: [String: CitationLookup.Enrichment] = [:]

    var body: some View {
        let items = model.acquisitions.filter { model.matchesFind($0.title + " " + $0.author) }
        List {
            ForEach(items) { wanted in
                AcquisitionRow(
                    wanted: wanted,
                    enrichment: enrichments[wanted.id],
                    dismiss: { model.removeAcquisition(wanted.id) })
                .task(id: wanted.id) {
                    guard enrichments[wanted.id] == nil else { return }
                    let record = Self.record(for: wanted)
                    if let found = await CitationLookup.enrich(record),
                       found.found {
                        enrichments[wanted.id] = found
                    }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .padding(.vertical, 4)
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .overlay {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Nothing to Acquire", systemImage: "checkmark.circle")
                } description: {
                    Text("Books requested from the Vision Pro\u{2019}s Author Map appear here.")
                }
            }
        }
    }

    /// A wish as the lookup services read one — the same bridge the
    /// citation cards use, so the cache is shared.
    private static func record(for wanted: EPUBAcquisitions.Wanted) -> BibTeXRecord {
        var fields = ["title": wanted.title, "author": wanted.author]
        if let year = wanted.year { fields["year"] = String(year) }
        if let doi = wanted.doi, !doi.isEmpty { fields["doi"] = doi }
        return BibTeXRecord(raw: "", entryType: "misc",
                            key: wanted.id, fields: fields)
    }
}

/// One wish: everything known about it, and the doors to acquiring it.
private struct AcquisitionRow: View {
    @Environment(AppModel.self) private var model
    let wanted: EPUBAcquisitions.Wanted
    let enrichment: CitationLookup.Enrichment?
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(EmberIconLabelStyle.ember)
                .frame(width: 8, height: 8)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 4) {
                Text(wanted.title)
                    .font(.body.weight(.medium))
                    .lineLimit(3)
                Text(byline)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let summary = enrichment?.abstract ?? enrichment?.tldr {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }
                HStack(spacing: 8) {
                    if let doi = doiURL {
                        searchButton("DOI", url: doi,
                                     help: "The work's page at its publisher")
                    }
                    if let open = enrichment?.openAccessURL,
                       let url = URL(string: open) {
                        searchButton("Open Copy", url: url,
                                     help: "A free copy the lookup services found")
                    }
                    searchButton("Scholar",
                                 url: searchURL("https://scholar.google.com/scholar?q="),
                                 help: "Search Google Scholar for this work")
                    searchButton("Books",
                                 url: searchURL("https://www.google.com/search?tbm=bks&q="),
                                 help: "Search Google Books for this work")
                    searchButton("Open Library",
                                 url: searchURL("https://openlibrary.org/search?q="),
                                 help: "Search the Internet Archive's Open Library")
                }
                .padding(.top, 2)
                if let source = enrichment?.source {
                    Text("Details from \(source)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Button(role: .destructive) {
                dismiss()
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Dismiss this wish")
        }
    }

    /// Author · year · venue · asked date — whatever the wish and the
    /// lookup can tell between them.
    private var byline: String {
        let year = wanted.year.map(String.init) ?? enrichment?.year ?? ""
        let asked = "asked " + wanted.added.formatted(
            .dateTime.day().month(.abbreviated).year())
        return [wanted.author, year, enrichment?.venue ?? "", asked]
            .filter { !$0.isEmpty }
            .joined(separator: " \u{00B7} ")
    }

    private var doiURL: URL? {
        guard let doi = wanted.doi ?? enrichment?.doi, !doi.isEmpty else { return nil }
        return URL(string: doi.hasPrefix("http") ? doi : "https://doi.org/\(doi)")
    }

    /// The work's title and author as one query, on the given engine.
    private func searchURL(_ base: String) -> URL? {
        let query = [wanted.title, wanted.author]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return URL(string: base + query)
    }

    @ViewBuilder
    private func searchButton(_ title: String, url: URL?, help: String) -> some View {
        if let url {
            Button(title) {
                // A wished-for work's DOI may lead to an EPUB Origami
                // Text can shelve; a search engine never does.
                if !model.claimLink(url) { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(help)
        }
    }
}

/// A conference or journal's papers filtered by a single author or AI topic.
/// Selecting a row opens it in the reader; the header navigates back to the
/// venue's full list.
struct PublicationFilteredListView: View {
    @Environment(AppModel.self) private var model
    let venue: String
    let filter: PublicationFilter

    /// The venue's papers by this author (or on this topic), before Find.
    private var unsearched: [EPUBRecord] {
        switch filter {
        case .author(let name):
            (model.pinnedFirst(
                model.epubRecords(inPublication: venue).filter { record in
                    // Some records hold the joined byline as one string;
                    // the sidebar lists people, so match within commas.
                    record.authorList.contains { entry in
                        entry.components(separatedBy: ",").contains {
                            $0.trimmingCharacters(in: .whitespaces)
                                .caseInsensitiveCompare(name) == .orderedSame
                        }
                    }
                }
            ))
        case .topic(let topic):
            (model.pinnedFirst(
                model.epubRecords(inPublication: venue, matchingTopic: topic)))
        }
    }

    var body: some View {
        // Find reads the papers' text too, as the Library's list does.
        let query = model.searchText.trimmingCharacters(in: .whitespaces)
        let split = model.searchSplitEPUBs(unsearched)
        let records = split.named
        let textHits = split.inText
        List(selection: epubFindSelection(model, textIDs: Set(textHits.map(\.record.id)),
                                          query: query)) {
            Section {
                ForEach(records) { record in
                    EPUBRecordRow(record: record)
                }
            } header: {
                Button {
                    model.sidebarSelection = .epubPublication(venue)
                } label: {
                    Label(filterLabel, systemImage: "chevron.backward")
                }
                .buttonStyle(.plain)
                .help("Back to \(venue)")
            }
            if !textHits.isEmpty {
                Section("In the Text") {
                    ForEach(textHits, id: \.record.id) { hit in
                        EPUBTextMatchRow(record: hit.record, match: hit.match, query: query)
                    }
                }
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .overlay {
            if records.isEmpty, textHits.isEmpty {
                ContentUnavailableView {
                    Label(filterLabel, systemImage: "doc.text.magnifyingglass")
                } description: {
                    Text("No papers in this venue match \u{201C}\(filterLabel)\u{201D}.")
                }
            }
        }
    }

    private var filterLabel: String {
        switch filter {
        case .author(let name): return name
        case .topic(let topic): return topic
        }
    }
}

enum PublicationFilter {
    case author(String)
    case topic(String)
}

/// Views ▸ People: the people the user is tracking. Automatic extraction of
/// names from the EPUBs is a later step; for now this lists what the user
/// has added (with "Add Person" in the sidebar).
struct PeopleListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(model.viewPeople.filter(model.matchesFind), id: \.self) { name in
                Label(name, systemImage: "person")
                    .tag(SidebarItem.person(name))
                    .contextMenu {
                        Button("Remove") { model.removePerson(name) }
                    }
            }
        }
        .overlay {
            if model.viewPeople.isEmpty {
                ContentUnavailableView {
                    Label("No People Yet", systemImage: "person.crop.circle")
                } description: {
                    Text("Add people with “Add Person” in the sidebar. Pulling names out of the EPUBs automatically is a later step.")
                }
            }
        }
    }
}

/// Views ▸ a single person. Where the documents that mention this person
/// will gather once name extraction is added.
struct PersonListView: View {
    let name: String

    var body: some View {
        ContentUnavailableView {
            Label(name, systemImage: "person")
        } description: {
            Text("Documents mentioning \(name) will gather here once names are pulled from the EPUBs.")
        }
    }
}

/// Views ▸ Concepts: the concepts the user is tracking. Pulling concepts
/// out of the EPUBs is a later step; this lists what the user has added.
struct ConceptsListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(model.viewConcepts.filter(model.matchesFind), id: \.self) { name in
                Label(name, systemImage: "tag")
                    .tag(SidebarItem.concept(name))
                    .contextMenu {
                        Button("Remove") { model.removeConcept(name) }
                    }
            }
        }
        .overlay {
            if model.viewConcepts.isEmpty {
                ContentUnavailableView {
                    Label("No Tracked Concepts Yet", systemImage: "lightbulb")
                } description: {
                    Text("Add concepts with \u{201C}Add Concept\u{201D} in the sidebar, or open the Concept Space to explore all AI-extracted concepts.")
                }
            }
        }
    }
}

/// Views ▸ Tracked Concepts ▸ one concept: documents that discuss it.
struct ConceptListView: View {
    @Environment(AppModel.self) private var model
    let name: String

    private var concepts: [MergedConcept] { model.mergedLibraryConcepts }

    private var sourceDocs: [IndexEntry] {
        let key = MergedConcept.key(for: name)
        guard let merged = concepts.first(where: { $0.id == key }) else { return [] }
        return merged.sourceDocIDs.compactMap { model.index.byID[$0] }
    }

    var body: some View {
        Group {
            if sourceDocs.isEmpty {
                ContentUnavailableView {
                    Label(name, systemImage: "lightbulb")
                } description: {
                    Text("No documents in the library discuss this concept yet.")
                }
            } else {
                List {
                    ForEach(sourceDocs) { entry in
                        DocumentRow(entry: entry)
                            .onTapGesture(count: 2) { model.openEPUBRecord(withID: entry.doc.id) }
                    }
                }
            }
        }
        .navigationTitle(name)
    }
}

// MARK: - Concept Space (macOS)

/// The library-wide Concept Space: all AI-extracted concepts merged by
/// name, related by co-occurrence, with user-editable definitions.
struct ConceptSpaceView: View {
    @Environment(AppModel.self) private var model
    @State private var overrides = ConceptOverrideStore()
    @State private var selectedID: String?
    @State private var searchText = ""
    @State private var editingDefinition = false
    @State private var definitionText = ""

    private var concepts: [MergedConcept] { model.mergedLibraryConcepts }

    private var filtered: [MergedConcept] {
        guard !searchText.isEmpty else { return concepts }
        return concepts.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    private var selected: MergedConcept? {
        selectedID.flatMap { id in concepts.first { $0.id == id } }
    }

    var body: some View {
        NavigationSplitView {
            List(filtered, selection: $selectedID) { c in
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb")
                        .foregroundStyle(.yellow.opacity(0.85))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).font(.body)
                        if let cat = overrides.category(for: c.id) ?? c.category {
                            Text(cat).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text("\(c.sourceDocIDs.count)")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                .tag(c.id)
            }
            .searchable(text: $searchText, prompt: "Filter concepts")
            .navigationTitle("Concept Space")
            .overlay {
                if concepts.isEmpty {
                    ContentUnavailableView {
                        Label("No Concepts", systemImage: "sparkles.rectangle.stack")
                    } description: {
                        Text("AI-extracted concepts from your EPUBs will appear here. Open a document and run AI Analyse to populate the space.")
                    }
                }
            }
        } detail: {
            if let c = selected {
                conceptDetail(c)
            } else {
                ContentUnavailableView("Select a Concept",
                                       systemImage: "lightbulb",
                                       description: Text("Choose a concept from the list to see its documents, related ideas, and add your own definition."))
            }
        }
        .sheet(isPresented: $editingDefinition) {
            if let c = selected {
                definitionEditor(for: c)
            }
        }
    }

    @ViewBuilder
    private func conceptDetail(_ c: MergedConcept) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(.yellow).font(.title2)
                    Text(c.name).font(.title2).fontWeight(.semibold)
                    Spacer()
                    if let cat = overrides.category(for: c.id) ?? c.category {
                        Label(cat, systemImage: "tag").font(.caption).foregroundStyle(.secondary)
                    }
                }

                if !c.aiDescription.isEmpty {
                    groupBox("AI Description") { Text(c.aiDescription) }
                }

                groupBox("Your Definition") {
                    let def = overrides.definition(for: c.id) ?? ""
                    Group {
                        if def.isEmpty {
                            Text("Click to add your definition…").foregroundStyle(.tertiary).italic()
                        } else {
                            Text(def)
                        }
                    }
                    .onTapGesture {
                        definitionText = def
                        editingDefinition = true
                    }
                }

                if !c.sourceDocIDs.isEmpty {
                    groupBox("Documents (\(c.sourceDocIDs.count))") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(c.sourceDocIDs, id: \.self) { docID in
                                if let entry = model.index.byID[docID] {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(entry.doc.title).font(.body)
                                            Text(entry.doc.displayAuthor)
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button("Open") {
                                            model.openEPUBRecord(withID: docID)
                                        }
                                        .buttonStyle(.bordered).controlSize(.small)
                                    }
                                    Divider()
                                }
                            }
                        }
                    }
                }

                if !c.relatedConceptIDs.isEmpty {
                    groupBox("Related Concepts") {
                        FlowLayout(spacing: 6) {
                            ForEach(c.relatedConceptIDs.prefix(20), id: \.self) { key in
                                Button(MergedConcept.displayName(forKey: key)) {
                                    selectedID = key
                                }
                                .buttonStyle(.bordered).controlSize(.small)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle(c.name)
    }

    @ViewBuilder
    private func groupBox<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary).textCase(.uppercase)
            content()
        }
    }

    @ViewBuilder
    private func definitionEditor(for c: MergedConcept) -> some View {
        VStack(spacing: 16) {
            Text("Your Definition for \u{201C}\(c.name)\u{201D}").font(.headline)
            TextEditor(text: $definitionText)
                .frame(height: 120)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            HStack {
                Button("Cancel") { editingDefinition = false }
                Spacer()
                Button("Save") {
                    overrides.set(definition: definitionText, for: c.id)
                    editingDefinition = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .frame(width: 420)
    }
}

/// Simple wrapping layout for related-concept chips.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x + s.width > maxWidth && x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            rowH = max(rowH, s.height); x += s.width + spacing
        }
        return CGSize(width: maxWidth, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX && x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            rowH = max(rowH, s.height); x += s.width + spacing
        }
    }
}

/// Received ▸ Inbox: everything from other people — the unread on top,
/// bold; the recently read below, plain, only the last twenty (Dialog's
/// timeline keeps them all). A letter being read stays put until the
/// reader moves on; a small person icon marks what is addressed for the
/// user's attention.
struct InboxListView: View {
    @Environment(AppModel.self) private var model
    /// Highlighted while a file is dragged over the inbox to be imported.
    @State private var isDropTargeted = false

    var body: some View {
        let entries = model.inboxEntries
        let unread = entries.filter { model.isUnread($0.doc) }
        let read = entries.filter { !model.isUnread($0.doc) }
        List(selection: model.listSelection) {
            ForEach(unread) { row($0) }
            // Not a hairline: a soft bar marks the shelf edge between
            // what waits and what has been read.
            if !unread.isEmpty && !read.isEmpty {
                Capsule()
                    .fill(.quaternary)
                    .frame(height: 4)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            ForEach(read) { row($0) }
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView {
                    Label(model.searchText.isEmpty ? "Nothing Received" : "No Results",
                          systemImage: "tray")
                } description: {
                    Text("Letters and other documents from the community arrive here — unread in bold, the recently read below them. Drop an EPUB here to import it.")
                }
            }
        }
        // Drop an EPUB — or a LaTeX project (an Overleaf/Author zip,
        // or a bare .tex), or a reference dataset's JSON file(s) — onto
        // the inbox to bring it in.
        .dropDestination(for: URL.self) { urls, _ in
            let importable = urls.filter {
                $0.pathExtension.lowercased() == "json"
                    || AppModel.importableExtensions.contains($0.pathExtension.lowercased())
            }
            guard !importable.isEmpty else { return false }
            // A drop on the inbox is an import, as the caption says — an
            // EPUB joins the shelf even where a double-click would only
            // have opened a look. A paper dropped with its bibliography
            // imports with it.
            for url in importable where url.pathExtension.lowercased() == "epub" {
                model.openEPUBFile(at: url)
            }
            model.openFiles(importable.filter { $0.pathExtension.lowercased() != "epub" },
                            importing: false)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
    }

    private func row(_ entry: IndexEntry) -> some View {
        DocumentRow(entry: entry)
            .tag(entry.id)
            .contextMenu {
                Menu("File") {
                    FileUnderMenuItems(doc: entry.doc)
                }
                Divider()
                DocumentRowMenu(entry: entry)
            }
    }
}

/// The letters ordered strictly by date under month headers, the newest
/// on top.
struct TimelineListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: model.listSelection) {
                ForEach(model.timelineGroups, id: \.label) { group in
                    Section(group.label) {
                        // No explicit .id() here: it would defeat the
                        // row's .tag and clicks would stop selecting.
                        // scrollTo finds rows by their ForEach identity.
                        ForEach(group.entries) { entry in
                            DocumentRow(entry: entry, showsTime: true)
                                .tag(entry.id)
                                .contextMenu {
                                    DocumentRowMenu(entry: entry)
                                }
                        }
                    }
                }
            }
            // A document footer's Timeline menu arrives here: scroll to
            // the document, which opening has already selected.
            .task(id: model.timelineRevealID) {
                guard let id = model.timelineRevealID else { return }
                model.timelineRevealID = nil
                withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// The filing menu's contents: New… asks for a folder name, then the
/// folders in order — Archived last, the one folder that hides its
/// documents from the Timeline and the other lists. A filed document
/// shows its folder checked, and can be unfiled.
struct FileUnderMenuItems: View {
    @Environment(AppModel.self) private var model
    let doc: LiquidDoc

    var body: some View {
        Button("New…") { model.fileInNewFolder(doc) }
        Divider()
        ForEach(model.filingFolders, id: \.self) { folder in
            Button {
                model.fileDocument(doc, under: folder)
            } label: {
                if model.folder(for: doc) == folder {
                    Label(folder, systemImage: "checkmark")
                } else {
                    Text(folder)
                }
            }
        }
        if model.folder(for: doc) != nil {
            Divider()
            Button("Unfile") { model.unfile(doc) }
        }
    }
}

/// The when and the where at the end of a document being read. Each is
/// a door on ctrl-click: the place opens the Locations view on that
/// place; the date opens the Timeline on this document.
struct DocumentFooter: View {
    @Environment(AppModel.self) private var model
    let doc: LiquidDoc

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let location = doc.location {
                Text(location)
                    .contextMenu {
                        Button("Location") { model.openLocations(highlighting: location) }
                    }
            }
            Text(doc.date?.displayText ?? doc.created.formatted(date: .abbreviated, time: .shortened))
                .contextMenu {
                    Button("Timeline") { model.openTimeline(revealing: doc) }
                }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.top, 20)
    }
}

/// The one right-click answer for a library document row, shared by every
/// list that shows them — and it is the app-wide document menu, so an
/// action added in ContextActions.swift appears on every row at once.
struct DocumentRowMenu: View {
    let entry: IndexEntry

    var body: some View {
        ContextActionItems(target: .document(entry.doc))
    }
}

struct DocumentRow: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppSettings.listTitleFontKey) private var listTitleFamily = ""
    let entry: IndexEntry
    var showsTime = false

    private var isRetracted: Bool {
        model.index.retractedIDs.contains(entry.id)
    }

    /// Addressed for the reader's attention: a small person marks it.
    private var isForMyAttention: Bool {
        entry.doc.attention.contains { model.authorIdentity.matches(author: $0) }
    }

    /// Unread reads bold, mail-style, until the reader moves on from it.
    private var isUnread: Bool {
        model.isUnread(entry.doc)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                if isForMyAttention {
                    Image(systemName: "person.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("For your attention")
                }
                Text(entry.doc.title)
                    .font(listTitleFamily.isEmpty ? .body : Font.custom(listTitleFamily, size: 13))
                    .fontWeight(isUnread ? .bold : .medium)
                    .lineLimit(1)
                if isRetracted {
                    Image(systemName: "exclamationmark.octagon")
                        .foregroundStyle(.red)
                        .help("Retracted by its author")
                }
                if entry.doc.isSidecar {
                    Image(systemName: "doc.richtext")
                        .foregroundStyle(.secondary)
                        .help("Wraps an external file")
                }
                if entry.hasDuplicate {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .help("Multiple files claim this document ID; showing the most recently modified one.")
                }
            }
            Text("\(entry.doc.displayAuthor) · \(dateText)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
        .opacity(isRetracted ? 0.55 : 1)
        .accessibilityLabel({
            var parts = [entry.doc.title]
            if !entry.doc.displayAuthor.isEmpty { parts.append("by \(entry.doc.displayAuthor)") }
            parts.append(dateText)
            if isUnread { parts.append("unread") }
            if isRetracted { parts.append("retracted") }
            return parts.joined(separator: ", ")
        }())
        .accessibilityHint("Double-tap to open")
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private var dateText: String {
        if let date = entry.doc.date { return date.displayText }
        return showsTime
            ? entry.doc.created.formatted(date: .abbreviated, time: .shortened)
            : entry.doc.created.formatted(date: .abbreviated, time: .omitted)
    }
}

struct UnreadableFilesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.index.unreadableFiles.isEmpty {
            Section("Unreadable Files") {
                ForEach(model.index.unreadableFiles) { file in
                    Label(file.fileURL.lastPathComponent, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.tertiary)
                        .help(file.reason)
                }
            }
        }
    }
}

extension AppModel {
    /// List selection mirrors the current destination; selecting a row
    /// navigates through the same history as link following.
    var listSelection: Binding<String?> {
        Binding(
            get: { self.current?.doc.id },
            set: { id in
                guard let id, id != self.current?.doc.id else { return }
                if let entry = self.index.byID[id] {
                    self.open(entry.doc)
                } else if let published = self.drafts.published.first(where: { $0.id == id }) {
                    // Dialog's timeline carries the user's own published
                    // copies too; they read like any document.
                    self.open(published)
                } else if let record = self.epubRecords.first(where: { $0.id == id }) {
                    // An opened EPUB listed in the inbox reopens its
                    // rendered page rather than the native reader.
                    self.openStoredEPUB(record)
                }
            }
        )
    }
}

// MARK: - Hypermedia

/// The network's documents — fetched from the hypermedia server and
/// filed as drafts with their origin — newest first, or the pinned
/// alone. Pin from a row's context menu; the choice rides the same
/// standing as the EPUB pile, so every device agrees.
struct HypermediaDocsListView: View {
    @Environment(AppModel.self) private var model
    let pinnedOnly: Bool

    var body: some View {
        let docs = model.hypermediaDocs.filter {
            !pinnedOnly || model.epubTopOfPile.contains($0.id)
        }
        List {
            ForEach(docs, id: \.id) { doc in
                Button {
                    model.open(doc)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if model.epubTopOfPile.contains(doc.id) {
                            Image(systemName: "pin.fill")
                                .font(.caption)
                                .foregroundStyle(EmberIconLabelStyle.ember)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(doc.title).lineLimit(2)
                            Text("\(doc.displayAuthor) \u{00B7} \(doc.listedDateText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Toggle("Pin", systemImage: "pin", isOn: Binding(
                        get: { model.epubTopOfPile.contains(doc.id) },
                        set: { _ in model.toggleTopOfPile(id: doc.id) }))
                }
                .listRowSeparator(.hidden)
            }
        }
        .overlay {
            if docs.isEmpty {
                ContentUnavailableView {
                    Label(pinnedOnly ? "Nothing Pinned" : "Nothing Fetched Yet",
                          systemImage: pinnedOnly ? "pin" : "network")
                } description: {
                    Text(pinnedOnly
                         ? "Pin a document from the Timeline's context menu."
                         : "Fetch a document by URL in Settings \u{25B8} Hypermedia — it joins this timeline.")
                }
            }
        }
    }
}

/// Pinned, with the same two faces a journal has: its list, and a Map of
/// the pinned books. Each card stands where it stands in its own journal's
/// Map — one place per book, shared with the iPad and the headset — so
/// moving it here moves it there too.
struct PinnedFacesView: View {
    @Environment(AppModel.self) private var model
    /// The full-screen peek's narrow column: the list, with the tabs.
    var listOnly = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            // The Map fills the room alone; its way back rides on the map.
            if listOnly || model.venueViewMode != .map {
                Picker("View", selection: $model.venueViewMode) {
                    ForEach(VenueViewMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            if listOnly || model.venueViewMode != .map {
                EPUBLibraryListView(mode: .topOfPile)
            } else {
                pinnedMap
            }
        }
    }

    private var pinnedMap: some View {
        let pinned = model.epubRecords(inFolder: nil).filter { model.isTopOfPile($0) }
        let items = pinned.map { record -> ProceedingsMapView.Item in
            let extraction = model.documentExtractions[record.id]
            let titleTopics = model.publicationAnalyses[record.venue ?? ""]?.paperTopics[record.id] ?? []
            let standing = model.seriesStanding(forAuthors: record.author)
            return .init(
                id: record.id, key: record.folder, title: record.title,
                author: record.author, isPinned: true, isSetAside: false,
                topics: (extraction?.concepts ?? []) + (extraction?.keywords ?? []) + titleTopics,
                people: extraction?.people ?? [],
                entities: (extraction?.technologies ?? []) + (extraction?.places ?? []),
                seriesName: standing?.name,
                seriesCount: standing?.count ?? 0)
        }
        return ProceedingsMapView(
            items: items,
            folder: model.index.folderURL,
            // Saved views and topic names for this map keep their own shelf.
            venue: "Pinned",
            open: { id in
                model.venueViewMode = .documents
                model.openEPUB(address: id, fragment: nil)
            },
            togglePin: { model.toggleTopOfPile(id: $0) },
            toggleSetAside: { id in
                guard let record = pinned.first(where: { $0.id == id }) else { return }
                model.setAside(record)
            },
            back: { model.venueViewMode = .documents },
            tick: { model.adoptStanding() })
    }
}

