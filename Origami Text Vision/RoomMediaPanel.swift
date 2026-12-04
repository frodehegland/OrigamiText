//
//  RoomMediaPanel.swift
//  Origami Text Vision
//
//  Media panels (4 Dec 2026, Frode: "introduce panels for the different
//  media the EPUB can contain, so that there is an option for a panel for
//  images, one for 3D and so on"). A panel of one kind — Images, 3D
//  Objects, Videos or Sounds — shows that kind of media from every paper
//  standing in the room and every open reading, as tiles on its face, as
//  the reading's own media row does: a picture opens in its window, a 3D
//  object stands in the room beside its page (the reading opened first if
//  it is not), a video or a sound plays in its window. Tiles grow to fill
//  the panel and shrink as there are more; past the panel, it scrolls.
//

#if os(visionOS)
import SwiftUI

struct RoomMediaPanel: View {
    let frameID: String
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let frames = RoomFrames.shared
        if let frame = frames.frame(frameID) {
            let pieces = frames.media(kind: frame.kind)
            let size = CGSize(width: CGFloat(frame.width * RoomFrames.pointsPerMetre) * 0.94,
                              height: CGFloat(frame.height * RoomFrames.pointsPerMetre) * 0.9)
            Group {
                if pieces.isEmpty {
                    Text("No \(RoomFrame.title(of: frame.kind).lowercased()) in the papers here yet")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: size.width, height: size.height)
                } else {
                    let side = Self.tileSide(count: pieces.count, in: size)
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: side, maximum: side * 1.4), spacing: 18)],
                                  spacing: 18) {
                            ForEach(pieces) { piece in
                                tile(piece, side: side)
                            }
                        }
                        .padding(12)
                    }
                    .frame(width: size.width, height: size.height)
                }
            }
        }
    }

    /// A tile's side: the pieces spread to fill the panel, never smaller
    /// than can be pinched comfortably — the rest scrolls.
    private static func tileSide(count: Int, in size: CGSize) -> CGFloat {
        let area = size.width * size.height / CGFloat(max(count, 1))
        return min(max(area.squareRoot() * 0.8, 200), 560)
    }

    @ViewBuilder private func tile(_ piece: RoomFrames.MediaPiece, side: CGFloat) -> some View {
        let model = RoomFrames.shared.model
        let paper = model?.record(forDocID: piece.docID)?.title ?? model?.document(piece.docID)?.title ?? ""
        Button {
            open(piece)
        } label: {
            VStack(spacing: 8) {
                face(piece.media, side: side)
                    .frame(width: side, height: side * 0.72)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(alignment: .topLeading) {
                        if let badge = badge(piece.media) {
                            Text(badge)
                                .font(.system(size: 20, weight: .bold))
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .glassBackgroundEffect(in: Capsule())
                                .padding(10)
                        }
                    }
                Text(caption(piece.media).isEmpty ? paper : caption(piece.media))
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: side)
            }
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 12))
            .hoverEffect(.highlight)
        }
        .buttonStyle(.plain)
        .help(paper)
    }

    @ViewBuilder private func face(_ media: VisionModel.ReadingMedia, side: CGFloat) -> some View {
        switch media {
        case .picture(let asset):
            if let image = visionFigureImage(for: asset) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                placeholder("photo")
            }
        case .object(_, let paragraphID, let poster):
            let standing = RoomFrames.shared.model?.standingModels.contains(paragraphID) ?? false
            if let poster, let image = visionFigureImage(for: poster) {
                Image(uiImage: image).resizable().scaledToFit().grayscale(standing ? 1 : 0)
            } else {
                placeholder("cube")
            }
        case .film:
            placeholder("play.rectangle")
        case .sound:
            placeholder("waveform")
        case .dataset:
            placeholder("cube.transparent")
        }
    }

    private func placeholder(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 64))
            .foregroundStyle(.white.opacity(0.8))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.06))
    }

    private func badge(_ media: VisionModel.ReadingMedia) -> String? {
        switch media {
        case .object: "3D"
        case .picture(let asset):
            asset.linkURL.flatMap(YouTubeVideo.init(url:)).map { "\u{25B6} \($0.siteName)" }
                ?? (asset.linkURL.flatMap(DirectVideo.url(from:)) != nil ? "\u{25B6} Video" : nil)
        case .film: "\u{25B6}"
        case .sound: nil
        case .dataset(let figure, _): figure.rows.map { "\($0.formatted()) rows" }
        }
    }

    private func caption(_ media: VisionModel.ReadingMedia) -> String {
        switch media {
        case .picture(let asset): asset.alt ?? ""
        case .object(let figure, _, _): figure.alt
        case .film(_, let label), .sound(_, let label): label
        case .dataset(let figure, _): figure.title
        }
    }

    /// As the reading's own media row: a picture in its window, a 3D
    /// object out into the room (or home again), a video or sound played.
    private func open(_ piece: RoomFrames.MediaPiece) {
        guard let model = RoomFrames.shared.model else { return }
        switch piece.media {
        case .picture(let asset):
            if let url = asset.linkURL, let video = YouTubeVideo(url: url) {
                openWindow(id: "youtube", value: video)
            } else if let url = asset.linkURL, let file = DirectVideo.url(from: url) {
                openWindow(id: "media", value: file)
            } else {
                openWindow(id: "figure", value: VisionFigureTarget(docID: piece.docID, assetID: asset.id))
            }
        case .object(_, let paragraphID, _):
            if model.standingModels.contains(paragraphID) {
                model.modelReturn = paragraphID
                return
            }
            let pull = VisionModel.ModelPull(docID: piece.docID, paragraphID: paragraphID,
                                             travel: CGSize(width: 260, height: 0), released: true)
            if model.openDocIDs.contains(piece.docID) {
                model.modelPull = pull
            } else {
                // Its reading opened first: the object comes out of its page
                // once the page stands.
                model.roomReadingRequest = piece.docID
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    model.modelPull = pull
                }
            }
        case .film(let url, _), .sound(let url, _):
            openWindow(id: "media", value: url)
        case .dataset(_, let paragraphID):
            // Its cube in the room (4 Dec 2026).
            model.datasetRequest = .init(docID: piece.docID, paragraphID: paragraphID)
        }
    }
}
#endif
