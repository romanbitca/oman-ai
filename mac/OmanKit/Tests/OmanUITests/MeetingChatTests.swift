import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// The chat under a meeting: questions about that meeting only, kept with it, with times that jump to the turn.
@MainActor
@Suite struct MeetingChatTests {
    private let turns = [
        MeetingTurn(start: 65, end: 80, speaker: .others, text: "Can billing start in February?"),
        MeetingTurn(start: 82, end: 95, speaker: .you, text: "I will check with finance and send the form by Friday."),
        MeetingTurn(start: 115, end: 120, speaker: .others, text: "Good."),
    ]

    /// A window with one meeting open, its transcript written.
    private func openMeeting(_ harness: MeetingHarness) throws -> (HomeViewModel, Meeting) {
        let meeting = Meeting(
            title: "Pricing review", startedAt: Date(timeIntervalSince1970: 5_000),
            endedAt: Date(timeIntervalSince1970: 6_800), app: .meet
        )
        try harness.store.saveMeeting(meeting)
        try harness.store.setTurns(turns, ofMeeting: meeting.id)
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(meeting.id)
        return (home, meeting)
    }

    @Test func aQuestionSendsOnlyThisMeetingAndItsAnswerIsKept() async throws {
        let harness = MeetingHarness()
        harness.chat.script(["Check with finance ", "[01:22]."])
        let (home, meeting) = try openMeeting(harness)
        let chat = try #require(home.meetingChat)
        #expect(!chat.isExpanded)
        #expect(chat.model == .haiku)

        chat.question = "  What did I promise?  "
        #expect(chat.canAsk)
        chat.ask()
        #expect(chat.question.isEmpty)
        #expect(chat.isExpanded)
        #expect(await eventually { !chat.isAnswering })

        let request = try #require(harness.chat.requests.first)
        #expect(request.question == "What did I promise?")
        #expect(request.turns == turns)
        #expect(request.heading.first == "Pricing review")
        #expect(request.history.isEmpty)
        #expect(request.model == .haiku)
        #expect(harness.chat.keys == ["sk-test"])

        #expect(chat.messages.map(\.role) == [.person, .claude])
        #expect(chat.messages.last?.text == "Check with finance [01:22].")
        #expect(chat.messages.last?.model == "claude-haiku-5-5")
        let saved = try harness.chats.chatMessages(inChat: chat.chatID)
        #expect(saved == chat.messages)
        #expect(try harness.chats.chats(ofMeeting: meeting.id).map(\.title) == ["What did I promise?"])
    }

    @Test func aFollowUpCarriesTheChatSoFar() async throws {
        let harness = MeetingHarness()
        let (home, _) = try openMeeting(harness)
        let chat = try #require(home.meetingChat)
        chat.question = "Who asked about billing?"
        chat.ask()
        #expect(await eventually { !chat.isAnswering })
        chat.question = "When?"
        chat.ask()
        #expect(await eventually { harness.chat.requests.count == 2 && !chat.isAnswering })

        let followUp = try #require(harness.chat.requests.last)
        #expect(followUp.history.map(\.text) == ["Who asked about billing?", "Done."])
        #expect(followUp.question == "When?")
    }

    @Test func aFailedAnswerSaysWhyAndTryAgainAsksTheSameQuestion() async throws {
        let harness = MeetingHarness()
        harness.chat.script([], error: WritingError.overloaded)
        let (home, _) = try openMeeting(harness)
        let chat = try #require(home.meetingChat)
        chat.question = "Any dates?"
        chat.ask()
        #expect(await eventually { chat.error != nil })
        #expect(chat.error == WritingError.overloaded.localizedDescription)
        #expect(chat.messages.map(\.role) == [.person])

        harness.chat.script(["Friday [01:22]."])
        chat.tryAgain()
        #expect(await eventually { !chat.isAnswering && chat.messages.count == 2 })
        #expect(chat.error == nil)
        #expect(harness.chat.requests.map(\.question) == ["Any dates?", "Any dates?"])
        #expect(try harness.chats.chatMessages(inChat: chat.chatID).count == 2)
    }

    @Test func withoutAKeyNothingIsSentAndTheChatSaysWhereToAddIt() async throws {
        let harness = MeetingHarness()
        let home = try openMeetingWithoutKey(harness)
        let chat = try #require(home.meetingChat)
        chat.question = "Any dates?"
        chat.ask()
        #expect(chat.error == WritingError.missingAPIKey.localizedDescription)
        #expect(harness.chat.requests.isEmpty)
        #expect(!chat.isAnswering)
    }

    private func openMeetingWithoutKey(_ harness: MeetingHarness) throws -> HomeViewModel {
        try harness.base.keys.deleteAPIKey()
        return try openMeeting(harness).0
    }

    @Test func stoppingKeepsWhatWasWritten() async throws {
        let harness = MeetingHarness()
        harness.chat.script(["Four things"], holds: true)
        let (home, _) = try openMeeting(harness)
        let chat = try #require(home.meetingChat)
        chat.question = "What did I promise?"
        chat.ask()
        #expect(await eventually { chat.messages.last?.text == "Four things" })
        #expect(chat.isAnswering)
        #expect(!chat.canAsk)

        chat.stop()
        #expect(await eventually { !chat.isAnswering })
        #expect(chat.messages.last?.text == "Four things")
        #expect(try harness.chats.chatMessages(inChat: chat.chatID).last?.text == "Four things")
    }

    @Test func aNewChatStartsEmptyAndTheEarlierOneStaysInTheHistory() async throws {
        let harness = MeetingHarness()
        let (home, meeting) = try openMeeting(harness)
        let chat = try #require(home.meetingChat)
        chat.question = "First question"
        chat.ask()
        #expect(await eventually { !chat.isAnswering })
        let first = chat.chatID

        chat.newChat()
        #expect(chat.messages.isEmpty)
        #expect(chat.chatID != first)
        chat.question = "Second question"
        chat.ask()
        #expect(await eventually { !chat.isAnswering })
        #expect(harness.chat.requests.last?.history.isEmpty == true)
        #expect(chat.chats.count == 2)

        chat.open(first)
        #expect(chat.messages.first?.text == "First question")
        chat.deleteChat(first)
        #expect(chat.messages.isEmpty)
        #expect(try harness.chats.chats(ofMeeting: meeting.id).map(\.title) == ["Second question"])

        // Opening the meeting again shows its newest chat.
        home.openMeetingID = nil
        home.showMeeting(meeting.id)
        let reopened = try #require(home.meetingChat)
        #expect(reopened.messages.first?.text == "Second question")
    }

    @Test func theModelChosenInTheChatIsTheSetting() throws {
        let harness = MeetingHarness()
        let (home, _) = try openMeeting(harness)
        let chat = try #require(home.meetingChat)
        chat.setModel(.sonnet)
        #expect(try harness.base.settings.preferences().meetingChatModel == .sonnet)
        chat.setModel(.appleOnDevice)
        #expect(chat.model == .sonnet)
    }

    @Test func aTimeInAnAnswerLightsItsTurn() throws {
        let harness = MeetingHarness()
        let (home, _) = try openMeeting(harness)
        home.transcriptSearch = "Good"
        home.jump(toSecond: 90)
        #expect(home.transcriptSearch.isEmpty)
        #expect(home.litTurn == 1)
        #expect(home.turnJump?.turn == 1)
    }

    @Test func aMeetingWithoutATranscriptHasNoChat() throws {
        let harness = MeetingHarness()
        let meeting = Meeting(title: "Meeting", startedAt: Date(), app: .mac, state: .transcribing)
        try harness.store.saveMeeting(meeting)
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(meeting.id)
        #expect(home.meetingChat == nil)
    }

    @Test func answersReadAsLinesWithTheirTimesAsLinks() {
        let lines = MeetingChatAnswer.lines(of: "Four things:\n- Check with finance. [01:22]\n• Send the guide.")
        #expect(lines == [
            .init(text: "Four things:", isItem: false),
            .init(text: "Check with finance. [01:22]", isItem: true),
            .init(text: "Send the guide.", isItem: true),
        ])
        let linked = MeetingChatAnswer.linked("Check with finance. [01:22]")
        #expect(String(linked.characters) == "Check with finance. 01:22")
        let link = linked.runs.compactMap { $0.link }.first
        #expect(link.flatMap(MeetingChatAnswer.seconds(in:)) == 82)
    }

    @Test func settingsFromBeforeChatAnswerWithHaiku() throws {
        let older = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(older.meetingChatModel == .haiku)
        let local = try JSONDecoder().decode(
            AppPreferences.self, from: Data(#"{"meetingChatModel":"apple-on-device"}"#.utf8)
        )
        #expect(local.meetingChatModel == .haiku)
    }

    /// Settings › Meetings › Chat model and the chat's menu are one setting: a choice in Settings shows in the
    /// meeting already open.
    @Test func aModelChosenInSettingsShowsInTheOpenChat() async throws {
        let harness = MeetingHarness()
        let (home, _) = try openMeeting(harness)
        let chat = try #require(home.meetingChat)
        let settings = SettingsViewModel(services: harness.services)
        settings.reload()

        settings.setMeetingChatModel(.sonnet)
        #expect(await eventually { chat.model == .sonnet })
        #expect(try harness.base.settings.preferences().meetingChatModel == .sonnet)
    }

    /// With Settings open, a model chosen in the chat stays chosen when something else is changed in Settings, which
    /// saved its older copy of the settings over it.
    @Test func aModelChosenInTheChatStaysWhenSettingsChangeSomethingElse() async throws {
        let harness = MeetingHarness()
        let settings = SettingsViewModel(services: harness.services)
        settings.reload()
        let (home, _) = try openMeeting(harness)
        let chat = try #require(home.meetingChat)

        chat.setModel(.opus)
        #expect(await eventually { settings.preferences.meetingChatModel == .opus })
        settings.setProofreadQuickFix(true)
        #expect(try harness.base.settings.preferences().meetingChatModel == .opus)
        #expect(try harness.base.settings.preferences().proofreadQuickFix)
    }
}
