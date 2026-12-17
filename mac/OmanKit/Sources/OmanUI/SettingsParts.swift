import SwiftUI

/// A page of Settings in parts, with a control at its top that shows one part at a time.
protocol SettingsPart: CaseIterable, Hashable, Identifiable where AllCases == [Self] {
    /// On the part's segment of the control.
    var title: String { get }
}

/// The parts of the Dictation page in Settings.
enum DictationPage: String, CaseIterable, Identifiable, SettingsPart {
    case model, look, words, tidy, sound

    var id: String { rawValue }

    var title: String {
        switch self {
        case .model: "Model"
        case .look: "Look"
        case .words: "Words"
        case .tidy: "Tidy"
        case .sound: "Sound"
        }
    }
}

/// The parts of the Meetings page in Settings, chosen with the same control as Dictation's.
public enum MeetingSettingsPart: String, CaseIterable, Identifiable, Sendable, SettingsPart {
    /// When a call starts, where OmanAI asks, when the words are written, and the screen pictures.
    case recording
    /// Google Calendar, the next meeting in the menu bar, and the browser extension that names the speakers.
    case names
    /// The chat, the export to files, and Claude Code.
    case transcripts

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .recording: "Recording"
        case .names: "Calendar & Names"
        case .transcripts: "Transcripts"
        }
    }
}

/// The control over the first section of a page in parts: one segment for each part.
struct SettingsPartPicker<Part: SettingsPart>: View {
    @Binding var selection: Part

    var body: some View {
        Picker("Show", selection: $selection) {
            ForEach(Part.allCases) { part in
                Text(part.title).tag(part)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: .infinity)
        .padding(.bottom, 6)
    }
}
