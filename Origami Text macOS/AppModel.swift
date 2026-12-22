import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CryptoKit

/// Library views are exchangeable modules: see LibraryViewModule.swift for
/// the recipe. They appear here as `.view(id)`.
enum SidebarItem: Hashable {
    // Received
    case inbox
    case filedReceived
    // Dialog
    case timeline
    case transcripts
    case extracts
    case filed
    // Outgoing
    case drafts
    case published
    case filedOutgoing
    // Notes
    case notes
    case noteLocations
    case notePeople
    case filedNotes
    // Transcripts
    case transcriptDrafts
    case transcriptsPublished
    case transcriptExtracts
    // Books
    case bookDrafts
    case booksPublished
    case filedBooks
    /// Every new arrival — EPUBs and PDFs alike — above the EPUB
    /// section; the Mac app opens onto it (22 Dec 2026).
    case allInbox
    // Library: opened EPUBs — all, ways through them, or by folder
    case epubsAll
    case epubsInbox
    case myEPUBs
    case epubsTimeline
    case epubsAlphabetical
    case epubJournals
    case epubPublication(String)
    case epubPublicationAuthor(String, String)   // venue, author
    case epubPublicationTopic(String, String)    // venue, topic
    case epubsTopOfPile
    case epubsSetAside
    case epubFolder(String)
    // PDFs as a place of the library (11 Dec 2026, PDFLibrary.swift):
    // their Inbox, Pinned, Authors, Journals and everything.
    case pdfsInbox
    case pdfsPinned
    case pdfsAuthors
    case pdfAuthor(String)
    case pdfsVenues
    case pdfVenue(String)
    case pdfsAll
    case pdfsSetAside
    case acquisitions
    /// The master list of every work the library cites.
    case citedWorks
    /// Every book the reader has, in any form: in print, Apple Books,
    /// Kindle, an open copy, the library's own EPUB.
    case books
    /// The meeting series, and the correspondences, as Proceedings lists
    /// its journals.
    case meetings
    case letters
    // Hypermedia: the followed spaces, each its own list, and the ways
    // through everything read from them.
    case hypermediaSpace(String)
    case hypermediaTimeline
    case hypermediaPinned
    // Views: ways into the opened EPUBs by who and what they hold.
    // Authors is automatic (the authors of record); People and Concepts
    // are user-curated buckets, added the way folders are.
    case authors
    case epubAuthor(String)
    case annotations
    case people
    case person(String)
    case concepts
    case concept(String)
    /// The Defined Concepts library shared with Author: a folder of
    /// plain JSON files (ConceptLibrary.swift).
    case conceptLibrary
    /// The full library-wide Concept Space: all AI-extracted concepts
    /// merged by name, with co-occurrence relationships and source docs.
    case conceptSpace
    /// The Time Flows: the data lines standing along the headset's
    /// corridor, curated here for easy access there.
    case timeFlows
    /// The floor timelines: the histories lying under the corridor —
    /// the built-in Wikidata themes and the user's own.
    case timelines
    // Reachable by code, not from the sidebar: Everything as a reading
    // context, and the drafts shelf.
    case allDocuments
    case archived
    case view(String)
}

enum ListSortOrder: String, CaseIterable, Identifiable {
    case byDate = "Date"
    case byTitle = "Title"
    var id: String { rawValue }
}

/// The 2D position of a citation anchor ([1], [2]…) in the reader's WebView,
/// normalized to the full document's scrollable dimensions. Shared by the
/// macOS reader (which populates it) and the visionOS hallway (which draws
/// lines from each anchor to its card in the cited-works wall).
struct InlineCitationAnchor: Sendable {
    /// `data-citation-id`, `data-citation-key`, or the href fragment — the
    /// key used to match this anchor to a hallway EPUBMapItem.
    let citationID: String
    /// `data-origami-ref` from the link, empty for external citations.
    let origamiRef: String
    /// The bare href fragment (e.g. "fn1", "ref-smith99").
    let hrefTarget: String
    /// X centre of the anchor, normalized to the full document width (0–1).
    let normalizedX: Double
    /// Y centre of the anchor, normalized to the full document height (0–1).
    let normalizedY: Double
    /// Whether the anchor falls inside the WebView's current visible viewport.
    let inView: Bool
}

/// App-wide state: the index, navigation history, folder access, and the
/// single `follow` entry point that all link navigation routes through.
@MainActor @Observable
final class AppModel {
    let index = LibraryIndex()
    /// The library's gazetteer — the Places view's memory of every
    /// distinct place a document has carried, geocoded by name once and
    /// remembered. (Knowledge Space's; travels with the view modules.)
    let places = PlaceDirectory()

    // MARK: - Navigation and history

    struct Destination: Hashable {
        let doc: LiquidDoc
        let fragment: String?
    }

    /// Asks the detail view to scroll to and flash-highlight a paragraph —
    /// and, when the link is span-scoped, the exact words within it.
    struct FragmentRequest: Equatable {
        let docID: String
        let paragraphID: String
        var span: String? = nil
        let token: UUID
    }

    // The Mac app opens onto the Inbox — every new arrival, EPUB or
    // PDF, newest first (22 Dec 2026); elsewhere onto the Timeline.
    var sidebarSelection: SidebarItem? = { () -> SidebarItem? in
        #if os(macOS)
        return .allInbox
        #else
        return .epubsTimeline
        #endif
    }() {
        didSet {
            if oldValue != sidebarSelection {
                previousSidebarSelection = oldValue
                // Another place brings its list back.
                paperListFolded = false
                sidebarSelectionChangedAt = .now
            }
        }
    }
    /// The cited work chosen in References — its key in the master list.
    var selectedCitedWorkKey: String?

    /// Books: the entries and the shelf-photo spines still unsure, as the
    /// books file holds them (BookShelf.swift; the logic is in BooksModel).
    var booksState: BooksFile.State = BooksFile.read(from: BooksFile.localFolder) ?? .init()
    /// The book (or unsure spine, "unsure:<id>") chosen in Books.
    var selectedBookID: String?
    /// What a shelf-photo pass is doing, while it runs.
    var booksStatus: String?

    /// The paper list folded away — a click on the place already chosen
    /// (Inbox, Pinned…) gives the reading the list's width; the same
    /// click brings it back.
    var paperListFolded = false
    /// When the chosen place last changed, so the click that chose it is
    /// never read as the click that folds it.
    @ObservationIgnored var sidebarSelectionChangedAt = Date.distantPast
    /// The journal or proceedings in focus, when one is: the sidebar then
    /// shows only that venue's own section.
    var venueInFocus: String? {
        switch sidebarSelection {
        case .epubPublication(let name): name
        case .epubPublicationAuthor(let venue, _): venue
        case .epubPublicationTopic(let venue, _): venue
        default: nil
        }
    }

    /// Back from a venue's focus to the whole sidebar — the title's click
    /// and Esc. Lands on the venues shelf, the place the venue was chosen
    /// from. False when no venue was in focus.
    @discardableResult
    func leaveVenueFocus() -> Bool {
        guard venueInFocus != nil else { return false }
        venueViewMode = .documents
        sidebarSelection = .epubJournals
        return true
    }

    /// The selection before the current one — where ⌘W returns to when
    /// it closes a just-opened editor instead of the window.
    private var previousSidebarSelection: SidebarItem?
    /// Which Settings tab is showing — settable, so the sidebar's Edit
    /// can open Settings straight onto View Modules.
    var settingsTab: SettingsTab = .author
    private(set) var history: [Destination] = []
    private(set) var historyPosition = -1

    var current: Destination? {
        history.indices.contains(historyPosition) ? history[historyPosition] : nil
    }
    /// The showing document's id — Knowledge Space's name for it, read
    /// by the travelling view modules (the spherical weave's lit node).
    var selectedDocID: String? { current?.doc.id }
    var canGoBack: Bool { historyPosition > 0 }
    var canGoForward: Bool { !history.isEmpty && historyPosition < history.count - 1 }

    var fragmentRequest: FragmentRequest?
    private(set) var transientNote: String?
    private var noteToken = UUID()

    // MARK: - UI state

    var showLinksInspector = false
    var showXRExport = false
    /// File ▸ Browse Catalogues… (OPDS).
    var showOPDS = false
    /// Two books side by side (SideBySideView).
    var sideBySide: SideBySideRequest?
    /// The EPUB a person has chosen to render into a publisher's format,
    /// waiting on the choice of which format (§Appendix C of the
    /// profile). Set by `importEPUBToFormat()`, cleared when the sheet
    /// closes.
    var formatConversion: FormatConversion?

    /// Where Have I Read This? — the phrase finder over one's own
    /// reading (ReadingSearch.swift). One search at a time, so the
    /// panel and the Services entry answer the same question.
    let readingSearch = ReadingSearch()

    /// A phrase lifted from another app — the Services entry, or the
    /// menu with something on the clipboard. The window is opened by
    /// whoever calls this; the search starts at once so the answer is
    /// waiting by the time it appears.
    func findInMyReading(_ phrase: String) {
        readingSearch.run(phrase, in: self)
    }
    /// The EPUB currently open in the faithful WebView reader, if any. When
    /// set, the detail pane renders it; navigating anywhere else clears it.
    var openEPUB: OpenEPUB?
    /// The inline citation anchors ([1], [2]…) the faithful reader found on
    /// the current page, updated on load and after every scroll. Empty when no
    /// book is open or the page has no recognised citation links.
    var openDocCitationAnchors: [InlineCitationAnchor] = []
    /// Spine results keyed by folder name — reading container.xml + OPF on
    /// every tap is the main source of selection lag, so we cache on first open.
    private var spineCache: [String: OrigamiEPUBImporter.BookSpine] = [:]
    /// The reader's most recent text selection, reported by the Step 0
    /// bridge. The seam for select-and-act and reading-as-making.
    var lastEPUBSelection: String?
    /// A blank contact record being created via File → New Author.
    var newAuthor: Person?
    var searchText = ""
    var sortOrder: ListSortOrder = .byDate
    var showSuperseded = false
    /// Hides the sidebar and document list, leaving only the detail area.
    var isListHidden = false
    private(set) var isFullScreen = false
    private var inspectorWasShown = false

    func toggleListColumn() {
        isListHidden.toggle()
    }

    /// Stored by MainWindowConnector so the AppDelegate can open the main
    /// window from its NSEvent monitor (which can't access SwiftUI environment).
    var openMainWindow: (() -> Void)?
    /// The same trick for the phrase finder, so a Service — which
    /// arrives in the AppDelegate, outside any SwiftUI environment —
    /// can bring its window up.
    var openReadingSearchWindow: (() -> Void)?

    func opensReadingSearchWindow() {
        openReadingSearchWindow?()
    }
    /// When the model came up — a quick view reads this to tell a library
    /// window the reader had open from one the launch itself created.
    private let launchedAt = Date()
    /// Weak reference to the main window's NSWindow, set by MainNSWindowCapture
    /// in OrigamiTextMacApp. Becomes nil automatically when the window is closed.
    weak var mainNSWindow: NSWindow?

    /// While a reader's Map is up it owns the keyboard, the scroll wheel
    /// and the pinch — Space, Tab, Z, G, the arrows and Esc mean the Map's
    /// things there, not the reading's (ReaderMapView). The reading's own
    /// key monitors stand down while this is set.
    @ObservationIgnored var isReaderMapShown = false

    /// The escape hatch when every column is hidden: restore the full
    /// library layout (and leave full screen if needed).
    func showLibrary() {
        isListHidden = false
        sidebarSelection = .allDocuments
        if let window = NSApp.keyWindow, window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
    }

    /// Cmd-L / Cmd-0 / dock-icon click: restore the library layout and bring
    /// the main window to front — or open a fresh one if it was closed.
    func showLibraryOrOpenWindow() {
        endLaunchFoldWatch()   // a deliberate ask outranks the launch fold
        isListHidden = false
        sidebarSelection = .allDocuments
        bringLibraryWindowForward()
    }

    /// Brings the library window to front — or opens a fresh one if it
    /// was closed — leaving the library's layout as it is. The library's
    /// sheets (Import to Format, catalogues) are attached to that window;
    /// after a book opened from Finder it is often closed, and a sheet
    /// asked for then has nowhere to appear.
    func bringLibraryWindowForward() {
        endLaunchFoldWatch()
        // Prefer the directly-tracked window (stays valid through title changes
        // and is nil only when the window has actually been closed). A
        // library the launch fold ordered out is still this window: it
        // comes back itself. Opening a fresh one instead had the dedupe in
        // captureMainWindow close the newcomer at once — Import to Library
        // and ⌘L showed the library for an instant and lost it.
        if let main = mainNSWindow {
            if main.styleMask.contains(.fullScreen) { main.toggleFullScreen(nil) }
            if main.isMiniaturized { main.deminiaturize(nil) }
            main.alphaValue = 1
            main.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        // Fallback: scan all windows in case the capture ran late.
        // A titled, non-utility window with full-screen capability is the main
        // window (TabBarRemover sets .fullScreenPrimary; other windows don't).
        if let main = NSApp.windows.first(where: {
            ($0.isVisible || $0.isMiniaturized)
            && $0.styleMask.contains(.titled)
            && !$0.styleMask.contains(.utilityWindow)
            && ($0.collectionBehavior.contains(.fullScreenPrimary)
                || $0.title == "Reader")
        }) {
            mainNSWindow = main
            if main.styleMask.contains(.fullScreen) { main.toggleFullScreen(nil) }
            if main.isMiniaturized { main.deminiaturize(nil) }
            main.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        // Window is fully closed — ask SwiftUI to open a new one.
        openMainWindow?()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The book whose opening last reset the reader mode to the faithful
    /// pages — EPUBReaderScreen consults it so the reset happens once per
    /// book, not on every recreation (the full-screen swap recreates the
    /// screen for the SAME book, and Horizontal must survive it).
    var readerModeResetBookID: String?

    /// Full screen is a focus mode: only the writing/reading area shows.
    /// The swap runs without animation: it replaces whole split views —
    /// sidebars full of platform-hosted Lists — and any transition over
    /// those during the full-screen flush is the macOS 27 layout crash.
    func enterFullScreenLayout() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isFullScreen = true
            inspectorWasShown = showLinksInspector
            showLinksInspector = false
        }
    }

    func exitFullScreenLayout() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isFullScreen = false
            showLinksInspector = inspectorWasShown
        }
    }

    // MARK: - Opening and following

    func open(_ doc: LiquidDoc, fragment: String? = nil, span: String? = nil) {
        openEPUB = nil   // opening a library document leaves the EPUB reader
        // Reading marks read — but only once the reader moves on.
        // Marking at once would drop the letter out of Unread (and its
        // bolding everywhere) while it is still being read.
        commitPendingRead(except: doc)
        if isUnread(doc) { pendingRead = doc }
        if current?.doc.id != doc.id {
            parallelDoc = nil   // navigation leaves parallel reading
            history = Array(history.prefix(historyPosition + 1))
            history.append(Destination(doc: doc, fragment: fragment))
            historyPosition = history.count - 1
        }
        deliverFragment(fragment, span: span, in: doc)
    }

    // MARK: - Read state (InBox and Attention)

    /// Documents the reader has opened, by id. The complement is "unread";
    /// the user's own documents are never unread. Persisted across launches.
    private(set) var readDocumentIDs: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "readDocumentIDs") ?? [])

    func isUnread(_ doc: LiquidDoc) -> Bool {
        !authorIdentity.matches(author: doc.author) && !readDocumentIDs.contains(doc.id)
    }

    /// The letter being read but not yet marked so: the marking waits
    /// until another document takes the reading pane, so an unread
    /// letter does not vanish from the Unread list under the reader's
    /// eyes. (Quitting mid-read leaves it unread — the conservative
    /// answer.)
    private var pendingRead: LiquidDoc?

    private func commitPendingRead(except doc: LiquidDoc?) {
        guard let pending = pendingRead, pending.id != doc?.id else { return }
        pendingRead = nil
        markRead(pending)
    }

    func markRead(_ doc: LiquidDoc) {
        guard !authorIdentity.matches(author: doc.author),
              readDocumentIDs.insert(doc.id).inserted else { return }
        persistReadIDs()
    }

    /// The reader's "put it back": the letter stays unread until it is
    /// opened again.
    func markUnread(_ doc: LiquidDoc) {
        // Unread by request must survive leaving the letter — cancel
        // any waiting mark.
        if pendingRead?.id == doc.id { pendingRead = nil }
        guard readDocumentIDs.remove(doc.id) != nil else { return }
        persistReadIDs()
    }

    private func persistReadIDs() {
        UserDefaults.standard.set(Array(readDocumentIDs), forKey: "readDocumentIDs")
    }

    // MARK: - Filing

    /// The one folder with special meaning: a document filed here leaves
    /// the Timeline and the library's other lists. Every other folder is
    /// just a place — its documents stay visible everywhere.
    static let archivedFolderName = "Archived"

    /// Where documents are filed: id → folder name. Filing is a private
    /// judgement, persisted like read state — the files themselves never
    /// move, the community folder being shared.
    private(set) var filedFolders: [String: String] =
        UserDefaults.standard.dictionary(forKey: "filedFolders") as? [String: String] ?? [:]

    /// The folders offered for filing, user-extendable through New…;
    /// Archived stays last.
    private(set) var filingFolders: [String] =
        UserDefaults.standard.stringArray(forKey: "filingFolders")
            ?? ["Work", "Personal", "Archived"]

    func folder(for doc: LiquidDoc) -> String? {
        filedFolders[doc.id]
    }

    func isArchived(_ doc: LiquidDoc) -> Bool {
        filedFolders[doc.id] == Self.archivedFolderName
    }

    func fileDocument(_ doc: LiquidDoc, under folder: String) {
        filedFolders[doc.id] = folder
        persistFiling()
    }

    func unfile(_ doc: LiquidDoc) {
        guard filedFolders.removeValue(forKey: doc.id) != nil else { return }
        persistFiling()
    }

    /// A new folder joins just above Archived, which keeps the last word.
    func addFilingFolder(_ name: String) {
        guard !filingFolders.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame })
        else { return }
        let index = filingFolders.firstIndex(of: Self.archivedFolderName) ?? filingFolders.endIndex
        filingFolders.insert(name, at: index)
        UserDefaults.standard.set(filingFolders, forKey: "filingFolders")
    }

    /// Asks for a new folder's name and files the document there.
    func fileInNewFolder(_ doc: LiquidDoc) {
        let alert = NSAlert()
        alert.messageText = "New Folder"
        alert.informativeText = "Name the folder to file “\(doc.title)” under."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "File")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        addFilingFolder(name)
        // Filing under the offered spelling, when the name already
        // existed in another case.
        let folder = filingFolders.first { $0.caseInsensitiveCompare(name) == .orderedSame } ?? name
        fileDocument(doc, under: folder)
    }

    private func persistFiling() {
        UserDefaults.standard.set(filedFolders, forKey: "filedFolders")
    }

    // MARK: - Views on show

    /// Sidebar views switched off in Edit Views, by module id. The
    /// module stays installed — it just leaves the sidebar.
    /// A fresh install ships quiet: with no choice recorded, only the
    /// registry's defaultShownIDs stand — the solid views the sidebar
    /// does not already cover. Edit Views brings on the rest.
    private(set) var hiddenViewIDs: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "hiddenViewIDs")
            ?? LibraryViewRegistry.modules.map(\.id)
                .filter { !LibraryViewRegistry.defaultShownIDs.contains($0) })

    func isViewHidden(_ id: String) -> Bool {
        hiddenViewIDs.contains(id)
    }

    func setView(_ id: String, hidden: Bool) {
        if hidden {
            hiddenViewIDs.insert(id)
            // The view being read leaves the sidebar: land somewhere real.
            if sidebarSelection == .view(id) { sidebarSelection = .epubsTimeline }
        } else {
            hiddenViewIDs.remove(id)
        }
        UserDefaults.standard.set(Array(hiddenViewIDs), forKey: "hiddenViewIDs")
    }

    /// A section's sidebar places, minus the views switched off.
    func shownPlaces(of places: [SidebarPlace]) -> [SidebarPlace] {
        places.filter { place in
            if case .view(let id) = place.item { return !isViewHidden(id) }
            return true
        }
    }

    /// What "Show in <View>" handed over: the selected words for a
    /// view about text snippets, or the document for a view about
    /// documents as nodes. The named view takes it once and it is gone.
    /// (Kept identical to Knowledge Space's, so view modules travel.)
    struct ShowInPayload {
        let viewID: String
        let text: String?
        let docID: String
    }
    private(set) var showInPayload: ShowInPayload?

    /// Show in <view>: navigates there carrying the selection or the
    /// document, per the view's declared appetite.
    func showIn(viewID: String, selectedText: String?, docID: String) {
        let module = LibraryViewRegistry.module(id: viewID)
        let text = module?.showInAppetite == .text ? selectedText : nil
        showInPayload = ShowInPayload(viewID: viewID, text: text, docID: docID)
        sidebarSelection = .view(viewID)
    }

    /// A view's one-time pickup of what Show in brought it.
    func takeShowInPayload(for viewID: String) -> ShowInPayload? {
        guard let payload = showInPayload, payload.viewID == viewID else { return nil }
        showInPayload = nil
        return payload
    }

    /// The citation a "View as Tree" request is about. Consumed by the
    /// Citation Tree view; persists across sheet dismissal so the tree
    /// renders once the sheet is gone.
    struct CitationTreeTarget {
        var title: String
        var author: String
        var year: Int?
        var doi: String?
        var graphKey: String
    }
    private(set) var citationTreeTarget: CitationTreeTarget?

    func showCitationTree(title: String, author: String, year: Int?, doi: String?) {
        citationTreeTarget = CitationTreeTarget(
            title: title,
            author: author,
            year: year,
            doi: doi,
            graphKey: CitationGraph.key(title: title, author: author))
        sidebarSelection = .view("citation-tree")
    }

    /// The distinct names credited as authors in the library — the
    /// spherical weave's rim, the person form's suggestions.
    var libraryAuthorNames: [String] {
        var seen = Set<String>()
        var names: [String] = []
        for entry in index.timeline {
            let name = entry.doc.author.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { continue }
            names.append(name)
        }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// One-time migration: the old archived id sets become filings
    /// under Archived.
    private func migrateArchivedIDs() {
        let defaults = UserDefaults.standard
        var changed = false
        for key in ["archivedLetterIDs", "archivedNoteIDs"] {
            guard let ids = defaults.stringArray(forKey: key) else { continue }
            for id in ids where filedFolders[id] == nil {
                filedFolders[id] = Self.archivedFolderName
                changed = true
            }
            defaults.removeObject(forKey: key)
        }
        if changed { persistFiling() }
    }

    /// Received ▸ Inbox: everything from someone else — the unread
    /// first, then only the twenty most recently read; older read
    /// documents fall away here (Dialog's timeline keeps them all).
    /// The bots' InBox scope reads the same list.
    var inboxEntries: [IndexEntry] {
        let others = filteredEntries.filter { !authorIdentity.matches(author: $0.doc.author) }
        let unread = others.filter { isUnread($0.doc) }
        let read = others.filter { !isUnread($0.doc) }.prefix(20)
        var result = Array(unread) + Array(read)
        // Opened EPUBs authored by someone else join the inbox, newest
        // first, without duplicating anything the index already holds. When
        // there are none from others, the inbox is empty.
        for entry in epubEntries
        where !isOwnAuthor(entry.doc.author)
            && !result.contains(where: { $0.id == entry.id }) {
            result.insert(entry, at: 0)
        }
        return result
    }

    /// Whether an author name is the user's own, tolerant of middle names
    /// and initials — "Frode Hegland" recognises "Frode Alexander Hegland"
    /// and vice versa, so a book the user wrote never lands in their inbox.
    private func isOwnAuthor(_ name: String) -> Bool {
        if authorIdentity.matches(author: name) { return true }
        func tokens(_ string: String) -> Set<String> {
            Set(string.lowercased().split { !$0.isLetter }.map(String.init))
        }
        let mine = tokens(authorName)
        let theirs = tokens(name)
        guard !mine.isEmpty, !theirs.isEmpty else { return false }
        return mine.isSubset(of: theirs) || theirs.isSubset(of: mine)
    }

    /// Bold on the sidebar's Inbox while anything unread waits.
    var hasUnreadInbox: Bool {
        inboxEntries.contains { isUnread($0.doc) }
    }

    /// Everything addressed for the user's attention, read or not.
    var attentionEntries: [IndexEntry] {
        filteredEntries.filter { entry in
            entry.doc.attention.contains { authorIdentity.matches(author: $0) }
        }
    }


    // MARK: - Parallel reading (transpointing windows)

    private(set) var parallelDoc: LiquidDoc?

    /// Documents connected to the current one, offered for parallel reading.
    var parallelCandidates: [IndexEntry] {
        guard let doc = current?.doc else { return [] }
        return ParallelReading.candidates(for: doc, byID: index.byID, backlinks: index.backlinks)
    }

    func enterParallel(with doc: LiquidDoc) {
        parallelDoc = doc
    }

    /// Opens a pair side by side directly (used by the Connections web).
    func openTranspointing(from: LiquidDoc, to: LiquidDoc) {
        open(from)
        enterParallel(with: to)
    }

    func exitParallel() {
        parallelDoc = nil
    }

    func follow(_ link: LiquidDoc.Link, from source: LiquidDoc) {
        follow(to: link.to, fragment: link.fragment, rel: link.rel, span: link.span)
    }

    func follow(to target: String, fragment: String?, rel: String?, span: String? = nil) {
        if let entry = resolve(target: target, rel: rel) {
            open(entry.doc, fragment: fragment, span: span)
            return
        }
        // The community folder is authoritative, but a source can live on
        // the user's own shelves — an extract lifted from a transcript
        // still in Drafts or Published. A published copy reads like any
        // document; a draft opens in its editor.
        if let published = drafts.published.first(where: { $0.id == target }) {
            sidebarSelection = .published
            open(published, fragment: fragment, span: span)
            return
        }
        if let draft = drafts.documents.first(where: { $0.id == target }) {
            sidebarSelection = .drafts
            editDraft(draft)
            return
        }
        // A person address ("f.hegla") opens that author's page.
        if LiquidAddress.isPersonAddress(target),
           let author = index.byID.values.map(\.doc.author)
               .first(where: { LiquidAddress.personPrefix(author: $0) == target }) {
            sidebarSelection = .view("authors")
            selectedAuthor = author
            return
        }
        // Citations to PDFs resolve against the PDF library folder; they
        // don't need to be in the community folder.
        if let pdf = readerPDFsByID[target] {
            openPDF(pdf)
            return
        }
        if readerLibraryURL == nil, !UserDefaults.standard.bool(forKey: Self.readerPromptedKey) {
            UserDefaults.standard.set(true, forKey: Self.readerPromptedKey)
            chooseReaderLibrary()
            if let pdf = readerPDFsByID[target] {
                openPDF(pdf)
                return
            }
        }
        NSSound.beep()
    }

    // MARK: - PDF library folder (cited PDFs live there, not in the community folder)
    //
    // Reader's own library folder until the two apps became one (10 Dec
    // 2026); the keys keep their old names so the folder already chosen
    // stays chosen.

    private static let readerBookmarkKey = "readerLibraryBookmark"
    private static let readerPromptedKey = "readerLibraryPrompted"
    private(set) var readerLibraryURL: URL?
    private var readerPDFsByID: [String: URL] = [:]
    private var readerScopedURL: URL?

    func restoreReaderLibrary() {
        guard readerLibraryURL == nil,
              let data = UserDefaults.standard.data(forKey: Self.readerBookmarkKey) else { return }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope],
                                 relativeTo: nil, bookmarkDataIsStale: &isStale),
              url.startAccessingSecurityScopedResource() else { return }
        readerScopedURL = url
        readerLibraryURL = url
        rescanReaderLibrary()
        PDFLibrary.shared.setFolder(url)
    }

    func chooseReaderLibrary() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose the folder that holds your PDFs, so citations to them can resolve there."
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Read-write (11 Dec 2026): metadata found online for a PDF can be
        // kept in the `.reader.json` beside it, as the old library kept it.
        if let data = (try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: nil, relativeTo: nil)) {
            UserDefaults.standard.set(data, forKey: Self.readerBookmarkKey)
        }
        readerScopedURL?.stopAccessingSecurityScopedResource()
        _ = url.startAccessingSecurityScopedResource()
        readerScopedURL = url
        readerLibraryURL = url
        rescanReaderLibrary()
        PDFLibrary.shared.setFolder(url)
        showNote("PDF library folder: \(readerPDFsByID.count) identified PDFs")
    }

    func rescanReaderLibrary() {
        guard let readerLibraryURL else { return }
        readerPDFsByID = Self.scanReaderLibrary(at: readerLibraryURL)
    }

    /// Opens a PDF for reading, here, in a window of its own — at a page
    /// when one is given. It used to be handed to the separate Reader app;
    /// Reader is this app now (10 Dec 2026).
    func openPDF(_ url: URL, page: Int? = nil) {
        guard PDFOpening.open(url, page: page) else {
            NSSound.beep()
            showNote("Reader could not reach \u{201C}\(url.lastPathComponent)\u{201D} to open it.")
            return
        }
    }

    /// Convert to Draft… from a PDF window: the PDF's words imported as a
    /// draft to edit — what opening a PDF did before PDFs were read here.
    func convertPDFToDraft(at url: URL) {
        mainNSWindow?.makeKeyAndOrderFront(nil)
        importFile(at: url)
    }

    /// Copy to Cite from a PDF: the app's citation clipboard, as a book's
    /// Copy to Cite fills it — Author pastes a live citation. The PDF is
    /// named by its DOI when it prints one, else by the hash of its bytes,
    /// and that name opens it here again from the recent PDFs.
    func copyPDFCitation(_ request: PDFCitationRequest) {
        let work = request.work
        let quoted = request.quotedText ?? ""
        var bibtex = work.bibtex
        if bibtex == nil {
            var fields = ["title = {\(VisualMeta.bibtexEscaped(work.title))}"]
            if let author = work.author, !author.isEmpty {
                fields.append("author = {\(VisualMeta.bibtexEscaped(author))}")
            }
            if !work.year.isEmpty { fields.append("year = {\(work.year)}") }
            if let venue = work.venue, !venue.isEmpty {
                fields.append("journal = {\(VisualMeta.bibtexEscaped(venue))}")
            }
            if let doi = work.doi { fields.append("doi = {\(doi)}") }
            let key = (work.author?.split(separator: " ").last.map(String.init) ?? "pdf")
                .lowercased().filter(\.isLetter) + work.year
            bibtex = "@article{\(key.isEmpty ? "pdf" : key),\n  " + fields.joined(separator: ",\n  ") + "\n}"
        }
        let citation = OrigamiCitation(to: work.identity, fragment: nil, rel: "cites",
                                       quotedText: quoted.isEmpty ? work.title : quoted,
                                       author: work.author ?? "", year: work.year,
                                       bibtex: bibtex, documentTitle: work.title,
                                       documentFilename: work.fileURL.lastPathComponent,
                                       page: request.page.map(String.init))
        CitationClipboard.write(citation)
        showNote(quoted.isEmpty ? "Copied a citation to \u{201C}\(work.title)\u{201D}."
                                : "Copied the quote with its citation.")
    }

    /// Indexes the PDF library's PDFs by their derived library address. The identity
    /// key in each filename — "(Frode-Hegland-2026-07-11T09_32_52Z)" —
    /// yields author and creation time, which determine the address.
    private nonisolated static func scanReaderLibrary(at url: URL) -> [String: URL] {
        var result: [String: URL] = [:]
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return result }
        for case let fileURL as URL in enumerator where fileURL.pathExtension.lowercased() == "pdf" {
            let name = fileURL.deletingPathExtension().lastPathComponent
            guard let id = LiquidDoc.identityKeyID(inFileName: name) else { continue }
            result[id] = fileURL
        }
        return result
    }

    /// Revision links deliberately point at the historical version;
    /// everything else is mapped forward through the revision chain.
    func resolve(target: String, rel: String?) -> IndexEntry? {
        let resolvedID = (rel == "revises") ? target : index.latestRevision(of: target)
        return index.byID[resolvedID]
    }

    private func deliverFragment(_ fragment: String?, span: String? = nil, in doc: LiquidDoc) {
        guard let fragment else { return }
        guard let body = doc.body else { return }   // fragments on sidecars are ignored in v1
        if body.contains(where: { $0.id == fragment }) {
            fragmentRequest = FragmentRequest(docID: doc.id, paragraphID: fragment,
                                              span: span, token: UUID())
        } else {
            showNote("Paragraph “\(fragment)” was not found in “\(doc.title)”.")
        }
    }

    /// Opens a document in the reading context (All Documents), used by
    /// insight views whose rows lead to a document.
    func openInLibrary(_ doc: LiquidDoc, fragment: String? = nil) {
        // A book of the shelf opens in its own reader, as the shelf's
        // views do — the views ported from Knowledge Space call this, and
        // the structured note reader is not where a book is read.
        if epubRecord(forAddress: doc.id) != nil {
            openEPUB(address: doc.id, fragment: fragment)
            return
        }
        sidebarSelection = .allDocuments
        open(doc, fragment: fragment)
    }

    /// The place the Locations view should scroll to and mark — set by
    /// a document footer's Location menu, cleared when the view closes.
    var highlightedLocation: String?

    /// Opens the Locations view on the named place.
    func openLocations(highlighting place: String) {
        highlightedLocation = place
        sidebarSelection = .view("location")
    }

    /// The document the Timeline should scroll to — set by a document
    /// footer's Timeline menu, consumed by the scroll.
    var timelineRevealID: String?

    /// Opens the Timeline scrolled to (and reading) this document.
    func openTimeline(revealing doc: LiquidDoc) {
        timelineRevealID = doc.id
        sidebarSelection = .timeline
        if index.byID[doc.id] != nil, current?.doc.id != doc.id {
            open(doc)
        }
    }

    /// The open book's own Back — after following a link inside it. Asked
    /// first by Go ▸ Back (⌘[); returns whether it went back.
    @ObservationIgnored var readerBackHandler: (() -> Bool)?

    func goBack() {
        if readerBackHandler?() == true { return }
        guard canGoBack else { return }
        historyPosition -= 1
        commitPendingRead(except: current?.doc)
    }

    func goForward() {
        guard canGoForward else { return }
        historyPosition += 1
        commitPendingRead(except: current?.doc)
    }

    // MARK: - External URLs and files

    /// Handles both `origamitext://open/<uuid>[#fragment]` and document file opens.
    func handleURL(_ url: URL) {
        if url.isFileURL {
            openFile(at: url)
            return
        }
        guard url.scheme?.lowercased() == "origamitext",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host?.lowercased() == "open"
        else { return }
        // A library book first: its address may be a DOI or URN, which
        // the Liquid id rules below would refuse.
        let raw = String(components.path.trimmingPrefix("/"))
        // The ?q= quote lands the reading when the paragraph's id is
        // gone, or was never written (3 Dec 2026).
        let quote = components.queryItems?.first { $0.name == "q" }?.value
        if epubRecord(forAddress: raw) != nil || raw == Self.userGuideID {
            openEPUB(address: raw, fragment: components.fragment, quote: quote)
            return
        }
        // A citation copied from a PDF names it by its DOI or its hash; a
        // PDF read here before opens again (10 Dec 2026).
        if let entry = PDFRecents.shared.entry(forIdentity: raw) {
            PDFOpening.open(PDFReaderTarget(entryID: entry.id))
            return
        }
        let id = LiquidAddress.canonical(raw)
        guard LiquidAddress.isValid(id) else { return }
        if resolve(target: id, rel: nil) == nil {
            showNote("That document is not in the community folder yet.")
        }
        follow(to: id, fragment: components.fragment, rel: nil)
    }

    func openFile(at url: URL) {
        // An EPUB opens in the faithful WebView reader, a PDF in a reading
        // window of its own; a LaTeX project (zip or bare .tex) or an ACM
        // Digital Library XML paper (BITS/JATS) becomes an EPUB first.
        // A plain folder imports as a batch; a JSON file is tried as a
        // reference dataset (§ReferenceDatasets.swift) unless it reads as
        // a CSL-JSON reference list. Every other kind the importer
        // understands (Word, Markdown, RTF…) goes through Import;
        // anything else is declined.
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
           isDirectory.boolValue,
           !Self.importableExtensions.contains(url.pathExtension.lowercased()) {
            // Not a document package (.liquid, .rtfd…) — a real folder.
            importFolder(at: url)
            return
        }
        switch url.pathExtension.lowercased() {
        case "pdf":
            // A PDF is read, in a window of its own with Reader's
            // interactions (10 Dec 2026) — no longer imported as a draft
            // on open. Convert to Draft… in its window, and File ▸
            // Import…, still bring its words in to edit.
            openPDF(url)
        case "epub":
            // Only a book of the community's (or the app's own store)
            // joins the shelf on a double-click; anything else — a Desktop
            // copy being checked, a downloaded book — opens to look at,
            // and joins only through Import.
            if epubJoinsLibraryOnOpen(url) {
                openEPUBFile(at: url)
            } else if Self.isAuthorLetter(at: url) {
                // A letter Author hands over (Send, with Origami Text as
                // the reader): into the Inbox, quietly — no window, no
                // focus taken.
                receiveLetter(at: url)
            } else {
                quickViewEPUB(at: url)
            }
        case "zip":
            // A zip of EPUBs is a whole conference; any other zip is a
            // LaTeX project — Import tells the two apart.
            importFile(at: url)
        case "tex":
            importTeXWithBibliography(at: url, companions: [])
        case "xml" where ReferenceFormats.isEndNoteXML(at: url):
            importConverted(at: url)
        case "xml":
            importBITS(at: url)
        case "html", "htm", "xhtml", "odt", "tgz", "tar", "gz", "bib", "ris", "enw":
            importConverted(at: url)
        case "gmi", "gemini":
            // A gemtext page double-clicked or dropped: the app declares
            // itself a viewer for the type, so it must read it rather
            // than decline it.
            importGemtext(at: url)
        case "json":
            if FormatSources.isCSLJSON(at: url) {
                importConverted(at: url)
            } else {
                queueReferenceDatasetImport(url)
            }
        case let ext where Self.importableExtensions.contains(ext):
            // Word, Markdown, RTF, Author: the kinds Import reads,
            // opened from Finder or dropped — imported, not declined.
            importFile(at: url)
        default:
            NSSound.beep()
            showNote("Reader opens EPUB and PDF files and imports LaTeX, ACM XML, Word, Markdown, Typst, AsciiDoc, reStructuredText, PDF, HTML, ODT, BibTeX, RIS, EndNote, CSL-JSON, and gemtext.")
        }
    }

    // MARK: - Overview's portraits and the People directory

    /// Overview and People keep one set of portraits. A person the
    /// directory knows (by name or alias) shows their People photo in
    /// Overview — never a Wikipedia namesake — and a picture chosen for
    /// them in Overview's Pictures window becomes their People photo.
    /// Wikipedia's own matches never overwrite a directory photo: a
    /// namesake's face on a colleague is the one mistake to avoid.
    private func connectOverviewPortraits() {
        let store = OverviewPictureStore.shared
        store.ownPicture = { [weak self] entity in
            guard entity.kind == .person, let self,
                  let person = self.people.person(named: entity.name) else { return nil }
            return self.portraits.original(for: person.localID)
                ?? self.portraits.portrait(for: person.localID)
        }
        store.onChosen = { [weak self] entity, image in
            guard entity.kind == .person, let self,
                  let person = self.people.person(named: entity.name) else { return }
            self.portraits.adoptPhoto(image, for: person.localID)
            NotificationCenter.default.post(name: OverviewPictureStore.changed, object: nil)
        }
    }

    // MARK: - Reference datasets (ReferenceDatasets.swift)

    /// Imported bibliographies — the actor owns them and answers citation
    /// queries; this mirror feeds the Settings pane.
    let referenceStore = ReferenceDatasetStore()

    /// The Hypermedia spaces the reader follows (Settings ▸ Hypermedia) and
    /// the documents read from them this session — see HypermediaSpaces.
    let hypermedia = HypermediaSpaces()
    var referenceDatasetSummaries: [ReferenceDatasetSummary] = []
    private var pendingReferenceDatasetURLs: [URL] = []

    func refreshReferenceDatasets() {
        Task { referenceDatasetSummaries = await referenceStore.summaries() }
    }

    /// The proceedings series' authors, ranked by how many papers across
    /// the imported dataset carried their name — spellings folded to one
    /// person each (see SeriesAuthorRank). The Map's Author Rank view
    /// and, later, other faces read this.
    private(set) var seriesAuthorsRanked: [SeriesAuthor] = []
    @ObservationIgnored private var seriesAuthorMatcher: SeriesAuthorMatcher?
    @ObservationIgnored private var seriesAuthorsLoading = false

    func loadSeriesAuthorsIfNeeded() {
        guard seriesAuthorsRanked.isEmpty, !seriesAuthorsLoading else { return }
        seriesAuthorsLoading = true
        Task {
            let result = await referenceStore.seriesAuthors()
            seriesAuthorMatcher = result.matcher
            seriesAuthorsRanked = result.ranked
            seriesAuthorsLoading = false
        }
    }

    /// The best-ranked series author on a record's joined byline — the
    /// person this paper stands under in the Author Rank view.
    func seriesStanding(forAuthors joined: String) -> (name: String, count: Int)? {
        guard let matcher = seriesAuthorMatcher else { return nil }
        var best: (name: String, count: Int)?
        for name in joined.components(separatedBy: ",") {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            guard let hit = matcher.match(trimmed) else { continue }
            if hit.count > (best?.count ?? 0) { best = hit }
        }
        return best
    }

    /// File ▸ Import Reference Dataset… — nodes alone, or nodes and
    /// edges together, in any order.
    func importReferenceDatasetPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.message = "Choose the dataset's JSON files — the nodes file alone, or nodes and edges together."
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        importReferenceDatasetFiles(panel.urls)
    }

    /// A drop of two JSON files reaches openFile(at:) one URL at a time;
    /// a moment's coalescing turns the pair back into a single import.
    private func queueReferenceDatasetImport(_ url: URL) {
        pendingReferenceDatasetURLs.append(url)
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !pendingReferenceDatasetURLs.isEmpty else { return }
            let urls = pendingReferenceDatasetURLs
            pendingReferenceDatasetURLs = []
            importReferenceDatasetFiles(urls)
        }
    }

    func importReferenceDatasetFiles(_ urls: [URL]) {
        Task {
            do {
                let summary = try await referenceStore.importDataset(from: urls)
                referenceDatasetSummaries = await referenceStore.summaries()
                showNote(summary.message)
            } catch {
                NSSound.beep()
                showNote(error.localizedDescription)
            }
        }
    }

    func removeReferenceDataset(_ id: UUID) {
        Task {
            await referenceStore.remove(id)
            referenceDatasetSummaries = await referenceStore.summaries()
        }
    }

    func setReferenceDatasetEnabled(_ id: UUID, _ enabled: Bool) {
        Task {
            await referenceStore.setEnabled(id, enabled)
            referenceDatasetSummaries = await referenceStore.summaries()
        }
    }

    func renameReferenceDataset(_ id: UUID, to name: String) {
        Task {
            await referenceStore.rename(id, to: name)
            referenceDatasetSummaries = await referenceStore.summaries()
        }
    }

    func setReferenceDatasetURLTemplate(_ id: UUID, to template: String) {
        Task {
            await referenceStore.setRecordURLTemplate(id, to: template)
            referenceDatasetSummaries = await referenceStore.summaries()
        }
    }

    /// The library cross-match: a cited work that is on this shelf is
    /// worth an Open button even when no dataset is imported. The DOI
    /// answers first (the citation's own, then the dataset record's);
    /// title + year stands in when there is none.
    func libraryEPUBRecord(doi: String?, datasetDOI: String?,
                           title: String?, year: Int?) -> EPUBRecord? {
        let keys = Set([doi, datasetDOI].compactMap { $0.flatMap(ReferenceKeys.doiKey) })
        if !keys.isEmpty,
           let hit = epubRecords.first(where: { record in
               record.doi.map { keys.contains($0.lowercased()) } == true
           }) {
            return hit
        }
        guard let title, !title.isEmpty, let year else { return nil }
        let titleKey = ReferenceKeys.titleKey(title)
        guard !titleKey.isEmpty else { return nil }
        return epubRecords.first { record in
            guard ReferenceKeys.titleKey(record.title) == titleKey else { return false }
            guard let iso = record.dateISO, let recordYear = Int(iso.prefix(4)) else { return true }
            return abs(recordYear - year) <= 1
        }
    }

    /// The outcome of filing one converted document into the library.
    enum LibraryImportOutcome {
        case imported
        case duplicate
        case failed
    }

    /// The record a converted document would double, when the library
    /// already holds it. Conversions mint a fresh identity on every run
    /// (`created = .now`), so identity cannot spot a re-import — the
    /// words can: same title and authors, in the acquisitions list's
    /// title|author key form.
    private func existingConversion(title: String, author: String) -> EPUBRecord? {
        func key(_ title: String, _ author: String) -> String {
            (title + "|" + author).lowercased()
                .components(separatedBy: .whitespacesAndNewlines).joined()
        }
        let wanted = key(title, author)
        return epubRecords.first { key($0.title, $0.author) == wanted }
    }

    /// A conference in one zip: when the archive carries EPUBs (a
    /// proceedings bundle), every book lands on the shelf through the
    /// same batch path a folder of them takes. Returns false for a zip
    /// with no books — a LaTeX project, which keeps its own importer.
    private func importEPUBBundle(at url: URL) -> Bool {
        // A cheap probe: the central directory alone, nothing inflated.
        guard let probe = try? ZipReader(url: url),
              probe.entryNames.contains(where: Self.isBundledBookEntry)
        else { return false }
        showNote("Unpacking “\(url.lastPathComponent)”\u{2026}")
        Task { [weak self] in
            let staging: URL? = await Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let zip = try? ZipReader(url: url) else { return nil }
                let folder = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ConferenceImport-" + UUID().uuidString,
                                            isDirectory: true)
                do {
                    try FileManager.default.createDirectory(
                        at: folder, withIntermediateDirectories: true)
                    var used = Set<String>()
                    for entryName in zip.entryNames
                    where Self.isBundledBookEntry(entryName) {
                        guard let bytes = zip.entry(entryName) else { continue }
                        // Flattened to the base name: a wrapping folder
                        // in the zip must not hide the books from the
                        // top-level folder scan.
                        var name = String(entryName.split(separator: "/").last
                                          ?? "book.epub")
                        let stem = (name as NSString).deletingPathExtension
                        var counter = 2
                        while used.contains(name) {
                            name = "\(stem) \(counter).epub"
                            counter += 1
                        }
                        used.insert(name)
                        try bytes.write(to: folder.appendingPathComponent(name))
                    }
                } catch { return nil }
                return folder
            }.value
            guard let self else { return }
            if let staging {
                self.importFolder(at: staging)
            } else {
                NSSound.beep()
                self.showNote("Could not unpack “\(url.lastPathComponent)”.")
            }
        }
        return true
    }

    /// A book inside a bundle zip — not Finder's resource-fork stubs
    /// (__MACOSX/._book.epub), which end in .epub without being books.
    nonisolated private static func isBundledBookEntry(_ name: String) -> Bool {
        name.lowercased().hasSuffix(".epub")
            && !name.hasPrefix("__MACOSX")
            && !(name.split(separator: "/").last?.hasPrefix("._") ?? true)
    }

    /// Imports every convertible document in a folder — the HT '26
    /// proceedings arrive as 59 zips — filing each into the library
    /// without opening any, then reports one summary. Already-imported
    /// documents are skipped, so re-running a batch never doubles the
    /// shelf.
    func importFolder(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        let files = names
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { url.appendingPathComponent($0) }
        // A batch files EPUBs, never drafts: the kinds that convert
        // straight to an EPUB, and ACM-template Word papers (which do too).
        // Companions are not documents of their own — a .bib beside a
        // .tex is that paper's bibliography, and an .html beside a .docx
        // of the same name is its TAPS rendering.
        // A bibliography beside a document that cites is that document's.
        let hasTeX = files.contains { Self.citingExtensions.contains($0.pathExtension.lowercased())
            && $0.pathExtension.lowercased() != "txt" }
        let wordStems = Set(files
            .filter { ["docx", "doc"].contains($0.pathExtension.lowercased()) }
            .map { $0.deletingPathExtension().lastPathComponent.lowercased() })
        let convertible = files.filter { file in
            switch file.pathExtension.lowercased() {
            case "xml":
                // An EndNote library beside a paper is that paper's.
                return !(hasTeX && ReferenceFormats.isEndNoteXML(at: file))
            case "epub", "zip", "tex", "gmi", "gemini",
                 "odt", "xhtml", "tgz", "tar", "gz":
                return true
            case "bib", "ris", "enw":
                return !hasTeX
            case "md", "markdown", "typ", "adoc", "asciidoc", "rst":
                // A batch files EPUBs, so only papers (below) — a plain
                // note would need a draft.
                return true
            case "html", "htm":
                return !wordStems.contains(
                    file.deletingPathExtension().lastPathComponent.lowercased())
            case "docx", "doc":
                return ACMWordPaper.isPaper(at: file)
            default:
                return false
            }
        }
        guard !convertible.isEmpty else {
            NSSound.beep()
            showNote("No importable documents (EPUB, LaTeX, ACM XML or Word, HTML, ODT, BibTeX, gemtext) in “\(url.lastPathComponent)”.")
            return
        }
        showNote("Importing \(convertible.count) documents\u{2026}")
        // The batch runs as a task: each EPUB's unzip-and-read happens
        // off the main actor (the app stays responsive through hundreds
        // of books), the shelf update lands back here per book, and the
        // manifest is persisted ONCE at the end rather than re-encoded
        // per file.
        Task { [weak self] in
            guard let self else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var imported = 0
            var duplicates = 0
            var failed: [String] = []
            var notPapers: [String] = []
            var epubsChanged = false
            for file in convertible {
                let outcome: LibraryImportOutcome
                switch file.pathExtension.lowercased() {
                case "epub":
                    let existing = self.epubImportSnapshot
                    let root = Self.epubsRoot
                    let prepared = await Task.detached(priority: .userInitiated) {
                        autoreleasepool {
                            try? Self.prepareEPUBImport(at: file, epubsRoot: root,
                                                        existing: existing)
                        }
                    }.value
                    if let prepared {
                        // An unchanged shelf count means the book was
                        // already here.
                        let before = self.epubRecords.count
                        let record = self.applyPreparedImport(prepared,
                                                              deferHousekeeping: true)
                        outcome = record == nil ? .failed
                            : (self.epubRecords.count > before ? .imported : .duplicate)
                        if prepared.fresh != nil { epubsChanged = true }
                    } else {
                        outcome = .failed
                    }
                case "zip", "tex":
                    outcome = self.importLaTeX(at: file, andOpen: false)
                    await Task.yield()
                case "gmi", "gemini":
                    outcome = self.importGemtext(at: file, andOpen: false)
                    await Task.yield()
                case "html", "htm", "xhtml", "odt", "tgz", "tar", "gz", "bib":
                    outcome = self.importConverted(at: file, andOpen: false)
                    await Task.yield()
                case "docx", "doc":
                    outcome = self.importWordPaper(at: file, andOpen: false)
                    await Task.yield()
                case "ris", "enw":
                    outcome = self.importConverted(at: file, andOpen: false)
                    await Task.yield()
                case "xml" where ReferenceFormats.isEndNoteXML(at: file):
                    outcome = self.importConverted(at: file, andOpen: false)
                    await Task.yield()
                case "md", "markdown", "typ", "adoc", "asciidoc", "rst":
                    if let result = try? MarkupImport.importFile(at: file), result.isPaper {
                        outcome = self.importMarkdownPaper(result, from: file, andOpen: false)
                    } else {
                        outcome = .failed
                        notPapers.append(file.lastPathComponent)
                    }
                    await Task.yield()
                default:
                    outcome = self.importBITS(at: file, andOpen: false)
                    await Task.yield()
                }
                switch outcome {
                case .imported: imported += 1
                case .duplicate: duplicates += 1
                case .failed:
                    if !notPapers.contains(file.lastPathComponent) { failed.append(file.lastPathComponent) }
                }
            }
            if epubsChanged {
                self.persistEPUBRecords()
                self.rebuildEPUBIndex()
            }
            var parts = ["Imported \(imported) of \(convertible.count)"]
            if duplicates > 0 { parts.append("\(duplicates) already in the library") }
            if !notPapers.isEmpty {
                parts.append("\(notPapers.count) plain note\(notPapers.count == 1 ? "" : "s") left for Import on \(notPapers.count == 1 ? "its" : "their") own")
            }
            if !failed.isEmpty {
                parts.append("failed: \(failed.prefix(3).joined(separator: ", "))"
                    + (failed.count > 3 ? " and \(failed.count - 3) more" : ""))
            }
            if !failed.isEmpty { NSSound.beep() }
            self.showNote(parts.joined(separator: " · "))
            // The arrivals join the community folder too — once, after the
            // batch — so the headset's next scan shows the same shelf.
            if imported > 0 { self.mirrorShelfToCommunityFolder() }
        }
    }

    // MARK: - LaTeX import (the reverse of Author's LaTeX export)

    /// A zipped LaTeX project (Author's export: main.tex, references.bib,
    /// figures/) or a bare .tex file, turned into an EPUB: the source is
    /// parsed into the document model, written through the Origami EPUB
    /// exporter, and filed into the reader's library — then opened,
    /// unless a batch (`andOpen: false`) is filing quietly.
    @discardableResult
    func importLaTeX(at url: URL, andOpen: Bool = true,
                     extraBibliography: String = "") -> LibraryImportOutcome {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let result = url.pathExtension.lowercased() == "tex"
                ? try LaTeXImporter.importTeXFile(at: url, extraBibliography: extraBibliography)
                : try LaTeXImporter.importArchive(at: url)
            let created = Date.now
            let author = result.author ?? authorName
            if let existing = existingConversion(title: result.title, author: author) {
                if andOpen {
                    openStoredEPUB(existing)
                    showNote("Already in the library: “\(existing.title)”")
                }
                return .duplicate
            }
            let id = LiquidAddress.makeID(author: author, created: created)
            var doc = LiquidDoc(format: LiquidDoc.knownFormat, id: id,
                                title: result.title, author: author,
                                created: created, body: result.body,
                                links: [], wraps: nil,
                                fileURL: FileManager.default.temporaryDirectory)
            doc.documentType = LiquidDoc.DocumentType.book.rawValue
            doc.subtitle = result.subtitle
            doc.publication = result.publication
            doc.doi = result.doi
            doc.references = result.references
            doc.tables = result.tables
            doc.assets = result.assets
            // Through the exporter and straight back in: the EPUB is the
            // document; the .tex was only ever a carrier.
            let epubURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(id + ".epub")
            try OrigamiEPUBExporter.write(doc: doc, resolve: { _ in nil }, to: epubURL)
            defer { try? FileManager.default.removeItem(at: epubURL) }
            guard let record = importEPUB(at: epubURL) else { return .failed }
            if andOpen {
                openStoredEPUB(record)
                showNote("Imported \u{201C}\(result.title)\u{201D} from LaTeX")
                // A single conversion mirrors at once; a batch mirrors
                // once at its end instead.
                mirrorShelfToCommunityFolder()
            }
            return .imported
        } catch {
            if andOpen {
                NSSound.beep()
                showNote("Could not import LaTeX: \(error.localizedDescription)")
            }
            return .failed
        }
    }

    /// A file Import to Format can read, filed into the library as an
    /// EPUB: read by `FormatSources`, written through the exporter, and
    /// imported back — the LaTeX path's shape, for the kinds that have no
    /// importer of their own.
    @discardableResult
    func importConverted(at url: URL, andOpen: Bool = true) -> LibraryImportOutcome {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let loaded = try FormatSources.load(url, fallbackAuthor: authorName)
            var doc = loaded.doc
            if let existing = existingConversion(title: doc.title, author: doc.displayAuthor) {
                if andOpen {
                    openStoredEPUB(existing)
                    showNote("Already in the library: \u{201C}\(existing.title)\u{201D}")
                }
                return .duplicate
            }
            doc.documentType = doc.documentType ?? LiquidDoc.DocumentType.book.rawValue
            let epubURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(doc.id.replacingOccurrences(of: "/", with: "_") + ".epub")
            try OrigamiEPUBExporter.write(doc: ACMLaTeX.movingFrontMatterOutOfBody(doc),
                                          resolve: { _ in nil }, to: epubURL)
            defer { try? FileManager.default.removeItem(at: epubURL) }
            guard let record = importEPUB(at: epubURL) else { return .failed }
            if andOpen {
                openStoredEPUB(record)
                let notice = loaded.notices.first.map { " · \($0)" } ?? ""
                showNote("Imported \u{201C}\(doc.title)\u{201D}\(notice)")
                mirrorShelfToCommunityFolder()
            }
            return .imported
        } catch {
            if andOpen {
                NSSound.beep()
                showNote("Could not import \(url.lastPathComponent): \(error.localizedDescription)")
            }
            return .failed
        }
    }

    // MARK: - ACM XML import (the Digital Library's BITS/JATS markup)

    /// An ACM Digital Library XML paper — the BITS `<book-part-wrapper>`
    /// the DL serves for proceedings chapters, or a JATS `<article>` —
    /// turned into an EPUB the same way LaTeX is: parsed into the
    /// document model, written through the Origami EPUB exporter, and
    /// filed into the reader's library — then opened, unless a batch
    /// (`andOpen: false`) is filing quietly. Figures resolve beside the
    /// .xml when their files are there.
    @discardableResult
    func importBITS(at url: URL, andOpen: Bool = true) -> LibraryImportOutcome {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let result = try BITSImporter.importFile(at: url)
            let created = Date.now
            let author = result.author ?? authorName
            if let existing = existingConversion(title: result.title, author: author) {
                if andOpen {
                    openStoredEPUB(existing)
                    showNote("Already in the library: “\(existing.title)”")
                }
                return .duplicate
            }
            let id = LiquidAddress.makeID(author: author, created: created)
            var doc = LiquidDoc(format: LiquidDoc.knownFormat, id: id,
                                title: result.title, author: author,
                                created: created, body: result.body,
                                links: [], wraps: nil,
                                fileURL: FileManager.default.temporaryDirectory)
            doc.documentType = LiquidDoc.DocumentType.book.rawValue
            doc.publication = result.publication
            doc.references = result.references
            doc.tables = result.tables
            doc.assets = result.assets
            doc.applyingJATSFrontMatter(result)
            // Through the exporter and straight back in: the EPUB is the
            // document; the .xml was only ever a carrier.
            let epubURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(id + ".epub")
            try OrigamiEPUBExporter.write(doc: doc, resolve: { _ in nil }, to: epubURL)
            defer { try? FileManager.default.removeItem(at: epubURL) }
            guard let record = importEPUB(at: epubURL) else { return .failed }
            if andOpen {
                openStoredEPUB(record)
                showNote("Imported \u{201C}\(result.title)\u{201D} from ACM XML")
                // A single conversion mirrors at once; a batch mirrors
                // once at its end instead.
                mirrorShelfToCommunityFolder()
            }
            return .imported
        } catch {
            if andOpen {
                NSSound.beep()
                showNote("Could not import the XML: \(error.localizedDescription)")
            }
            return .failed
        }
    }

    // MARK: - Word paper import (the ACM template's .docx)

    /// A paper in the ACM Word template, turned into an EPUB exactly as
    /// LaTeX archives are: parsed into the document model, written
    /// through the Origami EPUB exporter, and filed into the reader's
    /// library. A TAPS HTML rendering beside the .docx (same name,
    /// .html) fills the print-side gaps — the paper's own DOI, the ACM
    /// reference block, the license, ORCIDs, and the equations' TeX.
    @discardableResult
    func importWordPaper(at url: URL, tapsHTML: URL? = nil,
                         andOpen: Bool = true) -> LibraryImportOutcome {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let html = tapsHTML ?? Self.tapsHTMLBeside(url)
            let result = try ACMWordPaper.importPaper(at: url, tapsHTML: html)
            let created = Date.now
            let author = result.authors.joined(separator: ", ")
            if let existing = existingConversion(title: result.title, author: author) {
                if andOpen {
                    openStoredEPUB(existing)
                    showNote("Already in the library: “\(existing.title)”")
                }
                return .duplicate
            }
            let id = LiquidAddress.makeID(author: result.authors.first ?? author,
                                          created: created)
            var doc = LiquidDoc(format: LiquidDoc.knownFormat, id: id,
                                title: result.title, author: author,
                                created: created, body: result.body,
                                links: [], wraps: nil,
                                fileURL: FileManager.default.temporaryDirectory)
            doc.documentType = LiquidDoc.DocumentType.book.rawValue
            doc.publication = result.publication
            doc.doi = result.doi
            doc.references = result.references
            doc.tables = result.tables
            doc.assets = result.assets
            doc.affiliations = result.affiliations
            doc.acmReference = result.acmReference
            doc.authorORCIDs = result.authorORCIDs
            doc.authorEmails = result.authorEmails
            doc.authorAffiliations = result.authorAffiliations
            doc.license = result.license
            // Through the exporter and straight back in: the EPUB is the
            // document; the .docx was only ever a carrier.
            let epubURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(id + ".epub")
            try OrigamiEPUBExporter.write(doc: doc, resolve: { _ in nil }, to: epubURL)
            defer { try? FileManager.default.removeItem(at: epubURL) }
            guard let record = importEPUB(at: epubURL) else { return .failed }
            if andOpen {
                openStoredEPUB(record)
                let notice = result.notices.first.map { " · \($0)" } ?? ""
                showNote("Imported \u{201C}\(result.title)\u{201D} from Word\(notice)")
                mirrorShelfToCommunityFolder()
            }
            return .imported
        } catch {
            if andOpen {
                NSSound.beep()
                showNote("Could not import the Word paper: \(error.localizedDescription)")
            }
            return .failed
        }
    }

    // MARK: - Markdown paper import (Pandoc-style scholarly Markdown)

    /// A Markdown paper — citations backed by its bibliography, or
    /// footnotes — turned into an EPUB the way LaTeX and ACM Word papers
    /// are: through the Origami EPUB exporter and filed into the library,
    /// so its contents, citations and notes are live links.
    @discardableResult
    func importMarkdownPaper(_ result: MarkdownImporter.ImportResult, from url: URL,
                             andOpen: Bool = true) -> LibraryImportOutcome {
        let created = Date.now
        let author = result.author ?? authorName
        if let existing = existingConversion(title: result.title, author: author) {
            if andOpen {
                openStoredEPUB(existing)
                showNote("Already in the library: “\(existing.title)”")
            }
            return .duplicate
        }
        let id = LiquidAddress.makeID(author: result.authors.first ?? author, created: created)
        var doc = LiquidDoc(format: LiquidDoc.knownFormat, id: id,
                            title: result.title, author: author,
                            created: created, body: result.body,
                            links: [], wraps: nil,
                            fileURL: FileManager.default.temporaryDirectory)
        doc.documentType = LiquidDoc.DocumentType.book.rawValue
        doc.authors = result.authors
        doc.subtitle = result.subtitle
        doc.date = result.date
        doc.abstract = result.abstract
        doc.keywords = result.keywords
        doc.references = result.references
        doc.tables = result.tables
        doc.assets = result.assets
        let epubURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(id + ".epub")
        do {
            try OrigamiEPUBExporter.write(doc: doc, resolve: { _ in nil }, to: epubURL)
        } catch {
            if andOpen {
                NSSound.beep()
                showNote("Could not import the Markdown paper: \(error.localizedDescription)")
            }
            return .failed
        }
        defer { try? FileManager.default.removeItem(at: epubURL) }
        guard let record = importEPUB(at: epubURL) else { return .failed }
        if andOpen {
            openStoredEPUB(record)
            let notice = result.notices.first.map { " · \($0)" } ?? ""
            showNote("Imported \u{201C}\(result.title)\u{201D} from Markdown\(notice)")
            mirrorShelfToCommunityFolder()
        }
        return .imported
    }

    /// Asks for read access to a folder the sandbox withholds — the one
    /// beside a file being imported, where its figures and bibliography
    /// live. Only ever asked during an import the person started; nil
    /// when they decline.
    func requestFolderAccess(for directory: URL, reason: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = directory
        panel.message = reason
        panel.prompt = "Allow"
        NSApp.activate()
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// The TAPS HTML rendering beside the manuscript, when one is
    /// there — the same name with .html or .htm.
    nonisolated static func tapsHTMLBeside(_ url: URL) -> URL? {
        for ext in ["html", "htm"] {
            let candidate = url.deletingPathExtension().appendingPathExtension(ext)
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    // MARK: - EPUB library (opened EPUBs, remembered internally)

    /// The root under the app container where opened EPUBs are unpacked and
    /// the library manifest lives.
    nonisolated private static var epubsRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("EPUBs", isDirectory: true)
    }

    private static var epubManifestURL: URL {
        epubsRoot.appendingPathComponent("library.json")
    }

    /// Every EPUB the user has opened, newest first. Persisted internally —
    /// no `.origamitext` is written.
    private(set) var epubRecords: [EPUBRecord] = AppModel.loadEPUBRecords() {
        didSet { Self.refreshBookIdentities(epubRecords) }
    }

    /// Keeps the annotation store's table of book names in step with the
    /// shelf, so every sidecar save names its book the shared way.
    private nonisolated static func refreshBookIdentities(_ records: [EPUBRecord]) {
        BookIdentities.update(records) { storedEPUBURL(inFolder: $0.folder) }
    }

    private static func loadEPUBRecords() -> [EPUBRecord] {
        guard let data = try? Data(contentsOf: epubManifestURL),
              let records = try? JSONDecoder().decode([EPUBRecord].self, from: data)
        else { return [] }
        return records.sorted { $0.openedAt > $1.openedAt }
    }

    private func persistEPUBRecords() {
        // The manifest IS the shelf: a failed write here means books
        // vanish on relaunch — the one failure that must never be quiet.
        do {
            try FileManager.default.createDirectory(at: Self.epubsRoot,
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(epubRecords)
            try data.write(to: Self.epubManifestURL, options: .atomic)
        } catch {
            NSSound.beep()
            showNote("The shelf could not be saved: \(error.localizedDescription)")
        }
    }

    /// The opened EPUBs as library entries, for the lists that show them.
    var epubEntries: [IndexEntry] {
        epubRecords.map { IndexEntry(doc: epubListingDoc($0)) }
    }

    /// The rows the book lists hold selected — one from a plain click
    /// (which also opens), several from ⌘-clicks, for the actions that
    /// take a set of papers at once.
    var epubListSelectionIDs: Set<String> = []

    /// The record of the book open in the reader — what the book lists
    /// highlight as their selection.
    var openEPUBRecordID: String? {
        guard let open = openEPUB else { return nil }
        return epubRecords.first { $0.folder == open.id }?.id
    }

    /// The book's own .epub, kept beside its unpacked folder: the
    /// document IS this file — self-contained, portable, bit-identical
    /// wherever it goes. The unpacked folder next to it is a derived
    /// cache the reader serves from, rebuildable from this file.
    nonisolated static func storedEPUBURL(inFolder folder: String) -> URL {
        epubsRoot.appendingPathComponent(folder + ".epub")
    }

    /// The unpacked folder the reader serves a book from — a derived
    /// cache, rebuildable from the stored .epub. Named here so surfaces
    /// outside this file (the gemtext export, which re-reads a shelved
    /// book's document) can reach it without a second copy of the path.
    nonisolated static func unpackedEPUBURL(inFolder folder: String) -> URL {
        epubsRoot.appendingPathComponent(folder, isDirectory: true)
    }

    func storedEPUBURL(for record: EPUBRecord) -> URL {
        Self.storedEPUBURL(inFolder: record.folder)
    }

    /// Every record holds its .epub. One that predates the canonical
    /// store (or lost its copy) gets it packed back from the cache —
    /// run once at launch, yielding between books so a large shelf
    /// never stalls the interface.
    func ensureStoredEPUBs() async {
        for record in epubRecords {
            let stored = storedEPUBURL(for: record)
            guard !FileManager.default.fileExists(atPath: stored.path) else { continue }
            let unpacked = Self.epubsRoot.appendingPathComponent(record.folder,
                                                                 isDirectory: true)
            guard FileManager.default.fileExists(
                atPath: unpacked.appendingPathComponent(record.contentSubpath).path),
                  let data = try? OrigamiEPUBExporter.pack(unpackedFolder: unpacked)
            else { continue }
            try? data.write(to: stored, options: .atomic)
            await Task.yield()
        }
    }

    /// Reveals the record's .epub in Finder — the document itself, its
    /// unpacked cache folder beside it, for inspection or handing on.
    func revealEPUBInFinder(_ record: EPUBRecord) {
        let stored = storedEPUBURL(for: record)
        let target = FileManager.default.fileExists(atPath: stored.path)
            ? stored
            : Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }

    #if DEBUG || EDITOR
    // MARK: - Export Proceedings (the publisher's handoff — parked
    // with Editor Mode until the next proceedings pass; the Publisher
    // build configuration, Release + EDITOR, carries both)

    /// One venue's whole set, written clean: a fresh folder named for
    /// the venue (on the Desktop unless told otherwise), every paper's
    /// canonical .epub under its DOI-suffix name — the Digital
    /// Library's file convention — or its shelf name when no DOI is
    /// known, and a MANIFEST.txt pairing files to titles. "Clean"
    /// means exactly this export: any older folder of the same name
    /// is replaced whole.
    func exportProceedings(_ venue: String, to destination: URL? = nil) {
        let records = epubRecords(inPublication: venue)
        guard !records.isEmpty else {
            NSSound.beep()
            showNote("No books declare \(venue).")
            return
        }
        if let destination {
            _ = performProceedingsExport(records, venue: venue,
                                         into: destination, reveal: false)
            return
        }
        let desktop = FileManager.default.urls(
            for: .desktopDirectory, in: .userDomainMask)[0]
        if performProceedingsExport(records, venue: venue,
                                    into: desktop, reveal: true) {
            return
        }
        // macOS privacy guards the Desktop until a panel grants it —
        // choosing the destination once carries the permission.
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = desktop
        panel.message = "Choose where to export \(venue) \u{2014} macOS asks once; the Desktop works after this."
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        _ = performProceedingsExport(records, venue: venue,
                                     into: chosen, reveal: true)
    }

    /// The export itself. Returns false on failure; the caller decides
    /// whether that means a permissions retry or an alert.
    @discardableResult
    private func performProceedingsExport(_ records: [EPUBRecord], venue: String,
                                          into base: URL, reveal: Bool) -> Bool {
        let safeName = venue
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: " -")
        let folder = base.appendingPathComponent(safeName, isDirectory: true)
        do {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder,
                                                    withIntermediateDirectories: true)
            var manifest: [String] = [
                "\(venue)",
                "Exported \(Date.now.formatted(date: .abbreviated, time: .shortened)) \u{2014} \(records.count) papers.",
                "",
            ]
            var used = Set<String>()
            let ordered = records.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
            for record in ordered {
                var name = record.doi.flatMap { doi -> String? in
                    guard let slash = doi.firstIndex(of: "/") else { return nil }
                    let suffix = String(doi[doi.index(after: slash)...])
                    return suffix.isEmpty ? nil : suffix
                } ?? record.folder
                while used.contains(name) { name += " 2" }
                used.insert(name)
                try writeEPUBCopy(of: record,
                                  to: folder.appendingPathComponent(name + ".epub"))
                manifest.append("\(name).epub  =  \(record.title)")
            }
            try manifest.joined(separator: "\n")
                .write(to: folder.appendingPathComponent("MANIFEST.txt"),
                       atomically: true, encoding: .utf8)
            if reveal {
                NSWorkspace.shared.activateFileViewerSelecting([folder])
            }
            showNote("Exported \(records.count) papers of \(venue).")
            return true
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return false
        }
    }
    #endif

    #if DEBUG || EDITOR
    // MARK: - Editor Mode (the publisher's corrections; see EDITOR-MODE-PLAN.md)

    /// The gate: a defaults flag with no Settings UI — Editor Mode is
    /// for the editors who answer for the EPUBs, invisible to readers.
    /// `defaults write com.liquid.reader.osx editorMode -bool YES`
    static let editorModeKey = "editorMode"
    var isEditorModeOn: Bool { UserDefaults.standard.bool(forKey: Self.editorModeKey) }

    /// The one correction session (one book at a time).
    var editorSession: EditorSession?

    /// Opens a correction session on the book's structured import — the
    /// same parse the readers see, worked on as an in-memory copy.
    func beginEdit(_ record: EPUBRecord) {
        let base = Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
        guard let result = try? OrigamiEPUBImporter.importDocument(inUnpackedFolder: base) else {
            NSSound.beep()
            showNote("Could not load \u{201C}\(record.title)\u{201D} for editing.")
            return
        }
        let doc = Self.structuredDoc(from: result, record: record,
                                     fallbackID: record.folder, base: base)
        editorSession = EditorSession(record: record, doc: doc)
    }

    /// Edit ▸ Edit Document… — a correction session on a file the shelf
    /// has never seen: an EPUB just built, a copy a colleague sent, a
    /// guide written this morning. Nothing is imported and nothing
    /// joins the library; the file is unpacked into a working folder of
    /// its own, read by the same structured import the readers use, and
    /// exported when it is right. (19 Sep 2026 — the shelf was the only
    /// door to the Editor until now, which meant importing a document
    /// merely to fix a word in it.)
    func beginEditFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.epub]
        panel.allowsMultipleSelection = false
        panel.prompt = "Edit"
        panel.message = "Choose an EPUB to correct. It is not added to the shelf."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        beginEdit(fileAt: url)
    }

    /// The same, for a file already in hand.
    func beginEdit(fileAt url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // A working folder of its own, under the app's temporary
        // directory — never the shelf's store, which is what would
        // make this an import.
        let working = FileManager.default.temporaryDirectory
            .appendingPathComponent("OrigamiEditor", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let name = url.deletingPathExtension().lastPathComponent
        do {
            let unpacked = try OrigamiEPUBImporter.unpack(at: url, into: working)
            let result = try OrigamiEPUBImporter.importDocument(inUnpackedFolder: working)
            let meta = OrigamiEPUBImporter.importMetadata(inUnpackedFolder: working)
            let identity = LiquidDoc.identityKeyID(inFileName: name) ?? name
            let contentSubpath = unpacked.content.path
                .replacingOccurrences(of: working.path + "/", with: "")
            // A record standing for the file, not for a shelf book: its
            // folder is the file's own name, which is what the export
            // panel offers back as the filename. Nothing resolves it
            // under the EPUBs directory, because adopt — the one act
            // that would — is not offered for a file session.
            let record = EPUBRecord(
                id: meta.origamiID ?? result.origamiID ?? identity,
                title: unpacked.title,
                author: meta.authors.first ?? result.author ?? "Unknown",
                authors: meta.authors.isEmpty ? nil : meta.authors,
                dateISO: meta.date ?? result.date,
                folder: name,
                contentSubpath: contentSubpath,
                openedAt: .now,
                publication: meta.publication ?? result.publication)
            let doc = Self.structuredDoc(from: result, record: record,
                                         fallbackID: identity, base: working)
            editorSession = EditorSession(record: record, doc: doc, sourceFile: url)
        } catch {
            NSSound.beep()
            editionAlert("Could not open \u{201C}\(name)\u{201D} for editing: \(error.localizedDescription)")
        }
    }

    /// Writes the corrected document as the authoritative EPUB wherever
    /// the editor chooses — same identity, same default filename; the
    /// exporter's guards (well-formed XML, no dangling anchors) gate it.
    func exportAuthoritativeEdition(_ session: EditorSession) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = session.record.folder + ".epub"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            try writeEdition(session, to: destination)
            showNote("Exported the corrected \u{201C}\(session.title)\u{201D}.")
        } catch {
            editionAlert("Export refused: \(error.localizedDescription)")
        }
    }

    /// Adopt: the corrected edition replaces the distributed copy — the
    /// shelf's canonical .epub, its unpacked cache, and the community
    /// folder's file, all under the original name so every device
    /// refreshes in place. The outgoing original and an edit log are
    /// filed under Editions/ first; recovery is a copy back.
    func adoptEdition(_ session: EditorSession) {
        let confirm = NSAlert()
        confirm.messageText = "Adopt this corrected edition?"
        confirm.informativeText = "\u{201C}\(session.title)\u{201D} replaces the distributed copy on this shelf and in the community folder. The outgoing version is kept under Editions."
        confirm.addButton(withTitle: "Adopt")
        confirm.addButton(withTitle: "Cancel")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }

        let record = session.record
        do {
            // 1. File the outgoing original and the edit log.
            let editions = Self.epubsRoot
                .appendingPathComponent("Editions", isDirectory: true)
                .appendingPathComponent(record.folder, isDirectory: true)
            try FileManager.default.createDirectory(at: editions,
                                                    withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: .now)
                .replacingOccurrences(of: ":", with: "-")
            let stored = storedEPUBURL(for: record)
            if FileManager.default.fileExists(atPath: stored.path) {
                try? FileManager.default.copyItem(
                    at: stored,
                    to: editions.appendingPathComponent("\(record.folder) before \(stamp).epub"))
            }
            if let log = session.editLogJSON {
                try? log.write(to: editions.appendingPathComponent("edit-log \(stamp).json"))
            }
            // 2. The corrected EPUB under the canonical name, through
            // the normal import — same identity, refresh in place.
            let staging = FileManager.default.temporaryDirectory
                .appendingPathComponent(record.folder + ".epub")
            try? FileManager.default.removeItem(at: staging)
            try writeEdition(session, to: staging)
            guard let refreshed = importEPUB(at: staging) else {
                editionAlert("The corrected EPUB would not re-import; nothing was replaced.")
                return
            }
            // 3. The community copy, replaced by the same bytes.
            if let folder = index.folderURL {
                let scoped = folder.startAccessingSecurityScopedResource()
                defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
                let mirrored = folder.appendingPathComponent(record.folder + ".epub")
                try? FileManager.default.removeItem(at: mirrored)
                try? FileManager.default.copyItem(at: staging, to: mirrored)
            }
            try? FileManager.default.removeItem(at: staging)
            rebuildEPUBIndex()
            editorSession = nil
            showNote("Adopted \u{201C}\(refreshed.title)\u{201D} — the shelf and the community folder carry the corrected edition.")
        } catch {
            editionAlert("Adopt refused: \(error.localizedDescription). Nothing was replaced.")
        }
    }

    private func writeEdition(_ session: EditorSession, to url: URL) throws {
        let doc = session.assembledDoc()
        try OrigamiEPUBExporter.write(
            doc: doc,
            resolve: { [weak self] id in self?.index.byID[id]?.doc },
            to: url)
    }

    private func editionAlert(_ text: String) {
        let alert = NSAlert()
        alert.messageText = "Editor Mode"
        alert.informativeText = text
        alert.runModal()
    }

    #endif

    // MARK: - The source PDF beside the conversion (a reviewing aid)

    /// Opens the camera-ready PDF from the paper's source archive — the
    /// ground truth a conversion is reviewed against. The folder of
    /// publisher .zip archives is asked for once and remembered; the
    /// paper's archive answers by name (the record's unpack folder, for
    /// papers still under their TAPS numbers) or by the DOI its
    /// manuscript declares in \acmDOI. A reviewing aid speaks plainly:
    /// every failure is an alert with the reason, never just a beep.
    func showSourcePDF(for record: EPUBRecord) {
        guard let folder = sourceArchivesFolder() else { return }
        var archives = zipArchives(in: folder)
        if archives.isEmpty {
            // Unreadable (macOS privacy protects Downloads and friends
            // until a panel grant) or moved or empty: choosing through
            // the panel both grants access and fixes the path.
            UserDefaults.standard.removeObject(forKey: Self.sourceArchivesKey)
            sourceArchiveIndexedFolder = nil
            guard let chosen = sourceArchivesFolder() else { return }
            archives = zipArchives(in: chosen)
            guard !archives.isEmpty else {
                sourcePDFAlert("No readable .zip archives in \(chosen.path).")
                return
            }
        }
        guard let archive = sourceArchive(for: record, in: archives) else {
            sourcePDFAlert("No archive matches \u{201C}\(record.title)\u{201D}"
                + (record.doi.map { " (DOI \($0))" } ?? " (no DOI on record)")
                + " among \(archives.count) archives.")
            return
        }
        do {
            let reader = try ZipReader(url: archive)
            // The camera-ready copy lives under pdf/; a source-side
            // main.pdf only answers when nothing better exists.
            let candidates = reader.entryNames
                .filter { $0.lowercased().hasSuffix(".pdf") && !$0.contains("__MACOSX") }
                .sorted { lhs, rhs in
                    let left = lhs.lowercased().contains("pdf/") ? 0 : 1
                    let right = rhs.lowercased().contains("pdf/") ? 0 : 1
                    return left == right ? lhs < rhs : left < right
                }
            guard let entry = candidates.first, let data = reader.entry(entry) else {
                sourcePDFAlert("\(archive.lastPathComponent) carries no PDF.")
                return
            }
            let out = FileManager.default.temporaryDirectory
                .appendingPathComponent(record.folder + ".pdf")
            try data.write(to: out, options: .atomic)
            NSWorkspace.shared.open(out)
        } catch {
            sourcePDFAlert("Could not open the source PDF: \(error.localizedDescription)")
        }
    }

    private static let sourceArchivesKey = "sourceArchivesFolder"

    private func sourcePDFAlert(_ text: String) {
        let alert = NSAlert()
        alert.messageText = "Show PDF"
        alert.informativeText = text
        alert.runModal()
    }

    private func zipArchives(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "zip" }
    }

    private func sourceArchivesFolder() -> URL? {
        if let path = UserDefaults.standard.string(forKey: Self.sourceArchivesKey) {
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose the folder of publisher source archives (.zip) whose PDFs to show beside the conversions."
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        UserDefaults.standard.set(url.path, forKey: Self.sourceArchivesKey)
        return url
    }

    /// DOI -> archive, indexed once per folder per launch. Scanning
    /// every zip for its \acmDOI takes a moment on first use — a
    /// reviewing aid's price, paid once.
    @ObservationIgnored private var sourceArchiveIndex: [String: URL] = [:]
    @ObservationIgnored private var sourceArchiveIndexedFolder: String?

    private func sourceArchive(for record: EPUBRecord, in archives: [URL]) -> URL? {
        if let direct = archives.first(where: {
            $0.deletingPathExtension().lastPathComponent == record.folder
        }) {
            return direct
        }
        guard let doi = record.doi?.lowercased(), !doi.isEmpty else { return nil }
        let cacheKey = archives.first?.deletingLastPathComponent().path ?? ""
        if sourceArchiveIndexedFolder != cacheKey {
            sourceArchiveIndex = [:]
            for archive in archives {
                guard let reader = try? ZipReader(url: archive) else { continue }
                for name in reader.entryNames
                where name.lowercased().hasSuffix(".tex") && !name.contains("__MACOSX") {
                    guard let data = reader.entry(name) else { continue }
                    let text = String(decoding: data, as: UTF8.self)
                    guard let range = text.range(of: #"\\acmDOI\{([^}]+)\}"#,
                                                 options: .regularExpression) else { continue }
                    let declared = String(text[range].dropFirst("\\acmDOI{".count).dropLast())
                        .trimmingCharacters(in: .whitespaces).lowercased()
                    if declared.contains("/"), sourceArchiveIndex[declared] == nil {
                        sourceArchiveIndex[declared] = archive
                    }
                }
            }
            sourceArchiveIndexedFolder = cacheKey
        }
        return sourceArchiveIndex[doi]
    }

    /// Saves a copy of the book's .epub wherever the reader chooses —
    /// for a colleague, a browser, another reader. The stored file is
    /// copied bit-identically; a record still missing one (mid-launch,
    /// before the migration pass reaches it) packs on the spot.
    func saveCopyOfEPUB(_ record: EPUBRecord) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = record.folder + ".epub"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            try writeEPUBCopy(of: record, to: destination)
        } catch {
            NSSound.beep()
            showNote("Could not save the EPUB: \(error.localizedDescription)")
        }
    }

    /// Opens a listed book by its record id — the selection-driven twin
    /// of `openStoredEPUB`, for the lists.
    func openEPUBRecord(withID id: String) {
        guard let record = epubRecords.first(where: { $0.id == id }) else { return }
        openStoredEPUB(record)
    }

    /// The page (its file path) loading in the Scroll reader, until it
    /// has finished — the document area's spinner follows it.
    var epubLoadingPage: String?

    // MARK: - Bound volumes, read as their articles

    /// Each book's binding, read once from its unpacked package (nil
    /// remembered too). Keyed by folder; forgotten when a book is
    /// unpacked again.
    @ObservationIgnored private var boundVolumes: [String: BoundVolume?] = [:]
    /// Each book's works (the Binder's articles), read once — a library
    /// row's context menu asks on every click of the row. Forgotten with
    /// the binding when a book is unpacked again.
    @ObservationIgnored var epubWorksCache: [String: EPUBWorks?] = [:]
    /// Articles cut out of their volumes' documents, by folder and article.
    @ObservationIgnored private var articleDocCache: [String: LiquidDoc] = [:]

    /// The volume's articles and front and back pages, when the book is
    /// bound from several works; nil for every other book.
    func boundVolume(for record: EPUBRecord) -> BoundVolume? {
        if let known = boundVolumes[record.folder] { return known }
        let volume = BoundVolume.read(inUnpackedFolder: unpackedFolder(for: record))
        boundVolumes[record.folder] = volume
        return volume
    }

    /// The open book's binding — whether it is read whole or one article.
    var openBoundVolume: BoundVolume? {
        guard let book = openEPUB,
              let record = epubRecords.first(where: { $0.folder == book.id }) else { return nil }
        return boundVolume(for: record)
    }

    /// One article of a bound volume, read alone: its own content
    /// document is the whole reading, the volume's address kept, so its
    /// annotations and reading place are the volume's.
    func openArticle(_ article: BoundVolume.Article, of record: EPUBRecord) {
        openStoredEPUB(record)
        guard let whole = openEPUB else { return }
        let content = whole.base.appendingPathComponent(article.file)
        guard FileManager.default.fileExists(atPath: content.path) else { return }
        var reading = OpenEPUB(id: whole.id, title: article.title, content: content,
                               base: whole.base, chapters: [content], nav: nil)
        reading.article = article
        openEPUB = reading
        // Several pieces sharing one document: the reading begins at its own.
        let shared = (boundVolume(for: record)?.articles ?? [])
            .contains { $0.id != article.id && $0.file == article.file }
        pendingReaderFragment = shared ? article.anchor : nil
    }

    /// The open book's article, by its id — the reader's Articles list.
    func openArticle(withID id: String) {
        guard let book = openEPUB,
              let record = epubRecords.first(where: { $0.folder == book.id }),
              let article = boundVolume(for: record)?.articles.first(where: { $0.id == id })
        else { return }
        openArticle(article, of: record)
    }

    /// Back from an article to the whole volume, at the article's place.
    func openWholeVolume() {
        guard let book = openEPUB, let article = book.article,
              let record = epubRecords.first(where: { $0.folder == book.id }) else { return }
        openStoredEPUB(record)
        pendingReaderFragment = article.anchor
    }

    /// An opened EPUB is unread until it has been opened in the reader —
    /// the Files list shows unread records bold. The user's own authored
    /// EPUBs are never unread.
    /// The same test as for a document, straight off the record — every
    /// library row asks it on every redraw, and building a listing
    /// document for each (dates parsed and all) slowed each click.
    func isUnread(_ record: EPUBRecord) -> Bool {
        !authorIdentity.matches(author: record.author) && !readDocumentIDs.contains(record.id)
    }

    // MARK: Inbox

    /// The Inbox's own mark: every book that has been opened, whoever
    /// wrote it. Unread (above) never counts the reader's own work; the
    /// Inbox shows everything that arrived bold until it is opened, own
    /// papers too. Begun from the read marks, so nothing already read
    /// turns bold again.
    private(set) var openedEPUBIDs: Set<String> = {
        if let stored = UserDefaults.standard.stringArray(forKey: "inboxOpenedEPUBs") {
            return Set(stored)
        }
        return Set(UserDefaults.standard.stringArray(forKey: "readDocumentIDs") ?? [])
    }()

    func isUnopened(_ record: EPUBRecord) -> Bool { !openedEPUBIDs.contains(record.id) }

    private func markOpened(_ record: EPUBRecord) {
        guard openedEPUBIDs.insert(record.id).inserted else { return }
        UserDefaults.standard.set(openedEPUBIDs.sorted(), forKey: "inboxOpenedEPUBs")
    }

    /// The Inbox: the most recent arrivals, newest first — everything added
    /// in the last 30 days, and never fewer than the 20 newest.
    var inboxEPUBRecords: [EPUBRecord] {
        let newest = shownEPUBRecords.sorted { $0.openedAt > $1.openedAt }
        let cutoff = Date.now.addingTimeInterval(-30 * 24 * 3600)
        let recent = newest.prefix { $0.openedAt >= cutoff }
        let arrivals = Array(recent.count >= 20 ? recent : newest.prefix(20))
        // A conversation's letters stand together, newest first, where its
        // newest letter arrived — the earlier letters with it, however
        // long ago they came.
        guard arrivals.contains(where: \.isLetter) else { return arrivals }
        var byThread: [String: [EPUBRecord]] = [:]
        for record in newest {
            if let thread = record.letterThread { byThread[thread, default: []].append(record) }
        }
        var placed = Set<String>()
        var out: [EPUBRecord] = []
        for record in arrivals {
            if let thread = record.letterThread {
                guard placed.insert(thread).inserted else { continue }
                out.append(contentsOf: byThread[thread] ?? [record])
            } else {
                out.append(record)
            }
        }
        return out
    }

    /// Whether the Inbox holds anything not yet opened — its sidebar row
    /// stands bold then.
    var inboxHasUnopened: Bool { inboxEPUBRecords.contains { isUnopened($0) } }

    /// A lightweight library document standing for an opened EPUB — metadata
    /// only (no body); the words live in the rendered page.
    private func epubListingDoc(_ record: EPUBRecord) -> LiquidDoc {
        let created = record.dateISO.flatMap(LiquidDoc.parseISO8601) ?? record.openedAt
        return LiquidDoc(format: LiquidDoc.knownFormat, id: record.id, title: record.title,
                         author: record.author, created: created, body: [], links: [], wraps: nil,
                         date: record.dateISO.flatMap(LiquidDate.init(isoString:)),
                         documentType: LiquidDoc.DocumentType.book.rawValue,
                         fileURL: Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true))
    }

    /// What the shelf already holds, snapshotted for the import worker:
    /// enough to spot an unchanged book (keep, no re-unpack) and one
    /// missing its venue or DOI (parse for the fields, off the main
    /// thread).
    nonisolated struct ExistingEPUBInfo: Sendable {
        let contentSubpath: String
        let needsEnrich: Bool
    }

    /// The heavy half of an import, done: unzipped, canonically stored,
    /// metadata read. Pure value — built off the main actor, applied on
    /// it.
    nonisolated struct PreparedEPUBImport: Sendable {
        struct Fresh: Sendable {
            let title: String
            let meta: OrigamiEPUBImporter.PackageMetadata
            let contentSubpath: String
            let originalFilename: String
            /// A transcript's or letter's own facts, when it is one.
            var dialogue: DialogueInfo? = nil
        }
        struct Enrich: Sendable {
            let publication: String?
            let doi: String?
            let authors: [String]
        }
        let folder: String
        let identity: String
        /// Fresh unpack. Nil: the shelf's copy stands (the source was
        /// not newer).
        let fresh: Fresh?
        /// For a kept record missing venue/DOI: the fields, parsed here
        /// so the main thread never pays for the full document.
        let enrich: Enrich?
    }

    private var epubImportSnapshot: [String: ExistingEPUBInfo] {
        var map: [String: ExistingEPUBInfo] = [:]
        for record in epubRecords where map[record.folder] == nil {
            map[record.folder] = ExistingEPUBInfo(
                contentSubpath: record.contentSubpath,
                needsEnrich: record.publication == nil || record.doi == nil)
        }
        return map
    }

    /// Whether an incoming book is a shelf record in other clothes —
    /// the same dc:identifier, the same DOI, or the same title under
    /// the same first author. Empty fields never match.
    nonisolated static func epubDuplicateMatch(
        record: EPUBRecord, title: String,
        meta: OrigamiEPUBImporter.PackageMetadata) -> Bool {
        if let identifier = meta.identifier, !identifier.isEmpty,
           record.packageIdentifier == identifier { return true }
        // A book that names its work and carries another edition
        // identifier is a different edition (§4.3) — a new version of the
        // paper, never a duplicate, however alike title and authors are.
        if meta.work != nil, let identifier = meta.identifier, !identifier.isEmpty,
           let standing = record.packageIdentifier, !standing.isEmpty,
           standing != identifier { return false }
        if let doi = meta.doi, !doi.isEmpty,
           record.doi?.lowercased() == doi.lowercased() { return true }
        let incoming = title.trimmingCharacters(in: .whitespaces).lowercased()
        guard !incoming.isEmpty,
              record.title.trimmingCharacters(in: .whitespaces).lowercased() == incoming
        else { return false }
        let author = (meta.authors.first ?? meta.author ?? "")
            .trimmingCharacters(in: .whitespaces)
        let standing = (record.authorList.first ?? record.author)
            .trimmingCharacters(in: .whitespaces)
        return !author.isEmpty
            && standing.lowercased() == author.lowercased()
    }

    /// The filesystem half of an EPUB import — unzip, canonical copy,
    /// metadata — callable off the main actor, so a batch never freezes
    /// the app. The main-actor half is `applyPreparedImport`.
    nonisolated static func prepareEPUBImport(
        at url: URL, epubsRoot: URL,
        existing: [String: ExistingEPUBInfo]) throws -> PreparedEPUBImport {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        // A stable folder per EPUB identity, so reopening reuses it and two
        // different books never collide.
        let name = url.deletingPathExtension().lastPathComponent
        let identity = LiquidDoc.identityKeyID(inFileName: name) ?? name
        let safe = identity.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        let directory = epubsRoot.appendingPathComponent(safe, isDirectory: true)
        let stored = epubsRoot.appendingPathComponent(safe + ".epub")

        // Already known and still on disk? Keep the existing copy — no
        // re-unpack — unless the source file is newer than the unpacked
        // one: a re-export of the same document (an added figure, a
        // corrected paragraph) must show, so a newer file refreshes.
        if let info = existing[safe] {
            let content = directory.appendingPathComponent(info.contentSubpath)
            let sourceStamp = (try? url.resourceValues(
                forKeys: [.contentModificationDateKey]))?.contentModificationDate
            let unpackedStamp = (try? content.resourceValues(
                forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if FileManager.default.fileExists(atPath: content.path),
               let sourceStamp, let unpackedStamp, sourceStamp <= unpackedStamp {
                // A record from before the canonical store gets its
                // .epub back-filled from the file being opened.
                if !FileManager.default.fileExists(atPath: stored.path),
                   stored.path != url.path {
                    try? FileManager.default.copyItem(at: url, to: stored)
                }
                var enrich: PreparedEPUBImport.Enrich?
                if info.needsEnrich,
                   let result = try? OrigamiEPUBImporter.importDocument(
                       inUnpackedFolder: directory) {
                    enrich = .init(publication: result.publication,
                                   doi: result.doi, authors: result.authors)
                }
                return PreparedEPUBImport(folder: safe, identity: identity,
                                          fresh: nil, enrich: enrich)
            }
        }

        let unpacked = try OrigamiEPUBImporter.unpack(at: url, into: directory)
        // The .epub itself is the canonical store, kept beside the
        // unpacked cache — the document is one self-contained file.
        if stored.path != url.path {
            try? FileManager.default.removeItem(at: stored)
            try? FileManager.default.copyItem(at: url, to: stored)
        }
        // Read OPF + Visual-Meta only — no body parsing.
        let meta = OrigamiEPUBImporter.importMetadata(inUnpackedFolder: directory)
        let contentSubpath = unpacked.content.path
            .replacingOccurrences(of: directory.path + "/", with: "")
        return PreparedEPUBImport(
            folder: safe, identity: identity,
            fresh: .init(title: unpacked.title, meta: meta,
                         contentSubpath: contentSubpath,
                         originalFilename: url.lastPathComponent,
                         dialogue: OrigamiEPUBImporter.dialogueInfo(inUnpackedFolder: directory)),
            enrich: nil)
    }

    /// The main-actor half: folds a prepared import into the shelf.
    /// Batches pass `deferHousekeeping` and persist + rebuild once at
    /// the end, instead of re-encoding the manifest per book.
    @discardableResult
    /// `dedupe: false` for sources that carry their own address and so
    /// answer the question themselves — a capsule's pages share an author
    /// (the host) and often a heading ("Index", a date), which the
    /// title-plus-author gate below would read as the same page twice.
    private func applyPreparedImport(_ prepared: PreparedEPUBImport,
                                     deferHousekeeping: Bool = false,
                                     dedupe: Bool = true,
                                     letter: LetterArrival? = nil) -> EPUBRecord? {
        guard let fresh = prepared.fresh else {
            guard let existing = epubRecords.first(where: { $0.folder == prepared.folder })
            else { return nil }
            guard let enrich = prepared.enrich else { return existing }
            let authors = existing.authors
                ?? (enrich.authors.isEmpty ? nil : enrich.authors)
            let names = authors ?? [existing.author]
            let refreshed = EPUBRecord(id: existing.id, title: existing.title,
                                       author: names.count > 1
                                           ? names.joined(separator: ", ")
                                           : names[0],
                                       authors: authors,
                                       dateISO: existing.dateISO,
                                       folder: existing.folder,
                                       contentSubpath: existing.contentSubpath,
                                       openedAt: existing.openedAt,
                                       publication: enrich.publication ?? "",
                                       doi: existing.doi ?? enrich.doi)
            if let index = epubRecords.firstIndex(where: { $0.id == existing.id }) {
                epubRecords[index] = refreshed
                if !deferHousekeeping { persistEPUBRecords() }
            }
            return refreshed
        }
        let meta = fresh.meta
        var prepared = prepared
        // A letter is its own record, always: the next in its thread,
        // never the newer text of an earlier one.
        var bookID = letter != nil ? prepared.identity : (meta.origamiID ?? prepared.identity)
        // A re-export: the same publication (its package identifier, which
        // Author keeps across exports) under a new filename. It is the
        // book's newer text, never a duplicate — it takes the standing
        // record's place: its folder (which every sidecar keys by — notes,
        // pins, places) and its id, so nothing the reader made is lost.
        // A record shelved before package identifiers were kept has none
        // to compare: when it is the same book by the duplicate gate's
        // measure (DOI, or title under the same first author), the
        // identified export is its newer text too. Skipping it as a
        // duplicate kept the old text forever — the bundled Introduction
        // opened an earlier "Welcome to Origami Text" this way.
        var refreshedFrom: EPUBRecord?
        if letter == nil, let identifier = meta.identifier, !identifier.isEmpty,
           let standing = epubRecords.first(where: {
               !$0.isLetter && $0.packageIdentifier == identifier && $0.folder != prepared.folder
           }) ?? epubRecords.first(where: {
               !$0.isLetter && ($0.packageIdentifier ?? "").isEmpty && $0.folder != prepared.folder
                   && Self.epubDuplicateMatch(record: $0, title: fresh.title, meta: meta)
           }) {
            let root = Self.epubsRoot
            let fm = FileManager.default
            let oldFolder = root.appendingPathComponent(standing.folder, isDirectory: true)
            let newFolder = root.appendingPathComponent(prepared.folder, isDirectory: true)
            try? fm.removeItem(at: oldFolder)
            try? fm.removeItem(at: root.appendingPathComponent(standing.folder + ".epub"))
            if (try? fm.moveItem(at: newFolder, to: oldFolder)) != nil {
                try? fm.moveItem(at: root.appendingPathComponent(prepared.folder + ".epub"),
                                 to: root.appendingPathComponent(standing.folder + ".epub"))
                prepared = PreparedEPUBImport(folder: standing.folder, identity: prepared.identity,
                                              fresh: fresh, enrich: prepared.enrich)
                bookID = standing.id
                refreshedFrom = standing
            }
        }
        // The duplicate gate: the same book under ANOTHER filename
        // must not shelve twice. Identity speaks in order — the
        // package's own dc:identifier, the DOI, then title plus first
        // author. The same folder or bookID is a refresh (below),
        // never a duplicate.
        if dedupe, letter == nil, refreshedFrom == nil, let twin = epubRecords.first(where: { record in
            !record.isLetter && record.folder != prepared.folder && record.id != bookID
                && Self.epubDuplicateMatch(record: record,
                                           title: fresh.title, meta: meta)
        }) {
            // The fresh unpack is surplus: its folder and canonical
            // copy leave, and the standing record answers.
            try? FileManager.default.removeItem(
                at: Self.epubsRoot.appendingPathComponent(prepared.folder))
            try? FileManager.default.removeItem(
                at: Self.epubsRoot.appendingPathComponent(prepared.folder + ".epub"))
            showNote("Already in the library as \u{201C}\(twin.title)\u{201D} — skipped \(fresh.originalFilename)")
            return twin
        }
        // Rows display the authors joined; the Authors view lists
        // the book under each of them.
        let authors = meta.authors
        // A refreshed book keeps its place in time; only a truly
        // new one arrives at the top as just-opened.
        let openedAt = epubRecords.first(where: { $0.folder == prepared.folder })?.openedAt ?? .now
        if let refreshedFrom, refreshedFrom.title != fresh.title {
            showNote("Updated \u{201C}\(refreshedFrom.title)\u{201D} to the newer export, \u{201C}\(fresh.title)\u{201D}")
        }
        var record = EPUBRecord(id: bookID, title: fresh.title,
                                author: authors.count > 1
                                    ? authors.joined(separator: ", ")
                                    : (authors.first ?? meta.author ?? "Unknown"),
                                authors: authors.isEmpty ? nil : authors,
                                dateISO: meta.date, folder: prepared.folder,
                                contentSubpath: fresh.contentSubpath, openedAt: openedAt,
                                publication: meta.publication ?? "",
                                doi: meta.doi,
                                originalFilename: fresh.originalFilename,
                                packageIdentifier: meta.identifier)
        record.letterThread = letter?.thread
        record.letterHash = letter?.fingerprint
        record.dialogue = fresh.dialogue
        epubRecords.removeAll { $0.id == bookID || $0.folder == prepared.folder }
        epubRecords.insert(record, at: 0)
        // A book that answers a To Acquire wish — by DOI, or by title
        // under the same author — fulfils it: the wish is crossed off.
        if letter == nil {
            linkLibraryCopy(record)
            // Into the community folder too, so the headset and the phone
            // have it (9 Dec 2026).
            shareToCommunity(record)
            crossOffAcquisitions(title: fresh.title, authors: authors.isEmpty
                                     ? [meta.author ?? ""] : authors,
                                 doi: meta.doi)
        }
        // A fresh unpack means a new spine — drop the cached one.
        spineCache.removeValue(forKey: prepared.folder)
        boundVolumes.removeValue(forKey: prepared.folder)
        epubWorksCache.removeValue(forKey: prepared.folder)
        articleDocCache = articleDocCache.filter { !$0.key.hasPrefix(prepared.folder + "|") }
        forgetBookChecks(folder: prepared.folder)
        // The reading cache and any prior failure record must both go:
        // a re-imported book deserves a fresh import attempt.
        clearReadingDocFailure(for: prepared.folder)
        clearReadingDocFailure(for: bookID)
        if !deferHousekeeping {
            persistEPUBRecords()
            rebuildEPUBIndex()
        }
        // A meeting or a letter: its series' analysis (the unlabeled ones
        // have a room of their own), beside the EPUBs, for every device.
        if record.dialogue != nil { refreshDialogueAnalyses() }
        return record
    }

    // MARK: - Books into the community folder (9 Dec 2026, Frode)

    /// A book imported on this Mac goes into the community folder as well,
    /// named as the other devices name it, so the headset and the phone
    /// read it too ("it seems like origami text is placing EPUBs into
    /// application support now, not into the community folder"). Never
    /// over a file already there: a book the folder holds — by its own name
    /// or any name that comes to the same book, downloaded or not — is left
    /// as it is. Off the main actor; letters stay private.
    func shareToCommunity(_ record: EPUBRecord) {
        guard record.letterThread == nil, let community = index.folderURL else { return }
        let source = storedEPUBURL(for: record)
        let folder = record.folder
        Task.detached(priority: .utility) {
            _ = Self.copyToCommunity(source: source, folder: folder, community: community)
        }
    }

    /// The books the community folder holds, by folder name: every .epub in
    /// it and its folders, and iCloud's placeholders for those not yet
    /// downloaded.
    nonisolated static func communityBookFolders(in community: URL) -> Set<String> {
        let scoped = community.startAccessingSecurityScopedResource()
        defer { if scoped { community.stopAccessingSecurityScopedResource() } }
        var held = Set<String>()
        guard let walker = FileManager.default.enumerator(at: community, includingPropertiesForKeys: nil,
                                                          options: [.skipsPackageDescendants]) else { return held }
        for case let url as URL in walker {
            var name = url.lastPathComponent
            if name.hasSuffix(".icloud") {
                if name.hasPrefix(".") { name.removeFirst() }
                name = String(name.dropLast(".icloud".count))
            }
            guard name.lowercased().hasSuffix(".epub") else { continue }
            held.insert(EPUBSupersession.folderName(forFileName: String(name.dropLast(".epub".count))))
        }
        return held
    }

    /// The book's .epub copied in as <folder>.epub, unless the folder holds
    /// it already. True when it was copied.
    nonisolated static func copyToCommunity(source: URL, folder: String, community: URL,
                                            held: Set<String>? = nil) -> Bool {
        guard FileManager.default.fileExists(atPath: source.path),
              !(held ?? communityBookFolders(in: community)).contains(folder) else { return false }
        let scoped = community.startAccessingSecurityScopedResource()
        defer { if scoped { community.stopAccessingSecurityScopedResource() } }
        let target = community.appendingPathComponent(folder + ".epub")
        guard !FileManager.default.fileExists(atPath: target.path) else { return false }
        var copied = false
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: target, options: [], error: &coordinationError) { url in
            copied = (try? FileManager.default.copyItem(at: source, to: url)) != nil
        }
        return copied
    }

    /// File ▸ Copy Library to Community Folder…: every book here the
    /// community folder lacks, copied in after saying how many and how
    /// large — they go up to iCloud.
    func copyLibraryToCommunity() {
        guard let community = index.folderURL else {
            let alert = NSAlert()
            alert.messageText = "No Community Folder"
            alert.informativeText = "Choose the community folder first (File ▸ Choose Community Folder…): the headset and the phone read their books from there."
            alert.runModal()
            return
        }
        let held = Self.communityBookFolders(in: community)
        let missing = epubRecords.filter { record in
            record.letterThread == nil && !held.contains(record.folder)
                && FileManager.default.fileExists(atPath: storedEPUBURL(for: record).path)
        }
        guard !missing.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "Every Book Is There"
            alert.informativeText = "The community folder already holds every book in this library."
            alert.runModal()
            return
        }
        let bytes = missing.reduce(Int64(0)) { total, record in
            let size = (try? storedEPUBURL(for: record).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            return total + Int64(size)
        }
        let alert = NSAlert()
        alert.messageText = "Copy \(missing.count) \(missing.count == 1 ? "Book" : "Books") to the Community Folder?"
        alert.informativeText = "\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) in all, uploaded to iCloud so the headset and the phone can read them. Books the folder already holds are left as they are."
        alert.addButton(withTitle: "Copy")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let jobs = missing.map { (storedEPUBURL(for: $0), $0.folder) }
        Task {
            let copied = await Task.detached(priority: .utility) { () -> Int in
                var held = held
                var count = 0
                for (source, folder) in jobs where Self.copyToCommunity(source: source, folder: folder,
                                                                         community: community, held: held) {
                    held.insert(folder)
                    count += 1
                }
                return count
            }.value
            showNote("Copied \(copied) \(copied == 1 ? "book" : "books") to the community folder")
        }
    }

    /// Unpacks an EPUB into the app container (once per identity) and remembers
    /// it in the reader's library, so it appears in the Files list — without
    /// opening it in the reader. Reused by the open path; batches call the
    /// prepare/apply halves themselves so the heavy half runs off-main.
    /// Already-imported, still-unpacked books are reused as-is. Returns the
    /// record, or nil on failure.
    // MARK: - Letters from Author

    /// When each letter file was last handed over, by path.
    @ObservationIgnored private var lettersReceivedAt: [String: Date] = [:]

    /// A letter's arrival: the conversation it belongs to, and its content's
    /// fingerprint.
    struct LetterArrival: Sendable {
        let thread: String
        let fingerprint: String
    }

    /// Whether an EPUB is a letter from Author: its Visual-Meta (or
    /// interaction record) names Author as the software that made it —
    /// "Author for macOS", or the older "Author (macOS)".
    nonisolated static func isAuthorLetter(at url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let zip = try? ZipReader(url: url) else { return false }
        for (suffix, key) in [("visual-meta.json", "visual-meta"), ("origami.json", "origami")] {
            guard let name = zip.entryNames.first(where: { $0.hasSuffix(suffix) }),
                  let data = zip.entry(name),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let generator = (object[key] as? [String: Any])?["generator"] as? String
            else { continue }
            return generator.hasPrefix("Author")
        }
        return false
    }

    /// The package's `dc:type`, lowercased — "transcript", "letter", or nil.
    nonisolated static func packageType(at url: URL) -> String? {
        guard let zip = try? ZipReader(url: url),
              let opfName = zip.entryNames.first(where: { $0.hasSuffix(".opf") }),
              let opf = zip.entry(opfName).map({ String(decoding: $0, as: UTF8.self) }),
              let regex = try? NSRegularExpression(pattern: #"<dc:type[^>]*>\s*([^<]+?)\s*</dc:type>"#),
              let match = regex.firstMatch(in: opf, range: NSRange(opf.startIndex..., in: opf)),
              let range = Range(match.range(at: 1), in: opf)
        else { return nil }
        return opf[range].lowercased()
    }

    /// The letter's thread (its package identifier) and a fingerprint of
    /// its content: every entry but the package record and the container
    /// files, which Author restamps at every send — so the same letter
    /// sent twice fingerprints alike.
    nonisolated static func letterArrival(at url: URL) -> LetterArrival? {
        guard let zip = try? ZipReader(url: url) else { return nil }
        var hasher = SHA256()
        for name in zip.entryNames.sorted()
        where !name.hasSuffix(".opf") && !name.hasPrefix("META-INF/") && name != "mimetype" {
            hasher.update(data: Data(name.utf8))
            if let data = zip.entry(name) { hasher.update(data: data) }
        }
        let fingerprint = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard let opfName = zip.entryNames.first(where: { $0.hasSuffix(".opf") }),
              let opf = zip.entry(opfName).map({ String(decoding: $0, as: UTF8.self) }),
              let regex = try? NSRegularExpression(
                  pattern: #"<dc:identifier[^>]*>\s*([^<]+?)\s*</dc:identifier>"#),
              let match = regex.firstMatch(in: opf, range: NSRange(opf.startIndex..., in: opf)),
              let range = Range(match.range(at: 1), in: opf)
        else { return LetterArrival(thread: "letter:" + fingerprint, fingerprint: fingerprint) }
        return LetterArrival(thread: String(opf[range]), fingerprint: fingerprint)
    }

    /// A letter from Author, received quietly. The file is copied in at
    /// once — Author is sandboxed, and the access its open request lent
    /// may not last — then unpacked and shelved in the background: into
    /// the Inbox, bold until opened, titled as the letter's subject. No
    /// window comes forward and no note shows. A letter whose thread
    /// already holds the same content (Send pressed twice) is not added
    /// again; any other letter of a known thread joins it as the next.
    func receiveLetter(at url: URL) {
        // One open request can reach the app by two doors (the delegate
        // and the scene's URL handler): the same file twice in a moment
        // is one letter.
        let key = url.standardizedFileURL.path
        if let last = lettersReceivedAt[key], Date.now.timeIntervalSince(last) < 5 { return }
        lettersReceivedAt[key] = .now
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("Letters", isDirectory: true)
        try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let held = staging.appendingPathComponent(UUID().uuidString + ".epub")
        let scoped = url.startAccessingSecurityScopedResource()
        let copied = (try? FileManager.default.copyItem(at: url, to: held)) != nil
        if scoped { url.stopAccessingSecurityScopedResource() }
        guard copied else { return }

        let root = Self.epubsRoot
        let snapshot = epubImportSnapshot
        let threads = Set(epubRecords.compactMap { record -> String? in
            guard let thread = record.letterThread, let hash = record.letterHash else { return nil }
            return thread + "|" + hash
        })
        let originalName = url.lastPathComponent
        Task {
            let outcome = await Task.detached(priority: .utility) { () -> (PreparedEPUBImport, LetterArrival?)? in
                defer { try? FileManager.default.removeItem(at: held) }
                // A meeting's transcript is no letter: a re-export of the
                // same meeting is its newer text, as a book's is. It joins
                // the library through the ordinary rules — quietly still.
                if Self.packageType(at: held) == "transcript" {
                    let named = staging.appendingPathComponent(originalName)
                    try? FileManager.default.removeItem(at: named)
                    guard (try? FileManager.default.moveItem(at: held, to: named)) != nil else { return nil }
                    defer { try? FileManager.default.removeItem(at: named) }
                    guard let prepared = try? Self.prepareEPUBImport(
                        at: named, epubsRoot: root, existing: snapshot) else { return nil }
                    return (prepared, nil)
                }
                guard let arrival = Self.letterArrival(at: held),
                      !threads.contains(arrival.thread + "|" + arrival.fingerprint) else { return nil }
                // Each letter its own folder: the thread's short name and
                // the moment it arrived.
                let short = SHA256.hash(data: Data(arrival.thread.utf8))
                    .prefix(6).map { String(format: "%02x", $0) }.joined()
                let stamp = ISO8601DateFormatter.string(
                    from: .now, timeZone: .gmt,
                    formatOptions: [.withYear, .withMonth, .withDay, .withTime])
                let named = staging.appendingPathComponent("letter-\(short)-\(stamp).epub")
                guard (try? FileManager.default.moveItem(at: held, to: named)) != nil else { return nil }
                defer { try? FileManager.default.removeItem(at: named) }
                guard let prepared = try? Self.prepareEPUBImport(
                    at: named, epubsRoot: root, existing: snapshot) else { return nil }
                return (prepared, arrival)
            }.value
            guard let (prepared, arrival) = outcome,
                  applyPreparedImport(prepared, dedupe: arrival == nil, letter: arrival) != nil
            else { return }
            mirrorShelfToCommunityFolder()
        }
    }

    @discardableResult
    func importEPUB(at url: URL, dedupe: Bool = true) -> EPUBRecord? {
        do {
            let prepared = try Self.prepareEPUBImport(
                at: url, epubsRoot: Self.epubsRoot, existing: epubImportSnapshot)
            return applyPreparedImport(prepared, dedupe: dedupe)
        } catch {
            NSSound.beep()
            showNote("Could not read “\(url.lastPathComponent)”: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Scene links (Interatlas and Liquid)

    /// The app that opens Interatlas links: Open Source on an image's
    /// citation recreates the scene there rather than in the browser.
    /// Nil falls back to the system default until Interatlas registers
    /// its universal link domain.
    var interatlasAppPath: String? =
        UserDefaults.standard.string(forKey: "interatlasAppPath") {
        didSet { UserDefaults.standard.set(interatlasAppPath, forKey: "interatlasAppPath") }
    }

    /// The app that opens Liquid view links (Author, or Liquid).
    var liquidAppPath: String? =
        UserDefaults.standard.string(forKey: "liquidAppPath") {
        didSet { UserDefaults.standard.set(liquidAppPath, forKey: "liquidAppPath") }
    }

    /// Opens an Interatlas link where the reader said to. The URL
    /// carries the whole scene; the question is only which door the
    /// app offers. In order: the `interatlas://` scheme once Interatlas
    /// declares one; the chosen app handed the https link; and when the
    /// app declares no way to receive a URL at all — today's Interatlas
    /// — the link goes to the clipboard and the app comes forward,
    /// rather than a dead system alert.
    func openInteratlasLink(_ url: URL) {
        openSceneLink(url, schemedForms: [InteratlasLink.schemed(url)].compactMap { $0 },
                      appPath: interatlasAppPath,
                      cantReceiveNote: "Interatlas can\u{2019}t receive links yet — the scene link is on the clipboard, ready to paste there.")
    }

    /// Opens a figure's own link — the `<a href>` around a figure made
    /// from a view (ORIGAMI-FIGURE-LINKS-SPEC). The href is passed on
    /// untouched and always leaves the app, never the reader's web
    /// view: Liquid's /liquid/ path first (same domain), then
    /// Interatlas by its doors, then the system for anything else —
    /// an `interatlas:` link included.
    func openFigureLink(_ url: URL) {
        if LiquidViewLink.isLiquidViewLink(url) {
            openLiquidViewLink(url)
        } else if InteratlasLink.isInteratlasLink(url) {
            openInteratlasLink(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opens a Liquid view link — Author's 3D view citation on the
    /// same link domain, path /liquid/ — by the same ladder, through
    /// Liquid's own doors (`liquidinfo://`, the old `liquid://`, or
    /// the chosen app).
    func openLiquidViewLink(_ url: URL) {
        openSceneLink(url, schemedForms: LiquidViewLink.schemedForms(url),
                      appPath: liquidAppPath,
                      cantReceiveNote: "That app can\u{2019}t receive links yet — the view link is on the clipboard, ready to paste there.")
    }

    /// Hands a complete scene to Liquid Information as a `.liquidinfo`
    /// file — the road for scenes too large to ride in any URL. The
    /// doors, in order: the chosen app, whatever app is registered for
    /// the file type, and failing both, the file revealed in the
    /// Finder with the truth on the status line — never a click that
    /// does nothing.
    func openLiquidScene(json: String, link: URL) {
        let name = link.pathComponents.last.flatMap { $0.isEmpty ? nil : $0 } ?? "scene"
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(name)
            .appendingPathExtension("liquidinfo")
        do {
            try Data(json.utf8).write(to: fileURL, options: .atomic)
        } catch {
            showNote("Couldn\u{2019}t write the scene file: \(error.localizedDescription)")
            return
        }
        func reveal() {
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            showNote("The scene is too large for a link — it is written as \(fileURL.lastPathComponent) and revealed in the Finder, ready to open in Liquid Information.")
        }
        if let liquidAppPath, FileManager.default.fileExists(atPath: liquidAppPath) {
            NSWorkspace.shared.open([fileURL],
                                    withApplicationAt: URL(fileURLWithPath: liquidAppPath),
                                    configuration: NSWorkspace.OpenConfiguration()) { _, error in
                guard error != nil else { return }
                Task { @MainActor in reveal() }
            }
            return
        }
        if NSWorkspace.shared.urlForApplication(toOpen: fileURL) != nil,
           NSWorkspace.shared.open(fileURL) {
            return
        }
        reveal()
    }

    /// The one ladder every scene-link kind climbs. The chosen app
    /// always wins: an explicit choice outranks whatever app happens
    /// to have claimed a scheme — stale archive builds do, and Launch
    /// Services remembers them. Only without a choice do the schemes'
    /// registered handlers get the link, newest scheme first, and
    /// failing those the browser.
    private func openSceneLink(_ url: URL, schemedForms: [URL], appPath: String?,
                               cantReceiveNote: String) {
        if let appPath, FileManager.default.fileExists(atPath: appPath) {
            openSceneLink(url, schemedForms: schemedForms,
                          withApplicationAt: URL(fileURLWithPath: appPath),
                          cantReceiveNote: cantReceiveNote)
            return
        }
        // Every rung answers or the ladder climbs on: a scheme whose
        // registered app has moved or been deleted (a stale Launch
        // Services memory) fails in silence unless the result is
        // checked.
        for schemed in schemedForms
        where NSWorkspace.shared.urlForApplication(toOpen: schemed) != nil {
            if NSWorkspace.shared.open(schemed) { return }
        }
        if NSWorkspace.shared.open(url) { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        showNote("The link couldn\u{2019}t be opened here — it is on the clipboard, ready to paste.")
    }

    /// The chosen app's own doors, in order: whichever scheme form the
    /// app claims; the https link when Launch Services agrees the app
    /// can take it; and failing both, the link to the clipboard and
    /// the app to the front, with the truth on the status line.
    private func openSceneLink(_ url: URL, schemedForms: [URL],
                               withApplicationAt appURL: URL,
                               cantReceiveNote: String) {
        let appPath = appURL.standardizedFileURL.path
        func claims(_ candidate: URL) -> Bool {
            NSWorkspace.shared.urlsForApplications(toOpen: candidate)
                .contains { $0.standardizedFileURL.path == appPath }
        }
        // The last resort, shared by every failed hand-off: the link
        // onto the clipboard, the app to the front, and the truth on
        // the status line — never a click that does nothing.
        func fallBack() {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
            NSWorkspace.shared.openApplication(at: appURL,
                                               configuration: NSWorkspace.OpenConfiguration())
            showNote(cantReceiveNote)
        }
        // A hand-off's failure arrives in its completion, off the main
        // thread and easy to lose — heard here, it falls back visibly.
        func hand(_ links: [URL]) {
            NSWorkspace.shared.open(links, withApplicationAt: appURL,
                                    configuration: NSWorkspace.OpenConfiguration()) { _, error in
                guard error != nil else { return }
                Task { @MainActor in fallBack() }
            }
        }
        for schemed in schemedForms where claims(schemed) {
            hand([schemed])
            return
        }
        if claims(url) {
            hand([url])
            return
        }
        fallBack()
    }

    /// Records written before every author and the venue were kept carry
    /// only the first author and no publication. One-time, from the
    /// unpacked package on disk: read the full record, remember it, and
    /// never parse again — a non-nil publication ("" when the book names
    /// no venue) marks the record checked.
    /// Moves an opened EPUB to the Trash: its unpacked package leaves
    /// the app container (recoverable from the Trash), the record leaves
    /// the library, and its filing is forgotten. A book open in the
    /// reader closes first.
    func trashEPUB(_ record: EPUBRecord) {
        if openEPUB?.id == record.folder { openEPUB = nil }
        let directory = Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
        try? FileManager.default.trashItem(at: directory, resultingItemURL: nil)
        try? FileManager.default.trashItem(at: storedEPUBURL(for: record),
                                           resultingItemURL: nil)
        try? FileManager.default.removeItem(
            at: ReadingAnalysisStore.fileURL(for: record.id, in: Self.analysesRoot))
        // Remove from community folder so a subsequent scan doesn't re-import it.
        if let communityFolder = index.folderURL {
            let scoped = communityFolder.startAccessingSecurityScopedResource()
            defer { if scoped { communityFolder.stopAccessingSecurityScopedResource() } }
            try? FileManager.default.removeItem(
                at: communityFolder.appendingPathComponent(record.folder + ".epub"))
            // iCloud placeholder: present when the file hasn't been downloaded locally.
            try? FileManager.default.removeItem(
                at: communityFolder.appendingPathComponent("." + record.folder + ".epub.icloud"))
            // Also sweep for files whose identity key maps to this record's
            // folder — catches cases where the user's original filename
            // differs from the identity-safe name the app derives from it.
            if let enumerator = FileManager.default.enumerator(
                at: communityFolder,
                includingPropertiesForKeys: [],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
                for case let url as URL in enumerator
                where url.pathExtension.lowercased() == "epub" {
                    let n = url.deletingPathExtension().lastPathComponent
                    let id = LiquidDoc.identityKeyID(inFileName: n) ?? n
                    let safe = id.replacingOccurrences(of: "/", with: "_")
                                 .replacingOccurrences(of: ":", with: "_")
                    if safe == record.folder {
                        try? FileManager.default.removeItem(at: url)
                    }
                }
            }
        }
        epubRecords.removeAll { $0.id == record.id }
        unfileEPUB(record.id)
        // A gemtext page's retained source and registry entry go with the
        // book. Nothing is lost by forgetting: the id derives from the
        // address, so fetching that capsule page again lands on the same
        // document it always was.
        GemtextStore.forget(documentID: record.id)
        if epubTopOfPile.remove(record.id) != nil {
            UserDefaults.standard.set(epubTopOfPile.sorted(), forKey: "epubTopOfPile")
        }
        if epubSetAsideIDs.remove(record.id) != nil {
            UserDefaults.standard.set(epubSetAsideIDs.sorted(), forKey: "epubSetAside")
        }
        persistEPUBRecords()
        rebuildEPUBIndex()
        showNote("Moved “\(record.title)” to the Trash")
    }

    /// Opens an EPUB in the faithful WebView reader: imports it (unpacking as
    /// needed), then shows paper.html as authored. Opening marks it read.
    func openEPUBFile(at url: URL, revealInLibrary reveal: Bool = false) {
        // The prepare half unzips when the source is newer than the
        // unpack — a freshly re-published book, every time the corpus
        // is patched. Off the main actor, so the double-click answers
        // without a beachball.
        let snapshot = epubImportSnapshot
        let root = Self.epubsRoot
        Task {
            do {
                let prepared = try await Task.detached(priority: .userInitiated) {
                    try Self.prepareEPUBImport(at: url, epubsRoot: root,
                                               existing: snapshot)
                }.value
                guard let record = applyPreparedImport(prepared) else { return }
                openStoredEPUB(record)
                if reveal { revealInLibrary(record) }
                showNote(reveal ? "Added “\(record.title)” to the library" : "Opened “\(record.title)”")
                // The new arrival joins the community folder too, so every
                // device reading it shows the same shelf.
                mirrorShelfToCommunityFolder()
            } catch {
                NSSound.beep()
                showNote("Could not read “\(url.lastPathComponent)”: \(error.localizedDescription)")
            }
        }
    }

    /// Import to Library, from a book the reader is only looking at: the
    /// file joins the shelf through the ordinary door — unpacked into the
    /// app's own store, recorded, mirrored to the community folder — and
    /// opens in the main window as a book of the library's. The look-only
    /// window has done its work and closes behind it.
    func importOpenBook(_ book: OpenEPUB) {
        guard let source = book.sourceFile else {
            NSSound.beep()
            showNote("This book's file is no longer at hand — File ▸ Import… will add it.")
            return
        }
        openEPUBFile(at: source, revealInLibrary: true)
        // The window that showed the look: matched by the unpack folder
        // its delegate holds, which is what the book's id is made from.
        if let index = quickViewWindows.firstIndex(where: {
            "quickview:" + $0.delegate.root.lastPathComponent == book.id
        }) {
            quickViewWindows[index].window.close()
        }
    }

    /// The book the papers list should scroll to and show selected — set
    /// by Import to Library, cleared by the list once it has scrolled.
    var libraryRevealID: String?

    /// A book just added, found at once: the main window comes forward on
    /// the papers list (Library ▸ Papers), with nothing that would hide
    /// the book — no venue focus, no Find text, no Unread-only filter for
    /// a book already read — and the list scrolls to its selected row.
    func revealInLibrary(_ record: EPUBRecord) {
        leaveVenueFocus()
        searchText = ""
        if !isUnread(record) {
            UserDefaults.standard.set(false, forKey: "libraryTimelineUnreadOnly")
        }
        sidebarSelection = .epubsTimeline
        libraryRevealID = record.id
        bringLibraryWindowForward()
    }

    /// Whether a double-clicked EPUB joins the shelf: only when it is
    /// the community's own file or already in the app's store. Symlinks
    /// resolve first — /var and /private/var must read as one place.
    private func epubJoinsLibraryOnOpen(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        if let community = index.folderURL?.standardizedFileURL
            .resolvingSymlinksInPath().path,
           path.hasPrefix(community + "/") { return true }
        return path.hasPrefix(
            Self.epubsRoot.standardizedFileURL.resolvingSymlinksInPath().path + "/")
    }

    /// The quick-view windows now open, each with the delegate that
    /// deletes its temporary unpack when it closes.
    private var quickViewWindows: [(window: NSWindow, delegate: EPUBQuickViewWindowDelegate)] = []

    /// Opens an EPUB to look at, and nothing more: unpacked to a
    /// temporary folder, rendered in its own plain window — no shelf
    /// record, no community mirror, no trace once the window closes.
    func quickViewEPUB(at url: URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("EPUBQuickView-" + UUID().uuidString, isDirectory: true)
        Task {
            // The unzip reads the whole book — off the main actor, so
            // the look-only window rises without a beachball.
            let unpacked: OrigamiEPUBImporter.Unpacked
            let spine: OrigamiEPUBImporter.BookSpine?
            do {
                (unpacked, spine) = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let unpacked = try OrigamiEPUBImporter.unpack(at: url, into: root)
                    return (unpacked, OrigamiEPUBImporter.spine(inUnpackedFolder: root))
                }.value
            } catch {
                NSSound.beep()
                showNote("Could not read “\(url.lastPathComponent)”: \(error.localizedDescription)")
                return
            }
            showQuickView(unpacked: unpacked, spine: spine, root: root, source: url)
        }
    }

    private func showQuickView(unpacked: OrigamiEPUBImporter.Unpacked,
                               spine: OrigamiEPUBImporter.BookSpine?, root: URL,
                               source: URL? = nil) {
        let chapters = (spine?.chapters ?? []).map { root.appendingPathComponent($0) }
        let book = OpenEPUB(id: "quickview:" + root.lastPathComponent,
                            title: unpacked.title,
                            content: unpacked.content,
                            base: root,
                            chapters: chapters.isEmpty ? [unpacked.content] : chapters,
                            nav: spine?.nav.map { root.appendingPathComponent($0) },
                            // The file itself, so the look can become a
                            // keeping: Import to Library acts on this.
                            sourceFile: source)
        let hosting = NSHostingController(
            rootView: EPUBQuickViewScreen(book: book).environment(self))
        let window = NSWindow(contentViewController: hosting)
        window.title = unpacked.title
        window.setContentSize(NSSize(width: 1020, height: 940))
        window.center()
        // The reader's own quick-view size wins thereafter: resize one
        // window and the next opens the same way.
        window.setFrameAutosaveName("EPUBQuickView")
        window.isReleasedWhenClosed = false
        let delegate = EPUBQuickViewWindowDelegate(root: root)
        delegate.onClose = { [weak self, weak window] in
            self?.quickViewWindows.removeAll { $0.window === window }
        }
        window.delegate = delegate
        quickViewWindows.append((window, delegate))
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // A double-click must show the book alone. When the library is
        // not on screen — the app just launched, or it sits in the dock
        // with its window closed — the system may still raise the main
        // window to deliver the open event, on its own schedule; no
        // fixed orderOut can win that race. So WATCH: the moment
        // something makes the library key, it folds. The watch dies on
        // its own, so ⌘L and the dock still win later. A library the
        // reader has open stays — except in the launch moment itself,
        // where the window group's automatic window folds too.
        let libraryVisible = mainNSWindow?.isVisible == true
        if !libraryVisible {
            beginLaunchFoldWatch()
        } else if Date().timeIntervalSince(launchedAt) < 3 {
            mainNSWindow?.orderOut(nil)
            window.makeKeyAndOrderFront(nil)
            beginLaunchFoldWatch()
        }
    }

    /// The one-shot watcher for the launch race: SwiftUI raising the
    /// library over a double-clicked book. Removed after it fires, when
    /// the launch moment passes, or when the reader asks for the library.
    private var launchFoldObserver: NSObjectProtocol?

    private func beginLaunchFoldWatch() {
        guard launchFoldObserver == nil else { return }
        // The library must not get a first frame while the watch stands:
        // transparent, it can appear and become key unseen — the fold
        // orders it out, and only then does its opacity come back.
        mainNSWindow?.alphaValue = 0
        launchFoldObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] note in
            let window = note.object as? NSWindow
            Task { @MainActor in self?.launchRaisedWindow(window) }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            self?.endLaunchFoldWatch()
        }
    }

    /// MainNSWindowCapture found a library window. One library is the
    /// rule: a second one — a restored duplicate from an old session,
    /// or a window the system spawned just to deliver a file open —
    /// closes for good. Hidden-but-alive duplicates were the deep cost
    /// of every open: each carried a full reader that reloaded the
    /// whole book on every navigation.
    func captureMainWindow(_ window: NSWindow) {
        if let main = mainNSWindow, main !== window {
            // The library on screen stays and the newcomer goes. But a
            // tracked library that is hidden — neither on screen nor in
            // the Dock — must not swallow the one just asked for: the
            // hidden one closes and the new one takes its place.
            guard !main.isVisible, !main.isMiniaturized else {
                window.close()
                return
            }
            mainNSWindow = nil
            main.close()
        }
        mainNSWindow = window
        if launchFoldObserver != nil { mainNSWindow?.alphaValue = 0 }
        keepMainWindowInset(window)
        // SwiftUI keeps a closed window object alive, so the weak
        // reference alone never learns of the close — and ⌘L would then
        // "bring back" a window that is gone. Forget it on close, so the
        // next ask opens a fresh one.
        if let mainWindowCloseObserver {
            NotificationCenter.default.removeObserver(mainWindowCloseObserver)
        }
        mainWindowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window,
            queue: .main) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                guard let self, self.mainNSWindow === window else { return }
                self.mainNSWindow = nil
            }
        }
    }

    @ObservationIgnored private var mainWindowCloseObserver: NSObjectProtocol?

    // MARK: - The main window's margin

    @ObservationIgnored private var windowInsetObservers: [NSObjectProtocol] = []

    /// The main window never grows past 80% of its display's width —
    /// a tenth of the screen stays clear at each side, so the desktop
    /// and its other windows remain in reach. Applied by clamping the
    /// frame after a resize, zoom or screen change rather than through
    /// `maxSize`, because AppKit applies `maxSize` to full screen too,
    /// and full screen must still fill the display.
    private func keepMainWindowInset(_ window: NSWindow) {
        windowInsetObservers.forEach(NotificationCenter.default.removeObserver)
        windowInsetObservers = [
            NSWindow.didResizeNotification,
            NSWindow.didChangeScreenNotification,
            NSWindow.didExitFullScreenNotification
        ].map { name in
            NotificationCenter.default.addObserver(
                forName: name, object: window, queue: .main) { [weak window] _ in
                MainActor.assumeIsolated {
                    if let window { Self.clampToInset(window) }
                }
            }
        }
        Self.clampToInset(window)
    }

    private static func clampToInset(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen),
              let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let maxWidth = (visible.width * 0.8).rounded(.down)
        guard window.frame.width > maxWidth + 0.5 else { return }
        var frame = window.frame
        frame.size.width = maxWidth
        // Centred on where it was, then kept inside the inset band.
        frame.origin.x = window.frame.midX - maxWidth / 2
        frame.origin.x = min(max(frame.origin.x, visible.minX + visible.width * 0.1),
                             visible.maxX - visible.width * 0.1 - maxWidth)
        window.setFrame(frame, display: true, animate: false)
    }

    private func launchRaisedWindow(_ window: NSWindow?) {
        guard let window, !quickViewWindows.isEmpty,
              !quickViewWindows.contains(where: { $0.window === window })
        else { return }
        // The library (or, before its capture lands, whatever non-book
        // window the launch raised) CLOSES; the book takes the key back.
        // Closing, not hiding: a hidden window lives on with a full
        // reader inside — they accumulated across sessions, and every
        // open reloaded a book into each of them. ⌘L still works: the
        // weak reference nils on close and a fresh library opens.
        guard window === mainNSWindow || mainNSWindow == nil else { return }
        window.close()
        quickViewWindows.last?.window.makeKeyAndOrderFront(nil)
        endLaunchFoldWatch()
    }

    private func endLaunchFoldWatch() {
        if let launchFoldObserver {
            NotificationCenter.default.removeObserver(launchFoldObserver)
        }
        launchFoldObserver = nil
        // A window the watch left unseen was spawned only to deliver
        // the open event — it closes rather than linger hidden with a
        // live reader inside.
        if let main = mainNSWindow, main.alphaValue == 0 {
            if main.isVisible {
                main.close()
            } else {
                main.alphaValue = 1
            }
        }
    }

    /// The sidebar's Intro button: opens the built-in guide (IntroGuide.swift),
    /// exporting it through the app's own EPUB writer on first use — and again
    /// whenever `introGuideVersion` has moved, so a revised guide replaces the
    /// stale unpack. The document id never changes, so annotations on the
    /// guide survive editions.
    func openIntroGuide() {
        let versionKey = "introGuideVersion"
        if UserDefaults.standard.integer(forKey: versionKey) != Self.introGuideVersion,
           let stale = epubRecords.first(where: { $0.id == Self.introGuideID }) {
            if openEPUB?.id == stale.folder { openEPUB = nil }
            try? FileManager.default.removeItem(
                at: Self.epubsRoot.appendingPathComponent(stale.folder, isDirectory: true))
            try? FileManager.default.removeItem(at: storedEPUBURL(for: stale))
            epubRecords.removeAll { $0.id == stale.id }
            persistEPUBRecords()
        }
        if let record = epubRecords.first(where: { $0.id == Self.introGuideID }) {
            openStoredEPUB(record)
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Introducing Reader.epub")
        do {
            // The guide has no house title: its header is the title alone.
            try OrigamiEPUBExporter.$writesTitleOnly.withValue(true) {
                try OrigamiEPUBExporter.write(doc: Self.introGuideDoc(),
                                              resolve: { _ in nil }, to: url)
            }
        } catch {
            NSSound.beep()
            showNote("Could not write the introduction: \(error.localizedDescription)")
            return
        }
        openEPUBFile(at: url)
        UserDefaults.standard.set(Self.introGuideVersion, forKey: versionKey)
    }

    /// Settings ▸ Open Source: a bundled Markdown document read HERE,
    /// converted to an Origami EPUB on the shelf — never handed to
    /// whatever app owns Markdown. Re-exported when the bundled copy
    /// changes; already-converted copies just open.
    func openBundledSpec(resource: String, title: String) {
        guard let record = bundledDocumentRecord(resource: resource, title: title) else { return }
        openStoredEPUB(record)
    }

    /// A Markdown document shipped inside the app, as a book on the shelf:
    /// converted the first time, again whenever a new build ships a
    /// changed copy (its file date moves), otherwise found where it is.
    /// `id` is its library address — stable, so citations can name it.
    @discardableResult
    func bundledDocumentRecord(resource: String, title: String, id given: String? = nil,
                               quietly: Bool = false) -> EPUBRecord? {
        guard let source = Bundle.main.url(forResource: resource, withExtension: "md") else {
            if !quietly {
                NSSound.beep()
                showNote("The bundled document \(resource).md was not found.")
            }
            return nil
        }
        let id = given ?? "origami-spec-" + resource.lowercased()
        let stampKey = "openSourceDocStamp-" + resource
        let modified = (try? source.resourceValues(
            forKeys: [.contentModificationDateKey]))?
            .contentModificationDate?.timeIntervalSince1970 ?? 0
        if UserDefaults.standard.double(forKey: stampKey) != modified,
           let stale = epubRecords.first(where: { $0.id == id }) {
            removeShelfCopy(stale)
        }
        if let record = epubRecords.first(where: { $0.id == id }) { return record }
        do {
            let imported = try MarkdownImporter.importFile(at: source)
            let doc = LiquidDoc(
                format: LiquidDoc.knownFormat,
                id: id,
                title: imported.title.isEmpty ? title : imported.title,
                author: imported.author ?? "Future Text Lab",
                created: .now,
                body: imported.body,
                links: [],
                wraps: nil,
                fileURL: FileManager.default.temporaryDirectory
                    .appendingPathComponent(id + ".liquid"))
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(title + ".epub")
            try OrigamiEPUBExporter.write(doc: doc, resolve: { _ in nil }, to: url)
            guard let record = importEPUB(at: url) else { return nil }
            UserDefaults.standard.set(modified, forKey: stampKey)
            return record
        } catch {
            if !quietly {
                NSSound.beep()
                showNote("Could not open \(title): \(error.localizedDescription)")
            }
            return nil
        }
    }

    /// A shelf copy removed whole — its unpacked folder, its stored EPUB,
    /// its record — so a newer copy of the same document can replace it.
    private func removeShelfCopy(_ record: EPUBRecord) {
        if openEPUB?.id == record.folder { openEPUB = nil }
        try? FileManager.default.removeItem(
            at: Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true))
        try? FileManager.default.removeItem(at: storedEPUBURL(for: record))
        epubRecords.removeAll { $0.id == record.id }
        persistEPUBRecords()
    }

    // MARK: - The user guide and the introduction, shipped in the app
    //
    // RELEASE NOTE: OrigamiTextUserGuide.md (and Introduction.epub, when
    // present) ship inside the app. Update the guide for every build
    // submitted to the App Store — see RELEASE-CHECKLIST.md.

    /// The user guide's library address. Never change it: a citation to
    /// the guide (the Introduction's, say) names it in its vm-id field.
    static let userGuideID = "origami-text-user-guide"

    /// The user guide, on the shelf — quietly, at launch, so a citation to
    /// it can be followed before anyone has opened it.
    @discardableResult
    func ensureUserGuide() -> EPUBRecord? {
        bundledDocumentRecord(resource: "OrigamiTextUserGuide",
                              title: "Reader User Guide",
                              id: Self.userGuideID, quietly: true)
    }

    /// Help ▸ Origami Text Guide.
    func openUserGuide() {
        guard let record = ensureUserGuide() else {
            NSSound.beep()
            showNote("The user guide is missing from this copy of the app.")
            return
        }
        openStoredEPUB(record)
    }

    /// Intro, at the foot of the sidebar, and the app's first page at
    /// launch: the Introduction written for this release
    /// (Introduction.epub, shipped in the app), replaced on the shelf
    /// whenever a new build ships a changed copy. Until it ships, the
    /// built-in guide (IntroGuide.swift) stands in.
    func openIntroduction() {
        guard let source = Bundle.main.url(forResource: "Introduction", withExtension: "epub") else {
            openIntroGuide()
            return
        }
        let stampKey = "bundledIntroductionStamp"
        let recordKey = "bundledIntroductionRecordID"
        let modified = (try? source.resourceValues(
            forKeys: [.contentModificationDateKey]))?
            .contentModificationDate?.timeIntervalSince1970 ?? 0
        let known = UserDefaults.standard.string(forKey: recordKey)
            .flatMap { id in epubRecords.first { $0.id == id } }
        if let known {
            if UserDefaults.standard.double(forKey: stampKey) == modified {
                openStoredEPUB(known)
                return
            }
            removeShelfCopy(known)
        }
        // Imported from a copy: the app's own bundle is read-only.
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("Introduction.epub")
        try? FileManager.default.removeItem(at: copy)
        do {
            try FileManager.default.copyItem(at: source, to: copy)
        } catch {
            openIntroGuide()
            return
        }
        guard let record = importEPUB(at: copy) else {
            openIntroGuide()
            return
        }
        UserDefaults.standard.set(record.id, forKey: recordKey)
        UserDefaults.standard.set(modified, forKey: stampKey)
        openStoredEPUB(record)
    }

    // MARK: - Cross-document quote links (live + transclusion)

    /// A paragraph the reader should scroll to and flash after the next EPUB
    /// finishes loading — set when a cross-document link is followed.
    var pendingReaderFragment: String?
    /// The quoted words a citation opened with — where the reading lands
    /// when `pendingReaderFragment` names no paragraph it has (3 Dec 2026).
    var pendingReaderQuote: String?

    /// The AI reading standing over the page, if any — Summary or
    /// Issues takes the whole reading area until closed.
    /// Set by the foot bar's AI group; cleared by Close, a mode word,
    /// or opening another book.
    var readingAnalysisKind: ReadingAnalysisKind? {
        didSet {
            if readingAnalysisKind != nil {
                readingOverviewOn = false
                readingReferencesOn = false
            }
        }
    }

    /// Overview standing over the page (OverviewReadingScreen): each
    /// section's heading with its pictures, names, Marked and bold lines,
    /// highlights, comments and citations — Author's Overview for a book.
    /// Set from the foot bar's Outline group or ⌘−; any other reading —
    /// a mode word, a fold, an AI reading, a find-fold — takes it down.
    var readingOverviewOn = false {
        didSet {
            guard readingOverviewOn else { return }
            readingAnalysisKind = nil
            readingReferencesOn = false
            readerFindFoldTerm = nil
            readerFoldLevel = 0
        }
    }

    /// The selection the reading's dot stands for (SelectionContext.swift):
    /// the words, where they end on screen, and what can be done with
    /// them. Set by the Scroll and Horizontal readers; nil hides the dot.
    var selectionContext: SelectionContext?

    /// References standing over the page (ReferencesScreen): the open
    /// document's cited works by title, author or date, or on a map of
    /// who cites whom, each with its standing — retracted, corrected,
    /// open. Set from the foot bar's References word, right of Focus;
    /// any other reading takes it down.
    var readingReferencesOn = false {
        didSet {
            guard readingReferencesOn else { return }
            readingAnalysisKind = nil
            readingOverviewOn = false
            readerFindFoldTerm = nil
            readerFoldLevel = 0
        }
    }

    /// The find-fold: a term clicked in an AI analysis folds the
    /// reading to headings plus the full sentences carrying the words.
    /// Cleared by any mode word, an Outline shape, or closing Find.
    var readerFindFoldTerm: String?

    /// A keyword clicked in an AI analysis: the analysis closes and the
    /// reading returns folded to the find — the document's headings
    /// with the full sentences around every match, each highlighted,
    /// ⌘G stepping through them.
    /// The view the reading stood in when a fold took the page — Scroll
    /// or Horizontal. A fold needs the native flow, so it is hosted in
    /// the (no longer offered) Full Width mode while it stands; leaving
    /// it returns here, never to Full Width.
    var readerModeBeforeFold: EPUBReaderMode?

    /// Notes the view to come back to, as a fold opens. A fold opened
    /// from another fold keeps the first view.
    func rememberModeBeforeFold() {
        guard readerFoldLevel == 0, readerFindFoldTerm == nil, readerModeBeforeFold == nil
        else { return }
        let mode = UserDefaults.standard.string(forKey: "readerMode")
            .flatMap(EPUBReaderMode.init(rawValue:)) ?? .faithful
        readerModeBeforeFold = mode == .horizontal ? .horizontal : .faithful
    }

    /// Back to the view the fold was opened from — Scroll or Horizontal —
    /// landing on the paragraph clicked, when one was. Only the fold's
    /// own host mode is replaced: a mode word chosen meanwhile stands.
    func restoreModeAfterFold(landingOn paragraphID: String? = nil) {
        let back = readerModeBeforeFold ?? .faithful
        readerModeBeforeFold = nil
        let current = UserDefaults.standard.string(forKey: "readerMode")
            .flatMap(EPUBReaderMode.init(rawValue:)) ?? .faithful
        guard current == .scroll else { return }
        if let paragraphID, !paragraphID.isEmpty { pendingReaderFragment = paragraphID }
        UserDefaults.standard.set(back.rawValue, forKey: "readerMode")
    }

    func showFindFold(term: String) {
        readingAnalysisKind = nil
        rememberModeBeforeFold()
        // The fold lives on the native flow, as the Outline group's.
        UserDefaults.standard.set(EPUBReaderMode.scroll.rawValue, forKey: "readerMode")
        readerFindFoldTerm = term
        readerFoldLevel = 1
        // The matches highlight and ⌘G steps them, without the Find bar.
        requestReaderFind(term, showsBar: false)
    }

    // MARK: Stored AI analyses (Regenerate / Remove)

    /// Analyses live beside the unpacked books like annotations do —
    /// one JSON per analyzed book, keyed by the book's address.
    static var analysesRoot: URL {
        epubsRoot.appendingPathComponent("Analyses", isDirectory: true)
    }

    /// The stored analysis of this kind for the book, if one is kept.
    func storedAnalysis(_ kind: ReadingAnalysisKind,
                        forBook book: OpenEPUB) -> StoredReadingAnalysis? {
        ReadingAnalysisStore.load(for: annotationAddress(forBook: book),
                                  in: Self.analysesRoot)[kind.rawValue]
    }

    /// Keeps an analysis, replacing any earlier one of its kind.
    func saveAnalysis(_ kind: ReadingAnalysisKind,
                      result: ReadingAnalysisResult, forBook book: OpenEPUB) {
        let address = annotationAddress(forBook: book)
        var all = ReadingAnalysisStore.load(for: address, in: Self.analysesRoot)
        all[kind.rawValue] = StoredReadingAnalysis(
            text: result.text, names: result.names,
            keywords: result.keywords, created: .now,
            glossary: result.glossary.isEmpty ? nil : result.glossary)
        ReadingAnalysisStore.save(all, for: address, in: Self.analysesRoot)
    }

    /// Remembers which of an analysis's blocks the reader dismissed —
    /// the Issues the reader judged not to be real issues.
    func setAnalysisDismissed(_ dismissed: Set<Int>,
                              kind: ReadingAnalysisKind, forBook book: OpenEPUB) {
        let address = annotationAddress(forBook: book)
        var all = ReadingAnalysisStore.load(for: address, in: Self.analysesRoot)
        guard var entry = all[kind.rawValue] else { return }
        entry.dismissed = dismissed.isEmpty ? nil : dismissed.sorted()
        all[kind.rawValue] = entry
        ReadingAnalysisStore.save(all, for: address, in: Self.analysesRoot)
    }

    /// Deletes an analysis without regenerating it.
    func removeAnalysis(_ kind: ReadingAnalysisKind, forBook book: OpenEPUB) {
        let address = annotationAddress(forBook: book)
        var all = ReadingAnalysisStore.load(for: address, in: Self.analysesRoot)
        all.removeValue(forKey: kind.rawValue)
        ReadingAnalysisStore.save(all, for: address, in: Self.analysesRoot)
    }

    /// A find the AI panel (or any tool) asks the open reading to run.
    /// The reader screen watches the stamp and feeds its own find bar,
    /// so the same term can be asked again.
    struct ReaderFindRequest: Equatable {
        let text: String
        let stamp: Int
        /// Whether the reader shows its Find bar. A find-fold runs the
        /// find without it — its foot already says what it is finding.
        var showsBar = true
    }
    private(set) var readerFindRequest: ReaderFindRequest?

    func requestReaderFind(_ text: String, showsBar: Bool = true) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        // With no book open the words came from the editor: its find bar
        // takes them, as Edit ▸ Find would.
        if openEPUB == nil,
           let textView = NSApp.keyWindow?.firstResponder as? NSTextView, textView.usesFindBar {
            let pasteboard = NSPasteboard(name: .find)
            pasteboard.clearContents()
            pasteboard.setString(trimmed, forType: .string)
            for action in [NSTextFinder.Action.showFindInterface, .setSearchString, .nextMatch] {
                let item = NSMenuItem()
                item.tag = action.rawValue
                textView.performTextFinderAction(item)
            }
            return
        }
        readerFindRequest = ReaderFindRequest(
            text: trimmed, stamp: (readerFindRequest?.stamp ?? 0) + 1, showsBar: showsBar)
    }

    /// Asks the open reading to clear its find — after a find-fold
    /// landing has shown its matches, the highlight fades and the
    /// reading returns to rest. Stamped so repeated asks fire.
    private(set) var readerFindClear = 0
    func requestReaderFindClear() { readerFindClear += 1 }

    /// The Flow display: body text broken into reading lines at sentence
    /// and clause marks. A view choice, never the document's — the View
    /// menu (⌘⇧F) and the bare `f` key toggle the same switch, and it
    /// rests off when the reading moves to another book.
    var flowReading = false

    /// Find in the open book: ⌘F asks for the bar, ⌘G and ⇧⌘G step the
    /// matches. Counters, so repeated asks always land — the reader
    /// screen watches them.
    var readerFindShow = 0
    var readerFindNext = 0
    var readerFindPrevious = 0

    /// ⌘F: the Find field at the foot of the list takes the keyboard.
    /// A counter the field watches; and whether that field is on screen
    /// at all, so ⌘F finds in the book when the list is hidden.
    var listFindFocusRequest = 0
    var listFindBarShown = 0

    func findCommand() {
        if listFindBarShown > 0 {
            listFindFocusRequest += 1
        } else if openEPUB != nil {
            readerFindShow += 1
        }
    }

    /// How far the open book is folded (0 reads whole) — shared between
    /// the foot bar's Outline group and the reading view, so the fold
    /// can be asked for from either presentation. Rests when the
    /// reading moves.
    var readerFoldLevel = 0 {
        didSet {
            if readerFoldLevel > 0 {
                readingOverviewOn = false
                readingReferencesOn = false
            }
        }
    }

    /// The opened EPUB whose address (its Origami id, or the identity of its
    /// unpacked folder) matches — how an `origamitext://open/<address>` link
    /// resolves to a book already in the library.
    func epubRecord(forAddress address: String) -> EPUBRecord? {
        let canonical = LiquidAddress.canonical(address)
        return epubRecords.first { $0.id == canonical }
            ?? epubRecords.first { $0.id == address }
            ?? epubRecords.first { $0.folder == address || $0.folder == canonical }
            ?? epubRecords.first { $0.originalFilename == address }
    }

    /// Follows a cross-document quote link: opens the target book in the
    /// reader and, when the link named a paragraph, scrolls to it once the
    /// page has loaded. The "live" half of a quote link.
    func openEPUB(address: String, fragment: String?, quote: String? = nil) {
        // The user guide ships in the app: a citation to it adds it to the
        // shelf if it is not there yet.
        if epubRecord(forAddress: address) == nil, address == Self.userGuideID {
            ensureUserGuide()
        }
        guard let record = epubRecord(forAddress: address) else {
            showNote("That document is not in your library yet.")
            return
        }
        openStoredEPUB(record)
        // Set after opening: openStoredEPUB clears any stale fragment, and the
        // reader is (re)built reading this one for the book it just opened.
        // A link with no fragment leaves a To Read place standing.
        // The paragraph is checked against the book's own: an id it does
        // not have (or none at all) gives way to the paragraph holding the
        // quoted words; the words also ride along for a reading whose
        // document is still importing (3 Dec 2026).
        var landing = fragment
        if let quote, !quote.isEmpty, let book = self.openEPUB as OpenEPUB?,
           let doc = readingDoc(forBook: book) {
            landing = OrigamiCitation.landingParagraphID(fragment: fragment, quote: quote,
                                                         in: doc.body ?? []) ?? fragment
        }
        pendingReaderQuote = (quote?.isEmpty == false) ? quote : nil
        if let landing, !landing.isEmpty { pendingReaderFragment = landing }
    }

    /// What a book's records add to its authored map: the map's own node
    /// labels, and the views that declare a y-up space. Empty for a
    /// document that is not a library book.
    func authoredMapExtras(for doc: LiquidDoc) -> AuthoredMapExtras {
        guard let record = epubRecord(forAddress: doc.id) else { return AuthoredMapExtras() }
        let base = Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
        // The interaction record owns the map; pre-1.0 books kept it in
        // Visual-Meta — the same order the importer reads.
        let map = [("origami:interaction", "origami.json"), ("origami:visual-meta", "visual-meta.json")]
            .lazy
            .compactMap { properties, name in
                OrigamiEPUBImporter.recordData(inUnpackedFolder: base, properties: properties,
                                               fileName: name)
            }
            .compactMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
            .compactMap { $0["map"] as? [String: Any] }
            .first
        var extras = AuthoredMapExtras()
        for node in (map?["nodes"] as? [[String: Any]]) ?? [] {
            if let id = node["id"] as? String, let label = node["label"] as? String, !label.isEmpty {
                extras.labels[id] = label
            }
        }
        for (index, view) in ((map?["views"] as? [[String: Any]]) ?? []).enumerated() {
            let convention = (view["space"] as? [String: Any])?["convention"] as? String ?? ""
            if convention.lowercased().contains("y-up") {
                extras.yUpViews.insert(view["id"] as? String
                                       ?? view["name"] as? String ?? "View \(index + 1)")
            }
        }
        return extras
    }

    // MARK: Series order

    /// A book's place in its series or collection, when the package says:
    /// EPUB 3's `group-position` refining its `belongs-to-collection`, or
    /// Calibre's `series_index`. Read once per book.
    func seriesPosition(for record: EPUBRecord) -> Double? {
        if let cached = seriesPositionCache[record.folder] { return cached }
        var position: Double?
        let folder = unpackedFolder(for: record)
        let container = (try? String(contentsOf: folder.appendingPathComponent("META-INF/container.xml"),
                                     encoding: .utf8)) ?? ""
        let opfPath = container.range(of: #"full-path="[^"]+""#, options: .regularExpression)
            .map { String(container[$0]).dropFirst(11).dropLast() }.map(String.init) ?? "package.opf"
        if let opf = try? String(contentsOf: folder.appendingPathComponent(opfPath), encoding: .utf8) {
            func first(_ pattern: String) -> String? {
                guard let e = try? NSRegularExpression(pattern: pattern),
                      let m = e.firstMatch(in: opf, range: NSRange(opf.startIndex..., in: opf)),
                      let r = Range(m.range(at: 1), in: opf) else { return nil }
                return String(opf[r]).trimmingCharacters(in: .whitespaces)
            }
            position = first(#"property=["']group-position["'][^>]*>([^<]+)<"#).flatMap(Double.init)
                ?? first(#"name=["']calibre:series_index["'][^>]*content=["']([^"']+)"#).flatMap(Double.init)
        }
        seriesPositionCache[record.folder] = position
        return position
    }
    @ObservationIgnored private var seriesPositionCache: [String: Double?] = [:]

    /// A venue's books in series order when they carry one; otherwise as
    /// they were. Books without a number follow the numbered ones.
    func inSeriesOrder(_ records: [EPUBRecord]) -> [EPUBRecord] {
        let positions = records.map { seriesPosition(for: $0) }
        guard positions.contains(where: { $0 != nil }) else { return records }
        return zip(records, positions).enumerated()
            .sorted { lhs, rhs in
                switch (lhs.element.1, rhs.element.1) {
                case let (a?, b?): return a == b ? lhs.offset < rhs.offset : a < b
                case (.some, nil): return true
                case (nil, .some): return false
                default: return lhs.offset < rhs.offset
                }
            }
            .map { $0.element.0 }
    }

    // MARK: Rendition

    /// How a book asks to be laid out, read once per unpacked folder.
    func rendition(inUnpackedFolder folder: URL) -> OrigamiEPUBImporter.Rendition {
        if let cached = renditionCache[folder.path] { return cached }
        let rendition = OrigamiEPUBImporter.rendition(inUnpackedFolder: folder)
        renditionCache[folder.path] = rendition
        return rendition
    }
    @ObservationIgnored private var renditionCache: [String: OrigamiEPUBImporter.Rendition] = [:]

    /// Clears every per-book fact read from a package — edition,
    /// colophon, profile, cover, layout, series, quote links — so a
    /// re-imported book is read again rather than remembered.
    func forgetBookChecks(folder: String) {
        editionInfoCache.removeValue(forKey: folder)
        colophonCheckCache.removeValue(forKey: folder)
        profileCheckCache.removeValue(forKey: folder)
        seriesPositionCache.removeValue(forKey: folder)
        quoteLinksCache.removeValue(forKey: folder)
        let path = Self.epubsRoot.appendingPathComponent(folder, isDirectory: true).path
        coverCache = coverCache.filter { !$0.key.hasPrefix(path) }
        renditionCache = renditionCache.filter { !$0.key.hasPrefix(path) }
        citedHereCache = nil
    }

    // MARK: Covers

    /// A book's declared cover image, read once per unpacked folder.
    func declaredCover(inUnpackedFolder folder: URL) -> NSImage? {
        let key = folder.path
        if let cached = coverCache[key] { return cached }
        let image = OrigamiEPUBImporter.coverImagePath(inUnpackedFolder: folder)
            .flatMap { NSImage(contentsOf: folder.appendingPathComponent($0)) }
        coverCache[key] = image
        return image
    }
    @ObservationIgnored private var coverCache: [String: NSImage?] = [:]

    // MARK: The profile's own declarations (§16.2, §17.1)

    /// A book's declared profile, set against this reader and against its
    /// records' `describes` — read once and kept.
    func profileCheck(for record: EPUBRecord) -> OrigamiEPUBImporter.ProfileCheck? {
        if let cached = profileCheckCache[record.folder] { return cached }
        let check = OrigamiEPUBImporter.profileCheck(
            inUnpackedFolder: Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true))
        profileCheckCache[record.folder] = check
        return check
    }
    @ObservationIgnored private var profileCheckCache: [String: OrigamiEPUBImporter.ProfileCheck?] = [:]

    // MARK: Per-book checks, read off the main thread

    /// Reads a book's edition, colophon and profile facts — and every
    /// other book's edition, which "a newer edition" needs — in the
    /// background, so opening a book never waits on a library of package
    /// reads. The notice strip redraws when they land.
    func prefetchBookChecks(for record: EPUBRecord) {
        guard !prefetchingChecks.contains(record.folder), !bookChecksReady(for: record) else { return }
        prefetchingChecks.insert(record.folder)
        let root = Self.epubsRoot
        let folders = epubRecords.map(\.folder).filter { editionInfoCache[$0] == nil }
        let folder = record.folder
        Task.detached(priority: .utility) {
            var editions: [String: OrigamiEPUBImporter.EditionInfo?] = [:]
            for other in folders {
                editions[other] = OrigamiEPUBImporter.editionInfo(
                    inUnpackedFolder: root.appendingPathComponent(other, isDirectory: true))
            }
            let base = root.appendingPathComponent(folder, isDirectory: true)
            let colophon = OrigamiEPUBImporter.colophonCheck(inUnpackedFolder: base)
            let profile = OrigamiEPUBImporter.profileCheck(inUnpackedFolder: base)
            await MainActor.run {
                for (key, value) in editions where self.editionInfoCache[key] == nil {
                    self.editionInfoCache[key] = value
                }
                self.colophonCheckCache[folder] = colophon
                self.profileCheckCache[folder] = profile
                self.prefetchingChecks.remove(folder)
                self.bookChecksStamp += 1
            }
        }
    }
    /// Bumped when background book checks land.
    var bookChecksStamp = 0
    @ObservationIgnored private var prefetchingChecks: Set<String> = []

    /// The colophon check when already read — never touching disk.
    func cachedColophonCheck(for record: EPUBRecord) -> OrigamiEPUBImporter.ColophonCheck? {
        _ = bookChecksStamp
        return colophonCheckCache[record.folder] ?? nil
    }

    // "Cited here" is scanned in the background (CitedHere.swift).
    @ObservationIgnored var citedHerePending: String?
    var citedHereStamp = 0

    /// Whether a book's checks are ready to read without touching disk.
    func bookChecksReady(for record: EPUBRecord) -> Bool {
        _ = bookChecksStamp
        return colophonCheckCache[record.folder] != nil && profileCheckCache[record.folder] != nil
            && epubRecords.allSatisfy { editionInfoCache[$0.folder] != nil }
    }

    // MARK: The colophon's self-citation (§8.4)

    /// A book's colophon, set against its metadata — read once and kept.
    func colophonCheck(for record: EPUBRecord) -> OrigamiEPUBImporter.ColophonCheck? {
        if let cached = colophonCheckCache[record.folder] { return cached }
        let check = OrigamiEPUBImporter.colophonCheck(
            inUnpackedFolder: Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true))
        colophonCheckCache[record.folder] = check
        return check
    }
    @ObservationIgnored private var colophonCheckCache: [String: OrigamiEPUBImporter.ColophonCheck?] = [:]

    /// The citation Copy to Cite writes, completed from the book's own
    /// printed self-citation when that agrees with its metadata: the
    /// publisher's bibliographic fields (venue, pages, publisher, ISBN…)
    /// win; the entry's key and Origami's own linking fields stay, so a
    /// paste into Author still finds its way back.
    nonisolated static func bibTeX(_ entry: String, completedFrom colophon: String) -> String {
        guard let mine = BibTeXParser.first(entry),
              let printed = BibTeXParser.first(colophon) else { return entry }
        let bibliographic: Set<String> = ["title", "author", "editor", "year", "month", "journal",
                                          "booktitle", "publisher", "address", "volume", "number",
                                          "pages", "doi", "isbn", "issn", "series", "url", "edition"]
        var fields = mine.fields
        for (name, value) in printed.fields where bibliographic.contains(name.lowercased()) {
            fields[name.lowercased()] = value
        }
        let order = ["title", "author", "year", "booktitle", "journal", "publisher", "pages", "doi"]
        let names = order.filter { fields[$0] != nil } + fields.keys.filter { !order.contains($0) }.sorted()
        let lines = names.map { "  \($0) = {\(fields[$0] ?? "")}" }
        return "@\(printed.type.isEmpty ? mine.type : printed.type){\(mine.key),\n\(lines.joined(separator: ",\n"))\n}"
    }

    // MARK: Editions of a work (§4.3, §6.4)

    /// A book's place among the editions of its work, read from its
    /// package once and kept.
    func editionInfo(for record: EPUBRecord) -> OrigamiEPUBImporter.EditionInfo? {
        if let cached = editionInfoCache[record.folder] { return cached }
        let info = OrigamiEPUBImporter.editionInfo(
            inUnpackedFolder: Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true))
        editionInfoCache[record.folder] = info
        return info
    }
    @ObservationIgnored private var editionInfoCache: [String: OrigamiEPUBImporter.EditionInfo?] = [:]

    /// The library's other editions of this book's work — the same
    /// `dcterms:isVersionOf`, another `dc:identifier` — newest release
    /// first. Empty for a book that names no work.
    func otherEditions(of record: EPUBRecord) -> [EPUBRecord] {
        guard let info = editionInfo(for: record), let work = info.work else { return [] }
        return epubRecords
            .filter { other in
                guard other.folder != record.folder,
                      let otherInfo = editionInfo(for: other), otherInfo.work == work
                else { return false }
                return otherInfo.identifier != info.identifier
            }
            .sorted { (editionInfo(for: $0)?.modified ?? "") > (editionInfo(for: $1)?.modified ?? "") }
    }

    /// A newer edition of this book in the library: one that says it
    /// replaces this edition, one this edition says replaces it, or the
    /// same work released later.
    func newerEdition(of record: EPUBRecord) -> EPUBRecord? {
        guard let info = editionInfo(for: record) else { return nil }
        let mine = info.identifier ?? ""
        let others = otherEditions(of: record)
        if let named = others.first(where: { other in
            let otherInfo = editionInfo(for: other)
            return otherInfo?.replaces.contains(mine) == true
                || info.isReplacedBy.contains(otherInfo?.identifier ?? "\u{0}")
        }) { return named }
        guard let modified = info.modified else { return nil }
        return others.first { (editionInfo(for: $0)?.modified ?? "") > modified }
    }

    /// The reader's annotations on the library's other editions of this
    /// book's work. They attach exactly to those editions; applying them
    /// here is an inference (§6.4), so they are shown apart and labelled,
    /// never mixed with this edition's own.
    func earlierEditionAnnotations(for record: EPUBRecord) -> [(edition: EPUBRecord, annotation: WebAnnotation)] {
        otherEditions(of: record).flatMap { edition in
            AnnotationStore.load(for: edition.id, in: Self.annotationsRoot)
                .map { (edition: edition, annotation: $0) }
        }
    }

    /// A book's durable quote links (§9.6), for its pages: the linking
    /// element, the quoted words, and the link to the target passage.
    /// Read once per book from its semantic record.
    func quoteLinks(forBook book: OpenEPUB) -> [[String: String]] {
        if let cached = quoteLinksCache[book.id] { return cached }
        let links = OrigamiEPUBImporter.recordData(
                inUnpackedFolder: book.base, properties: "origami:visual-meta",
                fileName: "visual-meta.json")
            .flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
            .flatMap { $0["links"] as? [[String: Any]] } ?? []
        let list = links.compactMap { link -> [String: String]? in
            guard let from = link["fromAddress"] as? String, !from.isEmpty,
                  let edition = link["toEdition"] as? String,
                  let target = link["toAddress"] as? String,
                  let url = OrigamiCitation.openURL(edition: edition, address: target)
            else { return nil }
            return ["from": from, "url": url,
                    "quoted": ((link["quotedText"] as? String) ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)]
        }
        quoteLinksCache[book.id] = list
        return list
    }
    @ObservationIgnored private var quoteLinksCache: [String: [[String: String]]] = [:]
    /// Where a library book is unpacked.
    func unpackedFolder(for record: EPUBRecord) -> URL {
        Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
    }
    /// "Cited here" for the open book, by library revision (CitedHere.swift).
    @ObservationIgnored var citedHereCache: (key: String, map: [String: [CitedHere]])?

    /// The transcluded source of a quote link: the plain text of the named
    /// paragraph in the target book, read from its unpacked content document.
    /// The inline-expansion half of a quote link. Nil when the target is not
    /// in the library, or the paragraph cannot be found.
    func transcludedText(forAddress address: String, fragment: String?) -> String? {
        guard let fragment, !fragment.isEmpty,
              let record = epubRecord(forAddress: address) else { return nil }
        let content = Self.epubsRoot
            .appendingPathComponent(record.folder, isDirectory: true)
            .appendingPathComponent(record.contentSubpath)
        guard let html = try? String(contentsOf: content, encoding: .utf8) else { return nil }
        return Self.elementText(in: html, matchingID: fragment)
    }

    /// Pulls the readable text of the block whose `id` or `data-id` is `id`
    /// out of a content document. A pragmatic paragraph-level extractor: it
    /// finds the opening tag carrying the id and returns its content up to the
    /// matching close tag, tags stripped and the common entities decoded.
    private static func elementText(in html: String, matchingIDSuffix id: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: id)
        return elementText(in: html, idPattern: "[^\"]*-\(escaped)")
    }

    private static func elementText(in html: String, matchingID id: String) -> String? {
        elementText(in: html, idPattern: NSRegularExpression.escapedPattern(for: id))
    }

    private static func elementText(in html: String, idPattern: String) -> String? {
        let pattern = "<(p|li|h[1-6]|blockquote|figure|td|th|aside)\\b[^>]*\\b(?:id|data-id)=\"\(idPattern)\"[^>]*>(.*?)</\\1>"
        guard let expression = try? NSRegularExpression(
            pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let match = expression.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let innerRange = Range(match.range(at: 2), in: html) else { return nil }
        let inner = String(html[innerRange])
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#10;", with: "\n")
            .replacingOccurrences(of: "&#160;", with: " ")
            .replacingOccurrences(of: "&nbsp;", with: " ")
        let collapsed = inner.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }.joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }

    /// An endnote's words, found by the id its dagger points at — in the
    /// loaded chapter or any other (Author files endnotes in
    /// backmatter.xhtml; its footnote asides carry their own ids). The
    /// faithful reader unfolds this in place instead of navigating away.
    func endnoteText(inBook book: OpenEPUB, id: String) -> String? {
        let chapters = book.chapters.isEmpty ? [book.content] : book.chapters
        for chapter in chapters {
            guard let html = try? String(contentsOf: chapter, encoding: .utf8),
                  let text = Self.elementText(in: html, matchingID: id) else { continue }
            return Self.withRecording(text, in: html,
                                      idPattern: NSRegularExpression.escapedPattern(for: id), chapter: chapter)
        }
        // A re-exported chaptered book prefixes its ids per chapter
        // (s2-en-1) while the dagger still carries the document's own
        // (en-1) — the suffix bridges the two.
        for chapter in chapters {
            guard let html = try? String(contentsOf: chapter, encoding: .utf8),
                  let text = Self.elementText(in: html, matchingIDSuffix: id) else { continue }
            return Self.withRecording(text, in: html,
                                      idPattern: "[^\"]*-\(NSRegularExpression.escapedPattern(for: id))", chapter: chapter)
        }
        return nil
    }

    /// A spoken note (Author, 26 Nov 2026): its `<audio>` player's words
    /// taken out, the recording's link put in — its file beside the
    /// chapter — for the popup to play.
    private static func withRecording(_ text: String, in html: String, idPattern: String, chapter: URL) -> String {
        let pattern = "<aside\\b[^>]*\\b(?:id|data-id)=\"\(idPattern)\"[^>]*>(.*?)</aside>"
        guard let element = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let match = element.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let innerRange = Range(match.range(at: 1), in: html) else { return text }
        let inner = String(html[innerRange])
        guard let audio = try? NSRegularExpression(pattern: "<audio\\b[^>]*\\bsrc=\"([^\"]+)\"[^>]*>(.*?)</audio>",
                                                   options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let found = audio.firstMatch(in: inner, range: NSRange(inner.startIndex..., in: inner)),
              let srcRange = Range(found.range(at: 1), in: inner) else { return text }
        let src = String(inner[srcRange]).removingPercentEncoding ?? String(inner[srcRange])
        let fallback = Range(found.range(at: 2), in: inner).map { String(inner[$0]) }?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var words = fallback.isEmpty ? text : text.replacingOccurrences(of: fallback, with: "")
        words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        let file = chapter.deletingLastPathComponent().appendingPathComponent(src).standardizedFileURL
        let path = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.path
        return words + (words.isEmpty ? "" : " ") + OrigamiReading.recordingLink(path)
    }

    // MARK: - Glossary of the open book (Show Definition)

    /// The open book's defined concepts, keyed by lowercased name — loaded
    /// lazily from its Visual-Meta (the package's `visual-meta.json`, else
    /// the copy embedded in the content document) and cached per book.
    private var glossaryCache: (bookID: String, byName: [String: (name: String, description: String)])?

    /// The glossary entry the selected text names, if the open book defines
    /// one: the selection is trimmed of whitespace and surrounding
    /// quotes/punctuation and matched case-insensitively against the
    /// concepts' names. Nil when no book is open or the term is not defined.
    /// The definition a glossary link leads to (§7.4): the entry the
    /// link names, told in the concept's own description where the book
    /// has one, else in the printed glossary's words.
    func glossaryDefinition(target: String) -> (name: String, description: String)? {
        guard let book = openEPUB, !target.isEmpty else { return nil }
        if glossaryTargetCache?.bookID != book.id {
            var entries: [String: (name: String, description: String)] = [:]
            let base = book.base
            for chapter in OrigamiEPUBImporter.spine(inUnpackedFolder: base)?.chapters ?? [] {
                guard let xhtml = try? String(contentsOf: base.appendingPathComponent(chapter),
                                              encoding: .utf8) else { continue }
                for entry in OrigamiEPUBImporter.glossaryEntries(inXHTML: xhtml) {
                    entries[entry.id] = (entry.term, entry.definition)
                }
            }
            glossaryTargetCache = (book.id, entries)
        }
        guard let entry = glossaryTargetCache?.byTarget[target] else { return nil }
        return glossaryDefinition(matching: entry.name)
            ?? (entry.description.isEmpty ? nil : entry)
    }
    @ObservationIgnored private var glossaryTargetCache:
        (bookID: String, byTarget: [String: (name: String, description: String)])?

    func glossaryDefinition(matching text: String) -> (name: String, description: String)? {
        guard let book = openEPUB else { return nil }
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "“”\"'‘’.,;:!?()[]"))
            .lowercased()
        guard !key.isEmpty, key.count <= 100 else { return nil }
        if glossaryCache?.bookID != book.id {
            glossaryCache = (book.id, Self.loadGlossary(content: book.content, base: book.base))
        }
        return glossaryCache?.byName[key]
    }

    /// Reads an unpacked book's defined terms, from either carrier: the
    /// Visual-Meta `concepts` (this app's exports — the package's
    /// `visual-meta.json`, else the copy embedded in the content document),
    /// and Author's `origami.json` `glossary` (phrase/entry pairs, next to
    /// the content document).
    private static func loadGlossary(content: URL, base: URL)
        -> [String: (name: String, description: String)] {
        OrigamiEPUBImporter.glossary(content: content, base: base)
    }

    /// Reopens a remembered EPUB from its unpacked folder in the container.
    func openStoredEPUB(_ record: EPUBRecord) {
        // In a window the list of EPUBs folds away as a book opens, so
        // the reading has its width (Frode, 21 Nov 2026); a click on the
        // place brings the list back. Full screen has no list column —
        // its peek steps aside by itself. Without animation: a moving
        // split view over the sidebar's list is the macOS 27 crash.
        if !isFullScreen, !paperListFolded {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { paperListFolded = true }
        }
        pendingReaderFragment = nil   // a plain open scrolls to the top
        pendingReaderQuote = nil
        flowReading = false           // Flow rests when the reading moves
        readerFoldLevel = 0           // and so does the fold
        readingAnalysisKind = nil     // a new book begins on its page
        readingOverviewOn = false     // not in Overview
        readingReferencesOn = false   // nor References
        readerFindFoldTerm = nil      // and without a standing find-fold
        let base = Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
        let content = base.appendingPathComponent(record.contentSubpath)
        guard FileManager.default.fileExists(atPath: content.path) else {
            NSSound.beep()
            showNote("“\(record.title)” is no longer unpacked — open the EPUB file again.")
            return
        }
        // The whole spine, derived once from the unpacked package and then
        // cached — re-reading container.xml + OPF on every selection tap
        // was the main source of list-selection lag.
        let spine = spineCache[record.folder]
            ?? OrigamiEPUBImporter.spine(inUnpackedFolder: base)
        if let spine { spineCache[record.folder] = spine }
        let chapters = (spine?.chapters ?? []).map { base.appendingPathComponent($0) }
        openEPUB = OpenEPUB(id: record.folder, title: record.title, content: content, base: base,
                            chapters: chapters.isEmpty ? [content] : chapters,
                            nav: spine?.nav.map { base.appendingPathComponent($0) })
        markRead(epubListingDoc(record))
        // A To Read book opens where it was marked, on whichever device.
        if let fragment = toReadFragment(for: record) { pendingReaderFragment = fragment }
        markOpened(record)
    }

    // MARK: - Reading positions (where the reader left each book)

    /// Where the reader left a book: the chapter subpath and the scroll
    /// fraction within it. Nil until the book has been read.
    func readingPosition(forFolder folder: String) -> (chapter: String?, fraction: Double)? {
        let stored = UserDefaults.standard.dictionary(forKey: "readingPosition:" + folder)
        let localTime = (stored?["t"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? .distantPast
        // Another device's newer place wins (the community file).
        if let shared = sharedReadingPositions[folder], shared.t > localTime {
            return (shared.chapter, shared.fraction)
        }
        guard let stored else { return nil }
        return (stored["chapter"] as? String, stored["fraction"] as? Double ?? 0)
    }

    /// This Mac's saved places, for the community file.
    func localReadingPositions() -> [String: AnnotationSync.Position] {
        var out: [String: AnnotationSync.Position] = [:]
        for (key, value) in UserDefaults.standard.dictionaryRepresentation()
        where key.hasPrefix("readingPosition:") {
            guard let stored = value as? [String: Any], let t = stored["t"] as? Double else { continue }
            out[String(key.dropFirst("readingPosition:".count))] = .init(
                chapter: stored["chapter"] as? String,
                fraction: stored["fraction"] as? Double ?? 0,
                t: Date(timeIntervalSince1970: t))
        }
        return out
    }

    /// A place in a book the reader marked: chapter, scroll fraction, a
    /// label to know it by, and when.
    struct ReaderBookmark: Codable, Hashable, Identifiable {
        var id = UUID()
        var chapter: String
        var fraction: Double
        var label: String
        var created = Date()
    }

    func bookmarks(forFolder folder: String) -> [ReaderBookmark] {
        _ = bookmarksStamp
        guard let data = UserDefaults.standard.data(forKey: "bookmarks:" + folder),
              let list = try? JSONDecoder().decode([ReaderBookmark].self, from: data) else { return [] }
        return list
    }

    func addBookmark(_ bookmark: ReaderBookmark, forFolder folder: String) {
        var list = bookmarks(forFolder: folder)
        list.append(bookmark)
        saveBookmarks(list, forFolder: folder)
        showNote("Bookmark added")
    }

    func removeBookmark(_ id: UUID, forFolder folder: String) {
        saveBookmarks(bookmarks(forFolder: folder).filter { $0.id != id }, forFolder: folder)
    }

    private func saveBookmarks(_ list: [ReaderBookmark], forFolder folder: String) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: "bookmarks:" + folder)
        }
        bookmarksStamp += 1
    }
    /// Bumped on every bookmark change, so the menus re-read.
    var bookmarksStamp = 0

    func saveReadingPosition(forFolder folder: String, chapter: String, fraction: Double) {
        UserDefaults.standard.set(["chapter": chapter, "fraction": fraction,
                                   "t": Date().timeIntervalSince1970],
                                  forKey: "readingPosition:" + folder)
        scheduleSharedPositionWrite()
    }

    // Sync state (AnnotationSync.swift).
    @ObservationIgnored var syncedAnnotationDates: [String: Date] = [:]
    @ObservationIgnored var sharedReadingPositions: [String: AnnotationSync.Position] = [:]
    @ObservationIgnored var positionWriteTask: Task<Void, Never>?
    static var annotationsRootURL: URL { annotationsRoot }
    func bumpAnnotationsStamp() { annotationsStamp += 1 }

    // MARK: - Annotations (the reader's highlights and comments)

    /// Sidecars live in one folder beside the unpacked books, keyed by book
    /// address, so a re-unpack never loses a reader's notes. The book itself
    /// is never modified — the book is the author's; the annotations are
    /// the reader's.
    static var annotationsRoot: URL {
        epubsRoot.appendingPathComponent("Annotations", isDirectory: true)
    }

    /// Bumped whenever the open book's annotations change, so the reader
    /// repaints its highlights.
    private(set) var annotationsStamp = 0

    /// The address a book's annotations are filed under: its Origami id
    /// when its record is known, else its unpack folder name.
    func annotationAddress(forBook book: OpenEPUB) -> String {
        epubRecords.first { $0.folder == book.id }?.id ?? book.id
    }

    /// Every annotation on the given book, oldest first.
    func annotations(forBook book: OpenEPUB) -> [WebAnnotation] {
        AnnotationStore.load(for: annotationAddress(forBook: book), in: Self.annotationsRoot)
    }

    /// Every annotation save lands here: the store answers false when
    /// the sidecar did not reach the disk — and the reader hears it,
    /// rather than losing notes in silence.
    private func persistAnnotations(_ all: [WebAnnotation], for address: String) {
        let previous = AnnotationStore.load(for: address, in: Self.annotationsRoot)
        if !AnnotationStore.save(all, for: address, in: Self.annotationsRoot) {
            NSSound.beep()
            showNote("The annotation could not be saved to its sidecar.")
            return
        }
        // To the community folder, merged, for the other devices.
        shareAnnotations(all, previous: previous, for: address)
    }

    /// Highlights the selection in the open book.
    func addHighlight(on selection: ReaderSelection) {
        addAnnotation(motivation: WebAnnotation.Motivation.highlighting, note: nil, on: selection)
    }

    /// Attaches the reader's comment to the selection in the open book.
    func addComment(_ note: String, on selection: ReaderSelection) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        addAnnotation(motivation: WebAnnotation.Motivation.commenting, note: trimmed, on: selection)
    }

    /// Stamps one of the reader's judgments (Important, Disagree, …) on
    /// the selection in the open book — a W3C tagging annotation.
    func addTag(_ kind: ReaderAnnotationKind, on selection: ReaderSelection) {
        if kind == .highlight {
            addHighlight(on: selection)
            return
        }
        addAnnotation(motivation: WebAnnotation.Motivation.tagging,
                      note: kind.rawValue, purpose: "tagging", on: selection)
    }

    private func addAnnotation(motivation: String, note: String?,
                               purpose: String? = nil, on selection: ReaderSelection) {
        // Words, or at least a paragraph: a comment made with nothing
        // selected anchors by the element's id alone.
        guard let book = openEPUB,
              !selection.text.isEmpty || selection.fragment?.isEmpty == false
        else { return }
        // The anchoring ladder, most robust first: the enclosing element's
        // stable id, then the exact words with disambiguating context.
        var selectors: [WebAnnotation.Selector] = []
        if let fragment = selection.fragment, !fragment.isEmpty {
            selectors.append(.fragment(value: fragment,
                                       conformsTo: WebAnnotation.fragmentConformsTo))
        }
        if !selection.text.isEmpty {
            selectors.append(.quote(exact: selection.text,
                                    prefix: selection.prefix?.isEmpty == false ? selection.prefix : nil,
                                    suffix: selection.suffix?.isEmpty == false ? selection.suffix : nil))
        }
        let address = annotationAddress(forBook: book)
        let annotation = WebAnnotation(
            motivation: motivation,
            creator: WebAnnotation.Person(name: authorName),
            body: note.map { WebAnnotation.TextualBody(value: $0, purpose: purpose) },
            target: WebAnnotation.Target(source: "origamitext://open/" + address,
                                         selectors: selectors))
        var all = AnnotationStore.load(for: address, in: Self.annotationsRoot)
        all.append(annotation)
        persistAnnotations(all, for: address)
        annotationsStamp += 1
    }

    /// Removes one annotation from the open book's sidecar.
    func removeAnnotation(id: String) {
        guard let book = openEPUB else { return }
        removeAnnotation(id: id, address: annotationAddress(forBook: book))
    }

    /// Removes one annotation from any book's sidecar — how the
    /// cross-document Annotations view deletes.
    func removeAnnotation(id: String, address: String) {
        var all = AnnotationStore.load(for: address, in: Self.annotationsRoot)
        all.removeAll { $0.id == id }
        persistAnnotations(all, for: address)
        annotationsStamp += 1
    }

    // MARK: Annotations across the library

    /// One annotation with the address of the book it targets — the
    /// unit the cross-document Annotations view lists and searches.
    struct LibraryAnnotation: Identifiable, Hashable {
        let annotation: WebAnnotation
        let address: String
        var id: String { annotation.id }

        /// The annotated words, when the annotation quotes any.
        var exact: String? {
            for selector in annotation.target.selectors {
                if case .quote(let exact, _, _) = selector, !exact.isEmpty { return exact }
            }
            return nil
        }

        /// The stable element id the annotation anchors to, when known.
        var fragment: String? {
            for selector in annotation.target.selectors {
                if case .fragment(let value, _) = selector, !value.isEmpty { return value }
            }
            return nil
        }

        /// The fraction through the document, when the annotation
        /// carries a ProgressionSelector — the lists' reading order.
        var progression: Double? {
            for selector in annotation.target.selectors {
                if case .progression(let value) = selector { return value }
            }
            return nil
        }
    }

    /// Sidecar reads are cheap but not free; recomputed only when a
    /// sidecar changes (`annotationsStamp`).
    @ObservationIgnored private var annotationsCache: (stamp: Int, items: [LibraryAnnotation])?

    /// Every annotation across every book, newest first — read from the
    /// JSON-LD sidecars beside the unpacked books.
    var allAnnotations: [LibraryAnnotation] {
        if let cached = annotationsCache, cached.stamp == annotationsStamp {
            return cached.items
        }
        let items = AnnotationStore.loadAll(in: Self.annotationsRoot)
            .flatMap { address, list in
                list.map { LibraryAnnotation(annotation: $0, address: address) }
            }
            .sorted { $0.annotation.created > $1.annotation.created }
        annotationsCache = (annotationsStamp, items)
        return items
    }

    /// Opens the annotated book at the annotation's own paragraph.
    func openAnnotation(_ item: LibraryAnnotation) {
        openEPUB(address: item.address, fragment: item.fragment)
    }

    // MARK: - The native reading styles' document

    /// The open book as a structured Origami document — the body the
    /// native reading styles (Scroll, Horizontal, Focus, Outline,
    /// Transcript) read, re-imported from the unpacked package and
    /// cached per book. Nil when the package cannot be read back or is
    /// still loading (the background import posts back to the main actor,
    /// so observing views re-render automatically when it arrives).
    /// The last few books read, newest last — switching back and forth
    /// between two open books must not re-import on every switch.
    private var readingDocCache: [(bookID: String, doc: LiquidDoc)] = []
    private static let readingDocCacheLimit = 3
    /// The book whose structured import is currently running in background,
    /// so a second call from a re-render doesn't spawn a second task.
    private var readingDocImporting: String?
    /// Books that failed to import — never retried, so a bad EPUB can't
    /// spin the app with rapid-fire failing tasks triggered by re-renders.
    private var readingDocFailed: Set<String> = []

    private func cacheReadingDoc(_ doc: LiquidDoc, for bookID: String) {
        readingDocCache.removeAll { $0.bookID == bookID }
        readingDocCache.append((bookID, doc))
        if readingDocCache.count > Self.readingDocCacheLimit {
            readingDocCache.removeFirst(readingDocCache.count - Self.readingDocCacheLimit)
        }
    }

    /// ⌘− and the reader's pinch-in: the open book folded into its
    /// Overview — headings with each section's first sentence, Marked
    /// lines, and concepts — the same move as the foot bar's Overview
    /// word, from any mode. Never a popup: false when no book is open
    /// or its structure will not read, and then nothing happens at all.
    @discardableResult
    func foldOpenReadingIntoOverview() -> Bool {
        guard let book = openEPUB, readingDoc(forBook: book) != nil else { return false }
        // ⌘− and pinching in open the Overview — Author's, section by
        // section with its pictures — where they folded to the concepts
        // before; one thing is called Overview.
        readingOverviewOn = true
        return true
    }

    /// How many numbered references the import read from a plain book's
    /// own References list — from what is already in memory, never by
    /// importing, so a page can ask while it draws.
    func numberedReferenceCount(forBook book: OpenEPUB) -> Int {
        let doc = readingDocCache.last(where: { $0.bookID == book.id })?.doc
            ?? epubIndexMemo[book.id]?.doc
        return NumberedReferences.count(in: doc)
    }

    /// The library folder and unpacked place of the book a reading's
    /// document was read from — nil for one from no library EPUB. Lookup
    /// only: nothing is imported.
    func bookPlace(forDocID id: String) -> (folder: String, base: URL)? {
        let folder = readingDocCache.last(where: { $0.doc.id == id })?.bookID
            ?? articleDocCache.first(where: { $0.value.id == id })
                .flatMap { $0.key.split(separator: "|").first.map(String.init) }
            ?? epubRecords.first(where: { $0.id == id })?.folder
        guard let folder, let record = epubRecords.first(where: { $0.folder == folder }) else { return nil }
        return (folder, unpackedFolder(for: record))
    }

    func readingDoc(forBook book: OpenEPUB) -> LiquidDoc? {
        // An article alone reads its own paragraphs, cut out of the
        // whole volume's document.
        if let article = book.article {
            var whole = book
            whole.article = nil
            let key = book.id + "|" + article.id
            if let cached = articleDocCache[key] { return cached }
            guard let volumeDoc = readingDoc(forBook: whole),
                  let record = epubRecords.first(where: { $0.folder == book.id }),
                  let bound = boundVolume(for: record) else { return nil }
            let doc = bound.document(for: article, in: volumeDoc)
            articleDocCache[key] = doc
            return doc
        }
        if let cached = readingDocCache.last(where: { $0.bookID == book.id }) {
            return cached.doc
        }
        // The index build already imported this book — reuse its work
        // when the content is still the same, and the page opens with
        // no import at all.
        let record = epubRecords.first { $0.folder == book.id }
        if let entry = epubIndexMemo[book.id],
           entry.stamp == Self.contentStamp(forUnpackedFolder: book.base, record: record) {
            cacheReadingDoc(entry.doc, for: book.id)
            return entry.doc
        }
        // A previously failed import is not retried; the faithful WebView
        // rendering stays up instead. The user can force a fresh attempt
        // by closing and re-opening the file.
        guard !readingDocFailed.contains(book.id) else { return nil }
        // Avoid starting a second import while one is already in flight
        // for the same book (SwiftUI re-renders during the task gap).
        guard readingDocImporting != book.id else { return nil }
        readingDocImporting = book.id
        let base = book.base
        let bookID = book.id
        Task.detached(priority: .userInitiated) { [weak self] in
            let stamp = Self.contentStamp(forUnpackedFolder: base, record: record)
            let result = try? OrigamiEPUBImporter.importDocument(inUnpackedFolder: base)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.readingDocImporting = nil
                if let result {
                    let doc = Self.structuredDoc(from: result, record: record,
                                                 fallbackID: bookID, base: base)
                    self.unreadableChapters[bookID] = result.unreadableDocuments.count
                    self.cacheReadingDoc(doc, for: bookID)
                    // The index build reuses this import too.
                    self.memoizeIndexEntry(EPUBIndexEntry(stamp: stamp, doc: doc), for: bookID)
                } else {
                    self.readingDocFailed.insert(bookID)
                }
            }
        }
        return nil
    }

    /// Chapters of a book the reading styles could not read, by book id —
    /// reported above the reading rather than dropped silently.
    var unreadableChapters: [String: Int] = [:]

    /// Clears any cached failure for `bookID` so the next `readingDoc` call
    /// can make a fresh import attempt. Call when the EPUB file is re-opened
    /// or re-imported so a previously bad package gets another chance.
    func clearReadingDocFailure(for bookID: String) {
        readingDocFailed.remove(bookID)
        readingDocCache.removeAll { $0.bookID == bookID }
        epubIndexMemo.removeValue(forKey: bookID)
        epubIndexMemoOrder.removeAll { $0 == bookID }
    }

    /// The full structured document standing for an unpacked book — the
    /// package's import result joined with the shelf record's metadata.
    /// Shared by the reader (`readingDoc`) and by the view modules'
    /// index (`rebuildEPUBIndex`).
    nonisolated static func structuredDoc(
        from result: OrigamiEPUBImporter.ImportResult,
        record: EPUBRecord?, fallbackID: String, base: URL) -> LiquidDoc {
        let address = record?.id ?? result.origamiID ?? fallbackID
        let created = (record?.dateISO ?? result.date).flatMap(LiquidDoc.parseISO8601)
            ?? record?.openedAt ?? .now
        var doc = LiquidDoc(format: LiquidDoc.knownFormat,
                            id: address,
                            title: result.title,
                            author: result.author ?? record?.author ?? "Unknown",
                            created: created,
                            body: result.body,
                            links: result.links,
                            wraps: nil,
                            fileURL: base)
        doc.date = (record?.dateISO ?? result.date).flatMap(LiquidDate.init(isoString:))
        doc.documentType = LiquidDoc.DocumentType.book.rawValue
        doc.subtitle = result.subtitle
        doc.publication = result.publication ?? record?.publication
        doc.journal = result.journal
        doc.affiliations = result.affiliations
        doc.acmReference = result.acmReference
        doc.authorORCIDs = result.authorORCIDs
        doc.authorEmails = result.authorEmails
        doc.authorAffiliations = result.authorAffiliations
        doc.license = result.license
        doc.licenseURI = result.licenseURI
        doc.authors = result.authors
        doc.abstract = result.abstract
        doc.keywords = result.keywords
        doc.isbn = result.isbn
        doc.ccsConcepts = result.ccsConcepts
        // The DOI travels too — the ACM rendering prints it (\\acmDOI),
        // and without it the rights block and reference line lose it.
        doc.doi = result.doi
        doc.concepts = result.concepts
        doc.layouts = result.layouts
        doc.mapConnections = result.mapConnections
        doc.references = result.references
        doc.tables = result.tables
        doc.assets = result.assets
        doc.language = result.language
        doc.forms = result.forms
        doc.authorForms = result.authorForms
        doc.bibliographyConventions = result.bibliographyConventions
        return doc
    }

    /// One built book, reusable across rebuilds: the structured doc and
    /// the stamp of the content it was read from.
    struct EPUBIndexEntry: Sendable {
        let stamp: String
        let doc: LiquidDoc
    }

    /// The last build's work, by shelf folder — a book whose content
    /// has not changed is never re-imported. Shares the docs the index
    /// holds (value types), so the memo costs no second copy.
    @ObservationIgnored private var epubIndexMemo: [String: EPUBIndexEntry] = [:]
    /// Insertion order for the memo — the oldest book falls out when the
    /// memo passes its cap, so a long session never hoards every doc.
    @ObservationIgnored private var epubIndexMemoOrder: [String] = []
    private static let epubIndexMemoCap = 24

    private func memoizeIndexEntry(_ entry: EPUBIndexEntry, for bookID: String) {
        if epubIndexMemo[bookID] == nil { epubIndexMemoOrder.append(bookID) }
        epubIndexMemo[bookID] = entry
        while epubIndexMemoOrder.count > Self.epubIndexMemoCap {
            epubIndexMemo.removeValue(forKey: epubIndexMemoOrder.removeFirst())
        }
    }

    /// A cheap identity for a book's content: the content document's
    /// modification date and size (the unpacked folder's own when a
    /// foreign layout carries no content/paper.html), joined with the
    /// shelf record's identity so a record change also re-imports.
    nonisolated private static func contentStamp(forUnpackedFolder base: URL,
                                                 record: EPUBRecord?) -> String {
        let content = base.appendingPathComponent("content/paper.html")
        let target = FileManager.default.fileExists(atPath: content.path) ? content : base
        let values = try? target.resourceValues(
            forKeys: [.contentModificationDateKey, .fileSizeKey])
        let date = values?.contentModificationDate?.timeIntervalSinceReferenceDate ?? 0
        let size = values?.fileSize ?? 0
        // The notes' transcripts are part of the built book too.
        let transcripts = (try? base.appendingPathComponent(NoteTranscripts.fileName)
            .resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate?.timeIntervalSinceReferenceDate ?? 0
        return "\(date):\(size):\(record?.id ?? ""):\(record?.dateISO ?? ""):\(transcripts)"
    }

    /// Rebuilds the view modules' index from the EPUB shelf: every
    /// opened book as a structured document — the Visual-Meta metadata,
    /// headings, concepts, citations, references, and the typed links
    /// between books. Runs in the background; only books whose content
    /// changed since the last build re-import (a community-folder
    /// refresh of N books once cost N full-library rebuilds); requests
    /// coalesce over a short window and a newer rebuild stops an older
    /// one mid-flight, not just at the finish line.
    private var epubIndexGeneration = 0
    @ObservationIgnored private var epubIndexDebounce: Task<Void, Never>?
    func rebuildEPUBIndex() {
        epubIndexGeneration += 1
        let generation = epubIndexGeneration
        epubIndexDebounce?.cancel()
        epubIndexDebounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.startEPUBIndexBuild(generation: generation)
        }
    }

    private func startEPUBIndexBuild(generation: Int) {
        guard generation == epubIndexGeneration else { return }
        let records = epubRecords
        let root = Self.epubsRoot
        let memo = epubIndexMemo
        Task.detached(priority: .utility) { [weak self] in
            var docs: [LiquidDoc] = []
            var built: [String: EPUBIndexEntry] = [:]
            for record in records {
                guard let self else { return }
                // A newer rebuild supersedes this one now, not after
                // the remaining imports have burned their CPU.
                let superseded = await MainActor.run {
                    generation != self.epubIndexGeneration
                }
                if superseded { return }
                let base = root.appendingPathComponent(record.folder, isDirectory: true)
                let stamp = Self.contentStamp(forUnpackedFolder: base, record: record)
                if let cached = memo[record.folder], cached.stamp == stamp {
                    docs.append(cached.doc)
                    built[record.folder] = cached
                    continue
                }
                guard let result = try? OrigamiEPUBImporter.importDocument(
                    inUnpackedFolder: base) else { continue }
                let doc = Self.structuredDoc(from: result, record: record,
                                             fallbackID: record.folder, base: base)
                docs.append(doc)
                built[record.folder] = EPUBIndexEntry(stamp: stamp, doc: doc)
            }
            let finished = docs
            let entries = built
            await MainActor.run { [weak self] in
                guard let self, generation == self.epubIndexGeneration else { return }
                self.epubIndexMemo = entries
                self.index.setEPUBDocuments(finished)
                self.transcribeNoteRecordings(finished)
            }
        }
    }

    /// Recordings in the notes of books exported before Author wrote
    /// their words in (10 Dec 2026): transcribed on this device, quietly,
    /// after the shelf is built; a book that gains words is built again,
    /// so every Find and search reads what its notes say
    /// (NoteTranscripts).
    @ObservationIgnored private var noteTranscription: Task<Void, Never>?
    private func transcribeNoteRecordings(_ docs: [LiquidDoc]) {
        guard noteTranscription == nil else { return }
        noteTranscription = Task.detached(priority: .background) { [weak self] in
            var changed: [String] = []
            for doc in docs {
                let folder = doc.fileURL
                let paths = NoteTranscripts.pending(in: doc, folder: folder)
                guard !paths.isEmpty else { continue }
                if await NoteTranscripts.transcribe(paths, in: folder) {
                    changed.append(folder.lastPathComponent)
                }
            }
            let books = changed
            await MainActor.run {
                guard let self else { return }
                self.noteTranscription = nil
                guard !books.isEmpty else { return }
                self.forgetBuiltBooks(books)
                self.rebuildEPUBIndex()
            }
        }
    }

    /// Books whose built copies are out of date: the reading's cached
    /// import goes, so the next open reads the book afresh.
    private func forgetBuiltBooks(_ books: [String]) {
        readingDocCache.removeAll { books.contains($0.bookID) }
    }

    /// The document the citation card reads: the full structured import,
    /// or — for a book whose content document will not parse (older
    /// exports predating the well-formedness check) — the Visual-Meta
    /// citation pool alone, abstracts folded in.
    /// Opens the library book a citation names, when it names one: the
    /// reference's `vm-id`, or an `origamitext://open/<address>` url —
    /// the way an Introduction cites the bundled user guide. True when a
    /// book opened; false leaves the click to the citation card.
    @discardableResult
    func openCitedLibraryBook(key: String, in doc: LiquidDoc?) -> Bool {
        // The record's vm-id first (<to>#<para>), the url's paragraph
        // when the vm-id names only the book, the book found by its file
        // name when its id is not on the shelf, and the quoted words
        // landing the reading when the paragraph's id is gone (3 Dec 2026).
        guard let reference = doc?.references.first(where: { $0.id == key }),
              let fields = BibTeXParser.first(reference.bibtex)?.fields,
              let target = OrigamiCitation.openTarget(bibtexFields: fields) else { return false }
        var address = target.to
        if epubRecord(forAddress: address) == nil, address != Self.userGuideID,
           let file = target.sourceFile, let record = epubRecord(forAddress: file) {
            address = record.id
        }
        guard epubRecord(forAddress: address) != nil || address == Self.userGuideID else { return false }
        openEPUB(address: address, fragment: target.fragment, quote: target.quote)
        // From a look-only window the book opens in the main window,
        // which comes forward to show it.
        bringLibraryWindowForward()
        return true
    }

    func citationCardDoc(forBook book: OpenEPUB) -> LiquidDoc? {
        if let doc = readingDoc(forBook: book) { return doc }
        let visualMetaData = OrigamiEPUBImporter.recordData(
                inUnpackedFolder: book.base, properties: "origami:visual-meta",
                fileName: "visual-meta.json")
            ?? (try? String(contentsOf: book.content, encoding: .utf8))
                .flatMap(OrigamiEPUBImporter.embeddedVisualMeta(in:))
        guard let visualMetaData,
              let object = (try? JSONSerialization.jsonObject(with: visualMetaData))
                  as? [String: Any]
        else { return nil }
        let pool = OrigamiEPUBImporter.citationPool(fromVisualMeta: object)
        guard !pool.references.isEmpty else { return nil }
        var doc = LiquidDoc(format: LiquidDoc.knownFormat, id: book.id, title: book.title,
                            author: "", created: .now, body: [], links: [], wraps: nil,
                            fileURL: book.base)
        doc.references = pool.references
        return doc
    }

    // MARK: Annotations for the native reader (doc-based, same sidecars)

    /// The document's annotations — the same sidecar the WebView reader
    /// writes, keyed by the book's address (`doc.id`).
    func annotations(for doc: LiquidDoc) -> [WebAnnotation] {
        _ = annotationsStamp
        return AnnotationStore.load(for: doc.id, in: Self.annotationsRoot)
    }

    func addHighlight(to doc: LiquidDoc, paragraphID: String, exact: String? = nil) {
        let annotation = WebAnnotation(
            motivation: WebAnnotation.Motivation.highlighting,
            target: AnnotationAnchor.target(in: doc, paragraphID: paragraphID, exact: exact))
        appendAnnotation(annotation, for: doc)
    }

    /// Stamps one of the reader's judgments on a paragraph (or its
    /// selected words) in a native reading — the tagging twin of
    /// `addHighlight(to:paragraphID:exact:)`.
    func addTag(_ kind: ReaderAnnotationKind, to doc: LiquidDoc,
                paragraphID: String, exact: String? = nil) {
        if kind == .highlight {
            addHighlight(to: doc, paragraphID: paragraphID, exact: exact)
            return
        }
        let annotation = WebAnnotation(
            motivation: WebAnnotation.Motivation.tagging,
            creator: WebAnnotation.Person(name: authorName),
            body: WebAnnotation.TextualBody(value: kind.rawValue, purpose: "tagging"),
            target: AnnotationAnchor.target(in: doc, paragraphID: paragraphID, exact: exact))
        appendAnnotation(annotation, for: doc)
    }

    func addComment(_ text: String, to doc: LiquidDoc, paragraphID: String,
                    exact: String? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let annotation = WebAnnotation(
            motivation: WebAnnotation.Motivation.commenting,
            body: WebAnnotation.TextualBody(value: trimmed),
            target: AnnotationAnchor.target(in: doc, paragraphID: paragraphID,
                                            exact: exact))
        appendAnnotation(annotation, for: doc)
    }

    /// A note written on the page itself — a ctrl-click where no
    /// paragraph is. It targets the whole document (no selectors); its
    /// standing place travels IN the annotation, as the sidecar's
    /// origami:placement extension — anchored to the nearest stable
    /// element, so it survives resizes and other Macs alike.
    func addMarginNote(_ text: String, to doc: LiquidDoc,
                       placement: WebAnnotation.Placement) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var annotation = WebAnnotation(
            motivation: WebAnnotation.Motivation.commenting,
            creator: WebAnnotation.Person(name: authorName),
            body: WebAnnotation.TextualBody(value: trimmed),
            target: WebAnnotation.Target(source: "origamitext://open/" + doc.id,
                                         selectors: []))
        annotation.placement = placement
        appendAnnotation(annotation, for: doc)
    }

    /// Moves a page note's standing place — into the sidecar, where it
    /// travels with the annotation.
    func setNotePlacement(_ placement: WebAnnotation.Placement,
                          for annotation: WebAnnotation, in doc: LiquidDoc) {
        var all = AnnotationStore.load(for: doc.id, in: Self.annotationsRoot)
        guard let index = all.firstIndex(where: { $0.id == annotation.id }) else { return }
        all[index].placement = placement
        all[index].modified = .now
        persistAnnotations(all, for: doc.id)
        annotationsStamp += 1
    }

    /// The notes standing on a document's page — written annotations
    /// anchored to the document as a whole, not to any paragraph. (The
    /// document annotation also targets the whole document, but is a
    /// "describing" annotation, not a page note.)
    func marginNotes(for doc: LiquidDoc) -> [WebAnnotation] {
        annotations(for: doc).filter {
            ($0.target.selectors.isEmpty && $0.body?.value.isEmpty == false
                && $0.motivation == WebAnnotation.Motivation.commenting)
                // A floated quote stands as a slip too — the same
                // annotation visionOS shows free in the room.
                || $0.float != nil
        }
    }

    /// Float, from the selection menu: the words become a highlighting
    /// annotation carrying a standing place — a quote slip on this
    /// page, and a free billboarded card in the visionOS room.
    func floatSelection(_ text: String, in doc: LiquidDoc,
                        placement: WebAnnotation.Placement? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var annotation = WebAnnotation(
            motivation: WebAnnotation.Motivation.highlighting,
            creator: WebAnnotation.Person(name: authorName),
            body: nil,
            target: WebAnnotation.Target(
                source: "origamitext://open/" + doc.id,
                selectors: [.quote(exact: trimmed, prefix: nil, suffix: nil)]))
        annotation.float = WebAnnotation.FloatPosition(x: 0, y: 1.35, z: -0.9)
        // The standing place the caller measured — the gutter beside
        // the lifted words — or, unmeasured, absolute page coordinates
        // clear of the header, where the slip is seen at once.
        annotation.placement = placement
            ?? WebAnnotation.Placement(near: nil, dx: 160, dy: 300)
        appendAnnotation(annotation, for: doc)
    }

    // MARK: The document annotation (one note on the whole document)

    /// The reader's annotation on the document as a whole — a W3C
    /// "describing" annotation with no selectors. One per book: the
    /// reading header's pill fills when it exists, and the book lists
    /// print it beneath the author's name. An article of a bound volume
    /// keeps its own in the volume's sidecar (BoundVolume
    /// .documentNoteTarget) — the headset's documentNote is the sibling.
    func documentAnnotation(forAddress address: String) -> WebAnnotation? {
        _ = annotationsStamp
        let target = BoundVolume.documentNoteTarget(for: address)
        return AnnotationStore.load(for: target.sidecar, in: Self.annotationsRoot).first {
            $0.motivation == WebAnnotation.Motivation.describing
                && $0.target.selectors == target.selectors
        }
    }

    /// Writes or rewrites the document annotation; empty text removes it.
    func setDocumentAnnotation(_ text: String, forAddress address: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = BoundVolume.documentNoteTarget(for: address)
        var all = AnnotationStore.load(for: target.sidecar, in: Self.annotationsRoot)
        if let index = all.firstIndex(where: {
            $0.motivation == WebAnnotation.Motivation.describing
                && $0.target.selectors == target.selectors
        }) {
            if trimmed.isEmpty {
                all.remove(at: index)
            } else {
                all[index].body = WebAnnotation.TextualBody(value: trimmed,
                                                            purpose: "describing")
                all[index].modified = .now
            }
        } else {
            guard !trimmed.isEmpty else { return }
            all.append(WebAnnotation(
                motivation: WebAnnotation.Motivation.describing,
                creator: WebAnnotation.Person(name: authorName),
                body: WebAnnotation.TextualBody(value: trimmed, purpose: "describing"),
                target: WebAnnotation.Target(source: "origamitext://open/" + target.sidecar,
                                             selectors: target.selectors)))
        }
        persistAnnotations(all, for: target.sidecar)
        annotationsStamp += 1
    }

    // MARK: Resolution — where annotations land, and the orphans

    /// One annotation resolved against its document: where it landed,
    /// or nowhere — an orphan, kept and shown, never lost.
    struct ResolvedDocAnnotation: Identifiable {
        let annotation: WebAnnotation
        let resolution: AnnotationAnchor.Resolution?
        var id: String { annotation.id }
    }

    /// Fuzzy re-anchoring costs real work; the result holds until the
    /// sidecar changes or another document asks.
    @ObservationIgnored private var resolutionCache:
        (docID: String, stamp: Int, resolved: [ResolvedDocAnnotation])?

    @ObservationIgnored private var renderedTextMemo:
        (signature: String, byParagraph: [String: (fingerprint: String, value: AttributedString)])?

    /// The reading's fully decorated paragraph, memoized. The signature
    /// carries every doc-wide input that shapes the outcome; the
    /// fingerprint carries the paragraph's own — its words as shown and
    /// its stretch frame. Any unrelated state change re-renders the
    /// reading's body; without this, presenting a mere sheet re-runs
    /// markdown, citations, highlights, and the glossary for every
    /// visible paragraph first.
    func renderedText(_ paragraphID: String, fingerprint: String, signature: String,
                      compute: () -> AttributedString) -> AttributedString {
        if renderedTextMemo?.signature != signature {
            renderedTextMemo = (signature, [:])
        }
        if let hit = renderedTextMemo?.byParagraph[paragraphID],
           hit.fingerprint == fingerprint {
            return hit.value
        }
        let value = compute()
        renderedTextMemo?.byParagraph[paragraphID] = (fingerprint, value)
        return value
    }

    /// Every annotation on the document with where it landed.
    func resolvedAnnotations(for doc: LiquidDoc) -> [ResolvedDocAnnotation] {
        if let cached = resolutionCache, cached.docID == doc.id,
           cached.stamp == annotationsStamp {
            return cached.resolved
        }
        let resolved = annotations(for: doc).map {
            ResolvedDocAnnotation(annotation: $0,
                                  resolution: AnnotationAnchor.resolve($0, in: doc))
        }
        resolutionCache = (doc.id, annotationsStamp, resolved)
        return resolved
    }

    /// The annotations that no longer find their place in this
    /// document — page notes (which have no selectors) are not orphans.
    func orphanedAnnotationIDs(for doc: LiquidDoc) -> Set<String> {
        Set(resolvedAnnotations(for: doc)
            .filter { $0.resolution == nil && !$0.annotation.target.selectors.isEmpty }
            .map(\.annotation.id))
    }

    /// Where each margin note stands, by annotation id — kept on this
    /// Mac (the sidecar carries the note, not the layout).
    private(set) var marginNotePositions: [String: CGPoint] = {
        guard let stored = UserDefaults.standard.dictionary(forKey: "marginNotePositions")
            as? [String: [Double]] else { return [:] }
        return stored.compactMapValues { pair in
            pair.count == 2 ? CGPoint(x: pair[0], y: pair[1]) : nil
        }
    }()

    func marginNotePosition(forAnnotationID id: String) -> CGPoint? {
        marginNotePositions[id]
    }

    func setMarginNotePosition(_ point: CGPoint, forAnnotationID id: String) {
        marginNotePositions[id] = point
        let stored = marginNotePositions.mapValues { [Double($0.x), Double($0.y)] }
        UserDefaults.standard.set(stored, forKey: "marginNotePositions")
    }

    /// The lifted quotes on a book, by address — the WebView screen
    /// has no LiquidDoc in hand.
    func liftSlips(forAddress address: String) -> [WebAnnotation] {
        _ = annotationsStamp
        return AnnotationStore.load(for: address, in: Self.annotationsRoot)
            .filter { $0.float != nil }
    }

    /// A slip's move on the WebView screen — the same write as
    /// setNotePlacement, keyed by address.
    func setNotePlacement(_ placement: WebAnnotation.Placement,
                          forAnnotationID id: String, address: String) {
        var all = AnnotationStore.load(for: address, in: Self.annotationsRoot)
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].placement = placement
        all[index].modified = .now
        persistAnnotations(all, for: address)
        annotationsStamp += 1
    }

    /// A written note rewritten, by address — the same write as
    /// `updateAnnotation(_:note:for:)`, for the WebView screen, which
    /// holds a book rather than a LiquidDoc.
    func updateAnnotation(id: String, note: String, address: String) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var all = AnnotationStore.load(for: address, in: Self.annotationsRoot)
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].body = WebAnnotation.TextualBody(value: trimmed,
                                                    purpose: all[index].body?.purpose)
        all[index].modified = .now
        persistAnnotations(all, for: address)
        annotationsStamp += 1
    }

    /// A slip deleted, by address — the WebView screen's removal.
    func removeLiftSlip(id: String, address: String) {
        var all = AnnotationStore.load(for: address, in: Self.annotationsRoot)
        all.removeAll { $0.id == id }
        persistAnnotations(all, for: address)
        annotationsStamp += 1
    }

    func removeAnnotation(_ annotation: WebAnnotation, for doc: LiquidDoc) {
        var all = AnnotationStore.load(for: doc.id, in: Self.annotationsRoot)
        all.removeAll { $0.id == annotation.id }
        persistAnnotations(all, for: doc.id)
        annotationsStamp += 1
    }

    /// Rewrites a written annotation's words, stamping when.
    func updateAnnotation(_ annotation: WebAnnotation, note: String, for doc: LiquidDoc) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var all = AnnotationStore.load(for: doc.id, in: Self.annotationsRoot)
        guard let index = all.firstIndex(where: { $0.id == annotation.id }) else { return }
        all[index].body = WebAnnotation.TextualBody(value: trimmed,
                                                    purpose: annotation.body?.purpose)
        all[index].modified = .now
        persistAnnotations(all, for: doc.id)
        annotationsStamp += 1
    }

    /// The reader's annotation on the document as a whole — the line
    /// the book lists show beneath the author's name.
    func documentAnnotationNote(forRecordID id: String) -> String? {
        let text = documentAnnotation(forAddress: id)?.body?.value
        return text?.isEmpty == false ? text : nil
    }

    // MARK: EPUB Annotations exchange (W3C EPUB Annotations 1.0)

    /// Saves one library book's annotations as a `.annotations` package.
    func exportEPUBAnnotations(forAddress address: String, title: String) {
        guard let record = epubRecord(forAddress: address) else {
            showNote("Only books in the library can be exported as EPUB Annotations.")
            return
        }
        let annotations = AnnotationStore.load(for: record.id, in: Self.annotationsRoot)
        let folder = unpackedFolder(for: record)
        let info = BookInformation.read(inUnpackedFolder: folder)
        guard let data = EPUBAnnotationExchange.export(
            annotations, bookFolder: folder, title: info.title.isEmpty ? title : info.title,
            creators: info.creators, date: info.date, identifier: info.identifier) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = title + ".annotations"
        panel.canCreateDirectories = true
        panel.message = "Export this book's annotations in the W3C EPUB Annotations format, which other reading systems read."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            showNote("Exported the annotations of \u{201C}\(title)\u{201D}")
        } catch {
            showNote("Could not save the annotations: \(error.localizedDescription)")
        }
    }

    /// Reads a `.annotations` package (or its annotations.json) into the
    /// matching library book's sidecar: by the set's identifier, else its
    /// title, else the open book. Annotations already there are kept once.
    func importEPUBAnnotations() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.message = "Choose an EPUB Annotations file (.annotations or annotations.json)."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let set = try EPUBAnnotationExchange.read(url)
            let byTitle = set.title.flatMap { title in
                epubRecords.first { $0.title.compare(title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            }
            let open = openEPUB.flatMap { book in epubRecords.first { $0.folder == book.id } }
            guard let record = set.identifier.flatMap(libraryRecord(forIdentity:)) ?? byTitle ?? open else {
                showNote("No book in the library matches these annotations \u{2014} open the book, then import again.")
                return
            }
            var all = AnnotationStore.load(for: record.id, in: Self.annotationsRoot)
            let known = Set(all.map(\.id))
            let fresh = set.annotations.filter { !known.contains($0.id) }
            all.append(contentsOf: fresh)
            persistAnnotations(all, for: record.id)
            annotationsStamp += 1
            showNote("Imported \(fresh.count) annotation\(fresh.count == 1 ? "" : "s") into \u{201C}\(record.title)\u{201D}")
        } catch {
            showNote("Could not read the annotations: \(error.localizedDescription)")
        }
    }

    private func appendAnnotation(_ annotation: WebAnnotation, for doc: LiquidDoc) {
        var all = AnnotationStore.load(for: doc.id, in: Self.annotationsRoot)
        all.append(annotation)
        persistAnnotations(all, for: doc.id)
        annotationsStamp += 1
    }

    // MARK: - Filing opened EPUBs

    /// Folders the user has made for filing opened EPUBs. "All" is implicit
    /// (every opened EPUB); these are the named folders below it.
    private(set) var epubFolders: [String] =
        UserDefaults.standard.stringArray(forKey: "epubFolders") ?? []

    /// Which folder each opened EPUB is filed under, by record id.
    private(set) var epubFiling: [String: String] =
        (UserDefaults.standard.dictionary(forKey: "epubFiling") as? [String: String]) ?? [:]

    func addEPUBFolder(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              !epubFolders.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame })
        else { return }
        epubFolders.append(trimmed)
        UserDefaults.standard.set(epubFolders, forKey: "epubFolders")
    }

    func fileEPUB(_ id: String, under folder: String) {
        epubFiling[id] = folder
        UserDefaults.standard.set(epubFiling, forKey: "epubFiling")
    }

    func unfileEPUB(_ id: String) {
        guard epubFiling.removeValue(forKey: id) != nil else { return }
        UserDefaults.standard.set(epubFiling, forKey: "epubFiling")
    }

    /// The folder an opened EPUB is filed under, if any.
    func epubFolder(for id: String) -> String? { epubFiling[id] }

    // MARK: - Top of Pile and Set Aside

    /// Books pinned to the top of every Library list, by record id.
    private(set) var epubTopOfPile: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "epubTopOfPile") ?? [])

    /// Books set aside — out of every list and view until brought back,
    /// by record id. They wait in the sidebar's Set Aside shelf.
    private(set) var epubSetAsideIDs: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "epubSetAside") ?? [])

    func isTopOfPile(_ record: EPUBRecord) -> Bool { epubTopOfPile.contains(record.id) }
    func isSetAside(_ record: EPUBRecord) -> Bool { epubSetAsideIDs.contains(record.id) }

    func toggleTopOfPile(_ record: EPUBRecord) { toggleTopOfPile(id: record.id) }

    /// The pile by bare address — hypermedia documents pin through the
    /// same standing, so the choice travels with the EPUB pile's.
    func toggleTopOfPile(id: String) {
        if !epubTopOfPile.insert(id).inserted { epubTopOfPile.remove(id) }
        UserDefaults.standard.set(epubTopOfPile.sorted(), forKey: "epubTopOfPile")
        publishStanding()
    }

    /// Documents read from Hypermedia spaces this session, newest first —
    /// the spaces keep the record, so this is what has been opened here.
    var hypermediaDocs: [LiquidDoc] {
        hypermedia.documentCache.values.sorted { $0.created > $1.created }
    }

    func setAside(_ record: EPUBRecord) {
        if openEPUB?.id == record.folder { openEPUB = nil }
        epubSetAsideIDs.insert(record.id)
        UserDefaults.standard.set(epubSetAsideIDs.sorted(), forKey: "epubSetAside")
        publishStanding()
    }

    func bringBack(_ record: EPUBRecord) {
        epubSetAsideIDs.remove(record.id)
        UserDefaults.standard.set(epubSetAsideIDs.sorted(), forKey: "epubSetAside")
        publishStanding()
    }

    /// The record's .epub written to `destination`: the canonical stored
    /// file when it stands, else the unpacked folder packed afresh.
    func writeEPUBCopy(of record: EPUBRecord, to destination: URL) throws {
        let stored = storedEPUBURL(for: record)
        if FileManager.default.fileExists(atPath: stored.path) {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: stored, to: destination)
        } else {
            let unpacked = Self.epubsRoot.appendingPathComponent(record.folder,
                                                                 isDirectory: true)
            try OrigamiEPUBExporter.pack(unpackedFolder: unpacked)
                .write(to: destination, options: .atomic)
        }
    }

    /// The DOI a paper files under: the record's own, else the imported
    /// reference datasets' answer for its title and year — the
    /// pre-publication packages carry none, but Mark Anderson's dataset
    /// names the proceedings' DOIs.
    func doiForExport(_ record: EPUBRecord) async -> String? {
        if let doi = record.doi, !doi.isEmpty { return doi.lowercased() }
        let year = record.dateISO.flatMap { Int($0.prefix(4)) }
        let family = record.authorList.first?
            .split(separator: " ").last.map(String.init)
        let match = await referenceStore.lookup(CitationQuery(
            doi: nil, title: record.title, year: year,
            firstAuthorFamily: family, authorFamilies: []))
        guard let match, match.confidence != .possible else { return nil }
        return match.record.doi
    }

    /// Export with DOI Names: the chosen papers written into a folder as
    /// `<doi-suffix>.epub` — the ACM Digital Library's own file naming
    /// (10.1145/3800935.3830868 files as 3800935.3830868.epub). Papers
    /// whose DOI cannot be told are skipped and named in the note.
    func exportWithDOINames(_ records: [EPUBRecord]) {
        guard !records.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        panel.message = "Choose the folder the DOI-named EPUBs are written into."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        Task {
            var exported = 0
            var skipped: [String] = []
            for record in records {
                guard let doi = await doiForExport(record), doi.contains("/") else {
                    skipped.append(record.title)
                    continue
                }
                let suffix = String(doi.split(separator: "/", maxSplits: 1)[1])
                    .replacingOccurrences(of: "/", with: "-")
                do {
                    try writeEPUBCopy(of: record,
                                      to: folder.appendingPathComponent(suffix + ".epub"))
                    exported += 1
                } catch {
                    skipped.append(record.title)
                }
            }
            var note = "Exported \(exported) EPUB\(exported == 1 ? "" : "s") with DOI names"
            if !skipped.isEmpty {
                note += " \u{00B7} \(skipped.count) without a DOI: "
                    + skipped.map { String($0.prefix(28)) }.joined(separator: "; ")
            }
            showNote(note)
        }
    }

    /// When this device last wrote the shared standing file — an older
    /// file read back never clobbers a newer local change.
    @ObservationIgnored private var standingWrittenAt: Date = .distantPast

    /// Writes the pinned/set-aside standing into the community folder,
    /// so the Vision Pro (and any other Mac) adopts it.
    private func publishStanding() {
        guard let folder = index.folderURL else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        // The file speaks in community file names (EPUBRecord.folder) —
        // the one identity every device's import history agrees on.
        standingWrittenAt = EPUBStanding.write(
            pinned: EPUBStanding.fileNames(for: epubTopOfPile,
                                           records: epubRecords),
            setAside: EPUBStanding.fileNames(for: epubSetAsideIDs,
                                             records: epubRecords),
            concepts: viewConcepts,
            to: folder)
    }

    /// Adopts the shared standing when another device wrote it more
    /// recently than this one did. The coordinated read may wait on
    /// iCloud while a newer version lands, so it runs off the main
    /// actor and applies back here.
    func adoptStanding() {
        guard let folder = index.folderURL else { return }
        Task.detached(priority: .utility) {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            if let shared = EPUBToRead.readShared(from: folder) {
                await MainActor.run { self.toRead.adopt(shared, records: self.epubRecords) }
            }
            guard let state = EPUBStanding.read(from: folder) else { return }
            await MainActor.run { self.applyStanding(state) }
        }
    }

    private func applyStanding(_ state: EPUBStanding.State) {
        guard state.modified > standingWrittenAt else { return }
        standingWrittenAt = state.modified
        epubTopOfPile = EPUBStanding.localIDs(from: state.pinned,
                                              records: epubRecords)
        epubSetAsideIDs = EPUBStanding.localIDs(from: state.setAside,
                                                records: epubRecords)
        UserDefaults.standard.set(epubTopOfPile.sorted(), forKey: "epubTopOfPile")
        UserDefaults.standard.set(epubSetAsideIDs.sorted(), forKey: "epubSetAside")
        // Concepts ride the same file; a file from before they
        // travelled leaves this device's list alone.
        if let concepts = state.concepts {
            viewConcepts = concepts
            UserDefaults.standard.set(viewConcepts, forKey: "viewConcepts")
        }
    }

    /// The records the lists and views show — everything not set aside.
    var shownEPUBRecords: [EPUBRecord] {
        epubRecords.filter { !epubSetAsideIDs.contains($0.id) }
    }

    /// The Set Aside shelf's records, in library order.
    var epubSetAsideRecords: [EPUBRecord] {
        epubRecords.filter { epubSetAsideIDs.contains($0.id) }
    }

    /// To Read first (newest mark first), then Top of Pile, otherwise
    /// keeping the given order.
    func pinnedFirst(_ records: [EPUBRecord]) -> [EPUBRecord] {
        toRead.first(records.filter { isTopOfPile($0) } + records.filter { !isTopOfPile($0) })
    }

    // MARK: - To Read

    /// Books marked to come back to, with the paragraph to come back to —
    /// marked on the phone, read here, or the other way round. Shared
    /// through origami-to-read.json (EPUBToRead; the phone's PhoneModel
    /// and the headset hold siblings — keep in step).
    private(set) var toRead = EPUBToRead.loadLocal()

    func isToRead(_ record: EPUBRecord) -> Bool { toRead.contains(record.id) }

    func toggleToRead(_ record: EPUBRecord) {
        if toRead.contains(record.id) {
            toRead.remove(record.id)
        } else {
            toRead.mark(record.id, at: nil, quote: nil)
        }
        publishToRead()
    }

    private func publishToRead() {
        guard let folder = index.folderURL else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        toRead.publish(to: folder, records: epubRecords)
    }

    /// The element a To Read book was marked at, as the reader's page
    /// knows it: the paragraph's id without its document path.
    func toReadFragment(for record: EPUBRecord) -> String? {
        guard let at = toRead.item(for: record.id)?.at, !at.isEmpty else { return nil }
        return at.split(separator: "#").last.map(String.init)
    }

    /// Opened EPUBs the lists show, all of them or just those filed
    /// under `folder`. Set-aside books wait in their own shelf.
    func epubRecords(inFolder folder: String?) -> [EPUBRecord] {
        guard let folder else { return shownEPUBRecords }
        return shownEPUBRecords.filter { epubFiling[$0.id] == folder }
    }

    // MARK: - Views (Authors, People, Concepts)

    /// The distinct authors of the opened EPUBs, alphabetically — the
    /// "Authors" view. Built from the records' authors of record, every
    /// name a co-authored book carries; nothing the user has to curate.
    var epubAuthors: [String] {
        let names = Set(shownEPUBRecords.flatMap(\.authorList)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty })
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Lowercased author → shown-record count, in one pass over the
    /// shelf — the Authors list's badges, spared a full filter per row.
    /// Counting matches epubRecords(byAuthor:): a record counts once per
    /// author, however many times a name repeats within it.
    var epubAuthorCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for record in shownEPUBRecords {
            var seen = Set<String>()
            for name in record.authorList {
                let key = name.trimmingCharacters(in: .whitespaces).lowercased()
                guard !key.isEmpty, seen.insert(key).inserted else { continue }
                counts[key, default: 0] += 1
            }
        }
        return counts
    }

    /// Lowercased canonical venue → shown-record count, in one pass —
    /// the Journals list's badges, matching epubRecords(inPublication:).
    var epubPublicationCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for record in shownEPUBRecords {
            guard let venue = record.venue.map(canonicalVenue) else { continue }
            counts[venue.lowercased(), default: 0] += 1
        }
        return counts
    }

    /// The opened EPUBs carrying a given author of record — co-authored
    /// books appear under each of their authors.
    func epubRecords(byAuthor author: String) -> [EPUBRecord] {
        shownEPUBRecords.filter { record in
            record.authorList.contains {
                $0.trimmingCharacters(in: .whitespaces)
                    .caseInsensitiveCompare(author) == .orderedSame
            }
        }
    }

    // MARK: Venue aliases — merged journal names

    /// Venues the reader has declared the same: the written name → the
    /// name it files under. Papers write the same venue slightly
    /// differently (\acmConference here, a fuller \acmBooktitle there);
    /// "Is the Same As" folds them without touching any document.
    private(set) var venueAliases: [String: String] =
        (UserDefaults.standard.dictionary(forKey: "venueAliases") as? [String: String]) ?? [:]

    private func persistVenueAliases() {
        UserDefaults.standard.set(venueAliases, forKey: "venueAliases")
    }

    /// The name a venue files under once aliases are applied. Venue
    /// counts are small; the scan is nothing.
    func canonicalVenue(_ name: String) -> String {
        var current = name.trimmingCharacters(in: .whitespaces)
        var hops = 0
        while hops < 10,
              let match = venueAliases.first(where: {
                  $0.key.caseInsensitiveCompare(current) == .orderedSame }) {
            current = match.value
            hops += 1
        }
        return current
    }

    /// Declares one venue the same as another: its papers file under
    /// the other's name from now on, and it leaves the Journals list.
    /// Existing aliases are re-pointed so every one aims straight at
    /// the surviving name.
    func mergeVenue(_ alias: String, into target: String) {
        let aliasName = alias.trimmingCharacters(in: .whitespaces)
        let targetName = target.trimmingCharacters(in: .whitespaces)
        guard !aliasName.isEmpty, !targetName.isEmpty,
              aliasName.caseInsensitiveCompare(targetName) != .orderedSame else { return }
        venueAliases[aliasName] = targetName
        for (key, value) in venueAliases
        where value.caseInsensitiveCompare(aliasName) == .orderedSame {
            venueAliases[key] = targetName
        }
        persistVenueAliases()
    }

    /// Undoes a merge: the name stands on its own in Journals again.
    func separateVenue(_ alias: String) {
        let keys = venueAliases.keys.filter {
            $0.caseInsensitiveCompare(alias) == .orderedSame
        }
        guard !keys.isEmpty else { return }
        for key in keys { venueAliases.removeValue(forKey: key) }
        persistVenueAliases()
    }

    /// The written names filed under this venue by "Is the Same As" —
    /// what the Separate menu offers back.
    func aliasesFiled(under venue: String) -> [String] {
        venueAliases
            .filter { $0.value.caseInsensitiveCompare(venue) == .orderedSame }
            .map(\.key)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// The distinct journals and proceedings the opened EPUBs declare
    /// themselves part of, aliases folded in, alphabetically — the
    /// Journals view.
    var epubPublications: [String] {
        var names: [String] = []
        // A meeting series or a correspondence is not a journal: it stands
        // under Meetings or Letters instead.
        for record in shownEPUBRecords where record.dialogue?.series == nil {
            guard let venue = record.venue.map(canonicalVenue) else { continue }
            if !names.contains(where: { $0.caseInsensitiveCompare(venue) == .orderedSame }) {
                names.append(venue)
            }
        }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// The document behind a figure window, by the id its jump carried:
    /// the document's address, or — from the faithful view — the book's
    /// shelf folder. The reading cache answers first, then the index.
    func figureWindowDoc(id docID: String) -> LiquidDoc? {
        if let cached = readingDocCache.last(where: {
            $0.bookID == docID || $0.doc.id == docID }) {
            return cached.doc
        }
        if let entry = index.byID[docID] { return entry.doc }
        if let memo = epubIndexMemo[docID] { return memo.doc }
        return epubIndexMemo.values.first { $0.doc.id == docID }?.doc
    }

    /// Find, applied to the Library's book lists: a book stays when the
    /// words match its title, an author, its venue — or, once the index
    /// has built it, any paragraph of its text.
    func searchFilteredEPUBs(_ records: [EPUBRecord]) -> [EPUBRecord] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return records }
        return searchNarrowed(records) { record in
            if record.title.localizedCaseInsensitiveContains(query) { return true }
            if record.authorList.contains(where: {
                $0.localizedCaseInsensitiveContains(query) }) { return true }
            if record.publication?.localizedCaseInsensitiveContains(query) == true {
                return true
            }
            if let doc = searchableDoc(for: record),
               (doc.body ?? []).contains(where: {
                   $0.text.localizedCaseInsensitiveContains(query) }) {
                return true
            }
            return false
        }
    }

    /// A book's built text for Find: the index's copy by the record's
    /// address, else the EPUB build's own by shelf folder (a book can be
    /// built and read without standing in the index under that address),
    /// else any build carrying the address. Nil only for a book not yet
    /// built at all.
    func searchableDoc(for record: EPUBRecord) -> LiquidDoc? {
        if let entry = index.byID[record.id] { return entry.doc }
        if let memo = epubIndexMemo[record.folder] { return memo.doc }
        if let cached = readingDocCache.last(where: { $0.bookID == record.folder || $0.doc.id == record.id }) {
            return cached.doc
        }
        return epubIndexMemo.values.first { $0.doc.id == record.id }?.doc
    }

    /// Where Find met a book's text: the first passage carrying the
    /// words, the paragraph it sits in, and how many places in all.
    struct EPUBTextMatch: Hashable {
        let paragraphID: String
        let passage: String
        let count: Int
    }

    /// Find at the foot of a book list, split in two (Frode's order):
    /// books whose title, authors or venue carry the words first, then
    /// books that carry them only in their text, each with where. A query
    /// that matches nothing leaves the list whole and beeps, as Find
    /// always has.
    /// `query` is the words of a list's own Find (a venue's, say); nil
    /// takes the Library's foot Find.
    /// `quietly`: no beep, and a miss is a miss — empty, not the whole
    /// list (the selection dot's panel asks, not a Find).
    func searchSplitEPUBs(_ records: [EPUBRecord], query given: String? = nil,
                          quietly: Bool = false)
        -> (named: [EPUBRecord], inText: [(record: EPUBRecord, match: EPUBTextMatch)]) {
        let typed = given ?? searchText
        let query = typed.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return (records, []) }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        func says(_ text: String?) -> Bool { text?.range(of: query, options: options) != nil }
        var named: [EPUBRecord] = []
        var inText: [(record: EPUBRecord, match: EPUBTextMatch)] = []
        for record in records {
            if says(record.title) || record.authorList.contains(where: says) || says(record.publication) {
                named.append(record)
            } else if let match = textMatch(for: record, query: query) {
                inText.append((record, match))
            }
        }
        // The books that carry the words most, first.
        inText.sort { $0.match.count > $1.match.count }
        if named.isEmpty, inText.isEmpty, !records.isEmpty {
            if quietly { return ([], []) }
            if findMissAnswered != typed {
                findMissAnswered = typed
                NSSound.beep()
            }
            return (records, [])
        }
        return (named, inText)
    }

    /// Text matches, remembered per query until the index next changes —
    /// a list redraws far more often than anyone types.
    @ObservationIgnored private var textMatchCache: (query: String, revision: Int,
                                                     matches: [String: EPUBTextMatch?]) =
        ("", -1, [:])

    private func textMatch(for record: EPUBRecord, query: String) -> EPUBTextMatch? {
        if textMatchCache.query != query || textMatchCache.revision != index.revision {
            textMatchCache = (query, index.revision, [:])
        }
        if let known = textMatchCache.matches[record.id] { return known }
        var found: EPUBTextMatch?
        if let doc = searchableDoc(for: record) {
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
            var count = 0
            var first: (id: String, passage: String)?
            for paragraph in doc.body ?? [] where paragraph.effectiveHeading == nil {
                let text = paragraph.text
                var searchRange = text.startIndex..<text.endIndex
                while let range = text.range(of: query, options: options, range: searchRange) {
                    count += 1
                    if first == nil {
                        first = (paragraph.id, Self.passage(in: text, around: range))
                    }
                    searchRange = range.upperBound..<text.endIndex
                }
            }
            if let first {
                found = EPUBTextMatch(paragraphID: first.id, passage: first.passage, count: count)
            }
        }
        textMatchCache.matches[record.id] = .some(found)
        return found
    }

    /// Some words either side of a match, cut at word boundaries, with
    /// ellipses where the paragraph goes on.
    private static func passage(in text: String, around range: Range<String.Index>) -> String {
        var lead = String(text[..<range.lowerBound].suffix(70))
        var tail = String(text[range.upperBound...].prefix(90))
        let cutLead = lead.count == 70, cutTail = tail.count == 90
        if cutLead, let space = lead.firstIndex(where: \.isWhitespace) {
            lead = String(lead[space...])
        }
        if cutTail, let space = tail.lastIndex(where: \.isWhitespace) {
            tail = String(tail[..<space])
        }
        let body = (lead + text[range] + tail)
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return (cutLead ? "\u{2026}" : "") + body + (cutTail ? "\u{2026}" : "")
    }

    /// A find the reader runs when the named book opens — Find's text
    /// matches open a book already searching for the words.
    var pendingBookFind: (recordID: String, text: String)?

    /// The opened EPUBs that are part of a given journal or proceedings,
    /// under whichever of its names their pages carry.
    // MARK: Dialogue series (ORIGAMI-DIALOGUE-PROFILE.md)

    /// The room for the transcripts (or letters) that name no series.
    static let unlabeledMeetings = "Unlabeled Meetings"
    static let unlabeledLetters = "Unlabeled Letters"

    static func unlabeled(_ kind: DialogueInfo.Kind) -> String {
        kind == .letter ? unlabeledLetters : unlabeledMeetings
    }

    /// A record's series, or the unlabeled room of its kind.
    nonisolated static func seriesName(of info: DialogueInfo) -> String {
        info.series ?? (info.kind == .letter ? "Unlabeled Letters" : "Unlabeled Meetings")
    }

    /// How many of a kind name no series.
    func unlabeledDialogueCount(_ kind: DialogueInfo.Kind) -> Int {
        shownEPUBRecords.filter { $0.dialogue?.kind == kind && $0.dialogue?.series == nil }.count
    }

    /// The meeting series (or correspondences) on the shelf, by name.
    func dialogueSeries(_ kind: DialogueInfo.Kind) -> [String] {
        var names: [String] = []
        for record in shownEPUBRecords where record.dialogue?.kind == kind {
            guard let series = record.dialogue?.series,
                  !names.contains(where: { $0.caseInsensitiveCompare(series) == .orderedSame })
            else { continue }
            names.append(series)
        }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Whether a venue name is a dialogue series rather than a journal.
    func isDialogueSeries(_ name: String) -> Bool {
        if name == Self.unlabeledMeetings || name == Self.unlabeledLetters { return true }
        return shownEPUBRecords.contains {
            $0.dialogue?.series?.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    /// A series' meetings or letters on its timeline: the newest first,
    /// by the date each took place.
    func dialogueRecords(inSeries name: String) -> [EPUBRecord] {
        shownEPUBRecords
            .filter { record in
                guard let info = record.dialogue else { return false }
                return Self.seriesName(of: info).caseInsensitiveCompare(name) == .orderedSame
            }
            .sorted {
                ($0.dialogue?.eventDate ?? $0.openedAt, $0.dialogue?.number ?? 0)
                    > ($1.dialogue?.eventDate ?? $1.openedAt, $1.dialogue?.number ?? 0)
            }
    }

    /// Keeps every series' analysis current, beside the EPUBs.
    func refreshDialogueAnalyses() {
        DialogueAnalyst.shared.refresh(records: epubRecords, epubsRoot: Self.epubsRoot,
                                       community: index.folderURL)
    }

    func epubRecords(inPublication name: String) -> [EPUBRecord] {
        let wanted = canonicalVenue(name)
        return shownEPUBRecords.filter {
            $0.venue.map(canonicalVenue)?.caseInsensitiveCompare(wanted) == .orderedSame
        }
    }

    /// The set-aside books that are part of a given journal or
    /// proceedings — the venue drill-in shows them apart, below a rule.
    func epubSetAsideRecords(inPublication name: String) -> [EPUBRecord] {
        let wanted = canonicalVenue(name)
        return epubSetAsideRecords.filter {
            $0.venue.map(canonicalVenue)?.caseInsensitiveCompare(wanted) == .orderedSame
        }
    }

    /// People the user is tracking across the library — added by hand the
    /// way folders are. (Automatic extraction of names from the EPUBs is a
    /// later step; these are the user's own for now.)
    private(set) var viewPeople: [String] =
        UserDefaults.standard.stringArray(forKey: "viewPeople") ?? []

    /// Concepts the user is tracking across the library — added by hand,
    /// like folders and people. (Pulling concepts out of the EPUBs is a
    /// later step.)
    private(set) var viewConcepts: [String] =
        UserDefaults.standard.stringArray(forKey: "viewConcepts") ?? []

    func addPerson(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              !viewPeople.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame })
        else { return }
        viewPeople.append(trimmed)
        viewPeople.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        UserDefaults.standard.set(viewPeople, forKey: "viewPeople")
    }

    func removePerson(_ name: String) {
        guard let index = viewPeople.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame })
        else { return }
        viewPeople.remove(at: index)
        UserDefaults.standard.set(viewPeople, forKey: "viewPeople")
    }

    func addConcept(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if !viewConcepts.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            viewConcepts.append(trimmed)
            viewConcepts.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            UserDefaults.standard.set(viewConcepts, forKey: "viewConcepts")
            // Concepts travel in the standing file, so the Vision Pro's
            // arm offers the new one without waiting for a pin to change.
            publishStanding()
        }
        // Tracking is a flag on the library's concept — defined there if
        // need be, so Author and every device see the same mark.
        var draft = ConceptDraft(term: trimmed)
        draft.definitionSource = "user"
        if let id = conceptLibrary.concept(forTerm: trimmed)?.id ?? conceptLibrary.define(draft) {
            conceptLibrary.setFlag(id, "tracked", on: true)
        }
    }

    func removeConcept(_ name: String) {
        if let index = viewConcepts.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            viewConcepts.remove(at: index)
            UserDefaults.standard.set(viewConcepts, forKey: "viewConcepts")
            publishStanding()
        }
        if let concept = conceptLibrary.concept(forTerm: name), concept.flags.contains("tracked") {
            conceptLibrary.setFlag(concept.id, "tracked", on: false)
        }
    }

    /// Tracked marks made elsewhere (Author, another device) join the
    /// Tracked Concepts list here; runs after the library reloads.
    func syncTrackedConceptsFromLibrary() {
        var changed = false
        for concept in conceptLibrary.liveConcepts where concept.flags.contains("tracked") {
            let term = concept.term.trimmingCharacters(in: .whitespaces)
            guard !term.isEmpty,
                  !viewConcepts.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame }) else { continue }
            viewConcepts.append(term)
            changed = true
        }
        if changed {
            viewConcepts.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            UserDefaults.standard.set(viewConcepts, forKey: "viewConcepts")
            publishStanding()
        }
        // The merged Concept Space reads the library's definitions.
        mergedConceptsCache = nil
    }

    /// Define Concept… from any selection: the sheet to show.
    struct ConceptDefinitionRequest: Identifiable {
        let id = UUID()
        let term: String
        let doc: LiquidDoc?
    }
    var conceptDefinitionRequest: ConceptDefinitionRequest?

    func requestConceptDefinition(term: String, in doc: LiquidDoc?) {
        conceptDefinitionRequest = ConceptDefinitionRequest(term: term, doc: doc)
    }

    /// The definition made: into the library, with this document as a
    /// place it appears; and into the document itself when it is a draft
    /// being written, so the glossary Author sees and the EPUB's record
    /// carry it.
    func defineConcept(term: String, definition: String, kind: String, in doc: LiquidDoc?) {
        var draft = ConceptDraft(term: term)
        draft.definition = definition
        draft.tags = kind.isEmpty ? [] : [kind]
        draft.definitionSource = "user"
        draft.documentID = doc?.id
        draft.documentTitle = doc?.title
        draft.originDocumentName = doc?.title
        guard let id = conceptLibrary.define(draft) else { return }
        conceptLibrary.reload()
        if let doc, let editor = draftEditor, editor.docID == doc.id {
            var concept = LiquidDoc.Concept(id: id, name: term)
            concept.description = definition
            concept.userDefinition = definition.isEmpty ? nil : definition
            concept.tag = kind.isEmpty ? "concept" : kind
            editor.addConcept(concept)
        }
        showNote("Defined “\(term)”")
    }

    /// Asks for a person's name and adds them to the People view.
    func promptNewPerson() {
        guard let name = promptForName(title: "Add Person",
                                       message: "Name a person to track across the library.",
                                       placeholder: "Person’s name") else { return }
        addPerson(name)
    }

    /// Asks for a concept and adds it to the Concepts view.
    func promptNewConcept() {
        guard let name = promptForName(title: "Add Concept",
                                       message: "Name a concept to track across the library.",
                                       placeholder: "Concept") else { return }
        addConcept(name)
    }

    /// A one-field naming sheet, shared by the People and Concepts adders —
    /// the same modal the folder adder uses.
    private func promptForName(title: String, message: String, placeholder: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = placeholder
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// Asks for a folder name and adds it — optionally filing an EPUB there
    /// straightaway (used by "New Folder…" in a record's File Under menu).
    func promptNewEPUBFolder(fileAfter id: String? = nil) {
        let alert = NSAlert()
        alert.messageText = "New Folder"
        alert.informativeText = "Name a folder to file EPUBs under."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = "Folder name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        addEPUBFolder(name)
        if let id { fileEPUB(id, under: name) }
    }

    // MARK: - Community folder access

    private static let bookmarkKey = "communityFolderBookmark"
    private var securityScopedFolder: URL?
    #if os(macOS)
    /// Watches the community folder for EPUBs arriving (an export from Author,
    /// or an iCloud sync landing) so the Files list stays current live.
    private var epubFolderWatcher: FolderWatcher?
    #endif

    func restoreFolderAccess() {
        // Restore the chosen community folder on launch: reopen its
        // security scope, re-establish the index and the EPUB watch, and scan
        // for EPUBs already sitting in it (typically an iCloud folder the
        // community publishes into).
        guard securityScopedFolder == nil,
              let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope],
                                 relativeTo: nil, bookmarkDataIsStale: &isStale),
              url.startAccessingSecurityScopedResource() else { return }
        securityScopedFolder = url
        index.setFolder(url)
        watchCommunityFolderForEPUBs(url)
        scanCommunityFolderForEPUBs()
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose the folder your community publishes EPUBs into — typically an iCloud folder."
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        saveBookmark(for: url)
        securityScopedFolder?.stopAccessingSecurityScopedResource()
        _ = url.startAccessingSecurityScopedResource()
        securityScopedFolder = url
        index.setFolder(url)
        shareContacts(into: url)
        watchCommunityFolderForEPUBs(url)
        scanCommunityFolderForEPUBs()
    }

    /// Watches the community folder and rescans it for EPUBs when its contents
    /// change (a new export, an iCloud download completing).
    private func watchCommunityFolderForEPUBs(_ folder: URL) {
        #if os(macOS)
        epubFolderWatcher?.stop()
        epubFolderWatcher = FolderWatcher(url: folder) { [weak self] in
            Task { @MainActor in self?.scanCommunityFolderForEPUBs() }
        }
        #endif
    }

    /// Imports every EPUB found in the community folder into the Files list.
    /// New books arrive unread (bold) until opened; ones already imported are
    /// left untouched. iCloud placeholders are nudged to download, and the
    /// folder watch rescans once they land. Afterwards the mirror runs the
    /// other way: shelf books the folder lacks are published into it.
    /// One scan at a time: the folder watcher fires in bursts, and a
    /// fresh scan supersedes a running one rather than queueing behind it.
    @ObservationIgnored private var epubScanTask: Task<Void, Never>?

    func scanCommunityFolderForEPUBs() {
        guard let folder = index.folderURL else { return }
        LibraryScanner.requestICloudDownloads(in: folder)
        epubScanTask?.cancel()
        epubScanTask = Task { [weak self] in
            guard let self else { return }
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            guard let enumerator = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return }
            let urls = enumerator.compactMap { $0 as? URL }
                .filter { $0.pathExtension.lowercased() == "epub" }
            var epubsChanged = false
            for url in urls {
                guard !Task.isCancelled else { return }
                // Unzip and read off the main actor — a large community
                // folder arrives without freezing the app — and fold
                // each book into the shelf back here.
                let existing = self.epubImportSnapshot
                let root = Self.epubsRoot
                let prepared = await Task.detached(priority: .utility) {
                    autoreleasepool {
                        try? Self.prepareEPUBImport(at: url, epubsRoot: root,
                                                    existing: existing)
                    }
                }.value
                guard let prepared else { continue }
                self.applyPreparedImport(prepared, deferHousekeeping: true)
                if prepared.fresh != nil || prepared.enrich != nil { epubsChanged = true }
            }
            guard !Task.isCancelled else { return }
            if epubsChanged {
                self.persistEPUBRecords()
                self.rebuildEPUBIndex()
            }
            self.finishCommunityScan(folder: folder)
        }
    }

    /// The scan's tail: everything else the community folder carries.
    private func finishCommunityScan(folder: URL) {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        mirrorShelfToCommunityFolder()
        adoptStanding()
        // A pin that arrived before its book: the adopted standing may
        // name a community file this scan only now imported — translate
        // again so the new record joins the pile it was given elsewhere.
        epubTopOfPile = EPUBStanding.localIDs(from: epubTopOfPile,
                                              records: epubRecords)
        epubSetAsideIDs = EPUBStanding.localIDs(from: epubSetAsideIDs,
                                                records: epubRecords)
        toRead.translate(records: epubRecords)
        // The headset's wishes: cited works asked for as books, shown
        // in the Time view until acquired or dismissed.
        acquisitions = EPUBAcquisitions.read(from: folder)
        adoptBooks(from: folder)
        // A wish whose book is already here — imported on another device,
        // or before the wish was made — is fulfilled already.
        for record in epubRecords where !record.isLetter && !acquisitions.isEmpty {
            crossOffAcquisitions(title: record.title, authors: record.authorList,
                                 doi: record.doi)
        }
        // Publication analyses live in the shared folder so visionOS reads the same data.
        // Migrate from UserDefaults once if the file doesn't exist yet.
        var analysesFile = AnalysesFile.read(from: folder)
        if analysesFile.analyses.isEmpty,
           let data = UserDefaults.standard.data(forKey: "publicationAnalyses"),
           let legacy = try? JSONDecoder().decode([String: PublicationAnalysis].self, from: data) {
            analysesFile.analyses = legacy
            analysesFile.write(to: folder)
            // Only remove the legacy key once the file is confirmed on disk.
            let migratedURL = folder.appendingPathComponent(AnalysesFile.filename)
            if FileManager.default.fileExists(atPath: migratedURL.path) {
                UserDefaults.standard.removeObject(forKey: "publicationAnalyses")
            }
        }
        publicationAnalyses = analysesFile.analyses
        analysesRevision += 1
        globalPinnedAuthors = analysesFile.pinnedAuthors
        globalPinnedTopics = analysesFile.pinnedTopics
        globalSetAsideAuthors = analysesFile.setAsideAuthors ?? []
        // Document extractions share the folder the same way.
        documentExtractions = ExtractionsFile.read(from: folder).extractions
        // The books' Seed connections travel with the folder too.
        seedLinks = SeedLinksFile.read(from: folder).links
        // The citation graph shares the folder: adopt what other
        // devices fetched, then quietly research a few more works.
        CitationGraph.mirrorFolder = folder
        CitationGraph.adoptMirror(from: folder)
        prefetchCitationGraph()
        ensureSankeyData(in: folder)
        ensureFloorHistory(in: folder)
    }

    /// The floor's histories — every theme's Wikidata sweep, fetched
    /// once each and mirrored for the Vision Pro's floor. Themes the
    /// mirror already holds are left in peace.
    @ObservationIgnored private var isFetchingFloorHistory = false

    private func ensureFloorHistory(in folder: URL) {
        let missing = SankeySpace.FloorTheme.allCases.filter {
            SankeySpace.readFloorHistory(theme: $0, from: folder)?.events.isEmpty ?? true
        }
        guard !isFetchingFloorHistory, !missing.isEmpty else { return }
        isFetchingFloorHistory = true
        Task { @MainActor in
            defer { isFetchingFloorHistory = false }
            for theme in missing {
                guard let events = try? await SankeySpace.fetchFloorHistory(theme: theme),
                      !events.isEmpty else { continue }
                let scoped = folder.startAccessingSecurityScopedResource()
                defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
                SankeySpace.writeFloorHistory(
                    SankeySpace.FloorHistory(events: events, modified: .now),
                    theme: theme, to: folder)
            }
        }
    }

    /// Ticks when the Time Flows mirror changes, so the sidebar list
    /// rereads it.
    var timeFlowsRevision = 0

    /// Books the headset asked to acquire — the sidebar lists them with
    /// an ember dot and their download link.
    private(set) var acquisitions: [EPUBAcquisitions.Wanted] = []

    // MARK: Publication AI analysis

    /// Per-venue analysis results: topic keywords per paper, plus per-venue set-aside lists.
    struct PublicationAnalysis: Codable {
        var paperTopics: [String: [String]] = [:]   // record.id → [topic]
        var setAsideAuthors: Set<String> = []
        var setAsideTopics: Set<String> = []
        /// Each topic's broad umbrella (topic → category), assigned by
        /// the model after the per-paper pass — the sidebar folds the
        /// venue's many topics under these few. Optional: analyses run
        /// before categories existed decode without it and list flat.
        var topicCategories: [String: String]? = nil

        /// Visible topics after filtering set-aside items, sorted.
        var allTopics: [String] {
            Array(Set(paperTopics.values.flatMap { $0 }))
                .filter { !setAsideTopics.contains($0) }
                .sorted()
        }
    }

    /// On-disk container stored in the shared library folder so visionOS reads the same data.
    private struct AnalysesFile: Codable {
        var analyses: [String: PublicationAnalysis] = [:]
        var pinnedAuthors: [String] = []    // global — floats to top in every venue
        var pinnedTopics: [String] = []     // global — floats to top in every venue
        /// Authors set aside library-wide. Optional so files written
        /// before it still decode (a failed decode would read as empty,
        /// and the next save would wipe everyone's analyses).
        var setAsideAuthors: [String]? = nil
        static let filename = "_publication-analyses.json"

        static func read(from folder: URL) -> AnalysesFile {
            let url = folder.appendingPathComponent(filename)
            guard let data = try? Data(contentsOf: url),
                  let file = try? JSONDecoder().decode(AnalysesFile.self, from: data)
            else { return AnalysesFile() }
            return file
        }

        func write(to folder: URL) {
            let url = folder.appendingPathComponent(Self.filename)
            if let data = try? JSONEncoder().encode(self) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private(set) var publicationAnalyses: [String: PublicationAnalysis] = [:]
    /// Bumped beside every publicationAnalyses change — one half of the
    /// merged-concepts cache key (the index's revision is the other).
    @ObservationIgnored private var analysesRevision = 0
    @ObservationIgnored private var mergedConceptsCache:
        (indexRevision: Int, analysesRevision: Int, libraryRevision: Int, items: [MergedConcept])?

    /// The Concept Space's merged list — Visual-Meta concepts from the
    /// whole library plus AI-extracted paper topics — aggregated once
    /// and cached until the index, an analysis or the Defined Concepts
    /// library actually changes. The views read this instead of
    /// re-walking the index per render.
    var mergedLibraryConcepts: [MergedConcept] {
        if let cached = mergedConceptsCache,
           cached.indexRevision == index.revision,
           cached.analysesRevision == analysesRevision,
           cached.libraryRevision == conceptLibrary.revision {
            return cached.items
        }
        var merged = ConceptAggregator.aggregate(from: Array(index.byID.values))
        // The Defined Concepts library's words win where the reader has
        // defined a concept: its definition and kind stand in for the
        // documents' own, by term.
        for index in merged.indices {
            guard let defined = conceptLibrary.concept(forTerm: merged[index].name) else { continue }
            if (merged[index].userDefinition ?? "").isEmpty, !defined.definition.isEmpty {
                merged[index].userDefinition = defined.definition
            }
            if (merged[index].category ?? "").isEmpty, let kind = defined.kind {
                merged[index].category = kind
            }
        }
        var byKey: [String: Int] = Dictionary(
            uniqueKeysWithValues: merged.enumerated().map { ($1.id, $0) })
        for (_, analysis) in publicationAnalyses {
            for (recordID, topics) in analysis.paperTopics {
                guard let entry = index.byID[recordID] else { continue }
                for topic in topics where !topic.isEmpty {
                    let key = MergedConcept.key(for: topic)
                    if let idx = byKey[key] {
                        if !merged[idx].sourceDocIDs.contains(entry.doc.id) {
                            merged[idx].sourceDocIDs.append(entry.doc.id)
                        }
                    } else {
                        let concept = MergedConcept(
                            id: key,
                            name: MergedConcept.displayName(forKey: key),
                            aiDescription: "",
                            userDefinition: nil,
                            category: "AI Topics",
                            citationIdentifiers: [],
                            urls: [],
                            sourceDocIDs: [entry.doc.id],
                            relatedConceptIDs: [])
                        byKey[key] = merged.count
                        merged.append(concept)
                    }
                }
            }
        }
        let items = merged.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        mergedConceptsCache = (index.revision, analysesRevision, conceptLibrary.revision, items)
        return items
    }

    private(set) var globalPinnedAuthors: [String] = []
    private(set) var globalPinnedTopics: [String] = []
    /// Authors set aside from the library's Authors list — kept, not lost:
    /// they wait under the list's Set Aside until brought back.
    private(set) var globalSetAsideAuthors: [String] = []

    /// Publications currently being analysed — drives the spinner in the sidebar.
    private(set) var analysisInProgress: Set<String> = []

    private func saveAnalysesFile() {
        guard let folder = index.folderURL else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        var file = AnalysesFile()
        file.analyses = publicationAnalyses
        file.pinnedAuthors = globalPinnedAuthors
        file.pinnedTopics = globalPinnedTopics
        file.setAsideAuthors = globalSetAsideAuthors
        file.write(to: folder)
    }

    /// Analyses each paper in the venue with one LLM call each, storing per-paper topic lists.
    /// Re-analysis preserves existing set-aside author/topic lists.
    func analysePublication(_ name: String) async {
        guard !analysisInProgress.contains(name) else { return }
        analysisInProgress.insert(name)
        defer { analysisInProgress.remove(name) }
        var analysisFailures = 0
        var lastFailure: Error?

        let records = epubRecords(inPublication: name)
        guard !records.isEmpty else { return }

        var paperTopics: [String: [String]] = [:]
        for record in records {
            let prompt = """
                Title: \(record.title)
                Author: \(record.author)

                List 3 to 5 short topic keywords or phrases for this paper. \
                Reply with only a comma-separated list, nothing else.
                """
            // One paper refused or failed costs only itself; the reason is
            // kept, so a run where nothing answered can say why.
            let text: String
            do {
                text = try await OrigamiLLM.shared.respond(
                    instructions: "Extract topic keywords from academic paper titles. Be concise and specific.",
                    to: prompt).text
            } catch is CancellationError {
                return
            } catch {
                analysisFailures += 1
                lastFailure = error
                continue
            }

            let topics = text
                .components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0.count < 60 }
            paperTopics[record.id] = topics
        }

        // Every paper refused: say so, rather than a spinner that stops
        // with nothing to show.
        if paperTopics.isEmpty, analysisFailures > 0 {
            showNote("The analysis could not run \u{2014} no AI model answered: \(lastFailure?.localizedDescription ?? "no reason given"). Choose or install one in Settings \u{25B8} AI.")
            return
        }
        if analysisFailures > 0, let lastFailure {
            showNote("\(analysisFailures) of \(records.count) papers could not be analysed: \(lastFailure.localizedDescription)")
        }
        var updated = publicationAnalyses[name] ?? PublicationAnalysis()
        updated.paperTopics = paperTopics
        updated.topicCategories = await categoriseTopics(
            Array(paperTopics.values.joined()))
        publicationAnalyses[name] = updated
        analysesRevision += 1
        saveAnalysesFile()
    }

    /// The one category the reader counts on: everything the venue says
    /// about artificial intelligence gathers under "AI", whatever the
    /// model coins — seeded into the prompt, folded from synonyms, and
    /// enforced by a marker pass over the topics themselves.
    private static let aiCategoryName = "AI"

    /// Whether a topic or coined category unmistakably speaks of AI.
    private nonisolated static func readsAsAI(_ text: String) -> Bool {
        let lower = text.lowercased()
        for phrase in ["artificial intelligence", "machine learning",
                       "language model", "deep learning", "neural",
                       "generative", "chatbot", "chatgpt", "transformer"]
        where lower.contains(phrase) { return true }
        let words = Set(lower.components(
            separatedBy: CharacterSet.alphanumerics.inverted))
        return !words.isDisjoint(with: ["ai", "llm", "llms", "gpt", "genai"])
    }

    /// One broad umbrella per topic, asked of the model after the
    /// per-paper pass — a venue's several hundred topics fold into a
    /// dozen groups. Chunked, each chunk shown the categories already
    /// coined so the set stays small; a topic the reply misses simply
    /// carries no category and the sidebar files it under Other.
    private func categoriseTopics(_ topics: [String]) async -> [String: String] {
        var categories: [String: String] = [:]
        var coined: [String] = [Self.aiCategoryName]
        var reportedCategoryFailure = false
        let unique = Array(Set(topics.filter { !$0.isEmpty })).sorted()
        var start = 0
        while start < unique.count {
            let chunk = Array(unique[start ..< min(start + 40, unique.count)])
            start += 40
            let existing = coined.joined(separator: ", ")
            let prompt = """
                Existing categories: \(existing)

                Give each topic below ONE broad category of one to three \
                words (for example "AI", "Social Media", "Hypertext & \
                Narrative", "Methods & Analysis"). File anything about \
                artificial intelligence — machine learning, LLMs, \
                generative models, agents, chatbots — under "AI". Reuse \
                an existing category whenever it fits; coin a new one \
                only when none does. Reply with one line per topic, in \
                the exact form:
                topic :: category

                Topics:
                \(chunk.joined(separator: "\n"))
                """
            // A chunk that fails leaves its topics uncategorised (filed
            // under Other) — said once, with the reason, not hidden.
            let text: String
            do {
                text = try await OrigamiLLM.shared.respond(
                    instructions: "Group academic topic keywords under broad umbrella categories. Follow the output format exactly.",
                    to: prompt).text
            } catch is CancellationError {
                break
            } catch {
                if !reportedCategoryFailure {
                    reportedCategoryFailure = true
                    showNote("Some topics could not be grouped and are filed under Other: \(error.localizedDescription)")
                }
                continue
            }
            var replied: [String: String] = [:]
            for line in text.components(separatedBy: .newlines) {
                let parts = line.components(separatedBy: "::")
                guard parts.count == 2 else { continue }
                let topic = parts[0].trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "-• "))
                let category = parts[1].trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                guard !topic.isEmpty, !category.isEmpty, category.count < 40
                else { continue }
                replied[topic.lowercased()] = category
            }
            for topic in chunk {
                guard let category = replied[topic.lowercased()] else { continue }
                // A coined "Artificial Intelligence", "Machine Learning"
                // or kin folds into the one AI shelf.
                if Self.readsAsAI(category) {
                    categories[topic] = Self.aiCategoryName
                    continue
                }
                // Case variants of a coined category fold together.
                if let match = coined.first(where: {
                    $0.caseInsensitiveCompare(category) == .orderedSame
                }) {
                    categories[topic] = match
                } else {
                    coined.append(category)
                    categories[topic] = category
                }
            }
        }
        // The backstop: a topic that plainly says AI files under AI,
        // whatever the model answered — or failed to.
        for topic in unique where Self.readsAsAI(topic) {
            categories[topic] = Self.aiCategoryName
        }
        return categories
    }

    // MARK: Seed links — a book's counterpart document on a Seed space

    /// A book's Seed counterpart: the web URL the reader gave and the
    /// canonical hm:// identity it resolved to — plus which annotations
    /// have already been spoken there, so Share posts each only once.
    struct SeedLink: Codable {
        var webURL: String
        var canonicalID: String
        var sharedAnnotationIDs: Set<String>

        init(webURL: String, canonicalID: String,
             sharedAnnotationIDs: Set<String> = []) {
            self.webURL = webURL
            self.canonicalID = canonicalID
            self.sharedAnnotationIDs = sharedAnnotationIDs
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            webURL = (try? c.decode(String.self, forKey: .webURL)) ?? ""
            canonicalID = (try? c.decode(String.self, forKey: .canonicalID)) ?? ""
            sharedAnnotationIDs =
                (try? c.decode(Set<String>.self, forKey: .sharedAnnotationIDs)) ?? []
        }

        private enum CodingKeys: String, CodingKey {
            case webURL, canonicalID, sharedAnnotationIDs
        }
    }

    /// On-disk container in the shared library folder, beside the
    /// analyses — every device shares the same connections.
    private struct SeedLinksFile: Codable {
        var links: [String: SeedLink] = [:]
        static let filename = "_seed-links.json"

        static func read(from folder: URL) -> SeedLinksFile {
            let url = folder.appendingPathComponent(filename)
            guard let data = try? Data(contentsOf: url),
                  let file = try? JSONDecoder().decode(SeedLinksFile.self, from: data)
            else { return SeedLinksFile() }
            return file
        }

        func write(to folder: URL) {
            let url = folder.appendingPathComponent(Self.filename)
            if let data = try? JSONEncoder().encode(self) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    /// Book address → its Seed link.
    private(set) var seedLinks: [String: SeedLink] = [:]

    private func saveSeedLinks() {
        guard let folder = index.folderURL else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        var file = SeedLinksFile()
        file.links = seedLinks
        file.write(to: folder)
    }

    /// Connects a book to its Seed document: any regular web URL on the
    /// space resolves to the canonical hm:// identity — the page's own
    /// Hypermedia headers, or the site config's registeredAccountUid.
    /// The fetch also learns the document's version, which a comment
    /// must reference.
    func linkSeed(bookAddress: String, urlString: String) async throws {
        let result = try await HypermediaFetcher.fetch(
            urlString: urlString, spaces: hypermedia.spaces)
        hypermedia.rememberDocument(id: result.canonicalID,
                                    origin: result.origin,
                                    version: result.version)
        var link = seedLinks[bookAddress]
            ?? SeedLink(webURL: urlString, canonicalID: result.canonicalID)
        link.webURL = urlString
        link.canonicalID = result.canonicalID
        seedLinks[bookAddress] = link
        saveSeedLinks()
    }

    func unlinkSeed(bookAddress: String) {
        seedLinks.removeValue(forKey: bookAddress)
        saveSeedLinks()
    }

    /// Shares the book's annotations to its Seed document, each as one
    /// signed comment — the quoted words, then the reader's note. Every
    /// annotation is spoken once; re-sharing posts only what is new.
    /// Returns how many were posted.
    @discardableResult
    func shareAnnotationsToSeed(bookAddress: String) async throws -> Int {
        guard var link = seedLinks[bookAddress], !link.canonicalID.isEmpty else {
            throw HypermediaError.serverError("This book is not connected to a Seed document.")
        }
        // The comment must name the document's version; a fresh launch
        // has not fetched one yet — resolve again from the kept URL.
        if hypermedia.documentVersions[link.canonicalID]?.isEmpty != false {
            let result = try await HypermediaFetcher.fetch(
                urlString: link.webURL, spaces: hypermedia.spaces)
            hypermedia.rememberDocument(id: result.canonicalID,
                                        origin: result.origin,
                                        version: result.version)
            link.canonicalID = result.canonicalID
        }
        let waiting = allAnnotations.filter {
            $0.address == bookAddress && !link.sharedAnnotationIDs.contains($0.id)
        }
        var posted = 0
        for item in waiting {
            var parts: [String] = []
            if let exact = item.exact, !exact.isEmpty {
                parts.append("\u{201C}\(exact)\u{201D}")
            }
            if let note = item.annotation.body?.value, !note.isEmpty {
                parts.append(note)
            }
            guard !parts.isEmpty else { continue }
            parts.append("\u{2014} shared from Reader")
            try await hypermedia.postComment(text: parts.joined(separator: "\n"),
                                             on: link.canonicalID, replyTo: nil)
            // Remembered one by one: an error mid-run keeps what was said.
            link.sharedAnnotationIDs.insert(item.id)
            seedLinks[bookAddress] = link
            saveSeedLinks()
            posted += 1
        }
        return posted
    }

    // MARK: Document entity extraction (see EntityExtraction.swift)

    /// Per-document concepts and entities, keyed by record id. Read from
    /// and written to the community folder so visionOS sees the same.
    private(set) var documentExtractions: [String: DocumentExtraction] = [:]

    /// Bulk progress — (done, total) while a run is under way, nil at rest.
    private(set) var extractionProgress: (done: Int, total: Int)?

    /// Which face a venue shows: Articles, the Map, or a relation view.
    /// Held here, not in the venue view — choosing a wide face moves
    /// the venue between ContentView's split-view branches, and local
    /// @State would reset to Articles in the crossing.
    var venueViewMode: VenueViewMode = .documents

    /// True while a venue face other than Articles is showing —
    /// ContentView answers by giving the list pane the whole window,
    /// the same way the wide-list toggle does (gated there on a venue
    /// actually being selected).
    var venueRelationsWantWidth: Bool { venueViewMode != .documents }

    private func saveExtractionsFile() {
        guard let folder = index.folderURL else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        var file = ExtractionsFile()
        file.extractions = documentExtractions
        file.write(to: folder)
    }

    /// Reads every paper in the venue for concepts, keywords, people,
    /// places, technologies, and scientific terms — the whole body, in
    /// context-window-sized chunks, on the local model (Apple's unless
    /// the user chose another; endpoint failures fall back to Apple's).
    /// Already-extracted documents are skipped unless forced; results
    /// persist after every document, so an interrupted run keeps what
    /// it finished.
    func extractEntities(inPublication name: String, force: Bool = false) async {
        guard extractionProgress == nil else { return }
        let records = epubRecords(inPublication: name).filter {
            force || documentExtractions[$0.id]?.isEmpty != false
        }
        guard !records.isEmpty else { return }
        extractionProgress = (0, records.count)
        defer { extractionProgress = nil }
        var reportedFailure = false
        for (position, record) in records.enumerated() {
            extractionProgress = (position, records.count)
            guard !Task.isCancelled else { return }
            let paragraphs = (index.byID[record.id]?.doc.body ?? []).map(\.text)
            guard !paragraphs.isEmpty else { continue }
            // One book that fails costs only itself; the first reason is
            // said once, so a run where the model never answers isn't silent.
            let extraction: DocumentExtraction
            do {
                extraction = try await EntityExtractor.extract(
                    paragraphs: paragraphs, excluding: record.authorList)
            } catch is CancellationError {
                return
            } catch {
                if !reportedFailure {
                    reportedFailure = true
                    showNote("Names could not be found in \u{201C}\(record.title)\u{201D}: \(error.localizedDescription)")
                }
                continue
            }
            documentExtractions[record.id] = extraction
            saveExtractionsFile()
        }
    }

    func pinGlobalAuthor(_ name: String) {
        guard !globalPinnedAuthors.contains(name) else { return }
        globalPinnedAuthors.append(name)
        saveAnalysesFile()
    }

    func unpinGlobalAuthor(_ name: String) {
        globalPinnedAuthors.removeAll { $0 == name }
        saveAnalysesFile()
    }

    /// Sets an author aside from the Authors list (unpinning them: a
    /// person is either kept at hand or out of the way, not both).
    func setAsideGlobalAuthor(_ name: String) {
        guard !globalSetAsideAuthors.contains(name) else { return }
        globalPinnedAuthors.removeAll { $0 == name }
        globalSetAsideAuthors.append(name)
        saveAnalysesFile()
    }

    func bringBackGlobalAuthor(_ name: String) {
        globalSetAsideAuthors.removeAll { $0 == name }
        saveAnalysesFile()
    }

    /// Each author's oldest paper in the library — the Authors list's Date
    /// order — by lowercased name: the book's own date, else its arrival.
    var epubAuthorFirstDates: [String: Date] {
        var dates: [String: Date] = [:]
        for record in shownEPUBRecords {
            let date = record.dateISO.flatMap(LiquidDoc.parseISO8601) ?? record.openedAt
            for author in Set(record.authorList.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
            where !author.isEmpty {
                if let known = dates[author], known <= date { continue }
                dates[author] = date
            }
        }
        return dates
    }

    func pinGlobalTopic(_ name: String) {
        guard !globalPinnedTopics.contains(name) else { return }
        globalPinnedTopics.append(name)
        saveAnalysesFile()
    }

    func unpinGlobalTopic(_ name: String) {
        globalPinnedTopics.removeAll { $0 == name }
        saveAnalysesFile()
    }

    func setAsideAuthor(_ author: String, inPublication pub: String) {
        var entry = publicationAnalyses[pub] ?? PublicationAnalysis()
        entry.setAsideAuthors.insert(author)
        publicationAnalyses[pub] = entry
        analysesRevision += 1
        saveAnalysesFile()
    }

    func setAsideTopic(_ topic: String, inPublication pub: String) {
        var entry = publicationAnalyses[pub] ?? PublicationAnalysis()
        entry.setAsideTopics.insert(topic)
        publicationAnalyses[pub] = entry
        analysesRevision += 1
        saveAnalysesFile()
    }

    /// Papers in a venue whose per-paper topic list contains the given topic.
    func epubRecords(inPublication venue: String, matchingTopic topic: String) -> [EPUBRecord] {
        let analysis = publicationAnalyses[venue]
        return epubRecords(inPublication: venue).filter { record in
            analysis?.paperTopics[record.id]?.contains {
                $0.localizedCaseInsensitiveCompare(topic) == .orderedSame
            } ?? false
        }
    }

    func removeAcquisition(_ id: String) {
        guard let folder = index.folderURL else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        EPUBAcquisitions.remove(id: id, in: folder)
        acquisitions.removeAll { $0.id == id }
    }

    /// Crosses off every To Acquire wish the arriving work answers, and
    /// says so. Every way a work comes in calls this — EPUBs (and the
    /// PDFs and papers converted to them) as they shelve, PDFs and other
    /// documents as they import, and the shelf as a whole at each scan.
    func crossOffAcquisitions(title: String, authors: [String], doi: String?,
                              text: String? = nil) {
        let doi = doi.flatMap { $0.isEmpty ? nil : $0 } ?? text.flatMap(Self.firstDOI(in:))
        let met = acquisitions.filter {
            Self.acquisitionMatch($0, title: title, authors: authors, doi: doi)
        }
        guard !met.isEmpty else { return }
        for wanted in met { removeAcquisition(wanted.id) }
        let names = met.map { "\u{201C}\($0.title)\u{201D}" }.joined(separator: ", ")
        showNote("Now in the library \u{2014} crossed \(names) off To Acquire")
    }

    /// Whether a work answers a wish: the same DOI (however written), or
    /// the same title — a subtitle either side allowed — under the wish's
    /// first author. A wish naming no author matches on a title long
    /// enough to be its own.
    nonisolated static func acquisitionMatch(_ wanted: EPUBAcquisitions.Wanted,
                                             title: String, authors: [String],
                                             doi: String?) -> Bool {
        if let mine = wanted.doi.map(normalizedDOI), !mine.isEmpty,
           let theirs = doi.map(normalizedDOI), !theirs.isEmpty {
            return mine == theirs
        }
        let wantedTitle = acquisitionTitle(wanted.title)
        let arriving = acquisitionTitle(title)
        guard !wantedTitle.isEmpty, !arriving.isEmpty else { return false }
        let (shorter, longer) = wantedTitle.count <= arriving.count
            ? (wantedTitle, arriving) : (arriving, wantedTitle)
        let sameTitle = shorter == longer
            || (shorter.count >= 20 && longer.hasPrefix(shorter + " "))
        guard sameTitle else { return false }
        guard let surname = firstSurname(wanted.author) else { return shorter.count >= 20 }
        let names = acquisitionTitle(authors.joined(separator: " "))
        return (" " + names + " ").contains(" " + surname + " ")
    }

    /// A DOI bare and lowercased: no resolver, no "doi:" prefix.
    nonisolated static func normalizedDOI(_ doi: String) -> String {
        var value = doi.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://doi.org/", "http://doi.org/", "https://dx.doi.org/",
                       "http://dx.doi.org/", "doi.org/", "doi:"] where value.hasPrefix(prefix) {
            value = String(value.dropFirst(prefix.count))
        }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: " .;,"))
    }

    /// The first DOI a document prints — a PDF's front matter usually
    /// carries one, though its metadata rarely does.
    nonisolated static func firstDOI(in text: String) -> String? {
        guard let match = text.range(of: #"10\.\d{4,9}/[^\s"<>]+"#, options: .regularExpression)
        else { return nil }
        return normalizedDOI(String(text[match]))
    }

    /// A title (or names) as words only: lowercased, letters and digits,
    /// single spaces.
    private nonisolated static func acquisitionTitle(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// The wish's first author's surname — "Nelson, Ted and …" and
    /// "Ted Nelson, …" both give "nelson".
    private nonisolated static func firstSurname(_ author: String) -> String? {
        let first = author.components(separatedBy: " and ").first ?? author
        let parts = first.split(separator: ",", maxSplits: 1).map(String.init)
        let name = parts.count > 1 && parts[0].split(separator: " ").count == 1
            ? parts[0]
            : (first.components(separatedBy: CharacterSet(charactersIn: ",;")).first ?? first)
                .split(separator: " ").last.map(String.init) ?? ""
        let surname = acquisitionTitle(name)
        return surname.count >= 2 ? surname : nil
    }

    func addAcquisition(key: String, title: String, author: String, year: Int?, doi: String?) {
        guard !acquisitions.contains(where: { $0.id == key }) else { return }
        guard let folder = index.folderURL else {
            showNote("To Acquire lives in the community folder \u{2014} choose one (File \u{25B8} Choose Community Folder\u{2026}) to keep a list of works to get.")
            return
        }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let item = EPUBAcquisitions.Wanted(id: key, title: title, author: author,
                                           year: year, doi: doi, added: .now)
        EPUBAcquisitions.add(item, in: folder)
        acquisitions.append(item)
    }

    /// The time-spread's first data lines: New York's yearly min/max
    /// temperatures, fetched once from Open-Meteo and mirrored through
    /// the community folder for the Vision Pro's Sankey. Quiet when the
    /// mirror already holds data.
    @ObservationIgnored private var isFetchingSankey = false

    private func ensureSankeyData(in folder: URL) {
        guard !isFetchingSankey,
              SankeySpace.read(from: folder)?.series.isEmpty ?? true else { return }
        isFetchingSankey = true
        Task { @MainActor in
            defer { isFetchingSankey = false }
            guard let series = try? await SankeySpace.temperatureSeries(city: "New York")
            else { return }
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            SankeySpace.write(SankeySpace.Dataset(series: series, modified: .now),
                              to: folder)
        }
    }

    /// Quietly gathers what the shelf's cited works themselves cite —
    /// the second-order references the longer Maps draw — a budgeted
    /// handful per scan, one polite request a second, everything
    /// cached and mirrored for the Vision Pro. The full journal fills
    /// in over a few sessions rather than hammering the services once.
    @ObservationIgnored private var isPrefetchingGraph = false

    private func prefetchCitationGraph(budget: Int = 50) {
        guard CitationGraph.isEnabled, !isPrefetchingGraph else { return }
        isPrefetchingGraph = true
        Task { @MainActor in
            defer { isPrefetchingGraph = false }
            var remaining = budget
            var seen = Set<String>()
            for record in epubRecords {
                guard remaining > 0 else { break }
                guard let doc = index.byID[record.id]?.doc else { continue }
                for reference in doc.references {
                    guard remaining > 0 else { break }
                    let fields = BibTeXParser.first(reference.bibtex)?.fields ?? [:]
                    guard let title = fields["title"] ?? reference.citedAs,
                          !title.isEmpty else { continue }
                    let author = fields["author"] ?? ""
                    let key = CitationGraph.key(title: title, author: author)
                    guard seen.insert(key).inserted,
                          CitationGraph.cached(forKey: key) == nil else { continue }
                    await CitationGraph.references(
                        title: title,
                        author: author,
                        year: fields["year"].flatMap { Int($0.filter(\.isNumber).prefix(4)) },
                        doi: fields["doi"]?.lowercased())
                    remaining -= 1
                }
            }
        }
    }

    /// Publishes every shelf book the community folder lacks into it, as
    /// a packed EPUB — the folder is the library's shared truth, so
    /// visionOS (and any other Mac) reading the same iCloud folder shows
    /// the same journals and the same articles. Files are named by the
    /// book's unpack identity ("<folder>.epub"), the same identity every
    /// import derives, so no device ever re-imports its own copy.
    func mirrorShelfToCommunityFolder() {
        guard let folder = index.folderURL else { return }
        // The walk enumerates the whole iCloud folder and may pack
        // whole books — off the main actor; only the failure note
        // comes back here.
        let records = epubRecords
        let root = Self.epubsRoot
        Task.detached(priority: .utility) {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            // The identities already present, however their files are named
            // — including still-undownloaded iCloud placeholders, so a book
            // another device published is never doubled.
            var present: Set<String> = []
            if let enumerator = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsPackageDescendants]) {
                for case let url as URL in enumerator {
                    var name = url.lastPathComponent
                    if name.hasSuffix(".icloud") {
                        if name.hasPrefix(".") { name.removeFirst() }
                        name = String(name.dropLast(".icloud".count))
                    }
                    guard name.lowercased().hasSuffix(".epub") else { continue }
                    name = String(name.dropLast(".epub".count))
                    let identity = LiquidDoc.identityKeyID(inFileName: name) ?? name
                    present.insert(identity.replacingOccurrences(of: "/", with: "_")
                        .replacingOccurrences(of: ":", with: "_"))
                }
            }
            var failed: [String] = []
            for record in records where !present.contains(record.folder) {
                let destination = folder.appendingPathComponent(record.folder + ".epub")
                // The canonical .epub publishes bit-identically; a record
                // still missing one packs from its cache as before.
                let stored = Self.storedEPUBURL(inFolder: record.folder)
                if FileManager.default.fileExists(atPath: stored.path) {
                    do { try FileManager.default.copyItem(at: stored, to: destination) }
                    catch { failed.append(record.title) }
                    continue
                }
                let unpacked = root.appendingPathComponent(record.folder,
                                                           isDirectory: true)
                guard FileManager.default.fileExists(atPath:
                        unpacked.appendingPathComponent(record.contentSubpath).path),
                      let data = try? OrigamiEPUBExporter.pack(unpackedFolder: unpacked)
                else { continue }
                do { try data.write(to: destination, options: .atomic) }
                catch { failed.append(record.title) }
            }
            // A book that did not publish diverges the shelves in silence —
            // the one word the sync owes the reader is that it happened.
            if let first = failed.first {
                let more = failed.count - 1
                await MainActor.run {
                    NSSound.beep()
                    self.showNote(more > 0
                        ? "“\(first)” (+\(more) more) could not be published to the community folder."
                        : "“\(first)” could not be published to the community folder.")
                }
            }
        }
    }

    // Write access matters: the folder carries the community's contact
    // information (People.json) and the bots' documents, both written by
    // this app.
    private func saveBookmark(for url: URL) {
        guard let data = try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil, relativeTo: nil
        ) else { return }
        UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
    }

    /// Puts the contact directory into the community folder, where the
    /// phone and the headset find it. The user's own record is added
    /// first if the directory does not hold one yet — their name is the
    /// one iOS most needs to offer.
    private func shareContacts(into folder: URL) {
        if people.person(named: authorName) == nil {
            var me = Person(displayName: authorName)
            let identity = authorIdentity
            me.orcid = identity.orcid
            me.affiliation = identity.affiliation
            people.upsert(me)
        }
        people.attach(folder: folder)
        if people.communityWriteFailed {
            showNote("Contact information could not be written to the community folder — choose the folder again (File ▸ Choose Community Folder…) to renew write access.")
        }
    }

    // MARK: - List filtering and sorting

    var filteredEntries: [IndexEntry] {
        var entries = visibleEntries
        switch sortOrder {
        case .byTitle:
            entries.sort { $0.doc.title.localizedCaseInsensitiveCompare($1.doc.title) == .orderedAscending }
        case .byDate:
            entries.sort { $0.doc.listedDate > $1.doc.listedDate }
        }
        return entries
    }

    /// Dialog ▸ Timeline: every letter to and from the user — the
    /// community's letters plus the user's own published copies —
    /// month by month, the newest on top.
    var timelineGroups: [(label: String, entries: [IndexEntry])] {
        var letters = visibleEntries.filter { LettersListView.isLetter($0.doc) }
        let seen = Set(letters.map(\.doc.id))
        letters += drafts.published
            .filter { LettersListView.isLetter($0) && !seen.contains($0.id) && !isArchived($0) }
            .map { IndexEntry(doc: $0) }
        let entries = letters.sorted { $0.doc.listedDate > $1.doc.listedDate }
        var groups: [(label: String, entries: [IndexEntry])] = []
        for entry in entries {
            let label = entry.doc.date?.monthYearText
                ?? entry.doc.created.formatted(.dateTime.year().month(.wide))
            if groups.last?.label == label {
                groups[groups.count - 1].entries.append(entry)
            } else {
                groups.append((label: label, entries: [entry]))
            }
        }
        return groups
    }

    private var visibleEntries: [IndexEntry] {
        var entries = Array(index.byID.values)
        entries.removeAll { isMuted($0.doc.author) }
        // Documents filed under Archived live in the Filed list alone;
        // Everything and the timeline let them go. Any other folder is
        // just a place — its documents stay.
        entries.removeAll { isArchived($0.doc) }
        if !showSuperseded {
            let superseded = index.supersededIDs
            entries.removeAll { superseded.contains($0.id) }
        }
        if !searchText.isEmpty {
            entries = searchNarrowed(entries) { matches($0.doc) }
        }
        return entries
    }

    private func matches(_ doc: LiquidDoc) -> Bool {
        doc.title.localizedCaseInsensitiveContains(searchText)
            || doc.author.localizedCaseInsensitiveContains(searchText)
            || doc.onBehalfOf?.localizedCaseInsensitiveContains(searchText) == true
            || (doc.body ?? []).contains { $0.text.localizedCaseInsensitiveContains(searchText) }
    }

    /// The query the miss beep last answered, so a list recomputing on
    /// every render pass sounds it once per query, not once per pass.
    @ObservationIgnored private var findMissAnswered = ""

    /// Find that never empties a list: when the words match nothing,
    /// the list stands whole — nothing fades, nothing vanishes — and an
    /// error beep answers instead.
    func searchNarrowed<T>(_ all: [T], matches: (T) -> Bool) -> [T] {
        let hits = all.filter(matches)
        if hits.isEmpty, !all.isEmpty {
            if findMissAnswered != searchText {
                findMissAnswered = searchText
                NSSound.beep()
            }
            return all
        }
        return hits
    }

    // MARK: - Authoring

    let drafts = DraftStore()
    /// The Defined Concepts library shared with Author (ConceptLibrary.swift).
    let conceptLibrary = ConceptLibraryModel()
    let people = PersonDirectory()
    /// What the library has taught the on-device model about each person,
    /// revised as their letters arrive. See PersonProfiles.swift.
    let profiles = PersonProfileStore()
    /// Every place the library's notes, letters, and transcripts have
    /// carried — kept even after the documents leave. See LocationView.swift.
    let locations = LocationRecord()

    /// The hook for views: a person's known personality, built on this
    /// Mac from their letters, or nil while there is nothing yet. Any
    /// view coloring people by character reads it from here.
    func personality(for name: String) -> String? {
        profiles.personality(for: name)
    }

    /// The continual pass: folds documents the profiles haven't seen into
    /// their authors' profiles. Called whenever the library index changes;
    /// costs nothing when there is nothing new.
    func digestAuthorProfiles() {
        profiles.digest(entries: Array(index.byID.values))
    }

    /// The bots' continual pass: every library change first refreshes the
    /// shelf from the folder's bot documents, then lets each bot judge
    /// the documents it has not yet seen. Superseded revisions, shelved
    /// letters, and the bot documents themselves are left alone. See
    /// BotsView.swift and BotDocument in LiquidDocWriting.swift.
    func digestBots() {
        bots.sync(entries: index.timeline, folder: index.folderURL)
        let superseded = index.supersededIDs
        let docs = index.byID.values.map(\.doc)
            .filter { !superseded.contains($0.id) && !isArchived($0)
                && $0.documentType != BotDocument.documentType }
        bots.digestAll(documents: docs)
    }

    /// The places pass: folds the locations of notes (desk and folder),
    /// letters, and transcripts into the permanent record of where the
    /// library has been. Called whenever the library index changes.
    func recordLocations() {
        let noteType = LiquidDoc.DocumentType.note.rawValue
        var docs = drafts.documents.filter { $0.documentType == noteType }
        docs += index.byID.values.map(\.doc).filter {
            $0.documentType == noteType
                || LettersListView.isLetter($0)
                || TranscriptsView.isTranscript($0)
        }
        locations.record(docs: docs)
    }
    let portraits = PersonPortraitStore()
    /// Bots: famous people, living or dead, standing in the library as
    /// readers. See BotsView.swift.
    let bots = BotStore()
    /// The letter post: published letters travel by Apple Mail, arriving
    /// ones are filed into the community folder. See LetterPost.swift.
    let letterPost = LetterPostStore()

    init() {
        Self.refreshBookIdentities(epubRecords)
        letterPost.attach(self)
        migrateArchivedIDs()
        connectOverviewPortraits()
        placeFinder.onPlace = { [weak self] place in
            self?.currentPlace = place
        }
        // Launch never asks for location permission — the dialog waits
        // for a deliberate act (publishing, turning sharing on). If
        // permission was already given, the place refreshes quietly.
        refreshPlace(promptIfNeeded: false)
        // The views' index reads the EPUB shelf; build it for the books
        // already on it.
        rebuildEPUBIndex()
        // Books from before the canonical .epub store get their file
        // packed back from the cache, once, quietly.
        Task { await ensureStoredEPUBs() }
    }

    /// The place this Mac last resolved — stamped onto a letter at
    /// publication when Settings ▸ Dialog shares it. See PlaceFinder
    /// in LocationView.swift.
    private(set) var currentPlace: String?
    private let placeFinder = PlaceFinder()

    /// Settings ▸ Dialog ▸ Share General Location: on unless turned off.
    var sharesGeneralLocation: Bool {
        UserDefaults.standard.object(forKey: AppSettings.shareGeneralLocationKey) as? Bool ?? true
    }

    /// Asks for a fresh place, so the next publication carries it.
    /// Never runs while sharing is off, and only shows the system's
    /// permission dialog when the caller is a deliberate act.
    func refreshPlace(promptIfNeeded: Bool = true) {
        // Retired on the Mac (26 Sep 2026, App Review): the letter's
        // general place had no visible switch once the Dialog settings
        // pane was folded away, yet exporting still asked for location.
        // The Location capability is removed; nothing here asks for it.
        // PlaceFinder stays for the day the setting has a home again.
        _ = placeFinder
        return
    }
    var draftEditor: DraftEditor?
    var selectedDraftID: String?
    var selectedArchivedID: String?

    /// Testing aid: while active the whole app takes on the test identity —
    /// new drafts, attention bolding, and correspondent ranking all see the
    /// library as that person. The real identity in Settings stays stored
    /// and returns when switched off.
    var isTestAccountActive: Bool = UserDefaults.standard.bool(forKey: AppSettings.testAccountActiveKey) {
        didSet { UserDefaults.standard.set(isTestAccountActive, forKey: AppSettings.testAccountActiveKey) }
    }

    var testAccountName: String = UserDefaults.standard.string(forKey: AppSettings.testAccountNameKey) ?? "Test Reader" {
        didSet { UserDefaults.standard.set(testAccountName, forKey: AppSettings.testAccountNameKey) }
    }

    var authorName: String {
        get {
            if isTestAccountActive { return testAccountName }
            let stored = UserDefaults.standard.string(forKey: AppSettings.authorNameKey) ?? ""
            return stored.isEmpty ? NSFullUserName() : stored
        }
        set {
            if isTestAccountActive {
                testAccountName = newValue
            } else {
                UserDefaults.standard.set(newValue, forKey: AppSettings.authorNameKey)
            }
        }
    }

    /// The user's identity from Settings, for the Visual-Meta self-citation.
    /// The test account is name-only — it never carries the real title,
    /// ORCID, or affiliation.
    var authorIdentity: AuthorIdentity {
        if isTestAccountActive {
            return AuthorIdentity(name: testAccountName, personalTitle: "", orcid: "", affiliation: "")
        }
        let defaults = UserDefaults.standard
        return AuthorIdentity(
            name: authorName,
            personalTitle: defaults.string(forKey: AppSettings.authorTitleKey) ?? "",
            orcid: defaults.string(forKey: AppSettings.authorORCIDKey) ?? "",
            affiliation: defaults.string(forKey: AppSettings.authorAffiliationKey) ?? ""
        )
    }

    func newDraft() {
        // Words selected in the document being read travel into the new
        // document — captured before focus moves away. Selected in a
        // transcript, they are lifted as an extract on the speaker's
        // behalf; selected anywhere else they start a reply, the reader
        // choosing its kind; with nothing selected there is nothing to
        // ask — a new document is a Letter, the core kind.
        let selection = readingSelection()
        saveDraftIfNeeded()
        if let selection, let speaker = selection.speaker, let paragraph = selection.paragraph {
            liftExtract(statement: selection.text, speaker: speaker,
                        paragraph: paragraph, from: selection.doc)
            return
        }
        if let selection {
            guard let relation = askReplyKind(about: selection.doc) else { return }
            startDiscourse(relation, about: selection.doc)
            // The selected words arrive as a citation (§4).
            draftEditor?.insertPlainText(
                ContextActionBuilder.quote(selection.text, from: selection.doc))
            return
        }
        do {
            let doc = try drafts.create(author: authorName,
                                        documentType: LiquidDoc.DocumentType.letter.rawValue)
            sidebarSelection = .drafts
            editDraft(doc)
        } catch {
            NSSound.beep()
            showNote("Could not create document: \(error.localizedDescription)")
        }
    }

    /// A new book: the long form begins like any draft, declared a book
    /// from birth so it lives under Books.
    func newBook() {
        saveDraftIfNeeded()
        do {
            let doc = try drafts.create(author: authorName,
                                        documentType: LiquidDoc.DocumentType.book.rawValue)
            sidebarSelection = .bookDrafts
            editDraft(doc)
        } catch {
            NSSound.beep()
            showNote("Could not create book: \(error.localizedDescription)")
        }
    }

    /// A new note on the desk: no questions asked, straight into the
    /// editor. Notes made elsewhere (voice capture and other producers)
    /// arrive through the folder instead.
    func newNote() {
        saveDraftIfNeeded()
        do {
            let doc = try drafts.create(author: authorName,
                                        documentType: LiquidDoc.DocumentType.note.rawValue)
            sidebarSelection = .notes
            selectedNoteID = doc.id
            editDraft(doc)
        } catch {
            NSSound.beep()
            showNote("Could not create note: \(error.localizedDescription)")
        }
    }

    /// The reply pop-up, shown only when words were selected: the new
    /// document answers the one being read — in which manner? Nil means
    /// the author thought better of it.
    private func askReplyKind(about doc: LiquidDoc) -> DocumentRelation? {
        let alert = NSAlert()
        alert.messageText = "New Reply"
        alert.informativeText = "The selected words travel into a reply to “\(doc.title)”. What kind of reply?"
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        for relation in DocumentRelation.discourseActions {
            popup.addItem(withTitle: relation.actionTitle ?? relation.rawValue)
        }
        popup.sizeToFit()
        alert.accessoryView = popup
        alert.window.initialFirstResponder = popup
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return DocumentRelation.discourseActions[popup.indexOfSelectedItem]
    }

    /// The live selection in the focused reader text view, with the
    /// paragraph it sits in and — in a transcript — whose words these are:
    /// the paragraph's own speaker, or the nearest attributed statement
    /// above. Nil when nothing is selected or the focus is not on read
    /// text, so plain ⌘N stays an empty document.
    private func readingSelection() -> (text: String, doc: LiquidDoc,
                                        paragraph: LiquidDoc.Paragraph?,
                                        speaker: String?)? {
        guard let textView = NSApp.keyWindow?.firstResponder
                as? ReaderTextView.ReaderNSTextView,
              let doc = textView.doc else { return nil }
        let range = textView.selectedRange()
        guard range.length > 0 else { return nil }
        let text = (textView.string as NSString).substring(with: range)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var speaker: String?
        if let paragraph = textView.paragraph {
            speaker = paragraph.speaker
            if speaker == nil, let body = doc.body,
               let index = body.firstIndex(where: { $0.id == paragraph.id }) {
                speaker = body[..<index].reversed().compactMap(\.speaker).first
            }
        }
        return (text, doc, textView.paragraph, speaker)
    }

    func editDraft(_ doc: LiquidDoc) {
        guard draftEditor?.docID != doc.id else { return }
        openEPUB = nil   // editing leaves the EPUB reader
        saveDraftIfNeeded()
        let editor = DraftEditor(doc: doc, package: drafts.package(for: doc.id))
        editor.conceptLibrary = conceptLibrary
        draftEditor = editor
        selectedDraftID = doc.id
    }

    /// Saves the editor's text as the draft's `.liquid` package; the
    /// library lists the document derived from what was written.
    func saveDraft() {
        guard let draftEditor else { return }
        let doc = draftEditor.buildDocument()
        do {
            let saved = try drafts.save(text: draftEditor.textStorage,
                                        citations: draftEditor.citationList,
                                        exportSettings: draftEditor.exportSettings, for: doc)
            draftEditor.markSaved(saved, package: drafts.package(for: doc.id))
            authorName = draftEditor.author
        } catch {
            NSSound.beep()
            showNote("Could not save: \(error.localizedDescription)")
        }
    }

    /// Hands the draft being written to Author: the same `.liquid`
    /// package, saved first, opened there. Author's absence is said plainly.
    func openDraftInAuthor() {
        guard let draftEditor else { return }
        // Always written first, changes or none: the package on disk must
        // be the current one, under the current rules of what a package
        // carries — a file saved under older rules would otherwise travel.
        saveDraft()
        let url = drafts.fileURL(for: draftEditor.docID)
        let workspace = NSWorkspace.shared
        // Author's identifier carries its historic spelling.
        let candidates = ["com.liquid.auhor.osx", "com.liquid.author.osx", "com.liquid.author"]
        guard let authorApp = candidates.lazy.compactMap({ workspace.urlForApplication(withBundleIdentifier: $0) }).first
            ?? workspace.urlForApplication(toOpen: url).flatMap({ app in
                app.lastPathComponent.lowercased().hasPrefix("author") ? app : nil
            }) else {
            NSSound.beep()
            showNote("Author is not installed on this Mac — the draft is at \(url.path)")
            return
        }
        workspace.open([url], withApplicationAt: authorApp, configuration: NSWorkspace.OpenConfiguration())
    }

    func saveDraftIfNeeded() {
        if draftEditor?.hasUnsavedChanges == true {
            saveDraft()
        }
    }

    /// ⌘W while writing: the just-opened editor closes instead of the
    /// window. An untouched empty document is deleted — nothing worth
    /// keeping is lost; anything with words is saved and stays in
    /// Drafts. The view goes back one, to wherever the writer stood
    /// before the document opened.
    func closeEditor() {
        guard let draftEditor else { return }
        let doc = draftEditor.buildDocument()
        let bodyIsEmpty = (doc.body ?? []).allSatisfy {
            $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let titleUnset = doc.title.trimmingCharacters(in: .whitespaces).isEmpty
            || doc.title == "Untitled"
        if bodyIsEmpty && titleUnset && doc.attention.isEmpty {
            deleteDraft(draftEditor.original)
        } else {
            saveDraftIfNeeded()
            self.draftEditor = nil
            selectedDraftID = nil
        }
        if let previousSidebarSelection, previousSidebarSelection != sidebarSelection {
            sidebarSelection = previousSidebarSelection
        }
    }

    func deleteDraft(_ doc: LiquidDoc) {
        drafts.delete(doc)
        if draftEditor?.docID == doc.id {
            draftEditor = nil
            selectedDraftID = nil
        }
    }

    /// Deletes a note wherever it lives: the file — a desk note's or a
    /// community-folder note's — goes to the Trash, recoverable there.
    func deleteNote(_ doc: LiquidDoc) {
        if drafts.documents.contains(where: { $0.id == doc.id }) {
            deleteDraft(doc)
            return
        }
        do {
            try FileManager.default.trashItem(at: doc.fileURL, resultingItemURL: nil)
            index.rescan()
        } catch {
            NSSound.beep()
            showNote("Could not delete “\(doc.title)”: \(error.localizedDescription)")
        }
    }

    /// Deletes a published copy: its file goes to the Trash. Copies the
    /// letter post already delivered stay with their recipients.
    func deletePublished(_ doc: LiquidDoc) {
        drafts.trashPublished(doc)
    }

    /// Exports the open editor's live contents (saving first). ⌘⇧E
    /// does the right thing for the kind: a book exports as an Origami
    /// Text EPUB; everything else exports as .origamitext.
    func exportDraft() {
        guard let draftEditor else { return }
        saveDraftIfNeeded()
        // Origami Text authors to EPUB — the format's distributable form —
        // regardless of the draft's internal kind. The export sheet asks
        // Author's questions first (front matter, authors, venue,
        // abstract, keywords); the answers stay with the draft.
        draftEditor.requestExport = true
    }

    /// The export sheet's answer: the settings are the draft's now, and
    /// the EPUB is written with them.
    func exportDraft(with settings: ExportSettings) {
        guard let draftEditor else { return }
        draftEditor.exportSettings = settings
        saveDraft()
        exportEPUB(draftEditor.buildDocument(), frontMatter: settings.frontMatter)
    }

    func export(draft doc: LiquidDoc) {
        if draftEditor?.docID == doc.id {
            exportDraft()
        } else {
            exportEPUB(doc)
        }
    }

    /// Exports the document as an Origami Text EPUB — the format's
    /// EPUB 3 profile: one semantic HTML file, Visual-Meta in the
    /// package and on the page. See OrigamiEPUB.swift. The header's
    /// extent follows the draft's export settings unless given.
    func exportEPUB(_ doc: LiquidDoc, frontMatter: ExportSettings.FrontMatter? = nil) {
        let style = frontMatter
            ?? drafts.package(for: doc.id)?.exportSettings.frontMatter
            ?? .full
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.epub]
        // The name carries the whole identity — full title, author, and
        // moment — so it stays unique and, unrenamed, the address
        // derives from it, exactly like the ecosystem's PDFs.
        panel.nameFieldStringValue = doc.identityFileName(extension: "epub")
        panel.canCreateDirectories = true
        panel.message = "Export this document as an Origami Text EPUB — readable in any EPUB reader, its Visual-Meta carried within."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try OrigamiEPUBExporter.$frontMatterStyle.withValue(style.rawValue) {
                try OrigamiEPUBExporter.write(
                    doc: doc,
                    resolve: { [index] id in index.byID[LiquidAddress.canonical(id)]?.doc },
                    to: url)
            }
            // Exporting a draft as an EPUB publishes it, exactly as the
            // .origamitext export does: the draft retires, and the
            // published .origamitext copy (appendix and all) becomes
            // the read-only record. Books never enter the letter post —
            // they travel as EPUBs, by hand.
            if drafts.documents.contains(where: { $0.id == doc.id }) {
                let record = VisualMeta.appendingAppendix(to: doc, identity: authorIdentity)
                try drafts.markPublished(draftID: doc.id, publishedDoc: record)
                if draftEditor?.docID == doc.id {
                    draftEditor = nil
                    selectedDraftID = nil
                }
                if doc.documentType == LiquidDoc.DocumentType.book.rawValue {
                    sidebarSelection = .booksPublished
                }
                if let published = drafts.published.first(where: { $0.id == doc.id }) {
                    open(published)
                }
                showNote("Published “\(doc.title)” as an EPUB")
            } else {
                showNote("Exported “\(url.lastPathComponent)”")
            }
        } catch {
            NSSound.beep()
            showNote("EPUB export failed: \(error.localizedDescription)")
        }
    }

    func exportDocument(_ doc: LiquidDoc) {
        refreshPlace()   // so the next publication has a fresh place
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType("info.futuretextlab.origami-doc") ?? .json]
        panel.nameFieldStringValue = doc.suggestedExportFileName
        panel.canCreateDirectories = true
        panel.message = "Export this document as .origamitext for sharing."

        // Provenance: much shared work is AI-produced (meeting summaries
        // especially). The author stays the human name — the one who
        // reviewed it and stands by it — and the AI production is declared
        // in the document and its Visual-Meta.
        let aiCheckbox = NSButton(checkboxWithTitle: "Produced by AI on behalf of \(doc.author)",
                                  target: nil, action: nil)
        aiCheckbox.state = doc.aiOnBehalf ? .on : .off

        // A document carrying someone else's words — a statement lifted
        // from a transcript — declares whose they are the same way: the
        // exporter stays the author, the speaker is named on the record.
        // One's own words need no declaration, so a speaker who is the
        // author themselves is not offered.
        var behalfCheckbox: NSButton?
        if let onBehalfOf = doc.onBehalfOf,
           onBehalfOf.caseInsensitiveCompare(doc.author) != .orderedSame {
            let checkbox = NSButton(checkboxWithTitle: "Exported by \(doc.author) on behalf of \(onBehalfOf)",
                                    target: nil, action: nil)
            checkbox.state = .on
            behalfCheckbox = checkbox
        }

        // Document type: what the author declares this to be, so readers
        // can triage without opening it. "None" leaves it unspecified.
        // The vocabulary is open — a token this app doesn't know (from
        // another writer) stays choosable so export never drops it.
        var typeTokens = LiquidDoc.DocumentType.allCases.map(\.rawValue)
        var typeLabels = LiquidDoc.DocumentType.allCases.map(\.displayName)
        if let existing = doc.documentType, !typeTokens.contains(existing) {
            typeTokens.append(existing)
            typeLabels.append(existing)
        }
        let typeControl = NSSegmentedControl(labels: ["None"] + typeLabels,
                                             trackingMode: .selectOne,
                                             target: nil, action: nil)
        // An undeclared document defaults to Letter — the core kind; the
        // author can still choose differently, or None.
        let letterSegment = (typeTokens.firstIndex(of: LiquidDoc.DocumentType.letter.rawValue) ?? -1) + 1
        typeControl.selectedSegment = doc.documentType.flatMap { typeTokens.firstIndex(of: $0) }.map { $0 + 1 }
            ?? letterSegment
        let typeRow = NSStackView(views: [NSTextField(labelWithString: "This document is:"), typeControl])
        typeRow.orientation = .horizontal
        typeRow.spacing = 8

        let stack = NSStackView(views: [typeRow, aiCheckbox] + (behalfCheckbox.map { [$0] } ?? []))
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        // The panel sizes itself to the accessory view; a generous minimum
        // width keeps the whole export file name readable in the Save As
        // field. This must be an Auto Layout constraint — a frame size set
        // on the stack view is recomputed away before the panel reads it.
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: 920).isActive = true
        panel.accessoryView = stack

        guard panel.runModal() == .OK, let url = panel.url else { return }
        var doc = doc
        doc.aiOnBehalf = aiCheckbox.state == .on
        if let behalfCheckbox, behalfCheckbox.state == .off {
            doc.onBehalfOf = nil
        }
        // Older lifted documents may still carry a self-referential name.
        if doc.onBehalfOf?.caseInsensitiveCompare(doc.author) == .orderedSame {
            doc.onBehalfOf = nil
        }
        doc.documentType = typeControl.selectedSegment > 0 ? typeTokens[typeControl.selectedSegment - 1] : nil
        // A letter carries the place it was written when the author
        // shares it (Settings ▸ Dialog ▸ Share General Location) — a
        // place name, never coordinates, per the format.
        if doc.documentType == LiquidDoc.DocumentType.letter.rawValue,
           doc.location == nil, sharesGeneralLocation {
            doc.location = currentPlace
        }
        do {
            // Shared copies carry their metadata on the page, as an appendix.
            let exportDoc = VisualMeta.appendingAppendix(to: doc, identity: authorIdentity)
            try exportDoc.jsonData().write(to: url, options: .atomic)
            // Exporting a draft publishes it: the draft retires, the
            // published copy becomes the read-only record.
            if drafts.documents.contains(where: { $0.id == doc.id }) {
                try drafts.markPublished(draftID: doc.id, publishedDoc: exportDoc)
                if draftEditor?.docID == doc.id {
                    draftEditor = nil
                    selectedDraftID = nil
                }
                if let publishedDoc = drafts.published.first(where: { $0.id == doc.id }) {
                    sidebarSelection = .published
                    open(publishedDoc)
                }
                showNote("Published “\(doc.title)”")
                // Publishing is what puts a letter in the post.
                letterPost.notePublished(exportDoc)
            } else {
                showNote("Exported “\(url.lastPathComponent)”")
            }
        } catch {
            NSSound.beep()
            showNote("Export failed: \(error.localizedDescription)")
        }
    }

    /// Export to XR: merges the chosen documents and people into a copy of
    /// an Author (.liquid) document as Map nodes and connections.
    func exportToXR(documentIDs: Set<String>, people: Set<String>, includeConnections: Bool) {
        // The Author document that receives the web.
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = true   // .liquid packages show as folders if Author's type isn't registered
        openPanel.treatsFilePackagesAsDirectories = false
        openPanel.allowsMultipleSelection = false
        openPanel.message = "Choose the Author document (.liquid) whose Map will receive the export. It is copied, not modified."
        openPanel.prompt = "Receive Into"
        guard openPanel.runModal() == .OK, let source = openPanel.url else { return }

        let savePanel = NSSavePanel()
        savePanel.message = "Where to save the new Author document carrying the Origami web."
        savePanel.nameFieldStringValue = source.deletingPathExtension()
            .lastPathComponent + " + Origami.liquid"
        savePanel.canCreateDirectories = true
        guard savePanel.runModal() == .OK, var destination = savePanel.url else { return }
        if destination.pathExtension != "liquid" {
            destination.appendPathExtension("liquid")
        }

        var nodes: [AuthorMapExporter.Node] = []
        var connections: [AuthorMapExporter.Connection] = []
        let docs = documentIDs.compactMap { index.byID[$0]?.doc }.sorted { $0.listedDate < $1.listedDate }
        for doc in docs {
            let firstText = doc.body?.first(where: { $0.heading == nil && !$0.displayText.isEmpty })?
                .displayText.prefix(300)
            nodes.append(.init(key: doc.id,
                               phrase: doc.title,
                               description: "\(doc.displayAuthor), \(doc.listedDateText) — Origami document \(doc.id).\n\n\(firstText ?? "")",
                               author: doc.displayAuthor,
                               tag: nil,
                               url: "origamitext://open/\(doc.id)",
                               date: doc.created,
                               z: 0))
        }
        for name in people.sorted() {
            let record = self.people.person(named: name)
            let affiliation = record?.affiliation.isEmpty == false ? " \(record?.affiliation ?? "")." : ""
            nodes.append(.init(key: "person:\(name)",
                               phrase: name,
                               description: "Voice in the Origami community.\(affiliation)",
                               author: "",
                               tag: "person",
                               url: nil,
                               date: .now,
                               z: 0.4))
        }
        if includeConnections {
            for doc in docs {
                // Citations and discourse between exported documents.
                for link in doc.links where documentIDs.contains(LiquidAddress.canonical(link.to)) {
                    connections.append(.init(fromKey: doc.id, toKey: LiquidAddress.canonical(link.to)))
                }
                // Authorship, and who spoke in which meeting.
                if people.contains(doc.author) {
                    connections.append(.init(fromKey: "person:\(doc.author)", toKey: doc.id))
                }
                for speaker in Set((doc.body ?? []).compactMap(\.speaker)) where people.contains(speaker) {
                    connections.append(.init(fromKey: "person:\(speaker)", toKey: doc.id))
                }
            }
        }

        do {
            let added = try AuthorMapExporter.export(nodes: nodes, connections: connections,
                                                     from: source, to: destination)
            showNote("Exported \(added) nodes to “\(destination.lastPathComponent)” — open it in Author and choose the “Origami Web” layout.")
        } catch {
            NSSound.beep()
            showNote("Export to XR failed: \(error.localizedDescription)")
        }
    }

    /// Exports a library manifest: a dated snapshot of what the community
    /// folder holds, as an ordinary .origamitext document. Produced only on
    /// request — it is a record of a moment, never a maintained index; the
    /// folder itself remains the sole authority on what the library is.
    func exportLibraryManifest() {
        guard let folderURL = index.folderURL else {
            showNote("Choose a community folder first (File \u{25B8} Choose Community Folder\u{2026}) \u{2014} the manifest describes it.")
            return
        }
        let author = authorName
        let created = Date.now
        let id = LiquidAddress.makeID(author: author, created: created) { candidate in
            self.index.byID[candidate] != nil
                || self.drafts.documents.contains { $0.id == candidate }
        }
        let entries = index.timeline
        let authorCount = Set(entries.map { $0.doc.author.lowercased() }).count
        let folderName = folderURL.lastPathComponent
        let dateText = created.formatted(date: .long, time: .shortened)

        var paragraphs: [LiquidDoc.Paragraph] = []
        func add(_ text: String, heading: Int? = nil) {
            paragraphs.append(LiquidDoc.Paragraph(id: "p\(paragraphs.count + 1)",
                                                  heading: heading, text: text))
        }
        add("This is a snapshot of the library in “\(folderName)” as \(author) saw it on \(dateText): \(entries.count) \(entries.count == 1 ? "document" : "documents") by \(authorCount) \(authorCount == 1 ? "author" : "authors"). It was produced from the folder on request and is true only for that moment — the folder of documents is always the authority. Each entry ends with the document's address, which resolves in any library holding the document.")
        for entry in entries {
            let doc = entry.doc
            var line = "\(doc.title) — \(doc.displayAuthor), \(doc.listedDateText)"
            if let type = doc.documentType { line += " · \(type)" }
            if index.supersededIDs.contains(doc.id) { line += " · superseded" }
            if index.retractedIDs.contains(doc.id) { line += " · retracted" }
            add(line + " [\(doc.id)]")
        }
        if !index.unreadableFiles.isEmpty {
            add("Files not readable at snapshot time", heading: 2)
            for file in index.unreadableFiles {
                add("\(file.fileURL.lastPathComponent) — \(file.reason)")
            }
        }

        let doc = LiquidDoc(format: LiquidDoc.knownFormat,
                            id: id,
                            title: "Library Manifest — \(folderName), \(dateText)",
                            author: author,
                            created: created,
                            body: paragraphs,
                            links: [],
                            wraps: nil,
                            documentType: "manifest",
                            fileURL: FileManager.default.temporaryDirectory
                                .appendingPathComponent(id)
                                .appendingPathExtension(LiquidDoc.fileExtension))

        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType("info.futuretextlab.origami-doc") ?? .json]
        panel.nameFieldStringValue = doc.suggestedExportFileName
        panel.canCreateDirectories = true
        panel.message = "Save a dated snapshot of the library. Saved into the community folder, it becomes a visible document like any other."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let exportDoc = VisualMeta.appendingAppendix(to: doc, identity: authorIdentity)
            try exportDoc.jsonData().write(to: url, options: .atomic)
            showNote("Exported manifest of \(entries.count) documents")
        } catch {
            NSSound.beep()
            showNote("Manifest export failed: \(error.localizedDescription)")
        }
    }

    /// The File ▸ Open… command. Presents an Open panel for any supported
    /// file: an EPUB or a PDF opens to read, while a Word, Markdown, or
    /// transcript file imports into a new draft. Routing (open vs. import)
    /// is decided by `openFile(at:)`.
    func openDocumentFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        // EPUBs and PDFs open; every other kind the importer reads —
        // LaTeX, ACM XML, Word, Markdown, HTML, ODT, BibTeX, CSL-JSON,
        // gemtext — imports, becoming an EPUB (or a draft) on the way in.
        panel.allowedContentTypes = Self.openableContentTypes
        panel.message = "Open an EPUB or a PDF to read it, or any importable document to import it."
        panel.prompt = "Open"
        panel.setContentSize(NSSize(width: 450, height: 600))
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        openFiles(panel.urls, importing: false)
    }

    /// Imports an Author (.liquid) document, a Markdown (.md) file, or a
    /// Word (.docx/.doc) file as a new draft, ready to edit and export as .origamitext.
    func importDocumentFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true   // .liquid packages show as folders if Author's type isn't registered
        // A whole folder's worth at once: click, shift-click, and ⌘A
        // all work in the panel, and every chosen file imports.
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        // Keep this short: NSOpenPanel lays the message out on one line and
        // grows the window to fit it, then won't shrink below that width.
        panel.message = "Import an EPUB (or a zip of a whole conference), Word, Markdown, PDF, transcript, LaTeX (zip/.tex), ACM XML, or gemtext file — or a folder of them."
        panel.prompt = "Import"
        // Room to browse. The panel is user-resizable on its own — touching
        // its style mask breaks the sandboxed panel's dragging — and macOS
        // remembers the size and sidebar width the user leaves it with.
        panel.setContentSize(NSSize(width: 450, height: 600))
        // The sidebar (Favorites and locations) is out of reach: the
        // system panel takes its width from Finder's preference domain
        // (FK_SidebarWidth2 in com.apple.finder), which a sandboxed app
        // cannot write. Users widen it by dragging the divider; macOS
        // keeps it system-wide.
        guard panel.runModal() == .OK else { return }
        openFiles(panel.urls, importing: true)
    }

    /// Extensions the importer understands. Anything else opened or dropped
    /// is treated as a native Origami Document and decoded (see `openFile`).
    static let importableExtensions: Set<String> = [
        "epub", "pdf", "doc", "docx", "md", "markdown", "txt", "rtf", "rtfd", "liquid",
        "zip", "tex", "xml", "gmi", "gemini",
        "html", "htm", "xhtml", "odt", "tgz", "tar", "gz", "bib",
        "ris", "enw", "typ", "adoc", "asciidoc", "rst"
    ]

    /// Documents that cite, and the bibliography files that can go with
    /// them when chosen or dropped together.
    static let citingExtensions: Set<String> = ["tex", "md", "markdown", "txt", "typ",
                                                "adoc", "asciidoc", "rst"]
    static func isBibliographyFile(_ url: URL) -> Bool {
        switch url.pathExtension.lowercased() {
        case "bib", "ris", "enw": return true
        case "json": return FormatSources.isCSLJSON(at: url)
        case "xml": return ReferenceFormats.isEndNoteXML(at: url)
        default: return false
        }
    }

    /// Several files arriving at once — chosen in a panel, dropped, or
    /// opened from Finder. A document that cites (LaTeX, Markdown,
    /// Typst, AsciiDoc, reStructuredText) arriving with bibliography
    /// files (BibTeX, RIS, EndNote, CSL-JSON) imports WITH them, a full
    /// paper with its references; the bibliographies are not filed on
    /// their own. Anything else goes one by one, as `open` says.
    func openFiles(_ urls: [URL], importing: Bool) {
        let documents = urls.filter { Self.citingExtensions.contains($0.pathExtension.lowercased()) }
        let bibliographies = documents.isEmpty ? [] : urls.filter(Self.isBibliographyFile)
        for url in urls where !bibliographies.contains(url) {
            if !bibliographies.isEmpty, documents.contains(url) {
                importFile(at: url, companions: bibliographies)
            } else if importing {
                importFile(at: url)
            } else {
                openFile(at: url)
            }
        }
    }

    /// A bare .tex, its bibliography found: files given with it first;
    /// else the ones it names or keeps beside it — and, when the sandbox
    /// hides those, one question for the folder, asked at the import the
    /// person started.
    func importTeXWithBibliography(at url: URL, companions: [URL]) {
        guard url.pathExtension.lowercased() == "tex" else {
            importLaTeX(at: url)
            return
        }
        let given = companions.compactMap { companion -> String? in
            let scoped = companion.startAccessingSecurityScopedResource()
            defer { if scoped { companion.stopAccessingSecurityScopedResource() } }
            return ReferenceFormats.bibtexText(at: companion)
        }.joined(separator: "\n")
        if given.isEmpty, LaTeXImporter.needsBibliography(ofTeXAt: url),
           let folder = requestFolderAccess(
            for: url.deletingLastPathComponent(),
            reason: "“\(url.lastPathComponent)” cites a bibliography kept beside it. Allow Reader to read its folder?") {
            let scopedFolder = folder.startAccessingSecurityScopedResource()
            defer { if scopedFolder { folder.stopAccessingSecurityScopedResource() } }
            importLaTeX(at: url)
            return
        }
        importLaTeX(at: url, extraBibliography: given)
    }

    /// What File ▸ Open… offers: every importable kind, plus JSON (a
    /// CSL-JSON list or a reference dataset). RTFD and Author packages
    /// are named by their real types — their extensions alone resolve
    /// to dynamic types a panel cannot match.
    static var openableContentTypes: [UTType] {
        var types = (importableExtensions.union(["json"]))
            .sorted()
            .compactMap { UTType(filenameExtension: $0) }
            .filter { !$0.isDynamic }
        types.append(.rtfd)
        if let liquid = UTType(filenameExtension: "liquid", conformingTo: .package) {
            types.append(liquid)
        }
        return types
    }

    /// Imports one file into a new draft — a PDF with a text layer, a Word
    /// or Markdown file, a plain-text or RTF meeting transcript, or an
    /// Author document. An EPUB joins the shelf as-is instead (never
    /// converted). Shared by the Import… panel, files opened from Finder
    /// or dropped on the app icon, and files dropped into the window.
    // MARK: - Import an EPUB and render it in a publisher's format

    /// One EPUB, chosen and read, waiting for a format to be picked.
    struct FormatConversion: Identifiable {
        let id = UUID()
        let url: URL
        let doc: LiquidDoc
        /// What the publication itself says it is, so the sheet can show
        /// the person which paper they are about to convert.
        var title: String { doc.title }
        /// Which of the front-matter fields the paper actually carries.
        /// A renderer can only place what the document states, so this is
        /// worth showing before anything is written rather than after.
        var missing: [String] {
            var out: [String] = []
            if doc.authors.isEmpty && doc.displayAuthor.isEmpty { out.append("authors") }
            if doc.authorAffiliations.isEmpty && doc.affiliations.isEmpty {
                out.append("affiliations")
            }
            if doc.abstract?.isEmpty ?? true { out.append("abstract") }
            if doc.ccsConcepts.isEmpty { out.append("subject classification") }
            if doc.keywords.isEmpty { out.append("keywords") }
            if doc.publication?.isEmpty ?? true { out.append("venue") }
            if doc.references.isEmpty { out.append("references") }
            return out
        }
    }

    /// File ▸ Import to Format… — the second half of the workflow.
    /// A paper is written in Author and exported as an Origami EPUB;
    /// this reads that EPUB and renders it in a publisher's format. The
    /// document says what it is; the format decides what it looks like.
    func importEPUBToFormat() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = FormatSources.contentTypes
        panel.message = "Choose a paper to render in a publisher's format — an EPUB, "
            + "Word, OpenDocument, LaTeX (a .tex, a project zip or an arXiv source "
            + "tarball), Markdown, HTML, JATS XML, PDF, or a .bib / CSL-JSON reference list."
        panel.prompt = "Choose"
        panel.setContentSize(NSSize(width: 450, height: 600))
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            // Each kind through the richest reader the app has; an EPUB
            // through the same conversion the reader uses, so a paper
            // renders from exactly what a person would have read.
            let loaded = try FormatSources.load(url, fallbackAuthor: authorName)
            formatConversion = FormatConversion(url: url, doc: loaded.doc)
            // The sheet lives on the library window, which a book opened
            // from Finder leaves closed; a fresh one presents it on appear.
            bringLibraryWindowForward()
            if let first = loaded.notices.first { showNote(first) }
        } catch {
            showNote("Could not read \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// Writes the chosen format beside the EPUB, as a folder holding the
    /// LaTeX, the bibliography and the images — everything needed to
    /// compile, and nothing outside it.
    ///
    /// The bundle is the deliverable rather than the PDF because a
    /// sandboxed build cannot reliably run a TeX installation it does not
    /// own. Where one is reachable, `compile` turns it into the PDF in
    /// the same step.
    /// What a Format run is asked to produce.
    struct FormatOptions {
        var style: ACMLaTeX.Style = .sigconf
        var publisher: ACMLaTeX.Publisher = .acm
        var rights: ACMLaTeX.Rights? = nil
        var event: ACMLaTeX.Conference? = nil
        var alsoEPUB = true
        /// Off unless kept in the sheet: a publisher's edition leaves out
        /// the Visual-Meta colophon — the paper's own and the one an
        /// EPUB would otherwise end with.
        var colophon = false
        var compile = true
        /// ACM's `<proceeding_acronym>-<paper_ID>` for the upload ZIP;
        /// empty takes the source file's name.
        var uploadName = ""

        var suffix: String { publisher == .acm ? style.rawValue : publisher.fileSuffix }
        var label: String { publisher == .acm ? style.label : publisher.label }
    }

    /// What a Format run produced — each output on its own, so a failing
    /// EPUB never costs the PDF and every failure says which output it was.
    struct FormatOutcome {
        var folder: URL
        var epub: URL?
        var epubError: String?
        var pdf: URL?
        var pdfError: String?
        /// ACM's upload ZIP, when the publisher is ACM.
        var upload: URL?
        var uploadError: String?
        /// Said when the installed acmart is older than CTAN's current.
        var acmartNotice: String?
    }

    @discardableResult
    func writeFormat(_ style: ACMLaTeX.Style, of conversion: FormatConversion,
                     publisher: ACMLaTeX.Publisher = .acm,
                     rights: ACMLaTeX.Rights? = nil,
                     edited: LiquidDoc? = nil, event: ACMLaTeX.Conference? = nil,
                     alsoEPUB: Bool = false, colophon: Bool = false,
                     compile: Bool, uploadName: String = "") -> URL? {
        let options = FormatOptions(style: style, publisher: publisher, rights: rights,
                                    event: event, alsoEPUB: alsoEPUB, colophon: colophon,
                                    compile: compile, uploadName: uploadName)
        // The sandbox granted the chosen EPUB, not the folder it sits in,
        // so writing a new folder beside it was refused ("no permission
        // to save"). A save panel grants the write; it opens beside the
        // EPUB with the bundle's usual name, so accepting it changes
        // nothing but the permission.
        let panel = NSSavePanel()
        panel.directoryURL = conversion.url.deletingLastPathComponent()
        panel.nameFieldStringValue = conversion.url
            .deletingPathExtension().lastPathComponent + "." + options.suffix
        panel.message = "Where should the \(options.label) version be written?"
        panel.prompt = compile ? "Render" : "Write"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let folder = panel.url else { return nil }
        // A figure prints its own caption; Author's italic credit lines
        // under it would print it a second time.
        let doc = ACMLaTeX.withoutFigureCreditLines(edited ?? conversion.doc)
        let sourceName = conversion.url.deletingPathExtension().lastPathComponent
        showNote(compile ? "Rendering\u{2026}" : "Writing\u{2026}")
        Task { @MainActor in
            do {
                let outcome = try await writeFormatBundle(doc, sourceName: sourceName,
                                                          options: options, to: folder)
                reportFormat(outcome, options: options)
            } catch {
                showNote("Could not write the LaTeX bundle: \(error.localizedDescription)")
            }
        }
        return folder
    }

    /// The whole Format run without any panel: the LaTeX bundle, then —
    /// independently — the EPUB and the PDF. Callable from a test or the
    /// debugger with a folder the app may write.
    func writeFormatBundle(_ doc: LiquidDoc, sourceName: String, options: FormatOptions,
                           to folder: URL) async throws -> FormatOutcome {
        let bundle = ACMLaTeX.bundle(for: doc, publisher: options.publisher,
                                     style: options.style, rights: options.rights,
                                     event: options.event, colophon: options.colophon)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try bundle.latex.write(to: folder.appendingPathComponent("paper.tex"),
                               atomically: true, encoding: .utf8)
        if !bundle.bibtex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try bundle.bibtex.write(to: folder.appendingPathComponent("refs.bib"),
                                    atomically: true, encoding: .utf8)
        }
        if !bundle.images.isEmpty {
            let images = folder.appendingPathComponent("images")
            try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
            for (name, data) in bundle.images {
                try data.write(to: images.appendingPathComponent(name))
            }
        }
        try (options.publisher == .acm ? ACMLaTeX.Bundle.readme(for: options.style)
                                       : ACMLaTeX.readme(for: options.publisher))
            .write(to: folder.appendingPathComponent("README.txt"),
                   atomically: true, encoding: .utf8)

        var outcome = FormatOutcome(folder: folder)
        if options.alsoEPUB {
            // The same corrected paper as an Origami EPUB in the
            // publisher's house style — its references set their way,
            // its rights the ones chosen here.
            var epubDoc = ACMLaTeX.movingFrontMatterOutOfBody(doc)
            if !options.colophon { epubDoc = ACMLaTeX.withoutColophon(epubDoc) }
            let chosen = options.rights ?? ACMLaTeX.Rights.stated(by: doc) ?? .ccBy
            epubDoc.license = ACMLaTeX.rightsStatement(
                chosen, doc: epubDoc,
                event: options.event ?? ACMLaTeX.conferenceFromReference(epubDoc))
            epubDoc.licenseURI = chosen.ccType.map {
                "https://creativecommons.org/licenses/\($0)/4.0/"
            }
            let url = folder.appendingPathComponent("\(sourceName) (\(options.label)).epub")
            do {
                try OrigamiEPUBExporter.write(doc: epubDoc, resolve: { _ in nil }, to: url,
                                              houseStyle: options.publisher.houseStyle,
                                              colophon: options.colophon)
                outcome.epub = url
            } catch {
                outcome.epubError = String(describing: error)
            }
        }
        if options.compile {
            // CTAN's current acmart, built once per release and placed
            // beside paper.tex, so TeX uses it whatever version the
            // installation carries. Not part of the ACM upload.
            if options.publisher == .acm {
                await ACMartVersion.prepareCurrent()
                ACMartVersion.supply(into: folder)
            }
            if let pdf = await ACMLaTeX.makePDF(in: folder) {
                outcome.pdf = pdf
            } else {
                outcome.pdfError = "TeX could not finish the PDF; paper.log says why"
            }
            // The acmart TeX really used, from the log, against CTAN's
            // current release — an old class can be sent back by TAPS.
            if options.publisher == .acm {
                ACMartVersion.recordInstalled(fromLogIn: folder)
                _ = await ACMartVersion.refreshLatest()
                if let status = ACMartVersion.status(), status.outdated {
                    outcome.acmartNotice = status.text
                }
            }
        }
        // ACM's upload: <acronym>-<paper ID>.zip holding pdf/ and Source/.
        // It needs the PDF, so it is made only once there is one.
        if options.publisher == .acm {
            let name = ACMLaTeX.uploadFileName(options.uploadName)
                ?? ACMLaTeX.uploadFileName(sourceName) ?? "paper"
            if let pdf = outcome.pdf {
                do {
                    outcome.upload = try Self.writeACMUpload(in: folder, pdf: pdf, name: name)
                } catch {
                    outcome.uploadError = "the ACM upload ZIP could not be written: "
                        + error.localizedDescription
                }
            } else {
                outcome.uploadError = "ACM's upload ZIP needs the PDF, so it was not made"
            }
        }
        return outcome
    }

    /// ACM's upload package, exactly as the TAPS instructions lay it out:
    ///
    ///     <name>.zip
    ///       pdf/<name>.pdf
    ///       Source/<name>.tex
    ///       Source/refs.bib, Source/images/…   (the supporting files)
    ///
    /// The supporting files keep their names, since the .tex reads them
    /// by those names; only the paper and its PDF take the upload name.
    /// Nothing TeX left behind (.aux, .log, .bbl) and none of Origami's
    /// own extras (README, EPUB) go in.
    private static func writeACMUpload(in folder: URL, pdf: URL, name: String) throws -> URL {
        let fm = FileManager.default
        var zip = ZipWriter()
        zip.add("pdf/\(name).pdf", try Data(contentsOf: pdf))
        zip.add("Source/\(name).tex",
                try Data(contentsOf: folder.appendingPathComponent("paper.tex")))
        let bib = folder.appendingPathComponent("refs.bib")
        if fm.fileExists(atPath: bib.path) {
            zip.add("Source/refs.bib", try Data(contentsOf: bib))
        }
        let images = folder.appendingPathComponent("images")
        if let names = try? fm.contentsOfDirectory(atPath: images.path) {
            for image in names.sorted() where !image.hasPrefix(".") {
                zip.add("Source/images/\(image)",
                        try Data(contentsOf: images.appendingPathComponent(image)))
            }
        }
        let url = folder.appendingPathComponent("\(name).zip")
        try zip.finished().write(to: url, options: .atomic)
        return url
    }

    #if DEBUG
    /// The Format self-test, run at launch when asked — a file named
    /// `RUN-FORMAT-SELFTEST` in the community folder's `.check` folder:
    /// every EPUB in the community folder's `.check` folder, through
    /// every publisher, by the exact path the Format sheet takes — the
    /// app's own import, EPUB writer and PDF step — with a report written
    /// beside them. Debug builds only; the trigger file is removed as it starts.
    func runFormatSelfTestIfRequested() {
        guard let community = index.folderURL else { return }
        let scoped = community.startAccessingSecurityScopedResource()
        let check = community.appendingPathComponent(".check")
        let trigger = check.appendingPathComponent("RUN-FORMAT-SELFTEST")
        guard FileManager.default.fileExists(atPath: trigger.path) else {
            if scoped { community.stopAccessingSecurityScopedResource() }
            return
        }
        try? FileManager.default.removeItem(at: trigger)
        Task { @MainActor in
            defer { if scoped { community.stopAccessingSecurityScopedResource() } }
            let inputs = ((try? FileManager.default.contentsOfDirectory(
                at: check, includingPropertiesForKeys: nil)) ?? [])
                .filter { FormatSources.extensions.contains($0.pathExtension.lowercased())
                    || $0.lastPathComponent.lowercased().hasSuffix(".tar.gz") }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            var report: [String] = []
            for input in inputs {
                let doc: LiquidDoc
                do {
                    doc = try FormatSources.load(input, fallbackAuthor: authorName).doc
                } catch {
                    report.append("\(input.lastPathComponent): IMPORT FAILED \(error.localizedDescription)")
                    continue
                }
                report.append("\(input.lastPathComponent): refs=\(doc.references.count) "
                              + "authors=\(doc.authors) colophon=\(ACMLaTeX.hasColophon(doc))")
                for publisher in ACMLaTeX.Publisher.allCases {
                    let options = FormatOptions(publisher: publisher, colophon: true)
                    // The extension stays in the name: Article.docx and
                    // Article.html must not write over each other.
                    let folder = check.appendingPathComponent("out")
                        .appendingPathComponent(input.lastPathComponent + "." + options.suffix)
                    do {
                        let outcome = try await writeFormatBundle(
                            doc, sourceName: input.deletingPathExtension().lastPathComponent,
                            options: options, to: folder)
                        report.append("  \(options.suffix): pdf=\(outcome.pdf != nil) "
                            + "epub=\(outcome.epub != nil)"
                            + (outcome.epubError.map { " EPUB-ERROR: \($0)" } ?? "")
                            + (outcome.pdfError.map { " PDF-ERROR: \($0)" } ?? ""))
                    } catch {
                        report.append("  \(options.suffix): BUNDLE FAILED \(error)")
                    }
                }
            }
            try? report.joined(separator: "\n")
                .write(to: check.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
        }
    }
    #endif

    private func reportFormat(_ outcome: FormatOutcome, options: FormatOptions) {
        var parts: [String] = ["Wrote \(outcome.folder.lastPathComponent)"]
        if outcome.pdf != nil { parts.append("PDF") }
        if outcome.epub != nil { parts.append("EPUB") }
        if let upload = outcome.upload { parts.append("ACM upload \(upload.lastPathComponent)") }
        var note = parts.joined(separator: " · ")
        if let error = outcome.epubError { note += " — the EPUB failed: \(error)" }
        if let error = outcome.pdfError { note += " — \(error)" }
        if let error = outcome.uploadError, outcome.pdfError == nil { note += " — \(error)" }
        if let notice = outcome.acmartNotice { note += " — \(notice)" }
        showNote(note)
        if let pdf = outcome.pdf, outcome.epubError == nil {
            NSWorkspace.shared.open(pdf)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([outcome.folder])
        }
    }

    func importFile(at url: URL, companions: [URL] = []) {
        // Files arriving by Finder-open or drag carry their sandbox access
        // as a security-scoped resource; the Import… panel grants access a
        // different way, so starting it here is harmless there and necessary
        // for the open/drop paths.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // A plain folder imports as a batch into the library; document
        // packages (.liquid, .rtfd) are directories too and read on as
        // single documents.
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
           isDirectory.boolValue,
           !Self.importableExtensions.contains(url.pathExtension.lowercased()) {
            importFolder(at: url)
            return
        }
        do {
            let title: String
            let author: String
            let body: [LiquidDoc.Paragraph]
            var date: LiquidDate?
            var documentType: String?
            var concepts: [LiquidDoc.Concept] = []
            var layouts: [LiquidDoc.Layout] = []
            var mapConnections: [LiquidDoc.MapConnection] = []
            var references: [LiquidDoc.Reference] = []
            var tables: [LiquidDoc.Table] = []
            var assets: [LiquidDoc.Asset] = []
            let importedLinks: [LiquidDoc.Link] = []
            let preservedID: String? = nil
            switch url.pathExtension.lowercased() {
            case "zip", "tex":
                // A zip carrying EPUBs is a whole conference in one
                // file — every book joins the shelf. Any other zip is
                // a LaTeX project becoming an EPUB in the library, not
                // a draft — the reverse of Author's LaTeX export.
                if url.pathExtension.lowercased() == "zip",
                   importEPUBBundle(at: url) { return }
                importTeXWithBibliography(at: url, companions: companions)
                return
            case "xml" where ReferenceFormats.isEndNoteXML(at: url):
                // An EndNote library export: a reference list, as a .bib is.
                importConverted(at: url)
                return
            case "xml":
                // Likewise an ACM Digital Library paper (BITS/JATS XML).
                importBITS(at: url)
                return
            case "html", "htm", "xhtml", "odt", "tgz", "tar", "gz", "bib", "ris", "enw":
                // Kinds Import to Format reads — a web page, OpenDocument,
                // an arXiv source tarball, a .bib reference list — filed
                // into the library as EPUBs, the way LaTeX is.
                importConverted(at: url)
                return
            case "json":
                // A CSL-JSON reference list (Zotero's export) becomes a
                // reference-list EPUB; any other JSON is tried as a
                // reference dataset, as Open does.
                if FormatSources.isCSLJSON(at: url) {
                    importConverted(at: url)
                } else {
                    queueReferenceDatasetImport(url)
                }
                return
            case "gmi", "gemini":
                // A gemtext page: parsed, filed on the shelf, and read —
                // a read-only source, its bytes kept unmodified beside it.
                importGemtext(at: url)
                return
            case "md", "markdown", "txt", "typ", "adoc", "asciidoc", "rst":
                // A file that reads as a meeting transcript (speaker names
                // before statements) keeps its attributions structurally.
                // Typst, AsciiDoc and reStructuredText read through the
                // Markdown importer (MarkupBridges.swift).
                let text = try String(contentsOf: url, encoding: .utf8)
                let plainKind = ["md", "markdown", "txt"].contains(url.pathExtension.lowercased())
                if plainKind, TranscriptImporter.looksLikeTranscript(text) {
                    let result = TranscriptImporter.importText(
                        text, fallbackTitle: url.deletingPathExtension().lastPathComponent)
                    title = result.title
                    author = authorName
                    body = result.body
                    date = result.date
                    documentType = LiquidDoc.DocumentType.transcript.rawValue
                } else {
                    var result = try MarkupImport.importFile(at: url, companions: companions)
                    // Figures and a bibliography beside the file are out
                    // of the sandbox's reach until the person grants the
                    // folder — asked here, at the import they started.
                    if result.needsFolderAccess,
                       let folder = requestFolderAccess(
                        for: url.deletingLastPathComponent(),
                        reason: "“\(url.lastPathComponent)” uses figures or a bibliography beside it. Allow Reader to read its folder?") {
                        let scopedFolder = folder.startAccessingSecurityScopedResource()
                        defer { if scopedFolder { folder.stopAccessingSecurityScopedResource() } }
                        result = try MarkupImport.importFile(at: url, companions: companions)
                    }
                    // A paper — citations resolved against a bibliography,
                    // or footnotes — goes the proceedings path, as an ACM
                    // Word paper does: an EPUB whose citations and notes
                    // are live links. A plain note stays a draft to edit.
                    if result.isPaper {
                        importMarkdownPaper(result, from: url)
                        return
                    }
                    title = result.title
                    author = result.author ?? authorName
                    body = result.body
                    tables = result.tables
                    assets = result.assets
                    if let first = result.notices.first { showNote(first) }
                }
            case "rtf", "rtfd":
                // Meeting transcripts arrive as rich text; the plain text
                // is what matters.
                let attributed = try NSAttributedString(url: url, options: [:],
                                                        documentAttributes: nil)
                let text = attributed.string.strippingEmbeddedObjectMarkers
                let fallbackTitle = url.deletingPathExtension().lastPathComponent
                if TranscriptImporter.looksLikeTranscript(text) {
                    let result = TranscriptImporter.importText(text, fallbackTitle: fallbackTitle)
                    title = result.title
                    author = authorName
                    body = result.body
                    date = result.date
                    documentType = LiquidDoc.DocumentType.transcript.rawValue
                } else {
                    title = fallbackTitle
                    author = authorName
                    body = LiquidDoc.parseBody(from: text)
                }
            case "doc", "docx":
                // The ACM template's papers go the proceedings path — a
                // full EPUB through the exporter — never into a draft.
                if ACMWordPaper.isPaper(at: url) {
                    importWordPaper(at: url)
                    return
                }
                let result = try WordImporter.importFile(at: url)
                title = result.title
                author = result.author ?? authorName
                body = result.body
                assets = result.assets
                tables = result.tables
                references = result.references
                if let first = result.notices.first {
                    let more = result.notices.count - 1
                    showNote(more > 0 ? "\(first) (+\(more) more)" : first)
                }
            case "epub":
                // An EPUB imports whole and stays an EPUB: onto the
                // shelf as-is, never converted to a draft — a round
                // trip through the draft grows the reference list.
                openEPUBFile(at: url)
                return
            case "pdf":
                // Born-digital PDFs come across as paragraphs; a PDF
                // carrying Visual-Meta supplies its own title, author,
                // and date. Scans are declined with the reason.
                let result = try PDFImporter.importFile(at: url)
                title = result.title
                author = result.author ?? authorName
                body = result.body
                date = result.date
            default:
                let result = try AuthorImporter.importDocument(at: url)
                title = result.title
                author = result.author ?? authorName
                body = result.body
                // The knowledge layer arrives with the words: glossary
                // as concepts, the Map's arrangements as layouts, the
                // citation store as BibTeX references.
                concepts = result.concepts
                layouts = result.layouts
                mapConnections = result.mapConnections
                references = result.references
                // An Author document is the long form: it arrives as a
                // book, drafts under Books, and publishes as an EPUB.
                documentType = LiquidDoc.DocumentType.book.rawValue
            }
            let created = Date.now
            // An arriving document that names its own address keeps it,
            // unless something here already answers to it — then this
            // import is a copy and mints a fresh identity.
            let id: String
            if let preservedID = preservedID.map(LiquidAddress.canonical),
               LiquidAddress.isValid(preservedID),
               index.byID[preservedID] == nil,
               !drafts.documents.contains(where: { $0.id == preservedID }),
               !drafts.published.contains(where: { $0.id == preservedID }) {
                id = preservedID
            } else {
                id = LiquidAddress.makeID(author: author, created: created) { candidate in
                    self.index.byID[candidate] != nil
                        || self.drafts.documents.contains { $0.id == candidate }
                }
            }
            let doc = LiquidDoc(format: LiquidDoc.knownFormat,
                                id: id,
                                title: title,
                                author: author,
                                created: created,
                                body: body,
                                links: importedLinks,
                                wraps: nil,
                                date: date,
                                documentType: documentType,
                                concepts: concepts,
                                layouts: layouts,
                                mapConnections: mapConnections,
                                references: references,
                                tables: tables,
                                assets: assets,
                                fileURL: drafts.fileURL(for: id))
            try drafts.save(doc)
            // A PDF (or any document) that answers a To Acquire wish
            // fulfils it — its DOI is read from the text it prints.
            crossOffAcquisitions(
                title: title, authors: [author], doi: nil,
                text: body.prefix(60).map(\.text).joined(separator: "\n"))
            // The draft opens where its kind lives on the sidebar.
            switch documentType {
            case LiquidDoc.DocumentType.book.rawValue:
                sidebarSelection = .bookDrafts
            case LiquidDoc.DocumentType.transcript.rawValue:
                sidebarSelection = .transcriptDrafts
            default:
                sidebarSelection = .drafts
            }
            editDraft(doc)
            let speakerNames = Set(body.compactMap(\.speaker))
            if speakerNames.isEmpty {
                showNote("Imported “\(title)” (\(body.count) paragraphs)")
            } else {
                showNote("Imported meeting transcript “\(title)” — \(body.count) statements by \(speakerNames.count) speakers")
            }
        } catch {
            NSSound.beep()
            showNote("Import failed: \(error.localizedDescription)")
        }
    }

    /// Lifts one transcript statement into a new draft of its own: the
    /// speaker's words become the body, a citation links back to the
    /// statement in the source, and `onBehalfOf` records whose words they
    /// are — the user is the author who prepares and exports the document,
    /// on the speaker's behalf. Publishing on someone's behalf also
    /// addresses them: the speaker starts on the attention list, visible
    /// as a removable chip in the editor.
    func liftStatement(_ paragraph: LiquidDoc.Paragraph, from source: LiquidDoc) {
        guard let speaker = paragraph.speaker else { return }
        liftExtract(statement: paragraph.displayText, speaker: speaker,
                    paragraph: paragraph, from: source)
    }

    /// The lift itself, for a whole statement or any selected span of one:
    /// the words become the body of a new extract draft, cited back to
    /// their paragraph, `onBehalfOf` the speaker.
    func liftExtract(statement: String, speaker: String,
                     paragraph: LiquidDoc.Paragraph, from source: LiquidDoc) {
        let author = authorName
        let isOwnWords = speaker.caseInsensitiveCompare(author) == .orderedSame
        let created = Date.now
        let id = LiquidAddress.makeID(author: author, created: created) { candidate in
            self.index.byID[candidate] != nil
                || self.drafts.documents.contains { $0.id == candidate }
        }
        let body = [
            LiquidDoc.Paragraph(id: "p1", heading: nil, text: statement),
            LiquidDoc.Paragraph(id: "p2", heading: nil,
                                text: "Spoken by \(speaker) in “\(source.title)”, \(source.listedDateText) [\(source.id)#\(paragraph.id)]"),
        ]
        // The way back: a span-scoped citation to the statement it was
        // lifted from.
        let link = LiquidDoc.Link(to: source.id, fragment: paragraph.id,
                                  rel: DocumentRelation.cites.rawValue, span: statement)
        let doc = LiquidDoc(format: LiquidDoc.knownFormat,
                            id: id,
                            title: "\(speaker) — \(source.title)",
                            author: author,
                            created: created,
                            body: body,
                            links: [link],
                            wraps: nil,
                            attention: isOwnWords ? [] : [speaker],
                            date: source.date,
                            // Lifting your own statement needs no
                            // declaration — you speak for yourself.
                            onBehalfOf: isOwnWords ? nil : speaker,
                            // The act names the kind: lifted from a
                            // transcript, this is an extract.
                            documentType: LiquidDoc.DocumentType.extract.rawValue,
                            fileURL: drafts.fileURL(for: id))
        do {
            try drafts.save(doc)
            sidebarSelection = .drafts
            editDraft(doc)
            showNote("Lifted \(speaker)’s statement into a new draft")
        } catch {
            NSSound.beep()
            showNote("Could not lift statement: \(error.localizedDescription)")
        }
    }

    /// Lift from the open draft's editor: the draft is saved first, so the
    /// citation in the lifted document points at a real, stable paragraph
    /// address in the transcript.
    func liftStatement(fromDraftParagraph paragraphText: String) {
        guard draftEditor != nil else { return }
        saveDraftIfNeeded()
        guard let source = draftEditor?.original else { return }
        let statement = paragraphText.trimmingCharacters(in: .whitespaces)
        guard let paragraph = (source.body ?? [])
            .first(where: { $0.speaker != nil && $0.text == statement }) else { return }
        liftStatement(paragraph, from: source)
    }

    // MARK: - Correspondents and muting

    /// The people the user most interacts with through documents — linked
    /// to or from, and addressed for attention — ranked by interaction
    /// count; other library authors fill the list up to ten.
    var topCorrespondents: [String] {
        var counts: [String: Int] = [:]
        func credit(_ name: String) {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !authorIdentity.matches(author: trimmed) else { return }
            counts[trimmed, default: 0] += 1
        }
        for entry in index.byID.values {
            let mine = authorIdentity.matches(author: entry.doc.author)
            for link in entry.doc.links {
                guard let target = index.byID[link.to] else { continue }
                if mine {
                    credit(target.doc.creditedAuthor)
                } else if authorIdentity.matches(author: target.doc.author) {
                    credit(entry.doc.creditedAuthor)
                }
            }
            if mine {
                entry.doc.attention.forEach(credit)
            } else if entry.doc.attention.contains(where: { authorIdentity.matches(author: $0) }) {
                credit(entry.doc.creditedAuthor)
            }
        }
        var ranked = counts
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map(\.key)
        if ranked.count < 10 {
            let already = Set(ranked.map { $0.lowercased() })
            let others = Set(index.byID.values.map {
                $0.doc.author.trimmingCharacters(in: .whitespaces)
            })
            .filter { !$0.isEmpty && !authorIdentity.matches(author: $0) && !already.contains($0.lowercased()) }
            .sorted()
            ranked.append(contentsOf: others)
        }
        return Array(ranked.prefix(10))
    }

    /// People whose documents are hidden from the library lists. The files
    /// themselves are untouched.
    var mutedAuthors: [String] = UserDefaults.standard.stringArray(forKey: "mutedAuthors") ?? [] {
        didSet { UserDefaults.standard.set(mutedAuthors, forKey: "mutedAuthors") }
    }

    func isMuted(_ author: String) -> Bool {
        let trimmed = author.trimmingCharacters(in: .whitespaces)
        return mutedAuthors.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    /// The note now selected in the Notes list.
    var selectedNoteID: String?

    /// Notes, newest first: the desk's own quick documents plus any notes
    /// that arrived through the community folder — voice capture and
    /// other producers write notes too.
    var filteredNotes: [LiquidDoc] {
        let noteType = LiquidDoc.DocumentType.note.rawValue
        var seen: Set<String> = []
        var notes: [LiquidDoc] = []
        for doc in drafts.documents where doc.documentType == noteType {
            if seen.insert(doc.id).inserted { notes.append(doc) }
        }
        for entry in index.timeline where entry.doc.documentType == noteType {
            if seen.insert(entry.doc.id).inserted { notes.append(entry.doc) }
        }
        let sorted = notes.sorted { $0.listedDate > $1.listedDate }
        guard !searchText.isEmpty else { return sorted }
        return searchNarrowed(sorted) { matches($0) }
    }

    var filteredDrafts: [LiquidDoc] {
        // Notes keep their own place in the sidebar.
        let all = drafts.documents.filter {
            $0.documentType != LiquidDoc.DocumentType.note.rawValue
        }
        guard !searchText.isEmpty else { return all }
        return searchNarrowed(all) { matches($0) }
    }

    var filteredPublished: [LiquidDoc] {
        // A shelved published letter shows in the Library's Archived
        // list alone, like every archived document.
        let all = drafts.published.filter { !isArchived($0) }
        guard !searchText.isEmpty else { return all }
        return searchNarrowed(all) { matches($0) }
    }

    var filteredArchived: [LiquidDoc] {
        let all = drafts.archived
        guard !searchText.isEmpty else { return all }
        return searchNarrowed(all) { matches($0) }
    }

    /// Shelves a draft: it leaves Drafts for Archived, nothing deleted.
    func archiveDraft(_ doc: LiquidDoc) {
        if draftEditor?.docID == doc.id {
            saveDraftIfNeeded()
            draftEditor = nil
            selectedDraftID = nil
        }
        do {
            try drafts.archive(doc)
            showNote("Archived “\(doc.title)” — find it under Archived")
        } catch {
            NSSound.beep()
            showNote("Could not archive: \(error.localizedDescription)")
        }
    }

    /// Corrects a document's declared type in place: import can guess
    /// (a transcript), the reader can overrule, and the correction is
    /// written into the file itself, wherever it lives. Any Visual-Meta
    /// appendix baked into the body has its document-type field corrected
    /// too, so the page and the JSON never disagree.
    func setDocumentType(_ doc: LiquidDoc, to type: LiquidDoc.DocumentType) {
        let correctedBody: [LiquidDoc.Paragraph]? = doc.body.map { body in
            guard let oldType = doc.documentType else { return body }
            return body.map { paragraph in
                guard paragraph.text.contains("document-type = {\(oldType)}") else { return paragraph }
                return LiquidDoc.Paragraph(
                    id: paragraph.id,
                    heading: paragraph.heading,
                    text: paragraph.text.replacingOccurrences(of: "document-type = {\(oldType)}",
                                                              with: "document-type = {\(type.rawValue)}"),
                    speaker: paragraph.speaker)
            }
        }
        let updated = LiquidDoc(format: doc.format, id: doc.id, title: doc.title,
                                author: doc.author, created: doc.created,
                                body: correctedBody, links: doc.links, wraps: doc.wraps,
                                attention: doc.attention, date: doc.date,
                                aiOnBehalf: doc.aiOnBehalf, onBehalfOf: doc.onBehalfOf,
                                documentType: type.rawValue, fileURL: doc.fileURL)
        do {
            try updated.jsonData().write(to: doc.fileURL, options: .atomic)
            if drafts.documents.contains(where: { $0.id == doc.id })
                || drafts.published.contains(where: { $0.id == doc.id })
                || drafts.archived.contains(where: { $0.id == doc.id }) {
                drafts.reload()
            } else {
                index.rescan()
            }
            refreshCurrent(with: updated)
            showNote("“\(doc.title)” is now a \(type.displayName.lowercased())")
        } catch {
            NSSound.beep()
            showNote("Could not change the type: \(error.localizedDescription)")
        }
    }

    /// Declares a document a transcript and processes it as one: every
    /// paragraph opening "Name: …" gains its structural speaker, and
    /// the declared type — on the page and in the Visual-Meta appendix
    /// both — becomes transcript, so lifting, speaker attribution, and
    /// Summary & Notes all apply. The correction is written into the
    /// document itself, like the type corrections the reader already
    /// makes; everything else the document carries rides through.
    func processTranscript(_ doc: LiquidDoc) {
        let transcript = LiquidDoc.DocumentType.transcript.rawValue
        let appendix = doc.visualMetaParagraphIDs
        // Attribution follows the importer's principle: a name earns
        // its statements by recurring — real conversation alternates —
        // or by already being someone the community knows. A colon
        // after a few words of prose ("The problem is this: …") does
        // not make a speaker.
        var nameCounts: [String: Int] = [:]
        for paragraph in doc.body ?? []
        where paragraph.heading == nil && !appendix.contains(paragraph.id) {
            if let name = TranscriptImporter.speakerName(inStatement: paragraph.text) {
                nameCounts[name, default: 0] += 1
            }
        }
        let existingSpeakers = Set((doc.body ?? []).compactMap(\.speaker))
        func qualifies(_ name: String) -> Bool {
            (nameCounts[name] ?? 0) >= 2
                || existingSpeakers.contains(name)
                || people.person(named: name) != nil
        }
        var attributed = 0
        let body: [LiquidDoc.Paragraph]? = doc.body.map { body in
            body.map { paragraph in
                var text = paragraph.text
                if let oldType = doc.documentType, oldType != transcript,
                   text.contains("document-type = {\(oldType)}") {
                    text = text.replacingOccurrences(of: "document-type = {\(oldType)}",
                                                     with: "document-type = {\(transcript)}")
                }
                var speaker = paragraph.speaker
                if speaker == nil, paragraph.heading == nil, !appendix.contains(paragraph.id),
                   let name = TranscriptImporter.speakerName(inStatement: text),
                   qualifies(name) {
                    speaker = name
                    attributed += 1
                }
                return LiquidDoc.Paragraph(id: paragraph.id, heading: paragraph.heading,
                                           text: text, speaker: speaker)
            }
        }
        let updated = LiquidDoc(format: doc.format, id: doc.id, title: doc.title,
                                author: doc.author, created: doc.created,
                                body: body, links: doc.links, wraps: doc.wraps,
                                attention: doc.attention, date: doc.date,
                                aiOnBehalf: doc.aiOnBehalf, onBehalfOf: doc.onBehalfOf,
                                documentType: transcript,
                                location: doc.location,
                                concepts: doc.concepts,
                                layouts: doc.layouts,
                                mapConnections: doc.mapConnections,
                                references: doc.references,
                                fileURL: doc.fileURL)
        do {
            try updated.jsonData().write(to: doc.fileURL, options: .atomic)
            if drafts.documents.contains(where: { $0.id == doc.id })
                || drafts.published.contains(where: { $0.id == doc.id })
                || drafts.archived.contains(where: { $0.id == doc.id }) {
                drafts.reload()
            } else {
                index.rescan()
            }
            refreshCurrent(with: updated)
            showNote(attributed > 0
                     ? "Processed “\(doc.title)” as a transcript — \(attributed) \(attributed == 1 ? "statement" : "statements") attributed"
                     : "“\(doc.title)” is now a transcript")
        } catch {
            NSSound.beep()
            showNote("Could not process the transcript: \(error.localizedDescription)")
        }
    }

    // MARK: - Transcript summaries

    /// Every document that `summarizes` this transcript — in the
    /// library or on the desk.
    private func summaryDocuments(for transcript: LiquidDoc) -> [LiquidDoc] {
        (index.byID.values.map(\.doc) + drafts.documents).filter { doc in
            doc.links.contains {
                $0.rel == DocumentRelation.summarizes.rawValue
                    && LiquidAddress.canonical($0.to) == transcript.id
            }
        }
    }

    /// The transcript's summary document, when one exists: the newest
    /// document that `summarizes` it.
    func transcriptSummaryDocument(for transcript: LiquidDoc) -> LiquidDoc? {
        summaryDocuments(for: transcript).max { $0.created < $1.created }
    }

    /// Writes a summary beside its transcript as an ordinary linked
    /// document: into the community folder (Visual-Meta appendix and
    /// all) for a library transcript, or onto the desk as a draft for
    /// a transcript still being prepared — publishable and shareable
    /// like anything else. Redoing replaces: this author's earlier
    /// summaries of the same transcript go to the Trash.
    @discardableResult
    func saveTranscriptSummary(_ summary: TranscriptSummary,
                               for transcript: LiquidDoc) -> LiquidDoc? {
        let author = authorName
        guard !author.isEmpty else {
            showNote("Set your name in Settings → Author first — the summary carries it.")
            return nil
        }
        let id = LiquidAddress.makeID(author: author, created: summary.generated) { candidate in
            self.index.byID[candidate] != nil
                || self.drafts.documents.contains { $0.id == candidate }
        }
        let inLibrary = index.byID[transcript.id] != nil
        let fileURL = inLibrary
            ? transcript.fileURL.deletingLastPathComponent()
                .appendingPathComponent(id)
                .appendingPathExtension(LiquidDoc.fileExtension)
            : drafts.fileURL(for: id)
        var doc = summary.makeDocument(for: transcript, author: author,
                                       id: id, fileURL: fileURL)
        if inLibrary {
            // Shared copies carry their metadata on the page.
            doc = VisualMeta.appendingAppendix(to: doc, identity: authorIdentity)
        }
        let superseded = summaryDocuments(for: transcript)
            .filter { authorIdentity.matches(author: $0.author) }
        do {
            try doc.jsonData().write(to: fileURL, options: .atomic)
            for old in superseded where old.id != id {
                try? FileManager.default.trashItem(at: old.fileURL, resultingItemURL: nil)
            }
            if inLibrary {
                index.rescan()
            } else {
                drafts.reload()
            }
            showNote(inLibrary
                     ? "Saved “\(doc.title)” into the library, linked to the transcript"
                     : "Saved “\(doc.title)” to Drafts, linked to the transcript")
            return doc
        } catch {
            NSSound.beep()
            showNote("Could not save the summary: \(error.localizedDescription)")
            return nil
        }
    }

    /// Removes a summary document: its file goes to the Trash,
    /// recoverable there like every other deletion.
    func removeTranscriptSummary(_ doc: LiquidDoc) {
        try? FileManager.default.trashItem(at: doc.fileURL, resultingItemURL: nil)
        if drafts.documents.contains(where: { $0.id == doc.id }) {
            drafts.reload()
        } else {
            index.rescan()
        }
    }

    /// Replaces the reader's current document in place (same id), so a
    /// correction shows immediately without a navigation step.
    private func refreshCurrent(with doc: LiquidDoc) {
        guard history.indices.contains(historyPosition),
              history[historyPosition].doc.id == doc.id else { return }
        history[historyPosition] = Destination(doc: doc, fragment: history[historyPosition].fragment)
    }

    /// Returns an archived draft to Drafts, exactly as it left.
    func unarchiveDraft(_ doc: LiquidDoc) {
        do {
            try drafts.unarchive(doc)
            if selectedArchivedID == doc.id { selectedArchivedID = nil }
            showNote("“\(doc.title)” is a draft again")
        } catch {
            NSSound.beep()
            showNote("Could not un-archive: \(error.localizedDescription)")
        }
    }

    // MARK: - Supersede and follow up (published documents)

    /// Starts a new version of a published document: same content, versioned
    /// title, and a `revises` link so revision chains, superseded-hiding,
    /// and the Visual-Meta record all know.
    func supersede(_ doc: LiquidDoc) {
        startDerivedDraft(from: doc,
                          title: Self.incrementedVersionTitle(doc.title),
                          rel: "revises",
                          copyBody: true)
    }

    /// Starts a follow-up to a published document: fresh content, linked
    /// with `responds-to` so the two stay connected.
    func followUp(_ doc: LiquidDoc) {
        startDerivedDraft(from: doc,
                          title: "\(doc.title) (follow up)",
                          rel: "responds-to",
                          copyBody: false)
    }

    /// Starts a discourse document about someone else's work: "Respond",
    /// "Extend", or "Disagree" — a titled draft linked with that relation.
    func startDiscourse(_ relation: DocumentRelation, about doc: LiquidDoc) {
        guard let prefix = relation.titlePrefix else { return }
        startDerivedDraft(from: doc,
                          title: "\(prefix)\(doc.title)",
                          rel: relation.rawValue,
                          copyBody: false)
    }

    /// Resolves a document from anywhere it might live: the community
    /// index, the published shelf, or drafts.
    func document(for id: String) -> LiquidDoc? {
        index.byID[id]?.doc
            ?? drafts.published.first(where: { $0.id == id })
            ?? drafts.documents.first(where: { $0.id == id })
    }

    func title(for id: String) -> String? {
        document(for: id)?.title
    }

    /// Starts a fresh, unlinked document from this content.
    func useAsTemplate(_ doc: LiquidDoc) {
        startDerivedDraft(from: doc,
                          title: "\(doc.title) (new)",
                          rel: nil,
                          copyBody: true)
    }

    /// Starts a retraction notice: itself a published statement carrying a
    /// `retracts` link, so every reader's index marks the target withdrawn.
    func retract(_ doc: LiquidDoc) {
        startDerivedDraft(from: doc,
                          title: "Retraction of \(doc.title)",
                          rel: "retracts",
                          copyBody: false,
                          templateBody: [LiquidDoc.Paragraph(
                              id: "p1",
                              heading: nil,
                              text: "This document retracts “\(doc.title)” [\(doc.id)].")])
    }

    private func startDerivedDraft(from doc: LiquidDoc, title: String, rel: String?,
                                   copyBody: Bool,
                                   templateBody: [LiquidDoc.Paragraph]? = nil) {
        saveDraftIfNeeded()
        do {
            let draft = try drafts.create(author: authorName)
            let appendixIDs = doc.visualMetaParagraphIDs
            let body = templateBody
                ?? (copyBody ? (doc.body ?? []).filter { !appendixIDs.contains($0.id) } : [])
            let links = rel.map { [LiquidDoc.Link(to: doc.id, fragment: nil, rel: $0)] } ?? []
            let derived = LiquidDoc(format: draft.format,
                                    id: draft.id,
                                    title: title,
                                    author: draft.author,
                                    created: draft.created,
                                    body: body,
                                    links: links,
                                    wraps: nil,
                                    fileURL: draft.fileURL)
            try drafts.save(derived)
            sidebarSelection = .drafts
            editDraft(derived)
        } catch {
            NSSound.beep()
            showNote("Could not create the new document: \(error.localizedDescription)")
        }
    }

    /// "Title" -> "Title (v2)"; "Title (v2)" -> "Title (v3)".
    private static func incrementedVersionTitle(_ title: String) -> String {
        if let regex = try? NSRegularExpression(pattern: "^(.*)\\(v(\\d+)\\)\\s*$"),
           let match = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
           let baseRange = Range(match.range(at: 1), in: title),
           let numberRange = Range(match.range(at: 2), in: title),
           let number = Int(title[numberRange]) {
            let base = String(title[baseRange]).trimmingCharacters(in: .whitespaces)
            return "\(base) (v\(number + 1))"
        }
        return "\(title) (v2)"
    }

    // MARK: - Library insights

    var selectedAuthor: String?

    /// Opens the Authors view on the named person — speaker labels and
    /// byline names route here.
    func openAuthorPage(named name: String) {
        sidebarSelection = .view("authors")
        selectedAuthor = name
    }

    /// Everything the named person has said across meeting transcripts.
    func statements(by name: String) -> [SpokenStatement] {
        LibraryInsights.statements(by: name, byID: index.byID)
    }

    var authorSummaries: [AuthorSummary] {
        var summaries = LibraryInsights.authors(byID: index.byID)
        // Names answering to the same contact record read as one author:
        // a merged record's aliases fold its other spellings in, letters
        // and connections combined under the record's display name.
        var order: [String] = []
        var groups: [String: (display: String, members: [AuthorSummary])] = [:]
        for summary in summaries {
            let person = people.person(named: summary.name)
            let key = person.map { "person:\($0.localID)" } ?? "name:\(summary.name.lowercased())"
            if groups[key] == nil {
                order.append(key)
                groups[key] = (person?.displayName ?? summary.name, [])
            }
            groups[key]?.members.append(summary)
        }
        summaries = order.compactMap { key -> AuthorSummary? in
            guard let group = groups[key] else { return nil }
            if group.members.count == 1, group.members[0].name == group.display {
                return group.members[0]
            }
            return Self.combinedSummary(group.members, name: group.display)
        }
        // Everyone in People is an author: records without documents yet
        // (File → New Author) follow the document-derived authors, so a
        // newly added person is visible immediately.
        let known = Set(summaries.map { $0.name.lowercased() })
        let recordOnly = people.people
            .filter { !$0.displayName.isEmpty && !known.contains($0.displayName.lowercased()) }
            .map { AuthorSummary(name: $0.displayName, entries: [], cites: [], citedBy: []) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        summaries.append(contentsOf: recordOnly)
        if !searchText.isEmpty {
            summaries = searchNarrowed(summaries) {
                $0.name.localizedCaseInsensitiveContains(searchText)
            }
        }
        return summaries
    }

    /// Several spellings of one person, read as a single author: their
    /// letters interleaved by date, their citation counts summed.
    private static func combinedSummary(_ members: [AuthorSummary],
                                        name: String) -> AuthorSummary {
        let entries = members.flatMap(\.entries).sorted { $0.doc.created < $1.doc.created }
        func combine(_ lists: [[AuthorLinkCount]]) -> [AuthorLinkCount] {
            var counts: [String: Int] = [:]
            for item in lists.flatMap({ $0 }) {
                counts[item.name, default: 0] += item.count
            }
            return counts.map { AuthorLinkCount(name: $0.key, count: $0.value) }
                .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        }
        return AuthorSummary(name: name,
                             entries: entries,
                             cites: combine(members.map(\.cites)),
                             citedBy: combine(members.map(\.citedBy)))
    }

    /// Applies an approved merge of two contact records: the originals
    /// leave the directory, the approved card stands, and a portrait
    /// the absorbed record had follows when the surviving one has none.
    func approveMergedPerson(_ merged: Person, replacing originals: [Person]) {
        if portraits.original(for: merged.localID) == nil,
           let donor = originals.first(where: {
               $0.localID != merged.localID && portraits.original(for: $0.localID) != nil
           }),
           let photo = portraits.original(for: donor.localID) {
            portraits.adoptPhoto(photo, for: merged.localID)
        }
        for original in originals {
            people.remove(original)
        }
        people.upsert(merged)
        showNote("Merged into “\(merged.displayName)” — every name on the record answers to it now")
    }

    var hotParagraphs: [HotParagraph] {
        var paragraphs = LibraryInsights.hotParagraphs(byID: index.byID, backlinks: index.backlinks)
        if !searchText.isEmpty {
            paragraphs = searchNarrowed(paragraphs) {
                $0.paragraph.text.localizedCaseInsensitiveContains(searchText)
                    || $0.doc.title.localizedCaseInsensitiveContains(searchText)
                    || $0.doc.author.localizedCaseInsensitiveContains(searchText)
            }
        }
        return paragraphs
    }

    var healthReport: HealthReport {
        LibraryInsights.healthReport(byID: index.byID,
                                     backlinks: index.backlinks,
                                     unreadable: index.unreadableFiles,
                                     superseded: index.supersededIDs)
    }

    // MARK: - Misc

    /// Puts a pure BibTeX citation for the document on the pasteboard —
    /// with the reader's whole-document annotation as an extra field
    /// when one is written. Pasted into a draft, the private flavour
    /// still becomes a structured `cites` link on save.
    func copyCitation(doc: LiquidDoc, paragraphID: String? = nil) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let year = doc.date?.yearText ?? String(calendar.component(.year, from: doc.created))
        let annotation = documentAnnotation(forAddress: doc.id)?.body?.value
        let record = epubRecord(forAddress: doc.id)
        var bibtex = OrigamiReading.bibTeXEntry(for: doc, fragment: paragraphID,
                                                annotation: annotation, doi: record?.doi)
        // A colophon that agrees with the metadata is the publisher's own
        // word on how to cite the book.
        if let record, let check = colophonCheck(for: record), check.verified {
            bibtex = Self.bibTeX(bibtex, completedFrom: check.bibtex)
        }
        CitationClipboard.write(OrigamiCitation(
            to: doc.id, fragment: paragraphID, rel: "cites",
            quotedText: doc.title, author: doc.displayAuthor, year: year,
            bibtex: bibtex,
            documentTitle: doc.title,
            documentFilename: record?.originalFilename,
            annotation: annotation))
        showNote("Citation copied as BibTeX")
    }

    /// Copy to Cite on a book, from its shelf record: the venue it was
    /// published in and its DOI ride along, which the bare listing
    /// document does not carry — a book's citation wants both.
    func copyCitation(book record: EPUBRecord) {
        var doc = epubListingDoc(record)
        doc.publication = record.publication
        doc.doi = record.doi
        copyCitation(doc: doc)
    }

    /// Copy Link to Paragraph for a library book: an
    /// `origamitext://open/<book>#<paragraph>` link, which opens that
    /// paragraph in Origami Text from anywhere it is pasted — Mail, Notes,
    /// a browser, another book. The rich flavour names the book, so a
    /// paste into a word processor reads as a link, not a URL.
    func copyParagraphLink(book: OpenEPUB, fragment: String) {
        let record = epubRecords.first { $0.folder == book.id }
        copyParagraphLink(bookAddress: record?.id ?? book.id,
                          title: record?.title ?? book.title, fragment: fragment)
    }

    /// The link itself, shared by the page and the native readings.
    func copyParagraphLink(bookAddress: String, title: String, fragment: String) {
        guard let url = Self.paragraphLink(bookAddress: bookAddress, fragment: fragment)
        else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let label = title.isEmpty ? url : "\(title) \u{00B6}"
        let escaped = label.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
        pasteboard.setString("<a href=\"\(url)\">\(escaped)</a>", forType: .html)
        pasteboard.setString(url, forType: .string)
        showNote("Link to paragraph copied")
    }

    /// `origamitext://open/<book>#<paragraph>`. The fragment may itself be
    /// a canonical `path#id`, so its `#` is escaped; `handleURL` decodes it.
    nonisolated static func paragraphLink(bookAddress: String, fragment: String) -> String? {
        guard !fragment.isEmpty else { return nil }
        return OrigamiCitation.openURL(edition: bookAddress, address: fragment)
    }

    /// A document's paragraph, as the same link the readings copy — the
    /// open URL, never the bare "[doc#para]" token it once was, which
    /// nothing outside a draft could follow (3 Dec 2026).
    func copyParagraphLink(doc: LiquidDoc, paragraphID: String) {
        copyParagraphLink(bookAddress: epubRecord(forAddress: doc.id)?.id ?? doc.id,
                          title: doc.title, fragment: paragraphID)
    }

    func showNote(_ text: String) {
        let token = UUID()
        noteToken = token
        transientNote = text
        Task {
            try? await Task.sleep(for: .seconds(3))
            if noteToken == token { transientNote = nil }
        }
    }
}
