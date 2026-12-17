import Foundation
import Testing
@testable import OmanCore

/// A long dictation through Parakeet Ultra reads only its end: sentences said a while back, with a pause after
/// them, are settled and not read again.
struct RereadingTests {
    private static let rate = 16_000.0

    /// A take of four sentences over 30 seconds, as a model that hears perfectly would time it.
    private static let take: [TimedWord] = [
        TimedWord("Good", start: 0.3, end: 0.6), TimedWord("morning.", start: 0.7, end: 1.2),
        TimedWord("The", start: 1.8, end: 1.9), TimedWord("plan", start: 2.0, end: 2.4),
        TimedWord("changed,", start: 2.5, end: 3.0), TimedWord("so", start: 3.6, end: 3.8),
        TimedWord("we", start: 3.9, end: 4.0), TimedWord("meet", start: 4.1, end: 4.4),
        TimedWord("on", start: 4.5, end: 4.6), TimedWord("Friday.", start: 4.7, end: 5.3),
        TimedWord("Please", start: 6.0, end: 6.4), TimedWord("bring", start: 6.5, end: 6.8),
        TimedWord("the", start: 6.9, end: 7.0), TimedWord("numbers", start: 7.1, end: 7.6),
        TimedWord("from", start: 7.7, end: 7.9), TimedWord("March.", start: 8.0, end: 8.6),
        TimedWord("Is", start: 20.0, end: 20.2), TimedWord("that", start: 20.3, end: 20.5),
        TimedWord("okay?", start: 20.6, end: 21.1),
    ]

    /// What a perfect model reads from `offset` samples to `seconds` into the take, timed from `offset`.
    private func reading(from offset: Int, to seconds: TimeInterval) -> [TimedWord] {
        let from = Double(offset) / Self.rate
        return Self.take
            .filter { $0.start >= from && $0.end <= seconds }
            .map { $0.shifted(by: -from) }
    }

    private func text(upTo seconds: TimeInterval) -> String {
        Self.take.filter { $0.end <= seconds }.map(\.text).joined(separator: " ")
    }

    @Test func nothingSettlesInTheFirstSeconds() {
        #expect(Rereading.settle(Self.take, heard: 7.9) == nil)
    }

    @Test func settlesUpToTheLastSentenceThatEndedWellBeforeTheEnd() throws {
        // At 14 s, "Friday." ended 8.7 s before and has a pause after it; "March." ended only 5.4 s before.
        let cut = try #require(Rereading.settle(Self.take, heard: 14))
        #expect(cut.count == 10)
        #expect(abs(cut.next - 5.65) < 0.001)
    }

    @Test func aCommaOrAShortGapDoesNotSettle() {
        let comma = [TimedWord("Well,", start: 0.2, end: 0.6), TimedWord("then", start: 2, end: 2.3)]
        #expect(Rereading.settle(comma, heard: 12) == nil)
        let rushed = [TimedWord("Done.", start: 0.2, end: 0.6), TimedWord("Next", start: 0.7, end: 1)]
        #expect(Rereading.settle(rushed, heard: 12) == nil)
    }

    @Test func aLongSilenceAfterTheLastSentenceSettlesIt() throws {
        let words = [TimedWord("Thanks.", start: 0.2, end: 0.8)]
        let cut = try #require(Rereading.settle(words, heard: 10))
        #expect(cut.count == 1)
        #expect(abs(cut.next - 5.4) < 0.001)
    }

    @Test func endsOfSentences() {
        for word in ["today.", "you?", "wow!", "so…", "好。"] {
            #expect(Rereading.endsSentence(word), "\(word)")
        }
        for word in ["and,", "so", "", "\"quoted"] {
            #expect(!Rereading.endsSentence(word), "\(word)")
        }
    }

    @Test func eachReadingStartsAfterTheSettledWordsAndKeepsEveryWordOnce() {
        var rereading = Rereading(sampleRate: Self.rate)
        for second in stride(from: 1.0, through: 30, by: 1) {
            let offset = rereading.start
            let length = Int(second * Self.rate) - offset
            let live = rereading.read(reading(from: offset, to: second), from: offset, length: length)
            #expect(live.text == text(upTo: second), "at \(second) s")
        }
        #expect(rereading.settled == "Good morning. The plan changed, so we meet on Friday. Please bring the numbers from March. Is that okay?")
        #expect(abs(Double(rereading.start) / Self.rate - 25.55) < 0.001)
        let last = reading(from: rereading.start, to: 30)
        #expect(last.isEmpty)
        #expect(rereading.text(endingWith: last) == text(upTo: 30))
    }

    @Test func theLastThreeWordsOfAReadingAreAGuess() {
        var rereading = Rereading(sampleRate: Self.rate)
        let live = rereading.read(reading(from: 0, to: 5.5), from: 0, length: Int(5.5 * Self.rate))
        #expect(live.confirmed == "Good morning. The plan changed, so we")
        #expect(live.tentative == "meet on Friday.")
        #expect(rereading.start == 0)
    }

    @Test func aReadingThatStartedElsewhereSettlesNothing() {
        var rereading = Rereading(sampleRate: Self.rate)
        _ = rereading.read(reading(from: 0, to: 14), from: 0, length: Int(14 * Self.rate))
        let start = rereading.start
        let settled = rereading.settled
        #expect(start > 0)
        _ = rereading.read(reading(from: 0, to: 22), from: 0, length: Int(22 * Self.rate))
        #expect(rereading.start == start)
        #expect(rereading.settled == settled)
    }
}
