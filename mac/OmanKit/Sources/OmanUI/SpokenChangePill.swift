import OmanCore
import SwiftUI

/// Say a change in the dictation pill: the target while listening, then the change being written, for review, going
/// in or failed. The Card look puts the controls above the text in a glass card; the Floating look sets the text on
/// its blur with the controls beneath.
extension DictationPillView {
    /// While listening: what the change works on, the selection's length or the cursor.
    func targetChip(_ target: SpokenChangeTarget) -> some View {
        let (symbol, label, help): (String, String, String) = switch target {
        case .selection(let text, let app):
            ("character.cursor.ibeam", Self.wordCount(text), "\(app.name): \(Self.firstLine(of: text))")
        case .cursor(let app):
            ("text.insert", "At the cursor", "Written at the cursor in \(app.name)")
        }
        return HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: DictationPillMetrics.control)
        .liquidGlass(in: Capsule())
        .help(help)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label == "At the cursor" ? "Writing at the cursor" : "Changing \(label)")
    }

    nonisolated static func wordCount(_ text: String) -> String {
        let words = DictationCount.words(in: text)
        return words == 1 ? "1 word" : "\(words) words"
    }

    nonisolated static func firstLine(of text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return line.count > 60 ? String(line.prefix(60)) + "…" : line
    }

    // MARK: The change

    @ViewBuilder
    func changePill(_ change: SpokenChangeController) -> some View {
        switch controller.pillStyle {
        case .card:
            VStack(spacing: DictationPillMetrics.gap) {
                HStack(spacing: DictationPillMetrics.gap) {
                    changeSymbol(change)
                        .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                        .pillCircle(interactive: false)
                    changeCapsule(change)
                    Spacer(minLength: 0)
                    changeButtons(change)
                }
                changeBody(change, alignment: .leading)
                    .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                    .frame(width: DictationPillMetrics.width, alignment: .leading)
                    .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), reading: true)
            }
        case .floating:
            VStack(spacing: 6) {
                changeBody(change, alignment: .leading)
                    .padding(EdgeInsets(top: 14, leading: 28, bottom: 14, trailing: 28))
                    .frame(width: DictationPillMetrics.width, alignment: .leading)
                    .background {
                        SoftBlur(look: backdrop)
                            .padding(.horizontal, -30)
                            .padding(.vertical, -16)
                    }
                HStack(spacing: DictationPillMetrics.gap) {
                    HStack(spacing: 8) {
                        changeSymbol(change)
                        changeCapsuleLabel(change)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: DictationPillMetrics.control)
                    .liquidGlass(in: Capsule())
                    changeButtons(change)
                }
            }
        }
    }

    @ViewBuilder
    private func changeSymbol(_ change: SpokenChangeController) -> some View {
        Group {
            switch change.phase {
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
            case .writing:
                Image(systemName: change.isOnlyToRead ? "eyeglasses" : "sparkles")
                    .symbolEffect(.pulse, options: .repeating)
            default:
                Image(systemName: change.problem != nil
                    ? "exclamationmark.triangle.fill" : change.isOnlyToRead ? "eyeglasses" : "sparkles")
                    .symbolRenderingMode(change.problem != nil ? .multicolor : .monochrome)
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }

    /// In the Card look, the capsule beside the symbol: what is happening, or the count of changes, which shows the
    /// replaced words when clicked.
    @ViewBuilder
    private func changeCapsule(_ change: SpokenChangeController) -> some View {
        if change.phase == .review, change.marksChanges, change.problem == nil {
            Button {
                showsOldWords.toggle()
            } label: {
                changeCapsuleLabel(change)
                    .padding(.horizontal, 12)
                    .frame(height: DictationPillMetrics.control)
                    .contentShape(Capsule())
            }
            .buttonStyle(LiquidPressStyle())
            .liquidGlass(in: Capsule(), interactive: true)
            .help(showsOldWords ? "Hide the words it replaced" : "Show the words it replaced")
        } else {
            changeCapsuleLabel(change)
                .padding(.horizontal, 12)
                .frame(height: DictationPillMetrics.control)
                .liquidGlass(in: Capsule())
        }
    }

    private func changeCapsuleLabel(_ change: SpokenChangeController) -> some View {
        Text(Self.capsuleText(change))
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(change.phase == .writing ? .secondary : .primary)
    }

    static func capsuleText(_ change: SpokenChangeController) -> String {
        switch change.phase {
        case .writing:
            if change.isOnlyToRead { return "Reading…" }
            return change.insertsAtCursor ? "Writing in \(change.styleName)…" : "Changing in \(change.styleName)…"
        case .pasting:
            return change.insertsAtCursor ? "Inserting…" : "Replacing…"
        case .failed:
            return "That didn't work"
        case .review:
            return change.problem != nil ? "Nothing went in" : change.countLabel
        case .idle, .listening:
            return ""
        }
    }

    @ViewBuilder
    private func changeButtons(_ change: SpokenChangeController) -> some View {
        Group {
            switch change.phase {
            case .writing:
                pillButton("stop.fill", help: "Stop", label: "Stop") { change.stop() }
            case .failed:
                keepMineButton(change)
                pillButton("arrow.clockwise", help: "Try again", label: "Try again") { change.tryAgain() }
            case .review, .pasting:
                if change.problem != nil || change.isOnlyToRead {
                    keepMineButton(change)
                    if change.isOnlyToRead {
                        pillButton("sparkles", help: "Open in OmanAI", label: "Open in panel") { change.openInPanel() }
                    }
                    pillButton("doc.on.doc", help: "Copy", label: "Copy") { change.copy() }
                } else {
                    keepMineButton(change)
                    pillButton("sparkles", help: "Open in OmanAI, to change it further or try again",
                               label: "Open in panel") { change.openInPanel() }
                    pillButton("checkmark", help: change.insertsAtCursor ? "Insert" : "Replace",
                               label: change.insertsAtCursor ? "Insert" : "Replace") { change.apply() }
                }
            case .idle, .listening:
                EmptyView()
            }
        }
        .disabled(change.phase == .pasting)
        .transition(.opacity.combined(with: .scale(scale: 0.8)))
    }

    private func keepMineButton(_ change: SpokenChangeController) -> some View {
        Button {
            change.keepMine()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DictationPillMetrics.cancelGlyph)
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidPressStyle())
        .pillCircle(tint: DictationPillMetrics.cancelTint)
        .help(change.isOnlyToRead ? "Close" : "Keep what you wrote")
        .accessibilityLabel(change.isOnlyToRead ? "Close" : "Keep mine")
    }

    private func pillButton(
        _ symbol: String, help: String, label: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: DictationPillMetrics.control, height: DictationPillMetrics.control)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidPressStyle())
        .pillCircle()
        .help(help)
        .accessibilityLabel(label)
    }

    /// The words said on one grey line, a hairline, then the change: streaming, marked, or why it failed.
    private func changeBody(_ change: SpokenChangeController, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !change.instruction.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 9, weight: .semibold))
                    Text(change.instruction)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("You said: \(change.instruction)")
                Rectangle()
                    .fill(Color.primary.opacity(0.14))
                    .frame(height: 0.5)
            }
            ScrollView(.vertical) {
                changeText(change)
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(change.phase == .writing ? .bottom : .top)
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: DictationPillMetrics.wordsMaxHeight - 28)
            .fixedSize(horizontal: false, vertical: true)
            if let line = Self.noticeLine(change) {
                Text(line)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func changeText(_ change: SpokenChangeController) -> some View {
        switch change.phase {
        case .writing:
            if change.draft.isEmpty {
                Text(change.isOnlyToRead ? "Reading…" : "Writing…").foregroundStyle(.secondary)
            } else {
                Text(change.draft)
            }
        case .failed:
            Text(change.errorMessage ?? "Something went wrong.")
        default:
            if let changes = change.changes, change.marksChanges {
                Text(changes.marked(showingOldWords: showsOldWords, underliningNewWords: differentiateWithoutColor))
                    .accessibilityLabel(changes.spoken)
            } else {
                Text(change.result ?? "")
            }
        }
    }

    static func noticeLine(_ change: SpokenChangeController) -> String? {
        if let problem = change.problem {
            return problem.pillLine
        }
        return change.notice
    }
}

extension QuickFixProblem {
    /// Under a spoken change that didn't go in.
    var pillLine: String {
        switch self {
        case .selectionChanged: "Your selection changed, so nothing went in. Copy it, or select the text again and say it again."
        case .movedAway: "You had moved to another app, so nothing went in. Copy it instead."
        case .appGone: "The app is no longer available, so nothing went in. Copy it instead."
        case .permissionMissing: "OmanAI needs Accessibility permission to paste. Copy it instead."
        case .changedTooMuch, .terminal: spoken
        }
    }
}
