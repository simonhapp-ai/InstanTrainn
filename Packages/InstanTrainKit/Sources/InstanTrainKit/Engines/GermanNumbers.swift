import Foundation

/// Spoken German numbers → digits ("einunddreißig" → 31, "hundertzwanzig" → 120, "achtzig" → 80).
/// Speech recognition sometimes writes numbers as words; every parser works on digits.
/// Plain "ein/eins/eine" stay words (articles), so "eine Minute" or "eins 82" keep their meaning.
enum GermanNumbers {
    static let units: [String: Int] = ["zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9]
    static let unitsInCompounds: [String: Int] = units.merging(["ein": 1, "eins": 1]) { first, _ in first }
    static let teens: [String: Int] = ["zehn": 10, "elf": 11, "zwölf": 12, "dreizehn": 13, "vierzehn": 14, "fünfzehn": 15,
                                       "sechzehn": 16, "siebzehn": 17, "achtzehn": 18, "neunzehn": 19]
    static let tens: [String: Int] = ["zwanzig": 20, "dreissig": 30, "dreißig": 30, "vierzig": 40, "fünfzig": 50,
                                      "sechzig": 60, "siebzig": 70, "achtzig": 80, "neunzig": 90]

    /// The value of one word, or nil if it is not a number word.
    static func value(of word: String) -> Int? {
        var rest = word
        var total = 0
        var hasHundred = false
        if let range = rest.range(of: "hundert") {
            let prefix = String(rest[..<range.lowerBound])
            guard prefix.isEmpty || unitsInCompounds[prefix] != nil else { return nil }
            total = (unitsInCompounds[prefix] ?? 1) * 100
            hasHundred = true
            rest = String(rest[range.upperBound...])
            if rest.hasPrefix("und") { rest = String(rest.dropFirst(3)) }
        }
        if rest.isEmpty { return hasHundred ? total : nil }
        if let value = teens[rest] ?? tens[rest] { return total + value }
        if let range = rest.range(of: "und"), range.lowerBound > rest.startIndex {
            let unit = String(rest[..<range.lowerBound])
            let ten = String(rest[range.upperBound...])
            if let u = unitsInCompounds[unit], let t = tens[ten] { return total + u + t }
            return nil
        }
        if let unit = hasHundred ? unitsInCompounds[rest] : units[rest] { return total + unit }
        return nil
    }

    /// Replaces every number word in an already lower-cased text with digits.
    static func digits(in text: String) -> String {
        text.replacing(/[a-zäöüß]+/) { match in
            let word = String(match.output)
            return value(of: word).map(String.init) ?? word
        }
    }
}
