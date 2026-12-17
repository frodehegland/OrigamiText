# Origami EPUB Profile 1.0

**Profile identifier:** `https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0`
**Vocabulary:** `https://github.com/frodehegland/OrigamiText/blob/main/profile/vocab.md#`
**Revised:** 8 October 2026
**Status:** normative text frozen. Changes from here are errata.

---

## About this document

This is the definitive statement of the format. It is written to be
sufficient on its own: a developer with this document and the
conformance corpus should be able to write a conforming reader or writer
without reading the source of any existing implementation. Any point at
which a reader of this document must ask a question is a defect in this
document.

Keywords **MUST**, **MUST NOT**, **REQUIRED**, **SHOULD**,
**SHOULD NOT**, **MAY** are used as in RFC 2119. Sections marked **[I]**
are informative; everything else is normative.

Out of scope: reader annotations, highlights, notes, reading position
and reader-created spatial layouts. Those never appear inside a
publication (§15) and are governed by the W3C Web Annotation Data Model.

Appendix B states what the reference implementations currently do, which
is not the same as what this document requires.

Published with this document, in the same repository
(https://github.com/frodehegland/OrigamiText): `origami-schemas/`, the
JSON Schemas (§19.1) and the reference validator and extractor (§19.3);
and `origami-corpus/`, the conformance corpus (§20).

---

## 1. Scope and principles

An Origami EPUB is a conforming EPUB 3 publication that adds structured
semantic and interaction metadata while remaining readable as an
ordinary EPUB.

> **An Origami EPUB is an ordinary EPUB whose contents are sufficiently
> self-describing for richer reading systems to act on them.**

The following are normative. Where a later section appears to permit
something these forbid, these govern.

1. **Origami EPUB is EPUB.** A publication MUST remain a conforming
   EPUB 3.3 publication.
2. **Ordinary readers remain useful.** Removing or ignoring all
   Origami-specific metadata MUST NOT make the publication
   unintelligible or substantially incomplete.
3. **Standard semantics first.** Where HTML, EPUB Structural Semantics,
   DPUB-ARIA, MathML, Dublin Core, schema.org, or an established
   bibliographic representation is adequate, Origami MUST use it rather
   than define its own.
4. **Elements have Web-addressable identities.** The canonical address
   of an element is a content-resource path plus a fragment identifier.
5. **Extension metadata is explicitly discoverable.** Origami metadata
   MUST be declared through EPUB package mechanisms. A conforming reader
   MUST NOT depend on filenames.
6. **Controlled redundancy.** Metadata MAY be duplicated for
   resilience, discovery or degradation, but every duplication MUST have
   a declared authority and a stated equivalence rule (§12).
7. **Each fact has an authoritative representation.** Where a fact may
   appear in more than one place, precedence MUST be documented (§12.4).
8. **Metadata is versioned and validatable.** Every Origami JSON
   structure MUST be described by a published, versioned schema.
9. **Unknown optional metadata is safe.** A reader MUST ignore Origami
   properties and attributes it does not understand.
10. **The publication carries authored intent.** Authorial semantics and
    authored presentations MAY be embedded.
11. **Reader activity remains external.** Personal annotations,
    highlights, notes, reading position and reader-created layouts MUST
    NOT be written into a publication.
12. **No Origami semantics depend on scripting.** Removing scripts MUST
    NOT remove information a conforming Origami reader requires.
13. **Self-identifying records.** Every standalone Origami metadata
    record MUST identify its format, its version and the publication it
    describes.
14. **Metadata is visible to people.** A publication SHOULD carry a
    human-readable statement of what machine-readable metadata it has
    and where, and of its rights (§8.4), and where it carries one that
    statement MUST be true. Metadata that exists only in a
    hidden payload does not survive printing, copy-pasting, plain-text
    extraction, or a reading system that has never heard of this
    profile.
15. **Structure is separate from presentation.** A publication states
    what it *is* — its elements, its front matter, its relationships —
    and never how it must look. A renderer decides that, which is what
    lets one document be issued as a reflowable EPUB, a two-column
    paper, or a form no writer anticipated (Appendix C).
16. **Independent implementation is the test of openness.** A compatible
    implementation MUST be possible from this document and the
    conformance corpus alone.

---

## 2. Conformance

### 2.1 Conforming publication

A publication conforms when it is a conforming EPUB 3.3 publication
**and** satisfies every MUST in this specification that applies to
publications. Both are validated separately (§19) and both MUST pass.

### 2.2 Conforming reader

A reader conforms when it:

1. reads a conforming publication as an ordinary EPUB even if it
   implements no Origami feature;
2. discovers Origami metadata as in §17;
3. honours the precedence rules of §12.4;
4. ignores what it does not understand (§16.3);
5. never writes to the publication.

A conforming reader need not implement every feature. It MUST NOT
misrepresent a feature it does not implement — for example by showing a
figure's file name as its description.

### 2.3 Conforming writer

A writer conforms when it emits only conforming publications and applies
the export-time checks of §18.

---

## 3. Terminology

| Term | Meaning |
|---|---|
| **Work** | The intellectual publication, across editions and formats. |
| **Edition** | One citable publication of a work, identified by `dc:identifier`. |
| **Release** | One published state of an edition, identified by `dcterms:modified`. |
| **Artifact** | The exact bytes of one generated `.epub` file. |
| **Publication** | One EPUB file: one release of one edition. |
| **Element** | An addressable thing in a content document: paragraph, heading, figure, table, equation, note, glossary entry, bibliography entry. |
| **Content document** | An XHTML document in the spine. |
| **Semantic record** | The Visual-Meta JSON record (§9). |
| **Interaction record** | The Origami JSON record (§10). |
| **Bibliography record** | The BibTeX record set (§11). |
| **Carrier** | The element bearing a 3D figure's `data-model-*` attributes (§7.9). |
| **Address** | A content-resource path plus a fragment identifier (§6.1). |

---

## 4. Package structure

### 4.1 Container and package document

Ordinary EPUB. `META-INF/container.xml` names the package document,
which MUST declare `version="3.0"` — the package version retained by
EPUB 3.x — and a `unique-identifier`.

A publication MUST declare a `prefix` for any vocabulary it uses that
EPUB does not predeclare:

```xml
<package xmlns="http://www.idpf.org/2007/opf" version="3.0"
         unique-identifier="pub-id" xml:lang="en"
         prefix="origami: https://github.com/frodehegland/OrigamiText/blob/main/profile/vocab.md#
                 cc: http://creativecommons.org/ns#">
```

`dcterms:`, `schema:` and `a11y:` are predeclared by EPUB and need no
entry. A publication SHOULD NOT declare a prefix it does not use.

### 4.2 Profile declaration

```xml
<meta property="dcterms:conformsTo">https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0</meta>
```

REQUIRED. The value is the profile identifier, whose last path segment
is `MAJOR.MINOR`. It resolves to human-readable documentation — the
`profile/1.0` folder of the public repository, which leads to this
document — but a reader MUST NOT require network access to interpret a
publication.

**The first identifier.** Publications written before 8 October 2026
declare `https://origamitext.org/profile/1.0` and bind `origami:` to
`https://origamitext.org/vocab/`. That domain was never registered, so
neither resolves; both name this same profile and vocabulary. A reader
MUST treat `https://origamitext.org/profile/MAJOR.MINOR` exactly as the
identifier above with the same `MAJOR.MINOR`, and the old vocabulary as
this one. A writer MUST declare the current identifiers, and a validator
reports the first ones as a warning, not an error.

A publication MUST NOT use `origami:profile`.

### 4.3 Identity

Five levels, three of which appear in the file.

```
Work  ──────────────►  urn:uuid, named by dcterms:isVersionOf
  │
  ├── Edition ──────►  dc:identifier
  │     │
  │     ├── Release ►  dcterms:modified, optionally schema:version
  │     │     │
  │     │     └── Artifact ►  SHA-256 over the .epub bytes (external)
  │     │
  └── Element ──────►  XHTML id (§6)
```

```xml
<dc:identifier id="pub-id">urn:uuid:97d7808d-d373-4ba7-a350-f6a7895c8811</dc:identifier>
<dc:title>Origami Text (gloss)</dc:title>
<dc:language>en</dc:language>
<meta property="dcterms:modified">2026-09-24T09:30:57Z</meta>
<meta property="dcterms:isVersionOf">urn:uuid:0f2c6a51-…</meta>
<meta property="schema:version">author revision 3</meta>
<link rel="dcterms:replaces" href="urn:uuid:5a1c…"/>
```

**Work** — `dcterms:isVersionOf`. REQUIRED. A `urn:uuid:`. Every edition
of one work MUST carry the same value; a first edition still carries it.
A writer MUST generate it once, when a document is created, and MUST NOT
regenerate it.

**Edition** — `dc:identifier`. REQUIRED. A publication MUST assign a new
`dc:identifier` when the content is **significantly** revised, and MUST
NOT change it for a minor revision — a metadata correction, a
typographical fix, an erratum. EPUB 3.3 §5.5.3.1.1: *"Significant
revision, abridgement, etc. of the content requires a new unique
identifier."* Changing it on every export makes each corrected comma a
new publication that nothing already citing it can find.

**Release** — `dcterms:modified`. REQUIRED, and MUST be updated whenever
the publication changes at all, as EPUB 3.3 §5.5.5 requires. Two
releases of one edition share a `dc:identifier` and differ here.

**Release label** — `schema:version`. OPTIONAL. A human-meaningful
string or number: `author revision 3`, `accepted manuscript`, `2`.
schema.org defines `version` as accepting Text or Number, meaning the
version of the work embodied by the resource.

**Artifact** — a SHA-256 over the `.epub` bytes, which **MUST NOT
appear inside the publication**: a file cannot contain its own hash
(§13).

**Element** — the XHTML `id` (§6).

`dcterms:replaces` / `dcterms:isReplacedBy` — OPTIONAL, naming another
**edition's** `dc:identifier`, for supersession and retraction.

A publication **MUST NOT** use `dcterms:hasVersion` to carry a revision
label. DCMI defines it as *a related resource that is a version, edition
or adaptation of the described resource* — a relation to a resource,
with non-literal values intended. A publication MAY use it for that
documented purpose.

A publication MUST NOT define `origami:work`, `origami:supersedes` or
`origami:replaces`.

#### 4.3.1 What the levels answer **[I]**

| Question | Answered by |
|---|---|
| Is this the same intellectual work? | `dcterms:isVersionOf` |
| Is this the same citable publication? | `dc:identifier` |
| Is this a newer state of that publication? | `dcterms:modified` |
| Which revision, in human terms? | `schema:version` |
| Are these the same bytes? | the artifact digest (external) |
| Is this the same passage? | the element address plus a quote selector (§6.4) |

An annotation made against one release of an edition applies to another
release of the **same** edition without inference, because the edition
is the same publication. Across editions it is an inference, and §6.4
governs.

### 4.4 Metadata discovery

Every Origami metadata record MUST be declared in the package metadata
using the EPUB `record` link relation, and the `properties` attribute is
**REQUIRED**:

```xml
<link rel="record" href="visual-meta.json"
      media-type="application/json"
      properties="origami:visual-meta"/>
<link rel="record" href="origami.json"
      media-type="application/json"
      properties="origami:interaction"/>
<link rel="record" href="references.bib"
      media-type="application/x-bibtex"
      properties="origami:bibliography"/>
```

| `properties` value | Record |
|---|---|
| `origami:visual-meta` | the semantic record (§9) |
| `origami:interaction` | the interaction record (§10) |
| `origami:bibliography` | the bibliography record (§11) |

A record's kind MUST be determined from `properties`.

**`media-type` MUST NOT determine a record's kind.** The semantic record
and the interaction record are both `application/json`, so the media
type cannot distinguish the two records it would most need to. A reader
MUST NOT determine a record's kind from its filename.

Where a reader cannot determine a kind because there is no `properties`
value to read — a pre-1.0 file, or a record found by §17.2 — it MAY read
the record's mandatory self-identification block (§9.1, §10.1) and take
the `format` value it finds there. A record stating its own kind is a
legitimate fallback; guessing from the media type is not.

A reader MUST ignore a `<link rel="record">` whose `properties` it does
not recognise, and MUST NOT fall back to its self-identification: an
unrecognised value is a kind this reader does not implement (§16.3), not
a kind it failed to read.

#### 4.4.1 A record is a linked resource, not a publication resource

EPUB 3.3 §1.4 defines the two kinds of resource:

> **publication resource** — "A resource that contains content or
> instructions that contribute to the logic and rendering of an EPUB
> publication."
>
> **linked resource** — "A resource that is only referenced from a
> package document link element (i.e., not also used in the rendering of
> an EPUB publication)."

and §3.1.1, of linked resources:

> "Unlike publication resources, they are not listed in the package
> document manifest."

An Origami metadata record contributes nothing to rendering. It is
therefore a linked resource:

1. A record declared by `<link rel="record">` **MUST NOT** also appear
   as a manifest `<item>`. EPUBCheck reports this as **`OPF-067`**:
   *"The resource … must not be listed both as a `link` element in the
   package metadata and as a manifest item."*
2. A record **MUST NOT** be referenced from any content document, since
   that would make it contribute to the rendering and so cease to be a
   linked resource. This forbids `<link rel="describedby">` in a content
   document's `<head>` (§7.12).
3. Linked resources do not require fallbacks (§3.1.1), so a record needs
   none despite `application/json` and `application/x-bibtex` not being
   core media types.

Rules 2 and 3 are not tool-enforced: a publication can violate them and
still pass EPUBCheck. They rest on the normative text, and §19's
validator exists partly for this reason.

#### 4.4.2 Records MUST NOT live in `META-INF/`

EPUB 3.3 reserves `META-INF` for `container.xml`, `signatures.xml`,
`encryption.xml`, `metadata.xml`, `rights.xml` and `manifest.xml`, and
states:

> "EPUB creators MUST NOT reference files in the `META-INF` directory
> from an EPUB publication."

A `<link rel="record" href="../META-INF/visual-meta.json">` is precisely
such a reference. Records therefore **MUST NOT** be placed in
`META-INF/`, and MUST live alongside the other content resources.

This is stated explicitly because `META-INF` is an inviting place for
container-level metadata, because EPUBCheck does not catch it, and
because the colophon (§8.4) states these paths in human-readable text —
so getting them wrong tells every reader of the publication to look
somewhere the files are not.

### 4.5 Manifest and fallbacks

All publication resources MUST appear in the manifest; metadata records
MUST NOT (§4.4.1).

**A fallback is required exactly where EPUB 3.3 requires one, and not
otherwise.** §3.5.1 requires a content fallback for a foreign resource
"when the elements that reference them do not have intrinsic fallback
capabilities", and §3.4 defines **exempt resources** which "[do] not
require a fallback" — among them data files that are neither referenced
from a spine `itemref` nor embedded directly in a content document.

For 3D models:

| How the model is carried | Fallback |
|---|---|
| `<img>` poster bearing `data-model-src` (§7.9) | the poster is a core-media-type image and is what renders; a `fallback` to it is RECOMMENDED |
| a carrier with no poster (§7.9.5) | the model is an exempt data file: **no fallback required** |

```xml
<item id="img1"   href="images/model1-poster.png" media-type="image/png"/>
<item id="model1" href="models/model1.usdz"
      media-type="model/vnd.usdz+zip" fallback="img1"/>
```

A writer MUST NOT be prevented from exporting a posterless figure for
want of a fallback, and a validator MUST NOT report one.

**A content document containing MathML MUST declare it:**

```xml
<item id="paper" href="content/paper.html"
      media-type="application/xhtml+xml" properties="mathml"/>
```

Omitting this is EPUBCheck `OPF-014`. A content document containing a
script MUST likewise declare `properties="scripted"` (§14).

### 4.6 Accessibility metadata

REQUIRED: `schema:accessMode`, `schema:accessModeSufficient`,
`schema:accessibilityFeature`, `schema:accessibilityHazard`,
`schema:accessibilitySummary`.

A publication MUST NOT claim `alternativeText`, or a textual-only
`accessModeSufficient`, if any image lacks an accessible description. A
writer MUST withdraw the claim rather than weaken the definition, so
that the claim is trustworthy to a reader. See §7.9.6 for what counts as
a description when a caption is adjacent.

### 4.7 Rights

A publication SHOULD state its rights, and where it does the statement
MUST be machine-readable as well as human-readable. A scholarly document
whose licence exists only as a paragraph of prose cannot be filtered,
aggregated or reused with confidence by anything but a person reading
it.

None of these properties is REQUIRED: a meeting note or a personal
letter genuinely has no rights statement, and a writer MUST NOT be
prevented from exporting one. Their absence is a warning, not an error
(§18.2).

#### 4.7.1 What to declare

```xml
<dc:rights>© 2026 Copyright held by the owner/author(s).</dc:rights>
<meta property="dcterms:license">https://creativecommons.org/licenses/by/4.0/</meta>
<meta property="dcterms:rightsHolder">Association for Computing Machinery</meta>
<meta property="dcterms:accessRights">open access</meta>
<meta property="cc:attributionName">Frode Alexander Hegland</meta>
<meta property="cc:attributionURL">https://doi.org/10.1234/origami.2026.1</meta>
```

| Property | Use | Value |
|---|---|---|
| `dc:rights` | RECOMMENDED | The rights statement as a person would read it. Dublin Core: *"Information about rights held in and over the resource."* |
| `dcterms:license` | RECOMMENDED | **A URI** identifying the licence. Dublin Core: *"Recommended practice is to identify the license document with a URI."* |
| `dcterms:rightsHolder` | OPTIONAL | Who owns or manages the rights — frequently a publisher rather than the author. |
| `dcterms:accessRights` | OPTIONAL | Access or restriction status: `open access`, an embargo date, a classification. |
| `cc:attributionName` | OPTIONAL | The name attribution must credit. |
| `cc:attributionURL` | OPTIONAL | The URL attribution should point at. |

**`dcterms:license` MUST be a URI where one exists.** This is the
property that makes rights actionable:
`https://creativecommons.org/licenses/by/4.0/` can be compared, resolved
and reasoned about, where "Creative Commons Attribution" can only be
pattern-matched. **A reader MUST NOT infer a licence by searching
`dc:rights` for the name of one.**

`dcterms:license` is a sub-property of `dcterms:rights` in Dublin Core,
so the two compose: the prose says what a person needs to know, the URI
says what software needs to know, and neither replaces the other.

The two `cc:` properties exist because Creative Commons licences
**require** attribution, and a reader offering to copy a citation should
use the attribution the publication asks for rather than inventing one.
A writer SHOULD emit them when it declares a CC licence. A reader
building an attribution string SHOULD prefer them, and otherwise fall
back to `dc:creator`, `dc:title` and the licence URI.

#### 4.7.2 In the records

The semantic record MAY mirror the rights (§9.2); the package governs
(§12.4).

```json
"document": {
  "rights": "© 2026 Copyright held by the owner/author(s).",
  "license": "https://creativecommons.org/licenses/by/4.0/",
  "rightsHolder": "Association for Computing Machinery",
  "accessRights": "open access"
}
```

`rights` is prose; `license` is a URI.

**Compatibility.** Pre-1.0 publications put the whole prose rights block
in `document.license`. A reader MUST treat a `license` value that is not
a URI as `rights`, and MUST NOT present it as a licence identifier.

#### 4.7.3 Resources whose rights differ

A publication frequently carries third-party material under its own
terms — a 3D model from a repository, a figure reproduced by permission.
Where a resource's rights differ from the publication's, the writer
**MUST** state that in the publication's own text: in the figure's
caption, or in the colophon where there is one.

1.0 provides no machine-readable per-resource rights vocabulary. This is
deliberate: rights per resource is a general problem — images, audio,
video and datasets all have it — and a model-only answer would be the
narrow version of it. A general mechanism is expected in a later minor
version, which §16.4 already makes a compatible addition. Until then the
obligation is discharged in prose, which is where the attribution
requirement of a CC licence is satisfied anyway.

#### 4.7.4 Encryption

> **A conforming publication MUST NOT encrypt its content documents or
> its metadata records. Font obfuscation is permitted.**

This is a statement about what the format is for. §1.2 requires that an
ordinary reader remain useful and §1.16 makes independent implementation
the test of openness; neither survives a publication whose text cannot
be read without permission. A format whose whole argument is that a
document should explain itself cannot also permit its text to be locked.

Font obfuscation is exempted because EPUB uses `META-INF/encryption.xml`
for that as well as for digital rights management, and obfuscating an
embedded font is a licensing formality of typography, not a restriction
on reading.

`META-INF/rights.xml` MAY be present. It MUST NOT be the only place the
publication's rights are stated, and a reader MUST NOT be required to
consult it in order to read the publication.

### 4.8 Reference file layout **[I]**

Not normative. A writer MAY use any paths; a reader MUST follow the
manifest and the package links.

```
mimetype                       stored, first in the archive
META-INF/container.xml
OEBPS/content.opf
OEBPS/content.xhtml            body
OEBPS/backmatter.xhtml         glossary, bibliography, endnotes, colophon
OEBPS/nav.xhtml
OEBPS/origami.css
OEBPS/visual-meta.json         semantic record
OEBPS/origami.json             interaction record
OEBPS/references.bib           bibliography record
OEBPS/images/…
OEBPS/models/…
```

---

## 5. Scholarly front matter

A scholarly publication carries apparatus a general EPUB does not: who
wrote it and where they work, what venue it appeared in, how it asks to
be cited, what it is about in a controlled vocabulary. This section
exists so that apparatus is **metadata a renderer can place**, not text
a renderer has to recognise.

That distinction is the whole of §1.15. A renderer producing a
two-column paper must put the subject classification at the foot of
column one and the abstract above both columns. It can do that with
fields. It cannot do it with a paragraph that happens to begin
"CCS Concepts:".

### 5.1 Where each part lives

| Part | Package | Semantic record |
|---|---|---|
| Author names | `dc:creator`, one each | `document.authors[].name` |
| Affiliation, email, ORCID | — | `document.authors[]` |
| Subtitle | — | `document.subtitle` |
| Abstract | — | `document.abstract` |
| Venue | `dcterms:isPartOf` | `document.publication` |
| Journal | a further `dcterms:isPartOf` | `document.journal` |
| DOI | a second `dc:identifier` | `document.doi` |
| ISBN | — | `document.isbn` |
| Keywords | `dc:subject`, one each | `document.keywords` |
| Subject classification | — | `document.ccsConcepts` |
| Publisher's self-citation | — | `document.acmReference` |

Per-author affiliation, email and ORCID have no EPUB property. They live
in the record rather than being invented in the package.

```xml
<dc:creator>Bob Rimington</dc:creator>
<dc:creator>Charlie Hargood</dc:creator>
<meta property="dcterms:isPartOf">37th ACM Conference on Hypertext and Social Media</meta>
<dc:identifier>10.1145/3800935.3830844</dc:identifier>
<dc:subject>Locative Hypertext</dc:subject>
```

`dcterms:isPartOf` is "a related resource in which the described
resource is … included", which is what a proceedings is — and a
journal, which is why a paper in both carries two. `document.journal`
says which of them is the journal, and is what makes the colophon's
self-citation (§8.4.2) an `@article` with a `journal` field rather than
an `@inproceedings` with a `booktitle`. The DOI is a
second `dc:identifier`, which EPUB permits — only one identifier is the
`unique-identifier` — and which catalogues already read.

### 5.2 Authors

```json
"authors": [
  { "name": { "value": "Bob Rimington", "lang": "en" },
    "affiliation": "University of Southampton, Southampton, UK",
    "email": "e.m.rimington@soton.ac.uk",
    "orcid": "0000-0002-1825-0097" },
  { "name": { "value": "Charlie Hargood", "lang": "en" },
    "affiliation": "Bournemouth University, Poole, UK" }
]
```

**One entry per person, in the order the publication prints them.** A
writer MUST NOT join several names into one entry. It renders acceptably
and is useless for everything else: an affiliation cannot be attributed,
a citation cannot be built, authors cannot be counted, an ORCID cannot
be matched.

`orcid` is the bare identifier — `0000-0002-1825-0097` — not a URL. A
renderer builds the URL when it wants a link.

`affiliation` is the line as printed. A renderer that needs it broken
into institution, city and country reads it from the end, which is the
only part whose position is reliable.

**Compatibility.** Pre-1.0 publications carry `authors` as an array of
strings, sometimes with several names in one string, alongside three
parallel dictionaries keyed by display name: `author-affiliations`,
`author-emails`, `author-orcids`, plus an unattributed `affiliations`
array. A reader MUST accept those forms. A writer MUST NOT emit them:
keying by display name breaks when two authors share a name, when a name
is spelled differently in two places, and when a name contains a comma.

### 5.3 Subject classification

```json
"ccsConcepts": [
  "Human-centered computing → User studies",
  "Human-centered computing → Mixed / augmented reality"
]
```

One concept per entry, as printed, with `→` between the levels of the
path. The member is named for ACM's Computing Classification System
because that is the vocabulary in use; a publication using another
controlled vocabulary MAY use the same member, and a reader MUST NOT
assume the terms are ACM's.

A publication **MUST NOT** also carry these as body text. Where a
pre-1.0 publication does — a paragraph beginning "CCS Concepts:" — a
reader MAY recognise it, and a writer converting such a file SHOULD move
it into this member and remove the paragraph.

### 5.4 The publisher's self-citation

```json
"acmReference": "Bob Rimington, Jack Brett, and Charlie Hargood. 2026. Linked Locative Ludonarrative and Heritage Hypertext Harmonies. In Proceedings of the 37th ACM Conference on Hypertext and Social Media (HT ’26). ACM, New York, NY, USA, 10 pages. https://doi.org/10.1145/3800935.3830844"
```

**Verbatim.** This is the reference the publisher asks the publication to
be cited by. A writer MUST NOT rebuild it from the title and authors,
MUST NOT normalise its punctuation, and MUST NOT correct its
capitalisation. A publication that does not have one MUST omit the
member: a renderer can construct a citation, and a constructed one is
honestly a construction, where a silently-reformatted one misrepresents
the publisher.

### 5.5 Languages, scripts and alternate forms

**Stable structure, multilingual content, localized presentation.**

All Origami metadata property names are invariant machine identifiers
and **MUST NOT** be localized: a Chinese publication's record says
`"title"`, never `"标题"`. Human-language metadata values **SHOULD** be
recorded in the language and script of the source. Transliteration and
translation **MUST** be represented as additional forms and **MUST NOT**
replace the original form. Language and script **SHOULD** be identified
with BCP 47 language tags — `zh-Hans`, `zh-Hant`, `ru`, `ar`, `ja`,
`sr-Cyrl`, `sr-Latn` — which name the script where the script is what
tells two forms apart.

Applications **MAY** localize metadata property labels for presentation,
but such localization **MUST NOT** alter the underlying metadata
vocabulary.

Where several linguistic or script representations of the same value
exist, the original-script form **SHOULD** be the primary value, and
additional representations **MAY** be given with an explicit
`relation`: `transliteration`, `translation` or `display`. The
vocabulary is open; a reader MUST keep an unknown relation as written.

```text
value      = what the source says
lang       = language and script of the value
relation   = why another representation exists
```

#### 5.5.1 The publication's language

`dc:language` in the package, the `xml:lang` and `lang` of every content
document's root, and `document.language` in the semantic record carry
the same tag: the language the publication's own values are written in.
A writer **MUST NOT** assume English. Where the source states no
language, a writer SHOULD determine it from the text, and MUST write
`und` (undetermined) rather than guess when there is no text to tell
from. A value in another language than the publication's carries its
own tag, on the element that shows it and in its record value.

#### 5.5.2 In the records

Every human-language value in the semantic record's `document` — `title`,
`subtitle`, `abstract`, `publication`, `journal`, and each author's `name` — is an
object that says what it is: `value`, what the source says; `lang`, the
language and script it says it in (REQUIRED); and `alternate`, the other
forms, each with the `relation` that says why it exists. The shape is the
same for every such value, so a parser always meets the same keys.

```json
"document": {
  "language": "zh-Hans",
  "title": {
    "value": "数字文本与知识组织",
    "lang": "zh-Hans",
    "alternate": [
      { "value": "Shuzi Wenben yu Zhishi Zuzhi",
        "lang": "zh-Latn", "relation": "transliteration" },
      { "value": "Digital Text and Knowledge Organization",
        "lang": "en", "relation": "translation" }
    ]
  },
  "abstract": {
    "value": "本文讨论数字文本在扩展现实中的知识组织方式……",
    "lang": "zh-Hans",
    "alternate": [
      { "value": "This paper discusses…", "lang": "en", "relation": "translation" }
    ]
  },
  "authors": [
    { "name": {
        "value": "王小明",
        "lang": "zh-Hans",
        "alternate": [
          { "value": "Wang Xiaoming", "lang": "zh-Latn", "relation": "transliteration" }
        ] },
      "orcid": "0000-0000-0000-0000" }
  ]
}
```

`value` is always the original. An `alternate` entry has `value`,
`relation` (both REQUIRED) and `lang`. A name distinguishes, where known:
the original-script name, its transliteration, a display form, and the
ORCID — which is what lets one person be matched across 王小明, Wang
Xiaoming and Xiaoming Wang.

A plain string anywhere else in the records — a keyword, a heading's
text, a concept's name — is in the language of `document.language`. A
record that needs another language for one of them uses the same object.

A citation entry (§9.5) carries the cited work's `lang` and its title's
`alternate` forms. BibTeX has no place for them; the title itself stays
in the bibliography record, in its own script (§11).

**Reading.** A reader MUST accept a plain string for any of these values —
what exports before §5.5 wrote — and read it as being in
`document.language`, or the package's `dc:language`. A writer MUST NOT
emit the plain form.

#### 5.5.3 Presentation **[I]**

The content document shows the original first and each alternate after
it, marked with its own `lang` and `xml:lang` and with
`data-origami-relation` naming why it is there: a transliterated and a
translated title under the `<h1>`, a transliterated name after the name,
a translated abstract as its own abstract section headed in its own
language. A reference to a work in another language keeps its title in
that language, marked as such, with a translation after it in brackets.
Headings a writer adds of its own — Abstract, Keywords, References,
Contents — are set in the publication's language.

A publisher's rendering (Appendix C) sets translations the way the
publisher's class does: `acmart`'s `language=` options with
`\translatedtitle` and the `translatedabstract` environment.

---

## 6. Addressing

### 6.1 The canonical address

The canonical address of an element is the **content-resource path
relative to the package document, plus a fragment identifier**:

```
content.xhtml#P-F93D1917-2745-431C-9667-43C3203314BF
backmatter.xhtml#gloss-97887240-D108-40BE-A12F-C022A5C2CE5B
```

**This is true whether the publication has one content document or
twenty.** An element's identity does not depend on how many other
documents happen to exist beside it:

```
content.xhtml#P-123      ← always this
P-123                    ← never this, as a canonical address
```

A form that is conditional on document count makes adding a second XHTML
resource — or merely adding a colophon — silently change the address of
everything already published.

A bare fragment identifier MUST NOT be assumed unique across the
publication and MUST NOT be used as a canonical address. It remains a
legitimate **compact representation inside a metadata record** whose
`document.defaultDocument` declares what it resolves against (§9.2):
that is a serialisation convenience within one file, not an identity.

A publication MAY contain any number of content documents. A writer MUST
NOT assume one; a reader MUST support many.

A reader **MUST NOT rewrite element ids** to disambiguate across
documents — prefixing them per chapter, for instance. A rewritten id is
not the id the publication published, so every citation, annotation and
metadata reference to it silently fails to resolve. Uniqueness across
documents is what the path is for.

### 6.2 Identifier syntax

Every element that may be cited, annotated, linked to, or referred to
from Origami metadata MUST carry an XHTML `id`.

```
id ::= prefix "-" UUID | any other NCName
```

An `id` MUST be a valid XML NCName, which in particular means it **MUST
NOT begin with a digit** — a bare UUID frequently does, which is what
the prefixes below are for. UUIDs are RFC 4122. Comparison of ids MUST
be case-sensitive and exact.

Registered prefixes:

| Prefix | Customary use |
|---|---|
| `P-` | a block in the reading flow: paragraph, figure, table placement, list item |
| `H-` | heading |
| `E-` | equation |
| `M-` | a 3D model's own handle (not an address) |
| `gloss-` | glossary entry |
| `bib-` | bibliography entry |
| `en-` | endnote |
| `st-` | stretchtext aside |

Two rules govern prefixes:

- **Software MUST NOT infer the semantics of an element from its id
  prefix.** Semantics come from the markup — `epub:type`, `role`, the
  tag name — never from the identifier.
- A writer MAY use other prefixes or none. The registered list is a
  convention for human legibility, not a type system.

`data-id` MUST NOT be emitted. A reader MAY accept it as an address for
pre-1.0 publications, and MUST prefer `id` where both exist.

A publication MAY additionally carry a **positional** address — `2B`,
meaning the second element of section 2 — but MUST NOT use it as an
identity, and MUST NOT put it in `id`. It renumbers whenever an element
is inserted above it, so every citation and annotation pointing at one
would silently move to a different element. Carry it as
`data-origami-address`, and in `structure.headings[].address` (§9.3).

### 6.3 Uniqueness

Ids MUST be unique within a content document, as XHTML requires. Ids
SHOULD be unique across the publication; a writer that reuses an id in
two documents MUST NOT rely on bare-fragment addressing anywhere.

### 6.4 Element identity across editions

**Keep the id** when the element remains the same logical element and
receives only typographical corrections, punctuation changes, formatting
changes, or wording changes that do not materially alter its assertion.

**Assign a new id** when the element is substantively rewritten, its
assertion changes materially, two elements merge, one element splits, or
its semantic role changes.

**Lineage is not identity.** A new element that replaces an old one does
not become it. A writer MAY record lineage in the semantic record
(§9.7). A reader MUST treat lineage as a claim rather than a fact.

**Annotation consequence.** An external annotation is attached exactly
to its original target in its original edition. Applying it to a later
edition is an *inference*. A reader that does so MUST be able to
distinguish, in its interface, an exact attachment from an inferred one.
An annotation SHOULD therefore combine the element address with textual
evidence — a quote selector with prefix and suffix, as the W3C Web
Annotation Data Model provides — rather than relying on lineage alone.

---

## 7. Content documents

### 7.1 General

Content documents are ordinary XHTML. Everything necessary to read the
publication MUST be present in them. Origami metadata adds meaning; it
never carries the text.

### 7.2 Body structure

```html
<h2 id="H-0979114B-5BB1-45B8-8E3B-736373BC80C5">Why EPUB Now?</h2>
<p id="P-68353888-1EA7-4D0B-A084-D9F8F6027523" data-origami-address="2B">
  <mark>We have long celebrated the pen…</mark> Socrates worried that…
</p>
```

- Headings are `<h1>`–`<h6>`.
- `<mark>` is authorial emphasis and part of the published text. A
  reader SHOULD render it distinctly and MUST NOT treat it as a reader
  annotation.
- **Marks published hidden.** A writer MAY publish its marks as plain
  text that the reader can choose to show — key words marked for
  skimming, say. Each `<mark>` then stays in the text, styled as the text
  around it (`style="background-color: transparent; color: inherit;"`),
  so a reader that knows nothing of this shows plain text, and the
  interaction record (`origami.json`) says so:

  ```json
  "presentation": { "marks": { "visible": false, "color": "#C0392B" } }
  ```

  `color` is OPTIONAL: the writer's own mark colour, as CSS `#RRGGBB`. A
  reader SHOULD open such a publication with the marks unmarked and
  SHOULD offer the reader a way to show them (drawn in `color`, or the
  reader's own mark style), overriding the elements' inline style. It
  MAY remember that choice per publication. Without `marks`, or with
  `"visible": true`, marks are shown as above. `presentation` may also
  carry `"header": false` (the text published without its header).
- Lists are `<ul>`/`<ol>` with `<li>`; a writer MAY give each `<li>` an
  id.

### 7.3 Citations

```html
<a epub:type="biblioref" role="doc-biblioref"
   href="backmatter.xhtml#bib-232A9EED-512F-40C7-AB46-AB086D49733B">[2]</a>
```

REQUIRED: `epub:type="biblioref"`, `role="doc-biblioref"`, and an `href`
resolving to a bibliography entry (§8.2). The href fragment's identifier
is the citation's key, and is the same key used in the bibliography
record (§11) and in `citations[].id` (§9.5).

**The key is the fragment without a leading `bib-`**: `#bib-232A9EED-…`
has the key `232A9EED-…`, and `#hegland2026` the key `hegland2026`. A
writer MUST write the bibliography entry's `id` as `bib-` plus the key,
or as the key itself where the key is already an NCName that does not
begin with `bib-`. A concept's `id` relates to its glossary entry the
same way, with `gloss-` (§9.4). This is the one place a reader removes a
prefix, and it removes it to recover an identifier, never to infer what
the element is (§6.2).

`data-citation-key` and `data-citation-number` MAY be present; both
duplicate information available elsewhere and a reader MUST NOT require
either.

### 7.4 Glossary references

A writer SHOULD NOT bake glossary references into the text. Which words
are a concept's terms is decided live, by the reader, from the concepts
the record carries (§9.4) and the glossary (§8.1): a definition added or
changed later then reaches every occurrence, and no occurrence is ever
cut out of the middle of a word. The concepts and the glossary are
written as before; only the in-text links are left out.

A reader MUST read a document that does carry them, as older ones do:

```html
<a epub:type="glossref" role="doc-glossref"
   href="backmatter.xhtml#gloss-97887240-D108-40BE-A12F-C022A5C2CE5B">Origami Text</a>
```

REQUIRED where present: `epub:type="glossref"`, `role="doc-glossref"`,
resolving href. A reader shows such a link as plain text and SHOULD
apply its own live mapping as though the link were not there.

### 7.5 Notes

```html
<a epub:type="noteref" role="doc-noteref"
   href="backmatter.xhtml#en-D16AD8DE-23E7-4FD1-9553-E8441AF49942">†</a>
```

### 7.6 Tables

The table stands in the flow as an ordinary `<table>`. It carries its own
address, points at its record, and MUST contain a complete static
rendering of its computed values, so a reader without table support
loses nothing.

```html
<table id="P-4C1E…" data-table-id="T-9A3F…">
  <caption>Papers per year, with a computed share.</caption>
  <thead><tr><th>Year</th><th>Papers</th><th>Share</th></tr></thead>
  <tbody>
    <tr><td>2024</td><td>120</td><td>0.48</td></tr>
  </tbody>
</table>
```

`data-table-id` names an entry in the interaction record's `tables`
(§10.2). Where it is absent, the element's `id` MAY be used as the key.

How the writer showed the table in a headset (*13 December 2026*), both
OPTIONAL, both also in the table's record entry:

| Attribute | Value |
|---|---|
| `data-table-display` | `table` — flat, as written — or `cube` — plotted as a data cube. Absent: `table`. |
| `data-table-view` | the cube's visual settings: a JSON object naming columns by the header row's names, exactly as a dataset's `data-dataset-view` (§7.13). Written only when it is a JSON object. |

A reader with data cubes opens a table shown as `cube` as a cube with
these settings, and MUST be able to show it flat; a reader without them
shows the table, which loses nothing.

The XHTML is authoritative for the table's **presented values**. The
interaction record is authoritative for its **formulas**. A reader that
recomputes MUST show that values are computed and MUST be able to return
to the document's own numbers.

### 7.7 Equations

MathML in the body is authoritative:

```html
<math xmlns="http://www.w3.org/1998/Math/MathML" id="E-71B2…"
      display="block" alttext="E = mc^2">
  <mrow><mi>E</mi><mo>=</mo><mi>m</mi><msup><mi>c</mi><mn>2</mn></msup></mrow>
</math>
```

A writer MAY additionally carry `data-latex` on the element; it is
**derived** and MUST agree with the MathML. The containing document MUST
declare `properties="mathml"` (§4.5).

#### 7.7.1 The equation index

An index of the publication's equations is OPTIONAL and exists for one
purpose: citing and copying an equation as text, which MathML alone
makes awkward.

**Its home is the semantic record, as `equations[]`** (§9.8), discovered
like every other record (§4.4).

```json
"equations": [
  { "id": "E-71B2…",
    "href": "content.xhtml#E-71B2…",
    "display": "block",
    "label": "1",
    "format": "mathml",
    "tex": "E = mc^2",
    "tex-sha256": "…",
    "mathml-sha256": "…",
    "converter": "latexml",
    "section": "content.xhtml#H-0979…",
    "heading": "Why EPUB Now?" }
]
```

`display` is `block` or `inline`; `format` is `mathml` or `latex`. The
checksums let a reader detect a damaged `tex` round trip; where a
checksum fails, **the MathML in the body governs** (§12.4). `tex` is a
derived representation (§12.3), not an authority.

`tex-sha256` is the SHA-256, in lowercase hex, of `tex` encoded as
UTF-8. A reader whose computed value differs MUST NOT use that `tex`.
`mathml-sha256` is computed over the writer's own serialisation of the
`math` element, which XML lets another tool re-serialise without changing
it; it is informative only, and a reader or validator MUST NOT reject an
equation because it does not match.

A reader that finds no index MUST be able to proceed: scanning the
content documents for `math` elements carrying an `id` yields the same
set, without the TeX. Being a `math` element is what makes something an
equation; the id only addresses it, and a reader MUST NOT require an id
prefix such as `eq-`.

A conforming publication MUST NOT carry the index as delimited text
inside a content document. Text delimiters are discoverable by no
package mechanism; a reader MAY accept that form for publications that
do not declare the profile (§17.2).

### 7.8 Figures

```html
<figure id="P-7AAA…">
  <img src="images/img1.png" alt="A cutaway of the turbine assembly."/>
  <figcaption>Figure 3. The turbine assembly, sectioned.</figcaption>
</figure>
```

Where the writer supplied no description, `alt` MUST be the empty string
and `<figcaption>` MUST be absent.

### 7.9 3D spatial figures

A 3D figure is a `<figure>` containing a **carrier** element that bears
every fact about the model in `data-model-*` attributes. The model file
is an ordinary publication resource.

**With a poster — the normal case:**

```html
<figure id="P-F93D1917-2745-431C-9667-43C3203314BF">
  <img src="images/model1-poster.png"
       alt="An apple, seen from the side."
       data-model-id="M-F93D1917-2745-431C-9667-43C3203314BF"
       data-model-src="models/model1.usdz"
       data-model-media-type="model/vnd.usdz+zip"
       data-model-filename="Apple_Free_USDZ.usdz"
       data-model-bytes="2940746"
       data-model-units="m"
       data-model-extent="0.3 0.2609 0.2878"
       data-model-up="Y"/>
  <figcaption>An apple, seen from the side.</figcaption>
</figure>
```

**Without a poster:**

```html
<figure id="P-…">
  <span data-model-id="M-…"
        data-model-src="models/model2.usdz"
        data-model-media-type="model/vnd.usdz+zip"
        data-model-filename="brain.usdz"
        data-model-bytes="8213004"
        data-model-up="Y">brain.usdz</span>
</figure>
```

**The carrier MUST NOT be a hyperlink to the model.** A reference from a
content document to a foreign resource is EPUBCheck `RSC-010`,
*"Reference to non-standard resource type found"*, and adding a manifest
`fallback` does not clear it. The carrier is therefore an ordinary
element bearing `data-model-src`, which is the profile's only normative
selector in any case.

The trade is worth stating: a reading system that knows nothing of this
profile cannot offer the file for download from the page. The model is
still a manifested resource, still in the package, and still
extractable — by a conforming reader (§7.9.7) or by unzipping, which the
colophon, where there is one, tells a person how to do (§8.4.3). An invalid publication would
be the worse bargain.

#### 7.9.1 Finding figures

**The single normative selector is `[data-model-src]`.** A reader MUST
locate 3D figures by that attribute, and MUST NOT rely on the element
being an `<img>`, on the file-name pattern, on the `<figure>` wrapper, or
on the presence of any `<model>` element. Attribute order is not
significant.

#### 7.9.2 Attributes

| Attribute | Required | Value |
|---|---|---|
| `data-model-src` | **yes** | path to the model, relative to the containing document |
| `data-model-id` | **yes** | the model's handle, `M-<UUID>`; not an address |
| `data-model-media-type` | **yes** | one of §7.9.3 |
| `data-model-filename` | **yes** | the writer's own file name, XML-escaped |
| `data-model-bytes` | **yes** | decimal integer, the size as published |
| `data-model-up` | **yes** | exactly `Y` or `Z` |
| `data-model-units` | no | when present, the literal `m` |
| `data-model-extent` | no | three numbers, space-separated, metres, `%.4g` |
| `data-model-reduced` | no | what was done, e.g. `textures:2048 quality:85` |
| `data-model-source-bytes` | no | decimal integer, size of the unreduced original |
| `data-model-source` | no | DOI or URL of the full-resolution original |

The `<figure>`'s `id` is `P-<UUID>` and `data-model-id` is `M-<UUID>`
with the same UUID. The **`P-` address** is what citations and links
resolve to; `M-` is the model's internal handle.

#### 7.9.3 Media types

| Extension | `media-type` |
|---|---|
| `usdz` | `model/vnd.usdz+zip` |
| `reality` | `application/x-reality` |
| `glb` | `model/gltf-binary` |

A reader MUST treat an unrecognised media type as "cannot display" and
fall back to the poster. `model/vnd.usdz+zip` is not IANA-registered;
match it exactly.

#### 7.9.4 Up-axis, units and extent

`data-model-up` is always emitted and a reader MUST trust it rather than
applying its own default. `Y` is USD's documented fallback where a layer
states no up axis; glTF and Reality are Y-up by definition.

`data-model-units` and `data-model-extent` appear **together or not at
all**. A reader MUST NOT infer a scale from one without the other.

When present, `data-model-extent` is the model's real-world bounding
size in metres as `x y z`. Parse by whitespace split; values are printed
with `%.4g`, so `0.02339` and `2.5e-05` are both possible. A reader
SHOULD present the model at that size.

When absent, the writer does not know the size and has not invented
one. A reader MUST use a neutral default of its own choosing and SHOULD
let the person adjust it. **Assuming metres for a model that never
stated them can build a hundredfold object; this is the one failure
worse than having no scale at all.**

#### 7.9.5 The poster

The poster is **editorial, not a thumbnail**: the writer opened the
model, turned it to the side worth showing, and captured that view.

1. A reader MUST show the poster as the figure's resting state.
2. A reader MUST NOT auto-render or auto-spin the model in its place.
3. Activation MUST be deliberate — a tap, a click, a visible
   affordance.
4. A reader SHOULD reserve the poster's box before substituting a live
   view, so the page does not jump.
5. The poster MUST be composited on the page colour with its alpha
   preserved, MUST NOT be given a frame, and MUST NOT be assumed square.

Where no poster exists the carrier is as shown above. A reader MUST
render it as an actionable figure, MUST NOT render an empty box, and
SHOULD NOT substitute a generated thumbnail without saying it is
generated.

#### 7.9.6 Description and accessibility

The `<figcaption>` is the primary description, and a reader SHOULD
prefer it.

The poster's `alt` and the `<figcaption>` MUST be **semantically
consistent** — they MUST NOT describe different things — but they need
not be identical. Repeating a visible caption verbatim in `alt` makes a
screen reader announce the same sentence twice, and W3C guidance
recognises adjacent text as a reason an image may carry `alt=""`.

A writer MAY:

- carry the same text in both, which is the simplest thing and remains
  conforming;
- write a shorter `alt` describing what the poster shows, with the
  `<figcaption>` carrying the fuller caption;
- carry `alt=""` where the immediately adjacent `<figcaption>` already
  conveys the information.

Where the writer wrote no description at all, `alt` is the empty string
and there is **no `<figcaption>`**. A reader **MUST NOT** substitute
`data-model-filename` as alternative text: `turbine_v3_final.usdz` is
not a description, and presenting it as one asserts an accessibility the
publication does not have. A reader MAY show the file name as a visible
label, which is a different act.

A publication MUST NOT claim `alternativeText` (§4.6) on the strength of
an empty `alt` unless every such image has an adjacent caption.

#### 7.9.7 Extraction

A reader MUST NOT transcode, recompress or rewrite a model when
extracting or exporting it. It MUST offer the bytes unchanged, under the
name in `data-model-filename` — which is **not** the name inside the
package.

#### 7.9.8 Reader algorithm for one figure

1. Select the elements matching `[data-model-src]`.
2. Read the attributes of §7.9.2. Optionally join to the interaction
   record's `models` entry by `data-model-id`; the carrier governs
   (§12.4).
3. Resolve `data-model-src` against the containing document and confirm
   the resource exists.
4. Check `data-model-media-type` against what can be rendered. If it
   cannot, stop and keep the poster.
5. Render the poster as the resting state (§7.9.5).
6. Show `<figcaption>`, else nothing (§7.9.6).
7. On deliberate activation, present the model: apply `data-model-up`
   always; apply `data-model-extent` in metres only with
   `data-model-units="m"` beside it, otherwise an adjustable neutral
   default.
8. Offer `data-model-source` where present; warn on `data-model-bytes`
   before a large transfer on a metered connection.
9. Offer extraction of the unmodified file under `data-model-filename`.

### 7.10 Stretchtext

Contracted text: a marker in the running text, and the hidden content in
an `<aside>` immediately after the enclosing block.

```html
<p id="P-…">Visible text
  <a class="ot-stretchtext" role="button" aria-expanded="false"
     aria-controls="st-ABC123" href="#st-ABC123">››</a> …
</p>
<aside class="ot-stretchtext-content" id="st-ABC123" hidden="hidden">
  <p>The contracted passage.</p>
</aside>
```

- The **presence** of the `hidden` attribute is the state;
  XHTML-style `hidden="hidden"` is the serialisation.
- A reader that toggles it MUST keep `aria-expanded` in sync and MUST
  NOT navigate.
- The aside's content is part of the publication: it MUST be included in
  full-text search and in extraction.
- Stretchtext MUST NOT nest.
- The interaction record MAY carry a `stretchtext` index (§10.4).

An unaware reader shows the visible text and, because the aside is
`hidden`, does not show the contracted passage — acceptable degradation
under §1.2, because the passage is by authorial intent secondary.

### 7.11 Cross-document quote links

A passage that quotes or transcludes another publication MUST carry the
relationship in the **semantic record** (§9.6), naming the target's
**edition identifier** and the target's **address**:

```json
{ "rel": "cites",
  "fromAddress": "content.xhtml#P-68353888",
  "toEdition": "urn:uuid:5a1c…",
  "toAddress": "content.xhtml#P-9F2A…",
  "quotedText": "the quoted words" }
```

That is the durable representation and the only one required. It
identifies the target by identity rather than by location, which is what
makes it resolvable: a reader looks the edition up in whatever library
it has.

**In the content document**, a publication MUST NOT rely on a relative
URL reaching into another EPUB. A relative URL resolves inside the
containing publication's own container; EPUB defines no such traversal.
Instead:

- where the target has a **public Web URL**, link to that;
- otherwise link the visible citation to its **own bibliography entry**,
  exactly as any other citation (§7.3) — which is what a reader without
  the target publication can act on anyway;
- either way, the writer MAY mark the relationship with
  `data-origami-rel="cites"` or `"transcludes"`.

```html
<a epub:type="biblioref" role="doc-biblioref"
   href="backmatter.xhtml#bib-232A9EED"
   data-origami-rel="cites">"the quoted words" (Author, Year)</a>
```

`origamitext://open/<edition-id>#<element-id>` MAY be carried as a
convenience action, in `data-origami-action` or in the semantic record.
It MUST NOT be the only representation: a reader that does not know the
scheme MUST still be able to determine the target from §9.6.

### 7.12 Discovery hints

A content document MAY declare the profile in its `<head>`. The href is
an external identifier rather than a package resource, so this is safe:

```html
<link rel="profile" href="https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0"/>
```

A content document **MUST NOT** reference a metadata record with an
XHTML `<link>`, `rel="describedby"` included: it would make the record
contribute to the rendering and so require a manifest entry §4.4.1
forbids, and a reading system may legitimately treat a reference to an
undeclared resource as an error.

A writer MAY instead embed a **small discovery record** — pointers only,
never a copy of the semantic graph:

```html
<script type="application/json" id="origami-metadata-discovery">
{
  "format": "origami-text",
  "profile": "https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0",
  "metadata": [
    { "kind": "visual-meta",  "href": "visual-meta.json", "mediaType": "application/json" },
    { "kind": "interaction",  "href": "origami.json",     "mediaType": "application/json" },
    { "kind": "bibliography", "href": "references.bib",   "mediaType": "application/x-bibtex" }
  ]
}
</script>
```

A pointer inside a JSON string is not an XHTML resource reference and
does not make the record contribute to the rendering, so this does not
breach §4.4.1. Both hints are **supplementary**: the package (§4.4)
remains authoritative, because many HTML-to-text pipelines discard
`<head>` and `<script>`. A writer that wants no argument about it may
omit the block; §8.4's colophon, where present, already tells a human
reader that the metadata exists.

### 7.13 Datasets

*(4 December 2026.)* A **dataset** is a large table of data published as
a file — a spreadsheet too big to stand in the page as a §7.6 table. It
is a `<figure>` whose **carrier** bears every fact about the data in
`data-dataset-*` attributes; the data file is an ordinary publication
resource under `datasets/`. The page shows what the data is — its title,
its dimensions and a preview of its first rows — so any reading system
shows something true; a conforming reader offers the whole of it (a
large interactive table on a desktop, a data cube in a headset).

```html
<figure id="P-6A0E…" class="dataset">
  <table class="dataset-preview"
         data-dataset-id="D-6A0E…"
         data-dataset-src="datasets/dataset1.csv"
         data-dataset-media-type="text/csv"
         data-dataset-filename="co2-by-country.csv"
         data-dataset-bytes="4812331"
         data-dataset-rows="48213"
         data-dataset-columns="12"
         data-dataset-fields='[{"name":"Year","kind":"date"},{"name":"Country","kind":"text"},{"name":"CO2 (Mt)","kind":"number"}]'>
    <caption>CO₂ by country — 48,213 rows × 12 columns</caption>
    <thead><tr><th>Year</th><th>Country</th><th>CO2 (Mt)</th>…</tr></thead>
    <tbody><tr><td>1750</td><td>United Kingdom</td><td>9.35</td>…</tr> …</tbody>
  </table>
  <figcaption>CO₂ by country</figcaption>
</figure>
```

**The carrier MUST NOT be a hyperlink to the data file**, for the reason
§7.9 gives (EPUBCheck `RSC-010`). The single normative selector is
**`[data-dataset-src]`**; a reader MUST NOT rely on the element being a
`<table>` or on the file-name pattern.

#### 7.13.1 Attributes

| Attribute | Required | Value |
|---|---|---|
| `data-dataset-src` | **yes** | path to the data file, relative to the containing document |
| `data-dataset-id` | **yes** | the dataset's handle, `D-<UUID>`; not an address |
| `data-dataset-media-type` | **yes** | `text/csv` or `text/tab-separated-values` |
| `data-dataset-filename` | **yes** | the writer's own file name, XML-escaped |
| `data-dataset-bytes` | **yes** | decimal integer, the size as published |
| `data-dataset-rows` | **yes** | data rows, not counting the header row |
| `data-dataset-columns` | **yes** | the number of columns |
| `data-dataset-fields` | **yes** | a JSON array, one `{"name", "kind"}` per column, in order; `kind` is `number`, `date` or `text` |
| `data-dataset-source` | no | DOI or URL where the data comes from |
| `data-dataset-citation` | no | the data's full citation as a BibTeX entry (*5 December 2026*), XML-escaped, line breaks as `&#10;` |
| `data-dataset-reference` | no | the same citation as one line a person reads — authors (year), title, publisher, DOI |
| `data-dataset-view` | no | how the writer saved it to be seen (*5 December 2026*): a JSON object naming columns by name — `x`, `y`, `z`, `size`, `colour`, `shape`, `flag` (a column of countries, each point wearing its country's flag), `form` (`scatter`, `terrain`, `galaxy`, `trueScale`) with its settings (`terrainBins`, `terrainLog`, `terrainMean`; `galaxy`, a list of columns; `trueWidth`, `trueHeight`, `trueDepth`, `trueOrder` by name and `trueUnit` `m`/`cm`/`mm`), a frame `side` in metres, and `colourChoice` / `shapeChoice` (group name → the reader's own palette or shape index); a reader applies each named column the data has and ignores the rest |

When the writer gives a reference, it also follows the dimensions in
the preview's `<caption>` after ` · `, so a reading system that knows
nothing of datasets still says whose data it is; a reader takes the
title from the caption's text before ` — ` only. A reader citing the
dataset SHOULD use `data-dataset-citation` where it is given.

The `<figure>`'s `id` is its address, as for any block, and is what
citations resolve to. `data-dataset-id` is `D-<UUID>`, the dataset's own
handle, kept from the writer's document so it stays the same from one
export to the next; the two UUIDs need not match.

#### 7.13.2 The data file

UTF-8, RFC 4180: the **first row is the header**, naming each column;
fields containing the separator, a quote or a line break are quoted,
quotes doubled. `text/csv` separates with commas,
`text/tab-separated-values` with tabs. The file travels as the writer
gave it — a reader extracting it restores `data-dataset-filename`.

A field's `kind` is the writer's reading of the column: `number` when
every non-empty value is a number (a `.` decimal point; no thousands
separators), `date` when every one is an ISO 8601 date or a year,
`text` otherwise. A reader MAY read the column again and SHOULD prefer
its own reading where the two disagree, saying so.

#### 7.13.3 Read only

A dataset is **published data and is read only**. A reader MUST NOT
write a changed value back into the package. A reader MAY let the reader
try values out (*what if*), shown as such and never saved.

#### 7.13.4 The preview

The carrier's table shows the header and **at most ten** data rows, and
its `<caption>` gives the title and the dimensions, so a reading system
that knows nothing of datasets still shows what the data is. The preview
is not the data: a reader MUST read the values from the file.


---

## 8. Backmatter

Sections carry standard semantics. A publication MAY place them in any
content document.

### 8.1 Glossary

```html
<section epub:type="glossary" role="doc-glossary">
  <h2>Glossary</h2>
  <dl>
    <dt id="gloss-3C9BEE22-FF89-4EED-AFC5-ECD1550C06FE">3D Space Positioning</dt>
    <dd>The arrangement of document elements in a three-dimensional space…</dd>
  </dl>
</section>
```

The `<dt>` carries the address and the term; the `<dd>` carries the
definition. This is what an ordinary reader shows, and it is
authoritative for display (§12.4).

### 8.2 Bibliography

```html
<section epub:type="bibliography" role="doc-bibliography">
  <h2>References</h2>
  <ol>
    <li id="bib-232A9EED-512F-40C7-AB46-AB086D49733B">
      Halevi, Gali; Moed, Henk F.; Bar-Ilan, Judit (2015). Accessing, Reading…
    </li>
  </ol>
</section>
```

The list item carries the address and a human-readable rendering,
**derived** from the bibliography record (§11).

### 8.3 Endnotes

```html
<section epub:type="endnotes" role="doc-endnotes">
  <h2>Notes</h2>
  <aside epub:type="endnote" role="note" id="en-D16AD8DE-…">
    <p>https://www.acm.org/publications/taps/taps-instructions</p>
  </aside>
</section>
```

The note's `role` is **`note`**. `doc-endnote` MUST NOT be used:
DPUB-ARIA deprecated it, and it is not among the roles `aside` accepts,
so EPUBCheck reports `RSC-005` and warns `RSC-017`. `epub:type="endnote"`
carries the semantics.

### 8.4 The rendered Visual-Meta colophon

> Metadata that exists only in a hidden JSON payload does not survive
> the things documents actually go through. It does not survive
> printing, a copy-paste into an email, extraction to plain text,
> conversion to another format, or a reading system that knows nothing
> of this profile. Visual-Meta's founding principle is that a document
> explains its own augmentation, in words, where a person can see them.

A publication **SHOULD** contain a rendered Visual-Meta colophon. The
colophon is optional because the package and the records (§4.4) already
carry everything it states; it is the human-readable rendering of them,
and a writer MAY leave it out — for instance in an edition prepared for a
publisher whose own front or back matter does the same job.

Where a publication contains a colophon, it MUST be a
`<section epub:type="colophon">`, SHOULD be placed in the end matter, and
MUST include three components in this order — four where the publication
declares any rights. Every requirement in §8.4.1–§8.4.4 applies to a
colophon that is present. A conforming reader **MUST** be able to display it,
which for most readers means not suppressing it, since it is ordinary
body text.

#### 8.4.1 The explanatory header

A short statement of what Visual-Meta is and why it is there, addressed
to a person who has never heard of it. A writer MAY use its own wording;
this is the reference text, and a writer with nothing better to say
SHOULD use it verbatim:

> "This document includes Visual-Meta to enable permanent
> self-citation, metadata preservation, and seamless reference
> management across digital, Web, and printed formats."

#### 8.4.2 The visual BibTeX self-citation

The publication's own canonical citation, as **plain-text BibTeX**, in a
monospaced block, so a person can select and paste it into a reference
manager — from the screen, or retyped from paper.

It MUST be marked up as preformatted text (`<pre>`, optionally wrapping
`<code>`) so line structure survives. The BibTeX MUST be valid and MUST
agree with the publication's own identity (§4.3). The citation key
SHOULD be a human-typable slug — `hegland2026origami` — rather than the
publication UUID, because this block exists to be read and retyped.
Unknown fields MUST be omitted rather than emitted empty.

```html
<pre>@book{hegland2026origami,
  author    = {Hegland, Frode and Reader, Alice},
  title     = {The Origami EPUB Profile: Extended Structural Specification},
  publisher = {Future Text Publishing},
  year      = {2026},
  isbn      = {978-1-234567-89-0},
  doi       = {10.1234/origami.2026.1},
  url       = {https://example.org/spec/origami-epub}
}</pre>
```

This is a **self**-citation and is not part of the bibliography record
(§11), which holds works this publication cites. Where the publication
carries a publisher's self-citation (§5.4), the colophon SHOULD state
that too, verbatim, since it is what the publisher asks to be cited by.

#### 8.4.3 The machine metadata access map

Plain text naming where the machine-readable records are inside the
container and how software or a person can get at them.

The paths stated here **MUST** be the actual paths in this publication,
MUST match the `<link rel="record">` declarations (§4.4), and MUST NOT
name `META-INF/` (§4.4.2). A writer SHOULD generate this list from the
same data structure that generates the package declarations, so the
prose cannot drift from the packaging.

A colophon that states a path the records are not at is worse than no
colophon: it is a confident instruction to look in the wrong place, and
because it is prose nothing will ever report it as an error. §19
therefore requires a validator to check it.

#### 8.4.4 The rights statement

Where the publication declares any of the rights properties of §4.7, the
colophon **MUST** state them in human-readable form.

```html
<h3>Rights</h3>
<p>© 2026 Copyright held by the owner/author(s). Licensed under
  <a href="https://creativecommons.org/licenses/by/4.0/">Creative Commons
  Attribution 4.0 International</a>. When reusing this work, credit
  Frode Alexander Hegland.</p>
```

The values stated here **MUST** be generated from the same values as the
package declarations, so the prose and the metadata cannot drift apart —
the same constraint §8.4.3 puts on the record paths, and for the same
reason.

Rights is the clearest case in the whole profile for §1.14. It is
precisely the metadata that has to survive being printed, pasted into an
email, or read in a system that has never heard of this profile — and
the one whose absence has consequences outside the software.

Where a resource inside the publication carries different terms from the
publication itself, this is one of the two places that MUST say so
(§4.7.3).

#### 8.4.5 Complete example **[I]**

```html
<section epub:type="colophon" id="origami-publication-info">
  <h2>Visual-Meta Colophon</h2>

  <p>This document includes Visual-Meta to enable permanent
    self-citation, metadata preservation, and seamless reference
    management across digital, Web, and printed formats.</p>

  <h3>Self-citation record</h3>
  <pre>@book{hegland2026origami,
  author    = {Hegland, Frode and Reader, Alice},
  title     = {The Origami EPUB Profile},
  publisher = {Future Text Publishing},
  year      = {2026},
  doi       = {10.1234/origami.2026.1}
}</pre>

  <h3>Embedded machine-readable metadata</h3>
  <p>Structured metadata records are declared in this publication's
    package document and stored inside the EPUB container:</p>
  <ul>
    <li>Bibliographic and structural identity: <code>visual-meta.json</code></li>
    <li>Authored interaction and layout: <code>origami.json</code></li>
    <li>Bibliography: <code>references.bib</code></li>
  </ul>
  <p>To inspect the raw records, open this publication in a
    Visual-Meta-aware reader, or change the <code>.epub</code> extension
    to <code>.zip</code> and unpack the archive.</p>

  <h3>Rights</h3>
  <p>© 2026 Copyright held by the owner/author(s). Licensed under
    <a href="https://creativecommons.org/licenses/by/4.0/">Creative
    Commons Attribution 4.0 International</a>.</p>

  <p>This publication conforms to the Origami Text 1.0 profile
    (https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0).</p>
</section>
```

#### 8.4.6 Reader obligations

1. A reader **MUST NOT** withhold the colophon. A reader that omits
   backmatter because its entries come from the records (§17.3) MUST
   exempt the colophon: the glossary, bibliography and endnotes are
   withheld because they are duplicated, and the colophon is not
   duplicated anywhere.
2. A reader MAY present it as a dedicated view rather than in the flow,
   and SHOULD make the BibTeX block selectable and copyable as text.
3. A reader **MUST NOT** treat the colophon as authoritative metadata.
   It is a rendering for people. Where it disagrees with the package or
   the records, §12.4 governs and the disagreement SHOULD be reported.
4. The colophon **MUST NOT** affect element addressing. It is about the
   publication rather than part of it, so a document containing only a
   colophon and record sections does not make a publication
   multi-document for any purpose.

#### 8.4.7 The three levels of discovery **[I]**

```
OPF                           → authoritative machine discovery
JSON records                  → rich machine interpretation
Rendered Visual-Meta colophon → human, print, copy-paste and LLM discovery
```

---

## 9. The semantic record

Media type `application/json`, declared `properties="origami:visual-meta"`.

**Authoritative for:** concepts, citations and their relationships,
document-level semantic metadata, the scholarly front matter, the
structure index, endnote records, cross-document relationships, lineage,
the equation index.

It MUST NOT contain `tables`, `map` or `models` (§10.0).

### 9.1 Self-identification

REQUIRED. A record extracted from its publication MUST still be
identifiable.

```json
{
  "visual-meta": {
    "format": "visual-meta",
    "version": "1.1",
    "profile": "https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0",
    "describes": "urn:uuid:97d7808d-d373-4ba7-a350-f6a7895c8811",
    "generator": "Author (macOS)"
  }
}
```

`describes` MUST equal the publication's `dc:identifier`.

### 9.2 Document

```json
"document": {
  "identifier": "urn:uuid:97d7808d-…",
  "work": "urn:uuid:0f2c6a51-…",
  "release": "author revision 3",
  "modified": "2026-09-24T09:30:57Z",
  "language": "en",
  "title": { "value": "Linked Locative Ludonarrative", "lang": "en" },
  "subtitle": { "value": "A study in locative hypertext", "lang": "en" },
  "authors": [
    { "name": { "value": "Bob Rimington", "lang": "en" },
      "affiliation": "University of Southampton, Southampton, UK",
      "email": "e.m.rimington@soton.ac.uk",
      "orcid": "0000-0002-1825-0097" }
  ],
  "abstract": { "value": "Hypertext narrative has found itself in new ludic domains…",
                "lang": "en" },
  "publication": { "value": "37th ACM Conference on Hypertext and Social Media",
                   "lang": "en" },
  "doi": "10.1145/3800935.3830844",
  "isbn": "979-8-4007-0000-0",
  "keywords": ["Locative Hypertext", "Ludonarrative"],
  "ccsConcepts": ["Human-centered computing → User studies"],
  "acmReference": "Bob Rimington, Jack Brett, and Charlie Hargood. 2026. …",
  "rights": "© 2026 Copyright held by the owner/author(s).",
  "license": "https://creativecommons.org/licenses/by/4.0/",
  "rightsHolder": "Association for Computing Machinery",
  "accessRights": "open access",
  "defaultDocument": "content.xhtml"
}
```

`language` and the shape of the human-language values are specified in
§5.5.

The identity members are derived from the package, which governs
(§12.4). The scholarly front matter is specified in §5; the rights
members in §4.7.

`defaultDocument` is OPTIONAL and declares the content document against
which bare-fragment references in this record resolve. A record that
omits it MUST use full path-plus-fragment addresses everywhere.

A `document.digest` member MUST NOT be present (§13.2). A
`document.hasVersion` member MUST NOT be present (§4.3).

### 9.3 Structure

```json
"structure": {
  "headings": [
    { "id": "H-0979114B-…", "level": 2,
      "text": "Why Current Scholarly Formats Fall Short",
      "href": "content.xhtml#H-0979114B-…",
      "address": "2" }
  ]
}
```

**Derived** from the XHTML (§12.3), and exists for navigation without
parsing the body. `address` is the positional label, informative only
(§6.2).

`level` is the heading's place in the outline: its rank — the `n` of
`<hn>` — less one constant for the whole record. A writer whose
publication title is the only `<h1>` MAY therefore number its sections
from 1 under it; another MAY use the rank itself, as Appendix A does. A
reader MUST use `level` only relatively — to nest one heading under
another — and a validator reports a warning where the levels are not
the body's ranks less one constant (§18.2).

### 9.4 Concepts

```json
"concepts": [
  {
    "id": "97887240-D108-40BE-A12F-C022A5C2CE5B",
    "name": "Cognitive Accessibility",
    "description": "The design of digital content and interfaces to accommodate…",
    "tag": "concept",
    "urls": ["https://…"],
    "citationIdentifiers": ["A6CBF363-1C82-4415-B41F-4F4B7FBB4560"],
    "href": "backmatter.xhtml#gloss-97887240-D108-40BE-A12F-C022A5C2CE5B"
  }
]
```

`id` MUST be the identifier used in the glossary entry's address. `name`
and `description` MUST agree with the XHTML glossary, which governs
display (§12.4). `tag` is an open vocabulary.

### 9.5 Citations

```json
"citations": [
  { "id": "232A9EED-512F-40C7-AB46-AB086D49733B",
    "number": 2,
    "href": "backmatter.xhtml#bib-232A9EED-…",
    "concepts": ["97887240-…"] }
]
```

`id` is the BibTeX key in the bibliography record (§11). A citation entry
**MUST NOT** carry a `bibtex` or `csl` member: the bibliography record
is canonical (§12.4).

A citation entry MAY mirror individual fields of its BibTeX entry, named
as BibTeX names them — an `abstract`, say, so the reference can be read
without opening `references.bib` (§11). Where a mirrored field and the
BibTeX differ, the BibTeX governs.

`id`, `number`, `href`, `concepts`, `lang` and `alternate` are the
entry's own members and are never mirrored fields. In particular
`number` is the citation's ordinal in this publication, not BibTeX's
`number` (an issue number), which therefore cannot be mirrored.

A citation entry MAY carry `lang` — the cited work's language — and
`alternate`, its title's other forms (§5.5.2). These are not bibliographic
data duplicated from the record: BibTeX cannot hold them. A reader that
finds no `lang` MAY take it from the entry's `language` or `langid`
field.

### 9.6 Relationships

```json
"links": [
  { "rel": "cites",
    "fromAddress": "content.xhtml#P-68353888-…",
    "toEdition": "urn:uuid:5a1c…",
    "toAddress": "content.xhtml#P-9F2A…",
    "quotedText": "the quoted words",
    "action": "origamitext://open/5a1c…#P-9F2A…" }
]
```

`rel` is `cites` or `transcludes`. `toEdition` and `toAddress` are
REQUIRED; `action` is OPTIONAL and MUST NOT be the only representation
(§7.11).

### 9.7 Lineage

```json
"lineage": [
  { "id": "P-NEW1…", "replaces": ["P-OLD1…", "P-OLD2…"],
    "inEdition": "urn:uuid:5a1c…" }
]
```

A claim, not a fact (§6.4).

### 9.8 Endnotes and equations

```json
"endnotes": [
  { "id": "en-D16AD8DE-…",
    "href": "content.xhtml#en-D16AD8DE-…",
    "anchor": "content.xhtml#P-F9868FD4-…",
    "text": "https://www.acm.org/publications/taps/taps-instructions" }
],
"equations": [
  { "id": "E-71B2…", "href": "content.xhtml#E-71B2…",
    "display": "block", "label": "1", "format": "mathml",
    "tex": "E = mc^2", "tex-sha256": "…", "mathml-sha256": "…" }
]
```

An endnote's `href` is its own address; `anchor` is where its reference
sits. A reader resolving a `noteref` MUST accept the note filed under
either form (§17.3). The equation index is specified in §7.7.1.

### 9.9 Other members

`footnotes` has the same shape as `endnotes`, for inline notes.
`comments` carries the **writer's** published annotations, never a
reader's (§15). `custom` carries implementation-specific extras, which a
reader MUST ignore where it does not understand them (§16.3).
`bibliography` declares how the bibliography record's BibTeX is written
(§11.1).

---

## 10. The interaction record

Media type `application/json`, declared `properties="origami:interaction"`.

**Authoritative for:** table formulas, authored layouts, interaction
declarations, and the 3D model convenience index.

> **This record holds authored interaction, not reader state.** The
> distinction is easy to lose, because "interaction" and "runtime" sound
> adjacent, and losing it would undo §1.11 and §15. **No reader state of
> any kind may be written into a publication** — not reading position,
> not the chosen view, not where a person left a 3D model in their room,
> not a highlight. What lives here is what the *writer* authored: the
> formulas behind a table, the arrangement the writer composed, the
> figures' declared facts.

### 10.0 The separation, and how it is enforced

Carrying the same semantic content in both records under different field
names is the defect this section exists to prevent: two copies, no
declared authority, and readers that discard one of them arbitrarily.

**The interaction record MUST NOT contain any of these members, at the
top level or nested at any depth:**

| Forbidden member | Its only home |
|---|---|
| `concepts`, `glossary` | semantic record `concepts` (§9.4) |
| `citations`, `references` | semantic record `citations` (§9.5) + bibliography record (§11) |
| `headings`, `structure` | semantic record `structure.headings` (§9.3) |
| `endnotes`, `footnotes` | semantic record `endnotes` (§9.8) |
| `links` | semantic record `links` (§9.6) |
| `lineage` | semantic record `lineage` (§9.7) |
| `equations` | semantic record `equations` (§9.8) |
| `bibliography`, or any BibTeX string under any name | bibliography record (§11) |

Symmetrically, the semantic record MUST NOT contain `tables`, `map` or
`models`.

Reader-state members are likewise forbidden here: `readingPosition`,
`readerState`, `runtimeState`, `annotations`, `highlights`, `bookmarks`,
`lastRead`.

`document` appears in both records — as `describes` plus a small
identity block — and that is deliberate and permitted: each record must
be identifiable on its own (§1.13). It is governed by §12.

**Four enforcements:**

1. **Deletion, not translation.** A writer migrating to 1.0 removes
   these members rather than renaming them. A renamed member is a second
   copy waiting to diverge; a deleted one cannot.
2. **Export-blocking error.** A writer MUST refuse to export a
   publication whose interaction record contains a forbidden member
   (§18.1). Unlike the value disagreements of §18.2, a duplicated
   semantic member is not a fact two sources disagree about; it is a
   fact with no owner.
3. **Schema rejection.** The published schemas declare every forbidden
   member, so a record carrying one is rejected by the schema itself
   (§19).
4. **A deterministic rule for files that already have them.** §17.3
   tells readers exactly what to do — single-source with fallback, never
   merge — so no reader has to invent a policy and no two readers invent
   different ones.

### 10.1 Self-identification

```json
{
  "origami": {
    "format": "origami-text",
    "version": "1.0",
    "profile": "https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0",
    "describes": "urn:uuid:97d7808d-…",
    "created": "2026-09-24T09:30:57Z",
    "generator": "Author (macOS)"
  }
}
```

### 10.2 Tables

```json
"tables": [
  {
    "identifier": "T-9A3F…",
    "href": "content.xhtml#P-4C1E…",
    "rowCount": 2,
    "columnCount": 3,
    "cells": [
      [ { "value": "Year" }, { "value": "Papers" }, { "value": "Share" } ],
      [ { "value": "2024" }, { "value": "120" },
        { "value": "0.48", "formula": "=B2/250" } ]
    ]
  }
]
```

`identifier` matches the body's `data-table-id`; `href` is the address of
the element that places it. An entry MAY carry `display` (`table` or
`cube`) and `view` (an object), as the body's `data-table-display` and
`data-table-view` (§7.6). `cells` is row-major. A cell has a `value` —
the computed value as published — and an optional `formula`. A reader
that does not evaluate formulas MUST show `value`.

**Formula syntax:** a leading `=`, A1-style cell references (column
letters, 1-based rows) **within this table only**, the operators
`+ - * / ^`, parentheses, and functions a writer MUST document if it
uses any beyond `SUM`, `AVERAGE`, `MIN`, `MAX`, `COUNT`, `ROUND`. A
formula **MUST NOT** reference another table, another document, or any
external resource. A reader that cannot evaluate a formula MUST fall
back to `value`.

### 10.3 Authored layouts

```json
"map": {
  "views": [
    { "id": "V-1", "name": "The argument",
      "space": { "units": "points", "convention": "right-handed-y-up" },
      "nodes": [ { "ref": "content.xhtml#P-68353888-…",
                   "x": 0.24, "y": -0.10, "z": 0.0 } ] }
  ],
  "connections": [
    { "from": "content.xhtml#P-68353888-…", "to": "content.xhtml#P-7AAA…" }
  ]
}
```

`ref`, `from` and `to` are element addresses (§6.1), or the bare `id`
of an entry in the semantic record — `concepts[].id`, `citations[].id`,
`structure.headings[].id` or `endnotes[].id` (§9) — or of a background
concept, `map.context[].id` (§10.3.1). For a concept that is
the same id the glossary's `<dt id="gloss-<id>">` and the text's concept
links carry. A map of concepts and citations, which is what Author
writes, uses the second form. A reader MUST resolve a reference against
both. Every bare `ref` MUST name an entry that exists, and every address
an element that exists (§18.1).

`nodes` (OPTIONAL) lists the map's members with a display `label` and a
`kind`, keyed by the same `id` as the views' `ref`. A member listed in
`nodes` but placed in no view was never arranged by the writer: a reader
MAY place it itself or leave it out, and MUST NOT treat a missing
position as `(0, 0)`.

Coordinates are writer-defined and unitless unless `space.units` says
otherwise; a reader MUST NOT interpret them as metres by default. The
origin is arbitrary, so a reader fits the arrangement to its view. Where
`space.convention` is `right-handed-y-up`, `y` grows upward and a reader
drawing to a y-down screen negates it once. `space.units` governs `x`
and `y`. `z`, when present, is depth in **metres** for a spatial reader,
and `0` means "no depth set" rather than "flat": a spatial reader uses
its own default depth for it, and a two-dimensional reader ignores `z`.

`connections` MAY be empty, and in Author's export it always is: the
links between concepts follow from what each definition mentions. A
reader MAY derive lines that way — joining two placed concepts when one's
definition names the other — and MUST NOT write what it derives back
into this structure.

**A reader MUST NOT write reader-created positions into this
structure** (§1.11, §15).

#### 10.3.1 Background concepts

```json
"map": {
  "context": [
    { "id": "6F1C…", "label": "Doug Engelbart", "tag": "person",
      "description": "…", "defined-in": "Hypertext '23",
      "linked-from": ["C-1"] }
  ]
}
```

`context` (OPTIONAL) lists concepts the document does **not** use but its
own concepts link to, one hop: one's definition names the other. They are
the map's background — the writer's wider body of concepts, shown so the
document's concepts stand among what they relate to.

A background concept **is not one of the document's terms.** It MUST NOT
appear in `concepts`, in the glossary, or as a concept link in the text,
and a reader MUST NOT list it among the document's concepts or index it
as the document's vocabulary. A reader that draws the map SHOULD show
background concepts as subordinate — quieter than the document's own —
and MAY show one only while a concept named in its `linked-from` is
selected.

`label` is REQUIRED. `description`, `tag` (as `concepts[].tag`),
`defined-in` (the name of the document that defines it) and
`linked-from` (ids of `concepts[]` it is one hop from) are OPTIONAL. Where
the writer keeps one library of concepts across documents, `id` SHOULD be
that library's id, so a reader holding several of a writer's documents
can recognise the same background concept in each. A background concept
MAY be placed in a view and listed in `nodes` with `kind` `"context"`.

### 10.4 Interaction declarations

```json
"stretchtext": [ { "id": "st-ABC123", "anchor": "content.xhtml#P-…" } ],
"views":       [ { "name": "Headings only", "fold": "headings" } ]
```

Both OPTIONAL and both derived conveniences: the body is authoritative
for stretchtext, and a reader MAY offer any folding it likes.

### 10.5 3D models

```json
"models": [
  { "id": "M-F93D1917-…", "href": "models/model1.usdz",
    "media-type": "model/vnd.usdz+zip",
    "filename": "Apple_Free_USDZ.usdz", "bytes": 2940746,
    "up": "Y", "units": "m", "extent": [0.3, 0.2609, 0.2878],
    "poster": "images/model1-poster.png",
    "description": "An apple, seen from the side.",
    "reduced": "textures:2048 quality:85",
    "source-bytes": 25724928,
    "source": "https://doi.org/10.5281/zenodo.1234567" }
]
```

A **convenience copy** of §7.9's carrier attributes, joined by
`id` ↔ `data-model-id`. `extent` is an array of three numbers here and a
space-separated string in the attribute; the two MUST agree, and the
carrier governs (§12.4). `units` and `extent` MUST appear together or
not at all. A `poster` naming no resource in the package is a
disagreement with the carrier, whose own `src` is what renders: a
validator reports a warning, and a reader uses the carrier.

### 10.6 Datasets

```json
"datasets": [
  { "id": "D-6A0E…", "href": "content/datasets/dataset1.csv",
    "media-type": "text/csv", "filename": "co2-by-country.csv",
    "bytes": 4812331, "rows": 48213, "columns": 12,
    "title": "CO₂ by country",
    "fields": [ { "name": "Year", "kind": "date" }, … ],
    "source": "https://ourworldindata.org/co2-emissions",
    "citation": "@misc{owid-co2, … }",
    "reference": "Ritchie, H. (2023). CO₂ and Greenhouse Gas Emissions. Our World in Data.",
    "view": { "v": 1, "x": "Year", "y": "CO2 (Mt)", "colour": "Country", "side": 0.6 } }
]
```

A **convenience copy** of §7.13's carrier attributes, joined by
`id` ↔ `data-dataset-id`; the carrier governs (§12.4).

---

## 11. The bibliography record

Media type `application/x-bibtex`, declared
`properties="origami:bibliography"`. **Canonical for bibliographic
data.**

```bibtex
@inproceedings{232A9EED-512F-40C7-AB46-AB086D49733B,
  author = {Halevi, Gali and Moed, Henk F. and Bar-Ilan, Judit},
  title = {Accessing, Reading and Reusing Scholarly Content},
  year = {2015},
  abstract = {…},
  doi = {10.1234/…}
}
```

The BibTeX key MUST be the identifier used in the bibliography entry's
address and in `citations[].id` (§9.5).

**Canonical is not the same as only.** A work's details are useful in
more than one place, so a citation entry in the semantic record (§9.5)
MAY also carry individual fields of that work's BibTeX entry as its own
members — `abstract`, `title`, `author`, `year`, `booktitle`, `journal`,
`doi`, `url` and the like. Each member takes the BibTeX field's name and
its value as written in the entry, without the enclosing braces, so a
consumer that knows BibTeX knows the member and nothing has to be mapped.
Software reading only the semantic record can then show, search or
summarise a reference without parsing BibTeX.

These fields are a derived representation (§12.3). A writer SHOULD
generate them from the same entry it writes to `references.bib`. Where
the two disagree, the BibTeX governs, a validator MUST report a warning,
and a reader MUST NOT merge the two.

What MUST NOT be duplicated is the BibTeX itself: no BibTeX string in the
semantic or interaction records under any name, and no `data-bibtex` or
`data-csl-json` attributes in the body. A second serialisation of a whole
entry is a second bibliography, and two bibliographies drift. A writer
MAY emit CSL JSON as an additional, clearly-marked derived record
(`properties="origami:bibliography-csl"`); where it does, the BibTeX
remains canonical.

**Why this is the canonical form.** A publication whose references
travel as BibTeX can be re-typeset by any bibliography style — including
the publisher's own — without the text being re-edited. That is what
makes §1.15 more than an aspiration for scholarly work.

BibTeX is canonical for what it can say, and no further: it is the
interchange form, not the limit of the model. Values stay in their
original script in it (`title = {数字文本与知识组织}`); a work's
transliterations and translations ride on its citation entry (§5.5.2).

### 11.1 Declaring how the BibTeX is written

BibTeX leaves much to the writer, and tools choose differently: one
writes `Hegland, Frode`, another `Frode Hegland`; one `month = 9`,
another `month = sep`, another `{September}`, and biblatex a single
`date = {2019-09-17}`; one dashes pages `13--18`, another `13–18` or
`13-18`; one writes `{\"u}`, another `ü`. A consumer that has to guess
guesses wrong for somebody. So the semantic record **SHOULD** say, in
`bibliography`:

```json
"bibliography": {
  "href": "references.bib",
  "conventions": {
    "dialect": "bibtex",
    "encoding": "utf-8",
    "nameOrder": "family-given",
    "nameSeparator": " and ",
    "dateFields": "year-month",
    "monthFormat": "number",
    "pageRange": "--",
    "keys": "uuid",
    "titleCase": "as-published",
    "nonStandardFields": ["origami-source-id"],
    "source": "declared-and-inspected"
  }
}
```

| Key | Values | What it settles |
|---|---|---|
| `dialect` | `bibtex`, `biblatex` | `journal`/`address`/`year` against `journaltitle`/`location`/`date` |
| `encoding` | `utf-8`, `latex`, `ascii`, `mixed` | accents as characters, or as TeX escapes |
| `nameOrder` | `family-given`, `given-family`, `mixed` | `Hegland, Frode` against `Frode Hegland` |
| `nameSeparator` | normally `" and "` | how names in one field are divided |
| `dateFields` | `year-month`, `date`, `mixed` | BibTeX's two fields, or biblatex's one |
| `dateFormat` | `YYYY-MM-DD`, `YYYY-MM`, `YYYY` | how `date` is written, when used |
| `monthFormat` | `number`, `macro`, `name`, `mixed` | `9`, `sep`, `{September}` |
| `pageRange` | `--`, `en-dash`, `hyphen`, `mixed` | `13--18`, `13–18`, `13-18` |
| `keys` | `uuid`, `author-year`, `other`, `mixed` | how entries are keyed in `references.bib` |
| `titleCase` | `as-published`, `sentence`, `title` | whether titles are as the work prints them |
| `nonStandardFields` | field names | fields no standard tool knows, to keep or drop |
| `source` | `declared`, `inspected`, `declared-and-inspected` | how the writer knows |

The conventions govern `references.bib` and the colophon's
self-citation (§8.4.2) alike; `keys` describes `references.bib` alone.
`href` is omitted when the publication cites nothing and only the
self-citation is described. Every key is OPTIONAL; a key whose answer
the BibTeX does not show — no entry has a month — is omitted rather
than guessed.

**The file governs.** A writer **MUST** check a declaration it carries
forward against the BibTeX it writes, and where they disagree it
**MUST** declare what the BibTeX actually is. `titleCase` is the one
convention a writer can only take from a declaration, because no text
shows whether a title was recased. A reader MAY use the declaration to
parse, and MUST NOT treat a declaration as a reason to rewrite the
BibTeX.

**The self-citation** follows `nameOrder` where the bibliography shows
one, and writes BibTeX's unambiguous `Family, Given` otherwise.

---

## 12. Controlled redundancy

Redundancy is permitted and sometimes desirable — for graceful
degradation, human inspection, machine discovery, standalone export, and
recovery if one representation is lost. It is not permitted as an
accident of two implementations wanting different shapes.

### 12.1 Two kinds of redundancy

| | **Exact duplicate** | **Derived representation** |
|---|---|---|
| What it is | The same data, serialised twice in the same model | The same fact expressed in a different representation |
| Example | `visual-meta.json` ↔ the embedded `<script>` copy | `<figcaption>` ↔ `models[].description`; `data-model-extent="0.3 0.2 0.2"` ↔ `[0.3, 0.2, 0.2]`; XHTML glossary ↔ `concepts[]` |
| Field names | Identical | Necessarily different |
| Equivalence test | **Canonical (JCS) hash equality** | Semantic agreement, per field |
| A mismatch is | an **error** | a **warning**, resolved by precedence |

An exact duplicate has no excuse for differing: it is one payload
written twice by one writer in one pass. A derived representation cannot
be compared by hash at all.

Both kinds share three requirements:

1. One representation MUST be declared **authoritative** (§12.4).
2. The redundancy MUST have a stated reason.
3. A reader MUST NOT silently **merge** two representations of the same
   fact. It takes one, by precedence.

### 12.2 Exact duplicates

Where a publication serialises the same record twice, both copies MUST
use the same model and MUST be **canonically equivalent**. Byte equality
is too brittle — whitespace, member order and escaping vary without
changing meaning — so the test is that their **RFC 8785 (JCS) canonical
forms are identical**:

```
canonicalize with RFC 8785  →  SHA-256  →  compare
```

The one case in 1.0 is the embedded copy of the semantic record:

```html
<script type="application/json" id="visual-meta-payload"
        data-origami-derived-from="visual-meta.json">…</script>
```

Both copies MUST declare the same `visual-meta.version`, MUST describe
the same publication, and MUST produce the same canonical hash. Where
they differ: the record declared in the package is authoritative, a
validator MUST report an **error**, a writer MUST refuse to export
(§18.1), and a reader MUST NOT merge them.

`data-origami-derived-from` names the record the copy was made from, so
the relationship is stated rather than inferred from the element's id.

### 12.3 Derived representations

Where the same fact is expressed in two representations that cannot
share a serialisation:

1. They **SHOULD** agree semantically.
2. Where they disagree, **precedence decides** (§12.4) —
   deterministically, with no reference to which looks more plausible.
3. A disagreement is a **warning**: a validator MUST report it, and a
   writer MUST NOT refuse to export for it (§18.2).
4. A reader MUST use the authoritative representation and MUST NOT blend
   the two. Where it surfaces the disagreement at all, it does so to a
   log, not to the person reading.

A disagreement here is not an error for a practical reason: a writer that
refuses to export a finished paper because a caption and an `alt`
attribute were worded differently teaches its user to fight it. The
publication remains unambiguous regardless, because precedence is
declared in advance.

### 12.4 Precedence

| Information | Authoritative | Derived copies permitted in |
|---|---|---|
| Text, structure, reading order | content documents | — |
| Element address | content document `id` | records may repeat it |
| Edition identity | OPF `dc:identifier` | both records' `describes` |
| Work identity | OPF `dcterms:isVersionOf` | semantic record `document.work` |
| Release | OPF `dcterms:modified` | semantic record `document.modified` |
| Rights and licence | OPF `dc:rights`, `dcterms:license` | semantic record; the colophon |
| Author names | OPF `dc:creator` | semantic record `document.authors[].name` |
| Author affiliation, email, ORCID | semantic record | — |
| Venue, DOI, keywords | OPF | semantic record |
| Abstract, subject classification, self-citation | semantic record | — |
| Resources and media types | OPF manifest | carrier attributes |
| Heading list | content documents | semantic record `structure.headings` |
| Glossary term and definition | content document glossary | semantic record `concepts` |
| Concept relationships | semantic record | — |
| Citation placement | content document `biblioref` | — |
| Bibliographic record | bibliography record (BibTeX) | XHTML rendering; CSL; individual fields on semantic record `citations[]` |
| Table presented values | content document `<table>` | interaction record `cells[].value` |
| Table formulas | interaction record | — |
| Equation | MathML in the body | `data-latex`; `equations[].tex` |
| 3D figure facts | the `[data-model-src]` carrier | interaction record `models` |
| Figure description | `<figcaption>` | `alt`; `models[].description` |
| Authored layouts | interaction record | — |
| Anything else generated | non-authoritative | — |

---

## 13. Digests

### 13.1 Artifact digest

The integrity of a publication is a SHA-256 over the **exact `.epub`
bytes**. It MUST NOT appear inside the publication. It belongs in a
catalogue, a signature, or a distribution manifest.

### 13.2 No text fingerprint

1.0 defines **no** text fingerprint. A publication MUST NOT carry a
`digest` member; a validator MUST report one as an error; a reader MUST
ignore one in a pre-1.0 file.

A later profile **SHOULD NOT** define a whole-document text fingerprint.
The reasoning is recorded so the field is not reintroduced by someone
who assumes it was merely unfinished. A digest answers "are these the
same?", and a document-level hash answers none of the questions the
format has:

- **"Have these bytes been tampered with?"** — the artifact digest
  (§13.1), which covers text, models, records and package together. A
  text-only hash is strictly weaker.
- **"Is this the same edition?"** — `dc:identifier`, which is cheaper,
  stable, and does not change when a typo is fixed.
- **"Is this the same work?"** — `dcterms:isVersionOf`.
- **"Is this passage the same passage as the one I annotated, in this
  later edition or in the PDF of it?"** — the real question, and the one
  a document-level hash is least able to answer: **any** change anywhere
  changes it, so it reports "different" for a corrected comma, and it is
  unusable across formats.

That last question is per-element, and the format answers it
per-element: the address (§6.1) plus textual evidence in the annotation
itself (§6.4). That mechanism degrades usefully where a hash cannot, by
finding the passage when it has moved and reporting a near-match when it
has been edited.

---

## 14. Scripting

> **No Origami-defined semantics or required Origami-reader behaviour may
> depend on scripting. Removing scripts MUST NOT remove information that
> a conforming Origami reader requires.**

- A reader MUST NOT execute publication scripts to obtain Origami
  semantics.
- A writer that includes a script MUST declare `properties="scripted"`
  on the content document, as EPUB requires.
- A writer SHOULD be able to emit a script-free variant of any
  publication.
- A browser enhancement MAY legitimately be absent when its script is.

A `<model>` element MUST NOT appear in a conforming publication: it is
not in EPUB's content model and EPUBCheck rejects it (`RSC-005`).

---

## 15. Authored intent and reader activity

> The publication carries assertions and authored presentations.
> External state carries reader activity and reader-created
> presentations.

| MAY be in the publication | MUST NOT be |
|---|---|
| authored concept maps and spatial arrangements | a reader moving an element |
| an authored 3D figure presentation (poster, extent, up-axis) | where a reader left a model in their room |
| authored reading views and timelines | personal desk layout, pose, focus |
| the writer's own notes as published text | highlights, notes, comments |
| glossary, references, endnotes | reading position, chosen view |

Reader state belongs in external W3C Web Annotation documents and
application storage. A conforming reader MUST NOT modify a publication.

---

## 16. Versioning and forward compatibility

### 16.1 Declaring the profile

`dcterms:conformsTo` (§4.2). The last path segment is `MAJOR.MINOR`.

### 16.2 Reader behaviour

- Unknown **MINOR**: a reader MUST read the publication.
- Unknown **MAJOR**: a reader MUST fall back to reading it as an
  ordinary EPUB rather than refusing it, and SHOULD say plainly that it
  is reading a newer profile.
- Absent: the publication is pre-1.0; §17.2 applies.

### 16.3 Unknown properties

A reader MUST ignore, without error:

- unknown members in any Origami JSON object;
- unknown `data-model-*` and `data-origami-*` attributes;
- unknown `<link rel="record">` `properties` values;
- unknown `epub:type` or `role` values.

A publication MUST NOT declare that a feature is required. §2.2 already
covers the case: a reader MUST NOT misrepresent a feature it does not
implement, and a publication is always presentable (§1.2). A future
minor version MAY introduce such a property once a real feature needs
it, which §16.4 makes a compatible addition.

### 16.4 Anticipated additions

These MUST NOT break a 1.0 reader: additional `data-model-*` attributes;
further `relation` values and further human-language members given the
§5.5.2 shape;
several model representations per figure (a reader SHOULD take the first
it supports); an `@context` member added to either record; additional
`<link rel="record">` records; and a general **per-resource rights**
mechanism, which 1.0 deliberately leaves to prose (§4.7.3).

---

## 17. Reader algorithm

### 17.1 Current-profile publication

1. Read `META-INF/container.xml`; locate the package document.
2. Read `dcterms:conformsTo`. Apply §16.2.
3. Read `dc:identifier`, `dcterms:isVersionOf`, `dcterms:modified`, any
   `schema:version`, and any `dcterms:replaces` / `isReplacedBy`.
4. Enumerate `<link rel="record">`; classify each by `properties`;
   ignore unknown kinds.
5. Read the semantic record. Verify `describes` against `dc:identifier`;
   on mismatch, treat the record as untrusted and report it.
6. Read the interaction record; same verification.
7. Read the bibliography record.
8. Parse **every** content document in spine order. Keep each element's
   `id` **unchanged**, and form addresses as `<document path>#<id>`
   (§6.1).
9. Resolve every metadata reference against those addresses. Report
   unresolved references; do not repair them silently.
10. Apply precedence (§12.4) wherever a fact appears twice.
11. Ignore what is not understood (§16.3).

### 17.2 Pre-1.0 publication (compatibility) **[I]**

Where `dcterms:conformsTo` is absent, a reader MAY:

1. look for a resource named `visual-meta.json`, else one whose path
   ends with it, else an embedded `<script id="visual-meta-payload">`;
2. look for `origami.json` the same way;
3. accept `data-id` as an address where `id` is absent;
4. accept the delimited equation block inside a content document
   (§7.7.1);
5. accept `authors` as strings and the name-keyed author dictionaries
   (§5.2);
6. treat a non-URI `document.license` as the rights statement (§4.7.2);
7. recognise a body paragraph beginning "CCS Concepts:" or "Keywords:"
   as the corresponding metadata (§5.3);
8. ignore `document.digest`;
9. preserve whatever address form existing annotations were written
   against, including bare ids for a single-document publication.

Item 9 is a property of the implementation's migration, not of the
format. Filename discovery MUST NOT be used in a publication that
declares the profile.

Reading **both** records where both exist is a MUST, not a MAY, and
§17.3 governs it.

### 17.3 Reading a publication whose records overlap

Pre-1.0 files carry the semantic members in both records (§10.0). This
rule is normative because two readers inventing their own policies is
how one document comes to mean two things.

**A reader MUST NOT merge two representations of the same fact.**
Concatenating two copies of a reference list is the specific failure to
avoid.

For each fact, a reader MUST take **one** source, in this order, and
stop at the first that yields anything:

| Fact | First | Then |
|---|---|---|
| concepts / glossary | semantic record `concepts` | interaction record `glossary` |
| citations | semantic record `citations` | interaction record `references` |
| bibliographic data | bibliography record | fields mirrored on semantic `citations[]`, then whichever JSON carries BibTeX |
| headings | content documents | semantic `structure.headings`, then interaction `headings` |
| endnotes | semantic record `endnotes` | interaction record `endnotes` |
| equations | semantic record `equations` | the delimited block, then a `math[id]` scan |
| tables | interaction record `tables` | semantic record `tables` |
| authored layouts | interaction record `map` | semantic record `map` |
| 3D figure facts | the `[data-model-src]` carrier | interaction record `models` |

"Yields anything" means the member is present and non-empty. A present
but empty member MUST be treated as absent, so that a writer emitting
`"citations": []` does not silently suppress the other copy.

Note that tables and layouts resolve in the opposite direction from the
semantic members: 1.0 gives them to the interaction record, while
pre-1.0 files put them in the semantic record. Reading them
interaction-first satisfies both and needs no profile check.

Where both sources are present and **disagree**, a reader SHOULD report
it — to a log, not to the person reading — and MUST NOT let the
disagreement change which source it used.

A reader resolving a reference to a note, a glossary entry or a
bibliography entry MUST accept the target filed under a bare fragment
(`en-1`) as well as under a full address (`content.xhtml#en-1`), because
the content document writes the former and the record may carry the
latter.

---

## 18. Writer requirements

### 18.1 Refuse to export

Referential integrity. These publications are broken, not merely
inconsistent:

- metadata references an element address that does not exist;
- two elements in one document share an `id`;
- an `id` is not a valid XML NCName;
- a `<link rel="record">` names a resource that is not in the package;
- a citation references a BibTeX key with no record;
- a `glossref` or `noteref` href names a missing entry;
- a `[data-model-src]` names a missing resource;
- a foreign resource that EPUB 3.3 requires a fallback for has none
  (§4.5 — **not** a posterless 3D figure, whose model is exempt);
- a content document contains MathML and does not declare it (§4.5);
- a `<model>` element is present (§14);
- an embedded record's canonical hash differs from its sidecar (§12.2);
- the interaction record contains a member §10.0 forbids, or the
  semantic record contains `tables`, `map` or `models`;
- a record appears both as a manifest `<item>` and as a
  `<link rel="record">`, is referenced from a content document, or sits
  in `META-INF/` (§4.4.1, §4.4.2);
- a content document or a metadata record is encrypted (§4.7.4);
- an `epub:type="colophon"` section whose stated record paths do not
  resolve, or whose BibTeX self-citation does not parse (§8.4);
- an author entry has no name (§5.2).

### 18.2 Warn, but export anyway

Value disagreements and editorial judgement. Precedence (§12.4) keeps
the publication deterministic in every one of these cases:

- a DOI, title or author differing between the OPF and a record;
- `data-model-up` or `extent` differing from the `models` entry;
- a glossary definition differing between XHTML and the semantic record;
- a bibliographic field on a citation entry differing from its BibTeX
  entry (§11);
- a heading list differing from the content documents;
- a 3D figure over a size budget whose `data-model-source` is absent —
  the budget is the writer's or the validator's to set, and the reference
  validator's default is 50 MiB;
- no rights statement at all, or a `dcterms:license` that is not a URI
  (§4.7);
- no `epub:type="colophon"` section (§8.4) — reported, since the
  colophon is what survives printing and copying, but not refused;
- a colophon whose rights statement disagrees with the package;
- several author names joined into one entry (§5.2);
- subject classification or keywords present as body text rather than
  metadata (§5.3).

Refusing to export a finished publication over a metadata disagreement
teaches a writer to fight the tool.

---

## 19. Validation

Two independent levels; both MUST pass.

```
EPUB validation (EPUBCheck, 3.3)   +   Origami profile validation
```

### 19.1 The published schemas

Every Origami JSON structure MUST be described by a published, versioned
JSON Schema (§1.8):

| Schema | Describes |
|---|---|
| `visual-meta-1.1.schema.json` | the semantic record (§9) |
| `origami-interaction-1.0.schema.json` | the interaction record (§10) |

Both are JSON Schema 2020-12. §10.0's separation and §15's reader-state
boundary are expressed **structurally**: every forbidden member is
declared so that a record carrying one is rejected by the schema itself,
not by a validator remembering to look. The schemas also enforce: no
`document.digest`; no `document.hasVersion`; no BibTeX or CSL inside a
citation; an author entry with a name; a bare ORCID rather than a URL;
`extent` and `units` required together; an up-axis of exactly `Y` or
`Z`; only the registered model media types; no formula reaching outside
its table; no `links` entry without a target edition; no address
containing whitespace.

Unknown members are accepted throughout, because §16.3 requires a reader
to ignore what it does not understand and a schema that rejected them
would make every forward-compatible addition a breaking change.

### 19.2 The profile validator

The validator MUST check: the profile declaration is present and its
MAJOR understood; work, edition and release identifiers are present and
well-formed; every declared record resolves; every record
self-identifies and `describes` the publication; every record validates
against its schema; `id` uniqueness per document; `id` is a valid
NCName; every metadata reference resolves to an existing address; no
`data-id`; no `<model>`; every §18.1 error; every §18.2 warning; 3D
integrity (§7.9); citation and glossary integrity; canonical-hash
equality of any embedded duplicate; accessibility claims consistent with
the content.

Four checks are called out because they are cheap, unambiguous, and the
ones this profile exists to prevent regressing:

- **Record separation (§10.0).** Walk each record to any depth for the
  forbidden member names. **Error.**
- **Record packaging (§4.4.1, §4.4.2).** For each `<link rel="record">`,
  assert the href is not a manifest item, is not under `META-INF/`, and
  is not referenced from any content document. **Error.**
- **Colophon (§8.4).** Where the section exists, assert that it carries
  an explanatory statement, a `<pre>` BibTeX block that parses, and at
  least one stated record path; and that **every path it states resolves
  to a declared record**. This is the reason the colophon is
  machine-validated at all: it is prose, so nothing else will ever
  notice when it goes stale. **Error.** A publication with no colophon
  section: **Warning.**
- **Encryption (§4.7.4).** Where `META-INF/encryption.xml` is present,
  assert that nothing it encrypts is a content document or a metadata
  record. **Error.** An encrypted font is permitted.

It MUST be runnable as a command-line tool independent of any reading
application, and MUST exit non-zero on any error.

### 19.3 The reference validator **[I]**

`origami-schemas/origami-validate.py`, published with this
specification, is a validator meeting §19.2. It needs Python 3.9 and the
`jsonschema` package, reads an `.epub` or an unpacked directory, and
reads the source of no reading application:

```sh
python3 origami-validate.py validate Publication.epub          # exit 1 on any error
python3 origami-validate.py validate Publication.epub --json   # the report as JSON
python3 origami-validate.py extract  Publication.epub          # the §20.1 extraction
```

`check-validator.py` beside it changes one thing at a time in a
conforming publication — one case per §18.1 error, one per §18.2
warning — and asserts the finding; `check-schemas.py` does the same for
the schemas of §19.1. EPUBCheck is still required for the other half of
§19.

---

## 20. Conformance corpus

Published with this specification: fourteen items of minimal
publications, each item demonstrating one feature. Every publication is
accompanied by its **expected validator verdict**, and every publication
outside `11` and `13` by its **expected extraction as JSON** (§20.1), so
an implementer can diff rather than guess.

```
01-basic-addressing    08-combined
02-citations           09-version-relations
03-glossary            10-edge-cases
04-live-table          11-packaging
05-equations           12-legacy-overlapping-records
06-spatial-layout      13-colophon
07-3d-model            14-scholarly-front-matter
```

- `01` MUST include more than one content document, including the same
  bare `id` in two of them — so that a reader which addresses by
  fragment alone fails the corpus rather than shipping.
- `07` MUST include a poster carrier, a posterless carrier, a figure with
  no description, and a figure with `units` absent.
- `09` MUST include two editions of one work sharing
  `dcterms:isVersionOf`, plus two releases of one edition sharing a
  `dc:identifier` and differing in `dcterms:modified`, with ids
  preserved for unchanged elements and a split and a merge recorded as
  lineage.
- `10` MUST include an unknown Origami property, an unknown MAJOR
  profile, an unknown `<link rel="record">` kind, a missing poster, and a
  duplicated record whose canonical hash matches.
- `11` MUST be five publications testing §4.4.1 and §4.4.2: link-only
  (**conforming**), manifest-only, both, a content document referencing
  a record, and a record under `META-INF/`.
- `12` MUST be a pre-1.0 publication with no `dcterms:conformsTo`, both
  records carrying the same concepts, citations and headings under both
  sets of field names, one present-but-empty member, a prose
  `document.license`, string authors with the name-keyed dictionaries,
  "CCS Concepts:" as a body paragraph, and a `document.digest`. Its
  expected extraction fixes §17.2 and §17.3's outcome.
- `13` MUST test the colophon: one conforming publication; one with no
  colophon, which **conforms with a warning** (§8.4, §18.2); and two
  non-conforming — a colophon naming a path that does not resolve, and a
  colophon whose records sit in `META-INF/`.
- `14` MUST carry the full scholarly front matter of §5 — structured
  authors with affiliation, email and ORCID, venue, DOI, subject
  classification, keywords and a publisher's self-citation — with none
  of it present as body text.

**Every publication in the corpus MUST additionally pass EPUBCheck, and
the corpus build MUST run it** — with the one exception whose purpose is
to fail it: `11`'s record that is both a link and a manifest item, which
MUST fail with exactly `OPF-067`. The corpus is where these rules stop
being prose: a reader that merges duplicated records passes every prose
reading of §12.1 and fails `12`.

The corpus is published beside this specification as `origami-corpus/`:
25 publications in the fourteen items, each item's
`expected-extraction.json` and `expected-verdict.json`, and
`build-corpus.py`, which writes every file of every publication
deterministically and runs EPUBCheck and the reference validator over
them. Its README states what each publication is for and what a reader
must make of it. Where the corpus and this text disagree, this text
governs and the corpus has a defect.

### 20.1 The extraction

An **extraction** is what a reader takes from one publication by the
algorithm of §17, written as one JSON object so that two implementations
can be compared by diffing. It is a test artefact, not a format a
publication carries. Members are listed here in alphabetical order, as
the reference extractor writes them; array order is document order
unless stated.

| Member | Contents |
|---|---|
| `extraction` | `"1.0"`, this definition's version. |
| `mode` | `profile` (§17.1), `pre-1.0` (§17.2), or `ordinary-epub` — an unknown MAJOR, §16.2, in which case only `identity`, `documents`, `elements`, `headings`, `metadata` and a `notice` are present. |
| `profile` | The `dcterms:conformsTo` value, or `null`. |
| `identity` | `edition`, `work`, `modified`, `release`, `replaces[]`, `isReplacedBy[]` — §4.3, from the package. |
| `documents` | Spine content documents, as paths relative to the package document. |
| `elements` | The address (§6.1) of every element with an `id`, in spine and document order. |
| `headings` | `{address, level, text}` from the content documents — the rank as `level` — omitting headings without an `id` and those inside the colophon. |
| `metadata` | Package metadata after §12.4: `title`, `language`, `creators[]`, `identifiers[]`, `isPartOf[]`, `subjects[]`, `rights`, `license` (a URI or `null`, never prose, §4.7.2), `rightsHolder`, `accessRights`, `attributionName`, `attributionURL`. |
| `frontMatter` | §5 from the semantic record: `authors[]` (each `name` in the §5.5.2 shape, with `affiliation`, `email`, `orcid` where present), and where present `title`, `subtitle`, `abstract`, `publication`, `journal` (§5.5.2 shape), `doi`, `isbn`, `keywords`, `ccsConcepts`, `acmReference`. In `pre-1.0` mode, string authors are split and joined to the name-keyed dictionaries, and "CCS Concepts:" / "Keywords:" paragraphs are read (§17.2). |
| `records` | Each record found: `kind` (`null` and `ignored: true` for an unknown kind), `href`, `declared` (by `<link rel="record">`), and for the JSON records `trusted` (§17.1 step 5). |
| `sources` | For each fact of §17.3 — `concepts`, `citations`, `bibliography`, `headings`, `endnotes`, `equations`, `tables`, `layouts` — where it was taken from: `semantic.<member>`, `interaction.<member>`, `bibliography`, `content`, or `null` where nothing yielded it. **This is how a reader shows it did not merge.** |
| `concepts` | `{id, address, term, definition, tag, citations[]}`; `term` and `definition` from the XHTML glossary where the entry resolves (§12.4). |
| `citations` | `{key, number, address, citedFrom[], concepts[]}`, plus `lang` and `alternate` where present. `citedFrom` lists the address of the nearest element with an `id` around each `biblioref` to that entry, once each, in spine order. |
| `bibliography` | `{key, type, fields}` per entry, from the source `sources.bibliography` names. Field values have braces removed and whitespace collapsed; `@string` macros, `#` concatenation and the month macros (`sep` → `September`) are expanded. |
| `endnotes` | `{address, anchor, text}`; `text` from the content document where the note resolves. |
| `equations` | Every `math` element with an `id`, in spine order: `{address, display, alttext, tex, label}`; `tex` only from an index entry whose `tex-sha256` matches (§7.7.1). |
| `tables` | Every `<table>` that has or is inside an addressed element: `{address, identifier, values, formulas}`; `values` row by row from the XHTML, `formulas` keyed by A1 reference from the interaction record. |
| `models` | Every `[data-model-src]` carrier (§7.9.8): `{address, id, src, mediaType, displayable, filename, bytes, up, extentMetres, poster, description, source, joined}`. `extentMetres` is `null` unless `data-model-units="m"` accompanies the extent; `description` is the `<figcaption>`, else a non-empty `alt`, else `null` — **never the file name**. |
| `layouts` | §10.3, resolved: `views[]` of `{id, name, units, yUp, placements[]}`, each placement `{ref, target, x, y, depthMetres}` with `target` either `{address}` or `{id}` and `depthMetres` `null` for an absent or zero `z`; `members[]`; `unplaced[]`, the members no view places; `connections[]` as declared, never derived. |
| `links`, `lineage` | §9.6 and §9.7 as written; each lineage entry carries `claim: true`. |
| `stretchtext` | `{address, text}` for each contracted passage. |
| `colophon` | `{present}`, and where present `address`, `recordPaths[]` as stated, and `selfCitation` parsed as in `bibliography`. |
| `unresolved` | `{from, ref}` for each reference that resolved to nothing (§17.1 step 9), never repaired. |
| `disagreements` | What §12.3 and §17.3 say to log rather than show. |

A reader passes an item when its extraction equals the expected one. The
members exist to make the reader's decisions visible — the address it
formed, the source it chose, the description it would announce — so an
implementation that produces richer output need only produce these
members alike.

---

## Appendix A — a complete minimal publication **[I]**

Every file of a conforming publication with one paragraph, one citation,
one glossary term and one 3D figure.

**`mimetype`** (stored, first in the archive, no trailing newline)

```
application/epub+zip
```

**`META-INF/container.xml`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf"
              media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
```

**`OEBPS/content.opf`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0"
         unique-identifier="pub-id" xml:lang="en"
         prefix="origami: https://github.com/frodehegland/OrigamiText/blob/main/profile/vocab.md#
                 cc: http://creativecommons.org/ns#">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="pub-id">urn:uuid:11111111-2222-3333-4444-555555555555</dc:identifier>
    <dc:title>A minimal Origami publication</dc:title>
    <dc:language>en</dc:language>
    <dc:creator>A. Writer</dc:creator>
    <meta property="dcterms:modified">2026-09-24T12:00:00Z</meta>
    <meta property="dcterms:conformsTo">https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0</meta>
    <meta property="dcterms:isVersionOf">urn:uuid:aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee</meta>
    <meta property="schema:version">1</meta>
    <dc:rights>© 2026 A. Writer.</dc:rights>
    <meta property="dcterms:license">https://creativecommons.org/licenses/by/4.0/</meta>
    <meta property="cc:attributionName">A. Writer</meta>
    <dc:subject>hypertext</dc:subject>
    <meta property="schema:accessMode">textual</meta>
    <meta property="schema:accessMode">visual</meta>
    <meta property="schema:accessModeSufficient">textual,visual</meta>
    <meta property="schema:accessibilityFeature">tableOfContents</meta>
    <meta property="schema:accessibilityFeature">structuralNavigation</meta>
    <meta property="schema:accessibilityFeature">ARIA</meta>
    <meta property="schema:accessibilityFeature">alternativeText</meta>
    <meta property="schema:accessibilityHazard">none</meta>
    <meta property="schema:accessibilitySummary">Reflowable text with full
      structural navigation. All images have alternative text.</meta>
    <link rel="record" href="visual-meta.json"
          media-type="application/json" properties="origami:visual-meta"/>
    <link rel="record" href="origami.json"
          media-type="application/json" properties="origami:interaction"/>
    <link rel="record" href="references.bib"
          media-type="application/x-bibtex" properties="origami:bibliography"/>
  </metadata>
  <manifest>
    <item id="nav"        href="nav.xhtml"        media-type="application/xhtml+xml" properties="nav"/>
    <item id="content"    href="content.xhtml"    media-type="application/xhtml+xml"/>
    <item id="backmatter" href="backmatter.xhtml" media-type="application/xhtml+xml"/>
    <item id="poster"     href="images/apple-poster.png" media-type="image/png"/>
    <item id="model1"     href="models/apple.usdz"
          media-type="model/vnd.usdz+zip" fallback="poster"/>
  </manifest>
  <spine>
    <itemref idref="content"/>
    <itemref idref="backmatter"/>
  </spine>
</package>
```

**`OEBPS/content.xhtml`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"
      xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en" lang="en">
<head>
  <title>A minimal Origami publication</title>
  <link rel="profile" href="https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0"/>
</head>
<body>
  <h1 id="P-title">A minimal Origami publication</h1>
  <h2 id="H-11111111-1111-1111-1111-111111111111">One section</h2>
  <p id="P-22222222-2222-2222-2222-222222222222" data-origami-address="1B">
    A paragraph that uses
    <a epub:type="glossref" role="doc-glossref"
       href="backmatter.xhtml#gloss-44444444-4444-4444-4444-444444444444">hypertext</a>
    and cites a source
    <a epub:type="biblioref" role="doc-biblioref"
       href="backmatter.xhtml#bib-55555555-5555-5555-5555-555555555555">[1]</a>.
  </p>
  <figure id="P-33333333-3333-3333-3333-333333333333">
    <img src="images/apple-poster.png" alt="An apple, seen from the side."
         data-model-id="M-33333333-3333-3333-3333-333333333333"
         data-model-src="models/apple.usdz"
         data-model-media-type="model/vnd.usdz+zip"
         data-model-filename="Apple_Free_USDZ.usdz"
         data-model-bytes="2940746"
         data-model-units="m"
         data-model-extent="0.3 0.2609 0.2878"
         data-model-up="Y"/>
    <figcaption>An apple, seen from the side.</figcaption>
  </figure>
</body>
</html>
```

**`OEBPS/backmatter.xhtml`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"
      xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en" lang="en">
<head><title>Back matter</title></head>
<body>
  <section epub:type="glossary" role="doc-glossary">
    <h2>Glossary</h2>
    <dl>
      <dt id="gloss-44444444-4444-4444-4444-444444444444">hypertext</dt>
      <dd>Text with machine-followable links between its parts.</dd>
    </dl>
  </section>
  <section epub:type="bibliography" role="doc-bibliography">
    <h2>References</h2>
    <ol>
      <li id="bib-55555555-5555-5555-5555-555555555555">
        Nelson, Theodor H. (1965). A File Structure for the Complex.
      </li>
    </ol>
  </section>
  <section epub:type="colophon" id="origami-publication-info">
    <h2>Visual-Meta Colophon</h2>
    <p>This document includes Visual-Meta to enable permanent
      self-citation, metadata preservation, and seamless reference
      management across digital, Web, and printed formats.</p>
    <h3>Self-citation record</h3>
    <pre>@article{writer2026minimal,
  author = {Writer, A.},
  title  = {A minimal Origami publication},
  year   = {2026}
}</pre>
    <h3>Embedded machine-readable metadata</h3>
    <p>Structured metadata records are declared in this publication's
      package document and stored inside the EPUB container:</p>
    <ul>
      <li>Bibliographic and structural identity: <code>visual-meta.json</code></li>
      <li>Authored interaction and layout: <code>origami.json</code></li>
      <li>Bibliography: <code>references.bib</code></li>
    </ul>
    <p>To inspect the raw records, open this publication in a
      Visual-Meta-aware reader, or change the <code>.epub</code>
      extension to <code>.zip</code> and unpack the archive.</p>
    <h3>Rights</h3>
    <p>© 2026 A. Writer. Licensed under
      <a href="https://creativecommons.org/licenses/by/4.0/">Creative
      Commons Attribution 4.0 International</a>. When reusing this work,
      credit A. Writer.</p>
    <p>This publication conforms to the Origami Text 1.0 profile
      (https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0).</p>
  </section>
</body>
</html>
```

**`OEBPS/nav.xhtml`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"
      xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en" lang="en">
<head><title>Contents</title></head>
<body>
  <nav epub:type="toc" role="doc-toc">
    <h1>Contents</h1>
    <ol>
      <li><a href="content.xhtml#H-11111111-1111-1111-1111-111111111111">One section</a></li>
      <li><a href="backmatter.xhtml">Back matter</a></li>
    </ol>
  </nav>
</body>
</html>
```

**`OEBPS/visual-meta.json`**

```json
{
  "visual-meta": {
    "format": "visual-meta", "version": "1.1",
    "profile": "https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0",
    "describes": "urn:uuid:11111111-2222-3333-4444-555555555555",
    "generator": "Example writer 1.0"
  },
  "document": {
    "identifier": "urn:uuid:11111111-2222-3333-4444-555555555555",
    "work": "urn:uuid:aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
    "release": "1",
    "language": "en",
    "title": { "value": "A minimal Origami publication", "lang": "en" },
    "authors": [{ "name": { "value": "A. Writer", "lang": "en" } }],
    "keywords": ["hypertext"],
    "rights": "© 2026 A. Writer.",
    "license": "https://creativecommons.org/licenses/by/4.0/",
    "defaultDocument": "content.xhtml"
  },
  "structure": {
    "headings": [
      { "id": "H-11111111-1111-1111-1111-111111111111", "level": 2,
        "text": "One section",
        "href": "content.xhtml#H-11111111-1111-1111-1111-111111111111" }
    ]
  },
  "concepts": [
    { "id": "44444444-4444-4444-4444-444444444444",
      "name": "hypertext",
      "description": "Text with machine-followable links between its parts.",
      "tag": "concept",
      "href": "backmatter.xhtml#gloss-44444444-4444-4444-4444-444444444444" }
  ],
  "citations": [
    { "id": "55555555-5555-5555-5555-555555555555", "number": 1,
      "href": "backmatter.xhtml#bib-55555555-5555-5555-5555-555555555555" }
  ]
}
```

**`OEBPS/origami.json`**

```json
{
  "origami": {
    "format": "origami-text", "version": "1.0",
    "profile": "https://github.com/frodehegland/OrigamiText/tree/main/profile/1.0",
    "describes": "urn:uuid:11111111-2222-3333-4444-555555555555",
    "created": "2026-09-24T12:00:00Z",
    "generator": "Example writer 1.0"
  },
  "models": [
    { "id": "M-33333333-3333-3333-3333-333333333333",
      "href": "models/apple.usdz",
      "media-type": "model/vnd.usdz+zip",
      "filename": "Apple_Free_USDZ.usdz",
      "bytes": 2940746, "up": "Y", "units": "m",
      "extent": [0.3, 0.2609, 0.2878],
      "poster": "images/apple-poster.png",
      "description": "An apple, seen from the side." }
  ]
}
```

**`OEBPS/references.bib`**

```bibtex
@article{55555555-5555-5555-5555-555555555555,
  author = {Nelson, Theodor H.},
  title = {A File Structure for the Complex, the Changing and the Indeterminate},
  year = {1965}
}
```

---

## Appendix B — implementation status **[I]**

As of 8 October 2026. This specification describes the format; the
implementations are catching up to it, and this appendix says where they
are so nobody mistakes the two.

**The specification is complete.** Its three machine-checkable parts are
published with it: the schemas (§19.1), the reference validator (§19.3),
and the conformance corpus (§20), whose 25 publications pass EPUBCheck
5.2.1 with 0 errors and 0 warnings (save the one built to fail it) and
whose expected results the build regenerates byte for byte.

**AuthorKit** is the shared writer used by every Author app. It
**conforms**: 40 tests, EPUBCheck 5.2.1 reporting 0 errors and 0
warnings on a publication carrying one of every feature in this
document, both records validating against the schemas of §19.1.

**Author for macOS** has its own legacy exporter which does not conform
— duplicated semantic members across both records, BibTeX in four
places, a `document.digest`, no profile or work declaration, no
colophon, no rights metadata, and author names joined into single
strings. Its path forward is adopting AuthorKit.

**Origami Text** is the reference reader, and also a renderer: it
produces the single-column ACM EPUB that the HT ’26 proceedings were
published in, and emits `acmart` LaTeX for the two-column PDF
(Appendix C). It implements §4.4 discovery, §6.1 addressing across every
spine document, §17.3 precedence, the colophon, rights, live tables,
MathML, stretchtext and 3D figures. It does not yet read the work
identifier. As of 29 September 2026 its own EPUB writer emits the 1.0
form: `dcterms:conformsTo` and `dcterms:isVersionOf`; `visual-meta.json`,
`origami.json` and `references.bib` beside the package document,
declared by `<link rel="record">` and never as manifest items; tables
and Map layouts in the interaction record only; BibTeX only in the
bibliography record, keyed as the `#bib-` fragment and `citations[].id`;
NCName element ids with the positional address in
`data-origami-address` and no `data-id`; an equation index with
package-relative hrefs; and the §8.4 colophon generated from the same
values as the package. Its records validate against the §19.1 schemas.
As of 30 September 2026 it implements §5.5: `dc:language` and the root
`lang` from the document (detected from the text when unstated, never
assumed English), `document.language` and `forms`, author and citation
`lang`/`alternate`, the §5.5.2 value shape (and plain strings on
reading), the §5.5.3 presentation, headings in the publication's
language, and — in
Import to Format — transliteration, the system's translation of the
title and abstract, and `acmart`'s translated front matter for languages
pdfLaTeX sets. The §19.1 semantic-record schema describes §5.5.
On 8 October 2026 its writer **conforms**: five exports — four Author
documents from the golden corpus (mixed content, a map, an image,
endnotes) and an HT ’26 paper from its LaTeX source, with 24 references
and six figures — pass EPUBCheck 5.2.1 with 0 errors and 0 warnings and
the §19.3 validator with 0 errors. The validator's warnings on them are
editorial: no rights statement where the source gave none, and, for the
LaTeX paper, "CCS Concepts:" and "Keywords:" kept as body paragraphs
rather than moved into `document.ccsConcepts` and `document.keywords`
(§5.3 — a SHOULD for a converting writer).

**AuthorKit**'s sample, re-checked by the §19.3 validator, conforms; its
two warnings are the sample's placeholder models, whose stated
`data-model-bytes` are the real models' sizes.

**Owed by implementations, not by this specification:** Author for
macOS adopting AuthorKit; Origami Text's LaTeX import moving the
classification and keywords out of the body; Origami Text's BibTeX
inspection, which reads a `#`-concatenated field (`sep # " 04, 2020"`) as
a field name in `bibliography.conventions.nonStandardFields`.

### B.1 Errata this specification has absorbed **[I]**

Implementing the profile's own features and running EPUBCheck over the
result found four places where earlier drafts described an **invalid**
EPUB. They are corrected in the text above, and recorded here because
none was findable by reading — which is the argument for finishing the
corpus.

| Earlier drafts said | Error | Correct |
|---|---|---|
| `<aside epub:type="endnote" role="doc-endnote">` | `RSC-005`, `RSC-017` | `role="note"` (§8.3) |
| A posterless 3D carrier as `<a href="…usdz">` | `RSC-010`; a manifest fallback does **not** clear it | any element bearing `data-model-src`, no `href` (§7.9) |
| Nothing about declaring MathML | `OPF-014` | `properties="mathml"` (§4.5) |
| An affiliation as a single opaque line | `acmart` requires a country and errors without one | read the line from the end: institution, city, country (§C.2) |

Writing the validator and the corpus on 8 October 2026 found nine more:
places where two careful readers of the text would have built different
things. None changes what a conforming publication written to the
earlier text contains, except where a statement contradicted another.

| Earlier text said | Problem | Now |
|---|---|---|
| §1.14: a publication MUST carry the human-readable statement | §8.4 makes the colophon a SHOULD, and §18.2 its absence a warning | SHOULD, and MUST be true where present (§1.14); §20's `13` has the colophon-less publication conforming with a warning |
| §4.4: fall back to self-identification for "an unrecognised `properties` value" | the same section and §16.3 say such a link MUST be ignored | self-identification only where there is no `properties` to read (§4.4) |
| §7.3: "the href fragment's identifier is the citation's key" | `#bib-K` and key `K` in every implementation, but nothing said how one becomes the other | the key is the fragment less a leading `bib-`; `gloss-` likewise (§7.3) |
| §9.3: `level`, undefined, with examples using the `<hn>` rank | both writers number sections from 1 under an `<h1>` title | the rank less one constant, read only relatively (§9.3) |
| §9.5 and §11: mirrored fields "named as BibTeX names them" | a citation's `number` is its ordinal, BibTeX's `number` an issue | the entry's own members are listed and never mirrored (§9.5) |
| §10.3: a map `ref` is an address or a concept id | both writers also put citations in the map | any semantic-record entry id: concept, citation, heading, endnote (§10.3) |
| §7.7.1: `tex-sha256` and `mathml-sha256`, undefined | no stated input, so no two implementations could agree | `tex-sha256` over UTF-8 `tex`; `mathml-sha256` informative only (§7.7.1) |
| §20: expected extractions, undefined; every corpus publication passes EPUBCheck | nothing to diff against; `11` must fail it once | §20.1 defines the extraction; the one deliberate `OPF-067` is stated |
| §4.1–§4.2: identifiers under `https://origamitext.org/` | the domain was never registered, so neither resolved, though §4.2 says the identifier SHOULD | identifiers in the public repository; the first ones read as the same profile (§4.2) |

---

## Appendix C — rendering **[I]**

The profile says nothing about how a publication must look (§1.15). This
appendix records what the reference renderer does, because it is the
evidence that the separation works.

### C.1 The reflowable EPUB

One column, scholarly front matter, Libertinus fonts. This is the form
the HT ’26 proceedings were published in — 61 publications, all
generated from documents carrying the metadata of §5.

Two-column layout is deliberately **not** attempted in a reflowable
EPUB. Reading systems override column CSS, and two narrow columns on a
phone are worse than one. Columns belong to paged media, which is what
§C.2 is for.

### C.2 The two-column PDF

Emitted as LaTeX for ACM's own `acmart` class, then compiled:

```
pdflatex paper && bibtex paper && pdflatex paper && pdflatex paper
```

Emitting LaTeX rather than typesetting directly is a deliberate choice.
Matching `acmart` by hand — its column widths, its float placement, its
reference format, the copyright block on page one — is work without end,
and the result would always be nearly right. Emitting LaTeX makes the
output exact by construction, and costs a translator rather than a
typesetter.

The bibliography is what makes this cheap: every reference already
travels as BibTeX (§11), so `refs.bib` is nearly a copy and
`ACM-Reference-Format.bst` does the formatting.

What the translator must get right:

- **Escaping.** LaTeX's ten special characters, over every piece of text
  that is not already LaTeX. Missed escaping is the commonest way a
  generated document fails to compile.
- **The front matter is fields, not text.** `\title`, `\author`,
  `\affiliation`, `\email`, `\orcid`, `\abstract`, `\ccsdesc`,
  `\keywords`, `\acmDOI`, `\acmISBN`, `\acmConference`. This is what §5
  exists for, and a publication carrying its subject classification as a
  body paragraph cannot be typeset this way at all.
- **`\affiliation` requires a `\country`.** `acmart` errors without one.
  Affiliation lines are written "University of Southampton,
  Southampton, UK", so they are read from the end — the only part whose
  position is reliable.
- **A subject-classification path uses a literal `~`** between levels,
  so the separator must not be escaped even though the segments must be.
- **Notes become footnotes where they are referred to**, and must not
  also appear as a "Notes" section at the end. A reader files endnotes
  into the body for the screen; a printed page does not want them twice.

### C.3 What this buys **[I]**

A document written once, in Author, can be issued as a reflowable EPUB,
as a two-column ACM paper, or in a venue's template that nobody has seen
yet — because the publication states what it is and the renderer decides
what it looks like. That is §1.15 in practice rather than in principle.

---

## Appendix D — quick reference **[I]**

### Package metadata

| Property | Required | Meaning |
|---|---|---|
| `dcterms:conformsTo` | yes | the profile identifier |
| `dc:identifier` | yes | the edition |
| `dcterms:isVersionOf` | yes | the work |
| `dcterms:modified` | yes | the release |
| `schema:version` | no | human-readable release label |
| `dcterms:replaces` / `isReplacedBy` | no | supersession, retraction |
| `schema:access*` | yes | accessibility (§4.6) |
| `dc:rights` | recommended | the rights statement, as prose (§4.7) |
| `dcterms:license` | recommended | the licence, **as a URI** (§4.7) |
| `dcterms:rightsHolder` | no | who owns or manages the rights |
| `dcterms:accessRights` | no | access or embargo status |
| `cc:attributionName` / `cc:attributionURL` | no | the attribution a CC licence requires |
| `dc:creator` | yes | one per author (§5.1) |
| `dcterms:isPartOf` | no | the venue |
| `dc:subject` | no | one per keyword |

### `data-*` attributes

| Attribute | On | § |
|---|---|---|
| `data-model-src` and the other `data-model-*` | a 3D figure's carrier | 7.9.2 |
| `data-table-id` | `<table>` | 7.6 |
| `data-table-display`, `data-table-view` | `<table>` | 7.6 |
| `data-origami-address` | any block | 6.2 |
| `data-origami-rel` | a citation anchor | 7.11 |
| `data-origami-action` | a citation anchor | 7.11 |
| `data-origami-derived-from` | an embedded duplicate | 12.2 |
| `data-latex` | `<math>` | 7.7 |
| `data-id` | **forbidden** | 6.2 |

### EPUB semantics used

| `epub:type` | `role` | On |
|---|---|---|
| `biblioref` | `doc-biblioref` | a citation anchor |
| `glossref` | `doc-glossref` | a glossary reference |
| `noteref` | `doc-noteref` | a note reference |
| `glossary` | `doc-glossary` | the glossary section |
| `bibliography` | `doc-bibliography` | the bibliography section |
| `endnotes` | `doc-endnotes` | the endnotes section |
| `endnote` | `note` | one endnote (**not** `doc-endnote`) |
| `colophon` | — | the Visual-Meta colophon |

### Where each fact lives

| Fact | Home |
|---|---|
| text, structure, reading order | content documents |
| concepts, citations, structure index, endnotes, relationships, lineage, equation index | semantic record |
| scholarly front matter (§5) | the package where EPUB has a property, else the semantic record |
| table formulas, authored layouts, model index, interaction declarations | interaction record |
| bibliographic records | bibliography record; individual fields MAY be mirrored on `citations[]` |
| rights and licence | the package, mirrored in the record, stated in the colophon |
| a resource's own differing rights | the publication's prose (§4.7.3) |
| the artifact digest | outside the publication |
| reader annotations and state | outside the publication |

---

## Standards referenced

- EPUB 3.3 — https://www.w3.org/TR/epub-33/
- EPUB Structural Semantics Vocabulary — https://www.w3.org/TR/epub-ssv/
- DPUB-ARIA — https://www.w3.org/TR/dpub-aria/
- W3C Web Annotation Data Model — https://www.w3.org/TR/annotation-model/
- W3C WAI, Decorative Images — https://www.w3.org/WAI/tutorials/images/decorative/
- RFC 8785, JSON Canonicalization Scheme — https://www.rfc-editor.org/rfc/rfc8785.html
- RFC 4122, UUID — https://www.rfc-editor.org/rfc/rfc4122.html
- RFC 2119, requirement levels — https://www.rfc-editor.org/rfc/rfc2119.html
- Dublin Core Metadata Terms — https://www.dublincore.org/specifications/dublin-core/dcmi-terms/
- schema.org `version` — https://schema.org/version
- Creative Commons Rights Expression Language — https://wiki.creativecommons.org/wiki/CC_REL
- IANA Link Relations — https://www.iana.org/assignments/link-relations/
- MathML — https://www.w3.org/TR/MathML3/
- JSON Schema 2020-12 — https://json-schema.org/draft/2020-12/schema
- ACM `acmart` class — https://ctan.org/pkg/acmart
