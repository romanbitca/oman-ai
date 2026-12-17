#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The Meetings page of OmanAI's window: the meetings kept, one of them open, or the one being recorded.
struct MeetingsPage: View {
    @Bindable var model: HomeViewModel
    let layout: HomeLayout
    @State private var naming: MeetingNaming?

    var body: some View {
        Group {
            if let meeting = model.openMeeting {
                if let recording = model.openRecording {
                    MeetingRecordingPage(model: model, meeting: meeting, recording: recording, layout: layout, naming: $naming)
                } else {
                    MeetingPage(model: model, meeting: meeting, layout: layout, naming: $naming)
                }
            } else {
                MeetingsList(model: model, layout: layout, naming: $naming)
            }
        }
        .foregroundStyle(HomePalette.ink)
        .background(HomePalette.page)
        .meetingNaming($naming, model: model)
        .onReceive(NotificationCenter.default.publisher(for: Platform.didBecomeActive)) { _ in
            model.refresh()
        }
        .withoutSystemWritingTools()
    }
}

// MARK: - The list

/// Every meeting kept, or one folder's, day by day. In the Tabs layout the folders are chips over the list.
private struct MeetingsList: View {
    @Bindable var model: HomeViewModel
    let layout: HomeLayout
    @Binding var naming: MeetingNaming?
    @State private var hovered: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    Text(layout == .tabs ? "Meetings" : model.meetingsTitle)
                        .font(.system(size: 26, weight: .bold))
                        .tracking(-0.4)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    HomeSearchField(text: $model.search)
                        .help("Search your meetings, by their names, their app or what was said")
                    Text(countText)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(HomePalette.soft)
                }
                if layout == .tabs {
                    folderChips
                }
                MeetingsNotice(model: model)
                if let calendar = model.meetingsController?.calendar, showsComingUp {
                    MeetingsComingUp(calendar: calendar)
                }
                sheet
                if let error = model.error {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
            }
            .padding(.horizontal, HomeMetrics.sideMargin)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .frame(maxWidth: HomeMetrics.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
        .task { await model.meetingsController?.calendar?.followComingUp() }
    }

    /// Coming Up shows over All Meetings, not over a folder or a search.
    private var showsComingUp: Bool {
        model.meetingFolder == nil && model.appliedSearch.isEmpty
    }

    private var countText: String {
        let count = model.meetingCount(in: model.meetingFolder)
        return count == 1 ? "1 meeting" : "\(count.formatted()) meetings"
    }

    private var folderChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                folderChip("All", count: model.meetingCount(in: nil), folder: nil)
                ForEach(model.folders) { folder in
                    folderChip(folder.name, count: model.meetingCount(in: folder.id), folder: folder.id)
                        .contextMenu { MeetingFolderMenuItems(model: model, folder: folder, naming: $naming) }
                }
                Button {
                    naming = .newFolder
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(HomePalette.dim)
                        .frame(width: 30, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("New Folder")
                .accessibilityLabel("New Folder")
            }
        }
    }

    private func folderChip(_ title: String, count: Int, folder: UUID?) -> some View {
        let isOn = model.meetingFolder == folder
        return Button {
            model.showMeetings(in: folder)
        } label: {
            HStack(spacing: 6) {
                Text(title).fontWeight(isOn ? .semibold : .regular)
                Text(count.formatted()).monospacedDigit().foregroundStyle(HomePalette.soft)
            }
            .font(.system(size: 13.5))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(isOn ? HomePalette.chip : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var sheet: some View {
        let days = model.meetingDays
        let timeWidth = HomeTranscripts.currentTimeWidth()
        return LazyVStack(alignment: .leading, spacing: 0) {
            if days.isEmpty {
                Text(emptyText)
                    .foregroundStyle(HomePalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 16)
            }
            ForEach(days) { day in
                Text(day.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HomePalette.dim)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 2)
                ForEach(Array(day.items.enumerated()), id: \.element.id) { index, meeting in
                    let isHovered = hovered == meeting.id
                    let above = index > 0 ? day.items[index - 1].id : nil
                    MeetingRow(
                        meeting: meeting,
                        folderName: model.meetingFolder == nil ? model.folder(meeting.folderID)?.name : nil,
                        timeWidth: timeWidth,
                        isRecording: model.meetingsController?.recording?.id == meeting.id,
                        isHovered: isHovered,
                        isCopied: model.copiedID == meeting.id,
                        showsLine: index > 0 && !isHovered && hovered != above,
                        open: { model.showMeeting(meeting.id) },
                        copy: { model.copyMeeting(meeting) }
                    )
                    .equatable()
                    .onHover { inside in
                        if inside { hovered = meeting.id } else if hovered == meeting.id { hovered = nil }
                    }
                    .contextMenu {
                        Button("Open") { model.showMeeting(meeting.id) }
                        MeetingMenuItems(model: model, meeting: meeting, naming: $naming)
                    }
                }
            }
        }
        .padding(6)
        .meetingSheet()
    }

    private var emptyText: String {
        if model.meetings.isEmpty {
            if model.meetingsController?.isAvailable != true {
                return "Recording meetings needs macOS 14.4 or later."
            }
            return "No meetings yet. Press Record, or join a call in Google Meet, Microsoft Teams or Zoom, and OmanAI "
                + "offers to record it. Only the text is kept."
        }
        if !model.appliedSearch.isEmpty {
            return "No meeting has those words."
        }
        return "No meetings in this folder yet. A meeting's page or its menu moves it here."
    }
}

/// One meeting in the list: when it started, its app, its name, its folder, and how long it ran, with Copy under
/// the pointer. It is drawn again only when one of these changed, not each time the pointer moves along the list.
private struct MeetingRow: View, Equatable {
    let meeting: Meeting
    let folderName: String?
    let timeWidth: CGFloat
    let isRecording: Bool
    let isHovered: Bool
    let isCopied: Bool
    let showsLine: Bool
    let open: () -> Void
    let copy: () -> Void

    /// Room for Copy or how long the meeting ran, which lie over this corner of the row, so that nothing moves
    /// when the pointer comes.
    private static let cornerWidth: CGFloat = 92

    private var detail: String {
        if isRecording { return "Recording now" }
        switch meeting.state {
        case .recording, .transcribing:
            return "Writing the transcript…"
        case .failed:
            return "No transcript"
        case .ready:
            guard let app = meeting.app, app != .mac else { return "Recorded on this Mac" }
            return app.name
        }
    }

    private var canCopy: Bool { meeting.state == .ready && !isRecording }

    /// What the row shows. Its actions are left out: they act on the same meeting.
    nonisolated static func == (lhs: MeetingRow, rhs: MeetingRow) -> Bool {
        lhs.meeting == rhs.meeting && lhs.folderName == rhs.folderName && lhs.timeWidth == rhs.timeWidth
            && lhs.isRecording == rhs.isRecording && lhs.isHovered == rhs.isHovered && lhs.isCopied == rhs.isCopied
            && lhs.showsLine == rhs.showsLine
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Text(meeting.startedAt.formatted(date: .omitted, time: .shortened))
                .font(.system(size: HomeTranscripts.timeFontSize))
                .monospacedDigit()
                .foregroundStyle(HomePalette.soft)
                .frame(width: timeWidth, alignment: .leading)
            MeetingAppBadge(app: meeting.app)
            VStack(alignment: .leading, spacing: 2) {
                Text(meeting.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isRecording || meeting.state == .failed ? Color.red : HomePalette.dim)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let folderName {
                MeetingFolderChip(name: folderName)
            }
            Color.clear.frame(width: Self.cornerWidth, height: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isHovered ? HomePalette.hover : .clear)
        }
        .overlay(alignment: .trailing) {
            Group {
                if canCopy, isHovered || isCopied {
                    MeetingCopyButton(isCopied: isCopied, action: copy)
                } else {
                    trailing
                }
            }
            .padding(.trailing, 14)
        }
        .overlay(alignment: .top) {
            if showsLine {
                Rectangle().fill(HomePalette.line).frame(height: 1).padding(.horizontal, 14)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .help("Click to open the transcript")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        // A tap gesture isn't a press to VoiceOver, so without this the row read as a button that did nothing.
        .accessibilityAction(.default, open)
        .accessibilityAction(named: "Copy", copy)
    }

    @ViewBuilder private var trailing: some View {
        if isRecording {
            MeetingElapsed(since: meeting.startedAt)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.red)
        } else if meeting.state == .transcribing || meeting.state == .recording {
            ProgressView().controlSize(.small)
        } else if meeting.endedAt != nil {
            Text(MeetingFormat.duration(meeting.duration()))
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(HomePalette.soft)
        }
    }
}

/// What is going on with recording that the list should say: a recording that couldn't start, or the speech model
/// downloading for the first meeting.
private struct MeetingsNotice: View {
    let model: HomeViewModel

    var body: some View {
        if let controller = model.meetingsController {
            if let error = controller.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 13))
                    .foregroundStyle(.red)
            }
            if let progress = controller.modelDownload {
                MeetingDownloadNote(progress: progress)
            }
        }
    }
}
#endif
