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
//  Alone in the room (8 Dec 2026, Frode: "close the document that spawned
//  it, so it is the only thing in the space"): opened, the stage takes the
//  reading's place and everything else steps aside — the reading, the
//  room, the toolbar (EPUBMapView's depthClearsRoom, through the cube's
//  clearing). Its grab row beneath, ✕ left and angle right, as a
//  reading's; closed, the reading comes back as it stood.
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
    /// The stage's angle, from its grab row: standing, leaning back like a
    /// drafting board, or lying flat — as a reading's.
    var pose: PanelPose = .upright
    /// How large the Overview and Page stand, from the two hands' air
    /// pinch (8 Dec 2026, Frode: "do not resize the elements in the
    /// panels, just make more or less space for them"): the panels round
    /// them keep their text's size and only grow or shrink to fit.
    var size: Float = 1
    /// Up to ten times (8 Dec 2026, Frode): the sentences, written at the
    /// strokes' size, need the view massive to be read.
    static let sizeRange: ClosedRange<Float> = 0.25...10
    /// What the depth shown is based on, and which the book has (9 Dec
    /// 2026, Frode): opened on Time when there is one; the settings
    /// panel's Based on switches, in place.
    private(set) var basis: DepthText.Basis = .time
    private(set) var bases: Set<DepthText.Basis> = []
    /// The controls panel ("Depth", sections, focus, spread, layers),
    /// shown only from Settings under the right column (8 Dec 2026).
    var settingsShown = false

    /// The root's name, which the room's clearing leaves standing.
    static let rootName = "depth.room"

    @ObservationIgnored private weak var model: VisionModel?
    @ObservationIgnored private weak var readerPanels: ReaderPanels?
    @ObservationIgnored private var tick: EventSubscription?
    @ObservationIgnored private let root: Entity = {
        let entity = Entity()
        entity.name = ReadingDepthRoom.rootName
        return entity
    }()
    @ObservationIgnored private var stage: Entity?
    /// What the size scales: the Overview, the Page, their inputs, the
    /// sentences and cards — not the panels round them.
    @ObservationIgnored private var content: Entity?
    /// The panels round the stage, placed for the size last applied.
    @ObservationIgnored private var panels: [String: Entity] = [:]
    @ObservationIgnored private var appliedSize: Float?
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
    @ObservationIgnored private var appliedPicks: [DepthElements.Pick]?
    /// The picked elements' sentences, written where their strokes were.
    @ObservationIgnored private var sentences: [Entity] = []
    /// The words whose strokes the sentences stand in place of.
    @ObservationIgnored private var replacedWords: Set<DepthElementSentences.WordKey> = []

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

    func open(_ docID: String, basis wanted: DepthText.Basis? = nil) {
        close()
        guard let model else { return }
        let records = DepthText.records(docID: docID, model: model)
        let available = Set(records.keys)
        // Unasked, the basis whose record places most of the text (10 Dec
        // 2026, Frode): a book can carry a near-empty time record of its own
        // beside a full who-is-talking one, and opened on time it stood flat.
        // Time on a tie.
        let fullest = records.max { a, b in
            (a.value.assignments.count, a.key == .time ? 1 : 0) < (b.value.assignments.count, b.key == .time ? 1 : 0)
        }?.key
        let chosen = wanted.flatMap { available.contains($0) ? $0 : nil } ?? fullest ?? .time
        guard let text = DepthText.read(docID: docID, model: model, basis: chosen) else { return }
        basis = chosen
        bases = available
        // Where the reading stands, taken now: it steps aside as Depth opens.
        if let page = readingPage(docID) { stagePlace = place(of: page) }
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

    /// Based on another kind (9 Dec 2026): the same stage, where it stands,
    /// at its size and angle, with the other record's layers.
    func switchBasis(to wanted: DepthText.Basis) {
        guard let docID, wanted != basis, bases.contains(wanted) else { return }
        let place = stagePlace, keptSize = size, keptPose = pose, keptSettings = settingsShown
        open(docID, basis: wanted)
        stagePlace = place
        size = keptSize
        pose = keptPose
        settingsShown = keptSettings
    }

    func close() {
        stage?.removeFromParent()
        stage = nil
        content = nil
        panels = [:]
        appliedSize = nil
        size = 1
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
        pose = .upright
        settingsShown = false
        heldPlace = nil
        pendingParagraph = nil
        appliedOverviewSpread = nil
        appliedPageSpread = nil
        appliedFocus = .none
        appliedVisibility = nil
        shownPassage = nil
        shownWord = nil
        appliedPicks = nil
        sentences = []
        replacedWords = []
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
        stagePlace = Transform(scale: stagePlace?.scale ?? .one,
                               rotation: facingHead(from: position) ?? stagePlace?.rotation
                               ?? simd_quatf(angle: 0, axis: [0, 1, 0]),
                               translation: position)
    }

    /// Whether Depth stands in the room, for the hands' gestures.
    var isShowing: Bool { docID != nil && stagePlace != nil }

    /// The two fists' carry (8 Dec 2026, Frode: "move it with two fist, as
    /// normal"): the stage goes with them.
    func carry(by delta: SIMD3<Float>) {
        stagePlace?.translation += delta
    }

    /// Two pinches in the air, as a cube's (CubeAirPinch): spreading the
    /// hands sizes the Overview about its centre — the panels round it
    /// keep their size and make room — turning them turns the stage about
    /// the upright.
    @ObservationIgnored private var heldPlace: Transform?
    @ObservationIgnored private var heldSize: Float?

    func airPinch(begin: Bool) {
        heldPlace = begin ? stagePlace : nil
        heldSize = begin ? size : nil
    }

    func airPinch(factor: Float, yaw: Float) {
        guard let held = heldPlace, let heldSize else { return }
        size = min(max(heldSize * factor, Self.sizeRange.lowerBound), Self.sizeRange.upperBound)
        stagePlace = Transform(scale: .one,
                               rotation: simd_quatf(angle: yaw, axis: [0, 1, 0]) * held.rotation,
                               translation: held.translation)
    }

    /// The grab row's angle: upright, a drafting board, flat, and back.
    func nextPose() {
        switch pose {
        case .upright: pose = .tilted
        case .tilted: pose = .flat
        case .flat: pose = .upright
        }
    }

    /// The lean the pose gives, about the stage's own x: its top away
    /// from the reader, as a reading's (45° tilted, 90° flat).
    private var lean: simd_quatf {
        let angle: Float = switch pose {
        case .upright: 0
        case .tilted: -.pi / 4
        case .flat: -.pi / 2
        }
        return simd_quatf(angle: angle, axis: [1, 0, 0])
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

    /// Where the reading stands, turned to the reader: the reading steps
    /// aside and Depth takes its place.
    private func place(of page: Entity) -> Transform {
        let position = page.position(relativeTo: nil)
        return Transform(scale: .one, rotation: facingHead(from: position) ?? page.orientation(relativeTo: nil),
                         translation: position)
    }

    /// With no reading to stand in for: a metre and a half before the
    /// reader, at eye height less a little.
    private func placeBeforeHead() -> Transform? {
        guard let head = readerPanels?.headPose() else { return nil }
        var ahead = head.forward
        ahead.y = 0
        guard simd_length(ahead) > 0.01 else { return nil }
        let position = head.position + simd_normalize(ahead) * 1.5 - SIMD3<Float>(0, 0.15, 0)
        return Transform(scale: .one, rotation: facingHead(from: position) ?? simd_quatf(angle: 0, axis: [0, 1, 0]),
                         translation: position)
    }

    // MARK: Each frame

    private func frame() {
        guard let docID, let text else { return }
        // The reading closed: Depth with it. (Only stepped aside while
        // Depth stands, it is still open.)
        guard model?.openDocIDs.contains(docID) == true else {
            close()
            return
        }
        if stagePlace == nil { stagePlace = placeBeforeHead() }
        guard let overview, let stagePlace else { return }

        let stage = self.stage ?? buildStage(text: text, overview: overview)
        var placed = stagePlace
        placed.rotation = stagePlace.rotation * lean
        stage.setTransformMatrix(placed.matrix, relativeTo: nil)
        guard let content else { return }
        if appliedSize != size {
            content.scale = SIMD3<Float>(repeating: size)
            placePanels()
            appliedSize = size
        }

        let animate = !isAdjustingSpread
        // The controls stand only while Settings asks for them.
        if controls?.isEnabled != settingsShown { controls?.isEnabled = settingsShown }

        // Page: opened, changed or closed.
        if section != page?.section.id {
            page?.root.removeFromParent()
            pageInput?.removeFromParent()
            page = nil
            pageInput = nil
            appliedPageSpread = nil
            if let section, text.sections.indices.contains(section) {
                let made = DepthPageRenderer(section: text.sections[section], text: text)
                content.addChild(made.root)
                page = made
                let input = Entity()
                input.components.set(ViewAttachmentComponent(rootView: DepthSurfaceInput(
                    size: [DepthPageRenderer.width, DepthPageRenderer.height], kind: .page)))
                input.position = [0, 0, 0.003]
                content.addChild(input)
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

        // Elements picked round the stage (8 Dec 2026, Frode: "replace the
        // non-text lines with the elements text and their sentences"): each
        // sentence an element stands in is written where its strokes were,
        // on its layer — those strokes taken out — only the element's
        // words coloured.
        let picks = DepthElements.shared.picks
        if picks != appliedPicks, let entities = overviewEntities {
            sentences.forEach { $0.removeFromParent() }
            let made = DepthElementSentences.make(picks: picks, text: text, layout: overview,
                                                  colour: { DepthElements.shared.colour(ofPart: $0) })
            // Any element called up: the lines at a fifth (8 Dec 2026, Frode).
            DepthOverviewRenderer.dim(!picks.isEmpty, entities: entities, text: text)
            if made.replaced != replacedWords {
                DepthOverviewRenderer.leaveOut(made.replaced, layout: overview, text: text,
                                               entities: entities, before: replacedWords)
                replacedWords = made.replaced
            }
            sentences = []
            for standing in made.standing {
                guard entities.layers.indices.contains(standing.layer),
                      let layer = entities.layers[standing.layer] else { continue }
                layer.addChild(standing.entity)
                sentences.append(standing.entity)
            }
            appliedPicks = picks
        }

        updatePassageCard(text: text, stage: content)
        updateWordCard(text: text, stage: content)
    }

    private func buildStage(text: DepthText, overview: DepthOverviewLayout) -> Entity {
        let stage = Entity()
        stage.name = "depth.stage"
        root.addChild(stage)
        self.stage = stage
        let content = Entity()
        content.name = "depth.content"
        stage.addChild(content)
        self.content = content

        let entities = DepthOverviewRenderer.make(overview, text: text)
        content.addChild(entities.root)
        overviewEntities = entities
        // Each layer titled in the space (8 Dec 2026, Frode): its name in
        // its colour just above the Overview's top edge, at its own depth —
        // spread apart along the edge so near and far never cover each
        // other. On the layer, so spread, focus and Show / Hide carry it.
        let titled = text.layers.filter { entities.layers.indices.contains($0.index) && entities.layers[$0.index] != nil }
        for (slot, layer) in titled.enumerated() {
            guard let entity = entities.layers[layer.index] else { continue }
            let title = Entity()
            title.name = "depth.layer.title"
            title.components.set(ViewAttachmentComponent(rootView: DepthLayerTitle(layer: layer)))
            let step = DepthOverviewLayout.width / Float(max(titled.count, 1))
            title.position = [-DepthOverviewLayout.width / 2 + step * (Float(slot) + 0.5),
                              DepthOverviewLayout.height / 2 + 0.014, 0.001]
            entity.addChild(title)
        }

        let input = Entity()
        input.components.set(ViewAttachmentComponent(rootView: DepthSurfaceInput(
            size: [DepthOverviewLayout.width, DepthOverviewLayout.height], kind: .overview)))
        input.position = [0, 0, 0.003]
        content.addChild(input)
        overviewInput = input

        func add(_ name: String, _ view: some View) -> Entity {
            let entity = Entity()
            entity.name = name
            entity.components.set(ViewAttachmentComponent(rootView: view))
            stage.addChild(entity)
            panels[name] = entity
            return entity
        }
        // The controls beyond the right-hand elements (8 Dec 2026).
        controls = add("depth.controls", DepthControlsPanel())
        // The AI Analysis's elements round the stage (DepthElements).
        for side in [DepthElementSide.left, .right, .top, .bottom] {
            _ = add("depth.elements.\(side.rawValue)", DepthElementsSidePanel(side: side))
        }
        // Edit right under the left column, Settings right under the right
        // (8 Dec 2026, Frode); Edit's choices open downwards from it.
        _ = add("depth.elements.edit", DepthElementsEditPanel())
        _ = add("depth.settings", DepthSettingsButton())
        // The grab row beneath it all, as under a reading (8 Dec 2026,
        // Frode): ✕ closes Depth and brings the reading back, the bar
        // carries the stage, the angle leans it.
        _ = add("depth.grab", DepthGrabRow())
        return stage
    }

    /// The panels round the Overview as it stands at its size: each keeps
    /// its own size (the side panels' frames follow the size themselves)
    /// and stands just beyond the Overview's edges.
    private func placePanels() {
        let gap: Float = 0.03
        let column = DepthElementsSidePanel.columnWidth
        let halfWidth = DepthOverviewLayout.width * size / 2
        let halfHeight = DepthOverviewLayout.height * size / 2
        let editHeight = Float(DepthElementsEditPanel.height) / 1360
        let places: [String: SIMD3<Float>] = [
            "depth.controls": [halfWidth + gap + column + 0.03 + 0.2, 0, 0.04],
            "depth.elements.Left": [-halfWidth - gap - column / 2, 0, 0.02],
            "depth.elements.Right": [halfWidth + gap + column / 2, 0, 0.02],
            "depth.elements.Top": [0, halfHeight + gap + DepthElementsSidePanel.topHeight / 2, 0.02],
            "depth.elements.Bottom": [0, -halfHeight - gap - DepthElementsSidePanel.bottomHeight / 2, 0.02],
            "depth.elements.edit": [-halfWidth - gap - column / 2, -halfHeight - 0.02 - editHeight / 2, 0.02],
            "depth.settings": [halfWidth + gap + column / 2, -halfHeight - 0.02 - DepthSettingsButton.height / 2, 0.02],
            "depth.grab": [0, -halfHeight - gap - DepthElementsSidePanel.bottomHeight - 0.05, 0.02],
        ]
        for (name, place) in places { panels[name]?.position = place }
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
