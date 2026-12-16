import Foundation
import Observation
import OmanCore

@MainActor
@Observable
public final class SettingsViewModel {
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private var chatModelObserver: (any NSObjectProtocol)?
    @ObservationIgnored private(set) var tryTask: Task<Void, Never>?
    /// Google Calendar for meetings, in Settings › Meetings › Names, in builds that record meetings.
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

    private(set) var styles: [WritingStyle] = []
    private(set) var selectedStyleID: UUID?
    private(set) var styleError: String?
    var newSampleText = ""

    /// The person's own actions, in the order they were made.
    private(set) var customActions: [CustomAction] = []
    private(set) var customActionError: String?

    var tryItText = ""
    private(set) var tryItResult = ""
    private(set) var tryItError: String?
    private(set) var isTrying = false

    private(set) var preferences = AppPreferences()
    private(set) var preferencesError: String?
    private(set) var recordingAction: ShortcutAction?
    /// The dictation action whose keys held on their own are being recorded, and the most held at once so far.
    private(set) var recordingKeysFor: ShortcutAction?
    private(set) var keysHeld: Set<ModifierKey> = []
    private(set) var failedShortcuts: Set<ShortcutAction> = []
    private(set) var shortcutNotice: String?

    private(set) var installsUpdatesAutomatically = false
    var canUpdate: Bool { services.updates != nil }

    private(set) var spending = SpendingSummary.make(from: [], now: Date(), calendar: .current)
    private(set) var spendingError: String?

    @ObservationIgnored private(set) var dictationTask: Task<Void, Never>?
    @ObservationIgnored private(set) var downloadTask: Task<Void, Never>?
    @ObservationIgnored private var downloadID: UUID?
    /// The part of the Dictation page on show.
    var dictationPage: DictationPage = .model
    /// What each model needs before it can listen, read from the models.
    private(set) var modelStatuses: [DictationModel: DictationModelStatus] = [:]
    /// The languages each model knows, as language codes such as "en".
    private(set) var modelLanguageCodes: [DictationModel: Set<String>] = [:]
    /// The languages the chosen model can listen for.
    private(set) var dictationLanguages: [DictationLanguage] = []
    /// The language the chosen model listens for: the person's choice, or the model's default.
    private(set) var dictationLanguage: DictationLanguage?
    /// The model being downloaded, and how far along, from 0 to 1.
    private(set) var downloadingModel: DictationModel?
    private(set) var downloadProgress: Double?
    private(set) var dictationError: String?
    private(set) var microphoneAccess: MicrophoneAccess = .notDetermined
    /// The microphones the Mac has now, to choose one for dictation.
    private(set) var microphones: [Microphone] = []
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
    private(set) var languagesByModel: [DictationModel: [DictationLanguage]] = [:]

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
        chatModelObserver = NotificationCenter.default.addObserver(
            forName: MeetingChatModel.modelDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.meetingChatModelChanged() }
        }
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
        reloadSpending()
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

    private func loadAPIKey() -> String? {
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

    // MARK: Dictation

    /// Asks every model what it can do here, and reads the kept transcripts again.
    func reloadDictation() {
        microphoneAccess = services.system.microphoneAccess
        guard let speech = services.speech else { return }
        let preferences = self.preferences
        let chosen = preferences.dictationModel
        dictationTask?.cancel()
        dictationTask = Task { [weak self] in
            let microphones = await speech.microphones()
            self?.microphones = microphones
            var statuses: [DictationModel: DictationModelStatus] = [:]
            var codes: [DictationModel: Set<String>] = [:]
            var chosenLanguages: [DictationLanguage] = []
            var chosenLanguage = DictationLanguage.automatic
            var byModel: [DictationModel: [DictationLanguage]] = [:]
            for candidate in DictationModel.allCases {
                let languages = await speech.languages(for: candidate)
                byModel[candidate] = languages
                var language: DictationLanguage
                if let saved = preferences.dictationLanguage(for: candidate) {
                    language = saved
                } else {
                    language = await speech.defaultLanguage(for: candidate)
                }
                // A choice the model no longer offers falls back to its default.
                if !languages.isEmpty, !languages.contains(language) {
                    language = await speech.defaultLanguage(for: candidate)
                }
                statuses[candidate] = await speech.status(of: candidate, language: language)
                codes[candidate] = Set(await speech.spokenLanguages(of: candidate).map(Self.languageCode))
                if candidate == chosen {
                    chosenLanguages = languages
                    chosenLanguage = language
                }
            }
            guard let self, !Task.isCancelled, self.preferences.dictationModel == chosen else { return }
            self.modelStatuses = statuses
            self.modelLanguageCodes = codes
            self.languagesByModel = byModel
            self.dictationLanguages = chosenLanguages
            self.dictationLanguage = chosenLanguage
        }
    }

    static func languageCode(_ identifier: String) -> String {
        DictationLanguage.code(of: identifier)
    }

    /// A model that is ready is chosen at once; one still to download is downloaded, then chosen.
    func chooseModel(_ model: DictationModel) {
        switch modelStatuses[model] {
        case .ready, .none:
            setDictationModel(model)
        case .needsDownload:
            if model == .apple {
                setDictationModel(model)
            } else {
                downloadModel(model)
            }
        case .unavailable:
            break
        }
    }

    func setDictationModel(_ model: DictationModel) {
        guard model != preferences.dictationModel else { return }
        dictationError = nil
        dictationLanguages = []
        dictationLanguage = nil
        updatePreferences { $0.dictationModel = model }
        reloadDictation()
        DictationController.prepareChosenModel(services: services)
    }

    func setDictationLanguage(_ language: DictationLanguage) {
        guard language != dictationLanguage else { return }
        dictationError = nil
        updatePreferences { $0.setDictationLanguage(language, for: $0.dictationModel) }
        dictationLanguage = language
        reloadDictation()
        DictationController.prepareChosenModel(services: services)
    }

    /// Downloads a model, or the chosen language of Apple's, and chooses it once it is in place.
    func downloadModel(_ model: DictationModel) {
        guard let speech = services.speech, downloadingModel == nil else { return }
        let language = model == preferences.dictationModel
            ? (dictationLanguage ?? .automatic)
            : (preferences.dictationLanguage(for: model) ?? .automatic)
        let download = UUID()
        downloadID = download
        dictationError = nil
        downloadingModel = model
        downloadProgress = 0
        // Settings lives as long as the app, so holding on to it for the length of a download is fine.
        let report: @Sendable (Double) -> Void = { value in
            Task { @MainActor in self.noteProgress(value, of: download) }
        }
        downloadTask = Task {
            var succeeded = false
            do {
                try await speech.download(model, language: language, progress: report)
                succeeded = true
            } catch is CancellationError {
            } catch {
                if downloadID == download {
                    dictationError = (error as? DictationError)?.message ?? error.localizedDescription
                }
            }
            guard downloadID == download else { return }
            downloadID = nil
            downloadingModel = nil
            downloadProgress = nil
            downloadTask = nil
            if succeeded, model != preferences.dictationModel {
                setDictationModel(model)
            } else {
                reloadDictation()
                if succeeded {
                    DictationController.prepareChosenModel(services: services)
                }
            }
        }
    }

    private func noteProgress(_ value: Double, of download: UUID) {
        guard downloadID == download, let progress = downloadProgress else { return }
        downloadProgress = max(progress, min(value, 1))
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadID = nil
        downloadingModel = nil
        downloadProgress = nil
    }

    /// Deletes a downloaded model's files. Removing the chosen one goes back to Apple's.
    func removeModel(_ model: DictationModel) {
        guard let speech = services.speech, model.isDownloaded else { return }
        dictationTask = Task { [weak self] in
            do {
                try await speech.removeDownload(of: model)
            } catch {
                self?.dictationError = error.localizedDescription
            }
            guard let self else { return }
            if self.preferences.dictationModel == model {
                self.setDictationModel(.apple)
            } else {
                self.reloadDictation()
            }
        }
    }

    func allowMicrophone() {
        guard services.system.microphoneAccess == .notDetermined else {
            services.system.openMicrophoneSettings()
            return
        }
        Task { [weak self] in
            guard let self else { return }
            _ = await self.services.system.requestMicrophoneAccess()
            self.microphoneAccess = self.services.system.microphoneAccess
        }
    }

    /// Adds what was typed, which may be several words split by commas, leaving out ones already there.
    func addDictationWords() {
        let typed = newDictationWord
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        newDictationWord = ""
        guard !typed.isEmpty else { return }
        updatePreferences { preferences in
            for word in typed where !preferences.dictationWords.contains(where: { $0.lowercased() == word.lowercased() }) {
                preferences.dictationWords.append(word)
            }
        }
    }

    func removeDictationWord(_ word: String) {
        updatePreferences {
            $0.dictationWords.removeAll { $0 == word }
            $0.dictationWordNotes[word] = nil
        }
    }

    /// Adds the words of a pasted list, and what models hear for those given as "heard → written".
    func addWordList(_ text: String) {
        let fixes = WordListImport.parse(text)
        guard !fixes.isEmpty else { return }
        updatePreferences { preferences in
            for fix in fixes { preferences.learn(fix, learned: false) }
        }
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

    /// The model that tidies dictated words with the engine chosen, or nil when none can.
    var tidyModel: WritingModel? {
        DictationTidy.model(
            engine: preferences.tidyEngine,
            appleUnavailable: unavailableReason(for: .appleOnDevice),
            hasAPIKey: hasAPIKey
        )
    }

    /// Why nothing tidies, for the Words page.
    var tidyUnavailableReason: String? {
        DictationTidy.unavailableReason(
            engine: preferences.tidyEngine,
            appleUnavailable: unavailableReason(for: .appleOnDevice),
            hasAPIKey: hasAPIKey
        )
    }

    /// What leaves the Mac with the model that tidies.
    var tidyPrivacyLine: String {
        switch tidyModel {
        case .appleOnDevice: "Apple's model tidies your words on this Mac. Nothing leaves it."
        case .some: "Your words, never the sound, are sent to Claude to be tidied, as text from the panel is."
        case nil: "Nothing tidies your words yet."
        }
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

    // MARK: Styles

    var selectedStyle: WritingStyle? { styles.first { $0.id == selectedStyleID } }

    var sampleSummary: String {
        let samples = selectedStyle?.samples ?? []
        let words = samples.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
        return "\(samples.count) \(samples.count == 1 ? "message" : "messages"), \(words) \(words == 1 ? "word" : "words")"
    }

    func selectStyle(_ id: UUID?) {
        guard id != selectedStyleID else { return }
        tryTask?.cancel()
        tryTask = nil
        selectedStyleID = id
        newSampleText = ""
        tryItText = ""
        tryItResult = ""
        tryItError = nil
        isTrying = false
    }

    func createStyle() {
        let style = WritingStyle(name: "New style")
        styles.append(style)
        persist(style)
        selectStyle(style.id)
    }

    func deleteSelectedStyle() {
        guard let id = selectedStyleID else { return }
        do {
            try services.styles.deleteStyle(id: id)
            styles.removeAll { $0.id == id }
            selectStyle(styles.first?.id)
            styleError = nil
            preferences.setCombo(nil, for: .style(id))
            if preferences.defaultStyleID == id { preferences.defaultStyleID = nil }
            savePreferences()
            registerShortcuts()
        } catch {
            styleError = error.localizedDescription
        }
    }

    // MARK: Preferences

    func updatePreferences(_ change: (inout AppPreferences) -> Void) {
        change(&preferences)
        savePreferences()
    }

    private func savePreferences() {
        do {
            try services.settings.setPreferences(preferences)
            preferencesError = nil
        } catch {
            preferencesError = error.localizedDescription
        }
    }

    /// Where OmanAI's window puts its pages. An open window switches at once.
    func setHomeLayout(_ layout: HomeLayout) {
        guard layout != preferences.homeLayout else { return }
        updatePreferences { $0.homeLayout = layout }
        NotificationCenter.default.post(name: HomeViewModel.layoutDidChange, object: nil)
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

    // MARK: Shortcuts

    func title(for action: ShortcutAction) -> String {
        switch action {
        case .openPanel: "Open OmanAI"
        case .proofread: "Proofread selection"
        case .explain: "Explain selection"
        case .rewrite: "Rewrite selection"
        case .compose: "Compose"
        case .style(let id): "Rewrite as \(styles.first { $0.id == id }?.displayName ?? "style")"
        case .custom(let id): customActions.first { $0.id == id }?.displayName ?? "Your action"
        case .acceptResult: "Replace or Insert"
        case .copyResult: "Copy result"
        case .tryAgain: "Try again"
        case .toggleOriginal: "Show original or changes"
        case .dictateHold: "Hold to dictate"
        case .dictateLong: "Start or stop a long dictation"
        case .cancelDictation: "Cancel a dictation"
        case .sayChange: "Say a change"
        case .dictateWith(let id):
            preferences.dictationKeys.first { $0.id == id }.map(Self.title(of:)) ?? "Dictate"
        }
    }

    /// "Dictate in Română with Whisper Turbo".
    static func title(of key: DictationKey) -> String {
        "Dictate in \(key.language.isAutomatic ? "any language" : key.language.displayName) with \(key.model.shortName)"
    }

    // MARK: More dictation keys

    var canAddDictationKey: Bool { preferences.dictationKeys.count < DictationKey.most }

    /// Adds a key that starts on the model and language Hold to dictate uses now.
    func addDictationKey() {
        guard canAddDictationKey else { return }
        let model = preferences.dictationModel
        let language = preferences.dictationLanguage(for: model) ?? .automatic
        updatePreferences { $0.dictationKeys.append(DictationKey(model: model, language: language)) }
    }

    func removeDictationKey(_ id: UUID) {
        updatePreferences {
            $0.dictationKeys.removeAll { $0.id == id }
            $0.shortcuts[ShortcutAction.dictateWith(id).storageKey] = nil
        }
        registerShortcuts()
        services.system.watchModifierKeys(preferences.dictationChords)
    }

    func setDictationKey(_ id: UUID, _ change: (inout DictationKey) -> Void) {
        updatePreferences { preferences in
            guard let index = preferences.dictationKeys.firstIndex(where: { $0.id == id }) else { return }
            change(&preferences.dictationKeys[index])
        }
    }

    /// A key's model changed: its language becomes the model's own choice, unless the model knows the key's.
    func setDictationKeyModel(_ id: UUID, to newModel: DictationModel) {
        let languages = languagesByModel[newModel] ?? []
        let fallback = preferences.dictationLanguage(for: newModel) ?? languages.first ?? .automatic
        setDictationKey(id) { key in
            key.model = newModel
            if !languages.contains(key.language) {
                key.language = languages.first { !$0.isAutomatic && $0.code == key.language.code } ?? fallback
            }
        }
    }

    /// The languages an extra key can be set to with its model: Automatic and the person's languages first.
    func keyLanguages(for model: DictationModel, keeping current: DictationLanguage) -> [DictationLanguage] {
        let all = languagesByModel[model] ?? []
        let theirs = all.filter { $0.isAutomatic || personLanguages.contains($0.code) }
        let rest = all.filter { !theirs.contains($0) }
        var list = theirs + rest
        if !list.contains(current) { list.insert(current, at: 0) }
        return list
    }

    var globalShortcutActions: [ShortcutAction] {
        ShortcutAction.globalActions + styles.map { .style($0.id) } + customActions.map { .custom($0.id) }
    }

    func startRecording(_ action: ShortcutAction) {
        shortcutNotice = nil
        recordingAction = action
        services.system.suspendGlobalShortcuts()
    }

    func cancelRecording() {
        guard recordingAction != nil else { return }
        recordingAction = nil
        registerShortcuts()
    }

    func finishRecording(with combo: KeyCombo) {
        guard let action = recordingAction else { return }
        recordingAction = nil
        guard !combo.isCopyOrPaste else {
            shortcutNotice = "\(combo.displayString) is how OmanAI copies and pastes, so it can't be a shortcut."
            registerShortcuts()
            return
        }
        assign(combo, to: action)
    }

    func clearShortcut(for action: ShortcutAction) {
        shortcutNotice = nil
        recordingAction = nil
        assign(nil, to: action)
    }

    /// A ⌘C or ⌘V shortcut saved by an earlier version is never registered, so it is listed as one that failed.
    private var reservedShortcuts: Set<ShortcutAction> {
        Set(preferences.shortcuts.compactMap { key, combo in
            combo.isCopyOrPaste ? ShortcutAction(storageKey: key) : nil
        })
    }

    /// The keys held on their own for holding to dictate, or for a long dictation.
    func dictationKeys(for action: ShortcutAction) -> ModifierChord? {
        switch action {
        case .dictateLong: preferences.dictationLongKey
        case .sayChange: preferences.sayChangeKey
        case .dictateWith(let id): preferences.dictationKeys.first { $0.id == id }?.chord
        default: preferences.dictationHoldKey
        }
    }

    func setDictationKeys(_ chord: ModifierChord?, for action: ShortcutAction) {
        updatePreferences {
            // Keys that say a change can't also dictate, and the other way round: they move to the row just set.
            if let chord, action == .sayChange {
                if $0.dictationHoldKey == chord { $0.dictationHoldKey = nil }
                if $0.dictationLongKey == chord { $0.dictationLongKey = nil }
            } else if let chord, $0.sayChangeKey == chord {
                $0.sayChangeKey = nil
            }
            // An extra dictation key's keys belong to it alone.
            if let chord {
                for index in $0.dictationKeys.indices where $0.dictationKeys[index].chord == chord {
                    $0.dictationKeys[index].chord = nil
                }
                if case .dictateWith = action {
                    if $0.dictationHoldKey == chord { $0.dictationHoldKey = nil }
                    if $0.dictationLongKey == chord { $0.dictationLongKey = nil }
                    if $0.sayChangeKey == chord { $0.sayChangeKey = nil }
                }
            }
            switch action {
            case .dictateLong: $0.dictationLongKey = chord
            case .sayChange: $0.sayChangeKey = chord
            case .dictateWith(let id):
                if let index = $0.dictationKeys.firstIndex(where: { $0.id == id }) { $0.dictationKeys[index].chord = chord }
            default: $0.dictationHoldKey = chord
            }
        }
        services.system.watchModifierKeys(preferences.dictationChords)
    }

    /// Starts recording keys held on their own for a dictation action. The keys already chosen stop working
    /// meanwhile, so pressing them starts no dictation.
    func startRecordingKeys(for action: ShortcutAction) {
        cancelRecording()
        recordingKeysFor = action
        keysHeld = []
        services.system.watchModifierKeys([])
    }

    /// The keys held now. The most held at once are kept, and letting them all go records them.
    func keysChanged(to held: Set<ModifierKey>) {
        guard let action = recordingKeysFor else { return }
        if held.isEmpty {
            guard let chord = ModifierChord(keysHeld) else { return }
            recordingKeysFor = nil
            keysHeld = []
            setDictationKeys(chord, for: action)
        } else if held.count >= keysHeld.count {
            keysHeld = held
        }
    }

    func cancelKeyRecording() {
        guard recordingKeysFor != nil else { return }
        recordingKeysFor = nil
        keysHeld = []
        services.system.watchModifierKeys(preferences.dictationChords)
    }

    private func registerShortcuts() {
        failedShortcuts = services.system.registerGlobalShortcuts(preferences.globalShortcuts).union(reservedShortcuts)
    }

    private func assign(_ combo: KeyCombo?, to action: ShortcutAction) {
        if let combo,
           let otherKey = preferences.shortcuts.first(where: { $0.value == combo && $0.key != action.storageKey })?.key,
           let other = ShortcutAction(storageKey: otherKey) {
            preferences.setCombo(nil, for: other)
            shortcutNotice = "\(combo.displayString) moved here from \(title(for: other))."
        }
        preferences.setCombo(combo, for: action)
        savePreferences()
        registerShortcuts()
    }

    func updateName(_ name: String) {
        updateSelectedStyle { $0.name = name }
    }

    func updateNote(_ note: String) {
        updateSelectedStyle { $0.note = note }
    }

    func addSample() {
        let text = newSampleText.trimmed
        guard !text.isEmpty else { return }
        updateSelectedStyle { $0.samples.append(StyleSample(text: text)) }
        newSampleText = ""
    }

    func removeSample(id: UUID) {
        updateSelectedStyle { $0.samples.removeAll { $0.id == id } }
    }

    private func updateSelectedStyle(_ change: (inout WritingStyle) -> Void) {
        guard let index = styles.firstIndex(where: { $0.id == selectedStyleID }) else { return }
        change(&styles[index])
        persist(styles[index])
    }

    private func persist(_ style: WritingStyle) {
        do {
            try services.styles.save(style)
            styleError = nil
        } catch {
            styleError = error.localizedDescription
        }
    }

    // MARK: Your actions

    /// Makes a new action, to be edited in its sheet, and returns its identifier.
    @discardableResult
    func createCustomAction() -> UUID {
        let action = CustomAction(name: "New action")
        customActions.append(action)
        persist(action)
        return action.id
    }

    /// Every change is saved as it is made, as a style's are.
    func updateCustomAction(id: UUID, _ change: (inout CustomAction) -> Void) {
        guard let index = customActions.firstIndex(where: { $0.id == id }) else { return }
        change(&customActions[index])
        persist(customActions[index])
    }

    /// Its shortcut goes with it.
    func deleteCustomAction(id: UUID) {
        do {
            try services.customActions?.deleteCustomAction(id: id)
            customActions.removeAll { $0.id == id }
            customActionError = nil
            if recordingAction == .custom(id) {
                recordingAction = nil
            }
            preferences.setCombo(nil, for: .custom(id))
            savePreferences()
            registerShortcuts()
        } catch {
            customActionError = error.localizedDescription
        }
    }

    private func persist(_ action: CustomAction) {
        do {
            try services.customActions?.saveCustomAction(action)
            customActionError = nil
        } catch {
            customActionError = error.localizedDescription
        }
    }

    // MARK: Try it

    func tryIt() {
        let text = tryItText.trimmed
        guard !text.isEmpty, let style = selectedStyle else { return }
        tryTask?.cancel()
        tryItResult = ""
        tryItError = nil
        let writingModel = (try? services.settings.selectedModel()) ?? .default
        guard let apiKey = writingModel.isLocal ? "" : loadAPIKey() else {
            isTrying = false
            let isSaved = (try? services.apiKeys.hasAPIKey()) ?? false
            tryItError = (isSaved ? WritingError.unreadableAPIKey : WritingError.missingAPIKey).localizedDescription
            return
        }
        let request = WritingRequest(
            task: .rewrite(text: text, instruction: nil),
            style: style,
            model: writingModel,
            quality: preferences.quality,
            outputLanguage: preferences.outputLanguage,
            customInstructions: preferences.customInstructions
        )
        let stream = services.writing.stream(request, apiKey: apiKey)
        isTrying = true
        tryTask = Task { [weak self] in
            do {
                for try await delta in stream {
                    guard let self, !Task.isCancelled else { return }
                    self.tryItResult += delta
                }
                guard let self, !Task.isCancelled else { return }
                self.isTrying = false
            } catch is CancellationError {
                return
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.tryItResult = ""
                self.tryItError = error.localizedDescription
                self.isTrying = false
            }
        }
    }
}

// MARK: - Meetings export

extension SettingsViewModel {
    /// The meeting folders, for choosing which are exported.
    func meetingFolders() -> [MeetingFolder] {
        (try? services.meetings?.store.meetingFolders()) ?? []
    }

    #if os(macOS)
    /// What the meeting item in the menu bar shows, or Off for none. The item changes at once.
    func setMeetingMenuBar(_ display: MeetingMenuBarDisplay) {
        updatePreferences { $0.meetingMenuBar = display }
        NotificationCenter.default.post(name: MeetingMenuBar.displayDidChange, object: nil)
    }
    #endif

    /// Chooses the model that answers questions about a meeting. An open meeting's chat shows it at once.
    func setMeetingChatModel(_ chosen: WritingModel) {
        updatePreferences { $0.meetingChatModel = chosen }
        NotificationCenter.default.post(name: MeetingChatModel.modelDidChange, object: nil)
    }

    /// A model chosen in a meeting's chat: this window's copy of the settings takes it, so that a later change here
    /// doesn't save the old model back.
    private func meetingChatModelChanged() {
        guard let stored = try? services.settings.preferences() else { return }
        preferences.meetingChatModel = stored.meetingChatModel
    }

    /// Changes what is exported or where, and has the files written at once.
    func setMeetingExport(_ change: (inout AppPreferences) -> Void) {
        updatePreferences(change)
        NotificationCenter.default.post(name: MeetingsController.exportSettingsDidChange, object: nil)
    }

    func exportsMeetingFolder(_ id: UUID) -> Bool {
        preferences.meetingExportFolders.contains(id)
    }

    func setExportsMeetingFolder(_ id: UUID, _ exports: Bool) {
        setMeetingExport { preferences in
            preferences.meetingExportFolders.removeAll { $0 == id }
            if exports { preferences.meetingExportFolders.append(id) }
        }
    }

    /// Whether the chosen export folder is there now. Google Drive's isn't while Drive isn't running.
    var meetingExportFolderIsMissing: Bool {
        guard let path = preferences.meetingExportFolder else { return false }
        var isFolder: ObjCBool = false
        return !(FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue)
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
