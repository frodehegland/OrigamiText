---
title: Reader User Guide
subtitle: For macOS
author: Future Text Lab
date: 2026-12-10
---

# Reader User Guide

*For Reader on macOS, version 7.0. Reader also runs on iPad, iPhone and
Apple Vision Pro, which share your library through a community folder
(section 13). Reader was called Origami Text until version 7.0; Origami Text
is now the name of the EPUB format it reads and writes. Coming from Origami
Text? **File ▸ Bring In Origami Text Library…** brings your library across
once (section 2.3).*

Reader is a reader for scholarly documents — EPUBs and PDFs. Its home format
is the **Origami Text EPUB**: an ordinary EPUB, readable in any EPUB reader, that also
carries records about itself — who wrote it, where it was published, how to
cite it, what it cites, its glossary and its map. Because the book knows
these things, the reader can do far more with it than show pages: follow a
term through a paper, see which of its references cite each other, warn you
when a cited work has been retracted, and answer questions about your whole
library.

This guide covers everything the app does on the Mac. Read sections 1 to 6
to get going; the rest you can look up when you need it.

1. Getting started
2. Bringing documents in
3. Your library
4. Reading
5. Selecting text: the dot, its menu and Context
6. Citations and the References page
7. Highlights, comments and notes
8. AI
9. Views
10. Writing and exporting
11. Import to Format: a paper in a publisher's format
12. Finding things
13. Sharing between your devices, and Hypermedia
14. Settings, tab by tab
15. Keyboard shortcuts
16. What goes online, and when
17. Troubleshooting and contact

---

## 1. Getting started

### 1.1 The window

The main window has three parts:

- **The sidebar** on the left: your library's places (Pinned, Authors,
  Papers, Journals, Folders, Views…) and, at its foot, **Intro**,
  **Settings** and **Contact**.
- **The list** in the middle: the books in the place you chose.
- **The reading pane** on the right: the book you are reading, with the
  **foot bar** of reading words along its bottom edge.

**Intro**, at the foot of the sidebar, opens the introduction to Reader. It also opens by itself when you start the app with nothing else open.

### 1.2 Your first books

Choose **File ▸ Import…** (⇧⌘I) and pick an EPUB — or drag EPUBs onto the
window. Each joins your library and appears under **Papers**. Select one and
it opens in the reading pane. Section 2 lists everything else you can bring
in.

### 1.3 Getting back to the library

**Window ▸ Library** (⌘L) always brings the main window back, even after
you have closed it, as does clicking the app's icon in the Dock.

### 1.4 This guide

This guide is itself an Origami EPUB on your shelf: open it any time with
**Help ▸ Reader Guide**. It is updated with each new version of the
app, and the copy on your shelf is replaced when it is.

---

## 2. Bringing documents in

### 2.1 Import

Choose **File ▸ Import…** (⇧⌘I) or **File ▸ Open…** (⌘O), or drag files
onto the window.

| You import | It becomes |
|---|---|
| An **EPUB** | A book in your library, exactly as published |
| A **LaTeX** project (`.zip`, `.tex`) or **arXiv source** (`.tar.gz`) | A converted EPUB in your library |
| **ACM / JATS XML**, or a **Word paper in the ACM template** | A converted EPUB in your library |
| A **web page** (`.html`, `.xhtml`) or **OpenDocument** (`.odt`) | A converted EPUB in your library |
| A reference list: **BibTeX** (`.bib`), **RIS** (`.ris`), **EndNote** (`.enw` or EndNote XML), **CSL-JSON** | A converted EPUB in your library |
| A **Markdown**, **Typst** (`.typ`), **AsciiDoc** (`.adoc`) or **reStructuredText** (`.rst`) paper | A converted EPUB in your library |
| A **PDF** | Opens to read, in a window of its own (section 4.14); **File ▸ Import…** or **Convert to Draft…** makes its text a document you can edit |
| A **Word**, **RTF** or **Author** document | A document you can edit and publish |
| A **zip of many EPUBs** (a whole proceedings, say) | Every book joins the library at once |

**A paper and its bibliography together.** Choose or drop a paper (LaTeX,
Markdown, Typst, AsciiDoc or reStructuredText) together with its
bibliography file, and it imports as one document, every citation linked to
a reference list built from that file. Otherwise the paper's own
bibliography is used — the one it names, or one kept beside it. When that
file sits beside the paper, Reader asks once for access to its folder.

**Word papers in the ACM template** are read by their paragraph styles —
title, authors, affiliations, abstract, CCS concepts, keywords, headings,
figures, tables and references. ACM's own CCS code, which the template keeps
in the document's properties, is read too. If ACM's TAPS HTML for the paper
(same name, `.html`) sits beside the `.docx`, Reader also takes the DOI,
the ACM Reference Format, the licence, ORCIDs and equations from it.

**Author documents** import with their citations linked: each citation in
the text becomes a link to its reference.

**Equations** in LaTeX, JATS and Markdown (`$…$`, `$$…$$`) become real
mathematics (MathML). An equation using a command the converter does not
know is kept as readable text.

**A whole folder:** choose a folder in the Import panel. Every paper in it is
converted and filed, and you get one summary at the end. Papers already in
your library are skipped, so importing a folder again never makes
duplicates.

### 2.2 From the web and other places

- **File ▸ Fetch by DOI or URL…** brings in a paper from the web: type a DOI
  (such as `10.1145/3603163.3609048`) or an address. Reader looks for a
  free, legal copy — an EPUB, a PDF, or the full text at Europe PMC or
  arXiv.
- **File ▸ Browse Catalogues…** browses online catalogues of books.
- **File ▸ Open Gemini URL…** opens a `gemini://` page; Seed/Hypermedia
  (`hm://`) addresses open directly too (section 13).
- **File ▸ Import Reference Dataset…** adds a large bibliography (such as the
  ACM Hypertext series dataset). Citation cards then show its records and
  citation counts.
- **File ▸ Import Annotations…** brings in highlights and comments exported
  from another copy of Reader.
- **File ▸ Hold Up a Page…** uses the camera to read a printed page.

### 2.3 From Origami Text

Reader was called Origami Text until version 7.0. If you used Origami Text on
this Mac, choose **File ▸ Bring In Origami Text Library…** once: the panel
opens on Origami Text's library, already selected — click **Bring In**.
Reader copies its books, drafts, concepts, people and settings (Origami Text
is left as it was), then quits; open it again. macOS keeps folder
permissions and passwords for the app that was given them, so choose your
community folder and concepts folder once more, and enter any AI keys again.

---

## 3. Your library

### 3.1 The sidebar

| Place | What it holds |
|---|---|
| **Inbox** | The newest arrivals — everything added in the last 30 days, at least the 20 newest — newest first, in bold until you open them. The row is bold while anything waits. **Letters** sent from Author arrive here quietly, without bringing Reader forward, each with an envelope under its title (the letter's subject). A conversation's letters stand together, newest first; each is kept, and a letter sent twice arrives once |
| **Pinned** | The books (and authors) you have pinned, sorted by the **Title**, **Author** or **Date** tab |
| **Authors** | Everyone who wrote what you read, sorted by the **Name**, **Papers** or **Date** tab |
| **Papers** | Every book, sorted by the **Title**, **Author** or **Date** tab — click the chosen tab again to reverse the order. Settings ▸ Layout can call this **Articles** |
| **Books** | Every book you have, in print, Apple Books, Kindle, a free copy or the library — fill it by photographing your shelves (section 3.7) |
| **Journals** | Books grouped by the journal or proceedings they belong to. Settings ▸ Layout can call this **Proceedings** |
| **Meetings** | Meeting transcripts from Author, listed by series as Proceedings lists its journals — each with how many meetings it holds — and **Unlabeled** for transcripts that name none. A series opens to its timeline: the people across it with their share of the speaking, its meetings newest first, and the terms that recur |
| **Letters** | Correspondences, the same way |
| *Your name* | The papers you wrote |
| **References** | Every work your library cites, each once — however many of your papers cite it — with its warning (Retracted, Expression of Concern…). Sort by the **Title**, **Author** or **Date** tab, and click the chosen tab again to reverse: by title the rows show titles, by author the authors' names, by date both, with the year. Choose one to see everything known of it: its marks and what they mean, abstract, topics, citations by year, a free copy, and the papers on your shelf that cite it. Filled by **Check Library Now** (Settings ▸ Reading ▸ References), and read by your Vision Pro's Library room |
| **To Acquire** | Works you have asked to get (it appears when there is something on it) |
| **Writing** | **New Document** starts your own writing (⌘N); **Drafts** lists what you are writing (section 10). Right-click Drafts for New Book |
| **Hypermedia** | The Seed spaces you follow (section 13) |
| **Folders** | Your own groupings; **Add Folder** makes one |
| **XR** | Graphs and Timelines for the Vision Pro |
| **Views** | Annotations, People, Defined Concepts, Concept Space, Tracked Concepts and the library views (section 9) |

Right-click **Papers** to show only unread books.

**More room to read.** Click the place you are in — **Inbox**, **Pinned**,
**Papers**, a folder — again, and its list of papers folds away, so the
reading takes its width. Click it once more and the list comes back.
Choosing another place brings its list back too.

### 3.2 A book's menu

Right-click any book in a list:

- **File Under ▸** a folder, or **New Folder…**; **Remove from Folder**;
- **Copy to Cite** — its citation, ready to paste into your writing;
- **Read Beside "…"** — read it next to the book that is open (section 4.12);
- **To Read** — mark it to come back to; To Read books lead every list,
  newest first, ahead of the pinned, with a teal bookmark. A book marked To
  Read on the iPhone or iPad opens here at the paragraph it was marked at.
  **Remove from To Read** takes it off;
- **Pin** — keep it at the top of every list;
- **Set Aside** — move it out of the way without deleting it; it waits behind
  the **Set Aside** pill at the foot of the list until you **Bring Back** it;
- **Move to Trash**.

To Read, Pins and Set Aside travel to your iPhone, iPad and Vision Pro.

### 3.3 Journals and proceedings

Choosing a journal focuses the sidebar on it alone: its name, its
**Authors** (with sort buttons — first name, last name, or most papers across
the series) and its **Concepts**. The **AI Analyse** pill reads the whole
journal and gathers its topics. Click **Reader** at the top of the
sidebar, or press **Esc**, to see every place again.

Right-click a journal for **Re-Generate AI Analysis**, and to merge two names
for the same venue (**Is the Same As ▸**) or separate them again
(**Separate ▸**).

### 3.4 The journal Map

Open a journal and choose **Map** above the list. Every article becomes a
card on a plane:

- **drag** cards to arrange them as you think about them;
- **click** a card to lift it and read its abstract; **double-click** to open
  the article;
- **right-click** to Pin or Set Aside;
- **⌘A** selects every card; dragging one then moves them all;
- **Find**, at the Map's foot, lights up the matching cards;
- the **view menu** at the foot rearranges the cards: **Default** (your own
  arrangement), **Topics**, **Authors**, **People**, **Author Rank**, and any
  views you have saved with **Save Current View…**. **Share View ▸** puts a
  saved view in the community folder for your other devices;
- **Topics**, at the foot, shows the topic bar: up to twelve topic magnets
  along the top, each article standing under the one it belongs to. Edit a
  magnet's name to change it; click one to see threads to its articles.

Your Default arrangement appears the same on your other Mac, your iPad and,
at its own depth, in the Vision Pro.

### 3.5 Authors and people

Click an author to see their papers in your library. Right-click to **Pin**
them or **Set Aside**. **People**, under Views, holds people you add
yourself, with their profiles; Settings ▸ Author can draw portraits for
them.

### 3.6 To Acquire

A work you ask to get — from a citation card's **Acquire** — waits here, with
buttons to look for it: **DOI**, **Open Copy**, **Scholar**, **Books** and
**Open Library**. When the work arrives in your library — as an EPUB or a PDF,
on this Mac or another device — Reader recognises it by its DOI, or by
its title and first author, crosses it off the list and tells you so. You can
still dismiss a wish by hand.

### 3.7 Books

**Books** lists every book you have, in whatever form: on your shelves in
print, in Apple Books, in Kindle, as a free open-rights copy, or as an EPUB in
your library (the library's own book EPUBs appear here by themselves).

- **Drop a photo of books** on the list — a shelf of spines (straight on,
  readable) or a single cover; from Finder, Photos, a browser or a screenshot.
  Or take one now with your iPhone: click the list, then **File ▸ Import from
  iPhone or iPad ▸ Take Photo**. Reader reads the spines, looks each one
  up, and adds the books it is sure of as books in print. The spines it is
  not sure of wait under **Not Sure**, each with its picture, what it read, the
  books it might be (**This Is It** adds one), a search, and buttons to look in
  Apple Books, the Kindle Store, Open Library and the web. **Not a Book** clears
  one.
- The **Title**, **Author** and **Date** tabs sort the list; **Find** at the
  foot narrows it.
- A book's page shows the forms you have it in, each opening where it lives:
  **Open in Books** (Apple Books opens the book if you own it there, otherwise
  its Store page), **Open in Kindle** (the Kindle app, or Kindle for Web when
  the app is not installed), and **Open** for the library's copy. **Search**
  under *Find It Digitally* finds it in the Apple Books Store (**Link** the
  right one), and finds free copies at Project Gutenberg and the Internet
  Archive — **Download to Library** brings an EPUB straight in. For Kindle,
  **Search Kindle Store**, then paste the book's Amazon link to link it.
- **Annotations**, as for an EPUB: give the printed page, the words there
  (optional) and your note. Words with no note are a highlight; a note with no
  page is about the whole book. They are kept as standard W3C Web Annotations
  (JSON-LD) beside your books and shared with your other devices through the
  community folder; **Export Annotations…** saves them as a file. Each names
  the book by its ISBN, so other apps can tell which book they are about.

A book added in any form crosses it off To Acquire.

---

## 4. Reading

### 4.1 Opening a book

Select a book and it opens in the reading pane, at its beginning. (Settings ▸
Reading ▸ **Reopen books where I left off** opens it where you stopped
instead.)

**A book you only want to glance at:** double-click an EPUB in the Finder.
It opens in its own window and is not added to your library; **Import to
Library**, at the foot of that window, adds it if you change your mind.

### 4.2 The foot bar

The words along the bottom of the reading pane choose how you read. From
left to right:

| Word | What it does |
|---|---|
| **AI** | This Mac's model reads the book: the **AI** summary, and **Issues** beside it (section 8) |
| **Scroll** | The book's own pages, in a column you scroll through |
| **Outline** | Folds the book: **Outline** (headings alone), **Overview**, **Citations** |
| **Horizontal** | Pages side by side, like a printed spread — two, or more on a wide window |
| **Focus** | One section at a time: **Focus**, **Sentence**, **Paragraph**, **Word** |
| **References** | Every work the paper cites (section 6) |
| **Map** | The author's Map of the document, when it carries one (section 4.7) |
| **Transcript** | For meeting transcripts only: turns grouped by speaker |

The word in bold is the one you are in. Choose a word again, or another
word, to leave a fold or a page such as References.

At the left of the foot bar: **To Read** (the bookmark), **pin** and **set
aside** for the open book. At
the right: **Contents** (every section, one click away; in Scroll also **Go
to page**), and the type controls (section 4.9).

### 4.3 Scroll

The book's own pages, as published, in a comfortable column. In Scroll:

- the **←** and **→** keys move to the previous and next paper in the list;
  **↑** and **↓** step through the headings;
- the progress readout shows how far you are and how many minutes are left;
- **Bookmarks** keep places: **Add Bookmark Here**, then choose one to
  return;
- **Metadata**, at the end of a book that carries Visual-Meta, shows its
  metadata in full: the package's own details, then the Visual-Meta,
  interaction and bibliography records, exactly as the book holds them;
- the **margins** can hold the document's **Outline** or your
  **Annotation** for the whole document (Settings ▸ Reading ▸ Margins). As
  standard, your Annotation is in the left margin — it reads *Annotations
  for this document* until you write in it — and the Outline is in the
  right. The Outline margin shows where you are and jumps where you click;
  margins hide themselves after a few seconds unless you turn that off.

### 4.4 Outline, Overview and Citations

**Outline** folds the paper to its headings — its skeleton. Click a heading
to open that section in place. **Fold** (⌘−) and **Unfold** (⌘=) go level
by level.

**Overview** shows each section's heading with what it holds: pictures of
the people, places and organisations it mentions, its names, its Marked and
bold lines, your highlights and comments, and its citations. Choose what
appears in Settings ▸ Overview.

**Citations** shows each heading with the works its section cites.

### 4.5 Horizontal

Pages side by side, like a book. Use the arrow keys or the trackpad to turn
pages. In Horizontal the paper's title shows at the left of the foot bar.

### 4.6 Focus

One section alone, to settle into; the arrow keys move through. Its
companions:

- **Sentence** — one sentence at a time;
- **Paragraph** — one paragraph at a time;
- **Word** — speed reading, word by word at the pace you choose.

### 4.7 The author's Map

A book made in Author can carry the author's **Map**: the document's defined
concepts, arranged where the author placed them. When it does, **Map**
stands among the foot bar's words, right after **References**. Click it, or
press **⌘M**, and the Map takes the place of the text. The foot bar then reads
as Author's does in Map mode: **Ask AI | Views** at the left, the mode words in
the middle with **Map** in bold, and **Select | Show | Layout** at the right.
**⌘M**, **Map** again, or any other mode word returns to the reading.

The Map works as Author's does:

- **Click** a concept to select it. Its connections appear: a **solid line**
  to each concept its definition mentions, a **light line** from each
  concept whose definition mentions it. Point at a solid line to read the
  sentence that makes the connection. A connected concept outside the window
  shows as a small label at the edge; click it to bring it into view.
- **Shift-click** or **⌘-click** to select more; **drag** across empty space
  to select a group; click empty space to clear.
- **Double-click** a concept to read its definition. When the text uses the
  concept, **Show in Text** returns to the reading folded to every place it
  is used, highlighted, as Find does (**⌘G** steps through them).
- **Space** shows only the selection and what it connects to; **Tab** selects
  what it connects to; **Z** zooms out to see everything, and back; **G**
  gathers the concepts closer; **⌘F** finds concepts by name or definition.
  Scroll to move about; pinch to zoom.
- **Drag** concepts to arrange them your way. **Layout** offers Author's
  arrangements: **Magnetic Center**, **Islands**, **Spine** and **Orbits**,
  and align, distribute, sort and gather for a selection. **Views** keeps
  arrangements under a name. **Ask AI** answers questions about the Map's
  concepts with the model you chose (section 8).

Your arrangements are yours: they are kept on this Mac and never change the
book. **Layout ▸ Author's Layout** puts the author's arrangement back.

### 4.8 Full screen

Press **Esc** or use the green window button. In full screen the sidebar
slides in when you move the pointer to the left edge, and away when you
leave.

### 4.9 Type, theme and colour

- **Theme:** the palette button at the foot, or Settings ▸ Reading ▸
  **Theme**. Choose from High Contrast, Sepia, Grey, Gentle, Low Contrast,
  Warm, Cool, Cream, Night, Solarized and more — or make your own with
  **Edit Theme Colors…**. The References page, the context panel and the
  menus follow your theme.
- **Type:** in Scroll, the type popover sets **Size**, **Spacing**, **Width**
  (Wide, Medium, Narrow), **Justify**, **Hyphenate**, and **Publisher's
  Styles** (the book's own type). In Horizontal and Focus, the **Aa** menu
  sets text size, line spacing and measure, and how **Citations** (Author
  Date, [Number], Superscript), **Notes**, **Marked Text**, the **Glossary**
  and **Stretchtext** appear.
- **View ▸ Bigger Text** (⇧⌘+), **Smaller Text** (⇧⌘−), **Looser Lines**
  (⌥⌘+), **Tighter Lines** (⌥⌘−).
- **Fonts:** Settings ▸ Reading ▸ Fonts sets the body and heading typefaces
  used everywhere.

In Horizontal and Focus, more reading aids sit at the foot: text colouring by
**Grammar**, **Meaning**, **Argument** or **Key Statement**; the **¶** popover
(paragraphs, **Flow**, colour key sentences); **Bionic Reading** and a
**Reading Ruler**.

### 4.10 Flow and paragraph numbers

**View ▸ Flow** (⇧⌘F) breaks the text into reading lines at sentence and
clause marks. **View ▸ Paragraph Numbers** shows numbers in the margin;
click one to copy a link to that paragraph.

### 4.11 Reading aloud

The speaker button at the foot reads the page aloud (Space starts it).
Choose the voice in Settings ▸ Assistive: Apple's system voices, or a
neural voice that runs on this Mac.

### 4.12 Reading two documents side by side

Right-click a book and choose **Read Beside "…"**, or use **Go ▸ Read in
Parallel**. **Exit Parallel Reading** returns to one. **Go ▸ Back** (⌘[) and
**Forward** (⌘]) move through the documents you have opened.

### 4.13 Links, figures and notes

- **In-document links** ("see Figure 2", "Section 3") jump to their place.
- **Double-click a figure** to open it in its own window.
- A **figure that links to Interatlas** (or elsewhere) shows a small badge;
  click it to open the link; right-click for **Show Image** and **Show
  Reference**.
- **Footnotes and endnotes** open where you click them, as a popup or in
  place (Settings ▸ Reading ▸ Citations & Notes).
- A paper's **authors** are shown with their affiliation, email and ORCID,
  which are live links.

### 4.14 PDFs

A PDF opens to read in a window of its own, sized to its page: double-click
it in the Finder, drop it on Reader's icon or window, or choose **File ▸ Open
PDF…** (⌥⌘O). **File ▸ Open Recent PDF** and the sidebar's **PDFs** section
bring back the ones you have read. A locked PDF asks for its password.

- **Escape** shows two pages side by side, full screen; Escape again goes
  back. The **arrow keys** turn pages. **Focus Mode** (⇧Space) leaves the
  page alone on the screen.
- **Panels**, each one key away and gone again: **Contents** (⌘1) — the
  PDF's own outline, or its Visual-Meta headings; **Highlights** (⌘2);
  **Search** (⌘F); **Info** (⌥⌘I) — the abstract and Visual-Meta record.
- **Select text** and a **dot** appears after it; click the dot for its
  commands: the eight kinds of mark — **Highlight, Important, Quotable,
  Great, Disagree, Language Issue, Problematic, What is this?** — plus
  strikethrough and a colour of your own; **Ask AI**; **Find** in the
  document, in your library or online; **Copy** as text, quote or citation,
  and **To Cite** (⇧⌘C), which Author pastes as a live citation. Click
  without a selection for the document's own commands: **Annotate
  Document…**, **Add Sticky Note**, **Ask AI** (Analysis, Timeline, People)
  and the **View** filters that show one kind of mark at a time.
- Which commands appear is yours to choose in **Settings ▸ PDF**, with how a
  PDF is shown when it opens and the name your notes carry.
- Marks made in **Reader 6.7, Preview or Acrobat** are read in. Your own
  marks and notes are kept beside the PDF in Reader, never written into it;
  **View ▸ PDF ▸ Save Annotated Copy…** writes a copy that carries them.
- **View ▸ PDF** holds the display — Displays as Book, zoom, single or two
  pages, continuous or not — and **Convert to Draft…**.

---

## 5. Selecting text: the dot, its menu and Context

Select words in **Scroll** or **Horizontal** — drag across them, or
double-click a word — and a small **chrome dot** appears just below and to
the right of where you let go, where a finger curls down to it.

**Move the pointer onto the dot** and its menu appears:

| Item | What it does |
|---|---|
| **Show All** | Folds the paper to its headings and every sentence that uses the selected words, each highlighted. **⌘G** and **⇧⌘G** step through them. Choose a reading word to leave |
| **Annotate** | Highlight the words as **Important**, **Quotable**, **Great**, **Disagree**, **Language Issue**, **Problematic**, **What is this?**, **Highlight** or **Strikethrough** — or **Comment…** |
| **Copy as Citation** | Copies the words as a cited quote, with the book's citation, ready to paste into your writing |
| **Context** | Opens the context panel |

**The context panel** tells you what is known about the selected words:

- the **definition**, when the paper's glossary defines them;
- a **profile**, when the words are a person your library knows;
- **In this paper** — how often the paper uses the words, with the first and
  last sentences that do;
- **Your notes** — your highlights and comments on the same words, in any
  book;
- **In your library** — other papers that use the words, in their title or
  text. Click one to open it.

Drag the panel by its title bar to move it; close it with the round button
at its left. While it is open it follows each new selection.

**Prefer the Mac's own behaviour?** Settings ▸ Reading ▸ Selection:
**Custom** shows the dot; **System** leaves only the right-click menu.

**The right-click menu** on a selection still offers everything:
**Show Definition**, **Highlight ▸**, **Add Comment…**, **Copy to Cite**,
**Copy**, **Look Up**, **Translate**, and in Horizontal also **Lift** (float
the quote on the page as a slip) and **AI ▸** (your own prompts).

---

## 6. Citations and the References page

### 6.1 The citation card

Click a citation in the text — [3], or "(Hegland 2025)" — to see its card:
the work's title, authors, year and abstract. Where the paper did not carry
an abstract, Reader asks Crossref and Semantic Scholar (and OpenAlex, if you
have a key) and shows what they know, naming the source.

From the card:

- **Open Original** / **Open in Library** — when the work is on your shelf;
- **Open on the Web** and **Online** — find the work on the web;
- **Acquire** — put it on your To Acquire list;
- **Copy BibTeX**;
- **View as Tree** — the works it cites, and the works those cite;
- **Cites N works** — expand to see what the work itself cites. A work that
  is also one of this paper's references has an **←** arrow: click it to
  open that work's card. **Double-click** any work in the list to look it up
  in its own card, with **Acquire**.

When a work has marks (section 6.3), the card lists each with what it means
and its evidence.

**Books from other publishers.** A book that is not an Origami EPUB usually
cites only by number — [1], [3, 7], [2–5] — with its References printed at
the end. Reader reads that list when it imports the book, picking out each
entry's authors, year, title and DOI where it can, so a click on [1] opens
that entry's card like any other — with an abstract looked up online, and
Acquire. It works in Scrolling and in the native views. It only happens when
the book has a References (or Bibliography) section with at least three
entries; a number that is not in the list stays as printed.

### 6.2 The References page

**References**, at the right of the foot bar, shows every work the paper
cites, as a whole page in your reading theme. Choose how they are listed
with the tabs at the top:

| Tab | Shows |
|---|---|
| **As Cited** | The paper's headings, each with the works its section cites, in the order it cites them. A work cited in several sections is marked **1st**, **2nd**…; hover to see every section that cites it. Works never cited in the text gather at the end |
| **Title** | Alphabetical by title |
| **Author** | Alphabetical by first author, the names large |
| **Date** | Newest first, grouped by year |
| **Time Map** | The works on a plane, one column per year, oldest at the left |
| **Concept Map** | The works on a free plane, arranged by how they relate |

Click a work to open its card. Right-click for **Show Citation Card**, **Open
in Library**, **Open on the Web**, **Read the Free Copy**, **Show Citation
Tree** and **Copy Citation**.

### 6.3 Marks: what Reader knows about each work

Under each work, small marks tell you its standing.

**Trust — shown as pills:**

| Pill | Means |
|---|---|
| **Retracted** (red) | Formally retracted; its findings should not be relied on |
| **Withdrawn** (red) | Withdrawn by its authors or publisher |
| **Not Replicated** (red) | Later studies repeated it and did not find the same result |
| **Expression of Concern** (orange) | The publisher has warned that its reliability is in question |
| **Replication Mixed** (orange) | Later attempts to repeat it disagree |
| **Preprint** (blue) | Not yet peer reviewed; shows nothing once a published version exists |
| **Replicated** (green) | Later studies repeated it and found the same result |
| **Corrected** (grey) | The publisher has issued a correction |
| **Unverified** (grey) | The reference could not be confirmed to exist — check it |

**Importance, kind, use and access — shown as words:** **Foundational**
(cited by several of this paper's other references), **Top 1% Cited** or
**Top 10% Cited** (with an OpenAlex key), **Classic**, **Cited N×**; the kind
of work (**Data**, **Software**, **Review**, **Meta-analysis**, **Book**,
**Chapter**, **Thesis**, **Report**, **Web**); **Key** (cited three or more
times in this paper) and **Self** (shares an author with it); **In Library**
and **Open Access**.

A red line at the top of the page counts any retracted, withdrawn or
not-replicated works the paper cites.

**You may know better.** In a citation card, click any pill and choose
**Remove**. Reader remembers this on your Mac for that work, in every
document that cites it. **Restore** in the same card brings it back.

**Where the marks come from:** the Retraction Watch database and FORRT's
replication database, both kept on your Mac and checked offline; Crossref,
the DOI system, DataCite, Unpaywall, OpenCitations, OpenAlex and scite,
asked once a month per work. **Supported N · Disputed M** is scite's count
of the later papers' statements that back the work or contest it. Turn any
of them off in Settings ▸ Reading ▸ References (section 16).

**For the whole library at once — and for your headset:** Settings ▸
Reading ▸ References ▸ **Check Library Now** looks up every work your
library cites, politely and one at a time, and writes what it finds to the
community folder. Your Vision Pro reads it there: each cited work's card in
the room wears its warning (Retracted, Withdrawn, Expression of Concern…),
and opening it shows its standing, abstract, topics and how it is cited —
owned or not. A work is checked again after a month.

### 6.4 The Time Map

The works stand in columns by year, oldest at the left. A line joins two
works when one cites the other — the newer always citing the older. Reader
finds these lines by reading each cited work's own reference list: from your
shelf when the work is there, otherwise from Semantic Scholar, OpenAlex,
Crossref and OpenCitations. The status line shows progress the first time;
afterwards the answers are kept.

- **Drag** a card up or down to arrange its column; it cannot leave its year.
- **Click** a card to lift it: its lines brighten and unconnected works step
  back. **Double-click** to open its card.
- **⌘A** selects every card.
- **View**, beside the tabs, orders each year's column: **As Arranged**,
  **Title**, **First Author**, **Most Cited**, **Cited by These References**,
  **Cited Most in This Paper**, **Venue**, or **Trust (warnings first)**.
  Dragging a card while a sort is shown makes the arrangement yours again.

### 6.5 The Concept Map

The same works on a free plane: drag them anywhere. **View** arranges them:

| View | Arranges the works |
|---|---|
| **As Arranged** | Where you put them |
| **Citation Network** | Works that cite each other drawn together |
| **Shared References** | Works that cite the same earlier works drawn together (bibliographic coupling) |
| **Cited Together** | Works this paper cites in the same paragraph drawn together |
| **By Section** | Under the section of this paper that first cites them |
| **By Author** | Under the authors who recur in the list |
| **By Venue** | By journal or conference |
| **Core & Periphery** | The most connected works at the centre, the rest in rings outward |

---

## 7. Highlights, comments and notes

- **Highlight** selected words from the dot's **Annotate**, or right-click ▸
  **Highlight ▸**. Each kind has its own colour; rename the kinds and change
  their colours in Settings ▸ Annotations.
- **Comment** on selected words with **Comment…** or **Add Comment…**.
- **A note on the whole document:** right-click the page's background ▸
  **Add Note…**, or set a margin to **Annotation** (Settings ▸ Reading ▸
  Margins) and write in it.
- **A note anywhere on the page** (Horizontal): right-click ▸ **Note Here…**.
- **Lift** a quote: it floats on the page as a slip you can move.

Your annotations are yours: they are kept beside the book, never written
into it, and every one of them is listed under **Views ▸ Annotations**.
Click a painted highlight to see its comment or remove it.

---

## 8. AI

### 8.1 Which model

Settings ▸ AI ▸ **Language Model** chooses the model every AI feature uses:
Apple's built-in model on this Mac, or a model server you add — such as
Ollama running on your own Mac (**Add a Model or Server**, **Find a model for
this Mac…**). Nothing is sent to a server unless you choose one.

### 8.2 The AI reading

**AI**, at the left of the foot bar, reads the open paper:

- **Aim** and **Conclusion** — what the paper sets out to do, and what it
  finds;
- **In the rest of the paper** — what else you will learn if you read on;
- a plain-language summary;
- **Names**, **Keywords** and a **Glossary** of terms the paper introduces or
  uses in its own way, each with its first and last use in the paper.

Names and keywords are checked against the paper's text, so only words the
paper really uses appear.

- **Click a keyword or name** and the paper folds to every sentence that
  uses it (the same as **Show All**).
- **Column View**, at the foot, opens those results in a column on the right
  instead, half the screen; click a result to read the paper there.
- **Issues**, beside the summary, notes problems of logic, factual
  correctness and structure. Click an issue to set it aside.
- **Regenerate** asks again; **Remove** discards the reading; **Edit
  Prompt** changes the instructions the model is given (also in Settings ▸
  AI ▸ AI Prompts).

### 8.3 Ask the Library

**Views ▸ Ask** answers a question from your own library: type "What does
my library say about…", and the answer cites the passages it rests on.
Click a source to open it.

### 8.4 Concepts

Concepts are gathered from what you read and appear in **Views ▸ Concept
Space** and **Tracked Concepts**. **Add Concept** tracks one of your own.
A journal's **AI Analyse** gathers its topics for the Map.

---

## 9. Views

**Views**, in the sidebar, hold whole-library ways of seeing:

- **Annotations** — everything you have highlighted or commented on;
- **People** — the people you follow, with profiles;
- **Concept Space** and **Tracked Concepts**;
- the library views you have switched on — **Ask**, **Glossary** and
  **Lineage** to begin with. **Edit Views** chooses which appear, from
  Sphere Weave, Connections, The Weave, Author's Circle, The Stranger,
  Geometries, Glossary Space, K. Nav, AI Insights, Themes, Open Questions,
  Agreements, Disagreements, The Deal, Z, ZigZag, zzStructure and Citation
  Tree.

Views wear your reading theme (Settings ▸ Reading), apart from the few with
a palette of their own — The Weave's night sky, the Sphere, ZigZag and
zzStructure's cells, and The Deal's card table. A book you click in any
view opens in the reader. The AI views read a share of each of your newest
books, so they answer from a whole shelf of long texts.

Settings ▸ **View Modules** turns views on and off, imports views made by
others, and helps you make your own.

**Defined Concepts** is your own vocabulary, shared with Author. Each
concept has a term, your definition, other names, a kind, where it appears
in your books, links to related concepts, and matches to the same idea
elsewhere (a Wikidata item, an ACM CCS node). **Import** brings concepts
in: from every book in the library (their Visual-Meta glossaries), from an
Author document's glossary, or from another concept library folder, such
as Author's own in iCloud Drive ▸ Author ▸ Concepts. **Export SKOS** writes
the library for any other vocabulary tool. The library is a folder of plain
JSON files, one per concept, each a log of its definitions and uses, in the
format Author writes; Settings ▸ **Concepts** chooses the folder. Put it in
a synced folder and every device and app shares it, and nothing is ever
lost: two copies of a concept always merge.

---

## 10. Writing and exporting

- **File ▸ New Document** (⌘N), **New Note** (⇧⌘N), **New Book** (⇧⌘B) and
  **New Author** (⌥⌘N) start your own writing. **File ▸ Save** (⌘S) saves it.
- **Your drafts are Author documents.** Each is saved as a `.liquid`
  package, the same file the Author app writes, so **Open in Author** in
  the editor's toolbar hands the very document to Author and back again.
  Drafts written before this change were converted on first launch; the
  old `.origamitext` files are kept in Drafts/Migrated inside the app's
  Application Support folder.
- **Formatting** lives in the **Format** menu, with Author's shortcuts:
  Heading 1–3 (⌘1–⌘3) and Body (⌘0), Bold (⌘B), Italic (⌘I), Bullet (⌘8)
  and Dash (⌘9) lists, Code, Weblink (⌘K), Citation (⌘T), Insert Image and
  Insert Table. Right-clicking the text offers the same.
- **Images** come in by Insert Image, by dropping a picture file onto the
  text, or by pasting one; each sits in a paragraph of its own and exports
  into the EPUB. Type the caption on the line under it.
- **Tables**: Insert Table asks for rows and columns; pasting a selection
  from a spreadsheet makes one at once. Click a table to edit its cells; a
  cell beginning with `=` is a formula (`=SUM(A1:A3)`).
- **Citing**: paste a DOI (or a doi.org link) and Crossref supplies the
  record, which appears as "(Surname Year)"; paste a BibTeX entry and it
  becomes a citation the same way. With words selected, ⌘T quotes them
  and puts the label after. Every record travels in the document and is
  listed at export; **Preflight References…** checks them first.
- **File ▸ Export…** (⇧⌘E) publishes a document as an Origami EPUB. For a
  draft it first asks what Author asks: the header's style (Plain is the
  title alone, Basic the title and authors' names, Full front matter the
  paper's authors with affiliations and contact lines, venue and date,
  abstract, CCS concepts, keywords and rights), the authors with email,
  ORCID, institution, city and country, the conference or journal, DOI and
  ISBN, the abstract, keywords, CCS concepts and the rights statement. The
  answers are kept with the draft, and the abstract and keywords land where
  Author keeps them, so the two apps show the same.
- **File ▸ Export as Gemtext (.gmi)…** for the Gemini network.
- **File ▸ Export to XR (Author Map)…** takes a Map into Author's spatial
  view.
- **File ▸ Export Library Manifest…** writes a list of everything in your
  library.

---

## 11. Import to Format: a paper in a publisher's format

**File ▸ Import to Format…** takes a paper and produces it in a publisher's
format, as **LaTeX, PDF and EPUB**. Your original file is never changed.

### 11.1 What you can start from

An EPUB; Word (`.docx`, `.doc`); OpenDocument (`.odt`); RTF; LaTeX (a
`.tex`, a project zip — including Overleaf's download — or an arXiv source
`.tar.gz`); Markdown; a web page (`.html`); JATS XML; PDF; an Author
document; or a reference list on its own (`.bib` or CSL-JSON). For LaTeX,
choose the project zip rather than a single `.tex` — only the project brings
its bibliography.

### 11.2 The sheet

A sheet shows everything about the paper, filled in from the file. **Every
field can be corrected** for this conversion:

- **Format** — the publisher: **ACM** (conference proceedings, and ten other
  ACM formats), **IEEE**, **Springer LNCS**, **Elsevier**, or **Preprint**.
  Only ACM's conference format (`sigconf`) is fully verified; the others are
  marked.
- **Paper** — title, subtitle, date and abstract.
- **Language and translation.**
- **Authors** — name, affiliation (*Institution, City, Country*), email and
  ORCID for each; add, remove and reorder. A mistyped ORCID is flagged.
- **Venue and identifiers** — at the top, paste the **ACM rights code** that
  ACM's eRights form gives you, and the year, licence, conference, DOI and
  ISBN fill themselves in. Or type the venue, short name (e.g. *HT ’26*),
  dates, place, DOI and ISBN.
- **Classification** — keywords and CCS concepts. Paste the code from ACM's
  CCS tool straight in.
- **Rights and output** — the licence (Creative Commons CC BY and its
  variants, rights retained, licensed to ACM, copyright transferred to ACM, or
  none); the **ACM upload name**; **Also write an EPUB in this style**; **Keep
  the Visual-Meta colophon**; **Also compile to PDF**.

The foot of the sheet lists anything the paper lacks, so nothing surprises
you in the result. Choose **Process**.

### 11.3 What you get

A folder holding `paper.tex`, `refs.bib`, the images, a README, the EPUB if
chosen, and the PDF. For ACM, also the **upload ZIP** exactly as ACM's TAPS
system expects it (`pdf/` and `Source/`, named like `ht26-3`).

### 11.4 Making the PDF

The PDF needs TeX on your Mac (MacTeX, free). If it is missing, the sheet
offers **Get MacTeX…**; install it and choose **Check Again**. Because of the
macOS sandbox, the first time the sheet offers **Save Compile Helper…**:
click it and press **Save** without changing the folder or name. From then on
PDFs are made automatically.

**The current ACM template, always.** Reader fetches the current release of
ACM's `acmart` class from CTAN, builds it once, and sets every ACM paper with
it — whatever version your TeX installation has. The line under **Also
compile to PDF** shows the version used and **Check Now** looks for a newer
one.

If something fails, the message says which part and why; the other parts are
still written.

---

## 12. Finding things

- **Find** — the field at the foot of a list searches titles, authors and the
  full text of your library. Results that match only in the text appear under
  **In the Text**, each with the passage.
- **Find in a book** — **View ▸ Find** (⌘F) in the open book; **Find Next**
  (⌘G) and **Find Previous** (⇧⌘G); **All Chapters** searches the whole
  book.
- **Show All** — select words and choose **Show All** from the dot's menu
  (section 5).
- **Where Have I Read This?** (⌥⌘F) — copy a phrase from anywhere, such as an
  email or a web page, and choose this command: Reader shows where in your
  own reading it appears. It is also in every app's **Services** menu.
- **The Links panel** — **Window ▸ Show Links Panel** (⌥⌘L) shows everything
  the current document links to, what links to it, and where your library
  cites it.

---

**Every list** — Papers, Pinned, Books, Authors, Journals, Meetings, References, To Acquire and the rest — has **Find** at its foot, in full screen too: type, and the list keeps only what matches.

## 13. Sharing between your devices, and Hypermedia

**File ▸ Choose Community Folder…** (⇧⌘O) picks a folder — usually in iCloud
Drive — that your Mac, iPad and Vision Pro all use. Books placed there appear
on every device; pins, Set Aside and Map layouts follow. **Rescan for
EPUBs** (Settings ▸ Library) reads the folder again.

**Hypermedia (Seed):** Settings ▸ Hypermedia connects Reader to the Seed
Hypermedia network: create an account or sign in, and follow spaces. The
spaces you follow appear in the sidebar's **Hypermedia** section, where you
can read and comment.

---

## 14. Settings, tab by tab

| Tab | What it holds |
|---|---|
| **Author** | Your name, title, ORCID and affiliation; contact portraits; people you have muted |
| **Editor** | Editing preferences, and checking references with Crossref |
| **Reading** | Theme and colours; **Margins**; **Citations & Notes**; reopening where you left off; **Selection** (Custom dot or System); triple-click; **Cited Works** (online lookups and your OpenAlex key); **References** (the databases and checks of section 6.3); **Fonts** |
| **Overview** | What the Overview shows under each heading, and its pictures |
| **Assistive** | Reading aloud: the voice and its speed |
| **Annotations** | The highlight kinds: their names and colours |
| **Layout** | The list's title font; what the library and venues are called |
| **Library** | The community folder; your Reader library; what **Where Have I Read This?** searches; which apps open Interatlas and Liquid links; reference datasets |
| **Hypermedia** | Your Seed account and the spaces you follow |
| **AI** | The language model; servers; the AI prompts; relevance; person profiles |
| **View Modules** | Which library views appear; importing and making your own |
| **Open Source** | The Origami document format and EPUB profile, to read or give to an AI |

---

## 15. Keyboard shortcuts

| Shortcut | Does |
|---|---|
| ⌘N | New Document |
| ⇧⌘N | New Note |
| ⇧⌘B | New Book |
| ⌘O | Open… |
| ⇧⌘I | Import… |
| ⇧⌘O | Choose Community Folder… |
| ⌘S | Save |
| ⇧⌘E | Export… |
| ⌘0 / ⌘1 / ⌘2 / ⌘3 | Body / Heading 1 / 2 / 3 (writing) |
| ⌘B / ⌘I | Bold / Italic (writing) |
| ⌘8 / ⌘9 | Bullet list / Dash list (writing) |
| ⌘K / ⌘T | Weblink… / Citation… (writing) |
| ⌘W | Close |
| ⌘L | Library |
| ⌥⌘L | Show Links Panel |
| ⌘F | Find |
| ⌘G / ⇧⌘G | Find Next / Find Previous |
| ⌥⌘F | Where Have I Read This? |
| ⌘− / ⌘= | Fold / Unfold |
| ⇧⌘+ / ⇧⌘− | Bigger / Smaller Text |
| ⌥⌘+ / ⌥⌘− | Looser / Tighter Lines |
| ⇧⌘F | Flow |
| ⌘[ / ⌘] | Back / Forward |
| ⌘A | Select every card (Maps) |
| ← / → | Previous / next paper (Scroll) |
| ↑ / ↓ | Previous / next heading (Scroll) |
| Esc | Full screen; or back to every place in the sidebar |

---

## 16. What goes online, and when

Reader works offline. It goes online only for what you ask of it, and
never asks you to sign in to anything when it starts.

| When | What is asked | Of whom |
|---|---|---|
| A citation card lacks an abstract | The work's title or DOI | Crossref, Semantic Scholar, OpenAlex (with your key) |
| The References page opens | Each cited work's DOI, once a month | Crossref, the DOI system, DataCite, Unpaywall, OpenCitations, OpenAlex, scite |
| You choose Check Library Now | Every cited work's DOI or title, once a month | The same services; the answers go to the community folder for your other devices |
| The References page opens, once a week | The Retraction Watch and FORRT replication databases are downloaded | Crossref (GitLab), FORRT (GitHub) |
| The Maps read who cites whom | Each cited work's reference list | Semantic Scholar, OpenAlex, Crossref, OpenCitations |
| You make an ACM PDF | The current `acmart` version, at most daily | CTAN |
| You fetch a paper | The DOI or address you typed | Crossref, OpenAlex, Europe PMC, arXiv, the publisher |
| You use AI with a server you chose | The text of the passage or question | That server only |

Each of the References checks can be turned off in Settings ▸ Reading ▸
References, and all lookups of cited works with **Look up cited works
online**. Answers are kept on your Mac, so nothing is asked twice.

---

## 17. Troubleshooting and contact

- **A book opens blank or looks wrong:** try **Publisher's Styles** in the
  type popover, or another reading word.
- **No PDF from Import to Format:** check that MacTeX is installed and that
  the compile helper was saved (section 11.4). The folder's README gives the
  command that makes the PDF by hand.
- **Lines on the Time Map are missing:** the first time, Reader is still
  reading the cited works' reference lists — the status line shows progress.
  An OpenAlex key (Settings ▸ Reading ▸ Cited Works) finds more.
- **A mark is wrong:** remove it from the work's citation card (section 6.3).

**Contact**, at the foot of the sidebar, emails your feedback to the
developers. **Help ▸ Future Text Lab Website** opens our site.

*Reader is made by the Future Text Lab.*
