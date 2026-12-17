#if os(macOS)
import AppKit
import ImageIO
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

// MARK: - A meeting

/// A meeting's page: its transcript, to copy whole or a turn at a time.
private struct MeetingPage: View {
    @Bindable var model: HomeViewModel
    let meeting: Meeting
    let layout: HomeLayout
    @Binding var naming: MeetingNaming?
    @State private var hovered: Int?
    /// Don't Ask Again on the offer of the Chrome extension, kept on this Mac.
    @AppStorage("meetingNamesHintDismissed") private var namesHintDismissed = false

    var body: some View {
        ScrollViewReader { proxy in
            page
                .onChange(of: model.turnJump) { _, jump in
                    guard let jump else { return }
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(jump.turn, anchor: .center) }
                }
        }
        // The chat sits under the transcript, which scrolls clear of it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let chat = model.meetingChat {
                MeetingChatPanel(chat: chat, model: model)
                    .padding(.horizontal, HomeMetrics.sideMargin)
                    .padding(.bottom, 14)
                    .frame(maxWidth: HomeMetrics.maxContentWidth)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var hasTurns: Bool { meeting.state == .ready && !model.openTurns.isEmpty }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                MeetingPageBar(model: model, layout: layout) {
                    if hasTurns {
                        HomeSearchField(text: $model.transcriptSearch, width: 180)
                            .help("Find words in this transcript")
                    }
                    if model.isSelectingTurns {
                        selectingButtons
                    } else {
                        if hasTurns {
                            Button("Select") { model.selectTurns() }
                                .buttonStyle(.bordered)
                                .help("Select turns to delete them together, such as the start or the end of a call")
                        }
                        MeetingMoreMenu(model: model, meeting: meeting, naming: $naming)
                        copyMenu
                    }
                }
                .padding(.bottom, 14)
                MeetingHeading(model: model, meeting: meeting, detail: MeetingsUI.when(meeting, model: model))
                    .padding(.bottom, 18)
                MeetingPeopleLine(model: model, meetingID: meeting.id)
                if meeting.state == .ready {
                    let talk = MeetingTalkTime.of(model.openTurns)
                    if !talk.isEmpty {
                        MeetingTalkTimeView(times: talk)
                            .padding(.bottom, 16)
                    }
                    if !namesHintDismissed,
                       MeetingNamesHint.applies(to: meeting, turns: model.openTurns, lastHeard: MeetSpeechLog.standard.lastHeard()) {
                        MeetingNamesHint(
                            openSettings: { model.openMeetingSettings(.names) }, dismiss: { namesHintDismissed = true }
                        )
                            .padding(.bottom, 16)
                    }
                }
                content
            }
            .padding(.horizontal, HomeMetrics.sideMargin)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .frame(maxWidth: HomeMetrics.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
    }

    private var copyMenu: some View {
        let isCopied = model.copiedID == meeting.id
        return Menu {
            Button("Copy Without Times") { model.copyMeeting(meeting, style: .withoutTimes) }
            Button("Copy Text Only") { model.copyMeeting(meeting, style: .textOnly) }
        } label: {
            Label(isCopied ? "Copied" : "Copy Transcript", systemImage: isCopied ? "checkmark" : "doc.on.doc")
                .labelStyle(.titleAndIcon)
        } primaryAction: {
            model.copyMeeting(meeting)
        }
        .menuStyle(.button)
        .buttonStyle(.borderedProminent)
        .fixedSize()
        .disabled(meeting.state != .ready || model.openTurns.isEmpty)
        .help("Copies the transcript with its name, date and times. The arrow copies it without times, or only the words.")
    }

    /// In place of the page's buttons while turns are selected: how many, Delete and Done.
    @ViewBuilder private var selectingButtons: some View {
        let count = model.selectedTurns.count
        Text(count == 0 ? "No turns selected" : count == 1 ? "1 turn selected" : "\(count.formatted()) turns selected")
            .font(.system(size: 13))
            .monospacedDigit()
            .foregroundStyle(HomePalette.soft)
            .lineLimit(1)
            .fixedSize()
        Button {
            MeetingsUI.confirmDeleteSelectedTurns(model: model)
        } label: {
            Label("Delete", systemImage: "trash")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(count == 0 ? Color.secondary : Color.red)
        }
        .buttonStyle(.bordered)
        .disabled(count == 0)
        .keyboardShortcut(.delete, modifiers: .command)
        .help("Deletes the selected turns and the screen pictures under them")
        Button("Done") { model.stopSelectingTurns() }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.cancelAction)
            .help("Stops selecting, and deletes nothing")
    }

    @ViewBuilder private var content: some View {
        switch meeting.state {
        case .ready:
            if model.openTurns.isEmpty {
                MeetingNote(
                    symbol: "text.bubble", title: "Nothing was said",
                    text: "OmanAI heard no words in this recording."
                )
            } else {
                transcript
            }
        case .recording, .transcribing:
            MeetingNote(symbol: "hourglass", title: "Writing the transcript…", text: writingText, showsProgress: true)
        case .failed:
            MeetingNote(
                symbol: "exclamationmark.triangle", title: "No transcript",
                text: meeting.problem ?? "OmanAI couldn't write this transcript."
            ) {
                if model.openSoundKept {
                    Button("Try Again") { model.tryAgain(meeting.id) }
                        .buttonStyle(.borderedProminent)
                        .help("Writes the transcript again from the recording, which is kept until it is written")
                }
            }
        }
    }

    private var writingText: String {
        if let progress = model.meetingsController?.modelDownload {
            return "First the speech model downloads, once: \(Int(progress * 100))%. Then Parakeet writes what was "
                + "said, on this Mac."
        }
        return "Parakeet is writing what was said, on this Mac. The sound is deleted once the text is saved."
    }

    private var transcript: some View {
        let turns = model.shownTurns
        let pictures = model.picturesByTurn
        let timeWidth = MeetingTurnRow.timeWidth(upTo: model.openTurns.last?.start ?? 0)
        return LazyVStack(alignment: .leading, spacing: 0) {
            if turns.isEmpty {
                Text("No turn has those words.")
                    .foregroundStyle(HomePalette.dim)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 16)
            }
            ForEach(turns) { shown in
                MeetingTurnRow(
                    shown: shown,
                    timeWidth: timeWidth,
                    isHovered: hovered == shown.id,
                    isLit: model.litTurn == shown.id,
                    isCopied: model.copiedTurn == shown.id,
                    pictures: pictures[shown.id] ?? [],
                    pictureFile: { model.pictureFile($0) },
                    isSelecting: model.isSelectingTurns,
                    isSelected: model.selectedTurns.contains(shown.id),
                    toggle: { model.toggleTurn(shown.id, extending: $0) },
                    rename: shown.turn.speaker == .you ? nil : { naming = .speaker(shown.turn.speaker) },
                    copy: { model.copyTurn(shown) }
                )
                .id(shown.id)
                .onHover { inside in
                    if inside { hovered = shown.id } else if hovered == shown.id { hovered = nil }
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .meetingSheet()
    }
}

/// One turn of a transcript: when it was said, who said it, and what, with a Copy button under the pointer. While
/// turns are selected, a circle before it shows whether it is, and a click anywhere on it selects it or lets it go.
private struct MeetingTurnRow: View {
    let shown: HomeViewModel.ShownTurn
    let timeWidth: CGFloat
    let isHovered: Bool
    /// A time in a chat answer points to it.
    var isLit = false
    let isCopied: Bool
    /// Pictures of the call's window taken during this turn, each a small mark under its words.
    var pictures: [MeetingPicture] = []
    var pictureFile: (MeetingPicture) -> URL? = { _ in nil }
    var isSelecting = false
    var isSelected = false
    /// Selects the turn or lets it go; true when Shift is held, to select every turn from the one clicked last.
    var toggle: (_ extending: Bool) -> Void = { _ in }
    /// Asks for a new name for whoever said the turn; nil for You, the microphone, whose name stays.
    var rename: (() -> Void)?
    let copy: () -> Void
    @State private var isNameHovered = false

    /// Wide enough for "59:59", or for "1:02:09" in a meeting that ran past an hour.
    static func timeWidth(upTo seconds: TimeInterval) -> CGFloat { seconds >= 3600 ? 62 : 46 }

    private func toggleWithShift() {
        toggle(NSEvent.modifierFlags.contains(.shift))
    }

    private var fill: Color {
        if isSelected { return HomePalette.accentPale.opacity(0.55) }
        if isLit { return HomePalette.accentPale.opacity(0.6) }
        return isHovered ? HomePalette.hover : .clear
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if isSelecting {
                MeetingTurnCheck(isSelected: isSelected, time: MeetingFormat.clock(shown.turn.start)) {
                    toggleWithShift()
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
            Text(MeetingFormat.clock(shown.turn.start))
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(HomePalette.soft)
                .frame(width: timeWidth, alignment: .leading)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                speakerName
                Text(shown.turn.text)
                    .font(.system(size: 14.5))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // While selecting, a click selects the turn instead of starting a text selection.
                    .selectableText(!isSelecting)
                if !pictures.isEmpty {
                    LazyVGrid(
                        columns: [GridItem(
                            .adaptive(minimum: MeetingPictureMark.width, maximum: MeetingPictureMark.width),
                            spacing: 8,
                            alignment: .leading
                        )],
                        alignment: .leading,
                        spacing: 8
                    ) {
                        ForEach(pictures) { picture in
                            MeetingPictureMark(picture: picture, file: pictureFile(picture))
                        }
                    }
                    .padding(.top, 6)
                    // While selecting, a click on a picture selects its turn, which deletes the picture with it.
                    .allowsHitTesting(!isSelecting)
                }
            }
            // Room for the Copy button, so the words don't move when it shows.
            Color.clear.frame(width: 28, height: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(fill)
                .animation(.easeOut(duration: 0.4), value: isLit)
        }
        .animation(.easeOut(duration: 0.18), value: isSelecting)
        .overlay(alignment: .topTrailing) {
            if !isSelecting, isHovered || isCopied {
                Button(action: copy) {
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isCopied ? HomePalette.accent : HomePalette.ink)
                        .frame(width: 28, height: 26)
                        .background {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(HomePalette.card)
                                .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(HomePalette.edge, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .help(isCopied ? "Copied" : "Copy what was said")
                .accessibilityLabel("Copy")
                .padding(.top, 8)
                .padding(.trailing, 10)
            }
        }
        .contentShape(Rectangle())
        // Only while selecting: otherwise the words are selected as text, and the pictures open.
        .gesture(TapGesture().onEnded { toggleWithShift() }, including: isSelecting ? .all : .subviews)
        .contextMenu {
            Button("Copy", action: copy)
            if let rename {
                Button("Rename \(shown.turn.speaker.name)…", action: rename)
            }
        }
    }

    /// Who said the turn. A click on any name but You's asks for a new one, except while turns are selected.
    @ViewBuilder private var speakerName: some View {
        let name = Text(shown.turn.speaker.name)
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(shown.turn.speaker == .you ? HomePalette.accent : HomePalette.ink)
        if let rename, !isSelecting {
            Button(action: rename) {
                name.underline(isNameHovered)
            }
            .buttonStyle(.plain)
            .onHover { isNameHovered = $0 }
            .help("Rename \(shown.turn.speaker.name) in this meeting")
        } else {
            name
        }
    }
}

/// The circle before a turn while turns are selected: empty, or filled with a check mark once it is selected.
private struct MeetingTurnCheck: View {
    let isSelected: Bool
    /// When the turn was said, for VoiceOver.
    let time: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(isSelected ? Color.clear : HomePalette.soft, lineWidth: 1.5)
                    .background(Circle().fill(isSelected ? HomePalette.accent : HomePalette.card))
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 20, height: 20)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(.top, -1)
        .help("Shift-click selects every turn from the one clicked last")
        .accessibilityLabel("Select the turn at \(time)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension View {
    /// Lets the words be selected as text, or not.
    @ViewBuilder func selectableText(_ isOn: Bool) -> some View {
        if isOn {
            textSelection(.enabled)
        } else {
            textSelection(.disabled)
        }
    }
}

// MARK: - Recording

/// The meeting being recorded: how loud each side is, and with Live text on, what was said so far.
private struct MeetingRecordingPage: View {
    @Bindable var model: HomeViewModel
    let meeting: Meeting
    let recording: MeetingsController.Recording
    let layout: HomeLayout
    @Binding var naming: MeetingNaming?
    @State private var hovered: Int?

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
                            MeetingLevelLabel(title: "You", level: controller?.levels.you ?? 0)
                            MeetingLevelLabel(title: "Others", level: controller?.levels.others ?? 0)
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
            source(symbol: "mic", title: "Your mic", level: controller?.levels.you ?? 0)
            Rectangle().fill(HomePalette.line).frame(height: 1)
            source(symbol: "person.2", title: callTitle, level: controller?.levels.others ?? 0)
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

    private func source(symbol: String, title: String, level: Float) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(HomePalette.accent)
                .frame(width: 22)
            Text(title).font(.system(size: 14))
            Spacer(minLength: 8)
            MeetingLevelBars(level: level)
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
                    isHovered: hovered == index,
                    isCopied: model.copiedTurn == index,
                    copy: { model.copyTurn(shown) }
                )
                .onHover { inside in
                    if inside { hovered = index } else if hovered == index { hovered = nil }
                }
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
                    Text("Live text is off. It's in Settings › Meetings › Transcribe.")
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

// MARK: - Parts

/// Who talked how long, board 4: a name with its minutes and share per side, then one bar split by share.
private struct MeetingTalkTimeView: View {
    let times: [MeetingTalkTime]

    private static let shades = [HomePalette.accent, HomePalette.map3, HomePalette.accentSoft, HomePalette.accentPale]

    private func shade(_ index: Int) -> Color {
        Self.shades[min(index, Self.shades.count - 1)]
    }

    var body: some View {
        let percents = MeetingTalkTime.percents(of: times)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Text("Talk time")
                    .font(.subheadline.weight(.semibold))
                ForEach(Array(times.enumerated()), id: \.offset) { index, time in
                    HStack(spacing: 6) {
                        Circle().fill(shade(index)).frame(width: 8, height: 8)
                        Text(time.speaker.name)
                            .font(.subheadline)
                        Text("\(MeetingFormat.duration(time.seconds)) · \(percents[index])%")
                            .font(.subheadline)
                            .foregroundStyle(HomePalette.dim)
                            .monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
            }
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(Array(times.enumerated()), id: \.offset) { index, time in
                        Rectangle()
                            .fill(shade(index))
                            .frame(width: max((proxy.size.width - CGFloat(times.count - 1) * 2) * time.share, 2))
                    }
                }
            }
            .frame(height: 6)
            .clipShape(Capsule())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Talk time: \(MeetingTalkTime.summary(of: times))")
    }
}

/// Under the talk time of a Google Meet or Teams call with Speaker 1, 2, 3, while OmanAI's browser extension has never
/// been heard from: it offers the extension, which names them in the next calls on the web.
struct MeetingNamesHint: View {
    let openSettings: () -> Void
    let dismiss: () -> Void

    nonisolated static func applies(to meeting: Meeting, turns: [MeetingTurn], lastHeard: Date?) -> Bool {
        (meeting.app == .meet || meeting.app == .teams) && lastHeard == nil
            && turns.contains { $0.speaker.number != nil }
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "person.2.badge.plus")
                .foregroundStyle(HomePalette.accent)
            Text(
                "Names for Speaker 1, 2, 3 in your next Meet and Teams calls in the browser: add the browser extension "
                    + "in Settings › Meetings."
            )
                .foregroundStyle(HomePalette.dim)
            Button("Open Settings", action: openSettings)
                .buttonStyle(.link)
            Button("Don't Ask Again", action: dismiss)
                .buttonStyle(.link)
                .foregroundStyle(HomePalette.dim)
        }
        .font(.subheadline)
    }
}

/// Over a meeting's page: back to the list on the left, the page's buttons on the right.
private struct MeetingPageBar<Trailing: View>: View {
    let model: HomeViewModel
    let layout: HomeLayout
    private let trailing: Trailing

    init(model: HomeViewModel, layout: HomeLayout, @ViewBuilder trailing: () -> Trailing) {
        self.model = model
        self.layout = layout
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                model.openMeetingID = nil
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                    Text(layout == .tabs ? "Meetings" : model.meetingsTitle).lineLimit(1)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(HomePalette.accent)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: .command)
            .help("Back to the list")
            Spacer(minLength: 8)
            trailing
        }
        .frame(height: 30)
    }
}

/// A meeting's name, when it was, and its folder.
private struct MeetingHeading<Extra: View>: View {
    let model: HomeViewModel
    let meeting: Meeting
    let detail: String
    private let extra: Extra

    init(model: HomeViewModel, meeting: Meeting, detail: String, @ViewBuilder extra: () -> Extra) {
        self.model = model
        self.meeting = meeting
        self.detail = detail
        self.extra = extra()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(meeting.title)
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            HStack(alignment: .center, spacing: 12) {
                Text(detail)
                    .font(.system(size: 13.5))
                    .foregroundStyle(HomePalette.dim)
                    .lineLimit(1)
                Spacer(minLength: 8)
                extra
                MeetingFolderPicker(model: model, meeting: meeting)
            }
        }
    }
}

extension MeetingHeading where Extra == EmptyView {
    init(model: HomeViewModel, meeting: Meeting, detail: String) {
        self.init(model: model, meeting: meeting, detail: detail) { EmptyView() }
    }
}

/// The folder a meeting is in, to choose another.
private struct MeetingFolderPicker: View {
    let model: HomeViewModel
    let meeting: Meeting

    var body: some View {
        Picker("Folder", selection: Binding(
            get: { meeting.folderID },
            set: { model.moveMeeting(meeting.id, to: $0) }
        )) {
            Label("No Folder", systemImage: "folder").tag(UUID?.none)
            ForEach(model.folders) { folder in
                Label(folder.name, systemImage: "folder").tag(UUID?.some(folder.id))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        .help("The meeting's folder")
    }
}

/// "…": rename, move or delete the meeting.
private struct MeetingMoreMenu: View {
    let model: HomeViewModel
    let meeting: Meeting
    @Binding var naming: MeetingNaming?

    var body: some View {
        Menu {
            MeetingMenuItems(model: model, meeting: meeting, naming: $naming)
        } label: {
            // As text, so the button is as tall as Copy Transcript beside it; the symbol alone made a thin pill.
            // The midline ellipsis "⋯" as a character: a symbol inside the text drew an empty button on macOS 27
            // in an app built with the macOS 26 SDK, as releases are.
            Text(verbatim: "\u{22EF}")
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Rename, move or delete this meeting")
        .accessibilityLabel("More")
    }
}

/// What can be done to a meeting, in its menus.
private struct MeetingMenuItems: View {
    let model: HomeViewModel
    let meeting: Meeting
    @Binding var naming: MeetingNaming?

    var body: some View {
        Button("Copy Transcript") { model.copyMeeting(meeting) }
            .disabled(meeting.state != .ready)
        Button("Rename…") { naming = .meeting(meeting.id, meeting.title) }
        Picker("Move to Folder", selection: Binding(
            get: { meeting.folderID },
            set: { model.moveMeeting(meeting.id, to: $0) }
        )) {
            Text("No Folder").tag(UUID?.none)
            ForEach(model.folders) { folder in
                Text(folder.name).tag(UUID?.some(folder.id))
            }
        }
        Button("New Folder…") { naming = .newFolder }
        Divider()
        Button("Delete…", role: .destructive) { MeetingsUI.confirmDelete(meeting, model: model) }
            .disabled(model.meetingsController?.recording?.id == meeting.id)
    }
}

/// What can be done to a folder, in its menus.
struct MeetingFolderMenuItems: View {
    let model: HomeViewModel
    let folder: MeetingFolder
    @Binding var naming: MeetingNaming?

    var body: some View {
        Button("Rename…") { naming = .folder(folder.id, folder.name) }
        Button("Delete…", role: .destructive) { MeetingsUI.confirmDelete(folder, model: model) }
    }
}

/// A note in a card on a meeting's page: while its transcript is written, or when it couldn't be.
private struct MeetingNote<Actions: View>: View {
    let symbol: String
    let title: String
    let text: String
    var showsProgress = false
    private let actions: Actions

    init(symbol: String, title: String, text: String, showsProgress: Bool = false, @ViewBuilder actions: () -> Actions) {
        self.symbol = symbol
        self.title = title
        self.text = text
        self.showsProgress = showsProgress
        self.actions = actions()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Group {
                if showsProgress {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(HomePalette.accent)
                }
            }
            .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(text)
                    .font(.system(size: 13.5))
                    .foregroundStyle(HomePalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                actions.padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .meetingSheet()
    }
}

extension MeetingNote where Actions == EmptyView {
    init(symbol: String, title: String, text: String, showsProgress: Bool = false) {
        self.init(symbol: symbol, title: title, text: text, showsProgress: showsProgress) { EmptyView() }
    }
}

/// The speech model's download for the first meeting, and how far it has come.
private struct MeetingDownloadNote: View {
    let progress: Double

    var body: some View {
        HStack(spacing: 10) {
            ProgressView(value: min(max(progress, 0), 1))
                .frame(width: 120)
            Text("Downloading the speech model that writes meetings on this Mac, once: \(Int(progress * 100))%")
                .font(.system(size: 12.5))
                .foregroundStyle(HomePalette.soft)
        }
    }
}

/// Copy, over a row of the list.
private struct MeetingCopyButton: View {
    let isCopied: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc").font(.system(size: 10.5, weight: .semibold))
                Text(isCopied ? "Copied" : "Copy").font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(isCopied ? HomePalette.accent : HomePalette.ink)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(HomePalette.card)
                    .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(HomePalette.edge, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .help("Copies the transcript with its name, date and times")
        .accessibilityLabel("Copy")
    }
}

/// A meeting's app as a small square with its letter, in the app's colour. A meeting recorded without a call shows
/// a microphone.
struct MeetingAppBadge: View {
    let app: MeetingApp?
    var size: CGFloat = 28

    private static let styles: [String: (letter: String, red: Double, green: Double, blue: Double)] = [
        MeetingApp.meet.id: ("M", 0.09, 0.50, 0.22),
        MeetingApp.teams.id: ("T", 0.31, 0.35, 0.79),
        MeetingApp.zoom.id: ("Z", 0.04, 0.36, 1.0),
        MeetingApp.slack.id: ("S", 0.29, 0.08, 0.29),
        MeetingApp.faceTime.id: ("F", 0.20, 0.70, 0.33),
        MeetingApp.webex.id: ("W", 0.0, 0.55, 0.75),
    ]

    var body: some View {
        let style = app.flatMap { Self.styles[$0.id] }
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(style.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? HomePalette.off)
            .frame(width: size, height: size)
            .overlay {
                if let style {
                    Text(style.letter)
                        .font(.system(size: size * 0.5, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Image(systemName: "mic.fill")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(HomePalette.dim)
                }
            }
            .accessibilityHidden(true)
    }
}

/// A meeting's folder, beside its name in the list.
private struct MeetingFolderChip: View {
    let name: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "folder").font(.system(size: 10.5, weight: .medium))
            Text(name).lineLimit(1)
        }
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(HomePalette.dim)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .frame(maxWidth: 140)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(HomePalette.chip))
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

/// "You" or "Others" with how loud they are, beside a recording's name with Live text on.
private struct MeetingLevelLabel: View {
    let title: String
    let level: Float

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 13)).foregroundStyle(HomePalette.dim)
            MeetingLevelBars(level: level)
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

/// The window's Record button, which turns into Stop, with how long, while a meeting is recorded. It sits in the
/// window's toolbar, on every page.
struct MeetingRecordButton: View {
    let model: HomeViewModel

    var body: some View {
        if let controller = model.meetingsController {
            if let recording = controller.recording {
                Button {
                    model.stopRecording()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "stop.fill").imageScale(.small)
                        Text("Stop")
                        MeetingElapsed(since: recording.startedAt)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Capsule().fill(Color.red))
                    .contentShape(Capsule())
                }
                // Drawn by hand: in the toolbar, macOS draws a prominent button as white glass and drops its red,
                // so Stop read as white on white.
                .buttonStyle(.plain)
                .help("Stops recording and writes the transcript")
            } else {
                Button {
                    model.record()
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(Color.red).frame(width: 8, height: 8)
                        Text("Record")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(!controller.isAvailable)
                .help(
                    controller.isAvailable
                        ? "Records the call going on, or with none your mic and everything the Mac plays"
                        : "Recording meetings needs macOS 14.4 or later"
                )
            }
        }
    }
}

// MARK: - Naming

/// A name asked for in a small dialog: a new folder's, or a new name for a folder, a meeting or a voice in the open
/// meeting.
enum MeetingNaming: Identifiable, Equatable {
    case newFolder
    case folder(UUID, String)
    case meeting(UUID, String)
    case speaker(MeetingSpeaker)

    var id: String {
        switch self {
        case .newFolder: "new"
        case .folder(let id, _): "folder-\(id.uuidString)"
        case .meeting(let id, _): "meeting-\(id.uuidString)"
        case .speaker(let speaker): "speaker-\(speaker.rawValue)"
        }
    }

    var title: String {
        switch self {
        case .newFolder: "New Folder"
        case .folder: "Rename Folder"
        case .meeting: "Rename Meeting"
        case .speaker(let speaker): "Rename \(speaker.name)"
        }
    }

    /// What the field starts with. A voice still known by its number starts empty, to type a name over.
    var current: String {
        switch self {
        case .newFolder: ""
        case .folder(_, let name), .meeting(_, let name): name
        case .speaker(let speaker): speaker.isNamed ? speaker.name : ""
        }
    }

    /// What the dialog says under its title.
    var detail: String? {
        switch self {
        case .speaker(let speaker):
            "Every turn of \(speaker.name) in this meeting takes the new name, in the transcript, talk time and the "
                + "exported file. Type the name of another voice to make them one person."
        default: nil
        }
    }
}

private struct MeetingNamingAlert: ViewModifier {
    @Binding var naming: MeetingNaming?
    let model: HomeViewModel
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(
                naming?.title ?? "",
                isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }),
                presenting: naming
            ) { asked in
                TextField("Name", text: $name)
                Button(asked == .newFolder ? "Create" : "Rename") { save(asked) }
                Button("Cancel", role: .cancel) {}
            } message: { asked in
                if let detail = asked.detail { Text(detail) }
            }
            .onChange(of: naming) { _, asked in
                name = asked?.current ?? ""
            }
    }

    private func save(_ asked: MeetingNaming) {
        switch asked {
        case .newFolder:
            if let id = model.newFolder(named: name) { model.showMeetings(in: id) }
        case .folder(let id, _):
            model.renameFolder(id, to: name)
        case .meeting(let id, _):
            model.renameMeeting(id, to: name)
        case .speaker(let speaker):
            model.renameSpeaker(speaker, to: name)
        }
    }
}

extension View {
    /// Asks for the name `naming` holds, in a dialog, and saves it.
    func meetingNaming(_ naming: Binding<MeetingNaming?>, model: HomeViewModel) -> some View {
        modifier(MeetingNamingAlert(naming: naming, model: model))
    }

    /// A white card, as the transcripts lie on.
    func meetingSheet() -> some View {
        let shape = RoundedRectangle(cornerRadius: HomeMetrics.tileRadius, style: .continuous)
        return frame(maxWidth: .infinity, alignment: .leading)
            .background(HomePalette.card)
            .clipShape(shape)
            .overlay { shape.strokeBorder(HomePalette.edge, lineWidth: 1) }
            .shadow(color: HomePalette.shadow, radius: 12, x: 0, y: 8)
    }
}

/// How meetings are described and deleted in the window.
@MainActor
enum MeetingsUI {
    /// "Today, 14:00–14:42 · 42 min · Zoom"
    static func when(_ meeting: Meeting, model: HomeViewModel) -> String {
        var text = HomeFormat.day(meeting.startedAt, now: Date(), calendar: model.calendar) + ", "
            + meeting.startedAt.formatted(date: .omitted, time: .shortened)
        if let end = meeting.endedAt {
            text += "–" + end.formatted(date: .omitted, time: .shortened)
            text += " · " + MeetingFormat.duration(meeting.duration())
        }
        if let app = meeting.app, app != .mac { text += " · " + app.name }
        return text
    }

    static func confirmDelete(_ meeting: Meeting, model: HomeViewModel) {
        Platform.confirm(
            "Delete “\(meeting.title)”?",
            detail: "Its transcript is deleted from this Mac. This can't be undone."
        ) { model.deleteMeeting(meeting.id) }
    }

    static func confirmDeleteSelectedTurns(model: HomeViewModel) {
        let count = model.selectedTurns.count
        guard count > 0 else { return }
        let question = deleteQuestion(turns: count, pictures: model.picturesOfSelectedTurns.count)
        Platform.confirm(question.title, detail: question.detail) { model.deleteSelectedTurns() }
    }

    /// What Delete asks before deleting selected turns, with the screen pictures under them.
    nonisolated static func deleteQuestion(turns: Int, pictures: Int) -> (title: String, detail: String) {
        let them = turns == 1 ? "it" : "them"
        let what = switch pictures {
        case 0: "What was said in \(them) is"
        case 1: "What was said in \(them) and the screen picture under \(them) are"
        default: "What was said in \(them) and the \(pictures.formatted()) screen pictures under \(them) are"
        }
        return (
            turns == 1 ? "Delete 1 turn?" : "Delete \(turns.formatted()) turns?",
            "\(what) deleted from this meeting. This can't be undone."
        )
    }

    static func confirmDelete(_ folder: MeetingFolder, model: HomeViewModel) {
        let count = model.meetingCount(in: folder.id)
        Platform.confirm(
            "Delete the folder “\(folder.name)”?",
            detail: count == 0 ? "It holds no meetings." : "Its meetings stay, in All Meetings."
        ) { model.deleteFolder(folder.id) }
    }
}

/// A picture of the call's window under the turn it was taken in: a small picture with its time, which grows when
/// clicked. Once the picture was deleted, or when it was taken on another Mac, a mark with its time shows the text read
/// in it instead.
private struct MeetingPictureMark: View {
    static let width: CGFloat = 132
    static let height: CGFloat = 76

    let picture: MeetingPicture
    let file: URL?
    @State private var isShown = false
    @State private var thumbnail: NSImage?

    var body: some View {
        Button { isShown.toggle() } label: {
            if file != nil {
                pictureLabel
            } else {
                textLabel
            }
        }
        .buttonStyle(.plain)
        .help(file == nil ? "What was on screen" : "The screen at this moment")
        .accessibilityLabel(
            (file == nil ? "What was on screen at " : "Picture of the screen at ") + MeetingFormat.clock(picture.at)
        )
        .task(id: file) { thumbnail = file.flatMap { Self.thumbnail(of: $0) } }
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            if let file, let image = NSImage(contentsOf: file) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 900, maxHeight: 600)
                    .padding(10)
            } else {
                ScrollView {
                    Text(picture.text)
                        .font(.system(size: 13))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
                .frame(width: 380, height: 260)
            }
        }
    }

    private var pictureLabel: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return ZStack(alignment: .bottomLeading) {
            shape.fill(HomePalette.hover)
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: Self.width, height: Self.height)
            }
            Text(MeetingFormat.clock(picture.at))
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(.black.opacity(0.55)))
                .padding(5)
        }
        .frame(width: Self.width, height: Self.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(HomePalette.edge, lineWidth: 1) }
        .contentShape(shape)
    }

    private var textLabel: some View {
        Label(MeetingFormat.clock(picture.at), systemImage: "text.viewfinder")
            .font(.system(size: 11.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(HomePalette.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(HomePalette.accentPale))
    }

    /// A small copy of the picture, decoded at the size it is shown rather than whole.
    private static func thumbnail(of file: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(width * 2),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
    }
}
#endif
