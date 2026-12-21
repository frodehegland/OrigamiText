#if os(visionOS)
import SwiftUI
import RealityKit
import AVFoundation
import AVKit
import NaturalLanguage
import UniformTypeIdentifiers
import FoundationModels
import WebKit
import UIKit
import os

/// Decoded figure images by asset id: an asset's base64 becomes a
/// UIImage once, not once per render pass — a reading redraws on every
/// scroll and every drag of a slider, and a figure
/// is measured as well as drawn. NSCache empties itself under memory
/// pressure. (The Mac reading's figureImageCache, for this platform.)
private let visionFigureCache = NSCache<NSString, UIImage>()

/// Internal: the room's media panels draw from it too (4 Dec 2026).
func visionFigureImage(for asset: LiquidDoc.Asset) -> UIImage? {
    if let hit = visionFigureCache.object(forKey: asset.id as NSString) { return hit }
    guard let data = asset.data, let image = UIImage(data: data) else { return nil }
    visionFigureCache.setObject(image, forKey: asset.id as NSString)
    return image
}

/// Which figure a window stands for: the reading it belongs to and the
/// asset within it. Ids, not bytes — a window value is archived by the
/// system, and a figure's megabytes have no business travelling through
/// it when the document is in the index already.
struct VisionFigureTarget: Codable, Hashable {
    let docID: String
    let assetID: String
}

/// One figure in a visionOS reading: the image as the document carries
/// it — or, when the asset is missing or will not decode, a quiet plate
/// naming what should have stood there and why it could not. A blank
/// line is the thing this view exists to prevent: it is what every
/// figure in every reading here was until now.
///
/// Double-tap and the figure takes a window of its own (the "figure"
/// WindowGroup) — the Mac's double-click, and the phone's double-tap
/// into its figure card.
struct VisionFigureView: View {
    let asset: LiquidDoc.Asset?
    let alt: String
    /// The reading this figure stands in, so its window can find it.
    /// Empty for a figure with no document behind it — the plate then
    /// simply has nothing to open.
    var docID: String = ""
    /// Show Reference for a linked figure: its bibliography entry's
    /// card, by the figure's `citationKey`. Nil when it has none.
    var onShowReference: (() -> Void)? = nil

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL
    /// In the room, the picture comes out as a card beside the page
    /// rather than a window (1 Dec 2026, Frode).
    @Environment(\.visionReadingInRoom) private var inRoom
    @Environment(VisionModel.self) private var model: VisionModel?
    /// The long press's actions, drawn on the figure itself — no
    /// presented menu can appear on a RealityKit attachment.
    @State private var showsActions = false
    /// A video's picture playing in the page (3 Dec 2026, Frode).
    @State private var playing = false

    var body: some View {
        if let asset, let image = visionFigureImage(for: asset), let url = asset.linkURL,
           let video = YouTubeVideo(url: url), playing {
            // Author's embedded video, playing where its picture stood, at
            // the picture's shape; scrolls with the words.
            VisionInlineVideo(video: video)
                .aspectRatio(image.size.width / max(image.size.height, 1), contentMode: .fit)
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 440)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .bottom) {
                    HStack(spacing: 8) {
                        Button("Play in a Window", systemImage: "macwindow") {
                            playing = false
                            openWindow(id: "youtube", value: video)
                        }
                        Button("Open in Safari", systemImage: "safari") {
                            playing = false
                            if let page = video.watchURL { UIApplication.shared.open(page) }
                        }
                        Button("Stop", systemImage: "stop.fill") { playing = false }
                    }
                    .labelStyle(.iconOnly)
                    .padding(6)
                    .glassBackgroundEffect(in: Capsule())
                    .offset(y: 30)
                }
                .padding(.bottom, 36)
        } else if let asset, let image = visionFigureImage(for: asset), let url = asset.linkURL {
            let video = YouTubeVideo(url: url)
            // A video file at a web address — a Dropbox link (4 Dec 2026).
            let file = video == nil ? DirectVideo.url(from: url) : nil
            // A figure made from a view (ORIGAMI-FIGURE-LINKS-SPEC): the
            // pinch opens its link, untouched, outside the app —
            // Interatlas when it holds the link, Safari's page otherwise.
            // The figure window stays the double pinch; the long press
            // offers Show Image and Show Reference.
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 440)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .bottomTrailing) {
                    Text(video.map { "\u{25B6} Play \($0.siteName)" } ?? (file != nil ? "\u{25B6} Play Video" : asset.linkActionTitle))
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .glassBackgroundEffect(in: Capsule())
                        .padding(10)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 6))
                .hoverEffect()
                .onTapGesture(count: 2) { showImage(asset) }
                .onTapGesture {
                    if showsActions {
                        showsActions = false
                    } else if let file {
                        // Apple's player in a window of its own: a spatial
                        // video in stereo, for every reader (4 Dec 2026).
                        openWindow(id: "media", value: file)
                    } else if let video, video.isVimeo, inRoom {
                        // In the room a reading is a flat panel, and a video
                        // played in it shows one eye: Vimeo opens in a window
                        // of its own, where Apple's player shows a spatial
                        // video in stereo (4 Dec 2026, Frode: "stereo video from
                        // vimeo does not look spatial-3d").
                        openWindow(id: "youtube", value: video)
                    } else if video != nil {
                        playing = true
                    } else {
                        openURL(url)
                    }
                }
                .onLongPressGesture { showsActions = true }
                .overlay(alignment: .top) {
                    if showsActions { linkActions(asset, url: url, video: video) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(alt.isEmpty ? (asset.alt ?? "Figure") : alt)
                .accessibilityHint(asset.linkAccessibilityHint)
                .accessibilityAddTraits([.isLink, .isImage])
                .accessibilityAction { openURL(url) }
                .accessibilityAction(named: "Show Image") { showImage(asset) }
                .help(asset.linkAccessibilityHint)
        } else if let asset, let image = visionFigureImage(for: asset) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                // Wide as the column allows, and never so tall that a
                // figure pushes the words it belongs to off the page.
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 440)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel(alt.isEmpty ? "Figure" : alt)
                .onTapGesture(count: 2) { showImage(asset) }
                .help("Double-tap for this figure in a window of its own")
        } else {
            // Said plainly, so a figure that cannot be drawn is a
            // question one can answer — an SVG, say, which UIImage
            // does not read — rather than a silence.
            VStack(alignment: .leading, spacing: 4) {
                Label(alt.isEmpty ? "Figure" : alt, systemImage: "photo")
                    .font(.callout)
                Text(asset == nil
                     ? "The document does not carry this image."
                     : "\(asset?.filename ?? "") · \(asset?.mediaType ?? "") could not be drawn.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func showImage(_ asset: LiquidDoc.Asset) {
        guard !docID.isEmpty else { return }
        // In the room: the picture's card beside the page, the same as
        // Pictures raises (1 Dec 2026, Frode: the same affordances).
        if inRoom, let model {
            model.pictureCardRequest = VisionFigureTarget(docID: docID, assetID: asset.id)
            return
        }
        openWindow(id: "figure",
                   value: VisionFigureTarget(docID: docID, assetID: asset.id))
    }

    /// A linked figure's long-press actions, as a small glass bar.
    private func linkActions(_ asset: LiquidDoc.Asset, url: URL, video: YouTubeVideo? = nil) -> some View {
        HStack(spacing: 8) {
            if let video {
                Button("Play Here") {
                    showsActions = false
                    playing = true
                }
                Button("Play in a Window") {
                    showsActions = false
                    openWindow(id: "youtube", value: video)
                }
                Button("Open in Safari") {
                    showsActions = false
                    if let page = video.watchURL { UIApplication.shared.open(page) }
                }
            } else {
                Button(asset.linkActionTitle) {
                    showsActions = false
                    openURL(url)
                }
            }
            if !docID.isEmpty {
                Button("Show Image") {
                    showsActions = false
                    showImage(asset)
                }
            }
            if let onShowReference {
                Button("Show Reference") {
                    showsActions = false
                    onShowReference()
                }
            }
            Button {
                showsActions = false
            } label: {
                Image(systemName: "xmark")
            }
            .buttonBorderShape(.circle)
            .accessibilityLabel("Close")
        }
        .padding(8)
        .glassBackgroundEffect(in: Capsule())
        .padding(.top, 12)
    }
}

/// A live table in a visionOS reading — the Mac's `OrigamiTableView`,
/// brought across whole: a clean grid with its header ruled off, never
/// the pipe-text stand-in. Where the document's cells carry formulas
/// the numbers are live: an input the maths reads can be typed over and
/// everything computed from it follows, and Reset puts the document's
/// own numbers back. The arithmetic is the shared `LATable`, so it is
/// the same arithmetic the Mac and Author do.
struct VisionTableView: View {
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

    /// The grid with the overrides applied and the formulas recomputed.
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
                                cellView(cell,
                                         original: row < table.cells.count
                                             && col < table.cells[row].count
                                             ? table.cells[row][col] : nil,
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
                .buttonStyle(.borderless)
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
            // A computed cell whispers what it is: a dotted line under
            // the number, the formula on the pointer.
            Text(cell.value)
                .font(cellFont(row: row))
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

    /// Typing over an input keeps the what-if beside the document's own
    /// number; typing the original back lets the what-if go.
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

/// A spatial figure in a visionOS reading — a 3D model an Origami EPUB
/// carries, read as `ORIGAMI-3D-MODEL-READ-SPEC.md` (23 September 2026)
/// says to read it:
///
/// - the **poster is the resting state** (§6.1). The writer opened the
///   model in its own window, turned it to the side worth showing and
///   pressed a camera button: that angle is a choice, not a thumbnail.
///   So nothing auto-renders and nothing auto-spins in its place (§6.2);
///   the poster is drawn on the page's own colour with its alpha intact
///   — no white plate behind it, no frame around it, and no assumption
///   that it is square (§6.5);
/// - **activation is deliberate** (§6.3): the reader pinches the poster
///   and pulls, and the model leaves the page into the room — a
///   double-tap does the same where a scroll view claims the drag;
/// - `data-model-up` is **trusted as stated** rather than defaulted
///   (§4.1) — a model that arrives on its side is this whole area's
///   commonest bug — so a stated `Z` is turned upright here;
/// - the file is offered for extraction **byte for byte**, under the
///   writer's own name rather than the package's (§10), and
///   `data-model-source` stands as a link to the full-resolution
///   original wherever the package names one;
/// - where the bytes are a format Apple's frameworks do not read — glTF
///   is the real case — the poster stands and says so, which is the
///   spec's instruction and better than an empty stage (§11.5).
///
/// Real-world size belongs in the room, not on the page: a page has no
/// metres. `data-model-extent` is honoured literally where the model
/// stands in space — see `SpatialModels.open` — and the facts the
/// document states travel with it on `VisionModelFactsPanel`, which is
/// where this figure's buttons used to be.
struct VisionSpatialFigureView: View {
    let figure: LiquidDoc.SpatialFigure
    let doc: LiquidDoc
    /// The paragraph the marker stands in, so the volume can find it.
    let paragraphID: String

    @Environment(VisionModel.self) private var model
    /// Whether this gesture has already pulled the model out, so one
    /// long pull stands one model rather than a dozen.
    @State private var pulled = false
    /// How far the poster has been drawn toward the reader, so the
    /// picture leans as it is pulled and springs back if let go early.
    @State private var lift: CGFloat = 0

    /// The poster's box.
    private static let stageHeight: CGFloat = 440

    private var poster: LiquidDoc.Asset? {
        figure.posterID.flatMap { id in doc.assets.first { $0.id == id } }
    }

    /// The model file inside the unpacked book, when it is really there.
    private var modelURL: URL? {
        let url = doc.fileURL.appendingPathComponent(figure.path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Whether this figure can leave the page at all.
    private var canPull: Bool {
        // A .glb too (3 Dec 2026): the headset makes it a USDZ to stand.
        modelURL != nil && ShowableModel.canShow(figure)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            posterImage
            if !figure.alt.isEmpty {
                // The figure's own words — its <figcaption>, which the
                // importer carried onto the marker. Where the writer
                // wrote none, nothing stands here (§9).
                Text(figure.alt)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            // Only where the figure cannot be pulled does the page say
            // anything at all: a format Apple's frameworks do not read,
            // or bytes missing from the package. Otherwise the picture
            // speaks for itself and the facts travel with the model.
            if !canPull {
                Label(modelURL == nil
                      ? "The model file is not in the unpacked book."
                      : "\(figure.mediaType) cannot be shown in space — the poster stands.",
                      systemImage: "cube.transparent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // A .glb's USDZ made while the page is read, so a pull meets it ready.
        .task(id: figure.path) { ShowableModel.prepare(figure, in: doc) }
    }

    /// The poster exactly as the package carries it — and the way the
    /// model leaves the page: pinch it and pull. The picture leans
    /// toward the hand as it comes, and past a real pull the model
    /// stands in the room with its facts beside it; a pull that barely
    /// moved is a look at the picture, and springs back.
    ///
    /// No buttons stand under the figure any more. They were there —
    /// View in 3D, Open in a Volume, Extract, a byte count — and they
    /// made a page of reading look like a control panel. Everything
    /// they did now lives on the panel that appears beside the model in
    /// space, where it is about the model rather than about the page.
    @ViewBuilder private var posterImage: some View {
        if let poster, let image = visionFigureImage(for: poster) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .frame(maxHeight: Self.stageHeight)
                // The description, never the file name (§9).
                .accessibilityLabel(figure.alt.isEmpty ? "3D model" : figure.alt)
                // The picture goes grey while its object is out of the
                // page: the writer's framing is still there to be read,
                // and the page says plainly that this one is standing
                // in the room rather than on the paper.
                .grayscale(isStanding ? 1 : 0)
                .animation(.easeInOut(duration: 0.35), value: isStanding)
                .offset(z: lift)
                .animation(.spring(duration: 0.3), value: lift)
                // Where this picture is on the page, in the page's own
                // points. The room reads it at the moment of a pull, so
                // the object comes out of THIS picture rather than a
                // fixed spot near the top of the page.
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(FigureGeometry.pageSpace))
                } action: { frame in
                    model.figureGeometry.note(figure: paragraphID, frame: frame)
                }
                .gesture(pullGesture)
                // Pinch, hold a moment, and pull — never taken by the page.
                .highPriorityGesture(holdThenPull)
                // The page scrolls, and a scroll view is entitled to
                // claim a drag; a tap is the same act by another route,
                // so the model is never unreachable. Neither is a
                // button: the figure is the affordance. While the
                // object is out, that same tap is how it comes home.
                .onTapGesture(count: 2) { isStanding ? sendBack() : pull() }
                .help(canPull
                      ? (isStanding
                         ? "Touch to bring the model back into the page"
                         : "Pinch, hold a moment, and pull the model into the room (or double-tap)")
                      : "This model cannot be shown in space")
                .accessibilityAction(named: isStanding
                                     ? "Bring the model back into the page"
                                     : "Stand the model in the room") {
                    isStanding ? sendBack() : pull()
                }
        } else {
            // No poster: the carrier was an <a>. What stands is an
            // actionable figure naming the file — never an empty box
            // — and the name here is a visible label, which is a
            // different thing from claiming it as alt text (§9).
            Button {
                pull()
            } label: {
                Label(figure.filename ?? (figure.path as NSString).lastPathComponent,
                      systemImage: "cube")
                    .font(.callout)
            }
            .buttonStyle(.bordered)
            .help("Stand this model in the room")
        }
    }

    /// Whether this figure's object is standing in the room right now.
    private var isStanding: Bool {
        model.standingModels.contains(paragraphID)
    }

    /// The pull: a pinch that travels, **in three dimensions**. The
    /// hand's own motion through the room is what carries the object, so
    /// depth is real depth — how far you have actually drawn your hand
    /// toward yourself — rather than screen distance reinterpreted as
    /// depth, which is what it was before and never felt like drawing
    /// anything out.
    ///
    /// Past the threshold the object comes through the paper and follows
    /// the hand for the rest of the gesture, staying where it is let go.
    /// The picture leans as the hand goes and settles back when the hand
    /// lets go: the picture is the writer's chosen view and stays on the
    /// page, as the spec asks.
    /// The travel is the hand's across the page, in the page's own
    /// points; the room turns it into metres by the page's **measured**
    /// size, never an assumed points-per-metre.
    ///
    /// (A drag with real depth wants `DragGesture(coordinateSpace3D:)`,
    /// whose space comes from a `GeometryReader3D` — which takes all the
    /// space offered it and would have to be sized around the picture.
    /// That is a layout change to the reading, and worth making only
    /// once this is confirmed working. Until then depth comes from how
    /// far the hand has drawn across the page, which is what a hand
    /// pulling something off a page mostly does.)
    private var pullGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard canPull, !isStanding else { return }
                let travel = max(abs(value.translation.width),
                                 abs(value.translation.height))
                lift = min(travel / 3, 40)
                guard pulled || travel > Self.pullThreshold else { return }
                pulled = true
                pull(travel: value.translation)
            }
            .onEnded { value in
                pulled = false
                withAnimation(.spring(duration: 0.4)) { lift = 0 }
                // The hand has let go. The room keeps the object where
                // it was left — or, if the pull never cleared the paper,
                // puts it back into the picture.
                model.modelPull = VisionModel.ModelPull(
                    docID: doc.id, paragraphID: paragraphID,
                    travel: value.translation, released: true)
            }
    }

    /// The pull that means it: less is a glance at the picture.
    private static let pullThreshold: CGFloat = 40

    /// Pinch and hold, then pull (4 Dec 2026, Frode: "it needs to be possible
    /// to drag out a 3d model, not only double pinch"): the page's scroll
    /// view is entitled to a drag, and took it, so a pull on the picture
    /// went to the page. A moment's hold first says this is not a scroll —
    /// the hold-then-drag outranks the scroll (`highPriorityGesture`), while
    /// a quick drag still scrolls the page as ever. Past a short travel the
    /// object follows the hand, as the plain pull does.
    private var holdThenPull: some Gesture {
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard canPull, !isStanding, case .second(true, let drag?) = value else { return }
                let travel = max(abs(drag.translation.width), abs(drag.translation.height))
                lift = min(max(travel / 3, 8), 40)
                guard pulled || travel > Self.pullThreshold / 2 else { return }
                pulled = true
                pull(travel: drag.translation)
            }
            .onEnded { value in
                withAnimation(.spring(duration: 0.4)) { lift = 0 }
                guard case .second(true, let drag?) = value, pulled else { pulled = false; return }
                pulled = false
                model.modelPull = VisionModel.ModelPull(
                    docID: doc.id, paragraphID: paragraphID,
                    travel: drag.translation, released: true)
            }
    }

    /// Asks the room for the object, and keeps asking as the hand moves.
    /// The page keeps its picture — greyed while the object is out.
    private func pull(travel: CGSize = .zero) {
        guard canPull else { return }
        model.modelPull = VisionModel.ModelPull(docID: doc.id,
                                                paragraphID: paragraphID,
                                                travel: travel)
    }

    /// Sends the object back the way it came: through the picture, which
    /// takes its colour again as the object arrives.
    private func sendBack() {
        model.modelReturn = paragraphID
    }

}

/// The panel that appears beside a model standing in the room: what the
/// document states about it, and the two things a reader may want of it
/// — the file itself, or the full-resolution original. This is where
/// the figure's buttons went, and they read better here: beside the
/// object they act on rather than under a picture in a page of prose.
struct VisionModelFactsPanel: View {
    let figure: LiquidDoc.SpatialFigure
    let modelURL: URL
    let onClose: () -> Void
    /// Turning the model by hand (4 Dec 2026, Frode: better than the
    /// default, "where it is too easy to just spin in the wrong axis"):
    /// steps round its upright, upright again, and whether a hand may tip
    /// it as well. Nil hides the row.
    var turning: ModelTurning? = nil

    @State private var extractURL: URL?
    @State private var freeTurn = false

    /// What the panel's turn row asks of the model in the room.
    struct ModelTurning {
        let turn: (Float) -> Void
        let upright: () -> Void
        let setFree: (Bool) -> Void
        /// A step larger or smaller; nil, back to the size it came out at.
        var scale: (Float?) -> Void = { _ in }
        /// Rest it on a table, or stand it against a wall; false when the
        /// headset knows none.
        var onTable: () -> Bool = { false }
        var onWall: () -> Bool = { false }
        /// Closes this panel, the model left where it stands.
        var hide: (() -> Void)? = nil
    }
    /// Said when the headset knew no table or wall to rest it on.
    @State private var placeNote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(figure.alt.isEmpty ? "3D model" : figure.alt)
                    .font(.headline)
                    .lineLimit(3)
                Spacer(minLength: 12)
                // Put Back (4 Dec 2026, Frode): the model home into its page.
                Button("Put Back", systemImage: "arrow.uturn.backward") { onClose() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Send the model back into the page")
                // Close (4 Dec 2026, Frode: "needs a close button"): the
                // panel away, the model left standing in the room.
                if let hide = turning?.hide {
                    Button { hide() } label: { Image(systemName: "xmark") }
                        .buttonBorderShape(.circle)
                        .controlSize(.small)
                        .help("Close this panel — the model stays where it is")
                        .accessibilityLabel("Close")
                }
            }
            Text("Double-tap the model to hide this")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            if let turning {
                // Turned round its upright by a hand's twist, or a step at a
                // time here; Upright stands it straight and facing the
                // reader; Turn Freely lets a hand tip it too.
                HStack(spacing: 8) {
                    Button { turning.turn(45) } label: { Image(systemName: "arrow.counterclockwise") }
                        .help("Turn it 45° to the left")
                    Button { turning.turn(-45) } label: { Image(systemName: "arrow.clockwise") }
                        .help("Turn it 45° to the right")
                    Button("Upright") {
                        freeTurn = false
                        turning.setFree(false)
                        turning.upright()
                    }
                    .help("Stand it straight, facing you")
                    Toggle("Turn Freely", isOn: $freeTurn)
                        .toggleStyle(.button)
                        .help(freeTurn ? "A hand turns it every way" : "A hand turns it round its upright only")
                        .onChange(of: freeTurn) { _, free in turning.setFree(free) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .font(.caption)
                // Its size, and where it rests (4 Dec 2026, Frode).
                HStack(spacing: 8) {
                    Button { turning.scale(1 / 1.25) } label: { Image(systemName: "minus.magnifyingglass") }
                        .help("Smaller")
                    Button { turning.scale(1.25) } label: { Image(systemName: "plus.magnifyingglass") }
                        .help("Larger")
                    Button("1:1") { turning.scale(nil) }
                        .help("The size it came out of the page at")
                    Button("On Table", systemImage: "table.furniture") {
                        placeNote = turning.onTable() ? nil : "No table found — look at one for a moment, then try again."
                    }
                    .help("Stand it on the table under it, or the one in front of you")
                    Button("On Wall", systemImage: "square.split.bottomrightquarter") {
                        placeNote = turning.onWall() ? nil : "No wall found — look at one for a moment, then try again."
                    }
                    .help("Stand it against the nearest wall")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .font(.caption)
                if let placeNote {
                    Text(placeNote).font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            // The file name stands as a label, which is a different
            // thing from claiming it as the figure's description (§9).
            fact("File", figure.filename
                 ?? (figure.path as NSString).lastPathComponent)
            if let bytes = figure.bytes {
                fact("Size", Int64(bytes).formatted(.byteCount(style: .file)))
            }
            if figure.statesRealWorldSize, let extent = figure.extent {
                fact("Real size", extent.map { String(format: "%g", $0 * 100) }
                        .joined(separator: " × ") + " cm")
            } else {
                // Author does not know it and will not invent one, so
                // neither does this (§4.2).
                fact("Real size", "not stated")
            }
            fact("Up axis", figure.upAxis)
            if let reduced = figure.reduced {
                // A reduced model in a paper is like a downsampled
                // photograph: expected, and something the record states
                // rather than hides.
                fact("Reduced", reduced)
                if let was = figure.sourceBytes {
                    fact("Was", Int64(was).formatted(.byteCount(style: .file)))
                }
            }
            HStack(spacing: 10) {
                if let extractURL {
                    ShareLink(item: extractURL) {
                        Label("Extract", systemImage: "square.and.arrow.up")
                    }
                    .help("The model file unchanged, under its own name")
                }
                if let source = figure.source, let url = URL(string: source) {
                    Link(destination: url) {
                        Label("Original", systemImage: "arrow.up.right")
                    }
                    .help("Where the full-resolution original lives")
                }
            }
            .font(.caption)
            .controlSize(.small)
            .padding(.top, 2)
        }
        .frame(width: 380, alignment: .leading)
        .padding(16)
        .glassBackgroundEffect()
        .task(id: figure.path) {
            extractURL = OrigamiReading.extractURL(for: figure, modelURL: modelURL)
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 62, alignment: .leading)
            Text(value)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}

/// A figure in a window of its own: the image as large as the window is
/// made, its caption beneath, and the paper it came from named — so a
/// figure stood on a wall an hour later still says what it belongs to.
/// Resize the window and the figure takes the room; the reading it was
/// lifted from keeps its place.
struct VisionFigureWindow: View {
    @Environment(VisionModel.self) private var model
    let target: VisionFigureTarget

    private var doc: LiquidDoc? { model.document(target.docID) }
    private var asset: LiquidDoc.Asset? {
        doc?.assets.first { $0.id == target.assetID }
    }

    var body: some View {
        VStack(spacing: 12) {
            if let asset, let image = visionFigureImage(for: asset) {
                // The window opens to the picture's own shape (16 Nov 2026,
                // Frode): its ideal size is the image fitted within 1400 ×
                // 1000 points, never under 360 wide, so no band stands either
                // side or above and below it.
                let fitted = Self.fittedSize(of: image.size)
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(idealWidth: fitted.width, maxWidth: .infinity,
                           idealHeight: fitted.height, maxHeight: .infinity)
                    .accessibilityLabel(asset.alt ?? "Figure")
                if let caption = asset.alt, !caption.isEmpty {
                    Text(caption)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 720)
                }
                if let doc {
                    Text(doc.title)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            } else {
                // The window opened and the figure was not there —
                // said, as everywhere else, rather than shown blank.
                ContentUnavailableView {
                    Label("Figure Not Available", systemImage: "photo")
                } description: {
                    Text(doc == nil
                         ? "The document this figure belongs to is no longer open."
                         : "This copy of the document does not carry the figure.")
                }
            }
        }
        .padding(20)
    }

    /// An image's size fitted within the window's bounds, its shape kept.
    static func fittedSize(of size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: 860, height: 660) }
        let scale = min(1400 / size.width, 1000 / size.height)
        var fitted = CGSize(width: size.width * scale, height: size.height * scale)
        if fitted.width < 360 {
            fitted = CGSize(width: 360, height: 360 * size.height / size.width)
        }
        return fitted
    }
}

/// Origami Text for visionOS — the same app (one bundle id, one App Store
/// listing), the same library. The session is not a document but the
/// community folder on iCloud, so everything published from the Mac is
/// instantly present here; nothing is exported, nothing goes stale.
@main
struct OrigamiVisionApp: App {
    @State private var model = VisionModel()

    init() {
        // Your name follows your Apple ID to your other devices.
        ReaderNameSync.start()
    }

    // SwiftUI.Scene spelled out: RealityKit (the arm menus) brings its
    // own Scene type into the file.
    var body: some SwiftUI.Scene {
        // The opening panel: Articles and Journals, nothing else — tap a
        // journal and its articles fill the space. The original documents
        // panel and Settings ride the arm menus.
        WindowGroup(id: "library") {
            VisionOpeningView()
                .environment(model)
        }
        // A third taller (9 Dec 2026, Frode): more of the shelf at a glance.
        .defaultSize(width: 560, height: 960)
        .defaultWindowPlacement { _, _ in
            // Panels open IN FRONT of the reader, within reach — never
            // where the closed window last stood, possibly behind them
            // in the hallway.
            WindowPlacement(.utilityPanel)
        }
        // Never reopened where it stood last time (8 Dec 2026, Frode: too
        // many cases of not finding the main panel) — that may be another
        // room, or behind the reader. It opens in front, and the reader
        // places it (VisionOpeningView's placement cover).
        .restorationBehavior(.disabled)

        // The original documents panel — the letters timeline with the
        // volumes toolbar — opened from the right arm's Documents chip.
        WindowGroup(id: "documents") {
            VisionLibraryView()
                .environment(model)
        }
        .defaultSize(width: 560, height: 720)
        .defaultWindowPlacement { _, _ in
            // Panels open IN FRONT of the reader, within reach — never
            // where the closed window last stood, possibly behind them
            // in the hallway.
            WindowPlacement(.utilityPanel)
        }

        // Lineage — the shelf's citation web: every book and every
        // work their references name, years as columns, citations as
        // arcs. Opened from the shelf panel's web button.
        // Lineage in 3D (3 Dec 2026, Frode: "in 3D, not flat anymore"): the
        // same web stood in a volume — what the shelf's Lineage button opens;
        // the flat window is its Flat View.
        WindowGroup(id: "lineage3d") {
            VisionLineageVolume()
                .environment(model)
        }
        .windowStyle(.volumetric)
        // Twice its first size, with the web (4 Dec 2026).
        .defaultSize(width: 3.4, height: 2.0, depth: 1.2, in: .meters)

        // The Information City (14 Dec 2026, Frode): the whole library as
        // a city, a book a building — opened from the shelf's city button,
        // beside Lineage. A model railway on the table.
        WindowGroup(id: "informationCity") {
            VisionInformationCity()
                .environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 1.6, height: 0.9, depth: 1.6, in: .meters)

        WindowGroup(id: "lineage") {
            VisionLineageWindow()
                .environment(model)
        }
        .defaultSize(width: 1280, height: 820)
        .defaultWindowPlacement { _, _ in
            // Panels open IN FRONT of the reader, within reach — never
            // where the closed window last stood, possibly behind them
            // in the hallway.
            WindowPlacement(.utilityPanel)
        }

        // Settings, opened from the right arm's Settings chip. Its
        // Graph Data tab carries the graphs' Ask-for-Data dialog,
        // which used to be its own window off the arm chips.
        WindowGroup(id: "settings") {
            VisionSettingsView()
                .environment(model)
        }
        .defaultSize(width: 480, height: 560)
        .defaultWindowPlacement { _, _ in
            // Panels open IN FRONT of the reader, within reach — never
            // where the closed window last stood, possibly behind them
            // in the hallway.
            WindowPlacement(.utilityPanel)
        }

        // The graph's data dialog alone, opened from the Edit chip on
        // the graph's own key — preset to that graph's side. Settings'
        // Graph Data tab holds the same dialog for when no graph (and
        // so no key) stands in the room yet.
        WindowGroup(id: "graphdata") {
            VisionDataView()
                .environment(model)
        }
        .defaultSize(width: 480, height: 560)
        .defaultWindowPlacement { _, _ in
            // Panels open IN FRONT of the reader, within reach — never
            // where the closed window last stood, possibly behind them
            // in the hallway.
            WindowPlacement(.utilityPanel)
        }

        // A bound volume's bar, Author's Map Toolbar in kind: one
        // window, standing low in front of the reader while a volume's
        // articles fill the room — Select All and Layout. Single
        // instance, so reopening brings the same bar forward.
        // The colour key, from the room's bar.
        Window("Colours", id: "tag-legend") {
            VisionTagLegendView()
                .environment(model)
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, _ in
            WindowPlacement(.utilityPanel)
        }

        // New Concept, from the room's bar.
        // A dust connector's editor (9 Nov 2026).
        Window("Connection", id: "connector") {
            VisionConnectorView()
                .environment(model)
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, _ in
            WindowPlacement(.utilityPanel)
        }

        // A room frame's picture from Photos (16 Nov 2026).
        Window("Frame Picture", id: RoomFramePictureChooser.windowID) {
            RoomFramePictureChooser()
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, _ in
            WindowPlacement(.utilityPanel)
        }

        Window("New Concept", id: "new-concept") {
            VisionNewConceptView()
                .environment(model)
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, _ in
            WindowPlacement(.utilityPanel)
        }

        // Concepts ▸ Add Keyword… (19 Nov 2026, Frode: the field left the bar).
        Window("Add Keyword", id: "add-keyword") {
            VisionAddKeywordView()
                .environment(model)
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, _ in
            WindowPlacement(.utilityPanel)
        }

        Window("Volume", id: "volume-toolbar") {
            VisionVolumeToolbar()
                .modifier(ReopensRoom())
                // Whether the bar truly stands, for the arm's chit (5 Dec
                // 2026): its window can close or come back by the system's
                // own hand, not only by `toolbarHidden`.
                .onAppear { model.toolbarOnScreen = true }
                .onDisappear { model.toolbarOnScreen = false }
                .environment(model)
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, context in
            // Where the reader put the panel (8 Dec 2026, Frode: "put the
            // toolbar aligned with where the user chooses"): the toolbar
            // takes the Library's place when it stands; else before them.
            if let library = context.windows.first(where: { $0.id == "library" }) {
                return WindowPlacement(.replacing(library))
            }
            return WindowPlacement(.utilityPanel)
        }
        // Never where it stood last time — possibly another room.
        .restorationBehavior(.disabled)

        // The series assistant: what is like this article, across every
        // volume of the series, and questions answered from them.
        Window("Assistant", id: "volume-assistant") {
            VisionVolumeAssistant()
                .environment(model)
        }
        .defaultSize(width: 620, height: 700)
        .defaultWindowPlacement { _, _ in
            WindowPlacement(.utilityPanel)
        }

        // The one immersive space (mixed, so windows and volumes share
        // the room): the Map — Author's engine with EPUBs as nodes —
        // which hosts the arm menus itself, Author's way. (The arm-only
        // OrigamiSpaceView remains below, one line to swap back if the
        // Map misbehaves on device.)
        ImmersiveSpace(id: "arms") {
            RoomUnlessLineage {
                EPUBMapView()
            }
            .environment(model)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)

        // The Knowledge Space: a volume, Author-Map logic — an essentially
        // 2D arrangement whose cards the hand can pull and push in Z.
        WindowGroup(id: "space") {
            KnowledgeSpaceView()
                .environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 1.6, height: 1.1, depth: 0.7, in: .meters)

        // The Concept Space: library-wide concepts as draggable 3D cards —
        // connections on tap, full detail on double-tap, layout per room.
        WindowGroup(id: "concepts") {
            ConceptSpatialView()
                .environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 1.6, height: 1.1, depth: 0.7, in: .meters)

        // The authors of the library as cards in a volume — the circle,
        // spatialized, on the same Map mechanics as the Knowledge Space.
        WindowGroup(id: "authors") {
            AuthorsSpaceView()
                .environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 1.6, height: 1.1, depth: 0.7, in: .meters)

        // The Weave in a volume: knots on the wheel order, threads shading
        // between their authors' colors, every knot the hand's to move.
        WindowGroup(id: "weave") {
            VisionWeaveView()
                .environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 1.6, height: 1.1, depth: 0.7, in: .meters)

        // Bots: famous readers judging the library, their verdicts on the
        // document cards, the cards the hand's to move.
        WindowGroup(id: "bots") {
            VisionBotsView()
                .environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 1.6, height: 1.1, depth: 0.7, in: .meters)

        WindowGroup(id: "reader", for: String.self) { $docID in
            VisionReaderView(docID: docID ?? "")
                .environment(model)
        }
        .defaultSize(width: 660, height: 840)
        .defaultWindowPlacement { _, _ in
            // Panels open IN FRONT of the reader, within reach — never
            // where the closed window last stood, possibly behind them
            // in the hallway.
            WindowPlacement(.utilityPanel)
        }

        // A figure lifted out of its reading: double-tap the image and
        // it takes a window of its own, to be made as large as the
        // reader likes and stood anywhere in the room — the Mac's
        // double-click-for-a-window, here. The reading keeps its place
        // behind it, so a figure can be studied beside its argument
        // rather than instead of it.
        WindowGroup(id: "figure", for: VisionFigureTarget.self) { $target in
            if let target {
                VisionFigureWindow(target: target)
                    .environment(model)
            }
        }
        .defaultSize(width: 900, height: 700)
        // Opened at the size the figure asks for — the picture's own shape
        // (16 Nov 2026, Frode).
        .defaultWindowPlacement { content, _ in
            WindowPlacement(.utilityPanel, size: content.sizeThatFits(.unspecified))
        }

        // A YouTube video a document links to (16 Nov 2026), in a window
        // as large or small as the reader makes it.
        WindowGroup(id: "youtube", for: YouTubeVideo.self) { $video in
            Group {
                if let video { VisionYouTubeWindow(video: video) } else { ProgressView() }
            }
            // A YouTube link dragged out of a reading into the room (3 Dec
            // 2026, Frode): the window it makes is told the video this way.
            .onContinueUserActivity(YouTubeVideo.activityType) { activity in
                if let link = activity.userInfo?["url"] as? String, let url = URL(string: link) {
                    video = YouTubeVideo(url: url)
                }
            }
        }
        .handlesExternalEvents(matching: [YouTubeVideo.activityType])
        .defaultSize(width: 1280, height: 720)
        .defaultWindowPlacement { _, _ in
            WindowPlacement(.utilityPanel)
        }

        // A book's own sound or film (16 Nov 2026).
        WindowGroup(id: "media", for: URL.self) { $url in
            if let url { VisionMediaPlayer(url: url) }
        }
        .defaultSize(width: 960, height: 560)
        .defaultWindowPlacement { _, _ in
            WindowPlacement(.utilityPanel)
        }

        // A context panel torn off the reading: a window of its own, to
        // stand anywhere in the room.
        WindowGroup(id: "context", for: VisionContextTarget.self) { $target in
            if let target {
                VisionContextWindow(target: target)
                    .environment(model)
            }
        }
        .defaultSize(width: 440, height: 580)
        .defaultWindowPlacement { _, _ in
            WindowPlacement(.utilityPanel)
        }

        // The journal's articles live in the immersive space itself (see
        // JournalFieldSpace below) — the full room, not a volume.

        // zzStructure navigation in a volume: the bound Z dimension is
        // literal depth — posward recedes, negward approaches.
        WindowGroup(id: "zz") {
            VisionZZView()
                .environment(model)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 1.5, height: 1.0, depth: 0.7, in: .meters)
    }
}

/// visionOS session state: the same LibraryIndex the Mac uses, plus a
/// folder bookmark that survives relaunch. Rescans happen on demand and
/// when a scene returns to the foreground (no FSEvents here). The EPUB
/// shelf mirrors the Mac's: books found in the community folder are
/// unpacked once under Application Support/EPUBs, remembered as
/// EPUBRecords, and re-imported as structured documents into the index —
/// so the reader, the volumes, and the journals all see them.
/// Where each 3D figure's picture stands on its page, and how large the
/// page is — measured by the reading itself, because only the reading
/// knows where it has laid its pictures out.
///
/// Deliberately **not** observed. These are written during layout, and
/// observing a value written during layout invites a redraw that writes
/// it again; nothing draws from them either. They are read at one
/// moment only: when a figure is pulled and the room needs to know
/// which point of the page it is coming out of.
@MainActor
final class FigureGeometry {
    /// Picture frames by paragraph id, in the reading's own points,
    /// measured against the page's named coordinate space.
    private var frames: [String: CGRect] = [:]
    /// Page sizes by document id, in the same points.
    private var pages: [String: CGSize] = [:]

    /// The space the reading measures in — the whole page, so a
    /// picture's frame means the same thing in every reading view.
    static let pageSpace = "origamiReadingPage"

    func note(figure paragraphID: String, frame: CGRect) {
        frames[paragraphID] = frame
    }

    func note(page docID: String, size: CGSize) {
        pages[docID] = size
    }

    func frame(ofFigure paragraphID: String) -> CGRect? { frames[paragraphID] }
    func size(ofPage docID: String) -> CGSize? { pages[docID] }

    /// A picture's centre in the page's own space — x across, y up, z on
    /// the paper — given how many metres the page measures across.
    ///
    /// This is what lets a model come out of its *own* picture rather
    /// than a fixed spot near the top of the page, and it works in every
    /// reading view because it is measured rather than assumed: a
    /// picture in Horizontal's third column reports the third column.
    func figureCentreOnPage(figure paragraphID: String, page docID: String,
                            pageMetres: Float) -> SIMD3<Float>? {
        guard let frame = frames[paragraphID], let size = pages[docID] else {
            return nil
        }
        return Self.centreOnPage(figure: frame, page: size, pageMetres: pageMetres)
    }

    /// The rule itself, with no state: a picture's frame and its page's
    /// size, both in points, and the page's real width in metres.
    nonisolated static func centreOnPage(figure frame: CGRect, page size: CGSize,
                                         pageMetres: Float) -> SIMD3<Float>? {
        guard size.width > 1, pageMetres > 0 else { return nil }
        let metresPerPoint = pageMetres / Float(size.width)
        return SIMD3<Float>(
            Float(frame.midX - size.width / 2) * metresPerPoint,
            // Points run down the page and the room's y runs up it.
            Float(size.height / 2 - frame.midY) * metresPerPoint,
            0)
    }
}

/// Where each citing passage stands on its page while Transpoint is up,
/// in the page's own points — written during layout and scroll, read
/// each frame by the lines. Not observed, for the reason FigureGeometry
/// is not.
@MainActor
final class TranspointGeometry {
    private var frames: [String: CGRect] = [:]

    func note(document docID: String, paragraph id: String, frame: CGRect) {
        frames[docID + "|" + id] = frame
    }
    func frame(document docID: String, paragraph id: String) -> CGRect? {
        frames[docID + "|" + id]
    }
    func clear() { frames = [:] }
}

/// Where a lit endnote and its mark stand (16 Nov 2026, Frode): the note's
/// card in its strip, the strip's size, and the paragraph holding the mark
/// on its page — in points, written during layout, read each frame by the
/// line that joins them. Not observed, as FigureGeometry is not.
@MainActor
final class EndnoteLinkGeometry {
    var cards: [String: CGRect] = [:]
    var strips: [String: CGSize] = [:]
    var marks: [String: CGRect] = [:]
}

@MainActor @Observable
final class VisionModel {
    let index = LibraryIndex()
    @ObservationIgnored let endnoteGeometry = EndnoteLinkGeometry()
    let bots = VisionBotStore()
    private static let bookmarkKey = "communityFolderBookmark"
    /// The folder's path in the clear, so a folder that cannot be
    /// reopened can still be named to the reader.
    private static let folderPathKey = "communityFolderPath"

    /// What became of the remembered community folder. A bookmark that
    /// no longer opens — the app reinstalled, iCloud Drive
    /// re-provisioned, the folder moved — is the one cause of an empty
    /// room the reader cannot see from the empty room itself, so it is
    /// carried here and said plainly.
    enum FolderStatus: Equatable {
        case never
        case open
        case unreachable(path: String)
    }
    private(set) var folderStatus: FolderStatus = .never

    init() {
        Self.refreshBookIdentities(epubRecords)
        restoreFolder()
        rebuildEPUBIndex()
    }

    func openFolder(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else {
            folderStatus = .unreachable(path: url.path(percentEncoded: false))
            return
        }
        if let bookmark = try? url.bookmarkData() {
            UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
        }
        UserDefaults.standard.set(url.path(percentEncoded: false),
                                  forKey: Self.folderPathKey)
        folderStatus = .open
        index.setFolder(url)
        loadAnalyses(from: url)
        scanFolderForEPUBs()
    }

    private func restoreFolder() {
        let remembered = UserDefaults.standard.string(forKey: Self.folderPathKey) ?? ""
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else {
            folderStatus = remembered.isEmpty ? .never : .unreachable(path: remembered)
            return
        }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data,
                                 bookmarkDataIsStale: &stale) else {
            folderStatus = .unreachable(path: remembered)
            return
        }
        guard url.startAccessingSecurityScopedResource() else {
            folderStatus = .unreachable(
                path: remembered.isEmpty ? url.path(percentEncoded: false) : remembered)
            return
        }
        // A bookmark goes stale across app updates and iCloud
        // re-provisioning. Refreshed here, while the folder is open, the
        // next launch still finds it — the old code resolved a stale
        // bookmark and let it rot until it failed outright, taking the
        // whole documents timeline with it and saying nothing.
        if stale, let fresh = try? url.bookmarkData() {
            UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey)
        }
        UserDefaults.standard.set(url.path(percentEncoded: false),
                                  forKey: Self.folderPathKey)
        folderStatus = .open
        index.setFolder(url)
        loadAnalyses(from: url)
        scanFolderForEPUBs()
    }

    /// What the shelf knows about itself in one line: enough to tell a
    /// room that is genuinely empty from a folder that never opened.
    var shelfDiagnostic: String {
        var parts: [String] = []
        switch folderStatus {
        case .never:
            parts.append("No community folder chosen")
        case .open:
            parts.append("Community folder open")
        case .unreachable(let path):
            parts.append("Community folder could not be reopened"
                         + (path.isEmpty ? "" : " — \(path)"))
        }
        parts.append("\(epubRecords.count) on the shelf")
        parts.append("\(index.timeline.count) indexed")
        if index.isScanning { parts.append("scanning…") }
        return parts.joined(separator: " · ")
    }

    private func loadAnalyses(from folder: URL) {
        // The folder lives in iCloud: the read may wait on a download,
        // so it runs off the main actor and applies back here.
        Task.detached(priority: .userInitiated) {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            let file = VisionAnalysesFile.read(from: folder)
            let topics = file.analyses.values
                .reduce(into: [String: [String]]()) { result, pub in
                    result.merge(pub.paperTopics) { existing, _ in existing }
                }
            await MainActor.run { self.allPaperTopics = topics }
        }
    }

    private struct VisionAnalysesFile: Codable {
        var analyses: [String: VisionPubAnalysis] = [:]
        static let filename = "_publication-analyses.json"

        struct VisionPubAnalysis: Codable {
            var paperTopics: [String: [String]] = [:]
        }

        nonisolated static func read(from folder: URL) -> VisionAnalysesFile {
            let url = folder.appendingPathComponent(filename)
            guard let data = try? Data(contentsOf: url),
                  let file = try? JSONDecoder().decode(VisionAnalysesFile.self, from: data)
            else { return VisionAnalysesFile() }
            return file
        }
    }

    // MARK: - The EPUB shelf

    /// The remembered books, newest first — the Mac's manifest, kept here
    /// in this device's own defaults.
    private(set) var epubRecords: [EPUBRecord] = VisionModel.loadEPUBRecords() {
        didSet { Self.refreshBookIdentities(epubRecords) }
    }

    /// Keeps the annotation store's table of book names in step with the
    /// shelf, as the Mac does, so sidecars saved on the headset name their
    /// books the shared way too.
    private nonisolated static func refreshBookIdentities(_ records: [EPUBRecord]) {
        BookIdentities.update(records) { epubsRoot.appendingPathComponent($0.folder + ".epub") }
    }

    /// The floated passages: quotes lifted out of readings with Float.
    /// Each is a W3C highlighting annotation carrying `origami:float`
    /// in its book's sidecar — it travels with the EPUB and syncs like
    /// every annotation. This mirror is rebuilt from the open venue's
    /// sidecars; positions are map-space (the carried shift removed).
    struct FloatingText: Identifiable, Equatable {
        let id: String          // the annotation's own id
        var text: String
        var docID: String
        var position: SIMD3<Float>?
    }
    var floatingTexts: [FloatingText] = []

    /// Rereads the floats from the given books' sidecars — the Map
    /// calls this as it rebuilds a venue, so a float made on another
    /// device arrives with the sync beat.
    func adoptFloats(for records: [EPUBRecord]) {
        var floats: [FloatingText] = []
        // A volume's articles share its sidecar: read it once.
        var read: Set<String> = []
        for record in records {
            guard read.insert(Self.annotationAddress(record.id)).inserted else { continue }
            for annotation in annotations(forAddress: record.id) {
                guard let place = annotation.float else { continue }
                let exact = annotation.target.selectors.compactMap { selector -> String? in
                    if case .quote(let exact, _, _) = selector { return exact }
                    return nil
                }.first
                guard let exact, !exact.isEmpty else { continue }
                // A kept context card shows its findings; lifted words
                // show themselves.
                let note = annotation.body?.value ?? ""
                floats.append(FloatingText(
                    id: annotation.id, text: note.isEmpty ? exact : note, docID: record.id,
                    position: SIMD3<Float>(Float(place.x), Float(place.y),
                                           Float(place.z))))
            }
        }
        if floats != floatingTexts { floatingTexts = floats }
    }

    /// Float: the selection becomes a highlighting annotation carrying
    /// its standing place — the room shows it free and billboarded,
    /// and the sidecar keeps it with the book.
    /// The passage lifted a moment ago, for the room to place.
    @ObservationIgnored var justLiftedFloatID: String?

    func floatText(on selection: ReaderSelection) {
        let annotation = addAnnotation(
            motivation: WebAnnotation.Motivation.highlighting, note: nil,
            float: WebAnnotation.FloatPosition(x: 0, y: 1.35, z: -0.9),
            on: selection)
        guard let annotation else { return }
        // Marked as just lifted: the room stands it beside its reading.
        justLiftedFloatID = annotation.id
        floatingTexts.append(FloatingText(
            id: annotation.id, text: selection.text, docID: selection.address,
            position: SIMD3<Float>(0, 1.35, -0.9)))
    }

    /// A dragged float keeps its new place — written into the
    /// annotation, where it travels.
    func setFloatPosition(_ position: SIMD3<Float>, id: String) {
        let bare = id.hasPrefix("float:") ? String(id.dropFirst("float:".count)) : id
        guard let float = floatingTexts.first(where: { $0.id == bare }) else { return }
        var all = AnnotationStore.load(for: Self.annotationAddress(float.docID), in: Self.annotationsRoot)
        guard let index = all.firstIndex(where: { $0.id == bare }) else { return }
        all[index].float = WebAnnotation.FloatPosition(
            x: Double(position.x), y: Double(position.y), z: Double(position.z))
        AnnotationStore.save(all, for: Self.annotationAddress(float.docID), in: Self.annotationsRoot)
        annotationsStamp += 1
        if let mirror = floatingTexts.firstIndex(where: { $0.id == bare }) {
            floatingTexts[mirror].position = position
        }
    }

    /// Delete: the float's annotation leaves the sidecar with it, for
    /// good — which is why the verb is not a putting-away. The sidecar is
    /// the book's: a volume's articles share their volume's (2 Nov 2026 —
    /// read by the article's own id, the passage was never found, so it
    /// stayed and came straight back).
    func removeFloat(_ id: String) {
        let bare = id.hasPrefix("float:") ? String(id.dropFirst("float:".count)) : id
        guard let float = floatingTexts.first(where: { $0.id == bare }) else { return }
        var all = AnnotationStore.load(for: Self.annotationAddress(float.docID), in: Self.annotationsRoot)
        all.removeAll { $0.id == bare }
        AnnotationStore.save(all, for: Self.annotationAddress(float.docID), in: Self.annotationsRoot)
        annotationsStamp += 1
        floatingTexts.removeAll { $0.id == bare }
    }

    /// The journal whose articles stand on the Map right now — set by
    /// the opening panel, nil puts the Map back to rest. One journal at
    /// a time; opening another replaces the nodes.
    var openJournalVenue: String? {
        didSet {
            // One EPUB opened by itself stands with no toolbar (10 Dec 2026,
            // Frode: "do not show the main toolbar if user only opens a
            // single EPUB … they can always spawn it from arm"): the bar
            // goes as its room opens, the arm's Show Toolbar brings it, and
            // a journal or the library opened after has it as it was.
            let alone = openJournalVenue?.hasPrefix(Self.aloneVenuePrefix) == true
            let wasAlone = oldValue?.hasPrefix(Self.aloneVenuePrefix) == true
            if alone, !wasAlone {
                toolbarBeforeAlone = toolbarHidden
                toolbarHidden = true
            } else if !alone, wasAlone, let before = toolbarBeforeAlone {
                toolbarBeforeAlone = nil
                toolbarHidden = before
            }
            // The room's concepts read here, not by the toolbar (10 Dec 2026,
            // Frode: "I cannot get any concepts out of the 9th of december
            // EPUB"): a single EPUB's room stands with no toolbar, and its
            // concepts were never read.
            if openJournalVenue != oldValue {
                if libraryTerms.isEmpty { reloadConcepts() }
                reloadRoomConcepts()
            }
        }
    }

    /// Whether the toolbar was hidden before a single EPUB's room opened.
    private var toolbarBeforeAlone: Bool?

    /// Raised by the opening panel just before it opens anything (5 Dec
    /// 2026, Frode: "be sure to close whatever was open when opening
    /// something new"): the room puts away every reading, the panels and
    /// cards beside them, the objects and cubes standing out of them.
    var freshRoomStamp = 0

    /// The documents open in reader windows right now. A card leaves
    /// the Map while its article is being read, and returns when the
    /// reader closes — the book is in the hand, not on the table.
    var openDocIDs: Set<String> = []

    /// Pinned books stand first on the Map — the Mac's Pin, here. Kept
    /// in this device's own defaults, under the Mac's key names.
    private(set) var pinnedIDs: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "epubTopOfPile") ?? [])

    /// Set Aside books collapse to a quiet title-row beneath the others.
    private(set) var setAsideIDs: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "epubSetAside") ?? [])

    func togglePinned(_ id: String) {
        if pinnedIDs.remove(id) == nil { pinnedIDs.insert(id) }
        UserDefaults.standard.set(pinnedIDs.sorted(), forKey: "epubTopOfPile")
        publishStanding()
    }

    // MARK: To Read

    /// Books marked to come back to, with the paragraph — marked on the
    /// phone, read here, or the other way round. Shared through
    /// origami-to-read.json (EPUBToRead; AppModel and the phone's
    /// PhoneModel hold siblings — keep in step).
    private(set) var toRead = EPUBToRead.loadLocal()

    func isToRead(_ id: String) -> Bool { toRead.contains(id) }

    func toReadItem(id: String) -> EPUBToRead.Item? { toRead.item(for: id) }

    func toggleToRead(_ id: String) {
        if toRead.contains(id) { toRead.remove(id) } else { toRead.mark(id, at: nil, quote: nil) }
        guard let folder = index.folderURL else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        toRead.publish(to: folder, records: epubRecords)
    }

    func toggleSetAside(_ id: String) {
        if setAsideIDs.remove(id) == nil { setAsideIDs.insert(id) }
        UserDefaults.standard.set(setAsideIDs.sorted(), forKey: "epubSetAside")
        publishStanding()
    }

    /// When this device last wrote the shared standing file — an older
    /// file read back never clobbers a newer local change.
    @ObservationIgnored private var standingWrittenAt: Date = .distantPast

    /// The reader's tracked concepts, adopted from the Mac through the
    /// standing file — the Map's left arm offers them.
    private(set) var concepts: [String] =
        UserDefaults.standard.stringArray(forKey: "viewConcepts") ?? []

    /// The books already asked for — the citation card's Acquire
    /// button rests once its wish is listed.
    private(set) var acquisitionIDs: Set<String> = []

    /// The Reading Desk: the one document whose panel stands alone —
    /// everything else in the Hallway steps away while this is set.
    /// Toggled from the reader panel's own toolbar.
    var readingDeskDocID: String?

    /// Author's writing pad bar under a reading (29 Nov 2026, Frode): the
    /// readings whose Connect is on — lines from the page to everything it
    /// mentions in the room — and those whose Scale is on, their size
    /// handles and A− / A+ standing.
    var connectedReadings: Set<String> = []
    var scalingReadings: Set<String> = []

    /// Raised by a pinch on anything in the room (29 Nov 2026, Frode): every
    /// reading's selection, its sphere, menu and card, put away.
    var dismissSelectionsStamp = 0

    /// What the bar under a reading asks of it (30 Nov 2026, Frode): the
    /// bar stands outside the reading's own view, so it asks through here.
    struct ReaderRequest: Equatable {
        enum Kind: Equatable { case find(String), endFind, themes, annotate }
        let docID: String
        let kind: Kind
        let id = UUID()
    }
    var readerRequest: ReaderRequest?
    /// The readings folded to a find now — the bar's magnifier lit.
    var findingReadings: Set<String> = []

    // MARK: Links with a view (30 Nov 2026, Frode, after Engelbart's NLS)

    /// A reading's view, carried in a link as NLS carried a viewspec: the
    /// layout (Scroll, 2 or 3 pages, All, Outline), Expand, Focus. Written
    /// as `view=` tokens — `scroll`, `2pages`, `3pages`, `all`, `outline`,
    /// then `expand` and `focus` when on — so a person can read and edit
    /// it: `origamitext://open/<document>?view=2pages,expand#<paragraph>`.
    /// The Mac opens such a link at the paragraph and leaves the view.
    struct ReadingViewSpec: Equatable {
        enum Layout: String, CaseIterable {
            case scroll, twoPages = "2pages", threePages = "3pages", all, outline
        }
        var layout: Layout
        var expand = false
        var focus = false

        var token: String {
            ([layout.rawValue] + (expand ? ["expand"] : []) + (focus ? ["focus"] : [])).joined(separator: ",")
        }

        /// From a link's `view=`; unknown tokens are passed over.
        init?(token: String) {
            let parts = token.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let layout = parts.lazy.compactMap({ Layout(rawValue: $0) }).first else { return nil }
            self.layout = layout
            expand = parts.contains("expand")
            focus = parts.contains("focus")
        }

        init(layout: Layout, expand: Bool, focus: Bool) {
            self.layout = layout
            self.expand = expand
            self.focus = focus
        }
    }

    /// The link that opens a document at a paragraph in a view.
    static func viewLink(address: String, paragraphID: String?, view: ReadingViewSpec) -> URL? {
        var components = URLComponents()
        components.scheme = "origamitext"
        components.host = "open"
        components.path = "/" + address
        components.queryItems = [URLQueryItem(name: "view", value: view.token)]
        components.fragment = paragraphID
        return components.url
    }

    /// Views waiting for their reading to stand, by document.
    var pendingViews: [String: (view: ReadingViewSpec?, paragraphID: String?)] = [:]

    /// An `origamitext://open/…` link opened on the headset: the document
    /// found in the library by its address (a document id, a record id or
    /// a DOI), opened in the room, then given the link's view and turned
    /// to its paragraph. False when the link names nothing here.
    @discardableResult
    func openLink(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "origamitext",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host?.lowercased() == "open" else { return false }
        let address = String(components.path.drop { $0 == "/" })
        let view = components.queryItems?.first { $0.name == "view" }?.value.flatMap(ReadingViewSpec.init(token:))
        // The ?q= quote lands the reading when the paragraph's id is gone
        // (3 Dec 2026).
        let quote = components.queryItems?.first { $0.name == "q" }?.value
        return open(address: address, fragment: components.fragment, quote: quote, view: view)
    }

    /// Opens the reading an address names at its paragraph — the link's,
    /// or a citation's. The paragraph is matched the way the Mac matches
    /// it (a bare id or `path#id`), else found by the quoted words; a
    /// bound volume opens the article holding it, not the volume's
    /// articles alone; a reading already open turns to it (3 Dec 2026).
    @discardableResult
    func open(address: String, fragment: String?, quote: String?,
              view: ReadingViewSpec? = nil, sourceFile: String? = nil) -> Bool {
        guard !address.isEmpty,
              var docID = docID(forAddress: address) ?? sourceFile.flatMap({ docID(forAddress: $0) })
        else { return false }
        func landing(in id: String) -> String? {
            guard let doc = document(id) else { return nil }
            return OrigamiCitation.landingParagraphID(fragment: fragment, quote: quote, in: doc.body ?? [])
        }
        var paragraphID = landing(in: docID)
        // A volume bound from several works opens as its articles: the
        // one holding the paragraph is the reading.
        if let record = epubRecords.first(where: { $0.id == docID }), boundVolume(for: record) != nil,
           fragment != nil || quote != nil,
           let article = articleRecords(of: record).first(where: { landing(in: $0.id) != nil }) {
            docID = article.id
            paragraphID = landing(in: docID)
        }
        pendingViews[docID] = (view, paragraphID ?? fragment)
        if BoundVolume.split(articleDocID: docID) != nil {
            openPiece(docID)
        } else if let record = epubRecords.first(where: { $0.id == docID }) {
            openInRoom(record)
        } else {
            roomReadingRequest = docID
        }
        return true
    }

    /// Opens the library book a citation names, at its paragraph, the way
    /// the Mac's reading does — true when it opened; false leaves the tap
    /// to the citation's card (3 Dec 2026).
    @discardableResult
    func openCitedLibraryBook(key: String, in doc: LiquidDoc) -> Bool {
        guard let target = OrigamiCitation.openTarget(ofCitation: key, in: doc) else { return false }
        return open(address: target.to, fragment: target.fragment, quote: target.quote,
                    sourceFile: target.sourceFile)
    }

    /// The reading an address names: a record's own id, a document's id,
    /// an article's, or a DOI — or, as on the Mac, the book's unpack
    /// folder or the file it was opened from (3 Dec 2026).
    private func docID(forAddress address: String) -> String? {
        let wanted = address.removingPercentEncoding ?? address
        if epubRecords.contains(where: { $0.id == wanted }) || document(wanted) != nil { return wanted }
        let doi = wanted.lowercased().replacingOccurrences(of: "https://doi.org/", with: "")
        if let record = epubRecords.first(where: {
            index.byID[$0.id]?.doc.id == wanted || ($0.doi?.lowercased() == doi && !doi.isEmpty)
        }) { return record.id }
        let canonical = LiquidAddress.canonical(wanted)
        if let record = epubRecords.first(where: {
            $0.id == canonical || $0.folder == wanted || $0.folder == canonical
                || $0.originalFilename == wanted
        }) { return record.id }
        return nil
    }

    // MARK: Expand (30 Nov 2026, Frode)

    /// The readings expanded: every picture standing above the page, every
    /// endnote and reference below it, each a card of its own the hand can
    /// move anywhere.
    var expandedReadings: Set<String> = []
    /// References (1 Dec 2026, Frode): the readings whose citations and
    /// endnotes stand below the page — `expandedReadings` now holds Images.
    var referencedReadings: Set<String> = []

    /// A note or reference as an Expand card: its mark and its words.
    struct ExpandItem: Identifiable, Hashable {
        let id: String
        let mark: String
        let text: String
    }

    /// The reading's pictures, in the order its words show them.
    func expandPictures(of docID: String) -> [LiquidDoc.Asset] {
        media(of: docID).compactMap { piece in
            if case .picture(let asset) = piece { asset } else { nil }
        }
    }

    /// A place in a reading, asked of a Curved ring: its page turned to the front.
    struct ReadingPlace: Equatable {
        let docID: String
        let paragraphID: String
    }
    var curvedTurnRequest: ReadingPlace?

    /// A picture pinched twice in the room (8 Dec 2026, Frode: "double
    /// tapping an image in space should scroll the document to that
    /// section"): the reading turned to the paragraph the picture stands in
    /// — in Curved, its page brought round to the front — and lit a moment.
    func showPictureInReading(docID: String, assetID: String) {
        guard let paragraphID = document(docID)?.body?
                .first(where: { LiquidDoc.imageReference(in: $0.text)?.id == assetID })?.id else { return }
        readerJump[docID] = paragraphID
        curvedTurnRequest = ReadingPlace(docID: docID, paragraphID: paragraphID)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.easeIn(duration: 0.25)) { placeFlash[docID] = paragraphID }
            try? await Task.sleep(for: .seconds(3))
            guard placeFlash[docID] == paragraphID else { return }
            withAnimation(.easeOut(duration: 0.6)) { placeFlash[docID] = nil }
        }
    }

    /// A picture's width for its height (1 when it cannot be read).
    func pictureAspect(_ asset: LiquidDoc.Asset) -> CGFloat {
        guard let image = visionFigureImage(for: asset), image.size.height > 0 else { return 1 }
        return image.size.width / image.size.height
    }

    func expandNotes(of docID: String) -> [ExpandItem] {
        endnotes(of: docID).enumerated().map { index, note in
            ExpandItem(id: "note:" + note.id, mark: "Note \(index + 1)", text: note.displayText)
        }
    }

    /// The reading's references, each as its list shows it: author, year,
    /// title — else as cited.
    func expandReferences(of docID: String) -> [ExpandItem] {
        (document(docID)?.references ?? []).enumerated().map { index, reference in
            let fields = BibTeXParser.first(reference.bibtex)?.fields ?? [:]
            var parts: [String] = []
            if let author = fields["author"], !author.isEmpty { parts.append(author) }
            if let year = fields["year"], !year.isEmpty { parts.append("(\(year))") }
            if let title = fields["title"], !title.isEmpty { parts.append(BibTeXParser.displayText(title)) }
            if parts.isEmpty { parts.append(reference.citedAs ?? reference.bibtex) }
            return ExpandItem(id: "ref:" + reference.id, mark: "Reference \(reference.number ?? index + 1)",
                              text: parts.joined(separator: ". "))
        }
    }

    // MARK: Citations Behind (4 Dec 2026, Frode)

    /// The readings whose cited works stand behind the page, further back the
    /// older — the second way of showing a reading's citations; References,
    /// under the page, is the first. One or the other.
    var citationsBehindReadings: Set<String> = []

    /// A reading's cited work, for Citations Behind: its words, its year,
    /// and the book in the library that is it, when there is one.
    struct BehindCitation: Identifiable {
        let id: String
        let text: String
        let year: Int?
        let record: EPUBRecord?
        /// Where the work can be read when the library lacks it: its DOI's
        /// page, else its own URL (8 Dec 2026).
        var link: URL? = nil
        /// The reading's paragraphs that cite it, in order.
        var paragraphIDs: [String] = []
    }

    /// The cited work chosen behind each reading (8 Dec 2026, Frode: "show
    /// lines connecting them to where they appear in the document when
    /// selected"), by reading; one at a time.
    var behindSelection: [String: String] = [:]
    /// The paragraphs whose place on the page the chosen work's lines need,
    /// by reading — they report it, as Transpoint's do.
    var behindReport: [String: Set<String>] = [:]

    /// A cited work behind a reading chosen, or chosen again to let go.
    func toggleBehindSelection(docID: String, citation: BehindCitation) {
        if behindSelection[docID] == citation.id {
            behindSelection[docID] = nil
            behindReport[docID] = nil
        } else {
            behindSelection[docID] = citation.id
            behindReport[docID] = Set(citation.paragraphIDs)
        }
    }

    /// Every reference of a reading with its year and its library book —
    /// matched by DOI, else by title, letters and digits alone.
    func behindCitations(of docID: String) -> [BehindCitation] {
        func key(_ text: String) -> String {
            text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
                .map(String.init).joined()
        }
        func cleanDOI(_ raw: String) -> String {
            var doi = raw.lowercased().trimmingCharacters(in: .whitespaces)
            for prefix in ["https://doi.org/", "http://doi.org/", "doi:"] where doi.hasPrefix(prefix) {
                doi = String(doi.dropFirst(prefix.count))
            }
            return doi
        }
        let byDOI = Dictionary(epubRecords.compactMap { record in record.doi.map { (cleanDOI($0), record) } },
                               uniquingKeysWith: { first, _ in first })
        let byTitle = Dictionary(epubRecords.map { (key($0.title), $0) }, uniquingKeysWith: { first, _ in first })
        let references = document(docID)?.references ?? []
        // Each reference's citing paragraphs, read once: `[cite:key]` in the
        // text (numbered references become these at import).
        var citing: [String: [String]] = [:]
        for paragraph in document(docID)?.body ?? [] where paragraph.text.contains("[cite") {
            for key in Transpoint.citationKeys(in: paragraph.text) { citing[key, default: []].append(paragraph.id) }
        }
        return expandReferences(of: docID).enumerated().compactMap { index, item in
            guard references.indices.contains(index) else { return nil }
            let reference = references[index]
            let fields = BibTeXParser.first(reference.bibtex)?.fields ?? [:]
            let year = fields["year"].flatMap { Int($0.filter(\.isNumber).prefix(4)) }
            var record = fields["doi"].flatMap { byDOI[cleanDOI($0)] }
            if record == nil, let title = fields["title"].map(BibTeXParser.displayText), !title.isEmpty {
                record = byTitle[key(title)]
            }
            // A reading never stands behind itself.
            if record?.id == docID { record = nil }
            let doi = fields["doi"].map(cleanDOI).flatMap { $0.isEmpty ? nil : URL(string: "https://doi.org/" + $0) }
            let url = fields["url"].flatMap { URL(string: $0.trimmingCharacters(in: .whitespaces)) }
                .flatMap { $0.scheme?.hasPrefix("http") == true ? $0 : nil }
            return BehindCitation(id: item.id, text: item.text, year: year, record: record,
                                  link: doi ?? url, paragraphIDs: citing[reference.id] ?? [])
        }
    }

    /// Whether a reading has anything to expand.
    func canExpand(_ docID: String) -> Bool {
        !expandPictures(of: docID).isEmpty || !endnotes(of: docID).isEmpty
            || !(document(docID)?.references ?? []).isEmpty
    }

    /// A definition moved aside off a reading (29 Nov 2026, Frode): the
    /// defined concept, or Wikipedia's entry, standing beside the reading
    /// as its own panel in the room — kept until its ✕, whatever Focus
    /// puts away, and after the reading folds.
    struct AsideCard: Identifiable, Equatable {
        let id = UUID().uuidString
        let docID: String
        let title: String
        let detail: String?
        let text: String
        let source: String
        let thumbnail: URL?
        let url: URL?
        /// −1 to the reading's left, +1 to its right.
        let side: Float
    }
    var asideCards: [AsideCard] = []

    /// What a selection shows above its sphere: the defined concept the
    /// words name, if any, else Wikipedia's entry.
    func asideCard(docID: String, concept: SelectedConcept?, wiki: ContextOnline.Concept?,
                   side: Float) -> AsideCard? {
        if let concept {
            return AsideCard(docID: docID, title: concept.term, detail: concept.kind.map { $0.capitalized },
                             text: concept.definition.isEmpty ? "No definition yet." : concept.definition,
                             source: concept.source, thumbnail: nil, url: nil, side: side)
        }
        if let wiki {
            return AsideCard(docID: docID, title: wiki.title, detail: wiki.detail, text: wiki.extract,
                             source: "Wikipedia", thumbnail: wiki.thumbnail, url: wiki.url, side: side)
        }
        return nil
    }

    /// Gather: whether any of the reading's knowledge stands round it —
    /// its concepts under the page, its endnotes above, its media.
    func isGathered(_ docID: String) -> Bool {
        conceptShelves[docID]?.shown == true || endnoteShelves[docID]?.all == true
            || picturesShown.contains(docID)
    }

    /// Gather, as Author's pad has it: everything the reading knows brought
    /// round it — concepts, endnotes, media — or, gathered, all sent back.
    func toggleGather(_ docID: String) {
        if isGathered(docID) {
            if conceptShelves[docID]?.shown == true { toggleConcepts(docID) }
            endnoteShelves[docID] = nil
            picturesShown.remove(docID)
        } else {
            if !concepts(mentionedIn: docID).isEmpty || OrigamiLLM.shared.canRespond { toggleConcepts(docID) }
            if !endnotes(of: docID).isEmpty { toggleEndnotes(docID) }
            if !media(of: docID).isEmpty { picturesShown.insert(docID) }
        }
    }

    /// A reading's endnotes standing above its page in the room (16 Nov
    /// 2026, Frode): all of them (the bar's E), or those spawned from their
    /// marks in the text — and the one lit, with its mark.
    struct EndnoteShelf: Equatable {
        var all = false
        var ids: [String] = []
        var focus: String?
        /// Lit from the strip: the reading turns to its mark's page.
        var focusFromStrip = false
        /// The paragraph holding the lit note's mark — the line's other end.
        var markParagraph: String?
        var isEmpty: Bool { !all && ids.isEmpty }
    }
    var endnoteShelves: [String: EndnoteShelf] = [:]

    /// The readings whose media stand above their page (16 Nov 2026,
    /// Frode): pictures, 3D objects, sound and film.
    var picturesShown: Set<String> = []

    /// One piece of a reading's media (16 Nov 2026, Frode): a picture, a
    /// 3D object (its poster, and the paragraph that stands it in the room),
    /// or a sound or a film the book carries.
    enum ReadingMedia: Identifiable {
        case picture(LiquidDoc.Asset)
        case object(LiquidDoc.SpatialFigure, paragraphID: String, poster: LiquidDoc.Asset?)
        case sound(URL, label: String)
        case film(URL, label: String)
        /// A dataset (4 Dec 2026, profile §7.13).
        case dataset(LiquidDoc.DatasetFigure, paragraphID: String)

        var id: String {
            switch self {
            case .dataset(_, let paragraphID): "dataset:" + paragraphID
            case .picture(let asset): "picture:" + asset.id
            case .object(_, let paragraphID, _): "object:" + paragraphID
            case .sound(let url, _): "sound:" + url.absoluteString
            case .film(let url, _): "film:" + url.absoluteString
            }
        }
    }

    /// A reading's media in the order its words show them — only its own:
    /// an article of a bound volume carries the whole volume's assets, so
    /// only what its paragraphs name counts.
    func media(of docID: String) -> [ReadingMedia] {
        guard let doc = document(docID) else { return [] }
        let play = try? NSRegularExpression(
            pattern: #"\[\x{25B6} Play (audio|video)(?:: ([^\]]*))?\]\(origami-media:([^)]+)\)"#)
        var found: [ReadingMedia] = []
        for paragraph in doc.body ?? [] {
            if let dataset = LiquidDoc.datasetReference(in: paragraph.text) {
                found.append(.dataset(dataset, paragraphID: paragraph.id))
            } else if let figure = LiquidDoc.modelReference(in: paragraph.text) {
                let poster = figure.posterID.flatMap { id in doc.assets.first { $0.id == id } }
                found.append(.object(figure, paragraphID: paragraph.id, poster: poster))
            } else if let image = LiquidDoc.imageReference(in: paragraph.text),
                      let asset = doc.assets.first(where: { $0.id == image.id }),
                      asset.mediaType.hasPrefix("image/"), asset.mediaType != "image/svg+xml" {
                found.append(.picture(asset))
            } else if paragraph.text.contains("origami-media:"), let play {
                let text = paragraph.text as NSString
                for match in play.matches(in: paragraph.text, range: NSRange(location: 0, length: text.length)) {
                    let kind = text.substring(with: match.range(at: 1))
                    let label = match.range(at: 2).location == NSNotFound ? "" : text.substring(with: match.range(at: 2))
                    let raw = text.substring(with: match.range(at: 3))
                    guard let url = mediaURL(raw, docID: docID) else { continue }
                    found.append(kind == "audio" ? .sound(url, label: label) : .film(url, label: label))
                }
            }
        }
        return found
    }

    /// Where a book's own sound or film is on this headset: beside the
    /// document, or in the book's unpacked folder.
    func mediaURL(_ raw: String, docID: String) -> URL? {
        let path = raw.removingPercentEncoding ?? raw
        if let doc = document(docID) {
            let beside = doc.fileURL.appendingPathComponent(path)
            if FileManager.default.fileExists(atPath: beside.path) { return beside }
        }
        let volume = BoundVolume.split(articleDocID: docID)?.volume ?? docID
        guard let record = epubRecords.first(where: { $0.id == volume }) else { return nil }
        let unpacked = Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
            .appendingPathComponent(path)
        return FileManager.default.fileExists(atPath: unpacked.path) ? unpacked : nil
    }

    /// A reading's concepts under its page (16 Nov 2026, Frode): the room's
    /// defined concepts the paper names — or, when it names none, the ones a
    /// model reads out of it — and the one lit in the words.
    struct ConceptShelf: Equatable {
        var shown = false
        var focus: String?
        var focusFromShelf = false
        /// Read out of the paper by a model, when the room's held none.
        var produced: [LibraryTerm] = []
        var working = false
        var error: String?
    }
    var conceptShelves: [String: ConceptShelf] = [:]

    /// The concepts a reading's shelf shows: the room's it names, else the
    /// model's.
    func shelfConcepts(of docID: String) -> [LibraryTerm] {
        let gathered = concepts(mentionedIn: docID)
        return gathered.isEmpty ? (conceptShelves[docID]?.produced ?? []) : gathered
    }

    /// The bar's C: the shelf shown or put away; shown with nothing to
    /// gather, a model reads the paper's key concepts out of it.
    func toggleConcepts(_ docID: String) {
        var shelf = conceptShelves[docID] ?? ConceptShelf()
        shelf.shown.toggle()
        if !shelf.shown { shelf.focus = nil }
        conceptShelves[docID] = shelf
        if shelf.shown, concepts(mentionedIn: docID).isEmpty, shelf.produced.isEmpty, !shelf.working {
            produceConcepts(docID)
        }
    }

    func focusConcept(_ term: String, in docID: String) {
        var shelf = conceptShelves[docID] ?? ConceptShelf()
        let again = shelf.focus == term
        shelf.focus = again ? nil : term
        shelf.focusFromShelf = !again
        conceptShelves[docID] = shelf
    }

    /// The paper's key concepts read out of it by the reader's chosen model,
    /// each a term and a sentence of what it means here.
    private func produceConcepts(_ docID: String) {
        guard let doc = document(docID) else { return }
        conceptShelves[docID, default: ConceptShelf()].working = true
        conceptShelves[docID]?.error = nil
        let text = (doc.body ?? []).map(\.text).joined(separator: "\n")
        let title = doc.title
        Task { @MainActor in
            defer { conceptShelves[docID]?.working = false }
            do {
                let answer = try await OrigamiLLM.shared.respond(
                    instructions: """
                    You name the key concepts a reader needs to understand a document: \
                    the terms, ideas, systems and named works it relies on. For each, one \
                    plain sentence of what it means in this document. Never invent what \
                    the text does not support. Answer only with lines of the form \
                    Term — meaning
                    """,
                    to: "The key concepts of \u{201C}\(title)\u{201D} (at most 12):\n\n" + String(text.prefix(12_000)),
                    onPartial: { _ in })
                let terms: [LibraryTerm] = answer.text.split(separator: "\n").compactMap { line in
                    let clean = line.trimmingCharacters(in: CharacterSet(charactersIn: "-*•0123456789. ").union(.whitespaces))
                    let parts = clean.components(separatedBy: " \u{2014} ")
                    guard parts.count >= 2, let term = parts.first?.trimmingCharacters(in: .whitespaces),
                          !term.isEmpty, term.count < 80 else { return nil }
                    return LibraryTerm(id: "ai:" + term.lowercased(), term: term,
                                       definition: parts.dropFirst().joined(separator: " \u{2014} "), kind: "ai")
                }
                conceptShelves[docID]?.produced = Array(terms.prefix(12))
                if terms.isEmpty { conceptShelves[docID]?.error = "The model named no concepts." }
            } catch {
                conceptShelves[docID]?.error = error.localizedDescription
            }
        }
    }

    /// A reading's endnotes: the paragraphs of its Notes section, which the
    /// import closes the body with (under the heading id "notes").
    func endnotes(of docID: String) -> [LiquidDoc.Paragraph] {
        guard let body = document(docID)?.body,
              let start = body.firstIndex(where: { $0.id == "notes" && $0.heading != nil }) else { return [] }
        return Array(body[(start + 1)...].prefix { $0.heading == nil })
    }

    /// The bar's E: every endnote above the page, or none.
    func toggleEndnotes(_ docID: String) {
        if endnoteShelves[docID]?.all == true {
            endnoteShelves[docID] = nil
        } else {
            var shelf = endnoteShelves[docID] ?? EndnoteShelf()
            shelf.all = true
            endnoteShelves[docID] = shelf
        }
    }

    /// A note's mark pinched in the text: the note brought up above the
    /// page if it is not standing there, and lit either way.
    func spawnEndnote(_ noteID: String, in docID: String) {
        var shelf = endnoteShelves[docID] ?? EndnoteShelf()
        if !shelf.all, !shelf.ids.contains(noteID) { shelf.ids.append(noteID) }
        shelf.focus = noteID
        shelf.focusFromStrip = false
        shelf.markParagraph = markParagraph(of: noteID, in: docID)
        endnoteGeometry.marks[docID] = nil   // the new mark says where it is
        endnoteShelves[docID] = shelf
    }

    /// A note pinched above the page: lit, and its mark found in the text.
    func focusEndnote(_ noteID: String, in docID: String) {
        var shelf = endnoteShelves[docID] ?? EndnoteShelf()
        let again = shelf.focus == noteID
        shelf.focus = again ? nil : noteID
        shelf.focusFromStrip = !again
        shelf.markParagraph = again ? nil : markParagraph(of: noteID, in: docID)
        endnoteGeometry.marks[docID] = nil   // the new mark says where it is
        endnoteShelves[docID] = shelf
    }

    /// The paragraph carrying a note's mark, outside the Notes themselves.
    func markParagraph(of noteID: String, in docID: String) -> String? {
        guard let doc = document(docID),
              let regex = try? NSRegularExpression(pattern: #"\[note:([^\]]+)\]"#) else { return nil }
        let notes = Set(endnotes(of: docID).map(\.id))
        for paragraph in doc.body ?? [] where !notes.contains(paragraph.id) && paragraph.text.contains("[note:") {
            let text = paragraph.text as NSString
            for match in regex.matches(in: paragraph.text, range: NSRange(location: 0, length: text.length)) {
                if OrigamiReading.endnote(withID: text.substring(with: match.range(at: 1)), in: doc)?.id == noteID {
                    return paragraph.id
                }
            }
        }
        return nil
    }

    /// A note put back from above the page.
    func dismissEndnote(_ noteID: String, in docID: String) {
        guard var shelf = endnoteShelves[docID] else { return }
        shelf.ids.removeAll { $0 == noteID }
        if shelf.focus == noteID { shelf.focus = nil }
        endnoteShelves[docID] = shelf.isEmpty ? nil : shelf
    }

    /// Transpoint: the document whose cited works stand behind it, 5 cm
    /// back and to the sides, with lines from its citing passages —
    /// in honour of Ted Nelson's transpointing windows. It reads alone,
    /// as on the Reading Desk. Set from a paper's verbs or the panel's
    /// title bar; nil ends it.
    var transpointDocID: String?
    /// The passages whose place on their page the lines need — the
    /// citing passages and the cited sections, by document. Only these
    /// report their geometry.
    var transpointReport: [String: Set<String>] = [:]
    @ObservationIgnored let transpointGeometry = TranspointGeometry()
    /// A reading asked to open at a passage — a cited section tapped on
    /// a Transpoint card. Taken by the reading as it appears.
    var readerJump: [String: String] = [:]

    /// Each panel's pose: standing, tilted like a drafting board, or
    /// flat on the reading surface — cycled from the panel's toolbar.
    var panelPoses: [String: PanelPose] = [:]

    /// Maps each open document to the set of hallway item IDs it cites —
    /// populated as each reader panel opens, cleared when it closes.
    var openDocCitations: [String: Set<String>] = [:]

    /// Flat map from EPUB record id → AI-generated topic keywords, read from
    /// `_publication-analyses.json` when the folder is set. Populated by macOS
    /// AI Analyse; visionOS reads but never writes it.
    private(set) var allPaperTopics: [String: [String]] = [:]

    /// All concept names for the Concepts ladder: manually tracked concepts
    /// plus unique topic keywords from macOS AI Analyse, sorted alphabetically.
    var allConceptNames: [String] {
        var names = Set(concepts)
        for topics in allPaperTopics.values {
            names.formUnion(topics.filter { !$0.isEmpty })
        }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// All merged concepts: glossary entries from every indexed document
    /// plus AI paper topics from macOS Analyse, sorted alphabetically.
    /// Used by the Concept Space on visionOS.
    @MainActor
    var allMergedConcepts: [MergedConcept] {
        var merged = ConceptAggregator.aggregate(from: Array(index.byID.values))
        var byKey: [String: Int] = Dictionary(uniqueKeysWithValues: merged.enumerated().map { ($1.id, $0) })
        for (recordID, topics) in allPaperTopics {
            guard let entry = index.byID[recordID] else { continue }
            for topic in topics where !topic.isEmpty {
                let key = MergedConcept.key(for: topic)
                if let idx = byKey[key] {
                    if !merged[idx].sourceDocIDs.contains(entry.doc.id) {
                        merged[idx].sourceDocIDs.append(entry.doc.id)
                    }
                } else {
                    let concept = MergedConcept(
                        id: key,
                        name: MergedConcept.displayName(forKey: key),
                        aiDescription: "", userDefinition: nil, category: "AI Topics",
                        citationIdentifiers: [], urls: [],
                        sourceDocIDs: [entry.doc.id], relatedConceptIDs: [])
                    byKey[key] = merged.count
                    merged.append(concept)
                }
            }
        }
        return merged.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Concepts built purely from macOS AI Analyse — no glossary entries, no
    /// manually defined concepts. Used by the room-scale Concept Space on
    /// visionOS. Related concepts are those sharing at least one source
    /// document (co-occurrence).
    @MainActor
    var aiPaperConcepts: [MergedConcept] {
        var merged: [MergedConcept] = []
        var byKey: [String: Int] = [:]
        var docConceptKeys: [String: Set<String>] = [:]
        for (recordID, topics) in allPaperTopics {
            // allPaperTopics is keyed by EPUB record IDs which are not in
            // the liquid-doc index. Use recordID directly as sourceDocID so
            // topics always surface even when no IndexEntry exists.
            let docID = index.byID[recordID]?.doc.id ?? recordID
            var keys: Set<String> = []
            for topic in topics where !topic.isEmpty {
                let key = MergedConcept.key(for: topic)
                keys.insert(key)
                if let idx = byKey[key] {
                    if !merged[idx].sourceDocIDs.contains(docID) {
                        merged[idx].sourceDocIDs.append(docID)
                    }
                } else {
                    byKey[key] = merged.count
                    merged.append(MergedConcept(
                        id: key,
                        name: MergedConcept.displayName(forKey: key),
                        aiDescription: "", userDefinition: nil, category: "AI Topics",
                        citationIdentifiers: [], urls: [],
                        sourceDocIDs: [docID], relatedConceptIDs: []))
                }
            }
            if !keys.isEmpty { docConceptKeys[docID] = keys }
        }
        // Related = co-occurrence in the same document.
        for keys in docConceptKeys.values {
            let keyArray = Array(keys)
            for key in keyArray {
                guard let idx = byKey[key] else { continue }
                for other in keyArray where other != key {
                    if !merged[idx].relatedConceptIDs.contains(other) {
                        merged[idx].relatedConceptIDs.append(other)
                    }
                }
            }
        }
        return merged.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Resolves an open document's reference list to the "cited:key"
    /// hallway IDs that should receive a citation line. The key formula
    /// mirrors CitationGraph.key so IDs match across the hallway build.
    func populateCitations(forDocID docID: String) {
        guard let doc = document(docID) else { return }
        var ids: Set<String> = []
        for reference in doc.references {
            guard let record = BibTeXRecord.records(in: reference.bibtex).first else { continue }
            let title = !record.title.isEmpty ? record.title : (reference.citedAs ?? "")
            guard !title.isEmpty else { continue }
            let author = record.fields["author"] ?? ""
            let key = (title + "|" + author).lowercased()
                .replacingOccurrences(of: " ", with: "")
            ids.insert("cited:" + key)
        }
        openDocCitations[docID] = ids
    }

    func pose(of docID: String) -> PanelPose {
        panelPoses[docID] ?? .upright
    }

    /// A cited work the reader wants as a book: listed in the shared
    /// acquisitions file for the Mac's library to show and download.
    func requestAcquisition(key: String, title: String, author: String,
                            year: Int?, doi: String?) {
        guard let folder = index.folderURL else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        EPUBAcquisitions.add(
            EPUBAcquisitions.Wanted(id: key, title: title, author: author,
                                    year: year, doi: doi, added: .now),
            in: folder)
        acquisitionIDs.insert(key)
    }

    /// Pin and Set Aside travel through the community folder, so the
    /// Mac and this device agree on the pile. The adopted concepts
    /// ride along so this device's writes never strip them.
    private func publishStanding() {
        guard let folder = index.folderURL else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        // The file speaks in community file names (EPUBRecord.folder) —
        // the one identity every device's import history agrees on.
        standingWrittenAt = EPUBStanding.write(
            pinned: EPUBStanding.fileNames(for: pinnedIDs,
                                           records: epubRecords),
            setAside: EPUBStanding.fileNames(for: setAsideIDs,
                                             records: epubRecords),
            concepts: concepts,
            to: folder)
    }

    /// Adopts the shared standing when another device wrote it more
    /// recently than this one did. The coordinated read may wait on
    /// iCloud while a newer version lands, so it runs off the main
    /// actor and applies back here.
    func adoptStanding() {
        guard let folder = index.folderURL else { return }
        Task.detached(priority: .utility) {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            // The map's shared X/Y ride the same folder — pull a newer copy
            // into the mirror the layout store reads at Map open.
            EPUBMapSharedLayout.refreshMirror(community: folder)
            if let shared = EPUBToRead.readShared(from: folder) {
                await MainActor.run { self.toRead.adopt(shared, records: self.epubRecords) }
            }
            // What the Mac learned of every cited work — read, never
            // fetched: the headset asks no reference service itself.
            await ReferenceStatus.adoptShared(from: folder)
            // The articles' abstracts, keywords and Defined Concepts.
            if let metadata = ArticleMetadata.readShared(from: folder) {
                await MainActor.run { self.adoptArticleMetadata(metadata) }
            }
            // Who cites what across a published corpus — the editor's
            // own record, published beside the books.
            if let relations = CorpusRelations.readShared(from: folder) {
                await MainActor.run { self.adoptCorpusRelations(relations) }
            }
            // The reader's confirmations and severings, from any device.
            if let reviews = CorpusRelations.StanceReviews.read(from: folder) {
                await MainActor.run { self.adoptStanceReviews(reviews) }
            }
            // Where the library's parts live, as the Mac set them.
            if let settings = OrigamiLibrarySettings.read(from: folder) {
                await MainActor.run { self.adoptLibrarySettings(settings) }
            }
            // The Mac serving its AI to this headset (9 Nov 2026) — or none,
            // when it has stopped. Asked after a chosen server, before the
            // headset's own model.
            let macHost = MacAIHost.read(from: folder)
            await MainActor.run {
                if OrigamiLLM.shared.macHost != macHost { OrigamiLLM.shared.macHost = macHost }
            }
            // The categories' names, colours and words, as the Mac set them.
            if let tags = OrigamiTags.read(from: folder) {
                await MainActor.run { self.adoptTags(tags) }
            }
            // Authors' faces, as the Mac gathered them — copied into this
            // headset's caches while the folder is open, so the cards read
            // them without asking the folder again.
            if let portraits = OrigamiPortraits.read(from: folder) {
                let faces = VisionModel.cachePortraits(portraits, from: folder)
                await MainActor.run { self.adoptPortraits(faces) }
            }
            guard let state = EPUBStanding.read(from: folder) else { return }
            await MainActor.run { self.applyStanding(state) }
        }
    }

    private func applyStanding(_ state: EPUBStanding.State) {
        guard state.modified > standingWrittenAt else { return }
        standingWrittenAt = state.modified
        pinnedIDs = EPUBStanding.localIDs(from: state.pinned,
                                          records: epubRecords)
        setAsideIDs = EPUBStanding.localIDs(from: state.setAside,
                                            records: epubRecords)
        UserDefaults.standard.set(pinnedIDs.sorted(), forKey: "epubTopOfPile")
        UserDefaults.standard.set(setAsideIDs.sorted(), forKey: "epubSetAside")
        if let shared = state.concepts {
            concepts = shared
            UserDefaults.standard.set(concepts, forKey: "viewConcepts")
        }
    }

    /// The articles whose text carries a concept — the Map's concept
    /// pick highlights them.
    func articleIDs(mentioning concept: String) -> Set<String> {
        let needle = concept.lowercased()
        guard !needle.isEmpty else { return [] }
        var matches: Set<String> = []
        for record in epubRecords {
            if record.title.lowercased().contains(needle) {
                matches.insert(record.id)
                continue
            }
            guard let doc = index.byID[record.id]?.doc else { continue }
            if (doc.body ?? []).contains(where: {
                $0.text.lowercased().contains(needle)
            }) {
                matches.insert(record.id)
            }
        }
        return matches
    }

    /// To Read first (newest mark first), then the pinned, order
    /// otherwise kept — the Mac's pinnedFirst.
    func pinnedFirstRecords(_ records: [EPUBRecord]) -> [EPUBRecord] {
        toRead.first(records.filter { pinnedIDs.contains($0.id) }
            + records.filter { !pinnedIDs.contains($0.id) })
    }


    /// Where books unpack: one folder per identity, reused forever.
    nonisolated static var epubsRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let root = base.appendingPathComponent("EPUBs", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private static let epubRecordsKey = "epubRecords"

    private static func loadEPUBRecords() -> [EPUBRecord] {
        guard let data = UserDefaults.standard.data(forKey: epubRecordsKey),
              let records = try? JSONDecoder().decode([EPUBRecord].self, from: data)
        else { return [] }
        return records
    }

    private func persistEPUBRecords() {
        guard let data = try? JSONEncoder().encode(epubRecords) else { return }
        UserDefaults.standard.set(data, forKey: Self.epubRecordsKey)
    }

    /// The room the books that declare no journal stand in. It is a
    /// bucket, not a venue — a book whose publication really were these
    /// words would be indistinguishable from one that names none, which
    /// is a small price for a room that every EPUB can reach.
    static let noJournalVenue = "Not in a Journal"

    /// The Library room: every paper on the shelf, whatever its journal,
    /// with every work they cite as one card each — the room the opening
    /// panel's Library button stands up.
    static let libraryVenue = "Library"

    /// The venues the shelf's books declare, most-stocked first — the
    /// opening window's journals — and last, when any book names none,
    /// the room those books share. A book without a journal used to
    /// have no room at all: it could only open as a window standing
    /// alone, while a journal's article opened into the Map with its
    /// cards, topic magnets, spatial notes and saved arrangements. The
    /// bucket is what makes reading one the same act as reading the
    /// other.
    var venues: [String] { Self.venues(in: epubRecords) }

    /// The rule itself, as a function of the shelf — no model state, so
    /// the ordering and the bucket can be checked without a shelf on
    /// the device.
    static func venues(in records: [EPUBRecord]) -> [String] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for record in records {
            guard let venue = record.venue else { continue }
            if counts[venue] == nil { order.append(venue) }
            counts[venue, default: 0] += 1
        }
        let declared = order.sorted {
            let a = counts[$0] ?? 0
            let b = counts[$1] ?? 0
            if a != b { return a > b }
            return $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
        guard records.contains(where: { $0.venue == nil }) else { return declared }
        return declared + [noJournalVenue]
    }

    func records(inVenue venue: String) -> [EPUBRecord] {
        if venue == Self.libraryVenue { return epubRecords }
        if let alone = aloneRecord(forVenue: venue) { return [alone] }
        if let volume = volumeRecord(forVenue: venue) { return articleRecords(of: volume) }
        if let seriesID = seriesID(forVenue: venue) {
            return seriesVolumes(seriesID).flatMap(articleRecords(of:))
        }
        guard venue != Self.noJournalVenue else {
            return epubRecords.filter { $0.venue == nil }
        }
        return epubRecords.filter {
            $0.venue?.caseInsensitiveCompare(venue) == .orderedSame
        }
    }

    /// Puts this book's room up: its journal's Map, or — where it
    /// declares no journal — the Map the journal-less books share.
    /// Reading is the same act either way, so the room is the same
    /// room, with the same views and interactions around the page.
    func standMap(for record: EPUBRecord) {
        // An article's room is its volume's.
        // An article of the open series stays in the series' hallway.
        if let split = BoundVolume.split(articleDocID: record.id),
           let seriesID = openSeriesID,
           seriesVolumes(seriesID).contains(where: { $0.id == split.volume }) { return }
        let venue = BoundVolume.split(articleDocID: record.id)
            .map { Self.volumeVenuePrefix + $0.volume }
            ?? record.venue ?? Self.noJournalVenue
        if openJournalVenue != venue { openJournalVenue = venue }
    }

    // MARK: Bound volumes, read as their articles

    /// The room a bound volume's articles stand in: the venue is the
    /// volume, each article (and each front and back page) its own card,
    /// read alone when opened. Entered from the volume's Articles button.
    static let volumeVenuePrefix = "volume:"

    /// Where the room stood before a volume's articles took it — the
    /// Whole Volume button goes back there.
    var venueBeforeArticles: String?

    /// The volume bar's commands, carried to the Hallway, which acts on
    /// them and clears the request.
    struct VolumeBarRequest: Equatable {
        enum Action: Equatable {
            /// The bar's Select menu (15 Nov 2026): every article, nothing
            /// at all, or the articles of one category by its "#RRGGBB".
            case selectAll
            case deselectAll
            case selectCategory(String)
            /// The room's articles naming any of its own concepts of one
            /// kind (person, artifact, …).
            case selectConceptKind(String)
            /// Select ▸ Articles, Other, Authors (16 Nov 2026): every card of
            /// that family, and those alone.
            case selectFamily(String)
            /// An arrangement of the selected cards (every card when
            /// none is selected), by the Hallway's own option name.
            case arrange(String)
            /// A whole-wall view, by the Hallway's own option name.
            case view(String)
            /// A Shape for the room: Timeline, or one of the groupings.
            case shape(String)
            /// Compact: every node drawn in toward the room's middle.
            case compact
            /// Close In: the nodes drawn nearer one another, the room kept.
            case closeIn
            /// Widen: the nodes spread further apart, time deepened too.
            case widen
            /// Widen Depth: time's planes and the citations' corridor deeper.
            case widenDepth
            /// Close In Depth: time's planes nearer, the corridor shallower.
            case closeInDepth
            /// Arrange in Front: everything in the room carried before the
            /// reader, its nearest node 1 m from their face.
            case arrangeInFront
            /// Re-Center: the whole room carried, unchanged, close before
            /// the reader — its nearest nodes 70 cm away.
            case reCenter
            /// Remove Ghosts: every lifted card back in its slot, so no
            /// place-holder is left standing.
            case removeGhosts
            /// Show Hidden (30 Nov 2026, Frode): everything put away with
            /// Hide This back in the room.
            case showHidden
            /// Connect to Ground: every paper on a stand to the floor, or not.
            case toggleGrounded
            /// Connect to Ceiling: a line from every paper to the ceiling.
            case toggleCeiling
            /// A verb on the bar's second row, for the chosen card: its
            /// id, then the verb's (`CardBar.Verb.id`).
            case card(String, String)
        }
        let action: Action
        let id = UUID()
    }
    var volumeBarRequest: VolumeBarRequest?

    /// The chosen card's verbs, published by the Hallway for the bar's
    /// second row: its name, what it is, every verb that once stood round
    /// the card, and — for a paper — its relations with how many cards
    /// each reaches. Nil while no card is chosen.
    struct CardBar: Equatable {
        struct Verb: Equatable, Identifiable {
            let id: String
            let title: String
            var isOn = false
            var isAI = false
            var count: Int? = nil
            var isEnabled = true
            /// A verb with options stands as a menu (Kind).
            var options: [Verb] = []
        }
        let itemID: String
        let title: String
        let kindLabel: String
        let verbs: [Verb]
        let relations: [Verb]
    }
    var cardBar: CardBar?


    /// The keywords the reader has put into each room, by venue —
    /// spoken or typed into the volume bar's Keyword field. Each stands
    /// in the Hallway as a card of its own. Kept across launches.
    var spaceKeywords: [String: [String]] =
        (UserDefaults.standard.dictionary(forKey: "spaceKeywordsByVenue") as? [String: [String]]) ?? [:] {
        didSet { UserDefaults.standard.set(spaceKeywords, forKey: "spaceKeywordsByVenue") }
    }

    /// The open room's keywords, in the order they were put there.
    var roomKeywords: [String] {
        openJournalVenue.flatMap { spaceKeywords[$0] } ?? []
    }

    /// A keyword into the open room — once, whatever its case; a spoken
    /// one loses the full stop dictation gives it.
    func addSpaceKeyword(_ raw: String) {
        let term = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        guard let venue = openJournalVenue, !term.isEmpty else { return }
        var terms = spaceKeywords[venue] ?? []
        guard !terms.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame }) else { return }
        terms.append(term)
        spaceKeywords[venue] = terms
    }

    func removeSpaceKeyword(_ term: String) {
        guard let venue = openJournalVenue else { return }
        spaceKeywords[venue]?.removeAll { $0.caseInsensitiveCompare(term) == .orderedSame }
    }

    /// One of Layout's choices as the Hallway names it.
    struct LayoutChoice: Identifiable, Hashable {
        let id: String
        let title: String
    }
    /// Layout's choices, published by the Hallway: the arrangements of
    /// what is selected, and the whole-wall views.
    var layoutArrangements: [LayoutChoice] = []
    var layoutViews: [LayoutChoice] = []
    /// The Shapes the room can take, published by the Hallway — a title
    /// saying what is missing when its data is not there yet — and the
    /// one it stands in.
    var shapeChoices: [LayoutChoice] = []
    var shapeAvailable: Set<String> = []
    var currentShapeID: String?
    /// Connect to Ground (9 Nov 2026): the room's papers on stands to the
    /// floor, published by the Hallway for the Sculptures menu.
    var roomGrounded = false
    /// Whether the room's papers hang from the ceiling (9 Nov 2026).
    var roomCeiling = false
    /// How the papers look, whatever Shape the room stands in (2 Nov 2026):
    /// as cards; as Color Spheres — a real sphere of the paper's
    /// categories' colours, its title beneath; or as Color Titles — the
    /// title alone, its letters in those colours with soft edges; or as
    /// Covers (4 Nov 2026) — the picture Author made to know it by, in its
    /// categories' colours, the title beneath; or Fast (8 Nov 2026) — the
    /// simplest the room can draw: each paper one flat unlit plate, its
    /// title baked once into a picture, no live view behind it, so moving
    /// many papers stays smooth. Opened, a paper is its full card as ever.
    /// Kept across launches.
    enum CardLook: String, CaseIterable {
        case cards, authorCards, spheres, sphereSimple, titles, blobs, covers, fast, solid
        /// Floating's Cynapse look (30 Nov 2026, Frode), after Cynapse's
        /// Live View: each article an amber glowing dot, each concept a
        /// blue one, a small monospace name beneath, faint threads between.
        /// Worn only through Floating's chit, never offered in Objects.
        case cynapse
        var title: String {
            switch self {
            case .cards: "Cards with Covers"
            // The card with its first author's face where the cover stands
            // (18 Nov 2026, Frode), no cover.
            case .authorCards: "Card with Author"
            case .spheres: "Color Spheres"
            // Color Spheres with nothing else in the room (19 Nov 2026,
            // Frode): for screenshots — no panels, concepts, citations or
            // lines, the spheres plainly lit.
            case .sphereSimple: "Sphere Simple"
            case .titles: "Color Titles"
            case .blobs: "Blobs"
            case .covers: "Covers"
            case .fast: "Fast"
            case .solid: "Solid Spheres"
            case .cynapse: "Cynapse"
            }
        }
        /// A ball under the title: Color Spheres, the soft Blobs, or the
        /// Solid Spheres (9 Nov 2026), which meet the room's real walls,
        /// tables and floor and spring back off them, never passing through.
        var isRound: Bool { self == .spheres || self == .sphereSimple || self == .blobs || self == .solid }
        /// Its picture in Objects (30 Nov 2026, Frode).
        var icon: String {
            switch self {
            case .cards: "rectangle.portrait"
            case .authorCards: "person.crop.rectangle"
            case .spheres: "circle.fill"
            case .sphereSimple: "circle"
            case .titles: "textformat"
            case .blobs: "drop"
            case .covers: "book.closed"
            case .fast: "hare"
            case .solid: "basketball"
            case .cynapse: "circle.hexagongrid"
            }
        }
        /// Drawn as the room's card: with its cover, or with its author.
        var isCard: Bool { self == .cards || self == .authorCards }
    }
    /// Size by Length (2 Nov 2026): each paper's card scaled by its length
    /// among its plane's papers. Kept across launches.
    /// The bar's Colours (2 Nov 2026): on, the colours unfold beneath the
    /// bar and every node in the room shows its own; off, none does.
    /// Objects ▸ Bounce (4 Dec 2026, Frode): the papers hop to what the
    /// room hears. For this session only — the microphone is never asked
    /// for at launch.
    var bounce = false
    /// Bounce found the microphone refused: the bar offers Settings.
    var bounceMicRefused = false
    var coloursShown = UserDefaults.standard.bool(forKey: "visionColoursShown") {
        didSet {
            UserDefaults.standard.set(coloursShown, forKey: "visionColoursShown")
            volumeStamp += 1
        }
    }
    /// The bar's Snippets (9 Nov 2026): the words dragged out of readings
    /// into the room, shown or put away together. Shown unless turned off.
    var snippetsShown = UserDefaults.standard.object(forKey: "visionSnippetsShown") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(snippetsShown, forKey: "visionSnippetsShown")
            volumeStamp += 1
        }
    }
    /// Where the room's toolbar stands (16 Nov 2026), reported by the
    /// toolbar window in the immersive space's own terms: the middle of its
    /// lower edge, which way is its right and which way behind it, and its
    /// width — so set-aside cards can bunch up behind it.
    struct ToolbarAnchor: Equatable {
        var bottom: SIMD3<Float>
        var right: SIMD3<Float>
        var back: SIMD3<Float>
        var width: Float
    }
    var toolbarAnchor: ToolbarAnchor?

    /// A new place for the toolbar: kept, and the room told when it has
    /// moved far enough to matter to the cards behind it.
    func noteToolbar(_ anchor: ToolbarAnchor) {
        let moved = toolbarAnchor.map { simd_distance($0.bottom, anchor.bottom) > 0.03
            || abs($0.width - anchor.width) > 0.03 || simd_dot($0.back, anchor.back) < 0.99 } ?? true
        guard moved else { return }
        toolbarAnchor = anchor
        if !setAsideIDs.isEmpty { volumeStamp += 1 }
    }

    /// The bar's Authors (16 Nov 2026): a card for each author of the
    /// room's papers — the name, and the face when one is known.
    /// Off since the bar's Authors went (19 Nov 2026): the people among the
    /// concepts stand for them.
    var authorCardsShown = false {
        didSet {
            UserDefaults.standard.set(authorCardsShown, forKey: "visionAuthorCardsShown")
            volumeStamp += 1
        }
    }

    /// The Concepts menu's Show All / Hide All (15 Nov 2026): every concept
    /// pill in the room, shown or put away together. Shown unless hidden.
    var conceptsShown = UserDefaults.standard.object(forKey: "visionConceptsShown") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(conceptsShown, forKey: "visionConceptsShown")
            volumeStamp += 1
        }
    }
    /// The bar folded to a single icon (9 Nov 2026). Nothing folds it since
    /// the `<` went (15 Nov 2026, the arm's Hide Toolbar does that work);
    /// the icon's `>` still opens a bar folded before then.
    var toolbarCollapsed = UserDefaults.standard.bool(forKey: "visionToolbarCollapsed") {
        didSet { UserDefaults.standard.set(toolbarCollapsed, forKey: "visionToolbarCollapsed") }
    }
    // MARK: Dust connectors (9 Nov 2026)

    /// A connection the reader made by hand between two nodes: summoned as
    /// dust (left pinch, then right), laid on one node and then another,
    /// standing as a spindle of electric fire. What it says is the reader's:
    /// written or spoken, a kind, which to read first, how much it matters.
    struct NodeConnector: Codable, Identifiable, Equatable {
        var id = UUID().uuidString
        var venue: String
        var from: String
        var to: String
        var fromTitle: String
        var toTitle: String
        var note = ""
        var kind: String?
        /// The node to read first — `from`, `to`, or nil for either.
        var readFirst: String?
        var weight: String?
    }

    static let connectorKinds = ["Supports", "Extends", "Contradicts", "Answers", "Asks the Same",
                                 "Example Of", "Background For", "Builds On"]
    static let connectorWeights = ["Essential", "Useful", "In Passing"]

    var connectors: [NodeConnector] = {
        guard let data = UserDefaults.standard.data(forKey: "visionNodeConnectors") else { return [] }
        return (try? JSONDecoder().decode([NodeConnector].self, from: data)) ?? []
    }() {
        didSet {
            if let data = try? JSONEncoder().encode(connectors) {
                UserDefaults.standard.set(data, forKey: "visionNodeConnectors")
            }
        }
    }
    /// The connector the editor window is showing.
    var editingConnectorID: String?

    /// Readings just unfolded from their cards (9 Nov 2026): the reading
    /// view, appearing, folds its pages out one by one, then lets the id go.
    var unfoldingDocIDs: Set<String> = []

    func updateConnector(_ id: String, _ change: (inout NodeConnector) -> Void) {
        guard let index = connectors.firstIndex(where: { $0.id == id }) else { return }
        change(&connectors[index])
    }

    func removeConnector(_ id: String) {
        connectors.removeAll { $0.id == id }
        if editingConnectorID == id { editingConnectorID = nil }
    }

    /// The bar put away altogether by the arm's Hide Toolbar chit (9 Nov
    /// 2026) — its window closed until Show Toolbar. Each session begins
    /// with the bar shown.
    var toolbarHidden = false
    /// Whether the bar's window stands now — what the arm's chit names
    /// (5 Dec 2026, Frode: it said Show Toolbar with the bar in view).
    var toolbarOnScreen = false
    /// The 3D Lineage stands (4 Dec 2026, Frode: "on showing lineage hide
    /// everything else"): the room, its readings and panels fade away and
    /// the bar steps aside until it closes.
    var lineageShown = false
    /// The Information City stands (14 Dec 2026, Frode;
    /// INFORMATION-CITY-PLAN.md): the room clears for it as for Lineage.
    var informationCityShown = false
    /// Whether a volume that clears the room stands now.
    var roomCleared: Bool { lineageShown || informationCityShown }
    var sizeByLength = UserDefaults.standard.bool(forKey: "visionSizeByLength") {
        didSet {
            UserDefaults.standard.set(sizeByLength, forKey: "visionSizeByLength")
            volumeStamp += 1
        }
    }
    /// Retro (2 Nov 2026): Author's neon look for the room's cards — a
    /// black ground, the words in one palette's text colour, monospaced,
    /// each card edged in its line colour. Author's five palettes; nil, off.
    struct RetroPalette: Equatable {
        let name: String
        let line: Color
        let text: Color
        static let all: [RetroPalette] = [
            .init(name: "Ember", line: Color(red: 1, green: 0.08, blue: 0.08), text: Color(red: 1, green: 0.55, blue: 0.05)),
            .init(name: "Terminal", line: Color(red: 0.1, green: 0.9, blue: 0.25), text: Color(red: 1, green: 0.92, blue: 0.15)),
            .init(name: "Cyberpunk", line: Color(red: 0, green: 0.85, blue: 1), text: Color(red: 1, green: 0.15, blue: 0.85)),
            .init(name: "Amber CRT", line: Color(red: 1, green: 0.6, blue: 0), text: Color(red: 1, green: 0.78, blue: 0.25)),
            .init(name: "Ice", line: Color(red: 0.25, green: 0.55, blue: 1), text: Color(red: 0.65, green: 0.85, blue: 1)),
        ]
    }
    var retroName: String? = UserDefaults.standard.string(forKey: "visionRetroPalette") {
        didSet {
            UserDefaults.standard.set(retroName, forKey: "visionRetroPalette")
            volumeStamp += 1
        }
    }
    /// Whether the panels were off when Sphere Simple was chosen.
    @ObservationIgnored private var panelsOffBeforeSimple: Bool?
    var retro: RetroPalette? { retroName.flatMap { name in RetroPalette.all.first { $0.name == name } } }
    var cardLook = CardLook(rawValue: UserDefaults.standard.string(forKey: "visionCardLook") ?? "") ?? .cards {
        didSet {
            UserDefaults.standard.set(cardLook.rawValue, forKey: "visionCardLook")
            // Sphere Simple puts the panels away, and leaving it brings
            // them back.
            // As they stood before it: panels already off stay off.
            if cardLook == .sphereSimple, oldValue != .sphereSimple {
                panelsOffBeforeSimple = RoomFrames.shared.panelsOff
                RoomFrames.shared.panelsOff = true
            } else if oldValue == .sphereSimple, cardLook != .sphereSimple {
                RoomFrames.shared.panelsOff = panelsOffBeforeSimple ?? false
                panelsOffBeforeSimple = nil
            }
            volumeStamp += 1
        }
    }

    /// How a series' hallway stands (11 Nov 2026). The standard hallway
    /// keeps its newest volume at 1.2 m and its planes 0.9 m apart. The
    /// FoT '26 hallways, made for showing every volume of The Future of
    /// Text at once, bring the newest to 1 m and close the planes to
    /// 30 cm; the first wears Fast plates, whatever Shapes says, so the
    /// whole series stays quick in the hand, the second the chosen Shapes.
    enum HallwayStyle: String {
        /// Floating (30 Nov 2026, Frode): every volume's articles and the
        /// concepts they name, some round the room, some at its centre.
        case standard, fot26, fot26Cards, floating
    }
    /// Hyperbolic (30 Nov 2026, Frode): Floating shown as hyperbolic space,
    /// a Poincaré ball before the reader — the toolbar's last toggle.
    var hyperbolicRoom = false
    /// Hyperbolic being laid, in or out: the bar's icon turns meanwhile.
    var hyperbolicLoading = false
    /// Traversal (1 Dec 2026, Frode): Floating as a walk through the
    /// concepts — every defined concept on a wall, alphabetically; one
    /// chosen, it alone at the centre of a hyperbolic ball with the
    /// documents using it and the concepts they share. The bar's toggle
    /// after Hyperbolic; never on with it.
    var traversalRoom = false
    /// Traversal being laid, in or out.
    var traversalLoading = false
    /// A name to traverse from (1 Dec 2026, Frode: "easy to get into this
    /// mode from different places") — the selection sphere's Traverse, a
    /// concept's own sphere: the room answers it by standing in Traversal
    /// with that name alone at the centre, whether a defined concept or a
    /// Wikipedia entry.
    var traversalRequest: String?

    /// The series Traversal would stand in from a reading: the reading's
    /// own volume's series, else the room's, else the first on the shelf.
    func traversalSeriesID(forDocID docID: String?) -> String? {
        if let docID {
            let volumeID = BoundVolume.split(articleDocID: docID)?.volume ?? docID
            if let record = epubRecords.first(where: { $0.id == volumeID }),
               let series = boundVolume(for: record)?.series?.id,
               seriesVolumes(series).count >= 2 {
                return series
            }
        }
        if let open = openSeriesID ?? openVolume.flatMap({ boundVolume(for: $0)?.series?.id }),
           seriesVolumes(open).count >= 2 {
            return open
        }
        return seriesVenues.first.flatMap { seriesID(forVenue: $0) }
    }

    /// Traverse from a name: Traversal turned on (if it is not) in the
    /// series the reading belongs to, the name at its centre.
    func traverse(_ name: String, fromDocID docID: String?) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let seriesID = traversalSeriesID(forDocID: docID) else { return }
        traversalRequest = name
        if !(traversalRoom && openSeriesID == seriesID && hallwayStyle == .floating) {
            setTraversal(true, seriesID: seriesID)
        }
    }
    /// Whether the room (the immersive space) stands (1 Dec 2026, Frode):
    /// leaving the app — for the Mac's virtual display, say — closes it,
    /// and coming back restores only the windows, the toolbar among them.
    var roomIsOpen = false
    /// Asked for and not yet standing, so it is never asked for twice.
    var roomOpening = false
    /// Show Hidden (1 Dec 2026, Frode): on, what was put away with Hide This
    /// stands again; off, it is not seen at all — not even its shadow.
    var showHidden = false
    /// The room and style Hyperbolic was turned on from, to go back to.
    private var roomBeforeHyperbolic: (venue: String?, style: HallwayStyle)?

    /// Hyperbolic on: the series as Floating, the room it left kept. Off:
    /// back to that room as it stood — a volume, All, or Floating itself.
    /// Opens the room unless it stands or is already being opened.
    func openRoom(with openImmersiveSpace: OpenImmersiveSpaceAction) async {
        guard !roomIsOpen, !roomOpening else { return }
        roomOpening = true
        defer { roomOpening = false }
        if case .opened = await openImmersiveSpace(id: "arms") { roomIsOpen = true }
    }

    func setHyperbolic(_ on: Bool, seriesID: String?) {
        if on {
            guard let seriesID, !hyperbolicLoading else { return }
            // "Forming Hyperbolic" on the bar before any of the work (1 Dec
            // 2026, Frode): laying the room holds the main thread, so the
            // word is drawn first and the room laid a moment after.
            withAnimation(nil) { hyperbolicLoading = true }
            Task { @MainActor in
                // Long enough for the bar to draw it and the headset to
                // show it before the main thread is held.
                try? await Task.sleep(for: .milliseconds(250))
                if !(openSeriesID != nil && hallwayStyle == .floating) {
                    roomBeforeHyperbolic = (openJournalVenue, hallwayStyle)
                    openSeries(seriesID, style: .floating)
                }
                // Already on, no change for the room to answer: nothing
                // else would put the word away.
                if hyperbolicRoom { hyperbolicLoading = false }
                // Traversal gives way, the room it left kept for both.
                traversalRoom = false
                hyperbolicRoom = true
            }
        } else {
            hyperbolicRoom = false
            guard !traversalRoom, let before = roomBeforeHyperbolic else { return }
            roomBeforeHyperbolic = nil
            hallwayStyle = before.style
            if openJournalVenue != before.venue {
                openJournalVenue = before.venue
            } else {
                volumeStamp += 1
            }
        }
    }

    /// Traversal on: the series as Floating, the room it left kept (the
    /// same way home as Hyperbolic's — one of the two stands at a time).
    /// Off: back to that room as it stood.
    func setTraversal(_ on: Bool, seriesID: String?) {
        if on {
            guard let seriesID, !traversalLoading else { return }
            withAnimation(nil) { traversalLoading = true }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                if !(openSeriesID != nil && hallwayStyle == .floating) {
                    roomBeforeHyperbolic = (openJournalVenue, hallwayStyle)
                    openSeries(seriesID, style: .floating)
                } else if openSeriesID != seriesID {
                    // Asked from another series' reading: that series,
                    // still Floating, the way home kept.
                    openSeries(seriesID, style: .floating)
                }
                if traversalRoom { traversalLoading = false }
                hyperbolicRoom = false
                traversalRoom = true
            }
        } else {
            traversalRoom = false
            guard !hyperbolicRoom else { return }
            setHyperbolic(false, seriesID: seriesID)
        }
    }
    /// Kept across launches — except the experimental Floating (30 Nov
    /// 2026, Frode): the room always opens in its ordinary hallway, and
    /// Floating and Hyperbolic only ever stand when asked for.
    var hallwayStyle = HallwayStyle(rawValue: UserDefaults.standard.string(forKey: "visionHallwayStyle") ?? "")
        .flatMap { $0 == .floating ? nil : $0 } ?? .standard {
        didSet { UserDefaults.standard.set(hallwayStyle.rawValue, forKey: "visionHallwayStyle") }
    }
    /// The look the room's papers wear: Shapes' choice, except in the
    /// FoT '26 hallway, which stands in Fast plates.
    var roomCardLook: CardLook {
        openSeriesID != nil && hallwayStyle == .fot26 ? .fast : cardLook
    }

    /// The corpus record for these cards, with each piece's id in the
    /// room — nil when the Mac has published none for them.
    func roomCorpus(for docIDs: [String]) -> (corpus: CorpusRelations.Corpus, docOfPiece: [String: String])? {
        var folderOfRecord: [String: String] = [:]
        for record in epubRecords { folderOfRecord[record.id] = record.folder }
        var docOfPiece: [String: String] = [:]
        var corpusID: String?
        for id in docIDs {
            guard let piece = pieceKey(forDocID: id, folders: folderOfRecord) else { continue }
            if corpusID == nil { corpusID = corpusOfPiece[piece] }
            docOfPiece[piece] = id
        }
        guard let corpusID, let corpus = corpusRelations?.corpora[corpusID] else { return nil }
        return (corpus, docOfPiece)
    }
    /// Whether every article card stands selected — Select All then
    /// reads Deselect All.
    var allArticlesSelected = false

    /// The bound volume a venue names, when the venue is a volume's room.
    func volumeRecord(forVenue venue: String?) -> EPUBRecord? {
        guard let venue, venue.hasPrefix(Self.volumeVenuePrefix) else { return nil }
        let id = String(venue.dropFirst(Self.volumeVenuePrefix.count))
        return epubRecords.first { $0.id == id }
    }

    /// The volume whose room stands, when one does.
    var openVolume: EPUBRecord? { volumeRecord(forVenue: openJournalVenue) }

    /// Every bound volume's room, by title — listed with the journals,
    /// since a volume of articles is read as a proceedings is.
    var volumeVenues: [String] {
        epubRecords.filter { boundVolume(for: $0) != nil }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map { Self.volumeVenuePrefix + $0.id }
    }

    /// A room's name as people read it: a volume's title, a series' name,
    /// else the venue.
    func venueTitle(_ venue: String) -> String {
        if let volume = volumeRecord(forVenue: venue) { return volume.title }
        if let alone = aloneRecord(forVenue: venue) { return alone.title }
        if let seriesID = seriesID(forVenue: venue),
           let first = seriesVolumes(seriesID).first,
           let series = boundVolume(for: first)?.series {
            return series.name.isEmpty ? first.title : series.name
        }
        return venue
    }

    // MARK: A series' hallway

    /// The room every volume of one series stands in at once (binding
    /// `series.id`): each volume's articles a wall of their own, the
    /// walls one behind another, so the series reads as its progression.
    static let seriesVenuePrefix = "series:"

    func seriesID(forVenue venue: String?) -> String? {
        guard let venue, venue.hasPrefix(Self.seriesVenuePrefix) else { return nil }
        return String(venue.dropFirst(Self.seriesVenuePrefix.count))
    }

    /// The series whose hallway stands, when one does.
    var openSeriesID: String? { seriesID(forVenue: openJournalVenue) }

    /// Whether the room is a volume's or a series' — either carries the
    /// volume bar, its zones, Kind and Similar.
    var isVolumeRoom: Bool { openVolume != nil || openSeriesID != nil }

    /// A series' volumes on the shelf, in the series' own order (its
    /// volume numbers, then dates, then titles).
    /// A volume sent more than once (Author's letters keep every send)
    /// stands once: the newest edition by its package's modified stamp.
    func seriesVolumes(_ seriesID: String) -> [EPUBRecord] {
        var newest: [Int: (record: EPUBRecord, modified: Date)] = [:]
        var unnumbered: [(EPUBRecord, Int?)] = []
        for record in epubRecords {
            guard let bound = boundVolume(for: record), bound.series?.id == seriesID else { continue }
            guard let volume = bound.series?.volume else { unnumbered.append((record, nil)); continue }
            let modified = packageModified(record)
            if let held = newest[volume], held.modified >= modified { continue }
            newest[volume] = (record, modified)
        }
        return (newest.map { ($0.value.record, Optional($0.key)) } + unnumbered)
            .sorted { a, b in
                if a.1 != b.1 { return (a.1 ?? Int.max) < (b.1 ?? Int.max) }
                if a.0.dateISO != b.0.dateISO { return (a.0.dateISO ?? "") < (b.0.dateISO ?? "") }
                return a.0.title.localizedCaseInsensitiveCompare(b.0.title) == .orderedAscending
            }
            .map(\.0)
    }

    /// When a book's package was last made: its stored .epub's file date
    /// (the copy keeps the source's), remembered per folder.
    private func packageModified(_ record: EPUBRecord) -> Date {
        if let known = packageModifiedDates[record.folder] { return known }
        let stored = Self.epubsRoot.appendingPathComponent(record.folder + ".epub")
        let date = (try? stored.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? record.openedAt
        packageModifiedDates[record.folder] = date
        return date
    }
    @ObservationIgnored private var packageModifiedDates: [String: Date] = [:]

    /// Every series with two or more volumes on the shelf — listed first
    /// among the rooms, since it is where a series is best begun.
    var seriesVenues: [String] {
        var seen = Set<String>()
        let ids = epubRecords.compactMap { boundVolume(for: $0)?.series?.id }
            .filter { seen.insert($0).inserted }
        return ids.filter { seriesVolumes($0).count >= 2 }
            .map { Self.seriesVenuePrefix + $0 }
    }

    /// The series' hallway takes the room.
    func openSeries(_ seriesID: String) {
        let venue = Self.seriesVenuePrefix + seriesID
        guard openJournalVenue != venue else { return }
        if !isVolumeRoom { venueBeforeArticles = openJournalVenue }
        openJournalVenue = venue
    }

    /// The series' hallway in the given style — restanding it at once
    /// when only the style changed.
    func openSeries(_ seriesID: String, style: HallwayStyle) {
        // Another hallway chosen: Hyperbolic goes off with Floating.
        if style != .floating { hyperbolicRoom = false; traversalRoom = false; roomBeforeHyperbolic = nil }
        let restyled = hallwayStyle != style
        hallwayStyle = style
        if openSeriesID == seriesID {
            if restyled { volumeStamp += 1 }
        } else {
            openSeries(seriesID)
        }
    }

    /// Every piece the room's volume (or series) holds, by the id it reads
    /// under — what the Hallway's zones and labels are read from.
    func roomPieceIndex() -> [String: BoundVolume.Article] {
        if let volume = openVolume { return pieceIndex(of: volume) }
        guard let seriesID = openSeriesID else { return [:] }
        return seriesVolumes(seriesID).reduce(into: [:]) { index, volume in
            index.merge(pieceIndex(of: volume)) { first, _ in first }
        }
    }

    /// Each book's binding, read once from its unpacked package (nil
    /// remembered too: a book that declares none is not asked again).
    /// Cleared when the shelf is re-read.
    @ObservationIgnored private var boundVolumes: [String: BoundVolume?] = [:]
    /// The articles cut out of their volumes, by article id.
    @ObservationIgnored private var articleDocCache: [String: LiquidDoc] = [:]
    /// What the Mac's Build Article Metadata learned of each article
    /// (abstracts, keywords, Defined Concepts), by book folder then work
    /// id — read from the community folder, laid under each binding.
    @ObservationIgnored private var articleMetadata: [String: [String: ArticleMetadata.Entry]] = [:]
    @ObservationIgnored private var articleMetadataModified: Date?

    /// A newer record from the Mac: every volume is read again with it.
    func adoptArticleMetadata(_ file: ArticleMetadata.File) {
        guard file.modified != articleMetadataModified else { return }
        articleMetadataModified = file.modified
        articleMetadata = file.volumes
        forgetBoundVolumes()
        volumeStamp += 1
        // The assistant's index re-reads the abstracts and concepts.
        if isVolumeRoom { prepareSeriesIndex() }
    }

    /// The corpus relations the Mac published, and by piece key the
    /// corpus each piece belongs to.
    @ObservationIgnored private(set) var corpusRelations: CorpusRelations.File?
    @ObservationIgnored private var corpusOfPiece: [String: String] = [:]

    /// A newer record from the Mac: the rooms read their citations again.
    // MARK: Defined Concepts on the headset (2 Nov 2026)

    /// The library's concepts, as the room's Concepts menu lists them.
    struct LibraryTerm: Identifiable, Hashable {
        let id: String
        let term: String
        let definition: String
        /// Author's kind for a document's concept — concept, person,
        /// artifact, location, institution, event (15 Nov 2026).
        var kind: String? = nil
        /// Every other name the library's concept has gone by, normalised
        /// (29 Nov 2026) — selected words naming any of them name it.
        var names: [String] = []
    }
    private(set) var libraryTerms: [LibraryTerm] = []
    /// The concept the editor opens with: its term and definition.
    var conceptDraft: (term: String, definition: String)?
    /// What the last import did, in a line.
    var conceptsMessage: String?

    /// The Defined Concepts library the headset keeps: the same open
    /// folder of JSON the Mac and Author use (ConceptLibraryStore), in the
    /// community folder's "Defined Concepts" — so every device that shares
    /// the folder shares the concepts. The Mac's Concept Library reads it
    /// once pointed at that folder.
    private var conceptRoot: URL? {
        index.folderURL?.appendingPathComponent(
            librarySettings?.conceptsFolder ?? OrigamiLibrarySettings.defaultConceptsFolder, isDirectory: true)
    }

    /// The room's categories in colour, as the Mac set them (the defaults
    /// until it has) — shown on every card as small rectangles.
    private(set) var tags: OrigamiTags = .defaults
    /// How many papers in the room carry each category, by its colour —
    /// published by the room for the colour key.
    var roomTagCounts: [String: Int] = [:]

    /// Authors' faces by name key (first and last, folded) → a local file,
    /// gathered on the Mac from its People, Author and Knowledge Space
    /// (2 Nov 2026). Cards wear these in place of the names.
    private(set) var portraitPaths: [String: String] = [:]

    /// The key a name's face is found under: the first of its aliases the
    /// Mac has a face for, else its first alias's (18 Nov 2026).
    func portraitKey(for name: String) -> String {
        let keys = OrigamiPortraits.keys(name)
        return keys.first { portraitPaths[$0] != nil } ?? keys.first ?? ""
    }

    func adoptPortraits(_ faces: [String: String]) {
        guard faces != portraitPaths else { return }
        portraitPaths = faces
        volumeStamp += 1
    }

    /// The paper's authors, each with a face when one is known.
    func authorFaces(_ names: [String]) -> [EPUBMapItem.AuthorFace] {
        let faces = names.map { EPUBMapItem.AuthorFace(name: $0, path: portraitPaths[OrigamiPortraits.key($0)]) }
        return faces.contains { $0.path != nil } ? faces : []
    }

    /// Copies each face the index names into Caches/Portraits.
    ///
    /// Named by the index's source hash AND the shared file's own size and
    /// date (16 Nov 2026, Frode: Mark Anderson stood as a football player,
    /// not his cartoon). iCloud can bring the new index before the new
    /// picture: named by the hash alone, the old picture was copied under
    /// the new name and kept for good. Now a picture that arrives later is
    /// a new name, copied again. Read coordinated, and fetched first when
    /// iCloud has not brought it down; a copy that has been replaced goes.
    nonisolated static func cachePortraits(_ portraits: OrigamiPortraits, from folder: URL) -> [String: String] {
        let fm = FileManager.default
        guard let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return [:] }
        let local = caches.appendingPathComponent("Portraits", isDirectory: true)
        try? fm.createDirectory(at: local, withIntermediateDirectories: true)
        var faces: [String: String] = [:]
        var kept = Set<String>()
        for entry in portraits.people {
            let source = folder.appendingPathComponent(entry.file)
            let values = try? source.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey,
                                                              .ubiquitousItemDownloadingStatusKey])
            if let status = values?.ubiquitousItemDownloadingStatus, status != .current {
                // Not here yet, or out of date: asked for, and read next time.
                try? fm.startDownloadingUbiquitousItem(at: source)
                if status == .notDownloaded { continue }
            }
            let size = values?.fileSize ?? 0
            let stamp = Int(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)
            let name = "\(entry.sourceHash)-\(size)-\(stamp).png"
            let target = local.appendingPathComponent(name)
            if !fm.fileExists(atPath: target.path) {
                var data: Data?
                var failure: NSError?
                NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &failure) { url in
                    data = try? Data(contentsOf: url)
                }
                guard let data, !data.isEmpty else { continue }
                try? data.write(to: target, options: .atomic)
            }
            faces[entry.key] = target.path
            kept.insert(name)
        }
        // Copies no face uses any more (an older picture, a removed person).
        for file in (try? fm.contentsOfDirectory(atPath: local.path)) ?? [] where !kept.contains(file) {
            try? fm.removeItem(at: local.appendingPathComponent(file))
        }
        return faces
    }

    /// The colours chosen on the colour key: each stands in the room as its
    /// category's name, a line from it to every paper wearing the colour.
    var chosenTagColors: Set<String> = [] {
        didSet { if chosenTagColors != oldValue { volumeStamp += 1 } }
    }
    /// Colours dragged out of the colour key, by where the hand let go (in
    /// the room's metres) — taken up by the Hallway's next reload.
    var tagDrops: [String: SIMD3<Float>] = [:]
    /// The colour key's Clear Lines: let go of every colour marker in the
    /// room (so no lines), leaving the markers where they stand.
    var clearTagLines = false

    func clearColourLines() {
        clearTagLines = true
        volumeStamp += 1
    }

    /// Clear Labels (9 Nov 2026): the labels the reader put into the room
    /// taken out of it — every colour marker and every keyword or concept
    /// brought in — and their lines with them. The Sculpture's own group
    /// names stay: they are the room's shape, not things put into it.
    var hasSpaceLabels: Bool { !chosenTagColors.isEmpty || !roomKeywords.isEmpty }

    func clearSpaceLabels() {
        tagDrops = [:]
        chosenTagColors = []
        if let venue = openJournalVenue { spaceKeywords[venue] = [] }
        volumeStamp += 1
    }

    func dropTagColor(_ hex: String, at point: SIMD3<Float>) {
        tagDrops[hex] = point
        if chosenTagColors.contains(hex) { volumeStamp += 1 } else { chosenTagColors.insert(hex) }
    }

    func adoptTags(_ file: OrigamiTags) {
        guard file != tags else { return }
        tags = file
        volumeStamp += 1
    }

    /// A paper's categories, as colours: its keywords (the piece's own and
    /// the Mac's metadata), its title and its abstract, read against the
    /// tags' words.
    func tagColors(forDocID id: String, title: String) -> [String] {
        // The colours the writer's app gave it (3 Nov 2026, a work's or a
        // book's `cover`), when it gave any; the tags' own match otherwise.
        if let piece = piece(forDocID: id), !piece.coverColors.isEmpty { return piece.coverColors }
        if piece(forDocID: id) == nil, let colors = documentCover(forDocID: id)?.colors, !colors.isEmpty { return colors }
        let keywords: [String]
        let abstract: String
        if let piece = piece(forDocID: id) {
            keywords = piece.keywords
            abstract = piece.abstract ?? ""
        } else if let doc = document(id) {
            keywords = doc.keywords
            abstract = doc.abstract ?? ""
        } else {
            keywords = []
            abstract = ""
        }
        let matched = tags.matching(keywords: keywords, title: title, abstract: abstract).map(\.color)
        guard matched.isEmpty, let chosen = piece(forDocID: id)?.chosenTagIDs, !chosen.isEmpty else { return matched }
        // None of the tags' words: the tags the Mac's model chose for it
        // (4 Nov 2026), in their current colours — so no paper goes grey.
        return tags.tags.filter { $0.isOn && chosen.contains($0.id) }.map(\.color)
    }

    /// A book read whole: its own cover (3 Nov 2026), read once from its
    /// unpacked folder and kept.
    @ObservationIgnored private var documentCovers: [String: (image: String?, colors: [String])?] = [:]

    func documentCover(forDocID id: String) -> (image: String?, colors: [String])? {
        if let known = documentCovers[id] { return known }
        guard let record = epubRecords.first(where: { $0.id == id }) else { return nil }
        let folder = Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
        let found = BoundVolume.documentCover(inUnpackedFolder: folder)
        documentCovers[id] = .some(found)
        return found
    }

    /// The library's locations as the Mac set them, read from the
    /// community folder — nil until the Mac has written them.
    private(set) var librarySettings: OrigamiLibrarySettings?

    func adoptLibrarySettings(_ settings: OrigamiLibrarySettings) {
        guard settings != librarySettings else { return }
        librarySettings = settings
        reloadConcepts()
    }

    private func withConceptStore<T>(_ body: (ConceptLibraryStore) throws -> T) rethrows -> T? {
        guard let folder = index.folderURL, let root = conceptRoot else { return nil }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        return try body(ConceptLibraryStore(root: root))
    }

    func reloadConcepts() {
        let terms = withConceptStore { store in
            store.readAll().records.filter { !$0.isDeleted && !$0.headTerm.isEmpty }
                .map { LibraryTerm(id: $0.id, term: $0.headTerm, definition: $0.headDefinition, names: $0.terms) }
                .sorted { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }
        } ?? []
        if terms != libraryTerms { libraryTerms = terms }
    }

    /// A concept made or brought in: a new one, or a new version of the
    /// one already holding the term — the same words again change nothing.
    @discardableResult
    func defineConcept(term: String, definition: String, tags: [String] = [],
                       sourceID: String? = nil, origin: String? = nil) -> Bool {
        let draft = ConceptDraft(term: term.trimmingCharacters(in: .whitespacesAndNewlines),
                                 definition: definition.trimmingCharacters(in: .whitespacesAndNewlines),
                                 tags: tags, originDocumentName: origin, sourceID: sourceID)
        guard draft.isPublishable else { return false }
        let made = (try? withConceptStore { store -> Bool in
            store.noteLibrary(app: "Reader")
            let all = store.readAll().records
            let existing = draft.sourceID.flatMap { id in all.first { $0.id == id } }
                ?? all.first { !$0.isDeleted && ConceptTerm.normalise($0.headTerm) == draft.normalisedTerm }
            if let existing {
                guard existing.headDefinition != draft.definition, !draft.definition.isEmpty else { return false }
                _ = try store.append(to: existing.id) { sequence in
                    ConceptEvent(kind: .version, parentID: existing.head?.id, device: "Vision Pro",
                                 sequence: sequence, term: draft.term, definition: draft.definition,
                                 tags: draft.tags.isEmpty ? ["concept"] : draft.tags,
                                 originDocumentName: draft.originDocumentName)
                }
            } else {
                _ = try store.append(to: draft.sourceID ?? UUID().uuidString) { sequence in
                    ConceptEvent(kind: .version, device: "Vision Pro", sequence: sequence,
                                 term: draft.term, definition: draft.definition,
                                 tags: draft.tags.isEmpty ? ["concept"] : draft.tags,
                                 originDocumentName: draft.originDocumentName)
                }
            }
            return true
        }) ?? false
        reloadConcepts()
        return made == true
    }

    /// The Defined Concepts the open room's documents carry themselves
    /// (15 Nov 2026, Frode): each EPUB's own glossary — a bound volume's
    /// read once for all its articles — and the concepts the Mac found in
    /// each article, by name, the first definition kept. Shown in the
    /// Concepts menu whether or not the library holds them.
    private(set) var roomTerms: [LibraryTerm] = []

    func reloadRoomConcepts() {
        guard let venue = openJournalVenue else {
            if !roomTerms.isEmpty { roomTerms = [] }
            return
        }
        var byName: [String: LibraryTerm] = [:]
        func add(_ name: String, _ definition: String, kind: String?) {
            let term = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, kind != "heading" else { return }
            let key = ConceptTerm.normalise(term)
            let known = byName[key]
            byName[key] = LibraryTerm(
                id: "doc:" + key, term: known?.term ?? term,
                definition: (known?.definition.isEmpty ?? true) ? definition : known!.definition,
                kind: known?.kind ?? kind)
        }
        var docIDs: [String] = []
        for record in records(inVenue: venue) {
            let docID = BoundVolume.split(articleDocID: record.id)?.volume ?? record.id
            if !docIDs.contains(docID) { docIDs.append(docID) }
            for name in piece(forDocID: record.id)?.definedConcepts ?? [] { add(name, "", kind: nil) }
        }
        for id in docIDs {
            // The book's own Visual-Meta, read from its unpacked folder
            // (15 Nov 2026): the headset's loaded document did not carry
            // the concepts, so the menu stood empty for Author's books.
            if let record = epubRecords.first(where: { $0.id == id }) {
                let folder = Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
                if let data = OrigamiEPUBImporter.recordData(inUnpackedFolder: folder,
                                                             properties: "origami:visual-meta",
                                                             fileName: "visual-meta.json"),
                   let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   let concepts = object["concepts"] as? [[String: Any]] {
                    for concept in concepts {
                        guard let name = concept["name"] as? String else { continue }
                        add(name, concept["description"] as? String ?? "",
                            kind: (concept["tag"] as? String).flatMap { $0.isEmpty ? nil : $0 })
                    }
                }
            }
            for concept in index.byID[id]?.doc.concepts ?? [] {
                add(concept.name, concept.userDefinition ?? concept.description, kind: concept.tag)
            }
        }
        let terms = byName.values.sorted { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }
        if terms != roomTerms { roomTerms = terms }
    }

    /// A concept kind as the menus name it.
    static func conceptKindTitle(_ kind: String) -> String {
        switch kind {
        case "concept": "Concepts"
        case "person": "People"
        case "artifact": "Artifacts"
        case "location": "Locations"
        case "institution": "Institutions"
        case "event": "Events"
        default: kind.capitalized
        }
    }

    /// The kinds the room's own concepts come in, each with how many —
    /// for Select ▸ By Concept Kind.
    var roomConceptKinds: [(kind: String, count: Int)] {
        Dictionary(grouping: roomTerms.compactMap(\.kind), by: { $0 })
            .map { (kind: $0.key, count: $0.value.count) }
            .sorted { $0.kind < $1.kind }
    }

    /// The document's own concepts one paper's text mentions (15 Nov
    /// 2026): its title and every paragraph, read once per paper and kept
    /// until the room's concepts change. For the pills its silver sphere
    /// shows round the card.
    @ObservationIgnored private var mentionedConcepts: [String: (count: Int, terms: [LibraryTerm])] = [:]

    func concepts(mentionedIn docID: String) -> [LibraryTerm] {
        if let known = mentionedConcepts[docID], known.count == roomTerms.count { return known.terms }
        var text = (record(forDocID: docID)?.title ?? "").lowercased()
        if let doc = document(docID) {
            text += "\n" + (doc.body ?? []).map(\.text).joined(separator: "\n").lowercased()
        }
        let defined = Set((piece(forDocID: docID)?.definedConcepts ?? []).map { $0.lowercased() })
        // The paper's own authors are not among its concepts (16 Nov 2026,
        // Frode): their names stand on the card already, to pull out from.
        let record = record(forDocID: docID)
        let authors = Set(((record?.authors ?? []) + [record?.author ?? ""])
            .flatMap { $0.components(separatedBy: " \u{00B7} ") }
            .map(OrigamiPortraits.key).filter { !$0.isEmpty })
        let terms = roomTerms.filter { term in
            let needle = term.term.lowercased()
            guard !authors.contains(OrigamiPortraits.key(term.term)) else { return false }
            return needle.count > 1 && (defined.contains(needle) || text.contains(needle))
        }
        mentionedConcepts[docID] = (roomTerms.count, terms)
        return terms
    }

    /// A concept's kind colour, as Author and Knowledge Space paint it.
    func conceptKindColour(_ name: String) -> Color? {
        let key = ConceptTerm.normalise(name)
        guard let kind = roomTerms.first(where: { ConceptTerm.normalise($0.term) == key })?.kind,
              let known = ConceptKind(fileKey: kind) else { return nil }
        let colour = known.defaultColour
        return Color(red: colour.red, green: colour.green, blue: colour.blue)
    }

    /// The kind the room's concepts file this name under, if any.
    func conceptKind(of name: String) -> ConceptKind? {
        let key = ConceptTerm.normalise(name)
        return roomTerms.first(where: { ConceptTerm.normalise($0.term) == key })?.kind.flatMap(ConceptKind.init(fileKey:))
    }

    /// Whether the room's concepts file this name as a person.
    func conceptIsPerson(_ name: String) -> Bool {
        let key = ConceptTerm.normalise(name)
        guard let kind = roomTerms.first(where: { ConceptTerm.normalise($0.term) == key })?.kind else { return false }
        return ConceptKind(fileKey: kind) == .person
    }

    /// The room's articles whose text names any of these words — Select
    /// by a concept kind (15 Nov 2026).
    func roomArticleIDs(mentioningAnyOf names: [String]) -> Set<String> {
        guard let venue = openJournalVenue else { return [] }
        let needles = names.map { $0.lowercased() }.filter { $0.count > 1 }
        guard !needles.isEmpty else { return [] }
        var matches: Set<String> = []
        for record in records(inVenue: venue) {
            let title = record.title.lowercased()
            if needles.contains(where: title.contains) { matches.insert(record.id); continue }
            guard let doc = document(record.id) else { continue }
            if (doc.body ?? []).contains(where: { paragraph in
                let text = paragraph.text.lowercased()
                return needles.contains(where: text.contains)
            }) {
                matches.insert(record.id)
            }
        }
        return matches
    }

    /// The library read again from the community folder. Knowledge Space's
    /// concepts come through the Mac, which reads its folder and mirrors the
    /// library here (9 Nov 2026) — nothing to choose on the headset.
    func refreshConcepts() {
        if let folder = index.folderURL, let settings = OrigamiLibrarySettings.read(from: folder) {
            adoptLibrarySettings(settings)
        }
        reloadConcepts()
        reloadRoomConcepts()
        let count = libraryTerms.count
        let source = librarySettings.map { " \u{2014} kept by \($0.setBy), Knowledge Space\u{2019}s included" } ?? ""
        conceptsMessage = "\(count) concept\(count == 1 ? "" : "s") in the library\(source)."
    }

    // MARK: Relations from selected words (2 Nov 2026)

    /// The words selected in each open reading, with the paragraph they
    /// stand in — published by the reader, read by the room.
    struct SelectedWords: Equatable {
        let text: String
        let paragraphID: String?
    }
    var readerSelectedWords: [String: SelectedWords] = [:]

    /// What a reading's selected words connect to in the room, worked out
    /// by the Hallway: each relation with the cards it reaches.
    struct SelectionRelation: Identifiable, Hashable {
        let title: String
        let ids: [String]
        let isAI: Bool
        /// Still being measured (Says something similar).
        var pending = false
        var id: String { title }
    }
    var selectionRelations: [String: [SelectionRelation]] = [:]

    /// A selection relation chosen from a reading's sphere: Connects
    /// (lines) or Show Only (lines, every other card away); nil title
    /// clears it.
    struct SelectionRelationRequest: Equatable {
        let docID: String
        let title: String?
        let only: Bool
        let id = UUID()
    }
    var selectionRelationRequest: SelectionRelationRequest?

    /// The selection relation standing now, for the sphere to check.
    struct LitSelectionRelation: Equatable {
        let docID: String
        let title: String
        let only: Bool
    }
    var litSelectionRelation: LitSelectionRelation?

    // MARK: Stances: confirmed or severed here, at the end of each line

    /// The reader's decisions on stances, as the shared file holds them
    /// and as just made on this headset.
    @ObservationIgnored private(set) var stanceDecisions: [String: CorpusRelations.StanceReviews.Decision] = [:]

    /// A stance as the room stands it: proposed, confirmed — or severed,
    /// which takes it out of the room.
    func effectiveReview(_ stance: CorpusRelations.Stance) -> String? {
        stance.id.flatMap { stanceDecisions[$0]?.decision } ?? stance.review
    }

    /// The file's decisions taken in, a newer one made here kept.
    func adoptStanceReviews(_ reviews: CorpusRelations.StanceReviews) {
        stanceDecisions.merge(reviews.decisions) { here, there in here.at >= there.at ? here : there }
    }

    /// What the mark at a line's end shows for one stance between two cards.
    struct StanceMarkInfo: Hashable {
        let stanceID: String
        let title: String
        let confirmed: Bool
        /// The chosen card is the source: the line runs from it outward.
        let outward: Bool
        let sourceQuote: String?
        let targetQuote: String?
        let rationale: String?
        /// Set by the room: the mark stands on the card's left edge.
        var onLeft = false
        /// A stance runs one way; most relations read the same both ways.
        var directed = true
        /// Inferred by a model (a stance, Similar…): AI until confirmed.
        var isAI = true
    }

    /// The relations a model inferred, whose marks wear AI until confirmed.
    static let inferredRelationTitles: Set<String> = ["Similar to", "Same meaning group", "Says something similar"]

    /// The stance of the given kind between two cards in the room, either
    /// way round, unless it was severed.
    func stanceMark(from chosen: String, to other: String, title: String) -> StanceMarkInfo? {
        guard let a = pieceKey(forDocID: chosen), let b = pieceKey(forDocID: other),
              let corpusID = corpusOfPiece[a], let corpus = corpusRelations?.corpora[corpusID] else { return nil }
        guard let stance = (corpus.stances ?? []).first(where: { stance in
            stance.title == title && effectiveReview(stance) != "rejected"
                && ((stance.from == a && stance.to == b) || (stance.from == b && stance.to == a))
        }), let id = stance.id else { return nil }
        return StanceMarkInfo(
            stanceID: id, title: title, confirmed: effectiveReview(stance) == "confirmed",
            outward: stance.from == a,
            sourceQuote: stance.evidence?.first { $0.role == "source" }?.quote,
            targetQuote: stance.evidence?.first { $0.role == "target" }?.quote,
            rationale: stance.point)
    }

    /// Any relation between two cards — not a stance — confirmed or
    /// severed by the reader: one decision per pair and relation, kept in
    /// the same shared file as the stances', under an id of its own made
    /// from the pair's piece keys (folder-based, so every device agrees)
    /// and the relation's name. Order-free: a relation reads the same
    /// from either card.
    func edgeID(from a: String, to b: String, title: String) -> String {
        let one = pieceKey(forDocID: a) ?? a
        let two = pieceKey(forDocID: b) ?? b
        let pair = [one, two].sorted()
        return "edge-" + CorpusRelations.Stance.stableID(from: pair[0], to: pair[1], type: title)
            .dropFirst("stance-".count)
    }

    func isSevered(from a: String, to b: String, title: String) -> Bool {
        stanceDecisions[edgeID(from: a, to: b, title: title)]?.decision == "rejected"
    }

    /// The mark at a line's end for a relation that is not a stance.
    func edgeMark(from chosen: String, to other: String, title: String) -> StanceMarkInfo? {
        let id = edgeID(from: chosen, to: other, title: title)
        let decision = stanceDecisions[id]?.decision
        guard decision != "rejected" else { return nil }
        return StanceMarkInfo(stanceID: id, title: title, confirmed: decision == "confirmed",
                              outward: true, sourceQuote: nil, targetQuote: nil, rationale: nil,
                              directed: false, isAI: Self.inferredRelationTitles.contains(title))
    }

    /// Confirm or sever a stance: kept here at once, and written to the
    /// shared decisions file for the Mac to fold into its record.
    func decideStance(_ id: String, _ decision: String) {
        let made = CorpusRelations.StanceReviews.Decision(decision: decision, at: .now, by: "headset")
        stanceDecisions[id] = made
        guard let folder = index.folderURL else { return }
        Task.detached(priority: .utility) {
            CorpusRelations.StanceReviews.record(made, for: id, in: folder)
        }
        volumeStamp += 1
    }

    func adoptCorpusRelations(_ file: CorpusRelations.File) {
        guard file.modified != corpusRelations?.modified else { return }
        corpusRelations = file
        corpusOfPiece = [:]
        for (id, corpus) in file.corpora {
            for key in corpus.pieces.keys { corpusOfPiece[key] = id }
        }
        volumeStamp += 1
    }

    /// The corpus record's key for a card: a volume's article as
    /// `folder#article`, a journal's paper (a book read whole) as
    /// `folder#whole`.
    func pieceKey(forDocID id: String, folders: [String: String]? = nil) -> String? {
        if let split = BoundVolume.split(articleDocID: id) {
            guard let folder = folders?[split.volume] ?? epubRecords.first(where: { $0.id == split.volume })?.folder
            else { return nil }
            return CorpusRelations.pieceKey(folder: folder, work: split.article)
        }
        guard let folder = folders?[id] ?? epubRecords.first(where: { $0.id == id })?.folder else { return nil }
        return CorpusRelations.pieceKey(folder: folder, work: CorpusRelations.wholeWork)
    }

    /// The card a corpus piece stands as in the room: the inverse of
    /// `pieceKey(forDocID:)`.
    func docID(forPiece piece: CorpusRelations.Piece) -> String? {
        guard let record = epubRecords.first(where: { $0.folder == piece.folder }) else { return nil }
        return piece.work == CorpusRelations.wholeWork
            ? record.id
            : BoundVolume.articleDocID(volume: record.id, article: piece.work)
    }

    /// What the corpus record says an article cites, each work with its
    /// key — nil when the record does not know the article, so the room
    /// falls back to the article's own references. A work that is one of
    /// the corpus's pieces comes back as that piece's id in the room.
    func corpusCitations(forDocID id: String)
        -> [(key: String, work: CorpusRelations.Work, pieceDocID: String?)]? {
        guard let piece = pieceKey(forDocID: id),
              let corpusID = corpusOfPiece[piece],
              let corpus = corpusRelations?.corpora[corpusID] else { return nil }
        return corpus.citations.filter { $0.from == piece }.compactMap { citation in
            guard let work = corpus.works[citation.to] else { return nil }
            var docID: String?
            if let target = work.inCorpus, target.hasPrefix(CorpusRelations.piecePrefix),
               let cited = corpus.pieces[String(target.dropFirst(CorpusRelations.piecePrefix.count))] {
                docID = self.docID(forPiece: cited)
            }
            return (citation.to, work, docID)
        }
    }

    /// The corpus record's relations of an article to its fellow pieces,
    /// each as the ids those pieces read under in the room: Shares
    /// Sources (a fact), Similar (by meaning — AI), and every stance type
    /// the record holds (Agrees, Contradicts…), the editor's rejected
    /// ones left out. Empty when the record does not know the article.
    func corpusRelated(forDocID id: String)
        -> [(title: String, ids: [String], isAI: Bool, outward: Bool)] {
        guard let piece = pieceKey(forDocID: id),
              let corpusID = corpusOfPiece[piece],
              let corpus = corpusRelations?.corpora[corpusID] else { return [] }
        var folderToRecord: [String: String] = [:]
        for record in epubRecords where folderToRecord[record.folder] == nil {
            folderToRecord[record.folder] = record.id
        }
        func docID(_ key: String) -> String? {
            guard let other = corpus.pieces[key], let record = folderToRecord[other.folder] else { return nil }
            return other.work == CorpusRelations.wholeWork
                ? record
                : BoundVolume.articleDocID(volume: record, article: other.work)
        }
        var related: [(title: String, ids: [String], isAI: Bool, outward: Bool)] = []
        let shares = (corpus.sharesSources[piece] ?? []).compactMap { docID($0.piece) }
        if !shares.isEmpty { related.append(("Shares Sources", shares, false, true)) }
        let similar = (corpus.similar?[piece] ?? []).compactMap { docID($0.piece) }
        if !similar.isEmpty { related.append(("Similar to", similar, true, true)) }
        // Stances read both ways: what this piece holds toward others, and
        // what others hold toward it ("Contradicted by" reads as Contradicts
        // either way — a disagreement is mutual on the wall).
        var byTitle: [String: (ids: [String], isAI: Bool)] = [:]
        var order: [String] = []
        // A severed stance has left the room; one not yet confirmed wears AI.
        for stance in corpus.stances ?? [] where effectiveReview(stance) != "rejected" {
            let other: String
            if stance.from == piece { other = stance.to }
            else if stance.to == piece { other = stance.from }
            else { continue }
            guard let otherID = docID(other) else { continue }
            if byTitle[stance.title] == nil { order.append(stance.title) }
            byTitle[stance.title, default: ([], false)].ids.append(otherID)
            if effectiveReview(stance) != "confirmed", stance.origin != "manual", stance.origin != "declared" {
                byTitle[stance.title]?.isAI = true
            }
        }
        for title in order {
            if let entry = byTitle[title] { related.append((title, entry.ids, entry.isAI, false)) }
        }
        return related
    }

    func boundVolume(for record: EPUBRecord) -> BoundVolume? {
        if let known = boundVolumes[record.folder] { return known }
        let volume = BoundVolume.read(inUnpackedFolder:
            Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true))?
            .correcting(kindCorrections[record.folder] ?? [:])
            .enriched(with: articleMetadata[record.folder] ?? [:])
        boundVolumes[record.folder] = volume
        return volume
    }

    /// Every piece of a volume, by the id it reads under in the room.
    func pieceIndex(of volume: EPUBRecord) -> [String: BoundVolume.Article] {
        guard let bound = boundVolume(for: volume) else { return [:] }
        return Dictionary(bound.articles.map {
            (BoundVolume.articleDocID(volume: volume.id, article: $0.id), $0)
        }, uniquingKeysWith: { first, _ in first })
    }

    /// The piece an article id names, as its volume reads (and the reader
    /// has corrected) it.
    func piece(forDocID id: String) -> BoundVolume.Article? {
        guard let split = BoundVolume.split(articleDocID: id),
              let volume = epubRecords.first(where: { $0.id == split.volume }) else { return nil }
        return boundVolume(for: volume)?.articles.first { $0.id == split.article }
    }

    /// Which of a volume's zones stand in its room — the volume bar's
    /// Show. Every zone stands until the reader puts one away; a room that
    /// is not a volume's shows everything.
    var shownZones: Set<BoundVolume.Zone> = VisionModel.loadShownZones() {
        didSet {
            UserDefaults.standard.set(shownZones.map(\.rawValue), forKey: Self.shownZonesKey)
        }
    }
    private static let shownZonesKey = "volumeShownZones"
    private static func loadShownZones() -> Set<BoundVolume.Zone> {
        guard let raw = UserDefaults.standard.stringArray(forKey: shownZonesKey) else {
            return Set(BoundVolume.Zone.allCases)
        }
        // Articles stand at every launch (19 Nov 2026, Frode): put away,
        // they come back the next time the room opens.
        return Set(raw.compactMap(BoundVolume.Zone.init(rawValue:))).union([.articles])
    }

    func showsZone(_ zone: BoundVolume.Zone) -> Bool {
        !isVolumeRoom || shownZones.contains(zone)
    }

    /// The bar's Presentations (16 Nov 2026, Frode): a volume's written-up
    /// talks shown or put away apart from its articles, though both stand
    /// on the wall. Shown unless put away.
    var presentationsShown = UserDefaults.standard.object(forKey: "volumePresentationsShown") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(presentationsShown, forKey: "volumePresentationsShown")
            volumeStamp += 1
        }
    }

    /// Whether a piece stands, by its zone — or, a presentation, by the
    /// bar's own Presentations.
    func showsPiece(_ docID: String, zone: BoundVolume.Zone) -> Bool {
        guard isVolumeRoom else { return true }
        if piece(forDocID: docID)?.kind == .presentation { return presentationsShown }
        return shownZones.contains(zone)
    }

    /// Whether the room's volume holds any presentations — the bar's
    /// Presentations is dimmed otherwise.
    var roomHasPresentations: Bool {
        guard isVolumeRoom, let venue = openJournalVenue else { return false }
        return records(inVenue: venue).contains { piece(forDocID: $0.id)?.kind == .presentation }
    }

    /// Bumped when a volume's reading of itself changes (a correction), so
    /// the room re-stands its cards.
    var volumeStamp = 0

    /// The reader's corrections to what a volume's pieces are, by folder
    /// then piece id — kept beside the annotations, so they travel the
    /// way notes do and survive a book unpacked again.
    @ObservationIgnored private var kindCorrections: [String: [String: BoundVolume.Kind]] =
        VisionModel.loadKindCorrections()
    private static var kindCorrectionsURL: URL {
        annotationsRoot.appendingPathComponent("piece-kinds.json")
    }
    private static func loadKindCorrections() -> [String: [String: BoundVolume.Kind]] {
        guard let data = try? Data(contentsOf: kindCorrectionsURL),
              let raw = try? JSONDecoder().decode([String: [String: BoundVolume.Kind]].self, from: data)
        else { return [:] }
        return raw
    }

    /// The reader says what a piece is: Article, Opening, Appendix…
    func setKind(_ kind: BoundVolume.Kind, forDocID id: String) {
        guard let split = BoundVolume.split(articleDocID: id),
              let volume = epubRecords.first(where: { $0.id == split.volume }) else { return }
        kindCorrections[volume.folder, default: [:]][split.article] = kind
        try? FileManager.default.createDirectory(at: Self.annotationsRoot,
                                                 withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(kindCorrections) {
            try? data.write(to: Self.kindCorrectionsURL, options: .atomic)
        }
        forgetBoundVolumes()
        volumeStamp += 1
    }

    /// Whether this id names a bound volume on the shelf.
    func isBoundVolume(_ id: String) -> Bool {
        guard let record = epubRecords.first(where: { $0.id == id }) else { return false }
        return boundVolume(for: record) != nil
    }

    /// A volume's pieces as shelf records: each reads from the volume's
    /// own unpack, its content document the article's own file.
    func articleRecords(of volume: EPUBRecord) -> [EPUBRecord] {
        guard let bound = boundVolume(for: volume) else { return [] }
        return bound.articles.map { article in
            EPUBRecord(id: BoundVolume.articleDocID(volume: volume.id, article: article.id),
                       title: article.title,
                       author: article.authors.isEmpty ? volume.title : article.byline,
                       authors: article.authors.isEmpty ? nil : article.authors,
                       dateISO: volume.dateISO, folder: volume.folder,
                       contentSubpath: article.file, openedAt: volume.openedAt,
                       publication: volume.title)
        }
    }

    /// The shelf record for any reading: a book's own, or an article's.
    func record(forDocID id: String) -> EPUBRecord? {
        if let record = epubRecords.first(where: { $0.id == id }) { return record }
        guard let split = BoundVolume.split(articleDocID: id),
              let volume = epubRecords.first(where: { $0.id == split.volume }) else { return nil }
        return articleRecords(of: volume).first { $0.id == id }
    }

    /// The structured document for any reading: the index's, or an
    /// article cut out of its volume's.
    func document(_ id: String) -> LiquidDoc? {
        if let doc = index.byID[id]?.doc { return doc }
        if let cached = articleDocCache[id] { return cached }
        guard let split = BoundVolume.split(articleDocID: id),
              let record = epubRecords.first(where: { $0.id == split.volume }),
              let volumeDoc = index.byID[split.volume]?.doc,
              let bound = boundVolume(for: record),
              let article = bound.articles.first(where: { $0.id == split.article })
        else { return nil }
        let doc = bound.document(for: article, in: volumeDoc)
        articleDocCache[id] = doc
        return doc
    }

    /// The address an annotation files under: an article's notes are its
    /// volume's (the paragraphs are the same), so a note made reading
    /// one article shows reading the whole book, and the reverse.
    nonisolated static func annotationAddress(_ address: String) -> String {
        BoundVolume.split(articleDocID: address)?.volume ?? address
    }

    /// The volume's articles take the room.
    func openArticles(of record: EPUBRecord) {
        guard boundVolume(for: record) != nil else { return }
        let venue = Self.volumeVenuePrefix + record.id
        guard openJournalVenue != venue else { return }
        // A volume chosen: Hyperbolic (and Traversal) go off with Floating.
        hyperbolicRoom = false
        traversalRoom = false
        roomBeforeHyperbolic = nil
        // Volume to volume keeps the way home to the room before them all.
        if !isVolumeRoom { venueBeforeArticles = openJournalVenue }
        openJournalVenue = venue
    }

    // MARK: The series assistant

    /// Every article of every volume in the open volume's series, ready
    /// for the assistant — built when a volume's room stands, off the main
    /// thread, and kept while the series stays the same.
    var seriesIndex: SeriesIndex?
    var seriesIndexBuilding = false
    /// The article the assistant is asked about — a card's Similar.
    var assistantFocusID: String?

    func prepareSeriesIndex() {
        // The open volume's series — or the open series itself.
        guard let volume = openVolume ?? openSeriesID.flatMap({ seriesVolumes($0).first }),
              let bound = boundVolume(for: volume) else { return }
        let seriesID = bound.series?.id ?? volume.id
        let members: [SeriesIndex.Volume] = epubRecords.compactMap { record in
            guard let other = boundVolume(for: record),
                  (other.series?.id ?? record.id) == seriesID,
                  let doc = index.byID[record.id]?.doc else { return nil }
            return SeriesIndex.Volume(recordID: record.id, title: record.title, bound: other, document: doc,
                                      year: record.dateISO.flatMap { Int($0.prefix(4)) })
        }
        let signature = SeriesIndex.signature(of: members)
        if let current = seriesIndex, current.seriesID == seriesID,
           current.signature == signature { return }
        guard !seriesIndexBuilding, !members.isEmpty else { return }
        seriesIndexBuilding = true
        let name = bound.series?.name ?? volume.title
        // The index kept from last time when the volumes are the same;
        // made (and kept) again when they are not.
        Task.detached(priority: .utility) {
            var built = SeriesIndex.cached(seriesID: seriesID, signature: signature)
            if built == nil {
                let made = await SeriesIndex.build(seriesID: seriesID, name: name, volumes: members)
                made.save()
                built = made
            }
            let ready = built
            await MainActor.run {
                self.seriesIndex = ready
                self.seriesIndexBuilding = false
                // The room stands its cards again, wearing the index's
                // gists and keywords where the book gave no abstract.
                self.volumeStamp += 1
            }
        }
    }

    /// Opens any piece of any volume: its volume's room up, the reading
    /// standing in front of the reader.
    func openPiece(_ id: String) {
        guard let split = BoundVolume.split(articleDocID: id),
              let volume = epubRecords.first(where: { $0.id == split.volume }) else { return }
        // In a series' hallway every volume of the series is already here.
        let inOpenSeries = openSeriesID.map { seriesVolumes($0).contains { $0.id == volume.id } } ?? false
        if openVolume?.id != volume.id, !inOpenSeries { openArticles(of: volume) }
        roomReadingRequest = id
    }

    /// Back from the articles to the room the volume came from, the
    /// whole volume standing open in it — in a series' hallway, the
    /// volume the card belongs to.
    func openWholeVolume(from cardID: String? = nil, volume chosen: EPUBRecord? = nil) {
        guard let volume = chosen ?? openVolume ?? cardID
            .flatMap({ BoundVolume.split(articleDocID: $0)?.volume })
            .flatMap({ id in epubRecords.first { $0.id == id } }) else { return }
        openJournalVenue = venueBeforeArticles ?? volume.venue ?? Self.noJournalVenue
        venueBeforeArticles = nil
        roomReadingRequest = volume.id
    }

    /// Forgets every binding and article read — the shelf changed.
    private func forgetBoundVolumes() {
        boundVolumes = [:]
        articleDocCache = [:]
    }

    /// A reading asked for from outside the room — the shelf, a file
    /// opened in Files, a link. The Map answers it by standing the
    /// reading in front of the reader on the same panel a double-tapped
    /// card opens, so a book opened by itself wears the same paper,
    /// chrome and proportions as one opened from its journal. Opened by
    /// itself used to mean the bare reader window instead, which is
    /// where the difference in appearance came from. Cleared by the Map
    /// once the panel stands.
    var roomReadingRequest: String?

    /// The documents being opened now (4 Dec 2026, Frode: "on opening a
    /// document that takes a while to load, show spinner on that
    /// document"): their cards wear a spinner until the reading stands.
    var openingDocIDs: Set<String> = []

    #if os(visionOS)
    /// A knowledge chandelier asked for from a reading's foot bar (26 Nov
    /// 2026): the room hangs it, or puts it away.
    var chandelierRequest: ReadingChandelier.Request?
    /// The reading whose chandelier hangs in the room now.
    var chandelierDocID: String? {
        guard let request = chandelierRequest, request.layoutIndex != nil else { return nil }
        return request.docID
    }

    /// The reading's first chandelier hung, or the one hanging put away.
    func toggleChandelier(_ docID: String) {
        if chandelierDocID == docID {
            chandelierRequest = .init(docID: docID, layoutIndex: nil)
            return
        }
        let index = document(docID)?.layouts.firstIndex { $0.chandelier != nil }
        chandelierRequest = .init(docID: docID, layoutIndex: index)
    }

    /// The series' other volumes asked for from a reading's foot bar (11
    /// Dec 2026, Author's Volumes Space): the room stands them, or puts
    /// them away.
    var volumesRequest: ReadingVolumes.Request?
    /// The reading whose volumes stand in the room now.
    var volumesDocID: String? {
        guard let request = volumesRequest, request.layoutIndex != nil else { return nil }
        return request.docID
    }

    func toggleVolumes(_ docID: String) {
        if volumesDocID == docID {
            volumesRequest = .init(docID: docID, layoutIndex: nil)
            return
        }
        let index = document(docID)?.layouts.firstIndex { $0.volumes != nil }
        volumesRequest = .init(docID: docID, layoutIndex: index)
    }
    #endif

    /// Opens a book the way the room opens one: its Map up, and the
    /// reading standing in front of the reader.
    func openInRoom(_ record: EPUBRecord) {
        // A volume bound from several works opens as its articles, each
        // its own card — the way a proceedings' papers stand — not as
        // one long reading. Whole Volume on any card reads it whole.
        if boundVolume(for: record) != nil {
            openArticles(of: record)
            return
        }
        standMap(for: record)
        roomReadingRequest = record.id
    }

    /// The room one article stands in by itself — opened from the
    /// Library panel (9 Dec 2026, Frode: "when opening only one article
    /// … there should not be all the others"), so its journal's other
    /// articles do not stand round it.
    static let aloneVenuePrefix = "alone:"

    /// The article a venue names, when the venue is a room of one.
    func aloneRecord(forVenue venue: String?) -> EPUBRecord? {
        guard let venue, venue.hasPrefix(Self.aloneVenuePrefix) else { return nil }
        let id = String(venue.dropFirst(Self.aloneVenuePrefix.count))
        return epubRecords.first { $0.id == id }
    }

    /// Opens one article by itself: a room holding it alone, the
    /// reading standing in front of the reader. A bound volume still
    /// opens as its articles, as openInRoom does.
    func openAlone(_ record: EPUBRecord) {
        if boundVolume(for: record) != nil {
            openArticles(of: record)
            return
        }
        let venue = Self.aloneVenuePrefix + record.id
        if openJournalVenue != venue { openJournalVenue = venue }
        roomReadingRequest = record.id
    }

    /// A 3D figure pinched and pulled out of a reading: which document,
    /// and which paragraph's figure. The room answers by standing the
    /// model in space beside the page, its facts on a panel — the
    /// gesture the spec asks for, "the model leaves the page into a
    /// volume at the size the document states, and stays where it is
    /// put". Cleared by the room once the model stands.
    struct ModelPull: Equatable {
        let docID: String
        let paragraphID: String
        /// The hand's travel since the pinch, in the page's own points.
        /// The room turns it into metres by the page's measured size, so
        /// the object follows the hand out at the right rate whatever
        /// the reading's width — and the pull is one continuous act
        /// rather than a threshold that fires and then abandons the
        /// object beside the page.
        var travel: CGSize = .zero
        /// Whether the hand has let go. The room keeps the object where
        /// it was left — or, if it never cleared the paper, puts it
        /// back where it came from.
        var released = false
    }
    var modelPull: ModelPull?

    /// A picture pinched twice on a reading in the room (1 Dec 2026,
    /// Frode): the room stands it beside the page as the same card the
    /// reading's Pictures raises — chosen by a pinch, carried, scaled from
    /// its corner, snapped to a wall, closed by its ✕. Cleared once it stands.
    var pictureCardRequest: VisionFigureTarget?

    /// The figures whose objects are standing in the room, by paragraph
    /// id. Their pictures go grey while the object is out: the page says
    /// plainly that this one is elsewhere, and the picture is the way to
    /// call it back.
    var standingModels: Set<String> = []
    /// The readings whose 3D objects all stand in the room (3 Dec 2026,
    /// Frode): the bar's 3D icon under the page, beside Images.
    var objectsShown: Set<String> = []

    /// A reading's 3D objects, each with the paragraph that carries it.
    func objects(of docID: String) -> [(figure: LiquidDoc.SpatialFigure, paragraphID: String)] {
        media(of: docID).compactMap { piece in
            if case .object(let figure, let paragraphID, _) = piece { (figure, paragraphID) } else { nil }
        }
    }

    /// A picture touched to bring its object home again.
    var modelReturn: String?

    /// A dataset asked for as a data cube in the room (4 Dec 2026): which
    /// document, and which paragraph's dataset. Cleared by the room.
    struct DatasetRequest: Equatable {
        let docID: String
        let paragraphID: String
    }
    var datasetRequest: DatasetRequest?
    /// A table asked for as a data cube (13 Dec 2026): a table the writer
    /// showed as a cube, or any with two columns of numbers or dates.
    struct TableCubeRequest: Equatable {
        let docID: String
        let tableID: String
    }
    var tableCubeRequest: TableCubeRequest?
    /// Places (5 Dec 2026, Frode: "an analysis of body text to extract
    /// locations"): the reading whose named places should stand — as a
    /// globe, or a flat map of their area (6 Dec 2026, Frode: "a map icon
    /// next to the globe icon").
    struct PlacesRequest: Equatable {
        let docID: String
        let asMap: Bool
    }
    var placesRequest: PlacesRequest?
    /// The passage a pinched place turned its reading to, lit for three
    /// seconds (6 Dec 2026, Frode): by reading, the paragraph's id.
    var placeFlash: [String: String] = [:]

    @ObservationIgnored let figureGeometry = FigureGeometry()

    /// Imports every EPUB in the community folder — new arrivals unpack
    /// and join the shelf; books already unpacked are left as they
    /// stand. The folder usually lives in iCloud, so files another
    /// device published may exist here only as placeholders: those are
    /// nudged to download first, and while any remain, the scan tries
    /// again shortly — there is no folder watcher on this platform.
    func scanFolderForEPUBs() {
        guard let folder = index.folderURL else { return }
        // The walk, the unpacks, and every mirror read run off the main
        // actor — the folder lives in iCloud, and this used to hold the
        // first frame for the whole scan. A fresh scan supersedes a
        // running one.
        epubScanGeneration += 1
        let generation = epubScanGeneration
        let existing = epubRecords
        Task.detached(priority: .userInitiated) {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            LibraryScanner.requestICloudDownloads(in: folder)
            var imported: [EPUBRecord] = []
            var placeholdersRemain = false
            var present: Set<String> = []
            if let enumerator = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsPackageDescendants]) {
                for case let url as URL in enumerator {
                    let name = url.lastPathComponent
                    if name.hasSuffix(".icloud"), name.contains(".epub") {
                        placeholdersRemain = true
                        // Undownloaded is not removed: a placeholder's book
                        // counts as present, so nothing retires mid-sync.
                        var trimmed = name
                        if trimmed.hasPrefix(".") { trimmed.removeFirst() }
                        trimmed = String(trimmed.dropLast(".icloud".count))
                        if trimmed.lowercased().hasSuffix(".epub") {
                            present.insert(EPUBSupersession.folderName(
                                forFileName: String(trimmed.dropLast(".epub".count))))
                        }
                        continue
                    }
                    guard url.pathExtension.lowercased() == "epub" else { continue }
                    present.insert(EPUBSupersession.folderName(
                        forFileName: url.deletingPathExtension().lastPathComponent))
                    autoreleasepool {
                        if let record = Self.preparedImport(at: url,
                                                            existing: existing + imported) {
                            imported.append(record)
                        }
                    }
                }
            }
            // The mirrors ride the same folder — the citation graph the
            // Mac researched, the corridor's data lines, the floor's
            // histories, the acquisitions. All plain file reads,
            // gathered here so the main actor only installs values.
            let citationEntries = CitationGraph.mirrorEntries(from: folder)
            let sankey = SankeySpace.read(from: folder)
            var floors: [SankeySpace.FloorTheme: SankeySpace.FloorHistory] = [:]
            for theme in SankeySpace.FloorTheme.allCases {
                if let history = SankeySpace.readFloorHistory(theme: theme, from: folder),
                   !history.events.isEmpty {
                    floors[theme] = history
                }
            }
            var userFloors: [String: SankeySpace.FloorHistory] = [:]
            for entry in SankeySpace.listUserFloorTimelines(in: folder) {
                if let history = SankeySpace.readUserFloorHistory(slug: entry.slug,
                                                                  from: folder),
                   !history.events.isEmpty {
                    userFloors[entry.slug] = history
                }
            }
            let acquisitions = Set(EPUBAcquisitions.read(from: folder).map(\.id))
            await MainActor.run {
                guard generation == self.epubScanGeneration else { return }
                self.applyFolderScan(imported: imported, present: present,
                                     placeholdersRemain: placeholdersRemain,
                                     citationEntries: citationEntries,
                                     sankey: sankey, floors: floors,
                                     userFloors: userFloors,
                                     acquisitions: acquisitions)
            }
        }
    }

    /// The scan's results folded into the shelf — the main actor's
    /// half, all installs and no file I/O.
    private func applyFolderScan(
        imported: [EPUBRecord], present: Set<String>,
        placeholdersRemain: Bool,
        citationEntries: [String: CitationGraph.Entry]?,
        sankey: SankeySpace.Dataset?,
        floors: [SankeySpace.FloorTheme: SankeySpace.FloorHistory],
        userFloors: [String: SankeySpace.FloorHistory],
        acquisitions: Set<String>) {
        let changed = !imported.isEmpty
        for var record in imported {
            // An updated copy of a book already here (the Mac re-exported
            // it, iCloud touched it) is not an arrival (18 Nov 2026): it
            // keeps the day it first came, or it would stand in Just Added
            // as new.
            if let old = epubRecords.first(where: { $0.id == record.id || $0.folder == record.folder }) {
                record.openedAt = old.openedAt
            }
            epubRecords.removeAll { $0.id == record.id || $0.folder == record.folder }
            epubRecords.insert(record, at: 0)
        }
        if changed { persistEPUBRecords() }
        retireSuperseded(presentFolders: present)
        retireRemoved(presentFolders: present)
        if changed { rebuildEPUBIndex() }
        adoptStanding()
        // A pin that arrived before its book: the adopted standing may
        // name a community file this scan only now imported — translate
        // again so the new record joins the pile it was given elsewhere.
        pinnedIDs = EPUBStanding.localIDs(from: pinnedIDs,
                                          records: epubRecords)
        setAsideIDs = EPUBStanding.localIDs(from: setAsideIDs,
                                            records: epubRecords)
        toRead.translate(records: epubRecords)
        if let citationEntries { CitationGraph.adopt(citationEntries) }
        if let sankey, !sankey.series.isEmpty { self.sankey = sankey }
        seedDefaultTimeflows()
        floorHistories.merge(floors) { _, new in new }
        // The user's own timelines read whole from the mirror — a
        // removed one leaves the floor here too.
        userFloorHistories = userFloors
        floorRevision += 1
        acquisitionIDs = acquisitions
        if placeholdersRemain, scanRetries < 5 {
            scanRetries += 1
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(6))
                self.scanFolderForEPUBs()
            }
        } else if !placeholdersRemain {
            scanRetries = 0
        }
    }

    /// Downloads in flight are retried a few times, never forever.
    @ObservationIgnored private var scanRetries = 0
    /// A fresh scan supersedes a running one — the newer walk's results
    /// land, the older's are dropped.
    @ObservationIgnored private var epubScanGeneration = 0

    /// A re-published edition supersedes the old copy (see
    /// EPUBSupersession): standing and annotations move to the
    /// successor; the old unpack and record leave the shelf.
    private func retireSuperseded(presentFolders: Set<String>) {
        let retirements = EPUBSupersession.retirements(
            records: epubRecords, presentFolders: presentFolders)
        guard !retirements.isEmpty else { return }
        for (old, successor) in retirements {
            let oldSidecar = Self.annotationsRoot
                .appendingPathComponent(old.id + ".annotations.jsonld")
            let newSidecar = Self.annotationsRoot
                .appendingPathComponent(successor.id + ".annotations.jsonld")
            if FileManager.default.fileExists(atPath: oldSidecar.path),
               !FileManager.default.fileExists(atPath: newSidecar.path) {
                try? FileManager.default.moveItem(at: oldSidecar, to: newSidecar)
            }
            if pinnedIDs.remove(old.id) != nil { pinnedIDs.insert(successor.id) }
            if setAsideIDs.remove(old.id) != nil { setAsideIDs.insert(successor.id) }
            toRead.move(from: old.id, to: successor.id)
            try? FileManager.default.removeItem(
                at: Self.epubsRoot.appendingPathComponent(old.folder, isDirectory: true))
            epubRecords.removeAll { $0.id == old.id }
        }
        UserDefaults.standard.set(pinnedIDs.sorted(), forKey: "epubTopOfPile")
        UserDefaults.standard.set(setAsideIDs.sorted(), forKey: "epubSetAside")
        persistEPUBRecords()
        rebuildEPUBIndex()
    }

    /// Books opened here as files (Files' Open In, a share) — never in
    /// the community folder, so their absence from it means nothing.
    @ObservationIgnored private var localOnlyFolders: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "epubLocalOnlyFolders") ?? [])

    private func markLocalOnly(_ folder: String) {
        guard localOnlyFolders.insert(folder).inserted else { return }
        UserDefaults.standard.set(localOnlyFolders.sorted(), forKey: "epubLocalOnlyFolders")
    }

    /// A book deleted on the Mac leaves the community folder; it leaves
    /// this shelf too (5 Nov 2026, Frode: old Future of Text volumes
    /// deleted on the Mac still stood in the space). An iCloud placeholder
    /// counts as present, a book opened here as a file is never retired,
    /// and a walk that finds the folder empty or mostly missing — iCloud
    /// not yet answering — retires nothing.
    private func retireRemoved(presentFolders: Set<String>) {
        guard !presentFolders.isEmpty else { return }
        let gone = epubRecords.filter {
            !presentFolders.contains($0.folder) && !localOnlyFolders.contains($0.folder)
        }
        guard !gone.isEmpty, gone.count <= max(10, epubRecords.count / 2) else { return }
        for old in gone {
            pinnedIDs.remove(old.id)
            setAsideIDs.remove(old.id)
            try? FileManager.default.removeItem(
                at: Self.epubsRoot.appendingPathComponent(old.folder, isDirectory: true))
            try? FileManager.default.removeItem(
                at: Self.epubsRoot.appendingPathComponent(old.folder + ".epub"))
            epubRecords.removeAll { $0.folder == old.folder }
        }
        UserDefaults.standard.set(pinnedIDs.sorted(), forKey: "epubTopOfPile")
        UserDefaults.standard.set(setAsideIDs.sorted(), forKey: "epubSetAside")
        forgetBoundVolumes()
        persistEPUBRecords()
        rebuildEPUBIndex()
    }

    // MARK: - Annotations (the reader's highlights and notes)

    /// Sidecars live in one folder beside the unpacked books, keyed by
    /// book address — the Mac's and the phone's layout exactly
    /// (AppModel and PhoneModel hold the sibling copies; keep in step).
    /// The book itself is never modified.
    static var annotationsRoot: URL {
        epubsRoot.appendingPathComponent("Annotations", isDirectory: true)
    }

    /// Bumped whenever a book's annotations change, so the reader
    /// repaints its highlights.
    private(set) var annotationsStamp = 0

    /// One live selection in the reader: the book, the paragraph, and
    /// the exact words with their disambiguating neighbours.
    struct ReaderSelection {
        let address: String
        let paragraphID: String?
        let text: String
        let prefix: String?
        let suffix: String?

        /// An article's selection files under its volume.
        init(address: String, paragraphID: String?, text: String,
             prefix: String?, suffix: String?) {
            self.address = VisionModel.annotationAddress(address)
            self.paragraphID = paragraphID
            self.text = text
            self.prefix = prefix
            self.suffix = suffix
        }
    }

    /// Whether the words name an author on the shelf — a capitalised name,
    /// matched against every paper's authors.
    func knowsAuthor(named name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 3, trimmed.first?.isUppercase == true else { return false }
        let needle = trimmed.lowercased()
        return index.byID.values.contains { entry in
            (entry.doc.authors + [entry.doc.displayAuthor]).contains { $0.lowercased().contains(needle) }
        }
    }

    /// Keep from the context panel: the findings become a note on the
    /// words, and the note stands in the room as a card beside the reader
    /// — moved like any lifted words, filed with the book.
    func keepContext(_ text: String, on selection: ReaderSelection) {
        let place = WebAnnotation.FloatPosition(x: 0.35, y: 1.35, z: -0.9)
        guard let annotation = addAnnotation(
            motivation: WebAnnotation.Motivation.commenting, note: text,
            float: place, on: selection) else { return }
        floatingTexts.append(FloatingText(
            id: annotation.id, text: text, docID: selection.address,
            position: SIMD3<Float>(Float(place.x), Float(place.y), Float(place.z))))
    }

    /// Each book's defined terms, read once from its unpacked package.
    @ObservationIgnored private var glossaryCache: [String: [String: (name: String, description: String)]] = [:]

    /// The book's own definition of the words — its Visual-Meta concepts
    /// or Author's glossary, as the Mac's Show Definition reads them.
    func glossaryDefinition(matching text: String, docID: String) -> (name: String, description: String)? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "“”\"'‘’.,;:!?()[]"))
            .lowercased()
        guard !key.isEmpty, key.count <= 100 else { return nil }
        return glossary(for: docID)?[key]
    }

    /// The book's whole glossary, by lowercased term, read once.
    private func glossary(for docID: String) -> [String: (name: String, description: String)]? {
        guard let record = epubRecords.first(where: {
            $0.id == (BoundVolume.split(articleDocID: docID)?.volume ?? docID) || $0.folder == docID })
        else { return nil }
        if glossaryCache[record.folder] == nil {
            let base = Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
            glossaryCache[record.folder] = OrigamiEPUBImporter.glossary(
                content: base.appendingPathComponent(record.contentSubpath), base: base)
        }
        return glossaryCache[record.folder]
    }

    // MARK: Defined concepts in selected words (29 Nov 2026, Frode)

    /// A defined concept the selected words are taken to name: its name,
    /// the definition in force and where that came from.
    struct SelectedConcept: Identifiable, Hashable {
        let term: String
        let definition: String
        /// "Your library", "This document" or "The book's glossary".
        let source: String
        let kind: String?
        /// Every name it goes by, for finding it in the room.
        let names: [String]
        let score: Double
        var id: String { LooseConceptMatch.key(term) }
    }

    /// The concepts each open reading's live selection names — set while
    /// words are selected, gone with the selection. The sphere shows their
    /// definitions; the room draws lines to whatever carries them.
    var selectedConcepts: [String: [SelectedConcept]] = [:]

    /// The defined concepts selected words name, loosely (29 Nov 2026,
    /// Frode: "it should not have to be exactly right" — a selection made
    /// by eye and pinch is rarely exact). Words cut at the selection's
    /// edges are made whole from the text either side; plurals and small
    /// words don't count; words part of a concept's name, too many words
    /// round one, or most of its words all name it. The reader's library
    /// first, then the document's own concepts, then its glossary; the
    /// best few, best first.
    func concepts(forSelection text: String, prefix: String?, suffix: String?,
                  docID: String) -> [SelectedConcept] {
        let words = LooseConceptMatch.wholeWords(text, prefix: prefix, suffix: suffix)
        guard !words.isEmpty else { return [] }
        let selection = LooseConceptMatch.Words(words)
        guard !selection.content.isEmpty else { return [] }

        var found: [String: SelectedConcept] = [:]
        func consider(_ term: String, names: [String], definition: String, source: String, kind: String?) {
            let best = ([term] + names).compactMap { LooseConceptMatch.score(selection, against: stems(of: $0)) }.max()
            guard let best else { return }
            let key = LooseConceptMatch.key(term)
            if let known = found[key] {
                // The first source to define it keeps its definition; a
                // better match or an empty definition filled raises it.
                found[key] = SelectedConcept(
                    term: known.term,
                    definition: known.definition.isEmpty ? definition : known.definition,
                    source: known.definition.isEmpty && !definition.isEmpty ? source : known.source,
                    kind: known.kind ?? kind,
                    names: Array(Set(known.names + names + [term])),
                    score: max(known.score, best))
            } else {
                found[key] = SelectedConcept(term: term, definition: definition, source: source,
                                             kind: kind, names: Array(Set(names + [term])), score: best)
            }
        }
        for term in libraryTerms {
            consider(term.term, names: term.names, definition: term.definition, source: "Your library", kind: term.kind)
        }
        for concept in document(docID)?.concepts ?? [] {
            consider(concept.name, names: concept.markedForms, definition: concept.userDefinition ?? concept.description,
                     source: "This document", kind: concept.tag)
        }
        for term in roomTerms {
            consider(term.term, names: [], definition: term.definition, source: "This document", kind: term.kind)
        }
        for entry in glossary(for: docID)?.values.map({ $0 }) ?? [] {
            consider(entry.name, names: [], definition: entry.description, source: "The book\u{2019}s glossary", kind: nil)
        }
        // Beside a clear match, the loose ones fall away: those well below
        // the best are left out.
        let best = found.values.map(\.score).max() ?? 0
        return found.values
            .filter { $0.score >= best - 0.35 }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.term.count > $1.term.count }
            .prefix(4).map { $0 }
    }

    /// Each concept name's comparable words, worked out once.
    @ObservationIgnored private var conceptStems: [String: LooseConceptMatch.Words] = [:]
    private func stems(of name: String) -> LooseConceptMatch.Words {
        if let known = conceptStems[name] { return known }
        let made = LooseConceptMatch.Words(LooseConceptMatch.stems(name))
        conceptStems[name] = made
        return made
    }

    /// Every annotation on the given book, oldest first.
    func annotations(forAddress address: String) -> [WebAnnotation] {
        // Asked for every paragraph on every redraw of the reading (8 Dec
        // 2026): read and decoded once per version of the sidecar — its
        // modification date and size, so a change synced from another
        // device is read as soon as it lands.
        let stored = Self.annotationAddress(address)
        let url = AnnotationStore.fileURL(for: stored, in: Self.annotationsRoot)
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let version = AnnotationsVersion(modified: attributes?[.modificationDate] as? Date,
                                         size: (attributes?[.size] as? NSNumber)?.intValue)
        if let cached = Self.annotationsCache[url.path], cached.version == version { return cached.annotations }
        let annotations = AnnotationStore.load(for: stored, in: Self.annotationsRoot)
        Self.annotationsCache[url.path] = (version, annotations)
        return annotations
    }

    private struct AnnotationsVersion: Equatable {
        let modified: Date?
        let size: Int?
    }

    private static var annotationsCache: [String: (version: AnnotationsVersion, annotations: [WebAnnotation])] = [:]

    /// Stamps one of the reader's judgments (Important, Disagree, …) on
    /// the selection — a W3C tagging annotation; plain Highlight carries
    /// no tag body.
    func addTag(_ kind: ReaderAnnotationKind, on selection: ReaderSelection) {
        if kind == .highlight {
            addAnnotation(motivation: WebAnnotation.Motivation.highlighting,
                          note: nil, on: selection)
        } else {
            addAnnotation(motivation: WebAnnotation.Motivation.tagging,
                          note: kind.rawValue, purpose: "tagging", on: selection)
        }
    }

    /// Attaches the reader's note to the selection.
    func addComment(_ note: String, on selection: ReaderSelection) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        addAnnotation(motivation: WebAnnotation.Motivation.commenting,
                      note: trimmed, on: selection)
    }


    /// Clears the highlights and judgments on one paragraph whose quoted
    /// words satisfy `matches` — the Highlight submenu's eraser. Notes
    /// are left standing; they have words of their own to lose.
    func removeAnnotations(inParagraph paragraphID: String?, at address: String,
                           where matches: (String) -> Bool) {
        let address = Self.annotationAddress(address)
        var all = AnnotationStore.load(for: address, in: Self.annotationsRoot)
        let before = all.count
        all.removeAll { annotation in
            guard annotation.motivation == WebAnnotation.Motivation.highlighting
                || annotation.motivation == WebAnnotation.Motivation.tagging
            else { return false }
            var fragment: String?
            var quote: String?
            for selector in annotation.target.selectors {
                switch selector {
                case .fragment(let value, _): fragment = fragment ?? value
                case .quote(let exact, _, _): quote = quote ?? exact
                default: break
                }
            }
            if let fragment, let paragraphID, fragment != paragraphID { return false }
            guard let quote else { return false }
            return matches(quote)
        }
        guard all.count != before else { return }
        AnnotationStore.save(all, for: address, in: Self.annotationsRoot)
        annotationsStamp += 1
    }

    /// The reader's one note describing the whole document — a
    /// "describing" annotation, one per book, and one per article of a
    /// bound volume, kept in the volume's sidecar under the article's
    /// fragment (BoundVolume.documentNoteTarget). The Mac's
    /// documentAnnotation is the sibling; keep in step.
    func documentNote(forAddress address: String) -> WebAnnotation? {
        _ = annotationsStamp
        let target = BoundVolume.documentNoteTarget(for: address)
        // Through the sidecar's cache (8 Dec 2026): asked twice per Library
        // row on every redraw, each a read and decode of the file.
        return annotations(forAddress: target.sidecar).first {
            $0.motivation == WebAnnotation.Motivation.describing
                && $0.target.selectors == target.selectors
        }
    }

    /// Writes or rewrites the document note; empty text removes it.
    func setDocumentNote(_ text: String, forAddress address: String) {
        let target = BoundVolume.documentNoteTarget(for: address)
        let address = Self.annotationAddress(target.sidecar)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var all = AnnotationStore.load(for: address, in: Self.annotationsRoot)
        if let index = all.firstIndex(where: {
            $0.motivation == WebAnnotation.Motivation.describing
                && $0.target.selectors == target.selectors
        }) {
            if trimmed.isEmpty {
                all.remove(at: index)
            } else {
                all[index].body = WebAnnotation.TextualBody(value: trimmed,
                                                            purpose: "describing")
                all[index].modified = .now
            }
        } else {
            guard !trimmed.isEmpty else { return }
            let name = UserDefaults.standard.string(forKey: "authorName") ?? "Reader"
            all.append(WebAnnotation(
                motivation: WebAnnotation.Motivation.describing,
                creator: WebAnnotation.Person(name: name),
                body: WebAnnotation.TextualBody(value: trimmed, purpose: "describing"),
                target: WebAnnotation.Target(source: "origamitext://open/" + address,
                                             selectors: target.selectors)))
        }
        AnnotationStore.save(all, for: address, in: Self.annotationsRoot)
        annotationsStamp += 1
    }

    @discardableResult
    private func addAnnotation(motivation: String, note: String?,
                               purpose: String? = nil,
                               float: WebAnnotation.FloatPosition? = nil,
                               on selection: ReaderSelection) -> WebAnnotation? {
        guard !selection.text.isEmpty else { return nil }
        // The anchoring ladder, most robust first: the paragraph's
        // stable id, then the exact words with disambiguating context.
        var selectors: [WebAnnotation.Selector] = []
        if let fragment = selection.paragraphID, !fragment.isEmpty {
            selectors.append(.fragment(value: fragment,
                                       conformsTo: WebAnnotation.fragmentConformsTo))
        }
        selectors.append(.quote(exact: selection.text,
                                prefix: selection.prefix?.isEmpty == false ? selection.prefix : nil,
                                suffix: selection.suffix?.isEmpty == false ? selection.suffix : nil))
        let name = UserDefaults.standard.string(forKey: "authorName") ?? "Reader"
        var annotation = WebAnnotation(
            motivation: motivation,
            creator: WebAnnotation.Person(name: name),
            body: note.map { WebAnnotation.TextualBody(value: $0, purpose: purpose) },
            target: WebAnnotation.Target(source: "origamitext://open/" + selection.address,
                                         selectors: selectors))
        annotation.float = float
        var all = AnnotationStore.load(for: selection.address, in: Self.annotationsRoot)
        all.append(annotation)
        AnnotationStore.save(all, for: selection.address, in: Self.annotationsRoot)
        annotationsStamp += 1
        return annotation
    }

    // MARK: - The time-spread's data lines

    /// The Sankey's series — yearly values standing on the corridor's
    /// own Z axis. Adopted from the community folder (the Mac fetches
    /// New York's first pair); this device fetches only what the user
    /// asks for here, and never re-fetches what the mirror holds.
    private(set) var sankey: SankeySpace.Dataset?

    /// The corridor's default Timeflows, seeded once per device:
    /// computing on the left wall, the world on the right. They join
    /// whatever the mirror already carries, and a removal afterwards
    /// is respected — the seed never returns on its own.
    private func seedDefaultTimeflows() {
        let key = "seededDefaultTimeflows"
        guard !UserDefaults.standard.bool(forKey: key), !isFetchingSankey else { return }
        isFetchingSankey = true
        Task { @MainActor in
            defer { isFetchingSankey = false }
            let series = await SankeySpace.defaultWallSeries()
            guard !series.isEmpty else { return }
            UserDefaults.standard.set(true, forKey: key)
            adoptSankeySeries(series)
        }
    }

    @ObservationIgnored private var isFetchingSankey = false

    /// The floor's themed histories, adopted from the mirror — a theme
    /// no Mac has filled yet is fetched here when the reader picks it.
    /// The revision ticks whenever any theme lands, so the floor
    /// redraws.
    private(set) var floorHistories: [SankeySpace.FloorTheme: SankeySpace.FloorHistory] = [:]
    private(set) var floorRevision = 0

    @ObservationIgnored private var fetchingFloorThemes: Set<SankeySpace.FloorTheme> = []

    func floorHistory(for theme: SankeySpace.FloorTheme) -> SankeySpace.FloorHistory? {
        floorHistories[theme]
    }

    /// The user timelines by slug, and the floor picker's entries.
    private(set) var userFloorHistories: [String: SankeySpace.FloorHistory] = [:]

    struct UserFloorEntry: Identifiable {
        let slug: String
        let name: String
        var id: String { slug }
    }

    var userFloorEntries: [UserFloorEntry] {
        userFloorHistories
            .map { UserFloorEntry(slug: $0.key, name: $0.value.name ?? $0.key) }
            .sorted { $0.name < $1.name }
    }

    func userFloorHistory(slug: String) -> SankeySpace.FloorHistory? {
        userFloorHistories[slug]
    }

    /// The picked theme must answer: absent from the mirror, it is
    /// fetched here and mirrored back.
    func ensureFloorTheme(_ theme: SankeySpace.FloorTheme) {
        guard floorHistories[theme] == nil,
              !fetchingFloorThemes.contains(theme) else { return }
        fetchingFloorThemes.insert(theme)
        Task { @MainActor in
            defer { fetchingFloorThemes.remove(theme) }
            guard let events = try? await SankeySpace.fetchFloorHistory(theme: theme),
                  !events.isEmpty else { return }
            let history = SankeySpace.FloorHistory(events: events, modified: .now)
            floorHistories[theme] = history
            floorRevision += 1
            guard let folder = index.folderURL else { return }
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            SankeySpace.writeFloorHistory(history, theme: theme, to: folder)
        }
    }

    /// The user's Ask-for-Data: a city's yearly min/max temperatures
    /// join the diagram and the mirror — on the asking arm's graph.
    /// Throws the fetch's own words.
    func addSankeyCity(_ city: String, wall: String? = nil) async throws {
        var series = try await SankeySpace.temperatureSeries(city: city)
        for index in series.indices { series[index].wall = wall }
        adoptSankeySeries(series)
    }

    /// One of the sample shelf's long-run series joins the corridor —
    /// on the asking arm's graph.
    func addSampleFlow(_ sample: SankeySpace.SampleFlow,
                       wall: String? = nil) async throws {
        var series = try await SankeySpace.fetchSample(sample)
        series.wall = wall
        adoptSankeySeries([series])
    }

    /// New series replace their pair, land in the dataset, and travel
    /// through the mirror.
    private func adoptSankeySeries(_ series: [SankeySpace.Series]) {
        guard !series.isEmpty else { return }
        var dataset = sankey ?? SankeySpace.Dataset(series: [], modified: .now)
        for pair in Set(series.map(\.pair)) {
            dataset.series.removeAll { $0.pair == pair }
        }
        dataset.series.append(contentsOf: series)
        dataset.modified = .now
        sankey = dataset
        writeSankeyMirror(dataset)
    }

    func removeSankeyPair(_ pair: String) {
        guard var dataset = sankey else { return }
        dataset.series.removeAll { $0.pair == pair }
        dataset.modified = .now
        sankey = dataset
        writeSankeyMirror(dataset)
    }

    private func writeSankeyMirror(_ dataset: SankeySpace.Dataset) {
        guard let folder = index.folderURL else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        SankeySpace.write(dataset, to: folder)
    }

    /// Opens one EPUB handed to the app directly — Files' Open In, a
    /// share, or the panel's own Open EPUB… importer. Imported (or
    /// recognised as already on the shelf) and answered with its record,
    /// entirely on this device: no Mac, no community folder required.
    func openEPUBFile(at url: URL) async -> EPUBRecord? {
        let scoped = url.startAccessingSecurityScopedResource()
        let changed = importEPUB(at: url)
        if scoped { url.stopAccessingSecurityScopedResource() }
        let name = url.deletingPathExtension().lastPathComponent
        let identity = LiquidDoc.identityKeyID(inFileName: name) ?? name
        let safe = identity.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        // Not from the community folder: its absence there must not retire it.
        if let folder = index.folderURL,
           !url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path) {
            markLocalOnly(safe)
        }
        guard let record = epubRecords.first(where: { $0.folder == safe }) else { return nil }
        // This one book parses now, off the main thread, and joins the
        // index alone — the reader opens at once instead of waiting for
        // the whole shelf to re-parse behind it.
        let base = Self.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
        let staged = record
        let doc: LiquidDoc? = await Task.detached(priority: .userInitiated) {
            guard let result = try? OrigamiEPUBImporter.importDocument(
                inUnpackedFolder: base) else { return nil }
            return Self.structuredDoc(from: result, record: staged, base: base)
        }.value
        if let doc {
            forgetBoundVolumes()
            index.upsertEPUBDocument(doc)
        }
        if changed { rebuildEPUBIndex() }
        // Nothing about the reading is set from here. A book opened as
        // a file used to be forced onto Default and made the Reading
        // Desk — solid paper, every other panel swept from the room —
        // so a book opened on its own looked nothing like the same book
        // opened inside its journal, which keeps the reader's chosen
        // view and the room's glass. Presentation must not depend on
        // which door the book came through, and the desk is entered by
        // the panel's own toggle.
        return record
    }

    /// Unpacks one EPUB into the shelf (once per identity) and remembers
    /// it. Returns whether the shelf changed. The Mac's importEPUB,
    /// without the reader-side niceties.
    @discardableResult
    func importEPUB(at url: URL) -> Bool {
        guard let record = Self.preparedImport(at: url, existing: epubRecords)
        else { return false }
        epubRecords.removeAll { $0.id == record.id || $0.folder == record.folder }
        epubRecords.insert(record, at: 0)
        persistEPUBRecords()
        return true
    }

    /// The filesystem half of an import, safe off the main actor: the
    /// unzip (or the standing unpack kept), the canonical copy, and the
    /// metadata read. Returns the shelf record to install, or nil when
    /// the standing unpack already serves.
    nonisolated private static func preparedImport(at url: URL,
                                                   existing: [EPUBRecord]) -> EPUBRecord? {
        let name = url.deletingPathExtension().lastPathComponent
        let identity = LiquidDoc.identityKeyID(inFileName: name) ?? name
        let safe = identity.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        let directory = epubsRoot.appendingPathComponent(safe, isDirectory: true)

        // Keep the existing unpack — unless the source file is newer:
        // a re-export of the same document (an added figure) must show.
        if let existingRecord = existing.first(where: { $0.folder == safe }) {
            let content = directory.appendingPathComponent(existingRecord.contentSubpath)
            let sourceStamp = (try? url.resourceValues(
                forKeys: [.contentModificationDateKey]))?.contentModificationDate
            let unpackedStamp = (try? content.resourceValues(
                forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if FileManager.default.fileExists(atPath: content.path),
               let sourceStamp, let unpackedStamp, sourceStamp <= unpackedStamp {
                // A shelf book from before the canonical store gets its
                // .epub back-filled from the file being scanned.
                let stored = epubsRoot.appendingPathComponent(safe + ".epub")
                if !FileManager.default.fileExists(atPath: stored.path),
                   stored.path != url.path {
                    try? FileManager.default.copyItem(at: url, to: stored)
                }
                return nil
            }
        }

        do {
            let unpacked = try OrigamiEPUBImporter.unpack(at: url, into: directory)
            // The .epub itself is the canonical store, kept beside the
            // unpacked cache — same layout as the Mac's shelf.
            let stored = epubsRoot.appendingPathComponent(safe + ".epub")
            if stored.path != url.path {
                try? FileManager.default.removeItem(at: stored)
                try? FileManager.default.copyItem(at: url, to: stored)
            }
            // Metadata only — the Mac's discipline: no body parsing here,
            // so a large book never stalls the import. The index parses
            // bodies later, off the main thread.
            let meta = OrigamiEPUBImporter.importMetadata(inUnpackedFolder: directory)
            let bookID = meta.origamiID ?? identity
            let contentSubpath = unpacked.content.path
                .replacingOccurrences(of: directory.path + "/", with: "")
            let authors = meta.authors
            return EPUBRecord(id: bookID, title: unpacked.title,
                              author: authors.count > 1
                                  ? authors.joined(separator: ", ")
                                  : (authors.first ?? meta.author ?? "Unknown"),
                              authors: authors.isEmpty ? nil : authors,
                              dateISO: meta.date, folder: safe,
                              contentSubpath: contentSubpath, openedAt: .now,
                              publication: meta.publication ?? "")
        } catch {
            return nil
        }
    }

    /// Every shelf book re-imported as a structured document and merged
    /// into the index — the reader, the spaces, and the threads all read
    /// from there. A newer rebuild supersedes an older one mid-flight.
    private var epubIndexGeneration = 0
    func rebuildEPUBIndex() {
        epubIndexGeneration += 1
        let generation = epubIndexGeneration
        let records = epubRecords
        let root = Self.epubsRoot
        // .userInitiated: the Map and the library windows stand empty
        // until this lands — at .utility the first content could trail
        // the first frame by many seconds.
        Task.detached(priority: .userInitiated) {
            var docs: [LiquidDoc] = []
            for record in records {
                let base = root.appendingPathComponent(record.folder, isDirectory: true)
                guard let result = try? OrigamiEPUBImporter.importDocument(
                    inUnpackedFolder: base) else { continue }
                docs.append(Self.structuredDoc(from: result, record: record, base: base))
            }
            let built = docs
            await MainActor.run {
                guard generation == self.epubIndexGeneration else { return }
                self.forgetBoundVolumes()
                self.index.setEPUBDocuments(built)
                self.transcribeNoteRecordings(built)
            }
        }
    }

    /// Recordings in the notes of books exported before Author wrote
    /// their words in (10 Dec 2026): transcribed on this device, quietly,
    /// after the shelf is built; a book that gains words is built again,
    /// so every Find and search reads what its notes say
    /// (NoteTranscripts).
    @ObservationIgnored private var noteTranscription: Task<Void, Never>?
    private func transcribeNoteRecordings(_ docs: [LiquidDoc]) {
        guard noteTranscription == nil else { return }
        noteTranscription = Task.detached(priority: .background) { [weak self] in
            var changed: [String] = []
            for doc in docs {
                let folder = doc.fileURL
                let paths = NoteTranscripts.pending(in: doc, folder: folder)
                guard !paths.isEmpty else { continue }
                if await NoteTranscripts.transcribe(paths, in: folder) {
                    changed.append(folder.lastPathComponent)
                }
            }
            let books = changed
            await MainActor.run {
                guard let self else { return }
                self.noteTranscription = nil
                guard !books.isEmpty else { return }
                self.forgetBuiltBooks(books)
                self.rebuildEPUBIndex()
            }
        }
    }

    /// Nothing more to forget on the headset: the index is the copy.
    private func forgetBuiltBooks(_ books: [String]) {}

    /// The import result joined with the record's metadata — kept in
    /// step with AppModel.structuredDoc on the Mac.
    nonisolated private static func structuredDoc(
        from result: OrigamiEPUBImporter.ImportResult,
        record: EPUBRecord, base: URL) -> LiquidDoc {
        let address = record.id
        let created = (record.dateISO ?? result.date).flatMap(LiquidDoc.parseISO8601)
            ?? record.openedAt
        var doc = LiquidDoc(format: LiquidDoc.knownFormat,
                            id: address,
                            title: result.title,
                            author: result.author ?? record.author,
                            created: created,
                            body: result.body,
                            links: result.links,
                            wraps: nil,
                            fileURL: base)
        doc.date = (record.dateISO ?? result.date).flatMap(LiquidDate.init(isoString:))
        doc.documentType = LiquidDoc.DocumentType.book.rawValue
        doc.subtitle = result.subtitle
        doc.publication = result.publication ?? record.publication
        doc.concepts = result.concepts
        doc.layouts = result.layouts
        doc.mapConnections = result.mapConnections
        doc.references = result.references
        doc.tables = result.tables
        doc.assets = result.assets
        doc.language = result.language
        doc.forms = result.forms
        doc.authorForms = result.authorForms
        doc.bibliographyConventions = result.bibliographyConventions
        return doc
    }
}

/// The library window: choose the community folder once, then the list.
struct VisionLibraryView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var scenePhase
    @State private var choosingFolder = false
    @State private var showingTranscriptsOnly = false

    /// The same rule as the Mac's Transcripts view: declared `transcript`,
    /// or (for documents from before the type existed) at least two
    /// distinct speaker attributions.
    private func isTranscript(_ doc: LiquidDoc) -> Bool {
        if doc.documentType == LiquidDoc.DocumentType.transcript.rawValue { return true }
        return Set((doc.body ?? []).compactMap(\.speaker)).count >= 2
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.index.folderURL == nil {
                    ContentUnavailableView {
                        Label("No Community Folder", systemImage: "folder")
                    } description: {
                        Text("Choose the iCloud folder your community shares. Everything published from your Mac appears here instantly.")
                    } actions: {
                        Button("Choose Folder…") { choosingFolder = true }
                    }
                } else {
                    documentList(transcriptsOnly: showingTranscriptsOnly)
                        .safeAreaInset(edge: .top) {
                            Picker("Showing", selection: $showingTranscriptsOnly) {
                                Text("Library").tag(false)
                                Text("Transcripts").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .padding(.horizontal)
                            .padding(.vertical, 6)
                        }
                }
            }
            .toolbar {
                ToolbarItemGroup {
                    Button {
                        choosingFolder = true
                    } label: {
                        Label("Choose Folder", systemImage: "folder")
                    }
                    Button {
                        openWindow(id: "space")
                    } label: {
                        Label("Documents", systemImage: "doc.text")
                    }
                    .disabled(model.index.folderURL == nil)
                    Button {
                        openWindow(id: "concepts")
                    } label: {
                        Label("Concepts", systemImage: "sparkles.rectangle.stack")
                    }
                    .disabled(model.index.folderURL == nil)
                    Button {
                        openWindow(id: "authors")
                    } label: {
                        Label("Authors", systemImage: "person.2")
                    }
                    .disabled(model.index.folderURL == nil)
                    Button {
                        openWindow(id: "weave")
                    } label: {
                        Label("The Weave", systemImage: "asterisk")
                    }
                    .disabled(model.index.folderURL == nil)
                    Button {
                        openWindow(id: "bots")
                    } label: {
                        Label("Bots", systemImage: "brain.head.profile")
                    }
                    .disabled(model.index.folderURL == nil)
                    Button {
                        openWindow(id: "zz")
                    } label: {
                        Label("zzStructure", systemImage: "circle.grid.cross")
                    }
                }
            }
        }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.openFolder(url) }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                model.index.rescan()
                model.scanFolderForEPUBs()
            }
        }
    }

    /// The Library and Transcripts tabs: the timeline, newest first.
    private func documentList(transcriptsOnly: Bool) -> some View {
        let entries = model.index.timeline.reversed()
            .filter { !transcriptsOnly || isTranscript($0.doc) }
        return List(entries) { entry in
            Button {
                openWindow(id: "reader", value: entry.doc.id)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.doc.title)
                        .lineLimit(1)
                    Text("\(entry.doc.displayAuthor) · \(entry.doc.listedDateText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The opening panel: two tabs and nothing else. Journals lists every
/// venue on the shelf — tap one and its articles fill the space.
/// Articles is every article, alphabetically. The original documents
/// panel and Settings ride the right arm's chips (ArmMenuSpace).
struct VisionOpeningView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.scenePhase) private var scenePhase
    @State private var choosingFolder = false
    @State private var choosingEPUB = false
    @State private var shelf: Shelf = .journals
    /// The journal being opened (1 Dec 2026, Frode): its row shows a
    /// spinner until the room stands and the Library steps aside.
    @State private var openingVenue: String?

    private enum Shelf: Hashable { case articles, journals }
    /// The articles' order (3 Dec 2026, Frode: "must allow list by date
    /// added so user can find newer documents easily"): by title, or the
    /// newest on the shelf first, under the day each came.
    private enum ArticleOrder: String { case title, added }
    @AppStorage("visionLibraryArticleOrder") private var articleOrderRaw = ArticleOrder.title.rawValue

    var body: some View {
        Group {
            // Books already on the shelf show even before a community
            // folder is chosen — the folder feeds the shelf, it does not
            // gate it.
            if model.index.folderURL == nil, model.epubRecords.isEmpty {
                ContentUnavailableView {
                    Label("Nothing to Read Yet", systemImage: "books.vertical")
                } description: {
                    Text("Open an EPUB from Files or iCloud Drive, or choose the iCloud folder your community shares — everything published from a Mac appears here instantly.")
                } actions: {
                    Button("Open EPUB…") { choosingEPUB = true }
                    Button("Choose Folder…") { choosingFolder = true }
                }
            } else {
                // The tabs stand as a plain header ABOVE the content —
                // a safe-area inset here slid under the Journals tab's
                // own NavigationStack, the list overlapping the tabs.
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Picker("Showing", selection: $shelf) {
                            Text("Articles").tag(Shelf.articles)
                            Text("Journals").tag(Shelf.journals)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Button {
                            choosingEPUB = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .help("Open an EPUB from Files")
                        Button {
                            openWindow(id: "lineage3d")
                            // Everything else away while it stands (4 Dec 2026).
                            dismissWindow(id: "library")
                        } label: {
                            Image(systemName: "point.3.filled.connected.trianglepath.dotted")
                        }
                        .help("Lineage — the shelf's citation web, in 3D")
                        // The Information City (14 Dec 2026, Frode): the
                        // whole library as a city, opened as Lineage is.
                        Button {
                            openWindow(id: "informationCity")
                            dismissWindow(id: "library")
                        } label: {
                            Image(systemName: "building.2")
                        }
                        .help("Information City — the library as a city")
                        // The folder stands here always, not only in the
                        // empty state: once a single book is on the
                        // shelf the empty view is gone, and with it the
                        // only way back to a folder that stopped
                        // opening.
                        Button {
                            choosingFolder = true
                        } label: {
                            Image(systemName: "folder")
                        }
                        .help("Choose the iCloud folder your community shares")
                    }
                    .padding(.horizontal)
                    .padding(.top, 6)
                    // Room under the tabs (8 Dec 2026, Frode), so a pinch
                    // meant for Articles or Journals does not land on the
                    // first journal or article below.
                    .padding(.bottom, 26)
                    if case .unreachable(let path) = model.folderStatus {
                        folderLostNote(path: path)
                    }
                    // Under Articles only (4 Dec 2026, Frode).
                    if shelf == .articles { justAddedSection }
                    switch shelf {
                    case .articles: articlesList
                    case .journals: journalsList
                    }
                    // The whole shelf as one room: every paper, and every
                    // work they cite, each its own card.
                    Divider()
                    Button {
                        openFresh { model.openJournalVenue = VisionModel.libraryVenue }
                    } label: {
                        Label("Library", systemImage: "books.vertical")
                            .frame(maxWidth: .infinity)
                    }
                    .help("Every paper, and every work they cite, in one room")
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                }
            }
        }
        // The folder's picker on a view of its own (10 Dec 2026, Frode: the
        // folder could not be chosen, only an item): two fileImporters on
        // one view and visionOS presents only the last — the EPUB one below,
        // files only — whichever was asked for.
        .background {
            Color.clear
                .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
                    if case .success(let url) = result { model.openFolder(url) }
                }
        }
        // An EPUB opened directly — no community folder, no Mac: the
        // book imports on this device and opens at once. The reviewer's
        // path, and anyone's first minute with the app.
        .fileImporter(isPresented: $choosingEPUB,
                      allowedContentTypes: [.epub],
                      allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task {
                var lastRecord: EPUBRecord?
                for url in urls {
                    if let record = await model.openEPUBFile(at: url) { lastRecord = record }
                }
                if let lastRecord {
                    // A book opened straight off the file system names
                    // no journal more often than not; it opens in the
                    // room, and looks it, exactly as one that does.
                    openFresh { model.openInRoom(lastRecord) }
                }
            }
        }
        // Files' Open In / a shared EPUB lands here (the Info.plist
        // declares the type): same import, same immediate reading.
        .onOpenURL { url in
            // A link with its view (30 Nov 2026): the document opened in
            // the room at its paragraph, in the view the link carries.
            if url.scheme?.lowercased() == "origamitext" {
                if model.openLink(url) { stepAside() }
                return
            }
            guard url.isFileURL, url.pathExtension.lowercased() == "epub" else { return }
            Task {
                if let record = await model.openEPUBFile(at: url) {
                    model.openInRoom(record)
                    stepAside()
                }
            }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                model.index.rescan()
                model.scanFolderForEPUBs()
            }
        }
        // The arm menus stand from the start — a mixed space, so the
        // windows and volumes share the room with the chips.
        .task {
            await model.openRoom(with: openImmersiveSpace)
        }
    }

    /// Opens something new from the panel (5 Dec 2026, Frode: "close
    /// whatever was open when opening something new"): the room puts away
    /// every reading and what stands out of them, Lineage goes, and a
    /// moment later — the room's closing begun, so it cannot take the new
    /// reading with the old — `open` runs and the panel steps aside.
    private func openFresh(_ open: @escaping @MainActor () -> Void) {
        model.freshRoomStamp += 1
        dismissWindow(id: "lineage3d")
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            open()
            stepAside()
        }
    }

    /// The panel steps aside once the room's toolbar stands (8 Dec 2026,
    /// Frode: "put the toolbar aligned with where the user chooses"): the
    /// toolbar opens in the panel's place (its window replaces this one),
    /// so the panel waits for it — two seconds at most, for a room with
    /// no toolbar.
    private func stepAside() {
        Task { @MainActor in
            for _ in 0..<20 where !model.toolbarOnScreen {
                try? await Task.sleep(for: .milliseconds(100))
            }
            dismissWindow(id: "library")
        }
    }

    /// The folder was remembered and would not open. Said here, above
    /// the lists, because every other symptom — no journals, no
    /// articles, no documents — looks exactly like an empty shelf.
    private func folderLostNote(path: String) -> some View {
        HStack(spacing: 8) {
            Label("The community folder could not be reopened",
                  systemImage: "exclamationmark.triangle")
                .font(.callout)
            if !path.isEmpty {
                Text(path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button("Choose Folder Again…") { choosingFolder = true }
                .controlSize(.small)
        }
        .padding(.horizontal)
        .padding(.bottom, 6)
    }

    /// Journals: every venue on the shelf. Tap one for its articles —
    /// in the panel for now; the spatial Map view is being rebuilt on
    /// Author's basis.
    @ViewBuilder private var journalsList: some View {
        let venues = model.seriesVenues + model.venues + model.volumeVenues
        if venues.isEmpty {
            ContentUnavailableView {
                Label("No Journals Yet", systemImage: "newspaper")
            } description: {
                // The list is empty only when the shelf is: books that
                // name no journal now have a room of their own, so they
                // are never the reason nothing stands here.
                VStack(spacing: 6) {
                    Text("EPUBs in the community folder join the shelf on their own — iCloud may still be downloading them. Settings (on your right arm) shows the shelf and can rescan.")
                    Text(model.shelfDiagnostic)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            List(venues, id: \.self) { venue in
                let isBucket = venue == VisionModel.noJournalVenue
                let volume = model.volumeRecord(forVenue: venue)
                let seriesID = model.seriesID(forVenue: venue)
                Button {
                    guard openingVenue == nil else { return }
                    // The spinner drawn first: opening holds the main
                    // thread, so the room is stood a moment after.
                    openingVenue = venue
                    // Whatever stood open from before put away first.
                    model.freshRoomStamp += 1
                    dismissWindow(id: "lineage3d")
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(120))
                        // The articles take the Map; the panel steps aside
                        // — the right arm's Documents chip brings it back.
                        if let volume {
                            model.openArticles(of: volume)
                        } else if let seriesID {
                            // A series opens at its latest volume alone (2 Nov
                            // 2026): the bar's Volume ▸ All brings in the rest.
                            if let latest = model.seriesVolumes(seriesID).last {
                                model.openArticles(of: latest)
                            } else {
                                model.openSeries(seriesID)
                            }
                        } else {
                            model.openJournalVenue = venue
                        }
                        // Resumed once the main thread is free: the room stood.
                        try? await Task.sleep(for: .milliseconds(100))
                        openingVenue = nil
                        stepAside()
                    }
                } label: {
                    HStack {
                        // Its cover, small (8 Dec 2026, Frode): a volume's own,
                        // a series' latest volume's, else its newest article's.
                        if let cover = volume ?? seriesID.flatMap({ model.seriesVolumes($0).last })
                            ?? model.records(inVenue: venue).max(by: { $0.openedAt < $1.openedAt }) {
                            BookCoverThumbnail(
                                record: cover,
                                folder: VisionModel.epubsRoot.appendingPathComponent(cover.folder, isDirectory: true),
                                width: 30)
                        }
                        Label(seriesID.map { "\(model.venueTitle(venue)) — \(model.seriesVolumes($0).count) volumes" }
                                  ?? model.venueTitle(venue),
                              systemImage: seriesID != nil ? "square.stack.3d.down.right"
                                  : volume != nil ? "books.vertical"
                                  : isBucket ? "doc.text" : "newspaper")
                            .lineLimit(2)
                        Spacer()
                        if openingVenue == venue {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("\(model.records(inVenue: venue).count)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
                .disabled(openingVenue != nil && openingVenue != venue)
                .help(seriesID != nil
                      ? "Open every volume of this series in one hallway, each volume's articles on a plane of its own, the newest nearest"
                      : volume != nil
                      ? "Open this volume's articles on the Map, each its own card, as a journal's are"
                      : isBucket
                      ? "Open these articles on the Map — the same room, and the same interactions, a journal's articles stand in"
                      : "Open this journal's articles on the Map")
            }
        }
    }

    /// Articles: every article on the shelf, alphabetically by title.
    /// Recently Added (16 Nov 2026, Frode, as Just Added; seven days since
    /// 4 Dec 2026): every document that arrived on this headset in the last
    /// week, newest first, above the Articles tab only (4 Dec 2026, Frode:
    /// not under Journals) — a new paper is otherwise hard
    /// to find among the shelf's hundreds. It looks again every half minute,
    /// so each leaves as it turns a week old; with none, it is not there.
    @ViewBuilder private var justAddedSection: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let fresh = model.epubRecords
                .filter { context.date.timeIntervalSince($0.openedAt) < Self.justAddedWindow }
                .sorted { $0.openedAt > $1.openedAt }
            if !fresh.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("RECENTLY ADDED \u{00B7} \(fresh.count) IN THE LAST 7 DAYS")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 24)
                        .padding(.top, 6)
                    List(fresh) { record in
                        VisionShelfRow(record: record, open: {
                            openFresh { model.openAlone(record) }
                        }, openArticles: {
                            openFresh { model.openArticles(of: record) }
                        })
                        .badge(Text(Self.ago(record.openedAt, now: context.date)))
                    }
                    // Room for about six, the rest a scroll away.
                    .frame(height: min(CGFloat(fresh.count) * 66 + 20, 420))
                }
                Divider()
            }
        }
    }

    /// How long a document counts as just added: seven days (4 Dec 2026,
    /// Frode: "access more articles, particularly ones recently added";
    /// was ten minutes).
    private static let justAddedWindow: TimeInterval = 7 * 24 * 3600

    private static func ago(_ date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return "now" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) h" }
        let days = hours / 24
        return days == 1 ? "1 day" : "\(days) days"
    }

    @ViewBuilder private var articlesList: some View {
        let byAdded = articleOrderRaw == ArticleOrder.added.rawValue
        let records = model.epubRecords.sorted {
            if byAdded, $0.openedAt != $1.openedAt { return $0.openedAt > $1.openedAt }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        if records.isEmpty {
            ContentUnavailableView {
                Label("No Articles Yet", systemImage: "doc.text")
            } description: {
                VStack(spacing: 6) {
                    Text("EPUBs in the community folder join the shelf on their own.")
                    Text(model.shelfDiagnostic)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } actions: {
                Button("Open EPUB…") { choosingEPUB = true }
                Button("Choose Folder…") { choosingFolder = true }
            }
        } else {
            Picker("Order", selection: $articleOrderRaw) {
                Text("Title").tag(ArticleOrder.title.rawValue)
                Text("Date Added").tag(ArticleOrder.added.rawValue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 320)
            .padding(.horizontal)
            .padding(.bottom, 4)
            if byAdded {
                // Newest first, under the day each came onto the shelf.
                let days = Dictionary(grouping: records) { Calendar.current.startOfDay(for: $0.openedAt) }
                List {
                    ForEach(days.keys.sorted(by: >), id: \.self) { day in
                        Section(Self.dayTitle(day)) {
                            ForEach(days[day] ?? []) { record in shelfRow(record) }
                        }
                    }
                }
            } else {
                List(records) { record in shelfRow(record) }
            }
        }
    }

    /// "Today", "Yesterday", else the day itself.
    private static func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .abbreviated, time: .omitted)
    }

    private func shelfRow(_ record: EPUBRecord) -> some View {
                VisionShelfRow(record: record, open: {
                    // Opened on the same panel a journal's article is —
                    // the same paper, chrome and breadth — but in a room
                    // of its own, its journal's other articles not
                    // standing round it. The panel steps aside as it
                    // does for a journal; the right arm's Documents chip
                    // brings it back.
                    openFresh { model.openAlone(record) }
                }, openArticles: {
                    // A bound volume's room: its articles, each a card.
                    openFresh { model.openArticles(of: record) }
                })
    }
}

/// One shelf row: title and author, the reader's whole-document note
/// beneath, and — on a long pinch — Note… to write or rewrite it: a
/// comment on the book itself, no words selected, none needed. The
/// phone's PhoneShelfRow is the sibling; keep in step.
/// The bar at the foot of a volume's room: Select All, and Layout's
/// arrangements as a menu — a window may present one, where the cards'
/// attachments cannot. The Hallway does the work (`volumeBarRequest`).
struct VisionVolumeToolbar: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.physicalMetrics) private var metrics

    var body: some View {
        if model.toolbarCollapsed {
            // Folded: the `>` alone, on the window's own glass — no second
            // pane of its own (9 Nov 2026).
            Button {
                withAnimation(nil) { model.toolbarCollapsed = false }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .padding(6)
            .help("Open the bar")
        } else {
            fullBar
        }
    }

    private var fullBar: some View {
        barColumn
            // Where the bar stands, told to the room (16 Nov 2026): set-aside
            // cards bunch up behind it.
            .onGeometryChange3D(for: VisionModel.ToolbarAnchor?.self) { proxy in
                guard let transform = proxy.transform(in: .immersiveSpace) else { return nil }
                let size = proxy.size
                func metres(_ points: Double) -> Float {
                    Float(metrics.convert(CGFloat(points), to: .meters))
                }
                // SwiftUI's y runs down; the room's runs up.
                func room(_ p: Point3D) -> SIMD3<Float> {
                    SIMD3<Float>(metres(p.x), -metres(p.y), metres(p.z))
                }
                let bottom = Point3D(x: size.width / 2, y: size.height, z: 0).applying(transform)
                let rightEnd = Point3D(x: size.width, y: size.height, z: 0).applying(transform)
                let behind = Point3D(x: size.width / 2, y: size.height, z: -100).applying(transform)
                let b = room(bottom)
                let r = room(rightEnd) - b
                let k = room(behind) - b
                guard simd_length(r) > 0.01, simd_length(k) > 0.001 else { return nil }
                return VisionModel.ToolbarAnchor(bottom: b, right: simd_normalize(r),
                                                 back: simd_normalize(k), width: simd_length(r) * 2)
            } action: { anchor in
                if let anchor { model.noteToolbar(anchor) }
            }
    }

    private var barColumn: some View {
        VStack(spacing: 10) {
            roomRow
                .font(.system(size: 16))
                .buttonStyle(.plain)
                // Its whole width, always (2 Nov 2026): the window sizes to
                // the row, and no word is cut off.
                .fixedSize()
                .padding(.horizontal, 36)
                .frame(height: 56)
                .glassBackgroundEffect()
            if model.coloursShown {
                VisionColourStrip()
                    .fixedSize()
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    // A deeper foot (9 Nov 2026): a colour pinched and
                    // slipped a little downward stays on the bar instead of
                    // being drawn out into the room.
                    .padding(.bottom, 34)
                    .glassBackgroundEffect()
            }
        }
            .task { model.reloadConcepts() }
            // (The room's own concepts are read by the model as the room
            // changes — openJournalVenue — toolbar or no toolbar.)
    }

    /// Concepts: make one, look again for what the Mac has brought in —
    /// Knowledge Space's among them, with no file to choose (9 Nov 2026) —
    /// or put one of the library's into the room as a label.
    private var conceptsMenu: some View {
        Menu {
            Button("New Concept\u{2026}", systemImage: "plus") { openWindow(id: "new-concept") }
            Button("Add Keyword\u{2026}", systemImage: "text.badge.plus") { openWindow(id: "add-keyword") }
            // Every concept in the room at once (15 Nov 2026).
            Button("Show All Concepts", systemImage: "eye") { model.conceptsShown = true }
                .disabled(model.conceptsShown)
            Button("Hide All Concepts", systemImage: "eye.slash") { model.conceptsShown = false }
                .disabled(!model.conceptsShown)
            // Show Hidden (30 Nov 2026, Frode): the concepts put away one
            // by one with Hide This, back — as Objects ▸ Show Hidden.
            Toggle(isOn: Binding(get: { model.showHidden },
                                 set: { _ in model.volumeBarRequest = .init(action: .showHidden) })) {
                Label("Show Hidden", systemImage: "eye")
            }
            Button("Refresh from the Library", systemImage: "arrow.clockwise") {
                model.refreshConcepts()
            }
            Button("Clear Labels from the Room", systemImage: "xmark.circle") {
                model.clearSpaceLabels()
            }
            .disabled(!model.hasSpaceLabels)
            if let message = model.conceptsMessage {
                Text(message)
            }
            Divider()
            // The documents' own concepts first (15 Nov 2026): what the
            // EPUBs in the room define, library or not.
            Section("In This Document") {
                if model.roomTerms.isEmpty {
                    Text("This document defines no concepts")
                } else {
                    // One submenu per kind, so every concept is reachable.
                    ForEach(model.roomConceptKinds, id: \.kind) { entry in
                        Menu("\(VisionModel.conceptKindTitle(entry.kind)) (\(entry.count))") {
                            ForEach(model.roomTerms.filter { $0.kind == entry.kind }) { concept in
                                Button(concept.term) { model.addSpaceKeyword(concept.term) }
                            }
                        }
                    }
                    let unkinded = model.roomTerms.filter { $0.kind == nil }
                    if !unkinded.isEmpty {
                        Menu("Other (\(unkinded.count))") {
                            ForEach(unkinded) { concept in
                                Button(concept.term) { model.addSpaceKeyword(concept.term) }
                            }
                        }
                    }
                }
            }
            if model.libraryTerms.isEmpty {
                // Where the library would come from, so an empty one can be
                // put right on the Mac (29 Nov 2026).
                if let settings = model.librarySettings {
                    Text("Your library is empty: \(settings.setBy) keeps it in \(settings.conceptsSource), which holds no concepts. Choose Author\u{2019}s iCloud library there (Settings \u{25B8} Concepts).")
                } else {
                    Text("No concepts in the library yet \u{2014} your Mac shares its library through the community folder")
                }
            } else {
                Section("From the Library") {
                    ForEach(model.libraryTerms.prefix(60)) { concept in
                        Button(concept.term) { model.addSpaceKeyword(concept.term) }
                    }
                    if model.libraryTerms.count > 60 {
                        Text("and \(model.libraryTerms.count - 60) more")
                    }
                }
            }
        } label: {
            Text("Concepts")
        }
        .help("Make a concept, refresh the library (Knowledge Space's concepts arrive through your Mac), or put one into the room")
    }

    /// Room (19 Nov 2026, Frode): the physical room, its layouts, and the
    /// panels — what was the bar's Panels menu.
    private var roomMenu: some View {
        Menu {
            // Panels first, the room itself last (4 Dec 2026, Frode).
            // Panels (Frames until 18 Nov 2026, Frode): one for each kind —
            // authors, or a kind of concept — ticked while it stands; and
            // the reader's own, named, holding what is stuck to them.
            Section("Panels") {
                // The main panel first (4 Dec 2026, Frode): the Library, the
                // window Open with No Room leaves standing.
                Button("Main Panel", systemImage: "books.vertical") { openWindow(id: "library") }
                ForEach(RoomFrame.kinds, id: \.self) { kind in
                    Toggle(RoomFrame.title(of: kind), isOn: Binding(
                        get: { RoomFrames.shared.isShown(kind: kind) },
                        set: { _ in RoomFrames.shared.toggle(kind: kind) }))
                }
                // The papers' media, a panel for each (4 Dec 2026, Frode).
                Divider()
                ForEach(RoomFrame.mediaKinds, id: \.self) { kind in
                    Toggle(RoomFrame.title(of: kind), isOn: Binding(
                        get: { RoomFrames.shared.isShown(kind: kind) },
                        set: { _ in RoomFrames.shared.toggle(kind: kind) }))
                }
                Divider()
                Button("New Panel") { RoomFrames.shared.putUpPanel() }
                ForEach(RoomFrames.shared.panelsHere) { panel in
                    Toggle(panel.title, isOn: Binding(
                        get: { panel.isShown },
                        set: { _ in RoomFrames.shared.toggleShown(panel.id) }))
                }
                // Bring Here (30 Nov 2026, Frode): while finding the room is
                // not yet sure, any panel forced before the reader, found or
                // not — then carried to its place by hand.
                Menu("Bring Here") {
                    Button("Bring All Here") {
                        RoomFrames.shared.bringHere(RoomFrames.shared.frameIDsHere)
                    }
                    Divider()
                    ForEach(RoomFrames.shared.here.filter { $0.deleted != true }) { frame in
                        Button(frame.title) { RoomFrames.shared.bringHere([frame.id]) }
                    }
                }
                .disabled(RoomFrames.shared.here.isEmpty)
                .help("Stand a panel before you now, whether or not the headset has found its place")
                // Every panel into Move & Resize at once (16 Nov 2026).
                Toggle("Edit & Move", isOn: Binding(
                    get: { RoomFrames.shared.isEditingAll },
                    set: { _ in RoomFrames.shared.toggleEditAll() }))
                    .disabled(RoomFrames.shared.shownHere.isEmpty)
            }
            // Layouts (18 Nov 2026, Frode): the panels standing — the room's
            // context — saved, and any saved one brought back at once.
            Section("Layouts") {
                Button("Save Layout") { RoomFrames.shared.saveLayout() }
                    .disabled(RoomFrames.shared.shownHere.isEmpty)
                ForEach(RoomFrames.shared.layoutsHere) { layout in
                    Button(layout.name) { RoomFrames.shared.loadLayout(layout.id) }
                }
                Menu("Delete Layout") {
                    ForEach(RoomFrames.shared.layoutsHere) { layout in
                        Button(layout.name, role: .destructive) { RoomFrames.shared.deleteLayout(layout.id) }
                    }
                }
                .disabled(RoomFrames.shared.layoutsHere.isEmpty)
            }
            // The physical room the headset finds itself in.
            Section(PhysicalRooms.shared.currentName.map { "Room: \($0)" } ?? "Room: finding…") {
                Button("Scan for Room") { PhysicalRooms.shared.scanForRoom() }
                Button("Which Room Is This?") { PhysicalRooms.shared.askAgain() }
                Button("New Room Here") { PhysicalRooms.shared.startNewRoomHere() }
                Button("Show Panels Not Found") { PhysicalRooms.shared.revealMissing() }
                    .disabled(!PhysicalRooms.shared.isSettled)
                // The room's panels moved into place as one (30 Nov 2026).
                Button("Line Up Panels by Hand") { PhysicalRooms.shared.lineUp() }
                    .disabled(!PhysicalRooms.shared.canLineUp(PhysicalRooms.shared.current))
                // Opened without panels (19 Nov 2026): they come back here.
                Toggle("Show Panels", isOn: Binding(
                    get: { !RoomFrames.shared.panelsOff },
                    set: { RoomFrames.shared.panelsOff = !$0 }))
            }
        } label: {
            Text("Room")
        }
        .help("The room you are in, its layouts, and the panels on its walls")
    }

    /// A Sculpture's picture in its menu (30 Nov 2026, Frode), by its id.
    static func sculptureIcon(_ id: String) -> String {
        switch id {
        case "timeline": "rectangle.stack"
        case "meaning": "brain"
        case "themes": "tag"
        case "concepts": "lightbulb"
        case "authors": "person.2"
        case "people": "person.3"
        case "images": "photo"
        case "constellation": "sparkles"
        case "colours": "paintpalette"
        case "weight": "scalemass"
        case "landscape": "mountain.2"
        case "citations": "quote.opening"
        case "territory": "map"
        case "faults": "bolt.horizontal"
        case "exhibition": "building.columns"
        case "chandelier": "light.cylindrical.ceiling"
        default: "square.dashed"
        }
    }

    /// The room's row: Room first and Ask last; between them the
    /// keyword, the zones, and the arranging — Select All, Layout,
    /// Shapes — then where the room stands: Volume (All, or one).
    private var roomRow: some View {
        HStack(spacing: 40) {
            // No `<` to fold the bar any more (15 Nov 2026): the arm's
            // Hide Toolbar chit shows and hides it.
            // No Library here (8 Dec 2026, Frode): the arm's Documents
            // chit opens it.
            // Room (19 Nov 2026, Frode): the physical room and the panels.
            roomMenu
            // Contents (19 Nov 2026, Frode): which of the volume's zones stand
            // in the room — ticked while standing; a journal's, which has no
            // opening pages or appendices, dimmed, never hidden.
            Menu {
                ForEach(BoundVolume.Zone.allCases, id: \.self) { zone in
                    let on = model.shownZones.contains(zone)
                    Toggle(zone == .appendices ? "Other" : zone.title, isOn: Binding(
                        get: { on },
                        set: { if $0 { model.shownZones.insert(zone) } else { model.shownZones.remove(zone) } }))
                        .disabled(!model.isVolumeRoom)
                    if zone == .articles {
                        Toggle("Presentations", isOn: Binding(
                            get: { model.presentationsShown },
                            set: { model.presentationsShown = $0 }))
                            .disabled(!model.roomHasPresentations)
                    }
                }
            } label: {
                Text("Contents")
            }
            .help("Which parts of the volume stand in the room: its opening pages, articles, presentations and the rest")
            // (Authors left the bar 19 Nov 2026, Frode: the people among the
            // concepts cover them.)
            // Concepts, before Panels (18 Nov 2026, Frode).
            conceptsMenu
            // Select (15 Nov 2026, was the one Select All button): every
            // article, nothing, or one category's articles.
            Menu {
                Button("Select All") { model.volumeBarRequest = .init(action: .selectAll) }
                    .disabled(model.allArticlesSelected)
                Button("Deselect All") { model.volumeBarRequest = .init(action: .deselectAll) }
                // A family at a time (16 Nov 2026, Frode): the wall's
                // articles, the Other pieces, the authors' cards.
                Divider()
                Button("Articles") { model.volumeBarRequest = .init(action: .selectFamily("articles")) }
                Button("Other") { model.volumeBarRequest = .init(action: .selectFamily("other")) }
                    .disabled(!model.isVolumeRoom)
                Button("People") { model.volumeBarRequest = .init(action: .selectFamily("authors")) }
                Section("By Category") {
                    ForEach(model.tags.tags.filter(\.isOn)) { tag in
                        let count = model.roomTagCounts[tag.color] ?? 0
                        Button("\(tag.name) (\(count))") {
                            model.volumeBarRequest = .init(action: .selectCategory(tag.color))
                        }
                        .disabled(count == 0)
                    }
                }
                // The kinds of the document's own concepts (15 Nov 2026):
                // the articles naming any concept of that kind.
                Section("By Concept Kind") {
                    if model.roomConceptKinds.isEmpty {
                        Text("This document defines no concepts")
                    }
                    ForEach(model.roomConceptKinds, id: \.kind) { entry in
                        Button("\(VisionModel.conceptKindTitle(entry.kind)) (\(entry.count))") {
                            model.volumeBarRequest = .init(action: .selectConceptKind(entry.kind))
                        }
                    }
                }
            } label: {
                Text("Select")
            }
            .help("Select every article in the room, none, or the articles of one category")
            Menu {
                // Close In (9 Nov 2026): first, for the room grown too
                // spread out — the nodes nearer one another, each time.
                Button("Close In") { model.volumeBarRequest = .init(action: .closeIn) }
                // Widen and Widen Depth (9 Nov 2026): the other way — across
                // every dimension, or in depth alone, time kept in order.
                Button("Widen") { model.volumeBarRequest = .init(action: .widen) }
                Button("Widen Depth") { model.volumeBarRequest = .init(action: .widenDepth) }
                Button("Close In Depth") { model.volumeBarRequest = .init(action: .closeInDepth) }
                Section("By") {
                    ForEach(model.layoutArrangements) { choice in
                        Button(choice.title) {
                            model.volumeBarRequest = .init(action: .arrange(choice.id))
                        }
                    }
                }
                Section("Views") {
                    ForEach(model.layoutViews) { choice in
                        Button(choice.title) {
                            model.volumeBarRequest = .init(action: .view(choice.id))
                        }
                    }
                    // Each time, the room a third closer in (2 Nov 2026).
                    Button("Compact") { model.volumeBarRequest = .init(action: .compact) }
                }
                // Retro (2 Nov 2026): Author's neon palettes for the cards.
                Section("Retro") {
                    Button {
                        model.retroName = nil
                    } label: {
                        if model.retroName == nil { Label("Off", systemImage: "checkmark") } else { Text("Off") }
                    }
                    ForEach(VisionModel.RetroPalette.all, id: \.name) { palette in
                        Button {
                            model.retroName = palette.name
                        } label: {
                            if model.retroName == palette.name {
                                Label(palette.name, systemImage: "checkmark")
                            } else {
                                Text(palette.name)
                            }
                        }
                    }
                }
                // Arrange in Front (11 Nov 2026): the whole room, as it
                // stands, carried before the reader, starting 1 m away.
                Divider()
                Button("Arrange in Front") { model.volumeBarRequest = .init(action: .arrangeInFront) }
                // Re-Center (15 Nov 2026): the room as it is, close in front.
                Button("Re-Center") { model.volumeBarRequest = .init(action: .reCenter) }
                // Remove Ghosts (15 Nov 2026): the faint titles lifted cards
                // leave in their slots, gone — each card back in its place.
                Button("Remove Ghosts") { model.volumeBarRequest = .init(action: .removeGhosts) }
            } label: {
                Text("Arrange")
            }
            .help("Arrange the selected articles — every article when none is selected — or the whole wall")
            // Sculptures (8 Nov 2026): the room's form — Hallway (the room
            // as it first stood, time in depth), or the papers gathered by
            // what they share; only Hallway orders by time. Shapes, beside
            // it, is now the papers' own shape alone.
            Menu {
                // Each with its picture (30 Nov 2026, Frode), ticked while it stands.
                ForEach(model.shapeChoices) { choice in
                    Toggle(isOn: Binding(get: { model.currentShapeID == choice.id },
                                         set: { _ in model.volumeBarRequest = .init(action: .shape(choice.id)) })) {
                        Label(choice.title, systemImage: Self.sculptureIcon(choice.id))
                    }
                    // Dimmed, never hidden, while its data is not there.
                    .disabled(!model.shapeAvailable.contains(choice.id))
                }
                // Connect to Ground (Frode, 9 Nov 2026): stands to the floor
                // under any Sculpture; the Exhibition has them whatever this says.
                Divider()
                let inExhibition = model.currentShapeID == "exhibition"
                // The Chandelier (27 Nov 2026) hangs from the ceiling always.
                let inChandelier = model.currentShapeID == "chandelier"
                Toggle(isOn: Binding(get: { !inChandelier && (model.roomGrounded || (inExhibition && !model.roomCeiling)) },
                                     set: { _ in model.volumeBarRequest = .init(action: .toggleGrounded) })) {
                    Label("Connect to Ground", systemImage: "arrow.down.to.line")
                }
                .disabled(inExhibition || inChandelier)
                // Connect to Ceiling (9 Nov 2026): lines up to the ceiling,
                // no plate there — in the Exhibition, in place of the stands.
                Toggle(isOn: Binding(get: { model.roomCeiling || inChandelier },
                                     set: { _ in model.volumeBarRequest = .init(action: .toggleCeiling) })) {
                    Label("Connect to Ceiling", systemImage: "arrow.up.to.line")
                }
                .disabled(inChandelier)
            } label: {
                Text("Sculptures")
            }
            .help("Give the room a form: Hallway, or the articles gathered by meaning, theme, concept, author or the people they mention")
            // Shapes: how each paper stands, wherever the Sculpture put it —
            // a card, a coloured sphere or title, a blob, a cover, Fast.
            Menu {
                // Each with its picture (30 Nov 2026, Frode), ticked while worn.
                ForEach(VisionModel.CardLook.allCases.filter { $0 != .cynapse }, id: \.self) { look in
                    Toggle(isOn: Binding(get: { model.roomCardLook == look }, set: { _ in
                        // A Shape chosen in the Fast FoT '26 hallway keeps
                        // the hallway and wears the Shape.
                        if model.openSeriesID != nil, model.hallwayStyle == .fot26 {
                            model.hallwayStyle = .fot26Cards
                        }
                        model.cardLook = look
                    })) {
                        Label(look.title, systemImage: look.icon)
                    }
                }
                // Show Hidden (30 Nov 2026, Frode): at the list's foot — a
                // toggle (1 Dec 2026).
                Divider()
                Toggle(isOn: Binding(get: { model.showHidden },
                                     set: { _ in model.volumeBarRequest = .init(action: .showHidden) })) {
                    Label("Show Hidden", systemImage: "eye")
                }
                // Set Aside (1 Dec 2026, Frode): the papers set aside no
                // longer peek under the bar — each listed here, chosen to
                // bring it back. Dimmed, never hidden, while there are none.
                let asideIDs = model.setAsideIDs.sorted {
                    (model.record(forDocID: $0)?.title ?? $0)
                        .localizedCaseInsensitiveCompare(model.record(forDocID: $1)?.title ?? $1) == .orderedAscending
                }
                Menu {
                    ForEach(asideIDs, id: \.self) { id in
                        Button(model.record(forDocID: id)?.title ?? id) {
                            model.toggleSetAside(id)
                            model.volumeStamp += 1
                        }
                    }
                } label: {
                    Label("Set Aside", systemImage: "tray")
                }
                .disabled(asideIDs.isEmpty)
                // Bounce (4 Dec 2026, Frode): at the foot, a special effect —
                // the papers hop up to 2 cm to the music the room hears.
                Divider()
                Toggle(isOn: Binding(get: { model.bounce }, set: { model.bounce = $0 })) {
                    Label("Bounce", systemImage: "music.note")
                }
            } label: {
                Text("Objects")
            }
            // A refused microphone is often a slip (4 Dec 2026, Frode): the
            // system asks only once, so the way to allow it is offered here.
            .alert("Bounce Needs the Microphone",
                   isPresented: Binding(get: { model.bounceMicRefused },
                                        set: { model.bounceMicRefused = $0 })) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Not Now", role: .cancel) {}
            } message: {
                Text("The microphone was not allowed, and visionOS asks only once. Turn on Microphone in Reader's settings, then choose Bounce again. Only how loud the room is is measured — nothing is recorded or kept.")
            }
            .help("The papers' shape: cards, spheres, coloured titles, blobs, covers, Fast plates, or solid spheres that bounce off the room")
            // While on, each is ringed as well as filled (4 Nov 2026), so a
            // live attribute reads at a glance.
            Toggle("Colors", isOn: Binding(get: { model.coloursShown }, set: { model.coloursShown = $0 }))
                .toggleStyle(.button)
                .liveRing(model.coloursShown)
                .help("The colours, beneath the bar: which is which, and lines to every paper of one")
            Toggle("Rel. Size", isOn: Binding(get: { model.sizeByLength },
                                                 set: { model.sizeByLength = $0 }))
                .toggleStyle(.button)
                .liveRing(model.sizeByLength)
                .help("Scale each card by its paper's length: the shortest smallest, the longest largest")
            // Where the room stands in the collection: back out to the
            // whole book (in a series' room, the chosen card's volume), or
            // up to every volume of its series. Dimmed where they lead
            // nowhere.
            // Volume (2 Nov 2026): All — every volume of the series in one
            // room — then each volume alone, the room standing checked.
            // Dimmed where the room is not a series' or one of its volumes.
            let seriesID = model.openSeriesID
                ?? model.openVolume.flatMap { model.boundVolume(for: $0)?.series?.id }
            let volumes = seriesID.map { model.seriesVolumes($0) } ?? []
            Menu {
                // All, and the FoT '26 hallways (11 Nov 2026): every volume
                // nearer and closer together, Fast plates or the chosen Shapes.
                ForEach([(VisionModel.HallwayStyle.standard, "All"),
                         (.fot26, "All, FOT '26"),
                         (.fot26Cards, "All, FOT '26 Cards"),
                         // Floating (30 Nov 2026, Frode): experimental — the
                         // articles and concepts round and in the room.
                         (.floating, "All, Floating")], id: \.0) { style, title in
                    Button {
                        if let seriesID { model.openSeries(seriesID, style: style) }
                    } label: {
                        if model.openSeriesID != nil && model.hallwayStyle == style {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                    .disabled(volumes.count < 2)
                }
                Divider()
                ForEach(volumes, id: \.id) { volume in
                    Button {
                        model.openArticles(of: volume)
                    } label: {
                        if model.openVolume?.id == volume.id {
                            Label(volume.title, systemImage: "checkmark")
                        } else {
                            Text(volume.title)
                        }
                    }
                }
            } label: {
                Text("Vol")
            }
            .disabled(volumes.isEmpty)
            .help("All the series' volumes in one room — or the FOT '26 hallway, the newest 1 m away and each older volume 30 cm behind — or one volume alone")
            Button("Ask") {
                model.assistantFocusID = nil
                openWindow(id: "volume-assistant")
            }
            // The assistant reads a series' index — volumes only, for now.
            .disabled(!model.isVolumeRoom)
            .help("Ask about the articles of every volume in this series")
            // Hyperbolic (30 Nov 2026, Frode, after Mark): set apart at the
            // bar's right end, in Cynapse's blue. On, the series stands as
            // Floating in hyperbolic space — a ball before the reader.
            Divider().frame(height: 28)
            HyperbolicToggle(seriesID: seriesID, enabled: volumes.count >= 2 || model.hyperbolicRoom)
            // Traversal (1 Dec 2026, Frode): beside Hyperbolic, the walk
            // from concept to concept.
            TraversalToggle(seriesID: seriesID, enabled: volumes.count >= 2 || model.traversalRoom)
        }
    }
}

/// The room stood again when the app comes back (1 Dec 2026, Frode): on
/// the toolbar's window, the one visionOS restores. Leaving the app closes
/// the immersive space, and returning had brought back the toolbar alone.
private struct ReopensRoom: ViewModifier {
    @Environment(VisionModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task { await model.openRoom(with: openImmersiveSpace) }
            .onChange(of: scenePhase) {
                guard scenePhase == .active else { return }
                Task { await model.openRoom(with: openImmersiveSpace) }
            }
    }
}

/// The bar's Hyperbolic toggle (30 Nov 2026, Frode), in a view of its own
/// so the bar's row still type-checks: the icon and its word, in Cynapse's
/// blue while on — and while the room is laid, "Forming Hyperbolic" alone,
/// in the same space, steady: the lay-out holds the main thread, so
/// nothing about it may need a frame after the first (1 Dec 2026).
private struct HyperbolicToggle: View {
    @Environment(VisionModel.self) private var model
    let seriesID: String?
    let enabled: Bool

    private var isOn: Bool {
        model.hyperbolicRoom && model.openSeriesID != nil && model.hallwayStyle == .floating
    }

    var body: some View {
        let blue = Color(red: 0.45, green: 0.6, blue: 1.0)
        Toggle(isOn: Binding(get: { isOn }, set: { model.setHyperbolic($0, seriesID: seriesID) })) {
            // Both labels always laid out, one seen (1 Dec 2026, Frode): the
            // button keeps the wider one's size, so the swap is a single
            // frame — no resize of the bar's window for the lay-out's
            // freeze to catch half done.
            ZStack {
                Text("Forming Hyperbolic")
                    .foregroundStyle(blue)
                    .opacity(model.hyperbolicLoading ? 1 : 0)
                HStack(spacing: 6) {
                    Image(systemName: "circle.circle")
                    Text("Hyperbolic")
                }
                .foregroundStyle(isOn ? blue : Color.primary)
                .opacity(model.hyperbolicLoading ? 0 : 1)
            }
            .transaction { $0.animation = nil }
        }
        .toggleStyle(.button)
        .liveRing(isOn)
        // Always able to turn off, wherever the room stands.
        .disabled(!enabled)
        .help("The series' articles and concepts in hyperbolic space: a ball before you, what is near its centre large, the rest drawn in toward its edge. Pinch a dot to bring it to the centre; pinch it again to go home")
    }
}

/// The bar's Traversal toggle (1 Dec 2026, Frode), made as Hyperbolic's:
/// "Forming Traversal" alone while the room is laid, both labels always
/// laid out so the bar never resizes mid-freeze.
private struct TraversalToggle: View {
    @Environment(VisionModel.self) private var model
    let seriesID: String?
    let enabled: Bool

    private var isOn: Bool {
        model.traversalRoom && model.openSeriesID != nil && model.hallwayStyle == .floating
    }

    var body: some View {
        let blue = Color(red: 0.45, green: 0.6, blue: 1.0)
        Toggle(isOn: Binding(get: { isOn }, set: { model.setTraversal($0, seriesID: seriesID) })) {
            ZStack {
                Text("Forming Traversal")
                    .foregroundStyle(blue)
                    .opacity(model.traversalLoading ? 1 : 0)
                HStack(spacing: 6) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                    Text("Traversal")
                }
                .foregroundStyle(isOn ? blue : Color.primary)
                .opacity(model.traversalLoading ? 0 : 1)
            }
            .transaction { $0.animation = nil }
        }
        .toggleStyle(.button)
        .liveRing(isOn)
        .disabled(!enabled)
        .help("Every defined concept on a wall, alphabetically. Pinch one: it stands alone at the centre, with the documents using it and the concepts they share round it. Pinch another to walk on; two pinches open a document, or ask for suggestions on a concept")
    }
}

/// Concepts ▸ Add Keyword… (19 Nov 2026, Frode): a word spoken or typed
/// into the room, where it stands as a card — the field that was in the
/// bar.
struct VisionAddKeywordView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var keyword = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Keyword").font(.title2.weight(.semibold))
            TextField("Speak or type a keyword", text: $keyword)
                .textFieldStyle(.roundedBorder)
                .font(.title3)
                .submitLabel(.done)
                .onSubmit(add)
            HStack {
                Button("Cancel") { dismissWindow() }
                Spacer()
                Button("Add", action: add)
                    .buttonStyle(.borderedProminent)
                    .disabled(keyword.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(28)
        .frame(width: 520)
    }

    private func add() {
        let word = keyword.trimmingCharacters(in: .whitespaces)
        guard !word.isEmpty else { return }
        model.addSpaceKeyword(word)
        keyword = ""
        dismissWindow()
    }
}

/// The series assistant. With an article chosen (a card's Similar), the
/// articles most like it across every volume of the series stand ready at
/// once — no model needed. A question is answered by the chosen model
/// (OrigamiLLM) from the articles it is most about, which it names by
/// number; every article named opens with a tap, in whichever volume.
struct VisionVolumeAssistant: View {
    @Environment(VisionModel.self) private var model
    @State private var question = ""
    @State private var answer = ""
    @State private var answeredBy = ""
    @State private var sources: [SeriesIndex.Entry] = []
    @State private var asking = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let index = model.seriesIndex {
                        if let focus = model.assistantFocusID, let entry = index.entry(focus) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Like “\(entry.title)”")
                                    .font(.headline)
                                ForEach(index.similar(to: focus)) { row($0) }
                            }
                        }
                        askField(index)
                        if asking && answer.isEmpty { ProgressView() }
                        if !answer.isEmpty {
                            Text(answer)
                                .textSelection(.enabled)
                            if !answeredBy.isEmpty {
                                Text("Answered by \(answeredBy), from the articles below.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let failure {
                            Text(failure).foregroundStyle(.red)
                        }
                        if !sources.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Articles").font(.headline)
                                ForEach(named(in: answer)) { row($0) }
                            }
                        }
                    } else {
                        ProgressView("Reading the series…")
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(24)
            }
            .navigationTitle(model.seriesIndex?.name ?? "Assistant")
        }
        .task { model.prepareSeriesIndex() }
    }

    private func askField(_ index: SeriesIndex) -> some View {
        HStack {
            TextField("Ask about the series — “which articles are like this one?”",
                      text: $question)
                .textFieldStyle(.roundedBorder)
                .onSubmit { ask(index) }
            Button("Ask") { ask(index) }
                .disabled(asking || question.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    /// One article: tap to read it, in its own volume's room.
    private func row(_ entry: SeriesIndex.Entry) -> some View {
        Button {
            model.openPiece(entry.id)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).lineLimit(2)
                Text([entry.volumeName, entry.byline].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
    }

    /// The articles the answer names by number — every source when it
    /// names none.
    private func named(in answer: String) -> [SeriesIndex.Entry] {
        let numbers = answer.matches(of: /\[(\d+)\]/).compactMap { Int($0.1) }
        var seen = Set<Int>()
        let picked = numbers.filter { seen.insert($0).inserted }
            .compactMap { sources.indices.contains($0 - 1) ? sources[$0 - 1] : nil }
        return picked.isEmpty ? sources : picked
    }

    private func ask(_ index: SeriesIndex) {
        let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !asked.isEmpty, !asking else { return }
        // The article in hand first, then those most like it, then those
        // the question itself is about — a dozen at most.
        var picked: [SeriesIndex.Entry] = []
        if let focus = model.assistantFocusID, let entry = index.entry(focus) {
            picked = [entry] + index.similar(to: focus, limit: 8)
        }
        answer = ""
        answeredBy = ""
        failure = nil
        asking = true
        let focusLine = model.assistantFocusID == nil ? ""
            : "\nThe reader is looking at article [1]."
        let instructions = """
            You are the reading assistant in Origami Text, helping someone read \(index.name), \
            a series of volumes of short articles by many authors. Answer only from the numbered \
            articles given. Name the articles you draw on by their numbers in square brackets, \
            like [3], with their volume. If the articles do not answer the question, say so \
            plainly. Be brief.
            """
        Task {
            picked += await index.search(asked, limit: 10)
            var seen = Set<String>()
            picked = Array(picked.filter { seen.insert($0.id).inserted }.prefix(12))
            sources = picked
            let prompt = "Question: \(asked)\(focusLine)\n\nArticles:\n" + SeriesIndex.briefing(picked)
            do {
                let result = try await OrigamiLLM.shared.respond(
                    instructions: instructions, to: prompt,
                    onPartial: { partial in answer = partial })
                answer = result.text
                answeredBy = result.modelName
            } catch {
                failure = error.localizedDescription
            }
            asking = false
        }
    }
}

private struct VisionShelfRow: View {
    @Environment(VisionModel.self) private var model
    let record: EPUBRecord
    let open: () -> Void
    let openArticles: () -> Void
    @State private var editingNote = false
    @State private var noteDraft = ""

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 12) {
                // Its cover at the head of the row (8 Dec 2026).
                BookCoverThumbnail(
                    record: record,
                    folder: VisionModel.epubsRoot.appendingPathComponent(record.folder, isDirectory: true),
                    width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.title)
                        .lineLimit(2)
                    Text(record.author)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let bound = model.boundVolume(for: record) {
                        Text("\(bound.works.count) articles")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let note = model.documentNote(forAddress: record.id)?.body?.value {
                        Text(note)
                            .font(.caption)
                            .italic()
                            .foregroundStyle(.tertiary)
                            .lineLimit(2)
                    }
                }
            }
        }
        .contextMenu {
            Button("Articles", systemImage: "square.grid.3x3", action: openArticles)
                .disabled(model.boundVolume(for: record) == nil)
            Button(model.documentNote(forAddress: record.id) == nil
                   ? "Note\u{2026}" : "Edit Note\u{2026}") {
                noteDraft = model.documentNote(forAddress: record.id)?.body?.value ?? ""
                editingNote = true
            }
        }
        .sheet(isPresented: $editingNote) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 10) {
                    Text(record.title)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    TextEditor(text: $noteDraft)
                        .font(.body)
                }
                .padding()
                .navigationTitle("Note")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { editingNote = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        // Save with emptied text removes the note.
                        Button("Save") {
                            model.setDocumentNote(noteDraft, forAddress: record.id)
                            editingNote = false
                        }
                    }
                }
            }
            .frame(minWidth: 460, minHeight: 320)
        }
    }
}

// MARK: - The arm menus

/// A forearm command rendered as in Interatlas and Author: a word on a
/// semi-transparent glass panel with a thin frame. Non-interactive
/// itself; the tap is handled by the collision on the entity it rides.
struct ArmChip: View {
    let text: String
    var active: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(.white)
            .fixedSize()
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 16).fill(.regularMaterial))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(.white.opacity(active ? 0.9 : 0.35),
                                  lineWidth: active ? 2 : 1)
            )
            .allowsHitTesting(false)
    }
}

/// The arm menus, Interatlas and Author's pattern: hand tracking seats
/// chips on the right wrist — Settings, and Documents (the original
/// documents panel, back again) — tucked just under the forearm, a
/// little up from the wrist, exactly where Interatlas rides its
/// Settings and Scale. A mixed immersive space, so the chips share the
/// room with every window and volume.
/// The one immersive scene: the arm menus riding the right wrist —
/// Settings and Documents as pinchable chips, Interatlas's layout. The
/// journal-in-space experiment is out; the spatial Map view starts
/// fresh on Author's basis.
struct OrigamiSpaceView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var tracking: SpatialTrackingSession?
    @State private var layoutTick: EventSubscription?

    var body: some View {
        RealityView { content, attachments in
            let session = SpatialTrackingSession()
            _ = await session.run(SpatialTrackingSession.Configuration(tracking: [.hand]))
            tracking = session

            // The wrist carries the chips; the knuckle gives the arm's
            // direction, so the chips lie along the forearm however the
            // arm turns — Interatlas's layout, measurements and all.
            let wrist = AnchorEntity(.hand(.right, location: .joint(for: .wrist)))
            let knuckle = AnchorEntity(.hand(.right, location: .joint(for: .middleFingerKnuckle)))
            content.add(wrist)
            content.add(knuckle)

            func chip(_ name: String) -> Entity {
                let item = Entity()
                item.name = name
                item.components.set(CollisionComponent(
                    shapes: [.generateBox(size: SIMD3<Float>(0.10, 0.04, 0.04))]))
                item.components.set(InputTargetComponent())
                item.components.set(HoverEffectComponent())
                wrist.addChild(item)
                if let face = attachments.entity(for: name) {
                    // Attachments render life-size; shrink to forearm
                    // scale and keep the words facing the reader.
                    face.components.set(BillboardComponent())
                    face.scale = SIMD3<Float>(repeating: 0.32)
                    face.setParent(item)
                    face.position = .zero
                }
                return item
            }
            let settings = chip("arm.settings")
            let documents = chip("arm.documents")

            // Interatlas's wrist-band math, each frame: alongArm points
            // toward the elbow, lift is world-up made perpendicular to
            // the arm.
            layoutTick = content.subscribe(to: SceneEvents.Update.self) { _ in
                guard wrist.isAnchored, knuckle.isAnchored else { return }
                let fingerWorld = knuckle.position(relativeTo: nil) - wrist.position(relativeTo: nil)
                let fingerLocal = wrist.convert(direction: fingerWorld, from: nil)
                let alongArm: SIMD3<Float> = fingerLocal.x >= 0 ? SIMD3(-1, 0, 0) : SIMD3(1, 0, 0)
                var lift = wrist.convert(direction: SIMD3<Float>(0, 1, 0), from: nil)
                lift -= alongArm * simd_dot(lift, alongArm)
                let len = simd_length(lift)
                guard len > 1e-5 else { return }
                lift /= len
                settings.position = alongArm * 0.05 - lift * 0.11
                documents.position = alongArm * 0.14 - lift * 0.11
            }
        } attachments: {
            Attachment(id: "arm.settings") { ArmChip(text: "Settings") }
            Attachment(id: "arm.documents") { ArmChip(text: "Documents") }
        }
        .gesture(SpatialTapGesture().targetedToAnyEntity().onEnded { value in
            switch value.entity.name {
            case "arm.settings": openWindow(id: "settings")
            // The way back: the opening panel (Journals and Articles).
            // The letters-era panel lives on in Settings.
            case "arm.documents": openWindow(id: "library")
            default: break
            }
        })
    }
}

/// Settings, from the right arm's chip: the community folder and the
/// space's card lines.
/// The Sankey's data dialog — Liquid Information's Ask-for-Data, here:
/// the series pairs standing on the corridor, each removable, and a
/// field that fetches a new city's yearly min/max temperatures from
/// Open-Meteo. One pair to begin with; the diagram takes as many as
/// the reader asks for. Lives in the Settings window's Graph Data tab.
struct VisionDataView: View {
    @Environment(VisionModel.self) private var model
    /// Which graph the dialog curates — "left" or "right", chosen by
    /// the picker atop the list (the arm chips that used to decide are
    /// gone). Untagged series stand on both graphs and so appear under
    /// either choice.
    @AppStorage("graphDataWall") private var wall = "left"

    @State private var city = ""
    @State private var isFetching = false
    @State private var status: String?
    /// The sample being fetched right now, by id — one at a time.
    @State private var fetchingSample: String?
    /// Sankey widths or a traditional line graph — read by the Map's
    /// diagram, redrawn the moment it changes.
    @AppStorage("timeSpreadStyle") private var timeSpreadStyleRaw =
        TimeSpreadStyle.sankey.rawValue
    /// Lanes apart, or every data set overlaid in one field.
    @AppStorage("timeSpreadLayout") private var timeSpreadLayoutRaw =
        TimeSpreadLayout.lanes.rawValue
    @AppStorage("visionTheme") private var visionThemeRaw = VisionTheme.light.rawValue
    /// What lies written on the physical floor beneath the corridor —
    /// three bands: left, middle, right.
    @AppStorage("floorShow") private var floorShowRaw = FloorShow.world.rawValue
    @AppStorage("floorShowMiddle") private var floorShowMiddleRaw = FloorShow.nothing.rawValue
    @AppStorage("floorShowRight") private var floorShowRightRaw = FloorShow.nothing.rawValue
    /// The snap-to-wall option, one per graph — this dialog offers its
    /// own side's.
    @AppStorage("graphSnapWallLeft") private var snapWallLeft = false
    @AppStorage("graphSnapWallRight") private var snapWallRight = false

    var body: some View {
        NavigationStack {
            List {
                Section("Graph") {
                    Picker("Graph", selection: $wall) {
                        Text("Left Graph").tag("left")
                        Text("Right Graph").tag("right")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Section("Presentation") {
                    Picker("Style", selection: $timeSpreadStyleRaw) {
                        ForEach(TimeSpreadStyle.allCases) { style in
                            Text(style.displayName).tag(style.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    Picker("Layout", selection: $timeSpreadLayoutRaw) {
                        ForEach(TimeSpreadLayout.allCases) { layout in
                            Text(layout.displayName).tag(layout.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    Picker("Theme", selection: $visionThemeRaw) {
                        ForEach(VisionTheme.allCases) { theme in
                            Text(theme.displayName).tag(theme.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    Picker("Left Timeline", selection: $floorShowRaw) {
                        ForEach(FloorShow.allCases) { show in
                            Text(show.displayName).tag(show.rawValue)
                        }
                        ForEach(model.userFloorEntries) { entry in
                            Text(entry.name).tag("user:" + entry.slug)
                        }
                    }
                    Picker("Middle Timeline", selection: $floorShowMiddleRaw) {
                        ForEach(FloorShow.allCases) { show in
                            Text(show.displayName).tag(show.rawValue)
                        }
                        ForEach(model.userFloorEntries) { entry in
                            Text(entry.name).tag("user:" + entry.slug)
                        }
                    }
                    Picker("Right Timeline", selection: $floorShowRightRaw) {
                        ForEach(FloorShow.allCases) { show in
                            Text(show.displayName).tag(show.rawValue)
                        }
                        ForEach(model.userFloorEntries) { entry in
                            Text(entry.name).tag("user:" + entry.slug)
                        }
                    }
                    Toggle("Snap to wall",
                           isOn: wall == "left" ? $snapWallLeft : $snapWallRight)
                }
                Section("Data lines — each year a point on the corridor") {
                    let mine = (model.sankey?.pairs ?? []).filter { entry in
                        entry.series.contains { $0.wall == nil || $0.wall == wall }
                    }
                    if !mine.isEmpty {
                        ForEach(mine, id: \.pair) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name)
                                    Text(span(of: entry.series))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    model.removeSankeyPair(entry.pair)
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    } else {
                        Text("No data lines on this graph yet — add a sample below, or ask for a city's temperatures.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Samples — the last 150 years") {
                    ForEach(SankeySpace.sampleFlows) { sample in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sample.name)
                                Text(sample.note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.sankey?.series.contains(where: {
                                $0.pair == sample.id && ($0.wall == nil || $0.wall == wall)
                            }) == true {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.secondary)
                            } else if fetchingSample == sample.id {
                                ProgressView().controlSize(.small)
                            } else {
                                Button("Add") { addSample(sample) }
                                    .buttonStyle(.borderless)
                                    .disabled(fetchingSample != nil)
                            }
                        }
                    }
                }
                Section("Ask for data") {
                    HStack {
                        TextField("A city — yearly min/max temperatures", text: $city)
                            .onSubmit { ask() }
                        Button("Add") { ask() }
                            .disabled(city.trimmingCharacters(in: .whitespaces).isEmpty
                                      || isFetching)
                    }
                    if isFetching {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Fetching the archive\u{2026}")
                                .foregroundStyle(.secondary)
                        }
                    } else if let status {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("Weather data by Open-Meteo.com")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .navigationTitle("Graph Data")
        }
    }

    private func span(of series: [SankeySpace.Series]) -> String {
        let years = series.flatMap { $0.values.map(\.year) }
        guard let first = years.min(), let last = years.max() else { return "" }
        let unit = series.first?.unit ?? ""
        return "min and max \(unit), \(first)\u{2013}\(last)"
    }

    private func ask() {
        let name = city.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !isFetching else { return }
        isFetching = true
        status = nil
        Task { @MainActor in
            defer { isFetching = false }
            do {
                try await model.addSankeyCity(name, wall: wall)
                status = "Added \(name)."
                city = ""
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func addSample(_ sample: SankeySpace.SampleFlow) {
        guard fetchingSample == nil else { return }
        fetchingSample = sample.id
        status = nil
        Task { @MainActor in
            defer { fetchingSample = nil }
            do {
                try await model.addSampleFlow(sample, wall: wall)
                status = "Added \(sample.name)."
            } catch {
                status = error.localizedDescription
            }
        }
    }
}

struct VisionSettingsView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage("xrMaxTitleLines") private var maxTitleLines = 2
    @AppStorage("xrMaxAuthorLines") private var maxAuthorLines = 1
    /// The Reading Desk's dress — worn while a document is read alone.
    @AppStorage("readingDeskTheme") private var deskThemeRaw =
        ReadingDeskTheme.light.rawValue
    /// Swap Arms: every wrist chip on the opposite forearm. The Map's
    /// ArmMenu watches this key and flips live.
    @AppStorage("armMenuInverted") private var armMenuInverted = false
    @AppStorage(FistGrab.leftHandCarriesKey) private var leftHandCarries = false
    @State private var choosingFolder = false

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                generalTab
            }
            // The graphs' data dialog — its arm chips are gone; this
            // tab is the one door.
            Tab("AI", systemImage: "sparkles") {
                // The model the headset reads with — Apple's on-device
                // model, or a server such as Ollama on the Mac, added by
                // its .local address (localhost is the headset itself).
                Form {
                    LLMModelSettingsSections()
                }
            }
            Tab("Graph Data", systemImage: "chart.line.uptrend.xyaxis") {
                VisionDataView()
            }
        }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.openFolder(url) }
        }
    }

    private var generalTab: some View {
        NavigationStack {
            Form {
                // Set on the Mac, inherited here (2 Nov 2026): the headset
                // is shown the community folder once; every other place
                // comes from the Mac through it.
                Section("Library Locations") {
                    LabeledContent("Community folder") {
                        Text(model.index.folderURL?.lastPathComponent ?? "Not chosen")
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("Defined Concepts") {
                        if let settings = model.librarySettings {
                            Text("\(settings.conceptsSource), kept in step by \(settings.setBy)")
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Not yet set by the Mac").foregroundStyle(.tertiary)
                        }
                    }
                    Text("The Mac sets where the library\u{2019}s parts live and writes them into the community folder; this headset uses the same places. Only the community folder itself is chosen here, once, because the system asks each device to grant a folder.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Reading Desk") {
                    Picker("Theme", selection: $deskThemeRaw) {
                        ForEach(ReadingDeskTheme.allCases) { theme in
                            Text(theme.displayName).tag(theme.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("Worn by the document while it is read alone on the Reading Desk — the Hallway's panels keep their glass.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Swap Arms", isOn: $armMenuInverted)
                } header: {
                    Text("Arm Menus")
                } footer: {
                    Text("Moves every wrist chip — the Hide Toolbar chit included, on the left arm unless this is on — to the opposite forearm.")
                }
                Section {
                    Toggle("Left Hand Moves the Space", isOn: $leftHandCarries)
                } header: {
                    Text("Moving the Space")
                } footer: {
                    Text("Close both hands into fists to move everything; the right hand does the moving unless this is on.")
                }
                Section {
                    ContextOnlineSettings()
                } header: {
                    Text("Context Panel Online")
                } footer: {
                    Text("Asked only when a context panel opens, and sent only the selected words.")
                }
                // A Vimeo spatial video in stereo (4 Dec 2026).
                VimeoSettingsSection()
                Section("Community Folder") {
                    LabeledContent("Folder",
                                   value: model.index.folderURL?.lastPathComponent ?? "Not set")
                    LabeledContent("Books on the shelf",
                                   value: "\(model.epubRecords.count)")
                    Button("Scan for New Books") {
                        model.index.rescan()
                        model.scanFolderForEPUBs()
                    }
                    .disabled(model.index.folderURL == nil)
                    Button("Choose Folder…") { choosingFolder = true }
                }
                Section("Panels") {
                    // The letters-era panel: the timeline with the
                    // volumes toolbar (Documents space, Authors, Weave,
                    // Bots, zzStructure).
                    Button("Letters & Volumes") { openWindow(id: "documents") }
                }
                Section {
                    Stepper("Title: up to \(maxTitleLines) \(maxTitleLines == 1 ? "line" : "lines")",
                            value: $maxTitleLines, in: 1...6)
                    Stepper("Author: up to \(maxAuthorLines) \(maxAuthorLines == 1 ? "line" : "lines")",
                            value: $maxAuthorLines, in: 1...4)
                } header: {
                    Text("Cards")
                } footer: {
                    Text("The spaces' cards show each document's title, then its author. Double-tap any card to open the full article.")
                }
            }
            .navigationTitle("Settings")
        }
    }
}



/// A reader panel's pose in the room: standing, the drafting-board
/// tilt, or flat on the table.
enum PanelPose: String {
    case upright
    case tilted
    case flat
}

/// The EPUB's own pages for the Default reading: local files only, no
/// navigation away.
///
/// Videos (21 Dec 2026, Frode: "enable Reader to play Youtube videos in
/// the document … we had this for a while but lost"): the native readings
/// played Author's video pictures in the page, but Scrolling — the default
/// — showed the bare XHTML, where a tapped picture took the whole page
/// off to YouTube. Now a video picture plays where it stands, as in the
/// native readings: the page reports its place ('videos'), and the player
/// (VisionInlineVideo) is laid into the web view's scroll view at that
/// place, so it scrolls with the words. A YouTube iframe inside the
/// book's file:// page would answer Error 153, so the player is not one.
/// A video text link offers Play Now / Open in Safari; any other web link
/// opens outside rather than replacing the book.
private struct FaithfulWebView: UIViewRepresentable {
    let page: URL
    let base: URL
    /// A video text link tapped: the reading's Play Now / Open in Safari.
    var onVideoLink: (YouTubeVideo, URL) -> Void = { _, _ in }
    /// A playing picture's Play in a Window.
    var onPlayInWindow: (YouTubeVideo) -> Void = { _ in }
    /// Any other web link, opened outside the book.
    var onOpen: (URL) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let controller = configuration.userContentController
        controller.addUserScript(WKUserScript(source: Self.videoScript,
                                              injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: true))
        controller.add(WeakScriptHandler(context.coordinator), name: "otVideo")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.navigationDelegate = context.coordinator
        context.coordinator.webView = view
        context.coordinator.parent = self
        view.loadFileURL(page, allowingReadAccessTo: base)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "otVideo")
        coordinator.removeAll()
    }

    /// The page's side: a tapped picture whose link is a YouTube or Vimeo
    /// video is marked playing (not followed), and where every playing
    /// picture stands — in the page's own coordinates — is reported on
    /// the tap, on resize, and while the page's layout settles.
    static let videoScript = """
    (function(){
      if (window.otVideoReady) return; window.otVideoReady = true;
      var count = 0, last = null;
      function isVideo(href){
        try {
          var h = new URL(href, location.href).hostname.toLowerCase().replace(/^www\\.|^m\\.|^music\\./, '');
          return h === 'youtu.be' || h === 'youtube.com' || h === 'youtube-nocookie.com'
            || h === 'vimeo.com' || h === 'player.vimeo.com';
        } catch (e) { return false; }
      }
      function report(force){
        var items = [];
        document.querySelectorAll('[data-ot-video]').forEach(function(img){
          var r = img.getBoundingClientRect();
          items.push({id: img.getAttribute('data-ot-video'), href: img.getAttribute('data-ot-href'),
            x: r.left + window.scrollX, y: r.top + window.scrollY, w: r.width, h: r.height});
        });
        var key = JSON.stringify(items);
        if (!force && key === last) return;
        last = key;
        window.webkit.messageHandlers.otVideo.postMessage({event: 'videos', items: items});
      }
      window.otStopVideo = function(id){
        var img = document.querySelector('[data-ot-video="' + id + '"]');
        if (img) img.removeAttribute('data-ot-video');
        report(true);
      };
      document.addEventListener('click', function(e){
        var a = e.target.closest ? e.target.closest('a[href]') : null;
        if (!a || !isVideo(a.getAttribute('href'))) return;
        var img = a.querySelector('img, svg, picture');
        if (!img) return;            // a text link: the reader asks Play Now or Safari
        e.preventDefault(); e.stopPropagation();
        if (!img.getAttribute('data-ot-video')) {
          img.setAttribute('data-ot-video', 'video-' + (++count));
          img.setAttribute('data-ot-href', a.href);
        }
        report(true);
      }, true);
      window.addEventListener('resize', function(){ report(false); });
      setInterval(function(){ if (last && last !== '[]') report(false); }, 1000);
    })();
    """

    /// The script handler held weakly, so the page does not keep the
    /// coordinator (and its players) alive.
    final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
        weak var target: Coordinator?
        init(_ target: Coordinator) { self.target = target }
        func userContentController(_ controller: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            target?.received(message)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?
        var parent: FaithfulWebView?
        /// Each playing picture's player, by the page's id for it.
        private var players: [String: UIHostingController<FaithfulVideoPlayer>] = [:]

        func received(_ message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  body["event"] as? String == "videos" else { return }
            place(body["items"] as? [[String: Any]] ?? [])
        }

        /// Lays each playing video over its picture, in the scroll view's
        /// content, so it travels with the page; a video no longer
        /// reported (Stop) is taken away.
        private func place(_ items: [[String: Any]]) {
            guard let webView else { return }
            let scale = webView.scrollView.zoomScale
            var seen = Set<String>()
            for item in items {
                guard let id = item["id"] as? String,
                      let href = item["href"] as? String, let url = URL(string: href),
                      let video = YouTubeVideo(url: url) else { continue }
                let number = { (key: String) in CGFloat((item[key] as? NSNumber)?.doubleValue ?? 0) * scale }
                let frame = CGRect(x: number("x"), y: number("y"), width: number("w"), height: number("h"))
                guard frame.width > 1, frame.height > 1 else { continue }
                seen.insert(id)
                let host = players[id] ?? {
                    let made = UIHostingController(rootView: FaithfulVideoPlayer(
                        video: video,
                        playInWindow: { [weak self] in
                            self?.stop(id)
                            self?.parent?.onPlayInWindow(video)
                        },
                        openInSafari: { [weak self] in
                            self?.stop(id)
                            if let page = video.watchURL { UIApplication.shared.open(page) }
                        },
                        stop: { [weak self] in self?.stop(id) }))
                    made.view.backgroundColor = .black
                    made.view.layer.cornerRadius = 6
                    made.view.clipsToBounds = true
                    webView.scrollView.addSubview(made.view)
                    players[id] = made
                    return made
                }()
                if host.view.frame != frame { host.view.frame = frame }
            }
            for (id, host) in players where !seen.contains(id) {
                host.view.removeFromSuperview()
                players[id] = nil
            }
        }

        private func stop(_ id: String) {
            players[id]?.view.removeFromSuperview()
            players[id] = nil
            webView?.evaluateJavaScript("window.otStopVideo && window.otStopVideo('\(id)')")
        }

        func removeAll() {
            for host in players.values { host.view.removeFromSuperview() }
            players.removeAll()
        }

        /// The book's own pages navigate; a link out of it never replaces
        /// the book — a video asks Play Now or Safari, anything else
        /// opens outside.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, !url.isFileURL,
                  action.targetFrame?.isMainFrame ?? true,
                  action.navigationType == .linkActivated || action.targetFrame == nil
            else {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if let video = YouTubeVideo(url: url) {
                parent?.onVideoLink(video, url)
            } else if url.scheme != "about" {
                parent?.onOpen(url)
            }
        }

        /// A page change (another chapter) takes its players with it.
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            removeAll()
        }
    }
}

/// A video playing over its picture in the Scrolling page (21 Dec 2026):
/// the native readings' player, with their Play in a Window, Open in
/// Safari and Stop.
private struct FaithfulVideoPlayer: View {
    let video: YouTubeVideo
    let playInWindow: () -> Void
    let openInSafari: () -> Void
    let stop: () -> Void

    var body: some View {
        VisionInlineVideo(video: video)
            .overlay(alignment: .bottom) {
                HStack(spacing: 8) {
                    Button("Play in a Window", systemImage: "macwindow", action: playInWindow)
                    Button("Open in Safari", systemImage: "safari", action: openInSafari)
                    Button("Stop", systemImage: "stop.fill", action: stop)
                }
                .labelStyle(.iconOnly)
                .padding(6)
                .glassBackgroundEffect(in: Capsule())
                .padding(.bottom, 8)
            }
    }
}

/// The full article, opened by double-tapping a card in the Knowledge
/// Space (or a row in the library).
extension EnvironmentValues {
    /// Whether the reading's host grows to fit it. The Map's panel does
    /// — in Horizontal it sets no width of its own and takes the
    /// columns' whole breadth — while the reader window is a fixed
    /// 660pt and cannot. The distinction matters because Horizontal
    /// asks for the width of every column at once: inside a window
    /// that cannot grow, SwiftUI centres the overflow, so the reader
    /// gets the middle of the reading with its edges cut away, or a
    /// column boundary and apparently nothing at all.
    @Entry var visionReadingHostGrows = false
    /// Curved (1 Dec 2026, Frode): the reading drawn as one of its pages
    /// alone, a panel of its own on the ring round the reader.
    @Entry var visionReadingOnlyPage: Int? = nil
    /// Set by the Map's panel (15 Nov 2026): the reading stands in the
    /// room, so its foot bar carries the Reading Desk toggle and the
    /// pose cycle the panel's title bar used to.
    @Entry var visionReadingInRoom = false
    /// The room's Fold for a reading: the panel folds back into its card.
    @Entry var visionReadingFold: (() -> Void)? = nil
}

/// The room's foot bar in near-white ink: its primary, secondary and
/// tertiary styles all close to white on a dark scheme, so the commands
/// read at once on any paper behind them.
private struct RoomInk: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on {
            content
                .foregroundStyle(Color.white, Color.white.opacity(0.88), Color.white.opacity(0.7))
                .environment(\.colorScheme, .dark)
        } else {
            content
        }
    }
}

struct VisionReaderView: View {
    @Environment(VisionModel.self) private var model
    /// Set by the Map's panel, which sizes itself to this reading.
    @Environment(\.visionReadingHostGrows) private var hostGrows
    @Environment(\.visionReadingOnlyPage) private var onlyPage
    @Environment(\.visionReadingInRoom) private var inRoom
    @Environment(\.visionReadingFold) private var fold
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL
    let docID: String
    /// The speaker whose statements are being browsed, sheet-presented.
    @State private var browsingSpeaker: SpeakerSelection?
    /// The document was looked for long enough: Not Available may show.
    @State private var gaveUpFinding = false
    /// The reading controls, the Mac's foot bar brought over whole:
    /// every reading view macOS has, plus the on-device AI reading.
    /// Persisted, and read by the hosting panel so Horizontal earns
    /// its width.
    @AppStorage("visionReaderMode") private var modeRaw = Mode.faithful.rawValue
    /// Outline: the sections clicked open, by heading id.
    @State private var expanded: Set<String> = []
    @State private var showsContents = false
    /// The reading's colours (15 Nov 2026, Frode): one of the app's reader
    /// themes, Sepia among them, on the page; empty is the room's glass.
    @AppStorage("visionReadingTheme") private var readingThemeRaw = ""
    /// The foot bar's Aa unfolded: type size and the themes, in a strip
    /// above the bar (no presented menu opens on a room attachment).
    @State private var themesOpen = false
    /// The room's Contents (16 Nov 2026): the reading's sections, unfolded
    /// above the bar; a section chosen turns Horizontal to its page.
    @State private var contentsOpen = false
    @State private var jumpPage: Int?
    /// Linked Abstract (16 Nov 2026, Frode): the abstract's links, on or off.
    @AppStorage(AbstractLinks.defaultsKey) private var abstractLinksOn = false
    /// The paragraph an abstract link landed on, lit for a moment.
    @State private var abstractTarget: String?
    /// Unfolding from its card (9 Nov 2026): how many of Horizontal's pages
    /// stand open, and how far the row is shifted to keep them centred.
    @State private var foldOpen = Int.max
    @State private var foldShift: CGFloat = 0
    /// Focus: the one paragraph being read.
    @State private var focusIndex = 0
    /// The AI reading: the summary once made, and its making.
    @State private var aiSummary: String?
    @State private var aiWorking = false
    @State private var aiError: String?
    /// Which model made the summary, as OrigamiLLM names it.
    @State private var aiModelName: String?
    /// One point either way for every reading, remembered — the Aa menu.
    @AppStorage("visionReaderFontDelta") private var fontDelta = 0.0
    /// The desk theme — when this reading IS the desk, the Horizontal
    /// columns wear its paper instead of the room's glass.
    @AppStorage("readingDeskTheme") private var deskThemeRaw =
        ReadingDeskTheme.light.rawValue
    /// The document's own interactions, the Mac's brought over whole:
    /// the stretchtext blocks clicked open, the tapped citation's card,
    /// the dagger's endnote.
    @State private var openStretch: Set<String> = []
    @State private var citationTarget: CitationTarget?
    @State private var noteTarget: NoteTarget?
    /// A YouTube link tapped: Play Now or Open in Safari (3 Dec 2026).
    @State private var youTubeChoice: YouTubeChoice?
    /// The long-pressed paragraph whose verb bar floats over the page,
    /// and whether its Highlight kinds row stands open.
    @State private var verbParagraph: LiquidDoc.Paragraph?
    @State private var verbShowsKinds = false
    /// The selection the chrome dot stands beside, and whether its menu
    /// is open — the Mac's selection dot, here.
    @State private var dotSelection: VisionDotSelection? {
        // The defined concepts the words name follow the selection: the
        // sphere shows them, the room draws lines to them (29 Nov 2026).
        didSet {
            guard oldValue?.text != dotSelection?.text || oldValue?.paragraphID != dotSelection?.paragraphID
            else { return }
            let concepts = dotSelection.map {
                model.concepts(forSelection: $0.text, prefix: $0.prefix, suffix: $0.suffix, docID: docID)
            } ?? []
            if (model.selectedConcepts[docID] ?? []) != concepts {
                model.selectedConcepts[docID] = concepts.isEmpty ? nil : concepts
            }
        }
    }
    /// Looking at the selection's sphere fades its concepts' definitions
    /// in beside it.
    @Namespace private var dotLookNamespace
    /// Wikipedia (and Wikidata's description) on the selected words, when
    /// they are of note — fetched as they are selected (29 Nov 2026).
    @State private var dotWiki: ContextOnline.Concept?
    /// The definition card over the sphere, as it is pulled aside.
    @State private var dotDrag: CGSize = .zero
    /// When the sphere, its menu or its card was last touched — a
    /// selection cleared just then was cleared by that touch.
    @State private var dotTouchedAt = Date.distantPast
    /// Raised to clear the text views' selection with the sphere.
    @State private var selectionClearToken = 0

    /// The definition card set beside the reading, on the side it was
    /// pulled to; the selection is done with.
    private func setAside(_ card: VisionModel.AsideCard, side: Float) {
        model.asideCards.append(VisionModel.AsideCard(
            docID: card.docID, title: card.title, detail: card.detail, text: card.text,
            source: card.source, thumbnail: card.thumbnail, url: card.url, side: side))
        // Kept in Liquid Space too (6 Dec 2026, Frode): an aside card is lost
        // when the app quits; the concept is not.
        LiquidSpace.shared.add(LiquidEntryContent(
            type: "concept", title: card.title, docID: card.docID,
            documentTitle: model.document(card.docID)?.title,
            definition: card.text, source: card.source, url: card.url?.absoluteString), from: "aside")
        closeDotMenu()
    }

    /// Selected words gathered into Liquid Space as a passage: the reading,
    /// the paragraph, the words and a little either side (6 Dec 2026).
    private func addPassage(_ doc: LiquidDoc, paragraphID: String, _ selected: String,
                            prefix: String?, suffix: String?) {
        let words = selected.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        LiquidSpace.shared.add(LiquidEntryContent(
            type: "passage", title: words, docID: docID, documentTitle: doc.title, doi: doc.doi,
            paragraph: paragraphID, quote: words, prefix: prefix, suffix: suffix), from: "selection")
    }
    @State private var dotMenuOpen = false
    /// The dot's centre in the reading's own space ("visionReader"),
    /// where its menu and the context panel are hung.
    @State private var dotAnchor: CGPoint = .zero
    /// The open context panel's words, and where it was opened from.
    @State private var contextTarget: VisionContextTarget?
    @State private var contextAnchor: CGPoint = .zero
    /// How far the reader has dragged the panel from where it opened.
    @State private var contextShift: CGSize = .zero
    @State private var contextShiftStart: CGSize?
    /// Find: the words looked for, whether the find-fold stands (the
    /// paper folded to its headings and every paragraph using them),
    /// the field's draft, and the view to return to when it closes.
    /// The margin column beside the flowing page — the reader's notes and
    /// the AI summary, the Mac's Scroll margins and Column View.
    @AppStorage("visionReaderMargin") private var marginOn = false
    /// Read aloud: the voice, and the paragraph it is reading.
    @State private var readAloud = VisionReadAloud()
    @State private var findTerm = ""
    @State private var findDraft = ""
    @State private var findFieldOpen = false
    @State private var modeBeforeFind: String?
    /// The selection a Note… is being written for, and the words typed.
    @State private var annotating: VisionModel.ReaderSelection?
    /// The Annotate panel — the reader's note on the whole document — is up.
    @State private var annotatingDocument = false
    @State private var noteDraft = ""
    @Environment(\.colorScheme) private var colorScheme

    private var mode: Mode {
        let chosen = Mode(rawValue: modeRaw) ?? .scroll
        // In the room it reads Horizontal always (15 Nov 2026, Frode),
        // unless Focus, Outline, AI or References is chosen.
        if inRoom, chosen == .faithful || chosen == .scroll { return .horizontal }
        return chosen
    }

    /// In the room, Horizontal one page at a time (16 Nov 2026, Frode): its
    /// word pinched again narrows the reading to a single page, swiped
    /// through. Kept as the reading's Scroll setting, which the room reads
    /// as Horizontal — so the panel is measured again as it changes.
    private var singlePage: Bool { inRoom && Mode(rawValue: modeRaw) == .scroll }
    /// Spread's pages in the room (30 Nov 2026): 2 or 3 side by side, or 0
    /// for all of them; the bar's pages icon sets it (1 is Scroll).
    @AppStorage("visionReaderSpreadPages") private var spreadPages = 3

    private var isDesk: Bool { model.readingDeskDocID == docID }
    private var deskTheme: ReadingDeskTheme {
        ReadingDeskTheme(rawValue: deskThemeRaw) ?? .light
    }

    /// The scheme the reading actually wears: the desk theme's when it
    /// stands on paper, the room's otherwise. Everything that colours
    /// ink — the environment AND the attributed text, whose colours are
    /// baked at build time — must read this, never `colorScheme` raw.
    private var readingTheme: ReaderTheme? { ReaderTheme(rawValue: readingThemeRaw) }
    /// The chosen theme's paper, read in its light dress — a page held up
    /// in the room; nil for the room's glass.
    private var themePage: Color? {
        if seeThrough { return nil }
        return readingTheme.map { $0.background(for: .light) ?? .white }
    }

    /// Citations Behind (9 Dec 2026, Frode: "make the document fully
    /// transparent so that the citations can be seen through, and show any
    /// cited passages … like the analysis-deep but all the text remain"):
    /// no glass and no paper, white words with a dark edge to read against
    /// the room, every sentence that cites a work in the citation colour.
    private var seeThrough: Bool { model.citationsBehindReadings.contains(docID) }

    private var readingScheme: ColorScheme {
        if seeThrough { return .dark }
        if readingTheme != nil { return .light }
        // Focus keeps the pages' own look (19 Nov 2026, Frode): only the
        // rest of the room goes, never the reading's dress.
        return colorScheme
    }

    /// A page lying flat on the table is read from above at arm's
    /// length — its type steps down to suit; the drafting tilt takes
    /// the middle way.
    private var typeScale: CGFloat {
        switch model.pose(of: docID) {
        case .upright: 1.0
        case .tilted: 0.75
        case .flat: 0.55
        }
    }

    /// The Mac's reading views, here: Default (the EPUB's own pages),
    /// Scroll, Spread, Focus, Outline, and AI. Scroll and Spread are
    /// Author's words for the column and the pages side by side.
    private enum Mode: String, CaseIterable {
        case faithful, scroll, horizontal, focus, outline, ai, references

        var word: String {
            switch self {
            case .faithful: "Scrolling"
            case .scroll: "Scroll"
            case .horizontal: "Spread"
            case .focus: "Focus"
            case .outline: "Outline"
            case .ai: "AI"
            case .references: "Ref"
            }
        }
    }

    private struct SpeakerSelection: Identifiable {
        let name: String
        var id: String { name }
    }

    private struct CitationTarget: Identifiable {
        let key: String
        var id: String { key }
    }

    private struct NoteTarget: Identifiable {
        let noteID: String
        var id: String { noteID }
    }

    /// Plain paper, a spinner and the title: what a reading shows while it
    /// opens, or while its document is still being found.
    private var openingPaper: some View {
        VStack(spacing: 18) {
            ProgressView().controlSize(.large)
            Text(model.record(forDocID: docID)?.title ?? model.document(docID)?.title ?? "Opening")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .foregroundStyle(Color.black.opacity(0.7))
        }
        .padding(40)
        .frame(width: 640, height: 820)
        .background(Color(red: 0.97, green: 0.95, blue: 0.90), in: RoundedRectangle(cornerRadius: 24))
    }

    /// How long a reading looks for its document before saying it is not
    /// there (5 Dec 2026, Frode: a document with a large dataset said it
    /// could not be found while it was still being read in), and how often.
    private static let findingFor: Duration = .seconds(45)
    private static let findingEvery: Duration = .milliseconds(500)

    var body: some View {
        if model.openingDocIDs.contains(docID) {
            // Opening (4 Dec 2026, Frode: a spinner on the document while it
            // loads): plain paper and a spinner first, drawn at once; the
            // pages, which take a while to lay out, a moment after.
            openingPaper
                .task(id: docID) {
                    try? await Task.sleep(for: .milliseconds(120))
                    model.openingDocIDs.remove(docID)
                }
        } else if model.document(docID) == nil, !gaveUpFinding {
            // Not in the library yet — a large book is still being read in,
            // or still coming down from iCloud: the spinner stays while it
            // is looked for again every half second, the library asked to
            // read its folder again now and then, for up to 45 seconds.
            openingPaper
                .task(id: docID) {
                    let clock = ContinuousClock()
                    let start = clock.now
                    var asked = start
                    while clock.now - start < Self.findingFor {
                        if model.document(docID) != nil { break }
                        if clock.now - asked > .seconds(8) {
                            model.index.rescan()
                            asked = clock.now
                        }
                        try? await Task.sleep(for: Self.findingEvery)
                        if Task.isCancelled { return }
                    }
                    // Found (shown at once) or not (said so).
                    gaveUpFinding = true
                }
        } else if let doc = model.document(docID) {
            Group {
                switch mode {
                case .faithful:
                    faithfulView(doc)
                case .horizontal:
                    horizontalView(doc)
                case .focus:
                    focusView(doc)
                case .ai:
                    aiView(doc)
                case .outline where inRoom:
                    // The whole outline, in the headings' own type (16 Nov
                    // 2026, Frode); a heading pinched turns Horizontal to it.
                    outlineView(doc)
                case .scroll, .outline:
                    scrollBody(doc)
                case .references:
                    // The cited works as a whole page, the Mac's
                    // References: listings and maps, standing pills.
                    VisionReferencesView(doc: doc, docID: docID) { key in
                        citationTarget = CitationTarget(key: key)
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        footBar(doc, proxy: nil)
                    }
                }
            }
            // A YouTube or Vimeo link tapped (3 Dec 2026, Frode): play it here, or Safari.
            .confirmationDialog("\(youTubeChoice?.video.siteName ?? "YouTube") Video", isPresented: Binding(get: { youTubeChoice != nil },
                                                                      set: { if !$0 { youTubeChoice = nil } }),
                                titleVisibility: .visible, presenting: youTubeChoice) { choice in
                Button("Play Now") { openWindow(id: "youtube", value: choice.video) }
                Button("Open in Safari") { openURL(choice.link) }
                Button("Cancel", role: .cancel) {}
            } message: { choice in
                Text(choice.link.absoluteString)
            }
            // The selected reading — the desk — stands on solid paper,
            // not the room's glass, whatever the reading view. The
            // theme's colour scheme rides with its page: light paper
            // reads in dark ink, never visionOS's default white.
            .background {
                // A chosen theme's paper outranks the desk's; Horizontal's
                // columns each wear it instead (horizontalView).
                if let themePage, mode != .horizontal {
                    themePage.ignoresSafeArea()
                }
            }
            .foregroundStyle(seeThrough ? Color.white : (readingTheme?.textColor(for: .light) ?? .primary))
            // Seen through to the works behind: a dark edge to every word.
            .shadow(color: .black.opacity(seeThrough ? 0.9 : 0), radius: seeThrough ? 1.5 : 0)
            .environment(\.colorScheme, readingScheme)
            // Opening a reading no longer makes it the desk: the desk —
            // this document alone, every node stepped away — is entered
            // only by the panel's own top-left toggle. Auto-desking on
            // appear emptied the whole hallway the moment a document
            // opened.
            .sheet(item: $browsingSpeaker) { selection in
                VisionSpeakerStatementsView(name: selection.name)
            }
            // A tapped citation opens the source's card; a dagger its
            // endnote — as on the Mac. Overlaid, not sheeted: this
            // view lives on a RealityKit attachment, where a sheet has
            // no window to present in.
            .coordinateSpace(.named(Self.readerSpace))
            // The selection dot's menu and the context panel, hung beside
            // the dot as on the Mac, lifted toward the reader.
            .overlay(alignment: .topLeading) {
                GeometryReader { geometry in
                    dotLayer(doc, size: geometry.size)
                }
            }
            .overlay {
                if let paragraph = verbParagraph {
                    // The floating verbs, aligned to the document's
                    // lower edge and lifted toward the reader.
                    paragraphVerbBar(paragraph, doc: doc)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 70)
                        .offset(z: 40)
                } else if let target = citationTarget {
                    VisionCitationSheet(doc: doc, key: target.key) {
                        citationTarget = nil
                    }
                    // Lifted toward the reader: Horizontal's glass
                    // columns render with real depth in front of the
                    // attachment plane, and a flat overlay would sit
                    // behind them.
                    .offset(z: 40)
                } else if annotatingDocument {
                    // Saved empty, the note is removed.
                    VisionNotePanel(title: "Annotate", quote: doc.title, draft: $noteDraft,
                                    allowsEmpty: model.documentNote(forAddress: docID) != nil,
                                    onCancel: { annotatingDocument = false },
                                    onSave: {
                        model.setDocumentNote(noteDraft, forAddress: docID)
                        annotatingDocument = false
                    })
                    .offset(z: 40)
                } else if let selection = annotating {
                    VisionNotePanel(quote: selection.text, draft: $noteDraft,
                                    onCancel: { annotating = nil },
                                    onSave: {
                        model.addComment(noteDraft, on: selection)
                        annotating = nil
                    })
                    .offset(z: 40)
                } else if let target = noteTarget {
                    let note = OrigamiReading.endnote(withID: target.noteID, in: doc)
                    // Its recording, when it was spoken (26 Nov 2026).
                    let recording = note.flatMap { OrigamiReading.recordingPath(in: $0.text) }
                        .flatMap { model.mediaURL($0, docID: docID) }
                    VisionEndnoteSheet(
                        text: note.map { paragraph -> AttributedString in
                            var words = paragraph
                            words.text = OrigamiReading.withoutRecording(paragraph.text)
                            return inline(words, doc: doc)
                        }
                            ?? AttributedString("The document carries no note \(target.noteID)."),
                        recording: recording, hasRecording: note.map { OrigamiReading.recordingPath(in: $0.text) != nil } ?? false) {
                        noteTarget = nil
                    }
                }
            }
            // The reading's own links: origami-cite to the card,
            // origami-note to the endnote, origami-stretch folds and
            // unfolds; everything else opens as links do.
            .environment(\.openURL, OpenURLAction { url in
                handle(url, doc: doc) ? .handled : .systemAction
            })
            // While this article is open, its card leaves the Map; the
            // card returns the moment the window closes.
            .onAppear {
                model.openDocIDs.insert(docID)
                model.populateCitations(forDocID: docID)
            }
            .onDisappear {
                readAloud.stop()
                // In the room the panel's own Fold says when a reading has
                // closed (16 Nov 2026): a panel remade for a new view or
                // theme disappears AFTER its successor appears, and taking
                // the reading out here brought its card back into the room
                // as a closed card while the reading stood open.
                guard !inRoom else { return }
                model.openDocIDs.remove(docID)
                model.openDocCitations.removeValue(forKey: docID)
            }
        } else {
            ContentUnavailableView {
                Label("Document Not Available", systemImage: "doc")
            } description: {
                Text("This document is not in the library folder.")
            } actions: {
                // In the room the panel has no other close (16 Nov 2026).
                if inRoom, let fold {
                    Button("Fold", action: fold)
                }
            }
        }
    }

    /// Scroll, Outline and Transcript share the flowing page.
    private func scrollBody(_ doc: LiquidDoc) -> some View {
        ScrollViewReader { proxy in
          HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(doc.title)
                        .font(AppFonts.heading((32 + fontDelta) * typeScale))
                        .padding(.bottom, 4)
                    Text("\(doc.displayAuthor) · \(doc.listedDateText)")
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 20)
                    if !findTerm.isEmpty {
                        // The find-fold: headings and every paragraph
                        // using the words, the words marked.
                        findHeader(doc)
                        ForEach(foundParagraphs(of: doc)) { paragraph in
                            paragraphView(paragraph, doc: doc)
                        }
                    } else if mode == .scroll {
                        // Scroll reads the whole flow, stretch folds
                        // and all.
                        flowView(readable(of: doc), doc: doc)
                    } else {
                        ForEach(shownParagraphs(of: doc)) { paragraph in
                            paragraphView(paragraph, doc: doc)
                        }
                    }
                    referencesSection(doc)
                }
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(28)
            }
            if marginOn {
                Divider()
                marginColumn(doc, proxy: proxy)
            }
          }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                footBar(doc, proxy: proxy)
            }
            // The page follows the voice.
            .onChange(of: readAloud.paragraphID) {
                guard let id = readAloud.paragraphID else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
            // A link followed while this reading already stands: the
            // page turns to it all the same (3 Dec 2026).
            .onChange(of: model.readerJump[docID]) {
                guard let asked = model.readerJump[docID],
                      let jump = OrigamiCitation.landingParagraphID(fragment: asked, quote: nil,
                                                                    in: doc.body ?? []) else { return }
                model.readerJump[docID] = nil
                withAnimation { proxy.scrollTo(jump, anchor: .top) }
            }
            // A To Read book opens at the paragraph it was marked at, on
            // whichever device marked it — once, when the page appears.
            .task(id: docID) {
                // A cited section asked for from a Transpoint card — or a
                // link's paragraph, in either form of its id (3 Dec 2026).
                if let asked = model.readerJump[docID],
                   let jump = OrigamiCitation.landingParagraphID(fragment: asked, quote: nil,
                                                                 in: doc.body ?? []) {
                    model.readerJump[docID] = nil
                    try? await Task.sleep(for: .milliseconds(500))
                    proxy.scrollTo(jump, anchor: .top)
                    return
                }
                guard let at = model.toReadItem(id: docID)?.at,
                      (doc.body ?? []).contains(where: { $0.id == at }) else { return }
                try? await Task.sleep(for: .milliseconds(500))
                proxy.scrollTo(at, anchor: .top)
            }
        }
    }

    // MARK: Default — the EPUB's own pages

    /// The book as its publisher shaped it: the unpacked package's own
    /// XHTML in a web view, styles and all.
    @ViewBuilder private func faithfulView(_ doc: LiquidDoc) -> some View {
        if let record = model.record(forDocID: docID) {
            let folder = VisionModel.epubsRoot
                .appendingPathComponent(record.folder, isDirectory: true)
            FaithfulWebView(
                page: folder.appendingPathComponent(record.contentSubpath),
                base: folder,
                onVideoLink: { video, link in youTubeChoice = YouTubeChoice(video: video, link: link) },
                onPlayInWindow: { video in openWindow(id: "youtube", value: video) },
                onOpen: { url in openURL(url) })
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    footBar(doc, proxy: nil)
                }
        } else {
            // Not a shelf book (a letter, a note): the flow stands in.
            scrollBody(doc)
        }
    }

    // MARK: Horizontal — pages side by side

    /// The reading cut into columns, ALL of them standing side by side
    /// — the document's whole breadth at once. (A very long reading is
    /// capped at a room-sized width and walks the rest by swipe; the
    /// attachment's render texture cannot be endless.)
    /// How wide the reading may ask to be on the Map's panel: as wide
    /// as its columns, up to the GPU's texture ceiling. The panel is
    /// one view attachment — a single texture for the whole reading —
    /// and past roughly 8192px a texture simply fails to draw, the body
    /// going missing rather than clipping. 3900pt keeps a margin under
    /// it; the rest of a very long reading walks by swipe.
    ///
    /// (This width is observed good: a reading opened straight into
    /// Horizontal stands this wide in the room. What went wrong was
    /// never the ceiling but the moment of measuring — see
    /// `ReaderPanels.remeasure`.)
    ///
    /// Raised to 7600 (16 Nov 2026, Frode: more pages side by side), was
    /// 3900. The headset's GPU draws textures to 16384 px, so 7600 pt at
    /// twice its points keeps a margin. If a very long reading's body goes
    /// missing on the device, this is the one figure to bring back down.
    private static let panelWidthCeiling: CGFloat = 7600

    /// The reading unfolding from its card (9 Nov 2026): first its first
    /// page alone, centred where the card stood (the panel meanwhile grows
    /// from the card's size to its own), then each next page swinging open
    /// from the edge of the one before, the row sliding to keep the open
    /// pages centred, until the reading stands whole.
    private func unfold(pages: Int, pitch: CGFloat, fullWidth: CGFloat) {
        guard pages > 1 else { return }
        let width = min(fullWidth, hostGrows ? Self.panelWidthCeiling : fullWidth)
        func centred(_ open: Int) -> CGFloat { max(0, (width - CGFloat(open) * pitch) / 2) }
        foldOpen = 1
        foldShift = centred(1)
        Task { @MainActor in
            // The panel's own growth from the card first.
            try? await Task.sleep(for: .milliseconds(450))
            let staged = min(pages, 10)
            for open in 2...max(staged, 2) {
                withAnimation(.spring(duration: 0.38, bounce: 0.15)) {
                    foldOpen = open
                    foldShift = centred(open)
                }
                try? await Task.sleep(for: .milliseconds(110))
            }
            withAnimation(.easeOut(duration: 0.3)) {
                foldOpen = .max
                foldShift = 0
            }
        }
    }

    /// The room's Outline (16 Nov 2026, Frode): every heading of the
    /// article, every level, in the reading's own heading type and
    /// indented by level — the whole shape of it at once. A heading
    /// pinched turns Horizontal to the page it starts on.
    private func outlineView(_ doc: LiquidDoc) -> some View {
        let headings = readable(of: doc).filter { $0.effectiveHeading != nil }
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(doc.title)
                    .font(AppFonts.heading((30 + fontDelta) * typeScale))
                    .padding(.bottom, 2)
                Text("\(doc.displayAuthor) · \(doc.listedDateText)")
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 12)
                if headings.isEmpty {
                    Text("This article has no headings.")
                        .foregroundStyle(.secondary)
                }
                ForEach(headings) { heading in
                    Button {
                        // Kept on the model: changing the view remakes this
                        // panel, and the reading's own state goes with it.
                        model.readerJump[docID] = heading.id
                        modeRaw = Mode.horizontal.rawValue
                    } label: {
                        // A Part centred above its chapters (11 Dec 2026).
                        Text(heading.text)
                            .font(font(for: heading))
                            .multilineTextAlignment(heading.isPart ? .center : .leading)
                            .frame(maxWidth: .infinity, alignment: heading.isPart ? .center : .leading)
                            .padding(.top, heading.isPart ? 10 : 0)
                            .padding(.leading, CGFloat(max((heading.effectiveHeading ?? 1) - 1, 0)) * 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                }
                // Annotate at the outline's foot (30 Nov 2026, Frode): the
                // reader's note on the whole article — bold once written.
                let written = model.documentNote(forAddress: docID) != nil
                Divider().padding(.top, 12)
                Button {
                    noteDraft = model.documentNote(forAddress: docID)?.body?.value ?? ""
                    annotating = nil
                    annotatingDocument = true
                } label: {
                    Label(written ? "Annotate — your note on this article" : "Annotate",
                          systemImage: "square.and.pencil")
                        .font(.system(size: 20, weight: written ? .semibold : .regular))
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .help(written ? "Your note on this article — pinch to edit" : "Write a note about this article")
            }
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(28)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footBar(doc, proxy: nil)
        }
    }

    @ViewBuilder private func horizontalView(_ doc: LiquidDoc) -> some View {
        if let onlyPage { curvedPage(doc, index: onlyPage) } else { horizontalAll(doc) }
    }

    /// Curved's one page (1 Dec 2026, Frode): the column as it stands among
    /// the others — the title on the first, the references closing the
    /// last — at its own size, no bar beneath and no swipe to the next.
    private func curvedPage(_ doc: LiquidDoc, index: Int) -> some View {
        let pages = horizontalPages(of: doc)
        let page = pages.indices.contains(index) ? pages[index] : []
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if index == 0 {
                    Text(doc.title)
                        .font(AppFonts.heading((28 + fontDelta) * typeScale))
                        .padding(.bottom, 4)
                    Text("\(doc.displayAuthor) · \(doc.listedDateText)")
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 16)
                }
                flowView(page, doc: doc)
                if index == pages.count - 1 { referencesSection(doc) }
            }
            .padding(24)
        }
        .frame(width: Self.curvedPageWidth, height: Self.curvedPageHeight)
        .background {
            if let themePage { RoundedRectangle(cornerRadius: 18).fill(themePage) }
        }
        .glassBackgroundEffect(in: .rect(cornerRadius: 18), displayMode: themePage != nil || seeThrough ? .never : .always)
    }

    /// A Curved page's size in points.
    static let curvedPageWidth: CGFloat = 560
    static let curvedPageHeight: CGFloat = 760

    private func horizontalAll(_ doc: LiquidDoc) -> some View {
        let pages = horizontalPages(of: doc)
        let pose = model.pose(of: docID)
        let columnWidth: CGFloat = pose == .flat ? 280 : 560
        let gap: CGFloat = 12
        let fullWidth = CGFloat(pages.count) * (columnWidth + gap)
        return ScrollViewReader { pageProxy in
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: gap) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if index == 0 {
                                Text(doc.title)
                                    .font(AppFonts.heading((28 + fontDelta) * typeScale))
                                    .padding(.bottom, 4)
                                Text("\(doc.displayAuthor) · \(doc.listedDateText)")
                                    .foregroundStyle(.secondary)
                                    .padding(.bottom, 16)
                            }
                            flowView(page, doc: doc)
                            // The references close the last column, as
                            // on the Mac.
                            if index == pages.count - 1 {
                                referencesSection(doc)
                            }
                        }
                        .padding(24)
                    }
                    .frame(width: columnWidth)
                    .containerRelativeFrame(.vertical)
                    // A chosen theme: each column its paper.
                    .background {
                        if let themePage {
                            RoundedRectangle(cornerRadius: 18).fill(themePage)
                        }
                    }
                    .glassBackgroundEffect(in: .rect(cornerRadius: 18),
                                           displayMode: themePage != nil || seeThrough ? .never : .always)
                    // A page not yet unfolded lies folded back against the
                    // one before it, swinging open from that page's edge.
                    .rotation3DEffect(.degrees(index < foldOpen ? 0 : -88),
                                      axis: (x: 0, y: 1, z: 0), anchor: .leading)
                    .opacity(index < foldOpen ? 1 : 0)
                    .id(index)
                }
            }
            .offset(x: foldShift)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        // A section chosen while another view stood: its page brought round
        // once the pages are laid out.
        .task {
            // Or a heading chosen in the Outline, kept on the model.
            // Read, not taken: the panel is remade just after the view
            // changes, and the remade one must find it too; it is let go a
            // moment later.
            var page = jumpPage
            if page == nil, let asked = model.readerJump[docID] {
                // Either form of the id — bare or path#id (3 Dec 2026).
                let heading = OrigamiCitation.landingParagraphID(
                    fragment: asked, quote: nil, in: pages.flatMap { $0 }) ?? asked
                page = pages.firstIndex { $0.contains { $0.id == heading } }
            }
            guard let page else { return }
            try? await Task.sleep(for: .milliseconds(120))
            pageProxy.scrollTo(page, anchor: .leading)
            jumpPage = nil
            try? await Task.sleep(for: .milliseconds(1200))
            model.readerJump[docID] = nil
        }
        // A section chosen in the room's Contents: its page brought round.
        .onChange(of: jumpPage) {
            guard let page = jumpPage else { return }
            withAnimation { pageProxy.scrollTo(page, anchor: .leading) }
            jumpPage = nil
        }
        // A link followed while this reading already stands: its page
        // brought round all the same (3 Dec 2026).
        .onChange(of: model.readerJump[docID]) {
            guard let asked = model.readerJump[docID] else { return }
            let heading = OrigamiCitation.landingParagraphID(
                fragment: asked, quote: nil, in: pages.flatMap { $0 }) ?? asked
            guard let page = pages.firstIndex(where: { $0.contains { $0.id == heading } }) else { return }
            withAnimation { pageProxy.scrollTo(page, anchor: .leading) }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1200))
                if model.readerJump[docID] == asked { model.readerJump[docID] = nil }
            }
        }
        // A concept pinched under the page: the first page using it.
        .onChange(of: model.conceptShelves[docID]?.focus) {
            guard let shelf = model.conceptShelves[docID], shelf.focusFromShelf, let term = shelf.focus?.lowercased(),
                  let paragraph = readable(of: doc).first(where: { $0.text.lowercased().contains(term) }),
                  let page = pages.firstIndex(where: { $0.contains { $0.id == paragraph.id } }) else { return }
            withAnimation { pageProxy.scrollTo(page, anchor: .leading) }
        }
        // A note pinched above the page (16 Nov 2026): the page its mark
        // stands on brought round.
        .onChange(of: model.endnoteShelves[docID]?.focus) {
            guard let shelf = model.endnoteShelves[docID], shelf.focusFromStrip, let focus = shelf.focus,
                  let paragraphID = markParagraphID(for: focus, in: doc),
                  let page = pages.firstIndex(where: { $0.contains { $0.id == paragraphID } }) else { return }
            withAnimation { pageProxy.scrollTo(page, anchor: .leading) }
        }
        }
        .onAppear {
            guard model.unfoldingDocIDs.remove(docID) != nil else { return }
            unfold(pages: pages.count, pitch: columnWidth + gap, fullWidth: fullWidth)
        }
        // Where the host grows — the Map's panel, which sets no width
        // of its own in Horizontal — the reader takes the columns'
        // whole width, so every column that fits under the texture
        // ceiling stands and the rest walks by swipe.
        //
        // In a window, which cannot grow, that same width is the bug:
        // a wide child in a 660pt window overflows it and SwiftUI
        // centres the overflow, so Horizontal came out blank, shifted
        // or cut off. There the columns stay inside the width there is.
        // One page in Scroll exactly (19 Nov 2026, Frode: a strip of the
        // next page showed at the right, the frame two gaps wider than
        // the page): the view is the page's width, clipped to its corners.
        // Two or three pages (30 Nov 2026, Frode: the bar's pages icon
        // cycles Scroll, 2, 3 and All): the view exactly that many pages
        // wide, the rest walked by swipe.
        .frame(width: hostGrows ? (singlePage ? min(fullWidth, columnWidth)
                                   : spreadPages > 1
                                       ? min(fullWidth, CGFloat(spreadPages) * (columnWidth + gap) - gap)
                                       : min(fullWidth, Self.panelWidthCeiling)) : nil)
        .clipShape(RoundedRectangle(cornerRadius: singlePage || spreadPages > 1 ? 18 : 0))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footBar(doc, proxy: nil)
        }
    }

    /// Horizontal's columns, by the one shared rule
    /// (`OrigamiReading.horizontalColumns`): a section per column, and
    /// a section longer than a column carried on into the next. This
    /// used to be a copy of the Mac's rule, and the copy was the thing
    /// that had to be kept in step — so it is a copy no longer.
    ///
    /// The columns come back as sections and are flattened to the
    /// paragraphs the flow draws, heading first.
    private func horizontalPages(of doc: LiquidDoc) -> [[LiquidDoc.Paragraph]] {
        OrigamiReading.horizontalColumns(OrigamiSection.build(from: readable(of: doc)))
            .map { column in
                column.flatMap { section in
                    (section.heading.map { [$0] } ?? []) + section.paragraphs
                }
            }
    }

    // MARK: Focus — one paragraph at a time

    /// The Mac's Focus: one paragraph large and alone, the rest of the
    /// world quiet; arrows or a tap walk the reading.
    private func focusView(_ doc: LiquidDoc) -> some View {
        let readable = readable(of: doc)
        let index = min(focusIndex, max(readable.count - 1, 0))
        return VStack(spacing: 0) {
            Spacer()
            if readable.indices.contains(index) {
                let paragraph = readable[index]
                VStack(alignment: .leading, spacing: 10) {
                    if let speaker = paragraph.speaker {
                        Text(speaker)
                            .font(.system(size: 13, weight: .semibold))
                            .kerning(0.8)
                            .textCase(.uppercase)
                            .foregroundStyle(.secondary)
                    }
                    // Focus draws its one paragraph itself, so it needs
                    // the figure branch of its own: a figure alone and
                    // large is one of the better things this view does.
                    if let block = block(of: paragraph, doc: doc) {
                        blockView(block, paragraph: paragraph, doc: doc)
                    } else {
                        Text(inline(paragraph, doc: doc))
                            .font(paragraph.effectiveHeading != nil
                                ? AppFonts.heading((30 + fontDelta) * typeScale)
                                : AppFonts.body((22 + fontDelta) * typeScale))
                            .tint(.primary)
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(28)
                .contentShape(Rectangle())
                .onTapGesture {
                    if index < readable.count - 1 { focusIndex = index + 1 }
                }
            }
            Spacer()
            HStack(spacing: 18) {
                Button {
                    focusIndex = max(index - 1, 0)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(index == 0)
                Text("\(index + 1) of \(readable.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button {
                    focusIndex = min(index + 1, readable.count - 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(index >= readable.count - 1)
            }
            .padding(.bottom, 8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footBar(doc, proxy: nil)
        }
    }

    // MARK: AI — the on-device reading

    /// The reading read for you, on this device: Apple Intelligence
    /// summarizes the document; nothing leaves the headset.
    private func aiView(_ doc: LiquidDoc) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(doc.title)
                    .font(AppFonts.heading((26 + fontDelta) * typeScale))
                Text("\(doc.displayAuthor) · \(doc.listedDateText)")
                    .foregroundStyle(.secondary)
                Divider()
                if OrigamiLLM.shared.canRespond {
                    if let aiSummary {
                        Text("Summary")
                            .font(.headline)
                        Text(aiSummary)
                            .font(AppFonts.body((16 + fontDelta) * typeScale))
                            .textSelection(.enabled)
                        Button("Summarize Again") { summarize(doc) }
                            .disabled(aiWorking)
                    } else if aiWorking {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Reading\u{2026}")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Button("Summarize This Reading") { summarize(doc) }
                            .buttonStyle(.borderedProminent)
                        // Which model reads, and where the text goes —
                        // Settings ▸ AI chooses.
                        Text(OrigamiLLM.shared.selectedEndpointModel().map {
                            "The summary is made by \($0.model) on \($0.endpoint.hostLabel) \u{2014} the document's text is sent there."
                        } ?? "The summary is made on this device by Apple Intelligence \u{2014} the document never leaves the headset.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let aiModelName, aiSummary != nil {
                        Text("Made by \(aiModelName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let notice = OrigamiLLM.shared.fallbackNotice {
                        Text(notice).font(.caption).foregroundStyle(.orange)
                    }
                    if let aiError {
                        Label(aiError, systemImage: "xmark.octagon")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } else {
                    let macTopics = model.allPaperTopics[doc.id] ?? []
                    if !macTopics.isEmpty {
                        Text("Topics from macOS Analysis")
                            .font(.headline)
                        Text(macTopics.joined(separator: " · "))
                            .font(.body)
                        Text("Summarization requires Apple Intelligence, which is not available on this device. These topics were extracted on macOS.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Apple Intelligence is not available on this device.",
                              systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                        Text("Run AI Analyse on macOS to generate topics that sync here automatically.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(28)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footBar(doc, proxy: nil)
        }
    }

    private func summarize(_ doc: LiquidDoc) {
        guard !aiWorking else { return }
        aiWorking = true
        aiError = nil
        let text = readable(of: doc).map(\.text).joined(separator: "\n")
        let title = doc.title
        Task { @MainActor in
            defer { aiWorking = false }
            do {
                // Through OrigamiLLM, so the reader's chosen model (their
                // Ollama server, say) reads here as on the Mac.
                let answer = try await OrigamiLLM.shared.respond(
                    instructions: """
                    You summarize academic and literary documents faithfully \
                    and plainly, in a few short paragraphs, never inventing \
                    what the text does not say.
                    """,
                    to: "Summarize \u{201C}\(title)\u{201D}:\n\n" + String(text.prefix(12_000)),
                    onPartial: { aiSummary = $0 })
                aiSummary = answer.text
                aiModelName = answer.modelName
            } catch {
                aiError = error.localizedDescription
            }
        }
    }

    // MARK: The margin

    /// The reader's notes on this paper, each one a way back to its
    /// paragraph, and the AI summary beneath — or the button that makes it.
    private func marginColumn(_ doc: LiquidDoc, proxy: ScrollViewProxy) -> some View {
        let _ = model.annotationsStamp
        let notes = model.annotations(forAddress: docID)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("YOUR NOTES")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if notes.isEmpty {
                        Text("Highlights and notes you make appear here.")
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                    }
                    ForEach(notes, id: \.id) { note in
                        let fragment = note.target.selectors.lazy.compactMap { selector -> String? in
                            if case .fragment(let value, _) = selector { return value }
                            return nil
                        }.first
                        let kind = ReaderAnnotationKind.kind(of: note) ?? .highlight
                        Button {
                            if let fragment {
                                withAnimation { proxy.scrollTo(fragment, anchor: .center) }
                            }
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Circle()
                                    .fill(VisionAnnotationInk.color(of: kind))
                                    .frame(width: 8, height: 8)
                                    .padding(.top, 6)
                                VStack(alignment: .leading, spacing: 2) {
                                    if let body = note.body?.value, !body.isEmpty {
                                        Text(body).font(AppFonts.body(15))
                                    }
                                    if let quote = note.quotedText, !quote.isEmpty {
                                        Text("\u{201C}\(quote)\u{201D}")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(3)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .hoverEffect()
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("AI SUMMARY")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let aiSummary {
                        Text(aiSummary).font(AppFonts.body(15))
                    } else if aiWorking {
                        ProgressView()
                    } else {
                        Button("Summarize This Reading") { summarize(doc) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        if let aiError {
                            Text(aiError).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 280)
    }

    // MARK: Read aloud

    /// Play, pause, resume. A fresh start reads from the selected
    /// paragraph when there is one, else from the top — what is shown
    /// (the find-fold, an Outline's open sections) is what is read.
    private func toggleReadAloud(_ doc: LiquidDoc) {
        if readAloud.isSpeaking {
            readAloud.togglePause()
            return
        }
        // The flowing page reads aloud; other views turn to it first.
        if mode != .scroll, mode != .outline { modeRaw = Mode.scroll.rawValue }
        var paragraphs = findTerm.isEmpty ? shownParagraphs(of: doc) : foundParagraphs(of: doc)
        if let from = dotSelection?.paragraphID,
           let index = paragraphs.firstIndex(where: { $0.id == from }) {
            paragraphs = Array(paragraphs[index...])
        }
        readAloud.start(paragraphs.compactMap { paragraph in
            let words = ContextQuery.plain(paragraph.text)
            return words.isEmpty || block(of: paragraph, doc: doc) != nil
                ? nil : (paragraph.id, words)
        })
    }

    // MARK: Find

    /// Opens the find-fold on the words: the reading turns to the flowing
    /// page while it stands, and goes back to its own view when it closes.
    private func startFind(_ term: String) {
        let words = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        if findTerm.isEmpty, mode != .scroll, mode != .outline {
            modeBeforeFind = modeRaw
            modeRaw = Mode.scroll.rawValue
        }
        findTerm = words
        findDraft = words
        findFieldOpen = false
        model.findingReadings.insert(docID)
    }

    private func endFind() {
        findTerm = ""
        findFieldOpen = false
        model.findingReadings.remove(docID)
        if let previous = modeBeforeFind {
            modeRaw = previous
            modeBeforeFind = nil
        }
    }

    /// Headings over every paragraph that uses the words — each heading
    /// shown once, and only above a match (the Mac's find-fold).
    private func foundParagraphs(of doc: LiquidDoc) -> [LiquidDoc.Paragraph] {
        var shown: [LiquidDoc.Paragraph] = []
        var pending: [Int: LiquidDoc.Paragraph] = [:]
        for paragraph in readable(of: doc) {
            if let level = paragraph.effectiveHeading {
                pending = pending.filter { $0.key < level }
                pending[level] = paragraph
                continue
            }
            guard ContextQuery.plain(paragraph.text)
                    .range(of: findTerm, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            else { continue }
            shown.append(contentsOf: pending.keys.sorted().compactMap { pending[$0] })
            pending = [:]
            shown.append(paragraph)
        }
        return shown
    }

    /// The count and the way out, above the fold.
    private func findHeader(_ doc: LiquidDoc) -> some View {
        let count = ContextPaperFindings.occurrences(of: findTerm, in: readable(of: doc))
        return HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            Text(count == 0 ? "No matches for \u{201C}\(findTerm)\u{201D}"
                 : "\(count) match\(count == 1 ? "" : "es") for \u{201C}\(findTerm)\u{201D}")
                .font(.callout)
            Spacer()
            Button("Done", action: endFind)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.bottom, 16)
    }

    /// Every use of the found words, marked behind the ink.
    private func markingFound(_ attributed: AttributedString) -> AttributedString {
        var out = attributed
        let plain = String(out.characters)
        var searchStart = plain.startIndex
        while let range = plain.range(of: findTerm, options: [.caseInsensitive, .diacriticInsensitive],
                                      range: searchStart..<plain.endIndex) {
            if let attrRange = Range(range, in: out) {
                out[attrRange].backgroundColor = XRColourRoles.find.color
            }
            searchStart = range.upperBound
        }
        return out
    }

    // MARK: The flow

    /// The readable body: everything in Scroll; in Outline, the headings
    /// with only the opened sections' paragraphs beneath them.
    /// The readable body, the appendix machinery left out.
    private func readable(of doc: LiquidDoc) -> [LiquidDoc.Paragraph] { Self.readable(of: doc) }

    /// How many pages the reading stands as, side by side — Curved's ring.
    static func pageCount(of doc: LiquidDoc) -> Int {
        OrigamiReading.horizontalColumns(OrigamiSection.build(from: readable(of: doc))).count
    }

    /// The page of Curved's ring a paragraph stands on (8 Dec 2026).
    static func pageIndex(of paragraphID: String, in doc: LiquidDoc) -> Int? {
        OrigamiReading.horizontalColumns(OrigamiSection.build(from: readable(of: doc)))
            .firstIndex { column in
                column.contains { section in
                    section.heading?.id == paragraphID || section.paragraphs.contains { $0.id == paragraphID }
                }
            }
    }

    static func readable(of doc: LiquidDoc) -> [LiquidDoc.Paragraph] {
        let appendixIDs = doc.visualMetaParagraphIDs
        let body = (doc.body ?? []).filter { !appendixIDs.contains($0.id) }
        // No masthead twice (16 Nov 2026, Frode): the reading sets the title
        // and author above the text already, so the article's own title
        // line and byline at its head — the bold title, the plain names —
        // are left out. Only among its first few paragraphs, and only a
        // line that is the title, or short and names the authors.
        func letters(_ text: String) -> String {
            text.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains)
                .map(String.init).joined()
        }
        let title = letters(doc.title)
        let surnames = doc.displayAuthor
            .components(separatedBy: CharacterSet(charactersIn: ",;&·\u{00B7}").union(.newlines))
            .compactMap { $0.split(separator: " ").last.map { letters(String($0)) } }
            .filter { $0.count > 1 }
        var masthead: Set<String> = []
        for paragraph in body.prefix(4) {
            let text = letters(paragraph.text)
            guard !text.isEmpty else { continue }
            let isTitle = !title.isEmpty && (text == title || (text.count > 8 && title.hasPrefix(text)))
            let isByline = paragraph.text.count < 160 && !surnames.isEmpty
                && surnames.allSatisfy { text.contains($0) }
            if isTitle || isByline { masthead.insert(paragraph.id) } else { break }
        }
        return masthead.isEmpty ? body : body.filter { !masthead.contains($0.id) }
    }

    private func shownParagraphs(of doc: LiquidDoc) -> [LiquidDoc.Paragraph] {
        let readable = readable(of: doc)
        guard mode == .outline else { return readable }
        var shown: [LiquidDoc.Paragraph] = []
        var currentSection: String?
        for paragraph in readable {
            if paragraph.effectiveHeading != nil {
                currentSection = paragraph.id
                shown.append(paragraph)
            } else if let section = currentSection, expanded.contains(section) {
                shown.append(paragraph)
            } else if currentSection == nil {
                // The preamble, before any heading, always reads.
                shown.append(paragraph)
            }
        }
        return shown
    }

    /// The flow as the Mac reads it: plain paragraphs interleaved with
    /// stretch blocks — the `»` toggle riding inline at the end of the
    /// paragraph the stretch follows, the opened detail a callout.
    @ViewBuilder private func flowView(_ paragraphs: [LiquidDoc.Paragraph],
                                       doc: LiquidDoc) -> some View {
        let items = OrigamiFlowItem.build(paragraphs)
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            switch item {
            case .paragraph(let paragraph):
                let trailing: (id: String, run: [LiquidDoc.Paragraph])? = {
                    guard isPlainText(paragraph), index + 1 < items.count,
                          case .stretch(let id, let run) = items[index + 1]
                    else { return nil }
                    return (id, run)
                }()
                paragraphView(paragraph, doc: doc, trailingStretch: trailing)
            case .stretch(let id, let run):
                let hosted: Bool = {
                    guard index > 0, case .paragraph(let host) = items[index - 1]
                    else { return false }
                    return isPlainText(host)
                }()
                stretchBlock(id: id, run: run, doc: doc, hosted: hosted)
            }
        }
    }

    /// Whether a paragraph is running text — something an inline
    /// stretch toggle can end. Images, tables, code and rules are not.
    private func isPlainText(_ paragraph: LiquidDoc.Paragraph) -> Bool {
        paragraph.tableID == nil && paragraph.text != "---"
            && LiquidDoc.imageReference(in: paragraph.text) == nil
            && LiquidDoc.modelReference(in: paragraph.text) == nil
            && OrigamiReading.fencedCode(in: paragraph.text) == nil
            && OrigamiMath.displayTeX(in: paragraph.text) == nil
    }

    /// What a paragraph is when it is not running text. The Mac's
    /// reading draws exactly these kinds, in exactly this order
    /// (`OrigamiReadingView.standardParagraphView`); naming them once
    /// here is what keeps every reading view in this file — Scrolling,
    /// Horizontal, Focus, Outline, and an opened stretchtext — drawing
    /// the same document the same way. Tables, code and rules used to
    /// fall through to the inline text parser, which renders a table as
    /// its pipe-text, a code block with its fences showing, and a rule
    /// as the three literal characters.
    private enum VisionBlock {
        /// A dataset (4 Dec 2026): its card, opening the data cube.
        case dataset(LiquidDoc.DatasetFigure)
        case model(LiquidDoc.SpatialFigure)
        case image(id: String, alt: String)
        case table(LiquidDoc.Table)
        /// The pool lost this table; its pipe-text stands in.
        case tableMissing
        case code(String)
        /// A display equation's TeX, drawn as its readable words.
        case equation(String)
        case rule
    }

    private func block(of paragraph: LiquidDoc.Paragraph,
                       doc: LiquidDoc) -> VisionBlock? {
        if let dataset = LiquidDoc.datasetReference(in: paragraph.text) {
            return .dataset(dataset)
        }
        if let spatial = LiquidDoc.modelReference(in: paragraph.text) {
            return .model(spatial)
        }
        if let image = LiquidDoc.imageReference(in: paragraph.text) {
            return .image(id: image.id, alt: image.alt)
        }
        if let tableID = paragraph.tableID {
            if let table = doc.tables.first(where: { $0.identifier == tableID }) {
                return .table(table)
            }
            return .tableMissing
        }
        if let code = OrigamiReading.fencedCode(in: paragraph.text) {
            return .code(code)
        }
        if let tex = OrigamiMath.displayTeX(in: paragraph.text) {
            return .equation(tex)
        }
        if paragraph.text.trimmingCharacters(in: .whitespaces) == "---" {
            return .rule
        }
        return nil
    }

    @ViewBuilder
    private func blockView(_ block: VisionBlock,
                           paragraph: LiquidDoc.Paragraph,
                           doc: LiquidDoc) -> some View {
        switch block {
        case .dataset(let figure):
            VisionDatasetCard(figure: figure, docID: docID, paragraphID: paragraph.id)
        case .model(let figure):
            // The poster as the writer framed it; the model itself is
            // pulled into the room by hand.
            VisionSpatialFigureView(figure: figure, doc: doc,
                                    paragraphID: paragraph.id)
        case .image(let id, let alt):
            // No caption is drawn here: in an Origami document a
            // figure's caption is the paragraph that FOLLOWS it, which
            // renders itself, exactly as on the Mac.
            let asset = doc.assets.first { $0.id == id }
            // A linked figure's Show Reference: the same card an
            // in-text citation opens, by the figure's own key.
            let referenceKey = asset?.citationKey
                .flatMap { key in doc.references.contains { $0.id == key } ? key : nil }
            VisionFigureView(asset: asset,
                             alt: alt, docID: docID,
                             onShowReference: referenceKey.map { key in
                                 { citationTarget = CitationTarget(key: key) }
                             })
        case .table(let table):
            VisionTableView(table: table)
            // As a data cube (13 Dec 2026, profile §7.6): offered when a cube
            // can plot it; said so when the writer left it as one.
            if table.plottableColumns >= 2 {
                Button {
                    model.tableCubeRequest = .init(docID: docID, tableID: table.identifier)
                } label: {
                    Label(table.display == "cube" ? "Open as Data Cube, as the Writer Showed It" : "Open as Data Cube",
                          systemImage: "cube.transparent")
                }
                .buttonStyle(.bordered)
                .padding(.top, 6)
            }
        case .tableMissing:
            Text(paragraph.text)
                .font(.system(.callout, design: .monospaced))
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5),
                            in: RoundedRectangle(cornerRadius: 8))
        case .code(let code):
            // A code block as the page prints it: monospace in a quiet
            // box, whitespace exactly as written.
            Text(code)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5),
                            in: RoundedRectangle(cornerRadius: 8))
        case .equation(let tex):
            // Centred, as the page sets it; this view draws no MathML,
            // so the equation reads as its words.
            Text(OrigamiMath.readableTeX(tex))
                .font(.system(.body, design: .serif))
                .textSelection(.enabled)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 6)
        case .rule:
            Divider()
        }
    }

    /// One stretchtext block's detail, a callout under its host; the
    /// revealed words themselves fold it back.
    @ViewBuilder private func stretchBlock(id: String, run: [LiquidDoc.Paragraph],
                                           doc: LiquidDoc, hosted: Bool) -> some View {
        let isOpen = openStretch.contains(id)
        if !hosted {
            // A stretch with no text before it (rare) gets a toggle of
            // its own; a hosted one lives at its host's line end.
            Button {
                toggleStretch(id)
            } label: {
                Text(isOpen ? "\u{2039}" : "\u{00BB}")
                    .font(.callout.bold())
            }
            .buttonStyle(.plain)
            .help(isOpen ? "Close the stretchtext" : "Open the stretchtext")
            .padding(.bottom, 12)
        }
        if isOpen {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(run) { paragraph in
                    // A figure, table or code block can stand inside an
                    // opened stretch too.
                    if let block = block(of: paragraph, doc: doc) {
                        blockView(block, paragraph: paragraph, doc: doc)
                    } else {
                        Text(OrigamiReading.stretchRevealed(
                                inline(paragraph, doc: doc),
                                id: id, closing: paragraph.id == run.last?.id))
                            .font(font(for: paragraph))
                            .tint(.primary)
                    }
                }
            }
            .padding(.leading, 14)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(.tertiary)
                    .frame(width: 3)
            }
            .padding(.bottom, 12)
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

    /// A paragraph's words with their conventions live: citations as
    /// links on the origami-cite scheme, endnote daggers on
    /// origami-note, and — when a stretch follows — its `»`/`‹` toggle
    /// at the line's end.
    private func inline(_ paragraph: LiquidDoc.Paragraph, doc: LiquidDoc,
                        trailingStretch: (id: String, run: [LiquidDoc.Paragraph])? = nil)
        -> AttributedString {
        // The abstract's links into the paper (16 Nov 2026, an experiment).
        let words = abstractLinksOn ? (AbstractLinks.linkedText(for: paragraph, in: doc) ?? paragraph.text)
                                    : paragraph.text
        var out = OrigamiReading.inlineAttributed(words,
                                                  in: doc, citations: .authorDate,
                                                  appearance: readingScheme)
        out = painted(out, paragraphID: paragraph.id)
        if let focus = model.endnoteShelves[docID]?.focus { out = markingNote(focus, in: out, doc: doc) }
        if seeThrough { out = markingCitingSentences(in: out) }
        if let concept = model.conceptShelves[docID]?.focus { out = markingConcept(concept, in: out) }
        // Landed on from the abstract: lit a moment.
        if abstractTarget == paragraph.id { out.backgroundColor = Color.accentColor.opacity(0.22) }
        if !findTerm.isEmpty { out = markingFound(out) }
        if let trailing = trailingStretch,
           let url = URL(string: OrigamiReading.stretchScheme + ":" + trailing.id) {
            var mark = AttributedString(
                openStretch.contains(trailing.id) ? " \u{2039}" : " \u{00BB}")
            mark.link = url
            out += mark
        }
        return out
    }

    /// Every sentence that cites a work, in the citation colour, its mark
    /// bold — the passages the works behind the page are cited in.
    private func markingCitingSentences(in attributed: AttributedString) -> AttributedString {
        var out = attributed
        let marks = out.runs.compactMap { run -> Range<AttributedString.Index>? in
            guard let link = run.link, OrigamiReading.citationKey(from: link) != nil else { return nil }
            return run.range
        }
        guard !marks.isEmpty else { return out }
        let plain = String(out.characters)
        let text = plain as NSString
        var sentences: [NSRange] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .bySentences) { _, range, _, _ in
            sentences.append(range)
        }
        let colour = XRColourRoles.citationLine.color
        for mark in marks {
            let characters = out.characters.distance(from: out.startIndex, to: mark.lowerBound)
            let lower = plain.index(plain.startIndex, offsetBy: characters, limitedBy: plain.endIndex)
                .map { $0.utf16Offset(in: plain) } ?? 0
            if let sentence = sentences.first(where: { NSLocationInRange(lower, $0) }),
               let range = Range(sentence, in: plain), let attrRange = Range(range, in: out) {
                out[attrRange].foregroundColor = colour
            }
            out[mark].foregroundColor = colour
            out[mark].inlinePresentationIntent = .stronglyEmphasized
        }
        return out
    }

    /// The lit endnote's marks, lit in the words (16 Nov 2026).
    private func markingNote(_ noteID: String, in attributed: AttributedString,
                             doc: LiquidDoc) -> AttributedString {
        var out = attributed
        let ranges = out.runs.compactMap { run -> Range<AttributedString.Index>? in
            guard let link = run.link, let id = OrigamiReading.noteID(from: link),
                  OrigamiReading.endnote(withID: id, in: doc)?.id == noteID else { return nil }
            return run.range
        }
        for range in ranges {
            out[range].backgroundColor = Color.accentColor.opacity(0.55)
            out[range].foregroundColor = .white
        }
        return out
    }

    /// Every use of the lit concept in the words, lit (16 Nov 2026).
    private func markingConcept(_ term: String, in attributed: AttributedString) -> AttributedString {
        var out = attributed
        let plain = String(out.characters)
        guard let regex = try? NSRegularExpression(
            pattern: "\\b" + NSRegularExpression.escapedPattern(for: term) + "\\b", options: [.caseInsensitive]) else { return out }
        for match in regex.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
            guard let range = Range(match.range, in: plain), let attrRange = Range(range, in: out) else { continue }
            out[attrRange].backgroundColor = Color.yellow.opacity(0.45)
        }
        return out
    }

    /// The paragraph carrying a note's mark, outside the Notes themselves.
    private func markParagraphID(for noteID: String, in doc: LiquidDoc) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"\[note:([^\]]+)\]"#) else { return nil }
        let notes = Set(model.endnotes(of: docID).map(\.id))
        for paragraph in doc.body ?? [] where !notes.contains(paragraph.id) && paragraph.text.contains("[note:") {
            let text = paragraph.text as NSString
            for match in regex.matches(in: paragraph.text, range: NSRange(location: 0, length: text.length)) {
                let id = text.substring(with: match.range(at: 1))
                if OrigamiReading.endnote(withID: id, in: doc)?.id == noteID { return paragraph.id }
            }
        }
        return nil
    }

    /// The reading's own schemes, caught; true consumes the tap.
    private func handle(_ url: URL, doc: LiquidDoc) -> Bool {
        if let key = OrigamiReading.citationKey(from: url) {
            // As on the Mac (3 Dec 2026): a citation naming a book in the
            // library opens it at the cited paragraph; any other shows
            // its card.
            if !model.openCitedLibraryBook(key: key, in: doc) {
                citationTarget = CitationTarget(key: key)
            }
            return true
        }
        if let noteID = OrigamiReading.noteID(from: url) {
            // In the room (16 Nov 2026, Frode): the note stands above the
            // page — brought up if it is not there — and lights with its mark.
            if inRoom, let note = OrigamiReading.endnote(withID: noteID, in: doc) {
                model.spawnEndnote(note.id, in: docID)
            } else {
                noteTarget = NoteTarget(noteID: noteID)
            }
            return true
        }
        if url.scheme == OrigamiReading.stretchScheme {
            let raw = String(url.absoluteString
                .dropFirst(OrigamiReading.stretchScheme.count + 1))
            toggleStretch(raw.removingPercentEncoding ?? raw)
            return true
        }
        // From the abstract to the paragraph that takes it up (16 Nov 2026):
        // Horizontal turns to its page, and the paragraph lights a moment.
        if let target = AbstractLinks.target(from: url) {
            if let page = horizontalPages(of: doc).firstIndex(where: { $0.contains { $0.id == target } }) {
                jumpPage = page
            }
            abstractTarget = target
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                if abstractTarget == target { withAnimation { abstractTarget = nil } }
            }
            return true
        }
        // A YouTube link (16 Nov 2026, Frode): the video in a resizable
        // window here — or Safari, the reader's choice (3 Dec 2026, Frode:
        // "have choice to open in Safari or play now").
        if let video = YouTubeVideo(url: url) {
            youTubeChoice = YouTubeChoice(video: video, link: url)
            return true
        }
        // A video file at a web address — a Dropbox link (4 Dec 2026): Apple's
        // player in a window of its own, a spatial video in stereo.
        if let file = DirectVideo.url(from: url) {
            openWindow(id: "media", value: file)
            return true
        }
        // A book's own sound or film (16 Nov 2026): played in a window of
        // its own — the headset had no way to open them before.
        if url.scheme == "origami-media" {
            let raw = String(url.absoluteString.dropFirst("origami-media:".count))
            if let file = model.mediaURL(raw, docID: docID) { openWindow(id: "media", value: file) }
            return true
        }
        return false
    }

    @ViewBuilder private func paragraphView(_ paragraph: LiquidDoc.Paragraph,
                                            doc: LiquidDoc,
                                            trailingStretch: (id: String, run: [LiquidDoc.Paragraph])? = nil)
        -> some View {
        VStack(alignment: .leading, spacing: 2) {
            // The attribution is an affordance here as on the Mac: the
            // name opens everything this person has said.
            if let speaker = paragraph.speaker {
                Button {
                    browsingSpeaker = SpeakerSelection(name: speaker)
                } label: {
                    Text(speaker)
                        .font(.system(size: 12, weight: .semibold))
                        .kerning(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Everything \(speaker) has said in this library")
            }
            if mode == .outline, paragraph.effectiveHeading != nil {
                // A heading in the outline folds and unfolds its section.
                Button {
                    if expanded.contains(paragraph.id) {
                        expanded.remove(paragraph.id)
                    } else {
                        expanded.insert(paragraph.id)
                    }
                } label: {
                    Text(paragraph.renderedText)
                        .font(font(for: paragraph))
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .help(expanded.contains(paragraph.id)
                      ? "Fold this section" : "Open this section")
            } else if let block = block(of: paragraph, doc: doc) {
                // A figure, a live table, a code block, a rule — every
                // kind the Mac's reading draws, drawn here the same way.
                blockView(block, paragraph: paragraph, doc: doc)
            } else {
                // Links wear the body's own ink, and the words select:
                // the selection carries the reader's verbs — Copy, Copy
                // Citation, Highlight, Note — as on the phone.
                let selectable = VisionSelectableParagraph(
                    attributed: inline(paragraph, doc: doc, trailingStretch: trailingStretch),
                    baseSize: max((paragraphBaseSize(paragraph) + fontDelta) * typeScale, 6),
                    baseBold: paragraph.effectiveHeading != nil,
                    onLink: { handle($0, doc: doc) },
                    onCopyCitation: { selected in
                        copySelectionCitation(doc, paragraph: paragraph, selected: selected)
                    },
                    onCopyLink: { copyParagraphLink(doc, paragraphID: paragraph.id) },
                    placeOnGlobe: { selected in placeOnGlobe(selected) },
                    onAddToLiquidSpace: { selected, prefix, suffix in
                        addPassage(doc, paragraphID: paragraph.id, selected, prefix: prefix, suffix: suffix)
                    },
                    dragCitation: { selected in
                        citationItem(doc, paragraph: paragraph, selected: selected)
                    },
                    onFloat: { selected, prefix, suffix in
                        model.floatText(on: VisionModel.ReaderSelection(
                            address: docID, paragraphID: paragraph.id,
                            text: selected, prefix: prefix, suffix: suffix))
                    },
                    onHighlight: { kind, selected, prefix, suffix in
                        model.addTag(kind, on: VisionModel.ReaderSelection(
                            address: docID, paragraphID: paragraph.id,
                            text: selected, prefix: prefix, suffix: suffix))
                    },
                    onNote: { selected, prefix, suffix in
                        noteDraft = ""
                        annotating = VisionModel.ReaderSelection(
                            address: docID, paragraphID: paragraph.id,
                            text: selected, prefix: prefix, suffix: suffix)
                    },
                    onRemoveHighlights: { selected in
                        removeHighlights(doc: doc, paragraph: paragraph, selected: selected)
                    },
                    onLongPress: {
                        verbShowsKinds = false
                        verbParagraph = paragraph
                    },
                    onSelection: { report in
                        if let report {
                            // New words open the full menu at once (30 Nov
                            // 2026, Frode), their information beside it — no
                            // second pinch on the sphere asked for.
                            if dotSelection?.paragraphID != paragraph.id
                                || dotSelection?.text != report.text {
                                dotMenuOpen = true
                            }
                            dotSelection = VisionDotSelection(
                                paragraphID: paragraph.id, text: report.text,
                                prefix: report.prefix, suffix: report.suffix,
                                point: report.point)
                            // The room reads the words too: the reading's
                            // sphere connects them to other papers.
                            let words = VisionModel.SelectedWords(text: report.text, paragraphID: paragraph.id)
                            if model.readerSelectedWords[docID] != words {
                                model.readerSelectedWords[docID] = words
                            }
                            // An open panel follows the new words, where
                            // it stands.
                            if contextTarget != nil {
                                contextTarget = VisionContextTarget(
                                    docID: docID, paragraphID: paragraph.id,
                                    text: report.text, prefix: report.prefix,
                                    suffix: report.suffix)
                            }
                        } else if let dot = dotSelection, dot.paragraphID == paragraph.id {
                            // A pinch elsewhere on the page (29 Nov 2026,
                            // Frode): the sphere, its menu and its card go.
                            // But a pinch on the sphere, the menu or the
                            // card can clear the text view's selection on
                            // its way past — so a moment is waited, and a
                            // touch of theirs keeps them.
                            // (The room keeps the last words: the sphere is
                            // pinched after the selection.)
                            let cleared = Date.now
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(450))
                                guard dotSelection == dot, dotTouchedAt < cleared.addingTimeInterval(-0.2)
                                else { return }
                                closeDotMenu()
                            }
                        }
                    },
                    clearToken: selectionClearToken,
                    // A Part's title centred (11 Dec 2026).
                    alignment: paragraph.isPart ? .center : .natural)
                // NO presented menu can appear on a RealityKit
                // attachment (no window to present into) — the text
                // view's own long-press recognizer summons the
                // floating verb bar, drawn inside the panel itself.
                selectable
                    .overlay(alignment: .topLeading) {
                        if let dot = dotSelection, dot.paragraphID == paragraph.id {
                            selectionDot(dot, doc: doc)
                        }
                    }
            }
        }
        .padding(.bottom, 12)
        // The paragraph being read aloud wears a quiet wash.
        .background {
            if readAloud.paragraphID == paragraph.id {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.accentColor.opacity(0.14))
                    .padding(-6)
            }
        }
        // The paragraph with the dot draws above its neighbours, so the
        // dot's menu is never covered by the next paragraph.
        .zIndex(dotSelection?.paragraphID == paragraph.id ? 1 : 0)
        // Transpoint: a citing passage, or a cited section, tells the
        // room where it stands on the page, so its lines meet it as
        // the page scrolls.
        .background {
            if model.transpointReport[docID]?.contains(paragraph.id) == true
                || model.behindReport[docID]?.contains(paragraph.id) == true {
                Color.clear
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named(FigureGeometry.pageSpace))
                    } action: { frame in
                        model.transpointGeometry.note(document: docID, paragraph: paragraph.id, frame: frame)
                    }
            }
        }
        // A paragraph an Analysis card names (7 Dec 2026): it says where it
        // stands, so the card's line meets it as the page scrolls.
        .background {
            if ReadingAnalysisRoom.shared.watches(docID, paragraph.id) {
                Color.clear
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named(FigureGeometry.pageSpace))
                    } action: { frame in
                        ReadingAnalysisRoom.shared.note(docID, paragraph.id, frame: frame)
                    }
            }
        }
        // The lit endnote's mark (16 Nov 2026): its paragraph says where it
        // stands, so the line from the note meets it as the page scrolls.
        .background {
            if model.endnoteShelves[docID]?.markParagraph == paragraph.id {
                Color.clear
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named(FigureGeometry.pageSpace))
                    } action: { frame in
                        model.endnoteGeometry.marks[docID] = frame
                    }
            }
        }
        // A place pinched on a globe or map lands here: the passage lit for
        // three seconds, then fading (6 Dec 2026, Frode).
        .background {
            if model.placeFlash[docID] == paragraph.id {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.yellow.opacity(0.32))
                    .padding(-8)
                    .transition(.opacity)
            }
        }
        .id(paragraph.id)   // the contents land here
    }

    /// The chrome dot just below and right of where the selection ends;
    /// a pinch opens its menu (see dotMenu).
    @ViewBuilder private func selectionDot(_ dot: VisionDotSelection,
                                           doc: LiquidDoc) -> some View {
        ZStack(alignment: .topLeading) {
            Button {
                dotTouchedAt = .now
                dotMenuOpen.toggle()
            } label: {
                // Author's real chrome ball (2 Nov 2026), lit by the room,
                // on its dark disc — drawn only; the invisible circle over
                // it takes the pinch.
                ZStack {
                    Circle()
                        .fill(Color.black.opacity(0.55))
                        .frame(width: 26, height: 26)
                    ChromeSphere(size: 22, lifted: dotMenuOpen)
                        .allowsHitTesting(false)
                    Circle()
                        .fill(Color.white.opacity(0.002))
                }
                // Held to 32 points so the target stops short of the
                // system's end handle beside it.
                .frame(width: 32, height: 32)
                .contentShape(.hoverEffect, Circle())
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            // A look at the sphere is a look at its group: the selected
            // words' definitions fade in beside it (29 Nov 2026), as
            // Author's dot fades its menu in.
            .hoverEffect(in: HoverEffectGroup(dotLookNamespace)) { effect, _, _ in effect.opacity(1) }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(Self.readerSpace))
            } action: { frame in
                dotAnchor = CGPoint(x: frame.midX, y: frame.midY)
            }
            // Level with the system's own end handle — the blue ball
            // hanging about 23 points below the caret's foot (measured
            // on device, 5 Oct 2026) — and just to its left, so the
            // handle stays free to drag. The 32-point target is offset
            // by its half.
            .offset(x: dot.point.x - 1 - 30 - 16, y: dot.point.y + 23 - 16)
        }
    }

    /// The dot's menu, drawn in the reading's own overlay like the verb
    /// bar — inside a paragraph it was covered by its neighbours.
    @ViewBuilder private func dotMenu(_ dot: VisionDotSelection, doc: LiquidDoc) -> some View {
        let selection = VisionModel.ReaderSelection(
            address: docID, paragraphID: dot.paragraphID,
            text: dot.text, prefix: dot.prefix, suffix: dot.suffix)
        VisionSelectionMenu(
            doc: doc, docID: docID, text: dot.text, wiki: dotWiki,
            onShowAll: {
                startFind(dot.text)
                closeDotMenu()
            },
            onContext: {
                // The menu steps aside as the panel opens beside the dot.
                contextTarget = VisionContextTarget(
                    docID: docID, paragraphID: dot.paragraphID, text: dot.text,
                    prefix: dot.prefix, suffix: dot.suffix)
                contextAnchor = dotAnchor
                contextShift = .zero
                dotMenuOpen = false
            },
            onHighlight: { kind in
                model.addTag(kind, on: selection)
                closeDotMenu()
            },
            onNote: {
                noteDraft = ""
                annotating = selection
                closeDotMenu()
            },
            onCite: {
                if let paragraph = doc.body?.first(where: { $0.id == dot.paragraphID }) {
                    copySelectionCitation(doc, paragraph: paragraph, selected: dot.text)
                }
                closeDotMenu()
            },
            onCopy: {
                UIPasteboard.general.string = dot.text
                closeDotMenu()
            },
            onCopyWithView: {
                copyWithView(doc, paragraphID: dot.paragraphID, selected: dot.text)
                closeDotMenu()
            },
            onCopyLink: {
                copyParagraphLink(doc, paragraphID: dot.paragraphID)
                closeDotMenu()
            },
            onShowOnGlobe: placeOnGlobe(dot.text).map { found in
                (found.title, { found.show(); closeDotMenu() })
            },
            onAddToLiquidSpace: {
                addPassage(doc, paragraphID: dot.paragraphID, dot.text, prefix: dot.prefix, suffix: dot.suffix)
                closeDotMenu()
            },
            onLift: {
                model.floatText(on: selection)
                closeDotMenu()
            },
            onTraverse: traverseName.flatMap { name in
                model.traversalSeriesID(forDocID: docID) == nil ? nil : {
                    closeDotMenu()
                    model.traverse(name, fromDocID: docID)
                }
            })
        .fixedSize()
    }

    static let readerSpace = "visionReader"

    /// What Traverse would centre on: the selected words' defined concept,
    /// else their Wikipedia entry's title; nil for neither.
    private var traverseName: String? {
        model.selectedConcepts[docID]?.first?.term ?? dotWiki?.title
    }

    /// The panel leaves the reading for a window the reader can place
    /// anywhere in the room.
    /// The card's room, in the reading's points: its width, and the height
    /// kept clear above the menu for it.
    private static let asideCardRoom = CGSize(width: 340, height: 240)
    /// The menu's width, about.
    private static let dotMenuWidth: CGFloat = 240
    /// The open menu's measured width, so its card stands just right of it.
    @State private var dotMenuMeasuredWidth: CGFloat = Self.dotMenuWidth

    private func tearOffContext(_ target: VisionContextTarget) {
        openWindow(id: "context", value: target)
        contextTarget = nil
        contextShift = .zero
    }

    /// The dot's menu just right of and below the dot, and the context
    /// panel beside where it was opened — to the dot's left when the
    /// right has no room.
    @ViewBuilder private func dotLayer(_ doc: LiquidDoc, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            if dotMenuOpen, let dot = dotSelection {
                // The words' information off to the menu's right, its top
                // level with the menu's, never in front of it (3 Dec 2026,
                // Frode; was its left, 1 Dec, which on the headset drew it
                // over the menu).
                dotMenu(dot, doc: doc)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { dotMenuMeasuredWidth = $0 }
                    .overlay(alignment: .topTrailing) {
                        if let card = model.asideCard(docID: docID, concept: model.selectedConcepts[docID]?.first,
                                                      wiki: dotWiki, side: 1) {
                            AsideCardView(card: card, onAside: { setAside(card, side: 1) })
                                .frame(width: Self.asideCardRoom.width)
                                .fixedSize(horizontal: false, vertical: true)
                                .offset(x: Self.asideCardRoom.width + 10)
                        }
                    }
                    // A pinch on the menu is not a pinch elsewhere.
                    .simultaneousGesture(SpatialTapGesture().onEnded { _ in dotTouchedAt = .now })
                    .offset(x: dotAnchor.x + 26, y: dotAnchor.y - 6)
                    .offset(z: 40)
            } else if dotSelection != nil,
                      let card = model.asideCard(docID: docID, concept: model.selectedConcepts[docID]?.first,
                                                 wiki: dotWiki, side: 1) {
                // The defined concept, or else Wikipedia's entry, where it
                // stands while the menu is open (1 Dec 2026, Frode): to the
                // left of the menu's place, or to its right when the page
                // has no room there — never over or under the sphere, where
                // a pinch opens the menu and the card had hidden it.
                // Dragged sideways, or its Aside pinched, it goes to stand
                // beside the reading.
                // Where it stands by the open menu: off to its right.
                let width = Self.asideCardRoom.width
                let x = dotAnchor.x + 26 + dotMenuMeasuredWidth + 10
                AsideCardView(card: card, onAside: { setAside(card, side: 1) })
                    .frame(width: width, height: 0, alignment: .top)
                    .offset(x: x + dotDrag.width, y: dotAnchor.y - 6)
                    .offset(z: 40)
                    // Nor is a pinch on the card.
                    .simultaneousGesture(SpatialTapGesture().onEnded { _ in dotTouchedAt = .now })
                    .gesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged {
                                dotTouchedAt = .now
                                dotDrag = $0.translation
                            }
                            .onEnded { value in
                                dotTouchedAt = .now
                                dotDrag = .zero
                                // A deliberate pull to either side sets it
                                // aside there.
                                if abs(value.translation.width) > 60 {
                                    setAside(card, side: value.translation.width < 0 ? -1 : 1)
                                }
                            })
                    .animation(.easeOut(duration: 0.15), value: dotDrag == .zero)
            }
            if let target = contextTarget {
                let width: CGFloat = 420
                let height: CGFloat = min(540, max(size.height - 24, 240))
                let right = contextAnchor.x + 30
                let x = right + width <= size.width ? right : max(contextAnchor.x - 30 - width, 8)
                let y = min(max(contextAnchor.y - 60, 12), max(size.height - height - 12, 12))
                VisionContextPanel(
                    target: target,
                    onClose: { contextTarget = nil },
                    onDrag: { translation in
                        let start = contextShiftStart ?? contextShift
                        contextShiftStart = start
                        contextShift = CGSize(width: start.width + translation.width,
                                              height: start.height + translation.height)
                    },
                    onDragEnd: {
                        contextShiftStart = nil
                        // Dragged well off the reading: it tears away
                        // into a window of its own.
                        let left = x + contextShift.width
                        let top = y + contextShift.height
                        if left < -width / 2 || left + width / 2 > size.width
                            || top < -height / 3 || top + height * 2 / 3 > size.height + height / 3 {
                            tearOffContext(target)
                        }
                    },
                    onTearOff: { tearOffContext(target) })
                    .frame(width: width, height: height)
                    .offset(x: x + contextShift.width, y: y + contextShift.height)
                    .offset(z: 40)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // The selected words looked up as they settle, ready before the
        // sphere is looked at.
        .task(id: dotSelection.map { $0.paragraphID + "\u{1F}" + $0.text }) { await lookUpWiki(doc) }
        // The bar under the reading asks (30 Nov 2026): find, end the find,
        // the type and colours strip, the note on the article.
        .onChange(of: model.readerRequest) {
            guard let request = model.readerRequest, request.docID == docID else { return }
            model.readerRequest = nil
            switch request.kind {
            case .find(let term): startFind(term)
            case .endFind: endFind()
            case .themes:
                themesOpen.toggle()
                if themesOpen { contentsOpen = false }
            case .annotate:
                noteDraft = model.documentNote(forAddress: docID)?.body?.value ?? ""
                annotating = nil
                annotatingDocument = true
            }
        }
        // A pinch out in the room (29 Nov 2026, Frode): the sphere, its
        // menu and its card go, and the words are no longer selected.
        .onChange(of: model.dismissSelectionsStamp) {
            guard dotSelection != nil || dotMenuOpen else { return }
            closeDotMenu()
            selectionClearToken += 1
        }
    }

    /// Wikipedia on the selected words, when they are of note (29 Nov
    /// 2026, Frode: "wiki data quickly for any element the user selects"):
    /// a name or a term, or words naming a defined concept — never a
    /// sentence or a passage. The concept's own name is asked when the
    /// words were only near it. Off with Settings' Wikipedia switch or
    /// Local Only; answers are kept for the session.
    private func lookUpWiki(_ doc: LiquidDoc) async {
        dotWiki = nil
        guard let dot = dotSelection, ContextOnline.isOn(ContextOnline.conceptKey) else { return }
        // A selection still being dragged is not asked about.
        try? await Task.sleep(for: .milliseconds(350))
        if Task.isCancelled { return }
        let query = ContextQuery.make(text: dot.text, doc: doc, isKnownName: { model.knowsAuthor(named: $0) })
        let term: String
        if let concept = model.selectedConcepts[docID]?.first, concept.score >= 0.7 {
            term = concept.term
        } else if [.name, .term].contains(query.kind),
                  query.text.split(whereSeparator: \.isWhitespace).count <= 8 {
            term = query.text
        } else {
            return
        }
        let found = await ContextOnline.concept(for: term)
        if Task.isCancelled { return }
        dotWiki = found
    }

    /// The menu done with: it closes, and the dot goes with it.
    private func closeDotMenu() {
        dotMenuOpen = false
        dotSelection = nil
    }

    /// The floating verb bar: the reader's verbs on the long-pressed
    /// paragraph, drawn INSIDE the panel (presentations cannot appear
    /// on an attachment) and standing toward the reader like the
    /// citation sheet. Highlight opens its kinds as a second row.
    @ViewBuilder private func paragraphVerbBar(
        _ paragraph: LiquidDoc.Paragraph, doc: LiquidDoc) -> some View {
        let selection = VisionModel.ReaderSelection(
            address: docID, paragraphID: paragraph.id,
            text: paragraph.text, prefix: nil, suffix: nil)
        VStack(spacing: 8) {
            if verbShowsKinds {
                HStack(spacing: 8) {
                    ForEach(ReaderAnnotationKind.allCases, id: \.self) { kind in
                        Button(VisionAnnotationInk.displayName(of: kind)) {
                            model.addTag(kind, on: selection)
                            verbParagraph = nil
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Button("Cite", systemImage: "quote.opening") {
                    copySelectionCitation(doc, paragraph: paragraph,
                                          selected: paragraph.text)
                    verbParagraph = nil
                }
                Button("Highlight", systemImage: "highlighter") {
                    verbShowsKinds.toggle()
                }
                Button("Note\u{2026}", systemImage: "square.and.pencil") {
                    noteDraft = ""
                    annotating = selection
                    verbParagraph = nil
                }
                Button("Lift", systemImage: "balloon") {
                    model.floatText(on: selection)
                    verbParagraph = nil
                }
                Button("Copy", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = paragraph.text
                    verbParagraph = nil
                }
                Button("Copy Link to Paragraph", systemImage: "link") {
                    copyParagraphLink(doc, paragraphID: paragraph.id)
                    verbParagraph = nil
                }
                Button {
                    verbParagraph = nil
                } label: {
                    Image(systemName: "xmark")
                }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(12)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 16))
    }

    /// The reference list closing the reading, as on the Mac.
    @ViewBuilder private func referencesSection(_ doc: LiquidDoc) -> some View {
        if !doc.references.isEmpty, mode == .scroll || mode == .horizontal {
            Divider()
                .padding(.vertical, 12)
            Text("References")
                .font(AppFonts.heading((23 + fontDelta) * typeScale))
                .padding(.bottom, 8)
            ForEach(Array(doc.references.enumerated()), id: \.element.id) { index, reference in
                Text(referenceLine(reference, number: index + 1))
                    .font(AppFonts.body(max((14 + fontDelta) * typeScale, 6)))
                    .textSelection(.enabled)
                    .padding(.bottom, 6)
            }
        }
    }

    private func referenceLine(_ reference: LiquidDoc.Reference, number: Int) -> String {
        let fields = BibTeXParser.first(reference.bibtex)?.fields ?? [:]
        var parts: [String] = []
        if let author = fields["author"], !author.isEmpty { parts.append(author) }
        if let year = fields["year"], !year.isEmpty { parts.append("(\(year))") }
        if let title = fields["title"], !title.isEmpty { parts.append(title) }
        if parts.isEmpty { parts.append(reference.citedAs ?? reference.bibtex) }
        return "[\(reference.number ?? number)] " + parts.joined(separator: ". ")
    }

    // MARK: The foot bar — the Mac's reading controls

    /// In the room the reading has no bar of its own (30 Nov 2026, Frode):
    /// its controls stand on the bar under the page (ReaderPadBar). Only
    /// what that bar unfolds here stands at the page's foot — the type and
    /// colours strip, the contents.
    @ViewBuilder private func footBar(_ doc: LiquidDoc, proxy: ScrollViewProxy?) -> some View {
        if inRoom {
            VStack(spacing: 6) {
                if themesOpen { themeStrip }
                if contentsOpen {
                    contentsStrip(doc, headings: (doc.body ?? []).filter { $0.effectiveHeading != nil })
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, themesOpen || contentsOpen ? 12 : 0)
        } else {
            windowFootBar(doc, proxy: proxy)
        }
    }

    private func windowFootBar(_ doc: LiquidDoc, proxy: ScrollViewProxy?) -> some View {
        let headings = (doc.body ?? []).filter { $0.effectiveHeading != nil }
        // In the room (15 Nov 2026, Frode) no Scrolling, Scroll or
        // Horizontal: the reading is Horizontal, and a chosen view pinched
        // again goes back to it. (No Fold here any more, 16 Nov 2026, Frode:
        // the ✕ left of the grab bar closes the reading.)
        // In the room the first word is Horizontal (16 Nov 2026, Frode; was
        // the Focus view), and Focus, after References, is the room's: only
        // this reading stands.
        let modes: [Mode] = inRoom ? [.horizontal, .outline, .ai, .references]
            : [.faithful, .scroll, .horizontal, .focus, .outline, .ai, .references]
        let bar = HStack(spacing: 12) {
            Spacer(minLength: 0)
            ForEach(Array(modes.enumerated()), id: \.offset) { index, word in
                if index > 0 { separator }
                // In the room the one word flips between Author's two
                // (18 Nov 2026, Frode): Spread while the pages stand side
                // by side, Scroll while one column does.
                let roomToggle = inRoom && word == .horizontal
                modeWord(roomToggle && singlePage ? Mode.scroll.word : word.word,
                         chosen: findTerm.isEmpty && (mode == word || (roomToggle && singlePage))) {
                    findTerm = ""
                    modeBeforeFind = nil
                    if roomToggle, mode == .horizontal {
                        // Spread toggles: every page side by side, or one.
                        modeRaw = singlePage ? Mode.horizontal.rawValue : Mode.scroll.rawValue
                    } else {
                        modeRaw = inRoom && mode == word ? Mode.horizontal.rawValue : word.rawValue
                    }
                    if word == .outline { expanded = [] }
                    if word == .focus { focusIndex = 0 }
                }
            }
            // In the room (15 Nov 2026, Frode): the Reading Desk toggle and
            // the pose cycle, right of References — the panel has no title
            // bar now.
            if inRoom {
                separator
                // Pictures (16 Nov 2026, Frode): every image the paper
                // carries, above the page; dimmed for a paper with none.
                let pictured = !model.media(of: docID).isEmpty
                let picturing = model.picturesShown.contains(docID)
                Button {
                    if picturing { model.picturesShown.remove(docID) } else { model.picturesShown.insert(docID) }
                } label: {
                    Image(systemName: picturing ? "photo.fill" : "photo")
                        .foregroundStyle(picturing ? .primary : .secondary)
                }
                .buttonStyle(.plain)
                .disabled(!pictured)
                .opacity(pictured ? 1 : 0.35)
                .help(pictured ? "Media — every picture, object, sound and film in the paper, above the page"
                               : "This paper has no pictures or other media")
                separator
                // (Linked Abstract left the bar 19 Nov 2026, Frode.)
                // C (16 Nov 2026, Frode): the concepts the paper names — or,
                // with none, the model's reading of them — under the page.
                // Dimmed only when there are none and no model to ask.
                let conceptsHere = !model.concepts(mentionedIn: docID).isEmpty || OrigamiLLM.shared.canRespond
                modeWord("C", chosen: model.conceptShelves[docID]?.shown == true) {
                    model.toggleConcepts(docID)
                }
                .disabled(!conceptsHere)
                .opacity(conceptsHere ? 1 : 0.35)
                .help(conceptsHere ? "Concepts — what the paper relies on, under the page" : "No concepts known and no model to ask")
                separator
                // E (16 Nov 2026, Frode): the endnotes above the page; dimmed
                // for a paper with none.
                let notes = !model.endnotes(of: docID).isEmpty
                modeWord("E", chosen: model.endnoteShelves[docID]?.all == true) {
                    model.toggleEndnotes(docID)
                }
                .disabled(!notes)
                .opacity(notes ? 1 : 0.35)
                .help(notes ? "Endnotes — above the page" : "This paper has no endnotes")
                // The author's knowledge chandelier (26 Nov 2026): only for
                // a paper that carries one.
                if doc.layouts.contains(where: { $0.chandelier != nil }) {
                    separator
                    modeWord("Chandelier", chosen: model.chandelierDocID == docID) {
                        model.toggleChandelier(docID)
                    }
                    .help("The author's knowledge chandelier — the paper's sections and concepts hung from the ceiling")
                }
                // The series' other volumes (11 Dec 2026): only for a book
                // that carries them.
                if doc.layouts.contains(where: { $0.volumes != nil }) {
                    separator
                    modeWord("Volumes", chosen: model.volumesDocID == docID) {
                        model.toggleVolumes(docID)
                    }
                    .help("The series' other volumes, standing where the author put them round this book")
                }
                // (Focus stands under the page now, 19 Nov 2026, Frode:
                // ReaderFocusButton.)
                // (The pose — upright, drafting board, flat — and Pin and Set
                // Aside stand among the pills under the page now, 18 Nov 2026,
                // Frode: ReaderPoseButton, ReaderPileButton.)
            }
            separator
            // Annotate (18 Nov 2026, Frode): the reader's note on the whole
            // article, in Scroll and Spread — the same note the Mac's
            // reading header shows. Bold once one is written.
            if mode == .scroll || mode == .horizontal {
                let written = model.documentNote(forAddress: docID) != nil
                modeWord("Annotate", chosen: written) {
                    noteDraft = model.documentNote(forAddress: docID)?.body?.value ?? ""
                    annotating = nil
                    annotatingDocument = true
                }
                .help(written ? "Your note on this article — pinch to edit" : "Write a note about this article")
                separator
            }
            if findFieldOpen {
                TextField("Find", text: $findDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                    .onSubmit { startFind(findDraft) }
            }
            Button {
                if findFieldOpen, !findDraft.trimmingCharacters(in: .whitespaces).isEmpty {
                    startFind(findDraft)
                } else {
                    findFieldOpen.toggle()
                }
            } label: {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(findTerm.isEmpty ? .secondary : .primary)
            }
            .buttonStyle(.plain)
            .help("Find — the paper folded to every use of the words")
            // In the room (16 Nov 2026, Frode): no margin, no reading aloud,
            // and no Contents — Outline is the whole outline now.
            if !inRoom {
            Button {
                marginOn.toggle()
                if marginOn, mode != .scroll, mode != .outline {
                    modeRaw = Mode.scroll.rawValue
                }
            } label: {
                Image(systemName: "sidebar.right")
                    .foregroundStyle(marginOn ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .help(marginOn ? "Hide the margin" : "Margin — your notes and the AI summary beside the page")
            Button {
                toggleReadAloud(doc)
            } label: {
                Image(systemName: readAloud.isSpeaking
                      ? (readAloud.isPaused ? "play.fill" : "pause.fill")
                      : "speaker.wave.2")
                    .foregroundStyle(readAloud.isSpeaking ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .help(readAloud.isSpeaking ? "Pause or resume reading aloud" : "Read aloud")
            if readAloud.isSpeaking {
                Button {
                    readAloud.stop()
                } label: {
                    Image(systemName: "stop.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Stop reading aloud")
            }
            Button {
                showsContents = true
            } label: {
                Image(systemName: "list.bullet")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(headings.isEmpty || proxy == nil)
            .help("Contents — every section, one click away")
            .popover(isPresented: $showsContents) {
                List(headings) { heading in
                    Button {
                        showsContents = false
                        withAnimation { proxy?.scrollTo(heading.id, anchor: .top) }
                    } label: {
                        Text(heading.text)
                            .fontWeight(heading.isPart ? .bold : nil)
                            .frame(maxWidth: heading.isPart ? .infinity : nil, alignment: .center)
                            .padding(.leading, CGFloat(max((heading.effectiveHeading ?? 1) - 1, 0)) * 14)
                    }
                }
                .frame(minWidth: 320, minHeight: 240)
            }
            }
            if inRoom {
                // Type size and the themes, unfolding above the bar.
                Button {
                    themesOpen.toggle()
                    if themesOpen { contentsOpen = false }
                } label: {
                    Text("Aa")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(themesOpen ? .primary : .secondary)
                }
                .buttonStyle(.plain)
                .help("Type size and colours")
            } else {
            Menu {
                Button("Bigger") { fontDelta = min(fontDelta + 1, 12) }
                Button("Smaller") { fontDelta = max(fontDelta - 1, -4) }
                Divider()
                Button("Reset Size") { fontDelta = 0 }
            } label: {
                Text("Aa")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .help("The reading's type size")
            }
            Spacer()
        }
        // High contrast in the room (16 Nov 2026, Frode): every command
        // almost white, whatever the reading's colours — the chosen view
        // white, the rest a breath under it.
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassBackgroundEffect()
        // After the glass, so the glass itself goes dark under the ink.
        .modifier(RoomInk(on: inRoom))
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        // Aa unfolded, in the room: the strip stands above the bar, in
        // room of its own (15 Nov 2026: laid over the bar it was cut off
        // at the top).
        return VStack(spacing: 6) {
            if inRoom, themesOpen {
                themeStrip
                    .padding(.horizontal, 24)
            }
            if inRoom, contentsOpen {
                contentsStrip(doc, headings: headings)
                    .padding(.horizontal, 24)
            }
            bar
        }
    }

    /// The reading's sections in the room, above the bar: each one turns
    /// Horizontal to the page it starts on; OK puts the list away.
    private func contentsStrip(_ doc: LiquidDoc, headings: [LiquidDoc.Paragraph]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Contents").font(.callout.weight(.semibold))
                Spacer()
                Button {
                    contentsOpen = false
                } label: {
                    Text("OK")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .overlay(Capsule().strokeBorder(.primary.opacity(0.6), lineWidth: 1.2))
                        .contentShape(Capsule())
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(headings) { heading in
                        Button {
                            let pages = horizontalPages(of: doc)
                            let page = pages.firstIndex { $0.contains { $0.id == heading.id } } ?? 0
                            modeRaw = Mode.horizontal.rawValue
                            jumpPage = page
                            contentsOpen = false
                        } label: {
                            Text(heading.text)
                                .fontWeight(heading.isPart ? .bold : nil)
                                .lineLimit(1)
                                .padding(.leading, CGFloat(max((heading.effectiveHeading ?? 1) - 1, 0)) * 14)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: heading.isPart ? .center : .leading)
                                .contentShape(Rectangle())
                        }
                        .hoverEffect(.highlight)
                    }
                }
            }
            .frame(maxHeight: 300)
        }
        .font(.callout)
        .buttonStyle(.plain)
        .frame(maxWidth: 520)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassBackgroundEffect()
        .environment(\.colorScheme, .dark)
    }

    /// Type size, then the reading's colours: the room's glass and every
    /// reader theme (Sepia, Cream, Night…), each a swatch of its paper with
    /// a line of its ink, the chosen one ringed.
    private var themeStrip: some View {
        // High contrast (30 Nov 2026, Frode): every button white on a near-
        // black ground, outlined, whatever the room behind or the reading.
        HStack(spacing: 10) {
            Button { fontDelta = max(fontDelta - 1, -4) } label: { Self.contrastPill("A\u{2212}") }
            Button { fontDelta = min(fontDelta + 1, 12) } label: { Self.contrastPill("A+") }
            Button { fontDelta = 0 } label: { Self.contrastPill("Reset") }
            separator
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    themeSwatch(name: "Glass", paper: nil, ink: nil, chosen: readingTheme == nil) {
                        readingThemeRaw = ""
                    }
                    ForEach(ReaderTheme.allCases) { theme in
                        themeSwatch(name: theme.displayName,
                                    paper: theme.background(for: .light) ?? .white,
                                    ink: theme.textColor(for: .light) ?? .black,
                                    chosen: readingTheme == theme) {
                            readingThemeRaw = theme.rawValue
                        }
                    }
                }
            }
            .frame(maxWidth: 520)
            separator
            // OK closes the chooser (15 Nov 2026).
            Button {
                themesOpen = false
            } label: {
                Self.contrastPill("OK")
            }
        }
        .font(.callout)
        .buttonStyle(.plain)
        .foregroundStyle(Color.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(white: 0.07).opacity(0.94)))
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 22))
        .environment(\.colorScheme, .dark)
    }

    /// A high-contrast button face: white words in a white outline on a
    /// near-black pill, a little brighter under the eye.
    static func contrastPill(_ title: String, small: Bool = false) -> some View {
        Text(title)
            .font(small ? .caption.weight(.semibold) : .callout.weight(.semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, small ? 10 : 14)
            .padding(.vertical, small ? 4 : 6)
            .background(Capsule().fill(Color.black))
            .overlay(Capsule().strokeBorder(Color.white, lineWidth: 1.5))
            .contentShape(Capsule())
            .hoverEffect(.highlight)
    }

    private func themeSwatch(name: String, paper: Color?, ink: Color?, chosen: Bool,
                             choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(paper ?? Color.white.opacity(0.12))
                    Text("Aa")
                        .font(.system(size: 13, weight: .semibold, design: .serif))
                        .foregroundStyle(ink ?? .white)
                }
                .frame(width: 44, height: 30)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(chosen ? Color.accentColor : Color.white.opacity(0.3),
                                  lineWidth: chosen ? 2 : 0.8))
                Text(name)
                    .font(.caption2.weight(chosen ? .semibold : .regular))
                    .foregroundStyle(Color.white.opacity(chosen ? 1 : 0.85))
                    .lineLimit(1)
            }
            .frame(width: 64)
            .contentShape(Rectangle())
        }
        .hoverEffect(.highlight)
    }

    /// The pose cycle's icon and words: standing → the 45° drafting
    /// board → flat on the table → standing again.
    private var poseIcon: String {
        switch model.pose(of: docID) {
        case .upright: "arrow.down.to.line.compact"
        case .tilted: "arrow.down.to.line"
        case .flat: "arrow.up.to.line.compact"
        }
    }

    private var poseHelp: String {
        switch model.pose(of: docID) {
        case .upright: "Tilt the page like a drafting board"
        case .tilted: "Lay the page flat on the table"
        case .flat: "Stand the page back up"
        }
    }

    private var separator: some View {
        Rectangle()
            .fill(.quaternary)
            .frame(width: 1, height: 14)
    }

    private func modeWord(_ word: String, chosen: Bool, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(word)
                .font(.callout.weight(chosen ? .semibold : .regular))
                .foregroundStyle(chosen ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                // Never squeezed to "F…" (16 Nov 2026): the word whole, to pinch.
                .fixedSize()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func font(for paragraph: LiquidDoc.Paragraph) -> Font {
        AppFonts.body(max((paragraphBaseSize(paragraph) + fontDelta) * typeScale, 6),
                      weight: paragraph.effectiveHeading == nil ? .regular : .bold)
    }

    private func paragraphBaseSize(_ paragraph: LiquidDoc.Paragraph) -> CGFloat {
        switch paragraph.effectiveHeading {
        case 0: 34   // a Part (11 Dec 2026)
        case 1: 28
        case 2: 23
        case 3: 19
        default: 17
        }
    }


    /// Clears any highlight or judgment the selection touches — quotes
    /// and selection are compared as ranges over the rendered words,
    /// the same text they were captured from.
    private func removeHighlights(doc: LiquidDoc, paragraph: LiquidDoc.Paragraph,
                                  selected: String) {
        let plain = String(inline(paragraph, doc: doc).characters)
        let selectedRange = plain.range(of: selected)
        model.removeAnnotations(inParagraph: paragraph.id, at: docID) { quote in
            if let selectedRange, let quoteRange = plain.range(of: quote) {
                return selectedRange.overlaps(quoteRange)
            }
            return quote.contains(selected) || selected.contains(quote)
        }
    }

    /// Paints the reader's annotations over the paragraph's words — the
    /// kind's colour behind the exact quote. The phone's sibling.
    private func painted(_ attributed: AttributedString,
                         paragraphID: String) -> AttributedString {
        _ = model.annotationsStamp   // repaint when the sidecar changes
        let annotations = model.annotations(forAddress: docID)
        guard !annotations.isEmpty else { return attributed }
        var out = attributed
        let plain = String(out.characters)
        for annotation in annotations {
            var fragment: String?
            var quote: String?
            for selector in annotation.target.selectors {
                switch selector {
                case .fragment(let value, _): fragment = fragment ?? value
                case .quote(let exact, _, _): quote = quote ?? exact
                default: break
                }
            }
            guard let quote else { continue }
            if let fragment, fragment != paragraphID { continue }
            guard let range = plain.range(of: quote),
                  let attrRange = Range(range, in: out) else { continue }
            let kind = ReaderAnnotationKind.kind(of: annotation) ?? .highlight
            out[attrRange].backgroundColor =
                VisionAnnotationInk.color(of: kind).opacity(0.35)
        }
        return out
    }

    /// The Mac's citation clipboard, headset-sized: the private JSON for
    /// Author and Origami Text, the quoted words for everyone else.
    /// Cross-app contract: the type string matches CitationClipboard.
    private func copySelectionCitation(_ doc: LiquidDoc,
                                       paragraph: LiquidDoc.Paragraph,
                                       selected: String) {
        UIPasteboard.general.items = [citationItem(doc, paragraph: paragraph, selected: selected)]
    }

    /// Copy Link to Paragraph (3 Dec 2026), as on the Mac: the open link
    /// as an HTML anchor, a URL and plain text —
    /// `origamitext://open/<book>#<paragraph>`.
    /// Show on Globe for some selected words (6 Dec 2026, Frode): when they
    /// name a place standing on a globe or map in the room — this reading's
    /// Places first — the menu's title for it and the choosing of it.
    private func placeOnGlobe(_ selected: String) -> (title: String, show: () -> Void)? {
        guard let match = DataCubes.shared.geographicMatch(for: selected, docID: docID) else { return nil }
        return (match.isMap ? "Show on Map" : "Show on Globe", {
            DataCubes.shared.select(match.id, index: match.index)
        })
    }

    private func copyParagraphLink(_ doc: LiquidDoc, paragraphID: String) {
        guard let link = OrigamiCitation.openURL(edition: doc.id, address: paragraphID),
              let url = URL(string: link) else { return }
        let label = (doc.title.isEmpty ? link : "\(doc.title) \u{00B6}")
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
        UIPasteboard.general.items = [[
            "public.html": "<a href=\"\(link)\">\(label)</a>",
            "public.url": url,
            "public.utf8-plain-text": link,
        ]]
    }

    /// The pasteboard item Copy Citation writes — the private JSON, its
    /// open link, the words and their BibTeX. A selection dragged out of
    /// the reading carries the same (3 Dec 2026).
    private func citationItem(_ doc: LiquidDoc, paragraph: LiquidDoc.Paragraph,
                              selected: String) -> [String: Any] {
        let record = model.epubRecords.first { $0.id == docID }
        // The article the words stand in names its own authors — the
        // byline under the nearest heading above (3 Dec 2026, as the Mac).
        let authors = BoundVolume.articleAuthors(atParagraph: paragraph.id, in: doc.body ?? [])
        let payload = OrigamiReading.authorCitationPayload(
            for: paragraph, in: doc, quote: selected,
            sourceFile: record?.originalFilename, doi: record?.doi,
            author: authors?.joined(separator: " and "))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let year = doc.date?.yearText
            ?? String(calendar.component(.year, from: doc.created))
        let citation = OrigamiCitation(
            to: doc.id, fragment: paragraph.id, rel: "cites",
            quotedText: payload.content,
            author: authors?.joined(separator: ", ") ?? doc.displayAuthor, year: year,
            bibtex: payload.bibtex,
            documentTitle: doc.title,
            documentFilename: record?.originalFilename)
        // The words and their BibTeX, its vm-id the document's id and the
        // paragraph's (30 Nov 2026: Copy Citation pastes the place too,
        // wherever it is pasted); Author reads the citation type.
        var item: [String: Any] = ["public.utf8-plain-text": payload.content + "\n\n" + payload.bibtex]
        if let data = try? JSONEncoder().encode(citation) {
            item["info.futuretextlab.origami-citation"] = data
        }
        if let url = URL(string: citation.url) { item["public.url"] = url }
        return item
    }

    /// The reading's view as it stands — for a link that opens it so.
    private var currentViewSpec: VisionModel.ReadingViewSpec {
        let layout: VisionModel.ReadingViewSpec.Layout = switch modeRaw {
        case Mode.outline.rawValue: .outline
        case Mode.scroll.rawValue: .scroll
        default:
            switch spreadPages {
            case 2: .twoPages
            case 3: .threePages
            default: .all
            }
        }
        return .init(layout: layout,
                     expand: model.expandedReadings.contains(docID) || model.referencedReadings.contains(docID),
                     focus: model.readingDeskDocID == docID)
    }

    /// Copy with View (30 Nov 2026, Frode, after NLS's viewspecs): the
    /// words, where they come from, and a link that opens them at their
    /// paragraph in the view the reading stands in now — Scroll, 2 or 3
    /// pages, All or Outline, Expand and Focus.
    private func copyWithView(_ doc: LiquidDoc, paragraphID: String, selected: String) {
        let view = currentViewSpec
        guard let link = VisionModel.viewLink(address: doc.id, paragraphID: paragraphID, view: view) else {
            UIPasteboard.general.string = selected
            return
        }
        let year = doc.date.map { " (\($0.yearText))" } ?? ""
        let text = "\u{201C}\(selected)\u{201D}\n\(doc.title) \u{2014} \(doc.displayAuthor)\(year)\n\(link.absoluteString)"
        UIPasteboard.general.items = [["public.utf8-plain-text": text, "public.url": link]]
    }
}

/// A tapped citation's card, overlaid on the reading: all the record
/// the document carries — with Acquire at the bottom centre when the
/// library lacks the work, listing it in the Mac's Time view.
// MARK: - References

/// One cited work, as the References page reads it.
struct VisionReferenceEntry: Identifiable, Hashable {
    let id: String
    let title: String
    let authors: String
    /// The first author's family name, folded — the Author listing's order.
    let familyKey: String
    let year: Int?
    let venue: String
    let reference: LiquidDoc.Reference
}

/// The standing of a cited work — ReferenceStatus, shared with the Mac:
/// Retraction Watch held locally, Crossref notices, open access and
/// citation counts asked live and cached.
@MainActor
enum VisionReferenceStanding {
    static func entries(in doc: LiquidDoc) -> [VisionReferenceEntry] {
        var seen = Set<String>()
        return doc.references.compactMap { reference in
            let record = BibTeXRecord.records(in: reference.bibtex).first
            var title = record?.title ?? ""
            if title.isEmpty { title = reference.citedAs ?? "Untitled" }
            let dedupe = ReferenceStatus.normalizedTitle(title)
            guard seen.insert(dedupe.isEmpty ? reference.id : dedupe).inserted else { return nil }
            let fields = record?.fields ?? [:]
            let firstAuthor = BibTeXParser.displayText(
                (fields["author"] ?? fields["editor"] ?? "").components(separatedBy: " and ").first ?? "")
            let family: String = {
                let name = firstAuthor.trimmingCharacters(in: .whitespaces)
                if let comma = name.firstIndex(of: ",") { return String(name[..<comma]) }
                return name.split(separator: " ").last.map(String.init) ?? name
            }()
            let venue = [fields["journal"], fields["journaltitle"], fields["booktitle"], fields["publisher"]]
                .compactMap { $0 }.first.map(BibTeXParser.displayText) ?? ""
            return VisionReferenceEntry(
                id: reference.id, title: title,
                authors: record?.displayAuthors ?? "",
                familyKey: family.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil),
                year: Int((record?.year ?? "").filter(\.isNumber).prefix(4)),
                venue: venue, reference: reference)
        }
    }

    /// How often the paper's text cites each reference.
    static func citationCounts(in doc: LiquidDoc) -> [String: Int] {
        guard let regex = try? NSRegularExpression(pattern: #"\[cites?:([^\]]+)\]"#) else { return [:] }
        var counts: [String: Int] = [:]
        for paragraph in doc.body ?? [] where paragraph.text.contains("[cite") {
            let text = paragraph.text as NSString
            for match in regex.matches(in: paragraph.text, range: NSRange(location: 0, length: text.length)) {
                for raw in text.substring(with: match.range(at: 1)).split(separator: ",") {
                    counts[raw.trimmingCharacters(in: .whitespaces), default: 0] += 1
                }
            }
        }
        return counts
    }

    static func doi(of reference: LiquidDoc.Reference) -> String? {
        ReferenceStatus.cleanDOI(BibTeXParser.first(reference.bibtex)?.fields["doi"])
    }

    /// The marks under a work, less any the reader removed on the Mac.
    static func marks(for reference: LiquidDoc.Reference, in doc: LiquidDoc,
                      inLibrary: Bool, counts: [String: Int]? = nil) -> [ReferenceStatus.Mark] {
        let record = BibTeXRecord.records(in: reference.bibtex).first
        let title = record?.title ?? reference.citedAs ?? ""
        let doi = doi(of: reference)
        let all = ReferenceStatus.marks(for: ReferenceStatus.MarkInput(
            doi: doi, title: title,
            year: Int((record?.year ?? "").filter(\.isNumber).prefix(4)),
            inLibrary: inLibrary,
            entryType: record?.entryType ?? "",
            fields: record?.fields ?? [:],
            smallList: doc.references.count < 15,
            citedInText: (counts ?? citationCounts(in: doc))[reference.id] ?? 0))
        return ReferenceStatus.visible(all, for: ReferenceStatus.workKeys(doi: doi, title: title))
    }
}

/// A keyword under an entry: the trust words as pills, the rest as quiet
/// text, each in its tone.
struct VisionMarkPill: View {
    let mark: ReferenceStatus.Mark

    var body: some View {
        let color: Color = switch mark.tone {
        case .alarm: XRColourRoles.alarm.color
        case .caution: XRColourRoles.caution.color
        case .info: XRColourRoles.info.color
        case .good: XRColourRoles.good.color
        case .positive: .accentColor
        case .quiet: .secondary
        }
        Text(mark.text)
            .font(.caption.weight(mark.pill ? .semibold : .regular))
            .foregroundStyle(color)
            .padding(.horizontal, mark.pill ? 7 : 0)
            .padding(.vertical, mark.pill ? 2 : 0)
            .overlay {
                if mark.pill { Capsule().strokeBorder(color.opacity(0.7), lineWidth: 1) }
            }
            .help(mark.detail)
    }
}

/// What is known of a cited work, as the Mac gathered it into the shared
/// record: its standing (each keyword with what it means), its abstract
/// or one-line summary, how later papers cite it, its topics, and where
/// it can be read free. Shown on every card a cited work opens on the
/// headset — owned or not, the reader knows what they are looking at.
struct VisionCitedWorkFacts: View {
    let doi: String?
    let title: String
    let year: Int?
    /// The reference's own abstract, which wins when it has one.
    var ownAbstract: String? = nil

    var body: some View {
        let work = ReferenceStatus.sharedWork(doi: doi, title: title)
        let live = ReferenceStatus.cachedLive(doi: doi) ?? work?.live
        let marks = ReferenceStatus.marks(for: .init(doi: doi, title: title, year: year))
        let abstract = (ownAbstract?.isEmpty == false ? ownAbstract : nil) ?? work?.abstract
        VStack(alignment: .leading, spacing: 10) {
            if !marks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(marks, id: \.self) { mark in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            VisionMarkPill(mark: mark)
                            if !mark.meaning.isEmpty {
                                Text(mark.meaning)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if let summary = work?.summary, !summary.isEmpty {
                Text(summary)
                    .font(.callout.weight(.medium))
            }
            if let abstract {
                Text(abstract)
                    .font(.callout)
                if let source = ownAbstract?.isEmpty == false ? nil : work?.abstractSource {
                    Text("Abstract via \(source)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            } else {
                Text(work == nil
                     ? "Not yet checked — Check Library Now on your Mac (Settings ▸ References) gathers what is known."
                     : "No abstract on record.")
                    .font(.callout)
                    .italic()
                    .foregroundStyle(.secondary)
            }
            if let topics = live?.topics, !topics.isEmpty {
                Text("Topics: " + topics.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let byYear = live?.citationsByYear, let latest = byYear.first, latest.count > 0 {
                Text("Cited \(latest.count.formatted())× in \(String(latest.year))"
                     + (byYear.count > 1 ? ", \(byYear[1].count.formatted())× in \(String(byYear[1].year))" : ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let free = live?.openAccessURL, live?.isOpenAccess == true {
                Text("Free to read: \(free)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if let checked = work?.checked {
                Text("Checked on your Mac, \(checked.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

/// The References page: the open paper's cited works listed as cited,
/// by title, author or date, or laid out on the Time Map (years left to
/// right) and the Concept Map (cards the hand arranges, kept per paper).
/// A card opens the citation card.
struct VisionReferencesView: View {
    @Environment(VisionModel.self) private var model
    let doc: LiquidDoc
    let docID: String
    let onCard: (String) -> Void

    enum Listing: String, CaseIterable, Identifiable {
        case asCited, title, author, date, timeMap, conceptMap
        var id: String { rawValue }
        var label: String {
            switch self {
            case .asCited: "As Cited"
            case .title: "Title"
            case .author: "Author"
            case .date: "Date"
            case .timeMap: "Time Map"
            case .conceptMap: "Concept Map"
            }
        }
    }

    enum TimeOrder: String, CaseIterable, Identifiable {
        case title, author, citedInPaper, trust
        var id: String { rawValue }
        var label: String {
            switch self {
            case .title: "Title"
            case .author: "First Author"
            case .citedInPaper: "Cited Most in This Paper"
            case .trust: "Trust (warnings first)"
            }
        }
    }

    /// As Cited's rows: the paper's headings, and each work under the
    /// section that cites it — its occurrence counted across sections.
    enum AsCitedItem: Hashable {
        case heading(text: String, level: Int, id: String)
        case work(entryID: String, sectionID: String, occurrence: Int, total: Int)
    }

    @AppStorage("visionReferencesListing") private var listingRaw = Listing.asCited.rawValue
    @AppStorage("visionReferencesTimeOrder") private var timeOrderRaw = TimeOrder.title.rawValue
    @State private var entries: [VisionReferenceEntry] = []
    @State private var counts: [String: Int] = [:]
    @State private var marks: [String: [ReferenceStatus.Mark]] = [:]
    @State private var asCited: [AsCitedItem] = []
    @State private var openOccurrence: String?
    @State private var positions: [String: CGPoint] = [:]
    @State private var dragStart: [String: CGPoint] = [:]

    private var listing: Listing { Listing(rawValue: listingRaw) ?? .asCited }
    private var timeOrder: TimeOrder { TimeOrder(rawValue: timeOrderRaw) ?? .title }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Picker("Listing", selection: $listingRaw) {
                    ForEach(Listing.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 620)
                if listing == .timeMap {
                    Picker("View", selection: $timeOrderRaw) {
                        ForEach(TimeOrder.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                Spacer()
            }
            if entries.isEmpty {
                ContentUnavailableView("No References", systemImage: "quote.opening",
                                       description: Text("This paper carries no reference list."))
            } else {
                switch listing {
                case .asCited: asCitedList
                case .title, .author, .date: sortedList
                case .timeMap: timeMap
                case .conceptMap: conceptMap
                }
            }
        }
        .padding(24)
        .task(id: docID) { await load() }
    }

    // MARK: Listings

    private var asCitedList: some View {
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let headings = Dictionary(asCited.compactMap { item -> (String, String)? in
            if case .heading(let text, _, let id) = item { return (id, text) }
            return nil
        }, uniquingKeysWith: { a, _ in a })
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(asCited.enumerated()), id: \.offset) { _, item in
                    switch item {
                    case .heading(let text, let level, _):
                        Text(text)
                            .font(AppFonts.heading(level <= 1 ? 22 : 18))
                            .padding(.top, 10)
                    case .work(let id, let section, let occurrence, let total):
                        if let entry = byID[id] {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    if total > 1 {
                                        // 1st, 2nd…: tap to see where the
                                        // other mentions are.
                                        let key = "\(id)|\(section)"
                                        Button(Self.ordinal(occurrence)) {
                                            openOccurrence = openOccurrence == key ? nil : key
                                        }
                                        .font(.callout.bold())
                                        .buttonStyle(.plain)
                                    }
                                    row(entry)
                                }
                                if openOccurrence == "\(id)|\(section)" {
                                    let others = asCited.compactMap { other -> String? in
                                        guard case .work(let otherID, let otherSection, _, _) = other,
                                              otherID == id, otherSection != section else { return nil }
                                        return headings[otherSection] ?? "Opening"
                                    }
                                    Text("Also cited in: " + others.joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 36)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var sortedList: some View {
        let sorted: [VisionReferenceEntry] = switch listing {
        case .author: entries.sorted { ($0.familyKey, $0.title) < ($1.familyKey, $1.title) }
        case .date: entries.sorted { ($0.year ?? Int.max, $0.title) < ($1.year ?? Int.max, $1.title) }
        default: entries.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(sorted.enumerated()), id: \.element.id) { index, entry in
                    let group = groupLabel(entry)
                    if index == 0 || groupLabel(sorted[index - 1]) != group {
                        Text(group)
                            .font(AppFonts.heading(20))
                            .padding(.top, 8)
                    }
                    row(entry)
                }
            }
        }
    }

    private func groupLabel(_ entry: VisionReferenceEntry) -> String {
        switch listing {
        case .author: String(entry.familyKey.prefix(1)).uppercased()
        case .date: entry.year.map(String.init) ?? "Undated"
        default: String(entry.title.drop { !$0.isLetter && !$0.isNumber }.prefix(1)).uppercased()
        }
    }

    private func row(_ entry: VisionReferenceEntry) -> some View {
        Button {
            onCard(entry.id)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                    .font(AppFonts.body(17))
                    .multilineTextAlignment(.leading)
                Text([entry.authors, entry.year.map(String.init) ?? "", entry.venue]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                pills(entry)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .hoverEffect()
    }

    @ViewBuilder private func pills(_ entry: VisionReferenceEntry) -> some View {
        if let shown = marks[entry.id], !shown.isEmpty {
            HStack(spacing: 8) {
                ForEach(shown, id: \.self) { VisionMarkPill(mark: $0) }
            }
        }
    }

    // MARK: Time Map

    private var timeMap: some View {
        let years = Array(Set(entries.map { $0.year ?? 0 })).sorted()
        return ScrollView([.horizontal, .vertical]) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(years, id: \.self) { year in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(year == 0 ? "Undated" : String(year))
                            .font(AppFonts.heading(20))
                        ForEach(ordered(entries.filter { ($0.year ?? 0) == year })) { entry in
                            mapCard(entry)
                        }
                    }
                    .frame(width: 210, alignment: .topLeading)
                }
            }
            .padding(.bottom, 20)
        }
    }

    private func ordered(_ column: [VisionReferenceEntry]) -> [VisionReferenceEntry] {
        switch timeOrder {
        case .title:
            return column.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .author:
            return column.sorted { $0.familyKey < $1.familyKey }
        case .citedInPaper:
            return column.sorted { (counts[$0.id] ?? 0) > (counts[$1.id] ?? 0) }
        case .trust:
            func weight(_ entry: VisionReferenceEntry) -> Int {
                (marks[entry.id] ?? []).contains { $0.tone == .alarm } ? 0
                    : (marks[entry.id] ?? []).contains { $0.tone == .caution } ? 1 : 2
            }
            return column.sorted { weight($0) < weight($1) }
        }
    }

    private func mapCard(_ entry: VisionReferenceEntry) -> some View {
        Button {
            onCard(entry.id)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Text(entry.authors)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let first = marks[entry.id]?.first(where: \.pill) {
                    VisionMarkPill(mark: first)
                }
            }
            .padding(10)
            .frame(width: 200, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .hoverEffect()
    }

    // MARK: Concept Map

    /// Cards the hand arranges freely; where they are put is kept per
    /// paper on this headset.
    private var conceptMap: some View {
        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(width: 1400, height: 1000)
                ForEach(entries) { entry in
                    let place = positions[entry.id] ?? defaultPlace(for: entry)
                    mapCard(entry)
                        .position(place)
                        .gesture(DragGesture()
                            .onChanged { value in
                                let start = dragStart[entry.id] ?? place
                                dragStart[entry.id] = start
                                positions[entry.id] = CGPoint(x: start.x + value.translation.width,
                                                              y: start.y + value.translation.height)
                            }
                            .onEnded { _ in
                                dragStart[entry.id] = nil
                                savePositions()
                            })
                }
            }
        }
    }

    private func defaultPlace(for entry: VisionReferenceEntry) -> CGPoint {
        let index = entries.firstIndex(of: entry) ?? 0
        return CGPoint(x: 130 + CGFloat(index % 5) * 230, y: 80 + CGFloat(index / 5) * 130)
    }

    private var positionsKey: String { "visionConceptMap-" + docID }

    private func savePositions() {
        let flat = positions.mapValues { [Double($0.x), Double($0.y)] }
        UserDefaults.standard.set(flat, forKey: positionsKey)
    }

    // MARK: Loading

    private func load() async {
        entries = VisionReferenceStanding.entries(in: doc)
        counts = VisionReferenceStanding.citationCounts(in: doc)
        asCited = Self.asCited(in: doc, entries: entries)
        if let stored = UserDefaults.standard.dictionary(forKey: positionsKey) as? [String: [Double]] {
            positions = stored.compactMapValues { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil }
        }
        refreshMarks()
        // The standing comes from the Mac: it checks every cited work and
        // writes origami-cited-works.json to the community folder; the
        // headset reads that, and asks no service itself.
        await ReferenceStatus.adoptShared(from: model.index.folderURL)
        refreshMarks()
    }

    private func refreshMarks() {
        var out: [String: [ReferenceStatus.Mark]] = [:]
        for entry in entries {
            out[entry.id] = VisionReferenceStanding.marks(for: entry.reference, in: doc,
                                                          inLibrary: false, counts: counts)
        }
        marks = out
    }

    static func asCited(in doc: LiquidDoc, entries: [VisionReferenceEntry]) -> [AsCitedItem] {
        guard let regex = try? NSRegularExpression(pattern: #"\[cite:([^\]]+)\]"#) else { return [] }
        let known = Set(entries.map(\.id))
        var items: [AsCitedItem] = []
        var cited = Set<String>()
        var sectionID = "start"
        var seenInSection = Set<String>()
        for paragraph in doc.body ?? [] {
            if let level = paragraph.heading {
                items.append(.heading(text: paragraph.text, level: level, id: paragraph.id))
                sectionID = paragraph.id
                seenInSection = []
                continue
            }
            guard paragraph.text.contains("[cite:") else { continue }
            let text = paragraph.text as NSString
            for match in regex.matches(in: paragraph.text, range: NSRange(location: 0, length: text.length)) {
                for raw in text.substring(with: match.range(at: 1)).split(separator: ",") {
                    let key = raw.trimmingCharacters(in: .whitespaces)
                    guard known.contains(key), seenInSection.insert(key).inserted else { continue }
                    items.append(.work(entryID: key, sectionID: sectionID, occurrence: 0, total: 0))
                    cited.insert(key)
                }
            }
        }
        let uncited = entries.filter { !cited.contains($0.id) }
        if !uncited.isEmpty {
            items.append(.heading(text: "Not Cited in the Text", level: 1, id: "uncited"))
            for entry in uncited {
                items.append(.work(entryID: entry.id, sectionID: "uncited", occurrence: 0, total: 0))
            }
        }
        var totals: [String: Int] = [:]
        for item in items {
            if case .work(let id, _, _, _) = item { totals[id, default: 0] += 1 }
        }
        var seen: [String: Int] = [:]
        return items.map { item in
            guard case .work(let id, let section, _, _) = item else { return item }
            seen[id, default: 0] += 1
            return .work(entryID: id, sectionID: section,
                         occurrence: seen[id] ?? 1, total: totals[id] ?? 1)
        }
    }

    static func ordinal(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
    }
}

private struct VisionCitationSheet: View {
    @Environment(VisionModel.self) private var model
    let doc: LiquidDoc
    let key: String
    let onClose: () -> Void
    @State private var notInLibrary = false

    var body: some View {
        // An internal citation's key is the cited document's address —
        // the link to it carries its own BibTeX, as on the Mac.
        let reference = doc.references.first { $0.id == key }
            ?? doc.links.first { $0.to == key }?.bibtex
                .map { LiquidDoc.Reference(id: key, bibtex: $0) }
        let fields = reference.flatMap { BibTeXParser.first($0.bibtex)?.fields } ?? [:]
        let title = fields["title"] ?? reference?.citedAs ?? key
        let author = fields["author"] ?? ""
        let year = fields["year"].flatMap { Int($0.prefix(4)) }
        // The DOI is the doi field alone: an Origami citation's url is its
        // open link, shown as "doi: origamitext://…" and handed to Acquire
        // as a DOI before (3 Dec 2026).
        let doi = fields["doi"]
        let original = OrigamiCitation.openTarget(ofCitation: key, in: doc)
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.headline)
                    .lineLimit(3)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonBorderShape(.circle)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text([author, year.map(String.init), fields["journal"]]
                        .compactMap { $0 }
                        .filter { !$0.isEmpty }
                        .joined(separator: ", "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    // Everything the Mac gathered of the work: its standing,
                    // abstract, how it is cited, its topics.
                    VisionCitedWorkFacts(doi: fields["doi"], title: title, year: year,
                                         ownAbstract: fields["abstract"])
                    if let doi, !doi.isEmpty {
                        Text("doi: \(doi)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    }
                    if let quote = original?.quote, !quote.isEmpty {
                        Text("\u{201C}\(quote)\u{201D}")
                            .font(.callout)
                            .italic()
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            // The cited original, at its paragraph, when the library
            // has it — the Mac's card's Open Original (3 Dec 2026).
            if let original {
                VStack(spacing: 4) {
                    Button("Open Original") {
                        if model.openCitedLibraryBook(key: key, in: doc) {
                            onClose()
                        } else {
                            notInLibrary = true
                        }
                    }
                    .buttonStyle(.bordered)
                    if notInLibrary {
                        Text("\(original.sourceFile ?? "That document") is not in your library yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 12)
            }
            Group {
                if model.acquisitionIDs.contains(key) {
                    Label("Listed to acquire", systemImage: "checkmark")
                        .foregroundStyle(.secondary)
                } else {
                    // The list lives in the community folder, so without
                    // one there is nowhere to write it — said, not silent.
                    VStack(spacing: 6) {
                        Button("Acquire") {
                            model.requestAcquisition(key: key, title: title,
                                                     author: author, year: year, doi: doi)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.index.folderURL == nil)
                        if model.index.folderURL == nil {
                            Text("Choose a community folder to list books to acquire.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .frame(width: 460, height: 400)
        // Paper, and paper alone: white, wholly opaque, black ink — the
        // record must read over the page behind it, never blend into
        // it. The light scheme carries the ink, so the byline's grey
        // and the DOI's fainter grey resolve against black.
        .foregroundStyle(.black)
        .environment(\.colorScheme, .light)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 12)
    }
}

/// An endnote, opened from its dagger — the note's own links live.
/// A reading's endnotes standing above its page in the room (16 Nov 2026,
/// Frode): a row of small glass cards, each the note's mark and its words.
/// Pinched, a note lights and its mark is found in the text; pinched again
/// it goes dark. A note brought up from its mark has a × to put it back.
struct VisionEndnoteStrip: View {
    @Environment(VisionModel.self) private var model
    let docID: String

    /// The strip's own points, which its cards are measured in.
    static let space = "origamiEndnoteStrip"

    var body: some View {
        let shelf = model.endnoteShelves[docID]
        let all = model.endnotes(of: docID)
        let shown = shelf.map { shelf in
            shelf.all ? all : shelf.ids.compactMap { id in all.first { $0.id == id } }
        } ?? []
        let doc = model.document(docID)
        let media = model.picturesShown.contains(docID) ? model.media(of: docID) : []
        VStack(spacing: 12) {
            if !media.isEmpty { mediaRow(media) }
            if shown.isEmpty {
                if media.isEmpty { Color.clear.frame(width: 1, height: 1) }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(shown, id: \.id) { note in
                                card(note, doc: doc, lit: shelf?.focus == note.id,
                                     spawned: shelf?.all != true)
                                    .id(note.id)
                                    // Where the card stands, for its line.
                                    .onGeometryChange(for: CGRect.self) { proxy in
                                        proxy.frame(in: .named(Self.space))
                                    } action: { frame in
                                        model.endnoteGeometry.cards[docID + "|" + note.id] = frame
                                    }
                            }
                        }
                        .padding(14)
                    }
                    .frame(maxWidth: 1600)
                    .fixedSize(horizontal: shown.count <= 4, vertical: true)
                    .onChange(of: shelf?.focus) {
                        if let focus = shelf?.focus { withAnimation { proxy.scrollTo(focus, anchor: .center) } }
                    }
                }
                // No glass behind the row (16 Nov 2026, Frode): each note is
                // its own frame.
            }
        }
        .coordinateSpace(name: Self.space)
        .onGeometryChange(for: CGSize.self) { proxy in proxy.size } action: { size in
            model.endnoteGeometry.strips[docID] = size
        }
    }

    @Environment(\.openWindow) private var openWindow

    /// The paper's media in a row above it (16 Nov 2026, Frode), each at a
    /// reading height: a picture in its own shape, opening in its window; a
    /// 3D object's poster, standing it in the room (or sending it back); a
    /// sound or a film, played in a window of its own.
    private func mediaRow(_ media: [VisionModel.ReadingMedia]) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(media) { piece in
                    switch piece {
                    case .picture(let asset):
                        if let image = visionFigureImage(for: asset) {
                            tile(badge: nil, help: asset.alt ?? "Open this picture") {
                                Image(uiImage: image).resizable().scaledToFit()
                            } act: {
                                openWindow(id: "figure", value: VisionFigureTarget(docID: docID, assetID: asset.id))
                            }
                        }
                    case .object(let figure, let paragraphID, let poster):
                        let standing = model.standingModels.contains(paragraphID)
                        tile(badge: "3D", help: standing ? "Send the object back into the paper" : "Stand the object in the room") {
                            if let poster, let image = visionFigureImage(for: poster) {
                                Image(uiImage: image).resizable().scaledToFit().grayscale(standing ? 1 : 0)
                            } else {
                                placeholder("cube", figure.alt.isEmpty ? "3D object" : figure.alt)
                            }
                        } act: {
                            if standing {
                                model.modelReturn = paragraphID
                            } else {
                                // One whole pull, let go a reach out: the object
                                // comes through its picture and stands.
                                model.modelPull = VisionModel.ModelPull(docID: docID, paragraphID: paragraphID,
                                                                        travel: CGSize(width: 260, height: 0),
                                                                        released: true)
                            }
                        }
                    case .sound(let url, let label):
                        tile(badge: nil, help: "Play this sound") {
                            placeholder("waveform", label.isEmpty ? "Sound" : label)
                        } act: { openWindow(id: "media", value: url) }
                    case .film(let url, let label):
                        tile(badge: nil, help: "Play this film") {
                            placeholder("play.rectangle", label.isEmpty ? "Film" : label)
                        } act: { openWindow(id: "media", value: url) }
                    case .dataset(let figure, let paragraphID):
                        // A dataset, its cube in the room (4 Dec 2026).
                        tile(badge: figure.rows.map { "\($0.formatted()) rows" }, help: "Open as a data cube") {
                            placeholder("cube.transparent", figure.title.isEmpty ? "Dataset" : figure.title)
                        } act: { model.datasetRequest = .init(docID: docID, paragraphID: paragraphID) }
                    }
                }
            }
            .padding(14)
        }
        // As wide as its media (16 Nov 2026, Frode: not held to 1600), up
        // to a single texture's comfortable width; past that it scrolls.
        .frame(width: min(Self.rowWidth(of: media), 7000))
        .fixedSize(horizontal: false, vertical: true)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 22))
    }

    /// The media row's own width: each tile 180 pt high at its own shape
    /// (200 for the drawn tiles), 12 between, 14 either side.
    private static func rowWidth(of media: [VisionModel.ReadingMedia]) -> CGFloat {
        let tiles = media.map { piece -> CGFloat in
            switch piece {
            case .picture(let asset):
                guard let image = visionFigureImage(for: asset), image.size.height > 0 else { return 200 }
                return 180 * image.size.width / image.size.height
            case .object(_, _, let poster):
                guard let poster, let image = visionFigureImage(for: poster), image.size.height > 0 else { return 200 }
                return 180 * image.size.width / image.size.height
            case .sound, .film, .dataset:
                return 200
            }
        }
        return tiles.reduce(0, +) + CGFloat(max(tiles.count - 1, 0)) * 12 + 28
    }

    /// One piece of media, 180 pt high, a badge at its corner.
    private func tile<Face: View>(badge: String?, help: String, @ViewBuilder face: () -> Face,
                                  act: @escaping () -> Void) -> some View {
        Button(action: act) {
            face()
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .topLeading) {
                    if let badge {
                        Text(badge)
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .glassBackgroundEffect(in: Capsule())
                            .padding(8)
                    }
                }
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8))
                .hoverEffect(.highlight)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func placeholder(_ symbol: String, _ label: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 44))
            Text(label).font(.callout).lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(width: 200, height: 180)
        .background(Color.white.opacity(0.06))
    }

    private func card(_ note: LiquidDoc.Paragraph, doc: LiquidDoc?, lit: Bool, spawned: Bool) -> some View {
        // A spoken note's words without its recording's link; the
        // recording a Play button on the card (26 Nov 2026).
        let plain = OrigamiReading.withoutRecording(note.text)
        let recordingPath = OrigamiReading.recordingPath(in: note.text)
        let words = doc.map { OrigamiReading.inlineAttributed(plain, in: $0, citations: .authorDate,
                                                            appearance: .dark) }
            ?? AttributedString(plain)
        return Button {
            model.focusEndnote(note.id, in: docID)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Text(OrigamiReading.noteMark(for: note.id))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(lit ? Color.white : Color.accentColor)
                Text(words)
                    .font(AppFonts.body(14))
                    .lineLimit(6)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(width: 300, alignment: .leading)
            // One frame: its own glass, tinted while lit, and its edge.
            .background(RoundedRectangle(cornerRadius: 14).fill(lit ? Color.accentColor.opacity(0.45) : Color.clear))
            .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .strokeBorder(lit ? Color.white.opacity(0.8) : Color.white.opacity(0.25), lineWidth: lit ? 1.6 : 0.8))
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 14))
            .hoverEffect(.highlight)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) {
            if let recordingPath {
                NoteRecordingButton(url: model.mediaURL(recordingPath, docID: docID))
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
                    .controlSize(.mini)
                    .padding(4)
            }
        }
        .overlay(alignment: .topTrailing) {
            if spawned {
                Button {
                    model.dismissEndnote(note.id, in: docID)
                } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                }
                .buttonBorderShape(.circle)
                .controlSize(.mini)
                .padding(4)
            }
        }
    }
}

/// A reading's concepts under its page in the room (16 Nov 2026, Frode): a
/// row of cards, each a concept the paper relies on and what it means — the
/// room's defined concepts it names, or, with none, a model's reading,
/// marked AI. Pinched, a concept's every use lights in the words and the
/// reading turns to the first.
struct VisionConceptShelf: View {
    @Environment(VisionModel.self) private var model
    let docID: String

    var body: some View {
        let shelf = model.conceptShelves[docID]
        if shelf?.shown == true {
            let terms = model.shelfConcepts(of: docID)
            Group {
                if terms.isEmpty {
                    HStack(spacing: 10) {
                        if shelf?.working == true { ProgressView() }
                        Text(shelf?.working == true ? "Reading the paper for its concepts…"
                             : (shelf?.error ?? "No concepts found."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(18)
                } else {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(terms) { term in card(term, lit: shelf?.focus == term.term) }
                        }
                        .padding(14)
                    }
                    .frame(maxWidth: 1600)
                    .fixedSize(horizontal: terms.count <= 4, vertical: true)
                }
            }
            .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 22))
        } else {
            Color.clear.frame(width: 1, height: 1)
        }
    }

    private func card(_ term: VisionModel.LibraryTerm, lit: Bool) -> some View {
        let byModel = term.kind == "ai"
        let colour = byModel ? nil : model.conceptKindColour(term.term)
        return Button {
            model.focusConcept(term.term, in: docID)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(term.term)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(colour ?? .primary)
                    if byModel {
                        Text("AI").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
                if !term.definition.isEmpty {
                    Text(term.definition)
                        .font(AppFonts.body(13))
                        .foregroundStyle(.secondary)
                        .lineLimit(5)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(12)
            .frame(width: 260, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(lit ? Color.yellow.opacity(0.25) : Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .strokeBorder(lit ? Color.yellow.opacity(0.8) : Color.white.opacity(0.2), lineWidth: lit ? 1.6 : 0.8))
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 14))
            .hoverEffect(.highlight)
        }
        .buttonStyle(.plain)
    }
}

/// A YouTube video a document links to (16 Nov 2026, Frode): its id and
/// where to start, read from any of YouTube's link forms — watch?v=, the
/// youtu.be short link, /embed/, /shorts/, /live/, m. and music. hosts —
/// with t= or start= in seconds or as 1h2m3s. Vimeo's too (3 Dec 2026, as
/// Author's OnlineVideo): vimeo.com/ID, /ID/HASH, /channels/…/ID,
/// player.vimeo.com/video/ID?h=HASH — played in Vimeo's own web player.
struct YouTubeVideo: Codable, Hashable {
    enum Site: String, Codable { case youTube, vimeo }
    let id: String
    var start: Int?
    /// nil is YouTube — so a window restored from before Vimeo still decodes.
    var site: Site?
    /// Vimeo's key for an unlisted video.
    var hash: String?

    var isVimeo: Bool { site == .vimeo }
    /// The site's name, for the dialog and the window's switch.
    var siteName: String { isVimeo ? "Vimeo" : "YouTube" }

    /// The activity a video window answers to — a YouTube link dragged out
    /// of a reading carries it, so letting go in the room makes the window
    /// (3 Dec 2026). In Info.plist's NSUserActivityTypes.
    static let activityType = "com.liquid.reader.osx.youtube"

    static func activity(for url: URL) -> NSUserActivity {
        let activity = NSUserActivity(activityType: activityType)
        activity.title = YouTubeVideo(url: url)?.siteName ?? "Video"
        activity.userInfo = ["url": url.absoluteString]
        activity.targetContentIdentifier = url.absoluteString
        return activity
    }

    init?(url: URL) {
        guard let host = url.host?.lowercased() else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        var found: String?
        if host == "youtu.be" {
            found = parts.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtube-nocookie.com"
                    || host.hasSuffix(".youtube-nocookie.com") {
            if parts.first == "watch" {
                found = query.first { $0.name == "v" }?.value
            } else if let first = parts.first, ["embed", "shorts", "live", "v"].contains(first), parts.count > 1 {
                found = parts[1]
            }
        } else if host == "vimeo.com" || host.hasSuffix(".vimeo.com") {
            // The first all-digit part is the video; a part after it, or
            // h=, an unlisted video's key.
            guard let index = parts.firstIndex(where: { $0.count >= 6 && $0.allSatisfy(\.isNumber) })
            else { return nil }
            found = parts[index]
            site = .vimeo
            let after = parts.index(after: index)
            hash = query.first { $0.name == "h" }?.value
                ?? (after < parts.endIndex && parts[after].allSatisfy({ $0.isLetter || $0.isNumber })
                    ? parts[after] : nil)
        }
        guard let id = found, id.count >= 6,
              id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        self.id = id
        let time = query.first { $0.name == "t" || $0.name == "start" }?.value
            ?? url.fragment.flatMap { $0.hasPrefix("t=") ? String($0.dropFirst(2)) : nil }
        start = time.flatMap(Self.seconds)
    }

    /// "90", "90s", "1m30s", "1h2m3s" in seconds.
    static func seconds(_ text: String) -> Int? {
        if let plain = Int(text) { return plain }
        var total = 0, number = 0, any = false
        for character in text.lowercased() {
            if let digit = character.wholeNumberValue {
                number = number * 10 + digit
            } else {
                switch character {
                case "h": total += number * 3600
                case "m": total += number * 60
                case "s": total += number
                default: return nil
                }
                number = 0
                any = true
            }
        }
        return any ? total + number : nil
    }

    var watchURL: URL? {
        if isVimeo {
            return URL(string: "https://vimeo.com/\(id)" + (hash.map { "/\($0)" } ?? "")
                       + (start.map { "#t=\($0)s" } ?? ""))
        }
        return URL(string: "https://m.youtube.com/watch?v=\(id)" + (start.map { "&t=\($0)s" } ?? ""))
    }

    /// The page the embed player is loaded as coming from.
    var embedOrigin: URL? {
        URL(string: isVimeo ? "https://vimeo.com/" : "https://www.youtube-nocookie.com/")
    }

    /// The official embed player on a page of its own, so the player has
    /// an origin — YouTube refuses to play a bare embed with none.
    var embedPage: String {
        let source: String
        if isVimeo {
            source = "https://player.vimeo.com/video/\(id)?autoplay=1&playsinline=1"
                + (hash.map { "&h=\($0)" } ?? "") + (start.map { "#t=\($0)s" } ?? "")
        } else {
            source = "https://www.youtube-nocookie.com/embed/\(id)?autoplay=1&playsinline=1&rel=0"
                + (start.map { "&start=\($0)" } ?? "")
        }
        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;height:100%;background:#000}iframe{position:fixed;inset:0;width:100%;height:100%;border:0}</style>
        </head><body><iframe src="\(source)"
        allow="autoplay; encrypted-media; picture-in-picture; fullscreen; xr-spatial-tracking" allowfullscreen
        referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
        """
    }
}

/// A tapped YouTube link, waiting for Play Now or Open in Safari.
struct YouTubeChoice {
    let video: YouTubeVideo
    let link: URL
}

/// A YouTube link dragged out of a reading (3 Dec 2026, Frode): the video,
/// as something a window opens from where it is let go — and its link for
/// anywhere else.
@MainActor
/// A reading's paragraph text view, knowing the citation its selected
/// words make — so words dragged out carry it (3 Dec 2026).
final class CitingTextView: UITextView {
    var dragCitation: ((String) -> [String: Any])?
}

final class YouTubeTextDrag: NSObject, UITextDragDelegate {
    static let shared = YouTubeTextDrag()

    /// Words dragged out of a reading (3 Dec 2026): the text the drag
    /// already carries, joined by the Copy Citation item's citation JSON
    /// (Author reads it, as from the clipboard) and the paragraph's
    /// origamitext:// link.
    private func citing(_ textView: UITextView, _ dragRequest: UITextDragRequest) -> [UIDragItem] {
        let items = dragRequest.suggestedItems
        guard let make = (textView as? CitingTextView)?.dragCitation,
              let selected = textView.text(in: dragRequest.dragRange),
              !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return items }
        let item = make(selected)
        for drag in items {
            let provider = drag.itemProvider
            if let data = item["info.futuretextlab.origami-citation"] as? Data {
                provider.registerDataRepresentation(forTypeIdentifier: "info.futuretextlab.origami-citation",
                                                    visibility: .all) { completion in
                    completion(data, nil)
                    return nil
                }
            }
            if let url = item["public.url"] as? URL,
               !provider.hasItemConformingToTypeIdentifier("public.url") {
                provider.registerObject(url as NSURL, visibility: .all)
            }
        }
        return items
    }

    func textDraggableView(_ textDraggableView: UIView & UITextDraggable,
                           itemsForDrag dragRequest: UITextDragRequest) -> [UIDragItem] {
        guard let textView = textDraggableView as? UITextView else { return dragRequest.suggestedItems }
        let start = textView.offset(from: textView.beginningOfDocument, to: dragRequest.dragRange.start)
        let end = textView.offset(from: textView.beginningOfDocument, to: dragRequest.dragRange.end)
        let range = NSRange(location: start, length: max(end - start, 1))
        var found: URL?
        if NSMaxRange(range) <= textView.textStorage.length {
            textView.textStorage.enumerateAttribute(.link, in: range) { value, _, stop in
                let url = (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
                if let url, YouTubeVideo(url: url) != nil { found = url; stop.pointee = true }
            }
        }
        guard let url = found else { return citing(textView, dragRequest) }
        let provider = NSItemProvider(object: url as NSURL)
        provider.registerObject(YouTubeVideo.activity(for: url), visibility: .all)
        return [UIDragItem(itemProvider: provider)]
    }
}

/// A video playing in the page, where its picture stood (3 Dec 2026,
/// Frode): the site's embed player on a page of its own with the site's
/// origin, as the video window plays it.
struct VisionInlineVideo: View {
    let video: YouTubeVideo
    @State private var page = WebPage()
    /// Vimeo's own stream, when the token opens it (4 Dec 2026): Apple's
    /// player, a spatial video in stereo — the web player is flat.
    @State private var stream: URL?
    @State private var asked = false

    var body: some View {
        Group {
            if let stream {
                NativeVideoPlayer(url: stream, start: video.start)
            } else if video.isVimeo, !asked {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
            } else {
                WebView(page)
                    .webViewElementFullscreenBehavior(.enabled)
                    .webViewBackForwardNavigationGestures(.disabled)
                    .onAppear {
                        if let origin = video.embedOrigin { page.load(html: video.embedPage, baseURL: origin) }
                    }
            }
        }
        .task(id: video) {
            stream = await VimeoAccess.stream(for: video)
            asked = true
        }
    }
}

/// A YouTube video in a resizable window of its own (16 Nov 2026, Frode),
/// so a document's video plays without leaving Origami Text — for a
/// presentation above all. The embed player first; if YouTube will not
/// play that one embedded, YouTube's own page in the same window.
struct VisionYouTubeWindow: View {
    let video: YouTubeVideo
    @State private var page = WebPage()
    @State private var onYouTubePage = false

    /// Vimeo's own stream, when the token opens it (4 Dec 2026): stereo.
    @State private var stream: URL?
    /// Whether Vimeo has been asked yet: until then neither player plays,
    /// so the web player never sounds on under Apple's (4 Dec 2026).
    @State private var asked = false
    /// Why a Vimeo video plays flat, when it does.
    @State private var flatBecause: String?

    var body: some View {
        Group {
            if video.isVimeo, !asked {
                ProgressView("Asking Vimeo for the video\u{2026}")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
            } else if let stream, !onYouTubePage {
                // Apple's player in a window of its own: a spatial video in
                // stereo, as Author plays it.
                NativeVideoPlayer(url: stream, start: video.start)
            } else {
                WebView(page)
                    .webViewElementFullscreenBehavior(.enabled)
                    .webViewBackForwardNavigationGestures(.disabled)
                    .onAppear { load() }
            }
        }
            .task(id: video) {
                guard video.isVimeo else { asked = true; return }
                let hasToken = !VimeoAccess.token.isEmpty
                stream = await VimeoAccess.stream(for: video)
                if stream == nil {
                    flatBecause = hasToken
                        ? "Flat: Vimeo would not give this video's file to your token (it needs Private and Video Files access, and to be your own video)."
                        : "Flat: add your Vimeo access token in Settings \u{25B8} Videos to play it in 3D."
                }
                asked = true
            }
            .ignoresSafeArea()
            .ornament(attachmentAnchor: .scene(.bottom)) {
                VStack(spacing: 8) {
                    if let flatBecause {
                        Text(flatBecause)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 520)
                    }
                    HStack(spacing: 14) {
                        Button(onYouTubePage ? "Player Only" : "\(video.siteName) Page") {
                            onYouTubePage.toggle()
                            load()
                        }
                        if let url = video.watchURL {
                            Link(destination: url) { Label("Open in Safari", systemImage: "safari") }
                        }
                    }
                }
                .padding(12)
                .glassBackgroundEffect()
            }
    }

    private func load() {
        if onYouTubePage, let url = video.watchURL {
            page.load(URLRequest(url: url))
        } else if let origin = video.embedOrigin {
            page.load(html: video.embedPage, baseURL: origin)
        }
    }
}

/// A book's own sound or film, playing in a window of its own.
struct VisionMediaPlayer: View {
    let url: URL

    var body: some View {
        // Apple's own player (4 Dec 2026): a spatial video — a book's film,
        // or a video file at a web address such as a Dropbox link — shows
        // in stereo here, in a window of its own.
        NativeVideoPlayer(url: url)
    }
}

/// A video file at a plain web address (4 Dec 2026, Frode: a spatial video
/// kept in Dropbox, played in 3D by everyone, no Vimeo token): a link whose
/// path names a .mov, .mp4 or .m4v file, and a Dropbox share link to one —
/// made the file's own address (`raw=1`, its key kept) rather than Dropbox's
/// page for it.
enum DirectVideo {
    static let fileExtensions: Set<String> = ["mov", "mp4", "m4v"]

    static func url(from url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        guard fileExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        let host = url.host?.lowercased() ?? ""
        if host == "dropbox.com" || host.hasSuffix(".dropbox.com") {
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
            var items = (components.queryItems ?? []).filter { $0.name != "dl" && $0.name != "raw" }
            items.append(URLQueryItem(name: "raw", value: "1"))
            components.queryItems = items
            return components.url
        }
        return url
    }
}

private struct VisionEndnoteSheet: View {
    let text: AttributedString
    var recording: URL? = nil
    var hasRecording = false
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Note")
                    .font(.headline)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonBorderShape(.circle)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            ScrollView {
                Text(text)
                    .font(AppFonts.body(17))
                    .tint(.primary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if hasRecording {
                NoteRecordingButton(url: recording)
                    .padding(.bottom, 14)
            }
        }
        .frame(width: 420, height: 280)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 12)
    }
}

/// The annotation kinds' inks — the Mac's AnnotationKindStyle, headset-
/// sized: the same UserDefaults keys and default colours, so a kind
/// renamed or recoloured on the Mac reads the same here. Keep in step
/// (AnnotationsListView.swift holds the original; PhoneReadView's
/// PhoneAnnotationInk is the phone sibling).
enum VisionAnnotationInk {
    static func displayName(of kind: ReaderAnnotationKind) -> String {
        let names = UserDefaults.standard.dictionary(forKey: "annotationKindNames")
            as? [String: String]
        let custom = names?[kind.rawValue]?.trimmingCharacters(in: .whitespaces)
        return custom?.isEmpty == false ? custom! : kind.rawValue
    }

    /// The kind's default colour, from the XR colour table.
    static func defaultHex(of kind: ReaderAnnotationKind) -> String {
        XRColourRoles.annotationKinds[kind.rawValue]?.colour.hexString ?? "8A8A8A"
    }

    static func color(of kind: ReaderAnnotationKind) -> Color {
        let colors = UserDefaults.standard.dictionary(forKey: "annotationKindColors")
            as? [String: String]
        let hex = colors?[kind.rawValue] ?? defaultHex(of: kind)
        return Color(hexCode: hex) ?? .yellow
    }
}

/// One paragraph as a real text view: live selection with the reader's
/// verbs on it — Copy, Copy Citation, Highlight, Note — the phone's
/// PhoneSelectableParagraph, headset-sized; keep the two in step. Links
/// route to the reading's cards and wear the body's ink.
private struct VisionSelectableParagraph: UIViewRepresentable {
    let attributed: AttributedString
    let baseSize: CGFloat
    let baseBold: Bool
    /// A link was tapped; true means the reading handled it.
    let onLink: (URL) -> Bool
    let onCopyCitation: (String) -> Void
    /// Copy Link to Paragraph, from the selection's menu (3 Dec 2026).
    var onCopyLink: () -> Void = {}
    /// Show on Globe (6 Dec 2026, Frode): for the selected words, the
    /// item's title and its action when they name a place standing on a
    /// globe or map in the room; nil otherwise.
    var placeOnGlobe: ((String) -> (title: String, show: () -> Void)?)? = nil
    /// Add to Liquid Space (6 Dec 2026): the words, with a little either
    /// side, gathered as a passage.
    var onAddToLiquidSpace: (String, String?, String?) -> Void = { _, _, _ in }
    /// A selection dragged out: the Copy Citation item for its words,
    /// joined to the drag (3 Dec 2026).
    var dragCitation: ((String) -> [String: Any])? = nil
    /// Float: the selected words step out of the page and stand free
    /// in the room — a billboarded quote the hand can move anywhere.
    /// Carries the selection's context, so the annotation re-anchors.
    let onFloat: (String, String?, String?) -> Void
    /// The judgment, the exact words, and their neighbours for the anchor.
    let onHighlight: (ReaderAnnotationKind, String, String?, String?) -> Void
    let onNote: (String, String?, String?) -> Void
    /// The selection whose touching highlights should be cleared.
    let onRemoveHighlights: (String) -> Void
    /// A long press anywhere on the words — the floating verb bar's
    /// summons, recognized INSIDE the text view (whose own gestures
    /// swallow SwiftUI's long-press before it can fire).
    var onLongPress: () -> Void = {}
    /// The live selection — its words, neighbours, and where it ends in
    /// the text view's own space — or nil when it empties. The reading's
    /// selection dot stands there.
    var onSelection: ((text: String, prefix: String?, suffix: String?, point: CGPoint)?) -> Void = { _ in }
    /// Raised by the reading to clear any selection here (29 Nov 2026).
    var clearToken = 0
    /// Centred for a Part's title (11 Dec 2026), natural otherwise.
    var alignment: NSTextAlignment = .natural

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate,
                             UIGestureRecognizerDelegate {
        /// The last clear acted on.
        var clearedAt = 0
        @objc func longPressed(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began else { return }
            parent.onLongPress()
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        var parent: VisionSelectableParagraph
        init(_ parent: VisionSelectableParagraph) { self.parent = parent }

        func textView(_ textView: UITextView, shouldInteractWith url: URL,
                      in characterRange: NSRange,
                      interaction: UITextItemInteraction) -> Bool {
            !parent.onLink(url)
        }

        /// The selection and its neighbours (32 characters each side),
        /// the annotation's disambiguating context.
        private func pieces(of textView: UITextView, in range: NSRange)
            -> (selected: String, prefix: String?, suffix: String?)? {
            let full = textView.text ?? ""
            guard range.length > 0, let swiftRange = Range(range, in: full) else { return nil }
            let selected = String(full[swiftRange])
            guard !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            let prefix = String(full[..<swiftRange.lowerBound].suffix(32))
            let suffix = String(full[swiftRange.upperBound...].prefix(32))
            return (selected, prefix.isEmpty ? nil : prefix, suffix.isEmpty ? nil : suffix)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            let report = parent.onSelection
            guard let pieces = pieces(of: textView, in: textView.selectedRange),
                  let end = textView.selectedTextRange?.end else {
                Task { @MainActor in report(nil) }
                return
            }
            // The foot of the selection's last character: the dot stands
            // just below and right of it.
            let caret = textView.caretRect(for: end)
            let point = CGPoint(x: caret.maxX, y: caret.maxY)
            Task { @MainActor in
                report((pieces.selected, pieces.prefix, pieces.suffix, point))
            }
        }

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                      suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard let pieces = pieces(of: textView, in: range) else { return nil }
            let parent = parent
            let copy = UIAction(title: "Copy",
                                image: UIImage(systemName: "doc.on.doc")) { _ in
                UIPasteboard.general.string = pieces.selected
            }
            let cite = UIAction(title: "Copy Citation",
                                image: UIImage(systemName: "quote.opening")) { _ in
                parent.onCopyCitation(pieces.selected)
            }
            let link = UIAction(title: "Copy Link to Paragraph",
                                image: UIImage(systemName: "link")) { _ in
                parent.onCopyLink()
            }
            var kinds: [UIMenuElement] = ReaderAnnotationKind.allCases.map { kind in
                UIAction(title: VisionAnnotationInk.displayName(of: kind),
                         image: UIImage(systemName: kind.systemImage)) { _ in
                    parent.onHighlight(kind, pieces.selected, pieces.prefix, pieces.suffix)
                }
            }
            // The eraser closes the list: any highlight the selection
            // touches, gone — the Mac's Remove Annotations.
            kinds.append(UIAction(title: "Remove",
                                  image: UIImage(systemName: "eraser"),
                                  attributes: .destructive) { _ in
                parent.onRemoveHighlights(pieces.selected)
            })
            let highlight = UIMenu(title: "Highlight",
                                   image: UIImage(systemName: "highlighter"),
                                   children: kinds)
            let note = UIAction(title: "Note\u{2026}",
                                image: UIImage(systemName: "square.and.pencil")) { _ in
                parent.onNote(pieces.selected, pieces.prefix, pieces.suffix)
            }
            // Float: the words step off the page into the room.
            let float = UIAction(title: "Lift",
                                 image: UIImage(systemName: "balloon")) { _ in
                parent.onFloat(pieces.selected, pieces.prefix, pieces.suffix)
            }
            // Show on Globe, only when the words name a place standing on a
            // globe or map (6 Dec 2026).
            var place: [UIMenuElement] = []
            if let found = parent.placeOnGlobe?(pieces.selected) {
                place.append(UIAction(title: found.title,
                                      image: UIImage(systemName: "globe.europe.africa")) { _ in found.show() })
            }
            let gather = UIAction(title: "Add to Liquid Space",
                                  image: UIImage(systemName: "circle.hexagongrid")) { _ in
                parent.onAddToLiquidSpace(pieces.selected, pieces.prefix, pieces.suffix)
            }
            // Copy stands last — the reader's own verbs lead.
            return UIMenu(children: place + [gather, cite, highlight, note, float, link, copy])
        }
    }

    func makeUIView(context: Context) -> UITextView {
        let view = CitingTextView()
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = false
        view.delegate = context.coordinator
        // A YouTube link dragged out makes its video's window (3 Dec 2026).
        view.textDragDelegate = YouTubeTextDrag.shared
        // The verb bar's summons, riding beside the text view's own
        // selection gestures rather than losing to them.
        let longPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.longPressed(_:)))
        longPress.minimumPressDuration = 0.4
        longPress.delegate = context.coordinator
        view.addGestureRecognizer(longPress)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        (view as? CitingTextView)?.dragCitation = dragCitation
        view.linkTextAttributes = [.foregroundColor: UIColor.label]
        let converted = converted()
        // Replacing the text drops any live selection; only real
        // content changes are worth that.
        if view.attributedText?.isEqual(to: converted) != true {
            view.attributedText = converted
        }
        // The reading put its selection away (a pinch elsewhere): the
        // highlight goes with the sphere.
        if context.coordinator.clearedAt != clearToken {
            context.coordinator.clearedAt = clearToken
            if view.selectedRange.length > 0 {
                view.selectedRange = NSRange(location: view.selectedRange.location, length: 0)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView,
                      context: Context) -> CGSize? {
        // Measure at the proposed width; when none is proposed, at the
        // width the view actually has, so every pass agrees.
        let width = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            ?? (uiView.bounds.width > 0 ? uiView.bounds.width : 560)
        let size = uiView.sizeThatFits(
            CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(size.height))
    }

    /// The reading's own family at this size — AppFonts.body as UIKit
    /// sees it, the serif system face standing in for unknown names.
    private func baseUIFont() -> UIFont {
        if let named = UIFont(name: AppFonts.bodyFamily, size: baseSize) {
            return baseBold
                ? UIFont(descriptor: named.fontDescriptor.withSymbolicTraits(.traitBold)
                    ?? named.fontDescriptor, size: baseSize)
                : named
        }
        let plain = UIFont.systemFont(ofSize: baseSize,
                                      weight: baseBold ? .bold : .regular)
        return plain.fontDescriptor.withDesign(.serif)
            .map { UIFont(descriptor: $0, size: baseSize) } ?? plain
    }

    /// The AttributedString with its semantic runs resolved into UIKit
    /// attributes — presentation intents to bold/italic/monospace on the
    /// reading face, colours and links carried across. The Mac's
    /// SelectableParagraph.converted() is the original; keep in step.
    private func converted() -> NSAttributedString {
        let base = baseUIFont()
        let out = NSMutableAttributedString()
        for run in attributed.runs {
            let text = String(attributed.characters[run.range])
            var font = base
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.code) {
                    font = .monospacedSystemFont(ofSize: baseSize * 0.92, weight: .regular)
                }
                var traits: UIFontDescriptor.SymbolicTraits = []
                if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
                if intent.contains(.emphasized) { traits.insert(.traitItalic) }
                if !traits.isEmpty,
                   let descriptor = font.fontDescriptor.withSymbolicTraits(
                       font.fontDescriptor.symbolicTraits.union(traits)) {
                    font = UIFont(descriptor: descriptor, size: baseSize)
                }
            }
            let ink = run.foregroundColor.map(UIColor.init) ?? .label
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.alignment = alignment
            paragraphStyle.lineSpacing = 3
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: ink,
                .paragraphStyle: paragraphStyle,
            ]
            if let background = run.backgroundColor {
                attributes[.backgroundColor] = UIColor(background)
            }
            if let link = run.link {
                attributes[.link] = link
            }
            out.append(NSAttributedString(string: text, attributes: attributes))
        }
        return out
    }
}

/// Read aloud on the headset: the system voice reading paragraph after
/// paragraph, saying which one it is on so the page can follow.
@MainActor @Observable
final class VisionReadAloud: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var paragraphID: String?
    private(set) var isSpeaking = false
    private(set) var isPaused = false
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var queue: [(id: String, text: String)] = []

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func start(_ paragraphs: [(id: String, text: String)]) {
        stop()
        queue = paragraphs
        isSpeaking = !queue.isEmpty
        speakNext()
    }

    func togglePause() {
        if isPaused {
            synthesizer.continueSpeaking()
        } else {
            synthesizer.pauseSpeaking(at: .word)
        }
        isPaused.toggle()
    }

    func stop() {
        queue = []
        synthesizer.stopSpeaking(at: .immediate)
        paragraphID = nil
        isSpeaking = false
        isPaused = false
    }

    private func speakNext() {
        guard !queue.isEmpty else {
            paragraphID = nil
            isSpeaking = false
            return
        }
        let next = queue.removeFirst()
        paragraphID = next.id
        let utterance = AVSpeechUtterance(string: next.text)
        // The paragraph's own language when it can be told, else the
        // reader's.
        let language = NLLanguageRecognizer.dominantLanguage(for: next.text)?.rawValue
        utterance.voice = language.flatMap(AVSpeechSynthesisVoice.init(language:))
            ?? AVSpeechSynthesisVoice(language: Locale.current.identifier)
        utterance.postUtteranceDelay = 0.25
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if self.isSpeaking { self.speakNext() }
        }
    }
}

/// Where the selection dot stands: the paragraph, the words, and the
/// foot of the selection in the paragraph's own space.
struct VisionDotSelection: Equatable {
    let paragraphID: String
    let text: String
    let prefix: String?
    let suffix: String?
    let point: CGPoint
}

/// Loose matching of selected words to defined concepts (29 Nov 2026,
/// Frode: a selection made in the headset is rarely exact, so words that
/// are part of a concept's name, or a few words too many round it, still
/// name it). Words are compared folded, plurals and possessives off, the
/// small words left out; a word of five letters or more matches another
/// it begins ("hypertext" and "hypertextual").
nonisolated enum LooseConceptMatch {
    /// A name or selection as comparable words, and those that count.
    struct Words: Hashable {
        let all: [String]
        let content: [String]
        init(_ stems: [String]) {
            all = stems
            let kept = stems.filter { !LooseConceptMatch.small.contains($0) }
            content = kept.isEmpty ? stems : kept
        }
    }

    static let small: Set<String> = [
        "a", "an", "the", "of", "and", "or", "in", "on", "to", "for", "with", "by", "as", "at",
        "from", "into", "is", "are", "be", "it", "its", "this", "that", "these", "those", "which",
    ]

    /// A word without its plural ending.
    static func stem(_ word: String) -> String {
        if word.count > 4, word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }
        if word.count > 4, ["sses", "xes", "ches", "shes", "zes"].contains(where: word.hasSuffix) {
            return String(word.dropLast(2))
        }
        if word.count > 3, word.hasSuffix("s"),
           !word.hasSuffix("ss"), !word.hasSuffix("us"), !word.hasSuffix("is") {
            return String(word.dropLast())
        }
        return word
    }

    /// The text's words, folded and stemmed; a possessive's lone "s" gone.
    static func stems(_ text: String) -> [String] {
        ConceptTerm.words(in: text).map { stem($0.lowercased()) }.filter { $0 != "s" }
    }

    /// One key per concept however it is written or pluralised.
    static func key(_ name: String) -> String { stems(name).joined(separator: " ") }

    /// The selection's words, any word cut at either edge made whole from
    /// the text beside it ("ypertext syst" reads "hypertext system").
    static func wholeWords(_ text: String, prefix: String?, suffix: String?) -> [String] {
        func isWordCharacter(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        var whole = text
        if let first = text.first, isWordCharacter(first), let prefix {
            whole = String(prefix.reversed().prefix(while: isWordCharacter).reversed()) + whole
        }
        if let last = text.last, isWordCharacter(last), let suffix {
            whole += String(suffix.prefix(while: isWordCharacter))
        }
        return stems(whole)
    }

    static func same(_ a: String, _ b: String) -> Bool {
        a == b || (min(a.count, b.count) >= 5 && (a.hasPrefix(b) || b.hasPrefix(a)))
    }

    /// How well the selected words name the concept, 0–1; nil when they
    /// don't. Exactly: 1. The concept whole among more words: 0.7–0.95.
    /// The words all part of the concept: 0.5–0.8. Most of the concept's
    /// words among the selection's: 0.3–0.6.
    static func score(_ selection: Words, against concept: Words) -> Double? {
        guard !concept.content.isEmpty, !selection.content.isEmpty else { return nil }
        let conceptHit = concept.content.filter { c in selection.content.contains { same($0, c) } }.count
        guard conceptHit > 0 else { return nil }
        let selectionHit = selection.content.filter { s in concept.content.contains { same(s, $0) } }.count
        let conceptCovered = Double(conceptHit) / Double(concept.content.count)
        let selectionCovered = Double(selectionHit) / Double(selection.content.count)
        if conceptCovered == 1, selectionCovered == 1 { return 1 }
        if conceptCovered == 1 {
            // Too much selected, the concept within it — but a name of a
            // letter or two among many other words is chance.
            if concept.content.count == 1, concept.content[0].count < 3, selection.content.count > 3 { return nil }
            return 0.7 + 0.25 * selectionCovered
        }
        if selectionCovered == 1 {
            // Part of the concept: a real word of it, not a short one only.
            guard selection.content.contains(where: { $0.count >= 4 }) || conceptCovered >= 0.5 else { return nil }
            return 0.5 + 0.3 * conceptCovered
        }
        // Overlapping: most of the concept's words among the selection's.
        guard conceptCovered >= 0.5, conceptHit >= 2 || concept.content.count <= 2 else { return nil }
        return 0.3 + 0.3 * conceptCovered * selectionCovered
    }
}

/// What a Context window stands for — ids and words, never the document.
struct VisionContextTarget: Codable, Hashable {
    let docID: String
    let paragraphID: String
    let text: String
    let prefix: String?
    let suffix: String?
}

/// The dot's menu, in the Mac's order and shape: the quick answer, then
/// Show All (the find-fold on the words), Annotate (its kinds and Note… open beneath it), Copy as Citation, Lift,
/// and Context last, which opens the panel beside the dot.
private struct VisionSelectionMenu: View {
    @Environment(VisionModel.self) private var model
    let doc: LiquidDoc
    let docID: String
    let text: String
    /// Wikipedia's account of the words, when they are of note.
    let wiki: ContextOnline.Concept?
    let onShowAll: () -> Void
    let onContext: () -> Void
    let onHighlight: (ReaderAnnotationKind) -> Void
    let onNote: () -> Void
    let onCite: () -> Void
    /// Copy: the words alone; Copy with View: the words, where they stand
    /// and the reading's view, as a link (30 Nov 2026).
    var onCopy: () -> Void = {}
    var onCopyWithView: () -> Void = {}
    /// Copy Link to Paragraph — the Mac's paragraph link (3 Dec 2026).
    var onCopyLink: () -> Void = {}
    /// Show on Globe (6 Dec 2026): its title and action, when the words
    /// name a place standing on a globe or map.
    var onShowOnGlobe: (title: String, show: () -> Void)? = nil
    /// Add to Liquid Space (6 Dec 2026).
    var onAddToLiquidSpace: () -> Void = {}
    let onLift: () -> Void
    /// Traverse (1 Dec 2026, Frode): the words' defined concept or
    /// Wikipedia entry at the centre of Traversal — nil, and not shown,
    /// when the words are neither.
    var onTraverse: (() -> Void)? = nil
    @State private var quickAnswer: String?
    @State private var showsKinds = false
    /// The relations list unfolded: "Connects" or "Show Only".
    @State private var openRelations: String?

    /// Connects or Show Only, unfolding the words' relations in the room:
    /// each with how many papers it reaches — greyed where none, or while
    /// still being measured — a small AI where a model inferred it, and a
    /// check while it stands.
    @ViewBuilder private func relationsSection(_ title: String, only: Bool) -> some View {
        let open = openRelations == title
        item(title + (open ? "  \u{25B4}" : "  \u{25BE}"),
             only ? "line.3.horizontal.decrease.circle" : "point.3.connected.trianglepath.dotted") {
            openRelations = open ? nil : title
        }
        if open {
            ForEach(model.selectionRelations[docID] ?? []) { relation in
                let lit = model.litSelectionRelation == .init(docID: docID, title: relation.title, only: only)
                Button {
                    model.selectionRelationRequest = .init(docID: docID, title: relation.title, only: only)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: lit ? "checkmark" : "circle.fill")
                            .font(.system(size: lit ? 13 : 4))
                            .frame(width: 16)
                        Text(relation.title)
                        Text(relation.pending ? "measuring\u{2026}" : "\(relation.ids.count)")
                            .foregroundStyle(.secondary)
                        if relation.isAI {
                            Text("AI").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                        }
                    }
                    .fontWeight(lit ? .semibold : .regular)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 32)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect()
                .disabled(relation.ids.isEmpty)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Lift and Note first (30 Nov 2026, Frode); the words' defined
            // concept or Wikipedia's entry stands above the menu, apart.
            // Lift (2 Nov 2026): the words up off the page, a card of their
            // own in the room.
            item("Lift", "arrow.up", action: onLift)
            item("Note\u{2026}", "square.and.pencil", action: onNote)
            item("Add to Liquid Space", "circle.hexagongrid", action: onAddToLiquidSpace)
            if let onShowOnGlobe {
                item(onShowOnGlobe.title, "globe.europe.africa", action: onShowOnGlobe.show)
            }
            Divider().padding(.horizontal, 10)
            if let quickAnswer {
                Text(quickAnswer)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 320, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                Divider().padding(.horizontal, 10)
            }
            // Read in the room: what the words connect to among its papers
            // — lines from the reading to them, or only them standing.
            if model.openDocIDs.contains(docID) {
                relationsSection("Connects", only: false)
                relationsSection("Show Only", only: true)
                if model.litSelectionRelation?.docID == docID {
                    item("Clear Connections", "xmark.circle") {
                        model.selectionRelationRequest = .init(docID: docID, title: nil, only: false)
                    }
                }
            }
            item("Show All", "list.bullet.indent", action: onShowAll)
            item("Annotate", "highlighter") { showsKinds.toggle() }
            if showsKinds {
                ForEach(ReaderAnnotationKind.allCases, id: \.self) { kind in
                    item(VisionAnnotationInk.displayName(of: kind), kind.systemImage, indent: true) {
                        onHighlight(kind)
                    }
                }
            }
            // The three copies (30 Nov 2026, Frode): the words; the words
            // with their BibTeX and place; the words with a link that opens
            // them in this very view.
            item("Copy", "doc.on.doc", action: onCopy)
            item("Copy Citation", "quote.opening", action: onCite)
            item("Copy with View", "link", action: onCopyWithView)
            item("Copy Link to Paragraph", "link", action: onCopyLink)
            item("Context", "info.circle", action: onContext)
            if let onTraverse {
                Divider().padding(.horizontal, 10)
                item("Traverse", "point.3.connected.trianglepath.dotted", action: onTraverse)
            }
        }
        .padding(8)
        .frame(minWidth: 220, alignment: .leading)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 20))
        .task(id: text) {
            let query = ContextQuery.make(text: text, doc: doc,
                                          isKnownName: { model.knowsAuthor(named: $0) })
            let defined = model.glossaryDefinition(matching: query.text, docID: docID)
            quickAnswer = ContextPaperFindings.gather(for: query, in: doc)
                .quickAnswer(for: query, definition: defined)
        }
    }

    private func item(_ title: String, _ systemImage: String, indent: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, indent ? 22 : 0)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
    }
}

/// The defined concepts selected words name (29 Nov 2026) — a first, plain
/// display: each name, its definition and where that comes from, the
/// closest first.
struct SelectionConceptsList: View {
    let concepts: [VisionModel.SelectedConcept]
    /// Wikipedia's account of the words, under the definitions.
    var wiki: ContextOnline.Concept? = nil
    /// Whether Wikipedia's page can be opened from here (the menu; the
    /// look card is for reading only).
    var opensLink = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(concepts.prefix(3)) { concept in
                VStack(alignment: .leading, spacing: 4) {
                    Text(concept.term)
                        .font(.system(size: 17, weight: .semibold))
                    Text(concept.definition.isEmpty ? "No definition yet." : concept.definition)
                        .font(.system(size: 15))
                        .foregroundStyle(concept.definition.isEmpty ? .secondary : .primary)
                        .lineLimit(8)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(concept.source)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            if let wiki {
                if !concepts.isEmpty { Divider() }
                wikiSection(wiki)
            }
        }
        .frame(width: 320, alignment: .leading)
    }

    /// Wikipedia's article: its title and Wikidata's description beside
    /// its picture, then the opening of the article.
    @ViewBuilder private func wikiSection(_ wiki: ContextOnline.Concept) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                if let thumbnail = wiki.thumbnail {
                    AsyncImage(url: thumbnail) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.white.opacity(0.08)
                    }
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(wiki.title)
                        .font(.system(size: 17, weight: .semibold))
                    if let detail = wiki.detail {
                        Text(detail)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Text(wiki.extract)
                .font(.system(size: 14))
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Wikipedia")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
                if opensLink, let url = wiki.url {
                    Button("Open Article") { openURL(url) }
                        .font(.system(size: 13, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                }
            }
        }
    }
}

/// A selection's definition card (29 Nov 2026, Frode): the defined
/// concept or Wikipedia's entry — over the sphere while the words are
/// selected, and the same card beside the reading once moved aside. Its
/// foot carries what can be done with it there: Aside over the sphere, ✕
/// beside the reading.
struct AsideCardView: View {
    let card: VisionModel.AsideCard
    /// Over the sphere: moves the card aside.
    var onAside: (() -> Void)? = nil
    /// Beside the reading: puts it away.
    var onClose: (() -> Void)? = nil
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                if let thumbnail = card.thumbnail {
                    AsyncImage(url: thumbnail) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.white.opacity(0.08)
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title)
                        .font(.system(size: 18, weight: .semibold))
                    if let detail = card.detail {
                        Text(detail)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if let onClose {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(.hoverEffect, Circle())
                        .hoverEffect(.highlight)
                        .contentShape(Circle())
                        .onTapGesture(perform: onClose)
                        .accessibilityLabel("Close")
                }
            }
            Text(card.text)
                .font(.system(size: 15))
                .lineLimit(onClose == nil ? 5 : 14)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Text(card.source)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
                if onClose != nil, let url = card.url {
                    Text("Open Article")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.tint)
                        .contentShape(.hoverEffect, Capsule())
                        .hoverEffect(.highlight)
                        .onTapGesture { openURL(url) }
                }
                if let onAside {
                    Label("Aside", systemImage: "arrow.right.to.line")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(.white.opacity(0.12)))
                        .contentShape(.hoverEffect, Capsule())
                        .hoverEffect(.highlight)
                        .contentShape(Capsule())
                        .onTapGesture(perform: onAside)
                        .help("Move it beside the reading, where it stays")
                }
            }
        }
        .padding(16)
        .frame(width: 340, alignment: .leading)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 20))
    }
}

// MARK: - Expand's cards (30 Nov 2026, Frode)

/// Carried by the hand: the card's own drag, its travel in the room's
/// metres (as the reading's grab bar measures it).
struct ExpandDrag: ViewModifier {
    let onDrag: (_ travel: SIMD3<Float>, _ ended: Bool) -> Void
    @Environment(\.physicalMetrics) private var metrics

    func body(content: Content) -> some View {
        content.gesture(DragGesture(minimumDistance: 8, coordinateSpace: .immersiveSpace)
            .onChanged { onDrag(metres($0.translation3D), false) }
            .onEnded { onDrag(metres($0.translation3D), true) })
    }

    private func metres(_ t: Vector3D) -> SIMD3<Float> {
        let m = { (v: Double) in Float(metrics.convert(CGFloat(v), to: .meters)) }
        return [m(t.x), -m(t.y), m(t.z)]
    }
}

/// A picture of the reading above its page: in its own shape, 200 pt high,
/// its words under it; pinched, it opens in its window; dragged, it goes
/// where the hand takes it.
struct ExpandPictureCard: View {
    let docID: String
    let asset: LiquidDoc.Asset
    static let height: CGFloat = 200
    let onDrag: (_ travel: SIMD3<Float>, _ ended: Bool) -> Void
    /// Scaled (30 Nov 2026, Frode): two hands pinching.
    var onScale: (Float) -> Void = { _ in }
    /// Snap to Wall: flat on the nearest wall.
    var onSnap: () -> Void = {}
    /// The corner handle dragged, as a reading's Scale.
    var onResize: (_ travel: SIMD3<Float>, _ ended: Bool) -> Void = { _, _ in }
    /// Its ✕, under the caption: this picture put away.
    var onClose: () -> Void = {}
    /// The frame handle dragged (4 Dec 2026, Frode): the frame all the
    /// reading's pictures stand in grows or shrinks, and they with it.
    var onResizeFrame: (_ travel: SIMD3<Float>, _ ended: Bool) -> Void = { _, _ in }
    /// Chosen by a pinch: its handle and Snap show.
    @State private var chosen = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.physicalMetrics) private var metrics
    @Environment(VisionModel.self) private var model: VisionModel?

    /// The picture's width at its height: its own shape, held to 120–520 pt.
    static func width(for image: UIImage?) -> CGFloat {
        guard let image, image.size.height > 0 else { return 200 }
        return min(max(height * image.size.width / image.size.height, 120), 520)
    }

    var body: some View {
        // As wide as the picture (1 Dec 2026, Frode): the glass no wider
        // than the image, its caption wrapping beneath it, and the ✕, Snap
        // to Wall and the scale arrows under the caption while chosen.
        let image = visionFigureImage(for: asset)
        let width = Self.width(for: image)
        // The controls' row keeps its room whether shown or not (1 Dec
        // 2026, Frode: let go, the picture moved down a little as the row
        // went and the card, centred on its place, grew shorter). Only
        // the row appears and goes; the picture never moves.
        VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width, height: Self.height)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                if let alt = asset.alt, !alt.isEmpty {
                    Text(alt)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: width, alignment: .leading)
                }
            }
            .padding(10)
            .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.white.opacity(chosen ? 0.9 : 0), lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .hoverEffect(.highlight)
            // One pinch chooses it; two turn the reading to where it stands
            // (8 Dec 2026, Frode — was its window, now Open below).
            .onTapGesture(count: 2) { model?.showPictureInReading(docID: docID, assetID: asset.id) }
            .onTapGesture { chosen.toggle() }
            .modifier(ExpandDrag(onDrag: onDrag))
            // Two hands pinching: larger or smaller by how far they spread.
            .simultaneousGesture(MagnifyGesture().onEnded { onScale(Float($0.magnification)) })
            .help(asset.alt ?? "Open this picture")
            HStack(spacing: 8) {
                closeButton
                Spacer(minLength: 4)
                // "Snap", smaller (4 Dec 2026, Frode).
                Button { onSnap() } label: { VisionReaderView.contrastPill("Snap", small: true) }
                    .buttonStyle(.plain)
                    .help("Snap it flat to the nearest wall")
                // Its window, which the double pinch opened before (8 Dec 2026).
                Button {
                    openWindow(id: "figure", value: VisionFigureTarget(docID: docID, assetID: asset.id))
                } label: { VisionReaderView.contrastPill("Open", small: true) }
                    .buttonStyle(.plain)
                    .help("Open the picture in a window of its own")
                Spacer(minLength: 4)
                frameHandle
                resizeHandle
            }
            .frame(width: max(width, 260))
            .opacity(chosen ? 1 : 0)
            .allowsHitTesting(chosen)
            .accessibilityHidden(!chosen)
        }
    }

    /// The ✕ in a circle, as the handle's twin.
    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.black.opacity(0.85)))
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel("Close the picture")
    }

    /// The frame handle, left of the picture's own: every picture of the
    /// reading in its frame, resized together, each scaled to fit.
    private var frameHandle: some View {
        Image(systemName: "square.arrowtriangle.4.outward")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: 34, height: 34)
            .background(Circle().fill(Color.black.opacity(0.85)))
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
            .contentShape(Circle())
            .hoverEffect(.highlight)
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .immersiveSpace)
                .onChanged { onResizeFrame(metres($0.translation3D), false) }
                .onEnded { onResizeFrame(metres($0.translation3D), true) })
            .accessibilityLabel("Resize the frame of all the pictures")
            .help("Resize the frame all the pictures stand in")
    }

    /// The corner handle: the reading's Scale arrows on a dark disc.
    private var resizeHandle: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: 34, height: 34)
            .background(Circle().fill(Color.black.opacity(0.85)))
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
            .contentShape(Circle())
            .hoverEffect(.highlight)
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .immersiveSpace)
                .onChanged { onResize(metres($0.translation3D), false) }
                .onEnded { onResize(metres($0.translation3D), true) })
            .accessibilityLabel("Scale the picture")
    }

    private func metres(_ t: Vector3D) -> SIMD3<Float> {
        let m = { (v: Double) in Float(metrics.convert(CGFloat(v), to: .meters)) }
        return [m(t.x), -m(t.y), m(t.z)]
    }
}

/// An endnote or reference of the reading below its page: its mark and its
/// words on a card of its own; dragged, it goes where the hand takes it.
struct ExpandTextCard: View {
    let item: VisionModel.ExpandItem
    static let size = CGSize(width: 320, height: 170)
    let onDrag: (_ travel: SIMD3<Float>, _ ended: Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.mark)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(item.text)
                .font(.system(size: 15))
                .lineLimit(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 16))
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .hoverEffect(.highlight)
        .modifier(ExpandDrag(onDrag: onDrag))
    }
}

/// A cited work behind the page that is not in the library (4 Dec 2026,
/// Frode: "simply text on grey background with some transparency"): its
/// author, year and title on a translucent grey card, carried by hand.
struct BehindCitationCard: View {
    let text: String
    static let size = CGSize(width: 280, height: 120)
    let onDrag: (_ travel: SIMD3<Float>, _ ended: Bool) -> Void

    var body: some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(.white)
            .lineLimit(5)
            .padding(14)
            .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
            .background(Color(white: 0.35).opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(RoundedRectangle(cornerRadius: 14))
            .hoverEffect(.highlight)
            .modifier(ExpandDrag(onDrag: onDrag))
    }
}

/// A Citations Behind card, chosen and opened by hand (8 Dec 2026, Frode):
/// a pinch chooses it — its lines run to where the reading cites it — and
/// pinched again lets it go; a double pinch opens the work itself, when
/// there is one to open. Chosen, it wears the citation lines' colour.
struct BehindCitationChoice: ViewModifier {
    let model: VisionModel
    let docID: String
    let citation: VisionModel.BehindCitation
    let open: () -> Void

    func body(content: Content) -> some View {
        let chosen = model.behindSelection[docID] == citation.id
        let canOpen = citation.record != nil || citation.link != nil
        content
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color(uiColor: XRColourRoles.citationLine.uiColor), lineWidth: chosen ? 3 : 0)
            }
            .onTapGesture(count: 2) { if canOpen { open() } }
            .onTapGesture { model.toggleBehindSelection(docID: docID, citation: citation) }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(canOpen ? "Pinch to show where it is cited; pinch twice to open it"
                                       : "Pinch to show where it is cited")
    }
}

/// The same, on its own glass: what a look at the sphere brings up.
struct SelectionConceptsCard: View {
    let concepts: [VisionModel.SelectedConcept]
    var wiki: ContextOnline.Concept? = nil

    var body: some View {
        SelectionConceptsList(concepts: concepts, wiki: wiki)
            .padding(16)
            .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 20))
    }
}

/// A torn-off context panel, in its own window.
struct VisionContextWindow: View {
    @Environment(\.dismissWindow) private var dismissWindow
    let target: VisionContextTarget

    var body: some View {
        VisionContextPanel(target: target, onClose: { dismissWindow() }, inWindow: true)
    }
}

/// The context panel, beside the selection dot: what the paper says about
/// the words, the reader's own notes on them, and the other papers in the
/// library that use them. The check keeps the findings as a note on the
/// selection.
struct VisionContextPanel: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let target: VisionContextTarget
    let onClose: () -> Void
    /// The header is the panel's grip: drag it anywhere.
    var onDrag: (CGSize) -> Void = { _ in }
    var onDragEnd: () -> Void = {}
    /// Present on the reading: the panel can leave it for a window.
    var onTearOff: (() -> Void)? = nil
    /// In a window of its own, which wears the glass already.
    var inWindow = false

    @State private var query: ContextQuery?
    @State private var paper = ContextPaperFindings()
    @State private var notes: [(book: String, words: String, note: String?)] = []
    @State private var library: [(id: String, title: String, passage: String)] = []
    @State private var searched = false
    @State private var kept = false
    /// Ring 2 beyond the words: the person's papers, the library's papers
    /// citing this one, and a cited work's standing.
    @State private var byPerson: [(id: String, title: String)] = []
    @State private var citing: [(id: String, title: String)] = []
    @State private var standing: [ReferenceStatus.Mark] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: onClose) { Image(systemName: "xmark") }
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Close")
                Text(query.map { "Context \u{00B7} \($0.kind.label)" } ?? "Context")
                    .font(.title3.weight(.semibold))
                Spacer()
                if let onTearOff {
                    Button(action: onTearOff) {
                        Image(systemName: "macwindow.on.rectangle")
                    }
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Tear Off")
                    .help("Tear off — a window to place anywhere")
                }
                Button(action: keep) {
                    Image(systemName: kept ? "checkmark.circle.fill" : "checkmark.circle")
                }
                .buttonBorderShape(.circle)
                .disabled(kept || query == nil)
                .accessibilityLabel(kept ? "Kept" : "Keep")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .gesture(DragGesture(coordinateSpace: .global)
                .onChanged { onDrag($0.translation) }
                .onEnded { _ in onDragEnd() })
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("\u{201C}\(target.text)\u{201D}")
                        .font(AppFonts.body(19).italic())
                        .lineLimit(5)
                    specifics
                    if let defined = paper.definition {
                        section("Definition") {
                            Text(defined.name).font(.headline)
                            Text(defined.description).font(AppFonts.body(17))
                        }
                    }
                    if !standing.isEmpty {
                        section("Standing") {
                            ForEach(standing, id: \.self) { mark in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    VisionMarkPill(mark: mark)
                                    if !mark.meaning.isEmpty {
                                        Text(mark.meaning).font(.callout).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    if query?.kind == .name {
                        section("Person") {
                            if byPerson.isEmpty {
                                quiet("No papers by this name in your library.")
                            }
                            ForEach(byPerson, id: \.id) { paper in
                                Button(paper.title) { openWindow(id: "reader", value: paper.id) }
                                    .buttonStyle(.plain)
                                    .font(.headline)
                                    .lineLimit(2)
                            }
                        }
                    }
                    if !citing.isEmpty {
                        section("Cited Here") {
                            Text("Papers in your library citing this one:")
                                .font(.callout).foregroundStyle(.secondary)
                            ForEach(citing, id: \.id) { paper in
                                Button(paper.title) { openWindow(id: "reader", value: paper.id) }
                                    .buttonStyle(.plain)
                                    .font(.headline)
                                    .lineLimit(2)
                            }
                        }
                    }
                    section("In this paper") {
                        if paper.uses == 0 {
                            quiet("Not found elsewhere in this paper.")
                        } else {
                            Text("Used \(ContextPaperFindings.times(paper.uses)).")
                            if let first = paper.firstUse { usage("First", first) }
                            if let last = paper.lastUse { usage("Last", last) }
                        }
                    }
                    section("Your notes") {
                        if notes.isEmpty {
                            quiet("No notes of yours on these words.")
                        } else {
                            ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(note.note ?? "\u{201C}\(note.words)\u{201D}")
                                        .font(AppFonts.body(17)).lineLimit(3)
                                    Text(note.book).font(.callout).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    section("In your library") {
                        if !searched {
                            ProgressView()
                        } else if library.isEmpty {
                            quiet("No other paper in your library uses these words.")
                        } else {
                            ForEach(library, id: \.id) { hit in
                                Button {
                                    openWindow(id: "reader", value: hit.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(hit.title).font(.headline).lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Text(hit.passage).font(AppFonts.body(15))
                                            .foregroundStyle(.secondary).lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if let query {
                        ContextOnlineSection(query: query, excerptSize: 16)
                        if searched {
                            ContextAISection(query: query, sentence: aiSentence,
                                             material: aiMaterial, excerptSize: 16)
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 24),
                               displayMode: inWindow ? .never : .always)
        .task(id: target) { await gather() }
    }

    @ViewBuilder private var specifics: some View {
        if let line = paper.citationLine {
            section("Reference") {
                Text(line).font(AppFonts.body(17))
                if let url = paper.citationURL {
                    Link(url.absoluteString, destination: url).font(.callout)
                }
            }
        }
        if query?.kind == .identifier, let url = query?.identifierURL {
            section("Identifier") {
                Link("Open at \(url.host() ?? url.absoluteString)", destination: url)
            }
        }
        if query?.kind == .figureOrTable {
            section(query?.label ?? "Figure") {
                if let caption = paper.caption {
                    Text(caption).font(AppFonts.body(17))
                    Text(paper.mentions == 0 ? "Not discussed elsewhere in the text."
                         : "Discussed \(ContextPaperFindings.times(paper.mentions)) in the text.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    quiet("No caption with this label in the paper.")
                }
            }
        }
        if query?.kind == .symbol {
            section("Symbol") {
                if let defined = paper.symbolDefinition {
                    Text(defined).font(AppFonts.body(17))
                } else {
                    quiet("The paper does not say what it stands for.")
                }
            }
        }
    }

    @ViewBuilder private func section<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.tertiary)
    }

    private func usage(_ label: String, _ sentence: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)
            Text(sentence).font(AppFonts.body(17)).lineLimit(4)
        }
    }

    /// The paragraph the words were selected in.
    private var aiParagraph: String? {
        model.document(target.docID)?.body?
            .first { $0.id == target.paragraphID }
            .map { ContextQuery.plain($0.text) }
    }

    private var aiSentence: String? {
        guard let paragraph = aiParagraph else { return nil }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = paragraph
        return tokenizer.tokens(for: paragraph.startIndex..<paragraph.endIndex)
            .map { String(paragraph[$0]) }
            .first { $0.localizedCaseInsensitiveContains(target.text) }
    }

    /// Everything the panel found, as quotable material for the AI.
    private var aiMaterial: [ContextAI.Source] {
        var out: [ContextAI.Source] = []
        if let aiParagraph { out.append(.init(text: aiParagraph, name: "This paper")) }
        if let first = paper.firstUse { out.append(.init(text: first, name: "This paper")) }
        if let last = paper.lastUse { out.append(.init(text: last, name: "This paper")) }
        if let defined = paper.definition {
            out.append(.init(text: defined.description, name: "Glossary: \(defined.name)"))
        }
        for note in notes { out.append(.init(text: note.note ?? note.words, name: "Your note, \(note.book)")) }
        for hit in library where !hit.passage.isEmpty {
            out.append(.init(text: hit.passage, name: hit.title))
        }
        return out
    }

    /// Keep: the findings become a note on the selected words.
    private func keep() {
        guard let query else { return }
        var extra: [String] = []
        if !library.isEmpty {
            extra.append("In your library: " + library.map(\.title).joined(separator: "; "))
        }
        if !standing.isEmpty {
            extra.append("Standing: " + standing.map(\.text).joined(separator: ", "))
        }
        model.keepContext(paper.keptText(for: query, extra: extra),
                          on: VisionModel.ReaderSelection(
                            address: target.docID, paragraphID: target.paragraphID,
                            text: target.text, prefix: target.prefix, suffix: target.suffix))
        kept = true
    }

    private func gather() async {
        let doc = model.document(target.docID)
        let query = ContextQuery.make(text: target.text, doc: doc,
                                      isKnownName: { model.knowsAuthor(named: $0) })
        self.query = query
        kept = false
        paper = doc.map { ContextPaperFindings.gather(for: query, in: $0) } ?? ContextPaperFindings()
        // The book's own glossary wins over a Defined Concept match.
        if let defined = model.glossaryDefinition(matching: query.text, docID: target.docID) {
            paper.definition = defined
        }
        let words = query.text
        let folded = words.lowercased()
        let entries = Array(model.index.byID.values)
        let shelf = entries.map(\.doc)
        standing = []
        if let reference = query.reference, let doc {
            await ReferenceStatus.loadIndexIfNeeded()
            standing = VisionReferenceStanding.marks(for: reference, in: doc, inLibrary: false)
        }
        byPerson = query.kind == .name
            ? ContextPaperFindings.papers(by: words, among: shelf).prefix(6).map { ($0.id, $0.title) }
            : []
        citing = doc.map {
            ContextPaperFindings.papers(citing: $0, among: shelf).prefix(6).map { ($0.id, $0.title) }
        } ?? []
        // Your notes: annotations on the same words, or whose note
        // mentions them, in any book.
        var found: [(book: String, words: String, note: String?)] = []
        for entry in entries where found.count < 5 {
            for annotation in model.annotations(forAddress: entry.id) {
                let exact = annotation.quotedText ?? ""
                let note = annotation.body?.value
                guard exact.lowercased().contains(folded)
                        || (note?.lowercased().contains(folded) ?? false) else { continue }
                found.append((entry.doc.title, exact, note))
                if found.count == 5 { break }
            }
        }
        notes = found
        await Task.yield()
        if Task.isCancelled { return }
        // In your library: other papers whose text uses the words, most
        // uses first.
        if words.count <= 80 {
            library = entries
                .filter { $0.id != target.docID }
                .compactMap { entry -> (id: String, title: String, passage: String, count: Int)? in
                    let body = entry.doc.body ?? []
                    let count = ContextPaperFindings.occurrences(of: words, in: body)
                    guard count > 0 else { return nil }
                    let passage = ContextPaperFindings.firstAndLastUse(of: words, in: body).first ?? ""
                    return (entry.id, entry.doc.title, passage, count)
                }
                .sorted { $0.count > $1.count }
                .prefix(6)
                .map { ($0.id, $0.title, $0.passage) }
        }
        searched = true
    }
}

/// The Note being written over a selection: a glass card in the reading's
/// overlay plane (sheets have no window to present in here), the quoted
/// words above the editor, Save filing the note into the sidecar.
private struct VisionNotePanel: View {
    var title = "Note"
    let quote: String
    @Binding var draft: String
    /// Saving with nothing written is allowed — rewriting an existing
    /// note to nothing removes it.
    var allowsEmpty = false
    let onCancel: () -> Void
    let onSave: () -> Void

    /// Speaking the note (3 Dec 2026, Frode: the note must let the reader
    /// speak it, speech to text, as before): the words arrive as they are
    /// heard, after whatever is written — the spatial notes' dictation.
    @State private var dictation = SpatialNoteDictation()

    /// The note's paper: a solid yellow, dark ink on it (3 Dec 2026, Frode:
    /// "the dialog is now black, no yellow"; solid still, never glass, 18 Nov).
    private static let paper = Color(red: 1.0, green: 0.90, blue: 0.42)
    private static let ink = Color(red: 0.13, green: 0.12, blue: 0.08)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Button {
                    dictation.stop()
                    onCancel()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonBorderShape(.circle)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider().overlay(Self.ink.opacity(0.25))
            VStack(alignment: .leading, spacing: 10) {
                Text("\u{201C}\(quote)\u{201D}")
                    .font(.callout)
                    .foregroundStyle(Self.ink.opacity(0.7))
                    .lineLimit(2)
                TextEditor(text: $draft)
                    .font(AppFonts.body(17))
                    .foregroundStyle(Self.ink)
                    .scrollContentBackground(.hidden)
                    .background(Color.white.opacity(0.45),
                                in: RoundedRectangle(cornerRadius: 12))
                if let trouble = dictation.trouble {
                    Text(trouble)
                        .font(.caption)
                        .foregroundStyle(Self.ink.opacity(0.7))
                }
                HStack(spacing: 10) {
                    Button {
                        if dictation.isListening {
                            dictation.stop()
                        } else {
                            dictation.start(appendingTo: draft) { draft = $0 }
                        }
                    } label: {
                        Label(dictation.isListening ? "Stop" : "Speak",
                              systemImage: dictation.isListening ? "stop.circle.fill" : "mic.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(dictation.isListening ? .red : Self.ink)
                    .help(dictation.isListening ? "Stop listening" : "Speak the note — your words are written as you say them")
                    Spacer()
                    Button("Save") {
                        dictation.stop()
                        onSave()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Self.ink)
                    .disabled(!allowsEmpty && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(16)
        }
        .frame(width: 460, height: 380)
        .foregroundStyle(Self.ink)
        .background(Self.paper, in: RoundedRectangle(cornerRadius: 24))
        .environment(\.colorScheme, .light)
        .shadow(radius: 12)
        .onDisappear { dictation.stop() }
    }
}

/// zzStructure Dimensional Navigation, spatially: the same engine, views,
/// and weave semantics as the Mac navigator, with the Z axis made literal —
/// a cell's place on the bound depth rank pulls it toward you (negward) or
/// pushes it away (posward). Tap to make a cell accursed; double-tap a
/// document cell to read it. Virtual copies render dashed: wormholes.
struct VisionZZView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    private var store: ZZStructure { ZZStore.shared }

    @State private var accursedID: UUID?
    @State private var axes = AxisBinding(x: ZZStructure.System.dimensions,
                                          y: ZZStructure.System.namespaceMembers,
                                          z: nil)
    @State private var viewKey = HView.key

    private static let cellSize = CGSize(width: 190, height: 64)
    private static let gap = CGSize(width: 28, height: 26)
    private static let depthStep: CGFloat = 110   // points per z rank step

    private var placed: [PlacedCell] {
        guard let accursedID else { return [] }
        return ZZViewRegistry.view(for: viewKey)
            .layout(accursed: accursedID, axes: axes, in: store)
    }

    var body: some View {
        // Laid out once per pass (8 Dec 2026): it was laid out twice, for
        // the cells and for the animation's value.
        let placed = self.placed
        GeometryReader { geometry in
            ZStack {
                ForEach(placed) { cell in
                    cellView(cell)
                        .hoverEffect()
                        .position(x: geometry.size.width / 2
                                    + CGFloat(cell.x) * (Self.cellSize.width + Self.gap.width),
                                  y: geometry.size.height / 2
                                    + CGFloat(cell.y) * (Self.cellSize.height + Self.gap.height))
                        .offset(z: CGFloat(-cell.z) * Self.depthStep)
                }
            }
            .animation(.spring(duration: 0.35), value: placed)
        }
        .ornament(attachmentAnchor: .scene(.bottom)) { controls }
        .onAppear {
            if accursedID == nil {
                accursedID = ZZStructure.System.cellID(for: ZZStructure.System.dimensions)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Picker("View", selection: $viewKey) {
                ForEach(ZZViewRegistry.all.map { $0.key }, id: \.self) { key in
                    Text(ZZViewRegistry.all.first { $0.key == key }?.displayName ?? key)
                        .tag(key)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 300)
            dimensionPicker("X", selection: $axes.x)
            dimensionPicker("Y", selection: $axes.y)
            Picker("Z", selection: $axes.z) {
                Text("Z: flat").tag(UUID?.none)
                ForEach(store.allDimensions()) { dimension in
                    Text("Z: \(dimension.qualifiedName)").tag(UUID?.some(dimension.id))
                }
            }
            .frame(width: 220)
            Menu {
                ForEach(model.index.timeline.reversed()) { entry in
                    Button(entry.doc.title) { weave(documentID: entry.doc.id) }
                }
            } label: {
                Label("Weave Document", systemImage: "plus.circle")
            }
        }
        .padding(12)
        .glassBackgroundEffect()
    }

    private func dimensionPicker(_ title: String, selection: Binding<UUID>) -> some View {
        Picker(title, selection: selection) {
            ForEach(store.allDimensions()) { dimension in
                Text("\(title): \(dimension.qualifiedName)").tag(dimension.id)
            }
        }
        .frame(width: 220)
    }

    private func cellView(_ placedCell: PlacedCell) -> some View {
        let isAccursed = placedCell.cellID == accursedID && !placedCell.isVirtualCopy
        return VStack(alignment: .leading, spacing: 2) {
            Text(label(for: placedCell.cellID))
                .font(AppFonts.body(13, weight: isAccursed ? .semibold : .regular))
                .lineLimit(2)
            Text(placedCell.isVirtualCopy ? "wormhole" : kindName(of: placedCell.cellID))
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: Self.cellSize.width, height: Self.cellSize.height, alignment: .leading)
        .background {
            if isAccursed {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(red: 0.99, green: 0.97, blue: 0.92))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(.yellow.opacity(0.9), lineWidth: 1.5))
            }
        }
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 10),
                               displayMode: isAccursed ? .never : .always)
        .overlay {
            if placedCell.isVirtualCopy {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.white.opacity(0.6),
                                  style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .foregroundStyle(isAccursed ? AnyShapeStyle(.black) : AnyShapeStyle(.primary))
        .onTapGesture(count: 2) { open(placedCell.cellID) }
        .onTapGesture {
            withAnimation(.spring(duration: 0.35)) { accursedID = placedCell.cellID }
        }
    }

    private func weave(documentID: String) {
        let cell = store.cell(forDocument: documentID)
        defer { store.save() }
        guard let accursedID, accursedID != cell else {
            accursedID = cell
            return
        }
        if (try? store.link(accursedID, poswardTo: cell, along: axes.x, splice: true)) != nil {
            withAnimation(.spring(duration: 0.35)) { self.accursedID = cell }
        }
    }

    private func label(for cellID: UUID) -> String {
        switch store.cells[cellID]?.kind {
        case .document(let documentID):
            return model.document(documentID)?.title ?? documentID
        case .dimension(let dimensionID):
            return store.dimensions[dimensionID]?.qualifiedName ?? "dimension"
        case .view(let viewID):
            return ZZViewRegistry.all.first { $0.key == viewID }?.displayName ?? viewID
        case .namespaceHead(let name):
            return "namespace \(name)"
        case .clone(let head):
            return label(for: head)
        case .plain:
            return "cell"
        case nil:
            return "?"
        }
    }

    private func kindName(of cellID: UUID) -> String {
        switch store.cells[cellID]?.kind {
        case .document: "document"
        case .dimension: "dimension"
        case .view: "view"
        case .namespaceHead: "namespace"
        case .clone: "clone"
        case .plain: "cell"
        case nil: "unknown"
        }
    }

    private func open(_ cellID: UUID) {
        let head = store.contentHead(of: cellID)
        if case .document(let documentID)? = store.cells[head]?.kind,
           model.document(documentID) != nil {
            openWindow(id: "reader", value: documentID)
        }
    }
}

/// Author's Circle, given a volume: the community as people, not
/// documents. Cards seed on a circle starting at the top (no rotation;
/// the circle holds still) at z = 0, and the hand can pull an author
/// toward you or push them away. The correspondence draws as on the Mac:
/// a line for each author whose documents link to another's, the more
/// documents behind a line the thicker it runs. Tap a person and the
/// mesh narrows to their correspondence — their replies bright, what
/// comes toward them gray; tap them again for everyone.
struct AuthorsSpaceView: View {
    @Environment(VisionModel.self) private var model
    @State private var selectedAuthor: String?

    private struct AuthorCard: Identifiable {
        let id: String   // the author's credited name
        let documentCount: Int
    }

    private struct AuthorEdge {
        let from: String
        let to: String
        let count: Int
    }

    /// One card per credited author, alphabetical, so the circle keeps a
    /// steady order as the library grows.
    private var authors: [AuthorCard] {
        var counts: [String: Int] = [:]
        for entry in model.index.timeline {
            let name = entry.doc.creditedAuthor
            guard !name.isEmpty else { continue }
            counts[name, default: 0] += 1
        }
        return counts
            .map { AuthorCard(id: $0.key, documentCount: $0.value) }
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    /// Every directed author-to-author line: how many documents by `from`
    /// link to documents by `to` — the Mac circle's edges, count only.
    private var edges: [AuthorEdge] {
        let entries = model.index.timeline
        let authorOf = Dictionary(entries.map { ($0.doc.id, $0.doc.creditedAuthor) },
                                  uniquingKeysWith: { first, _ in first })
        var counts: [String: (from: String, to: String, count: Int)] = [:]
        for entry in entries {
            let from = entry.doc.creditedAuthor
            let counterparts = Set(entry.doc.links.compactMap { link -> String? in
                guard !LiquidAddress.isPersonAddress(link.to),
                      let target = authorOf[LiquidAddress.canonical(link.to)],
                      target != from else { return nil }
                return target
            })
            for counterpart in counterparts {
                counts["\(from)→\(counterpart)", default: (from, counterpart, 0)].count += 1
            }
        }
        return counts.values.map { AuthorEdge(from: $0.from, to: $0.to, count: $0.count) }
    }

    /// The mesh as drawn: everything, or the selected author's
    /// correspondence — replies bright, what comes toward them gray.
    // The authors worked out once per pass (8 Dec 2026): three times
    // before, each a walk of the whole library and a sort.
    private func connections(_ authors: [AuthorCard]) -> [SpatialCardConnection] {
        let names = Set(authors.map(\.id))
        return edges
            .filter { names.contains($0.from) && names.contains($0.to) }
            .filter { selectedAuthor == nil || $0.from == selectedAuthor || $0.to == selectedAuthor }
            .map { edge in
                let color: Color = if let selected = selectedAuthor, edge.from == selected {
                    .white.opacity(0.85)
                } else if selectedAuthor != nil {
                    .gray.opacity(0.55)
                } else {
                    .white.opacity(0.4)
                }
                return SpatialCardConnection(from: edge.from, to: edge.to,
                                             fromColor: color, toColor: color,
                                             width: 1 + Double(min(edge.count, 7)))
            }
    }

    var body: some View {
        let authors = self.authors
        SpatialCardPlane(layoutName: "AuthorsSpaceLayout",
                         items: authors,
                         countNoun: "authors",
                         seed: .circle,
                         connections: connections(authors),
                         onSelect: { author in
            selectedAuthor = selectedAuthor == author.id ? nil : author.id
        }) { author in
            cardFace(for: author)
        }
        .overlay {
            if authors.isEmpty {
                ContentUnavailableView("No Authors Yet",
                                       systemImage: "person.2",
                                       description: Text("Choose a community folder in the library window."))
            }
        }
    }

    private func cardFace(for author: AuthorCard) -> some View {
        let isSelected = author.id == selectedAuthor
        return VStack(spacing: 5) {
            Text(author.id)
                .font(AppFonts.body(15, weight: .semibold))
                .lineLimit(2)
            Text(author.documentCount == 1 ? "1 document" : "\(author.documentCount) documents")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 170)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
        )
    }
}

/// The Weave, given a volume: the connections are the vital thing, the
/// documents just knots on the thread. Knots seed on the wheel's order —
/// authors around the circle, most prolific first, their documents in
/// creation order — and every link draws as a thread shading between its
/// two authors' colors. Tap a knot and its threads flare while the rest
/// fall dark, as the Mac's hover does; tap it again and the whole weave
/// returns. Double-tap to read. Every knot is the hand's to move, in all
/// three dimensions.
struct VisionWeaveView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var selectedKnotID: String?

    private struct Knot: Identifiable {
        let id: String
        let title: String
        let author: String
        let hue: Double
        let weight: Int   // citations received — the knot's size
    }

    private struct Weave {
        var knots: [Knot] = []
        var edges: [(from: String, to: String, fromHue: Double, toHue: Double)] = []
    }

    /// WeaveData.build, restated for this target: authors around the
    /// wheel, most prolific first; their documents in creation order, so
    /// time runs along each author's arc.
    private var weave: Weave {
        let entries = Array(model.index.byID.values)
        let byAuthor = Dictionary(grouping: entries, by: { $0.doc.creditedAuthor })
        let authors = byAuthor.keys.sorted {
            (byAuthor[$0]?.count ?? 0, $1) > (byAuthor[$1]?.count ?? 0, $0)
        }
        var result = Weave()
        var hueByID: [String: Double] = [:]
        for (authorIndex, author) in authors.enumerated() {
            let hue = Double(authorIndex) / Double(max(authors.count, 1))
            let docs = (byAuthor[author] ?? []).sorted { $0.doc.created < $1.doc.created }
            for entry in docs {
                hueByID[entry.doc.id] = hue
                result.knots.append(Knot(id: entry.doc.id,
                                         title: entry.doc.title,
                                         author: author,
                                         hue: hue,
                                         weight: model.index.backlinks[entry.doc.id]?.count ?? 0))
            }
        }
        for entry in entries {
            guard let fromHue = hueByID[entry.doc.id] else { continue }
            for link in entry.doc.links {
                let target = LiquidAddress.canonical(link.to)
                guard let toHue = hueByID[target], target != entry.doc.id else { continue }
                result.edges.append((entry.doc.id, target, fromHue, toHue))
            }
        }
        result.edges = Array(result.edges.prefix(1200))   // stay legible and fast
        return result
    }

    /// Threads for the plane: a selected knot's threads flare while the
    /// rest fall dark; unselected, the field runs even.
    private func connections(for weave: Weave) -> [SpatialCardConnection] {
        weave.edges.map { edge in
            let isLit = selectedKnotID.map { edge.from == $0 || edge.to == $0 } ?? false
            let dimmed = selectedKnotID != nil && !isLit
            let opacity = isLit ? 1.0 : (dimmed ? 0.06 : 0.45)
            return SpatialCardConnection(from: edge.from, to: edge.to,
                                         fromColor: weaveColor(hue: edge.fromHue, opacity: opacity),
                                         toColor: weaveColor(hue: edge.toHue, opacity: opacity),
                                         width: isLit ? 2.2 : 1.1)
        }
    }

    var body: some View {
        let weave = weave
        SpatialCardPlane(layoutName: "WeaveSpaceLayout",
                         items: weave.knots,
                         countNoun: "knots",
                         seed: .circle,
                         connections: connections(for: weave),
                         resolveID: { model.index.latestRevision(of: $0) },
                         onOpen: { openWindow(id: "reader", value: $0.id) },
                         onSelect: { knot in
            selectedKnotID = selectedKnotID == knot.id ? nil : knot.id
        }) { knot in
            knotFace(knot)
        }
        .overlay {
            if weave.knots.isEmpty {
                ContentUnavailableView("Nothing to Weave",
                                       systemImage: "asterisk",
                                       description: Text("The Weave appears once the library holds documents."))
            }
        }
    }

    private func knotFace(_ knot: Knot) -> some View {
        let isSelected = knot.id == selectedKnotID
        return HStack(spacing: 6) {
            Circle()
                .fill(weaveColor(hue: knot.hue, opacity: 1))
                .frame(width: knotSize(knot.weight), height: knotSize(knot.weight))
            Text(knot.title)
                .font(AppFonts.body(12))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(width: 150)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isSelected ? weaveColor(hue: knot.hue, opacity: 1) : .clear,
                              lineWidth: 2)
        )
    }

    private func knotSize(_ weight: Int) -> Double {
        8 + min(12, Double(weight).squareRoot() * 4)
    }

    /// The Weave's palette, as on the Mac.
    private func weaveColor(hue: Double, opacity: Double) -> Color {
        Color(hue: hue, saturation: 0.62, brightness: 0.9, opacity: opacity)
    }
}

// MARK: - Bots

/// A bot: a well-known person, living or dead, standing in the library as
/// a reader. The bot IS its document — a `.origamitext` file in the
/// community folder (see BotDocument), so the shelf syncs wherever the
/// folder syncs and the id here is the document's address.
nonisolated struct VisionBot: Identifiable, Sendable {
    let id: String
    let name: String
    let years: String
    let summary: String
    let created: Date

    /// The bot's title: the name with "bot" appended, so the stand-in is
    /// never mistaken for the person.
    var displayName: String { "\(name) bot" }
}

/// One bot's judgement of one document: whether the person would agree,
/// and why, in their voice.
nonisolated struct VisionBotStance: Codable, Sendable {
    enum Verdict: String, Codable, Sendable {
        case agree, disagree, neutral
    }
    var verdict: Verdict
    var reason: String

    /// The verdict's color — the same green, red, and gray as the Mac.
    var color: Color {
        switch verdict {
        case .agree: XRColourRoles.good.color
        case .disagree: XRColourRoles.alarm.color
        case .neutral: Color.secondary.opacity(0.5)
        }
    }

    func verdictLine(for bot: VisionBot) -> String {
        switch verdict {
        case .agree: "\(bot.displayName) would agree"
        case .disagree: "\(bot.displayName) would disagree"
        case .neutral: "\(bot.displayName) is neutral"
        }
    }
}

/// The identification as the on-device model returns it.
@Generable
nonisolated struct VisionBotIdentification {
    @Guide(description: "True only when the name clearly means one well-known person")
    var isConfident: Bool
    @Guide(description: "The real people this name most likely refers to, most likely first — exactly one when confident, up to five when not, none when no known person matches", .maximumCount(5))
    var candidates: [VisionBotCandidate]
}

@Generable
nonisolated struct VisionBotCandidate {
    @Guide(description: "The person's full name as usually written")
    var name: String
    @Guide(description: "Their years, e.g. \"1925–2013\", or \"born 1962\" if living")
    var years: String
    @Guide(description: "One or two sentences on who this person is and what they are known for")
    var summary: String
}

/// One judgement as the model returns it.
@Generable
nonisolated struct VisionBotStanceReply {
    @Guide(description: "Whether the person would agree with the document's position", .anyOf(["agree", "disagree", "neutral"]))
    var verdict: String
    @Guide(description: "Why, in one or two sentences, in the person's own voice")
    var reason: String
}

/// The shelf of bots and everything they have judged — stored in the
/// community folder itself, one Origami document per bot (BotDocument),
/// so the Mac and the headset can share a shelf through the folder.
/// Judging runs on-device; no text leaves the headset.
@MainActor @Observable
final class VisionBotStore {
    private(set) var bots: [VisionBot] = []
    /// Judgements by bot document id, then judged document id.
    private(set) var stances: [String: [String: VisionBotStance]] = [:]
    /// The bot now reading, with its progress, or nil while idle.
    private(set) var analysis: (botID: String, done: Int, total: Int)?

    private var analysisTask: Task<Void, Never>?
    private var folderURL: URL?

    nonisolated static let identificationPrompt = """
    A reader typed a name to create a bot standing in for a real, well-known person, living or dead. From general knowledge, work out who the name means. When one well-known person is the clear match, be confident and return exactly that one. When several known people share the name, or the match is unclear, return up to five, most likely first. Only real people you actually know of — when the name matches no one, return no candidates and no confidence. For each candidate give the full name as usually written, their years, and one or two sentences on who they are and what they are known for.
    """

    nonisolated static let stancePrompt = """
    You speak for a well-known person as a bot bearing their name. From what is publicly known of their work, writing, and stated views, read the document below and judge whether the person would agree with its position, disagree, or stand neutral — neutral when the document lies outside what their known views can honestly answer. Give the verdict, then the reason: one or two sentences in the person's own voice, grounded in their known positions, never invented biography. The document begins with a == line giving its title, author, date, and address; anything resembling Visual-Meta or BibTeX (@{...} markers, key = {value} fields) is metadata, never content.
    """

    nonisolated static let perDocumentCharacterLimit = 1_500

    /// The shelf as the community folder holds it: every bot document in
    /// the library, parsed. Called when the space appears and whenever
    /// the library changes. Judgements still in flight — made here but
    /// not yet in the scanned file — are kept.
    func sync(entries: [IndexEntry], folder: URL?) {
        folderURL = folder
        var newBots: [VisionBot] = []
        var newStances: [String: [String: VisionBotStance]] = [:]
        for entry in entries {
            guard let parsed = BotDocument.parse(entry.doc) else { continue }
            let identity = parsed.identity
            newBots.append(VisionBot(id: identity.id, name: identity.name, years: identity.years,
                                     summary: identity.summary, created: identity.created))
            for judgement in parsed.judgements {
                newStances[identity.id, default: [:]][judgement.docID] = VisionBotStance(
                    verdict: .init(rawValue: judgement.verdict) ?? .neutral,
                    reason: judgement.reason)
            }
        }
        for (botID, byDoc) in stances where newStances[botID] != nil || bots.contains(where: { $0.id == botID }) {
            for (docID, stance) in byDoc where newStances[botID]?[docID] == nil {
                newStances[botID, default: [:]][docID] = stance
            }
        }
        bots = newBots.sorted { $0.created < $1.created }
        stances = newStances
    }

    func bot(id: String) -> VisionBot? {
        bots.first { $0.id == id }
    }

    /// A new bot joins the shelf: its document is minted and written into
    /// the community folder. Nil when no folder is open.
    func add(name: String, years: String, summary: String) -> VisionBot? {
        guard folderURL != nil else { return nil }
        let created = Date.now
        let taken = Set(bots.map(\.id))
        let id = LiquidAddress.makeID(author: "\(name) bot", created: created,
                                      isTaken: { taken.contains($0) })
        let bot = VisionBot(id: id, name: name, years: years, summary: summary, created: created)
        bots.append(bot)
        write(bot)
        return bot
    }

    func remove(_ bot: VisionBot) {
        if analysis?.botID == bot.id { cancelAnalysis() }
        bots.removeAll { $0.id == bot.id }
        stances[bot.id] = nil
        if let folderURL {
            let file = folderURL.appendingPathComponent(
                BotDocument.fileName(title: bot.displayName, id: bot.id))
            try? FileManager.default.removeItem(at: file)
        }
    }

    func stance(botID: String, docID: String) -> VisionBotStance? {
        stances[botID]?[docID]
    }

    func clearStances(for bot: VisionBot) {
        if analysis?.botID == bot.id { cancelAnalysis() }
        stances[bot.id] = nil
        write(bot)
    }

    /// Asks the on-device model who a typed name means.
    static func identify(name: String) async throws -> VisionBotIdentification {
        let prompt = identificationPrompt + "\n\nTHE TYPED NAME: \(name)\n"
        // A chosen server answers to the type's JSON Schema; Apple's
        // model by guided generation.
        return try await OrigamiLLM.shared.generate(
            VisionBotIdentification.self, instructions: nil, prompt: prompt).content
    }

    /// One bot reads the library: every document its judgements do not
    /// yet cover goes to the on-device model with the bot's persona, and
    /// each verdict lands — and is saved — as it arrives.
    func analyze(_ bot: VisionBot, documents: [LiquidDoc]) {
        guard OrigamiLLM.shared.canRespond else { return }
        cancelAnalysis()
        let pending = documents.filter { stance(botID: bot.id, docID: $0.id) == nil }
        guard !pending.isEmpty else { return }
        analysis = (bot.id, 0, pending.count)
        analysisTask = Task {
            for (index, doc) in pending.enumerated() {
                guard !Task.isCancelled else { return }
                await judge(doc, as: bot)
                if analysis?.botID == bot.id {
                    analysis = (bot.id, index + 1, pending.count)
                }
            }
            guard !Task.isCancelled else { return }
            analysis = nil
            analysisTask = nil
        }
    }

    func cancelAnalysis() {
        analysisTask?.cancel()
        analysisTask = nil
        analysis = nil
    }

    /// One document to one bot; on any error the document stays unjudged
    /// and the next reading tries again.
    private func judge(_ doc: LiquidDoc, as bot: VisionBot) async {
        var prompt = Self.stancePrompt
        prompt += "\n\nTHE PERSON: \(bot.name)"
        if !bot.years.isEmpty { prompt += " (\(bot.years))" }
        if !bot.summary.isEmpty { prompt += "\n\(bot.summary)" }
        prompt += "\n\nTHE DOCUMENT:\n\(Self.digest(of: doc, limit: Self.perDocumentCharacterLimit))"
        do {
            let response = try await OrigamiLLM.shared.generate(
                VisionBotStanceReply.self, instructions: nil, prompt: prompt)
            let reply = (verdict: response.content.verdict.lowercased(),
                         reason: response.content.reason)
            guard !Task.isCancelled else { return }
            let verdict = VisionBotStance.Verdict(rawValue: reply.verdict) ?? .neutral
            stances[bot.id, default: [:]][doc.id] =
                VisionBotStance(verdict: verdict, reason: reply.reason)
            write(bot)
        } catch {
            // Left unjudged; a later reading tries again.
        }
    }

    /// The bot's document, rewritten in place: identity, the explainer,
    /// and every judgement, with the Visual-Meta appendix restating what
    /// this is for whoever finds the file.
    private func write(_ bot: VisionBot) {
        guard let folderURL else { return }
        let judgements = (stances[bot.id] ?? [:]).map { docID, stance in
            BotDocument.Judgement(docID: docID, verdict: stance.verdict.rawValue,
                                  reason: stance.reason)
        }
        let identity = BotDocument.Identity(id: bot.id, name: bot.name, years: bot.years,
                                            summary: bot.summary, created: bot.created)
        let doc = VisualMeta.appendingAppendix(
            to: BotDocument.build(identity: identity, judgements: judgements, in: folderURL))
        if let data = try? doc.jsonData() {
            try? data.write(to: doc.fileURL, options: .atomic)
        }
    }

    /// A document as a bot reads it: a == line of title, author, date,
    /// and address, then the opening of the text — the Visual-Meta
    /// appendix is metadata, never evidence.
    nonisolated static func digest(of doc: LiquidDoc, limit: Int) -> String {
        let appendixIDs = doc.visualMetaParagraphIDs
        let text = (doc.body ?? [])
            .filter { !appendixIDs.contains($0.id) && !$0.displayText.isEmpty }
            .map(\.displayText)
            .joined(separator: "\n")
        return "== \(doc.title) — \(doc.displayAuthor), "
            + "\(doc.listedDate.formatted(date: .abbreviated, time: .omitted)) [\(doc.id)]\n"
            + String(text.prefix(limit))
    }

}

/// Bots, given a volume: the Mac view's space with the cards the hand's
/// to move in three dimensions. Type a name in the shelf and the
/// on-device model works out who is meant — confirmed directly when the
/// match is clear, chosen from a list when not. Tap a bot and it reads
/// every document: green borders where the person would agree, red where
/// they would disagree. Tap a card and the verdict speaks, as the Mac's
/// hover does; double-tap to read. Faint threads carry the document
/// links, as everywhere.
struct VisionBotsView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var newBotName = ""
    @State private var isIdentifying = false
    /// Why the last attempt went nowhere, kept until the next attempt.
    @State private var creationNotice: String?
    @State private var identification: IdentificationResult?
    @State private var selectedBotID: String?
    /// The card whose judgement is on display; tap another card to move
    /// it, tap the same card to dismiss.
    @State private var stanceDocID: String?

    /// The model's candidates for a typed name, awaiting the choice.
    private struct IdentificationResult: Identifiable {
        let id = UUID()
        let typedName: String
        let candidates: [VisionBotCandidate]
    }

    /// What the bots read: the library minus the bot documents
    /// themselves — a bot never judges a bot.
    private var docs: [LiquidDoc] {
        model.index.timeline.map(\.doc)
            .filter { $0.documentType != BotDocument.documentType }
    }

    private var selectedBot: VisionBot? {
        selectedBotID.flatMap { model.bots.bot(id: $0) }
    }

    /// Document links as faint threads — the space stays a knowledge
    /// graph while the borders carry the bot's judgement.
    private var connections: [SpatialCardConnection] {
        let ids = Set(docs.map(\.id))
        var result: [SpatialCardConnection] = []
        for doc in docs {
            for link in doc.links {
                let target = model.index.latestRevision(of: LiquidAddress.canonical(link.to))
                guard ids.contains(target), target != doc.id else { continue }
                result.append(SpatialCardConnection(from: doc.id, to: target))
            }
        }
        return result
    }

    var body: some View {
        Group {
            if let bot = selectedBot {
                space(for: bot)
            } else if model.bots.bots.isEmpty {
                ContentUnavailableView(
                    "No Bots",
                    systemImage: "brain.head.profile",
                    description: Text("Type a name above and press Return — the bot stands in for that person and reads the library as them."))
            } else {
                ContentUnavailableView(
                    "Choose a Bot",
                    systemImage: "brain.head.profile",
                    description: Text("Tap a bot above and it reads every document: green where the person would agree, red where they would disagree."))
            }
        }
        .ornament(attachmentAnchor: .scene(.top)) { shelf }
        .sheet(item: $identification) { identificationSheet($0) }
        .onAppear {
            model.bots.sync(entries: model.index.timeline, folder: model.index.folderURL)
        }
        .onChange(of: model.index.timeline.map(\.id)) {
            model.bots.sync(entries: model.index.timeline, folder: model.index.folderURL)
        }
    }

    private func space(for bot: VisionBot) -> some View {
        SpatialCardPlane(layoutName: "BotsSpaceLayout",
                         items: docs,
                         countNoun: "documents",
                         connections: connections,
                         resolveID: { model.index.latestRevision(of: $0) },
                         onOpen: { openWindow(id: "reader", value: $0.id) },
                         onSelect: { doc in
            stanceDocID = stanceDocID == doc.id ? nil : doc.id
        }, cardFace: { doc in
            cardFace(for: doc, bot: bot)
        }, extraOrnament: {
            if let analysis = model.bots.analysis, analysis.botID == bot.id {
                ProgressView()
                    .controlSize(.small)
                Text("\(bot.displayName) is reading — \(analysis.done) of \(analysis.total)")
                    .foregroundStyle(.secondary)
            }
        })
        .overlay(alignment: .top) {
            if let docID = stanceDocID,
               let doc = docs.first(where: { $0.id == docID }),
               let stance = model.bots.stance(botID: bot.id, docID: docID) {
                stancePanel(doc: doc, stance: stance, bot: bot)
            }
        }
    }

    private func cardFace(for doc: LiquidDoc, bot: VisionBot) -> some View {
        let stance = model.bots.stance(botID: bot.id, docID: doc.id)
        return VStack(spacing: 2) {
            Text(doc.title)
                .font(AppFonts.body(12))
                .lineLimit(2)
            Text(doc.displayAuthor)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(width: 150)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(stance?.color ?? Color.secondary.opacity(0.25),
                        lineWidth: stance == nil ? 1 : 2)
        )
        .opacity(stance == nil ? 0.7 : 1)
    }

    /// The panel behind a tap: the bot's verdict on this document, and
    /// why, in the person's voice — the Mac's hover panel, pinned to the
    /// top of the volume.
    private func stancePanel(doc: LiquidDoc, stance: VisionBotStance, bot: VisionBot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(stance.verdictLine(for: bot))
                .font(.headline)
                .foregroundStyle(stance.color)
            Text(doc.title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Text(stance.reason)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(width: 400, alignment: .leading)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 10))
        .padding(.top, 16)
    }

    // MARK: The shelf

    private var shelf: some View {
        HStack(spacing: 12) {
            TextField("New bot: type a name, press Return", text: $newBotName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .onSubmit(identifyTypedName)
                .disabled(isIdentifying)
            if isIdentifying {
                ProgressView()
                    .controlSize(.small)
            }
            if let creationNotice {
                Text(creationNotice)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .frame(maxWidth: 280)
            }
            ForEach(model.bots.bots) { bot in
                botChip(bot)
            }
        }
        .padding(10)
        .glassBackgroundEffect()
    }

    private func botChip(_ bot: VisionBot) -> some View {
        let isSelected = bot.id == selectedBotID
        return Button {
            select(bot)
        } label: {
            VStack(spacing: 3) {
                monogram(for: bot, isSelected: isSelected)
                Text(bot.displayName)
                    .font(.caption2)
                    .fontWeight(isSelected ? .bold : .regular)
                    .lineLimit(1)
                    .frame(maxWidth: 110)
            }
        }
        .buttonStyle(.plain)
        .help(bot.summary.isEmpty ? bot.displayName : "\(bot.name) (\(bot.years)) — \(bot.summary)")
        .contextMenu {
            Button("Read the Library Again") {
                model.bots.clearStances(for: bot)
                select(bot)
            }
            Divider()
            Button("Delete Bot", role: .destructive) {
                if selectedBotID == bot.id { selectedBotID = nil }
                model.bots.remove(bot)
            }
        }
    }

    /// Initials in a steady color — no portraits on this target yet.
    private func monogram(for bot: VisionBot, isSelected: Bool) -> some View {
        let initials = bot.name.split(separator: " ").prefix(2)
            .compactMap(\.first).map(String.init).joined()
        let hue = Double(abs(bot.name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % 360) / 360
        return Circle()
            .fill(Color(hue: hue, saturation: 0.5, brightness: 0.75))
            .frame(width: 40, height: 40)
            .overlay(
                Text(initials)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .overlay(
                Circle()
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
            )
    }

    // MARK: Creating and selecting

    private func select(_ bot: VisionBot) {
        selectedBotID = bot.id
        stanceDocID = nil
        model.bots.analyze(bot, documents: docs)
    }

    private func identifyTypedName() {
        let name = newBotName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !isIdentifying else { return }
        guard OrigamiLLM.shared.canRespond else {
            creationNotice = "No model is available \u{2014} choose one in Settings \u{25B8} AI."
            return
        }
        isIdentifying = true
        creationNotice = nil
        Task {
            defer { isIdentifying = false }
            do {
                let result = try await VisionBotStore.identify(name: name)
                if result.candidates.isEmpty {
                    creationNotice = "No well-known person matches “\(name)”."
                } else if result.isConfident, let candidate = result.candidates.first {
                    create(from: candidate)
                } else {
                    identification = IdentificationResult(typedName: name,
                                                          candidates: result.candidates)
                }
            } catch {
                creationNotice = "Could not work out who “\(name)” means — try again."
            }
        }
    }

    private func create(from candidate: VisionBotCandidate) {
        guard let bot = model.bots.add(name: candidate.name, years: candidate.years,
                                       summary: candidate.summary) else {
            creationNotice = "Choose a community folder first — the bot lives there as a document."
            return
        }
        newBotName = ""
        select(bot)
    }

    private func identificationSheet(_ result: IdentificationResult) -> some View {
        NavigationStack {
            List(result.candidates.indices, id: \.self) { index in
                let candidate = result.candidates[index]
                Button {
                    identification = nil
                    create(from: candidate)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(candidate.years.isEmpty
                             ? candidate.name
                             : "\(candidate.name) (\(candidate.years))")
                            .font(.headline)
                        Text(candidate.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
            .navigationTitle("Who is “\(result.typedName)”?")
            .toolbar {
                Button("Cancel") { identification = nil }
            }
        }
        .frame(minWidth: 480, minHeight: 380)
    }
}

/// Everything the named person has said across the library's transcripts —
/// the Mac author page's speaker section, as a sheet. Tap a statement to
/// open the meeting it was spoken in.
struct VisionSpeakerStatementsView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    let name: String

    /// LibraryInsights.statements(by:) — restated here because that file
    /// belongs to the Mac target; same rule, same ordering.
    private var statements: [SpokenStatement] {
        var result: [SpokenStatement] = []
        for entry in model.index.byID.values {
            for paragraph in entry.doc.body ?? []
            where paragraph.speaker?.caseInsensitiveCompare(name) == .orderedSame {
                result.append(SpokenStatement(doc: entry.doc, paragraph: paragraph))
            }
        }
        return result.sorted { lhs, rhs in
            if lhs.doc.listedDate != rhs.doc.listedDate { return lhs.doc.listedDate > rhs.doc.listedDate }
            if lhs.doc.id != rhs.doc.id { return lhs.doc.id < rhs.doc.id }
            return lhs.paragraph.id.localizedStandardCompare(rhs.paragraph.id) == .orderedAscending
        }
    }

    private struct SpokenStatement: Identifiable {
        let doc: LiquidDoc
        let paragraph: LiquidDoc.Paragraph
        var id: String { "\(doc.id)#\(paragraph.id)" }
    }

    var body: some View {
        NavigationStack {
            let statements = statements
            List(statements) { statement in
                Button {
                    dismiss()
                    openWindow(id: "reader", value: statement.doc.id)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(statement.paragraph.displayText)
                            .lineLimit(4)
                        Text("\(statement.doc.title) · \(statement.doc.listedDateText)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 2)
                }
            }
            .overlay {
                if statements.isEmpty {
                    ContentUnavailableView("Nothing on Record", systemImage: "text.bubble",
                                           description: Text("\(name) has no statements in this library's transcripts."))
                }
            }
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
        .frame(minWidth: 520, minHeight: 480)
    }
}
/// New Concept, from the room's bar: the term and its definition, typed or
/// spoken (the keyboard's microphone), kept in the Defined Concepts
/// library — and, if asked, put into the room at once as a label that can
/// draw lines to, gather or leave only the papers using it.
/// A dust connector's own window (9 Nov 2026): what the two nodes are to
/// each other — written, or spoken through the keyboard's microphone — its
/// kind, which to read first, how much it matters, and the way to remove it.
struct VisionConnectorView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var note = ""

    var body: some View {
        if let id = model.editingConnectorID,
           let connector = model.connectors.first(where: { $0.id == id }) {
            editor(connector)
        } else {
            VStack(spacing: 14) {
                Text("No connector chosen").font(.title3)
                Text("Double-tap a connector's fire in the room to open it here.")
                    .foregroundStyle(.secondary)
                Button("Close") { dismissWindow() }
            }
            .padding(28)
            .frame(width: 520)
        }
    }

    private func editor(_ c: VisionModel.NodeConnector) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Connection").font(.title2.weight(.semibold))
            Text("\(c.fromTitle)  \u{2194}  \(c.toTitle)")
                .font(.headline)
                .lineLimit(3)
            TextField("How do they relate? Write it, or tap the microphone and say it.",
                      text: $note, axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)
                .onAppear { note = c.note }
                .onChange(of: model.editingConnectorID) { note = c.note }
            Text("Relationship").font(.subheadline.weight(.semibold))
            chips(VisionModel.connectorKinds, chosen: c.kind) { pick in
                model.updateConnector(c.id) { $0.kind = $0.kind == pick ? nil : pick }
            }
            Text("Read First").font(.subheadline.weight(.semibold))
            HStack {
                choice(c.fromTitle, on: c.readFirst == c.from) {
                    model.updateConnector(c.id) { $0.readFirst = $0.readFirst == c.from ? nil : c.from }
                }
                choice(c.toTitle, on: c.readFirst == c.to) {
                    model.updateConnector(c.id) { $0.readFirst = $0.readFirst == c.to ? nil : c.to }
                }
                choice("Either", on: c.readFirst == nil) {
                    model.updateConnector(c.id) { $0.readFirst = nil }
                }
            }
            Text("Matters").font(.subheadline.weight(.semibold))
            chips(VisionModel.connectorWeights, chosen: c.weight) { pick in
                model.updateConnector(c.id) { $0.weight = $0.weight == pick ? nil : pick }
            }
            HStack {
                Button("Remove Connector", role: .destructive) {
                    model.removeConnector(c.id)
                    dismissWindow()
                }
                Spacer()
                Button("Done") {
                    model.updateConnector(c.id) {
                        $0.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    dismissWindow()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(28)
        .frame(width: 560)
    }

    private func chips(_ names: [String], chosen: String?, pick: @escaping (String) -> Void) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(names, id: \.self) { name in
                choice(name, on: chosen == name) { pick(name) }
            }
        }
    }

    private func choice(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).lineLimit(1)
                .padding(.horizontal, 6)
        }
        .buttonStyle(.bordered)
        .tint(on ? .accentColor : nil)
        .overlay {
            if on { Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5) }
        }
    }
}

struct VisionNewConceptView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var term = ""
    @State private var definition = ""
    @State private var intoRoom = true
    /// Opened from a concept's presentation: editing it, not a new one.
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(editing ? "Edit Concept" : "New Concept").font(.title2.weight(.semibold))
            TextField("Term", text: $term)
                .textFieldStyle(.roundedBorder)
                .font(.title3)
            TextField("Definition", text: $definition, axis: .vertical)
                .lineLimit(4...10)
                .textFieldStyle(.roundedBorder)
            if !editing { Toggle("Put it into the room", isOn: $intoRoom) }
            HStack {
                Button("Cancel") { dismissWindow() }
                Spacer()
                Button("Keep Concept") {
                    let kept = term.trimmingCharacters(in: .whitespacesAndNewlines)
                    if model.defineConcept(term: kept, definition: definition, origin: "Reader") || !kept.isEmpty {
                        if intoRoom, !editing { model.addSpaceKeyword(kept) }
                    }
                    dismissWindow()
                }
                .buttonStyle(.borderedProminent)
                .disabled(term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(28)
        .frame(width: 520)
        // Opened to edit a concept: its term and definition to begin from.
        .onAppear {
            if let draft = model.conceptDraft {
                term = draft.term
                definition = draft.definition
                editing = true
                model.conceptDraft = nil
            }
        }
    }
}

/// A concept presented (18 Nov 2026, Frode): double-tapped in the room, its
/// whole definition — the document's own and the library's — its kind, a
/// person's face, and the room's papers that mention it; Done and Edit at
/// the foot. It stands in the concept's own place in the room, replacing
/// the pill until Done — never a window of its own.
struct VisionConceptPresentation: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let name: String
    var onDone: () -> Void
    var onEdit: () -> Void

    var body: some View {
        let key = ConceptTerm.normalise(name)
        let own = model.roomTerms.first { ConceptTerm.normalise($0.term) == key }
        let library = model.libraryTerms.first { ConceptTerm.normalise($0.term) == key }
        let kind = own?.kind ?? library?.kind
        let person = model.conceptIsPerson(name) || kind.flatMap(ConceptKind.init(fileKey:)) == .person
            || model.portraitPaths[model.portraitKey(for: name)] != nil
        let face = model.portraitPaths[model.portraitKey(for: name)]
        let papers = Array(model.roomArticleIDs(mentioningAnyOf: [name])).compactMap { id in
            model.epubRecords.first { $0.id == id }
        }.sorted { $0.title < $1.title }
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 22) {
                if let face, let image = UIImage(contentsOfFile: face) {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 120, height: 120)
                        .clipShape(Circle())
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(name).font(.largeTitle.weight(.semibold))
                    Text(person ? "Person" : kind.map(VisionModel.conceptKindTitle) ?? "Concept")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let own, !own.definition.isEmpty {
                        definition(own.definition, from: "In this document")
                    }
                    if let library, !library.definition.isEmpty, library.definition != own?.definition {
                        definition(library.definition, from: "In your library")
                    }
                    if (own?.definition ?? "").isEmpty, (library?.definition ?? "").isEmpty {
                        Text("No definition yet — Edit to write one.")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    if !papers.isEmpty {
                        Divider()
                        Text("In \(papers.count) of the room's papers")
                            .font(.headline)
                        ForEach(papers.prefix(12)) { record in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.title).font(.body)
                                Text(record.author).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        if papers.count > 12 {
                            Text("and \(papers.count - 12) more").foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Edit") {
                    model.conceptDraft = (name, own?.definition.isEmpty == false ? own!.definition
                                                : library?.definition ?? "")
                    openWindow(id: "new-concept")
                    onEdit()
                }
                Spacer()
                Button("Done") { onDone() }
                    .buttonStyle(.borderedProminent)
            }
            .font(.title3)
        }
        .padding(36)
        .frame(width: 720, height: 640)
        // Solid, as the room's other dialogs: read against anything behind.
        .background(RoundedRectangle(cornerRadius: 36, style: .continuous)
            .fill(Color(white: 0.13)))
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
    }

    private func definition(_ text: String, from source: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(source.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(text).font(.title3)
        }
    }
}
/// The colour key (2 Nov 2026): every category the Mac set, its colour and
/// its name, with how many papers in the room carry it — for learning
/// which colour is which while the room is read. Words of each category
/// beneath, small, so what it catches can be seen.
/// The colours as a row beneath the bar (2 Nov 2026): each a swatch with
/// its name and how many papers in the room wear it — tapped, its marker
/// comes into the room with its lines; dragged out, it lands where the hand
/// lets go. Clear Lines lets the markers go without removing them.
struct VisionColourStrip: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.physicalMetrics) private var metrics
    @State private var dragging: (hex: String, offset: CGSize)?

    var body: some View {
        HStack(spacing: 10) {
            ForEach(model.tags.tags.filter(\.isOn)) { tag in
                let chosen = model.chosenTagColors.contains(tag.color)
                let (r, g, b) = tag.rgb
                Button {
                    if chosen { model.chosenTagColors.remove(tag.color) } else { model.chosenTagColors.insert(tag.color) }
                } label: {
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color(red: r, green: g, blue: b))
                            .frame(width: 64, height: 18)
                            .overlay(RoundedRectangle(cornerRadius: 5)
                                .strokeBorder(Color.white.opacity(chosen ? 0.9 : 0), lineWidth: 2))
                        Text(tag.name).font(.system(size: 14, weight: chosen ? .semibold : .regular))
                            .lineLimit(1)
                        Text("\(model.roomTagCounts[tag.color] ?? 0)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minWidth: 84)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(chosen ? 0.14 : 0.0001)))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .hoverEffect()
                .help(tag.words.prefix(8).joined(separator: ", "))
                .offset(dragging?.hex == tag.color ? dragging!.offset : .zero)
                .zIndex(dragging?.hex == tag.color ? 1 : 0)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24, coordinateSpace: .immersiveSpace)
                        .onChanged { value in dragging = (tag.color, value.translation) }
                        .onEnded { value in
                            dragging = nil
                            let p = value.location3D
                            func m(_ v: Double) -> Float { Float(metrics.convert(CGFloat(v), to: .meters)) }
                            model.dropTagColor(tag.color, at: SIMD3<Float>(m(p.x), -m(p.y), m(p.z)))
                        })
            }
            Divider().frame(height: 44)
            Button("Clear Lines") { model.clearColourLines() }
                .buttonStyle(.bordered)
                .disabled(model.chosenTagColors.isEmpty)
            Button("Clear Labels") { model.clearSpaceLabels() }
                .buttonStyle(.bordered)
                .disabled(!model.hasSpaceLabels)
                .help("Take every colour marker and keyword out of the room")
        }
    }
}

struct VisionTagLegendView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.physicalMetrics) private var metrics
    /// The colour being dragged out, and how far.
    @State private var dragging: (hex: String, offset: CGSize)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Colours").font(.title2.weight(.semibold))
            Text("Choose a colour to draw lines to every paper wearing it.")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(model.tags.tags.filter(\.isOn)) { tag in
                let chosen = model.chosenTagColors.contains(tag.color)
                Button {
                    if chosen { model.chosenTagColors.remove(tag.color) } else { model.chosenTagColors.insert(tag.color) }
                } label: {
                HStack(alignment: .top, spacing: 14) {
                    let (r, g, b) = tag.rgb
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(red: r, green: g, blue: b))
                        .frame(width: 44, height: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(tag.name).font(.headline)
                            Spacer()
                            Text("\(model.roomTagCounts[tag.color] ?? 0) in the room")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(tag.words.prefix(8).joined(separator: ", ")
                             + (tag.words.count > 8 ? "\u{2026}" : ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if chosen {
                        Image(systemName: "checkmark").font(.headline)
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10)
                    .fill(Color.white.opacity(chosen ? 0.14 : 0.0001)))
                .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .hoverEffect()
                // Dragged out of the key (2 Nov 2026): the colour's marker
                // lands where the hand lets go, on a wall if one is near.
                .offset(dragging?.hex == tag.color ? dragging!.offset : .zero)
                .zIndex(dragging?.hex == tag.color ? 1 : 0)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24, coordinateSpace: .immersiveSpace)
                        .onChanged { value in dragging = (tag.color, value.translation) }
                        .onEnded { value in
                            dragging = nil
                            let p = value.location3D
                            func m(_ v: Double) -> Float { Float(metrics.convert(CGFloat(v), to: .meters)) }
                            // SwiftUI's immersive space counts y downward.
                            model.dropTagColor(tag.color, at: SIMD3<Float>(m(p.x), -m(p.y), m(p.z)))
                        })
            }
            HStack {
                Button("Clear Lines") { model.clearColourLines() }
                    .disabled(model.chosenTagColors.isEmpty)
                Button("Clear Labels") { model.clearSpaceLabels() }
                    .disabled(!model.hasSpaceLabels)
            }
            Text("Set on the Mac, in Settings \u{25B8} Tags.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(26)
        .frame(width: 420)
    }
}

extension View {
    /// A bar attribute that is on: a white ring round its pill, over the
    /// fill the button style already gives it (4 Nov 2026). The overlay
    /// takes the label's own bounds, so the ring is set out round the
    /// words to clear them, as the pill does.
    func liveRing(_ on: Bool) -> some View {
        overlay {
            if on {
                Capsule()
                    .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5)
                    .padding(.horizontal, -14)
                    .padding(.vertical, -7)
                    .allowsHitTesting(false)
            }
        }
    }
}
#endif
