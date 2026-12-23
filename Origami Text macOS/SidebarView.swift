import SwiftUI

/// One place in the sidebar: a named, iconed destination. A single source
/// of truth shared by the split-view sidebar and the full-screen peek
/// panel, so the two can never drift apart.
struct SidebarPlace: Identifiable {
    let name: String
    let systemImage: String
    let item: SidebarItem
    var id: SidebarItem { item }
}

enum SidebarCatalog {
    /// The whole left column now that Origami Text is an EPUB reader: the
    /// Files shelf of opened EPUBs, with unread ones shown bold in the list
    /// (there is no separate Inbox). Everything else — the JSON "digital
    /// letters" views (Authors, Filed, Extracts, Drafts, Sent, Timeline,
    /// Books, Transcripts, Notes, and the Views modules) — is obsolete and
    /// gone; new views will be built fresh against the EPUB + Visual-Meta.
    /// The full-screen peek still needs a way back to the library, so it
    /// lists Chronological — every book, newest first.
    static var received: [SidebarPlace] { [
        SidebarPlace(name: UserDefaults.standard.string(forKey: AppSettings.papersLabelKey) ?? "Papers",
                     systemImage: "doc.text", item: .epubsTimeline),
    ] }

    /// The conversation itself: every letter to and from the user, the
    /// meetings, what was lifted from them, and everything filed.
    static let dialog: [SidebarPlace] = [
        SidebarPlace(name: "Timeline", systemImage: "clock", item: .timeline),
        SidebarPlace(name: "Transcripts", systemImage: "text.bubble", item: .transcripts),
        SidebarPlace(name: "Extracts", systemImage: "quote.opening", item: .extracts),
        SidebarPlace(name: "Filed", systemImage: "folder", item: .filed),
    ]

    /// The user's own hand: letters written, sent, and filed.
    static let outgoing: [SidebarPlace] = [
        SidebarPlace(name: "Drafts", systemImage: "square.and.pencil", item: .drafts),
        SidebarPlace(name: "Sent", systemImage: "paperplane", item: .published),
        SidebarPlace(name: "Filed", systemImage: "folder", item: .filedOutgoing),
    ]

    /// Notes, four ways in: by time, by place (country sections), by
    /// person, and by folder — Filed working exactly as the library's.
    static let notes: [SidebarPlace] = [
        SidebarPlace(name: "Timeline", systemImage: "clock", item: .notes),
        SidebarPlace(name: "Locations", systemImage: "mappin.and.ellipse", item: .noteLocations),
        SidebarPlace(name: "People", systemImage: "person", item: .notePeople),
        SidebarPlace(name: "Filed", systemImage: "folder", item: .filedNotes),
    ]

    /// The meetings: transcripts being prepared, the sent record, and
    /// the statements lifted out of them.
    static let transcripts: [SidebarPlace] = [
        SidebarPlace(name: "Drafts", systemImage: "square.and.pencil", item: .transcriptDrafts),
        SidebarPlace(name: "Sent", systemImage: "paperplane", item: .transcriptsPublished),
        SidebarPlace(name: "Extracts", systemImage: "quote.opening", item: .transcriptExtracts),
    ]

    /// The long form: books being written, published, and filed —
    /// ctrl-click Drafts (or ⌘⇧B) to begin one.
    static let books: [SidebarPlace] = [
        SidebarPlace(name: "Drafts", systemImage: "square.and.pencil", item: .bookDrafts),
        SidebarPlace(name: "Published", systemImage: "books.vertical", item: .booksPublished),
        SidebarPlace(name: "Filed", systemImage: "folder", item: .filedBooks),
    ]

    static var views: [SidebarPlace] {
        LibraryViewRegistry.modules
            // Authors is promoted to the top list, so it does not repeat here.
            .filter { $0.id != "authors" }
            .map { SidebarPlace(name: $0.name, systemImage: $0.systemImage, item: .view($0.id)) }
    }

    static var sections: [(title: String, places: [SidebarPlace])] {
        // Just Inbox now; the Files shelf is rendered separately in the
        // sidebar body. The JSON-era section arrays above are retired.
        [("", received)]
    }
}

/// Sidebar labels with their icons in the lab's ember orange — a
/// reddish orange that reads in light and dark mode alike. The text
/// keeps whatever style its row gives it.
struct EmberIconLabelStyle: LabelStyle {
    static let ember = Color(red: 0.72, green: 0.42, blue: 0.06)

    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon
                .foregroundStyle(Self.ember)
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    /// Sections the user has folded shut, by title — remembered across
    /// launches, the way Finder remembers its sidebar.
    @State private var collapsed: Set<String> = SidebarView.initialCollapsed()

    /// XR and Views start folded. Applied once (existing installs too);
    /// after that, whatever the reader folds or opens is what stays.
    private static func initialCollapsed() -> Set<String> {
        let defaults = UserDefaults.standard
        var collapsed = Set(defaults.stringArray(forKey: "collapsedSidebarSections") ?? [])
        if !defaults.bool(forKey: "sidebarFoldsXRAndViews") {
            collapsed.formUnion(["XR", "Views"])
            defaults.set(Array(collapsed), forKey: "collapsedSidebarSections")
            defaults.set(true, forKey: "sidebarFoldsXRAndViews")
        }
        return collapsed
    }
    /// What the venues shelf is called — Journals or Proceedings,
    /// chosen in Settings ▸ Layout.
    @AppStorage(AppSettings.venueLabelKey) private var venueLabel = "Journals"
    @AppStorage(AppSettings.papersLabelKey) private var papersLabel = "Papers"
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppSettings.readerThemeKey) private var themeRaw = ReaderTheme.highContrast.rawValue
    private var theme: ReaderTheme { ReaderTheme(rawValue: themeRaw) ?? .highContrast }
    /// The Unread narrowing for Timeline and Alphabetical, toggled from
    /// their context menus; the lists read the same keys.
    @AppStorage("libraryTimelineUnreadOnly") private var timelineUnreadOnly = false
    /// How a proceedings' author list is ordered: "first" or "last"
    /// (alphabetical, by first or last name) or "rank" (most papers
    /// across the whole series, per the imported reference dataset).
    @AppStorage("pubAuthorsSortMode") private var pubAuthorsSort = "first"
    /// The concept categories' order: fullest first, or A to Z.
    @AppStorage("pubTopicsSortMode") private var pubTopicsSort = "count"

    /// The sidebar's own selection: the model's, but only when it names
    /// a row this list actually shows. The app has states with no
    /// sidebar row — the drafts editor after an import, a single
    /// author's list — and a macOS List whose selection names a missing
    /// row stops answering clicks. Those states read as no selection
    /// here; clicking any row still writes the model.
    private var selection: Binding<SidebarItem?> {
        Binding(
            get: {
                guard let item = model.sidebarSelection, hasRow(for: item) else { return nil }
                return item
            },
            set: { newValue in
                // The List clears its selection during row updates;
                // only a real click on a row moves the app.
                guard let newValue else { return }
                // A click on the place already chosen folds or unfolds its
                // list (FoldsPaperList) and must leave the book open.
                guard newValue != model.sidebarSelection else { return }
                // Choosing a place leaves the open book: the reader
                // otherwise keeps the whole detail pane and the click
                // would appear to do nothing.
                model.openEPUB = nil
                model.sidebarSelection = newValue
            }
        )
    }

    /// Whether the sidebar shows a row for this place.
    private func hasRow(for item: SidebarItem) -> Bool {
        switch item {
        case .allInbox, .epubsInbox, .epubsTopOfPile, .epubsTimeline,
             .epubJournals, .myEPUBs, .authors, .annotations,
             .people, .concepts, .conceptSpace,
             .timeFlows, .timelines:
            true
        case .acquisitions:
            !model.acquisitions.isEmpty
        case .citedWorks, .meetings, .letters, .books, .drafts, .conceptLibrary:
            true
        case .epubPublicationAuthor, .epubPublicationTopic:
            true
        case .pdfsInbox, .pdfsPinned, .pdfsAuthors, .pdfAuthor, .pdfsVenues, .pdfVenue, .pdfsAll, .pdfsSetAside:
            true
        case .epubFolder(let name):
            model.epubFolders.contains(name)
        case .hypermediaSpace(let domain):
            model.hypermedia.space(for: domain) != nil
        case .hypermediaTimeline, .hypermediaPinned:
            !model.hypermediaDocs.isEmpty
        case .person(let name):
            model.viewPeople.contains(name)
        case .concept(let name):
            model.viewConcepts.contains(name)
        case .view(let id):
            LibraryViewRegistry.module(id: id) != nil && !model.isViewHidden(id)
        default:
            false
        }
    }

    var body: some View {
        // The title and the foot stand OUTSIDE the list, so all three
        // share the column's one material — no backing views (a second
        // material over the first reads lighter, like a highlight) and
        // nothing ever scrolls beneath them.
        VStack(spacing: 0) {
            // The app's name stands over the list — as Knowledge
            // Space's sidebar carries its own.
            // With a journal in focus it is also the way back to every
            // place (as Esc is).
            Button {
                model.leaveVenueFocus()
            } label: {
                HStack(spacing: 5) {
                    if currentVenueName != nil {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text("Reader")
                        .font(.headline)
                        .fontWeight(.regular)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(currentVenueName != nil ? "Show every place (Esc)" : "")
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 18)
            List(selection: selection) {
                if currentVenueName != nil {
                    // A journal in focus: its own section alone — its
                    // name, Authors, Concepts — and nothing else.
                    Section {
                        publicationSubmenus
                    }
                    .listRowInsets([.leading], 0)
                } else {
                    // The Library shelf of opened EPUBs (the ways through
                    // them, the user's folders), then the Views.
                    Group {
                        // In a section of its own, with no header (23 Dec
                        // 2026, Frode: "the top left inbox disappears when
                        // opening and closing documents"): a loose row
                        // among the sidebar's folding sections was lost
                        // when the list was rebuilt.
                        Section {
                            allInboxRow
                        }
                        librarySection
                        writingSection
                        hypermediaSection
                        foldersSection
                        pdfsSection
                        xrSection
                        viewsSection
                    }
                    // The icon rows stand flush with their section
                    // headers — the sidebar style's default steps every
                    // child in a level, spending the column on air.
                    .listRowInsets([.leading], 0)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            // Every place's icon in the lab's ember orange — one style,
            // inherited by every Label in the list.
            .labelStyle(EmberIconLabelStyle())
            // The column's foot, under a rule: the built-in guide (the
            // user guide as an Origami EPUB, opened like any other
            // book), Settings, and Contact — always at hand.
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                Button {
                    model.openIntroduction()
                } label: {
                    Label("Intro", systemImage: "book")
                }
                .buttonStyle(.plain)
                Button {
                    openSettings()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .buttonStyle(.plain)
                Button {
                    let subject = "Reader Feedback"
                        .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
                        ?? "Reader%20Feedback"
                    if let url = URL(string: "mailto:frode@hegland.com?subject=\(subject)") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("Contact", systemImage: "envelope")
                }
                .buttonStyle(.plain)
                .help("Email your feedback to frode@hegland.com")
            }
            .labelStyle(EmberIconLabelStyle())
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(theme.background(for: colorScheme) ?? Color(nsColor: .controlBackgroundColor))
        .navigationTitle("Reader")
        // Wide enough for the longest place names ("Alphabetical",
        // journal names) with their counts beside them, at the large
        // sidebar text size too; draggable out to 560 for a venue's
        // author and topic lists. The ONE width spec for this column,
        // and CONSTANT: ContentView used to layer a second, venue-
        // dependent spec on top, and a column whose min/max CHANGES
        // makes SplitViewChildController push new sizes mid
        // constraints-flush — a macOS 27 hard crash.
        .navigationSplitViewColumnWidth(min: 340, ideal: 360, max: 560)
    }

    /// The user's own writing: a new document (the visible twin of ⌘N),
    /// and the drafts being written — each an Author `.liquid` package,
    /// published as an Origami EPUB from the editor.
    @ViewBuilder
    private var writingSection: some View {
        Section(isExpanded: isExpanded("Writing")) {
            Button {
                model.newDraft()
            } label: {
                Label("New Document", systemImage: "plus.square")
            }
            .buttonStyle(.plain)
            .help("Start a new document (⌘N)")
            // The same icon as Papers: a draft is a paper being written.
            Label("Drafts", systemImage: "doc.text")
                .tag(SidebarItem.drafts)
                .contextMenu {
                    Button("New Document") { model.newDraft() }
                    Button("New Book") { model.newBook() }
                }
        } header: {
            Text("Writing")
        }
    }

    /// Ways into the opened EPUBs by who and what they hold: Authors (the
    /// authors of record, automatic), then People and Concepts — user-curated
    /// buckets added the way folders are. How names and concepts are pulled
    /// from the EPUBs is a later step; for now People and Concepts hold what
    /// the user adds.
    @ViewBuilder
    private var viewsSection: some View {
        Section(isExpanded: isExpanded("Views")) {
            Label("Annotations", systemImage: "highlighter")
                .tag(SidebarItem.annotations)

            Label("People", systemImage: "person.crop.circle")
                .tag(SidebarItem.people)
            ForEach(model.viewPeople, id: \.self) { name in
                Label(name, systemImage: "person")
                    .tag(SidebarItem.person(name))
                    .contextMenu {
                        Button("Remove") { model.removePerson(name) }
                    }
            }
            Button {
                model.promptNewPerson()
            } label: {
                Label("Add Person", systemImage: "plus")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            // The Defined Concepts library shared with Author — the
            // reader's own vocabulary, a folder of plain files.
            Label("Defined Concepts", systemImage: "character.book.closed")
                .tag(SidebarItem.conceptLibrary)

            Label("Concept Space", systemImage: "sparkles.rectangle.stack")
                .tag(SidebarItem.conceptSpace)

            Label("Tracked Concepts", systemImage: "lightbulb")
                .tag(SidebarItem.concepts)
            ForEach(model.viewConcepts, id: \.self) { name in
                Label(name, systemImage: "tag")
                    .tag(SidebarItem.concept(name))
                    .contextMenu {
                        Button("Remove") { model.removeConcept(name) }
                    }
            }
            Button {
                model.promptNewConcept()
            } label: {
                Label("Add Concept", systemImage: "plus")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            // The experimental views shared with Knowledge Space, each a
            // module in LibraryViewRegistry; curated with checkboxes in
            // Settings ▸ View Modules.
            ForEach(model.shownPlaces(of: SidebarCatalog.views)) { place in
                Label(place.name, systemImage: place.systemImage)
                    .tag(place.item)
            }
            Button {
                model.settingsTab = .modules
                openSettings()
            } label: {
                Label("Edit Views", systemImage: "slider.horizontal.3")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        } header: {
            Text("Views")
        }
    }

    /// The Library shelf: the ways through the opened EPUBs — Top of
    /// Pile (the pinned books), Chronological (every book, newest
    /// first — the home list), Alphabetical, and the journals or
    /// proceedings they are part of — then the user's folders, the
    /// books set aside, and a "+" to add another folder. Every place
    /// carries its count on the right; Chronological and Alphabetical
    /// can narrow to unread from their context menus.
    /// The Inbox above the EPUB section: every new arrival, EPUB or PDF,
    /// newest first — bold while any is still unopened (22 Dec 2026).
    private var allInboxRow: some View {
        let library = PDFLibrary.shared
        let waiting = model.inboxHasUnopened || library.inbox.contains { !library.isOpened($0) }
        return Label("Inbox", systemImage: "tray")
            .fontWeight(waiting ? .bold : .regular)
            .tag(SidebarItem.allInbox)
            .foldsPaperList(SidebarItem.allInbox)
    }

    @ViewBuilder
    private var librarySection: some View {
        let myLastName = model.authorName.components(separatedBy: " ").last ?? model.authorName
        // No counts beside the rows: the left column names places only.
        Section(isExpanded: isExpanded("Library")) {
            // The newest arrivals, bold until opened; the row itself
            // stands bold while any are waiting.
            Label("Inbox", systemImage: "tray")
                .fontWeight(model.inboxHasUnopened ? .bold : .regular)
                .tag(SidebarItem.epubsInbox)
                .foldsPaperList(SidebarItem.epubsInbox)
            Label("Pinned", systemImage: "pin")
                .tag(SidebarItem.epubsTopOfPile)
                .foldsPaperList(SidebarItem.epubsTopOfPile)
            // Everyone who wrote what is in the library.
            Label("Authors", systemImage: "person")
                .tag(SidebarItem.authors)
                .foldsPaperList(SidebarItem.authors)
            // Every book in the library, sorted by Title or Date from the
            // tabs above the list.
            Label(papersLabel, systemImage: "doc.text")
                .tag(SidebarItem.epubsTimeline)
                .foldsPaperList(SidebarItem.epubsTimeline)
                .contextMenu {
                    Toggle("Unread", isOn: $timelineUnreadOnly)
                }
            // Every book held in any form — print, Apple Books, Kindle,
            // an open copy, the library's own EPUB.
            Label("Books", systemImage: "books.vertical")
                .tag(SidebarItem.books)
                .foldsPaperList(SidebarItem.books)
            Label(venueLabel, systemImage: "newspaper")
                .tag(SidebarItem.epubJournals)
                .foldsPaperList(SidebarItem.epubJournals)
            // Meetings and Letters, as Proceedings lists its journals: each
            // opens a list of its series — and the ones that name none.
            Label("Meetings", systemImage: "person.2")
                .tag(SidebarItem.meetings)
                .foldsPaperList(SidebarItem.meetings)
            Label("Letters", systemImage: "envelope")
                .tag(SidebarItem.letters)
                .foldsPaperList(SidebarItem.letters)
            Label(myLastName, systemImage: "person.fill")
                .tag(SidebarItem.myEPUBs)
                .foldsPaperList(SidebarItem.myEPUBs)
            // Every work the library cites, each once: the master list.
            // Lines of text with a quote mark, outlined — the weight of
            // its neighbours' glyphs (the solid quote mark drew heavy).
            Label("References", systemImage: "text.quote")
                .tag(SidebarItem.citedWorks)
                .foldsPaperList(SidebarItem.citedWorks)
            // Import lives in the File menu (and drag-and-drop), not here.
            if !model.acquisitions.isEmpty {
                Label("To Acquire", systemImage: "arrow.down.circle")
                    .tag(SidebarItem.acquisitions)
                .foldsPaperList(SidebarItem.acquisitions)
            }
        } header: {
            Text("EPUB")
        }
    }


    /// The surname as a sort key: the last word of the name, diacritics
    /// folded so Å sorts as A. "Jessica Rubart" orders under R.
    private func lastNameKey(_ name: String) -> String {
        let last = name.components(separatedBy: .whitespaces).last ?? name
        return last.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    /// Which venue is currently in focus — either selected directly or via
    /// a topic/author filter within it. Drives `publicationSubmenus`.
    private var currentVenueName: String? {
        switch model.sidebarSelection {
        case .epubPublication(let name): return name
        case .epubPublicationAuthor(let venue, _): return venue
        case .epubPublicationTopic(let venue, _): return venue
        default: return nil
        }
    }

    /// Inline submenus that appear inside the Library section when the user
    /// has drilled into a specific journal or proceedings. Stays visible when
    /// an author or topic filter row is selected. Every author and topic row
    /// carries a tag so clicking it filters the middle column.
    @ViewBuilder
    private var publicationSubmenus: some View {
        if let name = currentVenueName {
            let pubRecords = model.epubRecords(inPublication: name)
            let analysis = model.publicationAnalyses[name]
            let isAnalysing = model.analysisInProgress.contains(name)
            let hasAnalysis = analysis != nil

            // Authors: filter set-aside, sort pinned-first then alphabetical
            let pinnedAuthorSet = Set(model.globalPinnedAuthors)
            let setAsideAuthors = analysis?.setAsideAuthors ?? []
            // Records without a parsed author array fall back to the
            // joined byline — split on commas so every row is one person.
            let rawAuthors = Array(Set(
                pubRecords.flatMap(\.authorList)
                    .flatMap { $0.components(separatedBy: ",") }
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            )).filter { !setAsideAuthors.contains($0) }
            // Series standing — papers across every year of the series,
            // not just this proceedings — from the imported dataset.
            // Reading seriesAuthorsRanked here re-sorts once it loads.
            let seriesCounts: [String: Int] = pubAuthorsSort == "rank" && !model.seriesAuthorsRanked.isEmpty
                ? Dictionary(uniqueKeysWithValues: rawAuthors.map {
                    ($0, model.seriesStanding(forAuthors: $0)?.count ?? 0)
                })
                : [:]
            let pubAuthors = rawAuthors.sorted { a, b in
                // Pinned float in the alphabetical orders; the rank
                // order is strictly by count or it reads as broken.
                if pubAuthorsSort != "rank" {
                    let ap = pinnedAuthorSet.contains(a), bp = pinnedAuthorSet.contains(b)
                    if ap != bp { return ap }
                }
                switch pubAuthorsSort {
                case "rank":
                    let ca = seriesCounts[a] ?? 0, cb = seriesCounts[b] ?? 0
                    if ca != cb { return ca > cb }
                    return lastNameKey(a) < lastNameKey(b)
                case "last":
                    let la = lastNameKey(a), lb = lastNameKey(b)
                    return la == lb
                        ? a.localizedCaseInsensitiveCompare(b) == .orderedAscending
                        : la < lb
                default:
                    return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
                }
            }

            // Topics: allTopics already filters set-aside; sort pinned-first
            let pinnedTopicSet = Set(model.globalPinnedTopics)
            let sortedTopics = (analysis?.allTopics ?? []).sorted { a, b in
                let ap = pinnedTopicSet.contains(a), bp = pinnedTopicSet.contains(b)
                return ap != bp ? ap : a < b
            }

            // Conference name — non-selectable, truncated; no icon
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            // Authors — clickable; control-click to pin or set aside.
            // Two orderings under the header: alphabetical (click again
            // to swap first/last name) and by series standing.
            DisclosureGroup(isExpanded: isExpanded("PubAuthors")) {
                HStack(spacing: 12) {
                    Button {
                        pubAuthorsSort = pubAuthorsSort == "first" ? "last" : "first"
                    } label: {
                        Image(systemName: "textformat.abc")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(pubAuthorsSort == "rank" ? Color.secondary : Color.accentColor)
                    .help(pubAuthorsSort == "last"
                          ? "Alphabetical by last name — click for first name"
                          : "Alphabetical by first name — click for last name")
                    Button {
                        pubAuthorsSort = "rank"
                        model.loadSeriesAuthorsIfNeeded()
                    } label: {
                        Image(systemName: "chart.bar")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(pubAuthorsSort == "rank" ? Color.accentColor : Color.secondary)
                    .help("Most papers across the whole series first")
                    Spacer()
                }
                .font(.caption)
                .onAppear {
                    if pubAuthorsSort == "rank" { model.loadSeriesAuthorsIfNeeded() }
                }
                ForEach(pubAuthors, id: \.self) { author in
                    HStack {
                        Text(author)
                        if pubAuthorsSort == "rank", let count = seriesCounts[author], count > 0 {
                            Spacer()
                            Text("\(count)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                        .font(.caption2)
                        .lineLimit(1)
                        .tag(SidebarItem.epubPublicationAuthor(name, author))
                        .contextMenu {
                            if pinnedAuthorSet.contains(author) {
                                Button("Unpin", systemImage: "pin.slash") { model.unpinGlobalAuthor(author) }
                            } else {
                                Button("Pin", systemImage: "pin") { model.pinGlobalAuthor(author) }
                            }
                            Button("Set Aside", systemImage: "archivebox") { model.setAsideAuthor(author, inPublication: name) }
                        }
                }
            } label: {
                Label("Authors (\(pubAuthors.count))", systemImage: "person.2")
                    .font(.caption)
            }

            // Topics — clickable after AI analysis; control-click to pin
            // or set aside. Grouped under the analysis's broad
            // categories, each folded until opened — a venue generates
            // too many topics to stand in one flat list.
            DisclosureGroup(isExpanded: isExpanded("PubTopics")) {
                if !sortedTopics.isEmpty {
                    let byCategory = analysis?.topicCategories ?? [:]
                    if byCategory.isEmpty {
                        // An analysis from before categories: flat, as ever.
                        ForEach(sortedTopics, id: \.self) { topic in
                            topicRow(topic, venue: name,
                                     pinned: pinnedTopicSet.contains(topic))
                        }
                    } else {
                        // The same two orders the Authors wear: A to Z,
                        // or the fullest first — fullness counted as
                        // occurrences, each paper carrying a concept
                        // counting one toward its category.
                        HStack(spacing: 12) {
                            Button { pubTopicsSort = "alpha" } label: {
                                Image(systemName: "textformat.abc")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(pubTopicsSort == "alpha"
                                             ? Color.accentColor : Color.secondary)
                            .help("Categories A to Z")
                            Button { pubTopicsSort = "count" } label: {
                                Image(systemName: "chart.bar")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(pubTopicsSort == "count"
                                             ? Color.accentColor : Color.secondary)
                            .help("Categories whose concepts the conference names most, first")
                            Spacer()
                        }
                        .font(.caption)
                        let grouped = Dictionary(grouping: sortedTopics) {
                            byCategory[$0] ?? "Other"
                        }
                        // A concept's occurrences: the papers that carry
                        // it, each counting once however often it names it.
                        let occurrences: [String: Int] = {
                            var counts: [String: Int] = [:]
                            for topics in (analysis?.paperTopics ?? [:]).values {
                                for topic in Set(topics) {
                                    counts[topic, default: 0] += 1
                                }
                            }
                            return counts
                        }()
                        let weight: (String) -> Int = { category in
                            (grouped[category] ?? []).reduce(0) {
                                $0 + (occurrences[$1] ?? 0)
                            }
                        }
                        // Other always last, whichever order leads.
                        let categories = grouped.keys.sorted { a, b in
                            if (a == "Other") != (b == "Other") { return b == "Other" }
                            if pubTopicsSort == "count" {
                                let wa = weight(a), wb = weight(b)
                                if wa != wb { return wa > wb }
                            }
                            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
                        }
                        ForEach(categories, id: \.self) { category in
                            DisclosureGroup(isExpanded: topicCategoryExpanded(category)) {
                                ForEach(grouped[category] ?? [], id: \.self) { topic in
                                    topicRow(topic, venue: name,
                                             pinned: pinnedTopicSet.contains(topic))
                                }
                            } label: {
                                // The name is the latch, not just the
                                // chevron: a click folds and unfolds.
                                Text("\(category) (\(grouped[category]?.count ?? 0))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        topicCategoryExpanded(category)
                                            .wrappedValue.toggle()
                                    }
                            }
                        }
                    }
                } else {
                    Text(isAnalysing
                         ? "Analysing\u{2026}"
                         : "Tap \u{201C}AI Analyse\u{201D} to extract concepts")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .italic()
                }
            } label: {
                Label("Concepts", systemImage: "tag")
                    .font(.caption)
            }

            // Analyse pill — turns grey "Re-Analyse" once results exist
            HStack {
                Spacer()
                Button {
                    Task { await model.analysePublication(name) }
                } label: {
                    HStack(spacing: 5) {
                        if isAnalysing { ProgressView().controlSize(.mini) }
                        Text(isAnalysing ? "Analysing\u{2026}" : hasAnalysis ? "Re-Analyse" : "AI Analyse")
                            .font(.caption)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .foregroundStyle(isAnalysing || hasAnalysis
                                     ? AnyShapeStyle(.secondary)
                                     : AnyShapeStyle(Color.accentColor))
                    .background(Capsule().fill(isAnalysing || hasAnalysis
                                               ? Color.secondary.opacity(0.1)
                                               : Color.accentColor.opacity(0.1)))
                    .overlay {
                        if !isAnalysing && !hasAnalysis {
                            Capsule().strokeBorder(Color.accentColor.opacity(0.6))
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isAnalysing)
                Spacer()
            }
            .listRowSeparator(.hidden)
        }
    }

    /// The XR section: the headset views — the corridor's data graphs and
    /// the floor timelines. Grouped apart from the flat library so their
    /// spatial character reads at a glance.
    @ViewBuilder
    private var xrSection: some View {
        Section(isExpanded: isExpanded("XR")) {
            Label("Graphs", systemImage: "chart.line.uptrend.xyaxis")
                .tag(SidebarItem.timeFlows)
            Label("Timelines", systemImage: "calendar.day.timeline.left")
                .tag(SidebarItem.timelines)
        } header: {
            Text("XR")
        }
    }

    /// User folders: the named buckets the reader has made, with the +
    /// to add another. Sits between the Library and XR sections.
    @ViewBuilder
    private var foldersSection: some View {
        Section(isExpanded: isExpanded("Folders")) {
            ForEach(model.epubFolders, id: \.self) { folder in
                Label(folder, systemImage: "folder")
                    .tag(SidebarItem.epubFolder(folder))
                .foldsPaperList(SidebarItem.epubFolder(folder))
            }
            Button {
                model.promptNewEPUBFolder()
            } label: {
                Label("Add Folder", systemImage: "plus")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        } header: {
            Text("Folders")
        }
    }

    /// The PDFs read here, newest first (10 Dec 2026): each opens in its
    /// own reading window, with Reader's highlights and notes. Not places
    /// of the library — a click opens, it does not select — and the Open
    /// PDF… row is always there, so the way in is never hidden.
    @ViewBuilder
    private var pdfsSection: some View {
        // The PDFs as a place of the library, as the EPUBs are (11 Dec
        // 2026): the PDF library folder's and the ones opened, by Inbox,
        // Pinned, Authors, Journals — as far as their metadata allows —
        // and all of them (PDFLibrary.swift). Recent PDFs stay in File ▸
        // Open Recent PDF.
        Section(isExpanded: isExpanded("PDFs")) {
            Label("Inbox", systemImage: "tray")
                .fontWeight(PDFLibrary.shared.inbox.contains { !PDFLibrary.shared.isOpened($0) } ? .bold : .regular)
                .tag(SidebarItem.pdfsInbox)
            Label("Pinned", systemImage: "pin")
                .tag(SidebarItem.pdfsPinned)
            Label("Authors", systemImage: "person")
                .tag(SidebarItem.pdfsAuthors)
            Label(venueLabel, systemImage: "newspaper")
                .tag(SidebarItem.pdfsVenues)
            Label("All PDFs", systemImage: "doc.richtext")
                .tag(SidebarItem.pdfsAll)
                .contextMenu {
                    Button("Read the PDFs Again") { PDFLibrary.shared.refresh() }
                    Button("Set Aside") { model.sidebarSelection = .pdfsSetAside }
                }
            Button {
                PDFOpening.chooseAndOpen()
            } label: {
                Label("Open PDF…", systemImage: "plus")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        } header: {
            Text("PDFs")
        }
    }

    /// The network's shelf, under the EPUBs: the Hypermedia spaces the
    /// reader follows (Settings ▸ Hypermedia), each a list of its
    /// documents — or, before any is followed, the door to adding one —
    /// and the ways through everything read from them.
    @ViewBuilder
    private var hypermediaSection: some View {
        Section(isExpanded: isExpanded("Hypermedia")) {
            ForEach(model.hypermedia.spaces) { space in
                Label(space.title, systemImage: "globe")
                    .tag(SidebarItem.hypermediaSpace(space.domain))
                .foldsPaperList(SidebarItem.hypermediaSpace(space.domain))
                    .help(space.domain)
            }
            if !model.hypermediaDocs.isEmpty {
                Label("Timeline", systemImage: "clock")
                    .tag(SidebarItem.hypermediaTimeline)
                .foldsPaperList(SidebarItem.hypermediaTimeline)
                Label("Pinned", systemImage: "pin")
                    .tag(SidebarItem.hypermediaPinned)
                .foldsPaperList(SidebarItem.hypermediaPinned)
            }
            Button {
                model.settingsTab = .hypermedia
                openSettings()
            } label: {
                Label(model.hypermedia.spaces.isEmpty ? "Add Space" : "Edit",
                      systemImage: "plus")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Follow a Hypermedia space — Settings \u{25B8} Hypermedia")
        } header: {
            Text("Hypermedia")
        }
    }

    @ViewBuilder
    private func rows(of section: (title: String, places: [SidebarPlace])) -> some View {
        // Only the Views section is user-curated; the top places (Inbox,
        // Authors, Filed, Extracts) always show, even if their view module
        // is toggled off in Settings.
        let places = section.title == "Views"
            ? model.shownPlaces(of: section.places)
            : section.places
        ForEach(places) { place in
            Label(place.name, systemImage: place.systemImage)
                .fontWeight(place.item == .inbox && model.hasUnreadInbox
                            ? .bold : .regular)
                .tag(place.item)
                .foldsPaperList(place.item)
                .contextMenu {
                    if place.item == .bookDrafts {
                        Button("New Book") { model.newBook() }
                    }
                }
        }
        // So many views — the list is the user's to curate, with
        // checkboxes in Settings → View Modules.
        if section.title == "Views" {
            Button {
                model.settingsTab = .modules
                openSettings()
            } label: {
                Label("Edit", systemImage: "slider.horizontal.3")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    /// One concept row — the same face and menu flat or grouped.
    @ViewBuilder
    private func topicRow(_ topic: String, venue: String, pinned: Bool) -> some View {
        Text(topic)
            .font(.caption2)
            .lineLimit(1)
            .tag(SidebarItem.epubPublicationTopic(venue, topic))
            .contextMenu {
                if pinned {
                    Button("Unpin", systemImage: "pin.slash") { model.unpinGlobalTopic(topic) }
                } else {
                    Button("Pin", systemImage: "pin") { model.pinGlobalTopic(topic) }
                }
                Button("Set Aside", systemImage: "archivebox") { model.setAsideTopic(topic, inPublication: venue) }
            }
    }

    /// The concept categories the reader has opened — folded is the
    /// resting state, so the venue's topics never wall the sidebar.
    /// Kept in defaults the way the sections' folds are: choosing a
    /// concept re-makes the sidebar, and plain @State folded the very
    /// group the reader was working in.
    @State private var expandedTopicCategories: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "expandedTopicCategories") ?? [])

    private func topicCategoryExpanded(_ category: String) -> Binding<Bool> {
        Binding(
            get: { expandedTopicCategories.contains(category) },
            set: { open in
                if open {
                    expandedTopicCategories.insert(category)
                } else {
                    expandedTopicCategories.remove(category)
                }
                UserDefaults.standard.set(Array(expandedTopicCategories),
                                          forKey: "expandedTopicCategories")
            })
    }

    private func isExpanded(_ title: String) -> Binding<Bool> {
        Binding(
            get: { !collapsed.contains(title) },
            set: { expanded in
                if expanded {
                    collapsed.remove(title)
                } else {
                    collapsed.insert(title)
                }
                UserDefaults.standard.set(Array(collapsed), forKey: "collapsedSidebarSections")
            }
        )
    }
}

/// A click on the place already chosen folds its paper list away, so the
/// reading has the list's width; the same click brings it back. The click
/// that chooses a place never folds it — choosing is its own act.
private struct FoldsPaperList: ViewModifier {
    @Environment(AppModel.self) private var model
    let item: SidebarItem

    func body(content: Content) -> some View {
        content.simultaneousGesture(TapGesture().onEnded {
            guard model.sidebarSelection == item,
                  Date.now.timeIntervalSince(model.sidebarSelectionChangedAt) > 0.4
            else { return }
            // The layouts swap without animation: a moving split view over
            // the sidebar's list is the macOS 27 layout crash's shape.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { model.paperListFolded.toggle() }
        })
    }
}

private extension View {
    func foldsPaperList(_ item: SidebarItem) -> some View {
        modifier(FoldsPaperList(item: item))
    }
}

