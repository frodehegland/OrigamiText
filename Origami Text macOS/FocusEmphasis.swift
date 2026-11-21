//
//  FocusEmphasis.swift
//  Origami Text
//
//  Focus ▸ Emphasis (21 Nov 2026, Frode): every word in the text's own
//  colour except the very ordinary ones (and, or, the, of…), which read
//  softer, and each sentence's key words bold — display only, on this
//  Mac, with no model to ask. (The key sentence is still found, but no
//  longer shown: softening the rest of its paragraph was taken back.)
//
//  The logic, from the extractive-summary literature:
//  - The key sentence is chosen as MEAD and LexRank choose: a sentence's
//    closeness to the paragraph's centroid (Apple's on-device sentence
//    embedding, when the language has one), its overlap in rare words with
//    the paragraph's other sentences (degree centrality, which LexRank
//    found as good as the full graph), and Baxendale's position prior —
//    the first sentence of a paragraph is most often its topic sentence.
//  - Key words are the sentence's content words (nouns, verbs, adjectives
//    and names, by NLTagger) ranked by how rare they are in this book —
//    inverse document frequency over its paragraphs, as YAKE and tf-idf
//    rank — names a little higher, and only words rare enough to carry
//    weight (idf at least 0.55 of the rarest's); none in a sentence under
//    eight words, one in most, two from 25 words.
//
//  Tens of milliseconds a paragraph in a debug build (the embedding is
//  most of it), so the reading never waits: paragraphs are analysed off the main
//  thread, one queue in order, and each page redraws as its marks land.
//

import AppKit
import NaturalLanguage
import Observation

@MainActor
@Observable
final class FocusEmphasis {
    static let shared = FocusEmphasis()

    /// What one paragraph's text emphasises: its key sentence (nil for a
    /// paragraph of one sentence — there is nothing to tell apart) and
    /// its key words, as ranges in that text.
    nonisolated struct Marks: Sendable {
        let keySentence: NSRange?
        let keyWords: [NSRange]
        /// The very ordinary words — and, or, the, of, is — which read a
        /// little softer than everything else.
        var ordinaryWords: [NSRange] = []
        static let none = Marks(keySentence: nil, keyWords: [])
    }

    /// Rises each time marks land, so the pages showing them redraw.
    private(set) var stamp = 0

    @ObservationIgnored private var docID: String?
    @ObservationIgnored private var analyser: Analyser?
    @ObservationIgnored private var marks: [String: Marks] = [:]
    @ObservationIgnored private var waiting: [String] = []
    @ObservationIgnored private var queued: Set<String> = []
    @ObservationIgnored private var worker: Task<Void, Never>?

    /// The book this emphasis reads by — its word rarities and language,
    /// worked out once per book.
    @discardableResult
    func prepared(for doc: LiquidDoc) -> FocusEmphasis {
        guard docID != doc.id else { return self }
        docID = doc.id
        marks = [:]
        waiting = []
        queued = []
        worker?.cancel()
        worker = nil
        analyser = Analyser(body: doc.body ?? [])
        return self
    }

    /// The marks for a paragraph's text as the reader shows it — none yet
    /// the first time it is asked, while it is analysed; the page redraws
    /// with them as they land.
    func marks(for text: String) -> Marks {
        if let known = marks[text] { return known }
        if queued.insert(text).inserted {
            waiting.append(text)
            startWorker()
        }
        return .none
    }

    private func startWorker() {
        guard worker == nil, let analyser else { return }
        worker = Task { [weak self] in
            while let self, !Task.isCancelled, !self.waiting.isEmpty {
                // A page's worth at a time, the paragraphs asked for first.
                let batch = Array(self.waiting.prefix(12))
                self.waiting.removeFirst(batch.count)
                let found = await Task.detached(priority: .userInitiated) {
                    analyser.analyse(batch)
                }.value
                guard !Task.isCancelled else { return }
                for (text, mark) in zip(batch, found) { self.marks[text] = mark }
                if self.marks.count > 4000 { self.marks = [:]; self.queued = [] }
                self.stamp += 1
            }
            self?.worker = nil
        }
    }

    /// The analysis itself: plain values, so it runs off the main thread;
    /// its NaturalLanguage objects are made in the run that uses them,
    /// never shared between threads.
    nonisolated struct Analyser: Sendable {
        let idf: [String: Double]
        let unknownIDF: Double
        /// The rarity a word needs to be a key word.
        let keyRarity: Double
        let language: NLLanguage

        init(body: [LiquidDoc.Paragraph]) {
            var frequency: [String: Int] = [:]
            var sampled = ""
            for paragraph in body where paragraph.heading == nil {
                for word in Set(Self.plainWords(paragraph.text)) { frequency[word, default: 0] += 1 }
                if sampled.count < 4000 { sampled += paragraph.text + " " }
            }
            let count = Double(max(body.count, 1))
            idf = frequency.mapValues { log(count / Double(1 + $0)) }
            unknownIDF = log(count)
            keyRarity = unknownIDF * 0.55
            language = NLLanguageRecognizer.dominantLanguage(for: sampled) ?? .english
        }

        func analyse(_ texts: [String]) -> [Marks] {
            let embedding = NLEmbedding.sentenceEmbedding(for: language)
            let tagger = NLTagger(tagSchemes: [.lexicalClass, .nameType])
            return texts.map { analyse($0, embedding: embedding, tagger: tagger) }
        }

        private struct Token {
            let range: NSRange
            let word: String
            let weight: Double
        }

        private func analyse(_ text: String, embedding: NLEmbedding?, tagger: NLTagger) -> Marks {
            let ns = text as NSString
            let sentences = FocusFadeText.sentenceRanges(in: ns).map { trimmed($0, in: ns) }
                .filter { $0.length > 0 }
            guard !sentences.isEmpty else { return .none }
            let tokens = contentWords(in: text, tagger: tagger)
            let ordinary = ordinaryWords(in: text, tagger: tagger)
            let bySentence = sentences.map { sentence in
                tokens.filter { NSLocationInRange($0.range.location, sentence) }
            }

            // Key words: the sentence's rarest content words, rare enough
            // to carry weight — none in a short sentence (it reads whole
            // at a glance), one in most, two in a long one; never the same
            // word twice.
            var keyWords: [NSRange] = []
            for (index, sentence) in sentences.enumerated() {
                let words = ns.substring(with: sentence).split(whereSeparator: \.isWhitespace).count
                let wanted = words >= 25 ? 2 : (words >= 8 ? 1 : 0)
                var seen = Set<String>()
                let ranked = bySentence[index].filter { $0.weight >= keyRarity }.sorted { $0.weight > $1.weight }
                for token in ranked where seen.count < wanted && seen.insert(token.word).inserted {
                    keyWords.append(token.range)
                }
            }

            guard sentences.count > 1 else {
                return Marks(keySentence: nil, keyWords: keyWords, ordinaryWords: ordinary)
            }

            // Key sentence: centroid closeness, shared rare words, position.
            let overlap: [Double] = bySentence.enumerated().map { index, own in
                let others = Set(bySentence.enumerated().filter { $0.offset != index }
                    .flatMap { $0.element.map(\.word) })
                let shared = Set(own.map(\.word)).filter { others.contains($0) }
                return shared.reduce(0) { $0 + (idf[$1] ?? unknownIDF) }
            }
            let centroid = centroidCloseness(sentences.map { ns.substring(with: $0) }, embedding: embedding)
            let position: [Double] = sentences.indices.map { index in
                index == 0 ? 1 : (index == sentences.count - 1 ? 0.4 : 0)
            }
            let scores = zip(zip(normalised(centroid), normalised(overlap)), position).map { pair, place in
                0.45 * pair.0 + 0.35 * pair.1 + 0.2 * place
            }
            let best = scores.indices.max { scores[$0] < scores[$1] } ?? 0
            return Marks(keySentence: sentences[best], keyWords: keyWords, ordinaryWords: ordinary)
        }

        /// The words that only hold a sentence together: determiners,
        /// conjunctions, prepositions, pronouns and particles by NLTagger,
        /// and the commonest verbs of being and having.
        private func ordinaryWords(in text: String, tagger: NLTagger) -> [NSRange] {
            var ranges: [NSRange] = []
            let classes: Set<NLTag> = [.determiner, .conjunction, .preposition, .pronoun, .particle]
            tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass,
                                 options: [.omitWhitespace, .omitPunctuation, .omitOther]) { tag, range in
                let word = text[range].lowercased()
                if let tag, classes.contains(tag) || Self.auxiliaries.contains(word) {
                    ranges.append(NSRange(range, in: text))
                }
                return true
            }
            return ranges
        }

        private static let auxiliaries: Set<String> = [
            "is", "are", "was", "were", "be", "been", "being", "am", "has", "have", "had",
            "do", "does", "did", "will", "would", "shall", "should", "can", "could", "may", "might",
        ]

        /// Each sentence's closeness to the paragraph's mean, by the
        /// on-device sentence embedding; all equal (no say) without one.
        private func centroidCloseness(_ sentences: [String], embedding: NLEmbedding?) -> [Double] {
            guard let embedding else { return sentences.map { _ in 0 } }
            let vectors = sentences.compactMap { embedding.vector(for: $0) }
            guard vectors.count == sentences.count, let width = vectors.first?.count, width > 0 else {
                return sentences.map { _ in 0 }
            }
            var mean = [Double](repeating: 0, count: width)
            for vector in vectors { for i in 0..<width { mean[i] += vector[i] } }
            return vectors.map { cosine($0, mean) }
        }

        private func cosine(_ a: [Double], _ b: [Double]) -> Double {
            var dot = 0.0, na = 0.0, nb = 0.0
            for i in 0..<min(a.count, b.count) {
                dot += a[i] * b[i]
                na += a[i] * a[i]
                nb += b[i] * b[i]
            }
            return na > 0 && nb > 0 ? dot / (na.squareRoot() * nb.squareRoot()) : 0
        }

        private func normalised(_ values: [Double]) -> [Double] {
            guard let low = values.min(), let high = values.max(), high > low else {
                return values.map { _ in 0 }
            }
            return values.map { ($0 - low) / (high - low) }
        }

        /// Nouns, verbs, adjectives and names, three letters or more, no
        /// digits (note and figure ids), not among the commonest words,
        /// each weighed by its rarity in the book.
        private func contentWords(in text: String, tagger: NLTagger) -> [Token] {
            tagger.string = text
            tagger.setLanguage(language, range: text.startIndex..<text.endIndex)
            var tokens: [Token] = []
            let options: NLTagger.Options = [.omitWhitespace, .omitPunctuation, .omitOther, .joinNames]
            tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word,
                                 scheme: .nameType, options: options) { nameTag, range in
                let raw = String(text[range])
                let word = raw.lowercased()
                let isName = nameTag == .personalName || nameTag == .placeName || nameTag == .organizationName
                let lexical = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lexicalClass).0
                let content = lexical == .noun || lexical == .verb || lexical == .adjective
                // A contraction's tail ('ve, 're) is no word of its own.
                let letters = Self.plainWords(raw)
                guard isName || content, !letters.isEmpty, !Self.commonWords.contains(word),
                      !word.contains(where: \.isNumber),
                      let rarity = letters.map({ idf[$0] ?? unknownIDF }).max() else { return true }
                // The word alone, any punctuation the tagger kept left off.
                var span = NSRange(range, in: text)
                let ns = text as NSString
                while span.length > 0, let last = UnicodeScalar(ns.character(at: NSMaxRange(span) - 1)),
                      !CharacterSet.alphanumerics.contains(last) { span.length -= 1 }
                tokens.append(Token(range: span, word: word, weight: rarity + (isName ? 0.5 : 0)))
                return true
            }
            return tokens
        }

        private func trimmed(_ range: NSRange, in text: NSString) -> NSRange {
            var start = range.location, end = NSMaxRange(range)
            let space = CharacterSet.whitespacesAndNewlines
            while start < end, let s = UnicodeScalar(text.character(at: start)), space.contains(s) { start += 1 }
            while end > start, let s = UnicodeScalar(text.character(at: end - 1)), space.contains(s) { end -= 1 }
            return NSRange(location: start, length: end - start)
        }

        /// Lowercased runs of letters — the units rarity is counted in.
        private static func plainWords(_ text: String) -> [String] {
            text.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count >= 3 }
        }

        /// Words too common to carry a sentence, whatever their rarity here.
        private static let commonWords: Set<String> = [
            "the", "and", "for", "are", "but", "not", "you", "all", "any", "can", "had", "her", "was",
            "one", "our", "out", "has", "have", "him", "his", "how", "its", "may", "new", "now", "see",
            "two", "who", "did", "get", "got", "let", "say", "she", "too", "use", "way", "with", "this",
            "that", "from", "they", "will", "would", "there", "their", "what", "about", "which", "when",
            "make", "like", "time", "just", "know", "take", "into", "year", "your", "some", "could",
            "them", "than", "then", "look", "only", "come", "over", "think", "also", "back", "after",
            "work", "first", "well", "even", "want", "because", "these", "give", "most", "been", "were",
            "being", "said", "does", "made", "such", "very", "much", "many", "more", "other", "thing",
            "things", "going", "really", "should", "might", "must", "here", "where", "while", "each",
        ]
    }
}
