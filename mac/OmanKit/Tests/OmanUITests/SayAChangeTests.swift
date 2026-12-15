import Foundation
import OmanCore
import Testing
@testable import OmanUI

@MainActor
@Suite struct SayAChangeTests {
    private let selected = "I wanted to reach out to let you know that I can't attend tomorrow's review."
    private let changed = "Sorry, I can't make tomorrow's review."

    private func harness(selecting text: String? = nil, answer: [String]? = nil) -> Harness {
        let harness = Harness()
        harness.system.selection = SelectionCapture(app: Harness.slack, text: text)
        harness.writing.script(deltas: answer ?? [changed])
        return harness
    }

    private func setPreferences(_ harness: Harness, _ change: (inout AppPreferences) -> Void) throws {
        var preferences = try harness.settings.preferences()
        change(&preferences)
        try harness.settings.setPreferences(preferences)
    }

    /// Holds the key, says `words`, and lets go after a second: the change is then written.
    private func say(
        _ words: String, _ change: SpokenChangeController, _ dictation: DictationController, _ harness: Harness,
        clock: TestClock
    ) async throws {
        change.pressed()
        #expect(await eventually { dictation.phase == .listening })
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: words)
        clock.advance(1)
        change.released()
        #expect(await eventually { change.phase != .listening && change.phase != .writing })
    }

    // MARK: What the words ask for

    @Test func wordsThatNameAnActionRunIt() {
        let bullets = CustomAction(name: "Bullet points", instruction: "Turn this into bullet points.")
        let empty = CustomAction(name: "Shorter", instruction: "")
        #expect(SpokenCommand.match("Proofread.", actions: []) == .proofread)
        #expect(SpokenCommand.match("proofread it please", actions: []) == .proofread)
        #expect(SpokenCommand.match("Rewrite this", actions: []) == .rewrite)
        #expect(SpokenCommand.match("explain", actions: []) == .explain)
        #expect(SpokenCommand.match("bullet points", actions: [bullets]) == .custom(bullets))
        #expect(SpokenCommand.match("Bullet Points, please!", actions: [bullets]) == .custom(bullets))
        // An action without an instruction can't run, so its name is an instruction.
        #expect(SpokenCommand.match("shorter", actions: [empty]) == .instruction("shorter"))
        // A name inside a longer sentence is an instruction.
        #expect(SpokenCommand.match("make it shorter and rewrite the ending", actions: [])
            == .instruction("make it shorter and rewrite the ending"))
    }

    @Test func thePersonsOwnActionComesBeforeOneOfTheSameName() {
        let mine = CustomAction(name: "Proofread", instruction: "Fix only typos.")
        #expect(SpokenCommand.match("proofread", actions: [mine]) == .custom(mine))
    }

    @Test func eachKindOfRequestIsSentAsThePanelSendsIt() {
        let read = CustomAction(name: "Summary", instruction: "Summarise it.", output: .read)
        let (instruction, styled) = SpokenChangeController.task(for: "shorter", selection: "Text", actions: [])
        #expect(instruction == .rewrite(text: "Text", instruction: "shorter"))
        #expect(styled)
        let (explain, explainStyled) = SpokenChangeController.task(for: "Explain", selection: "Text", actions: [])
        #expect(explain == .explain(text: "Text"))
        #expect(!explainStyled)
        let (summary, summaryStyled) = SpokenChangeController.task(for: "summary", selection: "Text", actions: [read])
        #expect(summary == .custom(text: "Text", instruction: "Summarise it.", output: .read))
        #expect(!summaryStyled)
        let (compose, composeStyled) = SpokenChangeController.task(for: "tell Dan I'm late", selection: nil, actions: [])
        #expect(compose == .compose(request: "tell Dan I'm late", selectedText: nil))
        #expect(composeStyled)
    }

    // MARK: Settings

    @Test func theChangeIsShownFirstAndHoldToDictateIsLeftAloneUntilTurnedOn() throws {
        let fresh = AppPreferences()
        #expect(fresh.showsChangeBeforeApplying)
        #expect(!fresh.holdToDictateSaysChange)
        #expect(fresh.sayChangeKey == nil)
        #expect(fresh.combo(for: .sayChange) == nil)
        let older = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(older.showsChangeBeforeApplying)
        #expect(!older.holdToDictateSaysChange)

        var preferences = AppPreferences()
        preferences.sayChangeKey = .rightCommand
        preferences.showsChangeBeforeApplying = false
        preferences.holdToDictateSaysChange = true
        let saved = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(preferences))
        #expect(saved.sayChangeKey == .rightCommand)
        #expect(!saved.showsChangeBeforeApplying)
        #expect(saved.holdToDictateSaysChange)
        #expect(saved.dictationChords.contains(.rightCommand))
        #expect(ShortcutAction(storageKey: "sayChange") == .sayChange)
        #expect(ShortcutAction.sayChange.isGlobal)
    }

    @Test func keysCantBothDictateAndSayAChange() {
        let harness = Harness()
        let settings = harness.makeSettings()
        settings.reload()
        settings.setDictationKeys(.rightOption, for: .dictateHold)
        settings.setDictationKeys(.rightOption, for: .sayChange)
        #expect(settings.preferences.sayChangeKey == .rightOption)
        #expect(settings.preferences.dictationHoldKey == nil)
        settings.setDictationKeys(.rightOption, for: .dictateLong)
        #expect(settings.preferences.sayChangeKey == nil)
        #expect(settings.preferences.dictationLongKey == .rightOption)
        #expect(harness.system.watchedKeys == [.rightOption])
        #expect(settings.title(for: .sayChange) == "Say a change")
    }

    @Test func settingsTurnsTheTwoSwitchesOnAndOff() throws {
        let harness = Harness()
        let settings = harness.makeSettings()
        settings.reload()
        settings.setShowsChangeBeforeApplying(false)
        settings.setHoldToDictateSaysChange(true)
        #expect(try !harness.settings.preferences().showsChangeBeforeApplying)
        #expect(try harness.settings.preferences().holdToDictateSaysChange)
    }

    // MARK: Saying a change

    @Test func aChangeIsHeardWrittenAndWaitsForReplace() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)

        change.pressed()
        #expect(change.phase == .listening)
        #expect(dictation.purpose == .change)
        #expect(await eventually { change.target == .selection(text: selected, app: Harness.slack) })
        #expect(await eventually { dictation.phase == .listening })
        #expect(!dictation.offersModelSwitch)
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: "shorter")
        clock.advance(1.2)
        change.released()
        #expect(await eventually { change.phase == .review })

        let request = try #require(harness.writing.requests.first)
        #expect(request.task == .rewrite(text: selected, instruction: "shorter"))
        #expect(request.context == WritingContext())
        #expect(change.result == changed)
        #expect(change.instruction == "shorter")
        #expect(harness.system.replaceCalls.isEmpty)
        // An instruction isn't a transcript.
        #expect(harness.dictations.saved.isEmpty)
        #expect(dictation.lastText == nil)
        // The pill stayed for the review, and Esc now leaves it.
        #expect(harness.dictationPresenter.hideCount == 0)
        #expect(harness.system.temporary[.cancelDictation] == DictationController.escape)
        #expect(change.countLabel.hasSuffix("words") || change.countLabel.hasSuffix("changes"))

        change.apply()
        #expect(await eventually { change.phase == .idle })
        let call = try #require(harness.system.replaceCalls.first)
        #expect(call.expected == selected)
        #expect(call.text == changed)
        #expect(harness.changePresenter.pillHidden == 1)
        #expect(harness.changePresenter.statuses.last == .done)
        #expect(harness.actions.recorded.first?.kind == .rewrite)
        #expect(harness.actions.recorded.first?.applied == true)
        #expect(change.last?.outcome == .applied)
        #expect(harness.system.temporary[.cancelDictation] == nil)
    }

    @Test func theStyleRememberedForTheAppIsUsed() async throws {
        let harness = harness(selecting: selected)
        let work = WritingStyle(name: "Work", samples: [StyleSample(text: "Thanks, see you then.")])
        harness.styles.seed([work])
        try harness.styles.setLastStyleChoice(StyleChoice(styleID: work.id), forApp: TemplateMemory.key(for: Harness.slack))
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("warmer", change, dictation, harness, clock: clock)
        #expect(harness.writing.requests.first?.style == work)
        #expect(change.styleName == "Work")
    }

    @Test func aTapOfTheKeyPutsTheChangeIn() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        #expect(change.phase == .review)

        change.pressed()
        clock.advance(0.1)
        change.released()
        #expect(await eventually { change.phase == .idle })
        #expect(harness.system.replaceCalls.count == 1)
    }

    @Test func holdingTheKeyAgainChangesTheResultFurther() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)

        harness.writing.script(deltas: ["Sorry, I can't make tomorrow's review. Thank you!"])
        change.pressed()
        #expect(await eventually { dictation.phase == .listening })
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: "and end with a thank you")
        clock.advance(1)
        change.released()
        #expect(await eventually { change.phase == .review && harness.writing.requests.count == 2 })

        let request = try #require(harness.writing.requests.last)
        #expect(request.task == .rewrite(text: selected, instruction: "shorter"))
        #expect(request.refinement == Refinement(currentDraft: changed, adjustment: "and end with a thank you"))
        #expect(change.result == "Sorry, I can't make tomorrow's review. Thank you!")
        #expect(change.instruction == "and end with a thank you")
    }

    @Test func aFurtherChangeCancelledGoesBackToTheOneBefore() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)

        change.pressed()
        #expect(await eventually { dictation.phase == .listening })
        change.keepMine()
        #expect(await eventually { change.phase == .review })
        #expect(change.result == changed)
        #expect(change.instruction == "shorter")
        #expect(harness.dictationPresenter.hideCount == 0)

        change.keepMine()
        #expect(change.phase == .idle)
        #expect(harness.system.replaceCalls.isEmpty)
        #expect(change.last?.outcome == .notPutIn)
        #expect(harness.changePresenter.pillHidden == 1)
    }

    @Test func keepMinePutsNothingIn() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        change.keepMine()
        #expect(change.phase == .idle)
        #expect(harness.system.replaceCalls.isEmpty)
        #expect(harness.actions.recorded.first?.applied == false)
        #expect(change.hasLast)
    }

    @Test func withTheReviewOffTheChangeGoesStraightIn() async throws {
        let harness = harness(selecting: selected)
        try setPreferences(harness) { $0.showsChangeBeforeApplying = false }
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        #expect(await eventually { change.phase == .idle })
        #expect(harness.system.replaceCalls.map(\.text) == [changed])
    }

    @Test func withNothingSelectedTheWordsAreWrittenAtTheCursor() async throws {
        let harness = harness(selecting: nil, answer: ["Hey Dan, I can't make the 3pm sync."])
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("tell Dan I can't make the 3pm sync", change, dictation, harness, clock: clock)

        #expect(change.target == .cursor(app: Harness.slack))
        #expect(change.insertsAtCursor)
        #expect(harness.writing.requests.first?.task
            == .compose(request: "tell Dan I can't make the 3pm sync", selectedText: nil))
        change.apply()
        #expect(await eventually { change.phase == .idle })
        #expect(harness.system.insertCalls.first?.text == "Hey Dan, I can't make the 3pm sync.")
        #expect(harness.system.insertCalls.first?.app == Harness.slack)
    }

    @Test func anExplanationIsOnlyToRead() async throws {
        let harness = harness(selecting: selected, answer: ["A polite no for now."])
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("explain", change, dictation, harness, clock: clock)
        #expect(change.isOnlyToRead)
        #expect(change.countLabel == "To read")
        change.apply()
        #expect(harness.system.replaceCalls.isEmpty)
        change.copy()
        #expect(harness.system.copied == ["A polite no for now."])
        #expect(change.phase == .idle)
    }

    @Test func aSelectionThatChangedLeavesTheChangeInThePill() async throws {
        let harness = harness(selecting: selected)
        harness.system.replaceOutcome = .selectionChanged
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        change.apply()
        #expect(await eventually { change.problem == .selectionChanged })
        #expect(change.phase == .review)
        #expect(change.last?.outcome == .notPasted(.selectionChanged))
        // Only Copy and Cancel now: Replace does nothing.
        change.apply()
        #expect(harness.system.replaceCalls.count == 1)
        change.copy()
        #expect(harness.system.copied == [changed])
    }

    @Test func movingToAnotherAppPutsNothingIn() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        harness.system.frontmostApp = SourceApp(name: "Mail", bundleID: "com.apple.mail", processID: 7)
        change.apply()
        #expect(await eventually { change.problem == .movedAway })
        #expect(harness.system.replaceCalls.isEmpty)
    }

    @Test func aTerminalNeedsASecondReplace() async throws {
        let terminal = SourceApp(name: "Terminal", bundleID: "com.apple.Terminal", processID: 9)
        let harness = harness(answer: ["ls -la"])
        harness.system.selection = SelectionCapture(app: terminal, text: "ls")
        harness.system.frontmostApp = terminal
        try setPreferences(harness) { $0.showsChangeBeforeApplying = false }
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("with hidden files", change, dictation, harness, clock: clock)
        // Even with the review off, a terminal waits for a look.
        #expect(change.phase == .review)
        change.apply()
        #expect(change.notice?.contains("Terminal") == true)
        #expect(harness.system.replaceCalls.isEmpty)
        change.apply()
        #expect(await eventually { harness.system.replaceCalls.count == 1 })
    }

    @Test func aFailedRequestShowsWhyAndCanBeTriedAgain() async throws {
        let harness = harness(selecting: selected)
        harness.writing.script(deltas: [], error: WritingError.overloaded)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        #expect(change.phase == .failed)
        #expect(change.errorMessage == WritingError.overloaded.localizedDescription)

        harness.writing.script(deltas: [changed])
        change.tryAgain()
        #expect(await eventually { change.phase == .review })
        #expect(change.result == changed)
    }

    @Test func withoutAKeyThePillSaysSo() async throws {
        let harness = Harness(key: nil)
        harness.system.selection = SelectionCapture(app: Harness.slack, text: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        #expect(change.phase == .failed)
        #expect(change.errorMessage == WritingError.missingAPIKey.localizedDescription)
        #expect(harness.writing.requests.isEmpty)
    }

    @Test func aTapStartsListeningUntilAnotherTap() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        change.pressed()
        clock.advance(0.1)
        change.released()
        #expect(dictation.mode == .long)
        #expect(await eventually { dictation.phase == .listening })
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: "shorter")
        change.pressed()
        change.released()
        #expect(await eventually { change.phase == .review })
    }

    @Test func sayingNothingEndsQuietly() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        change.pressed()
        #expect(await eventually { dictation.phase == .listening })
        harness.speech.sessions.last?.willFinish(with: "  ")
        clock.advance(1)
        change.released()
        #expect(await eventually { dictation.phase == .idle })
        #expect(change.phase == .idle)
        #expect(harness.writing.requests.isEmpty)
        #expect(harness.dictationPresenter.hideCount == 1)
    }

    @Test func aDictationOfWordsLeavesAChangeOnShow() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        dictation.holdPressed(into: nil)
        #expect(change.phase == .idle)
        #expect(dictation.purpose == .words)
        #expect(change.last?.outcome == .notPutIn)
        dictation.cancel()
    }

    // MARK: Hold to dictate

    @Test func holdToDictateSaysAChangeOnlyWhenTurnedOnAndTextIsSelected() async throws {
        let harness = harness(selecting: selected)
        try setPreferences(harness) { $0.holdToDictateSaysChange = true }
        let (change, dictation) = harness.makeSpokenChange()
        dictation.holdPressed(into: nil)
        #expect(await eventually { dictation.purpose == .change })
        #expect(await eventually { dictation.phase == .listening })
        harness.speech.sessions.last?.willFinish(with: "shorter")
        dictation.holdReleased()
        #expect(await eventually { change.phase == .review })
        #expect(harness.system.insertCalls.isEmpty)
    }

    @Test func holdToDictateWithNothingSelectedStillDictates() async throws {
        let harness = harness(selecting: nil)
        try setPreferences(harness) { $0.holdToDictateSaysChange = true }
        let (change, dictation) = harness.makeSpokenChange()
        dictation.holdPressed(into: nil)
        #expect(await eventually { dictation.phase == .listening })
        #expect(await eventually { harness.system.captureCount == 1 })
        #expect(dictation.purpose == .words)
        harness.speech.sessions.last?.willFinish(with: "Hello there.")
        dictation.holdReleased()
        #expect(await eventually { dictation.phase == .idle })
        #expect(harness.system.insertCalls.map(\.text) == ["Hello there."])
        #expect(change.phase == .idle)
    }

    @Test func holdToDictateIsLeftAloneWhenOff() async throws {
        let harness = harness(selecting: selected)
        let (_, dictation) = harness.makeSpokenChange()
        dictation.holdPressed(into: nil)
        #expect(await eventually { dictation.phase == .listening })
        #expect(harness.system.captureCount == 0)
        dictation.cancel()
    }

    // MARK: Keys held on their own

    @Test func keysOnTheirOwnSayAChangeAndATapPutsItIn() async throws {
        let harness = harness(selecting: selected)
        try setPreferences(harness) { $0.sayChangeKey = .rightCommand }
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        let keys = ModifierKeyDictation(
            controller: dictation, preferences: { (try? harness.settings.preferences()) ?? AppPreferences() },
            holdDelay: .milliseconds(10), now: { clock.date }
        )
        keys.change = change
        keys.handle(.down(.rightCommand)) { nil }
        #expect(await eventually { dictation.phase == .listening })
        #expect(dictation.purpose == .change)
        // OmanAI's own ⌘C arrives as another key and doesn't stop it.
        keys.handle(.otherKey) { nil }
        harness.speech.sessions.last?.willFinish(with: "shorter")
        clock.advance(1)
        keys.handle(.up(.rightCommand)) { nil }
        #expect(await eventually { change.phase == .review })

        keys.handle(.down(.rightCommand)) { nil }
        keys.handle(.up(.rightCommand)) { nil }
        #expect(await eventually { harness.system.replaceCalls.count == 1 })
    }

    @Test func keysUsedWithAnotherKeyStartNothing() async throws {
        let harness = harness(selecting: selected)
        try setPreferences(harness) { $0.sayChangeKey = .rightOption }
        let (change, dictation) = harness.makeSpokenChange()
        let keys = ModifierKeyDictation(
            controller: dictation, preferences: { (try? harness.settings.preferences()) ?? AppPreferences() },
            holdDelay: .milliseconds(200)
        )
        keys.change = change
        keys.handle(.down(.rightOption)) { nil }
        keys.handle(.otherKey) { nil }
        keys.handle(.up(.rightOption)) { nil }
        try await Task.sleep(for: .milliseconds(300))
        #expect(change.phase == .idle)
        #expect(!dictation.isActive)
    }

    // MARK: The panel

    @Test func openInPanelShowsTheChangeWithReplace() async throws {
        let harness = harness(selecting: selected)
        let panel = harness.makePanel()
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(panel: panel, clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        change.openInPanel()
        #expect(harness.changePresenter.panelOpenings == 1)
        #expect(change.phase == .idle)

        panel.showLastSpokenChange()
        #expect(panel.screen == .result)
        #expect(panel.draft == changed)
        #expect(panel.canApplyResult)
        #expect(panel.primaryActionTitle == "Replace")
        #expect(panel.lastRequest?.task == .rewrite(text: selected, instruction: "shorter"))
    }

    @Test func aChangeThatWentInIsOnlyForReadingInThePanel() async throws {
        let harness = harness(selecting: selected)
        let panel = harness.makePanel()
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(panel: panel, clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        change.apply()
        #expect(await eventually { change.phase == .idle })

        panel.showLastSpokenChange()
        #expect(panel.screen == .result)
        #expect(!panel.canApplyResult)
        #expect(panel.notice?.contains("⌘Z in Slack") == true)
    }

    @Test func theCheckMarkShowsTheLastChangeWhenClicked() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        change.apply()
        #expect(await eventually { change.phase == .idle })
        #expect(change.iconClicked())
        #expect(harness.changePresenter.panelOpenings == 1)
        #expect(!change.iconClicked())
    }

    @Test func thePanelOpeningLeavesAChangeOnShow() async throws {
        let harness = harness(selecting: selected)
        let panel = harness.makePanel()
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(panel: panel, clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        panel.begin(with: SelectionCapture(app: Harness.slack, text: selected))
        #expect(change.phase == .idle)
        #expect(harness.system.replaceCalls.isEmpty)
    }

    // MARK: The pill

    @Test func thePillSaysWhatIsHappening() async throws {
        let harness = harness(selecting: selected)
        let clock = TestClock()
        let (change, dictation) = harness.makeSpokenChange(clock: clock)
        try await say("shorter", change, dictation, harness, clock: clock)
        #expect(DictationPillView.capsuleText(change) == change.countLabel)
        #expect(DictationPillView.wordCount(selected) == "15 words")
        #expect(DictationPillView.firstLine(of: "One\nTwo") == "One")
        harness.system.replaceOutcome = .selectionChanged
        change.apply()
        #expect(await eventually { change.problem != nil })
        #expect(DictationPillView.capsuleText(change) == "Nothing went in")
        #expect(DictationPillView.noticeLine(change)?.contains("selection changed") == true)
    }
}
