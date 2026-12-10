// Ported from reader_macos/Reader macOS and visionOS/ReaderChrome.swift on
// 10 Dec 2026 (Frode: "merge Origami Text into Reader"). The Info panel
// reads the PDF itself (`PDFWork`) where Reader read a library card, and
// its whole-document notes come from `PDFDocumentNotes`.
import SwiftUI
import PDFKit

// The reader's chrome: nothing, until it is asked for.
//
// The page fills the window, as it always has. A panel — Contents, Search,
// Highlights, Info — slides in over the left edge on a keystroke or when the
// pointer rests against that edge, and slides away again. Reading stays the
// whole of the window and the whole of the attention; the apparatus is one
// gesture away rather than permanently taking a third of the screen.

// MARK: - Which panel

enum PDFReaderPanel: String, CaseIterable, Identifiable, Hashable {
    case contents, search, highlights, info

    var id: String { rawValue }

    var title: String {
        switch self {
        case .contents:   "Contents"
        case .search:     "Search"
        case .highlights: "Highlights"
        case .info:       "Info"
        }
    }

    var symbol: String {
        switch self {
        case .contents:   "list.bullet.indent"
        case .search:     "magnifyingglass"
        case .highlights: "highlighter"
        case .info:       "info.circle"
        }
    }

    /// The keyboard shortcut that shows (or hides) this panel.
    var shortcut: KeyEquivalent {
        switch self {
        case .contents:   "1"
        case .search:     "f"
        case .highlights: "2"
        case .info:       "i"
        }
    }
}

// MARK: - The shell

/// Wraps the reading surface and lays the panels over it.
struct PDFReaderChrome<Content: View>: View {
    /// Which panel is showing, if any. Owned by the reader so a menu command
    /// and the edge gesture drive the same state.
    @Binding var panel: PDFReaderPanel?
    let contents: PDFDocumentTOC
    @Binding var markup: PDFMarkup
    let work: PDFWork
    let visualMeta: PDFVisualMeta.Harvest?
    let proxy: PDFReaderProxy
    /// Hidden entirely while the two-page full-screen layout is on, so
    /// nothing intrudes on the immersive read.
    let immersive: Bool
    var onMarkupChange: () -> Void
    var onExportAnnotated: () -> Void
    /// Which kind of mark the Highlights panel is showing, set by the View
    /// menu's filters.
    @Binding var highlightFilter: PDFHighlightType?
    /// Bumped by the reader when a whole-document note is written, so the
    /// Info panel's list reloads its sidecar.
    var annotationsStamp: Int = 0
    /// Opens the Annotate Document dialog — the same one the page's
    /// ctrl-click menu opens.
    var onWriteAnnotation: () -> Void = {}
    @ViewBuilder var page: () -> Content

    /// True while the pointer is resting against the left edge, which reveals
    /// the panel rail without a keystroke.
    @State private var edgeHovered = false

    private var railVisible: Bool { !immersive && (edgeHovered || panel != nil) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            page()

            if !immersive {
                // A narrow strip along the left edge that reveals the rail.
                Color.clear
                    .frame(width: 24)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onHover { edgeHovered = $0 }
                    .accessibilityHidden(true)
            }

            if railVisible {
                HStack(alignment: .top, spacing: 0) {
                    rail
                    if let panel {
                        panelBody(panel)
                            .frame(width: 320)
                            .frame(maxHeight: .infinity)
                            .background(.regularMaterial)
                            .overlay(alignment: .trailing) {
                                Divider()
                            }
                            // A fade, never a slide: a move transition over a
                            // material is the macOS 27 layout crash's shape.
                            .transition(.opacity)
                    }
                }
                .onHover { edgeHovered = $0 }
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.22), value: panel)
        .animation(.snappy(duration: 0.22), value: railVisible)
    }

    /// The column of panel buttons — the only permanent furniture, and only
    /// while the pointer is near it.
    private var rail: some View {
        VStack(spacing: 4) {
            ForEach(PDFReaderPanel.allCases) { candidate in
                Button {
                    panel = (panel == candidate) ? nil : candidate
                } label: {
                    Image(systemName: candidate.symbol)
                        .font(.system(size: 14))
                        .frame(width: 34, height: 30)
                        .background(panel == candidate ? AnyShapeStyle(.selection)
                                                       : AnyShapeStyle(.clear),
                                    in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .help(candidate.title)
                .accessibilityLabel(candidate.title)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(.regularMaterial)
        .overlay(alignment: .trailing) { Divider() }
    }

    @ViewBuilder private func panelBody(_ panel: PDFReaderPanel) -> some View {
        switch panel {
        case .contents:
            PDFContentsPanel(contents: contents, currentPage: proxy.currentPageIndex) {
                proxy.go(toPage: $0)
            }
        case .search:
            PDFSearchPanel(proxy: proxy)
        case .highlights:
            PDFHighlightsPanel(markup: $markup, proxy: proxy, onChange: onMarkupChange,
                            onExportAnnotated: onExportAnnotated,
                            kindFilter: $highlightFilter)
        case .info:
            PDFInfoPanel(work: work, visualMeta: visualMeta, markup: $markup,
                      onChange: onMarkupChange,
                      annotationsStamp: annotationsStamp,
                      onWriteAnnotation: onWriteAnnotation)
        }
    }
}

// MARK: - Contents

/// The table of contents, from the PDF's outline or from Visual-Meta's
/// headings — whichever the document offered. The heading covering the page
/// being read is marked, so the panel answers "where am I?" as well as
/// "where can I go?".
struct PDFContentsPanel: View {
    let contents: PDFDocumentTOC
    let currentPage: Int
    var onSelect: (Int) -> Void

    var body: some View {
        PDFPanelScaffold(title: contents.source.label) {
            if contents.isEmpty {
                PDFPanelEmptyState(
                    symbol: "list.bullet.indent",
                    message: "This document carries no table of contents.",
                    detail: "Reader reads a PDF's own outline, or the headings in a Visual-Meta appendix.")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(flattened) { entry in
                            row(entry)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    /// The tree as a flat run, indented by level — a plain list scrolls and
    /// scans better here than a disclosure tree for something being used as
    /// a jump table.
    private var flattened: [PDFTOCEntry] { contents.entries.flatMap(\.flattened) }

    /// The last entry at or before the current page: the section being read.
    private var activeID: PDFTOCEntry.ID? {
        flattened.last { ($0.pageIndex ?? Int.max) <= currentPage }?.id
    }

    @ViewBuilder private func row(_ entry: PDFTOCEntry) -> some View {
        Button {
            if let page = entry.pageIndex { onSelect(page) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.title)
                    .font(entry.level == 1 ? .callout.weight(.medium) : .callout)
                    .foregroundStyle(entry.id == activeID ? AnyShapeStyle(.tint)
                                                          : AnyShapeStyle(.primary))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if let page = entry.pageIndex {
                    Text("\(page + 1)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, CGFloat(entry.level - 1) * 14)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(entry.pageIndex == nil)
        .help(entry.note ?? "")
    }
}

// MARK: - Search

struct PDFSearchPanel: View {
    let proxy: PDFReaderProxy

    @State private var term = ""
    @State private var hits: [PDFSearchHit] = []
    @State private var searching = false
    @FocusState private var focused: Bool

    var body: some View {
        PDFPanelScaffold(title: "Search") {
            VStack(spacing: 0) {
                TextField("Find in document", text: $term)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(run)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)

                if searching {
                    ProgressView().controlSize(.small).padding(.top, 12)
                } else if !term.isEmpty, hits.isEmpty {
                    PDFPanelEmptyState(symbol: "magnifyingglass",
                                    message: "No matches for “\(term)”.", detail: nil)
                } else if !hits.isEmpty {
                    Text(hits.count == 1 ? "1 match" : "\(hits.count) matches")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(hits) { hit in
                                Button { proxy.go(to: hit) } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(hit.snippet)
                                            .font(.caption)
                                            .lineLimit(3)
                                            .multilineTextAlignment(.leading)
                                        Text("Page \(hit.pageIndex + 1)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Divider().padding(.leading, 12)
                            }
                        }
                        .padding(.top, 4)
                    }
                } else {
                    Spacer()
                }
            }
        }
        .onAppear { focused = true }
        // Searching as the user types, but only once they have stopped, so a
        // long document is not re-scanned on every keystroke.
        .task(id: term) {
            guard term.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else {
                hits = []
                return
            }
            searching = true
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            hits = proxy.matches(for: term)
            searching = false
        }
    }

    private func run() {
        hits = proxy.matches(for: term)
        if let first = hits.first { proxy.go(to: first) }
    }
}

// MARK: - Highlights

/// Every mark in the work: the ones made here and the ones that came out of
/// the file, each jumping to its passage and taking a note.
struct PDFHighlightsPanel: View {
    @Binding var markup: PDFMarkup
    let proxy: PDFReaderProxy
    var onChange: () -> Void
    var onExportAnnotated: () -> Void
    /// Which kind of mark to show, or nil for all of them — what the View
    /// menu's filters set (Important, Quotable, Great, …).
    @Binding var kindFilter: PDFHighlightType?

    var body: some View {
        PDFPanelScaffold(title: kindFilter.map { $0.title } ?? "Highlights") {
            if kindFilter != nil {
                // A filtered panel must say so, or an empty one reads as
                // "no highlights" rather than "none of this kind".
                HStack(spacing: 6) {
                    Text("Showing \(kindFilter?.title ?? "") only")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Show All") { kindFilter = nil }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(.tint)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            }
            if sorted.isEmpty {
                PDFPanelEmptyState(
                    symbol: "highlighter",
                    message: kindFilter == nil ? "No highlights yet."
                                               : "No \(kindFilter?.title.lowercased() ?? "") marks yet.",
                    detail: "Select text and choose a category from the context menu.")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(sorted) { highlight in
                            row(highlight)
                            Divider().padding(.leading, 12)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            if !markup.pageNotes.isEmpty {
                pageNotesSection
            }
        }
        .popover(item: Binding(
            get: { markup.highlights.first { $0.id == proxy.pendingColorEdit } },
            set: { proxy.pendingColorEdit = $0?.id }
        )) { highlight in
            colorPickerSheet(for: highlight)
        }
        .safeAreaInset(edge: .bottom) {
            if !markup.isEmpty {
                Button {
                    onExportAnnotated()
                } label: {
                    Label("Save Annotated Copy…", systemImage: "square.and.arrow.down")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .padding(10)
            }
        }
    }

    /// In reading order, which is how a reader expects to review their marks
    /// — and only the kind the View menu asked for, when it asked.
    private var sorted: [PDFHighlight] {
        markup.highlights.filter { kindFilter == nil || $0.typeID == kindFilter?.rawValue }.sorted {
            if $0.pageIndex != $1.pageIndex { return $0.pageIndex < $1.pageIndex }
            // Down the page: PDF y grows upward, so the larger y comes first.
            let a = $0.regions.map(\.rect.maxY).max() ?? 0
            let b = $1.regions.map(\.rect.maxY).max() ?? 0
            return a > b
        }
    }

    @ViewBuilder private func row(_ highlight: PDFHighlight) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Button { proxy.reveal(highlight) } label: {
                HStack(alignment: .top, spacing: 7) {
                    Circle()
                        .fill(highlight.swatch)
                        .frame(width: 9, height: 9)
                        .padding(.top, 4)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cleaned(highlight.text))
                            .font(.callout)
                            .lineLimit(4)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            Text(highlight.kindTitle)
                            Text("·")
                            Text("Page \(highlight.pageIndex + 1)")
                            if highlight.fromDocument {
                                Text("·")
                                Label("In file", systemImage: "doc")
                                    .labelStyle(.titleOnly)
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            TextField("Add a note…", text: noteBinding(for: highlight), axis: .vertical)
                .font(.caption)
                .textFieldStyle(.plain)
                .onSubmit(onChange)
                .padding(.leading, 16)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .contextMenu {
            Button("Reveal in Document") { proxy.reveal(highlight) }
            Button("Copy Text") { pdfCopyToClipboard(cleaned(highlight.text)) }
            Divider()
            Menu("Change Category") {
                ForEach(PDFHighlightType.allCases) { type in
                    Button(type.title) { recategorize(highlight, to: type) }
                }
            }
            Button("Custom Color…") { proxy.pendingColorEdit = highlight.id }
            Divider()
            Button("Delete", role: .destructive) { delete(highlight) }
        }
    }

    /// Joins the hyphenation and line breaks PDF text extraction leaves in,
    /// so a marked passage reads as a sentence in the list.
    private func cleaned(_ text: String) -> String {
        text.replacingOccurrences(of: "-\n", with: "")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func noteBinding(for highlight: PDFHighlight) -> Binding<String> {
        Binding(
            get: {
                markup.highlights.first { $0.id == highlight.id }?.note ?? ""
            },
            set: { value in
                guard let index = markup.highlights.firstIndex(where: { $0.id == highlight.id })
                else { return }
                markup.highlights[index].note = value.isEmpty ? nil : value
            })
    }

    private func delete(_ highlight: PDFHighlight) {
        proxy.erase(highlight)
        markup.highlights.removeAll { $0.id == highlight.id }
        onChange()
    }

    /// Moves a mark to a new category, clearing any custom colour so the
    /// category's own colour actually shows — a colour override that
    /// outlived the category it was chosen for would otherwise keep
    /// winning.
    private func recategorize(_ highlight: PDFHighlight, to type: PDFHighlightType) {
        guard let index = markup.highlights.firstIndex(where: { $0.id == highlight.id }) else { return }
        markup.highlights[index].typeID = type.rawValue
        markup.highlights[index].customColor = nil
        proxy.redraw(markup.highlights[index])
        onChange()
    }

    private func recolor(_ highlight: PDFHighlight, to color: Color) {
        guard let index = markup.highlights.firstIndex(where: { $0.id == highlight.id }),
              let mark = PDFMarkColor(platformColor: PDFPlatformColor(color))
        else { return }
        markup.highlights[index].customColor = mark
        proxy.redraw(markup.highlights[index])
        onChange()
    }

    /// A small popover with a live-updating colour well — every drag calls
    /// `recolor` and repaints the mark at once, rather than waiting for a
    /// "Done" button to commit anything.
    @ViewBuilder private func colorPickerSheet(for highlight: PDFHighlight) -> some View {
        VStack(spacing: 16) {
            ColorPicker("Highlight Color", selection: Binding(
                get: { markup.highlights.first { $0.id == highlight.id }?.swatch ?? highlight.swatch },
                set: { recolor(highlight, to: $0) }))
                .labelsHidden()
            Button("Done") { proxy.pendingColorEdit = nil }
                .keyboardShortcut(.defaultAction)
        }
        .padding(20)
        .frame(width: 220)
    }

    // MARK: - Page notes

    /// A note pinned to a point on a page — Settings ▸ Locations has
    /// nothing to do with this; it's reached from "Add Sticky Note" in the
    /// reader's own context menu.
    @ViewBuilder private var pageNotesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Page Notes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 4)
            ForEach(markup.pageNotes.sorted(by: { $0.page < $1.page })) { note in
                pageNoteRow(note)
                Divider().padding(.leading, 12)
            }
        }
    }

    @ViewBuilder private func pageNoteRow(_ note: PDFPageNote) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Button { proxy.revealPageNote(note) } label: {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "note.text")
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    Text("Page \(note.page + 1)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            TextField("Note…", text: pageNoteTextBinding(for: note), axis: .vertical)
                .font(.callout)
                .textFieldStyle(.plain)
                .onSubmit { commitStickyEdit(note) }
                .padding(.leading, 23)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .contextMenu {
            Button("Reveal in Document") { proxy.revealPageNote(note) }
            Button("Copy Text") { pdfCopyToClipboard(note.text) }
            Divider()
            Button("Delete", role: .destructive) { deletePageNote(note) }
        }
    }

    private func pageNoteTextBinding(for note: PDFPageNote) -> Binding<String> {
        Binding(
            get: {
                markup.pageNotes.first { $0.id == note.id }?.text ?? ""
            },
            set: { value in
                guard let index = markup.pageNotes.firstIndex(where: { $0.id == note.id })
                else { return }
                markup.pageNotes[index].text = value
            })
    }

    /// The painted icon's own `/Text` contents *is* the note's text — unlike
    /// a highlight's note, which never reaches the annotation — so editing
    /// it has to repaint, not just persist.
    private func commitStickyEdit(_ note: PDFPageNote) {
        if let updated = markup.pageNotes.first(where: { $0.id == note.id }) {
            proxy.redrawSticky(updated)
        }
        onChange()
    }

    private func deletePageNote(_ note: PDFPageNote) {
        proxy.eraseSticky(note)
        markup.pageNotes.removeAll { $0.id == note.id }
        onChange()
    }
}

// MARK: - Info

/// What is known about the work, and the notes that are about the whole of it
/// rather than a place in it — including any `@annotation:` notes read out of
/// a legacy file.
struct PDFInfoPanel: View {
    let work: PDFWork
    let visualMeta: PDFVisualMeta.Harvest?
    @Binding var markup: PDFMarkup
    var onChange: () -> Void
    var annotationsStamp: Int = 0
    var onWriteAnnotation: () -> Void = {}

    /// Bumped when this panel deletes a note, so the list reloads.
    @State private var localStamp = 0

    private var record: PDFWork { work }

    var body: some View {
        PDFPanelScaffold(title: "Info") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    citation
                    annotations
                    notes
                    if let abstract = record.abstract, !abstract.isEmpty {
                        section("Abstract") {
                            Text(abstract).font(.caption)
                        }
                    }
                    if let visualMeta { visualMetaSection(visualMeta) }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var citation: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(record.title).font(.callout.weight(.semibold))
            if let author = record.author, !author.isEmpty {
                Text(author).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                if let date = record.date, !date.isEmpty { Text(date) }
                if let venue = record.venue, !venue.isEmpty { Text(venue).italic() }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    /// The whole-document annotations — the W3C notes in the sidecar, the
    /// ones the card in the list shows too.
    @ViewBuilder private var annotations: some View {
        section("Annotations") {
            VStack(alignment: .leading, spacing: 10) {
                PDFDocumentNotesView(contentHash: work.contentHash,
                                     onDelete: { annotation in
                                         PDFDocumentNotes.remove(annotation, contentHash: work.contentHash)
                                         localStamp += 1
                                     },
                                     reloadToken: annotationsStamp + localStamp)
                Button("Annotate Document…", action: onWriteAnnotation)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    /// Notes read out of the PDF's own annotation layer — a legacy Reader 6.7
    /// or Preview note. Kept apart from the W3C annotations above because
    /// they belong to the file, not to the sidecar.
    @ViewBuilder private var notes: some View {
        if !markup.notes.isEmpty {
            section("Notes in the File") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(markup.notes) { note in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.text).font(.caption)
                            HStack(spacing: 5) {
                                Text(note.createdAt, format: .dateTime.year().month().day())
                                if note.fromDocument {
                                    Text("·")
                                    Text("in file")
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    markup.notes.removeAll { $0.id == note.id }
                                    onChange()
                                } label: {
                                    Image(systemName: "trash").font(.caption2)
                                }
                                .buttonStyle(.plain)
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    /// Where the metadata came from — visible provenance, since a
    /// Visual-Meta appendix is authoritative about its own document in a way
    /// that a guess from the filename never is.
    @ViewBuilder private func visualMetaSection(_ harvest: PDFVisualMeta.Harvest) -> some View {
        section("Visual-Meta") {
            VStack(alignment: .leading, spacing: 3) {
                if let generator = harvest.generator {
                    labelled("Written by", generator)
                }
                if let version = harvest.visualMetaVersion {
                    labelled("Version", version)
                }
                let headings = harvest.headingRecords.count
                if headings > 0 {
                    labelled("Headings", "\(headings)")
                }
                let references = harvest.referenceRecords.count
                if references > 0 {
                    labelled("References", "\(references)")
                }
                let glossary = harvest.glossaryRecords.count
                if glossary > 0 {
                    labelled("Glossary entries", "\(glossary)")
                }
            }
        }
    }

    @ViewBuilder private func labelled(_ name: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(name).foregroundStyle(.secondary)
            Text(value)
        }
        .font(.caption2)
    }

    @ViewBuilder private func section(_ title: String,
                                      @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}

// MARK: - Shared panel furniture

/// The common frame every panel sits in: a title, then its content.
struct PDFPanelScaffold<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .padding(.horizontal, 12)
                .padding(.top, 12)
            content()
            Spacer(minLength: 0)
        }
    }
}

struct PDFPanelEmptyState: View {
    let symbol: String
    let message: String
    let detail: String?

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 24)
        .frame(maxWidth: .infinity)
    }
}
