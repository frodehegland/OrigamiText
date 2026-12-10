// Preview's Markup toolbar, for Reader's PDFs (10 Dec 2026, Frode: "study
// Apple Preview and build all of the capabilities currently missing for
// Reader for PDF … any other panels etc. must be optional"). The toolbar is
// off until View ▸ PDF ▸ Show Markup Toolbar (⇧⌘A) puts it up, and every
// tool is in the View ▸ PDF ▸ Markup menu as well. Sketches, shapes, text
// boxes and signatures are kept in the PDF's sidecar like every other mark
// (`PDFDrawing`), painted onto the open copy, and written into the PDF only
// by Save Annotated Copy and Export. Rectangular selection copies a region
// as a picture or crops to it; the magnifier is ` as in Preview.
#if os(macOS)
import SwiftUI
import PDFKit
import AppKit

// MARK: - The tools

enum PDFMarkupTool: String, CaseIterable, Identifiable {
    case select, rectSelect, ink, rectangle, oval, line, arrow, text, note

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select:     "Text Selection"
        case .rectSelect: "Rectangular Selection"
        case .ink:        "Sketch"
        case .rectangle:  "Rectangle"
        case .oval:       "Oval"
        case .line:       "Line"
        case .arrow:      "Arrow"
        case .text:       "Text Box"
        case .note:       "Note"
        }
    }

    var symbol: String {
        switch self {
        case .select:     "character.cursor.ibeam"
        case .rectSelect: "rectangle.dashed"
        case .ink:        "scribble"
        case .rectangle:  "rectangle"
        case .oval:       "circle"
        case .line:       "line.diagonal"
        case .arrow:      "arrow.up.right"
        case .text:       "textformat"
        case .note:       "note.text"
        }
    }

    /// The drawing a shape tool makes.
    var drawingKind: PDFDrawing.Kind? {
        switch self {
        case .ink:       .ink
        case .rectangle: .rectangle
        case .oval:      .oval
        case .line:      .line
        case .arrow:     .arrow
        default:         nil
        }
    }
}

/// A rectangle drawn with Rectangular Selection: copied as a picture
/// (⌘C) or cropped to (⌘K).
struct PDFAreaSelection: Equatable {
    var page: Int
    var rect: CGRect
}

/// The markup tools' state and the mouse that answers to them. One per
/// reading; the toolbar, the menus and the PDF view all share it.
@MainActor
@Observable
final class PDFMarkupTools {
    var tool: PDFMarkupTool = .select
    var strokeColor = PDFMarkColor(red: 0.86, green: 0.16, blue: 0.16)
    var fillColor: PDFMarkColor?
    var lineWidth: Double = 2
    var fontSize: Double = 14
    var magnifier = false {
        didSet { if !magnifier { loupe?.removeFromSuperview(); loupe = nil } }
    }
    /// The drawing picked up with the pointer: Delete takes it away, the
    /// colour and line controls restyle it.
    var selectedDrawingID: UUID? {
        didSet { if selectedDrawingID != oldValue { showDrawingOutline() } }
    }
    var areaSelection: PDFAreaSelection? {
        didSet { if areaSelection != oldValue { showAreaOutline() } }
    }

    @ObservationIgnored weak var view: ReaderPDFView?
    @ObservationIgnored weak var proxy: PDFReaderProxy?
    /// The reading's drawings, and the way to change them (which saves and
    /// can be undone).
    @ObservationIgnored var drawings: () -> [PDFDrawing] = { [] }
    @ObservationIgnored var setDrawings: (_ drawings: [PDFDrawing], _ actionName: String) -> Void = { _, _ in }
    /// A note to be written at a place on a page (the Note tool).
    @ObservationIgnored var placeNote: (_ page: Int, _ point: CGPoint) -> Void = { _, _ in }
    /// A text box to be written or rewritten.
    @ObservationIgnored var editText: (PDFDrawing) -> Void = { _ in }

    // The drag under way.
    @ObservationIgnored private var dragPage: (page: PDFPage, index: Int)?
    @ObservationIgnored private var dragStart: CGPoint = .zero
    @ObservationIgnored private var inkPoints: [CGPoint] = []
    @ObservationIgnored private var previewAnnotation: PDFAnnotation?
    @ObservationIgnored private var moving: (drawing: PDFDrawing, start: CGPoint, moved: Bool)?
    // Outlines drawn on the open copy only, never saved.
    @ObservationIgnored private var drawingOutline: (page: PDFPage, annotation: PDFAnnotation)?
    @ObservationIgnored private var areaOutline: (page: PDFPage, annotation: PDFAnnotation)?
    @ObservationIgnored private var loupe: PDFLoupeView?

    var selectedDrawing: PDFDrawing? {
        guard let selectedDrawingID else { return nil }
        return drawings().first { $0.id == selectedDrawingID }
    }

    // MARK: Styling

    /// The stroke colour, for the toolbar's well: changing it restyles the
    /// drawing picked up, too.
    func setStroke(_ color: PDFMarkColor) {
        strokeColor = color
        restyleSelected("Change Color") { $0.stroke = color }
    }

    func setFill(_ color: PDFMarkColor?) {
        fillColor = color
        restyleSelected("Change Fill") { $0.fill = color }
    }

    func setLineWidth(_ width: Double) {
        lineWidth = width
        restyleSelected("Change Line Width") { $0.lineWidth = width }
    }

    func setFontSize(_ size: Double) {
        fontSize = size
        restyleSelected("Change Text Size") { drawing in
            guard drawing.kind == .text else { return }
            drawing.fontSize = size
            drawing.bounds = PDFDrawingIO.textBounds(for: drawing.text ?? "", fontSize: size,
                                                     at: CGPoint(x: drawing.bounds.minX, y: drawing.bounds.maxY))
        }
    }

    private func restyleSelected(_ actionName: String, _ change: (inout PDFDrawing) -> Void) {
        guard let selectedDrawingID else { return }
        var all = drawings()
        guard let index = all.firstIndex(where: { $0.id == selectedDrawingID }) else { return }
        change(&all[index])
        setDrawings(all, actionName)
    }

    func deleteSelectedDrawing() {
        guard let selectedDrawingID else { return }
        let remaining = drawings().filter { $0.id != selectedDrawingID }
        self.selectedDrawingID = nil
        setDrawings(remaining, "Delete Drawing")
    }

    /// Takes every outline and half-drawn shape off the open copy — before
    /// it is printed or written out.
    func clearTransient() {
        if let previewAnnotation { previewAnnotation.page?.removeAnnotation(previewAnnotation) }
        previewAnnotation = nil
        selectedDrawingID = nil
        areaSelection = nil
    }

    // MARK: Mouse

    /// The page under the pointer and the point on it.
    private func location(_ event: NSEvent, in view: PDFView) -> (page: PDFPage, index: Int, point: CGPoint)? {
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        guard let page = view.page(for: viewPoint, nearest: true), let doc = view.document else { return nil }
        return (page, doc.index(for: page), view.convert(viewPoint, to: page))
    }

    /// The drawing under a point, the top one first.
    private func drawing(at point: CGPoint, onPage index: Int) -> PDFDrawing? {
        drawings().last { $0.page == index && $0.bounds.insetBy(dx: -4, dy: -4).contains(point) }
    }

    /// True when the tools took the press, so text selection never sees it.
    func mouseDown(_ event: NSEvent, in view: PDFView) -> Bool {
        guard let at = location(event, in: view) else { return false }
        switch tool {
        case .select:
            // A drawing under the pointer is picked up (and a text box
            // opened by a double-click); elsewhere the press is the page's.
            if let hit = drawing(at: at.point, onPage: at.index) {
                selectedDrawingID = hit.id
                if event.clickCount == 2, hit.kind == .text {
                    editText(hit)
                    return true
                }
                moving = (hit, at.point, false)
                return true
            }
            selectedDrawingID = nil
            areaSelection = nil
            return false
        case .note:
            placeNote(at.index, at.point)
            return true
        case .text:
            let drawing = PDFDrawing(kind: .text, page: at.index,
                                     bounds: PDFDrawingIO.textBounds(for: "", fontSize: fontSize, at: at.point),
                                     stroke: strokeColor, fill: fillColor, lineWidth: 0,
                                     text: "", fontSize: fontSize)
            editText(drawing)
            return true
        case .rectSelect, .ink, .rectangle, .oval, .line, .arrow:
            selectedDrawingID = nil
            areaSelection = nil
            dragPage = (at.page, at.index)
            dragStart = at.point
            inkPoints = [at.point]
            return true
        }
    }

    func mouseDragged(_ event: NSEvent, in view: PDFView) -> Bool {
        if let moving, let at = location(event, in: view),
           let painted = proxy?.drawingDrawn[moving.drawing.id] {
            let dx = at.point.x - moving.start.x, dy = at.point.y - moving.start.y
            let moved = moving.drawing.offsetBy(dx: dx, dy: dy)
            painted.annotation.bounds = moved.bounds
            self.moving?.moved = true
            if let outline = drawingOutline {
                outline.annotation.bounds = moved.bounds.insetBy(dx: -3, dy: -3)
            }
            view.annotationsChanged(on: painted.page)
            return true
        }
        guard let dragPage, let at = location(event, in: view) else { return false }
        // The point on the page the drag began on, even when the pointer
        // wanders over the next one.
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        let point = view.convert(viewPoint, to: dragPage.page)
        _ = at
        if tool == .ink { inkPoints.append(point) }
        if let previewAnnotation { dragPage.page.removeAnnotation(previewAnnotation) }
        previewAnnotation = nil
        if tool == .rectSelect {
            let outline = Self.outline(Self.rect(from: dragStart, to: point), color: .secondaryLabelColor)
            dragPage.page.addAnnotation(outline)
            previewAnnotation = outline
        } else if let drawing = makeDrawing(to: point, onPage: dragPage.index) {
            let annotation = PDFDrawingIO.annotation(for: drawing)
            dragPage.page.addAnnotation(annotation)
            previewAnnotation = annotation
        }
        return true
    }

    func mouseUp(_ event: NSEvent, in view: PDFView) -> Bool {
        if let moving {
            self.moving = nil
            guard moving.moved, let at = location(event, in: view) else { return true }
            let dx = at.point.x - moving.start.x, dy = at.point.y - moving.start.y
            var all = drawings()
            if let index = all.firstIndex(where: { $0.id == moving.drawing.id }) {
                all[index] = moving.drawing.offsetBy(dx: dx, dy: dy)
                setDrawings(all, "Move Drawing")
                showDrawingOutline()
            }
            return true
        }
        guard let dragPage else { return false }
        self.dragPage = nil
        if let previewAnnotation { dragPage.page.removeAnnotation(previewAnnotation) }
        previewAnnotation = nil
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        let point = view.convert(viewPoint, to: dragPage.page)
        if tool == .ink { inkPoints.append(point) }

        if tool == .rectSelect {
            let rect = Self.rect(from: dragStart, to: point)
            areaSelection = rect.width > 4 && rect.height > 4
                ? PDFAreaSelection(page: dragPage.index, rect: rect) : nil
            return true
        }
        guard let drawing = makeDrawing(to: point, onPage: dragPage.index) else { return true }
        setDrawings(drawings() + [drawing], "Add \(drawing.title)")
        // As in Preview: a shape just drawn is picked up, ready to be
        // moved or restyled, and the pointer goes back to selecting. A
        // sketch keeps its pen.
        if tool != .ink {
            tool = .select
            selectedDrawingID = drawing.id
        }
        return true
    }

    func mouseMoved(_ event: NSEvent, in view: PDFView) {
        if tool != .select { NSCursor.crosshair.set() }
        guard magnifier else { return }
        let viewPoint = view.convert(event.locationInWindow, from: nil)
        guard let page = view.page(for: viewPoint, nearest: false) else {
            loupe?.isHidden = true
            return
        }
        let loupe = self.loupe ?? {
            let made = PDFLoupeView(frame: CGRect(x: 0, y: 0, width: PDFLoupeView.side, height: PDFLoupeView.side))
            view.addSubview(made)
            self.loupe = made
            return made
        }()
        loupe.isHidden = false
        loupe.page = page
        loupe.pagePoint = view.convert(viewPoint, to: page)
        loupe.magnification = view.scaleFactor * 2.5
        loupe.frame.origin = CGPoint(x: viewPoint.x - PDFLoupeView.side / 2,
                                     y: viewPoint.y - PDFLoupeView.side / 2)
        loupe.needsDisplay = true
    }

    /// Delete and ` — true when the tools used the key. Escape is always
    /// full screen, so it is never taken here.
    func keyDown(_ event: NSEvent, in view: PDFView) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch event.keyCode {
        case 51 where selectedDrawingID != nil, 117 where selectedDrawingID != nil:   // Delete, Forward Delete
            deleteSelectedDrawing()
            return true
        default:
            if modifiers.isEmpty, event.charactersIgnoringModifiers == "`" {
                magnifier.toggle()
                return true
            }
            return false
        }
    }

    /// ⌘C with an area drawn: the area as a picture, as in Preview.
    func copyAreaSelection() -> Bool {
        guard let areaSelection, let page = view?.document?.page(at: areaSelection.page),
              let image = PDFDrawingIO.image(of: areaSelection.rect, on: page, scale: 3) else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        return true
    }

    // MARK: Shapes

    private func makeDrawing(to point: CGPoint, onPage index: Int) -> PDFDrawing? {
        guard let kind = tool.drawingKind else { return nil }
        let pad = CGFloat(lineWidth) * 3 + 2
        switch kind {
        case .ink:
            guard inkPoints.count > 1 else { return nil }
            let xs = inkPoints.map(\.x), ys = inkPoints.map(\.y)
            let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
            return PDFDrawing(kind: .ink, page: index, bounds: box.insetBy(dx: -pad, dy: -pad),
                              strokes: [inkPoints], stroke: strokeColor, lineWidth: lineWidth)
        case .line, .arrow:
            guard hypot(point.x - dragStart.x, point.y - dragStart.y) > 4 else { return nil }
            let box = Self.rect(from: dragStart, to: point).insetBy(dx: -pad * 2, dy: -pad * 2)
            return PDFDrawing(kind: kind, page: index, bounds: box, strokes: [[dragStart, point]],
                              stroke: strokeColor, lineWidth: lineWidth)
        case .rectangle, .oval:
            let box = Self.rect(from: dragStart, to: point)
            guard box.width > 4, box.height > 4 else { return nil }
            return PDFDrawing(kind: kind, page: index, bounds: box, stroke: strokeColor,
                              fill: fillColor, lineWidth: lineWidth)
        case .text, .signature:
            return nil
        }
    }

    private static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// A dashed box, drawn on the open copy only.
    private static func outline(_ rect: CGRect, color: NSColor) -> PDFAnnotation {
        let annotation = PDFAnnotation(bounds: rect, forType: .square, withProperties: nil)
        let border = PDFBorder()
        border.lineWidth = 1
        border.style = .dashed
        border.dashPattern = [4, 3]
        annotation.border = border
        annotation.color = color
        annotation.shouldPrint = false
        return annotation
    }

    private func showDrawingOutline() {
        if let drawingOutline { drawingOutline.page.removeAnnotation(drawingOutline.annotation) }
        drawingOutline = nil
        guard let drawing = selectedDrawing, let page = view?.document?.page(at: drawing.page) else { return }
        let outline = Self.outline(drawing.bounds.insetBy(dx: -3, dy: -3), color: .controlAccentColor)
        page.addAnnotation(outline)
        drawingOutline = (page, outline)
    }

    private func showAreaOutline() {
        if let areaOutline { areaOutline.page.removeAnnotation(areaOutline.annotation) }
        areaOutline = nil
        guard let areaSelection, let page = view?.document?.page(at: areaSelection.page) else { return }
        let outline = Self.outline(areaSelection.rect, color: .controlAccentColor)
        page.addAnnotation(outline)
        areaOutline = (page, outline)
    }

    /// Re-draws the picked-up drawing's outline after the drawings were
    /// repainted (an undo, a restyle).
    func refreshOutlines() {
        if selectedDrawing == nil { selectedDrawingID = nil }
        showDrawingOutline()
        showAreaOutline()
    }
}

// MARK: - Painting and reading drawings

extension PDFReaderProxy {
    /// Paints the reading's drawings afresh.
    func applyDrawings(_ drawings: [PDFDrawing]) {
        for painted in drawingDrawn.values { painted.page.removeAnnotation(painted.annotation) }
        drawingDrawn.removeAll()
        guard let doc = view?.document else { return }
        for drawing in drawings {
            guard drawing.page >= 0, drawing.page < doc.pageCount, let page = doc.page(at: drawing.page) else { continue }
            let annotation = PDFDrawingIO.annotation(for: drawing)
            page.addAnnotation(annotation)
            drawingDrawn[drawing.id] = (page, annotation)
        }
    }
}

/// Drawings to and from PDF annotations — painted on the open copy, written
/// into an exported one, and read out of a PDF that already carries them
/// (Preview's own sketches, shapes and text boxes).
nonisolated enum PDFDrawingIO {
    /// The PDF annotation a drawing is.
    static func annotation(for drawing: PDFDrawing) -> PDFAnnotation {
        let border = PDFBorder()
        border.lineWidth = CGFloat(drawing.lineWidth)
        let box = drawing.bounds
        let annotation: PDFAnnotation
        switch drawing.kind {
        case .rectangle, .oval:
            annotation = PDFAnnotation(bounds: box, forType: drawing.kind == .rectangle ? .square : .circle,
                                       withProperties: nil)
            annotation.color = drawing.stroke.platformColor
            annotation.interiorColor = drawing.fill?.platformColor
            annotation.border = border
        case .line, .arrow:
            annotation = PDFAnnotation(bounds: box, forType: .line, withProperties: nil)
            let points = drawing.strokes.first ?? []
            let start = points.first ?? CGPoint(x: box.minX, y: box.minY)
            let end = points.last ?? CGPoint(x: box.maxX, y: box.maxY)
            annotation.startPoint = CGPoint(x: start.x - box.minX, y: start.y - box.minY)
            annotation.endPoint = CGPoint(x: end.x - box.minX, y: end.y - box.minY)
            annotation.endLineStyle = drawing.kind == .arrow ? .openArrow : .none
            annotation.color = drawing.stroke.platformColor
            annotation.border = border
        case .ink, .signature:
            annotation = PDFAnnotation(bounds: box, forType: .ink, withProperties: nil)
            for stroke in drawing.strokes where stroke.count > 1 {
                let path = NSBezierPath()
                path.lineWidth = CGFloat(drawing.lineWidth)
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: CGPoint(x: stroke[0].x - box.minX, y: stroke[0].y - box.minY))
                for point in stroke.dropFirst() {
                    path.line(to: CGPoint(x: point.x - box.minX, y: point.y - box.minY))
                }
                annotation.add(path)
            }
            annotation.color = drawing.stroke.platformColor
            annotation.border = border
        case .text:
            annotation = PDFAnnotation(bounds: box, forType: .freeText, withProperties: nil)
            annotation.contents = drawing.text ?? ""
            annotation.font = NSFont.systemFont(ofSize: CGFloat(drawing.fontSize))
            annotation.fontColor = drawing.stroke.platformColor
            annotation.color = drawing.fill?.platformColor ?? .clear
            let none = PDFBorder()
            none.lineWidth = 0
            annotation.border = none
        }
        annotation.modificationDate = drawing.createdAt
        return annotation
    }

    /// The box a text box needs for its words, its top-left at `topLeft`.
    static func textBounds(for text: String, fontSize: Double, at topLeft: CGPoint) -> CGRect {
        let shown = text.isEmpty ? "Text" : text
        let font = NSFont.systemFont(ofSize: CGFloat(fontSize))
        let measured = (shown as NSString).boundingRect(
            with: CGSize(width: 320, height: 10_000),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font])
        let size = CGSize(width: ceil(measured.width) + 12, height: ceil(measured.height) + 8)
        return CGRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height)
    }

    private static let drawingTypes: Set<String> = ["ink", "square", "circle", "line", "freetext"]

    /// Whether an annotation is one a drawing is written as.
    static func isDrawing(_ annotation: PDFAnnotation) -> Bool {
        drawingTypes.contains((annotation.type ?? "").lowercased())
    }

    /// The drawings a PDF already carries, taken off its pages so that from
    /// here on the reading paints them (and can move and delete them).
    static func takeDrawings(from pdf: PDFDocument) -> [PDFDrawing] {
        var found: [PDFDrawing] = []
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            for annotation in page.annotations where isDrawing(annotation) {
                if let drawing = drawing(from: annotation, page: index) { found.append(drawing) }
                page.removeAnnotation(annotation)
            }
        }
        return found
    }

    /// Takes every drawing annotation off a document's pages.
    static func removeDrawings(from pdf: PDFDocument) {
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            for annotation in page.annotations where isDrawing(annotation) {
                page.removeAnnotation(annotation)
            }
        }
    }

    /// Writes drawings into a document's pages.
    static func write(_ drawings: [PDFDrawing], into pdf: PDFDocument) {
        for drawing in drawings {
            guard drawing.page >= 0, drawing.page < pdf.pageCount, let page = pdf.page(at: drawing.page) else { continue }
            page.addAnnotation(annotation(for: drawing))
        }
    }

    private static func drawing(from annotation: PDFAnnotation, page: Int) -> PDFDrawing? {
        let box = annotation.bounds
        guard !box.isEmpty else { return nil }
        let stroke = PDFMarkColor(platformColor: annotation.color) ?? PDFMarkColor(red: 0, green: 0, blue: 0)
        let width = Double(annotation.border?.lineWidth ?? 1)
        switch (annotation.type ?? "").lowercased() {
        case "square", "circle":
            return PDFDrawing(kind: annotation.type?.lowercased() == "square" ? .rectangle : .oval,
                              page: page, bounds: box, stroke: stroke,
                              fill: annotation.interiorColor.flatMap(PDFMarkColor.init(platformColor:)),
                              lineWidth: width, createdAt: annotation.modificationDate ?? Date(),
                              fromDocument: true)
        case "line":
            let start = CGPoint(x: annotation.startPoint.x + box.minX, y: annotation.startPoint.y + box.minY)
            let end = CGPoint(x: annotation.endPoint.x + box.minX, y: annotation.endPoint.y + box.minY)
            return PDFDrawing(kind: annotation.endLineStyle == .none ? .line : .arrow, page: page,
                              bounds: box, strokes: [[start, end]], stroke: stroke, lineWidth: width,
                              createdAt: annotation.modificationDate ?? Date(), fromDocument: true)
        case "ink":
            let strokes = (annotation.paths ?? []).map { path in
                points(of: path).map { CGPoint(x: $0.x + box.minX, y: $0.y + box.minY) }
            }.filter { $0.count > 1 }
            guard !strokes.isEmpty else { return nil }
            return PDFDrawing(kind: .ink, page: page, bounds: box, strokes: strokes, stroke: stroke,
                              lineWidth: width, createdAt: annotation.modificationDate ?? Date(),
                              fromDocument: true)
        case "freetext":
            let text = annotation.contents ?? ""
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let color = annotation.fontColor.flatMap(PDFMarkColor.init(platformColor:)) ?? stroke
            let background = annotation.color.alphaComponent > 0.01
                ? PDFMarkColor(platformColor: annotation.color) : nil
            return PDFDrawing(kind: .text, page: page, bounds: box, stroke: color, fill: background,
                              lineWidth: 0, text: text, fontSize: Double(annotation.font?.pointSize ?? 12),
                              createdAt: annotation.modificationDate ?? Date(), fromDocument: true)
        default:
            return nil
        }
    }

    private static func points(of path: NSBezierPath) -> [CGPoint] {
        var result: [CGPoint] = []
        var buffer = [CGPoint](repeating: .zero, count: 3)
        for index in 0..<path.elementCount {
            let kind = path.element(at: index, associatedPoints: &buffer)
            switch kind {
            case .moveTo, .lineTo: result.append(buffer[0])
            case .curveTo, .cubicCurveTo: result.append(buffer[2])
            case .quadraticCurveTo: result.append(buffer[1])
            default: break
            }
        }
        return result
    }

    /// A region of a page as a picture, `scale` pixels to the point.
    static func image(of rect: CGRect, on page: PDFPage, scale: CGFloat) -> NSImage? {
        let box = PDFDisplayBox.mediaBox
        let drawn = rect.applying(page.transform(for: box))
        let width = Int(ceil(drawn.width * scale)), height = Int(ceil(drawn.height * scale))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -drawn.minX, y: -drawn.minY)
        page.draw(with: box, to: context)
        guard let cgImage = context.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: drawn.size)
    }
}

// MARK: - The magnifier

/// Preview's loupe: a disc that shows the page under the pointer larger.
/// It takes no clicks, so reading and selecting go on beneath it.
final class PDFLoupeView: NSView {
    static let side: CGFloat = 220

    var page: PDFPage?
    var pagePoint: CGPoint = .zero
    var magnification: CGFloat = 2.5

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let page else { return }
        let disc = bounds.insetBy(dx: 3, dy: 3)
        context.saveGState()
        context.addEllipse(in: disc)
        context.clip()
        context.setFillColor(NSColor.white.cgColor)
        context.fill(disc)
        let box = PDFDisplayBox.mediaBox
        let centre = pagePoint.applying(page.transform(for: box))
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.scaleBy(x: magnification, y: magnification)
        context.translateBy(x: -centre.x, y: -centre.y)
        page.draw(with: box, to: context)
        context.restoreGState()
        context.setStrokeColor(NSColor.secondaryLabelColor.cgColor)
        context.setLineWidth(2)
        context.strokeEllipse(in: disc)
    }
}

// MARK: - The toolbar

/// The Markup toolbar: Preview's tools in one slim bar over the top of the
/// page — only when the reader has asked for it (⇧⌘A).
struct PDFMarkupToolbar: View {
    @Bindable var tools: PDFMarkupTools
    let preview: PDFPreviewController
    var onTextMark: (_ typeID: String) -> Void

    var body: some View {
        HStack(spacing: 2) {
            toolButton(.select)
            toolButton(.rectSelect)
            toolButton(.ink)
            Menu {
                ForEach([PDFMarkupTool.rectangle, .oval, .line, .arrow]) { shape in
                    Button { tools.tool = shape } label: { Label(shape.title, systemImage: shape.symbol) }
                }
            } label: {
                Image(systemName: [.rectangle, .oval, .line, .arrow].contains(tools.tool)
                      ? tools.tool.symbol : "square.on.circle")
            }
            .menuIndicator(.hidden)
            .help("Shapes")
            .frame(width: 34)
            toolButton(.text)
            toolButton(.note)
            Menu {
                ForEach(PDFSignatureStore.shared.signatures) { signature in
                    Button {
                        preview.placeSignature(signature)
                    } label: {
                        Text(signature.name)
                    }
                }
                if !PDFSignatureStore.shared.signatures.isEmpty { Divider() }
                Button("Create Signature…") { preview.showingSignatures = true }
            } label: {
                Image(systemName: "signature")
            }
            .menuIndicator(.hidden)
            .help("Sign")
            .frame(width: 34)

            Divider().frame(height: 18).padding(.horizontal, 4)

            iconButton("highlighter", "Highlight Selected Text") { onTextMark(PDFHighlightType.highlight.rawValue) }
            iconButton("underline", "Underline Selected Text") { onTextMark(PDFHighlight.underlineTypeID) }
            iconButton("strikethrough", "Strike Through Selected Text") { onTextMark(PDFHighlight.strikethroughTypeID) }

            Divider().frame(height: 18).padding(.horizontal, 4)

            Menu {
                Picker("Line Width", selection: Binding(get: { tools.lineWidth }, set: { tools.setLineWidth($0) })) {
                    ForEach([0.5, 1, 2, 3, 5, 8], id: \.self) { Text("\($0.formatted()) pt").tag($0) }
                }
                Picker("Text Size", selection: Binding(get: { tools.fontSize }, set: { tools.setFontSize($0) })) {
                    ForEach([9.0, 11, 12, 14, 18, 24, 36], id: \.self) { Text("\($0.formatted()) pt").tag($0) }
                }
                Divider()
                Button(tools.fillColor == nil ? "Fill with Color" : "No Fill") {
                    tools.setFill(tools.fillColor == nil ? tools.strokeColor : nil)
                }
            } label: {
                Image(systemName: "lineweight")
            }
            .menuIndicator(.hidden)
            .help("Shape Style")
            .frame(width: 34)
            ColorPicker("Color", selection: Binding(
                get: { tools.strokeColor.swiftUIColor },
                set: { color in
                    if let mark = PDFMarkColor(platformColor: NSColor(color)) { tools.setStroke(mark) }
                }), supportsOpacity: false)
                .labelsHidden()
                .help("Border and Text Color")
                .frame(width: 34)

            Divider().frame(height: 18).padding(.horizontal, 4)

            iconButton("rotate.left", "Rotate Left") { preview.rotateCurrent(by: -90) }
            iconButton("rotate.right", "Rotate Right") { preview.rotateCurrent(by: 90) }
            iconButton("crop", "Crop to Rectangular Selection") { preview.cropToSelection() }
                .disabled(tools.areaSelection == nil)
            Toggle(isOn: $tools.magnifier) {
                Image(systemName: "plus.magnifyingglass")
            }
            .toggleStyle(.button)
            .buttonStyle(.borderless)
            .help("Magnifier (`)")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.quaternary))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    private func toolButton(_ tool: PDFMarkupTool) -> some View {
        Button {
            tools.tool = tool
        } label: {
            Image(systemName: tool.symbol)
                .frame(width: 26, height: 22)
                .background(tools.tool == tool ? AnyShapeStyle(.selection) : AnyShapeStyle(.clear),
                            in: RoundedRectangle(cornerRadius: 5))
        }
        .help(tool.title)
        .accessibilityLabel(tool.title)
    }

    private func iconButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 26, height: 22)
        }
        .help(title)
        .accessibilityLabel(title)
    }
}

// MARK: - Text boxes

/// Writing (or rewriting) a text box's words.
struct PDFTextBoxEditor: View {
    let drawing: PDFDrawing
    let onSave: (PDFDrawing) -> Void
    var onDelete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var fontSize: Double = 14
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(drawing.text?.isEmpty == false ? "Edit Text Box" : "Add Text Box")
                .font(.headline)
            TextEditor(text: $text)
                .font(.system(size: min(fontSize, 24)))
                .frame(minHeight: 100)
                .focused($focused)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            Picker("Size", selection: $fontSize) {
                ForEach([9.0, 11, 12, 14, 18, 24, 36], id: \.self) { Text("\($0.formatted()) pt").tag($0) }
            }
            .frame(width: 160)
            HStack {
                if let onDelete {
                    Button("Delete", role: .destructive) { onDelete(); dismiss() }
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Save") {
                    var saved = drawing
                    saved.text = text
                    saved.fontSize = fontSize
                    saved.bounds = PDFDrawingIO.textBounds(for: text, fontSize: fontSize,
                                                          at: CGPoint(x: drawing.bounds.minX, y: drawing.bounds.maxY))
                    onSave(saved)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            text = drawing.text ?? ""
            fontSize = drawing.fontSize
            focused = true
        }
    }
}

// MARK: - Signatures

/// A signature drawn once and kept for every PDF: its strokes in a box of
/// its own (y down, as drawn), scaled onto the page when placed.
struct PDFSignature: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var strokes: [[CGPoint]]
    var size: CGSize
}

/// The signatures the reader has made, kept in the app's defaults.
@MainActor
@Observable
final class PDFSignatureStore {
    static let shared = PDFSignatureStore()
    private static let key = "pdfSignatures"

    private(set) var signatures: [PDFSignature] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([PDFSignature].self, from: data) {
            signatures = decoded
        }
    }

    func add(_ signature: PDFSignature) {
        signatures.append(signature)
        persist()
    }

    func remove(_ id: UUID) {
        signatures.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(signatures) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

/// Tools ▸ Annotate ▸ Signature: the signatures kept, and a pad to sign on
/// with the trackpad or mouse.
struct PDFSignaturesView: View {
    let onPlace: (PDFSignature) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var store = PDFSignatureStore.shared
    @State private var strokes: [[CGPoint]] = []
    @State private var current: [CGPoint] = []
    @State private var name = "Signature"

    private let padSize = CGSize(width: 420, height: 150)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Signatures").font(.headline)
            if !store.signatures.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(store.signatures) { signature in
                            VStack(spacing: 4) {
                                SignatureShape(strokes: signature.strokes, size: signature.size)
                                    .stroke(.primary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                                    .frame(width: 140, height: 50)
                                    .padding(6)
                                    .background(.background, in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                                HStack(spacing: 8) {
                                    Button("Place") { onPlace(signature); dismiss() }
                                    Button(role: .destructive) { store.remove(signature.id) } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
                Divider()
            }
            Text("Sign below with the trackpad or mouse.")
                .font(.caption)
                .foregroundStyle(.secondary)
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.background)
                RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary)
                Rectangle().fill(.quaternary).frame(height: 1).padding(.horizontal, 30).offset(y: 40)
                SignatureShape(strokes: strokes + [current], size: padSize)
                    .stroke(.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(width: padSize.width, height: padSize.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { current.append($0.location) }
                .onEnded { _ in
                    if current.count > 1 { strokes.append(current) }
                    current = []
                })
            HStack {
                TextField("Name", text: $name).frame(width: 160)
                Button("Clear") { strokes = [] }
                    .disabled(strokes.isEmpty)
                Spacer()
                Button("Done", role: .cancel) { dismiss() }
                Button("Save and Place") {
                    let signature = PDFSignature(name: name.isEmpty ? "Signature" : name,
                                                 strokes: strokes, size: padSize)
                    store.add(signature)
                    onPlace(signature)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(strokes.isEmpty)
            }
        }
        .padding(20)
    }
}

/// A signature's strokes, scaled to fit the frame.
struct SignatureShape: Shape {
    let strokes: [[CGPoint]]
    let size: CGSize

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / max(size.width, 1), rect.height / max(size.height, 1))
        var path = Path()
        for stroke in strokes where stroke.count > 1 {
            path.move(to: CGPoint(x: rect.minX + stroke[0].x * scale, y: rect.minY + stroke[0].y * scale))
            for point in stroke.dropFirst() {
                path.addLine(to: CGPoint(x: rect.minX + point.x * scale, y: rect.minY + point.y * scale))
            }
        }
        return path
    }
}
#endif
