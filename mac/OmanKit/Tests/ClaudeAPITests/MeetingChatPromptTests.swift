import Foundation
import OmanCore
import Testing

@testable import ClaudeAPI

/// What a question about a meeting sends, and how the times in an answer are read.
struct MeetingChatPromptTests {
    private let turns = [
        MeetingTurn(start: 65, end: 80, speaker: .others, text: "Can billing start in February?"),
        MeetingTurn(start: 82, end: 95, speaker: .you, text: "I will check with finance and send the form by Friday."),
        MeetingTurn(start: 3_725, end: 3_730, speaker: .others, text: "Thanks, bye."),
    ]

    private func body(of request: MeetingChatRequest) throws -> [String: Any] {
        let urlRequest = try RequestBuilder.meetingChatRequest(for: request, apiKey: "test-key")
        let data = try #require(urlRequest.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func theTranscriptGoesFirstWithACacheMarkAndTheQuestionLast() throws {
        let request = MeetingChatRequest(
            heading: ["Pricing review", "15 December 2026, 14:00–14:30 · Google Meet"],
            turns: turns,
            question: "What did I promise?"
        )
        let json = try body(of: request)

        #expect(json["model"] as? String == "claude-haiku-5-5")
        #expect((json["output_config"] as? [String: Any])?["effort"] as? String == "low")
        #expect(json["stream"] as? Bool == true)
        let system = try #require(json["system"] as? [[String: Any]])
        try #require(system.count == 2)
        #expect(system[0]["cache_control"] == nil)
        #expect((system[1]["cache_control"] as? [String: Any])?["ttl"] as? String == "5m")
        let transcript = try #require(system[1]["text"] as? String)
        #expect(transcript.contains("Pricing review\n15 December 2026"))
        #expect(transcript.contains("[01:22] You: I will check with finance"))
        #expect(transcript.contains("[1:02:05] Others: Thanks, bye."))

        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages[0]["role"] as? String == "user")
        let content = try #require(messages[0]["content"] as? [[String: Any]])
        #expect(content.first?["text"] as? String == "What did I promise?")
    }

    @Test func screenTextFollowsTheTranscriptWithItsTimes() throws {
        let meetingID = UUID()
        let request = MeetingChatRequest(
            heading: ["Pricing review"], turns: turns,
            screen: [MeetingPicture(meetingID: meetingID, at: 95, text: "Q3 prices\nBasic $12")],
            question: "What was on the slide?"
        )
        let transcript = MeetingChatPrompt.transcript(of: request)
        #expect(transcript.hasSuffix("</transcript>\n\n<screen>\n[01:35] Screen:\nQ3 prices\nBasic $12\n</screen>"))
        let without = MeetingChatPrompt.transcript(of: MeetingChatRequest(heading: [], turns: turns, question: "?"))
        #expect(!without.contains("<screen>"))
        #expect(MeetingChatPrompt.rules.contains("screen section"))
    }

    @Test func theChatSoFarTakesTurnsAndAStoppedQuestionIsLeftOut() throws {
        let chat = UUID()
        let request = MeetingChatRequest(
            heading: ["Pricing review"],
            turns: turns,
            history: [
                MeetingChatMessage(chatID: chat, role: .person, text: "Who asked about billing?"),
                MeetingChatMessage(chatID: chat, role: .claude, text: "The others did. [01:05]"),
                MeetingChatMessage(chatID: chat, role: .person, text: "A question that was stopped"),
            ],
            question: "And when is it due?",
            model: .sonnet
        )
        let json = try body(of: request)
        #expect(json["model"] as? String == "claude-sonnet-5-5")
        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["user", "assistant", "user"])
        let texts = messages.map { (($0["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "" }
        #expect(texts == ["Who asked about billing?", "The others did. [01:05]", "And when is it due?"])
    }

    @Test func theRulesAskForTimesInBracketsAndOnlyThisMeeting() {
        #expect(MeetingChatPrompt.rules.contains("[01:22]"))
        #expect(MeetingChatPrompt.rules.contains("Answer only from this meeting's transcript"))
    }

    @Test func timesInAnAnswerAreFoundAndTheirTurnsWithThem() {
        let answer = "- Check with finance. [01:22]\n- Say bye. [1:02:05]\n- Not a time: [99:99] or 01:22."
        let found = MeetingChat.citations(in: answer)
        #expect(found.map(\.label) == ["01:22", "1:02:05"])
        #expect(found.map(\.seconds) == [82, 3_725])
        #expect(String(answer[found[0].range]) == "[01:22]")

        #expect(MeetingChat.turnIndex(at: 82, in: turns) == 1)
        // A time inside a turn finds the turn it belongs to.
        #expect(MeetingChat.turnIndex(at: 90, in: turns) == 1)
        #expect(MeetingChat.turnIndex(at: 10, in: turns) == 0)
        #expect(MeetingChat.turnIndex(at: 82, in: []) == nil)
    }

    @Test func aChatIsNamedByTheFirstLineOfItsQuestion() {
        #expect(MeetingChat.title(of: "  What did I promise?\nList it") == "What did I promise?")
        let long = String(repeating: "word ", count: 30)
        #expect(MeetingChat.title(of: long).count == 60)
        #expect(MeetingChat.title(of: long).hasSuffix("…"))
    }
}
