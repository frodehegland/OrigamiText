//
//  LiquidSpaceTray.swift
//  Origami Text Vision
//
//  The Tray (6 Dec 2026): Liquid Space at a glance, beside the hand —
//  summoned by the Liquid Space chit on the left arm from wherever the
//  reader is. The latest first; each entry its kind, its words, where it is
//  from; a pinch unfurls it (its reading opened at its paragraph, lit); its
//  ✕ takes it out (Undo for a moment after). Sculpture stands every entry
//  round its core before the reader, or furls it (LiquidSculpture.swift).
//

#if os(visionOS)
import SwiftUI

struct LiquidSpaceTray: View {
    @State private var kind: String?
    @State private var lastRemoved: String?

    /// The kinds shown as filters, in this order, where any are gathered.
    private static let kinds: [(type: String, title: String)] = [
        ("document", "Documents"), ("concept", "Concepts"), ("passage", "Passages"),
        ("place", "Places"), ("note", "Notes")
    ]

    var body: some View {
        let space = LiquidSpace.shared
        let all = space.shown
        let shown = kind.map { kind in all.filter { $0.content.type == kind } } ?? all
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "circle.hexagongrid")
                Text("Liquid Space").font(.title3.weight(.semibold))
                Spacer()
                Text(all.count == 1 ? "1 entry" : "\(all.count) entries")
                    .font(.callout).foregroundStyle(.secondary)
                // The Sculpture, stood before the reader or furled (step 2).
                Button(LiquidSculpture.shared.isShowing ? "Furl Sculpture" : "Sculpture") {
                    LiquidSculpture.shared.toggle(head: LiquidSpace.shared.headPose())
                }
                .buttonBorderShape(.capsule)
                .help("The sculpture: every entry round its core, before you")
                Button {
                    space.toggleTray(head: nil)
                } label: { Image(systemName: "xmark") }
                    .buttonBorderShape(.circle)
                    .help("Put the Tray away")
            }
            // Filters by kind — every kind always offered.
            HStack(spacing: 6) {
                chip("All", on: kind == nil) { kind = nil }
                ForEach(Self.kinds, id: \.type) { entry in
                    let count = all.filter { $0.content.type == entry.type }.count
                    chip("\(entry.title) \(count)", on: kind == entry.type) { kind = entry.type }
                }
            }
            if let lastRemoved {
                HStack {
                    Text("Taken out.").font(.callout).foregroundStyle(.secondary)
                    Button("Undo") {
                        space.restore(lastRemoved)
                        self.lastRemoved = nil
                    }
                }
            }
            if shown.isEmpty {
                Text(all.isEmpty
                     ? "Nothing gathered yet. Choose Add to Liquid Space on selected words, a document, or a definition set aside."
                     : "Nothing of this kind gathered yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 20)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(shown) { entry in row(entry) }
                    }
                }
                .frame(maxHeight: 520)
            }
        }
        .padding(20)
        .frame(width: 480)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 28))
    }

    private func row(_ entry: LiquidEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                LiquidSpace.shared.unfurl(entry)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: entry.symbol)
                        .font(.system(size: 18))
                        .frame(width: 26)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.content.type == "passage" ? "\u{201C}\(entry.title)\u{201D}" : entry.title)
                            .font(.system(size: 15, weight: entry.content.type == "passage" ? .regular : .semibold))
                            .lineLimit(3)
                        if let detail = entry.detail, !detail.isEmpty {
                            Text(detail)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(entry.content.docID != nil ? "Open where it came from" : entry.title)
            Button {
                LiquidSpace.shared.remove(entry.id)
                lastRemoved = entry.id
            } label: {
                Image(systemName: "xmark").font(.system(size: 11))
            }
            .buttonBorderShape(.circle)
            .controlSize(.mini)
            .help("Take out of Liquid Space")
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
        .hoverEffect(.highlight)
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(on ? Color.accentColor : Color.white.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
    }
}
#endif
