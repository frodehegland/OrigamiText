// Ported from reader_macos/Reader macOS and visionOS/ReaderDocumentView.swift
// on 10 Dec 2026 (Frode: "merge Origami Text into Reader"). Reader opened a
// library card's PDF; here a PDF is opened by its file, wherever it is, and
// what Reader knew from the card — title, author, date — is read from the
// PDF itself (its Visual-Meta, else its document attributes, else its
// name). The marks are keyed by the PDF's SHA-256. The commands that reach
// beyond the reading — Ask AI, Copy to Cite, Find in Library, Convert to
// Draft — go through `PDFReaderHost`, which the app fills with its own
// machinery (OrigamiLLM, CitationClipboard, Where Have I Read This?), so
// this file stays free of AppModel and compiles on iOS as well.
import SwiftUI
import PDFKit
import UniformTypeIdentifiers

// MARK: - What the reading knows of the PDF

/// What is known of the PDF being read — what Reader's library card held,
/// read here from the file.
nonisolated struct PDFWork: Sendable, Hashable {
    var title: String
    var author: String?
    var date: String?
    var venue: String?
    var abstract: String?
    var doi: String?
    /// SHA-256 of the file's bytes: the key of its marks and notes.
    var contentHash: String
    var fileURL: URL
    /// The Visual-Meta self-citation, verbatim, when the PDF carries one.
    var bibtex: String?

    /// The name its notes and citations give it — its DOI when it prints
    /// one, else the hash of its bytes (DocumentIdentity's ladder).
    var identity: String {
        DocumentIdentity.canonical(doi: doi, contentHash: contentHash)
    }

    /// The year, for a citation, out of whatever the date says.
    var year: String {
        guard let date, let range = date.range(of: #"\b(1[5-9]|20)\d\d\b"#, options: .regularExpression)
        else { return "" }
        return String(date[range])
    }
}

/// A citation for the clipboard: the PDF, and the words quoted from it with
/// the page they stand on — or none, for the whole work.
struct PDFCitationRequest {
    let work: PDFWork
    var quotedText: String?
    /// 1-based.
    var page: Int?
}

/// The app's machinery, handed to the PDF reading. Each is optional: the
/// reading offers what the host can do and says so plainly when it cannot.
struct PDFReaderHost {
    /// Asks the app's AI: instructions, the prompt, and where the words go
    /// as they arrive. Answers with the whole text.
    var ask: ((_ instructions: String?, _ prompt: String,
               _ onPartial: @escaping @MainActor (String) -> Void) async throws -> String)?
    /// The model answering, for the Ask AI panel's foot.
    var aiName: String?
    /// Puts a citation on the clipboard in the app's rich form.
    var copyCitation: ((PDFCitationRequest) -> Void)?
    /// Looks for words in everything the reader has read.
    var findInLibrary: ((String) -> Void)?
    /// Brings the PDF into the library as a draft to edit — the importer
    /// that used to take every PDF opened.
    var convertToDraft: ((URL) -> Void)?
}

extension EnvironmentValues {
    @Entry var pdfReaderHost = PDFReaderHost()
}

// MARK: - The reading

/// One PDF, open to read.
///
/// The page fills the window and nothing else is on screen until asked for:
/// Contents, Search, Highlights, and Info live in panels that slide over the
/// left edge (`PDFReaderChrome`). Escape flips into a full-screen two-page
/// book layout, which hides the chrome entirely.
///
/// What the document itself carries is read on open and shown rather than
/// ignored: its `/Outlines` table of contents or its Visual-Meta headings,
/// and any annotations already in it — from legacy Reader 6.7, or from
/// Preview or Adobe. Those annotations are folded into the sidecar, which
/// stays the source of truth; the PDF is never written to. "Save Annotated
/// Copy…" is the one door out, writing a copy with the marks baked back into
/// the annotation layer in the shape the old app used.
struct PDFReaderDocumentView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.pdfReaderHost) private var host
    private var settings: PDFReaderSettings { .shared }
    /// The file, its security scope already held by the window.
    let url: URL
    /// The page to open on, 1-based. Nil opens at the start.
    var initialPage: Int?
    /// Told what the PDF turned out to be, once it is read — so the recent
    /// list can name it and find it again by its identity.
    var onIdentified: (PDFWork) -> Void = { _ in }

    @State private var document: PDFDocument?
    @State private var work: PDFWork?
    /// The full-screen two-page book layout, toggled by Escape.
    @State private var twoUp = false
    @State private var proxy = PDFReaderProxy()
    @State private var markup = PDFMarkup()
    /// The first page's size (upright), used to size the window to the page so
    /// the PDF isn't cropped when it opens in its own window.
    @State private var pageSize: CGSize?
    /// Why the document failed to open at all — a missing or unreadable
    /// file, or a password declined. Never left unsaid.
    @State private var openFailure: String?
    /// A document that opened but needs a password before it can be read.
    @State private var lockedDocument: PDFDocument?
    @State private var showingPasswordPrompt = false
    @State private var passwordError: String?

    /// Which panel is showing, if any. Nil is the normal reading state.
    @State private var panel: PDFReaderPanel?
    @State private var contents = PDFDocumentTOC.empty
    @State private var visualMeta: PDFVisualMeta.Harvest?
    /// Published so the View menu can drive this window's panels.
    @State private var actions = PDFReaderActions()

    @State private var annotatedCopy: PDFAnnotatedCopy?
    @State private var exportFilename = "Document"
    @State private var exportError: String?

    /// The Annotate Document dialog (and the passage it is about, when one
    /// was selected), and a counter the lists watch so a note just written
    /// shows at once.
    @State private var writingAnnotation = false
    @State private var annotationPassage: String?
    @State private var annotationsStamp = 0
    /// The Ask AI panel's request, when one is open.
    @State private var asking: PDFAskAIRequest?
    @State private var askingSubject = ""
    @State private var askingSelection = false
    @State private var editingQuestions = false
    /// Which kind of mark the Highlights panel is showing (the View filters).
    @State private var highlightFilter: PDFHighlightType?
    /// What could not be saved, if anything — never a silent loss.
    @State private var saveTrouble: String?
    /// The sticky-note composer, and the text typed into it.
    @State private var addingStickyNote = false
    @State private var stickyNoteDraft = ""
    /// Where the Markup toolbar's Note tool was clicked, when it was.
    @State private var stickyNotePlace: (page: Int, point: CGPoint)?
    /// The page to open on once the document is read: the one asked for,
    /// else the one last read.
    @State private var landingPage: Int?
    /// Bumped to read the file again from scratch (the page changes all
    /// put back).
    @State private var reloadToken = 0
    /// Preview's slideshow: one page at a time, full screen, on black.
    @State private var slideshow = false
    #if os(macOS)
    /// Everything Preview does that the reading did not (PDFPreviewController.swift).
    @State private var preview = PDFPreviewController()
    #endif

    private var title: String { work?.title ?? url.deletingPathExtension().lastPathComponent }

    var body: some View {
        PDFReaderChrome(panel: $panel,
                        contents: contents,
                        markup: $markup,
                        work: work ?? PDFWork(title: title, contentHash: "", fileURL: url),
                        visualMeta: visualMeta,
                        proxy: proxy,
                        immersive: twoUp,
                        onMarkupChange: persist,
                        onExportAnnotated: prepareAnnotatedCopy,
                        highlightFilter: $highlightFilter,
                        annotationsStamp: annotationsStamp,
                        onWriteAnnotation: { beginAnnotation(passage: nil) },
                        document: document) {
            if let openFailure, document == nil {
                // A missing file, a damaged one, or a password declined —
                // said plainly rather than left as a page with nothing on
                // it and no way to tell which of the three it was.
                ContentUnavailableView("Could Not Open This PDF", systemImage: "lock.doc",
                                       description: Text(openFailure))
            } else if document == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                pdfReaderView()
                    #if os(macOS)
                    .overlay(alignment: .top) {
                        if settings.pdfShowMarkupToolbar && !twoUp {
                            PDFMarkupToolbar(tools: preview.tools, preview: preview,
                                             onTextMark: markSelection)
                                .padding(.top, 10)
                        }
                    }
                    .overlay {
                        if preview.contactSheet && !twoUp {
                            PDFContactSheet(proxy: proxy)
                        }
                    }
                    #endif
            }
        }
        // Publish the proxy so the View menu can drive it, and the reader's
        // own actions so the panels' menu items can too.
        .focusedSceneValue(\.pdfReaderProxy, proxy)
        .focusedSceneValue(\.pdfReaderActions, actions)
        .task(id: "\(url.path)#\(reloadToken)") { await open(url) }
        .onChange(of: panel) { actions.panel = panel }
        // Where the reading stood, so the PDF opens there next time.
        .onChange(of: proxy.currentPageIndex) {
            if let hash = work?.contentHash, document != nil {
                settings.setLastPage(proxy.currentPageIndex, for: hash)
            }
        }
        .ignoresSafeArea(edges: .bottom)
        #if !os(iOS)
        // On iOS this would add a second long-press to the page, and PDFKit's
        // own long-press — the one that actually selects text — loses that
        // race. There, the same catalog rides in PDFKit's edit menu instead
        // (`selectionCommands` below, `ReaderPDFView.buildMenu`), and the ⋯
        // button covers the no-selection commands and the panels.
        .contextMenu {
            // The menu depends on whether text is selected.
            let catalog = proxy.hasSelection
                ? PDFContextCatalog.textSelected
                : PDFContextCatalog.noSelection
            PDFContextCommandMenuContent(commands: settings.visibleCommands(catalog),
                                         perform: perform)
        }
        #endif
        #if os(iOS)
        .overlay(alignment: .topTrailing) {
            if !twoUp { readerMenuButton }
        }
        #endif
        .sheet(item: $asking) { request in
            PDFAskAIView(documentTitle: title, subject: askingSubject,
                         isSelection: askingSelection, request: request)
        }
        .sheet(isPresented: $editingQuestions) { PDFSavedQuestionsView() }
        // A plain alert cannot be told to stay open after a wrong guess —
        // any button dismisses it — so a password that needs retrying gets
        // a small sheet of its own instead.
        .sheet(isPresented: $showingPasswordPrompt) {
            PDFPasswordPrompt(error: passwordError, onSubmit: attemptUnlock) {
                showingPasswordPrompt = false
                lockedDocument = nil
                openFailure = "This PDF needs a password to open. Open it again when you have one."
            }
        }
        // A mark or a note that did not reach the disk is the one failure
        // that must never be quiet.
        #if os(macOS)
        .environment(preview)
        .sheet(isPresented: $preview.showingGoToPage) { PDFGoToPageSheet(proxy: proxy) }
        .sheet(item: $preview.metadataOffer) { found in
            PDFMetadataOfferView(found: found,
                                 onAdd: { preview.addMetadata(found, intoPDF: $0) },
                                 onDecline: { preview.declineMetadata(forever: $0) })
        }
        .sheet(isPresented: $preview.showingSignatures) {
            PDFSignaturesView { preview.placeSignature($0) }
        }
        .sheet(item: $preview.editingText) { drawing in
            let exists = markup.drawings.contains { $0.id == drawing.id }
            PDFTextBoxEditor(drawing: drawing,
                             onSave: { preview.saveTextBox($0) },
                             onDelete: exists ? { preview.deleteDrawing(drawing.id) } : nil)
        }
        .alert("PDF", isPresented: Binding(get: { preview.trouble != nil },
                                           set: { if !$0 { preview.trouble = nil } })) {
            Button("OK") { preview.trouble = nil }
        } message: {
            Text(preview.trouble ?? "")
        }
        #endif
        .alert("Could Not Save", isPresented: Binding(get: { saveTrouble != nil },
                                                      set: { if !$0 { saveTrouble = nil } })) {
            Button("OK") { saveTrouble = nil }
        } message: {
            Text(saveTrouble ?? "")
        }
        // A note about the whole document — or, with words selected, about
        // that passage — written as a W3C annotation beside the marks.
        .sheet(isPresented: $writingAnnotation) {
            PDFDocumentNoteComposer(documentTitle: title,
                                    page: proxy.currentPageIndex + 1,
                                    quoting: annotationPassage) { text in
                saveDocumentAnnotation(text)
            }
        }
        // "Add Sticky Note": a real PDF `/Text` annotation pinned to the
        // current page — so a small composer of its own.
        .sheet(isPresented: $addingStickyNote) {
            PDFStickyNoteComposer(text: $stickyNoteDraft,
                                  placed: stickyNotePlace != nil) {
                addStickyNote(stickyNoteDraft)
            }
        }
        .fileExporter(isPresented: Binding(get: { annotatedCopy != nil },
                                           set: { if !$0 { annotatedCopy = nil } }),
                      document: annotatedCopy,
                      contentType: .pdf,
                      defaultFilename: exportFilename) { _ in
            annotatedCopy = nil
        }
        .alert("Could Not Save Annotations",
               isPresented: Binding(get: { exportError != nil },
                                    set: { if !$0 { exportError = nil } })) {
            Button("OK") { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
        #if os(macOS)
        // Size the window to the page so the PDF opens uncropped, then fill
        // the screen for the two-page layout; hide the window toolbar while
        // immersed, restore it on Escape.
        .background(PDFWindowPageSizer(pageSize: pageSize))
        .background(PDFWindowFullScreen(active: twoUp, onChange: fullScreenChanged))
        .toolbar(twoUp ? .hidden : .automatic, for: .windowToolbar)
        .navigationTitle(title)
        #else
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .onAppear { wireActions() }
    }

    /// Escape is always full screen, in and out (10 Dec 2026, Frode: "ESC
    /// needs to go in and out of full screen"): a panel left open is hidden
    /// in full screen and back beside the page after.
    private func toggleTwoUp() {
        // No animation: the swap takes the window full screen and hides its
        // toolbar, and an animated mode swap is the macOS 27 layout crash's
        // shape (10 Dec 2026).
        twoUp.toggle()
        if twoUp {
            // Two facing pages, side by side, fit to the screen — not a
            // continuous scroll.
            proxy.setDisplayMode(.twoUp)
            proxy.automaticallyResize()
        } else {
            endSlideshow()
            proxy.setDisplayMode(settings.pdfDisplayMode)
        }
    }

    #if os(macOS)
    /// The window went in or out of full screen by some other way than
    /// Escape: the reading follows it.
    private func fullScreenChanged(_ isFullScreen: Bool) {
        guard isFullScreen != twoUp else { return }
        twoUp = isFullScreen
        if twoUp {
            proxy.setDisplayMode(.twoUp)
            proxy.automaticallyResize()
        } else {
            endSlideshow()
            proxy.setDisplayMode(settings.pdfDisplayMode)
        }
    }
    #endif

    /// Preview's slideshow: the window full screen, one page at a time
    /// fitted to it on black, the arrows turning a page. Escape ends it.
    private func startSlideshow() {
        panel = nil
        slideshow = true
        twoUp = true
        proxy.setDisplayMode(.singlePage)
        proxy.automaticallyResize()
        #if os(macOS)
        proxy.view?.backgroundColor = .black
        #endif
    }

    private func endSlideshow() {
        guard slideshow else { return }
        slideshow = false
        #if os(macOS)
        proxy.view?.backgroundColor = .windowBackgroundColor
        #endif
    }

    /// A plain click opens into the full-screen two-page book layout
    /// (Escape leaves it).
    private func enterTwoUpByClick() {
        guard !twoUp, panel == nil else { return }
        twoUp = true
        proxy.setDisplayMode(.twoUp)
        proxy.automaticallyResize()
    }

    /// The live PDF view. The selected-text catalog rides along on every
    /// platform: on iOS it joins PDFKit's own edit menu, on the Mac it is
    /// what the selection dot pops up (both in `ReaderPDFView`).
    private func pdfReaderView() -> some View {
        PDFReaderView(document: document,
                      highlights: markup.highlights,
                      // Reader passed no page notes here, so a sticky note
                      // was drawn when made but gone on reopening
                      // (10 Dec 2026).
                      pageNotes: markup.pageNotes,
                      proxy: proxy,
                      initialPage: landingPage ?? initialPage,
                      displayMode: settings.pdfDisplayMode,
                      initialDisplaysAsBook: settings.pdfDisplaysAsBook,
                      initialZoomToFit: settings.pdfZoomToFit,
                      onEscape: toggleTwoUp,
                      // In the two-page layout, arrows turn a whole spread;
                      // in a slideshow, a page.
                      onArrow: twoUp ? { forward in proxy.turnPages((forward ? 2 : -2) / (slideshow ? 2 : 1)) } : nil,
                      onClick: enterTwoUpByClick,
                      onFocusMode: enterFocusMode,
                      selectionCommands: settings.visibleCommands(PDFContextCatalog.textSelected),
                      onCommand: perform,
                      markupTools: markupTools,
                      onDocumentLoaded: documentLoaded)
    }

    #if os(macOS)
    private var markupTools: PDFMarkupTools? { preview.tools }
    #else
    private var markupTools: PDFMarkupTools? { nil }
    #endif

    /// The document is in the view with its marks painted: the reader's
    /// turns, crops and drawings go on too.
    private func documentLoaded() {
        #if os(macOS)
        // After this update has run: laying them on changes observed state.
        DispatchQueue.main.async { preview.documentLoaded(markup) }
        #endif
    }

    // MARK: - Opening

    private func open(_ url: URL) async {
        openFailure = nil
        // Open the PDF and read what the file itself carries: its identity,
        // its contents, its Visual-Meta, and any annotations already in it.
        // The window holds the file's security scope while it reads.
        let outcome = await Task.detached(priority: .userInitiated) { () -> OpenOutcome in
            guard let hash = PDFIdentity.contentHash(ofFileAt: url),
                  let pdf = PDFDocument(url: url) else { return .unreadable }
            let saved = PDFHighlightStore.load(for: hash)
            // A locked document reads back empty text, no outline and no
            // annotations — harvesting it now would silently record "this
            // PDF has nothing in it" rather than "this PDF needs a password".
            if pdf.isLocked { return .locked(pdf, hash: hash, saved: saved) }
            return .opened(Self.harvest(pdf, url: url, hash: hash, order: saved.pageOrder), saved: saved)
        }.value

        switch outcome {
        case .opened(let loaded, let saved):
            apply(loaded, saved: saved)
        case .locked(let pdf, let hash, let saved):
            markup = saved
            work = PDFWork(title: url.deletingPathExtension().lastPathComponent,
                           contentHash: hash, fileURL: url)
            lockedDocument = pdf
            showingPasswordPrompt = true
        case .unreadable:
            openFailure = "Reader could not open \u{201C}\(url.lastPathComponent)\u{201D}. It may have moved, be damaged, or be something other than a PDF."
        }
    }

    /// Reads what the file itself carries once it is known to be unlocked:
    /// its contents, its Visual-Meta, what it says of itself, and any
    /// annotations already in it.
    nonisolated private static func harvest(_ pdf: PDFDocument, url: URL, hash: String,
                                            order: [PDFPageSource]?) -> LoadedDocument {
        // What the PDF says of itself is read from its own pages, in its
        // own order — before the reader's page changes are laid on.
        var harvest = PDFVisualMeta.harvest(in: pdf)
        #if os(macOS)
        // No appendix of its own: the metadata the reader added from
        // online, kept beside it (PDFMetadataLookup.swift), if any.
        if harvest == nil { harvest = PDFReaderSidecar.harvest(forPDFAt: url, contentHash: hash) }
        #endif
        let work = describe(pdf, url: url, hash: hash, visualMeta: harvest)
        if let order { PDFPageSource.apply(order, to: pdf) }
        let toc = PDFContents.contents(of: pdf, visualMeta: harvest)
        #if os(macOS)
        // The file's own sketches, shapes and text boxes, taken in so the
        // markup tools can move and delete them (before the marks, which
        // would otherwise read a text box as a note).
        let drawings = PDFDrawingIO.takeDrawings(from: pdf)
        #endif
        var fromFile = PDFAnnotationBridge.imported(from: pdf)
        // Having read them, take them off the open copy: from here the
        // model paints every mark, so nothing is drawn twice and deleting
        // an imported mark actually clears it from the page.
        if !fromFile.isEmpty { PDFMarkWriter.removeMarks(from: pdf) }
        #if os(macOS)
        fromFile.drawings = drawings
        #endif
        return LoadedDocument(pdf: pdf, work: work, contents: toc, visualMeta: harvest, fromFile: fromFile)
    }

    /// What the PDF says of itself: its Visual-Meta self-citation first —
    /// authoritative about its own document — then its document attributes,
    /// then its file name.
    nonisolated private static func describe(_ pdf: PDFDocument, url: URL, hash: String,
                                             visualMeta: PDFVisualMeta.Harvest?) -> PDFWork {
        let attributes = pdf.documentAttributes ?? [:]
        func attribute(_ key: PDFDocumentAttribute) -> String? {
            let value = (attributes[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        func field(_ name: String) -> String? {
            let value = visualMeta?.record.fields[name].map(BibTeXParser.displayText)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        let title = visualMeta?.resolvedTitle.map(BibTeXParser.displayText)
            ?? attribute(.titleAttribute)
            ?? url.deletingPathExtension().lastPathComponent
        let author = visualMeta.flatMap { $0.record.displayAuthors.isEmpty ? nil : $0.record.displayAuthors }
            ?? attribute(.authorAttribute)
        // "dec 2023" and "12 2023" both read "December 2023", as the
        // old Reader's card showed a real date rather than BibTeX's.
        var date = field("year").map { year in
            field("month").map { "\(PDFVisualMeta.monthName($0)) \(year)" } ?? year
        }
        if date == nil, let created = attributes[PDFDocumentAttribute.creationDateAttribute] as? Date {
            date = created.formatted(.dateTime.year())
        }
        let venue = field("journal") ?? field("booktitle") ?? field("publisher")
        // The DOI as written: TeX cleaning would turn its -- or ~ into
        // something else.
        let doi = visualMeta?.record.fields["doi"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return PDFWork(title: title, author: author, date: date, venue: venue,
                       abstract: visualMeta?.abstract,
                       doi: PDFIdentity.doi(in: pdf, visualMetaDOI: doi?.isEmpty == false ? doi : nil),
                       contentHash: hash, fileURL: url,
                       bibtex: visualMeta?.record.raw)
    }

    /// Takes a harvested document the rest of the way: merges its own marks
    /// with the sidecar's, persists the merge if it added anything, and
    /// sizes the window to the page. Shared by the ordinary open and by a
    /// password accepted after the fact — the two meet here.
    private func apply(_ loaded: LoadedDocument, saved: PDFMarkup) {
        contents = loaded.contents
        visualMeta = loaded.visualMeta
        work = loaded.work
        onIdentified(loaded.work)

        // The sidecar wins: a mark it already holds is left as the user left
        // it, and only marks new to Reader are taken from the file.
        let merged = PDFAnnotationBridge.merging(saved, with: loaded.fromFile)
        markup = merged
        #if os(macOS)
        preview.documentLoaded(merged)
        #endif
        if merged.highlights.count != saved.highlights.count
            || merged.notes.count != saved.notes.count
            || merged.drawings.count != saved.drawings.count {
            persist()
        }

        #if os(macOS)
        // No Visual-Meta, nor any added: perhaps the world knows it.
        if loaded.visualMeta == nil { preview.checkMetadata(in: loaded.pdf, automatic: true) }
        #endif

        // Where to open: the page asked for, else the page last read.
        if initialPage == nil, settings.pdfReopenWhereLeft,
           let last = settings.lastPage(for: loaded.work.contentHash), last > 0,
           last < loaded.pdf.pageCount {
            landingPage = last + 1
        }

        // Assigned last, so the representable paints the merged set in one go.
        document = loaded.pdf

        // The upright size of the first page, so the window can take the PDF's
        // shape rather than cropping it.
        if let page = loaded.pdf.page(at: 0) {
            let bounds = page.bounds(for: .cropBox)
            let rotated = page.rotation == 90 || page.rotation == 270
            pageSize = rotated
                ? CGSize(width: bounds.height, height: bounds.width)
                : CGSize(width: bounds.width, height: bounds.height)
        }
    }

    /// A password entered for `lockedDocument`: unlocks it in place and
    /// harvests it, exactly as an already-open document would have been.
    private func attemptUnlock(_ password: String) {
        guard let pdf = lockedDocument, let hash = work?.contentHash else { return }
        guard pdf.unlock(withPassword: password) else {
            passwordError = "That password didn't work. Try again."
            return
        }
        showingPasswordPrompt = false
        passwordError = nil
        let saved = markup
        let url = url
        Task {
            let order = saved.pageOrder
            let loaded = await Task.detached(priority: .userInitiated) {
                Self.harvest(pdf, url: url, hash: hash, order: order)
            }.value
            apply(loaded, saved: saved)
        }
    }

    /// Everything one open of a document yields, so it crosses back to the
    /// main actor in a single hop.
    nonisolated private struct LoadedDocument: @unchecked Sendable {
        let pdf: PDFDocument
        let work: PDFWork
        let contents: PDFDocumentTOC
        let visualMeta: PDFVisualMeta.Harvest?
        let fromFile: PDFMarkup
    }

    /// What opening the file found: a document ready to harvest, one that
    /// needs a password first, or one that could not be read at all.
    nonisolated private enum OpenOutcome: @unchecked Sendable {
        case opened(LoadedDocument, saved: PDFMarkup)
        case locked(PDFDocument, hash: String, saved: PDFMarkup)
        case unreadable
    }

    /// Hands the View menu this window's panel and export actions.
    private func wireActions() {
        actions.panel = panel
        actions.showPanel = { panel = $0 }
        actions.exportAnnotated = prepareAnnotatedCopy
        actions.focusMode = enterFocusMode
        actions.convertToDraft = host.convertToDraft.map { convert in { convert(url) } }
        actions.slideshow = startSlideshow
        proxy.onEscape = toggleTwoUp
        #if os(macOS)
        actions.preview = preview
        preview.proxy = proxy
        preview.fileURL = url
        preview.markup = { markup }
        preview.replaceMarkup = { changed in
            markup = changed
            persist()
        }
        preview.exportMarkup = { markupForExport() }
        preview.work = { work }
        preview.sectionTitle = { page in
            contents.entries.flatMap(\.flattened).last { ($0.pageIndex ?? Int.max) <= page }?.title
        }
        preview.structureChanged = {
            guard let document else { return }
            contents = PDFContents.contents(of: document, visualMeta: visualMeta)
        }
        preview.markSelection = markSelection
        preview.placeNote = { page, point in
            stickyNotePlace = (page, point)
            stickyNoteDraft = ""
            addingStickyNote = true
        }
        preview.addNote = {
            stickyNotePlace = nil
            stickyNoteDraft = ""
            addingStickyNote = true
        }
        preview.annotationAuthor = { settings.annotationAuthorName }
        preview.reloadDocument = {
            document = nil
            landingPage = proxy.currentPageIndex + 1
            reloadToken += 1
        }
        #endif
    }

    // MARK: - Marks

    private func addHighlight(_ type: PDFHighlightType) {
        guard let highlight = proxy.makeHighlight(type: type) else { return }
        markup.highlights.append(highlight)
        persist()
    }

    private func addStrikethrough() {
        guard let mark = proxy.makeStrikethrough() else { return }
        markup.highlights.append(mark)
        persist()
    }

    /// The Markup toolbar's and menu's highlight, underline and strike —
    /// a kind of mark (a type id) laid on the selected words.
    private func markSelection(_ typeID: String) {
        let mark: PDFHighlight?
        switch typeID {
        case PDFHighlight.strikethroughTypeID: mark = proxy.makeStrikethrough()
        case PDFHighlight.underlineTypeID:     mark = proxy.makeUnderline()
        default: mark = proxy.makeHighlight(type: PDFHighlightType(rawValue: typeID) ?? .highlight)
        }
        guard let mark else {
            #if os(macOS)
            NSSound.beep()
            #endif
            return
        }
        markup.highlights.append(mark)
        persist()
    }

    /// Commits a highlight on the current selection right away — before any
    /// colour picking — then asks the Highlights panel to open straight to
    /// its colour popover. Committing first is what avoids the selection
    /// disappearing while the picker has focus.
    private func addCustomColorHighlight() {
        guard let highlight = proxy.makeHighlight(type: .highlight) else { return }
        markup.highlights.append(highlight)
        persist()
        panel = .highlights
        proxy.pendingColorEdit = highlight.id
    }

    private func addStickyNote(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The Note tool's click, else the current page's top-right corner.
        let place = stickyNotePlace
        stickyNotePlace = nil
        let page = place?.page ?? proxy.currentPageIndex
        guard !trimmed.isEmpty,
              let point = place.map({ CGPoint(x: $0.point.x - 12, y: $0.point.y - 12) })
                ?? proxy.defaultStickyPoint(onPage: page)
        else { return }
        let note = PDFPageNote(page: page, point: point, text: trimmed)
        markup.pageNotes.append(note)
        proxy.drawSticky(note)
        persist()
    }

    private func persist() {
        #if os(macOS)
        // Every change saved is one step of Edit ▸ Undo.
        preview.commit(markup)
        #endif
        guard let hash = work?.contentHash, !hash.isEmpty else { return }
        guard PDFHighlightStore.save(markup, for: hash) else {
            saveTrouble = "Reader could not write this mark into \u{201C}\(PDFHighlightStore.folder.path)\u{201D}."
            return
        }
    }

    // MARK: - Notes about the whole document

    private func beginAnnotation(passage: String?) {
        let trimmed = passage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        annotationPassage = trimmed.isEmpty ? nil : processed(trimmed)
        writingAnnotation = true
    }

    /// Writes the dialog's note as a W3C annotation in the sidecar beside the
    /// PDF's marks, so anything that reads Web Annotations can show it.
    private func saveDocumentAnnotation(_ text: String) {
        guard let work, !work.contentHash.isEmpty else { return }
        let written = PDFDocumentNotes.add(text, quoting: annotationPassage,
                                           page: proxy.currentPageIndex + 1,
                                           contentHash: work.contentHash,
                                           source: work.identity,
                                           author: settings.annotationAuthorName)
        guard written != nil else {
            saveTrouble = "Reader could not write this annotation into \u{201C}\(PDFHighlightStore.folder.path)\u{201D}."
            return
        }
        annotationPassage = nil
        annotationsStamp += 1
    }

    // MARK: - Saving annotations into a PDF

    /// Builds a copy of the PDF with the marks written into its annotation
    /// layer, then offers it to the save panel. The PDF itself is left
    /// untouched.
    /// The markup as it goes into a PDF copy. The whole-document notes ride
    /// along, so a copy opened in Preview or Adobe carries them as the
    /// file's own /Text notes.
    private func markupForExport() -> PDFMarkup {
        var forExport = markup
        if let hash = work?.contentHash, !hash.isEmpty {
            for annotation in PDFDocumentNotes.load(contentHash: hash) {
                var text = PDFDocumentNotes.text(of: annotation)
                if let quoted = annotation.quotedText, !quoted.isEmpty {
                    text = "\u{201C}\(quoted)\u{201D} \(text)"
                }
                forExport.notes.append(PDFDocumentNote(text: text, createdAt: annotation.created))
            }
        }
        return forExport
    }

    private func prepareAnnotatedCopy() {
        let forExport = markupForExport()
        guard !forExport.isEmpty else {
            exportError = "This PDF has no highlights or notes to save into a copy yet."
            return
        }

        let destination = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("annotated-\(UUID().uuidString).pdf")
        do {
            #if os(macOS)
            // The reading as it stands — its pages as rearranged, turned
            // and cropped, its filled-in forms, its drawings — rather than
            // the file as it lies on disk.
            guard try preview.exportedDocument(includeMarks: true).write(to: destination) else {
                throw PDFAnnotationExportError.cannotWriteDestination
            }
            #else
            try PDFAnnotationBridge.export(forExport, of: url, to: destination,
                                           author: settings.annotationAuthorName)
            #endif
            let data = try Data(contentsOf: destination)
            try? FileManager.default.removeItem(at: destination)
            exportFilename = "\(url.deletingPathExtension().lastPathComponent) (annotated)"
            annotatedCopy = PDFAnnotatedCopy(data: data)
        } catch {
            exportError = error.localizedDescription
        }
    }

    // MARK: - Commands

    /// Runs a context-menu command — every one in the catalog does
    /// something here.
    private func perform(_ command: PDFContextCommand) {
        // Annotate ▸ a highlight category, from the selected-text menu.
        if let type = annotateHighlightType(for: command.id) {
            addHighlight(type)
            return
        }
        let selection = proxy.selectedText ?? ""
        // A View filter names a kind of mark; every one of them shows the
        // Highlights panel filtered to it.
        if let kind = viewFilterKind(for: command.id) {
            highlightFilter = kind
            panel = .highlights
            return
        }
        switch command.id {
        case "annotate.document":
            beginAnnotation(passage: nil)
        case "annotate.stickyNote":
            stickyNoteDraft = ""
            addingStickyNote = true
        case "sel.annotate.strikethrough":
            addStrikethrough()
        case "sel.annotate.customColor":
            addCustomColorHighlight()

        // Ask AI — of the selection where there is one, else of the document.
        case "askAI.enterQuestion", "sel.askAI.enterQuestion":
            ask(.question(""), selection: selection)
        case "askAI.analysis", "sel.askAI.analysis":
            ask(.analysis, selection: selection)
        case "askAI.createTimeline", "sel.askAI.createTimeline":
            ask(.timeline, selection: selection)
        case "askAI.extractPeople", "sel.askAI.extractPeople":
            ask(.people, selection: selection)
        case "askAI.editQuestions", "sel.askAI.editQuestions":
            editingQuestions = true

        // Copy — selected-text menu. Quote and Cite go to the app's citation
        // clipboard (Copy to Cite, ⇧⌘C in the books): a paste into Author
        // or a draft arrives as a live citation, not loose words.
        case "sel.copy.text":            pdfCopyToClipboard(selection)
        case "sel.copy.quote":           copyCitation(quoting: selection)
        case "sel.copy.cite":            copyCitation(quoting: nil)
        case "sel.copy.processed":       pdfCopyToClipboard(processed(selection))
        case "sel.copy.simpleProcessed": pdfCopyToClipboard(simpleProcessed(selection))

        // Copy — no-selection menu.
        case "copy.toCite":              copyCitation(quoting: nil)
        case "copy.processed":           pdfCopyToClipboard(processed(selection.isEmpty ? title : selection))

        // Find.
        case "sel.find.inDocument":      openSearch(with: selection)
        case "find":                     openSearch(with: selection)
        case "sel.find.online":          openWebSearch(selection.isEmpty ? title : processed(selection))
        case "sel.find.inLibrary":
            host.findInLibrary?(selection.isEmpty ? title : processed(selection))

        // View — the reading's own state.
        case "view.focusMode", "sel.view.focusMode":
            enterFocusMode()
        case "view.allHighlights", "sel.view.allHighlights":
            highlightFilter = nil
            panel = .highlights

        default:
            break
        }
    }

    #if os(iOS)
    /// The one touch route to the panels and to the no-selection commands on
    /// iOS, where the long-press menu is reserved for PDFKit's own text
    /// selection. Renders the exact same catalog `.contextMenu` uses on
    /// macOS, so the two platforms offer identical commands.
    private var readerMenuButton: some View {
        Menu {
            Section("Panels") {
                ForEach(PDFReaderPanel.basic) { candidate in
                    Button {
                        panel = (panel == candidate) ? nil : candidate
                    } label: {
                        Label(candidate.title, systemImage: candidate.symbol)
                    }
                }
            }
            let catalog = proxy.hasSelection
                ? PDFContextCatalog.textSelected
                : PDFContextCatalog.noSelection
            PDFContextCommandMenuContent(commands: settings.visibleCommands(catalog),
                                         perform: perform)
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(.title2)
                .symbolRenderingMode(.hierarchical)
                .background(.regularMaterial, in: Circle())
        }
        .padding(.top, 8)
        .padding(.trailing, 12)
    }
    #endif

    /// Opens the Ask AI panel on a request, about the selected passage when
    /// there is one and the whole document when there is not. The document's
    /// words are read on a background task — a long paper should not hold
    /// the window while it is gathered.
    private func ask(_ request: PDFAskAIRequest, selection: String) {
        let trimmed = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        askingSelection = !trimmed.isEmpty
        guard trimmed.isEmpty, let document else {
            askingSubject = processed(trimmed)
            asking = request
            return
        }
        Task {
            let text = await Task.detached(priority: .userInitiated) { () -> String in
                Self.openingText(of: document, limit: 12_000)
            }.value
            askingSubject = text
            asking = request
        }
    }

    /// As much of the document as a model can comfortably read, from the
    /// front.
    nonisolated private static func openingText(of pdf: PDFDocument, limit: Int) -> String {
        var text = ""
        for index in 0..<pdf.pageCount {
            guard text.count < limit else { break }
            text += (pdf.page(at: index)?.string ?? "") + "\n"
        }
        return String(text.prefix(limit))
    }

    /// The View menu's mark filters. Focus Mode and All Highlights are not
    /// filters and are handled with the other commands.
    private func viewFilterKind(for id: String) -> PDFHighlightType? {
        let bare = id.hasPrefix("sel.view.") ? String(id.dropFirst("sel.view.".count))
                 : id.hasPrefix("view.") ? String(id.dropFirst("view.".count))
                 : nil
        guard let bare else { return nil }
        return switch bare {
        case "important":    .important
        case "quotable":     .quotable
        case "great":        .great
        case "disagree":     .disagree
        case "languageIssue": .languageIssue
        case "problematic":  .problematic
        case "whatIsThis":   .whatIsThis
        case "highlight":    .highlight
        default: nil
        }
    }

    /// Focus Mode is the reading with nothing else in it: the two-page
    /// full-screen layout, with every panel put away. Escape leaves it,
    /// as it always has.
    private func enterFocusMode() {
        panel = nil
        guard !twoUp else { return }
        twoUp = true
        proxy.setDisplayMode(.twoUp)
        proxy.automaticallyResize()
    }

    /// Find opens the Search panel rather than silently jumping, so the
    /// reader can see every match and choose.
    private func openSearch(with selection: String) {
        panel = .search
        if !selection.isEmpty { proxy.find(selection) }
    }

    /// Maps the selected-text "Annotate" commands to the highlight they make.
    private func annotateHighlightType(for id: String) -> PDFHighlightType? {
        switch id {
        case "sel.annotate.highlight": .highlight
        case "sel.annotate.important": .important
        case "sel.annotate.quotable": .quotable
        case "sel.annotate.great": .great
        case "sel.annotate.disagree": .disagree
        case "sel.annotate.languageIssue": .languageIssue
        case "sel.annotate.problematic": .problematic
        case "sel.annotate.whatIsThis": .whatIsThis
        default: nil
        }
    }

    // MARK: - Copy formats

    /// The citation, to the app's clipboard when it has one; otherwise
    /// Reader's plain line, “Title” (Author, Date), with the quote before it.
    private func copyCitation(quoting selection: String?) {
        let current = work ?? PDFWork(title: title, contentHash: "", fileURL: url)
        let quoted = selection.map(processed).flatMap { $0.isEmpty ? nil : $0 }
        if let copy = host.copyCitation {
            copy(PDFCitationRequest(work: current, quotedText: quoted,
                                    page: quoted == nil ? nil : proxy.currentPageIndex + 1))
            return
        }
        var line = "\u{201C}\(current.title)\u{201D}"
        let inParens = [current.author, current.date].compactMap { $0 }.filter { !$0.isEmpty }
        if !inParens.isEmpty { line += " (\(inParens.joined(separator: ", ")))" }
        pdfCopyToClipboard(quoted.map { "\u{201C}\($0)\u{201D} — \(line)" } ?? line)
    }

    /// Cleaned text: joins PDF line-break hyphenation and collapses newlines
    /// and runs of spaces into single spaces.
    private func processed(_ text: String) -> String {
        text.replacingOccurrences(of: "-\n", with: "")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Just the raw selection with hard line breaks turned into spaces.
    private func simpleProcessed(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func openWebSearch(_ text: String) {
        let query = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://www.google.com/search?q=\(query)") {
            openURL(url)
        }
    }
}

/// Asks for a locked PDF's password — a secure field and two buttons, in a
/// sheet rather than an alert so a wrong guess can show its error and stay
/// open for another try, which a plain alert (dismissed by any button) can't.
private struct PDFPasswordPrompt: View {
    let error: String?
    let onSubmit: (String) -> Void
    let onCancel: () -> Void

    @State private var password = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Password Protected")
                .font(.headline)
            Text("This PDF needs its password to open.")
                .font(.callout)
                .foregroundStyle(.secondary)
            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(submit)
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                Button("Unlock", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 320)
        #endif
        .onAppear { focused = true }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        onSubmit(password)
    }
}

/// "Add Sticky Note": just the text, since a page note's place is always
/// the current page's own fixed corner, not a choice the composer offers.
private struct PDFStickyNoteComposer: View {
    @Binding var text: String
    /// Whether the note goes where the Note tool was clicked.
    var placed = false
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Sticky Note")
                .font(.headline)
            Text(placed ? "Pinned where you clicked." : "Pinned to the top-right of the current page.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 120)
                .focused($focused)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Save") { onSave(); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        #if os(macOS)
        .frame(width: 360)
        #endif
        .onAppear { focused = true }
    }
}

/// A PDF copy with the reader's annotations written in, on its way to the
/// save panel. Write-only: the reader never opens one of these back up.
struct PDFAnnotatedCopy: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
