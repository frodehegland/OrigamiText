// Ported from reader_macos/Reader macOS and visionOS/AskAI.swift on 10 Dec
// 2026 (Frode: "merge Origami Text into Reader"). Reader asked Apple's
// on-device model through its DocumentAI; here every request goes to this
// app's AI layer (OrigamiLLM on the Mac — the model chosen in Settings ▸ AI,
// local Ollama for Frode), handed in by the window as `PDFReaderHost.ask`,
// so this file needs no AI code of its own and compiles wherever the
// reading does. The prompts are Reader's DocumentAI prompts, asked as text.
// Reader's Find in Library sheet stayed behind: Find in Library is this
// app's own Where Have I Read This?.
import SwiftUI

/// The Ask AI commands, and the one panel that answers all of them.
enum PDFAskAIRequest: Hashable, Identifiable {
    /// A question the reader typed, or picked from their saved ones.
    case question(String)
    /// The full reading: summary, keywords, concepts, names, issues.
    case analysis
    case timeline
    case people

    var id: String {
        switch self {
        case .question(let text): "question:" + text
        case .analysis: "analysis"
        case .timeline: "timeline"
        case .people: "people"
        }
    }

    var title: String {
        switch self {
        case .question: "Ask AI"
        case .analysis: "Analysis"
        case .timeline: "Timeline"
        case .people: "People"
        }
    }

    /// What the model is told, and asked, about `text`.
    func prompt(about text: String) -> (instructions: String, prompt: String) {
        let instructions = "You are a careful research assistant. Use only the passage you are given. If the passage does not say, say so plainly rather than guessing."
        switch self {
        case .question(let asked):
            return (instructions, """
                Answer the question using only the passage below. If the passage does \
                not answer it, say so plainly rather than guessing.

                Question: \(asked.trimmingCharacters(in: .whitespacesAndNewlines))

                Passage:
                \(text)
                """)
        case .analysis:
            return (instructions, """
                Read the passage and give, under these headings: a short Summary; \
                Keywords (comma separated); Concepts (comma separated); Names (the \
                people, places and organisations it names); and Issues (anything \
                weak, unclear or contestable in it).

                Passage:
                \(text)
                """)
        case .timeline:
            return (instructions, """
                Read the passage and list the events it describes in the order they \
                happened, one per line as "when — what". Use only dates and events \
                the passage itself states. If it describes no events, say so.

                Passage:
                \(text)
                """)
        case .people:
            return (instructions, """
                Read the passage and list the people it names, as written and without \
                titles, one per line as "name — what the passage says about them". \
                Include no one the passage does not name. If it names no one, say so.

                Passage:
                \(text)
                """)
        }
    }
}

/// What the panel is showing: one request, its answer, and any trouble.
@MainActor
@Observable
final class PDFAskAIAnswer {
    var request: PDFAskAIRequest
    var isThinking = false
    var text: String = ""
    var trouble: String?

    init(request: PDFAskAIRequest) { self.request = request }
}

/// The Ask AI sheet: what was asked, what the document answered, and a way
/// to ask something else without closing it.
struct PDFAskAIView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pdfReaderHost) private var host
    private var settings: PDFReaderSettings { .shared }

    /// What the answer is about: the document's words, or a passage of them
    /// when the reader had text selected.
    let documentTitle: String
    let subject: String
    /// Whether `subject` is a selection rather than the whole document —
    /// which is worth saying, so an answer is never mistaken for the whole.
    var isSelection = false
    let initialRequest: PDFAskAIRequest

    @State private var answer: PDFAskAIAnswer
    @State private var draft = ""
    @State private var editingQuestions = false

    init(documentTitle: String, subject: String, isSelection: Bool = false,
         request: PDFAskAIRequest) {
        self.documentTitle = documentTitle
        self.subject = subject
        self.isSelection = isSelection
        self.initialRequest = request
        _answer = State(initialValue: PDFAskAIAnswer(request: request))
        if case .question(let text) = request { _draft = State(initialValue: text) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            asking
            Divider()
            answerBody
            Divider()
            foot
        }
        .padding(20)
        .frame(minWidth: 560, minHeight: 460)
        // An empty question waits for the reader to type one; the subject
        // may still be arriving (the whole document is read off the main
        // actor), so the request is run again when it lands.
        .task(id: subject) {
            if case .question(let text) = initialRequest, text.isEmpty { return }
            await run(answer.request)
        }
        .sheet(isPresented: $editingQuestions) { PDFSavedQuestionsView() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(answer.request.title).font(.headline)
            Text(isSelection ? "About the selected passage of \u{201C}\(documentTitle)\u{201D}"
                             : "About \u{201C}\(documentTitle)\u{201D}")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    /// The question box and the three readings, so one panel serves every
    /// Ask AI command and the reader can move between them.
    private var asking: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Ask something about this document…", text: $draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...3)
                    .onSubmit { Task { await run(.question(draft)) } }
                Button("Ask") { Task { await run(.question(draft)) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || answer.isThinking)
            }
            if !settings.savedQuestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(settings.savedQuestions, id: \.self) { question in
                            Button {
                                draft = question
                                Task { await run(.question(question)) }
                            } label: {
                                Text(question)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.quaternary, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(question)
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Button("Analysis") { Task { await run(.analysis) } }
                Button("Timeline") { Task { await run(.timeline) } }
                Button("People") { Task { await run(.people) } }
                Spacer()
                Button("Edit Questions…") { editingQuestions = true }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(answer.isThinking)
        }
    }

    @ViewBuilder private var answerBody: some View {
        ScrollView {
            if let trouble = answer.trouble {
                ContentUnavailableView("No Answer", systemImage: "sparkles",
                                       description: Text(trouble))
            } else if answer.text.isEmpty, answer.isThinking {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading the document…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if answer.text.isEmpty {
                Text("Ask a question, or choose a reading above.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(answer.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var foot: some View {
        HStack {
            Text(host.aiName.map { "Answered by \($0)" } ?? "Answered by the model chosen in Settings ▸ AI")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Spacer()
            Button("Copy") { pdfCopyToClipboard(answer.text) }
                .disabled(answer.text.isEmpty)
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
    }

    /// Runs one request against the subject text, the words streaming in
    /// as the model writes them.
    private func run(_ request: PDFAskAIRequest) async {
        answer.request = request
        answer.trouble = nil
        answer.text = ""
        if case .question(let asked) = request,
           asked.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        guard !subject.isEmpty else {
            answer.trouble = isSelection ? "Nothing is selected." : "This PDF has no text to read — it may be a scan."
            return
        }
        guard let ask = host.ask else {
            answer.trouble = "No AI model is set up here. Choose one in Settings ▸ AI."
            return
        }
        answer.isThinking = true
        defer { answer.isThinking = false }
        let asked = request.prompt(about: subject)
        let current = answer
        do {
            let text = try await ask(asked.instructions, asked.prompt) { partial in
                if current.request == request { current.text = partial }
            }
            if answer.request == request { answer.text = text }
        } catch {
            answer.trouble = error.localizedDescription
        }
    }
}

/// The reader's own questions, kept between documents — what "Edit
/// Questions…" opens.
struct PDFSavedQuestionsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    var body: some View {
        @Bindable var settings = PDFReaderSettings.shared
        VStack(alignment: .leading, spacing: 12) {
            Text("Your Questions").font(.headline)
            Text("Offered whenever you ask a document something. Yours to change.")
                .font(.caption)
                .foregroundStyle(.secondary)

            List {
                ForEach(Array(settings.savedQuestions.enumerated()), id: \.offset) { index, question in
                    HStack {
                        Text(question).lineLimit(2)
                        Spacer()
                        Button(role: .destructive) {
                            settings.savedQuestions.remove(at: index)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .onMove { source, destination in
                    settings.savedQuestions.move(fromOffsets: source, toOffset: destination)
                }
            }
            #if os(macOS)
            .listStyle(.inset)
            #endif
            .frame(minHeight: 180)

            HStack(spacing: 8) {
                TextField("Another question…", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack {
                Button("Restore the Originals") {
                    settings.savedQuestions = PDFReaderSettings.defaultQuestions
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 460, minHeight: 380)
    }

    private func add() {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        PDFReaderSettings.shared.savedQuestions.append(question)
        draft = ""
    }
}
