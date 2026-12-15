import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

@MainActor
@Suite struct WordsThatLearnTests {
    private func isCommon(_ word: String) -> Bool { Harness.commonWords.contains(word.lowercased()) }

    // MARK: What counts as a fix

    @Test func aCloseSpellingIsAFix() {
        let fixes = WordFixes.fixes(pasted: "Ask Tony about the venue", edited: "Ask Toni about the venue", isCommonWord: isCommon)
        #expect(fixes == [WordFix(written: "Toni", heard: "Tony")])
    }

    @Test func severalWordsCanBecomeOne() {
        #expect(WordFixes.fixes(pasted: "Run cube control now.", edited: "Run kubectl now.", isCommonWord: isCommon)
            == [WordFix(written: "kubectl", heard: "cube control")])
        #expect(WordFixes.fixes(pasted: "I like Oman AI a lot", edited: "I like OmanAI a lot", isCommonWord: isCommon)
            == [WordFix(written: "OmanAI", heard: "Oman AI")])
    }

    @Test func aRewordingIsNotAFix() {
        #expect(WordFixes.fixes(pasted: "the meeting went fine", edited: "the review went well", isCommonWord: isCommon).isEmpty)
        // Ordinary words in lower case, a capital at the start of a sentence and numbers teach nothing.
        #expect(WordFixes.fixes(pasted: "send it their", edited: "send it there", isCommonWord: isCommon).isEmpty)
        #expect(WordFixes.fixes(pasted: "the venue", edited: "The venue", isCommonWord: isCommon).isEmpty)
        #expect(WordFixes.fixes(pasted: "at 5 today", edited: "at 6 today", isCommonWord: isCommon).isEmpty)
        #expect(WordFixes.fixes(pasted: "Ask Tony", edited: "Ask Tony and Bob", isCommonWord: isCommon).isEmpty)
    }

    @Test func punctuationAroundTheWordIsLeftOut() {
        #expect(WordFixes.fixes(pasted: "Thanks, Tony.", edited: "Thanks, Toni.", isCommonWord: isCommon)
            == [WordFix(written: "Toni", heard: "Tony")])
    }

    @Test func theEditedWordsAreFoundInTheField() {
        let before = "Notes\nAsk Tony about the venue "
        #expect(WordFixes.edited(pasted: "Ask Tony about the venue ", before: before, after: "Notes\nAsk Toni about the venue tomorrow")
            == "Ask Toni about the venue tomorrow")
        // Text before the words changed: nothing is compared.
        #expect(WordFixes.edited(pasted: "Ask Tony", before: "Notes\nAsk Tony", after: "Note\nAsk Toni") == nil)
        #expect(WordFixes.edited(pasted: "Ask Tony", before: "Ask Tony", after: "") == nil)
    }

    // MARK: Writing learned words

    @Test func aLearnedHearingIsAlwaysWrittenThePersonsWay() {
        #expect(DictationText.applying(["Toni"], heard: ["Toni": ["Tony"]], to: "Ask Tony now") == "Ask Toni now")
        #expect(DictationText.applying(["kubectl"], heard: ["kubectl": ["cube control"]], to: "Run cube control.") == "Run kubectl.")
        // Without the hearing, a four-letter name is too short to match a different spelling.
        #expect(DictationText.applying(["Toni"], to: "Ask Tony now") == "Ask Tony now")
    }

    @Test func learningAddsTheWordAndUndoTakesItBack() {
        var preferences = AppPreferences()
        let fix = WordFix(written: "Toni", heard: "Tony")
        preferences.learn(fix)
        #expect(preferences.dictationWords == ["Toni"])
        #expect(preferences.dictationWordNotes["Toni"] == DictationWordNote(heardAs: ["Tony"], learned: true))
        #expect(preferences.dictationHeardAs == ["Toni": ["Tony"]])
        preferences.unlearn(fix)
        #expect(preferences.dictationWords.isEmpty)

        // A word typed in Settings keeps its place; Undo only forgets the hearing.
        preferences.dictationWords = ["kubectl"]
        let kube = WordFix(written: "kubectl", heard: "cube control")
        preferences.learn(kube)
        #expect(preferences.dictationWords == ["kubectl"])
        preferences.unlearn(kube)
        #expect(preferences.dictationWords == ["kubectl"])
        #expect(preferences.dictationWordNotes["kubectl"]?.heardAs == [])

        // Another spelling of a word gives way.
        preferences.dictationWords = ["toni"]
        preferences.learn(fix)
        #expect(preferences.dictationWords == ["Toni"])
    }

    @Test func aPastedListAddsWordsAndHearings() {
        let fixes = WordListImport.parse("Kubernetes, Priya\ncube control → kubectl\nOman AI -> OmanAI\n\n")
        #expect(fixes.map(\.written) == ["Kubernetes", "Priya", "kubectl", "OmanAI"])
        let harness = Harness()
        let settings = harness.makeSettings()
        settings.reload()
        settings.addWordList("Kubernetes, Priya\ncube control → kubectl")
        #expect(settings.preferences.dictationWords == ["Kubernetes", "Priya", "kubectl"])
        #expect(settings.preferences.dictationWordNotes["kubectl"] == DictationWordNote(heardAs: ["cube control"], learned: false))
        settings.removeDictationWord("kubectl")
        #expect(settings.preferences.dictationWordNotes["kubectl"] == nil)
    }

    @Test func olderSettingsLearnByAskingAndKeepSpellings() throws {
        let older = try JSONDecoder().decode(AppPreferences.self, from: Data(#"{"dictationWords": ["Toni"]}"#.utf8))
        #expect(older.learnsFromFixes == .askFirst)
        #expect(older.writingKeepsYourWords)
        #expect(older.dictationWordNotes.isEmpty)
        var preferences = AppPreferences()
        preferences.learn(WordFix(written: "Toni", heard: "Tony"))
        preferences.learnsFromFixes = .withoutAsking
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(preferences))
        #expect(decoded.dictationWordNotes == preferences.dictationWordNotes)
        #expect(decoded.learnsFromFixes == .withoutAsking)
    }

    // MARK: Watching after a dictation

    private func harness(_ change: (inout AppPreferences) -> Void = { _ in }) -> Harness {
        let harness = Harness()
        var preferences = AppPreferences()
        preferences.tidiesDictation = false
        change(&preferences)
        try? harness.settings.setPreferences(preferences)
        harness.system.fieldText = "Notes\n"
        return harness
    }

    private func dictation(_ harness: Harness) -> DictationController {
        let controller = harness.makeDictation()
        var timing = LearnTiming()
        timing.checkEvery = .milliseconds(10)
        timing.watchFor = .seconds(5)
        timing.offerShownFor = .milliseconds(300)
        timing.learnedShownFor = .milliseconds(50)
        timing.undoShownFor = .milliseconds(300)
        controller.learnTiming = timing
        return controller
    }

    private func say(_ words: String, _ harness: Harness, _ controller: DictationController) async throws {
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: words)
        controller.holdReleased()
        #expect(await eventually { controller.phase == .idle && harness.system.fieldWatches > 0 })
    }

    @Test func aFixIsOfferedWhenThePersonLeavesTheField() async throws {
        let harness = harness()
        let controller = dictation(harness)
        try await say("Ask Tony about the venue", harness, controller)
        harness.system.fieldText = "Notes\nAsk Toni about the venue"
        try await Task.sleep(for: .milliseconds(50))
        #expect(controller.learnOffer == nil)
        harness.system.fieldHasFocus = false
        #expect(await eventually { controller.learnOffer != nil })
        #expect(controller.learnOffer?.text == "Learn \u{201C}Toni\u{201D}? Heard as \u{201C}Tony\u{201D}")
        #expect(!harness.system.isWatchingField)
        controller.learnOfferedWords()
        #expect(controller.learnOffer?.text == "Learned Toni")
        #expect(try harness.settings.preferences().dictationHeardAs == ["Toni": ["Tony"]])
        #expect(await eventually { controller.learnOffer == nil })

        // From now on, "Tony" is written "Toni".
        harness.system.fieldHasFocus = true
        try await say("Tony said yes", harness, controller)
        #expect(harness.system.insertCalls.last?.text == "Toni said yes")
    }

    @Test func cancelLearnsNothingAndTheOfferFades() async throws {
        let harness = harness()
        let controller = dictation(harness)
        try await say("Ask Tony about the venue", harness, controller)
        harness.system.fieldText = "Notes\nAsk Toni about the venue"
        harness.system.fieldHasFocus = false
        #expect(await eventually { controller.learnOffer != nil })
        controller.dismissLearnOffer()
        #expect(controller.learnOffer == nil)
        #expect(try harness.settings.preferences().dictationWords.isEmpty)

        harness.system.fieldHasFocus = true
        try await say("Ask Tony again", harness, controller)
        harness.system.fieldText = (harness.system.fieldText ?? "").replacingOccurrences(of: "Tony again", with: "Toni again")
        harness.system.fieldHasFocus = false
        #expect(await eventually { controller.learnOffer != nil })
        #expect(await eventually { controller.learnOffer == nil })
        #expect(try harness.settings.preferences().dictationWords.isEmpty)
    }

    @Test func withoutAskingTheWordIsLearnedWithUndo() async throws {
        let harness = harness { $0.learnsFromFixes = .withoutAsking }
        let controller = dictation(harness)
        try await say("Run cube control now", harness, controller)
        harness.system.fieldText = "Notes\nRun kubectl now"
        harness.system.fieldHasFocus = false
        #expect(await eventually { controller.learnOffer?.state == .learnedUndoable })
        #expect(controller.learnOffer?.text == "Learned \u{201C}kubectl\u{201D}")
        #expect(try harness.settings.preferences().dictationWords == ["kubectl"])
        controller.dismissLearnOffer()
        #expect(try harness.settings.preferences().dictationWords.isEmpty)
    }

    @Test func twoFixesMakeOneOfferAndTheWatchEndsWithTheMinute() async throws {
        let harness = harness()
        let controller = dictation(harness)
        controller.learnTiming.watchFor = .milliseconds(100)
        try await say("Ask Tony to run cube control", harness, controller)
        harness.system.fieldText = "Notes\nAsk Toni to run kubectl"
        // The field keeps the cursor; the minute ends the watch.
        #expect(await eventually { controller.learnOffer != nil })
        #expect(controller.learnOffer?.text == "Learn 2 words? Toni, kubectl")
    }

    @Test func aNewTakeEndsTheWatchAndOffersAfterIt() async throws {
        let harness = harness()
        let controller = dictation(harness)
        try await say("Ask Tony about the venue", harness, controller)
        harness.system.fieldText = "Notes\nAsk Toni about the venue"
        try await Task.sleep(for: .milliseconds(30))
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        // Nothing is offered while a dictation runs.
        #expect(controller.learnOffer == nil)
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: "More words")
        controller.holdReleased()
        #expect(await eventually { controller.learnOffer != nil })
        #expect(controller.learnOffer?.fixes == [WordFix(written: "Toni", heard: "Tony")])
    }

    @Test func nothingIsWatchedWhenOffOrUnreadable() async throws {
        let off = harness { $0.learnsFromFixes = .off }
        let controller = dictation(off)
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        try #require(off.speech.sessions.last).willFinish(with: "Ask Tony")
        controller.holdReleased()
        #expect(await eventually { controller.phase == .idle && !off.system.insertCalls.isEmpty })
        #expect(off.system.fieldWatches == 0)

        // A field that can't be read, such as a password field, is never watched.
        let unreadable = harness()
        unreadable.system.fieldText = nil
        let second = dictation(unreadable)
        second.holdPressed(into: nil)
        #expect(await eventually { second.phase == .listening })
        try #require(unreadable.speech.sessions.last).willFinish(with: "Ask Tony")
        second.holdReleased()
        #expect(await eventually { second.phase == .idle && !unreadable.system.insertCalls.isEmpty })
        #expect(unreadable.system.fieldWatches == 0)
        #expect(second.learnOffer == nil)
    }

    @Test func aWordAlreadyKnownIsNotOfferedAgain() async throws {
        let harness = harness { $0.learn(WordFix(written: "Toni", heard: "Tonny")) }
        let controller = dictation(harness)
        try await say("Ask Tony about the venue", harness, controller)
        harness.system.fieldText = "Notes\nAsk Toni about the venue"
        harness.system.fieldHasFocus = false
        // A new hearing of a known word is still worth offering.
        #expect(await eventually { controller.learnOffer != nil })
        controller.learnOfferedWords()
        #expect(try harness.settings.preferences().dictationWordNotes["Toni"]?.heardAs == ["Tonny", "Tony"])
        #expect(DictationController.alreadyKnows(WordFix(written: "Toni", heard: "Tony"), try harness.settings.preferences()))
    }

    // MARK: The writing tools keep the spellings

    @Test func aTidySendsThePersonsSpellings() async throws {
        let harness = harness {
            $0.tidiesDictation = true
            $0.dictationWords = ["Toni"]
        }
        harness.writing.script(deltas: ["Ask Toni about the venue, please."])
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        try #require(harness.speech.sessions.last).willFinish(with: "Ask Toni about the venue please")
        controller.holdReleased()
        #expect(await eventually { !harness.writing.requests.isEmpty })
        #expect(harness.writing.requests.last?.spellings == ["Toni"])
    }
}
