import Foundation

/// Who wrote a message of a meeting's chat.
public enum MeetingChatRole: String, Codable, Sendable {
    case person
    case claude
}

/// One message of a chat about a meeting: a question the person asked, or Claude's answer.
public struct MeetingChatMessage: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// The chat it belongs to. A meeting can have several, one started by each New Chat.
    public let chatID: UUID
    public var role: MeetingChatRole
    public var text: String
    public var createdAt: Date
    /// The model that answered, as `WritingModel.rawValue`; nil for the person's questions.
    public var model: String?

    public init(
        id: UUID = UUID(),
        chatID: UUID,
        role: MeetingChatRole,
        text: String,
        createdAt: Date = Date(),
        model: String? = nil
    ) {
        self.id = id
        self.chatID = chatID
        self.role = role
        self.text = text
        self.createdAt = createdAt
        self.model = model
    }
}

/// A chat kept with a meeting, as its history lists it: named by its first question.
public struct MeetingChatSummary: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var startedAt: Date

    public init(id: UUID, title: String, startedAt: Date) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
    }
}

/// The chats kept with each meeting. They are deleted with it, and never go into export files.
public protocol MeetingChatStore: Sendable {
    /// Newest first.
    func chats(ofMeeting id: UUID) throws -> [MeetingChatSummary]
    /// In the order they were written.
    func chatMessages(inChat id: UUID) throws -> [MeetingChatMessage]
    func addChatMessage(_ message: MeetingChatMessage, toMeeting meetingID: UUID) throws
    func deleteChat(id: UUID) throws
    /// The meeting a chat is about, or nil when it has no messages.
    func meetingID(ofChat id: UUID) throws -> UUID?
}

/// A question about one meeting, with the chat so far. Only this meeting's transcript is sent.
public struct MeetingChatRequest: Equatable, Sendable {
    /// The meeting's title and when it was, line by line.
    public var heading: [String]
    public var turns: [MeetingTurn]
    /// What the pictures of the call's window showed, with their times.
    public var screen: [MeetingPicture]
    /// The chat's earlier questions and answers, oldest first.
    public var history: [MeetingChatMessage]
    public var question: String
    public var model: WritingModel

    public init(
        heading: [String],
        turns: [MeetingTurn],
        screen: [MeetingPicture] = [],
        history: [MeetingChatMessage] = [],
        question: String,
        model: WritingModel = MeetingChat.defaultModel
    ) {
        self.heading = heading
        self.turns = turns
        self.screen = screen
        self.history = history
        self.question = question
        self.model = model
    }
}

/// Answers questions about a meeting. Implemented by the Claude client.
public protocol MeetingChatting: Sendable {
    /// Yields the answer's text as it arrives. Finishes by throwing a `WritingError` on failure.
    func answer(_ request: MeetingChatRequest, apiKey: String) -> AsyncThrowingStream<String, Error>
}

public enum MeetingChat {
    public static let defaultModel = WritingModel.haiku
    /// Apple's on-device model holds about 15 minutes of talk, so chat is Claude's alone.
    public static let models: [WritingModel] = [.haiku, .sonnet, .opus]

    /// A time in an answer, such as "[01:22]" or "[1:02:09]", and the seconds into the meeting it names.
    public struct Citation: Equatable, Sendable {
        public let range: Range<String.Index>
        public let seconds: TimeInterval
        /// The time as written, without its brackets.
        public let label: String
    }

    /// The times an answer cites, in order.
    public static func citations(in text: String) -> [Citation] {
        var found: [Citation] = []
        var searchStart = text.startIndex
        while let range = text.range(
            of: #"\[(\d{1,2}:)?\d{1,2}:\d{2}\]"#, options: .regularExpression, range: searchStart..<text.endIndex
        ) {
            let label = String(text[range].dropFirst().dropLast())
            let parts = label.split(separator: ":").compactMap { Int($0) }
            // Minutes and seconds past 59 aren't a time of the transcript.
            if parts.dropFirst().allSatisfy({ $0 < 60 }) {
                let seconds = parts.reduce(0) { $0 * 60 + $1 }
                found.append(Citation(range: range, seconds: TimeInterval(seconds), label: label))
            }
            searchStart = range.upperBound
        }
        return found
    }

    /// The turn said at `seconds`: the last one that began by then, so a time inside a long turn finds it.
    public static func turnIndex(at seconds: TimeInterval, in turns: [MeetingTurn]) -> Int? {
        guard !turns.isEmpty else { return nil }
        // Times are shown rounded down to the second.
        let index = turns.lastIndex { $0.start.rounded(.down) <= seconds } ?? 0
        return index
    }

    /// A chat's name in the history: its first question, on one line.
    public static func title(of question: String) -> String {
        let line = question.split(whereSeparator: \.isNewline).first.map(String.init) ?? question
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.count > 60 ? String(trimmed.prefix(59)) + "…" : trimmed
    }
}
