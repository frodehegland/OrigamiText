// PhonePDF.swift — PDFs on iPad and iPhone (10 Dec 2026, Frode: "we will also
// need to support a target of ios").
//
// The Mac reads a PDF in a window of its own (PDFReaderWindow, ported from
// Reader). Here there is one window, so a PDF is read full screen over the
// shelf, Done putting it away: from Files or a share (the app root's
// onOpenURL), from Open PDF…, or from Recent PDFs. Every way in ends at
// PDFOpening, as on the Mac.

import SwiftUI
import UniformTypeIdentifiers

extension PDFReaderTarget: Identifiable {
    var id: String { entryID }
}

/// The PDF being read now, and whether Open PDF…'s picker is up.
@MainActor @Observable
final class PhonePDFReading {
    static let shared = PhonePDFReading()
    var target: PDFReaderTarget?
    var choosing = false
    private init() {}
}

/// Worn once, at the app's root: PDFOpening opens here, the PDF full screen
/// over the shelf, and Open PDF…'s picker hangs on a view of its own (two
/// pickers on one view and iOS presents only the last).
struct PhonePDFReader: ViewModifier {
    @State private var reading = PhonePDFReading.shared

    func body(content: Content) -> some View {
        @Bindable var reading = reading
        content
            .onAppear {
                PDFOpening.openWindow = { PhonePDFReading.shared.target = $0 }
            }
            .background {
                Color.clear
                    .fileImporter(isPresented: $reading.choosing,
                                  allowedContentTypes: [.pdf]) { result in
                        if case .success(let url) = result { PDFOpening.open(url) }
                    }
            }
            .fullScreenCover(item: $reading.target) { target in
                NavigationStack {
                    PDFReaderWindow(target: target)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Done") { reading.target = nil }
                            }
                        }
                }
            }
    }
}

/// Open PDF… and Recent PDFs, for a menu or an empty shelf's actions.
struct PDFOpenItems: View {
    @State private var recents = PDFRecents.shared

    var body: some View {
        Button("Open PDF\u{2026}", systemImage: "doc.richtext") {
            PhonePDFReading.shared.choosing = true
        }
        if !recents.entries.isEmpty {
            Menu("Recent PDFs", systemImage: "clock") {
                ForEach(recents.entries.prefix(12)) { entry in
                    Button(entry.title) { PDFOpening.open(PDFReaderTarget(entryID: entry.id)) }
                }
            }
        }
    }
}
