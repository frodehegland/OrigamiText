// Ported from reader_macos/Reader macOS and visionOS/ReaderCommands.swift on
// 10 Dec 2026 (Frode: "merge Origami Text into Reader"). Reader had a View
// menu of its own; here the PDF items join this app's View menu, above its
// reading verbs, and answer only while a PDF window is in front. ⌘F, ⌘= and
// ⌘− stay the View menu's Find, Unfold and Fold, which hand themselves to
// the front PDF (ReadingCommands), so one key never means two things in one
// menu bar. Reader's Book submenu stayed behind: the books are this app's
// own EPUB reading. The File menu's Open PDF… and Open Recent PDF are new.
import SwiftUI
import PDFKit

/// The frontmost reader window's own actions — showing a panel, saving an
/// annotated copy. A reference type so it can be published as a focused value
/// without the menu needing to compare closures for equality.
@MainActor
@Observable
final class PDFReaderActions {
    /// Which panel that window is showing, so the menu can tick it.
    var panel: PDFReaderPanel?

    @ObservationIgnored var showPanel: (PDFReaderPanel?) -> Void = { _ in }
    @ObservationIgnored var exportAnnotated: () -> Void = {}
    @ObservationIgnored var focusMode: () -> Void = {}
    /// Converts the PDF into a draft — nil where the host cannot.
    @ObservationIgnored var convertToDraft: (() -> Void)?
    /// Preview's slideshow: one page at a time, full screen.
    @ObservationIgnored var slideshow: () -> Void = {}
    #if os(macOS)
    /// Everything else Preview does (PDFPreviewController.swift).
    @ObservationIgnored var preview: PDFPreviewController?
    #endif

    /// Shows a panel, or puts it away if it is already showing.
    func toggle(_ candidate: PDFReaderPanel) {
        showPanel(panel == candidate ? nil : candidate)
    }
}

extension FocusedValues {
    /// The frontmost open PDF's proxy, so the View menu can drive whichever
    /// reader window is focused.
    @Entry var pdfReaderProxy: PDFReaderProxy?
    @Entry var pdfReaderActions: PDFReaderActions?
}

#if os(macOS)
/// The View menu's PDF items — the reader's panels, plus the Display submenu
/// from the old Reader, wired to the frontmost reader window. Every item is
/// disabled unless a PDF window is frontmost.
struct PDFReaderViewCommands: Commands {
    @FocusedValue(\.pdfReaderProxy) private var proxy
    @FocusedValue(\.pdfReaderActions) private var actions

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Menu("PDF") {
                // The panels: bare reading is the default, and each of these
                // is one keystroke away and one keystroke gone again. Search
                // is ⌘F, through the View menu's Find. The keys are worn
                // only while a PDF is in front: a disabled item holding ⌘1
                // swallows the key, and the Format menu's Heading 1 behind
                // it would never hear it (10 Dec 2026).
                Group {
                    panelButton(.contents)
                        .keyboardShortcut(whileReading(PDFReaderPanel.contents.shortcut, .command))
                    panelButton(.highlights)
                        .keyboardShortcut(whileReading(PDFReaderPanel.highlights.shortcut, .command))
                    panelButton(.search)
                    panelButton(.info)
                        .keyboardShortcut(whileReading(PDFReaderPanel.info.shortcut, [.command, .option]))

                    // Preview's further sidebars, opened from here whether
                    // or not Settings ▸ PDF puts them on the rail.
                    panelButton(.thumbnails)
                        .keyboardShortcut(whileReading(PDFReaderPanel.thumbnails.shortcut, [.command, .option]))
                    panelButton(.bookmarks)
                        .keyboardShortcut(whileReading(PDFReaderPanel.bookmarks.shortcut, [.command, .option]))
                    Button("Contact Sheet") { preview?.contactSheet.toggle() }
                        .keyboardShortcut(whileReading("6", [.command, .option]))

                    // Escape puts a panel away too; Reader's ⌘. is left to
                    // the sheets and dialogs that cancel with it.
                    Button("Hide Panel") { actions?.showPanel(nil) }
                        .disabled(actions?.panel == nil)

                    Divider()

                    Button(PDFReaderSettings.shared.pdfShowMarkupToolbar ? "Hide Markup Toolbar" : "Show Markup Toolbar") {
                        PDFReaderSettings.shared.pdfShowMarkupToolbar.toggle()
                    }
                    .keyboardShortcut(whileReading("a", [.command, .shift]))

                    // ⇧Space on the page, as the context menu says.
                    Button("Focus Mode") { actions?.focusMode() }
                    Button("Slideshow") { actions?.slideshow() }
                }
                .disabled(actions == nil)

                Menu("Go") {
                    Button("Go to Page…") { preview?.showingGoToPage = true }
                        .keyboardShortcut(whileReading("g", [.command, .option]))
                    Divider()
                    Button("Next Page") { proxy?.nextPage() }
                    Button("Previous Page") { proxy?.previousPage() }
                    Button("First Page") { proxy?.firstPage() }
                    Button("Last Page") { proxy?.lastPage() }
                    Divider()
                    // ⌘[ and ⌘] are the Go menu's Back and Forward, which
                    // hand themselves to the front PDF.
                    Button("Back") { proxy?.goBack() }
                    Button("Forward") { proxy?.goForward() }
                }
                .disabled(proxy == nil)

                Menu("Pages") {
                    Button("Rotate Left") { preview?.rotateCurrent(by: -90) }
                        .keyboardShortcut(whileReading("r", [.command, .shift]))
                    Button("Rotate Right") { preview?.rotateCurrent(by: 90) }
                        .keyboardShortcut(whileReading("r", .command))
                    Button("Rotate All Pages Left") { preview?.rotateAll(by: -90) }
                    Button("Rotate All Pages Right") { preview?.rotateAll(by: 90) }
                    Divider()
                    Button("Crop to Selection") { preview?.cropToSelection() }
                        .keyboardShortcut(whileReading("k", .command))
                    Button("Remove Crop") { preview.map { $0.uncrop(page: $0.currentPage) } }
                    Divider()
                    Button("Insert Blank Page") { preview.map { $0.insertBlankPage(at: $0.currentPage + 1) } }
                    Button("Insert Pages from File…") { preview.map { $0.chooseAndInsertPages(at: $0.currentPage + 1) } }
                    Button("Delete Page") { preview.map { $0.deletePage(at: $0.currentPage) } }
                    Divider()
                    Button("Restore Original Pages") { preview?.restoreOriginalPages() }
                }
                .disabled(preview == nil)

                Menu("Markup") {
                    ForEach(PDFMarkupTool.allCases) { tool in
                        Button {
                            preview?.tools.tool = tool
                        } label: {
                            if preview?.tools.tool == tool {
                                Label(tool.title, systemImage: "checkmark")
                            } else {
                                Text(tool.title)
                            }
                        }
                    }
                    Divider()
                    Button("Highlight Selected Text") { preview?.markSelection(PDFHighlightType.highlight.rawValue) }
                        .keyboardShortcut(whileReading("h", [.command, .control]))
                    Button("Underline Selected Text") { preview?.markSelection(PDFHighlight.underlineTypeID) }
                        .keyboardShortcut(whileReading("u", [.command, .control]))
                    Button("Strike Through Selected Text") { preview?.markSelection(PDFHighlight.strikethroughTypeID) }
                        .keyboardShortcut(whileReading("s", [.command, .control]))
                    Divider()
                    Button("Add Text Box") { preview?.addTextBoxOnCurrentPage() }
                    Button("Add Note") { preview?.addNote() }
                    Menu("Signature") {
                        ForEach(PDFSignatureStore.shared.signatures) { signature in
                            Button(signature.name) { preview?.placeSignature(signature) }
                        }
                        if !PDFSignatureStore.shared.signatures.isEmpty { Divider() }
                        Button("Manage Signatures…") { preview?.showingSignatures = true }
                    }
                    Button("Delete Selected Drawing") { preview?.tools.deleteSelectedDrawing() }
                        .disabled(preview?.tools.selectedDrawingID == nil)
                    Divider()
                    Button(preview?.tools.magnifier == true ? "Hide Magnifier" : "Show Magnifier") {
                        preview?.tools.magnifier.toggle()
                    }
                }
                .disabled(preview == nil)

                Menu("Bookmarks") {
                    Button("Add Bookmark") { preview?.addBookmark() }
                        .keyboardShortcut(whileReading("d", .command))
                    Button("Show Bookmarks") { actions?.showPanel(.bookmarks) }
                }
                .disabled(preview == nil)

                Divider()

                Menu("Display") {
                    Button("Displays as Book") { proxy?.toggleDisplaysAsBook() }
                    Button("Automatically Resize") { proxy?.automaticallyResize() }

                    Divider()

                    Button("Zoom to Fit") { proxy?.zoomToFit() }
                    // ⌘= and ⌘− are the View menu's Unfold and Fold, which
                    // zoom the front PDF.
                    Button("Zoom In") { proxy?.zoomIn() }
                    Button("Zoom Out") { proxy?.zoomOut() }
                    Button("Toggle Zoom") { proxy?.toggleZoom() }
                    Button("Actual Size") { proxy?.actualSize() }
                        .keyboardShortcut(whileReading("0", .command))

                    Divider()

                    Button("Single Page") { proxy?.setDisplayMode(.singlePage) }
                    Button("Single Page Continuous") { proxy?.setDisplayMode(.singlePageContinuous) }
                    Button("Two Pages") { proxy?.setDisplayMode(.twoUp) }
                    Button("Two Pages Continuous") { proxy?.setDisplayMode(.twoUpContinuous) }

                    Divider()

                    Button("Next Page") { proxy?.nextPage() }
                    Button("Previous Page") { proxy?.previousPage() }
                }
                .disabled(proxy == nil)

                Divider()

                Button(preview?.isSpeaking == true ? "Stop Speaking" : "Start Speaking") {
                    guard let preview else { return }
                    if preview.isSpeaking { preview.stopSpeaking() } else { preview.startSpeaking() }
                }
                .disabled(preview == nil)

                Divider()

                Button(preview?.lookingUpMetadata == true ? "Looking Up Metadata…" : "Look Up Metadata Online…") {
                    preview?.checkMetadataNow()
                }
                .disabled(preview == nil || preview?.lookingUpMetadata == true)

                Button("Save Annotated Copy…") { actions?.exportAnnotated() }
                    .disabled(actions == nil)
                // The importer that once took every PDF opened, kept as a
                // deliberate act: the PDF's words into a draft to edit.
                Button("Convert to Draft…") { actions?.convertToDraft?() }
                    .disabled(actions?.convertToDraft == nil)
            }
            Divider()
        }
    }

    private var preview: PDFPreviewController? { actions?.preview }

    /// A shortcut that exists only while a PDF window is in front.
    private func whileReading(_ key: KeyEquivalent, _ modifiers: EventModifiers) -> KeyboardShortcut? {
        actions == nil ? nil : KeyboardShortcut(key, modifiers: modifiers)
    }

    /// One panel's menu item, ticked while that panel is showing.
    @ViewBuilder private func panelButton(_ panel: PDFReaderPanel) -> some View {
        Button {
            actions?.toggle(panel)
        } label: {
            // A checkmark reads better here than "Show"/"Hide" flipping.
            if actions?.panel == panel {
                Label(panel.title, systemImage: "checkmark")
            } else {
                Text(panel.title)
            }
        }
    }
}

/// File ▸ Open PDF… and Open Recent PDF. Also where the PDF windows are
/// opened from: the menu bar's `openWindow` lives at the app level and works
/// with no window open, so it is handed to `PDFOpening` here — the Finder,
/// the sidebar and the citations all open through it.
struct PDFFileCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.pdfReaderActions) private var actions

    private var preview: PDFPreviewController? { actions?.preview }

    var body: some Commands {
        // Handed over as the menu bar is built (and again if it is rebuilt);
        // the assignment is idempotent and observed by nothing.
        let _ = connect()
        CommandGroup(after: .newItem) {
            Button("Open PDF…") { PDFOpening.chooseAndOpen() }
                .keyboardShortcut("o", modifiers: [.command, .option])
            Menu("Open Recent PDF") {
                let recents = PDFRecents.shared.entries
                ForEach(recents) { entry in
                    Button(entry.title) {
                        PDFOpening.open(PDFReaderTarget(entryID: entry.id))
                    }
                    .help(entry.path)
                }
                if !recents.isEmpty { Divider() }
                Button("Clear Menu") { PDFRecents.shared.clear() }
                    .disabled(recents.isEmpty)
            }
        }
        // Preview's File menu, for the PDF in front.
        CommandGroup(after: .importExport) {
            Divider()
            Button("Export PDF…") { preview?.export() }
                .disabled(preview == nil)
            Button("Share PDF…") { preview?.share() }
                .disabled(preview == nil)
            Button("Show PDF in Finder") { preview?.showInFinder() }
                .disabled(preview == nil)
        }
        // Print prints the PDF in front; anywhere else it goes to the
        // window's own print, as the standard item did.
        CommandGroup(replacing: .printItem) {
            Button("Page Setup…") { NSApp.runPageLayout(nil) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Print…") {
                if let preview {
                    preview.printDocument()
                } else {
                    NSApp.sendAction(#selector(NSView.printView(_:)), to: nil, from: nil)
                }
            }
            .keyboardShortcut("p", modifiers: .command)
        }
    }

    private func connect() {
        let openWindow = openWindow
        PDFOpening.openWindow = { target in
            openWindow(id: PDFOpening.windowID, value: target)
        }
    }
}
#endif
