import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

@MainActor
@Suite struct TidyWhatISayTests {
    private static let heard = "So yeah, I can do Thursday. No, wait, Friday works better."
    private static let tidied = "so yeah i can do friday, works better"
    private static let friends = WritingStyle(name: "Friends", samples: [StyleSample(text: "ok cool, see u there")])
    private static let terminal = SourceApp(name: "Terminal", bundleID: "com.apple.Terminal", processID: 7)

    /// A harness with Tidy on, as it is by default, and quick timings.
    private func harness(_ change: (inout AppPreferences) -> Void = { _ in }) -> Harness {
        let harness = Harness()
        var preferences = AppPreferences()
        change(&preferences)
        try? harness.settings.setPreferences(preferences)
        harness.writing.script(deltas: [Self.tidied])
        return harness
    }

    private func dictation(_ harness: Harness) -> DictationController {
        let controller = harness.makeDictation()
        controller.tidyTiming = .init(
            limit: .seconds(1), lineShownFor: .milliseconds(150), afterTakeBack: .milliseconds(50)
        )
        return controller
    }

    /// Holds the key, says `words` and lets go.
    private func say(_ words: String, _ harness: Harness, _ controller: DictationController) async throws {
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: words)
        controller.holdReleased()
    }

    // MARK: Settings

    @Test func tidyIsOnByDefaultAndOlderSettingsTurnItOn() throws {
        let preferences = AppPreferences()
        #expect(preferences.tidiesDictation)
        #expect(preferences.tidyEngine == .automatic)
        #expect(!preferences.showsTidyBeforeInsert)
        let older = try JSONDecoder().decode(AppPreferences.self, from: Data(#"{"removesFillerWords": false}"#.utf8))
        #expect(older.tidiesDictation)
        #expect(older.tidyChoices.isEmpty)
    }

    @Test func choicesForEachAppSurviveSaving() throws {
        var preferences = AppPreferences()
        let id = UUID()
        preferences.tidyChoices = ["a": .asSaid, "b": .asWritten, "c": .style(id)]
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(preferences))
        #expect(decoded.tidyChoices == preferences.tidyChoices)
    }

    @Test func appleTidiesWhereItCanAndClaudeWhereAKeyIsSaved() {
        let off = "Turn on Apple Intelligence"
        #expect(DictationTidy.model(engine: .automatic, appleUnavailable: nil, hasAPIKey: true) == .appleOnDevice)
        #expect(DictationTidy.model(engine: .automatic, appleUnavailable: off, hasAPIKey: true) == .haiku)
        #expect(DictationTidy.model(engine: .automatic, appleUnavailable: off, hasAPIKey: false) == nil)
        #expect(DictationTidy.model(engine: .apple, appleUnavailable: off, hasAPIKey: true) == nil)
        #expect(DictationTidy.model(engine: .claude, appleUnavailable: nil, hasAPIKey: true) == .haiku)
        #expect(DictationTidy.model(engine: .claude, appleUnavailable: nil, hasAPIKey: false) == nil)
        #expect(DictationTidy.unavailableReason(engine: .automatic, appleUnavailable: nil, hasAPIKey: false) == nil)
        #expect(DictationTidy.unavailableReason(engine: .automatic, appleUnavailable: off, hasAPIKey: false) != nil)
        #expect(DictationTidy.unavailableReason(engine: .apple, appleUnavailable: off, hasAPIKey: true) == off)
    }

    @Test func theWordsPageSaysWhatLeavesTheMac() {
        let harness = harness()
        let settings = harness.makeSettings()
        settings.reload()
        #expect(settings.tidyModel == .appleOnDevice)
        #expect(settings.tidyPrivacyLine.contains("Nothing leaves it"))
        harness.writing.scriptUnavailable("Turn on Apple Intelligence")
        #expect(settings.tidyModel == .haiku)
        #expect(settings.tidyPrivacyLine.contains("never the sound"))
    }

    // MARK: Tidying

    @Test func wordsAreTidiedOnApplesModelBeforeTheyGoIn() async throws {
        let harness = harness()
        let controller = dictation(harness)
        try await say("Um, so yeah, I can do Thursday. No, wait, Friday works better.", harness, controller)
        #expect(await eventually { !harness.system.insertCalls.isEmpty })

        let request = try #require(harness.writing.requests.last)
        #expect(request.task == .tidy(text: Self.heard))
        #expect(request.model == .appleOnDevice)
        #expect(request.style == nil)
        #expect(harness.writing.keys.last == "")
        #expect(harness.system.insertCalls.map(\.text) == [Self.tidied])
        #expect(harness.dictations.saved.first?.text == Self.tidied)
        #expect(harness.dictations.saved.first?.heardText == Self.heard)
        #expect(controller.lastText == Self.tidied)
        #expect(harness.actions.recorded.map(\.kind) == [.tidy])
        #expect(harness.actions.recorded.first?.applied == true)

        // A moment to take it back, then the pill goes.
        #expect(await eventually { controller.tidyLine?.text == "Tidied" })
        #expect(controller.tidyLine?.heard == Self.heard)
        #expect(harness.dictationPresenter.isShowing)
        #expect(await eventually { controller.tidyLine == nil })
        #expect(!harness.dictationPresenter.isShowing)
    }

    @Test func theTagShowsThePanelsStyleForTheApp() async throws {
        let harness = harness()
        harness.styles.seed([Self.friends])
        try harness.styles.setLastStyleChoice(.style(Self.friends.id), forApp: TemplateMemory.key(for: Harness.slack))
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(controller.tidyOffer?.choice == .style(Self.friends.id))
        #expect(controller.tidyOffer?.label == "Friends")
        #expect(controller.tidyOptions.map(\.title) == ["As said", "As written", "Friends"])
        #expect(await eventually { controller.phase == .listening })
        #expect(controller.offersTidyChoice)

        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: Self.heard)
        controller.holdReleased()
        #expect(await eventually { controller.tidyLine?.text == "Tidied in Friends" })
        #expect(harness.writing.requests.last?.style == Self.friends)
        #expect(harness.writing.requests.last?.task == .tidy(text: Self.heard))
    }

    @Test func aChoiceInThePillIsKeptForTheApp() async throws {
        let harness = harness()
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        controller.chooseTidy(.asSaid)
        #expect(controller.tidyOffer?.label == "As said")
        #expect(try harness.settings.preferences().tidyChoices[TemplateMemory.key(for: Harness.slack)] == .asSaid)

        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: Self.heard)
        controller.holdReleased()
        #expect(await eventually { controller.phase == .idle })
        #expect(harness.writing.requests.isEmpty)
        #expect(harness.system.insertCalls.map(\.text) == [Self.heard])
        #expect(harness.dictations.saved.first?.heardText == nil)
        #expect(controller.tidyLine == nil)

        // The next dictation in Slack starts on As said too.
        controller.holdPressed(into: nil)
        #expect(controller.tidyOffer?.choice == .asSaid)
        controller.cancel()
    }

    @Test func aTerminalStartsOnAsSaid() async throws {
        let harness = harness()
        harness.system.frontmostApp = Self.terminal
        let controller = dictation(harness)
        try await say("git commit with the message fix the login page", harness, controller)
        #expect(await eventually { controller.phase == .idle })
        #expect(harness.writing.requests.isEmpty)
        #expect(harness.system.insertCalls.map(\.text) == ["git commit with the message fix the login page"])
    }

    @Test func threeWordsOrFewerGoInAsSaid() async throws {
        let harness = harness()
        let controller = dictation(harness)
        try await say("See you tomorrow.", harness, controller)
        #expect(await eventually { controller.phase == .idle })
        #expect(harness.writing.requests.isEmpty)
        #expect(harness.system.insertCalls.map(\.text) == ["See you tomorrow."])
    }

    @Test func turnedOffNothingIsTidied() async throws {
        let harness = harness { $0.tidiesDictation = false }
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(controller.tidyOffer == nil)
        controller.cancel()
        try await say(Self.heard, harness, controller)
        #expect(await eventually { controller.phase == .idle })
        #expect(harness.writing.requests.isEmpty)
    }

    @Test func withNothingToTidyWithTheWordsGoInAsSaid() async throws {
        let harness = harness()
        harness.writing.scriptUnavailable("Turn on Apple Intelligence")
        try harness.keys.deleteAPIKey()
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(controller.tidyOffer == nil)
        controller.cancel()
    }

    @Test func claudeTidiesWithTheSavedKeyWhenAppleCant() async throws {
        let harness = harness()
        harness.writing.scriptUnavailable("Turn on Apple Intelligence")
        let controller = dictation(harness)
        try await say(Self.heard, harness, controller)
        #expect(await eventually { !harness.system.insertCalls.isEmpty })
        #expect(harness.writing.requests.last?.model == .haiku)
        #expect(harness.writing.keys.last == "sk-test")
        #expect(harness.system.insertCalls.map(\.text) == [Self.tidied])
    }

    @Test func panelFieldsAndTheSparkleAreNeverTidied() async throws {
        let harness = harness()
        let panel = harness.makePanel()
        let controller = harness.makeDictation(panel: panel)
        controller.toggle(into: .instruction)
        #expect(controller.tidyOffer == nil)
        controller.cancel()

        controller.longPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: Self.heard)
        controller.improveNow()
        #expect(await eventually { controller.phase == .idle })
        #expect(harness.writing.requests.isEmpty)
        #expect(harness.dictationPresenter.panelOpenings.map(\.text) == [Self.heard])
    }

    // MARK: Guards

    @Test func aTidyThatRewritesGoesInAsSaid() async throws {
        let harness = harness()
        let said = "Could you please send me the quarterly report before the meeting with the client on Friday afternoon?"
        harness.writing.script(deltas: ["Hey, quick one: what time works for lunch next week, and where would you like to go?"])
        let controller = dictation(harness)
        try await say(said, harness, controller)
        #expect(await eventually { !harness.system.insertCalls.isEmpty })
        #expect(harness.system.insertCalls.map(\.text) == [said])
        #expect(controller.tidyLine?.text == "Put in as said: the tidy changed too much")
        #expect(controller.tidyLine?.heard == nil)
        #expect(harness.dictations.saved.first?.heardText == nil)
        #expect(harness.actions.recorded.first?.applied == false)
    }

    @Test func noAnswerInTimeGoesInAsSaid() async throws {
        let harness = harness()
        harness.writing.script(deltas: ["so yeah"], staysOpen: true)
        let controller = dictation(harness)
        try await say(Self.heard, harness, controller)
        #expect(await eventually { !harness.system.insertCalls.isEmpty })
        #expect(harness.system.insertCalls.map(\.text) == [Self.heard])
        #expect(controller.tidyLine?.text == "Put in as said: no answer in 1 second")
    }

    @Test func aFailedTidyGoesInAsSaid() async throws {
        let harness = harness()
        harness.writing.script(deltas: [], error: WritingError.localModel("Unsupported language"))
        let controller = dictation(harness)
        try await say(Self.heard, harness, controller)
        #expect(await eventually { !harness.system.insertCalls.isEmpty })
        #expect(harness.system.insertCalls.map(\.text) == [Self.heard])
        #expect(controller.tidyLine?.text == "Put in as said: Apple's model couldn't tidy it")
    }

    @Test func escapeWhileTidyingPutsNothingIn() async throws {
        let harness = harness()
        harness.writing.script(deltas: [], staysOpen: true)
        let controller = dictation(harness)
        try await say(Self.heard, harness, controller)
        #expect(await eventually { controller.isTidying })
        controller.cancel()
        #expect(controller.phase == .idle)
        #expect(!controller.isTidying)
        try await Task.sleep(for: .milliseconds(100))
        #expect(harness.system.insertCalls.isEmpty)
        #expect(harness.dictations.saved.isEmpty)
        #expect(!harness.dictationPresenter.isShowing)
    }

    // MARK: As said

    @Test func asSaidPutsTheWordsAsHeardInPlaceOfTheTidy() async throws {
        let harness = harness { $0.addsSpaceAfterDictation = true }
        let controller = dictation(harness)
        controller.tidyTiming.lineShownFor = .seconds(5)
        try await say(Self.heard, harness, controller)
        #expect(await eventually { controller.tidyLine?.heard != nil })

        controller.takeBackTidy()
        #expect(await eventually { controller.tidyLine?.text == "Put in as said" })
        let call = try #require(harness.system.takeBackCalls.first)
        #expect(call.pasted == Self.tidied + " ")
        #expect(call.text == Self.heard + " ")
        #expect(call.app == Harness.slack)
        #expect(controller.lastText == Self.heard)
        #expect(harness.system.copied.isEmpty)
        #expect(await eventually { controller.tidyLine == nil })
    }

    @Test func asSaidCopiesWhenTheFieldMoved() async throws {
        let harness = harness()
        harness.system.takeBackOutcome = .selectionChanged
        let controller = dictation(harness)
        controller.tidyTiming.lineShownFor = .seconds(5)
        try await say(Self.heard, harness, controller)
        #expect(await eventually { controller.tidyLine?.heard != nil })
        controller.takeBackTidy()
        #expect(await eventually { controller.tidyLine?.text == "Copied what you said" })
        #expect(harness.system.copied == [Self.heard])
    }

    @Test func asSaidAfterReturnOnlyCopies() async throws {
        let harness = harness { $0.dictationSubmit = .returnKey }
        let controller = dictation(harness)
        controller.tidyTiming.lineShownFor = .seconds(5)
        try await say(Self.heard, harness, controller)
        #expect(await eventually { controller.tidyLine?.heard != nil })
        controller.takeBackTidy()
        #expect(await eventually { controller.tidyLine?.text == "Copied what you said" })
        #expect(harness.system.takeBackCalls.isEmpty)
        #expect(harness.system.copied == [Self.heard])
    }

    // MARK: Showing the tidy first

    @Test func theTidyCanWaitForPutIn() async throws {
        let harness = harness { $0.showsTidyBeforeInsert = true }
        let controller = dictation(harness)
        try await say(Self.heard, harness, controller)
        #expect(await eventually { controller.phase == .reviewing })
        #expect(controller.tidyReview?.tidied == Self.tidied)
        #expect(controller.tidyReview?.heard == Self.heard)
        #expect(harness.system.insertCalls.isEmpty)
        #expect(harness.dictations.saved.isEmpty)

        controller.putInReviewed(asSaid: false)
        #expect(await eventually { controller.phase == .idle })
        #expect(harness.system.insertCalls.map(\.text) == [Self.tidied])
        #expect(harness.dictations.saved.first?.heardText == Self.heard)
        #expect(controller.tidyLine == nil)
        #expect(!harness.dictationPresenter.isShowing)
    }

    @Test func asSaidWhileTheTidyWaitsPutsInTheWordsAsHeard() async throws {
        let harness = harness { $0.showsTidyBeforeInsert = true }
        let controller = dictation(harness)
        try await say(Self.heard, harness, controller)
        #expect(await eventually { controller.phase == .reviewing })
        controller.putInReviewed(asSaid: true)
        #expect(await eventually { controller.phase == .idle })
        #expect(harness.system.insertCalls.map(\.text) == [Self.heard])
        #expect(harness.dictations.saved.first?.heardText == nil)
        #expect(harness.actions.recorded.first?.applied == false)
    }

    @Test func escapeWhileTheTidyWaitsPutsNothingIn() async throws {
        let harness = harness { $0.showsTidyBeforeInsert = true }
        let controller = dictation(harness)
        try await say(Self.heard, harness, controller)
        #expect(await eventually { controller.phase == .reviewing })
        controller.cancel()
        #expect(controller.phase == .idle)
        #expect(controller.tidyReview == nil)
        #expect(harness.system.insertCalls.isEmpty)
        #expect(harness.system.temporary[.cancelDictation] == nil)
    }
}
