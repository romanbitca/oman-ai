import Foundation
import Observation
import OmanCore

/// Settings' model. What belongs to one page is in a file of its own: SettingsViewModel+Dictation, +Shortcuts, +Styles
/// and +Meetings. Swift's `private(set)` reaches one file only, so what those files change has an internal setter;
/// nothing but this model sets it.
@MainActor
@Observable
public final class SettingsViewModel {
    @ObservationIgnored let services: AppServices
    @ObservationIgnored private var preferencesObserver: (any NSObjectProtocol)?
    @ObservationIgnored var tryTask: Task<Void, Never>?
    /// Google Calendar for meetings, in Settings › Meetings › Calendar & Names, in builds that record meetings.
    @ObservationIgnored public weak var meetingCalendar: MeetingCalendarController?

    private(set) var hasAPIKey = false
    private(set) var isValidatingKey = false
    private(set) var apiKeyError: String?
    var apiKeyDraft = ""

    private(set) var selectedModel: WritingModel = .default
    private(set) var modelError: String?

    private(set) var isAccessibilityGranted = false
    private(set) var isScreenCaptureGranted = false
    private(set) var isLaunchAtLogin = false
    private(set) var launchAtLoginError: String?

    var styles: [WritingStyle] = []
    var selectedStyleID: UUID?
    var styleError: String?
    var newSampleText = ""

    /// The person's own actions, in the order they were made.
    var customActions: [CustomAction] = []
    var customActionError: String?

    var tryItText = ""
    var tryItResult = ""
    var tryItError: String?
    var isTrying = false

    private(set) var preferences = AppPreferences()
    private(set) var preferencesError: String?
    var recordingAction: ShortcutAction?
    /// The dictation action whose keys held on their own are being recorded, and the most held at once so far.
    var recordingKeysFor: ShortcutAction?
    var keysHeld: Set<ModifierKey> = []
    var failedShortcuts: Set<ShortcutAction> = []
    var shortcutNotice: String?

    private(set) var installsUpdatesAutomatically = false
    var canUpdate: Bool { services.updates != nil }

    private(set) var spending = SpendingSummary.make(from: [], now: Date(), calendar: .current)
    private(set) var spendingError: String?

    @ObservationIgnored var dictationTask: Task<Void, Never>?
    @ObservationIgnored var downloadTask: Task<Void, Never>?
    @ObservationIgnored var downloadID: UUID?
    /// The part of the Dictation page on show.
    var dictationPage: DictationPage = .model
    /// The part of the Meetings page on show.
    var meetingsPart: MeetingSettingsPart = .recording
    /// What each model needs before it can listen, read from the models.
    var modelStatuses: [DictationModel: DictationModelStatus] = [:]
    /// The languages each model knows, as language codes such as "en".
    var modelLanguageCodes: [DictationModel: Set<String>] = [:]
    /// The languages the chosen model can listen for.
    var dictationLanguages: [DictationLanguage] = []
    /// The language the chosen model listens for: the person's choice, or the model's default.
    var dictationLanguage: DictationLanguage?
    /// The model being downloaded, and how far along, from 0 to 1.
    var downloadingModel: DictationModel?
    var downloadProgress: Double?
    var dictationError: String?
    var microphoneAccess: MicrophoneAccess = .notDetermined
    /// The microphones the Mac has now, to choose one for dictation.
    var microphones: [Microphone] = []
    var newDictationWord = ""
    var offersDictation: Bool { services.speech != nil }

    /// The chosen model's state, for its chosen language.
    var dictationStatus: DictationModelStatus? { modelStatuses[preferences.dictationModel] }

    /// The person's languages, as listed in macOS's Language & Region settings, as language codes.
    @ObservationIgnored lazy var personLanguages: [String] = DictationLanguage.personCodes()

    /// "English, Română, Русский".
    var personLanguageNames: String {
        personLanguages.map { DictationLanguage(id: $0).nativeName }.joined(separator: ", ")
    }

    /// The languages each model can listen for, for the extra dictation keys.
    var languagesByModel: [DictationModel: [DictationLanguage]] = [:]

    /// The models ready to listen, for the extra dictation keys.
    var readyDictationModels: [DictationModel] {
        DictationModel.allCases.filter { modelStatuses[$0] == .ready }
    }

    /// What an extra key can write in: the language said, or one of the person's languages, English among them.
    var writeInCodes: [String] {
        var codes = personLanguages
        if !codes.contains("en") { codes.append("en") }
        return codes
    }

    public init(services: AppServices) {
        self.services = services
        // A choice made elsewhere, such as the model in the dictation pill or in a meeting's chat, shows here at once.
        preferencesObserver = NotificationCenter.default.addObserver(
            forName: PreferencesStore.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.preferencesChanged() }
        }
    }

    private func preferencesChanged() {
        guard let stored = try? services.settings.preferences() else { return }
        preferences = stored
    }

    public func reload() {
        hasAPIKey = (try? services.apiKeys.hasAPIKey()) ?? false
        apiKeyDraft = ""
        apiKeyError = nil
        selectedModel = (try? services.settings.selectedModel()) ?? .default
        preferences = (try? services.settings.preferences()) ?? AppPreferences()
        installsUpdatesAutomatically = services.updates?.installsUpdatesAutomatically ?? false
        failedShortcuts.formUnion(reservedShortcuts)
        refreshPermissions()
        do {
            styles = try services.styles.loadStyles()
            styleError = nil
        } catch {
            styles = []
            styleError = error.localizedDescription
        }
        if !styles.contains(where: { $0.id == selectedStyleID }) {
            selectedStyleID = styles.first?.id
        }
        do {
            customActions = try services.customActions?.loadCustomActions() ?? []
            customActionError = nil
        } catch {
            customActions = []
            customActionError = error.localizedDescription
        }
    }

    /// Reads again what syncing can change: the styles, the actions and the settings. A key being typed, and the
    /// sample being written, stay.
    public func reloadSyncedData() {
        preferences = (try? services.settings.preferences()) ?? preferences
        if let styles = try? services.styles.loadStyles() { self.styles = styles }
        if !styles.contains(where: { $0.id == selectedStyleID }) {
            selectedStyleID = styles.first?.id
        }
        if let actions = try? services.customActions?.loadCustomActions() { customActions = actions }
    }

    /// Syncing through iCloud, in builds that can.
    var sync: (any CloudSyncing)? { services.sync }

    func loadAPIKey() -> String? {
        guard let key = try? services.apiKeys.loadAPIKey(), !key.isEmpty else { return nil }
        return key
    }

    // MARK: Spending

    func reloadSpending(now: Date = Date(), calendar: Calendar = .current) {
        guard let store = services.usage else { return }
        do {
            // Everything ever recorded, because the page has an All time view.
            let entries = try store.usageEntries(since: .distantPast)
            let actions = try services.actions?.actions(since: .distantPast) ?? []
            spending = SpendingSummary.make(from: entries, actions: actions, now: now, calendar: calendar)
            spendingError = nil
        } catch {
            spendingError = error.localizedDescription
        }
    }

    // MARK: Updates

    func setInstallsUpdatesAutomatically(_ enabled: Bool) {
        services.updates?.installsUpdatesAutomatically = enabled
        installsUpdatesAutomatically = enabled
    }

    func checkForUpdates() {
        services.updates?.checkForUpdates()
    }

    // MARK: General

    func refreshPermissions() {
        isAccessibilityGranted = services.system.isAccessibilityGranted
        isScreenCaptureGranted = services.system.isScreenCaptureGranted
        isLaunchAtLogin = services.system.isLaunchAtLoginEnabled
        microphoneAccess = services.system.microphoneAccess
    }

    func saveAPIKey() async {
        let key = apiKeyDraft.trimmed
        guard !key.isEmpty, !isValidatingKey else { return }
        isValidatingKey = true
        apiKeyError = nil
        defer { isValidatingKey = false }
        do {
            try await services.writing.validate(apiKey: key)
            try services.apiKeys.saveAPIKey(key)
            apiKeyDraft = ""
            hasAPIKey = true
        } catch {
            apiKeyError = error.localizedDescription
        }
    }

    func removeAPIKey() {
        do {
            try services.apiKeys.deleteAPIKey()
            hasAPIKey = false
            apiKeyError = nil
        } catch {
            apiKeyError = error.localizedDescription
        }
    }

    func unavailableReason(for model: WritingModel) -> String? {
        services.writing.unavailableReason(for: model)
    }

    func setModel(_ model: WritingModel) {
        if let reason = unavailableReason(for: model) {
            modelError = reason
            return
        }
        do {
            try services.settings.setSelectedModel(model)
            selectedModel = model
            modelError = nil
        } catch {
            modelError = error.localizedDescription
        }
    }

    func requestAccessibility() {
        services.system.requestAccessibility()
    }

    func requestScreenCapture() {
        services.system.requestScreenCapture()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try services.system.setLaunchAtLogin(enabled)
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        isLaunchAtLogin = services.system.isLaunchAtLoginEnabled
    }

    // MARK: Preferences

    /// Changes the settings as they are now, not this window's copy, so a choice made elsewhere meanwhile stays.
    func updatePreferences(_ change: (inout AppPreferences) -> Void) {
        do {
            preferences = try services.settings.updatePreferences(change)
            preferencesError = nil
        } catch {
            preferencesError = error.localizedDescription
        }
    }

    /// Where OmanAI's window puts its pages. An open window switches at once.
    func setHomeLayout(_ layout: HomeLayout) {
        guard layout != preferences.homeLayout else { return }
        updatePreferences { $0.homeLayout = layout }
    }

    /// A spoken change waits in the pill for Replace, or goes straight in.
    func setShowsChangeBeforeApplying(_ shows: Bool) {
        updatePreferences { $0.showsChangeBeforeApplying = shows }
    }

    /// With text selected, Hold to dictate says a change to it.
    func setHoldToDictateSaysChange(_ enabled: Bool) {
        updatePreferences { $0.holdToDictateSaysChange = enabled }
    }

    /// Proofread's shortcut puts the corrections straight back over the selection, without the panel.
    func setProofreadQuickFix(_ enabled: Bool) {
        updatePreferences { $0.proofreadQuickFix = enabled }
    }

    func setAppearance(_ mode: AppearanceMode) {
        updatePreferences { $0.appearance = mode }
        services.system.setAppearance(mode)
    }
}

// MARK: - Backup file

extension SettingsViewModel {
    /// Whether this build can write backup files.
    var offersBackup: Bool { services.backup != nil }

    func backupSummary() -> [BackupPart: String] {
        (try? services.backup?.backupSummary()) ?? [:]
    }

    /// The file's bytes, made off the main thread.
    func exportBackup(_ parts: Set<BackupPart>, device: String?) async throws -> Data {
        guard let backup = services.backup else { return Data() }
        return try await Task.detached { try backup.exportBackup(parts, device: device) }.value
    }

    func readBackup(_ data: Data) async throws -> BackupFileInfo {
        guard let backup = services.backup else { throw BackupError.notABackup }
        return try await Task.detached { try backup.readBackup(data) }.value
    }

    /// Adds what the file holds and this Mac doesn't. Styles, actions and settings go through the stores that iCloud
    /// watches; then every window shows what came in.
    func importBackup(_ data: Data, parts: Set<BackupPart>) async throws -> [BackupPart: BackupCount] {
        guard let backup = services.backup, let actions = services.customActions else { return [:] }
        let styles = services.styles
        let settings = services.settings
        let counts = try await Task.detached {
            try backup.importBackup(data, parts: parts, styles: styles, actions: actions, settings: settings)
        }.value
        NotificationCenter.default.post(name: HomeViewModel.dataDidImport, object: nil)
        return counts
    }
}
