import Foundation
import InstanTrainKit

/// User-facing formatting that depends on the preferred unit.
struct WeightDisplay: Equatable {
    var unit: WeightUnit

    func text(_ kg: Double) -> String { SetFormatter.weight(kg, unit: unit) }
    func withUnit(_ kg: Double) -> String { "\(text(kg)) \(unit.symbol)" }

    /// Body weight and averages: one decimal is precise enough.
    func bodyWeight(_ kg: Double) -> String {
        "\(unit.fromKilograms(kg).formatted(.number.precision(.fractionLength(1)))) \(unit.symbol)"
    }

    /// Weight per hand label for dumbbell exercises.
    func load(_ kg: Double, exercise: ExerciseDefinition) -> String {
        switch exercise.loadType {
        case .perHand: "\(withUnit(kg)) / Hand"
        case .bodyweight where kg == 0: "Körpergewicht"
        case .bodyweight: "+\(withUnit(kg))"
        case .assistance: "\(withUnit(kg)) Unterstützung"
        case .total: withUnit(kg)
        }
    }

    /// 5 km time / pace like "25:00" or "6:06".
    static func minutesSeconds(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    func set(_ set: LoggedSet, exercise: ExerciseDefinition) -> String {
        SetFormatter.set(set, exercise: exercise, unit: unit)
    }

    /// Step for +/- quick actions in kg. In pounds, steps snap to 5 lb / 2.5 lb.
    func step(for exercise: ExerciseDefinition) -> Double {
        guard exercise.incrementKg > 0 else { return 0 }
        switch unit {
        case .kg: return exercise.incrementKg
        case .lb: return unit.toKilograms(exercise.incrementKg >= 2.5 ? 5 : 2.5)
        }
    }

    func stepLabel(for exercise: ExerciseDefinition) -> String {
        switch unit {
        case .kg: SetFormatter.weight(exercise.incrementKg)
        case .lb: exercise.incrementKg >= 2.5 ? "5" : "2,5"
        }
    }

    /// Parses user input in the display unit and returns kilograms.
    func kilograms(from text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value >= 0, value < 2000 else {
            return nil
        }
        return unit.toKilograms(value)
    }
}

enum DateText {
    static let locale = Locale(identifier: "de_DE")

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    static func dayWithWeekday(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
    }

    static func relativeDay(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return "Heute" }
        if calendar.isDateInYesterday(date) { return "Gestern" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days < 7 { return date.formatted(.dateTime.weekday(.wide).locale(locale)) }
        return day(date)
    }

    static func duration(_ interval: TimeInterval) -> String {
        let minutes = Int(interval / 60)
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(minutes % 60) min"
    }

    static func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600, minutes = (total % 3600) / 60, seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }

    static func greeting(now: Date = .now, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: now) {
        case 5..<11: "Guten Morgen"
        case 11..<18: "Hallo"
        default: "Guten Abend"
        }
    }
}

extension Double {
    var roundedText: String { Int(self.rounded()).formatted() }
}
