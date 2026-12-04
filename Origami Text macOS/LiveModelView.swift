//
//  LiveModelView.swift
//  Origami Text (macOS)
//
//  A 3D model live in the reading (4 Dec 2026, Frode: "in origami text on
//  macos any 3d model needs to remain interactive and live"): RealityKit's
//  own view, turned by dragging, nearer or further by pinching — never a
//  still picture. USDZ and Reality files open as they are; a .glb, which no
//  Apple framework reads, is shown as the USDZ made from it (GLBModel,
//  Author's converter), made once per file off the main actor, the book's
//  own .glb untouched.
//

#if os(macOS)
import SwiftUI
import RealityKit
import AppKit

/// What RealityKit opens for a model file: the file, or a .glb's USDZ.
@MainActor
enum MacShowableModel {
    private static var made: [String: URL] = [:]

    static func isGLB(_ url: URL) -> Bool { url.pathExtension.lowercased() == "glb" }

    static func url(for file: URL, extent: [Double]?) async -> URL? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        guard isGLB(file) else { return file }
        if let done = made[file.path] { return done }
        let usdz = await Task.detached(priority: .userInitiated) { () -> URL? in
            guard let data = try? Data(contentsOf: file, options: .mappedIfSafe), GLBModel.isGLB(data) else { return nil }
            return GLBModel.cachedUSDZ(for: data, extentInMetres: extent)
        }.value
        if let usdz { made[file.path] = usdz }
        return usdz
    }
}

/// The model, live: centred, fitted to the view, lit, and turned by hand.
struct LiveModelView: View {
    let file: URL
    var upAxis: String = "Y"
    var extent: [Double]? = nil
    /// The model stands, live: over a page, its flat picture goes (4 Dec
    /// 2026, Frode: "remove the flat image when 3d image is live").
    var onLive: (() -> Void)? = nil
    @State private var failed = false
    @State private var loaded = false

    var body: some View {
        ZStack {
            RealityView { content in
                content.camera = .virtual
                let holder = Entity()
                content.add(holder)
                // Light from above-front and a softer fill, so a model with
                // no lights of its own is never a silhouette.
                let key = DirectionalLight()
                key.light.intensity = 3200
                key.look(at: .zero, from: [0.6, 1.2, 1.4], relativeTo: nil)
                content.add(key)
                let fill = DirectionalLight()
                fill.light.intensity = 1200
                fill.look(at: .zero, from: [-1.2, 0.4, -0.8], relativeTo: nil)
                content.add(fill)
                guard let url = await MacShowableModel.url(for: file, extent: extent),
                      let model = try? await Entity(contentsOf: url) else {
                    failed = true
                    return
                }
                if upAxis == "Z" {
                    model.transform.rotation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
                }
                holder.addChild(model)
                // Fitted: its largest side half a metre, its middle at the
                // centre the camera turns about.
                let bounds = holder.visualBounds(relativeTo: nil)
                let largest = max(bounds.extents.x, bounds.extents.y, bounds.extents.z)
                if largest > 1e-5 {
                    let scale = 0.5 / largest
                    holder.scale = .init(repeating: scale)
                    holder.position = -bounds.center * scale
                }
                content.cameraTarget = holder
                loaded = true
                onLive?()
            }
            .realityViewCameraControls(.orbit)
            if !loaded && !failed {
                ProgressView().controlSize(.small)
            }
            if failed {
                Label("This model could not be opened.", systemImage: "cube.transparent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .help("Drag to turn the model; pinch to bring it nearer")
    }
}

/// The layer over an EPUB page that holds its live models: measured from
/// the top as the page is, clipped to the page, and transparent to every
/// touch but those on a model.
final class ModelOverlayLayer: NSView {
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

/// A live model laid over an EPUB page: the page goes on scrolling under the
/// wheel, the model turns under a drag.
final class LiveModelOverlayView: NSHostingView<LiveModelView> {
    weak var page: NSView?

    override func scrollWheel(with event: NSEvent) {
        // The page scrolls, as it would over the picture.
        if let page { page.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }
}
#endif
