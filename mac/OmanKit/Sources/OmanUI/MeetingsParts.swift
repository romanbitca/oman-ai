#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// Who talked how long, board 4: a name with its minutes and share per side, then one bar split by share. Each side
/// keeps one colour, by who it is, and pointing at its name or its part of the bar brings it forward.
struct MeetingTalkTimeView: View {
    let times: [MeetingTalkTime]
    @State private var pointed: MeetingSpeaker?

    private static let gap: CGFloat = 2
    private static let barHeight: CGFloat = 8
    /// The bar answers the pointer a little above and below it, as it is thin.
    private static let reach: CGFloat = 20
    /// The narrowest part, so that a side that barely spoke can still be pointed at.
    private static let narrowest: CGFloat = 4
    /// Room around a name, for its highlight.
    private static let legendInset: CGFloat = 8

    private func color(_ slot: Int?) -> Color {
        guard let slot, HomePalette.voices.indices.contains(slot) else { return HomePalette.soft }
        return HomePalette.voices[slot]
    }

    /// Every side shows fully, unless the pointer is on another.
    private func opacity(_ speaker: MeetingSpeaker) -> Double {
        pointed == nil || pointed == speaker ? 1 : 0.3
    }

    private func help(_ time: MeetingTalkTime, percent: Int) -> String {
        "\(time.speaker.name) · \(MeetingFormat.duration(time.seconds)) · \(percent)%"
    }

    var body: some View {
        let percents = MeetingTalkTime.percents(of: times)
        let slots = MeetingTalkTime.colors(of: times, count: HomePalette.voices.count)
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 2, lineSpacing: 4) {
                Text("Talk time")
                    .font(.subheadline.weight(.semibold))
                    .padding(.vertical, 3)
                    .padding(.leading, Self.legendInset)
                    .padding(.trailing, 6)
                ForEach(Array(times.enumerated()), id: \.offset) { index, time in
                    legend(time, percent: percents[index], color: color(slots[index]))
                }
            }
            // A name's highlight reaches past its swatch, so names on a second line start under the title.
            .padding(.leading, -Self.legendInset)
            bar(slots: slots, percents: percents)
        }
        .animation(.easeOut(duration: 0.15), value: pointed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Talk time: \(MeetingTalkTime.summary(of: times))")
    }

    private func legend(_ time: MeetingTalkTime, percent: Int, color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(color)
                .frame(width: 10, height: 10)
            Text(time.speaker.name)
                .font(.subheadline)
            Text("\(MeetingFormat.duration(time.seconds)) · \(percent)%")
                .font(.subheadline)
                .foregroundStyle(HomePalette.dim)
                .monospacedDigit()
        }
        .padding(.horizontal, Self.legendInset)
        .padding(.vertical, 3)
        .background(Capsule().fill(pointed == time.speaker ? HomePalette.hover : Color.clear))
        .opacity(opacity(time.speaker))
        .contentShape(Capsule())
        .onHover { inside in
            if inside {
                pointed = time.speaker
            } else if pointed == time.speaker {
                pointed = nil
            }
        }
        .help(help(time, percent: percent))
    }

    private func bar(slots: [Int?], percents: [Int]) -> some View {
        GeometryReader { proxy in
            // A side with no talk has no part.
            let shown = times.indices.filter { times[$0].share > 0 }
            let room = max(proxy.size.width - CGFloat(max(shown.count - 1, 0)) * Self.gap, 0)
            let widths = Self.widths(of: shown.map { times[$0].share }, room: room, narrowest: Self.narrowest)
            HStack(spacing: Self.gap) {
                ForEach(Array(shown.enumerated()), id: \.element) { position, index in
                    Rectangle()
                        .fill(color(slots[index]))
                        .frame(width: widths[position])
                        .opacity(opacity(times[index].speaker))
                        .help(help(times[index], percent: percents[index]))
                }
            }
            .frame(width: proxy.size.width, height: Self.barHeight, alignment: .leading)
            .clipShape(Capsule())
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    let found = Self.part(at: point.x, widths: widths, gap: Self.gap)
                    pointed = found.map { times[shown[$0]].speaker }
                case .ended:
                    pointed = nil
                }
            }
        }
        .frame(height: Self.reach)
        .padding(.vertical, -(Self.reach - Self.barHeight) / 2)
    }

    /// Each part's width, by its share of `room`: the narrowest at least `narrowest` wide, taken from the widest.
    nonisolated static func widths(of shares: [Double], room: CGFloat, narrowest: CGFloat) -> [CGFloat] {
        var widths = shares.map { CGFloat($0) * room }
        let narrow = widths.indices.filter { widths[$0] < narrowest }
        let added = narrow.reduce(CGFloat(0)) { $0 + narrowest - widths[$1] }
        for index in narrow { widths[index] = narrowest }
        if added > 0, let widest = widths.indices.max(by: { widths[$0] < widths[$1] }) {
            widths[widest] = max(widths[widest] - added, narrowest)
        }
        return widths
    }

    /// The part under the pointer at `x`, the gap after a part counting as the part.
    nonisolated static func part(at x: CGFloat, widths: [CGFloat], gap: CGFloat) -> Int? {
        guard !widths.isEmpty else { return nil }
        var end: CGFloat = 0
        for (index, width) in widths.enumerated() {
            end += width + gap
            if x < end { return index }
        }
        return widths.count - 1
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
struct MeetingPageBar<Trailing: View>: View {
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
struct MeetingHeading<Extra: View>: View {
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
        let offer = model.folderOffer(for: meeting.id)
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
                    // The details keep their room; a folder offered beside them says less instead.
                    .layoutPriority(1)
                Spacer(minLength: 8)
                extra
                if let offer {
                    MeetingSuggestionChip(offer: offer) {
                        model.fileSuggested(meeting.id)
                    }
                }
                MeetingFolderPicker(model: model, meeting: meeting)
            }
            if let reason = offer?.reason {
                Text(reason)
                    .font(.system(size: 12.5))
                    .foregroundStyle(HomePalette.soft)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

extension MeetingHeading where Extra == EmptyView {
    init(model: HomeViewModel, meeting: Meeting, detail: String) {
        self.init(model: model, meeting: meeting, detail: detail) { EmptyView() }
    }
}

/// The folder a meeting is in, to choose another. A pop-up is as wide as its longest name, so a long one is cut
/// to 180 points rather than pushing the meeting's details out of the heading.
private struct MeetingFolderPicker: View {
    let model: HomeViewModel
    let meeting: Meeting

    var body: some View {
        CappedWidth(maxWidth: 180) {
            Picker("Folder", selection: Binding(
                get: { meeting.folderID },
                set: { model.moveMeeting(meeting.id, to: $0) }
            )) {
                Label("Unfiled", systemImage: "tray").tag(UUID?.none)
                ForEach(model.folders) { folder in
                    Label(folder.name, systemImage: "folder").tag(UUID?.some(folder.id))
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
        .help("The meeting's folder")
    }
}

/// Its one view at its natural width, up to `maxWidth`, whatever room it is offered; past that it gets `maxWidth`,
/// where text in it ends in "…".
struct CappedWidth: Layout {
    var maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let width = min(view.sizeThatFits(.unspecified).width, maxWidth)
        let height = view.sizeThatFits(ProposedViewSize(width: width, height: proposal.height)).height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: bounds.origin, anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

/// "…": rename, move or delete the meeting.
struct MeetingMoreMenu: View {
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
struct MeetingMenuItems: View {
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
            Text("Unfiled").tag(UUID?.none)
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
struct MeetingNote<Actions: View>: View {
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
struct MeetingDownloadNote: View {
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
                    // A call in a browser that nothing named, or the whole Mac.
                    Image(systemName: app?.id == MeetingApp.browserID ? "globe" : "mic.fill")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(HomePalette.dim)
                }
            }
            .accessibilityHidden(true)
    }
}

/// A meeting's folder, beside its name in the list.
struct MeetingFolderChip: View {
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
    /// A new folder for the meetings selected in the list.
    case newFolderForSelection
    case folder(UUID, String)
    case meeting(UUID, String)
    case speaker(MeetingSpeaker)

    var id: String {
        switch self {
        case .newFolder: "new"
        case .newFolderForSelection: "new-for-selection"
        case .folder(let id, _): "folder-\(id.uuidString)"
        case .meeting(let id, _): "meeting-\(id.uuidString)"
        case .speaker(let speaker): "speaker-\(speaker.rawValue)"
        }
    }

    var title: String {
        switch self {
        case .newFolder, .newFolderForSelection: "New Folder"
        case .folder: "Rename Folder"
        case .meeting: "Rename Meeting"
        case .speaker(let speaker): "Rename \(speaker.name)"
        }
    }

    /// What the field starts with. A voice still known by its number starts empty, to type a name over.
    var current: String {
        switch self {
        case .newFolder, .newFolderForSelection: ""
        case .folder(_, let name), .meeting(_, let name): name
        case .speaker(let speaker): speaker.isNamed ? speaker.name : ""
        }
    }

    /// What the dialog says under its title.
    var detail: String? {
        switch self {
        case .newFolderForSelection:
            "The selected meetings go into it."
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
                Button(asked == .newFolder || asked == .newFolderForSelection ? "Create" : "Rename") { save(asked) }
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
            if let id = model.newFolder(named: name) { model.showMeetings(.folder(id)) }
        case .newFolderForSelection:
            model.moveSelectedMeetings(toNewFolderNamed: name)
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

    /// A white card, as the transcripts lie on. Its shadow is the card's alone, and nothing on it is clipped: what lies
    /// on it keeps clear of its corners. A clip and a shadow over a whole transcript made AppKit put each text view on
    /// it in a layer as tall as the transcript, all drawn again for each step of a scroll (KNOWN_ISSUES.md, 2026-12-17).
    func meetingSheet() -> some View {
        let shape = RoundedRectangle(cornerRadius: HomeMetrics.tileRadius, style: .continuous)
        return frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(HomePalette.card).shadow(color: HomePalette.shadow, radius: 12, x: 0, y: 8)
            }
            .overlay { shape.strokeBorder(HomePalette.edge, lineWidth: 1) }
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

    static func confirmDeleteSelectedMeetings(model: HomeViewModel) {
        let count = model.selectedMeetings.count
        guard count > 0 else { return }
        Platform.confirm(
            count == 1 ? "Delete 1 meeting?" : "Delete \(count.formatted()) meetings?",
            detail: "\(count == 1 ? "Its transcript is" : "Their transcripts are") deleted from this Mac. This can't be undone."
        ) { model.deleteSelectedMeetings() }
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
        let count = model.meetingCount(.folder(folder.id))
        Platform.confirm(
            "Delete the folder “\(folder.name)”?",
            detail: count == 0 ? "It holds no meetings." : "Its meetings stay, in Unfiled."
        ) { model.deleteFolder(folder.id) }
    }
}
#endif
