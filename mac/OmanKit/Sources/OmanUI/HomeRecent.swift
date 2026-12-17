#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// Home's Recent: the newest dictations and meetings in one list, day by day, or only one of the two. A click shows
/// all of a dictation, or opens a meeting. Home has no search: it is in the heading of the Dictation and Meetings
/// lists.
struct HomeRecent: View {
    @Bindable var model: HomeViewModel
    @Binding var naming: MeetingNaming?
    @State private var hovered: UUID?

    /// `pointingAt` starts with the pointer on a row, for drawing the list with its Copy button showing.
    init(model: HomeViewModel, naming: Binding<MeetingNaming?>, pointingAt: UUID? = nil) {
        self.model = model
        _naming = naming
        _hovered = State(initialValue: pointingAt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                Text("Recent").font(.system(size: 19, weight: .bold))
                HomeChips(values: HomeRecentKind.allCases, selection: $model.recentKind, isSmall: true) { $0.title }
                    .fixedSize()
                Spacer(minLength: 0)
            }
            sheet
                .padding(.top, 12)
            let hidden = model.recentHidden
            if hidden > 0 {
                showMore(hidden: hidden)
                    .padding(.top, 8)
            }
            if let error = model.error {
                Text(error).font(.callout).foregroundStyle(.red).padding(.top, 8)
            }
        }
    }

    private var sheet: some View {
        let shape = RoundedRectangle(cornerRadius: HomeMetrics.tileRadius, style: .continuous)
        let days = model.recentDays
        let timeWidth = HomeTranscripts.currentTimeWidth()
        return VStack(alignment: .leading, spacing: 0) {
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
                ForEach(Array(day.items.enumerated()), id: \.element.id) { index, item in
                    let isHovered = hovered == item.id
                    // The line between two rows goes while either is under the pointer, so the highlight stands alone.
                    let above = index > 0 ? day.items[index - 1].id : nil
                    row(item, timeWidth: timeWidth, isHovered: isHovered, showsLine: index > 0 && !isHovered && hovered != above)
                        .onHover { inside in
                            if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
                        }
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HomePalette.card)
        .clipShape(shape)
        .overlay { shape.strokeBorder(HomePalette.edge, lineWidth: 1) }
        .shadow(color: HomePalette.shadow, radius: 12, x: 0, y: 8)
    }

    @ViewBuilder
    private func row(_ item: HomeRecentItem, timeWidth: CGFloat, isHovered: Bool, showsLine: Bool) -> some View {
        switch item {
        case .dictation(let dictation):
            HomeDictationRow(
                dictation: dictation,
                timeWidth: timeWidth,
                appURL: model.appURL(named: dictation.appName),
                isHovered: isHovered,
                isCopied: model.copiedID == dictation.id,
                isExpanded: model.expanded.contains(dictation.id),
                showsLine: showsLine,
                copy: { model.copy(dictation) },
                toggle: { model.toggleExpanded(dictation.id) },
                delete: { model.delete(id: dictation.id) },
                openInWrite: { model.openWrite(with: dictation.text) }
            )
            .equatable()
        case .meeting(let meeting):
            let isRecording = model.meetingsController?.recording?.id == meeting.id
            HomeRecentMeetingRow(
                meeting: meeting,
                detail: HomeFormat.meetingRowDetail(
                    meeting, people: model.meetingPeople[meeting.id] ?? [], isRecording: isRecording
                ),
                folderName: model.folder(meeting.folderID)?.name,
                suggestion: suggestion(for: meeting),
                timeWidth: timeWidth,
                isRecording: isRecording,
                isHovered: isHovered,
                isCopied: model.copiedID == meeting.id,
                showsLine: showsLine,
                open: { model.showMeeting(meeting.id) },
                copy: { model.copyMeeting(meeting) },
                fileSuggested: { model.fileSuggested(meeting.id) }
            )
            .equatable()
            .contextMenu {
                Button("Open") { model.showMeeting(meeting.id) }
                MeetingMenuItems(model: model, meeting: meeting, naming: $naming)
            }
        }
    }

    /// The folder suggested for a meeting in none, and why.
    private func suggestion(for meeting: Meeting) -> (folderName: String, reason: String)? {
        guard let folder = model.suggestedFolder(for: meeting.id), let found = model.folderSuggestions[meeting.id] else {
            return nil
        }
        return (folder.name, found.reasonText(folderName: folder.name))
    }

    /// Under the card: Show More on the left, how many of how many show on the right. Only the drawn rows are laid
    /// out, so each press adds a few more.
    private func showMore(hidden: Int) -> some View {
        let count = min(model.pageSize, hidden)
        let total = model.recentTotal
        return HStack {
            Button { model.showMore() } label: {
                HStack(spacing: 5) {
                    Text("Show More")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(HomePalette.accent)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(count == 1 ? "Shows 1 more" : "Shows \(count.formatted()) more")
            Spacer(minLength: 8)
            Text("\((total - hidden).formatted()) of \(total.formatted())")
                .font(.system(size: 12.5))
                .monospacedDigit()
                .foregroundStyle(HomePalette.soft)
        }
        .padding(.horizontal, 2)
    }

    private var emptyText: String {
        switch model.recentKind {
        case .all:
            "Nothing yet. What you dictate and the meetings you record show here."
        case .dictations:
            model.history == .off
                ? "Dictations aren't kept. The Dictation page chooses how many to keep."
                : "No dictations kept yet."
        case .meetings:
            "No meetings yet. Press Record when a call starts."
        }
    }
}
#endif
