#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The four looks of a recording in the menu bar side by side, each drawn small over a desktop at the menu bar's own
/// size, to choose from. The chosen one has a ring, as with the window's layouts.
struct MeetingRecordingLookChoice: View {
    let model: SettingsViewModel

    /// With the meeting item off, the sign is on OmanAI's icon, with the icon's wave for the dot.
    private var onIcon: Bool { model.preferences.meetingMenuBar == .off }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("While recording")
                Text(onIcon ? "Shown on OmanAI's icon while Next meeting in the menu bar is off." : "Shown beside OmanAI's icon.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 12) {
                ForEach(MeetingRecordingLook.allCases) { look in
                    let isChosen = model.preferences.meetingRecordingLook == look
                    Button {
                        model.setMeetingRecordingLook(look)
                    } label: {
                        VStack(spacing: 6) {
                            MeetingRecordingLookPicture(look: look, onIcon: onIcon)
                                .frame(height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(.quaternary, lineWidth: 1)
                                }
                                // Outside the picture, so choosing doesn't shrink it.
                                .padding(3)
                                .overlay {
                                    if isChosen {
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .strokeBorder(Color.accentColor, lineWidth: 2.5)
                                    }
                                }
                            Text(look.displayName)
                                .fontWeight(isChosen ? .semibold : .regular)
                                .foregroundStyle(isChosen ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(look.displayName)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// The top right of a desktop: the menu bar with the recording's sign, drawn as the menu bar draws it, and OmanAI's
/// icon. The sign takes the icon's place when it is on the icon.
private struct MeetingRecordingLookPicture: View {
    let look: MeetingRecordingLook
    let onIcon: Bool

    /// The recording's time in the pictures.
    private static let clock = MeetingFormat.clock(12 * 60 + 48)

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.36, green: 0.42, blue: 0.62), Color(red: 0.86, green: 0.55, blue: 0.42)],
                startPoint: .top,
                endPoint: .bottom
            )
            HStack(spacing: 7) {
                Spacer(minLength: 0)
                if let sign = MeetingRecordingSign.image(clock: Self.clock, look: look, onIcon: onIcon) {
                    Image(nsImage: sign)
                }
                if !onIcon || look == .off {
                    DictationWave(amplitude: 1)
                        .stroke(.white, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                        .frame(width: 16, height: 16)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(.white.opacity(0.16))
        }
        .accessibilityHidden(true)
    }
}
#endif
