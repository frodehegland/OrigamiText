import SwiftUI
import WebKit

/// One open EPUB, rendered faithfully from its own content documents.
/// `content` is the first spine document (paper.html) on disk; `base` is the
/// unpacked package root the WebView is allowed to read, so relative images
/// and style.css resolve. A plain chaptered book carries its whole spine in
/// `chapters`, in reading order, and the reader pages through them; an
/// Origami-profile book has one. `nav` is the EPUB navigation document,
/// when the book names one — the table of contents.
struct OpenEPUB: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let content: URL
    let base: URL
    var chapters: [URL] = []
    var nav: URL? = nil
    /// The `.epub` this reading came from, when the book is only being
    /// looked at and has no shelf record yet — what Import to Library
    /// acts on. Nil for a shelved book, which is already the library's.
    var sourceFile: URL? = nil
    /// One article of a bound volume read alone; nil when the book is read
    /// whole. `id` and `base` stay the volume's.
    var article: BoundVolume.Article? = nil

    /// What the reading is — the book, or one article of it. The page
    /// and its state are rebuilt when this changes, which `id` (the
    /// volume's, shared by its articles) would not.
    var readingID: String { id + (article.map { "#article=" + $0.id } ?? "") }
}

// EPUBRecord — the shelf's remembered book — lives in EPUBShelf.swift,
// shared with the visionOS target.

/// Import to Library — the one thing a book that is only being looked at
/// still needs.
///
/// It stands exactly where the pile's verbs stand for a shelved book (pin,
/// set aside), because those verbs have nothing to act on until the book
/// is the library's. And it stands in the lab's ember orange, loudly:
/// a look-only window deletes its unpack when it closes, so a reader who
/// misses this loses the book.
struct ImportToLibraryButton: View {
    @Environment(AppModel.self) private var model
    let book: OpenEPUB

    var body: some View {
        Button {
            model.importOpenBook(book)
        } label: {
            Label("Import to Library", systemImage: "books.vertical.fill")
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
        }
        // A button, filled in the lab's ember: not a link to read past,
        // but the one thing to press.
        .buttonStyle(.borderedProminent)
        .tint(EmberIconLabelStyle.ember)
        .help("Keep this book: add it to the library, where it can be pinned, annotated and cited")
        .accessibilityLabel("Import to Library")
        .accessibilityHint("This book is only being looked at; importing keeps it")
    }
}

/// A semantic element the reader's WebView reported — the Step 0 bridge.
/// `kind` is the format's own type (equation, citation, concept, heading,
/// paragraph); `id` is the element id / address; `text` is a short excerpt.
/// Everything richer (view-spec, stretchtext, select-and-act) is built on
/// this round trip.
struct EPUBElementRef: Hashable, Sendable {
    let kind: String
    let id: String
    let text: String
}

/// A text selection in the rendered page, carrying the W3C anchoring
/// ladder's raw material: the enclosing element's stable id (`data-id` or
/// `id`) and up to 32 characters of disambiguating context either side.
/// This is what a new highlight or comment is anchored to.
struct ReaderSelection: Identifiable, Hashable, Sendable {
    let text: String
    let fragment: String?
    let prefix: String?
    let suffix: String?
    /// The glossary entry the selected words' glossary link leads to.
    var glossaryTarget: String? = nil
    /// The print page the selection stands on, when the page carries
    /// page-break markers.
    var page: String? = nil
    var id: String { (fragment ?? "") + "·" + text }
}

/// One annotation as the page script paints it: resolved from the sidecar's
/// W3C selectors to the fields the JavaScript ladder needs — the stable
/// element id first, the exact words as fallback.
struct PaintedAnnotation: Hashable, Sendable {
    let id: String
    let fragment: String?
    let exact: String
    let note: String?
    /// "highlight" or "comment" — the popover's wording.
    let kind: String
    /// The kind's ink, "RRGGBB" — the annotated words take this colour
    /// in the type itself (Settings ▸ Annotations).
    let colorHex: String
    /// Strikethrough draws its line instead of colouring.
    let strike: Bool
}

/// Assembles the full CSS the reader injects: links in the body colour
/// (never browser blue), the user's chosen body and heading fonts, images
/// scaled to the text column (a natural-size image would overflow it,
/// glaringly in full screen), then the theme's colours. One string so theme
/// and fonts switch together, live.
enum ReaderStyle {
    // One source of truth for the default faces: AppFonts (shared with
    // the visionOS target).
    static let defaultBodyFont = AppFonts.defaultBodyFamily
    static let defaultHeadingFont = AppFonts.defaultHeadingFamily

    /// fontDelta and lineSpacing are the native styles' own stored
    /// values ("readingFontDelta"/"readingLineSpacing", points on an
    /// 18-point body): one setting, every mode — the faithful pages
    /// scale with the same steppers as Horizontal.
    /// The reader's page choices beyond font and size: the publisher's
    /// own styles, justification, hyphenation, and the text column.
    struct PageOptions: Equatable {
        var publisherStyles = false
        var justify = false
        var hyphenate = false
        /// The column's measure in ems; 0 is the full width.
        var measure: Double = 0
    }

    static func css(bodyFont: String, headingFont: String, theme: ReaderTheme,
                    fontDelta: Double = 3, lineSpacing: Double = 3,
                    options: PageOptions = PageOptions()) -> String {
        let size = max(50, Int(((18 + fontDelta) / 18 * 100).rounded()))
        let lineHeight = max(1.2, 1.2 + lineSpacing / (18 + max(fontDelta, -8)))
        var extra = ""
        if options.justify {
            extra += "p, li, blockquote { text-align: justify !important; }\n"
        }
        if options.hyphenate {
            extra += "p, li, blockquote { -webkit-hyphens: auto !important; hyphens: auto !important; }\n"
        }
        if options.measure > 0 {
            extra += "body { max-width: \(Int(options.measure))em !important; margin-left: auto !important; margin-right: auto !important; padding-left: 1.5em; padding-right: 1.5em; }\n"
        }
        // The publisher's styles: the book's own type, size and spacing
        // stand; only the theme's colours, image fitting and the reader's
        // column choices are laid over them.
        if options.publisherStyles {
            return """
            a, a:link, a:visited { color: inherit; }
            img { max-width: 100%; height: auto; }
            \(extra)
            \(theme.css)
            """
        }
        return """
        a, a:link, a:visited { color: inherit; }
        body { font-family: \(family(bodyFont, fallback: "'Times New Roman', Times, serif")); font-size: \(size)%; line-height: \(String(format: "%.2f", lineHeight)); }
        h1, h2, h3, h4, h5, h6 { font-family: \(family(headingFont, fallback: "Georgia, serif")); }
        header.title-only h1 { font-family: \(family(headingFont, fallback: "Georgia, serif")); color: #808080; }
        dfn { font-style: inherit; border-bottom: none; }
        a[role="doc-glossref"], a[data-glossary-id] { text-decoration: none; cursor: text; }
        img { max-width: 100%; height: auto; }
        figure { margin-left: 0; margin-right: 0; }
        table { border-collapse: collapse; margin: 1.2em auto; border-top: 1px solid; border-bottom: 1px solid; }
        th { text-align: left; border-bottom: 0.5px solid; padding: 0.3em 1.2em 0.3em 0; }
        td { text-align: left; vertical-align: top; padding: 0.25em 1.2em 0.25em 0; }
        th:last-child, td:last-child { padding-right: 0; }
        pre { background: rgba(127, 127, 127, 0.12); padding: 0.8em 1em; border-radius: 4px; overflow-x: auto; }
        pre code { font-size: 0.85em; white-space: pre-wrap; }
        .affiliation, .author-detail, .author-detail a, .author-details, .author-details a, .byline, .license, .license a, .acm-reference { color: inherit !important; }
        \(extra)
        \(theme.css)
        """
    }

    private static func family(_ name: String, fallback: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : "\"\(trimmed)\", \(fallback)"
    }
}

/// The grid of coloured circles — one per theme — shared by the native
/// page bars (Horizontal, Focus) and the faithful foot bar, so every
/// mode offers the full palette from the same view.
struct ReaderThemePalette: View {
    @AppStorage(AppSettings.readerThemeKey) private var themeRaw = ReaderTheme.highContrast.rawValue
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Colour Theme")
                .font(.callout.weight(.medium))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 4), count: 6),
                      spacing: 4) {
                ForEach(ReaderTheme.allCases) { theme in
                    let isSelected = themeRaw == theme.rawValue
                    let bg = theme.background(for: colorScheme) ?? Color.white
                    Button { themeRaw = theme.rawValue } label: {
                        Circle()
                            .fill(bg)
                            .frame(width: 26, height: 26)
                            .overlay(
                                Circle().strokeBorder(
                                    isSelected ? Color.accentColor : Color.clear,
                                    lineWidth: 2)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(theme.displayName)
                }
            }
        }
        .padding(12)
    }
}

// AppFonts — the reader's chosen faces — lives in AppFonts.swift,
// shared with the visionOS target.

/// The rendered EPUB with its chrome: a thin bar naming the book and the
/// way back. The Visual-Meta toggle lives inline in the page itself (a
/// centered button where the appendix sits), not up here.
struct EPUBReaderScreen: View {
    @AppStorage(AppSettings.readerThemeKey) private var themeRaw = ReaderTheme.highContrast.rawValue
    /// Settings' Marked Text style — the ink for a book's marks shown when
    /// the writer published them hidden and gave no colour.
    @AppStorage("markedTextStyle") private var markedStyleRaw = MarkedTextStyle.orange.rawValue
    @AppStorage(AppSettings.readerBodyFontKey) private var bodyFont = ReaderStyle.defaultBodyFont
    @AppStorage(AppSettings.readerHeadingFontKey) private var headingFont = ReaderStyle.defaultHeadingFont
    /// The foot's mode words: Faithful is the WebView rendering; the
    /// rest are the native reading styles (OrigamiReadingView).
    @AppStorage("readerMode") private var readerModeRaw = EPUBReaderMode.faithful.rawValue
    /// Read Aloud's speed and system voice (Settings ▸ Assistive), the
    /// same the Origami reading styles use.
    @AppStorage(AppSettings.readAloudRateKey) private var readAloudRate: Double = 1.0
    @AppStorage(AppSettings.readAloudVoiceIDKey) private var readAloudVoiceID = ""
    @Environment(AppModel.self) private var model
    let book: OpenEPUB
    var onClose: () -> Void

    /// A lifted slip opened on the faithful page: the quote whole,
    /// with Delete.
    private struct LiftTarget: Identifiable {
        let annotation: WebAnnotation
        var id: String { annotation.id }
    }
    @State private var liftTarget: LiftTarget?

    /// The book's library address — the sidecar's key.
    private var bookAddress: String {
        model.epubRecords.first { $0.folder == book.id }?.id ?? book.id
    }

    /// A comment being written or read on the faithful page.
    private struct CommentTarget: Identifiable {
        let annotation: WebAnnotation
        var id: String { annotation.id }
    }
    @State private var commentTarget: CommentTarget?

    /// The comments that landed on a heading, standing as slips over the
    /// page — the same little slips the native readings float, and the
    /// same verbs: drag to move, click to open and write, ctrl-click to
    /// delete. Positions are absolute within the reader's frame, as a
    /// lifted quote's are, since a WebView page reports no frames to
    /// SwiftUI. Fresh slips step down the page so several never stack.
    @ViewBuilder private var commentSlipsLayer: some View {
        let address = bookAddress
        let slips = headingComments
        ForEach(Array(slips.enumerated()), id: \.element.id) { index, annotation in
            MarginNoteView(
                note: annotation,
                fontSize: 11,
                position: CGPoint(
                    x: annotation.placement.map { CGFloat($0.dx) } ?? 120,
                    y: annotation.placement.map { CGFloat($0.dy) }
                        ?? (120 + CGFloat(index) * 54)),
                onMove: { moved in
                    model.setNotePlacement(
                        WebAnnotation.Placement(near: nil, dx: moved.x, dy: moved.y),
                        forAnnotationID: annotation.id, address: address)
                },
                onOpen: { commentTarget = CommentTarget(annotation: annotation) })
                // Ctrl-click deletes the note: it leaves the sidecar and
                // does not come back.
                .contextMenu {
                    Button("Delete", role: .destructive) {
                        model.removeAnnotation(id: annotation.id, address: address)
                    }
                }
        }
        .sheet(item: $commentTarget) { target in
            // The reader's own words, so they stay editable — the same
            // sheet the native readings open.
            AnnotationEditorSheet(
                text: target.annotation.body?.value ?? "",
                onDelete: {
                    model.removeAnnotation(id: target.annotation.id, address: address)
                },
                onCopy: { text in copyCommentCitation(target.annotation, note: text) },
                onSave: { text in
                    model.updateAnnotation(id: target.annotation.id, note: text,
                                           address: address)
                })
        }
    }

    /// The lifted quotes, floating over the WebView page.
    @ViewBuilder private var liftSlipsLayer: some View {
        let address = bookAddress
        ForEach(model.liftSlips(forAddress: address), id: \.id) { annotation in
            MarginNoteView(
                note: annotation,
                fontSize: 11,
                position: CGPoint(
                    x: annotation.placement.map { CGFloat($0.dx) } ?? 160,
                    y: annotation.placement.map { CGFloat($0.dy) } ?? 300),
                onMove: { moved in
                    model.setNotePlacement(
                        WebAnnotation.Placement(near: nil, dx: moved.x, dy: moved.y),
                        forAnnotationID: annotation.id, address: address)
                },
                onOpen: { liftTarget = LiftTarget(annotation: annotation) })
                // Ctrl-click deletes the slip: the annotation leaves the
                // sidecar and does not come back.
                .contextMenu {
                    Button("Delete", role: .destructive) {
                        model.removeLiftSlip(id: annotation.id, address: address)
                    }
                }
        }
        .sheet(item: $liftTarget) { target in
            VStack(alignment: .leading, spacing: 12) {
                Text("Lifted Quote").font(.headline)
                ScrollView {
                    Text(target.annotation.target.selectors.compactMap {
                        if case .quote(let exact, _, _) = $0 { return exact }
                        return nil
                    }.first ?? "")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 80, maxHeight: 240)
                HStack {
                    Button("Delete", role: .destructive) {
                        model.removeLiftSlip(id: target.annotation.id,
                                             address: bookAddress)
                        liftTarget = nil
                    }
                    Spacer()
                    Button("Done") { liftTarget = nil }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 380)
        }
    }

    // Edited theme colours apply live: every override write bumps this,
    // and the changed CSS reinstalls on the WebView without a reload.
    @AppStorage(ThemeColorOverrides.tickKey) private var themeEditTick = 0
    // The Notes style: a change re-renders this view, and the wrapped
    // WebView swaps its endnote marks live.
    @AppStorage(ReaderNoteStyle.defaultsKey) private var noteStyleRaw =
        ReaderNoteStyle.superscript.rawValue
    private var theme: ReaderTheme {
        _ = themeEditTick
        _ = noteStyleRaw
        return ReaderTheme(rawValue: themeRaw) ?? .highContrast
    }

    /// Whether this book explicitly is a transcript — only then does
    /// the foot offer the Transcript mode. (The structured document is
    /// cached per book, so the check costs one import at most.)
    private var isTranscriptBook: Bool {
        guard let doc = model.readingDoc(forBook: book) else { return false }
        return doc.documentType == LiquidDoc.DocumentType.transcript.rawValue
            || (doc.body ?? []).contains { $0.speaker != nil }
    }

    private var availableModes: [EPUBReaderMode] {
        // Full Width (.scroll) is nested inside the Default group bracket,
        // not shown as a standalone mode word. Outline mode is also hidden
        // (its group appears inline beside Default).
        EPUBReaderMode.allCases.filter {
            $0 != .outline && $0 != .scroll && ($0 != .transcript || isTranscriptBook)
        }
    }

    private var readerMode: EPUBReaderMode {
        let mode = EPUBReaderMode(rawValue: readerModeRaw) ?? .faithful
        // A transcript mode left over from a transcript book falls back
        // to the book's own pages here.
        if mode == .transcript, !isTranscriptBook { return .faithful }
        // Full Width is no longer a view of its own — only the host of
        // a standing fold. Left over from before, it reads as Scroll.
        if mode == .scroll, model.readerFoldLevel == 0, model.readerFindFoldTerm == nil {
            return .faithful
        }
        return mode
    }

    // The native styles' own type values — one setting, every mode: the
    // faithful pages' CSS scales with the same steppers as Horizontal.
    @AppStorage("readingFontDelta") private var fontDelta = 3.0
    @AppStorage("readingLineSpacing") private var lineSpacing = 3.0
    @AppStorage("faithfulPublisherStyles") private var publisherStyles = false
    @AppStorage("faithfulJustify") private var justify = false
    @AppStorage("faithfulHyphenate") private var hyphenate = false
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("faithfulMeasure") private var measure = 0.0
    /// Scroll reads in a column, as Author's text does: the old "Full"
    /// (0) stands as Medium, leaving margins either side of it.
    private var effectiveMeasure: Double { measure > 0 ? measure : 38 }
    /// What each margin beside the column holds, and whether the margins
    /// fade 4 seconds after the pointer leaves — Author's three settings.
    @AppStorage(ReaderMarginMode.leftKey) private var leftMarginRaw = ReaderMarginMode.annotation.rawValue
    @AppStorage(ReaderMarginMode.rightKey) private var rightMarginRaw = ReaderMarginMode.outline.rawValue
    @AppStorage(ReaderMarginMode.autoHideKey) private var marginsAutoHide = true
    /// The element id of the heading at the top of the page (from the
    /// page's own script); "" above the first heading.
    @State private var currentHeadingID = ""
    /// The Outline entry that heading belongs to — kept when the page's
    /// heading is one the contents does not list.
    @State private var currentOutlineID: String?
    /// Margins on show (with auto-hide on, only while the pointer is in
    /// one and for 4 seconds after it leaves).
    @State private var marginsShown = false
    @State private var marginHideTask: Task<Void, Never>?
    /// The Annotation margin has the keyboard: it stays on show.
    @State private var annotationMarginEditing = false
    @AppStorage("reopenWhereLeftOff") private var reopenWhereLeftOff = false
    /// Read aloud on the book's own pages: the shared controller (the
    /// chosen voice), fed the page's sentences; the stamp asks the page
    /// for them.
    @State private var pageReader = ReadAloudController()
    /// The book's own narration (EPUB media overlays), when the chapter
    /// carries one — preferred over the synthetic voice.
    @State private var overlayPlayer = MediaOverlayPlayer()
    /// Reading aloud carries on into the next chapter until stopped.
    @State private var readingOn = false
    @State private var advancingForReading = false
    @State private var readAloudStamp = 0
    /// Words per chapter, counted once per book in the background — the
    /// progress and time-left readout's weights.
    @State private var chapterWords: [Int] = []
    @State private var showsFaithfulPalette = false
    @State private var showsFaithfulType = false

    /// The foot bar's progress readout, held to one line at its own width.
    private var readerCSS: String {
        ReaderStyle.css(bodyFont: bodyFont, headingFont: headingFont, theme: theme,
                        fontDelta: fontDelta, lineSpacing: lineSpacing,
                        options: .init(publisherStyles: publisherStyles, justify: justify,
                                       hyphenate: hyphenate, measure: effectiveMeasure))
    }

    /// The palette and type marks on the faithful (Scrolling) foot bar —
    /// the same pair the Horizontal page bar carries.
    /// The pile at the foot bar's LEFT — the same pair the Horizontal
    /// page bar carries at its own left edge.
    @ViewBuilder private var faithfulPileControls: some View {
        if let record = model.epubRecords.first(where: { $0.folder == book.id }) {
            HStack(spacing: 8) {
                // No To Read (7 Dec 2026, Frode).
                Button { model.toggleTopOfPile(record) } label: {
                    Image(systemName: model.isTopOfPile(record) ? "pin.fill" : "pin")
                        .foregroundStyle(model.isTopOfPile(record)
                                         ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain)
                .help(model.isTopOfPile(record) ? "Unpin" : "Pin — first in the pile")
                .accessibilityLabel(model.isTopOfPile(record) ? "Unpin" : "Pin — first in the pile")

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
        } else if book.sourceFile != nil {
            // No record AND a file of its own to import: the book is
            // being looked at, not kept. Pinning and setting aside are
            // verbs of the pile, and there is no pile yet — so the place
            // they would stand offers the one verb that matters.
            //
            // The `sourceFile` test is what keeps this honest: a shelved
            // book has no source file (it IS the library's), so no
            // moment of a slow or missing record lookup can flash an
            // import offer over a book already in the library.
            ImportToLibraryButton(book: book)
        }
    }

    /// Through the whole book, by words: the chapters before, and this
    /// chapter's scrolled share.
    private var bookProgress: (fraction: Double, minutesLeft: Int)? {
        guard chapterWords.count == chapters.count, chapterIndex < chapterWords.count else { return nil }
        let total = chapterWords.reduce(0, +)
        guard total > 0 else { return nil }
        let before = chapterWords.prefix(chapterIndex).reduce(0, +)
        let read = Double(before) + lastFraction * Double(chapterWords[chapterIndex])
        let fraction = min(1, read / Double(total))
        // 238 words a minute, the average adult silent reading rate.
        return (fraction, Int((Double(total) - read) / 238.0 + 0.5))
    }

    /// A readable name for where the reader is.
    private var placeLabel: String {
        let chapter = tocEntries.first { $0.subpath == subpath(of: currentContent) && $0.fragment == nil }?.label
            ?? (chapters.count > 1 ? "Chapter \(chapterIndex + 1)" : book.title)
        return "\(chapter) \u{00B7} \(Int(lastFraction * 100))%"
    }

    /// Speaks the page from the first sentence in view (or the selected
    /// one), each highlighted as it is read.
    private func startPageReading(sentences: [String], from start: Int) {
        let units = sentences.enumerated().dropFirst(max(0, min(start, sentences.count)))
            .map { index, text in SpeechUnit(blockID: "s\(index)", text: text, kind: .paragraph) }
        pageReader.startReading(Array(units),
                                options: SpeechOptions(rate: Float(readAloudRate),
                                                       voiceID: readAloudVoiceID))
    }

    /// The sentence being spoken, as its index in the page's list.
    private var speakingSentence: Int? {
        guard let id = pageReader.activeBlockID, id.hasPrefix("s") else { return nil }
        return Int(id.dropFirst())
    }

    @ViewBuilder private var faithfulTypeControls: some View {
        HStack(spacing: 8) {
            // Read aloud: the book's own narration when the chapter has
            // one, else the chosen voice; start, pause and resume; stop.
            let speaking = pageReader.isPlaying || overlayPlayer.isPlaying
            let active = pageReader.isPlaying || pageReader.isPaused || overlayPlayer.isActive
            Button {
                if overlayPlayer.isActive {
                    overlayPlayer.togglePause()
                } else if pageReader.isPlaying || pageReader.isPaused {
                    pageReader.togglePlayPause()
                } else {
                    let clips = MediaOverlay.clips(inUnpackedFolder: book.base,
                                                   chapter: subpath(of: currentContent))
                    readingOn = true
                    if clips.isEmpty { readAloudStamp += 1 } else { overlayPlayer.play(clips) }
                }
            } label: {
                Image(systemName: speaking ? "pause.circle" : "speaker.wave.2")
                    .foregroundStyle(active ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help(speaking ? "Pause reading aloud"
                  : active ? "Resume reading aloud" : "Read aloud from here — the book\u{2019}s own narration when it has one")
            if active {
                Button { readingOn = false; pageReader.stopReading(); overlayPlayer.stop() } label: {
                    Image(systemName: "stop.circle").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Stop reading aloud")
                .accessibilityLabel("Stop reading aloud")
            }
            if let progress = bookProgress {
                // One line always — it never wraps a letter a line (which
                // stood the whole foot bar on end). In a narrow window it is
                // cut short with … rather than swapped for a shorter form:
                // a ViewThatFits here re-chose its form on every pass when
                // the foot's widths shifted, and AppKit's constraint passes
                // looped until the app crashed (18 Nov 2026).
                Text(progress.minutesLeft > 0
                     ? "\(Int(progress.fraction * 100))% \u{00B7} \(progress.minutesLeft) min left"
                     : "\(Int(progress.fraction * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
                .help("Through the book, and reading time left at an average pace")
                .accessibilityLabel("Through the book, and reading time left at an average pace")
            }
            Menu {
                Button("Add Bookmark Here") {
                    model.addBookmark(.init(chapter: subpath(of: currentContent),
                                            fraction: lastFraction, label: placeLabel),
                                      forFolder: book.id)
                }
                let marks = model.bookmarks(forFolder: book.id)
                if !marks.isEmpty {
                    Divider()
                    ForEach(marks) { mark in
                        Button(mark.label) { goToBookmark(mark) }
                    }
                    Divider()
                    Menu("Remove Bookmark") {
                        ForEach(marks) { mark in
                            Button(mark.label) { model.removeBookmark(mark.id, forFolder: book.id) }
                        }
                    }
                }
            } label: {
                Image(systemName: "bookmark")
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Bookmarks")
            .accessibilityLabel("Bookmarks")
            Button { showsFaithfulPalette.toggle() } label: {
                Image(systemName: "paintpalette")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Colour — reading theme")
            .accessibilityLabel("Colour — reading theme")
            .popover(isPresented: $showsFaithfulPalette) { ReaderThemePalette() }

            Button { showsFaithfulType.toggle() } label: {
                Image(systemName: "textformat.size")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Type — text size and line spacing")
            .accessibilityLabel("Type — text size and line spacing")
            .popover(isPresented: $showsFaithfulType) { faithfulTypePanel }
        }
    }

    /// Size and spacing for the book's own pages — the stored values the
    /// native styles read too, driving the injected CSS live.
    private var faithfulTypePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                Text("Size")
                    .foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .leading)
                Spacer()
                Button { fontDelta = max(fontDelta - 1, -6) } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.plain)
                Text("\(fontDelta >= 0 ? "+" : "")\(Int(fontDelta))")
                    .font(.callout.monospacedDigit())
                    .frame(width: 36, alignment: .center)
                Button { fontDelta = min(fontDelta + 1, 18) } label: {
                    Image(systemName: "plus.circle")
                }
                .buttonStyle(.plain)
            }
            .disabled(publisherStyles)
            HStack(spacing: 0) {
                Text("Spacing")
                    .foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .leading)
                Spacer()
                Button { lineSpacing = max(lineSpacing - 1, 0) } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.plain)
                Text("\(Int(lineSpacing))")
                    .font(.callout.monospacedDigit())
                    .frame(width: 36, alignment: .center)
                Button { lineSpacing = min(lineSpacing + 1, 18) } label: {
                    Image(systemName: "plus.circle")
                }
                .buttonStyle(.plain)
            }
            .disabled(publisherStyles)
            Divider()
            // Always a column — the margins beside it carry the Outline.
            Picker("Width", selection: Binding(get: { effectiveMeasure },
                                               set: { measure = $0 })) {
                Text("Wide").tag(46.0)
                Text("Medium").tag(38.0)
                Text("Narrow").tag(32.0)
            }
            .pickerStyle(.segmented)
            Toggle("Justify", isOn: $justify)
            Toggle("Hyphenate", isOn: $hyphenate)
            Divider()
            // The book's own typography, with only colour and the choices
            // above laid over it.
            Toggle("Publisher\u{2019}s Styles", isOn: $publisherStyles)
                .help("Use the book\u{2019}s own fonts, size and spacing")
        }
        .padding(12)
        .frame(minWidth: 260)
    }

    // MARK: Chapters (the whole spine, for plain chaptered books)

    @State private var chapterIndex = 0
    /// The coming chapter change is the one scroll's own report of the
    /// chapter now in view, not a move to another chapter.
    @State private var chapterScrolledIntoView = false
    /// Bumped by a move to a chapter's top with no place in it.
    @State private var chapterJumpStamp = 0
    /// Bumped per table-of-contents jump so the same fragment can be
    /// revisited; the view scrolls when the stamp changes.
    @State private var requestedFragment: String?
    @State private var fragmentStamp = 0
    /// Where following a link inside the book left from — Back returns.
    @State private var linkHistory: [(chapter: Int, fraction: Double)] = []
    /// The scroll fraction a Back asks for, applied with fragmentStamp.
    @State private var requestedFraction: Double?
    /// The page's scroll position as last reported.
    @State private var lastFraction: Double = 0
    /// The scroll fraction to restore once, when reopening where the
    /// reader left off.
    @State private var initialFraction: Double?
    @State private var showsContents = false
    /// The foot's Annotate composer — the note on the whole document.
    @State private var showsDocumentAnnotation = false
    @State private var tocEntries: [OrigamiEPUBImporter.TOCEntry] = []
    /// The book's print pages, for Go to Page and cited page numbers.
    @State private var pageTargets: [OrigamiEPUBImporter.PageTarget] = []
    @State private var pageField = ""
    /// The selection a comment is being written for; non-nil shows the sheet.
    @State private var commentSelection: ReaderSelection?
    /// The author's own map of the book (§10.3), in a sheet.
    @State private var showsAuthoredMap = false

    /// The Map word's action: present when the book carries a Map.
    private var mapAction: (() -> Void)? {
        model.readingDoc(forBook: book)?.hasAuthoredMap == true ? { showsAuthoredMap = true } : nil
    }

    /// Whether this screen, not the native reading inside it, carries the
    /// foot: the faithful page, and the AI, Overview and References pages.
    private var hostsOwnFoot: Bool {
        readerMode == .faithful || model.readingAnalysisKind != nil
            || model.readingOverviewOn || model.readingReferencesOn
    }
    /// The book's details and accessibility, in a sheet.
    @State private var showsBookInfo = false
    /// The passage whose citing places are listed.
    @State private var citedHereTarget: CitedHereTarget?
    private struct CitedHereTarget: Identifiable { let id: String }

    /// Which of this book's passages the library cites, by bare id.
    private var citedHereMap: [String: [CitedHere]] {
        guard let record = model.epubRecords.first(where: { $0.folder == book.id }) else { return [:] }
        return model.citedHere(inBook: record)
    }
    /// The book's equations (§7.7.1), in a sheet — opened on the one
    /// clicked, when a click opened it.
    @State private var showsEquations = false
    @State private var equationFocus: String?
    /// The citation whose card is up — the same card the native styles
    /// show, over the faithful page.
    @State private var citationCard: FaithfulCitation?
    /// A figure jump opens the image in its own window.
    @Environment(\.openWindow) private var openWindow

    private struct FaithfulCitation: Identifiable {
        let key: String
        var id: String { key }
    }


    // MARK: Find in the book (⌘F, ⌘G, ⇧⌘G)

    @State private var showsFind = false
    @State private var findText = ""
    /// Bumped per step; the direction rides beside it. Whichever
    /// presentation is up answers — the WebView's own find, or the
    /// native styles' paragraph search.
    @State private var findStamp = 0
    /// Find runs while its bar shows — or during a find-fold, which
    /// highlights its words and steps them with ⌘G without the bar.
    private var findIsLive: Bool { showsFind || model.readerFindFoldTerm != nil }
    @State private var findForward = true
    @FocusState private var findFocused: Bool
    /// The whole book's matches, listed from the find bar.
    @State private var bookHits: [BookSearchHit] = []
    @State private var showsBookHits = false
    @State private var searchingBook = false
    /// A find to run once a newly chosen chapter has loaded.
    @State private var findOnLoad: String?
    @State private var findOnLoadStamp = 0

    struct BookSearchHit: Identifiable, Hashable {
        let id = UUID()
        let chapter: Int
        let chapterLabel: String
        let snippet: String
    }
    /// Arrow-key navigation in Scrolling: ↑/↓ step the headings (the
    /// stamp carries each press to the WebView), ←/→ walk the list.
    @State private var headingStep = 0
    @State private var headingStamp = 0
    @State private var arrowMonitor: Any?

    /// The paper before or after this one in its list — the journal's
    /// papers when the book names a venue, the library otherwise,
    /// pinned first as the lists show them.
    private func openNeighbor(_ step: Int) {
        guard let record = model.epubRecords.first(where: { $0.folder == book.id })
        else { return }
        let pool = record.venue.map { model.epubRecords(inPublication: $0) }
            ?? model.shownEPUBRecords
        let ordered = model.pinnedFirst(pool)
        guard let index = ordered.firstIndex(where: { $0.id == record.id }),
              ordered.indices.contains(index + step)
        else { NSSound.beep(); return }
        model.openStoredEPUB(ordered[index + step])
    }

    /// Searches every chapter's words for the find text, off the main
    /// thread, and lists each match with its surroundings.
    private func searchWholeBook() {
        let term = findText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        let files = chapters
        let labels = files.map { url in
            tocEntries.first { $0.subpath == subpath(of: url) && $0.fragment == nil }?.label
                ?? url.deletingPathExtension().lastPathComponent
        }
        searchingBook = true
        Task.detached(priority: .userInitiated) {
            var hits: [BookSearchHit] = []
            for (index, url) in files.enumerated() where hits.count < 300 {
                guard let data = try? Data(contentsOf: url) else { continue }
                var text = OrigamiEPUBImporter.decodedText(data)
                if let body = text.range(of: "<body", options: .caseInsensitive) {
                    text = String(text[body.lowerBound...])
                }
                text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                    .replacingOccurrences(of: "&nbsp;", with: " ")
                    .replacingOccurrences(of: "&amp;", with: "&")
                    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                var from = text.startIndex
                while hits.count < 300,
                      let range = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive],
                                             range: from..<text.endIndex) {
                    let start = text.index(range.lowerBound, offsetBy: -60, limitedBy: text.startIndex) ?? text.startIndex
                    let end = text.index(range.upperBound, offsetBy: 80, limitedBy: text.endIndex) ?? text.endIndex
                    let snippet = (start > text.startIndex ? "\u{2026}" : "")
                        + text[start..<end].trimmingCharacters(in: .whitespaces)
                        + (end < text.endIndex ? "\u{2026}" : "")
                    hits.append(BookSearchHit(chapter: index, chapterLabel: labels[index], snippet: snippet))
                    from = range.upperBound
                }
            }
            await MainActor.run {
                bookHits = hits
                searchingBook = false
                showsBookHits = true
            }
        }
    }

    /// The whole book's matches: chapter and surroundings; a click opens
    /// the chapter and finds the words there.
    private var bookHitsList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(bookHits.isEmpty ? "No matches in this book"
                 : bookHits.count >= 300 ? "The first 300 matches"
                 : bookHits.count == 1 ? "1 match" : "\(bookHits.count) matches")
                .font(.headline)
                .padding(12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(bookHits) { hit in
                        Button {
                            showsBookHits = false
                            // The native styles already search the whole
                            // book: there a hit is simply the next match.
                            if readerMode == .faithful, hit.chapter != chapterIndex {
                                chapterIndex = hit.chapter
                                chapterJumpStamp += 1
                                initialFraction = nil
                                requestedFraction = nil
                                requestedFragment = nil
                                findOnLoad = findText
                                findOnLoadStamp += 1
                            } else {
                                findForward = true
                                findStamp += 1
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(hit.chapterLabel).font(.caption).foregroundStyle(.secondary)
                                Text(hit.snippet).font(.callout).lineLimit(3)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
        }
        .frame(width: 420)
        .frame(maxHeight: 460)
    }

    private var findBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Find in book", text: $findText)
                .textFieldStyle(.plain)
                .focused($findFocused)
                .onSubmit { stepFind(forward: true) }
            Button {
                stepFind(forward: false)
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.plain)
            .disabled(findText.isEmpty)
            .help("Previous match (⇧⌘G)")
            Button {
                stepFind(forward: true)
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.plain)
            .disabled(findText.isEmpty)
            .help("Next match (⌘G)")
            // Every chapter, not only the one on the page.
            Button {
                searchWholeBook()
            } label: {
                if searchingBook { ProgressView().controlSize(.small) }
                else { Text("All Chapters") }
            }
            .buttonStyle(.link)
            .disabled(findText.isEmpty)
            .help("List the matches in every chapter of the book")
            .popover(isPresented: $showsBookHits, arrowEdge: .bottom) { bookHitsList }
            Button {
                closeFind()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help("Done")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func stepFind(forward: Bool) {
        guard !findText.isEmpty else { return }
        findForward = forward
        findStamp += 1
    }

    /// The words selected in the reading right now — the paragraphs
    /// are AppKit text views, so the key window's first responder
    /// carries the selection. Nil when nothing is selected.
    private func selectedReadingText() -> String? {
        guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView else {
            return nil
        }
        let range = textView.selectedRange()
        guard range.length > 0, range.location != NSNotFound,
              range.location + range.length <= (textView.string as NSString).length
        else { return nil }
        let selected = (textView.string as NSString).substring(with: range)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return selected.isEmpty ? nil : selected
    }

    private func closeFind() {
        showsFind = false
        findText = ""
        findStamp += 1   // an empty find clears the page's highlights
        // Closing Find also closes a standing find-fold: the reading
        // unfolds to where it stood.
        if model.readerFindFoldTerm != nil {
            model.readerFindFoldTerm = nil
            model.readerFoldLevel = 0
        }
    }

    private var chapters: [URL] {
        book.chapters.isEmpty ? [book.content] : book.chapters
    }

    private var currentContent: URL {
        chapters[max(0, min(chapterIndex, chapters.count - 1))]
    }

    /// Scroll reads a chaptered book as one page (Frode, 22 Nov 2026) —
    /// except a fixed-layout book, whose pages are designed one by one,
    /// and a scripted one, whose chapters' own scripts must run.
    private var readsAsOneScroll: Bool {
        let rendition = model.rendition(inUnpackedFolder: book.base)
        return !book.chapters.isEmpty && chapters.count > 1
            && !rendition.fixedLayout && rendition.scriptedDocuments.isEmpty
    }

    /// A content URL as the folder-relative subpath the importer and the
    /// reading-position store both speak.
    private func subpath(of url: URL) -> String {
        url.path.replacingOccurrences(of: book.base.path + "/", with: "")
    }

    var body: some View {
        VStack(spacing: 0) {
            // No top strip: the article opens straight onto its own
            // title. Contents and chapter stepping live in the foot
            // bar's contents popover; the way back to the library is
            // the sidebar (or ⌘L), never a close button.
            if showsFind {
                findBar
            }
            // Other editions of this work: a newer one, and notes made on
            // another (§4.3, §6.4).
            BookNotices(book: book)
            if let kind = model.readingAnalysisKind {
                // An AI reading takes the whole page; the foot stays,
                // so the way back is one click on any word.
                ReadingAnalysisScreen(kind: kind)
                    // The lifted quotes float over an AI reading too —
                    // as they do over the faithful page and the native
                    // styles.
                    .overlay(alignment: .topLeading) { liftSlipsLayer }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        ReadingFootBar(modes: availableModes,
                                       outlineAvailable: model.readingDoc(forBook: book) != nil,
                                       onMap: mapAction)
                    }
            } else if model.readingOverviewOn, let doc = model.readingDoc(forBook: book) {
                // Overview takes the whole page, as an AI reading does;
                // the foot stays, so any word there is the way back.
                OverviewReadingScreen(doc: doc)
                    .id(book.readingID)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        ReadingFootBar(modes: availableModes,
                                       outlineAvailable: true,
                                       onMap: mapAction)
                    }
            } else if model.readingReferencesOn {
                // References takes the whole page too; the foot stays.
                ReferencesScreen(book: book)
                    .id(book.readingID)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        ReadingFootBar(modes: availableModes,
                                       outlineAvailable: model.readingDoc(forBook: book) != nil,
                                       onMap: mapAction)
                    }
            } else if readerMode == .faithful {
                // The slips stand above the WebView, where the reader
                // left them: lifted quotes (which had no layer here at
                // all, so a quote lifted in Scrolling — the mode every
                // book opens in — left a slip nobody could see), and
                // comments on headings, which float rather than ink the
                // heading.
                faithfulReader
                    .overlay(alignment: .topLeading) { liftSlipsLayer }
                    .overlay(alignment: .topLeading) { commentSlipsLayer }
                    // After following a link inside the book: the way back.
                    .overlay(alignment: .topLeading) {
                        if !linkHistory.isEmpty {
                            Button {
                                goBackInBook()
                            } label: {
                                Label("Back", systemImage: "chevron.backward")
                                    .font(.callout)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(.regularMaterial, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Back to where the link was clicked (⌘[)")
                            .padding(12)
                        }
                    }
                    .onAppear { model.readerBackHandler = { goBackInBook() } }
                    .onDisappear {
                        model.readerBackHandler = nil
                        pageReader.stopReading()
                        overlayPlayer.stop()
                    }
                    // Another chapter's page is not the sentences being read —
                    // but in one scroll, a chapter the reading (or the
                    // reader) scrolled into is the same page read on.
                    .onChange(of: chapterIndex) {
                        if chapterScrolledIntoView {
                            chapterScrolledIntoView = false
                            return
                        }
                        pageReader.stopReading()
                        overlayPlayer.stop()
                        if advancingForReading {
                            // The chapter reading finished into: start again
                            // at its top once the page has loaded.
                            advancingForReading = false
                            Task {
                                try? await Task.sleep(for: .milliseconds(1200))
                                guard readingOn else { return }
                                let clips = MediaOverlay.clips(inUnpackedFolder: book.base,
                                                               chapter: subpath(of: currentContent))
                                if clips.isEmpty { readAloudStamp += 1 } else { overlayPlayer.play(clips) }
                            }
                        } else {
                            readingOn = false
                        }
                    }
                    // A chapter read to its end runs on into the next.
                    .onChange(of: pageReader.isPlaying || pageReader.isPaused || overlayPlayer.isActive) { _, active in
                        guard !active, readingOn else { return }
                        if chapterIndex < chapters.count - 1 {
                            advancingForReading = true
                            chapterIndex += 1
                            chapterJumpStamp += 1
                        } else {
                            readingOn = false
                        }
                    }
            } else if let doc = model.readingDoc(forBook: book) {
                // A native reading style over the book's structured
                // body — the OrigamiReadingView carries the foot bar,
                // the folding, and the Aa menu itself.
                OrigamiReadingView(doc: doc,
                                   findText: findIsLive ? findText : "",
                                   findStamp: findStamp,
                                   findForward: findForward)
                    .id(book.readingID)
            } else {
                // The package would not read back as a structured
                // document: the faithful rendering stands.
                faithfulReader
            }
        }
        // Leaving the AI with a place to read on from (the column's
        // reading): a book in several files opens the chapter holding it,
        // so the page that loads can land there.
        .onChange(of: model.readingAnalysisKind == nil) { _, closed in
            guard closed, chapters.count > 1,
                  let fragment = model.pendingReaderFragment, !fragment.isEmpty,
                  let index = chapterIndex(containing: fragment),
                  index != chapterIndex else { return }
            chapterIndex = index
            requestedFragment = fragment
            fragmentStamp += 1
        }
        // However a fold is left — pinch out, Find closed, a click in it
        // — the reading returns to the view it came from, Scroll or
        // Horizontal: Full Width only ever hosts a standing fold.
        .onChange(of: model.readerFoldLevel == 0 && model.readerFindFoldTerm == nil) { _, unfolded in
            if unfolded { model.restoreModeAfterFold() }
        }
        // ⌘F, ⌘G, and ⇧⌘G land here from the View menu's counters.
        .onChange(of: model.readerFindShow) {
            // ⌘F over a live selection IS the search: no typing — the
            // reading folds at once to its headings with the full
            // sentences carrying the selected words, each highlighted.
            if let selected = selectedReadingText() {
                model.showFindFold(term: selected)
            } else {
                showsFind = true
                findFocused = true
            }
        }
        .onChange(of: model.readerFindNext) {
            if showsFind { stepFind(forward: true) } else { showsFind = true; findFocused = true }
        }
        .onChange(of: model.readerFindPrevious) {
            if showsFind { stepFind(forward: false) } else { showsFind = true; findFocused = true }
        }
        // The AI panel's names and keywords land here: each click asks
        // Find to run on those very words.
        .onChange(of: model.readerFindRequest) {
            guard let request = model.readerFindRequest else { return }
            findText = request.text
            if request.showsBar { showsFind = true }
            findForward = true
            findStamp += 1
        }
        // ContentView gives EPUBReaderScreen a .id(epub.id) so SwiftUI
        // recreates the view on every new book or paper — onChange would
        // never fire because each instance only ever sees its own book.
        // onAppear fires on every (re)creation — but recreation also
        // happens when full screen swaps the split view for the bare
        // pane, same book, and the reader's chosen mode (Horizontal)
        // must survive that crossing: reset only for a NEW book.
        .onAppear {
            if model.readerModeResetBookID != book.id {
                model.readerModeResetBookID = book.id
                readerModeRaw = EPUBReaderMode.faithful.rawValue
            }
            // Opened from Find's text matches: the book arrives already
            // searching for the words.
            if let pending = model.pendingBookFind, pending.recordID == model.openEPUBRecordID {
                model.pendingBookFind = nil
                findText = pending.text
                showsFind = true
                findForward = true
                findStamp += 1
            }
        }
        // A find-fold landing has shown its matches; the highlight
        // fades and the find bar folds away.
        .onChange(of: model.readerFindClear) {
            withAnimation(.easeInOut(duration: 0.6)) {
                showsFind = false
                findText = ""
                findStamp += 1
            }
        }
        // The book's Map stands in place of the reading, foot and all,
        // as Author's Map replaces its text; ⌘M or the Map word returns.
        .overlay {
            if showsAuthoredMap, let doc = model.readingDoc(forBook: book) {
                ReaderMapView(doc: doc, extras: model.authoredMapExtras(for: doc), bookKey: book.id,
                              onShowInText: { paragraphID in
                                  // A page holds bare ids; a profile book's address is path#id.
                                  let bare = paragraphID.split(separator: "#").last.map(String.init) ?? paragraphID
                                  if chapters.count > 1, let index = chapterIndex(containing: bare) {
                                      chapterIndex = index
                                  }
                                  initialFraction = nil
                                  requestedFragment = paragraphID
                                  fragmentStamp += 1
                              },
                              onClose: { showsAuthoredMap = false },
                              footBar: { left, right in
                                  AnyView(ReadingFootBar(
                                      modes: availableModes,
                                      outlineAvailable: true,
                                      leadingContent: { left },
                                      onMap: { showsAuthoredMap = false },
                                      mapActive: true,
                                      trailingContent: { right }))
                              })
            }
        }
        // The native styles carry their own foot and ⌘M; this screen
        // answers only where its own foot stands.
        .modifier(ReaderMapShortcut(available: mapAction != nil && !showsAuthoredMap
                                        && hostsOwnFoot) {
            showsAuthoredMap = true
        })
        .sheet(item: $citedHereTarget) { target in
            VStack(spacing: 0) {
                CitedHereList(citations: citedHereMap[target.id] ?? []) { citedHereTarget = nil }
                Divider()
                HStack {
                    Spacer()
                    Button("Done") { citedHereTarget = nil }.keyboardShortcut(.cancelAction)
                }
                .padding(10)
            }
        }
        .sheet(isPresented: $showsBookInfo) {
            BookInformationSheet(info: BookInformation.read(inUnpackedFolder: book.base))
        }
        .sheet(isPresented: $showsEquations) {
            EquationsSheet(base: book.base,
                           bookAddress: model.epubRecords.first { $0.folder == book.id }?.id ?? book.id,
                           focus: equationFocus) { href in
                let bare = href.split(separator: "#").last.map(String.init) ?? href
                if chapters.count > 1, let index = chapterIndex(containing: bare) {
                    chapterIndex = index
                }
                initialFraction = nil
                requestedFragment = bare
                fragmentStamp += 1
            }
        }
        // The selection dot, for Scroll and Horizontal alike: each reports
        // its selection into the model; this one layer draws the dot,
        // its menu and the context panel.
        .overlay { SelectionDotLayer() }
        .onChange(of: readerModeRaw) { model.selectionContext = nil }
        .onChange(of: book.id) { model.selectionContext = nil }
        .sheet(item: $commentSelection) { selection in
            ReaderCommentSheet(selection: selection) { note in
                model.addComment(note, on: selection)
            }
        }
        .sheet(item: $citationCard) { citation in
            // The same card the native styles show — the book's
            // structured document supplies the reference pool, or the
            // Visual-Meta pool alone when the body will not parse.
            if let doc = model.citationCardDoc(forBook: book) {
                CitationCardSheet(doc: doc, key: citation.key)
            } else {
                Text("The reference could not be read from this book.")
                    .foregroundStyle(.secondary)
                    .padding(30)
            }
        }
        .task(id: book.readingID) {
            // A fresh book opens at its start — unless it was opened by
            // following a quote link, in which case land on the linked
            // paragraph's chapter instead. (The left-off position is
            // still saved, should restoring ever return.)
            chapterIndex = 0
            requestedFragment = nil
            requestedFraction = nil
            linkHistory = []
            initialFraction = nil
            tocEntries = []
            currentHeadingID = ""
            currentOutlineID = nil
            chapterWords = []
            pageReader.stopReading()
            // Reopening where the reader left off, when asked for — never
            // over a quote link's own destination.
            if reopenWhereLeftOff, model.pendingReaderFragment == nil,
               let position = model.readingPosition(forFolder: book.id),
               let chapter = position.chapter,
               let index = chapters.firstIndex(where: { subpath(of: $0) == chapter }) {
                chapterIndex = index
                requestedFraction = position.fraction
                fragmentStamp += 1
            }
            if let fragment = model.pendingReaderFragment, !fragment.isEmpty {
                if chapters.count > 1, let index = chapterIndex(containing: fragment) {
                    chapterIndex = index
                }
            }
            // The Outline margin needs the contents from the first page —
            // read off the main thread, so the page shows first.
            await loadContents()
            // The chapters' words, counted off the main thread.
            let files = chapters
            let counts = await Task.detached(priority: .utility) {
                files.map { url -> Int in
                    guard let data = try? Data(contentsOf: url) else { return 0 }
                    let text = OrigamiEPUBImporter.decodedText(data)
                        .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                    return text.split(whereSeparator: { $0.isWhitespace }).count
                }
            }.value
            chapterWords = counts
        }
    }

    /// The faithful rendering: the EPUB's own pages in the WebView, the
    /// mode words at the foot so the native styles are one click away.
    // MARK: Margins (Author's, beside the Scroll column)

    /// The heading at the top of the page, as the Outline's entry: the
    /// contents entry naming it; the chapter's own entry above its first
    /// heading; the last one found while the page shows a heading the
    /// contents leaves out.
    private func updateOutlineCurrent(_ headingID: String) {
        currentHeadingID = headingID
        let chapter = subpath(of: currentContent)
        if !headingID.isEmpty,
           let entry = tocEntries.first(where: { $0.subpath == chapter && $0.fragment == headingID }) {
            if currentOutlineID != entry.id { currentOutlineID = entry.id }
        } else if headingID.isEmpty || currentOutlineID == nil {
            let chapterEntry = tocEntries.first { $0.subpath == chapter && $0.fragment == nil }?.id
            if currentOutlineID != chapterEntry { currentOutlineID = chapterEntry }
        }
    }

    /// Both margins over the page, each as wide as the space beside the
    /// column (Author's margin is the text container's side inset). The
    /// column is the page's own: the Width choice in ems plus its 1.5em
    /// padding either side, at the body's size. A margin too narrow to
    /// hold a heading is not drawn.
    @ViewBuilder private var marginsLayer: some View {
        let left = ReaderMarginMode(rawValue: leftMarginRaw) ?? .annotation
        let right = ReaderMarginMode(rawValue: rightMarginRaw) ?? .outline
        if left != .nothing || right != .nothing,
           !(left != .annotation && right != .annotation && tocEntries.isEmpty),
           !model.rendition(inUnpackedFolder: book.base).fixedLayout {
            GeometryReader { geo in
                let percent = Double(max(50, Int(((18 + fontDelta) / 18 * 100).rounded())))
                let em = 16.0 * percent / 100
                let column = (effectiveMeasure + 3) * em
                let width = floor((geo.size.width - column) / 2)
                if width >= 120 {
                    HStack(spacing: 0) {
                        margin(left, side: .left)
                            .frame(width: width)
                        Spacer(minLength: 0)
                        // Clear of the page's own scroll bar.
                        margin(right, side: .right)
                            .frame(width: max(0, width - 14))
                            .padding(.trailing, 14)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func margin(_ mode: ReaderMarginMode, side: ReaderOutlineMargin.Side) -> some View {
        switch mode {
        case .nothing:
            Color.clear.allowsHitTesting(false)
        case .outline:
            autoHiding(ReaderOutlineMargin(
                side: side,
                entries: tocEntries,
                currentID: currentOutlineID,
                headingFont: headingFont,
                textColor: theme.textColor(for: colorScheme) ?? Color(nsColor: .labelColor),
                background: theme.background(for: colorScheme) ?? Color(nsColor: .textBackgroundColor),
                onSelect: { entry in open(entry) }))
        case .annotation:
            autoHiding(ReaderAnnotationMargin(
                side: side,
                address: model.annotationAddress(forBook: book),
                bodyFont: bodyFont,
                textColor: theme.textColor(for: colorScheme) ?? Color(nsColor: .labelColor),
                background: theme.background(for: colorScheme) ?? Color(nsColor: .textBackgroundColor),
                onEditing: { editing in
                    annotationMarginEditing = editing
                    if editing { marginHideTask?.cancel(); marginsShown = true }
                }))
        }
    }

    /// Author's auto-hide: there at once when the pointer comes in, gone
    /// 4 seconds after it leaves — never while the Annotation margin is
    /// being written in. No fade either way.
    private func autoHiding<V: View>(_ margin: V) -> some View {
        margin
            .opacity(marginsAutoHide && !marginsShown ? 0 : 1)
            .contentShape(Rectangle())
            .onHover { inside in
                marginHideTask?.cancel()
                if inside {
                    marginsShown = true
                } else {
                    marginHideTask = Task { @MainActor in
                        try? await Task.sleep(for: .seconds(4))
                        guard !Task.isCancelled, !annotationMarginEditing else { return }
                        marginsShown = false
                    }
                }
            }
    }

    private var faithfulReader: some View {
        EPUBReaderView(
            book: book,
            // A fixed-layout page is a designed page: the theme's type and
            // image rules would distort it, so it is drawn as published.
            css: (model.rendition(inUnpackedFolder: book.base).fixedLayout ? "" : readerCSS)
                + ReaderMarks.shared.css(folder: book.id, base: book.base,
                                         style: MarkedTextStyle(rawValue: markedStyleRaw) ?? .orange,
                                         appearance: colorScheme),
            content: currentContent,
            chapterIndex: chapterIndex,
            chapterCount: chapters.count,
            continuous: readsAsOneScroll,
            onChapterInView: { index in
                guard index != chapterIndex, chapters.indices.contains(index) else { return }
                chapterScrolledIntoView = true
                chapterIndex = index
            },
            chapterJumpStamp: chapterJumpStamp,
            rendition: model.rendition(inUnpackedFolder: book.base),
            onChapterStep: { delta in step(by: delta) },
            annotations: paintedAnnotations,
            quoteLinks: model.quoteLinks(forBook: book),
            citedHereCounts: citedHereMap.mapValues(\.count),
            onCitedHere: { id in citedHereTarget = CitedHereTarget(id: id) },
            annotationsStamp: model.annotationsStamp,
            onHighlight: { selection in model.addHighlight(on: selection) },
            onAnnotate: { kind, selection in model.addTag(kind, on: selection) },
            onAddComment: { selection in commentSelection = selection },
            onRemoveAnnotation: { id in model.removeAnnotation(id: id) },
            // A trackpad pinch folds the reading into its Overview —
            // never a popup; a book whose structure will not read
            // simply stays on its pages.
            onPinchIn: {
                _ = withAnimation(ReadingFootBar.modeSwitch) {
                    model.foldOpenReadingIntoOverview()
                }
            },
            onPinchOut: { showsContents = false },
            // Step 0 substrate: for now, clicking a semantic element
            // names it and selecting text records the selection. Real
            // behaviours (furl/unfurl, select-and-act) plug in here next.
            onActivate: { ref in
                // An equation opens the equations sheet on itself: its
                // TeX, MathML and link, ready to copy.
                if ref.kind == "equation" {
                    equationFocus = ref.id
                    showsEquations = true
                    return
                }
                model.showNote("\(ref.kind.capitalized)\(ref.id.isEmpty ? "" : " · \(ref.id)")")
            },
            onSelect: { text in
                model.lastEPUBSelection = text
            },
            onSelectionAt: { selection, point in reportSelection(selection, at: point) },
            onCopyQuote: { text, page, fragment in copyAsQuote(text, page: page, fragment: fragment) },
            onCopyBookCitation: {
                if let record = model.epubRecords.first(where: { $0.folder == book.id }) {
                    model.copyCitation(book: record)
                }
            },
            onCopyParagraphLink: { fragment in
                model.copyParagraphLink(book: book, fragment: fragment)
            },
            onShowAuthoredMap: { showsAuthoredMap = true },
            onShowBookInfo: { showsBookInfo = true },
            onShowEquations: {
                equationFocus = nil
                showsEquations = true
            },
            glossaryDefinition: { text in model.glossaryDefinition(matching: text) },
            glossaryTargetDefinition: { target in model.glossaryDefinition(target: target) },
            onFollowLink: { address, fragment, quote in
                model.openEPUB(address: address, fragment: fragment, quote: quote)
            },
            onExternalLink: { model.claimLink($0) },
            resolveTransclusion: { address, fragment in
                model.transcludedText(forAddress: address, fragment: fragment)
            },
            resolveEndnote: { id in model.endnoteText(inBook: book, id: id) },
            onCitation: { key, ref in
                // An internal citation carries its address (typed rel and
                // #fragment included): when the cited book is here, follow
                // it. Everything else answers with the card.
                if !ref.isEmpty {
                    var address = ref
                    var fragment: String?
                    if let hash = address.firstIndex(of: "#") {
                        fragment = String(address[address.index(after: hash)...])
                        address = String(address[..<hash])
                    }
                    if let colon = address.firstIndex(of: ":"),
                       !address[..<colon].contains(".") {
                        address = String(address[address.index(after: colon)...])
                    }
                    if model.epubRecord(forAddress: address) != nil {
                        model.openEPUB(address: address, fragment: fragment)
                        return
                    }
                }
                let key = key.isEmpty ? ref : key
                // A reference naming a library book (its vm-id, or an
                // origamitext:// url) opens that book, as an internal
                // citation does.
                if !key.isEmpty,
                   model.openCitedLibraryBook(key: key, in: model.citationCardDoc(forBook: book)) {
                    return
                }
                if !key.isEmpty { citationCard = FaithfulCitation(key: key) }
            },
            numberedReferences: model.numberedReferenceCount(forBook: book),
            initialFragment: model.pendingReaderFragment,
            initialQuote: model.pendingReaderQuote,
            requestedFragment: requestedFragment,
            fragmentStamp: fragmentStamp,
            requestedFraction: requestedFraction,
            findOnLoad: findOnLoad,
            findOnLoadStamp: findOnLoadStamp,
            readAloudStamp: readAloudStamp,
            speakingSentence: speakingSentence,
            narratedFragment: overlayPlayer.activeFragment,
            onReadAloudUnits: { sentences, start in startPageReading(sentences: sentences, from: start) },
            onBookLink: { index, fragment in followBookLink(to: index, fragment: fragment) },
            initialScrollFraction: initialFraction,
            onProgress: { fraction in
                lastFraction = fraction
                model.saveReadingPosition(forFolder: book.id,
                                          chapter: subpath(of: currentContent),
                                          fraction: fraction)
            },
            onLoading: { path, loading in
                // Only the page that began it can end it: a page torn
                // down late never stops a newer one's spinner.
                if loading {
                    if model.epubLoadingPage != path { model.epubLoadingPage = path }
                } else if model.epubLoadingPage == path {
                    model.epubLoadingPage = nil
                }
            },
            onCitationAnchors: { anchors in
                model.openDocCitationAnchors = anchors
            },
            onFigureJump: { targetID in
                guard !targetID.isEmpty else { return }
                openWindow(value: FigureWindowValue(docID: book.id, paragraphID: targetID))
            },
            onFigureLink: { url in model.openFigureLink(url) },
            onCurrentHeading: { id in updateOutlineCurrent(id) },
            findText: findIsLive ? findText : "",
            findStamp: findStamp,
            findForward: findForward,
            headingStep: headingStep,
            headingStamp: headingStamp)
        // Arrow keys in Scrolling: ↓ and ↑ a screen on or back, → and ←
        // the next or previous level 1 or 2 heading (Frode, 22 Nov 2026). A local monitor, because the WebView holds
        // the keyboard focus.
        .onAppear {
            guard arrowMonitor == nil else { return }
            arrowMonitor = NSEvent.addLocalMonitorForEvents(
                matching: .keyDown
            ) { event in
                // Arrow keys always wear .function and .numericPad —
                // only the true modifiers may stand the monitor down.
                guard !model.isReaderMapShown,
                      event.modifierFlags
                    .intersection([.command, .option, .control, .shift]).isEmpty,
                      !(NSApp.keyWindow?.firstResponder is NSTextView),
                      EPUBReaderMode(rawValue: readerModeRaw) == .faithful
                else { return event }
                switch event.keyCode {
                case 123: headingStep = -1; headingStamp += 1; return nil  // ←
                case 124: headingStep = 1; headingStamp += 1; return nil   // →
                case 125: headingStep = 2; headingStamp += 1; return nil   // ↓
                case 126: headingStep = -2; headingStamp += 1; return nil  // ↑
                default: return event
                }
            }
        }
        .onDisappear {
            if let arrowMonitor { NSEvent.removeMonitor(arrowMonitor) }
            arrowMonitor = nil
        }
        // Author's margins beside the column: the Outline on whichever
        // side Settings ▸ Reading ▸ Margins puts it. Laid over the page
        // before the foot is inset, so a margin ends where the foot begins
        // and never covers it.
        .overlay { marginsLayer }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // The same foot the native styles carry — clicking Full Width
            // (or an Outline shape) leaves the faithful page. The
            // contents button opens the book's own TOC, with the
            // chapter stepper for plain chaptered books.
            ReadingFootBar(modes: availableModes,
                           title: book.title,
                           outlineAvailable: model.readingDoc(forBook: book) != nil,
                           showContents: $showsContents,
                           contents: { AnyView(faithfulContents) },
                           accessoryContent: { AnyView(faithfulTypeControls) },
                           leadingContent: { AnyView(faithfulPileControls) },
                           onMap: mapAction,
                           annotationAddress: annotationAddress,
                           onAnnotate: { showsDocumentAnnotation = true })
        }
        .sheet(isPresented: $showsDocumentAnnotation) {
            let address = annotationAddress
            DocumentAnnotationComposer(
                title: book.title,
                text: model.documentAnnotation(forAddress: address)?.body?.value ?? "") { text in
                model.setDocumentAnnotation(text, forAddress: address)
            } onLift: { draft in
                openWindow(value: LiftedAnnotation(address: address,
                                                   title: book.title,
                                                   draft: draft))
            }
        }
    }

    /// Where the foot's Annotate note lives: the book's address, or an
    /// article's own id when one is read alone.
    private var annotationAddress: String {
        book.article.map {
            BoundVolume.articleDocID(volume: bookAddress, article: $0.id)
        } ?? bookAddress
    }

    /// The faithful page's contents popover — the TOC, and for a plain
    /// chaptered book the chapter stepper — living in the foot bar now
    /// that the top strip is gone.
    private var faithfulContents: some View {
        VStack(spacing: 0) {
            // The printed edition's pages, when the book records them.
            if !pageTargets.isEmpty {
                HStack(spacing: 8) {
                    Text("Go to page").foregroundStyle(.secondary)
                    TextField(pageTargets.first.map { "\($0.label)\u{2013}\(pageTargets.last?.label ?? "")" } ?? "",
                              text: $pageField)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                        .onSubmit { goToPage(pageField) }
                    Button("Go") { goToPage(pageField) }
                        .disabled(pageField.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(10)
                Divider()
            }
            if chapters.count > 1 {
                HStack(spacing: 10) {
                    Button {
                        step(by: -1)
                    } label: {
                        Label("Previous Chapter", systemImage: "chevron.left")
                    }
                    .disabled(chapterIndex == 0)
                    .help("Previous chapter")
                    Text("\(chapterIndex + 1) / \(chapters.count)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Button {
                        step(by: 1)
                    } label: {
                        Label("Next Chapter", systemImage: "chevron.right")
                    }
                    .disabled(chapterIndex >= chapters.count - 1)
                    .help("Next chapter")
                }
                .labelStyle(.iconOnly)
                .padding(8)
                Divider()
            }
            ReaderContentsList(entries: tocEntries,
                               currentSubpath: subpath(of: currentContent)) { entry in
                showsContents = false
                open(entry)
            }
        }
        .onAppear {
            if tocEntries.isEmpty { Task { await loadContents() } }
        }
    }

    /// The ids of the book's headings, from the book's own document —
    /// how a comment anchored to a section's name is told from one
    /// anchored to a paragraph. Empty when the document cannot be read,
    /// in which case nothing changes and comments paint as before.
    private var headingIDs: Set<String> {
        guard let body = model.readingDoc(forBook: book)?.body else { return [] }
        return Set(body.filter { $0.effectiveHeading != nil }.map(\.id))
    }

    /// Comments that landed on a heading. A comment paints its words in
    /// the kind's ink, and a comment with no words left to mark paints
    /// its whole element — which on a heading turns the section's name
    /// yellow, reading as a marking OF the heading. A heading's words
    /// are the document's structure, not a passage to mark, so these
    /// stand as slips over the page instead (see `commentSlipsLayer`).
    private var headingComments: [WebAnnotation] {
        _ = model.annotationsStamp
        let headings = headingIDs
        guard !headings.isEmpty else { return [] }
        return model.annotations(forBook: book).filter { annotation in
            guard annotation.float == nil,
                  annotation.motivation == WebAnnotation.Motivation.commenting,
                  annotation.body?.value.isEmpty == false else { return false }
            return annotation.target.selectors.contains { selector in
                if case .fragment(let value, _) = selector { return headings.contains(value) }
                return false
            }
        }
    }

    /// The open book's sidecar annotations, flattened to what the page
    /// script paints: the stable fragment id, the exact words, the note.
    /// Comments on headings are left out — they float instead.
    private var paintedAnnotations: [PaintedAnnotation] {
        _ = model.annotationsStamp   // repaint when annotations change
        let floating = Set(headingComments.map(\.id))
        return model.annotations(forBook: book).filter {
            !floating.contains($0.id)
        }.map { annotation in
            var fragment: String?
            var exact = ""
            for selector in annotation.target.selectors {
                switch selector {
                case .fragment(let value, _): fragment = fragment ?? value
                case .quote(let words, _, _): if exact.isEmpty { exact = words }
                case .position, .progression: break
                }
            }
            let kind = ReaderAnnotationKind.kind(of: annotation)
            return PaintedAnnotation(
                id: annotation.id,
                fragment: fragment,
                exact: exact,
                note: annotation.body?.value,
                kind: annotation.motivation == WebAnnotation.Motivation.commenting
                    ? "comment" : "highlight",
                colorHex: AnnotationKindStyle.hex(of: kind ?? .highlight),
                strike: kind == .strikethrough)
        }
    }

    private func step(by delta: Int) {
        let next = chapterIndex + delta
        guard chapters.indices.contains(next) else { return }
        chapterIndex = next
        chapterJumpStamp += 1
        requestedFragment = nil
        initialFraction = nil
    }

    /// The contents and page list, read off the main thread — the page
    /// list's pass over every chapter held up each book's opening.
    private func loadContents() async {
        let spine = OrigamiEPUBImporter.BookSpine(
            chapters: chapters.map { subpath(of: $0) },
            nav: book.nav.map { subpath(of: $0) })
        let base = book.base
        let readingID = book.readingID
        let (toc, pages) = await Task.detached(priority: .userInitiated) {
            (OrigamiEPUBImporter.tocEntries(inUnpackedFolder: base, spine: spine),
             OrigamiEPUBImporter.pageList(inUnpackedFolder: base, spine: spine))
        }.value
        // Another book opened meanwhile: these contents are not its.
        guard readingID == book.readingID else { return }
        tocEntries = toc
        pageTargets = pages
    }

    private func open(_ entry: OrigamiEPUBImporter.TOCEntry) {
        if let index = chapters.firstIndex(where: { subpath(of: $0) == entry.subpath }) {
            chapterIndex = index
        }
        initialFraction = nil
        requestedFraction = nil
        requestedFragment = entry.fragment
        fragmentStamp += 1
    }

    /// A link inside the book, followed: the chapter it names (the page
    /// alone used to change, leaving the chapter counter and saved place
    /// behind), and where it left from kept for Back.
    private func followBookLink(to index: Int, fragment: String?) {
        linkHistory.append((chapterIndex, lastFraction))
        if linkHistory.count > 50 { linkHistory.removeFirst() }
        chapterIndex = max(0, min(index, chapters.count - 1))
        initialFraction = nil
        requestedFraction = fragment == nil ? 0 : nil
        requestedFragment = fragment
        fragmentStamp += 1
    }

    /// To a bookmarked place: its chapter, then its scroll position.
    private func goToBookmark(_ mark: AppModel.ReaderBookmark) {
        guard let index = chapters.firstIndex(where: { subpath(of: $0) == mark.chapter }) else { return }
        linkHistory.append((chapterIndex, lastFraction))
        chapterIndex = index
        initialFraction = nil
        requestedFragment = nil
        requestedFraction = mark.fraction
        fragmentStamp += 1
    }

    /// Back to where the last followed link was clicked. True when there
    /// was somewhere to go back to.
    @discardableResult
    private func goBackInBook() -> Bool {
        guard let last = linkHistory.popLast() else { return false }
        chapterIndex = last.chapter
        initialFraction = nil
        requestedFragment = nil
        requestedFraction = last.fraction
        fragmentStamp += 1
        return true
    }

    /// The chapter whose content document carries the element — how a quote
    /// link lands in the right chapter of a plain chaptered book.
    private func chapterIndex(containing fragment: String) -> Int? {
        chapters.firstIndex { url in
            guard let html = try? String(contentsOf: url, encoding: .utf8) else { return false }
            return html.contains("id=\"\(fragment)\"") || html.contains("data-id=\"\(fragment)\"")
        }
    }

    /// Builds the citation from the selection and the open book's stored
    /// metadata, then writes it to the clipboard as pure BibTeX — the
    /// same "Copy as Quote" that the document reader offers, reachable
    /// in the EPUB's own context menu. The address is the book's Origami
    /// id; paragraph-scoped fragments are a later step.
    /// The Scroll reader's selection, for the selection dot: a scroll
    /// moves the dot of the same words; new words are a new selection.
    private func reportSelection(_ selection: ReaderSelection?, at point: CGPoint?) {
        guard SelectionContextStyle.showsDot, let selection, let point else {
            if model.selectionContext?.sourceID == "scroll" { model.selectionContext = nil }
            return
        }
        if model.selectionContext?.sourceID == "scroll",
           model.selectionContext?.text == selection.text {
            model.selectionContext?.point = point
            return
        }
        let record = model.epubRecords.first { $0.folder == book.id }
        model.selectionContext = SelectionContext(
            text: selection.text,
            doc: model.readingDoc(forBook: book),
            bookAddress: record?.id ?? book.id,
            sourceID: "scroll",
            point: point,
            annotate: { kind in model.addTag(kind, on: selection) },
            comment: { note in model.addComment(note, on: selection) },
            copyCitation: { copyAsQuote(selection.text, page: selection.page, fragment: selection.fragment) })
    }

    private func copyAsQuote(_ text: String, page: String? = nil, fragment: String? = nil) {
        guard !text.isEmpty else { return }
        let record = model.epubRecords.first { $0.folder == book.id }
        let address = record?.id ?? book.id
        // The paragraph the words begin in rides along: the citation's
        // link, vm-id and pages open the passage, not the book's top
        // (3 Dec 2026).
        let fragment = fragment.flatMap { $0.isEmpty ? nil : $0 }
        let authors = citedAuthors(fragment: fragment, quote: text)
        let citation = OrigamiCitation(
            to: address,
            fragment: fragment,
            rel: "cites",
            quotedText: text,
            author: authors?.joined(separator: ", ") ?? record?.author ?? "",
            year: record?.dateISO.map { String($0.prefix(4)) } ?? "",
            bibtex: OrigamiReading.bibTeXEntry(
                title: record?.title ?? book.title,
                author: authors?.joined(separator: " and ") ?? record?.author ?? "",
                year: record?.dateISO.map { String($0.prefix(4)) },
                publication: record?.publication,
                quote: text,
                annotation: model.documentAnnotation(forAddress: address)?.body?.value,
                address: address + (fragment.map { "#" + $0 } ?? ""),
                sourceFile: record?.originalFilename,
                doi: record?.doi,
                renditions: [("epub", address)],
                printPage: page ?? pageBeforeThisChapter),
            documentTitle: record?.title ?? book.title,
            documentFilename: record?.originalFilename,
            page: page ?? pageBeforeThisChapter)
        CitationClipboard.write(citation)
        model.showNote("Copied citation to clipboard")
    }

    /// The authors of the article the words stand in (3 Dec 2026, Frode):
    /// an article read alone, its own; else the byline under the nearest
    /// heading above them. Nil leaves the book's authors.
    private func citedAuthors(fragment: String?, quote: String?) -> [String]? {
        if let article = book.article, !article.authors.isEmpty { return article.authors }
        guard let body = model.readingDoc(forBook: book)?.body,
              let paragraph = OrigamiCitation.landingParagraphID(fragment: fragment, quote: quote, in: body)
        else { return nil }
        return BoundVolume.articleAuthors(atParagraph: paragraph, in: body)
    }

    /// When the words stand before any page break in their chapter, the
    /// page they are on is the last one the earlier chapters began.
    private var pageBeforeThisChapter: String? {
        let earlier = Set(chapters.prefix(chapterIndex).map { subpath(of: $0) })
        return pageTargets.last { earlier.contains($0.subpath) }?.label
    }

    /// Go to a print page by its label, as the book prints it.
    private func goToPage(_ label: String) {
        let wanted = label.trimmingCharacters(in: .whitespaces)
        guard let page = pageTargets.first(where: {
            $0.label.compare(wanted, options: [.caseInsensitive]) == .orderedSame
        }) else {
            model.showNote("This book has no page \u{201C}\(wanted)\u{201D}")
            return
        }
        guard let index = chapters.firstIndex(where: { subpath(of: $0) == page.subpath }) else { return }
        linkHistory.append((chapterIndex, lastFraction))
        chapterIndex = index
        initialFraction = nil
        requestedFraction = page.fragment == nil ? 0 : nil
        requestedFragment = page.fragment
        fragmentStamp += 1
        showsContents = false
    }

    /// Copy, from a comment slip: a citation to this book carrying the
    /// reader's note in its Annotation field, and the commented words as
    /// the quote when the comment stands on any. The same clipboard the
    /// native readings write, so it pastes into Author the same way.
    private func copyCommentCitation(_ annotation: WebAnnotation, note: String) {
        let record = model.epubRecords.first { $0.folder == book.id }
        let address = record?.id ?? book.id
        let quote = annotation.quotedText
        // The commented paragraph, so the citation opens there (3 Dec 2026).
        let fragment = annotation.fragmentID
        let authors = citedAuthors(fragment: fragment, quote: quote)
        let citation = OrigamiCitation(
            to: address,
            fragment: fragment,
            rel: "cites",
            quotedText: quote ?? "",
            author: authors?.joined(separator: ", ") ?? record?.author ?? "",
            year: record?.dateISO.map { String($0.prefix(4)) } ?? "",
            bibtex: OrigamiReading.bibTeXEntry(
                title: record?.title ?? book.title,
                author: authors?.joined(separator: " and ") ?? record?.author ?? "",
                year: record?.dateISO.map { String($0.prefix(4)) },
                publication: record?.publication,
                quote: quote,
                annotation: note,
                address: address + (fragment.map { "#" + $0 } ?? ""),
                sourceFile: record?.originalFilename,
                doi: record?.doi,
                renditions: [("epub", address)]),
            documentTitle: record?.title ?? book.title,
            documentFilename: record?.originalFilename)
        CitationClipboard.write(citation)
        model.showNote("Copied citation to clipboard")
    }
}

/// Renders an EPUB's own `paper.html` + `style.css` in a `WKWebView` —
/// headings, sub-headings, images, tables, lists, and formatting exactly as
/// authored. The Visual-Meta appendix starts hidden, with a centered
/// "Metadata" button injected inline in the page to reveal it.
struct EPUBReaderView: NSViewRepresentable {
    let book: OpenEPUB
    /// The reader styling (link colour, fonts, theme colours) as one CSS
    /// string, injected over the EPUB's own stylesheet.
    var css: String = ""
    /// The content document to render — the current chapter. Defaults to
    /// the book's first spine document.
    var content: URL? = nil
    /// Where the current chapter sits in the spine, for the in-page
    /// Previous/Next buttons a chaptered book gets at the page's end.
    var chapterIndex: Int = 0
    var chapterCount: Int = 1
    /// The whole book as one scroll (Frode, 22 Nov 2026): the first
    /// chapter's page is loaded and every later chapter spliced in after
    /// it, each a `section#origami-chapter-N`. `chapterIndex` is then the
    /// chapter in view — reported as the page scrolls, and a change from
    /// outside scrolls to it rather than loading another page.
    var continuous = false
    /// The chapter at the top of the window changed (continuous only).
    var onChapterInView: (Int) -> Void = { _ in }
    /// Bumped when a chapter is asked for with no place in it: the one
    /// scroll goes to that chapter's top.
    var chapterJumpStamp: Int = 0
    /// Fixed layout and page direction, as the package declares them.
    var rendition = OrigamiEPUBImporter.Rendition()
    /// The reader stepped chapters from within the page (±1).
    var onChapterStep: (Int) -> Void = { _ in }
    /// The book's annotations, painted over the words with the CSS Custom
    /// Highlight API — the page's DOM is never modified.
    var annotations: [PaintedAnnotation] = []
    /// The book's durable quote links: linking element, quoted words, and
    /// the origamitext:// link to the target passage.
    var quoteLinks: [[String: String]] = []
    /// How many places in the library cite each passage, by bare id.
    var citedHereCounts: [String: Int] = [:]
    /// A cited-here mark was clicked, with its passage's id.
    var onCitedHere: (String) -> Void = { _ in }
    /// Bumped when annotations change, so the painting re-runs.
    var annotationsStamp: Int = 0
    /// "Highlight" was chosen from the context menu, on this selection.
    var onHighlight: (ReaderSelection) -> Void = { _ in }
    /// An Annotate kind was chosen from the context menu, on this selection.
    var onAnnotate: (ReaderAnnotationKind, ReaderSelection) -> Void = { _, _ in }
    /// "Add Comment…" was chosen from the context menu, on this selection.
    var onAddComment: (ReaderSelection) -> Void = { _ in }
    /// The reader asked to remove an annotation (from its click-popover).
    var onRemoveAnnotation: (String) -> Void = { _ in }
    /// A trackpad pinch in — the contents open, as a phone pinch folds
    /// the reading into its outline. A pinch out closes them again.
    var onPinchIn: () -> Void = {}
    var onPinchOut: () -> Void = {}
    /// A semantic element was clicked (Step 0 bridge).
    var onActivate: (EPUBElementRef) -> Void = { _ in }
    /// The reader's text selection changed (empty string when cleared).
    var onSelect: (String) -> Void = { _ in }
    /// The selection and where it ends, in SwiftUI global coordinates —
    /// the selection dot's report; nil, nil when the selection clears.
    var onSelectionAt: (ReaderSelection?, CGPoint?) -> Void = { _, _ in }
    /// "Copy as Quote" was chosen from the page's context menu, carrying the
    /// selected text. The screen builds the citation from the book's metadata.
    /// The words, their print page, and the id of the paragraph they
    /// begin in (3 Dec 2026).
    var onCopyQuote: (String, String?, String?) -> Void = { _, _, _ in }
    /// "Copy to Cite" with nothing selected: a citation to the whole book,
    /// as the list's own command makes.
    var onCopyBookCitation: () -> Void = {}
    /// "Copy Link to Paragraph", carrying the stable id under the click.
    var onCopyParagraphLink: (String) -> Void = { _ in }
    /// "Show Author's Map": the book's authored layout (§10.3).
    var onShowAuthoredMap: () -> Void = {}
    /// "Book Information…": details and accessibility.
    var onShowBookInfo: () -> Void = {}
    /// "Equations…": the book's equation index (§7.7.1).
    var onShowEquations: () -> Void = {}
    /// Resolves selected text to the open book's glossary entry (name and
    /// description), for the context menu's "Show Definition".
    var glossaryDefinition: (String) -> (name: String, description: String)? = { _ in nil }
    /// Resolves a glossary link's target to its entry.
    var glossaryTargetDefinition: (String) -> (name: String, description: String)? = { _ in nil }
    /// A cross-document quote link was clicked — its target address and the
    /// paragraph fragment, if any. The "live" half of a quote link.
    /// The link's ?q= quote rides along, to land on the words when the
    /// paragraph's id is gone (3 Dec 2026).
    var onFollowLink: (_ address: String, _ fragment: String?, _ quote: String?) -> Void = { _, _, _ in }
    /// An address the app may open itself — a book behind a link, a DOI,
    /// a capsule page, a Seed document. Answers true when it took the
    /// link, false when it belongs to the browser (see AppModel.claimLink).
    var onExternalLink: (URL) -> Bool = { _ in false }
    /// Resolves a quote link to its source passage for inline transclusion.
    var resolveTransclusion: (_ address: String, _ fragment: String?) -> String? = { _, _ in nil }
    /// Resolves an endnote dagger's id to the note's words — Author's
    /// inline notes as stretchtext, unfolding in place.
    var resolveEndnote: (String) -> String? = { _ in nil }
    /// A citation was clicked: its key (`data-citation-id`) and the
    /// full-resolution reference (`data-origami-ref`, empty when the
    /// citation is external). The screen answers with the citation card.
    var onCitation: (_ key: String, _ ref: String) -> Void = { _, _ in }
    /// How many numbered references the import read from a plain book's
    /// own References list (refN) — the page lets a click on "[N]" open
    /// its card when N is among them. 0 for every other book.
    var numberedReferences: Int = 0
    /// A paragraph to scroll to and flash once this book finishes loading —
    /// set when the reader was opened by following a quote link.
    var initialFragment: String? = nil
    /// The quoted words the link carried — what the page lands on when
    /// `initialFragment` finds no element, or there is none (3 Dec 2026).
    var initialQuote: String? = nil
    /// A fragment to scroll to on demand (a table-of-contents jump); the
    /// stamp distinguishes repeated jumps to the same fragment.
    var requestedFragment: String? = nil
    var fragmentStamp: Int = 0
    /// A scroll fraction to go to with the stamp (Back), when no fragment.
    var requestedFraction: Double? = nil
    /// Words to find once the next chapter has loaded (whole-book search).
    var findOnLoad: String? = nil
    var findOnLoadStamp = 0
    /// Bumped to ask the page for its sentences to read aloud.
    var readAloudStamp = 0
    /// The sentence being read aloud, highlighted on the page.
    var speakingSentence: Int? = nil
    /// The element the book's narration is reading, marked on the page.
    var narratedFragment: String? = nil
    /// The page's sentences and the one to start from.
    var onReadAloudUnits: ([String], Int) -> Void = { _, _ in }
    /// A link to one of the book's own chapters (or a place on this page)
    /// was clicked: its chapter index and fragment.
    var onBookLink: (Int, String?) -> Void = { _, _ in }
    /// The scroll fraction to restore once the first page finishes loading —
    /// reopening where the reader left off.
    var initialScrollFraction: Double? = nil
    /// The page's scroll position changed (throttled), as a 0–1 fraction —
    /// the reading-position memory's feed. Continuous, the fraction is of
    /// the chapter in view, reported to `onChapterInView` first.
    var onProgress: (Double) -> Void = { _ in }
    /// A page (by its file path) began loading (true) or finished, or
    /// failed (false) — the document area's spinner follows it.
    var onLoading: (String, Bool) -> Void = { _, _ in }
    /// The inline citation anchors found on the current page changed —
    /// called after load and after each scroll. The visionOS hallway reads
    /// this to draw lines from `[N]` markers to their hallway cards.
    var onCitationAnchors: ([InlineCitationAnchor]) -> Void = { _ in }
    /// A jump link to a figure was clicked — the target's stable id;
    /// the reader shows the image in place, as a citation shows its card.
    var onFigureJump: (String) -> Void = { _ in }
    /// A figure made from a view was clicked (or chosen from its menu):
    /// its link, to open outside the app.
    var onFigureLink: (URL) -> Void = { _ in }
    /// The heading at the top of the page changed (its element id, or
    /// "" above the first) — what the Outline margin bolds.
    var onCurrentHeading: (String) -> Void = { _ in }
    /// Find in the page: each stamp steps to the next (or previous)
    /// match of the text, WebKit's own find doing the walking. An
    /// empty text clears the search.
    var findText: String = ""
    var findStamp: Int = 0
    var findForward: Bool = true
    /// Arrow-key steps: ±1 scrolls to the next or previous level 1 or 2
    /// heading, ±2 a screen on or back; the stamp distinguishes
    /// repeated steps.
    var headingStep: Int = 0
    var headingStamp: Int = 0

    /// The message channel name the injected bridge posts to.
    private static let bridgeName = "origami"

    /// One arrow-key step: ±2 a screen on or back (a line kept, as Page
    /// Down does); ±1 through the page's top-level headings — level 1,
    /// or the shallowest level present — down to the first below the
    /// fold, up to the last one above it, or the page top when no
    /// heading stands higher.
    private static func headingStepScript(direction: Int) -> String {
        """
        (function(dir){
          if (Math.abs(dir) > 1) {
            // A screen on, landing on a whole line (Frode, 22 Nov 2026):
            // the line the window's foot cut off — or the next one —
            // comes up at the top, with a little room above it, never so
            // much that the line before it shows. Back, a screen up, the
            // same: whatever line then stands at the top, whole.
            const screen = Math.max(window.innerHeight - 40, 40);
            const y = dir > 0 ? window.innerHeight - 1 : -screen;
            // The lines (and pictures) near y, in the window's terms. Any
            // element wholly outside the band is skipped with all it holds.
            const lo = y - window.innerHeight, hi = y + window.innerHeight;
            const boxes = [];
            const walker = document.createTreeWalker(document.body,
              NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {acceptNode: function(n){
                if (n.nodeType === 1) {
                  const r = n.getBoundingClientRect();
                  if (r.height > 0 && (r.bottom < lo || r.top > hi)) return NodeFilter.FILTER_REJECT;
                  if (/^(IMG|SVG|svg|VIDEO|CANVAS|HR)$/.test(n.tagName)) {
                    if (r.height > 0) boxes.push({top: r.top, bottom: r.bottom});
                    return NodeFilter.FILTER_REJECT;
                  }
                  return NodeFilter.FILTER_SKIP;
                }
                return n.nodeValue.trim() ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;
              }});
            let node;
            while ((node = walker.nextNode())) {
              const range = document.createRange();
              range.selectNodeContents(node);
              for (const r of range.getClientRects()) {
                if (r.height > 0 && r.bottom >= lo && r.top <= hi) boxes.push({top: r.top, bottom: r.bottom});
              }
            }
            // The first line not wholly above y.
            let line = null;
            for (const b of boxes) {
              if (b.bottom > y + 1 && (!line || b.top < line.top)) line = b;
            }
            // Something taller than the window (a big figure) at the top,
            // or nothing found: a plain screen.
            if (!line || (dir > 0 && line.top < 40)) {
              window.scrollBy({top: dir > 0 ? screen : -screen, behavior: 'smooth'});
              return;
            }
            // The room above: about half a line, but always short of the
            // line before it, so not a sliver of that line shows.
            let prevBottom = -Infinity;
            for (const b of boxes) {
              if (b.bottom <= line.top + 0.5 && b.bottom > prevBottom) prevBottom = b.bottom;
            }
            const lineHeight = Math.max(line.bottom - line.top, 8);
            let room = Math.round(lineHeight * 0.5);
            if (prevBottom > -Infinity) room = Math.max(0, Math.min(room, line.top - prevBottom - 2));
            window.scrollBy({top: line.top - room, behavior: 'smooth'});
            return;
          }
          // Headings in a linear="no" page standing after the book (its
          // cover) are no stops, and set no levels.
          let hs = Array.from(document.querySelectorAll('h1,h2,h3,h4,h5,h6'))
            .filter(h => h.offsetParent !== null && !h.closest('[data-origami-aside]'));
          // The paper's own title: a first heading with no text above it
          // is where the reading already begins — never a stop. The top
          // of the page (the plain scroll-up end) stands in for it.
          if (hs.length) {
            const range = document.createRange();
            range.setStart(document.body, 0);
            range.setEndBefore(hs[0]);
            if (!range.toString().trim().length) { hs = hs.slice(1); }
          }
          if (!hs.length) return;
          // Stops at the top two levels present (Frode, 22 Nov 2026: "try
          // next jump to level 2 heading") — each article's title and its
          // sections, deeper headings passed over.
          const level = h => Number(h.tagName.substring(1));
          const levels = Array.from(new Set(hs.map(level))).sort((a, b) => a - b);
          const deepest = levels[Math.min(1, levels.length - 1)];
          hs = hs.filter(h => level(h) <= deepest);
          const top = h => h.getBoundingClientRect().top + window.scrollY;
          // Counted from the heading last stepped to, while the page is
          // still gliding there (or could not bring it to the top, near
          // the book's end) — else a press mid-glide, or at the foot,
          // picked that same heading again and the step seemed to stall.
          let y = window.scrollY;
          const last = window.origamiHeadingStepLast;
          if (last && last.el.isConnected && hs.includes(last.el)
              && (Date.now() - last.time < 1500 || Math.abs(window.scrollY - last.landing) < 4)) {
            y = top(last.el);
          }
          let target = null;
          if (dir > 0) {
            target = hs.find(h => top(h) > y + 8);
          } else {
            const before = hs.filter(h => top(h) < y - 8);
            target = before[before.length - 1];
          }
          if (target) {
            const most = document.documentElement.scrollHeight - window.innerHeight;
            window.origamiHeadingStepLast = {el: target, time: Date.now(),
                                             landing: Math.min(Math.max(top(target), 0), most)};
            target.scrollIntoView({behavior: 'smooth', block: 'start'});
          } else if (dir < 0) {
            window.origamiHeadingStepLast = null;
            window.scrollTo({top: 0, behavior: 'smooth'});
          }
        })(\(direction));
        """
    }

    /// Installs the document scripts: theme + appendix-hide before paint,
    /// then the metadata toggle button, the stretchtext toggler (before the
    /// bridge, so a marker click never doubles as a Step 0 activation), the
    /// Step 0 semantic bridge, and the quote-link enhancer.
    private static func installUserScripts(into controller: WKUserContentController, themeCSS: String,
                                           noteFolds: Bool, fixedLayout: Bool = false,
                                           bookFolder: URL? = nil, splice: String? = nil) {
        // The rest of the book spliced in before anything else reads the
        // page — the theme's last word, the annotations, citations, notes
        // and Read Aloud then all see one document.
        if let splice {
            controller.addUserScript(WKUserScript(source: splice,
                                                  injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        if fixedLayout {
            controller.addUserScript(WKUserScript(source: fixedLayoutScript,
                                                  injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        controller.addUserScript(WKUserScript(source: themeScript(css: themeCSS),
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // And again once the document is parsed. At document start there
        // is no <head> yet, so the theme's style can only be appended to
        // <html> — which puts it BEFORE the book's own stylesheet in
        // document order, and a book that paints its own body (Author's
        // `origami.css` carries a prefers-color-scheme rule) then wins on
        // equal specificity and the reading ignores the chosen theme. The
        // second run moves the very same element to the end of <head>,
        // where the theme belongs: last word, always.
        controller.addUserScript(WKUserScript(source: themeScript(css: themeCSS),
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: hideScript,
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: Self.toggleButtonScript(
                                                records: bookFolder.map(Self.metadataRecords(in:)) ?? []),
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: glossaryScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // Open Dataset under each dataset's preview (4 Dec 2026).
        controller.addUserScript(WKUserScript(source: DatasetWindows.readerScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // The endnote daggers' listener must register before the
        // stretchtext script's in-page-link handler, so a dagger click
        // unfolds its note instead of jumping (or navigating away to
        // the backmatter chapter).
        controller.addUserScript(WKUserScript(source: endnoteScript(foldMarks: noteFolds),
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: stretchtextScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // Citations answer with their card, as in Knowledge Space — the
        // listener registers before the bridge's, so a click never
        // doubles as a Step 0 activation or a jump to the References.
        // A figure's own link registers first: it opens its view.
        controller.addUserScript(WKUserScript(source: currentHeadingScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: figureLinkScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // Every 3D model live over its picture (4 Dec 2026).
        controller.addUserScript(WKUserScript(source: modelPlacesScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: citationScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: citationAnchorScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: figureJumpScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // The annotation script's click listener must register before the
        // bridge's, so a click on a highlight opens its popover instead of
        // doubling as a Step 0 activation.
        controller.addUserScript(WKUserScript(source: annotationScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: bridgeScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: quoteLinkScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: progressScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: readAloudScript,
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // After the theme's style stands: a book's own paper and ink —
        // white grounds, black type, unreadable greys — give way to the
        // theme's. Never on a designed fixed-layout page.
        if !fixedLayout {
            controller.addUserScript(WKUserScript(source: greyContrastScript,
                                                  injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
    }

    /// Read aloud on the page: its readable blocks split into sentences
    /// (the browser's own sentence segmenter), starting at the selection or
    /// the first sentence in view; and the spoken one marked with the CSS
    /// Highlight API and kept in view.
    private static let readAloudScript = """
    (function(){
      var units = [];
      window.origamiReadAloudUnits = function(){
        units = [];
        var blocks = document.body ? document.body.querySelectorAll('h1,h2,h3,h4,h5,h6,p,li,blockquote,dd,dt,figcaption,td,th') : [];
        var segmenter = (typeof Intl !== 'undefined' && Intl.Segmenter)
          ? new Intl.Segmenter(document.documentElement.lang || undefined, {granularity: 'sentence'}) : null;
        var sel = window.getSelection ? window.getSelection() : null;
        var anchor = sel && !sel.isCollapsed ? sel.anchorNode : null;
        var start = -1;
        Array.prototype.forEach.call(blocks, function(block){
          // A block inside another counted block is read with it.
          if (block.parentElement && block.parentElement.closest('p,li,blockquote,dd,td,th')) return;
          if (block.offsetParent === null && getComputedStyle(block).position !== 'fixed') return;
          var text = block.textContent || '';
          if (!text.trim()) return;
          var pieces = segmenter ? Array.from(segmenter.segment(text), function(s){ return {text: s.segment, index: s.index}; })
                                 : [{text: text, index: 0}];
          pieces.forEach(function(piece){
            if (!piece.text.trim()) return;
            units.push({block: block, start: piece.index, end: piece.index + piece.text.length, text: piece.text.trim()});
            if (start < 0) {
              if (anchor && block.contains(anchor)) start = units.length - 1;
              else if (!anchor && block.getBoundingClientRect().bottom > 0) start = units.length - 1;
            }
          });
        });
        return {sentences: units.map(function(u){ return u.text; }), start: Math.max(0, start)};
      };
      // The narrated element (media overlays), marked whole and kept in view.
      window.origamiOverlayMark = function(id){
        if (typeof Highlight === 'undefined' || !CSS.highlights) return;
        CSS.highlights.delete('origami-speaking');
        var el = id ? document.getElementById(id) : null;
        if (!el) return;
        var style = document.getElementById('origami-speaking-style');
        if (!style) {
          style = document.createElement('style');
          style.id = 'origami-speaking-style';
          style.textContent = '::highlight(origami-speaking){background-color:rgba(255,196,0,0.35);}';
          (document.head || document.documentElement).appendChild(style);
        }
        var range = document.createRange();
        range.selectNodeContents(el);
        CSS.highlights.set('origami-speaking', new Highlight(range));
        var rect = el.getBoundingClientRect();
        if (rect.top < 60 || rect.bottom > window.innerHeight - 60) {
          window.scrollBy({top: rect.top - window.innerHeight / 3, behavior: 'smooth'});
        }
      };
      window.origamiReadAloudMark = function(index){
        if (typeof Highlight === 'undefined' || !CSS.highlights) return;
        CSS.highlights.delete('origami-speaking');
        var unit = units[index];
        if (!unit) return;
        var style = document.getElementById('origami-speaking-style');
        if (!style) {
          style = document.createElement('style');
          style.id = 'origami-speaking-style';
          style.textContent = '::highlight(origami-speaking){background-color:rgba(255,196,0,0.35);}';
          (document.head || document.documentElement).appendChild(style);
        }
        var walker = document.createTreeWalker(unit.block, NodeFilter.SHOW_TEXT);
        var node, offset = 0, range = document.createRange(), begun = false;
        while ((node = walker.nextNode())) {
          var length = node.nodeValue.length;
          if (!begun && offset + length > unit.start) { range.setStart(node, unit.start - offset); begun = true; }
          if (begun && offset + length >= unit.end) { range.setEnd(node, unit.end - offset); break; }
          offset += length;
        }
        if (!begun) return;
        CSS.highlights.set('origami-speaking', new Highlight(range));
        var rect = range.getBoundingClientRect();
        if (rect.top < 60 || rect.bottom > window.innerHeight - 60) {
          window.scrollBy({top: rect.top - window.innerHeight / 3, behavior: 'smooth'});
        }
      };
    })();
    """

    /// A fixed-layout page scaled whole into the window, centred, at the
    /// size its viewport declares (`<meta name="viewport" content="width=…,
    /// height=…">`) — re-fitted when the window changes. Pages without a
    /// declared size are left alone.
    private static let fixedLayoutScript = """
    (function(){
      var meta = document.querySelector('meta[name="viewport"]');
      var content = meta ? (meta.getAttribute('content') || '') : '';
      var mw = /width\\s*=\\s*([0-9.]+)/.exec(content);
      var mh = /height\\s*=\\s*([0-9.]+)/.exec(content);
      if (!mw || !mh) return;
      var w = parseFloat(mw[1]), h = parseFloat(mh[1]);
      if (!(w > 0 && h > 0)) return;
      var root = document.documentElement;
      function fit(){
        var s = Math.min(window.innerWidth / w, window.innerHeight / h);
        root.style.width = w + 'px';
        root.style.height = h + 'px';
        root.style.overflow = 'hidden';
        root.style.transformOrigin = '0 0';
        root.style.transform = 'translate(' + Math.max(0, (window.innerWidth - w * s) / 2) + 'px,'
          + Math.max(0, (window.innerHeight - h * s) / 2) + 'px) scale(' + s + ')';
        if (document.body) document.body.style.margin = '0';
      }
      fit();
      window.addEventListener('resize', fit);
    })();
    """

    func makeNSView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        let noteFolds = ReaderNoteStyle.current == .fold
        context.coordinator.splice = continuous ? Self.spliceScript(chapters: book.chapters, base: book.base) : nil
        context.coordinator.splicedBookID = continuous ? book.id : nil
        Self.installUserScripts(into: controller, themeCSS: css, noteFolds: noteFolds,
                                    fixedLayout: rendition.fixedLayout, bookFolder: book.base,
                                    splice: context.coordinator.splice)
        controller.addUserScript(Self.numberedReferencesScript(numberedReferences))
        context.coordinator.numberedReferences = numberedReferences
        controller.add(context.coordinator, name: Self.bridgeName)
        context.coordinator.themeCSS = css
        context.coordinator.noteFolds = noteFolds

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        // A video played in the page (3 Dec 2026): it starts on the click
        // that asked for it, and may go full screen.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        let webView = ReaderWebView(frame: .zero, configuration: configuration)
        // Prevent the native WKWebView layer from flashing white during
        // full-screen transitions. The page CSS controls the visible
        // background; making the view transparent lets the SwiftUI themed
        // background show through during any repaint gap.
        webView.setValue(false, forKey: "drawsBackground")
        webView.underPageBackgroundColor = .clear
        webView.allowsBackForwardNavigationGestures = false
        webView.navigationDelegate = context.coordinator
        // The subclass owns the page's context menu; it calls back through
        // the coordinator so the latest closure (and book) is always used.
        webView.onCopyQuote = { [weak coordinator = context.coordinator, weak webView] text in
            coordinator?.onCopyQuote(text, webView?.quotePage, webView?.quoteFragment)
        }
        webView.onCopyBookCitation = { [weak coordinator = context.coordinator] in
            coordinator?.onCopyBookCitation()
        }
        webView.onCopyParagraphLink = { [weak coordinator = context.coordinator] fragment in
            coordinator?.onCopyParagraphLink(fragment)
        }
        webView.onShowAuthoredMap = { [weak coordinator = context.coordinator] in
            coordinator?.onShowAuthoredMap()
        }
        webView.onShowBookInfo = { [weak coordinator = context.coordinator] in
            coordinator?.onShowBookInfo()
        }
        webView.onShowEquations = { [weak coordinator = context.coordinator] in
            coordinator?.onShowEquations()
        }
        webView.resolveDefinition = { [weak coordinator = context.coordinator] text in
            coordinator?.glossaryDefinition(text)
        }
        webView.resolveGlossaryTarget = { [weak coordinator = context.coordinator] target in
            coordinator?.glossaryTargetDefinition(target)
        }
        webView.onHighlight = { [weak coordinator = context.coordinator] selection in
            coordinator?.onHighlight(selection)
        }
        webView.onAnnotate = { [weak coordinator = context.coordinator] kind, selection in
            coordinator?.onAnnotate(kind, selection)
        }
        webView.onAddComment = { [weak coordinator = context.coordinator] selection in
            coordinator?.onAddComment(selection)
        }
        webView.onRemoveAnnotation = { [weak coordinator = context.coordinator] id in
            coordinator?.onRemoveAnnotation(id)
        }
        webView.onOpenFigureLink = { [weak coordinator = context.coordinator] url in
            coordinator?.onFigureLink(url)
        }
        webView.onShowFigure = { [weak coordinator = context.coordinator] id in
            coordinator?.onFigureJump(id)
        }
        webView.onShowFigureReference = { [weak coordinator = context.coordinator] key in
            coordinator?.onCitation(key, "")
        }
        webView.onPinchEnded = { [weak coordinator = context.coordinator] total in
            if total < -0.15 { coordinator?.onPinchIn() }
            else if total > 0.15 { coordinator?.onPinchOut() }
        }
        context.coordinator.webView = webView
        // Known before the first page loads: the book's folder and its
        // scripted pages.
        context.coordinator.bookBasePath = book.base.standardizedFileURL.path
        context.coordinator.scriptedPaths = Set(rendition.scriptedDocuments.map {
            book.base.appendingPathComponent($0).standardizedFileURL.path
        })
        context.coordinator.pendingFragment = initialFragment
        context.coordinator.pendingQuote = initialQuote
        context.coordinator.pendingScrollFraction = initialScrollFraction
        if initialScrollFraction != nil { context.coordinator.restoredBookID = book.id }
        context.coordinator.handledFragmentStamp = fragmentStamp
        context.coordinator.handledHeadingStamp = headingStamp
        context.coordinator.handledChapterJumpStamp = chapterJumpStamp
        load(into: webView, context: context)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onActivate = onActivate
        coordinator.onSelect = onSelect
        coordinator.onSelectionAt = onSelectionAt
        coordinator.onCopyQuote = onCopyQuote
        coordinator.onCopyBookCitation = onCopyBookCitation
        coordinator.onCopyParagraphLink = onCopyParagraphLink
        coordinator.onShowAuthoredMap = onShowAuthoredMap
        coordinator.onShowBookInfo = onShowBookInfo
        coordinator.onShowEquations = onShowEquations
        coordinator.glossaryDefinition = glossaryDefinition
        coordinator.glossaryTargetDefinition = glossaryTargetDefinition
        coordinator.onFollowLink = onFollowLink
        coordinator.onExternalLink = onExternalLink
        coordinator.resolveTransclusion = resolveTransclusion
        coordinator.resolveEndnote = resolveEndnote
        coordinator.onCitation = onCitation
        coordinator.onHighlight = onHighlight
        coordinator.onAnnotate = onAnnotate
        coordinator.onAddComment = onAddComment
        coordinator.onRemoveAnnotation = onRemoveAnnotation
        coordinator.onPinchIn = onPinchIn
        coordinator.onPinchOut = onPinchOut
        coordinator.onChapterStep = onChapterStep
        coordinator.onProgress = onProgress
        coordinator.onLoading = onLoading
        coordinator.onBookLink = onBookLink
        coordinator.chapterPaths = (book.chapters.isEmpty ? [book.content] : book.chapters)
            .map { $0.standardizedFileURL.path }
        coordinator.bookBasePath = book.base.standardizedFileURL.path
        coordinator.scriptedPaths = Set(rendition.scriptedDocuments.map {
            book.base.appendingPathComponent($0).standardizedFileURL.path
        })
        coordinator.onCitationAnchors = onCitationAnchors
        coordinator.onFigureJump = onFigureJump
        coordinator.onFigureLink = onFigureLink
        coordinator.onCurrentHeading = onCurrentHeading
        coordinator.annotations = annotations
        coordinator.quoteLinks = quoteLinks
        coordinator.citedHereCounts = citedHereCounts
        coordinator.onCitedHere = onCitedHere
        coordinator.chapterIndex = chapterIndex
        coordinator.chapterCount = chapterCount
        coordinator.onChapterInView = onChapterInView
        coordinator.rightToLeft = rendition.rightToLeft
        // The paragraphs carrying comments, by their stable ids — the
        // bare ctrl-click's Remove Comment resolves against this.
        if let readerView = webView as? ReaderWebView {
            readerView.commentsByFragment = Dictionary(
                grouping: annotations.filter {
                    $0.kind == "comment" && $0.fragment?.isEmpty == false
                }, by: { $0.fragment ?? "" }
            ).mapValues { $0.map(\.id) }
        }
        coordinator.onReadAloudUnits = onReadAloudUnits
        if readAloudStamp != coordinator.handledReadAloudStamp {
            coordinator.handledReadAloudStamp = readAloudStamp
            webView.evaluateJavaScript("window.origamiReadAloudUnits ? JSON.stringify(window.origamiReadAloudUnits()) : ''") { [weak coordinator] result, _ in
                guard let json = result as? String, let data = json.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let sentences = object["sentences"] as? [String], !sentences.isEmpty
                else { return }
                coordinator?.onReadAloudUnits(sentences, (object["start"] as? NSNumber)?.intValue ?? 0)
            }
        }
        if narratedFragment != coordinator.markedNarration {
            coordinator.markedNarration = narratedFragment
            webView.evaluateJavaScript("if (window.origamiOverlayMark) window.origamiOverlayMark(\(Self.Coordinator.jsStringLiteral(narratedFragment ?? "")));")
        }
        if speakingSentence != coordinator.markedSentence {
            coordinator.markedSentence = speakingSentence
            webView.evaluateJavaScript("if (window.origamiReadAloudMark) window.origamiReadAloudMark(\(speakingSentence ?? -1));")
        }
        if findOnLoadStamp != coordinator.handledFindOnLoadStamp {
            coordinator.handledFindOnLoadStamp = findOnLoadStamp
            coordinator.pendingFind = findOnLoad
        }
        if coordinator.loadedID != pageURL.path
            || coordinator.splicedBookID != (continuous ? book.id : nil) {
            coordinator.themeCSS = css
            // A chapter change scrolls to the TOC's fragment; a book change
            // to the quote link's. A restored position applies once, to the
            // first page of a freshly opened book.
            coordinator.pendingFragment = requestedFragment ?? initialFragment
            coordinator.pendingQuote = requestedFragment == nil ? initialQuote : nil
            coordinator.pendingScrollFraction = requestedFraction
                ?? (coordinator.openedBookID == book.id ? nil : initialScrollFraction)
            coordinator.handledFragmentStamp = fragmentStamp
            coordinator.handledHeadingStamp = headingStamp
            coordinator.handledChapterJumpStamp = chapterJumpStamp
            coordinator.chapterInView = chapterIndex
            load(into: webView, context: context)
            return
        }
        // The restored reading position can arrive after the first load
        // (the screen's task sets it asynchronously): apply it once, live
        // when the page is up, at load's end otherwise.
        if let fraction = initialScrollFraction, coordinator.restoredBookID != book.id {
            coordinator.restoredBookID = book.id
            if coordinator.finishedLoadID == coordinator.loadedID {
                coordinator.chapterInView = chapterIndex
                coordinator.scrollToFraction(fraction, in: webView)
            } else {
                coordinator.pendingScrollFraction = fraction
            }
        }
        // A table-of-contents jump within the loaded page: scroll live —
        // in one spliced page, within the chapter asked for.
        if fragmentStamp != coordinator.handledFragmentStamp {
            coordinator.handledFragmentStamp = fragmentStamp
            coordinator.handledChapterJumpStamp = chapterJumpStamp
            coordinator.chapterInView = chapterIndex
            if continuous, coordinator.finishedLoadID != coordinator.loadedID {
                // The spliced page is still loading: land when it is in.
                coordinator.pendingFragment = requestedFragment
                coordinator.pendingScrollFraction = requestedFraction
            } else if let fragment = requestedFragment, !fragment.isEmpty {
                coordinator.scrollToFragment(fragment, in: webView)
            } else if let fraction = requestedFraction {
                coordinator.scrollToFraction(fraction, in: webView)
            } else if continuous {
                coordinator.scrollToFraction(0, in: webView)
            }
        } else if continuous, chapterJumpStamp != coordinator.handledChapterJumpStamp {
            // Another chapter asked for with no place in it (the chapter
            // stepper, a whole-book Find hit, reading on): its top, and
            // any find waiting for it from there. Only an asked-for jump
            // moves the page — never a chapter number that merely differs
            // from the page's own report, which can be a moment stale
            // mid-scroll and threw the reader back to an earlier chapter.
            coordinator.handledChapterJumpStamp = chapterJumpStamp
            coordinator.chapterInView = chapterIndex
            if coordinator.finishedLoadID == coordinator.loadedID {
                coordinator.scrollToFraction(0, in: webView)
                coordinator.findPendingInChapter(in: webView)
            }
        }
        // Find: each stamp is one step through the matches.
        if findStamp != coordinator.handledFindStamp {
            coordinator.handledFindStamp = findStamp
            if !findText.isEmpty {
                let configuration = WKFindConfiguration()
                configuration.backwards = !findForward
                configuration.caseSensitive = false
                configuration.wraps = true
                webView.find(findText, configuration: configuration) { _ in }
            }
        }
        // Arrow keys: one step to the neighbouring heading, live.
        if headingStamp != coordinator.handledHeadingStamp {
            coordinator.handledHeadingStamp = headingStamp
            if headingStep != 0 {
                webView.evaluateJavaScript(
                    Self.headingStepScript(direction: headingStep))
            }
        }
        // Annotations changed while the page is up: repaint, no reload.
        if annotationsStamp != coordinator.paintedStamp {
            coordinator.paintedStamp = annotationsStamp
            coordinator.paintAnnotations(in: webView)
        }
        // A theme or font change: re-inject the style live, no reload, so the
        // reader's scroll position holds.
        let noteFolds = ReaderNoteStyle.current == .fold
        let notePopups = ReaderNoteStyle.opensAsPopup
        // The book's numbered references arrived (the import finished
        // after the page opened): the page learns at once.
        if coordinator.numberedReferences != numberedReferences {
            coordinator.numberedReferences = numberedReferences
            webView.evaluateJavaScript("window.origamiNumberedReferences = \(numberedReferences);")
        }
        if coordinator.themeCSS != css || coordinator.noteFolds != noteFolds
            || coordinator.notePopups != notePopups {
            coordinator.themeCSS = css
            coordinator.noteFolds = noteFolds
            coordinator.notePopups = notePopups
            let controller = webView.configuration.userContentController
            controller.removeAllUserScripts()
            Self.installUserScripts(into: controller, themeCSS: css, noteFolds: noteFolds,
                                    fixedLayout: rendition.fixedLayout, bookFolder: book.base,
                                    splice: coordinator.splice)
            controller.addUserScript(Self.numberedReferencesScript(numberedReferences))
            webView.evaluateJavaScript(Self.themeScript(css: css))
            // The marks swap live too — the guard at the script's top
            // makes a re-run a re-application, never a second listener.
            webView.evaluateJavaScript(Self.endnoteScript(foldMarks: noteFolds))
            // A new page colour makes different greys unreadable — the
            // contrast pass walks again under the fresh theme.
            webView.evaluateJavaScript(Self.greyContrastScript)
        }
    }

    private func load(into webView: WKWebView, context: Context) {
        context.coordinator.onActivate = onActivate
        context.coordinator.onSelect = onSelect
        context.coordinator.onSelectionAt = onSelectionAt
        context.coordinator.annotations = annotations
        context.coordinator.quoteLinks = quoteLinks
        context.coordinator.citedHereCounts = citedHereCounts
        context.coordinator.onCitedHere = onCitedHere
        context.coordinator.paintedStamp = annotationsStamp
        context.coordinator.chapterIndex = chapterIndex
        context.coordinator.chapterCount = chapterCount
        context.coordinator.rightToLeft = rendition.rightToLeft
        context.coordinator.continuous = continuous
        context.coordinator.onChapterInView = onChapterInView
        context.coordinator.chapterInView = chapterIndex
        // Another book (or the one scroll turned on or off): the splice
        // made again before its page loads.
        let spliceFor = continuous ? book.id : nil
        if context.coordinator.splicedBookID != spliceFor {
            context.coordinator.splicedBookID = spliceFor
            context.coordinator.splice = continuous ? Self.spliceScript(chapters: book.chapters, base: book.base) : nil
            let controller = webView.configuration.userContentController
            controller.removeAllUserScripts()
            Self.installUserScripts(into: controller, themeCSS: css,
                                    noteFolds: context.coordinator.noteFolds,
                                    fixedLayout: rendition.fixedLayout, bookFolder: book.base,
                                    splice: context.coordinator.splice)
            controller.addUserScript(Self.numberedReferencesScript(numberedReferences))
        }
        context.coordinator.openedBookID = book.id
        context.coordinator.loadedID = pageURL.path
        // Told after this view update, never during it.
        let onLoading = onLoading
        context.coordinator.onLoading = onLoading
        let path = pageURL.path
        DispatchQueue.main.async { onLoading(path, true) }
        webView.loadFileURL(pageURL, allowingReadAccessTo: book.base)
    }

    /// The page the web view holds: the chapter asked for, or — the
    /// whole book as one scroll — always the first, the rest spliced in.
    private var pageURL: URL {
        if continuous, let first = book.chapters.first { return first }
        return content ?? book.content
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// A page torn down mid-load (another mode, another book) never
    /// finishes: its spinner stops with it. A newer page's own load
    /// turns it on again after this.
    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        let onLoading = coordinator.onLoading
        let path = coordinator.loadingPath
        DispatchQueue.main.async { onLoading(path, false) }
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var loadedID: String?
        /// The book the current load belongs to — a chapter step within one
        /// book keeps it, so the restored scroll position applies only once.
        var openedBookID: String?
        var themeCSS: String = ""
        /// Whether the endnote marks read as [] folds (Notes style).
        var noteFolds = false
        var notePopups = ReaderNoteStyle.opensAsPopup
        /// A jump link to a figure asked for its image (stable id).
        var onFigureJump: (String) -> Void = { _ in }
        /// A linked figure was clicked: its href, to open outside.
        var onFigureLink: (URL) -> Void = { _ in }
        var onCurrentHeading: (String) -> Void = { _ in }
        var onActivate: (EPUBElementRef) -> Void = { _ in }
        var onSelect: (String) -> Void = { _ in }
        var onSelectionAt: (ReaderSelection?, CGPoint?) -> Void = { _, _ in }

        /// The page's point for the selection's end (viewport, the web
        /// view's own flipped coordinates) as a SwiftUI global point.
        func selectionPoint(_ body: [String: Any]) -> CGPoint? {
            guard let webView,
                  let x = (body["x"] as? NSNumber)?.doubleValue,
                  let y = (body["y"] as? NSNumber)?.doubleValue else { return nil }
            let window = webView.convert(NSPoint(x: x, y: y), to: nil)
            return SelectionContext.globalPoint(fromWindow: window, in: webView.window)
        }
        var onCopyQuote: (String, String?, String?) -> Void = { _, _, _ in }
        var onCopyBookCitation: () -> Void = {}
        var onCopyParagraphLink: (String) -> Void = { _ in }
        var onShowAuthoredMap: () -> Void = {}
        var onShowBookInfo: () -> Void = {}
        var onShowEquations: () -> Void = {}
        var glossaryDefinition: (String) -> (name: String, description: String)? = { _ in nil }
        var glossaryTargetDefinition: (String) -> (name: String, description: String)? = { _ in nil }
        var onFollowLink: (_ address: String, _ fragment: String?, _ quote: String?) -> Void = { _, _, _ in }
        var onExternalLink: (URL) -> Bool = { _ in false }
        var resolveTransclusion: (_ address: String, _ fragment: String?) -> String? = { _, _ in nil }
        var resolveEndnote: (String) -> String? = { _ in nil }
        var onCitation: (_ key: String, _ ref: String) -> Void = { _, _ in }
        /// The count the page was last told.
        var numberedReferences = 0
        var onHighlight: (ReaderSelection) -> Void = { _ in }
        var onAnnotate: (ReaderAnnotationKind, ReaderSelection) -> Void = { _, _ in }
        var onAddComment: (ReaderSelection) -> Void = { _ in }
        var onRemoveAnnotation: (String) -> Void = { _ in }
        var onPinchIn: () -> Void = {}
        var onPinchOut: () -> Void = {}
        var onChapterStep: (Int) -> Void = { _ in }
        var onProgress: (Double) -> Void = { _ in }
        var onLoading: (String, Bool) -> Void = { _, _ in }
        /// The page being loaded, as the spinner knows it.
        var loadingPath: String { loadedID ?? "" }
        var onBookLink: (Int, String?) -> Void = { _, _ in }
        /// The book's chapters as file paths, for telling a link into the
        /// book from one out of it.
        var chapterPaths: [String] = []
        /// The book's folder, as a path: no page outside it is opened.
        var bookBasePath = ""
        /// Pages whose own scripts may run (the package's `scripted`).
        var scriptedPaths: Set<String> = []
        var onCitationAnchors: ([InlineCitationAnchor]) -> Void = { _ in }
        /// A paragraph to scroll to after the current load finishes, consumed
        /// once. Set when this book was opened by following a quote link.
        var pendingFragment: String?
        /// The quoted words beside it, landed on when its id finds nothing
        /// (3 Dec 2026).
        var pendingQuote: String?
        /// A scroll fraction to restore after the current load finishes,
        /// consumed once — reopening where the reader left off.
        var pendingScrollFraction: Double?
        /// The book whose stored position has been applied (or scheduled),
        /// so a restore happens once per opened book.
        var restoredBookID: String?
        /// The load that has actually finished, vs `loadedID` which is set
        /// when a load starts.
        var finishedLoadID: String?
        var handledFragmentStamp = 0
        var handledFindStamp = 0
        var handledHeadingStamp = 0
        /// What the page paints, kept current so a fresh load repaints.
        var annotations: [PaintedAnnotation] = []
        var paintedStamp = 0
        var chapterIndex = 0
        var chapterCount = 1
        /// The whole book spliced into one page; the chapter last seen at
        /// the window's top (or last scrolled to), and what was spliced,
        /// so a new theme's scripts splice the same book again.
        var continuous = false
        var chapterInView = 0
        var handledChapterJumpStamp = 0
        var onChapterInView: (Int) -> Void = { _ in }
        var splice: String?
        var splicedBookID: String?
        /// The book turns right to left: Next stands on the left.
        var rightToLeft = false
        weak var webView: ReaderWebView?

        // MARK: 3D models, live (4 Dec 2026, Frode: "any 3d model needs to
        // remain interactive and live")

        /// The layer over the page that holds the live models, clipped to it.
        private var modelLayer: ModelOverlayLayer?
        /// Each live model, by its figure's id and file.
        private var modelViews: [String: LiveModelOverlayView] = [:]
        /// The models that have stood live — a page reloaded under one
        /// has its flat picture hidden again.
        private var liveModelKeys: Set<String> = []

        private func hidePoster(_ id: String) {
            let quoted = id.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
            webView?.evaluateJavaScript("window.origamiModelLive && window.origamiModelLive('\(quoted)')")
        }

        /// A page's model figures, as it reports them: each a live RealityKit
        /// view laid exactly over its picture, following the page as it
        /// scrolls; a figure gone takes its model with it.
        func placeModels(_ items: [[String: Any]]) {
            guard let webView else { return }
            if items.isEmpty, modelViews.isEmpty { return }
            let layer = modelLayer ?? {
                let made = ModelOverlayLayer(frame: webView.bounds)
                made.autoresizingMask = [.width, .height]
                webView.addSubview(made)
                modelLayer = made
                return made
            }()
            let zoom = webView.pageZoom
            var seen = Set<String>()
            for item in items {
                guard let src = item["src"] as? String, let url = URL(string: src), url.isFileURL else { continue }
                let key = (item["id"] as? String ?? "") + "|" + src
                seen.insert(key)
                func number(_ name: String) -> CGFloat { CGFloat((item[name] as? NSNumber)?.doubleValue ?? 0) }
                let frame = NSRect(x: number("x") * zoom, y: number("y") * zoom,
                                   width: number("w") * zoom, height: number("h") * zoom)
                let view = modelViews[key] ?? {
                    let extent = (item["extent"] as? String)?.split(separator: " ").compactMap { Double($0) }
                    let id = item["id"] as? String ?? ""
                    let made = LiveModelOverlayView(rootView: LiveModelView(
                        file: url, upAxis: item["up"] as? String ?? "Y",
                        extent: extent?.count == 3 ? extent : nil,
                        onLive: { [weak self] in
                            // The flat picture under the live model goes, its
                            // place kept so the page does not move.
                            self?.liveModelKeys.insert(key)
                            self?.hidePoster(id)
                        }))
                    made.page = webView
                    layer.addSubview(made)
                    modelViews[key] = made
                    return made
                }()
                if view.frame != frame { view.frame = frame }
                // A page reloaded under a live model shows its picture again.
                if liveModelKeys.contains(key), (item["hidden"] as? Bool) != true {
                    hidePoster(item["id"] as? String ?? "")
                }
            }
            for (key, view) in modelViews where !seen.contains(key) {
                view.removeFromSuperview()
                modelViews[key] = nil
                liveModelKeys.remove(key)
            }
        }

        // MARK: Videos (17 Dec 2026: Author's video pictures, played in the
        // page — YouTube shows Error 153 in an iframe of a file:// page)

        /// The layer over the page that holds the playing videos.
        private var videoLayer: ModelOverlayLayer?
        /// Each playing video, by its place's id and player address.
        private var videoViews: [String: VideoOverlayWebView] = [:]

        /// A page's playing videos, as it reports them: each the site's
        /// embed player on a page of the site's own origin, laid exactly
        /// over its black place and following the page as it scrolls; a
        /// place gone (Close Video, another chapter) takes its player.
        func placeVideos(_ items: [[String: Any]]) {
            guard let webView else { return }
            if items.isEmpty, videoViews.isEmpty { return }
            let layer = videoLayer ?? {
                let made = ModelOverlayLayer(frame: webView.bounds)
                made.autoresizingMask = [.width, .height]
                webView.addSubview(made)
                videoLayer = made
                return made
            }()
            let zoom = webView.pageZoom
            var seen = Set<String>()
            for item in items {
                guard let src = item["src"] as? String,
                      let source = VideoOverlayWebView.playerURL(src),
                      let origin = (item["origin"] as? String).flatMap(URL.init(string:)),
                      origin.scheme == "https" else { continue }
                let key = (item["id"] as? String ?? "") + "|" + src
                seen.insert(key)
                func number(_ name: String) -> CGFloat { CGFloat((item[name] as? NSNumber)?.doubleValue ?? 0) }
                let frame = NSRect(x: number("x") * zoom, y: number("y") * zoom,
                                   width: number("w") * zoom, height: number("h") * zoom)
                let view = videoViews[key] ?? {
                    let made = VideoOverlayWebView(player: source, origin: origin)
                    made.page = webView
                    layer.addSubview(made)
                    videoViews[key] = made
                    return made
                }()
                if view.frame != frame { view.frame = frame }
            }
            for (key, view) in videoViews where !seen.contains(key) {
                view.removeFromSuperview()
                videoViews[key] = nil
            }
        }

        func userContentController(_ controller: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            switch body["event"] as? String {
            case "activate":
                onActivate(EPUBElementRef(
                    kind: body["kind"] as? String ?? "element",
                    id: body["id"] as? String ?? "",
                    text: body["text"] as? String ?? ""))
            case "citedHere":
                if let id = body["id"] as? String, !id.isEmpty { onCitedHere(id) }
            case "selection":
                let text = body["text"] as? String ?? ""
                // The subclass reads this when the page's menu opens, to
                // decide whether to offer "Copy as Quote".
                webView?.selectedText = text
                // And the full anchoring ladder, for "Highlight" and
                // "Add Comment…" — the enclosing element's stable id plus
                // disambiguating context either side of the words.
                webView?.currentSelection = text.isEmpty ? nil : ReaderSelection(
                    text: text,
                    fragment: (body["fragment"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    prefix: (body["prefix"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    suffix: (body["suffix"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    glossaryTarget: (body["glossary"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    page: (body["page"] as? String).flatMap { $0.isEmpty ? nil : $0 })
                onSelect(text)
                onSelectionAt(webView?.currentSelection, selectionPoint(body))
            case "selectionMoved":
                if let selection = webView?.currentSelection, let point = selectionPoint(body) {
                    onSelectionAt(selection, point)
                }
            case "annotation":
                // A click on a painted highlight: show its popover (the
                // comment's words, and the way to remove it).
                guard let id = body["id"] as? String, let webView else { return }
                let note = (body["note"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                let x = (body["x"] as? NSNumber)?.doubleValue ?? 0
                let y = (body["y"] as? NSNumber)?.doubleValue ?? 0
                webView.showAnnotation(id: id, note: note, at: NSPoint(x: x, y: y))
            case "chapterStep":
                if let delta = (body["delta"] as? NSNumber)?.intValue { onChapterStep(delta) }
            case "progress":
                if continuous, let chapter = (body["chapter"] as? NSNumber)?.intValue,
                   chapter != chapterInView {
                    chapterInView = chapter
                    onChapterInView(chapter)
                }
                if let fraction = (body["fraction"] as? NSNumber)?.doubleValue {
                    onProgress(min(1, max(0, fraction)))
                }
            case "citation":
                onCitation(body["key"] as? String ?? "",
                           body["ref"] as? String ?? "")
            case "figurejump":
                // A jump link to a figure: the image shows in place, as
                // a citation shows its card.
                onFigureJump(body["targetID"] as? String ?? "")
            case "figurelink":
                // A figure made from a view: its href, untouched, leaves
                // the app (ORIGAMI-FIGURE-LINKS-SPEC §2).
                guard let href = body["href"] as? String, !href.isEmpty,
                      let url = URL(string: href) else { return }
                onFigureLink(url)
            case "currentHeading":
                onCurrentHeading(body["id"] as? String ?? "")
            case "models":
                // Where each 3D model's figure stands in the page now: a
                // live model over each (4 Dec 2026).
                placeModels(body["items"] as? [[String: Any]] ?? [])
            case "videos":
                // Where each playing video's place stands in the page now:
                // the app's own player over each (17 Dec 2026).
                placeVideos(body["items"] as? [[String: Any]] ?? [])
            case "figurelinkhover":
                // Which linked figure is under the pointer — what the
                // context menu's Open, Show Image and Show Reference
                // are about.
                let href = body["href"] as? String ?? ""
                webView?.hoveredFigureLink = href.isEmpty ? nil : ReaderFigureLink(
                    href: href,
                    citationKey: (body["key"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    figureID: (body["id"] as? String).flatMap { $0.isEmpty ? nil : $0 })
            case "citationAnchors":
                guard let raw = body["anchors"] as? [[String: Any]] else { break }
                let anchors: [InlineCitationAnchor] = raw.compactMap { d in
                    guard let id = d["id"] as? String, !id.isEmpty else { return nil }
                    return InlineCitationAnchor(
                        citationID: id,
                        origamiRef: d["ref"]  as? String ?? "",
                        hrefTarget: d["href"] as? String ?? "",
                        normalizedX: (d["nx"] as? NSNumber)?.doubleValue ?? 0,
                        normalizedY: (d["ny"] as? NSNumber)?.doubleValue ?? 0,
                        inView: (d["inView"] as? NSNumber)?.boolValue ?? false)
                }
                onCitationAnchors(anchors)
            case "endnote":
                // A dagger asked for its note's words: resolve the id
                // its href carries — then a popup beside the mark, or the
                // words unfolded in place.
                guard let webView else { return }
                let href = body["href"] as? String ?? ""
                let id = href.firstIndex(of: "#")
                    .map { String(href[href.index(after: $0)...]) } ?? href
                let text = resolveEndnote(id) ?? "The note could not be found."
                if body["popup"] as? Bool == true {
                    let x = (body["x"] as? NSNumber)?.doubleValue ?? 0
                    let y = (body["y"] as? NSNumber)?.doubleValue ?? 0
                    webView.showNotePopup(text, at: NSPoint(x: x, y: y))
                    return
                }
                guard let reqID = body["reqId"] as? String else { return }
                webView.evaluateJavaScript(
                    "window.origamiInsertEndnote(\(Self.jsStringLiteral(reqID)), \(Self.jsStringLiteral(OrigamiReading.withoutRecording(text))));")
            case "transclude":
                // The reader asked for the source passage of a quote link.
                // Prefer the live source paragraph; fall back to the quoted
                // words carried in the link itself (its `q` query), so a
                // whole-document link with no fragment still unfurls.
                guard let reqID = body["reqId"] as? String else { return }
                let link = Self.parseOrigamiURL(body["href"] as? String)
                let text = resolveTransclusion(link.address, link.fragment)
                    ?? link.quote
                let payload = text ?? "The quoted document is not in your library."
                let encoded = Self.jsStringLiteral(payload)
                let reqLiteral = Self.jsStringLiteral(reqID)
                webView?.evaluateJavaScript("window.origamiInsertTransclusion(\(reqLiteral), \(encoded));")
            default:
                break
            }
        }

        // MARK: Navigation: quote links live, external links to the browser

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     preferences: WKWebpagePreferences,
                     decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow, preferences); return
            }
            let scheme = url.scheme?.lowercased()
            // EPUB 3.3 reading-system rules: no page outside the book, and
            // no top-level data: page.
            if navigationAction.targetFrame?.isMainFrame != false {
                if scheme == "data" { decisionHandler(.cancel, preferences); return }
                if scheme == "file", !bookBasePath.isEmpty,
                   !url.standardizedFileURL.path.hasPrefix(bookBasePath) {
                    decisionHandler(.cancel, preferences); return
                }
            }
            // A page's own JavaScript runs only where the package says it is
            // scripted; the reader's own scripts run everywhere regardless.
            if scheme == "file" {
                preferences.allowsContentJavaScript =
                    scriptedPaths.contains(url.standardizedFileURL.path)
            }
            // A dataset's Open Dataset (4 Dec 2026): its window of rows.
            if scheme == "origami-dataset" {
                DatasetWindows.open(link: url)
                decisionHandler(.cancel, preferences); return
            }
            if scheme == "origamitext" {
                let link = Self.parseOrigamiURL(url.absoluteString)
                if !link.address.isEmpty { onFollowLink(link.address, link.fragment, link.quote) }
                decisionHandler(.cancel, preferences); return
            }
            // The https://origamitext.app/o/ carrier URL is our own
            // identity link — intercepted just like origamitext://.
            if (scheme == "http" || scheme == "https"),
               navigationAction.navigationType == .linkActivated,
               let parsed = CitationClipboard.parse(href: url.absoluteString),
               !parsed.to.isEmpty {
                onFollowLink(parsed.to, parsed.fragment, parsed.quote)
                decisionHandler(.cancel, preferences); return
            }
            // Anything Origami Text opens itself — a book behind a link,
            // a DOI that leads to one, a capsule page, a Seed document —
            // is claimed before the browser is offered anything.
            if onExternalLink(url) {
                decisionHandler(.cancel, preferences); return
            }
            // Any other clicked web link opens in the user's browser,
            // not in the reader.
            if (scheme == "http" || scheme == "https"),
               navigationAction.navigationType == .linkActivated {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel, preferences); return
            }
            // Any other external scheme a link carries — mailto above
            // all (the author lines' addresses) — goes to the system;
            // the web view cannot navigate there, so .allow reads as a
            // dead click. file:// stays: in-page jumps and chapters.
            if navigationAction.navigationType == .linkActivated,
               let scheme, scheme != "file" {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel, preferences); return
            }
            // A link into the book's own text — another chapter, or a
            // place on this page — goes through the screen, so the chapter
            // state follows and Back can return.
            if navigationAction.navigationType == .linkActivated, scheme == "file",
               let index = chapterPaths.firstIndex(of: url.standardizedFileURL.path) {
                let fragment = url.fragment.flatMap { $0.isEmpty ? nil : $0 }
                // One spliced page: a link to a chapter's start names its
                // section, and opens that chapter at its top.
                if continuous, let fragment, fragment.hasPrefix("origami-chapter-"),
                   let chapter = Int(fragment.dropFirst("origami-chapter-".count)) {
                    onBookLink(chapter, nil)
                } else {
                    onBookLink(index, fragment)
                }
                decisionHandler(.cancel, preferences); return
            }
            // A link straight to one of the book's images would replace
            // the page with the bare file, blown up to the window — far
            // too much in full screen. Show it over the text instead,
            // sized to fit, dismissed with a click or Escape.
            if navigationAction.navigationType == .linkActivated,
               scheme == "file",
               ["png", "jpg", "jpeg", "gif", "webp", "svg",
                "avif", "heic", "tif", "tiff", "bmp"]
                   .contains(url.pathExtension.lowercased()) {
                showImageLightbox(url, in: webView)
                decisionHandler(.cancel, preferences); return
            }
            decisionHandler(.allow, preferences)
        }

        /// The clicked image as a lightbox over the page: dimmed text
        /// behind, the picture at reading size, one click to put away.
        private func showImageLightbox(_ url: URL, in webView: WKWebView) {
            let src = Self.jsStringLiteral(url.absoluteString)
            webView.evaluateJavaScript("""
            (function(){
              var old = document.getElementById('origami-lightbox');
              if (old) old.remove();
              var wrap = document.createElement('div');
              wrap.id = 'origami-lightbox';
              wrap.style.cssText = 'position:fixed;inset:0;z-index:2147483647;' +
                'display:flex;align-items:center;justify-content:center;' +
                'background:rgba(0,0,0,0.55);cursor:zoom-out;';
              var img = document.createElement('img');
              img.src = \(src);
              img.style.cssText = 'max-width:78%;max-height:82%;' +
                'border-radius:8px;background:white;' +
                'box-shadow:0 12px 48px rgba(0,0,0,0.5);';
              wrap.appendChild(img);
              wrap.addEventListener('click', function(){ wrap.remove(); });
              document.addEventListener('keydown', function esc(e){
                if (e.key === 'Escape') {
                  wrap.remove();
                  document.removeEventListener('keydown', esc);
                }
              });
              document.body.appendChild(wrap);
            })();
            """)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoading(loadingPath, false)
            finishedLoading(webView)
        }

        // A page that fails, or whose process ends, stops the spinner too.
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onLoading(loadingPath, false)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            onLoading(loadingPath, false)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            onLoading(loadingPath, false)
        }

        private func finishedLoading(_ webView: WKWebView) {
            finishedLoadID = loadedID
            if (pendingFragment ?? "").isEmpty == false || (pendingQuote ?? "").isEmpty == false {
                let fragment = pendingFragment ?? ""
                let quote = pendingQuote
                pendingFragment = nil
                pendingQuote = nil
                pendingScrollFraction = nil
                scrollToFragment(fragment, quote: quote, in: webView)
            } else if let fraction = pendingScrollFraction {
                pendingScrollFraction = nil
                scrollToFraction(fraction, in: webView)
            } else if continuous, chapterInView > 0 {
                scrollToFraction(0, in: webView)
            }
            applyQuoteLinks(in: webView)
            markCitedHere(in: webView)
            if continuous {
                findPendingInChapter(in: webView)
            } else if let find = pendingFind, !find.isEmpty {
                pendingFind = nil
                let configuration = WKFindConfiguration()
                configuration.caseSensitive = false
                configuration.wraps = true
                webView.find(find, configuration: configuration) { _ in }
            }
            paintAnnotations(in: webView)
            // One scroll needs no Previous/Next Chapter at its sections' ends.
            if !continuous { injectChapterFooter(in: webView) }
            webView.evaluateJavaScript(
                "if (window.origamiFindCitationAnchors) window.origamiFindCitationAnchors();")
        }

        /// To a place in the chapter: one spliced page scrolls within the
        /// chapter's section; a single chapter's page, through the page.
        func scrollToFraction(_ fraction: Double, in webView: WKWebView) {
            if continuous {
                webView.evaluateJavaScript(
                    "if (window.origamiScrollToChapter) window.origamiScrollToChapter(\(chapterInView), \(fraction));")
            } else {
                webView.evaluateJavaScript(
                    "if (window.origamiScrollToFraction) window.origamiScrollToFraction(\(fraction));")
            }
        }

        /// Find from a chapter's start, in one spliced page: the
        /// selection set at the chapter's top, the search forward.
        func findPendingInChapter(in webView: WKWebView) {
            guard let find = pendingFind, !find.isEmpty else { return }
            pendingFind = nil
            webView.evaluateJavaScript("""
            (function(){
              var s = document.getElementById('origami-chapter-\(chapterInView)');
              if (!s) return;
              var range = document.createRange();
              range.setStart(s, 0);
              range.collapse(true);
              var sel = window.getSelection();
              sel.removeAllRanges();
              sel.addRange(range);
            })();
            """) { _, _ in
                let configuration = WKFindConfiguration()
                configuration.caseSensitive = false
                configuration.wraps = true
                webView.find(find, configuration: configuration) { _ in }
            }
        }

        /// Scrolls the loaded page to the element and flashes it once. When
        /// no element carries the id, the paragraph holding the quoted
        /// words is the one (3 Dec 2026).
        func scrollToFragment(_ fragment: String, quote: String? = nil, in webView: WKWebView) {
            let id = Self.jsStringLiteral(fragment)
            let words = Self.jsStringLiteral(quote ?? "")
            webView.evaluateJavaScript("""
            (function(){
              var key = \(id);
              var quote = \(words);
              // The page holds bare ids; an address from the native modes
              // is path#id.
              key = key.slice(key.lastIndexOf('#') + 1);
              // A target inside a collapsed stretchtext region: unfold it
              // first, or the scroll would land on a display:none element.
              if (window.origamiRevealStretchtext) { window.origamiRevealStretchtext(key); }
              // One spliced page: the chapter's own element first, should
              // two chapters share an id.
              var chapter = \(continuous ? "document.getElementById('origami-chapter-\(chapterInView)')" : "null");
              var inChapter = null;
              if (chapter) {
                try {
                  var quoted = '"' + CSS.escape(key) + '"';
                  inChapter = chapter.querySelector('[id=' + quoted + ']')
                    || chapter.querySelector('[data-id=' + quoted + ']');
                } catch (e) { inChapter = null; }
              }
              var el = key ? (inChapter
                || document.getElementById(key) || document.querySelector('[data-id="' + key + '"]')) : null;
              if (!el && quote) {
                var flat = function(t){ return t.replace(/\\s+/g, ' ').trim().toLowerCase(); };
                var whole = flat(quote);
                var opening = whole.split(' ').slice(0, 8).join(' ');
                var blocks = (chapter || document).querySelectorAll('p, li, blockquote, h1, h2, h3, h4, h5, h6, dd, td');
                for (var probe of [whole, opening]) {
                  if (el || !probe || (probe !== whole && probe.length < 12)) continue;
                  for (var i = 0; i < blocks.length; i++) {
                    if (flat(blocks[i].textContent).indexOf(probe) !== -1) { el = blocks[i]; break; }
                  }
                }
              }
              if (!el) return;
              // A heading lands at the top — centering shows the tail of
              // the section before it, which reads as the wrong jump. A
              // paragraph or quote still centers.
              var block = /^H[1-6]$/.test(el.tagName) ? 'start' : 'center';
              el.scrollIntoView({block: block});
              // Fonts and late images reflow the page after the first
              // jump and the target drifts — land again once settled.
              setTimeout(function(){ el.scrollIntoView({block: block}); }, 350);
              var prior = el.style.backgroundColor;
              el.style.transition = 'background-color 1.2s';
              el.style.backgroundColor = 'rgba(255,214,10,0.45)';
              setTimeout(function(){ el.style.backgroundColor = prior; }, 1600);
            })();
            """)
        }

        /// Paints the book's annotations over the loaded page. Anchors that
        /// belong to other chapters simply find nothing here and stay
        /// unpainted — no chapter bookkeeping needed.
        /// The book's durable quote links (§9.6), made live on each page.
        var quoteLinks: [[String: String]] = []
        /// A find waiting for the next page to finish loading.
        var pendingFind: String?
        var handledReadAloudStamp = 0
        var markedSentence: Int?
        var markedNarration: String?
        var onReadAloudUnits: ([String], Int) -> Void = { _, _ in }
        var handledFindOnLoadStamp = 0
        /// How many places in the library cite each passage, by bare id.
        var citedHereCounts: [String: Int] = [:]
        var onCitedHere: (String) -> Void = { _ in }

        func markCitedHere(in webView: WKWebView) {
            guard !citedHereCounts.isEmpty,
                  let data = try? JSONSerialization.data(withJSONObject: citedHereCounts),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript(
                "if (window.origamiMarkCitedHere) window.origamiMarkCitedHere(\(json));")
        }

        func applyQuoteLinks(in webView: WKWebView) {
            guard !quoteLinks.isEmpty,
                  let data = try? JSONSerialization.data(withJSONObject: quoteLinks),
                  var json = String(data: data, encoding: .utf8) else { return }
            json = json.replacingOccurrences(of: "\u{2028}", with: "\\u2028")
                .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
            webView.evaluateJavaScript(
                "if (window.origamiApplyQuoteLinks) window.origamiApplyQuoteLinks(\(json));")
        }

        func paintAnnotations(in webView: WKWebView) {
            let list = annotations.map { annotation -> [String: Any] in
                var item: [String: Any] = ["id": annotation.id,
                                           "exact": annotation.exact,
                                           "kind": annotation.kind,
                                           "color": annotation.colorHex,
                                           "strike": annotation.strike]
                if let fragment = annotation.fragment { item["fragment"] = fragment }
                if let note = annotation.note { item["note"] = note }
                return item
            }
            guard let data = try? JSONSerialization.data(withJSONObject: list),
                  var json = String(data: data, encoding: .utf8) else { return }
            json = json.replacingOccurrences(of: "\u{2028}", with: "\\u2028")
                .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
            webView.evaluateJavaScript(
                "if (window.origamiPaintAnnotations) window.origamiPaintAnnotations(\(json));")
        }

        /// Appends the in-page chapter controls to a chaptered book: a
        /// centered "‹ Previous · Next ›" footer at the document's end, so
        /// paging works in full screen too, where the chrome bar is gone.
        private func injectChapterFooter(in webView: WKWebView) {
            guard chapterCount > 1 else { return }
            let hasPrevious = chapterIndex > 0
            let hasNext = chapterIndex < chapterCount - 1
            webView.evaluateJavaScript("""
            (function(){
              if (document.getElementById('origami-chapter-nav')) return;
              var bridge = window.webkit && window.webkit.messageHandlers
                && window.webkit.messageHandlers.origami;
              if (!bridge) return;
              var nav = document.createElement('div');
              nav.id = 'origami-chapter-nav';
              nav.style.cssText = 'display:flex;justify-content:center;gap:1.5em;'
                + 'margin:3em auto 2em;font:inherit;';
              function button(label, delta){
                var b = document.createElement('button');
                b.type = 'button';
                b.textContent = label;
                b.style.cssText = 'padding:0.4em 1.2em;font:inherit;cursor:pointer;'
                  + 'border:1px solid currentColor;border-radius:6px;'
                  + 'background:transparent;color:inherit;opacity:0.7;';
                b.addEventListener('click', function(){
                  bridge.postMessage({event:'chapterStep', delta: delta});
                });
                return b;
              }
              if (\(rightToLeft)) {
                // Pages turn right to left: the next chapter lies left.
                if (\(hasNext)) nav.appendChild(button('\u{2039} Next Chapter', 1));
                if (\(hasPrevious)) nav.appendChild(button('Previous Chapter \u{203A}', -1));
              } else {
                if (\(hasPrevious)) nav.appendChild(button('\u{2039} Previous Chapter', -1));
                if (\(hasNext)) nav.appendChild(button('Next Chapter \u{203A}', 1));
              }
              document.body.appendChild(nav);
            })();
            """)
        }

        /// Splits `origamitext://open/<address>?q=<quote>#<fragment>` into its
        /// parts: the target address, the paragraph fragment, and the quoted
        /// words the link carries (the `q` query), if any.
        static func parseOrigamiURL(_ string: String?) -> (address: String, fragment: String?, quote: String?) {
            guard let string, let url = URL(string: string),
                  url.scheme?.lowercased() == "origamitext",
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  components.host?.lowercased() == "open"
            else { return ("", nil, nil) }
            let address = String(components.path.drop(while: { $0 == "/" }))
            let quote = components.queryItems?.first(where: { $0.name == "q" })?.value
            return (address, components.fragment, quote?.isEmpty == false ? quote : nil)
        }

        /// A safely-quoted JavaScript string literal.
        static func jsStringLiteral(_ string: String) -> String {
            let escaped = string
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
                .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
            return "\"\(escaped)\""
        }
    }

    /// Injects (or updates) the theme's `<style id="origami-theme">` with the
    /// given CSS. Runs both at document start (before paint) and live on a
    /// theme change. The CSS goes in a template literal — it carries no
    /// backticks or `${`, so it needs no escaping.
    private static func themeScript(css: String) -> String {
        """
        (function(){
          var s = document.getElementById('origami-theme') || document.createElement('style');
          s.id = 'origami-theme';
          s.textContent = `\(css)`;
          (document.head || document.documentElement).appendChild(s);
        })();
        """
    }

    /// The book's paper and ink give way to the theme's, its design
    /// stays. Word processors and many producers write black ink and
    /// white paper into every rule (a Google Docs export colours `p`,
    /// `li`, `h1`–`h6` and each span `#000000`, and paints white through
    /// classes), so the chosen theme never shows. Each element, in
    /// document order:
    ///  - a neutral (white, grey, black) opaque background is cleared,
    ///    so the theme's page shows through; a coloured one — a callout,
    ///    a highlight — is the book's design and stays;
    ///  - neutral ink that is near-black or near-white (the "default"
    ///    ink a producer assumed), or any grey that cannot be read
    ///    against the theme's page, inherits the body colour. Coloured
    ///    links and inks stay the book's own, and so does any text
    ///    standing on a background the book keeps (white on navy).
    /// Fonts, sizes, spacing and alignment are never touched. The
    /// reader's own page furniture (`origami…` ids, `ot-…` classes) is
    /// left alone. Runs after load and after every live theme change; a
    /// second run is a re-application.
    private static let greyContrastScript = """
    (function(){
      if (!document.body) return;
      function pass(){
      function lum(c){
        var a=[c[0],c[1],c[2]].map(function(v){v/=255;return v<=0.03928?v/12.92:Math.pow((v+0.055)/1.055,2.4);});
        return 0.2126*a[0]+0.7152*a[1]+0.0722*a[2];
      }
      function parse(s){
        var m=/rgba?\\(([\\d.]+),\\s*([\\d.]+),\\s*([\\d.]+)(?:,\\s*([\\d.]+))?\\)/.exec(s);
        return m?[+m[1],+m[2],+m[3],m[4]===undefined?1:+m[4]]:null;
      }
      function neutral(c){return Math.max(c[0],c[1],c[2])-Math.min(c[0],c[1],c[2])<=16;}
      var bg=parse(getComputedStyle(document.body).backgroundColor);
      if(!bg||bg[3]===0){bg=[255,255,255,1];}
      var bgL=lum(bg);
      function contrast(c){var L=lum(c);var hi=Math.max(L,bgL),lo=Math.min(L,bgL);return (hi+0.05)/(lo+0.05);}
      var media={IMG:1,SVG:1,svg:1,VIDEO:1,CANVAS:1,PICTURE:1,IFRAME:1,OBJECT:1,EMBED:1};
      var furniture='[id^="origami"],[class^="ot-"],[class*=" ot-"],[class^="origami"],[class*=" origami"]';
      // Elements standing on a background the book keeps — their ink is
      // chosen against that background, not the page.
      var onKept=new Set();
      var els=document.body.getElementsByTagName('*');
      for(var i=0;i<els.length;i++){
        var el=els[i];
        if(media[el.tagName]||el.closest(furniture))continue;
        if(el.closest('svg, math'))continue;
        var cs=getComputedStyle(el);
        var b=parse(cs.backgroundColor);
        var kept=el.parentElement&&onKept.has(el.parentElement);
        if(b&&b[3]>=0.5){
          if(neutral(b)){
            if(el.tagName==='PRE')el.style.setProperty('background-color','rgba(127,127,127,0.12)','important');
            else el.style.setProperty('background-color','transparent','important');
          }else{kept=true;}
        }
        if(kept){onKept.add(el);continue;}
        var c=parse(cs.color);
        if(!c||!neutral(c))continue;
        var extreme=Math.max(c[0],c[1],c[2])<=0x33||Math.min(c[0],c[1],c[2])>=0xE0;
        if(!extreme&&contrast(c)>=3)continue;
        el.style.setProperty('color','inherit','important');
      }
      }
      pass();
      // The system turning light or dark repaints the theme by its own
      // media rule, but a grey this pass kept as readable on the light
      // page may not be on the dark one — so the pass walks again once
      // the new colours stand (two frames: the style recalculates first).
      // Registered once per page; a re-run of this script only re-applies.
      if(!window.__origamiContrastWatch){
        window.__origamiContrastWatch=true;
        var dark=window.matchMedia('(prefers-color-scheme: dark)');
        var again=function(){requestAnimationFrame(function(){requestAnimationFrame(pass);});};
        if(dark.addEventListener)dark.addEventListener('change',again);else dark.addListener(again);
      }
    })();
    """

    /// Hides the appendix before first paint.
    private static let hideScript = """
    (function(){
      var s = document.getElementById('origami-vm-style') || document.createElement('style');
      s.id = 'origami-vm-style';
      s.textContent = '#visual-meta{display:none;}';
      (document.head || document.documentElement).appendChild(s);
    })();
    """

    /// The book's metadata in full, for the Metadata button: the
    /// package's own `<metadata>` (authoritative, §4), then every record
    /// it declares — visual-meta.json, origami.json, references.bib —
    /// each as written. The content document only carries Visual-Meta as
    /// a hidden JSON payload, which a page never shows, so the button
    /// used to reveal no more than "@visual-meta-start".
    static func metadataRecords(in base: URL) -> [[String: String]] {
        var out: [[String: String]] = []
        let container = (try? String(contentsOf: base.appendingPathComponent("META-INF/container.xml"),
                                     encoding: .utf8)) ?? ""
        let opfPath = container.range(of: #"full-path="[^"]+""#, options: .regularExpression)
            .map { String(container[$0].dropFirst(11).dropLast()) } ?? "package.opf"
        if let opf = try? String(contentsOf: base.appendingPathComponent(opfPath), encoding: .utf8),
           let open = opf.range(of: "<metadata"), let close = opf.range(of: "</metadata>") {
            out.append(["title": "Package metadata", "file": opfPath,
                        "text": String(opf[open.lowerBound..<close.upperBound])])
        }
        let records = [("origami:visual-meta", "visual-meta.json", "Visual-Meta: bibliographic and structural identity"),
                       ("origami:interaction", "origami.json", "Interaction and layout"),
                       ("origami:bibliography", "references.bib", "Bibliography")]
        for (properties, name, title) in records {
            guard let data = OrigamiEPUBImporter.recordData(inUnpackedFolder: base, properties: properties,
                                                            fileName: name),
                  let text = String(data: data, encoding: .utf8) else { continue }
            out.append(["title": title, "file": name,
                        "text": text.replacingOccurrences(of: "\\/", with: "/")])
        }
        return out
    }

    /// Inserts a horizontally-centered toggle button in the document flow,
    /// just before the Visual-Meta appendix. Hidden by default, it reads
    /// "Metadata"; revealed, it reads "Hide Metadata" and shows the book's
    /// metadata in full (metadataRecords) after the appendix's own words.
    private static func toggleButtonScript(records: [[String: String]]) -> String {
        let json = (try? JSONSerialization.data(withJSONObject: records))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return """
    (function(){
      var vm = document.getElementById('visual-meta');
      if (!vm || document.getElementById('origami-vm-toggle')) return;
      var records = \(json);
      function showRecords() {
        if (document.getElementById('origami-vm-records') || !records.length) return;
        var box = document.createElement('div');
        box.id = 'origami-vm-records';
        records.forEach(function(r){
          var h = document.createElement('h3');
          h.textContent = r.title;
          var file = document.createElement('span');
          file.textContent = '  ' + r.file;
          file.style.cssText = 'font-weight:normal;opacity:0.6;font-size:0.8em;';
          h.appendChild(file);
          var pre = document.createElement('pre');
          pre.textContent = r.text;
          pre.style.cssText = 'white-space:pre-wrap;overflow-wrap:anywhere;font-size:0.8em;'
            + 'line-height:1.35;padding:0.8em;border-radius:6px;'
            + 'border:1px solid color-mix(in srgb, currentColor 20%, transparent);';
          box.appendChild(h);
          box.appendChild(pre);
        });
        vm.appendChild(box);
      }
      var btn = document.createElement('button');
      btn.id = 'origami-vm-toggle';
      btn.type = 'button';
      btn.textContent = 'Metadata';
      btn.style.cssText = 'display:block;margin:2em auto;padding:0.4em 1.2em;font:inherit;'
        + 'cursor:pointer;border:1px solid currentColor;border-radius:6px;'
        + 'background:transparent;color:inherit;opacity:0.7;';
      btn.addEventListener('click', function(){
        // The export ships the section hidden (the attribute); older
        // books shipped it bare — cover both.
        var isHidden = vm.hasAttribute('hidden') || vm.style.display === 'none'
          || getComputedStyle(vm).display === 'none';
        if (isHidden) {
          showRecords();
          vm.removeAttribute('hidden');
          vm.style.display = 'block';
          btn.textContent = 'Hide Metadata';
        } else {
          vm.setAttribute('hidden', 'hidden');
          vm.style.display = 'none';
          btn.textContent = 'Metadata';
        }
      });
      vm.parentNode.insertBefore(btn, vm);
    })();
    """
    }

    /// Glossary terms are not links. Author exports them as anchors
    /// (`a[epub:type="glossref"]` into the backmatter glossary), and this
    /// app's own EPUBs as `<dfn>` — either way the reader shows plain body
    /// text (see the `dfn`/glossref rules in `ReaderStyle.css`) and a click
    /// goes nowhere: the definition is reached by selecting the words and
    /// choosing Show Definition from the context menu.
    private static let glossaryScript = """
    (function(){
      document.addEventListener('click', function(e){
        var a = e.target.closest
          ? e.target.closest('a[data-glossary-id], a[role="doc-glossref"]') : null;
        if (a) e.preventDefault();
      }, true);
    })();
    """

    /// A citation click answers with its card, as in Knowledge Space —
    /// never a jump down to the References list. The key and the
    /// full-resolution reference (internal citations) go to Swift; the
    /// screen shows the card, or opens the cited book.
    /// How many numbered references the page may answer for — read by
    /// citationScript's numbered clicks.
    static func numberedReferencesScript(_ count: Int) -> WKUserScript {
        WKUserScript(source: "window.origamiNumberedReferences = \(count);",
                     injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    private static let citationScript = """
    (function(){
      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;
      // Every citation shape a package may carry: this app's exports
      // (class "citation", data-citation-id) and Author's biblioref
      // anchors (data-citation-key, epub:type/role biblioref).
      function isCitation(a){
        if (!a) return false;
        // A figure's own <a href> opens its view (figureLinkScript),
        // even with the figure's data-citation-key on it.
        if (a.closest && a.closest('figure') && a.querySelector('img')) return false;
        if (a.classList && a.classList.contains('citation')) return true;
        if (a.getAttribute('data-citation-id')) return true;
        if (a.getAttribute('data-citation-key')) return true;
        if ((a.getAttribute('role') || '').indexOf('doc-biblioref') >= 0) return true;
        if ((a.getAttribute('epub:type') || '').indexOf('biblioref') >= 0) return true;
        return false;
      }
      // A plain publisher's book cites by number — "[12]", "[3, 7]",
      // "[2–5]", or "[<a href="#bib12">12</a>]". The importer read its
      // References list into refN references; the app says how many
      // (window.origamiNumberedReferences), and a click on a number the
      // list holds answers with its card. Any other book: untouched.
      function numberedAt(e){
        var max = window.origamiNumberedReferences || 0;
        if (!max || !document.caretRangeFromPoint) return 0;
        var r = document.caretRangeFromPoint(e.clientX, e.clientY);
        if (!r || !r.startContainer || r.startContainer.nodeType !== 3) return 0;
        var node = r.startContainer;
        var block = node.parentElement && node.parentElement.closest(
          'p,li,td,th,dd,dt,figcaption,blockquote,h1,h2,h3,h4,h5,h6,div');
        if (!block) return 0;
        // Where the click falls in the block's words.
        var walker = document.createTreeWalker(block, NodeFilter.SHOW_TEXT, null);
        var at = -1, sum = 0, t;
        while ((t = walker.nextNode())) {
          if (t === node) { at = sum + r.startOffset; break; }
          sum += t.nodeValue.length;
        }
        if (at < 0) return 0;
        var text = block.textContent;
        var re = /\\[(\\s*\\d{1,4}(?:\\s*[,;–—-]\\s*\\d{1,4})*)(?:\\s*,\\s*[^\\]]{1,24})?\\s*\\]/g, m;
        while ((m = re.exec(text))) {
          if (at < m.index || at > m.index + m[0].length) continue;
          // The number under the click; else the group's first.
          var digits = /\\d{1,4}/g, d, best = 0, base = m.index + 1;
          while ((d = digits.exec(m[1]))) {
            var start = base + d.index, end = start + d[0].length;
            if (!best) best = parseInt(d[0], 10);
            if (at >= start && at <= end) { best = parseInt(d[0], 10); break; }
          }
          return best >= 1 && best <= max ? best : 0;
        }
        return 0;
      }
      document.addEventListener('click', function(e){
        var a = e.target.closest ? e.target.closest('a') : null;
        if (!isCitation(a)) {
          var number = numberedAt(e);
          if (!number) return;
          e.preventDefault();
          e.stopImmediatePropagation();
          if (bridge) bridge.postMessage({event:'citation', key: 'ref' + number, ref: ''});
          return;
        }
        e.preventDefault();
        e.stopImmediatePropagation();
        if (!bridge) return;
        // Author's anchors carry only href="#bib-<key>" (Profile 1.0
        // §7): the key is the target's, as the importer reads it.
        var target = (a.getAttribute('href') || '').split('#')[1] || '';
        var fromHref = target.indexOf('bib-') === 0 ? target.slice(4) : '';
        bridge.postMessage({event:'citation',
                            key: a.getAttribute('data-citation-id')
                                 || a.getAttribute('data-citation-key') || fromHref,
                            ref: a.getAttribute('data-origami-ref') || ''});
      }, true);
    })();
    """

    /// The heading at the top of the page, reported as it changes — the
    /// Outline margin's bold entry, as Author's margin tracks the heading
    /// at the top of the screen (the last one starting within 25 points
    /// of the top). Throttled to the scroll's settling, and posted only
    /// when it changes.
    private static let currentHeadingScript = """
    (function(){
      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;
      if (!bridge) return;
      var last = null, timer = null;
      function current(){
        var hs = Array.prototype.filter.call(
          document.querySelectorAll('h1,h2,h3,h4,h5,h6'),
          function(h){ return h.offsetParent !== null; });
        var pick = null;
        for (var i = 0; i < hs.length; i++) {
          if (hs[i].getBoundingClientRect().top <= 25) pick = hs[i]; else break;
        }
        var id = '';
        if (pick) {
          var el = pick;
          while (el && !el.id) el = el.parentElement;
          id = el ? el.id : '';
        }
        if (id !== last) { last = id; bridge.postMessage({event:'currentHeading', id: id}); }
      }
      window.addEventListener('scroll', function(){
        clearTimeout(timer); timer = setTimeout(current, 80);
      }, {passive: true});
      setTimeout(current, 300);
    })();
    """

    /// A figure made from a view wraps its <img> in a plain <a href>
    /// (ORIGAMI-FIGURE-LINKS-SPEC): a click opens that link outside the
    /// app — never the bibliography, never this web view. The figure
    /// shows it can be opened before the click: a lift on hover and a
    /// small badge naming Interatlas only for its own link host or
    /// scheme. The click waits out a double-click, which keeps the
    /// figure window; hovering tells Swift which figure the context
    /// menu (Show Image, Show Reference) is about.
    /// Where each 3D model's figure stands (4 Dec 2026): every element with
    /// `data-model-src` (Author's model figures — the poster `<img>`, or the
    /// carrier where there is none) reported to Swift, its file and its box
    /// in the page's view, whenever the page scrolls, resizes or changes —
    /// once a frame at most, and only when something moved. Swift lays a
    /// live model over each.
    private static let modelPlacesScript = #"""
    (function(){
      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;
      if (!bridge) return;
      var last = null;
      // A model live over its figure: the flat picture hidden, its place
      // kept (4 Dec 2026).
      window.origamiModelLive = function(id){
        document.querySelectorAll('[data-model-src]').forEach(function(el, i){
          if ((el.getAttribute('data-model-id') || ('model-' + i)) === id) {
            el.style.visibility = 'hidden';
          }
        });
      };
      function report(){
        var items = [];
        document.querySelectorAll('[data-model-src]').forEach(function(el, i){
          var r = el.getBoundingClientRect();
          if (r.width < 4 || r.height < 4) return;
          var src = el.getAttribute('data-model-src');
          var url;
          try { url = new URL(src, document.baseURI).href; } catch (err) { return; }
          items.push({id: el.getAttribute('data-model-id') || ('model-' + i), src: url,
            up: el.getAttribute('data-model-up') || 'Y',
            extent: el.getAttribute('data-model-extent') || '',
            hidden: el.style.visibility === 'hidden',
            x: r.left, y: r.top, w: r.width, h: r.height});
        });
        var key = JSON.stringify(items);
        if (key === last) return;
        last = key;
        bridge.postMessage({event: 'models', items: items});
      }
      var pending = false;
      function soon(){
        if (pending) return;
        pending = true;
        requestAnimationFrame(function(){ pending = false; report(); });
      }
      window.addEventListener('scroll', soon, {passive: true, capture: true});
      window.addEventListener('resize', soon);
      new MutationObserver(soon).observe(document.documentElement,
        {subtree: true, childList: true, attributes: true, attributeFilter: ['style', 'class', 'hidden', 'open']});
      document.querySelectorAll('img[data-model-src]').forEach(function(img){
        img.addEventListener('load', soon);
      });
      setInterval(report, 1000);
      report();
    })();
    """#

    private static let figureLinkScript = """
    (function(){
      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;
      if (!bridge) return;
      function figureLink(el){
        var a = el && el.closest ? el.closest('figure a[href]') : null;
        return a && a.querySelector('img') ? a : null;
      }
      function opensInteratlas(href){
        try {
          var u = new URL(href);
          if (u.protocol === 'interatlas:') return true;
          return u.hostname.toLowerCase() === 'link.augmentedtext.com'
            && u.pathname.toLowerCase().indexOf('/liquid/') !== 0;
        } catch (err) { return false; }
      }
      // A video's picture (Author's embedded YouTube or Vimeo, 3 Dec
      // 2026, Frode): clicked, it becomes the video's own player in the
      // page, at the picture's size — the address the picture links to.
      function video(href){
        var u; try { u = new URL(href); } catch (err) { return null; }
        var host = u.hostname.toLowerCase().replace(/^(www|m|music)\\./, '');
        var parts = u.pathname.split('/').filter(function(p){ return p; });
        var q = u.searchParams;
        function seconds(t){
          if (!t) return null;
          if (/^\\d+$/.test(t)) return parseInt(t, 10);
          var m = t.match(/^(?:(\\d+)h)?(?:(\\d+)m)?(?:(\\d+)s)?$/);
          if (!m) return null;
          return (+(m[1]||0))*3600 + (+(m[2]||0))*60 + (+(m[3]||0));
        }
        var hashT = (u.hash || '').replace(/^#/, '');
        var start = seconds(q.get('t') || q.get('start') || (hashT.indexOf('t=') === 0 ? hashT.slice(2) : ''));
        var ok = function(id){ return id && /^[A-Za-z0-9_-]{6,20}$/.test(id) ? id : null; };
        var id = null;
        if (host === 'youtu.be') id = ok(parts[0]);
        else if (host === 'youtube.com' || host === 'youtube-nocookie.com') {
          id = ['embed','shorts','live','v'].indexOf(parts[0]) >= 0 ? ok(parts[1]) : ok(q.get('v'));
        }
        if (id) return {site: 'YouTube',
          src: 'https://www.youtube-nocookie.com/embed/' + id + '?autoplay=1&playsinline=1&rel=0'
            + (start ? '&start=' + start : ''),
          origin: 'https://www.youtube-nocookie.com/',
          page: 'https://www.youtube.com/watch?v=' + id + (start ? '&t=' + start + 's' : '')};
        if (host === 'vimeo.com' || host.slice(-10) === '.vimeo.com') {
          var at = -1;
          for (var i = 0; i < parts.length; i++) { if (/^\\d{6,}$/.test(parts[i])) { at = i; break; } }
          if (at < 0) return null;
          var vid = parts[at];
          var h = q.get('h') || (parts[at + 1] && /^[A-Za-z0-9]+$/.test(parts[at + 1]) ? parts[at + 1] : null);
          return {site: 'Vimeo',
            src: 'https://player.vimeo.com/video/' + vid + '?autoplay=1' + (h ? '&h=' + h : '')
              + (start ? '#t=' + start + 's' : ''),
            origin: 'https://vimeo.com/',
            page: 'https://vimeo.com/' + vid + (h ? '/' + h : '')};
        }
        return null;
      }
      // The player is not an iframe in this page: YouTube refuses to play
      // inside a book's file:// page (Error 153 — no referrer; 17 Dec
      // 2026). The page keeps a black place the picture's size; the app
      // lays its own player, a page with the site's origin, over it and
      // keeps it there as the page scrolls ('videos', as 'models' does).
      var videoCount = 0, lastVideos = null, videoPending = false;
      function reportVideos(){
        var items = [];
        document.querySelectorAll('.ot-video-frame').forEach(function(el){
          var r = el.getBoundingClientRect();
          if (r.width < 4 || r.height < 4) return;
          items.push({id: el.getAttribute('data-video-id'),
            src: el.getAttribute('data-video-src'),
            origin: el.getAttribute('data-video-origin'),
            x: r.left, y: r.top, w: r.width, h: r.height});
        });
        var key = JSON.stringify(items);
        if (key === lastVideos) return;
        lastVideos = key;
        bridge.postMessage({event: 'videos', items: items});
      }
      function videosSoon(){
        if (videoPending) return;
        videoPending = true;
        requestAnimationFrame(function(){ videoPending = false; reportVideos(); });
      }
      window.addEventListener('scroll', videosSoon, {passive: true, capture: true});
      window.addEventListener('resize', videosSoon);
      new MutationObserver(function(){
        if (lastVideos && lastVideos !== '[]') videosSoon();
      }).observe(document.documentElement, {subtree: true, childList: true, attributes: true,
        attributeFilter: ['style', 'class', 'hidden', 'open']});
      setInterval(function(){ if (lastVideos !== '[]') reportVideos(); }, 1000);
      function play(a, v){
        var img = a.querySelector('img');
        var width = (img && img.clientWidth) || a.clientWidth || 640;
        var ratio = img && img.naturalWidth ? img.naturalHeight / img.naturalWidth : 9 / 16;
        var box = document.createElement('div');
        box.className = 'ot-video';
        box.style.width = width + 'px';
        var frame = document.createElement('div');
        frame.className = 'ot-video-frame';
        frame.style.height = Math.round(width * ratio) + 'px';
        frame.setAttribute('data-video-id', 'video-' + (++videoCount));
        frame.setAttribute('data-video-src', v.src);
        frame.setAttribute('data-video-origin', v.origin);
        box.appendChild(frame);
        var row = document.createElement('div');
        row.className = 'ot-video-row';
        // The site's own page, for a video that won't play embedded.
        var open = document.createElement('a');
        open.href = v.page;
        open.className = 'ot-video-open';
        open.textContent = 'Open in ' + v.site;
        row.appendChild(open);
        // The picture back, and the player gone with it.
        var close = document.createElement('button');
        close.type = 'button';
        close.className = 'ot-video-close';
        close.textContent = 'Close Video';
        close.addEventListener('click', function(e){
          e.preventDefault();
          e.stopPropagation();
          box.replaceWith(a);
          reportVideos();
        });
        row.appendChild(close);
        box.appendChild(row);
        a.replaceWith(box);
        reportVideos();
      }
      var style = document.createElement('style');
      style.textContent =
        '.ot-video{display:inline-block;max-width:100%}'
        + '.ot-video-frame{display:block;width:100%;border-radius:6px;background:#000}'
        + '.ot-video-row{display:flex;gap:14px;justify-content:center;margin-top:4px}'
        + '.ot-video-open,.ot-video-close{display:inline-block;font:12px -apple-system,system-ui,sans-serif;opacity:.7}'
        + '.ot-video-close{border:0;padding:0;background:none;color:inherit;cursor:pointer}'
        + '.ot-video-close:hover{opacity:1;text-decoration:underline}'
        + 'a.ot-figure-link{position:relative;display:inline-block;border-radius:6px;'
        + 'transition:transform .15s ease,box-shadow .15s ease;text-decoration:none}'
        + 'a.ot-figure-link img{display:block}'
        + 'a.ot-figure-link:hover,a.ot-figure-link:focus-visible{transform:translateY(-2px);'
        + 'box-shadow:0 8px 22px rgba(0,0,0,.22)}'
        + '.ot-figure-link-badge{position:absolute;right:10px;bottom:10px;padding:3px 9px;'
        + 'border-radius:999px;background:rgba(0,0,0,.62);color:#fff;'
        + 'font:600 11px -apple-system,system-ui,sans-serif;letter-spacing:.01em;'
        + 'pointer-events:none;opacity:.85;transition:opacity .15s ease}'
        + 'a.ot-figure-link:hover .ot-figure-link-badge{opacity:1}';
      document.head.appendChild(style);
      document.querySelectorAll('figure a[href]').forEach(function(a){
        if (!a.querySelector('img') || a.classList.contains('ot-figure-link')) return;
        var app = opensInteratlas(a.getAttribute('href'));
        var v = app ? null : video(a.getAttribute('href'));
        a.classList.add('ot-figure-link');
        a.setAttribute('title', app ? 'Opens in Interatlas' : v ? 'Plays here' : 'Opens link');
        var badge = document.createElement('span');
        badge.className = 'ot-figure-link-badge';
        badge.setAttribute('aria-hidden', 'true');
        badge.textContent = app ? 'Open in Interatlas' : v ? '\\u25B6 Play ' + v.site : 'Open Link';
        a.appendChild(badge);
      });
      var pending = null;
      document.addEventListener('click', function(e){
        var a = figureLink(e.target);
        if (!a) return;
        e.preventDefault();
        e.stopImmediatePropagation();
        // The second click of a double-click: the figure window has it.
        if (e.detail > 1) { clearTimeout(pending); pending = null; return; }
        var href = a.getAttribute('href');
        clearTimeout(pending);
        var v = opensInteratlas(href) ? null : video(href);
        // Keyboard activation (detail 0) opens at once.
        if (e.detail === 0) {
          if (v) play(a, v); else bridge.postMessage({event:'figurelink', href: href});
          return;
        }
        pending = setTimeout(function(){
          pending = null;
          if (v) play(a, v); else bridge.postMessage({event:'figurelink', href: href});
        }, 280);
      }, true);
      document.addEventListener('mouseover', function(e){
        var a = figureLink(e.target);
        if (!a) return;
        var figure = a.closest('figure');
        bridge.postMessage({event:'figurelinkhover',
                            href: a.getAttribute('href'),
                            key: a.getAttribute('data-citation-key') || '',
                            id: (figure && (figure.getAttribute('data-id') || figure.id)) || ''});
      }, true);
      document.addEventListener('mouseout', function(e){
        var a = figureLink(e.target);
        if (!a || (e.relatedTarget && a.contains(e.relatedTarget))) return;
        bridge.postMessage({event:'figurelinkhover', href: ''});
      }, true);
    })();
    """

    /// Locates every inline citation anchor in the document and posts their
    /// normalised document-space positions as a `citationAnchors` message.
    /// Runs once on load, then re-runs 150 ms after each scroll so the
    /// positions stay current as the user moves through the page. Also
    /// exposes `window.origamiFindCitationAnchors()` for Swift to call
    /// explicitly (e.g. after a programmatic scroll-to-fragment).
    private static let citationAnchorScript = """
    (function(){
      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;
      if (!bridge) return;

      // Recognises the same citation shapes as citationScript, plus
      // EPUB noteref anchors for foreign EPUBs.
      function isCitationAnchor(a) {
        if (!a || a.tagName !== 'A') return false;
        if (a.closest('figure') && a.querySelector('img')) return false;
        if (a.classList.contains('citation')) return true;
        if (a.getAttribute('data-citation-id')) return true;
        if (a.getAttribute('data-citation-key')) return true;
        if ((a.getAttribute('role') || '').indexOf('doc-biblioref') >= 0) return true;
        if ((a.getAttribute('epub:type') || '').indexOf('biblioref') >= 0) return true;
        return false;
      }

      function scan() {
        var docW = document.documentElement.scrollWidth;
        var docH = document.documentElement.scrollHeight;
        if (!docW || !docH) return;
        var vW = window.innerWidth, vH = window.innerHeight;
        var sX = window.scrollX,   sY = window.scrollY;
        var all = document.querySelectorAll('a');
        var seen = [];
        var results = [];
        for (var i = 0; i < all.length; i++) {
          var a = all[i];
          if (!isCitationAnchor(a) || seen.indexOf(a) >= 0) continue;
          seen.push(a);
          var r = a.getBoundingClientRect();
          var cx = r.left + r.width  / 2;
          var cy = r.top  + r.height / 2;
          results.push({
            id:   a.getAttribute('data-citation-id')
                  || a.getAttribute('data-citation-key')
                  || (a.getAttribute('href') || '').replace(/^#/, ''),
            ref:  a.getAttribute('data-origami-ref') || '',
            href: (a.getAttribute('href') || '').replace(/^#/, ''),
            nx:   (cx + sX) / docW,
            ny:   (cy + sY) / docH,
            inView: r.bottom > 0 && r.top < vH && r.right > 0 && r.left < vW
          });
        }
        bridge.postMessage({event: 'citationAnchors', anchors: results});
      }

      var scrollTimer;
      window.addEventListener('scroll', function() {
        clearTimeout(scrollTimer);
        scrollTimer = setTimeout(scan, 150);
      }, {passive: true});

      window.origamiFindCitationAnchors = scan;
      scan();
    })();
    """

    /// A jump link whose target is a figure shows the image in place —
    /// the whole point is seeing it BEFORE reading further — instead of
    /// scrolling away; every other in-document jump keeps the anchor's
    /// own navigation. Registers before the bridge so the click never
    /// doubles as a Step 0 activation.
    private static let figureJumpScript = """
    (function(){
      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;
      if (!bridge) return;
      document.addEventListener('click', function(e){
        var a = e.target.closest ? e.target.closest('a.ot-jump') : null;
        if (!a) return;
        var id = (a.getAttribute('href') || '').replace(/^#/, '');
        var target = id ? document.getElementById(id) : null;
        if (!target) return;
        var figure = target.closest ? target.closest('figure') : null;
        if (!figure && target.tagName !== 'FIGURE') return;
        e.preventDefault();
        e.stopImmediatePropagation();
        bridge.postMessage({event:'figurejump',
                            targetID: a.getAttribute('data-target-id') || ''});
      }, true);
      // A double-click on any image lifts it into the same window.
      document.addEventListener('dblclick', function(e){
        var img = e.target.closest ? e.target.closest('figure img, figure') : null;
        if (!img) return;
        var figure = img.closest('figure');
        if (!figure) return;
        // Profile 1.0 books carry the figure's id as its element id;
        // the older exports as data-id.
        var id = figure.getAttribute('data-id') || figure.id;
        if (!id) return;
        e.preventDefault();
        e.stopImmediatePropagation();
        bridge.postMessage({event:'figurejump', targetID: id});
      }, true);
    })();
    """

    /// The endnote daggers, made stretchtext: a click unfolds the note
    /// in place, a second click (on mark or words) folds it back —
    /// never a jump to the appendix (or, worse, a navigation off to
    /// the backmatter chapter). The closed mark follows the reader's
    /// Notes style: the page's own printed mark (the superscript
    /// number — the default), or the format's `[]` fold, which opens as
    /// `[` words `]`. The words come from Swift (`origamiInsertEndnote`),
    /// which finds the note by its id in any of the book's chapters.
    /// Re-running the script only re-applies the marks
    /// (`origamiSetNoteFolds`) — the click listener registers once.
    private static func endnoteScript(foldMarks: Bool,
                                      popups: Bool = ReaderNoteStyle.opensAsPopup) -> String {
    """
    (function(){
      if (window.origamiSetNoteFolds) { window.origamiSetNoteFolds(\(foldMarks), \(popups)); return; }
      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;

      var style = document.getElementById('origami-endnote-style') || document.createElement('style');
      style.id = 'origami-endnote-style';
      style.textContent =
        'a.origami-note-fold{text-decoration:none;cursor:pointer;opacity:0.7;font-style:normal;}'
        + 'a.origami-note-fold:hover{opacity:1;}'
        + 'a.origami-note-fold.open{opacity:1;}'
        + '.origami-note-inline{font-style:italic;cursor:pointer;}'
        + '.origami-note-inline::after{content:"]";font-style:normal;}'
        + '.origami-note-bracketed::before{content:" [";font-style:normal;}';
      (document.head || document.documentElement).appendChild(style);

      function isDagger(a){
        if (!a) return false;
        if (a.classList && a.classList.contains('ot-inline-note')) return true;
        if ((a.getAttribute('role') || '').indexOf('doc-noteref') >= 0) return true;
        if ((a.getAttribute('epub:type') || '').indexOf('noteref') >= 0) return true;
        return false;
      }

      var foldMarks = \(foldMarks);
      var popups = \(popups);
      // With popups, the book's own footnote boxes leave the flow: the
      // note is read where its mark is.
      function hideFootnoteAsides(){
        Array.prototype.forEach.call(document.querySelectorAll('aside'), function(aside){
          var kind = (aside.getAttribute('epub:type') || '') + ' ' + (aside.getAttribute('role') || '');
          if (/(^|\\s)(footnote|doc-footnote)(\\s|$)/.test(kind)) {
            aside.style.display = popups ? 'none' : '';
          }
        });
      }
      // Closed marks in the chosen style: the fold's [] — the note as
      // an offer to stretch the text — or the page's own printed mark.
      function applyMarks(){
        var daggers = document.querySelectorAll('a');
        Array.prototype.forEach.call(daggers, function(a){
          if (!isDagger(a)) return;
          a.classList.add('origami-note-fold');
          if (a.dataset.otNoteMark === undefined) a.dataset.otNoteMark = a.innerHTML;
          if (!a.classList.contains('open')) {
            if (foldMarks) { a.textContent = '[]'; }
            else { a.innerHTML = a.dataset.otNoteMark; }
          }
        });
      }
      window.origamiSetNoteFolds = function(f, p){
        foldMarks = f;
        if (p !== undefined) popups = p;
        applyMarks();
        hideFootnoteAsides();
      };
      applyMarks();
      hideFootnoteAsides();

      function fold(a){
        var open = a.nextElementSibling;
        if (open && open.classList && open.classList.contains('origami-note-inline')) {
          open.remove();
        }
        if (foldMarks) { a.textContent = '[]'; }
        else { a.innerHTML = a.dataset.otNoteMark || a.innerHTML; }
        a.classList.remove('open');
      }

      var pending = {};
      var counter = 0;
      document.addEventListener('click', function(e){
        // A click anywhere in the unfolded words folds them back.
        var span = e.target.closest ? e.target.closest('.origami-note-inline') : null;
        if (span) {
          e.preventDefault();
          e.stopImmediatePropagation();
          var anchor = span.previousElementSibling;
          if (anchor && isDagger(anchor)) { fold(anchor); } else { span.remove(); }
          return;
        }
        var a = e.target.closest ? e.target.closest('a') : null;
        if (!isDagger(a)) return;
        e.preventDefault();
        e.stopImmediatePropagation();
        if (a.classList.contains('open')) {
          fold(a);   // a second click folds the note back
          return;
        }
        if (!bridge) return;
        if (popups && !foldMarks) {
          // A popup over the page, beside the mark.
          var r = a.getBoundingClientRect();
          bridge.postMessage({event:'endnote', href: a.getAttribute('href') || '',
                              popup: true, x: r.left + r.width / 2, y: r.bottom});
          return;
        }
        counter += 1;
        var reqId = 'note' + counter;
        pending[reqId] = a;
        bridge.postMessage({event:'endnote', href: a.getAttribute('href') || '', reqId: reqId});
      }, true);

      window.origamiInsertEndnote = function(reqId, text){
        var a = pending[reqId];
        delete pending[reqId];
        if (!a) return;
        if (a.dataset.otNoteMark === undefined) a.dataset.otNoteMark = a.innerHTML;
        var span = document.createElement('span');
        span.textContent = text;
        if (foldMarks) {
          // Open: the anchor is the [ to the left of the stretched
          // text; the words follow, ] closing them.
          a.textContent = '[';
          span.className = 'origami-note-inline';
        } else {
          // The printed mark stays; the words follow in [brackets].
          span.className = 'origami-note-inline origami-note-bracketed';
        }
        a.classList.add('open');
        a.insertAdjacentElement('afterend', span);
      };
    })();
    """
    }

    /// Author's stretchtext (§ "Do Not Expand ››"): a contracted span ships
    /// as an `a.ot-stretchtext` marker in the running text plus a hidden
    /// `aside.ot-stretchtext-content` directly after the enclosing block.
    /// This script makes the marker a live toggle: click (or Space/Enter —
    /// the anchor is `role="button"`) unfolds the aside in place with a
    /// brief fade and swaps the glyph `››` → `‹‹`; again folds it back.
    /// The document is never modified — the `hidden` attribute is the only
    /// state, per-session. `origamiRevealStretchtext(id)` is the shared
    /// unfold-before-landing helper: in-page links (footnote back-refs) and
    /// fragment arrivals whose target sits inside a collapsed region expand
    /// it first, and a future search lands hits the same way. It must run
    /// before the Step 0 bridge so a marker click is a toggle, not an
    /// element activation.
    private static let stretchtextScript = """
    (function(){
      if (!document.querySelector('a.ot-stretchtext')) return;

      // Fallback styling, in case the package's origami.css is absent.
      // `[hidden]` presence is the contract — the exporter writes
      // hidden="hidden", and non-Origami readers show just the marker.
      var style = document.getElementById('origami-stretchtext-style') || document.createElement('style');
      style.id = 'origami-stretchtext-style';
      style.textContent =
        'a.ot-stretchtext{text-decoration:none;cursor:pointer;opacity:0.7;}'
        + 'a.ot-stretchtext:hover{opacity:1;}'
        + 'a.ot-stretchtext[aria-expanded="true"]{opacity:1;}'
        + 'aside.ot-stretchtext-content{margin:0.5em 0 0.5em 1em;border-left:2px solid;padding-left:0.75em;}'
        + 'aside.ot-stretchtext-content[hidden]{display:none;}';
      (document.head || document.documentElement).appendChild(style);

      function asideFor(a){
        var id = a.getAttribute('aria-controls')
          || (a.getAttribute('href') || '').replace(/^#/, '');
        return id ? document.getElementById(id) : null;
      }
      function anchorFor(aside){
        return document.querySelector('a.ot-stretchtext[aria-controls="' + aside.id + '"]')
          || document.querySelector('a.ot-stretchtext[href="#' + aside.id + '"]');
      }
      function expand(a, aside){
        if (!aside.hasAttribute('hidden')) return;
        aside.removeAttribute('hidden');
        if (a) {
          // Keep the original marker text (image contractions read
          // "‹‹ ImageName ››", not just "››") to restore on collapse.
          a.dataset.otMarker = a.textContent;
          a.textContent = '‹‹';
          a.setAttribute('aria-expanded', 'true');
        }
        aside.style.opacity = '0';
        aside.style.transition = 'opacity 0.18s ease-out';
        requestAnimationFrame(function(){ aside.style.opacity = '1'; });
        setTimeout(function(){ aside.style.transition = ''; aside.style.opacity = ''; }, 250);
      }
      function collapse(a, aside){
        if (aside.hasAttribute('hidden')) return;
        aside.setAttribute('hidden', 'hidden');
        if (a) {
          a.textContent = a.dataset.otMarker || '››';
          a.setAttribute('aria-expanded', 'false');
        }
      }
      // Unfolds the collapsed region containing the element with `id` (or
      // `data-id` id), so navigation and search never land on a hidden
      // target. True when something was expanded.
      window.origamiRevealStretchtext = function(id){
        var el = document.getElementById(id) || document.querySelector('[data-id="' + id + '"]');
        if (!el) return false;
        var aside = el.closest('aside.ot-stretchtext-content');
        if (!aside || !aside.hasAttribute('hidden')) return false;
        expand(anchorFor(aside), aside);
        return true;
      };

      document.addEventListener('click', function(e){
        var a = e.target.closest ? e.target.closest('a.ot-stretchtext') : null;
        if (a) {
          // A toggle, never a navigation — and never a Step 0 activation.
          e.preventDefault();
          e.stopImmediatePropagation();
          var aside = asideFor(a);
          if (!aside) return;
          if (aside.hasAttribute('hidden')) expand(a, aside); else collapse(a, aside);
          return;
        }
        // Any in-page link whose target sits inside a collapsed region
        // (footnote back-references): unfold first, then let the default
        // jump land on a now-visible target.
        var link = e.target.closest ? e.target.closest('a[href^="#"]') : null;
        if (link) window.origamiRevealStretchtext(link.getAttribute('href').slice(1));
      }, true);

      // Space activates the marker, per role="button" (Enter already
      // produces a click on an anchor, so only Space needs help).
      document.addEventListener('keydown', function(e){
        if (e.key !== ' ' && e.key !== 'Spacebar') return;
        var a = e.target.closest ? e.target.closest('a.ot-stretchtext') : null;
        if (!a) return;
        e.preventDefault();
        e.stopImmediatePropagation();
        a.click();
      }, true);
    })();
    """

    /// The Step 0 bridge. One delegated click listener classifies the
    /// nearest semantic ancestor by the format's own markup and posts its
    /// kind + id to Swift; a mouseup listener reports any non-empty text
    /// selection. This is the substrate the reader's real interactions
    /// (view specification, stretchtext, select-and-act) will be built on.
    private static let bridgeScript = """
    (function(){
      function classify(el){
        while (el && el !== document.body) {
          var tag = el.tagName ? el.tagName.toLowerCase() : '';
          if (tag === 'math' && el.id) return {kind:'equation', id:el.id};
          if (tag === 'a' && (el.className || '').indexOf('citation') >= 0)
            return {kind:'citation', id: el.getAttribute('data-origami-ref')
              || el.getAttribute('data-citation-id') || el.id || ''};
          // dfn (glossary terms) intentionally not classified: terms read
          // as plain text — the definition is reached by selecting the
          // words and choosing Show Definition, never by a link-like click.
          if (/^h[1-6]$/.test(tag) && el.id) return {kind:'heading', id: el.id};
          if ((tag === 'p' || tag === 'li') && el.id) return {kind:'paragraph', id: el.id};
          el = el.parentElement;
        }
        return null;
      }
      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;
      if (!bridge) return;
      document.addEventListener('click', function(e){
        // The click that ends a selection is the selection's, not the
        // paragraph's: no note for it (9 Dec 2026 — the note redrew the
        // window as the selection sphere was showing).
        var s = window.getSelection ? window.getSelection() : null;
        if (s && !s.isCollapsed && String(s).trim()) return;
        var info = classify(e.target);
        if (!info) return;
        var text = (e.target.textContent || '').trim().slice(0, 200);
        bridge.postMessage({event:'activate', kind:info.kind, id:info.id, text:text});
      }, true);
      // The print pages' break markers, found once (9 Dec 2026, Frode: the
      // selection sphere was slow to come — every release searched every
      // element of the whole book for them); found again only if the page
      // has grown since.
      var pageBreaks = null, pageBreaksFor = -1;
      function findPageBreaks() {
        var all = document.getElementsByTagName('*');
        if (pageBreaks && pageBreaksFor === all.length) return pageBreaks;
        pageBreaks = Array.prototype.filter.call(all, function(e){
          return /(^|\\s)pagebreak(\\s|$)/.test(e.getAttribute('epub:type') || '')
            || e.getAttribute('role') === 'doc-pagebreak';
        });
        pageBreaksFor = all.length;
        return pageBreaks;
      }
      // Found while the reader settles in, not when they first select.
      setTimeout(findPageBreaks, 1200);
      // Where the hand let go, in the page's own coordinates, so the dot
      // stays by it as the page scrolls.
      var dotAnchor = null;
      document.addEventListener('mouseup', function(e){
        // Report every mouseup, empty included, so the native "Copy as
        // Quote" item appears only while text is actually selected. A real
        // selection also carries its anchoring ladder: the enclosing
        // element's stable id and up to 32 characters of context either
        // side — what a highlight or comment is anchored to.
        var sel = window.getSelection ? window.getSelection() : null;
        var raw = sel ? String(sel) : '';
        var info = {event:'selection', text: raw.trim().slice(0, 500),
                    fragment:'', prefix:'', suffix:''};
        if (sel && !sel.isCollapsed && raw) {
          var node = sel.anchorNode;
          var el = node ? (node.nodeType === 1 ? node : node.parentElement) : null;
          var host = el && el.closest ? el.closest('[data-id], [id]') : null;
          if (host) info.fragment = host.getAttribute('data-id') || host.id || '';
          // The print page: the last page-break marker before the words.
          var anchorNode = sel.anchorNode;
          var breaks = findPageBreaks();
          for (var b = breaks.length - 1; b >= 0; b--) {
            if (breaks[b].compareDocumentPosition(anchorNode) & Node.DOCUMENT_POSITION_FOLLOWING) {
              var pb = breaks[b];
              info.page = pb.getAttribute('title') || pb.getAttribute('aria-label')
                || (pb.textContent || '').trim() || '';
              break;
            }
          }
          // Words inside a glossary link: where the link leads, so Show
          // Definition follows the author's link, not the words alone.
          var gloss = el && el.closest ? el.closest('a[href*="#"]') : null;
          if (gloss && ((gloss.getAttribute('role') || '').indexOf('doc-glossref') >= 0
                        || (gloss.getAttribute('epub:type') || '').indexOf('glossref') >= 0)) {
            var href = gloss.getAttribute('href');
            info.glossary = href.slice(href.lastIndexOf('#') + 1);
          }
          // The words either side, from the paragraph that holds the
          // selection — not the whole chapter or book when the nearest
          // element with an id is the chapter itself.
          var block = el && el.closest
            ? el.closest('p, li, h1, h2, h3, h4, h5, h6, blockquote, dd, dt, td, th, figcaption, pre') : null;
          var context = block ? (block.textContent || '') : '';
          if (!block || context.indexOf(raw) < 0) {
            context = (host || document.body || {textContent:''}).textContent || '';
          }
          var at = context.indexOf(raw);
          if (at >= 0) {
            info.prefix = context.slice(Math.max(0, at - 32), at);
            info.suffix = context.slice(at + raw.length, at + raw.length + 32);
          }
          // The selection dot stands where the hand let go of the drag
          // or the double click — where the finger already is.
          info.x = e.clientX; info.y = e.clientY;
          dotAnchor = {x: e.clientX + window.scrollX, y: e.clientY + window.scrollY};
        } else {
          dotAnchor = null;
        }
        bridge.postMessage(info);
      }, false);
      function selectionEnd(sel) {
        if (!sel || sel.isCollapsed || !sel.rangeCount) return null;
        var rects = sel.getRangeAt(0).getClientRects();
        var last = rects.length ? rects[rects.length - 1] : sel.getRangeAt(0).getBoundingClientRect();
        return last ? {x: last.right, y: last.bottom} : null;
      }
      // The dot follows its words as the page scrolls.
      var dotFrame = false;
      window.addEventListener('scroll', function(){
        if (dotFrame) return;
        dotFrame = true;
        requestAnimationFrame(function(){
          dotFrame = false;
          var sel = window.getSelection ? window.getSelection() : null;
          if (!dotAnchor || !sel || sel.isCollapsed) return;
          bridge.postMessage({event:'selectionMoved',
                              x: dotAnchor.x - window.scrollX, y: dotAnchor.y - window.scrollY});
        });
      }, {passive: true});
    })();
    """

    /// The annotation painter. `origamiPaintAnnotations(list)` resolves each
    /// annotation with the format's anchoring ladder — the stable element id
    /// first, the exact words within it, a document-wide text search as the
    /// re-anchoring fallback — and paints matches with the CSS Custom
    /// Highlight API, so the page's DOM is never modified. A click on a
    /// painted range reports the annotation to Swift (its popover); the
    /// listener registers before the Step 0 bridge's, so the click never
    /// doubles as an element activation.
    private static let annotationScript = """
    (function(){
      var style = document.getElementById('origami-annotation-style') || document.createElement('style');
      style.id = 'origami-annotation-style';
      (document.head || document.documentElement).appendChild(style);

      var painted = [];

      // The exact words within a container, found across its text nodes
      // (formatting splits them), case-insensitively — the format's span rule.
      function findRange(container, exact){
        if (!container || !exact) return null;
        var walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT);
        var nodes = [], full = '';
        while (walker.nextNode()) {
          nodes.push({node: walker.currentNode, start: full.length});
          full += walker.currentNode.data;
        }
        var at = full.toLowerCase().indexOf(exact.toLowerCase());
        if (at < 0) return null;
        var end = at + exact.length;
        var range = document.createRange();
        var started = false;
        for (var i = 0; i < nodes.length; i++) {
          var n = nodes[i], len = n.node.data.length;
          if (!started && at >= n.start && at <= n.start + len) {
            range.setStart(n.node, at - n.start);
            started = true;
          }
          if (started && end >= n.start && end <= n.start + len) {
            range.setEnd(n.node, end - n.start);
            return range.collapsed ? null : range;
          }
        }
        return null;
      }

      window.origamiPaintAnnotations = function(list){
        if (typeof Highlight === 'undefined' || !CSS.highlights) return;
        painted = [];
        // The annotated words take their kind's colour in the type
        // itself — one highlight group per colour (and one more for
        // strikethrough), styled as it arrives from Settings.
        var groups = {}, rules = '';
        (list || []).forEach(function(a){
          // A native-mode address is path#id: take the id, and only when
          // the path names the page on show — another document's element
          // may share the id.
          var frag = a.fragment || '', cut = frag.lastIndexOf('#');
          if (cut >= 0) {
            var file = frag.slice(0, cut).split('/').pop();
            var shown = decodeURIComponent(location.pathname.split('/').pop());
            frag = (!file || shown === decodeURIComponent(file))
              ? frag.slice(cut + 1) : '';
          }
          var host = frag
            ? (document.getElementById(frag)
               || document.querySelector('[data-id="' + frag + '"]'))
            : null;
          // The ladder: words in their element, words anywhere, whole
          // element when the words are gone — degrade, never break.
          var range = findRange(host, a.exact)
            || findRange(document.body, a.exact);
          if (!range && host) {
            // The words are gone, so the whole element would take the
            // ink. Never for a comment on a heading: that turns the
            // section's name yellow, which reads as a marking OF the
            // heading. Those comments stand as slips over the page
            // instead (EPUBReaderScreen.commentSlipsLayer), and this
            // guard holds even for an anchor Swift could not match.
            if (a.kind === 'comment' && /^H[1-6]$/.test(host.tagName)) return;
            range = document.createRange();
            range.selectNodeContents(host);
          }
          if (!range) return;
          var color = a.color || 'E8C51D';
          var key = 'origami-k' + color + (a.strike ? '-s' : '');
          if (!groups[key]) {
            groups[key] = new Highlight();
            rules += '::highlight(' + key + '){'
              + (a.strike
                 ? 'text-decoration:line-through;text-decoration-color:#' + color + ';'
                 : 'color:#' + color + ';')
              + '}';
          }
          groups[key].add(range);
          painted.push({id: a.id, kind: a.kind, note: a.note || '', range: range});
        });
        CSS.highlights.clear();
        Object.keys(groups).forEach(function(key){
          CSS.highlights.set(key, groups[key]);
        });
        style.textContent = rules;
      };

      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;
      document.addEventListener('click', function(e){
        if (!bridge || !painted.length || !document.caretRangeFromPoint) return;
        // A click that is really a selection gesture is not an annotation tap.
        var sel = window.getSelection ? window.getSelection() : null;
        if (sel && !sel.isCollapsed) return;
        var caret = document.caretRangeFromPoint(e.clientX, e.clientY);
        if (!caret) return;
        for (var i = 0; i < painted.length; i++) {
          var p = painted[i];
          try {
            if (p.range.comparePoint(caret.startContainer, caret.startOffset) === 0) {
              e.preventDefault();
              e.stopImmediatePropagation();
              bridge.postMessage({event:'annotation', id: p.id, kind: p.kind,
                                  note: p.note, x: e.clientX, y: e.clientY});
              return;
            }
          } catch (err) {}
        }
      }, true);
    })();
    """

    /// The reading-position feed: reports the page's scroll fraction
    /// (throttled) so the reader can reopen where it left off, and the
    /// restore half, `origamiScrollToFraction`. A spliced book (its
    /// chapters `section.origami-chapter`) reports the chapter at the
    /// window's top and the fraction through that chapter, and restores
    /// with `origamiScrollToChapter(n, f)`.
    private static let progressScript = """
    (function(){
      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;
      window.origamiScrollToFraction = function(f){
        var h = document.documentElement.scrollHeight - window.innerHeight;
        window.scrollTo(0, Math.max(0, h * f));
      };
      function sections(){
        return document.querySelectorAll('section.origami-chapter');
      }
      function span(section){
        var top = section.getBoundingClientRect().top + window.scrollY;
        return {top: top, room: Math.max(section.offsetHeight - window.innerHeight, 0)};
      }
      window.origamiScrollToChapter = function(n, f){
        var section = document.getElementById('origami-chapter-' + n);
        if (!section) { window.origamiScrollToFraction(f); return; }
        var landed = -1;
        function land(){
          var s = span(section);
          window.scrollTo(0, Math.max(0, s.top + s.room * f));
          landed = window.scrollY;
        }
        land();
        // Images and fonts above settle after the first landing — landed
        // again only if the reader has not moved on meanwhile.
        if (f > 0 || n > 0) setTimeout(function(){
          if (Math.abs(window.scrollY - landed) < 2) land();
        }, 400);
      };
      // The chapter at the window's top, and how far through it.
      window.origamiChapterInView = function(){
        var all = sections();
        if (!all.length) return null;
        var pick = all[0];
        for (var i = 0; i < all.length; i++) {
          if (all[i].getBoundingClientRect().top <= 1) pick = all[i]; else break;
        }
        var s = span(pick);
        var f = s.room > 0 ? (window.scrollY - s.top) / s.room : 0;
        return {chapter: Number(pick.dataset.chapter), fraction: Math.max(0, Math.min(1, f))};
      };
      if (!bridge) return;
      var timer = null;
      window.addEventListener('scroll', function(){
        if (timer) return;
        timer = setTimeout(function(){
          timer = null;
          var place = window.origamiChapterInView();
          if (place) {
            bridge.postMessage({event:'progress', fraction: place.fraction, chapter: place.chapter});
            return;
          }
          var h = document.documentElement.scrollHeight - window.innerHeight;
          var f = h > 0 ? (window.scrollY / h) : 0;
          bridge.postMessage({event:'progress', fraction: Math.max(0, Math.min(1, f))});
        }, 400);
      }, {passive: true});
    })();
    """

    /// The chapters the package marks `linear="no"` — the importer puts
    /// them after the reading order — by index into `chapters`.
    static func nonLinearChapters(_ chapters: [URL], base: URL) -> Set<Int> {
        let containerURL = base.appendingPathComponent("META-INF/container.xml")
        guard let container = try? String(contentsOf: containerURL, encoding: .utf8),
              let pathMatch = container.firstMatch(of: /full-path="([^"]+)"/) else { return [] }
        let opfURL = base.appendingPathComponent(String(pathMatch.1))
        guard let opf = try? String(contentsOf: opfURL, encoding: .utf8) else { return [] }
        let folder = opfURL.deletingLastPathComponent()
        var hrefByID: [String: String] = [:]
        for item in opf.matches(of: /<item\s[^>]*>/) {
            let tag = String(item.0)
            guard let id = tag.firstMatch(of: /\sid="([^"]+)"/),
                  let href = tag.firstMatch(of: /href="([^"]+)"/) else { continue }
            hrefByID[String(id.1)] = String(href.1)
        }
        var paths = Set<String>()
        for itemref in opf.matches(of: /<itemref\b[^>]*>/) {
            let tag = String(itemref.0)
            guard tag.contains("linear=\"no\"") || tag.contains("linear='no'"),
                  let idref = tag.firstMatch(of: /idref=["']([^"']+)/),
                  let href = hrefByID[String(idref.1)] else { continue }
            let decoded = href.removingPercentEncoding ?? href
            paths.insert(folder.appendingPathComponent(decoded).standardizedFileURL.path)
        }
        return Set(chapters.indices.filter { paths.contains(chapters[$0].standardizedFileURL.path) })
    }

    /// The rest of a chaptered book spliced into its first chapter's page,
    /// run at document end before every other reader script. The page's
    /// own body becomes `section#origami-chapter-0`; each later chapter
    /// is parsed and appended as its own section, its body's class and
    /// language carried over, its stylesheets added once each (before
    /// the theme, which moves itself last). Relative addresses resolve
    /// against the chapter's own file, and links to a chapter of the book
    /// become in-page jumps: to the element, or the chapter's top.
    static func spliceScript(chapters: [URL], base: URL) -> String? {
        guard chapters.count > 1 else { return nil }
        let aside = nonLinearChapters(chapters, base: base)
        let rest: [[String: Any]] = chapters.enumerated().dropFirst().map { index, url in
            let text = (try? Data(contentsOf: url)).map(OrigamiEPUBImporter.decodedText) ?? ""
            let ext = url.pathExtension.lowercased()
            return ["i": index, "url": url.absoluteString, "html": text,
                    "xml": ext == "xhtml" || ext == "xml", "aside": aside.contains(index)]
        }
        let paths = chapters.map(\.absoluteString)
        guard let restData = try? JSONSerialization.data(withJSONObject: rest),
              let pathData = try? JSONSerialization.data(withJSONObject: paths),
              var restJSON = String(data: restData, encoding: .utf8),
              let pathJSON = String(data: pathData, encoding: .utf8) else { return nil }
        restJSON = restJSON.replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return """
        (function(){
          if (!document.body || document.getElementById('origami-chapter-0')) return;
          var rest = \(restJSON);
          var files = \(pathJSON).map(function(u){ return new URL(u).pathname; });
          var head = document.head || document.documentElement;
          var sheets = new Set(), styles = new Set();
          document.querySelectorAll('link[rel~="stylesheet"]').forEach(function(l){ sheets.add(l.href); });
          document.querySelectorAll('style').forEach(function(s){ styles.add(s.textContent); });
          // Addresses resolved against the chapter's own file; a link
          // into the book becomes a jump on this one page.
          function rebase(root, base){
            function resolve(value){
              if (!value || value.charAt(0) === '#' || /^(data|blob|javascript|mailto):/i.test(value)) return value;
              var url;
              try { url = new URL(value, base); } catch (e) { return value; }
              if (url.protocol === 'file:') {
                var chapter = files.indexOf(url.pathname);
                if (chapter >= 0) {
                  return url.hash && url.hash.length > 1 ? url.hash : '#origami-chapter-' + chapter;
                }
              }
              return url.href;
            }
            root.querySelectorAll('[src],[href],[poster]').forEach(function(el){
              ['src', 'href', 'poster'].forEach(function(name){
                if (el.hasAttribute(name)) el.setAttribute(name, resolve(el.getAttribute(name)));
              });
            });
            root.querySelectorAll('[srcset]').forEach(function(el){
              el.setAttribute('srcset', el.getAttribute('srcset').split(',').map(function(part){
                var bits = part.trim().split(/\\s+/);
                bits[0] = resolve(bits[0]);
                return bits.join(' ');
              }).join(', '));
            });
            var xlink = 'http://www.w3.org/1999/xlink';
            root.querySelectorAll('image, use').forEach(function(el){
              var v = el.getAttributeNS(xlink, 'href');
              if (v) el.setAttributeNS(xlink, 'xlink:href', resolve(v));
            });
          }
          function section(n, body, lang){
            var s = document.createElement('section');
            s.className = 'origami-chapter';
            s.id = 'origami-chapter-' + n;
            s.dataset.chapter = String(n);
            if (body.getAttribute('class')) s.setAttribute('class', 'origami-chapter ' + body.getAttribute('class'));
            if (lang) s.setAttribute('lang', lang);
            if (body.getAttribute('dir')) s.setAttribute('dir', body.getAttribute('dir'));
            return s;
          }
          // The page's own chapter, wrapped like the rest.
          var first = section(0, document.body, null);
          document.body.removeAttribute('class');
          while (document.body.firstChild) first.appendChild(document.body.firstChild);
          document.body.appendChild(first);
          rebase(first, document.baseURI);
          rest.forEach(function(c){
            var parser = new DOMParser();
            var doc = c.xml ? parser.parseFromString(c.html, 'application/xhtml+xml') : null;
            if (!doc || doc.getElementsByTagName('parsererror').length) {
              doc = parser.parseFromString(c.html, 'text/html');
            }
            if (!doc.body) return;
            doc.querySelectorAll('link[rel~="stylesheet"]').forEach(function(l){
              var href;
              try { href = new URL(l.getAttribute('href'), c.url).href; } catch (e) { return; }
              if (sheets.has(href)) return;
              sheets.add(href);
              var link = document.createElement('link');
              link.rel = 'stylesheet';
              link.href = href;
              head.appendChild(link);
            });
            doc.querySelectorAll('head style').forEach(function(st){
              if (styles.has(st.textContent)) return;
              styles.add(st.textContent);
              var style = document.createElement('style');
              style.textContent = st.textContent;
              head.appendChild(style);
            });
            // Scripts never run from a spliced chapter.
            doc.body.querySelectorAll('script').forEach(function(s){ s.remove(); });
            var lang = doc.documentElement.getAttribute('lang')
              || doc.documentElement.getAttribute('xml:lang');
            var s = section(c.i, doc.body, lang);
            // A linear="no" page (a cover, a pop-up) stands after the
            // reading order, reachable by its links but never a stop for
            // the arrow keys — the cover's title is no next heading.
            if (c.aside) s.setAttribute('data-origami-aside', '');
            Array.prototype.forEach.call(doc.body.childNodes, function(node){
              s.appendChild(document.importNode(node, true));
            });
            rebase(s, c.url);
            document.body.appendChild(s);
          });
        })();
        """
    }

    /// The quote-link enhancer. Every `origamitext://` anchor is a live link
    /// (a solid-underlined `(Author, Year)` — clicking it opens the target,
    /// handled by the navigation delegate) followed by a `[]` control that
    /// unfurls the quoted source *inline*, stretchtext-style, between the
    /// brackets. `origamiInsertTransclusion` is the callback Swift evaluates
    /// with the resolved passage.
    private static let quoteLinkScript = """
    (function(){
      var bridge = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.origami;

      var style = document.getElementById('origami-quote-style') || document.createElement('style');
      style.id = 'origami-quote-style';
      style.textContent =
        'a.origami-quote{text-decoration:none;cursor:pointer;}'
        + 'a.origami-quote:hover{text-decoration:underline;}'
        + '.origami-stretch{cursor:pointer;opacity:0.7;font-style:normal;}'
        + '.origami-stretch::before{content:"[";font-style:normal;}'
        + '.origami-stretch::after{content:"]";font-style:normal;}'
        + '.origami-stretch.expanded{opacity:1;font-style:italic;}';
      (document.head || document.documentElement).appendChild(style);

      var decorated = 0;
      // One quote link made live: the class, and its [] control.
      function decorate(a){
        var i = decorated++;
        a.classList.add('origami-quote');
        a.setAttribute('data-oq', i);
        // The stretchtext control: renders as "[]" collapsed, "[source]" open.
        var stretch = document.createElement('span');
        stretch.className = 'origami-stretch';
        stretch.setAttribute('data-oq', i);
        stretch.setAttribute('role', 'button');
        stretch.title = 'Show the quoted source';
        stretch.addEventListener('click', function(e){
          e.preventDefault(); e.stopPropagation();
          if (stretch.classList.contains('expanded')) {
            stretch.classList.remove('expanded');
            stretch.textContent = '';
            return;
          }
          var cached = stretch.getAttribute('data-text');
          if (cached !== null) {
            stretch.textContent = cached;
            stretch.classList.add('expanded');
          } else if (bridge) {
            bridge.postMessage({event:'transclude', href:a.getAttribute('href'), reqId:'oq' + i});
          }
        });
        a.insertAdjacentElement('afterend', stretch);
      }
      Array.prototype.forEach.call(
        document.querySelectorAll('a[href^="origamitext://"]'), decorate);

      // The semantic record's links (§9.6) — a 1.0 book's durable quote
      // links, which its pages show only as citations. Each one's quoted
      // words in the linking element become the link; words that cannot
      // be found get an arrow at the element's end. An address naming
      // another document of the book finds nothing on this page.
      window.origamiApplyQuoteLinks = function(list){
        (list || []).forEach(function(q){
          var frag = q.from || '', cut = frag.lastIndexOf('#');
          if (cut >= 0) {
            var file = frag.slice(0, cut).split('/').pop();
            var shown = decodeURIComponent(location.pathname.split('/').pop());
            frag = (!file || shown === decodeURIComponent(file)) ? frag.slice(cut + 1) : '';
          }
          var el = frag ? document.getElementById(frag) : null;
          if (!el) return;
          var already = false;
          el.querySelectorAll('a[href]').forEach(function(x){
            if (x.getAttribute('href') === q.url) already = true;
          });
          if (already) return;
          var a = document.createElement('a');
          a.setAttribute('href', q.url);
          var walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
          var node, at = -1;
          while (q.quoted && (node = walker.nextNode())) {
            if (node.parentElement && node.parentElement.closest('a')) continue;
            at = node.nodeValue.indexOf(q.quoted);
            if (at >= 0) break;
          }
          if (node && at >= 0) {
            var range = document.createRange();
            range.setStart(node, at);
            range.setEnd(node, at + q.quoted.length);
            range.surroundContents(a);
          } else {
            a.textContent = ' \\u2197';
            el.appendChild(a);
          }
          decorate(a);
        });
      };

      // Cited here: a quiet mark in the right margin of each passage the
      // library cites — a click asks Swift for the list.
      window.origamiMarkCitedHere = function(counts){
        var css = document.getElementById('origami-cited-style');
        if (!css) {
          css = document.createElement('style');
          css.id = 'origami-cited-style';
          css.textContent = '.origami-cited{float:right;margin-right:-3.6em;margin-left:0.6em;'
            + 'font:600 0.72em -apple-system,sans-serif;opacity:0.55;cursor:pointer;'
            + 'user-select:none;-webkit-user-select:none;}'
            + '.origami-cited:hover{opacity:1;}';
          (document.head || document.documentElement).appendChild(css);
        }
        Object.keys(counts || {}).forEach(function(id){
          var el = document.getElementById(id);
          if (!el || el.querySelector(':scope > .origami-cited')) return;
          var mark = document.createElement('span');
          mark.className = 'origami-cited';
          mark.textContent = '\\u275D ' + counts[id];
          mark.title = 'Cited in your library';
          mark.addEventListener('click', function(e){
            e.preventDefault(); e.stopPropagation();
            if (bridge) bridge.postMessage({event:'citedHere', id:id});
          });
          el.insertBefore(mark, el.firstChild);
        });
      };

      window.origamiInsertTransclusion = function(reqId, text){
        var i = reqId.replace('oq', '');
        var stretch = document.querySelector('.origami-stretch[data-oq="' + i + '"]');
        if (!stretch) return;
        stretch.setAttribute('data-text', text);
        stretch.textContent = text;
        stretch.classList.add('expanded');
      };
    })();
    """
}

/// What a reading margin beside the Scroll column holds — Author's
/// Settings ▸ Appearance ▸ Margins, in Settings ▸ Reading here.
enum ReaderMarginMode: String, CaseIterable, Identifiable {
    case nothing, outline, annotation
    var id: String { rawValue }
    var label: String {
        switch self {
        case .nothing: "Nothing"
        case .outline: "Outline"
        case .annotation: "Annotation"
        }
    }
    /// Author's margin choice tooltip, word for word.
    var help: String {
        switch self {
        case .nothing: "An empty margin."
        case .outline: "The document's headings, with the one at the top of the screen in bold. Click one to go to it."
        case .annotation: "Your note on the whole document — the same note Add Note… writes and the book lists show under its author. Type in the margin; it is kept as you write."
        }
    }

    static let leftKey = "readerLeftMarginMode"
    static let rightKey = "readerRightMarginMode"
    static let autoHideKey = "readerMarginsAutoHide"
}

/// The Outline margin, as Author draws it beside its text column
/// (OutlineMarginViewController): the document's headings in its own
/// heading font — 16 points at the top level, 13 below — at 60% of the
/// text colour, the heading at the top of the page bold in pure black or
/// white. Each level steps 12 points in from the side facing the text;
/// the margin is inset 36 points on that side and 16 on the outer one,
/// rows 6 points apart, every top-level heading after the first given
/// 24 points more above it. Centred while it fits, scrolling from the
/// top once it doesn't; it keeps the current heading in view.
struct ReaderOutlineMargin: View {
    enum Side { case left, right }

    let side: Side
    let entries: [OrigamiEPUBImporter.TOCEntry]
    let currentID: String?
    let headingFont: String
    let textColor: Color
    let background: Color
    let onSelect: (OrigamiEPUBImporter.TOCEntry) -> Void

    @Environment(\.colorScheme) private var colorScheme
    /// A clicked heading is not bolded at once — as in Author, bold
    /// returns when the reading reaches another heading.
    @State private var clickedID: String?

    private var alignment: HorizontalAlignment { side == .left ? .trailing : .leading }

    var body: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: alignment, spacing: 6) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            row(entry)
                                .padding(.top, entry.level == 0 && index > 0 ? 24 : 0)
                                .id(entry.id)
                        }
                    }
                    .padding(.top, 20)
                    .padding(.bottom, 20)
                    .padding(side == .left ? .trailing : .leading, 36)
                    .padding(side == .left ? .leading : .trailing, 16)
                    .frame(maxWidth: .infinity,
                           minHeight: geo.size.height,
                           alignment: Alignment(horizontal: alignment, vertical: .center))
                }
                .scrollIndicators(.automatic)
                .onChange(of: currentID) { _, id in
                    if id != clickedID { clickedID = nil }
                    if let id { proxy.scrollTo(id) }
                }
            }
        }
        .background(background)
    }

    private func row(_ entry: OrigamiEPUBImporter.TOCEntry) -> some View {
        let isCurrent = entry.id == currentID && entry.id != clickedID
        let size: CGFloat = entry.level == 0 ? 16 : 13
        return Button {
            clickedID = entry.id
            onSelect(entry)
        } label: {
            Text(entry.label)
                .font(.custom(headingFont, size: size).weight(isCurrent ? .bold : .regular))
                .foregroundStyle(isCurrent
                                 ? (colorScheme == .dark ? Color.white : Color.black)
                                 : textColor.opacity(0.6))
                .lineLimit(1)
                .truncationMode(.tail)
                .multilineTextAlignment(side == .left ? .trailing : .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .padding(side == .left ? .trailing : .leading, CGFloat(entry.level) * 12)
        .help("\(entry.label) — click to go here")
    }
}

/// The Annotation margin: the reader's note on the whole document,
/// written beside the column — the one whole-document annotation the
/// book keeps (the note Add Note… writes, the line the book lists show
/// under the author). In the reader's body font and the theme's colours,
/// inset as the Outline is; kept as it is typed (after a short pause)
/// and when the margin leaves. Clearing it removes the note.
struct ReaderAnnotationMargin: View {
    @Environment(AppModel.self) private var model
    let side: ReaderOutlineMargin.Side
    let address: String
    let bodyFont: String
    let textColor: Color
    let background: Color
    let onEditing: (Bool) -> Void

    @State private var text = ""
    @State private var loaded = false
    @State private var saveTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(.custom(bodyFont, size: 15, relativeTo: .body))
                .foregroundStyle(textColor)
                .scrollContentBackground(.hidden)
                .focused($focused)
            if text.isEmpty {
                Text("Annotations for this document")
                    .font(.custom(bodyFont, size: 15, relativeTo: .body))
                    .foregroundStyle(textColor.opacity(0.4))
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
            }
        }
        .padding(.top, 20)
        .padding(.bottom, 20)
        .padding(side == .left ? .trailing : .leading, 36)
        .padding(side == .left ? .leading : .trailing, 16)
        .background(background)
        .onAppear(perform: load)
        .onChange(of: address) { save(); loaded = false; load() }
        .onChange(of: text) {
            guard loaded else { return }
            saveTask?.cancel()
            saveTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                save()
            }
        }
        .onChange(of: focused) { _, now in
            onEditing(now)
            if !now { save() }
        }
        .onDisappear {
            saveTask?.cancel()
            save()
            onEditing(false)
        }
    }

    private func load() {
        text = model.documentAnnotation(forAddress: address)?.body?.value ?? ""
        loaded = true
    }

    private func save() {
        guard loaded else { return }
        let stored = model.documentAnnotation(forAddress: address)?.body?.value ?? ""
        guard text.trimmingCharacters(in: .whitespacesAndNewlines) != stored else { return }
        model.setDocumentAnnotation(text, forAddress: address)
    }
}

/// A linked figure on the page (ORIGAMI-FIGURE-LINKS-SPEC): the href it
/// opens, untouched, its bibliography key, and the figure's stable id.
struct ReaderFigureLink {
    let href: String
    let citationKey: String?
    let figureID: String?

    /// "Open in Interatlas" for its link host or scheme, else "Open Link".
    var actionTitle: String { LiquidDoc.Asset.linkActionTitle(for: href) }
}

/// A video picture's player laid over the page (17 Dec 2026): the site's
/// own embed player on a page loaded as coming from the site, so the
/// player has an origin — inside the book's file:// page YouTube answers
/// "Error 153" (the same page the visionOS reader's `YouTubeVideo` makes).
/// The wheel goes on scrolling the reading under it.
final class VideoOverlayWebView: WKWebView {
    weak var page: NSView?

    /// The embed players the page may ask for, and nothing else.
    static func playerURL(_ text: String) -> URL? {
        guard let url = URL(string: text), url.scheme == "https",
              let host = url.host?.lowercased(),
              host == "www.youtube-nocookie.com" || host == "player.vimeo.com" else { return nil }
        return url
    }

    init(player: URL, origin: URL) {
        let configuration = WKWebViewConfiguration()
        // It was clicked to play: it plays at once.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        super.init(frame: .zero, configuration: configuration)
        setValue(false, forKey: "drawsBackground")
        let source = player.absoluteString
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{position:fixed;inset:0;width:100%;height:100%;border:0;border-radius:6px}</style>
        </head><body><iframe src="\(source)"
        allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen
        referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
        """
        loadHTMLString(html, baseURL: origin)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func scrollWheel(with event: NSEvent) {
        // The page scrolls, as it would over the picture.
        if let page { page.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }

    override func removeFromSuperview() {
        // Gone from the page is silent at once, not when it is freed.
        pauseAllMediaPlayback(completionHandler: nil)
        loadHTMLString("", baseURL: nil)
        super.removeFromSuperview()
    }
}

/// The EPUB reader's `WKWebView`, with a context menu we own completely.
/// The rendered page is a real web view with its own AppKit menu, so the
/// SwiftUI `.contextMenu` never reaches it; instead `willOpenMenu` clears
/// WebKit's default items and builds ours from scratch. This is the one
/// place to add, remove, or reorder what appears on ctrl-click in an EPUB.
final class ReaderWebView: WKWebView {
    /// The page's current selection, kept current by the Step 0 bridge's
    /// mouseup reports (see `bridgeScript`).
    var selectedText: String = ""
    /// The selection with its anchoring ladder (enclosing element id and
    /// context), for "Highlight" and "Add Comment…". Nil when nothing is
    /// selected.
    var currentSelection: ReaderSelection?
    /// Invoked with the selected text when "Copy as Quote" is chosen.
    var onCopyQuote: (String) -> Void = { _ in }
    /// Invoked when "Copy to Cite" is chosen with nothing selected.
    var onCopyBookCitation: () -> Void = {}
    /// Invoked with the paragraph's stable id for "Copy Link to Paragraph".
    var onCopyParagraphLink: (String) -> Void = { _ in }
    /// Invoked when "Show Author's Map" is chosen.
    var onShowAuthoredMap: () -> Void = {}
    /// Invoked when "Book Information…" is chosen.
    var onShowBookInfo: () -> Void = {}
    /// Invoked when "Equations…" is chosen.
    var onShowEquations: () -> Void = {}
    /// Invoked when "Highlight" is chosen on the current selection.
    var onHighlight: (ReaderSelection) -> Void = { _ in }
    /// Invoked when an Annotate kind is chosen on the current selection.
    var onAnnotate: (ReaderAnnotationKind, ReaderSelection) -> Void = { _, _ in }
    /// Invoked when "Add Comment…" is chosen on the current selection.
    var onAddComment: (ReaderSelection) -> Void = { _ in }
    /// Invoked when Remove is chosen in an annotation's popover.
    var onRemoveAnnotation: (String) -> Void = { _ in }
    /// Invoked when a trackpad pinch ends, with the gesture's total
    /// magnification — negative pinched in, positive pinched out. The
    /// web view swallows magnify events before SwiftUI gestures can
    /// see them, so the reader listens here — and answers with the
    /// table of contents, as the phone answers a pinch.
    var onPinchEnded: (CGFloat) -> Void = { _ in }
    private var pinchTotal: CGFloat = 0
    /// The linked figure under the pointer, kept current by
    /// `figureLinkScript` — what the figure's menu items act on.
    var hoveredFigureLink: ReaderFigureLink?
    private var menuFigureLink: ReaderFigureLink?
    /// Invoked with a linked figure's href for its Open item.
    var onOpenFigureLink: (URL) -> Void = { _ in }
    /// Invoked with a figure's stable id for "Show Image".
    var onShowFigure: (String) -> Void = { _ in }
    /// Invoked with a figure's bibliography key for "Show Reference".
    var onShowFigureReference: (String) -> Void = { _ in }

    override func magnify(with event: NSEvent) {
        switch event.phase {
        case .began:
            pinchTotal = event.magnification
        case .changed:
            pinchTotal += event.magnification
        case .ended:
            onPinchEnded(pinchTotal)
            pinchTotal = 0
        case .cancelled:
            pinchTotal = 0
        default:
            break
        }
        super.magnify(with: event)
    }
    /// The comments standing on paragraphs, by the paragraph's stable
    /// id — filled from the sidecar so the bare ctrl-click can offer
    /// their removal.
    var commentsByFragment: [String: [String]] = [:]
    /// Resolves selected text to the open book's glossary entry, when the
    /// words are a defined concept — what puts "Show Definition" on the menu.
    var resolveDefinition: (String) -> (name: String, description: String)? = { _ in nil }
    /// Resolves a glossary link's target to its entry — the author's own
    /// link, asked before the words are matched by name.
    var resolveGlossaryTarget: (String) -> (name: String, description: String)? = { _ in nil }
    /// The entry and click point held between building the menu and the
    /// "Show Definition" item firing.
    private var pendingDefinition: (name: String, description: String)?
    private var menuLocation: NSPoint = .zero
    /// The definition popover, retained while shown (transient: it closes
    /// itself on any outside click).
    private var definitionPopover: NSPopover?

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        // Take full ownership: drop everything WebKit proposes (Reload,
        // Back/Forward, Look Up, …) and show only our own commands.
        menu.removeAllItems()
        // Services, Share, and "Ask Siri" are contextual-menu plug-in items
        // AppKit appends *after* this method returns, so removeAllItems can't
        // reach them. Turning off plug-ins keeps them off the menu.
        menu.allowsContextMenuPlugIns = false

        menuLocation = convert(event.locationInWindow, from: nil)
        let text = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            // Selected words the book's glossary defines: the definition
            // leads the menu and pops up in place (glossary terms are
            // deliberately not links — this is the way to a definition).
            if let entry = currentSelection?.glossaryTarget.flatMap(resolveGlossaryTarget)
                ?? resolveDefinition(text) {
                pendingDefinition = entry
                addItem(to: menu, title: "Show Definition", action: #selector(showDefinition(_:)))
            }
            // The reader's own marks: the Annotate vocabulary (after
            // Reader's), or a comment anchored to the words — stored in
            // the book's sidecar, never in the book.
            if currentSelection != nil {
                let annotate = NSMenuItem(title: "Highlight", action: nil, keyEquivalent: "")
                let submenu = NSMenu(title: "Highlight")
                for kind in ReaderAnnotationKind.allCases {
                    // Reader's grouping: Important/Quotable, the
                    // judgments, then Strikethrough on its own.
                    if kind == .great || kind == .strikethrough {
                        submenu.addItem(.separator())
                    }
                    let item = NSMenuItem(title: AnnotationKindStyle.displayName(of: kind),
                                          action: #selector(annotateSelection(_:)),
                                          keyEquivalent: kind.keyEquivalent)
                    item.keyEquivalentModifierMask = []
                    item.target = self
                    item.representedObject = kind.rawValue
                    submenu.addItem(item)
                }
                annotate.submenu = submenu
                menu.addItem(annotate)
                addItem(to: menu, title: "Add Comment…", action: #selector(commentOnSelection(_:)))
            }
            addItem(to: menu, title: "Copy to Cite", action: #selector(copyAsQuote(_:)))
            addItem(to: menu, title: "Copy", action: #selector(copySelection(_:)))
            menu.addItem(.separator())
            // The system's dictionary and translation, as the reader's own
            // items (the system's are dropped with the rest of its menu).
            let shown = text.count > 24 ? String(text.prefix(24)) + "\u{2026}" : text
            addItem(to: menu, title: "Look Up \u{201C}\(shown)\u{201D}", action: #selector(lookUpSelection(_:)))
            addItem(to: menu, title: "Translate \u{201C}\(shown)\u{201D}", action: #selector(translateSelection(_:)))
        }
        // A figure made from a view: its own doors lead the menu — the
        // link again, the image itself, and the figure's reference.
        menuFigureLink = text.isEmpty ? hoveredFigureLink : nil
        if let figure = menuFigureLink {
            addItem(to: menu, title: figure.actionTitle, action: #selector(openFigureLink(_:)))
            if figure.figureID != nil {
                addItem(to: menu, title: "Show Image", action: #selector(showFigureImage(_:)))
            }
            if figure.citationKey != nil {
                addItem(to: menu, title: "Show Reference", action: #selector(showFigureReference(_:)))
            }
            menu.addItem(.separator())
        }
        if text.isEmpty {
            // Nothing selected: the book itself is what gets cited, as
            // from the list — and the paragraph under the click can be
            // linked to.
            addItem(to: menu, title: "Copy to Cite", action: #selector(copyBookCitation(_:)))
            addItem(to: menu, title: "Copy Link to Paragraph",
                    action: #selector(copyParagraphLinkAtPoint(_:)))
            // Always offered: a book without a map says so in the sheet.
            addItem(to: menu, title: "Show Author\u{2019}s Map",
                    action: #selector(showAuthoredMap(_:)))
            addItem(to: menu, title: "Equations\u{2026}", action: #selector(showEquations(_:)))
            addItem(to: menu, title: "Book Information\u{2026}", action: #selector(showBookInfo(_:)))
            menu.addItem(.separator())
            // A comment can still land — anchored to the paragraph under
            // the ctrl-click, found by its stable id.
            addItem(to: menu, title: "Add Comment\u{2026}",
                    action: #selector(commentAtPoint(_:)))
            // And where one already stands, it can leave the same way.
            if !commentsByFragment.isEmpty {
                addItem(to: menu, title: "Remove Comment",
                        action: #selector(removeCommentAtPoint(_:)))
            }
        }
        // New commands (Define, Copy Link, Add to Concepts, …) go here.
    }

    /// The element-at-point climb: the nearest ancestor with a stable
    /// id; in the margins, the block nearest the click's height.
    private var fragmentAtPointJS: String {
        """
        (function(){
          var el = document.elementFromPoint(\(menuLocation.x), \(menuLocation.y));
          while (el && !(el.getAttribute && (el.getAttribute('data-id') || el.id))) {
            el = el.parentElement;
          }
          if (!el || el === document.body || el === document.documentElement) {
            var best = null, bestD = 1e9;
            // A 1.0 book's blocks carry id alone; older exports data-id.
            document.querySelectorAll('[data-id], main p[id], main li[id], main h1[id], main h2[id], main h3[id], main h4[id], main figure[id], main blockquote[id]').forEach(function(c){
              var r = c.getBoundingClientRect();
              var d = Math.abs((r.top + r.bottom) / 2 - \(menuLocation.y));
              if (d < bestD) { bestD = d; best = c; }
            });
            el = best;
          }
          if (!el) return '';
          return el.getAttribute('data-id') || el.id || '';
        })();
        """
    }

    /// The paragraph under the ctrl-click, by the nearest ancestor with
    /// a stable id — the comment's anchor when no words are selected.
    @objc private func commentAtPoint(_ sender: Any?) {
        evaluateJavaScript(fragmentAtPointJS) { [weak self] result, _ in
            guard let self else { return }
            let fragment = (result as? String) ?? ""
            self.onAddComment(ReaderSelection(text: "",
                                              fragment: fragment.isEmpty ? nil : fragment,
                                              prefix: nil, suffix: nil))
        }
    }

    /// The comment standing on the paragraph under the ctrl-click,
    /// removed — Add Comment's counterpart, through the same climb.
    @objc private func removeCommentAtPoint(_ sender: Any?) {
        evaluateJavaScript(fragmentAtPointJS) { [weak self] result, _ in
            guard let self,
                  let fragment = result as? String, !fragment.isEmpty else { return }
            for id in self.commentsByFragment[fragment] ?? [] {
                self.onRemoveAnnotation(id)
            }
        }
    }

    @objc private func showDefinition(_ sender: Any?) {
        guard let entry = pendingDefinition else { return }
        pendingDefinition = nil
        definitionPopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: GlossaryDefinitionPopup(name: entry.name, definition: entry.description))
        definitionPopover = popover
        let anchor = NSRect(x: menuLocation.x - 2, y: menuLocation.y - 2, width: 4, height: 4)
        popover.show(relativeTo: anchor, of: self, preferredEdge: .maxY)
    }

    @objc private func openFigureLink(_ sender: Any?) {
        guard let href = menuFigureLink?.href, let url = URL(string: href) else { return }
        onOpenFigureLink(url)
    }

    @objc private func showFigureImage(_ sender: Any?) {
        guard let id = menuFigureLink?.figureID else { return }
        onShowFigure(id)
    }

    @objc private func showFigureReference(_ sender: Any?) {
        guard let key = menuFigureLink?.citationKey else { return }
        onShowFigureReference(key)
    }

    private func addItem(to menu: NSMenu, title: String, action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    @objc private func copyAsQuote(_ sender: Any?) {
        quotePage = currentSelection?.page
        quoteFragment = currentSelection?.fragment
        onCopyQuote(selectedText.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    /// The print page of the words being cited, read by the screen's
    /// Copy to Cite as it builds the citation.
    var quotePage: String?
    /// The paragraph the cited words stand in, so the citation opens
    /// there rather than at the book's top (3 Dec 2026).
    var quoteFragment: String?

    @objc private func lookUpSelection(_ sender: Any?) {
        ReaderLookup.lookUp(selectedText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @objc private func translateSelection(_ sender: Any?) {
        ReaderLookup.translate(selectedText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @objc private func copyBookCitation(_ sender: Any?) {
        onCopyBookCitation()
    }

    @objc private func showAuthoredMap(_ sender: Any?) {
        onShowAuthoredMap()
    }

    @objc private func showEquations(_ sender: Any?) {
        onShowEquations()
    }

    @objc private func showBookInfo(_ sender: Any?) {
        onShowBookInfo()
    }

    /// The paragraph under the ctrl-click, through the same climb as Add
    /// Comment, linked by its stable id.
    @objc private func copyParagraphLinkAtPoint(_ sender: Any?) {
        evaluateJavaScript(fragmentAtPointJS) { [weak self] result, _ in
            guard let self,
                  let fragment = result as? String, !fragment.isEmpty else { return }
            self.onCopyParagraphLink(fragment)
        }
    }

    @objc private func highlightSelection(_ sender: Any?) {
        guard let selection = currentSelection else { return }
        onHighlight(selection)
    }

    @objc private func annotateSelection(_ sender: NSMenuItem) {
        guard let selection = currentSelection,
              let raw = sender.representedObject as? String,
              let kind = ReaderAnnotationKind(rawValue: raw) else { return }
        onAnnotate(kind, selection)
    }

    @objc private func commentOnSelection(_ sender: Any?) {
        guard let selection = currentSelection else { return }
        onAddComment(selection)
    }

    /// A note's words in a popover beside its mark.
    func showNotePopup(_ text: String, at pagePoint: NSPoint) {
        definitionPopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        // A spoken note's recording, a Play button under its words (26 Nov 2026).
        let recording = OrigamiReading.recordingPath(in: text).map { raw in
            URL(fileURLWithPath: raw.removingPercentEncoding ?? raw)
        }
        popover.contentViewController = NSHostingController(
            rootView: NotePopup(text: OrigamiReading.withoutRecording(text), recording: recording))
        definitionPopover = popover
        let anchor = NSRect(x: pagePoint.x - 2, y: pagePoint.y - 2, width: 4, height: 4)
        popover.show(relativeTo: anchor, of: self, preferredEdge: .maxY)
    }

    /// Shows a clicked annotation's popover at the page point the click
    /// landed on: the comment's words (highlights have none) and Remove.
    func showAnnotation(id: String, note: String?, at pagePoint: NSPoint) {
        definitionPopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: AnnotationPopup(note: note) { [weak self, weak popover] in
                popover?.close()
                self?.onRemoveAnnotation(id)
            })
        definitionPopover = popover
        let anchor = NSRect(x: pagePoint.x - 2, y: pagePoint.y - 2, width: 4, height: 4)
        popover.show(relativeTo: anchor, of: self, preferredEdge: .maxY)
    }

    /// Plain "Copy" of the current selection — WebKit's own copy, so rich
    /// text and formatting come along, not just the plain string. Sent as
    /// the responder action Edit ▸ Copy sends: a page script's
    /// execCommand('copy') is refused outside a user gesture. The plain
    /// selection is the fallback.
    @objc private func copySelection(_ sender: Any?) {
        if NSApp.sendAction(#selector(NSText.copy(_:)), to: self, from: sender) { return }
        let text = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// The table of contents, in the reader's Contents popover: the book's own
/// navigation when it carries one, its headings or chapters otherwise. The
/// entry being read is marked.
struct ReaderContentsList: View {
    let entries: [OrigamiEPUBImporter.TOCEntry]
    let currentSubpath: String
    var onOpen: (OrigamiEPUBImporter.TOCEntry) -> Void

    var body: some View {
        Group {
            if entries.isEmpty {
                Text("This book carries no table of contents.")
                    .foregroundStyle(.secondary)
                    .padding(20)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(entries) { entry in
                            Button {
                                onOpen(entry)
                            } label: {
                                HStack {
                                    Text(entry.label)
                                        .lineLimit(2)
                                    Spacer()
                                    if entry.subpath == currentSubpath && entry.fragment == nil {
                                        Image(systemName: "book")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            // Nested entries step in, as the book nests them.
                            .padding(.leading, CGFloat(min(entry.level, 4)) * 14)
                            .font(entry.level == 0 ? .body : .callout)
                        }
                    }
                    .padding(8)
                }
            }
        }
        .frame(width: 320)
        .frame(maxHeight: 420)
    }
}

/// The Add Comment sheet: the quoted words over a field for the reader's
/// own, saved into the book's annotation sidecar.
private struct ReaderCommentSheet: View {
    let selection: ReaderSelection
    var onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Comment")
                .font(.headline)
            // No words selected: the comment stands on the paragraph
            // under the click, and the preview says so.
            Text(selection.text.isEmpty
                 ? "On this paragraph"
                 : "“\(selection.text)”")
                .foregroundStyle(.secondary)
                .lineLimit(3)
            TextEditor(text: $note)
                .font(.body)
                .frame(minHeight: 90)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(.quaternary))
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(note)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

/// A clicked annotation's pop-up: the comment's words (a plain highlight
/// has none) and the way to remove the mark.
private struct AnnotationPopup: View {
    let note: String?
    var onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let note, !note.isEmpty {
                Text(note)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Highlight")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            Button(role: .destructive) {
                onRemove()
            } label: {
                Label("Remove", systemImage: "trash")
            }
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
    }
}

/// The Show Definition pop-up: the concept's name over its glossary
/// description, sized for reading in place.
private struct GlossaryDefinitionPopup: View {
    let name: String
    let definition: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name)
                .font(.headline)
            Text(definition)
                .font(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
    }
}

/// A footnote or endnote, read in a popover beside its mark.
private struct NotePopup: View {
    let text: String
    var recording: URL? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let recording { NoteRecordingButton(url: recording) }
            }
            .padding(14)
        }
        .frame(width: 360)
        .frame(maxHeight: 320)
        .fixedSize(horizontal: false, vertical: true)
    }
}
