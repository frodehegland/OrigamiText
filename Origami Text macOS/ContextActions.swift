import SwiftUI
import AppKit

/// The context-menu architecture: every ctrl-click in the app resolves to
/// a ContextTarget — what the pointer is on — and one builder answers what
/// can be done to it. Views never hand-build their menus; they name the
/// target and render the shared answer (plus any view-local extras, like
/// sheets only that view can present). New actions added here appear on
/// every surface at once: SwiftUI context menus and AppKit text-view
/// menus render from the same list.
enum ContextTarget {
    /// Selected words, with the document they were selected in when known.
    case selection(text: String, doc: LiquidDoc?)
    /// Special text: a name the system knows (speaker, author).
    case person(name: String)
    /// Special text: a document address, possibly paragraph-scoped.
    case address(id: String, fragment: String?)
    /// A paragraph, in its document.
    case paragraph(LiquidDoc.Paragraph, in: LiquidDoc)
    /// A whole document.
    case document(LiquidDoc)
}

/// Whether the click happened while reading or while writing — the same
/// target can deserve different verbs in each.
enum ContextMode {
    case reading
    case editing
}

/// One thing that can be done to a target. When `children` is non-nil the
/// action renders as a submenu; `perform` is unused in that case.
struct ContextAction: Identifiable {
    let id: String
    let title: String
    var systemImage: String?
    var isDestructive = false
    var children: [ContextAction]? = nil
    let perform: @MainActor () -> Void
}

/// Custom context menus are modules, like views: write one type, add one
/// registry line, and its actions appear on every surface — reader,
/// editor, rows, empty space — for the targets and modes it answers.
@MainActor
protocol ContextActionProvider {
    /// Actions to append for this target in this mode; return [] to pass.
    static func actions(for target: ContextTarget, mode: ContextMode,
                        model: AppModel) -> [ContextAction]
}

/// The installed custom providers, in menu order after the built-ins.
@MainActor
enum ContextActionRegistry {
    static let providers: [any ContextActionProvider.Type] = [
        // Add custom menu modules here — one line per module.
    ]
}

@MainActor
enum ContextActionBuilder {

    /// The single answer to "what can be done here": the built-ins for
    /// the target and mode, then every registered custom provider's
    /// contribution. Order is menu order.
    static func actions(for target: ContextTarget, mode: ContextMode,
                        model: AppModel) -> [ContextAction] {
        var all = builtInActions(for: target, mode: mode, model: model)
        for provider in ContextActionRegistry.providers {
            all.append(contentsOf: provider.actions(for: target, mode: mode, model: model))
        }
        return all
    }

    private static func builtInActions(for target: ContextTarget, mode: ContextMode,
                                       model: AppModel) -> [ContextAction] {
        switch target {

        case .selection(let text, let doc):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return [] }
            var actions: [ContextAction] = []
            if let doc {
                actions.append(ContextAction(id: "copy-quote", title: "Copy to Cite",
                                             systemImage: "quote.opening") {
                    let year = doc.date?.yearText ?? doc.created.formatted(.dateTime.year())
                    let filename = model.epubRecord(forAddress: doc.id)?.originalFilename
                    // The paragraph the words begin in — found by them, as
                    // the selection carries no id — so the citation opens
                    // the passage, not the book's top (3 Dec 2026).
                    let fragment = OrigamiCitation.landingParagraphID(
                        fragment: nil, quote: trimmed, in: doc.body ?? [])
                    // The article the words stand in names its own authors.
                    let authors = fragment.flatMap {
                        BoundVolume.articleAuthors(atParagraph: $0, in: doc.body ?? [])
                    }
                    CitationClipboard.write(OrigamiCitation(
                        to: doc.id, fragment: fragment, rel: "cites",
                        quotedText: trimmed,
                        author: authors?.joined(separator: ", ") ?? doc.displayAuthor, year: year,
                        bibtex: OrigamiReading.bibTeXEntry(for: doc, fragment: fragment,
                                                           quote: trimmed,
                                                           sourceFile: filename,
                                                           author: authors?.joined(separator: " and ")),
                        documentTitle: doc.title,
                        documentFilename: filename))
                })
                // Float: the words step off the page as a little slip
                // (and a free card in the visionOS room) — the same
                // annotation, one record.
                actions.append(ContextAction(id: "float-selection", title: "Lift",
                                             systemImage: "balloon") {
                    model.floatSelection(trimmed, in: doc)
                })
            }
            // The selected words as a Defined Concept: define them in your
            // own words (or revise the library's definition), noting this
            // document as a place the concept appears. Reading or writing.
            let known = model.conceptLibrary.concept(forTerm: trimmed)
            actions.append(ContextAction(id: "define-concept",
                                         title: known == nil ? "Define Concept…" : "Concept: \(known!.term)…",
                                         systemImage: "character.book.closed") {
                model.requestConceptDefinition(term: trimmed, in: doc)
            })
            // The selected words as a person: offered when the library
            // knows the name (special text discovered, not marked up).
            if model.people.person(named: trimmed) != nil || model.knowsAuthor(named: trimmed) {
                actions.append(contentsOf: builtInActions(for: .person(name: trimmed),
                                                          mode: mode, model: model))
            }
            // The selected words as an address.
            if let match = LiquidAddress.matches(in: trimmed).first {
                actions.append(contentsOf: builtInActions(
                    for: .address(id: match.id, fragment: match.fragment),
                    mode: mode, model: model))
            }
            // Find submenu: search within the open document or online.
            // In Document only where something can answer it: the EPUB
            // reader, or the editor's find bar. A library document is set
            // paragraph by paragraph and has no find to hand the words to.
            var findChildren: [ContextAction] = []
            if model.openEPUB != nil || mode == .editing {
                findChildren.append(ContextAction(id: "find-in-doc", title: "Find in Document",
                                                  systemImage: "doc.text.magnifyingglass") {
                    model.requestReaderFind(trimmed)
                })
            }
            findChildren += [
                ContextAction(id: "find-online", title: "Find Online",
                              systemImage: "globe") {
                    let encoded = trimmed.addingPercentEncoding(
                        withAllowedCharacters: .urlQueryAllowed) ?? trimmed
                    if let url = URL(string: "https://www.google.com/search?q=\(encoded)") {
                        NSWorkspace.shared.open(url)
                    }
                },
            ]
            actions.append(ContextAction(id: "find", title: "Find",
                                         systemImage: "magnifyingglass",
                                         children: findChildren,
                                         perform: {}))
            return actions

        case .person(let name):
            return [
                ContextAction(id: "person-page", title: "Profile",
                              systemImage: "person.text.rectangle") {
                    model.openAuthorPage(named: name)
                },
            ]

        case .address(let id, let fragment):
            guard let entry = model.index.byID[LiquidAddress.canonical(id)] else { return [] }
            return [
                ContextAction(id: "open-address", title: "Open “\(entry.doc.title)”",
                              systemImage: "arrow.right.doc.on.clipboard") {
                    model.openInLibrary(entry.doc, fragment: fragment)
                },
                ContextAction(id: "cite-address", title: "Copy to Cite",
                              systemImage: "quote.closing") {
                    model.copyCitation(doc: entry.doc)
                },
            ]

        case .paragraph(let paragraph, let doc):
            var actions: [ContextAction] = []
            // Paragraph ids shift while a draft is edited; the address is
            // only offered where it is stable — in reading mode.
            if mode == .reading {
                actions.append(ContextAction(id: "copy-paragraph-address",
                                             title: "Copy Paragraph Address",
                                             systemImage: "number") {
                    copyToPasteboard("[\(doc.id)#\(paragraph.id)]")
                })
            }
            if paragraph.speaker != nil {
                actions.append(ContextAction(id: "lift", title: "Lift to New",
                                             systemImage: "arrow.up.doc") {
                    model.liftStatement(paragraph, from: doc)
                })
            }
            return actions

        case .document(let doc):
            var actions: [ContextAction] = [
                ContextAction(id: "cite-doc", title: "Copy to Cite",
                              systemImage: "quote.closing") {
                    model.copyCitation(doc: doc)
                },
                ContextAction(id: "export-doc", title: "Export a Copy…",
                              systemImage: "square.and.arrow.up") {
                    model.exportDocument(doc)
                },
                ContextAction(id: "export-epub", title: "Export as EPUB…",
                              systemImage: "book.closed") {
                    model.exportEPUB(doc)
                },
                ContextAction(id: "export-gemtext", title: "Export as Gemtext…",
                              systemImage: "text.alignleft") {
                    model.exportGemtext(doc)
                },
            ]
            // A page read from a capsule can be read again: the same
            // document, a new digest when the capsule's words have moved.
            if model.gemtextSourceURL(for: doc) != nil {
                actions.append(ContextAction(id: "reload-gemtext",
                                             title: "Fetch Again from Gemini",
                                             systemImage: "arrow.clockwise") {
                    Task { await model.reloadGemtext(doc) }
                })
            }
            actions += [
                ContextAction(id: "show-in-finder", title: "Show in Finder",
                              systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([doc.fileURL])
                },
                ContextAction(id: "copy-letter-file", title: "Copy Letter",
                              systemImage: "doc.on.doc") {
                    DocumentFileActions.copyFile(of: doc)
                },
            ]
            // Declaring a transcript: statements gain their structural
            // speakers and the document its type, so lifting, speaker
            // attribution, and Summary & Notes all know it. Always
            // offered — a vanished option reads as a bug, and processing
            // an already-attributed transcript is harmless: it simply
            // attributes anything new.
            actions.append(ContextAction(id: "process-transcript",
                                         title: "Process Transcript",
                                         systemImage: "text.bubble") {
                model.processTranscript(doc)
            })
            // The reply family — the discourse verbs — on other people's
            // documents: respond, extend, support, question, disagree,
            // summarize. One list here, every surface at once.
            if !model.authorIdentity.matches(author: doc.author) {
                for relation in DocumentRelation.discourseActions {
                    actions.append(ContextAction(
                        id: "discourse-\(relation.rawValue)",
                        title: relation.actionTitle ?? relation.rawValue,
                        systemImage: "arrowshape.turn.up.left") {
                        model.startDiscourse(relation, about: doc)
                    })
                }
            }
            return actions

        }
    }

    /// The citation text convention (§4): “Quote” (Author, Year) [address].
    static func quote(_ text: String, from doc: LiquidDoc) -> String {
        let year = doc.date?.yearText ?? doc.created.formatted(.dateTime.year())
        return "“\(text)” (\(doc.displayAuthor), \(year)) [\(doc.id)]"
    }

    static func copyToPasteboard(_ string: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
    }

    // MARK: AppKit rendering (text-view menus)

    /// Menu items for an NSMenu, inserted by NSTextView delegates. The
    /// host object keeps the closures alive for the menu's lifetime.
    static func menuItems(for target: ContextTarget, mode: ContextMode,
                          model: AppModel) -> [NSMenuItem] {
        actions(for: target, mode: mode, model: model).map { action in
            if let children = action.children {
                let item = NSMenuItem(title: action.title, action: nil, keyEquivalent: "")
                let submenu = NSMenu(title: action.title)
                for child in children {
                    let childItem = NSMenuItem(
                        title: child.title,
                        action: #selector(ContextActionTrampoline.fire(_:)),
                        keyEquivalent: "")
                    let trampoline = ContextActionTrampoline(child.perform)
                    childItem.target = trampoline
                    childItem.representedObject = trampoline
                    submenu.addItem(childItem)
                }
                item.submenu = submenu
                return item
            } else {
                let item = NSMenuItem(title: action.title,
                                      action: #selector(ContextActionTrampoline.fire(_:)),
                                      keyEquivalent: "")
                let trampoline = ContextActionTrampoline(action.perform)
                item.target = trampoline
                item.representedObject = trampoline
                return item
            }
        }
    }
}

/// The reply family as a labeled menu — the same discourse verbs the
/// document context menu offers, for surfaces that want them under one
/// visible "Reply" button. One verb list (DocumentRelation
/// .discourseActions) feeds both, so additions appear everywhere at once.
struct ReplyMenu: View {
    @Environment(AppModel.self) private var model
    let doc: LiquidDoc

    var body: some View {
        Menu {
            ForEach(DocumentRelation.discourseActions, id: \.self) { relation in
                Button(relation.actionTitle ?? relation.rawValue) {
                    model.startDiscourse(relation, about: doc)
                }
            }
        } label: {
            Label("Reply", systemImage: "arrowshape.turn.up.left")
        }
        .help("Start a linked reply: respond, extend, support, question, disagree, or summarize")
    }
}

/// The letter as a file — the verbs the Letters list taught, for any row
/// menu: reveal the .origamitext in Finder, or copy the file itself for
/// pasting anywhere.
struct DocumentFileActions: View {
    let doc: LiquidDoc

    var body: some View {
        Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([doc.fileURL])
        }
        Button("Copy Letter") {
            Self.copyFile(of: doc)
        }
    }

    static func copyFile(of doc: LiquidDoc) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([doc.fileURL as NSURL])
    }
}

/// Bridges a Swift closure to an NSMenuItem target/action pair.
final class ContextActionTrampoline: NSObject {
    private let perform: @MainActor () -> Void
    init(_ perform: @escaping @MainActor () -> Void) { self.perform = perform }
    @objc func fire(_ sender: Any?) { MainActor.assumeIsolated { perform() } }
}

// MARK: SwiftUI rendering

/// Renders the shared actions inside any SwiftUI `.contextMenu`.
/// Views append their view-local items (sheet presenters) after it.
struct ContextActionItems: View {
    @Environment(AppModel.self) private var model
    let target: ContextTarget
    var mode: ContextMode = .reading

    var body: some View {
        ForEach(ContextActionBuilder.actions(for: target, mode: mode, model: model)) { action in
            if let children = action.children {
                Menu {
                    ForEach(children) { child in
                        Button(role: child.isDestructive ? .destructive : nil) {
                            child.perform()
                        } label: {
                            if let img = child.systemImage {
                                Label(child.title, systemImage: img)
                            } else {
                                Text(child.title)
                            }
                        }
                    }
                } label: {
                    if let systemImage = action.systemImage {
                        Label(action.title, systemImage: systemImage)
                    } else {
                        Text(action.title)
                    }
                }
            } else {
                Button(role: action.isDestructive ? .destructive : nil) {
                    action.perform()
                } label: {
                    if let systemImage = action.systemImage {
                        Label(action.title, systemImage: systemImage)
                    } else {
                        Text(action.title)
                    }
                }
            }
        }
    }
}

extension AppModel {
    /// Whether the name is known to the library as an author, a speaker,
    /// or someone letters are addressed to — how plain selected words are
    /// recognised as a person.
    func knowsAuthor(named name: String) -> Bool {
        let target = name.trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty else { return false }
        return index.byID.values.contains {
            $0.doc.author.caseInsensitiveCompare(target) == .orderedSame
                || $0.doc.creditedAuthor.caseInsensitiveCompare(target) == .orderedSame
                || $0.doc.attention.contains { recipient in
                    recipient.caseInsensitiveCompare(target) == .orderedSame
                }
                || ($0.doc.body ?? []).contains { paragraph in
                    paragraph.speaker?.caseInsensitiveCompare(target) == .orderedSame
                }
        }
    }
}
