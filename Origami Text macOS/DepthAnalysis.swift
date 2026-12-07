//
//  DepthAnalysis.swift
//  Origami Text
//
//  Designed by Frode Hegland.
//  Copyright © 2026 Frode Alexander Hegland. All rights reserved.
//
//  AI Analysis ▸ Depth (7 Dec 2026, Frode): where a text stands along z,
//  for a spatial reader — the text's own present on the page, other layers
//  behind or in front of it. For a story, story time: the past of the tale
//  behind the page, prophecy in front. Written as the publication's depth
//  record (origami:depth; OrigamiText ORIGAMI-DEPTH-RECORD.md).
//
//  Two passes. First the AI is shown an outline — the title, the headings,
//  samples from across the text — and chooses what depth means here and
//  the layers. Then the text is read in passages, each with a sentence or
//  two on where the text stood at the end of the last, and the AI lists
//  only what stands off the page. Every answer is checked against the
//  text: a layer it did not name, a passage that is not there, a phrase to
//  split at that the paragraph does not contain, is dropped.
//
//  The same file is in Author (Liquid Author/Publishing/DepthAnalysis.swift),
//  which runs it in AI Analysis; Origami Text runs it for books not made in
//  Author (DepthAnalysisJob.swift). Keep the two in step.
//

import CryptoKit
import Foundation

/// One element of the text to place: its stable id, its address for
/// people, its words, and its heading level if it is one.
nonisolated struct DepthAnalysisElement: Sendable, Hashable {
    let ref: String
    let address: String
    let text: String
    let headingLevel: Int?

    init(ref: String, address: String, text: String, headingLevel: Int?) {
        self.ref = ref
        self.address = address
        self.text = text
        self.headingLevel = headingLevel
    }
}

/// What the depth analysis found, and what the writer kept.
nonisolated struct DepthAnalysisResult: Codable, Sendable, Equatable {

    struct Layer: Codable, Sendable, Equatable, Identifiable {
        var id: String
        var label: String
        var detail: String
        /// 0 is the text plane; negative behind it, positive in front.
        var position: Double
        var color: String
    }

    struct Split: Codable, Sendable, Equatable {
        var at: String
        var layer: String
    }

    struct Assignment: Codable, Sendable, Equatable, Identifiable {
        var ref: String
        var address: String
        var layer: String
        var splits: [Split]
        var note: String
        /// The first words of the passage, for the review.
        var excerpt: String
        var id: String { ref }
    }

    /// The layers proposed for an outline, kept by what was asked.
    struct Proposal: Codable, Sendable, Equatable {
        var axisName: String
        var behind: String
        var front: String
        var layers: [Layer]
        var defaultLayer: String
    }

    /// One passage's answer, kept by what was asked.
    struct PassageAnswer: Codable, Sendable, Equatable {
        var summary: String
        var assignments: [Assignment]
        /// Placements and splits the AI made, and how many the text did
        /// not bear out (nil in answers kept before they were counted).
        var proposed: Int?
        var dropped: Int?
    }

    /// How well the AI answered (7 Dec 2026, Frode): a rough draft when
    /// more than 15% of the passages got no usable answer, more than 25% of
    /// what it placed was not borne out by the text, or a long text has
    /// almost nothing, or almost everything, off the page.
    struct Quality: Codable, Sendable, Equatable {
        var passages = 0
        var unanswered = 0
        var proposed = 0
        var dropped = 0
        /// Paragraphs read, and how many were placed off the page.
        var elements = 0
        var offPage = 0

        static let unansweredLimit = 0.15
        static let droppedLimit = 0.25

        var unansweredShare: Double { passages == 0 ? 0 : Double(unanswered) / Double(passages) }
        var droppedShare: Double { proposed == 0 ? 0 : Double(dropped) / Double(proposed) }
        var offPageShare: Double { elements == 0 ? 0 : Double(offPage) / Double(elements) }

        /// Why it is rough, in the writer's words; empty when it is not.
        var reasons: [String] {
            var reasons: [String] = []
            if unansweredShare > Self.unansweredLimit {
                reasons.append(String(format: String(localized: "%d of %d passages got no usable answer.",
                                                     comment: "Depth quality"), unanswered, passages))
            }
            if droppedShare > Self.droppedLimit {
                reasons.append(String(format: String(localized: "%d%% of what the AI placed was not borne out by the text.",
                                                     comment: "Depth quality"), Int((droppedShare * 100).rounded())))
            }
            if elements >= 40 && offPageShare < 0.01 {
                reasons.append(String(localized: "Almost nothing was placed off the page.", comment: "Depth quality"))
            } else if elements >= 40 && offPageShare > 0.9 {
                reasons.append(String(localized: "Almost everything was placed off the page.", comment: "Depth quality"))
            }
            return reasons
        }

        var isRough: Bool { !reasons.isEmpty }
    }

    var axisName = ""
    var behind = ""
    var front = ""
    var spread = 1.0
    var layers: [Layer] = []
    var defaultLayer = ""
    var assignments: [Assignment] = []
    var model = ""
    var date = Date.distantPast
    var textDigest = ""
    /// Whether it goes into the EPUB as its depth record.
    var includeInExport = true
    /// How well the AI answered; nil for a result made before it was counted.
    var quality: Quality?
    /// The writer has gone through a rough draft and stands by it.
    var checked: Bool?

    /// Rough, and not checked: a reader is told it is a first reading.
    var isDraft: Bool { (quality?.isRough ?? false) && checked != true }

    var proposalCache: [String: Proposal] = [:]
    var passageCache: [String: PassageAnswer] = [:]

    /// More than the plane alone: worth a record.
    var isMeaningful: Bool { layers.count > 1 }

    func layer(_ id: String) -> Layer? { layers.first { $0.id == id } }

    /// The depth record (ORIGAMI-DEPTH-RECORD.md), for a publication whose
    /// `dc:identifier` is `describes`; refs as they are.
    func recordJSON(describes: String, generator: String, about: String) -> Data? {
        var record: [String: Any] = [
            "format": "origami-depth",
            "version": "1.0",
            "describes": describes,
            "generator": generator,
            "model": model,
            "created": ISO8601DateFormatter().string(from: date),
            "about": about,
            "axis": ["name": axisName, "behind": behind, "front": front],
            "spread": spread,
            "layers": layers.map { ["id": $0.id, "label": $0.label, "detail": $0.detail,
                                    "position": $0.position, "color": $0.color] },
            "default": defaultLayer,
        ]
        if isDraft { record["draft"] = true }
        record["assignments"] = assignments.map { assignment -> [String: Any] in
            var entry: [String: Any] = ["ref": assignment.ref, "address": assignment.address, "layer": assignment.layer]
            if !assignment.splits.isEmpty { entry["splits"] = assignment.splits.map { ["at": $0.at, "layer": $0.layer] } }
            if !assignment.note.isEmpty { entry["note"] = assignment.note }
            return entry
        }
        return try? JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
    }
}

nonisolated enum DepthAnalysis {

    /// Asks the chosen AI one prompt; nil when it did not answer.
    typealias Ask = @Sendable (String) async -> String?
    /// What it is doing, and how far along, 0…1.
    typealias Progress = @Sendable (String, Double) async -> Void

    /// Characters a passage asked about: room for judgement, small enough
    /// for most local models.
    static let passageSize = 6000

    /// Said before a run when the chosen model is small: Apple's on this
    /// device, or a local one (7 Dec 2026, Frode).
    static var limitedModelWarning: String {
        String(localized: "Depth needs judgement across the whole text: who is telling what, and when. A small model, on this device or local, gives a rough draft. A larger model, chosen in Settings, does much better.",
               comment: "Depth: before a run with a small model")
    }

    // MARK: - The run

    /// Chooses the layers, then places the passages. Nil when the AI did
    /// not answer at all or the run was stopped; `earlier`'s answers are
    /// reused where the text has not changed.
    static func run(title: String, elements: [DepthAnalysisElement], earlier: DepthAnalysisResult?,
                    passageSize: Int = passageSize, ask: Ask, progress: Progress) async -> DepthAnalysisResult? {
        let elements = elements.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !elements.isEmpty else { return nil }
        var result = DepthAnalysisResult()
        result.proposalCache = earlier?.proposalCache ?? [:]
        result.passageCache = earlier?.passageCache ?? [:]

        // The layers.
        await progress(String(localized: "Choosing the layers…", comment: "Depth analysis progress"), 0)
        let outline = outline(title: title, elements: elements)
        let outlineKey = digest(outline)
        var proposal = result.proposalCache[outlineKey]
        if proposal == nil, let answer = await ask(layersPrompt(outline: outline)) {
            proposal = self.proposal(from: answer)
            if let proposal { result.proposalCache = [outlineKey: proposal] }
        }
        if Task.isCancelled { return nil }
        guard let proposal else { return nil }
        result.axisName = proposal.axisName
        result.behind = proposal.behind
        result.front = proposal.front
        result.layers = proposal.layers
        result.defaultLayer = proposal.defaultLayer
        result.textDigest = digest(elements.map(\.text).joined(separator: "\n"))
        result.date = Date()

        // Nothing here calls for depth: the plane alone.
        guard result.isMeaningful else { return result }

        // The passages, in order, each with where the text stood.
        let passages = chunks(elements, size: passageSize)
        let signature = proposal.layers.map(\.id).joined(separator: ",") + "|" + proposal.defaultLayer
        var summary = ""
        var heading = ""
        var answered = 0
        var quality = DepthAnalysisResult.Quality(passages: passages.count, elements: elements.count)
        var live = Set<String>()
        for (index, passage) in passages.enumerated() {
            if Task.isCancelled { return nil }
            await progress(String(format: String(localized: "Placing passage %d of %d…", comment: "Depth analysis progress"),
                                  index + 1, passages.count),
                           Double(index + 1) / Double(passages.count + 1))
            if let last = passage.last(where: { $0.headingLevel != nil }) { heading = last.text }
            let key = digest(signature + "\n" + passage.map(\.text).joined(separator: "\n"))
            live.insert(key)
            var found = result.passageCache[key]
            if found == nil, let answer = await ask(passagePrompt(proposal: proposal, summary: summary,
                                                                   section: heading, passage: passage)) {
                found = passageAnswer(from: answer, passage: passage, proposal: proposal)
                if let found { result.passageCache[key] = found }
            }
            guard let found else {
                quality.unanswered += 1
                continue
            }
            answered += 1
            quality.proposed += found.proposed ?? found.assignments.count
            quality.dropped += found.dropped ?? 0
            result.assignments += found.assignments
            if !found.summary.isEmpty { summary = found.summary }
        }
        if Task.isCancelled { return nil }
        if answered == 0 { return nil }
        quality.offPage = result.assignments.count
        result.quality = quality
        // Answers only for passages still in the text.
        result.passageCache = result.passageCache.filter { live.contains($0.key) }
        await progress(String(localized: "Done", comment: "Depth analysis progress"), 1)
        return result
    }

    // MARK: - Passages

    /// Consecutive elements up to about `size` characters; one longer than
    /// that stands alone.
    static func chunks(_ elements: [DepthAnalysisElement], size: Int) -> [[DepthAnalysisElement]] {
        var out: [[DepthAnalysisElement]] = []
        var current: [DepthAnalysisElement] = []
        var length = 0
        for element in elements {
            if !current.isEmpty && length + element.text.count > size {
                out.append(current)
                current = []
                length = 0
            }
            current.append(element)
            length += element.text.count + 1
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// The title, the headings, and samples from across the text, kept
    /// under about 7,000 characters.
    static func outline(title: String, elements: [DepthAnalysisElement]) -> String {
        var outline = "Title: \(title)\n"
        let headings = elements.filter { $0.headingLevel != nil }.map(\.text)
        if !headings.isEmpty {
            outline += "Headings:\n" + headings.prefix(80).map { "- " + $0 }.joined(separator: "\n") + "\n"
        }
        let body = elements.filter { $0.headingLevel == nil }
        let room = max(2000, 7000 - outline.count)
        let sampleLength = 280
        let count = max(1, min(body.count, room / (sampleLength + 4)))
        let step = max(1, body.count / count)
        outline += "Samples from across the text, in order:\n"
        for index in stride(from: 0, to: body.count, by: step).prefix(count) {
            outline += "- " + String(body[index].text.prefix(sampleLength)) + "\n"
        }
        return outline
    }

    // MARK: - Prompts

    static func layersPrompt(outline: String) -> String {
        """
        Below is an outline of a text: its title, its headings and samples from across it. A spatial reader will show the text in depth: the text itself on a page, and some passages standing behind the page or in front of it, in layers. Choose what depth should mean for this text, and the layers.

        For a story, depth is usually story time — when what is told happens. The present action of the story is on the page (position 0). Flashbacks, memories, tales of the past and myth stand behind it (negative positions, the further back in time the deeper). Prophecy, omens, plans and promises stand in front (positive positions). For another kind of text choose what fits it, for example the sources it quotes behind the page and the author's own argument on it. When nothing in the text calls for depth, answer {"axis":"none"}.

        Answer with JSON only, in exactly this shape:
        {"axis":"","behind":"","front":"","layers":[{"id":"","label":"","detail":"","position":0}],"default":""}

        Rules:
        - 3 to 9 layers. Exactly one at position 0: the text's own present. Every position between -1 and 1.
        - id: one lower-case word. label: one to three words. detail: one short line on what the layer holds.
        - default: the id of the layer most of the text stands in, usually the one at position 0.
        - axis: what depth means here, in two or three words. behind and front: what lies in each direction, in a few words.

        \(outline)
        """
    }

    static func passagePrompt(proposal: DepthAnalysisResult.Proposal, summary: String, section: String,
                              passage: [DepthAnalysisElement]) -> String {
        let layers = proposal.layers.sorted { $0.position < $1.position }.map { layer in
            "- \(layer.id): \(layer.label) — \(layer.detail) (position \(layer.position))"
        }.joined(separator: "\n")
        let numbered = passage.enumerated().map { index, element in
            "[\(index + 1)]\(element.headingLevel == nil ? "" : " (heading)") \(element.text)"
        }.joined(separator: "\n")
        return """
        You are placing the passages of a text in depth for a spatial reader. Depth here means: \(proposal.axisName). Behind the page: \(proposal.behind). In front of it: \(proposal.front).

        Layers:
        \(layers)
        Default layer: \(proposal.defaultLayer). Every passage you do not list stays in it.

        Where the text stood before these passages: \(summary.isEmpty ? "this is the beginning." : summary)
        \(section.isEmpty ? "" : "Section: \(section)\n")
        Passages:
        \(numbered)

        Answer with JSON only, in exactly this shape:
        {"summary":"","passages":[{"n":1,"layer":"","note":"","splits":[{"at":"","layer":""}]}]}

        Rules:
        - List only passages that are not wholly in the default layer. Use an empty list when every passage is.
        - n: the passage's number. layer: the id of the layer the passage begins in.
        - Judge by where what the passage tells stands on the axis, not by when it is told: someone recounting the past is in a past layer; a prophecy or a promise of what is to come is in front.
        - splits: only when the passage changes layer part way through. at: four to eight words copied exactly from the passage where the new layer begins. Otherwise [].
        - note: a few words on why, for example "Nestor recalls the fall of Troy".
        - summary: one or two sentences on where the text stands at the end of these passages — who is speaking or telling, and when — for the passages that follow.
        """
    }

    // MARK: - Reading answers

    /// The layers asked for, made sound: ids unique, positions in −1…1,
    /// one layer on the plane, colours by depth.
    static func proposal(from answer: String) -> DepthAnalysisResult.Proposal? {
        guard let json = jsonObject(in: answer) else { return nil }
        let axis = text(json["axis"])
        let plane = DepthAnalysisResult.Layer(id: "text", label: "The text", detail: "The text as written",
                                              position: 0, color: "")
        if axis.lowercased() == "none" {
            return .init(axisName: "None", behind: "", front: "", layers: [colored([plane])[0]], defaultLayer: "text")
        }
        var layers: [DepthAnalysisResult.Layer] = []
        var seen = Set<String>()
        for item in (json["layers"] as? [[String: Any]] ?? []).prefix(9) {
            var id = slug(text(item["id"]).isEmpty ? text(item["label"]) : text(item["id"]))
            guard !id.isEmpty else { continue }
            while seen.contains(id) { id += "2" }
            seen.insert(id)
            let position = (item["position"] as? NSNumber)?.doubleValue ?? Double(text(item["position"])) ?? 0
            layers.append(.init(id: id, label: text(item["label"]).isEmpty ? id.capitalized : text(item["label"]),
                                detail: text(item["detail"]), position: min(max(position, -1), 1), color: ""))
        }
        guard !layers.isEmpty else { return nil }
        // Exactly one on the plane: the nearest to it, or one added.
        if let nearest = layers.indices.min(by: { abs(layers[$0].position) < abs(layers[$1].position) }),
           abs(layers[nearest].position) < 0.05 {
            for index in layers.indices where index != nearest && layers[index].position == 0 {
                layers[index].position = 0.05
            }
            layers[nearest].position = 0
        } else {
            layers.append(plane)
        }
        let planeID = layers.first { $0.position == 0 }?.id ?? "text"
        let named = slug(text(json["default"]))
        return .init(axisName: text(json["axis"]).isEmpty ? "Depth" : text(json["axis"]),
                     behind: text(json["behind"]), front: text(json["front"]),
                     layers: colored(layers), defaultLayer: seen.contains(named) ? named : planeID)
    }

    /// One passage's answer, checked against its text.
    static func passageAnswer(from answer: String, passage: [DepthAnalysisElement],
                              proposal: DepthAnalysisResult.Proposal) -> DepthAnalysisResult.PassageAnswer? {
        guard let json = jsonObject(in: answer) else { return nil }
        let ids = Set(proposal.layers.map(\.id))
        var assignments: [DepthAnalysisResult.Assignment] = []
        var placed = Set<Int>()
        var proposed = 0
        var dropped = 0
        for item in json["passages"] as? [[String: Any]] ?? [] {
            let number = (item["n"] as? NSNumber)?.intValue ?? Int(text(item["n"])) ?? 0
            let layer = slug(text(item["layer"]))
            proposed += 1
            guard (1...passage.count).contains(number), ids.contains(layer), !placed.contains(number) else {
                dropped += 1
                continue
            }
            let element = passage[number - 1]
            // Each split where its words are, in order; the rest dropped.
            var splits: [DepthAnalysisResult.Split] = []
            var from = element.text.startIndex
            for split in item["splits"] as? [[String: Any]] ?? [] {
                let splitLayer = slug(text(split["layer"]))
                let phrase = text(split["at"])
                proposed += 1
                guard ids.contains(splitLayer), !phrase.isEmpty,
                      let range = element.text.range(of: phrase, range: from..<element.text.endIndex)
                        ?? element.text.range(of: phrase, options: [.caseInsensitive, .diacriticInsensitive],
                                              range: from..<element.text.endIndex) else {
                    dropped += 1
                    continue
                }
                splits.append(.init(at: String(element.text[range]), layer: splitLayer))
                from = range.lowerBound
            }
            // Wholly in the default layer: nothing to say.
            if layer == proposal.defaultLayer && splits.allSatisfy({ $0.layer == layer }) { continue }
            placed.insert(number)
            assignments.append(.init(ref: element.ref, address: element.address, layer: layer, splits: splits,
                                     note: text(item["note"]), excerpt: String(element.text.prefix(140))))
        }
        return .init(summary: text(json["summary"]), assignments: assignments, proposed: proposed, dropped: dropped)
    }

    /// The JSON object in an answer: past any <think> block, code fence or
    /// preamble, from the first "{" to the last "}"; trailing commas forgiven.
    static func jsonObject(in answer: String) -> [String: Any]? {
        let cleaned = answer.replacingOccurrences(of: #"(?s)<think>.*?</think>"#, with: "", options: .regularExpression)
        guard let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}"), start < end else { return nil }
        let body = String(cleaned[start...end])
        if let data = body.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        let relaxed = body.replacingOccurrences(of: #",\s*([}\]])"#, with: "$1", options: .regularExpression)
        guard let data = relaxed.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    // MARK: - Small things

    /// Colours by depth: cool and violet far behind, warm nearer, the
    /// plane pale, green and gold in front.
    static func colored(_ layers: [DepthAnalysisResult.Layer]) -> [DepthAnalysisResult.Layer] {
        let behind = ["#9B8CFF", "#5FB3FF", "#FF6B45", "#F2B237", "#3FD0B0", "#B7C4D6", "#FF7AC8"]
        let front = ["#C6F26B", "#FFD36B", "#7AE0FF"]
        let back = layers.filter { $0.position < 0 }.sorted { $0.position < $1.position }.map(\.id)
        let ahead = layers.filter { $0.position > 0 }.sorted { $0.position < $1.position }.map(\.id)
        return layers.map { layer in
            var layer = layer
            if let index = back.firstIndex(of: layer.id) {
                layer.color = behind[index % behind.count]
            } else if let index = ahead.firstIndex(of: layer.id) {
                layer.color = front[index % front.count]
            } else {
                layer.color = "#ECE8DF"
            }
            return layer
        }
    }

    static func slug(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return String(folded.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
            .map(Character.init).prefix(24))
    }

    static func text(_ value: Any?) -> String {
        (value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}
