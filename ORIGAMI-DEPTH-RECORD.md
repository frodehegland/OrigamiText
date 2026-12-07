# The depth record (`origami:depth`)

**Status:** draft 1.0, 7 December 2026. An additional record under §16.4 of the [profile](ORIGAMI-EPUB-PROFILE-1.0.md). Readers that do not know it ignore it (§16.3).

A depth record lets a publication say where its text stands *along z*. The text keeps its reading order in the xy plane. Each paragraph, or each part of a paragraph, is given a **layer**, and each layer sits at its own depth in front of or behind the text plane. A spatial reader can then show, seen from the side, what a flat page cannot: for example *when* the things told happen in the story, which version of a text a passage comes from, or how far a passage stands from its source.

The first use is story time in Butler's *Odyssey*. The present action sits on the plane, and the tales of Troy, the wanderings and myth recede behind it. Prophecy stands in front.

## 1. Declaring it

The record is a JSON file at the publication's root, declared in the package document like every record (§4.4):

```xml
<link rel="record" href="depth.json" media-type="application/json" properties="origami:depth"/>
```

The kind comes from `properties`, not from the file name. A publication carries at most one depth record.

## 2. The record

```json
{
  "format": "origami-depth",
  "version": "1.0",
  "describes": "urn:uuid:A394EBDF-8875-538A-88F2-A64B194E7716",
  "generator": "Author for macOS",
  "axis": { "name": "Story time", "behind": "Earlier in the story", "front": "Later in the story" },
  "spread": 1.0,
  "layers": [
    { "id": "troy",    "label": "Troy",    "detail": "The Trojan War", "position": -0.55, "color": "#FF6B45" },
    { "id": "present", "label": "Present", "detail": "The action of the poem", "position": 0, "color": "#ECE8DF" },
    { "id": "future",  "label": "Future",  "detail": "Prophecy, omen", "position": 0.25, "color": "#C6F26B" }
  ],
  "default": "present",
  "assignments": [
    { "ref": "H-F4B9DF08-5908-4AF5-816D-36774F7E5C65", "address": "16", "scope": "section", "layer": "wanderings" },
    { "ref": "P-429448A3-0143-4F29-8841-6110FFA2AD37-3", "address": "8D", "layer": "wanderings",
      "splits": [ { "at": "But as years went by, there came a time", "layer": "present" } ],
      "note": "Calypso's detention of Ulysses, then the gods' present decision" }
  ]
}
```

| Member | Required | Meaning |
|---|---|---|
| `format` | yes | Always `"origami-depth"`. |
| `version` | yes | `"1.0"`. |
| `describes` | yes | The publication's `dc:identifier`, as for every record (principle 13). |
| `generator` | no | What wrote the record. |
| `about` | no | Free text: who made the annotation, how, and how sure it is. |
| `draft` | no | `true` when the record is a rough draft: the AI that made it answered poorly and no one has said it was checked. A reader SHOULD say so. Absent means not a draft. |
| `axis` | no | What z means. `name` labels the axis; `behind` and `front` say what lies in each direction. |
| `spread` | no | The suggested total depth in metres. Defaults to `1.0`. |
| `layers` | yes | The layers, in any order (§3). |
| `default` | yes | The `id` of the layer that every element not otherwise assigned takes. It is normally the layer at position 0. |
| `assignments` | yes | Which elements take which layer (§4). May be empty. |

## 3. Layers

| Member | Required | Meaning |
|---|---|---|
| `id` | yes | Unique within the record. |
| `label` | yes | A short name for people ("Troy"). |
| `detail` | no | One line saying what the layer holds. |
| `position` | yes | Where the layer stands, as a fraction of `spread`: `0` is the text plane, negative is behind it (away from the reader), positive is in front. A reader places the layer at `position × spread` metres. |
| `color` | no | `#RRGGBB`. Readers choose a colour when it is missing. |

Positions SHOULD lie between −1 and 1. The layer at position 0 is the text plane: a reader draws faint marks there under the words that stand off it, so the text still reads as one page when seen from the front.

## 4. Assignments

Each assignment names one element by its stable id and gives it a layer.

| Member | Required | Meaning |
|---|---|---|
| `ref` | yes | The `id` of a block element in the content document (`<p>`, `<h1>`–`<h6>`, `<li>` and so on). |
| `address` | no | The element's positional address (§6.2), for people only. It MUST NOT be used to resolve the element, because addresses renumber when anything is inserted above. |
| `layer` | yes | A layer `id`. |
| `scope` | no | `"element"` (the default) or `"section"`. A section-scoped assignment on a heading gives its layer to the heading and to every element after it, up to the next heading of the same or a higher level. |
| `splits` | no | Changes of layer inside the element, in reading order. Each has `at`, an exact phrase in the element's text, and `layer`. From the first occurrence of `at` (searching from the previous split) to the next split, the words take that layer. |
| `note` | no | Why the element is placed where it is, shown beside it. |

**Precedence.** An element-scoped assignment wins over a section-scoped one, and a nearer heading wins over a further one. Everything else takes `default`.

**Words.** A reader assigns layers word by word: a word belongs to the split whose `at` begins at or before the start of the word.

**Robustness.** An assignment whose `ref` names no element, whose `layer` names no layer, or whose `at` is not found is skipped, and a reader SHOULD say so. The rest of the record still applies.

## 5. Readers

- A publication without a depth record may still be shown in depth: every element sits on the text plane (spread 0), and the reader's controls stay available.
- A reader MAY let the person change the spread, hide a layer, show only some layers, or bring one depth into focus. These are reader state and MUST NOT be written back into the publication (§10, §15).
- Assignments are authored data. They change only when the author or editor changes them, for example in Author, and are then written out again with the publication.

## 6. Associated records

A publication not made with a depth record can still be given one, outside it. Origami Text's Analyse Depth (on the Mac, in a book's row menu) writes the same JSON as an **associated record** in the library's community folder, never into the EPUB:

```
<community folder>/Depth/<book folder>.depth.json
```

`<book folder>` is the library's name for the book (`EPUBRecord.folder`), the same on every device. A reader looks for the publication's own record first and uses an associated one only when there is none. An associated record's `generator` names the reader that made it, and its `about` says that the author did not review it.

Author makes its depth record in Export ▸ EPUB ▸ AI Analysis ▸ Depth, where the writer reviews it, and writes it into the EPUB as §1 describes.

## 7. Relation to authored layouts

`map.views[].nodes[].z` in the interaction record (§10.3) places a node of a map in space. The depth record instead places the *text itself* along z, in named layers, so a reader can show or hide each layer and the person can see what each depth means. The two do not interact.
