#if os(macOS)
import AppKit
import Foundation
import OmanCore
import SwiftUI

/// Settings › Meetings, in three parts: Recording, for what happens when a call starts and the screen pictures;
/// Calendar & Names, for what names a meeting and its speakers; Transcripts, for what reads a finished transcript.
struct MeetingsSettingsView: View {
    @Bindable var model: SettingsViewModel

    private static let canRecord = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 14, minorVersion: 4, patchVersion: 0)
    )

    var body: some View {
        SettingsForm {
            switch model.meetingsPart {
            case .recording: recordingPart
            case .names: namesPart
            case .transcripts: transcriptsPart
            }
        }
    }

    /// The parts of the page, above the first section of each.
    private var partPicker: some View {
        SettingsPartPicker(selection: $model.meetingsPart)
    }

    // MARK: Recording

    @ViewBuilder
    private var recordingPart: some View {
        Section {
            Picker(selection: model.preference(\.meetingCallStart)) {
                ForEach(MeetingCallStart.allCases) { choice in
                    Text(choice.displayName).tag(choice)
                }
            } label: {
                Text("When a call starts")
                Text(callStartDetail)
            }
            Picker(selection: model.preference(\.meetingCardCorner)) {
                ForEach(MeetingCardCorner.allCases) { corner in
                    Text(corner.displayName).tag(corner)
                }
            } label: {
                Text("Where to ask")
                Text("Top Right is under the menu bar, where the panel opens.")
            }
            .disabled(model.preferences.meetingCallStart == .doNothing)
            Picker(selection: model.preference(\.meetingAutoStop)) {
                ForEach(MeetingAutoStop.allCases) { choice in
                    Text(choice.displayName).tag(choice)
                }
            } label: {
                Text("Stop when the call ends")
                Text(autoStopDetail)
            }
            Picker(selection: model.preference(\.meetingText)) {
                ForEach(MeetingTextTiming.allCases) { timing in
                    Text(timing.displayName).tag(timing)
                }
            } label: {
                Text("Transcribe")
                Text("Live shows the text during the call and uses more power.")
            }
            if !Self.canRecord {
                SettingsError(text: "Recording meetings needs macOS 14.4 or later.")
            }
            if let error = model.preferencesError {
                SettingsError(text: error)
            }
        } header: {
            partPicker
        } footer: {
            Text(
                "Works in Google Meet and Teams in the browser, and in the Zoom, Teams, Slack, FaceTime and Webex "
                    + "apps. Parakeet writes the text on this Mac, in English, after a 465 MB download. The sound is "
                    + "deleted once its text is saved."
            )
        }

        Section {
            MeetingRecordingLookChoice(model: model)
        } header: {
            Text("Menu bar")
        }

        Section {
            Picker(selection: model.preference(\.meetingPictures)) {
                ForEach(MeetingPictureTiming.allCases) { timing in
                    Text(timing.displayName).tag(timing)
                }
            } label: {
                Text("Take pictures")
                Text("Slides and shared screens, read as text on this Mac.")
            }
            Picker(selection: model.preference(\.meetingPictureKeeping)) {
                ForEach(MeetingPictureKeeping.allCases) { keeping in
                    Text(keeping.displayName).tag(keeping)
                }
            } label: {
                Text("Keep pictures")
                Text("Older pictures are deleted. Their text stays.")
            }
            .disabled(model.preferences.meetingPictures == .off)
            if model.preferences.meetingPictures != .off, !model.isScreenCaptureGranted {
                LabeledContent {
                    Button("Allow…") { model.requestScreenCapture() }
                } label: {
                    Text("Screen Recording")
                    Text("Pictures need it, as the Screen chip does.")
                }
            }
        } header: {
            Text("Screen pictures")
        } footer: {
            Text(
                "Pictures never leave this Mac, but chat can send their text to Claude. When you share in Meet or "
                    + "Teams, what you share is pictured, your whole screen too."
            )
        }
    }

    private var autoStopDetail: String {
        switch model.preferences.meetingAutoStop {
        case .never: "Stop it from the menu bar, the panel or OmanAI's window."
        case .after10Seconds, .after30Seconds, .after1Minute: "Once the call's app stops using the microphone."
        }
    }

    private var callStartDetail: String {
        switch model.preferences.meetingCallStart {
        case .ask: "A small window in the corner offers to record."
        case .recordRightAway: "Recording starts by itself. A browser call OmanAI can't name is offered first."
        case .doNothing: "Record from the panel or OmanAI's window when you want to."
        }
    }

    // MARK: Calendar & Names

    @ViewBuilder
    private var namesPart: some View {
        Section {
            if let calendar = model.meetingCalendar {
                MeetingCalendarRows(model: model, calendar: calendar)
            }
            Picker(selection: Binding(
                get: { model.preferences.meetingMenuBar },
                set: { model.setMeetingMenuBar($0) }
            )) {
                ForEach(MeetingMenuBarDisplay.allCases) { display in
                    Text(display.displayName).tag(display)
                }
            } label: {
                Text("Next meeting in the menu bar")
                Text(menuBarDetail)
            }
            if let error = model.preferencesError {
                SettingsError(text: error)
            }
        } header: {
            partPicker
        } footer: {
            if model.meetingCalendar != nil {
                Text("Meeting names, guests and Coming Up come from your calendar.")
            }
        }

        ChromeExtensionSection()
    }

    private var menuBarDetail: String {
        switch (model.preferences.meetingMenuBar, model.preferences.meetingRecordingLook) {
        case (.titleAndTime, _), (.timeOnly, _): "Beside OmanAI's icon: when your next call today starts."
        case (.off, .off): "Nothing shows beside OmanAI's icon."
        case (.off, .dotOnly): "While a meeting is recorded, OmanAI's icon turns red."
        case (.off, .dotAndTime), (.off, .timeOnly): "While a meeting is recorded, OmanAI's icon shows for how long."
        }
    }

    // MARK: Transcripts

    @ViewBuilder
    private var transcriptsPart: some View {
        Section {
            Picker(selection: Binding(
                get: { model.preferences.meetingChatModel },
                set: { model.setMeetingChatModel($0) }
            )) {
                ForEach(MeetingChat.models) { choice in
                    Text(choice.displayName).tag(choice)
                }
            } label: {
                Text("Chat model")
                Text("Answers questions about one meeting, through your API key.")
            }
            if let error = model.preferencesError {
                SettingsError(text: error)
            }
        } header: {
            VStack(alignment: .leading, spacing: 10) {
                partPicker
                Text("Chat")
            }
        } footer: {
            Text("A question about an hour-long meeting costs about a fifth of a cent on Haiku.")
        }

        Section {
            Picker(selection: Binding(
                get: { model.preferences.meetingExport },
                set: { scope in model.setMeetingExport { $0.meetingExport = scope } }
            )) {
                ForEach(MeetingExportScope.allCases) { scope in
                    Text(scope.displayName).tag(scope)
                }
            } label: {
                Text("Export transcripts")
                Text("A Markdown file for each transcript, once it's ready.")
            }
            if model.preferences.meetingExport != .off {
                LabeledContent("Folder") {
                    HStack(spacing: 8) {
                        Text(exportFolderName)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(model.preferences.meetingExportFolder ?? "")
                        Button("Choose…") { chooseExportFolder() }
                    }
                }
                if model.meetingExportFolderIsMissing {
                    SettingsError(text: "The folder isn't there now. The files are written once it's back.")
                }
            }
            if model.preferences.meetingExport == .chosenFolders {
                let folders = model.meetingFolders()
                if folders.isEmpty {
                    Text("Make a folder on the Meetings page first.")
                        .foregroundStyle(.secondary)
                }
                ForEach(folders) { folder in
                    Toggle(folder.name, isOn: Binding(
                        get: { model.exportsMeetingFolder(folder.id) },
                        set: { model.setExportsMeetingFolder(folder.id, $0) }
                    ))
                }
            }
        } header: {
            Text("Export")
        } footer: {
            if model.preferences.meetingExport != .off {
                Text("For Google Drive, choose the folder Google Drive keeps on this Mac.")
            }
        }

        Section {
            Toggle(isOn: model.preference(\.meetingSuggestsFolders)) {
                Text("Suggest folders")
                Text("For a meeting in no folder: the folder its calendar series, people or name points to, or a "
                    + "new one for a repeating meeting or a project.")
            }
        } header: {
            Text("Folders")
        } footer: {
            Text("Worked out on this Mac. Nothing moves until you say so.")
        }

        Section {
            Toggle(isOn: model.preference(\.meetingClaudeAccess)) {
                Text("Let Claude Code read meetings")
                Text("It can list, search and read transcripts. It can't change anything.")
            }
            if model.preferences.meetingClaudeAccess {
                LabeledContent("Add it to Claude Code") {
                    HStack(spacing: 8) {
                        Text(Self.setupLine)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Button(copiedSetup ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Self.setupLine, forType: .string)
                            copiedSetup = true
                        }
                        .task(id: copiedSetup) {
                            // Copied shows for two seconds, as elsewhere in OmanAI.
                            guard copiedSetup else { return }
                            try? await Task.sleep(for: .seconds(2))
                            guard !Task.isCancelled else { return }
                            copiedSetup = false
                        }
                    }
                }
            }
        } header: {
            Text("Claude Code access")
        } footer: {
            Text("Nothing leaves this Mac but what Claude Code sends to Claude.")
        }
    }

    @State private var copiedSetup = false

    /// The command that adds OmanAI's helper to Claude Code, for wherever this copy of OmanAI is. User scope makes it
    /// part of every project: without it, Claude Code keeps it for the folder the command was run in.
    static var setupLine: String {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/omanai-mcp").path
        let quoted = helper.contains(" ") ? "\"\(helper)\"" : helper
        return "claude mcp add --scope user omanai -- \(quoted)"
    }

    private var exportFolderName: String {
        guard let path = model.preferences.meetingExportFolder else { return "None chosen" }
        return FileManager.default.displayName(atPath: path)
    }

    private func chooseExportFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose the folder OmanAI writes the meeting transcripts into."
        if let path = model.preferences.meetingExportFolder {
            panel.directoryURL = URL(fileURLWithPath: path, isDirectory: true)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.setMeetingExport { $0.meetingExportFolder = url.path }
    }
}
#endif
