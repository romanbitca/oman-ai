import Foundation
import Testing
@testable import OmanCore

/// A long dictation through Parakeet Ultra reads only its end: sentences said a while back, with a pause after
/// them, are settled and not read again.
struct RereadingTests {
    /// A low rate keeps the sound small; the rules are in seconds.
    private static let rate = 1_000.0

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

    /// The take's sound: speech while a word is said, silence between.
    private static let sound = Self.sound(speaking: take.map { $0.start...$0.end }, seconds: 30)

    /// `seconds` of sound: speech, an even tone, in each stretch, and silence elsewhere.
    private static func sound(speaking stretches: [ClosedRange<TimeInterval>], seconds: TimeInterval) -> [Float] {
        var samples = [Float](repeating: 0, count: Int((seconds * rate).rounded()))
        for stretch in stretches {
            for index in Int((stretch.lowerBound * rate).rounded())..<Int((stretch.upperBound * rate).rounded()) {
                samples[index] = index.isMultiple(of: 2) ? 0.15 : -0.15
            }
        }
        return samples
    }

    /// What a perfect model reads from `offset` samples to `seconds` into the take, timed from `offset`.
    private func reading(from offset: Int, to seconds: TimeInterval) -> [TimedWord] {
        let from = Double(offset) / Self.rate
        return Self.take
            .filter { $0.start >= from && $0.end <= seconds }
            .map { $0.shifted(by: -from) }
    }

    /// The take's sound from `offset` samples to `seconds` into it.
    private func sound(from offset: Int, to seconds: TimeInterval) -> ArraySlice<Float> {
        Self.sound[offset..<Int((seconds * Self.rate).rounded())]
    }

    private func text(upTo seconds: TimeInterval) -> String {
        Self.take.filter { $0.end <= seconds }.map(\.text).joined(separator: " ")
    }

    @Test func nothingSettlesInTheFirstSeconds() {
        #expect(Rereading.settle(Self.take, in: sound(from: 0, to: 7.9), sampleRate: Self.rate) == nil)
    }

    @Test func settlesUpToTheLastSentenceThatEndedWellBeforeTheEnd() throws {
        // At 14 s, "Friday." ended 8.7 s before, with silence after it; "March." ended only 5.4 s before.
        let cut = try #require(Rereading.settle(Self.take, in: sound(from: 0, to: 14), sampleRate: Self.rate))
        #expect(cut.count == 10)
        // The middle of the silence as far as the search reaches, 5.3 s to 5.7 s.
        #expect(abs(cut.next - 5.5) < 0.001)
    }

    @Test func thePauseIsFoundInTheSoundWhenTheWordTimesLeaveNoGap() throws {
        // As Parakeet times words: each starts where the last one ended, and the pause after "morning." lies
        // partly in the time of "I".
        let words = [
            TimedWord("Good", start: 0, end: 0.3), TimedWord("morning.", start: 0.3, end: 1),
            TimedWord("I", start: 1, end: 1.2), TimedWord("wanted", start: 1.2, end: 1.5),
            TimedWord("to", start: 1.5, end: 1.6), TimedWord("share.", start: 1.6, end: 2),
        ]
        let sound = Self.sound(speaking: [0...0.8, 1.1...2], seconds: 9.5)
        let cut = try #require(Rereading.settle(words, in: sound[...], sampleRate: Self.rate))
        #expect(cut.count == 2)
        #expect(abs(cut.next - 0.95) < 0.001)
    }

    @Test func aCommaDoesNotSettle() {
        let words = [TimedWord("Well,", start: 0.2, end: 0.6), TimedWord("then", start: 2, end: 2.3)]
        let sound = Self.sound(speaking: [0.2...0.6, 2...2.3], seconds: 12)
        #expect(Rereading.settle(words, in: sound[...], sampleRate: Self.rate) == nil)
    }

    @Test func aConsonantIsNoPauseButAShortSilenceIs() throws {
        let words = [TimedWord("Done.", start: 0.2, end: 0.6), TimedWord("Next", start: 0.6, end: 1)]
        // Speech runs on to the end, and a tenth of a second at a tenth of the loudness, as the k of "asked", is no
        // pause.
        var sound = Self.sound(speaking: [0.2...12], seconds: 12)
        for index in 300..<400 {
            sound[index] /= 10
        }
        #expect(Rereading.settle(words, in: sound[...], sampleRate: Self.rate) == nil)
        // A silence of 0.15 s is.
        for index in 600..<750 {
            sound[index] = 0
        }
        let cut = try #require(Rereading.settle(words, in: sound[...], sampleRate: Self.rate))
        #expect(cut.count == 1)
        #expect(abs(cut.next - 0.675) < 0.001)
    }

    @Test func aLongSilenceAfterTheLastSentenceSettlesIt() throws {
        let words = [TimedWord("Thanks.", start: 0.2, end: 0.8)]
        let sound = Self.sound(speaking: [0.2...0.8], seconds: 10)
        let cut = try #require(Rereading.settle(words, in: sound[...], sampleRate: Self.rate))
        #expect(cut.count == 1)
        #expect(abs(cut.next - 1) < 0.001)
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
            let live = rereading.read(
                reading(from: offset, to: second), of: sound(from: offset, to: second), from: offset
            )
            #expect(live.text == text(upTo: second), "at \(second) s")
        }
        #expect(rereading.settled == "Good morning. The plan changed, so we meet on Friday. Please bring the numbers from March. Is that okay?")
        #expect(abs(Double(rereading.start) / Self.rate - 21.3) < 0.001)
        let last = reading(from: rereading.start, to: 30)
        #expect(last.isEmpty)
        #expect(rereading.text(endingWith: last) == text(upTo: 30))
    }

    @Test func theLastThreeWordsOfAReadingAreAGuess() {
        var rereading = Rereading(sampleRate: Self.rate)
        let live = rereading.read(reading(from: 0, to: 5.5), of: sound(from: 0, to: 5.5), from: 0)
        #expect(live.confirmed == "Good morning. The plan changed, so we")
        #expect(live.tentative == "meet on Friday.")
        #expect(rereading.start == 0)
    }

    @Test func aReadingThatStartedElsewhereSettlesNothing() {
        var rereading = Rereading(sampleRate: Self.rate)
        _ = rereading.read(reading(from: 0, to: 14), of: sound(from: 0, to: 14), from: 0)
        let start = rereading.start
        let settled = rereading.settled
        #expect(start > 0)
        _ = rereading.read(reading(from: 0, to: 22), of: sound(from: 0, to: 22), from: 0)
        #expect(rereading.start == start)
        #expect(rereading.settled == settled)
    }
}
