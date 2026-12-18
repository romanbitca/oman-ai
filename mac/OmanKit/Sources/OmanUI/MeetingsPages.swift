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

/// Every meeting kept, those in no folder, or one folder's, day by day. In the Tabs layout the shelves are chips over
/// the list. Select picks several meetings to move, copy or delete together.
private struct MeetingsList: View {
    @Bindable var model: HomeViewModel
    let layout: HomeLayout
    @Binding var naming: MeetingNaming?
    @State private var hovered: UUID?
    @State private var targetedChip: MeetingShelf?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    Text(layout == .tabs ? "Meetings" : model.meetingsTitle)
                        .font(.system(size: 26, weight: .bold))
                        .tracking(-0.4)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if model.isSelectingMeetings {
                        MeetingsSelectionBar(model: model, naming: $naming)
                    } else {
                        HomeSearchField(text: $model.search)
                            .help("Search your meetings, by their names, their app or what was said")
                        Text(countText)
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(HomePalette.soft)
                            .lineLimit(1)
                            .fixedSize()
                        Button("Select") { model.selectMeetings() }
                            .buttonStyle(.bordered)
                            .disabled(model.shownMeetings.isEmpty)
                            .help("Select meetings to move, copy or delete them together")
                        if model.meetingShelf == .unfiled, model.suggestsFolders {
                            let count = model.fileableMeetings.count
                            if count > 0 {
                                Button("File \(count.formatted()) Suggested") { model.fileAllShown() }
                                    .buttonStyle(.borderedProminent)
                                    .fixedSize()
                                    .help("Moves each meeting listed to the folder shown beside it")
                            }
                        }
                    }
                }
                if layout == .tabs {
                    folderChips
                }
                MeetingsNotice(model: model)
                if let calendar = model.meetingsController?.calendar, showsComingUp {
                    MeetingsComingUp(calendar: calendar)
                }
                sheet
                if model.meetingShelf == .unfiled, model.suggestsFolders, !model.meetingDays.isEmpty {
                    Text("A suggestion comes from your earlier meetings: the same calendar series, the same people or "
                        + "company, or a similar name. Where no folder fits, a new one is offered for a repeating meeting, "
                        + "a name several share, a project or a company. It is worked out on this Mac, and nothing moves "
                        + "until you say so.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(HomePalette.soft)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                }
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

    /// Coming Up shows over All Meetings, not over a folder, Unfiled or a search.
    private var showsComingUp: Bool {
        model.meetingShelf == .all && model.appliedSearch.isEmpty
    }

    /// The shelf's meetings, or those a search found.
    private var countText: String {
        let count = model.appliedSearch.isEmpty ? model.meetingCount(model.meetingShelf) : model.shownMeetings.count
        return count == 1 ? "1 meeting" : "\(count.formatted()) meetings"
    }

    private var folderChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                folderChip("All", shelf: .all)
                folderChip("Unfiled", shelf: .unfiled)
                ForEach(model.folders) { folder in
                    folderChip(folder.name, shelf: .folder(folder.id))
                        .help(folder.name)
                        .draggable(MeetingsDrop.folder(folder.id)) {
                            MeetingDragPreview(title: folder.name, symbol: "folder")
                        }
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

    private func folderChip(_ title: String, shelf: MeetingShelf) -> some View {
        let isOn = model.meetingShelf == shelf
        let isTargeted = targetedChip == shelf
        return Button {
            model.showMeetings(shelf)
        } label: {
            HStack(spacing: 6) {
                // A long name ends in "…", so the chips after it stay in view.
                CappedWidth(maxWidth: 170) {
                    Text(title).fontWeight(isOn ? .semibold : .regular).lineLimit(1)
                }
                Text(model.meetingCount(shelf).formatted()).monospacedDigit().foregroundStyle(HomePalette.soft)
            }
            .font(.system(size: 13.5))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(isTargeted ? HomePalette.accentPale : isOn ? HomePalette.chip : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .meetingsDropTarget(shelf, model: model, isTargeted: Binding(
            get: { targetedChip == shelf },
            set: { inside in
                if inside { targetedChip = shelf } else if targetedChip == shelf { targetedChip = nil }
            }
        ))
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
                    row(meeting, at: index, of: day.items, timeWidth: timeWidth)
                }
            }
        }
        .padding(6)
        .meetingSheet()
    }

    /// A meeting's row, which knows the rows above and below it in its day: the line between two rows shows only
    /// where neither is under the pointer or selected, and selected rows that touch join.
    private func row(_ meeting: Meeting, at index: Int, of items: [Meeting], timeWidth: CGFloat) -> some View {
        let selected = model.selectedMeetings
        let above = index > 0 ? items[index - 1].id : nil
        let below = index + 1 < items.count ? items[index + 1].id : nil
        let isHovered = hovered == meeting.id
        let isSelected = selected.contains(meeting.id)
        let isRecording = model.meetingsController?.recording?.id == meeting.id
        let filing = rowFiling(of: meeting, isRecording: isRecording)
        let people = model.meetingPeople[meeting.id] ?? []
        // On Unfiled how long it ran joins who was there, as the row's end holds the folder to move it to.
        var detail = MeetingRow.Detail.text(filing == nil
            ? HomeFormat.meetingListDetail(meeting, people: people, isRecording: isRecording)
            : HomeFormat.meetingRowDetail(meeting, people: people, isRecording: isRecording))
        if let turn = model.meetingLines[meeting.id], let line = HomeFormat.searchLine(turn, matching: model.appliedSearch) {
            detail = .search(line)
        }
        let folderName = model.meetingShelf == .all ? model.folder(meeting.folderID)?.name : nil
        var suggestion: FolderOffer?
        if model.meetingShelf == .all, folderName == nil, !model.isSelectingMeetings {
            suggestion = model.folderOffer(for: meeting.id)
        }
        var selection: MeetingRow.Selection?
        if model.isSelectingMeetings {
            selection = MeetingRow.Selection(
                isSelected: isSelected,
                canSelect: !isRecording,
                joinsAbove: isSelected && above.map { selected.contains($0) } == true,
                joinsBelow: isSelected && below.map { selected.contains($0) } == true
            )
        }
        let aboveIsQuiet = above.map { hovered != $0 && !selected.contains($0) } ?? false
        return MeetingRow(
            meeting: meeting,
            detail: detail,
            folderName: folderName,
            suggestion: suggestion,
            filing: filing,
            timeWidth: timeWidth,
            isRecording: isRecording,
            isHovered: isHovered,
            isCopied: model.copiedID == meeting.id,
            selection: selection,
            showsLine: aboveIsQuiet && !isHovered && !isSelected,
            open: { model.showMeeting(meeting.id) },
            copy: { model.copyMeeting(meeting) },
            toggle: { model.toggleMeeting(meeting.id, extending: $0) },
            fileSuggested: { model.fileSuggested(meeting.id) },
            chooseFiling: { model.chooseFiling($0, for: meeting.id) },
            file: { model.file(meeting.id) }
        )
        .equatable()
        .onHover { inside in
            if inside { hovered = meeting.id } else if hovered == meeting.id { hovered = nil }
        }
        .draggable(MeetingsDrop.meetings(model.draggedMeetings(from: meeting.id))) {
            MeetingDragPreview(meetings: model.draggedMeetings(from: meeting.id).count, title: meeting.title)
        }
        .contextMenu {
            Button("Open") { model.showMeeting(meeting.id) }
            MeetingMenuItems(model: model, meeting: meeting, naming: $naming)
        }
    }

    /// What a row on Unfiled offers: why a folder is suggested, or that none fits, and the folder to move it to. None
    /// while selecting, and none for the meeting being recorded.
    private func rowFiling(of meeting: Meeting, isRecording: Bool) -> MeetingRow.Filing? {
        guard model.meetingShelf == .unfiled, !model.isSelectingMeetings, !isRecording else { return nil }
        let target = model.filingTarget(meeting.id)
        var reason: String?
        var newFolder: FolderOffer?
        if model.suggestsFolders {
            let offer = model.folderOffer(for: meeting.id, there: true)
            if let suggested = model.suggestedFolder(for: meeting.id), let offer, !offer.isNew {
                // Once another folder is chosen, the reason no longer speaks of the one shown.
                reason = target?.id == suggested.id ? offer.reason : nil
            } else if target == nil, let offer, offer.isNew {
                newFolder = offer
            } else if target == nil {
                reason = "No folder fits yet"
            }
        }
        return MeetingRow.Filing(reason: reason, target: target, folders: model.folders, newFolder: newFolder)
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
        if model.meetingShelf == .unfiled {
            return "Every meeting is in a folder."
        }
        return "No meetings in this folder yet. Drag a meeting onto the folder, or choose it under Move to Folder in "
            + "the meeting's menu."
    }
}

/// In place of the search and the count while meetings are selected: how many, Move to, Copy, Delete and Done.
private struct MeetingsSelectionBar: View {
    let model: HomeViewModel
    @Binding var naming: MeetingNaming?

    var body: some View {
        let count = model.selectedMeetings.count
        HStack(spacing: 10) {
            // Without the noun, so the five fit beside a long folder name.
            Text(count == 0 ? "None selected" : "\(count.formatted()) selected")
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(HomePalette.soft)
                .lineLimit(1)
                .fixedSize()
            Menu {
                ForEach(model.folders) { folder in
                    Button(folder.name) { model.moveSelectedMeetings(to: folder.id) }
                }
                if !model.folders.isEmpty { Divider() }
                Button("Unfiled") { model.moveSelectedMeetings(to: nil) }
                Divider()
                Button("New Folder…") { naming = .newFolderForSelection }
            } label: {
                Label("Move to", systemImage: "folder").labelStyle(.titleAndIcon)
            }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .fixedSize()
            .disabled(count == 0)
            .help("Puts the selected meetings in a folder")
            Button(model.copiedSelection ? "Copied" : "Copy") { model.copySelectedMeetings() }
                .buttonStyle(.bordered)
                .fixedSize()
                .disabled(!model.canCopySelectedMeetings)
                .help("Copies the selected meetings' transcripts, oldest first, each with its name, date and times")
            Button {
                MeetingsUI.confirmDeleteSelectedMeetings(model: model)
            } label: {
                Label("Delete", systemImage: "trash")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(count == 0 ? Color.secondary : Color.red)
            }
            .buttonStyle(.bordered)
            .fixedSize()
            .disabled(count == 0)
            .keyboardShortcut(.delete, modifiers: .command)
            .help("Deletes the selected meetings and their transcripts")
            Button("Done") { model.stopSelectingMeetings() }
                .buttonStyle(.borderedProminent)
                .fixedSize()
                .keyboardShortcut(.cancelAction)
                .help("Stops selecting, and changes nothing")
        }
    }
}

/// What follows the pointer while meetings or a folder are dragged: the name, or how many meetings.
private struct MeetingDragPreview: View {
    let title: String
    let symbol: String

    init(title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    /// Meetings: the one's name, or how many.
    init(meetings count: Int, title: String) {
        self.init(title: count == 1 ? title : "\(count.formatted()) meetings", symbol: "doc.text")
    }

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(HomePalette.card))
            .overlay(Capsule().strokeBorder(HomePalette.edge, lineWidth: 1))
    }
}

/// One meeting in the list: when it started, its app, its name, who was there or the words a search found, its
/// folder, and how long it ran, with Copy under the pointer in a place kept for it, or the selection's circle there.
/// It is drawn again only when one of these changed, not each time the pointer moves along the list.
private struct MeetingRow: View, Equatable {
    /// The second line: who was there or how far it got, or the turn a search found.
    enum Detail: Equatable {
        case text(String)
        case search(MeetingSearchLine)
    }

    /// The row while meetings are selected.
    struct Selection: Equatable {
        let isSelected: Bool
        let canSelect: Bool
        /// Whether the meeting above or below in the same day is selected too, so the two join into one block.
        let joinsAbove: Bool
        let joinsBelow: Bool
    }

    /// The row on Unfiled: why a folder is suggested, the folder to move it to, and Move, in place of how long it ran.
    struct Filing: Equatable {
        /// Nil while Settings says not to suggest folders.
        let reason: String?
        let target: MeetingFolder?
        let folders: [MeetingFolder]
        /// A folder to make for it, when no folder fits and none is chosen.
        var newFolder: FolderOffer?
    }

    let meeting: Meeting
    let detail: Detail
    let folderName: String?
    let suggestion: FolderOffer?
    /// Nil but on Unfiled.
    let filing: Filing?
    let timeWidth: CGFloat
    let isRecording: Bool
    let isHovered: Bool
    let isCopied: Bool
    /// Nil while meetings aren't selected.
    let selection: Selection?
    let showsLine: Bool
    let open: () -> Void
    let copy: () -> Void
    /// Selects the meeting or lets it go; true when Shift is held, to select every meeting from the one clicked last.
    let toggle: (_ extending: Bool) -> Void
    /// Puts the meeting in the folder suggested for it.
    let fileSuggested: () -> Void
    /// Chooses the folder Unfiled shows for it, and moves it there.
    let chooseFiling: (UUID?) -> Void
    let file: () -> Void

    /// The place kept at the end for Copy or the selection's circle, so that nothing moves when either shows.
    private static let slotWidth: CGFloat = 26

    private var canCopy: Bool { meeting.state == .ready && !isRecording }

    /// What the row shows. Its actions are left out: they act on the same meeting.
    nonisolated static func == (lhs: MeetingRow, rhs: MeetingRow) -> Bool {
        lhs.meeting == rhs.meeting && lhs.detail == rhs.detail && lhs.folderName == rhs.folderName
            && lhs.suggestion == rhs.suggestion && lhs.filing == rhs.filing
            && lhs.timeWidth == rhs.timeWidth && lhs.isRecording == rhs.isRecording && lhs.isHovered == rhs.isHovered
            && lhs.isCopied == rhs.isCopied && lhs.selection == rhs.selection && lhs.showsLine == rhs.showsLine
    }

    private var fill: Color {
        if selection?.isSelected == true { return HomePalette.selectedRow }
        return isHovered ? HomePalette.hover : .clear
    }

    private func click() {
        if selection != nil {
            toggle(NSEvent.modifierFlags.contains(.shift))
        } else {
            open()
        }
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
                secondLine
                    .font(.system(size: 12.5))
                    .lineLimit(1)
            }
            .frame(maxWidth: filing == nil ? CGFloat.infinity : nil, alignment: .leading)
            // On Unfiled the name keeps its room, and the reason after it shows only where the rest has room for it.
            .layoutPriority(filing == nil ? 0 : 1)
            if let filing {
                Spacer(minLength: 0)
                    .layoutPriority(-1)
                if let reason = filing.reason {
                    MeetingFilingReason(text: reason)
                }
                if let newFolder = filing.newFolder {
                    MeetingSuggestionChip(offer: newFolder, file: fileSuggested)
                }
                MeetingFilingPicker(target: filing.target?.id, folders: filing.folders, choose: chooseFiling)
                MeetingFilingMove(folderName: filing.target?.name, move: file)
            } else {
                if let folderName {
                    MeetingFolderChip(name: folderName)
                } else if let suggestion {
                    // As wide as it needs, as a folder's chip is; it says less only where the row has no room.
                    MeetingSuggestionChip(offer: suggestion, file: fileSuggested)
                        .layoutPriority(1)
                }
                trailing
                    .frame(minWidth: 64, alignment: .trailing)
                slot
                    .frame(width: Self.slotWidth, height: Self.slotWidth)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            MeetingRowShape(
                radius: 14, joinsAbove: selection?.joinsAbove == true, joinsBelow: selection?.joinsBelow == true
            )
            .fill(fill)
        }
        .overlay(alignment: .top) {
            if showsLine {
                Rectangle().fill(HomePalette.line).frame(height: 1).padding(.horizontal, 14)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: click)
        .help(selection == nil ? "Click to open the transcript" : "Click to select. Shift-click selects every meeting "
            + "from the one clicked last.")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(selection?.isSelected == true ? .isSelected : [])
        // A tap gesture isn't a press to VoiceOver, so without this the row read as a button that did nothing.
        .accessibilityAction(.default, click)
        .accessibilityAction(named: "Copy", copy)
        // The row's parts read as one, so Move to is an action of the row's own.
        .accessibilityActions {
            if let filing {
                if let folder = filing.target?.name {
                    Button("Move to \(folder)", action: file)
                } else if let newFolder = filing.newFolder {
                    Button(newFolder.title, action: fileSuggested)
                }
            } else if let suggestion {
                Button(suggestion.title, action: fileSuggested)
            }
        }
    }

    @ViewBuilder private var secondLine: some View {
        switch detail {
        case .text(let text):
            Text(text)
                .foregroundStyle(isRecording || meeting.state == .failed ? Color.red : HomePalette.dim)
        case .search(let line):
            let found = Text(line.match).fontWeight(.semibold).foregroundStyle(HomePalette.ink)
            Text("\(line.speaker): \(line.before)\(found)\(line.after)")
                .foregroundStyle(HomePalette.dim)
        }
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
                .lineLimit(1)
                .fixedSize()
        }
    }

    @ViewBuilder private var slot: some View {
        if let selection {
            if selection.canSelect {
                MeetingSelectCheck(
                    isSelected: selection.isSelected,
                    label: "Select \(meeting.title)",
                    help: "Shift-click selects every meeting from the one clicked last"
                ) {
                    toggle(NSEvent.modifierFlags.contains(.shift))
                }
            }
        } else if canCopy, isHovered || isCopied {
            HomeRowCopyButton(isCopied: isCopied, action: copy)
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
