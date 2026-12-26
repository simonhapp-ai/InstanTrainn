import Foundation

/// A set read from dictation (weight nil = body weight / not said).
public struct DictatedSet: Hashable, Sendable {
    public var weight: Double?
    public var reps: Int

    public init(weight: Double?, reps: Int) {
        self.weight = weight
        self.reps = reps
    }
}

/// One exercise read from dictation, with its sets.
public struct DictatedExercise: Hashable, Sendable, Identifiable {
    public var id: UUID { exercise.id }
    public var exercise: ExerciseDefinition
    public var sets: [DictatedSet]

    public init(exercise: ExerciseDefinition, sets: [DictatedSet]) {
        self.exercise = exercise
        self.sets = sets
    }
}

/// Builds a training from spoken text – on the device, no AI:
/// "Bankdrücken 3 mal 10 mit 80, dann Latzug 3 mal 12 mit 55 und Klimmzüge 3 mal 8"
/// "Kniebeuge 100 Kilo 5, 5, 4" · "Seitheben 3 Sätze 12 Wiederholungen 10 kg" · "Kreuzheben 140 mal 5".
public enum WorkoutDictation {
    /// Spoken names → library keys that the library titles don't cover (plural, colloquial).
    static let spokenNames: [(String, String)] = [
        ("klimmzüge", "Pull-Up"), ("klimmzug", "Pull-Up"), ("liegestütze", "Push-Up"), ("liegestützen", "Push-Up"),
        ("bizepscurls", "Dumbbell Curl"), ("bizeps curls", "Dumbbell Curl"), ("kurzhantelcurls", "Dumbbell Curl"),
        ("hammercurls", "Hammer Curl"), ("langhantelcurls", "Barbell Curl"), ("curls", "Dumbbell Curl"),
        ("trizeps", "Triceps Pushdown"), ("butterfly", "Pec Deck"), ("fliegende", "Dumbbell Fly"),
        ("brustpresse", "Machine Chest Press"), ("schulterpresse", "Machine Shoulder Press"),
        ("ausfallschritte", "Reverse Lunge"), ("wadenheben", "Calf Raise"), ("crunches", "Cable Crunch"),
        ("rudern", "Seated Cable Row"), ("kniebeugen", "Squat"), ("squats", "Squat"), ("hackenschmidt", "Hack Squat"),
        ("beinbeuger", "Leg Curl"), ("beinstrecker", "Leg Extension"), ("seitheben", "Lateral Raise"),
    ]

    /// All phrases that name an exercise, longest first (so "kurzhantel-bankdrücken" wins over "bankdrücken").
    static func vocabulary(_ library: [ExerciseDefinition]) -> [(phrase: String, exercise: ExerciseDefinition)] {
        let byName = Dictionary(library.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [(String, ExerciseDefinition)] = []
        func add(_ phrase: String, _ exercise: ExerciseDefinition) {
            let clean = OnboardingTextParser.normalize(phrase).trimmingCharacters(in: .whitespaces)
            guard clean.count >= 4 else { return }
            result.append((clean, exercise))
            if clean.contains("-") { result.append((clean.replacingOccurrences(of: "-", with: " "), exercise)) }
        }
        for exercise in library where exercise.isSelectable {
            add(exercise.title, exercise)
            add(exercise.name, exercise)
            for alias in exercise.aliases { add(alias, exercise) }
        }
        for (phrase, key) in OnboardingTextParser.exerciseKeywords + spokenNames {
            if let exercise = byName[key] { add(phrase, exercise) }
        }
        return result.sorted { $0.0.count > $1.0.count }
    }

    public static func parse(_ raw: String, library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> [DictatedExercise] {
        let text = OnboardingTextParser.normalize(raw)
        // 1. Where exercises are named (non-overlapping, longest phrase first, at word starts).
        var mentions: [(range: Range<String.Index>, exercise: ExerciseDefinition)] = []
        for (phrase, exercise) in vocabulary(library) {
            var searchStart = text.startIndex
            while let range = text.range(of: phrase, range: searchStart..<text.endIndex) {
                searchStart = range.upperBound
                let before = range.lowerBound == text.startIndex ? " " : text[text.index(before: range.lowerBound)]
                guard !before.isLetter, !mentions.contains(where: { $0.range.overlaps(range) }) else { continue }
                mentions.append((range, exercise))
            }
        }
        mentions.sort { $0.range.lowerBound < $1.range.lowerBound }

        // 2. The numbers between one name and the next belong to that exercise.
        var result: [DictatedExercise] = []
        for (index, mention) in mentions.enumerated() {
            let end = index + 1 < mentions.count ? mentions[index + 1].range.lowerBound : text.endIndex
            let segment = String(text[mention.range.upperBound..<end])
            let sets = self.sets(in: segment, exercise: mention.exercise)
            if let last = result.last, last.exercise.id == mention.exercise.id, sets.isEmpty { continue }
            result.append(DictatedExercise(exercise: mention.exercise, sets: sets))
        }
        return result
    }

    /// "3 mal 10 mit 80" · "80 kg 10, 9, 8" · "3 sätze 12 wiederholungen 10 kg" · "140 mal 5" · "3 mal 8".
    static func sets(in segment: String, exercise: ExerciseDefinition) -> [DictatedSet] {
        var text = " " + segment + " "
        var weight: Double?
        if let match = text.firstMatch(of: /(\d{1,3}(?:\.\d{1,2})?)\s*kg/) ?? text.firstMatch(of: /\b(?:mit|bei)\s+(\d{1,3}(?:\.\d{1,2})?)\b/) {
            weight = Double(match.1)
            text.replaceSubrange(match.range, with: " ")
        }
        var setCount = text.firstMatch(of: /(\d{1,2})\s*(?:sätze|saetze|satz|runden)/).flatMap { Int($0.1) }
        var reps = (text.firstMatch(of: /(\d{1,2})\s*(?:wiederholungen|wiederholung|wdh|reps)/)
            ?? text.firstMatch(of: /(?:à|je)\s*(\d{1,2})\b/)).flatMap { Int($0.1) }
        var repList: [Int] = []

        if let match = text.firstMatch(of: /(\d{1,3}(?:\.\d{1,2})?)\s*(?:mal|x|×)\s*(\d{1,2})\b/),
           let first = Double(match.1), let second = Int(match.2) {
            if weight == nil, first > 20 || (exercise.usesWeight && exercise.loadType != .bodyweight && first > 12) {
                // "140 mal 5": weight × reps.
                weight = first
                reps = reps ?? second
            } else {
                // "3 mal 10": sets × reps.
                setCount = setCount ?? Int(first)
                reps = reps ?? second
            }
        } else if reps == nil {
            // "10, 9, 8" or "10 9 8": one set per number.
            repList = text.matches(of: /\b(\d{1,2})\b/).compactMap { Int($0.1) }.filter { (1...50).contains($0) }
            if let setCount, repList.count == 2, repList.contains(setCount) {
                repList.removeAll { $0 == setCount }
            }
        }

        let cleanWeight = weight.flatMap { (0...500).contains($0) ? $0 : nil }
        if !repList.isEmpty, setCount == nil || repList.count > 1 {
            if repList.count == 1, let count = setCount { return Array(repeating: DictatedSet(weight: cleanWeight, reps: repList[0]), count: min(count, 10)) }
            return repList.prefix(10).map { DictatedSet(weight: cleanWeight, reps: $0) }
        }
        guard let reps, (1...50).contains(reps) else { return [] }
        return Array(repeating: DictatedSet(weight: cleanWeight, reps: reps), count: max(1, min(setCount ?? 1, 10)))
    }
}
