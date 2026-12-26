import Foundation

/// Puts a long dictation together so that nothing said is ever lost.
///
/// Apple's on-device recogniser (`SFSpeechRecognizer`, since iOS 18) starts over with an empty text after a pause and does
/// not tell: "Zwei Scheiben Brot mit Käse" is simply followed by "Dazu". Taking each result as the whole text kept only the
/// last thing said. Here every finished part is closed and stays.
public struct TranscriptAssembler: Sendable, Equatable {
    /// A break this long between two results makes a new beginning likely.
    static let pause: TimeInterval = 1

    private var closed: [String] = []
    private var open = ""
    /// The recogniser marked the open part as the end of an utterance.
    private var openEnded = false
    /// How many closed parts belong to the running recognition – its final text may contain them once more.
    private var mayReturn = 0

    public init() {}

    /// Everything said so far.
    public var text: String { (closed + [open]).reduce("", Self.join) }

    /// The recogniser's current text for the part being spoken. `pause` = seconds since its last result.
    public mutating func update(_ result: String, endsUtterance: Bool = false, pause: TimeInterval = 0) {
        let new = result.trimmingCharacters(in: .whitespacesAndNewlines)
        // A final result can arrive empty after a pause – what was understood stays.
        guard !new.isEmpty else { openEnded = openEnded || endsUtterance; return }
        if endsUtterance, replaceIfComplete(new) {
            // The whole dictation once more.
        } else if Self.isNewPart(new, after: open, ended: openEnded, pause: pause) {
            close()
            mayReturn += 1
        }
        open = new
        openEnded = endsUtterance
    }

    /// The recognition ended or is replaced: what comes next is new text.
    public mutating func closePart() { close(); mayReturn = 0 }

    /// Text that will not change any more (engines that deliver finished pieces).
    public mutating func append(final piece: String) {
        open = ""
        openEnded = false
        if !piece.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { closed.append(piece) }
        mayReturn = 0
    }

    /// The still changing piece after the finished ones.
    public mutating func set(volatile piece: String) { open = piece }

    private mutating func close() {
        if !open.isEmpty { closed.append(open) }
        open = ""
        openEnded = false
    }

    /// Some final results contain the whole dictation again: then it replaces the parts instead of doubling them. Only
    /// when it really is as long as everything together – in doubt a sentence stands there twice, but none is missing.
    private mutating func replaceIfComplete(_ final: String) -> Bool {
        guard mayReturn > 0 else { return false }
        let earlier = closed.suffix(mayReturn).flatMap(Self.words)
        let now = Self.words(final)
        guard Double(now.count) >= 0.8 * Double(earlier.count + Self.words(open).count),
              now.count > earlier.count, Self.similarity(now, earlier) >= 0.8 else { return false }
        closed.removeLast(mayReturn)
        mayReturn = 0
        return true
    }

    // MARK: Rules

    /// Is this the next part, or the same one a little longer or corrected?
    static func isNewPart(_ new: String, after old: String, ended: Bool, pause: TimeInterval) -> Bool {
        let before = words(old), now = words(new)
        guard !before.isEmpty, !now.isEmpty else { return false }
        let sameStart = similarity(now, before)
        // After an announced end only a text that still contains the old one continues it.
        if ended { return sameStart < 0.7 || now.count < before.count }
        if sameStart < 0.5 {
            // Other words and shorter, or other words after a break. A single early word is often corrected.
            return (before.count >= 3 && now.count < before.count) || pause >= Self.pause
        }
        // The same first words but most of it gone ("Ich hatte …" said again): corrections never drop half the text.
        return before.count >= 3 && now.count * 2 <= before.count
    }

    /// Share of the first words both have in common.
    private static func similarity(_ a: [String], _ b: [String]) -> Double {
        let count = min(a.count, b.count)
        guard count > 0 else { return 0 }
        var rest = Array(b.prefix(count))
        var hits = 0
        for word in a.prefix(count) {
            if let index = rest.firstIndex(of: word) { rest.remove(at: index); hits += 1 }
        }
        return Double(hits) / Double(count)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// One space between parts; punctuation belongs to the word before and never doubles.
    private static func join(_ text: String, _ piece: String) -> String {
        var piece = Substring(piece.trimmingCharacters(in: .whitespacesAndNewlines))
        if let last = text.last, ".,!?;:".contains(last) {
            piece = piece.drop { ".,!?;: ".contains($0) }
        }
        guard let first = piece.first else { return text }
        guard !text.isEmpty else { return String(piece.drop { ".,!?;: ".contains($0) }) }
        return text + (".,!?;:".contains(first) ? "" : " ") + piece
    }
}
