#if os(macOS)
import AppKit
import ImageIO
import OmanCore
import SwiftUI

/// A meeting's page: its transcript, to copy whole or a turn at a time.
struct MeetingPage: View {
    @Bindable var model: HomeViewModel
    let meeting: Meeting
    let layout: HomeLayout
    @Binding var naming: MeetingNaming?
    /// Don't Ask Again on the offer of the Chrome extension, kept on this Mac.
    @AppStorage("meetingNamesHintDismissed") private var namesHintDismissed = false
    /// When the browser extension was last heard from, read from its file once for the page, not each time the page
    /// is drawn; nil until then.
    @State private var extensionHeard: Date?? = nil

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
                        // Narrower while selecting, so the selection's four buttons fit beside it in a narrow window.
                        HomeSearchField(text: $model.transcriptSearch, width: model.isSelectingTurns ? 140 : 180)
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
                    if !model.openTalkTime.isEmpty {
                        MeetingTalkTimeView(times: model.openTalkTime)
                            .padding(.bottom, 16)
                    }
                    if !namesHintDismissed, let heard = extensionHeard,
                       MeetingNamesHint.applies(to: meeting, turns: model.openTurns, lastHeard: heard) {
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
        .task(id: meeting.id) {
            guard !namesHintDismissed, meeting.app == .meet || meeting.app == .teams else { return }
            extensionHeard = .some(await Self.extensionLastHeard())
        }
    }

    /// Read off the main thread, as it opens a file.
    nonisolated private static func extensionLastHeard() async -> Date? {
        MeetSpeechLog.standard.lastHeard()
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

    /// In place of the page's buttons while turns are selected: how many, Open in Write, Delete and Done.
    @ViewBuilder private var selectingButtons: some View {
        let count = model.selectedTurns.count
        Text(count == 0 ? "No turns selected" : count == 1 ? "1 turn selected" : "\(count.formatted()) turns selected")
            .font(.system(size: 13))
            .monospacedDigit()
            .foregroundStyle(HomePalette.soft)
            .lineLimit(1)
            .fixedSize()
        Button("Open in Write") { model.openSelectedTurnsInWrite() }
            .buttonStyle(.bordered)
            .disabled(count == 0)
            .help("Proofread, rewrite or explain what was said in the selected turns, on the Write page")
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
                .equatable()
                .id(shown.id)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .meetingSheet()
    }
}

/// One turn of a transcript: when it was said, who said it, and what, with a Copy button under the pointer. While
/// turns are selected, a circle before it shows whether it is, and a click anywhere on it selects it or lets it go.
/// It keeps its own hover, so the pointer moving along the transcript redraws two rows, not the page, and it is drawn
/// again only when what it shows changed.
struct MeetingTurnRow: View, Equatable {
    let shown: HomeViewModel.ShownTurn
    let timeWidth: CGFloat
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
    @State private var isHovered = false
    @State private var isNameHovered = false

    /// What the row shows. Its actions are left out: they act on the same turn, and whether it can be renamed
    /// follows from who said it.
    nonisolated static func == (lhs: MeetingTurnRow, rhs: MeetingTurnRow) -> Bool {
        lhs.shown == rhs.shown && lhs.timeWidth == rhs.timeWidth && lhs.isLit == rhs.isLit
            && lhs.isCopied == rhs.isCopied && lhs.pictures == rhs.pictures && lhs.isSelecting == rhs.isSelecting
            && lhs.isSelected == rhs.isSelected
    }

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
        .onHover { isHovered = $0 }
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

    /// Small copies already made, so a turn scrolled back into view doesn't decode its picture again.
    @MainActor private static let thumbnails: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 300
        return cache
    }()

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
        .task(id: file) { await showThumbnail() }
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

    private func showThumbnail() async {
        guard let file else {
            thumbnail = nil
            return
        }
        if let kept = Self.thumbnails.object(forKey: file as NSURL) {
            thumbnail = kept
            return
        }
        guard let made = await Self.thumbnail(of: file, pixels: Int(Self.width * 2)) else { return }
        Self.thumbnails.setObject(made, forKey: file as NSURL)
        thumbnail = made
    }

    /// A small copy of the picture, decoded at the size it is shown rather than whole, off the main thread.
    nonisolated private static func thumbnail(of file: URL, pixels: Int) async -> sending NSImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
    }
}
#endif
