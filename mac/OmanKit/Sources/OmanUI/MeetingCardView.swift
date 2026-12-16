#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The one line OmanAI shows by itself in a corner of the screen, at the bottom right or under the menu bar: when a
/// call starts, while the call is recorded, and when its transcript is written.
public struct MeetingCardView: View {
    let controller: MeetingsController
    /// Called when the line changes size while it shows, as when a recording passes an hour, so its window can follow.
    let onResize: () -> Void
    @State private var copied = false

    /// Room around the line for the rim of its glass and its buttons' shadows. The window is this much larger on
    /// each side.
    public static let margin: CGFloat = 20
    static let height: CGFloat = 44
    static let control: CGFloat = 32
    /// A call's name longer than this is cut short.
    static let titleWidth: CGFloat = 240
    static let recordingRed = Color(red: 0.898, green: 0.204, blue: 0.169)
    static let stopRed = Color(red: 0.827, green: 0.153, blue: 0.208)
    static let readyGreen = Color(red: 0.122, green: 0.541, blue: 0.259)

    public init(controller: MeetingsController, onResize: @escaping () -> Void = {}) {
        self.controller = controller
        self.onResize = onResize
    }

    public var body: some View {
        Group {
            if let card = controller.card {
                line(card)
                    // At its own size whatever its window's, so the window learns when the line grows or shrinks.
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in onResize() }
            }
        }
        .padding(Self.margin)
        .withoutSystemWritingTools()
    }

    private func line(_ card: MeetingCard) -> some View {
        HStack(spacing: 8) {
            lead(card)
            buttons(card)
        }
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .frame(height: Self.height)
        // Glass gives the window nothing a click can land on, so without this a click on the words would reach the
        // call behind.
        .background(Capsule().fill(Color.white.opacity(0.02)))
        .liquidGlass(in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name(card))
    }

    // MARK: Parts

    /// The icon and the words. Once there is a meeting, a click on them opens it, as the card's Open did.
    @ViewBuilder private func lead(_ card: MeetingCard) -> some View {
        if let id = meetingID(card) {
            Button {
                controller.open(id)
            } label: {
                words(card)
            }
            .buttonStyle(.plain)
            .help(openHelp(card))
        } else {
            words(card)
        }
    }

    private func words(_ card: MeetingCard) -> some View {
        HStack(spacing: 8) {
            icon(card)
            text(card)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
                .frame(maxWidth: Self.titleWidth)
            if case .recording = card {
                MeetingLevelBars(
                    level: max(controller.levels.you, controller.levels.others), color: .primary, barWidth: 2.5,
                    spacing: 2, height: 14
                )
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private func icon(_ card: MeetingCard) -> some View {
        switch card {
        case .offer(let call):
            MeetingAppBadge(app: call.app, size: 24)
        case .recording:
            Circle()
                .fill(Self.recordingRed)
                .frame(width: 10, height: 10)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
        case .ready:
            MeetingLineIcon(kind: .check, size: 12, weight: 2.2)
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Self.readyGreen))
                .accessibilityHidden(true)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func text(_ card: MeetingCard) -> some View {
        switch card {
        case .offer(let call):
            Text(call.title ?? call.app.untitledCall)
        case .recording:
            if let since = controller.recording?.startedAt {
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Text("Recording \(MeetingFormat.clock(context.date.timeIntervalSince(since)))")
                        .monospacedDigit()
                }
            } else {
                Text("Recording")
            }
        case .ready:
            Text("Transcript ready")
        case .failed:
            Text("No transcript")
        }
    }

    @ViewBuilder private func buttons(_ card: MeetingCard) -> some View {
        switch card {
        case .offer:
            MeetingLineButton(title: "Record", fill: HomePalette.accent) {
                Circle().fill(Color.white).frame(width: 8, height: 8)
            } action: {
                controller.record()
            }
            MeetingLineRoundButton(name: "Not Now") { controller.hideCard() }
        case .recording:
            MeetingLineButton(title: "Stop", fill: Self.stopRed) {
                RoundedRectangle(cornerRadius: 1.425)
                    .fill(Color.white)
                    .frame(width: 5.85, height: 5.85)
                    .frame(width: 12, height: 12)
            } action: {
                controller.stopRecording()
            }
        case .ready(let meeting):
            MeetingLineButton(title: "Copy", done: copied ? "Copied" : nil, fill: HomePalette.accent) {
                MeetingLineIcon(kind: .copy, size: 13, weight: 1.6)
            } action: {
                copy(meeting)
            }
            .help("Copies the transcript with its times")
            MeetingLineRoundButton(name: "Close") { controller.hideCard() }
        case .failed:
            MeetingLineRoundButton(name: "Close") { controller.hideCard() }
        }
    }

    /// The meeting a click on the words opens: none before the call is recorded.
    private func meetingID(_ card: MeetingCard) -> UUID? {
        switch card {
        case .offer: nil
        case .recording: controller.recording?.id
        case .ready(let meeting), .failed(let meeting): meeting.id
        }
    }

    private func openHelp(_ card: MeetingCard) -> String {
        if case .failed(let meeting) = card, let problem = meeting.problem {
            return "\(problem) Click to open the meeting."
        }
        return "Click to open the meeting."
    }

    /// What VoiceOver calls the line.
    private func name(_ card: MeetingCard) -> String {
        switch card {
        case .offer: "Record this call?"
        case .recording: "Recording"
        case .ready: "Transcript ready"
        case .failed: "No transcript"
        }
    }

    /// Copies the transcript, says so, and puts the line away a moment later.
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

/// Record, Stop or Copy: a blue or red capsule with white words, lit along its top edge.
private struct MeetingLineButton<Icon: View>: View {
    let title: String
    /// Said for a moment in place of the icon and the title, in their room, so the line doesn't move: Copied.
    var done: String?
    let fill: Color
    @ViewBuilder let icon: Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                HStack(spacing: 6) {
                    icon
                    Text(title)
                }
                .opacity(done == nil ? 1 : 0)
                if let done {
                    Text(done)
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .frame(height: MeetingCardView.control)
            .background { surface }
            .contentShape(Capsule())
        }
        .buttonStyle(LiquidPressStyle())
        .accessibilityLabel(done ?? title)
    }

    private var surface: some View {
        Capsule()
            .fill(fill)
            .overlay {
                Capsule().fill(
                    LinearGradient(
                        colors: [.white.opacity(0.1), .white.opacity(0)], startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.6)
                    )
                )
            }
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.34), .white.opacity(0)], startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.3)
                    ),
                    lineWidth: 1
                )
            }
            .overlay { Capsule().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.1), radius: 1, y: 1)
            .shadow(color: .black.opacity(0.12), radius: 7, y: 5)
    }
}

/// Not Now or Close: a round flat patch on the line's glass, since glass isn't meant to sit on glass.
private struct MeetingLineRoundButton: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MeetingLineIcon(kind: .close, size: 13, weight: 1.7)
                .foregroundStyle(.primary)
                .frame(width: MeetingCardView.control, height: MeetingCardView.control)
                .background(Circle().fill(Color.primary.opacity(0.06)))
                .contentShape(Circle())
        }
        .buttonStyle(LiquidPressStyle())
        .help(name)
        .accessibilityLabel(name)
    }
}

/// One of the line's icons, drawn as on the board: strokes on a 16-point grid, scaled to its size.
private struct MeetingLineIcon: View {
    let kind: MeetingLineGlyph.Kind
    let size: CGFloat
    /// The stroke's width on the 16-point grid.
    let weight: CGFloat

    var body: some View {
        MeetingLineGlyph(kind: kind)
            .stroke(style: StrokeStyle(lineWidth: weight * size / 16, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct MeetingLineGlyph: Shape {
    enum Kind { case close, check, copy }
    let kind: Kind

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 16
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
        }
        var path = Path()
        switch kind {
        case .close:
            path.move(to: point(4.3, 4.3))
            path.addLine(to: point(11.7, 11.7))
            path.move(to: point(11.7, 4.3))
            path.addLine(to: point(4.3, 11.7))
        case .check:
            path.move(to: point(3, 8.6))
            path.addLine(to: point(6.1, 11.7))
            path.addLine(to: point(13, 4.6))
        case .copy:
            // The sheet in front, then what shows of the one behind it.
            path.addRoundedRect(
                in: CGRect(origin: point(5.4, 5.4), size: CGSize(width: 8.2 * scale, height: 8.2 * scale)),
                cornerSize: CGSize(width: 2 * scale, height: 2 * scale)
            )
            path.move(to: point(10.6, 5.2))
            path.addLine(to: point(10.6, 4.2))
            path.addArc(tangent1End: point(10.6, 2.4), tangent2End: point(8.8, 2.4), radius: 1.8 * scale)
            path.addLine(to: point(4.2, 2.4))
            path.addArc(tangent1End: point(2.4, 2.4), tangent2End: point(2.4, 4.2), radius: 1.8 * scale)
            path.addLine(to: point(2.4, 8.8))
            path.addArc(tangent1End: point(2.4, 10.6), tangent2End: point(4.2, 10.6), radius: 1.8 * scale)
            path.addLine(to: point(5.2, 10.6))
        }
        return path
    }
}
#endif
