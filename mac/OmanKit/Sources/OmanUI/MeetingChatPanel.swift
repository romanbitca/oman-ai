#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The chat under a meeting's transcript: the Ask bar, and once a question is asked, the chat about this meeting,
/// whose answers link the times they cite to the turns.
struct MeetingChatPanel: View {
    @Bindable var chat: MeetingChatModel
    let model: HomeViewModel
    @FocusState private var isTyping: Bool
    @State private var contentHeight: CGFloat = 0
    private static let maxHeight: CGFloat = 340

    var body: some View {
        VStack(spacing: 0) {
            if chat.isExpanded {
                header
                Divider().overlay(HomePalette.line)
                messages
            }
            askBar
                .padding(.horizontal, 14)
                .padding(.top, chat.isExpanded ? 4 : 12)
            if let problem = chat.dictation.problem {
                Text(problem)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                    .padding(.bottom, 10)
            } else {
                Text("Answers use this transcript only. Claude can make mistakes.")
                    .font(.system(size: 11))
                    .foregroundStyle(HomePalette.soft)
                    .padding(.top, 6)
                    .padding(.bottom, 10)
            }
        }
        .frame(maxWidth: .infinity)
        .background(HomePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: HomeMetrics.tileRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: HomeMetrics.tileRadius, style: .continuous)
                .strokeBorder(HomePalette.edge, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 18, x: 0, y: 6)
        .onDisappear { chat.dictation.cancel() }
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 8) {
            Text("Chat").font(.system(size: 13.5, weight: .semibold))
            Text("about this meeting only")
                .font(.system(size: 13))
                .foregroundStyle(HomePalette.dim)
            Spacer(minLength: 8)
            historyMenu
            Button {
                chat.newChat()
                isTyping = true
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .buttonStyle(.borderless)
            .disabled(chat.messages.isEmpty)
            .help("New chat. This one stays in the history.")
            .accessibilityLabel("New Chat")
            Button {
                chat.isExpanded = false
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .help("Hide the chat")
            .accessibilityLabel("Hide Chat")
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(HomePalette.ink)
        .padding(.horizontal, 16)
        .frame(height: 40)
    }

    private var historyMenu: some View {
        Menu {
            if chat.chats.isEmpty {
                Text("No chats yet")
            }
            ForEach(chat.chats) { summary in
                Button {
                    chat.open(summary.id)
                } label: {
                    if summary.id == chat.chatID {
                        Label(summary.title, systemImage: "checkmark")
                    } else {
                        Text(summary.title)
                    }
                }
            }
            if chat.chats.contains(where: { $0.id == chat.chatID }) {
                Divider()
                Button("Delete This Chat", role: .destructive) { chat.deleteChat(chat.chatID) }
            }
        } label: {
            Image(systemName: "clock.arrow.circlepath")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Earlier chats about this meeting")
        .accessibilityLabel("Chat History")
    }

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if chat.messages.isEmpty, chat.error == nil {
                        Text("Ask what was decided, who promised what, or what was said about a subject.")
                            .font(.system(size: 13))
                            .foregroundStyle(HomePalette.dim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(chat.messages) { message in
                        switch message.role {
                        case .person: MeetingChatQuestion(text: message.text)
                        case .claude: answer(message)
                        }
                    }
                    if let error = chat.error {
                        MeetingChatProblem(text: error, canTryAgain: chat.messages.last?.role == .person) {
                            chat.tryAgain()
                        }
                    }
                    Color.clear.frame(height: 1).id(Self.bottom)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            // As tall as the messages, up to a limit, so a short chat leaves the transcript most of the window.
            .frame(height: min(max(contentHeight, 60), Self.maxHeight))
            .onChange(of: chat.messages.last?.text) { _, _ in
                proxy.scrollTo(Self.bottom, anchor: .bottom)
            }
            .onChange(of: chat.chatID) { _, _ in
                proxy.scrollTo(Self.bottom, anchor: .bottom)
            }
            // An answer gets its Copy button once it is written, and a failed question a line saying why: both come
            // after the last words.
            .onChange(of: chat.isAnswering) { _, _ in
                proxy.scrollTo(Self.bottom, anchor: .bottom)
            }
            .onChange(of: chat.error) { _, _ in
                proxy.scrollTo(Self.bottom, anchor: .bottom)
            }
            .onAppear { proxy.scrollTo(Self.bottom, anchor: .bottom) }
        }
    }

    private static let bottom = "bottom"

    @ViewBuilder private func answer(_ message: MeetingChatMessage) -> some View {
        let isWriting = chat.answeringID == message.id
        VStack(alignment: .leading, spacing: 8) {
            if isWriting, message.text.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading the transcript…").foregroundStyle(HomePalette.dim)
                }
                .font(.system(size: 13))
            } else {
                MeetingChatAnswer(text: message.text) { seconds in
                    model.jump(toSecond: seconds)
                }
            }
            if !isWriting {
                let isCopied = chat.copiedID == message.id
                Button {
                    chat.copy(message)
                } label: {
                    Label(isCopied ? "Copied" : "Copy", systemImage: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Copies the answer")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var askBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(
                chat.messages.isEmpty ? "Ask about this meeting" : "Ask a follow-up",
                text: $chat.question,
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .lineLimit(1...5)
            .focused($isTyping)
            .onSubmit { chat.ask() }
            .padding(.vertical, 7)
            .disabled(!chat.isAvailable)
            if !chat.isExpanded, !chat.messages.isEmpty {
                Button {
                    chat.isExpanded = true
                } label: {
                    Image(systemName: "chevron.up").font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .padding(.bottom, 8)
                .help("Show the chat")
                .accessibilityLabel("Show Chat")
            }
            if chat.dictation.isAvailable {
                microphoneButton
            }
            modelMenu
            sendButton
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(HomePalette.chip)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(HomePalette.edge, lineWidth: 1)
        }
    }

    /// Says the question into the field. A second click leaves the words there to read before sending.
    private var microphoneButton: some View {
        let dictation = chat.dictation
        let isOn = dictation.isActive
        return Button {
            dictation.toggle()
        } label: {
            Image(systemName: isOn ? "mic.fill" : "mic")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn ? Color.red : HomePalette.dim)
                .symbolEffect(.pulse, isActive: dictation.phase == .listening)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .padding(.bottom, 6)
        .disabled(!chat.isAvailable || dictation.phase == .finishing)
        .help(isOn ? "Stop dictating. The words stay in the field to read before you ask." : "Dictate a question")
        .accessibilityLabel(isOn ? "Stop Dictating" : "Dictate")
    }

    private var modelMenu: some View {
        Menu {
            ForEach(MeetingChat.models) { choice in
                Button {
                    chat.setModel(choice)
                } label: {
                    if choice == chat.model {
                        Label(choice.displayName, systemImage: "checkmark")
                    } else {
                        Text(choice.displayName)
                    }
                }
            }
        } label: {
            Text(chat.model.displayName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(HomePalette.dim)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.bottom, 7)
        .help("The Claude model that answers. Also in Settings › Meetings.")
    }

    @ViewBuilder private var sendButton: some View {
        if chat.isAnswering {
            Button {
                chat.stop()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(HomePalette.accent))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(".", modifiers: .command)
            .help("Stop the answer")
            .accessibilityLabel("Stop")
        } else {
            Button {
                chat.ask()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(chat.canAsk ? HomePalette.accent : HomePalette.accentSoft))
            }
            .buttonStyle(.plain)
            .disabled(!chat.canAsk)
            .help("Ask")
            .accessibilityLabel("Ask")
        }
    }
}

/// A question, on the right.
private struct MeetingChatQuestion: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 60)
            Text(text)
                .font(.system(size: 14))
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(HomePalette.chip)
                }
        }
    }
}

/// Why a question got no answer, with Try Again when it can be asked again.
private struct MeetingChatProblem: View {
    let text: String
    let canTryAgain: Bool
    let tryAgain: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(HomePalette.dim)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if canTryAgain {
                Button("Try Again", action: tryAgain).controlSize(.small)
            }
        }
    }
}

/// An answer, line by line, with lines that start with "- " as a list, and each time it cites as a link to its turn.
struct MeetingChatAnswer: View {
    let text: String
    let jump: (TimeInterval) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(Self.lines(of: text).enumerated()), id: \.offset) { _, line in
                if line.isItem {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(HomePalette.soft)
                        lineText(line.text)
                    }
                    .padding(.leading, 2)
                } else if line.text.isEmpty {
                    Color.clear.frame(height: 2)
                } else {
                    lineText(line.text)
                }
            }
        }
        .font(.system(size: 14))
        .environment(\.openURL, OpenURLAction { url in
            guard let seconds = Self.seconds(in: url) else { return .systemAction }
            jump(seconds)
            return .handled
        })
    }

    private func lineText(_ line: String) -> some View {
        Text(Self.linked(line))
            .lineSpacing(3)
            .tint(HomePalette.accent)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }

    struct Line: Equatable {
        let text: String
        let isItem: Bool
    }

    static func lines(of text: String) -> [Line] {
        text.components(separatedBy: "\n").map { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            for marker in ["- ", "• ", "* "] where trimmed.hasPrefix(marker) {
                return Line(text: String(trimmed.dropFirst(marker.count)), isItem: true)
            }
            return Line(text: trimmed, isItem: false)
        }
    }

    /// The line with each "[01:22]" written as "01:22", a link to that second of the meeting.
    static func linked(_ line: String) -> AttributedString {
        var result = AttributedString()
        var rest = line.startIndex
        for citation in MeetingChat.citations(in: line) {
            result += AttributedString(String(line[rest..<citation.range.lowerBound]))
            var time = AttributedString(citation.label)
            time.link = URL(string: "\(scheme):\(Int(citation.seconds))")
            time.font = .system(size: 13, weight: .semibold).monospacedDigit()
            result += time
            rest = citation.range.upperBound
        }
        result += AttributedString(String(line[rest...]))
        return result
    }

    static let scheme = "omanai-meeting-time"

    static func seconds(in url: URL) -> TimeInterval? {
        guard url.scheme == scheme, let value = Int(url.absoluteString.dropFirst(scheme.count + 1)) else { return nil }
        return TimeInterval(value)
    }
}
#endif
