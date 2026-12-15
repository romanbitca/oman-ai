import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

@MainActor
@Suite struct ShortcutRunnerTests {
    private func runner(_ harness: Harness, dictation: DictationController? = nil) -> ShortcutRunner {
        let runner = ShortcutRunner(services: harness.services, presenter: harness.quickFixPresenter, dictation: dictation)
        runner.timing.markShownFor = .milliseconds(30)
        return runner
    }

    @Test func proofreadGivesBackTheTextAndShowsOnTheIcon() async throws {
        let harness = Harness()
        let work = WritingStyle(name: "Work", samples: [StyleSample(text: "Thanks, will do.")])
        harness.styles.seed([work])
        var preferences = try harness.settings.preferences()
        preferences.dictationWords = ["Toni"]
        try harness.settings.setPreferences(preferences)
        harness.writing.script(deltas: ["Ask Toni about ", "the venue."])
        let runner = runner(harness)

        let text = try await runner.proofread("Ask Toni abuot the venue.", styleID: work.id)
        #expect(text == "Ask Toni about the venue.")
        let request = try #require(harness.writing.requests.last)
        #expect(request.task == .proofread(text: "Ask Toni abuot the venue."))
        #expect(request.style?.id == work.id)
        #expect(request.spellings == ["Toni"])
        #expect(harness.writing.keys.last == "sk-test")
        #expect(harness.quickFixPresenter.statuses == [.working, .done])
        #expect(await eventually { harness.quickFixPresenter.statuses.last == .idle })
        // Noted for the Spending page as from Shortcuts.
        let noted = try #require(harness.actions.recorded.last)
        #expect(noted.appName == "Shortcuts")
        #expect(noted.kind == .proofread)
        #expect(noted.changes == 1)
    }

    @Test func applesModelNeedsNoKey() async throws {
        let harness = Harness(key: nil)
        harness.writing.script(deltas: ["Shorter."])
        let runner = runner(harness)
        let text = try await runner.rewrite("A much longer text.", instruction: "Shorter", model: .apple)
        #expect(text == "Shorter.")
        #expect(harness.writing.requests.last?.model == .appleOnDevice)
        #expect(harness.writing.requests.last?.task == .rewrite(text: "A much longer text.", instruction: "Shorter"))

        await #expect(throws: ShortcutError.noKey) {
            try await runner.explain("Some text.")
        }
    }

    @Test func runsThePersonsActionAndExplains() async throws {
        let harness = Harness()
        let summary = CustomAction(name: "Summary", instruction: "Summarise in one line.", output: .read)
        harness.customActions.seed([summary])
        harness.writing.script(deltas: ["One line."])
        let runner = runner(harness)
        #expect(try await runner.run(actionID: summary.id, on: "A long report.") == "One line.")
        #expect(harness.writing.requests.last?.task == .custom(text: "A long report.", instruction: "Summarise in one line.", output: .read))
        #expect(runner.actions().map(\.name) == ["Summary"])

        await #expect(throws: ShortcutError.unknownAction) {
            try await runner.run(actionID: UUID(), on: "Text")
        }
        await #expect(throws: ShortcutError.unknownStyle) {
            try await runner.proofread("Text", styleID: UUID())
        }
        await #expect(throws: ShortcutError.noText) {
            try await runner.proofread("  ")
        }
    }

    @Test func aFailureGoesBackToTheShortcutAndTheIconSaysSo() async throws {
        let harness = Harness()
        harness.writing.script(deltas: [], error: WritingError.noOutput)
        let runner = runner(harness)
        await #expect(throws: WritingError.noOutput) {
            try await runner.proofread("Text")
        }
        #expect(harness.quickFixPresenter.statuses == [.working, .failed])
        #expect(await eventually { harness.quickFixPresenter.statuses.last == .idle })
        #expect(harness.actions.recorded.isEmpty)
    }

    @Test func dictateHandsTheWordsBackInsteadOfPuttingThemIn() async throws {
        let harness = Harness()
        let dictation = harness.makeDictation()
        let runner = runner(harness, dictation: dictation)
        let words = Task { try await runner.dictate(model: .nemotron, language: DictationLanguage(id: "ro")) }
        #expect(await eventually { dictation.phase == .listening })
        #expect(dictation.mode == .long)
        #expect(!dictation.offersImprove)
        #expect(harness.speech.starts.last?.model == .nemotron)
        #expect(harness.speech.starts.last?.language == DictationLanguage(id: "ro"))
        try #require(harness.speech.sessions.last).willFinish(with: "Bună ziua")
        dictation.finishNow()
        #expect(try await words.value == "Bună ziua")
        #expect(harness.system.insertCalls.isEmpty)
        #expect(harness.dictations.saved.last?.appName == "Shortcuts")
        #expect(try runner.lastTranscript() == "Bună ziua")
        // The model chosen for Hold to dictate stays as it was.
        #expect(try harness.settings.preferences().dictationModel == AppPreferences().dictationModel)
    }

    @Test func cancellingTheDictationStopsTheShortcut() async throws {
        let harness = Harness()
        let dictation = harness.makeDictation()
        let runner = runner(harness, dictation: dictation)
        let words = Task { try await runner.dictate() }
        #expect(await eventually { dictation.phase == .listening })
        dictation.cancel()
        await #expect(throws: DictationError.self) {
            try await words.value
        }
        #expect(harness.system.insertCalls.isEmpty)

        // Only one at a time.
        dictation.holdPressed(into: nil)
        #expect(await eventually { dictation.phase == .listening })
        await #expect(throws: DictationError.self) {
            try await runner.dictate()
        }
        dictation.cancel()
    }

    @Test func theLastTranscriptComesFromTheStoreAfterARestart() throws {
        let harness = Harness()
        let runner = runner(harness, dictation: harness.makeDictation())
        #expect(throws: ShortcutError.noTranscript) { try runner.lastTranscript() }
        harness.dictations.seed([SavedDictation(date: Date(), text: "Kept from before", duration: 2, model: "apple", language: "en", appName: "Notes")])
        #expect(try runner.lastTranscript() == "Kept from before")
    }
}
