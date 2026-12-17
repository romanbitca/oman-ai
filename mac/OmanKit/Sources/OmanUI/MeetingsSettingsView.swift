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
            Picker(selection: model.preference(\.meetingText)) {
                ForEach(MeetingTextTiming.allCases) { timing in
                    Text(timing.displayName).tag(timing)
                }
            } label: {
                Text("Transcribe")
                Text(
                    "Live shows the text during the call and uses more of the Mac's power. The sound is deleted "
                        + "once the text is saved."
                )
            }
            if let error = model.preferencesError {
                SettingsError(text: error)
            }
        } header: {
            partPicker
        }

        Section("Screen pictures") {
            Picker(selection: model.preference(\.meetingPictures)) {
                ForEach(MeetingPictureTiming.allCases) { timing in
                    Text(timing.displayName).tag(timing)
                }
            } label: {
                Text("Screen pictures")
                Text(
                    "Pictures of the call's window while something with text is on it, such as slides. With the "
                        + "browser extension, in Google Meet only while a screen is shared; when you share a window "
                        + "or tab in Meet or Teams, that window or tab, never your whole screen. Their text is read "
                        + "on this Mac, and chat and Claude Code can use it."
                )
            }
            Picker(selection: model.preference(\.meetingPictureKeeping)) {
                ForEach(MeetingPictureKeeping.allCases) { keeping in
                    Text(keeping.displayName).tag(keeping)
                }
            } label: {
                Text("Keep pictures")
                Text("Older pictures are deleted and their text stays. Pictures never leave this Mac.")
            }
            .disabled(model.preferences.meetingPictures == .off)
            if model.preferences.meetingPictures != .off, !model.isScreenCaptureGranted {
                LabeledContent {
                    Button("Allow…") { model.requestScreenCapture() }
                } label: {
                    Text("Screen Recording")
                    Text("Pictures need Screen Recording, which the Screen chip also uses.")
                }
            }
        }

        Section {
            if !Self.canRecord {
                SettingsError(text: "Recording meetings needs macOS 14.4 or later.")
            }
            Text(
                "OmanAI notices calls in Google Meet and Microsoft Teams in the browser, and in the Zoom, Teams, "
                    + "Slack, FaceTime and Webex apps. Parakeet writes what was said on this Mac, in English: a "
                    + "465 MB download for the first meeting. The first recording asks macOS to let OmanAI record "
                    + "the call's sound. Only the text is kept."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var callStartDetail: String {
        switch model.preferences.meetingCallStart {
        case .ask: "A small window in the corner offers to record. It goes away when the call ends."
        case .recordRightAway: "Recording starts by itself and stops when the call ends. A small window says so."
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
        }

        Section("Who is speaking") {
            ChromeExtensionRow()
        }
    }

    private var menuBarDetail: String {
        switch model.preferences.meetingMenuBar {
        case .titleAndTime, .timeOnly:
            "An item beside OmanAI's icon says when your next call today starts, from Google Calendar, and how long a "
                + "recording has run. Click it for today's calls and Record."
        case .off:
            "No item beside OmanAI's icon. While a meeting is recorded, OmanAI's icon shows for how long."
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
                Text(
                    "Answers questions about one meeting from its transcript, through your Anthropic API key. "
                        + "A question about an hour-long meeting costs about a fifth of a cent on Haiku."
                )
            }
            if let error = model.preferencesError {
                SettingsError(text: error)
            }
        } header: {
            VStack(alignment: .leading, spacing: 10) {
                partPicker
                Text("Chat")
            }
        }

        Section("Export") {
            Picker(selection: Binding(
                get: { model.preferences.meetingExport },
                set: { scope in model.setMeetingExport { $0.meetingExport = scope } }
            )) {
                ForEach(MeetingExportScope.allCases) { scope in
                    Text(scope.displayName).tag(scope)
                }
            } label: {
                Text("Export transcripts")
                Text(
                    "Each transcript is written as a Markdown file once it's ready, without its chat. A folder of "
                        + "OmanAI's becomes a folder there. To have them in Google Drive, choose the folder Google "
                        + "Drive keeps on this Mac."
                )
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
        }

        Section("Claude Code access") {
            Toggle(isOn: model.preference(\.meetingClaudeAccess)) {
                Text("Let Claude Code read meetings")
                Text(
                    "Claude Code can list, search and read your transcripts, to summarize them or answer about "
                        + "them. It can't change or delete anything, and nothing leaves this Mac but what Claude Code "
                        + "sends to Claude."
                )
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
