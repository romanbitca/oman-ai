import Foundation
import GRDB
import OmanCore

extension OmanDatabase: MeetingStore {
    private static let meetingColumns = "id, title, started_at, ended_at, app_id, app_name, folder_id, state, problem"

    public func meetings() throws -> [Meeting] {
        try writer.read { db in
            try Row.fetchAll(
                db, sql: "SELECT \(Self.meetingColumns) FROM meetings ORDER BY started_at DESC, rowid DESC"
            ).map(Self.meeting(from:))
        }
    }

    public func meeting(id: UUID) throws -> Meeting? {
        try writer.read { db in
            try Row.fetchOne(
                db, sql: "SELECT \(Self.meetingColumns) FROM meetings WHERE id = ?", arguments: [id.uuidString]
            ).map(Self.meeting(from:))
        }
    }

    public func saveMeeting(_ meeting: Meeting) throws {
        try writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO meetings (id, title, started_at, ended_at, app_id, app_name, folder_id, state, problem)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        title = excluded.title, started_at = excluded.started_at, ended_at = excluded.ended_at,
                        app_id = excluded.app_id, app_name = excluded.app_name, folder_id = excluded.folder_id,
                        state = excluded.state, problem = excluded.problem
                    """,
                arguments: [
                    meeting.id.uuidString, meeting.title, meeting.startedAt.timeIntervalSince1970,
                    meeting.endedAt?.timeIntervalSince1970, meeting.app?.id, meeting.app?.name,
                    meeting.folderID?.uuidString, meeting.state.rawValue, meeting.problem,
                ]
            )
        }
    }

    public func deleteMeeting(id: UUID) throws {
        try writer.write { db in
            try db.execute(sql: "DELETE FROM meetings WHERE id = ?", arguments: [id.uuidString])
        }
    }

    public func turns(ofMeeting id: UUID) throws -> [MeetingTurn] {
        try writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT start_seconds, end_seconds, speaker, body FROM meeting_turns
                    WHERE meeting_id = ? ORDER BY position
                    """,
                arguments: [id.uuidString]
            ).map { row in
                MeetingTurn(
                    start: row["start_seconds"],
                    end: row["end_seconds"],
                    speaker: MeetingSpeaker(rawValue: row["speaker"]),
                    text: row["body"]
                )
            }
        }
    }

    public func setTurns(_ turns: [MeetingTurn], ofMeeting id: UUID) throws {
        try writer.write { db in
            try db.execute(sql: "DELETE FROM meeting_turns WHERE meeting_id = ?", arguments: [id.uuidString])
            for (position, turn) in turns.enumerated() {
                try db.execute(
                    sql: """
                        INSERT INTO meeting_turns (meeting_id, position, start_seconds, end_seconds, speaker, body)
                        VALUES (?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [id.uuidString, position, turn.start, turn.end, turn.speaker.rawValue, turn.text]
                )
            }
        }
    }

    public func meetingIDs(saying text: String) throws -> Set<UUID> {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return [] }
        // The search's own % and _ are matched as themselves.
        let pattern = "%" + words.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_") + "%"
        return try writer.read { db in
            let ids = try String.fetchAll(
                db,
                sql: "SELECT DISTINCT meeting_id FROM meeting_turns WHERE body LIKE ? ESCAPE '\\'",
                arguments: [pattern]
            )
            return Set(try ids.map(Self.uuid(from:)))
        }
    }

    public func meetingFolders() throws -> [MeetingFolder] {
        try writer.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT id, name, created_at FROM meeting_folders ORDER BY created_at, rowid")
            return try rows.map { row in
                MeetingFolder(
                    id: try Self.uuid(from: row["id"]),
                    name: row["name"],
                    createdAt: Date(timeIntervalSince1970: row["created_at"])
                )
            }
        }
    }

    public func saveMeetingFolder(_ folder: MeetingFolder) throws {
        try writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO meeting_folders (id, name, created_at) VALUES (?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET name = excluded.name
                    """,
                arguments: [folder.id.uuidString, folder.name, folder.createdAt.timeIntervalSince1970]
            )
        }
    }

    public func deleteMeetingFolder(id: UUID) throws {
        try writer.write { db in
            try db.execute(sql: "DELETE FROM meeting_folders WHERE id = ?", arguments: [id.uuidString])
        }
    }

    private static func meeting(from row: Row) throws -> Meeting {
        let appID: String? = row["app_id"]
        let appName: String? = row["app_name"]
        let folder: String? = row["folder_id"]
        let ended: Double? = row["ended_at"]
        let state: String = row["state"]
        return Meeting(
            id: try uuid(from: row["id"]),
            title: row["title"],
            startedAt: Date(timeIntervalSince1970: row["started_at"]),
            endedAt: ended.map(Date.init(timeIntervalSince1970:)),
            app: appID.map { MeetingApp(id: $0, name: appName ?? $0) },
            folderID: try folder.map(uuid(from:)),
            // A state written by a later version reads as ready, so the meeting still opens.
            state: MeetingState(rawValue: state) ?? .ready,
            problem: row["problem"]
        )
    }
}

extension OmanDatabase: MeetingChatStore {
    public func chats(ofMeeting id: UUID) throws -> [MeetingChatSummary] {
        try writer.read { db in
            // Each chat's first question names it. A chat whose first message isn't a question has none yet.
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT chat_id, MIN(created_at) AS started_at,
                        (SELECT body FROM meeting_chat_messages AS first
                         WHERE first.chat_id = messages.chat_id AND first.role = 'person'
                         ORDER BY first.created_at, first.rowid LIMIT 1) AS question
                    FROM meeting_chat_messages AS messages
                    WHERE meeting_id = ?
                    GROUP BY chat_id
                    ORDER BY started_at DESC
                    """,
                arguments: [id.uuidString]
            )
            return try rows.map { row in
                let question: String? = row["question"]
                return MeetingChatSummary(
                    id: try Self.uuid(from: row["chat_id"]),
                    title: MeetingChat.title(of: question ?? ""),
                    startedAt: Date(timeIntervalSince1970: row["started_at"])
                )
            }
        }
    }

    public func chatMessages(inChat id: UUID) throws -> [MeetingChatMessage] {
        try writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT id, chat_id, role, body, model, created_at FROM meeting_chat_messages
                    WHERE chat_id = ? ORDER BY created_at, rowid
                    """,
                arguments: [id.uuidString]
            ).compactMap { row in
                // A role written by a later version is left out.
                guard let role = MeetingChatRole(rawValue: row["role"]) else { return nil }
                return MeetingChatMessage(
                    id: try Self.uuid(from: row["id"]),
                    chatID: try Self.uuid(from: row["chat_id"]),
                    role: role,
                    text: row["body"],
                    createdAt: Date(timeIntervalSince1970: row["created_at"]),
                    model: row["model"]
                )
            }
        }
    }

    public func addChatMessage(_ message: MeetingChatMessage, toMeeting meetingID: UUID) throws {
        try writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO meeting_chat_messages (id, meeting_id, chat_id, role, body, model, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET body = excluded.body, model = excluded.model
                    """,
                arguments: [
                    message.id.uuidString, meetingID.uuidString, message.chatID.uuidString, message.role.rawValue,
                    message.text, message.model, message.createdAt.timeIntervalSince1970,
                ]
            )
        }
    }

    public func meetingID(ofChat id: UUID) throws -> UUID? {
        try writer.read { db in
            try String.fetchOne(
                db, sql: "SELECT meeting_id FROM meeting_chat_messages WHERE chat_id = ? LIMIT 1", arguments: [id.uuidString]
            ).map(Self.uuid(from:))
        }
    }

    public func deleteChat(id: UUID) throws {
        try writer.write { db in
            try db.execute(sql: "DELETE FROM meeting_chat_messages WHERE chat_id = ?", arguments: [id.uuidString])
        }
    }
}
