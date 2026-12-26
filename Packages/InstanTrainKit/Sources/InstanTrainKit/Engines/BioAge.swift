import Foundation

public enum SmokingStatus: String, Codable, CaseIterable, Sendable, Hashable {
    case never, former, current

    public var displayName: String {
        switch self {
        case .never: "Nie"
        case .former: "Früher"
        case .current: "Ja"
        }
    }
}

public enum StressLevel: String, Codable, CaseIterable, Sendable, Hashable {
    case low, medium, high

    public var displayName: String {
        switch self {
        case .low: "Niedrig"
        case .medium: "Mittel"
        case .high: "Hoch"
        }
    }
}

/// The five quick questions of the bio-age calculator. Stored on the device only.
public struct BioAgeAnswers: Codable, Hashable, Sendable {
    public var smoking: SmokingStatus
    public var sleepHours: Double
    public var activeDaysPerWeek: Int
    public var stress: StressLevel
    public var alcoholDrinksPerWeek: Int

    public init(smoking: SmokingStatus = .never, sleepHours: Double = 7, activeDaysPerWeek: Int = 3,
                stress: StressLevel = .medium, alcoholDrinksPerWeek: Int = 2) {
        self.smoking = smoking
        self.sleepHours = sleepHours
        self.activeDaysPerWeek = activeDaysPerWeek
        self.stress = stress
        self.alcoholDrinksPerWeek = alcoholDrinksPerWeek
    }
}

public struct BioAgeFactor: Hashable, Sendable, Identifiable {
    public var id: String { label }
    public var label: String
    /// Years added (+) or removed (−).
    public var years: Double
}

public struct BioAgeResult: Hashable, Sendable {
    public var chronologicalAge: Int
    public var estimatedAge: Int
    public var factors: [BioAgeFactor]

    public var difference: Int { estimatedAge - chronologicalAge }
}

/// A transparent, rough "fitness age" estimate from lifestyle answers and training values.
/// Every factor is shown to the user. It's a motivation tool, not a medical statement.
public enum BioAgeEstimator {
    public static let maximumAdjustment = 12.0

    public static func estimate(
        age: Int,
        sex: Sex?,
        answers: BioAgeAnswers,
        vo2max: Double?,
        maxPushUps: Int?,
        bodyMassIndex: Double?
    ) -> BioAgeResult {
        var factors: [BioAgeFactor] = []
        func add(_ label: String, _ years: Double) {
            if years != 0 { factors.append(BioAgeFactor(label: label, years: years)) }
        }

        switch answers.smoking {
        case .current: add("Rauchen", 6)
        case .former: add("Früher geraucht", 1)
        case .never: break
        }

        switch answers.sleepHours {
        case ..<6: add("Wenig Schlaf", 2)
        case ..<7: add("Etwas zu wenig Schlaf", 0.5)
        case ...9: add("Guter Schlaf", -1)
        default: add("Sehr viel Schlaf", 1)
        }

        switch answers.activeDaysPerWeek {
        case 5...: add("Sehr aktiv", -2)
        case 3...4: add("Regelmäßig aktiv", -1)
        case 0: add("Kaum Bewegung", 2)
        default: break
        }

        switch answers.stress {
        case .low: add("Wenig Stress", -0.5)
        case .high: add("Viel Stress", 1.5)
        case .medium: break
        }

        switch answers.alcoholDrinksPerWeek {
        case 4...7: add("Alkohol (4–7 pro Woche)", 0.5)
        case 8...14: add("Alkohol (8–14 pro Woche)", 1.5)
        case 15...: add("Viel Alkohol", 3)
        default: break
        }

        if let vo2max {
            let expected = (sex == .female ? 43.0 : (sex == .male ? 50.0 : 46.5)) - 0.35 * Double(max(0, age - 20))
            let years = max(-6, min(6, -(vo2max - expected) / 3.5))
            add(years < 0 ? "Gute Ausdauer" : "Ausdauer ausbaufähig", (years * 2).rounded() / 2)
        }

        if let maxPushUps {
            let good = (sex == .female ? 20.0 : 30.0) - 0.3 * Double(max(0, age - 25))
            if Double(maxPushUps) >= good { add("Gute Kraftausdauer", -1) }
            else if Double(maxPushUps) < good * 0.4 { add("Kraftausdauer ausbaufähig", 1) }
        }

        if let bmi = bodyMassIndex {
            switch bmi {
            case ..<18.5: add("Untergewicht", 1)
            case 25..<30: add("BMI 25–30", 0.5)
            case 30..<35: add("BMI über 30", 2)
            case 35...: add("BMI über 35", 3.5)
            default: break
            }
        }

        let total = max(-maximumAdjustment, min(maximumAdjustment, factors.reduce(0) { $0 + $1.years }))
        return BioAgeResult(
            chronologicalAge: age,
            estimatedAge: max(16, Int((Double(age) + total).rounded())),
            factors: factors.sorted { abs($0.years) > abs($1.years) }
        )
    }

    public static func bodyMassIndex(weightKg: Double?, heightCm: Double?) -> Double? {
        guard let weightKg, let heightCm, heightCm > 100 else { return nil }
        let meters = heightCm / 100
        return weightKg / (meters * meters)
    }
}
