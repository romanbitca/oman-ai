import Foundation
import OmanCore
import Testing
@testable import OmanUI

/// Every part of the app reads and changes one copy of the settings, so that Settings no longer puts back a choice
/// made elsewhere while it is open.
@MainActor
struct SharedSettingsTests {
    private func services(_ harness: Harness, settings: PreferencesStore) -> AppServices {
        AppServices(
            writing: harness.writing,
            styles: harness.styles,
            settings: settings,
            apiKeys: harness.keys,
            system: harness.system,
            updates: harness.updates,
            usage: harness.usage,
            speech: harness.speech,
            dictations: harness.dictations,
            actions: harness.actions,
            customActions: harness.customActions
        )
    }

    /// The model chosen in the dictation pill used to go back to the old one at the next change made in Settings.
    @Test func settingsKeepsAModelChosenInThePill() throws {
        let harness = Harness()
        let store = PreferencesStore(base: harness.settings)
        let settings = SettingsViewModel(services: services(harness, settings: store))
        settings.reload()
        #expect(settings.preferences.dictationModel != .whisper)

        // As the pill's model switch saves it.
        try store.updatePreferences { $0.dictationModel = .whisper }
        #expect(settings.preferences.dictationModel == .whisper)

        settings.setProofreadQuickFix(true)
        let saved = try harness.settings.preferences()
        #expect(saved.dictationModel == .whisper)
        #expect(saved.proofreadQuickFix)
    }

    /// How many dictations are kept, chosen on the Dictations page while Settings is open.
    @Test func settingsKeepsTheHistoryChosenOnTheDictationsPage() throws {
        let harness = Harness()
        let store = PreferencesStore(base: harness.settings)
        let shared = services(harness, settings: store)
        let settings = SettingsViewModel(services: shared)
        settings.reload()
        let home = HomeViewModel(services: shared)
        home.reload()

        home.setHistory(.last10)
        #expect(settings.preferences.dictationHistory == .last10)
        settings.setShowsChangeBeforeApplying(!settings.preferences.showsChangeBeforeApplying)
        #expect(try harness.settings.preferences().dictationHistory == .last10)
    }

    /// A choice made in Settings reaches the window at once.
    @Test func theWindowFollowsAChoiceMadeInSettings() throws {
        let harness = Harness()
        let store = PreferencesStore(base: harness.settings)
        let shared = services(harness, settings: store)
        let settings = SettingsViewModel(services: shared)
        settings.reload()
        let home = HomeViewModel(services: shared)
        home.reload()

        let other = AppPreferences.homeTranscriptChoices.last ?? 50
        settings.updatePreferences { $0.homeTranscripts = other }
        #expect(home.pageSize == other)
        settings.setHomeLayout(home.layout == .sidebar ? .tabs : .sidebar)
        #expect(home.layout == (try harness.settings.preferences().homeLayout))
    }
}
