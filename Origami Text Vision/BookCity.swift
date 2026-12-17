//
//  BookCity.swift
//  Origami Text Vision
//
//  One book as an Information City (14 Dec 2026, Frode: "information cities
//  based on single EPUBs (later also journals)"). Its articles stand as
//  buildings — a bound volume's works as its binding lists them, else its
//  chapters by their top level of headings — in districts by Part (or the
//  opening, the articles and the appendices). The works it cites stand round
//  them in a quarter of their own, by decade when there are many, each a low
//  building; a work several articles cite rises into a landmark. The links
//  are the citations, and the jumps between the book's own articles.
//
//  The reader can arrange the city by hand and save it, or copy it for
//  Author's Export ▸ Information City…, which writes it into the EPUB as a
//  map view's `diagram.informationCity` (CityLayout) — so the book's city
//  opens as its author laid it out.
//

import Foundation
import simd

/// One book's facts for its city, gathered on the main actor.
nonisolated struct BookCityInput: Sendable {
    let bookID: String
    let title: String
    let year: Int?
    let doc: LiquidDoc
    let bound: BoundVolume?
    /// The paragraphs the reader has highlighted or noted, in the book or
    /// any of its articles.
    let annotated: Set<String>
}

nonisolated enum BookCity {
    /// A piece of the book that stands as a building.
    private struct Piece {
        let key: String
        let title: String
        let authors: [String]
        let district: String
        let body: [LiquidDoc.Paragraph]
        var cites: Set<String>
        let openID: String
        let kind: String
        let colors: [String]
        let abstract: String?
    }

    /// A cited work, once however many references name it.
    private struct Work {
        let key: String
        let title: String
        let authors: [String]
        let year: Int?
        let doi: String?
        var citedBy: Set<Int> = []
    }

    static let citedDistrict = "Cited Works"

    static func build(_ input: BookCityInput) -> CityData {
        var pieces = input.bound.map { articlePieces($0, input: input) } ?? chapterPieces(input)
        if pieces.isEmpty { pieces = chapterPieces(input) }

        // Each piece's citations, by the tokens in its pages.
        for k in pieces.indices {
            for paragraph in pieces[k].body {
                pieces[k].cites.formUnion(Transpoint.citationKeys(in: paragraph.text))
            }
        }

        // The cited works, one per work however many references name it.
        var works: [Work] = []
        var workOfKey: [String: Int] = [:]
        var workOfReference: [String: Int] = [:]
        for reference in input.doc.references {
            let bib = BibTeXRecord.records(in: reference.bibtex).first
            let title = bib.map(\.title).flatMap { $0.isEmpty ? nil : $0 }
                ?? reference.citedAs ?? reference.id
            let doi = CorpusRelations.doi(in: bib?.fields["doi"])
            let key = "work:" + (CorpusRelations.workKey(doi: doi, url: bib?.fields["url"], title: title)
                                 ?? "ref:" + reference.id)
            if let known = workOfKey[key] {
                workOfReference[reference.id] = known
                continue
            }
            let authors = (bib?.displayAuthors ?? "").components(separatedBy: ", ").filter { !$0.isEmpty }
            workOfKey[key] = works.count
            workOfReference[reference.id] = works.count
            works.append(Work(key: key, title: title, authors: authors,
                              year: bib.flatMap { Int($0.year.prefix(4)) }, doi: doi))
        }
        for (k, piece) in pieces.enumerated() {
            for id in piece.cites { if let w = workOfReference[id] { works[w].citedBy.insert(k) } }
        }
        // Only what the pages cite, when they cite anything at all.
        if works.contains(where: { !$0.citedBy.isEmpty }) {
            works = works.filter { !$0.citedBy.isEmpty }
        }

        // Jumps from one of the book's articles to another.
        var pieceOfParagraph: [String: Int] = [:]
        for (k, piece) in pieces.enumerated() {
            for paragraph in piece.body { pieceOfParagraph[paragraph.id] = k }
        }
        var jumps = [Set<Int>](repeating: [], count: pieces.count)
        let jump = /\(origami-jump:([^)\s]+)\)/
        for (k, piece) in pieces.enumerated() {
            for paragraph in piece.body where paragraph.text.contains("origami-jump:") {
                for match in paragraph.text.matches(of: jump) {
                    if let target = pieceOfParagraph[String(match.1)], target != k { jumps[k].insert(target) }
                }
            }
        }
        var jumpedFrom = [Set<Int>](repeating: [], count: pieces.count)
        for (k, targets) in jumps.enumerated() { for target in targets { jumpedFrom[target].insert(k) } }

        // Districts: many cited works stand by decade.
        let dated = works.filter { $0.year != nil }.count
        let byDecade = works.count > 40 && dated * 2 > works.count
        func workDistrict(_ work: Work) -> String {
            guard byDecade else { return citedDistrict }
            guard let year = work.year else { return "Cited \u{00B7} Undated" }
            return "Cited \u{00B7} \(year / 10 * 10)s"
        }

        var books: [CityBook] = []
        var order: [String] = []
        let workBase = pieces.count
        for (k, piece) in pieces.enumerated() {
            let lead = piece.body.first.map { $0.heading != nil } ?? false
            let (words, storeys, lit) = CityData.measure(Array(piece.body.dropFirst(lead ? 1 : 0)),
                                                         annotated: input.annotated)
            let citing = works.indices.filter { works[$0].citedBy.contains(k) }.map { workBase + $0 }
            var book = CityBook(
                id: piece.key, title: piece.title, author: piece.authors.first ?? "",
                authors: piece.authors, year: input.year, district: piece.district,
                words: words, storeys: storeys, litStoreys: lit, roofColors: piece.colors,
                house: false, pinned: false, toRead: false, inDegree: jumpedFrom[k].count)
            book.linksTo = (jumps[k].sorted() + citing)
            book.linkedFrom = jumpedFrom[k].sorted()
            book.kind = piece.kind
            book.heldID = piece.openID
            book.abstract = piece.abstract
            books.append(book)
            order.append(String(format: "a%06d", k))
        }
        for work in works {
            var book = CityBook(
                id: work.key, title: work.title, author: work.authors.first ?? "",
                authors: work.authors, year: work.year, district: workDistrict(work),
                words: 0, storeys: 1, litStoreys: [], roofColors: [],
                house: false, pinned: false, toRead: false, inDegree: work.citedBy.count)
            book.linkedFrom = work.citedBy.sorted()
            book.kind = "Cited work"
            book.doi = work.doi
            book.side = 0.013
            books.append(book)
            order.append("w" + (work.year.map { String(format: "%04d", $0) } ?? "9999") + work.title)
        }

        // The book's own districts in reading order at the middle, its
        // cited works round them, oldest decade first.
        var districtOrder: [String] = []
        for piece in pieces where !districtOrder.contains(piece.district) { districtOrder.append(piece.district) }
        districtOrder += Set(books[workBase...].map(\.district)).sorted()
        return CityData.assemble(books, order: order, districtOrder: districtOrder)
    }

    /// A bound volume's pieces as its binding lists them: a Part's title
    /// page names the district of the works after it.
    private static func articlePieces(_ bound: BoundVolume, input: BookCityInput) -> [Piece] {
        var part: String?
        var pieces: [Piece] = []
        for article in bound.articles {
            if article.kind == .part {
                part = article.title
                continue
            }
            let district: String = switch article.zone {
            case .opening: "Opening"
            case .appendices: "Appendices & Records"
            case .articles: part ?? "Articles"
            }
            let doc = bound.document(for: article, in: input.doc)
            pieces.append(Piece(
                key: "article:" + article.id, title: article.title, authors: article.authors,
                district: district, body: doc.body ?? [], cites: Set(article.references),
                openID: BoundVolume.articleDocID(volume: input.bookID, article: article.id),
                kind: article.kind.title, colors: article.coverColors, abstract: article.abstract))
        }
        return pieces
    }

    /// A book without a binding: a building per chapter (its top level of
    /// headings), districts by Part; the pages before the first chapter
    /// stand as its opening.
    private static func chapterPieces(_ input: BookCityInput) -> [Piece] {
        let body = input.doc.body ?? []
        let level = body.compactMap(\.heading).filter { $0 > 0 }.min()
        var pieces: [Piece] = []
        var part: String?
        var title: String?
        var district = "Opening"
        var gathered: [LiquidDoc.Paragraph] = []
        var used: [String: Int] = [:]
        func close() {
            guard !gathered.isEmpty else { return }
            let name = title ?? (pieces.isEmpty ? "Opening" : input.title)
            var key = "section:" + fold(name)
            used[key, default: 0] += 1
            if let count = used[key], count > 1 { key += "#\(count)" }
            pieces.append(Piece(key: key, title: name, authors: [], district: district,
                                body: gathered, cites: [], openID: input.bookID,
                                kind: title == nil ? "Opening" : "Chapter", colors: [], abstract: nil))
            gathered = []
        }
        for paragraph in body {
            if paragraph.heading == 0 {
                close()
                part = plain(paragraph.text)
                title = nil
                district = part ?? "Chapters"
                continue
            }
            if let level, paragraph.heading == level {
                close()
                title = plain(paragraph.text)
                district = part ?? "Chapters"
            }
            gathered.append(paragraph)
        }
        close()
        return pieces
    }

    private static func plain(_ text: String) -> String {
        text.drop { $0 == "#" || $0 == " " }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A title folded for matching: lowercased letters and digits only.
    static func fold(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }
}

// MARK: - Layouts

extension CityData {
    /// The city with the districts and buildings a layout names stood
    /// where it put them; a district's other buildings move with it, and
    /// whatever it does not name stays where the city laid it.
    nonisolated func applying(_ layout: CityLayout) -> CityData {
        var plan = self.plan
        let districtsByName = Dictionary(layout.districts.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for d in plan.districts.indices {
            guard let placed = districtsByName[plan.districts[d].name] else { continue }
            let target = SIMD2<Float>(Float(placed.x), Float(placed.z))
            let delta = target - plan.districts[d].centre
            plan.districts[d].centre = target
            for i in books.indices where books[i].district == plan.districts[d].name { plan.places[i] += delta }
        }
        let byKey = Dictionary(layout.buildings.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let byTitle = Dictionary(layout.buildings.compactMap { building in
            building.title.map { (BookCity.fold($0), building) }
        }, uniquingKeysWith: { first, _ in first })
        for i in books.indices {
            guard let placed = byKey[books[i].id] ?? byTitle[BookCity.fold(books[i].title)] else { continue }
            plan.places[i] = SIMD2<Float>(Float(placed.x), Float(placed.z))
        }
        // The extent the city now reaches, for fitting it to its volume.
        var extent: Float = 0.15
        for district in plan.districts {
            extent = max(extent, abs(district.centre.x) + district.radius, abs(district.centre.y) + district.radius + 0.03)
        }
        for (i, place) in plan.places.enumerated() {
            extent = max(extent, abs(place.x) + plan.sides[i], abs(place.y) + plan.sides[i])
        }
        plan.extent = extent
        var city = CityData(books: books, plan: plan)
        city.turn = Float(layout.turn)
        city.zoom = Float(layout.zoom)
        return city
    }

    /// Where everything stands now, as a layout to save or copy.
    nonisolated func layout(book: CityLayout.Book?, turn: Float, zoom: Float) -> CityLayout {
        func round(_ value: Float) -> Double { (Double(value) * 10000).rounded() / 10000 }
        return CityLayout(
            book: book,
            turn: round(turn), zoom: round(zoom),
            saved: Date().ISO8601Format(),
            districts: plan.districts.map { .init(name: $0.name, x: round($0.centre.x), z: round($0.centre.y)) },
            buildings: books.indices.map { i in
                .init(key: books[i].id, title: books[i].title,
                      x: round(plan.places[i].x), z: round(plan.places[i].y))
            })
    }
}
