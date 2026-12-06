//
//  PlaceFinder.swift
//  Origami Text Vision
//
//  Places (5 Dec 2026, Frode: "I'd really like an analysis of body text to
//  extract locations"). A reading's body text read for the places it names
//  — Apple's on-device tagger (NLTagger, nameType), no model and no network
//  — each name counted with the paragraphs it is in, then found on the
//  Earth: a country by CubeFlags' names and aliases, a continent or sea,
//  a city or region from the bundled gazetteer (Globe/origami-gazetteer.json,
//  Natural Earth, Interatlas's cities and GeoNames' 34,000 towns of 15,000
//  people or more — CC BY 4.0 — built by tools/make-gazetteer.py);
//  only names still unfound are looked up with Apple Maps, the most
//  mentioned first, at most `lookupLimit` a reading, each answer kept so no
//  name is ever asked twice. The document's metadata is read too — its
//  affiliations and where it was written. The places stand as a table —
//  Place, Latitude, Longitude, Mentions, Kind, Certainty, Found In,
//  Paragraphs — opened as a data
//  cube in its Globe shape, so everything the Globe does (colour, size,
//  Open Interatlas) serves it.
//
//  A name stands only on evidence (`evidenced`): the tagger alone is noisy.
//  Certainty says how each was placed: Sure (one place of that name), Guessed
//  (the gazetteer knows another place of that name far away — the larger
//  or the country is taken), Looked Up (Apple Maps' first answer). Shown,
//  never hidden: the reader can colour by it.
//

#if os(visionOS)
import Foundation
import NaturalLanguage
import MapKit

nonisolated enum PlaceFinder {

    /// A place named in the text, and where it is.
    struct Place: Sendable {
        var name: String
        var mentions: Int
        var paragraphs: [String]
        /// Mentions just after in, at, from, near… — the text using it as
        /// a place, not only the tagger saying so.
        var locative = 0
        /// How often the same word stands in a person's name in this text.
        var asPerson = 0
        var lat: Double?
        var lon: Double?
        var kind = ""
        var certainty = ""
        /// Where in the document it was named: Text, Affiliation, Written At.
        var foundIn: [String] = []
    }

    /// The paragraph ids that stand for the document's metadata — a place
    /// found only there has no passage to turn to.
    static let metadataPrefix = "metadata:"

    /// At most this many names looked up with Apple Maps for one reading.
    static let lookupLimit = 40

    // MARK: Reading the text

    /// The words before a name that say it is a place.
    static let locatives: Set<String> = ["in", "at", "from", "near", "outside", "throughout", "across",
                                         "around", "inside", "between", "toward", "towards"]

    /// Every place name the tagger finds, by its folded form: the name as
    /// first written, how often, in which paragraphs, how often after a
    /// locative word — and how often the same words name a person.
    ///
    /// Read against The Future of Text Vol 1 (5 Dec 2026): the tagger alone
    /// called 352 names places, "Hegland" 176 times, with AI, PARC, David
    /// and Chinese among them — hence `evidenced`.
    static func names(in paragraphs: [(id: String, text: String)]) -> [Place] {
        var found: [String: Place] = [:]
        var order: [String] = []
        var persons: [String: Int] = [:]
        let tagger = NLTagger(tagSchemes: [.nameType])
        for paragraph in paragraphs where !paragraph.text.isEmpty {
            let text = paragraph.text
            tagger.string = text
            var previous = ""
            tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
                                 options: [.omitPunctuation, .omitWhitespace, .joinNames]) { tag, range in
                let word = String(text[range])
                defer { previous = word.lowercased() }
                if tag == .personalName {
                    persons[fold(word), default: 0] += 1
                    for part in word.split(separator: " ") where part.count > 1 { persons[fold(String(part)), default: 0] += 1 }
                    return true
                }
                guard tag == .placeName else { return true }
                let name = clean(word)
                guard name.count > 1 else { return true }
                let key = fold(name)
                if found[key] == nil {
                    found[key] = Place(name: name, mentions: 0, paragraphs: [])
                    order.append(key)
                }
                found[key]?.mentions += 1
                let source = paragraph.id.hasPrefix(metadataPrefix)
                    ? String(paragraph.id.dropFirst(metadataPrefix.count)) : "Text"
                if found[key]?.foundIn.contains(source) == false { found[key]?.foundIn.append(source) }
                // Its everyday spelling, not a heading's capitals.
                if let shown = found[key]?.name, shown.count > 5, shown == shown.uppercased(), name != name.uppercased() {
                    found[key]?.name = name
                }
                if locatives.contains(previous) { found[key]?.locative += 1 }
                if found[key]?.paragraphs.last != paragraph.id { found[key]?.paragraphs.append(paragraph.id) }
                return true
            }
        }
        return order.compactMap { key in
            guard var place = found[key] else { return nil }
            place.asPerson = persons[key] ?? 0
            return place
        }
    }

    /// Not on the Earth's surface, or not one place.
    static let notOnTheMap: Set<String> = ["earth", "moon", "mars", "sun", "world", "internet", "web", "heaven",
                                           "hell", "space", "cyberspace", "metaverse", "west", "east", "north", "south"]
    /// The peoples and tongues the tagger takes for places.
    static let peoples: Set<String> = ["french", "greek", "dutch", "swiss", "thai", "irish", "welsh", "scottish",
                                       "english", "british", "spanish", "polish", "danish", "swedish", "finnish",
                                       "turkish", "chinese", "japanese", "korean", "russian", "german", "italian",
                                       "american", "canadian", "indian", "arab", "arabic", "latin", "hebrew",
                                       "persian", "norwegian", "european", "african", "asian", "roman", "western"]

    /// Whether a name the tagger called a place reads as one in this text.
    /// A country always does; nothing on `notOnTheMap` or among `peoples`;
    /// no short acronym (AI, PARC, URI); no name the text gives a person
    /// more often than it puts after in, at or from.
    static func evidenced(_ place: Place, isCountry: Bool) -> Bool {
        let key = fold(place.name)
        if isCountry { return true }
        if notOnTheMap.contains(key) || peoples.contains(key) { return false }
        if place.name == place.name.uppercased(), place.name.count <= 5 { return false }
        // Acronyms in the plural: PDFs, URLs.
        if !place.name.contains(" "), place.name.filter(\.isUppercase).count >= 2, place.name.hasSuffix("s") { return false }
        if !place.name.contains(" "), ["ese", "ian", "ish"].contains(where: { key.hasSuffix($0) }), gazetteer.places[key] == nil {
            return false
        }
        if place.asPerson > 0, place.asPerson >= place.mentions - place.locative { return false }
        // Every word a capital: "textspan Bar" and "PDFs" are not places.
        let words = place.name.split(separator: " ")
        if words.contains(where: { !($0.first?.isUppercase ?? false) && !["of", "de", "la", "le", "upon", "on", "the", "del", "da"].contains($0.lowercased()) }) {
            return false
        }
        return true
    }

    /// A name as it should be looked for: no possessive, no leading "the",
    /// single spaces.
    static func clean(_ name: String) -> String {
        var name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for suffix in ["\u{2019}s", "'s"] where name.hasSuffix(suffix) { name.removeLast(suffix.count) }
        if name.lowercased().hasPrefix("the ") { name.removeFirst(4) }
        return name.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
    }

    static func fold(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    // MARK: The gazetteer

    struct Gazetteer: Sendable {
        var countries: [String: (lat: Double, lon: Double)] = [:]
        var areas: [String: (lat: Double, lon: Double)] = [:]
        /// By folded name: where, city or region, how many live there (0
        /// unknown), and whether another place far away shares the name.
        var places: [String: (lat: Double, lon: Double, kind: String, population: Int, shared: Bool)] = [:]
    }

    static let gazetteer: Gazetteer = {
        var out = Gazetteer()
        guard let url = Bundle.main.url(forResource: "origami-gazetteer", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return out }
        func point(_ value: Any) -> (Double, Double)? {
            guard let pair = value as? [Double], pair.count == 2 else { return nil }
            return (pair[0], pair[1])
        }
        for (code, value) in json["countries"] as? [String: Any] ?? [:] {
            if let p = point(value) { out.countries[code] = p }
        }
        for (name, value) in json["areas"] as? [String: Any] ?? [:] {
            if let p = point(value) { out.areas[fold(name)] = p }
        }
        for case let entry as [Any] in json["places"] as? [Any] ?? [] {
            guard entry.count >= 4, let name = entry[0] as? String,
                  let lat = (entry[1] as? NSNumber)?.doubleValue, let lon = (entry[2] as? NSNumber)?.doubleValue,
                  let kind = entry[3] as? String else { continue }
            let population = entry.count > 5 ? (entry[5] as? NSNumber)?.intValue ?? 0 : 0
            let shared = entry.count > 6 ? (entry[6] as? NSNumber)?.intValue == 1 : false
            out.places[fold(name)] = (lat, lon, kind, population, shared)
        }
        return out
    }()

    /// The names that read as places, each found without the network
    /// where it can be; the rest left for `lookUp`, only those the text
    /// puts after in, at or from.
    static func places(_ named: [Place]) -> [Place] {
        named.compactMap { name -> Place? in
            let country = CubeFlags.code(for: name.name).flatMap { gazetteer.countries[$0] } != nil
            guard evidenced(name, isCountry: country) else { return nil }
            let found = place(name)
            if found.lat != nil { return found }
            return name.locative > 0 ? found : nil
        }
    }

    /// The document's own record of where it is from (5 Dec 2026): each
    /// part of the authors' affiliations as printed ("Institution, City,
    /// Country") and of where it was written, taken as a place where the
    /// gazetteer knows it — too short for the tagger to read.
    static func metadataPlaces(of doc: LiquidDoc) -> [Place] {
        var sources: [(source: String, text: String)] = doc.affiliations.map { ("Affiliation", $0) }
        if let location = doc.location, !location.isEmpty { sources.append(("Written At", location)) }
        var out: [Place] = []
        for (source, text) in sources {
            for part in text.split(separator: ",").map({ clean(String($0)) }) where !part.isEmpty {
                guard coordinate(for: part) != nil || usStates[part] != nil else { continue }
                let name = usStates[part] ?? part
                var place = Place(name: name, mentions: 1, paragraphs: [metadataPrefix + source])
                place.locative = 1
                place.foundIn = [source]
                out.append(place)
            }
        }
        return out
    }

    /// Places from the text and from the metadata as one list, each name
    /// once: mentions added, where it was found joined.
    static func merge(_ text: [Place], _ metadata: [Place]) -> [Place] {
        var out = text
        for place in metadata {
            if let at = out.firstIndex(where: { fold($0.name) == fold(place.name) }) {
                out[at].mentions += place.mentions
                out[at].locative += place.locative
                for source in place.foundIn where !out[at].foundIn.contains(source) { out[at].foundIn.append(source) }
                for paragraph in place.paragraphs where !out[at].paragraphs.contains(paragraph) { out[at].paragraphs.append(paragraph) }
            } else {
                out.append(place)
            }
        }
        return out
    }

    /// The US states by their postal codes — written after a comma, as in
    /// "Cambridge, MA".
    static let usStates: [String: String] = [
        "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California", "CO": "Colorado",
        "CT": "Connecticut", "DE": "Delaware", "FL": "Florida", "GA": "Georgia", "HI": "Hawaii", "ID": "Idaho",
        "IL": "Illinois", "IN": "Indiana", "IA": "Iowa", "KS": "Kansas", "KY": "Kentucky", "LA": "Louisiana",
        "ME": "Maine", "MD": "Maryland", "MA": "Massachusetts", "MI": "Michigan", "MN": "Minnesota",
        "MS": "Mississippi", "MO": "Missouri", "MT": "Montana", "NE": "Nebraska", "NV": "Nevada",
        "NH": "New Hampshire", "NJ": "New Jersey", "NM": "New Mexico", "NY": "New York", "NC": "North Carolina",
        "ND": "North Dakota", "OH": "Ohio", "OK": "Oklahoma", "OR": "Oregon", "PA": "Pennsylvania",
        "RI": "Rhode Island", "SC": "South Carolina", "SD": "South Dakota", "TN": "Tennessee", "TX": "Texas",
        "UT": "Utah", "VT": "Vermont", "VA": "Virginia", "WA": "Washington", "WV": "West Virginia",
        "WI": "Wisconsin", "WY": "Wyoming", "DC": "District of Columbia"
    ]

    /// Where a name is, by the gazetteer alone — a table's place column
    /// (5 Dec 2026): a country, an area, a city or region; nil when unknown.
    /// "Town, Region": the town — unless the gazetteer's town of that name
    /// lies far from the region named after it ("Cambridge, MA"), when the
    /// region stands in for it.
    static func coordinate(for name: String) -> (lat: Double, lon: Double)? {
        let name = clean(name)
        guard !name.isEmpty else { return nil }
        if let whole = single(name) { return whole }
        let parts = name.split(separator: ",").map { clean(String($0)) }.filter { !$0.isEmpty }
        guard parts.count > 1 else { return nil }
        let context = parts.dropFirst().lazy.compactMap { single(usStates[$0] ?? $0) }.first
        if let first = single(parts[0]) {
            if let context, abs(first.lat - context.lat) + abs(first.lon - context.lon) > 15 { return context }
            return first
        }
        return context
    }

    /// One name, as the gazetteer has it.
    private static func single(_ name: String) -> (lat: Double, lon: Double)? {
        if let code = CubeFlags.code(for: name), let p = gazetteer.countries[code] { return p }
        let key = fold(name)
        if let p = gazetteer.areas[key] { return p }
        if let p = gazetteer.places[key] { return (p.lat, p.lon) }
        return nil
    }

    /// The place found without the network, if it can be.
    static func place(_ place: Place) -> Place {
        var place = place
        let key = fold(place.name)
        let known = gazetteer.places[key]
        if let code = CubeFlags.code(for: place.name), let p = gazetteer.countries[code] {
            place.lat = p.lat; place.lon = p.lon
            place.kind = "Country"
            // Georgia the country, or Georgia the state.
            // (Singapore the city is Singapore the country.)
            let elsewhere = known.map { abs($0.lat - p.lat) + abs($0.lon - p.lon) > 3 } ?? false
            place.certainty = elsewhere ? "Guessed" : "Sure"
        } else if let p = gazetteer.areas[key] {
            place.lat = p.lat; place.lon = p.lon
            place.kind = "Area"
            place.certainty = "Sure"
        } else if let known {
            // A small town of a name the text never puts after in, at or
            // from is more likely someone's surname (Franklin, Marshall).
            if known.kind == "city", known.population < 100_000, place.locative == 0 { return place }
            place.lat = known.lat; place.lon = known.lon
            place.kind = known.kind == "region" ? "Region" : "City"
            place.certainty = known.shared ? "Guessed" : "Sure"
        }
        return place
    }

    // MARK: Apple Maps, for the rest

    private static var lookupsURL: URL {
        let base = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("origami-place-lookups.json")
    }

    /// Every name ever looked up: where it was found, or [] for nowhere.
    private static func readLookups() -> [String: [Double]] {
        guard let data = try? Data(contentsOf: lookupsURL),
              let table = try? JSONDecoder().decode([String: [Double]].self, from: data) else { return [:] }
        return table
    }

    /// The places still unfound looked up — answers kept, nowhere kept too.
    @MainActor static func lookUp(_ places: [Place]) async -> [Place] {
        var known = readLookups()
        var places = places
        let wanted = places.indices.filter { places[$0].lat == nil }
            .sorted { places[$0].mentions > places[$1].mentions }
        var asked = 0
        for index in wanted {
            let key = fold(places[index].name)
            if known[key] == nil {
                guard asked < lookupLimit else { continue }
                asked += 1
                var answer: [Double] = []
                // Taken only when Maps names the place just as the text does —
                // not a shop or a street that merely carries the word.
                if let request = MKGeocodingRequest(addressString: places[index].name),
                   let items = try? await request.mapItems,
                   let item = items.first(where: { item in
                       let found = fold(item.name ?? "")
                       return found == key || found.hasPrefix(key + ",")
                   }) {
                    let c = item.location.coordinate
                    answer = [c.latitude, c.longitude]
                }
                known[key] = answer
            }
            if let answer = known[key], answer.count == 2 {
                places[index].lat = answer[0]
                places[index].lon = answer[1]
                places[index].kind = "Place"
                places[index].certainty = "Looked Up"
            }
        }
        if asked > 0, let data = try? JSONEncoder().encode(known) {
            try? data.write(to: lookupsURL, options: .atomic)
        }
        return places
    }

    // MARK: As a table

    /// The places found, as a dataset a cube can stand as a globe:
    /// Place, Latitude, Longitude, Mentions, Kind, Certainty, Found In,
    /// Paragraphs.
    static func table(_ places: [Place]) -> DatasetTable? {
        let rows: [[String]] = places.compactMap { place in
            guard let lat = place.lat, let lon = place.lon else { return nil }
            let passages = place.paragraphs.filter { !$0.hasPrefix(metadataPrefix) }
            return [place.name, String(format: "%.4f", lat), String(format: "%.4f", lon), String(place.mentions),
                    place.kind, place.certainty, place.foundIn.joined(separator: ", "), passages.joined(separator: " ")]
        }
        guard !rows.isEmpty else { return nil }
        let fields: [LiquidDoc.DatasetFigure.Field] = [
            .init(name: "Place", kind: "text"), .init(name: "Latitude", kind: "number"),
            .init(name: "Longitude", kind: "number"), .init(name: "Mentions", kind: "number"),
            .init(name: "Kind", kind: "text"), .init(name: "Certainty", kind: "text"),
            .init(name: "Found In", kind: "text"), .init(name: "Paragraphs", kind: "text")
        ]
        return DatasetTable(fields: fields, rows: rows)
    }
}
#endif
