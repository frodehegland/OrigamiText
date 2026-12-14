# Information City — the whole library as a city (visionOS)

14 Dec 2026, Frode: "let's try this" — after a read of the Information City
work in the ACM Hypertext community. Start in Reader (Origami Text visionOS),
on the full library; bring what works to Author's Cubes afterwards.

## Why Reader first, not Author's Cubes

- **The literature is about this case.** Dieberger's Information City (1993–98),
  MIT's City of News (1997) and Bernstein, Hooper and Anderson's "Back To The
  Information City" (HT 2025) all put *documents* in buildings. A library of
  books is the original use. A table of rows is a further step; CodeCity
  (software metrics as buildings) shows it works, but Cubes already have
  Terrain and seven other forms.
- **Memory is the payoff.** Bernstein's finding: the city works through
  *familiarity over months* ("the To Do List is the green bow-fronted house in
  the centre of town"). A personal library you return to builds that; a dataset
  opened once does not.
- **Reader has most of the groundwork.**
  - `RoomShape` already has Territory, Weight and Citation Mountains, and these
    are near-prototypes of a city: height from a score, ground layouts.
  - Each book's full `LiquidDoc` (body with headings, concepts, links) is in
    memory from launch.
  - Reader has relations between books (`backlinks`, `DocumentRelation`,
    `CorpusRelations`), tags, pins, To Read, annotations and depth records.
- **Then Cubes.** A generic city builder (items → buildings) can then come to
  Author as a "City" form in the Cube's Shapes tab, rows instead of books.

## The literature, in what it gives us

| Source | What to take |
|---|---|
| Dieberger 1993–98 (TU Vienna; JVLC 9:597–622) | Lynch's city elements: **paths, edges, districts, nodes, landmarks**. Landmarks "must be discernible from all directions… seen from far away; major landmarks higher". Districts are **fuzzy neighbourhoods**, not sharp zones. Buildings should differ by **contents, age (building style) and use (read wear)**, or finding one is like scanning a file list. **Magic features** (portals, search) are needed to scale, but "should be used sparingly" and must look different from the city. Zoom order: major paths and districts first, then buildings, then details. |
| Bernstein, Hooper and Anderson, HT 2025 (Tinderbox city view, SceneKit, 3,500 lines, about 4 months) | **One node = one tall narrow building, one floor per unit** (Tokyo *zakkyo*). A floor's roof slab is **red if it has content, black if empty**, or lit and dark windows. **No signs**: a transient label on hover that **drifts up into the sky** (Zellweger's FLUID), plus small variations (trim, shutters, accent colour) so buildings you return to become familiar. **Links as abstract birds looping through the sky** (unbuilt), keeping links off the ground and showing in-degree and out-degree. **Search by rendering non-matches translucent**; saved searches as "goggles". **The space between buildings means something** ("montage": a plaza between Beowulf, Caedmon and The Ruins comes to mean Old English verse). **Irregular streets and small plazas beat a grid**: they control sight lines and hide distant clutter. Stay at ground level and use height for fast travel; a view **just above the rooftops** (model railway) is useful. Hundreds of buildings ran fine. Doubts: "better suited to **constructive** than exploratory"; **reading someone else's city is hard**. |
| CodeCity (Wettel and Lanza 2007–08; VR studies 2021) | Proven mapping: height = one metric, footprint = another, colour = another, districts = containers. VR was found **about as effective as on screen**, not dramatically better; the gain is memory and orientation. Its five fixed height buckets were criticised: **keep heights proportional** to the values. |
| City of News (Sparacino, MIT 1997) | City as **memory palace**: districts, memorable landmarks, buildings lined along paths, striking images on façades. |

## Design for Reader

A new room Shape, **City** (`RoomShape.city`), beside Territory and Weight in
the Shapes menu. Venue: the library (`VisionModel.libraryVenue`), so the whole
shelf. Saved per venue through `StoredShape` like the other shapes.

### A building is a book

- **Footprint** ∝ √(total words): the area tracks length without making long
  books huge. Words come from `LiquidDoc.body`, as the Weight shape already
  computes them.
- **Floors = sections.** One storey per Level 1 heading (Parts and chapters
  from `body` paragraphs with `heading`). Use `DepthText.sections` where a
  depth record exists.
  - A storey's height is fixed, so a building's height reads as "how many
    chapters"; footprint reads as "how long".
  - Alternative to try: storey height ∝ the section's words, capped.
- **Floors lit by use (read wear).** Reading progress isn't tracked on visionOS,
  so use annotations:
  - A storey whose section holds highlights or notes (`AnnotationStore`,
    paragraph id → section) has **warm lit windows**.
  - Unannotated storeys stay dark.
  - This is Bernstein's red/black slab and Dieberger's read wear, from data
    Reader already has.
- **Roof**: tag colour (`OrigamiTags` / `EPUBMapItem.tagColors`); several tags
  as bands.
- **Age as style**:
  - Optional, phase 2: older publications (`dateISO` / `LiquidDoc.date`) in
    stone tones, newer in glass.
  - Letters and transcripts (`isLetter`, `dialogue`) as a distinct low house
    type.
- **Pins and To Read**: a pinned book gets a lantern on the roof; a To Read
  book has scaffolding (unread, still to be built). This also echoes
  Bernstein's *empty nodes* made ahead of use.

### The city

- **Districts** = the first grouping available, in this order:
  1. Series / bound volume (`BoundVolume`, `SeriesIndex`)
  2. Tag colour
  3. Publication (`venue`)
  4. Themes from `CorpusRelations` (Mac-enriched)
- **District layout:**
  - Each district a block of buildings; districts separated by wider streets
    (**paths**) with a small **plaza** at each district's entrance carrying its
    name (`ShapeLabel`-style sign at the gateway, the only permanent text).
  - Within a district, order by date along a winding street: older at the
    district's centre end, newer at the edge where it grows.
  - Use `relaxLandscape` to keep buildings from overlapping.
  - Irregular, not a grid (Bernstein: sight lines).
- **Landmarks** (taller, visible from anywhere, permanently named):
  - the most linked-to books (`LibraryIndex.backlinks` in-degree);
  - pinned books;
  - at most one landmark per district, plus up to five citywide.
- **Edges**: the library's limits as a low wall or the floor's end. Optional.

### Seeing, finding, moving

- **Look to label (FLUID):**
  - Looking at a building raises its title and author as a small label drifting
    up above its roof, gone when the look leaves.
  - Pattern: `LookBylineComponent` / `HyperbolicNameComponent`.
  - Looking at a storey says the section title.
- **Pinch**:
  - Pinching a building selects it; a second pinch opens it (`openInRoom`).
  - Pinching a storey opens at that section.
- **Links in the sky:**
  - The selected building's relations are drawn as arcs above the rooftops to
    the books they link to, coloured by `DocumentRelation` (cites, responds-to,
    disagrees-with…).
  - Outgoing arcs rise from its roof; incoming arcs land on it.
  - Only for the selection by default (avoids the tangle); "All Links" as an
    option.
  - Bernstein's birds, later, if arcs prove too static.
- **Find by fading:**
  - The room's Find, while the City stands, fades every building that doesn't
    match to translucent glass; matching ones stay solid.
  - Saved finds as "goggles" on the arm: phase 3.
- **Scale:**
  - Two settings, swapped by a chit: **Table** (the whole city as a model
    railway on the floor or a table, about 1.5 m across) and **Street** (walk
    in at ground level).
  - Fist carry and two-hand scale (`FistGrab`, `TwoHandPinch`) as now.
- **Magic, sparingly:**
  - "Go to…" (search a title): the city slides so that book stands before you,
    with a short visible trail so it doesn't feel like teleporting blind.
  - Clearly not a building (glass portal look).
- **Viewpoints:** "Remember This Spot" saves where you stand and which way you
  face, per venue. Bernstein: the city is about "What can I see from here?"
  more than "What is this part of?"

### Data sources (all paths in this repo)

| Need | Where |
|---|---|
| Book list | `VisionModel.epubRecords` (`OrigamiVision.swift:1442`), `EPUBRecord` (`EPUBShelf.swift:26`) |
| Words, sections, links | `LibraryIndex` / `LiquidDoc` built in `rebuildEPUBIndex()` (`OrigamiVision.swift:~5195`); `body` headings |
| Depth sections (optional) | `DepthText.read(docID:model:basis:)` (`Origami Text Vision/ReadingDepth.swift`) |
| Annotations (read wear) | `AnnotationStore.load(for:in: VisionModel.annotationsRoot)`; cache near `OrigamiVision.swift:4809` |
| Tags | `OrigamiTags` (`EPUBShelf.swift:5372`), `model.tags`, `EPUBMapItem.tagColors` |
| Pins / To Read | `model.pinnedIDs`, `model.isToRead` |
| Series / volumes | `BoundVolume`, `SeriesIndex`, `model.boundVolume(for:)` |
| Relations | `LibraryIndex.backlinks` (`DocumentRelation`); `CorpusRelations.Corpus` via `model.roomCorpus(for:)` |
| Shape plumbing | `RoomShape` (`EPUBMapView.swift:9370`), `runShape` (~9578), `syncShapeChoices`, `StoredShape` |
| Closest existing shapes to copy from | `runTerritoryShape` (~10575, score → height), Weight (~10190, word counts), Citation Mountains |

**Not available on visionOS:** reading position and last-opened (Mac only).
Genre (use `documentType` / `dialogue.kind`).

## Build phases

1. **Static city:**
   - `RoomShape.city`.
   - Footprint from words, floors from sections, roofs in tag colour.
   - Districts with street layout and gateway signs.
   - Look-to-label, pinch to select and open.
   - One mesh per district (storeys batched, as the Cube batches its points)
     so a few hundred books stay light.
   - Put the builder in its own file (`InformationCity.swift`, visionOS), not
     inside `EPUBMapView.swift`.
2. **Use and landmarks:** lit storeys from annotations, landmarks (in-degree,
   pins), lanterns and scaffolding, age styles.
3. **Sky and finding:** relation arcs for the selection, Find by fading, Go
   to…, Table/Street scale, viewpoints.
4. **Later:**
   - a "Planner" that proposes district layouts or placements, as Bernstein
     suggests (AI, or from `CorpusRelations` similarity);
   - collaborative reading (a shared city in SharePlay);
   - Bernstein's birds for links.

## Keep in mind

- **Keep heights proportional** (CodeCity's lesson); state the mapping in a
  small key on the arm or in the gateway signs ("height: chapters ·
  footprint: length · lit: annotated").
- **Labels**: label-free is lovely for one reader and hard for anyone else.
  Keep district signs and landmarks named; consider an "All Names" chit.
- **Decoration**: architectural detail helps recognition but is decoration;
  keep variations few and meaningful (roof = tag, light = use, style = age).
- **Library size**: test with the real library. If it holds more than about
  500 books, show districts as blocks from afar and only build storeys for
  districts near the reader.
- Untested on headset until it is.

## Then, for Author's Cubes

Once the builder works, a **City** form in the Cube's Shapes tab:
- one building per row, or per group;
- height = Y column, footprint = Size column, roof = Colour column;
- districts = a word column (continent, sector);
- **floors = years** where a time column is set (a tower per country, a storey
  per year);
- **dark storeys for missing values**, so blank cells show instead of dropping
  rows;
- look-to-label rows, Find by fading.

Shared ideas, separate code: Author's Cube is a port of Reader's, so keep the
builder's core in one file that can be copied across like the other Cube files.

## Sources

- Bernstein, Hooper, Anderson. *Back To The Information City*. HT 2025. https://doi.org/10.1145/3720553.3746664 · https://www.markbernstein.org/papers/City.pdf
- Dieberger & Frank. *A City Metaphor to Support Navigation in Complex Information Spaces*. JVLC 9(6), 1998. https://frank.gerastree.at/PublicationList/resources/docs/docsA/citymetaphor98.pdf
- Dieberger. *Navigation in Textual Virtual Environments using a City Metaphor*. PhD, TU Vienna, 1994. https://smg.media.mit.edu/library/dieberger1994.html
- Anderson. *W(h)ither Spatial Hypertext?* HT 2025. https://doi.org/10.1145/3720553.3746683
- Wettel & Lanza. *Visualizing Software Systems as Cities*. VISSOFT 2007. https://www.cs.kent.edu/~jmaletic/cs69995-PC/papers/Wettle07.pdf
- Moreno-Lumbreras et al. *CodeCity: On-Screen or in Virtual Reality?* 2021. https://www.inf.usi.ch/faculty/lanza/Downloads/More2021a.pdf
- Sparacino et al. *City of News*. MIT Media Lab, 1997. https://ic.media.mit.edu/Publications/Conferences/CityOfNewsArs/HTML/
