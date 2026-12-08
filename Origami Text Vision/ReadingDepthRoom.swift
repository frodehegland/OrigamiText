//
//  ReadingDepthRoom.swift
//  Origami Text Vision
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  Depth in the room (ReadingDepth.swift). Depth on the bar under a reading
//  stands its stage beside the reading, turned to the reader: the Overview
//  of the whole reading, or one section's Page, with its controls at the
//  stage's right. Pinch a stroke in the Overview for the passage's words;
//  pinch a word on the Page for its card. Either turns the reading there.
//  Gone with the reading.
//

#if os(visionOS)
import SwiftUI
import RealityKit
import UIKit

@MainActor @Observable
final class ReadingDepthRoom {
    static let shared = ReadingDepthRoom()

    /// Show, hide or show only, per layer.
    enum Visibility: String, CaseIterable, Identifiable {
        case shown = "Show"
        case hidden = "Hide"
        case only = "Only"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .shown: "eye"
            case .hidden: "eye.slash"
            case .only: "scope"
            }
        }
    }

    struct Passage: Equatable {
        let section: Int
        let paragraph: Int
        /// Overview-local metres.
        let point: SIMD2<Float>
    }

    struct WordPick: Equatable {
        let section: Int
        let word: Int
    }

    /// The reading whose Depth stands; nil, none.
    private(set) var docID: String?
    private(set) var text: DepthText?
    private(set) var overview: DepthOverviewLayout?
    private(set) var isLoading = false

    /// The section open on the Page; nil shows the Overview.
    var section: Int? {
        didSet {
            if section != oldValue {
                word = nil
                passage = nil
            }
        }
    }
    var spread: Float = 1
    /// True while a slider moves the spread: no easing.
    var isAdjustingSpread = false
    /// The depth in focus, in layer positions; nil, every layer at full strength.
    var focus: Float?
    var visibility: [Int: Visibility] = [:]
    var passage: Passage?
    var word: WordPick?

    @ObservationIgnored private weak var model: VisionModel?
    @ObservationIgnored private weak var readerPanels: ReaderPanels?
    @ObservationIgnored private var tick: EventSubscription?
    @ObservationIgnored private let root: Entity = {
        let entity = Entity()
        entity.name = "depth.room"
        return entity
    }()
    @ObservationIgnored private var stage: Entity?
    @ObservationIgnored private var stagePlace: Transform?
    @ObservationIgnored private var stageDragStart: SIMD3<Float>?
    @ObservationIgnored private var overviewEntities: DepthOverviewRenderer.Entities?
    @ObservationIgnored private var overviewInput: Entity?
    @ObservationIgnored private var controls: Entity?
    @ObservationIgnored private(set) var page: DepthPageRenderer?
    @ObservationIgnored private var pageInput: Entity?
    @ObservationIgnored private var passageCard: Entity?
    @ObservationIgnored private var wordCard: Entity?
    @ObservationIgnored private var pendingParagraph: Int?

    // What was last put into the entities, so a frame does only what changed.
    @ObservationIgnored private var appliedOverviewSpread: Float?
    @ObservationIgnored private var appliedPageSpread: Float?
    @ObservationIgnored private var appliedFocus: Float?? = .none
    @ObservationIgnored private var appliedVisibility: [Int: Visibility]?
    @ObservationIgnored private var shownPassage: Passage?
    @ObservationIgnored private var shownWord: WordPick?
    /// The Analysis elements shown in the depth (DepthElements), and what
    /// was drawn for them.
    @ObservationIgnored private var elementOverlays: [Entity] = []
    @ObservationIgnored private var appliedPicks: [DepthElements.Pick]?

    func install(in content: RealityViewContent, model: VisionModel, readerPanels: ReaderPanels) {
        self.model = model
        self.readerPanels = readerPanels
        root.removeFromParent()
        content.add(root)
        tick = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.frame() }
        }
    }

    // MARK: Open and close

    func isOpen(_ docID: String) -> Bool { self.docID == docID }

    func toggle(_ docID: String) {
        if self.docID == docID { close() } else { open(docID) }
    }

    func open(_ docID: String) {
        close()
        guard let model, let text = DepthText.read(docID: docID, model: model) else { return }
        self.docID = docID
        self.text = text
        DepthElements.shared.load(docID: docID, model: model)
        spread = text.suggestedSpread
        isLoading = true
        Task {
            let layout = await Task.detached(priority: .userInitiated) { DepthOverviewLayout(text: text) }.value
            guard self.docID == docID else { return }
            overview = layout
            isLoading = false
        }
    }

    func close() {
        stage?.removeFromParent()
        stage = nil
        stagePlace = nil
        overviewEntities = nil
        overviewInput = nil
        controls = nil
        page = nil
        pageInput = nil
        passageCard = nil
        wordCard = nil
        docID = nil
        text = nil
        overview = nil
        section = nil
        focus = nil
        visibility = [:]
        passage = nil
        word = nil
        pendingParagraph = nil
        appliedOverviewSpread = nil
        appliedPageSpread = nil
        appliedFocus = .none
        appliedVisibility = nil
        shownPassage = nil
        shownWord = nil
        elementOverlays = []
        appliedPicks = nil
        DepthElements.shared.reset()
    }

    // MARK: Layers

    func visibility(of layer: Int) -> Visibility { visibility[layer] ?? .shown }

    func setVisibility(_ mode: Visibility, of layer: Int) {
        visibility[layer] = mode == .shown ? nil : mode
    }

    /// With any layer set to Only, just those show; otherwise every layer not hidden.
    func isVisible(_ layer: Int) -> Bool {
        let mode = visibility(of: layer)
        return visibility.values.contains(.only) ? mode == .only : mode != .hidden
    }

    var focusRange: ClosedRange<Float> {
        guard let positions = text?.layers.map(\.position), let low = positions.min(),
              let high = positions.max(), low < high else { return -1...1 }
        return low...high
    }

    // MARK: Sections

    func openSection(_ index: Int, atParagraph paragraph: Int? = nil) {
        guard let count = text?.sections.count, (0..<count).contains(index) else { return }
        section = index
        pendingParagraph = paragraph
    }

    func stepSection(by offset: Int) {
        guard let count = text?.sections.count, count > 0 else { return }
        let current = section ?? (offset > 0 ? -1 : count)
        openSection(min(max(current + offset, 0), count - 1))
    }

    /// The reading turned to the paragraph and lit for three seconds, as
    /// Analysis does.
    func showInReading(section: Int, paragraph: Int) {
        guard let model, let docID, let text, text.sections.indices.contains(section),
              text.sections[section].paragraphs.indices.contains(paragraph) else { return }
        let id = text.sections[section].paragraphs[paragraph].id
        model.readerJump[docID] = id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.easeIn(duration: 0.25)) { model.placeFlash[docID] = id }
            try? await Task.sleep(for: .seconds(3))
            guard model.placeFlash[docID] == id else { return }
            withAnimation(.easeOut(duration: 0.6)) { model.placeFlash[docID] = nil }
        }
    }

    // MARK: Picking

    /// A pinch on the Overview, in its metres.
    func pickOverview(at point: SIMD2<Float>) {
        guard let band = overview?.paragraph(at: point) else { return }
        if passage?.section == band.section && passage?.paragraph == band.paragraph {
            passage = nil
        } else {
            passage = Passage(section: band.section, paragraph: band.paragraph, point: point)
        }
    }

    /// A pinch on the Page, in its metres.
    func pickPage(at point: SIMD2<Float>) {
        guard let page, let index = page.word(atLocal: point) else {
            word = nil
            return
        }
        word = word?.word == index ? nil : WordPick(section: page.section.id, word: index)
    }

    @ObservationIgnored private var scrollStart: Float?

    func scrollPage(by travel: Float, ended: Bool) {
        guard let page else { return }
        let start = scrollStart ?? page.scroll
        scrollStart = ended ? nil : start
        page.setScroll(start + travel)
        followWord()
    }

    // MARK: Moving the stage

    func dragStage(by travel: SIMD3<Float>, ended: Bool) {
        guard let stage else { return }
        let start = stageDragStart ?? stage.position(relativeTo: nil)
        stageDragStart = ended ? nil : start
        let position = start + travel
        stagePlace = Transform(scale: .one, rotation: facingHead(from: position) ?? stage.orientation(relativeTo: nil),
                               translation: position)
    }

    private func readingPage(_ docID: String) -> Entity? {
        guard let page = readerPanels?.page(docID: docID), page.isEnabled, page.scene != nil else { return nil }
        return page
    }

    /// Turned about the vertical only, so the text stays upright.
    private func facingHead(from position: SIMD3<Float>) -> simd_quatf? {
        guard let head = readerPanels?.headPose()?.position else { return nil }
        let toward = SIMD3<Float>(head.x - position.x, 0, head.z - position.z)
        guard simd_length(toward) > 0.01 else { return nil }
        let direction = simd_normalize(toward)
        return simd_quatf(angle: atan2(direction.x, direction.z), axis: [0, 1, 0])
    }

    /// To the reading's right, as wide again as the Overview, turned to the reader.
    private func firstPlace(beside page: Entity) -> Transform {
        let right = simd_normalize(page.convert(direction: [1, 0, 0], to: nil))
        let width = page.visualBounds(relativeTo: nil).extents.x
        let position = page.position(relativeTo: nil) + right * (width / 2 + DepthOverviewLayout.width / 2 + 0.12)
        return Transform(scale: .one, rotation: facingHead(from: position) ?? page.orientation(relativeTo: nil),
                         translation: position)
    }

    // MARK: Each frame

    private func frame() {
        guard let docID, let text else { return }
        guard let readingPage = readingPage(docID) else {
            // The reading put away: Depth with it.
            if model?.openDocIDs.contains(docID) != true { close() }
            return
        }
        guard let overview else { return }

        let stage = self.stage ?? buildStage(text: text, overview: overview)
        if stagePlace == nil { stagePlace = firstPlace(beside: readingPage) }
        if let stagePlace { stage.setTransformMatrix(stagePlace.matrix, relativeTo: nil) }

        let animate = !isAdjustingSpread

        // Page: opened, changed or closed.
        if section != page?.section.id {
            page?.root.removeFromParent()
            pageInput?.removeFromParent()
            page = nil
            pageInput = nil
            appliedPageSpread = nil
            if let section, text.sections.indices.contains(section) {
                let made = DepthPageRenderer(section: text.sections[section], text: text)
                stage.addChild(made.root)
                page = made
                let input = Entity()
                input.components.set(ViewAttachmentComponent(rootView: DepthSurfaceInput(
                    size: [DepthPageRenderer.width, DepthPageRenderer.height], kind: .page)))
                input.position = [0, 0, 0.003]
                stage.addChild(input)
                pageInput = input
                if let paragraph = pendingParagraph { made.scroll(toParagraph: paragraph) }
                pendingParagraph = nil
            }
            overviewEntities?.root.isEnabled = page == nil
            overviewInput?.isEnabled = page == nil
            appliedVisibility = nil
            appliedFocus = .none
        }

        // Overview.
        let visibilityChanged = appliedVisibility != visibility
        let focusChanged = appliedFocus != .some(focus)
        if let entities = overviewEntities, page == nil {
            let spreadChanged = appliedOverviewSpread != spread
            for layer in text.layers {
                guard let entity = entities.layers[layer.index] else { continue }
                if visibilityChanged { entity.isEnabled = isVisible(layer.index) }
                if focusChanged {
                    entity.components.set(OpacityComponent(opacity: DepthGeometry.opacity(for: layer, focus: focus)))
                }
                if spreadChanged {
                    var transform = entity.transform
                    transform.translation.z = DepthGeometry.z(for: layer, spread: spread)
                    if animate && appliedOverviewSpread != nil {
                        entity.move(to: transform, relativeTo: entity.parent, duration: 0.35, timingFunction: .easeInOut)
                    } else {
                        entity.transform = transform
                    }
                }
            }
            if spreadChanged {
                // The backing just behind the deepest layer.
                let deepest = text.layers.map { DepthGeometry.z(for: $0, spread: spread) }.min() ?? 0
                entities.root.findEntity(named: "depth.backing")?.position.z = min(deepest, 0) - 0.01
                appliedOverviewSpread = spread
            }
        }

        // Page.
        if let page {
            let spreadChanged = appliedPageSpread != spread
            if spreadChanged || visibilityChanged || focusChanged {
                page.apply(spread: spread, focus: focus, isVisible: isVisible,
                           animated: animate && spreadChanged && appliedPageSpread != nil)
                appliedPageSpread = spread
                followWord()
            }
        }
        appliedVisibility = visibility
        appliedFocus = .some(focus)

        // Elements picked round the stage: their words over their strokes.
        let picks = DepthElements.shared.picks
        if picks != appliedPicks, let entities = overviewEntities {
            elementOverlays.forEach { $0.removeFromParent() }
            elementOverlays = DepthElementOverlays.make(picks: picks, text: text, layout: overview,
                                                        layers: entities.layers,
                                                        colour: { DepthElements.shared.colour(ofPart: $0) })
            appliedPicks = picks
        }

        updatePassageCard(text: text, stage: stage)
        updateWordCard(text: text, stage: stage)
    }

    private func buildStage(text: DepthText, overview: DepthOverviewLayout) -> Entity {
        let stage = Entity()
        stage.name = "depth.stage"
        root.addChild(stage)
        self.stage = stage

        let entities = DepthOverviewRenderer.make(overview, text: text)
        stage.addChild(entities.root)
        overviewEntities = entities

        let input = Entity()
        input.components.set(ViewAttachmentComponent(rootView: DepthSurfaceInput(
            size: [DepthOverviewLayout.width, DepthOverviewLayout.height], kind: .overview)))
        input.position = [0, 0, 0.003]
        stage.addChild(input)
        overviewInput = input

        // The controls beyond the right-hand elements (8 Dec 2026).
        let gap: Float = 0.03
        let column = DepthElementsSidePanel.columnWidth
        let panel = Entity()
        panel.components.set(ViewAttachmentComponent(rootView: DepthControlsPanel()))
        panel.position = [DepthOverviewLayout.width / 2 + gap + column + 0.03 + 0.2, 0, 0.04]
        stage.addChild(panel)
        controls = panel

        // The AI Analysis's elements round the stage (DepthElements).
        let halfWidth = DepthOverviewLayout.width / 2
        let halfHeight = DepthOverviewLayout.height / 2
        let sides: [(DepthElementSide, SIMD3<Float>)] = [
            (.left, [-halfWidth - gap - column / 2, 0, 0.02]),
            (.right, [halfWidth + gap + column / 2, 0, 0.02]),
            (.top, [0, halfHeight + gap + DepthElementsSidePanel.topHeight / 2, 0.02]),
            (.bottom, [0, -halfHeight - gap - DepthElementsSidePanel.bottomHeight / 2, 0.02]),
        ]
        for (side, place) in sides {
            let entity = Entity()
            entity.name = "depth.elements.\(side.rawValue)"
            entity.components.set(ViewAttachmentComponent(rootView: DepthElementsSidePanel(side: side)))
            entity.position = place
            stage.addChild(entity)
        }
        // Edit, at the bottom left: beyond the left column, its foot level
        // with the bottom row's.
        let edit = Entity()
        edit.name = "depth.elements.edit"
        edit.components.set(ViewAttachmentComponent(rootView: DepthElementsEditPanel()))
        let editWidth = Float(DepthElementsEditPanel.width) / 1360
        let editHeight = Float(DepthElementsEditPanel.height) / 1360
        edit.position = [-halfWidth - gap - column - gap - editWidth / 2,
                         -halfHeight - gap - DepthElementsSidePanel.bottomHeight + editHeight / 2, 0.02]
        stage.addChild(edit)
        return stage
    }

    // MARK: Cards

    private func updatePassageCard(text: DepthText, stage: Entity) {
        guard passage != shownPassage else { return }
        passageCard?.removeFromParent()
        passageCard = nil
        shownPassage = passage
        guard let passage, page == nil, text.sections.indices.contains(passage.section) else { return }
        let card = Entity()
        card.components.set(ViewAttachmentComponent(rootView: DepthPassageCard(
            text: text, section: passage.section, paragraph: passage.paragraph)))
        let front = text.layers.map { DepthGeometry.z(for: $0, spread: spread) }.max() ?? 0
        let half = DepthOverviewLayout.height / 2
        card.position = [passage.point.x, min(max(passage.point.y, -half + 0.18), half - 0.18), max(front, 0) + 0.1]
        stage.addChild(card)
        passageCard = card
    }

    private func updateWordCard(text: DepthText, stage: Entity) {
        guard word != shownWord else { return }
        wordCard?.removeFromParent()
        wordCard = nil
        shownWord = word
        guard let word, let page, word.section == page.section.id else { return }
        let card = Entity()
        card.components.set(ViewAttachmentComponent(rootView: DepthWordCard(
            text: text, section: word.section, word: word.word)))
        stage.addChild(card)
        wordCard = card
        followWord()
    }

    /// The card above its word, just in front of the word's layer, as the page scrolls.
    private func followWord() {
        guard let card = wordCard, let word, let page, let text,
              let anchor = page.anchor(forWord: word.word) else { return }
        let layer = text.layers[page.section.words[word.word].layer]
        let y = min(max(anchor.y + 0.07, -DepthPageRenderer.height / 2), DepthPageRenderer.height / 2 + 0.1)
        card.position = [anchor.x, y, max(DepthGeometry.z(for: layer, spread: spread), 0) + 0.05]
    }
}
#endif
