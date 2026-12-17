#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The meeting being recorded: how loud each side is, and with Live text on, what was said so far.
struct MeetingRecordingPage: View {
    @Bindable var model: HomeViewModel
    let meeting: Meeting
    let recording: MeetingsController.Recording
    let layout: HomeLayout
    @Binding var naming: MeetingNaming?

    private static let end = "live-end"

    private var controller: MeetingsController? { model.meetingsController }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    MeetingPageBar(model: model, layout: layout) {
                        if recording.isLive {
                            let isCopied = model.copiedID == meeting.id
                            Button {
                                model.copyLiveText()
                            } label: {
                                Label(isCopied ? "Copied" : "Copy", systemImage: isCopied ? "checkmark" : "doc.on.doc")
                                    .labelStyle(.titleAndIcon)
                            }
                            .buttonStyle(.bordered)
                            .disabled(recording.liveTurns.isEmpty)
                            .help("Copies what was said so far")
                        }
                        MeetingMoreMenu(model: model, meeting: meeting, naming: $naming)
                        Button {
                            model.stopRecording()
                        } label: {
                            Label("Stop", systemImage: "stop.fill").labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .help("Stops recording and writes the transcript")
                    }
                    .overlay {
                        MeetingRecordingClock(startedAt: recording.startedAt)
                    }
                    .padding(.bottom, 14)
                    MeetingHeading(model: model, meeting: meeting, detail: detail) {
                        if recording.isLive {
                            MeetingLevelLabel(title: "You", controller: controller, side: \.you)
                            MeetingLevelLabel(title: "Others", controller: controller, side: \.others)
                        }
                    }
                    .padding(.bottom, 18)
                    MeetingPeopleLine(model: model, meetingID: meeting.id)
                    if recording.isLive {
                        liveText
                    } else {
                        recordingCard
                    }
                    footer
                    Color.clear.frame(height: 1).id(Self.end)
                }
                .padding(.horizontal, HomeMetrics.sideMargin)
                .padding(.top, 6)
                .padding(.bottom, 24)
                .frame(maxWidth: HomeMetrics.maxContentWidth)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: recording.liveTurns.count) {
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.end, anchor: .bottom) }
            }
        }
    }

    /// "Today, 16:00 · Google Meet"
    private var detail: String {
        var text = HomeFormat.day(meeting.startedAt, now: Date(), calendar: .current) + ", "
            + meeting.startedAt.formatted(date: .omitted, time: .shortened)
        if recording.app != .mac { text += " · " + recording.app.name }
        return text
    }

    private var callTitle: String {
        recording.app == .mac ? "Everything the Mac plays" : "The call's sound, from \(recording.app.name)"
    }

    private var recordingCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("The transcript comes when the call ends")
                .font(.system(size: 17, weight: .semibold))
                .padding(.bottom, 6)
            Text(
                "While the call runs, OmanAI only records, so the call keeps the Mac's power. Only the text is "
                    + "kept: the sound is deleted once it is written."
            )
            .font(.system(size: 13.5))
            .foregroundStyle(HomePalette.dim)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 10)
            source(symbol: "mic", title: "Your mic", side: \.you)
            Rectangle().fill(HomePalette.line).frame(height: 1)
            source(symbol: "person.2", title: callTitle, side: \.others)
            if let problem = controller?.recordingProblem {
                Rectangle().fill(HomePalette.line).frame(height: 1)
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 13))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .meetingSheet()
    }

    private func source(symbol: String, title: String, side: KeyPath<MeetingLevels, Float>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(HomePalette.accent)
                .frame(width: 22)
            Text(title).font(.system(size: 14))
            Spacer(minLength: 8)
            MeetingLiveLevelBars(controller: controller, side: side)
        }
        .padding(.vertical, 12)
    }

    private var liveText: some View {
        let turns = recording.liveTurns
        let timeWidth = MeetingTurnRow.timeWidth(upTo: turns.last?.start ?? 0)
        return LazyVStack(alignment: .leading, spacing: 0) {
            if turns.isEmpty {
                Text(liveWaitText)
                    .foregroundStyle(HomePalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 16)
            }
            ForEach(Array(turns.enumerated()), id: \.offset) { index, turn in
                let shown = HomeViewModel.ShownTurn(id: index, turn: turn)
                MeetingTurnRow(
                    shown: shown,
                    timeWidth: timeWidth,
                    isCopied: model.copiedTurn == index,
                    copy: { model.copyTurn(shown) }
                )
                .equatable()
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .meetingSheet()
    }

    private var liveWaitText: String {
        if let progress = controller?.modelDownload {
            return "Live text starts once the speech model is downloaded: \(Int(progress * 100))%."
        }
        return "What is said shows here every few seconds. The whole transcript is written again when the call ends."
    }

    @ViewBuilder private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let progress = controller?.modelDownload, !recording.isLive {
                MeetingDownloadNote(progress: progress)
            }
            if !recording.isLive {
                HStack(spacing: 4) {
                    Text("Live text is off. It's in Settings › Meetings › Recording › Transcribe.")
                    Button("Open Settings") { model.openMeetingSettings(.recording) }
                        .buttonStyle(.link)
                }
                .font(.system(size: 12.5))
                .foregroundStyle(HomePalette.soft)
            }
        }
        .padding(.top, 12)
        .padding(.leading, 6)
    }
}

/// How loud one side of a recording is, as five bars.
struct MeetingLevelBars: View {
    let level: Float
    var color: Color = HomePalette.accent
    var barWidth: CGFloat = 3.5
    var spacing: CGFloat = 2.5
    /// How tall the middle bar grows at full loudness.
    var height: CGFloat = 18

    private static let shape: [CGFloat] = [0.45, 0.75, 1, 0.75, 0.45]

    var body: some View {
        let loudness = CGFloat(min(max(level, 0), 1))
        HStack(alignment: .center, spacing: spacing) {
            ForEach(Self.shape.indices, id: \.self) { index in
                Capsule()
                    .fill(color)
                    .frame(width: barWidth, height: 4 + (height - 4) * Self.shape[index] * loudness)
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.15), value: level)
        .accessibilityHidden(true)
    }
}

/// One side's bars, read from the recording: only they are drawn again as the levels change, every 150 ms, not
/// the page or card around them.
struct MeetingLiveLevelBars: View {
    let controller: MeetingsController?
    let side: KeyPath<MeetingLevels, Float>
    var color: Color = HomePalette.accent
    var barWidth: CGFloat = 3.5
    var spacing: CGFloat = 2.5
    var height: CGFloat = 18

    var body: some View {
        MeetingLevelBars(
            level: controller?.levels[keyPath: side] ?? 0, color: color, barWidth: barWidth, spacing: spacing,
            height: height
        )
    }
}

extension MeetingLevels {
    /// The louder side, for one set of bars.
    var louder: Float { max(you, others) }
}

/// "You" or "Others" with how loud they are, beside a recording's name with Live text on.
private struct MeetingLevelLabel: View {
    let title: String
    let controller: MeetingsController?
    let side: KeyPath<MeetingLevels, Float>

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 13)).foregroundStyle(HomePalette.dim)
            MeetingLiveLevelBars(controller: controller, side: side)
        }
    }
}

/// "● Recording 12:48", over the recording's page.
private struct MeetingRecordingClock: View {
    let startedAt: Date

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Color.red).frame(width: 8, height: 8)
            Text("Recording")
            MeetingElapsed(since: startedAt)
        }
        .font(.system(size: 13.5, weight: .semibold))
        .accessibilityElement(children: .combine)
    }
}

/// How long since a recording started, ticking each second: "12:48".
struct MeetingElapsed: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { context in
            Text(MeetingFormat.clock(context.date.timeIntervalSince(since)))
                .monospacedDigit()
        }
    }
}
#endif
