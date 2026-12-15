#if os(macOS)
import Foundation
import OmanCore
import SwiftUI

/// Settings › Meetings: what happens when a call starts, where OmanAI asks, when the words are written, and which
/// model answers questions about a meeting.
struct MeetingsSettingsView: View {
    let model: SettingsViewModel

    private static let canRecord = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 14, minorVersion: 4, patchVersion: 0)
    )

    var body: some View {
        SettingsForm {
            Section("Recording") {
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
            }

            Section("Chat") {
                Picker(selection: model.preference(\.meetingChatModel)) {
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
    }

    private var callStartDetail: String {
        switch model.preferences.meetingCallStart {
        case .ask: "A small window in the corner offers to record. It goes away when the call ends."
        case .recordRightAway: "Recording starts by itself and stops when the call ends. A small window says so."
        case .doNothing: "Record from the panel or OmanAI's window when you want to."
        }
    }
}
#endif
