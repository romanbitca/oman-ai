#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

struct ShortcutsSettingsView: View {
    let model: SettingsViewModel

    var body: some View {
        SettingsForm {
            Section {
                ForEach(model.globalShortcutActions, id: \.self) { action in
                    ShortcutRow(model: model, action: action)
                    if action == .proofread {
                        QuickFixRow(model: model)
                    }
                }
            } header: {
                Text("Anywhere on your Mac")
            } footer: {
                Text("Select text in any app, then press the shortcut. The result opens in the panel, unless Quick fix puts a proofread straight back.")
            }

            Section {
                ForEach(ShortcutAction.dictationActions, id: \.self) { action in
                    ShortcutRow(model: model, action: action)
                    ModifierKeyRow(model: model, action: action)
                    if action == .dictateHold {
                        Toggle(isOn: Binding(
                            get: { model.preferences.holdToDictateSaysChange },
                            set: { model.setHoldToDictateSaysChange($0) }
                        )) {
                            Text("With text selected, Hold to dictate says a change")
                            Text("What you say then changes the selected text, as Say a change does, instead of replacing it.")
                        }
                    }
                }
                LabeledContent("Cancel a dictation") {
                    Text("Esc").foregroundStyle(.secondary)
                }
            } header: {
                Text("Dictation")
            } footer: {
                Text("Hold the first while you speak, and let go to put the words in. For a longer dictation, press the second to start and again to finish. Keys on their own, such as Right ⌥ or Right ⌥ with Right ⌘, still work in shortcuts such as ⌥E. With the same keys for both, a tap starts a long dictation and holding them dictates until you let go.")
            }

            if model.offersDictation {
                MoreDictationKeys(model: model)
            }

            Section {
                ForEach(ShortcutAction.changeActions, id: \.self) { action in
                    ShortcutRow(model: model, action: action)
                    ModifierKeyRow(model: model, action: action)
                }
                Toggle(isOn: Binding(
                    get: { model.preferences.showsChangeBeforeApplying },
                    set: { model.setShowsChangeBeforeApplying($0) }
                )) {
                    Text("Show the change before it goes in")
                    Text("The change waits in the pill for Replace or another tap of the key. Off, it goes straight in, and ⌘Z in the app brings back what you wrote.")
                }
            } header: {
                Text("Say a change")
            } footer: {
                Text("Select text in any app, hold the shortcut and say what to change, such as \u{201C}shorter\u{201D} or \u{201C}change 5 to 6\u{201D}, then let go. Name Proofread, Rewrite, Explain or one of your actions to run it. Hold it again to change the result further. With nothing selected, say what to write at the cursor.")
            }

            Section("While a result is showing") {
                ForEach(ShortcutAction.panelActions, id: \.self) { action in
                    ShortcutRow(model: model, action: action)
                }
                ShortcutMessages(model: model)
            }
        }
        .recordsShortcuts(model)
    }
}

/// Up to four more keys to dictate with, each with its own language and model, and a language to write in.
struct MoreDictationKeys: View {
    let model: SettingsViewModel

    var body: some View {
        Section {
            ForEach(model.preferences.dictationKeys) { key in
                DictationKeyRows(model: model, key: key)
            }
            HStack {
                Button("Add a Dictation Key…") { model.addDictationKey() }
                    .disabled(!model.canAddDictationKey || model.readyDictationModels.isEmpty)
                Spacer()
            }
        } header: {
            Text("More dictation keys")
        } footer: {
            Text(footer)
        }
        .task { model.reloadDictation() }
    }

    private var footer: String {
        if model.readyDictationModels.isEmpty {
            return "Download a model in Settings, Dictation, to give a key its own language and model."
        }
        return "Each key dictates in its own language with its own model, whatever Hold to dictate uses: hold it while you speak, or tap it to start and again to finish. Write it in has the tidy write your words in another language, with the model under Dictation, Words."
    }
}

/// One extra key: its language and model, its shortcut and keys, and what it writes in.
struct DictationKeyRows: View {
    let model: SettingsViewModel
    let key: DictationKey

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                Picker("Language", selection: Binding(
                    get: { key.language },
                    set: { language in model.setDictationKey(key.id) { $0.language = language } }
                )) {
                    ForEach(model.keyLanguages(for: key.model, keeping: key.language)) { language in
                        Text(language.isAutomatic ? "Automatic" : language.nativeName).tag(language)
                    }
                }
                .labelsHidden()
                .fixedSize()
                Text("with").foregroundStyle(.secondary)
                Picker("Model", selection: Binding(
                    get: { key.model },
                    set: { model.setDictationKeyModel(key.id, to: $0) }
                )) {
                    ForEach(DictationModel.allCases.filter { model.readyDictationModels.contains($0) || $0 == key.model }) { candidate in
                        Text(candidate.shortName).tag(candidate)
                    }
                }
                .labelsHidden()
                .fixedSize()
                Button {
                    model.removeDictationKey(key.id)
                } label: {
                    Image(systemName: "minus.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remove this key")
                .accessibilityLabel("Remove this dictation key")
            }
        } label: {
            Text("Dictate in")
        }
        ShortcutRow(model: model, action: .dictateWith(key.id), title: "Shortcut")
        ModifierKeyRow(model: model, action: .dictateWith(key.id))
        Picker(selection: Binding(
            get: { key.writesIn },
            set: { code in model.setDictationKey(key.id) { $0.writesIn = code } }
        )) {
            Text("Same language").tag(String?.none)
            ForEach(model.writeInCodes, id: \.self) { code in
                Text(DictationLanguage(id: code).nativeName).tag(String?.some(code))
            }
        } label: {
            Text("Write it in")
            if key.writesIn != nil {
                Text("What you say is written in this language. The pill's tag says so while you speak.")
            }
        }
    }
}

/// A shortcut's name, and the button that records a new combination for it.
struct ShortcutRow: View {
    let model: SettingsViewModel
    let action: ShortcutAction
    /// In place of the action's name, where the row sits with the action itself.
    var title: String?

    var body: some View {
        LabeledContent {
            recorder
        } label: {
            Text(title ?? model.title(for: action))
            if model.failedShortcuts.contains(action) {
                Text("Another app is already using this shortcut.")
            }
        }
    }

    private var recorder: some View {
        let isRecording = model.recordingAction == action
        let combo = model.preferences.combo(for: action)
        return HStack(spacing: 6) {
            if combo != nil, !isRecording {
                Button {
                    model.clearShortcut(for: action)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.tertiary)
                .help("Remove shortcut")
                .accessibilityLabel("Remove shortcut")
            }
            if isRecording {
                Button { model.cancelRecording() } label: {
                    Text("Press keys…").frame(minWidth: 104)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button { model.startRecording(action) } label: {
                    Text(combo?.displayString ?? "Record Shortcut")
                        .foregroundStyle(combo == nil ? .secondary : .primary)
                        .frame(minWidth: 104)
                }
            }
        }
    }
}

/// Under Proofread's shortcut: whether it puts the corrections straight back instead of opening the panel.
struct QuickFixRow: View {
    let model: SettingsViewModel

    var body: some View {
        Toggle(isOn: Binding(
            get: { model.preferences.proofreadQuickFix },
            set: { model.setProofreadQuickFix($0) }
        )) {
            Text("Quick fix")
            Text("The shortcut puts the corrections straight back, without the panel. The menu bar icon shows how it goes, and ⌘Z in the app brings back what you wrote.")
        }
    }
}

/// Control, Option or Command keys held on their own, one or several together, as another way to start a
/// dictation. Recorded by holding them and letting go.
struct ModifierKeyRow: View {
    let model: SettingsViewModel
    let action: ShortcutAction

    private var isRecording: Bool { model.recordingKeysFor == action }

    private var keysLabel: String {
        switch action {
        case .dictateLong: "Or tap keys on their own"
        case .sayChange, .dictateWith: "Or hold or tap keys on their own"
        default: "Or hold keys on their own"
        }
    }
    private var chord: ModifierChord? { model.dictationKeys(for: action) }

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                if chord != nil, !isRecording {
                    Button {
                        model.setDictationKeys(nil, for: action)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.tertiary)
                    .help("Remove the keys")
                    .accessibilityLabel("Remove the keys")
                }
                if isRecording {
                    Button { model.cancelKeyRecording() } label: {
                        Text(ModifierChord(model.keysHeld)?.displayName ?? "Hold the keys…").frame(minWidth: 104)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button { model.startRecordingKeys(for: action) } label: {
                        Text(chord?.displayName ?? "Record Keys")
                            .foregroundStyle(chord == nil ? .secondary : .primary)
                            .frame(minWidth: 104)
                    }
                }
            }
        } label: {
            Text(keysLabel)
            if isRecording {
                Text("Hold Control, Option or Command, one or more together, then let go. Esc stops.")
            }
        }
    }
}

/// What happened to the last shortcut recorded, under the rows it belongs to.
struct ShortcutMessages: View {
    let model: SettingsViewModel

    var body: some View {
        if let notice = model.shortcutNotice {
            Text(notice).font(.callout).foregroundStyle(.secondary)
        }
        if let error = model.preferencesError {
            SettingsError(text: error)
        }
    }
}

/// Listens for the keys of a new shortcut while one of the page's rows is recording.
private struct ShortcutRecording: ViewModifier {
    let model: SettingsViewModel
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onChange(of: model.recordingAction) { syncMonitor() }
            .onDisappear {
                model.cancelRecording()
                removeMonitor()
            }
    }

    private func syncMonitor() {
        guard model.recordingAction != nil else {
            removeMonitor()
            return
        }
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handleKey(event)
        }
    }

    private func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard model.recordingAction != nil else { return event }
        let escape: UInt16 = 53
        if event.keyCode == escape {
            model.cancelRecording()
            return nil
        }
        let combo = KeyCombo(keyCode: event.keyCode, modifiers: event.modifierFlags.rawValue)
        if combo.isUsable {
            model.finishRecording(with: combo)
        } else {
            NSSound.beep()
        }
        return nil
    }
}

/// Listens for modifier keys held on their own while one of the dictation rows records them.
private struct KeyChordRecording: ViewModifier {
    let model: SettingsViewModel
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onChange(of: model.recordingKeysFor) { syncMonitor() }
            .onDisappear {
                model.cancelKeyRecording()
                removeMonitor()
            }
    }

    private func syncMonitor() {
        guard model.recordingKeysFor != nil else {
            removeMonitor()
            return
        }
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            handle(event)
        }
    }

    private func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard model.recordingKeysFor != nil else { return event }
        switch event.type {
        case .flagsChanged:
            model.keysChanged(to: ModifierKey.down(inDeviceFlags: event.modifierFlags.rawValue))
        case .keyDown:
            if event.keyCode == 53 {
                model.cancelKeyRecording()
            } else {
                // Only modifier keys can be held on their own.
                NSSound.beep()
            }
        default:
            break
        }
        return nil
    }
}

extension View {
    func recordsShortcuts(_ model: SettingsViewModel) -> some View {
        modifier(ShortcutRecording(model: model)).modifier(KeyChordRecording(model: model))
    }
}
#endif
