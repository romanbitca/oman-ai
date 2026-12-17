import Foundation
import Testing
@testable import OmanCore

/// The person's own words in a meeting's transcript, written their way as in a dictation.
@Suite struct MeetingSpellingTests {
    @Test func everyTurnTakesThePersonsWordsAndKeepsItsTimesAndSpeaker() {
        let turns = [
            MeetingTurn(start: 1, end: 3, speaker: .you, text: "Tony, the Kubernets plan."),
            MeetingTurn(start: 5, end: 6, speaker: .speaker(1), text: "Ask axia pos about it."),
            MeetingTurn(start: 7, end: 8, speaker: .others, text: "Cubernetes?"),
        ]
        let spelled = MeetingTurns.spelling(
            turns, words: ["Kubernetes", "Toni", "AxiaPOS"], heard: ["Toni": ["Tony"]]
        )
        #expect(spelled.map(\.text) == ["Toni, the Kubernetes plan.", "Ask AxiaPOS about it.", "Cubernetes?"])
        #expect(spelled.map(\.speaker) == turns.map(\.speaker))
        #expect(spelled.map(\.start) == turns.map(\.start))
        #expect(MeetingTurns.spelling(turns, words: [" "], heard: [:]) == turns)
    }

    @Test func closeSpellingsMatchAsBeforeWithoutWorkingOutEveryDistance() {
        // Within a fifth of the length and starting the same: matched. Further off, or shorter than five: not.
        #expect(DictationText.applying(["Kubernetes"], to: "kubernets") == "Kubernetes")
        #expect(DictationText.applying(["Kubernetes"], to: "kubernetessss") == "kubernetessss")
        #expect(DictationText.applying(["Priya"], to: "Pria") == "Priya")
        #expect(DictationText.applying(["Priya"], to: "Pri") == "Pri")
        #expect(DictationText.applying(["Priya"], to: "Briya") == "Briya")
        #expect(DictationText.applying(["Toni"], to: "Tony") == "Tony")
        #expect(DictationText.applying(["Toni"], to: "toni") == "Toni")
        #expect(DictationText.applying(["Anthropic"], to: "Antropic and anthropics") == "Anthropic and Anthropic")
    }
}
