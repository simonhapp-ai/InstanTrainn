import Foundation

/// The guided voice onboarding: bundles of questions from general to specific. Every answer is
/// read in the context of its question ("31" under the basics is the age, "85 Kilo" under the
/// goal is the desired weight), so the profile gets much richer than from one free monologue.
public enum OnboardingQuestion: String, CaseIterable, Sendable, Hashable, Identifiable {
    case basics, goal, experience, schedule, strength, endurance, limits

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .basics: "Die Basics"
        case .goal: "Dein Ziel"
        case .experience: "Dein Training bisher"
        case .schedule: "Zeit & Ausstattung"
        case .strength: "Deine Kraft"
        case .endurance: "Deine Ausdauer"
        case .limits: "Worauf achten?"
        }
    }

    public var prompt: String {
        switch self {
        case .basics: "Wie alt bist du, bist du Mann oder Frau, wie groß bist du und was wiegst du?"
        case .goal: "Welchen Sport machst du und was willst du erreichen? Gibt es ein Wunschgewicht oder einen Bereich, der dir wichtig ist?"
        case .experience: "Seit wann trainierst du, wo – und wie teilst du dein Training auf?"
        case .schedule: "Wie oft pro Woche und wie lange willst du trainieren? Was hast du zuhause?"
        case .strength: "Welche Gewichte schaffst du? Zum Beispiel Bankdrücken, Kniebeuge, Kreuzheben, Schulterdrücken, Curls – und wie viele Klimmzüge?"
        case .endurance: "Wie schnell läufst du 5 km, wie viele Liegestütze schaffst du am Stück und wie lange hältst du den Unterarmstütz?"
        case .limits: "Gibt es Schmerzen oder Verletzungen, auf die wir achten sollen?"
        }
    }

    public var example: String {
        switch self {
        case .basics: "„31, männlich, 1,82 Meter, 82 Kilo“"
        case .goal: "„Krafttraining und Laufen, Muskeln aufbauen, vor allem Oberkörper, Ziel 85 Kilo“"
        case .experience: "„Seit zwei Jahren im Gym, Push Pull Beine“"
        case .schedule: "„Dreimal die Woche, eine Stunde. Zuhause Kurzhanteln“"
        case .strength: "„Bankdrücken 80 Kilo mal 5, Schulterdrücken 40 mal 8, Curls 30 mal 10, 8 Klimmzüge“"
        case .endurance: "„5 Kilometer in 25 Minuten, 30 Liegestütze, eine Minute Plank“"
        case .limits: "„Meine Schulter zwickt manchmal“ – oder „Nein, alles gut“"
        }
    }

    public var fields: [OnboardingField] {
        switch self {
        case .basics: [.age, .sex, .height, .weight]
        case .goal: [.sports, .goal, .targetWeight, .focus]
        case .experience: [.experience, .location, .split]
        case .schedule: [.days, .minutes, .equipment]
        case .strength: [.lifts, .pullUps]
        case .endurance: [.fiveK, .pushUps, .plank]
        case .limits: [.limitations]
        }
    }
}

/// One fact a question asks for – shown as a chip that turns green once it was heard.
public enum OnboardingField: String, CaseIterable, Sendable, Hashable, Identifiable {
    case age, sex, height, weight, sports, goal, targetWeight, focus, experience, location, split, days, minutes, equipment
    case lifts, pullUps, fiveK, pushUps, plank, limitations

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .age: "Alter"
        case .sex: "Geschlecht"
        case .height: "Größe"
        case .weight: "Gewicht"
        case .sports: "Sportart"
        case .goal: "Ziel"
        case .targetWeight: "Wunschgewicht"
        case .focus: "Schwerpunkt"
        case .experience: "Erfahrung"
        case .location: "Ort"
        case .split: "Aufteilung"
        case .days: "Tage pro Woche"
        case .minutes: "Dauer"
        case .equipment: "Ausstattung"
        case .lifts: "Gewichte"
        case .pullUps: "Klimmzüge"
        case .fiveK: "5 km"
        case .pushUps: "Liegestütze"
        case .plank: "Unterarmstütz"
        case .limitations: "Beschwerden"
        }
    }

    public func isAnswered(in profile: OnboardingProfile) -> Bool {
        switch self {
        case .age: profile.age != nil
        case .sex: profile.sex != nil
        case .height: profile.heightCm != nil
        case .weight: profile.bodyWeightKg != nil
        case .sports: !profile.disciplines.isEmpty
        case .goal: profile.goal != nil
        case .targetWeight: profile.targetWeightKg != nil
        case .focus: !profile.focus.isEmpty
        case .experience: profile.experience != nil
        case .location: profile.location != nil
        case .split: profile.split != nil
        case .days: profile.daysPerWeek != nil
        case .minutes: profile.sessionMinutes != nil
        case .equipment: !profile.equipment.isEmpty
        case .lifts: !profile.benchmarks.isEmpty
        case .pullUps: profile.endurance.maxPullUps != nil
        case .fiveK: profile.endurance.fiveKSeconds != nil
        case .pushUps: profile.endurance.maxPushUps != nil
        case .plank: profile.endurance.plankSeconds != nil
        case .limitations: !profile.injuries.isEmpty || profile.saysNoLimitations
        }
    }
}

public enum GuidedOnboarding {
    public static let heightRange = 120.0...230.0

    /// One answer, read with its question as context.
    public static func parse(_ raw: String, for question: OnboardingQuestion,
                             library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> OnboardingProfile {
        var profile = OnboardingTextParser.parse(raw, library: library)
        let text = OnboardingTextParser.normalize(raw)
        // Some facts are recognised in any answer.
        profile.sex = sex(in: text)
        profile.heightCm = height(in: text)
        profile.endurance = endurance(in: text, question: question)

        // Durations belong to the schedule ("24 Minuten" for 5 km is no session length).
        if question != .schedule && question != .experience { profile.sessionMinutes = nil }
        if question == .strength {
            profile.benchmarks = OnboardingTextParser.benchmarks(in: text, library: library, bareWeights: true)
        }

        // Sports are named when asked for the goal or the training so far ("ich laufe" elsewhere is a benchmark).
        if question == .goal || question == .experience { profile.disciplines = disciplines(in: text) }

        switch question {
        case .basics:
            // "31, männlich, 182, 82": bare numbers in the order age → height → weight.
            var numbers = plainNumbers(in: text)
            if let age = profile.age { numbers.removeAll { $0 == Double(age) } }
            if profile.bodyWeightKg == nil, let match = text.firstMatch(of: /(?:wiege|gewicht)\D{0,8}?(\d{2,3}(?:\.\d)?)/),
               let kg = Double(match.1), OnboardingProfile.bodyWeightRange.contains(kg) {
                profile.bodyWeightKg = kg
            }
            if let height = profile.heightCm { numbers.removeAll { abs($0 - height) < 0.5 || abs($0 * 100 - height) < 0.5 } }
            if let weight = profile.bodyWeightKg { numbers.removeAll { abs($0 - weight) < 0.05 } }
            if profile.age == nil, let index = numbers.firstIndex(where: { $0 == $0.rounded() && OnboardingProfile.ageRange.contains(Int($0)) && $0 < 100 }) {
                profile.age = Int(numbers.remove(at: index))
            }
            if profile.heightCm == nil, let index = numbers.firstIndex(where: { heightRange.contains($0) }) {
                profile.heightCm = numbers.remove(at: index)
            }
            if profile.bodyWeightKg == nil, let kg = kilograms(in: text).first ?? numbers.first(where: { OnboardingProfile.bodyWeightRange.contains($0) }) {
                profile.bodyWeightKg = kg
            }
        case .goal:
            // Kilograms in the goal answer are the desired weight, not today's.
            if let target = kilograms(in: text).last ?? profile.bodyWeightKg,
               OnboardingProfile.bodyWeightRange.contains(target) {
                profile.targetWeightKg = target
                profile.bodyWeightKg = nil
            }
            if profile.goal == nil, ["abnehmen", "fett verlieren", "schlanker", "definier"].contains(where: text.contains) { profile.goal = .fitness }
            if profile.focus.isEmpty {
                // The goal question asks for the focus – a body part alone counts.
                if ["oberkörper", "brust", "arme", "schultern", "rücken"].contains(where: text.contains) { profile.focus.append(.upperBody) }
                if ["beine", "po ", "hintern", "glutes"].contains(where: text.contains) { profile.focus.append(.legsGlutes) }
            }
        case .schedule:
            if profile.daysPerWeek == nil, let match = text.firstMatch(of: /(\d|zwei|drei|vier|fünf|sechs)\s*(?:mal|x|tage)/),
               let days = OnboardingTextParser.number(match.1), OnboardingProfile.daysRange.contains(days) {
                profile.daysPerWeek = days
            }
            if profile.sessionMinutes == nil, let match = text.firstMatch(of: /(\d{2,3})\s*(?:min|minuten)?(?:\s|$)/),
               let minutes = Int(match.1), (20...150).contains(minutes) {
                profile.sessionMinutes = minutes
            }
        case .limits:
            if profile.injuries.isEmpty,
               [" nein", "keine", "nichts", "alles gut", "gesund", "keine beschwerden", "passt"].contains(where: text.contains) {
                profile.saysNoLimitations = true
            }
        case .experience, .strength, .endurance:
            break
        }
        return profile
    }

    /// All answers into one profile: the question that owns a fact answers it first.
    public static func profile(from answers: [OnboardingQuestion: String],
                               library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> OnboardingProfile {
        OnboardingQuestion.allCases.reduce(into: OnboardingProfile()) { result, question in
            guard let answer = answers[question], !answer.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            result = result.filling(from: parse(answer, for: question, library: library))
        }
    }

    /// The fields of a question that this answer already covers (for the live checkmarks).
    public static func answeredFields(_ text: String, for question: OnboardingQuestion) -> Set<OnboardingField> {
        let profile = parse(text, for: question)
        return Set(question.fields.filter { $0.isAnswered(in: profile) })
    }

    // MARK: Pieces

    /// Sports in the order they were named. Spoken variants ("high rocks") included.
    static func disciplines(in text: String) -> [TrainingDiscipline] {
        let patterns: [(TrainingDiscipline, Regex<Substring>)] = [
            (.hyrox, /hyrox|high ?ro[xc]k?s?|hai ?rocks|hairox/),
            (.calisthenics, /calisthenics|kalisthenics|street ?workout|eigengewicht|körpergewicht/),
            (.running, /\b(?:laufen|laufe|läufer|joggen|jogge|marathon|halbmarathon|lauftraining|10 ?km lauf)\b/),
            (.endurance, /\b(?:radfahren|fahrrad|rennrad|radeln|rad fahren|rudern|schwimmen|schwimme|triathlon|ausdauersport|ausdauer)\b/),
            (.mobility, /\b(?:yoga|mobility|beweglich\w*|dehnen|stretching)\b/),
            (.teamSport, /\b(?:fußball|fussball|handball|basketball|volleyball|hockey|rugby|tennis|teamsport|mannschaftssport)\b/),
            (.strength, /\b(?:kraftsport|krafttraining|kraft|gym|fitnessstudio|muskeln|muskelaufbau|bodybuilding|powerlifting|gewichte)\b/),
        ]
        let found = patterns.compactMap { sport, pattern in text.firstMatch(of: pattern).map { (sport, $0.range.lowerBound) } }
        return found.sorted { $0.1 < $1.1 }.map(\.0)
    }

    static func sex(in text: String) -> Sex? {
        if [" frau", "weiblich", " mädchen", " female"].contains(where: text.contains) { return .female }
        if [" mann", "männlich", " junge", " male", " kerl"].contains(where: text.contains) { return .male }
        if text.contains("divers") || text.contains("nicht binär") || text.contains("nichtbinär") { return .diverse }
        return nil
    }

    static func height(in text: String) -> Double? {
        // "1.82 m", "1 meter 82", "182 cm", "182 groß"
        if let match = text.firstMatch(of: /(1\.\d{1,2})\s*(?:m\b|meter)/), let value = Double(match.1) { return (value * 100).rounded() }
        if let match = text.firstMatch(of: /\b(?:1|ein|eins|einen)\s*(?:meter|m)\s*(\d{1,2})\b/), let cm = Double(match.1) { return 100 + cm }
        if let match = text.firstMatch(of: /\beins\s+(\d{2})\b/), let cm = Double(match.1) { return 100 + cm }
        if let match = text.firstMatch(of: /(1\.\d{1,2})\s*(?:gross|groß)/), let value = Double(match.1) { return (value * 100).rounded() }
        if let match = text.firstMatch(of: /(\d{3})\s*(?:cm|zentimeter)/), let value = Double(match.1), heightRange.contains(value) { return value }
        if let match = text.firstMatch(of: /(\d{3})\s*(?:groß|gross)/), let value = Double(match.1), heightRange.contains(value) { return value }
        if let match = text.firstMatch(of: /(?:groß|gross)\D{0,8}(1\.\d{2}|\d{3})/), let value = Double(match.1) {
            let cm = value < 3 ? value * 100 : value
            return heightRange.contains(cm) ? cm.rounded() : nil
        }
        return nil
    }

    static func kilograms(in text: String) -> [Double] {
        text.matches(of: /(\d{2,3}(?:\.\d)?)\s*kg/).compactMap { Double($0.1) }
            .filter { OnboardingProfile.bodyWeightRange.contains($0) }
    }

    /// Numbers that are not part of a unit we already understood (kg, cm, minutes …).
    static func plainNumbers(in text: String) -> [Double] {
        text.matches(of: /\b(\d{1,3}(?:\.\d{1,2})?)\b(?!\s*(?:kg|cm|min|minuten|sekunden|mal|x|km))/).compactMap { Double($0.1) }
    }

    static func endurance(in text: String, question: OnboardingQuestion) -> EnduranceBenchmarks {
        var result = EnduranceBenchmarks()
        if let match = text.firstMatch(of: /(\d{1,3})\s*(?:klimmzüge|klimmzug|pull-?ups)/) ?? text.firstMatch(of: /klimmzüge?\D{0,10}(\d{1,3})/),
           let value = Int(match.1), (0...60).contains(value) {
            result.maxPullUps = value
        }
        if let match = text.firstMatch(of: /(\d{1,3})\s*(?:liegestütze|liegestützen|liegestütz|push-?ups)/)
            ?? text.firstMatch(of: /liegestütz\w*\D{0,10}(\d{1,3})/),
           let value = Int(match.1), (0...150).contains(value) {
            result.maxPushUps = value
        }
        // 5 km: "in 25 minuten", "25:30", "in 24 min 30"
        let mentionsRun = ["5 km", "5km", "fünf kilometer", "5 kilometer", "laufe", "lauf", "5k"].contains(where: text.contains)
        if mentionsRun || question == .endurance {
            if let match = text.firstMatch(of: /(\d{2}):(\d{2})/), let minutes = Int(match.1), let seconds = Int(match.2), (12...70).contains(minutes) {
                result.fiveKSeconds = minutes * 60 + seconds
            } else if let match = text.firstMatch(of: /(\d{2})\s*(?:min|minuten)(?:\s*(?:und\s*)?(\d{1,2})\s*(?:sek|sekunden))?/),
                      let minutes = Int(match.1), (12...70).contains(minutes) {
                result.fiveKSeconds = minutes * 60 + (match.2.flatMap { Int($0) } ?? 0)
            }
        }
        // Plank: "eine minute plank", "90 sekunden unterarmstütz"
        let mentionsPlank = ["plank", "unterarmstütz", "stütz halten", "halte"].contains(where: text.contains)
        if mentionsPlank {
            if let match = text.firstMatch(of: /(\d{1,3})\s*(?:sek|sekunden|s\b)/), let seconds = Int(match.1), (5...900).contains(seconds) {
                result.plankSeconds = seconds
            } else if let match = text.firstMatch(of: /\b(\d|eine|einer|zwei|drei|vier|fünf)\s*minute/),
                      let minutes = OnboardingTextParser.number(match.1) ?? (match.1 == "einer" ? 1 : nil), (1...15).contains(minutes) {
                result.plankSeconds = minutes * 60
            }
        }
        return result
    }
}
