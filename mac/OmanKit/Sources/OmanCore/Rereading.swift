import Foundation

/// A dictation read again and again while it is spoken, by a model that reads a stretch of sound at once, such as
/// Parakeet Ultra. Sentences that ended a while before the end of a reading, with a pause after them, are settled:
/// they stay as they are, and the next reading starts after them, so a long dictation reads only its end and
/// finishes at once.
public struct Rereading: Equatable, Sendable {
    /// Words closer than this to the end of a reading can still change with the next one.
    public static let unsettled: TimeInterval = 8
    /// The model's word times leave no gap between words, so the pause after a sentence is looked for in the sound,
    /// this far either side of where the model ends the sentence. The model times a word's start a little early, so
    /// the pause often lies in the next word's time.
    static let reach: TimeInterval = 0.4
    /// The shortest silence that is a pause.
    static let window: TimeInterval = 0.1
    /// Sound is silence when it is this quiet next to the whole reading, as a root mean square: 28 dB quieter. The
    /// closure of a consonant inside a word, such as the k of "asked", stays louder.
    static let quiet = 0.04

    public let sampleRate: Double
    /// The words settled so far.
    public private(set) var settled = ""
    /// Where the next reading starts, in samples from the start of the take.
    public private(set) var start = 0

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    /// Takes a reading of `sound`, which starts `offset` samples into the take, with its words timed from there, and
    /// gives what to show: the settled words, then the rest, the last three as a guess the next reading may change.
    public mutating func read(_ words: [TimedWord], of sound: ArraySlice<Float>, from offset: Int) -> LiveTranscript {
        var open = words[...]
        // A reading that didn't start where the settled words end can't settle any: its words would be kept twice.
        if offset == start, let cut = Self.settle(words, in: sound, sampleRate: sampleRate) {
            settled = LiveTranscript.join(settled, Self.text(of: words.prefix(cut.count)))
            start = offset + min(Int((cut.next * sampleRate).rounded()), sound.count)
            open = words.dropFirst(cut.count)
        }
        let firm = max(open.count - 3, 0)
        return LiveTranscript(
            confirmed: LiveTranscript.join(settled, Self.text(of: open.prefix(firm))),
            tentative: Self.text(of: open.dropFirst(firm))
        )
    }

    /// The take's text: the settled words, then the words of its last reading, from `start`.
    public func text(endingWith words: [TimedWord]) -> String {
        LiveTranscript.join(settled, Self.text(of: words[...]))
    }

    /// How many of the words to settle, and where in the sound the next reading starts: in the middle of the pause
    /// after the last sentence that ended at least `unsettled` seconds before the end. Nil while there is none.
    /// Only a sentence's end settles, so each reading starts a sentence, as the model expects.
    static func settle(_ words: [TimedWord], in sound: ArraySlice<Float>, sampleRate: Double)
        -> (count: Int, next: TimeInterval)? {
        let heard = Double(sound.count) / sampleRate
        let latest = heard - unsettled
        guard latest > 0 else { return nil }
        var silence: Double?
        for index in words.indices.reversed() where words[index].end <= latest && endsSentence(words[index].text) {
            let word = words[index]
            let limit = index + 1 < words.count ? words[index + 1].end : heard
            let below = silence ?? quiet * loudness(of: sound)
            silence = below
            if let middle = pause(
                in: sound, from: max(word.start, word.end - reach), to: min(word.end + reach, limit),
                below: below, sampleRate: sampleRate
            ) {
                return (index + 1, middle)
            }
        }
        return nil
    }

    /// The middle of the longest silence from `from` to `to` seconds into the sound, at least `window` long, where
    /// silence is no louder than `level`. Nil if there is none.
    static func pause(
        in sound: ArraySlice<Float>, from: TimeInterval, to: TimeInterval, below level: Double, sampleRate: Double
    ) -> TimeInterval? {
        let size = Int((window * sampleRate).rounded())
        guard size > 0 else { return nil }
        let step = max(size / 10, 1)
        let low = sound.startIndex + max(Int((from * sampleRate).rounded()), 0)
        let high = sound.startIndex + min(Int((to * sampleRate).rounded()), sound.count)
        let most = level * level * Double(size)
        var longest: Range<Int>?
        var run: Range<Int>?
        var first = low
        while first + size <= high {
            var sum = 0.0
            for sample in sound[first..<first + size] {
                sum += Double(sample) * Double(sample)
            }
            if sum <= most {
                let silent = (run?.lowerBound ?? first)..<(first + size)
                run = silent
                if silent.count > longest?.count ?? 0 {
                    longest = silent
                }
            } else {
                run = nil
            }
            first += step
        }
        guard let longest else { return nil }
        return Double(longest.lowerBound + longest.count / 2 - sound.startIndex) / sampleRate
    }

    /// How loud the sound is, as a root mean square.
    static func loudness(of sound: ArraySlice<Float>) -> Double {
        guard !sound.isEmpty else { return 0 }
        var sum = 0.0
        for sample in sound {
            sum += Double(sample) * Double(sample)
        }
        return (sum / Double(sound.count)).squareRoot()
    }

    static func endsSentence(_ word: String) -> Bool {
        guard let last = word.last else { return false }
        return ".?!…。？！".contains(last)
    }

    private static func text(of words: ArraySlice<TimedWord>) -> String {
        words.map(\.text).joined(separator: " ")
    }
}
