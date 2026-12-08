//
//  ReadingDepthLayout.swift
//  Origami Text Vision
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  Depth's two surfaces (ReadingDepth.swift): the Overview, every word of
//  the reading as a stroke the length of the word, in columns; and the
//  Page, one section typeset in full.
//

#if os(visionOS)
import CoreGraphics
import CoreText
import Foundation

// MARK: - Overview

/// A stroke in panel-local metres: `x` its left edge, `y` its top.
nonisolated struct DepthStroke: Sendable {
    var x: Float
    var y: Float
    var width: Float
}

/// The rows a paragraph takes in the Overview, in panel-local metres.
nonisolated struct DepthBand: Sendable {
    let section: Int
    let paragraph: Int
    let left: Float
    let right: Float
    let top: Float
    let bottom: Float

    func contains(_ point: SIMD2<Float>) -> Bool {
        point.x >= left && point.x <= right && point.y <= top && point.y > bottom
    }
}

/// The whole reading as strokes, flowed into columns that fill the panel.
nonisolated struct DepthOverviewLayout: Sendable {
    static let width: Float = 1.5
    static let height: Float = 0.9
    static let gutter: Float = 0.04

    static let rowPitchLetters: Float = 3.2
    static let strokeLetters: Float = 2.0
    static let wordGapLetters: Float = 1.0
    static let sectionGapLetters: Float = 4.0
    static let ghostLetters: Float = 0.3

    let columns: Int
    let letterUnit: Float
    let strokeHeight: Float
    let ghostHeight: Float
    /// Strokes by layer index.
    let strokes: [[DepthStroke]]
    /// Hairlines on the text plane under every word that stands off it.
    let ghosts: [DepthStroke]
    let bands: [DepthBand]
    /// Each word's stroke, by section and word index (8 Dec 2026): where an
    /// Analysis element's words stand, to write them over their strokes.
    let wordStrokes: [[DepthStroke]]

    init(text: DepthText) {
        // More words, more columns: about 15,000 words to a column, at most six.
        let columns = min(6, max(1, Int((Double(text.totalWords) / 15_000).rounded(.up))))
        let columnWidth = (Self.width - Self.gutter * Float(columns - 1)) / Float(columns)
        let unit = Self.fitLetterUnit(text: text, columns: columns, columnWidth: columnWidth)

        var strokes = Array(repeating: [DepthStroke](), count: text.layers.count)
        var ghosts: [DepthStroke] = []
        var bands: [DepthBand] = []
        var wordStrokes = text.sections.map { Array(repeating: DepthStroke(x: 0, y: 0, width: 0), count: $0.words.count) }
        let left = -Self.width / 2
        let top = Self.height / 2
        let strokeHeight = unit * Self.strokeLetters
        let ghostHeight = unit * Self.ghostLetters

        Self.flow(text: text, columns: columns, columnWidth: columnWidth, unit: unit) { word, sectionIndex, wordIndex, column, x, y in
            let columnLeft = left + Float(column) * (columnWidth + Self.gutter)
            let stroke = DepthStroke(x: columnLeft + x, y: top - y,
                                     width: Float(max(DepthGeometry.letters(word.text), 1)) * unit)
            strokes[word.layer].append(stroke)
            wordStrokes[sectionIndex][wordIndex] = stroke
            if word.layer != text.planeLayer {
                ghosts.append(DepthStroke(x: stroke.x, y: stroke.y - strokeHeight - ghostHeight, width: stroke.width))
            }
        } paragraphEnded: { section, paragraph, column, startY, endY in
            let columnLeft = left + Float(column) * (columnWidth + Self.gutter)
            bands.append(DepthBand(section: section, paragraph: paragraph, left: columnLeft,
                                   right: columnLeft + columnWidth, top: top - startY, bottom: top - endY))
        }

        self.columns = columns
        self.letterUnit = unit
        self.strokeHeight = strokeHeight
        self.ghostHeight = ghostHeight
        self.strokes = strokes
        self.ghosts = ghosts
        self.bands = bands
        self.wordStrokes = wordStrokes
    }

    /// The paragraph under a panel-local point, or the nearest in its column.
    func paragraph(at point: SIMD2<Float>) -> DepthBand? {
        if let band = bands.first(where: { $0.contains(point) }) { return band }
        return bands.filter { point.x >= $0.left && point.x <= $0.right }
            .min { abs(($0.top + $0.bottom) / 2 - point.y) < abs(($1.top + $1.bottom) / 2 - point.y) }
    }

    /// Largest letter unit for which the reading fits the columns.
    private static func fitLetterUnit(text: DepthText, columns: Int, columnWidth: Float) -> Float {
        var low: Float = 0.000_01
        var high: Float = 0.02
        for _ in 0..<32 {
            let mid = (low + high) / 2
            if flow(text: text, columns: columns, columnWidth: columnWidth, unit: mid) { low = mid } else { high = mid }
        }
        return low
    }

    /// Flows words left to right in rows, paragraphs on new rows, sections
    /// top to bottom; a paragraph that would cross the foot starts the next
    /// column. Returns whether everything fit.
    @discardableResult
    private static func flow(text: DepthText, columns: Int, columnWidth: Float, unit: Float,
                             place: ((DepthWord, Int, Int, Int, Float, Float) -> Void)? = nil,
                             paragraphEnded: ((Int, Int, Int, Float, Float) -> Void)? = nil) -> Bool {
        let pitch = unit * rowPitchLetters
        let gap = unit * wordGapLetters
        var column = 0
        var y: Float = 0

        /// How many rows a paragraph takes at this unit.
        func rows(_ section: DepthSection, _ paragraph: DepthParagraph) -> Int {
            var x: Float = 0
            var count = 1
            for word in section.words[paragraph.words] {
                let w = Float(max(DepthGeometry.letters(word.text), 1)) * unit
                if x > 0 && x + w > columnWidth { x = 0; count += 1 }
                x += w + gap
            }
            return count
        }

        for (sectionIndex, section) in text.sections.enumerated() {
            if sectionIndex > 0 && y > 0 { y += unit * sectionGapLetters }
            for (paragraphIndex, paragraph) in section.paragraphs.enumerated() {
                let paragraphHeight = Float(rows(section, paragraph)) * pitch
                if y > 0 && y + paragraphHeight > Self.height {
                    column += 1
                    y = 0
                    if column >= columns { return false }
                }
                let startY = y
                var x: Float = 0
                for wordIndex in paragraph.words {
                    let word = section.words[wordIndex]
                    let w = Float(max(DepthGeometry.letters(word.text), 1)) * unit
                    if x > 0 && x + w > columnWidth {
                        x = 0
                        y += pitch
                    }
                    place?(word, sectionIndex, wordIndex, column, x, y)
                    x += w + gap
                }
                y += pitch
                paragraphEnded?(sectionIndex, paragraphIndex, column, startY, y)
            }
        }
        return y <= Self.height
    }
}

// MARK: - Page

/// Where one word sits on the Page, in texture pixels from the section's top-left.
nonisolated struct DepthPageWord: Sendable {
    let word: Int
    let line: Int
    let x: CGFloat
    let width: CGFloat
}

/// A paragraph's address in the left margin, on its first line.
nonisolated struct DepthMarginLabel: Sendable {
    let paragraph: Int
    let line: Int
}

/// Typesets one section once; drawing and hit testing work from the recorded places.
nonisolated struct DepthPageLayout: Sendable {
    static let surfaceWidth: Float = 0.9
    static let tileHeight: Float = 0.45
    static let viewportHeight: Float = 0.7

    // 2048 × 1024 per tile and layer (about 2,300 px per metre).
    static let tilePixelWidth = 2048
    static let tilePixelHeight = 1024
    static var pixelsPerMeter: CGFloat { CGFloat(tilePixelWidth) / CGFloat(surfaceWidth) }

    static var lineHeight: CGFloat { 0.014 * pixelsPerMeter }
    static var fontSize: CGFloat { 0.0094 * pixelsPerMeter }
    static var marginFontSize: CGFloat { 0.0058 * pixelsPerMeter }
    static var leftMargin: CGFloat { 0.08 * pixelsPerMeter }
    static var rightMargin: CGFloat { 0.03 * pixelsPerMeter }
    static var topMargin: CGFloat { 0.02 * pixelsPerMeter }
    static var paragraphGap: CGFloat { lineHeight * 0.5 }
    static var baselineOffset: CGFloat { lineHeight * 0.72 }

    let section: Int
    let words: [DepthPageWord]
    let lineTops: [CGFloat]
    let marginLabels: [DepthMarginLabel]
    let contentHeight: CGFloat

    var tileCount: Int {
        max(1, Int((contentHeight / CGFloat(Self.tilePixelHeight)).rounded(.up)))
    }

    static func bodyFont(bold: Bool = false) -> CTFont {
        let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, fontSize, nil)
        return font ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
    }

    static func marginFont() -> CTFont {
        CTFontCreateUIFontForLanguage(.system, marginFontSize, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, marginFontSize, nil)
    }

    static func line(_ text: String, font: CTFont, color: CGColor) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    init(section: DepthSection) {
        let regular = Self.bodyFont()
        let bold = Self.bodyFont(bold: true)
        var widthCache: [String: CGFloat] = [:]
        func measure(_ text: String, heading: Bool) -> CGFloat {
            let key = heading ? "#" + text : text
            if let cached = widthCache[key] { return cached }
            let line = Self.line(text, font: heading ? bold : regular, color: DepthGeometry.muted)
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            widthCache[key] = width
            return width
        }

        let space = measure(" ", heading: false)
        let textLeft = Self.leftMargin
        let textRight = CGFloat(Self.tilePixelWidth) - Self.rightMargin

        var words: [DepthPageWord] = []
        var lineTops: [CGFloat] = [Self.topMargin]
        var labels: [DepthMarginLabel] = []

        for (paragraphIndex, paragraph) in section.paragraphs.enumerated() {
            if paragraphIndex > 0 {
                lineTops.append(lineTops[lineTops.count - 1] + Self.lineHeight + Self.paragraphGap)
            }
            labels.append(DepthMarginLabel(paragraph: paragraphIndex, line: lineTops.count - 1))
            var x = textLeft
            var lineHasWords = false
            for index in paragraph.words {
                let width = measure(section.words[index].text, heading: paragraph.isHeading)
                if lineHasWords && x + width > textRight {
                    lineTops.append(lineTops[lineTops.count - 1] + Self.lineHeight)
                    x = textLeft
                }
                words.append(DepthPageWord(word: index, line: lineTops.count - 1, x: x, width: width))
                x += width + space
                lineHasWords = true
            }
        }

        self.section = section.id
        self.words = words
        self.lineTops = lineTops
        self.marginLabels = labels
        self.contentHeight = (lineTops.last ?? 0) + Self.lineHeight + Self.topMargin
    }

    func lines(overlapping range: ClosedRange<CGFloat>) -> Range<Int> {
        let first = lineTops.depthPartitionIndex { $0 + Self.lineHeight >= range.lowerBound }
        let end = lineTops.depthPartitionIndex { $0 > range.upperBound }
        return first..<max(first, end)
    }

    func words(onLines lines: Range<Int>) -> ArraySlice<DepthPageWord> {
        guard !lines.isEmpty else { return [] }
        let first = words.depthPartitionIndex { $0.line >= lines.lowerBound }
        let end = words.depthPartitionIndex { $0.line >= lines.upperBound }
        return words[first..<end]
    }

    func word(at point: CGPoint) -> DepthPageWord? {
        let lineIndex = lineTops.depthPartitionIndex { $0 > point.y } - 1
        guard lineIndex >= 0, point.y <= lineTops[lineIndex] + Self.lineHeight else { return nil }
        let slack = Self.fontSize * 0.25
        return words(onLines: lineIndex..<(lineIndex + 1)).first {
            point.x >= $0.x - slack && point.x <= $0.x + $0.width + slack
        }
    }
}

extension RandomAccessCollection {
    /// Index of the first element for which `predicate` is true, the
    /// collection partitioned (all false, then all true).
    nonisolated func depthPartitionIndex(where predicate: (Element) -> Bool) -> Index {
        var low = startIndex
        var count = self.count
        while count > 0 {
            let half = count / 2
            let mid = index(low, offsetBy: half)
            if predicate(self[mid]) {
                count = half
            } else {
                low = index(after: mid)
                count -= half + 1
            }
        }
        return low
    }
}
#endif
