@preconcurrency import AVFoundation
import Speech

/// Apple's own dictation engine (iOS 26): made for long speech with pauses. Finished pieces never change again, so nothing
/// said before a pause can disappear. Runs completely on the device.
@available(iOS 26.0, macOS 26.0, *)
final class DictationSession {
    private let transcriber: DictationTranscriber
    private let analyzer: SpeechAnalyzer
    private let format: AVAudioFormat
    private let input: AsyncStream<AnalyzerInput>
    private let feeding: AsyncStream<AnalyzerInput>.Continuation
    private var results: Task<Void, Never>?

    /// nil when this iPhone cannot do it or the language is not there yet (then it is loaded for the next time).
    init?(language: Locale, vocabulary: [String]) async {
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: language) else { return nil }
        let transcriber = DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
                                               reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
        // The status alone says "supported" as long as this app has not reserved the language, even if it is installed.
        let isInstalled = await DictationTranscriber.installedLocales.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) }
        guard isInstalled else {
            Task.detached(priority: .utility) {
                try? await AssetInventory.assetInstallationRequest(supporting: [transcriber])?.downloadAndInstall()
            }
            return nil
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return nil }
        self.transcriber = transcriber
        self.format = format
        analyzer = SpeechAnalyzer(modules: [transcriber])
        (input, feeding) = AsyncStream<AnalyzerInput>.makeStream()
        let context = AnalysisContext()
        context.contextualStrings[.general] = vocabulary
        try? await analyzer.setContext(context)
    }

    /// `onText(piece, isFinal)`; `onFailure` when the engine gives up in the middle.
    func start(feed: AudioFeed, onText: @escaping @MainActor (String, Bool) -> Void, onFailure: @escaping @MainActor () -> Void) async throws {
        let transcriber = transcriber
        results = Task { @MainActor in
            do {
                for try await result in transcriber.results { onText(String(result.text.characters), result.isFinal) }
            } catch {
                if !(error is CancellationError) { onFailure() }
            }
        }
        try await analyzer.start(inputSequence: input)
        let converter = SpeechAudioConverter(to: format), feeding = feeding
        feed.connect { buffer in
            if let converted = converter.convert(buffer) { feeding.yield(AnalyzerInput(buffer: converted)) }
        }
    }

    /// No more audio: waits until the last words are written.
    func finish() async {
        feeding.finish()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        await results?.value
    }

    func cancel() {
        results?.cancel()
        feeding.finish()
        let analyzer = analyzer
        Task { await analyzer.cancelAndFinishNow() }
    }
}

/// Microphone format → what the engine wants. Only used from the feed, one buffer after the other.
nonisolated final class SpeechAudioConverter: @unchecked Sendable {
    private let target: AVAudioFormat
    private var converter: AVAudioConverter?

    init(to target: AVAudioFormat) { self.target = target }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0 else { return nil }
        // Headphones plugged in or out change the format in the middle.
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converter?.primeMethod = .none
        }
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate).rounded(.up)) + 16
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            defer { next = nil }
            status.pointee = next == nil ? .noDataNow : .haveData
            return next
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }
}
