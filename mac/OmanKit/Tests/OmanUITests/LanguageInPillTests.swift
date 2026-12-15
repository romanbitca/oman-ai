import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

@MainActor
@Suite struct LanguageInPillTests {
    private static let sound = SpokenTake(samples: Array(repeating: 0.1, count: 16_000))
    private static let romanian = DictationLanguage(id: "ro")
    private static let english = DictationLanguage(id: "en")

    /// Whisper listens, Automatic first; the person's languages are English and Romanian.
    private func harness(_ change: (inout AppPreferences) -> Void = { _ in }) -> Harness {
        let harness = Harness()
        var preferences = AppPreferences()
        preferences.tidiesDictation = false
        preferences.dictationModel = .whisper
        change(&preferences)
        try? harness.settings.setPreferences(preferences)
        return harness
    }

    private func dictation(_ harness: Harness, languages: [String] = ["en", "ro"]) -> DictationController {
        let controller = harness.makeDictation()
        controller.personLanguages = languages
        controller.tidyTiming = .init(limit: .seconds(1), lineShownFor: .milliseconds(150), afterTakeBack: .milliseconds(50))
        return controller
    }

    private func onlyWhisperReady(_ harness: Harness) {
        for model in DictationModel.allCases where model != .whisper {
            harness.speech.setStatus(.needsDownload(bytes: 1), for: model)
        }
    }

    /// Holds the key, says `words`, with the sound the session heard, and lets go.
    private func say(
        _ words: String, _ harness: Harness, _ controller: DictationController, sound: SpokenTake? = sound
    ) async throws {
        controller.holdPressed(into: nil)
        // The ready models are asked while the take starts; a take over sooner keeps no sound.
        #expect(await eventually { controller.phase == .listening && !controller.readyModels.isEmpty })
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: words)
        session.hears(sound)
        controller.holdReleased()
    }

    // MARK: Languages

    @Test func languagesHaveShortNamesAndTheirOwnNames() {
        #expect(DictationLanguage.automatic.shortName == "Auto")
        #expect(DictationLanguage(id: "ro-RO").shortName == "RO")
        #expect(DictationLanguage(id: "ro").nativeName == "Română")
        #expect(DictationLanguage(id: "en-US").code == "en")
        #expect(DictationLanguage.personCodes(from: ["en-GB", "en-US", "ro-RO", "ru", "de", "fr"]) == ["en", "ro", "ru", "de"])
    }

    @Test func theChipNamesTheModelAndTheLanguage() async throws {
        let harness = harness { $0.setDictationLanguage(Self.romanian, for: .whisper) }
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        #expect(controller.chipText == "Whisper Turbo · RO")
        controller.cancel()
    }

    @Test func automaticShowsTheLanguageOnceItIsHeard() async throws {
        let harness = harness()
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        #expect(controller.chipText == "Whisper Turbo · Auto")
        let session = try #require(harness.speech.sessions.last)
        session.send(.heardLanguage(Self.romanian))
        #expect(await eventually { controller.chipText == "Whisper Turbo · RO" })
        // Automatic stays the choice, lit in the list.
        #expect(controller.chosenLanguage == .automatic)
        session.willFinish(with: "Bună ziua")
        controller.holdReleased()
        #expect(await eventually { !harness.dictations.saved.isEmpty })
        #expect(harness.dictations.saved.last?.language == "ro")
    }

    @Test func theListOffersAutomaticAndThePersonsLanguagesFirst() async throws {
        let harness = harness()
        onlyWhisperReady(harness)
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.languageChoices.count == 3 })
        #expect(controller.languageChoices.map(\.name) == ["Automatic", "English", "Română"])
        #expect(controller.otherLanguages.map(\.language.id) == ["ja"])
        // One model ready, but a choice of languages: the chip shows.
        #expect(await eventually { controller.offersModelSwitch })
        controller.cancel()
    }

    @Test func oneLanguageAndOneModelShowNoChip() async throws {
        let harness = harness { $0.dictationModel = .parakeetEnglish }
        for model in DictationModel.allCases where model != .parakeetEnglish {
            harness.speech.setStatus(.needsDownload(bytes: 1), for: model)
        }
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening && controller.languageChoices.count == 1 })
        #expect(!controller.offersModelSwitch)
        controller.cancel()
    }

    @Test func switchingTheLanguageKeepsTheWordsAndIsRemembered() async throws {
        let harness = harness()
        let controller = dictation(harness)
        controller.longPressed(into: nil)
        #expect(await eventually { controller.phase == .listening && controller.languageChoices.count == 3 })
        let first = try #require(harness.speech.sessions.last)
        first.willFinish(with: "Hello there.")
        first.hears(Self.sound)
        controller.switchLanguage(to: Self.romanian)
        #expect(controller.chipText == "Whisper Turbo · RO")
        #expect(await eventually { harness.speech.sessions.count == 2 && !controller.isLoadingModel })
        #expect(harness.speech.starts.last?.language == Self.romanian)
        #expect(harness.speech.starts.last?.model == .whisper)
        #expect(try harness.settings.preferences().dictationLanguage(for: .whisper) == Self.romanian)
        let second = try #require(harness.speech.sessions.last)
        second.willFinish(with: "Bună ziua.")
        second.hears(Self.sound)
        controller.finishNow()
        #expect(await eventually { !harness.system.insertCalls.isEmpty })
        #expect(harness.system.insertCalls.map(\.text) == ["Hello there. Bună ziua."])
    }

    @Test func applesLanguageNotYetDownloadedIsGreyedAndRefused() async throws {
        let harness = harness { $0.dictationModel = .apple }
        harness.speech.missingLanguages = ["ro-RO"]
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening && controller.languageChoices.count == 2 })
        let romanian = try #require(controller.languageChoices.last)
        #expect(romanian.name == "Română")
        #expect(romanian.needsDownload)
        #expect(controller.languageChoices.first?.needsDownload == false)
        controller.switchLanguage(to: romanian.language)
        #expect(harness.speech.sessions.count == 1)
        #expect(controller.chipText == "Apple · EN")
        controller.cancel()
    }

    @Test func automaticIsLimitedToThePersonsLanguagesUnlessSettingsSaysEvery() async throws {
        let harness = harness()
        let controller = dictation(harness)
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        controller.cancel()
        #expect(harness.speech.automaticLimits.last == ["en", "ro"])

        var preferences = try harness.settings.preferences()
        preferences.automaticListensForYourLanguages = false
        try harness.settings.setPreferences(preferences)
        controller.holdPressed(into: nil)
        #expect(await eventually { controller.phase == .listening })
        controller.cancel()
        #expect(harness.speech.automaticLimits.last == [])
        #expect(AppPreferences().automaticListensForYourLanguages)
        #expect(DictationModel.whisper.canLimitAutomatic)
        #expect(!DictationModel.parakeet.canLimitAutomatic)
        #expect(!DictationModel.apple.canLimitAutomatic)
    }

    // MARK: More dictation keys

    @Test func aKeyDictatesWithItsOwnModelAndLanguage() async throws {
        let key = DictationKey(model: .nemotron, language: Self.romanian)
        let harness = harness { $0.dictationKeys = [key] }
        let controller = dictation(harness)
        controller.keyPressed(key, into: nil)
        #expect(await eventually { controller.phase == .listening })
        #expect(harness.speech.starts.last?.model == .nemotron)
        #expect(harness.speech.starts.last?.language == Self.romanian)
        #expect(controller.chipText == "Nemotron · RO")
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: "Bună ziua")
        controller.keyReleased(key, wasTap: false)
        #expect(await eventually { !harness.system.insertCalls.isEmpty })
        // Hold to dictate still uses its own model.
        #expect(try harness.settings.preferences().dictationModel == .whisper)
    }

    @Test func aTapOnAKeyStartsALongTakeAndAnotherFinishesIt() async throws {
        let key = DictationKey(model: .whisper, language: Self.english)
        let harness = harness { $0.dictationKeys = [key] }
        let controller = dictation(harness)
        controller.keyPressed(key, into: nil)
        controller.keyReleased(key, wasTap: true)
        #expect(await eventually { controller.phase == .listening })
        #expect(controller.mode == .long)
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: "A longer take")
        controller.keyPressed(key, into: nil)
        #expect(await eventually { !harness.system.insertCalls.isEmpty })
    }

    @Test func aSwitchDuringAKeysTakeLastsForThatTakeOnly() async throws {
        let key = DictationKey(model: .whisper, language: Self.romanian)
        let harness = harness { $0.dictationKeys = [key] }
        let controller = dictation(harness)
        controller.keyPressed(key, into: nil)
        controller.keyReleased(key, wasTap: true)
        #expect(await eventually {
            controller.phase == .listening && controller.languageChoices.count == 3 && controller.readyModels.count > 1
        })
        controller.switchModel(to: .nemotron)
        #expect(await eventually { harness.speech.sessions.count == 2 && !controller.isLoadingModel })
        // Nemotron knows Romanian, so the key's language stays.
        #expect(harness.speech.starts.last?.language == Self.romanian)
        controller.switchLanguage(to: Self.english)
        #expect(await eventually { harness.speech.sessions.count == 3 && !controller.isLoadingModel })
        let preferences = try harness.settings.preferences()
        #expect(preferences.dictationModel == .whisper)
        #expect(preferences.dictationLanguage(for: .nemotron) == nil)
        controller.cancel()
    }

    @Test func keysHeldOnTheirOwnDictateWithTheKeysLanguage() async throws {
        let key = DictationKey(model: .whisper, language: Self.romanian, chord: .rightOption)
        let harness = harness { $0.dictationKeys = [key] }
        let preferences = try harness.settings.preferences()
        #expect(preferences.dictationChords.contains(.rightOption))
        let controller = dictation(harness)
        let clock = ModifierKeyDictationTests.Clock()
        let keys = ModifierKeyDictation(
            controller: controller, preferences: { preferences }, holdDelay: .milliseconds(20), now: { clock.now }
        )
        keys.handle(.down(.rightOption)) { nil }
        #expect(await eventually { controller.phase == .listening })
        #expect(harness.speech.starts.last?.language == Self.romanian)
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: "Bună")
        clock.now += 2
        keys.handle(.up(.rightOption)) { nil }
        #expect(await eventually { !harness.system.insertCalls.isEmpty })

        // A tap starts a long take, and another tap finishes it.
        keys.handle(.down(.rightOption)) { nil }
        clock.now += 0.1
        keys.handle(.up(.rightOption)) { nil }
        #expect(await eventually { controller.phase == .listening })
        #expect(controller.mode == .long)
        let long = try #require(harness.speech.sessions.last)
        long.willFinish(with: "Mai mult")
        keys.handle(.down(.rightOption)) { nil }
        clock.now += 0.1
        keys.handle(.up(.rightOption)) { nil }
        #expect(await eventually { harness.system.insertCalls.count == 2 })
    }

    @Test func settingsAddsUpToFourKeysAndKeysBelongToOneRow() throws {
        let harness = harness()
        let settings = harness.makeSettings()
        settings.reload()
        for _ in 0..<5 { settings.addDictationKey() }
        #expect(settings.preferences.dictationKeys.count == DictationKey.most)
        #expect(!settings.canAddDictationKey)
        let first = try #require(settings.preferences.dictationKeys.first)
        #expect(first.model == .whisper)

        settings.setDictationKeys(.rightOption, for: .dictateHold)
        settings.setDictationKeys(.rightOption, for: .dictateWith(first.id))
        #expect(settings.preferences.dictationHoldKey == nil)
        #expect(settings.dictationKeys(for: .dictateWith(first.id)) == .rightOption)
        #expect(harness.system.watchedKeys.contains(.rightOption))

        settings.setDictationKeys(.rightOption, for: .dictateHold)
        #expect(settings.dictationKeys(for: .dictateWith(first.id)) == nil)

        settings.removeDictationKey(first.id)
        #expect(settings.preferences.dictationKeys.count == DictationKey.most - 1)
        #expect(settings.title(for: .dictateWith(settings.preferences.dictationKeys[0].id)).hasPrefix("Dictate in"))
    }

    @Test func keysSurviveSavingAndOlderSettingsHaveNone() throws {
        var preferences = AppPreferences()
        let key = DictationKey(model: .whisper, language: Self.romanian, chord: .rightOption, writesIn: "en")
        preferences.dictationKeys = [key]
        preferences.automaticListensForYourLanguages = false
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(preferences))
        #expect(decoded.dictationKeys == [key])
        #expect(!decoded.automaticListensForYourLanguages)
        let older = try JSONDecoder().decode(AppPreferences.self, from: Data(#"{"removesFillerWords": false}"#.utf8))
        #expect(older.dictationKeys.isEmpty)
        #expect(older.automaticListensForYourLanguages)
        let action = ShortcutAction.dictateWith(key.id)
        #expect(ShortcutAction(storageKey: action.storageKey) == action)
        #expect(action.isGlobal && action.isDictation)
    }

    // MARK: Write it in

    @Test func aKeyThatWritesInEnglishHasTheTidyWriteInIt() async throws {
        let key = DictationKey(model: .whisper, language: Self.romanian, writesIn: "en")
        let harness = harness {
            $0.dictationKeys = [key]
            $0.tidyChoices = [TemplateMemory.key(for: Harness.slack): .asSaid]
        }
        harness.writing.script(deltas: ["Good morning"])
        let controller = dictation(harness)
        controller.keyPressed(key, into: nil)
        #expect(await eventually { controller.phase == .listening })
        // As said can't write in another language: As written, in English.
        #expect(controller.tidyOffer?.label == "As written, in English")
        #expect(!controller.tidyOptions.contains { $0.choice == .asSaid })
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: "Bună dimineața")
        controller.keyReleased(key, wasTap: false)
        #expect(await eventually { !harness.system.insertCalls.isEmpty })
        // Two words, every one changed: written in English all the same.
        #expect(harness.writing.requests.last?.task == .tidy(text: "Bună dimineața", writingIn: "English"))
        #expect(harness.system.insertCalls.map(\.text) == ["Good morning"])
        #expect(controller.tidyLine?.text == "Written in English")
    }

    @Test func withNoModelToWriteWithTheWordsGoInAsSaid() async throws {
        let key = DictationKey(model: .whisper, language: Self.romanian, writesIn: "en")
        let harness = Harness(key: nil)
        var preferences = AppPreferences()
        preferences.dictationKeys = [key]
        try harness.settings.setPreferences(preferences)
        harness.writing.scriptUnavailable("Turn on Apple Intelligence")
        let controller = dictation(harness)
        controller.keyPressed(key, into: nil)
        #expect(await eventually { controller.phase == .listening })
        let session = try #require(harness.speech.sessions.last)
        session.willFinish(with: "Bună dimineața")
        controller.keyReleased(key, wasTap: false)
        #expect(await eventually { !harness.system.insertCalls.isEmpty })
        #expect(harness.writing.requests.isEmpty)
        #expect(harness.system.insertCalls.map(\.text) == ["Bună dimineața"])
        #expect(controller.tidyLine?.text == "Put in as said: no model can write it in English")
    }

    // MARK: Hearing the last take again

    @Test func anotherModelHearsTheLastTakeAgainInPlaceOfTheWords() async throws {
        let harness = harness()
        let controller = dictation(harness)
        harness.speech.willHearAgain("Bună ziua, Ion.")
        try await say("Buna ziua ion", harness, controller)
        #expect(await eventually { controller.offersHearAgain })
        #expect(controller.tidyLine?.text == "Put in")
        #expect(!controller.hearAgainModels.contains(.whisper))
        #expect(controller.hearAgainChoices == controller.hearAgainModels)

        controller.keepLineOpen(true)
        controller.hearAgain(with: .nemotron)
        #expect(await eventually { controller.tidyLine?.text == "Heard again by Nemotron" })
        #expect(harness.speech.heardAgain.first?.take == Self.sound)
        #expect(harness.speech.heardAgain.first?.model == .nemotron)
        let takeBack = try #require(harness.system.takeBackCalls.last)
        #expect(takeBack.pasted == "Buna ziua ion")
        #expect(takeBack.text == "Bună ziua, Ion.")
        #expect(controller.lastTranscript() == "Bună ziua, Ion.")
        // The transcript kept holds what Nemotron heard.
        #expect(harness.dictations.saved.map(\.text) == ["Bună ziua, Ion."])
        #expect(harness.dictations.saved.first?.model == DictationModel.nemotron.rawValue)
        // Whisper can now hear it again instead.
        #expect(controller.hearAgainModels.contains(.whisper))
        #expect(!controller.hearAgainModels.contains(.nemotron))
    }

    @Test func afterReturnWhatTheOtherModelHeardIsCopied() async throws {
        let harness = harness { $0.dictationSubmit = .returnKey }
        let controller = dictation(harness)
        try await say("Buna ziua ion", harness, controller)
        #expect(await eventually { controller.offersHearAgain })
        controller.hearAgain(with: .nemotron)
        #expect(await eventually { controller.tidyLine?.text == "Copied what Nemotron heard" })
        #expect(harness.system.takeBackCalls.isEmpty)
        #expect(harness.system.copied.last == "heard again")
    }

    @Test func theTakeIsLetGoAfterTheMinuteAndAtTheNextTake() async throws {
        let harness = harness()
        let controller = dictation(harness)
        controller.lastTakeKeptFor = .milliseconds(100)
        try await say("First take", harness, controller)
        #expect(await eventually { !controller.hearAgainModels.isEmpty })
        #expect(await eventually { controller.hearAgainModels.isEmpty })
        #expect(controller.hearAgainChoices.isEmpty)

        controller.lastTakeKeptFor = .seconds(60)
        try await say("Second take", harness, controller)
        #expect(await eventually { !controller.hearAgainModels.isEmpty })
        controller.holdPressed(into: nil)
        #expect(controller.hearAgainModels.isEmpty)
        controller.cancel()
    }

    @Test func withNoOtherModelOrNoSoundNothingIsKept() async throws {
        let harness = harness()
        onlyWhisperReady(harness)
        let controller = dictation(harness)
        try await say("Only one model", harness, controller)
        #expect(await eventually { controller.phase == .idle && !harness.system.insertCalls.isEmpty })
        #expect(controller.hearAgainModels.isEmpty)
        #expect(controller.tidyLine == nil)

        let other = self.harness()
        let second = dictation(other)
        try await say("No sound kept", other, second, sound: nil)
        #expect(await eventually { second.phase == .idle && !other.system.insertCalls.isEmpty })
        #expect(second.hearAgainModels.isEmpty)
    }

    @Test func aModelThatCantHearItSaysWhy() async throws {
        let harness = harness()
        let controller = dictation(harness)
        harness.speech.willHearAgain("", error: DictationError.failed("It stopped."))
        try await say("Buna ziua", harness, controller)
        #expect(await eventually { controller.offersHearAgain })
        controller.hearAgain(with: .nemotron)
        #expect(await eventually { controller.tidyLine?.text == "Nemotron couldn't hear it: It stopped." })
        #expect(harness.system.takeBackCalls.isEmpty)
        #expect(harness.dictations.saved.map(\.text) == ["Buna ziua"])
    }
}
