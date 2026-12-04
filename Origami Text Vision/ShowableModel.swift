//
//  ShowableModel.swift
//  Origami Text Vision
//
//  A document's 3D object as the headset can stand it (3 Dec 2026, Frode:
//  "when adding a 3D object in macOS … that should be viewable on visionOS
//  and possible to drag into space"). USDZ and Reality files open as they
//  are. A .glb — what Author carries when the writer added one — RealityKit
//  does not read, so it is made into a USDZ for showing, off the main
//  actor, once per file (GLBModel, Author's converter): the book's own .glb
//  is never touched. Until the USDZ is made the object keeps its picture.
//

import Foundation

@MainActor
enum ShowableModel {
    /// The USDZ made for each .glb, by the .glb's own path.
    private static var made: [String: URL] = [:]
    private static var making: Set<String> = []
    private static var waiting: [String: [() -> Void]] = [:]

    static func isGLB(_ figure: LiquidDoc.SpatialFigure) -> Bool {
        figure.mediaType == "model/gltf-binary" || figure.path.lowercased().hasSuffix(".glb")
    }

    /// Whether the headset can stand this object at all: Apple's own
    /// formats, or a .glb it makes into one.
    static func canShow(_ figure: LiquidDoc.SpatialFigure) -> Bool {
        figure.isNativelyRenderable || isGLB(figure)
    }

    /// The book's own file for the object, when it is really there.
    static func file(for figure: LiquidDoc.SpatialFigure, in doc: LiquidDoc) -> URL? {
        let url = doc.fileURL.appendingPathComponent(figure.path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// What RealityKit opens for the object now — nil while a .glb's USDZ is
    /// still being made (asking starts it; `ready` runs once it is made).
    static func url(for figure: LiquidDoc.SpatialFigure, in doc: LiquidDoc,
                    ready: (() -> Void)? = nil) -> URL? {
        guard let file = file(for: figure, in: doc) else { return nil }
        if figure.isNativelyRenderable { return file }
        guard isGLB(figure) else { return nil }
        if let done = made[file.path] { return done }
        prepare(figure, in: doc, ready: ready)
        return nil
    }

    /// Makes a .glb's USDZ ahead of time — when its figure first shows in a
    /// reading — so a pull meets it ready.
    static func prepare(_ figure: LiquidDoc.SpatialFigure, in doc: LiquidDoc,
                        ready: (() -> Void)? = nil) {
        guard isGLB(figure), let file = file(for: figure, in: doc) else { return }
        let key = file.path
        if made[key] != nil { ready?(); return }
        if let ready { waiting[key, default: []].append(ready) }
        guard !making.contains(key) else { return }
        making.insert(key)
        // The size the writer stated, when they stated one, sets the scale.
        let extent = figure.statesRealWorldSize ? figure.extent : nil
        Task { @MainActor in
            let url = await Task.detached(priority: .userInitiated) { () -> URL? in
                guard let data = try? Data(contentsOf: file, options: .mappedIfSafe),
                      GLBModel.isGLB(data) else { return nil }
                return GLBModel.cachedUSDZ(for: data, extentInMetres: extent)
            }.value
            making.remove(key)
            let calls = waiting.removeValue(forKey: key) ?? []
            guard let url else { return }
            made[key] = url
            calls.forEach { $0() }
        }
    }
}
