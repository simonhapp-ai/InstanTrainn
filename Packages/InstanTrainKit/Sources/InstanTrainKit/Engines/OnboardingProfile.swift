import Foundation

/// What the user wants, in the three words the onboarding offers.
public enum OnboardingGoal: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case muscle, strength, fitness

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .muscle: "Muskelaufbau"
        case .strength: "Kraft"
        case .fitness: "Fit bleiben"
        }
    }

    public var detail: String {
        switch self {
        case .muscle: "Sichtbar Muskeln aufbauen"
        case .strength: "Schwerer heben, stärker werden"
        case .fitness: "Gesund, fit und in Form bleiben"
        }
    }

    public var symbol: String {
        switch self {
        case .muscle: "figure.strengthtraining.traditional"
        case .strength: "dumbbell.fill"
        case .fitness: "heart.fill"
        }
    }

    public var phase: GoalPhase {
        switch self {
        case .muscle: .bulk
        case .strength, .fitness: .maintenance
        }
    }

    public var subGoals: [SubGoal] {
        switch self {
        case .muscle: [.muscle]
        case .strength: [.strength, .muscle]
        case .fitness: [.endurance, .coreStrength]
        }
    }

    public init?(subGoals: [SubGoal]) {
        if subGoals.contains(.strength) { self = .strength }
        else if subGoals.contains(.muscle) { self = .muscle }
        else if !subGoals.isEmpty { self = .fitness }
        else { return nil }
    }
}

public extension ExperienceLevel {
    /// The three levels the quick onboarding shows (the profile keeps all four).
    static let quickChoices: [ExperienceLevel] = [.new, .oneToThreeYears, .moreThanThreeYears]

    var quickName: String {
        switch self {
        case .new, .underOneYear: "Einsteiger"
        case .oneToThreeYears: "Fortgeschritten"
        case .moreThanThreeYears: "Erfahren"
        }
    }

    /// Wire value of the `onboarding_profile` AI task.
    init?(wireValue: String) {
        switch wireValue.lowercased() {
        case "beginner", "new": self = .new
        case "intermediate": self = .oneToThreeYears
        case "advanced": self = .moreThanThreeYears
        default: return nil
        }
    }
}

/// A known lift the user mentioned (`exerciseKey` = the stable English exercise name).
public struct OnboardingBenchmark: Codable, Hashable, Sendable {
    public var exerciseKey: String
    public var weightKg: Double
    public var reps: Int

    public init(exerciseKey: String, weightKg: Double, reps: Int) {
        self.exerciseKey = exerciseKey
        self.weightKg = weightKg
        self.reps = reps
    }
}

/// Everything the voice/text onboarding could recognise. Every field is optional – the
/// confirmation screen shows what was understood and the user fills or corrects the rest.
public struct OnboardingProfile: Hashable, Sendable {
    public var goal: OnboardingGoal?
    public var experience: ExperienceLevel?
    public var location: TrainingLocation?
    public var daysPerWeek: Int?
    public var age: Int?
    public var bodyWeightKg: Double?
    public var injuries: [Injury]
    public var benchmarks: [OnboardingBenchmark]
    /// How the week should be divided ("Arnold-Split", "Push Pull Beine").
    public var split: PlanSplit?
    /// Regional focus or extra goals ("Fokus Oberkörper", "mehr Core").
    public var focus: [SubGoal]
    /// Equipment mentioned ("Kurzhanteln und eine Klimmzugstange").
    public var equipment: [AvailableEquipment]
    public var sessionMinutes: Int?
    public var sex: Sex?
    public var heightCm: Double?
    /// Desired body weight ("auf 85 Kilo").
    public var targetWeightKg: Double?
    /// 5 km time, push-ups, pull-ups, plank.
    public var endurance: EnduranceBenchmarks
    /// "Keine Beschwerden" – the limitations question was answered with no.
    public var saysNoLimitations: Bool
    /// Sports mentioned ("Hyrox und Laufen"), in the order they were named.
    public var disciplines: [TrainingDiscipline]

    public init(goal: OnboardingGoal? = nil, experience: ExperienceLevel? = nil, location: TrainingLocation? = nil,
                daysPerWeek: Int? = nil, age: Int? = nil, bodyWeightKg: Double? = nil,
                injuries: [Injury] = [], benchmarks: [OnboardingBenchmark] = [], split: PlanSplit? = nil,
                focus: [SubGoal] = [], equipment: [AvailableEquipment] = [], sessionMinutes: Int? = nil,
                sex: Sex? = nil, heightCm: Double? = nil, targetWeightKg: Double? = nil,
                endurance: EnduranceBenchmarks = EnduranceBenchmarks(), saysNoLimitations: Bool = false,
                disciplines: [TrainingDiscipline] = []) {
        self.goal = goal
        self.experience = experience
        self.location = location
        self.daysPerWeek = daysPerWeek
        self.age = age
        self.bodyWeightKg = bodyWeightKg
        self.injuries = injuries
        self.benchmarks = benchmarks
        self.split = split
        self.focus = focus
        self.equipment = equipment
        self.sessionMinutes = sessionMinutes
        self.sex = sex
        self.heightCm = heightCm
        self.targetWeightKg = targetWeightKg
        self.endurance = endurance
        self.saysNoLimitations = saysNoLimitations
        self.disciplines = disciplines
    }

    /// Number of recognised facts (for "7 Angaben erkannt").
    public var recognizedCount: Int {
        [goal != nil, experience != nil, location != nil, daysPerWeek != nil, age != nil, bodyWeightKg != nil,
         split != nil, sessionMinutes != nil, sex != nil, heightCm != nil, targetWeightKg != nil].filter { $0 }.count
            + (injuries.isEmpty ? 0 : 1) + benchmarks.count + (focus.isEmpty ? 0 : 1) + (equipment.isEmpty ? 0 : 1)
            + (disciplines.isEmpty ? 0 : 1)
            + [endurance.fiveKSeconds, endurance.maxPushUps, endurance.maxPullUps, endurance.plankSeconds].compactMap { $0 }.count
    }

    /// Fills what this profile left open from another one (AI result + the on-device parser).
    public func filling(from other: OnboardingProfile) -> OnboardingProfile {
        var result = self
        result.goal = goal ?? other.goal
        result.experience = experience ?? other.experience
        result.location = location ?? other.location
        result.daysPerWeek = daysPerWeek ?? other.daysPerWeek
        result.age = age ?? other.age
        result.bodyWeightKg = bodyWeightKg ?? other.bodyWeightKg
        if injuries.isEmpty { result.injuries = other.injuries }
        if benchmarks.isEmpty { result.benchmarks = other.benchmarks }
        result.split = split ?? other.split
        if focus.isEmpty { result.focus = other.focus }
        if equipment.isEmpty { result.equipment = other.equipment }
        result.sessionMinutes = sessionMinutes ?? other.sessionMinutes
        result.sex = sex ?? other.sex
        result.heightCm = heightCm ?? other.heightCm
        result.targetWeightKg = targetWeightKg ?? other.targetWeightKg
        result.endurance = EnduranceBenchmarks(
            fiveKSeconds: endurance.fiveKSeconds ?? other.endurance.fiveKSeconds,
            maxPushUps: endurance.maxPushUps ?? other.endurance.maxPushUps,
            maxPullUps: endurance.maxPullUps ?? other.endurance.maxPullUps,
            plankSeconds: endurance.plankSeconds ?? other.endurance.plankSeconds)
        result.saysNoLimitations = saysNoLimitations || other.saysNoLimitations
        if disciplines.isEmpty { result.disciplines = other.disciplines }
        return result
    }

    public var isEmpty: Bool { recognizedCount == 0 }

    /// Plausibility limits shared by the parser and the AI validator.
    public static let daysRange = 1...7
    public static let ageRange = 13...100
    public static let bodyWeightRange = 30.0...250.0
    public static let benchmarkWeightRange = 1.0...500.0
    public static let benchmarkRepsRange = 1...30
}

/// Deterministic German text → `OnboardingProfile`. Used offline, without an account
/// (no user JWT for the AI) and whenever the AI is unavailable. Conservative on purpose:
/// a weight without reps counts as a single rep, so start weights are never overestimated.
public enum OnboardingTextParser {
    static let numberWords: [String: Int] = [
        "ein": 1, "eins": 1, "einem": 1, "einen": 1, "eine": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5,
        "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "zwölf": 12,
    ]

    /// Spoken exercise names → stable library keys (longest phrases first).
    static let exerciseKeywords: [(String, String)] = [
        ("kurzhantel-bankdrücken", "Dumbbell Bench Press"), ("kurzhantel bankdrücken", "Dumbbell Bench Press"),
        ("schrägbankdrücken", "Incline Bench Press"), ("schrägbank", "Incline Bench Press"),
        ("bankdrücken", "Bench Press"), ("bench press", "Bench Press"), ("bankdruck", "Bench Press"),
        ("rumänisches kreuzheben", "Romanian Deadlift"), ("kreuzheben", "Deadlift"), ("deadlift", "Deadlift"),
        ("kniebeugen", "Squat"), ("kniebeuge", "Squat"), ("squats", "Squat"), ("squat", "Squat"),
        ("beinpresse", "Leg Press"), ("schulterdrücken", "Overhead Press"), ("überkopfdrücken", "Overhead Press"),
        ("military press", "Overhead Press"), ("latzug", "Lat Pulldown"), ("langhantelrudern", "Barbell Row"),
        ("rudern", "Seated Cable Row"), ("hip thrust", "Hip Thrust"), ("bizepscurls", "Barbell Curl"), ("curls", "Barbell Curl"),
    ]

    public static func parse(_ raw: String, library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> OnboardingProfile {
        let text = normalize(raw)
        var profile = OnboardingProfile()
        profile.goal = goal(in: text)
        profile.experience = experience(in: text)
        profile.location = location(in: text)
        profile.daysPerWeek = days(in: text)
        profile.age = age(in: text)
        profile.bodyWeightKg = bodyWeight(in: text)
        profile.injuries = injuries(in: text)
        profile.benchmarks = benchmarks(in: text, library: library, bareWeights: false)
        profile.split = split(in: text)
        profile.focus = focus(in: text, split: profile.split)
        profile.equipment = equipment(in: text)
        profile.sessionMinutes = sessionMinutes(in: text)
        return profile
    }

    static func split(in text: String) -> PlanSplit? {
        if text.contains("arnold") { return .arnold }
        if text.contains("push pull") || text.contains("push/pull") || text.contains("push-pull") || text.contains(" ppl") {
            return .pushPullLegs
        }
        if text.contains("upper lower") || text.contains("ober- und unterkörper") || text.contains("oberkörper/unterkörper")
            || text.contains("oberkörper und unterkörper") || text.contains("oberkörper-unterkörper") || text.contains("ok/uk") {
            return .upperLower
        }
        if text.contains("ganzkörper") || text.contains("full body") || text.contains("fullbody") { return .fullBody }
        return nil
    }

    static func focus(in text: String, split: PlanSplit?) -> [SubGoal] {
        var result: [SubGoal] = []
        let emphasis = ["fokus", "schwerpunkt", "vor allem", "mehr ", "besonders", "breiter", "stärker"]
        func near(_ words: [String]) -> Bool {
            words.contains { word in
                guard let range = text.range(of: word) else { return false }
                let window = text[text.index(range.lowerBound, offsetBy: -min(30, text.distance(from: text.startIndex, to: range.lowerBound)))..<range.upperBound]
                return emphasis.contains { window.contains($0) } || text.contains("\(word) fokus") || text.contains("\(word)-fokus")
            }
        }
        if split != .upperLower, near(["oberkörper", "brust und arme", "arme", "schultern", "v-form"]) { result.append(.upperBody) }
        if split != .upperLower, near(["beine", "po ", "hintern", "glutes", "unterkörper"]) { result.append(.legsGlutes) }
        if text.contains("core") || text.contains("bauch") || text.contains("sixpack") { result.append(.coreStrength) }
        if text.contains("haltung") || text.contains("dysbalance") || text.contains("rundrücken") { result.append(.posture) }
        return result
    }

    static func equipment(in text: String) -> [AvailableEquipment] {
        var result: [AvailableEquipment] = []
        func add(_ item: AvailableEquipment, _ words: [String]) {
            if words.contains(where: text.contains), !result.contains(item) { result.append(item) }
        }
        add(.dumbbells, ["kurzhantel", "dumbbell"])
        add(.barbell, ["langhantel", "barbell"])
        add(.bench, ["hantelbank", "bank "])
        add(.rack, ["rack", "ständer", "squat rack"])
        add(.pullUpBar, ["klimmzugstange", "klimmzug-stange", "reck "])
        add(.dipBars, ["barren", "dipstation", "dip-station"])
        add(.cables, ["kabelzug", "seilzug"])
        add(.machines, ["maschinen"])
        return result
    }

    static func sessionMinutes(in text: String) -> Int? {
        if let match = text.firstMatch(of: /(\d{2,3})\s*(?:min|minuten)/), let value = Int(match.1), (15...180).contains(value) {
            return value
        }
        if text.contains("anderthalb stunden") || text.contains("eineinhalb stunden") { return 90 }
        if text.contains("halbe stunde") { return 30 }
        if text.contains("eine stunde") || text.contains("1 stunde") { return 60 }
        return nil
    }

    static func normalize(_ text: String) -> String {
        var t = GermanNumbers.digits(in: text.lowercased())
        t = t.replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "kilogramm", with: "kg")
            .replacingOccurrences(of: "kilo ", with: "kg ").replacingOccurrences(of: "kilos", with: "kg")
            .replacingOccurrences(of: "zu hause", with: "zuhause")
        if t.hasSuffix("kilo") { t = String(t.dropLast(4)) + "kg" }
        // "82 Kilo," / "82 Kilogramm." – not "Kilometer".
        t = t.replacing(/kilo(?:gramm|s)?\b/) { _ in "kg" }
        // Decimal comma → dot inside numbers ("82,5" → "82.5").
        t = t.replacing(/(\d),(\d)/) { "\($0.1).\($0.2)" }
        return " " + t + " "
    }

    static func number(_ token: Substring) -> Int? {
        Int(token) ?? numberWords[String(token)]
    }

    static func firstIndex(of words: [String], in text: String) -> String.Index? {
        words.compactMap { text.range(of: $0)?.lowerBound }.min()
    }

    static func goal(in text: String) -> OnboardingGoal? {
        let candidates: [(OnboardingGoal, String.Index?)] = [
            (.muscle, firstIndex(of: ["muskelaufbau", "muskeln aufbauen", "muskeln", "masse", "zunehmen", "aufbauen"], in: text)),
            (.strength, firstIndex(of: ["stärker", "staerker", "maximalkraft", "kraft", "powerlifting", "schwerer"], in: text)),
            (.fitness, firstIndex(of: ["fit ", "fitter", "gesund", "abnehmen", "abnehm", "definition", "in form", "ausdauer"], in: text)),
        ]
        return candidates.compactMap { goal, index in index.map { (goal, $0) } }.min { $0.1 < $1.1 }?.0
    }

    static func experience(in text: String) -> ExperienceLevel? {
        if let match = text.firstMatch(of: /seit\s+(\d+|einem|einen|zwei|drei|vier|fünf|sechs|sieben|acht|zehn)\s+(monat|jahr)/) {
            let value = number(match.1) ?? 1
            if match.2 == "monat" { return value >= 12 ? .oneToThreeYears : .underOneYear }
            switch value {
            case ..<1: return .underOneYear
            case 1...3: return .oneToThreeYears
            default: return .moreThanThreeYears
            }
        }
        if text.contains("halben jahr") || text.contains("paar monat") || text.contains("wenigen monat") || text.contains("seit kurzem") {
            return .underOneYear
        }
        if text.contains("paar jahre") || text.contains("paar jahren") { return .oneToThreeYears }
        if text.contains("anfänger") || text.contains("einsteiger") || text.contains("gerade angefangen")
            || text.contains("noch nie") || text.contains("neu im") || text.contains(" neu ") { return .new }
        if text.contains("fortgeschritten") { return .oneToThreeYears }
        if text.contains("erfahren") || text.contains("jahrelang") || text.contains("profi") { return .moreThanThreeYears }
        return nil
    }

    static func location(in text: String) -> TrainingLocation? {
        let gym = firstIndex(of: ["gym", "fitnessstudio", "studio", "mcfit", "fitness-studio"], in: text)
        let home = firstIndex(of: ["zuhause", "daheim", "home", "heimtraining", "wohnzimmer"], in: text)
        switch (gym, home) {
        case let (g?, h?): return g < h ? .gym : .home
        case (_?, nil): return .gym
        case (nil, _?): return .home
        default: return nil
        }
    }

    static func days(in text: String) -> Int? {
        let pattern = /(\d|ein|zwei|drei|vier|fünf|sechs|sieben)\s*(?:mal|x|tage|trainingstage|einheiten)\s*(?:pro|die|in der|jede|a|im)?\s*woche/
        if let match = text.firstMatch(of: pattern), let value = number(match.1) {
            return OnboardingProfile.daysRange.contains(value) ? value : nil
        }
        if let match = text.firstMatch(of: /(\d|zwei|drei|vier|fünf|sechs)\s*(?:trainingstage|mal\s+training)/), let value = number(match.1) {
            return OnboardingProfile.daysRange.contains(value) ? value : nil
        }
        return nil
    }

    static func age(in text: String) -> Int? {
        let patterns: [Regex<(Substring, Substring)>] = [/(\d{2})\s*jahre\s+alt/, /ich bin\s+(\d{2})(?![\d.]|\s*(?:kg|cm|mal|x))/, /(\d{2})\s*jahre(?!\s*(?:training|trainiere|lang))(?=[\s,.])/]
        for pattern in patterns {
            for match in text.matches(of: pattern) {
                // "seit 12 Jahren" is training experience, not age.
                let before = text[..<match.range.lowerBound].suffix(6)
                if before.contains("seit") { continue }
                if let value = Int(match.1), OnboardingProfile.ageRange.contains(value) { return value }
            }
        }
        return nil
    }

    static func bodyWeight(in text: String) -> Double? {
        let patterns: [Regex<(Substring, Substring)>] = [
            /(?:wiege|gewicht|körpergewicht|wiegt)\D{0,15}?(\d{2,3}(?:\.\d)?)\s*kg/,
            /(?:ich bin|bin)\s+(\d{2,3}(?:\.\d)?)\s*kg/,
            /(\d{2,3}(?:\.\d)?)\s*kg\s+(?:schwer|körpergewicht)/,
        ]
        for pattern in patterns {
            if let match = text.firstMatch(of: pattern), let value = Double(match.1),
               OnboardingProfile.bodyWeightRange.contains(value) { return value }
        }
        return nil
    }

    static func injuries(in text: String) -> [Injury] {
        if text.contains("keine verletzung") || text.contains("keine beschwerden") || text.contains("keine einschränkung") { return [] }
        // Exercise names hide body parts ("Bankdrücken" contains "rücken", "Schulterdrücken" "schulter").
        let t = text.replacingOccurrences(of: "schulterdrücken", with: "#").replacingOccurrences(of: "drücken", with: "#")
            .replacingOccurrences(of: "kniebeuge", with: "#")
        let map: [(String, Injury)] = [("schulter", .shoulder), ("knie", .knee), ("rücken", .lowerBack), ("bandscheibe", .lowerBack),
                                       ("lws", .lowerBack), ("ellbogen", .elbow), ("ellenbogen", .elbow), ("handgelenk", .wrist)]
        // In the order they were mentioned.
        let found = map.compactMap { word, injury in t.range(of: word).map { ($0.lowerBound, injury) } }.sorted { $0.0 < $1.0 }
        return found.reduce(into: [Injury]()) { if !$0.contains($1.1) { $0.append($1.1) } }
    }

    /// - Parameter bareWeights: a number right after an exercise is its weight even without "kg"
    ///   (the strength question of the guided onboarding: "Kniebeuge 120").
    static func benchmarks(in text: String, library: [ExerciseDefinition], bareWeights: Bool) -> [OnboardingBenchmark] {
        let known = Set(library.map(\.name))
        // Find each exercise mention once (longest keyword wins at a position).
        var mentions: [(range: Range<String.Index>, key: String)] = []
        for (word, key) in exerciseKeywords where known.contains(key) {
            var searchStart = text.startIndex
            while let range = text.range(of: word, range: searchStart..<text.endIndex) {
                if !mentions.contains(where: { $0.range.overlaps(range) }) { mentions.append((range, key)) }
                searchStart = range.upperBound
            }
        }
        mentions.sort { $0.range.lowerBound < $1.range.lowerBound }

        var result: [OnboardingBenchmark] = []
        for (index, mention) in mentions.enumerated() {
            let end = index + 1 < mentions.count ? mentions[index + 1].range.lowerBound : text.endIndex
            let after = String(text[mention.range.upperBound..<end].prefix(60))
            // "80 kg Bankdrücken": a weight before the name only for the first lift – later ones would
            // otherwise take the previous lift's weight.
            let before = index == 0 ? String(text[text.startIndex..<mention.range.lowerBound].suffix(25)) : ""
            var weight = after.firstMatch(of: /(\d{1,3}(?:\.\d+)?)\s*kg/).flatMap { Double($0.1) }
                ?? before.firstMatch(of: /(\d{1,3}(?:\.\d+)?)\s*kg/).flatMap { Double($0.1) }
            // "Kniebeuge 100 mal 5" = 100 kg × 5.
            if weight == nil, bareWeights, let pair = after.firstMatch(of: /^\D{0,12}?\b(\d{2,3}(?:\.\d+)?)\s*(?:mal|x)\s*\d{1,2}\b/) {
                weight = Double(pair.1)
            }
            if weight == nil, bareWeights,
               let bare = after.firstMatch(of: /^\D{0,12}?\b(\d{2,3}(?:\.\d+)?)\b(?!\s*(?:wiederholungen|wdh|reps|mal\b|x\b|klimmz|liegest|sekunden|minuten))/) {
                weight = Double(bare.1)
            }
            guard let weight, OnboardingProfile.benchmarkWeightRange.contains(weight) else { continue }
            var reps = 1
            if let repsMatch = after.firstMatch(of: /(?:x|mal|für)\s*(\d{1,2})|(\d{1,2})\s*(?:wiederholungen|wdh|reps|mal)/) {
                reps = Int(repsMatch.1 ?? repsMatch.2 ?? "1") ?? 1
            }
            reps = min(max(reps, 1), OnboardingProfile.benchmarkRepsRange.upperBound)
            if !result.contains(where: { $0.exerciseKey == mention.key }) {
                result.append(OnboardingBenchmark(exerciseKey: mention.key, weightKg: weight, reps: reps))
            }
        }
        return result
    }
}

public extension GeminiResponseValidator {
    /// `onboarding_profile`: every field optional; invalid or implausible fields are dropped
    /// (never guessed), unknown exercises are ignored. Throws only for malformed JSON or an
    /// answer without a single usable fact.
    static func validateOnboardingProfile(_ data: Data, library: [ExerciseDefinition] = ExerciseLibrary.exercises) throws -> OnboardingProfile {
        let result = try unwrapEnvelope(data)
        var profile = OnboardingProfile()
        profile.goal = (result["goal"] as? String).flatMap { OnboardingGoal(rawValue: $0.lowercased()) }
        profile.experience = (result["experience_level"] as? String).flatMap(ExperienceLevel.init(wireValue:))
        profile.location = (result["training_location"] as? String).flatMap { TrainingLocation(rawValue: $0.lowercased()) }
            .flatMap { $0 == .other ? nil : $0 }
        profile.daysPerWeek = integer(result["days_per_week"]).flatMap { OnboardingProfile.daysRange.contains($0) ? $0 : nil }
        profile.age = integer(result["age"]).flatMap { OnboardingProfile.ageRange.contains($0) ? $0 : nil }
        profile.bodyWeightKg = decimal(result["body_weight_kg"]).flatMap { OnboardingProfile.bodyWeightRange.contains($0) ? $0 : nil }
        profile.injuries = ((result["injuries"] as? [Any]) ?? []).compactMap { ($0 as? String).flatMap { Injury(rawValue: $0) } }
            .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        let known = Dictionary(library.map { ($0.name.lowercased(), $0.name) }, uniquingKeysWith: { first, _ in first })
        profile.benchmarks = ((result["benchmarks"] as? [Any]) ?? []).prefix(6).compactMap { raw in
            guard let item = raw as? [String: Any],
                  let key = (item["exercise_key"] as? String).flatMap({ known[$0.trimmingCharacters(in: .whitespaces).lowercased()] }),
                  let weight = decimal(item["weight_kg"]), OnboardingProfile.benchmarkWeightRange.contains(weight)
            else { return nil }
            let reps = integer(item["reps"]).map { min(max($0, 1), OnboardingProfile.benchmarkRepsRange.upperBound) } ?? 1
            return OnboardingBenchmark(exerciseKey: key, weightKg: weight, reps: reps)
        }
        guard !profile.isEmpty else { throw GeminiValidationError.emptyResult }
        return profile
    }

    private static func decimal(_ value: Any?) -> Double? {
        guard let value, !(value is NSNull) else { return nil }
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite { return number.doubleValue }
        if let string = value as? String { return Double(string.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    private static func integer(_ value: Any?) -> Int? {
        decimal(value).flatMap { $0 == $0.rounded() ? Int($0) : nil }
    }
}

public extension OnboardingProfile {
    /// The recognised lifts as profile benchmarks (unknown exercise keys are skipped).
    func strengthBenchmarks(library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> [StrengthBenchmark] {
        benchmarks.compactMap { benchmark in
            library.first { $0.name == benchmark.exerciseKey }
                .map { StrengthBenchmark(exerciseId: $0.id, weight: benchmark.weightKg, reps: benchmark.reps) }
        }
    }
}
