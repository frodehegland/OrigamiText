import SwiftUI

/// Decoded figure images by asset id — the base64 becomes an NSImage
/// once per asset, not once per render pass (a figure's body and its
/// sizing both ask). NSCache empties itself under memory pressure.
private let figureImageCache = NSCache<NSString, NSImage>()

func decodedImage(for asset: LiquidDoc.Asset) -> NSImage? {
    if let hit = figureImageCache.object(forKey: asset.id as NSString) { return hit }
    guard let data = asset.data, let image = NSImage(data: data) else { return nil }
    figureImageCache.setObject(image, forKey: asset.id as NSString)
    return image
}
import AppKit
import QuickLookUI
import UniformTypeIdentifiers
import WebKit

// Ported from Knowledge Space's OrigamiReadingView.swift (itself from
// Augmented Library) — the book reader: an Origami document read
// natively in the reader's chosen view style with the reading menu on
// every paragraph, W3C highlights and comments in sidecars, the
// glossary's four displays, progressive folding, flow reading, and the
// on-device reading functions. Keep the shared parts synced; a fix here
// should be carried back.
//
// Origami Text adaptations, each marked "OT:" where it lands:
//  - AppState → AppModel; annotations live in the EPUBs/Annotations
//    sidecars the WebView reader shares.
//  - The mode words gain Faithful (the WebView rendering, this app's
//    own) plus Outline and Transcript — every reading mode, one foot.
//  - No LaTeX profile, no excerpt handling, no external source
//    resolvers: a citation always shows its card.

/// How the book is presented: faithfully (the EPUB's own HTML in the
/// WebView) or natively in one of the reading styles. Stored under
/// "readerMode", the foot's words.
enum EPUBReaderMode: String, CaseIterable, Identifiable {
    case faithful, scroll, horizontal, focus, outline, transcript

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .faithful: "Scroll"
        case .scroll: "Full Width"
        case .horizontal: "Spread"
        case .focus: "Focus"
        case .outline: "Outline"
        case .transcript: "Transcript"
        }
    }

    var help: String {
        switch self {
        case .faithful: "The book's own pages, exactly as published"
        case .scroll: "The full window width — no column margins"
        case .horizontal: "Pages side by side — two, or more when the window is wide"
        case .focus: "One section alone, to settle into — arrows move through"
        case .outline: "Sections fold under their headings"
        case .transcript: "Turns grouped by who is speaking"
        }
    }
}

/// The fold-into-outline verbs and the type-setting verbs a reading
/// offers the View menu while it is front.
struct OutlineFoldActions {
    let folded: Bool
    let fold: () -> Void
    let unfold: () -> Void
}

struct ReadingTypographyActions {
    let bigger: () -> Void
    let smaller: () -> Void
    let looser: () -> Void
    let tighter: () -> Void
}

extension FocusedValues {
    @Entry var outlineFold: OutlineFoldActions?
    @Entry var readingTypography: ReadingTypographyActions?
}

/// The View-menu verbs a front reading answers: ⌘− folds into the
/// outline, ⌘+ opens the reading whole; ⇧⌘± sizes the type, ⌥⌘± sets
/// the leading. Disabled while nothing readable is front.
struct ReadingCommands: Commands {
    let model: AppModel
    @AppStorage("textColoringMode") private var coloringModeRaw = TextColoringMode.off.rawValue
    @AppStorage("paragraphNumbers") private var paragraphNumbers = false
    @FocusedValue(\.outlineFold) private var outlineFold
    @FocusedValue(\.readingTypography) private var typography
    /// A PDF window in front (10 Dec 2026): ⌘F, ⌘= and ⌘− are its Search
    /// and zoom, as they were in Reader — one item per key in the menu bar.
    @FocusedValue(\.pdfReaderActions) private var pdfActions
    @FocusedValue(\.pdfReaderProxy) private var pdfProxy

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Divider()
            // The ways of seeing the words, as in Knowledge Space: Flow
            // breaks the body into reading lines at sentence and clause
            // marks; the colour views paint by grammar (parts of speech)
            // or meaning (the people, places, and organizations named).
            Toggle("Flow", isOn: Binding(
                get: { model.flowReading },
                set: { model.flowReading = $0 }))
                .keyboardShortcut("f", modifiers: [.command, .shift])
            // Reference mode: every paragraph numbered in the margin, a
            // number anyone can cite; a click copies its link.
            Toggle("Paragraph Numbers", isOn: $paragraphNumbers)
            Divider()
            // ⌘F: the Find field at the foot of the list, which searches
            // every book's title, authors and text; in the open book when
            // the list is hidden. The book's own find is a menu item, and
            // ⌘G opens its bar when closed.
            Button("Find") {
                if let pdfActions {
                    pdfActions.toggle(.search)
                } else {
                    model.findCommand()
                }
            }
                .keyboardShortcut("f", modifiers: .command)
            Button("Find in Book") { model.readerFindShow += 1 }
                .disabled(model.openEPUB == nil)
            // A PDF in front finds the selected words again, else the
            // Search panel's last term.
            Button("Find Next") {
                if let pdfProxy {
                    pdfProxy.find(pdfProxy.selectedText ?? pdfProxy.lastSearchTerm)
                } else {
                    model.readerFindNext += 1
                }
            }
                .keyboardShortcut("g", modifiers: .command)
                .disabled(model.openEPUB == nil && pdfProxy == nil)
            Button("Find Previous") {
                if let pdfProxy {
                    pdfProxy.findPrevious(pdfProxy.selectedText ?? pdfProxy.lastSearchTerm)
                } else {
                    model.readerFindPrevious += 1
                }
            }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(model.openEPUB == nil && pdfProxy == nil)
            Divider()
            // ⌘− means the Overview wherever the book stands — the open
            // book folds to it from any mode; only a reading with no
            // book behind it (drafts) keeps the progressive fold.
            Button(pdfProxy != nil ? "Zoom Out" : "Fold") {
                if let pdfProxy {
                    pdfProxy.zoomOut()
                } else if !model.foldOpenReadingIntoOverview() {
                    outlineFold?.fold()
                }
            }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(pdfProxy == nil && outlineFold == nil && model.openEPUB == nil)
            Button(pdfProxy != nil ? "Zoom In" : "Unfold") {
                if let pdfProxy {
                    pdfProxy.zoomIn()
                } else {
                    outlineFold?.unfold()
                }
            }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(pdfProxy == nil && (outlineFold == nil || outlineFold?.folded != true))
            Divider()
            Button("Bigger Text") { typography?.bigger() }
                .keyboardShortcut("+", modifiers: [.command, .shift])
                .disabled(typography == nil)
            Button("Smaller Text") { typography?.smaller() }
                .keyboardShortcut("-", modifiers: [.command, .shift])
                .disabled(typography == nil)
            Button("Looser Lines") { typography?.looser() }
                .keyboardShortcut("+", modifiers: [.command, .option])
                .disabled(typography == nil)
            Button("Tighter Lines") { typography?.tighter() }
                .keyboardShortcut("-", modifiers: [.command, .option])
                .disabled(typography == nil)
        }
    }
}

// MARK: - The reader

struct OrigamiReadingView: View {
    @Environment(AppModel.self) private var model   // OT: was AppState
    /// Lift opens the document annotation in its own window.
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let doc: LiquidDoc

    /// Find in the book: the screen's ⌘F bar feeds these; each stamp
    /// steps to the next (or previous) paragraph carrying the words,
    /// every occurrence reading highlighted while the bar is up.
    var findText: String = ""
    var findStamp: Int = 0
    var findForward: Bool = true
    @State private var findCurrentID: String?
    /// The paragraph a followed link just landed on, washed yellow for a
    /// moment — the WebView reader's flash, natively (3 Dec 2026).
    @State private var arrivedID: String?

    /// Author's foot modes — Scroll is the article flow; Horizontal is
    /// pages side by side, two at least, a page more for every 460
    /// points the window offers.
    @AppStorage("readerMode") private var readerModeRaw = EPUBReaderMode.faithful.rawValue

    /// Whether this book explicitly is a transcript — its paragraphs
    /// carry speakers (or its metadata says so). Only then does the
    /// foot offer the Transcript mode.
    private var isTranscript: Bool {
        doc.documentType == LiquidDoc.DocumentType.transcript.rawValue
            || (doc.body ?? []).contains { $0.speaker != nil }
    }

    private var availableModes: [EPUBReaderMode] {
        // Full Width is nested inside Default via the Default group, not
        // a standalone mode word.
        var modes: [EPUBReaderMode] = [.faithful, .horizontal]
        if isTranscript { modes.append(.transcript) }
        return modes
    }

    private var readerMode: EPUBReaderMode {
        let mode = EPUBReaderMode(rawValue: readerModeRaw) ?? .faithful
        // A transcript mode left over from a transcript book reads as
        // the default flow; a persisted Outline mode does too.
        if mode == .transcript, !isTranscript { return .faithful }
        if mode == .outline { return .faithful }
        return mode
    }

    /// Read so the reading redraws when Linked Abstract is switched.
    @AppStorage(AbstractLinks.defaultsKey) private var abstractLinksOn = false
    @AppStorage("origamiCitationStyle") private var citationsRaw =
        OrigamiCitationStyle.authorDate.rawValue
    /// The note marks' style — declared so a Settings change repaints
    /// the open reading (rendering reads ReaderNoteStyle.current).
    @AppStorage(ReaderNoteStyle.defaultsKey) private var noteStyleRaw =
        ReaderNoteStyle.superscript.rawValue
    @AppStorage("origamiContextActions") private var actionsRaw =
        OrigamiContextAction.encodeList(OrigamiContextAction.defaultActions)
    @AppStorage("readingAIPrompts") private var aiPromptsRaw =
        AIPromptPreset.encodeList(AIPromptPreset.defaultPresets)
    /// The reader's chosen faces — the same Settings ▸ Reading ▸ Fonts
    /// choice the faithful view and every other view honours.
    @AppStorage(AppSettings.readerBodyFontKey)
    private var bodyFontName = ReaderStyle.defaultBodyFont
    @AppStorage(AppSettings.readerHeadingFontKey)
    private var headingFontName = ReaderStyle.defaultHeadingFont
    /// Points added to (or taken from) every reading size — ⌘⇧+ and
    /// ⌘⇧−. One value for all windows, kept until changed.
    @AppStorage("readingFontDelta") private var fontDelta = 3.0
    /// Extra points between lines — ⌥⌘+ and ⌥⌘−. Shared and kept the
    /// same way.
    @AppStorage("readingLineSpacing") private var lineSpacing = 3.0
    @AppStorage("stretchtextDisplay") private var stretchDisplayRaw =
        StretchtextDisplay.callout.rawValue
    @AppStorage("glossaryDisplay") private var glossaryDisplayRaw =
        GlossaryDisplay.hidden.rawValue
    @AppStorage("markedTextStyle") private var markedStyleRaw = MarkedTextStyle.orange.rawValue
    /// Engelbart's grammar-of-the-view: colour code words by part of
    /// speech or named entity.
    @AppStorage("textColoringMode") private var coloringModeRaw = TextColoringMode.off.rawValue
    @AppStorage("textColorRules") private var colorRulesRaw =
        TextColorRule.encodeList(TextColorRule.defaultRules)
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppSettings.readerThemeKey) private var themeRaw = ReaderTheme.highContrast.rawValue
    // Edited theme colours apply live: every override write bumps this.
    @AppStorage(ThemeColorOverrides.tickKey) private var themeEditTick = 0

    private var readerTheme: ReaderTheme {
        _ = themeEditTick
        return ReaderTheme(rawValue: themeRaw) ?? .highContrast
    }

    private var coloringMode: TextColoringMode {
        TextColoringMode(rawValue: coloringModeRaw) ?? .off
    }

    /// Author's full-screen measure: the text column as a percentage
    /// of the display's width, one value for the built-in display and
    /// one for an external.
    @AppStorage("fullScreenWidthInternal") private var fullScreenWidthInternal = 67.0
    @AppStorage("fullScreenWidthExternal") private var fullScreenWidthExternal = 45.0
    /// The windowed measure, Wider/Narrower in the Aa popover.
    @AppStorage("readingMeasure") private var windowedMeasure = 680.0
    @State private var windowState = ReaderWindowState()
    @State private var showTreeSheet = false

    /// The reading column's width: the chosen points in a window; in
    /// full screen, the chosen percentage of this display's width.
    private var measure: CGFloat {
        guard windowState.isFullScreen else { return CGFloat(windowedMeasure) }
        let percent = windowState.isBuiltInDisplay
            ? fullScreenWidthInternal : fullScreenWidthExternal
        return max(windowState.screenWidth * percent / 100, 300)
    }

    private var markedStyle: MarkedTextStyle {
        MarkedTextStyle(rawValue: Int(markedStyleRaw)) ?? .orange
    }

    /// The style marks are painted in here — none while the book's marks
    /// are hidden (published hidden and not shown, or hidden by the
    /// reader; profile §7.2).
    private var paintedMarkStyle: MarkedTextStyle? {
        guard let place = model.bookPlace(forDocID: doc.id),
              !ReaderMarks.shared.isShown(folder: place.folder, base: place.base) else { return markedStyle }
        return nil
    }

    /// Any stretchtext open puts the reader in stretch focus: the
    /// revealed text keeps its ink, everything else reads grey.
    private var stretchFocus: Bool { !openStretch.isEmpty }

    private var stretchDisplay: StretchtextDisplay {
        StretchtextDisplay(rawValue: stretchDisplayRaw) ?? .callout
    }

    private var glossaryDisplay: GlossaryDisplay {
        GlossaryDisplay(rawValue: glossaryDisplayRaw) ?? .hidden
    }

    @State private var focusIndex = 0
    @State private var collapsed: Set<String> = []
    @State private var openStretch: Set<String> = []
    /// Inline notes travelling as stretchtext: the ids whose [] is
    /// unfolded, the words bracketed in place.
    @State private var openInlineNotes: Set<String> = []
    @State private var annotationEditor: AnnotationEditTarget?
    @State private var marginNoteTarget: MarginNoteTarget?
    /// The page surface, for turning a menu click's window point into
    /// page coordinates — where a new Note stands.
    @State private var surfaceBox = MarginNoteSurfaceBox()
    /// Where each paragraph stands on the page — reported after layout,
    /// so page notes can anchor their placement to the nearest one.
    @State private var paragraphFrames: [String: CGRect] = [:]

    /// A page point as a placement: anchored to the nearest paragraph
    /// (by its top edge) with the offset from its top-left, so the note
    /// re-places itself across resizes and Macs. With no paragraphs
    /// laid out yet, the point stands absolute.
    private func placement(for point: CGPoint) -> WebAnnotation.Placement {
        let nearest = paragraphFrames.min {
            abs($0.value.midY - point.y) < abs($1.value.midY - point.y)
        }
        guard let nearest else {
            return WebAnnotation.Placement(near: nil, dx: point.x, dy: point.y)
        }
        return WebAnnotation.Placement(near: nearest.key,
                                       dx: point.x - nearest.value.minX,
                                       dy: point.y - nearest.value.minY)
    }

    /// Where a page note stands now: its placement resolved against the
    /// current layout, the anchor paragraph's drift followed; absolute
    /// when the anchor is gone; the pre-placement local position for
    /// notes from before placements travelled.
    /// - Parameter laidOut: the paragraphs on screen, where only some of
    ///   the document is — Horizontal shows a spread of columns, not the
    ///   whole reading. A note whose own paragraph is not in the spread
    ///   has no place on it, and the frame it last had belongs to a page
    ///   that has been turned; both mean the note stands aside until its
    ///   paragraph comes back. Nil means the whole document is laid out.
    private func slipPosition(for annotation: WebAnnotation,
                              laidOut: Set<String>? = nil) -> CGPoint? {
        if let placement = annotation.placement {
            if let near = placement.near {
                if let laidOut, !laidOut.contains(near) { return nil }
                guard let frame = paragraphFrames[near] else { return nil }
                return CGPoint(x: frame.minX + placement.dx,
                               y: frame.minY + placement.dy)
            }
            // A note anchored to nothing — placed when no paragraph had
            // been laid out yet. It has an absolute point on the
            // flowing page and no column to belong to, so it keeps to
            // the page it was placed on.
            return laidOut == nil ? CGPoint(x: placement.dx, y: placement.dy) : nil
        }
        return laidOut == nil
            ? model.marginNotePosition(forAnnotationID: annotation.id)
            : nil
    }

    /// Where a fresh slip first stands: in the gutter beside the
    /// paragraph its words were lifted from — top aligned with the
    /// paragraph's, clear of the column — anchored there so it follows
    /// the paragraph through every reading style. The old fixed spot
    /// when the paragraph's frame is not yet known.
    private func liftPlacement(for paragraphID: String, quote: String)
        -> WebAnnotation.Placement {
        guard let frame = paragraphFrames[paragraphID] else {
            return WebAnnotation.Placement(near: nil, dx: 160, dy: 300)
        }
        let noteSize = max((NSFont.preferredFont(forTextStyle: .body).pointSize
                            + CGFloat(fontDelta)) / 3, 8)
        let card = MarginNoteView.cardSize(for: quote, fontSize: noteSize)
        // The slip draws from its centre; dx and dy aim its left edge
        // just past the column's right, its top at the paragraph's.
        return WebAnnotation.Placement(near: paragraphID,
                                       dx: frame.width + 14 + card.width / 2,
                                       dy: card.height / 2)
    }
    @State private var conceptTarget: LiquidDoc.Concept?
    @State private var citationTarget: CitationTarget?
    /// A jump link to a figure shows the figure in place, as a
    /// citation shows its card.
    @State private var figureTarget: FigureTarget?
    @State private var modelSheetTarget: ModelSheetTarget?
    @State private var noteTarget: NoteTarget?
    @State private var showReferences = false
    /// The header pill's editor for the whole-document annotation.
    @State private var showsDocumentAnnotation = false
    /// The author's own map of the document (§10.3), in a sheet.
    @State private var showsAuthoredMap = false
    /// A layout clicked in the text (Author's Copy Layout, 2 Nov 2026):
    /// the view the Map opens in, by its map.views id.
    @State private var requestedMapViewID: String?
    /// Reference mode: paragraph numbers in the margin (View menu).
    @AppStorage("paragraphNumbers") private var showsParagraphNumbers = false
    /// Each body paragraph's number through the whole document.
    @State private var paragraphOrdinals: [String: Int] = [:]
    /// The document's equations (§7.7.1), in a sheet.
    @State private var showsEquations = false
    /// The book's details and accessibility, in a sheet.
    @State private var showsBookInfo = false
    /// A selection being viewed differently — Flow lines or an AI
    /// rewrite. While set, everything unselected reads grey and any
    /// click on the grey returns to normal.
    @State private var selectionMode: SelectionViewMode?
    /// The glossary definitions currently unfolded, by concept id
    /// (the Icon display's daggers).
    @State private var openGlossary: Set<String> = []
    /// How far the document is folded (⌘− folds, ⌘+ unfolds): 0 reads
    /// whole; 1 is headings, first sentences, and Marked lines; deeper
    /// levels are headings alone, then fewer ranks of them. Shared on
    /// the model, so the foot bar's Outline group drives it too.
    private var foldLevel: Int {
        get { model.readerFoldLevel }
        nonmutating set { model.readerFoldLevel = newValue }
    }
    /// Sections clicked open while folded, by heading id.
    @State private var expandedFold: Set<String> = []
    /// What the fold shows under its headings — nothing (the headings
    /// alone speak), the sections' Defined Concepts, or the people
    /// named. Author's alternate pinch targets.
    @AppStorage("readingFoldTarget") private var foldTargetRaw = FoldTarget.headings.rawValue
    /// The Tab glossary overview: text grey, terms Marked, definitions
    /// a click away. Tab again returns to normal reading.
    @State private var glossaryOverviewOn = false
    @State private var tabMonitor: Any?
    /// The moment's confirmation line at the window's foot.
    @State private var keepNotice: String?
    // The reading functions: the text expanded into meaning-paragraphs
    // (p), broken into flow lines (f), and each paragraph's key
    // sentence in the Key Statement colour (b — still the b key, which
    // readers' hands know, though the sentence no longer bolds).
    @State private var expandParagraphs = false
    @State private var showsFocusColorPicker = false
    @State private var showsFocusFlow = false
    /// The page bar's own palette — a separate flag, or the foot bar's
    /// palette button would present this popover too.
    @State private var showsPageColorPicker = false
    /// The ¶ popover: paragraph and flow options in one place.
    @State private var showsParagraphOptions = false
    @AppStorage("bionicReading") private var bionicReading = false
    @AppStorage("showsReadingRuler") private var showsReadingRuler = false
    @State private var mouseWindowY: CGFloat? = nil
    @State private var rulerMonitor: Any?
    // RSVP
    @AppStorage("rsvpWPM") private var rsvpWPM = 250.0
    @State private var showsRSVP = false
    @State private var rsvpWords: [String] = []
    @State private var rsvpWordIndex = 0
    @State private var rsvpPlaying = false
    // Sentence-at-a-time
    @State private var sentenceMode = false
    @State private var sentenceIndex = 0
    // Paragraph-at-a-time
    @State private var paragraphMode = false
    @State private var paragraphIndex = 0
    // Focus's own options, as Author's Focus has them (20 Nov 2026):
    // Paragraph, Sentence and Sentence Flow Fade (at most one on; none
    // on, nothing fades), and Clean and Step, each a toggle of its own.
    // All remembered across uses of Focus; all display only.
    @AppStorage("origamiFocusFade") private var focusFadeRaw = FocusFade.none.rawValue
    @AppStorage("origamiFocusClean") private var focusClean = false
    @AppStorage("origamiFocusStep") private var focusStep = false
    /// Clean and Step in Spread and Scroll (7 Dec 2026, Frode — Author's
    /// Write commands, on the foot bar's left): their own, apart from Focus's.
    @AppStorage(ReadingWriteCommands.cleanKey) private var readClean = false
    @AppStorage(ReadingWriteCommands.stepKey) private var readStep = false
    /// Focus ▸ Emphasis: the very ordinary words softer, each sentence's
    /// key words bold (FocusEmphasis.swift).
    @AppStorage("origamiFocusEmphasis") private var focusEmphasis = false
    /// Where a fade stands — the reader's stand-in for Author's caret: a
    /// click in the text, or ↑ ↓. Nil is the section's first paragraph.
    @State private var fadePoint: FadePoint?
    /// The room Focus's page has — what its pages are sized to.
    @State private var focusAreaSize: CGSize = .zero
    // Read Aloud
    @State private var readAloud = ReadAloudController()
    @AppStorage(AppSettings.readAloudRateKey) private var readAloudRate: Double = 1.0
    @AppStorage(AppSettings.readAloudVoiceIDKey) private var readAloudVoiceID = ""

    @State private var colourKeySentences = false
    /// The model's paragraph breaks, cached per paragraph id.
    @State private var paragraphSplits: [String: String] = [:]
    /// The model's key sentence per paragraph id, cached — empty where
    /// it chose none, so a paragraph is never asked twice.
    @State private var keySentences: [String: String] = [:]
    @State private var keyMonitor: Any?
    @AppStorage("flowBreakOnComma") private var flowBreakOnComma = true
    @AppStorage("flowDoubleBreakOnPeriod") private var flowDoubleBreakOnPeriod = false
    @State private var pinchMonitor: Any?
    @State private var pinchAccumulator: CGFloat = 0
    /// Two-finger page turns in Horizontal — the swipe's travel, one
    /// turn per gesture, and the reading area's live width (the page
    /// count follows it).
    @State private var swipeMonitor: Any?
    @State private var swipeAccumulatorX: CGFloat = 0
    @State private var swipeTurned = false
    @State private var horizontalViewWidth: CGFloat = 0
    /// The table of contents popover.
    @State private var showContents = false
    /// Where the next layout pass should land — a heading id from the
    /// contents, a fold toggle, or an arriving fragment.
    @State private var pendingScrollID: String?
    /// Reading-progress memory (the article flow): the scroll offset,
    /// saved a moment after every move and restored on return.
    @State private var scrollPosition = ScrollPosition()
    /// Where the flow stands and where its headings are, for the arrow
    /// keys — a reference, so scrolling never redraws the reading.
    @State private var scrollPlace = ScrollPlaceBox()
    @State private var progressSaveTask: Task<Void, Never>?

    enum FoldTarget: String, CaseIterable, Identifiable {
        case headings, concepts, names, citations
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .headings: "Headings"
            case .concepts: "Concepts"
            case .names: "Names"
            case .citations: "Citations"
            }
        }
    }


    private var foldTarget: FoldTarget {
        FoldTarget(rawValue: foldTargetRaw) ?? .headings
    }

    /// The paragraph's own sentence for a click with no selection: the
    /// clicked sentence's position in the rendered words, carried to
    /// the same position in the raw text (rendering resolves citations
    /// and marks, so the words can differ). A heading is its own
    /// sentence; an unplaceable click anchors to the first sentence —
    /// never to the whole paragraph.
    private func anchorSentence(for paragraph: LiquidDoc.Paragraph,
                                rendered clicked: String?) -> String? {
        let rawSentences = OrigamiReading.sentences(of: paragraph.text)
        guard paragraph.heading == nil else { return paragraph.text }
        guard let clicked else { return rawSentences.first }
        let renderedText = String(rendered(readingText(for: paragraph)).characters)
        let renderedSentences = OrigamiReading.sentences(of: renderedText)
        let wanted = clicked.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = renderedSentences.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines) == wanted
        }), rawSentences.indices.contains(index) {
            return rawSentences[index]
        }
        // The click's words as they stand, when the raw text carries
        // them verbatim; else the paragraph's opening sentence.
        if paragraph.text.range(of: wanted,
                                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil {
            return wanted
        }
        return rawSentences.first
    }

    /// A written annotation opened from its words, for the editor sheet.
    struct AnnotationEditTarget: Identifiable {
        let annotation: WebAnnotation
        let paragraphID: String
        var id: String { annotation.id }
    }

    /// The lifted quotes, floating over the whole reading — Scrolling,
    /// Full Width, Horizontal, and Focus alike. Positions are absolute
    /// within the reading's frame; a drag keeps the new spot in the
    /// annotation. Click opens the editor whose Delete puts it away.
    @ViewBuilder private var liftSlipsLayer: some View {
        let noteSize = max((NSFont.preferredFont(forTextStyle: .body).pointSize
                            + CGFloat(fontDelta)) / 3, 8)
        ForEach(model.marginNotes(for: doc).filter { $0.float != nil },
                id: \.id) { annotation in
            MarginNoteView(
                note: annotation,
                fontSize: noteSize,
                position: slipPosition(for: annotation) ?? CGPoint(x: 160, y: 300),
                onMove: { moved in
                    model.setNotePlacement(
                        WebAnnotation.Placement(near: nil, dx: moved.x, dy: moved.y),
                        for: annotation, in: doc)
                },
                onOpen: {
                    annotationEditor = AnnotationEditTarget(
                        annotation: annotation, paragraphID: "")
                })
                // Ctrl-click deletes the note: the annotation leaves the
                // sidecar, here and in the visionOS room, and does not
                // come back. "Put Away" sounded like a drawer it could
                // be fetched from again; the verb now says what happens.
                .contextMenu {
                    Button("Delete", role: .destructive) {
                        model.removeAnnotation(annotation, for: doc)
                    }
                }
        }
    }

    /// A margin note being written: where the ctrl-click fell, in the
    /// article's own coordinates.
    private struct MarginNoteTarget: Identifiable {
        let point: CGPoint
        var id: String { "\(point.x)×\(point.y)" }
    }

    /// The notes standing on the page, each at the spot it was written —
    /// free to sit anywhere, like little slips on the document. A click
    /// opens the whole note with Delete, Copy, and Save; click-and-hold
    /// drags one to a new spot, remembered on this Mac.
    /// - Parameter laidOut: which paragraphs are on screen, when only
    ///   some are — see `slipPosition(for:laidOut:)`. The scrolling page
    ///   lays out the whole reading and passes nothing.
    @ViewBuilder private func marginNotesLayer(laidOut: Set<String>? = nil) -> some View {
        let noteSize = max((NSFont.preferredFont(forTextStyle: .body).pointSize
                            + CGFloat(fontDelta)) / 3, 8)
        // The page's own notes, plus the comments that landed on a
        // heading — which stand here as slips rather than inking the
        // heading. A slip the reader has dragged carries its own
        // placement thereafter, like any other.
        let headingSlips = headingComments
        let placed = Dictionary(headingSlips.map { ($0.annotation.id, $0.paragraphID) },
                                uniquingKeysWith: { first, _ in first })
        let pageNotes = model.marginNotes(for: doc).filter { $0.float == nil }
        let standing = Set(pageNotes.map(\.id))
        let notes = pageNotes
            + headingSlips.map(\.annotation).filter { !standing.contains($0.id) }
        ForEach(notes, id: \.id) { annotation in
            let anchored = placed[annotation.id].flatMap { paragraphID in
                gutterPosition(besideParagraph: paragraphID,
                               text: annotation.body?.value ?? "")
            }
            if let position = slipPosition(for: annotation, laidOut: laidOut) ?? anchored {
                MarginNoteView(
                    note: annotation,
                    fontSize: noteSize,
                    position: position,
                    onMove: { moved in
                        // The move travels in the sidecar, anchored to
                        // the nearest paragraph at the new spot.
                        model.setNotePlacement(placement(for: moved),
                                               for: annotation, in: doc)
                    },
                    onOpen: {
                        annotationEditor = AnnotationEditTarget(
                            annotation: annotation, paragraphID: "")
                    })
            }
        }
    }

    private struct CitationTarget: Identifiable {
        let key: String
        var id: String { key }
    }

    private struct NoteTarget: Identifiable {
        let noteID: String
        var id: String { noteID }
    }

    private struct FigureTarget: Identifiable {
        let paragraphID: String
        var id: String { paragraphID }
    }

    /// A 3D figure opened for a proper look: the model, and what the
    /// document states about it.
    struct ModelSheetTarget: Identifiable {
        let figure: LiquidDoc.SpatialFigure
        var id: String { figure.modelID ?? figure.path }
    }

    private var citationStyle: OrigamiCitationStyle {
        OrigamiCitationStyle(rawValue: citationsRaw) ?? .authorDate
    }

    // MARK: - Theme

    private var themeText: Color? { readerTheme.textColor(for: colorScheme) }
    private var themeHeading: Color? { readerTheme.textColor(for: colorScheme) }
    private var themeDimmed: Color? { readerTheme.textColor(for: colorScheme).map { $0.opacity(0.55) } ?? Color.secondary }

    /// A paragraph's ink for the AppKit text view.
    private func inkColor(for paragraph: LiquidDoc.Paragraph) -> NSColor? {
        let color = paragraph.heading != nil ? themeHeading : themeText
        return color.map(NSColor.init)
    }

    /// A heading or paragraph rendered with the document's conventions —
    /// citations in the reader's style, then the inline markdown.
    private func rendered(_ text: String) -> AttributedString {
        OrigamiReading.inlineAttributed(text, in: doc, citations: citationStyle,
                                        markStyle: paintedMarkStyle, appearance: colorScheme)
    }

    /// Citations and links in the reading's own ink, never the system's
    /// blue. The AppKit paragraphs carry that rule in their run
    /// attributes (see SelectableParagraph); a plain SwiftUI `Text` —
    /// the Outline's fold labels — would otherwise paint every link with
    /// the accent colour. A run that already chose a colour (a mark, a
    /// dimmed span) keeps it.
    private func inkedLinks(in attributed: AttributedString, ink: Color) -> AttributedString {
        var out = attributed
        let linked = out.runs.compactMap {
            $0.link != nil && $0.foregroundColor == nil ? $0.range : nil
        }
        for range in linked { out[range].foregroundColor = ink }
        return out
    }

    private var enabledActions: [OrigamiContextAction] {
        OrigamiContextAction.decodeList(actionsRaw)
    }

    /// The document's sections and Spread/Focus pages, built once per
    /// document rather than at every ask — Focus asked several times a
    /// redraw, and with a fade on once more for every paragraph, each
    /// time weighing the whole book.
    @State private var layoutCache = ReadingLayoutCache()

    private var sections: [OrigamiSection] { layoutCache.sections(for: doc) }

    var body: some View {
        let annotations = resolvedByParagraph
        ScrollViewReader { proxy in
            Group {
                if let term = model.readerFindFoldTerm,
                   let found = OrigamiReading.folded(doc, matching: term) {
                    // The find-fold: headings and the full sentences
                    // around every match, each highlighted by Find and
                    // each a click into the full reading at that place.
                    findFoldView(found, annotations: annotations)
                } else if foldLevel > 0,
                   let folded = OrigamiReading.folded(doc, level: foldLevel,
                                                      expanded: expandedFold) {
                    foldedView(folded, annotations: annotations)
                } else {
                    switch readerMode {
                    case .faithful, .scroll: articleView(annotations)
                    case .horizontal: horizontalView(annotations)
                    case .focus: focusView(annotations)
                    case .outline: outlineView(annotations)
                    case .transcript: transcriptView(annotations)
                    }
                }
            }
            // A ctrl-click on the reading itself — no paragraph, no
            // selection — offers the note on the whole document: the
            // same W3C "describing" annotation the header pill edits,
            // shareable to the document's Seed space. This inner menu
            // also keeps the library's New Document / Import catch-all
            // out of an open reading.
            .contentShape(Rectangle())
            .contextMenu { documentNoteMenuItems }
            // The lifted quotes float over EVERY reading mode — an
            // overlay on the reading itself, never in one page's flow.
            .overlay(alignment: .topLeading) { liftSlipsLayer }
            // The contents, the fold toggles, and arriving fragments
            // all land through one door, after layout.
            .onChange(of: pendingScrollID) {
                guard let id = pendingScrollID else { return }
                pendingScrollID = nil
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(id, anchor: .top)
                }
            }
            // A fragment can arrive while this reading already stands
            // open, not only on appearance.
            .onChange(of: model.pendingReaderFragment) {
                guard let fragment = model.pendingReaderFragment else { return }
                land(fragment, with: proxy)
            }
            // …and so can a citation's quoted words alone (3 Dec 2026).
            .onChange(of: model.pendingReaderQuote) {
                guard model.pendingReaderQuote != nil else { return }
                land(model.pendingReaderFragment ?? "", with: proxy)
            }
            // The find bar's steps: each stamp walks to the next (or
            // previous) paragraph carrying the words.
            .onChange(of: findStamp) {
                stepFind(with: proxy)
            }
            // Pages resized (Spread ↔ Focus, the window, the text size):
            // the same words stay on screen.
            .onChange(of: wordsPerPage(for: readerMode)) { old, new in
                keepPlace(fromBudget: old, to: new)
            }
            .onAppear { landOnArrival(proxy) }
            // The document's paragraphs numbered once: headings aside,
            // counted straight through, the same numbers every time.
            .task(id: doc.id) {
                var numbers: [String: Int] = [:]
                var count = 0
                for paragraph in doc.body ?? [] where paragraph.heading == nil
                    && !paragraph.text.trimmingCharacters(in: .whitespaces).isEmpty
                    && paragraph.text != "---" {
                    count += 1
                    numbers[paragraph.id] = count
                }
                paragraphOrdinals = numbers
            }
        }
        // Author's foot — the mode words at the bottom of the page,
        // with the contents, the fold, and the type at the trailing
        // edge. (The EPUBReaderScreen shows the same foot over the
        // faithful WebView, so the words are always there to click.)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ReadingFootBar(
                modes: availableModes,
                title: doc.title,
                foldLevelLabel: model.readerFindFoldTerm.map { "Finding \u{201C}\($0)\u{201D}" }
                    ?? (foldLevel > 0 ? "Folded \u{2014} level \(foldLevel)" : nil),
                showContents: $showContents,
                contents: { AnyView(contentsList) },
                typeMenu: { AnyView(typeMenu) },
                accessoryContent: { AnyView(accessoryBarContent) },
                leadingContent: { AnyView(pageBarPileControls) },
                focusContent: { AnyView(focusGroup) },
                onMap: doc.hasAuthoredMap ? { showsAuthoredMap = true } : nil,
                annotationAddress: doc.id,
                onAnnotate: { showsDocumentAnnotation = true },
                showsReadingCommands: true)
        }
        // The book's Map stands in place of the reading, foot and all,
        // as Author's Map replaces its text; ⌘M or the Map word returns.
        .overlay {
            if showsAuthoredMap {
                ReaderMapView(doc: doc, extras: model.authoredMapExtras(for: doc), bookKey: doc.id,
                              onShowInText: { model.pendingReaderFragment = $0 },
                              onClose: { showsAuthoredMap = false; requestedMapViewID = nil },
                              footBar: { left, right in
                                  AnyView(ReadingFootBar(
                                      modes: availableModes,
                                      leadingContent: { left },
                                      focusContent: { AnyView(focusGroup) },
                                      onMap: { showsAuthoredMap = false; requestedMapViewID = nil },
                                      mapActive: true,
                                      trailingContent: { right }))
                              },
                              initialViewID: requestedMapViewID)
            }
        }
        .modifier(ReaderMapShortcut(available: doc.hasAuthoredMap && !showsAuthoredMap) {
            showsAuthoredMap = true
        })
        // A fold asked for from the foot (or ⌘−/⌘+) resets the opened
        // sections — the shape changed under them.
        .onChange(of: model.readerFoldLevel) {
            expandedFold = []
        }
        .onChange(of: foldTargetRaw) {
            expandedFold = []
        }
        .background((readerTheme.background(for: colorScheme) ?? Color(nsColor: .textBackgroundColor))
            .ignoresSafeArea())
        // Where this window is: full screen or not, and on which kind
        // of display — the full-screen measure follows.
        .background {
            ReaderWindowWatcher { state in
                windowState = state
            }
        }
        // ⌘−/⌘+ fold and unfold through the View menu; ⌘⇧± and ⌥⌘± set
        // the type the same way. The menu asks the focused scene, so
        // the front reading answers.
        .focusedSceneValue(\.outlineFold, OutlineFoldActions(
            folded: foldLevel > 0,
            fold: { fold(by: 1) },
            unfold: { fold(by: -1) }))
        .focusedSceneValue(\.readingTypography, ReadingTypographyActions(
            bigger: { stepFontSize(by: 1) },
            smaller: { stepFontSize(by: -1) },
            looser: { stepLineSpacing(by: 1) },
            tighter: { stepLineSpacing(by: -1) }))
        .onChange(of: expandParagraphs) { _, on in
            guard on else { return }
            guard nativeReading("Paragraphs") else { return }
            computeParagraphSplits()
        }
        .onChange(of: colourKeySentences) { _, on in
            guard on else { return }
            guard nativeReading("Colour Key Sentences") else { return }
            computeKeySentences()
        }
        // Key Statement asks the same question of the model the
        // bolding does, and paints the answer instead of weighting it.
        .onChange(of: coloringModeRaw) { _, raw in
            if TextColoringMode(rawValue: raw) == .keyStatement {
                guard nativeReading("Key Statement") else { return }
                computeKeySentences()
            }
        }
        // The moment's notice, briefly.
        .overlay(alignment: .bottom) {
            if let keepNotice {
                Text(keepNotice)
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 44)
                    // A fade, not a move: the material capsule is a
                    // platform-hosted view, and a move transition sizing
                    // one mid-flush is the macOS 27 layout crash.
                    .transition(.opacity)
            }
        }
        // Tab toggles the glossary overview — grey text, Marked terms,
        // definitions a click away — unless something is being edited.
        .onAppear {
            tabMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard !model.isReaderMapShown,
                      event.keyCode == 48,   // Tab
                      event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
                      let window = NSApp.keyWindow,
                      window.windowNumber == windowState.windowNumber,
                      window.attachedSheet == nil
                else { return event }
                if let editor = window.firstResponder as? NSTextView, editor.isEditable {
                    return event
                }
                withAnimation(.easeInOut(duration: 0.15)) {
                    glossaryOverviewOn.toggle()
                }
                return nil
            }
            // Bare p, f, and b — the reading functions — and Esc,
            // Author's door in and out of full screen.
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                // The keys a hand holds down. Arrow keys carry .function
                // and .numericPad on every press, so those never count.
                let held = event.modifierFlags.intersection([.shift, .control, .option, .command])
                guard !self.model.isReaderMapShown,
                      held.isEmpty || (held == .shift && event.keyCode == 49),
                      let window = NSApp.keyWindow,
                      window.windowNumber == windowState.windowNumber,
                      window.attachedSheet == nil
                else { return event }
                if let editor = window.firstResponder as? NSTextView, editor.isEditable {
                    return event
                }
                // With a Focus fade on, the fade's point moves, as Author's
                // caret does: Space a unit on (a sentence, or a paragraph
                // for Paragraph Fade), ⇧Space a unit back. ↑ and ↓ are the
                // level 1 headings, as in every mode.
                if self.focusFadeOn, event.keyCode == 49 {
                    self.stepFadePoint(forward: held != .shift)
                    return nil
                }
                // ⇧Space means nothing more here.
                guard held.isEmpty else { return event }
                // Scroll: ↓ and ↑ a screen on or back, → and ← the next or
                // previous level 1 or 2 heading (Frode, 22 Nov 2026).
                if (123...126).contains(event.keyCode),
                   self.readerMode == .faithful || self.readerMode == .scroll,
                   self.foldLevel == 0, self.model.readerFindFoldTerm == nil {
                    self.scrollStep(keyCode: event.keyCode)
                    return nil
                }
                if event.keyCode == 53 {   // Esc
                    // Esc leaves Focus, at its section's heading, as
                    // Author's Focus does.
                    if self.readerMode == .focus {
                        self.leaveFocus(atHeading: self.focusHeadingID)
                        return nil
                    }
                    // Otherwise Esc is full screen, in and out — never a
                    // step back in the sidebar while a document is being
                    // read (10 Dec 2026, Frode).
                    window.toggleFullScreen(nil)
                    return nil
                }
                // Space — toggle Read Aloud. If already active, pause/resume.
                // If not active: read selected text, or start from the current page.
                if event.keyCode == 49 {   // Space
                    if self.readAloud.isPlaying || self.readAloud.isPaused {
                        self.readAloud.togglePlayPause()
                    } else {
                        let selection = self.readAloud.selectedText()
                        let currentSections = self.currentReadingSections
                        let units = self.readAloud.makeUnits(
                            from: self.doc,
                            currentSections: currentSections,
                            selection: selection)
                        let opts = SpeechOptions(
                            rate: Float(self.readAloudRate),
                            voiceID: self.readAloudVoiceID)
                        self.readAloud.startReading(units, options: opts)
                    }
                    return nil
                }
                guard let letter = event.charactersIgnoringModifiers?.lowercased(),
                      letter == "p" || letter == "f" || letter == "b"
                else { return event }
                if letter == "p" {
                    expandParagraphs.toggle()
                } else if letter == "b" {
                    colourKeySentences.toggle()
                } else {
                    model.flowReading.toggle()
                }
                return nil
            }
            // Pinch in folds the reading into its Overview — never a
            // popup — and pinch out opens the whole reading again.
            pinchMonitor = NSEvent.addLocalMonitorForEvents(matching: .magnify) { event in
                guard !model.isReaderMapShown,
                      event.window?.windowNumber == windowState.windowNumber else {
                    return event
                }
                if event.phase == .began { pinchAccumulator = 0 }
                pinchAccumulator += event.magnification
                if pinchAccumulator <= -0.15 {
                    _ = withAnimation(ReadingFootBar.modeSwitch) {
                        model.foldOpenReadingIntoOverview()
                    }
                    pinchAccumulator = 0
                } else if pinchAccumulator >= 0.15 {
                    withAnimation(ReadingFootBar.modeSwitch) {
                        showContents = false
                        model.readerFoldLevel = 0
                    }
                    pinchAccumulator = 0
                }
                return nil
            }
            // Two-finger swipes turn the pages in Horizontal when more
            // than two columns stand across — a clearly sideways
            // movement only, one turn per gesture.
            swipeMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                guard !model.isReaderMapShown,
                      event.window?.windowNumber == windowState.windowNumber,
                      readerMode == .horizontal, foldLevel == 0,
                      event.hasPreciseScrollingDeltas else { return event }
                let shown = horizontalPageCount(width: horizontalViewWidth,
                                                sections: horizontalPages.count)
                guard shown > 2 else { return event }
                if event.phase == .began {
                    swipeAccumulatorX = 0
                    swipeTurned = false
                }
                guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
                else { return event }
                if event.momentumPhase != [] { return nil }
                swipeAccumulatorX += event.scrollingDeltaX
                if !swipeTurned, abs(swipeAccumulatorX) > 60 {
                    swipeTurned = true
                    // Natural scrolling: fingers left brings the pages
                    // to the right. One column per swipe — the buttons
                    // turn whole spreads; the swipe nudges.
                    turnPages(by: swipeAccumulatorX < 0 ? 1 : -1)
                }
                if event.phase == .ended || event.phase == .cancelled {
                    swipeAccumulatorX = 0
                    swipeTurned = false
                }
                return nil
            }
            rulerMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
                guard self.showsReadingRuler else { return event }
                if let contentView = (event.window ?? NSApp.keyWindow)?.contentView {
                    let h = contentView.bounds.height
                    self.mouseWindowY = h - event.locationInWindow.y
                }
                return event
            }
        }
        .onDisappear {
            if let tabMonitor { NSEvent.removeMonitor(tabMonitor) }
            tabMonitor = nil
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
            if let pinchMonitor { NSEvent.removeMonitor(pinchMonitor) }
            pinchMonitor = nil
            if let swipeMonitor { NSEvent.removeMonitor(swipeMonitor) }
            swipeMonitor = nil
            if let rulerMonitor { NSEvent.removeMonitor(rulerMonitor) }
            rulerMonitor = nil
            readAloud.stopReading()
        }
        // A note being written: Save stands its first sentence where
        // the ctrl-click fell — a free slip on the page, touching no
        // text, its place travelling in the sidecar; dismissing writes
        // nothing.
        .sheet(item: $marginNoteTarget) { target in
            ReadingCommentComposer(preview: doc.title) { text in
                model.addMarginNote(text, to: doc,
                                    placement: placement(for: target.point))
            }
        }
        // The whole-document note, opened from the header pill or the
        // reading's context menu. The sheet stands here, on the reading
        // itself — in Horizontal and Focus the header (and its pill)
        // may be off-page, and a sheet on an absent view never shows.
        .sheet(isPresented: $showsBookInfo) {
            BookInformationSheet(info: BookInformation.read(inUnpackedFolder: doc.fileURL))
        }
        .sheet(isPresented: $showsEquations) {
            // A book's structured document keeps its unpacked folder here.
            EquationsSheet(base: doc.fileURL, bookAddress: doc.id) { href in
                model.pendingReaderFragment = href
            }
        }
        .sheet(isPresented: $showsDocumentAnnotation) {
            DocumentAnnotationComposer(
                title: doc.title,
                text: model.documentAnnotation(forAddress: doc.id)?.body?.value ?? "") { text in
                model.setDocumentAnnotation(text, forAddress: doc.id)
            } onLift: { draft in
                // The draft moves to a window of its own; the address
                // pins it to this document wherever the reader goes.
                openWindow(value: LiftedAnnotation(address: doc.id,
                                                   title: doc.title,
                                                   draft: draft))
            }
        }
        // An annotation chip opened: the whole note, with Delete, Copy
        // (a citation to this document, the note in its Annotation
        // field), and Save.
        .sheet(item: $annotationEditor) { target in
            // A lifted quote opens as itself: the passage, read-only.
            // Everything else is the reader's own note, to write.
            let isLift = target.annotation.float != nil
            AnnotationEditorSheet(
                text: isLift
                    ? (target.annotation.quotedText ?? "")
                    : (target.annotation.body?.value ?? ""),
                editable: !isLift,
                onDelete: { model.removeAnnotation(target.annotation, for: doc) },
                onCopy: { text in
                    copyAnnotationCitation(paragraphID: target.paragraphID,
                                           annotation: text)
                },
                onSave: { text in
                    model.updateAnnotation(target.annotation, note: text, for: doc)
                })
        }
        .sheet(item: $conceptTarget) { concept in
            ConceptSheet(concept: concept)
        }
        .sheet(item: $citationTarget) { target in
            CitationCardSheet(doc: doc, key: target.key)
        }
        .sheet(item: $noteTarget) { target in
            let note = OrigamiReading.endnote(withID: target.noteID, in: doc)
            // Its recording, when it was spoken (26 Nov 2026).
            let recording = note.flatMap { OrigamiReading.recordingPath(in: $0.text) }.map { raw in
                doc.fileURL.appendingPathComponent(raw.removingPercentEncoding ?? raw)
            }
            EndnoteSheet(text: note.map { rendered(OrigamiReading.withoutRecording($0.text)) }
                ?? AttributedString("The document carries no note \(target.noteID)."),
                         recording: recording)
        }
        .sheet(item: $figureTarget) { target in
            FigureJumpSheet(doc: doc, paragraphID: target.paragraphID)
        }
        .sheet(item: $modelSheetTarget) { target in
            OrigamiModelSheet(figure: target.figure, doc: doc)
        }
        .sheet(isPresented: $showReferences) {
            ReferencesSheet(doc: doc)
        }
        .sheet(isPresented: $showTreeSheet) {
            CitationTreeView()
                .environment(model)
        }
        .onChange(of: model.citationTreeTarget?.graphKey) {
            if windowState.isFullScreen {
                showTreeSheet = true
            }
        }
        // A tapped citation opens the source's card; a fold-to-concepts
        // term opens its definition; every other link opens as links do.
        .environment(\.openURL, OpenURLAction { url in
            if let key = OrigamiReading.citationKey(from: url) {
                // A reference naming a library book opens it; any other
                // shows its card.
                if !model.openCitedLibraryBook(key: key, in: doc) {
                    citationTarget = CitationTarget(key: key)
                }
                return .handled
            }
            if url.scheme == "origami-jump" {
                followJump(String(url.absoluteString.dropFirst("origami-jump:".count)))
                return .handled
            }
            if url.scheme == "origami-mapview" {
                openMapView(String(url.absoluteString.dropFirst("origami-mapview:".count)))
                return .handled
            }
            if url.scheme == "origami-conceptcard" {
                let id = String(url.absoluteString.dropFirst("origami-conceptcard:".count))
                if let concept = doc.concepts.first(where: { $0.id == id }) {
                    conceptTarget = concept
                }
                return .handled
            }
            // A book behind a link, a DOI, a capsule page: the app's own
            // door, since this override shadows the window's.
            return model.claimLink(url) ? .handled : .systemAction
        })
    }

    // MARK: - Arriving and remembering

    /// Land where the reading asks: a fragment link's paragraph, or the
    /// top of the document — a book always opens at its start (the
    /// position is still remembered, should restoring ever return).
    private func landOnArrival(_ proxy: ScrollViewProxy) {
        if let fragment = model.pendingReaderFragment {
            land(fragment, with: proxy)
        } else if model.pendingReaderQuote != nil {
            // A citation naming no paragraph lands on its words (3 Dec 2026).
            land("", with: proxy)
        }
    }

    /// An arriving fragment, landed — but only a fragment of THIS
    /// document. Scroll flows to the paragraph; Horizontal and Focus
    /// turn to its page first.
    @discardableResult
    private func land(_ arriving: String, with proxy: ScrollViewProxy) -> Bool {
        // A link made in Scrolling mode names a bare id; a profile book
        // reads here as path#id — the same element, told apart only in form.
        let body = doc.body ?? []
        var fragment = body.contains { $0.id == arriving } ? arriving
            : AnnotationAnchor.sameElement(arriving, in: body)?.id ?? arriving
        // An id this reading does not have gives way to the paragraph
        // holding the link's quoted words (3 Dec 2026).
        if !body.contains(where: { $0.id == fragment }),
           !sections.contains(where: { $0.heading?.id == fragment }),
           let quote = model.pendingReaderQuote,
           let found = OrigamiCitation.landingParagraphID(fragment: nil, quote: quote, in: body) {
            fragment = found
        }
        let mine = (doc.body ?? []).contains { $0.id == fragment }
            || sections.contains { $0.heading?.id == fragment }
        guard mine else { return false }
        model.pendingReaderFragment = nil
        model.pendingReaderQuote = nil
        // A target inside a folded stretch block: unfold it first, or the
        // scroll would land on nothing — the WebView reader's
        // origamiRevealStretchtext, natively.
        if let stretchID = (doc.body ?? []).first(where: { $0.id == fragment })?.stretchID {
            openStretch.insert(stretchID)
        }
        if readerMode == .horizontal || readerMode == .focus {
            let pages = horizontalPages
            if let page = pages.firstIndex(where: { page in
                page.contains { section in
                    section.heading?.id == fragment
                        || section.paragraphs.contains { $0.id == fragment }
                }
            }) {
                withAnimation(.easeInOut(duration: 0.2)) { focusIndex = page }
            }
        }
        let landed = fragment
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(.easeInOut(duration: 0.3)) {
                proxy.scrollTo(landed, anchor: .top)
            }
            // The landing shown, as the WebView reader shows it: the
            // paragraph washed yellow, then clear (3 Dec 2026).
            arrivedID = landed
            try? await Task.sleep(for: .milliseconds(1600))
            if arrivedID == landed { arrivedID = nil }
        }
        return true
    }

    /// One find step: the next (or previous) body paragraph carrying
    /// the words, wrapped at the ends, folded stretchtext unfolding
    /// first — so no match hides.
    private func stepFind(with proxy: ScrollViewProxy) {
        let term = findText.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else {
            findCurrentID = nil
            return
        }
        let matches = (doc.body ?? []).filter {
            $0.text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil
        }.map(\.id)
        guard !matches.isEmpty else { return }
        let next: Int
        if let current = findCurrentID.flatMap({ matches.firstIndex(of: $0) }) {
            next = findForward ? (current + 1) % matches.count
                               : (current - 1 + matches.count) % matches.count
        } else {
            next = findForward ? 0 : matches.count - 1
        }
        let target = matches[next]
        findCurrentID = target
        if let stretchID = (doc.body ?? []).first(where: { $0.id == target })?.stretchID {
            openStretch.insert(stretchID)
        }
        // Horizontal and Focus turn to the match's page first.
        if readerMode == .horizontal || readerMode == .focus {
            let pages = horizontalPages
            if let page = pages.firstIndex(where: { page in
                page.contains { section in
                    section.heading?.id == target
                        || section.paragraphs.contains { $0.id == target }
                }
            }) {
                focusIndex = page
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(target, anchor: .center)
            }
        }
    }

    private var progressKey: String { "readingProgress.\(doc.id)" }

    /// The scroll offset, saved a moment after each move.
    private func noteProgress(_ offset: CGFloat) {
        progressSaveTask?.cancel()
        let key = progressKey
        progressSaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            UserDefaults.standard.set(Double(max(offset, 0)), forKey: key)
        }
    }

    // MARK: - The foot's menus

    /// The contents — the document by its headings, each a click.
    private var contentsList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(sections) { section in
                    Button {
                        showContents = false
                        jump(to: section)
                    } label: {
                        // A Part (11 Dec 2026): centred and bold above its
                        // chapters, which keep their places.
                        let isPart = section.heading?.isPart == true
                        Text(section.title)
                            .fontWeight(isPart ? .bold : nil)
                            .lineLimit(2)
                            .multilineTextAlignment(isPart ? .center : .leading)
                            .frame(maxWidth: .infinity, alignment: isPart ? .center : .leading)
                            .padding(.vertical, 4)
                            .padding(.top, isPart ? 8 : 0)
                            .padding(.leading, CGFloat(max(section.level - 1, 0)) * 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
        .frame(width: 340, height: min(CGFloat(sections.count) * 30 + 40, 460))
    }


    /// The Aa menu — every way the type is set.
    @ViewBuilder private var typeMenu: some View {
        Section("Text Size") {
            Button("Bigger (⇧⌘+)") { stepFontSize(by: 1) }
            Button("Smaller (⇧⌘−)") { stepFontSize(by: -1) }
        }
        Section("Line Spacing") {
            Button("Looser (⌥⌘+)") { stepLineSpacing(by: 1) }
            Button("Tighter (⌥⌘−)") { stepLineSpacing(by: -1) }
        }
        Section("Measure") {
            if windowState.isFullScreen {
                Button("Wider") { stepFullScreenMeasure(by: 4) }
                Button("Narrower") { stepFullScreenMeasure(by: -4) }
            } else {
                Button("Wider") { windowedMeasure = min(windowedMeasure + 40, 1200) }
                Button("Narrower") { windowedMeasure = max(windowedMeasure - 40, 380) }
            }
        }
        Picker("Citations", selection: $citationsRaw) {
            ForEach(OrigamiCitationStyle.allCases) { style in
                Text(style.displayName).tag(style.rawValue)
            }
        }
        Picker("Notes", selection: $noteStyleRaw) {
            ForEach(ReaderNoteStyle.allCases) { style in
                Text(style.displayName).tag(style.rawValue)
            }
        }
        Picker("Marked Text", selection: $markedStyleRaw) {
            ForEach(MarkedTextStyle.allCases) { style in
                Text(style.displayName).tag(style.rawValue)
            }
        }
        Picker("Glossary", selection: $glossaryDisplayRaw) {
            ForEach(GlossaryDisplay.allCases) { display in
                Text(display.displayName).tag(display.rawValue)
            }
        }
        Picker("Stretchtext", selection: $stretchDisplayRaw) {
            ForEach(StretchtextDisplay.allCases) { display in
                Text(display.displayName).tag(display.rawValue)
            }
        }
    }

    // MARK: - Focus mode accessory popovers

    /// A grid of coloured circles — one per theme — for quick theme
    /// switching from the Focus and Horizontal nav bars. The shared
    /// palette: the faithful foot bar shows the very same view.
    @ViewBuilder private var focusColorView: some View {
        ReaderThemePalette()
    }

    /// The themes and type controls standing on the page bar itself —
    /// right at hand in Horizontal and Focus, not only up in the foot
    /// bar's Aa menu. The palette carries its own presented flag: the
    /// foot bar's palette shares the picker view but not the popover.
    /// The pile on the page bar's LEFT: pin the book first in its
    /// journal, or set it aside without walking back to the list.
    @ViewBuilder private var pageBarPileControls: some View {
        // No To Read (7 Dec 2026, Frode). Pin and Set Aside on the foot
        // bar's left, after Clean | Expanded | Step — off the page bars.
        if let record = model.epubRecord(forAddress: doc.id) {
            Button { model.toggleTopOfPile(record) } label: {
                Image(systemName: model.isTopOfPile(record) ? "pin.fill" : "pin")
                    .foregroundStyle(model.isTopOfPile(record)
                                     ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help(model.isTopOfPile(record) ? "Unpin" : "Pin — first in the pile")
            .accessibilityLabel(model.isTopOfPile(record) ? "Unpin" : "Pin")

            Button {
                if model.isSetAside(record) { model.bringBack(record) }
                else { model.setAside(record) }
            } label: {
                Image(systemName: model.isSetAside(record) ? "archivebox.fill" : "archivebox")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(model.isSetAside(record) ? "Put Back" : "Set Aside")
            .accessibilityLabel(model.isSetAside(record) ? "Put Back" : "Set Aside")
        }
        // No Import to Library here. This bar belongs to the DOCUMENT
        // being read — which may be a letter, or a PDF that came in as a
        // draft — and `model.openEPUB` is whatever book was last opened,
        // not this reading. Keying an import offer to it put the button
        // on documents that had nothing to do with any book. A book that
        // is only being looked at carries the offer in its own chrome
        // (EPUBReaderScreen's foot, and the look-only window's).
    }

    @ViewBuilder private var pageBarTypeControls: some View {
        Button { showsPageColorPicker.toggle() } label: {
            Image(systemName: "paintpalette")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("Colour — reading theme")
        .popover(isPresented: $showsPageColorPicker) { focusColorView }

        Button { showsFocusFlow.toggle() } label: {
            Image(systemName: "textformat.size")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("Type — size, spacing, width, Bionic Reading, reading ruler")
        .popover(isPresented: $showsFocusFlow) { focusFlowView }
    }

    /// Text size, line spacing, column width, bionic reading, and ruler
    /// — mirrors the Aa menu but right at hand in Focus / Horizontal.
    @ViewBuilder private var focusFlowView: some View {
        VStack(alignment: .leading, spacing: 12) {
            focusFlowRow("Size") {
                Button { stepFontSize(by: -1) } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain)
                Text("\(fontDelta >= 0 ? "+" : "")\(Int(fontDelta))")
                    .font(.callout.monospacedDigit())
                    .frame(width: 36, alignment: .center)
                Button { stepFontSize(by: 1) } label: { Image(systemName: "plus.circle") }
                    .buttonStyle(.plain)
            }
            focusFlowRow("Spacing") {
                Button { stepLineSpacing(by: -1) } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain)
                Text("\(Int(lineSpacing))")
                    .font(.callout.monospacedDigit())
                    .frame(width: 36, alignment: .center)
                Button { stepLineSpacing(by: 1) } label: { Image(systemName: "plus.circle") }
                    .buttonStyle(.plain)
            }
            focusFlowRow("Width") {
                Button { windowedMeasure = max(windowedMeasure - 40, 380) } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.plain)
                Text("\(Int(windowedMeasure))")
                    .font(.callout.monospacedDigit())
                    .frame(width: 36, alignment: .center)
                Button { windowedMeasure = min(windowedMeasure + 40, 1200) } label: {
                    Image(systemName: "plus.circle")
                }
                .buttonStyle(.plain)
            }
            Divider()
            Toggle(isOn: $bionicReading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bionic Reading")
                    Text("Bold the first half of each word")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            Toggle(isOn: $showsReadingRuler) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reading Ruler")
                    Text("Highlight the line under the cursor")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
        }
        .padding(12)
        .frame(minWidth: 220)
    }

    @ViewBuilder private func focusFlowRow<C: View>(_ label: String,
                                                    @ViewBuilder controls: () -> C) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .leading)
            Spacer()
            controls()
        }
    }

    /// The ¶ popover: the ways the text breaks, together — the AI's
    /// paragraph splits, the one-clause-per-line flow, and the key
    /// sentence of each paragraph in bold. The bare p, f, and b keys
    /// toggle the same three.
    private var paragraphOptionsView: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 12) {
            if readerMode == .faithful {
                // The book's own pages: these three re-read the text,
                // and the publisher's HTML is not ours to re-read.
                Text("These need one of Reader\u{2019}s own readings. "
                     + "Scrolling shows the book\u{2019}s own pages — try "
                     + "Full Width, Horizontal or Focus.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 240, alignment: .leading)
            }
            Toggle(isOn: $expandParagraphs) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Paragraphs")
                    Text("AI finds logical breaks in long paragraphs")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            Toggle(isOn: $model.flowReading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Flow")
                    Text("One clause per line, broken at the marks")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            Toggle(isOn: $colourKeySentences) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Colour Key Sentences")
                    Text("Each paragraph's load-bearing sentence, in orange")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
        }
        .disabled(readerMode == .faithful)
        .padding(12)
        .frame(minWidth: 260)
    }

    /// Accessibility controls shown in the foot bar across all reading modes.
    @ViewBuilder private var accessoryBarContent: some View {
        HStack(spacing: 8) {
            Button { showsFocusColorPicker.toggle() } label: {
                Image(systemName: "paintpalette")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Colour — reading theme")
            .popover(isPresented: $showsFocusColorPicker) { focusColorView }

            Menu {
                ForEach(TextColoringMode.allCases) { mode in
                    Button {
                        coloringModeRaw = mode.rawValue
                    } label: {
                        if coloringMode == mode {
                            Label(mode.displayName, systemImage: "checkmark")
                        } else {
                            Text(mode.displayName)
                        }
                    }
                }
            } label: {
                Image(systemName: coloringMode == .off ? "a.circle" : "a.circle.fill")
                    .foregroundStyle(coloringMode == .off ? AnyShapeStyle(.secondary)
                                     : AnyShapeStyle(.purple))
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .help(coloringMode == .off
                  ? "Colour the text — by Grammar, Meaning, Argument, or each paragraph's Key Statement"
                  : "Colour the text: \(coloringMode.displayName) — click to change")

            // One ¶ for how the text breaks: the popover gathers the
            // paragraph and flow options (and Colour Key Sentences,
            // which has no icon of its own) — bold and accented while
            // any of them stands on.
            Button { showsParagraphOptions.toggle() } label: {
                let anyOn = expandParagraphs || model.flowReading || colourKeySentences
                Text("¶")
                    .font(.callout.weight(anyOn ? .semibold : .regular))
                    .foregroundStyle(anyOn ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help("Paragraphs and flow — how the text breaks")
            .popover(isPresented: $showsParagraphOptions) { paragraphOptionsView }

            Button {
                if readAloud.isPlaying || readAloud.isPaused {
                    readAloud.togglePlayPause()
                } else {
                    let selection = readAloud.selectedText()
                    let units = readAloud.makeUnits(
                        from: doc,
                        currentSections: currentReadingSections,
                        selection: selection)
                    let opts = SpeechOptions(
                        rate: Float(readAloudRate),
                        voiceID: readAloudVoiceID)
                    readAloud.startReading(units, options: opts)
                }
            } label: {
                Image(systemName: readAloud.isPlaying
                      ? "speaker.wave.2.fill"
                      : (readAloud.isPaused ? "speaker.fill" : "speaker"))
                    .foregroundStyle(
                        readAloud.fallbackBanner != nil ? Color.orange
                        : (readAloud.isPlaying || readAloud.isPaused)
                        ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help(readAloud.fallbackBanner
                  ?? (readAloud.isPlaying
                      ? "Reading aloud — click or Space to pause"
                      : (readAloud.isPaused
                         ? "Paused — click or Space to resume"
                         : "Read aloud — Space to start")))
        }
    }

    /// The Focus group: when Focus is inactive shows a plain "Focus"
    /// word; when active expands to [ Section | Sentence | Paragraph | Word ].
    @ViewBuilder private var focusGroup: some View {
        if readerMode != .focus {
            Button {
                withAnimation(.snappy) {
                    readerModeRaw = EPUBReaderMode.focus.rawValue
                    model.readerFoldLevel = 0
                    model.readingAnalysisKind = nil
                    model.readingReferencesOn = false
                    model.readerFindFoldTerm = nil
                }
            } label: {
                Text("Focus")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Focus — one section alone to settle into — arrows move through")
            .accessibilityLabel("Focus")
        } else {
            HStack(spacing: 8) {
                Text("[")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                // Focus: default sub-mode — clears sentence/paragraph/word
                Button {
                    withAnimation(.snappy) {
                        sentenceMode = false
                        paragraphMode = false
                        showsRSVP = false
                    }
                } label: {
                    let isFocus = !sentenceMode && !paragraphMode && !showsRSVP
                    Text("Focus")
                        .font(.callout.weight(isFocus ? .semibold : .regular))
                        .foregroundStyle(isFocus ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Focus — one section at a time, arrows move through")
                Rectangle().fill(.quaternary).frame(width: 1, height: 14)
                // Sentence: toggle overlay — behaves differently, stays in Focus
                Button {
                    sentenceIndex = 0
                    sentenceMode.toggle()
                } label: {
                    Text("Sentence")
                        .font(.callout.weight(sentenceMode ? .semibold : .regular))
                        .foregroundStyle(sentenceMode ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(sentenceMode
                      ? "Sentence mode on — click to turn off"
                      : "One sentence at a time — ← → to step")
                Rectangle().fill(.quaternary).frame(width: 1, height: 14)
                // Paragraph: one paragraph at a time
                Button {
                    withAnimation(.snappy) {
                        paragraphIndex = 0
                        sentenceMode = false
                        showsRSVP = false
                        paragraphMode.toggle()
                    }
                } label: {
                    Text("Paragraph")
                        .font(.callout.weight(paragraphMode ? .semibold : .regular))
                        .foregroundStyle(paragraphMode ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(paragraphMode
                      ? "Paragraph mode on — click to turn off"
                      : "One paragraph at a time — ← → to step")
                Rectangle().fill(.quaternary).frame(width: 1, height: 14)
                // Word: RSVP word-by-word reader
                Button {
                    let pages = horizontalPages
                    let idx = min(max(focusIndex, 0), max(pages.count - 1, 0))
                    let allText = idx < pages.count
                        ? pages[idx].flatMap(\.paragraphs).map(\.text).joined(separator: " ")
                        : ""
                    rsvpWords = allText
                        .components(separatedBy: .whitespacesAndNewlines)
                        .filter { !$0.isEmpty }
                    rsvpWordIndex = 0
                    rsvpPlaying = false
                    showsRSVP = true
                } label: {
                    Text("Word")
                        .font(.callout.weight(showsRSVP ? .semibold : .regular))
                        .foregroundStyle(showsRSVP ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Speed — read word by word at your chosen pace")
                Text("]")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    /// One section into view, whichever mode is reading.
    private func jump(to section: OrigamiSection) {
        if readerMode == .focus {
            if let page = horizontalPages.firstIndex(where: { $0.contains(section) }) {
                focusIndex = page
            }
            return
        }
        if readerMode == .horizontal {
            if let page = horizontalPages.firstIndex(where: { $0.contains(section) }) {
                focusIndex = page
            }
            return
        }
        // Folded or flowing: land on the section's first paragraph.
        if let target = section.heading?.id ?? section.paragraphs.first?.id {
            pendingScrollID = target
        }
    }

    // MARK: - RSVP

    @ViewBuilder private var rsvpOverlay: some View {
        if showsRSVP, !rsvpWords.isEmpty {
            ZStack {
                (readerTheme.background(for: colorScheme)
                    ?? Color(nsColor: .textBackgroundColor))
                    .ignoresSafeArea()
                VStack(spacing: 24) {
                    Spacer()
                    Text(rsvpWords[min(rsvpWordIndex, rsvpWords.count - 1)])
                        .font(Font.custom(bodyFontName, size: 44 + fontDelta))
                        .foregroundStyle(themeText.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
                        .frame(minWidth: 240, alignment: .center)
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.05), value: rsvpWordIndex)
                    Text("\(rsvpWordIndex + 1) / \(rsvpWords.count)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing: 24) {
                        Button {
                            rsvpWordIndex = max(rsvpWordIndex - 5, 0)
                        } label: {
                            Image(systemName: "backward.fill")
                        }
                        .buttonStyle(.plain)
                        .help("Back 5 words")
                        Button {
                            if rsvpPlaying {
                                rsvpPlaying = false
                            } else {
                                rsvpPlaying = true
                                stepRSVP()
                            }
                        } label: {
                            Image(systemName: rsvpPlaying ? "pause.fill" : "play.fill")
                                .font(.title2)
                        }
                        .buttonStyle(.plain)
                        Button {
                            rsvpWordIndex = min(rsvpWordIndex + 5, rsvpWords.count - 1)
                        } label: {
                            Image(systemName: "forward.fill")
                        }
                        .buttonStyle(.plain)
                        .help("Forward 5 words")
                    }
                    HStack(spacing: 8) {
                        Button { rsvpWPM = max(rsvpWPM - 25, 60) } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        Text("\(Int(rsvpWPM)) wpm")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 80, alignment: .center)
                        Button { rsvpWPM = min(rsvpWPM + 25, 800) } label: {
                            Image(systemName: "plus.circle")
                        }
                        .buttonStyle(.plain)
                    }
                    Button("Close") {
                        rsvpPlaying = false
                        showsRSVP = false
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 16)
                }
            }
        }
    }

    private func stepRSVP() {
        guard rsvpPlaying, rsvpWordIndex < rsvpWords.count - 1 else {
            rsvpPlaying = false
            return
        }
        let delay = 60.0 / rsvpWPM
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard rsvpPlaying else { return }
            rsvpWordIndex += 1
            stepRSVP()
        }
    }

    // MARK: - Focus options (Author's, 20 Nov 2026)

    private var focusFade: FocusFade { FocusFade(rawValue: focusFadeRaw) ?? .none }

    /// Focus's options act only on its own column — not in Spread, nor
    /// in the Sentence, Paragraph and Word sub-modes, which show one
    /// piece alone already.
    private var focusOptionsApply: Bool {
        readerMode == .focus && !sentenceMode && !paragraphMode && !showsRSVP
    }

    private var focusFadeOn: Bool { focusOptionsApply && focusFade != .none }

    /// Spread and Scroll — the readings the foot bar's Clean and Step act on.
    private var readingCommandsApply: Bool {
        [.faithful, .scroll, .horizontal].contains(readerMode)
    }
    private var cleanApplies: Bool { (focusOptionsApply && focusClean) || (readingCommandsApply && readClean) }
    private var stepApplies: Bool { (focusOptionsApply && focusStep) || (readingCommandsApply && readStep) }

    /// The running-text paragraphs of the section on screen — what a
    /// fade can stand on.
    private var fadeParagraphs: [LiquidDoc.Paragraph] {
        let pages = horizontalPages
        guard !pages.isEmpty else { return [] }
        let index = min(max(focusIndex, 0), pages.count - 1)
        return pages[index].flatMap(\.paragraphs).filter {
            isPlainText($0) && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// The fade's point, the section's first paragraph standing in when
    /// none has been chosen (or the chosen one has been turned away).
    private var resolvedFadePoint: FadePoint? {
        let paragraphs = fadeParagraphs
        if let fadePoint, paragraphs.contains(where: { $0.id == fadePoint.paragraphID }) {
            return fadePoint
        }
        return paragraphs.first.map { FadePoint(paragraphID: $0.id, sentence: 0) }
    }

    /// How this paragraph reads under the fade chosen.
    private func paragraphFade(for paragraph: LiquidDoc.Paragraph) -> ParagraphFade {
        guard focusFadeOn, let point = resolvedFadePoint else { return .none }
        guard point.paragraphID == paragraph.id else { return .faint }
        switch focusFade {
        case .none, .paragraph: return .none
        case .sentence: return .sentence(point.sentence, flow: false)
        case .sentenceFlow: return .sentence(point.sentence, flow: true)
        }
    }

    /// Space / ⇧Space with a fade on: the point a sentence (or, for Paragraph Fade,
    /// a paragraph) on — the reader's caret moving. Past the section's
    /// last, on into the next section.
    private func stepFadePoint(forward: Bool) {
        let paragraphs = fadeParagraphs
        guard let point = resolvedFadePoint,
              let index = paragraphs.firstIndex(where: { $0.id == point.paragraphID }) else { return }
        let bySentence = focusFade == .sentence || focusFade == .sentenceFlow
        let count = bySentence
            ? FocusFadeText.sentenceRanges(in: String(rendered(readingText(for: paragraphs[index])).characters)
                                            as NSString).count
            : 1
        var next: FadePoint?
        if forward {
            if bySentence, point.sentence + 1 < count {
                next = FadePoint(paragraphID: point.paragraphID, sentence: point.sentence + 1)
            } else if index + 1 < paragraphs.count {
                next = FadePoint(paragraphID: paragraphs[index + 1].id, sentence: 0)
            } else if focusIndex + 1 < horizontalPages.count {
                fadePoint = nil
                turnPages(by: 1)
                return
            }
        } else {
            if bySentence, point.sentence > 0 {
                next = FadePoint(paragraphID: point.paragraphID, sentence: min(point.sentence, count) - 1)
            } else if index > 0 {
                let previous = paragraphs[index - 1]
                let last = bySentence
                    ? FocusFadeText.sentenceRanges(in: String(rendered(readingText(for: previous)).characters)
                                                    as NSString).count - 1
                    : 0
                next = FadePoint(paragraphID: previous.id, sentence: max(last, 0))
            }
        }
        guard let next else { return }
        if next.paragraphID != point.paragraphID { pendingScrollID = next.paragraphID }
        fadePoint = next
    }

    /// A click in a paragraph with a fade on: the point to where it fell.
    private func placeFadePoint(in paragraph: LiquidDoc.Paragraph, text: String, at location: Int) {
        guard focusFadeOn else { return }
        let ranges = FocusFadeText.sentenceRanges(in: text as NSString)
        let sentence = ranges.firstIndex { location <= NSMaxRange($0) } ?? max(ranges.count - 1, 0)
        let point = FadePoint(paragraphID: paragraph.id, sentence: sentence)
        if point != fadePoint { fadePoint = point }
    }

    /// Leaves Focus for Scroll at a heading (Esc, or a heading
    /// double-clicked in Focus — Author's Write, 25 Oct and 6 Nov 2026).
    private func leaveFocus(atHeading headingID: String?) {
        withAnimation(ReadingFootBar.modeSwitch) {
            readerModeRaw = EPUBReaderMode.faithful.rawValue
        }
        guard let headingID else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            pendingScrollID = headingID
        }
    }

    /// The heading of the section on screen in Focus.
    private var focusHeadingID: String? {
        let pages = horizontalPages
        guard !pages.isEmpty else { return nil }
        let index = min(max(focusIndex, 0), pages.count - 1)
        return pages[index].first(where: { $0.heading != nil })?.heading?.id
            ?? pages[index].first?.paragraphs.first?.id
    }

    /// Paragraph  Sentence  Sentence Flow (the fades), then Clean |
    /// Step after a rule — Author's Focus bar, in the middle of Focus's
    /// page bar. What is on is bold and a point larger, as in every bar.
    private var focusOptionsBar: some View {
        let enabled = focusOptionsApply
        func word(_ title: String, on: Bool, help: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Text(title)
                    .font(.system(size: on ? 13 : 12, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(help)
        }
        func separator() -> some View {
            Text("|").font(.system(size: 12)).foregroundStyle(.tertiary)
        }
        return HStack(spacing: 10) {
            // One of three, no | between them (7 Dec 2026, Frode): they
            // read as the choice they are.
            ForEach(FocusFade.choices, id: \.self) { fade in
                word(fade.title, on: focusFade == fade, help: fade.help) {
                    // Chosen already: click again and nothing fades.
                    focusFadeRaw = (focusFade == fade ? FocusFade.none : fade).rawValue
                }
            }
            Rectangle().fill(.quaternary).frame(width: 1, height: 14)
            word("Clean", on: focusClean,
                 help: "Annotations in the text's own colour, while in Focus") {
                focusClean.toggle()
            }
            separator()
            word("Step", on: focusStep,
                 help: "Each sentence on a line of its own, half a line below the last, while in Focus") {
                focusStep.toggle()
            }
            separator()
            word("Emphasis", on: focusEmphasis,
                 help: "The very ordinary words (and, or, the…) softer, each sentence's key words bold, while in Focus") {
                focusEmphasis.toggle()
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }

    // MARK: - Sentence mode

    private var currentPageSentences: [String] {
        let pages = horizontalPages
        let idx = min(max(focusIndex, 0), max(pages.count - 1, 0))
        guard idx < pages.count else { return [] }
        return pages[idx].flatMap(\.paragraphs).flatMap { para in
            OrigamiReading.sentences(of: para.text)
        }
    }

    @ViewBuilder private var sentenceDisplay: some View {
        let sentences = currentPageSentences
        let idx = sentences.isEmpty ? 0 : min(sentenceIndex, sentences.count - 1)
        if sentences.isEmpty {
            ContentUnavailableView("No sentences", systemImage: "text.quote")
        } else {
            VStack(spacing: 0) {
                Spacer()
                Text(sentences[idx])
                    .font(Font.custom(bodyFontName, size: 18 + fontDelta))
                    .foregroundStyle(themeText.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
                    .multilineTextAlignment(.leading)
                    .lineSpacing(CGFloat(lineSpacing))
                    .padding(.horizontal, 40)
                    .padding(.vertical, 24)
                    .frame(maxWidth: measure, alignment: .leading)
                    .frame(maxWidth: .infinity)
                Spacer()
                HStack {
                    Button {
                        sentenceIndex = max(sentenceIndex - 1, 0)
                    } label: {
                        Label("Prev", systemImage: "chevron.left")
                    }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(idx == 0)
                    Spacer()
                    Text("\(idx + 1) of \(sentences.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        sentenceIndex = min(sentenceIndex + 1, sentences.count - 1)
                    } label: {
                        Label("Next", systemImage: "chevron.right")
                    }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(idx >= sentences.count - 1)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .onChange(of: focusIndex) { sentenceIndex = 0 }
        }
    }

    // MARK: - Paragraph mode

    private var currentPageParagraphs: [String] {
        let pages = horizontalPages
        let idx = min(max(focusIndex, 0), max(pages.count - 1, 0))
        guard idx < pages.count else { return [] }
        return pages[idx].flatMap(\.paragraphs).map(\.text).filter { !$0.isEmpty }
    }

    @ViewBuilder private var paragraphDisplay: some View {
        let paragraphs = currentPageParagraphs
        let idx = paragraphs.isEmpty ? 0 : min(paragraphIndex, paragraphs.count - 1)
        if paragraphs.isEmpty {
            ContentUnavailableView("No paragraphs", systemImage: "text.alignleft")
        } else {
            VStack(spacing: 0) {
                Spacer()
                Text(paragraphs[idx])
                    .font(Font.custom(bodyFontName, size: 18 + fontDelta))
                    .foregroundStyle(themeText.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
                    .multilineTextAlignment(.leading)
                    .lineSpacing(CGFloat(lineSpacing))
                    .padding(.horizontal, 40)
                    .padding(.vertical, 24)
                    .frame(maxWidth: measure, alignment: .leading)
                    .frame(maxWidth: .infinity)
                Spacer()
                HStack {
                    Button {
                        paragraphIndex = max(paragraphIndex - 1, 0)
                    } label: {
                        Label("Prev", systemImage: "chevron.left")
                    }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(idx == 0)
                    Spacer()
                    Text("\(idx + 1) of \(paragraphs.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        paragraphIndex = min(paragraphIndex + 1, paragraphs.count - 1)
                    } label: {
                        Label("Next", systemImage: "chevron.right")
                    }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(idx >= paragraphs.count - 1)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .onChange(of: focusIndex) { paragraphIndex = 0 }
        }
    }

    // MARK: - Reading ruler overlay

    /// Semi-transparent band at the mouse line. Uses a GeometryReader to
    /// get the view's origin in screen space, then converts the AppKit
    /// mouse Y (bottom-left window origin) to a top-left view-local Y.
    @ViewBuilder private var readingRuler: some View {
        if showsReadingRuler, let windowY = mouseWindowY {
            GeometryReader { geo in
                let screenMinY = geo.frame(in: .global).minY
                let relativeY = windowY - screenMinY
                let height = CGFloat(lineSpacing) + 28
                if relativeY > 0 && relativeY < geo.size.height {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.12))
                        .frame(height: height)
                        .frame(maxWidth: .infinity)
                        .offset(y: relativeY - height / 2)
                        .allowsHitTesting(false)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func stepFullScreenMeasure(by delta: Double) {
        if windowState.isBuiltInDisplay {
            fullScreenWidthInternal = min(max(fullScreenWidthInternal + delta, 25), 100)
        } else {
            fullScreenWidthExternal = min(max(fullScreenWidthExternal + delta, 25), 100)
        }
    }

    // MARK: - Accessibility helpers

    /// All paragraphs that are headings — H1/H2/H3 — for the VoiceOver rotor.
    private var headingParagraphs: [LiquidDoc.Paragraph] {
        (doc.body ?? []).filter { $0.heading != nil }
    }

    /// Reference list as (id, readable text) pairs for the VoiceOver rotor.
    private var readableRefs: [(id: String, text: String)] {
        OrigamiReading.readableReferences(of: doc)
    }

    // MARK: - The styles

    /// The classic flow: everything in order, one measure — and the
    /// scroll remembered per document.
    private func articleView(_ annotations: [String: [ResolvedAnnotation]]) -> some View {
        ScrollView {
            ZStack(alignment: .topLeading) {
                // The page behind the paragraphs: a ctrl-click on no
                // paragraph offers the whole-document note and "Note
                // Here…" — a slip standing where the click fell.
                MarginNoteSurface(
                    box: surfaceBox,
                    documentNoteTitle: documentNoteWritten ? "Edit Note…" : "Add Note…") { point in
                    marginNoteTarget = MarginNoteTarget(point: point)
                } onDocumentNote: {
                    showsDocumentAnnotation = true
                }
                VStack(alignment: .leading, spacing: flowSpacing) {
                    header
                    Divider()
                    flow(doc.body ?? [], annotations: annotations)
                    referencesSection
                }
                .padding([.horizontal, .bottom], 32).padding(.top, 10)
                .frame(maxWidth: readerMode == .scroll ? .infinity : measure, alignment: .leading)
                .frame(maxWidth: .infinity)
                marginNotesLayer()
            }
            .coordinateSpace(name: "origamiPage")
        }
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y
        } action: { _, offset in
            scrollPlace.offset = offset
            noteProgress(offset)
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.containerSize.height
        } action: { _, height in
            scrollPlace.height = height
        }
        .overlay { readingRuler }
        .accessibilityRotor("Headings") {
            ForEach(headingParagraphs) { paragraph in
                AccessibilityRotorEntry(paragraph.text, id: paragraph.id)
            }
        }
        .accessibilityRotor("References") {
            ForEach(readableRefs, id: \.id) { ref in
                AccessibilityRotorEntry(ref.text, id: ref.id)
            }
        }
    }

    /// The document folded to the current level: headings with their
    /// first sentences and Marked lines, or fewer — the same measure
    /// as the article. A click on any heading opens every section and
    /// the view stays on the heading clicked; a second click folds
    /// them again.
    private func foldedView(_ paragraphs: [LiquidDoc.Paragraph],
                            annotations: [String: [ResolvedAnnotation]]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: flowSpacing) {
                foldHeader
                Divider()
                ForEach(foldedSegments(paragraphs)) { segment in
                    switch segment {
                    case .heading(let paragraph):
                        Text(rendered(paragraph.text))
                            .font(paragraphFont(paragraph))
                            .foregroundStyle(themeHeading.map(AnyShapeStyle.init)
                                             ?? AnyShapeStyle(.primary))
                            .contentShape(Rectangle())
                            .contextMenu {
                                // The heading's own annotations, and the
                                // section's comments — so a comment under
                                // this fold can be removed right here.
                                menuView(menuEntries(
                                    for: paragraph,
                                    highlights: annotations[paragraph.id] ?? [],
                                    sectionComments: sectionAnnotations(
                                        under: paragraph, annotations: annotations)))
                            }
                            .onTapGesture { toggleFoldSection(paragraph.id) }
                            .help(expandedFold.isEmpty
                                  ? "Open all sections" : "Fold all sections")
                            .id(paragraph.id)
                        // The alternate fold targets — under each
                        // heading, the section's Defined Concepts, the
                        // people it names, or the works it cites, each
                        // a click to its card.
                        if expandedFold.isEmpty {
                            switch foldTarget {
                            case .headings:
                                EmptyView()
                            case .citations:
                                citationsLine(under: paragraph)
                            case .concepts, .names:
                                termsLine(under: paragraph)
                            }
                            // The reader's own layer stays visible in
                            // the overview: the section's highlights
                            // and comments, whatever the fold target.
                            annotationsLine(under: paragraph,
                                            annotations: annotations)
                        }
                    case .run(let run):
                        flow(run, annotations: annotations)
                    }
                }
                referencesSection
            }
            .padding([.horizontal, .bottom], 32).padding(.top, 10)
            .frame(maxWidth: measure, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .accessibilityRotor("Headings") {
            ForEach(headingParagraphs) { paragraph in
                AccessibilityRotorEntry(paragraph.text, id: paragraph.id)
            }
        }
        .accessibilityRotor("References") {
            ForEach(readableRefs, id: \.id) { ref in
                AccessibilityRotorEntry(ref.text, id: ref.id)
            }
        }
    }

    /// The find-fold's page: every heading and the full sentences
    /// carrying the found words, matches highlighted — and every line
    /// a click, leaving the fold and landing the full reading on that
    /// very place.
    private func findFoldView(_ paragraphs: [LiquidDoc.Paragraph],
                              annotations: [String: [ResolvedAnnotation]]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: flowSpacing) {
                foldHeader
                Divider()
                ForEach(paragraphs, id: \.id) { paragraph in
                    Text(inlineText(paragraph,
                                    highlights: annotations[paragraph.id] ?? []))
                        .font(paragraphFont(paragraph))
                        .foregroundStyle(paragraph.heading != nil
                            ? (themeHeading.map(AnyShapeStyle.init)
                               ?? AnyShapeStyle(.primary))
                            : AnyShapeStyle(.primary))
                        .contentShape(Rectangle())
                        .onTapGesture { jumpFromFindFold(to: paragraph.id) }
                        .help("Open the full reading at this place")
                        .id(paragraph.id)
                }
            }
            .padding([.horizontal, .bottom], 32).padding(.top, 10)
            .frame(maxWidth: measure, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    /// A find-fold line clicked: the fold leaves, the full reading
    /// stands, and the view lands on the clicked place — after the new
    /// layout is in, the fold toggles' own measure.
    private func jumpFromFindFold(to paragraphID: String) {
        // Back to the view the fold was opened from — Scroll or
        // Horizontal, never Full Width — at the place clicked.
        let stayed = readerMode != .scroll
        model.restoreModeAfterFold(landingOn: paragraphID)
        withAnimation(ReadingFootBar.modeSwitch) {
            model.readerFindFoldTerm = nil
            model.readerFoldLevel = 0
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            // A view switched back lands through the arriving fragment;
            // only a fold that never left its view scrolls here.
            if stayed { pendingScrollID = paragraphID }
            // The landing shows its matches; two seconds later the
            // orange fades and the reading stands at rest.
            try? await Task.sleep(for: .seconds(2))
            model.requestReaderFindClear()
        }
    }

    /// The section's annotations under its folded heading: each
    /// highlight's quoted words and each comment, a click opening the
    /// section on the very paragraph. The overview keeps the reader's
    /// layer in sight even while the body text is furled.
    @ViewBuilder
    private func annotationsLine(under heading: LiquidDoc.Paragraph,
                                 annotations: [String: [ResolvedAnnotation]]) -> some View {
        let entries = sectionAnnotations(under: heading, annotations: annotations)
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(entries) { entry in
                    Button {
                        expandedFold.insert(heading.id)
                        pendingScrollID = entry.resolution.paragraphID
                    } label: {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: ReaderAnnotationKind.kind(of: entry.annotation)?.systemImage
                                  ?? (entry.annotation.motivation
                                      == WebAnnotation.Motivation.commenting
                                      ? "text.bubble" : "highlighter"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.top, 3)
                            VStack(alignment: .leading, spacing: 1) {
                                if let quote = quotedWords(of: entry) {
                                    Text("“\(quote)”")
                                        .italic()
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                if let note = entry.annotation.body?.value,
                                   !note.isEmpty {
                                    Text(note)
                                        .lineLimit(2)
                                }
                            }
                        }
                        .font(.callout)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Open the section on this annotation")
                }
            }
            .padding(.leading, 4)
        }
    }

    /// The annotations landing anywhere in the section under a heading.
    private func sectionAnnotations(under heading: LiquidDoc.Paragraph,
                                    annotations: [String: [ResolvedAnnotation]])
        -> [ResolvedAnnotation] {
        guard let section = sections.first(where: { $0.heading?.id == heading.id })
        else { return [] }
        return ([heading] + section.paragraphs).flatMap { annotations[$0.id] ?? [] }
    }

    /// The annotated words: what the anchor resolved, else what the
    /// annotation's own quote selector carries.
    private func quotedWords(of entry: ResolvedAnnotation) -> String? {
        if let exact = entry.resolution.exact { return exact }
        for selector in entry.annotation.target.selectors {
            if case .quote(let exact, _, _) = selector, !exact.isEmpty { return exact }
        }
        return nil
    }

    /// The terms a section mentions, as quiet clickable words under
    /// its folded heading — Author's fold-to-glossary and fold-to-names.
    @ViewBuilder
    private func termsLine(under heading: LiquidDoc.Paragraph) -> some View {
        let terms = sectionTerms(under: heading)
        if !terms.isEmpty {
            Text(termsAttributed(terms))
                .font(.callout)
                .padding(.leading, 4)
        }
    }

    /// The works a section cites, under its folded heading — Author's
    /// Citations outline: each cited work one line, title and author
    /// and date, a click opening its card.
    @ViewBuilder
    private func citationsLine(under heading: LiquidDoc.Paragraph) -> some View {
        if let lines = sectionCitationLines(under: heading) {
            Text(lines)
                .font(.callout)
                .padding(.leading, 4)
        }
    }

    private func sectionCitationLines(under heading: LiquidDoc.Paragraph) -> AttributedString? {
        guard let section = sections.first(where: { $0.heading?.id == heading.id })
        else { return nil }
        var seen = Set<String>()
        var out = AttributedString()
        var empty = true
        for paragraph in section.paragraphs {
            for key in citationKeys(in: paragraph.text) where seen.insert(key).inserted {
                guard let line = citationLine(forKey: key) else { continue }
                if !empty { out += AttributedString("\n") }
                out += line
                empty = false
            }
        }
        return empty ? nil : out
    }

    /// The `[cite:key]` tokens a paragraph carries, in order.
    private func citationKeys(in text: String) -> [String] {
        guard text.contains("[cite:"),
              let regex = try? NSRegularExpression(pattern: #"\[cite:([^\]]+)\]"#)
        else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range(at: 1)) }
    }

    /// One cited work as a quiet clickable line: "Title — Author, Year",
    /// linked to its citation card.
    private func citationLine(forKey key: String) -> AttributedString? {
        guard let reference = doc.references.first(where: { $0.id == key })
        else { return nil }
        let record = BibTeXRecord.records(in: reference.bibtex).first
        var parts: [String] = []
        if let title = record?.title, !title.isEmpty { parts.append(title) }
        let credit = [record?.displayAuthors ?? "", record?.year ?? ""]
            .filter { !$0.isEmpty }.joined(separator: ", ")
        if !credit.isEmpty { parts.append(credit) }
        if parts.isEmpty {
            parts.append(reference.citedAs ?? key)
        }
        var line = AttributedString(parts.joined(separator: " \u{2014} "))
        line.foregroundColor = themeDimmed
        let escaped = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
        line.link = URL(string: OrigamiReading.citationScheme + ":" + escaped)
        return line
    }

    private func sectionTerms(under heading: LiquidDoc.Paragraph) -> [LiquidDoc.Concept] {
        guard let section = sections.first(where: { $0.heading?.id == heading.id })
        else { return [] }
        var seen = Set<String>()
        var terms: [LiquidDoc.Concept] = []
        for paragraph in section.paragraphs {
            for concept in OrigamiReading.concepts(in: paragraph, of: doc) {
                let isPerson = concept.tag?.caseInsensitiveCompare("person") == .orderedSame
                guard foldTarget == .names ? isPerson : !isPerson else { continue }
                if seen.insert(concept.id).inserted { terms.append(concept) }
            }
        }
        return terms
    }

    private func termsAttributed(_ terms: [LiquidDoc.Concept]) -> AttributedString {
        var out = AttributedString()
        for (index, concept) in terms.enumerated() {
            if index > 0 {
                var dot = AttributedString("  \u{00B7}  ")
                dot.foregroundColor = themeDimmed
                out += dot
            }
            var term = AttributedString(concept.name)
            term.foregroundColor = themeDimmed
            term.link = URL(string: "origami-conceptcard:" + concept.id)
            out += term
        }
        return out
    }

    /// The folded list split for rendering: each heading stands alone
    /// (clickable), the paragraphs between flow with their stretch
    /// blocks intact.
    private enum FoldedSegment: Identifiable {
        case heading(LiquidDoc.Paragraph)
        case run([LiquidDoc.Paragraph])

        var id: String {
            switch self {
            case .heading(let paragraph): paragraph.id
            case .run(let run): "run-" + (run.first?.id ?? "empty")
            }
        }
    }

    private func foldedSegments(_ paragraphs: [LiquidDoc.Paragraph]) -> [FoldedSegment] {
        var segments: [FoldedSegment] = []
        var run: [LiquidDoc.Paragraph] = []
        for paragraph in paragraphs {
            if paragraph.heading != nil {
                if !run.isEmpty { segments.append(.run(run)); run = [] }
                segments.append(.heading(paragraph))
            } else {
                run.append(paragraph)
            }
        }
        if !run.isEmpty { segments.append(.run(run)) }
        return segments
    }

    /// A click on any folded heading opens every section — the whole
    /// document unfolds in place; a second click folds them all again.
    private func toggleFoldSection(_ headingID: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if expandedFold.isEmpty {
                expandedFold = Set((doc.body ?? []).compactMap {
                    $0.heading != nil ? $0.id : nil
                })
            } else {
                expandedFold = []
            }
        }
        // Land after the new layout is in.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            pendingScrollID = headingID
        }
    }

    /// One fold step in either direction, clamped to the document's
    /// ladder — 0 is fully open. Stepping resets the opened sections.
    private func fold(by delta: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
            foldLevel = min(max(foldLevel + delta, 0), OrigamiReading.maxFoldLevel(of: doc))
            expandedFold = []
        }
    }

    /// A paragraph run with its stretch blocks folded. The `»` toggle
    /// rides inline at the end of the paragraph the stretch follows,
    /// and the opened detail reads as a callout or inline.
    @ViewBuilder
    private func flow(_ paragraphs: [LiquidDoc.Paragraph],
                      annotations: [String: [ResolvedAnnotation]]) -> some View {
        // A contributor's name standing twice under its article's
        // title shows once.
        let hidden = articleBylines.hidden
        let items = OrigamiFlowItem.build(hidden.isEmpty ? paragraphs
                                          : paragraphs.filter { !hidden.contains($0.id) })
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            switch item {
            case .paragraph(let paragraph):
                let trailing: (id: String, run: [LiquidDoc.Paragraph])? = {
                    guard isPlainText(paragraph), index + 1 < items.count,
                          case .stretch(let id, let run) = items[index + 1]
                    else { return nil }
                    return (id, run)
                }()
                paragraphView(paragraph, annotations: annotations[paragraph.id] ?? [],
                              trailingStretch: trailing)
                    .id(paragraph.id)   // the contents and fragments land here
                    // A heading's place on the page, for ↑ and ↓.
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        paragraph.effectiveHeading == nil
                            ? 0 : proxy.frame(in: .named("origamiPage")).minY
                    } action: { top in
                        if paragraph.effectiveHeading != nil {
                            scrollPlace.headingTops[paragraph.id] = top
                        }
                    }
            case .stretch(let id, let run):
                let hosted: Bool = {
                    guard index > 0, case .paragraph(let host) = items[index - 1]
                    else { return false }
                    return isPlainText(host)
                }()
                stretchBlock(id: id, run: run, annotations: annotations, hosted: hosted)
            }
        }
    }

    /// Whether a paragraph is running text — something an inline
    /// stretch toggle can end. Images, tables, and rules are not.
    private func isPlainText(_ paragraph: LiquidDoc.Paragraph) -> Bool {
        paragraph.tableID == nil && paragraph.text != "---"
            && LiquidDoc.imageReference(in: paragraph.text) == nil
    }

    /// One stretchtext block's detail. Its toggle lives inline in the
    /// host paragraph; only a stretch with no text before it (rare)
    /// gets a toggle of its own here.
    @ViewBuilder
    private func stretchBlock(id: String, run: [LiquidDoc.Paragraph],
                              annotations: [String: [ResolvedAnnotation]],
                              hosted: Bool) -> some View {
        let isOpen = openStretch.contains(id)
        if !hosted {
            Button {
                toggleStretch(id)
            } label: {
                Text(isOpen ? "\u{2039}" : "\u{00BB}")
                    .font(.callout.bold())
                    .foregroundStyle(themeText.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
            }
            .buttonStyle(.plain)
            .help(isOpen ? "Close the stretchtext" : "Open the stretchtext")
        }
        // Inline display continues in the host paragraph itself, no
        // break — the block below only renders for callout (or for a
        // hostless stretch, which has no line to continue).
        if isOpen, !(hosted && stretchDisplay == .inline) {
            let content = VStack(alignment: .leading, spacing: 14) {
                ForEach(run) { paragraph in
                    paragraphView(paragraph, annotations: annotations[paragraph.id] ?? [],
                                  closeStretch: (id, paragraph.id == run.last?.id))
                }
            }
            switch stretchDisplay {
            case .callout:
                content
                    .padding(.leading, 14)
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(.tertiary)
                            .frame(width: 3)
                    }
            case .inline:
                content
            }
        }
    }

    private func toggleStretch(_ id: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if openStretch.contains(id) {
                openStretch.remove(id)
            } else {
                openStretch.insert(id)
            }
        }
    }

    /// The document by its structure: sections fold under their headings.
    private func outlineView(_ annotations: [String: [ResolvedAnnotation]]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                Divider()
                ForEach(sections) { section in
                    if let heading = section.heading {
                        DisclosureGroup(isExpanded: expansion(of: section)) {
                            VStack(alignment: .leading, spacing: 14) {
                                flow(section.paragraphs, annotations: annotations)
                            }
                            .padding(.top, 8)
                        } label: {
                            Text(inkedLinks(in: rendered(heading.text),
                                            ink: themeHeading ?? .primary))
                                .font(headingFont(level: section.level))
                                // A Part centred (11 Dec 2026).
                                .multilineTextAlignment(heading.isPart ? .center : .leading)
                                .frame(maxWidth: .infinity, alignment: heading.isPart ? .center : .leading)
                                .foregroundStyle(themeHeading.map(AnyShapeStyle.init)
                                                 ?? AnyShapeStyle(.primary))
                                .greyedOut(selectionMode != nil) { selectionMode = nil }
                                .dimmedForStretch(stretchFocus)
                        }
                        .id(heading.id)
                    } else {
                        flow(section.paragraphs, annotations: annotations)
                    }
                }
                referencesSection
            }
            .padding([.horizontal, .bottom], 32).padding(.top, 10)
            .frame(maxWidth: measure, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .accessibilityRotor("Headings") {
            ForEach(headingParagraphs) { paragraph in
                AccessibilityRotorEntry(paragraph.text, id: paragraph.id)
            }
        }
        .accessibilityRotor("References") {
            ForEach(readableRefs, id: \.id) { ref in
                AccessibilityRotorEntry(ref.text, id: ref.id)
            }
        }
    }

    /// Horizontal — the document as pages side by side: a spread of two
    /// at least, a page more for every 460 points the window offers.
    private func horizontalView(_ annotations: [String: [ResolvedAnnotation]]) -> some View {
        let pages = horizontalPages
        let shown = horizontalPageCount(width: horizontalViewWidth,
                                        sections: pages.count)
        let index = min(max(focusIndex, 0), max(pages.count - 1, 0))
        // The paragraphs of the spread on screen, so a margin note can
        // find its own — and so a note belonging to a page that has
        // been turned stands aside rather than hanging over the columns
        // at the place it had on the page it came from.
        let onScreen = Set(
            (index..<min(index + shown, pages.count))
                .flatMap { pages[$0] }
                .flatMap { section in
                    (section.heading.map { [$0.id] } ?? []) + section.paragraphs.map(\.id)
                })
        return VStack(spacing: 0) {
            if pages.isEmpty {
                ContentUnavailableView("Nothing to Read", systemImage: "doc.text",
                                       description: Text("This document has no body."))
            } else {
                // The notes stand over the columns in the page's own
                // coordinate space, exactly as they do on the flowing
                // page: each beside the paragraph it was written on,
                // wherever that paragraph is now. Both the layer and
                // the space were missing here, so a note simply never
                // appeared in Horizontal — the anchoring itself was
                // right all along.
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        ForEach(0..<shown, id: \.self) { offset in
                            Group {
                                if index + offset < pages.count {
                                    focusColumn(pages[index + offset],
                                                annotations: annotations,
                                                closesBook: index + offset == pages.count - 1)
                                } else {
                                    Color.clear.frame(maxWidth: .infinity)
                                }
                            }
                            if offset < shown - 1 { Divider() }
                        }
                    }
                    marginNotesLayer(laidOut: onScreen)
                }
                .coordinateSpace(name: "origamiPage")
                Divider()
                HStack {
                    // ← and → move one panel at a time; ↑ and ↓ jump to
                    // the previous or next article (top-level heading),
                    // which then opens the spread at the left.
                    Button {
                        turnPages(by: -1)
                    } label: {
                        Label("Previous", systemImage: "chevron.left")
                    }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(index == 0)
                    .help("Back one panel (←)")

                    Button {
                        jumpToArticle(forward: false, in: pages, from: index)
                    } label: {
                        Label("Previous Article", systemImage: "chevron.up")
                    }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.upArrow, modifiers: [])
                    .disabled(articleStart(forward: false, in: pages, from: index) == nil)
                    .help("Previous article or top-level heading (↑)")

                    Spacer()
                    Text(pageLabel(pages: pages, index: index, shown: shown))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()

                    Button {
                        jumpToArticle(forward: true, in: pages, from: index)
                    } label: {
                        Label("Next Article", systemImage: "chevron.down")
                    }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.downArrow, modifiers: [])
                    .disabled(articleStart(forward: true, in: pages, from: index) == nil)
                    .help("Next article or top-level heading (↓)")

                    Button {
                        turnPages(by: 1)
                    } label: {
                        Label("Next", systemImage: "chevron.right")
                    }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(index + shown >= pages.count)
                    .help("Forward one panel (→)")

                    Divider().frame(height: 14)
                    pageBarTypeControls
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
        }
        // The page count follows the reading area's width.
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            horizontalViewWidth = width
        }
    }

    /// Focus — one section alone on the page, to help the reading
    /// settle. Previous/Next (and the arrow keys) move a section at a
    /// time; the section scrolls within itself.
    private func focusView(_ annotations: [String: [ResolvedAnnotation]]) -> some View {
        let pages = horizontalPages
        let index = min(max(focusIndex, 0), max(pages.count - 1, 0))
        return VStack(spacing: 0) {
            if pages.isEmpty {
                ContentUnavailableView("Nothing to Read", systemImage: "doc.text",
                                       description: Text("This document has no body."))
            } else {
                // Content area — switches between modes
                if showsRSVP {
                    rsvpOverlay
                } else if paragraphMode {
                    paragraphDisplay
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if sentenceMode {
                    sentenceDisplay
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    focusColumn(pages[index], annotations: annotations,
                                closesBook: index == pages.count - 1)
                        // The page's room, which its pages are sized to.
                        .onGeometryChange(for: CGSize.self) { proxy in
                            proxy.size
                        } action: { size in
                            focusAreaSize = size
                        }
                }
                // Nav bar — always present so controls are always reachable
                Divider()
                HStack {
                    Button {
                        turnPages(by: -1)
                    } label: {
                        Label("Previous", systemImage: "chevron.left")
                    }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(index == 0 || sentenceMode || paragraphMode || showsRSVP)

                    // ↑ and ↓ the previous or next level 1 heading, as
                    // in Spread and Scroll.
                    Button {
                        jumpToArticle(forward: false, in: pages, from: index)
                    } label: {
                        Label("Previous Article", systemImage: "chevron.up")
                    }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.upArrow, modifiers: [])
                    .disabled(articleStart(forward: false, in: pages, from: index) == nil
                              || sentenceMode || paragraphMode || showsRSVP)
                    .help("Previous article or top-level heading (↑)")

                    Spacer()
                    // Focus's options in the bar's middle, where the
                    // book's name and page stood (Frode, 21 Nov 2026) —
                    // the row they had above the bar given back to the
                    // page.
                    focusOptionsBar
                    Spacer()

                    Button {
                        jumpToArticle(forward: true, in: pages, from: index)
                    } label: {
                        Label("Next Article", systemImage: "chevron.down")
                    }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.downArrow, modifiers: [])
                    .disabled(articleStart(forward: true, in: pages, from: index) == nil
                              || sentenceMode || paragraphMode || showsRSVP)
                    .help("Next article or top-level heading (↓)")

                    Button {
                        turnPages(by: 1)
                    } label: {
                        Label("Next", systemImage: "chevron.right")
                    }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(index >= pages.count - 1 || sentenceMode || paragraphMode || showsRSVP)

                    Divider().frame(height: 14)
                    pageBarTypeControls
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
        }
        // A new section: the fade starts at its top again.
        .onChange(of: focusIndex) { fadePoint = nil }
    }

    /// The sections visible in the current reading mode — used to scope
    /// Read Aloud to what is on screen rather than the whole document.
    private var currentReadingSections: [OrigamiSection]? {
        let mode = readerMode
        guard mode == .horizontal || mode == .focus else { return nil }
        let pages = horizontalPages
        let idx = min(max(focusIndex, 0), max(pages.count - 1, 0))
        return idx < pages.count ? pages[idx].flatMap { [$0] } : nil
    }

    /// The pages Horizontal lays side by side — and the pages Focus,
    /// RSVP, Sentence and Paragraph modes walk: one semantic section
    /// each (heading + its paragraphs).
    ///
    /// By the one shared rule (`OrigamiReading.horizontalColumns`),
    /// which visionOS reads from too, so there is a single Horizontal
    /// in the app rather than one per platform. New with the sharing: a
    /// section longer than a page carries on into the next, which is
    /// what makes these views mean anything for a transcript or a
    /// letter — reading with few headings used to be one page as long
    /// as the document.
    private var horizontalPages: [[OrigamiSection]] {
        pages(forMode: readerMode)
    }

    /// Spread's pages are its columns; Focus's are as many words as its
    /// page holds on this screen — one column's worth of a page wasted
    /// most of a full screen.
    private func pages(forMode mode: EPUBReaderMode) -> [[OrigamiSection]] {
        layoutCache.pages(for: doc, wordsPerPage: wordsPerPage(for: mode))
    }

    private func wordsPerPage(for mode: EPUBReaderMode) -> Int {
        mode == .focus ? focusWordsPerPage : OrigamiReading.wordsPerColumn
    }

    /// A new page size (into or out of Focus, a resize, a new text
    /// size): the page that held the first words on screen stays on
    /// screen — page numbers mean different places at different sizes.
    private func keepPlace(fromBudget old: Int, to new: Int) {
        let before = layoutCache.pages(for: doc, wordsPerPage: old)
        guard !before.isEmpty else { return }
        let page = before[min(max(focusIndex, 0), before.count - 1)]
        guard let first = page.first?.heading?.id ?? page.first?.paragraphs.first?.id else { return }
        let after = layoutCache.pages(for: doc, wordsPerPage: new)
        if let index = after.firstIndex(where: { page in
            page.contains { $0.heading?.id == first || $0.paragraphs.contains { $0.id == first } }
        }), index != focusIndex {
            focusIndex = index
        }
    }

    /// The words a Focus page holds: its lines (the area's height over
    /// the body's line height, spacing included) times the words in a
    /// line (the column's width over the body font's own average word),
    /// less about a quarter for paragraph gaps, headings and longer
    /// words than the sample's, so a page rarely needs scrolling — and
    /// with Step on, whose sentences each take fresh lines and a half
    /// line between, less again. Checked against a full screen of FoT
    /// Vol 1 (21 Nov 2026): about 650 words fit. In steps of 25, so a
    /// resize settles; never less than a Spread column.
    private var focusWordsPerPage: Int {
        guard focusAreaSize.width > 0, focusAreaSize.height > 0 else {
            return OrigamiReading.wordsPerColumn
        }
        let font = NSFont(name: bodyFontName, size: max(NSFont.preferredFont(forTextStyle: .body).pointSize
                                                         + CGFloat(fontDelta + 1), 8))
            ?? NSFont.preferredFont(forTextStyle: .body)
        let sample = "the reading of a page in focus is quiet and whole "
        let sampleWidth = (sample as NSString).size(withAttributes: [.font: font]).width
        let wordWidth = max(sampleWidth / 11, 1)
        let lineHeight = ceil(font.ascender - font.descender + font.leading) + CGFloat(lineSpacing * 2)
        let columnWidth = min(focusAreaSize.width - 80,
                              windowState.isFullScreen ? measure : 560)
        let lines = (focusAreaSize.height - 80) / max(lineHeight, 1)
        let fill = focusStep ? 0.45 : 0.73
        let words = Double(lines * columnWidth / wordWidth) * fill
        let stepped = Int(words / 25) * 25
        return max(stepped, OrigamiReading.wordsPerColumn)
    }

    /// Pages across the width: two at least, a page more for every 460
    /// points, never more pages than sections.
    private func horizontalPageCount(width: CGFloat, sections: Int) -> Int {
        guard sections > 0 else { return 1 }
        guard width > 0 else { return min(2, sections) }
        return min(max(Int(width / 460), 2), sections)
    }

    /// One arrow key in Scroll: ↓ and ↑ a screen on or back (a line kept,
    /// as Page Down does); → and ← to the next or previous heading of the
    /// top two levels present — or the top
    /// of the page when no heading stands higher.
    private func scrollStep(keyCode: UInt16) {
        let place = scrollPlace
        if keyCode == 125 || keyCode == 126 {
            let screen = max(place.height - 40, 40)
            let y = max(place.offset + (keyCode == 125 ? screen : -screen), 0)
            withAnimation(.easeInOut(duration: 0.2)) {
                scrollPosition.scrollTo(y: y)
            }
            return
        }
        // Stops at the top two levels present — each article's title and
        // its sections (Frode, 22 Nov 2026).
        // Parts (level 0) are stops too, above the two levels.
        let headings = (doc.body ?? []).filter { $0.effectiveHeading != nil }
        let levels = Set(headings.compactMap(\.effectiveHeading).filter { $0 > 0 }).sorted()
        guard !levels.isEmpty else { return }
        let deepest = levels[min(1, levels.count - 1)]
        let tops = headings
            .filter { ($0.effectiveHeading ?? .max) <= deepest }
            .compactMap { paragraph in place.headingTops[paragraph.id].map { (paragraph.id, $0) } }
        let target = keyCode == 124
            ? tops.first { $0.1 > place.offset + 8 }
            : tops.last { $0.1 < place.offset - 8 }
        if let target {
            pendingScrollID = target.0
        } else if keyCode == 123 {
            withAnimation(.easeInOut(duration: 0.2)) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
    }

    /// Panels forward or back, clamped to the document.
    private func turnPages(by delta: Int) {
        let count = horizontalPages.count
        guard count > 0 else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            focusIndex = min(max(focusIndex + delta, 0), count - 1)
        }
    }

    /// The panel where the next (or previous) article begins: the
    /// nearest panel carrying a heading at the document's top level —
    /// level 1 in nearly every book, the shallowest level present in
    /// one whose producer started at h2.
    private func articleStart(forward: Bool, in pages: [[OrigamiSection]], from index: Int) -> Int? {
        // Parts (level 0) are not articles: their chapters are.
        let levels = pages.flatMap { $0 }.compactMap { $0.heading?.effectiveHeading }.filter { $0 > 0 }
        guard let top = levels.min() else { return nil }
        func opensArticle(_ page: Int) -> Bool {
            pages[page].contains { $0.heading?.effectiveHeading == top }
        }
        if forward {
            guard index + 1 < pages.count else { return nil }
            return (index + 1..<pages.count).first(where: opensArticle)
        }
        guard index > 0 else { return nil }
        return (0..<index).last(where: opensArticle)
    }

    /// Turns so the next (or previous) article stands in the leftmost
    /// panel, its pages following to the right.
    private func jumpToArticle(forward: Bool, in pages: [[OrigamiSection]], from index: Int) {
        guard let target = articleStart(forward: forward, in: pages, from: index) else { return }
        withAnimation(.easeInOut(duration: 0.2)) { focusIndex = target }
    }

    /// "Introduction — 3–5 of 12": the spread's place in the whole.
    private func pageLabel(pages: [[OrigamiSection]], index: Int, shown: Int) -> String {
        // The document's own name on the bar — the section headings
        // already stand at the top of every page.
        let count = pages.count
        let last = min(index + shown, count)
        let title = doc.title
        if last - index <= 1 {
            return "\(title) — \(index + 1) of \(count)"
        }
        return "\(title) — \(index + 1)–\(last) of \(count)"
    }

    /// One Horizontal page: its section — with any bodyless headings
    /// that ride above it, stacked without a break.
    private func focusColumn(_ page: [OrigamiSection],
                             annotations: [String: [ResolvedAnnotation]],
                             closesBook: Bool = false) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(page) { section in
                    if let heading = section.heading {
                        Text(rendered(heading.text))
                            .font(headingFont(level: section.level))
                            .foregroundStyle(themeHeading.map(AnyShapeStyle.init)
                                             ?? AnyShapeStyle(.primary))
                            // A fade on: the heading fades with the rest.
                            .opacity(focusFadeOn ? ParagraphFade.faintAlpha : 1)
                            // Double-clicked in Focus: out to Scroll at
                            // this heading, as Author's Focus leaves.
                            .onTapGesture(count: 2) {
                                if readerMode == .focus { leaveFocus(atHeading: heading.id) }
                            }
                            .greyedOut(selectionMode != nil) { selectionMode = nil }
                            .dimmedForStretch(stretchFocus)
                            .id(heading.id)
                        if let byline = articleBylines.added[heading.id] {
                            // Eight below the heading: the column's own
                            // spacing is 20, so the byline draws up to it.
                            bylineText(byline)
                                .padding(.top, -12)
                        }
                    }
                    flow(section.paragraphs, annotations: annotations)
                }
                if closesBook {
                    referencesSection
                }
            }
            .padding(40)
            .frame(maxWidth: windowState.isFullScreen ? measure : 560,
                   alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    /// Speaker-labelled turns; a document without speakers reads as flow.
    private func transcriptView(_ annotations: [String: [ResolvedAnnotation]]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                Divider()
                ForEach(turns) { turn in
                    VStack(alignment: .leading, spacing: 8) {
                        if let speaker = turn.speaker {
                            Text(speaker)
                                .font(.headline)
                                .foregroundStyle(.tint)
                        }
                        flow(turn.paragraphs, annotations: annotations)
                    }
                    .padding(.leading, turn.speaker == nil ? 0 : 12)
                    .overlay(alignment: .leading) {
                        if turn.speaker != nil {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(.tertiary)
                                .frame(width: 3)
                        }
                    }
                }
                referencesSection
            }
            .padding([.horizontal, .bottom], 32).padding(.top, 10)
            .frame(maxWidth: measure, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    /// Consecutive paragraphs by the same speaker, one turn.
    private struct Turn: Identifiable {
        let speaker: String?
        let paragraphs: [LiquidDoc.Paragraph]
        var id: String { paragraphs.first?.id ?? "turn" }
    }

    private var turns: [Turn] {
        var turns: [Turn] = []
        var speaker: String?
        var run: [LiquidDoc.Paragraph] = []
        for paragraph in doc.body ?? [] {
            if paragraph.speaker != speaker, !run.isEmpty {
                turns.append(Turn(speaker: speaker, paragraphs: run))
                run = []
            }
            speaker = paragraph.speaker
            run.append(paragraph)
        }
        if !run.isEmpty { turns.append(Turn(speaker: speaker, paragraphs: run)) }
        return turns
    }

    // MARK: - Header and shared pieces

    /// An outline's head: the paper's title alone — the authors,
    /// venue, rights and cover belong to the full reading, not to a fold
    /// that is all structure.
    private var foldHeader: some View {
        Text(doc.title)
            .font(Font.custom(headingFontName,
                              size: max(NSFont.preferredFont(forTextStyle: .largeTitle).pointSize
                                        + fontDelta - 1, 8)))
            .foregroundStyle(themeHeading.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            // A book opens on its cover, when the EPUB carried one.
            if let cover = coverImage {
                Image(nsImage: cover)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(radius: 3, y: 1)
                    .padding(.bottom, 12)
            }
            Text(doc.title)
                .font(Font.custom(headingFontName,
                                  size: max(NSFont.preferredFont(forTextStyle: .largeTitle).pointSize
                                            + fontDelta - 1, 8)))
                .foregroundStyle(themeHeading.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
            if authorDetailsStated {
                // The paper states who each author is — affiliation,
                // email, ORCID — so each gets a line of their own, the
                // ORCID written out and live, as a printed paper has it.
                ForEach(doc.authors, id: \.self) { name in
                    authorLine(name)
                }
                Text([doc.publication ?? "", doc.listedDateText]
                        .filter { !$0.isEmpty }
                        .joined(separator: " \u{00B7} "))
                    .font(.subheadline)
                    .foregroundStyle(themeDimmed.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
            } else {
                Text("\(doc.displayAuthor) \u{00B7} \(doc.listedDateText)")
                    .font(.headline)
                    .foregroundStyle(themeDimmed.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
            }
            if let rights = doc.license, !rights.isEmpty {
                Text(rights)
                    .font(.caption)
                    .foregroundStyle(themeDimmed.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            // The printed colophon's self-citation agrees with the
            // metadata (§8.4): the citation is the publisher's own. A
            // disagreement is reported in the notice strip above.
            if let record = model.epubRecord(forAddress: doc.id),
               model.cachedColophonCheck(for: record)?.verified == true {
                Label("Citation verified against the colophon", systemImage: "checkmark.seal")
                    .font(.caption)
                    .foregroundStyle(themeDimmed.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
            }
            HStack(spacing: 12) {
                documentAnnotationPill
                seedSharePill
                if sections.count > 1 {
                    Label("\(sections.count) sections", systemImage: "list.bullet.indent")
                }
                if !doc.references.isEmpty {
                    Label("\(doc.references.count) references",
                          systemImage: "list.bullet.rectangle")
                }
                if !doc.concepts.isEmpty {
                    Label("\(doc.concepts.count) concepts", systemImage: "lightbulb")
                }
            }
            .font(.caption)
            .foregroundStyle(themeDimmed.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
        }
        .greyedOut(selectionMode != nil) { selectionMode = nil }
        .dimmedForStretch(stretchFocus)
    }

    /// Whether the paper states anything about its authors beyond their
    /// names — the header then gives each author a line of their own.
    private var authorDetailsStated: Bool {
        !doc.authors.isEmpty
            && !(doc.authorORCIDs.isEmpty && doc.authorEmails.isEmpty
                 && doc.authorAffiliations.isEmpty)
    }

    /// One author as the paper states them: the name, then affiliation,
    /// email and ORCID — the last two live.
    private func authorLine(_ name: String) -> some View {
        let dim = themeDimmed.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary)
        return VStack(alignment: .leading, spacing: 1) {
            Text(name)
                .font(.headline)
                .foregroundStyle(dim)
            HStack(spacing: 6) {
                if let affiliation = doc.authorAffiliations[name]
                    ?? (doc.authors.count == 1 ? doc.affiliations.first : nil) {
                    Text(affiliation)
                }
                if let email = doc.authorEmails[name],
                   let url = URL(string: "mailto:\(email)") {
                    Link(email, destination: url)
                }
                if let orcid = doc.authorORCIDs[name],
                   let url = URL(string: "https://orcid.org/\(orcid)") {
                    Link("ORCID \(orcid)", destination: url)
                }
            }
            .font(.subheadline)
            .foregroundStyle(dim)
        }
    }

    /// Whether the whole-document note is written — the menu words
    /// (Add vs Edit) and the pill's fill both ask.
    private var documentNoteWritten: Bool {
        !(model.documentAnnotation(forAddress: doc.id)?.body?.value ?? "").isEmpty
    }

    /// The reading's own background menu: the note on the whole
    /// document — Add while none is written, Edit once one is — and
    /// Share to Seed when the document came from a space and a note
    /// stands to share.
    @ViewBuilder private var documentNoteMenuItems: some View {
        // The whole document cited, as the list's own Copy to Cite does.
        Button("Copy to Cite", systemImage: "quote.opening") {
            if let record = model.epubRecord(forAddress: doc.id) {
                model.copyCitation(book: record)
            } else {
                model.copyCitation(doc: doc)
            }
        }
        // Always offered: a book without a map says so in the sheet.
        Button("Show Author\u{2019}s Map", systemImage: "map") {
            showsAuthoredMap = true
        }
        Button("Equations\u{2026}", systemImage: "function") {
            showsEquations = true
        }
        Button("Book Information\u{2026}", systemImage: "info.circle") {
            showsBookInfo = true
        }
        Divider()
        Button(documentNoteWritten ? "Edit Note…" : "Add Note…",
               systemImage: "square.and.pencil") {
            showsDocumentAnnotation = true
        }
        if doc.sourceURL.flatMap(HypermediaAddress.parse) != nil, documentNoteWritten {
            Button("Share to Seed", systemImage: "paperplane") {
                Task { await model.shareDocumentAnnotationToSeed(for: doc) }
            }
        }
    }

    /// The pill opening the whole-document annotation: an outlined
    /// "Annotate" while none is written, a filled "Annotation" once
    /// one is — the line the book lists show under the author's name.
    private var documentAnnotationPill: some View {
        let written = model.documentAnnotation(forAddress: doc.id)?.body?.value ?? ""
        return Button {
            showsDocumentAnnotation = true
        } label: {
            Text(written.isEmpty ? "Annotate" : "Annotation")
                .font(.caption)
                .padding(.horizontal, 9)
                .padding(.vertical, 2)
                .foregroundStyle(written.isEmpty
                                 ? AnyShapeStyle(.secondary)
                                 : AnyShapeStyle(Color.white))
                .background(Capsule().fill(written.isEmpty ? Color.clear : Color.accentColor))
                .overlay {
                    if written.isEmpty {
                        Capsule().strokeBorder(.secondary.opacity(0.6))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(written.isEmpty
              ? "Annotate the document as a whole"
              : "“\(written)” — click to edit")
    }

    /// Share the written annotation to the document's Seed space —
    /// offered only on documents that came from one (their sourceURL is
    /// the hm:// address), once an annotation stands to share.
    @ViewBuilder private var seedSharePill: some View {
        if doc.sourceURL.flatMap(HypermediaAddress.parse) != nil,
           let note = model.documentAnnotation(forAddress: doc.id)?.body?.value,
           !note.isEmpty {
            Button {
                Task { await model.shareDocumentAnnotationToSeed(for: doc) }
            } label: {
                Label("Share to Seed", systemImage: "paperplane")
            }
            .buttonStyle(.plain)
            .help("Post this annotation as your comment on the document's space")
        }
    }

    /// The reference list closing the reading, numbered as the body's
    /// citations count them — the end-of-paper review the reader is
    /// owed, in every style. (The Faithful view prints the page's own
    /// References section.)
    @ViewBuilder private var referencesSection: some View {
        if !doc.references.isEmpty {
            Divider()
                .padding(.top, 12)
            Text("References")
                .font(headingFont(level: 1))
                .foregroundStyle(themeHeading.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
                .id("references")
            let rowFont = Font.custom(
                bodyFontName,
                size: max(NSFont.preferredFont(forTextStyle: .body).pointSize + fontDelta - 2, 8))
            ForEach(Array(OrigamiReading.readableReferences(of: doc).enumerated()),
                    id: \.element.id) { index, reference in
                Text("[\(index + 1)] \(reference.text)")
                    .font(rowFont)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The EPUB's cover: the one its package declares, else an imported
    /// asset whose id, file name, or alt says "cover".
    private var coverImage: NSImage? {
        if let declared = model.declaredCover(inUnpackedFolder: doc.fileURL) { return declared }
        let asset = doc.assets.first { asset in
            asset.id.localizedCaseInsensitiveContains("cover")
                || asset.filename.localizedCaseInsensitiveContains("cover")
                || asset.alt?.localizedCaseInsensitiveContains("cover") == true
        }
        return asset?.data.flatMap(NSImage.init(data:))
    }

    private func headingFont(level: Int) -> Font {
        Font.custom(headingFontName, size: headingPointSize(level: level))
    }

    private func expansion(of section: OrigamiSection) -> Binding<Bool> {
        Binding(get: { !collapsed.contains(section.id) },
                set: { open in
                    if open { collapsed.remove(section.id) }
                    else { collapsed.insert(section.id) }
                })
    }

    /// What the reader has done to the view right now — the style, the
    /// outline sections folded closed, the stretchtext opened, the
    /// focused section. Copied citations carry this.
    private var viewState: OrigamiViewState {
        var focusSectionID: String?
        let pages = horizontalPages
        if readerMode == .horizontal || readerMode == .focus, !pages.isEmpty {
            let index = min(max(focusIndex, 0), pages.count - 1)
            focusSectionID = pages[index].first?.heading?.id
        }
        let style: OrigamiReadingStyle = switch readerMode {
        case .outline: .outline
        case .transcript: .transcript
        case .horizontal, .focus: .focus
        case .faithful, .scroll: .article
        }
        return OrigamiViewState(
            style: style,
            closedSections: readerMode == .outline ? collapsed.sorted() : [],
            openStretch: openStretch.sorted(),
            focusSectionID: focusSectionID)
    }

    /// Every annotation on the document, re-anchored through the selector
    /// ladder and grouped by the paragraph it lands on.
    private var resolvedByParagraph: [String: [ResolvedAnnotation]] {
        // The model resolves (and caches) the whole sidecar — fuzzy
        // re-anchoring included; orphans simply land nowhere here and
        // wait, marked, in the Annotations shelf.
        var map: [String: [ResolvedAnnotation]] = [:]
        for entry in model.resolvedAnnotations(for: doc) {
            guard let resolution = entry.resolution else { continue }
            // A float is a slip (and a room card), never highlight ink
            // — its quote selector is an anchor, not a marking.
            guard entry.annotation.float == nil else { continue }
            // Nor does a comment ink a heading: a section's name painted
            // in comment yellow reads as a marking OF the heading, and
            // the words of a heading are the document's structure, not a
            // passage to mark. It stands as a slip in the gutter instead
            // (see `headingComments`).
            guard !isHeadingComment(entry.annotation, at: resolution.paragraphID)
            else { continue }
            map[resolution.paragraphID, default: []]
                .append(ResolvedAnnotation(annotation: entry.annotation,
                                           resolution: resolution))
        }
        return map
    }

    /// Whether this is a reader's comment that landed on a heading.
    private func isHeadingComment(_ annotation: WebAnnotation,
                                  at paragraphID: String) -> Bool {
        guard annotation.motivation == WebAnnotation.Motivation.commenting,
              annotation.body?.value.isEmpty == false else { return false }
        return (doc.body ?? []).first { $0.id == paragraphID }?
            .effectiveHeading != nil
    }

    /// Comments that landed on a heading, with the heading they name —
    /// shown as slips beside it rather than as ink upon it. Old ones
    /// included: a document whose headings are already yellow reads
    /// right the moment this ships, with nothing rewritten in the
    /// sidecar (the anchor is still the comment's provenance).
    private var headingComments: [(annotation: WebAnnotation, paragraphID: String)] {
        model.resolvedAnnotations(for: doc).compactMap { entry in
            guard let resolution = entry.resolution,
                  entry.annotation.float == nil,
                  isHeadingComment(entry.annotation, at: resolution.paragraphID)
            else { return nil }
            return (entry.annotation, resolution.paragraphID)
        }
    }

    /// Where a slip with no standing place of its own goes: the gutter
    /// beside the block it names, clear of the column — the same spot a
    /// freshly lifted quote takes.
    private func gutterPosition(besideParagraph paragraphID: String,
                                text: String) -> CGPoint? {
        let placement = liftPlacement(for: paragraphID, quote: text)
        guard let near = placement.near, let frame = paragraphFrames[near] else {
            return nil
        }
        return CGPoint(x: frame.minX + placement.dx, y: frame.minY + placement.dy)
    }

    // MARK: - One paragraph

    /// One body element: a heading, a rule, an image from the asset pool, a
    /// table's live grid, or a text paragraph with its inline markdown
    /// rendered, highlights painted, comments beneath — and the reader's
    /// chosen context menu.
    @ViewBuilder
    private func paragraphView(_ paragraph: LiquidDoc.Paragraph,
                               annotations: [ResolvedAnnotation],
                               trailingStretch: (id: String, run: [LiquidDoc.Paragraph])? = nil,
                               closeStretch: (id: String, isLast: Bool)? = nil)
        -> some View {
        if let mode = selectionMode, mode.paragraphID == paragraph.id {
            SelectionModeView(mode: mode, font: paragraphFont(paragraph)) {
                selectionMode = nil
            }
        } else {
            standardParagraphView(paragraph, annotations: annotations,
                                  trailingStretch: trailingStretch,
                                  closeStretch: closeStretch)
                .greyedOut(selectionMode != nil) { selectionMode = nil }
        }
    }

    @ViewBuilder
    private func standardParagraphView(_ paragraph: LiquidDoc.Paragraph,
                                       annotations: [ResolvedAnnotation],
                                       trailingStretch: (id: String, run: [LiquidDoc.Paragraph])? = nil,
                                       closeStretch: (id: String, isLast: Bool)? = nil)
        -> some View {
        let inlineOpenHost = trailingStretch.map {
            openStretch.contains($0.id) && stretchDisplay == .inline
        } ?? false
        let dim = stretchFocus && closeStretch == nil && !inlineOpenHost
        if let dataset = LiquidDoc.datasetReference(in: paragraph.text) {
            // A dataset (4 Dec 2026): its card, opening every row.
            MacDatasetCard(figure: dataset, doc: doc)
                .dimmedForStretch(dim)
        } else if let modelRef = LiquidDoc.modelReference(in: paragraph.text) {
            // A 3D figure: the poster the writer framed, and — on a
            // double-click, as an image opens in its own window — the
            // model itself with what the document states about it.
            OrigamiModelView(path: modelRef.path, alt: modelRef.alt,
                             posterID: modelRef.posterID, doc: doc)
                .onTapGesture(count: 2) {
                    modelSheetTarget = ModelSheetTarget(figure: modelRef)
                }
                .help("Double-click for the model, its name and its size")
                .dimmedForStretch(dim)
        } else if let image = LiquidDoc.imageReference(in: paragraph.text),
           let asset = doc.assets.first(where: { $0.id == image.id }),
           asset.linkURL != nil {
            // A figure made from a view: its click opens the view, so
            // the figure window is its double-click and its menu.
            OrigamiAssetView(
                asset: asset,
                fallback: OrigamiAssetView.imageCitation(after: paragraph, in: doc),
                doc: doc,
                onShowImage: { openFigureWindow(paragraphID: paragraph.id) })
                .dimmedForStretch(dim)
        } else if let image = LiquidDoc.imageReference(in: paragraph.text),
           let asset = doc.assets.first(where: { $0.id == image.id }) {
            // A citable figure (an Interatlas screenshot carrying its
            // View Citation in the PNG itself) answers a click with
            // the record and Open Source; a plain image just stands.
            OrigamiAssetView(
                asset: asset,
                fallback: OrigamiAssetView.imageCitation(after: paragraph, in: doc),
                doc: doc)
                // Any image lifts into its own window on a double-click,
                // the same window a figure jump opens.
                .onTapGesture(count: 2) {
                    openFigureWindow(paragraphID: paragraph.id)
                }
                .dimmedForStretch(dim)
        } else if let tableID = paragraph.tableID,
                  let table = doc.tables.first(where: { $0.identifier == tableID }) {
            // A live table from the document's pool — a clean grid,
            // its header ruled off — never the pipe-text stand-in.
            OrigamiTableView(table: table)
                .contextMenu {
                    menuView(menuEntries(for: paragraph, highlights: []))
                }
                .dimmedForStretch(dim)
        } else if paragraph.tableID != nil {
            // The pool lost this table: the paragraph's own pipe-text
            // stands in, plainly marked as such.
            Text(paragraph.text)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(themeText.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                .contextMenu {
                    menuView(menuEntries(for: paragraph, highlights: []))
                }
                .dimmedForStretch(dim)
        } else if let code = OrigamiReading.fencedCode(in: paragraph.text) {
            // A code block, as the page prints it: monospace in a
            // quiet box, whitespace exactly as written.
            Text(code)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(themeText.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                .contextMenu {
                    menuView(menuEntries(for: paragraph, highlights: []))
                }
                .dimmedForStretch(dim)
        } else if let tex = OrigamiMath.displayTeX(in: paragraph.text) {
            // A display equation, centred as the page sets it: its
            // readable words, since this view draws no MathML.
            Text(OrigamiMath.readableTeX(tex))
                .font(.system(.body, design: .serif))
                .foregroundStyle(themeText.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
                .textSelection(.enabled)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 6)
                .contextMenu {
                    menuView(menuEntries(for: paragraph, highlights: []))
                }
                .dimmedForStretch(dim)
        } else if paragraph.text == "---" {
            Divider()
                .dimmedForStretch(dim)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                annotatedParagraph(paragraph, annotations: annotations,
                                   trailingStretch: trailingStretch,
                                   closeStretch: closeStretch,
                                   dimmed: dim)
                    .background(
                        readAloud.activeBlockID == paragraph.id
                            ? Color.accentColor.opacity(0.10)
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 3))
                if let byline = articleBylines.added[paragraph.id] {
                    bylineText(byline)
                }
            }
        }
    }

    /// An article's contributors under its title, where the page itself
    /// does not name them: italic, two points under the body, eight
    /// below the heading.
    private func bylineText(_ names: String) -> some View {
        Text(names)
            .font(Font.custom(bodyFontName,
                              size: max(NSFont.preferredFont(forTextStyle: .body).pointSize
                                        + CGFloat(effectiveFontDelta) - 2, 8)).italic())
            .foregroundStyle(themeText.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
            .opacity(focusFadeOn ? ParagraphFade.faintAlpha : 1)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Which level 1 headings are articles with named contributors, from
    /// the volume's binding (or the one article being read alone).
    /// Worked out once per reading (asked for every paragraph drawn).
    private var articleBylines: ArticleBylines {
        layoutCache.bylines(for: doc, reading: model.openEPUB?.readingID ?? "") {
            if let article = model.openEPUB?.article { return ([article], true) }
            return (model.openBoundVolume?.articles ?? [], false)
        }
    }

    private func annotatedParagraph(_ paragraph: LiquidDoc.Paragraph,
                                    annotations: [ResolvedAnnotation],
                                    trailingStretch: (id: String, run: [LiquidDoc.Paragraph])? = nil,
                                    closeStretch: (id: String, isLast: Bool)? = nil,
                                    dimmed: Bool = false)
        -> some View {
        // Every annotation paints in the type itself — inlineText
        // colours the words (or the whole paragraph) in the kind's ink.
        // The paragraph reports where it stands on the page, so page
        // notes can anchor their placement to their nearest paragraph.
        return VStack(alignment: .leading, spacing: 8) {
            // An NSTextView-backed paragraph: text selects normally, but
            // right-click shows exactly the reading menu — none of the
            // items macOS adds to selectable SwiftUI text.
            SelectableParagraph(
                // Focus ▸ Clean: the annotations' inks left off, the
                // words in the text's own colour — display only.
                attributed: inlineText(paragraph,
                                       highlights: cleanApplies ? [] : annotations,
                                       trailingStretch: trailingStretch,
                                       closeStretch: closeStretch),
                baseFont: nsFont(for: paragraph),
                lineSpacing: CGFloat(effectiveLineSpacing),
                inkColor: inkColor(for: paragraph),
                dimmed: dimmed,
                dimInk: themeDimmed.map(NSColor.init) ?? .secondaryLabelColor,
                bionicReading: bionicReading,
                fade: paragraphFade(for: paragraph),
                // Never a heading (7 Dec 2026, Frode): it reads whole.
                stepsSentences: stepApplies && paragraph.effectiveHeading == nil,
                emphasis: focusOptionsApply && focusEmphasis ? FocusEmphasis.shared.prepared(for: doc) : nil,
                // Read here, so the page redraws as each batch of marks lands.
                emphasisStamp: focusOptionsApply && focusEmphasis ? FocusEmphasis.shared.stamp : 0,
                // A Part's title centred, to stand out (11 Dec 2026).
                alignment: paragraph.isPart ? .center : .natural,
                entriesFor: { clicked, windowPoint in
                    menuEntries(for: paragraph, highlights: annotations,
                                clickedSentence: clicked,
                                clickWindowPoint: windowPoint)
                },
                selectionEntries: selectionEntries(for: paragraph),
                onLink: handleLink,
                onSelectionChange: { text, range, point in
                    // A click (not a re-laid text dropping its selection)
                    // moves a fade's point to where it fell.
                    if range.length == 0, let event = NSApp.currentEvent,
                       [.leftMouseDown, .leftMouseUp].contains(event.type) {
                        placeFadePoint(in: paragraph, text: text, at: range.location)
                    }
                    reportSelection(in: paragraph, text: text, range: range, at: point)
                })
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Reference mode: the paragraph's number in the left margin; a
        // click copies a link to it.
        .overlay(alignment: .topLeading) {
            if showsParagraphNumbers, let number = paragraphOrdinals[paragraph.id] {
                Button {
                    model.copyParagraphLink(bookAddress: doc.id, title: "\(doc.title) \u{00B6}\(number)",
                                            fragment: paragraph.id)
                } label: {
                    Text("\(number)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Paragraph \(number) \u{2014} click to copy a link to it")
                .accessibilityLabel("Paragraph \(number)")
                .offset(x: -44)
            }
        }
        // Cited here: a mark in the margin when other documents in the
        // library cite or quote this passage — a click lists them.
        .overlay(alignment: .topTrailing) {
            let bare = paragraph.id.split(separator: "#").last.map(String.init) ?? paragraph.id
            if let cited = citedHereMap[bare], !cited.isEmpty {
                CitedHereMarker(citations: cited)
                    .offset(x: 48)
            }
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named("origamiPage"))
        } action: { frame in
            paragraphFrames[paragraph.id] = frame
        }
    }

    /// Which of this book's passages the library cites, by bare id.
    private var citedHereMap: [String: [CitedHere]] {
        guard let record = model.epubRecord(forAddress: doc.id) else { return [:] }
        return model.citedHere(inBook: record)
    }

    /// The reading context menu as data — exactly the verbs (and order)
    /// of the reader's chosen set, verbs with nothing to say here
    /// staying out.
    private func menuEntries(for paragraph: LiquidDoc.Paragraph,
                             highlights: [ResolvedAnnotation],
                             sectionComments: [ResolvedAnnotation] = [],
                             clickedSentence: String? = nil,
                             clickWindowPoint: NSPoint? = nil) -> [ParagraphMenuEntry] {
        var entries: [ParagraphMenuEntry] = []
        // What a no-selection annotation anchors to: the sentence under
        // the click, carried from the rendered words back to the
        // paragraph's own — never the whole paragraph.
        let anchor = anchorSentence(for: paragraph, rendered: clickedSentence)
        for action in enabledActions {
            switch action {
            case .copyText:
                entries.append(.action(title: "Copy Text", symbol: "doc.on.doc") {
                    copy(paragraph.text)
                })
            case .copyCitation:
                entries.append(.action(title: "Copy as Citation", symbol: "quote.opening") {
                    copyCitation(for: paragraph)
                })
                // The paragraph's durable address, openable from anywhere.
                entries.append(.action(title: "Copy Link to Paragraph", symbol: "link") {
                    model.copyParagraphLink(bookAddress: doc.id, title: doc.title,
                                            fragment: paragraph.id)
                })
            case .copyViewSpec:
                entries.append(.action(title: "Copy View Specification",
                                       symbol: "viewfinder.rectangular") {
                    copy(OrigamiReading.viewSpecification(
                        for: paragraph, in: doc, view: viewState,
                        generator: "Reader (macOS)").clipboardText())
                })
            case .highlight:
                // The Annotate vocabulary (after Reader's): judgments
                // stamped on the paragraph, kept in the sidecar.
                entries.append(.submenu(
                    title: "Highlight", symbol: "highlighter",
                    items: ReaderAnnotationKind.allCases.map { kind in
                        (AnnotationKindStyle.displayName(of: kind), kind.keyEquivalent, {
                            model.addTag(kind, to: doc, paragraphID: paragraph.id,
                                         exact: anchor)
                        })
                    }))
                if !highlights.isEmpty {
                    entries.append(.action(title: "Remove Annotations", symbol: "eraser") {
                        for entry in highlights {
                            model.removeAnnotation(entry.annotation, for: doc)
                        }
                    })
                }
            case .comment:
                entries.append(.action(title: "Note Here…", symbol: "square.and.pencil") {
                    // A Note is a free slip on the page — it touches no
                    // text. It stands where the click fell (a quiet
                    // corner when the spot cannot be told).
                    let point = clickWindowPoint.flatMap { windowPoint in
                        surfaceBox.surface.map { $0.convert(windowPoint, from: nil) }
                    } ?? CGPoint(x: 120, y: 120)
                    marginNoteTarget = MarginNoteTarget(point: point)
                })
                // A written note without its own words to click (it
                // covers the whole paragraph) opens from the menu.
                for entry in highlights
                where entry.annotation.motivation == WebAnnotation.Motivation.commenting
                    && entry.resolution.exact == nil {
                    entries.append(.action(title: "Open Note…",
                                           symbol: "text.bubble") {
                        annotationEditor = AnnotationEditTarget(
                            annotation: entry.annotation,
                            paragraphID: paragraph.id)
                    })
                }
                // A comment standing on this paragraph — or, from a
                // folded heading, anywhere in its section — leaves
                // through the menu, its opening words naming which one
                // goes.
                var seenComments = Set<String>()
                for entry in highlights + sectionComments {
                    guard entry.annotation.motivation == WebAnnotation.Motivation.commenting,
                          seenComments.insert(entry.annotation.id).inserted else { continue }
                    let words = (entry.annotation.body?.value ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let snippet = words.count > 24 ? String(words.prefix(24)) + "…" : words
                    entries.append(.action(
                        title: snippet.isEmpty ? "Remove Comment" : "Remove Comment “\(snippet)”",
                        symbol: "trash") {
                        model.removeAnnotation(entry.annotation, for: doc)
                    })
                }
            case .concepts:
                let matched = OrigamiReading.concepts(in: paragraph, of: doc)
                if !matched.isEmpty {
                    entries.append(.submenu(title: "Concepts Here", symbol: "lightbulb",
                                            items: matched.map { concept in
                                                (concept.name, "", { conceptTarget = concept })
                                            }))
                }
            case .references:
                if !doc.references.isEmpty {
                    entries.append(.action(title: "Show References (\(doc.references.count))",
                                           symbol: "list.bullet.rectangle") {
                        showReferences = true
                    })
                }
            case .provenance:
                if let provenance = paragraph.provenance, !provenance.isEmpty {
                    entries.append(.action(title: "Copy Provenance", symbol: "signature") {
                        copy(provenance)
                    })
                }
            }
        }
        return entries
    }

    /// The entries as SwiftUI menu items, for the table fallback's
    /// contextMenu.
    @ViewBuilder
    private func menuView(_ entries: [ParagraphMenuEntry]) -> some View {
        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
            switch entry {
            case .action(let title, let symbol, let run):
                Button(title, systemImage: symbol, action: run)
            case .submenu(let title, let symbol, let items):
                Menu(title, systemImage: symbol) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        Button(item.0, action: item.2)
                    }
                }
            case .separator:
                Divider()
            }
        }
    }

    /// The verbs offered over a live selection: cite or highlight
    /// exactly these words, the Flow view, and the AI submenu with the
    /// reader's prompts.
    private func selectionEntries(for paragraph: LiquidDoc.Paragraph)
        -> (String, NSRange) -> [ParagraphMenuEntry] {
        { fullText, range in
            guard range.length > 0,
                  let swiftRange = Range(range, in: fullText) else { return [] }
            let prefix = String(fullText[..<swiftRange.lowerBound])
            let selected = String(fullText[swiftRange])
            let suffix = String(fullText[swiftRange.upperBound...])
            guard !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return [] }

            var entries: [ParagraphMenuEntry] = [.separator]
            entries.append(.action(title: "Copy to Cite", symbol: "quote.opening") {
                copyCitation(for: paragraph, quote: selected)
            })
            // The system's dictionary and translation, at the pointer.
            let words = selected.trimmingCharacters(in: .whitespacesAndNewlines)
            let shown = words.count > 24 ? String(words.prefix(24)) + "\u{2026}" : words
            entries.append(.action(title: "Look Up \u{201C}\(shown)\u{201D}", symbol: "character.book.closed") {
                ReaderLookup.lookUp(words)
            })
            entries.append(.action(title: "Translate \u{201C}\(shown)\u{201D}", symbol: "translate") {
                ReaderLookup.translate(words)
            })
            // Lift: the words step off the page as a little slip (and
            // a free card in the visionOS room) — one annotation.
            entries.append(.action(title: "Lift", symbol: "balloon") {
                model.floatSelection(
                    selected, in: doc,
                    placement: liftPlacement(for: paragraph.id, quote: selected))
            })
            entries.append(.submenu(
                title: "Highlight", symbol: "highlighter",
                items: ReaderAnnotationKind.allCases.map { kind in
                    (AnnotationKindStyle.displayName(of: kind), kind.keyEquivalent, {
                        model.addTag(kind, to: doc, paragraphID: paragraph.id,
                                     exact: selected)
                    })
                }))
            entries.append(.action(title: "Flow", symbol: "text.line.first.and.arrowtriangle.forward") {
                selectionMode = SelectionViewMode(
                    paragraphID: paragraph.id, prefix: prefix,
                    selected: selected, suffix: suffix, display: .flow)
            })
            let presets = AIPromptPreset.decodeList(aiPromptsRaw)
            if !presets.isEmpty {
                entries.append(.submenu(
                    title: "AI", symbol: "sparkles",
                    items: presets.map { preset in
                        (preset.name, "", {
                            runAI(preset, paragraphID: paragraph.id,
                                  prefix: prefix, selected: selected, suffix: suffix)
                        })
                    }))
            }
            return entries
        }
    }

    /// Runs one AI preset over the selection on the device's model,
    /// the mode showing its progress and then the rewrite in place.
    private func runAI(_ preset: AIPromptPreset, paragraphID: String,
                       prefix: String, selected: String, suffix: String) {
        selectionMode = SelectionViewMode(
            paragraphID: paragraphID, prefix: prefix,
            selected: selected, suffix: suffix,
            display: .aiLoading(preset.name))
        Task {
            do {
                let rewritten = try await ReadingAI.rewrite(selected, with: preset)
                if selectionMode?.paragraphID == paragraphID {
                    selectionMode?.display = .aiResult(rewritten)
                }
            } catch {
                if selectionMode?.paragraphID == paragraphID {
                    selectionMode?.display = .aiFailed(error.localizedDescription)
                }
            }
        }
    }

    /// A link clicked inside a paragraph: the `»` stretch toggle opens
    /// and closes its detail, citations open their source card,
    /// everything else opens as links do.
    private func handleLink(_ url: URL) -> Bool {
        // From the abstract to the paragraph that takes it up (16 Nov 2026).
        if let target = AbstractLinks.target(from: url) {
            model.pendingReaderFragment = target
            return true
        }
        if url.scheme == "origami-stretch" {
            let id = String(url.absoluteString.dropFirst("origami-stretch:".count))
            toggleStretch(id)
            return true
        }
        if url.scheme == "origami-conceptcard" {
            let id = String(url.absoluteString.dropFirst("origami-conceptcard:".count))
            if let concept = doc.concepts.first(where: { $0.id == id }) {
                conceptTarget = concept
            }
            return true
        }
        if url.scheme == "origami-annotation" {
            let id = String(url.absoluteString.dropFirst("origami-annotation:".count))
            if let annotation = model.annotations(for: doc).first(where: { $0.id == id }) {
                let paragraphID = AnnotationAnchor.resolve(annotation, in: doc)?.paragraphID
                annotationEditor = AnnotationEditTarget(
                    annotation: annotation,
                    paragraphID: paragraphID ?? "")
            }
            return true
        }
        if let conceptID = OrigamiReading.glossaryConceptID(from: url) {
            withAnimation(.easeInOut(duration: 0.15)) {
                if openGlossary.contains(conceptID) {
                    openGlossary.remove(conceptID)
                } else {
                    openGlossary.insert(conceptID)
                }
            }
            return true
        }
        if let inlineID = OrigamiReading.inlineNoteID(from: url) {
            withAnimation(.easeInOut(duration: 0.15)) {
                if openInlineNotes.contains(inlineID) {
                    openInlineNotes.remove(inlineID)
                } else {
                    openInlineNotes.insert(inlineID)
                }
            }
            return true
        }
        if let noteID = OrigamiReading.noteID(from: url) {
            noteTarget = NoteTarget(noteID: noteID)
            return true
        }
        if let key = OrigamiReading.citationKey(from: url) {
            if !model.openCitedLibraryBook(key: key, in: doc) {
                citationTarget = CitationTarget(key: key)
            }
            return true
        }
        if url.scheme == "origami-jump" {
            followJump(String(url.absoluteString.dropFirst("origami-jump:".count)))
            return true
        }
        if url.scheme == "origami-mapview" {
            openMapView(String(url.absoluteString.dropFirst("origami-mapview:".count)))
            return true
        }
        // A book's own sound or film: opened from its folder by the system.
        if url.scheme == "origami-media" {
            let raw = String(url.absoluteString.dropFirst("origami-media:".count))
            let path = raw.removingPercentEncoding ?? raw
            NSWorkspace.shared.open(doc.fileURL.appendingPathComponent(path))
            return true
        }
        // A cross-document quote link opens in this library.
        if url.scheme?.lowercased() == "origamitext" {
            let link = EPUBReaderView.Coordinator.parseOrigamiURL(url.absoluteString)
            if !link.address.isEmpty {
                model.openEPUB(address: link.address, fragment: link.fragment)
                return true
            }
        }
        // A book behind a link, a DOI that leads to one, a capsule page,
        // a Seed document: all read here rather than in a browser.
        if model.claimLink(url) { return true }
        return NSWorkspace.shared.open(url)
    }

    /// The image in its own window, beside the reading, closed when
    /// the reader is done with it (visionOS keeps the sheet, which
    /// carries Lift into Space).
    private func openFigureWindow(paragraphID: String) {
        #if os(macOS)
        openWindow(value: FigureWindowValue(docID: doc.id, paragraphID: paragraphID))
        #else
        figureTarget = FigureTarget(paragraphID: paragraphID)
        #endif
    }

    /// An in-document jump: a figure shows itself in place — the whole
    /// point is seeing the image BEFORE reading further (Mark) — and
    /// anything else scrolls the reading to the target.
    /// A layout named in the text, clicked (Author's Copy Layout, 2 Nov
    /// 2026): the book's Map, in that view. A view the book does not carry
    /// opens the Map as it would anyway.
    private func openMapView(_ viewID: String) {
        guard doc.hasAuthoredMap else { return }
        requestedMapViewID = viewID.removingPercentEncoding ?? viewID
        showsAuthoredMap = true
    }

    private func followJump(_ paragraphID: String) {
        let target = (doc.body ?? []).first { $0.id == paragraphID }
        if let target, LiquidDoc.imageReference(in: target.text) != nil {
            openFigureWindow(paragraphID: paragraphID)
        } else {
            if let stretchID = target?.stretchID { openStretch.insert(stretchID) }
            pendingScrollID = paragraphID
        }
    }

    /// The rank's point size — the platform's text style plus the
    /// reader's ⌘⇧+/⌘⇧− adjustment.
    private func fontSize(for paragraph: LiquidDoc.Paragraph) -> CGFloat {
        guard let level = paragraph.heading else {
            return max(NSFont.preferredFont(forTextStyle: .body).pointSize + effectiveFontDelta, 8)
        }
        return headingPointSize(level: level)
    }

    /// The heading ladder: level 1 at the title size as ever, each
    /// deeper level about an eighth smaller, never sinking to the
    /// body size — every rank visibly its own.
    private func headingPointSize(level: Int) -> CGFloat {
        let top = NSFont.preferredFont(forTextStyle: .title1).pointSize
        let body = NSFont.preferredFont(forTextStyle: .body).pointSize
        // A Part (level 0) a quarter above level 1.
        let stepped = level == 0 ? top * 1.25 : top * pow(0.88, CGFloat(max(level, 1) - 1))
        return max(max(stepped, body + 1) + fontDelta - 1, 8)
    }

    /// The paragraph's font in the chosen families — headings in the
    /// heading font, everything else in the body font.
    private func nsFont(for paragraph: LiquidDoc.Paragraph) -> NSFont {
        let family = paragraph.heading != nil ? headingFontName : bodyFontName
        let size = fontSize(for: paragraph)
        return NSFont(name: family, size: size)
            ?? NSFont.preferredFont(forTextStyle: paragraph.heading != nil ? .title2 : .body)
    }

    private func paragraphFont(_ paragraph: LiquidDoc.Paragraph) -> Font {
        let family = paragraph.heading != nil ? headingFontName : bodyFontName
        return Font.custom(family, size: fontSize(for: paragraph))
    }

    /// The air between paragraphs.
    private var flowSpacing: CGFloat { 18 }

    private var effectiveFontDelta: Double {
        readerMode == .focus ? fontDelta + 1 : fontDelta
    }
    private var effectiveLineSpacing: Double {
        readerMode == .focus ? lineSpacing * 2 : lineSpacing
    }

    /// One point in either direction, for every window at once,
    /// remembered until changed.
    private func stepFontSize(by delta: Double) {
        fontDelta = min(max(fontDelta + delta, -6), 18)
    }

    /// One point of line spacing in either direction, shared and kept.
    private func stepLineSpacing(by delta: Double) {
        lineSpacing = min(max(lineSpacing + delta, 0), 24)
    }

    /// The citation onto the clipboard: all four flavours via CitationClipboard.write —
    /// JSON, Author's native type, HTML, and plain text. Author reads the richest
    /// available; other apps fall through to HTML or plain.
    /// Horizontal's selection, for the selection dot. A paragraph losing
    /// its selection clears only its own report — the next paragraph's
    /// new selection may already stand.
    private func reportSelection(in paragraph: LiquidDoc.Paragraph, text: String,
                                 range: NSRange, at point: CGPoint?) {
        let source = "horizontal:" + paragraph.id
        guard SelectionContextStyle.showsDot, readerMode == .horizontal,
              range.length > 0, let point,
              NSMaxRange(range) <= (text as NSString).length else {
            if model.selectionContext?.sourceID == source { model.selectionContext = nil }
            return
        }
        let selected = (text as NSString).substring(with: range)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selected.isEmpty else { return }
        model.selectionContext = SelectionContext(
            text: selected,
            doc: doc,
            bookAddress: model.openEPUB.flatMap { book in
                model.epubRecords.first { $0.folder == book.id }?.id
            } ?? doc.id,
            sourceID: source,
            point: point,
            annotate: { kind in
                model.addTag(kind, to: doc, paragraphID: paragraph.id, exact: selected)
            },
            comment: { note in
                model.addComment(note, to: doc, paragraphID: paragraph.id, exact: selected)
            },
            copyCitation: { copyCitation(for: paragraph, quote: selected) })
    }

    private func copyCitation(for paragraph: LiquidDoc.Paragraph,
                              quote: String? = nil) {
        let record = model.epubRecord(forAddress: doc.id)
        let filename = record?.originalFilename
        // The article the paragraph stands in names its own authors.
        let authors = BoundVolume.articleAuthors(atParagraph: paragraph.id, in: doc.body ?? [])
        let payload = OrigamiReading.authorCitationPayload(for: paragraph, in: doc,
                                                           quote: quote,
                                                           sourceFile: filename,
                                                           doi: record?.doi,
                                                           author: authors?.joined(separator: " and "))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let year = doc.date?.yearText ?? String(calendar.component(.year, from: doc.created))
        CitationClipboard.write(OrigamiCitation(
            to: doc.id, fragment: paragraph.id, rel: "cites",
            quotedText: payload.content,
            author: authors?.joined(separator: ", ") ?? doc.displayAuthor, year: year,
            bibtex: payload.bibtex,
            documentTitle: doc.title,
            documentFilename: filename))
    }

    /// A citation to this document with the reader's own note in its
    /// Annotation field — Copy in an annotation's editor, ready to
    /// paste into Author's citation dialog.
    private func copyAnnotationCitation(paragraphID: String, annotation text: String) {
        guard let paragraph = (doc.body ?? []).first(where: { $0.id == paragraphID })
            ?? doc.body?.first
        else { return }
        let record = model.epubRecord(forAddress: doc.id)
        let filename = record?.originalFilename
        // The article the paragraph stands in names its own authors.
        let authors = BoundVolume.articleAuthors(atParagraph: paragraph.id, in: doc.body ?? [])
        let payload = OrigamiReading.authorCitationPayload(for: paragraph, in: doc,
                                                           annotation: text,
                                                           sourceFile: filename,
                                                           doi: record?.doi,
                                                           author: authors?.joined(separator: " and "))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let year = doc.date?.yearText ?? String(calendar.component(.year, from: doc.created))
        CitationClipboard.write(OrigamiCitation(
            to: doc.id, fragment: paragraph.id, rel: "cites",
            quotedText: payload.content,
            author: authors?.joined(separator: ", ") ?? doc.displayAuthor, year: year,
            bibtex: payload.bibtex,
            documentTitle: doc.title,
            documentFilename: filename,
            annotation: text))
        model.showNote("Citation with your annotation copied — paste it in Author")
    }

    /// The paragraph's words as the view functions ask: expanded into
    /// meaning-paragraphs when the model has read it, then broken into
    /// flow lines. Headings stay as written.
    private func readingText(for paragraph: LiquidDoc.Paragraph) -> String {
        guard paragraph.heading == nil else { return paragraph.text }
        // The abstract's links into the paper (16 Nov 2026, an experiment).
        var text = abstractLinksOn ? (AbstractLinks.linkedText(for: paragraph, in: doc) ?? paragraph.text)
                                   : paragraph.text
        if expandParagraphs, let split = paragraphSplits[paragraph.id] {
            text = split
        }
        if model.flowReading {
            text = text.components(separatedBy: "\n\n")
                .map {
                    OrigamiReading.flowText($0, breakOnComma: flowBreakOnComma,
                                            doubleBreakOnPeriod: flowDoubleBreakOnPeriod)
                }
                .joined(separator: "\n\n")
        }
        return text
    }

    /// Reads every long paragraph the model has not yet read, one at a
    /// time, caching where the meaning shifts — the view updates as
    /// each paragraph's breaks arrive.
    private func computeParagraphSplits() {
        guard ReadingAI.isAvailable else {
            flashNotice("The on-device model isn\u{2019}t available, so paragraphs stay as written.")
            expandParagraphs = false
            return
        }
        let candidates = (doc.body ?? []).filter { paragraph in
            paragraph.heading == nil && paragraph.tableID == nil
                && paragraph.text != "---"
                && LiquidDoc.imageReference(in: paragraph.text) == nil
                && paragraphSplits[paragraph.id] == nil
                && wantsParagraphBreaks(paragraph.text)
        }
        guard !candidates.isEmpty else { return }
        flashNotice("Analysing for shifts in meaning\u{2026}")
        Task {
            for paragraph in candidates {
                guard expandParagraphs else { break }
                do {
                    let segments = try await ReadingAI.paragraphBreaks(paragraph.text)
                    paragraphSplits[paragraph.id] = segments.joined(separator: "\n\n")
                } catch {
                    modelRefused(error, doing: "read for shifts in meaning")
                    expandParagraphs = false
                    return
                }
            }
        }
    }

    /// Only long, multi-sentence paragraphs are worth the model's
    /// reading — the author's own short paragraphs stand as written.
    private func wantsParagraphBreaks(_ text: String) -> Bool {
        guard text.count > 350 else { return false }
        return OrigamiReading.flowLines(text, breakOnComma: false).count
            >= ReadingAI.minimumRun * 2
    }

    /// Asks the model for every substantial paragraph's key sentence,
    /// one paragraph at a time, caching each answer; the colour lands
    /// as the answers arrive.
    private func computeKeySentences() {
        guard ReadingAI.isAvailable else {
            flashNotice("The on-device model isn\u{2019}t available, so no key sentence can be found.")
            colourKeySentences = false
            // Whichever reading asked, it cannot be answered: the
            // colour goes back off rather than standing on over a page
            // it will never paint.
            if coloringMode == .keyStatement {
                coloringModeRaw = TextColoringMode.off.rawValue
            }
            return
        }
        let candidates = (doc.body ?? []).filter { paragraph in
            paragraph.heading == nil && paragraph.tableID == nil
                && paragraph.text != "---"
                && LiquidDoc.imageReference(in: paragraph.text) == nil
                && keySentences[paragraph.id] == nil
                && wantsKeySentence(paragraph.text)
        }
        guard !candidates.isEmpty else { return }
        flashNotice("Analysing for each paragraph\u{2019}s key sentence\u{2026}")
        Task {
            for paragraph in candidates {
                guard colourKeySentences || coloringMode == .keyStatement else { break }
                do {
                    // A real answer is cached — including "no sentence
                    // stands out", which is an answer and stops the
                    // paragraph being asked again.
                    let sentence = try await ReadingAI.keySentence(paragraph.text)
                    keySentences[paragraph.id] = sentence ?? ""
                } catch {
                    // A refusal is NOT an answer: nothing is cached, so
                    // the question can be asked again once the model is
                    // there. Saying nothing here was the whole bug —
                    // the switch stood on over a page that would never
                    // be painted. (17 Sep 2026.)
                    modelRefused(error, doing: "read for key sentences")
                    colourKeySentences = false
                    if coloringMode == .keyStatement {
                        coloringModeRaw = TextColoringMode.off.rawValue
                    }
                    return
                }
            }
        }
    }

    /// Whether the reading being shown is one Origami renders itself.
    /// Scrolling is the book's own HTML in a WebView: its words are the
    /// publisher's to lay out, and nothing here can re-break, re-flow
    /// or re-colour them. A switch asked for there turns itself back
    /// off and says why, rather than standing on over a page it cannot
    /// touch — which is exactly how the key-sentence colour looked
    /// broken. (17 Sep 2026.)
    private func nativeReading(_ what: String) -> Bool {
        guard readerMode == .faithful else { return true }
        flashNotice("\(what) needs one of Reader\u{2019}s own readings — "
                    + "Scrolling shows the book\u{2019}s own pages. "
                    + "Try Full Width, Horizontal or Focus.")
        expandParagraphs = false
        colourKeySentences = false
        if coloringMode == .keyStatement {
            coloringModeRaw = TextColoringMode.off.rawValue
        }
        return false
    }

    /// The model was asked and would not answer. Name the reason where
    /// the reader can see it, and let the asking feature fall back to
    /// off rather than stand on over a page it cannot change.
    private func modelRefused(_ error: Error, doing what: String) {
        flashNotice("Could not \(what): \(ReadingAI.reason(error))")
    }

    /// Only a paragraph of several sentences has filler for its key
    /// sentence to stand out from — one or two stand as written.
    private func wantsKeySentence(_ text: String) -> Bool {
        OrigamiReading.flowLines(text, breakOnComma: false).count
            >= ReadingAI.minimumRun
    }

    /// The paragraph's key sentence as it stands in the rendered text:
    /// the model's cached answer, put through the same flow and
    /// markdown passes the paragraph itself went through, so it can be
    /// found in it. Nil until the model has answered, or for a heading.
    /// Both readings of the key sentence — the b function's bold and
    /// the Key Statement colour — look it up here, so they can never
    /// disagree about which sentence carries the paragraph.
    private func keySentenceNeedle(for paragraph: LiquidDoc.Paragraph) -> String? {
        guard paragraph.heading == nil,
              let sentence = keySentences[paragraph.id], !sentence.isEmpty
        else { return nil }
        var needle = sentence
        if model.flowReading {
            needle = OrigamiReading.flowText(needle,
                                             breakOnComma: flowBreakOnComma,
                                             doubleBreakOnPeriod: false)
        }
        return String(rendered(needle).characters)
    }

    /// One line at the bottom of the window, briefly.
    private func flashNotice(_ message: String) {
        Task {
            withAnimation(.easeInOut(duration: 0.2)) { keepNotice = message }
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation(.easeInOut(duration: 0.2)) { keepNotice = nil }
        }
    }

    /// The paragraph with its inline conventions rendered — citations in
    /// the reader's style, markdown, the ==marked== style — exact-word
    /// highlights painted in, and the `»` stretch toggle at its end
    /// when a stretch block follows. Memoized on the model so an
    /// unrelated state change (a sheet presenting, a selection) reads
    /// the cache instead of re-running the pipeline for every visible
    /// paragraph.
    private func inlineText(_ paragraph: LiquidDoc.Paragraph,
                            highlights: [ResolvedAnnotation],
                            trailingStretch: (id: String, run: [LiquidDoc.Paragraph])? = nil,
                            closeStretch: (id: String, isLast: Bool)? = nil)
        -> AttributedString {
        // Every doc-wide input that shapes the outcome keys the cache;
        // reading the stamp here also keeps the repaint-on-annotate
        // observation alive when every paragraph is a hit. The
        // keySentences count works because entries only ever arrive.
        var parts: [String] = [doc.id, String(model.annotationsStamp)]
        parts.append(contentsOf: [citationsRaw, String(markedStyleRaw),
                                  paintedMarkStyle == nil ? "unmarked" : "marked",
                                  String(describing: colorScheme),
                                  themeRaw, String(themeEditTick)])
        parts.append(contentsOf: [String(model.flowReading),
                                  String(flowBreakOnComma),
                                  String(colourKeySentences),
                                  String(keySentences.count)])
        parts.append(contentsOf: [findText, findCurrentID ?? "", arrivedID ?? "",
                                  String(glossaryOverviewOn), glossaryDisplayRaw])
        parts.append(openGlossary.sorted().joined(separator: ","))
        parts.append(openInlineNotes.sorted().joined(separator: ","))
        parts.append(openStretch.sorted().joined(separator: ","))
        parts.append(contentsOf: [stretchDisplayRaw, coloringModeRaw, colorRulesRaw])
        parts.append(String(cleanApplies))
        parts.append(String(stepApplies))
        let signature = parts.joined(separator: "|")
        // The paragraph's own inputs: its words as the view functions
        // show them (splits and flow included) and its stretch frame.
        var fingerprint = readingText(for: paragraph)
        if let trailingStretch { fingerprint += "|›" + trailingStretch.id }
        if let closeStretch {
            fingerprint += "|‹" + closeStretch.id + (closeStretch.isLast ? "!" : "")
        }
        return model.renderedText(paragraph.id, fingerprint: fingerprint,
                                  signature: signature) {
            inlineTextNow(paragraph, highlights: highlights,
                          trailingStretch: trailingStretch,
                          closeStretch: closeStretch)
        }
    }

    private func inlineTextNow(_ paragraph: LiquidDoc.Paragraph,
                               highlights: [ResolvedAnnotation],
                               trailingStretch: (id: String, run: [LiquidDoc.Paragraph])? = nil,
                               closeStretch: (id: String, isLast: Bool)? = nil)
        -> AttributedString {
        var attributed = rendered(readingText(for: paragraph))
        // The b view function: the paragraph's key sentence — the
        // model's cached choice — stands in orange. It used to stand
        // bold; weight read as the author's own emphasis, and a
        // paragraph's point is the reader's finding, not the author's
        // typography. (17 Sep 2026.) The colour is the Key Statement
        // rule's, so the two ways of asking the same question — this
        // toggle and the Aa menu's Key Statement — paint alike, and
        // one edit of that rule changes both.
        if colourKeySentences, let needle = keySentenceNeedle(for: paragraph) {
            let plain = String(attributed.characters)
            if let range = plain.range(of: needle),
               let attributedRange = Range(range, in: attributed) {
                let color = TextColorRule.decodeList(colorRulesRaw)
                    .first { $0.category == .keyStatement }?.color
                let paintable = attributed[attributedRange].runs.compactMap { run in
                    run.foregroundColor == nil && run.link == nil ? run.range : nil
                }
                for runRange in paintable {
                    attributed[runRange].foregroundColor = color
                }
            }
        }
        for entry in highlights {
            // The annotated words take their kind's colour in the type
            // itself (Settings ▸ Annotation) — never a background frame.
            // Strikethrough draws its line; a whole-paragraph annotation
            // colours the whole paragraph; a written note is a click
            // away on its words.
            // Only the annotated words themselves colour — an anchor
            // that degraded to paragraph scope paints nothing rather
            // than claim the whole paragraph.
            let plain = String(attributed.characters)
            guard let exact = entry.resolution.exact,
                  let range = plain.range(of: exact,
                                          options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]),
                  let attributedRange = Range(range, in: attributed) else { continue }
            let kind = ReaderAnnotationKind.kind(of: entry.annotation)
            let color = AnnotationKindStyle.color(of: kind ?? .highlight)
            if kind == .strikethrough {
                attributed[attributedRange].strikethroughStyle = .single
                attributed[attributedRange].strikethroughColor = NSColor(color)
            } else {
                attributed[attributedRange].foregroundColor = color
            }
            if entry.annotation.motivation == WebAnnotation.Motivation.commenting,
               let url = URL(string: "origami-annotation:" + entry.annotation.id) {
                attributed[attributedRange].link = url
            }
        }
        // The find bar's words read highlighted wherever they occur —
        // stronger in the paragraph the walk stands on.
        let findTerm = findText.trimmingCharacters(in: .whitespaces)
        if !findTerm.isEmpty {
            let plain = String(attributed.characters)
            var search = plain.startIndex..<plain.endIndex
            while let range = plain.range(of: findTerm,
                                          options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                          range: search) {
                if let attributedRange = Range(range, in: attributed) {
                    attributed[attributedRange].backgroundColor =
                        Color.orange.opacity(paragraph.id == findCurrentID ? 0.5 : 0.22)
                }
                guard range.upperBound < plain.endIndex else { break }
                search = range.upperBound..<plain.endIndex
            }
        }
        // A followed link's paragraph, washed for a moment on arrival.
        if paragraph.id == arrivedID {
            attributed.backgroundColor = Color(red: 1, green: 0.84, blue: 0.04).opacity(0.45)
        }
        // The glossary on its terms — the Tab overview when it is up,
        // otherwise brackets or daggers per the Aa menu.
        if glossaryOverviewOn {
            attributed = OrigamiReading.glossaryOverviewed(attributed, in: doc,
                                                           open: openGlossary)
        } else {
            attributed = OrigamiReading.glossaryAnnotated(attributed, in: doc,
                                                          display: glossaryDisplay,
                                                          open: openGlossary)
        }
        // Inline notes travelling as stretchtext: [] at the note's
        // mark; open, [ the note's words ] continue the sentence.
        attributed = OrigamiReading.inlineNotesResolved(
            attributed, in: doc, open: openInlineNotes,
            citations: citationStyle, markStyle: paintedMarkStyle,
            appearance: colorScheme)
        if let stretch = trailingStretch,
           let url = URL(string: OrigamiReading.stretchScheme + ":" + stretch.id) {
            let isOpen = openStretch.contains(stretch.id)
            let inlineOpen = isOpen && stretchDisplay == .inline
            // Stretch focus: the revealed words keep their ink; the
            // host's own words grey with the rest of the page.
            if inlineOpen {
                attributed.foregroundColor =
                    themeDimmed ?? Color(nsColor: .secondaryLabelColor)
            }
            // The stretch toggle, inline where Author writes it — at
            // the end of the paragraph the detail expands from. Open,
            // the frame reads ‹ revealed words ›, every part a click
            // to fold again.
            attributed += AttributedString(" ")
            var toggle = AttributedString(isOpen ? "\u{2039}" : "\u{00BB}")
            toggle.link = url
            attributed += toggle
            // Inline display: the opened detail continues in the same
            // paragraph, no line break.
            if inlineOpen {
                for (index, paragraph) in stretch.run.enumerated() {
                    attributed += AttributedString(" ")
                    attributed += OrigamiReading.stretchRevealed(
                        rendered(paragraph.text), id: stretch.id,
                        closing: index == stretch.run.count - 1)
                }
            }
        }
        // Revealed callout paragraphs close on a click anywhere in
        // them; the last one carries the frame's ›.
        if let closeStretch {
            attributed = OrigamiReading.stretchRevealed(
                attributed, id: closeStretch.id, closing: closeStretch.isLast)
        }
        // The colour-coded view, when the Aa menu has it on: words
        // painted by grammar or meaning, everything already coloured
        // or linked keeping its own.
        if coloringMode != .off {
            attributed = OrigamiReading.colorCoded(
                attributed, mode: coloringMode,
                rules: TextColorRule.decodeList(colorRulesRaw),
                keySentence: coloringMode == .keyStatement
                    ? keySentenceNeedle(for: paragraph)
                    : nil)
        }
        return attributed
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - The foot bar (shared with the faithful mode)

/// Author's foot, carried across: the mode words at the bottom of the
/// page — Faithful | Scroll | Horizontal | Focus | Outline | Transcript
/// — with the contents, the fold, and the type standing quietly at the
/// trailing edge. The EPUBReaderScreen shows the same bar over the
/// faithful WebView (without the reading-only controls), so the words
/// are always there to click.
struct ReadingFootBar: View {
    @Environment(AppModel.self) private var model
    /// Linked Abstract, the readers' switch (16 Nov 2026).
    @AppStorage(AbstractLinks.defaultsKey) private var abstractLinksOn = false
    @Environment(\.colorScheme) private var colorScheme
    /// The bound volume's articles, listed to read one alone.
    @State private var showsArticles = false
    @AppStorage("readerMode") private var readerModeRaw = EPUBReaderMode.faithful.rawValue
    @AppStorage("readingFoldTarget") private var foldTargetRaw =
        OrigamiReadingView.FoldTarget.headings.rawValue
    @AppStorage(AppSettings.readerThemeKey) private var themeRaw = ReaderTheme.highContrast.rawValue
    // Edited theme colours apply live: every override write bumps this.
    @AppStorage(ThemeColorOverrides.tickKey) private var themeEditTick = 0

    private var readerTheme: ReaderTheme {
        _ = themeEditTick
        return ReaderTheme(rawValue: themeRaw) ?? .highContrast
    }

    /// The modes the open book offers. Transcript joins only when the
    /// book explicitly is one (its paragraphs carry speakers); Outline
    /// never — the group beside Scroll folds the reading now.
    var modes: [EPUBReaderMode] = EPUBReaderMode.allCases.filter {
        $0 != .transcript && $0 != .outline
    }
    /// The open document's title — shown in Horizontal, where the
    /// spread hides the title page; cropped with … when long.
    var title: String? = nil
    /// "Folded — level 2" while the reading is folded; nil otherwise.
    var foldLevelLabel: String? = nil
    /// Whether the book folds at all (its structured document reads).
    var outlineAvailable = true
    var contentsDisabled = false
    var showContents: Binding<Bool>? = nil
    /// The contents popover's content; nil hides the contents button.
    var contents: (() -> AnyView)? = nil
    /// The Aa menu's items; nil hides the Aa button.
    var typeMenu: (() -> AnyView)? = nil
    /// Accessibility controls rendered to the right of the Aa button.
    var accessoryContent: (() -> AnyView)? = nil
    /// Controls at the bar's LEFT edge, before the title — the pile
    /// pair rides here on the Scrolling reader.
    var leadingContent: (() -> AnyView)? = nil
    /// The Focus mode's sub-options — Single Word and Sentence — rendered
    /// beside the Focus word when Focus is active. Nil hides the group.
    var focusContent: (() -> AnyView)? = nil
    /// Opens the book's Map (ReaderMapView) — the Map word stands after
    /// References; present only when the book carries one, nil hides it.
    var onMap: (() -> Void)? = nil
    /// The Map is up: its word stands bold, and clicking it returns.
    var mapActive = false
    /// Replaces the bar's right-hand controls — the Map's Select, Show
    /// and Layout while the Map is up. Nil keeps contents and type.
    var trailingContent: (() -> AnyView)? = nil
    /// The address of the whole-document note the Annotate word opens —
    /// an article's own id when one is read alone; the word is bold once
    /// a note is written. Nil hides the word.
    var annotationAddress: String? = nil
    /// Opens the reader's Annotate composer; the reader presents it.
    var onAnnotate: (() -> Void)? = nil
    /// Clean | Expanded | Step at the left (7 Dec 2026, Frode — Author's
    /// Write commands), in Spread and Scroll: the native readings only.
    var showsReadingCommands = false

    private var readerMode: EPUBReaderMode {
        EPUBReaderMode(rawValue: readerModeRaw) ?? .faithful
    }

    /// Articles — or, reading one, which of the volume's it is.
    private var articlesWord: some View {
        let bound = model.openBoundVolume
        let works = bound?.works ?? []
        let label: String = {
            guard let article = model.openEPUB?.article else { return "Articles" }
            guard let place = works.firstIndex(where: { $0.id == article.id }) else { return article.title }
            return "Article \(place + 1) / \(works.count)"
        }()
        return Button {
            showsArticles = true
        } label: {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 160)
        }
        .buttonStyle(.plain)
        .disabled(bound == nil)
        .help(bound == nil ? "This book is not bound from several articles"
              : "Read one article of this volume alone, or the whole volume")
        .popover(isPresented: $showsArticles) {
            if let bound {
                VolumeArticlesList(volume: bound, current: model.openEPUB?.article) { choice in
                    showsArticles = false
                    if let choice {
                        model.openArticle(withID: choice.id)
                    } else {
                        model.openWholeVolume()
                    }
                }
            }
        }
    }

    var body: some View {
        // Three regions, the flexible sides equal, so the mode words
        // stand centered and NOTHING may overlap them — by layout, not
        // by measurement. (The earlier onGeometryChange measuring wrote
        // state on every frame of the full-screen resize, forcing
        // re-renders inside AppKit's animated flush — the macOS 27
        // layout crash, Horizontal-only because the title is.)
        HStack(spacing: 14) {
            HStack(spacing: 14) {
                // Clean | Expanded | Step first, as Author's Write has them
                // (7 Dec 2026, Frode); then, after a small break, Pin, Set
                // Aside and Annotate as icons. No title here any more.
                if showsReadingCommands, [.faithful, .scroll, .horizontal].contains(readerMode) {
                    ReadingWriteCommands()
                        .padding(.trailing, 6)
                }
                if let leadingContent {
                    leadingContent()
                }
                // Annotate (18 Nov 2026, Frode): the note on the whole
                // article, in Scroll and Spread — the same note the
                // headset's Annotate writes. An icon (7 Dec 2026), filled
                // once one is written.
                if let annotationAddress, let onAnnotate,
                   [.faithful, .scroll, .horizontal].contains(readerMode) {
                    let written = !(model.documentAnnotation(forAddress: annotationAddress)?.body?.value ?? "").isEmpty
                    Button(action: onAnnotate) {
                        Image(systemName: written ? "note.text" : "square.and.pencil")
                            .foregroundStyle(written ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(written ? "Your note on this article — click to edit" : "Annotate — write a note about this article")
                    .accessibilityLabel("Annotate")
                }
                // Marks (17 Dec 2026, Frode; profile §7.2): the writer's
                // marked text shown or hidden, kept per book. A book
                // published with them hidden opens unmarked; always here,
                // so it is never mistaken for missing.
                if let book = model.openEPUB {
                    let marks = ReaderMarks.shared
                    let shown = marks.isShown(folder: book.id, base: book.base)
                    Button {
                        marks.setShown(!shown, folder: book.id, base: book.base)
                    } label: {
                        Image(systemName: "highlighter")
                            .foregroundStyle(shown ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(shown ? "Hide Marks — read the writer\u{2019}s marked text as the text around it"
                          : marks.presentation(folder: book.id, base: book.base).visible
                            ? "Show Marks" : "Show Marks — the writer marked words for you to show")
                    .accessibilityLabel(shown ? "Hide Marks" : "Show Marks")
                }
                if let foldLevelLabel {
                    Text(foldLevelLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                }
                Spacer(minLength: 0)
            }
            // The sides never set the reading's minimum width (18 Nov
            // 2026): every word here keeps its natural width, and their
            // sum became the whole reading column's minimum — wider than
            // the window gave it, so AppKit and SwiftUI fought over the
            // width until the app crashed. Squeezed, a side clips.
            .frame(minWidth: 0, maxWidth: .infinity)
            .clipped()
            // The mode words, at their natural width in the true
            // centre — the equal flexible sides either side see to it.
            HStack(spacing: 14) {
                // The AI group stands left of Default: the on-device
                // model's readings of the open book, unfolding in place
                // like the Outline group.
                if model.openEPUB != nil {
                    aiGroup
                    // No | between ] and the first mode word when AI is open,
                    // or when the Default group's bracket is open.
                    if !aiShowsExpanded && !defaultShowsExpanded { separator }
                }
                ForEach(Array(modes.enumerated()), id: \.element) { index, mode in
                    // Spread has no word of its own: the Scroll word flips
                    // to it (below); its groups still follow in its place.
                    if index > 0, mode != .horizontal {
                        // No | immediately after a ] — suppress when the
                        // preceding mode's group is open.
                        let prev = modes[index - 1]
                        let followsOpen = (prev == .scroll && outlineAvailable && outlineShape != nil)
                            || (prev == .faithful && !modes.contains(.scroll)
                                && (outlineAvailable ? outlineShape != nil : defaultShowsExpanded))
                            || (prev == .horizontal && focusContent != nil && readerMode == .focus
                                && model.openEPUB == nil)
                        if !followsOpen { separator }
                    }
                    if mode == .faithful, !modes.contains(.scroll) {
                        // OrigamiReadingView: the one Scroll | Spread word.
                        scrollSpreadWord
                        if outlineAvailable {
                            // No | after ] (defaultShowsExpanded) or before [
                            // (outlineShape != nil); show | only between two
                            // collapsed words.
                            if !defaultShowsExpanded, outlineShape == nil { separator }
                            outlineGroup
                        }
                    } else {
                        if mode == .faithful {
                            scrollSpreadWord
                        } else if mode != .horizontal {
                            modeWord(mode)
                        }
                        // References stands right of Focus — here, where
                        // Focus is a mode word of its own.
                        if mode == .focus, model.openEPUB != nil {
                            separator
                            referencesWord
                        }
                        // Map, a central mode, right after References.
                        if mode == .focus, let onMap {
                            separator
                            mapWord(onMap)
                        }
                        // In EPUBReaderView, Full Width is its own mode word
                        // and the Outline group rides beside it as before.
                        if mode == .scroll, outlineAvailable {
                            if outlineShape == nil { separator }
                            outlineGroup
                        }
                        // The Focus group rides beside Horizontal — closed,
                        // the "Focus" word; open, its four sub-modes bracketed.
                        if mode == .horizontal, let focusContent {
                            if readerMode != .focus { separator }
                            focusContent()
                            // …and here, after the Focus group (no | after
                            // its closing bracket).
                            if model.openEPUB != nil {
                                if readerMode != .focus { separator }
                                referencesWord
                            }
                            if let onMap {
                                separator
                                mapWord(onMap)
                            }
                        }
                    }
                }
            }
            .fixedSize()
            HStack(spacing: 14) {
                Spacer(minLength: 0)
                // In Map mode the right holds the Map's own tools, as
                // Author's bar does (Select | Show | Layout).
                if let trailingContent {
                    trailingContent()
                } else {
                // A volume bound from several works reads whole or one
                // article at a time; every book carries the word, a book
                // that is not bound with it dimmed.
                if model.openEPUB != nil {
                    articlesWord
                }
                if let contents, let showContents {
                    Button {
                        showContents.wrappedValue = true
                    } label: {
                        Image(systemName: "list.bullet")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(contentsDisabled)
                    .help("Contents — every section, one click away")
                    .accessibilityLabel("Contents")
                    .popover(isPresented: showContents) { contents() }
                }
                // Linked Abstract (16 Nov 2026, Frode): the abstract's
                // {→ Section} links into the paper, on or off.
                Button {
                    abstractLinksOn.toggle()
                } label: {
                    Text("Linked Abstract")
                        .font(.callout.weight(abstractLinksOn ? .semibold : .regular))
                        .foregroundStyle(abstractLinksOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .fixedSize()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(abstractLinksOn ? "Hide the abstract's links into the paper"
                                      : "Link each sentence of the abstract to the parts of the paper that take it up")
                if let typeMenu {
                    Menu {
                        typeMenu()
                    } label: {
                        Text("Aa")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .menuIndicator(.hidden)
                    .buttonStyle(.plain)
                    .fixedSize()
                    .help("The reading's type: size, spacing, measure, marks, glossary, colour")
                }
                if let accessoryContent {
                    Rectangle()
                        .fill(.quaternary)
                        .frame(width: 1, height: 14)
                    accessoryContent()
                }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .clipped()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        // Nor does the bar as a whole: it takes the width it is given.
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(readerTheme.background(for: colorScheme) ?? Color(nsColor: .textBackgroundColor))
        .overlay(alignment: .top) { Divider() }
    }

    private var separator: some View {
        Rectangle()
            .fill(.quaternary)
            .frame(width: 1, height: 14)
    }

    /// The mode words' switch: a true cut, no animation. Animating the
    /// swap runs the departing WebView (and the material capsules)
    /// through transitions, and macOS 27 escalates a platform view's
    /// constraint change during that flush to a crash — the same class
    /// as ContentView's full-screen notes.
    static let modeSwitch: Animation? = nil

    /// One mode word at the foot, Author's way: the chosen one in the
    /// heading ink, the others resting quiet.
    private func modeWord(_ mode: EPUBReaderMode) -> some View {
        Button {
            // From the Map, any mode word is the way back to the reading.
            if mapActive { onMap?() }
            withAnimation(Self.modeSwitch) {
                readerModeRaw = mode.rawValue
                // A mode word always shows its own view: any standing
                // fold (the Outline group's shapes), find-fold, or AI
                // reading steps aside first, otherwise it keeps the
                // screen and the word appears to do nothing.
                defaultExpanded = false
                model.readerFoldLevel = 0
                model.readingAnalysisKind = nil
                model.readingOverviewOn = false
                model.readingReferencesOn = false
                model.readerFindFoldTerm = nil
            }
        } label: {
            // A standing outline (or find-fold, or AI reading) owns the
            // bar: no word outside its group may read as active.
            let foldFree = model.readerFoldLevel == 0 && model.readerFindFoldTerm == nil
            let isActive = readerMode == mode && !mapActive
                && model.readingAnalysisKind == nil
                && !model.readingOverviewOn
                && !model.readingReferencesOn
                && (!(mode == .scroll || mode == .faithful) || foldFree)
            Text(mode.displayName)
                .font(.callout.weight(isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? AnyShapeStyle(.primary)
                                 : AnyShapeStyle(.secondary))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(mode.help)
    }

    /// Scroll and Spread as one word, as in Author and on the headset
    /// (18 Nov 2026, Frode): it names the view standing — Scroll for the
    /// column (or Full Width hosting a fold), Spread for the pages side
    /// by side — and a click flips to the other. From any other view
    /// (Focus, an AI reading, References, the Map) it returns to the one
    /// it names.
    private var scrollSpreadWord: some View {
        let spread = readerMode == .horizontal
        let foldFree = model.readerFoldLevel == 0 && model.readerFindFoldTerm == nil
        let isActive = (spread || readerMode == .faithful || readerMode == .scroll)
            && !mapActive
            && model.readingAnalysisKind == nil
            && !model.readingOverviewOn
            && !model.readingReferencesOn
            && (spread || foldFree)
        return Button {
            if mapActive { onMap?() }
            let target: EPUBReaderMode = isActive
                ? (spread ? .faithful : .horizontal)
                : (spread ? .horizontal : .faithful)
            withAnimation(Self.modeSwitch) {
                readerModeRaw = target.rawValue
                // As every mode word: the chosen view shows itself — any
                // standing fold, find-fold, or AI reading steps aside.
                defaultExpanded = false
                model.readerFoldLevel = 0
                model.readingAnalysisKind = nil
                model.readingOverviewOn = false
                model.readingReferencesOn = false
                model.readerFindFoldTerm = nil
            }
        } label: {
            Text(spread ? EPUBReaderMode.horizontal.displayName : EPUBReaderMode.faithful.displayName)
                .font(.callout.weight(isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(!isActive ? (spread ? "Back to Spread" : "Back to Scroll")
              : spread ? "Spread — pages side by side. Click for Scroll, one column"
                       : "Scroll — one column. Click for Spread, pages side by side")
    }

    // MARK: References — the cited works as a page

    /// The References word: the open document's cited works as a whole
    /// page; chosen again, back to the reading.
    /// The Map word: the book's Map in place of the reading
    /// (ReaderMapView), whose own bar carries the same word, bold, back.
    private func mapWord(_ open: @escaping () -> Void) -> some View {
        Button(action: open) {
            Text("Map")
                .font(.callout.weight(mapActive ? .semibold : .regular))
                .foregroundStyle(mapActive ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(mapActive ? "Back to the text (\u{2318}M)" : "The author\u{2019}s Map of this document (\u{2318}M)")
    }

    private var referencesWord: some View {
        Button {
            // From the Map, References opens (it never toggles off).
            if mapActive {
                onMap?()
                model.readingReferencesOn = true
                return
            }
            withAnimation(Self.modeSwitch) {
                model.readingReferencesOn.toggle()
            }
        } label: {
            Text("References")
                .font(.callout.weight(model.readingReferencesOn && !mapActive ? .semibold : .regular))
                .foregroundStyle(model.readingReferencesOn && !mapActive ? AnyShapeStyle(.primary)
                                 : AnyShapeStyle(.secondary))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("The works this document cites — by title, author, date, or on a map of who cites whom — each marked if retracted, corrected or open to read")
    }

    // MARK: The Default group — column or full width, nesting in place

    @State private var defaultExpanded = false

    /// Never expanded now: Full Width is no longer offered as a view —
    /// it only hosts a standing fold, which returns to Scroll or
    /// Horizontal when it leaves. The bracketed [ Scroll | Full Width ]
    /// form below stays unreachable rather than deleted.
    private var defaultShowsExpanded: Bool { false }

    // MARK: The AI group — the model's readings, unfolding in place

    @State private var aiExpanded = false

    /// A standing analysis keeps the group unfolded, whatever the
    /// local expansion state says.
    private var aiShowsExpanded: Bool {
        aiExpanded || model.readingAnalysisKind != nil
    }

    @ViewBuilder private var aiGroup: some View {
        if !aiShowsExpanded {
            Button {
                withAnimation(Self.modeSwitch) {
                    aiExpanded = true
                    // AI opens onto the Summary; the other readings
                    // stand unfolded beside it.
                    model.readingAnalysisKind = .summary
                }
            } label: {
                Text("AI")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("This Mac's model reads the open book — the Summary opens, Issues beside it")
        } else {
            HStack(spacing: 8) {
                Button {
                    withAnimation(Self.modeSwitch) {
                        aiExpanded = false
                        model.readingAnalysisKind = nil
                    }
                } label: {
                    Text("[")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Fold the AI group away — back to the reading")
                .accessibilityLabel("Close AI reading")
                aiWord(.summary)
                separator
                aiWord(.issues)
                Text("]")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    /// One reading chosen: it takes the whole page — or, chosen again
    /// while standing, the page returns (the Outline group's toggles).
    private func aiWord(_ kind: ReadingAnalysisKind) -> some View {
        Button {
            withAnimation(Self.modeSwitch) {
                model.readingAnalysisKind =
                    model.readingAnalysisKind == kind ? nil : kind
            }
        } label: {
            Text(kind.displayName)
                .font(.callout.weight(model.readingAnalysisKind == kind && !mapActive
                                      ? .semibold : .regular))
                .foregroundStyle(model.readingAnalysisKind == kind && !mapActive
                                 ? AnyShapeStyle(.primary)
                                 : AnyShapeStyle(.secondary))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(kind.help)
    }

    // MARK: The Default group — column or full width, nesting in place

    @ViewBuilder private var defaultGroup: some View {
        if !defaultShowsExpanded {
            // The "Scroll" word: the column reading, nothing nested.
            Button {
                if mapActive { onMap?() }
                withAnimation(Self.modeSwitch) {
                    readerModeRaw = EPUBReaderMode.faithful.rawValue
                    model.readerFoldLevel = 0
                    model.readingAnalysisKind = nil
                    model.readingReferencesOn = false
                    model.readerFindFoldTerm = nil
                }
            } label: {
                // References owns the bar while it stands: Scroll rests.
                let isActive = (readerMode == .faithful || readerMode == .scroll)
                    && model.readingAnalysisKind == nil
                    && !model.readingReferencesOn
                    && model.readerFoldLevel == 0
                    && model.readerFindFoldTerm == nil
                    && !mapActive
                Text("Scroll")
                    .font(.callout.weight(isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("The column-width reading")
        } else {
            // Expanded: [ Scrolling | Full Width ] — active word bold.
            HStack(spacing: 8) {
                Button {
                    withAnimation(Self.modeSwitch) {
                        readerModeRaw = EPUBReaderMode.faithful.rawValue
                        defaultExpanded = false
                        model.readerFoldLevel = 0
                        model.readingAnalysisKind = nil
                        model.readerFindFoldTerm = nil
                    }
                } label: {
                    Text("[")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Return to the column reading")
                .accessibilityLabel("Return to the column reading")
                Button {
                    withAnimation(Self.modeSwitch) {
                        readerModeRaw = EPUBReaderMode.faithful.rawValue
                        defaultExpanded = false
                        model.readerFoldLevel = 0
                        model.readingAnalysisKind = nil
                        model.readerFindFoldTerm = nil
                    }
                } label: {
                    let quiet = model.readerFoldLevel > 0 || mapActive
                        || model.readingAnalysisKind != nil
                        || model.readerFindFoldTerm != nil
                    Text("Scrolling")
                        .font(.callout.weight(readerMode == .faithful && !quiet
                                              ? .semibold : .regular))
                        .foregroundStyle(readerMode == .faithful && !quiet
                                         ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("The column-width reading — centred, measured")
                separator
                Button {
                    withAnimation(Self.modeSwitch) {
                        readerModeRaw = EPUBReaderMode.scroll.rawValue
                        defaultExpanded = false
                        model.readerFoldLevel = 0
                        model.readingAnalysisKind = nil
                        model.readerFindFoldTerm = nil
                    }
                } label: {
                    let quietWide = model.readerFoldLevel > 0 || mapActive
                        || model.readingAnalysisKind != nil
                        || model.readerFindFoldTerm != nil
                    Text("Full Width")
                        .font(.callout.weight(readerMode == .scroll && !quietWide
                                              ? .semibold : .regular))
                        .foregroundStyle(readerMode == .scroll && !quietWide
                                         ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("The full window width — no column margins")
                Text("]")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: The Outline group — Author's foot, unfolding in place

    private enum OutlineShape {
        case outline, overview, citations
    }

    /// Which shape the fold stands in, read from the shared fold level
    /// and target — ⌘− folding by hand still reads as Outline.
    private var outlineShape: OutlineShape? {
        // Overview is its own page now, not a fold.
        if model.readingOverviewOn { return .overview }
        guard model.readerFoldLevel > 0 else { return nil }
        switch OrigamiReadingView.FoldTarget(rawValue: foldTargetRaw) ?? .headings {
        case .citations: return .citations
        case .concepts, .names: return .overview
        case .headings: return model.readerFoldLevel == 1 ? .overview : .outline
        }
    }

    @ViewBuilder private var outlineGroup: some View {
        if outlineShape == nil {
            Button {
                choose(.outline)
            } label: {
                Text("Outline")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Fold the document into its outline — headings alone; Overview and Citations unfold beside it")
            .accessibilityLabel("Outline")
        } else {
            HStack(spacing: 8) {
                Text("[")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                shapeWord("Outline", .outline,
                          help: "Headings alone — the document's skeleton")
                separator
                shapeWord("Overview", .overview,
                          help: "Each section with pictures of the people, places and organisations it mentions, its names, Marked and bold lines, and your highlights and comments — as in Author (⌘−)")
                separator
                shapeWord("Citations", .citations,
                          help: "Headings with the works each section cites")
                Text("]")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func shapeWord(_ title: String, _ shape: OutlineShape, help: String) -> some View {
        Button {
            choose(shape)
        } label: {
            Text(title)
                .font(.callout.weight(outlineShape == shape && !mapActive ? .semibold : .regular))
                .foregroundStyle(outlineShape == shape && !mapActive ? AnyShapeStyle(.primary)
                                 : AnyShapeStyle(.secondary))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    /// One shape chosen: fold to it — or, chosen again while standing,
    /// unfold (Author's toggles). The fold lives on the native flow, so
    /// choosing from the book's own pages moves the reading to Scroll.
    private func choose(_ shape: OutlineShape) {
        withAnimation(Self.modeSwitch) {
            // An Outline shape replaces any standing find-fold — and a
            // standing AI reading: the foot's words always answer with
            // their own view.
            model.readerFindFoldTerm = nil
            model.readingAnalysisKind = nil
            if outlineShape == shape {
                model.restoreModeAfterFold()
                model.readerFoldLevel = 0
                model.readingOverviewOn = false
                return
            }
            // Overview is a whole page, as in Author, not a fold of the
            // reading: it leaves the mode as it stands.
            if shape == .overview {
                model.readingOverviewOn = true
                return
            }
            model.readingOverviewOn = false
            // The fold lives on the native flow: whatever mode the
            // reading stood in, folding hosts it in the native flow —
            // and the view it came from is noted, to return to.
            model.rememberModeBeforeFold()
            defaultExpanded = false
            if readerMode != .scroll {
                readerModeRaw = EPUBReaderMode.scroll.rawValue
            }
            switch shape {
            case .outline:
                foldTargetRaw = OrigamiReadingView.FoldTarget.headings.rawValue
                model.readerFoldLevel = 2
            case .overview:
                foldTargetRaw = OrigamiReadingView.FoldTarget.concepts.rawValue
                model.readerFoldLevel = 1
            case .citations:
                foldTargetRaw = OrigamiReadingView.FoldTarget.citations.rawValue
                model.readerFoldLevel = 2
            }
        }
    }
}

/// An annotation paired with where it landed in this document.
private struct ResolvedAnnotation: Identifiable {
    let annotation: WebAnnotation
    let resolution: AnnotationAnchor.Resolution
    var id: String { annotation.id }
}

/// One comment shown beneath its paragraph, with who and when.
/// One note standing on the page where it was written: its first
/// sentence at a third of the body size, on paper-white (light mode) or
/// ink-black (dark). A click opens the whole note; click-and-hold drags
/// it anywhere on the page, remembered on this Mac.
struct MarginNoteView: View {
    @Environment(\.colorScheme) private var colorScheme
    let note: WebAnnotation
    let fontSize: CGFloat
    let position: CGPoint
    let onMove: (CGPoint) -> Void
    let onOpen: () -> Void

    @State private var drag: CGSize = .zero

    @State private var hovering = false

    /// A float's slip has no body — the quoted words themselves stand.
    private var quotedExact: String? {
        for selector in note.target.selectors {
            if case .quote(let exact, _, _) = selector { return exact }
        }
        return nil
    }

    /// The first sentence, "…" trailing when the note carries more.
    private var slipText: String {
        Self.slipText(for: note.body?.value ?? quotedExact ?? "")
    }

    static func slipText(for whole: String) -> String {
        let sentences = OrigamiReading.sentences(of: whole)
        guard let first = sentences.first?
            .trimmingCharacters(in: .whitespacesAndNewlines), !first.isEmpty
        else { return whole }
        return sentences.count > 1 ? first + " …" : first
    }

    private var paper: Color {
        colorScheme == .dark ? Color(white: 0.13) : .white
    }

    /// The slip's own type, as AppKit measures and SwiftUI draws it.
    private var slipFont: NSFont {
        Self.slipFont(ofSize: fontSize)
    }

    static func slipFont(ofSize fontSize: CGFloat) -> NSFont {
        let size = max(fontSize, 10)
        let descriptor = NSFont.systemFont(ofSize: size).fontDescriptor
            .withDesign(.serif)?
            .withSymbolicTraits(.italic)
        return descriptor.flatMap { NSFont(descriptor: $0, size: size) }
            ?? NSFont.systemFont(ofSize: size)
    }

    /// The text's own extent, wrapped at the slip's measure — the card
    /// is never wider (or taller) than the words ask.
    private var textSize: CGSize {
        let bounds = (slipText as NSString).boundingRect(
            with: NSSize(width: 170, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: slipFont])
        return CGSize(width: ceil(bounds.width), height: ceil(bounds.height))
    }

    /// The whole card's extent for these words at this size — the text
    /// measured as above, the paddings added — so a placement can be
    /// aimed before the slip exists.
    static func cardSize(for whole: String, fontSize: CGFloat) -> CGSize {
        let bounds = (slipText(for: whole) as NSString).boundingRect(
            with: NSSize(width: 170, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: slipFont(ofSize: fontSize)])
        return CGSize(width: ceil(bounds.width) + 23,
                      height: ceil(bounds.height) + 16)
    }

    var body: some View {
        Text(slipText)
            .font(Font(slipFont as CTFont))
            .foregroundStyle(colorScheme == .dark
                             ? Color(white: 0.85) : Color(white: 0.25))
            .multilineTextAlignment(.leading)
            .frame(width: textSize.width, height: textSize.height,
                   alignment: .topLeading)
            .padding(.leading, 13)
            .padding(.trailing, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(paper)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.55 : 0.16),
                            radius: hovering ? 5 : 2.5, y: hovering ? 2.5 : 1.5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Color.primary.opacity(0.08)))
            // The slip's quiet spine — the lab's ember, a thread of
            // identity without a post-it's shout. An overlay, so the
            // card's height is the text's alone.
            .overlay(alignment: .leading) {
                UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 5)
                    .fill(EmberIconLabelStyle.ember.opacity(0.85))
                    .frame(width: 3)
            }
            .scaleEffect(hovering ? 1.02 : 1)
            .animation(.easeOut(duration: 0.15), value: hovering)
            .onHover { hovering = $0 }
            .onTapGesture(perform: onOpen)
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { value in
                        drag = value.translation
                    }
                    .onEnded { value in
                        onMove(CGPoint(x: position.x + value.translation.width,
                                       y: position.y + value.translation.height))
                        drag = .zero
                    })
            .position(x: position.x + drag.width, y: position.y + drag.height)
            .help("Click to open — drag to move")
    }
}

#Preview("Margin note slips") {
    ZStack(alignment: .topLeading) {
        Color(nsColor: .textBackgroundColor)
        MarginNoteView(
            note: WebAnnotation(
                motivation: WebAnnotation.Motivation.commenting,
                body: WebAnnotation.TextualBody(
                    value: "This argument echoes Engelbart's bootstrapping. Worth comparing with the 1962 framework paper in detail."),
                target: WebAnnotation.Target(source: "origamitext://open/x", selectors: [])),
            fontSize: 10.5,
            position: CGPoint(x: 130, y: 60),
            onMove: { _ in }, onOpen: {})
        MarginNoteView(
            note: WebAnnotation(
                motivation: WebAnnotation.Motivation.commenting,
                body: WebAnnotation.TextualBody(value: "Ask Mark about this."),
                target: WebAnnotation.Target(source: "origamitext://open/x", selectors: [])),
            fontSize: 10.5,
            position: CGPoint(x: 150, y: 160),
            onMove: { _ in }, onOpen: {})
    }
    .frame(width: 420, height: 240)
}

/// The page behind the paragraphs: a ctrl-click on no paragraph and no
/// selection offers "Note…", reporting where the click fell (top-left
/// origin, the article's coordinates) so the note can stand exactly
/// there. Paragraphs above take their own clicks; only the empty page
/// answers here.
/// A weak hand on the page surface, so menu actions elsewhere in the
/// view can convert a window point into the page's own coordinates.
final class MarginNoteSurfaceBox {
    weak var surface: MarginNoteSurface.Surface?
}

/// The Scroll flow's offset, visible height, and heading tops (in the
/// page's coordinate space), kept out of SwiftUI's state so the arrow
/// keys can read them without a redraw on every scroll.
final class ScrollPlaceBox {
    var offset: CGFloat = 0
    var height: CGFloat = 0
    var headingTops: [String: CGFloat] = [:]
}

struct MarginNoteSurface: NSViewRepresentable {
    let box: MarginNoteSurfaceBox
    /// The whole-document note's menu words — "Add Note…" until one is
    /// written, "Edit Note…" after.
    let documentNoteTitle: String
    let onNote: (CGPoint) -> Void
    let onDocumentNote: () -> Void

    final class Surface: NSView {
        var onNote: ((CGPoint) -> Void)?
        var onDocumentNote: (() -> Void)?
        var documentNoteTitle = "Add Note…"
        override var isFlipped: Bool { true }

        override func menu(for event: NSEvent) -> NSMenu? {
            let point = convert(event.locationInWindow, from: nil)
            let menu = NSMenu()
            menu.allowsContextMenuPlugIns = false
            // The note on the whole document first — then the slip
            // standing at this spot on the page.
            let docItem = NSMenuItem(title: documentNoteTitle,
                                     action: #selector(documentNote(_:)),
                                     keyEquivalent: "")
            docItem.target = self
            menu.addItem(docItem)
            let item = NSMenuItem(title: "Note Here…", action: #selector(note(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = NSValue(point: point)
            menu.addItem(item)
            return menu
        }

        @objc private func note(_ sender: NSMenuItem) {
            guard let value = sender.representedObject as? NSValue else { return }
            onNote?(value.pointValue)
        }

        @objc private func documentNote(_ sender: NSMenuItem) {
            onDocumentNote?()
        }
    }

    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        view.onNote = onNote
        view.onDocumentNote = onDocumentNote
        view.documentNoteTitle = documentNoteTitle
        box.surface = view
        return view
    }

    func updateNSView(_ view: Surface, context: Context) {
        view.onNote = onNote
        view.onDocumentNote = onDocumentNote
        view.documentNoteTitle = documentNoteTitle
        box.surface = view
    }
}

/// The opened annotation: the whole note, editable, with the reader's
/// three verbs — Delete it, Copy it as a citation to this document
/// (the note riding in the citation's Annotation field, for Author),
/// or Save the rewrite.
/// One annotation opened: the reader's note to write, or a lifted quote
/// to read. Shared by the native reading views and the faithful page's
/// screen, so a slip opens the same way whichever reading it floats over.
struct AnnotationEditorSheet: View {
    let text: String
    /// A lifted quote is the DOCUMENT's words, not the reader's note:
    /// shown whole and read-only, with the verbs alone to act — a click
    /// on a slip must not be able to rewrite what was lifted (and its
    /// note body is empty, so an editable box would offer to overwrite
    /// the passage with whatever was typed into it).
    var editable: Bool = true
    let onDelete: () -> Void
    let onCopy: (String) -> Void
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(editable ? "Annotation" : "Lifted Quote").font(.headline)
            if editable {
                TextEditor(text: $draft)
                    .font(.body)
                    .frame(minHeight: 140)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            } else {
                ScrollView {
                    Text(text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(minHeight: 140, maxHeight: 280)
            }
            HStack {
                Button("Delete", role: .destructive) {
                    onDelete()
                    dismiss()
                }
                Spacer()
                Button("Copy") {
                    onCopy(draft)
                    dismiss()
                }
                .help("Copy as a citation to this document, your annotation in its Annotation field — paste into Author")
                if editable {
                    Button("Save") {
                        onSave(draft)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { draft = text }
    }
}

/// The comment sheet: the paragraph being commented on, and the note.
private struct ReadingCommentComposer: View {
    let preview: String
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Comment").font(.headline)
            Text(preview)
                .lineLimit(4)
                .foregroundStyle(.secondary)
            TextField("Your note…", text: $text, axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(text)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 440)
    }
}

/// The whole-document annotation sheet: one note describing the
/// document itself, opened from the header pill. Saving empty text
/// removes the annotation. Lift carries the draft into its own window
/// (LiftedAnnotationWindow) — room to write, free to browse — still
/// bound to this document.
struct DocumentAnnotationComposer: View {
    let title: String
    let text: String
    let onSave: (String) -> Void
    let onLift: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Annotate Document").font(.headline)
            Text(title)
                .lineLimit(2)
                .foregroundStyle(.secondary)
            TextField("Your annotation…", text: $draft, axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Lift") {
                    dismiss()
                    onLift(draft)
                }
                .help("Write in a window of its own — read anything meanwhile; the annotation stays this document's")
                if !text.isEmpty {
                    Button("Remove", role: .destructive) {
                        onSave("")
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.isEmpty
                          && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 440)
        .onAppear { draft = text }
    }
}

/// A lifted document annotation: the address and title it belongs to,
/// and the draft as it stood when lifted — the value a lifted window
/// opens on.
nonisolated struct LiftedAnnotation: Codable, Hashable {
    var address: String
    var title: String
    var draft: String
}

/// The lifted annotation in its own window, titled with the article:
/// a full text editor to think in, while the main window reads
/// whatever it likes. Save writes the annotation to the original
/// document; the association never moves.
struct LiftedAnnotationWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let target: LiftedAnnotation

    @State private var draft = ""
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(target.title)
                .font(.headline)
                .lineLimit(2)
                .foregroundStyle(.secondary)
            TextEditor(text: $draft)
                .font(.body)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                if model.documentAnnotation(forAddress: target.address) != nil {
                    Button("Remove", role: .destructive) {
                        model.setDocumentAnnotation("", forAddress: target.address)
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.setDocumentAnnotation(draft, forAddress: target.address)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                          && model.documentAnnotation(forAddress: target.address) == nil)
            }
        }
        .padding(16)
        .frame(minWidth: 480, minHeight: 360)
        .navigationTitle(target.title)
        .onAppear {
            guard !loaded else { return }
            draft = target.draft
            loaded = true
        }
    }
}

/// One of the document's own concept definitions — the glossary the
/// author shipped inside the document.
private struct ConceptSheet: View {
    let concept: LiquidDoc.Concept
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(concept.name).font(.title2).bold()
            if !concept.description.isEmpty {
                Text(concept.description)
            } else {
                Text("The document names this concept but carries no description.")
                    .foregroundStyle(.secondary)
            }
            if let tag = concept.tag, !tag.isEmpty {
                Label(tag, systemImage: "tag")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(concept.urls, id: \.self) { url in
                if let link = URL(string: url) {
                    Link(url, destination: link).font(.caption)
                }
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 420, maxWidth: 520)
    }
}

/// One figure window's identity: the document and the image
/// paragraph. The window resolves the pixels itself, so the value
/// stays small enough to route through the scene system.
struct FigureWindowValue: Codable, Hashable {
    /// The document's address — or, from the faithful view, the book's
    /// shelf folder; the resolver answers to either.
    let docID: String
    let paragraphID: String
}

/// The figure in its own window (macOS): the image with its printed
/// caption, standing beside the reading until the reader closes it.
struct FigureWindowView: View {
    @Environment(AppModel.self) private var model
    let target: FigureWindowValue

    private var resolved: (doc: LiquidDoc, asset: LiquidDoc.Asset)? {
        guard let doc = model.figureWindowDoc(id: target.docID),
              let paragraph = doc.body?.first(where: { $0.id == target.paragraphID }),
              let reference = LiquidDoc.imageReference(in: paragraph.text),
              let asset = doc.assets.first(where: { $0.id == reference.id })
        else { return nil }
        return (doc, asset)
    }

    var body: some View {
        Group {
            if let resolved {
                VStack(spacing: 10) {
                    if let image = decodedImage(for: resolved.asset) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Label(resolved.asset.filename, systemImage: "photo")
                            .foregroundStyle(.secondary)
                    }
                    if let caption = resolved.asset.alt, !caption.isEmpty {
                        Text(caption)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(14)
            } else {
                Text("The figure is not in this library's copy of the document.")
                    .foregroundStyle(.secondary)
                    .padding(30)
            }
        }
        // The window opens at the image's own proportions — fit within
        // a sane cap, the caption's allowance added — and stays freely
        // resizable, the image scaling with it.
        .frame(minWidth: 320, idealWidth: fittedSize.width,
               minHeight: 240, idealHeight: fittedSize.height)
        .navigationTitle(resolved.flatMap { figureLabel($0.asset) } ?? "Figure")
    }

    /// The image's proportions as a window size: fit under 900 points a
    /// side (never enlarged past 1.5×), the caption's lines allowed for.
    private var fittedSize: CGSize {
        guard let asset = resolved?.asset,
              let image = decodedImage(for: asset),
              image.size.width > 0, image.size.height > 0
        else { return CGSize(width: 640, height: 560) }
        let maxSide: CGFloat = 900
        let scale = min(1.5, maxSide / image.size.width, maxSide / image.size.height)
        let captionAllowance: CGFloat =
            (resolved?.asset.alt?.isEmpty == false) ? 64 : 0
        return CGSize(width: max(320, image.size.width * scale + 28),
                      height: max(240, image.size.height * scale + captionAllowance + 28))
    }

    /// "Figure 3" from the caption's own opening, when it carries one.
    private func figureLabel(_ asset: LiquidDoc.Asset) -> String? {
        guard let alt = asset.alt,
              let match = alt.range(of: #"^(Figure|Table) \d+"#,
                                    options: .regularExpression)
        else { return nil }
        return String(alt[match])
    }
}

/// The figure a jump link names, shown in place — the visionOS form,
/// where the sheet carries Lift into Space (.origamiLiftImage) so the
/// scene can stand the image in the room beside the reading. On the
/// Mac the figure opens in its own window instead (FigureWindowView).
struct FigureJumpSheet: View {
    @Environment(\.dismiss) private var dismiss
    let doc: LiquidDoc
    let paragraphID: String

    private var asset: LiquidDoc.Asset? {
        guard let paragraph = doc.body?.first(where: { $0.id == paragraphID }),
              let reference = LiquidDoc.imageReference(in: paragraph.text)
        else { return nil }
        return doc.assets.first { $0.id == reference.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let asset {
                ScrollView {
                    OrigamiAssetView(asset: asset, doc: doc)
                }
            } else {
                Text("The figure is not in this copy of the document.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                #if os(visionOS)
                Button("Lift into Space") {
                    if let asset {
                        NotificationCenter.default.post(
                            name: .origamiLiftImage, object: nil,
                            userInfo: ["docID": doc.id, "assetID": asset.id])
                    }
                    dismiss()
                }
                #endif
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 400, maxWidth: 680, maxHeight: 640)
    }
}

/// One endnote, revealed by its dagger: the note's text with its
/// conventions rendered — links included, live.
private struct EndnoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let text: AttributedString
    var recording: URL? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Note").font(.headline)
            ScrollView {
                Text(text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 260)
            HStack {
                if let recording { NoteRecordingButton(url: recording) }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 380, maxWidth: 480)
    }
}

/// The card of a cited source, opened by tapping its citation in the
/// body — in the native styles and the faithful WebView alike: the
/// reference entry parsed into title, credit, venue, and DOI, the raw
/// BibTeX one copy away — and, when the cited document is a book in
/// this library, the way to open it at the very paragraph.
struct CitationCardSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let doc: LiquidDoc
    let key: String
    /// The work's marks from the References page — Retracted, Preprint,
    /// Foundational… — shown under the title, each with its reason.
    var marks: [ReferenceStatus.Mark] = []
    /// The work's keys for the reader's removals (ReferenceStatus); nil
    /// when the marks are not the reader's to change.
    var markWorkKeys: [String]? = nil
    /// Removals made in this card, so a pill goes the moment it is removed.
    @State private var removedHere: Set<String>?
    /// The References map's own works: a cited work that is also one of
    /// this document's references answers with its card key, and its
    /// row in "Cites N works" wears an arrow that opens that card.
    var siblingKey: ((CitationGraph.CitedRef) -> String?)? = nil
    var openSibling: ((String) -> Void)? = nil
    /// The citation graph's key for this work, when the caller already
    /// knows it (the References page keys by the raw BibTeX title).
    var graphKey: String? = nil
    /// A work from the "Cites" list, double-clicked: its own card, looked
    /// up the way every card is.
    @State private var lookedUp: LookedUpWork?

    private var reference: LiquidDoc.Reference? {
        if let direct = doc.references.first(where: { $0.id == key }) { return direct }
        // An internal citation: the link to the cited document carries
        // its own BibTeX — the card reads it the same way.
        if let bibtex = doc.links.first(where: { $0.to == key })?.bibtex {
            return LiquidDoc.Reference(id: key, bibtex: bibtex)
        }
        return nil
    }

    private var record: BibTeXRecord? {
        reference.flatMap { BibTeXRecord.records(in: $0.bibtex).first }
    }

    /// What the lookup services gathered about the work — the abstract
    /// the package did not carry, the TL;DR, an open-access way in.
    /// See CitationLookup.swift.
    @State private var enrichment: CitationLookup.Enrichment?
    @State private var lookingUp = false

    /// What this cited work itself cites — the second-order references
    /// the longer Maps draw. See CitationGraph.swift.
    @State private var graph: CitationGraph.Entry?
    @State private var fetchingGraph = false

    /// The imported reference datasets' answer for this citation, when
    /// one resolves it, and whether the cited work is also on this shelf
    /// (worth an Open button even with no dataset imported). See
    /// ReferenceDatasets.swift.
    @State private var datasetMatch: ReferenceMatch?
    @State private var libraryMatch: EPUBRecord?

    /// The address a vm-id field carries: the cited document in the
    /// origami id space and, after the #, the very paragraph.
    private var citedAddress: (docID: String, paragraphID: String?)? {
        guard let raw = record?.fields["vm-id"]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty
        else { return nil }
        guard let hash = raw.firstIndex(of: "#") else { return (raw, nil) }
        return (String(raw[..<hash]), String(raw[raw.index(after: hash)...]))
    }

    /// The record's own abstract when it carries one; the services'
    /// stands in otherwise.
    private var recordAbstract: String? {
        if let abstract = record?.fields["abstract"],
           !abstract.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return abstract.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Annotation-style entries (no title, no author) carry their text
        // in the BibTeX `note` field. Treat it as the abstract so the card
        // shows the content and skips the citation-lookup spinner (which
        // would spin forever with no searchable fields to submit).
        if let note = record?.fields["note"],
           record?.title.isEmpty == true,
           record?.author.isEmpty == true,
           !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return note.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let record {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: record.shelvesAsBook ? "book.closed" : "doc.text")
                        .font(.title2)
                        .foregroundStyle(.tint)
                        .frame(width: 44, height: 44)
                        .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.title.isEmpty ? "Untitled" : record.title)
                            .font(.title3).bold()
                        if !record.displayAuthors.isEmpty {
                            Text(record.displayAuthors)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if !marks.isEmpty {
                    marksSection
                }
                if let abstract = recordAbstract ?? enrichment?.abstract {
                    // The abstract reads as the body does — the card is
                    // a page to read, not a footnote.
                    let readingFont = AppFonts.body(
                        NSFont.preferredFont(forTextStyle: .body).pointSize + 2)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            if let tldr = enrichment?.tldr {
                                Text("TL;DR \u{2014} \(tldr)")
                                    .font(readingFont)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Text(abstract)
                                .font(readingFont)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxHeight: 300)
                    if recordAbstract == nil, let source = enrichment?.source, !source.isEmpty {
                        Text("Abstract via \(source)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                } else if let tldr = enrichment?.tldr {
                    // No abstract anywhere, but the AI summary answers.
                    Text("TL;DR \u{2014} \(tldr)")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Summary via \(enrichment?.source ?? "")")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else if lookingUp {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Looking up the work\u{2026}")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    // The record's own fields lead; the services fill
                    // what it left blank.
                    let year = record.year.isEmpty ? (enrichment?.year ?? "") : record.year
                    if !year.isEmpty {
                        LabeledContent("Year", value: year)
                            .font(.callout)
                    }
                    if let venue = [record.fields["journal"], record.fields["booktitle"],
                                    record.fields["series"], enrichment?.venue]
                        .compactMap({ $0 }).first(where: { !$0.isEmpty }) {
                        LabeledContent("Published in", value: venue)
                            .font(.callout)
                    }
                    let doi = record.fields["doi"].flatMap { $0.isEmpty ? nil : $0 }
                        ?? enrichment?.doi
                    if let doi, let link = URL(string: "https://doi.org/\(doi)") {
                        LabeledContent("DOI") {
                            Link("doi.org/\(doi)", destination: link)
                        }
                        .font(.callout)
                    }
                    if let openAccess = enrichment?.openAccessURL,
                       let link = URL(string: openAccess) {
                        LabeledContent("Open access") {
                            Link("Read the full text", destination: link)
                        }
                        .font(.callout)
                    }
                    renditionsRow(record)
                }
                citesSection(record)
                if let match = datasetMatch {
                    ReferenceDatasetCardSection(
                        match: match,
                        libraryDocumentTitle: libraryMatch?.title,
                        onOpenLibraryDocument: libraryMatch.map { found in
                            {
                                dismiss()
                                model.openEPUBRecord(withID: found.id)
                            }
                        },
                        onCopyCitation: { copyMergedCitation(match) })
                }
            } else if let reference {
                // No parseable BibTeX to render a card from — the raw
                // entry is all there is to show.
                Text("This entry's BibTeX did not parse; the raw entry:")
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(reference.bibtex)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
                .padding(8)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            } else {
                Text("The document's reference list has no entry \u{201C}\(key)\u{201D}.")
                    .foregroundStyle(.secondary)
            }

            HStack {
                if let reference {
                    Button("Copy BibTeX", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(reference.bibtex, forType: .string)
                    }
                    .help("The reference's BibTeX entry, whole")
                }
                if let rec = record {
                    Button("View as Tree", systemImage: "arrow.triangle.branch") {
                        dismiss()
                        model.showCitationTree(
                            title: rec.title,
                            author: rec.author,
                            year: Int(rec.year.prefix(4)),
                            doi: rec.fields["doi"]?.lowercased())
                    }
                    .help("Show what this work cites and what cites it")
                    Button("Online") {
                        var terms = ["\"\(rec.title)\""]
                        let authors = rec.displayAuthors
                        if !authors.isEmpty { terms.append(authors) }
                        let year = String(rec.year.prefix(4))
                        if !year.isEmpty { terms.append(year) }
                        var components = URLComponents(string: "https://www.google.com/search")!
                        components.queryItems = [URLQueryItem(name: "q",
                                                              value: terms.joined(separator: " "))]
                        if let url = components.url { openURL(url) }
                    }
                    .help("Search the web for this work — title, author, year")
                }
                Spacer()
                if let address = citedAddress,
                   model.epubRecord(forAddress: address.docID) != nil
                    || address.docID == AppModel.userGuideID {
                    // The entry names the cited document by address —
                    // and this library holds it: open it right there,
                    // at the very paragraph the citation quotes.
                    Button("Open Original") {
                        dismiss()
                        model.openEPUB(address: address.docID,
                                       fragment: address.paragraphID)
                    }
                    .keyboardShortcut(.defaultAction)
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                } else if model.epubRecord(forAddress: key) != nil {
                    // An internal citation: its key IS the cited
                    // document's address, and the book is here.
                    Button("Open Original") {
                        dismiss()
                        model.openEPUB(address: key, fragment: nil)
                    }
                    .keyboardShortcut(.defaultAction)
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                } else if let found = libraryMatch {
                    // A plain ACM citation names no address — but the
                    // work itself stands on this shelf, matched by DOI
                    // or by title and year. The local copy opens.
                    Button("Open in Library") {
                        dismiss()
                        model.openEPUBRecord(withID: found.id)
                    }
                    .keyboardShortcut(.defaultAction)
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                } else if let url = record?.webURL {
                    if let rec = record,
                       !model.acquisitions.contains(where: { $0.id == key }) {
                        Button("Acquire") {
                            model.addAcquisition(
                                key: key,
                                title: rec.title,
                                author: rec.displayAuthors,
                                year: Int(rec.year.prefix(4)),
                                doi: rec.fields["doi"] ?? enrichment?.doi)
                            dismiss()
                        }
                    }
                    Button("Open on the Web") {
                        openURL(url)
                    }
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    if let rec = record,
                       !model.acquisitions.contains(where: { $0.id == key }) {
                        Button("Acquire") {
                            model.addAcquisition(
                                key: key,
                                title: rec.title,
                                author: rec.displayAuthors,
                                year: Int(rec.year.prefix(4)),
                                doi: rec.fields["doi"] ?? enrichment?.doi)
                            dismiss()
                        }
                    }
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 680, maxWidth: 900)
        .sheet(item: $lookedUp) { work in
            CitationCardSheet(doc: work.doc, key: work.id)
        }
        // What the package left out, the services fill in: the cache
        // answers free; the network is asked only when the record
        // carries no abstract of its own (Settings ▸ Reading turns
        // lookups off entirely).
        .task(id: key) {
            guard let record else { return }
            // The imported reference datasets' answer, alongside the
            // services — neither waits for the other.
            Task { await resolveDatasetMatch(record) }
            // The citation graph's answer, when the quiet prefetch (or
            // an earlier ask) already holds it.
            graph = CitationGraph.cached(forKey: graphKey ?? CitationGraph.key(
                title: record.title, author: record.fields["author"] ?? ""))
            if let cached = CitationLookup.cached(for: record) {
                enrichment = cached
                return
            }
            guard recordAbstract == nil, CitationLookup.isEnabled else { return }
            lookingUp = true
            enrichment = await CitationLookup.enrich(record)
            lookingUp = false
        }
    }

    /// Asks the reference dataset store with what the citation itself
    /// carries, then the library independently — a cited paper on this
    /// shelf earns Open even when no dataset is imported.
    private func resolveDatasetMatch(_ record: BibTeXRecord) async {
        let families = (record.fields["author"] ?? "")
            .components(separatedBy: " and ")
            .map { name -> String in
                let trimmed = name.trimmingCharacters(in: .whitespaces)
                // "Shipman, Frank M." names the family first; otherwise
                // the last word carries it.
                if let comma = trimmed.firstIndex(of: ",") {
                    return String(trimmed[..<comma]).trimmingCharacters(in: .whitespaces)
                }
                return trimmed.split(separator: " ").last.map(String.init) ?? trimmed
            }
            .filter { !$0.isEmpty }
        let year = Int(record.year.prefix(4))
        let match = await model.referenceStore.lookup(CitationQuery(
            doi: record.fields["doi"],
            title: record.title.isEmpty ? nil : record.title,
            year: year,
            firstAuthorFamily: families.first,
            authorFamilies: families))
        datasetMatch = match
        libraryMatch = model.libraryEPUBRecord(
            doi: record.fields["doi"],
            datasetDOI: match?.record.doi,
            title: record.title.isEmpty ? match?.record.title : record.title,
            year: year ?? match?.record.year)
    }

    /// `vm-source-*` fields — the citation carries the same work in more
    /// than one rendition, each with its own high-resolution anchor; the
    /// reader chooses which original to open. The EPUB rendition is not
    /// listed here because vm-id's Open Original already covers it.
    @ViewBuilder private func renditionsRow(_ record: BibTeXRecord) -> some View {
        let clean: (String?) -> String? = { value in
            value.flatMap {
                let t = $0.trimmingCharacters(in: .whitespaces)
                return t.isEmpty ? nil : t
            }
        }
        let hypermedia = clean(record.fields["vm-source-seed"])
        let pdf = clean(record.fields["vm-source-pdf"])
        let web = clean(record.fields["vm-source-web"])
        if hypermedia != nil || pdf != nil || web != nil {
            LabeledContent("Editions") {
                HStack(spacing: 8) {
                    if let hypermedia {
                        Button("Hypermedia") {
                            dismiss()
                            Task { await model.openHypermediaURL(hypermedia) }
                        }
                        .help("Open the cited paragraph on its Hypermedia site")
                    }
                    if let pdf {
                        Button("PDF") { openRendition(pdf) }
                    }
                    if let web {
                        Button("Web") { openRendition(web) }
                    }
                }
                .controlSize(.small)
            }
            .font(.callout)
        }
    }

    /// A rendition address is a URL, or a bare DOI naming the work.
    private func openRendition(_ address: String) {
        let target: String
        if address.hasPrefix("10.") {
            let doi = address.components(separatedBy: " ").first ?? address
            target = "https://doi.org/\(doi)"
        } else {
            target = address
        }
        if let url = URL(string: target) { openURL(url) }
    }

    /// Copy the citation with the dataset record's fields filling what
    /// the entry itself lacks — DOI is the common case.
    private func copyMergedCitation(_ match: ReferenceMatch) {
        guard let reference else { return }
        var bibtex = reference.bibtex
        if let closing = bibtex.lastIndex(of: "}") {
            let fields = record?.fields ?? [:]
            func missing(_ key: String) -> Bool {
                (fields[key] ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            }
            var additions: [String] = []
            if missing("doi"), let doi = match.record.doi {
                additions.append("  doi = {\(doi)}")
            }
            if missing("url"), let url = match.record.url {
                additions.append("  url = {\(url.absoluteString)}")
            }
            if missing("keywords"), !match.record.keywords.isEmpty {
                additions.append("  keywords = {\(match.record.keywords.joined(separator: "; "))}")
            }
            if !additions.isEmpty {
                bibtex.insert(contentsOf: ",\n" + additions.joined(separator: ",\n") + "\n",
                              at: closing)
            }
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(bibtex, forType: .string)
    }

    /// What this work itself cites — the second-order references the
    /// longer Maps draw, fetched once and cached (CitationGraph).
    @ViewBuilder private func citesSection(_ record: BibTeXRecord) -> some View {
        Divider()
        if let graph, graph.found {
            DisclosureGroup {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(graph.references.enumerated()), id: \.offset) { _, cited in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                siblingArrow(siblingKey?(cited))
                                VStack(alignment: .leading, spacing: 1) {
                                    // No text selection here: a double-click
                                    // opens the work rather than picking a word.
                                    Text(cited.title)
                                        .font(.callout)
                                    let line = [cited.authors,
                                                cited.year.map(String.init) ?? ""]
                                        .filter { !$0.isEmpty }.joined(separator: " · ")
                                    if !line.isEmpty {
                                        Text(line)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { open(cited) }
                                .help("Double-click to look this work up — abstract, open copy, Acquire")
                            }
                        }
                        // Works known to the graph by DOI alone show only
                        // when they are on the map — named by this
                        // document's own entry for them.
                        ForEach(siblingsByDOIOnly(graph), id: \.self) { sibling in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                siblingArrow(sibling)
                                Text(siblingTitle(sibling))
                                    .font(.callout)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
            } label: {
                Text("Cites \(graph.references.count) works")
                    .font(.callout)
            }
            Text("References via \(graph.source)")
                .font(.caption)
                .foregroundStyle(.tertiary)
            if siblingKey != nil {
                Text("\(Image(systemName: "arrow.left")) also on this map — click to open its card")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        } else if fetchingGraph {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Asking what this work cites\u{2026}")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else if graph != nil {
            Text("The services do not list this work's references.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        } else if CitationGraph.isEnabled {
            Button("What does this work cite?") {
                fetchingGraph = true
                Task { @MainActor in
                    graph = await CitationGraph.references(
                        title: record.title,
                        author: record.fields["author"] ?? "",
                        year: Int(record.year.prefix(4)),
                        doi: record.fields["doi"]?.lowercased())
                    fetchingGraph = false
                }
            }
            .font(.callout)
            .help("The work's own reference list, from the scholarly services — how the Maps grow longer chains")
        }
    }
}

/// A work from a card's "Cites" list made into a one-reference document,
/// so its own card can look it up — abstract, TL;DR, open copy, library
/// match, its references — and offer Acquire.
struct LookedUpWork: Identifiable {
    let id: String
    let doc: LiquidDoc

    init(_ cited: CitationGraph.CitedRef, from parent: LiquidDoc) {
        // A BibTeX key ends at its first comma: letters and digits only.
        let graphKey = CitationGraph.key(title: cited.title, author: cited.authors)
        id = "cited-" + String(String.UnicodeScalarView(
            graphKey.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }
        ).prefix(60))
        func clean(_ text: String) -> String {
            text.replacingOccurrences(of: "{", with: "(").replacingOccurrences(of: "}", with: ")")
        }
        var fields = ["title = {\(clean(cited.title))}"]
        // "A, B, C et al." as BibTeX names: " and " between, "others" last.
        var authors = cited.authors
        let etAl = authors.hasSuffix(" et al.")
        if etAl { authors = String(authors.dropLast(" et al.".count)) }
        var names = authors.components(separatedBy: ", ").filter { !$0.isEmpty }
        if etAl { names.append("others") }
        if !names.isEmpty { fields.append("author = {\(clean(names.joined(separator: " and ")))}") }
        if let year = cited.year { fields.append("year = {\(year)}") }
        if let doi = cited.doi, !doi.isEmpty { fields.append("doi = {\(doi)}") }
        var doc = LiquidDoc(format: LiquidDoc.knownFormat, id: id, title: cited.title,
                            author: "", created: .now, body: [], links: [], wraps: nil,
                            fileURL: parent.fileURL)
        doc.references = [LiquidDoc.Reference(
            id: id, bibtex: "@misc{\(id),\n  " + fields.joined(separator: ",\n  ") + "\n}")]
        self.doc = doc
    }
}

extension CitationCardSheet {
    /// A double-clicked work from the "Cites" list: when it is one of this
    /// document's own references, its card here; otherwise looked up.
    func open(_ cited: CitationGraph.CitedRef) {
        if let sibling = siblingKey?(cited), sibling != key, let openSibling {
            openSibling(sibling)
        } else {
            lookedUp = LookedUpWork(cited, from: doc)
        }
    }

    /// The References page's marks, each as it shows there, with what it
    /// means and — quieter — the evidence: source, date, reason.
    /// The marks still standing: the reader's removals left out.
    private var shownMarks: [ReferenceStatus.Mark] {
        guard let markWorkKeys else { return marks }
        let removed = removedHere ?? ReferenceStatus.removedMarks(for: markWorkKeys)
        return marks.filter { !removed.contains(ReferenceStatus.markID($0)) }
    }

    var marksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(shownMarks, id: \.self) { mark in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    pill(mark)
                        .fixedSize()
                        .frame(minWidth: 96, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        if !mark.meaning.isEmpty {
                            Text(mark.meaning)
                                .font(.callout)
                        }
                        if !mark.detail.isEmpty {
                            Text(mark.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let markWorkKeys, marks.count > shownMarks.count {
                let hidden = marks.count - shownMarks.count
                Button(hidden == 1 ? "Restore 1 removed mark" : "Restore \(hidden) removed marks") {
                    ReferenceStatus.restoreMarks(for: markWorkKeys)
                    removedHere = []
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }

    /// A pill answers a click with its menu — Remove, for the reader who
    /// knows better than the indexes. Plain-text marks stay as they are.
    @ViewBuilder private func pill(_ mark: ReferenceStatus.Mark) -> some View {
        let view = ReferenceMarkView(mark: ReferencesScreen.mapMark(mark), size: 11)
        if mark.pill, let markWorkKeys {
            Menu {
                Button("Remove") {
                    ReferenceStatus.removeMark(mark, for: markWorkKeys)
                    var removed = removedHere ?? ReferenceStatus.removedMarks(for: markWorkKeys)
                    removed.insert(ReferenceStatus.markID(mark))
                    removedHere = removed
                }
            } label: {
                view
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Click to remove this mark, if you know better")
        } else {
            view
        }
    }

    /// The arrow before a cited work that is also on the map; an
    /// arrow-wide space otherwise, so the titles stand aligned.
    @ViewBuilder func siblingArrow(_ sibling: String?) -> some View {
        if let sibling, sibling != key, let openSibling {
            Button {
                openSibling(sibling)
            } label: {
                Image(systemName: "arrow.left")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 16)
            }
            .buttonStyle(.plain)
            .help("Also on this map — open its card")
        } else if siblingKey != nil {
            Color.clear.frame(width: 16, height: 1)
        }
    }

    /// The DOI-only references (OpenCitations) that are on the map,
    /// each once, and none already listed by title.
    func siblingsByDOIOnly(_ graph: CitationGraph.Entry) -> [String] {
        guard let siblingKey else { return [] }
        let titled = Set(graph.references.compactMap { siblingKey($0) })
        var seen = Set<String>()
        return (graph.citedDOIs ?? []).compactMap { doi in
            siblingKey(CitationGraph.CitedRef(title: "", authors: "", year: nil, doi: doi))
        }.filter { $0 != key && !titled.contains($0) && seen.insert($0).inserted }
    }

    /// A sibling's title, from this document's own entry for it.
    func siblingTitle(_ sibling: String) -> String {
        let bibtex = doc.references.first { $0.id == sibling }?.bibtex
            ?? doc.links.first { $0.to == sibling }?.bibtex ?? ""
        let title = BibTeXRecord.records(in: bibtex).first?.title ?? ""
        return title.isEmpty ? "Untitled" : title
    }
}

/// The document's reference list, each entry parsed into a readable
/// citation sentence, the raw BibTeX one copy away.
private struct ReferencesSheet: View {
    let doc: LiquidDoc
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("References (\(doc.references.count))").font(.headline)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
            Divider()
            // Numbered as the body's [n] citations count them.
            List(Array(OrigamiReading.readableReferences(of: doc).enumerated()),
                 id: \.element.id) { index, reference in
                Text("[\(index + 1)] \(reference.text)")
                    .textSelection(.enabled)
                    .contextMenu {
                        Button("Copy", systemImage: "doc.on.doc") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(reference.text, forType: .string)
                        }
                    }
            }
        }
        .frame(minWidth: 520, minHeight: 380)
    }
}

// MARK: - The live table

/// A live table from the document's pool: the computed grid, its header
/// ruled off — computed cells follow the inputs, and an input answers a
/// what-if that lives only as long as the view.
private struct OrigamiTableView: View {
    let table: LiquidDoc.Table

    /// The reader's what-ifs: numbers typed over the inputs, keyed
    /// "row,col" — never the document's words.
    @State private var overrides: [String: String] = [:]

    /// Whether any cell computes — a static table reads as written.
    private var live: Bool {
        table.cells.contains { row in
            row.contains { ($0.formula ?? "").isEmpty == false }
        }
    }

    /// The grid with the overrides applied and formulas recomputed.
    private var computed: [[LiquidDoc.Table.Cell]] {
        let laTable = table.laTable()
        for (key, value) in overrides {
            let parts = key.split(separator: ",")
            guard parts.count == 2, let row = Int(parts[0]), let col = Int(parts[1])
            else { continue }
            laTable.setValue(value, row: row, column: col)
        }
        laTable.recalculate()
        return LiquidDoc.Table(laTable).cells
    }

    var body: some View {
        let cells = live ? computed : table.cells
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
                    ForEach(Array(cells.enumerated()), id: \.offset) { row, rowCells in
                        GridRow {
                            ForEach(Array(rowCells.enumerated()), id: \.offset) { col, cell in
                                cellView(cell, original: table.cells[safe: row]?[safe: col],
                                         row: row, col: col)
                            }
                        }
                        if row == 0 && cells.count > 1 {
                            Divider()
                        }
                    }
                }
                .padding(10)
            }
            if live, !overrides.isEmpty {
                Button("Reset") {
                    withAnimation(.snappy) { overrides = [:] }
                }
                .buttonStyle(.link)
                .font(.caption)
                .help("Back to the document's own numbers")
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(.quaternary.opacity(0.4))
        }
    }

    @ViewBuilder
    private func cellView(_ cell: LiquidDoc.Table.Cell,
                          original: LiquidDoc.Table.Cell?,
                          row: Int, col: Int) -> some View {
        let key = "\(row),\(col)"
        if let formula = cell.formula, !formula.isEmpty {
            Text(cell.value)
                .font(cellFont(row: row))
                // A computed cell whispers what it is: a dotted line
                // under the number, the formula on the pointer.
                .underline(pattern: .dot, color: .secondary.opacity(0.5))
                .help(formula.hasPrefix("=") ? formula : "= " + formula)
                .contentTransition(.numericText())
                .animation(.snappy, value: cell.value)
        } else if live, Double((original?.value ?? cell.value)
            .replacingOccurrences(of: ",", with: "")) != nil {
            TextField("", text: overrideBinding(key, original: original?.value ?? cell.value))
                .textFieldStyle(.plain)
                .font(cellFont(row: row))
                .fixedSize()
                .foregroundStyle(overrides[key] == nil
                                 ? AnyShapeStyle(.primary)
                                 : AnyShapeStyle(Color.accentColor))
                .help("An input the maths reads — try another number; Reset restores the document's.")
        } else {
            Text(cell.value)
                .font(cellFont(row: row))
                .textSelection(.enabled)
        }
    }

    private func cellFont(row: Int) -> Font {
        AppFonts.body(14, weight: row == 0 ? .semibold : .regular)
    }

    /// Typing over an input keeps the what-if beside the document's
    /// own number; typing the original back lets the what-if go.
    private func overrideBinding(_ key: String, original: String) -> Binding<String> {
        Binding(get: { overrides[key] ?? original },
                set: { typed in
                    if typed == original {
                        overrides.removeValue(forKey: key)
                    } else {
                        overrides[key] = typed
                    }
                })
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Selection view modes

/// One selection viewed differently: the words around it grey out and
/// wait for a click to restore normal reading; the selection itself
/// shows as Flow lines or as the on-device model's rewrite.
private struct SelectionViewMode {
    enum Display: Equatable {
        /// The selection broken into reading lines at . and , marks.
        case flow
        /// The named AI verb is still thinking.
        case aiLoading(String)
        /// The model's rewrite, read in place.
        case aiResult(String)
        /// Why there is no rewrite.
        case aiFailed(String)
    }

    let paragraphID: String
    let prefix: String
    let selected: String
    let suffix: String
    var display: Display
}

/// The mode's rendering of its paragraph: grey unselected words either
/// side (click to leave the mode), the transformed selection between.
private struct SelectionModeView: View {
    let mode: SelectionViewMode
    let font: Font
    let exit: () -> Void
    @AppStorage("flowBreakOnComma") private var flowBreakOnComma = true
    @AppStorage("flowDoubleBreakOnPeriod") private var flowDoubleBreakOnPeriod = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            greyText(mode.prefix)
            switch mode.display {
            case .flow:
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(OrigamiReading.flowLines(
                        mode.selected,
                        breakOnComma: flowBreakOnComma,
                        doubleBreakOnPeriod: flowDoubleBreakOnPeriod).enumerated()),
                            id: \.offset) { _, line in
                        // An empty entry is the double break: a blank
                        // line between sentences.
                        Text(line.isEmpty ? " " : line).font(font)
                    }
                }
            case .aiLoading(let name):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("\(name)…").foregroundStyle(.secondary)
                }
            case .aiResult(let text):
                Text(text).font(font)
            case .aiFailed(let reason):
                Label(reason, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            greyText(mode.suffix)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func greyText(_ text: String) -> some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            Text(trimmed)
                .font(font)
                .foregroundStyle(.tertiary)
                .contentShape(Rectangle())
                .onTapGesture(perform: exit)
        }
    }
}

extension View {
    /// While a stretchtext is open, everything but the revealed words
    /// reads grey — a visual focus, clicks unchanged.
    @ViewBuilder
    fileprivate func dimmedForStretch(_ active: Bool) -> some View {
        if active {
            self.grayscale(1).opacity(0.4)
        } else {
            self
        }
    }

    /// While a selection view mode is on, everything unselected greys
    /// out and any click on it leaves the mode.
    @ViewBuilder
    fileprivate func greyedOut(_ active: Bool, exit: @escaping () -> Void) -> some View {
        if active {
            self
                .grayscale(1)
                .opacity(0.35)
                .overlay {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(perform: exit)
                }
        } else {
            self
        }
    }
}

// MARK: - The selectable paragraph

/// One verb of the paragraph menu, as data — built once, rendered as an
/// NSMenu on the selectable paragraphs and as SwiftUI items on the
/// table fallback.
private enum ParagraphMenuEntry {
    case action(title: String, symbol: String, run: () -> Void)
    case submenu(title: String, symbol: String, items: [(String, String, () -> Void)])
    case separator
}

/// A paragraph as an NSTextView: text selects like any Mac text, but
/// right-click shows only the reading menu — SwiftUI's selectable Text
/// always merges the system's items (Look Up, Translate, Services…)
/// into a custom context menu; AppKit lets the menu be replaced whole.
/// Links route through `onLink`, so citations still open their source
/// card.
/// A reading's sections and pages, kept while the document is the same
/// one: the same id, paragraph count and first and last paragraphs —
/// told in constant time, since it is asked many times a redraw. (A
/// different book is a new reading view altogether.) A reference box,
/// so filling it during a body pass changes no state.
final class ReadingLayoutCache {
    private var key = ""
    private var cachedSections: [OrigamiSection]?
    /// Pages by their word budget: Spread's columns, and Focus's pages
    /// sized to the screen.
    private var cachedPages: [Int: [[OrigamiSection]]] = [:]

    private func refresh(for doc: LiquidDoc) {
        let body = doc.body ?? []
        func mark(_ paragraph: LiquidDoc.Paragraph?) -> String {
            guard let paragraph else { return "" }
            return "\(paragraph.id):\(paragraph.text.utf8.count)"
        }
        let fresh = "\(doc.id)|\(body.count)|\(mark(body.first))|\(mark(body.last))"
        if fresh != key {
            key = fresh
            cachedSections = nil
            cachedPages = [:]
            cachedBylines = nil
        }
    }

    private var cachedBylines: (key: String, value: ArticleBylines)?

    func bylines(for doc: LiquidDoc, reading: String,
                 articles: () -> (articles: [BoundVolume.Article], whole: Bool)) -> ArticleBylines {
        refresh(for: doc)
        if let cachedBylines, cachedBylines.key == reading { return cachedBylines.value }
        let (list, whole) = articles()
        let built = ArticleBylines.build(body: doc.body ?? [], articles: list, wholeDocumentIsArticle: whole)
        cachedBylines = (reading, built)
        return built
    }

    func sections(for doc: LiquidDoc) -> [OrigamiSection] {
        refresh(for: doc)
        if let cachedSections { return cachedSections }
        let built = OrigamiSection.build(from: doc)
        cachedSections = built
        return built
    }

    func pages(for doc: LiquidDoc, wordsPerPage: Int = OrigamiReading.wordsPerColumn) -> [[OrigamiSection]] {
        let sections = sections(for: doc)
        if let known = cachedPages[wordsPerPage] { return known }
        let built = OrigamiReading.horizontalColumns(sections, wordsPerColumn: wordsPerPage)
        cachedPages[wordsPerPage] = built
        return built
    }
}

/// The bylines a volume's articles need: names to show under a level 1
/// heading whose next line does not already give them, and the second
/// of two identical name lines to leave out.
struct ArticleBylines {
    var added: [String: String] = [:]
    var hidden: Set<String> = []

    /// Letters and digits only, lowercased — so "By Barbara Tversky," and
    /// "Barbara Tversky" compare as the names they are.
    static func plain(_ text: String) -> String {
        let stripped = text.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "_", with: "")
        return String(stripped.lowercased().unicodeScalars.filter {
            CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0)
        }.map(Character.init))
    }

    /// Whether a line names every one of these people, and is short
    /// enough to be a byline (a name or two, an affiliation).
    static func names(_ line: LiquidDoc.Paragraph, _ authors: [String]) -> Bool {
        guard line.effectiveHeading == nil,
              line.text.split(whereSeparator: \.isWhitespace).count <= 30 else { return false }
        let plainLine = plain(line.text)
        return !authors.isEmpty && authors.allSatisfy { !plain($0).isEmpty && plainLine.contains(plain($0)) }
    }

    static func build(body: [LiquidDoc.Paragraph], articles: [BoundVolume.Article],
                      wholeDocumentIsArticle: Bool) -> ArticleBylines {
        var result = ArticleBylines()
        let named = articles.filter { !$0.authors.filter { !$0.isEmpty }.isEmpty }
        guard !named.isEmpty else { return result }
        let titles = Dictionary(named.map { (plain($0.title), $0) }, uniquingKeysWith: { first, _ in first })
        var firstLevelOne = true
        for (index, paragraph) in body.enumerated() where paragraph.effectiveHeading == 1 {
            defer { firstLevelOne = false }
            // A profile book's ids name their file ("content/work-4….html#H-…"):
            // the heading must stand in the article's own file, so the book's
            // title page never takes the byline of an article of that name.
            let parts = paragraph.id.split(separator: "#", maxSplits: 1).map(String.init)
            let file = parts.count == 2 ? parts[0] : nil
            let bare = parts.last ?? paragraph.id
            func inFile(_ article: BoundVolume.Article) -> Bool { file == nil || file == article.file }
            let article = named.first { $0.anchor != nil && ($0.anchor == paragraph.id || $0.anchor == bare) && inFile($0) }
                ?? titles[plain(paragraph.text)].flatMap { inFile($0) ? $0 : nil }
                ?? (wholeDocumentIsArticle && firstLevelOne ? named.first : nil)
            guard let article else { continue }
            let authors = article.authors.filter { !$0.isEmpty }
            // The lines straight under the heading, empty ones aside.
            let following = body[(index + 1)...].prefix(4)
                .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if let first = following.first, names(first, authors) {
                // Named already — and named twice, the second goes.
                if following.count > 1, names(following[following.startIndex + 1], authors),
                   plain(following[following.startIndex + 1].text) == plain(first.text) {
                    result.hidden.insert(following[following.startIndex + 1].id)
                }
            } else {
                result.added[paragraph.id] = authors.formatted(.list(type: .and))
            }
        }
        return result
    }
}

/// Focus's fades, as Author's Focus has them: how much of the section
/// stays at full strength around the point while the rest fades.
enum FocusFade: String {
    case none, paragraph, sentence, sentenceFlow

    static let choices: [FocusFade] = [.paragraph, .sentence, .sentenceFlow]

    var title: String {
        switch self {
        case .none: "No Fade"
        // Short (7 Dec 2026, Frode): they sat on the bar too wide.
        case .paragraph: "Paragraph"
        case .sentence: "Sentence"
        case .sentenceFlow: "Sentence Flow"
        }
    }

    var help: String {
        switch self {
        case .none: "Nothing fades"
        case .paragraph: "One paragraph at full strength, the rest faded — click a paragraph, or Space / ⇧Space"
        case .sentence: "One sentence at full strength, the rest faded — click a sentence, or Space / ⇧Space"
        case .sentenceFlow: "One sentence at full strength, the sentences either side partly — click, or Space / ⇧Space"
        }
    }
}

/// Where a fade stands: a paragraph, and a sentence within it.
struct FadePoint: Equatable {
    let paragraphID: String
    let sentence: Int
}

/// How one paragraph reads under a fade.
enum ParagraphFade: Equatable {
    /// Full strength: no fade, or the paragraph the point is in.
    case none
    /// Wholly faded: a paragraph the point is not in.
    case faint
    /// The point's paragraph under a sentence fade: that sentence full,
    /// its neighbours partly faded when `flow`, the rest faint.
    case sentence(Int, flow: Bool)

    /// Author's faded and partly faded text — the partly sitting 55% of
    /// the way from full to faint, as there.
    static let faintAlpha: CGFloat = 0.25
    static let partlyAlpha: CGFloat = 1 - 0.55 * (1 - faintAlpha)
}

/// The sentence rule the fades and Step share.
enum FocusFadeText {
    static func sentenceRanges(in text: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length),
                                 options: [.bySentences, .substringNotRequired]) { _, range, _, _ in
            ranges.append(range)
        }
        return ranges
    }

    /// Author's Step rule: the space after a sentence's end — a full
    /// stop, ! ? or … (closing quotes and brackets after it allowed) —
    /// with a new sentence after it (a capital, a digit or an opening
    /// quote), so "e.g. the" and "J. Smith" stay together.
    static func isStepBreak(at index: Int, in text: NSString) -> Bool {
        guard index > 0, index + 1 < text.length, text.character(at: index) == 0x20 else { return false }
        let closers: Set<unichar> = [0x22, 0x27, 0x29, 0x5D, 0x201D, 0x2019, 0xBB]
        var j = index - 1
        var skipped = 0
        while j > 0, closers.contains(text.character(at: j)), skipped < 3 { j -= 1; skipped += 1 }
        let end = text.character(at: j)
        guard end == 0x2E || end == 0x21 || end == 0x3F || end == 0x2026 else { return false }
        // Only at a sentence's end (7 Dec 2026, Frode: "John xi. 25, 26.
        // former" broke twice): never after an abbreviation — an initial,
        // "e.g.", a Roman numeral ("xi.", "IV."), "vol.", "p.", "Dr."…
        if end == 0x2E {
            var k = j
            while k > 0, let scalar = UnicodeScalar(text.character(at: k - 1)),
                  CharacterSet.letters.contains(scalar) || scalar == "." { k -= 1 }
            let word = text.substring(with: NSRange(location: k, length: j - k))
            if word.count == 1 || word.contains(".") || stepAbbreviations.contains(word.lowercased())
                || (!word.isEmpty && word.count <= 6 && word.lowercased().allSatisfy({ "ivxlcdm".contains($0) })) { return false }
        }
        // And the next sentence begins with a capital — after an opening
        // quote or bracket, if one comes first. A number, or a word in
        // lower case, carries the sentence on.
        let openers: Set<unichar> = [0x22, 0x27, 0x28, 0x5B, 0x201C, 0x2018, 0xAB]
        var n = index + 1
        while n < text.length, openers.contains(text.character(at: n)), n - index <= 3 { n += 1 }
        guard n < text.length, let next = UnicodeScalar(text.character(at: n)) else { return false }
        return CharacterSet.uppercaseLetters.contains(next)
    }

    /// Words a full stop shortens, not ends: no line break after them.
    static let stepAbbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "st", "prof", "rev", "hon", "sr", "jr", "gen", "col", "capt", "lt",
        "vol", "vols", "p", "pp", "ch", "chap", "cf", "viz", "vs", "no", "nos", "fig", "figs", "ed", "eds",
        "op", "cit", "ibid", "ff", "sec", "art", "ca", "al", "approx", "esp", "repr", "trans",
        "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
    ]
}

private struct SelectableParagraph: NSViewRepresentable {
    let attributed: AttributedString
    let baseFont: NSFont
    /// Extra points between lines (⌥⌘+/⌥⌘−).
    let lineSpacing: CGFloat
    /// The theme's ink for this paragraph; nil reads as the platform's.
    let inkColor: NSColor?
    /// Stretch focus: everything greys except the stretch's own
    /// controls. Ink only — a compositing effect would freeze the
    /// AppKit view into a picture and swallow its clicks.
    let dimmed: Bool
    let dimInk: NSColor
    /// Bionic Reading: bold the first half of each word to anchor the
    /// eye and reduce regression — applied after semantic runs are laid.
    var bionicReading: Bool = false
    /// Focus's fades: how much of this paragraph reads at full strength.
    var fade: ParagraphFade = .none
    /// Focus ▸ Step: each sentence on a line of its own, half a line
    /// below the last, its own lines close together — layout only.
    var stepsSentences: Bool = false
    /// Focus ▸ Emphasis: the analysis that marks the key sentence and
    /// key words; nil when off.
    var emphasis: FocusEmphasis? = nil
    var emphasisStamp: Int = 0
    /// Centred for a Part's title (11 Dec 2026), natural otherwise.
    var alignment: NSTextAlignment = .natural
    /// The paragraph's verbs, built at right-click time with the
    /// sentence under the click (nil when it cannot be told) and the
    /// click's window point — so annotating without a selection takes
    /// the sentence, never the whole paragraph, and a Note can stand
    /// where the click fell.
    let entriesFor: (String?, NSPoint?) -> [ParagraphMenuEntry]
    /// Extra verbs built at right-click time from the live selection —
    /// the view options over selected text (Flow, the AI submenu).
    let selectionEntries: (String, NSRange) -> [ParagraphMenuEntry]
    let onLink: (URL) -> Bool
    /// The selection changed: the paragraph's text, the selected range,
    /// and where it ends in SwiftUI global coordinates (nil when empty) —
    /// the selection dot's report.
    var onSelectionChange: (String, NSRange, CGPoint?) -> Void = { _, _, _ in }
    /// The system's light or dark — a switch must reach the text itself.
    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MenuTextView {
        let view = MenuTextView()
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.isHorizontallyResizable = false
        // Links read in the body ink, not browser blue — the run's own
        // attributes carry the colour and a quiet underline, so the
        // view must not paint links over them.
        view.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        view.delegate = context.coordinator
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ view: MenuTextView, context: Context) {
        context.coordinator.entriesFor = entriesFor
        context.coordinator.selectionEntries = selectionEntries
        context.coordinator.onLink = onLink
        context.coordinator.onSelectionChange = onSelectionChange
        let converted = converted()
        // Replacing the storage drops any live selection; only real
        // content changes are worth that — and a change between light
        // and dark. The system's own colours (the label colour a
        // paragraph without a theme ink wears) compare equal across the
        // two, so the text compared unchanged and the view kept drawing
        // its last appearance's ink: the text must be laid in afresh and
        // drawn again under the new appearance.
        let schemeChanged = context.coordinator.scheme != colorScheme
        context.coordinator.scheme = colorScheme
        if schemeChanged || view.textStorage?.isEqual(to: converted) != true {
            view.textStorage?.setAttributedString(converted)
            if schemeChanged { view.needsDisplay = true }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MenuTextView,
                      context: Context) -> CGSize? {
        guard let container = nsView.textContainer,
              let layout = nsView.layoutManager else { return nil }
        // Measure at the proposed width; when none is proposed, at the
        // width the view actually has, so every pass agrees.
        let width = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            ?? (nsView.bounds.width > 0 ? nsView.bounds.width : 680)
        // Only a real width change may touch the container: setting the
        // same size still invalidates the text layout, which marks the
        // view as needing constraint updates — and SwiftUI measures
        // every paragraph many times per pass. In the Horizontal spread
        // (columns × a proceedings paper's hundreds of paragraphs) the
        // repeated invalidations compound until AppKit's layout-loop
        // breaker throws and takes the app down.
        let target = NSSize(width: width, height: .greatestFiniteMagnitude)
        if container.size != target {
            container.size = target
        }
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        return CGSize(width: width, height: ceil(used.height))
    }

    /// The AttributedString with its semantic runs resolved into AppKit
    /// attributes: presentation intents to bold/italic/monospace on the
    /// base font, colours and links carried across.
    private func converted() -> NSAttributedString {
        let out = NSMutableAttributedString()
        for run in attributed.runs {
            let text = String(attributed.characters[run.range])
            var font = baseFont
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) {
                    font = .monospacedSystemFont(ofSize: baseFont.pointSize * 0.92,
                                                 weight: .regular)
                }
                var traits: NSFontDescriptor.SymbolicTraits = []
                if intent.contains(.stronglyEmphasized) { traits.insert(.bold) }
                if intent.contains(.emphasized) { traits.insert(.italic) }
                if !traits.isEmpty {
                    let descriptor = font.fontDescriptor.withSymbolicTraits(
                        font.fontDescriptor.symbolicTraits.union(traits))
                    font = NSFont(descriptor: descriptor, size: font.pointSize) ?? font
                }
            }
            var ink = run.foregroundColor.map(NSColor.init) ?? inkColor ?? .labelColor
            if dimmed, run.link?.scheme != "origami-stretch" {
                ink = dimInk
            }
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.lineSpacing = lineSpacing
            paragraphStyle.alignment = alignment
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: ink,
                .paragraphStyle: paragraphStyle,
            ]
            if let background = run.backgroundColor {
                attributes[.backgroundColor] = NSColor(background)
            }
            if let link = run.link {
                // Body ink with a quiet underline — the format's rule
                // for links, never browser blue. The stretch toggle
                // and the glossary daggers are controls, not
                // references: no underline. A bracketed or raised
                // citation is its own affordance too — [1] and ³ read
                // as marks already — so only author–date citations
                // keep the underline.
                attributes[.link] = link
                let numberedCitation = link.scheme == OrigamiReading.citationScheme
                    && OrigamiCitationStyle(rawValue: UserDefaults.standard.string(
                        forKey: "origamiCitationStyle") ?? "") ?? .authorDate != .authorDate
                if link.scheme != "origami-stretch", link.scheme != "origami-gloss",
                   link.scheme != "origami-note", link.scheme != "origami-inote",
                   link.scheme != "origami-conceptcard", !numberedCitation {
                    attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    attributes[.underlineColor] = ink.withAlphaComponent(0.35)
                }
            }
            out.append(NSAttributedString(string: text, attributes: attributes))
        }
        if bionicReading { Self.applyBionic(to: out) }
        // Before Step: the marks are read off the words as written.
        if let emphasis { Self.applyEmphasis(emphasis.marks(for: out.string), to: out) }
        if stepsSentences { applyStep(to: out) }
        applyFade(to: out)
        return out
    }

    /// Step: each sentence-ending space becomes a paragraph separator —
    /// one character for one, so selection and anchoring ranges hold —
    /// and the lines of a sentence sit at the font's own height, the
    /// line spacing and half a line more kept between sentences.
    /// One layout manager for measuring line heights, not one per
    /// paragraph per redraw.
    @MainActor private static let measuringLayout = NSLayoutManager()

    private func applyStep(to out: NSMutableAttributedString) {
        let text = out.mutableString
        let breaks = (0..<text.length).filter { FocusFadeText.isStepBreak(at: $0, in: text) }
        guard !breaks.isEmpty else { return }
        for index in breaks {
            text.replaceCharacters(in: NSRange(location: index, length: 1), with: "\u{2029}")
        }
        let natural = Self.measuringLayout.defaultLineHeight(for: baseFont)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 0
        style.paragraphSpacing = lineSpacing + (natural * 0.5).rounded()
        out.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: out.length))
    }

    /// The fade: the words outside the point faint, the sentences either
    /// side of it (Sentence Flow) partly so — each run's own ink, its
    /// strength lowered, so annotation colours fade with the rest.
    private func applyFade(to out: NSMutableAttributedString) {
        func lower(_ range: NSRange, to alpha: CGFloat) {
            guard range.length > 0 else { return }
            out.enumerateAttribute(.foregroundColor, in: range, options: []) { value, run, _ in
                let ink = (value as? NSColor) ?? inkColor ?? .labelColor
                out.addAttribute(.foregroundColor,
                                 value: ink.withAlphaComponent(ink.alphaComponent * alpha), range: run)
            }
        }
        let all = NSRange(location: 0, length: out.length)
        switch fade {
        case .none:
            return
        case .faint:
            lower(all, to: ParagraphFade.faintAlpha)
        case .sentence(let chosen, let flow):
            let sentences = FocusFadeText.sentenceRanges(in: out.mutableString)
            guard !sentences.isEmpty else { return }
            let current = min(max(chosen, 0), sentences.count - 1)
            for (index, range) in sentences.enumerated() where index != current {
                let near = flow && abs(index - current) == 1
                lower(range, to: near ? ParagraphFade.partlyAlpha : ParagraphFade.faintAlpha)
            }
        }
    }

    /// Emphasis: every word in the text's own colour but the very
    /// ordinary ones, which read softer, and the key words bold.
    private static func applyEmphasis(_ marks: FocusEmphasis.Marks, to out: NSMutableAttributedString) {
        let all = NSRange(location: 0, length: out.length)
        for word in marks.ordinaryWords {
            let range = NSIntersectionRange(word, all)
            guard range.length > 0 else { continue }
            out.enumerateAttribute(.foregroundColor, in: range, options: []) { value, run, _ in
                guard let ink = value as? NSColor else { return }
                out.addAttribute(.foregroundColor,
                                 value: ink.withAlphaComponent(ink.alphaComponent * emphasisOrdinaryAlpha),
                                 range: run)
            }
        }
        for word in marks.keyWords {
            let range = NSIntersectionRange(word, all)
            guard range.length > 0 else { continue }
            out.enumerateAttribute(.font, in: range, options: []) { value, run, _ in
                guard let font = value as? NSFont else { return }
                out.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask),
                                 range: run)
            }
        }
    }

    /// How soft the very ordinary words read.
    private static let emphasisOrdinaryAlpha: CGFloat = 0.5

    /// Bold the first half of every word — the bionic reading technique.
    private static func applyBionic(to out: NSMutableAttributedString) {
        let str = out.string
        let wordChars = CharacterSet.letters.union(.decimalDigits)
        var i = str.startIndex
        while i < str.endIndex {
            while i < str.endIndex,
                  !(str[i].unicodeScalars.allSatisfy { wordChars.contains($0) }) {
                i = str.index(after: i)
            }
            guard i < str.endIndex else { break }
            let wordStart = i
            while i < str.endIndex,
                  str[i].unicodeScalars.allSatisfy({ wordChars.contains($0) }) {
                i = str.index(after: i)
            }
            let wordLen = str.distance(from: wordStart, to: i)
            guard wordLen >= 2 else { continue }
            let boldEnd = str.index(wordStart, offsetBy: max(1, Int(ceil(Double(wordLen) / 2.0))))
            let nsRange = NSRange(wordStart..<boldEnd, in: str)
            out.enumerateAttribute(.font, in: nsRange, options: []) { val, range, _ in
                guard let font = val as? NSFont else { return }
                let desc = font.fontDescriptor
                    .withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.bold))
                out.addAttribute(.font, value: NSFont(descriptor: desc, size: font.pointSize) ?? font,
                                 range: range)
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        /// The appearance the text was last laid in under.
        var scheme: ColorScheme?
        var entriesFor: (String?, NSPoint?) -> [ParagraphMenuEntry] = { _, _ in [] }
        var selectionEntries: (String, NSRange) -> [ParagraphMenuEntry] = { _, _ in [] }
        var onLink: (URL) -> Bool = { _ in false }
        var onSelectionChange: (String, NSRange, CGPoint?) -> Void = { _, _, _ in }

        /// Where the selection ends — the last selected glyph's bottom
        /// right — reported for the selection dot.
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            let range = textView.selectedRange()
            // Step's sentence breaks read as the spaces they stand for.
            let string = textView.string.replacingOccurrences(of: "\u{2029}", with: " ")
            guard range.length > 0, let layout = textView.layoutManager,
                  let container = textView.textContainer else {
                onSelectionChange(string, range, nil)
                return
            }
            // Where the hand is: the mouse event that made the selection
            // (the drag's last place, the double click's spot). A
            // keyboard selection has none — the selection's end stands in.
            let window: NSPoint
            if let event = NSApp.currentEvent,
               [.leftMouseUp, .leftMouseDown, .leftMouseDragged].contains(event.type),
               event.window === textView.window {
                window = event.locationInWindow
            } else {
                let last = NSRange(location: NSMaxRange(range) - 1, length: 1)
                let glyphs = layout.glyphRange(forCharacterRange: last, actualCharacterRange: nil)
                var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
                rect.origin.x += textView.textContainerOrigin.x
                rect.origin.y += textView.textContainerOrigin.y
                // The text view is flipped: its rect's max-y is the line's foot.
                let corner = NSPoint(x: rect.maxX, y: textView.isFlipped ? rect.maxY : rect.minY)
                window = textView.convert(corner, to: nil)
            }
            onSelectionChange(string, range,
                              SelectionContext.globalPoint(fromWindow: window, in: textView.window))
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any,
                      at charIndex: Int) -> Bool {
            guard let url = link as? URL else { return false }
            return onLink(url)
        }

        /// The sentence under a character index in the view's text —
        /// what a no-selection annotation anchors to.
        private func sentence(in textView: NSTextView, at index: Int) -> String? {
            let text = textView.string as NSString
            guard index >= 0, index < text.length else { return nil }
            var found: String?
            text.enumerateSubstrings(in: NSRange(location: 0, length: text.length),
                                     options: .bySentences) { sub, range, _, stop in
                if NSLocationInRange(index, range) {
                    found = sub
                    stop.pointee = true
                }
            }
            return found?.replacingOccurrences(of: "\u{2029}", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        /// The context menu, built fresh on each right-click — the
        /// paragraph's verbs (knowing the clicked sentence), then the
        /// selection's view options when words are selected. Nothing of
        /// the system's.
        func makeMenu(for textView: NSTextView, at clickIndex: Int?,
                      windowPoint: NSPoint?) -> NSMenu {
            let menu = NSMenu()
            let clicked = clickIndex.flatMap { sentence(in: textView, at: $0) }
            var all = entriesFor(clicked, windowPoint)
            let range = textView.selectedRange()
            if range.length > 0 {
                all += selectionEntries(textView.string, range)
            }
            for entry in all {
                switch entry {
                case .action(let title, let symbol, let run):
                    menu.addItem(item(title: title, symbol: symbol, run: run))
                case .submenu(let title, let symbol, let items):
                    let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                    parent.image = NSImage(systemSymbolName: symbol,
                                           accessibilityDescription: nil)
                    let submenu = NSMenu()
                    for (subtitle, key, run) in items {
                        let child = item(title: subtitle, symbol: nil, run: run)
                        // Bare keys, Reader's way: pressing the letter
                        // fires the kind while the menu is open.
                        child.keyEquivalent = key
                        child.keyEquivalentModifierMask = []
                        submenu.addItem(child)
                    }
                    parent.submenu = submenu
                    menu.addItem(parent)
                case .separator:
                    menu.addItem(.separator())
                }
            }
            return menu
        }

        private func item(title: String, symbol: String?,
                          run: @escaping () -> Void) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(fire(_:)),
                                  keyEquivalent: "")
            item.target = self
            if let symbol {
                item.image = NSImage(systemSymbolName: symbol,
                                     accessibilityDescription: nil)
            }
            item.representedObject = MenuClosure(run)
            return item
        }

        @objc private func fire(_ sender: NSMenuItem) {
            (sender.representedObject as? MenuClosure)?.run()
        }
    }

    /// A closure a menu item can carry.
    final class MenuClosure {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    /// NSTextView whose context menu is the coordinator's, whole, and
    /// whose reading controls act on the press itself.
    final class MenuTextView: NSTextView {
        weak var coordinator: Coordinator?

        /// The wrap follows the frame the moment the frame changes —
        /// measured height and drawn text can never disagree, which
        /// would read as overlapping paragraphs (text views do not
        /// clip). Width tracking is kept manual so measurement passes
        /// at other widths stay undisturbed.
        override func setFrameSize(_ newSize: NSSize) {
            if let container = textContainer, container.size.width != newSize.width {
                container.size = NSSize(width: newSize.width,
                                        height: .greatestFiniteMagnitude)
            }
            super.setFrameSize(newSize)
        }

        /// Copied words carry Step's sentence breaks as the spaces they
        /// stand for — Step changes the display, never the text.
        override func copy(_ sender: Any?) {
            let range = selectedRange()
            guard range.length > 0, string.contains("\u{2029}") else {
                super.copy(sender)
                return
            }
            let words = (string as NSString).substring(with: range)
                .replacingOccurrences(of: "\u{2029}", with: " ")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(words, forType: .string)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            // The clicked character, so a no-selection annotation can
            // take the sentence under the cursor.
            let point = convert(event.locationInWindow, from: nil)
            var clickIndex: Int?
            if let layoutManager, let textContainer, let storage = textStorage,
               storage.length > 0 {
                var fraction: CGFloat = 0
                let index = layoutManager.characterIndex(
                    for: point, in: textContainer, fractionOfDistanceBetweenInsertionPoints: &fraction)
                if index < storage.length { clickIndex = index }
            }
            return coordinator?.makeMenu(for: self, at: clickIndex,
                                         windowPoint: event.locationInWindow)
        }

        /// The empty page to the right of a short line belongs to the
        /// page behind (the margin notes' surface), not to this
        /// paragraph — a row spans the full column, but its words do not.
        override func hitTest(_ point: NSPoint) -> NSView? {
            let local = convert(point, from: superview)
            if let layoutManager, let textContainer {
                let used = layoutManager.usedRect(for: textContainer)
                if local.x > used.maxX + 12 { return nil }
            }
            return super.hitTest(point)
        }

        /// The document's own controls — the stretch toggles and
        /// revealed text, glossary marks, endnote daggers, citations —
        /// respond to the mouse-down directly, not the link-click
        /// machinery, so they work wherever the text sits.
        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if let layoutManager, let textContainer, let storage = textStorage,
               storage.length > 0 {
                var fraction: CGFloat = 0
                let index = layoutManager.characterIndex(
                    for: point, in: textContainer,
                    fractionOfDistanceBetweenInsertionPoints: &fraction)
                if index < storage.length,
                   let url = storage.attribute(.link, at: index,
                                               effectiveRange: nil) as? URL,
                   ["origami-stretch", "origami-gloss", "origami-note", "origami-inote",
                    "origami-cite", "origami-conceptcard"]
                       .contains(url.scheme ?? "") {
                    let glyphRange = layoutManager.glyphRange(
                        forCharacterRange: NSRange(location: index, length: 1),
                        actualCharacterRange: nil)
                    let rect = layoutManager.boundingRect(forGlyphRange: glyphRange,
                                                          in: textContainer)
                    if rect.insetBy(dx: -3, dy: -3).contains(point) {
                        _ = coordinator?.onLink(url)
                        return
                    }
                }
            }
            super.mouseDown(with: event)
            // Double-click on whitespace selects both neighboring words.
            guard event.clickCount == 2,
                  let layoutManager, let textContainer, let storage = textStorage,
                  storage.length > 0 else { return }
            var frac: CGFloat = 0
            let idx = layoutManager.characterIndex(
                for: point, in: textContainer,
                fractionOfDistanceBetweenInsertionPoints: &frac)
            guard idx < storage.length else { return }
            let nsStr = storage.string as NSString
            let len = nsStr.length
            let ch = nsStr.character(at: idx)
            let isWS: (unichar) -> Bool = { c in
                c == 0x0020 || c == 0x0009 || c == 0x00A0   // space, tab, nbsp
            }
            guard isWS(ch) else { return }
            var left = idx
            while left > 0, !isWS(nsStr.character(at: left - 1)) { left -= 1 }
            var right = idx
            while right < len, isWS(nsStr.character(at: right)) { right += 1 }
            while right < len, !isWS(nsStr.character(at: right)) { right += 1 }
            if left < right {
                setSelectedRange(NSRange(location: left, length: right - left))
            }
        }
    }
}

// MARK: - The window's state

/// What the reading measure needs to know about its window.
struct ReaderWindowState: Equatable {
    var isFullScreen = false
    var isBuiltInDisplay = true
    var screenWidth: CGFloat = 1512
    /// The hosting window's number, so event monitors act only on
    /// their own window's events.
    var windowNumber = 0
}

/// Reports the hosting window's full-screen state and display — on
/// arrival, on enter/exit, and when the window changes screens.
private struct ReaderWindowWatcher: NSViewRepresentable {
    let onChange: (ReaderWindowState) -> Void

    func makeNSView(context: Context) -> WatcherView {
        let view = WatcherView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: WatcherView, context: Context) {
        view.onChange = onChange
    }

    final class WatcherView: NSView {
        var onChange: ((ReaderWindowState) -> Void)?
        private var observers: [any NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            report()
            for name in [NSWindow.didEnterFullScreenNotification,
                         NSWindow.didExitFullScreenNotification,
                         NSWindow.didChangeScreenNotification] {
                observers.append(NotificationCenter.default.addObserver(
                    forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.report()
                })
            }
        }

        private func report() {
            guard let window else { return }
            var state = ReaderWindowState()
            state.isFullScreen = window.styleMask.contains(.fullScreen)
            state.windowNumber = window.windowNumber
            if let screen = window.screen {
                state.screenWidth = screen.frame.width
                let number = (screen.deviceDescription[
                    NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
                    .uint32Value ?? 0
                state.isBuiltInDisplay = CGDisplayIsBuiltin(number) != 0
            }
            DispatchQueue.main.async { [onChange] in
                onChange?(state)
            }
        }

        deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }
    }
}

// MARK: - Citable figures

/// An image a document carries aboard (an imported EPUB's figure), its
/// alt text as a quiet caption. An Interatlas screenshot carries its
/// View Citation inside the PNG itself; such an image answers a click
/// with the citation and Open Source — the link that recreates the
/// very scene. Brought across from Knowledge Space; keep in step.
struct OrigamiAssetView: View {
    @Environment(AppModel.self) private var model
    let asset: LiquidDoc.Asset
    /// The citation standing beside the image in the document, for a
    /// PNG whose own embedded copy did not survive its export.
    var fallback: BibTeXRecord? = nil
    /// The document the figure stands in, for the package's own scene
    /// datasets (data/<scene-id>.liquidinfo.json, spec §2.4).
    var doc: LiquidDoc? = nil
    /// Show Image for a linked figure — its click belongs to the link,
    /// so the figure window moves to the double-click and the menu.
    var onShowImage: (() -> Void)? = nil

    /// The citation read out of the PNG, once, on appearance.
    @State private var record: BibTeXRecord?
    /// The complete `.liquidinfo` scene a Liquid PNG carries in its
    /// `liquid-scene` chunk — the image as its own source of truth.
    @State private var scene: String?
    @State private var showsCitation = false
    @State private var hovering = false

    /// A linked figure's reference: its bibliography entry by
    /// `citationKey` — the same entry in-text citations use — with the
    /// PNG's own record only for display when the book has none.
    private var figureReference: BibTeXRecord? {
        if let key = asset.citationKey,
           let entry = doc?.references.first(where: { $0.id == key }),
           let parsed = BibTeXRecord.records(in: entry.bibtex).first {
            return parsed
        }
        return record
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let url = asset.linkURL {
                // A figure made from a view (ORIGAMI-FIGURE-LINKS-SPEC):
                // the click opens its link, untouched, outside the app.
                imageContent
                    .overlay(alignment: .bottomTrailing) { linkBadge }
                    .offset(y: hovering ? -2 : 0)
                    .shadow(color: .black.opacity(hovering ? 0.22 : 0), radius: 10, y: 6)
                    .animation(.easeOut(duration: 0.15), value: hovering)
                    .onHover { hovering = $0 }
                    .onTapGesture(count: 2) { onShowImage?() }
                    .onTapGesture { model.openFigureLink(url) }
                    .help(asset.linkAccessibilityHint)
                    .contextMenu {
                        Button(asset.linkActionTitle) { model.openFigureLink(url) }
                        if let onShowImage {
                            Button("Show Image", action: onShowImage)
                        }
                        if figureReference != nil {
                            Button("Show Reference") { showsCitation = true }
                        }
                    }
                    .popover(isPresented: $showsCitation) {
                        citationPopover(figureReference)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(asset.alt ?? asset.linkActionTitle)
                    .accessibilityHint(asset.linkAccessibilityHint)
                    .accessibilityAddTraits([.isLink, .isImage])
                    .accessibilityAction { model.openFigureLink(url) }
            } else if record != nil {
                Button {
                    showsCitation = true
                } label: {
                    imageContent
                }
                .buttonStyle(.plain)
                .help("This image carries its citation — click for the record and Open Source")
                .popover(isPresented: $showsCitation) { citationPopover(record) }
            } else {
                imageContent
            }
            if let alt = asset.alt, !alt.isEmpty {
                Text(alt)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            // The PNG's own embedded citation first; the one standing
            // beside the image in the document otherwise. The scene
            // rides along for Open Source, by the format's ladder:
            // the package's data/ file is the full truth — the chunk
            // may be the trimmed form when the data is large — and
            // the chunk stands in otherwise.
            if asset.mediaType == "image/png", let data = asset.data {
                scene = PNGCitation.sceneText(inPNGData: data)
                if let text = PNGCitation.citationText(inPNGData: data),
                   let found = BibTeXRecord.records(in: text).first {
                    record = found
                }
            }
            if record == nil { record = fallback }
            if let packaged = packagedScene() { scene = packaged }
        }
    }

    /// The record an image cites when its citation stands beside it:
    /// Author's export wraps a figure in a citation anchor and repeats
    /// the key in the caption paragraph, so the nearest `[cite:]`
    /// within the two paragraphs after the image is the image's own.
    /// Failing that, a document with exactly one Interatlas-linked
    /// reference gives its images that one — never a guess between
    /// several.
    static func imageCitation(after paragraph: LiquidDoc.Paragraph,
                              in doc: LiquidDoc) -> BibTeXRecord? {
        func record(forKey key: String) -> BibTeXRecord? {
            doc.references.first { $0.id == key }
                .flatMap { BibTeXRecord.records(in: $0.bibtex).first }
        }
        if let body = doc.body,
           let index = body.firstIndex(where: { $0.id == paragraph.id }) {
            for next in body[(index + 1)...].prefix(2) {
                guard let match = next.text.range(of: #"\[cite:([^\]]+)\]"#,
                                                  options: .regularExpression) else { continue }
                let token = String(next.text[match])
                let key = String(token.dropFirst("[cite:".count).dropLast())
                if let found = record(forKey: key) { return found }
            }
        }
        let interatlas = doc.references.compactMap { reference -> BibTeXRecord? in
            guard let parsed = BibTeXRecord.records(in: reference.bibtex).first,
                  let url = parsed.fields["url"],
                  InteratlasLink.isInteratlasLink(url) else { return nil }
            return parsed
        }
        return interatlas.count == 1 ? interatlas.first : nil
    }

    /// The scene dataset the document's package carries for this
    /// figure (spec §2.4) — named by the citation's `scene-resource`
    /// field (the pool's copy carries it; the PNG's embedded record
    /// cannot know package paths), or matched to the link's scene id
    /// when the field is absent.
    private func packagedScene() -> String? {
        guard let doc else { return nil }
        var names: [String] = []
        if let resource = record?.fields["scene-resource"]
            ?? fallback?.fields["scene-resource"] {
            let trimmed = resource.trimmingCharacters(in: .whitespaces)
            names.append((trimmed as NSString).lastPathComponent.lowercased())
        }
        if let urlText = record?.fields["url"] ?? fallback?.fields["url"],
           let url = URL(string: urlText.trimmingCharacters(in: .whitespaces)),
           LiquidViewLink.isLiquidViewLink(url),
           let sceneID = url.pathComponents.last, !sceneID.isEmpty {
            names.append("\(sceneID.lowercased()).liquidinfo.json")
        }
        guard !names.isEmpty else { return nil }
        for candidate in doc.assets
        where candidate.isLiquidSceneResource
            && names.contains(candidate.filename.lowercased()) {
            if let data = candidate.data {
                return String(data: data, encoding: .utf8)
            }
        }
        return nil
    }

    /// Open Source: a Liquid view link that does not itself carry the
    /// scene is handed over with the scene the document holds — the
    /// package's data/ file or the PNG's own `liquid-scene` chunk — so
    /// what is sent is always enough to re-create the very view. A
    /// scene over the link ceiling travels as a `.liquidinfo` file.
    private func openSource(_ url: URL) {
        var url = url
        var sceneAsFile: String?
        if LiquidViewLink.isLiquidViewLink(url), let scene {
            if LiquidViewLink.sceneTravelsInLink(scene) {
                url = LiquidViewLink.carryingScene(url, sceneJSON: scene)
            } else if !LiquidViewLink.carriesScene(url) {
                sceneAsFile = scene
            }
        }
        if let sceneAsFile {
            model.openLiquidScene(json: sceneAsFile, link: url)
            return
        }
        // The Liquid check first: a Liquid view link lives on the same
        // link domain as Interatlas, told apart by its /liquid/ path.
        if LiquidViewLink.isLiquidViewLink(url) {
            model.openLiquidViewLink(url)
        } else if InteratlasLink.isInteratlasLink(url) {
            model.openInteratlasLink(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    @ViewBuilder private var imageContent: some View {
        if let data = asset.data, let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 560)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        } else {
            Label(asset.filename, systemImage: "photo")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    /// The small label on a linked figure: it can be opened.
    private var linkBadge: some View {
        Text(asset.linkActionTitle)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(.black.opacity(0.62), in: Capsule())
            .opacity(hovering ? 1 : 0.85)
            .padding(10)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The citation as the source speaks it, with its doors.
    @ViewBuilder private func citationPopover(_ record: BibTeXRecord?) -> some View {
        if let record {
            VStack(alignment: .leading, spacing: 10) {
                Text(record.citationSentence)
                    .font(.system(size: 14, design: .serif))
                    .textSelection(.enabled)
                if let abstract = record.fields["abstract"], !abstract.isEmpty {
                    Text(abstract)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                HStack(spacing: 8) {
                    if let urlText = record.fields["url"],
                       let url = URL(string: urlText.trimmingCharacters(in: .whitespaces)) {
                        Button("Open Source") { openSource(url) }
                            .help(LiquidViewLink.isLiquidViewLink(url)
                                  ? "Opens this very view in Liquid — the link carries the whole view state"
                                  : InteratlasLink.isInteratlasLink(url)
                                  ? "Opens this very scene in Interatlas — the link carries the whole view state"
                                  : "Opens the cited source")
                    }
                    Button("Copy Citation") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(record.raw, forType: .string)
                    }
                    .help("The full BibTeX record, onto the clipboard")
                }
            }
            .padding(14)
            .frame(minWidth: 312, maxWidth: 504, alignment: .leading)
        }
    }
}

// MARK: - Embedded 3D models

/// An EPUB's embedded 3D model (the `<model>` element), shown on an
/// interactive orbit stage. Apple's frameworks read USD, not glTF, so
/// the stage is the vendored model-viewer (BSD-3-Clause, WebGL) in a
/// web view — everything local: the viewer page and script are laid
/// down beside the model inside the book's own unpacked folder. Where
/// the stage cannot be built, the poster stands in, plainly saying why.
struct OrigamiModelView: View {
    /// The model file's path, relative to the unpacked package.
    let path: String
    let alt: String
    /// The poster image's asset id, when the marker carries one.
    let posterID: String?
    let doc: LiquidDoc

    /// The viewer page written beside the model, or the reason not.
    @State private var stage: Result<URL, StageFailure>?

    enum StageFailure: Error {
        case modelMissing
        case viewerMissing
        case couldNotWrite(String)

        var explanation: String {
            switch self {
            case .modelMissing: "The model file is not in the unpacked book."
            case .viewerMissing: "The 3D viewer script is missing from the app."
            case .couldNotWrite(let why): "The stage could not be written: \(why)"
            }
        }
    }

    /// USD and Reality models live in RealityKit's own view (4 Dec 2026,
    /// Frode: every 3D model interactive and live) — model-viewer reads glTF
    /// only, so a USDZ stood an empty stage there.
    private var isAppleModel: Bool {
        ["usdz", "usd", "usda", "usdc", "reality"].contains((path as NSString).pathExtension.lowercased())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isAppleModel {
                LiveModelView(file: doc.fileURL.appendingPathComponent(path))
                    .frame(height: 460)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Text("3D — drag to turn, pinch to zoom")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
            switch stage {
            case .success(let page):
                ModelStageWebView(page: page,
                                  base: page.deletingLastPathComponent())
                    .frame(height: 460)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Text("3D — drag to orbit, scroll to zoom")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            case .failure(let failure):
                posterView
                Label(failure.explanation, systemImage: "cube.transparent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case nil:
                posterView
            }
            }
            if !alt.isEmpty {
                Text(alt).font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: path) { if !isAppleModel { stage = buildStage() } }
    }

    /// The poster asset, while the stage builds or where it cannot.
    @ViewBuilder private var posterView: some View {
        if let posterID,
           let asset = doc.assets.first(where: { $0.id == posterID }),
           let nsImage = asset.data.flatMap(NSImage.init(data:)) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 460)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        } else {
            Label((path as NSString).lastPathComponent, systemImage: "cube.transparent")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    /// Lays the stage down inside the book's folder — the page, the
    /// viewer script beside it — so one file-access grant covers the
    /// page, the script, and the model. Cheap to repeat; a re-unpack
    /// sweeps the folder and the next look rebuilds it.
    private func buildStage() -> Result<URL, StageFailure> {
        let base = doc.fileURL
        let model = base.appendingPathComponent(path)
        guard FileManager.default.fileExists(atPath: model.path) else {
            return .failure(.modelMissing)
        }
        guard let script = Bundle.main.url(forResource: "model-viewer.min",
                                           withExtension: "js") else {
            return .failure(.viewerMissing)
        }
        let stagedScript = base.appendingPathComponent("origami-model-viewer.js")
        let page = base.appendingPathComponent(
            "origami-model-stage-\((path as NSString).lastPathComponent).html")
        do {
            if !FileManager.default.fileExists(atPath: stagedScript.path) {
                try FileManager.default.copyItem(at: script, to: stagedScript)
            }
            // The model's path relative to the page — both live in base.
            let html = """
            <!doctype html><html><head><meta charset="utf-8">
            <script type="module" src="origami-model-viewer.js"></script>
            <style>
            html, body { margin: 0; height: 100%; background: transparent; }
            model-viewer { width: 100%; height: 100%; --poster-color: transparent; }
            </style></head><body>
            <model-viewer src="\(path)" camera-controls interaction-prompt="none"></model-viewer>
            </body></html>
            """
            try Data(html.utf8).write(to: page, options: .atomic)
        } catch {
            return .failure(.couldNotWrite(error.localizedDescription))
        }
        return .success(page)
    }
}

/// A 3D figure opened for a proper look: the model turnable at size,
/// and what the document states about it — its own file name, what it
/// weighs, its real-world size, which way is up, and any reduction with
/// what it was before. The reading's counterpart of the facts panel
/// visionOS stands beside a model pulled into the room, and it says the
/// same things in the same words (`OrigamiReading.facts`).
///
/// The viewer is **Quick Look**, not the WebGL stage the page uses.
/// That stage is `model-viewer`, which reads glTF; almost every model
/// in an Origami EPUB is USDZ, which Quick Look renders natively and
/// lets the reader turn. A figure whose picture stood but whose model
/// would not show was this difference, not a missing file.
private struct OrigamiModelSheet: View {
    let figure: LiquidDoc.SpatialFigure
    let doc: LiquidDoc

    @Environment(\.dismiss) private var dismiss

    /// The model file inside the unpacked book, when it is really there.
    private var modelURL: URL? {
        let url = doc.fileURL.appendingPathComponent(figure.path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(figure.alt.isEmpty ? "3D model" : figure.alt)
                .font(.headline)
                .lineLimit(2)

            if let modelURL {
                QuickLookModelView(url: modelURL)
                    .frame(width: 560, height: 380)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.quaternary, lineWidth: 1))
            } else {
                Label("The model file is not in the unpacked book.",
                      systemImage: "cube.transparent")
                    .frame(width: 560, height: 120)
                    .foregroundStyle(.secondary)
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                ForEach(OrigamiReading.facts(for: figure), id: \.0) { name, value in
                    GridRow {
                        Text(name)
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(value)
                            .textSelection(.enabled)
                    }
                }
            }
            .font(.callout)

            HStack {
                if let modelURL,
                   let extractURL = OrigamiReading.extractURL(for: figure,
                                                             modelURL: modelURL) {
                    ShareLink(item: extractURL) {
                        Label("Extract Model\u{2026}", systemImage: "square.and.arrow.up")
                    }
                    .help("The model file unchanged, under its own name")
                }
                if let source = figure.source, let url = URL(string: source) {
                    Link(destination: url) {
                        Label("Original", systemImage: "arrow.up.right")
                    }
                    .help("Where the full-resolution original lives")
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 600)
    }
}

/// Quick Look, embedded: it reads USD, Reality and much else natively,
/// and lets the reader turn what it shows.
private struct QuickLookModelView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
        view.autostarts = true
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        if (view.previewItem as? NSURL) as URL? != url {
            view.previewItem = url as NSURL
        }
    }
}

/// The stage's web view: local files only, no navigation away.
private struct ModelStageWebView: NSViewRepresentable {
    let page: URL
    let base: URL

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        view.loadFileURL(page, allowingReadAccessTo: base)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}
}


/// A bound volume's pieces, to read one alone: the works with their
/// authors, the front and back pages quieter, a filter over titles and
/// names, and — reading one — the way back to the whole volume and on
/// to the article either side.
struct VolumeArticlesList: View {
    let volume: BoundVolume
    let current: BoundVolume.Article?
    /// The piece chosen; nil for the whole volume.
    let choose: (BoundVolume.Article?) -> Void
    @State private var filter = ""

    private var shown: [BoundVolume.Article] {
        let needle = filter.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return volume.articles }
        return volume.articles.filter {
            $0.title.localizedCaseInsensitiveContains(needle)
                || $0.byline.localizedCaseInsensitiveContains(needle)
        }
    }

    /// The work before and after the open one.
    private func neighbour(_ step: Int) -> BoundVolume.Article? {
        let works = volume.works
        guard let current, let index = works.firstIndex(where: { $0.id == current.id }),
              works.indices.contains(index + step) else { return nil }
        return works[index + step]
    }

    private func row(_ article: BoundVolume.Article) -> some View {
        Button {
            choose(article)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                if let label = article.kind == .article ? nil
                    : (article.kind == .collection && article.voices > 0
                        ? "collection · \(article.voices) voices" : article.label ?? article.kind.title) {
                    Text(label.uppercased())
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                Text(article.title)
                    .fontWeight(article.id == current?.id ? .semibold : .regular)
                    .foregroundStyle(article.zone == .articles ? .primary : .secondary)
                    .lineLimit(2)
                if !article.byline.isEmpty {
                    Text(article.byline)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("Whole Volume") { choose(nil) }
                    .disabled(current == nil)
                Spacer()
                Button {
                    neighbour(-1).map(choose)
                } label: {
                    Label("Previous Article", systemImage: "chevron.left")
                }
                .disabled(neighbour(-1) == nil)
                .help("The article before this one")
                Button {
                    neighbour(1).map(choose)
                } label: {
                    Label("Next Article", systemImage: "chevron.right")
                }
                .disabled(neighbour(1) == nil)
                .help("The article after this one")
            }
            .labelStyle(.iconOnly)
            .padding(10)
            TextField("Filter by title or author", text: $filter)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            Divider()
            List {
                // The volume in its three zones: the opening pages, the
                // articles (a part's title standing over its own), and the
                // appendices and records after them.
                ForEach(BoundVolume.Zone.allCases, id: \.self) { zone in
                    let pieces = shown.filter { $0.zone == zone }
                    if !pieces.isEmpty {
                        Section(zone.title) {
                            ForEach(pieces) { article in
                                if article.kind == .part {
                                    Text(article.title.uppercased())
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.top, 4)
                                } else {
                                    row(article)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
        .frame(width: 340, height: 460)
    }
}


// MARK: - Clean | Expanded | Step (7 Dec 2026, Frode)

/// Author's Write commands on the foot bar's left in Spread and Scroll:
/// Clean — the annotations' inks left off, the words in the text's own
/// colour; Expanded — each glossary term's definition after it, in
/// brackets; Step — each sentence on its own line. Each a word, bold while
/// on. Clean and Step are Spread and Scroll's own, apart from Focus's.
struct ReadingWriteCommands: View {
    static let cleanKey = "origamiReadClean"
    static let stepKey = "origamiReadStep"
    /// The glossary display Expanded stood in for, put back when it goes.
    static let expandedPreviousKey = "origamiReadExpandedPrevious"

    @AppStorage(cleanKey) private var clean = false
    @AppStorage(stepKey) private var step = false
    @AppStorage("glossaryDisplay") private var glossaryDisplayRaw = GlossaryDisplay.hidden.rawValue
    @AppStorage(expandedPreviousKey) private var previousGlossaryRaw = GlossaryDisplay.hidden.rawValue

    private var expanded: Bool { glossaryDisplayRaw == GlossaryDisplay.bracketed.rawValue }

    var body: some View {
        HStack(spacing: 10) {
            word("Clean", on: clean, help: "Only the words: annotations' colours left off") { clean.toggle() }
            separator
            word("Expanded", on: expanded, help: "Each defined term's definition after it, in brackets") {
                if expanded {
                    glossaryDisplayRaw = previousGlossaryRaw == GlossaryDisplay.bracketed.rawValue
                        ? GlossaryDisplay.hidden.rawValue : previousGlossaryRaw
                } else {
                    previousGlossaryRaw = glossaryDisplayRaw
                    glossaryDisplayRaw = GlossaryDisplay.bracketed.rawValue
                }
            }
            separator
            word("Step", on: step, help: "Each sentence on a line of its own") { step.toggle() }
        }
    }

    private func word(_ title: String, on: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.callout.weight(on ? .semibold : .regular))
                .foregroundStyle(on ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var separator: some View {
        Text("|").font(.callout).foregroundStyle(.tertiary)
    }
}
