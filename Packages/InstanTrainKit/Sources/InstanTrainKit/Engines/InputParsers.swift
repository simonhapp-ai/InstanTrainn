import Foundation

/// Deterministic parser for quick set input such as "80 x 10", "80kg x 10", "80 kg 10", "82,5×8".
public enum SetInputParser {
    public struct Result: Hashable, Sendable {
        public var weight: Double
        public var reps: Int
        public var unit: WeightUnit?
    }

    public static func parse(_ text: String) -> Result? {
        let pattern = /^\s*(\d{1,4}(?:[.,]\d{1,3})?)\s*(kg|kgs|lb|lbs)?\s*(?:x|×|\*|@|for)?\s*(\d{1,4})\s*(?:reps?|wdh\.?|wiederholungen)?\s*$/
            .ignoresCase()
        guard let match = text.firstMatch(of: pattern),
              let weight = Double(match.1.replacingOccurrences(of: ",", with: ".")),
              let reps = Int(match.3),
              reps > 0, reps <= 1000, weight >= 0, weight < 2000
        else { return nil }
        let unit: WeightUnit? = switch match.2?.lowercased() {
        case "kg", "kgs": .kg
        case "lb", "lbs": .lb
        default: nil
        }
        return Result(weight: weight, reps: reps, unit: unit)
    }
}
