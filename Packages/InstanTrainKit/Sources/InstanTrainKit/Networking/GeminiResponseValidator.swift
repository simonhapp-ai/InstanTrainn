import Foundation

public enum GeminiTask: String, Codable, Sendable {
    case exerciseAlternatives = "exercise_alternatives"
    /// Short explanation for a training / biology question ("Verstehen").
    case explain
    /// Spoken/typed onboarding text → structured profile (goal, days, known lifts …).
    case onboardingProfile = "onboarding_profile"
    /// Spoken change or machine-label text (OCR) → one exercise of the library (+ optional weight, reps, setup).
    case exerciseChange = "exercise_change"
    /// Photo of a machine (scaled down, faces hidden on the device, only with consent) → one exercise.
    case machinePhoto = "machine_photo"
}

/// An exercise the library does not know yet – the AI named it, the app creates it as the user's own.
public struct NewExerciseSuggestion: Hashable, Sendable {
    public var name: String
    public var muscleGroup: MuscleGroup
    public var equipment: Equipment

    public init(name: String, muscleGroup: MuscleGroup, equipment: Equipment) {
        self.name = name
        self.muscleGroup = muscleGroup
        self.equipment = equipment
    }
}

/// Validated AI answer for changing the running exercise. `exerciseKey` is always one the app offered –
/// or `newExerciseKey` with `newExercise` when nothing in the library fits.
public struct ExerciseChangeAnswer: Hashable, Sendable {
    public static let newExerciseKey = "NEW"
    public var exerciseKey: String
    public var newExercise: NewExerciseSuggestion?
    public var weight: Double?
    public var reps: Int?
    public var setup: String?
    /// Machine photos only: how sure the model is (the app ignores answers below 0.5).
    public var confidence: Double?

    public init(exerciseKey: String, weight: Double? = nil, reps: Int? = nil, setup: String? = nil, confidence: Double? = nil) {
        self.exerciseKey = exerciseKey
        self.weight = weight
        self.reps = reps
        self.setup = setup
        self.confidence = confidence
    }
}

/// Validated AI explanation. `related` only contains titles the app offered.
public struct ExplainAnswer: Hashable, Sendable {
    public var answer: String
    public var related: [String]

    public init(answer: String, related: [String]) {
        self.answer = answer
        self.related = related
    }
}

/// Request body for the `gemini-parser` Supabase Edge Function.
public struct GeminiParserRequest: Codable, Hashable, Sendable {
    public var task: GeminiTask
    public var input: String
    /// Only for `exercise_alternatives`: the exercise names the app accepts as answers.
    public var candidates: [String]?
    /// Only for `machine_photo`: base64 JPEG (scaled down, faces hidden on the device).
    public var image: String?

    public init(task: GeminiTask, input: String, candidates: [String]? = nil, image: String? = nil) {
        self.task = task
        self.input = input
        self.candidates = candidates
        self.image = image
    }

    /// Whole spoken answers are evaluated – never only the first part.
    public static let maxInputLength = 4_000
    public static let maxCandidates = 250
}

public struct ExerciseAlternativeSuggestion: Codable, Hashable, Sendable {
    public var exercise: String
    public var reason: String
    public var confidence: Double

    public init(exercise: String, reason: String, confidence: Double) {
        self.exercise = exercise
        self.reason = reason
        self.confidence = confidence
    }
}

public enum GeminiValidationError: Error, Equatable, Sendable {
    case malformedJSON
    case missingField(String)
    case invalidValue(String)
    case emptyResult
    case serviceError(code: String, message: String)
}

/// AI output is never trusted: every response is decoded and validated here
/// before anything reaches the UI.
public enum GeminiResponseValidator {
    public static let maxItems = 20

    /// Validates alternatives and keeps only exercises from `allowedNames` (case-insensitive).
    public static func validateExerciseAlternatives(_ data: Data, allowedNames: [String]) throws -> [ExerciseAlternativeSuggestion] {
        let result = try unwrapEnvelope(data)
        guard let rawList = result["alternatives"] else { throw GeminiValidationError.missingField("alternatives") }
        guard let list = rawList as? [Any] else { throw GeminiValidationError.invalidValue("alternatives") }
        let allowed = Dictionary(allowedNames.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })

        var seen = Set<String>()
        let validated: [ExerciseAlternativeSuggestion] = try list.prefix(maxItems).compactMap { raw in
            guard let item = raw as? [String: Any] else { throw GeminiValidationError.invalidValue("alternative") }
            guard let name = item["exercise"] as? String else { throw GeminiValidationError.missingField("exercise") }
            guard let confidenceValue = item["confidence"], let confidence = number(confidenceValue),
                  (0...1).contains(confidence)
            else { throw GeminiValidationError.invalidValue("confidence") }
            let reason = (item["reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // Unknown exercises are dropped, not shown: the app only offers what it can track.
            guard let canonical = allowed[name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()],
                  seen.insert(canonical).inserted
            else { return nil }
            return ExerciseAlternativeSuggestion(exercise: canonical, reason: String(reason.prefix(140)), confidence: confidence)
        }
        guard !validated.isEmpty else { throw GeminiValidationError.emptyResult }
        return validated.sorted { $0.confidence > $1.confidence }
    }

    public static let maxAnswerLength = 1_500

    /// Validates an explanation: non-empty text of bounded length, related titles restricted to `allowedTitles`.
    public static func validateExplain(_ data: Data, allowedTitles: [String]) throws -> ExplainAnswer {
        let result = try unwrapEnvelope(data)
        guard let rawAnswer = result["answer"] else { throw GeminiValidationError.missingField("answer") }
        guard let answer = (rawAnswer as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty else {
            throw GeminiValidationError.invalidValue("answer")
        }
        guard answer.count <= maxAnswerLength else { throw GeminiValidationError.invalidValue("answer.length") }
        let allowed = Dictionary(allowedTitles.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        let related = ((result["related"] as? [Any]) ?? [])
            .compactMap { ($0 as? String).flatMap { allowed[$0.trimmingCharacters(in: .whitespaces).lowercased()] } }
        var seen = Set<String>()
        let unique = related.filter { seen.insert($0).inserted }
        return ExplainAnswer(answer: answer, related: Array(unique.prefix(3)))
    }

    /// Validates an exercise change: unknown exercises are rejected, implausible numbers and long
    /// setup texts dropped (never guessed).
    public static func validateExerciseChange(_ data: Data, allowedKeys: [String]) throws -> ExerciseChangeAnswer {
        let result = try unwrapEnvelope(data)
        guard let rawKey = result["exercise_key"] as? String else { throw GeminiValidationError.missingField("exercise_key") }
        let allowed = Dictionary(allowedKeys.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        let trimmedKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        var answer: ExerciseChangeAnswer
        if trimmedKey == ExerciseChangeAnswer.newExerciseKey {
            guard let raw = result["new_exercise"] as? [String: Any],
                  let name = (raw["name"] as? String)?.split(whereSeparator: \.isWhitespace).joined(separator: " "),
                  (2...80).contains(name.count),
                  let muscle = (raw["muscle_group"] as? String).flatMap(MuscleGroup.init(rawValue:)) else {
                throw GeminiValidationError.invalidValue("new_exercise")
            }
            let equipment = (raw["equipment"] as? String).flatMap(Equipment.init(rawValue:)) ?? .other
            answer = ExerciseChangeAnswer(exerciseKey: trimmedKey)
            answer.newExercise = NewExerciseSuggestion(name: name, muscleGroup: muscle, equipment: equipment)
        } else {
            guard let key = allowed[trimmedKey.lowercased()] else { throw GeminiValidationError.invalidValue("exercise_key") }
            answer = ExerciseChangeAnswer(exerciseKey: key)
        }
        if let value = result["weight_kg"], let kg = number(value), (0...500).contains(kg) { answer.weight = kg }
        if let value = result["reps"], let reps = number(value), reps == reps.rounded(), (1...50).contains(reps) { answer.reps = Int(reps) }
        if let setup = (result["setup"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !setup.isEmpty, setup.count <= 60 {
            answer.setup = setup
        }
        return answer
    }

    /// A machine photo answer: like an exercise change, but never weights/reps – and only when the
    /// model is reasonably sure (confidence ≥ 0.5), otherwise it counts as "not recognised".
    public static func validateMachinePhoto(_ data: Data, allowedKeys: [String]) throws -> ExerciseChangeAnswer {
        let result = try unwrapEnvelope(data)
        var answer = try validateExerciseChange(data, allowedKeys: allowedKeys)
        guard answer.newExercise == nil else { throw GeminiValidationError.invalidValue("exercise_key") }
        guard let value = result["confidence"], let confidence = number(value), (0...1).contains(confidence) else {
            throw GeminiValidationError.missingField("confidence")
        }
        guard confidence >= 0.5 else { throw GeminiValidationError.emptyResult }
        answer.weight = nil
        answer.reps = nil
        answer.confidence = confidence
        return answer
    }

    /// Accepts either the edge function envelope `{success, result}` or a bare result object.
    static func unwrapEnvelope(_ data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data), let root = object as? [String: Any] else {
            throw GeminiValidationError.malformedJSON
        }
        if let success = root["success"] as? Bool {
            guard success else {
                let error = root["error"] as? [String: Any]
                throw GeminiValidationError.serviceError(
                    code: error?["code"] as? String ?? "unknown",
                    message: error?["message"] as? String ?? "Unknown error"
                )
            }
            guard let result = root["result"] as? [String: Any] else { throw GeminiValidationError.missingField("result") }
            return result
        }
        return root
    }

    private static func number(_ value: Any) -> Double? {
        if let number = value as? NSNumber {
            // NSNumber wraps JSON booleans too; reject them.
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
            let double = number.doubleValue
            return double.isFinite ? double : nil
        }
        if let string = value as? String { return Double(string.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }
}
