import Foundation
import Testing
@testable import OmanCore

/// The others' words given to the voices the speaker split found.
@Suite struct MeetingVoicesTests {
    @Test func eachWordGoesToTheVoiceThatSpokeLongestDuringIt() {
        let words = [TimedWord("a", start: 0, end: 1), TimedWord("b", start: 1, end: 2)]
        let voices = [
            VoiceStretch(voice: "x", start: 0, end: 0.3),
            VoiceStretch(voice: "y", start: 0.3, end: 1.2),
            VoiceStretch(voice: "x", start: 1.2, end: 2),
        ]
        let split = MeetingVoices.split(words, by: voices)
        #expect(split.map(\.0) == [.speaker(1), .speaker(2)])
        #expect(split.map { $0.1.map(\.text) } == [["a"], ["b"]], "y spoke most of a, x most of b")
    }

    @Test func voicesAreNumberedInTheOrderTheyFirstSpeak() {
        let words = [TimedWord("one", start: 0, end: 1), TimedWord("two", start: 2, end: 3), TimedWord("three", start: 4, end: 5)]
        let voices = [
            VoiceStretch(voice: "SPEAKER_03", start: 0, end: 1),
            VoiceStretch(voice: "SPEAKER_00", start: 2, end: 3),
            VoiceStretch(voice: "SPEAKER_03", start: 4, end: 5),
        ]
        let split = MeetingVoices.split(words, by: voices)
        #expect(split.map(\.0.name) == ["Speaker 1", "Speaker 2"])
        #expect(split.map { $0.1.map(\.text) } == [["one", "three"], ["two"]])
    }

    @Test func aWordBetweenStretchesGoesToTheNearestAndOneFarFromAllToOthers() {
        let words = [TimedWord("near", start: 1.2, end: 1.4), TimedWord("far", start: 30, end: 30.5)]
        let voices = [VoiceStretch(voice: "v", start: 0, end: 1)]
        let split = MeetingVoices.split(words, by: voices)
        #expect(split.map(\.0) == [.speaker(1), .others])
    }

    @Test func withoutVoicesEveryWordIsTheOthers() {
        let words = [TimedWord("hi", start: 0, end: 1)]
        #expect(MeetingVoices.split(words, by: []).map(\.0) == [.others])
        #expect(MeetingVoices.split([], by: []).isEmpty)
    }

    @Test func speakersHaveNumbersAndNames() {
        #expect(MeetingSpeaker.speaker(3).name == "Speaker 3")
        #expect(MeetingSpeaker.speaker(3).number == 3)
        #expect(MeetingSpeaker.you.number == nil)
        #expect(MeetingSpeaker(rawValue: "speaker0").number == nil)
    }
}
