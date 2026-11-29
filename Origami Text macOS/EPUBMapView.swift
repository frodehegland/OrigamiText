// THE HALLWAY VIEW — the visionOS timeline corridor, named 2026-08-25.
// Author's NodeImmersiveView engine with EPUBs as the nodes: articles
// front and centre, citations welded to their publication years' Z on
// a walkable time axis, Timeflow data diagrams flanking the corridor
// on the same axis, themed history written on the physical floor,
// readings and citation records opening in-situ, and the arms carrying
// the commands. (See ORIGAMI-TEXT-OVERVIEW.md ▸ The Hallway View.)
#if os(visionOS)
import SwiftUI
import RealityKit
import ARKit
import QuartzCore
import NaturalLanguage
// A note's voice: the microphone's words, for SpatialNotePanel.
import Speech
import AVFoundation

/// One node on the Map: a journal's article, a work it cites (standing
/// a level behind). Position mutates as the engine
/// moves the node, and selection gates the citation lines; visual
/// equality ignores both, so neither a drag nor a selection triggers
/// the rasterize-and-rebuild path.
struct EPUBMapItem: ItemProtocol {
    /// article: the journal's own EPUB. cited: a work an article cites,
    /// on the wall behind. citedDeep: the second rank — a work a
    /// selected citation itself cites, raised from the citation graph
    /// while the citation is selected and retired when it is not.
    enum Kind { case article, cited, citedDeep, concept }

    let id: String
    var title: String
    var author: String
    var kind: Kind = .article
    var position: SIMD3<Float>?
    /// The ids of the works this article cites — cited cards behind it,
    /// or fellow articles when the citation resolves inside the journal.
    var citedIDs: [String] = []
    /// Selected articles draw their citation lines.
    var isSelected = false
    /// A cited work every raised article cites (two or more raised):
    /// the common ground, and it reads green.
    var isShared = false
    /// Pinned articles stand first and wear the pin on their face.
    var isPinned = false
    /// Set Aside articles collapse to a half-faded title in the quiet
    /// row beneath the others.
    var isAside = false
    /// How many raised articles cite this work — drives card depth.
    var citationCount: Int = 1
    /// The paper's abstract, printed very small on the card's FRONT
    /// face only — fine print the reader walks toward to read.
    var abstract: String = ""
    /// Stamped with the current visionTheme at build time so a theme
    /// switch makes all items visually unequal — forcing a full card rebuild.
    var visionTheme: String = ""
    /// The place-holder standing in for a snapped-off card: barely
    /// there, only the title's first line, immobile and untappable.
    var isGhost = false
    /// The card opened to its abstract — asked for with the selected
    /// card's Abstract button, not by selection itself.
    var showsAbstract = false
    /// Standing in the Exhibition (9 Nov 2026): the card reads as an open
    /// one — full title, every author, its abstract — without being chosen,
    /// so the room's selection and citations are left as they were.
    var isExhibited = false
    /// A concept presented in its own place (18 Nov 2026, Frode): its
    /// whole definition stands where the pill stood until Done.
    var isPresented = false
    /// Snapped off the map with Lift: the card reads as a slightly
    /// extruded object, apart from the flat wall.
    var isLifted = false
    /// How long the document itself is, against the longest in the open
    /// journal: 0 for the shortest paper, 1 for the longest. The card's
    /// paper grows a little taller with it, so a thick paper looks like
    /// one from across the room — the real EPUB's body, not the card's
    /// own words. Nil for anything that is not a read document.
    /// (18 Sep 2026.)
    var lengthShare: Double?
    /// Size by Length (2 Nov 2026): how much larger or smaller the card
    /// stands for its paper's length — 1 while the bar's toggle is off.
    var sizeScale: Float = 1
    /// Relative Size's width (9 Nov 2026): a card of a longer paper is
    /// wider as well as larger, so its size reads in its width more than
    /// its height. 1 when Relative Size is off, and for every look but Cards.
    var widthScale: CGFloat = 1
    /// Retro's palette name, or nil (2 Nov 2026).
    var retro: String?
    /// Whether the bar's Colours is on (2 Nov 2026): a node shows its
    /// colours only then. A colour key's own marker always does.
    var showsColours = false
    /// The colours a node shows — none while Colours is off.
    var paintColours: [String] { showsColours || id.hasPrefix("tagline:") ? tagColors : [] }
    /// Two papers raised: a citation they do NOT share stands dimmed
    /// and out of reach, so the shared ones read at once. (29 Sep 2026.)
    var isFaded = false
    /// A cited work's gravest warning — Retracted, Withdrawn, Expression
    /// of Concern — worn on its card; nil for a sound work. Read from the
    /// record the Mac gathers (origami-cited-works.json).
    var warning: String?
    var warningIsAlarm = false
    /// What a volume's piece is, in small capitals over its title —
    /// FOREWORD, APPENDIX, PART — when it is not plainly an article.
    var pieceLabel: String?
    /// A picture the card wears, as an absolute file path: a paper's
    /// first figure as its thumbnail, or a gallery card's own image.
    var imagePath: String?
    /// Its cover (4 Nov 2026), as an absolute file path — the picture its
    /// writer's app made to know it by — or nil when the book gives none.
    var coverPath: String?
    /// The words of the cover the reader draws when there is no picture
    /// (4 Nov 2026): its key sentence, the Mac's model's choice — nil
    /// until chosen, when its first sentence stands in.
    var keySentence: String?
    var keySentenceByAI = false
    /// Where the paper stands in its series — "Vol 3 · 2022" — worn only
    /// once the card is chosen or open.
    var stamp: String?
    /// The paper's first sentence, worn small in serif on a card neither
    /// chosen nor open, so a paper says what it is about at a glance.
    var firstSentence: String?
    /// The paper's categories, as "#RRGGBB" colours — small rectangles on
    /// its face (2 Nov 2026).
    var tagColors: [String] = []
    /// The paper's authors with their faces, when the Mac knows any —
    /// worn in place of the byline (2 Nov 2026). Empty: the names alone.
    var authorFaces: [AuthorFace] = []
    /// Color Spheres: the paper stands as a sphere of its colours, its
    /// title beneath and nothing else (2 Nov 2026).
    var look: VisionModel.CardLook = .cards
    /// How far an open card stands forward of its place: 3 cm, or enough
    /// to stand its verbs and menus clear in front of every card near it
    /// (2 Nov 2026) — a gathered star, a Shape's forward rows.
    var openLift: Float = EPUBMapView.openCardLift
    /// Drawn in a look of its own — a sphere or a coloured title — rather
    /// than as a card: a paper standing, not set aside nor opened.
    var wearsLook: Bool {
        !look.isCard && kind == .article && !isAside && !isGhost && !showsAbstract && !isExhibited
    }
    struct AuthorFace: Hashable {
        var name: String
        var path: String?
    }
    /// The card is reached by a stance relation lit on another card: it
    /// wears the line's end — confirm and sever.
    var stanceMark: VisionModel.StanceMarkInfo?

    var isAttachmentsEnabled: Bool {
        // Concepts carry Focus/Hide; documents and citations carry
        // Lift / Put Back. Ghosts carry nothing.
        (isSelected && !isGhost && !isFaded
            && (kind == .concept || kind == .article
                || kind == .cited || kind == .citedDeep))
            || stanceMark != nil || isPresented
    }

    func isVisuallyEqual(to other: EPUBMapItem) -> Bool {
        // Selection is visual now — the selected card wears an ember
        // border — so a tap rebuilds the one card it touches (and the
        // one it left), never the room.
        id == other.id && title == other.title && author == other.author
            && kind == other.kind && isPinned == other.isPinned
            && isAside == other.isAside && isSelected == other.isSelected
            && isShared == other.isShared && citationCount == other.citationCount
            && abstract == other.abstract && visionTheme == other.visionTheme
            && isGhost == other.isGhost && showsAbstract == other.showsAbstract
            && isExhibited == other.isExhibited && isPresented == other.isPresented
            && isLifted == other.isLifted && lengthShare == other.lengthShare
            && widthScale == other.widthScale
            && isFaded == other.isFaded && warning == other.warning
            && pieceLabel == other.pieceLabel && imagePath == other.imagePath
            && coverPath == other.coverPath && keySentence == other.keySentence
            && keySentenceByAI == other.keySentenceByAI
            && stamp == other.stamp && firstSentence == other.firstSentence
            && tagColors == other.tagColors && authorFaces == other.authorFaces
            && look == other.look && openLift == other.openLift
            // Relative Size is not here: a card changes size in place,
            // eased by the tick (`MapCardTick.resize`), never rebuilt —
            // a rebuild blinks the room (4 Nov 2026).
            && retro == other.retro
            && showsColours == other.showsColours
            // The engine attaches a card's attachment only when it builds
            // the card, so a stance mark coming or going rebuilds it.
            && stanceMark == other.stanceMark
    }
}

/// The Map space: Author's engine, Origami's items.
struct EPUBMapView: View {
    @Environment(VisionModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    /// The Map's nodes: the open journal's records, seeded on a grid.
    /// The room is quiet by default — citations rise only for the
    /// raised article. Empty until a journal is opened from the panel.
    @State private var items: [EPUBMapItem] = []
    /// The chosen cards a layout has just placed (16 Nov 2026, Frode): an
    /// arrangement is one thing done, and then each card is the reader's
    /// to move alone — none carries the rest of the selection with it,
    /// until the selection itself next changes.
    @State private var arrangedFree: Set<String> = []
    /// Concepts just pulled off a card into the room (16 Nov 2026): they
    /// stand wherever they were let go, whatever Focus, Gather or Hide
    /// All Concepts would otherwise keep away, until the Concepts menu
    /// next shows or hides them all.
    @State private var pulledConceptIDs: Set<String> = []
    /// The ids of every chosen card, for `ArrangementRelease`.
    private var selectedIDSet: Set<String> { Set(items.lazy.filter(\.isSelected).map(\.id)) }

    /// Lift, take two (15 Sep evening): the lifted card is billboarded
    /// and moves free — no surface pose fighting the hand — with the
    /// very transparent ghost holding its place. Off sends every
    /// lifted card home (reload() below).
    private static let liftEnabled = true

    /// A snapped-off card: the held home its ghost stands at, and the
    /// surface pose (a quaternion's vector) once it rests on a wall or
    /// desk — nil while it floats. Persisted, so a card left on the
    /// wall is still there tomorrow.
    struct LiftedCard: Codable {
        var home: SIMD3<Float>
        var stuck: SIMD4<Float>?
        /// Whether it courts the room's surfaces — Stick on an open card
        /// (2 Nov 2026). A card carried off its plane by hand moves free
        /// and lands on nothing. Unset (cards lifted before): it sticks.
        var sticks: Bool? = nil
    }
    @State private var liftedCards: [String: LiftedCard] = EPUBMapView.loadLiftedCards()
    /// The cards opened to their abstracts by the Abstract button —
    /// selection alone shows the full title and authors now.
    @State private var abstractOpenIDs: Set<String> = []
    /// The desk the room offers as a landing surface, beside the wall.
    @State private var deskAnchor: AnchorEntity?

    private static let liftedCardsKey = "mapLiftedCards"

    private static func loadLiftedCards() -> [String: LiftedCard] {
        guard let data = UserDefaults.standard.data(forKey: liftedCardsKey),
              var cards = try? JSONDecoder().decode([String: LiftedCard].self, from: data)
        else { return [:] }
        // Knowledge objects stick to no real surface (18 Nov 2026, Frode):
        // a card stuck to a wall, a table or the floor before lets go,
        // standing upright where it lay.
        for id in cards.keys where cards[id]?.stuck != nil {
            cards[id]?.stuck = nil
            cards[id]?.sticks = false
        }
        return cards
    }

    private func saveLiftedCards() {
        guard let data = try? JSONEncoder().encode(liftedCards) else { return }
        UserDefaults.standard.set(data, forKey: Self.liftedCardsKey)
    }

    /// The articles whose citations stand on the wall — selection is
    /// additive and sticky, so several articles can hold their walls
    /// up at once. Deselecting an article retires its share.
    @State private var raisedArticleIDs: Set<String> = []

    /// The citations whose second ranks are raised — each rank's
    /// owner, kept while the selection walks into the ranks.
    @State private var deepParentIDs: Set<String> = []

    /// Per selected second-rank card: the visible cards whose works
    /// cite it, and the visible cards it cites — read from the
    /// citation graph at selection time.
    struct DeepLinks {
        var inbound: Set<String>
        var outbound: Set<String>
    }
    @State private var deepLinks: [String: DeepLinks] = [:]

    /// The Concepts ladder off the left forearm — Interatlas's levels,
    /// carrying the reader's macOS concepts.
    @State private var conceptLadder = ConceptLadder()
    /// An author's knowledge chandelier, hung from the room's ceiling.
    @State private var chandelier = ReadingChandelier()
    /// The Chandelier Sculpture's concepts, under each hanging paper.
    @State private var roomChandelier = RoomChandelierConcepts()
    @State private var faceTurner = CardFaceTurner()
    /// Every real surface in the room, for a lifted card to rest on.
    @State private var roomSurfaces = RoomSurfaces()
    /// Solid Spheres thrown: rubber balls in flight (9 Nov 2026).
    @State private var rubberBalls = RubberBalls()
    /// The one per-frame card sweep feeding the turner and the lines.
    @State private var cardTick = MapCardTick()

    /// True while the topic magnets stand in the hallway — the same
    /// twelve the Mac's Map names for this venue, toggled from the
    /// arm's Topics chip. Selecting one threads to its articles.
    @State private var topicSpaceMode = false
    /// The named topics, kept against their inputs' hash — reload runs
    /// on every tap, and the greedy naming need not run with it.
    @State private var topicNamesCache: (key: Int, names: [String])?
    /// True while concept cards are shown in the hallway — concepts
    /// join the items array in front of the article wall.
    @State private var conceptSpaceMode = false

    /// Where the fist has carried the whole space — applied to every
    /// seed so newly raised cards land in the moved space.
    @State private var spaceShift = SIMD3<Float>.zero

    /// The fist: close either hand to grab the whole space and carry
    /// it; open the hand to set it down.
    @State private var fistGrab = FistGrab()
    /// The carried space's give: each card's face springs after its place.
    @State private var spaceJelly = SpaceJelly()
    /// The chits a closed fist offers: what it should carry.
    @State private var fistChooser = FistChooser()
    /// How far in depth the fist may carry the citations or the papers
    /// before one would pass the other.
    @State private var fistDepth = FistDepthLimit()
    /// The journal's documents carried on their own, apart from the
    /// corridor — added to their seed so a reload keeps them there.
    @State private var documentsShift = SIMD3<Float>.zero

    /// The Timeflows standing along the corridor's own Z axis — every
    /// year's data point at the same depth as that year's citations.
    /// One to the walker's left, one to the right of the nodes, each
    /// answering its own arm chip.
    @State private var sankeyWallLeft = SankeyWall(sideOffset: -1.15)
    @State private var sankeyWallRight = SankeyWall(sideOffset: 1.15)

    /// Which Timeflows stand — toggled by the arm chips, remembered.
    @AppStorage("timeflowLeftShown") private var timeflowLeftShown = true
    @AppStorage("timeflowRightShown") private var timeflowRightShown = false
    /// The snap-to-wall option, per graph — set in each side's Time
    /// Data dialog.
    @AppStorage("graphSnapWallLeft") private var graphSnapWallLeft = false
    @AppStorage("graphSnapWallRight") private var graphSnapWallRight = false

    /// The physical floor put to work: what lies written along it —
    /// world history by default, or nothing. Chosen in Time Data.
    @AppStorage("visionTheme") private var visionThemeRaw = VisionTheme.light.rawValue
    // Hidden means hidden: a set-aside card leaves the room entirely —
    // never a small slip low on the floor. The old floor row's stored
    // toggle ("mapShowsSetAside") is retired; the right arm's Set Aside
    // chip and the Mac's lists still bring a card back.
    @AppStorage("floorShow") private var floorShowRaw = FloorShow.world.rawValue
    /// The middle lane's timeline — centre of the corridor.
    @AppStorage("floorShowMiddle") private var floorShowMiddleRaw = FloorShow.nothing.rawValue
    /// The right lane's timeline — the right arm's Time Data sets it.
    @AppStorage("floorShowRight") private var floorShowRightRaw = FloorShow.nothing.rawValue

    /// The theme the floor returns to when its arm chip toggles it
    /// back on.
    @AppStorage("floorShowLast") private var floorShowLastRaw = FloorShow.world.rawValue
    /// What the middle and right lanes showed before Timelines was
    /// turned away, so all three come back as they stood.
    @AppStorage("floorShowMiddleLast") private var floorShowMiddleLastRaw = FloorShow.hypertext.rawValue
    @AppStorage("floorShowRightLast") private var floorShowRightLastRaw = FloorShow.computing.rawValue
    /// Whether the front EPUBs stand in the room — Show's Documents.
    /// The citation walls they raised are Citations' family, and keep
    /// standing without them.
    @AppStorage("mapDocumentsShown") private var documentsShown = true

    /// The floor's writing, laid flat on the real ground under the
    /// corridor, each event at its year's exact depth.
    /// Two timelines share the floor: one lane each side of the
    /// corridor's centre, each arm's Time Data choosing its own.
    @State private var floorBandLeft = FloorBand(sideOffset: -0.75)
    @State private var floorBandMiddle = FloorBand(sideOffset: 0)
    @State private var floorBandRight = FloorBand(sideOffset: 0.75)
    /// Decade rules across the floor, graph to graph.
    @State private var floorDecadeLines = FloorDecadeLines()

    /// Readers opened in-situ: the full reading standing where its
    /// card stood, dragged anywhere by its handle bar — free of the
    /// timeline; an open book is in the hand, not on the shelf.
    @State private var readerPanels = ReaderPanels()
    /// Definitions moved aside off a reading (29 Nov 2026).
    @State private var asideCards = AsideCards()

    /// The reading view every open panel is showing — watched here, not
    /// used here: a panel's attachment keeps the size it was made at,
    /// so when Horizontal is chosen the panels must be measured again.
    @AppStorage("visionReaderMode") private var readerModeRaw = "scroll"
    @AppStorage("visionReaderMargin") private var readerMarginOn = false

    /// 3D figures pinched out of their pages and standing in the room.
    @State private var spatialModels = SpatialModels()

    /// Faint purple lines from each open panel to the hallway cards it
    /// cites — visible in hallway mode, hidden on the Reading Desk.
    @State private var citationLines = CitationLineManager()
    /// Transpoint: a reading's cited works standing behind it, and the
    /// lines from its citing passages.
    @State private var transpoint = TranspointLayer()
    /// The reading view Transpoint stepped away from — its lines need
    /// the native page, whose passages can say where they stand.
    @State private var modeBeforeTranspoint: String?
    /// Per-document colored lines to shared citations (3+ selected).
    @State private var selectedCitationLines = SelectedCitationLines()
    /// Blue lines from each concept card to the articles it was extracted from.
    @State private var conceptConnectionLines = ConceptConnectionLines()
    /// Amber lines from each selected citation card to the deep works it cites.
    @State private var citedToDeepLines = CitedToDeepLines()
    /// Drop to Relate: the line and panel between two papers brought
    /// together (8 Nov 2026).
    @State private var relateLines = RelateLines()
    /// Dust connectors (9 Nov 2026): the summoning, the dust, the fire.
    @State private var twoHandPinch = TwoHandPinch()
    @State private var dustSeed = DustSeed()
    /// The puff a concept leaves when thrown to the floor (15 Nov 2026).
    @State private var smokePuffs = SmokePuffs()
    @State private var connectorSpindles = ConnectorSpindles()


    /// Sankey widths or a traditional line graph — the reader's
    /// choice, offered in the Time Data window.
    @AppStorage("timeSpreadStyle") private var timeSpreadStyleRaw =
        TimeSpreadStyle.sankey.rawValue

    /// Lanes apart, or every data set overlaid in one field.
    @AppStorage("timeSpreadLayout") private var timeSpreadLayoutRaw =
        TimeSpreadLayout.lanes.rawValue

    /// The raised wall's year span, kept when the wall builds — the
    /// Sankey shares it, so the diagram and the citations agree on
    /// where every year stands.
    @State private var citedYearRange: (newest: Int, oldest: Int)?

    /// Each citation's timeline depth — the Z its year earns. A drag
    /// slides a citation in X and Y, but its Z settles back here, so
    /// the corridor stays a truthful timeline.
    @State private var citedTimelineZ: [String: Float] = [:]
    /// EXPERIMENT — journal cards hold their publication year's depth:
    /// each article's Z, newest nearest, oldest deepest, same convention
    /// as the cited works. Drags move a card freely on its year's plane
    /// but never off it. Remove this table (and its two uses) to return
    /// to free movement.
    @State private var articleYearZ: [String: Float] = [:]

    /// What the references told us about each citation beyond its face
    /// — the abstract and the DOI, for the double-tap card and its
    /// Acquire button.
    struct CitedFacts {
        var abstract: String?
        var doi: String?
    }
    @State private var citedFacts: [String: CitedFacts] = [:]

    /// Where the reader has placed each card — persisted to disk so
    /// positions survive app restarts.
    @State private var placed: [String: SIMD3<Float>] = EPUBMapLayoutStore.load()

    /// The last shared-layout write this room has adopted — the flat
    /// maps on the Mac and iPad key their X/Y by the book's
    /// community-file identity, overlaid here onto the room's own ids.
    @State private var sharedLayoutAdoptedAt: Date = .distantPast

    /// How the cited papers occupy their space. Each axis is a mapping,
    /// built to become user-configurable (the controls are coming): XY
    /// is the virtual rectangle for now, and Z carries meaning — by
    /// default the date, the newest citations standing nearest.
    struct CitedSpace {
        enum ZMapping { case flat, date }

        /// Top-centre of the wall, at its NEAREST plane.
        var origin = SIMD3<Float>(0.0, 1.95, -1.6)
        var columnSpacing: Float = 0.24
        var rowSpacing: Float = 0.14
        /// How far behind the newest the oldest citation stands. Pinch
        /// out on the Map to stretch it, pinch in to gather it back.
        var depth: Float = 1.0
        var zMapping: ZMapping = .date

        /// What the pinch steps through: one pinch, one step of the
        /// factor, held inside walking range. A pinch out stretches to
        /// twice the depth the step used to give, and the corridor runs
        /// twice as deep.
        static let depthRange: ClosedRange<Float> = 0.4...12.0
        static let depthStep: Float = 2.8
        /// At this depth (the default) the wall stands at full height;
        /// past it the rows squeeze toward walking height.
        static let referenceDepth: Float = 1.0
        /// Where the squeezed rows gather — the band the reader walks
        /// through when the spread becomes a corridor.
        static let walkHeight: Float = 1.5

        /// How much of the wall's height survives at this depth: all
        /// of it while the wall is near, squeezing as the spread
        /// stretches — the bottom rows lift, the top rows lower, and Z
        /// keeps them apart where Y no longer does.
        var heightSqueeze: Float {
            max(0.22, min(1.0, Self.referenceDepth / depth))
        }

        /// The y for a row: the full wall when near, gathered toward
        /// walking height as the spread deepens into the room.
        func y(row: Int, rowCount: Int) -> Float {
            let mid = Float(max(rowCount, 1) - 1) / 2
            let fullCenter = origin.y - mid * rowSpacing
            let squeeze = heightSqueeze
            let center = fullCenter + (Self.walkHeight - fullCenter) * (1 - squeeze)
            return center + (mid - Float(row)) * rowSpacing * squeeze
        }

        /// The z for a work, given where its date falls in the span —
        /// 0 is the newest (nearest), 1 the oldest (deepest). Works
        /// without a date stand at the far plane.
        func z(agePlace: Float?) -> Float {
            switch zMapping {
            case .flat:
                return origin.z
            case .date:
                return origin.z - (agePlace ?? 1.0) * depth
            }
        }
    }

    /// The cited wall's configuration. The Z distance is the reader's:
    /// pinch out on the Map to stretch the time-spread deeper into the
    /// room, pinch in to gather it back to a wall.
    @State private var citedSpace = CitedSpace()

    /// Align to Room's detected wall — read when the chip is tapped.
    @State private var roomWallAnchor: AnchorEntity?

    /// The chosen depth, kept across sessions.
    @AppStorage("citedSpaceDepth") private var citedDepthSetting = 1.0
    /// The pinch's final step: the spread pressed fully flat, every
    /// citation at the wall's own plane. Kept across sessions too.
    @AppStorage("citedSpaceFlat") private var citedSpaceFlat = false

    /// The open journal's records as nodes — arranged positions where
    /// the reader has made them, the grid for the rest — and, a level
    /// behind them, every work the articles cite. A citation that
    /// resolves to a fellow article in the journal connects to that
    /// card instead of raising a ghost. Articles open in a reader
    /// window stay off the Map until their window closes.
    /// Overlays the X and Y laid out on a Mac or iPad flat map onto this
    /// room's cards — matched by the book's community-file identity
    /// (EPUBRecord.folder), since internal ids differ between devices.
    /// Each card keeps its local Z; the year reclaims an article's depth
    /// regardless. Runs once per newer shared write.
    private func adoptSharedLayout(for records: [EPUBRecord]) {
        let state = EPUBMapSharedLayout.load(community: model.index.folderURL)
        guard state.modified > sharedLayoutAdoptedAt else { return }
        sharedLayoutAdoptedAt = state.modified
        for record in records {
            // An article shares its volume's folder, so it has no place
            // of its own in the shared layout.
            guard BoundVolume.split(articleDocID: record.id) == nil,
                  let point = state.positions[record.folder] else { continue }
            let z = placed[record.id]?.z ?? -1.2
            placed[record.id] = SIMD3<Float>(Float(point.x), Float(point.y), z)
        }
    }

    /// id → community-file identity, the shared layout's keys.
    private var sharedKeyByID: [String: String] {
        Dictionary(model.epubRecords.map { ($0.id, $0.folder) },
                   uniquingKeysWith: { first, _ in first })
    }

    private func journalItems(venue: String) -> [EPUBMapItem] {
        let records = model.records(inVenue: venue)
        adoptSharedLayout(for: records)
        // The floats travel in the same sidecars the highlights do.
        model.adoptFloats(for: records)
        let inJournal = Set(records.map(\.id))
        // The Library room: the whole shelf, its citations read through
        // the master list.
        let isLibrary = venue == VisionModel.libraryVenue
        let shelf = Transpoint.Shelf(records: records)

        // The cited works, deduplicated across the whole journal, each
        // with its year — the Z axis reads it.
        struct CitedWork {
            let id: String
            let title: String
            let author: String
            let year: Int?
        }
        var citedWorks: [CitedWork] = []
        var citedIDByKey: [String: String] = [:]
        var citedIDsByArticle: [String: [String]] = [:]
        var facts: [String: CitedFacts] = [:]
        // Each paper's own abstract, read from under its Abstract
        // heading — the fine print on the card's front face.
        var abstractByArticle: [String: String] = [:]
        // And each paper's length, in words of its own body — the same
        // walk, so a long journal costs nothing extra for it.
        var wordsByArticle: [String: Int] = [:]
        // And each paper's first sentence — the face of a closed card.
        var firstSentenceByArticle: [String: String] = [:]
        for record in records {
            guard let doc = model.document(record.id) else { continue }
            if let sentence = Self.firstSentence(of: doc, title: record.title) {
                firstSentenceByArticle[record.id] = sentence
            }
            // The document's whole length, counted on its own: the
            // abstract walk below stops the moment the abstract ends,
            // so it can say nothing about the paper's size.
            wordsByArticle[record.id] = (doc.body ?? []).reduce(0) {
                $0 + $1.text.split(whereSeparator: \.isWhitespace).count
            }
            var collecting = false
            var abstractParts: [String] = []
            for paragraph in doc.body ?? [] {
                if paragraph.heading != nil {
                    if collecting { break }
                    collecting = paragraph.text
                        .trimmingCharacters(in: .whitespaces)
                        .lowercased() == "abstract"
                } else if collecting {
                    let text = paragraph.text
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    // The abstract ENDS at the paper's apparatus: an
                    // ACM paper prints CCS Concepts, its keywords and
                    // its reference format as plain paragraphs under
                    // the same heading, and a card that swept them in
                    // read as a form rather than an argument.
                    if Self.endsTheAbstract(text) { break }
                    if !text.isEmpty { abstractParts.append(text) }
                }
            }
            if !abstractParts.isEmpty {
                abstractByArticle[record.id] = abstractParts.joined(separator: "\n\n")
            } else if let abstract = doc.abstract?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                      !abstract.isEmpty {
                // No Abstract heading in the body: the document's own
                // front-matter abstract, as the importer read it.
                abstractByArticle[record.id] = abstract
            }
            var cited: [String] = []
            for reference in doc.references {
                let fields = BibTeXParser.first(reference.bibtex)?.fields ?? [:]
                // A citation naming a fellow article by address connects
                // to the real card.
                if let address = fields["vm-id"] ?? fields["origami-id"] {
                    let target = String(address.split(separator: "#").first ?? "")
                    if inJournal.contains(target), target != record.id {
                        cited.append(target)
                        continue
                    }
                }
                var title = fields["title"].map(BibTeXParser.displayText) ?? reference.citedAs ?? ""
                guard !title.isEmpty else { continue }
                var author = fields["author"].map(BibTeXParser.displayText) ?? ""
                var year = fields["year"].flatMap {
                    Int($0.filter(\.isNumber).prefix(4))
                }
                var key = (title + "|" + author).lowercased()
                    .replacingOccurrences(of: " ", with: "")
                var doi = fields["doi"]?.lowercased()
                // The Library room reads every citation through the Mac's
                // master list (origami-cited-works.json): a work is one
                // card however many papers cite it, and however each
                // wrote it — keyed by its DOI (found by its title when the
                // citing paper gave none) or its folded title, and
                // wearing its registry's title, authors and year. A cited
                // work on the shelf is its own paper's card.
                if isLibrary {
                    let given = ReferenceStatus.cleanDOI(fields["doi"])
                    let known = ReferenceStatus.sharedWork(doi: given, title: title)
                    let canonical = given ?? known?.doi
                    if let owned = canonical.flatMap(shelf.record(forDOI:))
                        ?? shelf.record(forTitle: known?.title ?? title),
                       owned.id != record.id, inJournal.contains(owned.id) {
                        cited.append(owned.id)
                        continue
                    }
                    if let shared = ReferenceStatus.sharedKey(doi: canonical, title: title) {
                        key = shared
                    }
                    title = known?.title ?? title
                    author = known?.authors.map { $0.joined(separator: ", ") } ?? author
                    year = known?.year ?? year
                    doi = canonical ?? doi
                }
                let citedID: String
                if let known = citedIDByKey[key] {
                    citedID = known
                } else {
                    citedID = "cited:" + key
                    citedIDByKey[key] = citedID
                    citedWorks.append(CitedWork(id: citedID, title: title,
                                                author: author, year: year))
                    // What the double-tap card shows beyond the face.
                    facts[citedID] = CitedFacts(
                        abstract: fields["abstract"],
                        doi: doi)
                }
                cited.append(citedID)
            }
            citedIDsByArticle[record.id] = cited
        }
        // Newest first — the rectangle reads chronologically, and the
        // depth mapping walks the same order.
        citedWorks.sort {
            ($0.year ?? Int.min, $0.title) > ($1.year ?? Int.min, $1.title)
        }

        // The journal's articles, front and centre: pinned first, then
        // the rest; the Set Aside collapse into a quiet row beneath.
        // A volume's room: its articles make the wall; its opening pages
        // and its appendices and records stand in columns either side —
        // each zone shown or put away by the volume bar's Show.
        let pieceOf = model.roomPieceIndex()
        func zone(_ record: EPUBRecord) -> BoundVolume.Zone { pieceOf[record.id]?.zone ?? .articles }
        let shown = records.filter { !model.openDocIDs.contains($0.id) && model.showsPiece($0.id, zone: zone($0)) }
        let standing = documentsShown
            ? model.pinnedFirstRecords(shown.filter {
                !model.setAsideIDs.contains($0.id) && zone($0) == .articles })
            : []
        let openingSide = documentsShown ? shown.filter { zone($0) == .opening } : []
        let closingSide = documentsShown ? shown.filter { zone($0) == .appendices } : []
        // Set aside, they bunch up behind the room's toolbar, showing a
        // little beneath it (16 Nov 2026, Frode) — once the toolbar has
        // said where it stands; until then, away as before.
        let asides: [EPUBRecord] = documentsShown && model.toolbarAnchor != nil
            ? shown.filter { model.setAsideIDs.contains($0.id) && zone($0) == .articles }
            : []
        // The papers a card's length is measured against: the wall's own,
        // open readings INCLUDED. Measured over the standing cards alone,
        // opening the shortest or longest paper rescaled every other
        // card's height on its plane — a whole volume re-rasterised at
        // the moment the reading panel arrived, which took the headset's
        // render server down (1 Nov 2026).
        let lengthPeers = documentsShown
            ? records.filter {
                model.showsZone(zone($0)) && !model.setAsideIDs.contains($0.id)
                    && zone($0) == .articles }
            : []

        // A series' hallway: every volume a plane of its own — its
        // articles its own wall, its opening pages and appendices either
        // side — the newest volume nearest, each older one a step deeper,
        // so the series reads as its progression. Any other room is one
        // plane.
        struct Plane {
            var standing: [EPUBRecord]
            var opening: [EPUBRecord]
            var closing: [EPUBRecord]
            /// The plane's depth; nil for a room's single wall, whose
            /// depth the articles' years give.
            var depth: Float?
            var volumeNumber: Int?
            var year: Int?
            /// The plane's papers, open or not — the length scale's range.
            var lengthPeers: [EPUBRecord] = []
        }
        var planes: [Plane]
        if let seriesID = model.openSeriesID {
            let volumes = model.seriesVolumes(seriesID)
            func volume(_ record: EPUBRecord) -> String? {
                BoundVolume.split(articleDocID: record.id)?.volume
            }
            // The FoT '26 hallways (11 Nov 2026): the newest volume 1 m
            // before the reader, each older one 30 cm behind it.
            let fot = model.hallwayStyle != .standard
            let nearest: Float = fot ? -1.0 : -1.2
            let gap = fot ? Self.fotPlaneGap : Self.seriesPlaneGap
            // The standard hallway by year (11 Nov 2026, Frode): each volume
            // `hallwayYearGap` (1 m) further back for every year older than
            // the newest — never closer than `seriesPlaneGap` to the volume
            // in front, so two volumes of one year (or one with no year)
            // still stand apart. Widen Depth and Close In Depth stretch it.
            let yearOf: (EPUBRecord) -> Int? = { $0.dateISO.flatMap { Int($0.prefix(4)) } }
            let newestYear = volumes.compactMap(yearOf).max()
            var behindOf: [Int: Float] = [:]
            var inFront: Float?
            for index in volumes.indices.reversed() {
                let byOrder = Float(volumes.count - 1 - index) * gap
                var behind = byOrder
                if !fot, let newestYear {
                    let byYear = yearOf(volumes[index]).map { Float(newestYear - $0) * Self.hallwayYearGap }
                    behind = max(byYear ?? 0, inFront.map { $0 + Self.seriesPlaneGap } ?? 0)
                }
                behindOf[index] = behind
                inFront = behind
            }
            planes = volumes.enumerated().map { index, volumeRecord in
                let mine: (EPUBRecord) -> Bool = { volume($0) == volumeRecord.id }
                let behind = behindOf[index] ?? 0
                return Plane(standing: standing.filter(mine),
                             opening: openingSide.filter(mine),
                             closing: closingSide.filter(mine),
                             depth: nearest - behind,
                             volumeNumber: model.boundVolume(for: volumeRecord)?.series?.volume,
                             year: volumeRecord.dateISO.flatMap { Int($0.prefix(4)) },
                             lengthPeers: lengthPeers.filter(mine))
            }
        } else {
            planes = [Plane(standing: standing, opening: openingSide, closing: closingSide,
                            lengthPeers: lengthPeers)]
        }
        // What the series index knows of each article — its gist and its
        // keywords — on the card's face where the book gave no abstract.
        let indexed = model.openSeriesID != nil || model.openVolume != nil
            ? Dictionary((model.seriesIndex?.entries ?? []).map { ($0.id, $0) },
                         uniquingKeysWith: { first, _ in first })
            : [:]
        // And what the Mac's Build Article Metadata found: keywords, the
        // reader's Defined Concepts, and whether the abstract was AI-made.
        func cardAbstract(_ record: EPUBRecord) -> String {
            let piece = pieceOf[record.id]
            var text = abstractByArticle[record.id] ?? indexed[record.id]?.gist ?? ""
            // No abstract and no gist: its opening (16 Nov 2026, Frode — a
            // double tap opened such a card to nothing but its buttons).
            // The first seventy words of its running text, past headings.
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let known = Self.openings[record.id] {
                    text = known
                } else if let body = model.document(record.id)?.body {
                    let words = body.lazy.filter { $0.effectiveHeading == nil }
                        .flatMap { $0.text.split(whereSeparator: \.isWhitespace) }
                        .prefix(70)
                    let opening = words.joined(separator: " ")
                    text = opening.isEmpty ? "" : opening + (words.count == 70 ? "\u{2026}" : "")
                    // Read once a paper: its text does not change.
                    Self.openings[record.id] = text
                }
            }
            if let source = piece?.abstractSource, source.contains("ai") || source.contains("AI"),
               abstractByArticle[record.id] != nil {
                text += " (AI)"
            }
            let keywords = piece.map(\.keywords).flatMap { $0.isEmpty ? nil : $0 }
                ?? indexed[record.id]?.keywords ?? []
            if !keywords.isEmpty { text += "\n\nKeywords: " + keywords.joined(separator: ", ") }
            if let concepts = piece?.definedConcepts, !concepts.isEmpty {
                text += "\nDefined Concepts: " + concepts.joined(separator: ", ")
            }
            return text
        }

        var result: [EPUBMapItem] = []
        var yearZ: [String: Float] = [:]
        let timeFree = isTimeFree
        for plane in planes {
            let standing = plane.standing
            let columns = Self.wallColumns(standing.count)
            // The seeded rectangle IS the Wall: same columns, same 5 cm of
            // air, same height — so a room never touched and a room reset
            // stand alike, and only their order differs (pinned first here,
            // alphabetical there).
            let seedTop = Self.wallTop(rows: (standing.count + columns - 1)
                / max(columns, 1))
            // EXPERIMENT — the articles' own year scale: newest at the grid's
            // plane, each older year a step deeper. A single-year proceedings
            // stands flat as before, only held; a journal spanning years
            // spreads into time.
            func articleYear(_ record: EPUBRecord) -> Int? {
                record.dateISO.flatMap { Int($0.prefix(4)) }
            }
            let articleYears = standing.compactMap(articleYear)
            let newestArticleYear = articleYears.max()
            let articleSpan = max((newestArticleYear ?? 0) - (articleYears.min() ?? 0), 1)
            // Length against the journal's own range: the shortest paper on
            // the wall reads 0, the longest 1. Measured across the standing
            // cards rather than against a fixed word count, so a volume of
            // short notes still shows which of them runs long. A journal
            // whose papers are all one size says nothing — every share nil,
            // every card its plain height.
            let standingWords = plane.lengthPeers.compactMap { wordsByArticle[$0.id] }
            let shortestWords = standingWords.min() ?? 0
            let longestWords = standingWords.max() ?? 0
            let wordSpan = longestWords - shortestWords
            func lengthShare(_ record: EPUBRecord) -> Double? {
                guard wordSpan > 0, let words = wordsByArticle[record.id] else { return nil }
                return Double(words - shortestWords) / Double(wordSpan)
            }
            // Relative Size in Color Titles: the area each closed title's
            // letters cover in their own font, and the plane's mean — a
            // paper of middling length stands at the mean (4 Nov 2026).
            let titleAreas: [String: Float] = model.sizeByLength && model.roomCardLook == .titles
                ? Dictionary(uniqueKeysWithValues: standing.map { ($0.id, Self.titleInkArea(shortTitle($0.title))) })
                : [:]
            let meanTitleArea = titleAreas.isEmpty ? 0 : titleAreas.values.reduce(0, +) / Float(titleAreas.count)
            result += standing.enumerated().map { index, record in
                let column = index % columns
                let row = index / columns
                let agePlace: Float? = articleYear(record).flatMap { year in
                    newestArticleYear.map { Float($0 - year) / Float(articleSpan) }
                }
                let depth: Float = stretchedDepth(plane.depth
                    ?? -1.2 - (agePlace ?? 0) * min(1.2, Float(articleSpan) * 0.1))
                let seed = SIMD3<Float>(
                    (Float(column) - Float(columns - 1) / 2) * Self.columnPitch,
                    seedTop - Float(row) * Self.rowPitch,
                    depth) + spaceShift + documentsShift
                yearZ[record.id] = seed.z
                // A card left elsewhere keeps its place on the plane — the
                // year reclaims only its depth. A lifted card escapes even
                // that: free in every axis until it is Put Back.
                var position = placed[record.id] ?? seed
                // A place remembered out of reach — under the floor, through
                // the ceiling, rooms away — gives the card back its seat on
                // the wall. A carried room's shift is not remembered across
                // launches while its cards' places are, so a room carried
                // down once left its papers standing under the floor.
                if liftedCards[record.id] == nil,
                   !Self.withinReach(position - spaceShift - documentsShift) {
                    position = seed
                }
                // A room an Experimental layout freed keeps each paper's
                // own depth; otherwise the year (or volume) reclaims it.
                if liftedCards[record.id] == nil, !timeFree { position.z = seed.z }
                // The year on the face, so the alignment reads at a glance —
                // in a series' hallway, the volume too.
                let stamp = plane.volumeNumber.map { volume in
                    plane.year.map { "Vol \(volume) · \($0)" } ?? "Vol \(volume)" }
                    ?? articleYear(record).map(String.init)
                var item = EPUBMapItem(
                    id: record.id,
                    title: record.title,
                    author: record.author,
                    kind: .article,
                    position: position,
                    citedIDs: citedIDsByArticle[record.id] ?? [],
                    isPinned: model.pinnedIDs.contains(record.id),
                    abstract: cardAbstract(record))
                item.isLifted = liftedCards[record.id] != nil
                item.lengthShare = lengthShare(record)
                item.sizeScale = model.sizeByLength ? Self.lengthScale(item.lengthShare) : 1
                if model.sizeByLength, model.roomCardLook.isCard {
                    item.widthScale = Self.lengthWidth(item.lengthShare)
                }
                item.retro = model.retroName
                item.imagePath = imagePaths(forDocID: record.id).first
                item.coverPath = coverPath(forDocID: record.id)
                item.keySentence = model.piece(forDocID: record.id)?.keySentence
                item.keySentenceByAI = model.piece(forDocID: record.id)?.keySentenceByAI ?? false
                item.stamp = stamp
                item.firstSentence = firstSentenceByArticle[record.id]
                item.tagColors = model.tagColors(forDocID: record.id, title: record.title)
                item.authorFaces = model.authorFaces(paperAuthors(record.id))
                item.look = model.roomCardLook
                // Relative Size in Color Titles (2 Nov 2026; measured 4 Nov):
                // a title is its own size, so what counts is the area its
                // letters cover in their font. It is scaled until that area
                // answers to the paper's length — the plane's mean title
                // area × the length scale² — and a long title on a short
                // paper never outgrows a short title on a long one.
                if model.sizeByLength, item.look == .titles,
                   let area = titleAreas[record.id], area > 0, meanTitleArea > 0 {
                    item.sizeScale = min(max(item.sizeScale * (meanTitleArea / area).squareRoot(), 0.4), 1.9)
                }
                return item
            }

            // The side columns: the opening pages a card's width and a half to
            // the wall's left, the appendices and records as far to its right,
            // each from the wall's top row down.
            func sideItems(_ side: [EPUBRecord], leftOfWall: Bool) -> [EPUBMapItem] {
                let edge = Float(columns - 1) / 2 + 1.6
                return side.enumerated().map { index, record in
                    let seed = SIMD3<Float>(
                        (leftOfWall ? -edge : edge) * Self.columnPitch,
                        seedTop - Float(index) * Self.rowPitch,
                        stretchedDepth(plane.depth ?? -1.2)) + spaceShift + documentsShift
                    if plane.depth != nil { yearZ[record.id] = seed.z }
                    var position = placed[record.id] ?? seed
                    if liftedCards[record.id] == nil,
                       !Self.withinReach(position - spaceShift - documentsShift) {
                        position = seed
                    }
                    if plane.depth != nil, liftedCards[record.id] == nil, !timeFree { position.z = seed.z }
                    var item = EPUBMapItem(
                        id: record.id, title: record.title,
                        author: pieceOf[record.id]?.byline ?? "",
                        kind: .article, position: position,
                        citedIDs: citedIDsByArticle[record.id] ?? [],
                        isPinned: model.pinnedIDs.contains(record.id),
                        abstract: cardAbstract(record))
                    item.isLifted = liftedCards[record.id] != nil
                    item.imagePath = imagePaths(forDocID: record.id).first
                    item.coverPath = coverPath(forDocID: record.id)
                    item.keySentence = model.piece(forDocID: record.id)?.keySentence
                    item.keySentenceByAI = model.piece(forDocID: record.id)?.keySentenceByAI ?? false
                    // The opening pages, appendices and records wear the
                    // room's colours and look as its articles do (2 Nov 2026).
                    item.tagColors = model.tagColors(forDocID: record.id, title: record.title)
                    item.authorFaces = model.authorFaces(paperAuthors(record.id))
                    item.look = model.roomCardLook
                    return item
                }
            }
            result += sideItems(plane.opening, leftOfWall: true)
            result += sideItems(plane.closing, leftOfWall: false)
        }
        // Free of the timeline, a paper's drag is free in depth too.
        articleYearZ = timeFree ? [:] : yearZ
        // Every piece that is not plainly an article says what it is.
        for index in result.indices {
            guard let piece = pieceOf[result[index].id] else { continue }
            result[index].pieceLabel = Self.pieceLabel(piece)
            if piece.kind == .part { result[index].author = "" }
        }

        // The Set Aside row: title-only slips, half faded, resting ON
        // THE FLOOR — the room's quiet lowest shelf. A slip set aside
        // while standing high (chip or menu, not the floor drop) comes
        // down to the row; one already living low keeps its spot.
        // (16 Nov 2026) Behind the toolbar instead: an overlapping row
        // across its width, each card a little further back and alternately
        // a touch lower, their middles just under its lower edge so their
        // upper halves stay hidden behind it and their lower halves show.
        let anchor = model.toolbarAnchor
        result.append(contentsOf: asides.enumerated().map { index, record in
            let position: SIMD3<Float> = anchor.map { bar in
                let count = Float(asides.count)
                let pitch = min(0.07, bar.width * 0.85 / max(count, 1))
                let across = (Float(index) - (count - 1) / 2) * pitch
                return bar.bottom + bar.right * across
                    + bar.back * (0.05 + Float(index) * 0.004)
                    + SIMD3<Float>(0, -0.012 - Float(index % 2) * 0.006, 0)
            } ?? .zero
            return EPUBMapItem(
                id: record.id,
                title: record.title,
                author: record.author,
                kind: .article,
                position: position,
                citedIDs: citedIDsByArticle[record.id] ?? [],
                isAside: true)
        })

        // The cited works rise only for the raised article — no
        // citations stand by default. The rectangle carries the grid,
        // and Z carries the date: newest nearest, the oldest deepest
        // into the room, dateless works at the far plane.
        let raisedIDs = Set(raisedArticleIDs.flatMap { citedIDsByArticle[$0] ?? [] })
        // The common ground: with two or more articles raised, the
        // works EVERY one of them cites read green on the wall.
        let raisedSets = raisedArticleIDs.map { Set(citedIDsByArticle[$0] ?? []) }
        let sharedIDs: Set<String> = raisedSets.count >= 2
            ? raisedSets.dropFirst().reduce(raisedSets[0]) { $0.intersection($1) }
            : []
        // How many raised articles cite each paper — drives card depth.
        var citationCounts: [String: Int] = [:]
        for set in raisedSets {
            for id in set { citationCounts[id, default: 0] += 1 }
        }
        // The Only Overlap chip stands while common ground does; when
        // it is on, the wall narrows to the shared citations alone —
        // the green cards and their green lines, nothing else.
        sharedCitedStanding = !sharedIDs.isEmpty
        armMenu.setChipVisible(Self.onlyOverlapChipID,
                               showOpen && (!sharedIDs.isEmpty || onlyOverlap))
        // Exactly two raised: the wall keeps every citation but FADES
        // the ones the pair does not share, so the common ground stands
        // out against the rest — and a pair sharing nothing still shows
        // its whole wall, dimmed, rather than an empty room. Only
        // Overlap remains the explicit filter that hides. (29 Sep 2026.)
        let fadesUnshared = raisedArticleIDs.count == 2 && !onlyOverlap
        // When 3+ articles are raised (or two under Only Overlap) but
        // share no common citations, the wall goes quiet — nothing
        // overlaps, so nothing to show.
        let noOverlap = sharedIDs.isEmpty
            && (raisedArticleIDs.count >= 3
                || (raisedArticleIDs.count == 2 && onlyOverlap))
        // A lifted citation stands regardless — snapped to its surface,
        // it must not vanish when its article's wall retires.
        let shownCited = citedWorks.filter { work in
            if liftedCards[work.id] != nil { return true }
            guard !noOverlap else { return false }
            return raisedIDs.contains(work.id)
                && (!onlyOverlap || sharedIDs.isEmpty || sharedIDs.contains(work.id))
        }
        let years = shownCited.compactMap(\.year)
        // The near plane is TODAY, not the newest cited work: this
        // year stands at the reader's plane and every citation lies
        // as deep as its age. Anchored to the calendar so the corridor
        // never re-anchors as selections change — the newest paper of
        // one wall would otherwise stand at the reader's nose and read
        // as now. Every companion (deep rank, Timeflow, floor bands,
        // decade lines) shares this range, so they all agree.
        let thisYear = Calendar.current.component(.year, from: Date())
        let newest = years.max().map { max($0, thisYear) }
        let oldest = years.min()
        let span = Float(max((newest ?? 0) - (oldest ?? 0), 1))
        // The Sankey shares this span: its years stand at these Zs.
        citedYearRange = (newest != nil && oldest != nil && newest! > oldest!)
            ? (newest!, oldest!) : nil
        let citedColumns = max(1, Int(Double(shownCited.count * 7).squareRoot() / 2))
        let citedRows = shownCited.isEmpty ? 0 : (shownCited.count - 1) / citedColumns + 1
        var timelineZ: [String: Float] = [:]
        result.append(contentsOf: shownCited.enumerated().map { index, work in
            let column = index % citedColumns
            let row = index / citedColumns
            // 0 = the newest (nearest), 1 = the oldest (deepest).
            let agePlace: Float? = work.year.flatMap { year in
                newest.map { Float($0 - year) / span }
            }
            let seed = SIMD3<Float>(
                citedSpace.origin.x
                    + (Float(column) - Float(citedColumns - 1) / 2) * citedSpace.columnSpacing,
                citedSpace.y(row: row, rowCount: citedRows),
                citedSpace.z(agePlace: agePlace)) + spaceShift
            timelineZ[work.id] = seed.z
            // A moved card keeps its place on the plane; the timeline
            // owns its depth — so a depth pinch re-spaces the years
            // without touching where the hand left anything.
            var position = placed[work.id] ?? seed
            if liftedCards[work.id] == nil, !Self.withinReach(position - spaceShift) {
                position = seed
            }
            if liftedCards[work.id] == nil { position.z = seed.z }
            var item = EPUBMapItem(
                id: work.id,
                title: work.title,
                // The year on the face, so the depth reads at a glance.
                author: work.year.map { "\(work.author) · \($0)" } ?? work.author,
                kind: .cited,
                position: position,
                isShared: sharedIDs.contains(work.id),
                citationCount: citationCounts[work.id] ?? 1,
                abstract: facts[work.id]?.abstract ?? "")
            item.isLifted = liftedCards[work.id] != nil
            item.isFaded = fadesUnshared && !sharedIDs.contains(work.id)
                && !item.isLifted
            if let warning = ReferenceStatus.standingWarning(
                doi: facts[work.id]?.doi, title: work.title, year: work.year) {
                item.warning = warning.text
                item.warningIsAlarm = warning.tone == .alarm
            }
            return item
        })
        citedTimelineZ = timelineZ
        citedFacts = facts
        return result
    }

    /// The small capitals a volume's piece wears over its title.
    static func pieceLabel(_ piece: BoundVolume.Article) -> String? {
        switch piece.kind {
        case .article: return nil
        case .part: return "PART"
        case .collection:
            return piece.voices > 0 ? "COLLECTION · \(piece.voices) VOICES" : "COLLECTION"
        default:
            return (piece.label ?? piece.kind.title).uppercased()
        }
    }

    /// A paper's first sentence: the first paragraph of real prose — not a
    /// heading, not the title again, not a byline, not a scrap — cut at
    /// its first sentence's end, and held to 180 characters.
    static func firstSentence(of doc: LiquidDoc, title: String) -> String? {
        let folded = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for paragraph in doc.body ?? [] {
            guard paragraph.heading == nil else { continue }
            let text = paragraph.text
                .replacingOccurrences(of: #"\[cite:[^\]]*\]"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 40, text.lowercased() != folded,
                  BoundVolume.byline(text) == nil else { continue }
            let tokenizer = NLTokenizer(unit: .sentence)
            tokenizer.string = text
            var sentence = text
            if let first = tokenizer.tokens(for: text.startIndex..<text.endIndex).first {
                sentence = String(text[first]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if sentence.count > 180 {
                let cut = sentence.prefix(177)
                sentence = (cut.range(of: " ", options: .backwards).map { String(cut[..<$0.lowerBound]) } ?? String(cut)) + "…"
            }
            return sentence
        }
        return nil
    }

    /// Whether a card's place, taken back to the room's own frame, is
    /// somewhere a reader can see it: above the floor, below the
    /// ceiling, within a few steps either side.
    private static func withinReach(_ place: SIMD3<Float>) -> Bool {
        (0.15...3.0).contains(place.y) && abs(place.x) <= 6
    }

    /// Whether a paragraph standing under the Abstract heading is no
    /// longer the abstract but the paper's apparatus: its CCS
    /// concepts, its keywords, or its ACM Reference Format block.
    /// An ACM paper prints all three as paragraphs under that same
    /// heading, and a card is for the argument alone. The markers are
    /// read off the paragraph's opening, with any markdown emphasis
    /// the importers add stripped first.
    private static func endsTheAbstract(_ text: String) -> Bool {
        let opening = text
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "_", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let markers = ["ccs concepts", "ccs concept", "additional key words",
                       "additional keywords", "keywords", "key words",
                       "acm reference format", "reference format"]
        return markers.contains { opening.hasPrefix($0) }
    }

    /// The connection pool: every citation edge the Map could draw —
    /// the citedIDs plus the graph-read links of selected deep cards.
    private var connectionEdgeCount: Int {
        items.reduce(0) { $0 + $1.citedIDs.count }
            + deepLinks.values.reduce(0) { $0 + $1.inbound.count + $1.outbound.count }
    }

    /// Every room carries the bar — a volume's, a series', a journal's
    /// (1 Nov 2026: the Hypertext proceedings get what The Future of Text
    /// has). Layout's choices are named here, where the arrangements live.
    private func syncVolumeBar() {
        if model.openJournalVenue != nil {
            // The series' articles, made ready for the assistant now, so
            // Similar and Ask answer at once.
            if model.isVolumeRoom { model.prepareSeriesIndex() }
            model.layoutArrangements = WatchLayoutOption.allCases.map {
                .init(id: $0.rawValue, title: $0.title)
            }
            model.layoutViews = Self.offeredWatchViews.map {
                .init(id: $0.rawValue, title: $0.title)
            }
            if model.toolbarHidden {
                dismissWindow(id: "volume-toolbar")
            } else {
                openWindow(id: "volume-toolbar")
            }
        } else {
            dismissWindow(id: "volume-toolbar")
        }
    }

    /// The bar's command, carried out as the arm's and the cards' own
    /// are: Select All is Select ▸ Documents; Layout runs the same
    /// arrangements a chosen card's Layout offers.
    private func performVolumeBarRequest() {
        guard let request = model.volumeBarRequest else { return }
        model.volumeBarRequest = nil
        switch request.action {
        case .selectAll:
            if !selectKindStands(.documents) { toggleSelect(.documents) }
        case .deselectAll:
            deselectEverything()
        case .selectCategory(let color):
            selectCategory(color)
        case .selectConceptKind(let kind):
            selectConceptKind(kind)
        case .selectFamily(let family):
            selectFamily(family)
        case .arrange(let name):
            if let option = WatchLayoutOption(rawValue: name) { runWatchLayout(option) }
        case .view(let name):
            if let option = WatchViewOption(rawValue: name) { runWatchView(option) }
        case .shape(let name):
            if let shape = RoomShape(rawValue: name) { runShape(shape) }
        case .compact:
            runCompact()
        case .closeIn:
            runCloseIn()
        case .widen:
            runWiden(depthOnly: false)
        case .widenDepth:
            runWiden(depthOnly: true)
        case .closeInDepth:
            runWiden(depthOnly: true, closer: true)
        case .arrangeInFront:
            arrangeInFront()
        case .reCenter:
            arrangeInFront(fit: false)
        case .removeGhosts:
            removeGhosts()
        case .toggleGrounded:
            toggleGrounded()
        case .toggleCeiling:
            toggleCeiling()
        case .card(let itemID, let verb):
            performCardVerb(verb, on: itemID)
        }
    }

    private func reload() {
        // The reader's connections follow what is chosen (15 Nov 2026),
        // read once the room is rebuilt.
        defer { rebuildSpindles() }
        // With Lift shelved, any card still lifted from an earlier run
        // comes home — nothing may stand stranded with no Put Back.
        if !Self.liftEnabled, !liftedCards.isEmpty {
            for (id, lifted) in liftedCards { placed[id] = lifted.home }
            liftedCards = [:]
            saveLiftedCards()
            savePlacedNow()
        }
        // In the hallway (11 Nov 2026, Frode): a paper carried off its plane
        // while open goes back to its plane's depth once folded. It keeps
        // where it stands across and up and down, its ghost goes, and like
        // every closed card it moves only across its plane. A card resting
        // on a real surface stays there, and so do blobs and solid spheres,
        // which are meant to leave their slots.
        if !isTimeFree, model.roomCardLook != .blobs, model.roomCardLook != .solid {
            let articles = Set(items.lazy.filter { $0.kind == .article }.map(\.id))
            let folded = liftedCards.filter { id, lifted in
                lifted.stuck == nil && articles.contains(id) && !abstractOpenIDs.contains(id)
                    && !model.openDocIDs.contains(id)
            }
            if !folded.isEmpty {
                for id in folded.keys { liftedCards[id] = nil }
                saveLiftedCards()
            }
        }
        var selected = Set(items.filter(\.isSelected).map(\.id))
        // The colour key's Clear Lines: every colour marker let go — its
        // lines with it — the markers left standing (2 Nov 2026).
        if model.clearTagLines {
            selected = selected.filter { !$0.hasPrefix(Self.tagHubPrefix) }
            model.clearTagLines = false
        }
        if let venue = model.openJournalVenue {
            var built = journalItems(venue: venue)
            // Each lifted card's ghost: a transparent place-holder at
            // the held home, title's first line alone.
            built.append(contentsOf: ghostItems(among: built))
            for index in built.indices where selected.contains(built[index].id) {
                built[index].isSelected = true
                // A card already in hand stays in reach, shared or not.
                built[index].isFaded = false
                built[index].showsAbstract = abstractOpenIDs.contains(built[index].id)
                // A chosen card steps a centimetre toward the reader,
                // so its grown face and its opened abstract stand in
                // FRONT of the cards beside it rather than cutting
                // through them. Depth is reseeded from the year on
                // every sweep, so this never accumulates — except on a
                // lifted card, whose Z is its own and is kept, which
                // is why one is left where it stands.
                if !built[index].isGhost, liftedCards[built[index].id] == nil {
                    built[index].position?.z += Self.selectedStep
                }
            }
            // Gather: the cards the relation reaches stand round the card
            // as a star, in front of the wall (gatherStar).
            // The Gather's own card first held where it stood (15 Nov 2026):
            // the star is drawn round it, and it does not move.
            if let shown = relationShown, shown.gathered, let anchor = shown.anchor,
               let index = built.firstIndex(where: { $0.id == shown.from }) {
                var at = anchor
                if built[index].isSelected, liftedCards[shown.from] == nil { at.z += Self.selectedStep }
                built[index].position = at
            }
            if let shown = relationShown, shown.gathered,
               let source = built.first(where: { $0.id == shown.from }), let centre = source.position {
                let gathered = built.indices.filter {
                    shown.ids.contains(built[$0].id) && !built[$0].isGhost && built[$0].id != shown.from
                }
                let spots = gatherStar(round: source, at: centre, count: gathered.count,
                                       sizes: gathered.map { cardSizes.base[built[$0].id] })
                for (index, spot) in zip(gathered, spots) { built[index].position = spot }
            }
            // An open card comes forward far enough that its verbs and
            // menus stand clear in front of every card within their reach —
            // never less than its usual 3 cm, never more than 25.
            for index in built.indices where built[index].kind == .article && built[index].isSelected
                && built[index].showsAbstract && !built[index].isGhost {
                guard let p = built[index].position else { continue }
                var front: Float = 0
                // A Gather's own card stays where it stood (9 Nov 2026): the
                // star it drew in round it does not push it forward.
                let star: Set<String> = relationShown.map { $0.gathered && $0.from == built[index].id ? $0.ids : [] } ?? []
                for other in built where other.id != built[index].id && !other.isGhost && !star.contains(other.id) {
                    guard let q = other.position, abs(q.x - p.x) < 0.55, abs(q.y - p.y) < 0.42 else { continue }
                    var face = q.z
                    if other.isSelected && other.showsAbstract { face += Self.openCardLift }
                    if other.wearsLook && other.look.isRound { face += 0.02 }
                    front = max(front, face - p.z)
                }
                built[index].openLift = min(max(Self.openCardLift, front + 0.026), 0.25)
                // On a wall or a table it stays flush — nothing steps out.
                if liftedCards[built[index].id]?.stuck != nil { built[index].openLift = 0 }
            }
            // A relation lit — on a card, or from a reading's selected
            // words: every card it reaches wears the line's end, on the
            // edge facing where the line comes from, with Confirm and
            // Sever. A stance's mark is its record's (quotes and all);
            // any other relation's is the pair's own decision.
            // (The selected words' concept lines are a look, not a claim:
            // no Confirm or Sever at their ends.)
            if let shown = relationShown, shown.title != "Images", shown.title != Self.selectedConceptsTitle,
               let origin = built.first(where: { $0.id == shown.from })?.position
                ?? readerPanels.worldPosition(of: shown.from) {
                let title = shown.title.hasPrefix("sel:") ? String(shown.title.dropFirst(4)) : shown.title
                for index in built.indices where shown.ids.contains(built[index].id) {
                    let other = built[index].id
                    var mark = CorpusRelations.Stance.titles.contains(title)
                        ? model.stanceMark(from: shown.from, to: other, title: title)
                        : model.edgeMark(from: shown.from, to: other, title: title)
                    guard mark != nil else { continue }
                    mark?.onLeft = origin.x < (built[index].position?.x ?? 0)
                    built[index].stanceMark = mark
                }
            }
            // Retro is the whole room's (9 Nov 2026): every card carries it,
            // so a change of palette rebuilds the labels and citations too.
            for index in built.indices { built[index].retro = model.retroName }
            if let presented = presentedConceptID,
               let index = built.firstIndex(where: { $0.id == presented }) {
                built[index].isPresented = true
            }
            stageExhibition(&built)
            items = built
            // Set aside behind the toolbar, each card faces as the toolbar
            // does (16 Nov 2026); one brought back stands upright again.
            let asideIDs = Set(built.filter(\.isAside).map(\.id))
            if let bar = model.toolbarAnchor {
                let facing = simd_quatf(angle: atan2(-bar.back.x, -bar.back.z), axis: SIMD3<Float>(0, 1, 0))
                for id in asideIDs { cardTick.heldFacing[id] = facing }
            }
            for id in cardSizes.asideTurned.subtracting(asideIDs) { cardTick.heldFacing[id] = nil }
            cardSizes.asideTurned = asideIDs
            // The colour key's counts: how many papers here carry each.
            var tagCounts: [String: Int] = [:]
            for item in items where item.kind == .article && !item.isGhost {
                for color in item.tagColors { tagCounts[color, default: 0] += 1 }
            }
            if model.roomTagCounts != tagCounts { model.roomTagCounts = tagCounts }
            // The volume bar's Select All reads what the room holds.
            let papers = items.filter { matchesSelectKind(.documents, $0) }
            let allSelected = !papers.isEmpty && papers.allSatisfy(\.isSelected)
            if model.allArticlesSelected != allSelected { model.allArticlesSelected = allSelected }
            // A changed journal leaves stale raises behind — keep only
            // the articles actually standing.
            let standing = Set(items.filter { $0.kind == .article }.map(\.id))
            raisedArticleIDs.formIntersection(standing)
        } else {
            items = []
            raisedArticleIDs = []
            deepParentIDs = []
            citedYearRange = nil
            cardTick.standColours = [:]
        }
        if conceptSpaceMode {
            // Concept cards keep their selection through the rebuild,
            // as the journal's cards do above.
            var concepts = buildConceptItems()
            for index in concepts.indices where selected.contains(concepts[index].id) {
                concepts[index].isSelected = true
            }
            items += concepts
        }
        // The floated passages: quotes lifted out of a reading with
        // Float — free of every year plane, billboarded, movable
        // anywhere by hand. They stand whatever else the room shows.
        items += model.floatingTexts.enumerated().map { index, float in
            let id = "float:" + float.id
            // The annotation's own place first — it travels with the
            // book — then this room's memory, then a fresh seed.
            let stored = float.position.map { $0 + spaceShift }
            let seed = SIMD3<Float>(
                -0.45 + 0.3 * Float(index % 4),
                1.35 + 0.12 * Float(index / 4),
                -0.9) + spaceShift
            var item = EPUBMapItem(
                id: id, title: float.text, author: "",
                kind: .concept, position: stored ?? placed[id] ?? seed)
            item.isSelected = selected.contains(id)
            item.visionTheme = visionThemeRaw
            return item
        }
        // The spatial notes: blank pads pulled off the wrist and
        // written in, each standing where it was dropped. They belong
        // to the journal, not to any book, and travel in the community
        // folder as JSON the Mac's flat map reads.
        spatialNotes = SpatialNotes.notes(venue: model.openJournalVenue ?? "",
                                          community: model.index.folderURL)
        items += spatialNotes.map { note in
            let id = Self.noteItemPrefix + note.id
            var item = EPUBMapItem(
                id: id, title: note.text, author: "", kind: .concept,
                position: SIMD3<Float>(Float(note.x), Float(note.y),
                                       Float(note.z)) + spaceShift)
            item.isSelected = selected.contains(id)
            item.visionTheme = visionThemeRaw
            return item
        }
        // The reader's own keywords, spoken or typed into the volume bar:
        // a row of cards just in front of the wall, each saying how many
        // of the room's papers use it.
        let articleCount = items.filter { $0.kind == .article && !$0.isGhost }.count
        items += model.roomKeywords.enumerated().map { index, term in
            let id = Self.keywordItemPrefix + term.lowercased()
            let seed = SIMD3<Float>(
                (Float(index % 5) - 2) * 0.28,
                1.9 + 0.1 * Float(index / 5),
                -0.85) + spaceShift
            let found = articleCount > 0 ? keywordMatches(term).count : 0
            var item = EPUBMapItem(
                id: id, title: term,
                author: "Keyword \u{00B7} \(found) paper\(found == 1 ? "" : "s")",
                kind: .concept, position: placed[id] ?? seed)
            item.isSelected = selected.contains(id)
            return item
        }
        // The bar's Authors (16 Nov 2026): a card for every author of the
        // standing papers — the face, when the Mac gathered one, and the
        // name — in rows above the wall, most papers first.
        // Who wrote the standing papers, kept whether or not the cards
        // stand: a concept naming one of them is that person's card.
        let authorPapers = items.filter { $0.kind == .article && !$0.isGhost && !$0.isAside }
        var authorOrder: [String] = []
        var people: [String: (name: String, count: Int)] = [:]
        for paper in authorPapers {
            for name in paperAuthors(paper.id) {
                let key = OrigamiPortraits.key(name)
                guard !key.isEmpty else { continue }
                if people[key] == nil { authorOrder.append(key); people[key] = (name, 0) }
                people[key]?.count += 1
            }
        }
        Self.roomAuthorCounts = people.mapValues(\.count)
        if model.authorCardsShown {
            let papers = authorPapers
            var order = authorOrder
            order.sort { (people[$0]?.count ?? 0, $1) > (people[$1]?.count ?? 0, $0) }
            // One of each person (16 Nov 2026, Frode): an author already
            // standing as a concept is that concept — which wears their
            // picture — and gets no second card.
            let asConcepts = Set(items.filter { Self.isConceptPill($0) }.map { OrigamiPortraits.key($0.title) })
            order.removeAll { asConcepts.contains($0) }
            // Thrown to the floor, a person's card is put away like any
            // concept; Reveal All Concepts brings it back.
            order.removeAll { hiddenConceptIDs.contains(Self.personItemPrefix + $0) }
            let places = papers.compactMap(\.position)
            let top = places.map(\.y).max() ?? 1.6
            let midX = places.isEmpty ? 0 : (places.map(\.x).min()! + places.map(\.x).max()!) / 2
            let front = places.map(\.z).max() ?? -1.0
            let columns = max(1, min(order.count, 10))
            items += order.enumerated().map { index, key in
                let id = Self.personItemPrefix + key
                let column = index % columns
                let row = index / columns
                let seed = SIMD3<Float>(
                    midX + (Float(column) - Float(columns - 1) / 2) * 0.15,
                    top + 0.2 + Float(row) * 0.14,
                    front + 0.02)
                let person = people[key]!
                var item = EPUBMapItem(
                    id: id, title: person.name,
                    author: "\(person.count) paper\(person.count == 1 ? "" : "s")",
                    kind: .concept, position: placed[id] ?? seed)
                item.imagePath = model.portraitPaths[key]
                item.isSelected = selected.contains(id)
                return item
            }
        }
        // Frames (16 Nov 2026, Frode): every concept of a frame's kind
        // stands in its columns.
        layFrameMembers(people: people, selected: selected)
        // The presented concept (19 Nov 2026): marked now the frames have
        // raised theirs too — and let go once it no longer stands.
        if let presented = presentedConceptID {
            if let index = items.firstIndex(where: { $0.id == presented }) {
                if !items[index].isPresented { items[index].isPresented = true }
            } else {
                presentedConceptID = nil
            }
        }
        // A paper's gallery, raised from its star menu's Images: each of
        // its pictures a card of its own, standing to the paper's right in
        // rows of four, joined to it by a line each (relationShown).
        if let galleryOf, let source = items.first(where: { $0.id == galleryOf }),
           let anchor = source.position {
            items += imagePaths(forDocID: galleryOf).enumerated().map { index, path in
                let id = Self.galleryItemID(galleryOf, index)
                let seed = anchor + SIMD3<Float>(0.24 + Float(index % 4) * 0.2,
                                                 0.06 - Float(index / 4) * 0.17, 0.05)
                var item = EPUBMapItem(id: id, title: "", author: "", kind: .concept,
                                       position: placed[id] ?? seed)
                item.imagePath = path
                item.isSelected = selected.contains(id)
                return item
            }
        }
        // The room's Shape labels: one card above each group, naming what
        // its papers share. Chosen, it draws a line to each of them.
        let colourOfTag = Dictionary(model.tags.tags.map { ($0.name, $0.color) }, uniquingKeysWith: { a, _ in a })
        items += (roomShape?.labels ?? []).map { label in
            var item = EPUBMapItem(
                id: label.id, title: label.title,
                author: "\(label.members.count) paper\(label.members.count == 1 ? "" : "s")",
                kind: .concept,
                position: placed[label.id] ?? SIMD3<Float>(label.x, label.y, label.z) + spaceShift)
            item.isSelected = selected.contains(label.id)
            // A Colour Cluster's group names itself in its colour.
            if label.id.hasPrefix(Self.shapeLabelPrefix + RoomShape.colours.rawValue + ".")
                || label.id.hasPrefix(Self.shapeLabelPrefix + RoomShape.landscape.rawValue + ".")
                || label.id.hasPrefix(Self.shapeLabelPrefix + RoomShape.territory.rawValue + "."),
               let hex = colourOfTag[label.title] {
                item.tagColors = [hex]
            }
            return item
        }
        // The colours chosen on the colour key (2 Nov 2026): each its
        // category's name, in its colour, above the papers wearing it,
        // with a line to every one of them (conceptEdges).
        // A colour let go forgets its place, so chosen again it comes to
        // the reader afresh.
        for id in placed.keys where id.hasPrefix(Self.tagHubPrefix)
            && !model.chosenTagColors.contains(String(id.dropFirst(Self.tagHubPrefix.count))) {
            placed[id] = nil
            if labelStuck[id] != nil { labelStuck[id] = nil; saveLabelStuck() }
        }
        // A colour dragged out of the colour key lands where the hand let
        // go — on a wall or a table within half a metre, flush to it.
        var dropped = Set<String>()
        let standingColours = Set(items.compactMap { $0.id.hasPrefix(Self.shapeLabelPrefix) ? $0.tagColors.first : nil })
        for (hex, point) in model.tagDrops where !standingColours.contains(hex) {
            let id = Self.tagHubPrefix + hex
            dropped.insert(id)
            if let pose = surfacePose(for: point, reach: 0.5) {
                placed[id] = pose.position
                labelStuck[id] = pose.orientation.vector
            } else {
                placed[id] = point
                labelStuck[id] = nil
            }
            saveLabelStuck()
        }
        if !model.tagDrops.isEmpty { model.tagDrops = [:] }
        // A colour the Shape already stands in the room — Colour Cluster's
        // sides, Landscape's peaks, Territory's compass — is not brought out
        // again: chosen, its own label is chosen (lit, its lines drawn);
        // let go, it is let go (2 Nov 2026).
        var standingLabel: [String: Int] = [:]
        for index in items.indices where items[index].id.hasPrefix(Self.shapeLabelPrefix) {
            if let hex = items[index].tagColors.first { standingLabel[hex] = index }
        }
        for (hex, index) in standingLabel {
            let chosen = model.chosenTagColors.contains(hex)
            if chosen && !cardSizes.highlightedColours.contains(hex) {
                items[index].isSelected = true
                cardSizes.highlightedColours.insert(hex)
            } else if !chosen && cardSizes.highlightedColours.contains(hex) {
                items[index].isSelected = false
                cardSizes.highlightedColours.remove(hex)
            }
        }
        cardSizes.highlightedColours.formIntersection(Set(standingLabel.keys))
        for (index, hex) in model.chosenTagColors.sorted().enumerated() where standingLabel[hex] == nil {
            let members = items.filter { $0.kind == .article && !$0.isGhost && $0.tagColors.contains(hex) }
            let spots = members.compactMap(\.position)
            guard !spots.isEmpty, let tag = model.tags.tags.first(where: { $0.color == hex }) else { continue }
            let id = Self.tagHubPrefix + hex
            // Just chosen on the colour key: it comes in chosen, its lines
            // drawn; tapped, it lets go and its lines go with it.
            let arriving = placed[id] == nil || dropped.contains(id)
            // First shown: in front of the reader, a little above the
            // eyes, each further colour a step to the right — where the
            // lines can be seen to converge — and kept there after.
            if placed[id] == nil {
                if let head = faceTurner.headPose() {
                    let right = SIMD3<Float>(-head.forward.z, 0, head.forward.x)
                    placed[id] = head.position + head.forward * 1.1 + SIMD3<Float>(0, 0.18, 0)
                        + right * (Float(index) - Float(model.chosenTagColors.count - 1) / 2) * 0.34
                } else {
                    let centre = spots.reduce(SIMD3<Float>(repeating: 0), +) / Float(spots.count)
                    placed[id] = SIMD3<Float>(centre.x + Float(index) * 0.34, (spots.map(\.y).max() ?? centre.y) + 0.2,
                                              centre.z + 0.3)
                }
            }
            var hub = EPUBMapItem(id: id, title: tag.name, author: "\(members.count) paper\(members.count == 1 ? "" : "s")",
                                  kind: .concept,
                                  position: placed[id])
            hub.tagColors = [hex]
            hub.isSelected = arriving || selected.contains(id)
            items.append(hub)
        }
        if topicSpaceMode {
            // Topic magnets hold their selection through the rebuild too,
            // so the threads stand while the room updates around them.
            var topics = buildTopicItems()
            for index in topics.indices where selected.contains(topics[index].id) {
                topics[index].isSelected = true
            }
            items += topics
        }
        // A Focus whose concept card no longer stands (hidden, filtered,
        // cut by the pool cap, or the concept row toggled away) would
        // trap the room — nothing left to tap to lift it. Self-heal.
        if let focused = focusedConceptID,
           !items.contains(where: { $0.id == focused }) {
            focusedConceptID = nil
            focusedConceptArticleIDs = []
        }
        // No card further than 10 m across the floor from where the
        // reader's head first stood (11 Nov 2026, Frode): whatever a
        // layout, Sculpture, Widen or carry asked, a card beyond it stands
        // on the circle's edge, on the line toward that first place.
        if cardSizes.readerOrigin == nil, let head = faceTurner.headPose() {
            cardSizes.readerOrigin = head.position
        }
        for i in items.indices {
            if let p = items[i].position { items[i].position = withinMaxReach(p) }
        }
        // Stamp every item with the current theme so a theme switch makes
        // them visually unequal to their cached counterparts, triggering a
        // full card face rebuild rather than reusing stale light/dark textures.
        for i in items.indices {
            items[i].visionTheme = visionThemeRaw
            items[i].showsColours = model.coloursShown
            // An Authors or People group's name wears the person's face,
            // when the Mac has gathered one (4 Nov 2026) — Origami's People,
            // Author's pictures, Knowledge Space's people (PortraitPublisher).
            if Self.isPersonLabel(items[i]) {
                items[i].imagePath = model.portraitPaths[model.portraitKey(for: items[i].title)]
            }
            // A concept naming a person stands as their card (16 Nov 2026,
            // Frode): the face, the name, how many of the room's papers are
            // theirs — the same card the bar's Authors raises.
            if !items[i].id.hasPrefix(Self.personItemPrefix), isPersonConcept(items[i]) {
                let key = model.portraitKey(for: items[i].title)
                items[i].imagePath = model.portraitPaths[key]
                if let count = Self.roomAuthorCounts[key] {
                    items[i].author = "\(count) paper\(count == 1 ? "" : "s")"
                }
            }
            // Relative Size, asked in place: the card's measured sizes follow
            // at once (the star's gaps, the lines' ends), and the tick eases
            // its entity there.
            let id = items[i].id
            let target = items[i].sizeScale
            if cardSizes.targetScale[id] != target {
                cardSizes.targetScale[id] = target
                if let built = cardSizes.builtScale[id], built > 0 {
                    cardSizes.shownScale[id] = target
                    let ratio = target / built
                    if let base = cardSizes.builtBase[id] { cardSizes.base[id] = base * ratio }
                    if let shown = cardSizes.builtShown[id] { cardSizes.shown[id] = shown * ratio }
                    cardTick.resizePending = true
                }
            }
        }
        updateSelectChips()
        rebuildDeepRank()
        updateSankey()
        // Suppress ALL connecting lines while any reading panel is open.
        let linesActive = model.openDocIDs.isEmpty && model.cardLook != .sphereSimple
        // A reading's selected words, connected: lines from its panel to
        // the cards they reach, whatever else is suppressed.
        var panelLines = linesActive ? model.openDocCitations : [:]
        // Connect on the pad's bar (29 Nov 2026): lines from the reading to
        // everything it mentions in the room — the works it cites, and the
        // concept and people cards it names.
        for docID in model.connectedReadings where model.openDocIDs.contains(docID) {
            panelLines[docID, default: []].formUnion(connectedIDs(of: docID))
        }
        if let shown = relationShown, model.openDocIDs.contains(shown.from) {
            panelLines[shown.from, default: []].formUnion(shown.ids)
        }
        citationLines.rebuild(
            docCitations: panelLines,
            items: items,
            readerPanels: readerPanels,
            readingDeskDocID: model.readingDeskDocID)
        selectedCitationLines.rebuild(items: linesActive ? items : [])
        // A lifted passage's lines stand even while a reading is open —
        // it is usually lifted from one.
        let floatEdges: [(from: String, to: String)] = relationShown.map { shown in
            shown.from.hasPrefix("float:") && model.snippetsShown
                ? shown.ids.map { (from: shown.from, to: $0) } : []
        } ?? []
        conceptConnectionLines.sizes = cardSizes
        conceptConnectionLines.rebuild(items: linesActive || !floatEdges.isEmpty ? items : [],
                                       edges: linesActive ? conceptEdges() : floatEdges)
        citedToDeepLines.rebuild(items: linesActive ? items : [])
        let labels = Set(items.filter { Self.isSpatialLabel($0) && !$0.id.hasPrefix("concept:") }.map(\.id))
        if cardSizes.labelIDs != labels { cardSizes.labelIDs = labels }
        // The bar's Shapes follow what the room's record now offers.
        syncShapeChoices()
        syncCardBar()
    }

    /// Concept cards: a galaxy on a shell around the reader, framing the
    /// article wall, using the same spaceShift so they move with the
    /// fist carry.
    private func buildConceptItems() -> [EPUBMapItem] {
        // The same concepts macOS shows: the reader's tracked list
        // (adopted through the standing file) leads, then the merged
        // set — every document's glossary entries plus the AI paper
        // topics — most shared first, capped so the hallway's rows stay
        // readable. (The AI set alone left the room empty whenever no
        // analysis had ever been run.)
        var pool: [MergedConcept] = []
        var seen = Set<String>()
        for name in model.concepts where !name.isEmpty {
            let key = MergedConcept.key(for: name)
            guard seen.insert(key).inserted else { continue }
            pool.append(MergedConcept(
                id: key, name: name, aiDescription: "",
                userDefinition: nil, category: "Tracked",
                citationIdentifiers: [], urls: [],
                sourceDocIDs: [], relatedConceptIDs: []))
        }
        let merged = model.allMergedConcepts
            .sorted { $0.sourceDocIDs.count > $1.sourceDocIDs.count }
            .prefix(60)
        for concept in merged {
            // Author's node pool carries heading and citation nodes so
            // layouts can reference them — a paper's own title arrives
            // tagged "heading". Those are documents, not concepts; the
            // Map's concept row keeps them out.
            let tag = concept.category?.lowercased() ?? ""
            guard tag != "heading", tag != "citation" else { continue }
            guard seen.insert(concept.id).inserted else { continue }
            pool.append(concept)
        }
        // A hidden concept stays away until Reveal All Concepts
        // (long-pinch the Concepts chip) brings the set back.
        let concepts = pool.filter {
            !hiddenConceptIDs.contains("concept:" + $0.id)
        }
        guard !concepts.isEmpty else { return [] }
        // The galaxy (29 Sep 2026): the concepts hang on a shell around
        // and a little above the reader instead of a flat row before
        // the wall — the most shared on the inner ring, nearest the
        // centre of view, the rest spiralling outward to the sides and
        // overhead. The shell opens a hole straight ahead (45° of
        // clear gaze) so it FRAMES the paper wall (x ±0.75, y 1.2–1.8,
        // z −1.2) and the citations behind it rather than covering
        // them, and it leaves out the arc below the eyes so no concept
        // sinks toward the floor. Squashed vertically, so the top
        // ring stays under a room's ceiling. MapCardTick turns every
        // concept card to face the reader.
        let centre = SIMD3<Float>(0, 1.55, 0)
        let radius: Float = 1.9
        let vertical: Float = 0.42
        let innerAngle: Float = 45 * .pi / 180
        let outerAngle: Float = 78 * .pi / 180
        // Azimuth measured from the reader's right, counter-clockwise:
        // from a little below the right-hand horizon, over the top, to
        // a little below the left — the lower arc stays empty.
        let arcStart: Float = -25 * .pi / 180
        let arcSpan: Float = 230 * .pi / 180
        let golden: Float = 0.618034
        let count = Float(concepts.count)
        return concepts.enumerated().map { i, concept in
            let conceptID = "concept:" + concept.id
            // Area-even steps from the inner ring outward (the order is
            // the pool's: tracked, then most shared first), the golden
            // fraction scattering each one's azimuth along the arc.
            let t = (Float(i) + 0.5) / count
            let cosTheta = cos(innerAngle) - t * (cos(innerAngle) - cos(outerAngle))
            let theta = acos(cosTheta)
            let phi = arcStart + (Float(i) * golden)
                .truncatingRemainder(dividingBy: 1) * arcSpan
            let seed = centre + SIMD3<Float>(
                radius * sin(theta) * cos(phi),
                radius * vertical * sin(theta) * sin(phi),
                -radius * cosTheta) + spaceShift
            return EPUBMapItem(
                id: conceptID,
                title: concept.name,
                author: concept.aiDescription,
                kind: .concept,
                position: placed[conceptID] ?? seed)
        }
    }

    /// The Mac Map's topic magnets, standing in the hallway: the same
    /// twelve labels the Mac names for this venue — the AI's paper
    /// topics and the titles, greedily covering the standing articles —
    /// in a row above the article wall. Selecting one threads down to
    /// every article it speaks for, as the Mac's bar does.
    private func buildTopicItems() -> [EPUBMapItem] {
        guard let venue = model.openJournalVenue else { return [] }
        let standing = topicStandingArticles(venue: venue)
        guard !standing.isEmpty else { return [] }
        // The reader's kept names on this device take their slots first,
        // through the same key the Mac's bar keeps its edits under.
        let kept = UserDefaults.standard.stringArray(forKey: "mapMagnets:\(venue)") ?? []
        var hasher = Hasher()
        hasher.combine(venue)
        hasher.combine(kept)
        for paper in standing {
            hasher.combine(paper.id)
            hasher.combine(paper.title)
            hasher.combine(paper.topics)
        }
        let key = hasher.finalize()
        let names: [String]
        if let cache = topicNamesCache, cache.key == key {
            names = cache.names
        } else {
            names = MapTopics.names(standing: standing, kept: kept)
            topicNamesCache = (key, names)
        }
        guard !names.isEmpty else { return [] }
        let spacingX: Float = 0.30
        let totalW = Float(names.count - 1) * spacingX
        // Above the article wall's top row, a touch before its plane.
        let topicY: Float = 2.05
        let topicZ: Float = -1.15
        return names.enumerated().map { i, name in
            let topicID = "topic:" + name.lowercased()
            let seed = SIMD3<Float>(
                -totalW / 2 + Float(i) * spacingX,
                topicY,
                topicZ) + spaceShift
            return EPUBMapItem(
                id: topicID,
                title: name,
                author: "",
                kind: .concept,
                position: placed[topicID] ?? seed)
        }
    }

    /// The venue's standing papers as the topic engine reads them —
    /// the AI topics the Mac's Analyse wrote to the shared analyses
    /// file (the headset reads, never writes), the titles carrying
    /// papers the AI hasn't reached yet.
    private func topicStandingArticles(venue: String) -> [MapTopics.Paper] {
        model.records(inVenue: venue)
            .filter { !model.setAsideIDs.contains($0.id) }
            .map { record in
                (record.id, record.title, model.allPaperTopics[record.id] ?? [])
            }
    }

    /// The Timeflows follow the corridor: rebuilt whenever the raised
    /// walls' year span, the pinch depth, the carried space, the data,
    /// or the chips change. With no wall raised they stand on the
    /// data's own year span — never hidden by a mere deselection; only
    /// their chips put them away.
    private func updateSankey() {
        // The Reading Desk and Concept Space empty the room: no Timeflows, no floor.
        let desk = model.readingDeskDocID != nil
        let style = TimeSpreadStyle(rawValue: timeSpreadStyleRaw) ?? .sankey
        let layout = TimeSpreadLayout(rawValue: timeSpreadLayoutRaw) ?? .lanes
        let span = citedYearRange ?? dataYearSpan()
        sankeyWallLeft.update(dataset: (timeflowLeftShown && !desk) ? model.sankey : nil,
                              years: span,
                              citedSpace: citedSpace,
                              shift: spaceShift,
                              style: style,
                              layout: layout,
                              snapToWall: graphSnapWallLeft)
        sankeyWallRight.update(dataset: (timeflowRightShown && !desk) ? model.sankey : nil,
                               years: span,
                               citedSpace: citedSpace,
                               shift: spaceShift,
                               style: style,
                               layout: layout,
                               snapToWall: graphSnapWallRight)
        // The floor's two lanes: each arm's Time Data chooses its own
        // timeline — a built-in theme, or one of the user's (raw
        // "user:<slug>", curated on the Mac).
        // Floor and decade lines only appear when citations are visible.
        let hasCitations = items.contains(where: { $0.kind == .cited || $0.kind == .citedDeep })
        let leftHistory = resolvedFloorHistory(floorShowRaw, desk: desk,
                                               fallback: .world)
        let middleHistory = resolvedFloorHistory(floorShowMiddleRaw, desk: desk,
                                                 fallback: .nothing)
        let rightHistory = resolvedFloorHistory(floorShowRightRaw, desk: desk,
                                                fallback: .nothing)
        floorBandLeft.update(history: (desk || !hasCitations) ? nil : leftHistory,
                             years: span ?? historyYearSpan(of: leftHistory),
                             citedSpace: citedSpace,
                             shift: spaceShift)
        floorBandMiddle.update(history: (desk || !hasCitations) ? nil : middleHistory,
                               years: span ?? historyYearSpan(of: middleHistory),
                               citedSpace: citedSpace,
                               shift: spaceShift)
        floorBandRight.update(history: (desk || !hasCitations) ? nil : rightHistory,
                              years: span ?? historyYearSpan(of: rightHistory),
                              citedSpace: citedSpace,
                              shift: spaceShift)
        // The decade rules tie graphs and floor lanes to one calendar.
        floorDecadeLines.update(
            years: (desk || !hasCitations) ? nil : (span ?? historyYearSpan(of: leftHistory)
                                                     ?? historyYearSpan(of: rightHistory)),
            citedSpace: citedSpace,
            shift: spaceShift)
    }

    /// One lane's choice resolved to its events — asking the model to
    /// fetch a missing built-in theme along the way.
    private func resolvedFloorHistory(_ raw: String, desk: Bool,
                                      fallback: FloorShow)
        -> SankeySpace.FloorHistory? {
        if raw.hasPrefix("user:") {
            return model.userFloorHistory(slug: String(raw.dropFirst("user:".count)))
        }
        let show = FloorShow(rawValue: raw) ?? fallback
        if let theme = show.theme, !desk {
            model.ensureFloorTheme(theme)
        }
        return show.theme.flatMap { model.floorHistory(for: $0) }
    }

    /// The data's own year span — the Timeflow's frame while no
    /// citation wall lends it one.
    private func dataYearSpan() -> (newest: Int, oldest: Int)? {
        let years = (model.sankey?.series ?? []).flatMap { $0.values.map(\.year) }
        guard let newest = years.max(), let oldest = years.min(),
              newest > oldest else { return nil }
        return (newest, oldest)
    }

    /// The history's own span — the floor's last resort for a frame.
    private func historyYearSpan(of history: SankeySpace.FloorHistory?)
        -> (newest: Int, oldest: Int)? {
        let years = (history?.events ?? []).map(\.year)
        guard let newest = years.max(), let oldest = years.min(),
              newest > oldest else { return nil }
        return (newest, oldest)
    }

    /// The second rank: the works a selected citation itself cites,
    /// from the graph the Mac researched. Raised behind the selected
    /// card — spread in X and Y, but each at its own publication
    /// year's Z on the corridor timeline — and retired when the
    /// citation is deselected. A reference already standing on the
    /// cited wall gets a line to its real card instead of a ghost.
    private static let deepRankLimit = 48

    private func rebuildDeepRank() {
        let selectedDeep = Set(items.filter {
            $0.kind == .citedDeep && $0.isSelected
        }.map(\.id))
        items.removeAll { $0.kind == .citedDeep }
        for index in items.indices where items[index].kind == .cited {
            items[index].citedIDs = []
        }
        // Owners whose citation left the wall lose their rank.
        deepParentIDs = deepParentIDs.filter { id in
            items.contains { $0.id == id && $0.kind == .cited }
        }

        var raisedAll: [EPUBMapItem] = []
        for parentID in deepParentIDs.sorted() {
            guard let parent = items.firstIndex(where: { $0.id == parentID }),
                  let anchor = items[parent].position,
                  let entry = CitationGraph.cached(
                      forKey: String(parentID.dropFirst("cited:".count))),
                  entry.found
            else { continue }

            // Newest first, capped — raising hundreds of cards at once
            // would stall the rasterizer mid-room.
            let references = entry.references
                .sorted { ($0.year ?? Int.min, $0.title) > ($1.year ?? Int.min, $1.title) }
                .prefix(Self.deepRankLimit)

            var children: [String] = []
            var raised: [EPUBMapItem] = []
            var raisedYear: [String: Int] = [:]
            var seen = Set<String>()
            for reference in references {
                let childKey = CitationGraph.key(title: reference.title,
                                                 author: reference.authors)
                guard childKey != "|", seen.insert(childKey).inserted else { continue }
                let wallID = "cited:" + childKey
                guard wallID != parentID else { continue }
                if items.contains(where: { $0.id == wallID }) {
                    children.append(wallID)
                    continue
                }
                let deepID = "deep:" + childKey
                children.append(deepID)
                // Another rank may have raised the same work already —
                // one card, lines from both parents.
                guard !raisedAll.contains(where: { $0.id == deepID }) else { continue }
                if let year = reference.year { raisedYear[deepID] = year }
                citedFacts[deepID] = CitedFacts(abstract: nil,
                                                doi: reference.doi?.lowercased())
                raised.append(EPUBMapItem(
                    id: deepID,
                    title: reference.title,
                    author: reference.year.map { "\(reference.authors) · \($0)" }
                        ?? reference.authors,
                    kind: .citedDeep,
                    isSelected: selectedDeep.contains(deepID)))
                // A faded citation's rank fades with it.
                raised[raised.count - 1].isFaded = items[parent].isFaded
                    && !selectedDeep.contains(deepID)
            }

            // The rank spreads in X and Y behind its citation, but
            // every raised card's Z is its own publication year on the
            // corridor's timeline — a citation shown is a citation
            // placed in time; the dateless stand at the far plane.
            let columns = max(1, Int(Double(raised.count * 7).squareRoot() / 2))
            let rows = raised.isEmpty ? 0 : (raised.count - 1) / columns + 1
            for index in raised.indices {
                let column = index % columns
                let row = index / columns
                let z: Float
                if let range = citedYearRange, range.newest > range.oldest,
                   let year = raisedYear[raised[index].id] {
                    // Held inside the corridor: a year beyond the
                    // wall's span stands at its nearest edge.
                    let place = min(max(
                        Float(range.newest - year) / Float(range.newest - range.oldest),
                        0), 1)
                    z = citedSpace.z(agePlace: place) + spaceShift.z
                } else {
                    z = citedSpace.z(agePlace: 1.0) + spaceShift.z
                }
                raised[index].position = SIMD3<Float>(
                    anchor.x + (Float(column) - Float(columns - 1) / 2) * 0.19,
                    anchor.y + (Float(rows - 1) / 2 - Float(row)) * 0.11,
                    z)
                citedTimelineZ[raised[index].id] = z
            }

            items[parent].citedIDs = children
            raisedAll.append(contentsOf: raised)
        }
        items.append(contentsOf: raisedAll)

        // The links of the deep cards still selected, refreshed against
        // the rebuilt room; the vanished are forgotten.
        deepLinks = [:]
        for item in items where item.kind == .citedDeep && item.isSelected {
            computeDeepLinks(for: item)
        }
    }

    /// What the graph knows about a selected second-rank card: every
    /// visible cited work whose reference list names it (leading to
    /// it), and every visible card its own reference list names
    /// (leading from it — including siblings in its own rank). Stored
    /// per card, so several can hold their lines at once.
    private func computeDeepLinks(for item: EPUBMapItem) {
        let key = String(item.id.dropFirst("deep:".count))
        var inbound: Set<String> = []
        var outbound: Set<String> = []

        func keyOf(_ other: EPUBMapItem) -> String? {
            switch other.kind {
            case .article: return nil
            case .cited: return String(other.id.dropFirst("cited:".count))
            case .citedDeep: return String(other.id.dropFirst("deep:".count))
            case .concept: return nil
            }
        }

        for other in items {
            guard let otherKey = keyOf(other), otherKey != key,
                  let entry = CitationGraph.cached(forKey: otherKey), entry.found
            else { continue }
            if entry.references.contains(where: {
                CitationGraph.key(title: $0.title, author: $0.authors) == key
            }) {
                inbound.insert(other.id)
            }
        }

        if let entry = CitationGraph.cached(forKey: key), entry.found {
            let citedKeys = Set(entry.references.map {
                CitationGraph.key(title: $0.title, author: $0.authors)
            })
            for other in items {
                if let otherKey = keyOf(other), otherKey != key,
                   citedKeys.contains(otherKey) {
                    outbound.insert(other.id)
                }
            }
        }

        deepLinks[item.id] = DeepLinks(inbound: inbound, outbound: outbound)
    }

    /// The arm menu, Author's component: the room's shape rides the
    /// right forearm, the choosing rides the left. Nothing of the Map's
    /// own is in the air any more — the toolbar is gone, and both arms
    /// carry what it held.
    @State private var armMenu = ArmMenu(chips: ([
        // Over the right forearm, the room's shape: Layout unfolds
        // Author's whole align-and-sort house, Gather draws the spread
        // in, and the three view verbs keep, recall and undo an
        // arrangement whole.
        // Layout left the arm on 17 Sep 2026: a chosen node carries it
        // now, where it acts on what is in hand. Its ladder is not
        // built at all, so no rung can strand at the wrist — the code
        // and the chip ids stand ready for the day it returns.
        ArmMenu.Chip(id: EPUBMapView.gatherChipID, title: "Gather", side: .right),
        ArmMenu.Chip(id: EPUBMapView.watchSavedChipID, title: "Saved View", side: .right),
        ArmMenu.Chip(id: EPUBMapView.watchSaveNowChipID, title: "Save View", side: .right),
        ArmMenu.Chip(id: EPUBMapView.watchUndoChipID, title: "Undo View", side: .right),
        // Beneath the right forearm, the room's own doors: the library,
        // the settings, and the book that explains the place.
        ArmMenu.Chip(id: EPUBMapView.documentsChipID, title: "Documents", side: .right,
                     underside: true),
        ArmMenu.Chip(id: EPUBMapView.settingsChipID, title: "Settings", side: .right,
                     underside: true),
        ArmMenu.Chip(id: EPUBMapView.introChipID, title: "Introduction", side: .right,
                     underside: true),
        // Graphs and Timelines are families of the room like any other,
        // so they stand inside Show rather than under the arm — and
        // each is one command: both walls, or all three lanes. Choosing
        // a single wall or lane is not a thing the arm offers.
        //
        // Beneath the left forearm, one verb: Focus keeps the selection
        // and its connections and clears the rest. Pin and Set Aside
        // have left the arm (17 Sep 2026) — they act on ONE card, and
        // a chosen card now carries them as its own buttons.
        ArmMenu.Chip(id: EPUBMapView.focusChipID, title: "Focus", side: .left,
                     underside: true),
        // The note pad worn at the left wrist — a blank pad pulled off
        // into the room as a standing note — is OUT for the demo
        // (17 Sep 2026): pulling a pad off unsettled the arm. Merely
        // hiding it was not enough, because a declared watch pushes
        // the whole word row 10 cm up the arm to clear a watch case
        // that no longer stands. So the chip is not declared at all;
        // its id, its pinch routing, ArmWatchView and SpatialNotes all
        // stand ready for the day it returns, tweaked.
        // The left arm's working row. Declared from the WRIST toward
        // the elbow, which is the reverse of how it is read: worn and
        // looked at, the row reads
        //     [D] Select | Show [A]
        // — so each letter stands after the word it does for
        // everything. A brings every family into the room, D lets every
        // selection go; the two words unfold their own lists away from
        // the arm. (Read against the arm, 17 Sep 2026: the declaration
        // order is the mirror of the reading order, so a change asked
        // for in reading terms is made backwards here.)
        ArmMenu.Chip(id: EPUBMapView.showAllChipID, title: "A", side: .left),
        // Show stands beneath the left forearm now, beside Focus, with
        // only Timelines and Graphs unfolding below it (10 Oct 2026);
        // its other families are away with the top rows.
        ArmMenu.Chip(id: EPUBMapView.showChipID, title: "Show", side: .left,
                     underside: true),
        ArmMenu.Chip(id: EPUBMapView.selectChipID, title: "Select", side: .left),
        ArmMenu.Chip(id: EPUBMapView.deselectAllChipID, title: "D", side: .left),
        ArmMenu.Chip(id: EPUBMapView.selectCitationsChipID, title: "Citations",
                     side: .left, group: EPUBMapView.selectChipID),
        ArmMenu.Chip(id: EPUBMapView.selectDocumentsChipID, title: "Documents",
                     side: .left, group: EPUBMapView.selectChipID),
        ArmMenu.Chip(id: EPUBMapView.selectTopicsChipID, title: "Topics",
                     side: .left, group: EPUBMapView.selectChipID),
        ArmMenu.Chip(id: EPUBMapView.selectConceptsChipID, title: "Concepts",
                     side: .left, group: EPUBMapView.selectChipID),
        // Show's families: the front EPUBs, the citation walls, the
        // topic magnets, the floor's timelines, the graph walls, the
        // concept row — each one command in one place.
        ArmMenu.Chip(id: EPUBMapView.showCitationsChipID, title: "Citations",
                     side: .left, group: EPUBMapView.showChipID),
        ArmMenu.Chip(id: EPUBMapView.showDocumentsChipID, title: "Documents",
                     side: .left, group: EPUBMapView.showChipID),
        ArmMenu.Chip(id: EPUBMapView.topicsChipID, title: "Topics",
                     side: .left, group: EPUBMapView.showChipID),
        ArmMenu.Chip(id: EPUBMapView.timelinesChipID, title: "Timelines",
                     side: .left, underside: true, group: EPUBMapView.showChipID),
        ArmMenu.Chip(id: EPUBMapView.graphsChipID, title: "Graphs",
                     side: .left, underside: true, group: EPUBMapView.showChipID),
        ArmMenu.Chip(id: EPUBMapView.conceptsChipID, title: "Concepts",
                     side: .left, group: EPUBMapView.showChipID),
        ArmMenu.Chip(id: EPUBMapView.revealConceptsChipID, title: "Reveal All Concepts",
                     side: .left, group: EPUBMapView.conceptsChipID),
        // Only Overlap is a narrowing of what stands, so it belongs to
        // Show — and it only steps out while common ground does.
        ArmMenu.Chip(id: EPUBMapView.onlyOverlapChipID, title: "Only Overlap",
                     side: .left, group: EPUBMapView.showChipID),
        // The graphs' data moved off the arms: it lives in Settings'
        // Graph Data tab now.
    ] + EPUBMapView.savedViewChips)
        // The rows on top of both forearms are away for now (10 Oct
        // 2026): only the undersides stand — Documents, Settings and
        // Introduction under the right arm; Focus and Show (Timelines,
        // Graphs) under the left. The
        // top rows and their lists stay declared above, ready to come
        // back by dropping this filter; a chip the menu was not given
        // simply ignores its show, title and active calls.
        // Every chip is away for now (1 Nov 2026, `armChipsWorn`): the
        // menu still installs, so its hand tracking serves the rest.
        .filter { EPUBMapView.armChipsWorn && $0.underside }
        // The one chit worn while the others rest (9 Nov 2026): Hide
        // Toolbar / Show Toolbar, on the left forearm (Swap Arms moves it).
        + [ArmMenu.Chip(id: EPUBMapView.toolbarChipID, title: "Hide Toolbar", side: .left,
                        underside: EPUBMapView.toolbarChipUnderside)],
       tracksPlanes: true,   // the flat pose finds the actual desk
       inverted: UserDefaults.standard.bool(forKey: "armMenuInverted"))

    /// Whether the forearms wear their chips. Off for now at Frode's
    /// asking (1 Nov 2026) — the room is worked from its toolbar and
    /// the cards' own menus; set true to bring the undersides back.
    static let armChipsWorn = false

    /// The Hide Toolbar chit, and where on the forearm it sits — on top,
    /// where a watch would be read, or beneath. The placement is an
    /// experiment (9 Nov 2026): change this to try the other.
    static let toolbarChipID = "map.arm.toolbar"
    static let toolbarChipUnderside = false

    /// The Settings' Swap Arms toggle — every chip on the opposite
    /// forearm. Read here as well so a change flips the menu live.
    @AppStorage("armMenuInverted") private var armMenuInverted = false

    /// Only Overlap: the cited wall narrowed to the shared citations.
    @State private var onlyOverlap = false
    /// Whether any shared citation stands — the chip's reason to show.
    @State private var sharedCitedStanding = false
    /// Focus: show only selected items and their direct connections.
    @State private var focusMode = false
    /// A relation chosen on a card's star menu: the card, the relation's
    /// name, and the cards it reaches. Only those stand while it does.
    @State private var relationShown: RelationShown? {
        // A Gather drawing its cards in, letting them go, or changing: they
        // glide there and back rather than jump (4 Nov 2026), however it
        // ends — a second tap, the card let go, another relation chosen.
        didSet {
            if oldValue != relationShown, oldValue?.gathered == true || relationShown?.gathered == true {
                NodeGlide.open()
            }
        }
    }
    /// The one list unfolded on a card — its Connects, Show Only, Both
    /// cite or a verb's options — by "kind|card"; nil when none is.
    @State private var openList: String?
    /// The card whose silver sphere has been pinched: its concepts stand
    /// round it as pills until pinched again or the card is let go.
    @State private var conceptPillsFor: String?
    /// Each open card's relations, worked out once just after it opens and
    /// kept until the room changes — a plain box, so filling it does not
    /// rebuild the room; `relationsReady` tells the card's buttons.
    @State private var relationCache = RelationCache()
    @State private var relationsReady: Set<String> = []
    final class RelationCache {
        var relations: [String: [StarRelation]] = [:]
        var key = ""
    }
    struct RelationShown: Equatable {
        let from: String
        let title: String
        let ids: Set<String>
        /// Show Only: every card it does not reach steps away. Otherwise
        /// (Connects) its lines alone are drawn.
        var only = false
        /// Whether its cards stand in miniature round the star — put
        /// away when the reader jumps to one, the focus kept.
        var ringed = true
        /// Gather: the cards it reaches are drawn in, full size, as a star
        /// round the card, until it is let go (2 Nov 2026).
        var gathered = false
        /// Where the Gather's own card stood when it was chosen (15 Nov
        /// 2026, Frode): it stays exactly there while the others are drawn
        /// in round it. Carried with the space; a drag of it moves it.
        var anchor: SIMD3<Float>?
    }
    /// The cards a Gather has drawn in — their gathered places are never
    /// saved, so letting go sends each back to its own.
    private var gatheredIDs: Set<String> {
        guard let relationShown, relationShown.gathered else { return [] }
        return relationShown.ids
    }
    /// Each card's measured face, so a star menu can leave the card its
    /// room. A plain box, not observed: it is written while the engine
    /// builds a card, and must not make the view update again.
    @State private var cardSizes = CardSizes()
    final class CardSizes {
        /// The nodes a fist hold carries, worked out at its first move.
        var fistNodes: [(entity: Entity, isDocument: Bool)]?
        /// Solid Spheres come to rest this frame, sent home together.
        var resting: [(id: String, start: SIMD3<Float>)] = []
        /// A Sculpture is being placed — its positions are brought within reach.
        var shaping = false
        /// Set-aside cards turned to face the reader as the toolbar does.
        var asideTurned: Set<String> = []
        /// Where the reader's head first stood in the room (11 Nov 2026):
        /// the centre of the 10 m circle no card may leave. Read once,
        /// from the first head pose the room has.
        var readerOrigin: SIMD3<Float>?
        /// Solid Spheres held against a surface this drag: the surface's
        /// outward normal, by card — a plain box, written each frame.
        var solidHits: [String: SIMD3<Float>] = [:]
        /// Where each Solid Sphere's drag has been, and when — the last few
        /// frames, for the speed it leaves the hand at.
        var solidSamples: [String: [(CFTimeInterval, SIMD3<Float>)]] = [:]
        /// The last single tap: the card, and whether it stood chosen and
        /// open just before it — what a double tap is judged by.
        var lastTap: (id: String, wasSelected: Bool, wasOpen: Bool, at: Date)?
        /// Width and height in metres, as an unchosen card stands.
        var base: [String: SIMD2<Float>] = [:]
        /// Relative Size in place (4 Nov 2026): each card's scale when its
        /// entity was built, the measured sizes at that build, the scale it
        /// stands at now, and the one the room asks of it.
        var builtScale: [String: Float] = [:]
        var builtBase: [String: SIMD2<Float>] = [:]
        var builtShown: [String: SIMD2<Float>] = [:]
        var shownScale: [String: Float] = [:]
        var targetScale: [String: Float] = [:]
        /// Width and height in metres as each card stands now — chosen,
        /// opened, grown — so a line can stop at its edge (4 Nov 2026).
        var shown: [String: SIMD2<Float>] = [:]
        /// Cards just opened, waiting to be built — each unfolds as it is.
        var unfolding: Set<String> = []
        /// The papers a dragged label carries, worked out once per drag.
        var riders: (label: String, ids: Set<String>)?
        /// The card that wears the verbs: the last one chosen.
        var barItemID: String?
        /// The labels standing in the room (not the concept galaxy, which
        /// turns and tilts on its own), turned to the reader each frame.
        var labelIDs: Set<String> = []
        /// The colours chosen on the bar that light a Shape's own label.
        var highlightedColours: Set<String> = []
        /// What a Focus keeps standing, by the selection it was read for.
        var focusKeep: (key: String, ids: Set<String>)?
        /// The card a two-hand spread has just opened — once per spread.
        var spreadOpened: String?
        /// Each paper's text, and its paragraphs' meaning vectors, for the
        /// relations of a reading's selected words — kept for the room.
        var paperText: [String: String] = [:]
        var paragraphVectors: [String: [[Double]]] = [:]
        /// The words each relation key was last measured for — a reading's
        /// selection or a lifted passage — so a late answer for older words
        /// is dropped.
        var relationPhrases: [String: String] = [:]
    }
    /// The Select chip's kinds, unfolded above it.
    @State private var selectOpen = false
    /// The Show chip's families, unfolded above it.
    @State private var showOpen = false
    /// The right arm's two fans: Layout's options and Saved View's
    /// slots. One at a time, or two long rows would ride the same
    /// forearm. Auto is a menu inside Layout's, so it opens only
    /// while Layout stands open.
    @State private var watchLayoutOpen = false
    @State private var openLayoutFan: LayoutFan?
    @State private var watchSavedOpen = false
    /// The saved arrangements, five slots per venue — positions in
    /// map space (the carried shift removed), persisted.
    @State private var savedViews: [String: [String: SIMD3<Float>]] = [:]
    /// The views the Mac shared to the community folder for the open
    /// venue (`_map-views.json`): name → book folder → layout meters.
    /// Read-only here.
    @State private var sharedViews: [String: [String: EPUBMapSharedLayout.Point]] = [:]
    /// Where every card stood the moment a Layout or Views option was
    /// chosen — the watch's Undo restores it whole.
    @State private var watchUndo: [String: SIMD3<Float>]?
    /// How far Gather carried the whole space, when it did. The cards'
    /// own snapshot cannot say this: the walls, the graphs and the
    /// floor's lanes travelled with them, so Undo puts the space back
    /// before it puts the cards back.
    @State private var watchUndoShift: SIMD3<Float>?
    /// Whether the room's depth was free before the last arrangement —
    /// Undo gives the timeline back with the places.
    @State private var watchUndoTimeFree: Bool?
    /// The rooms (by venue) whose papers stand free of the timeline: an
    /// Experimental layout set their depth, and the year or volume plane
    /// no longer reclaims it. Wall gives the timeline back. One venue a
    /// line, kept across launches.
    @AppStorage("mapTimeFreeVenues") private var timeFreeVenues = ""
    /// Widen Depth's stretch of time's planes behind the nearest (9 Nov 2026).
    @AppStorage("mapDepthStretch") private var depthStretch = 1.0

    private var isTimeFree: Bool {
        guard let venue = model.openJournalVenue else { return false }
        return timeFreeVenues.split(separator: "\n").contains { $0 == venue }
    }

    private func setTimeFree(_ free: Bool) {
        guard let venue = model.openJournalVenue else { return }
        var venues = Set(timeFreeVenues.split(separator: "\n").map(String.init))
        if free { venues.insert(venue) } else { venues.remove(venue) }
        timeFreeVenues = venues.sorted().joined(separator: "\n")
    }
    /// The spatial notes standing in this journal's room, as the
    /// community file holds them.
    @State private var spatialNotes: [SpatialNotes.Note] = []
    /// Concepts put away with their card's Hide button — back via the
    /// Concepts chip's long-pinch and Reveal All Concepts.
    @State private var hiddenConceptIDs: Set<String> = []
    /// A concept's own Focus: only that concept and the articles it
    /// touches stand. Cleared when the concept is deselected.
    @State private var focusedConceptID: String?
    /// The focused concept's articles, resolved once at the tap.
    @State private var focusedConceptArticleIDs: Set<String> = []

    /// What each chosen keyword card is doing: drawing lines to the
    /// papers that use it, leaving only them standing, or having
    /// gathered them round it. Letting the card go ends it.
    @State private var keywordModes: [String: KeywordMode] = [:]
    /// The concept standing as its full definition, until Done.
    @State private var presentedConceptID: String?
    enum KeywordMode { case lines, only, gather }
    /// Where each paper a concept's Gather drew in stood, and whether it was
    /// chosen, when the Gather was asked (18 Nov 2026, Frode) — by concept.
    @State private var gatheredFrom: [String: [String: (place: SIMD3<Float>, chosen: Bool)]] = [:]
    /// The papers each keyword is found in, by keyword, for the room
    /// standing now — cleared when the room changes.
    @State private var keywordMatchCache: [String: Set<String>] = [:]
    static let keywordItemPrefix = "keyword:"
    /// The paper whose pictures stand as a gallery, raised from its star
    /// menu's Images; nil when none does.
    @State private var galleryOf: String?
    static let galleryItemPrefix = "image:"

    static func galleryItemID(_ docID: String, _ index: Int) -> String {
        galleryItemPrefix + docID + "|\(index)"
    }

    /// A paper's pictures as absolute file paths, in its binding's order:
    /// its volume's unpacked folder joined with each listed image.
    /// A book read whole (a journal's paper) lists its own: every picture
    /// in its unpacked folder, in name order, leaving out anything under
    /// 8 KB and whatever `CardImages.isFigure` takes for furniture —
    /// licence badges, logos, icons, pictures too small to be figures.
    private func imagePaths(forDocID id: String) -> [String] {
        guard BoundVolume.split(articleDocID: id) != nil else { return bookImagePaths(forDocID: id) }
        guard let split = BoundVolume.split(articleDocID: id),
              let volume = model.epubRecords.first(where: { $0.id == split.volume }),
              let piece = model.piece(forDocID: id), !piece.images.isEmpty || piece.coverImage != nil else { return [] }
        let folder = VisionModel.epubsRoot.appendingPathComponent(volume.folder, isDirectory: true)
        // Its cover first (3 Nov 2026), the picture made to know it by —
        // never judged furniture, whatever its size.
        let cover = piece.coverImage.map { [folder.appendingPathComponent($0).path] } ?? []
        return cover + piece.images.map { folder.appendingPathComponent($0).path }.filter(CardImages.isFigure)
            .filter { !cover.contains($0) }
    }
    /// A paper's cover alone (4 Nov 2026), as an absolute path: a volume's
    /// piece's own, else a book's `document.cover` — nil when it has none.
    private func coverPath(forDocID id: String) -> String? {
        if let split = BoundVolume.split(articleDocID: id) {
            guard let volume = model.epubRecords.first(where: { $0.id == split.volume }),
                  let image = model.piece(forDocID: id)?.coverImage else { return nil }
            return VisionModel.epubsRoot.appendingPathComponent(volume.folder, isDirectory: true)
                .appendingPathComponent(image).path
        }
        guard let record = model.epubRecords.first(where: { $0.id == id }),
              let image = model.documentCover(forDocID: id)?.image else { return nil }
        return VisionModel.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
            .appendingPathComponent(image).path
    }
    private func bookImagePaths(forDocID id: String) -> [String] {
        guard let record = model.epubRecords.first(where: { $0.id == id }) else { return [] }
        let folder = VisionModel.epubsRoot.appendingPathComponent(record.folder, isDirectory: true)
        let kinds: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic"]
        guard let walk = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { return [] }
        var paths: [String] = []
        for case let url as URL in walk where kinds.contains(url.pathExtension.lowercased()) {
            guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 >= 8_000,
                  CardImages.isFigure(path: url.path) else { continue }
            paths.append(url.path)
        }
        paths.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        // Its own cover first (3 Nov 2026), when it carries one.
        if let image = model.documentCover(forDocID: id)?.image {
            let cover = folder.appendingPathComponent(image).path
            paths.removeAll { $0 == cover }
            paths.insert(cover, at: 0)
        }
        return paths
    }

    /// A paper's authors: a volume piece's own bylines, else its shelf
    /// record's — so Authors and Same author work in a journal's room.
    private func paperAuthors(_ id: String) -> [String] {
        if let piece = model.piece(forDocID: id) { return piece.authors }
        guard let record = model.record(forDocID: id) else { return [] }
        if let authors = record.authors, !authors.isEmpty { return authors }
        return record.author
            .replacingOccurrences(of: " and ", with: ",")
            .components(separatedBy: CharacterSet(charactersIn: ",;&"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// The pose each label took from the real surface it was dropped on —
    /// flush to a wall, flat on a table — by id, as a quaternion's vector.
    /// Kept across launches; pulling a label off clears it.
    @State private var labelStuck: [String: SIMD4<Float>] = EPUBMapView.loadLabelStuck()

    nonisolated private static func loadLabelStuck() -> [String: SIMD4<Float>] {
        guard let raw = UserDefaults.standard.dictionary(forKey: "mapLabelSurfacePoses") as? [String: [Double]]
        else { return [:] }
        // Only the context keeps a surface (18 Nov 2026, Frode): a concept
        // stuck to a wall before lets go; a Shape's label, a colour's
        // marker and a topic magnet keep theirs.
        return raw.filter { id, _ in
            id.hasPrefix(shapeLabelPrefix) || id.hasPrefix(tagHubPrefix) || id.hasPrefix("topic:")
        }.compactMapValues { v in
            v.count == 4 ? SIMD4<Float>(Float(v[0]), Float(v[1]), Float(v[2]), Float(v[3])) : nil
        }
    }

    private func saveLabelStuck() {
        UserDefaults.standard.set(labelStuck.mapValues { [Double($0.x), Double($0.y), Double($0.z), Double($0.w)] },
                                  forKey: "mapLabelSurfacePoses")
    }

    private static let settingsChipID = "map.arm.settings"
    private static let documentsChipID = "map.arm.documents"
    private static let alignChipID = "map.arm.align"
    private static let pinChipID = "map.arm.pin"
    private static let setAsideChipID = "map.arm.setaside"
    private static let conceptsChipID = "map.arm.concepts"
    private static let topicsChipID = "map.arm.topics"
    private static let showChipID = "map.arm.show"
    private static let showCitationsChipID = "map.arm.show.citations"
    private static let revealConceptsChipID = "map.arm.concepts.reveal"
    private static let graphsChipID = "map.arm.graphs"
    private static let timelinesChipID = "map.arm.timelines"
    private static let onlyOverlapChipID = "map.arm.onlyoverlap"
    private static let focusChipID = "map.arm.focus"
    private static let selectChipID = "map.arm.select"
    private static let selectCitationsChipID = "map.arm.select.citations"
    /// The toolbar's two bare letters: D lets every selection go, A
    /// brings every family into the room.
    private static let deselectAllChipID = "map.arm.deselect.all"
    private static let showAllChipID = "map.arm.show.all"
    private static let selectTopicsChipID = "map.arm.select.topics"
    private static let showDocumentsChipID = "map.arm.show.documents"
    private static let selectDocumentsChipID = "map.arm.select.documents"
    private static let selectConceptsChipID = "map.arm.select.concepts"
    private static let watchLayoutChipID = "map.arm.watch.layout"
    private static let watchUndoChipID = "map.arm.watch.undo"
    private static let watchSavedChipID = "map.arm.watch.saved"
    private static let watchSaveNowChipID = "map.arm.watch.saved.save"
    private static let gatherChipID = "map.arm.gather"
    private static let notePadChipID = "map.arm.notepad"
    private static let introChipID = "map.arm.intro"
    private static let savedSlotCount = 5
    private static func savedViewSlotID(_ slot: Int) -> String {
        "map.arm.watch.saved.slot\(slot)"
    }
    /// The shared views the fan offers beside the five local slots —
    /// the first five by name. (29 Sep 2026.)
    private static let sharedSlotCount = 5
    private static func sharedViewSlotID(_ slot: Int) -> String {
        "map.arm.watch.saved.shared\(slot)"
    }

    /// Author Map's Layout options as chips, climbing away from the
    /// right forearm as one ladder from the folded Layout chip — the
    /// shape Interatlas's level rungs take. Auto stands at the top of
    /// the ladder and unfolds the whole-wall arrangements along the
    /// arm, a menu inside a menu.
    private static var layoutOptionChips: [ArmMenu.Chip] {
        // The ladder: four words climbing away from the arm.
        LayoutFan.allCases.map {
            ArmMenu.Chip(id: $0.chipID, title: $0.title,
                         side: .right, group: watchLayoutChipID)
        }
        // Each family's own commands, fanning along the arm from its
        // rung — a menu inside a menu inside the row.
        + WatchLayoutOption.allCases.map {
            ArmMenu.Chip(id: watchLayoutOptionID($0), title: $0.title,
                         side: .right, group: $0.family.chipID)
        }
        + offeredWatchViews.map {
            ArmMenu.Chip(id: watchViewOptionID($0), title: $0.title,
                         side: .right, group: LayoutFan.auto.chipID)
        }
        + ExperimentalLayout.allCases.map {
            ArmMenu.Chip(id: experimentalLayoutID($0), title: $0.title,
                         side: .right, group: LayoutFan.experimental.chipID)
        }
    }

    /// The five saved slots, standing under Saved View — each one shows
    /// only once something has been kept in it.
    private static var savedViewChips: [ArmMenu.Chip] {
        (1...savedSlotCount).map {
            ArmMenu.Chip(id: savedViewSlotID($0), title: "View \($0)",
                         side: .right, group: watchSavedChipID)
        }
        // And the Mac's shared views for this venue, read-only, each
        // retitled with its own name once the folder's file is read.
        + (1...sharedSlotCount).map {
            ArmMenu.Chip(id: sharedViewSlotID($0), title: "Shared \($0)",
                         side: .right, group: watchSavedChipID)
        }
    }

    /// The four rungs of Layout's ladder, each unfolding its own fan
    /// along the arm. Three are ways of arranging the chosen cards by
    /// hand; Auto is the whole wall re-made.
    private enum LayoutFan: String, CaseIterable {
        case align, distribute, sort, auto, experimental

        var title: String {
            switch self {
            case .align: "Align"
            case .distribute: "Distribute"
            case .sort: "Sort"
            case .auto: "Auto"
            case .experimental: "Experimental"
            }
        }

        var chipID: String { "map.arm.layout." + rawValue }
    }

    /// Layouts on trial (1 Nov 2026), on their own rung so they can come
    /// and go. Each acts on the papers chosen, or every standing paper
    /// when none are, and may set depth as well as place — free of the
    /// timeline until Wall.
    private enum ExperimentalLayout: String, CaseIterable {
        case cluster

        var title: String {
            switch self {
            case .cluster: "Cluster"
            }
        }
    }

    private static func experimentalLayoutID(_ option: ExperimentalLayout) -> String {
        LayoutFan.experimental.chipID + "." + option.rawValue
    }

    private func runExperimentalLayout(_ option: ExperimentalLayout) {
        switch option {
        case .cluster: runClusterLayout()
        }
    }

    /// Author Map's Layout commands, in three families — the cards
    /// chosen, or every standing card when none are.
    ///
    /// Two departures from Author, agreed 17 Sep 2026. Author's
    /// "Horizontal" is the vertical CENTRE align, which beside "Sort
    /// Horizontal" read as its opposite: it is Middle here, Center's
    /// counterpart. And Across is new — an even spread left to right
    /// in the order the cards already stand, which Author has no
    /// command for (its horizontal spreads all sort first).
    private enum WatchLayoutOption: String, CaseIterable {
        case left, center, right, middle
        case down, across
        case sortVertical, sortVerticalReverse
        case sortHorizontal, sortHorizontalReverse
        case time, timeReverse

        var title: String {
            switch self {
            case .left: "Left"
            case .center: "Center"
            case .right: "Right"
            case .middle: "Middle"
            case .down: "Down"
            case .across: "Across"
            // A sort names its key and its direction, and nothing
            // else: which way the cards run follows from the word.
            case .sortVertical: "A–Z Down"
            case .sortVerticalReverse: "Z–A Down"
            case .sortHorizontal: "A–Z Across"
            case .sortHorizontalReverse: "Z–A Across"
            case .time: "Oldest First"
            case .timeReverse: "Newest First"
            }
        }

        var family: LayoutFan {
            switch self {
            case .left, .center, .right, .middle: .align
            case .down, .across: .distribute
            case .sortVertical, .sortVerticalReverse, .sortHorizontal,
                 .sortHorizontalReverse, .time, .timeReverse: .sort
            }
        }
    }

    /// Author Map's Views menu — the whole wall re-arranged. Wall
    /// leads: it is the arrangement the room begins in, and the one to
    /// come back to.
    private enum WatchViewOption: String, CaseIterable {
        case wall
        /// Every article in one horizontal line (16 Nov 2026, Frode).
        case line
        case magneticCenter, islands, spine, orbits, timeline, neighborhoods

        var title: String {
            switch self {
            case .wall: "Wall"
            case .line: "Line"
            case .magneticCenter: "Magnetic Center"
            case .islands: "Islands"
            case .spine: "Spine"
            case .orbits: "Orbits"
            case .timeline: "Timeline"
            case .neighborhoods: "Neighborhoods"
            }
        }
    }

    // MARK: - The automatic arrangements' one measure

    /// How far a chosen card steps toward the reader. None since 15 Nov
    /// 2026 (Frode): choosing a card changes its border and nothing else;
    /// an open card comes forward by its own `openLift`. (Was 1 cm.)
    private static let selectedStep: Float = 0

    /// The air between two cards in every automatic arrangement: 5 cm
    /// (Frode's measure, 17 Sep 2026). Every spacing below is this gap
    /// plus the card it has to clear — no arrangement keeps a figure
    /// of its own any more.
    private static let autoGap: Float = 0.05
    /// A card's own size in metres. An article's face carries at most
    /// 100 points of text (`nodeMaxWidth`) with 8 points of padding a
    /// side, and the engine's raster measures 1000 points to the
    /// metre; its height is a wrapped title, a byline, and 6 points of
    /// padding above and below. A SELECTED card grows past this — it
    /// opens its full title and every author — so a chosen card leans
    /// over its neighbours, by design.
    private static let cardSize = SIMD2<Float>(0.116, 0.045)
        * documentCardMagnify
    /// A document card stands a little larger than its raster measures
    /// — paper and words together, so the wrapping is untouched and the
    /// title reads from a step further back. (18 Sep 2026.) Every
    /// arrangement's pitch above wears it too, so the 5 cm of air
    /// between cards is still 5 cm.
    static let documentCardMagnify: Float = 1.15
    /// Card to card: left to right, and top to bottom.
    private static let columnPitch = cardSize.x + autoGap
    private static let rowPitch = cardSize.y + autoGap
    /// How far behind one another a series' volumes stand — far enough
    /// that each reads as its own plane, near enough that the oldest is
    /// still legible from the newest.
    /// Doubled from 0.45 on 1 Nov 2026, at Frode's asking.
    private static let seriesPlaneGap: Float = 0.9
    /// How far across the floor any card may stand from where the
    /// reader's head first stood (11 Nov 2026).
    private static let maxReach: Float = 10
    /// The standard hallway's depth for each year a volume is older than
    /// the newest (11 Nov 2026).
    private static let hallwayYearGap: Float = 1.0
    /// The FoT '26 hallways' planes: 30 cm apart (11 Nov 2026).
    private static let fotPlaneGap: Float = 0.3
    /// Rings and ellipses are squashed to the card's own proportion,
    /// so a step outward is a row's step down.
    private static let pitchAspect = rowPitch / columnPitch
    /// A ring wide enough that its `count` cards keep the gap between
    /// them — and never narrower than a single card's pitch.
    private static func ringRadius(_ count: Int) -> Float {
        max(columnPitch, Float(count) * columnPitch / (2 * .pi))
    }

    /// How many cards stand across the wall. Wider than tall, because
    /// the room gives a reader a whole wall's breadth and only the
    /// band from the chest to above the head. The seeded room and the
    /// Wall arrangement share this one rule, so a room never touched
    /// and a room reset stand the same.
    private static func wallColumns(_ count: Int) -> Int {
        max(1, Int((Double(count) * 7).squareRoot() / 2))
    }

    /// The wall's top row: 1.55 m, chest-to-brow, so the papers hang
    /// BENEATH the citation wall's band (whose rows run 1.39…1.95) and
    /// a raised wall is never hidden behind the papers that raised it.
    /// Centring the rectangle on eye height instead — as it did for a
    /// few hours on 17 Sep 2026 — put its top at 1.785 for a 61-paper
    /// journal and swallowed the citations whole.
    ///
    /// A journal with more rows than that band can hold still lowers
    /// its top no further than the floor of a card's reach (0.95), and
    /// nothing stands above 2.15.
    private static func wallTop(rows: Int) -> Float {
        let span = Float(max(rows - 1, 0)) * rowPitch
        return min(2.15, max(1.55, 0.95 + span))
    }

    private static func watchLayoutOptionID(_ option: WatchLayoutOption) -> String {
        "map.arm.watch.layout." + option.rawValue
    }

    private static func watchViewOptionID(_ option: WatchViewOption) -> String {
        LayoutFan.auto.chipID + "." + option.rawValue
    }

    /// The Views on offer — Timeline rests for now (the corridor's own
    /// depth already carries time). These are Auto's arrangements, at
    /// the top of Layout's ladder.
    private static let offeredWatchViews: [WatchViewOption] =
        WatchViewOption.allCases.filter { $0 != .timeline }


    var body: some View {
        engine
            // SwiftUI modifiers close the chain — the engine's fluent
            // modifiers inside `engine` return the engine view and must
            // run first.
            .onChange(of: model.openJournalVenue) {
                // Another proceedings is another room: whatever stood
                // alone in the last one — Transpoint, the Reading Desk —
                // gives the new one back its cards.
                model.transpointDocID = nil
                model.readingDeskDocID = nil
                // Another room's papers answer a keyword differently.
                keywordMatchCache = [:]
                keywordModes = [:]
                reload()
                syncVolumeBar()
                // Another journal, another set of shared views.
                sharedViews = [:]
                if watchSavedOpen { refreshSharedViews() } else { updateWatchChips() }
            }
            // The volume bar's Select All and Layout.
            // A keyword spoken into the bar (or removed) stands at once.
            .onChange(of: model.roomKeywords) {
                reload()
            }
            // A new choice after a layout: the chosen move together again.
            // Showing or hiding all concepts takes back the pulled ones.
            .modifier(ArrangementRelease(selection: selectedIDSet, conceptsShown: model.conceptsShown,
                                         onSelection: { arrangedFree = [] },
                                         onConcepts: { pulledConceptIDs = [] }))
            .onChange(of: model.volumeBarRequest) {
                performVolumeBarRequest()
            }
            // A reading's selected words: what they connect to, and a
            // relation chosen on the reading's sphere.
            // (One modifier for the three, so the room's chain stays one
            // the compiler can read.)
            .modifier(ReadingSelectionWatch(
                words: model.readerSelectedWords, request: model.selectionRelationRequest,
                concepts: model.selectedConcepts, connected: model.connectedReadings,
                aside: model.asideCards,
                onWords: { computeSelectionRelations() },
                onRequest: { performSelectionRelationRequest() },
                onConcepts: { showSelectedConceptLines() },
                onConnected: { reload() },
                onAside: {
                    asideCards.sync(model.asideCards, readerPanels: readerPanels) { id in
                        model.asideCards.removeAll { $0.id == id }
                    }
                }))
            // A piece corrected, or a zone shown or put away: the room
            // stands its cards again.
            .onChange(of: model.volumeStamp) { reload() }
            .onChange(of: model.shownZones) { reload() }
            .onChange(of: armMenuInverted) {
                armMenu.setInverted(armMenuInverted)
            }
            .onChange(of: model.openDocIDs) {
                reload()
            }
            // A book opened from the shelf, from Files, or from a link:
            // it stands in the room, not in a window of its own.
            .onChange(of: model.roomReadingRequest) {
                openRequestedReading()
            }
            // A reading's Chandelier (26 Nov 2026).
            .onChange(of: model.chandelierRequest) {
                chandelier.handle(model.chandelierRequest, model: model)
            }
            .onReceive(NotificationCenter.default.publisher(for: ReadingChandelierRelayout.name)) { _ in
                chandelier.relayout()
                roomChandelier.relayout()
            }
            // Horizontal chosen (or left) in a reading's foot bar: the
            // panel must be allowed to become as wide as the reading
            // now asks for.
            .onChange(of: readerModeRaw) {
                remeasureOpenReadings()
            }
            // The margin column widens the flowing page's panel.
            .onChange(of: readerMarginOn) {
                remeasureOpenReadings()
            }
            // A 3D figure pinched and pulled out of its page.
            .onChange(of: model.modelPull) {
                pullModel()
            }
            // A picture touched to bring its object home.
            .onChange(of: model.modelReturn) {
                guard let paragraphID = model.modelReturn else { return }
                model.modelReturn = nil
                for docID in model.openDocIDs {
                    returnModel(paragraphID: paragraphID, docID: docID)
                }
            }
            // A passage floated (or put away) from a reading panel.
            .onChange(of: model.floatingTexts) {
                placeNewFloats()
                reload()
            }
            .onChange(of: model.openDocCitations) {
                reload()
            }
            .onChange(of: model.transpointDocID) { old, new in
                transpointChanged(from: old, to: new)
            }
            // The pile can change from the Mac (the standing file in
            // the community folder) as well as the arm chips.
            .onChange(of: model.pinnedIDs) {
                reload()
            }
            .onChange(of: model.setAsideIDs) {
                reload()
            }
            // The flat maps' beat, here in the room: while the space is
            // up, adopt the shared standing and layout every few
            // seconds, so a pin or a moved card on the Mac or iPad
            // arrives live. The onChanges above answer the standing;
            // a newer layout asks for the reload itself (journalItems
            // adopts the shared X/Y as it rebuilds).
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(4))
                    model.adoptStanding()
                    let folder = model.index.folderURL
                    let shared = await Task.detached(priority: .utility) {
                        EPUBMapSharedLayout.load(community: folder)
                    }.value
                    // A newer record of the cited works (the Mac's Check
                    // Library Now): their cards wear what it found.
                    let citedBefore = ReferenceStatus.sharedModified
                    await ReferenceStatus.adoptShared(from: model.index.folderURL)
                    if shared.modified > sharedLayoutAdoptedAt
                        || ReferenceStatus.sharedModified != citedBefore {
                        reload()
                    }
                }
            }
            .onChange(of: visionThemeRaw) {
                reload()
            }
            // One tick for every setting the diagrams read — a single
            // observed value keeps the modifier chain type-checkable.
            .onChange(of: sankeySettingsTick) {
                updateSankey()
            }
            .onChange(of: model.floorRevision) {
                updateSankey()
            }
            .onChange(of: model.panelPoses) {
                readerPanels.applyPoses(model.panelPoses)
                citationLines.updatePositions(
                    docCitations: model.openDocCitations,
                    items: items,
                    readerPanels: readerPanels)
            }
            .onChange(of: model.readingDeskDocID) {
                // In or out of the Reading Desk: the panels sweep, the
                // ladder folds, and the reload re-evaluates every
                // card's standing through the engine's enable hook.
                readerPanels.hideAll(except: model.readingDeskDocID)
                // The frames go with the rest of the room (16 Nov 2026).
                RoomFrames.shared.root.isEnabled = model.readingDeskDocID == nil
                // Leaving the desk for the Hallway, or another document
                // taking it, ends a Transpoint.
                if let transpointDocID = model.transpointDocID,
                   model.readingDeskDocID != transpointDocID {
                    model.transpointDocID = nil
                }
                if model.readingDeskDocID != nil {
                    conceptLadder.close()
                    if conceptSpaceMode {
                        conceptSpaceMode = false
                        updateSankey()
                    }
                }
                reload()
            }
            .onAppear {
                // The floor's timelines and the graph walls start away
                // each time the room opens; Show brings them in. Each
                // lane keeps its theme for when it does.
                setTimelinesShown(false)
                setGraphsShown(false)
                citedSpace.depth = min(
                    max(Float(citedDepthSetting), CitedSpace.depthRange.lowerBound),
                    CitedSpace.depthRange.upperBound)
                citedSpace.zMapping = citedSpaceFlat ? .flat : .date
                reload()
                syncVolumeBar()
                // A book asked for before the room was up — the app
                // launched by a file, say — is standing waiting.
                openRequestedReading()
            }
            // The in-situ readers' handles: their own drag, beside the
            // engine's node drag — a panel goes anywhere, all three
            // axes, no timeline hold.
            .simultaneousGesture(
                DragGesture(coordinateSpace: .global)
                    .targetedToAnyEntity()
                    .onChanged { value in
                        // The dust, carried by hand (9 Nov 2026).
                        if dustSeed.owns(value.entity), let dust = dustSeed.dust {
                            let start = dustSeed.dragStart ?? dust.position
                            dustSeed.dragStart = start
                            dust.position = start + value.convert(
                                value.gestureValue.translation3D, from: .local, to: .scene)
                            return
                        }
                        // A definition set aside, carried by its bar (29 Nov 2026).
                        if let id = asideCards.cardID(for: value.entity) {
                            asideCards.move(id, travel: value.convert(
                                value.gestureValue.translation3D, from: .local, to: .scene))
                            return
                        }
                        // A reading's endnotes, carried by their bar (16 Nov 2026).
                        if let docID = readerPanels.stripHandle(for: value.entity) {
                            readerPanels.moveStrip(docID: docID, travel: value.convert(
                                value.gestureValue.translation3D, from: .local, to: .scene))
                            return
                        }
                        // A reading's scale dot (16 Nov 2026): the page
                        // grows or shrinks with the hand.
                        if let docID = readerPanels.scaleDot(for: value.entity) {
                            readerPanels.scale(docID: docID,
                                               hand: value.convert(value.location3D, from: .local, to: .scene))
                            return
                        }
                        if let (docID, root) = readerPanels.panel(for: value.entity) {
                            let start = readerPanels.dragStart[docID] ?? root.position
                            readerPanels.dragStart[docID] = start
                            root.position = start + value.convert(
                                value.gestureValue.translation3D, from: .local, to: .scene)
                            // Held by its bar, the page turns to the reader,
                            // eased (19 Nov 2026, Frode; it kept its angle from
                            // 16 Nov, when it swivelled too much); shaken as it
                            // is held, it squares itself to the reader along
                            // the room's main axis, and stays so this hold.
                            readerPanels.carried(docID: docID,
                                                 hand: value.convert(value.location3D, from: .local, to: .scene),
                                                 head: faceTurner.headPose()?.position)
                        }
                        // A model standing in the room needs nothing
                        // here: RealityKit's ManipulationComponent
                        // moves, turns and scales it, hands it between
                        // hands, and sounds each moment — all of which
                        // a translation-only drag of ours would only
                        // fight.
                    }
                    .onEnded { value in
                        if dustSeed.owns(value.entity) {
                            dustSeed.dragStart = nil
                            dropDust()
                            return
                        }
                        if let docID = readerPanels.scaleDot(for: value.entity) {
                            readerPanels.endScale(docID: docID)
                            return
                        }
                        if let id = asideCards.cardID(for: value.entity) {
                            asideCards.endMove(id)
                            return
                        }
                        if let docID = readerPanels.stripHandle(for: value.entity) {
                            readerPanels.endStripMove(docID: docID)
                            return
                        }
                        readerPanels.dragStart = [:]
                        readerPanels.endCarry()
                        // A pad pulled off the wrist: where the hand
                        // let go, a note stands. A pinch that barely
                        // moved is a tap, and leaves the pad alone —
                        // 6 cm is a deliberate pull.
                        if armMenu.chipID(for: value.entity) == Self.notePadChipID {
                            let travel = value.convert(
                                value.gestureValue.translation3D,
                                from: .local, to: .scene)
                            guard simd_length(travel) > 0.06 else { return }
                            makeNote(at: value.entity.position(relativeTo: nil)
                                     + travel)
                        }
                    })
            // Two hands spread apart on an open, chosen paper: its
            // reading opens (2 Nov 2026). Pinched together on a reading,
            // it closes — that half is the panel's own (MapReaderPanel).
            .simultaneousGesture(
                MagnifyGesture()
                    .targetedToAnyEntity()
                    .onChanged { value in
                        guard value.magnification >= Self.spreadToRead,
                              let id = Self.nodeID(of: value.entity),
                              cardSizes.spreadOpened != id,
                              let item = items.first(where: { $0.id == id }),
                              item.kind == .article, item.isSelected, item.showsAbstract
                        else { return }
                        cardSizes.spreadOpened = id
                        readCard(item)
                    }
                    .onEnded { _ in cardSizes.spreadOpened = nil })
            // Two taps on a connector's fire open its window; on loose dust,
            // let it go (9 Nov 2026).
            .simultaneousGesture(
                SpatialTapGesture(count: 2)
                    .targetedToAnyEntity()
                    .onEnded { value in
                        if let id = connectorSpindles.connectorID(for: value.entity) {
                            model.editingConnectorID = id
                            openWindow(id: "connector")
                        } else if dustSeed.owns(value.entity) {
                            dustSeed.dissolve()
                        }
                    })
            .onChange(of: model.connectors) { rebuildSpindles() }
            .onChange(of: model.openJournalVenue) {
                dustSeed.dissolve()
                rebuildSpindles()
            }
            // A long-pinch on the Concepts chip offers the way back for
            // hidden concepts: the Reveal All Concepts chip steps out
            // beside it.
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.6)
                    .targetedToAnyEntity()
                    .onEnded { value in
                        if armMenu.chipID(for: value.entity) == Self.conceptsChipID {
                            armMenu.setChipVisible(Self.revealConceptsChipID, true)
                        }
                    })
    }

    /// Everything the diagrams read, folded to one comparable value —
    /// any of it changing re-lays the Timeflows and the floor.
    private var sankeySettingsTick: String {
        [model.sankey?.modified.description ?? "",
         timeSpreadStyleRaw, timeSpreadLayoutRaw, floorShowRaw, floorShowMiddleRaw, floorShowRightRaw,
         graphSnapWallLeft.description, graphSnapWallRight.description]
            .joined(separator: "|")
    }

    /// One pinch, one step: deeper stretches the spread into the room
    /// (the rows squeezing toward walking height so the reader can walk
    /// the timeline); shallower gathers it back toward the wall — and
    /// one step past the shallowest presses it fully flat, every
    /// citation at the wall's own plane.
    private func stepCitedDepth(deeper: Bool) {
        if citedSpace.zMapping == .flat {
            // Flat is the floor of the staircase: deeper steps back
            // into the shallow corridor; shallower has nowhere to go.
            guard deeper else { return }
            citedSpace.zMapping = .date
            citedSpaceFlat = false
        } else if !deeper,
                  citedSpace.depth <= CitedSpace.depthRange.lowerBound + 0.001 {
            citedSpace.zMapping = .flat
            citedSpaceFlat = true
        } else {
            let next = citedSpace.depth
                * (deeper ? CitedSpace.depthStep : 1 / CitedSpace.depthStep)
            citedSpace.depth = min(
                max(next, CitedSpace.depthRange.lowerBound),
                CitedSpace.depthRange.upperBound)
            citedDepthSetting = Double(citedSpace.depth)
        }
        // The pinch re-spaces the years alone: every card keeps its
        // hand-given place on the plane, and the timeline re-maps
        // each one's depth in the rebuild.
        reload()
    }

    private typealias Engine = NodeImmersiveView<[EPUBMapItem], AnyView, AnyView>

    /// The engine and its behavior, one statement per modifier — a long
    /// inline chain of generic closures stalls the type-checker.
    private var engine: some View {
        // Worked out once per rebuild, not once per card (8 Nov 2026): the
        // hooks below are asked for every card, and each used to count or
        // filter the whole room again — the room's size squared.
        let selected = items.filter { $0.isSelected }
        let selectedIDs = Set(selected.map(\.id))
        let selectedCite = Set(selected.flatMap(\.citedIDs))
        let selectedArticleCount = selected.count(where: { $0.kind == .article })
        let keeps: Set<String> = (focusMode || relationShown?.only == true) ? focusKeeps() : []
        // Gather (9 Nov 2026, Frode): every card neither chosen nor gathered
        // stands at half strength while the star is drawn in — eased in
        // place by the tick, never rebuilt.
        cardTick.dimmedIDs = relationShown?.gathered == true
            ? Set(items.lazy.filter { !$0.showsAbstract && !$0.isExhibited }.map(\.id).filter {
                !selectedIDs.contains($0) && !gatheredIDs.contains($0) && $0 != relationShown?.from })
            : []
        var view = Engine(
            items,
            connectionEdgeCount,
            constructorView: { item in
                AnyView(cardFace(for: item))
            },
            constructorAttachment: { _, item -> AnyView in
                // The end of a stance's line, on the card it reaches:
                // confirm, or sever (asked once more).
                if let mark = item.stanceMark {
                    return AnyView(
                        StanceMarkView(mark: mark,
                                       confirm: { decideStance(mark.stanceID, "confirmed", reaching: item.id) },
                                       sever: { decideStance(mark.stanceID, "rejected", reaching: item.id) })
                            .scaleEffect(0.5, anchor: .top))
                }
                // An open paper: its pictures, the miniature ring while a
                // relation is lit, and — on the most recently chosen card
                // alone — its verbs (2 Nov 2026).
                // An exhibit reads open already, so once chosen it wears its
                // star at once (10 Nov 2026).
                if item.kind == .article, item.isSelected, item.showsAbstract || item.isExhibited,
                   !item.isGhost, !item.isAside {
                    return AnyView(paperStar(for: item))
                }
                // A chosen paper still closed wears only the silver sphere
                // under it (15 Nov 2026, Frode); pinched, the concepts its
                // text mentions stand round the card as pills. A double tap
                // opens it.
                // (The silver sphere is gone again, 15 Nov 2026, Frode: a
                // chosen closed card shows nothing; the open card's Concepts
                // brings the pills.)
                if item.kind == .article, item.isSelected { return AnyView(EmptyView()) }
                // A chosen concept wears Gather under it (18 Nov 2026, Frode;
                // it wore no buttons from 16 Nov): the papers that use it
                // drawn round it, and pinched again sent home. Its lines to
                // what it connects to stand as before.
                // A presented concept: its definition in the pill's place,
                // Done turning it back into the pill.
                if item.isPresented {
                    return AnyView(
                        VisionConceptPresentation(name: item.title,
                                                  onDone: { presentConcept(nil) },
                                                  onEdit: { presentConcept(nil) })
                            .environment(model)
                            .scaleEffect(0.5))
                }
                if Self.isConceptPill(item) {
                    guard item.isSelected, !item.isGhost else { return AnyView(EmptyView()) }
                    let gathered = keywordModes[item.id] == .gather
                    return AnyView(
                        Button(gathered ? "Gathered" : "Gather") { setKeywordMode(.gather, on: item) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .font(.caption)
                            .tint(gathered ? .accentColor : nil)
                            .help(gathered ? "Send the gathered papers home"
                                           : "Gather — draw the papers that use this concept round it")
                            .scaleEffect(0.5, anchor: .top))
                }
                // Any other chosen card shows its verbs beneath it while
                // it is the one most recently chosen — a citation once
                // opened, a label, a note, a passage. One card at a time.
                if item.isSelected, !item.isGhost, wearsVerbs(item),
                   item.kind != .article,
                   (item.kind != .cited && item.kind != .citedDeep) || item.showsAbstract {
                    // Lifted words also connect: Connects and Show Only,
                    // keyed by the passage's own text (2 Nov 2026).
                    if item.id.hasPrefix("float:") {
                        return AnyView(
                            VStack(spacing: 10) {
                                cardVerbs(cardBar(for: item))
                                HStack(alignment: .top, spacing: 12) {
                                    floatRelationList("Connects", only: false, for: item)
                                    floatRelationList("Show Only", only: true, for: item)
                                }
                            }
                            .scaleEffect(0.5, anchor: .top))
                    }
                    return AnyView(cardVerbs(cardBar(for: item)).scaleEffect(0.5, anchor: .top))
                }
                return AnyView(EmptyView())
            },
            constructorNodeModelEntity: { item, texturedPlane in
                cardEntity(for: item, texturedPlane: texturedPlane)
            }
        )
        // Performance (1 Nov 2026): every card's face is a live
        // attachment, so the engine need only measure each node, never
        // render it to an image and upload it as a texture it throws away;
        // and only a card that can show controls (chosen, not a ghost)
        // needs an attachment declared at all.
        view = view.measuresNodesOnly()
        view = view.needsAttachment { $0.isAttachmentsEnabled }
        view = view.nodeMaxWidth { item in
            nodeMaxWidth(for: item)
        }
        // No gaze glow on the cards: the hover effect lights the node's
        // holder — an invisible sharp-cornered box, not the rounded
        // glass face — so it reads as a ghost frame around every card.
        view = view.shouldUseHoverNode { _ in false }
        view = view.attachmentAnchorRule { _, item in
            // A presented concept stands centred on its pill, a little
            // forward of it — the pill itself hidden behind.
            if item.isPresented {
                return AnchorRule(anchor: SIMD3<Float>(0.5, 0.5, 0.5), offset: SIMD3<Float>(0, 0, 0.01))
            }
            // The mark is stuck to the connected card, at its foot,
            // centred under it (2 Nov 2026, Frode).
            if item.stanceMark != nil {
                return AnchorRule(anchor: SIMD3<Float>(0.5, 0, 0.5), offset: SIMD3<Float>(0, -0.002, 0))
            }
            // A chosen paper's star menu rings the card: centred on it,
            // 6 mm behind its face — so the card keeps every pinch, and
            // the verbs stand clear around its edges. The open card has
            // come forward (openCardLift), and its star with it.
            if item.kind == .article, item.isSelected, item.showsAbstract || item.isExhibited,
               !item.isGhost, !item.isAside {
                return AnchorRule(anchor: SIMD3<Float>(0.5, 0.5, 0.5),
                                  offset: SIMD3<Float>(0, 0, item.openLift - 0.006))
            }
            // A closed chosen paper's sphere and pills: centred on the card,
            // 6 mm behind its face, laid out round it (conceptSphere).
            if item.kind == .article, item.isSelected, !item.isGhost, !item.isAside {
                return AnchorRule(anchor: SIMD3<Float>(0.5, 0.5, 0.5),
                                  offset: SIMD3<Float>(0, 0, -0.006))
            }
            // Centre horizontally, sit at the card's bottom edge, then
            // drop clear of it. A single paper's verbs — Open,
            // Abstract, Lift — hang 0.8 cm under the card: the
            // 2 cm every other row takes read as a gap with nothing in
            // it, the verbs adrift from the card they belong to.
            // (17 Sep 2026.)
            let gap: Float = item.kind == .article && selectedPaperCount == 1
                ? 0.008
                : 0.02
            // An open citation's verbs come forward with it.
            let forward: Float = item.isSelected && item.showsAbstract ? Self.openCardLift : 0
            return AnchorRule(
                anchor: SIMD3<Float>(0.5, 0, 0.5),
                offset: SIMD3<Float>(0, -gap, forward))
        }
        view = view.onEndMoveNode { allItems, _, newItems in
            // The next drag works out its own riders afresh.
            cardSizes.riders = nil
            // Set down: an open card keeps the turn it was carried with.
            cardTick.facingWhileMoved.removeAll()
            // Solid Spheres let go are rubber balls (9 Nov 2026): thrown,
            // they fly at the hand's speed; let go still, they drop; pressed
            // into a wall, it pushes them back off — and they bounce about
            // the room until they come to rest on the floor (RubberBalls).
            if !cardSizes.solidSamples.isEmpty {
                let samples = cardSizes.solidSamples
                let hits = cardSizes.solidHits
                cardSizes.solidSamples = [:]
                cardSizes.solidHits = [:]
                let released = CACurrentMediaTime()
                var thrown = Set<String>()
                for moved in newItems {
                    guard let path = samples[moved.id], let last = path.last,
                          let at = moved.position else { continue }
                    // The hand's speed over its last tenth of a second — none
                    // if it had stopped before letting go.
                    var velocity = SIMD3<Float>.zero
                    if released - last.0 < 0.1,
                       let first = path.first(where: { last.0 - $0.0 <= 0.12 }),
                       last.0 - first.0 > 0.02 {
                        velocity = (last.1 - first.1) / Float(last.0 - first.0)
                    }
                    rubberBalls.launch(id: moved.id, node: at, velocity: velocity,
                                       pressedAgainst: hits[moved.id])
                    thrown.insert(moved.id)
                }
                if !thrown.isEmpty {
                    keepPlacements(of: Array(newItems))
                    saveLiftedCards()
                    selectedCitationLines.rebuild(items: items)
                    citedToDeepLines.rebuild(items: items)
                    return
                }
            }
            // Drop to Relate (8 Nov 2026): one paper set down on another
            // bounces back and the two are read together.
            // Every look relates (18 Nov 2026, Frode) — blobs, which are
            // lifted as they are carried, and any lifted card — but a Solid
            // Sphere, which is a billiard ball.
            let movedPapers = newItems.filter { $0.kind == .article }
            if movedPapers.count == 1, let moved = movedPapers.first,
               !(moved.wearsLook && moved.look == .solid),
               let target = relateTarget(for: moved) {
                bounce(moved, from: target)
                // Dropped again on the paper it is already related to: the
                // relation goes (9 Nov 2026) — a second drop takes it away.
                if relateLines.joins(moved.id, target.id) {
                    relateLines.clear()
                } else {
                    relate(moved, with: target)
                }
                selectedCitationLines.rebuild(items: items)
                citedToDeepLines.rebuild(items: items)
                return
            }
            // An author's card let go on one of their own papers (16 Nov
            // 2026, Frode) goes back in: into its frame when it came out of
            // one, gone when it was pulled off a card, home to the Authors
            // rows when it is one of theirs.
            for moved in newItems where isPersonConcept(moved) {
                guard let paper = ownPaper(under: moved) else { continue }
                let frames = RoomFrames.shared
                print("AuthorHome: \(moved.title) onto \(paper.title)")
                placed[moved.id] = nil
                savePlacedNow()
                if let frame = frames.frameID(pulling: moved.id) {
                    frames.putBack(moved.id, in: frame)
                } else if frames.standsInFrame(moved.id) {
                    reload()
                } else if moved.id.hasPrefix(Self.keywordItemPrefix) {
                    pulledConceptIDs.remove(moved.id)
                    removeKeyword(moved)
                } else {
                    reload()
                }
                return
            }
            // Panels (18 Nov 2026, Frode): any article or concept let go
            // over a panel, within 12 cm of its face, sticks to it; one
            // carried off its panel stands loose where it was let go.
            for moved in newItems where Self.isKnowledgeObject(moved) && !moved.isGhost
                && !(moved.kind == .article && moved.showsAbstract) {
                guard let pos = moved.position else { continue }
                let frames = RoomFrames.shared
                let panel = frames.frameID(near: pos, kind: RoomFrame.panelKind)
                let holder = frames.panelHolding(moved.id)
                // Let go over a frame of its own category (18 Nov 2026,
                // Frode): put back there — off any panel for good, and the
                // frames' own code below takes it in.
                let kindFrame = panel == nil ? frames.kindFrameID(near: pos) : nil
                if let kindFrame, Self.isConceptPill(moved),
                   holder != nil || frames.panelLoose.contains(moved.id) {
                    frames.release(moved.id)
                    placed[moved.id] = nil
                    savePlacedNow()
                    if frames.frame(kindFrame)?.kind == frameKind(of: moved) {
                        frames.putBack(moved.id, in: kindFrame)
                    } else {
                        keepAsKeyword(moved)
                        frames.file(moved.id, into: kindFrame)
                    }
                    return
                } else if let panel {
                    // Let go on its own panel: back in its place there.
                    guard panel != holder else { reload(); return }
                    // A paper keeps its slot: off it, its ghost holds the
                    // place, and Put Back sends it home as a lifted card.
                    if moved.kind == .article || moved.kind == .cited || moved.kind == .citedDeep,
                       liftedCards[moved.id] == nil,
                       let before = items.first(where: { $0.id == moved.id })?.position {
                        liftedCards[moved.id] = LiftedCard(home: before, sticks: false)
                        saveLiftedCards()
                    }
                    if Self.isConceptPill(moved) {
                        keepAsKeyword(moved)
                        placed[moved.id] = nil
                        savePlacedNow()
                    }
                    frames.stick(moved.id, to: panel)
                    return
                } else if holder != nil {
                    frames.unstick(moved.id)
                    placed[moved.id] = pos
                    if Self.isConceptPill(moved) { keepAsKeyword(moved) }
                    savePlacedNow()
                    reload()
                    return
                } else if frames.panelLoose.contains(moved.id) {
                    // Loose from a panel: carried into a frame of its kind it
                    // is that frame's, thrown to the floor it is put away —
                    // the code below does both, once the panel lets it go;
                    // anywhere else it stands where it is set down.
                    let intoFrame = frameKind(of: moved).flatMap { frames.frameID(near: pos, kind: $0) } != nil
                    if intoFrame || pos.y < 0.15 {
                        frames.release(moved.id)
                    } else {
                        placed[moved.id] = pos
                        savePlacedNow()
                        return
                    }
                }
            }
            // Frames (16 Nov 2026, Frode): a member let go away from its
            // frame stands loose there; one let go over a frame of its kind,
            // within 12 cm of its face, goes back into it.
            for moved in newItems where Self.isConceptPill(moved) {
                guard let pos = moved.position, pos.y >= 0.15, let kind = frameKind(of: moved) else { continue }
                let frames = RoomFrames.shared
                // Pushed into a frame of another kind (18 Nov 2026, Frode):
                // it is filed there and stands there — a person the room
                // took for a concept, pushed into People, is People's.
                if let other = frames.kindFrameID(near: pos), frames.frame(other)?.kind != kind
                    || (frames.owner(of: moved.id) != nil && frames.owner(of: moved.id) != other) {
                    placed[moved.id] = nil
                    savePlacedNow()
                    keepAsKeyword(moved)
                    frames.file(moved.id, into: other)
                    return
                }
                let home = frames.frameID(near: pos, kind: kind)
                if frames.standsInFrame(moved.id) {
                    if home == nil {
                        frames.pullOut(moved.id)
                        placed[moved.id] = pos
                        keepAsKeyword(moved)
                        savePlacedNow()
                    }
                    reload()
                    return
                } else if let home {
                    placed[moved.id] = nil
                    savePlacedNow()
                    frames.putBack(moved.id, in: home)
                    return
                }
            }
            // An open paper carried off its year's plane keeps its place: it
            // is lifted, free (no surface courts it), its ghost holding the
            // slot it left — Put Back sends it home.
            for moved in newItems where moved.kind == .article && moved.showsAbstract
                && liftedCards[moved.id] == nil {
                guard let z = articleYearZ[moved.id], let pos = moved.position, abs(pos.z - z) > 0.02,
                      let before = items.first(where: { $0.id == moved.id })?.position else { continue }
                liftedCards[moved.id] = LiftedCard(home: SIMD3<Float>(before.x, before.y, z), sticks: false)
                saveLiftedCards()
            }
            // A lifted card's drag may have stuck it to (or freed it
            // from) a surface — keep that standing.
            if newItems.contains(where: { liftedCards[$0.id] != nil }) {
                saveLiftedCards()
            }
            // Gesture-based set-aside and pin: drag a document to the
            // floor to set it aside, or lift it above head height to pin
            // it first in the grid. A lifted card is exempt — low or
            // high, it is on its way to a surface, not the pile.
            // A concept thrown to the floor leaves the room (15 Nov 2026,
            // Frode): a keyword or library concept put away, a concept of
            // the row hidden (Reveal All Concepts brings it back).
            for moved in newItems where Self.isConceptPill(moved) {
                guard let pos = moved.position, pos.y < 0.15 else { continue }
                // A brief puff of smoke where it lands (15 Nov 2026, Frode).
                smokePuffs.puff(at: SIMD3<Float>(pos.x, max(pos.y, 0.02), pos.z))
                placed[moved.id] = nil
                // A frame raised it from the room's concepts: put away from
                // the frame too, or it would be raised again (16 Nov 2026).
                if moved.id.hasPrefix(Self.keywordItemPrefix),
                   RoomFrames.shared.standsInFrame(moved.id) || RoomFrames.shared.isPulled(moved.id) {
                    hiddenConceptIDs.insert(moved.id)
                }
                if moved.id.hasPrefix(Self.keywordItemPrefix) {
                    removeKeyword(moved)
                } else {
                    hideConcept(moved.id)
                }
                conceptConnectionLines.rebuild(items: items, edges: conceptEdges())
                return
            }
            for moved in newItems
            where moved.kind == .article && liftedCards[moved.id] == nil {
                guard let pos = moved.position else { continue }
                if pos.y < 0.15 && !moved.isAside {
                    // Floor drop → set aside.
                    model.toggleSetAside(moved.id)
                    placed[moved.id] = SIMD3<Float>(pos.x, 0.05, pos.z)
                    raisedArticleIDs.remove(moved.id)
                    if let idx = items.firstIndex(where: { $0.id == moved.id }) {
                        items[idx].isSelected = false
                    }
                    reload()
                    return
                } else if pos.y > 2.0 && !moved.isPinned {
                    // Overhead lift → pin.
                    model.togglePinned(moved.id)
                    placed[moved.id] = nil
                    reload()
                    return
                } else if moved.isAside && pos.y > 0.9 && pos.y <= 2.0 {
                    // Only a deliberate lift — chest height — brings a
                    // set-aside slip back; a nudge along the floor row
                    // (anything under 0.9 m) keeps the tag standing.
                    placed[moved.id] = pos
                    model.toggleSetAside(moved.id)
                    reload()
                    return
                }
            }
            keepPlacements(of: Array(newItems))
            selectedCitationLines.rebuild(items: Array(allItems))
            citedToDeepLines.rebuild(items: Array(allItems))
        }
        // Selected cards travel as one: dragging any selected card
        // carries the rest of its selected FAMILY by the same delta —
        // Select ▸ Documents then a drag moves every selected article
        // together, Select ▸ Citations the whole wall, each card
        // keeping its own year's Z. An unselected card still moves
        // alone, and the families never cross.
        view = view.shouldCheckMoveAnotherNodes { item in
            // A concept moves alone (16 Nov 2026, Frode): its lines follow
            // it, the papers and concepts they reach stay where they are.
            item.isSelected && !Self.isConceptPill(item) && !arrangedFree.contains(item.id)
                && (item.kind == .article || item.kind == .concept
                    || item.kind == .cited || item.kind == .citedDeep)
        }
        view = view.shouldMoveAnotherNode { moving, item in
            // A chosen label — keyword, concept, topic, Shape label —
            // carries every paper it relates to as it moves (1 Nov 2026).
            // Worked out once per drag: this asks for every card, every frame.
            if Self.isSpatialLabel(moving) {
                if cardSizes.riders?.label != moving.id {
                    cardSizes.riders = (moving.id, labelMembers(moving))
                }
                return cardSizes.riders?.ids.contains(item.id) ?? false
            }
            guard item.isSelected, !arrangedFree.contains(item.id) else { return false }
            let citations: Set<EPUBMapItem.Kind> = [.cited, .citedDeep]
            if citations.contains(moving.kind) {
                return citations.contains(item.kind)
            }
            if moving.kind == .article {
                return item.kind == .article
            }
            return moving.kind == .concept && item.kind == .concept
        }
        view = view.constrainMovedNode { item, proposed, startPosition in
            // Never flung (19 Nov 2026, Frode: spheres flew out, and the
            // headset fell over): no drag takes a node more than 6 m from
            // where it began, nor to a place that is not a number.
            let travel = proposed - startPosition
            guard travel.x.isFinite, travel.y.isFinite, travel.z.isFinite else { return startPosition }
            let proposed = simd_length(travel) > 6 ? startPosition + simd_normalize(travel) * 6 : proposed
            // An author's name being pulled off this card: the pinch is the
            // name's, and the card stays where it stands (16 Nov 2026, Frode).
            if AuthorNameHandle.pulling { return startPosition }
            // A ghost holds the lifted card's place — the slot is the
            // whole point of it.
            if item.isGhost || item.isFaded { return startPosition }
            // The left hand does not move nodes (10 Nov 2026): it pinches
            // on one to begin a connection; only the right hand carries.
            if twoHandPinch.leftHandHolds { return startPosition }
            // Fabien billboarding (9 Nov 2026): only while carried does a
            // node turn to the reader — an open paper standing free, a lifted
            // card, a label, a galaxy concept, a snippet.
            // The left fist clenched (16 Nov 2026, Frode): carried without
            // turning — the node keeps the angle it has.
            if fistGrab.isLeftFist {
                cardTick.facingWhileMoved.remove(item.id)
            } else if !cardTick.facingWhileMoved.contains(item.id) {
                let openFree = item.isSelected && item.showsAbstract && standsFree(item)
                // An exhibit turns too, keeping its lean (MapCardTick.leaning).
                // Every card turns to the reader while held (19 Nov 2026,
                // Frode; from 15 Nov they kept their angle) — and, let go,
                // keeps the angle it was carried at.
                // A sphere is round every way — it never turns (19 Nov 2026:
                // turning them as they moved sent them flying).
                let card = !item.isGhost && !item.isFaded
                    && (item.kind == .article || item.kind == .cited || item.kind == .citedDeep)
                    && !(item.wearsLook && item.look.isRound)
                if openFree || card || item.isExhibited || Self.isSpatialLabel(item)
                    || item.id.hasPrefix("concept:") || item.id.hasPrefix("float:") {
                    cardTick.facingWhileMoved.insert(item.id)
                    if openFree { cardTick.openTurns.insert(item.id) }
                }
            }
            // A snapped-off card moves free in every axis and courts
            // the room's surfaces: within reach of one it lands on the
            // plane. State writes only ON CHANGE — a write per frame
            // invalidates the whole view and drags like mud.
            // A blob taken by the hand leaves its slot, free (2 Nov 2026) —
            // floating now, as every paper (18 Nov 2026: knowledge objects
            // stick to no real surface).
            if liftedCards[item.id] == nil, item.kind == .article, item.wearsLook, item.look == .blobs {
                liftedCards[item.id] = LiftedCard(home: startPosition, sticks: true)
            }
            // Solid Spheres (9 Nov 2026) leave their slot free in every
            // axis, sticking to nothing — but no real surface lets them in:
            // carried into a wall, a table or the floor, they stop on it.
            if item.kind == .article, item.wearsLook, item.look == .solid {
                if liftedCards[item.id] == nil {
                    liftedCards[item.id] = LiftedCard(home: startPosition, sticks: false)
                }
                // Taken in flight: caught.
                if rubberBalls.isFlying { rubberBalls.catchBall(item.id) }
                var place = proposed
                if let hit = roomSurfaces.blocking(from: startPosition, to: proposed,
                                                   radius: Self.solidRadius) {
                    cardSizes.solidHits[item.id] = hit.normal
                    place = hit.position
                } else {
                    // Drawn back off the surface before letting go: no pop.
                    cardSizes.solidHits[item.id] = nil
                }
                // The hand's last moments, for the throw's speed.
                // In place: no copy of the list each drag event.
                cardSizes.solidSamples[item.id, default: []].append((CACurrentMediaTime(), place))
                if let count = cardSizes.solidSamples[item.id]?.count, count > 12 {
                    cardSizes.solidSamples[item.id]?.removeFirst(count - 12)
                }
                return place
            }
            // The Hallway holds every paper's depth (15 Nov 2026, Frode):
            // free in X and Y, never nearer or further. A standing paper,
            // open or closed, keeps its year's plane — so none is pulled
            // off it into a lifted card; one already lifted or gathered
            // keeps the depth it stood at, and no surface courts it.
            if item.kind == .article, model.currentShapeID == RoomShape.timeline.rawValue {
                var held = proposed
                held.z = liftedCards[item.id] == nil && !gatheredIDs.contains(item.id)
                    ? (articleYearZ[item.id] ?? startPosition.z) : startPosition.z
                return held
            }
            if let lifted = liftedCards[item.id] {
                let reach: Float? = item.look == .blobs ? 0.25 : nil
                // Knowledge objects float (18 Nov 2026, Frode): an article
                // or a citation lands on no real wall, table or floor — the
                // room's surfaces are the context's (frames, labels), the
                // papers and concepts the sculpture's.
                if !Self.isKnowledgeObject(item), lifted.sticks ?? true,
                   let pose = surfacePose(for: proposed, reach: reach) {
                    if lifted.stuck != pose.orientation.vector {
                        liftedCards[item.id]?.stuck = pose.orientation.vector
                    }
                    return pose.position
                }
                if lifted.stuck != nil {
                    liftedCards[item.id]?.stuck = nil
                }
                return proposed
            }
            // An open paper moves free in every axis (2 Nov 2026): carried
            // off its plane, it keeps its own place (onEndMoveNode).
            if item.kind == .article, item.isSelected, item.showsAbstract { return proposed }
            // EXPERIMENT — a journal card stays on its publication
            // year's plane: free in X and Y, held in Z, like the
            // citations below. Asides (not in the table) still move free.
            if item.kind == .article, let z = articleYearZ[item.id] {
                var held = proposed
                held.z = z
                return held
            }
            // A label snaps onto a real surface it is brought near —
            // flush to a wall, flat on a table — and keeps that pose until
            // pulled off. State writes only on change, as a lifted card's.
            // A frame's member is carried free: let go, it is out or back.
            if RoomFrames.shared.standsInFrame(item.id) { return proposed }
            if Self.isSpatialLabel(item) {
                // A colour key's marker courts a wall from further off — and
                // so does a concept (16 Nov 2026, Frode), to walls alone: the
                // floor is where a concept is thrown away.
                // A concept is a knowledge object (18 Nov 2026, Frode): it
                // floats, sticking to no real surface — a frame is where it
                // is put up. A colour key's marker and the Shapes' labels,
                // the room's context, still land on walls and tables.
                let concept = Self.isConceptPill(item)
                let reach: Float? = item.id.hasPrefix(Self.tagHubPrefix) ? 0.3 : nil
                if !concept, let pose = surfacePose(for: proposed, reach: reach) {
                    if labelStuck[item.id] != pose.orientation.vector {
                        labelStuck[item.id] = pose.orientation.vector
                        saveLabelStuck()
                    }
                    return pose.position
                }
                if labelStuck[item.id] != nil {
                    labelStuck[item.id] = nil
                    saveLabelStuck()
                }
                return proposed
            }
            // Concepts move freely in all axes.
            guard item.kind == .cited || item.kind == .citedDeep else { return proposed }
            // Citations stay on their year's Z no matter what. Prefer
            // the canonical timeline table; if that's missing for any
            // reason, pin to the item's own Z — or the drag's start Z
            // as a last resort. This way a citation can never escape its
            // time slot under any circumstance.
            let z = citedTimelineZ[item.id]
                ?? item.position?.z
                ?? startPosition.z
            var held = proposed
            held.z = z
            return held
        }
        view = view.constructorConnectionModelEntity {
            // The citation lines — Author's connection entity.
            ModelEntity.connection(
                size: 0.0022,
                // Mid-grey, barely there: visible only when two or more
                // papers stand selected. Lines to a shared citation wear
                // green instead (the tint the shared card asks for).
                color: Color(white: 0.5).opacity(0.02),
                connectionOptions: .none,
                materialMode: .none)
        }
        view = view.shouldEnableNode { item in
            // Sphere Simple (19 Nov 2026, Frode): the papers alone — for a
            // screenshot, nothing else drawn.
            if model.cardLook == .sphereSimple {
                return item.kind == .article && !item.isGhost && !item.isFaded
            }
            // Lifted words stand whatever else the room shows — a Focus,
            // a Show Only, the Reading Desk (2 Nov 2026) — unless the bar's
            // Snippets has put them away (9 Nov 2026).
            if item.id.hasPrefix("float:") { return model.snippetsShown }
            // A colour chosen on the colour key stands through every Focus.
            // (Not through a reading's Focus, 16 Nov 2026.)
            if item.id.hasPrefix(Self.tagHubPrefix) { return model.readingDeskDocID == nil }
            // No group names in the room for now (16 Nov 2026, Frode): a
            // Shape's labels — its authors, themes, people, rows — stand
            // away; `groupLabelsShown` brings them back.
            if item.id.hasPrefix(Self.shapeLabelPrefix), !Self.groupLabelsShown { return false }
            // Focus — the Reading Desk — puts the frames' cards away too.
            if model.readingDeskDocID != nil, Self.isConceptPill(item) { return false }
            // A frame's members stand while it does (16 Nov 2026, Frode),
            // whatever else the room hides; they wait while it is folded or
            // being moved and resized.
            if RoomFrames.shared.standsInFrame(item.id) { return true }
            if RoomFrames.shared.isWaiting(item.id) { return false }
            // Carried off a panel (18 Nov 2026, Frode): it stands where it was
            // let go, whatever the room hides.
            if RoomFrames.shared.panelLoose.contains(item.id) { return true }
            // Authors off in the bar (16 Nov 2026, Frode): no loose person's
            // card stands, however it came — pulled from a card or put in. One
            // pulled out of a frame is the frame's, and stands.
            // (Since the bar's Authors went, 19 Nov 2026, people stand as
            // every other concept does.)
            // A concept just pulled out stands where it was let go.
            if pulledConceptIDs.contains(item.id) { return true }
            // The Concepts menu's Hide All Concepts puts every pill away.
            if Self.isConceptPill(item), !model.conceptsShown { return false }
            guard model.readingDeskDocID == nil else { return false }
            // A relation lit on a paper's star is a Focus of its own: only
            // the paper and the cards the relation reaches stand, until it
            // is tapped again, the star's Un-Focus, or the paper let go.
            // (Images is the paper's gallery, not a relation: the room
            // stays whole for it.)
            if let relationShown, relationShown.only, relationShown.title != "Images" {
                return item.id == relationShown.from || relationShown.ids.contains(item.id)
                    || keeps.contains(item.id)
            }
            // A concept's own Focus: only that concept and the articles
            // it touches stand; everything unconnected steps away.
            if let focusedConceptID {
                return item.id == focusedConceptID
                    || focusedConceptArticleIDs.contains(item.id)
            }
            // Focus: hide everything except selected items and anything
            // directly connected to them via the citation graph. The
            // explicit Focus outranks the two-selected overlap rule
            // below — it used to lose to it, so Focus with exactly two
            // articles selected appeared to do nothing.
            if focusMode {
                guard !selected.isEmpty else { return true }
                if item.isSelected { return true }
                // Whatever stands connected in the room stays with it: a
                // Gather's star, a Connects or Show Only's cards, a chosen
                // colour's papers, a label's lines (2 Nov 2026).
                if keeps.contains(item.id) { return true }
                // What a chosen card's lit relation reaches — a Gather's
                // star above all — stays with it.
                if let relationShown, relationShown.title != "Images",
                   selectedIDs.contains(relationShown.from),
                   relationShown.ids.contains(item.id) { return true }
                // A selected item references this one (e.g. article → citation).
                if selectedCite.contains(item.id) { return true }
                // This item references a selected item (e.g. citation → its citing article).
                if item.citedIDs.contains(where: selectedIDs.contains) {
                    return true
                }
                return false
            }
            // With exactly 2 articles raised the wall no longer narrows
            // here: what the pair does not share stands FADED instead
            // (EPUBMapItem.isFaded, set in journalItems), so the shared
            // citations read against the rest. (29 Sep 2026.)
            return true
        }
        view = view.shouldDrawConnectionForNode { item in
            guard model.readingDeskDocID == nil else { return false }
            let n = selectedArticleCount
            // 2+ selected: custom colored lines (3+) or no lines (2).
            // Single selection keeps the default hallway weave.
            return item.isSelected && n < 2
        }
        view = view.connectedNodesToNode { item in
            // Lines appear only when two or more articles are selected —
            // a single selection raises citations silently, no weave.
            guard selectedArticleCount >= 2 else { return [] }

            switch item.kind {
            case .cited:
                // Forward only: the raised rank of what it cites.
                return items.filter { item.citedIDs.contains($0.id) }
            case .citedDeep:
                // A selected raised card weaves among citations alone:
                // the citations that raised it, the works whose
                // references name it, and the visible cards its own
                // references name — the documents stay out of it.
                let wallID = "cited:" + item.id.dropFirst("deep:".count)
                let links = deepLinks[item.id]
                return items.filter {
                    $0.kind != .article
                        && ($0.citedIDs.contains(item.id)
                            || $0.citedIDs.contains(wallID)
                            || links?.inbound.contains($0.id) == true
                            || links?.outbound.contains($0.id) == true)
                }
            case .article:
                return items.filter { $0.isShared && item.citedIDs.contains($0.id) }
            case .concept:
                return []
            }
        }
        view = view.onTapNode { tapCount, item in
            handleTap(count: tapCount, on: item)
        }
        // The Z control: a two-hand pinch anywhere on the Map. Out
        // stretches the time-spread deeper into the room; in gathers
        // it back. One pinch, one step.
        view = view.onPinchOut {
            stepCitedDepth(deeper: false)
        }
        view = view.onPinchIn {
            stepCitedDepth(deeper: true)
        }
        view = view.defaultMaxWidth(100.0)
        view = view.defaultNodePosition([0.0, 1.4, -1.2])
        view = view.onSetupContent { content in
            armMenu.install(in: content)
            // Only Overlap steps in only when common ground stands.
            armMenu.setChipVisible(Self.onlyOverlapChipID, false)
            armMenu.setChipVisible(Self.revealConceptsChipID, false)
            // Select's kinds wait folded until the parent pinch.
            armMenu.setChipVisible(Self.selectCitationsChipID, false)
            armMenu.setChipVisible(Self.selectDocumentsChipID, false)
            armMenu.setChipVisible(Self.selectTopicsChipID, false)
            armMenu.setChipVisible(Self.selectConceptsChipID, false)
            // (The note pad that rode the wrist is not declared at
            // all now — see the chips above.)
            // Show's families wait folded until the chip is pinched.
            updateShowChips()
            // And so do the right arm's two fans — Layout's options
            // and the saved slots.
            updateWatchChips()
            // Every family of Show — the lanes and graph walls among
            // them — wears its standing from the first frame, so a
            // timeline or wall left on last session reads active
            // straight away. updateShowChips above has done it.
            conceptLadder.install(in: content)
            faceTurner.install()
            // The room's own surfaces, read from the first frame: a
            // card lifted a minute from now needs the walls already
            // known, not scanned at the moment of the drop.
            roomSurfaces.install()
            installFrames(in: content)
            // The room's main axis for a shaken reading (16 Nov 2026): the
            // normal of its largest wall found.
            // Pin and Set Aside under a reading, as on the closed card.
            readerPanels.pileButton = { [model] docID, setAside in
                AnyView(ReaderPileButton(model: model, docID: docID, setAside: setAside))
            }
            readerPanels.poseButton = { [model] docID in
                AnyView(ReaderPoseButton(model: model, docID: docID))
            }
            readerPanels.focusButton = { [model] docID in
                AnyView(ReaderFocusButton(model: model, docID: docID))
            }
            // Author's writing pad controls under a reading (29 Nov 2026).
            readerPanels.padBar = { [model, openWindow] docID, onBack in
                AnyView(ReaderPadBar(model: model, docID: docID, onBack: onBack, onAsk: {
                    // The reading assistant, about this article.
                    model.assistantFocusID = docID
                    openWindow(id: "volume-assistant")
                }))
            }
            readerPanels.padClose = { docID, onClose in
                AnyView(ReaderPadCircle(symbol: "xmark", action: onClose).help("Close — fold the reading into its card"))
            }
            readerPanels.padPose = { [model] docID in
                AnyView(ReaderPadPoseCircle(model: model, docID: docID))
            }
            readerPanels.padTypeRow = { AnyView(ReaderPadTypeRow()) }
            readerPanels.isScaling = { [model] docID in model.scalingReadings.contains(docID) }
            // A reading laid flat rests on the table under it (18 Nov 2026).
            readerPanels.tableBelow = { [roomSurfaces] place in
                roomSurfaces.tableTop(under: place)
            }
            readerPanels.tableSpot = { [roomSurfaces] head, forward in
                roomSurfaces.tableSpot(before: head, facing: forward)
            }
            readerPanels.headPose = { [faceTurner] in faceTurner.headPose() }
            readerPanels.roomAxis = { [roomSurfaces] in
                roomSurfaces.surfaces()
                    .filter { !$0.isFloor && !$0.isSeatOrTable && abs($0.normal.y) < 0.3 }
                    .max { $0.halfWidth * $0.halfHeight < $1.halfWidth * $1.halfHeight }?.normal
            }
            // The lit endnote's line (16 Nov 2026): what joins a note to its
            // mark, read off the model each frame.
            readerPanels.endnoteLink = { [model] docID in
                guard let shelf = model.endnoteShelves[docID], let focus = shelf.focus, shelf.markParagraph != nil,
                      let card = model.endnoteGeometry.cards[docID + "|" + focus],
                      let strip = model.endnoteGeometry.strips[docID],
                      let mark = model.endnoteGeometry.marks[docID],
                      let page = model.figureGeometry.size(ofPage: docID) else { return nil }
                return (card, strip, mark, page)
            }
            rubberBalls.install(in: content, surfaces: roomSurfaces)
            // A ball come to rest stays where it lies.
            // Done bouncing (18 Nov 2026, Frode): the ball glides home — to
            // the slot it was taken from, or where it stood when struck — and
            // its ghost goes.
            rubberBalls.onRest = { id, _, start in
                // Balls that come to rest together go home together: one
                // save and one rebuild for the lot, not one per ball (19 Nov
                // 2026 review — a dropped set rebuilt the room once a ball).
                let first = cardSizes.resting.isEmpty
                cardSizes.resting.append((id, start))
                guard first else { return }
                Task { @MainActor in
                    let batch = cardSizes.resting
                    cardSizes.resting = []
                    var moved: [EPUBMapItem] = []
                    for (id, start) in batch {
                        guard var item = items.first(where: { $0.id == id }) else { continue }
                        item.position = liftedCards[id]?.home ?? start
                        liftedCards[id] = nil
                        moved.append(item)
                    }
                    guard !moved.isEmpty else { return }
                    saveLiftedCards()
                    NodeGlide.open()
                    keepPlacements(of: moved)
                    savePlacedNow()
                    reload()
                }
            }
            sankeyWallLeft.install(in: content)
            sankeyWallRight.install(in: content)
            floorBandLeft.install(in: content)
            floorBandMiddle.install(in: content)
            floorBandRight.install(in: content)
            floorDecadeLines.install(in: content)
            readerPanels.install(in: content)
            asideCards.install(in: content)
            // A room just made has no readings open in it: any left listed
            // from a room closed with readings standing are let go, or
            // their cards would stay away (16 Nov 2026 — the room's Fold,
            // not the reading view, now takes a reading off the list).
            model.openDocIDs.removeAll()
            model.openDocCitations.removeAll()
            spatialModels.install(in: content)
            citationLines.install(in: content)
            transpoint.install(in: content)
            selectedCitationLines.install(in: content)
            conceptConnectionLines.install(in: content)
            citedToDeepLines.install(in: content)
            relateLines.install(in: content)
            dustSeed.install(in: content)
            smokePuffs.install(in: content)
            connectorSpindles.install(in: content)
            connectorSpindles.sizes = cardSizes
            twoHandPinch.install(in: content)
            // Summoned from the node the left hand pinched on: already its
            // first end, the fire trailing from it to the dust.
            twoHandPinch.onSummon = { place, node in
                dustSeed.spawn(at: place)
                dustSeed.bind(to: node)
            }
            twoHandPinch.nodeAt = { point in dustNode(at: point) }
            // Still pinched, the right hand draws the dust where it goes.
            twoHandPinch.onCarry = { place in dustSeed.dust?.position = place }
            // Let go over another node, the connection is made.
            twoHandPinch.onRelease = { dropDust() }
            twoHandPinch.allowed = { [fistGrab] in !fistGrab.anyFist }
            rebuildSpindles()
            cardTick.install(in: content,
                             faceTurner: faceTurner,
                             lines: [selectedCitationLines,
                                     conceptConnectionLines,
                                     citedToDeepLines,
                                     relateLines,
                                     dustSeed,
                                     connectorSpindles],
                             // Lifted cards billboard at the NODE — the
                             // tick yaws card AND collision toward the
                             // head, so gaze can take a lifted card
                             // from any side; everything else stands
                             // upright.
                             anyLifted: { !liftedCards.isEmpty || !labelStuck.isEmpty
                                 || !cardSizes.labelIDs.isEmpty || RoomFrames.shared.hasMembers },
                             // Every label in the room turns to the reader —
                             // a colour's name, a Shape's group, a keyword —
                             // unless it rests on a wall (2 Nov 2026).
                             liftedFacesHead: { cardSizes.labelIDs.contains($0) },
                             // A card that has taken a real surface
                             // keeps that surface's pose instead.
                             stuckOrientation: {
                                 // In a frame: facing out of it.
                                 RoomFrames.shared.orientation(of: $0)
                                     ?? (liftedCards[$0]?.stuck ?? labelStuck[$0]).map(simd_quatf.init(vector:))
                             })
            cardTick.targetScale = { [cardSizes] in cardSizes.targetScale[$0] }
            cardTick.ceilingHeight = { [roomSurfaces] in roomSurfaces.ceilingHeight() ?? MapCardTick.usualCeiling }
            chandelier.ceilingHeight = { [roomSurfaces] in roomSurfaces.ceilingHeight() }
            chandelier.headPose = { [faceTurner] in faceTurner.headPose() }
            chandelier.install(in: content)
            roomChandelier.install(in: content)
            cardTick.faceShift = { [spaceJelly] node in spaceJelly.faceShift(node) }
            cardTick.stillOpen = { id in
                items.first(where: { $0.id == id }).map { $0.isSelected && $0.showsAbstract } ?? false
            }
            // Align to Room's wall: a wall-classified vertical plane on
            // the one tracking session, read when the chip is tapped.
            let roomWall = AnchorEntity(.plane(.vertical, classification: .wall,
                                               minimumBounds: SIMD2<Float>(1, 1)))
            content.add(roomWall)
            roomWallAnchor = roomWall
            // A landing desk for lifted cards, beside the wall.
            let desk = AnchorEntity(.plane(.horizontal, classification: .table,
                                           minimumBounds: SIMD2<Float>(0.4, 0.4)))
            content.add(desk)
            deskAnchor = desk
            fistChooser.install(in: content)
            spaceJelly.install(in: content)
            fistGrab.install(
                in: content,
                grip: { palm in
                    cardSizes.fistNodes = nil
                    spaceJelly.grip = palm
                    spaceJelly.takeHold()
                    if FistGrab.offersChits {
                        fistChooser.show(above: palm, facing: faceTurner.headPosition())
                    }
                    fistDepth.begin(items: items,
                                    citationsNearPlane: citedSpace.z(agePlace: 0) + spaceShift.z)
                },
                settle: {
                    fistChooser.hide()
                },
                move: { proposed, part in
                    // Time keeps its order: the citations stand behind
                    // the papers that cite them, however either is carried.
                    let delta = fistDepth.allowed(proposed, carrying: part)
                    // Live: carry the chosen part by the fist's motion.
                    // The lines follow on their own each frame. A card
                    // stuck to a real surface stays with the room, not
                    // the carried space.
                    // What the fist carries is worked out once a hold, not
                    // every frame (19 Nov 2026 review): every node of the
                    // space but a surface-stuck card and what stands in a
                    // panel or frame (19 Nov 2026, Frode), and which are
                    // documents.
                    let carried = cardSizes.fistNodes ?? {
                        let documents = Set(items.filter { $0.kind == .article }.map(\.id))
                        let nodes = content.entities.compactMap { entity -> (entity: Entity, isDocument: Bool)? in
                            guard entity.components.has(MapSpaceNodeComponent.self) else { return nil }
                            let id = entity.components[EPUBNodeIDComponent.self]?.id
                            if let id, liftedCards[id]?.stuck != nil { return nil }
                            if let id, RoomFrames.shared.standsInFrame(id) { return nil }
                            return (entity, id.map(documents.contains) ?? false)
                        }
                        cardSizes.fistNodes = nodes
                        return nodes
                    }()
                    for (entity, isDocument) in carried {
                        switch part {
                        case .everything: break
                        case .documents: if !isDocument { continue }
                        case .citations: if isDocument { continue }
                        }
                        entity.position += delta
                        // Its face hangs back on a spring, and catches up.
                        spaceJelly.carry(entity, by: delta)
                    }
                    return delta
                },
                release: { carried, part in
                    cardSizes.fistNodes = nil
                    spaceJelly.letGo()
                    switch part {
                    case .everything: commitSpaceShift(carried)
                    case .documents: commitDocumentsShift(carried)
                    case .citations: commitCorridorShift(carried)
                    }
                })
        }
        view = view.onTapEntity { entity in
            // A pinch out in the room, off every reading's page: their
            // selections, spheres, menus and cards go (29 Nov 2026, Frode).
            model.dismissSelectionsStamp += 1
            return handleArmTap(on: entity)
        }
        return view
    }

    /// The card's face — rasterized by the engine onto the node plane;
    /// the box beneath provides the paper. Cited works read a step
    /// quieter than the journal's own; a Set Aside card collapses to
    /// its title alone; a pinned card wears the pin.
    /// The supersample: faces lay out at four times their design size
    /// and the entity scales them back down by four, the way the chips
    /// render 22pt type at 0.32 scale — text rasterized large and
    /// shrunk stays sharp; text rasterized small and grown goes soft.
    /// Every point constant in cardFace and nodeMaxWidth wears it.
    private static let crisp: CGFloat = 4

    /// Half-size cards: the room holds more, the words still read at
    /// arm's length. One rule for the engine's raster ruler and the
    /// live attachment face alike, so they wrap identically.
    private func nodeMaxWidth(for item: EPUBMapItem) -> CGFloat {
        if item.isAside { return 85.0 * Self.crisp }
        // An open card is a tenth wider: its full title and every author
        // have a little more room to run. Choosing alone changes nothing
        // but the border (15 Nov 2026, Frode; was any chosen card).
        // A fifth wider again (16 Nov 2026, Frode): 1.32, was 1.1.
        // Every paper in the Exhibition reads open, so wears the same width.
        let open = (item.isSelected && item.showsAbstract) || item.isExhibited
        let chosen: CGFloat = open && !item.isGhost ? 1.32 : 1.0
        switch item.kind {
        case .article: return 100.0 * chosen * item.widthScale * Self.crisp
        case .cited: return 75.0 * chosen * Self.crisp
        case .citedDeep: return 60.0 * chosen * Self.crisp
        case .concept: return 240.0 * Self.crisp
        }
    }

    /// The tallest a long document's paper grows: 9 points of extra
    /// air above AND below the words, so the longest paper in a journal
    /// stands about two fifths taller than the shortest. The row pitch
    /// (cardSize + 5 cm) is unchanged, so even the tallest card keeps
    /// three good centimetres from its neighbour below.
    private static let lengthRise: CGFloat = 9
    private static func lengthRise(for item: EPUBMapItem) -> CGFloat {
        guard item.kind == .article, !(item.isSelected && item.showsAbstract),
              !item.isGhost, !item.isAside,
              let share = item.lengthShare else { return 0 }
        // Under Relative Size the length shows in the width; the sheet
        // rises only a little (9 Nov 2026).
        let rise = item.widthScale != 1 ? lengthRise * 0.35 : lengthRise
        return rise * CGFloat(max(0, min(1, share)))
    }

    /// The title up to its colon — the working name, not the subtitle.
    private func shortTitle(_ title: String) -> String {
        title.components(separatedBy: ":")[0]
            .trimmingCharacters(in: .whitespaces)
    }

    /// The first author alone, an ellipsis standing for the rest; the
    /// byline's year suffix (" · 2023") rides along untouched.
    /// The authors as faces (2 Nov 2026): closed, a row of small round
    /// faces (four at most, then "+n"), an author without one by name;
    /// chosen, every author larger, each with their name beneath.
    @ViewBuilder
    private func authorFaceRow(_ faces: [EPUBMapItem.AuthorFace], selected: Bool, s: CGFloat) -> some View {
        let shown = selected ? faces : Array(faces.prefix(4))
        let size = (selected ? 13 : 8) * s
        HStack(alignment: .top, spacing: (selected ? 3 : 1.6) * s) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, face in
                VStack(spacing: 0.8 * s) {
                    if let path = face.path, let image = CardImages.image(path: path, maxPixel: 160) {
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: size, height: size)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 0.4 * s))
                    } else if !selected {
                        Text(face.name)
                            .font(.system(size: 5 * s))
                            .foregroundStyle(Color.white.opacity(0.65))
                            .lineLimit(1)
                            .frame(height: size)
                    } else {
                        Circle()
                            .fill(Color.white.opacity(0.12))
                            .frame(width: size, height: size)
                            .overlay(Text(face.name.split(separator: " ").compactMap(\.first).map(String.init).joined())
                                .font(.system(size: 4.5 * s, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.7)))
                    }
                    if selected {
                        Text(face.name)
                            .anchorPreference(key: AuthorAnchors.self, value: .bounds) { [face.name: $0] }
                            .font(.system(size: 3.8 * s))
                            .foregroundStyle(Color.white.opacity(0.65))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .frame(width: size * 1.6)
                    }
                }
            }
            if faces.count > shown.count {
                Text("+\(faces.count - shown.count)")
                    .font(.system(size: 5 * s))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .frame(height: size)
            }
        }
    }

    private func shortByline(_ byline: String) -> String {
        let parts = byline.components(separatedBy: " \u{00B7} ")
        let year = parts.count > 1 ? " \u{00B7} " + parts[1] : ""
        let names = parts[0]
            .replacingOccurrences(of: " and ", with: ",")
            .replacingOccurrences(of: " & ", with: ",")
            .replacingOccurrences(of: ";", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = names.first else { return parts[0] + year }
        return (names.count > 1 ? first + "…" : first) + year
    }

    /// withAbstract: the fine print belongs to the default FRONT face
    /// alone — the turned back face carries only title and byline.
    @ViewBuilder private func cardFace(for item: EPUBMapItem,
                                       withAbstract: Bool = true) -> some View {
        let s = Self.crisp
        if item.isGhost {
            // The lifted card's held place: its title's first line
            // alone, very transparent — a slot, not a card. No frame:
            // the faint words themselves are the marker.
            Text(shortTitle(item.title))
                .font(bodyFont(item, size: 6 * s, weight: .semibold))
                .foregroundStyle(roomInk(item, Color.white).opacity(0.6))
                .lineLimit(1)
                .padding(.horizontal, 7 * s)
                .padding(.vertical, 5 * s)
                .opacity(0.35)
        } else if item.wearsLook && item.look.isRound {
            colorSphere(for: item)
        } else if item.wearsLook && item.look == .titles {
            colorTitle(for: item)
        } else if item.wearsLook && item.look == .covers {
            coverFace(for: item)
        } else if item.wearsLook && item.look == .fast {
            fastFace(for: item)
        } else if item.isAside {
            // The whole slip fades — the words too, not just the paper.
            Text(shortTitle(item.title))
                .font(bodyFont(item, size: 5.5 * s, weight: .semibold))
                .foregroundStyle(roomInk(item, Color.white))
                .lineLimit(1)
                .padding(.horizontal, 5 * s)
                .padding(.vertical, 3 * s)
                // The same chip glass as the standing cards, faint.
                // Shaped glass, not a material fill: in a live
                // attachment a material paints the whole backing
                // surface square — this API clips it to the corners.
                .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 5 * s))
                // The side rails are away for now: the glass alone
                // names the slip's edges (17 Sep 2026).
                .opacity(0.5)
        } else if item.id.hasPrefix(Self.noteItemPrefix) {
            // A note wears the shape of the pad it came off — the
            // watch's proportions — with the words written across it.
            // Empty, it is a blank pad and says only what it is.
            VStack(alignment: .leading, spacing: 0) {
                if item.title.isEmpty {
                    Text("Note")
                        .font(roomFont(item, size: 6 * s, weight: .semibold, design: .rounded))
                        .foregroundStyle(roomInk(item, Color.white).opacity(0.35))
                } else {
                    Text(item.title)
                        .font(roomFont(item, size: 6.5 * s, design: .rounded))
                        .foregroundStyle(roomInk(item, Color.white))
                        .multilineTextAlignment(.leading)
                        .lineLimit(8)
                }
            }
            .padding(7 * s)
            // 80 × 98 points at the crisp factor — 8 cm of paper in the
            // room, in the pad's own proportions.
            .frame(width: 80 * s, height: 98 * s, alignment: .topLeading)
            .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 10 * s))
            .overlay(
                RoundedRectangle(cornerRadius: 10 * s)
                    .strokeBorder(Color.white.opacity(item.isSelected ? 0.75 : 0.25),
                                  lineWidth: (item.isSelected ? 1.6 : 0.6) * s)
            )
        } else if item.id.hasPrefix(Self.galleryItemPrefix) {
            // A gallery card: the picture alone, framed by a hairline —
            // gold while chosen.
            if let path = item.imagePath, let image = CardImages.image(path: path, maxPixel: 900) {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 150 * s, maxHeight: 120 * s)
                    .clipShape(RoundedRectangle(cornerRadius: 4 * s))
                    .overlay(RoundedRectangle(cornerRadius: 4 * s)
                        .strokeBorder(item.isSelected ? XRColourRoles.selection.color
                                                      : Color.white.opacity(0.3),
                                      lineWidth: (item.isSelected ? 1.6 : 0.6) * s))
            } else {
                Text("Picture not found")
                    .font(roomFont(item, size: 6 * s, design: .default))
                    .foregroundStyle(roomInk(item, Color.white).opacity(0.6))
                    .padding(6 * s)
            }
        } else if item.id.hasPrefix(Self.tagHubPrefix) {
            colourHub(for: item)
        } else if isPersonConcept(item) {
            // One card for a person, whichever way they came into the room —
            // and always so in an Authors frame (16 Nov 2026, Frode).
            personCard(item)
        } else if Self.isConceptPill(item) {
            // A concept in the room is a pill (15 Nov 2026, Frode), as in
            // Knowledge Space and Author: its name in an outline capsule on
            // a dark fill, edged in its kind's colour, firmer when chosen.
            // A concept naming a person whose face the Mac gathered wears
            // that face (16 Nov 2026): one thing for one person.
            ConceptPill(name: item.title, colour: model.conceptKindColour(item.title),
                        selected: item.isSelected, scale: s,
                        picture: model.portraitPaths[model.portraitKey(for: item.title)])
        } else if Self.isSpatialLabel(item) {
            // A label is words in the air, not a card: larger type, no
            // pane, no border — a soft shadow keeps it legible against
            // the room. Chosen, it turns warm gold (1 Nov 2026).
            // Under Retro a label speaks in the palette: its text colour, its
            // line colour while chosen.
            let ink = retroPalette(item).map { item.isSelected ? $0.line : $0.text }
                ?? (item.isSelected ? XRColourRoles.selection.color
                : item.id.hasPrefix(Self.tagHubPrefix) || item.id.hasPrefix(Self.shapeLabelPrefix)
                    ? Self.color(hex: item.paintColours.first ?? "#FFFFFF")
                : Color.white)
            VStack(spacing: 3 * s) {
                // A person's group (Authors, People): their face above the
                // name, when one is known.
                if Self.isPersonLabel(item), let path = item.imagePath,
                   let face = CardImages.image(path: path, maxPixel: 320) {
                    Image(uiImage: face)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 44 * s, height: 44 * s)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(ink.opacity(0.6), lineWidth: 1 * s))
                }
                // A Landscape's colour is a mountain top.
                if item.id.hasPrefix(Self.shapeLabelPrefix + RoomShape.landscape.rawValue + ".") {
                    Image(systemName: "mountain.2.fill")
                        .font(roomFont(item, size: 30 * s, design: .default))
                        .foregroundStyle(ink)
                }
                Text(item.title)
                    .font(roomFont(item, size: 22 * s, weight: .semibold, design: .serif))
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.center)
                if !item.author.isEmpty {
                    Text(item.author)
                        .font(roomFont(item, size: 10 * s, design: .serif))
                        .foregroundStyle(ink.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
            }
            .shadow(color: .black.opacity(0.6), radius: 3 * s)
            // A wider margin and a faint pane behind the words (9 Nov
            // 2026, Frode): the label is easier to take with the eyes and
            // the hand, and still reads as words in the air.
            .padding(.horizontal, 14 * s)
            .padding(.vertical, 9 * s)
            .background(RoundedRectangle(cornerRadius: 12 * s).fill(Color.white.opacity(0.07)))
            .frame(maxWidth: 320 * s)
        } else if item.kind == .concept {
            // The arm chips' glass, in the concepts' own serif voice.
            // Real material — this face rides a live attachment now,
            // so the pane blurs the room behind it like the chips do.
            VStack(spacing: 4 * s) {
                Text(item.title)
                    .font(roomFont(item, size: 12 * s, weight: .semibold, design: .serif))
                    .foregroundStyle(roomInk(item, Color.white))
                    .multilineTextAlignment(.center)
                if !item.author.isEmpty {
                    Text(item.author)
                        .font(roomFont(item, size: 9 * s, design: .serif))
                        .foregroundStyle(roomInk(item, Color.white).opacity(0.65))
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 14 * s)
            .padding(.vertical, 10 * s)
            .frame(minWidth: 90 * s, maxWidth: 200 * s)
            // Selection sets the pane solid — glass no more. The glass
            // itself is shaped (not a material fill, which paints the
            // attachment's backing square past the corners).
            .background {
                if item.isSelected {
                    RoundedRectangle(cornerRadius: 14 * s)
                        .fill(Color(white: 0.12))
                }
            }
            .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 14 * s),
                                   displayMode: item.isSelected ? .never : .always)
            // No side rails: the concept pane wears one quiet rounded
            // border, brightening whole when selected.
            .overlay(
                RoundedRectangle(cornerRadius: 14 * s)
                    .strokeBorder(Color.white.opacity(item.isSelected ? 0.75 : 0.2),
                                  lineWidth: (item.isSelected ? 1.6 : 0.6) * s)
            )
        } else {
            // Half-size type for the half-size cards.
            let titleSize: CGFloat = switch item.kind {
            case .article: 7.5
            case .cited: 7
            case .citedDeep: 6
            case .concept: 6.5
            }
            // The arm chips themselves, verbatim: white ink on the
            // system's regular material with a hairline white edge.
            // Selection speaks exactly as an active chip does — the
            // border brightens and thickens, the card grows a touch
            // (the entity's scale, set in cardEntity).
            let selected = item.isSelected
            // What an open card shows — the Exhibition's too, though its
            // cards are not chosen: the border stays selection's alone.
            // Choosing alone shows nothing more (15 Nov 2026, Frode): the
            // full title and every author wait for the card to open.
            let open = (selected && item.showsAbstract) || item.isExhibited
            VStack(spacing: (item.kind == .citedDeep ? 1.5 : 2.5) * s) {
                // A paper with pictures wears its first as a thumbnail, so
                // it is known at a glance as the views change (1 Nov 2026).
                // Short enough to keep the wall's row pitch clear.
                // Card with Author (18 Nov 2026, Frode): the first author's
                // face where the cover stands, and no cover.
                if item.kind == .article, !item.isAside, item.look == .authorCards {
                    if let path = item.authorFaces.lazy.compactMap(\.path).first,
                       let face = CardImages.image(path: path, maxPixel: 320) {
                        Image(uiImage: face)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxHeight: 24 * s)
                            .clipShape(RoundedRectangle(cornerRadius: 2 * s))
                    }
                } else if item.kind == .article, !item.isAside, let path = item.imagePath,
                   let thumbnail = CardImages.image(path: path, maxPixel: 320) {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 24 * s)
                        .clipShape(RoundedRectangle(cornerRadius: 2 * s))
                }
                if let label = item.pieceLabel {
                    Text(label)
                        .font(.system(size: 4.5 * s, weight: .semibold))
                        .tracking(0.6 * s)
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                HStack(alignment: .firstTextBaseline, spacing: 2 * s) {
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 5 * s))
                            .foregroundStyle(XRColourRoles.pin.color)
                    }
                    // The working name and the first author carry the
                    // card; selection opens the FULL title and every
                    // author's name — and, on a paper, its abstract.
                    // Not bold: a card carries one title and nothing
                    // competes with it, so weight is asked to do work
                    // the card's own size already does. (18 Sep 2026.)
                    Text(open ? item.title : shortTitle(item.title))
                        .font(retroPalette(item) == nil ? AppFonts.body(titleSize * s, weight: .regular)
                              : .system(size: titleSize * s * 0.92, design: .monospaced))
                        .foregroundStyle(Color.white)
                }
                // Chosen or open: every author, and where the paper stands
                // in its series. Closed: the first authors alone, then the
                // paper's first sentence, small, in serif (1 Nov 2026).
                // Card with Author wears the face once, where the cover stands:
                // no small faces as well — the names (18 Nov 2026, Frode).
                if !item.authorFaces.isEmpty, item.look != .authorCards {
                    authorFaceRow(item.authorFaces, selected: open, s: s)
                    if open, let stamp = item.stamp {
                        Text(stamp)
                            .font(.system(size: 5.5 * s))
                            .foregroundStyle(Color.white.opacity(0.65))
                    }
                } else if open {
                    // Open, each author's name its own words (16 Nov 2026),
                    // so each can be pinched out of the card as a concept
                    // (`AuthorAnchors`, `authorHandles`).
                    let names = paperAuthors(item.id)
                    if names.isEmpty {
                        Text(([item.author] + [item.stamp].compactMap { $0 }).joined(separator: " · "))
                            .font(.system(size: 5.5 * s))
                            .foregroundStyle(Color.white.opacity(0.65))
                    } else {
                        let line = HStack(spacing: 2 * s) {
                            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                                Text(name + (index < names.count - 1 ? "," : ""))
                                    .anchorPreference(key: AuthorAnchors.self, value: .bounds) { [name: $0] }
                            }
                        }
                        VStack(spacing: 1 * s) {
                            ViewThatFits(in: .horizontal) {
                                line
                                VStack(spacing: 1 * s) {
                                    ForEach(names, id: \.self) { name in
                                        Text(name)
                                            .anchorPreference(key: AuthorAnchors.self, value: .bounds) { [name: $0] }
                                    }
                                }
                            }
                            if let stamp = item.stamp { Text(stamp) }
                        }
                        .font(.system(size: 5.5 * s))
                        .foregroundStyle(Color.white.opacity(0.65))
                    }
                } else {
                    Text(shortByline(item.author))
                        .font(.system(size: 5.5 * s))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
                // Its categories: a small rectangle of each colour, in the
                // tags' order (set on the Mac, 2 Nov 2026).
                if !item.paintColours.isEmpty {
                    if (selected && item.showsAbstract) || item.isExhibited {
                        // Open: each colour names its category beside it, in
                        // small sans-serif (2 Nov 2026) — in a row, or one
                        // under another when the row will not fit.
                        let chips = ForEach(Array(item.paintColours.enumerated()), id: \.offset) { _, hex in
                            HStack(spacing: 1 * s) {
                                RoundedRectangle(cornerRadius: 0.6 * s)
                                    .fill(Self.color(hex: hex))
                                    .frame(width: 7 * s, height: 2.4 * s)
                                Text(model.tags.tags.first { $0.color == hex }?.name ?? "")
                                    .font(.system(size: 3.8 * s))
                                    .foregroundStyle(Color.white.opacity(0.7))
                                    .lineLimit(1)
                            }
                        }
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 3 * s) { chips }
                            VStack(alignment: .leading, spacing: 1 * s) { chips }
                        }
                        .padding(.top, 0.8 * s)
                    } else {
                        HStack(spacing: 1.2 * s) {
                            ForEach(Array(item.paintColours.enumerated()), id: \.offset) { _, hex in
                                RoundedRectangle(cornerRadius: 0.6 * s)
                                    .fill(Self.color(hex: hex))
                                    .frame(width: 7 * s, height: 2.4 * s)
                            }
                        }
                        .padding(.top, 0.8 * s)
                    }
                }
                if !open, !item.showsAbstract, let sentence = item.firstSentence {
                    Text(sentence)
                        .font(.system(size: 4.6 * s, design: retroPalette(item) == nil ? .serif : .monospaced))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.top, 0.8 * s)
                }
                // A cited work's gravest warning, worn where it is seen
                // from across the room.
                if let warning = item.warning {
                    Text(warning)
                        .font(.system(size: 5 * s, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 3 * s)
                        .padding(.vertical, 1 * s)
                        .background(Capsule().fill(item.warningIsAlarm
                                                   ? XRColourRoles.warningAlarm.color
                                                   : XRColourRoles.warningCaution.color))
                }
                // The abstract waits to be asked for — a chosen paper's
                // Abstract button does it now, as a citation's always
                // has (29 Sep 2026; the paper used to open it with
                // selection itself).
                if withAbstract && !item.abstract.isEmpty,
                   (selected && item.showsAbstract) || item.isExhibited {
                    // The full abstract in fine print — readable
                    // without stepping right up to the card.
                    // In the system's serif, New York (1 Nov 2026).
                    Text(item.abstract)
                        .font(.system(size: 5.8 * s, design: retroPalette(item) == nil ? .serif : .monospaced))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .multilineTextAlignment(.leading)
                        .padding(.top, 1.5 * s)
                }
            }
            .multilineTextAlignment(.center)
            // Retro: every ink tinted to the palette's text colour (white
            // takes it whole, greys a dimmer shade), in a monospaced hand.
            .colorMultiply(item.paintColours.isEmpty ? (retroPalette(item)?.text ?? .white) : .white)
            .fontDesign(retroPalette(item) == nil ? nil : .monospaced)
            // Relative Size's width (9 Nov 2026): the card fills the width
            // its paper's length gives it, short title or long.
            .frame(minWidth: item.widthScale != 1 ? (100 * item.widthScale - 16) * s : nil)
            .padding(.horizontal, (item.kind == .article ? 8 : 7) * s)
            // A long paper is a taller sheet: the length's share of the
            // journal's range buys up to `lengthRise` more points of
            // paper above and below the words, which stay their own
            // size and stay centred on it. A chosen card drops the rise
            // — it is already growing a fifth and opening its abstract,
            // and two growths at once read as a glitch.
            .padding(.vertical, ((item.kind == .article ? 6 : 5)
                                 + Self.lengthRise(for: item)) * s)
            // Selection sets the pane solid — glass no more. The glass
            // itself is shaped (not a material fill, which paints the
            // attachment's backing square past the corners).
            .background {
                // With Colours on, a paper's colours outrank Retro's black.
                // A lifted card wears its pane too (10 Nov 2026): without one
                // an open paper carried off its plane stood as words over its
                // dark slab, and read as greyed out.
                if retroPalette(item) != nil && item.paintColours.isEmpty {
                    RoundedRectangle(cornerRadius: 8 * s).fill(Color.black)
                } else if !item.paintColours.isEmpty {
                    // (A lifted card keeps its colours too — off its slot it
                    // stood black on its dark slab, 2 Nov 2026.)
                    // A paper's categories as its ground (2 Nov 2026): a
                    // soft mosaic of their colours — gradients, no blur, so
                    // a room of hundreds stays light — dimmed under the words.
                    ZStack {
                        RoundedRectangle(cornerRadius: 8 * s).fill(Color(white: 0.08))
                        Self.mosaic(item.paintColours)
                            .opacity(0.62)
                            .clipShape(RoundedRectangle(cornerRadius: 8 * s))
                        RoundedRectangle(cornerRadius: 8 * s)
                            .fill(Color.black.opacity(open ? 0.42 : 0.36))
                    }
                } else if open {
                    // Open, chosen or not (11 Nov 2026), it reads at full
                    // contrast: the solid pane, nothing of the room behind.
                    RoundedRectangle(cornerRadius: 8 * s)
                        .fill(Color(white: 0.12))
                } else {
                    // Papers and citations stand on a solid, nearly opaque
                    // ground (1 Nov 2026) — the words read cleanly while
                    // the views change, and no card pays for a live blur
                    // of the room behind it: hundreds of glass panes were
                    // the GPU's heaviest load in a series room.
                    RoundedRectangle(cornerRadius: 8 * s)
                        .fill(Color(white: 0.1).opacity(0.88))
                }
            }
            .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 8 * s),
                                   displayMode: (selected || item.isLifted || item.kind == .article
                                                 || item.kind == .cited || item.kind == .citedDeep)
                                       ? .never : .always)
            // A chosen paper or citation wears a white border (2 Nov 2026),
            // as a chosen note or label does, so what is in hand reads at a
            // glance across the room.
            .overlay {
                if let retro = retroPalette(item) {
                    // Retro: edged in the palette's line colour, brighter
                    // and heavier when chosen.
                    RoundedRectangle(cornerRadius: 8 * s)
                        .strokeBorder(retro.line.opacity(selected ? 1 : 0.7), lineWidth: (selected ? 1.6 : 0.7) * s)
                } else if selected {
                    RoundedRectangle(cornerRadius: 8 * s)
                        .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.6 * s)
                }
            }
            // The side rails are away for now (17 Sep 2026). What a
            // chosen card wears instead: the solid dark pane above,
            // and the fifth it grows by. A LIFTED card carries no pane
            // at all — its words print straight onto the extruded slab.
        }
    }

    /// A colour chosen on the colour key, standing in the room (2 Nov
    /// 2026): the category's name in its colour, how many papers wear it,
    /// in a frame of the colour — no bullet — where the
    /// lines from those papers converge. Chosen, the frame turns white.
    @ViewBuilder private func colourHub(for item: EPUBMapItem) -> some View {
        let s = Self.crisp
        let colour = Self.color(hex: item.paintColours.first ?? "#FFFFFF")
        VStack(spacing: 3 * s) {
            Text(item.title)
                .font(roomFont(item, size: 10 * s, weight: .semibold, design: .serif))
                .foregroundStyle(colour)
                .multilineTextAlignment(.center)
            Text(item.author)
                .font(roomFont(item, size: 5 * s, design: .default))
                .foregroundStyle(roomInk(item, Color(white: 0.75), dimmed: 0.75))
        }
        .padding(.horizontal, 9 * s)
        .padding(.vertical, 6 * s)
        .background(RoundedRectangle(cornerRadius: 8 * s).fill(Color(white: 0.07).opacity(0.94)))
        .overlay(RoundedRectangle(cornerRadius: 8 * s)
            .strokeBorder(item.isSelected ? Color.white.opacity(0.9) : colour, lineWidth: 1.4 * s))
    }

    /// Color Spheres' face: room for the sphere — a real one, made in
    /// `cardEntity` (`sphereEntity`) — and the title beneath, nothing more.
    /// Chosen, a white ring round the sphere and the full title; opened,
    /// the paper's full card comes back (2 Nov 2026).
    @ViewBuilder private func colorSphere(for item: EPUBMapItem) -> some View {
        let s = Self.crisp
        // Sphere Simple (19 Nov 2026, Frode): the bare sphere until chosen;
        // chosen, its title and authors beneath — never a ring.
        let simple = item.look == .sphereSimple
        if simple {
            VStack(spacing: 3 * s) {
                Color.clear
                    .frame(width: Self.sphereDiameter * s, height: Self.sphereDiameter * s)
                if item.isSelected {
                    Text(item.title)
                        .font(bodyFont(item, size: 5.5 * s, weight: .regular))
                        .foregroundStyle(roomInk(item, Color.white))
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .frame(maxWidth: 70 * s)
                    let names = item.author.components(separatedBy: " \u{00B7} ")[0]
                    if !names.isEmpty {
                        Text(names)
                            .font(roomFont(item, size: Self.sphereBylineSize * s, design: .default))
                            .foregroundStyle(roomInk(item, Color(white: 0.75), dimmed: 0.75))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .frame(maxWidth: 70 * s)
                    }
                }
            }
            .padding(.top, Self.sphereTopPad * s)
            .padding([.horizontal, .bottom], 2 * s)
        } else {
        VStack(spacing: 3 * s) {
            Color.clear
                .frame(width: Self.sphereDiameter * s, height: Self.sphereDiameter * s)
                .overlay {
                    if item.isSelected {
                        Circle()
                            .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.4 * s)
                            .frame(width: (Self.sphereDiameter + 6) * s, height: (Self.sphereDiameter + 6) * s)
                    }
                }
            Text(item.isSelected && item.showsAbstract ? item.title : shortTitle(item.title))
                .font(bodyFont(item, size: 5.5 * s, weight: .regular))
                .foregroundStyle(roomInk(item, Color.white))
                // Sphere Simple: no shadow to render.
                .shadow(color: .black.opacity(item.look == .sphereSimple ? 0 : 0.6),
                        radius: item.look == .sphereSimple ? 0 : 1.5 * s)
                .multilineTextAlignment(.center)
                .lineLimit(item.isSelected && item.showsAbstract ? 4 : 2)
                .frame(maxWidth: 70 * s)
            if item.isSelected && item.showsAbstract {
                lookByline(item, size: Self.sphereBylineSize * s, width: 70 * s)
            }
        }
        .padding(.top, Self.sphereTopPad * s)
        .padding([.horizontal, .bottom], 2 * s)
        }
    }

    /// The authors beneath a sphere or a coloured title, in light grey:
    /// the first (and "…" for more) while closed, every one when chosen.
    @ViewBuilder private func lookByline(_ item: EPUBMapItem, size: CGFloat, width: CGFloat) -> some View {
        let names = item.author.components(separatedBy: " \u{00B7} ")[0]
        if !names.isEmpty {
            let open = item.isSelected && item.showsAbstract
            Text(open ? names : shortByline(names))
                .font(roomFont(item, size: size, design: .default))
                .foregroundStyle(roomInk(item, Color(white: 0.75), dimmed: 0.75))
                .multilineTextAlignment(.center)
                .lineLimit(open ? 3 : 1)
                .frame(maxWidth: width)
        }
    }

    /// A paper with no category, as a sphere or a coloured title: dark grey.
    static let uncolouredGrey: CGFloat = 0.3

    static let sphereBylineSize: CGFloat = 4.4
    static let titleBylineSize: CGFloat = 5

    /// A sphere's diameter and the room above it on its face, in face
    /// points before the crisp factor (1000 to the metre at rest).
    static let sphereDiameter: CGFloat = 30
    static let sphereTopPad: CGFloat = 5

    /// The real sphere of a Color Spheres paper: lit, slightly glossy, its
    /// categories' colours wrapped round it in soft bands (grey when it has
    /// none), at the place its face keeps clear. The colours arrive a beat
    /// after the sphere — the texture is made once per set of colours.
    private func sphereEntity(for item: EPUBMapItem, facePoints: CGSize, grown: Float) -> ModelEntity {
        let crisp = Float(Self.crisp)
        // Face points to metres on this card: the face stands at
        // 1.36 / crisp × grown, attachments at 1360 points to the metre.
        let metres = grown / (1000 * crisp)
        let radius = Float(Self.sphereDiameter) / 2 * crisp * metres
        let centreFromTop = Float(Self.sphereTopPad + Self.sphereDiameter / 2) * crisp
        let y = (Float(facePoints.height) / 2 - centreFromTop) * metres
        var plain = PhysicallyBasedMaterial()
        let first = item.paintColours.first.map { Self.uiColor(hex: $0) } ?? UIColor(white: Self.uncolouredGrey, alpha: 1)
        plain.baseColor = .init(tint: first)
        let blob = item.look == .blobs
        // A blob is soft: matte, a little see-through, a touch larger. A
        // solid sphere is hard: glassy-smooth, fully coated, a touch larger.
        let solid = item.look == .solid
        plain.roughness = .init(floatLiteral: blob ? 0.62 : solid ? 0.12 : 0.32)
        // Sphere Simple: no clear coat to light.
        plain.clearcoat = .init(floatLiteral: blob ? 0.15 : solid ? 1 : item.look == .sphereSimple ? 0 : 0.6)
        if blob { plain.blending = .transparent(opacity: .init(floatLiteral: 0.86)) }
        let sphere = ModelEntity(mesh: .generateSphere(radius: radius * (blob ? 1.12 : solid ? 1.08 : 1)), materials: [plain])
        sphere.position = SIMD3<Float>(0, y, radius * 0.25)
        // Turned a little, so the bands run round it as it faces the reader.
        sphere.orientation = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(0, 1, 0))
        if blob {
            // The blob squashes and stretches about a pivot of its own
            // (MapCardTick), the ball within keeping its bands' turn.
            let pivot = ModelEntity()
            pivot.position = sphere.position
            sphere.position = .zero
            pivot.addChild(sphere)
            var phase: Float = 0
            for byte in item.id.utf8 { phase = (phase * 31 + Float(byte)).truncatingRemainder(dividingBy: 6.283) }
            pivot.components.set(BlobComponent(radius: radius, colours: Set(item.tagColors), phase: phase))
            if item.paintColours.count > 1 {
                let colors = item.paintColours
                Task { @MainActor in
                    guard let texture = await SphereTextures.texture(for: colors) else { return }
                    var material = plain
                    material.baseColor = .init(tint: .white, texture: .init(texture))
                    sphere.model?.materials = [material]
                }
            }
            return pivot
        }
        if item.paintColours.count > 1 {
            let colors = item.paintColours
            Task { @MainActor in
                guard let texture = await SphereTextures.texture(for: colors) else { return }
                var material = plain
                material.baseColor = .init(tint: .white, texture: .init(texture))
                sphere.model?.materials = [material]
            }
        }
        if solid {
            // A rubber ball's pivot (RubberBalls): it squashes where the
            // ball strikes, the ball within rolling.
            let pivot = ModelEntity()
            pivot.position = sphere.position
            sphere.position = .zero
            pivot.addChild(sphere)
            pivot.components.set(SolidBallComponent(radius: radius * 1.08))
            return pivot
        }
        return sphere
    }

    static func uiColor(hex: String) -> UIColor {
        let (r, g, b) = OrigamiTags.Tag(id: "", name: "", color: hex, words: []).rgb
        return UIColor(red: r, green: g, blue: b, alpha: 1)
    }

    /// Color Titles' face: the title alone, its letters in the paper's
    /// categories' colours (white when it has none) with soft edges — a
    /// blurred copy of the same colours glowing under the crisp letters.
    /// Chosen, the full title on a faint dark pane, ringed in white.
    @ViewBuilder private func colorTitle(for item: EPUBMapItem) -> some View {
        let s = Self.crisp
        // Open, the full title; chosen alone, only the ring (15 Nov 2026).
        let open = item.isSelected && item.showsAbstract
        let label = Text(open ? item.title : shortTitle(item.title))
            .font(roomFont(item, size: 9 * s, weight: .semibold, design: .serif))
            .multilineTextAlignment(.center)
            .lineLimit(open ? 5 : 3)
        VStack(spacing: 2 * s) {
        Group {
            if item.paintColours.isEmpty {
                label.foregroundStyle(Color(white: Self.uncolouredGrey))
            } else {
                // The colours blend softly within the letters; nothing
                // glows past their edges.
                label
                    .foregroundStyle(Color.clear)
                    .overlay { Self.mosaic(item.paintColours).mask(label) }
            }
        }
            if open { lookByline(item, size: Self.titleBylineSize * s, width: 100 * s) }
        }
        .frame(maxWidth: 100 * s)
        .padding(.horizontal, 6 * s)
        .padding(.vertical, 4 * s)
        .background {
            if open {
                RoundedRectangle(cornerRadius: 8 * s).fill(Color.black.opacity(0.45))
            }
        }
        .overlay {
            if item.isSelected {
                RoundedRectangle(cornerRadius: 8 * s)
                    .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.6 * s)
            }
        }
    }

    /// Fast's face (8 Nov 2026): the title in white on a flat dark plate,
    /// a thin strip of the paper's colours along its foot, a white edge
    /// when chosen. Nothing here may need a backdrop — no glass, no
    /// material, no shadow: it is measured as the card's size, then baked
    /// once into the plate's picture (`FastPlates`), never shown live.
    @ViewBuilder private func fastFace(for item: EPUBMapItem) -> some View {
        let s = Self.crisp
        let shape = RoundedRectangle(cornerRadius: 5 * s)
        Text(shortTitle(item.title))
            .font(roomFont(item, size: 7 * s, weight: .semibold, design: .default))
            .foregroundStyle(roomInk(item, Color.white))
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .frame(maxWidth: 100 * s)
            .padding(.horizontal, 6 * s)
            .padding(.vertical, 6 * s)
            .background(shape.fill(Color(white: 0.16)))
            .overlay(alignment: .bottom) {
                if !item.paintColours.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(Array(item.paintColours.enumerated()), id: \.offset) { _, hex in
                            Color(uiColor: Self.uiColor(hex: hex))
                        }
                    }
                    .frame(height: 2 * s)
                    .padding(.horizontal, 5 * s)
                }
            }
            .overlay {
                if item.isSelected {
                    shape.strokeBorder(Color.white.opacity(0.85), lineWidth: 1.4 * s)
                }
            }
            .clipShape(shape)
    }

    /// A Fast paper's plates: one unlit plane each side, back to back, the
    /// face baked into their picture. They stand plain dark at once and
    /// take the picture a beat later (it is made once per face and kept).
    private func fastPlates(for item: EPUBMapItem, facePoints: CGSize,
                            size: SIMD2<Float>) -> Entity {
        let plates = Entity()
        // Rounded as the face is: 5 points at the crisp factor, in metres.
        let perPoint = size.x / max(Float(facePoints.width), 1)
        let radius = min(5 * Float(Self.crisp) * perPoint, min(size.x, size.y) / 2)
        let mesh = MeshResource.generatePlane(width: size.x, height: size.y, cornerRadius: radius)
        let plain = UnlitMaterial(color: UIColor(white: 0.16, alpha: 1))
        let front = ModelEntity(mesh: mesh, materials: [plain])
        front.position = SIMD3<Float>(0, 0, 0.001)
        let back = ModelEntity(mesh: mesh, materials: [plain])
        back.position = SIMD3<Float>(0, 0, -0.001)
        back.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0))
        plates.addChild(front)
        plates.addChild(back)
        let key = [item.title, item.paintColours.joined(separator: ","),
                   item.isSelected ? "chosen" : "", item.retro ?? "",
                   "\(Int(facePoints.width))x\(Int(facePoints.height))"].joined(separator: "|")
        let view = fastFace(for: item)
            .frame(width: facePoints.width, height: facePoints.height)
        Task { @MainActor in
            guard let texture = await FastPlates.texture(key: key, view: view) else { return }
            var material = UnlitMaterial()
            // Opaque: the plane's own rounded corners are the face's, so
            // no blending (and no sorting) is needed.
            material.color = .init(tint: .white, texture: .init(texture))
            front.model?.materials = [material]
            back.model?.materials = [material]
        }
        return plates
    }

    /// Covers' face (4 Nov 2026): the paper's cover — the picture Author
    /// made for it, or, where the book gives none, the key-sentence cover
    /// the reader draws in its colours (`KeySentenceCover`) — so there is
    /// never a paper without one. The title beneath; chosen, a white edge,
    /// the full title and its authors. A cover is its colours, so they show
    /// whether the bar's Colours is on or not.
    @ViewBuilder private func coverFace(for item: EPUBMapItem) -> some View {
        let s = Self.crisp
        let shape = RoundedRectangle(cornerRadius: 3 * s)
        VStack(spacing: 3 * s) {
            Group {
                if let path = item.coverPath, let image = CardImages.image(path: path, maxPixel: 700) {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    KeySentenceCover(
                        sentence: item.keySentence ?? item.firstSentence ?? shortTitle(item.title),
                        byline: shortByline(item.author.components(separatedBy: " \u{00B7} ")[0]),
                        colors: item.tagColors, seed: item.id,
                        chosenByAI: item.keySentence != nil && item.keySentenceByAI,
                        width: Self.coverWidth * s)
                }
            }
            .frame(width: Self.coverWidth * s, height: Self.coverHeight * s)
            .clipShape(shape)
            .overlay {
                if item.isSelected { shape.strokeBorder(Color.white.opacity(0.9), lineWidth: 1.6 * s) }
            }
            Text(item.isSelected && item.showsAbstract ? item.title : shortTitle(item.title))
                .font(bodyFont(item, size: 5 * s, weight: .regular))
                .foregroundStyle(roomInk(item, Color.white))
                .shadow(color: .black.opacity(0.6), radius: 1.5 * s)
                .multilineTextAlignment(.center)
                .lineLimit(item.isSelected && item.showsAbstract ? 4 : 2)
                .frame(maxWidth: Self.coverWidth * s + 30 * s)
            if item.isSelected && item.showsAbstract {
                lookByline(item, size: Self.titleBylineSize * s, width: Self.coverWidth * s + 30 * s)
            }
        }
        .padding(2 * s)
    }

    /// A cover's size on its face, in face points before the crisp factor:
    /// Author's 3 : 4, sized so the cover AND its two-line title stand
    /// within one row of the wall (`rowPitch`, about 10 cm), clear of the
    /// cover beneath (4 Nov 2026; was 60 × 80, whose titles the next row
    /// hid). About 4.7 × 6.3 cm in the room, the title under it.
    static let coverWidth: CGFloat = 30
    static let coverHeight: CGFloat = 40

    /// A soft mosaic of colours: one band of them across the top, the same
    /// turned half round across the bottom, the two melting into each other
    /// down the card — every edge a gradient, never a line.
    @ViewBuilder static func mosaic(_ hexes: [String]) -> some View {
        let colors = hexes.map(color(hex:))
        let top = colors.count == 1 ? [colors[0], colors[0]] : colors
        let turned = colors.count < 2 ? top
            : Array(colors[(colors.count / 2)...] + colors[..<(colors.count / 2)])
        ZStack {
            LinearGradient(colors: top, startPoint: .topLeading, endPoint: .bottomTrailing)
            LinearGradient(colors: turned, startPoint: .bottomLeading, endPoint: .topTrailing)
                .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
        }
    }

    /// A "#RRGGBB" colour.
    static func color(hex: String) -> Color {
        let tag = OrigamiTags.Tag(id: "", name: "", color: hex, words: [])
        let (r, g, b) = tag.rgb
        return Color(red: r, green: g, blue: b)
    }

    /// The Retro palette a card wears, if any.
    /// Retro reaches all the room's words (9 Nov 2026), not the papers'
    /// alone: labels, citations, concepts, notes, snippets, the titles under
    /// spheres — monospaced, in the palette's text colour.
    private func roomFont(_ item: EPUBMapItem, size: CGFloat, weight: Font.Weight = .regular,
                          design: Font.Design) -> Font {
        .system(size: size, weight: weight, design: retroPalette(item) == nil ? design : .monospaced)
    }

    private func bodyFont(_ item: EPUBMapItem, size: CGFloat, weight: Font.Weight) -> Font {
        retroPalette(item) == nil ? AppFonts.body(size, weight: weight)
            : .system(size: size, weight: weight, design: .monospaced)
    }

    /// The words' ink: the palette's text colour under Retro — dimmed as the
    /// grey it stands for was — else the room's own.
    private func roomInk(_ item: EPUBMapItem, _ normal: Color, dimmed: Double = 1) -> Color {
        retroPalette(item).map { $0.text.opacity(dimmed) } ?? normal
    }

    private func retroPalette(_ item: EPUBMapItem) -> VisionModel.RetroPalette? {
        item.retro.flatMap { name in VisionModel.RetroPalette.all.first { $0.name == name } }
    }

    /// The area a closed Color Title's letters cover, in face points at its
    /// own font (9-point semibold serif, `colorTitle`): the run's width laid
    /// in lines of at most 100 points, no more than its three lines, times
    /// the font's line height. Only the ratios between titles matter.
    static func titleInkArea(_ title: String) -> Float {
        let base = UIFont.systemFont(ofSize: 9, weight: .semibold)
        let font = base.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 9) } ?? base
        let width = (title as NSString).size(withAttributes: [.font: font]).width
        return Float(min(width, 3 * 100) * font.lineHeight)
    }

    /// Size by Length: the shortest paper of its plane at three quarters
    /// of a card, the longest half as large again — by the square root of
    /// its share, so the middling lengths spread.
    static func lengthScale(_ share: Double?) -> Float {
        guard let share else { return 1 }
        // 0.8 for the shortest to 1.45 for the longest (9 Nov 2026; was
        // 0.75–1.5 in both directions, before the width took its share).
        return 0.8 + 0.65 * Float(max(0, min(1, share))).squareRoot()
    }

    /// Relative Size's width on a card: 0.9 for the shortest to 1.35 for the
    /// longest — on top of the size above, so the longest paper's card is
    /// nearly twice as wide as an even one, and its title wraps shorter.
    static func lengthWidth(_ share: Double?) -> CGFloat {
        guard let share else { return 1 }
        return 0.9 + 0.45 * CGFloat(max(0, min(1, share))).squareRoot()
    }

    /// How far a card rests off a real surface it sticks to: flush, a
    /// breath clear so the two never fight (2 Nov 2026; was 1–1.5 cm).
    static let flushGap: Float = 0.004

    /// How far an open card stands forward of where it stands closed.
    static let openCardLift: Float = 0.03

    private func cardEntity(for item: EPUBMapItem, texturedPlane: ModelEntity)
        -> (modelEntity: ModelEntity?, collisionShape: ShapeResource) {
        // The cards ARE the chits now: the visible face is a live
        // SwiftUI attachment — the same ViewAttachmentComponent the
        // arm chips ride — so its .regularMaterial is the system's
        // real blurred glass, not a raster imitation (an ImageRenderer
        // has no backdrop and bakes materials out black). The raster
        // plane the engine hands us serves only as the tape measure —
        // it measured the supersampled face, so divide the crisp factor
        // back out for the card's true size.
        let rawExtents = texturedPlane.visualBounds(relativeTo: nil).extents
        let extents = rawExtents / Float(Self.crisp)
        // The measured face in points (the raster's 1000 to the metre)
        // — the attachment surface is pinned to exactly this, so the
        // live layout can never outgrow it and clip the words.
        let facePoints = CGSize(width: CGFloat(rawExtents.x) * 1000,
                                height: CGFloat(rawExtents.y) * 1000)

        // An invisible body keeps visualBounds honest for the engine's
        // attachment anchoring — a live face can report zero until the
        // system lays it out.
        var ghost = UnlitMaterial()
        ghost.color = .init(tint: .clear)
        ghost.blending = .transparent(opacity: 0.0)
        // Unseen, and it must hide nothing either: a body that writes depth
        // cuts any face turned through it — a sphere's billboarded title
        // was sliced at odd angles by its own card's box (2 Nov 2026).
        ghost.writesDepth = false
        // Choosing no longer grows a card (15 Nov 2026, Frode): its border
        // says it is chosen; its size stays as it stood.
        var grown: Float = 1.0
        // And every document card stands a little larger than that,
        // chosen or not: the front row is what the room is for. The
        // face's layout is untouched — this magnifies the whole card,
        // body and words alike, so nothing re-wraps.
        if item.kind == .article, !item.isGhost {
            grown *= Self.documentCardMagnify
        }
        // The card's size as it stands unchosen — the star menu's gap.
        // Size by Length: the whole card, body and words, at its paper's size.
        // A concept in a frame stands at the frame's scale (16 Nov 2026).
        if (item.kind == .article && !item.isGhost) || item.kind == .concept { grown *= item.sizeScale }
        cardSizes.base[item.id] = SIMD2(extents.x, extents.y)
            * (item.kind == .article && !item.isGhost ? Self.documentCardMagnify * item.sizeScale : 1)
        cardSizes.shown[item.id] = SIMD2(extents.x * grown, extents.y * grown)
        // An open card's face rides forward of its node by this much.
        let lift: Float = item.isSelected && item.showsAbstract && !item.isGhost ? item.openLift : 0
        let holder = ModelEntity(
            mesh: .generateBox(width: extents.x * grown,
                               height: extents.y * grown, depth: 0.004),
            materials: [ghost])

        // Attachments lay out at 1360 points to the metre; the raster
        // ruler used 1000 — 1.36 keeps every card its familiar size,
        // divided by the crisp factor the supersampled face carries.
        let scale: Float = 1.36 / Float(Self.crisp) * grown
        func faceAttachment(back: Bool) -> ViewAttachmentComponent {
            ViewAttachmentComponent(
                // The fine-print abstract stands on the front alone;
                // the back carries just the title and byline (shorter,
                // so it floats centred in the same pinned frame).
                rootView: cardFace(for: item, withAbstract: !back)
                    // A presented concept gives its place to its definition.
                    .opacity(item.isPresented ? 0 : 1)
                    // As the chips do: the face never takes the pinch —
                    // the holder's collision does, and the concept
                    // buttons beneath keep their own taps.
                    .allowsHitTesting(false)
                    // Save its authors' names on an open card's front (16 Nov
                    // 2026, Frode): each name a handle to pinch and pull out
                    // into the room as a concept.
                    .overlayPreferenceValue(AuthorAnchors.self) { anchors in
                        if !back, item.kind == .article, item.isSelected, item.showsAbstract {
                            authorHandles(anchors, item: item, faceScale: Float(1.36 / Self.crisp) * grown,
                                          holder: holder, lift: lift)
                        }
                    }
                    .frame(maxWidth: nodeMaxWidth(for: item))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: facePoints.width, height: facePoints.height))
        }
        func face(back: Bool) -> Entity {
            let entity = Entity()
            // Named so the face turner can find the pair each frame:
            // glass is see-through, so only the side toward the reader
            // may stand — both lit would read as text through text.
            entity.name = back ? CardFaceTurner.backName : CardFaceTurner.frontName
            // The back is made the first time the reader sees the card
            // from behind (CardFaceTurner) — most never are, and a live
            // attachment per card is the room's dearest cost.
            if !back { entity.components.set(faceAttachment(back: false)) }
            entity.scale = SIMD3<Float>(repeating: scale)
            entity.position = SIMD3<Float>(0, 0, back ? -0.003 : 0.003)
            if back {
                // The same face on the card's back, turned to read — a
                // reader deep in the corridor looks back at standing text.
                entity.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0))
                entity.isEnabled = false
            }
            return entity
        }
        // An open card stands forward of the wall, toward the reader
        // (1 Nov 2026): everything seen of it rides one child, moved
        // `openCardLift` out along the card's facing, while the node —
        // its saved place, its timeline depth — stays where it is.
        let body = Entity()
        body.name = MapCardTick.bodyName
        // Gather's half strength, worn from the build when it stands.
        if cardTick.dimmedIDs.contains(item.id) {
            body.components.set(OpacityComponent(opacity: MapCardTick.dimmedOpacity))
        }
        body.position = SIMD3<Float>(0, 0, lift)
        holder.addChild(body)
        // Fast (8 Nov 2026): no live face at all — the plates alone, so no
        // face turner, no byline waiting beneath. Opened, it is a card.
        let fast = item.wearsLook && item.look == .fast
        if fast {
            body.addChild(fastPlates(for: item, facePoints: facePoints,
                                     size: SIMD2(extents.x * grown, extents.y * grown)))
        }
        if !fast {
        let frontFace = face(back: false)
        let backFace = face(back: true)
        // Color Spheres: the words beneath a sphere turn to the reader
        // wherever they stand (2 Nov 2026) — the sphere itself looks the
        // same from every side.
        if item.wearsLook && item.look.isRound {
            frontFace.components.set(BillboardComponent())
            backFace.components.set(BillboardComponent())
        }
        body.addChild(frontFace)
        body.addChild(backFace)
        if item.wearsLook && item.look.isRound {
            body.addChild(sphereEntity(for: item, facePoints: facePoints, grown: grown))
        }
        // A sphere's or a coloured title's authors wait beneath it, unseen,
        // until a finger touches it (MapCardTick); chosen, they stand in
        // the face itself (2 Nov 2026).
        if item.wearsLook, !(item.isSelected && item.showsAbstract), !item.author.isEmpty {
            let spheres = item.look.isRound
            let size = (spheres ? Self.sphereBylineSize : Self.titleBylineSize) * Self.crisp
            let byline = Entity()
            byline.components.set(ViewAttachmentComponent(
                rootView: lookByline(item, size: size, width: (spheres ? 70 : 100) * Self.crisp)
                    .fixedSize()
                    .allowsHitTesting(false)))
            byline.scale = SIMD3<Float>(repeating: scale)
            let metres = grown / (1000 * Float(Self.crisp))
            byline.position = SIMD3<Float>(0, -Float(facePoints.height) / 2 * metres - 0.005, 0.004)
            byline.isEnabled = false
            if spheres { byline.components.set(BillboardComponent()) }
            body.addChild(byline)
            holder.components.set(LookBylineComponent(byline: byline))
        }
        holder.components.set(CardFacesComponent(front: frontFace, back: backFace,
                                                 makeBack: .init { faceAttachment(back: true) }))
        }
        // Opening: the card unfolds — it begins folded flat along its
        // middle, like a sheet creased in half, and opens to full height
        // with its star around it, rather than appearing in one frame.
        // It comes forward as it unfolds.
        // Relative Size turned on or off, or a look that sizes differently:
        // the card is built at its new size and eases there from its old
        // one, rather than snapping (4 Nov 2026).
        let formerScale = cardSizes.shownScale[item.id]
        cardSizes.shownScale[item.id] = item.sizeScale
        cardSizes.builtScale[item.id] = item.sizeScale
        cardSizes.builtBase[item.id] = cardSizes.base[item.id]
        cardSizes.builtShown[item.id] = cardSizes.shown[item.id]
        holder.components.set(BuiltSizeComponent(scale: item.sizeScale))
        if let formerScale, abs(formerScale - item.sizeScale) > 0.001, item.sizeScale > 0,
           !cardSizes.unfolding.contains(item.id) {
            holder.scale = SIMD3<Float>(repeating: formerScale / item.sizeScale)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(16))
                var resized = holder.transform
                resized.scale = SIMD3<Float>(repeating: 1)
                holder.move(to: resized, relativeTo: holder.parent, duration: 0.45, timingFunction: .easeInOut)
            }
        }
        if cardSizes.unfolding.remove(item.id) != nil {
            holder.scale = SIMD3<Float>(1, 0.06, 1)
            body.position = .zero
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(16))
                var open = holder.transform
                open.scale = SIMD3<Float>(repeating: 1)
                holder.move(to: open, relativeTo: holder.parent, duration: 0.38, timingFunction: .easeOut)
                var forward = body.transform
                forward.translation = SIMD3<Float>(0, 0, lift)
                body.move(to: forward, relativeTo: holder, duration: 0.38, timingFunction: .easeOut)
                // Squashed no more (16 Nov 2026, Frode): another move on the
                // card mid-unfold — a glide to a new place takes the card's
                // transform as it stands, half folded — cut the unfold short,
                // and the card stayed flattened until opened again. Once the
                // unfold should be done, whatever is left of the fold goes.
                // Looked at three times: a glide begun mid-unfold runs half
                // a second and can land the fold again after the first look.
                for wait in [520, 480, 500] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    guard holder.parent != nil else { return }
                    let scale = holder.scale
                    if abs(scale.y - scale.x) > 0.01 || abs(scale.z - scale.x) > 0.01 {
                        holder.scale = SIMD3<Float>(repeating: scale.x)
                    }
                    if abs(body.position.z - lift) > 0.001 {
                        body.position = SIMD3<Float>(0, 0, lift)
                    }
                }
            }
        }
        // A floated passage always faces the reader — billboarded on
        // its face. (Lifted CARDS turn at the node instead, in
        // MapCardTick, so their collision turns with them and the gaze
        // can take them from any side.)
        // A colour key's marker too: it stands wherever the reader was
        // facing, and must read at once from wherever they now are.
        // (A colour key's marker turns to the reader in MapCardTick, unless
        // it rests on a wall — a billboard would turn it off the wall.)
        // (Fabien billboarding, 9 Nov 2026: a floated passage no longer
        // turns by itself either — it turns while carried, in MapCardTick,
        // and keeps the angle it was let go at.)
        // No slab behind a lifted card (15 Nov 2026, Frode): it read as
        // extra depth. A lifted card is as flat as any other.

        // A chosen concept stands in a 3D glass pill (16 Nov 2026, Frode),
        // Author's recipe (LiquidSurface.glassBody): a capsule as deep as it
        // is tall, its ends domed, clear and a little milky, the room's
        // light on its curves, a breath of its kind's colour — the words on
        // its face.
        if Self.isConceptPill(item), item.isSelected, !isPersonConcept(item) {
            body.addChild(Self.conceptGlass(width: extents.x * grown, height: extents.y * grown,
                                            tint: model.conceptKindColour(item.title)))
        }

        // A chosen citation is solid in the room, not only in paint: an
        // opaque slab between its faces, the colour of its dark pane,
        // so the lines it draws stop at it instead of showing through.
        // (The pane is drawn on a see-through attachment, which hides
        // nothing behind it on its own.)
        // An open paper is solid as well (2 Nov 2026): nothing of the room
        // or its lines shows through it while it is being read from.
        if (item.isSelected && (item.kind == .cited || item.kind == .citedDeep
            || (item.kind == .article && item.showsAbstract)))
            || (item.kind == .article && item.isExhibited) {
            // A breath inside the face (3%), so no edge of it can show past
            // the card's own frame should the live face lay out a hair
            // smaller than it measured.
            let width = extents.x * grown * 0.97
            let height = extents.y * grown * 0.97
            // Two flat panes, back to back, rounded exactly as the face is
            // (8 points at the crisp factor = 8 mm × grown). A 2 mm box
            // cannot round its corners past half its depth, so its square
            // corners stood out of the face's rounded ones.
            let radius = min(0.008 * grown, min(width, height) / 2)
            let mesh = MeshResource.generatePlane(width: width, height: height, cornerRadius: radius)
            let ink = UnlitMaterial(color: UIColor(white: 0.12, alpha: 1))
            let front = ModelEntity(mesh: mesh, materials: [ink])
            front.position = SIMD3<Float>(0, 0, 0.0008)
            let back = ModelEntity(mesh: mesh, materials: [ink])
            back.position = SIMD3<Float>(0, 0, -0.0008)
            back.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0))
            body.addChild(front)
            body.addChild(back)
        }

        let openFace = item.kind == .article && item.isSelected && item.showsAbstract && !item.isGhost
        // Set Aside slips fade whole — glass and words together.
        if item.isAside {
            holder.components.set(OpacityComponent(opacity: 0.4))
        }
        // A citation two raised papers do not share: dimmed whole, and
        // its pinch target shrunk to nothing, so the gaze and the hand
        // pass through it to the common ground.
        if item.isFaded {
            holder.components.set(OpacityComponent(opacity: 0.15))
        }
        // The fist carries every card; the connection lines re-lay
        // themselves from the cards each frame.
        holder.components.set(MapSpaceNodeComponent())
        holder.components.set(EPUBNodeIDComponent(id: item.id))
        // The body and the pinch target grow with the face, so the
        // gaze frame still fits a chosen card and its verbs still hang
        // clear beneath it (the attachment anchors on these bounds).
        // (Forward with the open card's face.)
        let shape = item.isFaded
            ? ShapeResource.generateBox(size: SIMD3<Float>(repeating: 0.0005))
            : ShapeResource.generateBox(size: SIMD3<Float>(
                extents.x * grown + 0.008, extents.y * grown + 0.008, openFace ? 0.004 : 0.012))
                // An open card's pinch target stands just behind its face
                // (16 Nov 2026), so a pinch on an author's name reaches the
                // name's own handle on the face; anywhere else on the card it
                // passes through the face to this, as before.
                .offsetBy(translation: SIMD3<Float>(0, 0, openFace ? lift - 0.0015 : lift))
        return (holder, shape)
    }

    /// One edge per selected concept per article carrying it, resolved
    /// by text mention — the same source the concept picks select by.
    private func conceptEdges() -> [(from: String, to: String)] {
        var edges: [(from: String, to: String)] = []
        // A relation chosen on a paper's star menu: a line from the
        // paper to every card it reaches. Results are only ever shown so
        // — by connection, never in a panel.
        if let relationShown {
            for id in relationShown.ids where id != relationShown.from {
                edges.append((from: relationShown.from, to: id))
            }
        }
        // A label chosen with Lines — a keyword, a Shape's group label, a
        // topic, a concept — threads to every paper it gathers. Only when
        // asked: choosing a label alone draws nothing (1 Nov 2026).
        // A colour key's marker, while chosen: a line to every paper of
        // its colour.
        for item in items where item.isSelected && (item.id.hasPrefix(Self.tagHubPrefix)
            || (item.id.hasPrefix(Self.shapeLabelPrefix) && !item.tagColors.isEmpty)) {
            for docID in labelMembers(item) { edges.append((from: item.id, to: docID)) }
        }
        for item in items where item.isSelected && keywordModes[item.id] == .lines {
            for docID in labelMembers(item) {
                edges.append((from: item.id, to: docID))
            }
        }
        // A chosen concept pill threads itself, unasked (15 Nov 2026,
        // Frode): to every paper using it, and to every other concept in
        // the room that shares a paper with it.
        // A chosen author's card is a concept now, threaded with the rest
        // below: to each of their papers and to the concepts sharing one.
        let pills = model.conceptsShown ? items.filter { Self.isConceptPill($0) && !$0.isGhost } : []
        // A card's concepts shown round it (its Concepts, 16 Nov 2026,
        // Frode): a line from the card to each of those concepts already
        // standing in the room.
        if let card = conceptPillsFor, items.contains(where: { $0.id == card }) {
            let named = Set(model.concepts(mentionedIn: card).map { ConceptTerm.normalise($0.term) })
            for pill in pills where named.contains(ConceptTerm.normalise(pill.title)) {
                edges.append((from: card, to: pill.id))
            }
        }
        // A chosen paper threads to its authors' cards (19 Nov 2026, Frode):
        // each author standing as a concept in the room or in a panel.
        let chosenPapers = items.filter { $0.isSelected && $0.kind == .article && !$0.isGhost }
        if !chosenPapers.isEmpty {
            // Each person's name forms worked out once, not once per paper.
            let people: [(id: String, keys: Set<String>)] = items.compactMap { item in
                guard !item.isGhost,
                      item.id.hasPrefix(Self.personItemPrefix) || isPersonConcept(item) else { return nil }
                var keys = Set(OrigamiPortraits.keys(item.title))
                if item.id.hasPrefix(Self.personItemPrefix) {
                    keys.insert(String(item.id.dropFirst(Self.personItemPrefix.count)))
                }
                return (item.id, keys)
            }
            for card in chosenPapers where !people.isEmpty {
                let authorKeys = Set(paperAuthors(card.id).flatMap { OrigamiPortraits.keys($0) })
                guard !authorKeys.isEmpty else { continue }
                for person in people where !person.keys.isDisjoint(with: authorKeys) {
                    edges.append((from: card.id, to: person.id))
                }
            }
        }
        for item in pills where item.isSelected && keywordModes[item.id] != .lines {
            let members = labelMembers(item)
            for docID in members { edges.append((from: item.id, to: docID)) }
            for other in pills where other.id != item.id
                && !labelMembers(other).isDisjoint(with: members) {
                edges.append((from: item.id, to: other.id))
            }
        }
        return edges
    }

    /// The arm's concept pick: select every article whose text carries
    /// the concept — additive, exactly as if each had been tapped, so
    /// their citation walls rise together and each card deselects
    /// individually.
    private func selectConcept(_ name: String) {
        let matches = model.articleIDs(mentioning: name)
        guard !matches.isEmpty else { return }
        for index in items.indices
        where items[index].kind == .article && matches.contains(items[index].id) {
            items[index].isSelected = true
            raisedArticleIDs.insert(items[index].id)
        }
        reload()
    }

    /// Select's unfolded kinds: Citations stands only while cited
    /// cards do — there is nothing to select on a quiet wall. Called
    /// on the parent pinch and again on every reload, so a rising or
    /// falling wall corrects the open column live. Each kind chip
    /// wears its standing — bright with the active border while its
    /// whole family is selected — and Select itself stays lit while
    /// any menu-made selection stands, so the folded menu still says
    /// something is chosen.
    private func updateSelectChips() {
        let citationsStand = items.contains {
            $0.kind == .cited || $0.kind == .citedDeep
        }
        armMenu.setChipVisible(Self.selectCitationsChipID,
                               selectOpen && citationsStand)
        armMenu.setChipVisible(Self.selectDocumentsChipID, selectOpen)
        armMenu.setChipVisible(Self.selectTopicsChipID, selectOpen)
        armMenu.setChipVisible(Self.selectConceptsChipID, selectOpen)
        armMenu.setChipActive(Self.selectCitationsChipID, selectKindStands(.citations))
        armMenu.setChipActive(Self.selectDocumentsChipID, selectKindStands(.documents))
        armMenu.setChipActive(Self.selectTopicsChipID, selectKindStands(.topics))
        armMenu.setChipActive(Self.selectConceptsChipID, selectKindStands(.concepts))
        armMenu.setChipActive(Self.selectChipID,
                              selectOpen || SelectKind.allCases.contains(where: selectKindStands))
    }

    /// The Select menu's choice as a toggle: a kind whose whole family
    /// already stands selected — its chip bright when the menu reopens
    /// — lets them all go; any other choice selects that kind alone.
    /// Either way the chosen menu folds away.
    private func toggleSelect(_ kind: SelectKind) {
        if selectKindStands(kind) {
            deselectKind(kind)
        } else {
            selectOnly(kind)
        }
        selectOpen = false
        updateSelectChips()
    }

    /// Whether the kind's whole family is selected — the shape only
    /// the Select menu makes, and the state its chip wears.
    private func selectKindStands(_ kind: SelectKind) -> Bool {
        let family = items.filter { matchesSelectKind(kind, $0) }
        return !family.isEmpty && family.allSatisfy(\.isSelected)
    }

    /// The menu-made selection let go, with the same tap semantics as
    /// deselecting by hand: citations retire their deep rank, a
    /// focused concept lifts its Focus.
    private func deselectKind(_ kind: SelectKind) {
        for index in items.indices where matchesSelectKind(kind, items[index]) {
            items[index].isSelected = false
        }
        if kind == .citations { deepParentIDs = [] }
        if kind == .concepts {
            focusedConceptID = nil
            focusedConceptArticleIDs = []
        }
        updateStandingChips()
        reload()
    }

    /// The bar's Deselect All (15 Nov 2026): every card let go, whatever
    /// its kind, with the tap semantics `deselectKind` keeps.
    private func deselectEverything() {
        letGoOf(Set(items.filter(\.isSelected).map(\.id)))
        for index in items.indices { items[index].isSelected = false }
        deepParentIDs = []
        focusedConceptID = nil
        focusedConceptArticleIDs = []
        selectOpen = false
        updateSelectChips()
        updateStandingChips()
        reload()
    }

    /// The bar's Select ▸ By Category (15 Nov 2026): the wall's articles
    /// carrying the category's colour, and those alone, raised as Select
    /// All raises its papers.
    private func selectCategory(_ color: String) {
        let chosen = Set(items.filter {
            matchesSelectKind(.documents, $0) && $0.tagColors.contains(color)
        }.map(\.id))
        guard !chosen.isEmpty else { return }
        raisedArticleIDs = chosen
        deepParentIDs = []
        focusedConceptID = nil
        focusedConceptArticleIDs = []
        letGoOf(Set(items.filter { $0.isSelected && !chosen.contains($0.id) }.map(\.id)))
        for index in items.indices { items[index].isSelected = chosen.contains(items[index].id) }
        selectOpen = false
        updateSelectChips()
        updateStandingChips()
        reload()
    }

    /// The bar's Select ▸ By Concept Kind (15 Nov 2026): the wall's
    /// articles naming any of the document's own concepts of that kind,
    /// and those alone, raised as a category's are.
    private func selectConceptKind(_ kind: String) {
        let names = model.roomTerms.filter { $0.kind == kind }.map(\.term)
        let naming = model.roomArticleIDs(mentioningAnyOf: names)
        let chosen = Set(items.filter { matchesSelectKind(.documents, $0) && naming.contains($0.id) }.map(\.id))
        guard !chosen.isEmpty else { return }
        raisedArticleIDs = chosen
        deepParentIDs = []
        focusedConceptID = nil
        focusedConceptArticleIDs = []
        letGoOf(Set(items.filter { $0.isSelected && !chosen.contains($0.id) }.map(\.id)))
        for index in items.indices { items[index].isSelected = chosen.contains(items[index].id) }
        selectOpen = false
        updateSelectChips()
        updateStandingChips()
        reload()
    }

    /// Select ▸ Articles, Other or Authors (16 Nov 2026, Frode): every card
    /// of the family, and those alone — Other the volume's appendices and
    /// records; Authors their cards, put into the room first if away.
    /// Papers chosen so raise their citations, as Select All's do.
    private func selectFamily(_ family: String) {
        let chosen: Set<String> = Set(items.filter { item in
            guard !item.isGhost, !item.isAside, !item.isFaded else { return false }
            switch family {
            case "articles": return matchesSelectKind(.documents, item)
            case "other": return item.kind == .article
                && model.piece(forDocID: item.id)?.zone == .appendices
            case "authors": return isPersonConcept(item)
            default: return false
            }
        }.map(\.id))
        guard !chosen.isEmpty else { return }
        raisedArticleIDs = Set(items.filter { chosen.contains($0.id) && $0.kind == .article }.map(\.id))
        deepParentIDs = []
        focusedConceptID = nil
        focusedConceptArticleIDs = []
        letGoOf(Set(items.filter { $0.isSelected && !chosen.contains($0.id) }.map(\.id)))
        for index in items.indices { items[index].isSelected = chosen.contains(items[index].id) }
        selectOpen = false
        updateSelectChips()
        updateStandingChips()
        reload()
        // Authors chosen draw their lines to their papers at once.
        conceptConnectionLines.rebuild(items: items, edges: conceptEdges())
    }

    /// What letting a card go by hand puts away, for cards let go together
    /// (16 Nov 2026): an open card folds, its star's relation (a Gather, a
    /// Show Only) goes, its concept pills and its keyword's mode end.
    private func letGoOf(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        abstractOpenIDs.subtract(ids)
        for index in items.indices where ids.contains(items[index].id) {
            items[index].showsAbstract = false
        }
        if let from = relationShown?.from, ids.contains(from) {
            relationShown = nil
            if galleryOf == from { galleryOf = nil }
        }
        if let pills = conceptPillsFor, ids.contains(pills) { conceptPillsFor = nil }
        for id in ids { keywordModes[id] = nil }
    }

    /// A card on the wall proper: in a volume's room, an article — not the
    /// opening pages or the appendices standing either side, which Select
    /// All and Layout leave where they are.
    private func standsOnWall(_ item: EPUBMapItem) -> Bool {
        item.kind == .article && (model.piece(forDocID: item.id)?.zone ?? .articles) == .articles
    }

    private func matchesSelectKind(_ kind: SelectKind, _ item: EPUBMapItem) -> Bool {
        guard !item.isGhost, !item.isFaded else { return false }
        return switch kind {
        case .documents: standsOnWall(item) && !item.isAside
        case .citations: item.kind == .cited || item.kind == .citedDeep
        // The topic magnets and floated passages are their own families
        // — Select's Concepts leaves them as they stand.
        case .concepts: item.kind == .concept && !item.id.hasPrefix("topic:")
            && !item.id.hasPrefix(Self.keywordItemPrefix) && !item.id.hasPrefix(Self.shapeLabelPrefix)
            && !item.id.hasPrefix("float:")
        // The magnets, which Concepts leaves alone, are a family of
        // their own — and now Select's own third kind.
        case .topics: item.kind == .concept && item.id.hasPrefix("topic:")
        }
    }

    // MARK: - Spatial notes

    /// A note's item id: the store's id behind this mark, the way
    /// floats and topics name themselves.
    private static let noteItemPrefix = "note:"

    /// The note a card stands for, if it stands for one.
    private func note(for itemID: String) -> SpatialNotes.Note? {
        guard itemID.hasPrefix(Self.noteItemPrefix) else { return nil }
        let id = String(itemID.dropFirst(Self.noteItemPrefix.count))
        return spatialNotes.first { $0.id == id }
    }

    /// A pad pulled off the wrist: a note comes into being where the
    /// hand let it go, and opens for writing at once.
    private func makeNote(at drop: SIMD3<Float>) {
        let place = drop - spaceShift
        let note = SpatialNotes.Note(
            venue: model.openJournalVenue ?? "",
            x: Double(place.x),
            // Never below the knee or above the reach — a note dropped
            // wildly still stands where it can be read.
            y: Double(min(max(place.y, 0.4), 2.2)),
            z: Double(place.z))
        SpatialNotes.save(note, community: model.index.folderURL)
        spatialNotes.append(note)
        reload()
        openNoteEditor(note)
    }

    /// The note's own panel, standing where the note stands: the words
    /// to type, the microphone to speak them, and the ways out.
    private func openNoteEditor(_ note: SpatialNotes.Note) {
        let panelID = "note-edit:" + note.id
        let at = SIMD3<Float>(Float(note.x), Float(note.y), Float(note.z))
            + spaceShift + SIMD3<Float>(0, 0, 0.08)
        readerPanels.open(
            docID: panelID,
            at: at,
            view: AnyView(
                SpatialNotePanel(
                    note: note,
                    write: { written in
                        var kept = note
                        kept.text = written
                        SpatialNotes.save(kept, community: model.index.folderURL)
                        if let index = spatialNotes.firstIndex(where: { $0.id == note.id }) {
                            spatialNotes[index] = kept
                        }
                        reload()
                    },
                    remove: {
                        SpatialNotes.delete(note, community: model.index.folderURL)
                        spatialNotes.removeAll { $0.id == note.id }
                        readerPanels.close(docID: panelID)
                        reload()
                    },
                    onClose: { readerPanels.close(docID: panelID) })),
            onClose: { readerPanels.close(docID: panelID) })
    }

    /// How many papers stand chosen — what decides whether a card
    /// offers its own verbs or the one verb that acts on many.
    private var selectedPaperCount: Int {
        items.filter {
            $0.kind == .article && $0.isSelected && !$0.isAside && !$0.isGhost
        }.count
    }

    /// A chosen card's one control: Unfold — the card opens to its
    /// abstract and its verbs, as two taps do.
    private func unfoldButton(for item: EPUBMapItem) -> some View {
        Button("Unfold") { toggleOpen(item) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(.caption)
            .scaleEffect(0.5, anchor: .top)
    }

    /// One relation a star menu offers: its name, the cards it reaches,
    /// whether a model inferred it, and its side — what the paper
    /// reaches out to on the left, what reaches back to it on the right.
    struct StarRelation: Identifiable {
        let title: String
        let ids: [String]
        let isAI: Bool
        let outward: Bool
        var id: String { title }
    }

    /// Every relation this paper has in the room, only those with a card
    /// to show: what it cites (raised as its citation wall), the papers
    /// citing it, the corpus record's Shares Sources and Similar and
    /// stances — and, until the record holds its own Similar, the series
    /// index's (by meaning, so AI).
    private func starRelations(for item: EPUBMapItem) -> [StarRelation] {
        let standing = Set(items.filter { $0.kind == .article && !$0.isGhost }.map(\.id))
        var relations: [StarRelation] = []
        if !item.citedIDs.isEmpty {
            relations.append(StarRelation(title: "Cites", ids: item.citedIDs, isAI: false, outward: true))
        }
        let citing = items.filter { $0.kind == .article && $0.id != item.id && $0.citedIDs.contains(item.id) }
            .map(\.id)
        if !citing.isEmpty {
            relations.append(StarRelation(title: "Cited by", ids: citing, isAI: false, outward: false))
        }
        // (The paper's pictures are no relation button: they stand as
        // thumbnails on the open card's edge — `thumbnailStrip`.)
        let recorded = model.corpusRelated(forDocID: item.id)
        for relation in recorded {
            let present = relation.ids.filter { standing.contains($0) && $0 != item.id }
            guard !present.isEmpty else { continue }
            relations.append(StarRelation(title: relation.title, ids: present,
                                          isAI: relation.isAI, outward: relation.outward))
        }
        if !recorded.contains(where: { $0.title == "Similar to" }), model.isVolumeRoom,
           let index = model.seriesIndex {
            let similar = index.similar(to: item.id, limit: 6).map(\.id).filter(standing.contains)
            if !similar.isEmpty {
                relations.append(StarRelation(title: "Similar to", ids: similar, isAI: true, outward: true))
            }
        }
        relations += peopleAndVocabularyRelations(for: item, standing: standing)
        relations += citationPatternRelations(for: item, standing: standing)
        // A pair the reader severed leaves that relation for good.
        relations = relations.compactMap { relation in
            let kept = relation.ids.filter { !model.isSevered(from: item.id, to: $0, title: relation.title) }
            return kept.isEmpty ? nil
                : StarRelation(title: relation.title, ids: kept, isAI: relation.isAI, outward: relation.outward)
        }
        return relations
    }

    /// One person however the volumes wrote them: first and last name,
    /// accents and case folded ("Frode Alexander Hegland" is "frode hegland").
    static func personKey(_ name: String) -> String {
        let words = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split(separator: " ")
        guard let first = words.first, let last = words.last else { return "" }
        return String(first) + " " + String(last)
    }

    /// The relations read from who wrote and who is named, and from the
    /// words the papers share:
    ///  - Same author: other papers by any of its authors (the bylines).
    ///  - Mentions: papers written by people this one names in its text —
    ///    named, not cited (the corpus record's People).
    ///  - Mentioned by: papers that name this one's authors.
    ///  - Names same people: papers naming the same people as this one.
    ///  - Same themes: papers sharing its keyword themes.
    ///  - Shares concepts: papers sharing two or more of the books' terms.
    /// The last five wait for the Mac's Build Corpus Relations; each is
    /// offered only when it reaches a card, the eight nearest first.
    private func peopleAndVocabularyRelations(for item: EPUBMapItem, standing: Set<String>) -> [StarRelation] {
        var relations: [StarRelation] = []
        let authorsOf: [String: Set<String>] = Dictionary(uniqueKeysWithValues: standing.map { id in
            (id, Set(paperAuthors(id).map(Self.personKey).filter { !$0.isEmpty }))
        })
        let mine = authorsOf[item.id] ?? []
        if !mine.isEmpty {
            let fellows = standing.filter { $0 != item.id && !(authorsOf[$0] ?? []).isDisjoint(with: mine) }
            if !fellows.isEmpty {
                relations.append(StarRelation(title: "Same author", ids: fellows.sorted(), isAI: false, outward: false))
            }
        }
        guard let record = model.roomCorpus(for: Array(standing)) else { return relations }
        let pieceOfDoc = Dictionary(record.docOfPiece.map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        guard let piece = pieceOfDoc[item.id] else { return relations }
        func docs(_ pieces: [String]) -> [String] {
            pieces.compactMap { record.docOfPiece[$0] }.filter { standing.contains($0) && $0 != item.id }
        }
        /// The papers most often in the given sets, at least `minimum`
        /// times, the eight most first.
        func ranked(_ sets: [[String]], minimum: Int = 1) -> [String] {
            var count: [String: Int] = [:]
            for set in sets { for doc in Set(docs(set)) { count[doc, default: 0] += 1 } }
            return count.filter { $0.value >= minimum }
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .prefix(8).map(\.key)
        }
        let people = record.corpus.people ?? []
        let named = people.filter { $0.pieces.contains(piece) }
        let namedKeys = Set(named.map { Self.personKey($0.name) })
        let mentions = standing.filter { $0 != item.id && !(authorsOf[$0] ?? []).isDisjoint(with: namedKeys) }
        if !mentions.isEmpty {
            relations.append(StarRelation(title: "Mentions", ids: mentions.sorted(), isAI: false, outward: true))
        }
        let mentionedBy = Set(docs(people.filter { mine.contains(Self.personKey($0.name)) }.flatMap(\.pieces)))
        if !mentionedBy.isEmpty {
            relations.append(StarRelation(title: "Mentioned by", ids: mentionedBy.sorted(), isAI: false, outward: false))
        }
        let samePeople = ranked(named.map(\.pieces))
        if !samePeople.isEmpty {
            relations.append(StarRelation(title: "Names same people", ids: samePeople, isAI: false, outward: true))
        }
        let themes = (record.corpus.themes ?? []).filter { $0.pieces.contains(piece) }
        let sameThemes = ranked(themes.map(\.pieces))
        if !sameThemes.isEmpty {
            relations.append(StarRelation(title: "Same themes", ids: sameThemes, isAI: false, outward: true))
        }
        let terms = (record.corpus.terms ?? []).filter { $0.pieces.contains(piece) }
        let sharedTerms = ranked(terms.map(\.pieces), minimum: 2)
        if !sharedTerms.isEmpty {
            relations.append(StarRelation(title: "Shares concepts", ids: sharedTerms, isAI: false, outward: true))
        }
        return relations
    }

    /// The open card's pictures, small along its lower edge — up to eight,
    /// then how many more. Any one raises the paper's gallery beside it,
    /// joined by lines; again, puts it away.
    @ViewBuilder private func thumbnailStrip(_ paths: [String], of item: EPUBMapItem) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(paths.prefix(8).enumerated()), id: \.offset) { _, path in
                if let image = CardImages.image(path: path, maxPixel: 240) {
                    Button {
                        let ids = paths.indices.map { Self.galleryItemID(item.id, $0) }
                        toggleRelation(StarRelation(title: "Images", ids: ids, isAI: false, outward: true), of: item)
                    } label: {
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 72, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(galleryOf == item.id ? XRColourRoles.selection.color
                                                                   : Color.white.opacity(0.3),
                                              lineWidth: galleryOf == item.id ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            if paths.count > 8 {
                Text("+\(paths.count - 8)").foregroundStyle(.secondary)
            }
        }
    }

    /// An open paper's surround: its verbs above it (the most recently
    /// chosen card only), its pictures along the lower edge and, while a
    /// relation is lit, its cards in miniature on a ring. Drawn at twice its size and halved, as attachments
    /// render full size, so the card's own gap is laid out at twice the card.
    @ViewBuilder private func paperStar(for item: EPUBMapItem) -> some View {
        // The card as it stands chosen (a fifth larger), in this view's
        // doubled points (1360 to the metre), with a breath of air.
        let fallback = SIMD2<Float>(Float(nodeMaxWidth(for: item) / Self.crisp) / 1000, 0.07)
            * Self.documentCardMagnify
        // The card as it stands now — an open one is larger than closed —
        // so the menus beside it never crowd its edge (4 Nov 2026).
        // The card as it stands, measured (15 Nov 2026: no longer a fifth
        // larger than closed — cards do not grow when chosen, and the row
        // beneath stood well clear of the card).
        let card = cardSizes.shown[item.id] ?? cardSizes.base[item.id] ?? fallback
        let gap = CGSize(width: CGFloat(card.x) * 1360 * 2 + 28,
                         height: CGFloat(card.y) * 1360 * 2 + 4)
        // Its verbs above it and its relation menus beside it, on the
        // most recently chosen card alone.
        // Its buttons stand at once (15 Nov 2026, Frode): the card's
        // relations — the dearest sweep in the room — are worked out just
        // after the card opens (`prepareRelations`) and kept, and read here
        // only from what is kept. The verbs row, hidden, is not built.
        let bar = wearsVerbs(item) && Self.starMenusShown ? cardBar(for: item) : nil
        let wears = wearsVerbs(item)
        let relations = relationCache.relations[item.id] ?? []
        // The lit relation's cards, in miniature on a ring round the card
        // (the lines still run to the cards themselves). The pictures
        // have their own gallery, so Images rings nothing.
        let ringed: [EPUBMapItem] = {
            guard let shown = relationShown, shown.ringed, shown.from == item.id, shown.title != "Images",
                  let relation = relations.first(where: { $0.title == shown.title })
            else { return [] }
            return relation.ids.compactMap { id in items.first { $0.id == id && !$0.isGhost } }
        }()
        // The ring's radii: clear of the card, its verbs and its pictures.
        let ring = CGSize(width: gap.width / 2 + Self.miniatureSize.width / 2 + 60
                            + (bar == nil ? 0 : Self.relationMenuWidth + 12),
                          height: gap.height / 2 + Self.miniatureSize.height / 2
                            + (bar == nil ? 150 : 200))
        // Nothing beside the card any more (15 Nov 2026, Frode): under it
        // one row — Gather, Pin, Set Aside, Concepts — and Gather's list of
        // relations unfolding beneath the row when asked for.
        let gatherOpen = openList == "gather|" + item.id
        let pillsShown = conceptPillsFor == item.id
        let concepts = pillsShown ? Array(model.concepts(mentionedIn: item.id).prefix(Self.pillLimit)) : []
        // The pills' ellipse round the open card, in the star's doubled points.
        let pillRing = CGSize(width: gap.width / 2 + 220, height: gap.height / 2 + 80)
        // The space round an open card is held whether Gather's list is
        // out or not (16 Nov 2026): growing it as the list opened made the
        // whole surround re-place itself, and the list seemed to rise from
        // below.
        let spread = !ringed.isEmpty || pillsShown || wears
        ZStack {
            // Round the open card (16 Nov 2026, Frode): Unfold above it,
            // Gather at its left (its relations unfolding beneath it),
            // Concepts at its right, Pin and Set Aside below — all close.
            // Above and below, and left and right, stand the same heights
            // and widths, so the card keeps the middle.
            VStack(spacing: Self.starButtonGap) {
                if let bar, Self.starMenusShown { cardVerbs(bar) }
                // The row under the card mirrored unseen above it, so the
                // card keeps the middle (Unfold moved below, 16 Nov 2026).
                if wears {
                    footVerbs(for: item).hidden()
                }
                HStack(alignment: .center, spacing: Self.starButtonGap) {
                    // Each side a column of one width, its button halfway
                    // down the card (16 Nov 2026, Frode). Gather is a "‹";
                    // open, its list ("Articles") stands beside it, centred
                    // on the card and running past it both ways without
                    // moving it.
                    HStack(alignment: .center, spacing: 6) {
                        if wears {
                            if gatherOpen {
                                // Out from behind the card: it slides from
                                // the card's edge (the surround stands just
                                // behind the card's face), fading in.
                                gatherList(for: item, relations: relations)
                                    .transition(.asymmetric(
                                        insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .opacity))
                            }
                            gatherButton(for: item)
                        }
                    }
                    .frame(width: Self.sideColumnWidth, height: gap.height, alignment: .trailing)
                    Color.clear.frame(width: gap.width, height: gap.height)
                    VStack {
                        if wears { conceptsButton(for: item) }
                    }
                    .frame(width: Self.sideColumnWidth, height: gap.height, alignment: .leading)
                }

                // Under the card: Unfold, then — further along — Pin and Set
                // Aside (16 Nov 2026, Frode).
                if wears {
                    footVerbs(for: item)
                }
                if let bar, Self.starMenusShown { cardVerbs(bar).hidden() }
            }
            // At its own size, whatever the attachment offers.
            .fixedSize()
            if !ringed.isEmpty {
                miniatureRing(Array(ringed.prefix(Self.ringLimit)), radii: ring)
            }
            // Concepts: the pills the silver sphere shows on a closed card,
            // round the open one — each to pull out into the room.
            ForEach(Array(concepts.enumerated()), id: \.element.id) { index, concept in
                let outer = index >= Self.pillRing
                let slot = outer ? index - Self.pillRing : index
                let slots = outer ? concepts.count - Self.pillRing : min(concepts.count, Self.pillRing)
                let angle = -Double.pi / 2 + 2 * Double.pi * Double(slot) / Double(max(slots, 1))
                    + (outer ? Double.pi / Double(max(slots, 1)) : 0)
                let scale = outer ? 1.45 : 1.0
                let at = CGSize(width: pillRing.width * scale * cos(angle), height: pillRing.height * scale * sin(angle))
                DraggableConceptPill(name: concept.term, colour: model.conceptKindColour(concept.term),
                                     picture: model.portraitPaths[model.portraitKey(for: concept.term)], scale: 2,
                                     onTap: { model.addSpaceKeyword(concept.term) },
                                     onDrop: { metres in dropConcept(concept.term, from: item.id, at: metres) })
                    .offset(x: at.width, y: at.height)
                    // The star is drawn at twice its size and halved.
                    .environment(\.pillStart, CGSize(width: at.width / 2, height: at.height / 2))
            }
        }
        // Wide enough for the ring or the pills while they stand, so the
        // attachment does not clip them.
        // Gather's list at the side: the card's width, a list and its gap
        // either side; the card's height and a long list's run below it,
        // both ways from the middle.
        .frame(width: spread ? max(ring.width * 2 + Self.miniatureSize.width + 20,
                                   (pillRing.width * 1.45 + 260) * 2,
                                   wears ? gap.width + 2 * (Self.sideColumnWidth + Self.starButtonGap) + 40 : 0) : nil,
               height: spread ? max(ring.height * 2 + Self.miniatureSize.height + 20,
                                    (pillRing.height * 1.45 + 70) * 2,
                                    wears ? gap.height + 2 * 1000 : 0) : nil)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.caption)
        .scaleEffect(0.5)
        // However the card came to stand open (an Exhibition, too), its
        // relations are worked out once it is drawn.
        .task(id: item.id) { prepareRelations(for: item.id) }
    }

    /// A chosen closed paper's silver sphere (15 Nov 2026, Frode), as
    /// Author's under a chosen card: pinched, the concepts the paper's
    /// text mentions — the document's own — stand round the card as
    /// pills; pinched again, they go. A pill pinched puts its concept into
    /// the room as a label. Laid out at the attachment's own size (no
    /// halving: the sphere is real RealityKit chrome, sized in points).
    @ViewBuilder private func conceptSphere(for item: EPUBMapItem) -> some View {
        let fallback = SIMD2<Float>(Float(nodeMaxWidth(for: item) / Self.crisp) / 1000, 0.07)
            * Self.documentCardMagnify
        let card = simd_max((cardSizes.base[item.id] ?? fallback) * 1.2, cardSizes.shown[item.id] ?? .zero)
        let gap = CGSize(width: CGFloat(card.x) * 1360 + 14, height: CGFloat(card.y) * 1360 + 10)
        let open = conceptPillsFor == item.id
        let concepts = open ? Array(model.concepts(mentionedIn: item.id).prefix(Self.pillLimit)) : []
        let sphere = Button {
            conceptPillsFor = open ? nil : item.id
        } label: {
            ZStack {
                Circle().fill(Color.black.opacity(0.55)).frame(width: 28, height: 28)
                ChromeSphere(size: 22, lifted: open).allowsHitTesting(false)
                Circle().fill(Color.white.opacity(0.002))
            }
            .frame(width: 34, height: 34)
            .contentShape(.hoverEffect, Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled(true)
        // The pills' ellipse: clear of the card and the sphere.
        let ring = CGSize(width: gap.width / 2 + 110, height: gap.height / 2 + 40)
        ZStack {
            VStack(spacing: 8) {
                sphere.hidden()
                Color.clear.frame(width: gap.width, height: gap.height)
                sphere
            }
            if open {
                if concepts.isEmpty {
                    Text("No concepts of this document in its text")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .glassBackgroundEffect(in: Capsule())
                        .offset(y: -(gap.height / 2 + 30))
                }
                ForEach(Array(concepts.enumerated()), id: \.element.id) { index, concept in
                    let outer = index >= Self.pillRing
                    let slot = outer ? index - Self.pillRing : index
                    let slots = outer ? concepts.count - Self.pillRing : min(concepts.count, Self.pillRing)
                    let angle = -Double.pi / 2 + 2 * Double.pi * Double(slot) / Double(max(slots, 1))
                        + (outer ? Double.pi / Double(max(slots, 1)) : 0)
                    let scale = outer ? 1.45 : 1.0
                    let at = CGSize(width: ring.width * scale * cos(angle), height: ring.height * scale * sin(angle))
                    // Pinch and pull it out into the room, as in Author
                    // (15 Nov 2026); a pinch alone puts it beside the wall.
                    DraggableConceptPill(name: concept.term, colour: model.conceptKindColour(concept.term),
                                     picture: model.portraitPaths[model.portraitKey(for: concept.term)],
                                         onTap: { model.addSpaceKeyword(concept.term) },
                                         onDrop: { metres in dropConcept(concept.term, from: item.id, at: metres) })
                        .offset(x: at.width, y: at.height)
                        .environment(\.pillStart, at)
                }
            }
        }
        .frame(width: open ? (ring.width * 1.45 + 120) * 2 : nil,
               height: open ? (ring.height * 1.45 + 30) * 2 : nil)
    }

    /// A pill pulled out from round a card and let go: its concept stands
    /// in the room as a label where the hand left it (15 Nov 2026). The
    /// place is the card's centre plus the pill's own offset on the ring
    /// and the pull, in metres; too short a pull and the pill springs back.
    private func dropConcept(_ raw: String, from cardID: String, at offset: SIMD3<Float>) {
        guard let source = items.first(where: { $0.id == cardID }),
              var card = source.position else { return }
        // An open card stands forward of its place by its lift (up to 25
        // cm): measured from the place, the concept landed behind the open
        // card and was never seen (16 Nov 2026).
        if source.isSelected, source.showsAbstract, !source.isGhost { card.z += source.openLift }
        // A little in front of the card's face, so it never stands inside it.
        placeConcept(raw, at: card + offset + SIMD3<Float>(0, 0, 0.02))
    }

    /// A concept raised only for a frame, taken out of it: kept in the room
    /// as a keyword, so it stands there after the frame is gone.
    private func keepAsKeyword(_ item: EPUBMapItem) {
        guard item.id.hasPrefix(Self.keywordItemPrefix),
              !model.roomKeywords.contains(where: { $0.caseInsensitiveCompare(item.title) == .orderedSame }) else { return }
        model.addSpaceKeyword(item.title)
    }

    /// A concept stood in the room at `point`, the room's own metres.
    private func placeConcept(_ raw: String, at point: SIMD3<Float>) {
        let term = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        guard !term.isEmpty else { return }
        let id = Self.keywordItemPrefix + term.lowercased()
        placed[id] = point
        pulledConceptIDs.insert(id)
        savePlacedNow()
        if model.roomKeywords.contains(where: { $0.caseInsensitiveCompare(term) == .orderedSame }) {
            reload()
        } else {
            model.addSpaceKeyword(term)
        }
    }

    /// At most this many pills round a card, the first ring holding
    /// `pillRing` of them and a wider second ring the rest.
    private static let pillLimit = 32
    private static let pillRing = 14

    /// A group label of the Authors or People Shape: a person's name.
    static func isPersonLabel(_ item: EPUBMapItem) -> Bool {
        item.id.hasPrefix(shapeLabelPrefix + RoomShape.authors.rawValue + ".")
            || item.id.hasPrefix(shapeLabelPrefix + RoomShape.people.rawValue + ".")
    }

    /// Each paper's opening words, for a card with no abstract — kept,
    /// as a paper's text does not change.
    private static var openings: [String: String] = [:]

    /// Whether a Shape's group names stand in the room. Off since 16 Nov
    /// 2026 (Frode); the groups themselves still arrange the papers.
    static let groupLabelsShown = false

    /// An author's card (16 Nov 2026): their face in a circle — or their
    /// initials when the Mac has none — the name beneath in serif, and how
    /// many of the room's papers are theirs. White-bordered when chosen.
    @ViewBuilder private func personCard(_ item: EPUBMapItem) -> some View {
        let s = Self.crisp
        let shape = RoundedRectangle(cornerRadius: 8 * s)
        VStack(spacing: 3 * s) {
            Group {
                if let path = item.imagePath, let face = CardImages.image(path: path, maxPixel: 320) {
                    Image(uiImage: face)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    let initials = item.title.split(separator: " ").compactMap(\.first).prefix(2)
                    ZStack {
                        Color(white: 0.22)
                        Text(String(initials))
                            .font(.system(size: 14 * s, weight: .semibold, design: .serif))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .frame(width: 40 * s, height: 40 * s)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 0.8 * s))
            Text(item.title)
                .font(.system(size: 7 * s, weight: .semibold, design: .serif))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(item.author)
                .font(.system(size: 4.5 * s))
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(width: 80 * s)
        .padding(.vertical, 6 * s)
        .padding(.horizontal, 4 * s)
        .background(shape.fill(Color(white: 0.1).opacity(0.88)))
        .overlay(shape.strokeBorder(Color.white.opacity(item.isSelected ? 0.85 : 0.2),
                                    lineWidth: (item.isSelected ? 1.6 : 0.6) * s))
    }

    /// A chosen concept's glass body: sized to the pill's face (less the
    /// breath of air round it), its front just behind the words.
    static func conceptGlass(width: Float, height: Float, tint: Color?) -> Entity {
        // The pill's 2-point breath each side, in the room's metres.
        let air: Float = 4 * 1.36 / 1000
        let h = max(height - air, 0.008)
        let w = max(width - air, h)
        let depth = h
        let mesh = MeshResource.generateBox(width: w, height: h, depth: depth, cornerRadius: h / 2 * 0.98)
        var material = PhysicallyBasedMaterial()
        // Its kind's colour, mostly white: a breath of it in the glass.
        var base = UIColor.white
        if let tint {
            var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
            UIColor(tint).getRed(&r, green: &g, blue: &b, alpha: &a)
            base = UIColor(red: r * 0.4 + 0.6, green: g * 0.4 + 0.6, blue: b * 0.4 + 0.6, alpha: 1)
        }
        material.baseColor = .init(tint: base)
        material.roughness = .init(floatLiteral: 0.06)
        material.metallic = .init(floatLiteral: 0)
        material.clearcoat = .init(floatLiteral: 1)
        material.clearcoatRoughness = .init(floatLiteral: 0.02)
        material.specular = .init(floatLiteral: 1)
        // Clearer (16 Nov 2026, Frode; was 42 %).
        material.blending = .transparent(opacity: .init(floatLiteral: 0.22))
        let glass = ModelEntity(mesh: mesh, materials: [material])
        glass.name = "concept.glass"
        glass.components.set(EnvironmentLightingConfigurationComponent(environmentLightingWeight: 1))
        // The face stands 3 mm out; the glass's front just behind it.
        glass.position = SIMD3<Float>(0, 0, 0.003 - depth / 2 - 0.0008)
        // Its outline inside the glass, halfway back (16 Nov 2026, Frode),
        // in its kind's colour — the words alone stand on the front.
        // A touch outside the glass (16 Nov 2026, Frode): sized exactly to
        // it, the outline lay on the glass's own surface at its sides and
        // flickered as the two fought; 1.5 mm out all round, it clears it.
        let clear: Float = 0.003
        let ring = Entity()
        ring.components.set(ViewAttachmentComponent(rootView:
            Capsule()
                .strokeBorder((tint ?? .accentColor).opacity(0.95), lineWidth: 1.6)
                .frame(width: CGFloat(w + clear) * 1360, height: CGFloat(h + clear) * 1360)
                .allowsHitTesting(false)))
        ring.position = .zero
        glass.addChild(ring)
        return glass
    }

    /// The open card's row of verbs above it (Focus, Kind, Stick…). Off
    /// since 15 Nov 2026, Frode: an open card shows nothing above it — its
    /// relation menus (Connects, Gather, Show Only) beside it, and Pin,
    /// Unfold and Set Aside beneath. True brings the row back.
    private static let starMenusShown = false

    /// Each relation menu's width beside the card, in the star's doubled points.
    private static let relationMenuWidth: CGFloat = 420
    /// The air between the card's edge and each relation menu, in the
    /// star's doubled points: about 2 cm in the room, so the menus read
    /// apart from the card (4 Nov 2026; was 12, about 4 mm).
    private static let relationMenuGap: CGFloat = 56

    /// At most this many miniatures ring a star; the lines reach them all.
    private static let ringLimit = 14
    /// A miniature's face, in the star's doubled points (before its halving).
    private static let miniatureSize = CGSize(width: 230, height: 96)
    /// How far in front of the eyes a card jumped to comes to stand.
    private static let jumpDistance: Float = 0.75

    /// The lit relation's cards, each a miniature evenly round an ellipse
    /// about the star, the first at the top and on clockwise.
    @ViewBuilder private func miniatureRing(_ cards: [EPUBMapItem], radii: CGSize) -> some View {
        ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
            let angle = -Double.pi / 2 + 2 * Double.pi * Double(index) / Double(cards.count)
            miniatureCard(card)
                .offset(x: radii.width * cos(angle), y: radii.height * sin(angle))
        }
    }

    /// One card in small, as the room shows it closed: its title in
    /// serif, its byline beneath. Tapped, the reader jumps to the card.
    private func miniatureCard(_ card: EPUBMapItem) -> some View {
        Button {
            jumpToCard(card.id)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(card.title)
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !card.author.isEmpty {
                    Text(card.author)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.white)
            .padding(10)
            .frame(width: Self.miniatureSize.width, height: Self.miniatureSize.height, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.1).opacity(0.88)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
            // The gaze glow is the card's own shape and size, no larger.
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10))
            .hoverEffect(.highlight)
        }
        .buttonStyle(.plain)
    }

    /// A miniature chosen: the whole space is carried, as Gather carries
    /// it, until the card it stands for stands in front of the reader —
    /// along the cards' own facing, on whichever side the reader is
    /// turned to, a little below the eyes — and that card opens. The
    /// ring is put away; the relation's focus and lines stay, so the
    /// reader moves among the same cards (Un-Focus on either star ends
    /// it). Undo View carries the space back.
    private func jumpToCard(_ id: String) {
        guard let target = items.first(where: { $0.id == id }), let at = target.position else { return }
        relationShown?.ringed = false
        // A card stuck to a real surface keeps its wall when the space
        // moves, so there is no carrying it to the reader; it still opens.
        if liftedCards[id]?.stuck == nil {
            let head = faceTurner.headPose()
            // No head pose (the simulator, or tracking not yet running):
            // where the reader stood when the space opened.
            let eyes = head?.position ?? SIMD3<Float>(0, CitedSpace.walkHeight, 0)
            let side: Float = (head?.forward.z ?? -1) > 0 ? 1 : -1
            let place = eyes + SIMD3<Float>(0, -0.06, side * Self.jumpDistance)
            let delta = place - at
            if delta == .zero { reload() } else { carrySpace(delta) }
        } else {
            reload()
        }
        if let landed = items.first(where: { $0.id == id }), !landed.showsAbstract {
            toggleOpen(landed)
        }
    }

    /// Every card shown connected to something in hand — the lit relation's
    /// cards and its card, the papers of each chosen colour marker, the
    /// papers a chosen label threads with Lines — which a Focus keeps
    /// standing. Worked out once per change of selection, not per card.
    private func focusKeeps() -> Set<String> {
        let chosen = items.filter(\.isSelected).map(\.id)
        let key = chosen.sorted().joined(separator: "|") + "#" + (relationShown.map {
            "\($0.from)/\($0.title)/\($0.ids.count)/\($0.only)/\($0.gathered)" } ?? "")
        if let cached = cardSizes.focusKeep, cached.key == key { return cached.ids }
        var ids = Set<String>()
        if let relationShown, relationShown.title != "Images" {
            ids.insert(relationShown.from)
            ids.formUnion(relationShown.ids)
        }
        for item in items where item.isSelected {
            if item.id.hasPrefix(Self.tagHubPrefix) || keywordModes[item.id] == .lines {
                ids.formUnion(labelMembers(item))
            }
        }
        cardSizes.focusKeep = (key, ids)
        return ids
    }

    /// Where a Gather's cards stand round the card it was chosen on: evenly
    /// on an ellipse clear of the card and its menus, the first at the top
    /// and on clockwise, 5 cm in front of the wall; past ten, a second
    /// ring further out takes the rest.
    private func gatherStar(round source: EPUBMapItem, at centre: SIMD3<Float>, count: Int,
                            sizes: [SIMD2<Float>?]) -> [SIMD3<Float>] {
        guard count > 0 else { return [] }
        let fallback = SIMD2<Float>(Float(nodeMaxWidth(for: source) / Self.crisp) / 1000, 0.07)
            * Self.documentCardMagnify
        let own = (cardSizes.base[source.id] ?? fallback) * 1.2
        let other = sizes.compactMap { $0 }.reduce(SIMD2<Float>(0, 0)) { simd_max($0, $1) }
        let neighbour = other == .zero ? fallback : other
        // Beside the card: its half, its menus (in the star's halved
        // points, 1360 to the metre doubled), a gap, the neighbour's half.
        let menus = Float(Self.relationMenuWidth + Self.relationMenuGap) / 2720 + 0.04
        let rx = own.x / 2 + menus + neighbour.x / 2
        let ry = own.y / 2 + 0.06 + neighbour.y / 2
        let inner = min(count, 10)
        return (0..<count).map { index in
            let outer = index >= inner
            let slot = outer ? index - inner : index
            let slots = outer ? count - inner : inner
            let angle = -Float.pi / 2 + 2 * Float.pi * Float(slot) / Float(slots)
                + (outer ? Float.pi / Float(slots) : 0)
            let scale: Float = outer ? 1.7 : 1
            return centre + SIMD3<Float>(rx * scale * cos(angle), -ry * scale * sin(angle), 0.05)
        }
    }

    /// A relation tapped: the room focuses on it — every other card
    /// steps away (`shouldEnableNode`, 1 Nov 2026) — and lines run from
    /// the paper to every card it reaches. Results are shown by
    /// connection, never in a panel — and in
    /// miniature on a ring round the star, each a way to jump to its
    /// card (`miniatureRing`, 1 Nov 2026). Cites
    /// raises the paper's citation cards first if they are down. A second
    /// tap takes the lines away.
    private func toggleRelation(_ relation: StarRelation, of item: EPUBMapItem, only: Bool = false,
                                gather: Bool = false) {
        if relationShown?.from == item.id, relationShown?.title == relation.title,
           relationShown?.gathered == gather, gather || relationShown?.only == only {
            relationShown = nil
            galleryOf = nil
        } else {
            if relation.title == "Cites" { raisedArticleIDs.insert(item.id) }
            // Images raises the paper's gallery; any other relation puts
            // it away.
            galleryOf = relation.title == "Images" ? item.id : nil
            // A gathered star stands full size round the card, so no
            // miniatures ring it as well.
            // A Gather keeps its own card still: its place as it stands
            // now, without the step a chosen card takes toward the reader.
            var anchor: SIMD3<Float>?
            if gather, var at = items.first(where: { $0.id == item.id })?.position {
                if item.isSelected, liftedCards[item.id] == nil { at.z -= Self.selectedStep }
                anchor = at
            }
            relationShown = RelationShown(from: item.id, title: relation.title, ids: Set(relation.ids),
                                          only: only, ringed: !gather, gathered: gather, anchor: anchor)
        }
        reload()
    }

    // MARK: - The chosen card's verbs

    /// The card the bar's second row speaks for: the last one chosen
    /// while it stays chosen, else any chosen card (an open paper first).
    private var barItem: EPUBMapItem? {
        if let id = cardSizes.barItemID,
           let item = items.first(where: { $0.id == id && $0.isSelected && !$0.isGhost }) {
            return item
        }
        let chosen = items.filter { $0.isSelected && !$0.isGhost && !$0.isFaded }
        return chosen.first { $0.kind == .article && $0.showsAbstract }
            ?? chosen.first { $0.kind == .article } ?? chosen.first
    }

    /// Publishes the chosen card's verbs to the bar — every verb that once
    /// stood around the card — and its relations with how many cards each
    /// reaches. Written only when it changes.
    private func syncCardBar() {
        let bar = barItem.map(cardBar(for:))
        if model.cardBar != bar { model.cardBar = bar }
    }

    private func cardBar(for item: EPUBMapItem) -> VisionModel.CardBar {
        typealias Verb = VisionModel.CardBar.Verb
        var verbs: [Verb] = []
        var relations: [Verb] = []
        let lifted = liftedCards[item.id] != nil
        let kindLabel: String
        if item.id.hasPrefix("float:") {
            kindLabel = "Passage"
            verbs = [Verb(id: "delete", title: "Delete")]
        } else if item.id.hasPrefix(Self.noteItemPrefix) {
            kindLabel = "Note"
            verbs = [Verb(id: "write", title: "Write"), Verb(id: "delete", title: "Delete")]
        } else if Self.isSpatialLabel(item) {
            let mode = keywordModes[item.id]
            let isKeyword = item.id.hasPrefix(Self.keywordItemPrefix)
            let isConcept = !isKeyword && !item.id.hasPrefix(Self.shapeLabelPrefix) && !item.id.hasPrefix("topic:")
            kindLabel = isKeyword ? "Keyword" : isConcept ? "Concept" : "Label"
            verbs = [Verb(id: "gather", title: "Gather", isOn: mode == .gather),
                     Verb(id: "lines", title: "Lines", isOn: mode == .lines),
                     Verb(id: "only", title: "Focus", isOn: mode == .only)]
            if isKeyword { verbs.append(Verb(id: "remove", title: "Remove")) }
            if isConcept { verbs.append(Verb(id: "hideConcept", title: "Hide")) }
        } else if item.kind == .cited || item.kind == .citedDeep {
            kindLabel = "Citation"
            verbs = [Verb(id: "open", title: item.showsAbstract ? "Fold" : "Open"),
                     Verb(id: "record", title: "Record")]
            if Self.liftEnabled { verbs.append(Verb(id: "lift", title: lifted ? "Put Back" : "Lift")) }
        } else {
            kindLabel = model.piece(forDocID: item.id)?.kind.title ?? "Paper"
            let relationFocus = relationShown.map {
                $0.only && $0.title != "Images" && ($0.from == item.id || $0.ids.contains(item.id))
            } ?? false
            // Above an open paper (2 Nov 2026, Frode): no Read (two hands
            // spread open it), no Fold (two taps), no Lift, and no
            // Pictures count — the thumbnails on its edge raise the gallery.
            // (Hide is Put Aside now, under the card beside Pin.)
            verbs = [Verb(id: "focus", title: relationFocus || focusMode ? "Un-Focus" : "Focus",
                          isOn: relationFocus || focusMode)]
            // Unfold (9 Nov 2026, in Transpoint's place — which the reading's
            // own title bar still offers): the card unfolds into its reading.
            verbs.append(Verb(id: "unfold", title: "Unfold"))
            // No Stick (18 Nov 2026, Frode): a paper sticks to no real
            // surface now — it moves free in space. Off its slot, Put Back
            // sends it home (2 Nov 2026).
            if liftedCards[item.id] != nil { verbs.append(Verb(id: "lift", title: "Put Back")) }
            // (Whole Volume and Whole Series are where the room stands in
            // the collection: the bar's first row.)
            if model.isVolumeRoom {
                if let piece = model.piece(forDocID: item.id) {
                    verbs.append(Verb(id: "kind", title: "Kind", options: BoundVolume.Kind.allCases.map {
                        Verb(id: "kind:" + $0.rawValue, title: $0.title, isOn: $0 == piece.kind)
                    }))
                }
            } else {
                verbs.append(Verb(id: "articles", title: "Articles", isEnabled: model.isBoundVolume(item.id)))
            }
            // Worked out only while the verbs row stands (15 Nov 2026): it
            // is hidden, and every tap paid for the whole sweep.
            relations = (Self.starMenusShown ? starRelations(for: item) : []).map { relation in
                Verb(id: "rel:" + relation.title, title: relation.title,
                     isOn: relationShown?.from == item.id && relationShown?.title == relation.title,
                     isAI: relation.isAI, count: relation.ids.count)
            }
        }
        // (No Close: a tap on the card lets it go.)
        return VisionModel.CardBar(itemID: item.id, title: item.title, kindLabel: kindLabel,
                                   verbs: verbs, relations: relations)
    }

    /// A verb pressed on the bar's second row, carried out on its card.
    private func performCardVerb(_ verb: String, on itemID: String) {
        guard let item = items.first(where: { $0.id == itemID }) else { return }
        switch verb {
        case "read": readCard(item)
        case "open": toggleOpen(item)
        case "record": openCitationCard(for: item)
        case "lift": toggleLift(item)
        case "transpoint": model.transpointDocID = item.id
        case "unfold": readCard(item)
        case "articles":
            if let record = model.record(forDocID: item.id) { model.openArticles(of: record) }
        case "pictures":
            let ids = imagePaths(forDocID: item.id).indices.map { Self.galleryItemID(item.id, $0) }
            toggleRelation(StarRelation(title: "Images", ids: ids, isAI: false, outward: true), of: item)
        case "focus":
            // A Gather on this card: Focus keeps the star — the card and
            // every card gathered — and hides the rest; again, the room
            // comes back and the star stays.
            if let shown = relationShown, shown.gathered, shown.from == item.id {
                relationShown?.only.toggle()
            } else if let shown = relationShown, shown.only, shown.title != "Images",
               shown.from == item.id || shown.ids.contains(item.id) {
                relationShown = nil
            } else {
                focusMode.toggle()
                armMenu.setChipTitle(Self.focusChipID, focusMode ? "Un-Focus" : "Focus")
                armMenu.setChipActive(Self.focusChipID, focusMode)
            }
            reload()
        case "pin":
            // To the front of the pile, as lifting a card overhead does.
            model.togglePinned(item.id)
            placed[item.id] = nil
            reload()
        case "hide":
            if relationShown?.from == item.id { relationShown = nil }
            handleTap(count: 1, on: item)
            model.toggleSetAside(item.id)
            reload()
            updateStandingChips()
        case "gather": setKeywordMode(.gather, on: item)
        case "lines": setKeywordMode(.lines, on: item)
        case "only": setKeywordMode(.only, on: item)
        case "remove": removeKeyword(item)
        case "hideConcept": hideConcept(item.id)
        case "write":
            if let note = note(for: item.id) { openNoteEditor(note) }
        case "delete":
            if item.id.hasPrefix("float:") {
                // Its lit relation goes with it — no lines from nothing.
                if relationShown?.from == item.id { relationShown = nil }
                if model.litSelectionRelation?.docID == item.id { model.litSelectionRelation = nil }
                model.removeFloat(item.id)
            } else if let note = note(for: item.id) {
                SpatialNotes.delete(note, community: model.index.folderURL)
                spatialNotes.removeAll { $0.id == note.id }
                reload()
            }
        default:
            if verb.hasPrefix("kind:"), let kind = BoundVolume.Kind(rawValue: String(verb.dropFirst(5))) {
                model.setKind(kind, forDocID: item.id)
            } else if verb.hasPrefix("rel:"),
                      let relation = starRelations(for: item).first(where: { "rel:" + $0.title == verb }) {
                toggleRelation(relation, of: item)
            }
        }
        syncCardBar()
    }

    /// The chosen card's verbs, drawn on the card itself (2 Nov 2026,
    /// back from the bar's second row): one row of buttons, a menu for a
    /// verb with options (Kind), and — for a paper — its relations as one
    /// menu, each with how many cards it reaches and a small AI where a
    /// model inferred it. Only the most recently chosen card wears them.
    private func cardVerbs(_ bar: VisionModel.CardBar) -> some View {
        VStack(spacing: 6) {
        HStack(spacing: 8) {
            ForEach(bar.verbs) { verb in
                if verb.options.isEmpty {
                    Button {
                        performCardVerb(verb.id, on: bar.itemID)
                    } label: {
                        HStack(spacing: 4) {
                            Text(verb.title)
                            if let count = verb.count { Text("\(count)").foregroundStyle(.secondary) }
                        }
                    }
                    .tint(verb.isOn ? .accentColor : nil)
                    .fontWeight(verb.isOn ? .semibold : .regular)
                    .disabled(!verb.isEnabled)
                } else {
                    // No presented menu can open on a RealityKit
                    // attachment: a verb with options unfolds its row.
                    let key = verb.id + "|" + bar.itemID
                    Button {
                        openList = openList == key ? nil : key
                    } label: {
                        Text(verb.title + (openList == key ? " \u{25B4}" : " \u{25BE}"))
                    }
                }
            }
        }
        // The options of the verb unfolded, under the row.
        if let verb = bar.verbs.first(where: { openList == $0.id + "|" + bar.itemID }) {
            HStack(spacing: 6) {
                ForEach(verb.options) { option in
                    Button {
                        performCardVerb(option.id, on: bar.itemID)
                        openList = nil
                    } label: {
                        Text(option.title).fontWeight(option.isOn ? .bold : .regular)
                    }
                    .tint(option.isOn ? .accentColor : nil)
                }
            }
        }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.caption)
    }

    /// A stance confirmed — its mark fills — or severed: the card it
    /// reached leaves the relation, its line goes, and the room's other
    /// relations no longer offer it.
    private func decideStance(_ id: String, _ decision: String, reaching cardID: String) {
        model.decideStance(id, decision)
        if decision == "rejected", let shown = relationShown {
            var ids = shown.ids
            ids.remove(cardID)
            relationShown = ids.isEmpty
                ? nil
                : RelationShown(from: shown.from, title: shown.title, ids: ids, only: shown.only, ringed: shown.ringed,
                               gathered: shown.gathered, anchor: shown.anchor)
        }
        reload()
    }

    /// Words just lifted from a reading stand beside it, where the reader
    /// is looking — to the reading's right, a little above its middle and
    /// a breath nearer — not at the room's fixed front, where the reading
    /// panel itself stood over them. Several lifted at once stack down.
    private func placeNewFloats() {
        // Only the one just lifted — floats read in from a book's
        // annotations keep the places they were given.
        guard let id = model.justLiftedFloatID else { return }
        model.justLiftedFloatID = nil
        let fresh = model.floatingTexts.filter { $0.id == id }
        guard !fresh.isEmpty else { return }
        let head = faceTurner.headPose()
        let forward = head?.forward ?? SIMD3<Float>(0, 0, -1)
        let right = simd_normalize(simd_cross(forward, SIMD3<Float>(0, 1, 0)))
        for (index, float) in fresh.enumerated() {
            let reading = model.openDocIDs.first { VisionModel.annotationAddress($0) == float.docID }
            guard let panel = reading.flatMap({ readerPanels.worldPosition(of: $0) })
                    ?? head.map({ $0.position + $0.forward * 0.85 }) else { continue }
            let place = panel + right * 0.55 + SIMD3<Float>(0, 0.12 - 0.11 * Float(index), 0) - forward * 0.12
            model.setFloatPosition(place - spaceShift, id: float.id)
        }
    }

    /// How far two hands must spread on an open card to open its reading,
    /// and pinch together on a reading to close it.
    static let spreadToRead: CGFloat = 1.3
    static let pinchToClose: CGFloat = 0.7

    /// The card an entity belongs to — itself or an ancestor.
    static func nodeID(of entity: Entity) -> String? {
        var node: Entity? = entity
        while let current = node {
            if let id = current.components[EPUBNodeIDComponent.self]?.id { return id }
            node = current.parent
        }
        return nil
    }

    /// Under an open paper: Pin — first in the pile, as lifting a card
    /// overhead does (Unpin once pinned) — and, to its right, Put Aside,
    /// as dropping it to the floor does.
    private func pileVerbs(for item: EPUBMapItem) -> some View {
        HStack(spacing: 10) {
            // Icons (16 Nov 2026, Frode): a pin, and an archive box for Set Aside.
            Button { performCardVerb("pin", on: item.id) } label: {
                Image(systemName: item.isPinned ? "pin.fill" : "pin")
            }
            .tint(item.isPinned ? .accentColor : nil)
            .help(item.isPinned ? "Unpin" : "Pin")
            .accessibilityLabel(item.isPinned ? "Unpin" : "Pin")
            // Zoom to Unfold, between Pin and Set Aside (18 Nov 2026, Frode).
            readButton(for: item)
            Button { performCardVerb("hide", on: item.id) } label: {
                Image(systemName: "archivebox")
            }
            .help("Set Aside")
            .accessibilityLabel("Set Aside")
            // While this card's Gather stands (2 Nov 2026): Select Gathered
            // chooses them all, so one drag carries the whole star. (Focus
            // is the card's own Focus, above it.)
            if let shown = relationShown, shown.gathered, shown.from == item.id {
                let all = gatheredAllSelected
                Button(all ? "Deselect Gathered" : "Select Gathered") { selectGathered(!all) }
                    .tint(all ? .accentColor : nil)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.caption)
    }

    /// Works out an open card's relations a moment after it opens, once the
    /// card and its buttons have been drawn, and keeps them; Gather lights
    /// when they are in. Kept until the room's standing papers change.
    private func prepareRelations(for id: String) {
        let key = (model.openJournalVenue ?? "") + "#\(items.count)"
        // The room changed: every open card's relations are read again,
        // not only this one's — another open card's Gather stayed dim.
        var wanted: Set<String> = [id]
        if relationCache.key != key {
            relationCache.relations = [:]
            relationCache.key = key
            relationsReady = []
            wanted.formUnion(abstractOpenIDs)
        }
        wanted = wanted.filter { relationCache.relations[$0] == nil }
        guard !wanted.isEmpty else {
            relationsReady.insert(id)
            return
        }
        Task { @MainActor in
            // Let the opening frame go first.
            try? await Task.sleep(for: .milliseconds(60))
            for wantedID in wanted {
                // A sweep from before the room changed writes nothing.
                guard relationCache.key == key,
                      let item = items.first(where: { $0.id == wantedID }) else { continue }
                relationCache.relations[wantedID] = starRelations(for: item)
                relationsReady.insert(wantedID)
            }
        }
    }

    /// Gather's relations, unfolded beneath an open card's row: each with
    /// how many cards it reaches; chosen, they are drawn in round the card.
    private func gatherList(for item: EPUBMapItem, relations: [StarRelation]) -> some View {
        let lit = relationShown.flatMap {
            $0.from == item.id && $0.gathered && $0.title != "Images" ? $0.title : nil
        }
        let others = relations.filter {
            !Self.relationCatalog.contains($0.title) && !$0.title.hasPrefix(Self.bothCitePrefix)
        }
        let shared = relations.filter { $0.title.hasPrefix(Self.bothCitePrefix) }
        return VStack(alignment: .leading, spacing: 2) {
            // Its title (16 Nov 2026, Frode).
            Text("Articles")
                .font(.system(size: 20, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.bottom, 4)
            ForEach(Self.relationCatalog, id: \.self) { name in
                relationChoice(name, relations.first { $0.title == name }, only: false, gather: true, of: item, lit: lit)
            }
            ForEach(others) { relation in
                relationChoice(relation.title, relation, only: false, gather: true, of: item, lit: lit)
            }
            ForEach(shared) { relation in
                relationChoice("Both cite " + String(relation.title.dropFirst(Self.bothCitePrefix.count)),
                               relation, only: false, gather: true, of: item, lit: lit)
            }
            // Put Back (16 Nov 2026, Frode): the Gather let go — the cards
            // drawn in go back to their places — and the list folds.
            Divider().padding(.vertical, 4)
            Button {
                if relationShown?.from == item.id, relationShown?.gathered == true {
                    relationShown = nil
                    reload()
                }
                withAnimation(.easeOut(duration: 0.2)) { openList = nil }
            } label: {
                Text("Put Back")
                    .frame(maxWidth: .infinity, alignment: .center)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .hoverEffect(.highlight)
            .disabled(lit == nil)
        }
        .font(.system(size: 20))
        .frame(width: Self.gatherListWidth)
        // Its whole height, row by row (15 Nov 2026): offered less, the
        // rows were drawn over one another.
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.08).opacity(0.88)))
        .buttonStyle(.plain)
    }

    /// The air between an open card and the buttons round it, in the star's
    /// doubled points (about 4 mm in the room; 16 Nov 2026).
    private static let starButtonGap: CGFloat = 12
    /// Gather's list, narrower than the old side menus.
    private static let gatherListWidth: CGFloat = 320
    /// Each side of an open card: Gather's list and its "‹", or Concepts.
    private static let sideColumnWidth: CGFloat = gatherListWidth + 24 + 6 + 60

    /// The handles over an open card's author names: each name's own place
    /// on the face, invisible, to pinch (the name goes into the room) or to
    /// pull out and let go where it should stand as a concept.
    @ViewBuilder private func authorHandles(_ anchors: [String: SwiftUI.Anchor<CGRect>], item: EPUBMapItem,
                                            faceScale: Float, holder: Entity, lift: Float) -> some View {
        GeometryReader { proxy in
            // The face's points, in the room's metres.
            let metresPerPoint = faceScale / 1360
            ForEach(anchors.keys.sorted(), id: \.self) { name in
                if let anchor = anchors[name] {
                    let rect = proxy[anchor]
                    let start = SIMD3<Float>(Float(rect.midX - proxy.size.width / 2) * metresPerPoint,
                                             -Float(rect.midY - proxy.size.height / 2) * metresPerPoint, 0)
                    AuthorNameHandle(name: name, size: rect.size, pullScale: CGFloat(1 / faceScale),
                                     card: AnyView(pulledPersonCard(name)
                                        // Drawn inside the face: at the room's own size.
                                        .scaleEffect(1.36 / Self.crisp / CGFloat(faceScale))),
                                     onTap: { model.addSpaceKeyword(name) },
                                     onDrop: { [weak holder] travel in
                                         // Where the name stood, in the room: through the card
                                         // itself, so its turn toward the reader, its lift and
                                         // its size all count — then the hand's travel, so the
                                         // concept stands where it was let go (16 Nov 2026).
                                         // A card rebuilt while the hand pulled leaves this
                                         // one out of the room: measure from its node then.
                                         guard let holder, holder.scene != nil else {
                                             print("AuthorPull: \(name) — card rebuilt, from its node")
                                             dropConcept(name, from: item.id, at: start + travel)
                                             return
                                         }
                                         let from = holder.convert(position: start + SIMD3<Float>(0, 0, lift + 0.003),
                                                                   to: nil)
                                         print("AuthorPull: \(name) at \(from + travel)")
                                         placeConcept(name, at: from + travel)
                                     })
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
    }

    /// The author's card as it will stand, for the hand to carry out.
    private func pulledPersonCard(_ name: String) -> some View {
        let key = OrigamiPortraits.key(name)
        var item = EPUBMapItem(id: Self.personItemPrefix + key, title: name,
                               author: Self.roomAuthorCounts[key].map { "\($0) paper\($0 == 1 ? "" : "s")" } ?? "",
                               kind: .concept, position: nil)
        item.imagePath = model.portraitPaths[key]
        item.isSelected = true
        return personCard(item)
    }

    /// An open card's authors just above it, each a person pill that can be
    /// pulled out into the room — where it stands as a concept — or pinched
    /// to put it in. Drawn at the star's doubled size.
    private func authorPills(for item: EPUBMapItem, gap: CGSize) -> some View {
        let names = paperAuthors(item.id)
        let person = ConceptKind.person.defaultColour
        let colour = Color(red: person.red, green: person.green, blue: person.blue)
        return HStack(spacing: 10) {
            ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                DraggableConceptPill(name: name, colour: colour, scale: 2,
                                     onTap: { model.addSpaceKeyword(name) },
                                     onDrop: { metres in dropConcept(name, from: item.id, at: metres) })
                    // Measured from the card's middle: the row stands just
                    // over the card's top edge (the star is halved).
                    .environment(\.pillStart, CGSize(width: 0, height: -(gap.height / 2 + 40) / 2))
            }
        }
    }

    /// The row under an open card (16 Nov 2026, Frode): Unfold at its left,
    /// set apart from Pin and Set Aside by a wider gap.
    private func footVerbs(for item: EPUBMapItem) -> some View {
        pileVerbs(for: item)
    }

    /// Under an open card, between Pin and Set Aside: Zoom to Unfold, the
    /// card opened fully into its reading (18 Nov 2026, Frode; was Unfold,
    /// at the row's left).
    private func readButton(for item: EPUBMapItem) -> some View {
        Button("Zoom Out to Unfold") { performCardVerb("unfold", on: item.id) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(.caption)
    }

    /// At an open card's left: Gather, its relations unfolding beneath it;
    /// the one lit named on the button. Active once worked out.
    private func gatherButton(for item: EPUBMapItem) -> some View {
        let key = "gather|" + item.id
        let lit = relationShown.flatMap { $0.from == item.id && $0.gathered ? $0.title : nil }
        // A "‹" alone (16 Nov 2026, Frode); open, a "›" to fold the list.
        return Button {
            withAnimation(.easeOut(duration: 0.25)) { openList = openList == key ? nil : key }
        } label: {
            Text(openList == key ? "\u{203A}" : "\u{2039}")
                .font(.system(size: 22, weight: .semibold))
                .frame(minWidth: 24)
        }
        .help(lit.map { "Gathered: \($0)" } ?? "Gather — draw related articles round this one")
        .tint(lit == nil ? nil : .accentColor)
        .disabled(!relationsReady.contains(item.id) && lit == nil)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.caption)
    }

    /// At an open card's right: Concepts, its pills round the card — a
    /// "›" alone (16 Nov 2026, Frode), a "‹" while they stand.
    private func conceptsButton(for item: EPUBMapItem) -> some View {
        Button {
            conceptPillsFor = conceptPillsFor == item.id ? nil : item.id
            // Its lines to the concepts already in the room, at once.
            conceptConnectionLines.rebuild(items: items, edges: conceptEdges())
        } label: {
            Text(conceptPillsFor == item.id ? "\u{2039}" : "\u{203A}")
                .font(.system(size: 22, weight: .semibold))
                .frame(minWidth: 24)
        }
        .help("Concepts — the ones this article names, round the card")
        .tint(conceptPillsFor == item.id ? .accentColor : nil)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.caption)
    }

    /// Whether every card the Gather drew in is chosen.
    private var gatheredAllSelected: Bool {
        let ids = gatheredIDs
        let standing = items.filter { ids.contains($0.id) && !$0.isGhost }
        return !standing.isEmpty && standing.allSatisfy(\.isSelected)
    }

    /// Chooses (or lets go of) every gathered card with the card they are
    /// gathered round, which keeps its verbs — so a drag of any of them
    /// carries the star, and the star, drawn round its card, follows.
    private func selectGathered(_ select: Bool) {
        guard let shown = relationShown, shown.gathered else { return }
        for index in items.indices where shown.ids.contains(items[index].id) && !items[index].isGhost {
            items[index].isSelected = select
        }
        cardSizes.barItemID = shown.from
        syncCardBar()
        reload()
    }

    /// Whether this card is the one that wears the verbs: the most
    /// recently chosen, while it stays chosen.
    private func wearsVerbs(_ item: EPUBMapItem) -> Bool {
        barItem?.id == item.id
    }

    /// The relations read from the room's own citations, the record's
    /// meaning groups and the bylines (2 Nov 2026):
    ///  - Cited together: papers a third paper cites alongside this one.
    ///  - Both cite ⟨work⟩: one relation per cited work another paper
    ///    in the room also cites, the most shared first (twelve at most).
    ///  - Cites questioned works: its cited works the record flags —
    ///    retracted, withdrawn, an expression of concern.
    ///  - Same meaning group: its group in the record's meaning map (AI).
    ///  - Co-authors' work: papers by the people its authors wrote with.
    private func citationPatternRelations(for item: EPUBMapItem, standing: Set<String>) -> [StarRelation] {
        var relations: [StarRelation] = []
        let articles = items.filter { $0.kind == .article && !$0.isGhost }
        func ranked(_ counts: [String: Int], limit: Int = 12) -> [String] {
            counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .prefix(limit).map(\.key)
        }
        var together: [String: Int] = [:]
        for citer in articles where citer.id != item.id && citer.citedIDs.contains(item.id) {
            for other in citer.citedIDs where other != item.id && standing.contains(other) {
                together[other, default: 0] += 1
            }
        }
        if !together.isEmpty {
            relations.append(StarRelation(title: "Cited together", ids: ranked(together), isAI: false, outward: true))
        }
        var shared: [(title: String, ids: [String])] = []
        for work in Set(item.citedIDs) {
            let fellows = articles.filter { $0.id != item.id && $0.citedIDs.contains(work) }.map(\.id)
            guard !fellows.isEmpty, let name = items.first(where: { $0.id == work })?.title, !name.isEmpty
            else { continue }
            let short = name.count > 48 ? String(name.prefix(47)) + "\u{2026}" : name
            shared.append((Self.bothCitePrefix + short, fellows.sorted()))
        }
        for entry in shared.sorted(by: { $0.ids.count != $1.ids.count ? $0.ids.count > $1.ids.count : $0.title < $1.title })
            .prefix(12) {
            relations.append(StarRelation(title: entry.title, ids: entry.ids, isAI: false, outward: true))
        }
        let questioned = items.filter { item.citedIDs.contains($0.id) && $0.warning != nil }.map(\.id)
        if !questioned.isEmpty {
            relations.append(StarRelation(title: "Cites questioned works", ids: questioned, isAI: false, outward: true))
        }
        if let record = model.roomCorpus(for: Array(standing)),
           let piece = record.docOfPiece.first(where: { $0.value == item.id })?.key,
           let group = record.corpus.meaning?.groups.first(where: { $0.pieces.contains(piece) }) {
            let fellows = group.pieces.compactMap { record.docOfPiece[$0] }
                .filter { $0 != item.id && standing.contains($0) }
            if !fellows.isEmpty {
                relations.append(StarRelation(title: "Same meaning group", ids: fellows.sorted(), isAI: true, outward: true))
            }
        }
        let authorsOf: [String: Set<String>] = Dictionary(uniqueKeysWithValues: standing.map { id in
            (id, Set(paperAuthors(id).map(Self.personKey).filter { !$0.isEmpty }))
        })
        let mine = authorsOf[item.id] ?? []
        if !mine.isEmpty {
            var colleagues = Set<String>()
            for (_, names) in authorsOf where !names.isDisjoint(with: mine) {
                colleagues.formUnion(names.subtracting(mine))
            }
            let work = standing.filter { $0 != item.id && !(authorsOf[$0] ?? []).isDisjoint(with: colleagues) }
            if !work.isEmpty {
                relations.append(StarRelation(title: "Co-authors\u{2019} work", ids: work.sorted(), isAI: false, outward: true))
            }
        }
        return relations
    }

    /// "Both cite: ⟨work⟩" — one relation per shared cited work.
    static let bothCitePrefix = "Both cite: "

    /// Every relation a paper's two menus offer, in this order, each
    /// offered always and greyed when no card in the room answers it.
    /// The record's stances follow wherever there are any; Both cite
    /// stands as its own submenu.
    static let relationCatalog = [
        "Agrees with", "Contradicts", "Extends", "Responds to",
        "Cites", "Cited by", "Cited together", "Shares Sources",
        "Similar to", "Same meaning group", "Same themes", "Shares concepts",
        "Same author", "Co-authors\u{2019} work",
        "Mentions", "Mentioned by", "Names same people",
        "Cites questioned works",
    ]

    /// One of the open paper's two relation menus — Connects (lines to
    /// the cards) on its left, Show Only (lines, and every other card
    /// steps away) on its right. Named on its face while one of its
    /// choices stands.
    private func relationMenu(_ title: String, only: Bool, gather: Bool = false, for item: EPUBMapItem,
                              relations: [StarRelation]) -> some View {
        let lit: String? = relationShown.flatMap {
            $0.from == item.id && $0.gathered == gather && (gather || $0.only == only)
                && $0.title != "Images" ? $0.title : nil
        }
        let others = relations.filter {
            !Self.relationCatalog.contains($0.title) && !$0.title.hasPrefix(Self.bothCitePrefix)
        }
        let shared = relations.filter { $0.title.hasPrefix(Self.bothCitePrefix) }
        // An unfolding list, not a Menu: no presented menu can open on a
        // RealityKit attachment (2 Nov 2026).
        let key = (gather ? "gather|" : only ? "only|" : "connects|") + item.id
        let open = openList == key || openList == "both|" + key
        return VStack(alignment: only ? .leading : .trailing, spacing: 4) {
            Button {
                openList = open ? nil : key
            } label: {
                Text((lit.map { "\(title): \($0.hasPrefix(Self.bothCitePrefix) ? "Both cite" : $0)" } ?? title)
                     + (open ? " \u{25B4}" : " \u{25BE}"))
                    .font(.system(size: 24))
                    .padding(.horizontal, 6)
                    .frame(minHeight: 52)
            }
            .controlSize(.large)
            .tint(lit == nil ? nil : .accentColor)
            if open {
                VStack(alignment: only ? .leading : .trailing, spacing: 2) {
                    ForEach(Self.relationCatalog, id: \.self) { name in
                        relationChoice(name, relations.first { $0.title == name }, only: only, gather: gather, of: item, lit: lit)
                    }
                    ForEach(others) { relation in
                        relationChoice(relation.title, relation, only: only, gather: gather, of: item, lit: lit)
                    }
                    Button {
                        openList = openList == "both|" + key ? key : "both|" + key
                    } label: {
                        Text("Both cite\u{2026}" + (openList == "both|" + key ? " \u{25B4}" : " \u{25BE}"))
                            .modifier(RelationRow(trailing: !only))
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .disabled(shared.isEmpty)
                    if openList == "both|" + key {
                        ForEach(shared) { relation in
                            relationChoice(String(relation.title.dropFirst(Self.bothCitePrefix.count)),
                                           relation, only: only, gather: gather, of: item, lit: lit)
                        }
                    }
                }
                .font(.system(size: 24))
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.08).opacity(0.88)))
            }
        }
    }

    /// A lifted passage's Connects or Show Only: its words' relations,
    /// unfolded in place, each with how many cards it reaches — greyed
    /// where none, or while still measuring — checked while it stands.
    private func floatRelationList(_ title: String, only: Bool, for item: EPUBMapItem) -> some View {
        let key = (only ? "fonly|" : "fconn|") + item.id
        let open = openList == key
        let lit = model.litSelectionRelation
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                openList = open ? nil : key
            } label: {
                let shown = lit.flatMap { $0.docID == item.id && $0.only == only ? $0.title : nil }
                Text((shown.map { "\(title): \($0)" } ?? title) + (open ? " \u{25B4}" : " \u{25BE}"))
            }
            .buttonStyle(.bordered)
            .tint(lit?.docID == item.id && lit?.only == only ? .accentColor : nil)
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.selectionRelations[item.id] ?? []) { relation in
                        let on = lit == .init(docID: item.id, title: relation.title, only: only)
                        Button {
                            model.selectionRelationRequest = .init(docID: item.id, title: relation.title, only: only)
                            openList = nil
                        } label: {
                            HStack(spacing: 6) {
                                if on { Image(systemName: "checkmark") }
                                Text(relation.title)
                                Text(relation.pending ? "measuring\u{2026}" : "\(relation.ids.count)")
                                    .foregroundStyle(.secondary)
                                if relation.isAI {
                                    Text("AI").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                                }
                            }
                            .fontWeight(on ? .semibold : .regular)
                            .modifier(RelationRow(trailing: false))
                        }
                        .buttonStyle(.plain)
                        .hoverEffect(.highlight)
                        .disabled(relation.ids.isEmpty)
                    }
                }
                .font(.system(size: 24))
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.08).opacity(0.88)))
            }
        }
    }

    /// One relation in a menu: its name and how many cards it reaches, a
    /// small AI where a model inferred it, checked while it stands —
    /// greyed when it reaches no card in the room.
    @ViewBuilder private func relationChoice(_ name: String, _ relation: StarRelation?, only: Bool,
                                             gather: Bool = false,
                                             of item: EPUBMapItem, lit: String?) -> some View {
        Button {
            if let relation { toggleRelation(relation, of: item, only: only, gather: gather) }
            openList = nil
        } label: {
            let words = relation.map { "\(name)  \($0.ids.count)" + ($0.isAI ? "  \u{00B7} AI" : "") } ?? name
            Group {
                if let relation, lit == relation.title {
                    Label(words, systemImage: "checkmark").fontWeight(.semibold)
                } else {
                    Text(words)
                }
            }
            .modifier(RelationRow(trailing: !only))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .disabled(relation == nil)
    }

    /// A choice in a card's relation menu as a whole row to pinch (Frode,
    /// 6 Nov 2026): the row's full width and at least 60 points tall, all
    /// of it the target — with the plain style only the letters were, and
    /// people found the choices hard to land on.
    private struct RelationRow: ViewModifier {
        /// Its words to the right, as Connects' and Gather's, on the card's left.
        let trailing: Bool

        func body(content: Content) -> some View {
            content
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 14)
                // 44 (16 Nov 2026, was 60): rows closer, still easy to land on.
                .frame(maxWidth: .infinity, minHeight: 44, alignment: trailing ? .trailing : .leading)
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - Relations from a reading's selected words (2 Nov 2026)

    /// Every paper's text, as its card's reading has it — read once per
    /// room for the selected words to be looked for.
    private func paperText(_ id: String) -> String {
        if let known = cardSizes.paperText[id] { return known }
        let text = (model.document(id)?.body ?? []).map(\.displayText).joined(separator: "\n")
        cardSizes.paperText[id] = text
        return text
    }

    /// What each open reading's selected words connect to among the
    /// papers standing in the room:
    ///  - Mentions this: the words, whole, in another paper's text.
    ///  - Same concept: papers using the books' glossary term the words name.
    ///  - Names this person: papers by, or naming, the person the words name.
    ///  - Cites this: papers the selected passage cites.
    ///  - Says something similar (AI): papers with a passage near the words
    ///    in meaning — a sentence or more, by Apple's on-device sentence
    ///    embedding; measured after the rest, off the main thread.
    private func computeSelectionRelations() {
        var all: [String: [VisionModel.SelectionRelation]] = [:]
        let papers = items.filter { $0.kind == .article && !$0.isGhost }.map(\.id)
        // The words to look for: each open reading's selection, and each
        // chosen lifted passage (2 Nov 2026) — its own card the key, the
        // paper it was lifted from left out.
        struct Wanted { let key: String; let text: String; let paragraphID: String?; let reading: String? }
        var wanted = model.readerSelectedWords.filter { model.openDocIDs.contains($0.key) }
            .map { Wanted(key: $0.key, text: $0.value.text, paragraphID: $0.value.paragraphID, reading: $0.key) }
        for item in items where item.id.hasPrefix("float:") && item.isSelected {
            let source = model.floatingTexts.first { "float:" + $0.id == item.id }?.docID
            wanted.append(Wanted(key: item.id, text: item.title, paragraphID: nil, reading: source))
        }
        for want in wanted {
            let docID = want.key
            let phrase = want.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            guard phrase.count >= 3 else { continue }
            cardSizes.relationPhrases[docID] = phrase
            // A lifted passage leaves out the paper it came from (its
            // annotation names the volume, so any of its articles).
            let others = papers.filter { $0 != want.reading && VisionModel.annotationAddress($0) != want.reading }
            var relations: [VisionModel.SelectionRelation] = []

            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: phrase) + "(?![\\p{L}\\p{N}])"
            let mentions = others.filter {
                paperText($0).range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
            }
            relations.append(.init(title: "Mentions this", ids: mentions, isAI: false))

            var concept: [String] = []
            var person: [String] = []
            if let record = model.roomCorpus(for: papers) {
                if let term = (record.corpus.terms ?? []).first(where: {
                    $0.name.caseInsensitiveCompare(phrase) == .orderedSame
                }) {
                    concept = term.pieces.compactMap { record.docOfPiece[$0] }.filter { others.contains($0) }
                }
                let key = Self.personKey(phrase)
                if phrase.split(separator: " ").count >= 2, !key.isEmpty {
                    let named = (record.corpus.people ?? []).filter { Self.personKey($0.name) == key }
                        .flatMap(\.pieces).compactMap { record.docOfPiece[$0] }
                    person = Array(Set(named + others.filter { paperAuthors($0).map(Self.personKey).contains(key) }))
                        .filter { others.contains($0) }.sorted()
                }
            }
            relations.append(.init(title: "Same concept", ids: concept, isAI: false))
            relations.append(.init(title: "Names this person", ids: person, isAI: false))

            var cites: [String] = []
            if let paragraph = want.paragraphID, let doc = model.document(docID) {
                let standing = Set(others)
                cites = Transpoint.works(citedBy: doc, records: model.epubRecords) { model.document($0) }
                    .filter { work in work.origins.contains { $0.paragraphID == paragraph } }
                    .compactMap(\.recordID).filter(standing.contains)
            }
            relations.append(.init(title: "Cites this", ids: Array(Set(cites)).sorted(), isAI: false))

            let sentence = phrase.split(separator: " ").count >= 6
            relations.append(.init(title: "Says something similar", ids: [], isAI: true, pending: sentence))
            // A pair the reader severed leaves that relation for good.
            all[docID] = relations.map { relation in
                VisionModel.SelectionRelation(
                    title: relation.title,
                    ids: relation.ids.filter { !model.isSevered(from: docID, to: $0, title: relation.title) },
                    isAI: relation.isAI, pending: relation.pending)
            }
            if sentence { measureSimilar(phrase, from: docID, among: others) }
        }
        if model.selectionRelations != all { model.selectionRelations = all }
    }

    /// Says something similar: each paper's paragraphs measured once (kept
    /// for the room), the words against them; the papers whose nearest
    /// passage is closest, at most eight, above a floor.
    private func measureSimilar(_ phrase: String, from docID: String, among others: [String]) {
        var texts: [String: [String]] = [:]
        for id in others where cardSizes.paragraphVectors[id] == nil {
            texts[id] = (model.document(id)?.body ?? [])
                .filter { $0.effectiveHeading == nil }
                .map(\.displayText).filter { $0.count >= 60 }.prefix(240).map { String($0.prefix(600)) }
        }
        let known = cardSizes.paragraphVectors
        Task.detached(priority: .userInitiated) {
            guard let embedding = NLEmbedding.sentenceEmbedding(for: .english),
                  let wanted = embedding.vector(for: phrase) else { return }
            var vectors = known
            for (id, paragraphs) in texts {
                vectors[id] = paragraphs.compactMap { embedding.vector(for: $0) }
            }
            func cosine(_ a: [Double], _ b: [Double]) -> Double {
                var dot = 0.0, na = 0.0, nb = 0.0
                for i in 0..<min(a.count, b.count) { dot += a[i] * b[i]; na += a[i] * a[i]; nb += b[i] * b[i] }
                return na > 0 && nb > 0 ? dot / (na.squareRoot() * nb.squareRoot()) : 0
            }
            let scored = others.compactMap { id -> (String, Double)? in
                guard let best = vectors[id]?.map({ cosine(wanted, $0) }).max() else { return nil }
                return (id, best)
            }
            let near = scored.filter { $0.1 >= 0.55 }.sorted { $0.1 > $1.1 }.prefix(8).map(\.0)
            let measured = vectors
            await MainActor.run {
                for (id, value) in measured { cardSizes.paragraphVectors[id] = value }
                guard cardSizes.relationPhrases[docID] == phrase, var relations = model.selectionRelations[docID],
                      let index = relations.firstIndex(where: { $0.title == "Says something similar" }) else { return }
                relations[index] = .init(title: "Says something similar", ids: Array(near), isAI: true)
                model.selectionRelations[docID] = relations
            }
        }
    }

    /// A relation chosen on a reading's sphere: lines from the reading to
    /// the cards it reaches; Show Only, every other card away as well. The
    /// same choice again — or a nil one — puts it away.
    private func performSelectionRelationRequest() {
        guard let request = model.selectionRelationRequest else { return }
        model.selectionRelationRequest = nil
        let lit = model.litSelectionRelation
        if request.title == nil
            || (lit?.docID == request.docID && lit?.title == request.title && lit?.only == request.only) {
            if relationShown?.from == request.docID { relationShown = nil }
            model.litSelectionRelation = nil
        } else if let title = request.title,
                  let relation = model.selectionRelations[request.docID]?.first(where: { $0.title == title }),
                  !relation.ids.isEmpty {
            relationShown = RelationShown(from: request.docID, title: "sel:" + title,
                                          ids: Set(relation.ids), only: request.only)
            model.litSelectionRelation = .init(docID: request.docID, title: title, only: request.only)
        }
        reload()
    }

    /// What a reading's Connect reaches (29 Nov 2026): the cards of the
    /// works it cites, and the concept and people cards standing whose
    /// names it mentions.
    private func connectedIDs(of docID: String) -> Set<String> {
        var ids = model.openDocCitations[docID] ?? []
        let keys = Set(model.concepts(mentionedIn: docID).map { LooseConceptMatch.key($0.term) })
        for item in items where !item.isGhost && Self.isConceptPill(item)
            && keys.contains(LooseConceptMatch.key(item.title)) {
            ids.insert(item.id)
        }
        return ids
    }

    /// The relation the selected words' defined concepts stand as.
    private static let selectedConceptsTitle = "sel:Defined concept"

    /// A reading's selected words naming defined concepts (29 Nov 2026,
    /// Frode): lines from the reading to everything in the room that
    /// carries them — each concept's own pill where it stands, and the
    /// other papers that name it — for as long as the words are selected.
    /// A relation the reader chose on the sphere is never replaced.
    private func showSelectedConceptLines() {
        if let current = relationShown, current.title != Self.selectedConceptsTitle { return }
        var shown: RelationShown?
        for (docID, concepts) in model.selectedConcepts
        where model.openDocIDs.contains(docID) && !concepts.isEmpty {
            let names = Set(concepts.flatMap(\.names))
            let keys = Set(names.map(LooseConceptMatch.key))
            var ids: Set<String> = []
            for item in items where !item.isGhost && item.id != docID {
                if Self.isConceptPill(item) {
                    if keys.contains(LooseConceptMatch.key(item.title)) { ids.insert(item.id) }
                } else if item.kind == .article, VisionModel.annotationAddress(item.id) != docID {
                    let text = item.title + "\n" + paperText(item.id)
                    if names.contains(where: { ConceptTerm.text(text, contains: $0) }) { ids.insert(item.id) }
                }
            }
            if !ids.isEmpty {
                shown = RelationShown(from: docID, title: Self.selectedConceptsTitle, ids: ids)
                break
            }
        }
        guard shown != relationShown else { return }
        relationShown = shown
        reload()
    }

    private func toggleAbstract(_ item: EPUBMapItem) {
        if abstractOpenIDs.contains(item.id) {
            abstractOpenIDs.remove(item.id)
        } else {
            abstractOpenIDs.insert(item.id)
            faceOnOpen(item)
        }
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index].showsAbstract = abstractOpenIDs.contains(item.id)
        }
    }

    /// The Shapes whose papers stand free in the room rather than on a
    /// panel or a wall — Timeline is the Hallway, Weight a curved wall,
    /// the grouping Shapes small walls on an arc.
    private static let freeStandingShapes: Set<String> = [
        RoomShape.constellation, .landscape, .colours, .citations, .territory, .faults,
    ].reduce(into: []) { $0.insert($1.rawValue) }

    /// Whether a paper stands free: in a free-standing Shape, and not
    /// resting on a real surface.
    // MARK: - Dust connectors (9 Nov 2026)

    /// The dust let go: on a node, it settles there — or, laid on a second
    /// node, becomes a connector between the two, and its window opens to
    /// say what they are to each other. Let go in the air, it stays.
    private func dropDust() {
        guard let dust = dustSeed.dust else { return }
        let at = dust.position(relativeTo: nil)
        var best: (item: EPUBMapItem, gap: Float)?
        for item in items where !item.isGhost && !item.isAside && !item.isFaded {
            guard let place = item.position else { continue }
            let gap = simd_distance(place, at)
            if gap < 0.16, gap < (best?.gap ?? .infinity) { best = (item, gap) }
        }
        guard let target = best?.item else { return }
        guard let first = dustSeed.boundTo else {
            dustSeed.bind(to: target.id)
            return
        }
        guard first != target.id, let venue = model.openJournalVenue,
              let from = items.first(where: { $0.id == first }) else { return }
        let connector = VisionModel.NodeConnector(
            venue: venue, from: from.id, to: target.id,
            fromTitle: shortTitle(from.title), toTitle: shortTitle(target.title))
        model.connectors.append(connector)
        dustSeed.dissolve()
        model.editingConnectorID = connector.id
        openWindow(id: "connector")
    }

    /// The node a hand's pinch is on or right beside: within its face's
    /// half-width and 4 cm more of its middle, however the card is turned.
    private func dustNode(at point: SIMD3<Float>) -> String? {
        var best: (id: String, gap: Float)?
        for item in items where !item.isGhost && !item.isAside && !item.isFaded {
            guard let place = item.position else { continue }
            let size = cardSizes.shown[item.id] ?? SIMD2<Float>(0.14, 0.07)
            let reach = max(size.x, size.y) / 2 + 0.04
            let gap = simd_distance(place, point)
            guard gap < reach else { continue }
            if gap < (best?.gap ?? .infinity) { best = (item.id, gap) }
        }
        return best?.id
    }

    /// The open room's connectors, as fire.
    /// The reader's own connections, each standing only while one of its
    /// two cards is chosen (15 Nov 2026, Frode: not all the time).
    private func rebuildSpindles() {
        let chosen = Set(items.lazy.filter(\.isSelected).map(\.id))
        connectorSpindles.rebuild(model.connectors.filter {
            $0.venue == model.openJournalVenue
                && (chosen.contains($0.from) || chosen.contains($0.to)
                    // The one just made, or open in its window, stands too.
                    || $0.id == model.editingConnectorID)
        })
    }


    // MARK: - Drop to Relate (8 Nov 2026)

    /// How far a paper dropped on another springs back from it.
    private static let relateBounce: Float = 0.15
    /// A Solid Sphere's reach from its node to a surface, and how far it
    /// springs back off one when let go against it.
    private static let solidRadius: Float = 0.04

    /// The paper a dropped one was set down on: another standing paper on
    /// much the same plane, the two faces overlapping well — the nearest,
    /// if more than one.
    private func relateTarget(for moved: EPUBMapItem) -> EPUBMapItem? {
        guard !moved.isGhost, !moved.isAside, let at = moved.position else { return nil }
        let mine = cardSizes.shown[moved.id] ?? SIMD2<Float>(0.14, 0.09)
        var best: (item: EPUBMapItem, gap: Float)?
        for other in items where other.id != moved.id && other.kind == .article
            && !other.isGhost && !other.isAside && !other.isFaded
            // A Solid Sphere is a billiard ball, never read with another.
            && !(other.wearsLook && other.look == .solid) {
            guard let there = other.position else { continue }
            let size = cardSizes.shown[other.id] ?? mine
            let d = at - there
            guard abs(d.z) < 0.08,
                  abs(d.x) < (mine.x + size.x) * 0.35,
                  abs(d.y) < (mine.y + size.y) * 0.35 else { continue }
            let gap = simd_length(SIMD2<Float>(d.x, d.y))
            if gap < (best?.gap ?? .infinity) { best = (other, gap) }
        }
        return best?.item
    }

    /// The paper by this person a card was let go on: one of the room's
    /// papers they wrote, its face — forward of its node by its lift when
    /// open — under the card's middle, within 10 cm of it. The nearest.
    private func ownPaper(under moved: EPUBMapItem) -> EPUBMapItem? {
        guard let at = moved.position else { return nil }
        let papers = labelMembers(moved)
        var best: (item: EPUBMapItem, gap: Float)?
        for paper in items where paper.kind == .article && papers.contains(paper.id) && !paper.isGhost {
            guard var face = paper.position else { continue }
            if paper.isSelected, paper.showsAbstract { face.z += paper.openLift }
            let size = cardSizes.shown[paper.id] ?? SIMD2<Float>(0.14, 0.09)
            let d = at - face
            guard abs(d.z) < 0.1, abs(d.x) < size.x / 2, abs(d.y) < size.y / 2 else { continue }
            let gap = simd_length(d)
            if gap < (best?.gap ?? .infinity) { best = (paper, gap) }
        }
        return best?.item
    }

    /// The dropped paper springs 15 cm back off the other, away from it
    /// (back the way it came when it landed dead centre), on its own plane.
    private func bounce(_ moved: EPUBMapItem, from target: EPUBMapItem) {
        guard let drop = moved.position, let there = target.position else { return }
        let start = items.first(where: { $0.id == moved.id })?.position ?? drop
        var away = SIMD2<Float>(drop.x - there.x, drop.y - there.y)
        if simd_length(away) < 0.01 { away = SIMD2<Float>(start.x - there.x, start.y - there.y) }
        if simd_length(away) < 0.01 { away = SIMD2<Float>(0, 1) }
        away = simd_normalize(away)
        var bounced = moved
        bounced.position = SIMD3<Float>(drop.x + away.x * Self.relateBounce,
                                        drop.y + away.y * Self.relateBounce,
                                        drop.z)
        NodeGlide.open()
        keepPlacements(of: [bounced])
    }

    /// The model's account of how two papers relate, onto the panel over
    /// their line as it arrives. All the room knows of each goes in — its
    /// title, authors, place in the series, abstract or key sentence — and
    /// how many works the two both cite.
    private func relate(_ a: EPUBMapItem, with b: EPUBMapItem) {
        let answer = relateLines.begin(from: a.id, to: b.id,
                                       first: shortTitle(a.title), second: shortTitle(b.title))
        func about(_ item: EPUBMapItem) -> String {
            var lines = ["Title: \(item.title)"]
            if !item.author.isEmpty { lines.append("Authors: \(item.author)") }
            if let stamp = item.stamp { lines.append("Published: \(stamp)") }
            let gist = item.abstract.isEmpty
                ? (item.keySentence ?? item.firstSentence ?? "")
                : item.abstract
            if !gist.isEmpty { lines.append("Abstract: \(gist)") }
            return lines.joined(separator: "\n")
        }
        let shared = Set(a.citedIDs).intersection(b.citedIDs).count
        let citing = shared > 0
            ? "The two cite \(shared) of the same works."
            : "They cite none of the same works."
        let prompt = "First article:\n\(about(a))\n\nSecond article:\n\(about(b))\n\n\(citing)"
        let instructions = """
            A reader has just set one article down on another in a spatial reading room, \
            asking how the two relate. In two to four plain sentences say what they share, \
            where they differ or disagree, and what reading them together offers. Draw only \
            on what is given; if it is too little to tell, say so plainly. No preamble, no \
            headings, no lists.
            """
        relateLines.work = Task { @MainActor in
            do {
                let result = try await OrigamiLLM.shared.respond(
                    instructions: instructions, to: prompt, transformingContent: true,
                    onPartial: { partial in answer.text = partial })
                guard !Task.isCancelled else { return }
                answer.text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                answer.by = result.modelName
            } catch {
                guard !Task.isCancelled else { return }
                answer.failure = error.localizedDescription
            }
            answer.working = false
        }
    }

    private func standsFree(_ item: EPUBMapItem) -> Bool {
        item.kind == .article && !item.isGhost && liftedCards[item.id]?.stuck == nil
            && Self.freeStandingShapes.contains(roomShape?.shape ?? "")
    }

    /// A free-standing paper opening no longer turns to the reader by
    /// itself (Fabien billboarding, 9 Nov 2026): only carrying turns it.
    private func faceOnOpen(_ item: EPUBMapItem) {}

    // MARK: - Lift — a card snapped off the map, stuck to a surface

    private func toggleLift(_ item: EPUBMapItem) {
        if liftedCards[item.id] != nil {
            putBack(item)
        } else {
            lift(item)
        }
    }

    private func lift(_ item: EPUBMapItem, sticks: Bool? = nil) {
        // The LIVE card, not the attachment's captured copy — a drag
        // or fist-carry since the button was built would otherwise
        // leave the ghost standing off the card's true place.
        let live = items.first { $0.id == item.id } ?? item
        guard let position = live.position else { return }
        liftedCards[item.id] = LiftedCard(home: position, sticks: sticks)
        // The card steps toward the reader, visibly off its slot.
        placed[item.id] = position + SIMD3<Float>(0, 0, 0.3)
        saveLiftedCards()
        savePlacedNow()
        reload()
    }

    /// Layout ▸ Remove Ghosts (15 Nov 2026, Frode): every lifted card in
    /// the room (not one stuck to a real surface) back in its slot, so its
    /// ghost goes — as pinching each ghost does.
    private func removeGhosts() {
        // A paper stuck to a panel keeps its ghost: it is put up, not stray.
        let home = liftedCards.filter { $0.value.stuck == nil && RoomFrames.shared.panelHolding($0.key) == nil }
        guard !home.isEmpty else { return }
        for (id, lifted) in home {
            liftedCards[id] = nil
            placed[id] = lifted.home
        }
        saveLiftedCards()
        savePlacedNow()
        NodeGlide.open()
        reload()
    }

    private func putBack(_ item: EPUBMapItem) {
        guard let lifted = liftedCards[item.id] else { return }
        // Home from a panel too (18 Nov 2026).
        RoomFrames.shared.release(item.id)
        liftedCards[item.id] = nil
        placed[item.id] = lifted.home
        saveLiftedCards()
        savePlacedNow()
        reload()
    }

    private func savePlacedNow() {
        EPUBMapLayoutStore.save(placed, community: model.index.folderURL,
                                sharedKeys: sharedKeyByID)
        sharedLayoutAdoptedAt = Date()
    }

    /// The lifted cards' place-holders, one per lifted card still in
    /// the room — a card whose journal closed leaves no stray ghost.
    private func ghostItems(among built: [EPUBMapItem]) -> [EPUBMapItem] {
        liftedCards.compactMap { id, lifted in
            guard let original = built.first(where: { $0.id == id }) else { return nil }
            var ghost = EPUBMapItem(
                id: "ghost:" + id,
                title: String(original.title.split(separator: "\n").first ?? ""),
                author: "",
                kind: original.kind,
                position: lifted.home)
            ghost.isGhost = true
            ghost.visionTheme = original.visionTheme
            return ghost
        }
    }

    /// How near a real surface a held card has to come before it takes
    /// it. Not so far that a card crossing a room flattens against a
    /// wall it was only passing, near enough that a hand does not have
    /// to touch the plaster. (18 cm, 17 Sep 2026.)
    private static let surfaceReach: Float = 0.18

    /// Where a floating lifted card would land: the nearest real
    /// surface within reach, with the pose the card wears there — every
    /// wall, table, counter, seat and the floor itself, as plane
    /// detection reports them. Nil in open air.
    ///
    /// The Map's own two plane anchors (one wall, one table) stand in
    /// while plane detection has nothing yet — the simulator, or the
    /// first seconds in a room.
    private func surfacePose(for position: SIMD3<Float>, reach wanted: Float? = nil,
                             wallsOnly: Bool = false)
        -> (position: SIMD3<Float>, orientation: simd_quatf)? {
        let surfaceReach = wanted ?? Self.surfaceReach
        if roomSurfaces.isReading,
           let pose = roomSurfaces.nearestPose(to: position,
                                               reach: surfaceReach,
                                               head: faceTurner.headPosition(),
                                               wallsOnly: wallsOnly) {
            return pose
        }
        // Walls only: the room's one known wall, never the desk.
        if wallsOnly {
            guard let wall = roomWallAnchor, wall.isAnchored else { return nil }
            let point = wall.position(relativeTo: nil)
            var normal = wall.convert(direction: SIMD3<Float>(0, 1, 0), to: nil)
            normal.y = 0
            let length = simd_length(normal)
            guard length > 1e-3 else { return nil }
            normal /= length
            if let head = faceTurner.headPosition(), simd_dot(normal, head - point) < 0 { normal = -normal }
            let distance = simd_dot(position - point, normal)
            guard abs(distance) < surfaceReach else { return nil }
            return (position - normal * distance + normal * Self.flushGap,
                    simd_quatf(angle: atan2(normal.x, normal.z), axis: SIMD3<Float>(0, 1, 0)))
        }
        let reach = surfaceReach
        var best: (position: SIMD3<Float>, orientation: simd_quatf, distance: Float)?
        if let wall = roomWallAnchor, wall.isAnchored {
            let point = wall.position(relativeTo: nil)
            // A plane anchor's local Y is its normal; flattened, and
            // pointed into the room (toward the viewer when known).
            var normal = wall.convert(direction: SIMD3<Float>(0, 1, 0), to: nil)
            normal.y = 0
            let length = simd_length(normal)
            if length > 1e-3 {
                normal /= length
                if let head = faceTurner.headPosition(),
                   simd_dot(normal, head - point) < 0 {
                    normal = -normal
                }
                let distance = simd_dot(position - point, normal)
                if abs(distance) < reach {
                    let landed = position - normal * distance + normal * Self.flushGap
                    // The card's front (+Z) turned along the normal.
                    let turn = simd_quatf(angle: atan2(normal.x, normal.z),
                                          axis: SIMD3<Float>(0, 1, 0))
                    best = (landed, turn, abs(distance))
                }
            }
        }
        if let desk = deskAnchor, desk.isAnchored {
            let deskPlace = desk.position(relativeTo: nil)
            let gap = position.y - deskPlace.y
            let across = simd_length(SIMD2(position.x - deskPlace.x,
                                           position.z - deskPlace.z))
            if gap > -0.05, gap < reach, across < 1.2,
               best == nil || abs(gap) < best!.distance {
                var landed = position
                landed.y = deskPlace.y + 0.01
                // Lying flat, face up: the front turned to the ceiling.
                let flat = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))
                best = (landed, flat, abs(gap))
            }
        }
        return best.map { ($0.position, $0.orientation) }
    }

    // MARK: - The watch's Layout — Author Map's align, distribute, sort

    /// The cards a Layout verb moves: the selected standing articles,
    /// or every standing article when nothing is chosen.
    /// A Shape is the whole room's (2 Nov 2026): every paper standing, chosen
    /// or not — Layout alone narrows to what is selected. (A Shape run while
    /// one card stood open used to shape that card alone, so seemed not to
    /// take.)
    private func shapeTargets() -> [EPUBMapItem] {
        items.filter {
            standsOnWall($0) && !$0.isAside && !$0.isGhost
                && $0.position != nil && liftedCards[$0.id] == nil
        }
    }

    private func watchLayoutTargets() -> [EPUBMapItem] {
        let standing = items.filter {
            standsOnWall($0) && !$0.isAside && !$0.isGhost
                && $0.position != nil && liftedCards[$0.id] == nil
        }
        let selected = standing.filter(\.isSelected)
        return selected.isEmpty ? standing : selected
    }

    /// A record's own date, for the Time sorts — the undated sort last.
    private func watchDate(_ id: String) -> Date {
        model.record(forDocID: id)?.dateISO
            .flatMap(LiquidDoc.parseISO8601) ?? .distantFuture
    }

    private func runWatchLayout(_ option: WatchLayoutOption) {
        let targets = watchLayoutTargets()
        guard targets.count > 1 else { return }
        var xy: [String: SIMD2<Float>] = [:]
        for target in targets {
            guard let position = target.position else { continue }
            xy[target.id] = SIMD2(position.x, position.y)
        }
        let xs = xy.values.map(\.x), ys = xy.values.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return }
        let count = Float(targets.count)
        // A degenerate span (a stacked pile) opens to the wall's pitch.
        let spanX = max(maxX - minX, (count - 1) * Self.columnPitch)
        let spanY = max(maxY - minY, (count - 1) * Self.rowPitch)
        func spreadY(_ ordered: [EPUBMapItem]) {
            let top = (minY + maxY) / 2 + spanY / 2
            for (index, item) in ordered.enumerated() {
                xy[item.id]?.y = top - spanY * Float(index) / max(count - 1, 1)
            }
        }
        func spreadX(_ ordered: [EPUBMapItem]) {
            let leading = (minX + maxX) / 2 - spanX / 2
            for (index, item) in ordered.enumerated() {
                xy[item.id]?.x = leading + spanX * Float(index) / max(count - 1, 1)
            }
        }
        let byTitle: (EPUBMapItem, EPUBMapItem) -> Bool = {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        switch option {
        case .left:
            for id in xy.keys { xy[id]?.x = minX }
        case .center:
            let mid = xs.reduce(0, +) / count
            for id in xy.keys { xy[id]?.x = mid }
        case .right:
            for id in xy.keys { xy[id]?.x = maxX }
        case .middle:
            // One row: the cards keep their x and meet at the middle
            // height — Center's counterpart, Author's "Horizontal".
            let mid = ys.reduce(0, +) / count
            for id in xy.keys { xy[id]?.y = mid }
        case .down:
            // Spread down the wall in the standing top-to-bottom order.
            spreadY(targets.sorted { ($0.position?.y ?? 0) > ($1.position?.y ?? 0) })
        case .across:
            // And the same left to right, in the order they stand —
            // no sort, just even air between them.
            spreadX(targets.sorted { ($0.position?.x ?? 0) < ($1.position?.x ?? 0) })
        case .sortVertical:
            spreadY(targets.sorted(by: byTitle))
        case .sortVerticalReverse:
            spreadY(targets.sorted { byTitle($1, $0) })
        case .sortHorizontal:
            spreadX(targets.sorted(by: byTitle))
        case .sortHorizontalReverse:
            spreadX(targets.sorted { byTitle($1, $0) })
        case .time:
            spreadX(targets.sorted { watchDate($0.id) < watchDate($1.id) })
        case .timeReverse:
            spreadX(targets.sorted { watchDate($0.id) > watchDate($1.id) })
        }
        applyWatchPositions(xy)
    }

    /// Writes the arranged plane positions back to the cards — depth
    /// stays the year's own — into the placement memory, and rebuilds.
    /// The moment before is remembered whole, for the watch's Undo.
    private func applyWatchPositions(_ xy: [String: SIMD2<Float>]) {
        var snapshot: [String: SIMD3<Float>] = [:]
        var moved: [EPUBMapItem] = []
        for index in items.indices {
            guard let target = xy[items[index].id],
                  var position = items[index].position else { continue }
            snapshot[items[index].id] = position
            position.x = min(max(target.x, spaceShift.x - 3), spaceShift.x + 3)
            position.y = min(max(target.y, 0.95), 2.2)
            items[index].position = position
            moved.append(items[index])
        }
        // A fresh arrangement is a fresh step back: whatever a Gather
        // carried before it is no longer part of the way home.
        if !snapshot.isEmpty {
            watchUndo = snapshot
            watchUndoShift = nil
            watchUndoTimeFree = nil
        }
        arrangedFree = Set(moved.filter(\.isSelected).map(\.id))
        keepPlacements(of: moved)
        reload()
        updateWatchChips()
    }

    /// The arrangement's way back: every card returns to where it stood
    /// the moment the option was chosen. One step — a second pinch has
    /// nothing further to restore until the next arrangement.
    private func undoWatchArrangement() {
        // Gather carried the whole space as well as the cards: the
        // space goes back first, so the walls and the graphs return
        // with them rather than standing where the carry left them.
        if let shift = watchUndoShift {
            watchUndoShift = nil
            commitSpaceShift(-shift)
        }
        let snapshot = watchUndo
        watchUndo = nil
        // An arrangement that freed (or restored) the timeline puts that
        // back too, before the places return.
        if let wasFree = watchUndoTimeFree {
            watchUndoTimeFree = nil
            setTimeFree(wasFree)
        }
        var moved: [EPUBMapItem] = []
        for index in items.indices {
            guard let position = snapshot?[items[index].id] else { continue }
            items[index].position = position
            moved.append(items[index])
        }
        keepPlacements(of: moved)
        reload()
        updateWatchChips()
    }

    // MARK: - Shapes

    /// The Shapes a room can take (the volume bar's Shapes menu). Only
    /// Timeline orders the papers by time — each volume (or year) its own
    /// plane, as the room has always stood. Every other Shape gathers the
    /// papers by what they share and pays no regard to time: depth is
    /// freed for the room (`timeFreeVenues`) until Timeline is chosen.
    ///
    /// The groupings read the Mac's corpus record (Build Corpus
    /// Relations): its meaning groups and map, keyword themes, the books'
    /// glossary terms, the people the pieces mention; Authors reads the
    /// cards' own bylines. Each group stands as a small wall on an arc
    /// around the reader, under a label card — choosing the label draws a
    /// line to each of its papers.
    enum RoomShape: String, CaseIterable {
        case timeline, meaning, themes, concepts, authors, people, images, constellation, colours, weight, landscape,
             citations, territory, faults, exhibition, chandelier

        var title: String {
            switch self {
            // The room as it first stood (1 Nov 2026: Timeline renamed).
            case .timeline: "Hallway"
            case .meaning: "Meaning"
            case .themes: "Themes"
            case .concepts: "Concepts"
            case .authors: "Authors"
            case .people: "People Mentioned"
            case .images: "Images"
            case .constellation: "Constellation"
            case .colours: "Colour Cluster"
            case .weight: "Weight"
            case .landscape: "Landscape"
            case .citations: "Citation Mountains"
            case .territory: "Your Territory"
            case .faults: "Fault Lines"
            case .exhibition: "Exhibition"
            case .chandelier: "Chandelier"
            }
        }
    }

    /// A group's label card in the room, kept per room across launches.
    struct ShapeLabel: Codable, Hashable {
        let id: String
        let title: String
        let members: [String]
        let x: Float, y: Float, z: Float
    }

    struct StoredShape: Codable {
        var shape: String
        var labels: [ShapeLabel]
        /// Connect to Ground (9 Nov 2026): every paper on a stand to the
        /// floor, whatever the Sculpture. Kept with the room's Sculpture.
        var grounded: Bool?
        /// Connect to Ceiling (9 Nov 2026): every paper hung by a line from
        /// the ceiling instead — no plate up there. Ground or Ceiling, not both.
        var ceiling: Bool?
    }

    static let shapeLabelPrefix = "shape:"

    /// Every room's Shape and labels, by venue.
    @AppStorage("mapShapesByVenue") private var storedShapesRaw = ""

    private var storedShapes: [String: StoredShape] {
        (try? JSONDecoder().decode([String: StoredShape].self, from: Data(storedShapesRaw.utf8))) ?? [:]
    }

    private var roomShape: StoredShape? {
        model.openJournalVenue.flatMap { storedShapes[$0] }
    }

    private func storeShape(_ shape: RoomShape, labels: [ShapeLabel]) {
        guard let venue = model.openJournalVenue else { return }
        var all = storedShapes
        all[venue] = StoredShape(shape: shape.rawValue, labels: labels, grounded: all[venue]?.grounded)
        // Onto a panel, a wall or back to the Hallway: open cards stand upright.
        if !Self.freeStandingShapes.contains(shape.rawValue) { cardTick.heldFacing = [:] }
        if let data = try? JSONEncoder().encode(all), let text = String(data: data, encoding: .utf8) {
            storedShapesRaw = text
        }
        model.currentShapeID = shape.rawValue
    }

    /// The Shapes menu as the bar shows it: each Shape, dimmed with what it
    /// waits for when the room's corpus record lacks its data.
    private func syncShapeChoices() {
        let papers = items.filter { $0.kind == .article && !$0.isGhost }.map(\.id)
        let corpus = model.roomCorpus(for: papers)?.corpus
        // Meaning and Constellation fall back on Apple's sentence
        // embedding, so they stand in any room, record or none.
        var available: Set<String> = [RoomShape.timeline.rawValue, RoomShape.authors.rawValue,
                                      RoomShape.meaning.rawValue, RoomShape.images.rawValue,
                                      RoomShape.constellation.rawValue, RoomShape.colours.rawValue,
                                      RoomShape.weight.rawValue, RoomShape.landscape.rawValue,
                                      RoomShape.territory.rawValue, RoomShape.exhibition.rawValue,
                                      RoomShape.chandelier.rawValue]
        if corpus != nil { available.insert(RoomShape.citations.rawValue) }
        if !(corpus?.stances ?? []).isEmpty { available.insert(RoomShape.faults.rawValue) }
        if !(corpus?.themes ?? []).isEmpty { available.insert(RoomShape.themes.rawValue) }
        if !(corpus?.terms ?? []).isEmpty { available.insert(RoomShape.concepts.rawValue) }
        if !(corpus?.people ?? []).isEmpty { available.insert(RoomShape.people.rawValue) }
        // A series and a journal alike: the Mac's Build Corpus Relations.
        let wanting = " — Build Corpus Relations on the Mac"
        model.shapeChoices = RoomShape.allCases.map { shape in
            let waiting = !available.contains(shape.rawValue)
            return .init(id: shape.rawValue, title: shape.title + (waiting ? wanting : ""))
        }
        if model.shapeAvailable != available { model.shapeAvailable = available }
        let current = roomShape?.shape ?? RoomShape.timeline.rawValue
        if model.currentShapeID != current { model.currentShapeID = current }
        let grounded = roomShape?.grounded ?? false
        if model.roomGrounded != grounded { model.roomGrounded = grounded }
        let ceiling = roomShape?.ceiling ?? false
        if model.roomCeiling != ceiling { model.roomCeiling = ceiling }
    }

    /// The Exhibition and Connect to Ground on each rebuild (9 Nov 2026):
    /// in the Exhibition every standing paper reads open and leans back
    /// toward the reader — a paper carried since keeps the turn it was set
    /// down at; with either, each paper's stand in its first colour (grey
    /// for one without), handed to the tick that keeps it under its card.
    private func stageExhibition(_ built: inout [EPUBMapItem]) {
        let exhibiting = roomShape?.shape == RoomShape.exhibition.rawValue
        // The Chandelier hangs every paper from the ceiling, whatever
        // Connect to Ceiling says.
        let chandeliering = roomShape?.shape == RoomShape.chandelier.rawValue
        let ceiling = chandeliering || (roomShape?.ceiling ?? false)
        var hungConcepts: [String: [RoomChandelierConcepts.Concept]] = [:]
        var pieceOf: [String: BoundVolume.Article]?
        let grounded = exhibiting || ceiling || (roomShape?.grounded ?? false)
        let reader = spaceShift + documentsShift
        var leaning: Set<String> = []
        var stands: [String: String] = [:]
        for index in built.indices {
            let item = built[index]
            guard item.kind == .article, !item.isGhost, !item.isAside,
                  let place = item.position, liftedCards[item.id]?.stuck == nil else { continue }
            if exhibiting {
                built[index].isExhibited = true
                leaning.insert(item.id)
                if cardTick.heldFacing[item.id] == nil {
                    cardTick.heldFacing[item.id] = Self.exhibitTurn(at: place, toward: reader)
                }
            }
            if grounded { stands[item.id] = item.tagColors.first ?? "" }
            if chandeliering {
                let named = chandelierConcepts(item.id) {
                    if let known = pieceOf { return known }
                    let index = model.roomPieceIndex()
                    pieceOf = index
                    return index
                }
                if !named.isEmpty { hungConcepts[item.id] = named }
            }
        }
        roomChandelier.hang(hungConcepts)
        // Out of the Exhibition: its cards stand upright again.
        for id in cardTick.leaning.subtracting(leaning) { cardTick.heldFacing[id] = nil }
        cardTick.leaning = leaning
        cardTick.standsFromMiddle = exhibiting
        cardTick.hangsFromCeiling = ceiling
        cardTick.standColours = stands
    }

    /// Sculptures ▸ Connect to Ground (9 Nov 2026): stands to the floor
    /// under every paper, or none — the Exhibition has them either way.
    private func toggleGrounded() {
        guard let venue = model.openJournalVenue else { return }
        var all = storedShapes
        var stored = all[venue] ?? StoredShape(shape: RoomShape.timeline.rawValue, labels: [])
        stored.grounded = !(stored.grounded ?? false)
        if stored.grounded == true { stored.ceiling = false }
        all[venue] = stored
        if let data = try? JSONEncoder().encode(all), let text = String(data: data, encoding: .utf8) {
            storedShapesRaw = text
        }
        model.roomGrounded = stored.grounded ?? false
        model.roomCeiling = stored.ceiling ?? false
        reload()
    }

    /// Sculptures ▸ Connect to Ceiling (9 Nov 2026): a line from every
    /// paper up to the ceiling, or none; on, Connect to Ground goes off. In
    /// the Exhibition the papers hang from it in place of their stands.
    private func toggleCeiling() {
        guard let venue = model.openJournalVenue else { return }
        var all = storedShapes
        var stored = all[venue] ?? StoredShape(shape: RoomShape.timeline.rawValue, labels: [])
        stored.ceiling = !(stored.ceiling ?? false)
        if stored.ceiling == true { stored.grounded = false }
        all[venue] = stored
        if let data = try? JSONEncoder().encode(all), let text = String(data: data, encoding: .utf8) {
            storedShapesRaw = text
        }
        model.roomGrounded = stored.grounded ?? false
        model.roomCeiling = stored.ceiling ?? false
        reload()
    }

    /// The room takes a Shape.
    private func runShape(_ shape: RoomShape) {
        // Whatever it builds is brought within reach of the reader
        // (10 Nov 2026) — see `nearReader`.
        cardSizes.shaping = true
        defer { cardSizes.shaping = false }
        switch shape {
        case .timeline:
            // The room as it first stood: Widen Depth's stretch let go too.
            depthStretch = 1
            runTimelineShape()
        case .constellation: runConstellationShape()
        case .weight: runWeightShape()
        case .landscape: runLandscapeShape()
        case .colours: runColourPolygonShape()
        case .citations: runCitationMountainsShape()
        case .territory: runTerritoryShape()
        case .faults: runFaultLinesShape()
        case .exhibition: runExhibitionShape()
        case .chandelier: runChandelierShape()
        default:
            let targets = shapeTargets()
            guard targets.count > 2 else { return }
            let groups = shapeGroups(shape, among: targets)
            guard !groups.isEmpty else { return }
            placeGroups(groups, shape: shape)
        }
    }

    /// Timeline: every paper back to its seat on its volume's (or year's)
    /// plane, the group labels gone — the room as it first stood.
    private func runTimelineShape() {
        var snapshot: [String: SIMD3<Float>] = [:]
        for item in items where item.kind == .article && !item.isGhost && liftedCards[item.id] == nil {
            if let position = item.position { snapshot[item.id] = position }
            placed[item.id] = nil
        }
        watchUndo = snapshot
        watchUndoShift = nil
        watchUndoTimeFree = isTimeFree
        setTimeFree(false)
        storeShape(.timeline, labels: [])
        savePlacedNow()
        reload()
        updateWatchChips()
    }

    /// An exhibit's lean (9 Nov 2026): back 45° like a drafting table, its
    /// top edge away from the reader, its face turned up.
    static let exhibitTilt = simd_quatf(angle: -.pi / 4, axis: SIMD3<Float>(1, 0, 0))

    /// Turned to the reader's place, yaw only, then leant back on its stand.
    static func exhibitTurn(at place: SIMD3<Float>, toward reader: SIMD3<Float>) -> simd_quatf {
        let to = reader - place
        return simd_quatf(angle: atan2(to.x, to.z), axis: SIMD3<Float>(0, 1, 0)) * exhibitTilt
    }

    /// The Exhibition (9 Nov 2026, as in Knowledge Space): every paper open
    /// on its own stand at table height, in rings round the reader, oldest
    /// first — the first ring centred straight ahead, each further ring a
    /// step out, a little higher, and offset half a place so it shows
    /// between the nearer ones. Each stand wears the paper's first colour.
    private func runExhibitionShape() {
        let targets = shapeTargets().sorted {
            let a = watchDate($0.id), b = watchDate($1.id)
            return a != b ? a < b : $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        guard !targets.isEmpty else { return }
        let reader = spaceShift + documentsShift
        let baseRadius: Float = 1.5, ringGap: Float = 0.9, spacing: Float = 0.45
        let baseHeight: Float = 1.0, rise: Float = 0.12
        var placedNow: [String: SIMD3<Float>] = [:]
        var start = 0, ring = 0
        while start < targets.count {
            let r = baseRadius + Float(ring) * ringGap
            let capacity = max(1, Int(2 * Float.pi * r / spacing))
            let members = targets[start..<min(start + capacity, targets.count)]
            let step = 2 * Float.pi / Float(capacity)
            let offset = ring % 2 == 0 ? 0 : step / 2
            for (i, item) in members.enumerated() {
                // Azimuth 0 is straight ahead, -z, as the other Sculptures stand.
                let azimuth = (Float(i) - Float(members.count - 1) / 2) * step + offset
                placedNow[item.id] = SIMD3<Float>(reader.x + sin(azimuth) * r,
                                                  baseHeight + Float(ring) * rise,
                                                  reader.z - cos(azimuth) * r)
            }
            start += members.count
            ring += 1
        }
        storeShape(.exhibition, labels: [])
        // Each turned afresh to where the reader stands now.
        for id in placedNow.keys { cardTick.heldFacing[id] = nil }
        NodeGlide.open()
        applyWatchPositions3D(placedNow, heights: 0.6...2.6)
    }

    /// The Chandelier (27 Nov 2026, Author's knowledge chandelier, after
    /// Eric): the papers hung from the ceiling in a ring, oldest nearest
    /// the reader and on round to the right, 0.7 m below the ceiling as
    /// Author hangs a document's sections — each one's concepts hanging
    /// under it (`RoomChandelierConcepts`). The ring is 1.4 m ahead, its
    /// middle further off when it is wider than that, so the reader stands
    /// outside it; the ceiling the headset found, never more than 1.6 m
    /// over the head.
    private func runChandelierShape() {
        let targets = shapeTargets().sorted {
            let a = watchDate($0.id), b = watchDate($1.id)
            return a != b ? a < b : $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        guard !targets.isEmpty else { return }
        let pose = faceTurner.headPose()
        let head = pose?.position ?? (spaceShift + documentsShift + SIMD3<Float>(0, 1.6, 0))
        var forward = pose.map { SIMD3<Float>($0.forward.x, 0, $0.forward.z) } ?? SIMD3<Float>(0, 0, -1)
        forward = simd_length(forward) > 0.01 ? simd_normalize(forward) : SIMD3<Float>(0, 0, -1)
        let found = roomSurfaces.ceilingHeight() ?? MapCardTick.usualCeiling
        let ceiling = min(max(found, head.y + 0.5), head.y + 1.6)
        // Room round the ring for each: a card's width and a gap.
        let radius = max(0.45, Float(targets.count) * (Self.columnPitch + 0.08) / (2 * .pi))
        let middle = head + forward * max(1.4, radius + 0.6)
        let turn = atan2(-forward.x, -forward.z)
        var placedNow: [String: SIMD3<Float>] = [:]
        for (index, item) in targets.enumerated() {
            // The first nearest the reader (+z), on round to the right.
            let angle = Float(index) / Float(targets.count) * 2 * .pi + turn
            placedNow[item.id] = SIMD3<Float>(middle.x + radius * sin(angle), ceiling - 0.7,
                                              middle.z + radius * cos(angle))
        }
        storeShape(.chandelier, labels: [])
        NodeGlide.open()
        applyWatchPositions3D(placedNow, heights: 0.6...2.9)
    }

    /// What hangs under a paper in the Chandelier: the concepts its book
    /// carries (those its pages use, where the binding says), the reader's
    /// Defined Concepts it uses, else its keywords — six at most, as
    /// Author hangs under a section.
    private func chandelierConcepts(_ id: String, pieces: () -> [String: BoundVolume.Article])
        -> [RoomChandelierConcepts.Concept] {
        if let known = Self.chandelierConceptCache[id] { return known }
        let piece = pieces()[id]
        var found: [RoomChandelierConcepts.Concept] = []
        var names = Set<String>()
        func add(_ title: String, _ detail: String) {
            let key = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, names.insert(key).inserted else { return }
            found.append(.init(title: title, detail: detail))
        }
        if let doc = model.document(id) {
            let used = Set(piece?.concepts ?? [])
            for concept in doc.concepts where used.isEmpty || used.contains(concept.id) {
                add(concept.name, concept.userDefinition ?? concept.description)
            }
        }
        for name in piece?.definedConcepts ?? [] { add(name, "") }
        if found.isEmpty {
            let keywords = piece.map(\.keywords).flatMap { $0.isEmpty ? nil : $0 }
                ?? model.seriesIndex?.entry(id)?.keywords ?? []
            for keyword in keywords { add(keyword, "") }
        }
        let hung = Array(found.prefix(6))
        Self.chandelierConceptCache[id] = hung
        return hung
    }

    /// Read once a paper: its concepts do not change while the room stands.
    private static var chandelierConceptCache: [String: [RoomChandelierConcepts.Concept]] = [:]

    /// The groups a Shape makes of the papers, each with how typical each
    /// member is (1 where the Shape has no measure of it).
    private func shapeGroups(_ shape: RoomShape, among targets: [EPUBMapItem])
        -> [(label: String, members: [(item: EPUBMapItem, fit: Float)])] {
        let byID = Dictionary(targets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let record = model.roomCorpus(for: targets.map(\.id))
        func docs(_ pieces: [String]) -> Set<String> {
            Set(pieces.compactMap { record?.docOfPiece[$0] }.filter { byID[$0] != nil })
        }
        func plain(_ sets: [(label: String, ids: Set<String>)], rest: String)
            -> [(label: String, members: [(item: EPUBMapItem, fit: Float)])] {
            Self.coveringGroups(sets, among: Set(byID.keys), rest: rest).map { group in
                (group.label, group.ids.compactMap { byID[$0] }.sorted { $0.title < $1.title }.map { ($0, Float(1)) })
            }
        }
        switch shape {
        case .colours:
            // Colour Cluster (2 Nov 2026): each paper stands with the first
            // of its colours, in the colour key's order — a paper of one
            // colour at the heart of its group, one of several toward its
            // edge; the uncoloured stand apart behind.
            let order = model.tags.tags.filter(\.isOn)
            var groups: [(label: String, members: [(item: EPUBMapItem, fit: Float)])] = order.map { ($0.name, []) }
            var none: [(item: EPUBMapItem, fit: Float)] = []
            for item in targets.sorted(by: { $0.title < $1.title }) {
                guard let first = item.tagColors.first,
                      let index = order.firstIndex(where: { $0.color == first }) else {
                    none.append((item, 1))
                    continue
                }
                groups[index].members.append((item, item.tagColors.count == 1 ? 1 : 0.6))
            }
            if !none.isEmpty { groups.append(("No colour", none)) }
            return groups.filter { !$0.members.isEmpty }
        case .meaning:
            if let meaning = record?.corpus.meaning {
                return plain(meaning.groups.map { ($0.label, docs($0.pieces)) }, rest: "Elsewhere")
            }
            return localMeaningGroups(targets)
        case .themes:
            return plain((record?.corpus.themes ?? []).map { ($0.label, docs($0.pieces)) }, rest: "Other themes")
        case .concepts:
            return plain((record?.corpus.terms ?? []).map { ($0.name, docs($0.pieces)) }, rest: "No shared concept")
        case .people:
            return plain((record?.corpus.people ?? []).map { ($0.name, docs($0.pieces)) }, rest: "Names no one")
        case .authors:
            // One person however the volumes wrote them: "Frode Alexander
            // Hegland" is "Frode Hegland", "Bénétou" is "Benetou" — first
            // and last name, accents folded. The group wears the form used
            // most.
            var byAuthor: [String: Set<String>] = [:]
            var forms: [String: [String: Int]] = [:]
            for item in targets {
                for name in paperAuthors(item.id) {
                    let words = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                        .split(separator: " ")
                    guard let first = words.first, let last = words.last else { continue }
                    let key = String(first) + " " + String(last)
                    byAuthor[key, default: []].insert(item.id)
                    forms[key, default: [:]][name, default: 0] += 1
                }
            }
            let sets = byAuthor.filter { $0.value.count >= 2 }.map { key, ids in
                (label: forms[key]?.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key ?? key, ids: ids)
            }
            return plain(sets, rest: "Single contributions")
        case .images:
            // By how many pictures each paper shows — the visual papers
            // ahead, the text-only ones a field behind.
            var many = Set<String>(), several = Set<String>(), one = Set<String>()
            for item in targets {
                switch imagePaths(forDocID: item.id).count {
                case 0: break
                case 1: one.insert(item.id)
                case 2...4: several.insert(item.id)
                default: many.insert(item.id)
                }
            }
            return plain([("Many pictures", many), ("Several pictures", several), ("One picture", one)],
                         rest: "Text only")
        case .timeline, .constellation, .weight, .landscape, .citations, .territory, .faults, .exhibition,
             .chandelier:
            return []
        }
    }

    /// Greedy cover: the set reaching the most papers not yet placed
    /// becomes a group, then the next, up to twelve; a set left reaching
    /// fewer than three new papers stops it. What no group took gathers
    /// under `rest`. Each paper stands in one group only.
    static func coveringGroups(_ sets: [(label: String, ids: Set<String>)], among all: Set<String>,
                               rest: String, maxGroups: Int = 12) -> [(label: String, ids: [String])] {
        var left = all
        var groups: [(label: String, ids: [String])] = []
        var candidates = sets.filter { !$0.ids.isEmpty }
        while groups.count < maxGroups, !left.isEmpty {
            guard let best = candidates.max(by: { a, b in
                let x = a.ids.intersection(left).count, y = b.ids.intersection(left).count
                return x != y ? x < y : a.label > b.label
            }) else { break }
            let taken = best.ids.intersection(left)
            // A group of two reads as a coincidence, not a gathering.
            guard taken.count >= 3 else { break }
            groups.append((best.label, taken.sorted()))
            left.subtract(taken)
            candidates.removeAll { $0.label == best.label }
        }
        if !left.isEmpty { groups.append((rest, left.sorted())) }
        return groups
    }

    /// Meaning without a corpus record: spherical k-means over the series
    /// index's vectors (or Apple's sentence embedding), each group named
    /// by its most typical paper's first keyword where the card has one.
    private func localMeaningGroups(_ targets: [EPUBMapItem])
        -> [(label: String, members: [(item: EPUBMapItem, fit: Float)])] {
        let vectors = clusterVectors(for: targets)
        let usable = targets.filter { vectors[$0.id] != nil }
        guard usable.count > 2 else { return [] }
        let k = min(10, max(2, Int((Double(usable.count) / 2).squareRoot().rounded())))
        let clusters = CorpusRelations.sphericalKMeans(usable.map { vectors[$0.id]! }, k: k)
        return clusters.enumerated().compactMap { index, cluster in
            guard !cluster.members.isEmpty else { return nil }
            let members = cluster.members.map { (item: usable[$0.index], fit: $0.fit) }.sorted { $0.fit > $1.fit }
            let keywords = model.seriesIndex?.entry(members[0].item.id)?.keywords ?? []
            return (keywords.first ?? "Group \(index + 1)", members)
        }
    }

    /// The groups placed: the largest straight ahead, the rest alternating
    /// outward along an arc 2 m from where the reader stood when the room
    /// opened (wider if they need it), 40 cm of air between groups. Each
    /// group a small wall of its own, its most typical papers a little
    /// nearer, under its label card.
    private func placeGroups(_ groups: [(label: String, members: [(item: EPUBMapItem, fit: Float)])],
                             shape: RoomShape) {
        var clusters = groups.filter { !$0.members.isEmpty }.map { group in
            let members = group.members.sorted { $0.fit > $1.fit }
            let columns = max(1, Int(ceil(Double(members.count).squareRoot() * 1.3)))
            return (label: group.label, members: members,
                    width: Float(min(columns, members.count)) * Self.columnPitch, columns: columns)
        }
        // Largest first — but a catch-all group always stands last.
        let rests: Set<String> = ["Elsewhere", "Other themes", "No shared concept", "Names no one", "Single contributions",
                                  "Text only", "No colour"]
        clusters.sort { $0.members.count > $1.members.count }
        // What no group took stands apart: a broad, low field behind the
        // arc, so the groups read in front of it rather than beside a
        // wall of three hundred (FoT: 302 single contributions, 283
        // pieces naming no one).
        let rest = clusters.first { rests.contains($0.label) }
        clusters.removeAll { rests.contains($0.label) }
        let air: Float = 0.4
        let total = clusters.reduce(0) { $0 + $1.width + air }
        let radius = max(2.0, total / 2.6)
        var slots = Array(repeating: Float(0), count: clusters.count)
        var right: Float = clusters.first.map { $0.width / 2 + air / 2 } ?? 0
        var left = -right
        for index in clusters.indices.dropFirst() {
            let span = clusters[index].width + air
            if index % 2 == 1 {
                slots[index] = right + span / 2
                right += span
            } else {
                slots[index] = left - span / 2
                left -= span
            }
        }
        let origin = spaceShift + documentsShift
        var placedNow: [String: SIMD3<Float>] = [:]
        var labels: [ShapeLabel] = []
        for (index, cluster) in clusters.enumerated() {
            let angle = slots[index] / radius
            let centre = SIMD3<Float>(sin(angle) * radius, 1.45, -cos(angle) * radius) + origin
            let count = cluster.members.count
            let rows = (count + cluster.columns - 1) / cluster.columns
            let meanFit = cluster.members.map(\.fit).reduce(0, +) / Float(max(count, 1))
            let tangent = SIMD3<Float>(cos(angle), 0, sin(angle))
            let toward = SIMD3<Float>(-sin(angle), 0, cos(angle))
            for (place, member) in cluster.members.enumerated() {
                let column = place % cluster.columns
                let row = place / cluster.columns
                let inRow = min(cluster.columns, count - row * cluster.columns)
                let x = (Float(column) - Float(inRow - 1) / 2) * Self.columnPitch
                let y = (Float(rows - 1) / 2 - Float(row)) * Self.rowPitch
                let forward = min(max((member.fit - meanFit) * 0.6, -0.1), 0.1)
                placedNow[member.item.id] = centre + tangent * x + SIMD3<Float>(0, y, 0) + toward * forward
            }
            // The label above the group's top row, a breath nearer.
            let top = centre + SIMD3<Float>(0, Float(rows - 1) / 2 * Self.rowPitch + 0.13, 0) + toward * 0.03
            labels.append(ShapeLabel(id: Self.shapeLabelPrefix + "\(shape.rawValue).\(index)",
                                     title: cluster.label, members: cluster.members.map(\.item.id),
                                     x: top.x - spaceShift.x, y: top.y - spaceShift.y, z: top.z - spaceShift.z))
        }
        if let rest {
            let count = rest.members.count
            let columns = max(1, Int(ceil(Double(count).squareRoot() * 2.2)))
            let rows = (count + columns - 1) / columns
            let centre = SIMD3<Float>(0, 1.15, -(radius + 1.4)) + origin
            for (place, member) in rest.members.enumerated() {
                let column = place % columns
                let row = place / columns
                let inRow = min(columns, count - row * columns)
                placedNow[member.item.id] = centre + SIMD3<Float>(
                    (Float(column) - Float(inRow - 1) / 2) * Self.columnPitch,
                    (Float(rows - 1) / 2 - Float(row)) * Self.rowPitch * 0.8, 0)
            }
            let top = centre + SIMD3<Float>(0, Float(rows - 1) / 2 * Self.rowPitch * 0.8 + 0.13, 0.03)
            labels.append(ShapeLabel(id: Self.shapeLabelPrefix + "\(shape.rawValue).rest",
                                     title: rest.label, members: rest.members.map(\.item.id),
                                     x: top.x - spaceShift.x, y: top.y - spaceShift.y, z: top.z - spaceShift.z))
        }
        storeShape(shape, labels: labels)
        applyWatchPositions3D(placedNow)
    }

    /// Constellation: each paper where its meaning puts it — the three
    /// main axes of difference across the room's width, height and depth
    /// (2.2 m either side, 0.5 m up and down, 1.2 m nearer or further
    /// around 2 m ahead), so the near-alike stand near. From the corpus
    /// record's map where there is one, else from the series index's
    /// vectors. The meaning groups' labels stand at their members' middle.
    private func runConstellationShape() {
        let targets = shapeTargets()
        guard targets.count > 2 else { return }
        let record = model.roomCorpus(for: targets.map(\.id))
        var coordinates: [String: [Float]] = [:]
        if let map = record?.corpus.meaning?.coordinates {
            for (piece, place) in map { if let id = record?.docOfPiece[piece] { coordinates[id] = place } }
        }
        if coordinates.count < 3 {
            let vectors = clusterVectors(for: targets)
            let ids = vectors.keys.sorted()
            let places = CorpusRelations.principalCoordinates(ids.map { vectors[$0]!.map(Float.init) }, dimensions: 3)
            coordinates = Dictionary(uniqueKeysWithValues: zip(ids, places))
        }
        let origin = spaceShift + documentsShift
        var placedNow: [String: SIMD3<Float>] = [:]
        for item in targets {
            guard let c = coordinates[item.id], c.count >= 3 else { continue }
            placedNow[item.id] = SIMD3<Float>(c[0] * 2.2, 1.45 + c[1] * 0.5, -2.0 + c[2] * 1.2) + origin
        }
        var labels: [ShapeLabel] = []
        for (index, group) in (record?.corpus.meaning?.groups ?? []).enumerated() {
            let members = group.pieces.compactMap { record?.docOfPiece[$0] }.filter { placedNow[$0] != nil }
            guard !members.isEmpty else { continue }
            let middle = members.reduce(SIMD3<Float>(0, 0, 0)) { $0 + placedNow[$1]! } / Float(members.count)
            let at = middle + SIMD3<Float>(0, 0.18, 0.05)
            labels.append(ShapeLabel(id: Self.shapeLabelPrefix + "constellation.\(index)", title: group.label,
                                     members: members, x: at.x - spaceShift.x, y: at.y - spaceShift.y, z: at.z - spaceShift.z))
        }
        storeShape(.constellation, labels: labels)
        applyWatchPositions3D(placedNow)
    }

    /// Compact (2 Nov 2026): every node standing in the room — papers,
    /// labels, markers — drawn a third of the way in toward the room's
    /// middle, whatever Shape it stands in; then eased apart (in card
    /// widths, heights and a hand's depth) so none overlaps. Again and the
    /// room draws in again. A card resting on a real surface stays there.
    /// Undo View takes it back.
    /// Widen and Widen Depth (9 Nov 2026), beside Close In. Widen spreads
    /// the nodes a quarter further apart across the room and up and down,
    /// about their middle, and deepens time as Widen Depth does. Widen Depth
    /// deepens time alone: the years' (or volumes') planes stand a quarter
    /// further apart behind the nearest, the papers keeping their order, and
    /// the citations' corridor deepens a step. While an arrangement has the
    /// room free of time, the papers' own depths are spread instead.
    /// Close In Depth (9 Nov 2026) is Widen Depth run the other way: the
    /// planes a fifth nearer one another, the corridor a step shallower.
    private func runWiden(depthOnly: Bool, closer: Bool = false) {
        let nodes = items.filter {
            !$0.isGhost && !$0.isAside && $0.position != nil && liftedCards[$0.id]?.stuck == nil
                && labelStuck[$0.id] == nil && !$0.id.hasPrefix("float:")
                && $0.kind != .cited && $0.kind != .citedDeep
        }
        // Gentle steps (9 Nov 2026, Frode: each was too much): an eighth
        // further apart, or a tenth nearer, a press.
        // Close In Depth a quarter nearer a press (11 Nov 2026, Frode: a
        // tenth of the FoT '26 hallway's 30 cm gaps could not be seen).
        let spread: Float = closer ? (depthOnly ? Self.closeInDepthStep : Self.closeInStep) : Self.widenStep
        // Read once: Widen's own move frees the room from time.
        let wasTimeFree = isTimeFree
        if !depthOnly || wasTimeFree, nodes.count > 1 {
            let positions = nodes.map { $0.position! }
            let centre = positions.reduce(SIMD3<Float>(repeating: 0), +) / Float(positions.count)
            // Depth spreads back from the nearest plane, so the room does not
            // come toward the reader.
            let front = positions.map(\.z).max() ?? centre.z
            var at: [String: SIMD3<Float>] = [:]
            for (node, p) in zip(nodes, positions) {
                var wide = p
                if !depthOnly {
                    wide.x = centre.x + (p.x - centre.x) * spread
                    wide.y = centre.y + (p.y - centre.y) * spread
                }
                wide.z = front + (p.z - front) * spread
                at[node.id] = wide
            }
            NodeGlide.open()
            applyWatchPositions3D(at, heights: 0.15...2.6)
        }
        // Time itself, while the room keeps to it: the planes stand further
        // apart, or nearer.
        if depthOnly, !wasTimeFree {
            depthStretch = min(max(depthStretch * Double(spread), Self.minDepthStretch), Self.maxDepthStretch)
        }
        NodeGlide.open()
        nudgeCitedDepth(by: spread)
    }

    /// One press of Widen (or Widen Depth), and of Close In (or Close In
    /// Depth): an eighth further apart, a tenth nearer.
    static let widenStep: Float = 1.12
    static let closeInStep: Float = 0.9
    static let closeInDepthStep: Float = 0.75

    /// The citations' corridor deepened or shallowed by a Widen or Close In
    /// press's own small factor — the two-hand pinch keeps its big step.
    /// Pressed shallower than the corridor goes, the citations lie flat on
    /// the wall; deeper from flat, they stand in time again.
    private func nudgeCitedDepth(by factor: Float) {
        if citedSpace.zMapping == .flat {
            guard factor > 1 else { return }
            citedSpace.zMapping = .date
            citedSpaceFlat = false
        } else if factor < 1, citedSpace.depth <= CitedSpace.depthRange.lowerBound + 0.001 {
            citedSpace.zMapping = .flat
            citedSpaceFlat = true
        } else {
            citedSpace.depth = min(max(citedSpace.depth * factor, CitedSpace.depthRange.lowerBound),
                                   CitedSpace.depthRange.upperBound)
            citedDepthSetting = Double(citedSpace.depth)
        }
        reload()
    }

    /// How far Widen Depth may stretch time's planes apart, and Close In
    /// Depth draw them together — never all into one plane.
    private static let maxDepthStretch = 4.0
    private static let minDepthStretch = 0.2

    /// A plane's depth with Widen Depth's stretch: the nearest plane (-1.2)
    /// stays where it is, every deeper one stands further back.
    private func stretchedDepth(_ depth: Float) -> Float {
        // The FoT '26 hallways' nearest plane is 1 m away, and stays there.
        let nearest: Float = model.openSeriesID != nil && model.hallwayStyle != .standard ? -1.0 : -1.2
        return nearest + (depth - nearest) * Float(depthStretch)
    }

    /// Close In (9 Nov 2026): the nodes drawn nearer one another — a fifth
    /// of the way to their middle each time, across the room and up and
    /// down, each keeping its own depth (its year's plane) — but never
    /// closer than a centimetre between two cards' edges, so nothing
    /// overlaps. The room itself stays where it stands.
    private func runCloseIn() {
        let nodes = items.filter {
            !$0.isGhost && !$0.isAside && $0.position != nil && liftedCards[$0.id]?.stuck == nil
                && labelStuck[$0.id] == nil && !$0.id.hasPrefix("float:")
        }
        guard nodes.count > 1 else { return }
        let positions = nodes.map { $0.position! }
        let centre = positions.reduce(SIMD3<Float>(repeating: 0), +) / Float(positions.count)
        let ids = nodes.map(\.id)
        var at = Dictionary(uniqueKeysWithValues: zip(ids, positions.map { p -> SIMD3<Float> in
            var near = centre + (p - centre) * Self.closeInStep
            near.z = p.z
            return near
        }))
        let size = Dictionary(uniqueKeysWithValues: ids.map { id in
            (id, cardSizes.shown[id] ?? SIMD2<Float>(0.14, 0.06))
        })
        // Cards that would now overlap are eased apart along whichever way
        // frees them soonest — sideways or up and down.
        for _ in 0..<40 {
            var moved = false
            for i in ids.indices {
                for j in (i + 1)..<ids.count {
                    let a = ids[i], b = ids[j]
                    let d = at[b]! - at[a]!
                    guard abs(d.z) < 0.05 else { continue }
                    let need = (size[a]! + size[b]!) / 2 + SIMD2<Float>(repeating: 0.01)
                    let over = need - SIMD2<Float>(abs(d.x), abs(d.y))
                    guard over.x > 0, over.y > 0 else { continue }
                    var shove = SIMD3<Float>.zero
                    if over.x < over.y {
                        shove.x = (d.x >= 0 ? 1 : -1) * over.x / 2
                    } else {
                        shove.y = (d.y >= 0 ? 1 : -1) * over.y / 2
                    }
                    at[a]! -= shove
                    at[b]! += shove
                    moved = true
                }
            }
            if !moved { break }
        }
        NodeGlide.open()
        applyWatchPositions3D(at, heights: 0.15...2.6)
    }

    private func runCompact() {
        let nodes = items.filter {
            !$0.isGhost && !$0.isAside && $0.position != nil && liftedCards[$0.id]?.stuck == nil
                && labelStuck[$0.id] == nil && !$0.id.hasPrefix("float:")
        }
        guard nodes.count > 1 else { return }
        let positions = nodes.map { $0.position! }
        let centre = positions.reduce(SIMD3<Float>(repeating: 0), +) / Float(positions.count)
        let ids = nodes.map(\.id)
        var at = Dictionary(uniqueKeysWithValues: zip(ids, positions.map { centre + ($0 - centre) * 0.66 }))
        let home = at
        let cell = SIMD3<Float>(Self.columnPitch, Self.rowPitch, 0.12)
        for _ in 0..<60 {
            var push = [String: SIMD3<Float>]()
            for i in ids.indices {
                for j in (i + 1)..<ids.count {
                    let d = (at[ids[i]]! - at[ids[j]]!) / cell
                    let gap = simd_length(d)
                    guard gap < 1 else { continue }
                    let dir = gap > 1e-4 ? d / gap : SIMD3<Float>(1, 0, 0)
                    let shove = dir * (1 - gap) / 2 * cell
                    push[ids[i], default: .zero] += shove
                    push[ids[j], default: .zero] -= shove
                }
            }
            guard !push.isEmpty else { break }
            for id in ids { at[id] = at[id]! + push[id, default: .zero] + (home[id]! - at[id]!) * 0.03 }
        }
        applyWatchPositions3D(at, heights: 0.15...2.6)
    }

    /// Weight (2 Nov 2026): the papers by their length — the shortest at
    /// the top, the longest at the foot — read off a wall curved round the
    /// reader, a row at a time from the lightest. Each row names its
    /// papers' middle length at its left. Length is the reading's own word
    /// count; a paper whose text is not to hand stands in the top row's
    /// end, unweighed.
    private func runWeightShape() {
        let targets = shapeTargets()
        guard targets.count > 2 else { return }
        var words: [String: Int] = [:]
        for item in targets {
            guard let body = model.document(item.id)?.body, !body.isEmpty else { continue }
            words[item.id] = body.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
        }
        let weighed = targets.filter { words[$0.id] != nil }
            .sorted { (words[$0.id]!, $0.title) < (words[$1.id]!, $1.title) }
        let unweighed = targets.filter { words[$0.id] == nil }.sorted { $0.title < $1.title }
        let ordered = unweighed + weighed
        // Between knee and a hand above the head: as many rows as fit,
        // as many columns as the papers then need.
        let bottom: Float = 0.5, top: Float = 2.3
        let rowsMax = Int((top - bottom) / Self.rowPitch) + 1
        let columns = max(4, Int((Double(ordered.count) / Double(rowsMax)).rounded(.up)))
        let rows = (ordered.count + columns - 1) / columns
        let firstY = min(top, bottom + Float(rows - 1) * Self.rowPitch + 0.1)
        let width = Float(columns) * Self.columnPitch
        let radius = max(2.0, width / 2.6)
        let origin = spaceShift + documentsShift
        func place(column: Float, row: Int) -> SIMD3<Float> {
            let angle = (column - Float(columns - 1) / 2) * Self.columnPitch / radius
            return SIMD3<Float>(sin(angle) * radius, firstY - Float(row) * Self.rowPitch, -cos(angle) * radius) + origin
        }
        var placedNow: [String: SIMD3<Float>] = [:]
        var labels: [ShapeLabel] = []
        for row in 0..<rows {
            let members = ordered[(row * columns)..<min(ordered.count, (row + 1) * columns)]
            for (column, item) in members.enumerated() { placedNow[item.id] = place(column: Float(column), row: row) }
            let counts = members.compactMap { words[$0.id] }.sorted()
            let title = counts.isEmpty ? "Not weighed"
                : "\(Self.roundedWords(counts[counts.count / 2])) words"
            let at = place(column: -1.1, row: row)
            labels.append(ShapeLabel(id: Self.shapeLabelPrefix + "weight.\(row)", title: title,
                                     members: members.map(\.id),
                                     x: at.x - spaceShift.x, y: at.y - spaceShift.y, z: at.z - spaceShift.z))
        }
        storeShape(.weight, labels: labels)
        applyWatchPositions3D(placedNow, heights: 0.45...2.4)
    }

    /// Landscape (2 Nov 2026): every colour a mountain top, 1.5 m up, on a
    /// ring in a 5 m square of floor before the reader; each paper stands
    /// between the tops of its colours — at its one colour's foot, or where
    /// its several colours pull it — higher the nearer its own peak, lower
    /// in the valleys between. The papers are pushed apart until none
    /// overlaps (a card's width and a breath). Each top is a label: moved,
    /// it carries the papers whose first colour it is.
    private func runLandscapeShape() {
        let targets = shapeTargets()
        guard targets.count > 2 else { return }
        let tags = model.tags.tags.filter(\.isOn)
        guard !tags.isEmpty else { return }
        let origin = spaceShift + documentsShift
        let centre = SIMD2<Float>(0, -2.6)
        let half: Float = 2.5
        // The tops on a ring, the first straight ahead and on clockwise.
        var peak: [String: SIMD2<Float>] = [:]
        for (index, tag) in tags.enumerated() {
            let angle = Float(index) / Float(tags.count) * 2 * .pi
            peak[tag.color] = centre + SIMD2<Float>(sin(angle), -cos(angle)) * 1.7
        }
        // Where each paper's colours pull it, and a stable small scatter
        // so papers of one colour do not start on one spot.
        func scatter(_ id: String) -> SIMD2<Float> {
            var hash: UInt64 = 1469598103934665603
            for byte in id.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
            let angle = Float(hash % 6283) / 1000
            let reach = 0.25 + Float((hash >> 16) % 300) / 1000
            return SIMD2<Float>(cos(angle), sin(angle)) * reach
        }
        var home: [String: SIMD2<Float>] = [:]
        for item in targets {
            let spots = item.tagColors.compactMap { peak[$0] }
            let pull = spots.isEmpty ? centre : spots.reduce(SIMD2<Float>(0, 0), +) / Float(spots.count)
            home[item.id] = pull
        }
        var at = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, home[$0.id]! + scatter($0.id)) })
        // Relax: apart from one another and from the tops, drawn gently home,
        // held inside the square.
        let ids = targets.map(\.id)
        let apart: Float = 0.3, clearOfTop: Float = 0.3
        let tops = Array(peak.values)
        for _ in 0..<80 {
            var push = [String: SIMD2<Float>]()
            for i in ids.indices {
                for j in (i + 1)..<ids.count {
                    let d = at[ids[i]]! - at[ids[j]]!
                    let gap = simd_length(d)
                    guard gap < apart else { continue }
                    let dir = gap > 1e-4 ? d / gap : SIMD2<Float>(1, 0)
                    let shove = dir * (apart - gap) / 2
                    push[ids[i], default: .zero] += shove
                    push[ids[j], default: .zero] -= shove
                }
            }
            for id in ids {
                var p = at[id]! + push[id, default: .zero] + (home[id]! - at[id]!) * 0.02
                for top in tops {
                    let d = p - top
                    let gap = simd_length(d)
                    if gap < clearOfTop { p = top + (gap > 1e-4 ? d / gap : SIMD2<Float>(0, 1)) * clearOfTop }
                }
                p.x = min(max(p.x, centre.x - half), centre.x + half)
                p.y = min(max(p.y, centre.y - half), centre.y + half)
                at[id] = p
            }
        }
        var placedNow: [String: SIMD3<Float>] = [:]
        for item in targets {
            let p = at[item.id]!
            let own = item.tagColors.compactMap { peak[$0] }
            let nearest = own.map { simd_length($0 - p) }.min() ?? 2
            // On the slope: up to 1.3 m at a top's foot, 0.5 m in a valley.
            let y = 0.5 + 0.8 * exp(-nearest / 0.8)
            placedNow[item.id] = SIMD3<Float>(p.x, y, p.y) + origin
        }
        var labels: [ShapeLabel] = []
        for (index, tag) in tags.enumerated() {
            guard let top = peak[tag.color] else { continue }
            let members = targets.filter { $0.tagColors.first == tag.color }.map(\.id)
            let spot = SIMD3<Float>(top.x, 1.5, top.y) + origin
            labels.append(ShapeLabel(id: Self.shapeLabelPrefix + "landscape.\(index)", title: tag.name,
                                     members: members,
                                     x: spot.x - spaceShift.x, y: spot.y - spaceShift.y, z: spot.z - spaceShift.z))
        }
        storeShape(.landscape, labels: labels)
        applyWatchPositions3D(placedNow, heights: 0.4...1.6)
    }

    /// Colour Cluster (2 Nov 2026, Frode): in three dimensions — a solid
    /// standing before the reader with a face per colour (for the eight
    /// categories, the octahedron: its faces look out toward the corners
    /// of a cube; any other count, faces spread evenly over a sphere).
    /// Each colour's name stands at the middle of its face, in its colour.
    /// A paper is drawn to the faces of its colours: of one colour it
    /// stands near that face, of two on the line between them, of more
    /// deeper toward the middle — then the papers are eased apart, in card
    /// widths, heights and depth, until none overlaps. The uncoloured stand
    /// in a block to the right.
    private func runColourPolygonShape() {
        let targets = shapeTargets()
        guard targets.count > 2 else { return }
        let tags = model.tags.tags.filter(\.isOn)
        guard tags.count >= 2 else { return }
        let centre = SIMD3<Float>(0, 1.45, -2.7)
        // The solid's reach: wide, as tall as the room allows, deep.
        let radii = SIMD3<Float>(2.0, 0.95, 1.5)
        // Each face's outward direction.
        var directions: [SIMD3<Float>] = []
        if tags.count == 8 {
            for x in [-1, 1] as [Float] { for y in [1, -1] as [Float] { for z in [1, -1] as [Float] {
                directions.append(simd_normalize(SIMD3<Float>(x, y, z)))
            } } }
        } else {
            // A Fibonacci sphere: evenly spread for any count.
            let golden = Float.pi * (3 - Float(5).squareRoot())
            for i in 0..<tags.count {
                let y = 1 - 2 * (Float(i) + 0.5) / Float(tags.count)
                let r = (1 - y * y).squareRoot()
                let theta = golden * Float(i)
                directions.append(SIMD3<Float>(cos(theta) * r, y, sin(theta) * r))
            }
        }
        var face: [String: SIMD3<Float>] = [:]
        for (index, tag) in tags.enumerated() {
            face[tag.color] = centre + directions[index] * radii
        }
        var home: [String: SIMD3<Float>] = [:]
        var uncoloured: [EPUBMapItem] = []
        for item in targets {
            let spots = Array(Set(item.tagColors)).compactMap { face[$0] }
            if spots.isEmpty { uncoloured.append(item); continue }
            let mean = spots.reduce(SIMD3<Float>(repeating: 0), +) / Float(spots.count)
            // One colour: a little inside its face; several: their mean,
            // so equally drawn to each.
            home[item.id] = spots.count == 1 ? mean + (centre - mean) * 0.2 : mean
        }
        let cell = SIMD3<Float>(Self.columnPitch, Self.rowPitch, 0.16)
        let ids = Array(home.keys).sorted()
        var at = Dictionary(uniqueKeysWithValues: ids.map { id in
            let jitter = Self.landscapeScatter(id)
            return (id, home[id]! + SIMD3<Float>(jitter.x * 0.15, jitter.y * 0.1, (jitter.x - jitter.y) * 0.1))
        })
        for _ in 0..<120 {
            var push = [String: SIMD3<Float>]()
            for i in ids.indices {
                for j in (i + 1)..<ids.count {
                    let d = (at[ids[i]]! - at[ids[j]]!) / cell
                    let gap = simd_length(d)
                    guard gap < 1 else { continue }
                    let dir = gap > 1e-4 ? d / gap : SIMD3<Float>(1, 0, 0)
                    let shove = dir * (1 - gap) / 2 * cell
                    push[ids[i], default: .zero] += shove
                    push[ids[j], default: .zero] -= shove
                }
            }
            for id in ids {
                var p = at[id]! + push[id, default: .zero] + (home[id]! - at[id]!) * 0.03
                p = simd_clamp(p, centre - radii, centre + radii)
                at[id] = p
            }
        }
        let origin = spaceShift + documentsShift
        var placedNow: [String: SIMD3<Float>] = [:]
        for id in ids { placedNow[id] = at[id]! + origin }
        let perColumn = max(1, Int((2.3 - 0.6) / Self.rowPitch) + 1)
        for (index, item) in uncoloured.sorted(by: { $0.title < $1.title }).enumerated() {
            let column = index / perColumn, row = index % perColumn
            placedNow[item.id] = SIMD3<Float>(centre.x + radii.x + 0.55 + Float(column) * Self.columnPitch,
                                              2.3 - Float(row) * Self.rowPitch, centre.z) + origin
        }
        var labels: [ShapeLabel] = []
        for (index, tag) in tags.enumerated() {
            guard let spot = face[tag.color] else { continue }
            // Just outside its face.
            let out = spot + directions[index] * 0.2
            let at = out + origin
            let members = targets.filter { $0.tagColors.contains(tag.color) }.map(\.id)
            labels.append(ShapeLabel(id: Self.shapeLabelPrefix + "colours.\(index)", title: tag.name,
                                     members: members, x: at.x - spaceShift.x, y: at.y - spaceShift.y,
                                     z: at.z - spaceShift.z))
        }
        storeShape(.colours, labels: labels)
        applyWatchPositions3D(placedNow, heights: 0.15...2.7)
    }

    // MARK: - More landscapes (2 Nov 2026)

    /// A stable scatter for a paper, from its id: an angle and a reach of
    /// 25–55 cm, so papers sharing a home do not start on one spot.
    private static func landscapeScatter(_ id: String) -> SIMD2<Float> {
        var hash: UInt64 = 1469598103934665603
        for byte in id.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        let angle = Float(hash % 6283) / 1000
        let reach = 0.25 + Float((hash >> 16) % 300) / 1000
        return SIMD2<Float>(cos(angle), sin(angle)) * reach
    }

    /// The landscapes' shared relaxation on the floor: each paper starts at
    /// home (plus its scatter), is pushed `apart` from every other and
    /// `clear` of each fixed point, drawn gently home, and held inside the
    /// square of half-side `half` round `centre`. Extra pairwise forces —
    /// a dispute's push, an agreement's pull — ride `springs`.
    private static func relaxLandscape(ids: [String], home: [String: SIMD2<Float>],
                                       fixed: [SIMD2<Float>] = [], centre: SIMD2<Float>, half: Float,
                                       apart: Float = 0.3, clear: Float = 0.3,
                                       springs: [(a: String, b: String, length: Float, strength: Float)] = [],
                                       rounds: Int = 80) -> [String: SIMD2<Float>] {
        var at = Dictionary(uniqueKeysWithValues: ids.map { ($0, home[$0, default: centre] + landscapeScatter($0)) })
        for _ in 0..<rounds {
            var push = [String: SIMD2<Float>]()
            for i in ids.indices {
                for j in (i + 1)..<ids.count {
                    let d = at[ids[i]]! - at[ids[j]]!
                    let gap = simd_length(d)
                    guard gap < apart else { continue }
                    let dir = gap > 1e-4 ? d / gap : SIMD2<Float>(1, 0)
                    push[ids[i], default: .zero] += dir * (apart - gap) / 2
                    push[ids[j], default: .zero] -= dir * (apart - gap) / 2
                }
            }
            for spring in springs {
                guard let a = at[spring.a], let b = at[spring.b] else { continue }
                let d = b - a
                let gap = max(simd_length(d), 1e-4)
                // A long spring (a metre or more) only pushes apart.
                if spring.length >= 1, gap > spring.length { continue }
                let move = d / gap * (gap - spring.length) * spring.strength / 2
                push[spring.a, default: .zero] += move
                push[spring.b, default: .zero] -= move
            }
            for id in ids {
                var p = at[id]! + push[id, default: .zero] + (home[id, default: centre] - at[id]!) * 0.02
                for point in fixed {
                    let d = p - point
                    let gap = simd_length(d)
                    if gap < clear { p = point + (gap > 1e-4 ? d / gap : SIMD2<Float>(0, 1)) * clear }
                }
                p.x = min(max(p.x, centre.x - half), centre.x + half)
                p.y = min(max(p.y, centre.y - half), centre.y + half)
                at[id] = p
            }
        }
        return at
    }

    /// Where each colour lies round a landscape's centre — the colour key's
    /// order, clockwise from straight ahead — as a unit direction.
    private func colourBearings() -> [String: SIMD2<Float>] {
        let tags = model.tags.tags.filter(\.isOn)
        var bearing: [String: SIMD2<Float>] = [:]
        for (index, tag) in tags.enumerated() {
            let angle = Float(index) / Float(max(tags.count, 1)) * 2 * .pi
            bearing[tag.color] = SIMD2<Float>(sin(angle), -cos(angle))
        }
        return bearing
    }

    /// A label standing in a landscape, at a floor point and a height.
    private func landscapeLabel(_ shape: RoomShape, _ index: Int, title: String, members: [String],
                                at point: SIMD2<Float>, height: Float) -> ShapeLabel {
        let spot = SIMD3<Float>(point.x, height, point.y) + spaceShift + documentsShift
        return ShapeLabel(id: Self.shapeLabelPrefix + "\(shape.rawValue).\(index)", title: title,
                          members: members, x: spot.x - spaceShift.x, y: spot.y - spaceShift.y,
                          z: spot.z - spaceShift.z)
    }

    /// Citation Mountains: how much a paper is cited is how high it
    /// stands. Within the corpus a citation counts three times what the
    /// wider world's count adds (log₂). The most cited — up to eight —
    /// are the summits, the first at the centre, the rest on a ring; each
    /// paper stands on the slopes of the summits it cites, and one citing
    /// none of them out on its colour's bearing at the rim.
    private func runCitationMountainsShape() {
        let targets = shapeTargets()
        guard targets.count > 2 else { return }
        let ids = targets.map(\.id)
        guard let record = model.roomCorpus(for: ids) else { return }
        let corpus = record.corpus
        // Each cited work that is one of the room's own papers, by work key.
        var paperOfWork: [String: String] = [:]
        var worldCount: [String: Int] = [:]
        for (key, work) in corpus.works {
            guard let inCorpus = work.inCorpus, inCorpus.hasPrefix("piece:"),
                  let doc = record.docOfPiece[String(inCorpus.dropFirst("piece:".count))] else { continue }
            paperOfWork[key] = doc
            if let world = work.citedByWorld { worldCount[doc] = max(worldCount[doc] ?? 0, world) }
        }
        var cites: [String: Set<String>] = [:]
        var citedBy: [String: Int] = [:]
        for citation in corpus.citations {
            guard let from = record.docOfPiece[citation.from], let to = paperOfWork[citation.to], from != to,
                  cites[from, default: []].insert(to).inserted else { continue }
            citedBy[to, default: 0] += 1
        }
        let score = Dictionary(uniqueKeysWithValues: ids.map { id in
            (id, Float(citedBy[id] ?? 0) * 3 + log2(1 + Float(worldCount[id] ?? 0)))
        })
        let top = score.values.max() ?? 0
        guard top > 0 else { return }
        let summits = ids.filter { score[$0]! > 0 }.sorted { score[$0]! > score[$1]! }.prefix(8).map { $0 }
        let centre = SIMD2<Float>(0, -2.6)
        var summitAt: [String: SIMD2<Float>] = [:]
        for (index, id) in summits.enumerated() {
            if index == 0 { summitAt[id] = centre; continue }
            let angle = Float(index - 1) / Float(max(summits.count - 1, 1)) * 2 * .pi
            summitAt[id] = centre + SIMD2<Float>(sin(angle), -cos(angle)) * 1.6
        }
        let bearing = colourBearings()
        var home: [String: SIMD2<Float>] = [:]
        for item in targets where summitAt[item.id] == nil {
            let climbed = (cites[item.id] ?? []).compactMap { summitAt[$0] }
            if !climbed.isEmpty {
                home[item.id] = climbed.reduce(SIMD2<Float>(0, 0), +) / Float(climbed.count)
            } else {
                home[item.id] = centre + (item.tagColors.first.flatMap { bearing[$0] } ?? SIMD2<Float>(0, 1)) * 2.2
            }
        }
        let others = ids.filter { summitAt[$0] == nil }
        let at = Self.relaxLandscape(ids: others, home: home, fixed: Array(summitAt.values),
                                     centre: centre, half: 2.5)
        let origin = spaceShift + documentsShift
        var placedNow: [String: SIMD3<Float>] = [:]
        for id in ids {
            guard let p = summitAt[id] ?? at[id] else { continue }
            let y = 0.45 + 1.05 * (score[id]! / top).squareRoot()
            placedNow[id] = SIMD3<Float>(p.x, y, p.y) + origin
        }
        let labels = summits.enumerated().map { index, id in
            let count = citedBy[id] ?? 0
            let world = worldCount[id] ?? 0
            let title = count > 0 ? "Cited \(count)× here" + (world > 0 ? " · \(world) worldwide" : "")
                                  : "\(world) citations worldwide"
            let climbers = [id] + ids.filter { cites[$0]?.contains(id) == true }
            let y = 0.45 + 1.05 * (score[id]! / top).squareRoot() + 0.16
            return landscapeLabel(.citations, index, title: title, members: climbers, at: summitAt[id]!, height: y)
        }
        storeShape(.citations, labels: labels)
        applyWatchPositions3D(placedNow, heights: 0.4...1.7)
    }

    /// Your Territory: what you have done with a paper — its highlights,
    /// notes and tags, lifted passages, a pin, a place in To Read — is how
    /// high and how central it stands. The papers you have worked stand
    /// near the middle, the most worked highest; the rest lie low round
    /// the rim, each on its colour's bearing — nearer in where its colour
    /// is already well read, so the closest unexplored ground is plain.
    private func runTerritoryShape() {
        let targets = shapeTargets()
        guard targets.count > 2 else { return }
        var worked: [String: Float] = [:]
        for item in targets {
            var score = Float(AnnotationStore.load(for: item.id, in: VisionModel.annotationsRoot).count)
            score += Float(model.floatingTexts.filter { $0.docID == item.id }.count) * 2
            if model.pinnedIDs.contains(item.id) { score += 3 }
            if model.isToRead(item.id) { score += 1 }
            if score > 0 { worked[item.id] = score }
        }
        let most = worked.values.max() ?? 1
        let bearing = colourBearings()
        // How well read each colour is: the share of its papers you worked.
        var colourWorked: [String: Float] = [:]
        var colourAll: [String: Float] = [:]
        for item in targets {
            for hex in item.tagColors {
                colourAll[hex, default: 0] += 1
                if worked[item.id] != nil { colourWorked[hex, default: 0] += 1 }
            }
        }
        let centre = SIMD2<Float>(0, -2.6)
        var home: [String: SIMD2<Float>] = [:]
        for item in targets {
            let direction = item.tagColors.first.flatMap { bearing[$0] } ?? SIMD2<Float>(0, 1)
            if let score = worked[item.id] {
                home[item.id] = centre + direction * (0.2 + 1.1 * (1 - score / most))
            } else {
                let known = item.tagColors.map { (colourWorked[$0] ?? 0) / max(colourAll[$0] ?? 1, 1) }.max() ?? 0
                home[item.id] = centre + direction * (1.6 + 0.8 * (1 - known))
            }
        }
        let ids = targets.map(\.id)
        let at = Self.relaxLandscape(ids: ids, home: home, centre: centre, half: 2.5)
        let origin = spaceShift + documentsShift
        var placedNow: [String: SIMD3<Float>] = [:]
        for id in ids {
            guard let p = at[id] else { continue }
            let y = worked[id].map { 0.75 + 0.75 * $0 / most } ?? 0.45
            placedNow[id] = SIMD3<Float>(p.x, y, p.y) + origin
        }
        // The compass: each colour's name at the rim, on its bearing, and
        // the middle named for what it is.
        var labels: [ShapeLabel] = []
        for (index, tag) in model.tags.tags.filter(\.isOn).enumerated() {
            guard let direction = bearing[tag.color] else { continue }
            let members = targets.filter { $0.tagColors.first == tag.color }.map(\.id)
            labels.append(landscapeLabel(.territory, index, title: tag.name, members: members,
                                         at: centre + direction * 2.45, height: 1.0))
        }
        if !worked.isEmpty {
            labels.append(landscapeLabel(.territory, labels.count, title: "Read most",
                                         members: Array(worked.keys), at: centre, height: 1.75))
        }
        storeShape(.territory, labels: labels)
        applyWatchPositions3D(placedNow, heights: 0.4...1.6)
    }

    /// Fault Lines: the stances the Mac found between the papers — agrees,
    /// extends, responds — draw papers together; a dispute pushes the two
    /// at least two metres apart, so the field's arguments open as rifts
    /// across the floor. The more stances a paper takes part in, the
    /// higher it stands; papers in none lie low at the rim on their
    /// colour's bearing. Each disputed paper is named "Disputed n×",
    /// carrying the papers that dispute it.
    private func runFaultLinesShape() {
        let targets = shapeTargets()
        guard targets.count > 2 else { return }
        let ids = targets.map(\.id)
        guard let record = model.roomCorpus(for: ids), let stances = record.corpus.stances, !stances.isEmpty
        else { return }
        var springs: [(a: String, b: String, length: Float, strength: Float)] = []
        var degree: [String: Int] = [:]
        var disputedBy: [String: Set<String>] = [:]
        for stance in stances where stance.review != "rejected" {
            guard let a = record.docOfPiece[stance.from], let b = record.docOfPiece[stance.to], a != b else { continue }
            let kind = stance.type.lowercased()
            let dispute = kind.contains("contradict") || kind.contains("disagree") || kind.contains("dispute")
            springs.append(dispute ? (a, b, 2.0, 0.6) : (a, b, 0.4, 0.3))
            degree[a, default: 0] += 1
            degree[b, default: 0] += 1
            if dispute { disputedBy[b, default: []].insert(a) }
        }
        guard !springs.isEmpty else { return }
        let centre = SIMD2<Float>(0, -2.6)
        let bearing = colourBearings()
        var home: [String: SIMD2<Float>] = [:]
        for item in targets {
            let direction = item.tagColors.first.flatMap { bearing[$0] } ?? SIMD2<Float>(0, 1)
            home[item.id] = degree[item.id] == nil ? centre + direction * 2.3 : centre + direction * 0.7
        }
        // Disputes only push apart: a spring longer than the gap pulls,
        // so a dispute's spring acts only while the two stand closer than
        // two metres.
        let at = Self.relaxLandscape(ids: ids, home: home, centre: centre, half: 2.5,
                                     springs: springs, rounds: 140)
        let origin = spaceShift + documentsShift
        var placedNow: [String: SIMD3<Float>] = [:]
        for id in ids {
            guard let p = at[id] else { continue }
            let y = degree[id].map { 0.65 + 0.12 * Float(min($0, 7)) } ?? 0.45
            placedNow[id] = SIMD3<Float>(p.x, y, p.y) + origin
        }
        var labels: [ShapeLabel] = []
        for (id, by) in disputedBy.sorted(by: { $0.value.count > $1.value.count }).prefix(12) {
            guard let p = at[id] else { continue }
            let y = (degree[id].map { 0.65 + 0.12 * Float(min($0, 7)) } ?? 0.45) + 0.15
            labels.append(landscapeLabel(.faults, labels.count, title: "Disputed \(by.count)\u{00D7}",
                                         members: Array(by), at: p, height: y))
        }
        storeShape(.faults, labels: labels)
        applyWatchPositions3D(placedNow, heights: 0.4...1.6)
    }

    /// "≈ 4,500": a length to two figures, as a row of papers reads it.
    private static func roundedWords(_ n: Int) -> String {
        let magnitude = pow(10, max(0, floor(log10(Double(max(n, 1)))) - 1))
        let rounded = Int((Double(n) / magnitude).rounded() * magnitude)
        return "\u{2248} " + rounded.formatted(.number.grouping(.automatic))
    }

    /// Cluster (Experimental): the Meaning shape.
    private func runClusterLayout() {
        runShape(.meaning)
    }
    /// What each paper is about, as a unit vector: the series index's
    /// own where it knows the paper, else Apple's sentence embedding of
    /// the title and abstract.
    private func clusterVectors(for targets: [EPUBMapItem]) -> [String: [Double]] {
        var vectors: [String: [Double]] = [:]
        let index = model.seriesIndex
        let sentence = NLEmbedding.sentenceEmbedding(for: .english)
        for item in targets {
            if let known = index?.entry(item.id)?.vector, !known.isEmpty {
                vectors[item.id] = known
            } else if let sentence,
                      let raw = sentence.vector(for: item.title + ". " + String(item.abstract.prefix(600))) {
                vectors[item.id] = raw
            }
        }
        // Unit length, so a dot product is the cosine.
        for (id, vector) in vectors {
            let length = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
            if length > 0 { vectors[id] = vector.map { $0 / length } }
        }
        // One dimension for all: vectors from two sources cannot meet.
        let dimension = Dictionary(grouping: vectors.values, by: \.count).max { $0.value.count < $1.value.count }?.key
        return vectors.filter { $0.value.count == dimension }
    }

    /// Writes arranged positions in all three axes — the Experimental
    /// layouts', free of the timeline — frees the room's depth, keeps
    /// the moment before for Undo, and rebuilds.
    /// A place held within 10 m across the floor of where the reader's
    /// head first stood (11 Nov 2026): beyond it, on the circle's edge, on
    /// the line toward that first place, its height kept. Until a head
    /// pose arrives (and in the simulator), the room's origin is the centre.
    private func withinMaxReach(_ p: SIMD3<Float>) -> SIMD3<Float> {
        let origin = cardSizes.readerOrigin ?? .zero
        let flat = SIMD2<Float>(p.x - origin.x, p.z - origin.z)
        let reach = simd_length(flat)
        guard reach > Self.maxReach else { return p }
        let edge = flat * (Self.maxReach / reach)
        return SIMD3<Float>(origin.x + edge.x, p.y, origin.z + edge.y)
    }

    /// No two cards in one space (11 Nov 2026, Frode: a Sculpture such as
    /// Concepts stood some on top of one another — a group taller than the
    /// room's heights had its rows pressed together). The cards given are
    /// set down one at a time, from the top of the room down: a card whose
    /// place is free keeps it exactly; one whose face would overlap a card
    /// already standing within 4 cm in depth (their measured sizes and 2 cm
    /// of air) takes the nearest free place, sought ring by ring in steps
    /// of its own size across and up and down, within the heights. Depth is
    /// never changed, so a hallway keeps its planes. Cards standing but not
    /// given here stay where they are and are kept clear of. Neighbours are
    /// found through a coarse grid, so a room of hundreds stays quick
    /// (300 cards piled in three places: none overlapping, 30 ms).
    private func separateCards(_ at: inout [String: SIMD3<Float>], heights: ClosedRange<Float>) {
        guard !at.isEmpty else { return }
        let fallback = SIMD2<Float>(0.14, 0.06)
        func size(_ id: String) -> SIMD2<Float> { cardSizes.shown[id] ?? cardSizes.base[id] ?? fallback }
        let air: Float = 0.02, depthReach: Float = 0.04, cell: Float = 0.5
        func key(_ p: SIMD3<Float>) -> SIMD3<Int32> {
            SIMD3<Int32>(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)),
                         Int32((p.z / cell).rounded(.down)))
        }
        var grid: [SIMD3<Int32>: [(id: String, p: SIMD3<Float>)]] = [:]
        // (A Sculpture's group names are not in the way: the new Sculpture
        // stands its own.)
        for item in items where at[item.id] == nil && !item.isGhost && !item.isAside
            && !item.id.hasPrefix(Self.shapeLabelPrefix) {
            if let p = item.position { grid[key(p), default: []].append((item.id, p)) }
        }
        func free(_ p: SIMD3<Float>, _ s: SIMD2<Float>) -> Bool {
            let k = key(p)
            for dx in Int32(-1)...1 { for dy in Int32(-1)...1 { for dz in Int32(-1)...1 {
                for other in grid[k &+ SIMD3<Int32>(dx, dy, dz)] ?? [] {
                    let d = other.p - p
                    guard abs(d.z) < depthReach else { continue }
                    let need = (s + size(other.id)) / 2 + SIMD2<Float>(repeating: air)
                    if abs(d.x) < need.x, abs(d.y) < need.y { return false }
                }
            }}}
            return true
        }
        let order = at.keys.sorted { a, b in
            let pa = at[a]!, pb = at[b]!
            return (pa.y, -pa.x, a) > (pb.y, -pb.x, b)
        }
        for id in order {
            guard let wanted = at[id] else { continue }
            let s = size(id)
            var spot = wanted
            if !free(wanted, s) {
                let step = s + SIMD2<Float>(repeating: air)
                func reach(_ o: SIMD2<Int>) -> Float {
                    let x = Float(o.x) * step.x, y = Float(o.y) * step.y
                    return x * x + y * y
                }
                search: for ring in 1...60 {
                    var offsets: [SIMD2<Int>] = []
                    for i in -ring...ring {
                        for j in -ring...ring where max(abs(i), abs(j)) == ring { offsets.append(SIMD2(i, j)) }
                    }
                    offsets.sort { reach($0) < reach($1) }
                    for o in offsets {
                        let c = SIMD3<Float>(wanted.x + Float(o.x) * step.x, wanted.y + Float(o.y) * step.y, wanted.z)
                        guard heights.contains(c.y) else { continue }
                        if free(c, s) { spot = c; break search }
                    }
                }
            }
            at[id] = spot
            grid[key(spot), default: []].append((id, spot))
        }
    }

    /// A Sculpture brought within reach (10 Nov 2026, Frode: some stood a
    /// very long way off): if even its nearest node stands more than 1.6 m
    /// from the reader across the floor, the whole of it slides toward them
    /// until that node is 1.2 m away — its shape and depth order kept; and
    /// if it then still reaches past 6 m, it is drawn in round the reader,
    /// no node closer than a metre.
    private func nearReader(_ xyz: [String: SIMD3<Float>]) -> [String: SIMD3<Float>] {
        guard xyz.count > 1 else { return xyz }
        let reader = faceTurner.headPose()?.position ?? (spaceShift + documentsShift)
        func flat(_ p: SIMD3<Float>) -> SIMD2<Float> { SIMD2(p.x - reader.x, p.z - reader.z) }
        var placed = xyz
        let distances = placed.values.map { simd_length(flat($0)) }
        guard let nearest = distances.min(), nearest > 1.6 else { return placed }
        let centre = placed.values.reduce(SIMD2<Float>.zero) { $0 + flat($1) } / Float(placed.count)
        let toward = simd_length(centre) > 1e-3 ? -simd_normalize(centre) : SIMD2<Float>(0, 1)
        let slide = toward * (nearest - 1.2)
        for (id, p) in placed { placed[id] = SIMD3(p.x + slide.x, p.y, p.z + slide.y) }
        let farthest = placed.values.map { simd_length(flat($0)) }.max() ?? 0
        let closest = placed.values.map { simd_length(flat($0)) }.min() ?? 1
        if farthest > 6 {
            let scale = max(6 / farthest, min(1, 1 / max(closest, 1e-3)))
            for (id, p) in placed {
                let f = flat(p) * scale
                placed[id] = SIMD3(reader.x + f.x, p.y, reader.z + f.y)
            }
        }
        return placed
    }

    private func applyWatchPositions3D(_ xyz: [String: SIMD3<Float>],
                                       heights: ClosedRange<Float> = 0.95...2.2) {
        let xyz = cardSizes.shaping ? nearReader(xyz) : xyz
        // Every place as it will be shown — the room's bounds and the 10 m
        // reach applied first — then eased apart, so no two cards share a
        // space however the arrangement or those bounds packed them.
        var final: [String: SIMD3<Float>] = [:]
        for item in items where item.position != nil {
            guard var position = xyz[item.id] else { continue }
            position.x = min(max(position.x, spaceShift.x - 5), spaceShift.x + 5)
            position.y = min(max(position.y, heights.lowerBound), heights.upperBound)
            final[item.id] = withinMaxReach(position)
        }
        separateCards(&final, heights: heights)
        var snapshot: [String: SIMD3<Float>] = [:]
        var moved: [EPUBMapItem] = []
        for index in items.indices {
            guard let position = final[items[index].id], let before = items[index].position else { continue }
            snapshot[items[index].id] = before
            items[index].position = position
            moved.append(items[index])
        }
        guard !snapshot.isEmpty else { return }
        watchUndo = snapshot
        watchUndoShift = nil
        watchUndoTimeFree = isTimeFree
        setTimeFree(true)
        arrangedFree = Set(moved.filter(\.isSelected).map(\.id))
        keepPlacements(of: moved)
        reload()
        updateWatchChips()
    }

    // MARK: - The watch's Views — Author Map's arrangements

    private func runWatchView(_ option: WatchViewOption) {
        let articles = items.filter {
            standsOnWall($0) && !$0.isAside && !$0.isGhost
                && $0.position != nil && liftedCards[$0.id] == nil
        }
        guard articles.count > 1 else { return }
        let xs = articles.compactMap { $0.position?.x }
        let ys = articles.compactMap { $0.position?.y }
        let center = SIMD2<Float>(
            xs.reduce(0, +) / Float(xs.count),
            min(max(ys.reduce(0, +) / Float(ys.count), 1.2), 1.6))
        let adjacency = inJournalAdjacency(articles)
        let xy: [String: SIMD2<Float>]
        switch option {
        case .wall:
            // Wall is a rectangle, not a timeline: time is the Timeline
            // Shape's alone (1 Nov 2026). In a room free of time the
            // rectangle stands on one plane, 1.2 m ahead.
            xy = wallPositions(articles)
            if isTimeFree {
                let z = -1.2 + spaceShift.z + documentsShift.z
                applyWatchPositions3D(xy.mapValues { SIMD3<Float>($0.x, $0.y, z) })
                return
            }
        case .line:
            // One straight row at eye height, in the volume's own order
            // (the wall's: pinned first, then as the book runs), centred
            // where the wall stood, a card and the 5 cm of air apart. Each
            // keeps its depth — the year's plane in the Hallway.
            let pitch = Self.columnPitch
            let start = center.x - pitch * Float(articles.count - 1) / 2
            xy = Dictionary(uniqueKeysWithValues: articles.enumerated().map { index, item in
                (item.id, SIMD2<Float>(start + pitch * Float(index), center.y))
            })
        case .magneticCenter:
            xy = magneticCenterPositions(articles, adjacency: adjacency, center: center)
        case .spine:
            // Author's Spine walks the document's Section nodes; the
            // wall has none, so it falls back exactly as Author does.
            xy = magneticCenterPositions(articles, adjacency: adjacency, center: center)
        case .islands:
            xy = islandsPositions(articles, adjacency: adjacency, center: center)
        case .orbits:
            xy = orbitsPositions(articles, center: center)
                ?? magneticCenterPositions(articles, adjacency: adjacency, center: center)
        case .timeline:
            xy = timelinePositions(articles, center: center)
        case .neighborhoods:
            xy = neighborhoodsPositions(articles, adjacency: adjacency, center: center)
                ?? magneticCenterPositions(articles, adjacency: adjacency, center: center)
        }
        applyWatchPositions(xy)
    }

    /// The undirected in-journal citation links — which standing cards
    /// cite each other. The arrangements' one graph.
    private func inJournalAdjacency(_ articles: [EPUBMapItem]) -> [String: Set<String>] {
        let ids = Set(articles.map(\.id))
        var adjacency: [String: Set<String>] = [:]
        for article in articles {
            for cited in article.citedIDs where ids.contains(cited) && cited != article.id {
                adjacency[article.id, default: []].insert(cited)
                adjacency[cited, default: []].insert(article.id)
            }
        }
        return adjacency
    }

    /// Wall: every standing paper in a plain rectangle, alphabetical
    /// by title from the top left, the cards a hand's width of air
    /// apart. This is the room's starting arrangement and the one to
    /// come back to when the place has become a mess — so it stands
    /// where the room is, not wherever the cards have drifted to, and
    /// the same books always land in the same order.
    ///
    /// Depth is not ours to set: a paper's Z is its year, and reload
    /// reclaims it on every sweep. The rectangle is what the reader
    /// sees standing in front of the wall.
    private func wallPositions(_ articles: [EPUBMapItem]) -> [String: SIMD2<Float>] {
        let ordered = articles.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        guard !ordered.isEmpty else { return [:] }
        let count = ordered.count
        // Near enough square in the room's own measure, and never
        // taller than the band a card may stand in (0.95…2.2) — a
        // rectangle that runs off the top would only be clamped into
        // a pile at the ceiling.
        let rowsAvailable = max(1, Int((2.15 - 0.95) / Self.rowPitch) + 1)
        var columns = Self.wallColumns(count)
        while (count + columns - 1) / columns > rowsAvailable, columns < count {
            columns += 1
        }
        let rows = (count + columns - 1) / columns
        let leading = spaceShift.x - Self.columnPitch * Float(columns - 1) / 2
        let top = Self.wallTop(rows: rows)
        var xy: [String: SIMD2<Float>] = [:]
        for (index, item) in ordered.enumerated() {
            xy[item.id] = SIMD2(
                leading + Self.columnPitch * Float(index % columns),
                top - Self.rowPitch * Float(index / columns))
        }
        return xy
    }

    /// Author's Magnetic Center: the most-connected cards at the
    /// middle, each lower connection count a ring further out, the
    /// unconnected in the outermost band.
    private func magneticCenterPositions(_ articles: [EPUBMapItem],
                                         adjacency: [String: Set<String>],
                                         center: SIMD2<Float>) -> [String: SIMD2<Float>] {
        let buckets = Dictionary(grouping: articles) { adjacency[$0.id]?.count ?? 0 }
            .sorted { $0.key > $1.key }
            .map { $0.value.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            } }
        var xy: [String: SIMD2<Float>] = [:]
        // Each ring is only as wide as its own cards need, and always
        // a card's pitch clear of the ring inside it.
        var inner: Float = 0
        for (ring, bucket) in buckets.enumerated() {
            if ring == 0, bucket.count == 1 {
                xy[bucket[0].id] = center
                inner = Self.columnPitch / 2
                continue
            }
            let radius = max(Self.ringRadius(bucket.count), inner + Self.columnPitch)
            inner = radius
            for (index, item) in bucket.enumerated() {
                let angle = Float(index) / Float(bucket.count) * 2 * .pi - .pi / 2
                xy[item.id] = SIMD2(
                    center.x + cosf(angle) * radius,
                    center.y + sinf(angle) * radius * Self.pitchAspect)
            }
        }
        return xy
    }

    /// Blocks side by side around the center — each a small grid sized
    /// from its count. The shape Islands and Neighborhoods share.
    private func layWatchBlocks(_ blocks: [[EPUBMapItem]],
                                center: SIMD2<Float>) -> [String: SIMD2<Float>] {
        let columnCounts = blocks.map {
            max(1, Int(Double($0.count).squareRoot().rounded(.up)))
        }
        let widths = columnCounts.map { Float($0 - 1) * Self.columnPitch }
        // Between blocks, one empty card slot — wider than the air
        // inside a block, so the grounds read apart without a chasm.
        let gap = Self.columnPitch + Self.autoGap
        let total = widths.reduce(0, +) + gap * Float(max(blocks.count - 1, 0))
        var x = center.x - total / 2
        var xy: [String: SIMD2<Float>] = [:]
        for (blockIndex, block) in blocks.enumerated() {
            let columns = columnCounts[blockIndex]
            let rows = (block.count + columns - 1) / columns
            let top = center.y + Self.rowPitch * Float(rows - 1) / 2
            for (index, item) in block.enumerated() {
                xy[item.id] = SIMD2(
                    x + Float(index % columns) * Self.columnPitch,
                    top - Float(index / columns) * Self.rowPitch)
            }
            x += widths[blockIndex] + gap
        }
        return xy
    }

    /// Author's Islands: each connected cluster on its own ground,
    /// side by side; the unconnected gather in a band beneath.
    private func islandsPositions(_ articles: [EPUBMapItem],
                                  adjacency: [String: Set<String>],
                                  center: SIMD2<Float>) -> [String: SIMD2<Float>] {
        let byID = Dictionary(uniqueKeysWithValues: articles.map { ($0.id, $0) })
        var claimed: Set<String> = []
        var components: [[EPUBMapItem]] = []
        for article in articles where !claimed.contains(article.id) {
            var queue = [article.id]
            var members: [EPUBMapItem] = []
            claimed.insert(article.id)
            while let id = queue.popLast() {
                if let item = byID[id] { members.append(item) }
                for next in adjacency[id] ?? [] where !claimed.contains(next) {
                    claimed.insert(next)
                    queue.append(next)
                }
            }
            components.append(members)
        }
        let islands = components.filter { $0.count > 1 }.sorted { $0.count > $1.count }
        let orphans = components.filter { $0.count == 1 }.flatMap { $0 }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        var xy = layWatchBlocks(islands, center: center)
        // The band hangs one row under the lowest island card — the
        // same gap as anywhere else, so the two read as one wall.
        let floor = (xy.values.map(\.y).min() ?? center.y) - Self.rowPitch * 2
        let leading = center.x - Self.columnPitch * Float(orphans.count - 1) / 2
        for (index, item) in orphans.enumerated() {
            xy[item.id] = SIMD2(leading + Self.columnPitch * Float(index), floor)
        }
        return xy
    }

    /// Author's Orbits: a card cited by two or more fellows becomes a
    /// hub with its citers circling it; cards citing no hub gather
    /// beneath. No hubs at all → nil, and Magnetic Center stands in.
    private func orbitsPositions(_ articles: [EPUBMapItem],
                                 center: SIMD2<Float>) -> [String: SIMD2<Float>]? {
        let ids = Set(articles.map(\.id))
        var citedBy: [String: Int] = [:]
        for article in articles {
            for cited in article.citedIDs where ids.contains(cited) && cited != article.id {
                citedBy[cited, default: 0] += 1
            }
        }
        let hubs = citedBy.filter { $0.value >= 2 }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .map(\.key)
        guard !hubs.isEmpty else { return nil }
        // Who circles whom is settled first: an orbit's width follows
        // the count of its citers, and the hubs can then stand as
        // close as the widest orbit allows.
        let hubSet = Set(hubs)
        var orbiters: [String: [EPUBMapItem]] = [:]
        var leftovers: [EPUBMapItem] = []
        for article in articles where !hubSet.contains(article.id) {
            let hub = article.citedIDs.filter { hubSet.contains($0) }
                .max { citedBy[$0, default: 0] < citedBy[$1, default: 0] }
            if let hub {
                orbiters[hub, default: []].append(article)
            } else {
                leftovers.append(article)
            }
        }
        let radii = orbiters.mapValues { Self.ringRadius($0.count) }
        let spacing = 2 * (radii.values.max() ?? Self.columnPitch) + Self.columnPitch
        var xy: [String: SIMD2<Float>] = [:]
        let leading = center.x - spacing * Float(hubs.count - 1) / 2
        for (index, hub) in hubs.enumerated() {
            xy[hub] = SIMD2(leading + spacing * Float(index), center.y)
        }
        for (hub, members) in orbiters {
            guard let hubPlace = xy[hub], let radius = radii[hub] else { continue }
            let ordered = members.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
            for (index, item) in ordered.enumerated() {
                let angle = Float(index) / Float(ordered.count) * 2 * .pi - .pi / 2
                xy[item.id] = SIMD2(
                    hubPlace.x + cosf(angle) * radius,
                    hubPlace.y + sinf(angle) * radius * Self.pitchAspect)
            }
        }
        let ordered = leftovers.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        let floor = (xy.values.map(\.y).min() ?? center.y) - Self.rowPitch * 2
        let orphanLeading = center.x - Self.columnPitch * Float(ordered.count - 1) / 2
        for (index, item) in ordered.enumerated() {
            xy[item.id] = SIMD2(orphanLeading + Self.columnPitch * Float(index), floor)
        }
        return xy
    }

    /// Author's Timeline: columns by year, oldest at the left, each
    /// column alphabetical; the dateless close the right.
    private func timelinePositions(_ articles: [EPUBMapItem],
                                   center: SIMD2<Float>) -> [String: SIMD2<Float>] {
        let dateByID = Dictionary(
            (model.epubRecords + (model.isVolumeRoom ? model.openJournalVenue.map(model.records(inVenue:)) ?? [] : []))
                .map { ($0.id, $0.dateISO) }) { first, _ in first }
        func year(_ id: String) -> Int? {
            dateByID[id]?.flatMap { Int($0.prefix(4)) }
        }
        let byTitle: (EPUBMapItem, EPUBMapItem) -> Bool = {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        let dated = Dictionary(grouping: articles.filter { year($0.id) != nil }) {
            year($0.id) ?? 0
        }
        var columns: [[EPUBMapItem]] = dated.keys.sorted().map {
            (dated[$0] ?? []).sorted(by: byTitle)
        }
        let dateless = articles.filter { year($0.id) == nil }.sorted(by: byTitle)
        if !dateless.isEmpty { columns.append(dateless) }
        let leading = center.x - Self.columnPitch * Float(columns.count - 1) / 2
        var xy: [String: SIMD2<Float>] = [:]
        for (columnIndex, column) in columns.enumerated() {
            let top = center.y + Self.rowPitch * Float(column.count - 1) / 2
            for (row, item) in column.enumerated() {
                xy[item.id] = SIMD2(leading + Self.columnPitch * Float(columnIndex),
                                    top - Self.rowPitch * Float(row))
            }
        }
        return xy
    }

    /// Author's Neighborhoods: one block per topic, side by side, the
    /// most-connected cards leading each block; the untopiced close
    /// the row. No topics to read → nil, and Magnetic Center stands in.
    private func neighborhoodsPositions(_ articles: [EPUBMapItem],
                                        adjacency: [String: Set<String>],
                                        center: SIMD2<Float>) -> [String: SIMD2<Float>]? {
        guard let venue = model.openJournalVenue else { return nil }
        let topicsByID = Dictionary(
            topicStandingArticles(venue: venue).map { ($0.id, $0.topics) }) { first, _ in first }
        var blocks: [String: [EPUBMapItem]] = [:]
        for article in articles {
            blocks[topicsByID[article.id]?.first ?? "", default: []].append(article)
        }
        guard blocks.keys.contains(where: { !$0.isEmpty }) else { return nil }
        let ordered = blocks.sorted {
            if $0.key.isEmpty != $1.key.isEmpty { return $1.key.isEmpty }
            return $0.value.count > $1.value.count
        }.map { block in
            block.value.sorted {
                let left = adjacency[$0.id]?.count ?? 0
                let right = adjacency[$1.id]?.count ?? 0
                if left != right { return left > right }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        }
        return layWatchBlocks(ordered, center: center)
    }

    /// The Select chip's kinds — one family selected whole, everything
    /// else deselected.
    private enum SelectKind: CaseIterable { case citations, documents, topics, concepts }

    /// The arm's Select pick: selection reduced to one kind alone.
    /// Documents raise every wall; Citations keep the standing walls
    /// (their cards only exist while raised) and select what stands;
    /// Concepts wake the concept row first if it was away.
    private func selectOnly(_ kind: SelectKind) {
        if kind == .topics && !topicSpaceMode {
            // Nothing to select while the magnets are away: they come
            // in first, as Concepts' row does.
            topicSpaceMode = true
            armMenu.setChipActive(Self.topicsChipID, true)
            reload()
        }
        if kind == .concepts && !conceptSpaceMode {
            conceptSpaceMode = true
            armMenu.setChipActive(Self.conceptsChipID, true)
            updateSankey()
            reload()
        }
        if kind == .documents {
            raisedArticleIDs = Set(items.filter {
                $0.kind == .article && !$0.isAside && !$0.isGhost
            }.map(\.id))
        }
        // The mass deselect keeps tap semantics: a deselected citation
        // retires its deep rank, a deselected focused concept lifts
        // its Focus.
        if kind != .citations { deepParentIDs = [] }
        if kind != .concepts {
            focusedConceptID = nil
            focusedConceptArticleIDs = []
        }
        for index in items.indices {
            items[index].isSelected = matchesSelectKind(kind, items[index])
        }
        updateStandingChips()
        reload()
    }

    /// Focus, on a selected concept's card: only this concept and the
    /// articles it touches stand — tapped again (or the concept
    /// deselected), the room fills back in.
    private func focusConcept(_ item: EPUBMapItem) {
        if focusedConceptID == item.id {
            focusedConceptID = nil
            focusedConceptArticleIDs = []
        } else {
            focusedConceptID = item.id
            focusedConceptArticleIDs = Set(model.articleIDs(mentioning: item.title))
        }
        reload()
    }

    // MARK: Keywords in the room

    /// The standing papers a keyword is found in, as a whole word —
    /// in the title, the card's abstract and keywords, or anywhere in
    /// the paper's own text. Remembered per keyword for the room.
    private func keywordMatches(_ term: String) -> Set<String> {
        let key = term.lowercased()
        if let known = keywordMatchCache[key] { return known }
        guard let pattern = try? NSRegularExpression(
            pattern: "\\b" + NSRegularExpression.escapedPattern(for: term) + "\\b",
            options: [.caseInsensitive]) else { return [] }
        func found(_ text: String) -> Bool {
            pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
        var matches: Set<String> = []
        for item in items where item.kind == .article && !item.isGhost {
            if found(item.title) || found(item.abstract) {
                matches.insert(item.id)
            } else if let doc = model.document(item.id),
                      (doc.body ?? []).contains(where: { found($0.text) }) {
                matches.insert(item.id)
            }
        }
        keywordMatchCache[key] = matches
        return matches
    }

    /// A keyword card's choice: Lines threads it to its papers; Only
    /// leaves just them standing; Gather brings them round the card,
    /// free of the timeline (Wall or Undo View sends them home). The
    /// same choice again turns it off.
    /// Presents a concept in its own place, or (nil) turns it back into
    /// its pill (18 Nov 2026, Frode: not a separate window).
    private func presentConcept(_ id: String?) {
        presentedConceptID = id
        reload()
    }

    private func setKeywordMode(_ mode: KeywordMode, on item: EPUBMapItem) {
        let turningOff = keywordModes[item.id] == mode
        // A Gather ending — off, or another mode chosen — sends its papers home.
        if keywordModes[item.id] == .gather, turningOff || mode != .gather {
            keywordModes[item.id] = nil
            returnGathered(from: item.id)
            if turningOff { return }
        }
        // Only is the room's concept Focus; any other choice lifts it.
        if focusedConceptID == item.id {
            focusedConceptID = nil
            focusedConceptArticleIDs = []
        }
        keywordModes[item.id] = turningOff ? nil : mode
        if !turningOff, mode == .only {
            focusedConceptID = item.id
            focusedConceptArticleIDs = labelMembers(item)
        }
        if !turningOff, mode == .gather {
            gatherPapers(labelMembers(item), around: item)
            return
        }
        reload()
    }

    /// Whether an element is a label in the room rather than a paper or a
    /// citation: a keyword, a Shape's group label, a topic, a concept. A
    /// note and a floated passage are content of their own, and keep their
    /// cards. Labels stand as plain text, snap onto real surfaces, and
    /// offer Gather, Lines and Focus.
    /// A colour chosen on the colour key, standing in the room.
    static let tagHubPrefix = "tagline:"

    /// A concept standing in the room as a pill: a keyword or library
    /// concept put in, or a concept of the row — not a Shape's group name,
    /// a colour's marker or a topic magnet.
    /// The bar's Authors: a card per author, by name key.
    static let personItemPrefix = "person:"

    /// An author's card is a concept like any other (16 Nov 2026, Frode),
    /// only drawn as a card.
    /// The sculpture's things (18 Nov 2026, Frode): papers, citations and
    /// concepts — they float in the room and stick to no real surface.
    /// The room's surfaces hold its context: frames, labels, markers.
    static func isKnowledgeObject(_ item: EPUBMapItem) -> Bool {
        item.kind == .article || item.kind == .cited || item.kind == .citedDeep
            || isConceptPill(item)
    }

    static func isConceptPill(_ item: EPUBMapItem) -> Bool {
        isSpatialLabel(item) && !item.id.hasPrefix(shapeLabelPrefix)
            && !item.id.hasPrefix(tagHubPrefix) && !item.id.hasPrefix("topic:")
    }

    /// The room's frames (16 Nov 2026): put up in the space, told how to
    /// reach the room — its shared folder, the reader's head, the walls —
    /// and what to do when their members change.
    private func installFrames(in content: RealityViewContent) {
        let frames = RoomFrames.shared
        frames.community = { [model] in model.index.folderURL }
        frames.headPose = { [faceTurner] in faceTurner.headPose() }
        PhysicalRooms.shared.headPosition = { [faceTurner] in faceTurner.headPose()?.position }
        frames.wallNear = { [roomSurfaces, faceTurner] place, reach in
            roomSurfaces.nearestPose(to: place, reach: reach, head: faceTurner.headPose()?.position, wallsOnly: true)
        }
        frames.membersChanged = { reload() }
        frames.placeLoose = { places in
            for (id, place) in places {
                placed[id] = place
                if let item = items.first(where: { $0.id == id }) { keepAsKeyword(item) }
            }
            savePlacedNow()
        }
        frames.forgetLoose = { ids in
            for id in ids { placed[id] = nil }
            savePlacedNow()
        }
        // The concepts of a kind loose in the room, for Move All Back.
        frames.looseConcepts = { kind in
            items.filter { item in
                Self.isConceptPill(item) && !item.isGhost
                    && !RoomFrames.shared.standsInFrame(item.id)
                    && RoomFrames.shared.panelHolding(item.id) == nil
                    && frameKind(of: item) == kind
            }.map(\.id)
        }
        // Where a member stands loose, for its shadow's line (18 Nov 2026).
        frames.positionOf = { id in
            items.first(where: { $0.id == id && !$0.isGhost })?.position
        }
        frames.titleOf = { id in
            items.first(where: { $0.id == id })?.title
                ?? String(id.split(separator: ":", maxSplits: 1).last ?? Substring(id))
        }
        frames.venue = model.openJournalVenue
        frames.install(in: content)
    }

    /// The frame kind a concept belongs in: Authors for the room's authors,
    /// People for anyone else who is a person, else the kind the room's
    /// concepts file it under — a keyword or an unfiled concept, Concepts.
    private func frameKind(of item: EPUBMapItem) -> String? {
        guard Self.isConceptPill(item), !item.isGhost else { return nil }
        // Filed into a frame by hand: that frame's kind (18 Nov 2026).
        if let filed = RoomFrames.shared.filedKind(of: item.id) { return filed }
        // A person keeps the frame they came from: Authors or People.
        if let kind = RoomFrames.shared.kind(ofMember: item.id) ?? RoomFrames.shared.kind(ofPulled: item.id),
           kind == RoomFrame.authorsKind || kind == ConceptKind.person.rawValue {
            return kind
        }
        if isPersonConcept(item) {
            let key = item.id.hasPrefix(Self.personItemPrefix)
                ? String(item.id.dropFirst(Self.personItemPrefix.count)) : OrigamiPortraits.key(item.title)
            return Self.roomAuthorCounts[key] != nil ? RoomFrame.authorsKind : ConceptKind.person.rawValue
        }
        return (model.conceptKind(of: item.title) ?? .concept).rawValue
    }

    /// Each frame in sight gathers every concept of its kind (16 Nov 2026,
    /// Frode), as Knowledge Space's side panels do: those standing in the
    /// room, and — so the frame is whole — the room's authors or the room's
    /// concepts of that kind not standing yet, raised for it. They are laid
    /// alphabetically in its columns, smaller together when many, facing
    /// out of it; the pulled-out stand loose where they were let go.
    private func layFrameMembers(people: [String: (name: String, count: Int)], selected: Set<String>) {
        let frames = RoomFrames.shared
        if frames.venue != model.openJournalVenue { frames.venue = model.openJournalVenue }
        var laidFrames: Set<String> = []
        // What the panels hold is theirs alone: no frame of a kind gathers
        // it, nor raises another of it (18 Nov 2026, Frode).
        let onPanels = frames.panelMembers.union(frames.panelLoose)
        for frame in frames.shownHere {
            laidFrames.insert(frame.id)
            if frame.isPanel {
                layPanel(frame, people: people, selected: selected)
                continue
            }
            let m = RoomFrames.matrix(frame.transform)
            let middle = RoomFrames.translation(m)
            var members: [(id: String, title: String)] = []
            var named = Set<String>()
            for item in items where frameKind(of: item) == frame.kind {
                let key = frame.kind == RoomFrame.authorsKind ? OrigamiPortraits.key(item.title) : ConceptTerm.normalise(item.title)
                guard named.insert(key).inserted else { continue }
                if onPanels.contains(item.id) { continue }
                // Filed by hand into another frame of this kind: there only.
                if let owner = frames.filedFrame(of: item.id), owner != frame.id { continue }
                members.append((item.id, item.title))
            }
            // Raised for the frame: who or what is not standing yet.
            var raised: [EPUBMapItem] = []
            if frame.kind == RoomFrame.authorsKind {
                for (key, person) in people where !named.contains(key) {
                    let id = Self.personItemPrefix + key
                    guard !hiddenConceptIDs.contains(id) else { continue }
                    // Filed by hand into another frame: raised there, not here.
                    guard frames.filedFrame(of: id).map({ $0 == frame.id }) ?? true,
                          !items.contains(where: { $0.id == id }) else { continue }
                    named.insert(key)
                    var item = EPUBMapItem(id: id, title: person.name,
                                           author: "\(person.count) paper\(person.count == 1 ? "" : "s")",
                                           kind: .concept, position: placed[id] ?? middle)
                    item.imagePath = model.portraitPaths[key]
                    item.isSelected = selected.contains(id)
                    raised.append(item)
                    members.append((id, person.name))
                }
            } else {
                for term in model.roomTerms {
                    let kind = term.kind.flatMap(ConceptKind.init(fileKey:)) ?? .concept
                    guard kind.rawValue == frame.kind else { continue }
                    let key = ConceptTerm.normalise(term.term)
                    guard !named.contains(key) else { continue }
                    // A room author is the Authors frame's, not People's.
                    if kind == .person, Self.roomAuthorCounts[OrigamiPortraits.key(term.term)] != nil { continue }
                    let id = Self.keywordItemPrefix + term.term.lowercased()
                    guard !hiddenConceptIDs.contains(id) else { continue }
                    // Filed by hand into another frame: it stands there.
                    guard frames.filedFrame(of: id).map({ $0 == frame.id }) ?? true,
                          !items.contains(where: { $0.id == id }) else { continue }
                    named.insert(key)
                    var item = EPUBMapItem(id: id, title: term.term, author: "", kind: .concept,
                                           position: placed[id] ?? middle)
                    item.isSelected = selected.contains(id)
                    raised.append(item)
                    members.append((id, term.term))
                }
            }
            // Filed here by hand but standing nowhere (an author's card, a
            // keyword): raised for this frame (18 Nov 2026).
            for id in frame.members ?? [] where !items.contains(where: { $0.id == id })
                && !raised.contains(where: { $0.id == id }) && !hiddenConceptIDs.contains(id) {
                let title: String
                var face: String?
                if id.hasPrefix(Self.personItemPrefix) {
                    let key = String(id.dropFirst(Self.personItemPrefix.count))
                    guard let person = people[key] else { continue }
                    title = person.name
                    face = model.portraitPaths[key]
                } else if id.hasPrefix(Self.keywordItemPrefix) {
                    title = model.roomKeywords.first { Self.keywordItemPrefix + $0.lowercased() == id }
                        ?? String(id.dropFirst(Self.keywordItemPrefix.count))
                } else {
                    continue
                }
                var item = EPUBMapItem(id: id, title: title, author: "", kind: .concept,
                                       position: placed[id] ?? middle)
                item.imagePath = face ?? model.portraitPaths[model.portraitKey(for: title)]
                item.isSelected = selected.contains(id)
                raised.append(item)
                members.append((id, title))
            }
            items += raised
            members.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            let shown = members.prefix(RoomFrames.memberLimit).map { member -> (id: String, size: SIMD2<Float>) in
                let estimate = member.id.hasPrefix(Self.personItemPrefix) || frame.kind == RoomFrame.authorsKind
                    ? SIMD2<Float>(0.088, 0.075)
                    : SIMD2<Float>(0.03 + Float(member.title.count) * 0.0065, 0.03)
                return (member.id, cardSizes.base[member.id] ?? estimate)
            }
            let laid = frames.lay(frameID: frame.id, members: shown)
            for index in items.indices {
                guard let place = laid[items[index].id] else { continue }
                items[index].position = place.position
                items[index].sizeScale = place.scale
            }
        }
        frames.forgetMembers(except: laidFrames)
    }

    /// A panel's members laid in its columns, in the order they were stuck
    /// (18 Nov 2026, Frode): the articles and concepts standing in the room
    /// that were let go on it — an author's card raised for it if the room
    /// does not stand one now. Nothing else is gathered.
    private func layPanel(_ frame: RoomFrame, people: [String: (name: String, count: Int)],
                          selected: Set<String>) {
        let middle = RoomFrames.translation(RoomFrames.matrix(frame.transform))
        var members: [(id: String, size: SIMD2<Float>)] = []
        // What was carried off keeps its slot as a shadow, as in a frame of
        // a kind (18 Nov 2026) — and pinched, the shadow's line finds it.
        let slots = (frame.members ?? []) + frame.pulled.filter { !(frame.members ?? []).contains($0) }
        for id in slots.prefix(RoomFrames.memberLimit) {
            if let item = items.first(where: { $0.id == id && !$0.isGhost }) {
                let estimate: SIMD2<Float> = item.kind == .article
                    ? SIMD2<Float>(0.16, 0.1)
                    : isPersonConcept(item) ? SIMD2<Float>(0.088, 0.075)
                    : SIMD2<Float>(0.03 + Float(item.title.count) * 0.0065, 0.03)
                members.append((id, cardSizes.base[id] ?? estimate))
            } else if id.hasPrefix(Self.personItemPrefix),
                      let person = people[String(id.dropFirst(Self.personItemPrefix.count))] {
                let key = String(id.dropFirst(Self.personItemPrefix.count))
                // One carried off stands where it was let go, not at the
                // panel's middle (19 Nov 2026 review); its slot keeps a shadow.
                let pulled = frame.pulled.contains(id)
                var item = EPUBMapItem(id: id, title: person.name,
                                       author: "\(person.count) paper\(person.count == 1 ? "" : "s")",
                                       kind: .concept, position: pulled ? (placed[id] ?? middle) : middle)
                item.imagePath = model.portraitPaths[key]
                item.isSelected = selected.contains(id)
                items.append(item)
                members.append((id, cardSizes.base[id] ?? SIMD2<Float>(0.088, 0.075)))
            }
        }
        // An author's card carried off the panel stands where it was let go,
        // raised for it if the room does not stand one.
        for id in frame.pulled where id.hasPrefix(Self.personItemPrefix)
            && !items.contains(where: { $0.id == id }) {
            let key = String(id.dropFirst(Self.personItemPrefix.count))
            guard let person = people[key] else { continue }
            var item = EPUBMapItem(id: id, title: person.name,
                                   author: "\(person.count) paper\(person.count == 1 ? "" : "s")",
                                   kind: .concept, position: placed[id] ?? middle)
            item.imagePath = model.portraitPaths[key]
            item.isSelected = selected.contains(id)
            items.append(item)
        }
        let laid = RoomFrames.shared.lay(frameID: frame.id, members: members)
        for index in items.indices {
            guard let place = laid[items[index].id] else { continue }
            items[index].position = place.position
            items[index].sizeScale = place.scale
        }
    }

    /// The room's authors, by name key, with how many standing papers are
    /// theirs — kept by each rebuild.
    private static var roomAuthorCounts: [String: Int] = [:]

    /// A concept that is a person: an author's card from the bar, or a
    /// concept naming one of the room's authors, someone whose face the
    /// Mac gathered, or anyone the concepts file as a person. It stands
    /// as the person's card, never as a pill.
    private func isPersonConcept(_ item: EPUBMapItem) -> Bool {
        guard Self.isConceptPill(item) else { return false }
        if item.id.hasPrefix(Self.personItemPrefix) { return true }
        // A person by their frame, in it or lifted out of it.
        if RoomFrames.shared.isPersonMember(item.id) { return true }
        // Any of its aliases may name the person (18 Nov 2026).
        let keys = OrigamiPortraits.keys(item.title)
        guard !keys.isEmpty else { return false }
        if keys.contains(where: { Self.roomAuthorCounts[$0] != nil || model.portraitPaths[$0] != nil }) { return true }
        return model.conceptIsPerson(item.title)
    }

    static func isSpatialLabel(_ item: EPUBMapItem) -> Bool {
        item.kind == .concept && !item.id.hasPrefix(noteItemPrefix) && !item.id.hasPrefix("float:")
            && !item.id.hasPrefix(galleryItemPrefix)
    }

    /// The papers a label gathers: a Shape label its group; any other its
    /// words, found whole in the standing papers' titles, abstracts and
    /// text.
    private func labelMembers(_ item: EPUBMapItem) -> Set<String> {
        if item.id.hasPrefix(Self.tagHubPrefix) {
            let hex = String(item.id.dropFirst(Self.tagHubPrefix.count))
            return Set(items.filter { $0.kind == .article && !$0.isGhost && $0.tagColors.contains(hex) }.map(\.id))
        }
        if let label = roomShape?.labels.first(where: { $0.id == item.id }) {
            return Set(label.members)
        }
        // A person (16 Nov 2026, Frode): what they wrote — the room's papers
        // and any cited work standing with their name on it — and every
        // paper that mentions them.
        if isPersonConcept(item) {
            let key = item.id.hasPrefix(Self.personItemPrefix)
                ? String(item.id.dropFirst(Self.personItemPrefix.count)) : OrigamiPortraits.key(item.title)
            let written = items.filter { other in
                guard !other.isGhost else { return false }
                switch other.kind {
                case .article: return paperAuthors(other.id).contains { OrigamiPortraits.key($0) == key }
                case .cited, .citedDeep: return Self.byline(other.author, names: item.title)
                case .concept: return false
                }
            }
            return Set(written.map(\.id)).union(keywordMatches(item.title))
        }
        return keywordMatches(item.title)
    }

    /// Whether a cited work's byline names this person: their surname as a
    /// word, and their first initial starting a word ("D. Engelbart",
    /// "Engelbart, Douglas C.") — or no first name to check.
    static func byline(_ authors: String, names person: String) -> Bool {
        let words = person.split(whereSeparator: { $0 == " " || $0 == "." }).map(String.init)
        guard let surname = words.last, surname.count > 2 else { return false }
        let line = authors.lowercased()
        let tokens = line.split(whereSeparator: { !$0.isLetter && $0 != "-" && $0 != "'" }).map(String.init)
        guard tokens.contains(surname.lowercased()) else { return false }
        guard words.count > 1, let initial = words.first?.lowercased().first else { return true }
        return tokens.contains { $0.first == initial && $0 != surname.lowercased() }
    }

    /// The papers brought round a keyword: a small wall of them hanging
    /// just below and behind its card, the most-cited first — and chosen,
    /// so Layout and the Shapes act on them next.
    private func gatherPapers(_ ids: Set<String>, around keyword: EPUBMapItem) {
        guard let anchor = keyword.position else { return }
        let papers = items.filter { ids.contains($0.id) && $0.position != nil && liftedCards[$0.id] == nil }
            .sorted { ($0.citedIDs.count, $1.title) > ($1.citedIDs.count, $0.title) }
        guard !papers.isEmpty else { return }
        // Where they stood, to send them back when the Gather ends.
        gatheredFrom[keyword.id] = Dictionary(uniqueKeysWithValues: papers.compactMap { paper in
            paper.position.map { (paper.id, ($0, paper.isSelected)) }
        })
        let columns = max(1, Int(ceil(Double(papers.count).squareRoot() * 1.4)))
        var xyz: [String: SIMD3<Float>] = [:]
        for (index, paper) in papers.enumerated() {
            let column = index % columns
            let row = index / columns
            let inRow = min(columns, papers.count - row * columns)
            xyz[paper.id] = SIMD3<Float>(
                anchor.x + (Float(column) - Float(inRow - 1) / 2) * Self.columnPitch,
                anchor.y - 0.12 - Float(row) * Self.rowPitch,
                anchor.z - 0.08)
        }
        // The gathered papers stand chosen, ready for Layout or a Shape.
        // Chosen directly, not tapped: a tap would also raise each one's
        // citation wall, and a keyword can gather dozens of papers.
        for index in items.indices where xyz[items[index].id] != nil {
            items[index].isSelected = true
        }
        applyWatchPositions3D(xyz)
        updateStandingChips()
    }

    /// A concept's Gather ended (18 Nov 2026, Frode): every paper it drew
    /// in glides back to where it stood when the Gather was asked, chosen
    /// or not as it was then.
    private func returnGathered(from conceptID: String) {
        guard let from = gatheredFrom.removeValue(forKey: conceptID), !from.isEmpty else { return }
        var moved: [EPUBMapItem] = []
        for index in items.indices {
            guard let was = from[items[index].id] else { continue }
            items[index].position = was.place
            items[index].isSelected = was.chosen
            moved.append(items[index])
        }
        guard !moved.isEmpty else { return }
        NodeGlide.open()
        keepPlacements(of: moved)
        savePlacedNow()
        updateStandingChips()
        reload()
    }

    /// Remove: the keyword leaves the room, and whatever it was doing ends.
    private func removeKeyword(_ item: EPUBMapItem) {
        keywordModes[item.id] = nil
        if focusedConceptID == item.id {
            focusedConceptID = nil
            focusedConceptArticleIDs = []
        }
        model.removeSpaceKeyword(item.title)
    }

    /// Hide, on a selected concept's card: the card leaves the Map —
    /// back via the Concepts chip's long-pinch, Reveal All Concepts.
    private func hideConcept(_ id: String) {
        hiddenConceptIDs.insert(id)
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].isSelected = false
        }
        if focusedConceptID == id {
            focusedConceptID = nil
            focusedConceptArticleIDs = []
        }
        reload()
    }

    /// The fist set the space down: fold the carry into every item,
    /// every placement, and the seed shift — so reloads, new raises
    /// and the engine's own bookkeeping all live in the moved space.
    private func commitSpaceShift(_ delta: SIMD3<Float>) {
        guard delta != .zero else { return }
        spaceShift += delta
        // A Gather's still card travels with the carried space.
        if let anchor = relationShown?.anchor { relationShown?.anchor = anchor + delta }
        // The timeline travels with the carried space.
        citedTimelineZ = citedTimelineZ.mapValues { $0 + delta.z }
        articleYearZ = articleYearZ.mapValues { $0 + delta.z }
        for index in items.indices {
            // A surface-stuck card keeps its wall; everything else —
            // ghosts and floating lifted cards included — travels. What
            // stands in a panel or frame stays with it (19 Nov 2026).
            if let position = items[index].position,
               liftedCards[items[index].id]?.stuck == nil,
               !RoomFrames.shared.standsInFrame(items[index].id) {
                items[index].position = position + delta
            }
        }
        for (id, position) in placed where liftedCards[id]?.stuck == nil
            && !RoomFrames.shared.standsInFrame(id) {
            placed[id] = position + delta
        }
        // The held homes travel with the space, so each ghost keeps
        // standing in its slot of the carried map.
        for id in liftedCards.keys {
            liftedCards[id]?.home += delta
        }
        saveLiftedCards()
        for item in items where !gatheredIDs.contains(item.id) {
            if let position = item.position {
                placed[item.id] = position
            }
        }
        EPUBMapLayoutStore.save(placed, community: model.index.folderURL,
                                sharedKeys: sharedKeyByID)
        // Our own write is not news — the sync beat should not rebuild
        // the room over it.
        sharedLayoutAdoptedAt = Date()
    }

    /// The fist carried the documents alone: the journal's papers take
    /// the carry, the citations and their corridor stay.
    private func commitDocumentsShift(_ delta: SIMD3<Float>) {
        guard delta != .zero else { return }
        documentsShift += delta
        if let anchor = relationShown?.anchor { relationShown?.anchor = anchor + delta }
        articleYearZ = articleYearZ.mapValues { $0 + delta.z }
        let documents = Set(items.filter { $0.kind == .article }.map(\.id))
        commitPlaces(delta) { documents.contains($0) }
    }

    /// The fist carried the citations: they take the carry with their
    /// whole time corridor — the shared shift the Timeflows, the floor
    /// and the decade lines stand on — and the documents stay, their
    /// own shift taking the difference back.
    private func commitCorridorShift(_ delta: SIMD3<Float>) {
        guard delta != .zero else { return }
        spaceShift += delta
        documentsShift -= delta
        citedTimelineZ = citedTimelineZ.mapValues { $0 + delta.z }
        let documents = Set(items.filter { $0.kind == .article }.map(\.id))
        commitPlaces(delta) { !documents.contains($0) }
    }

    /// Folds a carry into the chosen cards' places, their remembered
    /// placements and their lifted homes — surface-stuck cards keep
    /// their wall — and saves, as the whole-space commit does.
    private func commitPlaces(_ delta: SIMD3<Float>, of given: (String) -> Bool) {
        // Never what stands in a panel or frame (19 Nov 2026, Frode).
        func carried(_ id: String) -> Bool { given(id) && !RoomFrames.shared.standsInFrame(id) }
        for index in items.indices where carried(items[index].id) {
            if let position = items[index].position,
               liftedCards[items[index].id]?.stuck == nil {
                items[index].position = position + delta
            }
        }
        for (id, position) in placed where carried(id) && liftedCards[id]?.stuck == nil
            && !gatheredIDs.contains(id) {
            placed[id] = position + delta
        }
        for id in liftedCards.keys where carried(id) {
            liftedCards[id]?.home += delta
        }
        saveLiftedCards()
        for item in items where carried(item.id) && !gatheredIDs.contains(item.id) {
            if let position = item.position {
                placed[item.id] = position
            }
        }
        EPUBMapLayoutStore.save(placed, community: model.index.folderURL,
                                sharedKeys: sharedKeyByID)
        sharedLayoutAdoptedAt = Date()
    }

    /// Align to Room: the whole space slides (the fist-carry's own
    /// commit) until its right flank rests a hand's breadth off the
    /// wall standing nearest the right arm — the arm wearing the chip.
    /// Translation only: the engine's cards all face one way, so the
    /// space keeps its yaw; recentre (Digital Crown) to turn with it.
    private func alignSpaceToRoom() {
        guard let anchor = roomWallAnchor, anchor.isAnchored else {
            flashAlignChip("No Wall Found")
            return
        }
        let wallPoint = anchor.position(relativeTo: nil)
        // A plane anchor's local Y is its normal; flattened and pointed
        // into the room.
        var normal = anchor.convert(direction: SIMD3<Float>(0, 1, 0), to: nil)
        normal.y = 0
        let length = simd_length(normal)
        guard length > 1e-3 else {
            flashAlignChip("No Wall Found")
            return
        }
        normal /= length
        // Measured from the hand wearing the chip; the space's centre
        // stands in when the hand is briefly untracked.
        let hand = armMenu.wristPosition(armMenuInverted ? .left : .right)
            ?? (citedSpace.origin + spaceShift)
        if simd_dot(normal, hand - wallPoint) < 0 { normal = -normal }
        // A wall beyond a couple of metres of the hand is not "the
        // wall at the arm".
        guard abs(simd_dot(hand - wallPoint, normal)) < 2.5 else {
            flashAlignChip("No Wall Near")
            return
        }
        // The space's right flank — the right graph's plane, mid-
        // corridor (its sideOffset, walking height).
        let flank = SIMD3<Float>(
            citedSpace.origin.x + 1.15,
            CitedSpace.walkHeight,
            citedSpace.origin.z - citedSpace.depth / 2) + spaceShift
        let standing = simd_dot(flank - wallPoint, normal)
        commitSpaceShift(normal * (0.05 - standing))
        // Re-lay everything not driven by items — graphs, floor lanes,
        // lines — in the shifted space.
        reload()
    }

    /// The chip speaks its trouble for a moment, then takes its name back.
    private func flashAlignChip(_ message: String) {
        armMenu.setChipTitle(Self.alignChipID, message)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            armMenu.setChipTitle(Self.alignChipID, "Align to Room")
        }
    }

    /// Keep the moved positions in the items (so the engine's equality
    /// checks see them where they stand) and in the placement memory
    /// (so they survive reloads). Every citation — wall or raised rank
    /// — keeps its year's Z: the drag slides it in X and Y, and on
    /// release the timeline holds.
    private func keepPlacements(of moved: [EPUBMapItem]) {
        for item in moved {
            var position = item.position
            if (item.kind == .cited || item.kind == .citedDeep)
                && liftedCards[item.id] == nil {
                let z = citedTimelineZ[item.id] ?? item.position?.z
                if let z { position?.z = z }
            }
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].position = position
            }
            // The Gather's own card carried by hand: it stays still where
            // it is set down, and its star follows it there.
            if let position, relationShown?.gathered == true, relationShown?.from == item.id {
                var at = position
                if item.isSelected, liftedCards[item.id] == nil { at.z -= Self.selectedStep }
                relationShown?.anchor = at
            }
            // A gathered card's place is the star's, drawn round its card:
            // its own place is kept for when the Gather is let go.
            if let position, !gatheredIDs.contains(item.id) {
                placed[item.id] = position
                // A float's place travels IN its annotation — written
                // in map space, the carried shift removed.
                if item.id.hasPrefix("float:") {
                    model.setFloatPosition(position - spaceShift, id: item.id)
                }
                // A note's place travels in the journal's own file, in
                // the same map space — so the Mac's flat map finds it
                // where the hallway left it.
                if let note = note(for: item.id) {
                    var moved = note
                    let place = position - spaceShift
                    moved.x = Double(place.x)
                    moved.y = Double(place.y)
                    moved.z = Double(place.z)
                    SpatialNotes.save(moved, community: model.index.folderURL)
                    if let index = spatialNotes.firstIndex(where: { $0.id == note.id }) {
                        spatialNotes[index] = moved
                    }
                }
            }
        }
        EPUBMapLayoutStore.save(placed, community: model.index.folderURL,
                                sharedKeys: sharedKeyByID)
        // Our own write is not news — the sync beat should not rebuild
        // the room over it.
        sharedLayoutAdoptedAt = Date()
    }

    private func handleTap(count: Int, on item: EPUBMapItem) {
        // A ghost holds a lifted card's place: pinched (15 Nov 2026, Frode),
        // it calls its card home — the card back in its slot, the ghost
        // gone. (Put Back, the card's own way, no longer stands on it.)
        if item.isGhost {
            let id = String(item.id.dropFirst("ghost:".count))
            if let card = items.first(where: { $0.id == id }) { putBack(card) }
            return
        }
        // A set-aside card peeking under the toolbar: pinched, it comes
        // back to the wall (16 Nov 2026).
        if item.isAside {
            model.toggleSetAside(item.id)
            updateStandingChips()
            reload()
            return
        }
        // A citation faded behind a pair's common ground answers nothing.
        guard !item.isFaded else { return }
        switch count {
        case 1:
            // A double tap arrives as this single tap first: what the card
            // was before it, so the double can answer that (9 Nov 2026).
            let now = items.first(where: { $0.id == item.id }) ?? item
            cardSizes.lastTap = (item.id, now.isSelected, abstractOpenIDs.contains(item.id), Date())
            // Selecting draws the citation lines — an article's run to
            // everything it cites; a cited work's run back to every
            // article citing it. One selection at a time; tapping again
            // puts the lines away.
            // Selection is additive and sticky: each tap toggles its
            // own card, and every selected card keeps its lines and
            // its raise until deselected.
            let willSelect = !item.isSelected
            // The bar's second row turns to the card just chosen.
            if willSelect { cardSizes.barItemID = item.id }
            defer {
                syncCardBar()
                // The reader's connections follow what is chosen.
                rebuildSpindles()
                // A lifted passage chosen (or let go): what its words
                // connect to among the papers.
                if item.id.hasPrefix("float:") {
                    if !willSelect, relationShown?.from == item.id { relationShown = nil; reload() }
                    computeSelectionRelations()
                }
            }
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].isSelected = willSelect
                // Deselecting folds an opened abstract away with it.
                if !willSelect {
                    abstractOpenIDs.remove(item.id)
                    items[index].showsAbstract = false
                }
            }
            updateStandingChips()
            // Deselecting a focused concept lifts its Focus — the
            // room fills back in.
            if !willSelect, focusedConceptID == item.id {
                focusedConceptID = nil
                focusedConceptArticleIDs = []
            }
            if !willSelect, conceptPillsFor == item.id { conceptPillsFor = nil }
            // Letting a paper go puts its star's chosen relation away,
            // and the room stands whole again.
            if !willSelect, relationShown?.from == item.id {
                relationShown = nil
                if galleryOf == item.id { galleryOf = nil; reload() }
            }
            // Letting a keyword go ends its Lines or Only (a Gather has
            // already moved the papers; Wall or Undo View sends them home).
            if !willSelect, keywordModes[item.id] != nil {
                let wasGathering = keywordModes[item.id] == .gather
                keywordModes[item.id] = nil
                // Let go, a Gathering concept sends its papers home too.
                if wasGathering { returnGathered(from: item.id) } else { reload() }
            }
            switch item.kind {
            case .article:
                // A selected article holds its citations up; several
                // articles can hold their walls at once.
                if willSelect {
                    raisedArticleIDs.insert(item.id)
                } else {
                    raisedArticleIDs.remove(item.id)
                }
                reload()
            case .cited:
                // A selected citation raises what IT cites behind it
                // and draws lines to those deep works.
                if willSelect {
                    deepParentIDs.insert(item.id)
                } else {
                    deepParentIDs.remove(item.id)
                }
                rebuildDeepRank()
                citedToDeepLines.rebuild(items: items)
            case .citedDeep:
                // The selected card shows every citation leading to it
                // and away from it, read from the graph.
                if willSelect {
                    computeDeepLinks(for: item)
                } else {
                    deepLinks[item.id] = nil
                }
            case .concept:
                // Selection triggers the concept's source-document lines.
                conceptConnectionLines.rebuild(items: items, edges: conceptEdges())
            }
        case 2:
            // Two taps OPEN a paper or a citation where it stands: chosen
            // if it was not, unfolded to its abstract, its star menu round
            // it with Read — and two taps again fold it (1 Nov 2026).
            // Reading itself is the open card's Read.
            // Consistently (9 Nov 2026): judged by the card as it stood
            // before the pair's first tap — which has already chosen or let
            // it go — a closed card opens, an open one folds, chosen either way.
            if item.kind == .article || item.kind == .cited || item.kind == .citedDeep {
                // No single tap comes first any more (15 Nov 2026: the
                // double is asked before the single), so the card as it
                // stands is the card as it stood.
                setOpen(item, !abstractOpenIDs.contains(item.id))
                return
            }
            guard item.kind == .article else {
                // A note opens for writing — by hand or by voice.
                if let note = note(for: item.id) {
                    openNoteEditor(note)
                    return
                }
                // A concept presents itself (18 Nov 2026, Frode): its whole
                // definition, a person's face, the papers using it.
                if Self.isConceptPill(item) {
                    presentConcept(presentedConceptID == item.id ? nil : item.id)
                    return
                }
                // A topic magnet or floated passage has no record
                // behind it — nothing to open.
                // A label or a gallery picture has no record behind it
                // either.
                if !item.id.hasPrefix("topic:"), !item.id.hasPrefix("float:"),
                   !Self.isSpatialLabel(item), !item.id.hasPrefix(Self.galleryItemPrefix) {
                    openCitationCard(for: item)
                }
                return
            }
            readCard(item)
        default:
            break
        }
    }

    /// An open card's Read: the card steps off the Map and its reading
    /// opens in-situ — the full reader standing where the card stood,
    /// movable by its handle. Closing brings the card back. A volume bound
    /// from several works opens as its articles instead — the room
    /// becomes the volume, each piece a card.
    private func readCard(_ item: EPUBMapItem) {
        if let record = model.epubRecords.first(where: { $0.id == item.id }),
           model.boundVolume(for: record) != nil {
            model.openArticles(of: record)
            return
        }
        openReading(docID: item.id, title: item.title, unfolding: true)
    }

    /// Open, or fold: a card chosen and unfolded shows its abstract and,
    /// on a paper, its star menu with Read. A card not yet chosen is
    /// chosen first, as a tap would (raising its citations).
    private func toggleOpen(_ item: EPUBMapItem) {
        setOpen(item, !abstractOpenIDs.contains(item.id))
    }

    /// The card chosen — from its standing now, never the copy a gesture
    /// carried — and opened or folded.
    private func setOpen(_ item: EPUBMapItem, _ open: Bool) {
        let current = items.first(where: { $0.id == item.id }) ?? item
        // The card just chosen before anything of it changes (18 Nov 2026,
        // Frode): its surround is made as the card changes, and made with
        // another card as the one chosen it stood bare — no Gather, no
        // Concepts, no Unfold, Pin or Set Aside — when a double tap opened
        // a card chosen earlier.
        cardSizes.barItemID = item.id
        if !current.isSelected { handleTap(count: 1, on: current) }
        if !open {
            abstractOpenIDs.remove(item.id)
        } else if !abstractOpenIDs.contains(item.id) {
            abstractOpenIDs.insert(item.id)
            // The rebuilt card unfolds into place (cardEntity).
            cardSizes.unfolding.insert(item.id)
            faceOnOpen(item)
        }
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index].showsAbstract = abstractOpenIDs.contains(item.id)
        }
        cardSizes.barItemID = item.id
        syncCardBar()
        if open, item.kind == .article { prepareRelations(for: item.id) }
        // Its surround made again, now it is the one chosen and open.
        if open { reload() }
        // Folded off its plane, a paper goes back to its plane's depth now
        // (see reload), not at the room's next rebuild.
        if !open, liftedCards[item.id] != nil { reload() }
    }

    /// One close for every door a panel offers — the title bar's ✕ and
    /// the spatial ✕ beside the pill: the desk ends if it was this
    /// document's, the panel goes, the card returns.
    private func closeReader(_ docID: String) {
        if relationShown?.from == docID {
            relationShown = nil
            model.litSelectionRelation = nil
        }
        model.readerSelectedWords[docID] = nil
        model.selectedConcepts[docID] = nil
        // Its pad's Connect and Scale end with it.
        model.connectedReadings.remove(docID)
        model.scalingReadings.remove(docID)
        // Its endnotes and pictures go with it.
        model.endnoteShelves[docID] = nil
        model.picturesShown.remove(docID)
        model.conceptShelves[docID]?.shown = false
        if model.transpointDocID == docID {
            model.transpointDocID = nil
        }
        if model.readingDeskDocID == docID {
            model.readingDeskDocID = nil
        }
        // The panel flies home first; the card returns as it lands,
        // and settles with a brief squeeze.
        readerPanels.closeAnimated(docID: docID) {
            model.openDocIDs.remove(docID)
            // Folded, it is upright again next time (19 Nov 2026) — said
            // once it has landed, so the flight home is never re-posed.
            model.panelPoses[docID] = nil
            // The reading's own lines go with it (the reading view no
            // longer clears them in the room — 16 Nov 2026).
            model.openDocCitations.removeValue(forKey: docID)
        }
    }

    /// A citation's record, opened in-situ where the card stands: the
    /// title, the authors and year, the abstract when the reference
    /// carried one — and Acquire, bottom centre, listing the work in
    /// the Mac's library as a book to download.
    private func openCitationCard(for item: EPUBMapItem) {
        let cardID = "cite-card:" + item.id
        let key = item.id.hasPrefix("cited:")
            ? String(item.id.dropFirst("cited:".count))
            : String(item.id.dropFirst("deep:".count))
        // The face's byline is "authors · year"; split them back.
        let parts = item.author.components(separatedBy: " \u{00B7} ")
        let author = parts.first ?? item.author
        let year = parts.count > 1 ? Int(parts.last ?? "") : nil
        let facts = citedFacts[item.id]
        let position = (item.position ?? SIMD3<Float>(0, 1.4, -1.0))
            + SIMD3<Float>(0, 0, 0.06)
        readerPanels.open(
            docID: cardID,
            at: position,
            view: AnyView(
                CitationCardPanel(citationKey: key,
                                  title: item.title,
                                  author: author,
                                  year: year,
                                  abstract: facts?.abstract,
                                  doi: facts?.doi) {
                    readerPanels.close(docID: cardID)
                }
                .environment(model)),
            onClose: { readerPanels.close(docID: cardID) })
    }

    private func handleArmTap(on entity: Entity) -> Bool {
        // A relation's panel: a pinch puts it and its line away.
        if relateLines.owns(entity) {
            relateLines.clear()
            return true
        }
        // A reading's ✕: closed on the first pinch.
        if let close = readerPanels.closeAction(for: entity) {
            close()
            return true
        }
        // A chit above a closed fist: what the fist carries.
        if let part = fistChooser.part(for: entity) {
            fistGrab.choose(part)
            return true
        }
        // A rung of the open Concepts ladder: picking one folds the
        // ladder and highlights every article carrying the concept.
        if let concept = conceptLadder.concept(for: entity) {
            conceptLadder.close()
            selectConcept(concept)
            return true
        }
        // The graph key's Edit chip: the data dialog, preset to the
        // tapped graph's side.
        var editNode: Entity? = entity
        while let current = editNode {
            if current.name.hasPrefix("graph.edit.") {
                UserDefaults.standard.set(
                    String(current.name.dropFirst("graph.edit.".count)),
                    forKey: "graphDataWall")
                openWindow(id: "graphdata")
                return true
            }
            editNode = current.parent
        }
        switch armMenu.chipID(for: entity) {
        case Self.showChipID:
            // The families unfold above the chip, and fold away —
            // taking any other standing menu with them.
            openOnly(showOpen ? nil : .show)
            return true
        case Self.showCitationsChipID:
            toggleAllCitations()
            foldLists()
            return true
        case Self.showDocumentsChipID:
            // The front EPUBs leave the room and come back; their
            // raised walls are Citations' business, not theirs.
            documentsShown.toggle()
            reload()
            foldLists()
            return true
        case Self.selectTopicsChipID:
            toggleSelect(.topics)
            foldLists()
            return true
        case Self.deselectAllChipID:
            // Every selection let go, with the same semantics a hand
            // deselecting each would have.
            for kind in SelectKind.allCases where selectKindStands(kind) {
                deselectKind(kind)
            }
            for index in items.indices { items[index].isSelected = false }
            deepParentIDs = []
            focusedConceptID = nil
            focusedConceptArticleIDs = []
            selectOpen = false
            updateSelectChips()
            updateStandingChips()
            reload()
            return true
        case Self.showAllChipID:
            // Every family into the room at once — and the list folds
            // behind it, as D's does for Select.
            showEverything()
            foldLists()
            return true
        case Self.conceptsChipID:
            toggleConcepts()
            foldLists()
            return true
        case Self.topicsChipID:
            toggleTopics()
            foldLists()
            return true
        // No chips stand for these since they left the arm (17 Sep
        // 2026) — a chosen card carries them itself. The acts keep
        // their place here, taking the whole selection, for the day a
        // word wants them back.
        case Self.pinChipID:
            let selected = items.filter { $0.kind == .article && $0.isSelected }
            guard !selected.isEmpty else { return true }
            for item in selected { model.togglePinned(item.id) }
            reload()
            updateStandingChips()
            return true
        case Self.setAsideChipID:
            let selected = items.filter { $0.kind == .article && $0.isSelected }
            guard !selected.isEmpty else { return true }
            for item in selected { model.toggleSetAside(item.id) }
            reload()
            updateStandingChips()
            return true
        case Self.graphsChipID:
            // Both walls together: the arm offers the family, not a side.
            setGraphsShown(!(timeflowLeftShown || timeflowRightShown))
            foldLists()
            return true
        case Self.timelinesChipID:
            // All three lanes together, for the same reason.
            setTimelinesShown(!timelinesStand)
            foldLists()
            return true
        case Self.onlyOverlapChipID:
            // The wall narrowed to the common ground, and back.
            onlyOverlap.toggle()
            armMenu.setChipActive(Self.onlyOverlapChipID, onlyOverlap)
            reload()
            foldLists()
            return true
        case Self.toolbarChipID:
            // The bar away altogether, or back (9 Nov 2026).
            model.toolbarHidden.toggle()
            armMenu.setChipTitle(Self.toolbarChipID, model.toolbarHidden ? "Show Toolbar" : "Hide Toolbar")
            syncVolumeBar()
            return true
        case Self.focusChipID:
            // Show only selected items and their direct connections.
            focusMode.toggle()
            armMenu.setChipTitle(Self.focusChipID, focusMode ? "Un-Focus" : "Focus")
            armMenu.setChipActive(Self.focusChipID, focusMode)
            reload()
            return true
        case Self.selectChipID:
            // The kinds unfold above the chip, and fold away — taking
            // any other standing menu with them.
            openOnly(selectOpen ? nil : .select)
            return true
        case Self.selectCitationsChipID:
            // A choice acts and folds the menu; the chosen chip stands
            // bright, and choosing it again lets its selection go.
            toggleSelect(.citations)
            foldLists()
            return true
        case Self.selectDocumentsChipID:
            toggleSelect(.documents)
            foldLists()
            return true
        case Self.selectConceptsChipID:
            toggleSelect(.concepts)
            foldLists()
            return true
        case Self.settingsChipID:
            openWindow(id: "settings")
            return true
        case Self.documentsChipID:
            openWindow(id: "library")
            return true
        case Self.introChipID:
            openIntroduction()
            return true
        case Self.alignChipID:
            // No chip stands for this at present — Frode had Align to
            // Room taken off the arm on 16 Sep. The act waits here.
            alignSpaceToRoom()
            closeWatchMenus()
            return true
        case Self.watchLayoutChipID:
            // Layout's options climb away from the arm, and fold away.
            openOnly(watchLayoutOpen ? nil : .layout)
            return true
        case LayoutFan.align.chipID, LayoutFan.distribute.chipID,
             LayoutFan.sort.chipID, LayoutFan.auto.chipID,
             LayoutFan.experimental.chipID:
            // A rung of Layout's ladder: its own commands fan along
            // the arm, and opening one folds whichever stood open.
            let fan = LayoutFan.allCases.first {
                $0.chipID == armMenu.chipID(for: entity)
            }
            openLayoutFan = openLayoutFan == fan ? nil : fan
            updateWatchChips()
            return true
        case Self.gatherChipID:
            gatherNodes()
            return true
        case Self.watchSavedChipID:
            openOnly(watchSavedOpen ? nil : .saved)
            // The views the Mac shared for this venue join the fan as
            // soon as the folder's copy is read.
            if watchSavedOpen { refreshSharedViews() }
            return true
        case Self.watchSaveNowChipID:
            // The arrangement kept in the first free slot; its chip
            // steps into Saved View's fan at once.
            saveCurrentView()
            return true
        case Self.watchUndoChipID:
            undoWatchArrangement()
            return true
        case Self.revealConceptsChipID:
            hiddenConceptIDs = []
            armMenu.setChipVisible(Self.revealConceptsChipID, false)
            reload()
            foldLists()
            return true
        default:
            // The right arm's two fans: a choice acts and folds the
            // fan away, per the arm menus' convention.
            guard let id = armMenu.chipID(for: entity) else { return false }
            if id.hasPrefix(Self.watchLayoutChipID + "."),
               let option = WatchLayoutOption(
                   rawValue: String(id.dropFirst(Self.watchLayoutChipID.count + 1))) {
                runWatchLayout(option)
                closeWatchMenus()
                return true
            }
            if let option = ExperimentalLayout.allCases.first(where: { Self.experimentalLayoutID($0) == id }) {
                runExperimentalLayout(option)
                closeWatchMenus()
                return true
            }
            let autoID = LayoutFan.auto.chipID
            if id.hasPrefix(autoID + "."),
               let option = WatchViewOption(
                   rawValue: String(id.dropFirst(autoID.count + 1))) {
                runWatchView(option)
                closeWatchMenus()
                return true
            }
            for slot in 1...Self.savedSlotCount where id == Self.savedViewSlotID(slot) {
                if let saved = loadSavedViews()["\(slot)"] {
                    recallSavedView(saved)
                }
                closeWatchMenus()
                return true
            }
            for slot in 1...Self.sharedSlotCount where id == Self.sharedViewSlotID(slot) {
                let names = sharedViews.keys.sorted()
                if slot <= names.count, let stored = sharedViews[names[slot - 1]] {
                    recallSharedView(stored)
                }
                closeWatchMenus()
                return true
            }
            return false
        }
    }

    /// The guide's standing document id — `AppModel.introGuideID`,
    /// written out because IntroGuide.swift is not in this target.
    private static let introGuideDocID = "origami-text-intro"

    /// Introduction: the book that explains the place, opened in the
    /// room like any other reading — it needs no card on the wall. The
    /// guide is written by the Mac's own exporter and travels with the
    /// library; until the headset holds it, the shelf opens instead so
    /// it can be brought over.
    private func openIntroduction() {
        guard let record = model.epubRecords.first(where: {
            $0.id == Self.introGuideDocID || $0.title == "Introducing Origami Text"
        }) else {
            openWindow(id: "library")
            return
        }
        // Asked for, from an arm chip: it comes to the reader.
        openReading(docID: record.id, title: record.title, toReader: true)
    }

    /// **The one way a reading is presented in this room**, whichever
    /// door it came through: a card's double-tap inside a journal, the
    /// shelf's list of individual EPUBs, a file handed to the app, or
    /// the Introduction. All of them land here, so "opened inside a
    /// journal" and "opened on its own" are the same act with the same
    /// panel, paper, chrome, pose and placement.
    ///
    /// They were separate call sites before, free to drift — and they
    /// had: a book opened from a file also made itself the Reading
    /// Desk, which swapped the room's glass for solid paper and swept
    /// every other panel away. That was the whole of the difference in
    /// appearance. The desk is now entered only by the panel's own
    /// toggle, which is what `VisionReaderView` already said it was.
    /// - Parameter toReader: whether the reading comes *to* the reader,
    ///   standing in front of them and facing them. A reading reached
    ///   for — a card's double-tap — opens where the card stood, which
    ///   is the point of reaching for it. A reading **asked for** comes
    ///   to the reader instead: it was chosen from a list, and the
    ///   reader has no idea where on the wall its card happens to be.
    ///   (A journal-less book's card can stand high on the wall, which
    ///   is how a single article opened above the reader's head.)
    private func openReading(docID: String, title: String,
                             toReader: Bool = false, unfolding: Bool = false) {
        // Opened to read: whatever lines the card was drawing go — the
        // reading starts clear (2 Nov 2026).
        if relationShown?.from == docID {
            relationShown = nil
            model.litSelectionRelation = nil
        }
        galleryOf = galleryOf == docID ? nil : galleryOf
        // Every reading opens in Horizontal — its pages side by side —
        // the foot bar's words still changing it once open (31 Oct
        // 2026). Transpoint keeps the flowing page it has just chosen.
        if model.transpointDocID != docID {
            readerModeRaw = "horizontal"
        }
        // Every reading opens in front of the reader's head, wherever
        // its card stands — a card high on the wall opened its page
        // above them. The card stays the reading's home: the close
        // flies it back there. (Without a head pose — the simulator —
        // the card's own place stands in, as before.)
        let head = faceTurner.headPose()
        let place = head != nil || toReader ? inFrontOfReader(head) : readingPlace(for: docID)
        if unfolding, readerModeRaw == "horizontal" { model.unfoldingDocIDs.insert(docID) }
        // Unfolded from a card (16 Nov 2026, Frode): straight ahead of the
        // reader, turned as the card it came from was turned.
        let facing = unfolding ? readerPanels.cardFacing(of: docID) ?? head.map { -$0.forward }
                               : head.map { -$0.forward }
        readerPanels.open(
            docID: docID,
            at: place,
            facing: facing,
            home: readingPlace(for: docID),
            unfoldingFrom: unfolding ? readingPlace(for: docID) : nil,
            // Horizontal folds its pages out after the panel has grown.
            unfoldsPages: unfolding && readerModeRaw == "horizontal",
            view: panelView(docID: docID, title: title),
            // Its endnotes, when asked for, above the page (16 Nov 2026).
            above: AnyView(VisionEndnoteStrip(docID: docID).environment(model)),
            // Its concepts, when asked for, under it.
            below: AnyView(VisionConceptShelf(docID: docID).environment(model)),
            onClose: { closeReader(docID) })
        model.openDocIDs.insert(docID)
    }

    // MARK: Transpoint

    /// Transpoint begun or ended — from a paper's verbs or the panel's
    /// title bar, both of which only set `model.transpointDocID`.
    ///
    /// Begun: the reading opens if it is not open, takes the native page
    /// (the publisher's own pages are a web view, whose passages cannot
    /// say where they stand), stands alone as on the Reading Desk, and
    /// its cited works rise behind it. Ended: they go, and the reading
    /// view and the room come back as they were.
    private func transpointChanged(from old: String?, to new: String?) {
        transpoint.clear()
        model.transpointGeometry.clear()
        model.transpointReport = [:]
        guard let docID = new else {
            if let before = modeBeforeTranspoint {
                modeBeforeTranspoint = nil
                readerModeRaw = before
            }
            if let old, model.readingDeskDocID == old {
                model.readingDeskDocID = nil
            }
            return
        }
        // The reading's own default is the publisher's pages, not this
        // view's "scroll" — so read what the reading will really show.
        let shown = UserDefaults.standard.string(forKey: "visionReaderMode") ?? "faithful"
        if shown != "scroll" && shown != "outline" {
            modeBeforeTranspoint = modeBeforeTranspoint ?? shown
            readerModeRaw = "scroll"
        }
        if !model.openDocIDs.contains(docID) {
            openReading(docID: docID, title: readingTitle(for: docID))
        }
        model.readingDeskDocID = docID
        guard let doc = model.document(docID) else { return }
        let works = Transpoint.works(citedBy: doc, records: model.epubRecords) {
            model.document($0)
        }
        // Every citation on stage — the page's, and its sources' among
        // themselves and back to it.
        let links = Transpoint.links(page: docID, works: works,
                                     records: model.epubRecords) {
            model.document($0)
        }
        model.transpointReport = Transpoint.reporting(links)
        let geometry = model.transpointGeometry
        let figures = model.figureGeometry
        let panels = readerPanels
        transpoint.show(
            docID: docID, works: works, links: links,
            lookup: TranspointLayer.Lookup(
                // Open is a panel standing in the room; a hidden one
                // counts as closed.
                root: { id in panels.root(of: id).flatMap { $0.isEnabled ? $0 : nil } },
                pageWidth: { panels.pageWidthInMetres(of: $0) },
                pageSize: { figures.size(ofPage: $0) },
                paragraphFrame: { geometry.frame(document: $0, paragraph: $1) }),
            card: { work in
                AnyView(TranspointCard(work: work) { section in
                    openTranspointWork(work, at: section)
                }
                .environment(model))
            })
    }

    /// A cited work opened from its Transpoint card: a library book as a
    /// reading standing just in front of its card, at the section tapped;
    /// a work the library lacks as its record card, Acquire and all.
    private func openTranspointWork(_ work: TranspointWork, at section: String?) {
        guard let origin = model.transpointDocID else { return }
        let normal = readerPanels.pageNormal(of: origin) ?? SIMD3<Float>(0, 0, 1)
        let place = (transpoint.worldPosition(of: work.id)
                     ?? readerPanels.worldPosition(of: origin)
                     ?? SIMD3<Float>(0, 1.4, -1.0) + spaceShift)
            + normal * 0.12
        guard let recordID = work.recordID else {
            let cardID = "cite-card:" + work.id
            readerPanels.open(
                docID: cardID, at: place, facing: normal,
                view: AnyView(
                    CitationCardPanel(citationKey: work.citationKey ?? work.id,
                                      title: work.title, author: work.authors,
                                      year: work.year, abstract: work.abstract,
                                      doi: work.doi) {
                        readerPanels.close(docID: cardID)
                    }
                    .environment(model)),
                onClose: { readerPanels.close(docID: cardID) })
            return
        }
        if let section { model.readerJump[recordID] = section }
        readerPanels.open(
            docID: recordID, at: place, facing: normal,
            home: readingPlace(for: recordID),
            view: panelView(docID: recordID, title: work.title),
            onClose: { closeReader(recordID) })
        model.openDocIDs.insert(recordID)
    }

    /// In front of the reader: a comfortable reading distance along
    /// their own heading, and a little below their eyes — a page in the
    /// hands is never at the exact height of the gaze.
    ///
    /// Where world tracking offers no pose (the simulator, or tracking
    /// not yet running) the space's own front stands in, which is where
    /// the reader was when the space opened.
    private func inFrontOfReader(
        _ head: (position: SIMD3<Float>, forward: SIMD3<Float>)?
    ) -> SIMD3<Float> {
        guard let head else { return SIMD3<Float>(0, 1.4, -1.0) + spaceShift }
        // Straight ahead along the heading alone (16 Nov 2026, Frode): the
        // head's tilt no longer carries the page off to one side.
        var ahead = SIMD3<Float>(head.forward.x, 0, head.forward.z)
        ahead = simd_length(ahead) > 1e-4 ? simd_normalize(ahead) : SIMD3<Float>(0, 0, -1)
        return head.position + ahead * 0.85 + SIMD3<Float>(0, -0.12, 0)
    }

    /// The panel a reading wears, built the one way.
    private func panelView(docID: String, title: String) -> AnyView {
        AnyView(
            MapReaderPanel(docID: docID, title: title) {
                closeReader(docID)
            }
            .environment(model))
    }

    /// The reading's name, from the shelf or from the index.
    private func readingTitle(for docID: String) -> String {
        model.record(forDocID: docID)?.title
            ?? model.document(docID)?.title ?? ""
    }

    /// The reading view changed — Horizontal asked for, or left. Every
    /// open panel is measured afresh, because an attachment keeps the
    /// size it was made at: without this, choosing Horizontal in a
    /// panel that opened on Scrolling squeezed the columns into one
    /// page's width instead of standing them across the room.
    private func remeasureOpenReadings() {
        for docID in model.openDocIDs {
            readerPanels.remeasure(
                docID: docID,
                view: panelView(docID: docID, title: readingTitle(for: docID)))
        }
    }

    /// A 3D figure pinched out of a page: the model stands in the room
    /// beside the reading it came from, at the size the document states,
    /// with the document's facts on a panel at its right. The page keeps
    /// its poster — the writer's chosen view of the object stays where
    /// it was written, and the model is a second thing, in space.
    /// The pull, as the hand makes it.
    ///
    /// The object waits behind its own picture — measured, not guessed:
    /// the reading reports where it laid that picture out, and the page
    /// reports how many metres wide it really is, so the two together
    /// give the picture's place in the room. Then the hand's own travel
    /// in three dimensions carries the object from there, and how far it
    /// has come *along the page's normal* is how far through the paper
    /// it is — which is what fades it up.
    ///
    /// The request is not cleared here: the hand goes on moving, and
    /// each change draws the object further. Letting go settles it.
    private func pullModel() {
        guard let pull = model.modelPull else { return }
        guard let doc = model.document(pull.docID),
              let paragraph = doc.body?.first(where: { $0.id == pull.paragraphID }),
              let figure = LiquidDoc.modelReference(in: paragraph.text),
              figure.isNativelyRenderable else { return }
        let url = doc.fileURL.appendingPathComponent(figure.path)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let id = Self.spatialModelID(pull.docID, pull.paragraphID)

        // The picture's own place on the page, and the object waiting
        // behind it.
        let picture = pictureOnPage(pull) ?? SIMD3<Float>(0, Self.pullFromTop, 0)
        spatialModels.open(
            id: id, url: url, figure: figure,
            behind: placeOnPage(pull.docID,
                                picture - SIMD3<Float>(0, 0, Self.modelHidesBehind)),
            facts: AnyView(
                VisionModelFactsPanel(figure: figure, modelURL: url) {
                    returnModel(paragraphID: pull.paragraphID, docID: pull.docID)
                }))

        // The hand's travel in metres, by the page's own measure — and
        // every offset in the page's own space, so the pull is the same
        // act whether the page stands, leans like a drafting board, or
        // lies flat on the table.
        let metresPerPoint = pageMetresPerPoint(pull.docID)
        let across = SIMD2<Float>(Float(pull.travel.width),
                                  Float(-pull.travel.height)) * metresPerPoint
        // How far it has been drawn out: nothing at the pinch, through
        // the paper as the hand goes, out to a comfortable reach.
        let outward = min(simd_length(across) * 2.2,
                          Self.modelReach + Self.modelHidesBehind)
        let place = placeOnPage(pull.docID, SIMD3<Float>(
            picture.x + across.x,
            picture.y + across.y,
            outward - Self.modelHidesBehind))
        // 0 while it is still behind the picture, 1 as it reaches the
        // paper's own plane.
        let crossing = outward / Self.modelHidesBehind

        if pull.released {
            model.modelPull = nil
            if crossing > 0.5 {
                model.standingModels.insert(pull.paragraphID)
            }
            spatialModels.settle(id: id, at: place, crossing: crossing) { [self] in
                model.standingModels.remove(pull.paragraphID)
            }
        } else {
            spatialModels.draw(id: id, to: place, crossing: crossing)
        }
    }

    /// How many metres one of the page's points is: the attachment's
    /// real width divided by the width the reading laid out. Measured,
    /// so a 640-point page and a 3900-point Horizontal spread each
    /// answer for themselves — no assumed points-per-metre anywhere.
    private func pageMetresPerPoint(_ docID: String) -> Float {
        guard let metres = readerPanels.pageWidthInMetres(of: docID),
              let size = model.figureGeometry.size(ofPage: docID),
              size.width > 1 else { return 1 / Self.pagePointsPerMetre }
        return metres / Float(size.width)
    }

    /// A picture touched to bring its object home.
    private func returnModel(paragraphID: String, docID: String) {
        spatialModels.retract(id: Self.spatialModelID(docID, paragraphID)) { [self] in
            model.standingModels.remove(paragraphID)
        }
    }

    private static func spatialModelID(_ docID: String, _ paragraphID: String) -> String {
        "model:\(docID)#\(paragraphID)"
    }

    /// The picture's centre in the page's own space, measured. Nil when
    /// the reading has not reported it — a figure scrolled off, a page
    /// not yet laid out — and the caller then falls back to the place
    /// every object used to come from.
    private func pictureOnPage(_ pull: VisionModel.ModelPull) -> SIMD3<Float>? {
        guard let metres = readerPanels.pageWidthInMetres(of: pull.docID) else { return nil }
        return model.figureGeometry.figureCentreOnPage(
            figure: pull.paragraphID, page: pull.docID, pageMetres: metres)
    }

    /// Where the model waits before the pull: at the picture that
    /// stands for it, and *behind* the page, so the paper hides it
    /// until the hand draws it through.
    private func behindThePagePlace(for pull: VisionModel.ModelPull) -> SIMD3<Float> {
        placeOnPage(pull.docID,
                    SIMD3<Float>(0, Self.pullFromTop, -Self.modelHidesBehind))
    }

    /// Where a model being pulled out stands: **out of its page**,
    /// toward the reader, and then wherever the hand has carried it.
    ///
    /// Every offset here is in the **page's own space**, not the room's.
    /// That is the whole of it: "out of the page" is the page's own
    /// normal, which only points at the reader while the page stands
    /// upright. Posed as a drafting board it leans, and laid flat on the
    /// table it points at the ceiling — so the old world-axis offsets
    /// slid the model *along* a flat page and 22 cm *through* the table,
    /// which is why a model lifted from a flat or tilted reading never
    /// came off it.
    ///
    /// The hand's travel is page-space too, and rightly: the hand drags
    /// across the page's surface. The page renders at roughly 1360
    /// points to the metre (the figure `ReaderPanels` works in), so the
    /// same measure turns the drag into room distance.
    private func pulledModelPlace(for pull: VisionModel.ModelPull) -> SIMD3<Float> {
        let across = SIMD2<Float>(Float(pull.travel.width),
                                  Float(-pull.travel.height)) / Self.pagePointsPerMetre
        // How far out of the page the hand has drawn it. This follows
        // the pull's own length rather than jumping to arm's length the
        // moment the threshold is crossed: the object is behind the
        // picture, and the hand draws it out as far as the hand goes.
        // A double-tap has no travel at all, so it takes the resting
        // distance and the animation carries it there.
        let drawn = simd_length(across)
        let out = drawn < 0.005
            ? Self.modelRestDistance
            : min(max(drawn * 2.2, 0.03), Self.modelReach)
        return placeOnPage(pull.docID, SIMD3<Float>(
            across.x, Self.pullFromTop + across.y, out))
    }

    /// How far below the page's top edge a lifted figure sits, in the
    /// page's own space — over the words rather than above them. The
    /// panel is 800pt tall, so its top edge is about 0.30 m up.
    private static let pullFromTop: Float = 0.30 - 0.22

    /// An attachment renders at roughly this many points to the metre,
    /// so it is what turns a drag across the page into room distance.
    private static let pagePointsPerMetre: Float = 1360

    /// Where a model rests when it was asked for rather than drawn out
    /// by hand, and the furthest a hand draws one.
    private static let modelRestDistance: Float = 0.3
    private static let modelReach: Float = 0.45

    /// How far behind the page the model waits before it is drawn out.
    ///
    /// **Behind**, so the page hides it: the object was always there,
    /// behind the picture that stands for it, and the pull draws it
    /// through. Starting it in front of the page instead is what made
    /// it flash into existence.
    private static let modelHidesBehind: Float = 0.14

    /// A point in a reading's own space, in the room's terms — so the
    /// page's pose (standing, tilted, flat) carries the figure with it.
    /// With no panel to ask, the room's axes are all there is.
    private func placeOnPage(_ docID: String,
                             _ pageSpace: SIMD3<Float>) -> SIMD3<Float> {
        readerPanels.worldPoint(of: docID, inPageSpace: pageSpace)
            ?? SIMD3<Float>(0, 1.4, -1.0) + spaceShift + pageSpace
    }

    /// Where a reading stands: just in front of its own card when the
    /// book has one on the wall — a journal's article, and now any book
    /// on the shelf, since every book belongs to some room — and in
    /// front of the reader when it has none.
    private func readingPlace(for docID: String) -> SIMD3<Float> {
        if let card = items.first(where: { $0.id == docID })?.position {
            return card + SIMD3<Float>(0, 0, 0.06)
        }
        return SIMD3<Float>(0, 1.4, -1.0) + spaceShift
    }

    /// A reading asked for from outside the room — the shelf, a file,
    /// a link — presented exactly as a card's double-tap presents one.
    private func openRequestedReading() {
        guard let docID = model.roomReadingRequest else { return }
        model.roomReadingRequest = nil
        let title = model.record(forDocID: docID)?.title
            ?? model.document(docID)?.title ?? ""
        // Chosen from the shelf, or handed to the app as a file: the
        // reader never saw a card for it, so it comes to them.
        openReading(docID: docID, title: title, toReader: true)
    }

    /// Every menu folded away — after a choice has acted.
    private func closeWatchMenus() {
        openOnly(nil)
    }

    /// The chits that unfold sub-items. Auto is not among them: it
    /// stands INSIDE Layout's ladder, so it folds with its parent
    /// rather than against it.
    private enum ArmFold { case select, show, layout, saved }

    /// One menu at a time, across both arms: opening a chit's
    /// sub-items folds whatever else stood open. Two lists standing at
    /// once crowded the room, and either could be a dozen chips long.
    /// A choice taken inside Show or Select folds the list it came
    /// from: the act is done, and the arm goes back to its four words
    /// rather than leaving a column of options standing in the air.
    /// Opening the same word again brings the list back.
    private func foldLists() {
        openOnly(nil)
    }

    private func openOnly(_ fold: ArmFold?) {
        selectOpen = fold == .select
        showOpen = fold == .show
        watchLayoutOpen = fold == .layout
        watchSavedOpen = fold == .saved
        // Auto lives in Layout's ladder: it cannot stand without it.
        if fold != .layout { openLayoutFan = nil }
        updateSelectChips()
        updateShowChips()
        updateWatchChips()
    }

    /// Gather: the spread drawn in, and then the whole group carried to
    /// the reader — its centre at eye height, a step and a half in
    /// front of wherever they are turned. The one command for a room
    /// that has been walked away from: whatever the cards are doing and
    /// wherever they have got to, Gather brings them back to the face.
    /// Pinching again draws them in further; Undo View gives back the
    /// last Gather whole — the tightening and the carry together.
    private func gatherNodes() {
        tightenSpread()
        bringGroupToReader()
    }

    /// How far in front of the eyes the gathered group's centre stands.
    /// Near enough to read a title, far enough that a wall of sixty
    /// papers is seen whole.
    private static let gatherDistance: Float = 1.4

    /// The centre of the document group brought to the reader's eyes.
    /// A translation and nothing else: the arrangement, and every
    /// card's place within it, stands exactly as it was — including
    /// each card's own depth, so a time-spread keeps its years.
    private func bringGroupToReader() {
        let cards = items.filter {
            $0.kind == .article && !$0.isAside && !$0.isGhost
                && $0.position != nil && liftedCards[$0.id] == nil
        }
        let positions = cards.compactMap(\.position)
        guard !positions.isEmpty else {
            flashGatherChip("Nothing to Gather")
            return
        }
        let centre = positions.reduce(SIMD3<Float>.zero, +) / Float(positions.count)
        guard let head = faceTurner.headPose() else {
            // No head pose — the simulator, or tracking not yet running.
            // The corridor's walking height stands in for the eyes, and
            // the group keeps its ground plan.
            carrySpace(SIMD3<Float>(0, CitedSpace.walkHeight - centre.y, 0))
            return
        }
        let target = head.position + head.forward * Self.gatherDistance
        carrySpace(target - centre)
    }

    /// Arrange in Front (11 Nov 2026, Frode): everything in the room
    /// brought before the reader, starting 1 m in front of their face.
    ///
    /// The room is measured by its bulk — the papers, labels and snippets
    /// standing, not the ghosts, lifted cards or the citations' corridor,
    /// and with the nearest and farthest twentieth set aside — so one
    /// stray node beside the reader, or one left far off, cannot hold the
    /// rest where it is. The whole space is carried so that bulk's nearest
    /// stands 1 m ahead along the reader's gaze, centred across it, its
    /// middle at their eyes. Where it then still reaches further than a
    /// room can be seen whole — deeper than 3 m, wider than 3.6 m, taller
    /// than 1.6 m — it is drawn in along that axis alone, and any node left
    /// outside (a stray, one behind the reader) is brought to the edge of
    /// that box; cards on one plane made to overlap are eased apart. Undo
    /// View gives back the carry and the places together.
    ///
    /// Re-Center (15 Nov 2026, Frode) is its first step alone (`fit` off):
    /// the space carried whole, nothing drawn in, time's planes kept, the
    /// bulk's nearest 70 cm ahead — the room close before the reader.
    private func arrangeInFront(fit: Bool = true) {
        let pose = faceTurner.headPose()
        // No head pose (the simulator): the reader at the room's origin,
        // eyes at walking height, looking into the room.
        let eye = pose?.position ?? SIMD3<Float>(0, CitedSpace.walkHeight, 0)
        let forward = pose?.forward ?? SIMD3<Float>(0, 0, -1)
        let right = SIMD3<Float>(-forward.z, 0, forward.x)
        let eyeHeight = min(max(eye.y, 1.2), 1.8)
        let nearest: Float = fit ? 1.0 : 0.7
        let deepest: Float = 3.0, widest: Float = 3.6, tallest: Float = 1.6

        let nodes = items.filter {
            !$0.isAside && !$0.isGhost && $0.position != nil && liftedCards[$0.id] == nil
                && labelStuck[$0.id] == nil && $0.kind != .cited && $0.kind != .citedDeep
        }
        guard !nodes.isEmpty else { return }
        func local(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let d = p - eye
            return SIMD3<Float>(simd_dot(d, forward), simd_dot(d, right), p.y)
        }
        func world(_ l: SIMD3<Float>) -> SIMD3<Float> {
            SIMD3<Float>(eye.x, 0, eye.z) + forward * l.x + right * l.y + SIMD3<Float>(0, l.z, 0)
        }
        /// The bulk's extent along one axis: the nearest and farthest
        /// twentieth left out once there are enough nodes to spare them.
        func span(_ values: [Float]) -> ClosedRange<Float> {
            let sorted = values.sorted()
            let trim = sorted.count >= 20 ? sorted.count / 20 : 0
            return sorted[trim]...sorted[sorted.count - 1 - trim]
        }
        let before = nodes.map { local($0.position!) }
        let ahead = span(before.map(\.x)), side = span(before.map(\.y)), up = span(before.map(\.z))

        let snapshot = Dictionary(uniqueKeysWithValues: items.compactMap { item in
            item.position.map { (item.id, $0) }
        })
        let wasTimeFree = isTimeFree
        // 1. The carry: the whole space, the corridor and ghosts with it.
        let delta = forward * (nearest - ahead.lowerBound)
            - right * ((side.lowerBound + side.upperBound) / 2)
            + SIMD3<Float>(0, eyeHeight - (up.lowerBound + up.upperBound) / 2, 0)
        commitSpaceShift(delta)
        guard fit else {
            // Re-Center: the carry alone, which Undo View gives back.
            watchUndo = snapshot
            watchUndoShift = delta
            watchUndoTimeFree = nil
            reload()
            updateWatchChips()
            return
        }

        // 2. The fit: each axis drawn in only if it reaches too far, then
        // every node held inside the box.
        let depthScale = min(1, deepest / max(ahead.upperBound - ahead.lowerBound, 1e-3))
        let widthScale = min(1, widest / max(side.upperBound - side.lowerBound, 1e-3))
        let heightScale = min(1, tallest / max(up.upperBound - up.lowerBound, 1e-3))
        let low = max(0.3, eyeHeight - tallest / 2), high = min(2.5, eyeHeight + tallest / 2)
        var at: [String: SIMD3<Float>] = [:]
        for node in nodes {
            guard let index = items.firstIndex(where: { $0.id == node.id }),
                  let position = items[index].position else { continue }
            let l = local(position)
            var fitted = SIMD3<Float>(nearest + (l.x - nearest) * depthScale,
                                      l.y * widthScale,
                                      eyeHeight + (l.z - eyeHeight) * heightScale)
            fitted.x = min(max(fitted.x, nearest), nearest + deepest)
            fitted.y = min(max(fitted.y, -widest / 2), widest / 2)
            fitted.z = min(max(fitted.z, low), high)
            let target = world(fitted)
            if simd_distance(target, position) > 0.005 { at[node.id] = target }
        }
        // Drawn in, cards on one plane may now overlap: eased apart
        // sideways or up and down, whichever frees them soonest.
        if !at.isEmpty {
            var placedNow = Dictionary(uniqueKeysWithValues: nodes.compactMap { node in
                (at[node.id] ?? items.first(where: { $0.id == node.id })?.position).map { (node.id, $0) }
            })
            let ids = Array(placedNow.keys)
            let size = Dictionary(uniqueKeysWithValues: ids.map { ($0, cardSizes.shown[$0] ?? SIMD2<Float>(0.14, 0.06)) })
            for _ in 0..<40 {
                var moved = false
                for i in ids.indices {
                    for j in (i + 1)..<ids.count {
                        let a = ids[i], b = ids[j]
                        let d = placedNow[b]! - placedNow[a]!
                        guard abs(simd_dot(d, forward)) < 0.05 else { continue }
                        let across = simd_dot(d, right)
                        let need = (size[a]! + size[b]!) / 2 + SIMD2<Float>(repeating: 0.01)
                        let over = need - SIMD2<Float>(abs(across), abs(d.y))
                        guard over.x > 0, over.y > 0 else { continue }
                        let shove = over.x < over.y
                            ? right * ((across >= 0 ? 1 : -1) * over.x / 2)
                            : SIMD3<Float>(0, (d.y >= 0 ? 1 : -1) * over.y / 2, 0)
                        placedNow[a]! -= shove
                        placedNow[b]! += shove
                        at[a] = placedNow[a]
                        at[b] = placedNow[b]
                        moved = true
                    }
                }
                if !moved { break }
            }
        }
        if !at.isEmpty {
            var moved: [EPUBMapItem] = []
            for index in items.indices {
                guard let target = at[items[index].id] else { continue }
                items[index].position = target
                moved.append(items[index])
            }
            // The places are now the room's own, free of time's planes,
            // as any arrangement's are.
            setTimeFree(true)
            keepPlacements(of: moved)
        }
        // Undo View: the carry first, then every place as it stood.
        watchUndo = snapshot
        watchUndoShift = delta
        watchUndoTimeFree = at.isEmpty ? nil : wasTimeFree
        reload()
        updateWatchChips()
    }

    /// One carry of the whole space, remembered so Undo View can give
    /// it back — the last one, as with every other arrangement here:
    /// one step home, not a history.
    private func carrySpace(_ delta: SIMD3<Float>) {
        guard delta != .zero else { return }
        watchUndoShift = delta
        commitSpaceShift(delta)
        reload()
        updateWatchChips()
    }

    /// The chip says what it could not do, then takes its name back.
    private func flashGatherChip(_ message: String) {
        armMenu.setChipTitle(Self.gatherChipID, message)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            armMenu.setChipTitle(Self.gatherChipID, "Gather")
        }
    }

    /// Every standing card steps toward the middle of the spread, never
    /// tighter than the Wall would stand them.
    private func tightenSpread() {
        let cards = items.filter {
            $0.kind == .article && !$0.isAside && !$0.isGhost
                && $0.position != nil && liftedCards[$0.id] == nil
        }
        guard cards.count > 1 else { return }
        let xs = cards.compactMap { $0.position?.x }
        let ys = cards.compactMap { $0.position?.y }
        let center = SIMD2<Float>(xs.reduce(0, +) / Float(xs.count),
                                  ys.reduce(0, +) / Float(ys.count))
        // Never tighter than the Wall would stand them: 5 cm of air is
        // the floor for every automatic arrangement, this one too. A
        // spread already at that measure has nowhere left to go.
        let spanX = (xs.max() ?? 0) - (xs.min() ?? 0)
        let spanY = (ys.max() ?? 0) - (ys.min() ?? 0)
        let columns = max(1, Int((Float(cards.count) * Self.pitchAspect)
            .squareRoot().rounded()))
        let rows = (cards.count + columns - 1) / columns
        let tightest = max(
            spanX > 1e-4 ? Float(columns - 1) * Self.columnPitch / spanX : 0,
            spanY > 1e-4 ? Float(rows - 1) * Self.rowPitch / spanY : 0)
        let factor = max(0.8, tightest)
        guard factor < 1 else { return }
        var xy: [String: SIMD2<Float>] = [:]
        for card in cards {
            guard let position = card.position else { continue }
            xy[card.id] = center + (SIMD2(position.x, position.y) - center) * factor
        }
        applyWatchPositions(xy)
    }

    /// Every standing article's citation wall rises at once — or,
    /// standing, every wall retires. The arm's Show and the toolbar
    /// share this one toggle.
    private func toggleAllCitations() {
        if raisedArticleIDs.isEmpty {
            raisedArticleIDs = Set(items.filter {
                $0.kind == .article && !$0.isAside && !$0.isGhost
            }.map(\.id))
        } else {
            raisedArticleIDs = []
            deepParentIDs = []
        }
        reload()
        updateShowChips()
    }

    /// The concept space in and out; arriving concepts arrive SELECTED
    /// — one pinch-drag moves the whole family.
    private func toggleConcepts() {
        if conceptSpaceMode {
            conceptSpaceMode = false
            // The concepts leave, and any concept Focus with them.
            focusedConceptID = nil
            focusedConceptArticleIDs = []
            updateSankey()
            reload()
        } else {
            conceptLadder.close()
            conceptSpaceMode = true
            updateSankey()
            reload()
            for index in items.indices
            where items[index].kind == .concept
                && !items[index].id.hasPrefix("topic:")
                && !items[index].id.hasPrefix("float:") {
                items[index].isSelected = true
            }
        }
        armMenu.setChipActive(Self.conceptsChipID, conceptSpaceMode)
        updateShowChips()
    }

    /// The topic magnets stand or leave; arriving, they arrive
    /// selected, so one pinch-drag moves the whole row.
    private func toggleTopics() {
        topicSpaceMode.toggle()
        armMenu.setChipActive(Self.topicsChipID, topicSpaceMode)
        reload()
        if topicSpaceMode {
            for index in items.indices
            where items[index].id.hasPrefix("topic:") {
                items[index].isSelected = true
            }
        }
        updateShowChips()
    }

    /// Whether any of the floor's three lanes stands.
    private var timelinesStand: Bool {
        floorShowRaw != FloorShow.nothing.rawValue
            || floorShowMiddleRaw != FloorShow.nothing.rawValue
            || floorShowRightRaw != FloorShow.nothing.rawValue
    }

    /// Both graph walls at once — the family, not a side. Turning them
    /// away remembers nothing to restore: both come back together.
    private func setGraphsShown(_ shown: Bool) {
        timeflowLeftShown = shown
        timeflowRightShown = shown
        updateSankey()
        updateShowChips()
    }

    /// All three floor lanes at once. Going away, each lane's theme is
    /// remembered, so coming back restores what stood rather than
    /// imposing one history on all three.
    private func setTimelinesShown(_ shown: Bool) {
        if shown {
            if floorShowRaw == FloorShow.nothing.rawValue {
                floorShowRaw = floorShowLastRaw == FloorShow.nothing.rawValue
                    ? FloorShow.world.rawValue : floorShowLastRaw
            }
            if floorShowMiddleRaw == FloorShow.nothing.rawValue {
                floorShowMiddleRaw = floorShowMiddleLastRaw == FloorShow.nothing.rawValue
                    ? FloorShow.hypertext.rawValue : floorShowMiddleLastRaw
            }
            if floorShowRightRaw == FloorShow.nothing.rawValue {
                floorShowRightRaw = floorShowRightLastRaw == FloorShow.nothing.rawValue
                    ? FloorShow.computing.rawValue : floorShowRightLastRaw
            }
        } else {
            if floorShowRaw != FloorShow.nothing.rawValue { floorShowLastRaw = floorShowRaw }
            if floorShowMiddleRaw != FloorShow.nothing.rawValue {
                floorShowMiddleLastRaw = floorShowMiddleRaw
            }
            if floorShowRightRaw != FloorShow.nothing.rawValue {
                floorShowRightLastRaw = floorShowRightRaw
            }
            floorShowRaw = FloorShow.nothing.rawValue
            floorShowMiddleRaw = FloorShow.nothing.rawValue
            floorShowRightRaw = FloorShow.nothing.rawValue
        }
        updateShowChips()
    }

    /// A — every family into the room at once: the front EPUBs, their
    /// citation walls, the magnets, the floor's lanes, both graph
    /// walls, the concept row. The one command that makes the room
    /// whole again after any amount of hiding.
    private func showEverything() {
        documentsShown = true
        if !topicSpaceMode { toggleTopics() }
        if !conceptSpaceMode { toggleConcepts() }
        if raisedArticleIDs.isEmpty { toggleAllCitations() }
        setGraphsShown(true)
        setTimelinesShown(true)
        showOpen = false
        reload()
        updateShowChips()
    }

    /// Show's families shown while the chip stands open, each wearing
    /// its live standing — bright while its family is in the room.
    private func updateShowChips() {
        for id in [Self.showCitationsChipID, Self.showDocumentsChipID,
                   Self.topicsChipID, Self.timelinesChipID,
                   Self.graphsChipID, Self.conceptsChipID] {
            armMenu.setChipVisible(id, showOpen)
        }
        // Show brightens for what it offers now: the floor's timelines
        // and the graph walls.
        armMenu.setChipActive(Self.showChipID,
                              showOpen || timelinesStand
                                || timeflowLeftShown || timeflowRightShown)
        armMenu.setChipActive(Self.showCitationsChipID, !raisedArticleIDs.isEmpty)
        armMenu.setChipActive(Self.showDocumentsChipID, documentsShown)
        armMenu.setChipActive(Self.timelinesChipID, timelinesStand)
        armMenu.setChipActive(Self.graphsChipID,
                              timeflowLeftShown || timeflowRightShown)
        // Only Overlap keeps its own reason to stand: common ground.
        armMenu.setChipVisible(Self.onlyOverlapChipID,
                               showOpen && (sharedCitedStanding || onlyOverlap))
        armMenu.setChipActive(Self.onlyOverlapChipID, onlyOverlap)
        // Reveal All Concepts hangs off Concepts, which hangs off
        // Show: folding Show takes it too, rather than leaving it
        // stranded in the air. A long-pinch asks for it again.
        if !showOpen { armMenu.setChipVisible(Self.revealConceptsChipID, false) }
    }


    // MARK: - Saved views: save and recall whole arrangements

    private var savedViewsKey: String {
        "mapSavedViews:\(model.openJournalVenue ?? "")"
    }

    private func loadSavedViews() -> [String: [String: SIMD3<Float>]] {
        guard let data = UserDefaults.standard.data(forKey: savedViewsKey),
              let views = try? JSONDecoder()
                  .decode([String: [String: SIMD3<Float>]].self, from: data)
        else { return [:] }
        return views
    }

    private func persistSavedViews() {
        guard let data = try? JSONEncoder().encode(savedViews) else { return }
        UserDefaults.standard.set(data, forKey: savedViewsKey)
    }

    /// Save View: the sculpture — the standing articles' places and the
    /// loose concepts' (18 Nov 2026, Frode), space-relative — into the
    /// first free slot (the last slot rewrites once all are full). What
    /// stands in a frame or on a panel is the room's context, a room
    /// layout's, not the View's.
    private func saveCurrentView() {
        savedViews = loadSavedViews()
        let frames = RoomFrames.shared
        let positions = Dictionary(uniqueKeysWithValues: items.compactMap {
            item -> (String, SIMD3<Float>)? in
            guard !item.isAside, !item.isGhost, let position = item.position else { return nil }
            let sculpture = item.kind == .article
                || (Self.isConceptPill(item) && !frames.standsInFrame(item.id))
            guard sculpture else { return nil }
            return (item.id, position - spaceShift)
        })
        guard !positions.isEmpty else { return }
        let slot = (1...Self.savedSlotCount).first { savedViews["\($0)"] == nil }
            ?? Self.savedSlotCount
        savedViews["\(slot)"] = positions
        persistSavedViews()
        updateWatchChips()
    }

    /// A slot recalled: every remembered card returns to its saved
    /// place, and Undo View remembers the moment before.
    private func recallSavedView(_ saved: [String: SIMD3<Float>]) {
        var snapshot: [String: SIMD3<Float>] = [:]
        var moved: [EPUBMapItem] = []
        for index in items.indices {
            guard let stored = saved[items[index].id],
                  // A concept now in a frame or on a panel stays there: the
                  // View is the sculpture's, not the context's.
                  !RoomFrames.shared.standsInFrame(items[index].id),
                  let current = items[index].position else { continue }
            snapshot[items[index].id] = current
            items[index].position = stored + spaceShift
            moved.append(items[index])
        }
        guard !moved.isEmpty else { return }
        watchUndo = snapshot
        watchUndoShift = nil
        keepPlacements(of: moved)
        reload()
        updateWatchChips()
    }

    /// The Mac's shared views for the open venue, read from the
    /// community folder's `_map-views.json` through a coordinated read,
    /// off the main actor; each shared chip then wears its view's name.
    private func refreshSharedViews() {
        guard let venue = model.openJournalVenue else {
            sharedViews = [:]
            updateWatchChips()
            return
        }
        let folder = model.index.folderURL
        Task {
            let file = await Task.detached {
                EPUBMapViews.sharedCoordinated(community: folder)
            }.value
            // The room moved on to another journal meanwhile.
            guard model.openJournalVenue == venue else { return }
            let views = file.venues[venue] ?? [:]
            let names = views.keys.sorted()
            if names != sharedViews.keys.sorted() {
                for (index, name) in names.prefix(Self.sharedSlotCount).enumerated() {
                    armMenu.setChipTitle(Self.sharedViewSlotID(index + 1), name)
                }
            }
            sharedViews = views
            updateWatchChips()
        }
    }

    /// A shared view recalled as a local slot is: the file speaks in
    /// book folders (EPUBRecord.folder, never record.id) and the shared
    /// layout's meters — the same x and y the room adopts from
    /// origami-map-layout.json — so each standing paper takes its X/Y
    /// and keeps its own depth, which the year reclaims regardless.
    private func recallSharedView(_ stored: [String: EPUBMapSharedLayout.Point]) {
        let folderByID = sharedKeyByID
        var saved: [String: SIMD3<Float>] = [:]
        for item in items where item.kind == .article && !item.isAside && !item.isGhost {
            guard let folder = folderByID[item.id], let point = stored[folder],
                  let current = item.position else { continue }
            // recallSavedView adds the carried shift back, so the room
            // lands on the layout's own meters, as adoption does.
            saved[item.id] = SIMD3<Float>(Float(point.x), Float(point.y),
                                          current.z) - spaceShift
        }
        recallSavedView(saved)
    }

    /// The right arm's fans shown and lit to match what is open: the
    /// Layout ladder with Auto at its top, Auto's own arrangements,
    /// and the slots that actually hold a view. Undo View wears
    /// whether there is anything to undo.
    private func updateWatchChips() {
        for option in WatchLayoutOption.allCases {
            armMenu.setChipVisible(Self.watchLayoutOptionID(option),
                                   watchLayoutOpen && openLayoutFan == option.family)
        }
        for fan in LayoutFan.allCases {
            armMenu.setChipVisible(fan.chipID, watchLayoutOpen)
            armMenu.setChipActive(fan.chipID, openLayoutFan == fan)
        }
        for option in Self.offeredWatchViews {
            armMenu.setChipVisible(Self.watchViewOptionID(option),
                                   watchLayoutOpen && openLayoutFan == .auto)
        }
        for option in ExperimentalLayout.allCases {
            armMenu.setChipVisible(Self.experimentalLayoutID(option),
                                   watchLayoutOpen && openLayoutFan == .experimental)
        }
        let kept = Set(loadSavedViews().keys.compactMap(Int.init))
        for slot in 1...Self.savedSlotCount {
            armMenu.setChipVisible(Self.savedViewSlotID(slot),
                                   watchSavedOpen && kept.contains(slot))
        }
        let sharedCount = sharedViews.count
        for slot in 1...Self.sharedSlotCount {
            armMenu.setChipVisible(Self.sharedViewSlotID(slot),
                                   watchSavedOpen && slot <= sharedCount)
        }
        armMenu.setChipActive(Self.watchLayoutChipID, watchLayoutOpen)
        armMenu.setChipActive(Self.watchSavedChipID, watchSavedOpen)
        armMenu.setChipActive(Self.watchUndoChipID,
                              watchUndo != nil || watchUndoShift != nil)
    }

    /// Pin and Set Aside have no chip to wear their standing since
    /// they left the arm — a chosen card carries them itself, and its
    /// own button says Pin or Unpin. What remains here: the Select
    /// kinds wear their live standing, because a hand-tapped card can
    /// complete or break a family.
    private func updateStandingChips() {
        updateSelectChips()
    }

    /// Folds and unfolds the left underside's two groups. The hidden
    /// sides take no place (the row packs over them); each parent
    /// stands active while any of its group is on, so a folded group
    /// still shows something is standing.
}

/// Marks the entities the fist carries: every card on the Map. The
/// connection lines need no mark — the engine's MovableConnectionsSystem
/// re-lays them from the cards each frame.
struct MapSpaceNodeComponent: Component {}

/// Carries the EPUBMapItem ID on each hallway card entity so that
/// SelectedCitationLines can look up live world positions by item ID.
struct EPUBNodeIDComponent: Component {
    let id: String
}

/// A soft blob's state (Blobs, 2 Nov 2026): its size and colours, and how
/// it is squashed or stretched now — eased each frame by MapCardTick.
struct BlobComponent: Component {
    let radius: Float
    let colours: Set<String>
    let phase: Float
    var last: SIMD3<Float>? = nil
    var stretch: Float = 1
    var axis = SIMD3<Float>(1, 0, 0)
}

/// A sphere's or a coloured title's authors, shown when a finger touches
/// the node (9 Nov 2026; until then, while the reader faced it).
struct LookBylineComponent: Component {
    let byline: Entity
}

/// The Relative Size scale a card's entity was built at (4 Nov 2026), so
/// the tick can grow or shrink it in place to the room's new one.
struct BuiltSizeComponent: Component {
    let scale: Float
}

/// The card's two faces, cached at build time so the per-frame turner
/// never walks a card's subtree hunting them by name.
struct CardFacesComponent: Component {
    let front: Entity
    let back: Entity
    /// Makes the back's live face when first needed.
    let makeBack: BackFaceMaker?

    final class BackFaceMaker {
        let make: @MainActor () -> ViewAttachmentComponent
        init(_ make: @escaping @MainActor () -> ViewAttachmentComponent) { self.make = make }
    }
}

/// The whole-space grab: close either hand into a fist and the space
/// follows it; open the hand and the space sets down. Fist detection
/// rides RealityKit hand anchors — the same SpatialTrackingSession the
/// arm menu already runs — read once a frame off the scene's update.
@MainActor
final class FistGrab {
    private struct Hand {
        let palm: AnchorEntity
        let thumbTip: AnchorEntity
        let curlTips: [AnchorEntity]
        var isFist = false
        var lastPalm: SIMD3<Float>?
        /// When the closed pose was first seen. A fist has to be HELD
        /// before it takes the room — a single noisy frame used to be
        /// enough, and the whole space leapt at 2.5× the hand.
        var closedSince: Double?
        /// The palm smoothed for carrying (11 Nov 2026), and the filter's
        /// own state: its smoothed speed and when it last read.
        var smoothPalm: SIMD3<Float>?
        var smoothVelocity = SIMD3<Float>.zero
        var smoothAt: CFTimeInterval?
    }

    private var hands: [Hand] = []

    /// The jiggle taken out of a carry (11 Nov 2026, Frode): the palm's
    /// tracked place trembles a millimetre or so from frame to frame, and
    /// the carry used it raw — the gear multiplied the tremor and the cards'
    /// springs rang with it. The palm the carry reads is a One Euro filter's:
    /// at rest or moving slowly it is smoothed hard (cut off at
    /// `smoothMinCutoff` Hz), and the faster the hand goes the higher the
    /// cut-off (`smoothBeta` Hz for each m/s), so a sweep is followed
    /// without lag. The fist's own pose — curled or not — still reads the
    /// raw joints.
    private static let smoothMinCutoff: Float = 1.0
    private static let smoothBeta: Float = 10
    private static let smoothSpeedCutoff: Float = 1.0

    private func smoothedPalm(_ index: Int, raw: SIMD3<Float>, now: CFTimeInterval) -> SIMD3<Float> {
        guard let previous = hands[index].smoothPalm, let at = hands[index].smoothAt, now - at > 1e-4 else {
            hands[index].smoothPalm = raw
            hands[index].smoothVelocity = .zero
            hands[index].smoothAt = now
            return raw
        }
        let dt = Float(min(now - at, 0.1))
        func alpha(_ cutoff: Float) -> Float {
            let tau = 1 / (2 * Float.pi * cutoff)
            return 1 / (1 + tau / dt)
        }
        let rawVelocity = (raw - previous) / dt
        let velocity = hands[index].smoothVelocity
            + (rawVelocity - hands[index].smoothVelocity) * alpha(Self.smoothSpeedCutoff)
        let cutoff = Self.smoothMinCutoff + Self.smoothBeta * simd_length(velocity)
        let palm = previous + (raw - previous) * alpha(cutoff)
        hands[index].smoothPalm = palm
        hands[index].smoothVelocity = velocity
        hands[index].smoothAt = now
        return palm
    }
    /// Whether either hand is a fist now — the dust's summoning waits.
    var anyFist: Bool { hands.contains { $0.isFist } }
    /// Which hand is carrying — the first fist wins; the other hand
    /// is ignored until the carry ends.
    private var driving: Int?
    /// The room is taken only by BOTH hands closed at once (5 Nov 2026,
    /// Frode: a single hand read as a fist far too easily, and the space
    /// slid away under ordinary gestures). The hand that closed first
    /// carries; once the carry is under way the other hand may open.
    static let needsBothHands = true
    /// The carry so far, handed to `release` when the fist opens.
    private var carried = SIMD3<Float>.zero
    private var subscription: EventSubscription?
    /// Carries a step and answers how much of it was taken — the room
    /// may hold part of it back (a citation never passes the papers).
    private var move: ((SIMD3<Float>, FistCarry) -> SIMD3<Float>)?
    private var release: ((SIMD3<Float>, FistCarry) -> Void)?
    /// The fist has closed: the chits may stand above it (its palm).
    private var grip: ((SIMD3<Float>) -> Void)?
    /// The fist has chosen, or opened: the chits go.
    private var settle: (() -> Void)?
    /// What this fist carries — chosen on its chits by the other hand,
    /// or Everything once the fist moves off without a choice.
    private var choice: FistCarry?
    /// The hand's own travel while it waits for a choice, ungeared.
    private var waited = SIMD3<Float>.zero
    /// A fist that moves this far before anything is chosen carries
    /// everything, as the fist always has. Generous: the fist drifts
    /// while the other hand reaches for a chit.
    private static let chooseWithin: Float = 0.10
    /// Whether a fist offers its Everything / Documents / Citations chits.
    /// Off (2 Nov 2026): nothing stands at the hands or arms.
    static let offersChits = false
    /// While its chits stand, a fist that loosens or slips from the
    /// cameras for a moment keeps them — reaching across with the other
    /// hand often does both.
    private static let choosingGrace: Double = 0.6
    /// When the choosing fist was first seen open or lost.
    private var looseSince: Double?

    /// A fist closes when the finger tips draw within this of the palm
    /// — and re-opens past the wider bound, so the grip cannot flicker.
    private static let closeWithin: Float = 0.055
    private static let openBeyond: Float = 0.075
    /// A pinch is not a fist: with the thumb tip at the index tip the
    /// system pinch owns the hand. Still tight, because a fist wraps
    /// the thumb ACROSS the curled fingers — its tip lands over the
    /// middle of the index, 4 cm and more from that finger's tip — but
    /// 3 cm rather than 2, so a loose pinch made while the other
    /// fingers curl is not read as a grab. (18 Sep 2026.)
    private static let pinchClearance: Float = 0.03
    /// A fist wraps its thumb in with the fingers. A relaxed or clawed
    /// hand leaves it out at 12 cm and more from the palm's middle, so
    /// this asks only for the wrap, generously — it must never refuse a
    /// real fist, only the curl of a hand doing something else.
    private static let thumbWithin: Float = 0.10
    /// And the pose must hold this long before it takes the room. Long
    /// enough that a flicker of noise or a hand passing through a curl
    /// cannot grab; short enough that a deliberate fist feels immediate.
    private static let holdBefore: Double = 0.2
    /// The carry is geared — the space can move further than the hand, so
    /// a large room crosses the floor without long reaches (it was a fixed
    /// 2.5 until 10 Nov 2026). Accelerated now: the gear follows the hand's speed,
    /// as a trackpad's pointer does — a slow hand moves the room less than
    /// itself, for placing it finely; a fast sweep carries it much further.
    /// Slower than `slowSpeed` m/s the gear is `slowGain`; faster than
    /// `fastSpeed`, `fastGain`; smoothly between.
    private static let slowGain: Float = 0.6
    private static let fastGain: Float = 3.5
    private static let slowSpeed: Float = 0.08
    private static let fastSpeed: Float = 0.7
    /// The hand's speed, smoothed over a few frames, and when it was read.
    private var handSpeed: Float = 0
    private var handReadAt: CFTimeInterval?

    /// The gear for the hand's speed now.
    private func gear(for speed: Float) -> Float {
        let t = max(0, min(1, (speed - Self.slowSpeed) / (Self.fastSpeed - Self.slowSpeed)))
        let eased = t * t * (3 - 2 * t)
        return Self.slowGain + (Self.fastGain - Self.slowGain) * eased
    }

    func install(in content: RealityViewContent,
                 grip: @escaping (SIMD3<Float>) -> Void,
                 settle: @escaping () -> Void,
                 move: @escaping (SIMD3<Float>, FistCarry) -> SIMD3<Float>,
                 release: @escaping (SIMD3<Float>, FistCarry) -> Void) {
        MapSpaceNodeComponent.registerComponent()
        self.grip = grip
        self.settle = settle
        self.move = move
        self.release = release

        hands = [AnchoringComponent.Target.Chirality.left, .right].map { side in
            let palm = AnchorEntity(.hand(side, location: .palm))
            let thumb = AnchorEntity(.hand(side, location: .joint(for: .thumbTip)))
            let tips = [AnchoringComponent.Target.HandLocation.HandJoint.indexFingerTip,
                        .middleFingerTip, .ringFingerTip].map {
                AnchorEntity(.hand(side, location: .joint(for: $0)))
            }
            ([palm, thumb] + tips).forEach { content.add($0) }
            return Hand(palm: palm, thumbTip: thumb, curlTips: tips)
        }

        subscription = content.subscribe(to: SceneEvents.Update.self) { _ in
            MainActor.assumeIsolated {
                self.tick()
            }
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        // Let go moving briskly, the room coasts on, slowing, before it is
        // set down (10 Nov 2026) — the carry reads as having weight.
        coast(now: now)
        for index in hands.indices {
            // A hand the cameras have lost keeps its LAST pose on the
            // anchor — it does not always fall to the origin — so a
            // hand lowered out of view with its fingers loosely curled
            // used to read as a fist and hold the room. Both tests now:
            // the anchor must be live, and its place real.
            let palm = hands[index].palm.position(relativeTo: nil)
            guard hands[index].palm.isAnchored, palm != .zero else {
                hands[index].smoothPalm = nil
                if !holdsWhileChoosing(index, now: now) { letGo(index) }
                continue
            }
            // The palm the carry follows: smoothed, the tremor gone.
            let carryPalm = smoothedPalm(index, raw: palm, now: now)

            // Only joints the cameras actually hold get a vote; a
            // closed fist hides its own fingers, so joints do drop out.
            let tracked = hands[index].curlTips.compactMap { anchor -> SIMD3<Float>? in
                let place = anchor.position(relativeTo: nil)
                return anchor.isAnchored && place != .zero ? place : nil
            }
            let thumbAnchor = hands[index].thumbTip
            let thumb = thumbAnchor.position(relativeTo: nil)
            let thumbTracked = thumbAnchor.isAnchored && thumb != .zero
            let indexTipAnchor = hands[index].curlTips[0]
            let indexTip = indexTipAnchor.position(relativeTo: nil)
            let indexTracked = indexTipAnchor.isAnchored && indexTip != .zero

            let closedNow: Bool
            if hands[index].isFist {
                // A fist already carrying the room lets go only when two
                // fingers clearly leave the palm — one noisy joint must
                // not spill the carry.
                closedNow = tracked.filter {
                    distance($0, palm) >= Self.openBeyond
                }.count < 2
            } else {
                // Taking the room asks for much more than it did. It
                // used to be two fingers of three within reach of the
                // palm, which a relaxed hand, a claw, a hand holding
                // something or a hand half-seen all satisfy. Now: every
                // finger the cameras can see is curled, the thumb is
                // wrapped in with them, no pinch is in progress — and
                // the whole pose holds for `holdBefore`.
                let pinching = thumbTracked && indexTracked
                    && distance(thumb, indexTip) < Self.pinchClearance
                // Two fingers drawn right in, as before — AND not one
                // finger left standing out. That second half is what a
                // relaxed hand, a claw and a hand holding something all
                // fail: some finger of theirs is always extended. The
                // ring finger of a real fist may curl loosely, so it is
                // not asked to come as far as the others.
                let twoDrawnIn = tracked.filter {
                    distance($0, palm) < Self.closeWithin
                }.count >= 2
                let noneStandingOut = tracked.allSatisfy {
                    distance($0, palm) < Self.openBeyond
                }
                let thumbWrapped = thumbTracked
                    && distance(thumb, palm) < Self.thumbWithin
                closedNow = tracked.count >= 2 && twoDrawnIn && noneStandingOut
                    && thumbWrapped && !pinching
            }

            if closedNow {
                if driving == index { looseSince = nil }
                if hands[index].isFist {
                    // A fist waiting for its partner keeps its palm
                    // current, so the carry starts from where it is.
                    let previous = hands[index].lastPalm
                    hands[index].lastPalm = carryPalm
                    guard driving == index, let last = previous else { continue }
                    // Still choosing: nothing moves. A fist that sets off
                    // without a choice carries everything, from here.
                    guard let carrying = choice else {
                        waited += carryPalm - last
                        if simd_length(waited) > Self.chooseWithin {
                            choice = .everything
                            settle?()
                        }
                        continue
                    }
                    // The hand's speed, smoothed, sets the gear.
                    let step = carryPalm - last
                    if let at = handReadAt, now - at > 1e-4 {
                        let speed = simd_length(step) / Float(now - at)
                        handSpeed = handSpeed * 0.7 + speed * 0.3
                    }
                    handReadAt = now
                    let delta = step * gear(for: handSpeed)
                    if delta != .zero, let taken = move?(delta, carrying) {
                        carried += taken
                        // How fast the room is going, smoothed, for the coast.
                        if let at = lastMoveAt, now - at > 1e-4 {
                            velocity = velocity * 0.6 + taken / Float(now - at) * 0.4
                        }
                        lastMoveAt = now
                    }
                } else {
                    // Held long enough? Then the hand takes the room —
                    // from where it stands now, so nothing jumps.
                    let since = hands[index].closedSince ?? now
                    hands[index].closedSince = since
                    guard now - since >= Self.holdBefore else { continue }
                    hands[index].isFist = true
                    hands[index].lastPalm = carryPalm
                    if driving == nil, let first = firstFist() {
                        // A coast still under way ends where it is.
                        finishCoast()
                        driving = first
                        carried = .zero
                        velocity = .zero
                        lastMoveAt = nil
                        handSpeed = 0
                        handReadAt = nil
                        // No chits (2 Nov 2026, Frode: no arm chits at
                        // all): a fist carries everything at once.
                        choice = Self.offersChits ? nil : .everything
                        waited = .zero
                        grip?(hands[first].lastPalm ?? carryPalm)
                    }
                }
            } else {
                hands[index].closedSince = nil
                if !holdsWhileChoosing(index, now: now) { letGo(index) }
            }
        }
    }

    /// Whether the LEFT hand is held closed now (16 Nov 2026, Frode): while
    /// it is, what the right hand carries keeps its angle — no turning to
    /// the reader.
    var isLeftFist: Bool { hands.indices.contains(0) && hands[0].isFist }

    /// Settings key: the LEFT hand carries instead of the right.
    static let leftHandCarriesKey = "fistGrabLeftHandCarries"

    /// The hand that carries, once enough hands are fists: always the
    /// right (or the left, swapped in Settings), whichever closed first
    /// (5 Nov 2026, Frode). Nil while the other hand is still open.
    private func firstFist() -> Int? {
        let fists = hands.indices.filter { hands[$0].isFist }
        guard fists.count >= (Self.needsBothHands ? hands.count : 1) else { return nil }
        // hands[0] is the left, hands[1] the right (see install).
        let carrier = UserDefaults.standard.bool(forKey: Self.leftHandCarriesKey) ? 0 : 1
        return fists.contains(carrier) ? carrier : nil
    }

    /// Whether a choosing fist that has loosened (or left the cameras)
    /// still holds its chits: for `choosingGrace`, it does.
    private func holdsWhileChoosing(_ index: Int, now: Double) -> Bool {
        guard driving == index, hands[index].isFist, choice == nil else { return false }
        let since = looseSince ?? now
        looseSince = since
        return now - since < Self.choosingGrace
    }

    /// The hand sets the space down — the fist opened, or the cameras
    /// lost the hand mid-carry. Either way the room stays where it has
    /// got to rather than following a pose nobody can see.
    private func letGo(_ index: Int) {
        hands[index].closedSince = nil
        guard hands[index].isFist else { return }
        hands[index].isFist = false
        hands[index].lastPalm = nil
        guard driving == index else { return }
        driving = nil
        looseSince = nil
        settle?()
        // Moving briskly: the room glides on and slows before it is set
        // down; otherwise it is set down at once.
        // Level (10 Nov 2026): opening a fist dips the palm, and that dip
        // must not carry on — the glide is across the floor, never up or down.
        var level = velocity
        level.y = 0
        if Self.coasts, let choice, simd_length(level) > Self.coastFrom {
            let speed = simd_length(level)
            coasting = (level * min(1, Self.coastCap / speed), choice, CACurrentMediaTime())
            self.choice = nil
            return
        }
        if let choice { release?(carried, choice) }
        choice = nil
        carried = .zero
    }

    /// The coast after a brisk release: its velocity (m/s), what it carries,
    /// and its last frame's time.
    private var coasting: (velocity: SIMD3<Float>, part: FistCarry, at: CFTimeInterval)?
    private var velocity = SIMD3<Float>.zero
    private var lastMoveAt: CFTimeInterval?
    /// Coasting begins above this speed (m/s), is held to this one, slows
    /// at this rate (1/s — it travels about a sixth of its speed in
    /// metres), and stops below the last.
    /// Off (10 Nov 2026, Frode: an instant stop, as before) — set this
    /// to true to bring the glide back.
    static let coasts = false
    static let coastFrom: Float = 0.25
    static let coastCap: Float = 2.0
    static let coastDrag: Float = 6
    static let coastStop: Float = 0.02

    private func coast(now: CFTimeInterval) {
        guard var glide = coasting else { return }
        let dt = Float(min(now - glide.at, 1.0 / 20))
        glide.at = now
        glide.velocity *= exp(-Self.coastDrag * dt)
        if let taken = move?(glide.velocity * dt, glide.part) { carried += taken }
        coasting = glide
        if simd_length(glide.velocity) < Self.coastStop { finishCoast() }
    }

    /// The coast ends: the room is set down where it has got to.
    private func finishCoast() {
        guard let glide = coasting else { return }
        coasting = nil
        release?(carried, glide.part)
        carried = .zero
        velocity = .zero
        lastMoveAt = nil
    }

    /// The other hand's choice, from the chits: the fist carries this
    /// part of the room from now until it opens.
    func choose(_ part: FistCarry) {
        guard driving != nil, choice == nil else { return }
        choice = part
        settle?()
    }
}

/// Time keeps its order in the room: a citation is older than the paper
/// that cites it, so the citations always stand behind the proceedings'
/// papers — `Transpoint.behind` (5 cm) at the least. Carrying the
/// citations forward stops there; so does carrying the papers back.
/// Everything carried together changes nothing between them.
@MainActor
final class FistDepthLimit {
    /// How far forward (+z) the citations may still come, and how far
    /// back (−z) the papers may still go, in this carry.
    private var citationsForward: Float = .infinity
    private var papersBack: Float = -.infinity
    /// The depth carried so far in this carry.
    private var carriedZ: Float = 0

    /// Measured as the fist closes, from where the cards stand — and
    /// from the corridor's near plane, where the newest citation would
    /// rise, so a corridor carried with no citations raised still keeps
    /// the ones raised later behind the papers.
    func begin(items: [EPUBMapItem], citationsNearPlane: Float) {
        carriedZ = 0
        let citations = items.filter { $0.kind == .cited || $0.kind == .citedDeep }
            .compactMap { $0.position?.z } + [citationsNearPlane]
        let papers = items.filter { $0.kind == .article }.compactMap { $0.position?.z }
        guard let frontCitation = citations.max(), let rearPaper = papers.min() else {
            citationsForward = .infinity
            papersBack = -.infinity
            return
        }
        let room = (rearPaper - Transpoint.behind) - frontCitation
        // Already too close (or crossed): no nearer, but free to part.
        citationsForward = max(room, 0)
        papersBack = min(-room, 0)
    }

    /// The part of a step the order allows.
    func allowed(_ step: SIMD3<Float>, carrying part: FistCarry) -> SIMD3<Float> {
        var step = step
        let wanted = carriedZ + step.z
        let held: Float
        switch part {
        case .everything: held = wanted
        case .citations: held = min(wanted, citationsForward)
        case .documents: held = max(wanted, papersBack)
        }
        step.z = held - carriedZ
        carriedZ = held
        return step
    }
}

/// What a fist can carry: the whole room, the journal's documents on
/// their own, or the citations with the time corridor they stand on —
/// the Timeflows, the floor's history and the decade lines share the
/// citations' year depth, so they travel together.
enum FistCarry: String, CaseIterable {
    case everything, documents, citations

    var title: String {
        switch self {
        case .everything: "Everything"
        case .documents: "Documents"
        case .citations: "Citations"
        }
    }
}

/// The fist's chits: the parts it can carry, standing a hand's height
/// above the fist where it closed — still, so the other hand can touch
/// one — and gone the moment the fist has its answer.
@MainActor
final class FistChooser {
    private var root: Entity?
    private var chits: [FistCarry: Entity] = [:]
    private static let namePrefix = "fistChit."
    /// Above the fist, and between chits.
    private static let lift: Float = 0.09
    private static let spacing: Float = 0.12

    func install(in content: RealityViewContent) {
        let root = Entity()
        root.isEnabled = false
        content.add(root)
        self.root = root
        for (index, part) in FistCarry.allCases.enumerated() {
            let chit = Entity()
            chit.name = Self.namePrefix + part.rawValue
            chit.components.set(CollisionComponent(
                shapes: [.generateBox(size: SIMD3<Float>(0.11, 0.045, 0.04))]))
            chit.components.set(InputTargetComponent())
            chit.components.set(HoverEffectComponent())
            let face = Entity()
            face.components.set(ViewAttachmentComponent(rootView: ArmChip(text: part.title)))
            // Attachments render life-size; the chips' own scale.
            face.scale = SIMD3<Float>(repeating: 0.32)
            chit.addChild(face)
            chit.position = SIMD3<Float>(
                (Float(index) - Float(FistCarry.allCases.count - 1) / 2) * Self.spacing, 0, 0)
            root.addChild(chit)
            chits[part] = chit
        }
    }

    /// Stands the chits above the palm, the row turned to the reader.
    func show(above palm: SIMD3<Float>, facing head: SIMD3<Float>?) {
        guard let root else { return }
        root.position = palm + SIMD3<Float>(0, Self.lift, 0)
        if let head {
            root.orientation = ReaderPanels.yaw(facing: head - root.position)
        }
        root.isEnabled = true
    }

    func hide() { root?.isEnabled = false }

    /// The part a touched chit names.
    func part(for entity: Entity) -> FistCarry? {
        var node: Entity? = entity
        while let current = node {
            if current.name.hasPrefix(Self.namePrefix) {
                return FistCarry(rawValue: String(current.name.dropFirst(Self.namePrefix.count)))
            }
            node = current.parent
        }
        return nil
    }
}

/// The Concepts ladder: Interatlas's levels on Origami's left arm.
/// Tapping the Concepts chip unfolds one glass rung per tracked
/// concept, climbing off the forearm above the chips; picking a rung
/// (or tapping Concepts again) folds the ladder away. Built with the
/// same anchors and per-frame layout as the ArmMenu it stands over.
@MainActor
final class ConceptLadder {
    private var wrist: AnchorEntity?
    private var knuckle: AnchorEntity?
    private var holder: Entity?
    private var rungs: [(concept: String, entity: Entity)] = []
    private var subscription: EventSubscription?
    private(set) var isOpen = false

    private static let namePrefix = "map.concept."

    func install(in content: RealityViewContent) {
        guard holder == nil else { return }
        let wristAnchor = AnchorEntity(.hand(.left, location: .joint(for: .wrist)))
        let knuckleAnchor = AnchorEntity(.hand(.left, location: .joint(for: .middleFingerKnuckle)))
        let holder = Entity()
        holder.name = "map.concepts.ladder"
        holder.isEnabled = false
        wristAnchor.addChild(holder)
        content.add(wristAnchor)
        content.add(knuckleAnchor)
        self.wrist = wristAnchor
        self.knuckle = knuckleAnchor
        self.holder = holder
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    /// Unfolds with the given concepts, rebuilt fresh each opening so
    /// the ladder always carries the current list — or folds away.
    func toggle(concepts: [String]) {
        if isOpen {
            close()
            return
        }
        guard let holder else { return }
        for (_, entity) in rungs {
            entity.removeFromParent()
        }
        rungs = []
        // An empty list still answers — a single quiet rung says so.
        let names = concepts.isEmpty ? [] : concepts
        for name in names {
            let rung = Entity()
            rung.name = Self.namePrefix + name
            rung.components.set(CollisionComponent(
                shapes: [.generateBox(size: SIMD3<Float>(0.07, 0.035, 0.03))]))
            rung.components.set(InputTargetComponent())
            rung.components.set(HoverEffectComponent())
            let label = Entity()
            label.components.set(ViewAttachmentComponent(rootView: ArmChipView(text: name)))
            label.components.set(BillboardComponent())
            label.scale = SIMD3<Float>(repeating: 0.32)
            rung.addChild(label)
            holder.addChild(rung)
            rungs.append((name, rung))
        }
        if names.isEmpty {
            let rung = Entity()
            rung.name = "map.concepts.empty"
            let label = Entity()
            label.components.set(ViewAttachmentComponent(
                rootView: ArmChipView(text: "No concepts yet")))
            label.components.set(BillboardComponent())
            label.scale = SIMD3<Float>(repeating: 0.32)
            rung.addChild(label)
            holder.addChild(rung)
            rungs.append(("", rung))
        }
        isOpen = true
        holder.isEnabled = true
    }

    func close() {
        isOpen = false
        holder?.isEnabled = false
    }

    /// The concept under a tapped entity, walking up parents — nil for
    /// anything not a live rung.
    func concept(for entity: Entity) -> String? {
        guard isOpen else { return nil }
        var node: Entity? = entity
        while let current = node {
            if current.name.hasPrefix(Self.namePrefix) {
                return String(current.name.dropFirst(Self.namePrefix.count))
            }
            node = current.parent
        }
        return nil
    }

    /// ArmMenu's forearm frame, one ladder-width higher: the rungs
    /// climb the lift axis, clear of the chips beneath.
    private func tick() {
        guard isOpen, let wrist, let knuckle, let holder else { return }
        guard wrist.isAnchored, knuckle.isAnchored else {
            holder.isEnabled = false
            return
        }
        holder.isEnabled = true

        let fingerWorld = knuckle.position(relativeTo: nil) - wrist.position(relativeTo: nil)
        let fingerLocal = wrist.convert(direction: fingerWorld, from: nil)
        let alongArm: SIMD3<Float> = fingerLocal.x >= 0 ? SIMD3(-1, 0, 0) : SIMD3(1, 0, 0)

        var lift = wrist.convert(direction: SIMD3<Float>(0, 1, 0), from: nil)
        lift -= alongArm * simd_dot(lift, alongArm)
        let liftLength = simd_length(lift)
        guard liftLength > 1e-5 else { return }
        lift /= liftLength

        for (index, rung) in rungs.enumerated() {
            rung.entity.position = alongArm * 0.09
                + lift * (0.16 + 0.055 * Float(index))
        }
    }
}

/// The Sankey along the corridor: one textured plane standing beside
/// the cited time-spread, turned to run along Z, its image drawn so
/// every year's x lands at exactly that year's citation depth — the
/// nearest edge is the newest year, as the corridor is. Width encodes
/// the value, the true Sankey way. Rendered through the engine's own
/// device-proven texture pipeline.
@MainActor
final class SankeyWall {
    private var content: RealityViewContent?
    private var entity: ModelEntity?

    /// The face's logical size: 1400pt maps to 1.4m at the engine's
    /// ratio, then the length is scaled to the corridor's exact depth.
    /// Tall enough that the key band leaves the plot its room.
    private static let faceSize = CGSize(width: 1400, height: 560)
    /// How far from the wall's centre it stands — negative to the
    /// walker's left, positive to the right of the nodes.
    private let sideOffset: Float
    /// The band's centre height — chest-to-eye, the corridor's walking
    /// band.
    private static let height: Float = 1.35

    init(sideOffset: Float) {
        self.sideOffset = sideOffset
    }

    func install(in content: RealityViewContent) {
        self.content = content
        // The room's own wall, for the snap option: a wall-classified
        // vertical plane on the arm menu's one tracking session —
        // never a second session.
        let wall = AnchorEntity(.plane(.vertical, classification: .wall,
                                       minimumBounds: SIMD2<Float>(1, 1)))
        content.add(wall)
        wallAnchor = wall
        snapTick = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.settleToWall() }
        }
    }

    /// The graph style's series, standing as real tubes in the room.
    private var cylinders: Entity?
    /// The key's card, standing in front of the plot.
    private var keyEntity: Entity?
    /// The snap-to-wall option's anchor and settle.
    private var wallAnchor: AnchorEntity?
    private var snapTick: EventSubscription?
    private var snapsToWall = false
    /// The corridor-given place the graph stands at when no wall
    /// claims it — also the pivot everything turns about when one does.
    private var basePosition = SIMD3<Float>.zero
    /// The key card's corridor place, so it can ride the graph's turn.
    private var keyBasePosition = SIMD3<Float>.zero

    /// Which side's series this wall carries — an untagged series
    /// stands on both.
    private var side: String { sideOffset < 0 ? "left" : "right" }

    /// The room wall's pose, when one has anchored on this graph's own
    /// side within a room's reach: where the graph's centre lands
    /// (projected onto the plaster, then a hand's breadth off it) and
    /// the yaw that lays the graph's plane along the wall.
    private func wallPose() -> (position: SIMD3<Float>, yaw: Float)? {
        guard let wallAnchor, wallAnchor.isAnchored else { return nil }
        let wallPoint = wallAnchor.position(relativeTo: nil)
        // A plane anchor's local Y is the plane's normal; flattened to
        // horizontal it is the wall's facing, made to point into the
        // room (toward the graph's corridor place).
        var normal = wallAnchor.convert(direction: SIMD3<Float>(0, 1, 0), to: nil)
        normal.y = 0
        let length = simd_length(normal)
        guard length > 1e-3 else { return nil }
        normal /= length
        if simd_dot(normal, basePosition - wallPoint) < 0 { normal = -normal }
        // Only a wall on this graph's own side, within a room's reach.
        let toWall = -normal
        if sideOffset < 0, toWall.x > 0.3 { return nil }
        if sideOffset > 0, toWall.x < -0.3 { return nil }
        let distance = simd_dot(basePosition - wallPoint, normal)
        guard distance < 6 else { return nil }
        let position = basePosition - normal * distance + normal * 0.05
        // At rest the plot's front face reads down +X; on the wall it
        // should read along the plaster — the left graph's front into
        // the room, the right graph keeping its back face to the room
        // as it does in the corridor.
        let facing = sideOffset < 0 ? normal : -normal
        let yaw = atan2(-facing.z, facing.x)
        return (position, yaw)
    }

    /// Whether the graph currently stands on a wall — so leaving the
    /// snap (or losing the wall) restores the corridor place ONCE.
    /// Off the wall, the per-frame settle must leave the graph alone:
    /// between updates its position belongs to the fist-carry, and a
    /// frame-by-frame reset would pin the graph while the room moves.
    private var standsOnWall = false

    /// The graph keeps to the room's wall while the option is on —
    /// laid flat along the plaster, turned to its angle — and to its
    /// corridor place otherwise; the key and the cylinders step and
    /// turn with it, pivoting about the graph's centre.
    private func settleToWall() {
        guard let entity else { return }
        guard snapsToWall, let pose = wallPose() else {
            if standsOnWall {
                standsOnWall = false
                entity.position = basePosition
                entity.orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
                keyEntity?.position = keyBasePosition
                if let cylinders {
                    cylinders.orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
                    cylinders.position = .zero
                }
            }
            return
        }
        standsOnWall = true
        let goal = pose.position
        let turn = simd_quatf(angle: pose.yaw, axis: SIMD3<Float>(0, 1, 0))
        guard simd_length(entity.position - goal) > 0.005
                || abs(simd_dot(entity.orientation.vector, turn.vector)) < 0.99995 else { return }
        entity.position = goal
        entity.orientation = turn
        // The key swings with the graph's near end but keeps facing
        // the walker — a turned card would read edge-on.
        keyEntity?.position = goal + turn.act(keyBasePosition - basePosition)
        // The tubes' points live at world coordinates inside their
        // holder: orient the holder and place it so the whole run
        // pivots about the graph's centre.
        if let cylinders {
            cylinders.orientation = turn
            cylinders.position = goal - turn.act(basePosition)
        }
    }

    func update(dataset: SankeySpace.Dataset?,
                years: (newest: Int, oldest: Int)?,
                citedSpace: EPUBMapView.CitedSpace,
                shift: SIMD3<Float>,
                style: TimeSpreadStyle,
                layout: TimeSpreadLayout,
                snapToWall: Bool = false) {
        entity?.removeFromParent()
        entity = nil
        cylinders?.removeFromParent()
        cylinders = nil
        keyEntity?.removeFromParent()
        keyEntity = nil
        snapsToWall = snapToWall
        // The rebuilt entities stand at the corridor place; the next
        // frame's settle walks them to the wall if one still claims it.
        standsOnWall = false
        basePosition = SIMD3<Float>(
            citedSpace.origin.x + sideOffset,
            Self.height,
            citedSpace.origin.z - citedSpace.depth / 2) + shift
        let dataset = dataset.map { whole in
            var mine = whole
            mine.series = whole.series.filter { $0.wall == nil || $0.wall == side }
            return mine
        }
        guard let content, let dataset, !dataset.series.isEmpty,
              let years, years.newest > years.oldest else { return }
        if style == .graph {
            addCylinders(dataset: dataset, years: years,
                         citedSpace: citedSpace, shift: shift, layout: layout)
        }

        // Two faces, each drawn for its own side — the mirrored one
        // keeps every year at the same Z with its words still reading
        // left to right — so the diagram is legible from the corridor
        // and from beyond it alike.
        func plane(mirrored: Bool) -> ModelEntity? {
            let face = SankeyRibbonView(dataset: dataset,
                                        newest: years.newest, oldest: years.oldest,
                                        mirrored: mirrored,
                                        style: style,
                                        layout: layout)
                .frame(width: Self.faceSize.width, height: Self.faceSize.height)
            let renderer = ImageRenderer(content: face)
            renderer.scale = 2
            renderer.isOpaque = false
            guard let image = renderer.uiImage else { return nil }
            return ModelEntity.texturedPlane(with: image, ratio: 0.001)
        }
        guard let front = plane(mirrored: false) else { return }

        let holder = ModelEntity()
        holder.components.set(MapSpaceNodeComponent())
        // The near face toward the corridor: +π/2 about Y points its
        // normal at +X, its image left edge at the near (newest) end.
        front.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(0, 1, 0))
        front.position = SIMD3<Float>(0.002, 0, 0)
        holder.addChild(front)
        if let back = plane(mirrored: true) {
            back.orientation = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(0, 1, 0))
            back.position = SIMD3<Float>(-0.002, 0, 0)
            holder.addChild(back)
        }

        let baseLength = Float(Self.faceSize.width) * 0.001
        let along = citedSpace.depth / baseLength
        holder.scale = SIMD3<Float>(1, min(along, 2.4), along)
        holder.position = basePosition
        content.add(holder)
        entity = holder

        // The key: a plate at the graph's near (newest) end, standing
        // across the X axis and facing the walker — where the graph
        // starts, closest to the reader. Unscaled, so the words keep
        // their size however the corridor stretches.
        let keyRenderer = ImageRenderer(content: GraphKeyView(dataset: dataset))
        keyRenderer.scale = 2
        keyRenderer.isOpaque = false
        if let keyImage = keyRenderer.uiImage,
           let face = ModelEntity.texturedPlane(with: keyImage, ratio: 0.001) {
            let keyHolder = ModelEntity()
            keyHolder.components.set(MapSpaceNodeComponent())
            keyHolder.addChild(face)   // unrotated: its face reads down +Z, at the walker
            // The key itself is the door to this graph's data dialog:
            // tap the legend to edit what the graph is based on. Named
            // for the tap handler; the collision box wears the card's
            // own size (image points × the 0.001 ratio).
            keyHolder.name = "graph.edit.\(side)"
            keyHolder.components.set(CollisionComponent(
                shapes: [.generateBox(size: SIMD3<Float>(
                    Float(keyImage.size.width) * 0.001,
                    Float(keyImage.size.height) * 0.001,
                    0.02))]))
            keyHolder.components.set(InputTargetComponent())
            keyHolder.components.set(HoverEffectComponent())
            keyBasePosition = SIMD3<Float>(
                citedSpace.origin.x + sideOffset,
                Self.height,
                citedSpace.origin.z + 0.06) + shift
            keyHolder.position = keyBasePosition
            content.add(keyHolder)
            keyEntity = keyHolder
        }
    }

    /// The value band the tubes stand in — chest to eye, matching the
    /// face's plot area near enough that the ticks frame them.
    private static let tubeBottom: Float = 1.02
    private static let tubeTop: Float = 1.68
    /// One tube segment per year-step, thinned when a long span would
    /// crowd the room with geometry.
    private static let segmentTarget = 120

    /// The graph as the room's own geometry: every series a run of
    /// cylinders through the years, at exactly the citations' depths —
    /// unit cylinders scaled and turned between the points, one mesh
    /// and one material per series.
    private func addCylinders(dataset: SankeySpace.Dataset,
                              years: (newest: Int, oldest: Int),
                              citedSpace: EPUBMapView.CitedSpace,
                              shift: SIMD3<Float>,
                              layout: TimeSpreadLayout) {
        guard let content,
              let norm = TimeSpreadInk.normalizer(for: dataset, layout: layout)
        else { return }
        let pairIndices = TimeSpreadInk.pairIndices(of: dataset)
        let span = Float(years.newest - years.oldest)
        let x = citedSpace.origin.x + sideOffset + shift.x
        func z(_ year: Int) -> Float {
            citedSpace.z(agePlace: Float(years.newest - year) / span) + shift.z
        }
        func y(_ value: Double, in series: SankeySpace.Series) -> Float {
            Self.tubeBottom + Float(norm(value, series)) * (Self.tubeTop - Self.tubeBottom)
        }

        let holder = Entity()
        holder.components.set(MapSpaceNodeComponent())
        let unit = MeshResource.generateCylinder(height: 1, radius: 0.007)

        for series in dataset.series {
            let points = series.values
                .filter { $0.year >= years.oldest && $0.year <= years.newest }
                .sorted { $0.year < $1.year }
            guard points.count >= 2 else { continue }
            let stride = max(1, points.count / Self.segmentTarget)
            let kept = points.enumerated().compactMap { index, point in
                index % stride == 0 || index == points.count - 1 ? point : nil
            }
            var material = UnlitMaterial()
            material.color = .init(tint: UIColor(
                TimeSpreadInk.color(of: series, pairIndices: pairIndices)))
            for (from, to) in zip(kept, kept.dropFirst()) {
                let start = SIMD3<Float>(x, y(from.value, in: series), z(from.year))
                let end = SIMD3<Float>(x, y(to.value, in: series), z(to.year))
                let run = end - start
                let length = simd_length(run)
                guard length > 0.0005 else { continue }
                let segment = ModelEntity(mesh: unit, materials: [material])
                segment.scale = SIMD3<Float>(1, length, 1)
                segment.orientation = simd_quatf(
                    from: SIMD3<Float>(0, 1, 0), to: run / length)
                segment.position = (start + end) / 2
                holder.addChild(segment)
            }
        }
        content.add(holder)
        cylinders = holder
    }
}

/// The diagram's face: each series a ribbon flowing left (newest) to
/// right (oldest), its WIDTH at every year the value — the Sankey
/// encoding — over decade tick lines that land exactly where those
/// years' citations stand. Drawn edge to edge so the year-to-x mapping
/// is the corridor's year-to-z mapping, unpadded.
/// Marks an in-situ reader's handle bar, carrying its document.
struct ReaderHandleComponent: Component {
    var docID: String
}

/// Marks an in-situ reader's scale dot, right of its grab bar (16 Nov
/// 2026, Frode): dragged, the whole reading grows or shrinks.
struct ReaderScaleComponent: Component {
    var docID: String
}

/// Marks the grab bar along the top of a reading's endnotes (16 Nov 2026,
/// Frode): dragged, the notes move wherever the reader wants them.
struct ReaderStripHandleComponent: Component {
    var docID: String
}

/// Marks an in-situ reader's ✕, carrying its document. The close is
/// taken by the room's own entity tap, as the wrist chips are: a SwiftUI
/// tap inside the attachment competed with the room's tap, double-tap
/// and drag gestures for the same pinch and often lost the first one.
struct ReaderCloseComponent: Component {
    var docID: String
}

/// The reading's grab bar as an outline (15 Nov 2026): 136 × 11 points,
/// the bar's 10 cm × 8 mm.
private struct ReaderHandleOutline: View {
    /// The page's width in points (1360 to the metre); 136 until measured.
    var width: CGFloat = 136

    var body: some View {
        Capsule()
            // Fainter (16 Nov 2026; was 75 %).
            .strokeBorder(.white.opacity(0.4), lineWidth: 1.4)
            .frame(width: width, height: 11)
            .allowsHitTesting(false)
    }
}

/// Pin or Set Aside under a reading (18 Nov 2026, Frode): the closed card's
/// own button — a pin, filled and lit while pinned; an archive box — at
/// the pills' height.
private struct ReaderPileButton: View {
    let model: VisionModel
    let docID: String
    let setAside: Bool

    var body: some View {
        if setAside {
            Button { model.toggleSetAside(docID) } label: {
                Image(systemName: "archivebox")
            }
            .help("Set Aside")
            .accessibilityLabel("Set Aside")
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .font(.system(size: 11))
        } else {
            let pinned = model.pinnedIDs.contains(docID)
            Button { model.togglePinned(docID) } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
            }
            .tint(pinned ? .accentColor : nil)
            .help(pinned ? "Unpin" : "Pin — first in the pile")
            .accessibilityLabel(pinned ? "Unpin" : "Pin")
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .font(.system(size: 11))
        }
    }
}

/// Angle under a reading (19 Nov 2026, Frode; the pose button of 18 Nov):
/// upright, a drafting board, flat on the table — each pinch the next — a
/// word pill like Fold and Scale.
private struct ReaderPoseButton: View {
    let model: VisionModel
    let docID: String

    var body: some View {
        let pose = model.pose(of: docID)
        ReaderWordPill(word: "Angle", lit: pose != .upright) {
            switch pose {
            case .upright: model.panelPoses[docID] = .tilted
            case .tilted: model.panelPoses[docID] = .flat
            case .flat: model.panelPoses[docID] = nil
            }
        }
        .help({
            switch pose {
            case .upright: "Tilt the page like a drafting board"
            case .tilted: "Lay the page flat on the table"
            case .flat: "Stand the page back up"
            }
        }())
    }
}

/// Focus under a reading (19 Nov 2026, Frode; was in the reading's own
/// bar): the reading's Focus view — one page or less — and the room put
/// away but for this reading. Pinched again, both end.
private struct ReaderFocusButton: View {
    let model: VisionModel
    let docID: String

    var body: some View {
        // Everything else in the room put away, the reading itself as it
        // was — not the Focus reading view (19 Nov 2026, Frode).
        let focusing = model.readingDeskDocID == docID
        ReaderWordPill(word: "Focus", lit: focusing) {
            model.readingDeskDocID = focusing ? nil : docID
        }
        .help(focusing ? "Bring the room back" : "Focus — hide everything else in the room")
    }
}

/// A word in an outline pill that answers a pinch itself — Fold's and
/// Scale's look, lit while on. A tap, not a Button: no system plate.
private struct ReaderWordPill: View {
    let word: String
    var lit = false
    let action: () -> Void

    var body: some View {
        Text(word)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: CGFloat(ReaderPanels.buttonWidth) * 1360,
                   height: CGFloat(ReaderPanels.buttonHeight) * 1360)
            .background(Capsule().fill(.white.opacity(lit ? 0.22 : 0.001)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1.2))
            .contentShape(.hoverEffect, Capsule())
            .hoverEffect(.highlight)
            .contentShape(Capsule())
            .onTapGesture(perform: action)
    }
}

// MARK: - Definitions set aside (29 Nov 2026, Frode)

/// Marks an aside card's grab bar, carrying the card.
struct AsideCardComponent: Component {
    var id: String
}

/// The definition cards moved aside off a reading: each its own panel in
/// the room, first standing beside the reading on the side it was pulled
/// to, at the reading's scale and facing as it does; then wherever its grab
/// bar carries it. Not one of the room's cards, so Focus never puts it
/// away, and it stays after the reading folds — until its ✕.
@MainActor
final class AsideCards {
    private var root: Entity?
    private var cards: [String: Entity] = [:]
    private var dragStart: [String: SIMD3<Float>] = [:]
    /// How many stand on each side of each reading, for stacking.
    private var placed: [String: Int] = [:]

    func install(in content: RealityViewContent) {
        AsideCardComponent.registerComponent()
        let made = Entity()
        made.name = "aside.cards"
        content.add(made)
        root = made
    }

    /// The cards standing made to match the model's: new ones put beside
    /// their reading, gone ones taken away.
    func sync(_ wanted: [VisionModel.AsideCard], readerPanels: ReaderPanels,
              onClose: @escaping (String) -> Void) {
        guard let root else { return }
        let ids = Set(wanted.map(\.id))
        for (id, entity) in cards where !ids.contains(id) {
            entity.removeFromParent()
            cards[id] = nil
        }
        for card in wanted where cards[card.id] == nil {
            let key = card.docID + (card.side < 0 ? "|L" : "|R")
            let index = placed[key, default: 0]
            placed[key] = index + 1
            let holder = Entity()
            // Beside the reading, or before the reader if it has folded.
            if let pose = readerPanels.asidePose(docID: card.docID, side: card.side, index: index) {
                holder.transform = Transform(matrix: pose)
            } else {
                holder.position = SIMD3<Float>(card.side * 0.4, 1.4, -0.9)
            }
            let face = Entity()
            face.components.set(ViewAttachmentComponent(
                rootView: AsideCardView(card: card, onClose: { onClose(card.id) })))
            holder.addChild(face)
            // The grab bar under it, as a reading's: clear, lit by the gaze,
            // an outline riding on it; only it carries the card.
            var clear = UnlitMaterial()
            clear.color = .init(tint: .white)
            clear.blending = .transparent(opacity: 0.001)
            let bar = ModelEntity(mesh: .generatePlane(width: 0.16, height: 0.012, cornerRadius: 0.006),
                                  materials: [clear])
            bar.components.set(CollisionComponent(shapes: [.generateBox(size: SIMD3<Float>(0.2, 0.04, 0.03))]))
            bar.components.set(InputTargetComponent())
            bar.components.set(HoverEffectComponent(.highlight(.init(color: .white, strength: 0.9))))
            bar.components.set(AsideCardComponent(id: card.id))
            let outline = Entity()
            outline.components.set(ViewAttachmentComponent(
                rootView: Capsule().strokeBorder(.white.opacity(0.4), lineWidth: 2)
                    .frame(width: 0.16 * 1360, height: 16).allowsHitTesting(false)))
            outline.position = SIMD3<Float>(0, 0, 0.001)
            bar.addChild(outline)
            holder.addChild(bar)
            root.addChild(holder)
            cards[card.id] = holder
            // The bar kept just under the card as its words load and settle.
            Task { @MainActor [weak face, weak bar] in
                for _ in 0..<6 {
                    guard let face, let bar else { return }
                    let height = face.visualBounds(recursive: false, relativeTo: face).extents.y
                    if height > 0.01 { bar.position = SIMD3<Float>(0, -height / 2 - 0.022, 0) }
                    try? await Task.sleep(for: .milliseconds(400))
                }
            }
        }
    }

    /// The card a touched entity carries, walking up parents.
    func cardID(for entity: Entity) -> String? {
        var node: Entity? = entity
        while let current = node {
            if let mark = current.components[AsideCardComponent.self] { return mark.id }
            node = current.parent
        }
        return nil
    }

    /// The card carried by its bar: `travel` is the hand's, in the room.
    func move(_ id: String, travel: SIMD3<Float>) {
        guard let holder = cards[id] else { return }
        let start = dragStart[id] ?? holder.position
        dragStart[id] = start
        holder.position = start + travel
    }

    func endMove(_ id: String) { dragStart[id] = nil }
}

// MARK: - Author's writing pad controls under a reading (29 Nov 2026, Frode)

// The bar, its two circles and the grab bar as Author's free-standing
// writing pad has them (AuthorMobile WallWriteBarView, PadCircleButton,
// RowGrabOutline; Author 8bcf35b), so a document fully open reads and is
// handled as Author's pad is: Gather · Ask · Back · Focus · Scale ·
// Connect on a grey bar, a ✕ at its left end, the pose arrow at its right,
// the grab bar under it. Author is canonical for the look.

/// Author's bar grey.
private let padBarGrey = Color(red: 0.25, green: 0.26, blue: 0.28)

/// A word on the bar (Author's BarWord): white, semibold and washed
/// while on.
private struct PadBarWord: View {
    let title: String
    var isOn = false

    var body: some View {
        Text(title)
            .font(.system(size: 18, weight: isOn ? .semibold : .regular))
            .foregroundStyle(Color.white)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(isOn ? 0.22 : 0)))
            .contentShape(Rectangle())
    }
}

/// An icon on the bar (Author's BarIcon).
private struct PadBarIcon: View {
    let symbol: String
    let title: String
    var isOn = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 20))
            .foregroundStyle(Color.white)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(isOn ? 0.22 : 0)))
            .contentShape(Rectangle())
            .accessibilityLabel(title)
    }
}

/// The bar's look (Author's BarHover).
private struct PadBarHover: ViewModifier {
    func body(content: Content) -> some View {
        content
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 6, style: .continuous))
            .hoverEffect(.highlight)
    }
}

/// The bar under an open reading, as Author's pad bar: Gather · Ask ·
/// Back, then Focus · Scale · Connect.
struct ReaderPadBar: View {
    let model: VisionModel
    let docID: String
    let onBack: () -> Void
    let onAsk: () -> Void

    var body: some View {
        let gathered = model.isGathered(docID)
        let focusing = model.readingDeskDocID == docID
        let scaling = model.scalingReadings.contains(docID)
        let connecting = model.connectedReadings.contains(docID)
        HStack(spacing: 0) {
            Color.clear.frame(width: 26, height: 1)
            // Gather: the reading's concepts, endnotes and media round it.
            Button { model.toggleGather(docID) } label: { PadBarWord(title: "Gather", isOn: gathered) }
                .buttonStyle(.plain).modifier(PadBarHover()).padding(.trailing, 34)
                .help(gathered ? "Send the concepts, endnotes and media back" : "Bring the reading's concepts, endnotes and media round it")
            // Ask: the reading assistant, about this article.
            Button(action: onAsk) { PadBarWord(title: "Ask") }
                .buttonStyle(.plain).modifier(PadBarHover()).padding(.trailing, 34)
                .disabled(!model.isVolumeRoom)
                .opacity(model.isVolumeRoom ? 1 : 0.4)
                .help("Ask the reading assistant about this article")
            // Back: the reading folds into its card.
            Button(action: onBack) { PadBarIcon(symbol: "arrow.uturn.backward", title: "Back") }
                .buttonStyle(.plain).modifier(PadBarHover()).padding(.trailing, 34)
                .help("Back — fold the reading into its card")
            HStack(alignment: .center, spacing: 34) {
                // Focus: everything else in the room put away.
                Button {
                    model.readingDeskDocID = focusing ? nil : docID
                } label: { PadBarWord(title: "Focus", isOn: focusing) }
                    .buttonStyle(.plain).modifier(PadBarHover())
                    .help(focusing ? "Bring the room back" : "Focus — hide everything else in the room")
                // Scale: the size handles at the page's corners, and A− A+.
                Button {
                    if scaling { model.scalingReadings.remove(docID) } else { model.scalingReadings.insert(docID) }
                } label: {
                    PadBarIcon(symbol: "arrow.up.left.and.arrow.down.right", title: "Scale", isOn: scaling)
                }
                    .buttonStyle(.plain).modifier(PadBarHover())
                    .help(scaling ? "Done sizing" : "Scale — drag a corner to size the reading; A− A+ for the type")
                // Connect: lines to everything the reading mentions.
                Button {
                    if connecting { model.connectedReadings.remove(docID) } else { model.connectedReadings.insert(docID) }
                } label: { PadBarWord(title: "Connect", isOn: connecting) }
                    .buttonStyle(.plain).modifier(PadBarHover())
                    .help(connecting ? "Clear the lines" : "Connect — lines to everything the reading cites or names in the room")
            }
            .padding(.trailing, 24)
        }
        .frame(height: 56)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(padBarGrey))
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// A circle at the bar's end (Author's PadCircleButton): no Button, so no
/// square platter.
struct ReaderPadCircle: View {
    let symbol: String
    var size: CGFloat = 48
    var isOn = false
    let action: () -> Void

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: size, height: size)
            .background(Circle().fill(isOn ? Color(white: 0.45) : padBarGrey))
            .clipShape(Circle())
            .contentShape(.hoverEffect, Circle())
            .contentShape(Circle())
            .hoverEffect(.highlight)
            .onTapGesture(perform: action)
    }
}

/// The pose circle at the bar's right end: its arrow names the next pose,
/// as Author's — upright → drafting → flat → upright.
struct ReaderPadPoseCircle: View {
    let model: VisionModel
    let docID: String

    var body: some View {
        let pose = model.pose(of: docID)
        ReaderPadCircle(symbol: {
            switch pose {
            case .upright: "arrow.down.to.line.compact"
            case .tilted: "arrow.down.to.line"
            case .flat: "arrow.up.to.line.compact"
            }
        }()) {
            switch pose {
            case .upright: model.panelPoses[docID] = .tilted
            case .tilted: model.panelPoses[docID] = .flat
            case .flat: model.panelPoses[docID] = nil
            }
        }
        .help({
            switch pose {
            case .upright: "Tilt the page like a drafting board"
            case .tilted: "Lay the page flat on the table"
            case .flat: "Stand the page back up"
            }
        }())
    }
}

/// The grab bar's outline (Author's RowGrabOutline at rest): a faint
/// capsule the width of the bar. The clear bar under it takes the drag
/// and lights white under the gaze.
private struct ReaderPadGrabOutline: View {
    var width: CGFloat

    var body: some View {
        Capsule()
            .strokeBorder(.white.opacity(0.22), lineWidth: 2)
            .frame(width: width, height: 16)
            .allowsHitTesting(false)
    }
}

/// A− and A+ over the page while Scale is on (Author's resize row): the
/// reading's type smaller or larger.
struct ReaderPadTypeRow: View {
    @AppStorage("visionReaderFontDelta") private var fontDelta = 0.0

    var body: some View {
        HStack(spacing: 18) {
            // The reading's own limits (its Aa strip's).
            button("A\u{2212}") { fontDelta = max(fontDelta - 1, -4) }
            button("A+") { fontDelta = min(fontDelta + 1, 12) }
        }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 14)
            .frame(width: 92, height: 38)
            .overlay(Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1.2))
            .contentShape(.hoverEffect, Capsule())
            .contentShape(Capsule())
            .hoverEffect(.highlight)
            .onTapGesture(perform: action)
    }
}

/// The reading's Scale and Fold (16 Nov 2026, Frode): the word in a
/// pill's border only. Touches pass to the clear pill beneath.
private struct ReaderButtonOutline: View {
    let word: String
    var width: Float = ReaderPanels.buttonWidth

    var body: some View {
        Text(word)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: CGFloat(width) * 1360,
                   height: CGFloat(ReaderPanels.buttonHeight) * 1360)
            .overlay(Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1.2))
            .allowsHitTesting(false)
    }
}

/// The word Fold, drawn on the close capsule (15 Nov 2026; was a ✕).
/// The capsule's hover highlight lights it under the gaze, composited by
/// the system, so the app never learns the gaze.
private struct ReaderCloseGlyph: View {
    var body: some View {
        // Only the word: the capsule under it is the entity's own, which
        // takes the pinch and lights under the gaze. Not a Button: a
        // plain-styled button still earns the system's glass plate on
        // visionOS.
        Text("Fold")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: 68, height: 30)
            // Only a border, no background (15 Nov 2026).
            .overlay(Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1.2))
            // Every touch passes through to the disc's collision.
            .allowsHitTesting(false)
    }
}

/// The 3D figures pulled out of readings and standing in the room: the
/// model itself at the size the document states, lit by the room and
/// turnable in the hands, with a panel of the document's facts beside
/// it. Built on the same shape as `ReaderPanels` — install once, open
/// by id, close by id.
///
/// Each figure is three entities, and the three exist for a reason:
///
/// - the **root** carries the figure's place in the room. The lift out
///   of the page animates this, and while a hand is still pulling, the
///   hand writes to it.
/// - the **holder** carries the hands. `ManipulationComponent` writes
///   directly to the transform of whatever entity it is on, so nothing
///   of ours may live there — the documentation is explicit about
///   putting your own transforms on a subentity instead.
/// - the **model** carries what the document states: its up-axis and
///   its real-world size, which must therefore be out of the system's
///   way.
@MainActor
final class SpatialModels {
    private var content: RealityViewContent?
    private var roots: [String: Entity] = [:]
    /// The model itself and its facts, by id, so the coming-through can
    /// fade them; and where each one waits behind its picture, so it can
    /// be sent back there.
    private var models: [String: Entity] = [:]
    private var panels: [String: Entity] = [:]
    private var homes: [String: SIMD3<Float>] = [:]

    func install(in content: RealityViewContent) {
        self.content = content
    }

    /// No model stands larger than this in a reading room, on any axis.
    ///
    /// A figure is a figure: a turbine at its stated four metres would
    /// fill the room and bury the page it came from, and a model whose
    /// document states no size at all could be anything. The document's
    /// stated extent is honoured wherever it is *smaller* than this, so
    /// a 5 cm bolt is still 5 cm. (This is a deliberate departure from
    /// the reading spec's §4.2 "place the model at that size": the spec
    /// is written for a volume of its own, and this is a room with a
    /// reading in it.)
    static let maximumSide: Float = 0.3

    /// How long the model's longest side should be: what the document
    /// states, held under the room's ceiling.
    private static func longestSide(for figure: LiquidDoc.SpatialFigure) -> Float {
        guard let stated = figure.longestStatedSide, stated > 0 else {
            return maximumSide
        }
        return min(Float(stated), maximumSide)
    }

    /// Stands a model in the room. The document's up-axis is applied as
    /// stated rather than defaulted, and its extent in metres where it
    /// states one — so a 20 cm object is 20 cm in the room — up to the
    /// 30 cm ceiling above. Assuming metres for a model that never said
    /// so would build a 100× object, so an unstated size takes the
    /// ceiling rather than a guess.
    /// - Parameters:
    ///   - behind: where it waits before the pull — behind its own
    ///     picture, on the page. It begins there, hidden, so it is never
    ///     simply present in the room having never arrived.
    func open(id: String, url: URL, figure: LiquidDoc.SpatialFigure,
              behind: SIMD3<Float>, facts: AnyView) {
        guard let content, roots[id] == nil else { return }
        let root = Entity()
        // It starts behind the picture it will come out of.
        root.position = behind
        content.add(root)
        roots[id] = root
        homes[id] = behind

        // The facts, at the model's right hand — held back until the
        // model is really through, so a panel never hangs in the room on
        // its own while the bytes are still loading.
        let panel = Entity()
        panel.components.set(ViewAttachmentComponent(rootView: facts))
        panel.position = SIMD3<Float>(0.34, 0, 0)
        panel.isEnabled = false
        root.addChild(panel)
        panels[id] = panel

        // What the hands hold. Nothing of ours writes to this entity's
        // transform, because the manipulation system writes to it.
        let holder = Entity()
        root.addChild(holder)

        Task { @MainActor in
            guard let entity = try? await Entity(contentsOf: url) else { return }
            if figure.upAxis == "Z" {
                entity.transform.rotation =
                    simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
            }
            // Into the scene FIRST. An entity measured before it is
            // added has no world to be measured in and the answer comes
            // back degenerate — and a near-zero measurement makes the
            // scale factor enormous, which is how a 30 cm notebook
            // arrived the size of a room.
            entity.scale = .init(repeating: 1)
            holder.addChild(entity)

            // Then the size: measure, scale, and measure again to check
            // the scaling took. A model whose bounds only settle once it
            // is in the scene is corrected by the second pass; a model
            // already right stops there.
            let wanted = Self.longestSide(for: figure)
            for _ in 0..<2 {
                let extents = entity.visualBounds(relativeTo: holder).extents
                let longest = max(extents.x, max(extents.y, extents.z))
                // Nothing measurable: leave the model at its own scale
                // rather than multiply by a number from nowhere. Most
                // USDZ is authored around a metre, which is wrong-ish;
                // a bad factor is wrong by orders of magnitude.
                guard longest.isFinite, longest > 0.0001 else { break }
                let factor = wanted / longest
                guard factor.isFinite, factor > 0, abs(factor - 1) > 0.01 else { break }
                entity.scale *= factor
            }

            // Lit by the room, and casting into it. The environment
            // weight is the room's full contribution (it carries to
            // descendants), and the grounding shadow is most of what
            // makes an object read as *in* the room rather than pasted
            // over it — in a mixed space ARKit's probe is the real
            // surroundings, so this is the room's own light.
            entity.components.set(EnvironmentLightingConfigurationComponent(
                environmentLightingWeight: 1))
            entity.components.set(GroundingShadowComponent(castsShadow: true))

            // The hands: the system's own manipulation, which is a
            // great deal more than a drag — one hand moves it, turning
            // the hand turns it, two hands scale and rotate it, and it
            // passes from hand to hand, with the system's own audio at
            // each moment. `configureEntity` fits the collision and
            // input to the model's real bounds, so it must run after
            // the sizing above.
            ManipulationComponent.configureEntity(holder)
            if var manipulation = holder.components[ManipulationComponent.self] {
                // A reader who puts an object down means to put it
                // down; the default springs it back to where it began.
                manipulation.releaseBehavior = .stay
                holder.components.set(manipulation)
            }

            // It waits hidden behind the picture, at its own full size.
            // It does not grow from nothing, because a thing that grows
            // from nothing has appeared, and this one was always there,
            // behind the picture that stands for it. `draw(id:to:)`
            // brings it through as the hand goes.
            models[id] = entity
            entity.components.set(OpacityComponent(opacity: 0))

            // The facts wait with it, and fade up once it is through.
            panel.components.set(OpacityComponent(opacity: 0))
            panel.isEnabled = true
        }
    }

    /// Draws an object along with the hand: where it is going, and how
    /// far through the paper it has come.
    ///
    /// - Parameter crossing: 0 while it is still behind the picture, 1
    ///   once it is clear of it. The object fades up across that
    ///   distance rather than over a span of time, so the reveal belongs
    ///   to the hand: stop halfway and it sits halfway. Where the page
    ///   occludes what is behind it this is barely visible; where it
    ///   does not, this *is* the coming-through.
    func draw(id: String, to position: SIMD3<Float>, crossing: Float) {
        guard let root = roots[id] else { return }
        root.position = position
        let shown = min(max(crossing, 0), 1)
        // Eased, so the first millimetres do not flash it into being.
        let opacity = shown * shown * (3 - 2 * shown)
        models[id]?.components.set(OpacityComponent(opacity: opacity))
        if let panel = panels[id] {
            panel.components.set(OpacityComponent(opacity: max(shown - 0.5, 0) * 2))
        }
    }

    /// Lets an object stand where the hand left it, or — if it never
    /// cleared the paper — sends it back into the picture.
    func settle(id: String, at position: SIMD3<Float>, crossing: Float,
                onReturned: @escaping () -> Void) {
        guard crossing > 0.5 else {
            retract(id: id, onReturned: onReturned)
            return
        }
        draw(id: id, to: position, crossing: 1)
    }

    /// Sends an object back the way it came: through the picture, which
    /// takes its colour again as the object arrives. The reverse of the
    /// pull, because the picture and the object are one thing.
    func retract(id: String, onReturned: @escaping () -> Void) {
        guard let root = roots[id], let home = homes[id] else {
            close(id: id)
            onReturned()
            return
        }
        var back = root.transform
        back.translation = home
        root.move(to: back, relativeTo: root.parent,
                  duration: 0.4, timingFunction: .easeIn)
        Entity.animate(.easeIn(duration: 0.4)) {
            models[id]?.components.set(OpacityComponent(opacity: 0))
            panels[id]?.components.set(OpacityComponent(opacity: 0))
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(420))
            self?.close(id: id)
            onReturned()
        }
    }

    func close(id: String) {
        roots[id]?.removeFromParent()
        roots[id] = nil
        models[id] = nil
        panels[id] = nil
        homes[id] = nil
    }

    var standingIDs: Set<String> { Set(roots.keys) }
}

/// The in-situ readers: each a full reading standing in the room where
/// its card stood — hosted the arm-chip way, a live SwiftUI view on an
/// entity — with a slim handle bar above the page for dragging it
/// anywhere, and no timeline hold. One panel per document.
@MainActor
final class ReaderPanels {
    private var content: RealityViewContent?
    private var roots: [String: Entity] = [:]
    /// Where each drag began, by document — cleared when it ends.
    var dragStart: [String: SIMD3<Float>] = [:]
    /// The desk found in the room: a table-classified horizontal
    /// plane, anchored by RealityKit on the arm menu's own tracking
    /// session — never a second session (the Hallway's hard lesson).
    private var deskAnchor: AnchorEntity?
    private var snapTick: EventSubscription?

    func install(in content: RealityViewContent) {
        ReaderHandleComponent.registerComponent()
        ReaderScaleComponent.registerComponent()
        ReaderStripHandleComponent.registerComponent()
        ReaderCloseComponent.registerComponent()
        self.content = content
        let desk = AnchorEntity(.plane(.horizontal, classification: .table,
                                       minimumBounds: SIMD2<Float>(0.4, 0.4)))
        content.add(desk)
        deskAnchor = desk
        // The snap: a flat panel keeps to the desk's surface as the
        // anchor resolves or refines — X and Z stay the reader's, so a
        // drag slides the page across the desk, never off it.
        snapTick = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.snapFlatPanels()
                self?.layEndnoteLines()
            }
        }
    }

    // MARK: The lit endnote's line (16 Nov 2026, Frode)

    /// What the line reads each frame: each reading's lit note and the
    /// paragraph of its mark, where the note's card stands in its strip, and
    /// where that paragraph stands on the page — set by the room.
    var endnoteLink: (_ docID: String) -> (card: CGRect, strip: CGSize, mark: CGRect, page: CGSize)? = { _ in nil }
    private var endnoteLines: [String: ModelEntity] = [:]

    /// A thin line from the lit note's card, at its foot, to the start of the
    /// paragraph holding its mark — following the page as it scrolls, the
    /// strip as it is carried, the reading as it moves or is scaled.
    private func layEndnoteLines() {
        for (docID, root) in roots {
            guard let link = endnoteLink(docID), let strip = strips[docID], let page = pages[docID],
                  link.page.width > 1, link.strip.width > 1 else {
                endnoteLines[docID]?.isEnabled = false
                continue
            }
            let width = page.visualBounds(relativeTo: page).extents.x
            guard width.isFinite, width > 0.01 else { continue }
            let perPoint = width / Float(link.page.width)
            let markY = link.mark.minY + 14
            // A mark scrolled out of the page: no line to nowhere.
            guard markY > 0, markY < link.page.height,
                  link.mark.minX >= 0, link.mark.minX < link.page.width else {
                endnoteLines[docID]?.isEnabled = false
                continue
            }
            let markLocal = SIMD3<Float>(Float(link.mark.minX - link.page.width / 2) * perPoint,
                                         Float(link.page.height / 2 - markY) * perPoint, 0.004)
            let cardLocal = SIMD3<Float>(Float(link.card.midX - link.strip.width / 2) / 1360,
                                         -Float(link.card.maxY - link.strip.height / 2) / 1360, 0.002)
            let from = strip.convert(position: cardLocal, to: nil)
            let to = root.convert(position: markLocal, to: nil)
            let line = endnoteLines[docID] ?? {
                var ink = UnlitMaterial(color: .white)
                ink.blending = .transparent(opacity: 0.85)
                let made = ModelEntity(mesh: .generateCylinder(height: 1, radius: 0.0012), materials: [ink])
                content?.add(made)
                endnoteLines[docID] = made
                return made
            }()
            let span = to - from
            let length = simd_length(span)
            guard length > 0.005 else { line.isEnabled = false; continue }
            line.isEnabled = true
            line.position = (from + to) / 2
            line.orientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: span / length)
            line.scale = SIMD3<Float>(1, length, 1)
        }
        for (docID, line) in endnoteLines where roots[docID] == nil {
            line.removeFromParent()
            endnoteLines[docID] = nil
        }
    }

    /// The desk surface's world height, when the room has offered one.
    private func deskSurfaceY() -> Float? {
        guard let deskAnchor, deskAnchor.isAnchored else { return nil }
        let y = deskAnchor.position(relativeTo: nil).y
        // A believable desk: knee to chest height.
        return (0.3...1.2).contains(y) ? y : nil
    }

    /// The world height a flat page lies at: the desk itself when the
    /// room has shown one, a table's usual height until then.
    private var flatY: Float {
        (deskSurfaceY() ?? Self.tableHeight) + Self.flatClearance
    }
    // A whisper above the wood — enough to never z-fight the
    // passthrough surface, never a visible hover.
    private static let flatClearance: Float = 0.002

    /// Pin and Set Aside for a reading, drawn by the room (which knows the
    /// pile): one button each, set among the pills under the page.
    var pileButton: (_ docID: String, _ setAside: Bool) -> AnyView? = { _, _ in nil }
    /// The pose — upright, drafting board, flat — in the row's middle.
    var poseButton: (_ docID: String) -> AnyView? = { _ in nil }
    /// Focus under a reading (19 Nov 2026), set by the room.
    var focusButton: (_ docID: String) -> AnyView? = { _ in nil }
    /// Author's pad controls under a reading (29 Nov 2026): its bar, given
    /// the reading's Back; its ✕ circle; its pose circle; its A− A+ row; and
    /// whether its Scale is on.
    var padBar: (_ docID: String, _ onBack: @escaping () -> Void) -> AnyView? = { _, _ in nil }
    var padClose: (_ docID: String, _ onClose: @escaping () -> Void) -> AnyView? = { _, _ in nil }
    var padPose: (_ docID: String) -> AnyView? = { _ in nil }
    var padTypeRow: () -> AnyView? = { nil }
    var isScaling: (_ docID: String) -> Bool = { _ in false }

    /// The table under a place, as the room's plane detection finds it:
    /// its top's world height, nil where no table is (set by the room).
    var tableBelow: (SIMD3<Float>) -> Float? = { _ in nil }
    /// The table spot before the reader, and the reader's head (set by
    /// the room, 19 Nov 2026).
    var tableSpot: (_ head: SIMD3<Float>, _ forward: SIMD3<Float>) -> SIMD3<Float>? = { _, _ in nil }
    var headPose: () -> (position: SIMD3<Float>, forward: SIMD3<Float>)? = { nil }

    /// Where a flat page lies (18 Nov 2026, Frode): on whatever table is
    /// under it — a desk, a counter — so carried across the room it lands
    /// on the next one; over no table, at the desk's or a table's height.
    private func flatY(for root: Entity) -> Float {
        tableBelow(root.position(relativeTo: nil)).map { $0 + Self.flatClearance } ?? flatY
    }

    private func snapFlatPanels() {
        for (id, root) in roots where appliedPoses[id] == .flat {
            let target = flatY(for: root)
            if abs(root.position.y - target) > 0.005 {
                root.position.y = target
            }
        }
    }

    /// - Parameter facing: the direction the page's face should look,
    ///   flattened to the floor. Nil leaves it facing the space's own
    ///   front, which is right for a panel that opened where its card
    ///   stood on the wall — the wall faces that way too. A reading
    ///   brought to the reader passes their heading, so the page meets
    ///   them square however they are turned.
    func open(docID: String, at position: SIMD3<Float>,
              facing: SIMD3<Float>? = nil, home: SIMD3<Float>? = nil,
              unfoldingFrom card: SIMD3<Float>? = nil,
              unfoldsPages: Bool = false,
              view: AnyView, above: AnyView? = nil, below: AnyView? = nil,
              onClose: @escaping () -> Void) {
        guard let content else { return }
        // Already open: bring it to the asked place instead.
        if let standing = roots[docID] {
            standing.position = position
            if let facing {
                let turn = Self.yaw(facing: facing)
                yaws[docID] = turn
                standing.orientation = turn
            }
            return
        }
        // Where the card stood — the close flies the reading home.
        origins[docID] = home ?? position
        let root = Entity()
        root.position = position
        if let facing {
            let turn = Self.yaw(facing: facing)
            yaws[docID] = turn
            root.orientation = turn
        }
        // The size the reader last gave this reading (16 Nov 2026); else
        // three fifths of the reading's old size (16 Nov 2026, Frode).
        root.scale = SIMD3<Float>(repeating: Self.savedScales[docID] ?? Self.defaultScale)

        let page = Entity()
        page.components.set(ViewAttachmentComponent(rootView: view))
        root.addChild(page)
        pages[docID] = page
        // What stands above the page (16 Nov 2026): the reading's endnotes,
        // kept 1.5 cm over its top edge as the page and the strip change size.
        var strip: Entity?
        var stripHandle: Entity?
        if let above {
            let made = Entity()
            made.components.set(ViewAttachmentComponent(rootView: above))
            made.position = SIMD3<Float>(0, 0.32, 0.004)
            root.addChild(made)
            strip = made
            strips[docID] = made
            // Its grab bar, along its top edge (16 Nov 2026, Frode): drag it
            // and the notes go where the hand takes them, and stay there.
            var clear = UnlitMaterial()
            clear.color = .init(tint: .white)
            clear.blending = .transparent(opacity: 0.001)
            let handle = ModelEntity(mesh: .generatePlane(width: 0.08, height: 0.008, cornerRadius: 0.004),
                                     materials: [clear])
            handle.components.set(CollisionComponent(shapes: [.generateBox(size: SIMD3<Float>(0.12, 0.03, 0.02))]))
            handle.components.set(InputTargetComponent())
            handle.components.set(HoverEffectComponent())
            handle.components.set(ReaderStripHandleComponent(docID: docID))
            let outline = Entity()
            outline.components.set(ViewAttachmentComponent(rootView: ReaderHandleOutline(width: 0.08 * 1360)))
            outline.position = SIMD3<Float>(0, 0, 0.001)
            handle.addChild(outline)
            handle.isEnabled = false
            made.addChild(handle)
            stripHandle = handle
        }
        // And under it (16 Nov 2026): the reading's concepts, kept 3.5 cm
        // under its foot — clear of Fold, the bar and Scale.
        var shelf: Entity?
        if let below {
            let made = Entity()
            made.components.set(ViewAttachmentComponent(rootView: below))
            made.position = SIMD3<Float>(0, -0.36, 0.004)
            root.addChild(made)
            shelf = made
        }

        // The handle: the system's own kind of grab bar, as an outline
        // (15 Nov 2026, Frode, was a solid white pill), and nearer the page:
        // 1.1 cm under it rather than 2.6. Only it drags, so the page keeps
        // every touch for reading. (Attachments render at ~1360pt/m; an
        // 800pt page is ~0.59m tall.) The bar itself is all but clear, kept
        // as a mesh so the gaze still lights it; the outline rides on it.
        var material = UnlitMaterial()
        material.color = .init(tint: .white)
        material.blending = .transparent(opacity: 0.001)
        // Author's writing pad controls under the page (29 Nov 2026, Frode:
        // "the same controls as Author writing pad and in the same way"; was
        // the row Angle · Fold · grab bar · Focus · Scale of 19 Nov): the
        // grey bar — Gather · Ask · Back · Focus · Scale · Connect — just
        // under the page's foot, a ✕ circle at its left end and the pose
        // circle at its right, the grab bar under it the bar's width. Only
        // the grab bar drags, so the page keeps every touch.
        let padBarEntity = Entity()
        if let view = padBar(docID, { [weak self] in self?.closeActions[docID]?() }) {
            padBarEntity.components.set(ViewAttachmentComponent(rootView: view))
        }
        padBarEntity.position = SIMD3<Float>(0, Self.padBarY, 0.002)
        root.addChild(padBarEntity)
        let closeCircle = Entity()
        if let view = padClose(docID, { [weak self] in self?.closeActions[docID]?() }) {
            closeCircle.components.set(ViewAttachmentComponent(rootView: view))
        }
        root.addChild(closeCircle)
        let poseCircle = Entity()
        if let view = padPose(docID) {
            poseCircle.components.set(ViewAttachmentComponent(rootView: view))
        }
        root.addChild(poseCircle)
        // The grab bar: all but clear, kept as a mesh so the gaze lights it
        // white; the faint outline rides on it. Remade as the bar's width is
        // known.
        let bar = ModelEntity(
            mesh: .generatePlane(width: Self.grabWidth, height: Self.grabHeight, cornerRadius: Self.grabHeight / 2),
            materials: [material])
        bar.position = SIMD3<Float>(0, Self.padBarY - Self.padBarHeight / 2 - Self.grabGap, 0)
        bar.components.set(CollisionComponent(
            shapes: [.generateBox(size: SIMD3<Float>(Self.grabWidth, 0.04, 0.03))]))
        bar.components.set(InputTargetComponent())
        bar.components.set(HoverEffectComponent(.highlight(.init(color: .white, strength: 0.9))))
        bar.components.set(ReaderHandleComponent(docID: docID))
        let outline = Entity()
        outline.components.set(ViewAttachmentComponent(
            rootView: ReaderPadGrabOutline(width: CGFloat(Self.grabWidth) * 1360)))
        outline.position = SIMD3<Float>(0, 0, 0.001)
        bar.addChild(outline)
        root.addChild(bar)
        // Scale on (Author's resize): a white handle at each of the page's
        // corners — dragged away from the page's middle the reading grows,
        // toward it it shrinks — and A− A+ over the page.
        var unlitWhite = UnlitMaterial()
        unlitWhite.color = .init(tint: .white)
        let handles: [ModelEntity] = (0..<4).map { _ in
            let handle = ModelEntity(mesh: .generateSphere(radius: 0.012), materials: [unlitWhite])
            handle.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.035)]))
            handle.components.set(InputTargetComponent())
            handle.components.set(HoverEffectComponent())
            handle.components.set(ReaderScaleComponent(docID: docID))
            handle.isEnabled = false
            root.addChild(handle)
            return handle
        }
        let typeRow = Entity()
        if let view = padTypeRow() {
            typeRow.components.set(ViewAttachmentComponent(rootView: view))
        }
        typeRow.isEnabled = false
        root.addChild(typeRow)
        // One whole document wide (15 Nov 2026, Frode): the bar follows
        // the page's measured width and foot — which change with the view
        // (the Horizontal pages, the margin) — checked twice a second while
        // the reading stands.
        Task { @MainActor [weak self, weak bar, weak page, weak strip, weak stripHandle, weak shelf,
                           weak padBarEntity, weak closeCircle, weak poseCircle, weak typeRow] in
            var grabWidthNow = Self.grabWidth
            while let bar, let page, bar.parent != nil {
                if let holder = bar.parent, let padBarEntity, let closeCircle, let poseCircle, let typeRow {
                    let bounds = page.visualBounds(recursive: false, relativeTo: holder)
                    if bounds.min.y.isFinite {
                        // The bar just under the page's foot, the circles at
                        // its ends, the grab bar under it.
                        let barY = bounds.min.y - Self.padBarGap - Self.padBarHeight / 2
                        let barWidth = max(padBarEntity.visualBounds(recursive: false, relativeTo: padBarEntity).extents.x,
                                           0.22)
                        if abs(padBarEntity.position.y - barY) > 0.002 { padBarEntity.position = [0, barY, 0.002] }
                        let reach = barWidth / 2 + Self.padCircleRadius + 0.015
                        closeCircle.position = [-reach, barY, 0.002]
                        poseCircle.position = [reach, barY, 0.002]
                        let grabY = barY - Self.padBarHeight / 2 - Self.grabGap
                        if abs(bar.position.y - grabY) > 0.002 { bar.position.y = grabY }
                        let width = max(barWidth, 300.0 / 1360)
                        if abs(width - grabWidthNow) > 0.003 {
                            grabWidthNow = width
                            bar.model?.mesh = .generatePlane(width: width, height: Self.grabHeight,
                                                             cornerRadius: Self.grabHeight / 2)
                            bar.components.set(CollisionComponent(
                                shapes: [.generateBox(size: SIMD3<Float>(width, 0.04, 0.03))]))
                            outline.components.set(ViewAttachmentComponent(
                                rootView: ReaderPadGrabOutline(width: CGFloat(width) * 1360)))
                        }
                        // Scale's handles and A− A+, while it is on.
                        let scaling = self?.isScaling(docID) ?? false
                        let corners: [SIMD3<Float>] = [
                            [bounds.min.x, bounds.max.y, 0.01], [bounds.max.x, bounds.max.y, 0.01],
                            [bounds.min.x, bounds.min.y, 0.01], [bounds.max.x, bounds.min.y, 0.01],
                        ]
                        for (handle, corner) in zip(handles, corners) {
                            handle.isEnabled = scaling
                            handle.position = corner
                        }
                        typeRow.isEnabled = scaling
                        typeRow.position = [0, bounds.max.y + 0.012 + Self.typeRowHeight / 2, 0.004]
                    }
                }
                if let strip, let holder = bar.parent {
                    // The notes' own height: the strip's attachment alone, not
                    // its grab bar (which would push itself up each look).
                    let height = strip.visualBounds(recursive: false, relativeTo: strip).extents.y
                    let standing = height > 0.02
                    stripHandle?.isEnabled = standing
                    stripHandle?.position = SIMD3<Float>(0, height / 2 + 0.012, 0.002)
                    // Nothing standing: the next notes come up above the page
                    // again, wherever the last were moved to.
                    if !standing, let self, let docID = self.docID(ofStrip: strip) { self.stripMoved.remove(docID) }
                    if let self, let docID = self.docID(ofStrip: strip), !self.stripMoved.contains(docID) {
                        let top = page.visualBounds(relativeTo: holder).max.y
                        // Clear of A− A+ while Scale is on.
                        let lift: Float = (self.isScaling(docID) ? Self.typeRowHeight + 0.012 : 0)
                        let y = top + 0.015 + lift + height / 2
                        if top.isFinite, abs(strip.position.y - y) > 0.002 || abs(strip.position.x) > 0.002 {
                            strip.position = SIMD3<Float>(0, y, 0.004)
                        }
                    }
                }
                if let shelf, let holder = bar.parent {
                    let foot = page.visualBounds(recursive: false, relativeTo: holder).min.y
                    let height = shelf.visualBounds(relativeTo: shelf).extents.y
                    // Clear of the pad's bar and its grab bar (29 Nov 2026).
                    let y = foot - Self.padBarGap - Self.padBarHeight - Self.grabGap - 0.03 - height / 2
                    if foot.isFinite, abs(shelf.position.y - y) > 0.002 { shelf.position.y = y }
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }

        // (No Fold under the page any more, 15 Nov 2026, Frode: Fold stands
        // in the reading's own foot bar, left of Focus.)
        closeActions[docID] = onClose

        content.add(root)
        roots[docID] = root
        if let card { unfold(root, from: card, pages: unfoldsPages) }
    }

    /// The card unfolding into its reading (9 Nov 2026): the page begins
    /// where the card stood, the card's size and folded flat; it travels to
    /// its place opening out to its full width as a strip, then unfolds to
    /// its full height — a sheet opened along its fold.
    private func unfold(_ root: Entity, from card: SIMD3<Float>, pages: Bool) {
        let open = root.transform
        var folded = open
        folded.translation = card
        if pages {
            // Horizontal (9 Nov 2026): the first page alone, at the card's
            // size, grows to its own as it travels; the reading view then
            // folds the other pages out beside it.
            folded.scale = SIMD3<Float>(repeating: 0.36)
            root.transform = folded
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(16))
                root.move(to: open, relativeTo: root.parent, duration: 0.45, timingFunction: .easeOut)
            }
            return
        }
        folded.scale = SIMD3<Float>(0.24, 0.03, 0.24)
        root.transform = folded
        var strip = open
        // At the reading's own size (a scaled one opens at its scale).
        strip.scale = open.scale * SIMD3<Float>(1, 0.05, 1)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            root.move(to: strip, relativeTo: root.parent, duration: 0.4, timingFunction: .easeOut)
            try? await Task.sleep(for: .milliseconds(400))
            root.move(to: open, relativeTo: root.parent, duration: 0.32, timingFunction: .easeInOut)
        }
    }

    func close(docID: String) {
        strips[docID] = nil
        stripMoved.remove(docID)
        stripStart[docID] = nil
        roots[docID]?.removeFromParent()
        roots[docID] = nil
        pages[docID] = nil
        closeActions[docID] = nil
        yaws[docID] = nil
        dragStart[docID] = nil
        origins[docID] = nil
        closing.remove(docID)
        // Its pose goes with it (19 Nov 2026): reopened, it stands upright
        // where it opens, never back at a place from its last opening.
        appliedPoses[docID] = nil
        uprightY[docID] = nil
        uprightPlace[docID] = nil
        shakeSamples[docID] = nil
        lastShake[docID] = nil
    }

    /// Hands an open reading a fresh attachment, so RealityKit measures
    /// the view again.
    ///
    /// A view attachment takes its size when it is made and keeps it.
    /// The panel that opened on Scrolling is one page wide, so choosing
    /// Horizontal afterwards re-laid the columns inside a page's width
    /// — squeezed, clipped, or gone — while the same book opened while
    /// Horizontal already stood took its full breadth. That was the
    /// difference between a book opened from its journal and a book
    /// opened on its own: not the door it came through, but the moment
    /// of measuring. Replacing the component asks for a new one.
    ///
    /// The reading's own view state (its scroll, its opened stretches)
    /// begins again, which a change of reading view does anyway.
    func remeasure(docID: String, view: AnyView) {
        guard let page = pages[docID] else { return }
        page.components.set(ViewAttachmentComponent(rootView: view))
    }

    /// Where each reading opened — the card's place, and the close's
    /// destination.
    private var origins: [String: SIMD3<Float>] = [:]

    /// The page entity of each open reading, so its attachment can be
    /// replaced when the reading asks to be a different size.
    private var pages: [String: Entity] = [:]

    /// What each reading's ✕ does, by document.
    private var closeActions: [String: () -> Void] = [:]

    /// The close a tapped entity stands for — the ✕ disc or its cross —
    /// or nil when the tap was anything else.
    func closeAction(for entity: Entity) -> (() -> Void)? {
        var node: Entity? = entity
        while let current = node {
            if let mark = current.components[ReaderCloseComponent.self] {
                return closeActions[mark.docID]
            }
            node = current.parent
        }
        return nil
    }

    /// Each panel's own facing, kept so a change of pose composes with
    /// it. Without this, tilting a panel that had been brought round to
    /// the reader would snap it back to face the space's front.
    private var yaws: [String: simd_quatf] = [:]

    /// The turn that points a page's face along a direction, flattened
    /// to the floor: a page leans by its pose, never by a reader's
    /// glance up or down. An attachment's face looks down its own +Z,
    /// so a direction of +Z is no turn at all.
    nonisolated static func yaw(facing direction: SIMD3<Float>) -> simd_quatf {
        let flat = SIMD3<Float>(direction.x, 0, direction.z)
        let length = simd_length(flat)
        guard length > 1e-4 else {
            return simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        }
        let unit = flat / length
        return simd_quatf(angle: atan2(unit.x, unit.z),
                          axis: SIMD3<Float>(0, 1, 0))
    }
    /// Panels mid-flight home, so a second ✕ doesn't double the close.
    private var closing: Set<String> = []

    /// The close with its story told: the panel shrinks and flies back
    /// to where its card stood, and the card settles with a brief squeeze.
    func closeAnimated(docID: String, onClosed: @escaping @MainActor () -> Void) {
        guard let root = roots[docID], !closing.contains(docID) else { return }
        closing.insert(docID)
        var transform = root.transform
        transform.translation = origins[docID] ?? root.position
        transform.scale = SIMD3<Float>(repeating: 0.03)
        root.move(to: transform, relativeTo: nil,
                  duration: 0.32, timingFunction: .easeIn)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(340))
            guard let self else { return }
            self.close(docID: docID)
            onClosed()   // the card returns with the reload
            // A beat for the card to stand again, then the settle.
            try? await Task.sleep(for: .milliseconds(80))
            self.shrink(self.cardEntity(for: docID))
        }
    }

    private typealias MapItemComponent =
        NodeImmersiveView<[EPUBMapItem], AnyView, AnyView>.ItemComponent<EPUBMapItem>

    /// The way a document's card faces in the room, flattened to the floor:
    /// its own turn — a wall's, a Shape's, one turned to the reader once
    /// opened. Nil when the card is not standing.
    func cardFacing(of docID: String) -> SIMD3<Float>? {
        guard let card = cardEntity(for: docID) else { return nil }
        var holder: Entity = card
        var queue = [card]
        while let next = queue.first {
            queue.removeFirst()
            if next.components[EPUBNodeIDComponent.self]?.id == docID { holder = next; break }
            queue += next.children
        }
        var front = holder.orientation(relativeTo: nil).act(SIMD3<Float>(0, 0, 1))
        front.y = 0
        guard simd_length(front) > 1e-4 else { return nil }
        return simd_normalize(front)
    }

    /// The engine-owned card for a document, found by its item.
    private func cardEntity(for docID: String) -> Entity? {
        guard let content else { return nil }
        return content.entities.first {
            $0.components[MapItemComponent.self]?.item.id == docID
        }
    }

    /// The settle: the card squeezes down slightly then springs back to rest.
    private func shrink(_ entity: Entity?) {
        guard let entity else { return }
        let rest = entity.transform
        var small = rest
        small.scale = rest.scale * 0.88
        entity.move(to: small, relativeTo: entity.parent,
                    duration: 0.1, timingFunction: .easeOut)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(105))
            entity.move(to: rest, relativeTo: entity.parent,
                        duration: 0.18, timingFunction: .easeOut)
        }
    }

    /// The Reading Desk's sweep: every panel steps away except the one
    /// being read; nil brings them all back.
    func hideAll(except docID: String?) {
        for (id, root) in roots {
            root.isEnabled = docID == nil || id == docID
        }
    }

    /// The standing height a posed panel returns to, by document.
    private var uprightY: [String: Float] = [:]
    /// Where a reading stood before it was laid on the table before the
    /// reader, to stand there again (19 Nov 2026).
    private var uprightPlace: [String: SIMD3<Float>] = [:]
    /// Each panel's applied pose, so a repeat apply is a no-op.
    private var appliedPoses: [String: PanelPose] = [:]
    /// The reading surface — a table's height.
    private static let tableHeight: Float = 0.75
    /// The drafting board's height and lean.
    private static let tiltedHeight: Float = 0.95
    private static let tiltedAngle: Float = -.pi / 4

    /// Poses the panels: standing where they were, tilted like a
    /// drafting board at 45°, or flat on the table — the page's top
    /// away from the reader either way.
    func applyPoses(_ poses: [String: PanelPose]) {
        for (id, root) in roots {
            let pose = poses[id] ?? .upright
            guard pose != (appliedPoses[id] ?? .upright) else { continue }
            // Leaving upright remembers the standing height once.
            if appliedPoses[id] ?? .upright == .upright {
                uprightY[id] = root.position.y
            }
            // The panel's own facing is kept and the lean composed with
            // it, so a reading brought round to the reader still faces
            // them once it is a drafting board or lying flat. (The lean
            // is about the panel's own x, which the yaw has turned —
            // multiplying in this order is what makes that true.)
            let facing = yaws[id]
                ?? simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
            func leaning(_ angle: Float) -> simd_quatf {
                // NOT `simd_quatf()` for "no lean": that is the zero
                // quaternion, whose matrix has an all-zero basis, and a
                // panel given it collapses to nothing.
                simd_mul(facing, simd_quatf(angle: angle,
                                            axis: SIMD3<Float>(1, 0, 0)))
            }
            switch pose {
            case .upright:
                root.orientation = leaning(0)
                if let place = uprightPlace.removeValue(forKey: id) {
                    root.position = place
                    uprightY[id] = nil
                } else {
                    root.position.y = uprightY.removeValue(forKey: id) ?? 1.35
                }
            case .tilted:
                root.orientation = leaning(Self.tiltedAngle)
                root.position.y = Self.tiltedHeight
            case .flat:
                // On the table before the reader (19 Nov 2026, Frode), its
                // top away from them; with no table near, where it stands.
                if let head = headPose(), let spot = tableSpot(head.position, head.forward) {
                    if uprightPlace[id] == nil {
                        var standing = root.position
                        if let y = uprightY[id] { standing.y = y }
                        uprightPlace[id] = standing
                    }
                    root.position = spot + SIMD3<Float>(0, Self.flatClearance, 0)
                    let turn = Self.yaw(facing: head.position - spot)
                    yaws[id] = turn
                    root.orientation = simd_mul(turn, simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0)))
                } else {
                    root.orientation = leaning(-.pi / 2)
                    root.position.y = flatY(for: root)
                }
            }
            appliedPoses[id] = pose
        }
    }

    /// Turns a panel to face a point — the reader's head while its grab
    /// bar is held — about the vertical only, so a page leaning as a
    /// drafting board or lying flat keeps its lean. The facing is kept as
    /// the panel's own, so when the bar is let go it stays at whatever
    /// angle it last had, and a later change of pose composes with it.
    // MARK: Squared by a shake (16 Nov 2026, Frode)

    /// The room's main axis: the normal of its largest wall, flat — set by
    /// the room; nil before a wall is known, when the space's own axes serve.
    var roomAxis: () -> SIMD3<Float>? = { nil }
    private var shakeSamples: [String: [(time: Double, hand: SIMD3<Float>)]] = [:]
    private var lastShake: [String: Double] = [:]

    /// The hand carrying a reading, sampled: a quick shake — three turns of
    /// direction within 0.8 s, each a centimetre or more, over 4 cm all told
    /// — squares the reading to the reader, at most once a second.
    func carried(docID: String, hand: SIMD3<Float>, head: SIMD3<Float>?) {
        let now = CACurrentMediaTime()
        var samples = (shakeSamples[docID] ?? []).filter { now - $0.time < 0.8 }
        samples.append((now, hand))
        shakeSamples[docID] = samples
        // Billboarded while held (19 Nov 2026, Frode), eased so it never
        // swivels — unless a shake squared it this hold.
        if let head, !squaredThisHold.contains(docID) { ease(docID: docID, toward: head) }
        guard let head, now - (lastShake[docID] ?? 0) > 1, Self.isShake(samples.map(\.hand)) else { return }
        lastShake[docID] = now
        shakeSamples[docID] = []
        squaredThisHold.insert(docID)
        square(docID: docID, toward: head)
    }

    /// Readings squared by a shake during the hold now: they keep it.
    private var squaredThisHold: Set<String> = []

    /// The hold over: the next one billboards again.
    func endCarry() { squaredThisHold = [] }

    /// A step of the turn toward a point, about the vertical only — a
    /// fifth of the way each move, so the page follows the reader smoothly.
    private func ease(docID: String, toward point: SIMD3<Float>) {
        guard let root = roots[docID] else { return }
        var toHead = point - root.position(relativeTo: nil)
        toHead.y = 0
        guard simd_length(toHead) > 0.05 else { return }
        let target = Self.yaw(facing: toHead)
        // A reading opened where its card stood has no turn of its own yet:
        // it starts from the space's front, as applyPoses takes it, so even
        // the first move eases rather than snapping round.
        let current = yaws[docID] ?? simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        let facing = simd_slerp(current, target, 0.2)
        yaws[docID] = facing
        let lean: Float = switch appliedPoses[docID] ?? .upright {
        case .upright: 0
        case .tilted: Self.tiltedAngle
        case .flat: -.pi / 2
        }
        root.orientation = simd_mul(facing, simd_quatf(angle: lean, axis: SIMD3<Float>(1, 0, 0)))
    }

    nonisolated static func isShake(_ points: [SIMD3<Float>]) -> Bool {
        guard points.count >= 6 else { return false }
        // Along whichever axis the hand ranged most.
        let mins = points.reduce(points[0]) { simd_min($0, $1) }
        let maxs = points.reduce(points[0]) { simd_max($0, $1) }
        let range = maxs - mins
        let axis = range.x >= range.y && range.x >= range.z ? 0 : (range.y >= range.z ? 1 : 2)
        guard range[axis] >= 0.04 else { return false }
        var turns = 0, heading: Float = 0, run: Float = 0
        for (a, b) in zip(points, points.dropFirst()) {
            let step = b[axis] - a[axis]
            if heading == 0 || (step > 0) == (heading > 0) {
                if step != 0, heading == 0 { heading = step }
                run += abs(step)
            } else if run >= 0.01 {
                turns += 1
                heading = step
                run = abs(step)
            } else {
                run += abs(step)
            }
        }
        return turns >= 3
    }

    /// Faces the reader, turned to the nearest of the room's four main
    /// directions — square to its walls, never at the odd angle the hand
    /// left it.
    func square(docID: String, toward head: SIMD3<Float>) {
        guard let root = roots[docID] else { return }
        var toHead = head - root.position(relativeTo: nil)
        toHead.y = 0
        guard simd_length(toHead) > 1e-3 else { return }
        toHead = simd_normalize(toHead)
        var axis = roomAxis() ?? SIMD3<Float>(0, 0, 1)
        axis.y = 0
        axis = simd_length(axis) > 1e-3 ? simd_normalize(axis) : SIMD3<Float>(0, 0, 1)
        let across = SIMD3<Float>(axis.z, 0, -axis.x)
        let facing = [axis, -axis, across, -across].max { simd_dot($0, toHead) < simd_dot($1, toHead) } ?? axis
        let turn = Self.yaw(facing: facing)
        yaws[docID] = turn
        let lean: Float = switch appliedPoses[docID] ?? .upright {
        case .upright: 0
        case .tilted: Self.tiltedAngle
        case .flat: -.pi / 2
        }
        // Set at once: the hand still carries the page, and an eased move of
        // the whole transform would fight it for the place.
        root.orientation = simd_mul(turn, simd_quatf(angle: lean, axis: SIMD3<Float>(1, 0, 0)))
    }

    func turn(docID: String, toward point: SIMD3<Float>) {
        guard let root = roots[docID] else { return }
        let facing = Self.yaw(facing: point - root.position(relativeTo: nil))
        yaws[docID] = facing
        let lean: Float = switch appliedPoses[docID] ?? .upright {
        case .upright: 0
        case .tilted: Self.tiltedAngle
        case .flat: -.pi / 2
        }
        root.orientation = simd_mul(facing, simd_quatf(angle: lean, axis: SIMD3<Float>(1, 0, 0)))
    }

    /// The panel a touched entity belongs to — the handle bar answers,
    /// walking up parents.
    /// Move and Scale, word pills (16 Nov 2026, Frode: "sometimes icons are
    /// not what we need"): each 4.4 × 1.6 cm.
    static let buttonWidth: Float = 0.044
    static let buttonHeight: Float = 0.016
    /// The row under a reading (19 Nov 2026, Frode's sketch): Angle · Fold ·
    /// the grab bar · Focus · Scale, 8 mm apart, the bar in the middle.
    static let grabWidth: Float = 0.153
    static let foldWidth: Float = 0.058
    static let rowGap: Float = 0.008
    static let foldX: Float = -(grabWidth / 2 + rowGap + foldWidth / 2)
    static let angleX: Float = foldX - foldWidth / 2 - rowGap - buttonWidth / 2
    static let focusX: Float = grabWidth / 2 + rowGap + buttonWidth / 2
    static let scaleX: Float = focusX + buttonWidth + rowGap
    /// Author's pad controls (29 Nov 2026), in metres at 1360 points to
    /// the metre: the 56-point bar, 4 mm under the page; the 48-point
    /// circles; the grab bar 12 mm tall, 2.2 cm under the bar's middle line;
    /// A− A+ 38 points tall.
    static let padBarHeight: Float = 56.0 / 1360
    static let padBarGap: Float = 0.004
    static let padBarY: Float = -0.32
    static let padCircleRadius: Float = 24.0 / 1360
    static let grabHeight: Float = 0.012
    static let grabGap: Float = 0.022
    static let typeRowHeight: Float = 38.0 / 1360
    /// An open reading's size when the reader has given it none.
    private static let defaultScale: Float = 0.6
    /// How small and large a reading may be made.
    private static let scaleRange: ClosedRange<Float> = 0.4...3

    /// Each reading's own size, kept between sessions, by document.
    private static var savedScales: [String: Float] {
        get { (UserDefaults.standard.dictionary(forKey: "visionReaderScales") as? [String: Double] ?? [:]).mapValues(Float.init) }
        set { UserDefaults.standard.set(newValue.mapValues(Double.init), forKey: "visionReaderScales") }
    }

    /// A scale drag's start: the reading's scale and the hand's distance
    /// from the page's middle, by document.
    private var scaleStart: [String: (scale: Float, distance: Float)] = [:]

    /// A reading's endnotes strip, for the line from a lit note.
    func strip(of docID: String) -> Entity? { strips[docID] }

    /// Each reading's endnotes strip, and the ones the reader has moved.
    private var strips: [String: Entity] = [:]
    private var stripMoved: Set<String> = []
    private var stripStart: [String: SIMD3<Float>] = [:]

    private func docID(ofStrip strip: Entity) -> String? {
        strips.first { $0.value === strip }?.key
    }

    /// The reading an endnotes grab bar belongs to.
    func stripHandle(for entity: Entity) -> String? {
        entity.components[ReaderStripHandleComponent.self]?.docID
    }

    /// The notes carried by their bar: `travel` is the hand's, in the
    /// room's metres, turned into the reading's own axes and scale.
    func moveStrip(docID: String, travel: SIMD3<Float>) {
        guard let strip = strips[docID], let root = roots[docID] else { return }
        let start = stripStart[docID] ?? strip.position
        stripStart[docID] = start
        stripMoved.insert(docID)
        strip.position = start + root.convert(direction: travel, from: nil)
    }

    func endStripMove(docID: String) {
        stripStart[docID] = nil
    }

    /// Where a definition set aside off this reading first stands (29 Nov
    /// 2026): beside the page on the side asked, 3 cm clear of its edge,
    /// the reading's scale and facing, each further card on that side
    /// under the last.
    func asidePose(docID: String, side: Float, index: Int) -> simd_float4x4? {
        guard let root = roots[docID], let page = pages[docID] else { return nil }
        let bounds = page.visualBounds(recursive: false, relativeTo: root)
        guard bounds.max.x.isFinite else { return nil }
        let halfCard: Float = 170.0 / 1360
        let x = side < 0 ? bounds.min.x - 0.03 - halfCard : bounds.max.x + 0.03 + halfCard
        let y = bounds.max.y - 0.12 - Float(index) * 0.24
        let place = root.convert(position: SIMD3<Float>(x, y, 0), to: nil)
        return Transform(scale: root.scale(relativeTo: nil),
                         rotation: root.orientation(relativeTo: nil), translation: place).matrix
    }

    /// The reading a scale dot belongs to.
    func scaleDot(for entity: Entity) -> String? {
        entity.components[ReaderScaleComponent.self]?.docID
    }

    /// The scale dot dragged to `hand` (the room's metres): the reading
    /// scaled by how much further from — or nearer to — its middle the hand
    /// is than when the drag began, in the page's own plane.
    func scale(docID: String, hand: SIMD3<Float>) {
        guard let root = roots[docID] else { return }
        let middle = root.position(relativeTo: nil)
        let normal = root.orientation(relativeTo: nil).act(SIMD3<Float>(0, 0, 1))
        var offset = hand - middle
        offset -= simd_dot(offset, normal) * normal
        let distance = simd_length(offset)
        guard distance > 0.01 else { return }
        if scaleStart[docID] == nil { scaleStart[docID] = (root.scale.x, distance) }
        guard let start = scaleStart[docID] else { return }
        let next = min(max(start.scale * distance / start.distance, Self.scaleRange.lowerBound),
                       Self.scaleRange.upperBound)
        root.scale = SIMD3<Float>(repeating: next)
    }

    /// The scale drag let go: the size kept for this reading.
    func endScale(docID: String) {
        scaleStart[docID] = nil
        guard let root = roots[docID] else { return }
        var saved = Self.savedScales
        saved[docID] = root.scale.x
        Self.savedScales = saved
    }

    func panel(for entity: Entity) -> (docID: String, root: Entity)? {
        var node: Entity? = entity
        while let current = node {
            if let handle = current.components[ReaderHandleComponent.self],
               let root = roots[handle.docID] {
                return (handle.docID, root)
            }
            node = current.parent
        }
        return nil
    }

    /// World-space centre of the panel root for the given document,
    /// or nil if the panel is not currently installed.
    func worldPosition(of docID: String) -> SIMD3<Float>? {
        roots[docID]?.position(relativeTo: nil)
    }

    /// World-space TOP edge of the panel — half the panel's real-world
    /// height (~0.30m) above its centre — for line attachments.
    func worldTopPosition(of docID: String) -> SIMD3<Float>? {
        guard let root = roots[docID] else { return nil }
        // Half the page's height, at the size the reader gave it.
        return root.position(relativeTo: nil) + SIMD3<Float>(0, 0.30 * root.scale.y, 0)
    }

    /// How wide the page really is, in metres — the attachment's own
    /// measure, and the only honest one. A reading rendered at 640
    /// points and one rendered at 3900 both report their own width, so
    /// nothing has to assume a points-per-metre figure.
    func pageWidthInMetres(of docID: String) -> Float? {
        guard let page = pages[docID] else { return nil }
        let width = page.visualBounds(relativeTo: page).extents.x
        return width.isFinite && width > 0.01 ? width : nil
    }

    /// Which way the page faces, in the room: its own +Z, turned by
    /// whatever pose and facing it has. "Out of the page" is this.
    func pageNormal(of docID: String) -> SIMD3<Float>? {
        guard let root = roots[docID] else { return nil }
        return root.orientation(relativeTo: nil).act(SIMD3<Float>(0, 0, 1))
    }

    /// A point given in the **page's own space** — x across the page, y
    /// up it, z out of its face — in the room's terms.
    ///
    /// This is how anything lifted off a reading finds its place. A
    /// panel may be standing, leaning like a drafting board, or lying
    /// flat on the table, and its own axes go with it: only while it
    /// stands does "out of the page" point at the reader. Asking the
    /// entity to convert the point is the whole answer, and it costs
    /// nothing.
    func worldPoint(of docID: String,
                    inPageSpace point: SIMD3<Float>) -> SIMD3<Float>? {
        guard let root = roots[docID] else { return nil }
        return root.convert(position: point, to: nil)
    }

    /// The panel's root — what Transpoint hangs its cards and lines on,
    /// so they go wherever the page goes, in whatever pose.
    func root(of docID: String) -> Entity? { roots[docID] }
}

/// Transpoint, in honour of Ted Nelson's transpointing windows — with
/// the time his windows left out. A citation looks back, so the works a
/// document cites stand **behind** it (`Transpoint.behind`, 5 cm), as
/// older works stand deeper in the Hallway, and to either side, oldest
/// first.
///
/// Every citation between the documents on stage is a line — the page's
/// to its sources, and the sources' among themselves and back to the
/// page. Each end meets its document as the document stands: a closed
/// work (a card) at its side — the cited section's row when known, the
/// title when not — and an open one (a reading panel) at the citing
/// passage on the citing side, the cited section on the cited side,
/// level with it on the page's edge while it is in view.
///
/// The cards hang on the reading panel's root, in the page's own space,
/// so a moved, tilted or flattened page carries its past with it. The
/// lines span panels, so they live in the room's own space.
@MainActor
final class TranspointLayer {
    /// What the layer asks of the room, each frame.
    struct Lookup {
        /// An open reading's panel root, or nil while the document is
        /// closed (or hidden).
        let root: (String) -> Entity?
        /// A page's real width in metres, once the attachment knows it.
        let pageWidth: (String) -> Float?
        /// A page's size in its own points.
        let pageSize: (String) -> CGSize?
        /// A passage's frame on its page, in the page's points.
        let paragraphFrame: (_ docID: String, _ paragraphID: String) -> CGRect?
    }

    private struct Place {
        var centre: SIMD3<Float>
        var heightPoints: CGFloat
    }

    private var subscription: EventSubscription?
    /// The cards, on the page's root.
    private var container: Entity?
    /// The lines, in the room.
    private var lineRoot: Entity?
    private var cards: [String: Entity] = [:]
    private var places: [String: Place] = [:]
    private var lines: [String: ModelEntity] = [:]
    private var cardMetresPerPoint: [String: Float] = [:]
    private var works: [String: TranspointWork] = [:]
    /// The works as first laid out, oldest first.
    private var ordered: [TranspointWork] = []
    private var links: [TranspointLink] = []
    private(set) var docID: String?
    private var lookup: Lookup?
    private var laidOutWidth: Float = 0

    /// Attachments render at about this many points to the metre.
    private static let pointsPerMetre: Float = 1360
    /// The reading panel's height, in its points (MapReaderPanel).
    private static let pageHeightPoints: Float = 800
    /// The page's own width before the attachment has measured itself.
    private static let fallbackPageWidth: Float = 640 / pointsPerMetre
    /// Air between the page's edge and the first column, between
    /// columns, and between cards in a column.
    private static let gapFromPage: Float = 0.05
    private static let columnGap: Float = 0.03
    private static let rowGap: Float = 0.018
    /// How far below the page a column may run before the next begins.
    private static let columnOverhang: Float = 0.18
    /// The page's title bar above and foot bar below: a passage under
    /// either is out of view.
    private static let hiddenTop: CGFloat = 70
    private static let hiddenBottom: CGFloat = 80
    /// A passage's line meets it level with its first line of words.
    private static let firstLine: CGFloat = 14

    func install(in content: RealityViewContent) {
        let lineRoot = Entity()
        lineRoot.name = "transpoint.lines"
        content.add(lineRoot)
        self.lineRoot = lineRoot
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func show(docID: String, works: [TranspointWork], links: [TranspointLink],
              lookup: Lookup, card: (TranspointWork) -> AnyView) {
        clear()
        guard let root = lookup.root(docID) else { return }
        self.docID = docID
        self.works = Dictionary(works.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.ordered = works
        self.links = links
        self.lookup = lookup
        let container = Entity()
        container.name = "transpoint"
        root.addChild(container)
        self.container = container
        for work in works {
            let entity = Entity()
            entity.components.set(ViewAttachmentComponent(rootView: card(work)))
            container.addChild(entity)
            cards[work.id] = entity
        }
        layout(works, pageWidth: lookup.pageWidth(docID) ?? Self.fallbackPageWidth)
    }

    func clear() {
        container?.removeFromParent()
        container = nil
        for line in lines.values { line.removeFromParent() }
        lines = [:]
        cards = [:]
        places = [:]
        cardMetresPerPoint = [:]
        works = [:]
        ordered = []
        links = []
        docID = nil
        lookup = nil
        laidOutWidth = 0
    }

    /// A card's place in the room, for opening its work in front of it.
    func worldPosition(of workID: String) -> SIMD3<Float>? {
        cards[workID]?.position(relativeTo: nil)
    }

    /// Oldest first, alternating sides, each side top-down; a column
    /// that runs too far below the page starts another further out.
    private func layout(_ ordered: [TranspointWork], pageWidth: Float) {
        laidOutWidth = pageWidth
        let top = Self.pageHeightPoints / Self.pointsPerMetre / 2
        let cardWidth = Float(TranspointCard.width) / Self.pointsPerMetre
        var column: [Float: Int] = [-1: 0, 1: 0]
        var y: [Float: Float] = [-1: top, 1: top]
        for (index, work) in ordered.enumerated() {
            let side: Float = index.isMultiple(of: 2) ? -1 : 1
            let heightPoints = TranspointCard.height(for: work)
            let height = Float(heightPoints) / Self.pointsPerMetre
            if y[side, default: top] < top,
               y[side, default: top] - height < -top - Self.columnOverhang {
                column[side, default: 0] += 1
                y[side] = top
            }
            let x = side * (pageWidth / 2 + Self.gapFromPage + cardWidth / 2
                            + Float(column[side, default: 0]) * (cardWidth + Self.columnGap))
            let centre = SIMD3<Float>(x, y[side, default: top] - height / 2, -Transpoint.behind)
            y[side] = y[side, default: top] - height - Self.rowGap
            cards[work.id]?.position = centre
            places[work.id] = Place(centre: centre, heightPoints: heightPoints)
        }
    }

    private func tick() {
        guard let docID, let lookup, container != nil else { return }
        // The page measured itself, or was measured afresh (the margin,
        // a change of view): the cards keep their distance from its edge.
        if let width = lookup.pageWidth(docID), abs(width - laidOutWidth) > 0.01 {
            layout(ordered, pageWidth: width)
        }
        var live = Set<String>()
        for link in links {
            guard let fromCentre = centre(of: link.from),
                  let toCentre = centre(of: link.to) else { continue }
            let fromOpen = lookup.root(link.from) != nil
            let toOpen = lookup.root(link.to) != nil
            // The citing end: its passage while its page is open (no
            // passage in view, no line), its side while it is a card.
            let start: SIMD3<Float>?
            if fromOpen {
                start = pagePoint(of: link.from, at: link.paragraphID, toward: toCentre,
                                  passageRequired: link.paragraphID != nil)
            } else {
                start = cardPoint(of: link.from, rowY: TranspointCard.titleRow, toward: toCentre)
            }
            guard let start else { continue }
            // The cited end: its section on the open page, else the
            // page's side; on a card, the section's row, else the title.
            let end: SIMD3<Float>?
            if toOpen {
                end = pagePoint(of: link.to, at: link.sectionID, toward: start,
                                passageRequired: false)
            } else if let work = works[link.to] {
                end = cardPoint(of: link.to,
                                rowY: TranspointCard.rowCentre(for: link.sectionID, in: work),
                                toward: start)
            } else {
                end = nil
            }
            guard let end else { continue }
            // A closed citing work meets every line at the same place:
            // one line per landing, not one per passage.
            let fromKey = fromOpen ? (link.paragraphID ?? "") : "card"
            let toKey = toOpen ? "page|\(link.sectionID ?? "")" : "card|\(link.sectionID ?? "")"
            let key = "\(link.from)|\(fromKey)>\(link.to)|\(toKey)"
            guard live.insert(key).inserted else { continue }
            let line: ModelEntity
            if let existing = lines[key] {
                line = existing
            } else {
                line = Self.makeLine(landsOnSection: link.sectionID != nil)
                lineRoot?.addChild(line)
                lines[key] = line
            }
            Self.place(line, from: start, to: end)
        }
        for (key, line) in lines where !live.contains(key) {
            line.isEnabled = false
        }
    }

    /// Where a document stands in the room: its open page, else its card.
    private func centre(of id: String) -> SIMD3<Float>? {
        if let root = lookup?.root(id) { return root.position(relativeTo: nil) }
        return cards[id]?.position(relativeTo: nil)
    }

    /// A point on an open page's edge — the edge facing `toward` — level
    /// with a passage while it is in view. Without one (or out of view)
    /// the edge's middle, unless the passage is the whole point.
    private func pagePoint(of id: String, at paragraphID: String?,
                           toward other: SIMD3<Float>,
                           passageRequired: Bool) -> SIMD3<Float>? {
        guard let lookup, let root = lookup.root(id),
              let size = lookup.pageSize(id), size.width > 1 else { return nil }
        let width = lookup.pageWidth(id) ?? Self.fallbackPageWidth
        let metresPerPoint = width / Float(size.width)
        let side: Float = root.convert(position: other, from: nil).x >= 0 ? 1 : -1
        var y: Float = 0
        if let paragraphID, let frame = lookup.paragraphFrame(id, paragraphID),
           case let lineY = frame.minY + Self.firstLine,
           lineY > Self.hiddenTop, lineY < size.height - Self.hiddenBottom {
            y = Float(size.height / 2 - lineY) * metresPerPoint
        } else if passageRequired {
            return nil
        }
        return root.convert(position: SIMD3<Float>(side * width / 2, y, 0.002), to: nil)
    }

    /// A point on a card's side — the side facing `toward` — at a row.
    private func cardPoint(of id: String, rowY: CGFloat,
                           toward other: SIMD3<Float>) -> SIMD3<Float>? {
        guard let container, let place = places[id] else { return nil }
        let cardWidth = Float(TranspointCard.width) / Self.pointsPerMetre
        let local = container.convert(position: other, from: nil)
        let side: Float = local.x >= place.centre.x ? 1 : -1
        let point = place.centre + SIMD3<Float>(
            side * cardWidth / 2,
            Float(place.heightPoints / 2 - rowY) * metresPerPoint(ofCard: id),
            0)
        return container.convert(position: point, to: nil)
    }

    /// A card's own measure once it has laid out; the usual figure
    /// until then.
    private func metresPerPoint(ofCard id: String) -> Float {
        if let known = cardMetresPerPoint[id] { return known }
        guard let card = cards[id], card.scene != nil else { return 1 / Self.pointsPerMetre }
        let width = card.visualBounds(relativeTo: card).extents.x
        guard width.isFinite, width > 0.05 else { return 1 / Self.pointsPerMetre }
        let measured = width / Float(TranspointCard.width)
        cardMetresPerPoint[id] = measured
        return measured
    }

    /// A line that lands on a section reads strong; one to a whole work,
    /// faint — known, but not where.
    private static func makeLine(landsOnSection: Bool) -> ModelEntity {
        var material = UnlitMaterial()
        material.color = .init(tint: landsOnSection
            ? XRColourRoles.citationLine.uiColor
            : UIColor(white: 1, alpha: 0.40))
        let thickness: Float = landsOnSection ? 0.0018 : 0.0012
        return ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(1, thickness, thickness)),
            materials: [material])
    }

    private static func place(_ entity: ModelEntity,
                              from a: SIMD3<Float>, to b: SIMD3<Float>) {
        let difference = b - a
        let length = simd_length(difference)
        guard length > 0.005 else { entity.isEnabled = false; return }
        entity.isEnabled = true
        entity.position = (a + b) / 2
        entity.scale = SIMD3<Float>(length, 1, 1)
        let direction = difference / length
        let axis = simd_cross(SIMD3<Float>(1, 0, 0), direction)
        let axisLength = simd_length(axis)
        let dot = simd_dot(SIMD3<Float>(1, 0, 0), direction)
        entity.orientation = axisLength < 1e-6
            ? simd_quatf(angle: dot < 0 ? .pi : 0, axis: SIMD3<Float>(0, 1, 0))
            : simd_quatf(angle: acos(max(-1, min(1, dot))), axis: axis / axisLength)
    }
}

/// One cited work standing behind a Transpoint page: its title and
/// byline, and — when the library holds it — its sections, the ones
/// this page cites marked. Every height is fixed, so the lines know
/// where each row is without measuring.
struct TranspointCard: View {
    @Environment(VisionModel.self) private var model
    let work: TranspointWork
    /// Open the work — at a section, or from its start.
    let onOpen: (String?) -> Void

    static let width: CGFloat = 340
    static let header: CGFloat = 92
    static let row: CGFloat = 30
    static let acquireRow: CGFloat = 46
    static let bottom: CGFloat = 12
    /// Where a line meets a card when no section is known: its title.
    static let titleRow: CGFloat = 34

    static func height(for work: TranspointWork) -> CGFloat {
        header + (work.isInLibrary ? CGFloat(work.sections.count) * row : acquireRow) + bottom
    }

    /// Where a line lands on the card, down from its top: the cited
    /// section's row, or the title when the section is not known.
    static func rowCentre(for sectionID: String?, in work: TranspointWork) -> CGFloat {
        if let sectionID, let index = work.sections.firstIndex(where: { $0.id == sectionID }) {
            return header + (CGFloat(index) + 0.5) * row
        }
        return titleRow
    }

    private var landed: Set<String> { Set(work.origins.compactMap(\.sectionID)) }

    private var byline: String {
        [work.authors, work.year.map(String.init) ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { onOpen(nil) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(work.title)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        if let warning = ReferenceStatus.standingWarning(
                            doi: work.doi, title: work.title, year: work.year) {
                            Text(warning.text)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(warning.tone == .alarm
                                                           ? XRColourRoles.warningAlarm.color
                                                           : XRColourRoles.warningCaution.color))
                        }
                        Text(byline)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(height: Self.header, alignment: .top)
            if work.isInLibrary {
                let topLevel = work.sections.map(\.level).min() ?? 1
                ForEach(work.sections) { section in
                    let cited = landed.contains(section.id)
                    Button { onOpen(section.id) } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(cited ? XRColourRoles.citedDot.color
                                            : Color.secondary.opacity(0.35))
                                .frame(width: 6, height: 6)
                            Text(section.title)
                                .font(.system(size: 13, weight: cited ? .semibold : .regular))
                                .lineLimit(1)
                        }
                        .padding(.leading, 16 + CGFloat(section.level - topLevel) * 14)
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(height: Self.row)
                }
            } else {
                HStack {
                    Text("Not in your library")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let key = work.citationKey {
                        if model.acquisitionIDs.contains(key) {
                            Label("Listed", systemImage: "checkmark")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        } else {
                            Button("Acquire") {
                                model.requestAcquisition(key: key, title: work.title,
                                                         author: work.authors, year: work.year,
                                                         doi: work.doi)
                            }
                            .controlSize(.small)
                            .disabled(model.index.folderURL == nil)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: Self.acquireRow)
            }
        }
        .padding(.bottom, Self.bottom)
        .frame(width: Self.width, height: Self.height(for: work), alignment: .top)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 18))
        // A work in the references the text never cites stands quieter:
        // it has no line to draw.
        .opacity(work.origins.isEmpty ? 0.55 : 1)
    }
}

/// Draws faint lines from each open reader panel to the hallway cards
/// it cites. Separate from the engine's connection system so the
/// panel-to-wall direction reads distinctly and needs no selection gate.
@MainActor
private final class CitationLineManager {
    private var root: Entity?
    private var lineEntities: [String: ModelEntity] = [:]

    func install(in content: RealityViewContent) {
        let r = Entity()
        content.add(r)
        root = r
    }

    /// Replaces the full line set for the current open docs × cited
    /// items, placing each line in the same pass as creation.
    func rebuild(docCitations: [String: Set<String>],
                 items: [EPUBMapItem],
                 readerPanels: ReaderPanels,
                 readingDeskDocID: String?) {
        guard let root else { return }
        for line in lineEntities.values { line.removeFromParent() }
        lineEntities = [:]
        guard readingDeskDocID == nil else { return }
        let itemPos = Dictionary(uniqueKeysWithValues: items.compactMap { item in
            item.position.map { (item.id, $0) }
        })
        for (docID, citedIDs) in docCitations {
            guard let panelPos = readerPanels.worldTopPosition(of: docID) else { continue }
            for hallwayID in citedIDs {
                guard let wallPos = itemPos[hallwayID] else { continue }
                let key = "\(docID)∥\(hallwayID)"
                let line = makeLineEntity()
                positionLine(line, from: panelPos, to: wallPos)
                root.addChild(line)
                lineEntities[key] = line
            }
        }
    }

    /// Repositions existing lines without recreating entities — called
    /// when panel poses change or items update their positions.
    func updatePositions(docCitations: [String: Set<String>],
                         items: [EPUBMapItem],
                         readerPanels: ReaderPanels) {
        let itemPos = Dictionary(uniqueKeysWithValues: items.compactMap { item in
            item.position.map { (item.id, $0) }
        })
        for (key, line) in lineEntities {
            let parts = key.components(separatedBy: "∥")
            guard parts.count == 2,
                  let panelPos = readerPanels.worldTopPosition(of: parts[0]),
                  let wallPos = itemPos[parts[1]] else {
                line.isEnabled = false
                continue
            }
            positionLine(line, from: panelPos, to: wallPos)
        }
    }

    private func makeLineEntity() -> ModelEntity {
        // Grey and faint, as the room's other relation lines.
        FadingLine.make(tint: UIColor(white: 0.72, alpha: 1), opacity: 0.22, thickness: FadingLine.thick)
    }

    private func positionLine(_ entity: ModelEntity,
                              from a: SIMD3<Float>, to b: SIMD3<Float>) {
        let diff = b - a
        let dist = simd_length(diff)
        guard dist > 0.05 else { entity.isEnabled = false; return }
        entity.isEnabled = true
        entity.position = (a + b) / 2
        entity.scale = SIMD3<Float>(dist, 1, 1)
        let norm = diff / dist
        let dot = simd_dot(SIMD3<Float>(1, 0, 0), norm)
        let cross = simd_cross(SIMD3<Float>(1, 0, 0), norm)
        let crossLen = simd_length(cross)
        entity.orientation = crossLen < 1e-6
            ? simd_quatf(angle: dot < 0 ? Float.pi : 0, axis: SIMD3<Float>(0, 1, 0))
            : simd_quatf(angle: acos(max(-1, min(1, dot))),
                         axis: simd_normalize(cross))
    }
}

/// Per-document colored lines drawn from each selected article to every
/// shared citation (3+ selected). Lines follow cards live each frame
/// by querying EPUBNodeIDComponent world positions.
@MainActor
private final class SelectedCitationLines: MapLineLayer {
    private var root: Entity?

    private struct LineData {
        let line: ModelEntity
        let fromID: String
        let toID: String
    }
    private var lineData: [LineData] = []
    /// Each line's ends as last laid, so a still line is left alone.
    private let ends = LineEnds()

    static let palette: [UIColor] = XRColourRoles.selectedCitationLines.map(\.uiColor)

    func install(in content: RealityViewContent) {
        EPUBNodeIDComponent.registerComponent()
        let r = Entity()
        content.add(r)
        root = r
    }

    func rebuild(items: [EPUBMapItem]) {
        guard let root else { return }
        for data in lineData { data.line.removeFromParent() }
        ends.reset()
        lineData = []

        let articles = items.filter { $0.kind == .article && $0.isSelected }
        guard articles.count >= 2 else { return }
        let shared = items.filter { $0.isShared }
        guard !shared.isEmpty else { return }

        for (idx, article) in articles.enumerated() {
            guard let fromPos = article.position else { continue }
            let color = Self.palette[idx % Self.palette.count]
            for citation in shared {
                guard article.citedIDs.contains(citation.id),
                      let toPos = citation.position else { continue }
                let line = makeLine(from: fromPos, to: toPos, color: color)
                root.addChild(line)
                lineData.append(LineData(line: line, fromID: article.id, toID: citation.id))
            }
        }
    }

    var needsPositions: Bool { !lineData.isEmpty }

    func relayout(positions: [String: SIMD3<Float>]) {
        for data in lineData {
            guard let from = positions[data.fromID],
                  let to = positions[data.toID],
                  ends.moved(data.line, from, to) else { continue }
            positionLine(data.line, from: from, to: to)
        }
    }

    private func positionLine(_ line: ModelEntity,
                               from: SIMD3<Float>, to: SIMD3<Float>) {
        let diff = to - from
        let dist = simd_length(diff)
        guard dist > 0.01 else { line.isEnabled = false; return }
        line.isEnabled = true
        line.position = (from + to) / 2
        line.scale = SIMD3<Float>(dist, 1, 1)
        let norm = diff / dist
        let dot = simd_dot(SIMD3<Float>(1, 0, 0), norm)
        let cross = simd_cross(SIMD3<Float>(1, 0, 0), norm)
        let crossLen = simd_length(cross)
        line.orientation = crossLen < 1e-6
            ? simd_quatf(angle: dot < 0 ? Float.pi : 0, axis: SIMD3<Float>(0, 1, 0))
            : simd_quatf(angle: acos(max(-1, min(1, dot))), axis: simd_normalize(cross))
    }

    private func makeLine(from: SIMD3<Float>, to: SIMD3<Float>,
                          color: UIColor) -> ModelEntity {
        let line = FadingLine.make(tint: color, opacity: 1, thickness: FadingLine.thick)
        positionLine(line, from: from, to: to)
        return line
    }
}

// MARK: - Card faces

/// Turns each card's readable side to the reader. Every card carries a
/// front and a back face, and both are live glass — see-through, so
/// with the pair lit the far text ghosts through the near, mirrored.
/// Head pose from world tracking picks the side facing the viewer each
/// frame; the other goes dark. Without a head pose (simulator, tracking
/// not yet running) the fronts stand alone — cardEntity wakes every
/// back face disabled.
@MainActor
final class CardFaceTurner {
    static let frontName = "card.face.front"
    static let backName = "card.face.back"

    private let session = ARKitSession()
    private let worldTracking = WorldTrackingProvider()
    private var started = false

    func install() {
        // One session per instance: a second install (the space
        // remade around the same @State) must not run ARKit twice.
        guard !started else { return }
        started = true
        CardFacesComponent.registerComponent()
        LookBylineComponent.registerComponent()
        BuiltSizeComponent.registerComponent()
        BlobComponent.registerComponent()
        guard WorldTrackingProvider.isSupported else {
            print("Map/faces: world tracking unsupported — back faces stay dark")
            return
        }
        Task { [session, worldTracking] in
            do {
                try await session.run([worldTracking])
            } catch {
                print("Map/faces: world tracking failed to run: \(error)")
            }
        }
    }

    /// The viewer's place, when world tracking offers one — without it
    /// (simulator, tracking not yet running) the fronts stand alone.
    func headPosition() -> SIMD3<Float>? {
        guard worldTracking.state == .running,
              let device = worldTracking.queryDeviceAnchor(
                atTimestamp: CACurrentMediaTime())
        else { return nil }
        let column = device.originFromAnchorTransform.columns.3
        return SIMD3<Float>(column.x, column.y, column.z)
    }

    /// Where the reader is and which way they are turned: the eyes'
    /// own height, and the gaze flattened to the floor — a look up or
    /// down must not send anything gathered to the ceiling or the
    /// carpet. Nil on the same terms as `headPosition()`.
    /// Where the reader's head is and the way it points — not flattened,
    /// so a look up at a node or down at one counts.
    func headRay() -> (position: SIMD3<Float>, forward: SIMD3<Float>)? {
        // Read a twentieth of a second ahead, so what the head is turning
        // toward answers as it arrives rather than after.
        guard worldTracking.state == .running,
              let device = worldTracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime() + 0.05)
        else { return nil }
        let matrix = device.originFromAnchorTransform
        let forward = -SIMD3<Float>(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z)
        guard simd_length(forward) > 1e-4 else { return nil }
        return (SIMD3<Float>(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z),
                simd_normalize(forward))
    }

    func headPose() -> (position: SIMD3<Float>, forward: SIMD3<Float>)? {
        guard worldTracking.state == .running,
              let device = worldTracking.queryDeviceAnchor(
                atTimestamp: CACurrentMediaTime())
        else { return nil }
        let matrix = device.originFromAnchorTransform
        let place = SIMD3<Float>(matrix.columns.3.x, matrix.columns.3.y,
                                 matrix.columns.3.z)
        // The device looks down its own -Z, as every ARKit camera does.
        var forward = -SIMD3<Float>(matrix.columns.2.x, matrix.columns.2.y,
                                    matrix.columns.2.z)
        forward.y = 0
        let length = simd_length(forward)
        // Straight up or straight down: no heading to read, so the
        // space's own facing stands in.
        guard length > 1e-4 else {
            return (place, SIMD3<Float>(0, 0, -1))
        }
        return (place, forward / length)
    }

    /// One card's turn, its world position handed in by the shared
    /// sweep; the faces come from the component cached at build.
    func turn(card: Entity, at position: SIMD3<Float>, head: SIMD3<Float>) {
        guard let faces = card.components[CardFacesComponent.self] else { return }
        let forward = card.orientation(relativeTo: nil)
            .act(SIMD3<Float>(0, 0, 1))
        let d = simd_dot(forward, head - position)
        // A dead band about the card's plane: standing edge-on, the
        // lit side holds rather than flickering with every sway.
        let facing: Bool
        if d > 0.05 { facing = true }
        else if d < -0.05 { facing = false }
        else { return }
        if faces.front.isEnabled != facing { faces.front.isEnabled = facing }
        if faces.back.isEnabled == facing {
            // First seen from behind: its back face is made now.
            if !facing, !faces.back.components.has(ViewAttachmentComponent.self),
               let maker = faces.makeBack {
                faces.back.components.set(maker.make())
            }
            faces.back.isEnabled = !facing
        }
    }
}

/// Every real surface the room offers a lifted card to rest on: each
/// wall, each table, the floor, a counter, a seat — whatever plane
/// detection finds, with its own extent, so a card sticks where the
/// surface actually is and not to its infinite plane.
///
/// The Map used to hold two RealityKit plane anchors: ONE wall of at
/// least a metre square and ONE table. A lifted card could stick to
/// those and nothing else — the second wall of a room, a low shelf, a
/// desk too small, the floor itself all went unfelt. This reads
/// ARKit's plane detection directly, which reports them all.
@MainActor
final class RoomSurfaces {

    private let session = ARKitSession()
    private let planeDetection = PlaneDetectionProvider(
        alignments: [.horizontal, .vertical])
    /// The physical rooms' world anchors (18 Nov 2026), on this same session.
    private let worldTracking = WorldTrackingProvider()
    private var planes: [UUID: PlaneAnchor] = [:]
    private var started = false

    /// Whether any real surface is known — the caller falls back to its
    /// own plane anchors while this is false (the simulator, or the
    /// seconds before the room is scanned).
    var isReading: Bool { !planes.isEmpty }

    func install() {
        // One session per instance: a second install (the space remade
        // around the same @State) must not run ARKit twice.
        guard !started else { return }
        started = true
        var providers: [any DataProvider] = []
        if PlaneDetectionProvider.isSupported { providers.append(planeDetection) }
        else { print("Map/surfaces: plane detection unsupported — lifted cards float") }
        let tracksWorld = WorldTrackingProvider.isSupported
        if tracksWorld { providers.append(worldTracking) }
        guard !providers.isEmpty else { return }
        // The physical rooms ask this session for their anchors.
        let rooms = PhysicalRooms.shared
        rooms.addAnchor = { [worldTracking] transform in
            let anchor = WorldAnchor(originFromAnchorTransform: transform)
            do {
                try await worldTracking.addAnchor(anchor)
                return anchor.id
            } catch {
                print("Map/rooms: world anchor not added: \(error)")
                return nil
            }
        }
        rooms.removeAnchor = { [worldTracking] id in
            try? await worldTracking.removeAnchor(forID: id)
        }
        Task { [session, planeDetection, worldTracking] in
            do {
                try await session.run(providers)
            } catch {
                print("Map/surfaces: plane detection failed to run: \(error)")
                return
            }
            if tracksWorld {
                rooms.trackingStarted()
                Task { @MainActor in
                    for await update in worldTracking.anchorUpdates {
                        switch update.event {
                        case .added, .updated:
                            rooms.anchorUpdated(id: update.anchor.id,
                                                transform: update.anchor.originFromAnchorTransform,
                                                tracked: update.anchor.isTracked)
                        case .removed:
                            rooms.anchorRemoved(id: update.anchor.id)
                        }
                    }
                }
            }
            guard PlaneDetectionProvider.isSupported else { return }
            for await update in planeDetection.anchorUpdates {
                switch update.event {
                case .added, .updated: self.planes[update.anchor.id] = update.anchor
                case .removed: self.planes[update.anchor.id] = nil
                }
            }
        }
    }

    /// A known surface for the rubber balls: its centre, its normal, and
    /// its extent as half sizes in its own frame (9 Nov 2026).
    struct Surface {
        let centre: SIMD3<Float>
        let normal: SIMD3<Float>
        let extentFromOrigin: simd_float4x4
        let halfWidth: Float
        let halfHeight: Float
        /// What the headset took it for: the floor, a seat, a table…
        let isFloor: Bool
        let isSeatOrTable: Bool
    }

    /// The top of the table under a place (18 Nov 2026, Frode): the highest
    /// level surface at a table's height — knee to chest, 50 cm to 1.2 m:
    /// a table, a desk, a counter, never a seat or the floor — whose own
    /// extent is under it, a hand's breadth of grace at the edges. An open
    /// reading laid flat rests on it.
    func tableTop(under place: SIMD3<Float>) -> Float? {
        var best: Float?
        for plane in planes.values {
            let classification = plane.surfaceClassification
            guard classification != .floor, classification != .ceiling, classification != .seat else { continue }
            let originFromAnchor = plane.originFromAnchorTransform
            let normal = SIMD3<Float>(originFromAnchor.columns.1.x, originFromAnchor.columns.1.y,
                                      originFromAnchor.columns.1.z)
            guard simd_length(normal) > 1e-4, abs(simd_normalize(normal).y) > 0.85 else { continue }
            let y = originFromAnchor.columns.3.y
            guard (0.5...1.2).contains(y) else { continue }
            let extent = plane.geometry.extent
            let local = simd_inverse(originFromAnchor * extent.anchorFromExtentTransform)
                * SIMD4<Float>(place.x, y, place.z, 1)
            guard abs(local.x) < extent.width / 2 + 0.1,
                  abs(local.z) < extent.height / 2 + 0.1 else { continue }
            if y > (best ?? -.infinity) { best = y }
        }
        return best
    }

    /// Where a page laid flat should lie (19 Nov 2026, Frode: "did not lie
    /// flat on the table in front of me"): on the table nearest the spot
    /// 45 cm before the reader, that spot drawn inside the table's top by
    /// 15 cm — within 1.2 m of the reader, or none.
    func tableSpot(before head: SIMD3<Float>, facing forward: SIMD3<Float>) -> SIMD3<Float>? {
        var ahead = SIMD3<Float>(forward.x, 0, forward.z)
        ahead = simd_length(ahead) > 1e-4 ? simd_normalize(ahead) : SIMD3<Float>(0, 0, -1)
        let wanted = head + ahead * 0.45
        var best: (spot: SIMD3<Float>, miss: Float)?
        for plane in planes.values {
            let classification = plane.surfaceClassification
            guard classification != .floor, classification != .ceiling, classification != .seat else { continue }
            let originFromAnchor = plane.originFromAnchorTransform
            let normal = SIMD3<Float>(originFromAnchor.columns.1.x, originFromAnchor.columns.1.y,
                                      originFromAnchor.columns.1.z)
            guard simd_length(normal) > 1e-4, abs(simd_normalize(normal).y) > 0.85 else { continue }
            let y = originFromAnchor.columns.3.y
            guard (0.5...1.2).contains(y) else { continue }
            let extent = plane.geometry.extent
            let worldFromExtent = originFromAnchor * extent.anchorFromExtentTransform
            var local = simd_inverse(worldFromExtent) * SIMD4<Float>(wanted.x, y, wanted.z, 1)
            let halfX = max(extent.width / 2 - 0.15, 0)
            let halfZ = max(extent.height / 2 - 0.15, 0)
            local.x = min(max(local.x, -halfX), halfX)
            local.z = min(max(local.z, -halfZ), halfZ)
            let world = worldFromExtent * local
            let spot = SIMD3<Float>(world.x, y, world.z)
            let fromHead = SIMD2<Float>(spot.x - head.x, spot.z - head.z)
            guard simd_length(fromHead) < 1.2 else { continue }
            let miss = simd_distance(SIMD2<Float>(spot.x, spot.z), SIMD2<Float>(wanted.x, wanted.z))
            if best == nil || miss < best!.miss { best = (spot, miss) }
        }
        return best?.spot
    }

    /// The ceiling's height (9 Nov 2026): the lowest plane the headset
    /// classified as ceiling, above head height; nil until one is found.
    func ceilingHeight() -> Float? {
        planes.values.filter { $0.surfaceClassification == .ceiling }
            .map { $0.originFromAnchorTransform.columns.3.y }
            .filter { $0 > 1.9 && $0 < 6 }
            .min()
    }

    /// Every surface known now.
    func surfaces() -> [Surface] {
        planes.values.compactMap { plane in
            let originFromAnchor = plane.originFromAnchorTransform
            var normal = SIMD3<Float>(originFromAnchor.columns.1.x, originFromAnchor.columns.1.y,
                                      originFromAnchor.columns.1.z)
            guard simd_length(normal) > 1e-4 else { return nil }
            normal = simd_normalize(normal)
            let extent = plane.geometry.extent
            return Surface(centre: SIMD3<Float>(originFromAnchor.columns.3.x, originFromAnchor.columns.3.y,
                                                originFromAnchor.columns.3.z),
                           normal: normal,
                           extentFromOrigin: simd_inverse(originFromAnchor * extent.anchorFromExtentTransform),
                           halfWidth: extent.width / 2, halfHeight: extent.height / 2,
                           isFloor: plane.surfaceClassification == .floor,
                           isSeatOrTable: plane.surfaceClassification == .seat || plane.surfaceClassification == .table)
        }
    }

    /// Solid Spheres (9 Nov 2026): where a ball of `radius` carried from
    /// `start` toward `proposed` must stop — held on the room's side of
    /// every real surface it would pass into (within the surface's extent),
    /// with the surfaces' outward normals summed. Nil when nothing is in
    /// its way.
    func blocking(from start: SIMD3<Float>, to proposed: SIMD3<Float>, radius: Float)
        -> (position: SIMD3<Float>, normal: SIMD3<Float>)? {
        var position = proposed
        var normals = SIMD3<Float>.zero
        for plane in planes.values {
            let originFromAnchor = plane.originFromAnchorTransform
            let centre = SIMD3<Float>(originFromAnchor.columns.3.x, originFromAnchor.columns.3.y,
                                      originFromAnchor.columns.3.z)
            var normal = SIMD3<Float>(originFromAnchor.columns.1.x, originFromAnchor.columns.1.y,
                                      originFromAnchor.columns.1.z)
            guard simd_length(normal) > 1e-4 else { continue }
            normal = simd_normalize(normal)
            // The room's side is the side the ball set off from.
            var from = simd_dot(start - centre, normal)
            if from < 0 { normal = -normal; from = -from }
            let now = simd_dot(position - centre, normal)
            guard now < radius, from > -radius else { continue }
            // Only where the surface really is: its extent, a ball's grace.
            let extent = plane.geometry.extent
            let local = simd_inverse(originFromAnchor * extent.anchorFromExtentTransform)
                * SIMD4<Float>(position, 1)
            guard abs(local.x) < extent.width / 2 + radius,
                  abs(local.z) < extent.height / 2 + radius else { continue }
            position += normal * (radius - now)
            normals += normal
        }
        guard simd_length(normals) > 1e-4 else { return nil }
        return (position, simd_normalize(normals))
    }

    /// The surface the reader faces: where a ray from the head along its
    /// heading first meets a known plane within its extent, between 30 cm
    /// and 8 m — and the pose a card takes there (2 Nov 2026, for Stick:
    /// a wall is rarely within a hand's reach of the card).
    func facedPose(from head: SIMD3<Float>, along direction: SIMD3<Float>)
        -> (position: SIMD3<Float>, orientation: simd_quatf)? {
        var best: (position: SIMD3<Float>, orientation: simd_quatf, distance: Float)?
        for plane in planes.values {
            let originFromAnchor = plane.originFromAnchorTransform
            let centre = SIMD3<Float>(originFromAnchor.columns.3.x, originFromAnchor.columns.3.y,
                                      originFromAnchor.columns.3.z)
            var normal = SIMD3<Float>(originFromAnchor.columns.1.x, originFromAnchor.columns.1.y,
                                      originFromAnchor.columns.1.z)
            guard simd_length(normal) > 1e-4 else { continue }
            normal = simd_normalize(normal)
            let facing = simd_dot(direction, normal)
            guard abs(facing) > 0.15 else { continue }
            let distance = simd_dot(centre - head, normal) / facing
            guard distance > 0.3, distance < 8, distance < (best?.distance ?? .infinity) else { continue }
            let hit = head + direction * distance
            let extent = plane.geometry.extent
            let local = simd_inverse(originFromAnchor * extent.anchorFromExtentTransform) * SIMD4<Float>(hit, 1)
            guard abs(local.x) < extent.width / 2 + 0.05, abs(local.z) < extent.height / 2 + 0.05 else { continue }
            if abs(simd_dot(normal, SIMD3<Float>(0, 1, 0))) > 0.85 {
                var flat = hit
                flat.y += simd_dot(head - hit, SIMD3<Float>(0, 1, 0)) > 0 ? EPUBMapView.flushGap : -EPUBMapView.flushGap
                best = (flat, simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0)), distance)
            } else {
                var out = simd_dot(normal, head - hit) < 0 ? -normal : normal
                out.y = 0
                guard simd_length(out) > 1e-4 else { continue }
                out = simd_normalize(out)
                best = (hit + out * EPUBMapView.flushGap, simd_quatf(angle: atan2(out.x, out.z), axis: SIMD3<Float>(0, 1, 0)),
                        distance)
            }
        }
        return best.map { ($0.position, $0.orientation) }
    }

    /// Where a card held at `position` would rest: the nearest surface
    /// whose face is within `reach` and whose own extent is under the
    /// card. Nil in open air.
    ///
    /// A vertical surface turns the card's front out of the wall toward
    /// the reader; a horizontal one lays it flat, face up.
    func nearestPose(to position: SIMD3<Float>, reach: Float,
                     head: SIMD3<Float>?, wallsOnly: Bool = false)
        -> (position: SIMD3<Float>, orientation: simd_quatf)? {
        // A card may hang a little off an edge and still be on the
        // shelf — half a card's width of grace around every extent.
        let margin: Float = 0.06
        var best: (position: SIMD3<Float>, orientation: simd_quatf, gap: Float)?
        for plane in planes.values {
            let originFromAnchor = plane.originFromAnchorTransform
            let centre = SIMD3<Float>(originFromAnchor.columns.3.x,
                                      originFromAnchor.columns.3.y,
                                      originFromAnchor.columns.3.z)
            // A plane anchor's local +Y is its normal.
            var normal = SIMD3<Float>(originFromAnchor.columns.1.x,
                                      originFromAnchor.columns.1.y,
                                      originFromAnchor.columns.1.z)
            let length = simd_length(normal)
            guard length > 1e-4 else { continue }
            normal /= length
            // Walls only: a table, a seat or the floor is passed over.
            if wallsOnly, abs(normal.y) > 0.85 { continue }
            let gap = simd_dot(position - centre, normal)
            guard abs(gap) < reach else { continue }
            guard best == nil || abs(gap) < best!.gap else { continue }
            // Is the surface actually under the card? The extent's own
            // frame says so — its plane is the extent space's X and Z.
            let extent = plane.geometry.extent
            let originFromExtent = originFromAnchor * extent.anchorFromExtentTransform
            let local = simd_inverse(originFromExtent)
                * SIMD4<Float>(position, 1)
            guard abs(local.x) < extent.width / 2 + margin,
                  abs(local.z) < extent.height / 2 + margin else { continue }
            let landed = position - normal * gap
            if abs(simd_dot(normal, SIMD3<Float>(0, 1, 0))) > 0.85 {
                // A table, the floor, a seat: the card lies flat, face
                // to the ceiling, a centimetre clear of the surface.
                var flatPlace = landed
                flatPlace.y += gap > 0 ? EPUBMapView.flushGap : -EPUBMapView.flushGap
                let flat = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))
                best = (flatPlace, flat, abs(gap))
            } else {
                // A wall, a window, a door: the front turned out of it,
                // toward the reader when their place is known.
                var out = normal
                if let head, simd_dot(out, head - centre) < 0 { out = -out }
                out.y = 0
                let flatLength = simd_length(out)
                guard flatLength > 1e-4 else { continue }
                out /= flatLength
                let turn = simd_quatf(angle: atan2(out.x, out.z),
                                      axis: SIMD3<Float>(0, 1, 0))
                best = (landed + out * EPUBMapView.flushGap, turn, abs(gap))
            }
        }
        return best.map { ($0.position, $0.orientation) }
    }
}

/// One face of the shared per-frame sweep: a line layer that wants the
/// cards' world positions whenever it has lines to lay.
@MainActor
private protocol MapLineLayer: AnyObject {
    var needsPositions: Bool { get }
    func relayout(positions: [String: SIMD3<Float>])
}

/// The single per-frame sweep over the cards. The face turner and the
/// three line layers each used to run their own full-scene query every
/// frame — folded here into one query whose one pass feeds them all.
@MainActor
private final class MapCardTick {
    private var subscription: EventSubscription?
    private var faceTurner: CardFaceTurner?
    private var lines: [MapLineLayer] = []
    private var anyLifted: (@MainActor () -> Bool)?
    private var liftedFacesHead: (@MainActor (String) -> Bool)?
    /// The pose a card took from the real surface it rests on — a wall's
    /// plane, a table's top. It outranks the billboard: a card lying on
    /// a desk must stay lying on it, whoever walks round it.
    private var stuckOrientation: (@MainActor (String) -> simd_quatf?)?
    private let cardQuery = EntityQuery(where: .has(EPUBNodeIDComponent.self))
    /// Open papers standing free in the room (5 Nov 2026, Frode): turned
    /// to the reader the moment they open, then left at that angle as the
    /// reader walks about — and turned again, all the while, as one is
    /// carried. Held by id, so a rebuilt card keeps its turn.
    var heldFacing: [String: simd_quatf] = [:]
    /// The open papers among them: their held turn ends when they close.
    var openTurns: Set<String> = []
    /// Cards being carried, turning to the reader every frame.
    var facingWhileMoved: Set<String> = []
    /// The Exhibition's papers (9 Nov 2026): carried, each turns to the
    /// reader still leant back on its stand.
    var leaning: Set<String> = []
    /// The stands to the floor (9 Nov 2026) — the Exhibition's, and Connect
    /// to Ground's under any Sculpture: by card id, its "#RRGGBB" colour,
    /// empty for grey. Set by the room on each rebuild.
    var standColours: [String: String] = [:] {
        didSet { if standColours != oldValue { standsPending = true } }
    }
    /// The Exhibition's lean on a lectern: the pole meets the card's
    /// middle. Else — Connect to Ground — the middle of its lower edge.
    var standsFromMiddle = false {
        didSet { if standsFromMiddle != oldValue { standsPending = true } }
    }
    private var builtFromMiddle = false
    /// Connect to Ceiling (9 Nov 2026): the lines run up to the ceiling,
    /// and there is no plate there — the stands are rebuilt when it turns.
    var hangsFromCeiling = false {
        didSet { if hangsFromCeiling != oldValue { standsPending = true } }
    }
    private var builtHanging = false
    /// The ceiling's height: the one the headset found, else a room's usual.
    var ceilingHeight: (@MainActor () -> Float)?
    /// How far a card's face swings from its place on the carried space's
    /// spring (`SpaceJelly`), so lines and stands follow the face.
    var faceShift: (@MainActor (Entity) -> SIMD3<Float>?)?
    private var standsPending = false
    private var standRoot: Entity?
    private var stands: [String: (stand: Entity, colour: String)] = [:]
    /// Whether a card is still open — a held turn ends when it closes,
    /// whichever way it was closed.
    var stillOpen: (@MainActor (String) -> Bool)?
    /// Touch for the authors (9 Nov 2026, Frode's experiment): a node's
    /// authors show when an index finger touches it, no longer when the
    /// head faces it. Both fingertips, followed by hand anchors.
    private var fingerTips: [AnchorEntity] = []
    /// The bylines shown, by card id, and until when.
    private var touchedBylines: [String: (byline: Entity, until: TimeInterval)] = [:]
    /// How near a fingertip must come to a node's face to touch it, and how
    /// long the authors stay once the finger draws back, to be read.
    private static let touchReach: Float = 0.015
    private static let bylineLingers: TimeInterval = 4

    func install(in content: RealityViewContent,
                 faceTurner: CardFaceTurner,
                 lines: [MapLineLayer],
                 anyLifted: @escaping @MainActor () -> Bool,
                 liftedFacesHead: @escaping @MainActor (String) -> Bool,
                 stuckOrientation: @escaping @MainActor (String) -> simd_quatf?) {
        self.faceTurner = faceTurner
        self.lines = lines
        self.anyLifted = anyLifted
        self.liftedFacesHead = liftedFacesHead
        self.stuckOrientation = stuckOrientation
        // The stands hang from a root at the world's origin, on the floor.
        let root = Entity()
        root.name = "map.stands"
        content.add(root)
        standRoot = root
        fingerTips = [AnchoringComponent.Target.Chirality.left, .right].map { side in
            let tip = AnchorEntity(.hand(side, location: .joint(for: .indexFingerTip)))
            content.add(tip)
            return tip
        }
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated {
                self?.applyDim(scene: event.scene)
                self?.resize(scene: event.scene)
                self?.tick(scene: event.scene)
                self?.tickBlobs(scene: event.scene, dt: Float(event.deltaTime))
            }
        }
    }

    /// Gather's dimmed cards (9 Nov 2026): every card neither chosen nor
    /// gathered, at half strength. Set by the room on each rebuild; a
    /// change is worn by the next frame, on each card's body — beneath any
    /// fade the card itself carries, so the two multiply.
    var dimmedIDs: Set<String> = [] {
        didSet { if dimmedIDs != oldValue { dimPending = true } }
    }
    private var dimPending = false
    static let bodyName = "card.body"
    static let dimmedOpacity: Float = 0.5

    private func applyDim(scene: RealityKit.Scene) {
        guard dimPending else { return }
        dimPending = false
        for card in scene.performQuery(cardQuery) {
            guard let id = card.components[EPUBNodeIDComponent.self]?.id,
                  let body = card.children.first(where: { $0.name == Self.bodyName }) else { continue }
            let dimmed = dimmedIDs.contains(id)
            let current = body.components[OpacityComponent.self]?.opacity
            if dimmed, current != Self.dimmedOpacity {
                body.components.set(OpacityComponent(opacity: Self.dimmedOpacity))
            } else if !dimmed, current != nil {
                body.components.remove(OpacityComponent.self)
            }
        }
    }

    /// Relative Size changed: one pass eases every card to its new scale.
    var resizePending = false
    /// The scale the room asks of a card, by id.
    var targetScale: (@MainActor (String) -> Float?)?
    private let sizedQuery = EntityQuery(where: .has(BuiltSizeComponent.self))

    /// Each card grows or shrinks to the scale the room now asks, over
    /// 0.45 s, in place — its entity is never rebuilt (4 Nov 2026).
    private func resize(scene: RealityKit.Scene) {
        guard resizePending, let targetScale else { return }
        resizePending = false
        for card in scene.performQuery(sizedQuery) {
            guard let built = card.components[BuiltSizeComponent.self]?.scale, built > 0,
                  let id = card.components[EPUBNodeIDComponent.self]?.id,
                  let target = targetScale(id) else { continue }
            let want = target / built
            guard abs(card.scale.x - want) > 0.001 else { continue }
            var resized = card.transform
            resized.scale = SIMD3<Float>(repeating: want)
            card.move(to: resized, relativeTo: card.parent, duration: 0.45, timingFunction: .easeInOut)
        }
    }

    private let blobQuery = EntityQuery(where: .has(BlobComponent.self))
    private var blobClock: Float = 0

    /// Blobs (2 Nov 2026): each breathes a little; two of a shared colour
    /// near each other lean together, drawn out toward one another as if
    /// about to merge; two with nothing in common press flat; a blob
    /// carried by the hand stretches along its way and wobbles back. Only
    /// the blob's own shape moves — never the node's place.
    private func tickBlobs(scene: RealityKit.Scene, dt: Float) {
        let blobs = Array(scene.performQuery(blobQuery))
        guard !blobs.isEmpty else { return }
        blobClock += dt
        let places = blobs.map { $0.position(relativeTo: nil) }
        for (index, entity) in blobs.enumerated() {
            guard var blob = entity.components[BlobComponent.self], entity.isEnabledInHierarchy
            else { continue }
            let place = places[index]
            // The nearest blob within reach of touching, and how near.
            var nearest: (direction: SIMD3<Float>, closeness: Float, kin: Bool)?
            let reach = blob.radius * 2.8
            for (other, there) in zip(blobs, places) where other !== entity {
                let d = there - place
                let gap = simd_length(d)
                guard gap > 1e-4, gap < reach else { continue }
                let closeness = 1 - gap / reach
                guard closeness > (nearest?.closeness ?? 0) else { continue }
                let kin = !(other.components[BlobComponent.self]?.colours ?? []).isDisjoint(with: blob.colours)
                    && !blob.colours.isEmpty
                nearest = (d / gap, closeness, kin)
            }
            var target: Float = 1
            var axis = blob.axis
            if let nearest {
                axis = nearest.direction
                target = nearest.kin ? 1 + 0.45 * nearest.closeness : 1 - 0.38 * nearest.closeness
            }
            // Carried: drawn out along the way it goes.
            if let last = blob.last, dt > 0 {
                let velocity = (place - last) / dt
                let speed = simd_length(velocity)
                if speed > 0.08 {
                    let pull = 1 + min(speed * 0.5, 0.6)
                    if abs(pull - 1) > abs(target - 1) { target = pull; axis = velocity / speed }
                }
            }
            blob.last = place
            // Eased, so it wobbles toward its shape rather than snapping.
            blob.stretch += (target - blob.stretch) * min(1, dt * 9)
            blob.axis = simd_normalize(blob.axis + (axis - blob.axis) * min(1, dt * 9))
            entity.components[BlobComponent.self] = blob
            let breathe = 1 + 0.035 * sin(blobClock * 1.7 + blob.phase)
            let across = 1 / blob.stretch.squareRoot()
            // Point the pivot's X along the axis; scale along it, keep the
            // volume across it.
            let turn = simd_quatf(from: SIMD3<Float>(1, 0, 0), to: blob.axis)
            entity.setOrientation(turn, relativeTo: nil)
            entity.scale = SIMD3<Float>(blob.stretch, across, across) * breathe
        }
    }

    private func tick(scene: RealityKit.Scene) {
        // One ask of ARKit a frame (8 Nov 2026): the head ray carries the
        // head's place as well; its own query stands in only without one.
        let ray = faceTurner?.headRay()
        let head = ray?.position ?? faceTurner?.headPosition()
        let liveLines = lines.filter { $0.needsPositions }
        let lifted = anyLifted?() ?? false
        syncStands()
        guard head != nil || !liveLines.isEmpty || lifted || !stands.isEmpty else { return }
        var standing: Set<String> = []
        var positions: [String: SIMD3<Float>] = [:]
        let upright = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        // The fingertips the cameras hold now: a node one touches shows its
        // authors (a lost hand's anchor keeps its last place, so both tests).
        let tips = fingerTips.compactMap { tip -> SIMD3<Float>? in
            let at = tip.position(relativeTo: nil)
            return tip.isAnchored && at != .zero ? at : nil
        }
        let now = CACurrentMediaTime()
        for card in scene.performQuery(cardQuery) {
            let place = card.position(relativeTo: nil)
            if !tips.isEmpty, let look = card.components[LookBylineComponent.self], card.isEnabled,
               let id = card.components[EPUBNodeIDComponent.self]?.id,
               tips.contains(where: { touches($0, card, at: place) }) {
                touchedBylines[id] = (look.byline, now + Self.bylineLingers)
            }
            if let head { faceTurner?.turn(card: card, at: place, head: head) }
            guard let id = card.components[EPUBNodeIDComponent.self]?.id
            else { continue }
            // Where the card is seen: its place, or its face swinging on the
            // carried space's spring — the lines and stands follow that.
            let face = faceShift.flatMap { $0(card) }.map { place + $0 } ?? place
            if !liveLines.isEmpty { positions[id] = face }
            // A card resting on a real surface wears that surface's
            // pose — flat on a table, flush to a wall — and neither
            // billboards nor rights itself.
            if lifted, let stuck = stuckOrientation?(id) {
                if abs(simd_dot(card.orientation.vector, stuck.vector)) < 0.99995 {
                    card.orientation = stuck
                }
            }
            // Fabien billboarding (9 Nov 2026): a node turns to the reader
            // only while the hand is moving it — an open paper standing
            // free, a lifted card, a label, a concept of the galaxy (tilted
            // too, the shell standing above the eyes), a snippet. Let go,
            // it keeps the angle it was carried at; nothing turns by itself.
            else if facingWhileMoved.contains(id) || heldFacing[id] != nil {
                if facingWhileMoved.contains(id), let head {
                    let toHead = head - place
                    let flat = simd_length(SIMD2(toHead.x, toHead.z))
                    if flat > 1e-4 {
                        var turn = simd_quatf(angle: atan2(toHead.x, toHead.z), axis: SIMD3<Float>(0, 1, 0))
                        if id.hasPrefix("concept:") {
                            turn = turn * simd_quatf(angle: -atan2(toHead.y, flat), axis: SIMD3<Float>(1, 0, 0))
                        }
                        if leaning.contains(id) { turn = turn * EPUBMapView.exhibitTilt }
                        heldFacing[id] = turn
                    }
                }
                let turn = heldFacing[id] ?? upright
                if abs(simd_dot(card.orientation.vector, turn.vector)) < 0.99995 {
                    card.orientation = turn
                }
            } else if abs(simd_dot(card.orientation.vector, upright.vector)) < 0.99995 {
                card.orientation = upright
            }
            if stands[id] != nil, card.isEnabledInHierarchy {
                placeStand(id, under: card, at: face)
                standing.insert(id)
            }
        }
        // A stand whose card is not in sight this frame goes with it.
        for (id, entry) in stands where entry.stand.isEnabled != standing.contains(id) {
            entry.stand.isEnabled = standing.contains(id)
        }
        // An open paper closed since: its turn is forgotten, and it stands
        // upright again.
        if !openTurns.isEmpty, let stillOpen {
            for id in openTurns where !stillOpen(id) {
                heldFacing[id] = nil
                openTurns.remove(id)
            }
        }
        for layer in liveLines { layer.relayout(positions: positions) }
        // Each touched node's authors, until their time is up — then put away.
        for (id, shown) in touchedBylines {
            if shown.until > now {
                if !shown.byline.isEnabled { shown.byline.isEnabled = true }
            } else {
                shown.byline.isEnabled = false
                touchedBylines[id] = nil
            }
        }
    }

    /// Whether a fingertip is on a node: near its middle first, cheaply,
    /// then within a centimetre and a half of what is drawn of it.
    private func touches(_ tip: SIMD3<Float>, _ card: Entity, at place: SIMD3<Float>) -> Bool {
        guard simd_distance(tip, place) < 0.3 else { return false }
        let bounds = card.visualBounds(relativeTo: nil)
        let reach = SIMD3<Float>(repeating: Self.touchReach)
        return all(tip .>= bounds.min - reach) && all(tip .<= bounds.max + reach)
    }

    /// The stands the room asks for, made or taken away: a pole to the
    /// floor and a foot on it, in the paper's colour.
    private func syncStands() {
        standFrame &+= 1
        guard standsPending, let standRoot else { return }
        standsPending = false
        // Turned between ground and ceiling: every stand made afresh.
        let remake = builtHanging != hangsFromCeiling || builtFromMiddle != standsFromMiddle
        builtHanging = hangsFromCeiling
        builtFromMiddle = standsFromMiddle
        for (id, entry) in stands where remake || standColours[id] != entry.colour {
            entry.stand.removeFromParent()
            stands[id] = nil
            standDrop[id] = nil
        }
        for (id, colour) in standColours where stands[id] == nil {
            let tint = colour.isEmpty ? UIColor.gray : UIColor(EPUBMapView.color(hex: colour))
            let material = SimpleMaterial(color: tint, roughness: 0.45, isMetallic: false)
            let stand = Entity()
            stand.name = "map.stand." + id
            // Thinner (9 Nov 2026): a 3.5 mm pole on a slim foot.
            let pole = ModelEntity(mesh: .generateCylinder(height: 1, radius: Self.poleRadius), materials: [material])
            pole.name = "pole"
            stand.addChild(pole)
            // Hung from the ceiling, the line alone: no plate up there.
            // Connect to Ground is the pole alone too (15 Nov 2026, Frode):
            // only the Exhibition stands its papers on a base.
            if standsFromMiddle, !hangsFromCeiling {
                // The Exhibition's base (9 Nov 2026): small, in the paper's
                // colour at its middle, fading out to nothing at its edge.
                stand.addChild(Self.fadingBase(tint: tint))
            }
            stand.isEnabled = false
            standRoot.addChild(stand)
            stands[id] = (stand, colour)
        }
    }

    static let poleRadius: Float = 0.0035
    /// The Exhibition base's reach on the floor.
    static let baseRadius: Float = 0.045

    /// A disc on the floor in `tint`, solid at its middle and fading to
    /// nothing at its rim — one shared radial picture, tinted per stand.
    static func fadingBase(tint: UIColor) -> ModelEntity {
        var material = UnlitMaterial()
        if let texture = fadeTexture {
            material.color = .init(tint: tint, texture: .init(texture))
        } else {
            material.color = .init(tint: tint.withAlphaComponent(0.6))
        }
        material.blending = .transparent(opacity: .init(floatLiteral: 1))
        // Unseen depth: the floor's passthrough never cuts it, nor it the pole.
        material.writesDepth = false
        let disc = ModelEntity(mesh: .generatePlane(width: baseRadius * 2, depth: baseRadius * 2),
                               materials: [material])
        disc.name = "foot"
        disc.position = [0, 0.002, 0]
        return disc
    }

    /// White, its alpha falling from 1 at the middle to 0 at the rim.
    private static let fadeTexture: TextureResource? = {
        let size = 128
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                        colors: [CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
                                                 CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.55),
                                                 CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
                                        locations: [0, 0.35, 1])
        else { return nil }
        let centre = CGPoint(x: size / 2, y: size / 2)
        context.drawRadialGradient(gradient, startCenter: centre, startRadius: 0,
                                   endCenter: centre, endRadius: CGFloat(size) / 2, options: [])
        guard let image = context.makeImage() else { return nil }
        return try? TextureResource(image: image, options: .init(semantic: .color))
    }()
    /// A room's usual ceiling, when the headset has not found its own.
    static let usualCeiling: Float = 2.6

    /// How far below its middle each card's lower edge hangs, by id —
    /// measured now and then, not every frame, as a card opens or folds.
    private var standDrop: [String: (drop: Float, frame: Int)] = [:]
    private var standFrame = 0

    /// One stand straight down to the floor from its card: from just behind
    /// its middle on a lectern, else from the middle of its lower edge, as a
    /// sign on a post.
    private func placeStand(_ id: String, under card: Entity, at place: SIMD3<Float>) {
        guard let entry = stands[id], let pole = entry.stand.findEntity(named: "pole") else { return }
        let top: SIMD3<Float>
        if standsFromMiddle {
            top = place + card.orientation(relativeTo: nil).act(SIMD3<Float>(0, 0, -0.01))
        } else {
            // Measured again every half second or so: the lower edge, or —
            // hung from the ceiling — the upper.
            if standDrop[id].map({ standFrame - $0.frame > 45 }) ?? true {
                let bounds = card.visualBounds(relativeTo: nil)
                let edge = hangsFromCeiling ? bounds.max.y - place.y : place.y - bounds.min.y
                standDrop[id] = (max(edge, 0), standFrame)
            }
            let edge = standDrop[id]?.drop ?? 0
            top = place + SIMD3<Float>(0, hangsFromCeiling ? edge : -edge, 0)
        }
        if hangsFromCeiling {
            // From the card up to the ceiling.
            let ceiling = ceilingHeight?() ?? Self.usualCeiling
            let length = max(ceiling - top.y, 0.01)
            entry.stand.position = SIMD3<Float>(top.x, top.y, top.z)
            pole.position = SIMD3<Float>(0, length / 2, 0)
            pole.scale = SIMD3<Float>(1, length, 1)
            return
        }
        let height = max(top.y, 0.01)
        entry.stand.position = SIMD3<Float>(top.x, 0, top.z)
        pole.position = SIMD3<Float>(0, height / 2, 0)
        pole.scale = SIMD3<Float>(1, height, 1)
    }
}

// MARK: - Pictures for the cards

/// A book's pictures scaled down once for the cards that show them — a
/// paper's thumbnail, a gallery card — and kept while memory allows
/// (NSCache empties itself under pressure). ImageIO decodes straight to
/// the size asked, so a 4000-pixel figure never stands in memory whole.
@MainActor
enum CardImages {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(path: String, maxPixel: Int) -> UIImage? {
        let key = "\(maxPixel)|\(path)" as NSString
        if let known = cache.object(forKey: key) { return known }
        let url = URL(fileURLWithPath: path) as CFURL
        guard let source = CGImageSourceCreateWithURL(url, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        let image = UIImage(cgImage: cgImage)
        cache.setObject(image, forKey: key)
        return image
    }

    /// Whether a picture is one the paper shows, not furniture: licence
    /// badges (ACM's cc-by.png, 375 × 131), logos, ORCID and DOI marks,
    /// rules and icons. A picture's own name gives most away; by size,
    /// only icons and rules (under 160 px long, or 40 px short) go. On the
    /// 61 HT'26 papers this keeps all 152 figures and drops the 61 badges. Read from the file's header alone, and
    /// remembered. (2 Nov 2026.)
    static func isFigure(path: String) -> Bool {
        if let known = figureVerdicts[path] { return known }
        let verdict = measureFigure(path: path)
        figureVerdicts[path] = verdict
        return verdict
    }

    nonisolated(unsafe) private static var figureVerdicts: [String: Bool] = [:]

    private static let furniture = ["cc-by", "cc_by", "ccby", "cc-", "creative-commons", "creativecommons",
                                    "license", "licence", "badge", "logo", "orcid", "doi", "icon", "cover"]

    private static func measureFigure(path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        if furniture.contains(where: { name.hasPrefix($0) || name.contains("-" + $0) || name.contains("_" + $0) }) {
            return false
        }
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return false }
        // Only true icons and rules by size: The Future of Text's figures
        // were cut to 400 px wide, so a real diagram can stand 400 × 170 —
        // larger than a badge (375 × 131). The badge goes by its name.
        return max(width, height) >= 160 && min(width, height) >= 40
    }
}

// MARK: - Layout persistence

/// Saves and loads every card's 3D position across app restarts.
/// Stored in Application Support alongside the Knowledge Space layout.
nonisolated enum EPUBMapLayoutStore {
    private struct LayoutFile: Codable {
        struct Node: Codable {
            var id: String
            var x: Float; var y: Float; var z: Float
        }
        var nodes: [Node]
    }

    private static var fileURL: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(
            at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("EPUBMapLayout.json")
    }

    static func load() -> [String: SIMD3<Float>] {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(LayoutFile.self, from: data)
        else { return [:] }
        return Dictionary(uniqueKeysWithValues:
            file.nodes.map { ($0.id, SIMD3<Float>($0.x, $0.y, $0.z)) })
    }

    static func save(_ positions: [String: SIMD3<Float>],
                     community folder: URL? = nil,
                     sharedKeys: [String: String] = [:]) {
        let nodes = positions.sorted { $0.key < $1.key }.map {
            LayoutFile.Node(id: $0.key, x: $0.value.x, y: $0.value.y, z: $0.value.z)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(LayoutFile(nodes: nodes)) else { return }
        try? data.write(to: fileURL, options: .atomic)
        // The plane's X and Y travel to the flat maps on the Mac and
        // the iPad, keyed by the book's community-file identity —
        // internal record ids differ between devices' import histories.
        // Cards without a key (citations, concepts) stay the room's own;
        // Z stays the room's own throughout.
        var updates: [String: EPUBMapSharedLayout.Point] = [:]
        for (id, position) in positions {
            if let key = sharedKeys[id] {
                updates[key] = EPUBMapSharedLayout.Point(
                    x: Double(position.x), y: Double(position.y))
            }
        }
        guard !updates.isEmpty else { return }
        EPUBMapSharedLayout.save(updating: updates, community: folder)
    }
}

// MARK: - Concept connection lines

/// Thin lines from each visible concept card to the article(s) it was
/// extracted from. Rebuilt whenever the items array changes; positions
/// track live each frame via EPUBNodeIDComponent.
@MainActor
private final class ConceptConnectionLines: MapLineLayer {
    private var root: Entity?
    private struct LineData { let line: ModelEntity; let fromID: String; let toID: String }
    private var lineData: [LineData] = []
    /// Each line's ends as last laid, so a still line is left alone.
    private let ends = LineEnds()

    /// Grey and faint (2 Nov 2026, Frode): the lines say "these belong
    /// together" without drawing the eye away from the cards.
    private static let lineColor = UIColor(white: 0.72, alpha: 1)

    /// The cards' sizes as they stand, so each line runs edge to edge and
    /// never across a card's face — a Gather's star least of all, where
    /// the cards stand close (4 Nov 2026).
    var sizes: EPUBMapView.CardSizes?

    func install(in content: RealityViewContent) {
        let r = Entity(); content.add(r); root = r
    }

    /// Draws one line per edge — the caller resolves which nodes a
    /// selected concept touches (by text mention, since the AI
    /// analyses' sourceDocIDs stand empty on this corpus).
    func rebuild(items: [EPUBMapItem], edges: [(from: String, to: String)]) {
        guard let root else { return }
        for data in lineData { data.line.removeFromParent() }
        ends.reset()
        lineData = []

        var positions: [String: SIMD3<Float>] = [:]
        for item in items {
            if let pos = item.position { positions[item.id] = pos }
        }
        for edge in edges {
            guard let fromPos = positions[edge.from],
                  let toPos = positions[edge.to] else { continue }
            let line = makeLine(from: fromPos, to: toPos)
            root.addChild(line)
            lineData.append(LineData(line: line, fromID: edge.from, toID: edge.to))
            trim(line, from: edge.from, at: fromPos, to: edge.to, at: toPos)
        }
    }

    var needsPositions: Bool { !lineData.isEmpty }

    func relayout(positions: [String: SIMD3<Float>]) {
        for data in lineData {
            guard let from = positions[data.fromID],
                  let to = positions[data.toID],
                  ends.moved(data.line, from, to, sizes: sizes?.shown[data.fromID], sizes?.shown[data.toID])
            else { continue }
            trim(data.line, from: data.fromID, at: from, to: data.toID, at: to)
        }
    }

    /// The line from the edge of one card to the edge of the other, a few
    /// millimetres clear of each — none at all when the cards touch.
    private func trim(_ line: ModelEntity, from fromID: String, at a: SIMD3<Float>,
                      to toID: String, at b: SIMD3<Float>) {
        let delta = b - a
        func share(_ id: String) -> Float {
            guard let size = sizes?.shown[id] else { return 0 }
            let half = size / 2 + SIMD2<Float>(repeating: 0.006)
            let x = abs(delta.x) > 1e-5 ? half.x / abs(delta.x) : .infinity
            let y = abs(delta.y) > 1e-5 ? half.y / abs(delta.y) : .infinity
            let t = min(x, y)
            return t.isFinite ? t : 0
        }
        let start = share(fromID), end = share(toID)
        guard start + end < 1 else { line.isEnabled = false; return }
        positionLine(line, from: a + delta * start, to: b - delta * end)
    }

    private func positionLine(_ line: ModelEntity,
                              from: SIMD3<Float>, to: SIMD3<Float>) {
        let diff = to - from
        let dist = simd_length(diff)
        guard dist > 0.01 else { line.isEnabled = false; return }
        line.isEnabled = true
        line.position = (from + to) / 2
        line.scale = SIMD3<Float>(dist, 1, 1)
        let norm = diff / dist
        let dot = simd_dot(SIMD3<Float>(1, 0, 0), norm)
        let cross = simd_cross(SIMD3<Float>(1, 0, 0), norm)
        let crossLen = simd_length(cross)
        line.orientation = crossLen < 1e-6
            ? simd_quatf(angle: dot < 0 ? Float.pi : 0, axis: SIMD3<Float>(0, 1, 0))
            : simd_quatf(angle: acos(max(-1, min(1, dot))), axis: simd_normalize(cross))
    }

    private func makeLine(from: SIMD3<Float>, to: SIMD3<Float>) -> ModelEntity {
        let line = FadingLine.make(tint: Self.lineColor, opacity: 0.22, thickness: FadingLine.thin)
        positionLine(line, from: from, to: to)
        return line
    }
}

/// Amber lines from a selected citation card to the deep works it cites.
/// Mirrors ConceptConnectionLines — same EPUBNodeIDComponent live-tracking.
@MainActor
private final class CitedToDeepLines: MapLineLayer {
    private var root: Entity?
    private struct LineData { let line: ModelEntity; let fromID: String; let toID: String }
    private var lineData: [LineData] = []
    /// Each line's ends as last laid, so a still line is left alone.
    private let ends = LineEnds()

    private static let lineColor = XRColourRoles.deeperCitationLine.uiColor

    func install(in content: RealityViewContent) {
        let r = Entity(); content.add(r); root = r
    }

    func rebuild(items: [EPUBMapItem]) {
        guard let root else { return }
        for data in lineData { data.line.removeFromParent() }
        ends.reset()
        lineData = []

        // Index all item positions by ID for O(1) lookup.
        var posMap: [String: SIMD3<Float>] = [:]
        for item in items {
            if let pos = item.position { posMap[item.id] = pos }
        }

        // For each selected citation, draw a line to each deep work it cites.
        for item in items where item.kind == .cited && item.isSelected {
            guard let fromPos = posMap[item.id] else { continue }
            for deepID in item.citedIDs {
                guard let toPos = posMap[deepID] else { continue }
                let line = makeLine(from: fromPos, to: toPos)
                root.addChild(line)
                lineData.append(LineData(line: line, fromID: item.id, toID: deepID))
            }
        }
    }

    var needsPositions: Bool { !lineData.isEmpty }

    func relayout(positions: [String: SIMD3<Float>]) {
        for data in lineData {
            guard let from = positions[data.fromID],
                  let to = positions[data.toID],
                  ends.moved(data.line, from, to) else { continue }
            positionLine(data.line, from: from, to: to)
        }
    }

    private func positionLine(_ line: ModelEntity,
                              from: SIMD3<Float>, to: SIMD3<Float>) {
        let diff = to - from
        let dist = simd_length(diff)
        guard dist > 0.01 else { line.isEnabled = false; return }
        line.isEnabled = true
        line.position = (from + to) / 2
        line.scale = SIMD3<Float>(dist, 1, 1)
        let norm = diff / dist
        let dot = simd_dot(SIMD3<Float>(1, 0, 0), norm)
        let cross = simd_cross(SIMD3<Float>(1, 0, 0), norm)
        let crossLen = simd_length(cross)
        line.orientation = crossLen < 1e-6
            ? simd_quatf(angle: dot < 0 ? Float.pi : 0, axis: SIMD3<Float>(0, 1, 0))
            : simd_quatf(angle: acos(max(-1, min(1, dot))), axis: simd_normalize(cross))
    }

    private func makeLine(from: SIMD3<Float>, to: SIMD3<Float>) -> ModelEntity {
        let line = FadingLine.make(tint: Self.lineColor, opacity: 1, thickness: FadingLine.thin)
        positionLine(line, from: from, to: to)
        return line
    }
}

/// The Reading Desk's dress — chosen in Settings, worn by the panel
/// only while the desk stands. Light and dark to begin with.
enum ReadingDeskTheme: String, CaseIterable, Identifiable {
    case light
    case dark

    var id: String { rawValue }
    var displayName: String { self == .light ? "Light" : "Dark" }

    var scheme: ColorScheme { self == .light ? .light : .dark }

    /// The page behind the words — warm paper, or a quiet near-black.
    var page: Color {
        self == .light
            ? Color(red: 0.98, green: 0.97, blue: 0.94)
            : Color(red: 0.11, green: 0.11, blue: 0.12)
    }
}

/// The in-situ reader's dress: a title bar with the Reading Desk
/// toggle on its left and close on its right, the full reading
/// beneath — the reader itself manages the card's leave and return
/// through its own appear and disappear. On the desk, the panel wears
/// the chosen theme's page instead of glass.
/// A spatial note opened for writing, standing where the note stands:
/// the words to type, and the microphone to speak them instead. The
/// system keyboard carries its own dictation key; Dictate is here as
/// well because a note in a room is often made with both hands full.
///
/// Nothing is kept until Done — except a deletion, which is at once.
struct SpatialNotePanel: View {
    let note: SpatialNotes.Note
    let write: (String) -> Void
    let remove: () -> Void
    let onClose: () -> Void

    @State private var draft: String = ""
    @State private var dictation = SpatialNoteDictation()
    @State private var started = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Note")
                    .font(.headline)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonBorderShape(.circle)
            }
            TextEditor(text: $draft)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.08)))
                .frame(minHeight: 180)
            if let trouble = dictation.trouble {
                Text(trouble)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button {
                    if dictation.isListening {
                        dictation.stop()
                    } else {
                        // The words arrive as they are heard, appended
                        // to whatever is already written.
                        dictation.start(appendingTo: draft) { draft = $0 }
                    }
                } label: {
                    Label(dictation.isListening ? "Stop" : "Dictate",
                          systemImage: dictation.isListening
                              ? "stop.circle" : "mic")
                }
                .buttonStyle(.bordered)
                .tint(dictation.isListening ? .red : nil)
                Spacer()
                Button("Delete", role: .destructive) {
                    dictation.stop()
                    remove()
                }
                Button("Done") {
                    dictation.stop()
                    write(draft)
                    onClose()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 440)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 24))
        .onAppear {
            // The panel may be rebuilt as the room refreshes; the words
            // already typed must not be thrown away by that.
            guard !started else { return }
            started = true
            draft = note.text
        }
        .onDisappear { dictation.stop() }
    }
}

/// Speech to text for a note: the microphone's words, on device when
/// the hardware allows it. Nothing is recorded or kept — the audio
/// goes straight to the recogniser and the words to the draft.
@MainActor @Observable final class SpatialNoteDictation {
    private(set) var isListening = false
    /// What to tell the reader when the microphone cannot be had.
    private(set) var trouble: String?

    private var recogniser: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let engine = AVAudioEngine()

    func start(appendingTo existing: String,
               onWords: @escaping (String) -> Void) {
        guard !isListening else { return }
        trouble = nil
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                guard status == .authorized else {
                    self.trouble = "Speech recognition is not allowed. "
                        + "The keyboard's own microphone key still dictates."
                    return
                }
                self.listen(appendingTo: existing, onWords: onWords)
            }
        }
    }

    private func listen(appendingTo existing: String,
                        onWords: @escaping (String) -> Void) {
        let recogniser = SFSpeechRecognizer()
        guard let recogniser, recogniser.isAvailable else {
            trouble = "No speech recogniser is available for this language."
            return
        }
        self.recogniser = recogniser
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // On device when the hardware can: the words never leave.
        request.requiresOnDeviceRecognition = recogniser.supportsOnDeviceRecognition
        self.request = request

        let stem = existing.isEmpty ? "" : existing + "\n"
        task = recogniser.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                if let result {
                    onWords(stem + result.bestTranscription.formattedString)
                }
                if error != nil || result?.isFinal == true { self?.stop() }
            }
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
            isListening = true
        } catch {
            trouble = "The microphone could not be started."
            stop()
        }
    }

    func stop() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
    }
}

struct MapReaderPanel: View {
    @Environment(VisionModel.self) private var model
    let docID: String
    let title: String
    let onClose: () -> Void

    /// The desk's theme — Settings ▸ Reading Desk.
    @AppStorage("readingDeskTheme") private var deskThemeRaw =
        ReadingDeskTheme.light.rawValue
    /// The reading view inside, shared with VisionReaderView — the
    /// Horizontal view earns a panel wide enough for whole pages.
    @AppStorage("visionReaderMode") private var readerModeRaw = "scroll"

    private var isDesk: Bool { model.readingDeskDocID == docID }
    private var theme: ReadingDeskTheme {
        ReadingDeskTheme(rawValue: deskThemeRaw) ?? .light
    }

    /// Horizontal hugs its columns' full breadth (the reader sizes
    /// itself); every other view keeps the page width.
    private var panelWidth: CGFloat? {
        if isHorizontal { return nil }
        // The margin column earns its width beside the flowing page.
        let flowing = readerModeRaw == "scroll" || readerModeRaw == "outline"
        // 800 (16 Nov 2026, was 640): the room's foot bar — Fold, the four
        // views, the reading's icons, Contents, Find and Aa — needs about
        // 730 points; at 640 it was squeezed in Focus, Outline, AI and
        // References, and Focus could not be pinched again to go back.
        return marginOn && flowing ? 921 : 800   // the page, plus the 280 margin and its rule
    }

    /// The reader's margin column, shared with VisionReaderView.
    @AppStorage("visionReaderMargin") private var marginOn = false

    /// In the room the reading is Horizontal unless Focus, Outline, AI or
    /// References is chosen (15 Nov 2026): Scrolling and Scroll read as it.
    private var isHorizontal: Bool { ["horizontal", "scroll", "faithful"].contains(readerModeRaw) }

    /// Two hands pinched together on the page close the reading — the
    /// opposite of the spread that opened it (2 Nov 2026).
    var body: some View {
        shaped.simultaneousGesture(
            MagnifyGesture().onEnded { value in
                if value.magnification <= EPUBMapView.pinchToClose { onClose() }
            })
    }

    @ViewBuilder private var shaped: some View {
        // Focus (the desk) no longer dresses the panel (19 Nov 2026, Frode):
        // the pages look as they do unfocused; only the room is put away.
        if false {
            // On the desk the panel wears the chosen theme, whole —
            // one continuous sheet of the theme's page, its light or
            // dark throughout the words. (The Horizontal curve, with
            // its per-column glass, belongs to the room.)
            panel
                .background(RoundedRectangle(cornerRadius: 24).fill(theme.page))
                .environment(\.colorScheme, theme.scheme)
        } else if isHorizontal {
            // Horizontal in the room curves its columns, each wearing
            // its own glass inside the reader — the panel adds no flat
            // slab for the text to stick out of.
            panel
        } else {
            panel
                .glassBackgroundEffect()
        }
    }

    /// Whether the panel stands as separate floating pieces — the
    /// room's curved Horizontal — rather than one dressed sheet.
    private var isLoose: Bool { isHorizontal }

    private var panel: some View {
        VStack(spacing: isLoose ? 12 : 0) {
            // No title bar (15 Nov 2026, Frode): the Reading Desk toggle
            // and the pose cycle stand in the reading's foot bar, right
            // of References (`visionReadingInRoom`).
            VisionReaderView(docID: docID)
                // This panel sizes itself to the reading in Horizontal
                // (panelWidth is nil there), so the columns may ask for
                // all the width they need. The reader window cannot,
                // and does not.
                .environment(\.visionReadingHostGrows, true)
                .environment(\.visionReadingInRoom, true)
                // Fold, in the reading's own foot bar.
                .environment(\.visionReadingFold, onClose)
            // (No sphere at the foot, 2 Nov 2026: the reading's own bar
            // and title bar carry its verbs; the selection's chrome dot
            // carries the words', Connects and Show Only among them.)
        }
        .frame(width: panelWidth, height: 800)
        // The space a 3D figure's picture measures itself against, and
        // the page's own size in the same points. Together with the
        // page's real width in metres — which only the attachment
        // knows — these turn a picture's place on the page into a place
        // in the room, so an object comes out of its own picture.
        .coordinateSpace(name: FigureGeometry.pageSpace)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            model.figureGeometry.note(page: docID, size: size)
        }
    }
}

// No #Preview for this card: Xcode's preview agent cannot launch this
// app — the JIT executor times out after 15 s and the blank executor
// stub traps (PreviewsInjection/JITExecutorWaiter.swift:83), which only
// fills the crash reporter. Checked 17 Sep 2026.

/// A citation's record card, opened in-situ by a double-tap: all the
/// data we hold — title, author, year, abstract — with Acquire at the
/// bottom centre for a work the library does not yet have. Acquiring
/// lists it in the Mac's Time view with an ember dot and its DOI.
struct CitationCardPanel: View {
    @Environment(VisionModel.self) private var model
    let citationKey: String
    let title: String
    let author: String
    let year: Int?
    let abstract: String?
    let doi: String?
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonBorderShape(.circle)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text([author, year.map(String.init)]
                        .compactMap { $0 }
                        .filter { !$0.isEmpty }
                        .joined(separator: ", "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    // Everything the Mac gathered of the work: its standing,
                    // abstract, how it is cited, its topics.
                    VisionCitedWorkFacts(doi: doi, title: title, year: year,
                                         ownAbstract: abstract)
                    if let doi, !doi.isEmpty {
                        Text("doi: \(doi)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            Group {
                if model.acquisitionIDs.contains(citationKey) {
                    Label("Listed to acquire", systemImage: "checkmark")
                        .foregroundStyle(.secondary)
                } else {
                    Button("Acquire") {
                        model.requestAcquisition(key: citationKey, title: title,
                                                 author: author, year: year, doi: doi)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.vertical, 12)
        }
        .frame(width: 460, height: 400)
        // Paper, and paper alone: white, wholly opaque, black ink. A
        // record has to read over any room standing behind it, at any
        // brightness — glass and white-on-dark both gave way to the
        // corridor. The light scheme carries the ink: the secondary
        // and tertiary greys resolve against it, so the byline and the
        // DOI stay quiet without going pale.
        .foregroundStyle(.black)
        .environment(\.colorScheme, .light)
        .background(RoundedRectangle(cornerRadius: 24).fill(Color.white))
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 24),
                               displayMode: .never)
    }
}

/// What lies written on the physical floor — a themed history, or
/// nothing. Chosen in Time Data. The world theme keeps the raw value
/// "history", so the setting from before themes still reads.
/// Light paper or dark paper — chosen in Graph Data.
enum VisionTheme: String, CaseIterable, Identifiable {
    case light
    case dark
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

enum FloorShow: String, CaseIterable, Identifiable {
    case world = "history"
    case hypertext
    case hypertextPeople
    case environmental
    case space
    case computing
    case discoveries
    case nothing

    var id: String { rawValue }

    var theme: SankeySpace.FloorTheme? {
        switch self {
        case .world: .world
        case .hypertext: .hypertext
        case .hypertextPeople: .hypertextPeople
        case .environmental: .environmental
        case .space: .space
        case .computing: .computing
        case .discoveries: .discoveries
        case .nothing: nil
        }
    }

    var displayName: String { theme?.displayName ?? "Nothing" }
}

/// The floor put to work: a flat band on the real ground beneath the
/// corridor, world history written along it — each event lying at its
/// year's exact depth, the words running along X so the walker reads
/// them like tiles underfoot. Wikidata's most widely carried events
/// win the floor space when years crowd.
@MainActor
/// How the floor timeline looks — one place to tune it. No wash over
/// the floor (10 Oct 2026; the pale sheet of 5 Oct read too strong):
/// a white pill under each title and year, dark grey words, grey rules.
enum FloorLook {
    /// The pill under each event and year.
    static let bed = Color.white
    static let eventInk = Color(white: 0.22)
    static let yearInk = Color(white: 0.38)
    /// Decade rules across the floor.
    static let ruleWhite: CGFloat = 0.3
    static let ruleOpacity: CGFloat = 0.3
}

final class FloorBand {
    private var content: RealityViewContent?
    private var entity: ModelEntity?

    /// The band's width across the corridor, in points (0.001 ratio:
    /// 1400pt = 1.4m).
    private static let faceWidth: CGFloat = 1400
    /// A whisper above the real floor, so the letters never z-fight
    /// the carpet.
    private static let height: Float = 0.01
    /// Which side of the corridor the band lies on — two timelines
    /// can share the floor, one per arm.
    private let sideOffset: Float
    /// The room's actual floor: a floor-classified plane on the arm
    /// menu's own tracking session — never a second session.
    private var floorAnchor: AnchorEntity?
    private var snapTick: EventSubscription?

    init(sideOffset: Float = 0) {
        self.sideOffset = sideOffset
    }

    func install(in content: RealityViewContent) {
        self.content = content
        let floor = AnchorEntity(.plane(.horizontal, classification: .floor,
                                        minimumBounds: SIMD2<Float>(1, 1)))
        content.add(floor)
        floorAnchor = floor
        // The snap: the band keeps to the real floor as the anchor
        // resolves or refines; until then the world origin stands in.
        snapTick = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.snapToFloor() }
        }
    }

    /// The real floor's world height, when the room has offered one —
    /// trusted only near the world origin's own level.
    private func floorY() -> Float? {
        guard let floorAnchor, floorAnchor.isAnchored else { return nil }
        let y = floorAnchor.position(relativeTo: nil).y
        return (-0.6...0.6).contains(y) ? y : nil
    }

    private func snapToFloor() {
        guard let entity else { return }
        // Pinned every frame: the fist may carry the space, but the
        // band never leaves the floor — the world origin's level
        // standing in until the real floor resolves.
        let target = (floorY() ?? 0) + Self.height
        if abs(entity.position.y - target) > 0.005 {
            entity.position.y = target
        }
    }

    func update(history: SankeySpace.FloorHistory?,
                years: (newest: Int, oldest: Int)?,
                citedSpace: EPUBMapView.CitedSpace,
                shift: SIMD3<Float>) {
        entity?.removeFromParent()
        entity = nil
        guard let content, let history, !history.events.isEmpty,
              let years, years.newest > years.oldest else { return }

        // 1000pt per metre so every year maps to its exact world depth,
        // at 1x scale so the texture height stays within Metal limits
        // (max depth 12m → 12 000 px, comfortably below the 16 384 cap).
        // No Z-scaling on the holder keeps the text crisp and square.
        let faceHeight = CGFloat(citedSpace.depth) * 1000
        let face = FloorHistoryView(history: history,
                                    newest: years.newest, oldest: years.oldest,
                                    sideOffset: sideOffset)
            .frame(width: Self.faceWidth, height: faceHeight)
        let renderer = ImageRenderer(content: face)
        renderer.scale = 1
        renderer.isOpaque = false
        guard let image = renderer.uiImage,
              let plane = ModelEntity.texturedPlane(with: image, ratio: 0.001)
        else { return }

        plane.components.set(MapSpaceNodeComponent())
        // Laid flat, face up; image top = oldest year = far end.
        plane.orientation = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))
        let holder = ModelEntity()
        holder.components.set(MapSpaceNodeComponent())
        holder.addChild(plane)
        // The fist carries the band sideways and along the corridor
        // only — its height is the floor's, never the carry's.
        holder.position = SIMD3<Float>(
            citedSpace.origin.x + sideOffset + shift.x,
            floorY().map { $0 + Self.height } ?? Self.height,
            citedSpace.origin.z - citedSpace.depth / 2 + shift.z)
        content.add(holder)
        entity = holder
    }
}

/// Decade rules spanning the floor from graph to graph: one line
/// across the corridor at every tenth year's depth, tying the two
/// Timeflows and the floor timelines to one calendar. Floor-pinned
/// like the bands — the fist slides them, never lifts them.
@MainActor
final class FloorDecadeLines {
    private var content: RealityViewContent?
    private var holder: Entity?
    private var floorAnchor: AnchorEntity?
    private var snapTick: EventSubscription?
    /// Full width: past the outer band edges (bands reach ±1.45 from centre).
    private static let halfSpan: Float = 1.55
    /// A whisper above the carpet — beneath the bands and their
    /// words, which lie at 0.01.
    private static let height: Float = 0.003

    func install(in content: RealityViewContent) {
        self.content = content
        let floor = AnchorEntity(.plane(.horizontal, classification: .floor,
                                        minimumBounds: SIMD2<Float>(1, 1)))
        content.add(floor)
        floorAnchor = floor
        snapTick = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.snapToFloor() }
        }
    }

    private func floorY() -> Float? {
        guard let floorAnchor, floorAnchor.isAnchored else { return nil }
        let y = floorAnchor.position(relativeTo: nil).y
        return (-0.6...0.6).contains(y) ? y : nil
    }

    private func snapToFloor() {
        guard let holder else { return }
        let target = (floorY() ?? 0) + Self.height
        if abs(holder.position.y - target) > 0.005 {
            holder.position.y = target
        }
    }

    func update(years: (newest: Int, oldest: Int)?,
                citedSpace: EPUBMapView.CitedSpace,
                shift: SIMD3<Float>) {
        holder?.removeFromParent()
        holder = nil
        guard let content, let years, years.newest > years.oldest else { return }
        let span = Float(years.newest - years.oldest)
        // Every decade — thinned to whole tens when a long span would
        // rule the floor into a grate.
        let step = max(10, Int((Double(span) / 400).rounded(.up)) * 10)
        let root = Entity()
        root.components.set(MapSpaceNodeComponent())
        // No pale sheet over the floor for now (10 Oct 2026): the white
        // read too strong. Each title wears its own white pill instead.
        // Quiet grey hairlines: they must show on the pale sheet, where
        // the old white rules vanished.
        var material = UnlitMaterial()
        material.color = .init(tint: UIColor(white: FloorLook.ruleWhite, alpha: FloorLook.ruleOpacity))
        material.blending = .transparent(opacity: 1.0)
        let mesh = MeshResource.generateBox(
            size: SIMD3<Float>(Self.halfSpan * 2, 0.001, 0.004))
        let firstDecade = (years.oldest / 10 + 1) * 10
        for year in stride(from: firstDecade, through: years.newest, by: step) {
            let line = ModelEntity(mesh: mesh, materials: [material])
            let agePlace = Float(years.newest - year) / span
            line.position = SIMD3<Float>(
                0, 0, citedSpace.z(agePlace: agePlace) + shift.z)
            root.addChild(line)
        }
        root.position = SIMD3<Float>(
            citedSpace.origin.x + shift.x, Self.height, 0)
        content.add(root)
        holder = root
    }
}

/// The floor's face: decade rules across the band, and one event line
/// per free year-slot — the widest-carried first, each at its year's
/// exact place on the timeline (the image's vertical axis), its words
/// horizontal. The image's top is the DEEP (oldest) end, matching the
/// flat plane's landing.
struct FloorHistoryView: View {
    let history: SankeySpace.FloorHistory
    let newest: Int
    let oldest: Int
    // Negative = left band, 0 = centre band, positive = right band.
    var sideOffset: Float = -1

    var body: some View {
        Canvas { context, size in
            let span = CGFloat(newest - oldest)
            guard span > 0 else { return }
            func y(_ year: Int) -> CGFloat {
                size.height * CGFloat(year - oldest) / span
            }

            // Decade rule lines.
            let firstDecade = (oldest / 10 + 1) * 10
            // Year labels sit on the OUTSIDE edge of each band (away from
            // the corridor centre). The centre band carries no year labels.
            let yearX: CGFloat
            let yearAnchor: UnitPoint
            if sideOffset < 0 {
                yearX = 12             // left edge = outside of the left band
                yearAnchor = .leading
            } else if sideOffset > 0 {
                yearX = size.width - 12  // right edge = outside of the right band
                yearAnchor = .trailing
            } else {
                yearX = size.width / 2
                yearAnchor = .center
            }
            for year in stride(from: firstDecade, through: newest, by: 10) {
                let rule = y(year)
                // Only draw year numbers for the left and right bands.
                // (The decade rule lines come from FloorDecadeLines, not here.)
                if sideOffset != 0 {
                    // A soft pale bed under every year, the number in
                    // grey — low contrast on the lightened floor.
                    let yearText = Text(String(year))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(FloorLook.yearInk)
                    let resolvedYear = context.resolve(yearText)
                    let yearSize = resolvedYear.measure(
                        in: CGSize(width: 100, height: 30))
                    let bedX = yearAnchor == .leading
                        ? yearX - 6
                        : yearX - yearSize.width - 6
                    let yearBed = CGRect(
                        x: bedX, y: rule - 14 - yearSize.height / 2 - 3,
                        width: yearSize.width + 12,
                        height: yearSize.height + 6)
                    context.fill(
                        Path(roundedRect: yearBed, cornerRadius: yearBed.height / 2),
                        with: .color(FloorLook.bed))
                    context.draw(resolvedYear,
                                 at: CGPoint(x: yearX, y: rule - 14),
                                 anchor: yearAnchor)
                }
            }

            // Events: most widely carried first.
            let lineHeight: CGFloat = 30
            var taken: [CGFloat] = []
            let ordered = history.events
                .filter { $0.year >= oldest && $0.year <= newest }
                .sorted { $0.links > $1.links }
            for event in ordered {
                let row = y(event.year)
                guard row > 20, row < size.height - 20,
                      !taken.contains(where: { abs($0 - row) < lineHeight }) else { continue }
                taken.append(row)
                let words = event.title
                let text = Text(words)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(FloorLook.eventInk)
                let resolved = context.resolve(text)
                let measured = resolved.measure(in: CGSize(width: size.width - 80,
                                                           height: lineHeight))
                let textX: CGFloat
                let textAnchor: UnitPoint
                let bedX: CGFloat
                if sideOffset < 0 {
                    textX = 40; textAnchor = .leading
                    bedX = 28
                } else if sideOffset > 0 {
                    textX = size.width - 40; textAnchor = .trailing
                    bedX = size.width - 28 - measured.width - 24
                } else {
                    textX = size.width / 2; textAnchor = .center
                    bedX = (size.width - measured.width - 24) / 2
                }
                let bed = CGRect(x: bedX, y: row - measured.height / 2 - 5,
                                 width: measured.width + 24,
                                 height: measured.height + 10)
                // A white pill, dark grey words: each title legible on
                // any floor, with no sheet laid over the floor itself.
                context.fill(Path(roundedRect: bed, cornerRadius: bed.height / 2),
                             with: .color(FloorLook.bed))
                context.draw(resolved, at: CGPoint(x: textX, y: row), anchor: textAnchor)
            }
        }
    }
}

/// How the time-spread's data draws — the reader's choice, kept in
/// "timeSpreadStyle" and offered in the Data window.
enum TimeSpreadStyle: String, CaseIterable, Identifiable {
    /// Width carries the value — the Sankey encoding.
    case sankey
    /// Position carries the value — the traditional line graph.
    case graph

    var id: String { rawValue }
    var displayName: String { self == .sankey ? "Sankey" : "Graph" }
}

/// Whether the data lines stand apart or on top of one another —
/// "timeSpreadLayout", offered in Time Data. Overlaid draws every
/// series in one shared field: same-unit series share their true
/// scale; mixed units each fill their own range, so the shapes
/// compare and the labels carry the numbers.
enum TimeSpreadLayout: String, CaseIterable, Identifiable {
    case lanes
    case overlaid

    var id: String { rawValue }
    var displayName: String { self == .lanes ? "Lanes" : "Overlaid" }
}

/// The Timeflows' shared ink: the palettes, each series' colour, and
/// the value normalization — one truth for the flat ribbons and the
/// graph's cylinders alike.
enum TimeSpreadInk {
    /// Frode's chosen graph colours (2026-08-25), darkened a step —
    /// slate, olive, sienna, ochre — extended (2026-08-25) with more
    /// of Tol's muted scheme, darkened the same step: the warm run
    /// reads max, the cool run min.
    static let maxColors: [Color] = [
        Color(red: 0.59, green: 0.46, blue: 0.22),   // ochre, darkened
        Color(red: 0.42, green: 0.27, blue: 0.20),   // sienna, darkened
        Color(red: 0.43, green: 0.10, blue: 0.27),   // wine, darkened
        Color(red: 0.64, green: 0.32, blue: 0.37),   // rose, darkened
        Color(red: 0.69, green: 0.64, blue: 0.37),   // sand, darkened
    ]
    static let minColors: [Color] = [
        Color(red: 0.29, green: 0.37, blue: 0.42),   // slate, darkened
        Color(red: 0.30, green: 0.34, blue: 0.21),   // olive, darkened
        Color(red: 0.21, green: 0.53, blue: 0.48),   // teal, darkened
        Color(red: 0.05, green: 0.37, blue: 0.16),   // green, darkened
        Color(red: 0.16, green: 0.11, blue: 0.43),   // indigo, darkened
    ]

    static func pairIndices(of dataset: SankeySpace.Dataset) -> [String: Int] {
        var indices: [String: Int] = [:]
        for series in dataset.series where indices[series.pair] == nil {
            indices[series.pair] = indices.count
        }
        return indices
    }

    static func color(of series: SankeySpace.Series,
                      pairIndices: [String: Int]) -> Color {
        // The reader's chosen ink first — picked on the Mac, carried
        // by the mirror — the palette by pair otherwise.
        if let hex = series.colorHex, let chosen = color(fromHex: hex) {
            return chosen
        }
        let palette = series.role == .max ? maxColors : minColors
        return palette[(pairIndices[series.pair] ?? 0) % palette.count]
    }

    /// "#RRGGBB" in, a colour out — nil for anything else.
    static func color(fromHex hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        return Color(red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }

    /// The value scale. Lanes share one absolute scale, so magnitudes
    /// compare across series. Overlaid same-unit series keep that
    /// shared truth; overlaid mixed units each fill their own range —
    /// the shapes compare, the key carries the numbers. Nil when the
    /// data is flat.
    static func normalizer(for dataset: SankeySpace.Dataset,
                           layout: TimeSpreadLayout)
        -> ((Double, SankeySpace.Series) -> CGFloat)? {
        let all = dataset.series.flatMap { $0.values.map(\.value) }
        guard let low = all.min(), let high = all.max(), high > low else { return nil }
        let mixedUnits = Set(dataset.series.map(\.unit)).count > 1
        return { value, series in
            if layout == .overlaid && mixedUnits {
                let own = series.values.map(\.value)
                guard let ownLow = own.min(), let ownHigh = own.max(),
                      ownHigh > ownLow else { return 0.5 }
                return CGFloat((value - ownLow) / (ownHigh - ownLow))
            }
            return CGFloat((value - low) / (high - low))
        }
    }
}

/// The graph's key, a card of its own standing in front of the plot:
/// every series' swatch, name, and latest value — one row each.
struct GraphKeyView: View {
    let dataset: SankeySpace.Dataset

    var body: some View {
        let pairIndex = TimeSpreadInk.pairIndices(of: dataset)
        VStack(alignment: .leading, spacing: 7) {
            ForEach(dataset.series) { series in
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(TimeSpreadInk.color(of: series, pairIndices: pairIndex))
                        .frame(width: 16, height: 10)
                    Text(label(for: series))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.55)))
    }

    private func label(for series: SankeySpace.Series) -> String {
        guard let latest = series.values.max(by: { $0.year < $1.year }) else {
            return series.name
        }
        let words = series.role == .min || dataset.series.contains(where: {
            $0.pair == series.pair && $0.id != series.id
        })
            ? "\(series.name) \(series.role.rawValue) "
            : "\(series.name) "
        return words + String(format: "%.1f", latest.value) + " " + series.unit
    }
}

struct SankeyRibbonView: View {
    let dataset: SankeySpace.Dataset
    let newest: Int
    let oldest: Int
    /// The far side's drawing: the year axis runs the other way (so a
    /// year keeps its Z through the plane) while the words still read
    /// left to right.
    var mirrored = false
    var style: TimeSpreadStyle = .sankey
    var layout: TimeSpreadLayout = .lanes

    var body: some View {
        Canvas { context, size in
            let span = CGFloat(newest - oldest)
            guard span > 0 else { return }
            func x(_ year: Int) -> CGFloat {
                let toward = size.width * CGFloat(newest - year) / span
                return mirrored ? size.width - toward : toward
            }

            // The value scale and the colours — the shared ink, so the
            // cylinders and these ribbons can never disagree.
            guard let norm = TimeSpreadInk.normalizer(for: dataset, layout: layout)
            else { return }
            func halfWidth(_ value: Double, in series: SankeySpace.Series) -> CGFloat {
                3 + (layout == .overlaid ? 44 : 30) * norm(value, series)
            }
            let pairIndex = TimeSpreadInk.pairIndices(of: dataset)
            func seriesColor(_ series: SankeySpace.Series) -> Color {
                TimeSpreadInk.color(of: series, pairIndices: pairIndex)
            }

            // The key lives on its own card IN FRONT of the graph
            // (GraphKeyView) — the plot here carries only the data.
            let contentTop: CGFloat = 16

            // Decade ticks, on the corridor's very Zs.
            let firstDecade = (oldest / 10 + 1) * 10
            for year in stride(from: firstDecade, through: newest, by: 10) {
                let tick = x(year)
                var line = Path()
                line.move(to: CGPoint(x: tick, y: contentTop))
                line.addLine(to: CGPoint(x: tick, y: size.height - 16))
                context.stroke(line, with: .color(.white.opacity(0.25)), lineWidth: 1)
                context.draw(
                    Text(String(year)).font(.system(size: 9)).foregroundStyle(.white.opacity(0.7)),
                    at: CGPoint(x: tick, y: size.height - 8))
            }

            // The graph style's series are CYLINDERS in the room, not
            // ink on this plane — the face then carries only the key
            // and the ticks.
            guard style == .sankey else { return }

            let plotBottom = size.height - 40
            let lanes = dataset.series.count
            let laneHeight = (size.height - contentTop - 36) / CGFloat(max(lanes, 1))
            // Overlaid ribbons draw the widest first, so smaller ones
            // stay visible on top of them.
            let drawOrder: [(Int, SankeySpace.Series)]
            if layout == .overlaid {
                drawOrder = dataset.series.enumerated().sorted { left, right in
                    let mean = { (entry: SankeySpace.Series) -> CGFloat in
                        let widths = entry.values.map { norm($0.value, entry) }
                        return widths.reduce(0, +) / CGFloat(max(widths.count, 1))
                    }
                    return mean(left.element) > mean(right.element)
                }.map { ($0.offset, $0.element) }
            } else {
                drawOrder = Array(dataset.series.enumerated()).map { ($0.offset, $0.element) }
            }
            for (index, series) in drawOrder {
                let color = seriesColor(series)

                let points = series.values
                    .filter { $0.year >= oldest && $0.year <= newest }
                    .sorted { $0.year > $1.year }   // newest (left) first
                guard points.count >= 2 else { continue }

                // The ribbon: its own lane, or the shared middle when
                // overlaid.
                let center = layout == .overlaid
                    ? contentTop + (plotBottom - contentTop) / 2
                    : contentTop + laneHeight * (CGFloat(index) + 0.5)
                var ribbon = Path()
                ribbon.move(to: CGPoint(x: x(points[0].year),
                                        y: center - halfWidth(points[0].value, in: series)))
                for point in points.dropFirst() {
                    ribbon.addLine(to: CGPoint(x: x(point.year),
                                               y: center - halfWidth(point.value, in: series)))
                }
                for point in points.reversed() {
                    ribbon.addLine(to: CGPoint(x: x(point.year),
                                               y: center + halfWidth(point.value, in: series)))
                }
                ribbon.closeSubpath()
                context.fill(ribbon, with: .color(
                    color.opacity(layout == .overlaid ? 0.5 : 0.82)))
            }
        }
    }
}

// MARK: - Room-scale Concept Space

/// Manages AI-generated paper concepts as free-floating 3-D cards spread at
/// head height across the ImmersiveSpace. A single tap shows connection lines
/// Renders concept cards as rasterized texture planes (same approach as hallway
/// nodes) so they appear alongside the existing space without hiding anything.
@MainActor
final class ConceptSpaceManager {
    private var content: RealityViewContent?
    private var conceptEntities: [String: ModelEntity] = [:]
    private var connectionEntities: [Entity] = []
    private var orbitEntities: [Entity] = []
    private var detailEntity: Entity?
    private var highlightEntities: [String: Entity] = [:]

    private(set) var isOpen = false
    private(set) var selectedConceptID: String? = nil

    static let cardPrefix  = "cs2.card."
    static let orbitPrefix = "cs2.orbit."

    func install(in content: RealityViewContent) {
        self.content = content
    }

    func open(concepts: [MergedConcept], room: String) {
        guard let content else { return }
        for (_, e) in conceptEntities { e.removeFromParent() }
        conceptEntities = [:]
        highlightEntities = [:]
        clearConnections()
        clearOrbit()
        hideDetail()
        selectedConceptID = nil

        let saved = SpatialLayoutStore.load("ConceptSpace-\(room)")
        let cols = 10
        let spacingX: Float = 0.50
        let spacingY: Float = 0.32
        let totalW = Float(min(concepts.count, cols) - 1) * spacingX
        let startX = -totalW / 2
        let startY: Float = 1.70
        let baseZ: Float = -1.8

        for (i, concept) in concepts.enumerated() {
            let col = i % cols
            let row = i / cols
            let defaultPos = SIMD3<Float>(
                startX + Float(col) * spacingX,
                startY - Float(row) * spacingY,
                baseZ)
            let pos: SIMD3<Float>
            if let sv = saved["c_" + concept.id] {
                pos = SIMD3<Float>(Float(sv.x), Float(sv.y), Float(sv.z))
            } else {
                pos = defaultPos
            }

            guard let plane = makeCardPlane(concept: concept) else { continue }
            plane.name = Self.cardPrefix + concept.id
            plane.position = pos
            content.add(plane)
            conceptEntities[concept.id] = plane
        }

        isOpen = true
    }

    func close() {
        for (_, e) in conceptEntities { e.removeFromParent() }
        conceptEntities = [:]
        highlightEntities = [:]
        clearConnections()
        clearOrbit()
        hideDetail()
        selectedConceptID = nil
        isOpen = false
    }

    func saveLayout(room: String) {
        var positions: [String: SIMD3<Double>] = [:]
        for (id, entity) in conceptEntities {
            let p = entity.position
            positions["c_" + id] = SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z))
        }
        SpatialLayoutStore.save("ConceptSpace-\(room)", positions)
    }

    func selectOrDeselect(_ conceptID: String, concept: MergedConcept,
                          model: VisionModel) {
        for (_, h) in highlightEntities { h.removeFromParent() }
        highlightEntities = [:]
        clearConnections()
        clearOrbit()
        hideDetail()

        if selectedConceptID == conceptID {
            selectedConceptID = nil
            return
        }
        selectedConceptID = conceptID

        guard let content,
              let selectedEntity = conceptEntities[conceptID] else { return }

        addHighlight(to: selectedEntity, id: conceptID)

        let fromPos = selectedEntity.position
        for relatedID in concept.relatedConceptIDs {
            guard let toEntity = conceptEntities[relatedID] else { continue }
            let line = makeLine(from: fromPos, to: toEntity.position)
            content.add(line)
            connectionEntities.append(line)
        }

        let docIDs = concept.sourceDocIDs
        for (i, docID) in docIDs.enumerated() {
            guard let entry = model.index.byID[docID] else { continue }
            let angle = 2 * Float.pi * Float(i) / Float(max(docIDs.count, 1))
            let radius: Float = 0.50
            let orbitPos = fromPos + SIMD3<Float>(
                radius * cos(angle), 0, radius * sin(angle))

            let cardView = RoomDocOrbitCardView(entry: entry)
                .frame(maxWidth: 150)
                .fixedSize(horizontal: false, vertical: true)
            guard let image = UIImage.image(cardView, 150),
                  let orbitPlane = ModelEntity.texturedPlane(with: image, ratio: 0.001)
            else { continue }

            let orbitResult = ModelEntity.box(
                with: orbitPlane,
                backPlane: nil,
                color: .white,
                depth: 0.005,
                margins: 0.004,
                opacity: 0.40,
                cornerRadius: 0.007,
                useBorder: true,
                borderColor: XRColourRoles.orbitBorder.uiColor
            )
            orbitResult.modelEntity.components.set(CollisionComponent(
                shapes: [orbitResult.collisionShape], mode: .default))
            orbitResult.modelEntity.components.set(InputTargetComponent())
            orbitResult.modelEntity.name = Self.orbitPrefix + docID
            orbitResult.modelEntity.position = orbitPos
            content.add(orbitResult.modelEntity)
            orbitEntities.append(orbitResult.modelEntity)
        }
    }

    func showDetail(for concept: MergedConcept, model: VisionModel) {
        hideDetail()
        guard let content,
              let cardEntity = conceptEntities[concept.id] else { return }
        let sourceEntries = concept.sourceDocIDs.compactMap { model.index.byID[$0] }

        let detailView = RoomConceptDetailView(concept: concept, sourceEntries: sourceEntries)
            .frame(maxWidth: 260)
            .fixedSize(horizontal: false, vertical: true)
        guard let image = UIImage.image(detailView, 260),
              let plane = ModelEntity.texturedPlane(with: image, ratio: 0.001)
        else { return }

        let detailResult = ModelEntity.box(
            with: plane,
            backPlane: nil,
            color: .white,
            depth: 0.007,
            margins: 0.006,
            opacity: 0.50,
            cornerRadius: 0.010,
            useBorder: false,
            borderColor: .clear
        )
        detailResult.modelEntity.name = "cs2.detail." + concept.id
        detailResult.modelEntity.position = cardEntity.position + SIMD3<Float>(0, 0.22, 0)
        content.add(detailResult.modelEntity)
        detailEntity = detailResult.modelEntity
    }

    func hideDetail() {
        detailEntity?.removeFromParent()
        detailEntity = nil
    }

    /// Returns the draggable entity that contains the given entity, or nil.
    func rootDragEntity(for entity: Entity) -> Entity? {
        guard isOpen else { return nil }
        var node: Entity? = entity
        while let n = node {
            if n.name.hasPrefix(Self.cardPrefix) || n.name.hasPrefix(Self.orbitPrefix) {
                return n
            }
            node = n.parent
        }
        return nil
    }

    /// Returns the concept ID for the tapped entity, or nil.
    func conceptID(for entity: Entity) -> String? {
        guard isOpen else { return nil }
        var node: Entity? = entity
        while let n = node {
            if n.name.hasPrefix(Self.cardPrefix) {
                return String(n.name.dropFirst(Self.cardPrefix.count))
            }
            node = n.parent
        }
        return nil
    }

    private func makeCardPlane(concept: MergedConcept) -> ModelEntity? {
        let cardView = RoomConceptCardView(concept: concept)
            .frame(maxWidth: 180)
            .fixedSize(horizontal: false, vertical: true)
        let plane: ModelEntity
        if let img = UIImage.image(cardView, 180),
           let textured = ModelEntity.texturedPlane(with: img, ratio: 0.001) {
            plane = textured
        } else {
            // Image renderer unavailable — bare white slab so cards are
            // at least tappable and visible.
            var mat = UnlitMaterial()
            mat.color = .init(tint: UIColor.white.withAlphaComponent(0.50))
            plane = ModelEntity(
                mesh: .generateBox(size: SIMD3<Float>(0.18, 0.10, 0.004)),
                materials: [mat])
            plane.components.set(CollisionComponent(
                shapes: [.generateBox(size: SIMD3<Float>(0.18, 0.10, 0.004))], mode: .default))
            plane.components.set(InputTargetComponent())
            plane.components.set(HoverEffectComponent())
            return plane
        }
        let result = ModelEntity.box(
            with: plane,
            backPlane: nil,
            color: .white,
            depth: 0.006,
            margins: 0.005,
            opacity: 0.35,
            cornerRadius: 0.008,
            useBorder: false,
            borderColor: .clear
        )
        result.modelEntity.components.set(CollisionComponent(
            shapes: [result.collisionShape], mode: .default))
        result.modelEntity.components.set(InputTargetComponent())
        result.modelEntity.components.set(HoverEffectComponent())
        return result.modelEntity
    }

    private func clearConnections() {
        connectionEntities.forEach { $0.removeFromParent() }
        connectionEntities = []
    }

    private func clearOrbit() {
        orbitEntities.forEach { $0.removeFromParent() }
        orbitEntities = []
    }

    private func addHighlight(to card: Entity, id: String) {
        var mat = UnlitMaterial()
        mat.color = .init(tint: XRColourRoles.conceptSpaceHighlight.uiColor)
        let highlight = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.240, 0.130, 0.005)),
            materials: [mat])
        highlight.name = "cs2.highlight." + id
        highlight.position = SIMD3<Float>(0, 0, -0.010)
        card.addChild(highlight)
        highlightEntities[id] = highlight
    }

    private func makeLine(from: SIMD3<Float>, to: SIMD3<Float>) -> Entity {
        let diff = to - from
        let length = simd_length(diff)
        guard length > 0.01 else { return Entity() }
        var mat = UnlitMaterial()
        mat.color = .init(tint: XRColourRoles.conceptSpaceLine.uiColor)
        let entity = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.004, length, 0.004)),
            materials: [mat])
        entity.position = (from + to) / 2
        let dir = simd_normalize(diff)
        let up = SIMD3<Float>(0, 1, 0)
        let dot = simd_dot(up, dir)
        if abs(dot) < 0.9999 {
            let axis = simd_normalize(simd_cross(up, dir))
            entity.orientation = simd_quatf(angle: acos(max(-1, min(1, dot))), axis: axis)
        } else if dot < 0 {
            entity.orientation = simd_quatf(angle: Float.pi, axis: SIMD3<Float>(1, 0, 0))
        }
        return entity
    }
}

// MARK: - Concept Space SwiftUI card views

struct RoomConceptCardView: View {
    let concept: MergedConcept
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(concept.name)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
            if !concept.aiDescription.isEmpty {
                Text(concept.aiDescription)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 4) {
                Image(systemName: "doc.text").font(.system(size: 9))
                Text("\(concept.sourceDocIDs.count)").font(.system(size: 9))
            }
            .foregroundStyle(.secondary)
        }
        .padding(10)
    }
}

struct RoomDocOrbitCardView: View {
    let entry: IndexEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.doc.title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(2)
            Text(entry.doc.displayAuthor)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(8)
    }
}

struct RoomConceptDetailView: View {
    let concept: MergedConcept
    let sourceEntries: [IndexEntry]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(concept.name)
                .font(.title3.weight(.semibold))
            let description = concept.userDefinition ?? (concept.aiDescription.isEmpty ? nil : concept.aiDescription)
            if let description {
                Text(description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if !sourceEntries.isEmpty {
                Divider()
                Text("Documents (\(sourceEntries.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(sourceEntries.prefix(8)) { entry in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.doc.title)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Text(entry.doc.displayAuthor)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if sourceEntries.count > 8 {
                    Text("+\(sourceEntries.count - 8) more")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
    }
}
/// The mark at the end of a stance's line, on the card it reaches: the
/// ✓ to confirm it and ✗ to sever it — the severing asked once more before
/// it is done — and nothing else (4 Nov 2026): the relation's name is the
/// one the reader just chose. The quotes behind a stance open beneath on
/// ❝; a confirmed connection wears a filled check.
struct StanceMarkView: View {
    let mark: VisionModel.StanceMarkInfo
    let confirm: () -> Void
    let sever: () -> Void
    @State private var asking = false
    @State private var showsEvidence = false

    var body: some View {
        VStack(alignment: .center, spacing: 6) {
            HStack(spacing: 6) {
                // The check and the cross alone (4 Nov 2026, Frode): the
                // relation was chosen by name, so the mark need not say it.
                buttons
                // Quotes only where there are some — a stance's.
                if mark.sourceQuote != nil || mark.targetQuote != nil || mark.rationale != nil {
                    Button { showsEvidence.toggle() } label: { Text("\u{275D}") }
                        .buttonStyle(.plain)
                }
            }
            if asking {
                HStack(spacing: 8) {
                    Text("Sever this connection?").font(.system(size: 12))
                    Button("Cancel") { asking = false }
                    Button("Sever", role: .destructive) { asking = false; sever() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            if showsEvidence {
                VStack(alignment: .leading, spacing: 4) {
                    if let quote = mark.sourceQuote {
                        Text("\u{201C}\(quote)\u{201D}").font(.system(size: 11, design: .serif))
                    }
                    if let quote = mark.targetQuote {
                        Text("\u{201C}\(quote)\u{201D}").font(.system(size: 11, design: .serif))
                            .foregroundStyle(.secondary)
                    }
                    if let rationale = mark.rationale {
                        Text(rationale).font(.system(size: 10)).foregroundStyle(.tertiary)
                    }
                }
                .frame(width: 320, alignment: .leading)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.08).opacity(0.85)))
    }

    private var buttons: some View {
        HStack(spacing: 4) {
            Button(action: confirm) {
                Image(systemName: mark.confirmed ? "checkmark.circle.fill" : "checkmark.circle")
                    .foregroundStyle(mark.confirmed ? Color.green : Color.white)
            }
            .help("Confirm Connection")
            Button { asking = true } label: {
                Image(systemName: "xmark.circle")
            }
            .help("Sever Connection")
        }
        .buttonStyle(.plain)
        .font(.system(size: 18))
    }
}

// MARK: - The silver sphere

// ChromeSphere — VERBATIM from Author (AuthorMobile/Views/Document/
// SelectionDot.swift, 2 Nov 2026), so the two apps' silver spheres look
// and light alike. Author is canonical for this one: re-copy it when it
// changes there. ChromeHover.usda (the look-reactive chrome) came with it;
// where a target does not carry it, plain mirror chrome stands in.
/// The selection dot on Vision Pro as a real chrome ball: a mirror-metal
/// sphere in RealityKit, lit and reflecting by the system's estimate of
/// the room — the Environment when one is up — rather than the painted
/// gradients of `SelectionDot`, which stand in for that on flat screens.
struct ChromeSphere: View {
    var size: CGFloat = 22
    var lifted = false

    @Environment(\.physicalMetrics) private var metrics

    var body: some View {
        // The sphere's radius in metres, from its size in points, so it is
        // as big in the room as the flat dot is on the page.
        let radius = Float(metrics.convert(size / 2, to: .meters))

        RealityView { content in
            let sphere = ModelEntity(mesh: .generateSphere(radius: radius),
                                     materials: [await Self.chrome()])
            sphere.name = "chrome"
            // Sunk half into the page: its centre on the page's surface, so
            // a hemisphere stands out of the text rather than a ball resting
            // on it.
            sphere.position.z = -radius

            // The room's light, in full: in the shared space visionOS lights
            // RealityKit content from ARKit's estimate of the real
            // surroundings (or the open Environment), and that estimate is
            // what the chrome reflects.
            sphere.components.set(EnvironmentLightingConfigurationComponent(environmentLightingWeight: 1.0))

            // No look or pinch of its own: the editor lays a transparent
            // target over it, whose look fades the menu in beside it (a look
            // drives either a RealityKit effect or a SwiftUI one, not both,
            // and the menu is SwiftUI).

            content.add(sphere)
        } update: { content in
            // Lifting as the flat dot does while its menu is open.
            content.entities.first { $0.name == "chrome" }?
                .scale = SIMD3(repeating: lifted ? 1.15 : 1)
        }
        .frame(width: size, height: size)
        .frame(depth: size)
        .animation(.easeOut(duration: 0.12), value: lifted)
    }

    /// Whether ChromeHover.usda loaded, so the look grows the ball.
    @MainActor private static var hasHoverMaterial = false

    /// The same chrome, for spheres made in RealityKit itself — Cards'
    /// (17 Oct 2026).
    @MainActor static func material() async -> any RealityKit.Material { await chrome() }

    /// The look-reactive chrome from ChromeHover.usda; plain mirror chrome
    /// should it fail to load.
    @MainActor private static func chrome() async -> any RealityKit.Material {
        if let url = Bundle.main.url(forResource: "ChromeHover", withExtension: "usda"),
           let material = try? await ShaderGraphMaterial(named: "/Root/ChromeHover", from: url) {
            hasHoverMaterial = true
            return material
        }
        hasHoverMaterial = false
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(white: 0.97, alpha: 1))
        material.metallic = 1.0
        material.roughness = 0.0
        material.clearcoat = 1.0
        material.clearcoatRoughness = 0.0
        return material
    }
}

/// The silver sphere at the foot of an open reading (2 Nov 2026), as
/// Author's at the foot of a chosen card (CardSphereBar): the chrome ball,
/// drawn only, under an invisible circle that is the Menu's label and
/// takes the pinch; pinched, the system's own menu opens from it, its
/// choices one under another.
struct ReadingSphereMenu<Items: View>: View {
    @ViewBuilder let items: () -> Items
    @State private var opened = false

    var body: some View {
        // No presented menu can open on a RealityKit attachment (there is
        // no window to present into): pinched, the sphere unfolds its
        // choices above it, in the panel itself; pinched again, folds them.
        VStack(spacing: 8) {
            if opened {
                VStack(alignment: .leading, spacing: 2) {
                    items()
                }
                .buttonStyle(SphereRowStyle())
                .padding(6)
                .fixedSize()
                .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 16))
            }
            Button {
                opened.toggle()
            } label: {
            ZStack {
                // A deliberate dark disc behind the sphere, round and
                // placed on purpose, not the Menu's own faint platter.
                Circle()
                    .fill(Color.black.opacity(0.55))
                    .frame(width: 28, height: 28)
                ChromeSphere(size: 22, lifted: opened)
                    .allowsHitTesting(false)
                Circle()
                    .fill(Color.white.opacity(0.002))
            }
            .frame(width: 34, height: 34)
            .contentShape(.hoverEffect, Circle())
            .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .hoverEffectDisabled(true)
        }
    }
}

/// A row of the sphere's column: plain words, a soft wash while pressed.
private struct SphereRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(Color.white.opacity(configuration.isPressed ? 0.15 : 0)))
            .contentShape(Rectangle())
            .hoverEffect(.highlight)
    }
}

// MARK: - Color Spheres' textures (2 Nov 2026)

/// The wrap of a Color Sphere: its colours as soft vertical bands round an
/// equirectangular strip, the last melting back into the first so the seam
/// never shows. Made once per set of colours and kept.
@MainActor
enum SphereTextures {
    private static var made: [String: TextureResource] = [:]
    private static var making: [String: Task<TextureResource?, Never>] = [:]

    static func texture(for hexes: [String]) async -> TextureResource? {
        let key = hexes.joined(separator: ",")
        if let known = made[key] { return known }
        if let pending = making[key] { return await pending.value }
        let task = Task<TextureResource?, Never> { @MainActor in
            guard let image = strip(hexes) else { return nil }
            return try? await TextureResource(image: image, withName: "sphere-" + key,
                                              options: .init(semantic: .color))
        }
        making[key] = task
        let texture = await task.value
        making[key] = nil
        if let texture { made[key] = texture }
        return texture
    }

    private static func strip(_ hexes: [String]) -> CGImage? {
        let width = 256, height = 128
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Plain sRGB components, the gradient's own space — never a colour
        // in another space for CoreGraphics to drop.
        let colors = (hexes + [hexes[0]]).map { hex -> CGColor in
            let (r, g, b) = OrigamiTags.Tag(id: "", name: "", color: hex, words: []).rgb
            return CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
        }
        let stops = (0..<colors.count).map { CGFloat($0) / CGFloat(colors.count - 1) }
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                        colors: colors as CFArray, locations: stops) else { return nil }
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: 0), options: [])
        return context.makeImage()
    }
}

// MARK: - Fast plates' pictures (8 Nov 2026)

/// A Fast paper's face, baked once into a picture and kept: the same title,
/// colours and choice at the same size share one texture.
@MainActor
enum FastPlates {
    private static var made: [String: TextureResource] = [:]
    private static var making: [String: Task<TextureResource?, Never>] = [:]

    static func texture(key: String, view: some View) async -> TextureResource? {
        if let known = made[key] { return known }
        if let pending = making[key] { return await pending.value }
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { return nil }
        let task = Task<TextureResource?, Never> { @MainActor in
            try? await TextureResource(image: image, options: .init(semantic: .color))
        }
        making[key] = task
        let texture = await task.value
        making[key] = nil
        if let texture { made[key] = texture }
        return texture
    }
}

// MARK: - Drop to Relate (8 Nov 2026)

/// What the model is making of two papers brought together: its words as
/// they arrive, who made them, or why it could not.
@MainActor @Observable
final class RelateAnswer {
    let first: String
    let second: String
    var text = ""
    var by = ""
    var failure: String?
    var working = true
    init(first: String, second: String) {
        self.first = first
        self.second = second
    }
}

/// Marks the relation's panel, so a pinch on it puts the relation away.
struct RelatePanelComponent: Component {}

/// The panel over a relation's line: the two titles, then the model's
/// account of how they relate — "Reading both…" while it works.
struct RelatePanelView: View {
    let answer: RelateAnswer

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How they relate")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(answer.first)  \u{2194}  \(answer.second)")
                .font(.headline)
                .lineLimit(4)
            if let failure = answer.failure {
                Text(failure)
                    .font(.body)
                    .foregroundStyle(.secondary)
            } else if answer.text.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Reading both\u{2026}")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(answer.text)
                    .font(.body)
            }
            HStack {
                if !answer.by.isEmpty {
                    Text(answer.by)
                }
                Spacer()
                Text("Pinch to put away")
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
        .padding(22)
        .frame(width: 440, alignment: .leading)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 24))
    }
}

/// One paper dropped on another (8 Nov 2026, Frode): it bounces back, a
/// white line pulses between the two while the model reads them, and its
/// account of how they relate stands over the line. One relation at a
/// time; the line and panel follow the two cards wherever they are taken,
/// and a pinch on the panel puts it away.
@MainActor
private final class RelateLines: MapLineLayer {
    private var root: Entity?
    private var line: ModelEntity?
    private var panel: Entity?
    private var ends: (from: String, to: String)?
    private var answer: RelateAnswer?
    private var began: CFTimeInterval = 0
    /// The model's reading, cancelled if another relation takes its place.
    var work: Task<Void, Never>?

    /// The panel's place above the line's middle, and its size in the room.
    private static let panelLift = SIMD3<Float>(0, 0.17, 0.05)
    private static let panelScale: Float = 0.6

    func install(in content: RealityViewContent) {
        RelatePanelComponent.registerComponent()
        let r = Entity()
        r.name = "relate.lines"
        content.add(r)
        root = r
    }

    /// A new relation between two cards; any standing one gives way.
    func begin(from: String, to: String, first: String, second: String) -> RelateAnswer {
        clear()
        let answer = RelateAnswer(first: first, second: second)
        self.answer = answer
        ends = (from, to)
        began = CACurrentMediaTime()
        guard let root else { return answer }
        let line = FadingLine.make(tint: .white, opacity: 1, thickness: FadingLine.thick * 1.6)
        line.isEnabled = false
        line.components.set(OpacityComponent(opacity: 0.4))
        root.addChild(line)
        self.line = line
        let panel = Entity()
        panel.components.set(ViewAttachmentComponent(rootView: RelatePanelView(answer: answer)))
        panel.components.set(BillboardComponent())
        panel.components.set(RelatePanelComponent())
        // A pinch target over the whole panel — 440 points at 1360 to the
        // metre, scaled — generous in height, as the words grow.
        panel.components.set(CollisionComponent(
            shapes: [.generateBox(size: SIMD3<Float>(0.34, 0.3, 0.02))]))
        panel.components.set(InputTargetComponent())
        panel.scale = SIMD3<Float>(repeating: Self.panelScale)
        panel.isEnabled = false
        root.addChild(panel)
        self.panel = panel
        return answer
    }

    /// Whether the relation standing joins these two cards, either way.
    func joins(_ a: String, _ b: String) -> Bool {
        guard let ends else { return false }
        return (ends.from == a && ends.to == b) || (ends.from == b && ends.to == a)
    }

    /// Whether the entity is (inside) the relation's panel.
    func owns(_ entity: Entity) -> Bool {
        var node: Entity? = entity
        while let current = node {
            if current.components.has(RelatePanelComponent.self) { return true }
            node = current.parent
        }
        return false
    }

    func clear() {
        work?.cancel()
        work = nil
        line?.removeFromParent()
        panel?.removeFromParent()
        line = nil
        panel = nil
        ends = nil
        answer = nil
    }

    var needsPositions: Bool { ends != nil }

    func relayout(positions: [String: SIMD3<Float>]) {
        guard let ends, let line, let panel else { return }
        guard let a = positions[ends.from], let b = positions[ends.to] else {
            line.isEnabled = false
            panel.isEnabled = false
            return
        }
        let diff = b - a
        let dist = simd_length(diff)
        if dist > 0.01 {
            line.isEnabled = true
            line.position = (a + b) / 2
            line.scale = SIMD3<Float>(dist, 1, 1)
            let norm = diff / dist
            let cross = simd_cross(SIMD3<Float>(1, 0, 0), norm)
            let crossLen = simd_length(cross)
            line.orientation = crossLen < 1e-6
                ? simd_quatf(angle: norm.x < 0 ? Float.pi : 0, axis: SIMD3<Float>(0, 1, 0))
                : simd_quatf(angle: acos(max(-1, min(1, norm.x))), axis: cross / crossLen)
        } else {
            line.isEnabled = false
        }
        // Pulsing while the model reads — a breath a second — then steady.
        let working = answer?.working ?? false
        let t = Float(CACurrentMediaTime() - began)
        let opacity: Float = working ? 0.35 + 0.65 * (0.5 + 0.5 * sin(t * 2 * .pi * 1.1)) : 0.9
        if line.components[OpacityComponent.self]?.opacity != opacity {
            line.components.set(OpacityComponent(opacity: opacity))
        }
        // The panel waits for the bounce to settle before it stands.
        panel.isEnabled = t > 0.45
        let place = (a + b) / 2 + Self.panelLift
        if simd_distance(panel.position, place) > 0.0005 { panel.position = place }
    }
}

// MARK: - Rubber balls (9 Nov 2026 — for Tom Haymes)

/// A Solid Sphere's ball, found by the rubber-ball flight: its pivot (which
/// squashes on impact, the ball within keeping its bands' turn) and the
/// ball's radius in the room.
struct SolidBallComponent: Component {
    let radius: Float
}

/// Solid Spheres behave as rubber balls once let go. Thrown, one flies off
/// the hand at the speed it left it; falls under gravity; bounces off every
/// real surface the headset has found (walls, tables, the ceiling, the
/// floor) with a rubber ball's spring and a little scuff; squashes where it
/// strikes; and rolls to rest on the floor. Taken again in flight, it is
/// caught. At rest, the room is told where it lies, and it stays there.
///
/// The flight is its own: the map engine places every card itself, so the
/// ball is moved here each frame rather than handed to RealityKit's physics,
/// which would fight it. Steps are a few milliseconds long, so a hard throw
/// cannot pass through a wall between two frames.
@MainActor
final class RubberBalls {
    /// Gravity, m/s².
    static let gravity: Float = 9.81
    /// The share of its speed into a surface a ball keeps coming off it —
    /// a lively rubber ball.
    static let restitution: Float = 0.78
    /// The share of its speed along a surface kept through a bounce.
    static let scuff: Float = 0.86
    /// Slowing while it rolls on the floor, m/s², and in the air, per second.
    static let rolling: Float = 0.8
    static let airDrag: Float = 0.04
    /// Below this speed into the floor a bounce becomes a roll.
    static let settleBounce: Float = 0.35
    /// The fastest a hand may throw, m/s, and a pressed ball's pop off a wall.
    static let maxThrow: Float = 9
    static let pop: Float = 0.9
    /// The longest a flight may last, s.
    static let maxFlight: Double = 20

    private struct Flight {
        var centre: SIMD3<Float>        // the ball's centre, world
        var velocity: SIMD3<Float>
        var offset = SIMD3<Float>.zero  // node → ball centre, world
        var radius: Float = 0.02
        /// The ball's place on its card read on the first frame of flight.
        var measured = false
        var rolling = false
        var still: Double = 0
        var squash: Float = 0
        var squashAxis = SIMD3<Float>(0, 1, 0)
        var squashSpeed: Float = 0
        let began: Double
        /// Where its node stood when the flight began — home, when the room
        /// knows no slot of its own for it (18 Nov 2026).
        var start = SIMD3<Float>.zero
    }

    /// A ball standing still in the room, which a flying one may strike
    /// (18 Nov 2026, Frode: billiard balls).
    private struct Standing {
        let node: Entity
        let centre: SIMD3<Float>
        let offset: SIMD3<Float>
        let radius: Float
    }

    private var flights: [String: Flight] = [:]
    private var standing: [String: Standing] = [:]
    /// The share of their closing speed two balls keep — billiard balls'.
    static let ballRestitution: Float = 0.92
    /// The real floor as RealityKit anchors it — the same anchor the floor's
    /// timelines stand on — read when no classified floor plane is known.
    private var floorAnchor: AnchorEntity?
    private var surfaces: [RoomSurfaces.Surface] = []
    private var surfacesRead: Double = 0
    private var subscription: EventSubscription?
    private weak var roomSurfaces: RoomSurfaces?
    private let nodeQuery = EntityQuery(where: .has(EPUBNodeIDComponent.self))
    /// A ball come to rest: its node's place, and where it set off from.
    var onRest: ((String, SIMD3<Float>, SIMD3<Float>) -> Void)?

    var isFlying: Bool { !flights.isEmpty }

    func install(in content: RealityViewContent, surfaces: RoomSurfaces) {
        SolidBallComponent.registerComponent()
        roomSurfaces = surfaces
        let floor = AnchorEntity(.plane(.horizontal, classification: .floor,
                                        minimumBounds: SIMD2<Float>(0.5, 0.5)))
        content.add(floor)
        floorAnchor = floor
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated {
                self?.step(scene: event.scene, dt: Float(event.deltaTime))
            }
        }
    }

    /// A ball let go at `node` with the hand's `velocity`.
    func launch(id: String, node: SIMD3<Float>, velocity: SIMD3<Float>,
                pressedAgainst normal: SIMD3<Float>?) {
        var v = velocity
        let speed = simd_length(v)
        if speed > Self.maxThrow { v *= Self.maxThrow / speed }
        // Let go pressed into a wall: the rubber pushes back.
        if let normal { v += normal * Self.pop }
        var flight = Flight(centre: node, velocity: v, began: CACurrentMediaTime())
        flight.start = node
        flights[id] = flight
        surfacesRead = 0
    }

    /// Taken by the hand in flight: caught, left wherever the hand has it.
    func catchBall(_ id: String) {
        flights[id] = nil
    }

    private static func pivot(in entity: Entity) -> Entity? {
        if entity.components.has(SolidBallComponent.self) { return entity }
        for child in entity.children {
            if let found = pivot(in: child) { return found }
        }
        return nil
    }

    private func step(scene: RealityKit.Scene, dt frame: Float) {
        guard !flights.isEmpty, frame > 0 else { return }
        let now = CACurrentMediaTime()
        // The room's surfaces, read again twice a second while balls fly.
        if now - surfacesRead > 0.5 {
            surfaces = roomSurfaces?.surfaces() ?? []
            surfacesRead = now
        }
        let floorY = floorHeight()
        var entities: [String: Entity] = [:]
        for node in scene.performQuery(nodeQuery) {
            if let id = node.components[EPUBNodeIDComponent.self]?.id, flights[id] != nil { entities[id] = node }
        }
        // The balls standing still, read again with the surfaces: they do
        // not move until struck.
        if surfacesRead == now { readStanding(scene: scene) }
        for (id, var flight) in flights where !flight.measured {
            guard let node = entities[id] else { continue }
            flight.measured = true
            if let pivot = Self.pivot(in: node) {
                flight.offset = pivot.position(relativeTo: nil) - node.position(relativeTo: nil)
                // The ball as drawn, measured in the room — not reckoned
                // from the card's sizes — so it rests on the floor, not
                // above it.
                let drawn = pivot.visualBounds(relativeTo: nil).extents
                let measured = min(drawn.x, drawn.y, drawn.z) / 2
                flight.radius = measured > 0.002 ? measured
                    : pivot.components[SolidBallComponent.self]?.radius ?? flight.radius
                flight.centre += flight.offset
            }
            flights[id] = flight
            standing[id] = nil
        }
        let dt = min(frame, 1 / 20)
        let steps = max(1, Int((dt / 0.004).rounded(.up)))
        let h = dt / Float(steps)
        // Every ball in flight steps together, so two meet as they would.
        for _ in 0..<steps {
            for id in Array(flights.keys) {
                guard var flight = flights[id], flight.measured else { continue }
                advance(&flight, by: h, floorY: floorY)
                flights[id] = flight
            }
            collide(now: now, entities: &entities)
        }
        for (id, var flight) in flights {
            // The squash springs back, a little overshoot and settle.
            flight.squashSpeed += (-flight.squash * 900 - flight.squashSpeed * 22) * dt
            flight.squash += flight.squashSpeed * dt
            let speed = simd_length(flight.velocity)
            flight.still = flight.rolling && speed < 0.03 ? flight.still + Double(dt) : 0
            if let node = entities[id], flight.measured {
                node.setPosition(flight.centre - flight.offset, relativeTo: nil)
                if let pivot = Self.pivot(in: node) { wear(flight, on: pivot, dt: dt) }
            }
            let done = flight.still > 0.25 || now - flight.began > Self.maxFlight
            if done {
                flights[id] = nil
                if let pivot = entities[id].flatMap(Self.pivot(in:)) { pivot.scale = .one }
                onRest?(id, flight.centre - flight.offset, flight.start)
            } else {
                flights[id] = flight
            }
        }
    }

    /// Every Solid Sphere standing still in the room: its node, its ball's
    /// centre and radius as drawn.
    private func readStanding(scene: RealityKit.Scene) {
        standing = [:]
        for node in scene.performQuery(nodeQuery) {
            guard let id = node.components[EPUBNodeIDComponent.self]?.id, flights[id] == nil,
                  node.isEnabled, let pivot = Self.pivot(in: node) else { continue }
            let centre = pivot.position(relativeTo: nil)
            let drawn = pivot.visualBounds(relativeTo: nil).extents
            let measured = min(drawn.x, drawn.y, drawn.z) / 2
            let radius = measured > 0.002 ? measured : pivot.components[SolidBallComponent.self]?.radius ?? 0.02
            standing[id] = Standing(node: node, centre: centre,
                                    offset: centre - node.position(relativeTo: nil), radius: radius)
        }
    }

    /// Billiard balls (18 Nov 2026, Frode): a ball in flight that meets one
    /// standing sets it rolling — equal weights, so it hands over the speed
    /// it carries along the line between their centres, keeping the rest —
    /// and two in flight that meet trade theirs along that line.
    private func collide(now: Double, entities: inout [String: Entity]) {
        let ids = flights.keys.filter { flights[$0]?.measured == true }
        // Flying against standing.
        for id in ids {
            guard var a = flights[id] else { continue }
            for (other, ball) in standing {
                let reach = a.radius + ball.radius
                var n = ball.centre - a.centre
                let distance = simd_length(n)
                guard distance < reach, distance > 1e-5 else { continue }
                n /= distance
                let closing = simd_dot(a.velocity, n)
                guard closing > 0 else { continue }
                let share = closing * (1 + Self.ballRestitution) / 2
                a.velocity -= n * share
                a.centre -= n * (reach - distance)
                var struck = Flight(centre: ball.centre, velocity: n * share, began: now)
                struck.measured = true
                struck.offset = ball.offset
                struck.radius = ball.radius
                struck.start = ball.centre - ball.offset
                flights[other] = struck
                entities[other] = ball.node
                standing[other] = nil
            }
            flights[id] = a
        }
        // Flying against flying.
        let flying = flights.keys.filter { flights[$0]?.measured == true }.sorted()
        for (i, first) in flying.enumerated() {
            for second in flying[(i + 1)...] {
                guard var a = flights[first], var b = flights[second] else { continue }
                let reach = a.radius + b.radius
                var n = b.centre - a.centre
                let distance = simd_length(n)
                guard distance < reach, distance > 1e-5 else { continue }
                n /= distance
                let closing = simd_dot(a.velocity - b.velocity, n)
                guard closing > 0 else { continue }
                let share = closing * (1 + Self.ballRestitution) / 2
                a.velocity -= n * share
                b.velocity += n * share
                let overlap = (reach - distance) / 2
                a.centre -= n * overlap
                b.centre += n * overlap
                a.rolling = false
                b.rolling = false
                flights[first] = a
                flights[second] = b
            }
        }
    }

    /// The floor's height, the surest first (9 Nov 2026 — balls had been
    /// coming to rest on a seat or a low table, or on the room's origin, when
    /// the floor itself was not yet found): a plane the headset classified
    /// as floor; else the floor anchor; else the lowest upward surface near
    /// the ground that is not a seat or a table; else the room's own level.
    private func floorHeight() -> Float {
        if let floor = surfaces.filter(\.isFloor).map(\.centre.y).min() { return floor }
        if let anchor = floorAnchor, anchor.isAnchored {
            let y = anchor.position(relativeTo: nil).y
            if (-1.0...0.6).contains(y) { return y }
        }
        if let low = surfaces.filter({ $0.normal.y > 0.85 && $0.centre.y < 0.3 && !$0.isSeatOrTable })
            .map(\.centre.y).min() { return low }
        return 0
    }

    /// One short step: gravity, the air, and whatever surface it meets.
    private func advance(_ f: inout Flight, by h: Float, floorY: Float) {
        // Gravity always: a ball rolling on a table rolls off its edge and
        // drops; whatever it rests on holds it up step by step.
        f.velocity.y -= Self.gravity * h
        f.velocity *= max(0, 1 - Self.airDrag * h)
        f.rolling = false
        let before = f.centre
        f.centre += f.velocity * h
        // Every surface found, approached from the room's side.
        for surface in surfaces {
            var n = surface.normal
            var was = simd_dot(before - surface.centre, n)
            if was < 0 { n = -n; was = -was }
            let now = simd_dot(f.centre - surface.centre, n)
            guard now < f.radius, was > -f.radius else { continue }
            let local = surface.extentFromOrigin * SIMD4<Float>(f.centre, 1)
            guard abs(local.x) < surface.halfWidth + f.radius * 0.5,
                  abs(local.z) < surface.halfHeight + f.radius * 0.5 else { continue }
            hit(&f, normal: n, depth: f.radius - now)
        }
        // The floor: the one found, else the room's own level — always there.
        if f.centre.y < floorY + f.radius {
            hit(&f, normal: SIMD3<Float>(0, 1, 0), depth: floorY + f.radius - f.centre.y)
        }
        // Rolling on whatever holds it up — the floor, a table — slowing.
        if f.rolling {
            let flat = SIMD3<Float>(f.velocity.x, 0, f.velocity.z)
            let speed = simd_length(flat)
            if speed > 1e-4 {
                let slowed = max(0, speed - Self.rolling * h)
                f.velocity = flat * (slowed / speed)
            }
        }
    }

    /// Off a surface: out of it, its speed into it turned back with rubber's
    /// spring, its speed along it scuffed — and a squash for the eye.
    private func hit(_ f: inout Flight, normal n: SIMD3<Float>, depth: Float) {
        f.centre += n * depth
        let into = simd_dot(f.velocity, n)
        guard into < 0 else { return }
        let along = f.velocity - n * into
        let isFloor = n.y > 0.85
        if isFloor && -into < Self.settleBounce {
            f.velocity = along
            f.rolling = true
        } else {
            f.velocity = along * Self.scuff - n * into * Self.restitution
            f.rolling = false
        }
        let blow = min(0.32, -into * 0.06)
        if blow > f.squash {
            f.squash = blow
            f.squashSpeed = 0
            f.squashAxis = n
        }
    }

    /// The ball as the flight has it: squashed along the surface it struck,
    /// and turning as it rolls.
    private func wear(_ f: Flight, on pivot: Entity, dt: Float) {
        let s = max(-0.2, min(0.35, f.squash))
        if abs(s) > 0.002 {
            pivot.setOrientation(simd_quatf(from: SIMD3<Float>(1, 0, 0), to: f.squashAxis), relativeTo: nil)
            pivot.scale = SIMD3<Float>(1 - s, 1 + s * 0.5, 1 + s * 0.5)
        } else if pivot.scale != .one {
            pivot.scale = .one
        }
        // Rolling (or spinning on along a wall): the ball within turns.
        let flat = SIMD3<Float>(f.velocity.x, 0, f.velocity.z)
        let speed = simd_length(flat)
        if speed > 0.01, let ball = pivot.children.first {
            let axis = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), flat))
            let turn = simd_quatf(angle: speed / max(f.radius, 0.005) * dt, axis: axis)
            ball.setOrientation(turn * ball.orientation(relativeTo: nil), relativeTo: nil)
        }
    }
}

// MARK: - The carried space's give (9 Nov 2026)

/// The fist carries the space exactly — every node's place moves with it,
/// and the commit is unchanged — but what the reader sees of each card
/// hangs on a spring behind that place: carried, a card trails a little,
/// stopping it overshoots and wobbles to rest. Cards near the fist follow
/// tightly; those further off are looser, so the room moves like something
/// with body rather than a rigid sheet. Only the card's `card.body` moves,
/// so its collision, its lines and its saved place are never disturbed.
@MainActor
final class SpaceJelly {
    /// Where the fist took hold — the stiffest point of the room.
    var grip: SIMD3<Float>?
    /// The spring's natural frequency, rad/s, at the fist and 2 m off, and
    /// its damping ratio (under 1: an overshoot, a wobble, then still).
    // More give (9 Nov 2026, Frode): softer springs and a longer leash,
    // so a hard carry swings the room's cards well behind and back.
    static let nearOmega: Float = 15
    static let farOmega: Float = 6
    /// 0.3 until 11 Nov 2026: the hand's tremor kept the cards ringing — a
    /// jiggle through the carry. 0.55 still trails and catches up with a
    /// small overshoot, but settles before the next tremor can add to it.
    static let damping: Float = 0.55
    /// The furthest a card's face may trail its place.
    static let maxTrail: Float = 0.6

    private struct Spring {
        weak var body: Entity?
        let base: SIMD3<Float>
        var offset = SIMD3<Float>.zero
        var velocity = SIMD3<Float>.zero
        let omega: Float
    }

    private var springs: [ObjectIdentifier: Spring] = [:]
    private var subscription: EventSubscription?
    /// Let go (10 Nov 2026): no wobble back — every face goes home at once,
    /// critically damped, in about a tenth of a second, without overshoot.
    private var calm = false

    /// The fist has let go.
    func letGo() { calm = true }
    /// A fist has taken hold again.
    func takeHold() { calm = false }

    /// How far, in the room, a card's face hangs from its place now — nil
    /// while it is still. The stands and lines are drawn to the face, so
    /// they swing with it (9 Nov 2026).
    func faceShift(_ node: Entity) -> SIMD3<Float>? {
        guard !springs.isEmpty,
              let body = node.children.first(where: { $0.name == MapCardTick.bodyName }),
              let spring = springs[ObjectIdentifier(body)] else { return nil }
        return node.convert(direction: spring.offset, to: nil)
    }

    func install(in content: RealityViewContent) {
        guard subscription == nil else { return }
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.step(dt: Float(event.deltaTime)) }
        }
    }

    /// The node has been carried by `delta` (world): its face stays behind,
    /// to be pulled after it.
    func carry(_ node: Entity, by delta: SIMD3<Float>) {
        guard let body = node.children.first(where: { $0.name == MapCardTick.bodyName }) else { return }
        let key = ObjectIdentifier(body)
        if springs[key] == nil {
            let distance = grip.map { simd_distance($0, node.position(relativeTo: nil)) } ?? 1
            let t = min(1, distance / 2)
            springs[key] = Spring(body: body, base: body.position,
                                  omega: Self.nearOmega + (Self.farOmega - Self.nearOmega) * t)
        }
        // In the card's own frame: a card turned to the reader trails along
        // the way the room went, not along its own face — and only across
        // the floor (10 Nov 2026): no bounce up and down as it settles.
        var level = delta
        level.y = 0
        let local = node.convert(direction: level, from: nil)
        springs[key]!.offset -= local
        let trail = simd_length(springs[key]!.offset)
        if trail > Self.maxTrail { springs[key]!.offset *= Self.maxTrail / trail }
    }

    private func step(dt frame: Float) {
        guard !springs.isEmpty, frame > 0 else { return }
        let dt = min(frame, 1 / 30)
        // Changed in place, the finished let go after: writing into the
        // dictionary while walking it copied every spring each frame.
        var finished: [ObjectIdentifier] = []
        for index in springs.indices {
            let key = springs.keys[index]
            var spring = springs.values[index]
            guard let body = spring.body, body.parent != nil else { finished.append(key); continue }
            // Semi-implicit Euler: steady at these stiffnesses and steps.
            // Let go, the spring is stiff and critically damped: home at
            // once, never past it.
            let omega = calm ? Float(40) : spring.omega
            let damping = calm ? Float(1) : Self.damping
            // In slices short enough to stay steady however slow the frame
            // (19 Nov 2026, Frode: a large set let go shook, then flew off
            // and the headset fell over). At 30 frames a second the let-go
            // spring's damping step was 2.7 — past the 2 where semi-implicit
            // Euler holds — so each frame overshot more than the last.
            let slices = max(1, Int((dt * omega / 0.15).rounded(.up)))
            let h = dt / Float(slices)
            for _ in 0..<slices {
                let accel = -omega * omega * spring.offset
                    - 2 * damping * omega * spring.velocity
                spring.velocity += accel * h
                spring.offset += spring.velocity * h
            }
            // Never further than the leash, never not a number.
            let trail = simd_length(spring.offset)
            if !trail.isFinite || !simd_length(spring.velocity).isFinite {
                body.position = spring.base
                finished.append(key)
                continue
            }
            if trail > Self.maxTrail {
                spring.offset *= Self.maxTrail / trail
                // At the leash it no longer pushes outward.
                let out = spring.offset / Self.maxTrail
                let outward = simd_dot(spring.velocity, out)
                if outward > 0 { spring.velocity -= out * outward }
            }
            if simd_length(spring.offset) < 0.0003, simd_length(spring.velocity) < 0.003 {
                body.position = spring.base
                finished.append(key)
                continue
            }
            body.position = spring.base + spring.offset
            springs.values[index] = spring
        }
        for key in finished { springs[key] = nil }
    }
}

// MARK: - Dust connectors (9 Nov 2026)

/// Left hand pinches, then the right (9 Nov 2026, eased the same night):
/// the left's pinch may be a tap — held or let go — and the right's must
/// come between a quarter second and two and a half seconds after it, so a
/// two-hand spread, whose pinches land together, never summons it. The dust
/// appears at the right hand and follows it while that pinch is held.
@MainActor
final class TwoHandPinch {
    private var tips: [(thumb: AnchorEntity, index: AnchorEntity)] = []
    /// Each hand's palm and middle fingertip: a pinch leaves the middle
    /// finger open, a fist curls it — so two fists never summon dust.
    private var openness: [(palm: AnchorEntity, middle: AnchorEntity)] = []
    private var pinched = [false, false]
    private var wasPinched = [false, false]
    /// When each hand's pinch began.
    private var pinchBegan: [CFTimeInterval] = [0, 0]

    /// The left hand holds the pinch now — alone, or begun after the
    /// right's (10 Nov 2026): the left hand chooses and connects, it does
    /// not carry nodes, so a node it takes stays where it stands.
    var leftHandHolds: Bool {
        pinched[0] && (!pinched[1] || pinchBegan[0] > pinchBegan[1])
    }
    private var leftAt: CFTimeInterval?
    /// The node the left hand pinched on — the connector's first end.
    private var leftNode: String?
    /// The right pinch that summoned the dust, still held: it carries it.
    private var carrying = false
    private var subscription: EventSubscription?
    /// The moment it happens: where the right hand pinched, and the node
    /// the left hand pinched on.
    var onSummon: ((SIMD3<Float>, String) -> Void)?
    /// The node a point is on or very near, if any (10 Nov 2026): the left
    /// hand's pinch must be on the node the connection starts from.
    var nodeAt: ((SIMD3<Float>) -> String?)?
    /// The right hand, still pinched, moving the dust it summoned.
    var onCarry: ((SIMD3<Float>) -> Void)?
    /// The right hand letting the dust go — laid where it is.
    var onRelease: (() -> Void)?
    /// Whether summoning may happen now (no fist carrying, say).
    var allowed: (() -> Bool)?

    /// Thumb and index tips closer than this pinch; further than the
    /// second they part — no flicker between. (Tracked joints sit inside
    /// the fingertips: touching tips read 1.5–2.5 cm apart.)
    static let closeWithin: Float = 0.025
    static let openBeyond: Float = 0.04

    func install(in content: RealityViewContent) {
        guard subscription == nil else { return }
        for side in [AnchoringComponent.Target.Chirality.left, .right] {
            let thumb = AnchorEntity(.hand(side, location: .joint(for: .thumbTip)))
            let index = AnchorEntity(.hand(side, location: .joint(for: .indexFingerTip)))
            let palm = AnchorEntity(.hand(side, location: .palm))
            let middle = AnchorEntity(.hand(side, location: .joint(for: .middleFingerTip)))
            content.add(thumb)
            content.add(index)
            content.add(palm)
            content.add(middle)
            tips.append((thumb, index))
            openness.append((palm, middle))
        }
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func pinchPoint(_ hand: Int) -> SIMD3<Float>? {
        let (thumb, index) = tips[hand]
        guard thumb.isAnchored, index.isAnchored else { pinched[hand] = false; return nil }
        let a = thumb.position(relativeTo: nil), b = index.position(relativeTo: nil)
        guard a != .zero, b != .zero else { pinched[hand] = false; return nil }
        let gap = simd_distance(a, b)
        pinched[hand] = pinched[hand] ? gap < Self.openBeyond : gap < Self.closeWithin
        return (a + b) / 2
    }

    /// The hand open enough to be pinching, not making a fist.
    private func isOpen(_ hand: Int) -> Bool {
        let (palm, middle) = openness[hand]
        guard palm.isAnchored, middle.isAnchored else { return true }
        return simd_distance(palm.position(relativeTo: nil), middle.position(relativeTo: nil)) > 0.055
    }

    private func tick() {
        guard tips.count == 2, openness.count == 2 else { return }
        let left = pinchPoint(0)
        let right = pinchPoint(1)
        let now = CACurrentMediaTime()
        for hand in 0..<2 where pinched[hand] && !wasPinched[hand] { pinchBegan[hand] = now }
        defer { wasPinched = pinched }
        // The left hand's pinch begins: the window opens.
        if pinched[0], !wasPinched[0] {
            // Only a pinch on (or right beside) a node begins a connection.
            if let left, let node = nodeAt?(left) {
                leftAt = now
                leftNode = node
                print("Dust: left pinch on \(node)")
            } else {
                leftAt = nil
                leftNode = nil
                print("Dust: left pinch, but not on a node")
            }
        }
        // The right, carrying the dust it summoned, until it lets go.
        if carrying {
            if pinched[1], let right {
                onCarry?(right)
            } else {
                carrying = false
                print("Dust: let go")
                onRelease?()
            }
            return
        }
        guard pinched[1], !wasPinched[1], let right else { return }
        guard let leftAt, let leftNode else { print("Dust: right pinch, but no left pinch on a node before it"); return }
        let after = now - leftAt
        guard after >= 0.25, after <= 2.5 else {
            print("Dust: right pinch \(String(format: "%.2f", after)) s after the left — wants 0.25–2.5 s")
            return
        }
        guard isOpen(1) else { print("Dust: right hand reads as a fist"); return }
        guard allowed?() ?? true else { print("Dust: a fist is carrying the space"); return }
        self.leftAt = nil
        self.leftNode = nil
        carrying = true
        print("Dust: summoned from \(leftNode)")
        onSummon?(right, leftNode)
    }
}

/// The summoned dust: a small pulsing constellation of glowing motes. Taken
/// and laid on a node it settles beside that node, fire trailing from the
/// node to it; laid on another node, it becomes a connector between the two.
/// A double tap on loose dust lets it go.
/// A concept thrown to the floor goes up in a brief puff of smoke (15 Nov
/// 2026): a burst of soft grey motes, rising and spreading a little, gone
/// within about a second; the emitter is taken away after.
@MainActor
private final class SmokePuffs {
    private var root: Entity?

    func install(in content: RealityViewContent) {
        let r = Entity()
        r.name = "smoke.root"
        content.add(r)
        root = r
    }

    func puff(at point: SIMD3<Float>) {
        guard let root else { return }
        let puff = Entity()
        puff.position = point
        var smoke = ParticleEmitterComponent()
        smoke.emitterShape = .sphere
        smoke.emitterShapeSize = SIMD3<Float>(repeating: 0.04)
        smoke.birthLocation = .volume
        smoke.speed = 0.12
        smoke.speedVariation = 0.06
        smoke.emissionDirection = SIMD3<Float>(0, 1, 0)
        smoke.timing = .once(warmUp: 0, emit: .init(duration: 0.12))
        smoke.mainEmitter.birthRate = 900
        smoke.mainEmitter.lifeSpan = 0.9
        smoke.mainEmitter.lifeSpanVariation = 0.25
        smoke.mainEmitter.size = 0.018
        smoke.mainEmitter.sizeMultiplierAtEndOfLifespan = 2.6
        smoke.mainEmitter.acceleration = SIMD3<Float>(0, 0.08, 0)
        smoke.mainEmitter.dampingFactor = 2.5
        smoke.mainEmitter.blendMode = .alpha
        smoke.mainEmitter.color = .evolving(start: .single(UIColor(white: 0.82, alpha: 0.55)),
                                            end: .single(UIColor(white: 0.6, alpha: 0)))
        puff.components.set(smoke)
        root.addChild(puff)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            puff.removeFromParent()
        }
    }
}

@MainActor
private final class DustSeed: MapLineLayer {
    static let name = "dust.seed"
    private var root: Entity?
    private(set) var dust: Entity?
    /// The node it was laid on first, when it has been.
    private(set) var boundTo: String?
    var dragStart: SIMD3<Float>?
    private var tail: Lightning?
    private var began: CFTimeInterval = 0

    func install(in content: RealityViewContent) {
        let r = Entity()
        r.name = "dust.root"
        content.add(r)
        root = r
    }

    func owns(_ entity: Entity) -> Bool {
        var node: Entity? = entity
        while let current = node {
            if current.name == Self.name { return true }
            node = current.parent
        }
        return false
    }

    /// Dust, here — any dust already standing gives way.
    func spawn(at place: SIMD3<Float>) {
        dissolve()
        guard let root else { return }
        let seed = Entity()
        seed.name = Self.name
        seed.position = place
        var motes = ParticleEmitterComponent()
        motes.emitterShape = .sphere
        // Gathered at the middle (10 Nov 2026): born in a small core and
        // barely drifting, inside the metal sphere.
        motes.emitterShapeSize = SIMD3<Float>(repeating: 0.008)
        motes.birthLocation = .volume
        motes.speed = 0.0015
        motes.mainEmitter.birthRate = 260
        motes.mainEmitter.lifeSpan = 1.6
        motes.mainEmitter.size = 0.0012
        motes.mainEmitter.blendMode = .additive
        motes.mainEmitter.color = .evolving(start: .single(UIColor(white: 1, alpha: 1)),
                                            end: .single(UIColor(red: 1, green: 0.85, blue: 0.55, alpha: 0)))
        seed.components.set(motes)
        // A sphere of polished, see-through metal holds the dust (10 Nov
        // 2026), so the cloud reads as one thing to take.
        var metal = PhysicallyBasedMaterial()
        metal.baseColor = .init(tint: UIColor(white: 0.9, alpha: 1))
        metal.metallic = .init(floatLiteral: 1)
        metal.roughness = .init(floatLiteral: 0.12)
        metal.blending = .transparent(opacity: .init(floatLiteral: 0.38))
        metal.writesDepth = false
        // Small (10 Nov 2026): a pea of metal in the hand, not a ball.
        let shell = ModelEntity(mesh: .generateSphere(radius: 0.018), materials: [metal])
        seed.addChild(shell)
        seed.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.035)]))
        seed.components.set(InputTargetComponent())
        seed.components.set(HoverEffectComponent())
        root.addChild(seed)
        dust = seed
        began = CACurrentMediaTime()
    }

    func bind(to id: String) {
        boundTo = id
        if tail == nil, let root {
            let line = Lightning(fire: false)
            root.addChild(line.entity)
            tail = line
        }
    }

    func dissolve() {
        dust?.removeFromParent()
        dust = nil
        boundTo = nil
        dragStart = nil
        tail?.entity.removeFromParent()
        tail = nil
    }

    var needsPositions: Bool { dust != nil }

    func relayout(positions: [String: SIMD3<Float>]) {
        guard let dust else { return }
        let t = Float(CACurrentMediaTime() - began)
        // A slow breath.
        dust.scale = SIMD3<Float>(repeating: 1 + 0.14 * sin(t * 2.6))
        guard let boundTo, let node = positions[boundTo] else { return }
        // It stays wherever the hand put it (10 Nov 2026) — it is no longer
        // parked beside its node, which took it from the right hand.
        tail?.update(from: node, to: dust.position, time: t)
    }
}

/// A line of electric fire: a jagged strand that flickers, a brighter core
/// in a soft glow, quietest at its ends. (`fire: false` — the dust's faint
/// trailing thread.)
@MainActor
final class Lightning {
    let entity = Entity()
    private var core: [ModelEntity] = []
    private var halo: [ModelEntity] = []
    private static let segments = 14
    private var jitter: [SIMD2<Float>] = []
    private let fire: Bool

    init(fire: Bool) {
        self.fire = fire
        let unit = MeshResource.generateBox(size: SIMD3<Float>(1, 1, 1))
        var bright = UnlitMaterial(color: UIColor(white: 1, alpha: fire ? 0.95 : 0.5))
        bright.blending = .transparent(opacity: .init(floatLiteral: fire ? 0.95 : 0.5))
        bright.writesDepth = false
        var soft = UnlitMaterial(color: UIColor(red: 1, green: 0.88, blue: 0.7, alpha: fire ? 0.22 : 0.1))
        soft.blending = .transparent(opacity: .init(floatLiteral: fire ? 0.22 : 0.1))
        soft.writesDepth = false
        for _ in 0..<Self.segments {
            let c = ModelEntity(mesh: unit, materials: [bright])
            let h = ModelEntity(mesh: unit, materials: [soft])
            entity.addChild(c)
            entity.addChild(h)
            core.append(c)
            halo.append(h)
        }
        jitter = Array(repeating: .zero, count: Self.segments + 1)
    }

    func update(from a: SIMD3<Float>, to b: SIMD3<Float>, time: Float) {
        let span = b - a
        let length = simd_length(span)
        guard length > 0.01 else { entity.isEnabled = false; return }
        entity.isEnabled = true
        let along = span / length
        // Two directions across the strand to jag it in.
        var side = simd_cross(along, SIMD3<Float>(0, 1, 0))
        if simd_length(side) < 1e-3 { side = simd_cross(along, SIMD3<Float>(1, 0, 0)) }
        side = simd_normalize(side)
        let up = simd_cross(side, along)
        // Nearly straight (10 Nov 2026, Frode: much less fluttering): no
        // random jag, only a slow smooth sway of a few millimetres along
        // the strand, still at its ends.
        let reach = min(0.003, length * 0.01) * (fire ? 1 : 0.6)
        jitter = (0...Self.segments).map { i in
            let u = Float(i) / Float(Self.segments)
            let taper = sin(u * .pi)
            let f = Float(i)
            return SIMD2<Float>(sin(time * 0.9 + f * 0.55), cos(time * 0.7 + f * 0.8)) * reach * taper
        }
        let points = (0...Self.segments).map { i -> SIMD3<Float> in
            let u = Float(i) / Float(Self.segments)
            return a + span * u + side * jitter[i].x + up * jitter[i].y
        }
        // A gentle breath, about every four seconds.
        let pulse = 0.9 + 0.1 * sin(time * 1.6)
        for i in 0..<Self.segments {
            let p = points[i], q = points[i + 1]
            let d = q - p
            let l = simd_length(d)
            guard l > 1e-5 else { continue }
            let turn = simd_quatf(from: SIMD3<Float>(1, 0, 0), to: d / l)
            let mid = (p + q) / 2
            let u = (Float(i) + 0.5) / Float(Self.segments)
            let ends = 0.4 + 0.6 * sin(u * .pi)
            core[i].position = mid
            core[i].orientation = turn
            core[i].scale = SIMD3<Float>(l, 0.0011 * ends * pulse, 0.0011 * ends * pulse) * (fire ? 1 : 0.7)
            halo[i].position = mid
            halo[i].orientation = turn
            halo[i].scale = SIMD3<Float>(l, 0.006 * ends * pulse, 0.006 * ends * pulse) * (fire ? 1 : 0.6)
        }
    }
}

/// The room's dust connectors (simplified 10 Nov 2026, Frode: once made,
/// no animation): each a plain still line between its two nodes, stopping
/// at their borders, following them; its words above its middle. A double
/// tap on the line opens its window.
@MainActor
private final class ConnectorSpindles: MapLineLayer {
    static let hitPrefix = "connector.hit."
    private var root: Entity?
    /// The cards' measured sizes, so each line stops at their borders.
    var sizes: EPUBMapView.CardSizes?
    private struct Spindle {
        let connector: VisionModel.NodeConnector
        let line: ModelEntity
        let hit: Entity
        let label: Entity
    }
    private var spindles: [Spindle] = []
    private var shown: [VisionModel.NodeConnector] = []
    private let ends = LineEnds()

    func install(in content: RealityViewContent) {
        let r = Entity()
        r.name = "connector.spindles"
        content.add(r)
        root = r
    }

    func connectorID(for entity: Entity) -> String? {
        var node: Entity? = entity
        while let current = node {
            if current.name.hasPrefix(Self.hitPrefix) { return String(current.name.dropFirst(Self.hitPrefix.count)) }
            node = current.parent
        }
        return nil
    }

    func rebuild(_ connectors: [VisionModel.NodeConnector]) {
        guard connectors != shown, let root else { return }
        shown = connectors
        for s in spindles {
            s.line.removeFromParent()
            s.hit.removeFromParent()
            s.label.removeFromParent()
        }
        ends.reset()
        var white = UnlitMaterial(color: UIColor(white: 1, alpha: 0.85))
        white.blending = .transparent(opacity: .init(floatLiteral: 0.85))
        let unit = MeshResource.generateBox(size: SIMD3<Float>(1, 1, 1))
        spindles = connectors.map { c in
            let line = ModelEntity(mesh: unit, materials: [white])
            line.isEnabled = false
            root.addChild(line)
            let hit = Entity()
            hit.name = Self.hitPrefix + c.id
            hit.components.set(CollisionComponent(shapes: [.generateBox(size: SIMD3<Float>(1, 0.035, 0.035))]))
            hit.components.set(InputTargetComponent())
            hit.components.set(HoverEffectComponent())
            root.addChild(hit)
            let label = Entity()
            label.components.set(ViewAttachmentComponent(rootView: ConnectorLabel(connector: c)))
            label.components.set(BillboardComponent())
            label.scale = SIMD3<Float>(repeating: 0.5)
            root.addChild(label)
            return Spindle(connector: c, line: line, hit: hit, label: label)
        }
    }

    var needsPositions: Bool { !spindles.isEmpty }

    /// How far along the way to the other card this card's border lies,
    /// by its measured face — as the room's other lines are trimmed.
    private func share(_ id: String, _ delta: SIMD3<Float>) -> Float {
        guard let size = sizes?.shown[id] else { return 0 }
        let half = size / 2 + SIMD2<Float>(repeating: 0.006)
        let x = abs(delta.x) > 1e-5 ? half.x / abs(delta.x) : .infinity
        let y = abs(delta.y) > 1e-5 ? half.y / abs(delta.y) : .infinity
        let t = min(x, y)
        return t.isFinite ? t : 0
    }

    func relayout(positions: [String: SIMD3<Float>]) {
        for s in spindles {
            guard let a = positions[s.connector.from], let b = positions[s.connector.to] else {
                s.line.isEnabled = false
                s.hit.isEnabled = false
                s.label.isEnabled = false
                continue
            }
            // Still lines are left alone.
            guard ends.moved(s.line, a, b, sizes: sizes?.shown[s.connector.from], sizes?.shown[s.connector.to])
            else { continue }
            let delta = b - a
            let start = share(s.connector.from, delta), stop = share(s.connector.to, delta)
            guard start + stop < 1 else {
                s.line.isEnabled = false
                s.hit.isEnabled = false
                s.label.isEnabled = false
                continue
            }
            let p = a + delta * start, q = b - delta * stop
            let span = q - p
            let length = simd_length(span)
            let turn = simd_quatf(from: SIMD3<Float>(1, 0, 0), to: span / max(length, 1e-5))
            let mid = (p + q) / 2
            s.line.isEnabled = true
            s.line.position = mid
            s.line.orientation = turn
            s.line.scale = SIMD3<Float>(length, 0.0016, 0.0016)
            s.hit.isEnabled = true
            s.hit.position = mid
            s.hit.orientation = turn
            s.hit.scale = SIMD3<Float>(max(length, 0.04), 1, 1)
            s.label.isEnabled = true
            s.label.position = mid + SIMD3<Float>(0, 0.035, 0)
        }
    }
}

/// The words beside a connector: its kind, what the reader said, and which
/// to read first — nothing while there is nothing to say.
struct ConnectorLabel: View {
    let connector: VisionModel.NodeConnector

    var body: some View {
        let first = connector.readFirst.map { $0 == connector.from ? connector.fromTitle : connector.toTitle }
        let lines = [connector.kind, connector.note.isEmpty ? nil : connector.note,
                     first.map { "Read first: " + $0 }, connector.weight].compactMap { $0 }
        if !lines.isEmpty {
            VStack(spacing: 3) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    Text(line)
                        .font(.system(size: index == 0 ? 15 : 12, weight: index == 0 ? .semibold : .regular))
                        .foregroundStyle(Color.white.opacity(index == 0 ? 1 : 0.8))
                        .lineLimit(3)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 260)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.45)))
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Still lines left alone (8 Nov 2026)

/// The ends each connecting line was last laid between. The room re-lays
/// its lines every frame; one whose ends have not moved is not touched, so
/// RealityKit has nothing to send on for it.
@MainActor
final class LineEnds {
    private var last: [ObjectIdentifier: [Float]] = [:]

    /// Whether the line's ends (and the cards' sizes, for a line trimmed to
    /// their edges) differ from when it was last laid; noted if so.
    func moved(_ line: Entity, _ from: SIMD3<Float>, _ to: SIMD3<Float>,
               sizes a: SIMD2<Float>? = nil, _ b: SIMD2<Float>? = nil) -> Bool {
        let now = [from.x, from.y, from.z, to.x, to.y, to.z,
                   a?.x ?? 0, a?.y ?? 0, b?.x ?? 0, b?.y ?? 0]
        let key = ObjectIdentifier(line)
        if let was = last[key], zip(was, now).allSatisfy({ abs($0 - $1) < 0.0002 }) { return false }
        last[key] = now
        return true
    }

    func reset() { last = [:] }
}

// MARK: - Lines that fade toward their ends (4 Nov 2026)

/// A connecting line: two thin crossed planes a metre long along x (the
/// layers scale it to its length), lit evenly, fading to nothing toward
/// both ends so a line reads as reaching between two cards rather than
/// butting into them. One shared texture carries the fade — white, its
/// alpha a ramp along the line — tinted per line. A line made before the
/// texture is ready stands plain and takes the fade when it comes.
@MainActor
enum FadingLine {
    /// Across, in metres: the citation and selection lines, and the
    /// relation and concept lines (were 3 and 2 mm).
    static let thick: Float = 0.0018
    static let thin: Float = 0.0012

    private static var texture: TextureResource?
    private static var loading: Task<TextureResource?, Never>?

    static func make(tint: UIColor, opacity: Float, thickness: Float) -> ModelEntity {
        var material = UnlitMaterial()
        material.color = .init(tint: tint)
        material.blending = .transparent(opacity: .init(floatLiteral: opacity))
        material.faceCulling = .none
        if let texture { faded(&material, tint: tint, opacity: opacity, texture: texture) }
        let mesh = MeshResource.generatePlane(width: 1, height: thickness)
        let line = ModelEntity()
        let flat = ModelEntity(mesh: mesh, materials: [material])
        let upright = ModelEntity(mesh: mesh, materials: [material])
        upright.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0))
        line.addChild(flat)
        line.addChild(upright)
        if texture == nil {
            Task { @MainActor in
                guard let texture = await fade() else { return }
                var fadedMaterial = material
                faded(&fadedMaterial, tint: tint, opacity: opacity, texture: texture)
                flat.model?.materials = [fadedMaterial]
                upright.model?.materials = [fadedMaterial]
            }
        }
        return line
    }

    /// The fade as both the colour's alpha and the opacity — its colour
    /// channels equal its alpha, so either reading gives the same ramp.
    private static func faded(_ material: inout UnlitMaterial, tint: UIColor, opacity: Float,
                              texture: TextureResource) {
        material.color = .init(tint: tint, texture: .init(texture))
        material.blending = .transparent(opacity: .init(scale: opacity, texture: .init(texture)))
    }

    /// The fade, made once: clear at both ends, whole from a quarter of the
    /// way in, eased between.
    private static func fade() async -> TextureResource? {
        if let texture { return texture }
        if let loading { return await loading.value }
        let task = Task<TextureResource?, Never> { @MainActor in
            let width = 256
            guard let context = CGContext(data: nil, width: width, height: 1, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            for x in 0..<width {
                let along = (Float(x) + 0.5) / Float(width)
                let edge = min(along, 1 - along) / 0.25
                let t = min(max(edge, 0), 1)
                let alpha = CGFloat(t * t * (3 - 2 * t))
                context.setFillColor(CGColor(srgbRed: alpha, green: alpha, blue: alpha, alpha: alpha))
                context.fill(CGRect(x: x, y: 0, width: 1, height: 1))
            }
            guard let image = context.makeImage() else { return nil }
            return try? await TextureResource(image: image, withName: "line-fade", options: .init(semantic: .color))
        }
        loading = task
        let made = await task.value
        loading = nil
        texture = made
        return made
    }
}


/// A concept as a pill (15 Nov 2026), after Author's LiquidConceptPill and
/// Knowledge Space's: the name, medium weight, white on a semi-transparent
/// dark grey capsule with a fine outline — the outline in the concept's
/// kind colour when it has one — and the accent while chosen.
struct ConceptPill: View {
    let name: String
    var colour: Color? = nil
    var selected = false
    var small = false
    /// The face's crisp factor, for pills drawn on a card face.
    var scale: CGFloat = 1
    /// A person's picture, when the concept names someone whose face is
    /// known: a small circle before the name.
    var picture: String? = nil

    var body: some View {
        // Smaller (15 Nov 2026, Frode), and the outline drawn inside the
        // capsule's edge (strokeBorder) — a plain stroke straddles the
        // edge, and the room cut its outer half off at the sides.
        let line = (selected ? 1.2 : colour == nil ? 0.8 : 1) * scale
        let face = picture.flatMap { CardImages.image(path: $0, maxPixel: 160) }
        let words = HStack(spacing: 5 * scale) {
            if let face {
                Image(uiImage: face)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: (small ? 16 : 20) * scale, height: (small ? 16 : 20) * scale)
                    .clipShape(Circle())
            }
            Text(name)
                .font(.system(size: (small ? 11 : 13) * scale, weight: .medium))
                .lineLimit(1)
                .fixedSize()
        }
            .foregroundStyle(.white)
            .padding(.leading, (face == nil ? (small ? 9 : 11) : 4) * scale)
            .padding(.trailing, (small ? 9 : 11) * scale)
            .padding(.vertical, (small ? 4 : 5) * scale)
        Group {
            if selected {
                // Chosen: the words alone, on a 3D glass pill made in
                // RealityKit behind them, its outline inside the glass
                // halfway back (`EPUBMapView.conceptGlass`, 16 Nov 2026).
                words
            } else {
                // At rest: its outline alone, the ground 1 % — the room
                // seen through it.
                words
                    .background {
                        Capsule().fill(Color.white.opacity(0.01))
                        Capsule().strokeBorder((colour ?? .white).opacity(colour == nil ? 0.6 : 0.9),
                                               lineWidth: line)
                    }
            }
        }
        .contentShape(Capsule())
        // A breath round the pill, so nothing of it meets the edge of
        // the surface it is drawn on.
        .padding(2 * scale)
    }
}


extension EnvironmentValues {
    /// Where a pill stands on its card's ring, in the attachment's points
    /// — so a pull from it is measured from the card's centre.
    @Entry var pillStart: CGSize = .zero
}

/// A concept pill round a card that the hand can pull out into the room
/// (15 Nov 2026, as Author's pills): it follows the pinch while held; let
/// go far enough from where it stood, it reports where, in metres from the
/// card's centre, and springs back home either way. A pinch alone is a tap.
struct DraggableConceptPill: View {
    let name: String
    var colour: Color?
    /// A person's picture, when the concept names someone whose face is known.
    var picture: String? = nil
    /// Drawn larger inside a view that is itself halved (an open card's star).
    var scale: CGFloat = 1
    let onTap: () -> Void
    let onDrop: (SIMD3<Float>) -> Void

    @Environment(\.physicalMetrics) private var metrics
    @Environment(\.pillStart) private var start
    @State private var pull = Vector3D.zero

    var body: some View {
        ConceptPill(name: name, colour: colour, selected: pull != .zero, small: true, scale: scale,
                    picture: picture)
            .hoverEffect(.highlight)
            // The pull is in the room's points; inside a halved view it is
            // drawn at the scale the view is drawn at.
            .offset(x: pull.x * scale, y: pull.y * scale)
            .offset(z: pull.z * scale)
            .onTapGesture { onTap() }
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .immersiveSpace)
                    .onChanged { value in pull = value.translation3D }
                    .onEnded { value in
                        let moved = value.translation3D
                        pull = .zero
                        func metres(_ points: Double) -> Float {
                            Float(metrics.convert(CGFloat(points), to: .meters))
                        }
                        // Far enough to mean it: 5 cm, as in Author.
                        let travel = SIMD3<Float>(metres(moved.x), -metres(moved.y), metres(moved.z))
                        guard simd_length(travel) > 0.05 else { return }
                        // SwiftUI's points, y down, into the room's metres, y up.
                        onDrop(SIMD3<Float>(metres(start.width), -metres(start.height), 0) + travel)
                    }
            )
    }
}


/// The two releases a room watches for (16 Nov 2026): a new selection
/// lets a layout's cards move together again, and Show All / Hide All
/// Concepts takes back the concepts pulled out of cards.
struct ArrangementRelease: ViewModifier {
    let selection: Set<String>
    let conceptsShown: Bool
    let onSelection: () -> Void
    let onConcepts: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: selection) { onSelection() }
            .onChange(of: conceptsShown) { onConcepts() }
            // The room's frames take their own gestures (16 Nov 2026).
            .modifier(RoomFrameGestures())
    }
}

/// A reading's selection as the room follows it: the words (their
/// relations worked out), a relation chosen on its sphere, and the
/// defined concepts the words name (29 Nov 2026).
struct ReadingSelectionWatch: ViewModifier {
    let words: [String: VisionModel.SelectedWords]
    let request: VisionModel.SelectionRelationRequest?
    let concepts: [String: [VisionModel.SelectedConcept]]
    /// The readings whose pad Connect is on (29 Nov 2026).
    let connected: Set<String>
    /// The definitions moved aside (29 Nov 2026).
    let aside: [VisionModel.AsideCard]
    let onWords: () -> Void
    let onRequest: () -> Void
    let onConcepts: () -> Void
    let onConnected: () -> Void
    let onAside: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: words) { onWords() }
            .onChange(of: request) { onRequest() }
            .onChange(of: concepts) { onConcepts() }
            .onChange(of: connected) { onConnected() }
            .onChange(of: aside) { onAside() }
    }
}


/// Where an open card's author names stand on its face, by name — so a
/// handle can lie over each (16 Nov 2026).
struct AuthorAnchors: PreferenceKey {
    static let defaultValue: [String: SwiftUI.Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: SwiftUI.Anchor<CGRect>], nextValue: () -> [String: SwiftUI.Anchor<CGRect>]) {
        value.merge(nextValue()) { first, _ in first }
    }
}

/// An author's name on an open card, as a handle: clear over the printed
/// name; pinched, the name goes into the room; pulled, the author's card
/// follows the hand and, let go 5 cm or more away, the name stands there
/// as a concept. `pullScale` turns the room's points into the face's.
struct AuthorNameHandle: View {
    let name: String
    let size: CGSize
    let pullScale: CGFloat
    /// The author's card, drawn at the room's size, carried while pulled.
    let card: AnyView
    let onTap: () -> Void
    let onDrop: (SIMD3<Float>) -> Void

    @Environment(\.physicalMetrics) private var metrics
    @State private var pull = Vector3D.zero

    /// True while any name is being pulled: the card under it must not
    /// move with the same pinch.
    @MainActor static var pulling = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.white.opacity(0.001))
                .frame(width: size.width + 6, height: size.height + 4)
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 3))
                .hoverEffect(.highlight)
            if pull != .zero {
                card
                    .fixedSize()
                    .offset(x: pull.x * pullScale, y: pull.y * pullScale)
                    .offset(z: pull.z * pullScale)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .immersiveSpace)
                .onChanged { value in
                    Self.pulling = true
                    pull = value.translation3D
                }
                .onEnded { value in
                    Self.pulling = false
                    let moved = value.translation3D
                    pull = .zero
                    func metres(_ points: Double) -> Float {
                        Float(metrics.convert(CGFloat(points), to: .meters))
                    }
                    let travel = SIMD3<Float>(metres(moved.x), -metres(moved.y), metres(moved.z))
                    guard simd_length(travel) > 0.05 else { return }
                    onDrop(travel)
                }
        )
        // A pull cut short when the card is rebuilt never ends: let go here.
        .onDisappear { if pull != .zero { Self.pulling = false } }
    }
}
#endif
