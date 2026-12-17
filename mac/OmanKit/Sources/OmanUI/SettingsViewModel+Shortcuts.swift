import Foundation
import OmanCore

// MARK: - Shortcuts

extension SettingsViewModel {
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
    var reservedShortcuts: Set<ShortcutAction> {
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

    func registerShortcuts() {
        failedShortcuts = services.system.registerGlobalShortcuts(preferences.globalShortcuts).union(reservedShortcuts)
    }

    private func assign(_ combo: KeyCombo?, to action: ShortcutAction) {
        var moved: ShortcutAction?
        updatePreferences { preferences in
            if let combo,
               let otherKey = preferences.shortcuts.first(where: { $0.value == combo && $0.key != action.storageKey })?.key,
               let other = ShortcutAction(storageKey: otherKey) {
                preferences.setCombo(nil, for: other)
                moved = other
            }
            preferences.setCombo(combo, for: action)
        }
        if let combo, let moved {
            shortcutNotice = "\(combo.displayString) moved here from \(title(for: moved))."
        }
        registerShortcuts()
    }
}
