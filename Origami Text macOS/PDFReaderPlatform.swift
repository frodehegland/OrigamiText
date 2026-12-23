// Ported from reader_macos/Reader macOS and visionOS/Platform.swift on
// 10 Dec 2026 (Frode: "merge Origami Text into Reader"): the PDF view
// itself — the Mac's click, Escape, arrow and selection-dot handling, the
// iOS edit-menu commands — the proxy the reading's panels and menus drive
// it through, and the representable that puts it on screen. Reader's
// library-window helpers (full-screen observers, the image shims) stayed
// behind; this app has its own.
import SwiftUI
import PDFKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Copies text to the system pasteboard, whichever platform's it is.
@MainActor func pdfCopyToClipboard(_ string: String) {
    #if os(macOS)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(string, forType: .string)
    #elseif canImport(UIKit)
    UIPasteboard.general.string = string
    #endif
}

#if os(macOS)
/// A `PDFView` that yields the right-click menu to SwiftUI, so the reader's
/// own settings-driven context menu is what appears rather than PDFKit's, and
/// reports the Escape key so the reader can toggle its full-screen two-page
/// layout (PDFView is first responder, so the keypress has to be caught here).
final class ReaderPDFView: PDFView {
    var onEscape: (() -> Void)?
    /// When set (the two-page full-screen layout), the left/right arrows turn
    /// by a spread instead of scrolling; `onArrow(true)` is forward.
    var onArrow: ((Bool) -> Void)?
    /// A plain click on the page (not a text-selection drag) — used to enter the
    /// full-screen two-page layout.
    var onClick: (() -> Void)?
    /// ⇧Space: Focus Mode, as the catalog's View ▸ Focus Mode says. Caught
    /// here rather than as a menu shortcut, so a Shift-Space typed in a
    /// panel's field stays a space (10 Dec 2026).
    var onFocusMode: (() -> Void)?
    /// The selected-text catalog, already filtered by the user's on/off
    /// choices — what the selection dot's menu offers.
    var selectionCommands: [PDFContextCommand] = [] {
        didSet { updateSelectionDot() }
    }
    var onCommand: ((PDFContextCommand) -> Void)?
    /// The markup tools (PDFMarkupTools.swift): while a drawing tool is
    /// chosen the mouse draws rather than selects, and a drawing already
    /// on the page can be picked up, moved and deleted.
    weak var markupTools: PDFMarkupTools?

    /// The chrome ball shown just after a finished selection, as in Author
    /// and Origami Text; clicking it opens the selection's commands.
    private let selectionDot = PDFSelectionDotView()
    /// True between mouse down and up, so the dot stays away while a
    /// selection is still being dragged out.
    private var isTrackingMouse = false
    /// The scroll view's clip view, watched so the dot rides along with the
    /// page as it scrolls.
    private weak var observedClipView: NSClipView?

    private var mouseDownLocation: NSPoint?
    /// Whether text was already selected when the button went down — a click
    /// then means "put the selection away", not "open to read".
    private var hadSelectionAtMouseDown = false
    /// The pending plain-click action, held back until the double-click
    /// interval has passed so a double- or triple-click can still select.
    private var pendingClick: DispatchWorkItem?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUpSelectionDot()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUpSelectionDot()
    }

    override func menu(for event: NSEvent) -> NSMenu? { nil }

    /// Takes the keyboard when the PDF's window shows it, so Space and the
    /// arrows work before any click — a click on the page would open the
    /// two-page layout instead. Never takes it from a field already typing.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        takeKeyboardIfFree()
    }

    func takeKeyboardIfFree() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            let current = window.firstResponder
            if current == nil || current === window || current === window.contentView {
                window.makeFirstResponder(self)
            }
        }
    }

    /// Whether the bottom of `page` is on screen.
    fileprivate func firstPageFootInView(_ page: PDFPage) -> Bool {
        let rect = convert(page.bounds(for: displayBox), from: page)
        return isFlipped ? rect.maxY <= bounds.maxY + 1 : rect.minY >= bounds.minY - 1
    }

    /// ⌘C with an area drawn by Rectangular Selection copies it as a
    /// picture; otherwise the selected words, as ever.
    override func copy(_ sender: Any?) {
        if markupTools?.copyAreaSelection() == true { return }
        super.copy(sender)
    }

    override func mouseDown(with event: NSEvent) {
        if markupTools?.mouseDown(event, in: self) == true {
            pendingClick?.cancel()
            pendingClick = nil
            return
        }
        isTrackingMouse = true
        selectionDot.isHidden = true
        // A second press inside the double-click interval makes the first
        // one part of a word or line selection, so it is no longer a click.
        pendingClick?.cancel()
        pendingClick = nil
        mouseDownLocation = event.locationInWindow
        hadSelectionAtMouseDown = !(currentSelection?.string ?? "").isEmpty
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if markupTools?.mouseDragged(event, in: self) == true { return }
        super.mouseDragged(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        markupTools?.mouseMoved(event, in: self)
    }

    override func mouseUp(with event: NSEvent) {
        if markupTools?.mouseUp(event, in: self) == true {
            isTrackingMouse = false
            return
        }
        super.mouseUp(with: event)
        isTrackingMouse = false
        updateSelectionDot()
        defer { mouseDownLocation = nil }
        // Only a single plain click that didn't drag, on a page with nothing
        // selected before or after, counts as "open to read". Selecting text
        // — by dragging, double-clicking a word, triple-clicking a line, or
        // shift-clicking to extend — must never trigger it; nor must the
        // click that dismisses a selection, nor a click on a link, highlight
        // or note, which `super.mouseUp` has already acted on.
        guard let start = mouseDownLocation, event.clickCount == 1,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
              !hadSelectionAtMouseDown else { return }
        let end = event.locationInWindow
        let moved = hypot(end.x - start.x, end.y - start.y)
        let hasSelection = !(currentSelection?.string ?? "").isEmpty
        guard moved < 4, !hasSelection, !clickedAnnotation(at: end) else { return }
        // Wait to see whether this is the first half of a double-click.
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingClick = nil
            guard (self.currentSelection?.string ?? "").isEmpty else { return }
            self.onClick?()
        }
        pendingClick = work
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
    }

    /// Whether a window-space point lands on an annotation on the page
    /// beneath it — a link (internal `GoTo` or external `URL`), a highlight,
    /// or a note — any of which the click was meant for.
    private func clickedAnnotation(at windowPoint: NSPoint) -> Bool {
        let viewPoint = convert(windowPoint, from: nil)
        guard let page = page(for: viewPoint, nearest: false) else { return false }
        let pagePoint = convert(viewPoint, to: page)
        return page.annotation(at: pagePoint) != nil
    }

    // MARK: Selection dot

    private func setUpSelectionDot() {
        selectionDot.isHidden = true
        selectionDot.onClick = { [weak self] in self?.showSelectionMenu() }
        addSubview(selectionDot)
        // Mouse moves reach the markup tools' magnifier and cursors.
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
        let center = NotificationCenter.default
        for name in [Notification.Name.PDFViewSelectionChanged, .PDFViewScaleChanged,
                     .PDFViewDisplayModeChanged, .PDFViewDocumentChanged] {
            center.addObserver(self, selector: #selector(selectionGeometryChanged),
                               name: name, object: self)
        }
    }

    override func layout() {
        super.layout()
        observeScrolling()
        updateSelectionDot()
    }

    /// Starts watching PDFKit's own scroll view, once it exists, so the dot
    /// follows the selection as the page moves under it.
    private func observeScrolling() {
        guard observedClipView == nil,
              let clip = Self.firstScrollView(in: self)?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(selectionGeometryChanged),
                                               name: NSView.boundsDidChangeNotification, object: clip)
        observedClipView = clip
    }

    private static func firstScrollView(in view: NSView) -> NSScrollView? {
        for subview in view.subviews {
            if let scroll = subview as? NSScrollView { return scroll }
            if let scroll = firstScrollView(in: subview) { return scroll }
        }
        return nil
    }

    @objc private func selectionGeometryChanged() {
        updateSelectionDot()
    }

    /// Places the dot just after the last character of the selection, on
    /// that line's centre — or hides it when there is no settled selection,
    /// no command to offer, or the selection's end is scrolled out of view.
    private func updateSelectionDot() {
        guard !isTrackingMouse, !selectionCommands.isEmpty,
              let selection = currentSelection,
              !(selection.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let line = selection.selectionsByLine().last,
              let page = line.pages.last else {
            selectionDot.isHidden = true
            return
        }
        let lineRect = convert(line.bounds(for: page), from: page)
        guard !lineRect.isEmpty else {
            selectionDot.isHidden = true
            return
        }
        let side = PDFSelectionDotView.side
        var frame = CGRect(x: lineRect.maxX + 2, y: lineRect.midY - side / 2,
                           width: side, height: side)
        // Keep it on the page's side of the window's edge.
        frame.origin.x = min(frame.origin.x, bounds.maxX - side)
        selectionDot.frame = frame
        selectionDot.isHidden = !bounds.contains(CGPoint(x: frame.midX, y: frame.midY))
        // PDFKit may add views of its own; the dot stays on top of them.
        if subviews.last !== selectionDot {
            addSubview(selectionDot, positioned: .above, relativeTo: nil)
        }
    }

    /// The selection's commands, popped up just below the dot.
    private func showSelectionMenu() {
        guard !selectionCommands.isEmpty else { return }
        let menu = selectionCommands.nsMenu { [weak self] command in
            self?.onCommand?(command)
        }
        let below = selectionDot.isFlipped ? selectionDot.bounds.maxY : selectionDot.bounds.minY
        menu.popUp(positioning: nil, at: NSPoint(x: selectionDot.bounds.midX, y: below),
                   in: selectionDot)
    }

    override func keyDown(with event: NSEvent) {
        // The markup tools first: Delete takes away the drawing picked up,
        // ` is the magnifier.
        if markupTools?.keyDown(event, in: self) == true { return }
        // Home and End: the first and last page, as in Preview.
        if event.keyCode == 115, let first = document?.page(at: 0) {   // Home
            go(to: first)
            return
        }
        if event.keyCode == 119, let doc = document, let last = doc.page(at: doc.pageCount - 1) {   // End
            go(to: last)
            return
        }
        // On the first page, Space and → move on to the second, so a
        // just-opened PDF (a cover, a title page) reads on from the
        // keyboard straight away (23 Dec 2026, Frode). Space only when
        // the first page's foot is already in view, so a zoomed-in
        // cover still scrolls down first.
        let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.numericPad, .function]).isEmpty
        if plain, onArrow == nil, let doc = document, doc.pageCount > 1,
           let page = currentPage, doc.index(for: page) == 0,
           event.keyCode == 124 || (event.keyCode == 49 && firstPageFootInView(page)) {
            goToNextPage(nil)
            return
        }
        switch event.keyCode {
        case 53:   // Escape
            onEscape?()
            return
        case 49 where onFocusMode != nil
            && event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .shift:   // ⇧Space
            onFocusMode?()
            return
        case 124 where onArrow != nil:   // Right arrow
            onArrow?(true)
            return
        case 123 where onArrow != nil:   // Left arrow
            onArrow?(false)
            return
        default:
            super.keyDown(with: event)
        }
    }
}

/// The selection dot as an AppKit view living inside the `PDFView`, so it
/// takes its own clicks — a press on it never reaches PDFKit and so never
/// clears the selection it is offering commands for. It lifts on hover.
private final class PDFSelectionDotView: NSHostingView<SelectionDot> {
    static let dotSize: CGFloat = 18
    /// Room around the ball for its shadow and its hover lift.
    static let side: CGFloat = 28

    var onClick: (() -> Void)?

    private var lifted = false {
        didSet { rootView = SelectionDot(size: Self.dotSize, lifted: lifted) }
    }

    convenience init() {
        self.init(rootView: SelectionDot(size: Self.dotSize))
    }

    required init(rootView: SelectionDot) {
        super.init(rootView: rootView)
        sizingOptions = []
        frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        toolTip = "Commands for the selection"
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    required init?(coder: NSCoder) {
        fatalError("PDFSelectionDotView is built in code only")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { lifted = true }
    override func mouseExited(with event: NSEvent) { lifted = false }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func rightMouseDown(with event: NSEvent) { onClick?() }
}

/// Sizes the hosting window to a PDF page's shape the first time the page size
/// is known, so a PDF opens fitting its page rather than a cropped default. The
/// content keeps that aspect ratio as the user resizes.
struct PDFWindowPageSizer: NSViewRepresentable {
    var pageSize: CGSize?

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let pageSize, pageSize.width > 0, pageSize.height > 0,
              !context.coordinator.didSize else { return }
        DispatchQueue.main.async {
            guard let window = nsView.window, !context.coordinator.didSize else { return }
            context.coordinator.didSize = true

            let aspect = pageSize.width / pageSize.height
            let visible = (window.screen ?? NSScreen.main)?.visibleFrame.size
                ?? CGSize(width: 1440, height: 900)
            // Aim for a tall, readable page, bounded to the screen with a margin.
            var height = min(visible.height * 0.92, 1000)
            var width = height * aspect
            if width > visible.width * 0.92 {
                width = visible.width * 0.92
                height = width / aspect
            }
            window.setContentSize(CGSize(width: width, height: height))
            window.contentAspectRatio = pageSize
            window.center()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var didSize = false }
}

/// Toggles the hosting window in and out of native full screen to match a
/// bound flag — used to show the PDF two-up, filling the screen, on Escape.
/// Full screen entered or left some other way (the green button, ⌃⌘F) is
/// reported back, so the flag follows the window rather than pushing it
/// back where it was.
struct PDFWindowFullScreen: NSViewRepresentable {
    var active: Bool
    var onChange: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ nsView: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onChange = onChange
        let active = active
        DispatchQueue.main.async {
            guard let window = nsView.window else { return }
            coordinator.watch(window)
            guard !coordinator.inTransition else { return }
            let isFullScreen = window.styleMask.contains(.fullScreen)
            if active != isFullScreen {
                coordinator.inTransition = true
                window.toggleFullScreen(nil)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject {
        var onChange: (Bool) -> Void = { _ in }
        var inTransition = false
        private weak var watched: NSWindow?

        func watch(_ window: NSWindow) {
            guard watched !== window else { return }
            let center = NotificationCenter.default
            if let watched {
                center.removeObserver(self, name: nil, object: watched)
            }
            watched = window
            center.addObserver(self, selector: #selector(transitionBegan),
                               name: NSWindow.willEnterFullScreenNotification, object: window)
            center.addObserver(self, selector: #selector(transitionBegan),
                               name: NSWindow.willExitFullScreenNotification, object: window)
            center.addObserver(self, selector: #selector(transitionEnded),
                               name: NSWindow.didEnterFullScreenNotification, object: window)
            center.addObserver(self, selector: #selector(transitionEnded),
                               name: NSWindow.didExitFullScreenNotification, object: window)
        }

        @objc private func transitionBegan() { inTransition = true }

        @objc private func transitionEnded() {
            inTransition = false
            onChange(watched?.styleMask.contains(.fullScreen) ?? false)
        }
    }
}
#elseif os(iOS)
/// On iOS, PDFKit's own long-press already drives text selection; a SwiftUI
/// `.contextMenu` would add a second long-press that wins the gesture race
/// and blocks selection outright (visible as "nothing can be selected at
/// all"). So the reader's commands are added straight into PDFKit's own
/// selection edit menu instead, UIKit's native way to extend it.
final class ReaderPDFView: PDFView {
    /// The selected-text catalog, already filtered by the user's on/off
    /// choices — same list `PDFContextCommandMenuContent` renders on macOS.
    var selectionCommands: [PDFContextCommand] = []
    var onCommand: ((PDFContextCommand) -> Void)?

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context,
              !(currentSelection?.string ?? "").isEmpty,
              !selectionCommands.isEmpty else { return }
        builder.insertElements(selectionCommands.uiMenuElements { [weak self] in self?.onCommand?($0) },
                               atStartOfMenu: .root)
    }
}
#else
final class ReaderPDFView: PDFView {}
#endif

#if !os(macOS)
/// The Mac's markup tools (PDFMarkupTools.swift) — nothing elsewhere, so
/// the reading can name them on every platform.
final class PDFMarkupTools {}
#endif

// `quadrilateralPoints` is `[NSValue]`, and Foundation spells boxing a point
// differently on each platform — AppKit's `point:`, UIKit's `cgPoint:`.
#if os(macOS)
private func pdfBoxedPoint(_ point: CGPoint) -> NSValue { NSValue(point: point) }
#else
private func pdfBoxedPoint(_ point: CGPoint) -> NSValue { NSValue(cgPoint: point) }
#endif

/// One occurrence of a search term in the open document.
struct PDFSearchHit: Identifiable, Hashable {
    let id = UUID()
    let pageIndex: Int
    /// The matched words in their surrounding sentence, for the results list.
    let snippet: String
    /// The page-space rect of the match, so selecting the hit can show it.
    let rect: CGRect
}

/// The bridge between SwiftUI and the live `PDFView`: it holds a weak handle
/// on the view so the reader can ask "is there a selection?", turn one into a
/// persistent highlight, and drive navigation for the reader's panels.
/// `@Observable` so the chrome reacts as the page and selection change.
@MainActor
@Observable
final class PDFReaderProxy {
    @ObservationIgnored weak var view: PDFView?
    var hasSelection = false
    /// The page being read, 0-based — published so the panels can follow along.
    var currentPageIndex = 0
    /// The mark a colour popover should be open for, if any — set right
    /// after a fresh "Custom Color…" mark is made, so the Highlights panel
    /// (which shares this same proxy) opens straight to it rather than the
    /// reader having to find the mark and ask again.
    var pendingColorEdit: UUID?

    /// The annotations painted for each stored mark, so removing a mark from
    /// the list can take its annotation off the page exactly, rather than
    /// hunting for something that looks like it.
    @ObservationIgnored private var drawn: [UUID: [(page: PDFPage, annotation: PDFAnnotation)]] = [:]
    /// The same, for page notes — kept separate from `drawn` because a
    /// `PDFPageNote` paints one `/Text` plus its paired `/Popup`, not a
    /// `/PDFHighlight` per page.
    @ObservationIgnored private var stickyDrawn: [UUID: (page: PDFPage, note: PDFAnnotation, popup: PDFAnnotation)] = [:]
    /// The same, for the markup tools' drawings (painted on the Mac by
    /// PDFMarkupTools.swift).
    @ObservationIgnored var drawingDrawn: [UUID: (page: PDFPage, annotation: PDFAnnotation)] = [:]
    /// Each page's own rotation and crop box as the file has them, keyed by
    /// the page itself (it keeps its key when pages are moved), so a turn
    /// or a crop taken back restores exactly what was there.
    @ObservationIgnored var baseGeometry: [ObjectIdentifier: (rotation: Int, crop: CGRect)] = [:]
    /// What Escape does in this reading — handed to the app's key monitor,
    /// which catches Escape wherever the focus is in the PDF's window.
    @ObservationIgnored var onEscape: (() -> Void)?
    /// Bumped whenever pages are turned, cropped, added, taken out or moved,
    /// so thumbnails redraw.
    var structureStamp = 0
    /// The Search panel's last term — what Find Next and Find Previous
    /// (⌘G, ⇧⌘G) look for when nothing is selected.
    @ObservationIgnored var lastSearchTerm = ""

    var pageCount: Int { view?.document?.pageCount ?? 0 }

    var selectedText: String? {
        let text = view?.currentSelection?.string
        return (text?.isEmpty == false) ? text : nil
    }

    /// Turns the current selection into a highlight of the given type: paints
    /// the annotation onto the page(s) at once and returns the model to
    /// persist. Nil when nothing is selected. `color`, when given, overrides
    /// the category's own color — a reader's custom choice rather than the
    /// category's stock pastel.
    func makeHighlight(type: PDFHighlightType, note: String? = nil, color: PDFMarkColor? = nil) -> PDFHighlight? {
        makeMark(typeID: type.rawValue, note: note, color: color)
    }

    /// Turns the current selection into a strikethrough.
    func makeStrikethrough() -> PDFHighlight? {
        makeMark(typeID: PDFHighlight.strikethroughTypeID)
    }

    /// Turns the current selection into an underline — Preview's ⌃⌘U.
    func makeUnderline() -> PDFHighlight? {
        makeMark(typeID: PDFHighlight.underlineTypeID)
    }

    private func makeMark(typeID: String, note: String? = nil, color: PDFMarkColor? = nil) -> PDFHighlight? {
        guard let view, let doc = view.document,
              let selection = view.currentSelection, !(selection.string ?? "").isEmpty
        else { return nil }

        // One region per text line, which is exactly one PDF quad per line.
        var regions: [PDFHighlight.Region] = []
        for lineSelection in selection.selectionsByLine() {
            guard let page = lineSelection.pages.first else { continue }
            let bounds = lineSelection.bounds(for: page)
            guard !bounds.isEmpty else { continue }
            regions.append(.init(page: doc.index(for: page), rect: bounds))
        }
        guard !regions.isEmpty else { return nil }

        let mark = PDFHighlight(typeID: typeID, text: selection.string ?? "",
                             note: note, regions: regions, customColor: color)
        draw(mark, in: doc)
        view.clearSelection()
        return mark
    }

    /// Re-draws stored marks onto the freshly loaded document.
    func apply(_ highlights: [PDFHighlight]) {
        guard let doc = view?.document else { return }
        drawn.removeAll()
        for highlight in highlights { draw(highlight, in: doc) }
    }

    /// Paints one mark: **one annotation per page**, carrying that page's
    /// lines as `/QuadPoints`. That is the shape legacy Reader wrote and the
    /// shape other PDF readers expect — an annotation per line would show as
    /// a dozen separate marks in Preview and in the old app.
    private func draw(_ highlight: PDFHighlight, in doc: PDFDocument) {
        var painted: [(page: PDFPage, annotation: PDFAnnotation)] = []

        for (pageIndex, regions) in Dictionary(grouping: highlight.regions, by: \.page) {
            guard pageIndex >= 0, pageIndex < doc.pageCount,
                  let page = doc.page(at: pageIndex)
            else { continue }
            let rects = regions.map(\.rect).filter { !$0.isEmpty }
            guard !rects.isEmpty else { continue }
            let bounds = rects.reduce(CGRect.null) { $0.union($1) }
            guard !bounds.isNull, !bounds.isEmpty else { continue }

            let annotation = PDFAnnotation(bounds: bounds, forType: highlight.subtype,
                                           withProperties: nil)
            // Bounds-relative, because PDFKit adds the origin back on write.
            annotation.quadrilateralPoints = rects.flatMap { rect -> [NSValue] in
                let r = rect.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
                return [pdfBoxedPoint(CGPoint(x: r.minX, y: r.maxY)),
                        pdfBoxedPoint(CGPoint(x: r.maxX, y: r.maxY)),
                        pdfBoxedPoint(CGPoint(x: r.minX, y: r.minY)),
                        pdfBoxedPoint(CGPoint(x: r.maxX, y: r.minY))]
            }
            annotation.color = highlight.drawColor
            annotation.contents = highlight.text
            page.addAnnotation(annotation)
            painted.append((page, annotation))
        }
        drawn[highlight.id] = painted
    }

    /// Takes a mark's annotation back off the page.
    func erase(_ highlight: PDFHighlight) {
        for painted in drawn[highlight.id] ?? [] {
            painted.page.removeAnnotation(painted.annotation)
        }
        drawn[highlight.id] = nil
    }

    /// Re-paints a mark whose colour or category changed.
    func redraw(_ highlight: PDFHighlight) {
        guard let doc = view?.document else { return }
        erase(highlight)
        draw(highlight, in: doc)
    }

    // MARK: - Page notes

    /// Re-draws stored page notes onto the freshly loaded document — the
    /// sticky-note counterpart to `apply(_:)`.
    func applyPageNotes(_ notes: [PDFPageNote]) {
        guard let doc = view?.document else { return }
        stickyDrawn.removeAll()
        for note in notes { drawSticky(note, in: doc) }
    }

    /// Paints one page note: a `/Text` icon at its point, with the paired
    /// `/Popup` PDFKit shows its text in — the same two-annotation shape
    /// `PDFMarkWriter.writeNote` writes on export.
    private func drawSticky(_ note: PDFPageNote, in doc: PDFDocument) {
        guard note.page >= 0, note.page < doc.pageCount, let page = doc.page(at: note.page) else { return }
        let bounds = CGRect(origin: note.point, size: CGSize(width: 24, height: 24))
        let annotation = PDFAnnotation(bounds: bounds, forType: .text, withProperties: nil)
        annotation.contents = note.text
        page.addAnnotation(annotation)
        let popup = PDFAnnotation(bounds: CGRect(x: note.point.x, y: note.point.y - 40, width: 200, height: 40),
                                  forType: .popup, withProperties: nil)
        popup.contents = note.text
        page.addAnnotation(popup)
        stickyDrawn[note.id] = (page, annotation, popup)
    }

    /// Paints a freshly made page note — the sticky-note counterpart to how
    /// `makeHighlight` both builds and paints a mark in one call. A
    /// `PDFPageNote` needs no live PDF selection to build, so making it and
    /// painting it are two separate steps instead.
    func drawSticky(_ note: PDFPageNote) {
        guard let doc = view?.document else { return }
        drawSticky(note, in: doc)
    }

    /// Takes every mark and page note this reading painted back off the
    /// pages — the first half of repainting the whole markup after an undo
    /// or a rearrangement of pages.
    func eraseAllMarks() {
        for painted in drawn.values.joined() {
            painted.page.removeAnnotation(painted.annotation)
        }
        drawn.removeAll()
        for painted in stickyDrawn.values {
            painted.page.removeAnnotation(painted.note)
            painted.page.removeAnnotation(painted.popup)
        }
        stickyDrawn.removeAll()
    }

    /// Takes a page note's annotations back off the page.
    func eraseSticky(_ note: PDFPageNote) {
        if let painted = stickyDrawn[note.id] {
            painted.page.removeAnnotation(painted.note)
            painted.page.removeAnnotation(painted.popup)
        }
        stickyDrawn[note.id] = nil
    }

    /// Re-paints a page note whose text changed — PDFKit's own popup
    /// doesn't live-update, so the icon is simplest replaced outright.
    func redrawSticky(_ note: PDFPageNote) {
        guard let doc = view?.document else { return }
        eraseSticky(note)
        drawSticky(note, in: doc)
    }

    /// Brings a page note into view, the sticky-note counterpart to
    /// `reveal(_:)`.
    func revealPageNote(_ note: PDFPageNote) {
        guard let view, let doc = view.document,
              note.page >= 0, note.page < doc.pageCount,
              let page = doc.page(at: note.page)
        else { return }
        view.go(to: CGRect(origin: note.point, size: CGSize(width: 24, height: 24)), on: page)
        currentPageIndex = note.page
    }

    /// A sensible fixed spot for a freshly added note — the top-right of
    /// the page, inset, matching where Preview and Acrobat place a new one.
    /// There is no click-to-place: that needs page-point hit-testing this
    /// screen doesn't have on iOS today, and is its own, bigger feature.
    func defaultStickyPoint(onPage index: Int) -> CGPoint? {
        guard let doc = view?.document, let page = doc.page(at: index) else { return nil }
        let bounds = page.bounds(for: .cropBox)
        return CGPoint(x: bounds.maxX - 36, y: bounds.maxY - 36)
    }

    // MARK: - Navigation (driven by the reader's panels)

    /// Scrolls to the top of a page.
    func go(toPage index: Int) {
        guard let view, let doc = view.document,
              index >= 0, index < doc.pageCount, let page = doc.page(at: index)
        else { return }
        let top = page.bounds(for: .cropBox).maxY
        view.go(to: PDFDestination(page: page, at: CGPoint(x: 0, y: top)))
        currentPageIndex = index
    }

    /// Brings a stored mark into view and selects its text, so clicking it in
    /// the Highlights panel lands on the passage it came from.
    func reveal(_ highlight: PDFHighlight) {
        guard let view, let doc = view.document,
              let region = highlight.regions.min(by: { $0.page < $1.page }),
              region.page >= 0, region.page < doc.pageCount,
              let page = doc.page(at: region.page)
        else { return }
        view.go(to: region.rect, on: page)
        currentPageIndex = region.page
        if let selection = page.selection(for: region.rect) {
            view.setCurrentSelection(selection, animate: true)
        }
    }

    /// Every occurrence of `text`, for the Search panel. Runs synchronously
    /// against PDFKit's own index, which is fast enough for a paper; a very
    /// long book is worth moving to `findString` with a delegate later.
    func matches(for text: String, limit: Int = 200) -> [PDFSearchHit] {
        guard let doc = view?.document else { return [] }
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2 else { return [] }

        return doc.findString(term, withOptions: [.caseInsensitive])
            .prefix(limit)
            .compactMap { selection -> PDFSearchHit? in
                guard let page = selection.pages.first else { return nil }
                return PDFSearchHit(pageIndex: doc.index(for: page),
                                       snippet: snippet(around: selection, on: page, term: term),
                                       rect: selection.bounds(for: page))
            }
    }

    /// The match with a few words either side, so the results list reads as
    /// sentences rather than as a column of the same word.
    private func snippet(around selection: PDFSelection, on page: PDFPage,
                         term: String) -> String {
        let pageText = page.string ?? ""
        let matched = selection.string ?? term
        guard let range = pageText.range(of: matched) else { return matched }
        let lead = pageText.index(range.lowerBound,
                                  offsetBy: -60,
                                  limitedBy: pageText.startIndex) ?? pageText.startIndex
        let trail = pageText.index(range.upperBound,
                                   offsetBy: 60,
                                   limitedBy: pageText.endIndex) ?? pageText.endIndex
        return pageText[lead..<trail]
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Shows one search result.
    func go(to hit: PDFSearchHit) {
        guard let view, let doc = view.document,
              hit.pageIndex >= 0, hit.pageIndex < doc.pageCount,
              let page = doc.page(at: hit.pageIndex)
        else { return }
        view.go(to: hit.rect, on: page)
        currentPageIndex = hit.pageIndex
        if let selection = page.selection(for: hit.rect) {
            view.setCurrentSelection(selection, animate: true)
        }
    }

    // MARK: - Display controls (driven by the View ▸ PDF ▸ Display menu)

    func zoomIn() { view?.zoomIn(nil) }
    func zoomOut() { view?.zoomOut(nil) }
    /// 100% — one point per point.
    func actualSize() { view?.scaleFactor = 1 }
    /// Fit the page to the view.
    func zoomToFit() {
        guard let view else { return }
        view.scaleFactor = view.scaleFactorForSizeToFit
    }
    /// Flip between actual size and fit-to-view.
    func toggleZoom() {
        guard let view else { return }
        let atActualSize = abs(view.scaleFactor - 1) < 0.01
        view.scaleFactor = atActualSize ? view.scaleFactorForSizeToFit : 1
    }
    /// Keep the page auto-scaled to the window as it resizes.
    func automaticallyResize() { view?.autoScales = true }

    func setDisplayMode(_ mode: PDFDisplayMode) { view?.displayMode = mode }
    var displayMode: PDFDisplayMode { view?.displayMode ?? .singlePageContinuous }

    /// The book layout: a cover page alone, the rest in facing pairs.
    func toggleDisplaysAsBook() { view?.displaysAsBook.toggle() }
    var displaysAsBook: Bool { view?.displaysAsBook ?? false }

    func nextPage() { view?.goToNextPage(nil) }
    func previousPage() { view?.goToPreviousPage(nil) }
    var canGoNext: Bool { view?.canGoToNextPage ?? false }
    var canGoPrevious: Bool { view?.canGoToPreviousPage ?? false }

    /// Jumps the display by `delta` pages from the current page — used to turn
    /// a two-page spread forward (+2) or back (−2) with the arrow keys.
    func turnPages(_ delta: Int) {
        guard let view, let doc = view.document, let current = view.currentPage else { return }
        let target = max(0, min(doc.index(for: current) + delta, doc.pageCount - 1))
        if let page = doc.page(at: target) { view.go(to: page) }
    }

    /// Finds the next occurrence of `text` after the current selection and
    /// scrolls it into view — the "Find in Document" action.
    func find(_ text: String) {
        guard let view, let doc = view.document, !text.isEmpty else { return }
        if let found = doc.findString(text, fromSelection: view.currentSelection,
                                      withOptions: [.caseInsensitive]) {
            view.setCurrentSelection(found, animate: true)
            view.go(to: found)
        }
    }

    /// Finds the previous occurrence of `text` before the current selection
    /// — Find Previous (⇧⌘G).
    func findPrevious(_ text: String) {
        guard let view, let doc = view.document, !text.isEmpty else { return }
        if let found = doc.findString(text, fromSelection: view.currentSelection,
                                      withOptions: [.caseInsensitive, .backwards]) {
            view.setCurrentSelection(found, animate: true)
            view.go(to: found)
        }
    }

    /// Every match of the Search panel's term washed on the page at once,
    /// as Preview shows them; an empty term clears them.
    func highlightAll(_ text: String) {
        guard let view, let doc = view.document else { return }
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2 else {
            view.highlightedSelections = nil
            return
        }
        let found = doc.findString(term, withOptions: [.caseInsensitive])
        for selection in found {
            #if os(macOS)
            selection.color = NSColor.findHighlightColor.withAlphaComponent(0.5)
            #else
            selection.color = UIColor.systemYellow.withAlphaComponent(0.5)
            #endif
        }
        view.highlightedSelections = found.isEmpty ? nil : Array(found.prefix(500))
    }

    // MARK: - Moving about (Go menu)

    func goBack() { view?.goBack(nil) }
    func goForward() { view?.goForward(nil) }
    var canGoBack: Bool { view?.canGoBack ?? false }
    var canGoForward: Bool { view?.canGoForward ?? false }
    func firstPage() { go(toPage: 0) }
    func lastPage() { go(toPage: max(0, pageCount - 1)) }

    /// The page's printed label ("iv", "12") where the PDF gives one, else
    /// its number.
    func label(ofPage index: Int) -> String {
        guard let page = view?.document?.page(at: index) else { return "\(index + 1)" }
        let label = page.label?.trimmingCharacters(in: .whitespaces) ?? ""
        return label.isEmpty ? "\(index + 1)" : label
    }

    /// The page a typed number or printed label names: a label first
    /// ("xii", "A-3"), then a plain page number counted from 1.
    func pageIndex(named text: String) -> Int? {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty, let doc = view?.document else { return nil }
        for index in 0..<doc.pageCount
        where doc.page(at: index)?.label?.caseInsensitiveCompare(wanted) == .orderedSame {
            return index
        }
        if let number = Int(wanted), number >= 1, number <= doc.pageCount { return number - 1 }
        return nil
    }

    /// Reads the page the view is showing back into `currentPageIndex`.
    func syncCurrentPage() {
        guard let view, let doc = view.document, let page = view.currentPage else { return }
        let index = doc.index(for: page)
        if index != currentPageIndex { currentPageIndex = index }
    }
}

/// A full, scrollable PDF for reading. `PDFView` lives in PDFKit on every
/// platform, but SwiftUI reaches AppKit and UIKit through different
/// representable protocols, so the view is spelled once per family here and
/// exposes one `PDFReaderView` to the rest of the app. It draws `highlights`
/// as the document loads and reports selections through `proxy`.
#if os(macOS)
struct PDFReaderView: NSViewRepresentable {
    let document: PDFDocument?
    var highlights: [PDFHighlight] = []
    var pageNotes: [PDFPageNote] = []
    var proxy: PDFReaderProxy?
    /// The page to land on when the document loads, 1-based — set when the
    /// reader was opened from a note written on that page.
    var initialPage: Int?
    /// The page layout — single-page continuous when reading, two-up when the
    /// full-screen book layout is on.
    var displayMode: PDFDisplayMode = .singlePageContinuous
    /// A cover page alone, the rest in facing pairs — Settings ▸ PDF's default.
    var initialDisplaysAsBook: Bool = false
    /// Whether the page opens scaled to fit the window (true) or at its true
    /// size (false) — Settings ▸ PDF's default.
    var initialZoomToFit: Bool = true
    /// Called when the reader has focus and Escape is pressed.
    var onEscape: (() -> Void)?
    /// When set, the left/right arrows turn by a spread; `true` is forward.
    var onArrow: ((Bool) -> Void)?
    /// A plain click on the page — used to enter the two-page full screen.
    var onClick: (() -> Void)?
    /// ⇧Space on the page — Focus Mode.
    var onFocusMode: (() -> Void)?
    /// The selected-text catalog the selection dot offers, and where its
    /// commands land.
    var selectionCommands: [PDFContextCommand] = []
    var onCommand: ((PDFContextCommand) -> Void)?
    /// The markup tools the mouse answers to (PDFMarkupTools.swift).
    var markupTools: PDFMarkupTools?
    /// Told once a new document is in the view and its marks painted.
    var onDocumentLoaded: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(proxy: proxy) }

    func makeNSView(context: Context) -> PDFView {
        let view = ReaderPDFView()
        view.markupTools = markupTools
        markupTools?.view = view
        if let proxy { PDFKeyReader.shared.register(proxy) }
        view.onEscape = onEscape
        view.onArrow = onArrow
        view.onClick = onClick
        view.onFocusMode = onFocusMode
        view.onCommand = onCommand
        view.selectionCommands = selectionCommands
        context.coordinator.attach(to: view)
        proxy?.view = view
        configure(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        proxy?.view = view
        (view as? ReaderPDFView)?.onEscape = onEscape
        (view as? ReaderPDFView)?.onArrow = onArrow
        (view as? ReaderPDFView)?.onClick = onClick
        (view as? ReaderPDFView)?.onFocusMode = onFocusMode
        (view as? ReaderPDFView)?.onCommand = onCommand
        (view as? ReaderPDFView)?.markupTools = markupTools
        markupTools?.view = view as? ReaderPDFView
        if let view = view as? ReaderPDFView, view.selectionCommands != selectionCommands {
            view.selectionCommands = selectionCommands
        }
        // Display mode is driven imperatively (Escape and the View ▸ PDF ▸ Display
        // menu) through the proxy, so it is set once at configure and never
        // reset here — otherwise a re-render would undo the user's choice.
        syncDocument(view, coordinator: context.coordinator)
    }
}
#else
struct PDFReaderView: UIViewRepresentable {
    let document: PDFDocument?
    var highlights: [PDFHighlight] = []
    var pageNotes: [PDFPageNote] = []
    var proxy: PDFReaderProxy?
    /// The page to land on when the document loads, 1-based — set when the
    /// reader was opened from a note written on that page.
    var initialPage: Int?
    var displayMode: PDFDisplayMode = .singlePageContinuous
    /// A cover page alone, the rest in facing pairs — Settings ▸ PDF's default.
    var initialDisplaysAsBook: Bool = false
    /// Whether the page opens scaled to fit the window (true) or at its true
    /// size (false) — Settings ▸ PDF's default.
    var initialZoomToFit: Bool = true
    var onEscape: (() -> Void)?
    var onArrow: ((Bool) -> Void)?
    /// Unused on iOS/visionOS (a click-to-fullscreen is a macOS affordance); the
    /// property keeps one `PDFReaderView` API across platforms.
    var onClick: (() -> Void)?
    /// Unused here too: ⇧Space is a keyboard affordance of the Mac's.
    var onFocusMode: (() -> Void)?
    /// iOS only: the selected-text catalog added to PDFKit's own edit menu,
    /// and where its commands land. Unused on visionOS, whose `ReaderPDFView`
    /// carries no selection menu of its own.
    var selectionCommands: [PDFContextCommand] = []
    var onCommand: ((PDFContextCommand) -> Void)?
    /// The Mac's markup tools; never set here.
    var markupTools: PDFMarkupTools?
    /// Told once a new document is in the view and its marks painted.
    var onDocumentLoaded: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(proxy: proxy) }

    func makeUIView(context: Context) -> PDFView {
        let view = ReaderPDFView()
        context.coordinator.attach(to: view)
        proxy?.view = view
        configure(view, coordinator: context.coordinator)
        #if os(iOS) || os(visionOS)
        view.usePageViewController(false)
        #endif
        #if os(iOS)
        view.selectionCommands = selectionCommands
        view.onCommand = onCommand
        #endif
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        proxy?.view = view
        #if os(iOS)
        (view as? ReaderPDFView)?.selectionCommands = selectionCommands
        (view as? ReaderPDFView)?.onCommand = onCommand
        #endif
        syncDocument(view, coordinator: context.coordinator)
    }
}
#endif

extension PDFReaderView {
    /// The reading layout shared by both platforms: the chosen page mode,
    /// continuous vertical scroll, auto-scaled to the view's width.
    fileprivate func configure(_ view: PDFView, coordinator: Coordinator) {
        view.autoScales = initialZoomToFit
        view.displayMode = displayMode
        view.displaysAsBook = initialDisplaysAsBook
        view.displayDirection = .vertical
        if !initialZoomToFit { view.scaleFactor = 1 }
        syncDocument(view, coordinator: coordinator)
    }

    /// Loads a new document once and paints its stored highlights; a repeat
    /// call with the same document is a no-op so annotations are not doubled.
    /// After loading, the view is scrolled to the top of the page it should
    /// open on — the first, or the one a note named — rather than sitting
    /// slightly scrolled down.
    fileprivate func syncDocument(_ view: PDFView, coordinator: Coordinator) {
        guard view.document !== document else { return }
        view.document = document
        proxy?.apply(highlights)
        proxy?.applyPageNotes(pageNotes)
        coordinator.updateSelection(in: view)
        let index = max(0, (initialPage ?? 1) - 1)
        if let landing = document?.page(at: index) ?? document?.page(at: 0) {
            // Run after layout so the destination isn't overridden by the
            // auto-scale / window sizing that follows the document load.
            DispatchQueue.main.async {
                let top = landing.bounds(for: .cropBox).maxY
                view.go(to: PDFDestination(page: landing, at: CGPoint(x: 0, y: top)))
                proxy?.currentPageIndex = document?.index(for: landing) ?? 0
                #if os(macOS)
                (view as? ReaderPDFView)?.takeKeyboardIfFree()
                #endif
            }
        }
        onDocumentLoaded?()
    }

    /// Watches the live `PDFView` for selection changes so the proxy can drive
    /// the selection toolbar.
    @MainActor
    final class Coordinator: NSObject {
        let proxy: PDFReaderProxy?
        init(proxy: PDFReaderProxy?) { self.proxy = proxy }

        func attach(to view: PDFView) {
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(selectionChanged(_:)),
                               name: .PDFViewSelectionChanged, object: view)
            // So the reader's panels can follow the page being read.
            center.addObserver(self, selector: #selector(pageChanged(_:)),
                               name: .PDFViewPageChanged, object: view)
        }

        @objc private func selectionChanged(_ note: Notification) {
            guard let view = note.object as? PDFView else { return }
            updateSelection(in: view)
        }

        @objc private func pageChanged(_ note: Notification) {
            proxy?.syncCurrentPage()
        }

        func updateSelection(in view: PDFView) {
            proxy?.hasSelection = !(view.currentSelection?.string ?? "").isEmpty
        }
    }
}
