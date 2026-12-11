// What Apple's Preview does with a PDF that Reader's PDF window did not
// (10 Dec 2026, Frode: "study Apple Preview and build all of the
// capabilities currently missing for Reader for PDF. We must retain the very
// clean interface so any other panels etc. must be optional"):
//
//  • pages — rotate (⌘R, ⇧⌘R), crop to a rectangular selection (⌘K),
//    delete, insert a blank page or pages from another PDF, reorder by
//    dragging thumbnails, a PDF dropped onto a thumbnail joins after it;
//  • Thumbnails, Bookmarks (⌘D) and a Contact Sheet — panels and a sheet
//    the reader opens, never furniture that is always there;
//  • Go to Page (⌥⌘G), Back and Forward (⌘[ ⌘]), first and last page;
//  • Print (⌘P), Export as PDF (smaller, or with a password) or as a
//    picture, Share, Show in Finder; Undo for every mark and page change;
//  • reading aloud, and a slideshow.
//
// None of it writes to the PDF. Page changes are kept in the sidecar
// (`PDFMarkup.pageOrder`, `rotations`, `crops`) and rebuilt on each open,
// exactly as the marks are; Export and Save Annotated Copy are the doors out.
#if os(macOS)
import SwiftUI
import PDFKit
import AppKit
import AVFoundation
import UniformTypeIdentifiers

// MARK: - The PDF window in front

/// The proxy of the PDF window that is key, if one is — so menu items that
/// live outside the PDF's own commands (Go ▸ Back, Find Next) can drive it.
@MainActor
@Observable
final class PDFKeyReader {
    static let shared = PDFKeyReader()

    private(set) var proxy: PDFReaderProxy?
    @ObservationIgnored private let proxies = NSHashTable<PDFReaderProxy>.weakObjects()

    private init() {
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.willCloseNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { PDFKeyReader.shared.update() }
            }
        }
    }

    func register(_ proxy: PDFReaderProxy) {
        proxies.add(proxy)
        DispatchQueue.main.async { self.update() }
    }

    private func update() {
        guard let key = NSApp.keyWindow else {
            if proxy != nil { proxy = nil }
            return
        }
        let found = proxies.allObjects.first { $0.view?.window === key }
        if found !== proxy { proxy = found }
    }
}

// MARK: - The controller

/// One reading's Preview capabilities. The reading (PDFReaderDocumentView)
/// owns it and hands it its markup; the menus, the toolbar and the panels
/// all act through it.
@MainActor
@Observable
final class PDFPreviewController {
    let tools = PDFMarkupTools()

    @ObservationIgnored weak var proxy: PDFReaderProxy? {
        didSet { tools.proxy = proxy }
    }
    @ObservationIgnored var fileURL: URL?

    // The reading's markup, and the way to change it: `replaceMarkup` sets
    // the reading's markup and saves it (which comes back here as
    // `commit`, making it undoable).
    @ObservationIgnored var markup: () -> PDFMarkup = { PDFMarkup() }
    @ObservationIgnored var replaceMarkup: (PDFMarkup) -> Void = { _ in }
    /// The markup as it goes into an exported PDF — the whole-document
    /// notes folded in.
    @ObservationIgnored var exportMarkup: () -> PDFMarkup = { PDFMarkup() }
    @ObservationIgnored var work: () -> PDFWork? = { nil }
    /// The heading a page falls under, to name a bookmark.
    @ObservationIgnored var sectionTitle: (Int) -> String? = { _ in nil }
    /// Pages were rearranged: the contents are read again.
    @ObservationIgnored var structureChanged: () -> Void = {}
    /// Marks the current selection with a kind of mark (a type id).
    @ObservationIgnored var markSelection: (String) -> Void = { _ in }
    /// Writes a note at a place on a page.
    @ObservationIgnored var placeNote: (Int, CGPoint) -> Void = { _, _ in }
    /// Writes a note pinned to the page being read.
    @ObservationIgnored var addNote: () -> Void = {}
    /// Who signs a mark written into an exported PDF.
    @ObservationIgnored var annotationAuthor: () -> String = { "" }

    // Sheets and overlays the reading shows.
    var showingGoToPage = false
    var showingSignatures = false
    var editingText: PDFDrawing?
    var contactSheet = false
    var trouble: String?
    var isSpeaking = false

    /// What was last saved, so the next change can be undone back to it.
    @ObservationIgnored private var lastCommitted = PDFMarkup()
    @ObservationIgnored private var nextActionName: String?
    @ObservationIgnored private let speech = AVSpeechSynthesizer()
    @ObservationIgnored private var speechDelegate: SpeechDelegate?

    private var undoManager: UndoManager? { proxy?.view?.undoManager }
    private var document: PDFDocument? { proxy?.view?.document }

    init() {
        tools.drawings = { [weak self] in self?.markup().drawings ?? [] }
        tools.setDrawings = { [weak self] drawings, name in
            guard let self else { return }
            var changed = self.markup()
            changed.drawings = drawings
            self.setMarkup(changed, name)
        }
        tools.placeNote = { [weak self] page, point in self?.placeNote(page, point) }
        tools.editText = { [weak self] drawing in self?.editingText = drawing }
        let delegate = SpeechDelegate { [weak self] in self?.isSpeaking = false }
        speech.delegate = delegate
        speechDelegate = delegate
    }

    // MARK: Loading, painting, undo

    /// The document is in the view with its marks painted: note each page's
    /// own geometry, then lay the reader's turns, crops and drawings on.
    func documentLoaded(_ markup: PDFMarkup) {
        proxy?.baseGeometry.removeAll()
        lastCommitted = markup
        applyExtras(markup)
    }

    /// Paints everything the markup holds, afresh.
    func repaint(_ markup: PDFMarkup) {
        guard let proxy else { return }
        proxy.eraseAllMarks()
        proxy.apply(markup.highlights)
        proxy.applyPageNotes(markup.pageNotes)
        applyExtras(markup)
    }

    /// Turns, crops and drawings — what this file paints beyond the marks.
    private func applyExtras(_ markup: PDFMarkup) {
        applyGeometry(markup)
        proxy?.applyDrawings(markup.drawings)
        tools.refreshOutlines()
    }

    private func applyGeometry(_ markup: PDFMarkup) {
        guard let proxy, let doc = document else { return }
        var changed = false
        for index in 0..<doc.pageCount {
            guard let page = doc.page(at: index) else { continue }
            let key = ObjectIdentifier(page)
            let base = proxy.baseGeometry[key] ?? {
                let own = (rotation: page.rotation, crop: page.bounds(for: .cropBox))
                proxy.baseGeometry[key] = own
                return own
            }()
            let rotation = markup.rotations[String(index)] ?? base.rotation
            if page.rotation != rotation {
                page.rotation = rotation
                changed = true
            }
            let crop = markup.crops[String(index)] ?? base.crop
            if page.bounds(for: .cropBox) != crop {
                page.setBounds(crop, for: .cropBox)
                changed = true
            }
        }
        if changed { proxy.view?.layoutDocumentView() }
        proxy.structureStamp += 1
    }

    /// Changes the markup as one undoable step.
    func setMarkup(_ markup: PDFMarkup, _ actionName: String) {
        nextActionName = actionName
        replaceMarkup(markup)
        applyExtras(markup)
    }

    /// Called by the reading each time it saves its markup: the change
    /// since the last save becomes one step of Undo.
    func commit(_ markup: PDFMarkup) {
        let name = nextActionName ?? "Change Marks"
        nextActionName = nil
        guard markup != lastCommitted else { return }
        let previous = lastCommitted
        lastCommitted = markup
        undoManager?.registerUndo(withTarget: self) { controller in
            controller.nextActionName = name
            controller.replaceMarkup(previous)
            controller.repaint(previous)
        }
        undoManager?.setActionName(name)
    }

    // MARK: Turning and cropping

    var currentPage: Int { proxy?.currentPageIndex ?? 0 }

    func rotate(pages: [Int], by degrees: Int) {
        guard let doc = document else { return }
        var changed = markup()
        for index in pages {
            guard let page = doc.page(at: index) else { continue }
            changed.rotations[String(index)] = ((page.rotation + degrees) % 360 + 360) % 360
        }
        setMarkup(changed, degrees < 0 ? "Rotate Left" : "Rotate Right")
    }

    func rotateCurrent(by degrees: Int) { rotate(pages: [currentPage], by: degrees) }

    func rotateAll(by degrees: Int) {
        rotate(pages: Array(0..<(document?.pageCount ?? 0)), by: degrees)
    }

    /// Crops the page to the rectangle drawn with Rectangular Selection.
    func cropToSelection() {
        guard let area = tools.areaSelection, let page = document?.page(at: area.page) else {
            trouble = "Choose Rectangular Selection in the Markup toolbar (or View ▸ PDF ▸ Markup), draw the area to keep, then crop."
            return
        }
        let rect = area.rect.intersection(page.bounds(for: .mediaBox))
        guard !rect.isNull, rect.width > 4, rect.height > 4 else { return }
        tools.areaSelection = nil
        var changed = markup()
        changed.crops[String(area.page)] = rect
        setMarkup(changed, "Crop")
    }

    /// Takes a page's crop away again.
    func uncrop(page index: Int) {
        var changed = markup()
        guard changed.crops.removeValue(forKey: String(index)) != nil else { return }
        setMarkup(changed, "Remove Crop")
    }

    // MARK: Taking pages out, putting pages in, moving them

    private func order(_ markup: PDFMarkup) -> [PDFPageSource] {
        markup.pageOrder ?? (0..<(document?.pageCount ?? 0)).map { .original($0) }
    }

    func deletePage(at index: Int) {
        guard let doc = document, doc.pageCount > 1, let page = doc.page(at: index) else {
            NSSound.beep()
            return
        }
        let before = markup()
        var pages = order(before)
        guard index < pages.count else { return }
        pages.remove(at: index)
        var after = before.remapped { $0 == index ? nil : ($0 > index ? $0 - 1 : $0) }
        after.pageOrder = pages
        restructure("Delete Page", before: before, after: after,
                    forward: { $0.removePage(at: index) },
                    backward: { $0.insert(page, at: index) })
    }

    func insertBlankPage(at index: Int) {
        guard let doc = document else { return }
        let reference = doc.page(at: max(0, min(index, doc.pageCount) - 1)) ?? doc.page(at: 0)
        let size = reference?.bounds(for: .mediaBox).size ?? CGSize(width: 612, height: 792)
        let page = PDFPage()
        page.setBounds(CGRect(origin: .zero, size: size), for: .mediaBox)
        let before = markup()
        var pages = order(before)
        pages.insert(.blank(size), at: min(index, pages.count))
        var after = before.remapped { $0 >= index ? $0 + 1 : $0 }
        after.pageOrder = pages
        restructure("Insert Blank Page", before: before, after: after,
                    forward: { $0.insert(page, at: index) },
                    backward: { $0.removePage(at: index) })
        proxy?.go(toPage: index)
    }

    /// Edit ▸ Insert ▸ Page from File…
    func chooseAndInsertPages(at index: Int) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a PDF whose pages to insert"
        panel.prompt = "Insert"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        insertPages(from: url, at: index)
    }

    /// Brings another PDF's pages in at `index`. The file is copied beside
    /// the marks first, so the reading can rebuild itself from it later
    /// wherever the original goes.
    func insertPages(from url: URL, at index: Int) {
        guard let doc = document else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = UUID().uuidString + ".pdf"
        let kept = PDFPageSource.insertedFolder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: PDFPageSource.insertedFolder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: kept)
        } catch {
            trouble = "Reader could not keep a copy of \u{201C}\(url.lastPathComponent)\u{201D} to insert its pages."
            return
        }
        guard let other = PDFDocument(url: kept), !other.isLocked, other.pageCount > 0 else {
            try? FileManager.default.removeItem(at: kept)
            trouble = "\u{201C}\(url.lastPathComponent)\u{201D} has no pages Reader can insert (it may be locked)."
            return
        }
        let pages = (0..<other.pageCount).compactMap { other.page(at: $0)?.copy() as? PDFPage }
        let at = min(max(index, 0), doc.pageCount)
        let count = pages.count
        let before = markup()
        var sources = order(before)
        sources.insert(contentsOf: (0..<count).map { PDFPageSource.inserted(name, $0) },
                       at: min(at, sources.count))
        var after = before.remapped { $0 >= at ? $0 + count : $0 }
        after.pageOrder = sources
        restructure(count == 1 ? "Insert Page" : "Insert Pages", before: before, after: after,
                    forward: { doc in for (offset, page) in pages.enumerated() { doc.insert(page, at: at + offset) } },
                    backward: { doc in for _ in pages { doc.removePage(at: at) } })
        proxy?.go(toPage: at)
    }

    /// Moves a page so it stands at `destination` (counted after the move).
    func movePage(from source: Int, to destination: Int) {
        guard let doc = document, source != destination,
              source >= 0, source < doc.pageCount,
              destination >= 0, destination < doc.pageCount else { return }
        let before = markup()
        var pages = order(before)
        let moved = pages.remove(at: source)
        pages.insert(moved, at: destination)
        var after = before.remapped { old in
            if old == source { return destination }
            if source < destination, old > source, old <= destination { return old - 1 }
            if source > destination, old >= destination, old < source { return old + 1 }
            return old
        }
        after.pageOrder = pages
        func move(_ from: Int, _ to: Int) -> (PDFDocument) -> Void {
            { doc in
                guard let page = doc.page(at: from) else { return }
                doc.removePage(at: from)
                doc.insert(page, at: to)
            }
        }
        restructure("Move Page", before: before, after: after,
                    forward: move(source, destination), backward: move(destination, source))
    }

    /// Takes every page change back to the PDF's own pages, in its own
    /// order — the marks on pages that were added go with them.
    func restoreOriginalPages() {
        let current = markup()
        guard current.pageOrder != nil || !current.rotations.isEmpty || !current.crops.isEmpty else { return }
        var restored = current
        restored.rotations = [:]
        restored.crops = [:]
        if let pages = current.pageOrder {
            // Each original page's marks move back to where the page was.
            restored = current.remapped { index in
                guard index < pages.count, pages[index].kind == .original else { return nil }
                return pages[index].index
            }
            restored.rotations = [:]
            restored.crops = [:]
            restored.pageOrder = nil
        }
        // The reading is rebuilt from the file: nothing before this can be
        // undone into the new pages.
        undoManager?.removeAllActions(withTarget: self)
        lastCommitted = restored
        replaceMarkup(restored)
        trouble = nil
        reloadDocument()
    }

    /// The reading opens again from the file (after the page changes were
    /// all put back).
    @ObservationIgnored var reloadDocument: () -> Void = {}

    /// Runs a change of pages, and puts its opposite on the Undo stack.
    private func restructure(_ name: String, before: PDFMarkup, after: PDFMarkup,
                             forward: @escaping (PDFDocument) -> Void,
                             backward: @escaping (PDFDocument) -> Void) {
        guard let doc = document else { return }
        tools.clearTransient()
        forward(doc)
        // Saved as it is, without the snapshot Undo `commit` would add —
        // the opposite change below is this step's Undo.
        lastCommitted = after
        replaceMarkup(after)
        repaint(after)
        proxy?.view?.layoutDocumentView()
        proxy?.syncCurrentPage()
        structureChanged()
        undoManager?.registerUndo(withTarget: self) { controller in
            controller.restructure(name, before: after, after: before, forward: backward, backward: forward)
        }
        undoManager?.setActionName(name)
    }

    /// A thumbnail was dropped on, or a PDF from the Finder: a page moves,
    /// or the file's pages go in after the page dropped on.
    func handleDrop(_ providers: [NSItemProvider], onto index: Int) -> Bool {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.pathExtension.lowercased() == "pdf" else { return }
                    Task { @MainActor in self.insertPages(from: url, at: index + 1) }
                }
                return true
            }
            if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text, text.hasPrefix(Self.pageDragPrefix),
                          let from = Int(text.dropFirst(Self.pageDragPrefix.count)) else { return }
                    Task { @MainActor in self.movePage(from: from, to: index) }
                }
                return true
            }
        }
        return false
    }

    nonisolated static let pageDragPrefix = "reader-pdf-page:"

    // MARK: Bookmarks

    func addBookmark() {
        let page = currentPage
        var changed = markup()
        guard !changed.bookmarks.contains(where: { $0.page == page }) else { return }
        let label = proxy?.label(ofPage: page) ?? "\(page + 1)"
        let title = sectionTitle(page).map { "\($0) — page \(label)" } ?? "Page \(label)"
        changed.bookmarks.append(PDFBookmark(page: page, title: title))
        changed.bookmarks.sort { $0.page < $1.page }
        setMarkup(changed, "Add Bookmark")
    }

    func removeBookmark(_ id: UUID) {
        var changed = markup()
        changed.bookmarks.removeAll { $0.id == id }
        setMarkup(changed, "Remove Bookmark")
    }

    func renameBookmark(_ id: UUID, to title: String) {
        var changed = markup()
        guard let index = changed.bookmarks.firstIndex(where: { $0.id == id }),
              changed.bookmarks[index].title != title else { return }
        changed.bookmarks[index].title = title
        setMarkup(changed, "Rename Bookmark")
    }

    // MARK: Text boxes, notes and signatures

    func saveTextBox(_ drawing: PDFDrawing) {
        var changed = markup()
        if let index = changed.drawings.firstIndex(where: { $0.id == drawing.id }) {
            changed.drawings[index] = drawing
            setMarkup(changed, "Edit Text")
        } else {
            changed.drawings.append(drawing)
            setMarkup(changed, "Add Text Box")
            tools.tool = .select
        }
    }

    func deleteDrawing(_ id: UUID) {
        var changed = markup()
        changed.drawings.removeAll { $0.id == id }
        setMarkup(changed, "Delete Drawing")
    }

    /// A text box in the middle of the page being read.
    func addTextBoxOnCurrentPage() {
        guard let page = document?.page(at: currentPage) else { return }
        let box = page.bounds(for: .cropBox)
        editingText = PDFDrawing(kind: .text, page: currentPage,
                                 bounds: PDFDrawingIO.textBounds(for: "", fontSize: tools.fontSize,
                                                                 at: CGPoint(x: box.midX - 60, y: box.midY + 20)),
                                 stroke: tools.strokeColor, fill: tools.fillColor, lineWidth: 0,
                                 text: "", fontSize: tools.fontSize)
    }

    /// A kept signature, set in the middle of the page being read, picked
    /// up ready to be moved into place.
    func placeSignature(_ signature: PDFSignature) {
        guard let page = document?.page(at: currentPage) else { return }
        let box = page.bounds(for: .cropBox)
        let width: CGFloat = 180
        let scale = width / max(signature.size.width, 1)
        let height = signature.size.height * scale
        let origin = CGPoint(x: box.midX - width / 2, y: box.midY - height / 2)
        // The pad counts y downward; a page counts it upward.
        let strokes = signature.strokes.map { stroke in
            stroke.map { CGPoint(x: origin.x + $0.x * scale, y: origin.y + height - $0.y * scale) }
        }
        let drawing = PDFDrawing(kind: .signature, page: currentPage,
                                 bounds: CGRect(x: origin.x, y: origin.y, width: width, height: height).insetBy(dx: -4, dy: -4),
                                 strokes: strokes, stroke: PDFMarkColor(red: 0.05, green: 0.05, blue: 0.2),
                                 lineWidth: 1.6)
        var changed = markup()
        changed.drawings.append(drawing)
        setMarkup(changed, "Add Signature")
        tools.tool = .select
        tools.selectedDrawingID = drawing.id
    }

    // MARK: Out of the reading: print, export, share

    func printDocument() {
        tools.clearTransient()
        guard let view = proxy?.view, view.document != nil else { return }
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo.shared
        info.jobDisposition = .spool
        view.print(with: info, autoRotate: true, pageScaling: .pageScaleToFit)
    }

    func share() {
        guard let fileURL, let view = proxy?.view else { return }
        let picker = NSSharingServicePicker(items: [fileURL])
        let anchor = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 2, width: 1, height: 1)
        picker.show(relativeTo: anchor, of: view, preferredEdge: .minY)
    }

    func showInFinder() {
        guard let fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    /// The reading as a PDF of its own: its pages as they now stand, their
    /// turns and crops, filled-in form fields, and — when asked — the
    /// marks, notes and drawings written in as the PDF's own annotations.
    func exportedDocument(includeMarks: Bool) throws -> PDFDocument {
        tools.clearTransient()
        guard let live = document, let data = live.dataRepresentation(),
              let copy = PDFDocument(data: data) else {
            throw PDFAnnotationExportError.cannotOpenSource
        }
        // The open copy carries the marks as painted; the copy gets them
        // written afresh, in the shape legacy Reader and Preview read.
        PDFMarkWriter.removeMarks(from: copy)
        PDFDrawingIO.removeDrawings(from: copy)
        if includeMarks {
            let marks = exportMarkup()
            PDFMarkWriter.apply(PDFAnnotationBridge.marks(for: marks, author: annotationAuthor()), to: copy)
            PDFDrawingIO.write(marks.drawings, into: copy)
        }
        return copy
    }

    /// File ▸ Export…: a save panel whose options are Preview's — PDF or a
    /// picture of the page, a smaller file, a password.
    func export() {
        let options = PDFExportOptions()
        let panel = NSSavePanel()
        let base = fileURL?.deletingPathExtension().lastPathComponent ?? (work()?.title ?? "Document")
        panel.nameFieldStringValue = base
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let accessory = NSHostingView(rootView: PDFExportAccessory(options: options) { format in
            panel.allowedContentTypes = [format.contentType]
        })
        accessory.frame.size = accessory.fittingSize
        panel.accessoryView = accessory
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            try write(options, to: destination)
        } catch {
            trouble = error.localizedDescription
        }
    }

    private func write(_ options: PDFExportOptions, to destination: URL) throws {
        switch options.format {
        case .pdf:
            if options.encrypt {
                guard !options.password.isEmpty, options.password == options.verify else {
                    throw PDFExportError.passwordsDiffer
                }
            }
            let copy = try exportedDocument(includeMarks: options.includeMarks)
            var writeOptions: [PDFDocumentWriteOption: Any] = [:]
            if options.encrypt {
                writeOptions[.userPasswordOption] = options.password
                writeOptions[.ownerPasswordOption] = options.password
            }
            if options.reduceSize {
                writeOptions[.optimizeImagesForScreenOption] = true
                writeOptions[.saveImagesAsJPEGOption] = true
            }
            guard copy.write(to: destination, withOptions: writeOptions) else {
                throw PDFAnnotationExportError.cannotWriteDestination
            }
        case .png, .jpeg, .tiff, .heic:
            tools.clearTransient()
            guard let doc = document else { return }
            let indices = options.allPages ? Array(0..<doc.pageCount) : [currentPage]
            let scale = CGFloat(options.resolution) / 72
            for (number, index) in indices.enumerated() {
                guard let page = doc.page(at: index),
                      let image = PDFDrawingIO.image(of: page.bounds(for: .cropBox), on: page, scale: scale),
                      let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                var url = destination
                if indices.count > 1 {
                    let stem = destination.deletingPathExtension().lastPathComponent
                    url = destination.deletingLastPathComponent()
                        .appendingPathComponent("\(stem) \(number + 1)")
                        .appendingPathExtension(destination.pathExtension)
                }
                guard let target = CGImageDestinationCreateWithURL(url as CFURL,
                                                                    options.format.contentType.identifier as CFString,
                                                                    1, nil) else {
                    throw PDFAnnotationExportError.cannotWriteDestination
                }
                let properties: [CFString: Any] = [
                    kCGImageDestinationLossyCompressionQuality: options.quality,
                    kCGImagePropertyDPIWidth: options.resolution,
                    kCGImagePropertyDPIHeight: options.resolution,
                ]
                CGImageDestinationAddImage(target, cgImage, properties as CFDictionary)
                guard CGImageDestinationFinalize(target) else {
                    throw PDFAnnotationExportError.cannotWriteDestination
                }
            }
        }
    }

    // MARK: Metadata from online (PDFMetadataLookup.swift, 11 Dec 2026)

    /// What was found for a PDF with no Visual-Meta, waiting for the
    /// reader's yes or no.
    var metadataOffer: PDFFoundMetadata?
    var lookingUpMetadata = false

    /// Looks the PDF up online. Automatically — on opening a PDF with no
    /// Visual-Meta — only when Settings ▸ PDF allows and this PDF has not
    /// been answered already; asked for from the menu, always, and a
    /// miss is said.
    func checkMetadata(in pdf: PDFDocument, automatic: Bool) {
        let settings = PDFReaderSettings.shared
        guard let hash = work()?.contentHash, !hash.isEmpty, !lookingUpMetadata else { return }
        if automatic, !settings.shouldCheckMetadata(for: hash) { return }
        lookingUpMetadata = true
        let box = PDFDocumentBox(pdf: pdf)
        Task {
            let identity = await Task.detached(priority: .utility) {
                PDFMetadataLookup.identity(of: box.pdf)
            }.value
            let found = await PDFMetadataLookup.lookUp(identity)
            lookingUpMetadata = false
            if let found {
                metadataOffer = found
            } else {
                settings.setMetadataAnswer("none:" + ISO8601DateFormatter().string(from: .now), for: hash)
                if !automatic {
                    trouble = "Reader found nothing online it could trust for this PDF — no DOI or arXiv number in it, and no work whose title matched closely enough."
                }
            }
        }
    }

    /// View ▸ PDF ▸ Look Up Metadata Online…
    func checkMetadataNow() {
        guard let pdf = document else { return }
        checkMetadata(in: pdf, automatic: false)
    }

    /// The reader said yes: the record kept where they chose, and the
    /// reading opened again so it reads it.
    func addMetadata(_ found: PDFFoundMetadata, intoPDF: Bool) {
        let settings = PDFReaderSettings.shared
        guard let url = fileURL, let hash = work()?.contentHash, !hash.isEmpty else { return }
        if intoPDF {
            tools.clearTransient()
            do {
                try PDFVisualMetaAppender.append(found, toPDFAt: url, contentHash: hash)
            } catch {
                trouble = error.localizedDescription
                return
            }
            settings.setMetadataAnswer("added", for: hash)
            if let newHash = PDFIdentity.contentHash(ofFileAt: url) {
                PDFVisualMetaAppender.carryMarks(from: hash, to: newHash)
                settings.setMetadataAnswer("added", for: newHash)
            }
            undoManager?.removeAllActions(withTarget: self)
            reloadDocument()
        } else {
            guard let place = PDFReaderSidecar.save(found, forPDFAt: url, contentHash: hash) else {
                trouble = "Reader could not write the metadata beside the PDF or in its own store."
                return
            }
            settings.setMetadataAnswer("added", for: hash)
            if place != PDFReaderSidecar.besideURL(forPDFAt: url) {
                trouble = "The folder holding this PDF could not be written, so the metadata is kept in Reader's own store instead (it is read from there all the same). To keep it beside the PDF, choose the PDF library folder again in Settings ▸ Library."
            }
            reloadDocument()
        }
    }

    func declineMetadata(forever: Bool) {
        guard let hash = work()?.contentHash, !hash.isEmpty else { return }
        if forever { PDFReaderSettings.shared.setMetadataAnswer("declined", for: hash) }
    }

    // MARK: Reading aloud

    /// Edit ▸ Speech: the selection, or else the page being read.
    func startSpeaking() {
        let selected = proxy?.selectedText ?? ""
        let text = selected.isEmpty ? (document?.page(at: currentPage)?.string ?? "") : selected
        let cleaned = text.replacingOccurrences(of: "-\n", with: "")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        speech.stopSpeaking(at: .immediate)
        speech.speak(AVSpeechUtterance(string: cleaned))
        isSpeaking = true
    }

    func stopSpeaking() {
        speech.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    private final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
        let finished: @MainActor () -> Void
        init(finished: @escaping @MainActor () -> Void) { self.finished = finished }
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            Task { @MainActor in self.finished() }
        }
    }
}

/// A PDF document handed to a background read — PDFKit reads are safe off
/// the main thread, as the reading's own harvest relies on.
struct PDFDocumentBox: @unchecked Sendable {
    let pdf: PDFDocument
}

enum PDFExportError: LocalizedError {
    case passwordsDiffer
    var errorDescription: String? {
        "The password and its confirmation must be the same, and not empty."
    }
}

// MARK: - Export options

@MainActor
@Observable
final class PDFExportOptions {
    enum Format: String, CaseIterable, Identifiable {
        case pdf = "PDF", png = "PNG", jpeg = "JPEG", tiff = "TIFF", heic = "HEIC"
        var id: String { rawValue }
        var contentType: UTType {
            switch self {
            case .pdf:  .pdf
            case .png:  .png
            case .jpeg: .jpeg
            case .tiff: .tiff
            case .heic: .heic
            }
        }
    }

    var format: Format = .pdf
    var includeMarks = true
    var reduceSize = false
    var encrypt = false
    var password = ""
    var verify = ""
    var allPages = false
    var resolution = 150
    var quality = 0.85
}

/// The save panel's options, as Preview lays them out.
struct PDFExportAccessory: View {
    @Bindable var options: PDFExportOptions
    let formatChanged: (PDFExportOptions.Format) -> Void

    var body: some View {
        Form {
            Picker("Format:", selection: $options.format) {
                ForEach(PDFExportOptions.Format.allCases) { Text($0.rawValue).tag($0) }
            }
            if options.format == .pdf {
                Toggle("Include highlights, notes and drawings", isOn: $options.includeMarks)
                Toggle("Reduce file size", isOn: $options.reduceSize)
                Toggle("Encrypt", isOn: $options.encrypt)
                SecureField("Password:", text: $options.password)
                    .disabled(!options.encrypt)
                SecureField("Verify:", text: $options.verify)
                    .disabled(!options.encrypt)
            } else {
                Picker("Pages:", selection: $options.allPages) {
                    Text("Current page").tag(false)
                    Text("Every page, one file each").tag(true)
                }
                Picker("Resolution:", selection: $options.resolution) {
                    ForEach([72, 150, 300, 600], id: \.self) { Text("\($0) pixels/inch").tag($0) }
                }
                if options.format == .jpeg || options.format == .heic {
                    Slider(value: $options.quality, in: 0.3...1) { Text("Quality:") }
                }
            }
        }
        .padding(16)
        .frame(width: 420)
        .onChange(of: options.format) { formatChanged(options.format) }
    }
}

// MARK: - Go to Page

struct PDFGoToPageSheet: View {
    let proxy: PDFReaderProxy
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var notFound = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Go to Page").font(.headline)
            HStack {
                TextField("Page", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .focused($focused)
                    .onSubmit(go)
                Text("of \(proxy.pageCount)").foregroundStyle(.secondary)
            }
            if notFound {
                Text("No page is called \u{201C}\(text)\u{201D}.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Go", action: go).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 280)
        .onAppear {
            text = proxy.label(ofPage: proxy.currentPageIndex)
            focused = true
        }
    }

    private func go() {
        guard let index = proxy.pageIndex(named: text) else {
            notFound = true
            return
        }
        proxy.go(toPage: index)
        dismiss()
    }
}

// MARK: - Thumbnails

/// One page, small.
struct PDFPageThumbnail: View {
    let proxy: PDFReaderProxy
    let index: Int
    let width: CGFloat

    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(.quaternary).aspectRatio(0.77, contentMode: .fit)
            }
        }
        .frame(width: width)
        .background(.white)
        .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
        .task(id: "\(index)-\(proxy.structureStamp)") {
            guard let page = proxy.view?.document?.page(at: index) else { return }
            image = page.thumbnail(of: CGSize(width: width * 2, height: width * 2.8), for: .cropBox)
        }
    }
}

/// View ▸ PDF ▸ Thumbnails: every page, the one being read marked. A
/// thumbnail dragged moves its page; a PDF dropped from the Finder goes in
/// after the page it lands on; each page's own menu turns, crops back,
/// takes out or adds.
struct PDFThumbnailsPanel: View {
    let proxy: PDFReaderProxy
    @Environment(PDFPreviewController.self) private var preview

    var body: some View {
        PDFPanelScaffold(title: "Thumbnails") {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(0..<proxy.pageCount, id: \.self) { index in
                            VStack(spacing: 4) {
                                PDFPageThumbnail(proxy: proxy, index: index, width: 132)
                                    .padding(4)
                                    .overlay(RoundedRectangle(cornerRadius: 4)
                                        .strokeBorder(index == proxy.currentPageIndex ? Color.accentColor : .clear,
                                                      lineWidth: 3))
                                Text(proxy.label(ofPage: index))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .id(index)
                            .contentShape(Rectangle())
                            .onTapGesture { proxy.go(toPage: index) }
                            .draggable(PDFPreviewController.pageDragPrefix + String(index))
                            .onDrop(of: [.fileURL, .utf8PlainText, .plainText], isTargeted: nil) { providers in
                                preview.handleDrop(providers, onto: index)
                            }
                            .contextMenu { PDFPageMenu(preview: preview, proxy: proxy, index: index) }
                        }
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: proxy.currentPageIndex) {
                    reader.scrollTo(proxy.currentPageIndex, anchor: .center)
                }
                .onAppear { reader.scrollTo(proxy.currentPageIndex, anchor: .center) }
            }
        }
    }
}

/// What can be done to one page — the thumbnails' menu and the Pages menu.
struct PDFPageMenu: View {
    let preview: PDFPreviewController
    let proxy: PDFReaderProxy
    let index: Int

    var body: some View {
        Button("Go to Page") { proxy.go(toPage: index) }
        Divider()
        Button("Rotate Left") { preview.rotate(pages: [index], by: -90) }
        Button("Rotate Right") { preview.rotate(pages: [index], by: 90) }
        Button("Remove Crop") { preview.uncrop(page: index) }
        Divider()
        Button("Insert Blank Page After") { preview.insertBlankPage(at: index + 1) }
        Button("Insert Pages from File After…") { preview.chooseAndInsertPages(at: index + 1) }
        Divider()
        Button("Delete Page", role: .destructive) { preview.deletePage(at: index) }
    }
}

// MARK: - Bookmarks

struct PDFBookmarksPanel: View {
    let proxy: PDFReaderProxy
    let bookmarks: [PDFBookmark]
    @Environment(PDFPreviewController.self) private var preview

    var body: some View {
        PDFPanelScaffold(title: "Bookmarks") {
            if bookmarks.isEmpty {
                PDFPanelEmptyState(symbol: "bookmark",
                                   message: "No bookmarks yet.",
                                   detail: "View ▸ PDF ▸ Bookmarks ▸ Add Bookmark (⌘D) keeps the page being read.")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(bookmarks) { bookmark in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "bookmark.fill")
                                    .font(.caption)
                                    .foregroundStyle(.tint)
                                TextField("Title", text: Binding(
                                    get: { bookmark.title },
                                    set: { preview.renameBookmark(bookmark.id, to: $0) }))
                                    .textFieldStyle(.plain)
                                    .font(.callout)
                                Spacer(minLength: 4)
                                Text(proxy.label(ofPage: bookmark.page))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                            .onTapGesture { proxy.go(toPage: bookmark.page) }
                            .contextMenu {
                                Button("Go to Page") { proxy.go(toPage: bookmark.page) }
                                Button("Delete", role: .destructive) { preview.removeBookmark(bookmark.id) }
                            }
                            Divider().padding(.leading, 12)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                preview.addBookmark()
            } label: {
                Label("Add Bookmark", systemImage: "bookmark")
                    .font(.caption)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .padding(10)
        }
    }
}

// MARK: - Contact Sheet

/// View ▸ PDF ▸ Contact Sheet: every page at once, over the reading; a page
/// clicked is opened, Escape or Done goes back.
struct PDFContactSheet: View {
    let proxy: PDFReaderProxy
    @Environment(PDFPreviewController.self) private var preview

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Contact Sheet").font(.headline)
                Text("\(proxy.pageCount) pages").foregroundStyle(.secondary)
                Spacer()
                Button("Done") { preview.contactSheet = false }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 18)], spacing: 18) {
                    ForEach(0..<proxy.pageCount, id: \.self) { index in
                        VStack(spacing: 5) {
                            PDFPageThumbnail(proxy: proxy, index: index, width: 160)
                                .padding(4)
                                .overlay(RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(index == proxy.currentPageIndex ? Color.accentColor : .clear,
                                                  lineWidth: 3))
                            Text(proxy.label(ofPage: index))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            proxy.go(toPage: index)
                            preview.contactSheet = false
                        }
                        .draggable(PDFPreviewController.pageDragPrefix + String(index))
                        .onDrop(of: [.fileURL, .utf8PlainText, .plainText], isTargeted: nil) { providers in
                            preview.handleDrop(providers, onto: index)
                        }
                        .contextMenu { PDFPageMenu(preview: preview, proxy: proxy, index: index) }
                    }
                }
                .padding(18)
            }
        }
        .background(.background)
    }
}
#endif
