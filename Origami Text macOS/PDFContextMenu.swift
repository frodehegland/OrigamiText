// Ported from reader_macos/Reader macOS and visionOS/ContextMenu.swift on
// 10 Dec 2026 (Frode: "merge Origami Text into Reader"): the PDF reading's
// command catalog — the no-selection and `sel.` menus, each command on or
// off by the reader's choice — and the PDF half of Reader's settings. The
// library, author and EPUB settings Reader kept beside them belong to this
// app's own Settings and did not come across. The UserDefaults keys are
// Reader's own, so a reader's choices carry over under the shared bundle id.
import SwiftUI
import PDFKit
#if canImport(UIKit)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

/// One entry in the reader's context menu — a command or a submenu. The tree
/// mirrors the old Reader's no-selection context menu; the selected-text menu
/// will be layered on later. `id` is stable so a user's on/off choice
/// survives titles changing.
nonisolated struct PDFContextCommand: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    var shortcut: String?
    var dividerBefore: Bool
    var children: [PDFContextCommand]

    init(id: String, title: String, shortcut: String? = nil,
         dividerBefore: Bool = false, children: [PDFContextCommand] = []) {
        self.id = id
        self.title = title
        self.shortcut = shortcut
        self.dividerBefore = dividerBefore
        self.children = children
    }

    var isLeaf: Bool { children.isEmpty }
}

/// The two context menus, transcribed from the old Reader: the one shown when
/// no text is selected, and the richer one shown when text is selected.
/// Dividers reproduce the grouping in the reference screenshots. The two
/// menus keep separate id namespaces (`sel.` prefixes the selected-text set)
/// so the user can switch commands on and off in each independently.
nonisolated enum PDFContextCatalog {

    /// The menu when nothing is selected.
    static let noSelection: [PDFContextCommand] = [
        // With nothing selected the annotation is about the document itself —
        // the W3C "describing" note, written in its own dialog. The old
        // Annotate ▸ Note / Annotation pair stood for the same act and did
        // nothing; one command that works is better than two that don't.
        PDFContextCommand(id: "annotate.document", title: "Annotate Document…"),
        PDFContextCommand(id: "annotate.stickyNote", title: "Add Sticky Note"),
        PDFContextCommand(id: "askAI", title: "Ask AI", children: [
            PDFContextCommand(id: "askAI.enterQuestion", title: "Enter Question …"),
            PDFContextCommand(id: "askAI.analysis", title: "Analysis"),
            PDFContextCommand(id: "askAI.createTimeline", title: "Create Timeline"),
            PDFContextCommand(id: "askAI.extractPeople", title: "Extract People"),
            PDFContextCommand(id: "askAI.editQuestions", title: "Edit Questions…", dividerBefore: true),
        ]),
        PDFContextCommand(id: "find", title: "Find", shortcut: "⌘F", dividerBefore: true),
        PDFContextCommand(id: "copy", title: "Copy", children: [
            PDFContextCommand(id: "copy.toCite", title: "To Cite", shortcut: "⇧⌘C"),
            PDFContextCommand(id: "copy.processed", title: "Processed"),
        ]),
        PDFContextCommand(id: "view", title: "View", dividerBefore: true, children: viewChildren("view")),
    ]

    /// The menu when text is selected. Annotate becomes the highlight makers
    /// (plus Strikethrough); Find and Copy gain their fuller command sets.
    static let textSelected: [PDFContextCommand] = [
        PDFContextCommand(id: "sel.annotate", title: "Annotate", children: [
            PDFContextCommand(id: "sel.annotate.important", title: "Important", shortcut: "I"),
            PDFContextCommand(id: "sel.annotate.quotable", title: "Quotable", shortcut: "Q"),
            PDFContextCommand(id: "sel.annotate.great", title: "Great", shortcut: "G", dividerBefore: true),
            PDFContextCommand(id: "sel.annotate.disagree", title: "Disagree", shortcut: "D"),
            PDFContextCommand(id: "sel.annotate.languageIssue", title: "Language Issue", shortcut: "L"),
            PDFContextCommand(id: "sel.annotate.problematic", title: "Problematic", shortcut: "P"),
            PDFContextCommand(id: "sel.annotate.whatIsThis", title: "What is this?", shortcut: "/"),
            PDFContextCommand(id: "sel.annotate.highlight", title: "Highlight", shortcut: "H"),
            PDFContextCommand(id: "sel.annotate.strikethrough", title: "Strikethrough", shortcut: "X", dividerBefore: true),
            PDFContextCommand(id: "sel.annotate.customColor", title: "Custom Color…"),
        ]),
        PDFContextCommand(id: "sel.askAI", title: "Ask AI", children: [
            PDFContextCommand(id: "sel.askAI.enterQuestion", title: "Enter Question …"),
            PDFContextCommand(id: "sel.askAI.analysis", title: "Analysis", dividerBefore: true),
            PDFContextCommand(id: "sel.askAI.createTimeline", title: "Create Timeline"),
            PDFContextCommand(id: "sel.askAI.extractPeople", title: "Extract People"),
            PDFContextCommand(id: "sel.askAI.editQuestions", title: "Edit Questions…", dividerBefore: true),
        ]),
        PDFContextCommand(id: "sel.find", title: "Find", children: [
            PDFContextCommand(id: "sel.find.inDocument", title: "In Document", shortcut: "⌘F"),
            PDFContextCommand(id: "sel.find.inLibrary", title: "In Library", shortcut: "⇧⌘F"),
            PDFContextCommand(id: "sel.find.online", title: "Online", shortcut: "↩"),
        ]),
        PDFContextCommand(id: "sel.copy", title: "Copy", children: [
            PDFContextCommand(id: "sel.copy.text", title: "Text", shortcut: "⌘C"),
            PDFContextCommand(id: "sel.copy.quote", title: "Quote", shortcut: "⇧⌘C"),
            PDFContextCommand(id: "sel.copy.cite", title: "Cite"),
            PDFContextCommand(id: "sel.copy.processed", title: "Processed"),
            PDFContextCommand(id: "sel.copy.simpleProcessed", title: "Simple Processed"),
        ]),
        PDFContextCommand(id: "sel.view", title: "View", children: viewChildren("sel.view")),
    ]

    /// The "View" submenu is identical in both menus; built once for a given
    /// id prefix. Reader's Unread and Archive stayed behind (10 Dec 2026):
    /// they set a library card's state, and a PDF read here has no card.
    private static func viewChildren(_ prefix: String) -> [PDFContextCommand] {
        [
            PDFContextCommand(id: "\(prefix).focusMode", title: "Focus Mode", shortcut: "⇧Space"),
            PDFContextCommand(id: "\(prefix).allHighlights", title: "All Highlights", shortcut: "A", dividerBefore: true),
            PDFContextCommand(id: "\(prefix).important", title: "Important", shortcut: "I"),
            PDFContextCommand(id: "\(prefix).quotable", title: "Quotable", shortcut: "Q"),
            PDFContextCommand(id: "\(prefix).great", title: "Great", shortcut: "G", dividerBefore: true),
            PDFContextCommand(id: "\(prefix).disagree", title: "Disagree", shortcut: "D"),
            PDFContextCommand(id: "\(prefix).languageIssue", title: "Language Issue", shortcut: "L"),
            PDFContextCommand(id: "\(prefix).problematic", title: "Problematic", shortcut: "P"),
            PDFContextCommand(id: "\(prefix).whatIsThis", title: "What is this?", shortcut: "/"),
            PDFContextCommand(id: "\(prefix).highlight", title: "Highlight", shortcut: "H"),
        ]
    }
}

/// The PDF reading's preferences, persisted in `UserDefaults` under the
/// keys Reader used: which context commands are switched off, how a PDF
/// opens, who signs a mark, and the questions Ask AI offers.
@MainActor
@Observable
final class PDFReaderSettings {
    static let shared = PDFReaderSettings()

    private static let disabledKey = "disabledContextMenuCommandIDs"
    private static let pdfDisplayModeKey = "pdfDisplayMode"
    private static let pdfZoomToFitKey = "pdfZoomToFit"
    private static let pdfDisplaysAsBookKey = "pdfDisplaysAsBook"
    private static let savedQuestionsKey = "askAISavedQuestions"
    private static let annotationAuthorKey = "annotationAuthorName"
    private static let markupToolbarKey = "pdfShowMarkupToolbar"
    private static let railExtrasKey = "pdfRailShowsExtras"
    private static let reopenWhereLeftKey = "pdfReopenWhereLeft"
    private static let lastPagesKey = "pdfLastPages"
    private static let lookUpMetadataKey = "pdfLookUpMetadataOnline"
    private static let metadataIntoPDFKey = "pdfMetadataIntoPDF"
    private static let metadataAskedKey = "pdfMetadataAsked"

    /// The commands the reader has turned off. Everything not in this set
    /// is on, so a fresh install shows the full menu.
    var disabledCommandIDs: Set<String> {
        didSet { UserDefaults.standard.set(Array(disabledCommandIDs), forKey: Self.disabledKey) }
    }

    /// The questions the reader keeps for Ask AI — theirs to edit, and
    /// offered in the Ask AI panel. Seeded with the three a scholarly reader
    /// asks most often.
    var savedQuestions: [String] {
        didSet { UserDefaults.standard.set(savedQuestions, forKey: Self.savedQuestionsKey) }
    }

    static let defaultQuestions = [
        "What is this work claiming, and what does it rest on?",
        "What would a careful critic say against it?",
        "How does this relate to what I have already read?",
    ]

    /// How a PDF's pages are laid out when it opens: one continuous scroll,
    /// or one page at a time. Settings ▸ PDF's default, applied to every
    /// newly opened document; a reading's own View menu still changes it
    /// live without touching this default.
    var pdfDisplayMode: PDFDisplayMode {
        didSet { UserDefaults.standard.set(pdfDisplayMode.rawValue, forKey: Self.pdfDisplayModeKey) }
    }
    /// Whether a PDF opens scaled to fit the window, or at its true size.
    var pdfZoomToFit: Bool {
        didSet { UserDefaults.standard.set(pdfZoomToFit, forKey: Self.pdfZoomToFitKey) }
    }
    /// A cover page alone, the rest in facing pairs — like an open book.
    var pdfDisplaysAsBook: Bool {
        didSet { UserDefaults.standard.set(pdfDisplaysAsBook, forKey: Self.pdfDisplaysAsBookKey) }
    }

    /// The name written as `/T` on an annotation saved into a PDF — who made
    /// the mark — and on a whole-document note. Legacy Reader wrote the
    /// account's full name; here the name given in Settings ▸ Author comes
    /// first, when there is one (10 Dec 2026).
    var annotationAuthorName: String {
        didSet { UserDefaults.standard.set(annotationAuthorName, forKey: Self.annotationAuthorKey) }
    }

    /// Preview's Markup toolbar over the top of the page (⇧⌘A). Off until
    /// the reader asks for it, so a PDF still opens as the bare page.
    var pdfShowMarkupToolbar: Bool {
        didSet { UserDefaults.standard.set(pdfShowMarkupToolbar, forKey: Self.markupToolbarKey) }
    }
    /// Whether the panel rail offers Thumbnails and Bookmarks beside the
    /// four it always has. Off by default; View ▸ PDF opens them either way.
    var pdfRailShowsExtras: Bool {
        didSet { UserDefaults.standard.set(pdfRailShowsExtras, forKey: Self.railExtrasKey) }
    }
    /// A PDF opens at the page it was last read at, as in Preview.
    var pdfReopenWhereLeft: Bool {
        didSet { UserDefaults.standard.set(pdfReopenWhereLeft, forKey: Self.reopenWhereLeftKey) }
    }

    /// When a PDF opens with no Visual-Meta, look online for its metadata
    /// and ask whether to add it (11 Dec 2026). On unless turned off.
    var pdfLookUpMetadataOnline: Bool {
        didSet { UserDefaults.standard.set(pdfLookUpMetadataOnline, forKey: Self.lookUpMetadataKey) }
    }
    /// Where metadata found online is kept: appended to the PDF as a
    /// Visual-Meta page (true), or in the `.reader.json` beside it (false,
    /// the default — the PDF left untouched).
    var pdfMetadataIntoPDF: Bool {
        didSet { UserDefaults.standard.set(pdfMetadataIntoPDF, forKey: Self.metadataIntoPDFKey) }
    }

    /// What became of the online check for a PDF, by its content hash:
    /// "added", "declined" (don't ask again), or "none:<date>" (nothing was
    /// found — asked again after a month).
    func metadataAnswer(for contentHash: String) -> String? {
        (UserDefaults.standard.dictionary(forKey: Self.metadataAskedKey) as? [String: String])?[contentHash]
    }

    func setMetadataAnswer(_ answer: String?, for contentHash: String) {
        var answers = UserDefaults.standard.dictionary(forKey: Self.metadataAskedKey) as? [String: String] ?? [:]
        answers[contentHash] = answer
        UserDefaults.standard.set(answers, forKey: Self.metadataAskedKey)
    }

    /// Whether the automatic check should ask about this PDF now.
    func shouldCheckMetadata(for contentHash: String) -> Bool {
        guard pdfLookUpMetadataOnline, !contentHash.isEmpty else { return false }
        guard let answer = metadataAnswer(for: contentHash) else { return true }
        if answer.hasPrefix("none:"), let date = ISO8601DateFormatter().date(from: String(answer.dropFirst(5))) {
            return Date.now.timeIntervalSince(date) > 30 * 24 * 3600
        }
        return false
    }

    /// The page a PDF (by its content hash) was last read at, 0-based.
    func lastPage(for contentHash: String) -> Int? {
        (UserDefaults.standard.dictionary(forKey: Self.lastPagesKey) as? [String: Int])?[contentHash]
    }

    func setLastPage(_ page: Int, for contentHash: String) {
        guard !contentHash.isEmpty else { return }
        var pages = UserDefaults.standard.dictionary(forKey: Self.lastPagesKey) as? [String: Int] ?? [:]
        guard pages[contentHash] != page else { return }
        pages[contentHash] = page
        // Kept modest: the most recent few hundred are plenty.
        if pages.count > 500, let any = pages.keys.first(where: { $0 != contentHash }) { pages[any] = nil }
        UserDefaults.standard.set(pages, forKey: Self.lastPagesKey)
    }

    private static var defaultAnnotationAuthor: String {
        if let author = UserDefaults.standard.string(forKey: "authorName")?
            .trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty {
            return author
        }
        #if os(macOS)
        let name = NSFullUserName()
        return name.isEmpty ? "Reader" : name
        #else
        return "Reader"
        #endif
    }

    init() {
        let defaults = UserDefaults.standard
        disabledCommandIDs = Set(defaults.array(forKey: Self.disabledKey) as? [String] ?? [])
        savedQuestions = defaults.array(forKey: Self.savedQuestionsKey) as? [String] ?? Self.defaultQuestions
        pdfDisplayMode = (defaults.object(forKey: Self.pdfDisplayModeKey) as? Int)
            .flatMap { PDFDisplayMode(rawValue: $0) } ?? .singlePageContinuous
        pdfZoomToFit = defaults.object(forKey: Self.pdfZoomToFitKey) as? Bool ?? true
        pdfDisplaysAsBook = defaults.object(forKey: Self.pdfDisplaysAsBookKey) as? Bool ?? false
        pdfShowMarkupToolbar = defaults.object(forKey: Self.markupToolbarKey) as? Bool ?? false
        pdfRailShowsExtras = defaults.object(forKey: Self.railExtrasKey) as? Bool ?? false
        pdfReopenWhereLeft = defaults.object(forKey: Self.reopenWhereLeftKey) as? Bool ?? true
        pdfLookUpMetadataOnline = defaults.object(forKey: Self.lookUpMetadataKey) as? Bool ?? true
        pdfMetadataIntoPDF = defaults.object(forKey: Self.metadataIntoPDFKey) as? Bool ?? false
        let storedAuthor = defaults.string(forKey: Self.annotationAuthorKey)
        annotationAuthorName = (storedAuthor?.isEmpty == false) ? storedAuthor! : Self.defaultAnnotationAuthor
    }

    func isEnabled(_ id: String) -> Bool { !disabledCommandIDs.contains(id) }

    func setEnabled(_ id: String, _ enabled: Bool) {
        if enabled { disabledCommandIDs.remove(id) } else { disabledCommandIDs.insert(id) }
    }

    func enabledBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { self.isEnabled(id) }, set: { self.setEnabled(id, $0) })
    }

    /// The command tree with disabled commands (and submenus emptied by their
    /// choices) pruned out — what the reader actually shows.
    func visibleCommands(_ commands: [PDFContextCommand] = PDFContextCatalog.noSelection) -> [PDFContextCommand] {
        commands.compactMap { command in
            guard isEnabled(command.id) else { return nil }
            if command.isLeaf { return command }
            let children = visibleCommands(command.children)
            guard !children.isEmpty else { return nil }
            return PDFContextCommand(id: command.id, title: command.title,
                                     shortcut: command.shortcut,
                                     dividerBefore: command.dividerBefore,
                                     children: children)
        }
    }
}

#if canImport(UIKit)
extension Array where Element == PDFContextCommand {
    /// The UIKit sibling of `PDFContextCommandMenuContent`: turns the same
    /// command catalog into real `UIMenuElement`s for PDFKit's edit-menu
    /// (`ReaderPDFView.buildMenu`). A leaf becomes a `UIAction`; a submenu
    /// becomes a `UIMenu`; a `dividerBefore` starts a new `.displayInline`
    /// group, the UIKit equivalent of the SwiftUI renderer's `Divider()`.
    func uiMenuElements(perform: @escaping (PDFContextCommand) -> Void) -> [UIMenuElement] {
        var groups: [[UIMenuElement]] = [[]]
        for command in self {
            if command.dividerBefore && !groups[groups.count - 1].isEmpty {
                groups.append([])
            }
            let element: UIMenuElement = command.isLeaf
                ? UIAction(title: command.title) { _ in perform(command) }
                : UIMenu(title: command.title, children: command.children.uiMenuElements(perform: perform))
            groups[groups.count - 1].append(element)
        }
        return groups.map { UIMenu(options: .displayInline, children: $0) }
    }
}
#endif

#if os(macOS)
extension Array where Element == PDFContextCommand {
    /// The AppKit sibling of `PDFContextCommandMenuContent`: the same command
    /// catalog as a real `NSMenu`, for the selection dot to pop up beside
    /// the selection (`ReaderPDFView`). A leaf becomes an item that performs
    /// the command; a submenu recurses; `dividerBefore` becomes a separator.
    func nsMenu(perform: @escaping (PDFContextCommand) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, command) in enumerated() {
            if command.dividerBefore && index > 0 { menu.addItem(.separator()) }
            if command.isLeaf {
                menu.addItem(PDFCommandMenuItem(command: command, perform: perform))
            } else {
                let item = NSMenuItem(title: command.title, action: nil, keyEquivalent: "")
                item.submenu = command.children.nsMenu(perform: perform)
                menu.addItem(item)
            }
        }
        return menu
    }
}

/// A menu item that carries its own command, so the menu needs no
/// separate target to route the choice back to the reader.
private final class PDFCommandMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(command: PDFContextCommand, perform: @escaping (PDFContextCommand) -> Void) {
        handler = { perform(command) }
        super.init(title: command.title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) {
        fatalError("PDFCommandMenuItem is built in code only")
    }

    @objc private func fire() { handler() }
}
#endif

/// Renders a list of commands as SwiftUI menu content, recursing into
/// submenus. Used inside a `.contextMenu` in the reader. Leading dividers on
/// the first item are suppressed.
struct PDFContextCommandMenuContent: View {
    let commands: [PDFContextCommand]
    let perform: (PDFContextCommand) -> Void

    var body: some View {
        ForEach(Array(commands.enumerated()), id: \.element.id) { index, command in
            if command.dividerBefore && index > 0 { Divider() }
            if command.isLeaf {
                Button(command.title) { perform(command) }
            } else {
                Menu(command.title) {
                    PDFContextCommandMenuContent(commands: command.children, perform: perform)
                }
            }
        }
    }
}

// MARK: - Settings ▸ PDF

/// Settings ▸ PDF (10 Dec 2026): how a PDF opens, who signs its marks, and
/// which of the reading's context commands are offered — Reader's PDF
/// preferences, in this app's Settings.
struct PDFSettingsView: View {
    var body: some View {
        @Bindable var settings = PDFReaderSettings.shared
        Form {
            Section {
                Picker("Pages", selection: $settings.pdfDisplayMode) {
                    Text("Single Page Continuous").tag(PDFDisplayMode.singlePageContinuous)
                    Text("Single Page").tag(PDFDisplayMode.singlePage)
                    Text("Two Pages Continuous").tag(PDFDisplayMode.twoUpContinuous)
                    Text("Two Pages").tag(PDFDisplayMode.twoUp)
                }
                Toggle("Zoom to fit the window", isOn: $settings.pdfZoomToFit)
                Toggle("Display as a book (cover alone, then facing pages)", isOn: $settings.pdfDisplaysAsBook)
                Toggle("Open at the page last read", isOn: $settings.pdfReopenWhereLeft)
            } header: {
                Text("Opening a PDF")
            } footer: {
                Text("How every PDF opens. The View ▸ PDF ▸ Display menu still changes the one in front, without changing these. Escape, or a click on the page, shows two pages full screen; Escape again comes back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            #if os(macOS)
            Section {
                Toggle("Look online for the metadata of a PDF with no Visual-Meta", isOn: $settings.pdfLookUpMetadataOnline)
                Picker("Keep what is found", selection: $settings.pdfMetadataIntoPDF) {
                    Text("In a JSON file beside the PDF").tag(false)
                    Text("In the PDF, as a Visual-Meta appendix page").tag(true)
                }
            } header: {
                Text("Metadata from Online")
            } footer: {
                Text("When a PDF opens without Visual-Meta, Reader asks Crossref, arXiv and OpenAlex about it — by its DOI, its arXiv number, or its title — and, when it finds the work, asks you whether to add it. Nothing is added unasked. A JSON file (“name.reader.json”, as the old Reader library kept) leaves the PDF untouched; an appendix page rewrites the PDF, keeping a copy of it as it was. View ▸ PDF ▸ Look Up Metadata Online… asks for any PDF, whenever you like.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Show the Markup toolbar", isOn: $settings.pdfShowMarkupToolbar)
                Toggle("Thumbnails and Bookmarks on the panel rail", isOn: $settings.pdfRailShowsExtras)
            } header: {
                Text("Extra Furniture")
            } footer: {
                Text("Both off unless you want them, so a PDF opens as the bare page. The Markup toolbar (⇧⌘A) has Preview's sketch, shapes, text boxes, notes, signatures, rectangular selection, rotate, crop and magnifier; every one of those is also in View ▸ PDF ▸ Markup. Thumbnails (⌥⌘2) and Bookmarks (⌥⌘5) open from View ▸ PDF either way.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            #endif
            Section {
                TextField("Name on marks and notes", text: $settings.annotationAuthorName)
            } header: {
                Text("Annotations")
            } footer: {
                Text("Written as the author of each highlight and note in a Save Annotated Copy, and on the notes you write about a PDF. Highlights and notes are kept beside the app, keyed by the PDF's contents — the PDF itself is never changed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                commandToggles(PDFContextCatalog.noSelection, depth: 0)
            } header: {
                Text("Commands with Nothing Selected")
            } footer: {
                Text("What a ctrl-click on a PDF page offers. Turn off what you never use.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                commandToggles(PDFContextCatalog.textSelected, depth: 0)
            } header: {
                Text("Commands for Selected Text")
            } footer: {
                Text("What the selection dot, and a ctrl-click on selected words, offer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(settings.savedQuestions, id: \.self) { question in
                    Text(question)
                }
                Button("Restore the Originals") {
                    settings.savedQuestions = PDFReaderSettings.defaultQuestions
                }
            } header: {
                Text("Ask AI Questions")
            } footer: {
                Text("Offered in a PDF's Ask AI panel, where Edit Questions… changes them. Answered by the model chosen in Settings ▸ AI.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    /// One toggle per command; a submenu's commands fold under its own
    /// toggle, so the tab stays a laptop screen tall.
    private func commandToggles(_ commands: [PDFContextCommand], depth: Int) -> AnyView {
        AnyView(ForEach(commands) { command in
            if command.isLeaf {
                Toggle(command.title, isOn: PDFReaderSettings.shared.enabledBinding(command.id))
            } else {
                DisclosureGroup {
                    commandToggles(command.children, depth: depth + 1)
                } label: {
                    Toggle(command.title, isOn: PDFReaderSettings.shared.enabledBinding(command.id))
                }
            }
        })
    }
}
