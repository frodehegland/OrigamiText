# Liquid Space — architecture

*Draft, 6 Dec 2026. Frode: "I really would like to be able to build a sculpture of knowledge, like a literal sculpture in front of me when I am in the headset, in Origami Text … Origami needs to take on some of the role of Knowledge Space, and we need a store of concepts and documents which is curated by the user, with possible extensions into space when working on this. It needs to be quickly accessible from anywhere I am, no matter if I am reading or looking at many documents."*

Liquid Space is the reader's own gathering of knowledge — documents, Defined Concepts, passages, notes, places, data — kept apart from any one book or journal room, reachable in one gesture from wherever the reader is, and built, by hand, into a sculpture that stands in the room.

---

## 1. Principles

Taken from Knowledge Space (its CLAUDE.md) and Origami's own rules, and binding here:

1. **The person owns the space.** Nothing the reader placed is ever moved by an algorithm. Arranging helpers exist only as commands the reader asks for, and are undoable. Stability is what turns a layout into memory.
2. **Formality considered harmful.** Adding something is one gesture with no form: no naming, no category, no link type required. All of that can come later, if ever.
3. **Reference, don't copy.** A document or a Defined Concept in Liquid Space is a reference to the library's own; the concept library owns definitions, the library owns documents. Liquid Space keeps only what is its own: what was gathered, why (its origin), and where it stands.
4. **Always a way back.** Every entry knows where it came from — the book, the paragraph, the quote — and can open it there, lit (as Places does).
5. **Text is the point; legibility beats visualisation.** Entries read from any side (as Citations Behind now do).
6. **Never hide options conditionally; nothing at launch touches the network.**

Vocabulary (Knowledge Space's): **Entry** (not node), **Defined Concept**, **Summon**, **Sculpture**, **Unfurl / Furl**.

---

## 2. The store

### 2.1 Where

A folder in the community folder, so every device — headset, Mac, iPhone — sees one Liquid Space:

```
<community>/Liquid Space/
  space.json                 who made it, format version
  spaces/<space-id>.json     a named Space: its title, its order of entries
  entries/<entry-id>.json    one Entry each (§2.2)
  sculptures/<id>.json       one arrangement each (§2.3)
```

A mirror in Application Support, as Room Frames and Data Cubes keep, so the headset works when the folder is slow; read as both, newest of each item winning.

### 2.2 Entries

One file per entry, an **append-only event log** in the concept library's manner (`ConceptRecord`): two devices' copies merge by uniting their events, so nothing is lost when the headset and the Mac both add at once.

```json
{ "id": "e.8f3c…",
  "events": [
    { "kind": "added", "at": "2026-12-06T10:02:11Z", "device": "Vision Pro",
      "entry": { "type": "passage",
                 "document": { "identity": "doi:10.1145/…", "file": "ht26-21.epub", "title": "…" },
                 "paragraph": "p41", "quote": "…", "prefix": "…", "suffix": "…" },
      "origin": { "from": "selection", "docID": "…" } },
    { "kind": "relabelled", "at": "…", "label": "Engelbart's bootstrapping" },
    { "kind": "removed", "at": "…" }
  ] }
```

Entry types — open, an unknown type is kept and shown as its label:

| Type | References | Taken from |
|---|---|---|
| `document` | its identity (DOI → urn:uuid/isbn → sha256 → file name, as annotation sidecars name books — `isSameDocument`), title and authors kept as a snapshot | a card, a reading's bar, the shelf |
| `concept` | a Defined Concept's id in the library (never a copy) | a pill, a selection's definition, the glossary |
| `passage` | document identity + paragraph id + quote with prefix/suffix (the WebAnnotation selector the reader's highlights use) | a selection |
| `note` | its own text | the room's note pad, dictation |
| `place` | name, latitude, longitude, and the passage that names it | a globe or map point (Places) |
| `dataset` | document identity + dataset id + the cube's visual settings | a data cube |
| `picture` | document identity + figure path | an Images card |
| `link` | a URL (Interatlas, Liquid view, web) | a figure link, a pasted link |
| `person` | a name (and portrait, where the library has one) | Authors, People |

### 2.3 Spaces and Sculptures

- A **Space** is a named gathering (one to start, *My Liquid Space*; more when a project wants its own). It lists its entries; an entry can be in several.
- A **Sculpture** is one arrangement of a Space's entries — Knowledge Space's layouts, in 3D: its **core** (an entry id, or the Space itself), each entry's **attachment** (what it extends from: the core or another entry), its **View** (§5), and for the Sculpted view each entry's `{x, y, z, turn, scale}` in metres about the sculpture's own origin; plus **connections** beyond the attachments `{from, to, label?}`, entries set **floating** (with their place in the room), and the holder's size and scale. One Space with one Sculpture to start; more of each later.
- Per-item newest-wins with tombstones (Room Frames' merge), since two devices rarely move the same entry at once.
- Where the sculpture stands **in a physical room** is a world anchor per room, kept on the headset only (`PhysicalRooms`' way — anchors are per device). With no anchor for this room it is summoned before the reader.

### 2.4 Code

- **`LiquidSpace.swift`** — the format and store, Foundation only, coordinated reads and writes (`NSFileCoordinator`), shared by Mac, iPhone and headset, like `ConceptLibrary.swift`. Written so it can move into the LiquidKit package later, for Author, Liquid and Knowledge Space to read the same folder.
- **`LiquidSpaceModel`** — an `@Observable` per platform: the current Space, its entries resolved (a document entry to its library record, a concept to its definition), and `add(_:)`, `remove(_:)`, `place(_:)`, `connect(_:_:)`.
- **One command path**, Knowledge Space's `MapCommand` pattern: `LiquidSpaceCommand` (add, remove, move, connect, group, arrange…) — the hand, the menus, the AI (through `OrigamiLLM`) and undo all go through it.

---

## 3. Gathering: one verb, everywhere

**Add to Liquid Space** — the same words wherever a thing can be taken:

| Where | What it adds |
|---|---|
| Both selection menus in a reading | a `passage` (or a `concept` when the words are a Defined Concept, or a `place` when they are on a globe) |
| A document card's menu, a reading's bar | a `document` |
| A concept pill's menu; dragging a pill | a `concept` |
| A globe or map point | a `place` |
| A data cube's Edit panel | a `dataset` |
| An Images card, a figure | a `picture` |
| The Mac: context menus, drag onto the sidebar's Liquid Space | any of the above |

**In the headset, the gesture as well as the menu:** anything the hand is carrying — a lifted card, a pill, a quote — dropped on the **Liquid Space chit on the wrist** goes in. The chit swells as it is approached and the thing flies into it. Taking is then one movement, not a menu.

Nothing is asked. The entry's origin is recorded silently; labels, groups and connections come later, if the reader wants them.

---

## 4. Summoning: from anywhere

The headset room today is a journal's room: its cards, frames and sculptures are rebuilt with that room (`reload()`). Liquid Space must not be.

- **Its own root entity**, added to the room's content once and never cleared by a reload or a change of room — as `DataCubes.root` is. It stands beside a reading, the Hallway, a globe or a cube, and survives all of them.
- **One chit always worn on the left arm, *Liquid Space*** — the arm is the one thing present in every mode (the toolbar is often hidden). Also a toolbar button, and ⌥-click on the Mac.
- **Two depths, one pinch apart:**
  1. **Tray** — a compact shelf beside the hand (the latest entries first, the current Space's title, a search field). Pull an entry out into the room; drop things in. It does not disturb what is open. *Quick, while reading.*
  2. **Sculpture** — the whole current Sculpture stands before the reader (or where it was left in this room). The room is left as it is unless the reader asks it to step back (the cube's `clearRoom`, as an option, never forced). *Working on it.*
- **Pinch the chit again** — it furls back to the wrist (the cube's fold animation: entries fly home).

---

## 5. Sculpting

The sculpture is literal: objects in space the hands build.

**Its shape (6 Dec 2026, Frode): "a variation on the cube, with interactions like the map, where items will have a central core and will extend from it, with many different ways to view it, but some items can float in space but that is a special mode."** So:

- **A holder like the data cube.** The sculpture is one object in the room — summoned, carried by the fists, scaled and turned by two pinches in the air, folded home — exactly as a data cube is, and it shares the cube's machinery (holder, air pinch, fold, Edit panel, kept settings).
- **A core, and what extends from it.** At the sculpture's centre stands its **core** — the Space's title, or the Defined Concept or document the reader makes its heart. Every entry is attached: to the core, or to another entry, as a branch. Entries extend outward from what they hang on; moving a branch carries what hangs from it. This is Author's Map — nodes and the connections between them — made solid and grown outward from one centre.
- **Interactions like Author's Map.** Pinch to choose, choose several, move the chosen together; double pinch to unfurl; connect; hide and show by kind; the commands live on the chosen entry, never on a bare tap.
- **Many Views, like the cube's Shapes.** The same entries and attachments seen differently, chosen from the sculpture's Edit panel: **Radial** (branches out from the core in every direction — the default), **Tree** (the core at the foot, branches rising), **Rings** (each depth from the core a ring around it), **Timeline** (along an axis by date, still joined), **Kinds** (each kind of entry a sector), **Wall** (flat, Author's Map as it is in Author), and **Sculpted** (where the reader's own hands put each entry). Only Sculpted is the reader's own arrangement; the others are computed from the attachments, never overwrite it, and the reader can switch back at any moment.
- **Float — a special mode.** Chosen entries can be let go of the sculpture to float free in the room (Lift's way), still remembering what they hang on; Float is turned on on purpose and stands out while it is on.
- **Room: Step Back, or Make Space.** Summoning the sculpture leaves the room as it is; the reader may ask the room to **Step Back** (everything else recedes, as for a cube) or to **Make Space** (everything else spreads aside to open a clearing in the middle where the sculpture stands).

- **Entries as objects**, each recognisable at a glance: a document as its card (the room's own look) or a book; a Defined Concept as its glass pill; a passage as a quote slab; a note as a note card; a place as a small globe pin; a dataset as a closed cube; a person as a portrait. Each reads from either side.
- **Hands:**
  - Pinch and move — in all three dimensions, depth included; released, it stays (no coasting, no snapping).
  - Two hands — scale an entry, or a group.
  - **Connect** — hold one entry, pinch another with the other hand: a thread between them (Knowledge Space only let the AI connect; here it is the hand).
  - Fists — carry the whole sculpture (`FistGrab`), as everything in the room is carried.
  - Double pinch — **unfurl**: a document opens as a reading beside it, a passage opens its book at the paragraph, lit; a concept shows its definition.
- **Building material** (the "extensions into space"): plinths and levels to stand entries on, panels to stick them to (today's Room Frames' panels become a sculpture element), groups that move as one, labels the reader writes in the air; connections drawn as threads, only around what is chosen (Knowledge Space's rule, so a large sculpture stays legible).
- **Arranging helpers, asked for only**: align, distribute, stack, ring, by date — Knowledge Space's `MapLayouts` — and "Ask" (the model proposes an arrangement, applied as one undoable step).
- **Budget**: at most a few hundred live SwiftUI attachments (the Chandelier crashed the headset at ~900); entries far from the reader or beyond the budget are drawn as plain RealityKit geometry with their words baked to a texture, made live as the reader nears them (Knowledge Space's SphereWeave dropped attachments for the same reason).

---

## 6. Mac and iPhone

- A **Liquid Space** sidebar item: the current Space's entries as a list (by date added, by type), search, open, remove, relabel; drag in from anywhere.
- The Sculpture seen from above as a 2D plan (x, z) — positions can be nudged, never required.
- Gathering on the Mac and reading the sculpture in the headset is the expected loop.

---

## 7. Going outward

- **Concepts to the library**: a sculpture's Defined Concepts and their positions are mirrored to the concept library's own `layouts/liquid-space-<id>.json` (the unused cross-app home for positions), so Author, Liquid and Knowledge Space see the concept part.
- **A sculpture as a figure**: exported into an Origami EPUB as a scene (as `diagram.chandelier` is), and as a Liquid view link (`/liquid/`, `.liquidinfo` when large) — *Copy Sculpture as Citation*.
- **To Author**: through `AuthorMapExporter` as a Map layout ("Liquid Space").

---

## 8. What changes in what exists

| Today | With Liquid Space |
|---|---|
| Definition cards set aside beside a reading (memory only) | kept: setting one aside also adds it (a `concept`) |
| Lift (a passage floating, local only) | stays as is; *Add to Liquid Space* is the lasting form |
| Panels in Room Frames (members per journal room) | unchanged; later a panel can be pulled into a sculpture as an element |
| To Read, Pinned, Set Aside (reading states) | unchanged — they are about reading, not gathering |
| Concept library `layouts/` | used (§7) |

---

## 9. Building it — in steps, each usable

1. **The store and the verb.** `LiquidSpace.swift` and its model; *Add to Liquid Space* in the selection menus, card menus, pills, globe points; the **Liquid Space chit** on the left arm opening the **Tray** (a list, pull nothing out yet); the Mac's sidebar list. *Result: gather from anywhere, see it anywhere.*
2. **The Sculpture.** Entries pulled from the Tray stand in the room as objects; move, scale, persist; summon and furl; per-room anchor. *Result: a sculpture that is still there tomorrow.*
3. **Building.** Connect by two hands, groups, plinths and labels, unfurl back to the source; the wrist chit as a drop target.
4. **Helpers and the model.** Arrange commands, Ask, undo; the attachment budget and baked far entries.
5. **Outward.** Concept-library mirror, export as figure and link, Author.

---

## 10. Decisions wanted

Answered 6 Dec 2026:

1. **One Space to start**, more later; based on Author's Map, but very spatial.
2. **The chit always worn on the left arm.**
3. **The room: Step Back, or expand to Make Space in the middle.**
4. **Setting a definition card aside also adds it.**
5. **Liquid Space** it is.
