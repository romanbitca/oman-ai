#if os(macOS)
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import OmanCore
import SwiftUI

struct DictationSettingsView: View {
    @Bindable var model: SettingsViewModel
    @State private var pastesList = false

    var body: some View {
        SettingsForm {
            switch model.dictationPage {
            case .model: modelPage
            case .look: lookPage
            case .words: wordsPage
            case .tidy: tidyPage
            case .sound: soundPage
            }
        }
        .onAppear { model.reloadDictation() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.reloadDictation()
        }
    }

    /// The parts of the page, above the first section of each.
    private var pagePicker: some View {
        SettingsPartPicker(selection: $model.dictationPage)
    }

    // MARK: Model

    @ViewBuilder
    private var modelPage: some View {
        let chosen = model.preferences.dictationModel
        Section {
            Picker(selection: Binding(
                get: { model.dictationLanguage ?? .automatic },
                set: { model.setDictationLanguage($0) }
            )) {
                if model.dictationLanguages.isEmpty {
                    Text((model.dictationLanguage ?? .automatic).displayName).tag(model.dictationLanguage ?? .automatic)
                }
                ForEach(model.dictationLanguages) { language in
                    Text(language.displayName).tag(language)
                }
            } label: {
                Text("Language")
                Text("What \(chosen.displayName) listens for.")
            }
            .disabled(model.dictationLanguages.count < 2)
            if chosen.canLimitAutomatic, model.dictationLanguage?.isAutomatic ?? true, !model.personLanguages.isEmpty {
                Picker(selection: model.preference(\.automaticListensForYourLanguages)) {
                    Text("Your languages (\(model.personLanguageNames))").tag(true)
                    Text("Every language").tag(false)
                } label: {
                    Text("Automatic listens for")
                    Text("Your languages are set in System Settings, Language & Region.")
                }
            }
            if chosen == .apple, case .needsDownload = model.dictationStatus {
                LabeledContent {
                    if model.downloadingModel == .apple, let progress = model.downloadProgress {
                        ProgressView(value: progress).frame(width: 120)
                    } else {
                        Button("Download") { model.downloadModel(.apple) }
                    }
                } label: {
                    Text("This language isn't on this Mac yet")
                    Text("macOS downloads it once, for every app that uses it.")
                }
            }
            Picker(selection: model.preference(\.modelUnloadDelay)) {
                ForEach(ModelUnloadDelay.allCases) { delay in
                    Text(delay.displayName).tag(delay)
                }
            } label: {
                Text("Free the memory")
                Text("A model kept in memory starts at once. Apple's is up to macOS.")
            }
            Toggle(isOn: model.preference(\.showsModelSwitch)) {
                Text("Switch models and languages from the pill")
                Text("A chip in the pill shows the model and language. Click it to switch.")
            }
            if let error = model.dictationError {
                SettingsError(text: error)
            }
        } header: {
            pagePicker
        }
        DictationModelList(model: model)
    }

    // MARK: Look

    @ViewBuilder
    private var lookPage: some View {
        Section {
            LookChoice(model: model)
        } header: {
            pagePicker
        }
        Section {
            Picker("Show the words", selection: model.preference(\.dictationPillPosition)) {
                ForEach(DictationPillPosition.allCases) { position in
                    Text(position.displayName).tag(position)
                }
            }
        } footer: {
            Text("In OmanAI's panel, your words go straight into the field you're typing in.")
        }
    }

    // MARK: Words

    @ViewBuilder
    private var wordsPage: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "character.cursor.ibeam")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Add a word", text: $model.newDictationWord, prompt: Text("Add a name or a word, such as OmanAI"))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .onSubmit { model.addDictationWords() }
                Button("Add") { model.addDictationWords() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(model.newDictationWord.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.vertical, 3)
            if model.preferences.dictationWords.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "text.quote")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No words yet").foregroundStyle(.secondary)
                        Text("Names, brands and terms, such as Priya, Kubernetes or your app's name.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, 4)
            } else {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(model.preferences.dictationWords, id: \.self) { word in
                        WordToken(word: word, note: model.preferences.dictationWordNotes[word]) {
                            model.removeDictationWord(word)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
        } header: {
            VStack(alignment: .leading, spacing: 10) {
                pagePicker
                HStack {
                    Text("Your words")
                    Spacer()
                    if !model.preferences.dictationWords.isEmpty {
                        Text(model.preferences.dictationWords.count.formatted())
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } footer: {
            Text("When a model hears something close, in a dictation or a meeting's transcript, it writes these your "
                + "way. Separate several with commas.")
        }
        Section {
            Picker(selection: model.preference(\.learnsFromFixes)) {
                ForEach(FixLearning.allCases) { learning in
                    Text(learning.displayName).tag(learning)
                }
            } label: {
                Text("Learn from my fixes")
                Text("Fix a word right after dictating, and the pill offers to learn it.")
            }
            Toggle(isOn: model.preference(\.writingKeepsYourWords)) {
                Text("Proofread, Rewrite and Tidy keep these spellings")
                Text("Your words in the text are named to the model, so it keeps them.")
            }
            LabeledContent {
                Button("Paste a List\u{2026}") { pastesList = true }
            } label: {
                Text("Add many words")
                Text("One to a line, from another app.")
            }
        } header: {
            Text("Learning")
        } footer: {
            Text("To see a fix, OmanAI reads the field for a minute after your words go in. Nothing is kept or sent.")
        }
        .sheet(isPresented: $pastesList) {
            PasteWordList(model: model) { pastesList = false }
        }
    }

    // MARK: Tidy

    @ViewBuilder
    private var tidyPage: some View {
        Section {
            Toggle(isOn: model.preference(\.tidiesDictation)) {
                Text("Tidy what I say")
                Text("Takes out false starts, punctuates, and makes spoken lists into lists.")
            }
            if model.preferences.tidiesDictation {
                Picker(selection: model.preference(\.tidyEngine)) {
                    ForEach(TidyEngine.allCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                } label: {
                    Text("Tidy with")
                    Text(model.tidyPrivacyLine)
                }
                Toggle(isOn: model.preference(\.showsTidyBeforeInsert)) {
                    Text("Show the tidy before it goes in")
                    Text("It waits in the pill for Put in or As said.")
                }
            }
        } header: {
            pagePicker
        } footer: {
            if model.preferences.tidiesDictation, let reason = model.tidyUnavailableReason {
                Text(reason)
            } else {
                Text("Over your words in the pill, choose As said, As written or one of your styles. Each app keeps its choice.")
            }
        }
        Section {
            Toggle(isOn: model.preference(\.removesFillerWords)) {
                Text("Remove filler words")
                Text("Takes out um, uh, er and the like.")
            }
            Toggle(isOn: model.preference(\.addsSpaceAfterDictation)) {
                Text("Add a space after")
                Text("So the next words don't run into these.")
            }
            Picker(selection: model.preference(\.dictationSubmit)) {
                ForEach(DictationSubmit.allCases) { submit in
                    Text(submit.displayName).tag(submit)
                }
            } label: {
                Text("Then press")
                Text("Sends a message in apps where Return sends.")
            }
        } header: {
            Text("When your words go in")
        }
    }

    // MARK: Sound

    @ViewBuilder
    private var soundPage: some View {
        Section {
            Picker(selection: model.preference(\.dictationMicrophone)) {
                Text("As in System Settings").tag(String?.none)
                if let chosen = model.preferences.dictationMicrophone,
                   !model.microphones.contains(where: { $0.id == chosen }) {
                    Text("A microphone that isn't connected").tag(String?.some(chosen))
                }
                ForEach(model.microphones) { microphone in
                    Text(microphone.name).tag(String?.some(microphone.id))
                }
            } label: {
                Text("Microphone")
                Text("When it isn't connected, the one in System Settings listens.")
            }
            if model.microphoneAccess != .granted {
                LabeledContent {
                    Button(model.microphoneAccess == .denied ? "Open System Settings" : "Allow") {
                        model.allowMicrophone()
                    }
                } label: {
                    Text("OmanAI can't use the microphone yet")
                    Text("Dictation needs it. What you say is turned into text on this Mac.")
                }
            }
        } header: {
            pagePicker
        }
        Section {
            Toggle(isOn: model.preference(\.playsDictationSounds)) {
                Text("Play a sound when listening starts and stops")
            }
            Toggle(isOn: model.preference(\.mutesAudioWhileDictating)) {
                Text("Mute the Mac while you dictate")
                Text("Music and videos go quiet while you speak.")
            }
        }
    }
}

/// One of the person's own words, with a button that takes it out.
private struct WordToken: View {
    let word: String
    let note: DictationWordNote?
    let remove: () -> Void
    @State private var isHovered = false

    private var heardLine: String? {
        guard let heard = note?.heardAs, !heard.isEmpty else { return nil }
        return "Heard as " + heard.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 5) {
            if note?.learned == true {
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Learned")
            }
            Text(word)
                .help(heardLine ?? "")
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(isHovered ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
            }
            .buttonStyle(.borderless)
            .help("Remove \(word)")
            .accessibilityLabel("Remove \(word)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(Capsule(style: .circular).fill(Color.accentColor.opacity(isHovered ? 0.2 : 0.12)))
        .overlay(Capsule(style: .circular).strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 0.5))
        .onHover { isHovered = $0 }
    }
}

extension SavedDictation {
    /// When it was said and where it went, under the words in the list.
    var detail: String {
        let when = date.formatted(date: .abbreviated, time: .shortened)
        guard let appName else { return when }
        return "\(when) · \(appName)"
    }
}

/// A list of words from another app: one to a line, between commas, or "heard → written".
private struct PasteWordList: View {
    @Bindable var model: SettingsViewModel
    let close: () -> Void
    @State private var text = ""

    private var count: Int { WordListImport.parse(text).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste a List").font(.headline)
            Text("Words one to a line or between commas. To write what a model hears another way, put a line such as cube control \u{2192} kubectl.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text)
                .font(.body.monospaced())
                .frame(minHeight: 180)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6).fill(.background.secondary))
                .accessibilityLabel("Words to add")
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: close)
                    .keyboardShortcut(.cancelAction)
                Button(count == 0 ? "Add" : "Add \(count.formatted())") {
                    model.addWordList(text)
                    close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(count == 0)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
#endif
