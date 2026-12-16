import Foundation
import Observation
import OmanCore

/// The chat under an open meeting: questions about that meeting only, answered by Claude from its transcript.
/// Each New Chat starts another; the earlier ones are kept with the meeting, in its history.
@MainActor
@Observable
public final class MeetingChatModel {
    public let meetingID: UUID
    /// The chat on show.
    public private(set) var chatID = UUID()
    /// The chat's questions and answers, oldest first, with the answer being written last.
    public private(set) var messages: [MeetingChatMessage] = []
    /// The meeting's chats, newest first, for the history menu.
    public private(set) var chats: [MeetingChatSummary] = []
    /// The answer being written, by its message's id.
    public private(set) var answeringID: UUID?
    /// Why the last question got no answer, as a sentence for the person.
    public private(set) var error: String?
    /// An answer just copied.
    public private(set) var copiedID: UUID?
    public var question = ""
    /// Whether the chat shows its messages, or only the Ask bar.
    public var isExpanded = false
    /// The model that answers, from Settings › Meetings.
    public private(set) var model = MeetingChat.defaultModel
    /// The Ask bar's microphone, which says the question into it.
    public let dictation: FieldDictation

    @ObservationIgnored private let services: AppServices
    /// The meeting's heading lines and turns, read when a question is sent.
    @ObservationIgnored private let transcript: @MainActor () -> (heading: [String], turns: [MeetingTurn])
    @ObservationIgnored private var answerTask: Task<Void, Never>?
    @ObservationIgnored private var copiedTask: Task<Void, Never>?
    @ObservationIgnored var now: () -> Date = Date.init

    public init(
        meetingID: UUID,
        services: AppServices,
        transcript: @escaping @MainActor () -> (heading: [String], turns: [MeetingTurn])
    ) {
        self.meetingID = meetingID
        self.services = services
        self.transcript = transcript
        dictation = FieldDictation(services: services)
        model = (try? services.settings.preferences().meetingChatModel) ?? MeetingChat.defaultModel
        dictation.read = { [weak self] in self?.question ?? "" }
        dictation.write = { [weak self] text in self?.question = text }
        reload()
        // The newest chat opens where it was left.
        if let newest = chats.first {
            open(newest.id)
        }
    }

    /// Whether questions can be asked in this build: it has a Claude client and somewhere to keep chats.
    public var isAvailable: Bool { services.meetings?.chat != nil && services.meetings?.chats != nil }

    public var isAnswering: Bool { answeringID != nil }

    public var canAsk: Bool {
        isAvailable && !isAnswering && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Sends the question typed, with the chat so far. While the microphone listens, the question goes once its
    /// last words are in.
    public func ask() {
        if dictation.isActive {
            dictation.finish { [weak self] in self?.ask() }
            return
        }
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canAsk, !text.isEmpty else { return }
        let asked = MeetingChatMessage(chatID: chatID, role: .person, text: text, createdAt: now())
        guard save(asked) else { return }
        question = ""
        messages.append(asked)
        reload()
        answer(asked)
    }

    /// Asks the last question again, after it failed.
    public func tryAgain() {
        guard !isAnswering, let last = messages.last, last.role == .person else { return }
        answer(last)
    }

    /// Stops the answer being written. What was written so far is kept.
    public func stop() {
        answerTask?.cancel()
    }

    /// The meeting closed: the answer being written stops, and so does the microphone.
    public func close() {
        stop()
        dictation.cancel()
    }

    /// Starts an empty chat. The one on show stays in the history.
    public func newChat() {
        stop()
        chatID = UUID()
        messages = []
        error = nil
        isExpanded = true
    }

    /// Shows one of the meeting's earlier chats.
    public func open(_ id: UUID) {
        guard id != chatID || messages.isEmpty, let store = services.meetings?.chats else { return }
        stop()
        chatID = id
        messages = (try? store.chatMessages(inChat: id)) ?? []
        error = nil
    }

    public func deleteChat(_ id: UUID) {
        guard let store = services.meetings?.chats else { return }
        if id == chatID {
            stop()
        }
        do {
            try store.deleteChat(id: id)
        } catch {
            self.error = error.localizedDescription
            return
        }
        reload()
        if id == chatID {
            chatID = UUID()
            messages = []
            error = nil
        }
    }

    /// Posted when the model that answers is chosen, in a chat's menu or in Settings › Meetings, which show the same
    /// setting. Each reads it again.
    public static let modelDidChange = Notification.Name("OmanMeetingChatModelDidChange")

    /// Chooses the model that answers, here and in Settings.
    public func setModel(_ chosen: WritingModel) {
        guard MeetingChat.models.contains(chosen) else { return }
        model = chosen
        guard var preferences = try? services.settings.preferences() else { return }
        preferences.meetingChatModel = chosen
        try? services.settings.setPreferences(preferences)
        NotificationCenter.default.post(name: Self.modelDidChange, object: nil)
    }

    /// Reads the model chosen in Settings again.
    public func preferencesChanged() {
        model = (try? services.settings.preferences().meetingChatModel) ?? model
    }

    /// Copies an answer, with its times as written.
    public func copy(_ message: MeetingChatMessage) {
        services.system.copyToClipboard(message.text)
        copiedID = message.id
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.copiedID = nil
        }
    }

    // MARK: Answering

    private func answer(_ asked: MeetingChatMessage) {
        guard let chat = services.meetings?.chat else { return }
        error = nil
        isExpanded = true
        let apiKey: String
        do {
            guard let key = try services.apiKeys.loadAPIKey(), !key.isEmpty else {
                error = WritingError.missingAPIKey.localizedDescription
                return
            }
            apiKey = key
        } catch {
            self.error = WritingError.unreadableAPIKey.localizedDescription
            return
        }
        let context = transcript()
        let history = Array(messages.prefix { $0.id != asked.id })
        let screen = (try? services.meetings?.pictures?.pictures(ofMeeting: meetingID)) ?? []
        let request = MeetingChatRequest(
            heading: context.heading, turns: context.turns, screen: screen, history: history, question: asked.text,
            model: model
        )
        let reply = MeetingChatMessage(chatID: chatID, role: .claude, text: "", createdAt: now(), model: model.rawValue)
        messages.append(reply)
        answeringID = reply.id
        let stream = chat.answer(request, apiKey: apiKey)
        answerTask = Task { [weak self] in
            var written = reply
            var failure: (any Error)?
            do {
                for try await delta in stream {
                    written.text += delta
                    self?.update(written)
                }
            } catch {
                failure = error
            }
            self?.finish(written, failure: failure)
        }
    }

    private func update(_ reply: MeetingChatMessage) {
        guard let index = messages.lastIndex(where: { $0.id == reply.id }) else { return }
        messages[index].text = reply.text
    }

    private func finish(_ reply: MeetingChatMessage, failure: (any Error)?) {
        answeringID = nil
        answerTask = nil
        let written = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let failure {
            // A failed answer isn't kept, so Try Again asks the same question in its place.
            messages.removeAll { $0.id == reply.id }
            error = failure.localizedDescription
            return
        }
        guard !written.isEmpty else {
            // Stopped before a word came.
            messages.removeAll { $0.id == reply.id }
            return
        }
        var saved = reply
        saved.text = written
        update(saved)
        _ = save(saved)
        reload()
    }

    @discardableResult
    private func save(_ message: MeetingChatMessage) -> Bool {
        guard let store = services.meetings?.chats else { return false }
        do {
            try store.addChatMessage(message, toMeeting: meetingID)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func reload() {
        chats = (try? services.meetings?.chats?.chats(ofMeeting: meetingID)) ?? []
    }
}
