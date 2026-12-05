//
//  DatasetWindow.swift
//  Origami Text (macOS)
//
//  A dataset on the Mac (4 Dec 2026, Frode: "show title and dimensions …
//  for the user to extract in Origami Text as a large interactive panel on
//  macos"). A dataset in a reading (profile §7.13) shows its card — title,
//  size, columns — with Open Dataset; the EPUB reader adds the same link
//  under the page's preview. Opened, it is a window of its own: every row,
//  drawn only as it scrolls into view (an AppKit table, so fifty thousand
//  rows by eighty columns stay quick), sorted by a column's header —
//  numbers as numbers — filtered by words, the chosen column summed up at
//  the foot (its count, least, greatest and mean), and the chosen rows
//  copied as tab-separated text. Read only: the data is published.
//

#if os(macOS)
import AppKit
import SwiftUI

// MARK: - Opening

@MainActor
enum DatasetWindows {
    /// Open windows by file, so a second Open brings the first forward.
    private static var windows: [URL: NSWindow] = [:]

    static func open(url: URL, figure: LiquidDoc.DatasetFigure) {
        if let window = windows[url] {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let title = figure.title.isEmpty ? (figure.filename ?? url.lastPathComponent) : figure.title
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: DatasetWindowView(url: url, figure: figure))
        window.center()
        window.setFrameAutosaveName("OrigamiDataset")
        windows[url] = window
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window,
                                               queue: .main) { _ in
            MainActor.assumeIsolated { windows[url] = nil }
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// The link the EPUB reader puts under a dataset's preview: the file's
    /// address and the dataset's facts, in an `origami-dataset:` URL.
    static func open(link: URL) {
        guard let parts = URLComponents(url: link, resolvingAgainstBaseURL: false) else { return }
        let items = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") },
                               uniquingKeysWith: { first, _ in first })
        guard let file = items["file"].flatMap(URL.init(string:)), file.isFileURL else { return }
        let fields = items["fields"].flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode([LiquidDoc.DatasetFigure.Field].self, from: $0) } ?? []
        let figure = LiquidDoc.DatasetFigure(
            path: file.lastPathComponent, title: items["title"] ?? "",
            mediaType: items["type"] ?? "text/csv", filename: items["filename"],
            rows: items["rows"].flatMap { Int($0) }, fields: fields,
            source: items["source"].flatMap { $0.isEmpty ? nil : $0 },
            citation: items["citation"].flatMap { $0.isEmpty ? nil : $0 },
            reference: items["reference"].flatMap { $0.isEmpty ? nil : $0 })
        open(url: file, figure: figure)
    }

    /// The script that puts Open Dataset under each dataset's preview in
    /// the EPUB reader.
    static let readerScript = """
    (function(){
      document.querySelectorAll('[data-dataset-src]').forEach(function(el){
        if (el.dataset.origamiDatasetLink) return;
        el.dataset.origamiDatasetLink = '1';
        var file = new URL(el.getAttribute('data-dataset-src'), document.baseURI).href;
        var fig = el.closest('figure');
        var cap = fig && fig.querySelector('figcaption');
        var title = cap ? cap.textContent.trim() : (el.querySelector('caption') ? el.querySelector('caption').textContent.split(' — ')[0].trim() : '');
        var q = new URLSearchParams();
        q.set('file', file); q.set('title', title);
        q.set('type', el.getAttribute('data-dataset-media-type') || 'text/csv');
        q.set('filename', el.getAttribute('data-dataset-filename') || '');
        q.set('rows', el.getAttribute('data-dataset-rows') || '');
        q.set('fields', el.getAttribute('data-dataset-fields') || '[]');
        q.set('source', el.getAttribute('data-dataset-source') || '');
        q.set('citation', el.getAttribute('data-dataset-citation') || '');
        q.set('reference', el.getAttribute('data-dataset-reference') || '');
        var a = document.createElement('a');
        a.href = 'origami-dataset://open?' + q.toString();
        a.textContent = 'Open Dataset \\u2014 every row, sortable';
        a.style.cssText = 'display:inline-block;margin:8px 0 4px;padding:5px 14px;border-radius:14px;border:1px solid currentColor;text-decoration:none;font:600 13px -apple-system,sans-serif;';
        (fig || el).appendChild(a);
      });
    })();
    """
}

// MARK: - The card in the native reading

/// A dataset in the native reading: what it is, and Open Dataset.
struct MacDatasetCard: View {
    let figure: LiquidDoc.DatasetFigure
    let doc: LiquidDoc

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "tablecells")
                .font(.system(size: 26))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(figure.title.isEmpty ? (figure.filename ?? "Dataset") : figure.title)
                    .font(.headline)
                Text([figure.rows.map { "\($0.formatted()) rows × \(figure.fields.count) columns" },
                      figure.isTabSeparated ? "TSV" : "CSV"].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if !figure.fields.isEmpty {
                    Text(figure.fields.map(\.name).joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
                // Whose data (5 Dec 2026).
                if let credit = figure.credit {
                    Text(credit)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(3)
                }
                Button("Open Dataset") {
                    DatasetWindows.open(url: doc.fileURL.appendingPathComponent(figure.path), figure: figure)
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - The window

private struct DatasetWindowView: View {
    let url: URL
    let figure: LiquidDoc.DatasetFigure
    @State private var table: DatasetTable?
    @State private var failed = false
    @State private var filter = ""
    @State private var shownCount = 0
    @State private var summary = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(figure.title.isEmpty ? (figure.filename ?? "Dataset") : figure.title)
                        .font(.headline)
                    if let table {
                        Text("\(shownCount.formatted()) of \(table.rows.count.formatted()) rows × \(table.columnCount) columns · read only")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let credit = figure.credit {
                        Text(credit)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(2)
                    }
                }
                Spacer()
                TextField("Filter rows", text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
            }
            .padding(12)
            Divider()
            if let table {
                DatasetGrid(table: table, filter: filter, shownCount: $shownCount, summary: $summary)
                Divider()
                Text(summary.isEmpty ? "Click a column's header to sort by it; click a cell to sum up its column." : summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            } else if failed {
                ContentUnavailableView("The dataset could not be read", systemImage: "tablecells",
                                       description: Text(url.lastPathComponent))
            } else {
                ProgressView("Reading \(url.lastPathComponent)…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 600, minHeight: 360)
        .task {
            let url = url, figure = figure
            let loaded = await Task.detached(priority: .userInitiated) {
                DatasetTable.load(url: url, figure: figure)
            }.value
            table = loaded
            failed = loaded == nil
        }
    }
}

/// A table that answers Copy (the coordinator is not in the responder chain).
private final class CopyingTableView: NSTableView {
    var onCopy: () -> Void = {}
    @objc func copy(_ sender: Any?) { onCopy() }
}

/// The rows, as an AppKit table: only what is on screen is drawn.
private struct DatasetGrid: NSViewRepresentable {
    let table: DatasetTable
    let filter: String
    @Binding var shownCount: Int
    @Binding var summary: String

    func makeCoordinator() -> Coordinator { Coordinator(table: table) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = CopyingTableView()
        view.onCopy = { [weak coordinator = context.coordinator] in coordinator?.copy(nil) }
        view.usesAlternatingRowBackgroundColors = true
        view.allowsMultipleSelection = true
        view.allowsColumnReordering = true
        view.columnAutoresizingStyle = .noColumnAutoresizing
        view.style = .plain
        view.rowHeight = 20
        view.gridStyleMask = [.solidVerticalGridLineMask]
        for (index, field) in table.fields.enumerated() {
            let column = NSTableColumn(identifier: .init(String(index)))
            column.title = field.name
            column.width = min(max(CGFloat(field.name.count) * 8 + 24, 70), 220)
            column.sortDescriptorPrototype = NSSortDescriptor(key: String(index), ascending: true)
            column.headerToolTip = "\(field.name) · \(field.kind)"
            view.addTableColumn(column)
        }
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        context.coordinator.tableView = view
        context.coordinator.onShown = { shownCount = $0 }
        context.coordinator.onSummary = { summary = $0 }
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        DispatchQueue.main.async { shownCount = table.rows.count }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.apply(filter: filter)
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let table: DatasetTable
        weak var tableView: NSTableView?
        /// The rows shown, in their order, as indices into the table.
        private var order: [Int]
        private var filter = ""
        private var sortColumn: Int?
        private var ascending = true
        var onShown: (Int) -> Void = { _ in }
        var onSummary: (String) -> Void = { _ in }

        init(table: DatasetTable) {
            self.table = table
            self.order = Array(table.rows.indices)
        }

        func apply(filter: String) {
            let words = filter.trimmingCharacters(in: .whitespaces).lowercased()
            guard words != self.filter else { return }
            self.filter = words
            reorder()
        }

        private func reorder() {
            var rows = Array(table.rows.indices)
            if !filter.isEmpty {
                rows = rows.filter { index in
                    table.rows[index].contains { $0.lowercased().contains(filter) }
                }
            }
            if let column = sortColumn {
                let numbers = table.numbers[column]
                let numeric = table.isNumeric(column)
                let ascending = self.ascending
                rows.sort { a, b in
                    if numeric {
                        // Empty cells last either way.
                        switch (numbers[a], numbers[b]) {
                        case let (x?, y?): return ascending ? x < y : x > y
                        case (nil, _?): return false
                        case (_?, nil): return true
                        default: return a < b
                        }
                    }
                    let x = table.rows[a][column], y = table.rows[b][column]
                    let result = x.localizedStandardCompare(y)
                    return ascending ? result == .orderedAscending : result == .orderedDescending
                }
            }
            order = rows
            tableView?.reloadData()
            onShown(rows.count)
        }

        func numberOfRows(in tableView: NSTableView) -> Int { order.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, let column = Int(tableColumn.identifier.rawValue),
                  order.indices.contains(row) else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("cell")
            let field = (tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTextField) ?? {
                let made = NSTextField(labelWithString: "")
                made.identifier = identifier
                made.lineBreakMode = .byTruncatingTail
                made.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
                return made
            }()
            let value = table.rows[order[row]][column]
            field.stringValue = value
            field.alignment = table.isNumeric(column) ? .right : .left
            field.toolTip = value.count > 24 ? value : nil
            return field
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard let first = tableView.sortDescriptors.first, let key = first.key, let column = Int(key) else { return }
            sortColumn = column
            ascending = first.ascending
            reorder()
            summarize(column)
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let tableView, tableView.clickedColumn >= 0,
                  let column = Int(tableView.tableColumns[tableView.clickedColumn].identifier.rawValue) else { return }
            summarize(column)
        }

        /// The column summed up over the rows shown.
        private func summarize(_ column: Int) {
            let name = table.fields[column].name
            let values = order.compactMap { table.numbers[column][$0] }
            guard table.isNumeric(column), !values.isEmpty else {
                let distinct = Set(order.map { table.rows[$0][column] }).count
                onSummary("\(name): \(distinct.formatted()) different values")
                return
            }
            let mean = values.reduce(0, +) / Double(values.count)
            func f(_ v: Double) -> String { v.formatted(.number.precision(.significantDigits(1...6))) }
            onSummary("\(name): \(values.count.formatted()) values · least \(f(values.min() ?? 0)) · greatest \(f(values.max() ?? 0)) · mean \(f(mean))")
        }

        /// Copy: the chosen rows as tab-separated text, the header first.
        func copy(_ sender: Any?) {
            guard let tableView else { return }
            let columns = tableView.tableColumns.compactMap { Int($0.identifier.rawValue) }
            var lines = [columns.map { table.fields[$0].name }.joined(separator: "\t")]
            for row in tableView.selectedRowIndexes where order.indices.contains(row) {
                lines.append(columns.map { table.rows[order[row]][$0] }.joined(separator: "\t"))
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        }
    }
}
#endif
