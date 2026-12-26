import Observation
import SwiftUI
import InstanTrainKit

/// The second job of the exercise block: changing the exercise by voice or by a photo of the machine.
///
/// Voice: the microphone runs until "Fertig" (pauses are fine). The **whole** text then goes to one AI
/// call (text only, never audio) – it understands corrections and English names the German recogniser
/// misspelt; an exercise the library does not know comes back as a new, own exercise. Without AI (offline,
/// error) the device matcher (`ExerciseChangeMatcher.fromSpeech`) decides.
///
/// Photo: the block itself becomes the camera field. The machine's printed name is read on the
/// device first (`MachineLabelReader` + `fromLabel`). Only when that finds nothing and the user
/// agreed once (`photoConsentKey`), the photo goes to the AI – scaled down, faces hidden and metadata
/// dropped on the device (`PhotoPrivacy`). Without consent only the read text may go to the AI.
///
/// Every answer must be an exercise of the library (validated in the Kit), and it is always a
/// proposal first – nothing changes until "Übernehmen".
@MainActor
@Observable
final class ExerciseChangeFlow {
    enum Phase: Equatable {
        case idle
        case listening
        /// The block is a live camera field.
        case camera
        /// Reading the photo / asking the AI.
        case working(String)
        /// May the photo go to the AI? Asked once, inside the block (no pop-up).
        case photoConsent
        case proposal(ExerciseChangeProposal)
        case notFound(String)
    }

    /// `true` = machine photos may go to the AI (faces hidden), `false` = device only, missing = not asked yet.
    static let photoConsentKey = "consent.aiMachinePhotos"

    private(set) var phase: Phase = .idle
    /// The machine photo of this change – saved for the new exercise on "Übernehmen".
    private(set) var photo: UIImage?
    let speech = SpeechOnboardingService()

    @ObservationIgnored private let defaults: UserDefaults
    /// Bumped on every new start/cancel: answers of an older run are dropped.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var pendingLines: [String] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isActive: Bool { phase != .idle }

    var photoConsent: Bool? { defaults.object(forKey: Self.photoConsentKey) as? Bool }

    // MARK: Voice

    /// Keeps a photo taken in this change (e.g. "Maschine nicht erkannt → einsprechen").
    func startListening() async {
        run += 1
        let current = run
        speech.reset()
        phase = .listening
        await speech.start()
        // Cancelled while iOS asked for the microphone → don't keep listening in the background.
        guard current == run, phase == .listening else {
            speech.stop()
            return
        }
        switch speech.state {
        case .denied:
            phase = .notFound("Ohne Mikrofon geht das nicht – erlaube es in den iOS-Einstellungen oder nutze „Wechseln“.")
        case .unavailable(let message):
            phase = .notFound(message)
        default:
            break
        }
    }

    func finishListening(current: ExerciseDefinition?, library: [ExerciseDefinition], gemini: GeminiService, userId: UUID) async {
        guard phase == .listening else { return }
        let thisRun = run
        // Waits for the last spoken words.
        let text = await speech.finish()
        guard thisRun == run, phase == .listening else { return }
        guard !text.isEmpty else {
            phase = .notFound("Ich habe nichts gehört. Sag z. B. „Schrägbankdrücken mit 30 Kilo“.")
            return
        }
        let onDevice = ExerciseChangeMatcher.fromSpeech(text, current: current, library: library)
        await askAI(text: text, library: library, gemini: gemini, userId: userId, fallback: onDevice,
                    notFound: "Die Übung habe ich nicht erkannt. Versuch es mit dem Namen oder nutze „Wechseln“.")
    }

    // MARK: Photo

    func openCamera() {
        run += 1
        speech.stop()
        photo = nil
        phase = .camera
    }

    func read(photo image: UIImage, library: [ExerciseDefinition], gemini: GeminiService) async {
        run += 1
        let current = run
        speech.stop()
        photo = image
        phase = .working("Ich lese das Schild der Maschine …")
        let lines = await MachineLabelReader.lines(in: image)
        guard current == run else { return }
        if let proposal = ExerciseChangeMatcher.fromLabel(lines, library: library) {
            phase = .proposal(proposal)
            return
        }
        pendingLines = lines
        guard gemini.isAvailable else {
            phase = .notFound(lines.isEmpty
                ? "Auf dem Foto ist kein Name zu lesen. Sprich ein, was du machst – das Foto bleibt dabei."
                : "Die Maschine kenne ich noch nicht. Sprich ein, was du machst – das Foto bleibt dabei.")
            return
        }
        switch photoConsent {
        case true?: await analysePhoto(library: library, gemini: gemini)
        case false?: await analyseTextOnly(library: library, gemini: gemini)
        case nil: phase = .photoConsent
        }
    }

    /// The answer to the one-time question in the block.
    func answerPhotoConsent(_ allowed: Bool, library: [ExerciseDefinition], gemini: GeminiService) async {
        defaults.set(allowed, forKey: Self.photoConsentKey)
        if allowed {
            await analysePhoto(library: library, gemini: gemini)
        } else {
            await analyseTextOnly(library: library, gemini: gemini)
        }
    }

    func cancel() {
        run += 1
        speech.stop()
        speech.reset()
        phase = .idle
        photo = nil
        pendingLines = []
    }

    /// Previews only.
    func preview(_ phase: Phase) { self.phase = phase }

    // MARK: AI

    private func analysePhoto(library: [ExerciseDefinition], gemini: GeminiService) async {
        guard let photo else { return }
        run += 1
        let current = run
        let notFound = "Die Maschine habe ich nicht sicher erkannt. Sprich ein, was du machst – das Foto bleibt dabei."
        phase = .working("Gesichter werden unkenntlich gemacht …")
        guard let prepared = await PhotoPrivacy.prepareForAI(photo), current == run else {
            if current == run { phase = .notFound(notFound) }
            return
        }
        phase = .working("Die KI schaut sich die Maschine an …")
        let selectable = library.filter(\.isSelectable)
        do {
            let answer = try await gemini.machinePhoto(prepared.jpeg, labelText: pendingLines.joined(separator: " "),
                                                       exerciseKeys: selectable.map(\.name))
            guard current == run else { return }
            guard let exercise = selectable.first(where: { $0.name == answer.exerciseKey }) else {
                phase = .notFound(notFound)
                return
            }
            phase = .proposal(ExerciseChangeProposal(exercise: exercise, setup: answer.setup, source: .ai))
        } catch {
            if current == run { phase = .notFound(Self.message(for: error, fallback: notFound)) }
        }
    }

    private func analyseTextOnly(library: [ExerciseDefinition], gemini: GeminiService) async {
        guard !pendingLines.isEmpty else {
            phase = .notFound("Auf dem Foto ist kein Name zu lesen. Sprich ein, was du machst – das Foto bleibt dabei.")
            return
        }
        await askAI(text: pendingLines.joined(separator: " "), library: library, gemini: gemini, userId: nil, fallback: nil,
                    notFound: "Die Maschine kenne ich noch nicht. Sprich ein, was du machst – das Foto bleibt dabei.")
    }

    /// `userId` set = a new exercise may be proposed (voice); `fallback` = the device's reading, used when the AI fails.
    private func askAI(text: String, library: [ExerciseDefinition], gemini: GeminiService, userId: UUID?,
                       fallback: ExerciseChangeProposal?, notFound: String) async {
        guard gemini.isAvailable else {
            phase = fallback.map { .proposal($0) } ?? .notFound(notFound)
            return
        }
        run += 1
        let current = run
        phase = .working("Ich suche die passende Übung …")
        let selectable = library.filter(\.isSelectable)
        do {
            let answer = try await gemini.exerciseChange(text, exerciseKeys: selectable.map(\.name))
            guard current == run else { return }
            if let suggestion = answer.newExercise {
                // Already the user's own exercise under that name? Use it instead of a duplicate.
                if let known = library.first(where: { $0.title.localizedCaseInsensitiveCompare(suggestion.name) == .orderedSame }) {
                    phase = .proposal(ExerciseChangeProposal(exercise: known, weight: answer.weight, reps: answer.reps,
                                                             setup: answer.setup, source: .ai))
                } else if let userId {
                    phase = .proposal(.new(suggestion, userId: userId, weight: answer.weight, reps: answer.reps, setup: answer.setup))
                } else {
                    phase = fallback.map { .proposal($0) } ?? .notFound(notFound)
                }
                return
            }
            guard let exercise = selectable.first(where: { $0.name == answer.exerciseKey }) else {
                phase = .notFound(notFound)
                return
            }
            phase = .proposal(ExerciseChangeProposal(exercise: exercise, weight: answer.weight, reps: answer.reps,
                                                     setup: answer.setup, source: .ai))
        } catch {
            guard current == run else { return }
            phase = fallback.map { .proposal($0) } ?? .notFound(Self.message(for: error, fallback: notFound))
        }
    }

    private static func message(for error: Error, fallback: String) -> String {
        if case GeminiServiceError.rateLimited = error { return "Die KI ist gerade ausgelastet. Versuch es gleich noch mal – oder sprich ein." }
        return fallback
    }
}
