import SwiftUI

struct PanelHomeView: View {
    @Bindable var model: PanelViewModel
    #if os(iOS)
    @FocusState private var isTyping: Bool
    #endif

    var body: some View {
        PanelScrollArea {
            VStack(alignment: .leading, spacing: PanelMetrics.gap) {
                GlassTile(id: LiquidID.header) { header }

                PanelInputField(
                    symbol: "sparkle",
                    prompt: "Describe your change",
                    text: $model.instruction,
                    dictation: model.dictation,
                    field: .instruction
                ) {
                    model.rewrite()
                }

                HStack(spacing: PanelMetrics.gap) {
                    ActionCard(title: "Proofread", symbol: "text.magnifyingglass") { model.proofread() }
                    ActionCard(title: "Rewrite", symbol: "arrow.trianglehead.2.clockwise") { model.rewrite() }
                    ActionCard(title: "Explain", symbol: "lightbulb") { model.explain() }
                        .help("See how a reader will understand your text")
                }

                if !model.customActions.isEmpty {
                    CustomActionsRow(actions: model.customActions) { model.runCustomAction($0) }
                }

                PanelControlsGroup {
                    StyleChipsView(
                        styles: model.styles,
                        selectedID: model.selectedStyleID,
                        onSelect: { model.selectStyle($0) },
                        onCreate: { model.openSettings() }
                    )

                    ContextSectionView(model: model)
                }

                composeRow

                #if os(macOS)
                if let meetings = model.meetings, meetings.isAvailable {
                    PanelMeetingRow(
                        meetings: meetings,
                        record: { model.recordMeeting() },
                        stop: { model.stopMeeting() }
                    )
                }
                #endif
            }
        }
    }

    #if os(iOS)
    /// The iPhone's first tile holds the text to work on, typed, pasted or dictated, where the Mac shows the selection.
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                if model.workingText.isEmpty {
                    Text("Paste, type or dictate your text")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $model.workingText)
                    .font(.system(size: 16))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 96, maxHeight: 220)
                    .focused($isTyping)
            }
            HStack(spacing: 8) {
                LiquidButton(title: "Paste", symbol: "doc.on.clipboard") { model.pasteWorkingText() }
                if !model.workingText.isEmpty {
                    LiquidButton(title: "Clear", symbol: "xmark") { model.workingText = "" }
                }
                Spacer(minLength: 0)
                if isTyping {
                    LiquidButton(title: "Done", symbol: "keyboard.chevron.compact.down") { isTyping = false }
                }
                if let dictation = model.dictation {
                    DictationMicButton(controller: dictation, field: .workingText)
                }
            }
        }
    }
    #else
    private var header: some View {
        HStack(alignment: .top, spacing: 9) {
            SourceAppIcon(bundleID: model.capture.app?.bundleID)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                if let name = model.sourceAppName {
                    Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                Text(model.capture.text ?? "")
                    .font(.system(size: 13))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            PanelHeaderButtons(model: model)
                .padding(.top, -3)
                .padding(.trailing, -3)
        }
    }
    #endif

    private var composeRow: some View {
        Button {
            model.openCompose()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "square.and.pencil").font(.system(size: 13, weight: .medium))
                Text("Compose").font(.system(size: 13, weight: .semibold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 15)
            .frame(height: 42)
            .contentShape(Capsule())
            .liquidGlass(in: Capsule(), id: LiquidID.actions, interactive: true)
        }
        .buttonStyle(GlassPressStyle())
    }
}

#if os(macOS)
/// Record Meeting, under Compose: "Call in progress" while OmanAI notices one, and Stop with the time while it records.
private struct PanelMeetingRow: View {
    let meetings: MeetingsController
    let record: () -> Void
    let stop: () -> Void

    var body: some View {
        let recording = meetings.recording
        Button {
            if recording == nil { record() } else { stop() }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: recording == nil ? "circle.fill" : "stop.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.red)
                    .frame(width: 14)
                Text(recording == nil ? "Record Meeting" : "Stop Recording").font(.system(size: 13, weight: .semibold))
                Spacer()
                if let recording {
                    MeetingElapsed(since: recording.startedAt)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                } else if meetings.call != nil {
                    Text("Call in progress").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 15)
            .frame(height: 42)
            .contentShape(Capsule())
            .liquidGlass(in: Capsule(), id: LiquidID.meeting, interactive: true)
        }
        .buttonStyle(GlassPressStyle())
        .help(recording == nil ? "Records the call going on, or your mic and everything the Mac plays" : "Stops recording and writes the transcript")
    }
}
#endif
