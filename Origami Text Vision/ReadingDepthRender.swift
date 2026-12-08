//
//  ReadingDepthRender.swift
//  Origami Text Vision
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  Depth's surfaces drawn (ReadingDepth.swift). The Overview is one merged
//  unlit mesh per layer, so depth and focus touch a handful of entities, not
//  a hundred thousand words. The Page is a section typeset into tiles, one
//  texture per tile and layer, kept only around what is in view.
//

#if os(visionOS)
import CoreGraphics
import CoreText
import RealityKit
import UIKit

// MARK: - Overview

@MainActor
enum DepthOverviewRenderer {
    struct Entities {
        let root: Entity
        /// Layer entities by layer index; nil where a layer has no words.
        let layers: [Entity?]
    }

    static func make(_ layout: DepthOverviewLayout, text: DepthText) -> Entities {
        let root = Entity()
        root.name = "depth.overview"
        var layers: [Entity?] = []
        for layer in text.layers {
            let entity = strokes(layout.strokes[layer.index], height: layout.strokeHeight,
                                 color: layer.color, name: "depth.layer.\(layer.id)")
            if let entity { root.addChild(entity) }
            layers.append(entity)
        }
        if let ghosts = strokes(layout.ghosts, height: layout.ghostHeight, color: DepthGeometry.ghost, name: "depth.ghosts") {
            root.addChild(ghosts)
        }
        // A dark backing, so the strokes read against the room.
        var backing = UnlitMaterial(color: UIColor(white: 0.05, alpha: 1))
        backing.blending = .transparent(opacity: 0.45)
        let plate = ModelEntity(mesh: .generatePlane(width: DepthOverviewLayout.width + 0.06,
                                                     height: DepthOverviewLayout.height + 0.06, cornerRadius: 0.02),
                                materials: [backing])
        plate.name = "depth.backing"
        root.addChild(plate)
        return Entities(root: root, layers: layers)
    }

    /// A single mesh of flat quads; strokes give their top-left corners.
    static func strokes(_ rects: [DepthStroke], height: Float, color: CGColor, name: String) -> Entity? {
        guard let mesh = mesh(rects, height: height, name: name) else { return nil }
        var material = UnlitMaterial(color: UIColor(cgColor: color))
        material.blending = .transparent(opacity: .init(floatLiteral: Float(color.alpha)))
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.name = name
        entity.components.set(OpacityComponent(opacity: 1))
        return entity
    }

    /// The words' strokes (and ghosts) drawn again without `words` — the
    /// ones a sentence now stands in place of (DepthElementSentences) —
    /// touching only the layers whose words changed since `before`.
    static func leaveOut(_ words: Set<DepthElementSentences.WordKey>, layout: DepthOverviewLayout, text: DepthText,
                         entities: Entities, before: Set<DepthElementSentences.WordKey>) {
        let changed = words.symmetricDifference(before)
        let layers = Set(changed.compactMap { key -> Int? in
            guard text.sections.indices.contains(key.section),
                  text.sections[key.section].words.indices.contains(key.word) else { return nil }
            return text.sections[key.section].words[key.word].layer
        })
        var kept = Array(repeating: [DepthStroke](), count: text.layers.count)
        var ghosts: [DepthStroke] = []
        let ghostsChange = layers.contains { $0 != text.planeLayer }
        for (sectionIndex, section) in text.sections.enumerated() where layout.wordStrokes.indices.contains(sectionIndex) {
            let strokes = layout.wordStrokes[sectionIndex]
            for (index, word) in section.words.enumerated() where strokes.indices.contains(index) {
                let stroke = strokes[index]
                guard stroke.width > 0, layers.contains(word.layer) || (ghostsChange && word.layer != text.planeLayer),
                      !words.contains(.init(section: sectionIndex, word: index)) else { continue }
                if layers.contains(word.layer), kept.indices.contains(word.layer) { kept[word.layer].append(stroke) }
                if ghostsChange, word.layer != text.planeLayer {
                    ghosts.append(DepthStroke(x: stroke.x, y: stroke.y - layout.strokeHeight - layout.ghostHeight,
                                              width: stroke.width))
                }
            }
        }
        for layer in layers where entities.layers.indices.contains(layer) {
            guard let entity = entities.layers[layer] as? ModelEntity else { continue }
            entity.model?.mesh = mesh(kept[layer], height: layout.strokeHeight, name: entity.name) ?? empty
        }
        if ghostsChange, let entity = entities.root.findEntity(named: "depth.ghosts") as? ModelEntity {
            entity.model?.mesh = mesh(ghosts, height: layout.ghostHeight, name: entity.name) ?? empty
        }
    }

    /// The strokes (and ghosts) at full strength, or at a fifth while any
    /// element's sentences stand (8 Dec 2026, Frode: "when any element is
    /// called to appear the lines need to be 20% opaque only"). Set on the
    /// strokes' material, not the layer, so the words written on a layer
    /// keep their full strength.
    static func dim(_ faint: Bool, entities: Entities, text: DepthText) {
        let factor: Float = faint ? 0.2 : 1
        func apply(_ entity: Entity?, alpha: CGFloat) {
            guard let entity = entity as? ModelEntity,
                  var material = entity.model?.materials.first as? UnlitMaterial else { return }
            material.blending = .transparent(opacity: .init(floatLiteral: Float(alpha) * factor))
            entity.model?.materials = [material]
        }
        for layer in text.layers where entities.layers.indices.contains(layer.index) {
            apply(entities.layers[layer.index], alpha: layer.color.alpha)
        }
        apply(entities.root.findEntity(named: "depth.ghosts"), alpha: DepthGeometry.ghost.alpha)
    }

    /// A mesh with nothing to show, for a layer whose every word a sentence
    /// stands in place of.
    private static let empty = MeshResource.generatePlane(width: 0.0001, height: 0.0001)

    private static func mesh(_ rects: [DepthStroke], height: Float, name: String) -> MeshResource? {
        guard !rects.isEmpty else { return nil }
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity(rects.count * 4)
        indices.reserveCapacity(rects.count * 6)
        for rect in rects {
            let base = UInt32(positions.count)
            let left = rect.x, right = rect.x + rect.width
            let top = rect.y, bottom = rect.y - height
            positions.append([left, bottom, 0])
            positions.append([right, bottom, 0])
            positions.append([right, top, 0])
            positions.append([left, top, 0])
            indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }
}

// MARK: - Page

/// One layer of one tile, drawn. CGImage is immutable, so it may cross tasks.
private nonisolated struct DepthTileImage: @unchecked Sendable {
    let layer: Int
    let image: CGImage
}

/// One section to read: `root` clips → `content` scrolls → one entity per
/// layer (z from the spread, opacity from the focus) → a quad per tile.
@MainActor
final class DepthPageRenderer {
    let section: DepthSection
    let layers: [DepthLayer]
    let planeLayer: Int
    let layout: DepthPageLayout

    let root = Entity()
    let content = Entity()
    private let backing: ModelEntity
    /// Layer entities by layer index.
    private let layerEntities: [Entity]

    private(set) var scroll: Float = 0
    private var tiles: [Int: [ModelEntity]] = [:]
    private var pendingTiles: Set<Int> = []

    static let width = DepthPageLayout.surfaceWidth
    static let height = DepthPageLayout.viewportHeight

    var contentHeight: Float { Float(layout.contentHeight / DepthPageLayout.pixelsPerMeter) }
    var maxScroll: Float { max(0, contentHeight - Self.height) }

    init(section: DepthSection, text: DepthText) {
        self.section = section
        self.layers = text.layers
        self.planeLayer = text.planeLayer
        self.layout = DepthPageLayout(section: section)

        root.name = "depth.page"
        let depth = DepthGeometry.maxSpread + 0.1
        var clip = ClippingComponent(bounds: BoundingBox(min: [-Self.width / 2 - 0.02, -Self.height / 2, -depth],
                                                         max: [Self.width / 2 + 0.02, Self.height / 2, depth]))
        clip.featheredEdge = .init(symmetricEdgeInset: [0, 0.025, 0])
        clip.shouldClipChildren = true
        root.components.set(clip)

        var material = UnlitMaterial(color: UIColor(white: 0.05, alpha: 1))
        material.blending = .transparent(opacity: 0.55)
        backing = ModelEntity(mesh: .generatePlane(width: Self.width + 0.03, height: Self.height, cornerRadius: 0.02),
                              materials: [material])
        backing.name = "depth.page.backing"
        root.addChild(backing)

        root.addChild(content)
        layerEntities = text.layers.map { layer in
            let entity = Entity()
            entity.name = "depth.page.layer.\(layer.id)"
            entity.components.set(OpacityComponent(opacity: 1))
            return entity
        }
        for entity in layerEntities { content.addChild(entity) }
        setScroll(0)
    }

    // MARK: Depth and focus

    func apply(spread: Float, focus: Float?, isVisible: (Int) -> Bool, animated: Bool) {
        for layer in layers {
            let entity = layerEntities[layer.index]
            entity.isEnabled = isVisible(layer.index)
            entity.components.set(OpacityComponent(opacity: DepthGeometry.opacity(for: layer, focus: focus)))
            var transform = entity.transform
            transform.translation.z = DepthGeometry.z(for: layer, spread: spread)
            if animated {
                entity.move(to: transform, relativeTo: entity.parent, duration: 0.35, timingFunction: .easeInOut)
            } else {
                entity.transform = transform
            }
        }
        // The dark backing just behind the deepest layer.
        let deepest = layers.map { DepthGeometry.z(for: $0, spread: spread) }.min() ?? 0
        backing.position.z = min(deepest, 0) - 0.01
    }

    // MARK: Scrolling and tiles

    func setScroll(_ value: Float) {
        scroll = min(max(value, 0), maxScroll)
        content.position.y = Self.height / 2 + scroll
        updateTiles()
    }

    /// The paragraph's first line a little below the top.
    func scroll(toParagraph paragraph: Int) {
        guard let label = layout.marginLabels.first(where: { $0.paragraph == paragraph }) else { return }
        setScroll(Float(layout.lineTops[label.line] / DepthPageLayout.pixelsPerMeter) - 0.04)
    }

    private func wantedTiles() -> ClosedRange<Int>? {
        let tileHeight = DepthPageLayout.tileHeight
        let first = max(0, Int(floor(scroll / tileHeight)) - 1)
        let last = min(layout.tileCount - 1, Int(floor((scroll + Self.height) / tileHeight)) + 1)
        return first <= last ? first...last : nil
    }

    /// Tiles for what is in view and one each side; the rest let go.
    private func updateTiles() {
        guard let wanted = wantedTiles() else { return }
        for (index, entities) in tiles where !wanted.contains(index) {
            for entity in entities { entity.removeFromParent() }
            tiles[index] = nil
        }
        for index in wanted where tiles[index] == nil && !pendingTiles.contains(index) {
            buildTile(index)
        }
    }

    private func buildTile(_ index: Int) {
        pendingTiles.insert(index)
        let section = section
        let layers = layers
        let planeLayer = planeLayer
        let layout = layout
        Task {
            let images = await Task.detached(priority: .userInitiated) {
                layers.compactMap { layer in
                    Self.rasterise(section: section, layer: layer, planeLayer: planeLayer, layout: layout, tile: index)
                        .map { DepthTileImage(layer: layer.index, image: $0) }
                }
            }.value

            var quads: [(layer: Int, entity: ModelEntity)] = []
            for tile in images {
                guard let texture = try? await TextureResource(image: tile.image, options: .init(semantic: .color)) else { continue }
                var material = UnlitMaterial()
                material.color = .init(tint: .white, texture: .init(texture))
                material.blending = .transparent(opacity: .init(floatLiteral: 1))
                let quad = ModelEntity(mesh: .generatePlane(width: DepthPageLayout.surfaceWidth, height: DepthPageLayout.tileHeight),
                                       materials: [material])
                quad.position.y = -(Float(index) + 0.5) * DepthPageLayout.tileHeight
                quads.append((tile.layer, quad))
            }
            pendingTiles.remove(index)
            // Scrolled out of range while it was drawn: not wanted now.
            guard tiles[index] == nil, wantedTiles()?.contains(index) == true else { return }
            for quad in quads { layerEntities[quad.layer].addChild(quad.entity) }
            tiles[index] = quads.map(\.entity)
        }
    }

    // MARK: Where words are

    /// The word under a point in `root`'s metres.
    func word(atLocal point: SIMD2<Float>) -> Int? {
        let contentY = point.y - content.position.y
        let pixel = CGPoint(x: CGFloat(point.x + Self.width / 2) * DepthPageLayout.pixelsPerMeter,
                            y: CGFloat(-contentY) * DepthPageLayout.pixelsPerMeter)
        return layout.word(at: pixel)?.word
    }

    /// The top-centre of a word in `root`'s metres, on the text plane.
    func anchor(forWord index: Int) -> SIMD3<Float>? {
        guard let word = layout.words.first(where: { $0.word == index }) else { return nil }
        let x = Float((word.x + word.width / 2) / DepthPageLayout.pixelsPerMeter) - Self.width / 2
        let y = content.position.y - Float(layout.lineTops[word.line] / DepthPageLayout.pixelsPerMeter)
        return [x, y, 0]
    }

    // MARK: Drawing

    /// One layer of one tile, or nil when the layer has nothing there. The
    /// plane's layer also carries the addresses and the ghost marks.
    nonisolated static func rasterise(section: DepthSection, layer: DepthLayer, planeLayer: Int,
                                      layout: DepthPageLayout, tile: Int) -> CGImage? {
        let width = DepthPageLayout.tilePixelWidth
        let height = DepthPageLayout.tilePixelHeight
        let tileTop = CGFloat(tile * height)
        let lines = layout.lines(overlapping: tileTop...(tileTop + CGFloat(height)))
        let words = layout.words(onLines: lines)
        let isPlane = layer.index == planeLayer

        guard !lines.isEmpty, isPlane || words.contains(where: { section.words[$0.word].layer == layer.index }) else {
            return nil
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setShouldAntialias(true)
        context.setShouldSmoothFonts(false)

        /// A top-down pixel y in the section to Core Graphics' bottom-up y in this tile.
        func flip(_ y: CGFloat) -> CGFloat { CGFloat(height) - (y - tileTop) }

        let regular = DepthPageLayout.bodyFont()
        let bold = DepthPageLayout.bodyFont(bold: true)
        for placed in words {
            let word = section.words[placed.word]
            let baseline = layout.lineTops[placed.line] + DepthPageLayout.baselineOffset
            if word.layer == layer.index {
                let font = section.paragraphs[word.paragraph].isHeading ? bold : regular
                let line = DepthPageLayout.line(word.text, font: font, color: layer.color)
                context.textPosition = CGPoint(x: placed.x, y: flip(baseline))
                CTLineDraw(line, context)
            } else if isPlane {
                // A hairline on the plane under every word that stands off it.
                context.setFillColor(DepthGeometry.ghost)
                context.fill(CGRect(x: placed.x, y: flip(baseline + 5) - 1.5, width: placed.width, height: 1.5))
            }
        }

        if isPlane {
            let marginFont = DepthPageLayout.marginFont()
            for label in layout.marginLabels where lines.contains(label.line) {
                let line = DepthPageLayout.line(section.paragraphs[label.paragraph].address, font: marginFont,
                                                color: DepthGeometry.muted)
                let textWidth = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                let baseline = layout.lineTops[label.line] + DepthPageLayout.baselineOffset
                context.textPosition = CGPoint(x: DepthPageLayout.leftMargin - textWidth - DepthPageLayout.fontSize,
                                               y: flip(baseline))
                CTLineDraw(line, context)
            }
        }
        return context.makeImage()
    }
}
#endif
