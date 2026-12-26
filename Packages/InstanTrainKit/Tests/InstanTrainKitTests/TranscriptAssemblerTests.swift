import XCTest
@testable import InstanTrainKit

final class TranscriptAssemblerTests: XCTestCase {
    /// What the recogniser delivers while somebody speaks: the text grows word by word.
    private func speak(_ sentence: String, into transcript: inout TranscriptAssembler, pauseBefore: TimeInterval = 0) {
        let words = sentence.split(separator: " ")
        for count in 1...words.count {
            transcript.update(words.prefix(count).joined(separator: " "), pause: count == 1 ? pauseBefore : 0.2)
        }
    }

    func testNothingIsLostWhenTheRecogniserStartsOverAfterAPause() {
        var transcript = TranscriptAssembler()
        let parts = ["Heute Morgen zwei Scheiben Brot mit Käse", "Dazu ein Ei und einen Cappuccino",
                     "Mittags Hähnchen mit Reis", "Und einen Apfel"]
        for part in parts { speak(part, into: &transcript, pauseBefore: 3) }
        XCTAssertEqual(transcript.text, parts.joined(separator: " "))
    }

    func testShortPartsSurviveToo() {
        var transcript = TranscriptAssembler()
        for part in ["Ein Ei", "Kaffee", "Zwei Äpfel"] { speak(part, into: &transcript, pauseBefore: 2) }
        XCTAssertEqual(transcript.text, "Ein Ei Kaffee Zwei Äpfel")
    }

    func testTheSameBeginningTwiceIsNotACorrection() {
        var transcript = TranscriptAssembler()
        speak("Ich hatte einen Apfel und Quark", into: &transcript)
        speak("Ich hatte auch noch eine Banane", into: &transcript, pauseBefore: 2)
        XCTAssertEqual(transcript.text, "Ich hatte einen Apfel und Quark Ich hatte auch noch eine Banane")
    }

    func testCorrectionsReplaceInsteadOfAdding() {
        var transcript = TranscriptAssembler()
        for text in ["Also", "Alles", "Also heute", "Also heute zwei Scheiben voll", "Also heute zwei Scheiben Vollkornbrot",
                     "Also heute zwei Scheiben Vollkornbrot, dazu 300 g", "Also heute 2 Scheiben Vollkornbrot. Dazu 300 g Reis."] {
            transcript.update(text, pause: 0.3)
        }
        XCTAssertEqual(transcript.text, "Also heute 2 Scheiben Vollkornbrot. Dazu 300 g Reis.")
    }

    func testAGrowingTextAcrossPausesStaysOne() {
        var transcript = TranscriptAssembler()
        transcript.update("Zwei Brote mit Käse", pause: 0)
        transcript.update("Zwei Brote mit Käse dazu ein Ei", pause: 4)
        XCTAssertEqual(transcript.text, "Zwei Brote mit Käse dazu ein Ei")
    }

    func testAFinalResultWithEverythingIsNotDoubled() {
        var transcript = TranscriptAssembler()
        speak("Zwei Brote mit Käse", into: &transcript)
        speak("Dazu noch ein Ei", into: &transcript, pauseBefore: 2)
        speak("Und ein großer Kaffee", into: &transcript, pauseBefore: 2)
        transcript.update("Zwei Brote mit Käse. Dazu noch ein Ei. Und ein großer Kaffee.", endsUtterance: true)
        XCTAssertEqual(transcript.text, "Zwei Brote mit Käse. Dazu noch ein Ei. Und ein großer Kaffee.")
    }

    func testSimilarSentencesNeverReplaceEachOther() {
        var transcript = TranscriptAssembler()
        speak("Ein Brot mit Käse und Tomate", into: &transcript)
        speak("Ein Brot mit Käse und Gurke", into: &transcript, pauseBefore: 2)
        transcript.update("Ein Brot mit Käse und Gurke.", endsUtterance: true)
        XCTAssertEqual(transcript.text, "Ein Brot mit Käse und Tomate Ein Brot mit Käse und Gurke.")
    }

    func testAnnouncedEndsAndEmptyFinalsKeepTheText() {
        var transcript = TranscriptAssembler()
        transcript.update("Ein Ei", endsUtterance: true)
        transcript.update("Ein", pause: 0.2)
        transcript.update("Ein Kaffee", pause: 0.2)
        transcript.update("", endsUtterance: true)
        XCTAssertEqual(transcript.text, "Ein Ei Ein Kaffee")
    }

    func testANewRequestContinuesTheText() {
        var transcript = TranscriptAssembler()
        transcript.update("Zwei Brote mit Käse")
        transcript.closePart()
        transcript.update("Zwei Brote mit Käse")
        XCTAssertEqual(transcript.text, "Zwei Brote mit Käse Zwei Brote mit Käse")
    }

    /// Apple's dictation engine (iOS 26): finished pieces with their own punctuation, recorded from a real run.
    func testFinishedPiecesAreJoinedCleanly() {
        var transcript = TranscriptAssembler()
        transcript.append(final: "Also heute Morgen hatte ich zwei Scheiben Vollkornbrot")
        transcript.set(volatile: ". Dazu ein gekochtes")
        XCTAssertEqual(transcript.text, "Also heute Morgen hatte ich zwei Scheiben Vollkornbrot. Dazu ein gekochtes")
        for piece in [". Dazu ein gekochtes Ei", ".", ". Mittags Reis", " und einen Apfel."] { transcript.append(final: piece) }
        XCTAssertEqual(transcript.text, "Also heute Morgen hatte ich zwei Scheiben Vollkornbrot. Dazu ein gekochtes Ei. Mittags Reis und einen Apfel.")
    }

    func testAFiveMinuteMonologue() {
        var transcript = TranscriptAssembler()
        let parts = (1...60).map { "Teil \($0) war Brot mit Käse und Tomate" }
        for part in parts { speak(part, into: &transcript, pauseBefore: 2) }
        XCTAssertEqual(transcript.text, parts.joined(separator: " "))
    }
}
