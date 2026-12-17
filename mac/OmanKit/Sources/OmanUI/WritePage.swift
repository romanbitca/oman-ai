#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The Write page: the action at the top, the person's text on the left, the result on the right, and one bar under
/// them to describe a change. It is a page to go to and come back from, as a meeting is: the link at the top leads
/// back, and the sidebar keeps the page it was opened from.
struct WritePage: View {
    @Bindable var model: HomeViewModel
    @Bindable var write: WriteModel
    let layout: HomeLayout

    /// Room kept under the columns for the bar that floats over the page's foot.
    private static let barRoom: CGFloat = 84

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WriteBackLink(title: backTitle) { model.closeWrite() }
                .padding(.bottom, 4)
            WriteTitleLayout {
                Text("Write")
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.4)
                    .lineLimit(1)
                    .fixedSize()
                WriteActionSwitch(write: write)
                WriteStylePicker(write: write)
            }
            .padding(.bottom, 14)
            WriteColumns(write: write)
        }
        .padding(.horizontal, HomeMetrics.sideMargin)
        .padding(.top, 6)
        .padding(.bottom, Self.barRoom)
        .frame(maxWidth: HomeMetrics.maxContentWidth, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            WriteDescribeBar(write: write)
                .padding(.horizontal, HomeMetrics.sideMargin + 40)
                .padding(.bottom, 18)
                .frame(maxWidth: HomeMetrics.maxContentWidth)
        }
        .foregroundStyle(HomePalette.ink)
        .background(HomePalette.page)
        .withoutSystemWritingTools()
    }

    /// The page Write was opened from, or the meeting open there.
    private var backTitle: String {
        guard model.page == .meetings else { return model.page.title }
        if let meeting = model.openMeeting { return meeting.title }
        return layout == .tabs ? HomeViewModel.Page.meetings.title : model.meetingsTitle
    }
}

/// The toolbar's Write, beside Record.
struct WriteToolbarButton: View {
    let model: HomeViewModel

    var body: some View {
        Button {
            model.openWrite()
        } label: {
            Label("Write", systemImage: "square.and.pencil")
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(.bordered)
        .help("Proofread, rewrite or explain a text, or describe one to write")
    }
}

/// Back to the page Write was opened from.
private struct WriteBackLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                Text(title).lineLimit(1)
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(HomePalette.accent)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("[", modifiers: .command)
        .frame(height: 30)
        .help("Back to \(title)")
    }
}

/// The title on the left, the style on the right, and the switch between them: in the middle of the row where there
/// is room, else as near the middle as fits.
private struct WriteTitleLayout: Layout {
    var spacing: CGFloat = 16

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? HomeMetrics.maxContentWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let title = subviews[0].sizeThatFits(.unspecified)
        let style = subviews[2].sizeThatFits(.unspecified)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(title))
        subviews[2].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: ProposedViewSize(style))
        let left = bounds.minX + title.width + spacing
        let right = bounds.maxX - style.width - spacing
        let wanted = subviews[1].sizeThatFits(.unspecified)
        let width = max(min(wanted.width, right - left), 0)
        let x = min(max(bounds.midX - width / 2, left), right - width)
        subviews[1].place(
            at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(width: width, height: wanted.height)
        )
    }
}

/// Proofread, Rewrite, Explain and the person's own actions as one switch: picking one runs it on the text, and
/// another changes the result at once.
private struct WriteActionSwitch: View {
    @Bindable var write: WriteModel

    var body: some View {
        HStack(spacing: 2) {
            segment("Proofread", .proofread, help: "Correct mistakes and nothing else")
            segment("Rewrite", .rewrite, help: "Write it again, in the style on the right")
            segment("Explain", .explain, help: "See how a reader will understand your text")
            if !write.panel.customActions.isEmpty {
                actionsMenu
            }
        }
        .padding(3)
        .background(Capsule().fill(HomePalette.chip))
        .disabled(!write.hasText)
    }

    private func segment(_ title: String, _ action: WriteModel.Action, help: String) -> some View {
        let isOn = write.action == action
        return Button {
            withAnimation(.easeOut(duration: 0.18)) { write.run(action) }
        } label: {
            WriteSegmentLabel(title: title, isOn: isOn)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// The person's own actions, named by the one picked.
    private var actionsMenu: some View {
        let picked = write.customAction
        return Menu {
            ForEach(write.panel.customActions) { custom in
                Button(custom.displayName) {
                    withAnimation(.easeOut(duration: 0.18)) { write.run(custom) }
                }
                .help(custom.instruction)
            }
        } label: {
            WriteSegmentLabel(title: picked?.displayName ?? "Actions", isOn: picked != nil, showsMenu: true)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Your own actions, from Settings › Actions")
        .accessibilityAddTraits(picked != nil ? .isSelected : [])
    }
}

/// A segment of the switch: white under the action on show.
private struct WriteSegmentLabel: View {
    let title: String
    let isOn: Bool
    var showsMenu = false

    var body: some View {
        HStack(spacing: 5) {
            if showsMenu {
                // An action's own name can be long: it gives way when the row is short of room.
                Text(title).lineLimit(1).truncationMode(.tail).frame(maxWidth: 140)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            } else {
                Text(title).lineLimit(1).fixedSize()
            }
        }
        .font(.system(size: 13.5, weight: .medium))
        .foregroundStyle(isOn ? HomePalette.ink : HomePalette.dim)
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background {
            if isOn {
                Capsule().fill(HomePalette.chipOn).shadow(color: .black.opacity(0.14), radius: 1.5, y: 1)
            }
        }
        .contentShape(Capsule())
    }
}

/// The style the result is written in. Picking another while a result is on show writes it again.
private struct WriteStylePicker: View {
    @Bindable var write: WriteModel

    var body: some View {
        HStack(spacing: 8) {
            Text("Style")
                .font(.system(size: 13))
                .foregroundStyle(HomePalette.soft)
            Picker("Style", selection: Binding(get: { write.panel.selectedStyleID }, set: { write.chooseStyle($0) })) {
                Text("As written").tag(UUID?.none)
                if !write.panel.styles.isEmpty {
                    Divider()
                }
                ForEach(write.panel.styles) { style in
                    Text(style.name).tag(UUID?.some(style.id))
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        }
        .help("As written keeps your own voice. A style writes as you do in it, from your messages in Settings › Styles.")
    }
}

// MARK: - The columns

/// The person's text on the left and the result on the right, on one card.
private struct WriteColumns: View {
    @Bindable var write: WriteModel

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HomeMetrics.tileRadius, style: .continuous)
        HStack(spacing: 0) {
            WriteTextColumn(write: write)
            Rectangle().fill(HomePalette.line).frame(width: 1)
            WriteResultColumn(write: write)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HomePalette.card)
        .clipShape(shape)
        .overlay { shape.strokeBorder(HomePalette.edge, lineWidth: 1) }
        .shadow(color: HomePalette.shadow, radius: 10, x: 0, y: 6)
    }
}

private enum WriteMetrics {
    static let inset: CGFloat = 20
    static let buttonsInset: CGFloat = 14
    static let textSize: CGFloat = 15
    static let lineSpacing: CGFloat = 4
    /// What a text view leaves before a line's first letter.
    static let editorPadding: CGFloat = 5
}

/// A column's heading, with what it counts on the right.
private struct WriteColumnHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(HomePalette.dim)
            Spacer(minLength: 8)
            trailing
                .font(.system(size: 13))
                .foregroundStyle(HomePalette.soft)
                .monospacedDigit()
        }
        .frame(height: 20)
        .padding(.horizontal, WriteMetrics.inset)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }
}

/// Your Text: typed, pasted or said straight into it.
private struct WriteTextColumn: View {
    @Bindable var write: WriteModel
    @FocusState private var isEditing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WriteColumnHeading(title: "Your Text") { counter }
            TextEditor(text: $write.text)
                .font(.system(size: WriteMetrics.textSize))
                .lineSpacing(WriteMetrics.lineSpacing)
                .scrollContentBackground(.hidden)
                .focused($isEditing)
                .padding(.horizontal, WriteMetrics.inset - WriteMetrics.editorPadding)
                .overlay(alignment: .topLeading) {
                    if write.text.isEmpty {
                        Text("Type or paste your text, or dictate it")
                            .font(.system(size: WriteMetrics.textSize))
                            .foregroundStyle(HomePalette.soft)
                            .padding(.leading, WriteMetrics.inset)
                            .allowsHitTesting(false)
                    }
                }
            if let problem = write.dictation.problem {
                Text(problem)
                    .font(.system(size: 12))
                    .foregroundStyle(HomePalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, WriteMetrics.inset)
                    .padding(.top, 8)
            }
            ViewThatFits(in: .horizontal) {
                textButtons(compact: false)
                textButtons(compact: true)
            }
            .padding(.horizontal, WriteMetrics.buttonsInset)
            .padding(.top, 10)
            .padding(.bottom, WriteMetrics.buttonsInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            if write.text.isEmpty { isEditing = true }
        }
    }

    /// Dictate, Paste and Clear; Dictate as its symbol alone when the column is narrow.
    private func textButtons(compact: Bool) -> some View {
        HStack(spacing: 8) {
            if write.dictation.isAvailable {
                dictateButton(compact: compact)
            }
            Button("Paste") { write.paste() }
                .help("Put the clipboard's text here, in place of what is here")
            Button("Clear") { write.clear() }
                .disabled(write.text.isEmpty)
                .help("Empty this side")
            Spacer(minLength: 0)
        }
        .buttonStyle(.bordered)
    }

    /// How many words, or while dictating, the microphone's level and how long it has listened.
    @ViewBuilder private var counter: some View {
        let dictation = write.dictation
        if dictation.isActive {
            HStack(spacing: 8) {
                WriteLevelBars(level: dictation.level, isListening: dictation.phase == .listening)
                TimelineView(.periodic(from: dictation.listeningSince ?? .now, by: 1)) { context in
                    Text(DictationPillView.elapsed(from: dictation.listeningSince, to: context.date))
                }
            }
        } else if write.hasText {
            let words = DictationCount.words(in: write.text)
            Text(words == 1 ? "1 word" : "\(words.formatted()) words")
        }
    }

    private func dictateButton(compact: Bool) -> some View {
        let dictation = write.dictation
        return Button {
            dictation.toggle()
        } label: {
            if dictation.isActive {
                Label {
                    Text("Stop")
                } icon: {
                    Image(systemName: "stop.fill").foregroundStyle(Color.red)
                }
            } else {
                Label("Dictate", systemImage: "mic")
            }
        }
        .labelStyle(WriteButtonLabelStyle(compact: compact, keepsIcon: true))
        .disabled(dictation.phase == .finishing)
        .help(dictation.isActive ? "Stop dictating. The words stay here." : "Say your text. It goes in after what is here.")
    }
}

/// The microphone's level as a few red bars.
private struct WriteLevelBars: View {
    let level: Float
    let isListening: Bool

    private static let heights: [CGFloat] = [0.45, 0.8, 0.55, 1, 0.7, 0.9, 0.5]

    var body: some View {
        let amplitude = isListening ? DictationWave.amplitude(forLevel: level) : 0.12
        HStack(spacing: 2) {
            ForEach(Self.heights.indices, id: \.self) { index in
                Capsule()
                    .fill(Color.red)
                    .frame(width: 2.5, height: 3 + 13 * Self.heights[index] * amplitude)
            }
        }
        .frame(height: 16)
        .animation(.easeOut(duration: 0.1), value: level)
        .accessibilityHidden(true)
    }
}

/// The result: being written, written with its changes marked, or why it couldn't be.
private struct WriteResultColumn: View {
    @Bindable var write: WriteModel
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private var panel: PanelViewModel { write.panel }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WriteColumnHeading(title: "Result") { counter }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if let notice = panel.notice {
                Text(notice)
                    .font(.system(size: 12))
                    .foregroundStyle(HomePalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, WriteMetrics.inset)
                    .padding(.top, 8)
            }
            buttons
                .padding(.horizontal, WriteMetrics.buttonsInset)
                .padding(.top, 10)
                .padding(.bottom, WriteMetrics.buttonsInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var counter: some View {
        if write.isWorking {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Writing…")
            }
        } else if panel.copiedResult {
            Label("Copied", systemImage: "checkmark")
        } else if write.hasResult, let count = write.changeCount {
            Text(count == 0 ? "No changes" : count == 1 ? "1 change" : "\(count.formatted()) changes")
        }
    }

    @ViewBuilder private var content: some View {
        if write.isWorking {
            ScrollView(.vertical) {
                Text(panel.draft.isEmpty ? " " : panel.draft)
                    .font(.system(size: WriteMetrics.textSize))
                    .lineSpacing(WriteMetrics.lineSpacing)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, WriteMetrics.inset)
            }
            .modifier(WriteFollowsNewLines())
        } else if write.hasResult {
            ScrollView(.vertical) {
                resultText
                    .font(.system(size: WriteMetrics.textSize))
                    .lineSpacing(WriteMetrics.lineSpacing)
                    .foregroundStyle(panel.showOriginal ? HomePalette.dim : HomePalette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, WriteMetrics.inset)
                    .padding(.bottom, 8)
            }
        } else if write.hasFailed {
            Label(panel.errorMessage ?? "Something went wrong.", systemImage: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 14))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, WriteMetrics.inset)
        } else {
            VStack(spacing: 6) {
                Text("The result shows here")
                    .font(.system(size: 17, weight: .semibold))
                Text("Pick an action above, or describe your change below.")
                    .font(.system(size: 14))
                    .foregroundStyle(HomePalette.dim)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// A proofread's changes are marked; with the original on show, the words they replaced are struck through
    /// beside them. Any other result is plain, or with the original on show, the text it was made from.
    @ViewBuilder private var resultText: some View {
        if panel.offersChanges, let changes = panel.proofreadChanges {
            if panel.showChanges {
                // The old words are on show too, so a selection would mix both texts. Copy gives the result.
                Text(marked(changes, showingOldWords: true))
                    .accessibilityLabel(changes.spoken)
            } else {
                // Only the corrected text is on show, so selecting and copying it gives exactly the result.
                Text(marked(changes, showingOldWords: false)).textSelection(.enabled)
            }
        } else if panel.showOriginal, panel.offersOriginal {
            Text(panel.originalText ?? "").textSelection(.enabled)
        } else {
            Text(panel.draft).textSelection(.enabled)
        }
    }

    private func marked(_ changes: TextChanges, showingOldWords: Bool) -> AttributedString {
        changes.marked(
            showingOldWords: showingOldWords, underliningNewWords: differentiateWithoutColor,
            newWordTint: HomePalette.accentPale
        )
    }

    @ViewBuilder private var buttons: some View {
        if write.isWorking {
            Button("Stop") { write.stop() }
                .buttonStyle(.bordered)
                .help("Stop writing. No result is kept.")
        } else if write.hasResult {
            if write.isOnlyToRead {
                copyButton
            } else {
                // One row as long as it fits, with Try Again as its symbol when room is short. At the narrowest,
                // Show Original goes over the buttons, which stay level with those under the text.
                ViewThatFits(in: .horizontal) {
                    resultRow(compact: false)
                    resultRow(compact: true)
                    VStack(alignment: .trailing, spacing: 8) {
                        originalButton
                        HStack(spacing: 8) {
                            resultButtons(compact: true)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        } else if write.hasFailed {
            HStack(spacing: 8) {
                Button("Try Again") { write.tryAgain() }
                    .buttonStyle(.borderedProminent)
                if panel.offersSettings {
                    Button("Open Settings") { panel.openSettings() }
                        .buttonStyle(.bordered)
                }
            }
        } else {
            // The row keeps its height, so the result's place doesn't change when one comes.
            Button("Copy") {}
                .buttonStyle(.bordered)
                .hidden()
                .accessibilityHidden(true)
        }
    }

    private var copyButton: some View {
        Button("Copy") { write.copy() }
            .buttonStyle(.borderedProminent)
            .help("Copy the result")
    }

    private func resultRow(compact: Bool) -> some View {
        HStack(spacing: 8) {
            resultButtons(compact: compact)
            Spacer(minLength: 8)
            originalButton
        }
    }

    @ViewBuilder private func resultButtons(compact: Bool) -> some View {
        copyButton
        Button("Replace") { write.replace() }
            .buttonStyle(.bordered)
            .help("Make the result your text, ready for another pass")
        Button { write.tryAgain() } label: {
            Label("Try Again", systemImage: "arrow.clockwise")
                .labelStyle(WriteButtonLabelStyle(compact: compact, keepsIcon: false))
        }
        .buttonStyle(.bordered)
        .help(compact ? "Try Again: write another version" : "Write another version")
    }

    @ViewBuilder private var originalButton: some View {
        if write.offersOriginal {
            Button(write.showsOriginal ? "Hide Original" : "Show Original") { write.toggleOriginal() }
                .buttonStyle(.link)
                .help(panel.offersChanges ? "Show the words the proofread replaced" : "Show the text the result was made from")
        }
    }
}

/// A button's words with or without its symbol, or its symbol alone where the row is short of room. VoiceOver reads
/// the words either way.
private struct WriteButtonLabelStyle: LabelStyle {
    let compact: Bool
    /// Whether the words come with the symbol when there is room, as Dictate's do; Try Again's are words alone.
    let keepsIcon: Bool

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if compact {
            Label(configuration).labelStyle(.iconOnly)
        } else if keepsIcon {
            Label(configuration).labelStyle(.titleAndIcon)
        } else {
            Label(configuration).labelStyle(.titleOnly)
        }
    }
}

/// While a result is written, it starts under the heading, and once it is longer than the pane its newest line stays in
/// sight. Before macOS 15 it only starts at the top.
private struct WriteFollowsNewLines: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content
                .defaultScrollAnchor(.top, for: .alignment)
                .defaultScrollAnchor(.bottom, for: .sizeChanges)
        } else {
            content
        }
    }
}

// MARK: - Describe your change

/// The bar that floats over the page's foot: a change described, typed or said, for the result on show, or for the
/// text before there is one.
private struct WriteDescribeBar: View {
    @Bindable var write: WriteModel

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(prompt, text: $write.describe, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(1...4)
                .onSubmit { write.sendDescription() }
                .padding(.vertical, 8)
            if write.describeDictation.isAvailable {
                microphoneButton
            }
            sendButton
        }
        .padding(.leading, 18)
        .padding(.trailing, 7)
        .padding(.vertical, 6)
        .writeBarSurface()
    }

    private var prompt: String {
        write.hasText || write.hasResult ? "Describe your change" : "Describe what to write"
    }

    private var microphoneButton: some View {
        let dictation = write.describeDictation
        let isOn = dictation.isActive
        return Button {
            dictation.toggle()
        } label: {
            Image(systemName: isOn ? "mic.fill" : "mic")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isOn ? Color.red : HomePalette.dim)
                .symbolEffect(.pulse, isActive: dictation.phase == .listening)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .padding(.bottom, 5)
        .disabled(dictation.phase == .finishing)
        .help(isOn ? "Stop dictating. The words stay here to read before you send them." : "Say your change")
        .accessibilityLabel(isOn ? "Stop Dictating" : "Dictate")
    }

    private var sendButton: some View {
        Button {
            write.sendDescription()
        } label: {
            Image(systemName: "arrow.up")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(write.canDescribe ? HomePalette.accent : HomePalette.accentSoft))
        }
        .buttonStyle(.plain)
        .disabled(!write.canDescribe)
        .help("Send")
        .accessibilityLabel("Send")
    }
}

extension View {
    /// Glass for the bar that floats over the page, on macOS 26 and later; a white bar with a soft shadow before.
    @ViewBuilder
    fileprivate func writeBarSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(HomePalette.card, in: shape)
                .overlay { shape.strokeBorder(HomePalette.edge, lineWidth: 1) }
                .shadow(color: HomePalette.shadow, radius: 10, x: 0, y: 4)
        }
    }
}
#endif
