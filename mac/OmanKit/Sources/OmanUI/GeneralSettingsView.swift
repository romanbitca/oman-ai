#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

struct GeneralSettingsView: View {
    let model: SettingsViewModel

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        SettingsForm {
            Section {
                Toggle(isOn: Binding(get: { model.isLaunchAtLogin }, set: { model.setLaunchAtLogin($0) })) {
                    Text("Open at login")
                    Text("Keeps OmanAI ready in your menu bar after a restart.")
                }
                if let error = model.launchAtLoginError {
                    SettingsError(text: error)
                }
                Picker(selection: Binding(get: { model.preferences.appearance }, set: { model.setAppearance($0) })) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                } label: {
                    Text("Theme")
                    Text("Applies to the panel and this window.")
                }
            }

            Section("Panel") {
                Toggle(isOn: model.preference(\.keepsPanelOpen)) {
                    Text("Keep open when I click elsewhere")
                    Text("Starts every panel pinned, so you can copy from other apps.")
                }
                Toggle(isOn: model.preference(\.includesScreenByDefault)) {
                    Text("Include the screen by default")
                    Text("Sends a picture of the window you're writing in with each request.")
                }
                Picker(selection: model.preference(\.proofreadChanges)) {
                    ForEach(ProofreadChanges.allCases) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                } label: {
                    Text("Show what Proofread changed")
                    Text(model.preferences.proofreadChanges.explanation)
                }
                if let error = model.preferencesError {
                    SettingsError(text: error)
                }
            }

            Section("OmanAI's window") {
                HomeLayoutChoice(model: model)
                Picker(selection: model.preference(\.homeTranscripts)) {
                    ForEach(AppPreferences.homeTranscriptChoices, id: \.self) { count in
                        Text("The last \(count)").tag(count)
                    }
                } label: {
                    Text("Dictations shown")
                    Text("The newest first. Show More under them adds as many again.")
                }
            }

            if let sync = model.sync {
                CloudSyncSection(sync: sync)
            }

            if model.offersBackup {
                DataBackupSection(model: model)
            }

            if model.canUpdate {
                Section("Updates") {
                    Toggle(
                        isOn: Binding(
                            get: { model.installsUpdatesAutomatically },
                            set: { model.setInstallsUpdatesAutomatically($0) }
                        )
                    ) {
                        Text("Install updates automatically")
                        Text("Checks GitHub once a day and installs new versions when OmanAI quits.")
                    }
                    LabeledContent("Check for a new version") {
                        Button("Check Now") { model.checkForUpdates() }
                    }
                }
            }

            Section {
                LabeledContent {
                    Button("View on GitHub") {
                        if let url = URL(string: "https://github.com/romanbitca/oman-ai") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                } label: {
                    Text("OmanAI")
                    Text("\(version). Open source, free to use and change under the MIT license.")
                }
                LabeledContent {
                    Button("Quit") { NSApp.terminate(nil) }
                } label: {
                    Text("Quit OmanAI")
                    Text("The menu bar icon goes away until you open the app again.")
                }
            }
        }
    }
}

extension ProofreadChanges {
    fileprivate var explanation: String {
        switch self {
        case .atOnce: "Changed words are marked. Click the count to see what they replaced."
        case .whenAsked: "The result stays plain until you click Show changes."
        }
    }
}
#endif
