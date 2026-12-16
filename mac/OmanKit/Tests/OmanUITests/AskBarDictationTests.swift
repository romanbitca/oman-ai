import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// The microphone in the meeting chat's Ask bar: what is said goes into the question, which waits to be sent.
@MainActor
@Suite struct AskBarDictationTests {
    private func openChat(_ harness: MeetingHarness) throws -> MeetingChatModel {
        let meeting = Meeting(
            title: "Pricing review", startedAt: Date(timeIntervalSince1970: 5_000),
            endedAt: Date(timeIntervalSince1970: 6_800), app: .meet
        )
        try harness.store.saveMeeting(meeting)
        try harness.store.setTurns(
            [MeetingTurn(start: 0, end: 4, speaker: .others, text: "Can billing start in February?")],
            ofMeeting: meeting.id
        )
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(meeting.id)
        return try #require(home.meetingChat)
    }

    private func listening(_ harness: MeetingHarness, _ chat: MeetingChatModel) async throws -> FakeDictationSession {
        #expect(await eventually { chat.dictation.phase == .listening })
        return try #require(harness.base.speech.sessions.last)
    }

    @Test func whatIsSaidGoesAfterWhatWasTypedAndWaitsToBeSent() async throws {
        let harness = MeetingHarness()
        var preferences = try harness.base.settings.preferences()
        preferences.dictationWords = ["Kubernetes"]
        try harness.base.settings.setPreferences(preferences)
        let chat = try openChat(harness)
        #expect(chat.dictation.isAvailable)

        chat.question = "About billing:"
        chat.dictation.toggle()
        let session = try await listening(harness, chat)
        session.send(.transcript(LiveTranscript(confirmed: "um when does it", tentative: "start")))
        #expect(await eventually { chat.question == "About billing: when does it start" })

        session.willFinish(with: "um when does it start on kubernetes?")
        chat.dictation.toggle()
        #expect(await eventually { chat.dictation.phase == .idle })
        #expect(chat.question == "About billing: when does it start on Kubernetes?")
        #expect(harness.chat.requests.isEmpty, "The question waits to be read and sent")
        #expect(harness.base.dictations.saved.isEmpty, "No transcript is kept of a question")
    }

    @Test func askingWhileListeningSendsOnceTheLastWordsAreIn() async throws {
        let harness = MeetingHarness()
        harness.chat.script(["In February [00:00]."])
        let chat = try openChat(harness)

        chat.dictation.toggle()
        let session = try await listening(harness, chat)
        session.send(.transcript(LiveTranscript(confirmed: "When does billing")))
        #expect(await eventually { chat.canAsk })
        session.willFinish(with: "When does billing start?")
        chat.ask()
        #expect(await eventually { harness.chat.requests.count == 1 })
        #expect(harness.chat.requests.first?.question == "When does billing start?")
        #expect(chat.question.isEmpty)
        #expect(chat.dictation.phase == .idle)
    }

    @Test func closingTheMeetingStopsTheMicrophoneAndLeavesTheFieldAsItWas() async throws {
        let harness = MeetingHarness()
        let chat = try openChat(harness)
        chat.question = "Typed"
        chat.dictation.toggle()
        let session = try await listening(harness, chat)
        session.send(.transcript(LiveTranscript(confirmed: "and said")))
        #expect(await eventually { chat.question == "Typed and said" })

        chat.close()
        #expect(chat.dictation.phase == .idle)
        #expect(chat.question == "Typed")
        #expect(await eventually { session.cancelled })
    }

    @Test func aModelThatNeedsADownloadOrNoMicrophoneSaysWhy() async throws {
        let harness = MeetingHarness()
        harness.base.speech.setStatus(.needsDownload(bytes: 1), for: .apple)
        let chat = try openChat(harness)
        chat.dictation.toggle()
        #expect(await eventually { chat.dictation.phase == .idle })
        #expect(chat.dictation.problem == DictationError.modelNotReady(.apple).message)
        #expect(harness.base.speech.sessions.isEmpty)

        harness.base.speech.setStatus(.ready, for: .apple)
        harness.base.system.microphoneAccess = .denied
        chat.dictation.toggle()
        #expect(await eventually { chat.dictation.phase == .idle })
        #expect(chat.dictation.problem == DictationError.microphoneDenied.message)

        harness.base.system.microphoneAccess = .granted
        chat.dictation.toggle()
        _ = try await listening(harness, chat)
        #expect(chat.dictation.problem == nil, "A new start clears the last problem")
    }
}
