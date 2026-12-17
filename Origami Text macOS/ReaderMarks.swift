//
//  ReaderMarks.swift
//  Origami Text (macOS)
//
//  Marks published hidden (profile §7.2; 17 Dec 2026, Frode: "show
//  marks"). Author's Export ▸ Marked Text ▸ Hidden Until Reader Shows keeps
//  each <mark> in the text, styled as the text around it, and the
//  interaction record says so:
//
//      "presentation": { "marks": { "visible": false, "color": "#RRGGBB" } }
//
//  Such a book opens unmarked; the foot bar's Marks button shows them, in
//  the writer's colour (or the reader's Marked Text style), and the choice
//  is kept per book. Any other book opens with its marks as it always has,
//  and the same button hides them — so the button is always there.
//

import AppKit
import Foundation
import Observation
import SwiftUI

@MainActor @Observable
final class ReaderMarks {
    static let shared = ReaderMarks()

    /// What the book's record says of its marks.
    struct Presentation: Equatable, Sendable {
        /// False: published hidden, for the reader to show.
        var visible = true
        /// The writer's mark colour, `#RRGGBB`, when given.
        var color: String?
    }

    private static let defaultsKey = "readerMarksShown"

    /// The reader's own choice, by the book's library folder.
    private var choices: [String: Bool]
    /// Each book's record, read once.
    @ObservationIgnored private var presentations: [String: Presentation] = [:]

    private init() {
        choices = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) as? [String: Bool] ?? [:]
    }

    /// The record's `presentation.marks`, from the unpacked book.
    func presentation(folder: String, base: URL) -> Presentation {
        if let known = presentations[folder] { return known }
        var found = Presentation()
        if let data = OrigamiEPUBImporter.recordData(inUnpackedFolder: base,
                                                     properties: "origami:interaction",
                                                     fileName: "origami.json"),
           let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let marks = (root["presentation"] as? [String: Any])?["marks"] as? [String: Any] {
            if let visible = marks["visible"] as? Bool { found.visible = visible }
            if let color = marks["color"] as? String,
               color.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil {
                found.color = color
            }
        }
        presentations[folder] = found
        return found
    }

    /// Whether the book's marks show now: the reader's choice, else the
    /// writer's.
    func isShown(folder: String, base: URL) -> Bool {
        choices[folder] ?? presentation(folder: folder, base: base).visible
    }

    func setShown(_ shown: Bool, folder: String, base: URL) {
        // Back to the writer's way is no choice at all.
        choices[folder] = shown == presentation(folder: folder, base: base).visible ? nil : shown
        UserDefaults.standard.set(choices, forKey: Self.defaultsKey)
    }

    /// The faithful page's rule for its <mark>s, laid after the book's own
    /// styles and over the marks' inline style: unmarked when hidden; when
    /// shown in a book published hidden, in the writer's colour (else the
    /// reader's Marked Text style); a book shown as published keeps its own.
    func css(folder: String, base: URL, style: MarkedTextStyle, appearance: ColorScheme) -> String {
        let published = presentation(folder: folder, base: base)
        let shown = isShown(folder: folder, base: base)
        if !shown {
            return "\nmark{background-color:transparent !important;color:inherit !important;"
                + "font-weight:inherit !important;}"
        }
        guard !published.visible else { return "" }
        let color = published.color ?? Self.hex(style.color(for: appearance)) ?? "#BB6A26"
        return "\nmark{background-color:transparent !important;color:\(color) !important;"
            + (style.isBold ? "font-weight:bold !important;" : "") + "}"
    }

    private static func hex(_ color: Color) -> String? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent),
                      byte(rgb.blueComponent))
    }
}
