// Ported from reader_macos/Reader macOS and visionOS/DocumentAnnotations.swift
// on 10 Dec 2026 (Frode: "merge Origami Text into Reader"). Reader wrote
// these notes with the OrigamiFormat package's WebAnnotation; this app's own
// WebAnnotation and AnnotationStore hold them as they are, so no package
// came across. The sidecar is `<sha256>.annotations.jsonld` in Application
// Support/PDF Marks, beside the PDF's highlights, and each note names its
// PDF the shared way (DocumentIdentity): its DOI when it prints one, else
// the hash of its bytes. Reader's Location stamp (CoreLocation and MapKit)
// stayed behind; the Date stamp came.
import SwiftUI

/// Notes about a whole PDF, or about a passage in it — what "Annotate
/// Document…" writes.
///
/// A note is a W3C Web Annotation: `describing`, with no selectors, for the
/// whole document; `commenting`, with a quote selector, for a passage. The
/// page the reader stood on travels as RFC 8118's PDF fragment (`page=7`),
/// which this app's WebAnnotation keeps verbatim. Nothing is written into
/// the PDF.
nonisolated enum PDFDocumentNotes {

    static let pageConformsTo = "http://tools.ietf.org/rfc/rfc8118"

    /// Every note a PDF carries, oldest first.
    static func load(contentHash: String) -> [WebAnnotation] {
        AnnotationStore.load(for: contentHash, in: PDFHighlightStore.folder)
            .filter { $0.motivation == WebAnnotation.Motivation.describing || $0.quotedText != nil }
    }

    /// Writes a new note and answers with it, or nil when the sidecar could
    /// not be written.
    @discardableResult
    static func add(_ text: String, quoting passage: String? = nil, page: Int?,
                    contentHash: String, source: String, author: String?) -> WebAnnotation? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let quoted = passage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty || !quoted.isEmpty else { return nil }
        var target = WebAnnotation.Target(source: source,
                                          selectors: quoted.isEmpty ? []
                                              : [.quote(exact: quoted, prefix: nil, suffix: nil)])
        if let page, page > 0 {
            target.preservedSelectors = [.object([
                "type": .string("FragmentSelector"),
                "conformsTo": .string(pageConformsTo),
                "value": .string("page=\(page)"),
            ])]
        }
        let purpose = quoted.isEmpty ? WebAnnotation.Motivation.describing : WebAnnotation.Motivation.commenting
        let author = author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let annotation = WebAnnotation(
            motivation: purpose,
            creator: author.isEmpty ? nil : WebAnnotation.Person(name: author),
            body: trimmed.isEmpty ? nil : WebAnnotation.TextualBody(value: trimmed, purpose: purpose),
            target: target)
        var all = AnnotationStore.load(for: contentHash, in: PDFHighlightStore.folder)
        all.append(annotation)
        guard AnnotationStore.save(all, for: contentHash, in: PDFHighlightStore.folder) else { return nil }
        return annotation
    }

    @discardableResult
    static func remove(_ annotation: WebAnnotation, contentHash: String) -> Bool {
        var all = AnnotationStore.load(for: contentHash, in: PDFHighlightStore.folder)
        all.removeAll { $0.id == annotation.id }
        return AnnotationStore.save(all, for: contentHash, in: PDFHighlightStore.folder)
    }

    /// The page a note was written on, 1-based, when it says.
    static func page(of annotation: WebAnnotation) -> Int? {
        for raw in annotation.target.preservedSelectors {
            guard case .object(let fields) = raw,
                  case .string(let value) = fields["value"],
                  value.hasPrefix("page=") else { continue }
            if let number = Int(value.dropFirst(5)) { return number }
        }
        return nil
    }

    static func text(of annotation: WebAnnotation) -> String {
        annotation.body?.value ?? ""
    }
}

// MARK: - Writing one

/// The Annotate Document dialog: a place to write, and a button that stamps
/// today's date into what is being written.
struct PDFDocumentNoteComposer: View {
    let documentTitle: String
    /// The page the reader was looking at, 1-based, when there is one.
    var page: Int?
    /// The passage the note is about, when it is about one rather than
    /// about the whole document.
    var quoting: String?
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    private var title: String {
        (quoting?.isEmpty == false) ? "Annotate Passage" : "Annotate Document"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    Text(documentTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if let quoting, !quoting.isEmpty {
                    Text("\u{201C}\(quoting)\u{201D}")
                        .font(.callout.italic())
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .padding(.leading, 8)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(.quaternary).frame(width: 2)
                        }
                }
            }

            TextEditor(text: $draft)
                .font(.body)
                .frame(minWidth: 460, minHeight: 200)
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text("What do you want to say about this document?")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }

            HStack(spacing: 8) {
                Button {
                    insert(Date().formatted(.dateTime.day().month(.wide).year()))
                } label: {
                    Label("Date", systemImage: "calendar")
                }
                .help("Write today's date into the note")
                Spacer()
                if let page {
                    Text("page \(page)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Text("Kept as a W3C Web Annotation beside the PDF's marks")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 500)
    }

    /// Writes a stamp on its own line at the end.
    private func insert(_ fragment: String) {
        if draft.isEmpty {
            draft = fragment
        } else if draft.hasSuffix("\n") {
            draft += fragment
        } else {
            draft += "\n" + fragment
        }
    }
}

// MARK: - Reading them

/// A PDF's notes, as the Info panel shows them. Loads its own sidecar.
struct PDFDocumentNotesView: View {
    let contentHash: String
    var onDelete: ((WebAnnotation) -> Void)?
    /// Bumped by the owner after a note is written, to reload the list.
    var reloadToken: Int = 0

    @State private var annotations: [WebAnnotation] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(annotations) { annotation in
                PDFDocumentNoteRow(annotation: annotation,
                                   onDelete: onDelete.map { delete in { delete(annotation) } })
            }
        }
        .task(id: reloadToken) { reload() }
        .task(id: contentHash) { reload() }
    }

    private func reload() {
        annotations = PDFDocumentNotes.load(contentHash: contentHash)
    }
}

/// One note: what was written, then when, on which page, and by whom.
struct PDFDocumentNoteRow: View {
    let annotation: WebAnnotation
    var onDelete: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            // A passage note stands on the document's own words: show them,
            // marked as a quotation, above what the reader said about them.
            if let quoted = annotation.quotedText, !quoted.isEmpty {
                Text("\u{201C}\(quoted)\u{201D}")
                    .font(.callout.italic())
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .padding(.leading, 6)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(.quaternary).frame(width: 2)
                    }
            }
            Text(PDFDocumentNotes.text(of: annotation))
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Text(annotation.created, format: .dateTime.year().month().day())
                if let page = PDFDocumentNotes.page(of: annotation) {
                    Text("·")
                    Text("page \(page)")
                }
                if let name = annotation.creator?.name, !name.isEmpty {
                    Text("·")
                    Text(name)
                }
                Spacer()
                if let onDelete {
                    Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                        .buttonStyle(.plain)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }
}
