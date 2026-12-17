import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// The window's Write page: the action picked at the top runs at once, the style beside it writes the result again,
/// Replace makes the result the text, a described change goes to the result or the text, and the page opens from the
/// toolbar, a dictation and turns of a meeting.
@MainActor
@Suite struct WritePageTests {
    private func openWrite(_ harness: Harness) throws -> (HomeViewModel, WriteModel) {
        let home = HomeViewModel(services: harness.services)
        home.openWrite()
        return (home, try #require(home.write))
    }

    private func finish(_ write: WriteModel) async {
        await write.panel.runningTask?.value
    }

    @Test func theToolbarsWriteOpensAnEmptyPageAndFindsItAsItWasLeft() throws {
        let harness = Harness(key: nil)
        // Write keeps its results on the page, so it needs neither a key nor Accessibility to open.
        harness.system.isAccessibilityGranted = false
        let (home, write) = try openWrite(harness)
        #expect(home.isWriting)
        #expect(write.text.isEmpty)
        #expect(write.action == nil)
        #expect(write.panel.screen != .setup)

        write.text = "teh cat sat"
        home.closeWrite()
        #expect(!home.isWriting)
        #expect(home.page == .home, "Back on the page it was opened from")
        home.openWrite()
        #expect(write.text == "teh cat sat")

        // Choosing a page leaves Write.
        home.page = .dictations
        #expect(!home.isWriting)
    }

    @Test func pickingAnActionRunsItAndAnotherChangesTheResult() async throws {
        let harness = Harness()
        let (_, write) = try openWrite(harness)
        write.run(.proofread)
        #expect(harness.writing.requests.isEmpty, "Nothing runs on an empty text")

        harness.writing.script(deltas: ["The cat sat."])
        write.text = "teh cat sat"
        write.run(.proofread)
        await finish(write)
        #expect(write.hasResult)
        #expect(write.action == .proofread)
        #expect(write.panel.draft == "The cat sat.")
        #expect(harness.writing.requests.last?.task == .proofread(text: "teh cat sat"))
        #expect(write.changeCount == 2)

        // Picked again on the same text, it doesn't run again.
        write.run(.proofread)
        #expect(harness.writing.requests.count == 1)

        harness.writing.script(deltas: ["A cat was sitting."])
        write.run(.rewrite)
        await finish(write)
        #expect(write.action == .rewrite)
        #expect(harness.writing.requests.last?.task == .rewrite(text: "teh cat sat", instruction: nil))
        #expect(write.panel.draft == "A cat was sitting.")
        #expect(write.changeCount == nil, "Only a proofread counts its changes")

        // Typing runs nothing. Picked again on a changed text, it runs on the text as it is now.
        write.text = "teh dog sat"
        #expect(harness.writing.requests.count == 2)
        write.run(.rewrite)
        await finish(write)
        #expect(harness.writing.requests.last?.task == .rewrite(text: "teh dog sat", instruction: nil))
    }

    @Test func theStylePickedWritesTheResultAgainInItUnlessItTakesNoStyle() async throws {
        let harness = Harness()
        let style = WritingStyle(name: "Slack", samples: [StyleSample(text: "yo")])
        harness.styles.seed([style])
        let (_, write) = try openWrite(harness)
        write.text = "can you send it"

        // With no result, picking a style only chooses it.
        write.chooseStyle(style.id)
        #expect(harness.writing.requests.isEmpty)
        write.chooseStyle(nil)

        write.run(.rewrite)
        await finish(write)
        #expect(harness.writing.requests.last?.style == nil)
        write.chooseStyle(style.id)
        await finish(write)
        #expect(harness.writing.requests.count == 2)
        #expect(harness.writing.requests.last?.style?.id == style.id)
        #expect(harness.writing.requests.last?.task == .rewrite(text: "can you send it", instruction: nil))

        write.run(.explain)
        await finish(write)
        #expect(harness.writing.requests.count == 3)
        write.chooseStyle(nil)
        #expect(harness.writing.requests.count == 3, "An explanation isn't written in a style")
        #expect(write.panel.selectedStyleID == nil)
    }

    @Test func replaceMakesTheResultTheTextAndAnExplanationIsOnlyCopied() async throws {
        let harness = Harness()
        harness.writing.script(deltas: ["The cat sat."])
        let (_, write) = try openWrite(harness)
        write.text = "teh cat sat"
        write.run(.proofread)
        await finish(write)
        #expect(write.canChangeResult)
        write.replace()
        #expect(write.text == "The cat sat.")
        #expect(!write.hasResult)
        #expect(write.action == nil)

        harness.writing.script(deltas: ["A reader hears a plain statement."])
        write.run(.explain)
        await finish(write)
        #expect(write.hasResult)
        #expect(write.isOnlyToRead)
        #expect(!write.canChangeResult)
        #expect(!write.offersOriginal)
        write.replace()
        #expect(write.text == "The cat sat.", "An explanation never takes the text's place")
        write.copy()
        #expect(harness.system.copied.last == "A reader hears a plain statement.")
    }

    @Test func aDescribedChangeGoesToTheResultOrTheTextOrWritesNewText() async throws {
        let harness = Harness()
        let (_, write) = try openWrite(harness)

        // No text yet: the description is what to write.
        write.describe = "  A note to Dana about Friday  "
        write.sendDescription()
        await finish(write)
        #expect(harness.writing.requests.last?.task == .compose(request: "A note to Dana about Friday", selectedText: nil))
        #expect(write.describe.isEmpty)
        #expect(write.panel.composePrompt.isEmpty)
        write.replace()
        #expect(write.text == "Hello world")

        // A text and no result: the text is rewritten as described.
        write.describe = "friendlier"
        write.sendDescription()
        await finish(write)
        #expect(harness.writing.requests.last?.task == .rewrite(text: "Hello world", instruction: "friendlier"))
        #expect(write.action == .described("friendlier"))
        #expect(write.panel.instruction.isEmpty)

        // A result on show: the change is to the result.
        harness.writing.script(deltas: ["Hi!"])
        write.describe = "shorter"
        write.sendDescription()
        await finish(write)
        let refined = try #require(harness.writing.requests.last)
        #expect(refined.task == .rewrite(text: "Hello world", instruction: "friendlier"))
        #expect(refined.refinement == Refinement(currentDraft: "Hello world", adjustment: "shorter"))
        #expect(write.panel.draft == "Hi!")

        // An explanation can't be changed: a description rewrites the text again.
        write.run(.explain)
        await finish(write)
        write.describe = "warmer"
        write.sendDescription()
        await finish(write)
        #expect(harness.writing.requests.last?.task == .rewrite(text: "Hello world", instruction: "warmer"))
        #expect(harness.writing.requests.last?.refinement == nil)
    }

    @Test func tryAgainWritesAnotherVersionOrRunsOnTheTextAsItIsNow() async throws {
        let harness = Harness()
        let (_, write) = try openWrite(harness)
        write.text = "first"
        write.run(.rewrite)
        await finish(write)
        write.tryAgain()
        await finish(write)
        #expect(harness.writing.requests.last?.refinement?.adjustment == "Write a different version of this.")

        write.text = "second"
        write.tryAgain()
        await finish(write)
        #expect(harness.writing.requests.last?.task == .rewrite(text: "second", instruction: nil))
        #expect(harness.writing.requests.last?.refinement == nil)
    }

    @Test func stopLeavesNoResult() async throws {
        let harness = Harness()
        harness.writing.script(deltas: ["Half"], staysOpen: true)
        let (_, write) = try openWrite(harness)
        write.text = "some text"
        write.run(.rewrite)
        #expect(write.isWorking)
        #expect(await eventually { write.panel.draft == "Half" })
        write.stop()
        #expect(!write.isWorking)
        #expect(!write.hasResult)
        #expect(write.action == nil)
        #expect(write.panel.draft.isEmpty)
    }

    @Test func aMissingKeyIsSaidWhenAnActionRunsWithSettingsAtHand() throws {
        let harness = Harness(key: nil)
        let (home, write) = try openWrite(harness)
        var opened = 0
        home.openSettings = { opened += 1 }
        write.text = "teh cat"
        write.run(.proofread)
        #expect(write.hasFailed)
        #expect(write.panel.offersSettings)
        #expect(harness.writing.requests.isEmpty)
        write.panel.openSettings()
        #expect(opened == 1)
    }

    @Test func theirOwnActionsRunFromTheMenuAndAReadOnlyOneTakesNoStyle() async throws {
        let harness = Harness()
        let shorter = CustomAction(name: "Shorter", instruction: "Make it shorter", output: .paste)
        let tone = CustomAction(name: "Tone", instruction: "Say what tone this has", output: .read)
        harness.customActions.seed([shorter, tone, CustomAction(name: "Empty")])
        let style = WritingStyle(name: "Mail")
        harness.styles.seed([style])
        let (_, write) = try openWrite(harness)
        #expect(write.panel.customActions.map(\.name) == ["Shorter", "Tone"], "An action without an instruction can't run")
        write.text = "a long text"

        write.run(shorter)
        await finish(write)
        #expect(write.customAction?.id == shorter.id)
        #expect(harness.writing.requests.last?.task == .custom(text: "a long text", instruction: "Make it shorter", output: .paste))
        write.chooseStyle(style.id)
        await finish(write)
        #expect(harness.writing.requests.count == 2, "Its result is written again in the style")

        write.run(tone)
        await finish(write)
        #expect(write.isOnlyToRead)
        write.chooseStyle(nil)
        #expect(harness.writing.requests.count == 3)
    }

    @Test func aDictationsRowOpensWriteOnItsWordsAfresh() async throws {
        let harness = Harness()
        let (home, write) = try openWrite(harness)
        write.text = "old"
        write.run(.proofread)
        await finish(write)
        home.closeWrite()
        home.page = .dictations

        home.openWrite(with: "what was said")
        #expect(home.isWriting)
        #expect(home.page == .dictations, "The sidebar keeps the page it was opened from")
        #expect(write.text == "what was said")
        #expect(!write.hasResult)
        #expect(write.action == nil)
    }

    @Test func dictatedWordsGoIntoTheTextAndAnActionWaitsForTheLast() async throws {
        let harness = Harness()
        let (home, write) = try openWrite(harness)
        write.text = "Dear Dana,"
        write.dictation.toggle()
        #expect(await eventually { write.dictation.phase == .listening })
        #expect(write.dictation.listeningSince != nil)
        let session = try #require(harness.speech.sessions.last)
        session.send(.transcript(LiveTranscript(confirmed: "thanks for", tentative: "today")))
        #expect(await eventually { write.text == "Dear Dana, thanks for today" })

        session.willFinish(with: "thanks for today and see you friday")
        write.run(.proofread)
        #expect(await eventually { write.isWorking || write.hasResult })
        #expect(harness.writing.requests.last?.task == .proofread(text: "Dear Dana, thanks for today and see you friday"))
        #expect(write.dictation.phase == .idle)
        #expect(write.dictation.listeningSince == nil)

        // Leaving the page stops a microphone still listening, and keeps what it heard.
        write.dictation.toggle()
        #expect(await eventually { write.dictation.phase == .listening })
        let second = try #require(harness.speech.sessions.last)
        second.willFinish(with: "Best")
        home.closeWrite()
        #expect(await eventually { write.dictation.phase == .idle })
        #expect(write.text.hasSuffix("Best"))
    }
}

/// Turns selected in a meeting open on the Write page.
@MainActor
@Suite struct WriteFromTurnsTests {
    private func openMeeting(_ harness: MeetingHarness) throws -> HomeViewModel {
        let meeting = Meeting(
            title: "Pricing review", startedAt: Date(timeIntervalSince1970: 5_000),
            endedAt: Date(timeIntervalSince1970: 6_800), app: .meet
        )
        try harness.store.saveMeeting(meeting)
        try harness.store.setTurns(
            [
                MeetingTurn(start: 0, end: 4, speaker: MeetingSpeaker(rawValue: "Dana Kim"), text: "Can billing start in February?"),
                MeetingTurn(start: 5, end: 9, speaker: .you, text: "Yes, from the first."),
                MeetingTurn(start: 10, end: 14, speaker: .you, text: "And the setup is free."),
            ],
            ofMeeting: meeting.id
        )
        let home = HomeViewModel(services: harness.services)
        home.reload()
        home.showMeeting(meeting.id)
        return home
    }

    @Test func turnsOfOneVoiceOpenAsTheirWordsAndOfSeveralWithWhoSaidThem() throws {
        let harness = MeetingHarness()
        let home = try openMeeting(harness)
        let meetingID = home.openMeetingID

        home.selectTurns()
        home.toggleTurn(2)
        home.toggleTurn(1)
        home.openSelectedTurnsInWrite()
        let write = try #require(home.write)
        #expect(home.isWriting)
        #expect(write.text == "Yes, from the first.\n\nAnd the setup is free.")
        #expect(!home.isSelectingTurns)

        home.closeWrite()
        #expect(home.page == .meetings)
        #expect(home.openMeetingID == meetingID, "Back on the meeting it was opened from")

        home.selectTurns()
        home.toggleTurn(0)
        home.toggleTurn(1)
        home.openSelectedTurnsInWrite()
        #expect(write.text == "Dana Kim: Can billing start in February?\n\nYou: Yes, from the first.")

        // With none selected there is nothing to open.
        home.closeWrite()
        home.selectTurns()
        home.openSelectedTurnsInWrite()
        #expect(!home.isWriting)
    }
}
