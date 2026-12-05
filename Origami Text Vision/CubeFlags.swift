//
//  CubeFlags.swift
//  Origami Text Vision
//
//  Flags for the data cube (5 Dec 2026, Frode: "Add an option for shape
//  'Flag' which only appears if countries are part of the data set and
//  download all the flags of the countries and any disputed territories of
//  the world"). The flags travel in the app, under Flags/: every country
//  and territory flagcdn.com carries (public-domain flag images, 160 px),
//  England, Scotland, Wales and Northern Ireland, the EU and the UN, and —
//  from Wikimedia Commons — the partly recognised states it lacks: Northern
//  Cyprus, Abkhazia, South Ossetia, Transnistria, Somaliland and Artsakh.
//  Kosovo, Palestine, Western Sahara and Taiwan are flagcdn's own.
//  `flag-index.json` names each: its code, name, ISO alpha-3 and the other
//  spellings data uses (Our World in Data's, the World Bank's).
//

#if os(visionOS)
import Foundation
import RealityKit
import UIKit

enum CubeFlags {
    private struct Index: Decodable {
        struct Entry: Decodable {
            let code: String
            let name: String
            let alpha3: String?
            let aliases: [String]?
        }
        let flags: [Entry]
    }

    /// Every way a flag is named: its names, folded (`fold`), and its codes
    /// and acronyms ("NO", "NOR", "USA", "UK", "OWID_KOS"), as written in
    /// capitals — a code matches only in capitals, so a column of words
    /// ("no", "it", "us") is never taken for countries.
    nonisolated static let lookups: (names: [String: String], codes: [String: String]) = {
        guard let url = Bundle.main.url(forResource: "flag-index", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let index = try? JSONDecoder().decode(Index.self, from: data) else { return ([:], [:]) }
        var names: [String: String] = [:]
        var codes: [String: String] = [:]
        for entry in index.flags {
            var spoken = [entry.name]
            var written = [entry.code.uppercased()]
            if let alpha3 = entry.alpha3 { written.append(alpha3.uppercased()) }
            for alias in entry.aliases ?? [] {
                if isCode(alias) { written.append(alias) } else { spoken.append(alias) }
            }
            // The system's English name too, for two-letter codes.
            if entry.code.count == 2,
               let english = Locale(identifier: "en").localizedString(forRegionCode: entry.code.uppercased()) {
                spoken.append(english)
            }
            for name in spoken {
                for key in variants(of: name) where names[key] == nil { names[key] = entry.code }
            }
            for code in written where codes[code] == nil { codes[code] = entry.code }
        }
        return (names, codes)
    }()
    nonisolated static var lookup: [String: String] { lookups.names }

    /// A code or acronym: capitals, digits and underscores only.
    nonisolated private static func isCode(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { ($0.isUppercase && $0.isLetter) || $0.isNumber || $0 == "_" || $0 == "-" }
    }

    /// A name folded for matching: no case, no accents, no punctuation,
    /// no leading "the".
    nonisolated static func fold(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
        let words = plain.map { $0.isLetter || $0.isNumber || $0 == "_" ? $0 : " " }
        var folded = String(words).split(separator: " ").joined(separator: " ")
        if folded.hasPrefix("the ") { folded.removeFirst(4) }
        return folded
    }

    /// A name and its turned-round form: "Korea, Rep." also as "Rep Korea".
    nonisolated private static func variants(of name: String) -> [String] {
        var out = [fold(name)]
        let parts = name.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2 { out.append(fold(parts[1] + " " + parts[0])) }
        return out.filter { !$0.isEmpty }
    }

    /// The flag a value names, if any.
    nonisolated static func code(for value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if isCode(trimmed), let code = lookups.codes[trimmed] { return code }
        let key = fold(trimmed)
        // A short word in small letters is a word, not a country.
        guard !key.isEmpty, !(trimmed.count <= 3 && trimmed == trimmed.lowercased()) else { return nil }
        return lookups.names[key]
    }

    /// Whether a column names countries: of its first 400 different values,
    /// at least three and at least half are a flag's. (A dataset's region
    /// rows — "World", "Asia", "High-income countries" — are among them, so
    /// not every value need be one.)
    nonisolated static func isCountryColumn(_ table: DatasetTable, column: Int) -> Bool {
        var seen = Set<String>()
        var matched = 0
        for row in table.rows {
            let value = row[column].trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty, seen.insert(value).inserted else { continue }
            if code(for: value) != nil { matched += 1 }
            if seen.count >= 400 { break }
        }
        return matched >= 3 && Double(matched) >= Double(seen.count) * 0.5
    }

    /// Each flag's picture and its width over height, read once.
    @MainActor private static var textures: [String: (texture: TextureResource, aspect: Float)?] = [:]

    @MainActor static func texture(for code: String) -> (texture: TextureResource, aspect: Float)? {
        if let cached = textures[code] { return cached }
        var made: (TextureResource, Float)?
        if let url = Bundle.main.url(forResource: "flag-\(code)", withExtension: "png"),
           let image = UIImage(contentsOfFile: url.path), let cgImage = image.cgImage,
           let texture = try? TextureResource(image: cgImage, options: .init(semantic: .color)) {
            made = (texture, Float(cgImage.width) / Float(max(1, cgImage.height)))
        }
        textures[code] = made
        return made
    }
}
#endif
