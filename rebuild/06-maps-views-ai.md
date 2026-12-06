# Chapter 6 — Maps, Library Views and AI

This chapter is part of the Origami Text rebuild guide. It covers four parts of the app:

- the spatial **Maps**;
- the **AI** layer;
- the pluggable **Library Views** ("view modules");
- the **visionOS-only** spatial code that sits in the macOS source folder.

Source paths are relative to the repository root. Unless a path says otherwise, files are in `Origami Text macOS/`.

Related documents, which you should read alongside this chapter:

- [VIEW-MODULES.md](../VIEW-MODULES.md) — how a view module is declared and registered, and the rule that a new view must state the cognitive work it does.
- [ORIGAMI-TEXT-OVERVIEW.md](../ORIGAMI-TEXT-OVERVIEW.md) — the product as a whole: the library, the AI views, extensibility.
- [ORIGAMI-3D-MODELS-PLAN.md](../ORIGAMI-3D-MODELS-PLAN.md) — the reasoning behind 3D figures. It is superseded as a specification by `ORIGAMI-EPUB-PROFILE-1.0.md` §6.9. It matters here because the visionOS reader pulls 3D models off the page.
- [PHILOSOPHY-REVIEW-2026-07-14.md](../PHILOSOPHY-REVIEW-2026-07-14.md) — the principle that information which is recorded but hidden is a failure. It explains why AI output is always grounded in visible addresses and why AI-written documents carry `aiOnBehalf`.

(Links assume this chapter sits one folder below the repository root, for example in `rebuild/`. Adjust the `../` prefix if it is placed elsewhere.)

---

## 1. Purpose

Origami Text is a reader for a community's documents: EPUBs carrying Visual-Meta, and `.origamitext`/`LiquidDoc` letters. On top of the reader it offers many **ways of seeing the whole library at once**. This chapter specifies them well enough that a rebuild on any platform reproduces the same behaviour and reads and writes the same files.

1. **Maps**
   - The *venue Map*: a flat plane of paper cards for one journal or proceedings volume. It offers several computed arrangements, saved views, and topic "magnets".
   - The *Author's Map*: the writer's own node layout, embedded in a book.
   - Several relationship diagrams: rings, ego webs, a rotating weave, and a 3D sphere.
2. **AI** — a single routing object, `OrigamiLLM`, chooses between Apple's on-device model and any OpenAI-compatible server such as Ollama or LM Studio. Every AI feature produces something that can be checked against the library: addresses, quotations or sentence numbers. Anything unverifiable is dropped before display.
3. **Library Views** — 26 registered modules, each a self-contained screen over the same index, chosen in the sidebar. Only a few are shown on a fresh install.
4. **visionOS** — the same Map as a walk-in RealityKit "hallway", an arm-mounted chip menu, and a generic node engine.

Design rules that cut across all four (from the source comments and the project memory):

- **Never hide an option conditionally.** If something is unavailable, say why; do not remove the control.
- **Summaries are linked documents, not caches.** An AI summary that should last is written as a real document that links to its source, with `aiOnBehalf: true`. Examples: transcript summaries, the Stranger's record, a published glossary, a laid trail.
- **AI claims are grounded.** Model output is accepted only when it refers to things that exist: document addresses in the index, quotations found word-for-word, sentence numbers that exist. Everything else is discarded silently, or counted as "dropped".
- **AI goes through `OrigamiLLM`, and refusals are surfaced, not swallowed.** This is the intended rule. Section 3.6 lists where the current code departs from it.

---

## 2. Maps

### 2.1 Which file is which (important)

| Map | Platform | File and type | Notes |
|---|---|---|---|
| Venue Map (flat plane of paper cards) | macOS, iOS/iPadOS | `EPUBShelf.swift` → `ProceedingsMapView` (around lines 939–2083) | The Mac's "Map" for a venue. Hosted by `DocumentListView.venueMap` and `pinnedMap`. Also reused by `ReferencesScreen.swift` for the References map. |
| Hallway Map (walk-in 3D room) | visionOS only | `EPUBMapView.swift` → `EPUBMapView`, `EPUBMapItem` | The whole file is inside `#if os(visionOS)`. Built on `NodeImmersiveView`. See section 5. |
| Shared map data and algorithms | all | `EPUBShelf.swift` → `EPUBMapSharedLayout`, `EPUBMapViews`, `MapTopics`, `SpatialNotes`, `EPUBStanding` | One algorithm and one set of files, so both rooms show the same layout and topics. |
| Author's Map (writer's own layout) | macOS | `ReaderMapView.swift` → `ReaderMapView`, `ReaderMapStore`, `ReaderMapShortcut`; `ReaderMapLogic.swift` (links, layouts); `AuthoredMapView.swift` → `AuthoredMapExtras` | Behaves as Author's Map; the reader's arrangements are kept apart from the book. |
| Places map (geography) | all | `PlacesView.swift` (module id `places`, name "Map") | A MapKit map of `doc.location`. |
| Connections (ego web) | all | `DocumentWebView.swift` (module `connections`) | Two rings around the current document. |
| Author's Circle | all | `AuthorsCircleView.swift` | A ring of authors with citation lines. |
| Knowledge Space / Concept Space | visionOS only | `KnowledgeSpaceView.swift` | The whole file is inside `#if os(visionOS)`. |
| K. Nav | all | `KNavView.swift` | An embedding-based paragraph map. Uses AI for keyword stances. |

> **Discrepancy:** the brief for this chapter (and the project memory, "Map views state") describes `EPUBMapView` as holding the Default/Topics/Authors/People views. In the source, those views are in `ProceedingsMapView` in `EPUBShelf.swift`. `EPUBMapView.swift` is the visionOS hallway.

**There is no force-directed physics in any Map.** Every Map layout is a closed-form placement: a grid, ring, golden-angle spiral, centroid or ladder. The only iterative spring layout in the app is in the Glossary Space view (section 4).

### 2.2 The venue Map data model

**Item** (`ProceedingsMapView.Item`, `EPUBShelf.swift`):

| Field | Type | Source |
|---|---|---|
| `id` | String | The EPUB record id. |
| `key` | String | `EPUBRecord.folder`. This is the **shared layout key**: positions are stored by folder name, never by record id. The project memory "EPUB standing sync" says the same. |
| `title`, `author` | String | From the record. `author` is a comma-separated byline. |
| `isPinned` | Bool | `!isSetAside && model.isTopOfPile(record)`. |
| `isSetAside` | Bool | Standing. |
| `topics` | [String] | `extraction.concepts + extraction.keywords + publicationAnalyses[venue].paperTopics[record.id]`. |
| `people` | [String] | `extraction.people`. |
| `entities` | [String] | `extraction.technologies + extraction.places`. |
| `seriesName`, `seriesCount` | String?, Int | From `AppModel.seriesStanding(forAuthors:)`: the byline is split on ",", and the author with the highest count in the series wins. |

The items are built in `DocumentListView.swift` (`venueMap`, around lines 921–995).

- The venue Map shows only standing records: `pinnedFirst(epubRecords(inPublication:))` with set-aside books excluded from the plane. Set-aside items still arrive in `items`, but they are placed on a "floor" row.
- The Pinned map is the same view with `venue: "Pinned"`.
- On `.task(id:)` the host calls `AppModel.extractEntities(inPublication:)` if any record lacks an extraction. So opening a Map triggers AI extraction in the background (section 3).

**Where the AI labels come from** (details in section 3.5):

- `DocumentExtraction` (`EntityExtraction.swift`) has the fields `concepts`, `keywords`, `people`, `places`, `technologies`, `scientificTerms`, `model`, `date` and `chunkCount`. It is stored in `_document-extractions.json` in the community folder, keyed by record id.
- `PublicationAnalysis.paperTopics[recordID]` holds 3–5 short topics per paper. `topicCategories` maps each topic to an umbrella category. Both are stored in `_publication-analyses.json` in the community folder.

### 2.3 Canvas and coordinates

- The canvas is a fixed **2600 × 1800 pt** plane (`canvasSize`) inside a two-axis scroll view, centred on open (`.defaultScrollAnchor(.center)`). There is no zoom. On iOS, panning takes two fingers (`TwoFingerScrollConfigurator`).
- The plane shares coordinates with the visionOS hallway, which is measured in metres. **`pointsPerMeter = 620`**, and the canvas centre corresponds to hallway point (x 0, y 1.2 m):
  - metres → points: `x_pt = cx + x_m·620`, `y_pt = cy + (1.2 − y_m)·620` (`canvasPoint`)
  - points → metres: `x_m = (x_pt − cx)/620`, `y_m = 1.2 − (y_pt − cy)/620` (`sharedPoint`)
- The stored layout is therefore in metres, with y pointing up. A rebuild on any platform must keep this conversion so that layouts round-trip with the headset.

### 2.4 Views (arrangements)

`ProceedingsMapView.MapViewChoice` has these cases: `standard` ("Default"), `topics` ("Topics"), `authors` ("Authors"), `people` ("People"), `rank` ("Author Rank") and `saved(name)`.

**Persistence rule.** Only **Default** reads and writes the shared layout file. Every other view writes to an in-memory `overlayPositions` map. You can drag cards in those views, but the drags are never saved. Saved views are written only through "Save Current View…".

#### 2.4.1 Default (`seeds(for:)` plus stored positions)

A card with a stored position in the shared layout file is placed there. Every other card is seeded:

- Standing cards (in the given order):
  - `columns = max(1, Int(sqrt(n·7)/2))`
  - `x_m = (col − (columns−1)/2) · 0.28`
  - `y_m = 1.55 − row · 0.18`
- Set-aside cards go in a quiet block beneath:
  - `asideTop = 1.55 − gridRows·0.18 − 0.10`
  - `asideColumns = max(1, min(count, 5))`
  - x step 0.24 m, y step −0.08 m.

These numbers must match the hallway's article grid. The code comment says: "Keep the numbers in step with EPUBMapView's article grid."

#### 2.4.2 Topics / Authors / People (`applyComputed(_ facet:)`)

The three views run the same algorithm on different label sets ("facets"):

| View | Facet (labels per item) |
|---|---|
| Topics | `item.topics` |
| Authors | `item.author` split on ",", each trimmed |
| People | `item.people + item.entities` |

The algorithm:

1. Take the standing (not set-aside) items. For each item, collect its labels: trim each one, keep it only if it is longer than 1 character, lowercase it to form the key, and drop duplicates within the item. The first spelling seen becomes the display form.
2. Count how many items carry each key. A **magnet** is a key carried by **at least 2** items. Sort by count descending, then key ascending, and keep the first **14**.
3. Place the magnets on an ellipse round the canvas centre:
   - `angle_i = i/count · 2π − π/2`
   - `radius = 430` if there are 8 or fewer magnets, otherwise `580`
   - `x = cx + cos·radius`, `y = cy + sin·radius·0.62`
4. Place each item according to how many magnets it belongs to:
   - **Exactly one magnet:** a golden-angle spiral round it. For member `k`, `angle = k·2.399963`, `r = 62 + k·30`, `x = ax + cos·r`, `y = ay + sin·r·0.8 + 34`.
   - **Several magnets:** the centroid of those magnets, plus `stableJitter(id)`, plus 34 in y. `stableJitter` is a djb2 hash (start 5381, `hash = hash·33 + byte`), with `jx = hash % 97 − 48` and `jy = (hash/97) % 61 − 30`.
   - **No magnet:** a foot row. `columns = max(1, min(n, 8))`, `x = cx + col·190 − (columns−1)·95`, `y = H − 240 + row·92`.
   - **Set aside:** `asideFloorPoint(i)`: `x = 150 + (i%16)·150`, `y = H − 60 − (i/16)·70`.
5. Run `planeFit` (2.4.5) and apply the result to all positions.
6. Draw each magnet's caption at its (fitted) point, under the cards: 15 pt semibold, secondary colour at 0.55 opacity.

The computed view is recomputed whenever the label fingerprint (`tagsFingerprint`) changes. That happens, for example, when extractions arrive.

#### 2.4.3 Author Rank (`applyRankLadder`)

- Group papers by `seriesName` (only where `seriesCount > 0`). Sort the groups by count descending, then name.
- The first **12** groups each get their own rung. The remaining series papers are pooled as "More of the series". Papers with no series author go to "New to the series".
- Each rung label reads `"<count> × <name>"` and is captioned at `labelX = 340`.
- Cards start at `firstCard = 680`, with `perRow = 9`, x step 185 and y step 96. The first rung is at y = 180. After each rung, `y += subRows·96 + 28`. Cards within a rung are sorted by title.

#### 2.4.4 Saved views (`applySaved`)

- For each item, use the local saved view's `stored[item.key]` if present, otherwise the shared saved view's. Convert it with `canvasPoint`. Items not in the saved view fall back to the Default seeds. Then run `planeFit`.
- The View menu lists: the built-in views, then the saved names, then "Save Current View…" (which asks for a name in an alert), then a "Share View" submenu. Sharing copies a local view into the community file.

#### 2.4.5 `planeFit`

This keeps a computed arrangement inside the plane.

- `margin = 120`.
- Compute the bounding box of all points. Scale about the plane centre by `scale = min(1, planeW/spanX, planeH/spanY)`, where `planeW/H` is the canvas less the margins. Then slide by the smallest amount that brings the box back inside.
- Return nil (no change) if the box already fits.

### 2.5 Topic magnets bar

The magnet bar is a second, user-editable magnet system. It is separate from the computed views and can be shown over any view.

- It is toggled by the foot bar's "Topics" button and stored in `@AppStorage("mapMagnetBar")` (default `false`). It is a 30 pt bar of **12 editable slots** (`magnetNames`).
- **Naming** (`MapTopics.names(standing:kept:slots: 12)`, `EPUBShelf.swift`):
  1. **Kept names.** Names the user typed are stored in UserDefaults under `"mapMagnets:<venue>"` as `[String]`. They fill their own slots first. Every paper that a kept name "pulls" counts as already covered.
  2. **Candidates** (`MapTopics.candidates`):
     - every AI topic label longer than 1 character (keyed in lowercase); plus
     - every title word that is either longer than 3 characters or in `shortWords`, and is not in `stopWords`.
     - Each candidate carries the set of papers it covers.
  3. **Filter.** Remove any candidate that is a substring or superstring of a name already taken.
  4. **Greedy cover.** For each empty slot, pick the candidate that covers the most papers not yet covered. Break ties by total coverage, then alphabetically. Add the chosen candidate's papers to the covered set, then remove all candidates that are substrings or superstrings of it. Stop when no candidates remain.
  5. Return the non-empty names. There is no minimum frequency: a candidate covering one paper can be chosen.
- `stopWords`: the, and, for, with, from, into, through, towards, toward, using, under, over, between, across, about, study, case, paper, papers, approach, based, beyond, when, what, where, how, why, does, their, your.
- `shortWords` (allowed initialisms): ai, xr, vr, ar, llm, llms, web, html. These display in upper case, except "web". Other title words display capitalised.
- **`words(text)`:** lowercase the text, split on anything that is not a letter or digit, and drop empty strings.
- **`speaks(pole, textWords)`:** true when *every* word of the pole appears in the text, either exactly or as a prefix of a longer text word when the pole word has at least 4 characters. So "hyper" pulls "hypertextual", but "AI" never pulls "maintain".
- **`pull(pole, topics, title)`:** 1 for each topic label the pole speaks for, plus 1 if the pole speaks for the title.
- **Focus.** Clicking a magnet chip focuses it. Threads are drawn from the chip to every standing paper with pull > 0. With `share = pull/strongest`, thread opacity is `0.3 + 0.3·share` and line width is `0.5 + 1.5·share`. Papers it does not pull fade to 0.25. A lifted card draws threads up to every magnet that pulls it.
- **Rename.** Edit a slot and press Return (`magnetsEdited`). The names are saved to `"mapMagnets:<venue>"`. If every slot is cleared, the key is removed and the slots are named automatically again.
- **Arrange** (context menu on a chip → `arrangeColumn(under:)`). The papers the magnet pulls form a column under the chip, strongest pull first, ties broken by title:
  - `x = clamp(anchor.x, 90, W−90)`
  - `top = clamp(anchor.y + 90, 40, H−40)`
  - `step = n>1 ? min(96, (H − 80 − top)/(n−1)) : 96`
  - This is saved only when the Default view is showing.
- Magnets cannot be dragged on the Mac. In the hallway they are draggable cards.

### 2.6 Interactions (venue Map, macOS/iOS)

| Gesture | Effect |
|---|---|
| Single click on a card | Lift or unlift it (`liftedID`). A lifted card widens to 168/260 pt (210/330 when there is room). It shows the full title, author and abstract (up to 12 lines), gets a shadow (radius 5, offset 3,4) and shifts −2,−2. Animation `easeOut(0.15 s)`. |
| Double click | Open the book. This switches `venueViewMode = .documents` and calls `openEPUB`. One recognizer counts clicks using the system double-click interval (0.35 s on iOS). A click within 0.5 s of a drag is ignored. |
| Drag a card | `DragGesture(minimumDistance: 2)`, clamped to x ∈ [90, W−90] and y ∈ [40, H−40]. While dragging, only the dragged card redraws (`livePosition`). On release in Default, only that card is saved (`persist(item)`). |
| ⌘A | Select all cards (an NSEvent monitor; ignored while a text field has focus). Dragging any selected card moves the whole group, saved in one write. |
| Click empty plane | Clear the selection, the lift and the magnet focus. |
| Context menu (macOS) | Pin/Unpin (Top of Pile) and Set Aside/Put Back. On iOS these are buttons on the lifted card. |
| Set Aside | `setAsideDroppingToFloor`: the card first animates to its floor point, then the standing is toggled. |
| Find (foot bar) | Matches title or author. Matching cards get a 2 pt accent border and all others dim to 0.25. If nothing matches, nothing dims and the Mac beeps on each keystroke. |
| Left-edge hover | A 16 pt strip reveals a 300 pt article list (`easeOut 0.2`). It hides 400 ms after the pointer leaves (`DocumentListView`). |
| Back chevron | Return to the article list. |

Card styling:

- Standing card width is 159 (macOS) or 195 (iOS). Title/author fonts are 10/8 pt (macOS) or 14/10 pt (iOS). Corner radius 10.
- Pinned cards have a 0.7 accent border and a pin badge. Set-aside cards are at 0.45 opacity.

Spatial notes (`SpatialNotes`, `SpatialNoteCard`, 150 × 184) are notes placed in the headset. They appear on the flat plane too, can be dragged (the position syncs back), and open for editing on double click.

**Sync beat.** Every **4 s** the Map adopts the standing again (`tick` → adopt standing) and reloads the layout off the main thread. This keeps the Mac, iPad and headset in step through the community folder.

"Re-Generate AI Analysis" is not part of the Map. It is a button in the venue list (`DocumentListView.swift`, around line 775) that reruns tasks 8–10 (section 3.5).

### 2.7 Persistence (all Map files)

| What | Where | Format |
|---|---|---|
| Shared X/Y layout (Default; both platforms) | `origami-map-layout.json` in the community folder, **and** a mirror in Application Support | `{"positions": {folderKey: {"x": m, "y": m, "t": date?}}, "modified": date}`, pretty-printed with sorted keys, written atomically. |
| Saved views (local) | Application Support `origami-map-views.json` | `{"venues": {venue: {viewName: {folderKey: {x, y, t?}}}}}` |
| Saved views (shared) | `_map-views.json` in the community folder | Same structure. Merged per view when shared. |
| Magnet names | UserDefaults `"mapMagnets:<venue>"` | `[String]` |
| Magnet bar shown | `@AppStorage("mapMagnetBar")` | Bool |
| Pile standing | UserDefaults `"epubTopOfPile"` and `"epubSetAside"`; `origami-standing.json` in the community folder (`EPUBStanding`: `pinned`, `setAside`, `concepts?`, `modified`) | See the EPUB chapter. |
| Spatial notes | `origami-spatial-notes.json` | Per note: `id`, `venue`, `text`, `x`, `y`, `z`, `created`, `modified`, `deleted`. Dates are ISO with milliseconds. Deleted notes stay as tombstones. |
| visionOS 3D positions | Application Support `EPUBMapLayout.json` | `{"nodes": [{id, x, y, z}]}`. X/Y are also pushed to the shared file. |
| visionOS saved slots | UserDefaults `"mapSavedViews:<venue>"` | `{"1".."5": {itemID: [x,y,z] minus spaceShift}}`. Five slots, plus five read-only shared slots. |

**Merge algorithm** (`EPUBMapSharedLayout`), which must be reproduced exactly:

- **Load:** read the mirror and the community file, then merge them **entry by entry**. For each key, the entry with the newer `t` wins. A missing `t` counts as the oldest possible date. A key present on only one side is kept. `modified` is the later of the two.
- **Save:** load and merge, stamp only the updated keys with `t = now`, set `modified = now`, and write the result to both the mirror and the community folder. All other entries, including other venues', are kept.
- **Refresh:** on each shelf scan, merge the community file into the mirror (`refreshMirror`).
- **Cloud lag:** if the community file is a cloud placeholder that is not yet current, the code asks for a download and waits up to 6 × 0.15 s. When offline, it uses whatever is on disk.

The positions are therefore a last-writer-wins map keyed by card, safe under concurrent writes from several devices. Use the same rule on any sync medium.

### 2.8 Author's Map in the reader (`ReaderMapView.swift`, `ReaderMapLogic.swift`)

The **writer's own map** of a book, made in the Author app, behaving as Author's Map does (`CanvasViewController` / `CanvasView` in `~/Documents/author_mac_forxcode`). macOS only. It is a central mode: the **Map** word stands among the foot bar's mode words right after References, with a `|` between (`ReadingFootBar.onMap` / `mapWord`, shown only when `LiquidDoc.hasAuthoredMap`). It is opened by that word, by ⌘M (`ReaderMapShortcut`, which takes ⌘M from Minimize in a window whose book has a Map), or by Show Author's Map in the page's context menu. It replaces the whole reading, foot bar included (an `.overlay` on `EPUBReaderScreen` and on `OrigamiReadingView`); ⌘M or the Map word in its own bar returns. While it is up, `AppModel.isReaderMapShown` makes the reading's key, scroll and pinch monitors stand down.

**Inputs:** `doc.layouts` (positions), `doc.concepts` (names, definitions), `doc.body`, `doc.references`, `AuthoredMapExtras{labels, yUpViews}`.

**Where the data comes from:**

1. **EPUB.** The `map` object in `origami.json` (properties `origami:interaction`). For pre-1.0 books it falls back to `visual-meta.json`. Import is in `OrigamiEPUBImport.swift`.
   - `map.views[] = {id, name, nodes:[{ref,x,y,z}]}`. A view with no name is called `"View n"`.
   - `map.connections[] = {from,to}`.
   - `map.nodes[] = {id,label}` gives the labels (`AppModel.authoredMapExtras(for:)`).
   - A view whose `space.convention` contains `"y-up"` has its y values negated.
2. **Author `.liquid` package** (`AuthorImporter.swift`), file `Contents/DynamicView.json`:
   - `layout.nodePositions` becomes the layout "Current Layout".
   - each `customLayouts[]` entry becomes a further layout;
   - `connections[{startNodeIdentifier, endingNodeIdentifier}]` become connections, with duplicates removed;
   - concepts come from `glossary.json` and references from `Citations.plist`.

**Canvas.** Positions are node centres from the canvas centre, y down (Author's canvas). A y-up view is flipped once; pre-1.0 maps in 0–1 fractions are spread ×900. Opens at scale 1, centred on the arrangement. Scroll pans; pinch zooms about the pointer (0.25–3); **Z** fits everything shown (40 pt padding, never below 0.25, never in) and **Z** again returns (`ReaderMapLayouts.fitScale`).

**Nodes.** Bare text at rest in the reading's body face at 17 pt (Author's default node size), 5/3 pt insets, corner radius 4. Selected: grey fill (#747474 light, #191919 with white border dark), white text. Linked: light fill with a border, text #595959. Headings bold, references italic.

**Lines.** None until something is selected (`ReaderMapLinks.links(forSelection:among:)`, ported from `glossaryNodeLinksFrom/To`): **solid** where the selected concept's definition mentions another as a whole word, case-insensitive, sentence by sentence; **light** where another's definition contains the selected name (Author's plain-substring rule); a light line is dropped where the pair already has a solid one. Straight, centre to centre, 0.5 pt, no arrows. Within 12 pt of a solid line the first mentioning sentence shows at its midpoint. A linked concept off screen shows as a 120×24 pill 10 pt inside the edge where its line leaves; a click scrolls it into view. Stored `map.connections` are drawn as Author never draws them — not at all (the old sheet's derived-lines rule is gone with it).

**Interaction.** Press selects (Shift adds, ⌘ toggles); drag moves the selection; drag on empty space draws a marquee; click on empty space clears; ⌘A all. Double-click reads the definition (with "Mentions …"). **Show in Text** appears only when the body uses the name (`appearsInText`); it closes the Map and runs `AppModel.showFindFold(term:)` — the reading folded to its headings with every use highlighted, as Find does. For a heading or passage member it opens the reading at that paragraph instead. Space = Focus (selection and linked only), Tab = select connected, G = Gather, ⌘F = find over name and definition (selects matches; Esc clears), Esc otherwise toggles full screen. Context menu: Read Definition, Show in Text, Focus, Select Connected, Layout (for a multiple selection), Hide.

**Bar.** The reading's own `ReadingFootBar` in Map mode, laid out as Author's Map bar: `leadingContent` = **Ask AI | Views** (and "Find: term" while a find stands), the mode words in the middle with **Map** bold (`mapActive`; every other word shows inactive, and any of them leaves the Map — References opens rather than toggles), `trailingContent` = **Select | Show | Layout** in place of Contents and Aa. The host builds the bar and hands it to `ReaderMapView.footBar`. Menus: Select (All, Find…, Connected, None) · Show (All, Focus, Only Concepts in the Text, Hide Selection, Reveal Hidden) · Layout (Author's Layout; Magnetic Center, Islands, Spine, Orbits — `ReaderMapLayouts.analysis`; Gather, Align, Distribute, Sort) · Views (the book's views; the reader's saved views; Save View…, Delete View) · Ask AI (every concept as "definition : phrase" plus the question, through `OrigamiLLM.respond`). Timeline and Neighborhoods are ported but not offered: an EPUB map carries no dates or categories.

**What the reader keeps.** Moves and arrangements, per book (`bookKey`: the record folder in Scroll, `doc.id` in the native reader) and per view, in UserDefaults (`ReaderMapStore`, keys `readerMap.positions.<book>.<view>` and `readerMap.views.<book>`), undoable. The book's map is never written (§10.3, §15). Authoring is left out: no new concepts, no edited definitions, no deletions, no drawn connections.

**What Author writes** (Profile 1.0 §10.3): one view, `MAP-1`, whose `ref`s are bare concept UUIDs (the same as `visual-meta.json` `concepts[].id`), x/y in canvas points with an arbitrary origin, `right-handed-y-up`. `z` is depth in metres with 0 meaning unset; the 2D sheet ignores it. Concepts listed in `map.nodes` but placed in no view are left out. Older exports with no map show "No Map in This Document" and need re-exporting from Author; very old ones kept the map in `visual-meta.json` with heading refs and 0–1 coordinates, which the fallback and the fit-to-view still draw.

**Layout (`fit`).** Scale the coordinates uniformly to fit the sheet with `margin 110`: `scale = min(w/spanX, h/spanY)` (1 if the span is zero), then centre the result. Connections are lines at secondary 0.6 opacity, width 1.2.

**Cards:**

- maximum width 180, corner radius 8;
- concepts are tinted with accent at 0.14; headings are bold; references are italic;
- the selected card has a 2 pt accent border.

**Behaviour:**

- If there is more than one layout, a picker chooses between them.
- Tapping a passage card closes the sheet and opens the reader at that paragraph (`onOpen(paragraphID)`).
- If the layout is empty, the sheet shows "No Map in This Document".
- The minimum size is 720 × 520.
### 2.9 Other relationship maps

**Connections (`DocumentWebView.swift`; built by `WebBuilder.web` in `DocumentWeb.swift`).** An ego web centred on the current document.

- Ring one holds up to 12 neighbours (outgoing links plus backlinks). Ring two holds up to 16.
- Radii are `r1 = 0.30·min(w,h)` and `r2 = 0.46·min(w,h)`. Ring-one slots are at `−π/2 + i·2π/slots`. Ring two fans round its parent's angle in steps of 0.34 rad.
- Edges:
  - coloured by relation (`RelStyle.color(rel)`), at 0.55 opacity and width 1.8;
  - shortened by 54 pt at each end, and drawn only if longer than 116 pt;
  - arrowhead 7 pt at ±0.5 rad;
  - unresolved targets are dashed `[4,3]` "ghosts".
- Clicking a card re-centres on it; double-clicking opens it.
- An "Open" toggle shows the centre plus up to 4 neighbours as 340 pt columns, joined by Bézier "beams" (`bend = max(24, dx·0.4)`).

**Author's Circle (`AuthorsCircleView.swift`).**

- Authors (`creditedAuthor`, sorted by document count) sit on a still ring: `radius = min(w,h)/2 − 70`, `angle = −π/2 + 2π·i/n`.
- Directed edges run from author A to author B when A's documents link to B's. Each edge is drawn as a segment pulled back 30 pt at each end and offset ±3 pt sideways, so the two directions sit side by side. Width is `1 + min(docs,7)`, plus 1.5 while hovered.
- Hovering within 7 pt of a segment shows a card listing up to 10 documents, then "and N more".
- Clicking an author selects them and highlights their lines; ⌘A selects all.
- AttentionsView (section 4) uses the same geometry.

**Places (`PlacesView.swift`).**

- Uses `doc.location` strings, geocoded through `PlaceDirectory` (Apple's `CLGeocoder`). The cache is in `PlaceDirectory.json`, with a community `Localities.json`.
- Pins are 26 pt circles showing a note count; they are orange while the place is unconfirmed.
- A "Confirm Places" card offers Confirm and Not This for each place.

**K. Nav (`KNavView.swift`).** An embedding map of paragraphs.

- **Corpus:** `filteredEntries` that have a body, excluding bot, trail and glossary documents, Visual-Meta paragraphs and headings. Only paragraphs of at least 60 characters, at most 30 per document and 400 in total. At least 3 are required.
- **Embedding:** `NLEmbedding.sentenceEmbedding(.english)`, falling back to averaged word vectors. A portable rebuild can use any sentence-embedding model.
- **Clusters:** connected components (union-find) over pairs with cosine ≥ `threshold`. The default threshold is 0.6, adjustable with a slider from 0.35 to 0.85. Only components of 2 or more count. At most 1200 cluster edges are drawn.
- **Sketch** (optional): a random sign projection down to `max(dim/4, 8)` dimensions, using SplitMix64 with a seed (default 42, adjustable 1–999).
- **Bridges** (`findBridges`):
  - Consider pairs from different documents and different clusters whose similarity is below the threshold.
  - The mediator is the unit that maximises `min(sim[a][m], sim[b][m])`; that minimum is the "mediated" similarity.
  - `score = mediated − direct`. A pair is kept if `score > 0.12` and `mediated > 0.35`. It is "strong" if `score > 0.25` and `mediated > 0.5`.
  - Keep the best bridge per document pair, and the top 12 overall.
- **Probe:**
  - Embed the typed keyword. Keep paragraphs with similarity of at least 0.3, top 12, with `strength = clamp((sim−0.3)/0.4, 0, 1)`.
  - If the model is available, ask it for stances (task 25 in section 3.5) and colour each thread: positive = green, negative = red, questions = blue, neutral = orange.
- **Presentation:** a List, or a Weave (`WeaveCanvas`; see The Weave in section 4). Knot weight is +4 per bridge end, +2 per mediator and +1 per cluster edge.

**Knowledge Space and Concept Space** are visionOS only (`KnowledgeSpaceView.swift`). They are generic draggable card planes (`SpatialCardPlane`).

- Seeding: a grid (`ceil(sqrt n)` columns, 220 × 120 spacing) or a circle (`radius = min/2 − 130`).
- Layouts are saved as Visual-Meta-shaped `map` JSON in Application Support `<name>.json`: `{map:{views:[{id:"view-<name>", name, space:{units:"points"}, nodes:[{ref,x,y,z}]}]}}`.
- Layout names are `"KnowledgeSpaceLayout"` and `"ConceptSpace-<room>"`.

---

## 3. AI

### 3.1 The routing object: `OrigamiLLM` (`OrigamiLLM.swift`)

`OrigamiLLM` is a main-actor, observable singleton, `OrigamiLLM.shared`.

**Choosing a model.** There is no provider enum. The choice is a single string, `selectedID`:

- `"apple"` (the default) means Apple's on-device model (FoundationModels `SystemLanguageModel.default`).
- `"endpoint|<base>|<model>"` means a model on an OpenAI-compatible server. The string is built by `endpointID(base:model:)`.
- `selectedEndpointModel()` splits the string on `|` (at most 3 parts) and looks the base up in `endpoints`. If it is not found, the result is nil, which means Apple.

**Configuration:**

| Setting | Storage | Default |
|---|---|---|
| Selected model | UserDefaults `"selectedModelID"` | `"apple"` |
| Servers | UserDefaults `"llmEndpoints"`: JSON `[OrigamiEndpoint{base, models:[String], modelSizes:[String:Int64], hasKey}]` | `[]` |
| API keys | Keychain service `"info.futuretextlab.origamitext.llm"`, account = base URL | none |

Keys are read only when a request is sent, never at launch. This follows the project rule "No startup network prompts".

**Server protocol** (`ChatCompletionsClient`). No host names are hard-coded.

- `normalizedBase`: strip trailing "/" and a trailing "/v1".
- List models: `GET {base}/v1/models` → `data[].id`, sorted. Timeout 2 s.
- Model sizes (Ollama only): `GET {base}/api/tags` → `models[].{name,size}`. Errors are ignored silently.
- Chat: `POST {base}/v1/chat/completions` with the body `{"model": m, "messages": [{"role":"system","content":instructions}?, {"role":"user","content":prompt}], "stream": true}`.
  - `ChatCompletionsClient.respond` takes two optional extras. `temperature` is added to the body only when given. `jsonSchema` (a name and a schema) adds `"response_format": {"type": "json_schema", "json_schema": {"name": …, "schema": …}}`. No max-tokens is sent. Timeout 300 s.
  - Status 401/403 → `.authRequired`. Status 404 → `.modelNotFound(model)`. Status 400 or 422 while a schema was sent → the request is sent once more without `response_format` (the schema is still in the instructions). Any other non-200 → `.generationFailed`.
  - If a key exists, it is sent as `Authorization: Bearer <key>`.
  - The reply is read as Server-Sent Events: each `data:` line until `[DONE]`, concatenating `choices[0].delta.content`. Each partial result goes to `onPartial(textSoFar)`.
- **Local detection** (`detectLocalServers`, run only when the settings pane opens): probe `http://localhost:11434` (Ollama) and `http://localhost:1234` (LM Studio) with a 0.8 s timeout.
- `isLocal` counts localhost, 127.0.0.1, ::1 and `*.local`. Adding any other server asks for confirmation ("Add Anyway").
- **Pasting a server address** (`classify(_:)` → `PasteOutcome`):
  - `.endpoint(base, models)` — the server answered;
  - `.needsKey(base)` — it replied 401/403;
  - `.huggingFace(repo)` — a Hugging Face repo was pasted;
  - `.invalid(message)`.
- `OllamaModelCatalog` is a Mac-only list of recommended models, from phi4-mini up to llama4:scout, filtered by installed RAM.

**Embeddings and downloads** (`OllamaClient`, 1 Nov 2026, Mac and headset). These use Ollama's own API, which the chat-completions dialect lacks.
- **Models on the server:** `GET {base}/api/tags` → `models[].name`. `sameModel` treats a bare name and its `:latest` as one model.
- **Download:** `POST {base}/api/pull` with `{"model", "stream": true}`. The reply is lines of JSON `{status, total?, completed?}`, and an `error` line throws. Progress is reported at most every 0.25 s, and always on "success". Timeout 3600 s.
- **Embed:** `POST {base}/api/embed` with `{"model", "input": [..]}` → `embeddings[[Float]]`. It sends batches of 16, keeps the input order, and checks for cancellation between batches.
  - A 404, or an error containing "not found", throws `.modelNotFound`.
  - **There is no Apple fallback:** vectors from two models cannot be compared.

In `OrigamiLLM`:
- `embeddingModel` is persisted in UserDefaults under `"embeddingModelID"`.
  - Its default is `EmbeddingModelCatalog.suggested`, the best model the Mac's RAM holds: `qwen3-embedding:8b` at 32 GB and up, then `:4b` at 16 GB and up, then `:0.6b`. The headset suggests 8b, since its models run on the Mac.
  - `nomic-embed-text` is also listed.
- `ollamaBase` is the added endpoint on port 11434, else `http://localhost:11434`.
- `embed(_:) -> (vectors, modelName)`, `hasEmbeddingModel()`.
- `downloadModel(_:)` sets `download: ModelDownload{model, status, fraction, failure}` and refreshes the endpoint's model list when it finishes.

**Settings ▸ AI ▸ Embedding Model** (`EmbeddingModelSettingsSection`, right after the language model picker):
- A picker over the catalogue, marking "— not downloaded".
- The chosen model's summary, download size and memory.
- A ready / not-on-server / Ollama-not-answering line.
- **Download** (Try Again after a failure), with a progress bar.

qwen3-embedding:8b gives 4096 dimensions. Typed-links sentences score 0.83 against each other and 0.27 against an unrelated sentence.

**Apple path** (`appleRespond`):

- Requires `SystemLanguageModel.default.availability == .available`; otherwise it throws `.appleUnavailable`.
- Builds its session with `appleSession(instructions:transformingContent:)`. It streams with `streamResponse(to:)` only when `onPartial` is given; otherwise it calls `respond(to:)`.
- Uses the default guardrails, unless the caller passed `transformingContent: true`. Then the model is `SystemLanguageModel(guardrails: .permissiveContentTransformations)`. Servers ignore the flag.

**Public API:**

```swift
func respond(instructions: String?, to prompt: String,
             transformingContent: Bool = false,
             onPartial: (@MainActor (String) -> Void)? = nil)
    async throws -> (text: String, modelName: String)
func generate<T: Generable>(_: T.Type, instructions: String?, prompt: String,
                            options: GenerationOptions = GenerationOptions(),
                            transformingContent: Bool = false)
    async throws -> (content: T, modelName: String)   // structured answer from either model
var canRespond: Bool          // a server is chosen, or Apple's model is .available
func respondJSON<T: Decodable>(_: T.Type, instructions: String, prompt: String)
    async throws -> T?         // older helper; nil when no server is chosen. No caller left.
var fallbackNotice: String?    // set when a server was missing and Apple answered
func addOrUpdateEndpoint(base:models:sizes:key:), removeEndpoint(_:), refreshModels(for:)
static func classify(_ pasted: String) async -> PasteOutcome
func detectLocalServers() async -> [(base: String, models: [String])]
```

**`respond` algorithm:**

1. If a server model is chosen, call it. On success, return `(text, "<hostLabel> · <model>")`.
2. Only when the server error's `OrigamiLLMError.allowsFallback` is true (`.serverUnreachable` or `.modelNotFound`), set `fallbackNotice = "<model> wasn't available — used Apple's built-in model instead."` (`noteFallback(from:)`) and continue to Apple.
3. Every other error is thrown to the caller: cancellation, a missing API key (`.authRequired`), a refusal, a bad status, a malformed answer.
4. Call Apple and return `(text, "Apple's built-in model")`. Apple's errors propagate to the caller.

**`generate` algorithm** (the one door for structured answers):

1. If a server model is chosen, turn `T.generationSchema` into a JSON Schema object (`jsonSchema(for:)`: `JSONEncoder` on the schema, then `JSONSerialization`).
2. Send it twice over: in the system instructions, after the caller's instructions, as "Reply with one JSON object only — no prose, no code fence — matching this JSON Schema:" plus the schema text; and as `response_format` through `ChatCompletionsClient.respond(jsonSchema:temperature:)`, with the temperature from `options`.
3. Read the reply with `decode(_:from:host:)`: take the outermost `{…}` (first `{` to last `}`), and build `T` through `GeneratedContent(json:)`. No braces, or content that does not fit `T`, throws `.generationFailed` ("…did not answer in the form asked for").
4. The fallback rule is the same as `respond`'s: only `.serverUnreachable` and `.modelNotFound` go on to Apple.
5. Apple: guided generation, `session.respond(to:generating:options:)`, with the session from `appleSession` (so `transformingContent` applies). Throws `.appleUnavailable` if the model is not `.available`.

The feature gets the same `T` whichever model answered.

**`respondJSON`** (kept, but no feature calls it now):

- Appends to the instructions: "Reply with one JSON object only — no prose, no code fence."
- Decodes the text from the first `{` to the last `}`. If that fails, it throws `.generationFailed`.

**`ContextAI`** (same file) holds the grounded helpers for the Context panel: `folded`, `verifies(_:in:)`, `explain(...)` and `checkClaim(...)`. See tasks 6 and 7.

### 3.2 Error classification

`OrigamiLLMError` is described in the code as "the canonical copy". Its cases:

- `serverUnreachable(host)` — any transport error;
- `modelNotFound(model)` — HTTP 404;
- `authRequired(host)` — HTTP 401 or 403;
- `appleUnavailable`;
- `generationFailed(String)` — a non-200 status, an empty reply, or JSON that does not decode.

`ReadingAI.reason(_ error:)` (`ReadingAI.swift`) turns an error into a sentence for the reader:

| Condition | Message gist |
|---|---|
| `String(describing: error)` contains `"ModelManagerError"` (1026 = model asset missing) | Apple's model is not on this Mac; choose a server model. |
| `GenerationError.exceededContextWindowSize` | Too long. |
| `.assetsUnavailable` | The model is not ready. |
| `.guardrailViolation` | The model declined. |
| `.unsupportedLanguageOrLocale` | The language is not supported. |
| `.rateLimited` | Try again shortly. |
| anything else | `localizedDescription` |

**Refusals in the newer SDK.** The newer error type `LanguageModelError` does not exist in the macOS 26 SDK, so it is matched by name. A refusal is `GenerationError.guardrailViolation`, or `.refusal`, or any error whose `String(reflecting:)` contains `"LanguageModelError"` and the case name. Context overflow is `.exceededContextWindowSize` or `"contextSizeExceeded"`. Implementations:

- `TranscriptSummarizer.isRefusal` and `isContextOverflow`;
- `AIInsightsView.isModelRefusal`;
- `EntityExtractor.isContextOverflow` and `isGuardrail`. These are looser: any error text containing "context" counts as overflow.

The project memory rule "classify FoundationModels errors against both enums" refers to this.

**Recovery strategies:**

- `ReadingAnalyzer`, on overflow: halve the cap (9000 → 4500 → 2250) and stop below 2000, then throw "would not fit".
- `EntityExtractor`, on overflow: split the chunk in half. A guarded chunk is skipped.
- `TranscriptSummarizer`: retry once on refusal, and split on overflow.
- `AIInsightsView`: retry once on refusal, then show "Apple Intelligence declined…".

**Guardrails.** The permissive content-transformation guardrails are asked for by passing `transformingContent: true` to `OrigamiLLM.respond` or `generate`. `ReadingAnalyzer`, `TranscriptSummarizer` and `AIInsightsView` do this. Everything else uses the default.

**Mac Settings, AI in two tabs** (10 Nov 2026): **AI** holds the models (AI on This Mac, Model in Use, Embedding Model, Library Upkeep, Add a Model or Server, Servers, Vision Pro); **AI Prompts** (`SettingsTab.aiPrompts`, where Edit Prompt opens) holds the prompts, Relevance and person profiles. Each tab's form is held to the screen's visible height less 160 pt (420–760 pt) and scrolls within it, so a 14-inch Mac sees the whole window.

**The Mac serves the headset** (9 Nov 2026, `MacAIServer.swift`, macOS only). Settings ▸ AI ▸ Vision Pro ▸ **Serve AI to Vision Pro** (`serveAIToVisionPro`, off by default, so nothing listens or asks for the local network unasked) starts an `NWListener` on TCP 48151 (sandbox entitlement `com.apple.security.network.server`) that answers `GET /v1/models` and `POST /v1/chat/completions` (system and user messages joined; streamed back as server-sent `data:` events, then `data: [DONE]`) by calling the Mac's own `OrigamiLLM.respond`, so whatever the Mac uses answers: a model Origami downloaded and runs (`LocalModels`, MLX from Hugging Face; no Ollama), Apple Intelligence, or an added server. Only a request bearing the private token (`Authorization: Bearer`, 64 hex characters kept in UserDefaults `serveAIToken`) is answered. Library Upkeep keeps it listening and writes `origami-ai-host.json` (`MacAIHost`: base `http://<name>.local:48151`, the Mac's IPv4 addresses as alternates, token, model name, Mac name) into the community folder, rewritten only when it changes and removed when the switch is off. The headset reads it on its community sync into `OrigamiLLM.macHost` and asks it (`askMac`, by name and then each address) after a chosen server and before Apple's model, for `respond`, `generate` (with the JSON-schema shape) and `respondJSON`; its Settings ▸ AI shows "AI from Your Mac". **Fallback errors:** when a chosen server or the Mac cannot be reached and Apple's model is unavailable too, the server's own error is shown ("Can't reach …"), not "The on-device model isn't available". **A silent Mac is not waited on** (15 Nov 2026): `askMac` passes `idleTimeout: OrigamiLLM.macSilence` (30 s) to `ChatCompletionsClient.respond`; the request's `timeoutInterval`, the longest gap between pieces of the reply, was 300 s and is still 300 s for every other server. A Mac that accepts the request and then says nothing (its 122B model loading, or busy with the library's own jobs) times out, maps to `serverUnreachable`, and the headset's own model answers. If an attempt took the whole silence, the Mac's other addresses are not tried, since they reach the same busy Mac. Found when Drop to Relate showed "Reading both…" with no result: the Mac had sent its 200 header and then nothing for 150 s.

**Availability UI.** The availability gates ask `OrigamiLLM.shared.canRespond` (a server is chosen, or Apple's model is available). This covers the Library AI views, Bots, the draft title, paragraph emotions, K. Nav stances, person profiles, `TranscriptSummarizer.isAvailable`, `SeriesPlanner.unavailabilityReason` and `ReadingAI.isAvailable` on macOS and visionOS. When nothing can answer, the Library AI views show "No AI Model Available" with Apple's reason: `deviceNotEligible`, `modelNotReady`, or otherwise "Enable Apple Intelligence…". `SeriesPlanner` also handles `appleIntelligenceNotEnabled`. Following the "never hide options" rule, the view stays in the sidebar and explains why it cannot run.

### 3.3 Grounding techniques (reuse these in any rebuild)

1. **Addresses.** The corpus labels each document `== "title" by author (date, address <id>)`. The model must copy addresses exactly. Every returned address is canonicalised (`LiquidAddress.canonical`) and **kept only if it exists in `index.byID`**. Items left with too few documents are dropped.
2. **Sentence numbers.** For paragraph breaks and key sentences, the model returns only numbers. The app rebuilds the output from the original sentences, so the model never changes the author's words.
3. **Verified quotations.** For Explain in Context and Check This Claim, every quotation must be found word-for-word in the material. Text is first normalised with `ContextAI.folded`, and a quotation must be at least 8 characters. Sentences with unverified quotations are dropped and counted.
4. **Term verification.** In the summary, names, keywords and glossary terms are kept only if they occur in the text (`ReadingAnalyzer.verified`). Names are re-spelled as the paper spells them, matched on surname.
5. **Links and citations.** In Ask and AI Insights, bracketed `[n]` or `[address]` references become live links. References that do not resolve are removed.

### 3.4 The shared library corpus (`AIInsights.corpus`, `AIInsightsView.swift`)

`corpus(from entries: [IndexEntry], characterBudget: 14_000) -> (text, includedCount, omittedCount)`:

- Sort by `listedDate`, newest first, and skip documents with no body.
- Each block is:
  - a header line `== "<title>" by <displayAuthor> (<listedDateText>, address <id>)`;
  - if the document links to other books in `entries` (compared by canonical address), a line `Relations: <rel ?? "links-to"> [<to>#<fragment>] · …` — links to works off the shelf are left out;
  - the body's `displayText` joined with "\n", excluding Visual-Meta paragraphs.
- Each block is cut to a share of the budget, `max(1500, budget / min(textDocuments, 8))`, with " …" appended. A whole book is longer than the budget; without the share the first block overran it and nothing was sent.
- Add blocks until the next one would exceed the budget, then stop. Blocks are joined with "\n\n".
- Addresses the model returns are grounded through `AIInsights.canonicalIndex(byID)`, the index keyed by lowercased id (Themes, Open Questions, Agreements, Disagreements), since a book shelved under its file name keeps its case.
- The request is: `prompt + "\n\nTHE DOCUMENTS (N included[, M older omitted for space]):\n\n" + corpus`.
- If no documents are included, the view shows "No text documents in the library yet."

### 3.5 Every AI task

Routing key:

- **LLM** = goes through `OrigamiLLM` (chosen model; Apple only when the server or model is missing).
- **LLM/APPLE** = goes through `OrigamiLLM` on macOS and visionOS and calls Apple directly on other platforms.

"Guided" means a `@Generable` type sent through `OrigamiLLM.generate`: Apple's guided generation, or the type's JSON Schema on a server (3.1). A portable rebuild should use JSON-schema output for these.

| # | Task | Input | Prompt location | Output | Used by |
|---|---|---|---|---|---|
| 1 | Selection rewrite ("Simplify Text" and user presets); LLM/APPLE | Selected text | `ReadingAI.rewrite`, prompt = `preset.prompt + "\n\n" + text`. Defaults in `AIPromptPreset.defaultPresets` (id `simplify`: "Rewrite the following text in simpler, clearer language… Return only the rewritten text"). Presets stored as JSON in `@AppStorage("readingAIPrompts")`. | Plain text, trimmed | `OrigamiReadingView.runAI` (selection AI result) |
| 2 | Paragraph breaks; LLM/APPLE | One paragraph over 350 characters with at least 6 sentences, split by `ReadingAI.flowLines` and numbered | `ReadingAI.paragraphBreaks` ("…Answer with only the numbers of the sentences that START a new paragraph… Never include 1… answer: none.") | Numbers, parsed with `\d+` by `breakStarts`. Each break must leave at least 3 sentences (`minimumRun`) on each side. Segments are rebuilt from the original sentences. | `OrigamiReadingView.computeParagraphSplits`. Cached in memory only. |
| 3 | Key sentence; LLM/APPLE | Paragraph of at least 3 sentences, numbered | `ReadingAI.keySentence` ("Choose the single sentence with the most to say… Answer with only that sentence's number") | First integer → that sentence, or nil | `computeKeySentences` (Key Statement colouring). Refusals are not cached. |
| 4 | Reading summary; LLM, guided on Apple, permissive guardrails | `ReadingAnalyzer.summaryCorpus`: ABSTRACT, INTRODUCTION, CONCLUSION, SECTIONS (headings), THE REST. Cap 9000 characters (Apple) or 24000 (server). | `ReadingAnalysisKind.summary.defaultPrompt` in `ReadingAnalysisView.swift`. Override in UserDefaults `"aiReadingSummaryPrompt"`. A relevance sentence is added from `"aiRelevanceTopic"` (default "Hypertext"). | Apple: `GeneratedReadingSummary{aim, conclusion, restOfPaper, summary, names≤10, keywords≤10, glossary:[{term, meaning, introduced}]}`. Server: the same as JSON, parsed leniently with one retry, falling back to prose. Then `verified`. | `ReadingAnalysisScreen` ("AI" tab). Saved, see note A. |
| 5 | Reading issues; LLM, streamed, permissive guardrails | Body text minus Visual-Meta (`corpus(of:cap:)`) | `ReadingAnalysisKind.issues.defaultPrompt` (critical reading in three parts: Logic, Factual correctness, Structure). Override `"aiReadingIssuesPrompt"`. | Markdown prose; each block can be dismissed | `ReadingAnalysisScreen`. Saved, see note A. |
| 6 | Explain in Context; LLM | Selected words, their sentence, and numbered sources (the paragraph, first and last use, glossary, the reader's notes, library hits) | `ContextAI.explain` in `OrigamiLLM.swift` ("…using ONLY the numbered material… Every sentence must contain at least one exact quotation…") | Plain text, split into sentences (`NLTokenizer`). A sentence is kept only if all its quotations verify. | `ContextAISection` (Mac `SelectionContext.swift`; visionOS `OrigamiVision.swift`) |
| 7 | Check This Claim; LLM | Claim plus up to 8 passages: library passages, and Semantic Scholar passages when `"contextOnlineSemanticScholar"` is on | `ContextAI.checkClaim`, one call per passage | JSON `{"stance": "supports"\|"contradicts"\|"refines"\|"unrelated", "quote": "..."}`. Kept only if the stance is valid and the quote is found in the passage. | Context panel, grouped by stance |
| 8 | Paper topics ("AI Analyse"); LLM | Title and author | `AppModel.analysePublication(_:)`. Instructions: "Extract topic keywords from academic paper titles. Be concise and specific." Prompt: "List 3 to 5 short topic keywords… Reply with only a comma-separated list" | Comma list → `[String]`, each under 60 characters | `PublicationAnalysis.paperTopics` in `_publication-analyses.json`. Used by Map magnets, the sidebar and `VenueViews`. |
| 9 | Topic categories; LLM | Unique topics in chunks of 40, plus the categories already coined (seeded with "AI") | `AppModel.categoriseTopics` ("Group academic topic keywords under broad umbrella categories…"; reply lines `topic :: category`) | Lines split on `::`. AI-sounding categories fold into "AI" (`readsAsAI`). Case variants merge. | `PublicationAnalysis.topicCategories` |
| 10 | Entity and concept extraction; LLM guided | Paragraphs packed into chunks of about 6500 characters (`EntityExtractor.chunks`) | `EntityExtractor.instructions` in `EntityExtraction.swift`. `extractChunk` calls `OrigamiLLM.generate(PassageExtraction.self, …)`, a fresh request per chunk. | `PassageExtraction` (maxima 6/6/8/6/8/8): guided on Apple, its JSON Schema on a server. Merged across chunks by frequency, top 20 per category, the paper's own authors removed. | `DocumentExtraction` in `_document-extractions.json`. Map facets and magnets. |
| 11 | Ask the Library; LLM, streamed | Top 12 keyword-scored passages (section 4, Ask) | `AskLibraryView.ask` ("You are the librarian of a personal research library. Answer only from the numbered passages… cite… like [3]. If the passages do not answer the question, say so plainly.") | Plain text; `[n]` becomes a link | Ask view; not saved |
| 12 | Themes; LLM guided | Library corpus (3.4) | `Themes.defaultPrompt` in `ThemesView.swift`; key `"aiThemesPrompt"` | `GeneratedThemeList{themes:[{name, summary, addresses}]}`, 4–10 themes | Themes view |
| 13 | Open Questions; LLM guided | Corpus | `OpenQuestions.defaultPrompt`; key `"aiOpenQuestionsPrompt"` | `GeneratedQuestionList{questions:[{question, status, addresses}]}`, 3–8 questions | Open Questions view |
| 14 | Agreements; LLM guided | Corpus | `Agreements.defaultPrompt`; key `"aiAgreementsPrompt"` | `GeneratedAgreementList{agreements:[{topic, consensus, addresses}]}`, at most 6, each with at least 2 real documents | Agreements view |
| 15 | Disagreements; LLM guided | Corpus | `Disagreements.defaultPrompt`; key `"aiDisagreementsPrompt"` | `GeneratedDisagreementList{disagreements:[{topic, dispute, firstPosition, firstAddresses, secondPosition, secondAddresses}]}`, at most 6 | Disagreements view |
| 16 | The Stranger (Challenge/Support); LLM guided | Corpus, plus (Challenge only) `"SUPPORTED BY LINKS, NEVER CHALLENGED: [id]…"` (up to 8) | `Stranger.defaultChallengePrompt` / `defaultSupportPrompt`; keys `"aiStrangerChallengePrompt"` / `"aiStrangerSupportPrompt"` | `GeneratedStrangerReading{findings≤5:[{topic, position, addresses, answer}], question, suggestsOtherMode, modeSwitchReason}` | Stranger view; optionally saved as a document |
| 17 | AI Insights; LLM, permissive guardrails | Corpus passed as the request, prompt as instructions | `AIInsights.defaultPrompt`; key `"aiInsightsPrompt"` | Markdown with five `##` sections; `[address]` links | AI Insights view |
| 18 | Suggest title; LLM | First 4000 characters of a draft | `DraftEditorView.suggestTitle` ("Generate a title for this text. Reply with the title alone.") | First non-empty line, quotes stripped | Draft editor |
| 19 | Paragraph emotions; LLM guided | Lines `id: text` | `DocumentDetailView.judgeEmotions` ("You judge the emotional tone of the paragraphs…") | `GeneratedEmotionJudgement{positive:[id], negative:[id]}`, intersected with real ids; ids on both sides dropped | Green and red paragraph tints; not saved |
| 20 | Transcript summary and notes; LLM guided (notes) and LLM (overview), permissive guardrails | Transcript in 9000-character chunks | `TranscriptSummarizer` in `TranscriptSummary.swift`: notes instructions ("…two to five notes… ids…") and `condense` ("Write a two to three sentence summary… Reply with the summary alone.") | `TranscriptGeneratedNotes{notes:[{text, sources}]}` (sources validated: `p12`, `12`, `[p12]`) plus an overview. If the overview fails, `TranscriptSummary.overviewError` carries the reason; it is shown, never saved, and the notes stand. | Saved as a linked document, see note B |
| 21 | Person profiles; LLM guided | Up to 1200 characters per document, 8000 per person | `AuthorProfiles.defaultPrompt` in `PersonProfiles.swift`; key `"aiPersonProfilePrompt"`; enabled by `"aiPersonProfilesEnabled"` (on by default) | `GeneratedAuthorProfile{profile, interests}` | Application Support `AuthorProfiles.json` (with `digestedDocIDs`); shown on `AuthorPageView` "Personality" |
| 22 | Bot identify; LLM guided (Mac) | Typed name | `Bots.identificationPrompt` (`BotsView.swift`) | `GeneratedBotIdentification{isConfident, candidates≤5:[{name, years, summary}]}` | `BotStore` |
| 23 | Bot stance; LLM guided (Mac) | Person, plus a document digest (1500 characters) | `Bots.stancePrompt` | `GeneratedBotStance{verdict: agree\|disagree\|neutral, reason}` | Bot documents |
| 24 | Bot question; LLM | Person, library digests (500 characters each, 8000 total), question | `Bots.questionPrompt` | Plain text | Bots view (ctrl-click) |
| 25 | K. Nav keyword stances; LLM guided | Keyword plus up to 12 paragraphs of 400 characters, each labelled `== [address]` | `KNavView.computeProbe` | `GeneratedKeywordStances{stances:[{address, stance: positive\|negative\|neutral\|questions}]}` | K. Nav probe colours |
| 26 | Data-series plan; LLM guided | Natural-language request plus precomputed dates (today, −30, −183, −365 days) | `SeriesPlanner.plan(for:category:)` ("You translate a user's natural-language request for data lines into a structured fetch plan…") | `SeriesPlan{requests:[{kind, subject, metric, region, startDate, endDate, rangeWasStated, label}], command, commandTarget}` | Time Flows (Graphs) |
| 27 | Clarifying question; LLM guided | Request plus the problem | `SeriesPlanner.clarifyingQuestion` | `FollowUpQuestion{question}` | Time Flows, at most 3 rounds |
| 28 | Portraits (images, not a language model) | Name plus a style concept | `PortraitStyle.defaultConcept` / `botConcept`; keys `"portraitStyle"`, `"portraitPrompt"` | PNG in Application Support `PersonPortraits/` | People, Bots, Overview |
| 29 | visionOS "Summarize This Reading"; LLM, streamed | Title plus the first 12000 characters | `OrigamiVision.swift` ("You summarize academic and literary documents faithfully and plainly…") | Plain text; not saved | Vision reader |
| 30 | visionOS bots; LLM guided | As tasks 22–23 | `VisionBotStore` | `generate` with `VisionBotIdentification` and `VisionBotStanceReply` | Vision bots |

**Note A — reading analyses.**

- `ReadingAnalysisStore` writes `<annotationAddress>.analyses.json` in `AppModel.analysesRoot` (`epubsRoot/Analyses/`).
- The file is a map keyed by `"summary"` or `"issues"`. Each value is `StoredReadingAnalysis{text, names, keywords, created, dismissed?, glossary?}`.
- Regenerate replaces the entry; Remove deletes it.
- In the summary display, each glossary term shows the paper's own first and last sentence that uses it (`firstAndLastUse`).

**Note B — transcript summaries are documents.** `AppModel.saveTranscriptSummary` → `TranscriptSummary.makeDocument` writes a real document:

- titled "Summary — <title>", of type letter, with `aiOnBehalf: true`;
- with a link `summarizes` → the transcript;
- each paragraph ends with `[transcriptID#pN]` citations;
- written to the community folder with a Visual-Meta appendix, or to Drafts for a draft transcript;
- the author's earlier summaries of the same transcript go to the Trash.

**Where prompts are edited.**

- Settings ▸ AI ▸ "AI Prompts" covers Summary, Issues and Person Profiles, plus the Relevance field.
- The other prompts (Themes, Open Questions, Agreements, Disagreements, Stranger, Insights) are edited in their own views through `EditPromptButton`. They are stored under the `@AppStorage` keys listed above.
- `AIPrivacy.statement` (`SettingsView.swift`) tells the reader where text is sent.

### 3.6 Discrepancies against the stated AI rules

The project rule (memory "AI model routing") is to route all AI through `OrigamiLLM` and never use `try?` on a refusal. Every feature that used to call FoundationModels directly now goes through `OrigamiLLM.respond` or `generate`. Failures that used to be swallowed now say why:

- `AppModel.analysePublication` (paper topics) still skips a paper that fails, but keeps the last reason and shows it with `showNote` ("N of M papers could not be analysed: …", or "…no AI model answered: <reason>…" when none did).
- `AppModel.categoriseTopics` leaves a failed chunk's topics under Other and says so once, with the reason.
- Time Flows (`TimeFlowRequestView`) reports both errors when the clarifying question also fails.
- `TranscriptSummarizer` reports a failed overview through `TranscriptSummary.overviewError`.
- `AppModel.extractEntities` skips a book whose extraction fails and reports the first reason once.

The current source still departs from the rule in these ways:

1. **`ReadingAI` on iOS calls `LanguageModelSession` directly.** macOS and visionOS go through `OrigamiLLM`. (ReadingAI is not in the iOS target today, so this branch is not compiled.)
2. **Privacy wording is not conditional on the model.** Several tooltips still say the work happens "on this Mac — nothing leaves this Mac" or "nothing leaves it" (paragraph emotions and transcript summary in `DocumentDetailView`, the title suggestion in `DraftEditorView`, the person-profile caption in `AuthorViews`), even when a server model is chosen. `ORIGAMI-TEXT-OVERVIEW.md` likewise says "No text ever leaves the Mac" and calls the AI "entirely on your Mac". This holds only while the chosen model is Apple's or a local server. Remote endpoints can be added after an "Add Anyway" confirmation, and Check This Claim can query Semantic Scholar.

A rebuild should implement the intended rule:

- one `LLM.respond` / `LLM.respondStructured` entry point;
- structured output via JSON schema where the provider supports it;
- errors classified into unreachable / auth / unavailable / refused / overflow / failed, and shown to the user.

---

## 4. Library Views catalogue

### 4.1 The module mechanism

`LibraryViewModule` (`LibraryViewModule.swift`) has these fields:

- `id: String` — stable, lowercase, hyphenated;
- `name: String` — the sidebar label;
- `systemImage: String`;
- `makeContent: () -> AnyView` — the middle pane;
- `makeDetail: ((AppModel) -> AnyView?)?` — the detail pane; nil keeps the standard reader;
- `hidesDocumentList: Bool` (default false);
- `showInAppetite: .text | .note` (default `.note`).

How modules are listed and shown:

- `LibraryViewRegistry.modules` is the ordered list. `module(id:)` looks a module up; in debug builds it asserts that ids are unique.
- The sidebar lists modules through `SidebarCatalog.views`, which filters out the id `"authors"`.
- **Theme.** Every view wears the app theme (`ReaderTheme`, key `"readerTheme"`, plus edited colours). A view that paints its own background uses `.themedSurface()` (the theme's page behind, its ink in front). Chips, legends and labels that sit over lines use `.themedFill(in: shape)`, floating panels use `.readingThemeCard(...)`, and lines use the hierarchical `.secondary` style or a Canvas's `.foreground` shading, never `Color.primary`/`Color.secondary`, system materials or window colours. Both modifiers live in `LibraryViewModule.swift` and observe the theme themselves, so they repaint live. Lineage, which also builds for iOS and visionOS, reads the theme directly. Its paper and ink follow the theme, and the bloom keeps its ultramarine and ochre. These keep palettes of their own by design: The Weave's night canvas, K. Nav's weave mode, the Sphere Weave scene, ZigZag's and zzStructure's cell canvases, and The Deal's felt and cards.
- **Shown and hidden.** Only hidden ids are stored, in UserDefaults `"hiddenViewIDs"` (`AppModel.swift`, around lines 476–494). If the key is absent, every module not in `defaultShownIDs` is hidden. `setView(_:hidden:)` writes the whole array. Hiding the selected view moves the selection to `.epubsTimeline`. "Edit Views" opens Settings on the `.modules` tab. Once the user has made a choice in Edit Views, it always overrides the defaults.
- **Show In.** `showIn(viewID:selectedText:docID:)` builds a `ShowInPayload{viewID, text, docID}`. The selected text is passed only if the module's appetite is `.text`. The payload is consumed once through `takeShowInPayload(for:)`.

**`defaultShownIDs` as it is in the source** (`LibraryViewModule.swift`, around line 159):

```swift
static let defaultShownIDs: Set<String> = [
    // The dependable three for a new library; the experiments (The
    // Weave, The Deal, the AI reports) are one click away in Edit
    // Views.
    AskLibraryView.module.id,      // "ask-library"
    GlossaryView.module.id,        // "glossary"
    LineageModuleView.module.id,   // "lineage"
]
```

> Views are modules: which ones a fresh install shows is a choice, not part of the format. A rebuild may ship any set; the code currently shows three.

**Registry order** (21 modules):

| # | id | Name | Type |
|---|---|---|---|
| 1 | `ask-library` | Ask | `AskLibraryView` |
| 2 | `sphere-weave` | Sphere Weave | `SphereWeaveView` |
| 3 | `connections` | Connections | `DocumentWebView` |
| 4 | `weave` | The Weave | `WeaveView` |
| 5 | `authors-circle` | Author's Circle | `AuthorsCircleView` |
| 6 | `the-stranger` | The Stranger | `StrangerView` |
| 7 | `geometries` | Geometries | `GeometriesView` |
| 8 | `glossary` | Glossary | `GlossaryView` |
| 9 | `glossary-space` | Glossary Space | `GlossarySpaceView` |
| 10 | `k-nav` | K. Nav | `KNavView` |
| 11 | `ai-insights` | AI Insights | `AIInsightsView` |
| 12 | `themes` | Themes | `ThemesView` |
| 13 | `open-questions` | Open Questions | `OpenQuestionsView` |
| 14 | `agreements` | Agreements | `AgreementsView` |
| 15 | `disagreements` | Disagreements | `DisagreementsView` |
| 16 | `the-deal` | The Deal | `TheDealView` |
| 17 | `z` | Z | `ZView` |
| 18 | `zigzag` | ZigZag | `ZigZagView` |
| 19 | `zz-structure` | zzStructure | `ZZNavigatorView` |
| 20 | `citation-tree` | Citation Tree | `CitationTreeView` |
| 21 | `lineage` | Lineage | `LineageModuleView` (in `LineageView.swift`) |

Defined but **not registered**:

- `BotsView` (id `bots`) and `LiftWeaveView` (id `lift-weave`) each define a `.module` that nothing registers.
- `CalendarEventsView` is commented out behind `ORIGAMI_CALENDAR`.
- `PlacesView` (`places`), `AttentionsView` (`attentions`), `TrailsView` (`trails`), `HotParagraphsView` (`hot-paragraphs`) and `HealthDashboardView` (`health`) were taken out of the registry on 6 Oct 2026. They read what only Knowledge Space's notes carry — a location, addressees, trail documents and discourse links, links into paragraphs, the community folder's housekeeping — so on a shelf of EPUBs each could show only its empty state. Their files stay, in step with Knowledge Space, and their descriptions below still apply if a line is restored.

Not modules at all:

- `TimeFlows` provides the fixed sidebar items Graphs and Timelines.
- `LinksInspectorView` is the trailing inspector (⌥⌘L).
- `SankeySpace`, `SeriesPlanner` and `LibraryInsights` are helpers.

**Common inputs.** Unless noted, views read `model.index.byID`, `model.filteredEntries` (`IndexEntry` → `LiquidDoc`), `index.backlinks`, `latestRevision` and `supersededIDs`. None of the library views reads annotations or the Map's AI labels.

**Common AI view pattern** (Themes, Open Questions, Agreements, Disagreements, Stranger):

- The request is built from the corpus (3.4) and sent with `OrigamiLLM.generate` (guided generation on Apple, JSON Schema on a server).
- Addresses are grounded as in 3.3; results are held in memory only.
- The prompt is editable and persisted. An "Edit Prompt" button appears before the first run.
- Layout: a list at most 620 pt wide; rows expand, keyed by topic; each document row shows the title and "author · date" and opens on click.
- The module uses `makeContent = DocumentListView()`, `makeDetail = the view`, and `hidesDocumentList: true`.

### 4.2 Entries

**Agreements** (`AgreementsView.swift`)

- *Shows:* up to 6 points on which several documents genuinely converge. Each has a topic, a consensus statement and the documents, with an "N documents" capsule.
- *Inputs:* the corpus.
- *Algorithm:* the prompt rejects "merely sharing a subject" or citing without adopting, treats a `supports` link as a strong signal, and allows an empty list. After grounding, an agreement must keep at least 2 real documents.

**Disagreements** (`DisagreementsView.swift`)

- *Shows:* up to 6 disputes, "sharpest first". Each has a topic, the dispute, and two named positions with their documents, under an "N v M" capsule. Expanding a row shows the positions in italic, indented 36 pt, with their documents indented 54 pt.
- *Inputs:* the corpus.
- *Algorithm:* the prompt treats a `disagrees-with` link as a strong signal. During grounding, one shared `seen` set is used across both sides, so a document lands only on the first side it appears on. Each side needs at least one document.

**Attentions** (`AttentionsView.swift`)

- *Shows:* a still ring of people, with lines from each sender to the people a document is addressed "for the attention of".
- *Inputs:* `filteredEntries`; `doc.creditedAuthor` and `doc.attention: [String]`.
- *Algorithm:*
  - Names are unified case-insensitively, preferring the byline spelling. Self-addressed documents are skipped. A document counts once per pair.
  - People are sorted by `sent + received`, then by name.
  - The geometry is the same as Author's Circle: radius `min/2 − 70`, segments pulled back 30 pt and offset ±3 pt, width `1 + min(docs,7)`, hover distance 7 pt.
  - The hover card lists up to 10 documents. It is clamped to `x ∈ [150, w−150]`, `y = max(p.y − 60, 70)`.
  - If there are fewer than 2 people, it shows "No Attentions".
- *AI:* none.

**Open Questions** (`OpenQuestionsView.swift`)

- *Shows:* 3–8 unresolved questions, "most alive first". Each has a status sentence and its documents.
- *Algorithm:* the prompt notes that "A question one document has already settled is not open." Each question needs at least one grounded document.

**Hot Paragraphs** (`HotParagraphsView.swift`, using `LibraryInsights.hotParagraphs`)

- *Shows:* the paragraphs other documents cite most. Each row has a count badge, the text (3 lines), "title · author · ¶id" and "Cited in: …".
- *Algorithm:*
  - For each backlink target, group the references that have a fragment, and match each fragment to a body paragraph id.
  - Sort by citation count, descending, then by `listedDate`, descending.
  - The search field filters by text, title or author. Clicking opens the document at that paragraph.
- *AI:* none.

**Themes** (`ThemesView.swift`)

- *Shows:* 4–10 named themes (1–4 words each), "strongest first". Each has a one-sentence summary and its documents.
- *Algorithm:* the prompt says "Themes, not keywords" and "a theme that connects three documents is worth more than three themes with one document each". Grounding drops unknown addresses and any theme left with no documents.

**Time Flows** (`TimeFlows.swift`; macOS sidebar items Graphs and Timelines; data in `SankeySpace.swift`)

- *Shows:* yearly data series, drawn on the visionOS walls and floor and listed on the Mac.
  - "Graphs": the user's series plus 11 samples covering the last 150 years.
  - "Timelines": Wikidata event themes plus the user's own.
- *Inputs:* the community folder.
- *Algorithm — series:*
  - Points are averaged per UTC year; at least 2 years are required.
  - The pair key is the lowercased label with spaces replaced by "-". It replaces any existing series with the same key.
  - The natural-language flow is `SeriesPlanner.plan` (task 26) → `makeFetched`. A weather or market request with no stated range gets one range question ("The last five years", "Since 1960", "Since 1940"). Up to 3 clarifying rounds (task 27) follow; each answer is appended as "(The user clarified: …)".
- *Data sources:*
  - Open-Meteo geocoding and archive (daily max/min temperature since 1940, yearly extremes);
  - Our World in Data CSVs `https://ourworldindata.org/grapher/<slug>.csv`, rows where `Code == "OWID_WRL"`;
  - SILSO sunspots;
  - Wikidata SPARQL for floor themes (world, hypertext, hypertextPeople, environmental, space, computing, discoveries — each with its own link threshold and LIMIT);
  - `draftFloorQuery` drafts a query from a phrase via `wbsearchentities`.
- *Ink colours* (`inkChoices`): Ochre #967538, Sienna #6B4533, Wine #6E1A45, Rose #A3525E, Sand #B0A35E, Slate #4A5E6B, Olive #4C5736, Teal #36877A, Green #0D5E29, Indigo #291C6E.
- *Persistence:* in the community folder: `origami-sankey.json` (`Dataset{series:[Series{id, pair, name, role max|min, unit, values:[{year,value}], wall?, colorHex?}], modified}`), `origami-floor-history.json`, `origami-floor-<theme>.json` and `origami-floor-user-<slug>.json`.

**Trails** (`TrailsView.swift`)

- *Shows:* reading paths drawn as cards on a canvas, joined by curved threads, with "X of Y walked".
- *Inputs:* `index.byID`, `latestRevision`, `model.authorName`.
- *Algorithm:*
  - **Built-in trail "The Whole Library".** Text documents only (no bots or trails), ordered by `created`. A document's parents are its links with rel in {responds-to, extends, supports, questions, disagrees-with, revises}, resolved to the latest revision, restricted to older documents in the set and never itself. Shape `delta`.
  - **Shapes:** `canyon` (linear; each stop's parent is the one before), `delta` (branching), `plain` (unordered).
  - **Open rule:** a stop is open when every parent has been read or is not in the library.
  - **Layout:** column spacing 230, row spacing 92, card width 170, origin `(cardWidth/2 + 40, 70)`. Plain trails use a grid of `ceil(sqrt n)` columns. Other shapes put x by depth (the longest chain of parents, memoised; cycles count as roots) and y by row within that depth.
  - **Threads:** quadratic curves with control point `(mid.x, from.y)`. Opacity 0.5 and width 1.5 when the parent has been read, otherwise 0.2 and 1.
  - **Gestures:** click marks a stop read; double-click marks it read and opens it.
- *Persistence:*
  - UserDefaults `"trailProgress"` = `{trailID: [docID]}`.
  - A new trail is written as a document of type `trail`: p1 an explainer; p2 "Shape: x — explanation"; a level-2 "Stops" heading; lines `1. “Title” [id]` or `— “T” [id] after “P” [pid]`; and `cites` links to each stop.
  - On parsing, the first address on a line is the stop and an address after " after " is its parent.

**The Weave** (`WeaveView.swift`; `WeaveCanvas` is shared with K. Nav and Lift Weave)

- *Shows:* a dark wheel that rotates slowly. Document "knots" sit on the rim, grouped by author, with threads for links. The centre reads "THE WEAVE" and "N knots · M threads", or the hovered document.
- *Algorithm:*
  - Authors are sorted by document count, descending; author `i` gets hue `i/authors` (saturation 0.62). Documents within an author are ordered by `created`.
  - Knot weight is the backlink count. Knot radius is `(2 + min(6, sqrt(weight)·2))`, ×1.6 when hovered.
  - Edges are the document's links (canonical targets, no self-links), capped at 1200.
  - Rotation is `2π/240` rad/s plus accumulated drag. The view redraws at 30 fps. Ring radius `min/2 − 64`; hover hit 18 pt.
  - Threads are quadratic curves with control point `center + (mid − center)·0.35`, filled with a gradient between the two authors' hues. Idle opacity is `0.30 + 0.14·sin(0.7t + 1.3i)`.
  - On hover, unlit threads drop to 0.05; lit threads get a blurred pass (width 3.5) under a crisp one (width 1.4).
  - Probe threads (K. Nav): opacity `0.35 + 0.55·strength`, width `1 + 2·strength`.
  - Author labels sit at radius `ring + 30`.
  - Clicking a knot opens the document.

**Sphere Weave** (`SphereWeaveView.swift`, SceneKit)

- *Shows:* a 3D scene with a centre node and three shells — documents at r = 7, people at r = 11, places at r = 15 — with lines from the centre to everything connected to it. Clicking a node re-centres on it.
- *Inputs:* `index.timeline` (excluding digests, last 500), `libraryAuthorNames`, `backlinks`, `doc.location`, body text.
- *The centre*, in order: the Show-In payload (text or document), else the selected document, else the keyword "hypertext".
- *What counts as connected:*
  - keyword → documents whose title or body contains it;
  - document → its links, backlinks, author and place;
  - person → their documents and those documents' places;
  - place → the documents at that place.
- *Document magnets:* up to 12, chosen by a greedy set cover over title words. This is the same rule as `MapTopics` (the same stop words and short words).
  - A document joins the first magnet whose name equals one of its title words, or prefixes one when the name has at least 4 characters. Otherwise it joins the least-loaded magnet.
  - Magnet anchors are Fibonacci-lattice points (golden angle `π(3−√5)`, `y = 1 − (i+0.5)·2/n`), scaled to radius 8.3.
  - Members spiral inside a cap of `min(0.55, 0.12 + 0.08·sqrt n)` rad, with `rho = cap·sqrt((i+0.5)/n)` and `theta = i·2.399963`.
- *Scene:* camera at z = 34; background grey 235/255; lines black at 0.35 opacity. Colours: documents (0.32, 0.42, 0.62), people (0.29, 0.58, 0.42), places (0.74, 0.49, 0.24).

**Lift Weave** (`LiftWeaveView.swift`; not registered)

- *Shows:* a `WeaveCanvas` of extracts and their source transcripts.
- *Algorithm:*
  - A document is an extract if its `documentType` is extract, or if it has `onBehalfOf` and a `cites` link with a fragment.
  - The source is its first `cites` link, resolved to the latest revision.
  - A transcript's weight is the number of extracts lifted from it.

**Sankey Space** (`SankeySpace.swift`): a data store with no view of its own. It is described under Time Flows.

**Geometries** (`GeometriesView.swift`)

- *Shows:* the same library in five 200 pt-tall panes, two per row: The Line, The Hierarchy, The Sets, The Graph and The Canvas. The page cites Millard's "The Geometry of Thought". Selecting a dot in any pane selects it everywhere, and each pane rings its own neighbours.
- *Inputs:* `filteredEntries` with a body, excluding bots and trails, ordered by `listedDate`.
- *Neighbours in each pane:*
  - Line: index ±1.
  - Hierarchy: the same author.
  - Sets: the same `documentType` (default "letter"), plus a "for your attention" set.
  - Graph: on a circle; neighbours are in- and out-links.
  - Canvas: positions seeded by an FNV-1a hash of the id (offset 14695981039346656037, prime 1099511628211; `x = 20 + (h%1000)/1000·(w−40)`, `y = 20 + ((h/1000)%1000)/1000·(h−40)`). Dots can be dragged. Neighbours are the 2 nearest, measured against a fixed 400 × 200 reference.
- *Persistence:* none; canvas positions are held in memory.

**The Stranger** (`StrangerView.swift`)

- *Shows:* up to 5 findings (topic, position, answer, documents) and "the question the community writes around" (Challenge) or "is close to answering" (Support). If the model suggests switching modes, a panel offers to read again in the other mode.
- *Inputs:* the corpus. In Challenge mode, add the documents that receive `supports`/`extends` links but no `disagrees-with`/`questions` link (up to 8).
- *Algorithm:* the Challenge prompt looks for "what this community believes together but has never had to defend". The Support prompt looks for what the community "has genuinely right but undervalues".
- *Persistence:* "Put It on the Record" writes a document:
  - author "The Stranger", `aiOnBehalf = true`;
  - titled "A Stranger's Challenge" or "A Stranger's Support";
  - links (rel `questions` or `supports`) to every cited document;
  - a Visual-Meta appendix; file name `<slug>--<id>.<ext>`.

**The Deal** (`TheDealView.swift`)

- *Shows:* a hand of 5 random documents as playing cards (190 × 264) on green felt.
- *Inputs:* `index.byID`, minus superseded and retracted documents.
- *Algorithm:*
  - The hand is `shuffled().prefix(5)`.
  - Fan: `offset = i − (n−1)/2`, `x = mid + offset·190·0.82`, `y = mid + offset²·9`, tilt `offset·4°`.
  - Suit by document type: letter = heart, transcript = club, extract = diamond, rfc = spade.
  - The face shows the year, title, author and opening words (140 characters). The back shows metadata and link counts.
- *Gestures:* click flips a card; double-click opens it; dropping a card within `190·0.55` pt of another opens both side by side (`openTranspointing`).

**Health** (`HealthDashboardView.swift`, using `LibraryInsights.healthReport`)

- *Shows:* an overview (Documents, Superseded, Issues), then Unresolved Links, Duplicate IDs, Missing Wrapped Files, Unreadable Files and Unlinked Documents.
- *Algorithm:*
  - A link is unresolved if there is no `byID[link.to]`.
  - A document is unlinked if it has no out-links and no backlinks.
  - A file is "missing" if `wraps.file` does not exist relative to the document.
  - The issue count is unresolved + duplicates + missing + unreadable. Unlinked documents are not counted.

**Series Planner** (`SeriesPlanner.swift`; a helper, not a view)

- Turns natural language into `SeriesPlan` (task 26).
- Kinds: weather, market, statistic, space, unknown. Commands: none, lockTime, unlockTime, arrange.
- Statistic and space requests default to 1960-01-01 → today.
- `textMentionsRange` is true for any digit or for range words (last, past, since, year, month, …, month names, seasons).
- Series palette: 4A90D9, E2984A, 50B86C, D95757, 7B61FF, 39B8C4; space FFD60A; market 34C759.

**Z** (`ZView.swift`)

- *Shows:* a slip-box (Zettelkasten). The current slip appears with three shelves of up to 6 slips each: "← Cited by", "Folgezettel" and "Cites →". A breadcrumb trail runs along the top.
- *Algorithm:*
  - "Pull a Slip" picks a random non-superseded document.
  - Each step resolves to the latest revision. If the slip is already on the trail, the trail is cut back to it; otherwise it is appended.
  - Folgezettel are the documents by the same author immediately before and after this one in `created` order.

**Links Inspector** (`LinksInspectorView.swift`; the trailing panel, not a module)

- *For an EPUB:* "Relationships", "Links from This Book" (rel `cites`; nil counts as cites) and "Cited in Your Library" (passage citations merged with whole-book backlinks under the record id, `packageIdentifier` and DOI).
- *For a letter:* "Links from This Document" and "Backlinks".
- An unresolved link gets an "unresolved" capsule.

Further AI and Library entries from part (b):

- **AI Insights** (`AIInsightsView.swift`): a five-section report — "The live questions", "Agreement and dispute", "The unargued", "Missing connections", "The next document". Sections start collapsed, showing their first paragraph. Bracketed addresses are links. Uses task 17.
- **Ask** (`AskLibraryView.swift`):
  - Query terms are lowercased, split on non-alphanumerics, and kept if longer than 2 characters and not a stop word (the, and, for, with, what, does, about, that, this, from, have, how, why, who, are, was, were, which, into, their, there, they, say, says, library, my).
  - Each non-heading paragraph of more than 60 characters scores the number of terms it contains as substrings. Keep the top 3 per document, then the top 12 overall, each truncated to 700 characters.
  - The answer streams (task 11). `[n]` citations are parsed with `\[(\d+(?:\s*,\s*\d+)*)\]`; unknown numbers are removed.
  - Below the answer: a Sources list and "Answered by <model>, from your library's passages."
- **Bots** (`BotsView.swift`; not registered on the Mac):
  - Personas of named people. Each bot judges every document (agree / disagree / neutral), shown as coloured card borders, and answers questions.
  - Creating a bot: identify the person (task 22), pick a photo (Wikipedia lead images), then make an illustrated portrait.
  - Each bot is saved as its own `.origamitext` document in the community folder, holding its identity, its judgements and Visual-Meta.
- **Glossary** (`GlossaryView.swift`):
  - The user's own terms and glosses, with "Where the community speaks it". Occurrences are found with `\b<term>` (case-insensitive, word boundary on the left only, so "link" matches "links").
  - Terms can be adopted from `doc.concepts`.
  - Persistence: UserDefaults `"personalGlossary"` (`[{id, term, gloss}]`). Publish writes a document of type `glossary` with `concepts`.
- **Glossary Space** (`GlossarySpaceView.swift`): a spring layout of glossary terms.
  - Edge weight = `3·paragraphs + documents + (glossed ? 4 : 0)`.
  - `arrange()`: seed with FNV-1a; `ideal = min(w,h)/sqrt(max(n,2))·0.9`; **120 iterations**; repulsion `ideal²/d`; attraction `d²/ideal·(0.4 + 0.6·w/maxW)`; step capped at 12; clamped to x ∈ [70, w−70], y ∈ [50, h−90].
  - Font size `12 + min(count,24)/3`.
- **Library Insights** (`LibraryInsights.swift`): helpers for hot paragraphs, author summaries, health, and `RevisionDelta`. `RevisionDelta` pairs edited paragraphs greedily by Jaccard word similarity of at least 0.4; `percentChanged = round((edited+added+removed)/total·100)`.
- **Reading Analysis** (`ReadingAnalysisView.swift`): the per-document "AI" screen. Uses tasks 4 and 5 and note A. Clicking a term opens a Find column (`@AppStorage("aiColumnView")`).

### 4.3 Defined Concepts: the shared library (23 Oct 2026)

Views ▸ **Defined Concepts** (`ConceptLibraryView.swift`, `SidebarItem.conceptLibrary`) is the reader's own
vocabulary, shared with Author through a folder of plain JSON files. The format is normative in
`ORIGAMI-CONCEPTS-FORMAT.md` (`origami-concepts/1.0`) and has no Apple dependency: Author's `ConceptLibrary`
package writes the same files.

- **Data** (`ConceptLibrary.swift`, pure Foundation): `concepts/<id>.json` is Author's record — `{id, terms,
  events[]}`, each event `{id, kind, created (ISO 8601), device, sequence, …}` with kinds `version`, `used`,
  `deleted`, `restored`, `merged`; the head is the newest `version`; deleted when the newest lifecycle event
  outranks the head; ordering `(sequence, created, id)`; two copies merge by event-id union. **Only those five
  kinds may be written there** — Author's decoder rejects others. Origami's additions go in
  `extensions/<id>.json`, the same discipline with open kinds: `label` (pref/alt/hidden, lang), `sense`,
  `kind`, `relation` (broader/narrower/related/…, `to`), `match` (exact/close/broad, scheme, identifier, url),
  `flag` (tracked/liked/hidden, on), `occurrence` (stable document id, title, fragment, form),
  `definitionSource` (user/document/ai); list kinds are removed by a later event with `on: false`; unknown kinds
  are kept. `layouts/<space>.json` holds positions per space; `library.json` names the format and the apps.
  `ConceptTerm.normalise` (quotes/dashes straightened, case and diacritics folded, whitespace collapsed, never
  stemmed; whole-word matching) is the one rule for "same concept". `ConceptLibraryStore` does the folder IO;
  `NSFileCoordinator`/`NSFileVersion` are used only under `#if canImport(Darwin)` as a courtesy to iCloud
  Drive — conflicts resolve by union. `AuthorGlossaryReader` reads a `.liquid`'s `Contents/glossary.json`
  (phrase "Name, alt, alt"; dates as seconds-since-2001 or ISO; `section`/`citation`/`heading`/`reference`/`lens`
  entries never published). `ConceptLibrarySKOS.jsonLD` exports a `skos:ConceptScheme`.
- **Model** (`ConceptLibraryModel.swift`, `AppModel.conceptLibrary`): the folder (default
  `Application Support/Concepts`; a chosen folder kept as a bookmark, security-scoped on macOS; `restore()` at
  launch), `define(draft)` (matches by source id then term; same words → `used`, new words → `version` with
  `parentID`; records an `occurrence` and `definitionSource`), `setDefinition`, `setKind`, `setSense`,
  alternative names, URLs, flags, relations, matches, delete/restore, `importConcepts(from: LiquidDoc)` (the
  book's Visual-Meta concepts; `heading` skipped; `markedForms` → alt labels), `importConcepts(from: [LiquidDoc])`
  (every book), `importAuthorDocument(at:)`, `importLibrary(at:)` (another folder, union-merged), `skosData()`.
- **UI**: list with filter and a Deleted toggle; detail with term/definition (Save Definition), kind, sense,
  other names, Appears in (Open resolves the stable id through `index.byID` else `openEPUBRecord`), related
  concepts, matches elsewhere (wikidata/ccs/orcid/doi/url with URL built), links, history, concept id; toolbar
  New Concept, Import menu, Export SKOS…, Reload. Settings ▸ **Concepts** (`ConceptsSettingsView`): the folder,
  Choose Folder…, "Use Author's iCloud Library…" (the open panel starts at
  `~/Library/Mobile Documents/iCloud~com~liquid~Author/Concepts`; access is user-granted, no entitlement),
  Use the App's Own Folder, Reload.
- **Woven into the rest** (later on 23 Oct 2026): a draft's concepts are written into its `.liquid`
  package's `Contents/glossary.json` in Author's `GlossaryEntry` shape (`LiquidRichText.glossaryEntries` —
  concept entries replaced, Author's `section`/citation entries kept) and read back from it
  (`concepts(fromGlossaryEntries:)`; the glossary is the record, the Origami JSON carries no concepts);
  **Define Concept…** is a built-in context action on any selection, reading or writing
  (`AppModel.requestConceptDefinition` → `DefineConceptSheet` → `defineConcept`, which writes the library
  with the document as an occurrence and, for an open draft, into `DraftEditor.concepts`);
  `DraftEditor.buildDocument` adds every library concept whose term or other name the text uses as whole
  words (`documentConcepts(mentionedIn:)` — Author's rule), so the EPUB's `concepts[]` and `<dfn>` carry
  them; `mergedLibraryConcepts` takes the library's definition and kind by term (cache keyed on
  `conceptLibrary.revision`); `addConcept`/`removeConcept` set the library's `tracked` flag and
  `syncTrackedConceptsFromLibrary` brings flags made elsewhere into Tracked Concepts.
- **Author's side** (`author_mac_forxcode`, same day): `Concept` decodes tolerantly (an unknown event is
  skipped, not fatal); `ConceptExtension.swift` + `ConceptStore` read/write `extensions/<id>.json` and
  `library.json`; `ConceptLibrary` exposes `extensionRecord`, `alternativeNames`, `occurrences`,
  `recordOccurrence`, `setFlag`; both `GlossaryEntry`s gain `conceptID`/`versionID` (set by the adapters
  after `share`, by entry id then term), the Mac init assigns `citationIdentifiers`, Core gains `lens` and
  a copy that keeps every field; Mac and iOS entitlements add `iCloud.com.liquid.Author`.
- **Layouts and the Liquid app** (later on 23 Oct 2026): `ConceptLayout` (`space {id, name, kind, app}`,
  `positions [{id, x, y, z?}]`, `connections [{from, to}]`) with `ConceptLibraryStore.layouts()`,
  `layout(space:)` and `write(_ layout:)` — the newest write of a space wins. `ConceptLibrary.swift` is
  copied verbatim into the Liquid Information app (`~/Documents/Liquid Information/Models/`), which reads the
  same folder from Author's iCloud container, shows the library as a structure in space and writes its
  positions back as `layouts/<structure uuid>.json` (`kind: liquid`). Keep the two copies in step.
- **Portable equivalents**: the folder is the API. Any platform reads/writes the JSON; file coordination and
  version conflicts are Apple details with no effect on the format.

---

## 5. visionOS note (visionOS only)

These files are in `Origami Text macOS/`, but each is wrapped in `#if os(visionOS)`, so they compile to nothing on the Mac. A Mac-only rebuild can skip this section.

**`OrigamiVision.swift`** (around 7500 lines) is the visionOS app (`OrigamiVisionApp`, state in `VisionModel`). Its scenes:

- windows: `library`, `documents`, `lineage`, `settings`, `graphdata`, `reader` (per docID), `figure`, `context`;
- volumes: `space`, `concepts`, `authors`, `weave`, `bots`, `zz`;
- one mixed **immersive space**, `arms`, which hosts `EPUBMapView`. It opens at launch so the arm menus are always present. Leaving the app (the Digital Crown, or the Mac's virtual display) closes it, and visionOS restores only the windows on return. So `EPUBMapView` sets `VisionModel.roomIsOpen` in its `onAppear`/`onDisappear`, and the toolbar window (`volume-toolbar`, the one that comes back) carries `ReopensRoom`: on `.task` and whenever `scenePhase` becomes `.active` it calls `VisionModel.openRoom(with:)`, which opens `arms` unless it is standing or already being opened (`roomOpening`). The Library window's launch `.task` goes through the same function (1 Dec 2026, Frode).

The reader pulls 3D figures off the page: drag 40 pt (`pullThreshold`), or double-tap. This follows ORIGAMI-3D-MODELS-PLAN.md and Profile §6.9. The reader also offers read aloud, the Context panel and a summary (task 29).

**`EPUBMapView.swift`, the hallway.** The venue Map as a room, built on `NodeImmersiveView`.

- **Article wall:** `wallColumns = max(1, Int(sqrt(n·7)/2))`, the same as the Mac seed. Card size is 0.116 × 0.045 m × 1.15, with a 0.05 m gap. The wall top is clamped between 1.55 and 2.15 m. Article z is set by publication year.
- **Citation walls:** selecting an article raises a wall of its references at origin (0, 1.95, −1.6); depth runs from 0.4 to 12 m by year. Selecting a cited work raises its own references, up to 48.
- **Other elements:** a concept "galaxy" (radius 1.9 m), a topic-magnet row (the same `MapTopics.names`), floor timelines and Sankey walls from Time Flows, spatial notes, and 3D models.
- **Arrangements:** Wall, Magnetic Center, Islands, Orbits and Neighborhoods. Spine falls back to Magnetic Center.
- **Pile gestures:**
  - drop a card below y 0.15 m → Set Aside;
  - lift it above 2.0 m → Pin;
  - lift a set-aside card to 0.9–2.0 m → Put Back.
- **Fist grab** carries the space: the hand closes within 0.055 m and re-opens beyond 0.075 m; the pose must be held 0.2 s; the carry is accelerated (10 Nov 2026; a fixed 2.5 before): the hand's speed, smoothed 70/30 each frame, sets the gear — 0.6 below 0.08 m/s, 3.5 above 0.7 m/s, smoothstep between — so a slow hand places the room finely and a fast sweep carries it far.
  - **Choosing what it carries** (`FistChooser`, 10 Oct 2026, experimental): when the fist takes hold, three chits (Everything · Documents · Citations, `FistCarry`) stand 9 cm above the palm, 12 cm apart, turned to the head, fixed where the fist closed. Nothing moves until the other hand touches one; a fist that travels 10 cm (ungeared) without a choice carries Everything, as before. The chits go once chosen or when the fist opens.
  - **Documents** moves the journal's article cards only (`documentsShift`, added to their seed). **Citations** moves everything else — cited and deep cards, concepts, notes — with the time corridor: it adds to `spaceShift`, which the Timeflows, floor history and decade lines stand on, and subtracts the same from `documentsShift`, so the documents stay put.
  - **Time keeps its order** (`FistDepthLimit`): citations always stand at least `Transpoint.behind` (5 cm) behind the deepest paper. As the fist closes, the room measures the nearest citation (the raised cards and the corridor's near plane, `citedSpace.z(agePlace: 0) + spaceShift.z`) and the deepest paper. Carrying Citations forward, or Documents back, stops at that gap; a pair already too close may only part. The fist's `move` returns the step actually taken, so the commit matches what was seen.
- **Toolbar Sculptures and Shapes** (8 Nov 2026): **Sculptures** holds the room's forms (Hallway, and the papers gathered by meaning, theme, concept, author or people; one is ticked; any whose data is missing is dimmed, never hidden). **Shapes** holds only how each paper is drawn (`VisionModel.CardLook`, key `"visionCardLook"`): Cards, Color Spheres, Color Titles, Blobs, Covers, Fast, Solid Spheres.
  - **Fast** draws a standing paper with no live SwiftUI attachment at all: two unlit planes, back to back, rounded 5 pt × crisp, with the face (`fastFace`: white semibold title on #292929, a 2 pt strip of its colours along the foot, a white edge when chosen) rendered once by `ImageRenderer` into a texture cached by title, colours, chosen and size (`FastPlates`). Plates show plain dark until the texture arrives. Opened, the paper is its full card.
- **Drop to Relate** (8 Nov 2026): when a single paper is dropped so that its face overlaps another standing paper's by more than 35 % of their summed sizes on each axis (and within 8 cm in depth), it springs 15 cm back away from the other (`relateBounce`, gliding over `NodeGlide`'s 0.5 s). A white line (`FadingLine`, 1.6 × thick) joins the two centres and pulses (opacity 0.35–1 at 1.1 Hz) while `OrigamiLLM.respond` (content-transforming, streamed) reads both papers' titles, authors, stamps and abstracts (key or first sentence standing in), plus how many works both cite. It is asked for two to four plain sentences: what they share, where they differ, and what reading them together offers. The answer streams into a billboarded glass panel 17 cm above the line's middle (440 pt at 0.6 scale) with the model's name; a pinch on the panel puts the line and panel away. One relation at a time; both follow the cards each frame (`RelateLines`, a `MapLineLayer`). Dropping the same paper on the same partner again removes the relation (`RelateLines.joins`); the paper still springs back.
- **Taps** (9 Nov 2026): one tap chooses or lets go. Two taps open a closed paper or citation (choosing it) and fold an open one (keeping it chosen), judged by the card's state before the pair's first tap (`CardSizes.lastTap`, within 1 s) — the first tap of a double has already toggled the choice, and the gesture hands over a stale copy of the item, so `setOpen` always reads the card from `items`.
- **Labels** (keywords, Sculpture group names, topics, concepts) wear a faint pane (white at 7 %, corner 12 pt × crisp) with 14 × 9 pt margins, so they are easier to aim at.
- **Clear Labels** (9 Nov 2026): beside Clear Lines in the colour strip and the colour key, and in the bar's Concepts menu as Clear Labels from the Room (dimmed when there is nothing to clear, never hidden): `VisionModel.clearSpaceLabels()` takes every colour marker (`chosenTagColors`, `tagDrops`) and every keyword or concept put into the open room (`spaceKeywords[venue]`) out of it, lines and all. Sculpture group names stay.
- **Solid Spheres** (9 Nov 2026) are rubber balls — an easter egg for Tom Haymes. Color Spheres made hard (roughness 0.12, full clearcoat, 8 % larger), each ball on a pivot (`SolidBallComponent`). Taken by the hand, one leaves its slot free in every axis (a `LiftedCard` that sticks to nothing; its ghost holds the slot, Put Back returns it); while carried it cannot be pushed into a detected surface (`RoomSurfaces.blocking`, 4 cm). Let go, `RubberBalls` flies it: release velocity from the hand's last 0.12 s of drag samples (none if the hand had stopped for 0.1 s; capped at 9 m/s), plus a 0.9 m/s pop off a wall it was pressed into. Each frame is split into ≤ 4 ms steps: gravity 9.81, air drag 4 %/s, collision with every plane `RoomSurfaces.surfaces()` reports (re-read twice a second; within extent, approached from the room's side) and with the floor (`RubberBalls.floorHeight`, surest first: the lowest plane ARKit classified `.floor`; else a RealityKit floor `AnchorEntity` (`.plane(.horizontal, classification: .floor)`, trusted between −1 and 0.6 m); else the lowest upward plane under 0.3 m that is not a seat or table; else y 0). The ball's radius is measured from its drawn bounds at launch. A bounce keeps 78 % of the speed into the surface and 86 % along it; on an upward surface a strike under 0.35 m/s becomes a roll, slowing at 0.8 m/s², and a ball rolling off a table's edge drops. The pivot squashes along the struck normal (up to 32 %, spring k 900, damping 22) and the ball turns as it rolls. Taken again in flight it is caught. Still for 0.25 s on a surface (or after 20 s), its node's place is kept (`onRest` → `keepPlacements`).
- **Gather keeps its card still** (9 Nov 2026): an open card's forward step (`openLift`, which clears nearby cards) ignores the cards its own Gather drew in, so the card the Gather was chosen on stays where it stood.
- **Folding the bar** (9 Nov 2026; the `<` removed 15 Nov 2026): the bar has no fold button of its own any more — the arm's Hide Toolbar chit (below) shows and hides it. A bar folded before then (`VisionModel.toolbarCollapsed`, key `"visionToolbarCollapsed"`) still shows a `>` alone on the window's own glass, and tapping it opens the bar; nothing sets it to folded again. One arm chit stands while the map's other chips are off (`armChipsWorn = false`): **Hide Toolbar / Show Toolbar** (`toolbarChipID`), on top of the left forearm (`toolbarChipUnderside = false`; Settings ▸ Swap Arms moves it to the right). It closes the bar's window and reopens it (`VisionModel.toolbarHidden`, per session, honoured by `syncVolumeBar`). Its name follows the bar actually in view, not the flag (5 Dec 2026, Frode: it said Show Toolbar with the bar standing): the `volume-toolbar` window's root sets `VisionModel.toolbarOnScreen` on appear and clears it on disappear, `nameToolbarChip()` reads Hide Toolbar while it stands and Show Toolbar while not (on install, on every change of `toolbarOnScreen`, and wherever the bar is hidden or restored), and a pinch sets `toolbarHidden = toolbarOnScreen` — so a bar closed by its window's own control comes back on Show.
- **Retro is the room's** (9 Nov 2026): the Layout menu's Retro palette now reaches every card's words, not only the papers': labels (in the palette's text colour, its line colour while chosen), citations, concepts, notes, snippets, set-aside slips, ghosts, colour markers' type, the titles and bylines under spheres, Color Titles' type and Fast's baked title (its cache keyed by palette). All monospaced, via `roomFont`, `bodyFont` and `roomInk`; every item carries `retro`, so a palette change rebuilds them all.
- **The colour strip's foot** is 34 pt deep (12 pt above), so a swatch slipped a little downward stays on the bar rather than being drawn out into the room.
- **Close In** (9 Nov 2026), first in the bar's Layout menu: every standing node (not ghosts, asides, snippets, or cards stuck to a surface) moves a tenth of the way (`closeInStep` 0.9; a fifth before the evening of 9 Nov) toward the nodes' middle in x and y, keeping its own z (its year's plane); cards on the same plane (within 5 cm) that would then overlap are eased apart along the freer axis until a centimetre stands between their edges (`cardSizes.shown`). The room is not brought closer, unlike Compact. Glides (`NodeGlide`), then `applyWatchPositions3D`.
- **Fabien billboarding** (9 Nov 2026): no node turns to the reader by itself. While the hand is moving one (`constrainMovedNode` adds it to `MapCardTick.facingWhileMoved`, emptied when the drag ends) an open paper standing free, a lifted card, a label, a galaxy concept (yawed and tilted) or a snippet turns to the head each frame; let go, it keeps that angle (`heldFacing`). An open paper's kept angle ends when it closes (`openTurns`); a surface's pose outranks it. Opening no longer turns a paper, snippets lost their always-on `BillboardComponent`, and lifted cards, labels and galaxy concepts no longer follow the head. Still billboarded, as parts of a look rather than nodes: the titles and bylines under spheres, and the Drop to Relate panel.
- **Relative Size on Cards** (9 Nov 2026): a paper's length share (0–1) sets its overall scale, `lengthScale` = 0.8 + 0.65·√share (was 0.75 + 0.75·√share), and, on the Cards look only, a width of its own, `lengthWidth` = 0.9 + 0.45·√share (`EPUBMapItem.widthScale`, multiplying `nodeMaxWidth`; the face fills it with a `minWidth`). Long papers' extra height (`lengthRise`, 9 pt) falls to 35 % while the width carries the length. The longest card stands about 1.96× as wide as an even one; the shortest about 0.72×. Turning Relative Size on or off rebuilds Cards (the width changes their layout); the other looks still ease in place.
- **Widen and Widen Depth** (9 Nov 2026), after Close In in the Layout menu. **Widen** spreads the same nodes as Close In (citations excepted) 12 % further apart (`widenStep` 1.12; 25 % before the evening of 9 Nov) in x and y about their middle and 12 % deeper behind the nearest node's z (order kept), through `applyWatchPositions3D` (which frees the room from time, as every arrangement does), then deepens the citations' corridor by the same factor (`nudgeCitedDepth`, its own small step; the two-hand pinch keeps ×2.8). **Widen Depth** keeps time: while the room is time-bound it multiplies `depthStretch` (`@AppStorage("mapDepthStretch")`, ≤ 4) by 1.12, which sets every paper plane's depth as −1.2 + (depth + 1.2)·stretch in `journalItems` (`stretchedDepth`), so the years or volumes stand further apart and the nearest stays put; in a time-free room it spreads the papers' own z instead. Either way the corridor deepens by the same factor. **Close In Depth** (9 Nov 2026) is Widen Depth reversed: the stretch × 0.9 (never below 0.2), a time-free room's papers' z drawn 10 % toward the nearest, and the corridor × 0.9 (`nudgeCitedDepth`, which one press past its shallowest lays the citations flat). Sculptures ▸ Hallway resets the stretch to 1.
- **Exhibition and Connect to Ground** (9 Nov 2026, as in Knowledge Space). **Sculptures ▸ Exhibition** (`RoomShape.exhibition`, always available) stands every paper of `shapeTargets()`, oldest first (`watchDate`, then title), in rings round the reader's place (`spaceShift + documentsShift`): the first 1.5 m out at 1.0 m high centred straight ahead (−z), each further ring 0.9 m out and 12 cm higher, places 45 cm apart, odd rings offset half a place. Through `applyWatchPositions3D` (heights 0.6–2.6), so the room is freed from time. On every rebuild `stageExhibition` marks those papers `isExhibited` — the card face reads them open (full title, every author, stamp, named colours, abstract; `wearsLook` false, so they stand as cards in any look) without selecting them, so selection, citations and `openLift` are untouched — and holds each one's turn in `MapCardTick.heldFacing`: yaw to the reader, then `exhibitTilt` (−45° about x, top edge away). Carried, an exhibit turns to the reader keeping its lean (`MapCardTick.leaning`). Chosen with one tap, an exhibit wears its star menu at once, as an open paper does (10 Nov 2026). Leaving the Exhibition lets the turns go. **Sculptures ▸ Connect to Ground** (after a divider; ticked and dimmed in the Exhibition, which always has them) toggles `StoredShape.grounded` for the room, kept with its Sculpture across Sculptures and launches. Either way `MapCardTick.standColours` asks a stand per standing paper — a pole (r 3.5 mm, `MapCardTick.poleRadius`; 8 mm before 9 Nov) and a foot (r 6 cm, 4 mm thick) in the paper's first colour, grey without one, under a `map.stands` root at the world origin. The tick keeps each straight down to the floor (y 0) every frame: from 1 cm behind the card's middle in the Exhibition, else from the middle of its lower edge (`visualBounds`, measured every 45 frames). A stand hides with its card. In the Exhibition the foot is a 4.5 cm-radius disc (`MapCardTick.fadingBase`) in the stand's colour, solid at its middle and fading to nothing at its rim (one shared radial-alpha texture, unlit, not writing depth). **Sculptures ▸ Connect to Ceiling** (9 Nov 2026, after Connect to Ground; the two exclusive) toggles `StoredShape.ceiling`: the same pole, but with no foot or plate, runs from the card's upper edge (from 1 cm behind its middle in the Exhibition, where it replaces the stands, and Ground is then unticked) up to the ceiling: `RoomSurfaces.ceilingHeight()`, the lowest plane classified `.ceiling` between 1.9 and 6 m, else 2.6 m (`MapCardTick.usualCeiling`). `MapCardTick.hangsFromCeiling` rebuilds the stands when it turns.
- **Touch for the authors** (9 Nov 2026, an experiment): a Color Sphere's or Color Title's hidden byline (`LookBylineComponent`) no longer shows when the head faces the node; it shows when an index fingertip touches it. `MapCardTick` follows both index fingertips with hand anchors (`.joint(for: .indexFingerTip)`, a lost hand's anchor ignored as in `FistGrab`). A tip within 30 cm of a node's middle, then within 1.5 cm of its world `visualBounds`, shows that node's authors, which stay four seconds after the finger leaves. Cards wear their authors on the face, as before.
- **Unfold** (9 Nov 2026): on an open paper's star menu, Unfold takes Transpoint's place (Transpoint stays on the reading's title bar). It reads the card (`readCard`), as the two-hand spread does, and both now unfold. Into Horizontal (the usual case): the panel starts at the card at 0.36 scale and grows to its place (0.45 s ease-out) with only its first page standing, centred (`VisionReaderView.unfold`, flagged by `VisionModel.unfoldingDocIDs`); then each further page swings open from the previous page's edge (`rotation3DEffect` −88° → 0° about its leading edge, spring 0.38 s, 0.11 s apart, the first ten staged and the rest at once), the row sliding to keep the open pages centred. Into any other view: `ReaderPanels.open(…, unfoldingFrom:)` starts the panel at the card's place (`readingPlace`), scaled 0.24 and folded flat (y 0.03), moves it to its reading place opening to full width as a strip (y 0.05, 0.4 s ease-out), then unfolds it to full height (0.32 s ease-in-out). A bound volume still opens as its articles.
- **Dust connectors** (9 Nov 2026). *Summoning* (`TwoHandPinch`, eased the same night): the left hand pinches on a node (thumb to index joint under 2.5 cm, released past 4 cm; a tap is enough; the pinch point within the node's half-size plus 4 cm of its middle, `dustNode`, since 10 Nov), which becomes the connector's first end, then the right pinches between 0.25 and 2.5 s after the left's began, the right hand open (middle fingertip over 5.5 cm from the palm) and no fist (`FistGrab.anyFist`): dust appears at the right pinch already bound to the left's node, its faint thread trailing from it, and follows the right hand while that pinch is held; laid on another node it becomes the connector. A two-hand spread, whose pinches land together, never summons it. The left hand never carries nodes (10 Nov 2026): while it holds the pinch (alone, or begun after the right's — `TwoHandPinch.leftHandHolds`), `constrainMovedNode` keeps any node it takes at its start; its taps still choose and open, and dust and reading panels move with either hand. Each refusal prints a `Dust:` line to the console. *The dust* (`DustSeed`): a `ParticleEmitterComponent` core of 0.8 cm (260 motes/s, 1.2 mm, barely drifting at 1.5 mm/s, additive, white fading to warm) inside a 1.8 cm sphere of polished see-through metal (metallic 1, roughness 0.12, 38 % opaque; 10 Nov), with a 3.5 cm pinch target. It stays wherever the hand leaves it (no longer parked beside its node), the right hand's release laying it as a drop would (`TwoHandPinch.onRelease` → `dropDust`), breathing ±14 % at 2.6 rad/s, with a 5 cm pinch target. It is carried by the map's own drag; let go within 16 cm of a node (`dropDust`) it binds to it and waits 10 cm above, following it, a faint `Lightning` thread from the node; laid on a second node it becomes a connector, and the Connection window opens. A double tap on loose dust lets it go; a change of room dissolves it. *The connector* (`VisionModel.NodeConnector`: venue, from/to ids and titles, note, kind, readFirst, weight; UserDefaults `visionNodeConnectors`) stands as `ConnectorSpindles` (made still on 10 Nov — no animation once made): a plain white line (unlit, 1.6 mm, 85 %) between the two nodes, trimmed to stop 6 mm outside each card's measured border (`cardSizes.shown`, as the room's other lines are), re-laid only when an end moves (`LineEnds`); a billboarded label (kind, note, "Read first: …", weight) above its middle; and a pinch target along it. *Double tap* the fire to open the **Connection** window (`VisionConnectorView`, window id `connector`): a text field for the relationship (spoken with the keyboard's microphone), Relationship (Supports, Extends, Contradicts, Answers, Asks the Same, Example Of, Background For, Builds On), Read First (either node, or Either), Matters (Essential, Useful, In Passing), Remove Connector, Done.
- **Lifted cards keep their pane** (10 Nov 2026): a card off its slot (an open paper carried off its plane, a Solid Sphere's or a blob's card) wears the same solid ground as one on the wall — before, both grounds skipped lifted cards, so it stood as words over its dark slab and read as greyed out.
- **Deselect chit** (30 Nov 2026, Frode): `deselectChipID`, worn on the left forearm beside Hide Toolbar at all times, calls `deselectEverything()`, the same as the bar's Select ▸ None.
- **Documents chit** (4 Dec 2026, Frode: "put Documents on the left arm again"): `documentsChipID` is worn after Deselect on top of the left forearm at all times. It opens the `library` window. Its old declaration under the right forearm is filtered out, so the id is never given twice.
- **Colour markers in glass tubes** (30 Nov 2026, Frode): a colour's marker in the room (`tagHubPrefix`, e.g. Knowledge & Scholarship) is no longer a dark rounded card. `colourHub` draws its words alone (the name in the colour, serif semibold, the count under it) on a clear face. `EPUBMapView.colourTube` stands a RealityKit glass tube behind them, like the chosen concept's `conceptGlass` but a cylinder lying along the words with flat ends: the colour mixed half with white, 26 % opaque, clear-coated, room-lit. Round it runs a square-ended outline in the colour, drawn 3 mm outside the glass, white and thicker while chosen.
- **Show Hidden** (30 Nov 2026, Frode; a toggle since 1 Dec 2026): the last item in Objects, after a divider (`eye`), and in the Concepts menu after Hide All Concepts. It toggles `VisionModel.showHidden` and leaves `hiddenConceptIDs` as it is. On, everything put away with Hide This stands again. Off (the default), none of it is seen at all: every room filter asks `isHiddenNow`, and `RoomFrames.isHiddenMember` (set each rebuild) stops `lay` from laying such a member or leaving its light grey shadow in a frame or panel. The Reveal All Concepts chit still empties the set.
- **Bounce** (4 Dec 2026, Frode: objects that "bounce a bit to sounds, hopefully music, about 2cm max vertically"; reworked 5 Dec 2026 to follow the beat, not the loudness — "the movement best looks like it fits music, not just accurate movement"): the foot of Objects, after a divider (`music.note`). It toggles `VisionModel.bounce`, which is per session and off at every launch, so the microphone is never asked for at startup. `RoomBounce` (`Origami Text Vision/RoomBounce.swift`) asks for record permission and sets the session to `.playAndRecord` with `.mixWithOthers`. Refused or no microphone, the toggle turns itself off. Refused (`onRefused`, Frode: a refusal is often a wrong tap), `VisionModel.bounceMicRefused` raises an alert on the Objects menu, "Bounce Needs the Microphone", offering **Open Settings** (`UIApplication.openSettingsURLString`) and **Not Now**; choosing Bounce again asks again.
  - **Onsets** (audio thread, `OnsetAnalyzer`): the `AVAudioEngine` input tap, built in a nonisolated function, times each block by its host time less `AVAudioSession.inputLatency` (so a beat is placed where it was played however late the block arrives) and keeps samples running across blocks (a gap over 50 ms restarts). Windows of 1024 samples every 512 (Hann, `vDSP.FFT` radix-2) give log magnitudes `log1p(1000 · 2/N · |X|)`; spectral flux is the sum of each bin's rise over the previous window, per bin, in three bands: kick 40–150 Hz, snare 150 Hz–4 kHz, hi-hat 5–16 kHz. Each frame (time = window's middle, flux, RMS) goes into a locked array the main actor drains each scene update (capped at 600).
  - **Beat clock** (`BeatTracker`, after Adam Stark's BTrack): each band is divided by its own 3 s mean; strength 0…1 = (normal − 1)/(peak − 1), peak decaying 20 %/s, floor 2; the last 1.5 s of strengths are kept. Combined = 1.5 kick + snare + 0.5 hat, six seconds kept. An onset is the middle of three frames above max(1.5 × 0.25 s run, 4.5), 100 ms apart at least. Every quarter second (once 4 s are heard) the mean-removed combined signal's autocorrelation is scored at lags of 60–180 BPM as w × (acf(L) + 0.5 acf(2L)), w a Gaussian in octaves around 120 BPM (σ 1); the best lag is refined by a parabola. Likeness = acf(best)/acf(0); sureness = (likeness − 0.22)/(0.45 − 0.22) clamped — measured on made sound, steady drums 0.75–1, irregular talk 0.05–0.2. The length is eased (85/15) when the new one is within 6 %, and changed only after holding four times running (anchored at the current tick). Phase: a comb at the beat's length is laid every way over the six seconds; the clock moves to the one landing on most onset strength when it is out by more than 15 % twice running (the first onset is often a hi-hat between beats). Each onset within 20 % of a tick nudges it a quarter of the way × strength. No onset for 2.5 s, or fewer than 4 in 3 s: not sure; 8 s: forgotten. Checked with a snippet on synthetic drums at 75/96/120/140 BPM: right tempo, ticks within 5 ms after 8 s.
  - **The hop**: the clock is read 40 ms ahead (headset frames, sound's travel). Each paper's height = 2 cm × strength (0.7–1.0 by its id's hash — never lateness) × [sure × hit × accent × 4φ(1 − φ) + (1 − sure) × 0.35 × sway]: a gravity arc leaving the ground on the beat and landing on the next, so the contact falls on the beat. `sure` eases toward the clock's sureness at 1.5/s. Hit: at each new beat the bands' amplitudes start at 0.6 × the last beat's and, during the first 35 % of the flight, rise to the strongest strength heard from 12 % of a beat before the tick to 30 % after — loudness sets the height, never the timing; hits off the beat are not followed. Accent: each beat's kick is added to its place in a four-beat bar (decaying 6 % a beat); the place with the most (over 1.25 × the mean) hops at 1, the others 0.75; no clear bar, all 0.85. Ripple: each paper's phase is later by up to 1/8 of a beat by its place across the room, left to right — one wave. Sway: (fast RMS (3 Hz) − 0.8 × slow (0.4 Hz)) / recent peak, smoothed to 3 Hz. The swell (up to 8 % × strength) is the contact's pulse exp(−t/80 ms) × hit × accent, or 0.3 × sway, applied as a ratio and reset when anything else sets the scale. Each paper's `card.body` is lifted straight up in the room, converted into the node's space and added to whatever position the body has; a body moved by anything else is taken as at home. It waits while `SpaceJelly` springs faces, and the spring takes its home without the hop (`restingOffset`); lines and stands follow through `faceShift`. Off, or when the room disappears, the tap stops and every body settles home.
  - **Bands by size** (4 Dec 2026, Frode: "larger objects react more to deep bass and smaller objects react more to high treble"): with Rel. Size on (`relativeScale` returns `cardSizes.targetScale` while `sizeByLength`), each card's w = its scale's place between the room's smallest and largest (0.5 if all equal), and its hit = w² × kick + (1 − w)² × hat + 2w(1 − w) × max(kick, snare). Off, every card takes max(kick, snare).
  - **Blobs bounce down, sprung** (4 Dec 2026, Frode): the cards whose subtree holds a `BlobComponent` pivot (walked up to its `EPUBNodeIDComponent`) are pulled down on the beat: target = −height × (sure × hit × accent × contact pulse, read 40 ms further ahead for the spring's lag) or the sway, reached by a spring per card (ω 20 rad/s, damping 0.28, semi-implicit Euler in slices of ω·h ≤ 0.15, clamped to ±3 cm, reset if not finite), overshooting above rest between beats. Off, the spring settles before the card is let go.
- **Icons in Sculptures and Objects** (30 Nov 2026, Frode): every item in the two toolbar menus is a `Toggle` with a `Label` and an SF Symbol, ticked while it stands. Sculptures use `VisionVolumeToolbar.sculptureIcon(id)`: Hallway `rectangle.stack`, Meaning `brain`, Themes `tag`, Concepts `lightbulb`, Authors `person.2`, People Mentioned `person.3`, Images `photo`, Constellation `sparkles`, Colour Cluster `paintpalette`, Weight `scalemass`, Landscape `mountain.2`, Citation Mountains `quote.opening`, Your Territory `map`, Fault Lines `bolt.horizontal`, Exhibition `building.columns`, Chandelier `light.cylindrical.ceiling`, Connect to Ground `arrow.down.to.line`, Connect to Ceiling `arrow.up.to.line`. Objects use `CardLook.icon`: Cards with Covers `rectangle.portrait`, Card with Author `person.crop.rectangle`, Color Spheres `circle.fill`, Sphere Simple `circle`, Color Titles `textformat`, Blobs `drop`, Covers `book.closed`, Fast `hare`, Solid Spheres `basketball`.
- **Chandelier** (27 Nov 2026, Author's knowledge chandelier brought to the Map). **Sculptures ▸ Chandelier** (`RoomShape.chandelier`, below Exhibition, always available) hangs every paper of `shapeTargets()` from the ceiling, as Author hangs a document's sections. The papers go in one ring, oldest first (`watchDate`, then title). The first paper is nearest the reader (+z from the middle) and the rest go on round to the right. The radius is `max(0.45, n × (columnPitch + 8 cm) / 2π)`. The ring's middle is `max(1.4, radius + 0.6)` m ahead along the head's flat forward, so the reader stands outside it. Papers hang 0.7 m below the ceiling: `RoomSurfaces.ceilingHeight()`, else 2.6 m, clamped to head + 0.5…1.6 m. Placement goes through `applyWatchPositions3D` (heights 0.6–2.9). In the Chandelier, `stageExhibition` turns `hangsFromCeiling` on whatever `StoredShape.ceiling` says. The Sculptures menu shows Connect to Ceiling ticked and dimmed there, and Connect to Ground unticked and dimmed. Concepts hang under at most `chandelierPapers` (8) papers at once, up to six each (`RoomChandelierConcepts`, in `ReadingChandelier.swift`). The chosen papers come first, then those nearest the reader's head (30 Nov 2026). Hanging them under all of a series' ~150 papers made about 900 live attachments, and read every article's document on the main thread, which brought the headset down. Papers not picked read nothing. They are chosen by `chandelierConcepts` and cached per paper: first the book's own `doc.concepts`, narrowed to the binding's `Article.concepts` ids when it lists any; then the reader's `definedConcepts`; else the keywords (piece, then series index). Each concept is a capsule (`ChandelierPendantLabel`, billboarded, 4.5 cm tall). Concepts sit round the paper's lower edge, 12 cm apart (none when there is one), their tops 18 cm or 27 cm below it, alternating. A 1.1 mm line runs from the edge to each one. The layer queries the cards each frame and re-hangs a paper's concepts only when the paper moves or its lower edge changes (measured every 45 frames). A tap opens a concept's definition. A hidden card hides its concepts, and leaving the Sculpture takes them down.
- **Sculptures within reach** (10 Nov 2026): while a Sculpture is placed (`runShape` sets `cardSizes.shaping`), `applyWatchPositions3D` passes its positions through `nearReader`: if even the nearest node stands more than 1.6 m from the reader across the floor (the head, else `spaceShift + documentsShift`), the whole of it slides toward them, along the line from its centre, until that node is 1.2 m away, heights and depth order kept; if it then still reaches past 6 m, its floor-plane offsets from the reader are scaled to fit, no node nearer than 1 m. The Exhibition (first ring 1.5 m) and the Hallway are untouched.
- **Arrange in Front** (11 Nov 2026): the last item in the bar's Layout menu, after a divider (`VolumeBarRequest.Action.arrangeInFront` → `arrangeInFront`). It works in the reader's head frame: along the flat forward, across it, and in height. With no head pose (the simulator), the reader stands at the origin looking down −z, with eyes at `CitedSpace.walkHeight`. Eye height is clamped to 1.2–1.8 m. *Measuring:* only the bulk counts — standing papers, labels and snippets, but not ghosts, lifted or label-stuck cards, or cited/citedDeep cards. Once there are 20 or more nodes, each axis's nearest and farthest twentieth are trimmed, so one stray can't pin the rest. *Carry:* `commitSpaceShift` moves the whole space (corridor and ghosts too) so the bulk's nearest is 1 m ahead, it is centred across the gaze, and its vertical midpoint sits at eye height. If nothing more is needed, time's planes are kept. *Fit:* any axis that still reaches beyond 3 m deep (1–4 m ahead), 3.6 m wide or 1.6 m tall (clamped 0.3–2.5 m) is scaled down on that axis alone. Every measured node is then clamped into that box, so strays and anything behind the reader come to its edge. Cards on one plane (within 5 cm in depth) that now overlap are eased apart, sideways or vertically, by up to 40 passes using `cardSizes.shown` plus 1 cm. Moved places go through `keepPlacements`, and the room is set time-free. *Undo View:* `watchUndoShift` holds the carry, `watchUndo` holds every place as it stood before, and `watchUndoTimeFree` holds the earlier time-free state. The room cannot rotate, so cards keep the way they face.
- **Close In Depth's step** (11 Nov 2026): `closeInDepthStep` 0.75 — a quarter nearer a press (`depthStretch`, or the papers' own depths when time-free) — where Close In keeps `closeInStep` 0.9; a tenth of the FoT '26 hallway's 30 cm gaps could not be seen.
- **Open cards at full contrast** (11 Nov 2026): an open card, chosen or not (an opened paper; an Exhibition card), wears the solid pane (`Color(white: 0.12)`, or the colour mosaic's darker 0.42 veil) and the opaque slab behind its face, and a Gather never dims it (`cardTick.dimmedIDs` skips `showsAbstract`/`isExhibited`). The white border stays selection's alone.
- **Folded papers rejoin their plane** (11 Nov 2026): while the room keeps to time (not `isTimeFree`) and the look is neither Blobs nor Solid Spheres, `reload()` lets go every lifted article that is not open, not being read and not resting on a surface: its `liftedCards` entry goes (and its ghost), its across/up place is kept and the plane reclaims its depth, so it moves only across its plane as every closed card does. `setOpen(…, false)` rebuilds at once for a lifted card. (An open paper carried off its plane is lifted with `sticks: false` in `onEndMoveNode`; before, it stayed lifted after folding and moved freely in z.)
- **Hallway by year** (11 Nov 2026): in the standard series hallway (`HallwayStyle.standard`), each volume's plane stands `hallwayYearGap` (1 m) further back for every year its `dateISO` is older than the newest volume's, with the newest at −1.2 m. Planes are worked out from the newest back, and a plane is never closer than `seriesPlaneGap` (0.9 m) behind the one in front, so a second volume of the same year, or one with no year, still stands apart. With no years at all, the planes fall back to 0.9 m by order. `depthStretch` (Widen Depth / Close In Depth) stretches it as before, and the Hallway Sculpture resets the stretch to 1. The FOT '26 hallways keep 30 cm between planes, by order.
- **Fist carry without jiggle** (11 Nov 2026): `FistGrab` carries from a smoothed palm (`smoothedPalm`, a One Euro filter per hand: cut-off `smoothMinCutoff` 1 Hz plus `smoothBeta` 10 Hz per m/s of the filtered speed, with the speed itself filtered at 1 Hz; reset when the palm is lost). The step, the speed-based gear and `lastPalm` all read it; the curl/pinch tests that decide a fist still read the raw joints. `SpaceJelly.damping` went from 0.3 to 0.55, so the cards' give still trails and catches up but no longer rings. Measured standalone at 90 Hz: a still hand's ±1.5 mm tremor goes from 1.5 mm to 0.09 mm per frame, a 0.5 m/s sweep lags 6.6 mm, and after a stop the room is within 1 mm in 33 ms.
- **No two cards in one space** (11 Nov 2026): `applyWatchPositions3D`, through which every Sculpture, Compact, Close In, Widen and the 3D arrangements place cards, first applies the room's bounds (x within ±5 m of `spaceShift`, the heights) and the 10 m reach (`withinMaxReach`, shared with `reload()`), then calls `separateCards`. That places the given cards one at a time from the top of the room down (y descending, then x, then id). A card whose place is free keeps it exactly. One that would overlap a card already standing (|Δz| < 4 cm, |Δx| and |Δy| under half the two `cardSizes.shown` sizes plus 2 cm) takes the nearest free spot: rings 1–60 in steps of its own size plus 2 cm, across and up and down, nearest first, within the heights. Its depth is never changed. Standing cards not being placed (excluding ghosts, set-aside cards and `shapeLabelPrefix` group names) are obstacles. Neighbours come from a 0.5 m grid hash. Tested standalone: 300 cards piled in three places gave no overlaps in 30 ms, and an untouched grid beside them stayed put. (Relaxing pairs apart was tried first and left 1,400 overlaps against the height bounds.)
- **10 m reach** (11 Nov 2026): in `reload()`, after every item has been built and before the lines are drawn, no card stands more than `maxReach` (10 m) across the floor from where the reader's head first stood (`cardSizes.readerOrigin`, taken once from the first `headPose()`; the world origin until then and in the simulator). A card beyond it is moved to the circle's edge along the line toward that first place, its height kept. Only the shown positions are clamped; a stored place (`placed`) stays where it was until something writes the card's place back.
- **The Select menu** (15 Nov 2026): the volume bar's Select All button is now a **Select** menu: *Select All* (`VolumeBarRequest.Action.selectAll`; selects the wall's articles as `toggleSelect(.documents)` does, dimmed while every one already is), *Deselect All* (`.deselectAll` → `deselectEverything`: every card of every kind let go, deep ranks retired, a concept's Focus lifted), and a *By Category* section with one item per category that is switched on (`model.tags.tags.filter(\.isOn)`), named with its count in the room (`roomTagCounts`; dimmed at 0, never hidden). Choosing one runs `.selectCategory(color)` → `selectCategory`: the wall's articles whose `tagColors` hold that colour, and only those, are selected and raised (`raisedArticleIDs`).
- **Re-Center** (15 Nov 2026, Frode): the last item in the bar's Layout menu, after Arrange in Front (`VolumeBarRequest.Action.reCenter` → `arrangeInFront(fit: false)`). It is Arrange in Front's first step alone. The whole space is carried (`commitSpaceShift`) so that the bulk's nearest stands 0.7 m ahead along the reader's gaze, centred across it, its middle at eye height. Nothing is drawn in, time's planes are kept, and Undo View gives back the carry.
- **Connect to Ground without feet** (15 Nov 2026, Frode): `syncStands` gives a ground stand its pole alone — the 6 cm foot disc is gone. The Exhibition (`standsFromMiddle`) keeps its fading base; ceiling lines stay the line alone.
- **The document's own concepts in the Concepts menu** (15 Nov 2026, Frode): the bar's Concepts menu used to list only the shared Defined Concepts library (`libraryTerms`), so a book's own glossary never showed on the headset. `VisionModel.reloadRoomConcepts()` gathers `roomTerms` (`LibraryTerm` now carries an optional `kind`) for the open room. For each distinct document (a bound volume once, through its volume id) it reads the unpacked book's own Visual-Meta (`OrigamiEPUBImporter.recordData(inUnpackedFolder:properties:"origami:visual-meta",fileName:"visual-meta.json")` → `concepts[]`: name, description, `tag` as the kind, `heading` skipped). It adds `LiquidDoc.concepts` and each article's `definedConcepts`, deduplicated by `ConceptTerm.normalise`, keeping the first non-empty definition and kind. The first version read only the loaded `LiquidDoc`, which on the headset did not carry an Author book's concepts, so the menu stood empty. The menu shows **In This Document** first, one submenu per kind (`roomConceptKinds`, titled by `conceptKindTitle`: Concepts, People, Artifacts, Locations, Institutions, Events, with counts; Other for kindless ones), then **From the Library**. Picking one puts it into the room as a label (`addSpaceKeyword`). It is re-read on every venue change (`.task(id: openJournalVenue)`) and by Refresh from the Library. **Select ▸ By Concept Kind** (`.selectConceptKind(kind)` → `selectConceptKind`) selects and raises the wall's articles whose title or text names any of the document's concepts of that kind (`roomArticleIDs(mentioningAnyOf:)`, case-insensitive substring, names of one letter skipped).
- **Quiet cards** (15 Nov 2026, Frode, the evening's settled form after several tries the same day): one pinch selects a card and another deselects it; deselecting folds an open card. A double pinch opens it to its preview (the abstract) or folds it, chosen either way (`handleTap`, unchanged). A chosen card that is still closed shows only the silver sphere (below). The open card has nothing above it (`starMenusShown = false` hides the verbs row, code kept) and nothing beside it: Connects, Gather and Show Only no longer stand at its sides (`relationMenu` is unused). Under it is one row (`pileVerbs`): **Gather ▾**, which unfolds `gatherList` beneath the row (the relation catalogue, the others, and each Both cite, each a `relationChoice` with `gather: true`; the lit one is named on the button as "Gather: …" and tinted, and the list is mirrored unseen above so the card stays centred); **Pin**; **Set Aside** (the "hide" verb); and **Concepts**, which toggles `conceptPillsFor` exactly as the closed card's silver sphere does. The pills ring the open card in the star's doubled points (ellipse gap/2 + 220 × 80, drawn with `scale: 2`; `pillStart` halved, so a pull out lands where it is let go), and the star's frame grows to hold them. Select Gathered joins the row while its Gather stands. Unfold left the row (the two-hand spread still reads the card), and the pictures strip is gone (`thumbnailStrip` unused).
- **A Gather keeps its card still** (15 Nov 2026, Frode): `RelationShown.anchor` records where the Gather's own card stood when Gather was chosen (`toggleRelation`, without a chosen card's `selectedStep`). `reload()` puts the card back there, before the star is drawn round it, so only the other cards move. The anchor travels with the space (`commitSpaceShift`, `commitDocumentsShift`), and a drag of the card itself resets it to where it is set down (`onEndMoveNode`). The code that moved the card was never found; the pin holds it either way.
- **The open reading has no title bar** (15 Nov 2026, Frode): `MapReaderPanel` no longer draws its header bar. That bar held Reading Desk, Transpoint, pose, title, To Read, Pin and Set Aside; `headerBar`, `poseIcon`, `poseHelp` and `isTranspoint` are gone from the panel. The panel sets `\.visionReadingInRoom` (a new `EnvironmentValues` entry beside `visionReadingHostGrows`), and `VisionReaderView.footBar` then shows two plain icons right of **References**, after a separator: the Reading Desk toggle (`doc` / `doc.on.doc`, setting `model.readingDeskDocID`) and the pose cycle (upright → tilted → flat, `model.panelPoses`, the same icons and help as before). The reader window does not set the flag, so its foot bar is unchanged. The panel's Transpoint, To Read, Pin and Set Aside buttons went with the bar: Pin and Put Aside are under the open card, but nothing on the headset starts Transpoint or To Read now (the "transpoint" card verb is handled but no card offers it).
- **The in-room reading's foot and handle** (15 Nov 2026, Frode, final form of the evening). The spatial close under the page, first a ✕ disc and then a "Fold" capsule, is gone. The grab bar (`ReaderHandleComponent`) is now an outline: an all-but-clear 10 cm × 8 mm plane (opacity 0.001, kept so the gaze lights it) carrying `ReaderHandleOutline`, a 136 × 11 pt white capsule outline at 75 %, 1.4 pt. It stands at y −0.305, 1.1 cm under the page instead of 2.6 cm. Inside the room (`visionReadingInRoom`) the reading is always Horizontal: `VisionReaderView.mode` reads Scrolling and Scroll as Horizontal, and `MapReaderPanel.isHorizontal` sizes for it. The foot bar drops Scrolling, Scroll and Horizontal and offers Focus · Outline · AI · References; a chosen view pinched again returns to Horizontal. A **Fold** button in an outline pill leads the bar, left of Focus. It calls `\.visionReadingFold`, the panel's `onClose` → `closeReader`, set by `MapReaderPanel`. The reader window outside the room keeps every view.
- **Silver sphere and concept pills** (15 Nov 2026, Frode): a chosen paper that is still closed, when it is the card wearing the verbs, shows Author's silver sphere under it (`conceptSphere`: `ChromeSphere(size: 22)` on a 28 pt dark disc, under a clear 34 pt circle that takes the pinch). It is laid out at the attachment's own size, not halved, because the chrome is real RealityKit sized in points; the anchor is the card's centre, 6 mm behind its face. Pinching the sphere (`conceptPillsFor`) rings the card with pills, one for each of the document's own concepts the paper's text mentions. `VisionModel.concepts(mentionedIn:)` reads the title, every paragraph and the article's `definedConcepts` against `roomTerms` (case-insensitive substring), cached per paper until the room's concepts change. The pills stand on an ellipse 110 pt beyond the card's sides and 40 pt beyond its top and foot, 14 on the first ring and up to 32 in all, the rest on a ring 1.45× wider. A pill can be pinched and pulled out into the room, as in Author (`DraggableConceptPill`: a `DragGesture(minimumDistance: 3, coordinateSpace: .immersiveSpace)` that offsets the pill in x, y and z while held). Let go more than 5 cm from where it stood, its concept stands in the room as a label at that spot: `dropConcept` writes `placed["keyword:" + term]` as the card's centre plus the pill's ring offset and the pull, converted to metres by `physicalMetrics`, y flipped, and 2 cm forward. A shorter pull springs back. A pinch alone puts the concept into the room at the keyword row (`addSpaceKeyword`). Pinching the sphere again, or letting the card go, puts the pills away. **Concepts as pills:** every concept or keyword label in the room (spatial labels other than Shape group names, colour markers and topic magnets) is drawn as `ConceptPill`, after Author's `LiquidConceptPill` but smaller (13 pt, 11 pt round a card): medium-weight white words on a 75 % dark grey capsule, its outline drawn inside the edge (`strokeBorder`, so the room does not crop it), with 2 pt of air round the pill, outlined in the concept's kind colour (`ConceptKind.defaultColour` via `VisionModel.conceptKindColour`; a faint white outline when the kind is unknown), and accent-filled and outlined while chosen.
- **Concept pills at rest, chosen, and thrown away** (15 Nov 2026, Frode). `EPUBMapView.isConceptPill` names them: a spatial label that is not a Shape group, a colour marker or a topic. *At rest* a pill is its outline alone (kind colour at 90 %, or white at 60 % when the kind is unknown), its ground white at 1 %. *Chosen* it is a glass pill (`glassBackgroundEffect(in: Capsule())`, the system's 3D glass) edged in its kind colour, or the accent. It also threads itself without being asked: `conceptEdges()` draws a line from a chosen pill to every paper using it (`labelMembers`) and to every other concept pill in the room sharing a paper with it, unless its Lines mode already draws them; the lines come and go with the selection (`conceptConnectionLines`, rebuilt on every concept tap). *Thrown to the floor* (let go below 15 cm, in `onEndMoveNode`, before the papers' set-aside rule), a keyword or library concept leaves the room (`removeKeyword`) and a concept of the row is hidden (`hideConcept`, back through Reveal All Concepts); its saved place is forgotten.
- **Double pinch opens; single pinch selects** (15 Nov 2026, Frode): `NodeImmersiveView` attached `.gesture(tapGesture())`, then `.gesture(doubleTapGesture())`, then `.gesture(tripleTapGesture())`. The single tap, attached first, took every pinch, so a double pinch arrived as two singles (select, then let go) and the card never opened. They are now one gesture, `doubleTapGesture().exclusively(before: tapGesture())`, as Author's `LiquidSurface` does: a single pinch counts only once it is clear no second is coming, which costs a short wait. The triple tap answered nothing and is gone. `handleTap(count: 2)` now reads whether the card is open from `abstractOpenIDs` alone; `cardSizes.lastTap` was for the single that used to arrive first. Owed back to Author's copy of NodeImmersiveView.
- **No sphere, no growth** (15 Nov 2026, late, Frode): a chosen closed paper shows nothing at all; its attachment is `EmptyView` again, and `conceptSphere` is unused. The open card's **Concepts** button is the way to the pills. Choosing no longer grows a card: `cardEntity`'s `grown` starts at 1.0 for every card. It was 1.2 for a chosen paper and 1.06 for other chosen cards. Only the document magnification and Relative Size still scale it. The chosen card's white border, and its centimetre step toward the reader (`selectedStep`), still show that it is chosen.
- **Show All / Hide All Concepts** (15 Nov 2026, Frode): two items at the top of the bar's Concepts menu, each dimmed while it would change nothing. They set `VisionModel.conceptsShown` (UserDefaults `visionConceptsShown`, on by default; a change bumps `volumeStamp`). While it is off, `shouldEnableNode` puts every concept pill (`isConceptPill`) out of the room, and `conceptEdges()` draws no automatic pill lines. Shape group names, colour markers and topic magnets are not pills and stay.
- **The open card's buttons at once** (15 Nov 2026, Frode): building `paperStar` used to call `starRelations(for:)` and `cardBar(for:)`, the room's dearest sweep (corpus relations, people and vocabulary, citation patterns), before the card's buttons could show. `syncCardBar()` paid the same sweep on every tap. Now the hidden verbs row is built only when `starMenusShown` (it is off), and `cardBar` works out relations only then. An open card's relations are worked out by `prepareRelations(for:)`: from `setOpen` and from the star's `.task(id:)`, 60 ms after the card is drawn. They are kept in `RelationCache`, a plain box keyed by venue plus item count, so filling it never rebuilds the room. `relationsReady` lights **Gather**, which is dimmed until then unless a Gather of its own is already lit. `paperStar` reads relations only from the cache.
- **A ghost calls its card home** (15 Nov 2026, Frode): a lifted card's ghost (`ghostItems`: the title's first line, serif, frameless, 35 % opacity, at the held home) used to answer nothing. Frode found one ("Sam Brooker") he could neither select nor move. `handleTap` now sends any pinch on a ghost to `putBack` of its card (the id after `ghost:`): the card returns to its slot and the ghost goes. A ghost still cannot be dragged.
- **Reading colours in the room** (15 Nov 2026, Frode): in the room (`inRoom`) the reading's foot-bar **Aa** is a button, not a Menu, since no presented menu opens on a room attachment. It unfolds `themeStrip`, a glass strip over the bar: A−, A+ and Reset for type size, then a row of swatches. The first is **Glass**, the room's own; then every `ReaderTheme` (High Contrast, Sepia, Grey, Gentle, Low Contrast, Warm, Warm Strong, Cool, Cool Strong, Cream, Soft Peach, the three tints, Black on Yellow, Night, Solarized), each its paper with "Aa" in its ink, the chosen one ringed in the accent. The choice is `@AppStorage("visionReadingTheme")` (empty = Glass). With a theme the reading takes that theme's light palette: its paper behind the page, or behind each Horizontal column with the columns' glass off; its ink as the foreground; the light colour scheme. A theme outranks the Reading Desk's Light/Dark paper. The reader window outside the room keeps its menu.
- **Layout ▸ Remove Ghosts** (15 Nov 2026, Frode): the last item in the bar's Layout menu, after Re-Center (`VolumeBarRequest.Action.removeGhosts` → `removeGhosts`). Every lifted card not stuck to a real surface goes back to its slot (`placed` = its held home, `liftedCards` cleared, saved, gliding), so every such ghost goes, as pinching each ghost does. A card resting on a wall or table keeps its place and its ghost.
- **Selection is the border alone** (15 Nov 2026, late, Frode, after "No sphere, no growth" still let cards change). Everything a chosen card used to show more of now waits for the card to be open (`isSelected && showsAbstract`): the article face's full title, every author and stamp, and its 0.42 / solid pane (`open` in `cardFace`); `nodeMaxWidth`'s tenth more width; the dropped `lengthRise`; the full title, byline, pane and five lines of a Color Title, a Cover and a Color Sphere; `lookByline`'s every name; the look byline's place in the face. `selectedStep` is 0 (was 1 cm toward the reader). A chosen card keeps its size, words and place, and gains only its white border, the ring on a sphere or the accent on a pill.
- **The open card's row close under it** (15 Nov 2026, late): `paperStar` and `closedPaperVerbs`/`conceptSphere` measured the card as `max(base × 1.2, shown)`, a leftover of the chosen card's growth, so the row stood well below the card. They now use the card as measured (`cardSizes.shown`, else `base`), and the star's gap is the card plus 4 doubled points in height (was 20). The star's column is `.fixedSize()`, and `gatherList` is `.fixedSize(horizontal: false, vertical: true)`: offered less height by the attachment, its rows had been drawn over one another.
- **A puff of smoke** (15 Nov 2026, Frode): a concept pill thrown to the floor goes up in a brief puff where it lands (`SmokePuffs`, installed beside the dust). It is a one-shot `ParticleEmitterComponent`: a 4 cm sphere, 900/s for 0.12 s, motes 1.8 cm growing ×2.6, rising at 12 cm/s with a little lift and damping, alpha-blended grey from 55 % to nothing over about 0.9 s. The emitter is removed after 1.6 s.
- **Connections only with a chosen end** (15 Nov 2026, Frode): `rebuildSpindles()` builds a reader's connector only while one of its two cards is chosen, or while it is the one just made or open in its window (`model.editingConnectorID`). It runs after every `reload()` (a `defer`) and every tap (`handleTap`'s `defer`), as well as when the connectors change. The selection is not watched by an `onChange` of its own: one more modifier on the room's chain broke the type-checker.
- **Theme strip and a full-width grabber** (16 Nov 2026, Frode): `themeStrip` no longer overlays the foot bar, where the panel cropped its top. `footBar` returns a `VStack`, the strip (when open) standing above the bar in room of its own. The strip ends with an **OK** button in an outline pill that closes it. The in-room reading's grab bar is one whole document wide: a task started in `ReaderPanels.open` measures the page attachment's width (`visualBounds`, relative to the panel root) twice a second while the reading stands. When it changes by more than 5 mm it regenerates the bar's plane (width × 8 mm), its collision (width + 4 cm) and `ReaderHandleOutline(width:)` (width × 1360 pt). Until measured the bar is 10 cm.
- **No squashed cards** (16 Nov 2026, Frode): a card opening to its preview unfolds from `holder.scale = (1, 0.06, 1)`. Any other move on the card mid-unfold, chiefly the engine's `NodeGlide`, which takes the card's current transform (fold and all) as its target, could cut that short and leave it flattened until opened again. The unfold's task now looks three times, at about 0.55, 1.0 and 1.5 s (past the 0.5 s glide window plus its 0.25 s grace). It squares any scale whose y or z differs from x by more than 0.01, and puts the body back at its `openLift`. Running glides are left alone, so a card is never stopped short of its place.
- **Review fixes before testing** (16 Nov 2026):
  - `askMac` passes the next address over only when the Mac answered: `ChatCompletionsClient.Reached`, set at the 200 header, replaces the elapsed-time test, so a dead first address no longer stops the alternates.
  - The engine's double tap now targets only nodes (`targetedToEntity(where: .has(ItemComponent<…>))`), so chips and handles keep their single taps at once; owed back to Author.
  - The in-room foot bar also carries Transpoint and To Read after the Desk and pose icons.
  - "Document Not Available" offers Fold in the room.
  - Deselect All, Select ▸ By Category and By Concept Kind let go of cards as a pinch does (`letGoOf`): open cards fold, their relation (Gather, Show Only) and concept pills go, and keyword modes end.
  - `prepareRelations` re-reads every open card when the room's key changes and drops a sweep begun under an older key.
- **A chosen concept in 3D glass** (16 Nov 2026, Frode): a chosen concept pill no longer wears the system's flat glass. `cardEntity` gives it `EPUBMapView.conceptGlass`, Author's `LiquidSurface.glassBody` recipe: a `generateBox` capsule as deep as it is tall (corner radius 0.98 × half its height, so the ends dome), sized to the pill's face less its 2-point breath each side. Its material is a `PhysicallyBasedMaterial`: roughness 0.06, clearcoat 1 at 0.02, specular 1, transparent at 42 %, its base white with 40 % of the concept's kind colour, lit fully by the room (`EnvironmentLightingConfigurationComponent` weight 1). Its front stands 0.8 mm behind the words. The pill's outline is not on the words: it stands inside the glass, halfway back. It is a `ViewAttachmentComponent` capsule outline (1.6 pt, kind colour or accent, sized to the glass plus 3 mm, so it stands 1.5 mm outside the glass all round and does not flicker against its surface) at the glass's centre, so only the words stand on the front. The glass is 22 % opaque since 16 Nov (was 42 %).
- **A card's concepts, joined; no group names** (16 Nov 2026, Frode): while a card's concepts ring it (`conceptPillsFor`, its **Concepts** button), `conceptEdges()` adds a line from the card to every concept pill already standing in the room that the card names (`model.concepts(mentionedIn:)`, matched by `ConceptTerm.normalise`). The Concepts button rebuilds the lines at once, and a pill pulled out of the ring is joined as it lands. Shape group labels (`shapeLabelPrefix`: an Authors, Themes, People or Weight group's name) stand away (`shouldEnableNode`) while `EPUBMapView.groupLabelsShown` is false, as it is since this date; the Shapes still arrange the papers by group.
- **Every open card has a preview** (16 Nov 2026, Frode): a card with no abstract and no gist (`cardAbstract`) opened to nothing but its buttons. It now takes the first seventy words of its running text, past headings (`model.document(id).body`), with "…" when cut. The result is kept per paper in `EPUBMapView.openings`, since a paper's text does not change. Keywords and Defined Concepts still follow as before.
- **Set aside behind the toolbar** (16 Nov 2026, Frode). The volume toolbar reports where it stands. `fullBar` uses `.onGeometryChange3D(for: VisionModel.ToolbarAnchor?)` with `proxy.transform(in: .immersiveSpace)`: the middle of its lower edge, its right, the way behind it (a point 100 pt back) and its width, converted to metres with `physicalMetrics` and y flipped (SwiftUI's y runs down). `VisionModel.noteToolbar` keeps it, bumping `volumeStamp` when it moves more than 3 cm and something is set aside. Set-aside articles, which have stood away since 15 Sep, now stand in the room again as faint slips (`isAside`), in an overlapping row behind the toolbar:
  - pitch up to 7 cm, within 85 % of the toolbar's width;
  - 5 cm behind it plus 4 mm per card;
  - their middles 1.2 cm (alternately 1.8 cm) below its lower edge, so their upper halves hide behind it and the rest shows;
  - each facing as the toolbar does (`cardTick.heldFacing`, cleared in `cardSizes.asideTurned` when a card comes back).
  A pinch on one brings it back to the wall (`toggleSetAside`). Until the toolbar has reported, set-aside cards stay away as before.
- **"Other" and Authors on the toolbar** (16 Nov 2026, Frode). The appendices-and-records zone reads **Other** on the headset's toolbar; `BoundVolume.Zone.title`, which the Mac shares, is unchanged. A new **Authors** word after the zones, full while on and pale while off, toggles `VisionModel.authorCardsShown` (UserDefaults `visionAuthorCardsShown`, off by default).
  - While it is on, `reload()` stands a card for every author of the standing papers. The id is `person:` + `OrigamiPortraits.key`; authors come from `paperAuthors`, ordered by most papers, in rows of up to ten, 15 cm apart, 20 cm above the wall's top and 2 cm in front of its nearest card.
  - Each card (`personCard`) shows the face from `model.portraitPaths` (else serif initials on grey) in a 40 pt circle, the name in serif, and "n papers", on the dark card pane, white-bordered when chosen.
  - They are labels for moving and snapping, but not concept pills (`isConceptPill` excludes them). Chosen, a card draws a line to each of that author's papers (`labelMembers`, `conceptEdges`).
- **Gather's list at the card's left** (16 Nov 2026, Frode): **Gather ▾** under an open card now unfolds `gatherList` to the card's left, top-aligned with it, with an unseen copy on the right so the card stays centred. Each copy is framed to the card's height (`alignment: .top`), so a list longer than the card runs on down past it without moving the card or the row beneath. While it is open the star's frame (`spread`) widens to the card plus a list and gap either side, and to the card's height plus 1000 doubled points each way, so the list is not cut off.
- **A quieter, clearer reading foot** (16 Nov 2026, Frode): the in-room reading's grab bar follows two thirds of the page's measured width (was all of it), and its outline is 40 % white (was 75 %). In the room the foot bar drops the margin (`sidebar.right`), read aloud (speaker and stop) and Contents (`list.bullet`); outside the room they stay. Its commands are near-white whatever the reading's colours: `RoomInk`, applied after the glass, sets the dark scheme (glass included) and the hierarchical styles white / 88 % / 70 %.
- **Contents back, for the room** (16 Nov 2026, Frode): the in-room foot bar's Contents (`list.bullet`, between the reading icons and Find) no longer opens the old popover. That needed a flowing page's scroll proxy, and the room reads Horizontal, so it would have stood dimmed. It unfolds `contentsStrip` above the bar: the reading's headings, indented by level, scrolling past 300 pt, with OK. Choosing one sets Horizontal and `jumpPage` to the page (`horizontalPages`) holding that heading; `horizontalView`, now inside a `ScrollViewReader` with each column `.id(index)`, scrolls it round. Opening Contents folds the themes strip, and the reverse.
- **Back to Horizontal from Focus** (16 Nov 2026, Frode): in the room a chosen view pinched again already returned to Horizontal. But out of Horizontal the panel stood 640 pt wide, and the room's foot bar (Fold, four views, the reading's icons, Contents, Find, Aa; about 730 pt) was squeezed, Focus down to "F…". `MapReaderPanel.panelWidth` is now 800 pt for the room's other views (921 with the margin, unchanged). `modeWord`'s words are `.fixedSize()`, and the bar's leading spacer is `Spacer(minLength: 0)`.
- **Round the open card; no masthead twice** (16 Nov 2026, Frode).
  - **Controls:** `paperStar` sets **Unfold** above the open card (`readButton` → "unfold"), **Gather ▾** at its left (`gatherButton`), its relations unfolding beneath it, **Concepts** at its right (`conceptsButton`), and **Pin · Set Aside** (plus Select Gathered while its Gather stands) below (`pileVerbs`).
  - **Spacing:** the side columns are one width each (`gatherListWidth` 320 + 24) and hang from the card's top edge, so the card keeps the middle; `starButtonGap` is 12 doubled points (about 4 mm).
  - **Gather's list:** 20 pt type and 320 wide (was 24 pt, 420). `RelationRow` rows are at least 44 tall (was 60).
  - **No masthead twice:** `VisionReaderView.readable(of:)` drops, from the first four paragraphs, those that are the document's title (letters only, or a long prefix of it) or a short line (under 160 characters) naming every author's surname. They stop at the first that is neither. The reading's own title and author above the text stay.
- **Gather as a "‹", Concepts halfway down** (16 Nov 2026, Frode): at an open card's left, halfway down its side, Gather is a "‹" alone, a "›" while open, with a help line naming any gathered relation. Its list, titled **Articles**, stands beside it, centred on the card and running past it both ways. Concepts stands halfway down the right side. Both side columns are `sideColumnWidth` (list + 24 + 6 + 60). The list opens and closes without animation (`withTransaction(disablesAnimations)` on the button, `.transaction { $0.animation = nil }` on the row); before, it slid up into place.
- **Transpoint off the reading's foot bar** (16 Nov 2026, Frode): the Transpoint icon (`point.3.connected.trianglepath.dotted`), restored that morning, is gone again. Nothing on the headset starts Transpoint now; `model.transpointDocID` and its room code remain. To Read stays.
- **Select ▸ Articles, Other, Authors** (16 Nov 2026, Frode): under Deselect All, after a divider, the bar's Select menu offers three families (`.selectFamily` → `selectFamily`). **Articles** is the wall's articles (`matchesSelectKind(.documents)`). **Other** is the volume's appendices-zone pieces, dimmed outside a volume's room. **Authors** is the author cards, the bar's Authors turned on and the room rebuilt first if they were away. That family is chosen alone (the rest let go as by hand, `letGoOf`). Chosen papers raise their citations (`raisedArticleIDs`), and chosen authors draw their lines to their papers.
- **A concept moves alone, wears nothing** (16 Nov 2026, Frode): a chosen concept pill shows no buttons beneath it (its attachment is `EmptyView`; the label verbs Gather, Lines, Focus, Remove and Hide no longer stand on pills). It keeps its automatic lines. Carried, it moves alone: `shouldCheckMoveAnotherNodes` is false for a concept pill, so neither the papers its label rule used to carry (`labelMembers` as riders) nor other chosen concepts go with it. Its lines follow it, since they are laid out from positions each frame.
- **Gather slides out from behind the card; Concepts a "›"** (16 Nov 2026, Frode): the open card's surround now holds its full space (`spread` whenever the card wears its controls), since growing it as Gather's list opened re-placed the whole surround and the list seemed to rise from below. The list now comes in with `.move(edge: .trailing)` plus opacity under a 0.25 s ease-out, sliding from the card's edge. The surround stands 6 mm behind the card's face, so it emerges from behind the card. It leaves by fading. The **Articles** title is centred. Concepts is a "›" alone, "‹" while its pills stand, with a help line.
- **An open reading's card stays away** (16 Nov 2026, Frode): `VisionReaderView.onDisappear` no longer takes the reading off `model.openDocIDs` in the room. The panel is remade for a new view, theme or pose (`remeasureOpenReadings`), and the old one disappears after its successor appears, which brought the card back into the room as a closed card while the reading stood open. In the room only `closeReader` (Fold, the two-hand pinch) takes it off, clearing `openDocCitations` too. A room just made (`readerPanels.install`) clears both lists, so a room closed with readings standing leaves no card away. The reader window outside the room still manages its own.
- **Outline is the whole outline** (16 Nov 2026, Frode): in the room, **Outline** shows `outlineView`: the title and byline, then every heading of the article at every level, in the reading's own heading type (`font(for:)`), indented 22 pt a level. Pinching one stores its id in `model.readerJump[docID]` and sets Horizontal. Horizontal's `.task` turns to the page holding it; the jump is read rather than taken, then cleared 1.2 s later, since the panel is remade on the change of view. The foot bar's Contents icon is gone in the room (`contentsStrip` is unused there).
- **Authors on the card, not among its concepts** (16 Nov 2026, Frode): `VisionModel.concepts(mentionedIn:)` leaves out any term whose `OrigamiPortraits.key` matches one of the paper's own authors (`record.authors` and `author`), so the "›" ring no longer lists them. Instead the open card's authors stand just above it, under Unfold, as person-coloured pills (`authorPills`: `DraggableConceptPill` at the star's doubled scale, `pillStart` just over the card's top edge). An unseen copy below keeps the card in the middle. Pulled out and let go, a name stands in the room as a concept (`dropConcept`); pinched, it goes in at the keyword row (`addSpaceKeyword`).
- **An open card's author names, pinchable; the card a fifth wider** (16 Nov 2026, Frode).
  - **Author pills gone:** the pills above an open card are removed. Each author name printed on the open card's face is now a handle instead.
  - **Marking the names:** the names are marked with `.anchorPreference(key: AuthorAnchors.self)`, both in the face row (`authorFaceRow`) and, without faces, in a per-name byline that wraps to a column when it will not fit.
  - **The handles:** the face attachment's `overlayPreferenceValue` lays an `AuthorNameHandle` over each name, outside the face's `allowsHitTesting(false)`. A pinch puts the name in at the keyword row. A pull (`DragGesture` in `.immersiveSpace`) shows a person-coloured pill following the hand; let go 5 cm or more away, `dropConcept` stands the name there as a concept, from the name's own place on the face (face points × face scale ÷ 1360).
  - **Hit area:** so the name receives the pinch, an open card's collision box is 4 mm deep and stands 1.5 mm behind its face (was 12 mm, centred on it).
  - **Width:** an open card is 1.32× (was 1.1×) of `nodeMaxWidth`.
- **One of each person** (16 Nov 2026, Frode): a concept that names someone whose face the Mac gathered (`model.portraitPaths[OrigamiPortraits.key(title)]`) is drawn as a concept pill with that face, a small circle before the name (`ConceptPill.picture`). This holds in the room, on the pills round a card and while one is pulled out. The bar's Authors builds no `person:` card for anyone already standing as a concept pill, so a person shows once, as a concept, wearing their picture.
- **Concepts take to walls** (16 Nov 2026, Frode): a concept pill still turns to the reader while carried. In `constrainMovedNode` it now snaps to a real wall from 30 cm (was the labels' 18 cm), as a colour marker does. Walls only: `surfacePose(…, wallsOnly: true)` and `RoomSurfaces.nearestPose(…, wallsOnly:)` pass over any plane whose normal is within about 30° of vertical (|n.y| > 0.85). The fallback is the room's one known wall, never the desk, so a concept never lands flat on a table or the floor, which is where it is thrown away. Stuck, it wears the wall's pose (`labelStuck`), facing out of it.
- **Layout ▸ Views ▸ Line** (16 Nov 2026, Frode): every article on the wall in one straight horizontal row (`WatchViewOption.line`, after Wall). The order is the wall's own (pinned first, then as the volume runs), at the wall's middle height (clamped to 1.2–1.6 m), centred where the wall stood, `columnPitch` apart (a card and 5 cm of air). Each keeps its depth, its year's plane in the Hallway (`applyWatchPositions`); Undo View gives it back. Nothing before it did this: Across and A–Z Across spread the cards across but keep each one's height, and Middle brings them to one height but keeps their x.
- **Put Back; pulled names land in front** (16 Nov 2026, Frode): Gather's list ends, after a divider, with **Put Back**, centred. It lets the card's Gather go (`relationShown = nil`, the drawn-in cards back to their places) and folds the list; dimmed while nothing is gathered. `dropConcept` now measures from where an open card stands, its node plus `openLift` (up to 25 cm forward), not from its place on the wall. Before, a name pulled off an open card landed behind the card and was never seen.
- **A pulled author name lands where it is let go** (16 Nov 2026, Frode): an author name pulled off an open card now stands, as that author's concept, at the hand's release point. `authorHandles` is given the card's holder entity and its `lift`, and the name's place on the face is turned into room metres with `holder.convert(position: start + (0, 0, lift + 0.003), to: nil)`. That counts the card's turn toward the reader, its lift and its size. The hand's travel (the drag's `translation3D`, y flipped) is added, and `placeConcept` writes it to `placed`. Before, the flat face offset was added to the node's position as if every card faced straight down −Z, so on a turned open card the concept landed off to one side of the hand.
  - **It always stands:** a concept pulled out goes into `pulledConceptIDs`, and `shouldEnableNode` keeps it standing whatever a Focus, a Gather's Show Only, the Reading Desk or Hide All Concepts would otherwise hide. The Concepts menu's Show All / Hide All clears the set (through `ArrangementRelease`). If the card was rebuilt while the hand pulled, so its holder is no longer in the scene, the drop falls back to `dropConcept`, measured from the card's node. Each drop logs an `AuthorPull:` line to the console.
- **One card for a person** (16 Nov 2026, Frode): there are no person pills. The bar's Authors cards (`person:` items) are concepts: `isConceptPill` no longer leaves them out, so they share the concepts' lines (a chosen card draws lines to their papers and to concepts sharing one), wall snapping, moving alone, Show/Hide All Concepts and the floor throw (`hideConcept`, which the Authors build now honours). Any other concept that `isPersonConcept` is drawn with `personCard` instead of a pill: it names a room author (`roomAuthorCounts`, kept by every rebuild whether Authors is on or off), someone with a gathered face (`portraitPaths`), or a concept filed as a person (`VisionModel.conceptIsPerson`). It wears the face, the name and "n papers", gets no glass capsule when chosen, and gathers the author's own papers (`labelMembers`). Select ▸ Authors chooses every person card. A name pulled off an open card is carried as that card (`pulledPersonCard`, scaled by `1.36 / crisp / faceScale` so it reads at room size inside the face), and on release it stands as the person's concept, which takes the place of the bar's card for them.
- **Authors governs every person card; a person's lines** (16 Nov 2026, Frode): with the bar's Authors off, `shouldEnableNode` stands no `isPersonConcept` card at all, a pulled-out one included (that check comes before `pulledConceptIDs`). For a person, `labelMembers` is what they wrote (room papers by `paperAuthors`, plus standing cited works whose byline names them: `byline` wants the surname as a word and the first initial starting another) together with every paper that mentions them (`keywordMatches` on the full name). So a chosen person card draws lines to all of those, and to every standing concept (other people included) that shares one of them.
- **Exhibition width; the card holds still for a pulled name** (16 Nov 2026, Frode): `nodeMaxWidth` gives an exhibited paper (`isExhibited`) the open card's 1.32×, as every Exhibition paper reads open. While an `AuthorNameHandle` is being pulled (`AuthorNameHandle.pulling`, set in its drag's `onChanged`, cleared in `onEnded` or on disappearing mid-pull), `constrainMovedNode` returns every node's `startPosition` first thing, so the pinch that takes the name no longer nudges the card under it.
- **A reading holds its angle; a shake squares it** (16 Nov 2026, Frode: "it can swivel too much"). A reading carried by its grab bar no longer turns to the reader as it goes; it keeps its angle. The hand is sampled as it carries (`ReaderPanels.carried`, the last 0.8 s). A shake squares the page (`square`): it faces the reader, turned to whichever of the room's four main directions points most toward them, at most once a second. A shake (`isShake`) is three turns of direction along the axis the hand ranged most, each after at least 1 cm, over 4 cm in all. Checked standalone: a three-cycle ±4 cm shake counts, a steady carry, a carry with tremor and one slow wave do not. The room's main axis (`roomAxis`) is the flattened normal of the largest wall `RoomSurfaces` has found, falling back to the space's own axes. The turn is set at once, since an eased move would fight the hand for the place, and any tilted or flat pose is kept.
- **Carry without turning: the left fist** (16 Nov 2026, Frode): while the left hand is held closed (`FistGrab.isLeftFist`, `hands[0].isFist`, set after `holdBefore` whether or not anything is carried), what the right hand carries keeps its angle. A reading dragged by its grab bar skips `readerPanels.turn(toward:)`. A node in `constrainMovedNode` (an open card standing free, a label, a concept, a snippet) is taken out of `cardTick.facingWhileMoved`, so it holds its last turn. Open the fist and the turning resumes with the next movement.
- **Endnotes above an open paper** (16 Nov 2026, Frode, a first try). A reading's endnotes are the paragraphs of the Notes section the import closes the body with (heading id `notes`; `VisionModel.endnotes(of:)`). In the room, the foot bar has **E** before Focus, dimmed for a paper with none. It toggles `endnoteShelves[docID].all`: every note stands above the page in `VisionEndnoteStrip`, a glass row of 300 pt cards, each the note's mark (`noteMark`) and its words, six lines at most, scrolling when there are more than four. The strip is its own attachment, passed to `ReaderPanels.open(... above:)`. The width loop keeps it 1.5 cm over the page's measured top edge, so the page and its handle row never move.
  - **Strip to text:** a card pinched lights (`focusEndnote`; pinched again, dark). Its mark in the words lights too (`markingNote`: accent background, white ink on the `origami-note` run that resolves to the note), and Horizontal turns to the mark's page (`markParagraphID`, on `focusFromStrip`).
  - **One frame each; a line to the mark** (16 Nov 2026, Frode, later): the strip has no glass of its own. Each note is a single frame: its own `glassBackgroundEffect`, accent-tinted while lit, and its edge. A lit note is joined to its source by a thin white line (a 1.2 mm cylinder, `ReaderPanels.layEndnoteLines`, every frame on the panels' update), from the foot of its card to the start of the paragraph holding its mark. The ends come from `VisionModel.endnoteGeometry` (`EndnoteLinkGeometry`, not observed). The card's frame is measured in the strip's own space (`VisionEndnoteStrip.space`) along with the strip's size, both in points at 1360 per metre and turned by the strip entity. The mark paragraph's frame is measured in the page's space (`FigureGeometry.pageSpace`), turned by the page's measured width and the reading root. `EndnoteShelf.markParagraph` (`VisionModel.markParagraph(of:in:)`) names the paragraph, and its frame is cleared whenever the lit note changes. A mark scrolled out of the page hides the line, so it follows the page as it scrolls, the strip as it is carried, and the reading as it moves or scales.
  - **Moving the notes** (16 Nov 2026, Frode): a grab bar along the strip's top edge (`ReaderStripHandleComponent`, the reading bar's outline at 8 cm, 1.2 cm over the strip, shown only while something stands in it). The room's drag carries the strip by it (`ReaderPanels.moveStrip`): the hand's travel, turned into the reading's own axes and scale, so the notes stay where they were put as the reading is moved or scaled. Once moved, the strip is no longer kept over the page (`stripMoved`); when it empties it goes back. It is measured by its own attachment alone (`visualBounds(recursive: false…)`), so the bar never counts itself.
  - **Text to strip:** a mark pinched in the room (`handle`) brings its note up if it is not standing (`spawnEndnote`; such a card has a × to put it back) and lights the pair. The strip scrolls to it. Outside the room a mark still opens `VisionEndnoteSheet`. Folding the reading clears its shelf.
- **Pictures above an open paper** (16 Nov 2026, Frode): in the room the foot bar has a picture icon before E (`photo`, `photo.fill` while shown), dimmed for a paper with none. It toggles `VisionModel.picturesShown`. Every picture the paper shows (`pictures(of:)`: image assets, SVG excepted, whose id its own paragraphs name) then stands in a glass row 180 pt high above the page, in `VisionEndnoteStrip` above the endnotes' row. Pinched, a picture opens in the figure window, sized to it. Folding the reading clears it. The words-name rule matters because an article of a bound volume carries the whole volume's assets.
- **YouTube in Origami Text** (16 Nov 2026, Frode, for presentations above all): on the headset a YouTube link pinched in a reading opens the video in a resizable window of its own, `youtube` (`WindowGroup(for: YouTubeVideo.self)`, 1280 × 720 by default), not Safari. The reader's `handle(_:doc:)` catches it. `YouTubeVideo(url:)` reads the id and start from watch?v=, youtu.be, /embed/, /shorts/, /live/ and /v/, on the www., m., music. and youtube-nocookie hosts, with t= or start= in seconds or as 1h2m3s; channel pages and other sites are not videos.
  - **The window** (`VisionYouTubeWindow`): a SwiftUI WebKit `WebView` on a `WebPage`. It loads a one-iframe page around the official youtube-nocookie embed player (autoplay, playsinline, the start time) with `baseURL` `https://www.youtube-nocookie.com/`, so the player has an origin; YouTube refuses to play a bare embed without one. An ornament under the window offers **YouTube Page**, which loads m.youtube.com/watch in the same window for a video its owner will not let play embedded (and **Player Only** to go back), and **Open in Safari**. Full screen from the player is allowed.
- **A wider media row; Pin and Set Aside in the reading's bar** (16 Nov 2026, Frode): the media row above an open paper is no longer held to 1600 pt. It is as wide as its tiles (`rowWidth(of:)`: each 180 pt high at its own shape, 200 for drawn tiles, 12 apart, 14 at either end), up to 7000 pt, where it scrolls. In the room's foot bar the To Read bookmark, left of Find, is replaced by **Pin** (`pin`/`pin.fill`, `togglePinned`) and **Set Aside** (`archivebox`/`archivebox.fill`, `toggleSetAside`) for this paper. To Read stays on the library's cards and the Mac.
- **Media, not only pictures** (16 Nov 2026, Frode): the picture icon's row shows `VisionModel.media(of:)` in the paper's own order. That is every picture its paragraphs name (`imageReference`, SVG excepted), every 3D object (`modelReference`, shown by its poster with a 3D badge), and every sound or film (`[▶ Play audio|video](origami-media:…)`, a waveform or play tile). Each piece is a tile 180 pt high. A picture opens the figure window. An object stands in the room by one released `ModelPull` a reach out (travel 260 pt); greyed while standing, pinched again it goes back (`modelReturn`). A sound or film opens the new `media` WindowGroup (`VisionMediaPlayer`, AVKit's `VideoPlayer`). `mediaURL` finds the file beside the document or in the book's unpacked folder. `origami-media` links pinched in the words now open there too; the headset had no way to open them before. The icon is dimmed only when a paper has no media at all.
- **Concepts under an open paper** (16 Nov 2026, Frode): the foot bar has **C** before E, dimmed only when the paper names no room concept and no model can be asked (`OrigamiLLM.shared.canRespond`). It toggles `VisionModel.conceptShelves[docID].shown`. `VisionConceptShelf` then stands under the page, its own attachment (`ReaderPanels.open(... below:)`), kept 3.5 cm under the page's foot, clear of Fold, the bar and Scale. It is a row of 260 pt cards: the concept in its kind's colour and its definition, five lines at most. It shows the room's concepts the paper names (`concepts(mentionedIn:)`). With none, a model reads up to 12 out of the paper (`produceConcepts`: `OrigamiLLM.shared.respond`, lines "Term — meaning", the first 12,000 characters); those cards are marked AI. A card pinched lights every use of the term in the words (`markingConcept`, yellow) and turns Horizontal to the first page using it. Folding the reading puts the shelf away; the model's concepts are kept for the session.
- **An article's own endnotes** (16 Nov 2026): a bound volume files every note under one Notes section at the end of its body, outside any article's slice. `BoundVolume.document(for:in:)` now appends the notes its slice marks (`notes(markedIn:from:)`, resolving `[note:id]` as the readers do: exact, after `#`, after `-`), in first-marked order, under its own `notes` heading. Articles' readings now end with their notes on every platform, and the headset's E finds them.
- **Faces that change are copied again** (16 Nov 2026, Frode: Mark Anderson stood as a football player, not his cartoon). `VisionModel.cachePortraits` once named each headset copy by the index's `sourceHash` alone. iCloud can bring the new `origami-portraits.json` before the new picture, so the old picture was copied under the new name and kept for good. Copies are now named `hash-size-date.png`, from the shared file's own size and modification date, so a picture arriving later is a new name. The file is read through `NSFileCoordinator`; a picture iCloud has not brought down is asked for (`startDownloadingUbiquitousItem`) and read on the next pass. Copies no face uses any more are removed. The change of naming re-reads every face once.
- **Just Added** (16 Nov 2026, Frode): the headset's library window (Documents) shows **JUST ADDED** under its tab header, above both Articles and Journals. It lists every record whose `openedAt` falls within the last ten minutes (`justAddedWindow`, 600 s), newest first, each a `VisionShelfRow` badged with its age ("now", "3 min"), in a list at most 230 pt high. `openedAt` is stamped `.now` when the headset imports a book, from Files or the community folder. A `TimelineView` looks again every 30 s, so each document leaves as it turns ten minutes old, and with none the section is not there at all.
- **Opening a journal** (1 Dec 2026, Frode): a tap on a row of the library window's Journals list sets `openingVenue`, so the row's count gives way to a small `ProgressView` (the other rows disabled). After 120 ms, so the spinner is drawn, it opens the volume, series or venue; it waits 100 ms more, which resumes only once the room has stood, then clears `openingVenue` and dismisses the window.
- **Horizontal toggles one page; Focus is the Focus view again** (16 Nov 2026, Frode, later). In the room, **Horizontal** pinched while Horizontal stands narrows the reading to a single page (`singlePage`): the panel is one column and its gutters wide (`columnWidth + gap * 2`), the pages swiped through one at a time (`.viewAligned`). Pinched again, every page stands side by side. The single page is kept as the reading's Scroll setting (`visionReaderMode` = scroll), which the room already reads as Horizontal, so the panel is measured again through `remeasureOpenReadings`. The word stands chosen only while every page shows. **Focus** enters the reading's Focus view again (one page or less, `focusIndex` 0) and empties the room with it (`readingDeskDocID`). Pinched again, Horizontal and the room come back; folding ends both. The view setting is shared, so it applies to every open reading, as the view words always have. Superseding the entry below.
- **Horizontal and Focus in the reading's bar** (16 Nov 2026, Frode): in the room the foot bar's first word is **Horizontal**, the room's usual view, chosen while it stands; it was the Focus reading view, which the room no longer offers. **Focus**, a word after References in the same style and in its place of the Reading Desk's doc icon, toggles `model.readingDeskDocID`. The room is emptied but for this reading: every card, line, Timeflow and other reading (`readerPanels.hideAll(except:)`), now also every frame (`RoomFrames.shared.root.isEnabled`), the frames' cards and the colour markers. A panel asked for during Focus still appears: New Panel, a kind, Show or Bring Here call `RoomFrames.standInFocus`, which turns the frames' root back on (30 Nov 2026). Opening a reading had become Focus, so panels made then were never seen. Lifted snippets stay. Pinched again it ends; folding the reading (`closeReader`) ends it too.
- **A wider Horizontal reading** (16 Nov 2026, Frode): `VisionReaderView.panelWidthCeiling` is now 7600 pt (was 3900): about 13 columns of 560 pt side by side, up from about 6, before the rest walks by swipe. The headset's GPU draws textures up to 16384 px, so this leaves a margin at twice the points. If a long reading's body goes missing on the device, this is the figure to lower. The grab bar, two thirds of the page's width, is now capped at 0.5 m in the room (`ReaderPanels.barLongest`, first 1 m, divided by the reading's scale), and Fold and Scale stay at its ends.
- **Fold and Scale in words** (16 Nov 2026, Frode: "sometimes icons are not what we need"): the reading's handle-row buttons are now word pills, not circles. Each is an all-but-clear 4.4 × 1.6 cm pill (`buttonWidth`, `buttonHeight`) with a 1 cm wider box collision, carrying `ReaderButtonOutline(word:)`: the word in 12 pt semibold inside a capsule border. **Fold** is on the left (`ReaderCloseComponent`), **Scale** on the right (`ReaderScaleComponent`). Their middles stand 3.4 cm past the bar's ends (`scaleDotGap`).
- **Pin and Set Aside as icons, everywhere** (16 Nov 2026, Frode): Pin is the `pin` symbol (`pin.fill` while pinned) and Set Aside is `archivebox` (`archivebox.fill` while set aside), with the words kept as help and accessibility labels. Icon-only buttons: the headset's open-card row (`pileVerbs`), the Mac reader's and the EPUB reader's pile buttons (Set Aside was `arrow.down`), and the iPad and headset shelf's lifted-card actions (`liftAction(_:systemImage:)`). Context menus and the iPhone's swipe actions keep their words with the icon beside them (Unpin is `pin.slash`, Put Back `archivebox.fill`; the iPhone's Set Aside swipe was `moon.zzz`). The Mac list's Set Aside pile button is `Label("Set Aside", systemImage: "archivebox")`.
- **Unfold under the open card** (16 Nov 2026, Frode): on a chosen, open article or presentation card (the one showing its summary), Unfold has left the space above the card. It now leads the row beneath it (`footVerbs`): Unfold, a 30 pt gap (`unfoldGap`, three times the row's own 10), then Pin and Set Aside, with Select Gathered while a Gather stands. The same row stands hidden above the card, so the card keeps the middle of its surround.
- **The reading's handle row, its close back, smaller by default** (16 Nov 2026, Frode): the scale dot and a close now flank the grab bar at its height. Each is an all-but-clear disc 1.4 cm across (`ReaderPanels.buttonSize`, the bar's 0.001-opacity material) carrying `ReaderButtonOutline`, a circle's border only (white 70 %, 1.4 pt). The dot (`ReaderScaleComponent`) is 2.2 cm past the bar's right end; the close, with an `xmark` inside (`ReaderCloseComponent`, taken first by `handleArmTap` → `closeAction`), is 2.2 cm past its left end. Both follow the bar's measured width. The foot bar's Fold pill is gone, and the bar now begins with Focus. An open reading with no saved size of its own now opens at 0.6 scale (`ReaderPanels.defaultScale`), three fifths of its former size. The scale dot's drag starts from that.
- **A reading's scale dot** (16 Nov 2026, Frode): an in-room reading has a small white dot just right of its grab bar (`ReaderScaleComponent`): a sphere 6 mm across at 70% opacity with a 2.5 cm collision, placed 2.2 cm past the bar's right end and kept there as the bar follows the page's width. Dragging it scales the whole reading (`ReaderPanels.scale`) by the hand's distance from the page's middle, in the page's plane, against that distance at the drag's start, clamped to 0.4–3×. The dot is a child of the page, so it stays under the hand. Let go, the size is kept per document (UserDefaults `visionReaderScales`), and the reading reopens at it; the unfold's strip step scales from it. `worldTopPosition` allows for the scale.
- **Frames** (16 Nov 2026, Frode): Knowledge Space's side panels, ported from Liquid XR Space (`LiquidWallPicture`'s container walls, `ConceptWallView.columns`, `WallEditPanel`, `ContainerTopBar`), so a reader can put up a frame in one corner of the room and find every author, or every concept of one kind, gathered there. The code is in `Origami Text Vision/RoomFrames.swift`. It lives in the Vision target's own folder because that target takes files from `Origami Text macOS/` only when they are listed by name. The frame photos are in `Origami Text Vision/Frame Pictures/`: Knowledge Space's six, downscaled to 2048 px, about 6 MB, carried by the headset app alone.
  - **Model:** `RoomFrame` has an id, a venue, a kind (`authors` or a `ConceptKind` raw value), a width and height in metres, and a 16-float column-major transform (right, up, normal, middle). It also holds a picture (`grey`, `builtin:`, `default:` or `photo:`), a border style and thickness, a transparency, `offsetFrame`, `unfolded` (the full size and place while folded), `pulled` (members standing loose), `hidden`, a `deleted` tombstone and `modified`.
  - **Storage:** frames are kept in the community folder's `origami-room-frames.json` (`{frames: {id: RoomFrame}}`, millisecond dates) and mirrored in Application Support. Each frame is merged newest-wins, so frames follow the room to any headset and the Mac can read them. A photo from Photos (`RoomFramePictureChooser`, a utility window, `frame-picture`) is kept at 4096 px or less in the community folder's `Frame Pictures/` and copied locally.
  - **A panel's plane follows its members** (30 Nov 2026, Frode: "the panels are there but invisible"). `layFrameMembers` calls `RoomFrames.syncShown()` on every rebuild. That function asks each frame's plane again whether it stands (`wouldShow`, the test `show` uses), because a place known only later (derived from another anchor or the walls) used to leave the members laid in an invisible frame. Out of Focus it also turns the frames' root back on.
  - **Size of Elements** (30 Nov 2026, Frode): a page of the frame's menu (`textformat.size`) with Smallest, Smaller, Normal, Larger and Largest (`RoomFrames.ElementSize`: ×0.6, 0.8, 1, 1.3, 1.7). The choice is kept in `RoomFrame.elementSize` (nil is Normal). `lay` fits the members to a frame the factor smaller, then multiplies their places and scale by it. Larger concepts therefore stand fewer to a column while still filling the frame. They spill past its edge only once the fit reaches its floor of a third.
  - **No room known** (30 Nov 2026): panels never fail silently. With no journal or volume open, `RoomFrames.venue` is `RoomFrames.sharedVenue` ("Room"), both in the map and in `putUp`. The room log notes each new panel (its room, whether panels are off, whether Focus hides them) and each change of the panels' room with its panel count.
  - **Putting up:** the volume bar's **Frames** menu always lists all seven kinds (Authors, Concepts, People, Artifacts, Events, Locations, Institutions), each ticked while its frame stands. Choosing a kind with no frame puts one up 1.5 m ahead, 1.2 × 0.8 m, in Slate with a very thin black matte border, with Move & Resize on. Choosing it again hides the frame where it stands; choosing it once more shows it. At the menu's foot, under a divider, **Edit & Move** (always listed, dimmed with no frame up) puts every unfolded frame in sight into Move & Resize at once (`toggleEditAll`); ticked, choosing it again finishes them all, each laid flat on a wall within 15 cm. `RoomFrames.arrangingIDs` is a set, so several frames can be arranged together and each frame's own Done finishes only that one.
  - **Looks:** the picture is an unlit plane in `.planarUIAlwaysBehind`, cropped to the frame's shape, never squashed. The border is four rounded bars: black matte or shiny, three greys, or three woods with a drawn grain. Thickness runs 1.2 to 12 cm, and Offset Frame stands the border out from the wall. Transparency runs from Opaque to Very (`OpacityComponent`). All of these follow Knowledge Space's own values.
  - **Title menu:** the title is the kind's name in a capsule on the border's colour. Pinched, it opens Move & Resize first (30 Nov 2026, Frode), then Rename for a panel, Picture, Frame Color, Frame Thickness, Transparency, Size of Elements, Lift from Wall, Snap to Wall, Move All Out, Put All Back, Fold/Unfold, Hide and Delete (pinched twice to confirm).
  - **Plainer panels and media panels** (4 Dec 2026, Frode).
    - `RoomFrames.picturesAndFramesOffered = false`: no picture and no border is drawn (`showPicture` lays a plain `UnlitMaterial`; `border` and `borderWidth` see no style). The menu's Picture, Frame Color and Frame Thickness give way to **Background Color**: `RoomFrames.Background` (Dark Grey 0.16, Black, Dark Brown, Mid-Brown, Light Brown, Mid Grey, Light Grey, as the old frame colours), each with a swatch, kept in `picture` as `colour:<name>`. A stored photo, picture or frame is kept but shown as Dark Grey with no border. New panels are `colour:Dark Grey` with no frame. The title capsule wears the background colour, with black ink on light grounds.
    - Concepts stand 1.3× larger in every frame (`memberGrowth`, multiplied into Size of Elements' factor in `lay`).
    - Media panels: the kinds `media:images`, `media:objects`, `media:videos` and `media:sounds` (Images, 3D Objects, Videos, Sounds), listed in the Room menu's Panels after the concept kinds, between dividers. They gather no concepts: `layFrameMembers` skips them, and `kindFrameID(near:)` never files into them.
    - The room sets `RoomFrames.mediaDocIDs` on each rebuild: its standing articles, then the open readings. `RoomFrames.media(kind:)` reads each paper's `VisionModel.media(of:)` (cached once non-empty) and sorts each piece by `mediaKind(of:)`: a picture whose link is a `YouTubeVideo` or `DirectVideo` is a Video, and a film is a Video.
    - `placeMedia` puts one `ViewAttachmentComponent` of `RoomMediaPanel` (`Origami Text Vision/RoomMediaPanel.swift`) 2 cm before the face, sized to 94 % × 90 % of the panel at 1360 pt/m. It is away while the panel is folded or arranged.
    - Tiles form an adaptive grid. Each tile's side is √(area / count) × 0.8, kept between 200 and 560 pt, and the grid scrolls past the panel. A tile shows the picture or poster (an object greyed while standing), a 3D or ▶ badge, and the caption or the paper's title. Pinched, a picture opens its `figure` window; a video opens `youtube` or `media`; a film or sound opens `media`. A 3D object stands out of its page by `modelPull`, or goes home if it is already standing. If its reading is not open, the reading is opened first (`roomReadingRequest`) and the pull follows 2 s later.
  - **Handling:** while arranging, the frame shows a light edge, eight white handles that move their own sides, and two blue rotate handles. Done, Snap to Wall, Turn Left/Right and Delete sit in a row beneath it. A two-hand magnify gesture scales it whole. Let go within 15 cm of a real wall, it lies flat on it (`RoomSurfaces.nearestPose(wallsOnly:)`). A folded frame (0.34 m, title only) can be carried at any time and turns to the reader. The gestures come from `RoomFrameGestures`, applied through `ArrangementRelease`.
  - **Members:** `layFrameMembers` runs in every rebuild. A frame holds every standing concept pill whose `frameKind` matches its kind. Authors means a room author's card or a concept naming one; People means any other person; anything else goes by `VisionModel.conceptKind(of:)`, defaulting to Concepts, which is where keywords go. The frame also raises whatever is missing: the room's authors as `person:` cards, or the room's concepts of its kind as `keyword:` items. Members are laid alphabetically, at most `memberLimit` (150), in `RoomFrames.columns`: top to bottom, then left to right, within 92% of the frame, each column as wide as its widest member, all shrinking together in 0.04 steps down to 0.34 until they fit. They stand 2 cm before the picture, facing out of it (`stuckOrientation`), at the frame's scale (`sizeScale`, which now also scales concepts).
  - **Visibility:** a framed member stands whatever Focus, Gather, Hide All Concepts or the bar's Authors would hide; framed authors show even with Authors off. While its frame is folded or being arranged, a member waits out of sight.
  - **Out and back:** a member let go away from its frame is pulled. It stands loose where it was let go (a raised concept becomes a room keyword so it outlives the frame), and its place in the frame keeps a faint name. A loose member let go within 12 cm of a frame of its kind, over it, goes back in. Thrown to the floor, a framed concept is put away from the frame too (`hiddenConceptIDs`). Move All Out lifts every member 10 cm out, keeping the arrangement; Put All Back brings every pulled one home. A loose card pulled out of a frame still stands when the bar's Authors is off.
  - **An author home on their paper:** an `isPersonConcept` card let go over one of that person's own papers (`ownPaper(under:)`) goes back in. The test is against the paper's face, forward by `openLift` when it is open: within 10 cm in depth and inside its shown size. A card pulled from a frame goes back into it (`frameID(pulling:)` then `putBack`); one standing in a frame returns to its slot; a keyword pulled off a card is removed; a bar Authors card returns to its row. Each logs `AuthorHome:`.
  - **A person stays a person:** `isPersonConcept` also counts `RoomFrames.isPersonMember`, meaning a card standing in an Authors or People frame or pulled out of one (`kind(ofMember:)`, `kind(ofPulled:)`). So a card lifted out of either frame keeps the person's card, with its face, lines and gathering, even when nothing else marks the name as a person. `frameKind` gives such a card back the kind of the frame it came from, so it goes home to that frame.
  - **Put Back** (30 Nov 2026, Frode): a chosen concept pill that was carried out of a frame or panel (`RoomFrames.frameID(pulling:)`) shows **Put Back** beside **Gather** under it. In Floating's (and Hyperbolic's) silver sphere menu the same choice is named **Put Back**, after Gather/Send Back. It calls `RoomFrames.bringBack`, the same as a double tap on its shadow: the concept is put back in its frame's slot, or stuck to its panel again.
  - **Not ported:** Knowledge Space's world anchors and main wall, so frames are kept in the room's own coordinates, as the cards are. Also left out: saved rooms, timelines, and the Mac's floor plan of frames. (Superseded by the physical rooms below.)
- **Floating** (experimental; 30 November 2026, Frode). It is the series' Volumes menu item **All, Floating**: `HallwayStyle.floating`. It is never restored at launch: a saved `.floating` style reads as `.standard`. Hyperbolic is never saved either, so both appear only when asked for. The maths is in `Origami Text Vision/FloatingLayout.swift`; the room side is `applyFloating` and its helpers in `EPUBMapView.swift`.
  - **Items:** every volume's articles, plus the concepts they name.
    - Concepts are drawn from `concepts(mentionedIn:)`, keep the most-named `conceptLimit` (default 150; **More Concepts** adds 150) and leave out `hiddenConceptIDs`.
    - Each concept becomes a `keyword:` concept item ("n articles"), so Gather and Hide work on it as on any label.
  - **Graphs:**
    - A concept connects to the articles naming it.
    - Two articles connect when they share two concepts, or (weighted 3) when one cites the other.
    - Two concepts connect when the same articles name both.
    - Each node keeps only its four strongest links (`FloatingLayout.strongest`).
  - **Placement:**
    - Each kind is either **Around** or **In Centre** (default: articles around, concepts in the centre).
    - **Around** is a cylinder round the reader's spot (`FloatingLayout.cylinder`), starting straight ahead:
      - articles: radius 2.8 m, from 1.6 m down in rows 0.3 m apart, pitch 0.36 m, ordered by volume then year;
      - concepts: radius 2.6 m, from 2.25 m (1.9 m when the articles are in the centre), pitch 0.28 m, most-named first.
    - **In Centre** is the kind's shape fitted to a plane before the reader:
      - articles: 2.6 × 1.3 m, middle at 1.35 m;
      - concepts: 2.0 × 1.1 m, middle at 1.45 m;
      - 1.8 m away; when both kinds are in the centre, articles stand at 2.1 m and concepts at 1.5 m.
  - **The shapes** are Author's Animate shapes over this graph (`FloatingShape`):
    - **Your Map:** a golden-angle sunflower.
    - **Clusters:** a force layout.
    - **Magnetic Center:** rings by degree.
    - **Islands:** components, each a small magnetic layout, on a grid, with lone nodes in a band below.
    - **Spine:** columns of 14 in order.
    - **Orbits:** hubs (top eighth by degree, at least 2, at most 12) with their satellites ringed round them, and free nodes below.
    - **Timeline:** a column per year, or per count.
    - **Neighborhoods:** a block per volume or concept kind.
  - **When it is re-laid:** the arrangement is computed again only when its key changes (members, sides, shapes). Hand moves go to `FloatingState.placed` (through `keepPlacements`), never into the room's saved places.
  - **Chits:** worn only in Floating, alongside the toolbar chit (`updateFloatingChips`, `handleFloatingChip`).
    - **Left arm:** Articles: Around / In Centre, and Article Shapes, which unfolds the eight.
    - **Right arm:** Concepts: Around / In Centre, More Concepts, and Concept Shapes.
    - Choosing a shape brings that kind into the centre in it.
  - **A chosen concept** wears `ReadingSphereMenu` (the silver sphere), unfolding:
    - **Gather / Send Back:** `setKeywordMode(.gather)`.
    - **Hide This**.
    - **Focus / Show All:** `floatingFocus`; the concept, its articles, and the concepts sharing them.
    - **Select Connected:** those articles and concepts chosen, so they move together.
  - **Opening:** two taps on an article open it fully (`readCard`), which is Focus. There is no half-open card in Floating. Since 1 Dec 2026 (Frode), the two taps first pulse the card (`ReaderPanels.pulse`: its body swells to 1.3× and settles twice, 0.11 s each way, with RealityKit's own moves), and the reading opens 0.42 s later, so the reader sees that it is opening.
  - **Cynapse** (1 Dec 2026: no longer a chit, since Hyperbolic is always dots and the chit changed nothing there; `FloatingState.cynapse` stays, now always off; once the left arm's first chit): Floating drawn simply in the look of Cynapse's Live View (`~/Documents/Cynapse`, `ConnectionsView.swift`). Every article and concept wears `CardLook.cynapse` (never offered in Objects): a white core in a soft halo, amber for an article and blue for a concept, with a small monospace name beneath (`cynapseDot`, billboarded). Faint blue threads (`ConceptConnectionLines.cynapse`, 0.3 opacity) run dot to dot, only from what is chosen (30 Nov 2026): a chosen concept to every article naming it, a chosen article to every concept it names, none while nothing is chosen. A pinch rebuilds the room so they follow. A paper opened shows its full card.
  - **Hyperbolic** (30 November 2026, Frode, after Mark): the last toggle on the room's toolbar, set apart by a divider and drawn in Cynapse's blue (`VisionModel.hyperbolicRoom`). Turning it on opens the series as Floating if it isn't already. While the room is being formed, the toggle shows **Forming Hyperbolic** alone, steady, with no icon (`VisionModel.hyperbolicLoading`; 1 Dec 2026, Frode). Both labels are always laid out in a `ZStack`, one at opacity 0, so the button keeps the wider one's size and the bar's window never resizes, with animation off for the swap. `setHyperbolic` sets it before any of the work and waits 250 ms so the word is fully drawn before laying the room holds the main thread; the room's `onChange(of: hyperbolicRoom)` clears it once the room stands. The series becomes a tree in hyperbolic 3-space (`Origami Text Vision/HyperbolicSpace.swift`, after Lamping et al.'s Hyperbolic Browser and Munzner's H3), shown in a room-size Poincaré ball, 3 m across (`ballRadius` 1.5 m), with the reader inside it. Its centre, where the focus stands, is `ballDistance` 0.9 m ahead (or 0.35 m beyond the toolbar, whichever is further) and 0.1 m below the eyes, fixed where it was raised. `applyHyperbolic` builds and places it.
    - **The tree:** the root is the series, then one hidden hub per volume, then that volume's articles in year order. Each concept sits under whichever article naming it carries the fewest concepts so far (`conceptsUnder`).
    - **The layout:** children spread over a cap of directions facing away from their parent (the whole sphere round the root), one hyperbolic step out (`0.75 + 0.1·ln(leaves)`). Each node's place is its chain of Möbius translations composed (`add` is Möbius addition).
    - **Size:** everything is a Cynapse dot drawn at the ball's own scale there, `1 − |p|²` with a floor of 0.25, using `sizeScale` so it eases rather than rebuilds. Cynapse's threads are on.
    - **Threads only from what is chosen** (30 Nov 2026, Frode): in Hyperbolic, `conceptEdges` draws a thread only from a chosen concept to every article naming it, or from a chosen article to every concept it names. With nothing chosen there are none. Every pinch in Hyperbolic rebuilds the room, so the threads follow at once.
    - **Moving:** pinching a dot brings it to the centre, `seen(p) = (−centre) ⊕ p`, glided by `NodeGlide`. Pinching the centred dot again returns home. Hand moves are never kept. Lines are straight, not geodesic arcs yet.
    - **Gather draws close** (30 Nov 2026, Frode): in Hyperbolic, `gatherPapers` puts the papers in a grid at a third of the cards' pitch, 6 cm under the concept. It keeps those places in `FloatingState.gatheredPlaces`, which `applyHyperbolic` lets win over the ball's places (each drawn at no less than 0.6 scale). It does not choose the papers, so no threads run from them. Ending the Gather (`returnGathered`) clears those places, sending the papers back to the ball. Turning Hyperbolic on or off clears them all.
    - **Leaving undoes it all** (1 Dec 2026, Frode): the Cynapse dots belong to Hyperbolic alone (`floatingDots` is `isHyperbolic`), so plain Floating wears the room's own look. When Hyperbolic ends, however it ends, `leaveHyperbolicLook` runs. It turns Cynapse off, clears the ball's layout, and gives every dot back the room's look (`roomCardLook` for papers, cards for concepts), its name and its usual size (Relative Size's, or 1). It also clears the fading and the dot threads. The rebuild then stands the room as it was before.
    - **No Show Toolbar chit** (1 Dec 2026, Frode): while Hyperbolic stands, the left arm's Hide/Show Toolbar chit is not worn. Leave Hyperbolic brings the bar back.
    - **Larger dots; no Around / In Centre** (1 Dec 2026, Frode): every Hyperbolic dot is drawn at ×`hyperbolicDotGrowth` (1.3) its ball scale. The arm's Articles: Around / Concepts: In Centre chits and Article Shapes are not offered in Hyperbolic, as Concept Shapes are not: the ball lays both kinds, so they changed nothing.
    - **Lines or Part Focus** (30 Nov 2026, Frode): the last chit on the right arm in Floating (`floatPartFocusChipID`, titled with the mode in force) toggles `FloatingState.partFocus`. **Lines** draws the threads from what is chosen. **Part Focus** draws none: with something chosen, every article and Floating concept not joined to it (the chosen concepts' articles, and the concepts naming a chosen article) fades to `MapCardTick.partFocusOpacity` (0.15) through `cardTick.dimmedIDs`. That is the same in-place `OpacityComponent` Gather dims with at `dimmedOpacity` (0.5); `dimOpacity` now carries the level. In Hyperbolic, what stands is also drawn larger, ×`partFocusGrowth` (1.35) on its ball scale (`placeHyperbolic`). The standing set comes from `partFocusJoined()`, which both the dimming and the sizing share. What fades also goes out to an orbit beyond the ball: its bearing from the ball's centre is kept, at ×`partFocusOrbit` (1.35) the radius. Every pinch glides the dots there and back (`relayHyperbolic` opens `NodeGlide`).
    - **Names only near the reader** (30 Nov 2026, Frode): `placeHyperbolic` marks each dot further than `titleReach` (0.5 m) from the head as `EPUBMapItem.hidesTitle`, which is part of visual equality. `cynapseDot` then draws the dot alone, without its name row or the empty row balancing it, unless the dot is chosen. Only dots that cross the line are rebuilt. The mark is asked again on each lay-out (a pinch, a rebuild), not as the head moves. An unnamed dot has no live SwiftUI face at all (1 Dec 2026, Frode: Hyperbolic was slower than every other view): `cardEntity` gives it `cynapsePlates`, `cynapseDot`'s two circles as flat unlit discs. Both discs share one 1 m circle mesh (`cynapseDisc`), scaled to 9 and 4 face points at the face's own metres-per-point, and they are billboarded like the face. Only named dots (near the reader, or chosen) carry a `ViewAttachmentComponent`, so of the ball's hundreds of dots only a handful are live views.
    - **The chosen dot gathers what it is joined to** (1 Dec 2026, Frode): once a chosen dot stands at the ball's centre, `hyperbolicCluster` stands everything it is joined to round it: for a concept, every article naming it; for an article, every concept it names (`floating.conceptArticles`). They are ordered by title, in rings on the plane facing the reader, 5 cm nearer than the centre. The first ring has radius `clusterRing` (0.13 m), each next one is `clusterRingStep` (0.09 m) further out, and each holds as many as `clusterSpacing` (0.085 m) allows (at least 6), every other ring turned half a step. Each is drawn at least `clusterDotScale` (0.9) and named wherever it stands (`hidesTitle` false). `placeHyperbolic` applies it on every lay-out, so pinching the centred dot again (the series coming home) lets them go back. A standing Gather wins over it.
    - **Kept light** (30 Nov 2026, Frode: "very slow"). A Cynapse dot is built with one live attachment: its front face, billboarded. It has no back face (with the ball round the reader, the face turner made one for every dot behind the shoulder), no hidden byline attachment, and no `CardFacesComponent`. A pinch in Hyperbolic no longer rebuilds the room: `relayHyperbolic` asks only `placeHyperbolic` (every dot's place and size from the present centre), `resizeInPlace` for each dot (the in-place size step that `reload` also uses), and the threads. The room's records, frames and concepts stand untouched.
    - **Loading shown on the bar** (30 Nov 2026, Frode; words since 1 Dec 2026): on every change of `hyperbolicRoom`, `VisionModel.hyperbolicLoading` turns on. The bar's `HyperbolicToggle`, a view of its own so the bar's row still type-checks, then reads "Loading Hyperbolic" in Cynapse blue, pulsing (opacity 1 ↔ 0.45, 0.7 s), with the icon away to make room for the words. The rebuild starts 60 ms later, and loading ends 0.5 s after the main thread is free again. Going in, the toolbar stays up while loading and steps aside only then (`hyperbolicHidesToolbar`); going out, it comes back at once.
    - **The room cleared** (30 Nov 2026, Frode: rendering was slow): turning Hyperbolic on (`hyperbolicClearsRoom`, on `model.hyperbolicRoom`'s change) remembers `RoomFrames.panelsOff` and `model.toolbarHidden`. It turns the panels off at once and hides the toolbar once loading ends. The arm's Concept Shapes chit and its shapes are not offered in Hyperbolic. The panels, their members and the toolbar go, while Leave Hyperbolic and Show Toolbar stay on the left arm. However Hyperbolic ends, both come back as they stood.
    - **Leaving:** `setHyperbolic` remembers the room and style it was turned on from. Turning it off returns there: a volume, All, or plain Floating. Choosing another hallway or a volume from Vol also turns it off. The ball's centre always stands beyond the toolbar, so the focused dot never covers the bar. Every dot within 0.45 m of the line from the eyes to the toolbar is pushed straight out from it (`clearOfLine`), so no dot takes the pinch meant for the bar. Cynapse dots are solid colour (a tinted disc round a white core), never a halo fading to clear, which showed on the headset as black discs. A **Leave Hyperbolic** chit on the left arm is a second way out.
  - **No floor or ceiling lines:** `stageExhibition` gives Floating no stands, no ceiling lines and no Chandelier concepts, whatever the series' Sculpture or Connect to Ground / Ceiling says.
- **Physical rooms: finding the room again** (`PhysicalRooms` in `RoomFrames.swift`; anchors per frame 19 November, recognition reworked 30 November 2026). Each frame has its own `WorldAnchor` in each room it has stood in. `origami-physical-rooms.json` (Application Support) keeps the rooms, frame → room → `Placement(anchor, width, height)`, and per room:
  - `relative`: anchor id → its matrix relative to the room's **origin**, an upright frame fixed in the room;
  - `walls`: `[WallPrint]` in the origin's frame;
  - `originAboveFloor`.

  How a room is found:
  1. **One tracker.** The head (`CardFaceTurner`) and the room anchors both read `SharedWorldTracking.provider`. `RoomSurfaces.install` makes it afresh for its own session, beside plane detection, because a provider can't be run again once its session stops. Before, two sessions each ran a world tracker.
  2. **One found brings back the rest.** `anchorUpdated` calls `originFrom`:
     - an anchor with a known `relative` sets the origin exactly (`adoptOrigin(…, .anchor)`);
     - in a room with no `relative` yet, the first anchor makes the origin (`level(m)`: upright, turned as its face);
     - anchors found later learn their `relative`.
     `pose(of:)`, `shouldShow`, `record` and `countFound` all accept a place derived as `origin × relative` when the anchor itself isn't found. `adoptOrigin` stands every such panel there, and `revealMissing` skips them.
  3. **The walls.** `RoomSurfaces.wallPrint()` reports walls (classified `.wall`, vertical, at least 0.6 m along the floor, normal flattened) and the largest floor's height.
     - **Saving:** while the origin is exact, `keepWalls` saves them every 5 s, eight times, keeping a print only when it reaches at least 90% as far as the one held.
     - **Fitting:** `choose(room)` starts `lookByWalls`, which tries every 2 s, twelve times. `WallFit.fits` pairs two saved walls that meet at an angle with two seen walls facing the same way (within 12°). That gives one turn about the up axis, and the shift that lays both lines on today's. A fit is scored by the summed width of saved walls lying within 15 cm of a seen wall's line, facing the same way and overlapping along it (half a metre's grace). Fits need two walls and 2.5 m. They are kept best first if they differ by 20° or half a metre, four at most.
     - **Result:** the best settles the room with a near origin (`.walls`, height = floor + `originAboveFloor`). The card says "found by its walls" and offers **Turn (n of m)** (`turnFit`), **Line Up by Hand** and **Right — Anchor Here**, with **OK** centred beneath them (1 Dec 2026, Frode). OK calls `stopScanning`, which puts the card away and leaves the panels where the walls put them, anchoring nothing afresh. The scan stays open for that answer. With no fit, `wallsFailed` changes the card's words.
  4. **Line Up by Hand** (the card, or Room ▸ Line Up Panels by Hand, whenever the room has `relative` entries):
     - `lineUp` settles the room with a hand origin. It faces the way the reader faces, puts the panels' middle where the reader stands, and sets the height from the floor when known.
     - A white ball (`LineUpHandleComponent`, its own `DragGesture` in `RoomFrameGestures`) 60 cm ahead carries the origin, and every panel placed from it follows. ↺/↻ 90° and 10° turn them about their middle.
     - **Done — Anchor Here** and **Right — Anchor Here** (`confirmPlacement`) give each panel placed from the origin a fresh anchor where it stands (`record(_, force: true)`), so the headset finds them itself next time.

  An anchor found at any point corrects a near origin, never the other way round.
  5. **Bring Here** (Room ▸ Panels ▸ Bring Here, 30 Nov 2026, Frode: room finding is not yet sure). The submenu leads with **Bring All Here**, then lists every panel and frame of the room by title. `RoomFrames.bringHere` turns Open Without Panels off and unhides a panel that was put away. `PhysicalRooms.bringHere` adds the panels to `revealed` and stands them before the reader (`standBeforeReader`: 2 m away, 25° apart). Each one is shown whatever its anchor says, still moves to its place if its anchor is found later, and is anchored afresh once carried somewhere by hand.
- **A layout is one thing done** (16 Nov 2026, Frode): after any arrangement (Layout's align/distribute/sort, the Views such as Line, the Shapes that pass through `applyWatchPositions3D`), the chosen cards it placed go into `arrangedFree`. `shouldCheckMoveAnotherNodes` and `shouldMoveAnotherNode` leave those cards out, so each one moves alone instead of carrying the rest of the selection. The set empties when the selection next changes (`ArrangementRelease`, a `ViewModifier` so the body's long chain still type-checks).
- **The Hallway holds depth** (15 Nov 2026, Frode): while the room's Shape is the Hallway (`model.currentShapeID == RoomShape.timeline.rawValue`), `constrainMovedNode` lets no article move in Z. A standing paper, open or closed, keeps its year's plane (`articleYearZ`), so an open paper can no longer be pulled off it into a lifted card. A card already lifted, or gathered, keeps the depth the drag began at, and no surface courts it. Blobs and Solid Spheres are handled before this and keep their own rules.
- **Lifted cards are flat and still** (15 Nov 2026, Frode): a lifted card (an open paper carried off its plane, Lift, Stick) no longer has the 12 mm dark slab behind its face, and no longer turns to the reader: `liftedCards` is out of the `facingWhileMoved` trigger in `constrainMovedNode` and out of the tick's `liftedFacesHead`. Frode saw cards gain "extra depth and billboard". A card stuck to a real surface still takes that surface's pose (`stuckOrientation`). The back face is at −3 mm again (it had briefly gone to −17 mm, behind the slab). An open lifted paper now gets the same opaque backing panes as any open paper (the `!item.isLifted` exclusion is gone). Blobs and Solid Spheres were never slabbed.
- **Snippets toggle** (9 Nov 2026): the bar's Snippets button (`VisionModel.snippetsShown`, key `"visionSnippetsShown"`, on by default) shows or puts away every `float:` card (words dragged out of a reading) and the lines drawn from one. The button was taken off the bar on 11 Nov 2026 (cleanup for the Future of Text demo). `snippetsShown` and its stored value remain and are still obeyed.
- **Gather dims the rest** (9 Nov 2026): while a Gather's star is drawn in, every card that is neither chosen, gathered, nor the Gather's own card stands at 50 % (`MapCardTick.dimmedIDs`, an `OpacityComponent` on the card's `card.body` child, so it multiplies with a card's own fade). Set on every rebuild and worn the next frame, in place — never by rebuilding the card.
- **Knowledge Space concepts** (9 Nov 2026): the headset has no file picker for them. The Mac's Library Upkeep (`KnowledgeSpaceConcepts`, every ten minutes; Settings ▸ Portraits ▸ Bring In Now) reads every `.liquid.json` in the Knowledge Space folder chosen under Portraits and in a `Knowledge Space` folder inside the community folder (only new or changed files, by modification time, kept in UserDefaults `knowledgeSpaceConceptsSeen`), imports their concepts with `ConceptLibraryModel.importConcepts(from:)`, and mirrors the library to the community folder; the headset's Concepts ▸ Refresh from the Library reads it from there.
- **Smoothness rules** (8 Nov 2026): connecting lines are re-laid only when their ends (or the trimmed cards' sizes) move (`LineEnds`); the per-frame sweep asks ARKit for the head once; the engine's drag walks node entities directly instead of hashing every item (items hash their whole abstract); a pinch no longer writes view state each frame; the engine's per-card hooks (`shouldEnableNode`, `shouldDrawConnectionForNode`, `connectedNodesToNode`) use the selection worked out once per rebuild.
- **The carried space stops at once when let go** (10 Nov 2026, Frode): the glide below is off (`FistGrab.coasts = false`; the code stays), and on release the faces' springs turn stiff and critically damped (ω 40, ζ 1, `SpaceJelly.letGo`, undone by `takeHold` at the next grip), so every face is home in about 0.1 s with no wobble back.
- **The carried space coasts** (10 Nov 2026, `FistGrab.coast`, now off): the fist keeps a smoothed velocity of the room (60/40 each frame, from the move actually taken); opened faster than 0.25 m/s, the room glides on at that velocity made level (its up-and-down part dropped: opening a fist dips the palm; held to 2 m/s), slowing as e^(−6t), through the same `move` (so time's order and the faces' spring still apply), and is set down (`release`) once under 2 cm/s, travelling about a sixth of its speed in metres. A fist closing again ends the glide where it is.
- **The carried space's give** (9 Nov 2026, `SpaceJelly`): the fist still moves every node's place exactly, and commits as before, but each card's `card.body` hangs on a damped spring behind its place: each frame's carry, made level (no up-and-down give, 10 Nov), is subtracted from the body's offset (in the card's own frame, capped at 18 cm), and the spring (damping ratio 0.3; natural frequency 15 rad/s at the fist, falling to 6 rad/s 2 m away; trail capped at 60 cm, all loosened the same evening from 0.38 / 26 / 11 / 18 cm) pulls it home, overshooting. At 1 m/s a card at the fist trails about 4 cm, one 2 m off about 10 cm, and a hard carry swings them much further; near cards settle in about 0.9 s, far ones in about 2 s. Collision and saved places are never moved; the stands and every live line are drawn to the swinging face (`SpaceJelly.faceShift`, handed to `MapCardTick.faceShift`), so they follow it.
- **Persistence:** `EPUBMapLayout.json`, plus X/Y pushed to the shared `origami-map-layout.json`, so the Mac sees the same arrangement (section 2.7).
- **Transpoint** (after Ted Nelson's transpointing windows, with citation time added). Set by `VisionModel.transpointDocID` from a selected article's "Transpoint" verb or the reading panel's title-bar button; `EPUBMapView.transpointChanged` does the rest.
  - **Engine:** `Transpoint.works(citedBy:records:document:)` in `CitationGraph.swift` (pure, shared with the Mac). One `TranspointWork` per reference, resolved to a library book by `vm-id`/`origami-id` address, DOI, then normalised title (≥ 12 characters). Each citing paragraph (`[cite:k]`, `[cites:k]`) adds an `Origin`. Its section is known from the address's `#fragment`, an `[address#paragraph]` token, an `origamitext://open/…#…` link, or a quotation (“…”, ≥ 5 words) found in the book's text. A section is the nearest preceding heading among the book's top two heading levels, capped at 18. Works sort oldest first; undated last.
  - **Start:** the reading opens if needed and is switched to `scroll` (the reader's own default, `faithful`, is a web view and cannot report passages; the earlier mode is restored on exit). `readingDeskDocID` is set to the same document, so everything else hides; leaving the desk ends Transpoint.
  - **Links:** `Transpoint.links(page:works:records:document:)` lists every citation on stage as a `TranspointLink` (from, citing paragraph or nil, to, cited section or nil): the page's to each work, and each library work's to the other works and back to the page (a work cited only in its references gives a link with no paragraph).
  - **Geometry:** `Transpoint.reporting(links)` gives, per document, the citing paragraphs and cited section headings (`VisionModel.transpointReport`). Those paragraphs report their frame in `FigureGeometry.pageSpace` to the unobserved `TranspointGeometry` (keyed by document and paragraph) as each page scrolls.
  - **Layer:** `TranspointLayer` hangs the cards on the panel root (`ReaderPanels.root(of:)`), so they follow every pose; the lines live in the room's space, since they span panels. Cards (`TranspointCard`, 340 pt wide, header 92 pt, rows 30 pt, fixed heights so row positions need no measuring) stand at z = −`Transpoint.behind` (0.05 m), alternating left/right, 0.05 m from the page edge, columns 0.03 m apart, a new column when one runs 0.18 m below the page.
  - **Lines:** each frame, every link is drawn between its two ends, each meeting its document as it stands. A document is *open* while its panel stands (enabled) in the room, otherwise *closed* (its card).
    - Citing end: open → the page edge facing the other end, level with the citing paragraph's first line (frame.minY + 14 pt); no line while that is outside 70 pt from the top / 80 pt from the bottom, and the edge's middle when the link has no paragraph. Closed → the card side facing the other end, at the title row (34 pt).
    - Cited end: open → the facing page edge, level with the cited section's heading while in view, else the edge's middle. Closed → the facing card side at the section's row, else the title row.
    - A closed citing work collapses its passages to one line per landing. Section landings are teal, 1.8 mm; whole-work landings white at 40 %, 1.2 mm.
  - **Taps:** a library book opens 12 cm in front of its card, facing as the page does, at the section (`VisionModel.readerJump`); any other work opens `CitationCardPanel`, and its card carries Acquire.

**`ArmMenu.swift`** is a wrist-mounted chip menu, ported from the Author app.

- It uses one hand-tracking session (a second one breaks the device), with predicted anchors on the wrist, forearm, index knuckle and little knuckle.
- Every frame:
  - **Fade:** the menu fades in or out at a rate of `dt·5`.
  - **`alongArm`:** the normalised direction from wrist to forearm. If the forearm is not tracked, ±X by the sign of the index knuckle.
  - **`lift` (the back of the hand):** `cross(index − wrist, little − wrist)`, negated for the right hand. The part along the arm is removed and the result normalised.
- Chip positions:
  - top row: `alongArm·(rowStart + 0.05·i) + lift·0.05`, where rowStart is 0.10 with a watch, otherwise 0.02 (right) or 0.04 (left);
  - underside: `alongArm·(0.04 + 0.05·i) − lift·0.12`;
  - watch face: `alongArm·0.045 + lift·0.045`;
  - sub-chips form a ladder with 0.026 m steps, or a fan (reach 0.05, step 0.05, lane 0.026), eased with time constant 0.07 s.
- Chip collision box 0.06 × 0.035 × 0.03 m. "Swap Arms" is stored in `@AppStorage("armMenuInverted")`.
- The project memory flags the back-of-hand sign as still needing a check on the device.

**`NodeImmersiveView*.swift`** is a generic RealityKit node canvas, also ported from Author.

- Each item's SwiftUI view is rasterised onto a textured plane at 1 pt = 1 mm.
- Nodes are diffed by id; an entity is rebuilt only when it changes visually.
- Gestures: taps (1, 2 or 3), long press (0.8 s), drag with an optional `constrainMovedNode` hook, pinch (in at ≤ 0.8, out at ≥ 1.2).
- `MovableConnectionsSystem` stretches line entities between connected nodes and hides any shorter than 0.01 m.
- Six 10 m invisible boxes catch pinches made anywhere.

**`KnowledgeSpaceAnchoring.swift`** provides world anchors and snapping cards to surfaces: `snapDistance 0.5`, `surfaceOffset 0.005`, anchors saved in UserDefaults `"knowledgeSpace.anchors"`. A search of the code found **no references to it**, so it is inactive.

**Portable equivalent:** WebXR with three.js or Babylon.js, using hand-tracking joints `wrist`, `index-finger-metacarpal` and `pinky-finger-metacarpal`, or OpenXR on Quest or Android XR. Keep the metre coordinates and the shared layout file so a headset and a desktop see the same arrangement.

---

## 6. Platform notes and portable equivalents

| Apple piece | Where | Portable equivalent |
|---|---|---|
| SwiftUI `Canvas`, `Path`, `TimelineView` (30 fps) | Weave, Attentions, Author's Circle, Geometries, Trails, the Map's threads | HTML `<canvas>` 2D with `requestAnimationFrame`, or SVG for the static diagrams. Use D3 for scales only; the layouts here are closed-form and need no D3 force. |
| `ScrollView([.horizontal,.vertical])` over a 2600 × 1800 ZStack | Venue Map | A fixed-size absolutely-positioned `<div>` inside an `overflow: scroll` container, or a pan-only canvas. Keep the size and `pointsPerMeter = 620`. |
| SceneKit `SCNView`, `SCNText`, billboard constraints | Sphere Weave | three.js with a `PerspectiveCamera` at z = 34, `OrbitControls`, and `CSS2DRenderer` or sprite labels. |
| RealityKit, `ImmersiveSpace`, `AnchorEntity(.hand)`, `SpatialTrackingSession` | visionOS hallway, ArmMenu, NodeImmersiveView | WebXR (three.js, Babylon.js), Unity or Godot with OpenXR. Hand joints are available in WebXR Hand Input. |
| MapKit `Map`, `CLGeocoder` | Places | Leaflet or MapLibre with OpenStreetMap tiles, and Nominatim or Photon geocoding. Cache in the same `PlaceDirectory.json` shape. |
| FoundationModels `LanguageModelSession`, `@Generable` guided generation | 3.5 | Any local LLM through the Ollama API or an OpenAI-compatible `/v1/chat/completions` endpoint. For guided output, send a JSON Schema: Ollama `format: <schema>`, or OpenAI `response_format: {type:"json_schema"}`. Then validate and ground as in 3.3. |
| `NLEmbedding.sentenceEmbedding` | K. Nav | Ollama `/api/embeddings` (for example `nomic-embed-text`), or sentence-transformers. The cosine thresholds (0.6, 0.35, 0.12, 0.25, 0.5) were tuned for Apple's embedding and should be re-tuned for a different model. |
| `NLTokenizer` (sentences) | Explain in Context, paragraph breaks | ICU `BreakIterator` or `Intl.Segmenter('en', {granularity:'sentence'})`. Note that `ReadingAI.flowLines` has its own abbreviation rules (`endsInAbbreviation`); port those as well. |
| Keychain | API keys | The OS credential store (libsecret, Windows Credential Manager) or an encrypted file. Read keys only when sending a request. |
| UserDefaults / `@AppStorage` | Keys listed throughout | A JSON settings file. Keep the key names so exported settings stay meaningful. |
| Security-scoped bookmarks, iCloud placeholder download | Community folder files | Plain file access. Keep the per-entry newest-`t`-wins merge (2.7), because sync tools such as Dropbox and Syncthing can deliver stale copies. |
| ImagePlayground `ImageCreator` | Portraits | Any local image model (for example Stable Diffusion via ComfyUI). This feature is optional. |
| NSEvent monitor for ⌘A, `NSSound.beep` | Map | A keydown listener on the canvas (skipped while an input has focus), and an audio cue or a short shake. |

---

## 7. Rebuild order and acceptance checks

### 7.1 Order

1. **Shared map data:** `EPUBMapSharedLayout` (merge), `EPUBMapViews`, `MapTopics`. These are pure functions with file I/O, and should be unit-tested first.
2. **Venue Map, Default:** the canvas, metre conversion, seeds, drag and persist, lift, the double-click rule, the pin and set-aside floor, and the 4 s sync beat.
3. **Computed views** (Topics/Authors/People via `applyComputed`), `planeFit`, Author Rank, then saved views.
4. **Magnet bar:** naming, pull, focus threads, rename, Arrange.
5. **`OrigamiLLM` equivalent:** settings, server detection, streaming chat, fallback notice, error classes, and a structured-output helper.
6. **Extraction and topics** (tasks 8–10), writing `_document-extractions.json` and `_publication-analyses.json`, so the Map's facets fill in.
7. **Module registry** with `hiddenViewIDs` and `defaultShownIDs`, and Show In.
8. **Non-AI views:** Hot Paragraphs, Health, Attentions/Author's Circle, Connections, The Weave, Trails, Z, The Deal, Geometries, Glossary and Glossary Space.
9. **Grounded AI views:** Ask, then the corpus builder and Themes/Open Questions/Agreements/Disagreements/Stranger/Insights.
10. **Reading AI:** paragraph breaks, key sentence, summary and issues with note A storage, and the Context panel's Explain and Check.
11. **Optional:** Time Flows, Bots, Sphere Weave, K. Nav, the Author's Map, and the headset hallway.

### 7.2 Acceptance checks

**Map layout and persistence**

- [ ] With 20 papers and no stored layout, Default places them in `max(1, Int(sqrt(140)/2)) = 5` columns, at 0.28 m (173.6 pt) column pitch and 0.18 m (111.6 pt) row pitch, with the first row at y = 1.55 m (canvas y = cy − 217).
- [ ] Dragging one card in Default rewrites only that card's entry in `origami-map-layout.json`, with a fresh `t`. Every other entry, including other venues', is byte-for-byte unchanged in value.
- [ ] Merging two layout files where key K has `t` = 10:00 in one and 10:05 in the other keeps the 10:05 position, whichever file it came from. An entry with no `t` loses to any stamped entry.
- [ ] In the Topics view, a label carried by exactly one paper never becomes a magnet. At most 14 magnets are shown. With 9 or more magnets the ring radius is 580; with 8 or fewer it is 430.
- [ ] Dragging in Topics/Authors/People/Rank never changes the shared layout file.

**Magnet bar**

- [ ] With titles "Hypertext Systems", "Hypertextual Writing" and "AI Maintenance", the pole "Hyper" pulls the first two, and the pole "AI" pulls only the third (not "maintenance").
- [ ] The magnet bar never shows two names where one contains the other (for example "Hypertext" and "Hypertext Systems").
- [ ] Clearing every magnet slot and pressing Return removes `mapMagnets:<venue>` and the names are generated again.

**Card gestures**

- [ ] A click within 0.5 s after a drag does not lift the card. A double click opens the book.
- [ ] Set Aside first moves the card to its floor point, then dims it to 0.45.

**AI routing and grounding**

- [ ] With an Ollama server chosen but not running, Ask still answers (from Apple, or fails with Apple's reason) and shows "<model> wasn't available — used Apple's built-in model instead."
- [ ] With a server chosen that needs a key and has none (HTTP 401), Ask shows the "needs an API key" error. It does not fall back to Apple.
- [ ] With a server model chosen, Themes sends `response_format: {type: "json_schema"}` and reads the reply into the same `GeneratedThemeList` as Apple's guided generation.
- [ ] With no Apple model and no server, every AI view stays in the sidebar and explains why it cannot run. No control is hidden.
- [ ] Themes, Agreements and the others never display a document address that is not in the index. An agreement that grounds to only one document is not shown.
- [ ] Explain in Context drops any sentence whose quotation is not in the material, and reports how many sentences it dropped.
- [ ] Paragraph-break output never changes a word of the original paragraph, and never produces a segment shorter than 3 sentences.
- [ ] Summary and Issues for an EPUB are saved in `Analyses/<annotationAddress>.analyses.json` under the keys `summary` and `issues`, and survive a relaunch.
- [ ] A transcript summary appears as its own document titled "Summary — <title>", with a `summarizes` link and `aiOnBehalf: true`.

**Library Views registry**

- [ ] On a fresh install (no `hiddenViewIDs` key), the sidebar shows exactly the modules in `defaultShownIDs`: currently Ask, Glossary and Lineage. Showing a view in Edit Views survives relaunch.
- [ ] Hiding the currently selected view moves the selection to the EPUB timeline.

**Other views**

- [ ] In Ask, citation `[99]` (no such passage) is removed from the answer text. `[2, 99]` becomes a link for 2 only.
- [ ] Trails: on the built-in library trail, a reply is locked until its parent document is marked read, and a parent that is not in the library never locks.
- [ ] The Weave completes one rotation every 240 s when idle.

**Author's Map**

- [ ] For a book with `space.convention: "y-up"`, nodes are mirrored vertically compared with a book without it.
- [ ] Tapping a passage card opens the reader at that paragraph.
- [ ] With nothing selected no lines show; selecting a concept draws a solid line to each concept its definition names (whole word) and a light line from each concept whose definition contains its name.
- [ ] Moving a concept, then reopening the book, keeps the move; Layout ▸ Author's Layout restores the book's positions, and the EPUB is unchanged.
- [ ] ⌘M opens and closes the Map in a book that has one, and still minimizes in one that doesn't.
- [ ] A concept in `map.nodes` with no view position is not drawn at (0, 0).

### 7.3 Open items (unclear from source or not verified)

- **Default Views count:** 3 in code, 8 in the docs (see 4.1).
- Whether the Mac Map should eventually get zoom. It has none in the current code.
- The `KnowledgeSpaceAnchoring` surface snapping is not referenced anywhere. Unclear whether it is planned or abandoned.
- `WatchViewOption.timeline` is defined in the hallway but not offered.
- Many headset behaviours are listed in project memory as built but not yet checked on the device: fist grab, Map performance, the arm menu's back-of-hand sign, figure pull. Treat their constants as provisional.

**Ollama models by name in the paste box (4 Nov 2026).** Settings ▸ AI ▸ Add a Model or Server also accepts an Ollama model.
- **Forms:** `OrigamiLLM.ollamaModelName(in:)` reads the word after `--model` or `--model=`, after `ollama run` / `ollama pull`, or a single word with a tag (`qwen3:8b`). So a whole `ollama launch … --model kimi-k3.1-pro:cloud` line works. `classify` tries this before the Hugging Face form, and URLs go to the server path as before.
- **Cloud models first:** `isCloudModel` (tag `cloud` or ending `-cloud`) shows the §11 warning that the text read goes to Ollama's servers, with **Add Anyway**.
- **Adding:** `addOllamaModel` checks that Ollama answers at `ollamaBase` and pulls the model unless it is installed (a cloud model only registers), with progress in `download` shown beneath the box. It adds or refreshes the Ollama endpoint with the model in its list and makes it the selected model.
- **Errors:** an unauthorized cloud pull says to sign in to Ollama first.


**Concepts on solid ground** (3 Dec 2026, Frode: "concepts … need to have a background and high contrast text"): in the room's map and sculptures (Floating, the Chandelier's concepts, every view that draws `ConceptPill`), a concept pill stands on solid #2A2A2A, the XR plan's concept pill, under white text (about 14:1), still edged in its kind's colour. It was an outline over a 1% ground. Chosen, it keeps its RealityKit glass behind with the ground under the words. The Chandelier's concept pendants (`PendantGround`) lose their translucent grey glass for the same solid ground. Hyperbolic and Traversal, which draw names alone, are unchanged.

**A journal opens before the reader** (3 Dec 2026, Frode): the first time a journal opens in a session, `bringJournalBeforeReader()` finds the middle of its standing articles (not ghosts or lifted cards). If that middle is more than 60° off the reader's gaze, or behind them, or within 0.7 m, the whole space slides (`commitSpaceShift`, the fist-carry's commit) until the middle stands 1.3 m before the head at its own height: along their gaze when that is near −z, else along −z, since the cards face +z and the space is translated only, never turned. It is asked again twice, 0.8 s apart, in case the head was not yet tracked. The card verb under an open card reads **Unfold** (was Zoom Out to Unfold).

**The room is not asked for every time** (4 Dec 2026, Frode): with rooms known, `PhysicalRooms.trackingStarted` takes the room last stood in (`recentRooms.first`) as this one at once (`choose` → `.looking`, anchors and walls looked for immediately; `assumed = true`). There is no five-second wait and no question. An anchor of another room found meanwhile settles that room, as before. While assumed, the card is one small centred row: a spinner (no words while looking), **Open ‹Room›** (`skipScan`, the room's own name, e.g. "Open Library"), **Other…** (`askAgain`, the full question), and **Open with No Room** below. Walls that fit one way only are taken without the "found by its walls" card (`stopScanning`); several ways still show it. The full card returns when the walls fail, while refreshing or lining up, or once the reader asks or chooses.

**Open with No Room** (4 Dec 2026, Frode): a row under the room card's buttons, on the small "Finding…" card and on the full question above Open Without Panels. `PhysicalRooms.openWithNoRoom()` stops the search, hides the card (`layQuestion` asks nothing while `noRoom`), and takes every saved panel out of sight. It clears `seenThisOpening` and `revealed`, so only panels put up from now on stand; only the main window remains. A panel put up (`putUp`) stands before the reader in Edit & Move, as always. A saved panel of a kind toggled from the bar is brought before the reader in Edit & Move (`standBeforeReader`, `madeNow`). Anchors the headset recognises meanwhile are noted and never settle a room. The next opening of the room (`trackingStarted`) looks for rooms again. **For testing, the default** (4 Dec 2026, Frode): while `PhysicalRooms.startsWithNoRoom` is true, `trackingStarted` calls `openWithNoRoom()` straight after its reset, so no room card is shown at all. A room can still be chosen from the bar's Room menu. Set it false to bring the room question back.

**The bar's Room menu reordered** (4 Dec 2026, Frode): Panels first, its first item **Main Panel** (opens the `library` window, the main panel), then Layouts, then the physical room's section (Scan for Room, Which Room Is This?, New Room Here…) last.

## Liquid Space — step 1: the store and the gathering (6 Dec 2026)

The architecture is `LIQUID-SPACE-ARCHITECTURE.md` at the repository's root (Frode: "a sculpture of knowledge … a store of concepts and documents which is curated by the user … quickly accessible from anywhere"; answered: one Space to start, based on Author's Map but very spatial, a variation on the cube with a central core that entries extend from, many views, floating as a special mode; the room Steps Back or Makes Space; an aside definition is also kept). Step 1, headset only (`Origami Text Vision/LiquidSpace.swift`, `LiquidSpaceTray.swift`):

- **Store**: `<community>/Liquid Space/` and a mirror at Application Support `Liquid Space/`; `space.json` (`{"format": "liquid-space/0.1", "title": "My Liquid Space"}`) written once; `entries/<id>.json` = `LiquidEntryRecord {id, events}`, events `{kind: added | relabelled | removed | restored, at (ISO 8601), device, entry?: LiquidEntryContent, label?, origin?}`. Copies merge by the union of their events (`merged(with:)`); an entry's state is its events in time order (`current`). Written to both copies through `NSFileCoordinator` (`.forMerging`, uniting what is on disk first); read from both off the main thread (`reload`). `LiquidEntryContent` (all optional but `type`, `title`): docID, documentTitle, doi, paragraph, quote, prefix, suffix, definition, source, latitude, longitude, url, text. Types: document, concept, passage, note, place, dataset, picture, link, person. Adding something already held (same reading; same reading and words; same term; same place and reading) adds nothing (restoring it if it was taken out).
- **Gathering — Add to Liquid Space**: first after Show on Globe in the selected words' system menu and after Note… in the selection dot's menu (a `passage`: reading, paragraph, words, prefix/suffix; origin `selection`); a hexagon-grid button after Set Aside under an open paper (a `document`; filled while held); **Liquid** on the reading's pad bar after Map (the reading; lit while held). Setting a definition card aside (`setAside`) also adds it as a `concept` (term, definition, source; origin `aside`).
- **Summoning**: `LiquidSpace.shared.root` (named `liquidSpace`) is added to the room once and kept through a cube's clearing (`DataCubes.staysWithCube`). The **Liquid Space** chit is always worn on the left arm (`liquidSpaceChipID`, also among the cube's solo chits) and toggles the **Tray** (`toggleTray`): a billboarded glass panel 65 cm ahead, 30 cm left, 15 cm below the eyes — title and count, filters All / Documents / Concepts / Passages / Places / Notes (with counts), the entries newest first (kind symbol, words — passages in quotes — and where from), a pinch unfurls (`unfurl`, set by the room: a place is also selected on a standing globe; a reading is opened if closed and turned to the paragraph, lit three seconds — `turnReading`; a link opens outside), ✕ takes it out with Undo.

## Liquid Space — step 2: the Sculpture (6 Dec 2026)

`Origami Text Vision/LiquidSculpture.swift` (`LiquidSculpture.shared`). **Sculpture** in the Tray's header (Furl Sculpture while it stands) stands one holder under Liquid Space's root, 1 m before the reader and 10 cm below the eyes, turned to face them, at its kept scale.
- **Core**: a glass sphere (PBR, roughness 0.05, clearcoat 1, 45 % opaque, radius 4.5 cm, collision 5 cm, `liquidCore`); over it a billboarded capsule "My Liquid Space · n entries"; under it the billboarded controls: − / + (scale ÷/× 1.25, 0.3–4), **Step Back** / Bring Room Back (`DataCubes.clearRoom`, unless a cube already clears the room), **Return All to Radial** (every hand-placed place let go; **Undo** in its place until the next placing), ✕ (furl). Drawn by the hand, the core carries the whole sculpture.
- **Entries**: the shown entries, newest first, at most 150 live cards. Each card (`liquidEntry:<id>`) is two faces of a 220 pt card (kind symbol, words — passages in quotes — and where from; accent rim when chosen) back to back, the one toward the reader shown each frame; collision 17 × 6 × 1.2 cm. Its place: the hand's (kept) or **Radial** — a Fibonacci sphere about the core, radius 0.3 + 0.025 √n m, squashed to 0.8 in height, the entries ordered by kind (document, concept, passage, place, note, person, dataset, picture, link) then by date so kinds stay together. A thin white line (0.8 mm, 35 %) runs from the core's surface to each card.
- **Hands**: a card drawn moves in the sculpture's own space (its turn and scale), its line following; released, its place is kept. A pinch chooses a card (again lets it go): **Open** (the entry unfurled, as from the Tray) and **Take Out** stand under it, outside its hit box. The fists carry the sculpture with whatever they carry.
- **Kept**: `sculptures/main.json` (`{placed: {id: [x, y, z]}, scale, modified}`) in the community copy and the mirror, the newer read on standing; written on every placing, scaling and furl. The entries' changes rebuild a standing sculpture (`LiquidSpace.publish`).

