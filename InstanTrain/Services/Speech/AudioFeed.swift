@preconcurrency import AVFoundation

/// The microphone's audio on its way to the recogniser. While no recogniser is connected (still starting, or being
/// replaced after a pause) the audio waits here – not a single word falls into the gap.
nonisolated final class AudioFeed: @unchecked Sendable {
    typealias Consumer = @Sendable (AVAudioPCMBuffer) -> Void

    private let lock = NSLock()
    private var consumer: Consumer?
    private var connection = 0
    private var waiting: [AVAudioPCMBuffer] = []
    /// Handed over, but the recogniser has not shown yet that it works.
    private var unconfirmed: [AVAudioPCMBuffer]? = []
    /// About half a minute – far more than any start takes.
    private static let maxWaiting = 1_500

    /// Everything that waited goes first, then live audio.
    @discardableResult
    func connect(_ consumer: @escaping Consumer) -> Int {
        lock.withLock {
            waiting.forEach(consumer)
            unconfirmed = waiting
            waiting.removeAll()
            self.consumer = consumer
            connection += 1
            return connection
        }
    }

    /// The first words arrived: this recogniser works, its audio is not needed any more.
    func confirm(_ id: Int) {
        lock.withLock { if id == connection { unconfirmed = nil } }
    }

    /// The recogniser is gone: keep the audio for the next one. An old recogniser cannot disconnect a newer one.
    /// `replay`: it never worked, the next one gets its audio from the start.
    func hold(_ id: Int? = nil, replay: Bool = false) {
        lock.withLock {
            guard id == nil || id == connection else { return }
            if replay, consumer != nil, let unconfirmed { waiting = unconfirmed + waiting }
            unconfirmed = nil
            consumer = nil
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            if let consumer {
                if let count = unconfirmed?.count, count < Self.maxWaiting { unconfirmed?.append(buffer) }
                return consumer(buffer)
            }
            waiting.append(buffer)
            if waiting.count > Self.maxWaiting { waiting.removeFirst() }
        }
    }

    func clear() {
        lock.withLock {
            consumer = nil
            unconfirmed = nil
            waiting.removeAll()
        }
    }
}

