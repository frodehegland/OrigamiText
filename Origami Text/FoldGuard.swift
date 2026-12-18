//
//  FoldGuard.swift
//  Origami Text (iOS)
//
//  iPhone Duo, part folded (17 Dec 2026, Frode: "when the device is part
//  folded the user cannot accidentally turn page or issue commands down the
//  bottom third of the display. Only page turning top right and left").
//
//  Held half-open, the hands rest on the screen's foot and beside the fold.
//  While the hinge is partly open and the controls are put away — thumb
//  reading — the bottom 15% of the display and, on each side of the fold,
//  the 15% of that side nearest it take no touch at all (17 Dec 2026, Frode:
//  "only make the bottom 15% by height and 15% in each display from the fold
//  not interactable unless user has tapped for controls on top to appear").
//  With the controls showing every part answers. The page turns only from
//  its top corners: top left back, top right on. Flat or closed, everything
//  is as before.
//
//  The hinge is read as input (UIHinge: "use hinge updates when your app
//  treats the hinge as input"), never for layout: nothing moves on folding.
//

import SwiftUI

/// What the reading's parts need to know of the fold.
struct FoldGuardState: Equatable {
    /// The hinge is partly open: the guard is on.
    var active = false
    /// The whole display, in the global space.
    var screen: CGRect = .zero

    /// The foot of the top third, where page turning stops.
    var turnBottom: CGFloat { screen.minY + screen.height / 3 }
}

extension EnvironmentValues {
    @Entry var foldGuard = FoldGuardState()
    /// The part-open spread's turn for the column this view stands in —
    /// a paragraph's text view calls it on a plain tap, since its own
    /// gestures keep the tap from SwiftUI (17 Dec 2026).
    @Entry var columnTap: (@MainActor () -> Void)? = nil
}

/// The reading's fold guard: watches the hinge, hands the state down, and
/// lays the shield over the hand's resting places while partly open and
/// thumb reading.
struct FoldGuardModifier: ViewModifier {
    @State private var state = FoldGuardState()
    /// The controls are showing: not thumb reading, so nothing is shielded.
    var controlsShown = false
    /// A tap in the guarded bottom margin: the reader shows its controls
    /// there (17 Dec 2026).
    var onBottomTap: () -> Void = {}

    func body(content: Content) -> some View {
        content
            .environment(\.foldGuard, state)
            .background {
                // The whole display's frame, safe areas and all.
                Color.clear
                    .ignoresSafeArea()
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { state.screen = $0 }
            }
            .overlay {
                if state.active, !controlsShown {
                    // The shield: every touch in its zones — a tap, a press,
                    // a drag — ends there, so a resting hand turns nothing.
                    GeometryReader { geometry in
                        let zones = Self.zones(in: geometry)
                        ZStack {
                            // Beside the fold: nothing at all.
                            Color.clear
                                .contentShape(GuardZones(rects: Array(zones.dropFirst())))
                                .gesture(DragGesture(minimumDistance: 0).onChanged { _ in })
                            // The bottom margin: a tap shows the controls; a
                            // swipe or press there still does nothing.
                            Color.clear
                                .contentShape(GuardZones(rects: Array(zones.prefix(1))))
                                .onTapGesture { onBottomTap() }
                                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in })
                                .accessibilityElement()
                                .accessibilityLabel("Show the controls")
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                    .ignoresSafeArea()
                }
            }
            .modifier(HingeWatch(active: $state.active))
    }
}

extension FoldGuardModifier {
    /// The shielded zones, in the display's space: the bottom 15% of its
    /// height, and the fold with 15% of each side next to it — across the
    /// sides' widths when the fold stands upright, their heights when it
    /// lies across. Without a fold reported, the bottom alone.
    static func zones(in geometry: GeometryProxy) -> [CGRect] {
        let size = geometry.size
        var rects = [CGRect(x: 0, y: size.height * 0.85, width: size.width, height: size.height * 0.15)]
        if #available(iOS 27.1, *),
           let fold = geometry.reservedRegions(kind: .division).first(where: \.isActive)?.frame {
            if fold.height >= fold.width {
                let start = fold.minX - fold.minX * 0.15
                let end = fold.maxX + (size.width - fold.maxX) * 0.15
                rects.append(CGRect(x: start, y: 0, width: end - start, height: size.height))
            } else {
                let start = fold.minY - fold.minY * 0.15
                let end = fold.maxY + (size.height - fold.maxY) * 0.15
                rects.append(CGRect(x: 0, y: start, width: size.width, height: end - start))
            }
        }
        return rects
    }
}

/// The shield's zones as one shape, so touches between them pass through.
private struct GuardZones: Shape {
    let rects: [CGRect]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        rects.forEach { path.addRect($0) }
        return path
    }
}

/// The hinge's status, where the system has one (iOS 27.1: iPhone Duo).
private struct HingeWatch: ViewModifier {
    @Binding var active: Bool

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, new in
                let partly = new.hinge?.status == .partiallyOpen
                if partly != active { active = partly }
            }
        } else {
            content
        }
    }
}

extension View {
    /// The hand's resting places quiet (while thumb reading) and page
    /// turning at the top corners while an iPhone Duo is part folded.
    func foldGuard(controlsShown: Bool, onBottomTap: @escaping () -> Void = {}) -> some View {
        modifier(FoldGuardModifier(controlsShown: controlsShown, onBottomTap: onBottomTap))
    }
}

// MARK: - Book pages each side of the fold

/// Part open (17 Dec 2026, Frode: "in Duo always column view when in part
/// fold, just like traditional Apple Books"): whatever the reading mode, the
/// text is set as a book's pages — one page each side of the fold, side by
/// side when the fold stands upright, one above the other when it lies
/// across. Nothing scrolls: the words are laid out once at the page's width
/// (out of sight), measured block by block and line by line, and cut into
/// pages only between lines, a heading never left at a page's foot. The
/// words run on page to page — left, right, then the next left — with no
/// page left blank between (18 Dec 2026, Frode: "make sure text flows
/// through one column on the left and one on the right and so on"). A tap
/// on the second page (right, or below) turns on to the next two, a tap on
/// the first back — except a tap on a link, a citation or a note, which is
/// theirs. The book is measured a chunk at a time (some sixty blocks,
/// broken between sections), so a long book never lays out whole. Flat or closed, or where the system reports no
/// fold, the reading is as it was.

/// One block of the reading — a heading or a paragraph (a figure, a code
/// block, a rule) — as the pages see it.
struct BookBlockID: Hashable, Sendable {
    let id: String
    let heading: Bool
}

/// Where the book pages stand: the chunk, and the left page within it
/// (negative counts from the chunk's end, once measured).
struct BookPlace: Equatable {
    var chunk = 0
    var page = 0
    /// A block to land on once the chunk is measured (carried in from the
    /// reading as the phone folds).
    var landOn: String?
    /// The first block on the current first page (carried back out).
    var topID: String?
}

/// What the out-of-sight layout reports: each block's frame in the flow,
/// and a text block's lines (in its own space).
@MainActor @Observable final class BookFlowMeasure {
    var frames: [String: CGRect] = [:]
    var lines: [String: [CGRect]] = [:]
}

extension EnvironmentValues {
    /// Set only on the measuring layout.
    @Entry var bookMeasure: BookFlowMeasure? = nil
    /// The block a view stands in, for its text view's line report.
    @Entry var bookBlockID: String? = nil
}

private enum BookFlowSpace { static let name = "bookFlow" }

/// Reports a block's frame to the measure, where there is one.
private struct BookBlock: ViewModifier {
    @Environment(\.bookMeasure) private var measure
    let id: String

    func body(content: Content) -> some View {
        content
            .environment(\.bookBlockID, id)
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(BookFlowSpace.name))
            } action: { rect in
                guard let measure, measure.frames[id] != rect else { return }
                measure.frames[id] = rect
            }
    }
}

/// A line of text, or a whole heading, figure or rule: what a page is cut
/// between.
private struct BookLineUnit {
    let top: CGFloat
    let bottom: CGFloat
    let id: String
    let heading: Bool
}

/// One page: where it starts in the flow, how much of it shows, and the
/// blocks it touches.
struct BookPage: Equatable {
    let start: CGFloat
    let height: CGFloat
    let firstID: String
}

struct FoldSpread<Normal: View, Block: View>: View {
    @Environment(\.foldGuard) private var foldGuard
    /// The book's blocks in order, a chunk at a time.
    let chunks: [[BookBlockID]]
    @Binding var place: BookPlace
    /// Kept clear at each page's foot (the reading's fade).
    var bottomInset: CGFloat = 40
    /// The spread opened (true) or closed (false) — to carry the place.
    var onSpread: (Bool) -> Void = { _ in }
    @ViewBuilder let normal: () -> Normal
    @ViewBuilder let block: (BookBlockID) -> Block

    @State private var measure = BookFlowMeasure()

    private let spacing: CGFloat = 14
    private let topInset: CGFloat = 34
    private let trailingInset: CGFloat = 20
    /// The left (or upper) page stands a little further from its edge.
    private let firstLeadingInset: CGFloat = 56
    private let secondLeadingInset: CGFloat = 22

    var body: some View {
        GeometryReader { geometry in
            let sides = foldGuard.active ? Self.sides(in: geometry) : nil
            Group {
                if sides != nil, !chunks.isEmpty {
                    // The pages run to the display's very edges: laid out
                    // inside the safe area, the reading stopped 84 pt
                    // short of the right edge, and a thumb's tap at the
                    // outer edge of the right page — where a reader turns
                    // on — met nothing (17 Dec 2026).
                    GeometryReader { full in
                        if let edgeToEdge = Self.sides(in: full) {
                            spread(edgeToEdge, size: full.size)
                        }
                    }
                    .ignoresSafeArea(.container, edges: .horizontal)
                } else {
                    normal()
                }
            }
            .onChange(of: sides != nil, initial: true) { _, opened in onSpread(opened) }
        }
    }

    /// The two sides of the fold, in this view's space — nil without one.
    static func sides(in geometry: GeometryProxy) -> (CGRect, CGRect)? {
        guard #available(iOS 27.1, *),
              let fold = geometry.reservedRegions(kind: .division).first(where: \.isActive)?.frame
        else { return nil }
        let size = geometry.size
        let first: CGRect, second: CGRect
        if fold.height >= fold.width {
            // Upright: left and right.
            first = CGRect(x: 0, y: 0, width: max(fold.minX, 0), height: size.height)
            second = CGRect(x: fold.maxX, y: 0, width: max(size.width - fold.maxX, 0), height: size.height)
        } else {
            // Across: above and below.
            first = CGRect(x: 0, y: 0, width: size.width, height: max(fold.minY, 0))
            second = CGRect(x: 0, y: fold.maxY, width: size.width, height: max(size.height - fold.maxY, 0))
        }
        guard min(first.width, second.width) >= 120, min(first.height, second.height) >= 120 else { return nil }
        return (first, second)
    }

    /// Cuts the measured flow into pages: each page takes lines (and whole
    /// figures, rules, headings) while they fit, never ends on a heading
    /// whose words would turn over, and shows nothing of the next line.
    static func pages(_ blocks: [BookBlockID], measure: BookFlowMeasure,
                      height: CGFloat) -> [BookPage] {
        var units: [BookLineUnit] = []
        for block in blocks {
            guard let frame = measure.frames[block.id] else { continue }
            if let lines = measure.lines[block.id], !lines.isEmpty {
                for line in lines {
                    units.append(BookLineUnit(top: frame.minY + line.minY,
                                      bottom: min(frame.minY + line.maxY, frame.maxY),
                                      id: block.id, heading: false))
                }
            } else {
                units.append(BookLineUnit(top: frame.minY, bottom: frame.maxY,
                                  id: block.id, heading: block.heading))
            }
        }
        guard height > 40 else { return [] }
        var pages: [BookPage] = []
        var index = 0
        while index < units.count {
            let start = units[index].top
            var last = index
            while last + 1 < units.count, units[last + 1].bottom - start <= height { last += 1 }
            // A heading goes over with its words.
            var keep = last
            while keep > index, units[keep].heading, keep + 1 < units.count { keep -= 1 }
            if keep > index || !units[keep].heading { last = keep }
            pages.append(BookPage(start: start,
                                  height: min(units[last].bottom, start + height) - start,
                                  firstID: units[index].id))
            index = last + 1
        }
        return pages
    }

    /// A page's address: its chunk, and its place among that chunk's pages.
    private struct PageAddress: Equatable {
        let chunk: Int
        let index: Int
    }

    private func spread(_ sides: (CGRect, CGRect), size: CGSize) -> some View {
        // Whole points, as every page's origin is: a fraction of a point
        // between the measure and a page wrapped one word differently and
        // drew it on both pages ("handles to | to choose", 18 Dec 2026).
        let width = max(min(sides.0.width - firstLeadingInset, sides.1.width - secondLeadingInset)
                        - trailingInset, 100).rounded(.down)
        let height = min(sides.0.height, sides.1.height) - topInset - bottomInset
        // The pages flow on from chunk to chunk — the right page may open
        // the next chunk, and the left page may close the one before — so
        // the chunks either side are measured as well.
        let chunk = min(max(place.chunk, 0), chunks.count - 1)
        let near = Array(max(chunk - 1, 0)...min(chunk + 1, chunks.count - 1))
        let pagesOf: [Int: [BookPage]] = Dictionary(uniqueKeysWithValues: near.map {
            ($0, Self.pages(chunks[$0], measure: measure, height: height))
        })
        let count = { (c: Int) in pagesOf[c]?.count ?? 0 }
        // The left page: a negative index counts from the chunk's end
        // (turning back into the chunk before).
        let left: PageAddress = {
            let pages = count(chunk)
            let index = place.page < 0 ? pages + place.page : place.page
            return PageAddress(chunk: chunk, index: max(min(index, max(pages - 1, 0)), 0))
        }()
        let after = { (address: PageAddress) -> PageAddress? in
            if address.index + 1 < count(address.chunk) {
                return PageAddress(chunk: address.chunk, index: address.index + 1)
            }
            return address.chunk + 1 < chunks.count ? PageAddress(chunk: address.chunk + 1, index: 0) : nil
        }
        let right = after(left)
        let page = { (address: PageAddress?) -> BookPage? in
            guard let address, let pages = pagesOf[address.chunk],
                  pages.indices.contains(address.index) else { return nil }
            return pages[address.index]
        }
        let leftPage = page(left)
        return ZStack(alignment: .topLeading) {
            // The nearby chunks at the page's width, out of sight: the
            // measure the pages are cut from.
            ZStack(alignment: .topLeading) {
                ForEach(near, id: \.self) { index in
                    flow(chunks[index])
                        .frame(width: width, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .environment(\.bookMeasure, measure)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            self.page(leftPage, blocks: chunks[left.chunk], in: sides.0, width: width,
                      leading: firstLeadingInset, label: "Previous pages") {
                // Back two pages.
                if left.index >= 2 {
                    place.page = left.index - 2
                } else if left.index == 1 {
                    if chunk > 0 { place = BookPlace(chunk: chunk - 1, page: -1) } else { place.page = 0 }
                } else if chunk > 0 {
                    place = BookPlace(chunk: chunk - 1, page: -2)
                }
            }
            self.page(page(right), blocks: right.map { chunks[$0.chunk] } ?? [], in: sides.1,
                      width: width, leading: secondLeadingInset, label: "Next pages") {
                // On two pages: the one after the right page.
                guard let right, let next = after(right) else { return }
                place = BookPlace(chunk: next.chunk, page: next.index)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // A block carried in from the reading: its page, once measured.
        .onChange(of: pagesOf[chunk] ?? [], initial: true) { _, pages in
            let blocks = chunks[chunk]
            if let target = place.landOn, !pages.isEmpty,
               let wanted = blocks.firstIndex(where: { $0.id == target }),
               let at = pages.lastIndex(where: { page in
                   (blocks.firstIndex(where: { $0.id == page.firstID }) ?? .max) <= wanted
               }) {
                place.page = at
                place.landOn = nil
            }
        }
        .onChange(of: leftPage?.firstID, initial: true) { _, top in
            if place.topID != top { place.topID = top }
        }
    }

    /// The blocks in order, spaced as the reading spaces them, each
    /// reporting where it lies.
    private func flow(_ blocks: [BookBlockID]) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(blocks, id: \.id) { item in
                block(item).modifier(BookBlock(id: item.id))
            }
        }
        .coordinateSpace(.named(BookFlowSpace.name))
    }

    @ViewBuilder private func page(_ page: BookPage?, blocks: [BookBlockID],
                                   in side: CGRect, width: CGFloat, leading: CGFloat,
                                   label: String, turn: @escaping @MainActor () -> Void) -> some View {
        // Only the blocks the page touches are set on it, from the first
        // of them — their layout matches the measure's, as their width
        // and spacing do.
        let shown: [BookBlockID] = page.map { page in
            blocks.filter { block in
                guard let frame = measure.frames[block.id] else { return false }
                return frame.maxY > page.start && frame.minY < page.start + page.height
            }
        } ?? []
        let firstTop = shown.first.flatMap { measure.frames[$0.id]?.minY } ?? 0
        ZStack(alignment: .topLeading) {
            Color.clear
            if let page, !shown.isEmpty {
                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(shown, id: \.id) { item in block(item) }
                }
                .frame(width: width, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .offset(y: firstTop - page.start)
                .frame(width: width, height: page.height, alignment: .topLeading)
                .clipShape(Rectangle())
                .padding(.leading, leading)
                .padding(.top, topInset)
            }
        }
        .frame(width: side.width, height: side.height, alignment: .topLeading)
        .clipShape(Rectangle())
        .contentShape(Rectangle())
        // Taps on the words come through the text view (columnTap);
        // taps on blank space come here. Both go through LinkTapClock,
        // which lets a link claim its tap and turns once per tap.
        .environment(\.columnTap, { LinkTapClock.turn(turn) })
        .onTapGesture { LinkTapClock.turn(turn) }
        .accessibilityAction(named: label, turn)
        .offset(x: side.minX.rounded(), y: side.minY.rounded())
    }
}

/// When a paragraph last handled a link's tap — the spread's column tap
/// stands aside for it.
@MainActor enum LinkTapClock {
    static var last: Date = .distantPast
    /// When the spread last turned: one tap seen by both the text view
    /// and SwiftUI turns once.
    private static var lastTurn: Date = .distantPast

    /// A moment's wait lets a link's own tap claim it first.
    static func turn(_ turn: @escaping @MainActor () -> Void) {
        let asked = Date.now
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard Date.now.timeIntervalSince(last) > 0.5,
                  asked.timeIntervalSince(lastTurn) > 0.35 else { return }
            lastTurn = .now
            turn()
        }
    }
}
