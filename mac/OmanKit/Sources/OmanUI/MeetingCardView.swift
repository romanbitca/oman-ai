#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The small window OmanAI shows by itself in a corner of the screen: when a call starts, while a recording it
/// started by itself runs, and when a transcript is ready. At the bottom right it is a card; under the menu bar, a
/// row of capsules hanging from it.
public struct MeetingCardView: View {
    let controller: MeetingsController
    let corner: MeetingCardCorner
    @State private var copied = false

    /// The card's width, and the row's under the menu bar, without the room around them for their shadow.
    public static let cardWidth: CGFloat = 380
    public static let rowWidth: CGFloat = 470
    /// Room around the card or row for its shadow. The window is this much larger on each side.
    public static let margin: CGFloat = 20

    public init(controller: MeetingsController, corner: MeetingCardCorner) {
        self.controller = controller
        self.corner = corner
    }

    public var body: some View {
        Group {
            if let card = controller.card {
                switch corner {
                case .bottomRight: cardLayout(card)
                case .topRight: rowLayout(card)
                }
            }
        }
        .padding(Self.margin)
        .withoutSystemWritingTools()
    }

    // MARK: Layouts

    private func cardLayout(_ card: MeetingCard) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return HStack(alignment: .top, spacing: 12) {
            icon(card, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(title(card))
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2)
                detail(card)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    buttons(card, height: 30)
                }
                .padding(.top, 9)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: Self.cardWidth, alignment: .leading)
        .background(shape.fill(.regularMaterial))
        .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        .clipShape(shape)
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
    }

    private func rowLayout(_ card: MeetingCard) -> some View {
        HStack(spacing: 8) {
            icon(card, size: 26)
                .frame(width: 38, height: 38)
                .background(Circle().fill(.regularMaterial))
            rowText(card)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(Capsule().fill(.regularMaterial))
            Spacer(minLength: 12)
            buttons(card, height: 38)
            if case .offer = card {
                Button {
                    controller.hideCard()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(.regularMaterial))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Not now")
                .accessibilityLabel("Not Now")
            }
        }
        .frame(width: Self.rowWidth)
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
    }

    // MARK: Parts

    @ViewBuilder private func icon(_ card: MeetingCard, size: CGFloat) -> some View {
        switch card {
        case .offer(let call):
            MeetingAppBadge(app: call.app, size: size)
        case .recording:
            Circle()
                .fill(Color.red)
                .frame(width: size * 0.4, height: size * 0.4)
                .frame(width: size, height: size)
        case .ready:
            Image(systemName: "checkmark")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.green))
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: size, height: size)
        }
    }

    private func title(_ card: MeetingCard) -> String {
        switch card {
        case .offer(let call), .recording(let call): call.title ?? call.app.untitledCall
        case .ready: "Transcript ready"
        case .failed: "No transcript"
        }
    }

    @ViewBuilder private func detail(_ card: MeetingCard) -> some View {
        switch card {
        case .offer(let call):
            Text("\(call.app.name) · the call has started")
        case .recording:
            HStack(spacing: 4) {
                Text("Recording")
                if let recording = controller.recording {
                    MeetingElapsed(since: recording.startedAt)
                }
                Text("· it stops when the call ends")
            }
        case .ready(let meeting):
            Text(meeting.title)
        case .failed(let meeting):
            Text(meeting.problem ?? meeting.title)
        }
    }

    /// What the row under the menu bar says, in its capsule.
    @ViewBuilder private func rowText(_ card: MeetingCard) -> some View {
        switch card {
        case .offer(let call):
            Text("\(call.title ?? call.app.untitledCall) has started")
        case .recording:
            HStack(spacing: 8) {
                if let recording = controller.recording {
                    MeetingElapsed(since: recording.startedAt)
                }
                MeetingLevelBars(level: max(controller.levels.you, controller.levels.others), color: .primary)
            }
        case .ready:
            Text("Transcript ready")
        case .failed:
            Text("No transcript")
        }
    }

    @ViewBuilder private func buttons(_ card: MeetingCard, height: CGFloat) -> some View {
        switch card {
        case .offer:
            MeetingCardButton(title: "Record", symbol: "circle.fill", kind: .prominent, height: height) {
                controller.record()
            }
            if corner == .bottomRight {
                MeetingCardButton(title: "Not Now", kind: .plain, height: height) { controller.hideCard() }
            }
        case .recording:
            if let id = controller.recording?.id {
                MeetingCardButton(title: "Open", kind: .plain, height: height) { controller.open(id) }
            }
            MeetingCardButton(title: "Stop", symbol: "stop.fill", kind: .destructive, height: height) {
                controller.stopRecording()
            }
        case .ready(let meeting):
            MeetingCardButton(title: "Open", kind: .plain, height: height) { controller.open(meeting.id) }
            MeetingCardButton(
                title: copied ? "Copied" : "Copy", symbol: copied ? "checkmark" : "doc.on.doc", kind: .prominent,
                height: height
            ) {
                copy(meeting)
            }
        case .failed(let meeting):
            MeetingCardButton(title: "Open", kind: .plain, height: height) { controller.open(meeting.id) }
            MeetingCardButton(title: "Close", kind: .plain, height: height) { controller.hideCard() }
        }
    }

    /// Copies the transcript, says so, and puts the card away a moment later.
    private func copy(_ meeting: Meeting) {
        guard controller.copyTranscript(of: meeting) else { return }
        copied = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
            controller.hideCard()
        }
    }
}

/// A button on the card: blue, red, or plain white, as a capsule.
private struct MeetingCardButton: View {
    enum Kind { case prominent, destructive, plain }

    let title: String
    var symbol: String?
    let kind: Kind
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 9, weight: .bold))
                }
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(kind == .plain ? Color.primary : Color.white)
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(Capsule().fill(fill))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(kind == .plain ? 0.12 : 0), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var fill: Color {
        switch kind {
        case .prominent: HomePalette.accent
        case .destructive: Color.red
        case .plain: Color(nsColor: .controlBackgroundColor)
        }
    }
}
#endif
