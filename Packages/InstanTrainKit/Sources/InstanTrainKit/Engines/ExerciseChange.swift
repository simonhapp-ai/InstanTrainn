import Foundation

/// A proposed change of the running exercise ("Änderung einsprechen" / "Maschine fotografieren").
/// Always shown to the user first – nothing changes until they accept it.
public struct ExerciseChangeProposal: Hashable, Sendable {
    public enum Source: String, Hashable, Sendable {
        /// Read from the spoken text on the device.
        case speech
        /// Read from the machine's label (text recognition on the device).
        case label
        /// The AI picked the exercise from the library (text only).
        case ai
    }

    public var exercise: ExerciseDefinition
    /// Only when it was said – never guessed.
    public var weight: Double?
    public var reps: Int?
    /// Brand/model or a setting that was said or printed ("Life Fitness", "Sitz 4").
    public var setup: String?
    public var source: Source
    /// Set when the exercise is not in the library yet: it is created as the user's own on "Übernehmen".
    public var newExercise: CustomExercise?

    public init(exercise: ExerciseDefinition, weight: Double? = nil, reps: Int? = nil, setup: String? = nil, source: Source) {
        self.exercise = exercise
        self.weight = weight
        self.reps = reps
        self.setup = setup
        self.source = source
    }

    /// A proposal for an exercise the library does not know (named by the AI) – nothing is saved yet.
    public static func new(_ suggestion: NewExerciseSuggestion, userId: UUID, weight: Double? = nil, reps: Int? = nil,
                           setup: String? = nil) -> ExerciseChangeProposal {
        let custom = CustomExercise(userId: userId, name: suggestion.name, muscleGroup: suggestion.muscleGroup,
                                    equipment: suggestion.equipment)
        var proposal = ExerciseChangeProposal(exercise: custom.definition, weight: weight, reps: reps, setup: setup, source: .ai)
        proposal.newExercise = custom
        return proposal
    }
}

/// Deterministic, on-device reading of a change – the AI is only asked when this finds nothing.
public enum ExerciseChangeMatcher {
    /// Words printed on machines (mostly English) → library keys.
    static let machineLabels: [(String, String)] = [
        ("chest press", "Machine Chest Press"), ("brustpresse", "Machine Chest Press"),
        ("shoulder press", "Machine Shoulder Press"), ("schulterpresse", "Machine Shoulder Press"),
        ("lat pulldown", "Lat Pulldown"), ("pulldown", "Lat Pulldown"), ("pull down", "Lat Pulldown"), ("latzug", "Lat Pulldown"),
        ("leg press", "Leg Press"), ("beinpresse", "Leg Press"),
        ("leg extension", "Leg Extension"), ("beinstrecker", "Leg Extension"),
        ("leg curl", "Leg Curl"), ("beinbeuger", "Leg Curl"),
        ("seated row", "Chest Supported Row"), ("low row", "Seated Cable Row"),
        ("hack squat", "Hack Squat"), ("calf raise", "Calf Raise"), ("calf", "Calf Raise"),
        ("abdominal", "Ab Crunch"), ("ab crunch", "Ab Crunch"),
        ("assisted chin", "Assisted Pull-Up"), ("dip chin", "Assisted Pull-Up"), ("assisted pull", "Assisted Pull-Up"),
    ]

    /// Brands printed on machines → how they are shown.
    static let brands: [(String, String)] = [
        ("life fitness", "Life Fitness"), ("hammer strength", "Hammer Strength"), ("panatta", "Panatta"),
        ("technogym", "Technogym"), ("gym80", "gym80"), ("gym 80", "gym80"), ("matrix", "Matrix"),
        ("cybex", "Cybex"), ("precor", "Precor"), ("nautilus", "Nautilus"), ("star trac", "Star Trac"),
    ]

    /// "an der Maschine" – switching the equipment of the same movement.
    static let equipmentWords: [(String, Equipment)] = [
        ("maschine", .machine), ("kabelzug", .cable), ("kabel", .cable), ("kurzhantel", .dumbbell),
        ("langhantel", .barbell), ("körpergewicht", .bodyweight), ("koerpergewicht", .bodyweight),
    ]

    /// "Ich mach stattdessen Schrägbankdrücken mit 30 kg" · "Statt Bankdrücken Brustpresse, Sitz 4" ·
    /// "Ich mach das an der Maschine".
    public static func fromSpeech(_ raw: String, current: ExerciseDefinition?,
                                  library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> ExerciseChangeProposal? {
        var text = OnboardingTextParser.normalize(raw)
        let setup = settings(in: text)
        // Settings are not sets: "Sitz 4" must not become 4 reps.
        text = text.replacing(/(?:sitz|lehne)\w*\s+(?:auf\s+|stufe\s+)?\d{1,2}\b/) { _ in " " }
        // The last named exercise that isn't the current one ("statt X mach ich Y").
        if let named = WorkoutDictation.parse(text, library: library).last(where: { $0.exercise.id != current?.id }) {
            let first = named.sets.first
            let weight = first?.weight ?? text.firstMatch(of: /(\d{1,3}(?:\.\d{1,2})?)\s*kg/).flatMap { Double($0.1) }
            return ExerciseChangeProposal(exercise: named.exercise, weight: weight.flatMap { (0...500).contains($0) ? $0 : nil },
                                          reps: first?.reps, setup: setup, source: .speech)
        }
        if let label = labelMatch(in: text, library: library), label.id != current?.id {
            return ExerciseChangeProposal(exercise: label, setup: setup, source: .speech)
        }
        if let current, let variant = equipmentVariant(of: current, in: text, library: library) {
            return ExerciseChangeProposal(exercise: variant, setup: setup, source: .speech)
        }
        return nil
    }

    /// Text lines read from a photo of the machine → exercise + brand.
    public static func fromLabel(_ lines: [String], library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> ExerciseChangeProposal? {
        let text = OnboardingTextParser.normalize(lines.joined(separator: " "))
        let brand = brands.first { text.contains($0.0) }?.1
        guard let exercise = labelMatch(in: text, library: library)
                ?? WorkoutDictation.parse(lines.joined(separator: " "), library: library).first?.exercise
        else { return nil }
        return ExerciseChangeProposal(exercise: exercise, setup: brand, source: .label)
    }

    static func labelMatch(in text: String, library: [ExerciseDefinition]) -> ExerciseDefinition? {
        let byName = Dictionary(library.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for (phrase, key) in machineLabels.sorted(by: { $0.0.count > $1.0.count }) where text.contains(phrase) {
            if let exercise = byName[key], exercise.isSelectable { return exercise }
        }
        return nil
    }

    /// The same movement with the named equipment (prefers the same main muscle).
    static func equipmentVariant(of current: ExerciseDefinition, in text: String, library: [ExerciseDefinition]) -> ExerciseDefinition? {
        guard let equipment = equipmentWords.first(where: { text.contains($0.0) })?.1, equipment != current.equipment else { return nil }
        let variants = library.filter {
            $0.isSelectable && $0.equipment == equipment && $0.movementPattern == current.movementPattern && $0.id != current.id
        }
        return variants.first { $0.muscleGroup == current.muscleGroup } ?? variants.first
    }

    /// "Sitz 4" / "Sitzhöhe 5" / "Lehne 2" – settings that were said, as they were said.
    static func settings(in text: String) -> String? {
        var parts: [String] = []
        if let match = text.firstMatch(of: /sitz\w*\s+(?:auf\s+|stufe\s+)?(\d{1,2})\b/) { parts.append("Sitz \(match.1)") }
        if let match = text.firstMatch(of: /lehne\w*\s+(?:auf\s+|stufe\s+)?(\d{1,2})\b/) { parts.append("Lehne \(match.1)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
