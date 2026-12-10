import SwiftUI
import AppKit
import AVFoundation
import ImagePlayground
import UniformTypeIdentifiers

/// UserDefaults keys for user-facing settings.
enum AppSettings {
    static let hideHeadingMarkersKey = "hideHeadingMarkers"
    static let hideVisualMetaKey = "hideVisualMeta"
    static let fullScreenContentWidthKey = "fullScreenContentWidth"
    static let authorNameKey = "authorName"
    static let authorTitleKey = "authorTitle"
    static let authorORCIDKey = "authorORCID"
    static let authorAffiliationKey = "authorAffiliation"
    static let testAccountActiveKey = "testAccountActive"
    static let shareGeneralLocationKey = "shareGeneralLocation"
    static let testAccountNameKey = "testAccountName"
    static let aiPersonProfilePromptKey = "aiPersonProfilePrompt"
    static let aiReadingSummaryPromptKey = "aiReadingSummaryPrompt"
    static let aiReadingIssuesPromptKey = "aiReadingIssuesPrompt"
    /// The Summary's relevance sentence names this subject — set for the
    /// conference at hand ("Hypertext"); cleared, the sentence is left out.
    static let aiRelevanceTopicKey = "aiRelevanceTopic"
    static let aiPersonProfilesEnabledKey = "aiPersonProfilesEnabled"
    // The travelling view modules' tunable prompts (shared names with
    // Knowledge Space, so the module files port unchanged).
    static let aiInsightsPromptKey = "aiInsightsPrompt"
    static let aiThemesPromptKey = "aiThemesPrompt"
    static let aiOpenQuestionsPromptKey = "aiOpenQuestionsPrompt"
    static let aiDisagreementsPromptKey = "aiDisagreementsPrompt"
    static let aiAgreementsPromptKey = "aiAgreementsPrompt"
    static let aiStrangerChallengePromptKey = "aiStrangerChallengePrompt"
    static let aiStrangerSupportPromptKey = "aiStrangerSupportPrompt"
    static let portraitStyleKey = "portraitStyle"
    static let portraitPromptKey = "portraitPrompt"
    static let portraitInstantProcessingKey = "portraitInstantProcessing"
    static let verifyCrossrefKey = "verifyReferencesCrossref"
    static let readerThemeKey = "readerTheme"
    static let readerBodyFontKey = "readerBodyFont"
    static let readerHeadingFontKey = "readerHeadingFont"
    static let listTitleFontKey = "listTitleFont"
    static let readerLayoutStyleKey = "readerLayoutStyle"
    static let venueLabelKey = "venueShelfLabel"
    /// What the whole-library list is called: "Papers" (default) or "Articles".
    static let papersLabelKey = "papersListLabel"
    static let tripleClickSelectsSentenceKey = "tripleClickSelectsSentence"
    static let readerHeaderColumnWidthKey = "readerHeaderColumnWidth"
    static let connectionPortraitsKey = "connectionPortraits"
    static let readAloudRateKey = "readAloud.rate"
    static let readAloudVoiceIDKey = "readAloud.voiceID"
    static let readAloudEngineKey = "readAloud.engine"
    // Hypermedia protocol: the followed spaces, as JSON ([HypermediaSpace]),
    // and the name and address the account was created with. The address
    // is kept in the clear so the app knows an account exists without
    // opening the Keychain — the key itself stays behind that door.
    static let hypermediaSpacesKey           = "hypermedia.spaces"
    static let hypermediaAccountNameKey      = "hypermedia.account.name"
    static let hypermediaAccountUIDKey       = "hypermedia.account.uid"
    // Hypermedia / Hypothesis
    static let hypothesisUsernameKey         = "hypothesis.username"
    static let hypothesisPublicEnabledKey    = "hypothesis.publicAnnotationsEnabled"
    /// Stable service key used for Keychain storage of the API token.
    static let hypothesisService             = "https://api.hypothes.is"
}

/// Where the reader puts a letter's title, byline, and controls.
enum ReaderLayoutStyle: String, CaseIterable, Identifiable {
    /// Above the text — the classic arrangement.
    case topOfLetters = "Top of Letters"
    /// Beside the text, leaving the reading view to the words alone.
    case rightColumn = "Right Column"
    var id: String { rawValue }
}

/// The Settings window's tabs, addressable so other parts of the app can
/// open Settings onto a particular one.
enum SettingsTab: Hashable {
    case author, editor, reading, overview, assistive, annotation, layout, library, hypermedia, ai, modules, openSource
    /// The AI tab's prompts, relevance and profiles (10 Nov 2026): its own
    /// tab, so neither fills more than a laptop's screen.
    case aiPrompts
    case concepts
    case tags
    case portraits
    /// How a PDF opens and which of its context commands are offered —
    /// Reader's PDF preferences (10 Dec 2026).
    case pdf
}

/// The app's Settings window (Origami Text → Settings…, ⌘,).
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            AuthorSettingsView()
                .tabItem { Label("Author", systemImage: "person.text.rectangle") }
                .tag(SettingsTab.author)
            EditorSettingsView()
                .tabItem { Label("Editor", systemImage: "square.and.pencil") }
                .tag(SettingsTab.editor)
            ReadingSettingsView()
                .tabItem { Label("Reading", systemImage: "book") }
                .tag(SettingsTab.reading)
            OverviewSettingsView()
                .tabItem { Label("Overview", systemImage: "list.bullet.rectangle.portrait") }
                .tag(SettingsTab.overview)
            AssistiveSettingsView()
                .tabItem { Label("Assistive", systemImage: "accessibility") }
                .tag(SettingsTab.assistive)
            AnnotationSettingsView()
                .tabItem { Label("Annotations", systemImage: "highlighter") }
                .tag(SettingsTab.annotation)
            PDFSettingsView()
                .tabItem { Label("PDF", systemImage: "doc.richtext") }
                .tag(SettingsTab.pdf)
            LayoutSettingsView()
                .tabItem { Label("Layout", systemImage: "sidebar.right") }
                .tag(SettingsTab.layout)
            LibrarySettingsView()
                .tabItem { Label("Library", systemImage: "books.vertical") }
                .tag(SettingsTab.library)
            HypermediaSettingsView()
                .tabItem { Label("Hypermedia", systemImage: "network") }
                .tag(SettingsTab.hypermedia)
            AISettingsView(part: .models)
                .tabItem { Label("AI", systemImage: "sparkles") }
                .tag(SettingsTab.ai)
            AISettingsView(part: .prompts)
                .tabItem { Label("AI Prompts", systemImage: "text.bubble") }
                .tag(SettingsTab.aiPrompts)
            ConceptsSettingsView()
                .tabItem { Label("Concepts", systemImage: "character.book.closed") }
                .tag(SettingsTab.concepts)
            TagsSettingsView()
                .tabItem { Label("Tags", systemImage: "tag") }
                .tag(SettingsTab.tags)
            PortraitsSettingsView()
                .tabItem { Label("Portraits", systemImage: "person.crop.square") }
                .tag(SettingsTab.portraits)
            ModulesSettingsView()
                .tabItem { Label("View Modules", systemImage: "puzzlepiece.extension") }
                .tag(SettingsTab.modules)
            OpenSourceSettingsView()
                .tabItem { Label("Open Source", systemImage: "shippingbox") }
                .tag(SettingsTab.openSource)
        }
        // Wide enough for all the tab buttons to stand in one row —
        // narrower, the toolbar crops the trailing tabs. 1100 since the
        // PDF tab joined them (10 Dec 2026).
        .frame(width: 1100)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// How the reader arranges a letter around its text. The letter's
/// identity and controls live in the column on the right, as in
/// Knowledge Space; full screen alone puts the header with the words.
private struct LayoutSettingsView: View {
    @AppStorage(AppSettings.connectionPortraitsKey)
    private var connectionPortraits = true
    @AppStorage(AppSettings.venueLabelKey)
    private var venueLabel = "Journals"
    @AppStorage(AppSettings.papersLabelKey)
    private var papersLabel = "Papers"
    @AppStorage(AppSettings.listTitleFontKey) private var listTitleFamily = ""
    private let listFamilies = NSFontManager.shared.availableFontFamilies.sorted()

    var body: some View {
        Form {
            Section {
                Picker("Title Font", selection: $listTitleFamily) {
                    Text("System (default)").tag("")
                    ForEach(listFamilies, id: \.self) { family in
                        Text(family).tag(family)
                    }
                }
                if !listTitleFamily.isEmpty {
                    Button("Reset to System") { listTitleFamily = "" }
                }
            } header: {
                Text("Document Lists")
            } footer: {
                Text("Typeface for document and book titles in all lists. System uses the default macOS interface font.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Author portraits on connection cards", isOn: $connectionPortraits)
            } footer: {
                Text("Shows each author's portrait on the cards in the reading margins — the letters this one links to and the letters that link back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Call the venues shelf", selection: $venueLabel) {
                    Text("Journals").tag("Journals")
                    Text("Proceedings").tag("Proceedings")
                }
                .pickerStyle(.segmented)
                Picker("Call the library list", selection: $papersLabel) {
                    Text("Papers").tag("Papers")
                    Text("Articles").tag("Articles")
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Library")
            } footer: {
                Text("The sidebar shelf that groups books by the journal or proceedings they are part of, and the list of every book in the library — call them whichever fits your library.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Annotation: the reader's vocabulary — each kind's name and the
/// colour its annotated words take in the reading. The canonical kind
/// stays in the stored annotation; these are this reader's words and
/// inks for them.
private struct AnnotationSettingsView: View {
    /// Bumps to re-read the bindings after a Reset.
    @State private var refresh = 0

    var body: some View {
        Form {
            Section {
                ForEach(ReaderAnnotationKind.allCases) { kind in
                    HStack(spacing: 10) {
                        ColorPicker("", selection: colorBinding(kind),
                                    supportsOpacity: false)
                            .labelsHidden()
                        TextField(kind.rawValue, text: nameBinding(kind))
                            .textFieldStyle(.roundedBorder)
                        Button("Reset") {
                            AnnotationKindStyle.reset(kind)
                            refresh += 1
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            } header: {
                Text("Annotation Kinds")
            } footer: {
                Text("The Annotate menu's kinds: rename them to your own words, and choose the colour each paints on the annotated text. The stored annotations keep the canonical kind, so sidecars read the same everywhere.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .id(refresh)
    }

    private func nameBinding(_ kind: ReaderAnnotationKind) -> Binding<String> {
        Binding(
            get: { AnnotationKindStyle.displayName(of: kind) },
            set: { AnnotationKindStyle.setDisplayName($0, for: kind) })
    }

    private func colorBinding(_ kind: ReaderAnnotationKind) -> Binding<Color> {
        Binding(
            get: { AnnotationKindStyle.color(of: kind) },
            set: { AnnotationKindStyle.setHex($0.annotationHex, for: kind) })
    }
}

// MARK: - Read Aloud settings

private struct ReadAloudSettingsSection: View {
    @AppStorage(AppSettings.readAloudEngineKey) private var engineID = "apple"
    @AppStorage(AppSettings.readAloudRateKey) private var rate: Double = 1.0
    @AppStorage(AppSettings.readAloudVoiceIDKey) private var voiceID = ""

    private var appleVoices: [AVSpeechSynthesisVoice] { AppleSpeechEngine.availableVoices() }

    var body: some View {
        Picker("Voice", selection: $engineID) {
            Text("Apple (system voices)").tag("apple")
            #if arch(arm64) && canImport(Qwen3TTS)
            Text("Neural \u{2014} Qwen3-TTS (on-device)").tag("qwen3")
            #endif
        }
        .pickerStyle(.inline)

        if engineID == "apple" {
            Picker("System voice", selection: $voiceID) {
                Text("Default").tag("")
                ForEach(appleVoices, id: \.identifier) { v in
                    Text(v.name).tag(v.identifier)
                }
            }
            .pickerStyle(.menu)
        }

        #if arch(arm64) && canImport(Qwen3TTS)
        if engineID == "qwen3" {
            Qwen3InstallRow()
        }
        #endif

        HStack {
            Text("Speed")
            Slider(value: $rate, in: 0.5...2.0, step: 0.05)
            Text(String(format: "%.2g\u{00D7}", rate))
                .monospacedDigit()
                .frame(width: 36, alignment: .trailing)
        }
    }
}

#if arch(arm64) && canImport(Qwen3TTS)
private struct Qwen3InstallRow: View {
    // Observe the shared installer directly — @Observable propagates changes
    private var installer: VoiceInstaller { VoiceInstaller.shared }

    @AppStorage("readAloud.qwen3.speaker") private var qwen3Speaker = "Ryan"
    @AppStorage("readAloud.qwen3.instruct") private var qwen3Instruct = "Speak naturally."

    private let styleOptions = [
        "Speak naturally.",
        "Read this as a news anchor.",
        "Read this slowly and solemnly.",
        "Speak in a cheerful, upbeat tone."
    ]

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Neural voice \u{2014} Qwen3-TTS")
                Text("On-device, ~1.8 GB. Nothing sent anywhere.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            installControl
        }

        if case .installed = installer.state {
            Picker("Speaker", selection: $qwen3Speaker) {
                Text("Ryan").tag("Ryan")
                Text("Aiden").tag("Aiden")
            }
            .pickerStyle(.inline)

            Picker("Style", selection: $qwen3Instruct) {
                ForEach(styleOptions, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
        }

        if !VoiceInstaller.isHardwareSupported {
            Text("Requires Apple silicon with 16 GB memory.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var installControl: some View {
        switch installer.state {
        case .notInstalled:
            if VoiceInstaller.isHardwareSupported {
                Button("Install Voice") {
                    Task { await VoiceInstaller.shared.install() }
                }
                .buttonStyle(.bordered)
            } else {
                Text("Requires Apple Silicon, 16 GB")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .downloading(let fraction, let bps):
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    ProgressView(value: fraction)
                        .frame(width: 140)
                    Text(downloadLabel(fraction: fraction, bps: bps))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Button {
                    Task { await VoiceInstaller.shared.cancel() }
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

        case .verifying:
            HStack(spacing: 6) {
                ProgressView().scaleEffect(0.7)
                Text("Checking files\u{2026}").font(.caption).foregroundStyle(.secondary)
            }

        case .installed(let bytes):
            HStack(spacing: 8) {
                Label("Installed \u{00B7} \(formatted(bytes: bytes))",
                      systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                Button("Remove") {
                    Task { await VoiceInstaller.shared.uninstall() }
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
            }

        case .failed(let msg):
            HStack(spacing: 8) {
                Text(msg).font(.caption).foregroundStyle(.red)
                Button("Retry") {
                    Task { await VoiceInstaller.shared.install() }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func downloadLabel(fraction: Double, bps: Double) -> String {
        let total = Int64(1_800_000_000)
        let done = Int64(Double(total) * fraction)
        let speed = bps > 0 ? " \u{00B7} \(formatted(bytes: Int64(bps)))/s" : ""
        return "\(formatted(bytes: done)) of \(formatted(bytes: total))\(speed)"
    }

    private func formatted(bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
#endif

// MARK: - Assistive settings

private struct AssistiveSettingsView: View {
    var body: some View {
        Form {
            Section {
                ReadAloudSettingsSection()
            } header: {
                Text("Read Aloud")
            } footer: {
                Text("Press Space to start or stop reading aloud. If text is selected, only the selection is read; otherwise reading begins from the start of the current page.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Reading settings

/// Reading: how EPUBs are presented — the theme (background and text
/// colours), which follows light and dark mode.
private struct ReadingSettingsView: View {
    @AppStorage(AppSettings.readerThemeKey)
    private var readerTheme = ReaderTheme.highContrast.rawValue
    @AppStorage(AppSettings.readerBodyFontKey)
    private var bodyFont = ReaderStyle.defaultBodyFont
    @AppStorage(AppSettings.readerHeadingFontKey)
    private var headingFont = ReaderStyle.defaultHeadingFont
    /// How citations read in a document — as written, numbered, or
    /// superscript. Applies live to whatever is open; the citation's
    /// click is the same in every style. (As in Knowledge Space.)
    @AppStorage("origamiCitationStyle")
    private var citationStyleRaw = OrigamiCitationStyle.authorDate.rawValue
    /// How endnote and footnote marks read — superscript numbers by
    /// default, as the paper prints them. Never superscript together
    /// with citations: a raised number must mean exactly one thing.
    @AppStorage(ReaderNoteStyle.defaultsKey)
    private var noteStyleRaw = ReaderNoteStyle.superscript.rawValue
    @AppStorage(ReaderNoteStyle.popupKey) private var notesAsPopup = true
    @AppStorage("reopenWhereLeftOff") private var reopenWhereLeftOff = false
    @AppStorage(SelectionContextStyle.key) private var selectionStyleRaw = SelectionContextStyle.custom.rawValue
    /// Whether citation cards may ask the scholarly services for what
    /// the package left out — see CitationLookup.swift.
    @AppStorage(CitationLookup.enabledKey) private var lookupCitedWorks = true
    @AppStorage(AppSettings.tripleClickSelectsSentenceKey) private var tripleClickSelectsSentence = true
    @AppStorage(CitationLookup.openAlexKeyKey) private var openAlexKey = ""
    @AppStorage(ReaderMarginMode.leftKey) private var leftMarginRaw = ReaderMarginMode.annotation.rawValue
    @AppStorage(ReaderMarginMode.rightKey) private var rightMarginRaw = ReaderMarginMode.outline.rawValue
    @AppStorage(ReaderMarginMode.autoHideKey) private var marginsAutoHide = true
    /// The References page's sources — see ReferenceStatus.swift.
    @AppStorage(ReferenceStatus.retractionWatchKey) private var referencesRetractionWatch = true
    @AppStorage(ReferenceStatus.crossrefNoticesKey) private var referencesCrossrefNotices = true
    @AppStorage(ReferenceStatus.openAccessKey) private var referencesOpenAccess = true
    @AppStorage(ReferenceStatus.citationCountsKey) private var referencesCitationCounts = true
    @AppStorage(ReferenceStatus.replicationsKey) private var referencesReplications = true
    @AppStorage(ReferenceStatus.sciteKey) private var referencesScite = true
    @AppStorage(ReferenceStatus.openAlexKey) private var referencesOpenAlex = true
    @State private var retractionWatchBeat = 0
    /// The library's references, for Check Library Now.
    @Environment(AppModel.self) private var model
    private var citedWorks: CitedWorksCheck { CitedWorksCheck.shared }

    /// What the shared record holds, or what the pass is doing.
    private var citedWorksState: String {
        if citedWorks.isRunning {
            return "Checking \(citedWorks.done.formatted()) of \(citedWorks.total.formatted()) cited works…"
        }
        var line = "\(citedWorks.recorded.formatted()) cited works in the shared record"
        if let last = citedWorks.lastChecked {
            line += ", checked \(last.formatted(date: .abbreviated, time: .shortened))"
        }
        return line
    }

    private let families = NSFontManager.shared.availableFontFamilies.sorted()

    /// The Retraction Watch copy as it stands, for the References section.
    private var retractionWatchState: String {
        if ReferenceStatus.isRefreshingIndex { return "Fetching the database…" }
        if let index = ReferenceStatus.retractionIndex {
            var line = "\(index.records.formatted()) retraction notices, updated \(index.updated.formatted(date: .abbreviated, time: .shortened))"
            if let replications = ReferenceStatus.replicationIndex {
                line += " · \(replications.records.formatted()) replication attempts"
            }
            return line
        }
        if let error = ReferenceStatus.indexError { return error }
        return "Not yet fetched — it arrives when References first opens"
    }

    @State private var showsThemeColorEditor = false

    var body: some View {
        Form {
            Section {
                Picker("Theme", selection: $readerTheme) {
                    ForEach(ReaderTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme.rawValue)
                    }
                }
                .pickerStyle(.menu)
                Button("Edit Theme Colors…") {
                    showsThemeColorEditor = true
                }
            } footer: {
                Text("Background and text colour across the whole app — lists, columns, and reading surface. Cream and Soft Peach reduce visual stress for dyslexic readers (BDA). Yellow Tint, Green Tint, and Purple Tint simulate Irlen overlays. Black on Yellow is recommended for macular degeneration. Night and Solarized suit photophobia and low-light reading. Themes follow light and dark mode. Edit Theme Colors adjusts the selected theme's own colours — and the highlight inks — to taste.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // Author's Settings ▸ Appearance ▸ Margins: what each margin
            // beside the Scroll column holds, and whether they hide.
            Section {
                Picker("Left Margin:", selection: $leftMarginRaw) {
                    ForEach(ReaderMarginMode.allCases) { mode in
                        Text(mode.label).tag(mode.rawValue).help(mode.help)
                    }
                }
                .pickerStyle(.menu)
                Picker("Right Margin:", selection: $rightMarginRaw) {
                    ForEach(ReaderMarginMode.allCases) { mode in
                        Text(mode.label).tag(mode.rawValue).help(mode.help)
                    }
                }
                .pickerStyle(.menu)
                Toggle("Auto Hide Margins after 4 sec:", isOn: $marginsAutoHide)
            } header: {
                Text("Margins")
            } footer: {
                Text("Scroll reads in a column, as Author does, with a margin either side. Outline puts the document's headings in a margin, with the one at the top of the screen in bold — click one to go to it. Annotation gives a margin to your note on the whole document — the same note Add Note… writes — typed straight into the margin and kept as you write. With Auto Hide, a margin shows when the pointer moves into it and hides 4 seconds after it leaves.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Citations", selection: $citationStyleRaw) {
                    ForEach(OrigamiCitationStyle.allCases) { style in
                        Text(style.displayName).tag(style.rawValue)
                    }
                }
                .pickerStyle(.menu)
                Picker("Endnotes & Footnotes", selection: $noteStyleRaw) {
                    ForEach(ReaderNoteStyle.allCases) { style in
                        Text(style.displayName).tag(style.rawValue)
                    }
                }
                .pickerStyle(.menu)
                Picker("Notes open", selection: $notesAsPopup) {
                    Text("As a popup").tag(true)
                    Text("In place").tag(false)
                }
                .pickerStyle(.segmented)
                .disabled(noteStyleRaw == ReaderNoteStyle.fold.rawValue)
            } header: {
                Text("Citations & Notes")
            } footer: {
                Text("How citations and note marks read: citations as (Hegland 2025), [3], or the number raised; notes as the raised number the paper prints (the default), bracketed, a quiet ‡, or the [] fold — stretchtext's offer, which in the Faithful view opens the note's words in place. Other marks open their note in a popup over the page, or in place, as chosen; with popups the book's own footnote boxes are hidden from the text. A raised number must mean exactly one thing, so choosing Superscript for one moves the other off it. The click is the same in every style — the source's card, or the note.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .onChange(of: citationStyleRaw) {
                if citationStyleRaw == OrigamiCitationStyle.superscript.rawValue,
                   noteStyleRaw == ReaderNoteStyle.superscript.rawValue {
                    noteStyleRaw = ReaderNoteStyle.bracketed.rawValue
                }
            }
            .onChange(of: noteStyleRaw) {
                if noteStyleRaw == ReaderNoteStyle.superscript.rawValue,
                   citationStyleRaw == OrigamiCitationStyle.superscript.rawValue {
                    citationStyleRaw = OrigamiCitationStyle.numeric.rawValue
                }
            }
            Section {
                Toggle("Reopen books where I left off", isOn: $reopenWhereLeftOff)
            } footer: {
                Text("Off, a book always opens at its beginning. On, it opens in Scrolling at the chapter and place you were last reading.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Selection", selection: $selectionStyleRaw) {
                    ForEach(SelectionContextStyle.allCases) { style in
                        Text(style.label).tag(style.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Selection")
            } footer: {
                Text("Custom: selecting words in Scroll or Horizontal shows a small dot just below and right of them; its menu offers Annotate, Copy as Citation and Context, which opens a panel of what this paper and your library know about the words. System: no dot, only the right-click menu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                ContextOnlineSettings()
            } header: {
                Text("Context Panel Online")
            } footer: {
                Text("When the context panel opens, these sources are asked about the selected words, and only then. Each sends the words you selected, nothing else. Local only turns them all off.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Triple-click selects the sentence", isOn: $tripleClickSelectsSentence)
            } footer: {
                Text("In the native reading styles, a triple-click selects the whole sentence around the click — the reading's natural unit. Off, it selects the paragraph, the system's way. Double-click always selects the word.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Look up cited works online", isOn: $lookupCitedWorks)
                TextField("OpenAlex API key (optional)", text: $openAlexKey)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!lookupCitedWorks)
            } header: {
                Text("Cited Works")
            } footer: {
                Text("When a citation's card lacks an abstract, the app asks Crossref and Semantic Scholar (both free, no account) and shows what they know — abstract, TL;DR, venue, DOI, an open-access link — naming the source. Answers are kept on this Mac, so a work is looked up once. OpenAlex has the widest abstract coverage but requires a free API key (openalex.org/settings/api); paste one to put it first in line.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Keep the Retraction Watch database on this Mac", isOn: $referencesRetractionWatch)
                HStack {
                    let _ = retractionWatchBeat
                    Text(retractionWatchState)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Update Now") {
                        Task {
                            retractionWatchBeat += 1
                            await ReferenceStatus.refreshIndexIfStale(force: true)
                            await ReferenceStatus.refreshReplicationsIfStale(force: true)
                            retractionWatchBeat += 1
                        }
                    }
                    .disabled(!(referencesRetractionWatch || referencesReplications)
                              || ReferenceStatus.isRefreshingIndex)
                }
                Toggle("Keep the FORRT replication database on this Mac", isOn: $referencesReplications)
                Toggle("Check each DOI with Crossref for retractions and corrections", isOn: $referencesCrossrefNotices)
                Toggle("Show which works are free to read (Unpaywall)", isOn: $referencesOpenAccess)
                Toggle("Show how often each work is cited (OpenCitations)", isOn: $referencesCitationCounts)
                Toggle("Show how later papers cite each work — supporting or disputing (scite)", isOn: $referencesScite)
                Toggle("Ask OpenAlex about each work — retracted, topics, authors, abstract", isOn: $referencesOpenAlex)
                HStack {
                    Text(citedWorksState)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if citedWorks.isRunning {
                        Button("Stop") { citedWorks.cancel() }
                    } else {
                        Button("Check Library Now") {
                            citedWorks.start(docs: model.index.allByID.mapValues(\.doc),
                                             folder: model.index.folderURL)
                        }
                        .disabled(model.index.folderURL == nil)
                    }
                }
            } header: {
                Text("References")
            } footer: {
                Text("The References page, beside Focus at the reading's foot, marks each cited work. Pills tell whether it can be trusted — Retracted, Withdrawn, Expression of Concern, Corrected, Replicated, Not Replicated, Preprint, Unverified; words say what it is and how it is used — Foundational (cited by the paper's other references), Top 1% Cited, Classic, Data, Review, Key, Self, In Library, Open Access. The Retraction Watch database (about 67 MB, updated daily) and FORRT's replication database (about 10 MB) are kept on this Mac and checked offline; both are fetched when References first opens and refreshed when over a week old — never at launch. The live checks (Crossref, the DOI system, Unpaywall, OpenCitations) are free and need no account; each DOI is asked once a month. OpenAlex and scite are asked about each DOI too, without an account: OpenAlex for its retracted flag, topics, authors with their ORCID iDs, citations by year and an abstract; scite for how later papers cite the work — Supported and Disputed count the citing statements that back or contest it. Foundational and the map's lines come from Look up cited works online. Check Library Now asks all of this, politely and one work at a time, for every work your library cites, and writes it to the community folder as origami-cited-works.json — the headset reads it there and asks no service itself. A work is checked again after a month.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .task {
                await ReferenceStatus.loadIndexIfNeeded()
                await ReferenceStatus.loadReplicationsIfNeeded()
                await citedWorks.refreshCount(folder: model.index.folderURL)
                retractionWatchBeat += 1
            }
            Section {
                Picker("Body", selection: $bodyFont) {
                    ForEach(families, id: \.self) { family in
                        Text(family).font(.custom(family, size: 13)).tag(family)
                    }
                }
                Picker("Headings", selection: $headingFont) {
                    ForEach(families, id: \.self) { family in
                        Text(family).font(.custom(family, size: 13)).tag(family)
                    }
                }
                Button("Reset to Times / Georgia") {
                    bodyFont = ReaderStyle.defaultBodyFont
                    headingFont = ReaderStyle.defaultHeadingFont
                }
            } header: {
                Text("Fonts")
            } footer: {
                Text("Any font installed on this Mac, used everywhere words render — every reading style, the document views, the cards and columns. Defaults are Times for body and Georgia for headings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showsThemeColorEditor) {
            ThemeColorEditorView(
                theme: ReaderTheme(rawValue: readerTheme) ?? .highContrast)
        }
    }
}

/// Settings ▸ Reading ▸ Edit Theme Colors… — as in Author: each of the
/// selected theme's colour roles is a row with a Light and a Dark well
/// and its own Reset; the highlight inks (the annotation kinds) follow;
/// Reset All restores every built-in. Changes apply immediately — each
/// write bumps the overrides tick the themed views observe.
private struct ThemeColorEditorView: View {
    let theme: ReaderTheme
    @Environment(\.dismiss) private var dismiss
    /// Bumps to re-read the well bindings after a Reset.
    @State private var refresh = 0

    private var palette: (lightBackground: String, lightText: String,
                          darkBackground: String, darkText: String) {
        theme.builtinPalette ?? ReaderTheme.highContrastEditorPalette
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(theme.displayName) Theme Colors")
                .font(.headline)
            Text("Changes apply immediately. Reset restores the built-in color.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    Text("")
                    Text("Light").font(.caption.bold())
                    Text("Dark").font(.caption.bold())
                    Text("")
                }
                colorRow("Page background", key: theme.backgroundOverrideKey,
                         light: palette.lightBackground, dark: palette.darkBackground)
                colorRow("Body text", key: theme.textOverrideKey,
                         light: palette.lightText, dark: palette.darkText)
            }
            Divider()
            Text("Highlights")
                .font(.caption.bold())
            ForEach(ReaderAnnotationKind.allCases) { kind in
                HStack(spacing: 10) {
                    ColorPicker("", selection: highlightBinding(kind),
                                supportsOpacity: false)
                        .labelsHidden()
                    Text(AnnotationKindStyle.displayName(of: kind))
                    Spacer()
                    Button("Reset") {
                        AnnotationKindStyle.resetColor(kind)
                        refresh += 1
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
            HStack {
                Button("Reset All") {
                    ThemeColorOverrides.reset(names: theme.overrideKeys)
                    ReaderAnnotationKind.allCases.forEach {
                        AnnotationKindStyle.resetColor($0)
                    }
                    refresh += 1
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 420)
        .id(refresh)
    }

    @ViewBuilder
    private func colorRow(_ title: String, key: String,
                          light: String, dark: String) -> some View {
        GridRow {
            Text(title)
            ColorPicker("", selection: overrideBinding(key: key, dark: false, fallback: light),
                        supportsOpacity: false)
                .labelsHidden()
            ColorPicker("", selection: overrideBinding(key: key, dark: true, fallback: dark),
                        supportsOpacity: false)
                .labelsHidden()
            Button("Reset") {
                ThemeColorOverrides.reset(key)
                refresh += 1
            }
            .buttonStyle(.link)
            .font(.caption)
        }
    }

    private func overrideBinding(key: String, dark: Bool,
                                 fallback: String) -> Binding<Color> {
        Binding(
            get: {
                Color(hexCode: ThemeColorOverrides.hex(for: key, dark: dark) ?? fallback)
                    ?? .gray
            },
            set: {
                ThemeColorOverrides.setHex($0.annotationHex, for: key, dark: dark)
            })
    }

    private func highlightBinding(_ kind: ReaderAnnotationKind) -> Binding<Color> {
        Binding(
            get: { AnnotationKindStyle.color(of: kind) },
            set: { AnnotationKindStyle.setHex($0.annotationHex, for: kind) })
    }
}

/// Who is writing: used as the default author of new documents and in the
/// Visual-Meta self-citation of exported documents.
private struct AuthorSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground
    @AppStorage(AppSettings.authorNameKey) private var name = ""
    @AppStorage(AppSettings.authorTitleKey) private var title = ""
    @AppStorage(AppSettings.authorORCIDKey) private var orcid = ""
    @AppStorage(AppSettings.authorAffiliationKey) private var affiliation = ""
    @AppStorage(AppSettings.portraitStyleKey) private var portraitStyle = PortraitStyle.illustration.rawValue
    @AppStorage(AppSettings.portraitPromptKey) private var portraitPrompt = PortraitStyle.defaultConcept
    @State private var muteName = ""

    private var portraitsFooter: String {
        if !supportsImagePlayground {
            "Cartoon portraits need Apple Intelligence, which is not available on this Mac. Photos added to contact records are shown as-is."
        } else if !model.portraits.supportsAutomaticGeneration {
            "This Mac only allows cartoon portraits through the Image Playground window, so each is drawn from the contact record — this style and prompt are pre-set there. The original photos are never altered."
        } else {
            "Photos added to a contact record are turned into cartoon portraits, drawn on this Mac by Apple's Image Playground using this style and prompt. Changing the style re-draws every portrait from its original photo — the photos themselves are never altered."
        }
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                TextField("Name", text: $name, prompt: Text(NSFullUserName()))
                Picker("Title", selection: $title) {
                    Text("None").tag("")
                    ForEach(["Dr.", "Prof.", "Prof. Dr.", "Mr.", "Ms.", "Mrs.", "Mx."], id: \.self) { option in
                        Text(option).tag(option)
                    }
                }
                TextField("ORCID", text: $orcid, prompt: Text("0000-0002-1825-0097"))
                TextField("Affiliation", text: $affiliation, prompt: Text("University or organisation"))
            } footer: {
                Text("Used as the default author for new documents. Title, ORCID, and affiliation are included in the Visual-Meta self-citation when you export a document whose author matches your name.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(model.isTestAccountActive)
            Section {
                Toggle("Act as test account", isOn: $model.isTestAccountActive)
                if model.isTestAccountActive {
                    TextField("Test name", text: $model.testAccountName)
                }
            } header: {
                Text("Test Account")
            } footer: {
                Text("While active, the app takes on this identity everywhere: new documents are authored by it, and the library bolds documents addressed to it. Name only — your title, ORCID, and affiliation are never attached. Switch off to return to yourself.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Cartoon style", selection: $portraitStyle) {
                    ForEach(PortraitStyle.allCases) { style in
                        Text(style.label).tag(style.rawValue)
                    }
                }
                .onChange(of: portraitStyle) {
                    model.portraits.restyleAllPortraits()
                }
                TextField("Portrait prompt", text: $portraitPrompt, axis: .vertical)
                    .lineLimit(2...4)
                if portraitPrompt != PortraitStyle.defaultConcept {
                    Button("Reset Prompt to Default") {
                        portraitPrompt = PortraitStyle.defaultConcept
                    }
                }
                if model.portraits.isRestyling {
                    ProgressView(value: Double(model.portraits.restyleDone),
                                 total: Double(max(model.portraits.restyleTotal, 1))) {
                        Text("Re-drawing portraits… \(model.portraits.restyleDone) of \(model.portraits.restyleTotal)")
                            .font(.caption)
                    }
                } else if model.portraits.supportsAutomaticGeneration {
                    Button("Redo All Portraits") {
                        model.portraits.restyleAllPortraits()
                    }
                }
            } header: {
                Text("Contact Portraits")
            } footer: {
                Text(portraitsFooter)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                if model.mutedAuthors.isEmpty {
                    Text("No one is muted.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.mutedAuthors, id: \.self) { mutedName in
                    LabeledContent(mutedName) {
                        Button("Unmute") {
                            model.mutedAuthors.removeAll { $0 == mutedName }
                        }
                    }
                }
                HStack {
                    TextField("Name to mute", text: $muteName)
                    Button("Mute") {
                        let trimmed = muteName.trimmingCharacters(in: .whitespaces)
                        guard !trimmed.isEmpty, !model.isMuted(trimmed) else { return }
                        model.mutedAuthors.append(trimmed)
                        muteName = ""
                    }
                    .disabled(muteName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Muted People")
            } footer: {
                Text("Documents from muted people are not shown in the library lists. Their files stay in the library folder untouched.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// The prompts behind the AI features, fully user-owned. Everything runs
/// on this Mac only — no text leaves it. One editor, a picker to choose
/// which prompt it edits: the reading foot's AI group (Summary,
/// Issues) and the continual Person Profiles.
/// Settings ▸ AI ▸ Vision Pro (9 Nov 2026): the Mac serving its AI to the
/// headset — whichever model is chosen above answers for it.
private struct ServeAISettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var server = MacAIServer.shared
    @State private var on = MacAIServer.shared.isEnabled

    var body: some View {
        Section {
            Toggle("Serve AI to Vision Pro", isOn: $on)
                .onChange(of: on) {
                    server.isEnabled = on
                    server.keepUp(community: model.index.folderURL)
                }
            Text(server.status + (server.answered > 0 ? " \(server.answered) answered." : ""))
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("Vision Pro")
        } footer: {
            Text("While on, this Mac answers Vision Pro\u{2019}s AI requests with the model chosen above \u{2014} one Reader downloaded and runs here, Apple Intelligence, or a server you added \u{2014} so the headset needs no Ollama and nothing typed: it finds this Mac through the community folder, which also carries the private key only your devices hold. Your Mac must be awake and on the same network.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct AISettingsView: View {
    /// Which half of AI this tab shows: the models (and serving Vision
    /// Pro), or the prompts, relevance and profiles.
    enum Part { case models, prompts }
    let part: Part

    /// As tall as the screen allows and no taller — the Form scrolls
    /// within it — so a 14-inch Mac sees the whole window (10 Nov 2026).
    private var height: CGFloat {
        let visible = NSScreen.main?.visibleFrame.height ?? 900
        return min(760, max(420, visible - 160))
    }

    @AppStorage(AppSettings.aiReadingSummaryPromptKey) private var summaryPrompt =
        ReadingAnalysisKind.summary.defaultPrompt
    @AppStorage(AppSettings.aiReadingIssuesPromptKey) private var issuesPrompt =
        ReadingAnalysisKind.issues.defaultPrompt
    @AppStorage(AppSettings.aiPersonProfilePromptKey) private var personProfilePrompt = AuthorProfiles.defaultPrompt
    @AppStorage(AppSettings.aiPersonProfilesEnabledKey) private var personProfilesEnabled = true
    @AppStorage(AppSettings.aiRelevanceTopicKey) private var relevanceTopic = ""
    @State private var selection = "Summary"

    private var prompt: Binding<String> {
        switch selection {
        case "Issues": $issuesPrompt
        case "Person Profiles": $personProfilePrompt
        default: $summaryPrompt
        }
    }

    private var defaultValue: String {
        switch selection {
        case "Issues": ReadingAnalysisKind.issues.defaultPrompt
        case "Person Profiles": AuthorProfiles.defaultPrompt
        default: ReadingAnalysisKind.summary.defaultPrompt
        }
    }

    private var note: String {
        switch selection {
        case "Issues":
            "The reading foot's AI ▸ Issues: an honest reviewer's pass — the logic first, then factual correctness, then the structure and what is missing."
        case "Person Profiles":
            "Revises one person's profile from their new letters and statements — interests, concerns, temperament, way of writing. Runs continually as letters arrive, when enabled below."
        default:
            "The reading foot's AI ▸ Summary: the open document in the plainest language, with its names and keywords — each a click to find them in the text."
        }
    }

    var body: some View {
        Form {
            if part == .models {
                // The language model itself: Apple's built-in, or any
                // OpenAI-compatible server (Ollama, LM Studio) — chosen
                // once, used by the reading's AI.
                LLMModelSettingsSections()
                ServeAISettingsSection()
            } else {
                promptSections
            }
        }
        .formStyle(.grouped)
        .frame(height: height)
    }

    @ViewBuilder private var promptSections: some View {
            Section {
                Picker("Prompt", selection: $selection) {
                    ForEach(["Summary", "Issues", "Person Profiles"],
                            id: \.self) {
                        Text($0)
                    }
                }
                .pickerStyle(.menu)
                TextEditor(text: prompt)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(minHeight: 240)
            } header: {
                Text("AI Prompts")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(AIPrivacy.statement) \(note)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Reset to Default") { prompt.wrappedValue = defaultValue }
                }
            }
            Section {
                TextField("Relevance to", text: $relevanceTopic)
            } header: {
                Text("Relevance")
            } footer: {
                Text("The AI Summary adds one sentence after the summary stating each paper's relevance to this subject — set for the conference at hand. Clear it and the sentence is left out.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Build person profiles continually", isOn: $personProfilesEnabled)
            } footer: {
                Text("As letters and transcripts arrive, the on-device model revises a profile of each author — interests, concerns, temperament, way of writing — shown on their card and page, and available to views. Each document is read once; nothing leaves this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
    }
}

/// Views are exchangeable modules — this tab explains how to write and
/// share one, and lists what's installed, each with a checkbox for
/// whether it shows on the sidebar.
private struct ModulesSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var xcodeExportID = LibraryViewRegistry.modules.first?.id ?? ""
    @State private var origamiExportID = LibraryViewRegistry.modules.first?.id ?? ""
    @State private var importedModules = ModuleExchange.importedArchives()
    @State private var shareNote: String?
    @State private var showsCreateGuide = false

    var body: some View {
        Form {
            Section {
                Text("Every view in the sidebar's Views section is a module: one Swift file anyone can write, share, and install. Views are how a community grows its own ways of seeing — the documents stay the same; the ways of looking multiply.")
                    .font(.callout)
            }
            Section {
                // A fixed window of about five rows; the rest scroll.
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(LibraryViewRegistry.modules) { module in
                            HStack {
                                Toggle(isOn: shown(module.id)) {
                                    Label(module.name, systemImage: module.systemImage)
                                }
                                .toggleStyle(.checkbox)
                                Spacer()
                                Text(module.id)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 5)
                            if module.id != LibraryViewRegistry.modules.last?.id {
                                Divider()
                            }
                        }
                    }
                }
                .frame(height: 145)
            } header: {
                Text("Installed Views")
            } footer: {
                Text("Checked views appear in the sidebar's Views section; unchecking hides a view without uninstalling it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            shareSection
            if !importedModules.isEmpty {
                importedSection
            }
            Section {
                Button("Create Your Own…") { showsCreateGuide = true }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showsCreateGuide) { createGuide }
    }

    /// Checked means on the sidebar.
    private func shown(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !model.isViewHidden(id) },
            set: { model.setView(id, hidden: !$0) }
        )
    }

    /// The module-writing recipe, shown on request rather than crowding
    /// the settings pane.
    private var createGuide: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Create Your Own View")
                .font(.headline)
            Text("""
            1.  Write a SwiftUI view in one file. Read the library through the environment model: every opened EPUB stands in the document index as a structured document — its Visual-Meta metadata (title, authors, date, venue), headings, concepts, citations and references, and the body paragraphs with their stable ids — with backlinks for the typed links between books and the ready-made derivations in LibraryInsights over the same shelf. Navigate with the same calls every view uses: openInLibrary, open(doc, fragment:), openTranspointing.
            2.  At the bottom of the file, declare a LibraryViewModule: an id, a sidebar name, an SF Symbol, and how to build its panes.
            3.  Add that module to LibraryViewRegistry.modules — one line. The sidebar entry, selection, and routing follow automatically.

            To share a view, send the file. To install one, drop it into the project and add its registry line. The full contract is documented in LibraryViewModule.swift.
            """)
            .font(.callout)
            HStack {
                Button("Copy Starter Module") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(Self.starterTemplate, forType: .string)
                }
                .help("Puts a compilable starter view module on the clipboard")
                Spacer()
                Button("Done") { showsCreateGuide = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    /// Sharing: a module leaves as a Swift file (for another user's Xcode
    /// project) or as a .origamiview archive (for another user's Origami
    /// Text), and either kind imports back here.
    @ViewBuilder private var shareSection: some View {
        Section {
            Picker("For Xcode", selection: $xcodeExportID) {
                ForEach(LibraryViewRegistry.modules) { module in
                    Text(module.name).tag(module.id)
                }
            }
            Button("Export Swift File…") {
                export(id: xcodeExportID, asSwift: true)
            }
            Divider()
            Picker("For Reader", selection: $origamiExportID) {
                ForEach(LibraryViewRegistry.modules) { module in
                    Text(module.name).tag(module.id)
                }
            }
            Button("Export Origami View Module…") {
                export(id: origamiExportID, asSwift: false)
            }
            Divider()
            Button("Import Module…") { importModule() }
            if let shareNote {
                Text(shareNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Share")
        } footer: {
            Text("A Swift file goes into another user's Xcode project (plus one registry line). A .origamiview file imports straight into Reader: a module this build already contains becomes shareable from here; a new one is kept ready for its pass through Xcode.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Modules brought in with Import: running if this build contains
    /// their code, otherwise held with their source ready to export.
    private var importedSection: some View {
        Section("Imported Modules") {
            ForEach(importedModules) { archive in
                LabeledContent {
                    HStack(spacing: 10) {
                        Text(ModuleExchange.isActive(archive) ? "Active" : "Awaiting build")
                            .font(.caption)
                            .foregroundStyle(ModuleExchange.isActive(archive)
                                             ? AnyShapeStyle(.green) : AnyShapeStyle(.orange))
                        Button("Export Swift File…") {
                            ModuleExchange.exportSwiftFile(archive)
                        }
                        .controlSize(.small)
                        Button(role: .destructive) {
                            ModuleExchange.removeImported(archive)
                            importedModules = ModuleExchange.importedArchives()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .controlSize(.small)
                    }
                } label: {
                    Label(archive.name, systemImage: archive.systemImage)
                }
            }
        }
    }

    private func export(id: String, asSwift: Bool) {
        guard let module = LibraryViewRegistry.module(id: id) else { return }
        guard let archive = ModuleExchange.archive(for: module) else {
            shareNote = "No source is available for “\(module.name)” in this build — regenerate ModuleSources.json."
            return
        }
        shareNote = nil
        if asSwift {
            ModuleExchange.exportSwiftFile(archive)
        } else {
            ModuleExchange.exportOrigamiView(archive)
        }
    }

    private func importModule() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [ModuleExchange.origamiViewType, .swiftSource]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a .origamiview module or a Swift view-module file."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let archive = try ModuleExchange.importModule(at: url)
            importedModules = ModuleExchange.importedArchives()
            shareNote = ModuleExchange.isActive(archive)
                ? "“\(archive.name)” imported — its view is part of this build and running."
                : "“\(archive.name)” imported — a new module runs after its Swift file is added to the Xcode project (export it from the list below)."
        } catch {
            shareNote = error.localizedDescription
        }
    }

    private static let starterTemplate = """
    import SwiftUI

    /// My View: <what it shows, and the cognitive job it does>.
    struct MyCommunityView: View {
        @Environment(AppModel.self) private var model

        var body: some View {
            List {
                ForEach(model.index.timeline) { entry in
                    Button {
                        model.openInLibrary(entry.doc)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.doc.title)
                            Text(entry.doc.author)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    extension MyCommunityView {
        /// Install by adding `MyCommunityView.module` to
        /// LibraryViewRegistry.modules.
        @MainActor static let module = LibraryViewModule(
            id: "my-view",
            name: "My View",
            systemImage: "sparkles",
            makeContent: { AnyView(MyCommunityView()) }
        )
    }
    """
}

/// The documents that define the project — the format specification and
/// the account of what has been built — bundled with the app and opened
/// from here. This is the open-source doorway: everything needed to
/// build a compatible app, in two Markdown files.
private struct OpenSourceSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                LabeledContent("The Origami Document Format") {
                    Button("Open") {
                        model.openBundledSpec(resource: "ORIGAMI-DOCUMENT-FORMAT",
                                              title: "The Origami Document Format")
                    }
                }
                LabeledContent("Reader — What We Have Built") {
                    Button("Open") {
                        model.openBundledSpec(resource: "ORIGAMI-TEXT-OVERVIEW",
                                              title: "Reader — What We Have Built")
                    }
                }
            } footer: {
                Text("The complete .origamitext specification, self-contained, and the account of what Reader does and why. Both open right here, converted to Origami EPUBs on your shelf — the app reading its own story. Together they should be enough for your own AI, in a coding environment such as Xcode, to produce an app such as this — apart from the community's views, which travel as modules.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("The Origami EPUB Profile 1.0") {
                    HStack {
                        Button("Open") {
                            model.openBundledSpec(resource: "ORIGAMI-EPUB-PROFILE-1.0",
                                                  title: "The Origami EPUB Profile 1.0")
                        }
                        Button("Copy as Prompt") {
                            copyPrompt(Self.profilePrompt, resource: "ORIGAMI-EPUB-PROFILE-1.0")
                        }
                    }
                }
                LabeledContent("Building a Reader") {
                    HStack {
                        Button("Open") {
                            model.openBundledSpec(resource: "WEB-READER-BRIEF",
                                                  title: "Building an Origami Text Reader")
                        }
                        Button("Copy as Prompt") {
                            copyPrompt(Self.readerPrompt, resource: "WEB-READER-BRIEF")
                        }
                    }
                }
                LabeledContent("Source") {
                    Link("github.com/frodehegland/OrigamiText",
                         destination: URL(string: "https://github.com/frodehegland/OrigamiText")!)
                }
                LabeledContent("Rebuild Guide") {
                    Link("The whole app, described for your AI",
                         destination: URL(string: "https://github.com/frodehegland/OrigamiText/tree/main/rebuild")!)
                }
            } header: {
                Text("Prompts for Your AI")
            } footer: {
                Text("The EPUB profile says what an Origami EPUB is — its records, its colophon, its links — and the brief says how a reader of them behaves. Copy as Prompt puts the whole document on the clipboard with a short instruction in front, ready to paste into your own AI to understand the format or to build a reader of your own. Source holds the full code of this app and the format's documents; the Rebuild Guide describes the whole app, chapter by chapter, closely enough for your AI to build it again on any platform. Open Source, MIT License.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private static let profilePrompt = """
        Below is the Origami EPUB Profile 1.0, the complete specification of \
        the Origami Text variant of EPUB 3. Read it, then help me understand, \
        read or write documents in this format. When I ask for code, follow the \
        specification's MUST and SHOULD rules exactly, and say where you are \
        unsure rather than guess.
        """

    private static let readerPrompt = """
        Below is a build brief for a reader of Origami Text EPUBs. Using it \
        (and the Origami EPUB Profile 1.0 for the format itself), help me build \
        a reader app for the platform I name. Start with the library list and \
        the reading view, then citations and the Map.
        """

    /// The bundled document with a short instruction in front, on the
    /// clipboard — ready to paste into any AI.
    private func copyPrompt(_ instruction: String, resource: String) {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            NSSound.beep()
            model.showNote("The bundled document \(resource).md was not found.")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(instruction + "\n\n---\n\n" + text, forType: .string)
        model.showNote("Copied — paste it into your AI")
    }
}

/// Where cited material lives outside the community folder.
private struct LibrarySettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                LabeledContent("Community Folder") {
                    Text(model.index.folderURL?.path ?? "Not set")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button("Choose Community Folder…") { model.chooseFolder() }
                    Button("Rescan for EPUBs") { model.scanCommunityFolderForEPUBs() }
                        .disabled(model.index.folderURL == nil)
                }
            } footer: {
                Text("The shared folder your community publishes EPUBs into — typically an iCloud folder. EPUBs found here appear under Papers (unread ones in bold). New exports and iCloud downloads are picked up automatically; use Rescan if one has not appeared yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("PDF Library Folder") {
                    Text(model.readerLibraryURL?.path ?? "Not set")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                }
                Button("Choose PDF Library Folder…") { model.chooseReaderLibrary() }
            } footer: {
                Text("Citations to PDFs resolve against your PDF library folder, so a cited PDF does not need to be in the community folder. Clicking such a citation opens the PDF here, in a reading window of its own.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // Where Have I Read This? looks — the phrase finder that
            // answers from any app through the Services menu.
            Section {
                Toggle("Search my documents and EPUBs", isOn: Binding(
                    get: { ReadingSearchSettings.searchesLibrary },
                    set: { ReadingSearchSettings.searchesLibrary = $0 }))
                Toggle("Search the PDFs in my PDF library folder", isOn: Binding(
                    get: { ReadingSearchSettings.searchesPDFs },
                    set: { ReadingSearchSettings.searchesPDFs = $0 }))
                .disabled(model.readerLibraryURL == nil)
            } header: {
                Text("Where Have I Read This?")
            } footer: {
                Text(model.readerLibraryURL == nil
                     ? "Select a phrase in any app and choose Where Have I Read This? from its Services menu (or ⌥⌘F here) to find where you read it. Name a PDF library folder above and your PDFs can be searched as well."
                     : "Select a phrase in any app and choose Where Have I Read This? from its Services menu (or ⌥⌘F here). Your documents and shelf EPUBs are searched from the index; your PDFs are read from the folder above, which takes a moment longer. A PDF answer opens here at the page it names.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Interatlas Links") {
                    Text(model.interatlasAppPath.map {
                        ($0 as NSString).lastPathComponent
                    } ?? "Not set — links open in the browser")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button("Choose App…") { chooseInteratlasApp() }
                    Button("Use Browser") { model.interatlasAppPath = nil }
                        .disabled(model.interatlasAppPath == nil)
                }
                LabeledContent("Liquid View Links") {
                    Text(model.liquidAppPath.map {
                        ($0 as NSString).lastPathComponent
                    } ?? "Not set — links open in the browser")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button("Choose App…") { chooseLiquidApp() }
                    Button("Use Browser") { model.liquidAppPath = nil }
                        .disabled(model.liquidAppPath == nil)
                }
            } footer: {
                Text("Which apps receive scene links — Open Source on a citable figure hands over the URL that recreates the very scene (layers, camera, zoom, all of it). Until Interatlas and Liquid register their link domains, choosing the app here routes around the browser.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                if model.referenceDatasetSummaries.isEmpty {
                    Text("No reference datasets imported.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.referenceDatasetSummaries) { dataset in
                    ReferenceDatasetSettingsRow(dataset: dataset)
                }
                Button("Import Reference Dataset…") { model.importReferenceDatasetPanel() }
                    .onAppear { model.refreshReferenceDatasets() }
            } header: {
                Text("Reference Datasets")
            } footer: {
                Text("An imported bibliography (such as Mark Anderson's ACM Hypertext dataset) enriches citation cards with abstracts, keywords, citation counts and links whenever a cited work resolves to one of its records. Datasets are stored with this Mac's library; import them per device.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            #if DEBUG
            // A developer's scaffolding: writes fictional letters into the
            // shared folder, so it never ships.
            Section {
                HStack {
                    Button("Create Sample Community") { model.createSampleCommunity() }
                        .disabled(model.index.folderURL == nil)
                    Button("Remove Sample Community") { model.removeSampleCommunity() }
                        .disabled(model.index.folderURL == nil)
                }
            } header: {
                Text("Testing")
            } footer: {
                Text("Writes a small fictional community into the community folder — five authors in dialogue: letters, a response addressed to you, a disagreement, a superseding revision, a transcript, an extract lifted on a speaker's behalf, an RFC for your attention, and an AI-produced summary. Every file name begins with “sample--”; Remove deletes exactly those files and nothing else.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            #endif
        }
        .formStyle(.grouped)
    }

    private func chooseInteratlasApp() {
        if let path = chooseLinkApp(message: "Choose the app that opens Interatlas links.") {
            model.interatlasAppPath = path
        }
    }

    private func chooseLiquidApp() {
        if let path = chooseLinkApp(message: "Choose the app that opens Liquid view links (Author, or Liquid).") {
            model.liquidAppPath = path
        }
    }

    /// One app-picker for every link kind; only the words differ.
    private func chooseLinkApp(message: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = message
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}

/// One imported reference dataset in Settings ▸ Library: the toggle and
/// counts on the row, provenance and the editable record-page URL
/// template behind the disclosure.
private struct ReferenceDatasetSettingsRow: View {
    @Environment(AppModel.self) private var model
    let dataset: ReferenceDatasetSummary

    @State private var name = ""
    @State private var template = ""
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            TextField("Name", text: $name)
                .onSubmit { model.renameReferenceDataset(dataset.id, to: name) }
            LabeledContent("Imported",
                           value: dataset.importedAt.formatted(date: .abbreviated, time: .omitted))
            LabeledContent("Records",
                           value: "\(dataset.recordCount.formatted()) (\(dataset.recordsWithDOI.formatted()) with DOI)")
            LabeledContent("Citation links", value: dataset.edgeCount.formatted())
            TextField("Record page URL template", text: $template,
                      prompt: Text("https://…?selectedPaper={id}"))
                .onSubmit { model.setReferenceDatasetURLTemplate(dataset.id, to: template) }
                .help("{id} is replaced with the record's identifier; the page name changes with each dataset release.")
            Text(dataset.attribution)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            HStack {
                if let home = dataset.homeURL {
                    Link("Dataset home", destination: home)
                        .font(.caption)
                }
                Spacer()
                Button("Remove", role: .destructive) {
                    model.removeReferenceDataset(dataset.id)
                }
            }
        } label: {
            Toggle(isOn: Binding(
                get: { dataset.isEnabled },
                set: { model.setReferenceDatasetEnabled(dataset.id, $0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(dataset.name) \u{00B7} \(dataset.versionLabel)")
                    Text("\(dataset.recordCount.formatted()) records \u{00B7} \(dataset.licence)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear {
            name = dataset.name
            template = dataset.recordURLTemplate ?? ""
        }
    }
}

private struct EditorSettingsView: View {
    @AppStorage(AppSettings.hideHeadingMarkersKey) private var hideHeadingMarkers = true
    @AppStorage(AppSettings.fullScreenContentWidthKey) private var fullScreenContentWidth = 760.0
    @AppStorage(AppSettings.verifyCrossrefKey) private var verifyCrossref = true

    var body: some View {
        Form {
            Section {
                Toggle("Hide # heading markers while editing", isOn: $hideHeadingMarkers)
            } footer: {
                Text("Heading lines keep their #, ##, or ### in the saved document; this only hides the markers in the editor. When shown, markers appear dimmed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Verify references with Crossref", isOn: $verifyCrossref)
            } header: {
                Text("Reference verification")
            } footer: {
                Text("Preflight checks each reference before export against these services and shows what they return so you can correct titles, authors, years, and DOIs. Crossref is a free scholarly metadata service (api.crossref.org); queries send only the reference's title and authors.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Slider(value: $fullScreenContentWidth, in: 480...1200, step: 20) {
                    Text("Full screen text width")
                }
                LabeledContent("Width", value: "\(Int(fullScreenContentWidth)) points")
            } footer: {
                Text("How wide the text runs in full screen. Narrower text means wider margins.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
// MARK: - Hypermedia settings

/// Hypermedia: the spaces the reader follows on the Hypermedia protocol
/// (each becomes a list of its documents in the sidebar), the account
/// they speak as there, and the Hypothesis annotation network.
private struct HypermediaSettingsView: View {

    @Environment(AppModel.self) private var model

    // Follow-a-space form state.
    @State private var newDomain   = ""
    @State private var isAdding    = false
    @State private var addError: String? = nil

    // Account state.
    @State private var showCreateAccount = false
    @State private var showSignIn = false
    @State private var isPublishingProfile = false
    @State private var profileNote: String? = nil

    // Transient sign-in form state (Hypothesis).
    @State private var hypothesisToken      = ""
    @State private var isConnectingHypothesis = false

    /// Hypothesis waits offstage until its integration resumes.
    private static let showsHypothesis = false

    private var session: HypermediaSession { .shared }

    var body: some View {
        Form {
            Section {
                accountRows
                spaceRows
            } header: {
                Text("Hypermedia protocol")
            } footer: {
                Text("Spaces on the Hypermedia protocol publish their documents openly. Type a space's domain to follow it; it appears under Hypermedia in the sidebar, with every document it holds, ready to read. An account is a signing key kept in your Keychain and a profile with your name, published to every space you follow — it is what lets you comment.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Hypothesis stays built but off the pane for now — the
            // integration is paused (Phase 0, the DOI spike); flip this
            // when the work resumes.
            if Self.showsHypothesis {
                Section {
                    hypothesisProviderRows
                } header: {
                    Text("Hypothesis")
                } footer: {
                    Text("Hypothesis is an open annotation network. Sign in with a personal API token (hypothes.is/account/developer) to publish your annotations. Public annotations from others are visible without signing in.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if Self.showsHypothesis {
                Section {
                    Toggle("Show public Hypothesis annotations", isOn: Binding(
                        get: { session.hypothesisPublicEnabled },
                        set: { session.hypothesisPublicEnabled = $0 }))
                } header: {
                    Text("Hypothesis — Incoming")
                } footer: {
                    Text("Public annotations from other Hypothesis users appear in the reading margin alongside your own. No account required.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showCreateAccount) {
            CreateHypermediaAccountSheet()
        }
        .sheet(isPresented: $showSignIn) {
            SignInToHypermediaAccountSheet()
        }
        // NOTHING here reads the Keychain. This pane used to fetch the
        // key on appearing, to back-fill the address for an account
        // made before the address was kept in plain preferences — and
        // because macOS reopens the windows it found open, that ran at
        // launch and put the Keychain's password panel in front of a
        // reader who had asked for nothing. The address is fetched when
        // the reader asks to see or copy it, which is the only moment
        // that justifies the panel; `loadIdentity()` writes it down
        // then, so it is asked at most once ever.
    }

    // MARK: Account

    @ViewBuilder private var accountRows: some View {
        if model.hypermedia.hasAccount {
            LabeledContent("Account") {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(model.hypermedia.accountName)
                    if model.hypermedia.accountUID.isEmpty {
                        // An account made before the address was kept in
                        // preferences. The address lives in the key and
                        // the key lives in the Keychain, so it is asked
                        // for here, at the press — never on the way in.
                        Button("Show Address") { showAddress() }
                            .buttonStyle(.link)
                            .font(.caption)
                            .help("Read the account's address from its key in your Keychain")
                    } else {
                        Text(model.hypermedia.accountUID)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
            }
            HStack {
                Button(isPublishingProfile ? "Publishing\u{2026}" : "Publish Profile Again") {
                    isPublishingProfile = true
                    profileNote = nil
                    Task {
                        let failed = await model.hypermedia.publishProfile()
                        profileNote = failed.isEmpty
                            ? "Profile published to every followed space."
                            : "Could not reach: \(failed.joined(separator: ", "))."
                        isPublishingProfile = false
                    }
                }
                .disabled(isPublishingProfile)
                if isPublishingProfile { ProgressView().scaleEffect(0.7) }
            }
            if let note = profileNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // The way out. An account made here must be usable in Seed
            // and on another Mac, or it is trapped in this app — and the
            // key is the only thing that carries it.
            HStack {
                Menu("Copy Key") {
                    Button("Private Key (hex)") {
                        copyKey(what: "Private key") { HypermediaIdentity.hex($0.privateKey) }
                    }
                    Button("Private Key (base64)") {
                        copyKey(what: "Private key") { $0.privateKey.base64EncodedString() }
                    }
                    Divider()
                    Button("Signing Seed (hex)") {
                        copyKey(what: "Signing seed") { HypermediaIdentity.hex($0.seed) }
                    }
                    Button("Account Address") {
                        // Known already from preferences, or read from
                        // the key at this press — never before it.
                        if model.hypermedia.accountUID.isEmpty {
                            copyKey(what: "Account address") { $0.uid }
                        } else {
                            copyKey(model.hypermedia.accountUID, what: "Account address")
                        }
                    }
                }
                .fixedSize()
                .help("Copy this account's key, to sign in with it in Seed or on another Mac")
                Button("Sign Out", role: .destructive) {
                    model.hypermedia.signOut()
                }
                .help("Forget the key on this Mac. The account itself is untouched — the same key signs back in.")
            }
            Text("The private key IS the account: anyone holding it can speak as you. Copy it to sign in elsewhere, and keep it as you would a password.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            // Two doors, because an account is a key: make a new one, or
            // bring the one you already have.
            HStack {
                Button("Create an Account") { showCreateAccount = true }
                Button("Sign In to an Existing Account") { showSignIn = true }
            }
        }
    }

    /// The address of an account whose address was never written down:
    /// read from its key, at the reader's ask. `loadIdentity()` records
    /// it, so the Keychain is asked this once and never again.
    private func showAddress() {
        if let identity = model.hypermedia.loadIdentity() {
            profileNote = "Account address: \(identity.uid)"
        } else {
            profileNote = "The signing key could not be read from your Keychain."
        }
    }

    /// A key onto the clipboard, and a word that it happened — a copy
    /// with no acknowledgement leaves the reader wondering.
    private func copyKey(_ value: String, what: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        profileNote = "\(what) copied to the clipboard."
    }

    /// The same, for the parts only the key itself can give: the key is
    /// fetched from the Keychain here, at the press, rather than being
    /// held ready from launch.
    private func copyKey(what: String, from form: (HypermediaIdentity) -> String) {
        guard let identity = model.hypermedia.loadIdentity() else {
            profileNote = "The signing key could not be read from your Keychain."
            return
        }
        copyKey(form(identity), what: what)
    }

    // MARK: Spaces

    @ViewBuilder private var spaceRows: some View {
        ForEach(model.hypermedia.spaces) { space in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(space.title)
                    Text(space.domain)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    model.hypermedia.remove(space)
                    if model.sidebarSelection == .hypermediaSpace(space.domain) {
                        model.sidebarSelection = .epubsTimeline
                    }
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Stop following \(space.title)")
            }
        }
        if let err = addError {
            Label(err, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
                .font(.caption)
        }
        HStack {
            TextField("Space domain", text: $newDomain, prompt: Text("hyper.media"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { addSpace() }
            Button(isAdding ? "Adding\u{2026}" : "Add") { addSpace() }
                .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty || isAdding)
            if isAdding { ProgressView().scaleEffect(0.7) }
        }
    }

    private func addSpace() {
        let domain = newDomain.trimmingCharacters(in: .whitespaces)
        guard !domain.isEmpty, !isAdding else { return }
        addError = nil
        isAdding = true
        Task {
            do {
                let space = try await model.hypermedia.add(domain: domain)
                newDomain = ""
                // The new space's list starts loading now, so the sidebar
                // badge and the list are ready when the user gets there.
                await model.hypermedia.loadIfNeeded(space)
            } catch {
                addError = error.localizedDescription
            }
            isAdding = false
        }
    }

    // MARK: Hypothesis

    @ViewBuilder private var hypothesisProviderRows: some View {
        switch session.hypothesisAuthState {
        case .signedOut, .failed:
            if case .failed(let msg) = session.hypothesisAuthState {
                Label(msg, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .font(.caption)
            }
            SecureField("Personal API token", text: $hypothesisToken,
                        prompt: Text("Paste token from hypothes.is/account/developer"))
                .textFieldStyle(.roundedBorder)
            Button(isConnectingHypothesis ? "Connecting…" : "Sign in to Hypothesis") {
                let token = hypothesisToken
                hypothesisToken = ""
                Task {
                    isConnectingHypothesis = true
                    await HypermediaSession.shared.connectHypothesis(token: token)
                    isConnectingHypothesis = false
                }
            }
            .disabled(hypothesisToken.isEmpty || isConnectingHypothesis)

        case .connecting:
            HStack(spacing: 8) {
                ProgressView().scaleEffect(0.7)
                Text("Connecting to Hypothesis…").foregroundStyle(.secondary)
            }

        case .signedIn(let user):
            LabeledContent("Signed in as") {
                Text(user).foregroundStyle(.secondary)
            }
            Button("Sign out") {
                HypermediaSession.shared.disconnectHypothesis()
            }
            .foregroundStyle(.red)
        }
    }
}

/// Create an Account: a name, and a signing key made on the spot. The
/// profile goes out to every followed space at once.
/// Signing in to an account that already exists elsewhere — the Seed app,
/// another Mac. The account is its key, so this takes the twelve-word
/// secret recovery phrase (or the raw signing key) and shows which
/// account it comes out as BEFORE saving anything: the app cannot be
/// certain, from the phrase alone, which of two standard derivations Seed
/// uses, and an account signed in wrongly would be a stranger wearing
/// your name. Confirm the address, then it is kept.
private struct SignInToHypermediaAccountSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var phrase = ""
    @State private var name = ""
    @State private var chosen: String?
    @State private var isSigningIn = false
    @State private var error: String?
    @State private var fileNote: String?

    private var candidates: [HypermediaSignIn.Candidate] {
        HypermediaSignIn.candidates(for: phrase)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sign In to an Existing Account")
                .font(.headline)
            Text("Your account IS a signing key, so signing in means giving Reader that key. Paste the private key Seed shows you — hex, base64 or base58, in whatever shape it comes — and the account it names appears below. A twelve-word recovery phrase works too.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("Private key", text: $phrase,
                      prompt: Text("the private key from Seed — or twelve words"),
                      axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .font(.system(.callout, design: .monospaced))
                .onChange(of: phrase) { chosen = nil; fileNote = nil }

            // Seed writes the key to a file; reading it here saves a
            // copy-and-paste of the one string that must not go astray.
            HStack(spacing: 8) {
                Button("Open Seed's Key File\u{2026}") { openKeyFile() }
                if let fileNote {
                    Text(fileNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            TextField("Name", text: $name, prompt: Text("The name spaces show beside your address"))
                .textFieldStyle(.roundedBorder)

            if !candidates.isEmpty {
                Divider()
                if candidates.count > 1 {
                    Text("Two standards would read this phrase differently. Choose the address that is yours — `seed key derive \"…\"` prints it, and so does your profile on the web.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(candidates) { candidate in
                    Button {
                        chosen = candidate.id
                    } label: {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: chosen == candidate.id
                                  ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(chosen == candidate.id
                                                 ? Color.accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.uid)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(candidates.count > 1
                                     ? "\(candidate.label) — \(candidate.detail)"
                                     : candidate.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else if !phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("That is not yet a key Reader can read, or twelve words.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isSigningIn)
                Button(isSigningIn ? "Signing In\u{2026}" : "Sign In") { signIn() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSigningIn || selected == nil)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            if name.isEmpty { name = model.authorIdentity.name }
        }
    }

    /// The candidate to sign in as: the chosen one, or the only one.
    private var selected: HypermediaSignIn.Candidate? {
        if let chosen { return candidates.first { $0.id == chosen } }
        return candidates.count == 1 ? candidates.first : nil
    }

    /// The key out of a file Seed wrote. What is found lands in the field
    /// above, so the reader sees the key and its account exactly as if it
    /// had been pasted — nothing is signed in behind their back.
    private func openKeyFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose the key file Seed wrote — its JSON export, or any file holding the key."
        panel.prompt = "Open"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        error = nil
        guard let data = try? Data(contentsOf: url) else {
            fileNote = nil
            error = "That file could not be read."
            return
        }
        guard let found = HypermediaSignIn.keyText(inFile: data) else {
            fileNote = nil
            error = "No key could be found in \(url.lastPathComponent)."
            return
        }
        phrase = found.text
        chosen = nil
        fileNote = found.how
    }

    private func signIn() {
        guard let selected, !isSigningIn else { return }
        isSigningIn = true
        error = nil
        Task {
            do {
                try await model.hypermedia.signIn(seed: selected.seed, name: name)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            isSigningIn = false
        }
    }
}

private struct CreateHypermediaAccountSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var isCreating = false
    @State private var error: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Create an Account")
                .font(.headline)
            Text("Your account is a signing key, kept in your Keychain, and a profile carrying the name below. The profile is published to every space you follow, so people there know who is speaking.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Username", text: $name, prompt: Text("Your name"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { create() }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .font(.caption)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isCreating)
                Button(isCreating ? "Creating\u{2026}" : "Create") { create() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            if name.isEmpty { name = model.authorIdentity.name }
        }
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !isCreating else { return }
        isCreating = true
        error = nil
        Task {
            do {
                try await model.hypermedia.createAccount(name: trimmed)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            isCreating = false
        }
    }
}


/// Signing in to an existing Hypermedia account. The empty state: the
/// phrase field, the name, and nothing claimed until words are typed —
/// the account address appears only when there is one to show.
#Preview("Sign in to a Hypermedia account") {
    SignInToHypermediaAccountSheet()
        .environment(AppModel())
}

/// Where AI text goes, said truthfully: a model on this Mac (Apple's, or
/// one served on localhost) keeps it here; any other server receives it.
enum AIPrivacy {
    @MainActor static var statement: String {
        guard let (endpoint, _) = OrigamiLLM.shared.selectedEndpointModel() else {
            return "Runs on this Mac only \u{2014} no text leaves it."
        }
        let base = endpoint.base.lowercased()
        if base.contains("localhost") || base.contains("127.0.0.1") || base.contains("[::1]") {
            return "Runs on this Mac only \u{2014} no text leaves it."
        }
        return "Text is sent to \(endpoint.hostLabel) to be answered."
    }
}

// MARK: - Settings ▸ Tags (2 Nov 2026)

/// The room's categories, edited here and inherited by Vision Pro through
/// the community folder (`origami-tags.json`): each a name, a colour, the
/// words that mark a paper as belonging to it, and on or off. How many of
/// the library's papers each reaches is shown beside it, so a word list
/// can be tuned by eye. Saved as it is changed.
struct TagsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var tags: [OrigamiTags.Tag] = []
    @State private var counts: [String: Int] = [:]
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                ForEach($tags) { $tag in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            ColorPicker("", selection: colorBinding($tag), supportsOpacity: false)
                                .labelsHidden()
                            TextField("Name", text: $tag.name)
                                .font(.headline)
                            Text(counts[tag.id].map { "\($0) papers" } ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 80, alignment: .trailing)
                            Toggle("", isOn: $tag.isOn).labelsHidden()
                            Button {
                                tags.removeAll { $0.id == tag.id }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Remove this category")
                        }
                        TextField("Words, comma separated", text: wordsBinding($tag), axis: .vertical)
                            .font(.caption)
                            .lineLimit(1...4)
                    }
                    .padding(.vertical, 4)
                }
                HStack {
                    Button("Add Category") {
                        tags.append(OrigamiTags.Tag(id: UUID().uuidString, name: "New Category",
                                                    color: "#8899AA", words: []))
                    }
                    Spacer()
                    Button("Reset to The Future of Text\u{2019}s Eight") {
                        tags = OrigamiTags.defaults.tags
                    }
                }
            } header: {
                Text("Categories")
            } footer: {
                Text("Each category marks the papers whose keywords, title or abstract carry one of its words — whole words, any case. On Vision Pro every card shows a small rectangle in the colour of each category it belongs to. Kept in the community folder, so the headset inherits these as set here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task {
            guard !loaded else { return }
            tags = (model.index.folderURL.flatMap { OrigamiTags.read(from: $0) } ?? .defaults).tags
            loaded = true
            recount()
        }
        .onChange(of: tags) {
            guard loaded else { return }
            if let community = model.index.folderURL {
                OrigamiTags.write(OrigamiTags(modified: .now, tags: tags), to: community)
            }
            recount()
        }
    }

    private func colorBinding(_ tag: Binding<OrigamiTags.Tag>) -> Binding<Color> {
        Binding(
            get: {
                let (r, g, b) = tag.wrappedValue.rgb
                return Color(red: r, green: g, blue: b)
            },
            set: { color in
                guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
                tag.wrappedValue.color = String(format: "#%02X%02X%02X",
                                                Int(round(ns.redComponent * 255)),
                                                Int(round(ns.greenComponent * 255)),
                                                Int(round(ns.blueComponent * 255)))
            })
    }

    private func wordsBinding(_ tag: Binding<OrigamiTags.Tag>) -> Binding<String> {
        Binding(
            get: { tag.wrappedValue.words.joined(separator: ", ") },
            set: { text in
                tag.wrappedValue.words = text.split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            })
    }

    /// How many of the library's papers — every bound volume's articles,
    /// and every book read whole — each category reaches.
    private func recount() {
        let file = OrigamiTags(modified: .now, tags: tags)
        var papers: [(keywords: [String], title: String, abstract: String)] = []
        for record in model.epubRecords {
            if let bound = model.boundVolume(for: record) {
                for article in bound.articles where article.role == .work {
                    papers.append((article.keywords, article.title, article.abstract ?? ""))
                }
            } else if let doc = model.index.byID[record.id]?.doc {
                papers.append((doc.keywords, record.title, doc.abstract ?? ""))
            }
        }
        Task.detached(priority: .utility) {
            var tally: [String: Int] = [:]
            for paper in papers {
                for tag in file.matching(keywords: paper.keywords, title: paper.title, abstract: paper.abstract) {
                    tally[tag.id, default: 0] += 1
                }
            }
            await MainActor.run { counts = tally }
        }
    }
}
