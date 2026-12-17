import Foundation

/// A dictation read again and again while it is spoken, by a model that reads a stretch of sound at once, such as
/// Parakeet Ultra. Sentences that ended a while before the end of a reading, with a pause after them, are settled:
/// they stay as they are, and the next reading starts after them, so a long dictation reads only its end and
/// finishes at once.
public struct Rereading: Equatable, Sendable {
    /// Words closer than this to the end of a reading can still change with the next one.
    public static let unsettled: TimeInterval = 8
    /// A gap this long between two words is a pause, where a reading can start without cutting into a word. The
    /// model's word ends run a little into the silence after them, so the real pause is longer.
    public static let pause: TimeInterval = 0.2

    public let sampleRate: Double
    /// The words settled so far.
    public private(set) var settled = ""
    /// Where the next reading starts, in samples from the start of the take.
    public private(set) var start = 0

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    /// Takes a reading of `length` samples from `offset`, whose words are timed from there, and gives what to show:
    /// the settled words, then the rest, the last three as a guess the next reading may change.
    public mutating func read(_ words: [TimedWord], from offset: Int, length: Int) -> LiveTranscript {
        var open = words[...]
        // A reading that didn't start where the settled words end can't settle any: its words would be kept twice.
        if offset == start, let cut = Self.settle(words, heard: Double(length) / sampleRate) {
            settled = LiveTranscript.join(settled, Self.text(of: words.prefix(cut.count)))
            start = offset + min(Int(cut.next * sampleRate), length)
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

    /// How many of the words to settle, and where in the sound read the next reading starts: in the middle of the
    /// pause after the last sentence that ended at least `unsettled` seconds before the end. Nil while there is none.
    /// Only a sentence's end settles, so each reading starts a sentence, as the model expects.
    static func settle(_ words: [TimedWord], heard: TimeInterval) -> (count: Int, next: TimeInterval)? {
        let latest = heard - unsettled
        guard latest > 0 else { return nil }
        for index in words.indices.reversed() where words[index].end <= latest && endsSentence(words[index].text) {
            let after = index + 1 < words.count ? words[index + 1].start : heard
            if after - words[index].end >= pause {
                return (index + 1, (words[index].end + after) / 2)
            }
        }
        return nil
    }

    static func endsSentence(_ word: String) -> Bool {
        guard let last = word.last else { return false }
        return ".?!…。？！".contains(last)
    }

    private static func text(of words: ArraySlice<TimedWord>) -> String {
        words.map(\.text).joined(separator: " ")
    }
}
