@preconcurrency import AVFoundation
import Foundation
import Observation
import Speech
import InstanTrainKit

/// On-device speech → text for the guided voice onboarding (de-DE).
///
/// The microphone runs for the whole conversation; every question gets its own segment
/// (`nextSegment()` waits for the last words and starts a fresh recognition on the same audio stream).
/// Pauses never shorten an answer: iOS 26 uses Apple's dictation engine (`DictationSession`), older systems
/// `SFSpeechRecognizer`, whose silent restarts after a pause are put back together by `TranscriptAssembler`.
/// While no recogniser is connected the audio waits in `AudioFeed`. Same engine as in InstanTrack.
///
/// Privacy: audio never leaves the device and is never stored. Recognition runs on the device
/// whenever the recognizer supports it (`requiresOnDeviceRecognition`); only text is used.
/// Audio/recognition callbacks arrive on background threads, so they are built in `nonisolated`
/// helpers and hop to the main actor with plain values.
@MainActor
@Observable
final class SpeechOnboardingService {
    enum State: Equatable {
        case idle, requesting, listening, paused, finished
        /// Microphone or speech permission was declined → offer typing instead.
        case denied
        case unavailable(String)
    }

    /// Per answer – long enough for a real explanation; the whole text goes to the evaluation.
    static let maxCharacters = 3_000

    /// English gym terms the German recogniser should expect ("Lat Pulldown", "Hip Thrust", "Hyrox" …).
    /// SFSpeechRecognizer takes one locale; contextual strings make it keep these words as said.
    static let vocabulary: [String] = {
        var words: [String] = []
        for exercise in ExerciseLibrary.exercises where exercise.isSelectable {
            for word in [exercise.name] + exercise.aliases where !words.contains(word) && word.count <= 40 {
                words.append(word)
            }
        }
        let extra = ["Hyrox", "Calisthenics", "Push Day", "Pull Day", "Leg Day", "Upper Body", "Lower Body", "Full Body",
                     "PPL", "Split", "Reps", "Sets", "Gym", "Home Gym", "Cardio", "Mobility", "Smith Machine", "Kettlebell",
                     "SkiErg", "Sled Push", "Wall Balls", "Burpees", "Life Fitness", "Technogym", "Gym80", "eGym"]
        return Array((extra + words).prefix(400))
    }()

    /// Microphone + speech recognition together – asked once on a screen that explains why.
    enum Permission: Equatable { case notDetermined, granted, denied }

    private(set) var state: State = .idle
    private(set) var permission: Permission = SpeechOnboardingService.currentPermission()
    /// The answer to the current question so far.
    private(set) var transcript = ""
    /// When the last words arrived (or the question changed) – drives the "nudge" after silence.
    private(set) var lastActivity = Date()
    /// Recent input levels 0…1 for the waveform (newest last).
    private(set) var levels: [Double] = Array(repeating: 0, count: 28)
    private(set) var isOnDevice = false

    private static let language = Locale(identifier: "de-DE")
    @ObservationIgnored private lazy var recognizer = SFSpeechRecognizer(locale: Self.language)
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private let feed = AudioFeed()
    @ObservationIgnored private var assembler = TranscriptAssembler()
    /// `DictationSession` (iOS 26) – `AnyObject` because stored properties cannot be limited to a system version.
    @ObservationIgnored private var dictation: AnyObject?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var requestEnded = false
    /// The answer is being closed: an ended request is not replaced.
    @ObservationIgnored private var isClosing = false
    @ObservationIgnored private var lastResult = Date.distantPast
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    /// Results of an older request are ignored.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var recentRestarts: [Date] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    var isListening: Bool { state == .listening }

    static func currentPermission() -> Permission {
        let speech = SFSpeechRecognizer.authorizationStatus()
        let microphone = AVAudioApplication.shared.recordPermission
        if speech == .denied || speech == .restricted || microphone == .denied { return .denied }
        if speech == .authorized && microphone == .granted { return .granted }
        return .notDetermined
    }

    /// Asks for speech recognition, then the microphone (system dialogs). Nothing is recorded yet.
    @discardableResult
    func requestPermissions() async -> Bool {
        let speech = await Self.requestSpeechAuthorization()
        let microphone = speech == .authorized ? await AVAudioApplication.requestRecordPermission() : false
        permission = speech == .authorized && microphone ? .granted : .denied
        if permission == .denied { state = .denied }
        return permission == .granted
    }

    /// Starts (or resumes) listening; the current answer continues.
    func start() async {
        guard state != .listening, state != .requesting else { return }
        state = .requesting
        guard await requestPermissions() else { state = .denied; return }
        // Left the screen while iOS asked.
        guard state == .requesting else { return }
        do {
            // The microphone first: what is said while the recogniser starts waits in the feed.
            try startAudio()
            state = .listening
            lastActivity = .now
        } catch {
            stopAudio()
            state = .unavailable("Das Mikrofon konnte nicht gestartet werden.")
            return
        }
        await startRecognition()
    }

    /// "Fertig": waits for the last words, stops the microphone and returns everything that was said.
    func finish() async -> String {
        if state == .listening {
            // The last syllable is still on its way.
            try? await Task.sleep(for: .milliseconds(250))
            if state == .listening {
                stopMicrophone()
                await closeRecognition()
            }
        }
        stop()
        return answer
    }

    private var answer: String { transcript.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Pauses the microphone; the answer so far is kept.
    func pause() {
        guard state == .listening else { return }
        stopAudio()
        state = .paused
    }

    /// Closes the current answer – with its last words – and starts the next one. The microphone keeps running; what is
    /// said meanwhile already belongs to the next answer.
    @discardableResult
    func nextSegment() async -> String {
        if state == .listening { await closeRecognition() }
        let answer = answer
        transcript = ""
        assembler = TranscriptAssembler()
        lastActivity = .now
        if state == .listening { Task { await startRecognition() } }
        return answer
    }

    /// Stops listening and keeps the text recognised so far.
    func stop() {
        stopAudio()
        if state == .listening || state == .requesting || state == .paused { state = .finished }
    }

    func reset() {
        stop()
        transcript = ""
        assembler = TranscriptAssembler()
        levels = Array(repeating: 0, count: levels.count)
        state = .idle
    }

    #if DEBUG
    /// Screenshots: a recognised answer without speaking.
    func preview(transcript: String) {
        permission = .granted
        state = .paused
        self.transcript = transcript
        levels = (0..<levels.count).map { 0.25 + 0.5 * abs(sin(Double($0) / 2.5)) }
    }
    #endif

    // MARK: Audio + recognition

    private func startAudio() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // No usable input (no microphone, a call, a broken route): installTap would raise an
        // Objective-C exception and kill the app – fail softly instead.
        guard format.sampleRate > 0, format.channelCount > 0 else { throw SpeechAudioError.noInput }
        input.installTap(onBus: 0, bufferSize: 1024, format: format,
                         block: Self.makeTap(feed: feed) { [weak self] level in
                             Task { @MainActor in self?.push(level: level) }
                         })
        engine.prepare()
        try engine.start()
        self.engine = engine
        observeInterruptions(of: engine)
    }

    /// Results of the closed answer must not reach the next one: `generation` moves on.
    private func closeRecognition() async {
        isClosing = true
        // The recogniser may still be starting (a short answer) – its audio is waiting in the feed.
        await wait(upTo: .seconds(2)) { self.dictation != nil || self.request != nil || self.state != .listening }
        feed.hold()
        if #available(iOS 26.0, *), let session = dictation as? DictationSession {
            var isWritten = false
            Task { await session.finish(); isWritten = true }
            await wait(upTo: .seconds(2)) { isWritten }
        } else if let request {
            request.endAudio()
            await wait(upTo: .seconds(2)) { self.requestEnded || self.state != .listening }
        }
        isClosing = false
        endRecognition()
    }

    private func wait(upTo limit: Duration, until done: () -> Bool) async {
        let deadline = ContinuousClock.now + limit
        while !done(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(40)) }
    }

    private func startRecognition() async {
        assembler.closePart()
        generation += 1
        let current = generation
        if #available(iOS 26.0, *), let session = await DictationSession(language: Self.language, vocabulary: Self.vocabulary) {
            guard current == generation, state == .listening else { return session.cancel() }
            do {
                try await session.start(feed: feed) { [weak self] piece, isFinal in
                    guard let self, current == self.generation else { return }
                    if isFinal { self.assembler.append(final: piece) } else { self.assembler.set(volatile: piece) }
                    self.publish()
                } onFailure: { [weak self] in
                    guard let self, current == self.generation, self.state == .listening, !self.isClosing else { return }
                    // The text stays; the older recogniser goes on from here.
                    self.dictation = nil
                    self.feed.hold()
                    self.startRequest()
                }
                guard current == generation else { return session.cancel() }
                dictation = session
                isOnDevice = true
                return
            } catch {
                session.cancel()
            }
        }
        guard current == generation, state == .listening else { return }
        startRequest()
    }

    private func startRequest() {
        guard let recognizer else {
            stop()
            state = .unavailable("Die Spracherkennung ist gerade nicht verfügbar.")
            return
        }
        generation += 1
        let current = generation
        assembler.closePart()
        requestEnded = false
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.contextualStrings = Self.vocabulary
        isOnDevice = recognizer.supportsOnDeviceRecognition
        request.requiresOnDeviceRecognition = isOnDevice
        self.request = request
        nonisolated(unsafe) let sink = request
        let connection = feed.connect { sink.append($0) }
        task = recognizer.recognitionTask(with: request, resultHandler: Self.makeResultHandler(feed: feed, connection: connection) { [weak self] result in
            Task { @MainActor in self?.receive(result, generation: current) }
        })
    }

    private func publish() {
        let text = String(assembler.text.prefix(Self.maxCharacters))
        guard text != transcript else { return }
        transcript = text
        lastActivity = .now
    }

    private func push(level: Double) {
        levels.removeFirst()
        levels.append(level)
    }

    private func receive(_ result: SpeechResult, generation: Int) {
        guard generation == self.generation else { return }
        if let text = result.text {
            assembler.update(text, endsUtterance: result.endsUtterance, pause: Date.now.timeIntervalSince(lastResult))
            lastResult = .now
            publish()
        }
        guard result.isLast else { return }
        requestEnded = true
        // A request ended (time limit, long pause, error): go on with a new one, the audio waits meanwhile.
        guard state == .listening, !isClosing else { return }
        recentRestarts = recentRestarts.filter { $0.timeIntervalSinceNow > -3 } + [.now]
        if recentRestarts.count > 5 {
            stop()
            state = .unavailable("Die Spracherkennung hat gerade Probleme. Schreib deine Antworten einfach.")
            return
        }
        startRequest()
    }

    /// Headphones in or out stop the engine silently; a call takes the microphone away.
    private func observeInterruptions(of engine: AVAudioEngine) {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.restartMicrophone() }
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let began = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
                if began { Task { @MainActor in self?.pause() } }
            },
        ]
    }

    private func restartMicrophone() {
        guard state == .listening, !isClosing else { return }
        stopMicrophone()
        do { try startAudio() } catch { return pause() }
        // The old recogniser takes only one audio format per request.
        if request != nil {
            feed.hold()
            request?.endAudio()
            startRequest()
        }
    }

    private func stopMicrophone() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
    }

    private func endRecognition() {
        generation += 1
        if #available(iOS 26.0, *) { (dictation as? DictationSession)?.cancel() }
        dictation = nil
        task?.cancel()
        task = nil
        request = nil
        assembler.closePart()
    }

    private func stopAudio() {
        stopMicrophone()
        endRecognition()
        feed.clear()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Background callbacks (never main-actor isolated)

    nonisolated private struct SpeechResult: Sendable {
        var text: String?
        /// The recogniser closed an utterance: after a pause it starts over with an empty text.
        var endsUtterance: Bool
        var isLast: Bool
    }

    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    /// Audio tap: feeds the recogniser and reports a smoothed RMS level (0…1).
    nonisolated private static func makeTap(
        feed: AudioFeed,
        onLevel: @escaping @Sendable (Double) -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            feed.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength)
            var sum: Float = 0
            for index in 0..<count { sum += samples[index] * samples[index] }
            let rms = sqrt(sum / Float(count))
            // ~ -50 dB … -10 dB → 0 … 1
            let db = 20 * log10(max(rms, 0.000_01))
            onLevel(Double(min(1, max(0, (db + 50) / 40))))
        }
    }

    nonisolated private static func makeResultHandler(
        feed: AudioFeed, connection: Int, onResult: @escaping @Sendable (SpeechResult) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let isLast = (result?.isFinal ?? false) || error != nil
            // Right here, not on the main thread: the next words already wait for the next request.
            if isLast { feed.hold(connection) }
            onResult(SpeechResult(text: result?.bestTranscription.formattedString,
                                  endsUtterance: result?.speechRecognitionMetadata != nil, isLast: isLast))
        }
    }
}

enum SpeechAudioError: Error { case noInput }
