import Foundation
import GRDB
import OmanCore

extension OmanDatabase: MeetingStore {
    private static let meetingColumns =
        "id, title, started_at, ended_at, app_id, app_name, folder_id, state, problem, calendar_series"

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
                    INSERT INTO meetings
                        (id, title, started_at, ended_at, app_id, app_name, folder_id, state, problem, calendar_series)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        title = excluded.title, started_at = excluded.started_at, ended_at = excluded.ended_at,
                        app_id = excluded.app_id, app_name = excluded.app_name, folder_id = excluded.folder_id,
                        state = excluded.state, problem = excluded.problem,
                        calendar_series = COALESCE(excluded.calendar_series, meetings.calendar_series)
                    """,
                arguments: [
                    meeting.id.uuidString, meeting.title, meeting.startedAt.timeIntervalSince1970,
                    meeting.endedAt?.timeIntervalSince1970, meeting.app?.id, meeting.app?.name,
                    meeting.folderID?.uuidString, meeting.state.rawValue, meeting.problem, meeting.calendarSeries,
                ]
            )
        }
    }

    public func deleteMeeting(id: UUID) throws {
        try writer.write { db in
            try db.execute(sql: "DELETE FROM meetings WHERE id = ?", arguments: [id.uuidString])
        }
        // Its pictures go with it.
        try? FileManager.default.removeItem(at: picturesFolder.appendingPathComponent(id.uuidString, isDirectory: true))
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
        guard let pattern = Self.likePattern(text) else { return [] }
        return try writer.read { db in
            let ids = try String.fetchAll(
                db,
                sql: "SELECT DISTINCT meeting_id FROM meeting_turns WHERE body LIKE ? ESCAPE '\\'",
                arguments: [pattern]
            )
            return Set(try ids.map(Self.uuid(from:)))
        }
    }

    public func firstTurns(saying text: String) throws -> [UUID: MeetingTurn] {
        guard let pattern = Self.likePattern(text) else { return [:] }
        return try writer.read { db in
            // With MIN, SQLite takes the other columns from the row with the lowest position: each meeting's first.
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT meeting_id, start_seconds, end_seconds, speaker, body, MIN(position) FROM meeting_turns
                    WHERE body LIKE ? ESCAPE '\\' GROUP BY meeting_id
                    """,
                arguments: [pattern]
            )
            var found: [UUID: MeetingTurn] = [:]
            for row in rows {
                found[try Self.uuid(from: row["meeting_id"])] = MeetingTurn(
                    start: row["start_seconds"],
                    end: row["end_seconds"],
                    speaker: MeetingSpeaker(rawValue: row["speaker"]),
                    text: row["body"]
                )
            }
            return found
        }
    }

    /// The words searched for as a LIKE pattern, with the search's own % and _ matched as themselves, or nil for none.
    private static func likePattern(_ text: String) -> String? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        return "%" + words.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_") + "%"
    }

    public func talkByMeeting() throws -> [UUID: MeetingTalk] {
        try writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT meeting_id,
                        SUM(CASE WHEN speaker = ? THEN MAX(end_seconds - start_seconds, 0) ELSE 0 END) AS you,
                        SUM(MAX(end_seconds - start_seconds, 0)) AS everyone
                    FROM meeting_turns GROUP BY meeting_id
                    """,
                arguments: [MeetingSpeaker.you.rawValue]
            )
            var talk: [UUID: MeetingTalk] = [:]
            for row in rows {
                talk[try Self.uuid(from: row["meeting_id"])] = MeetingTalk(you: row["you"], all: row["everyone"])
            }
            return talk
        }
    }

    public func speakerNamesByMeeting() throws -> [UUID: [String]] {
        try writer.read { db in
            // Each speaker once, by when they first spoke.
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT meeting_id, speaker, MIN(start_seconds) AS first FROM meeting_turns
                    GROUP BY meeting_id, speaker ORDER BY meeting_id, first
                    """
            )
            var names: [UUID: [String]] = [:]
            for row in rows {
                let speaker = MeetingSpeaker(rawValue: row["speaker"])
                guard speaker.isNamed else { continue }
                names[try Self.uuid(from: row["meeting_id"]), default: []].append(speaker.name)
            }
            return names
        }
    }

    public func meetingFolders() throws -> [MeetingFolder] {
        try writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT id, name, created_at, position FROM meeting_folders
                    ORDER BY position IS NULL, position, created_at, rowid
                    """
            )
            return try rows.map { row in
                MeetingFolder(
                    id: try Self.uuid(from: row["id"]),
                    name: row["name"],
                    createdAt: Date(timeIntervalSince1970: row["created_at"]),
                    position: row["position"]
                )
            }
        }
    }

    public func saveMeetingFolder(_ folder: MeetingFolder) throws {
        try writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO meeting_folders (id, name, created_at, position) VALUES (?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        name = excluded.name, position = COALESCE(excluded.position, meeting_folders.position)
                    """,
                arguments: [folder.id.uuidString, folder.name, folder.createdAt.timeIntervalSince1970, folder.position]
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
            problem: row["problem"],
            calendarSeries: row["calendar_series"]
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

extension OmanDatabase: MeetingPictureStore {
    public func pictures(ofMeeting id: UUID) throws -> [MeetingPicture] {
        try writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT id, meeting_id, at_seconds, body, file_name, taken_at FROM meeting_pictures
                    WHERE meeting_id = ? ORDER BY at_seconds, rowid
                    """,
                arguments: [id.uuidString]
            ).map { row in
                MeetingPicture(
                    id: try Self.uuid(from: row["id"]),
                    meetingID: try Self.uuid(from: row["meeting_id"]),
                    at: row["at_seconds"],
                    text: row["body"],
                    fileName: row["file_name"],
                    takenAt: Date(timeIntervalSince1970: row["taken_at"])
                )
            }
        }
    }

    public func addPicture(_ picture: MeetingPicture, jpeg: Data?) throws {
        var fileName: String?
        if let jpeg {
            let folder = picturesFolder.appendingPathComponent(picture.meetingID.uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = "\(picture.id.uuidString).jpg"
            try jpeg.write(to: folder.appendingPathComponent(name), options: .atomic)
            fileName = name
        }
        try writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO meeting_pictures (id, meeting_id, at_seconds, body, file_name, taken_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET body = excluded.body
                    """,
                arguments: [
                    picture.id.uuidString, picture.meetingID.uuidString, picture.at, picture.text, fileName,
                    picture.takenAt.timeIntervalSince1970,
                ]
            )
        }
    }

    public func pictureFile(_ picture: MeetingPicture) -> URL? {
        guard let name = picture.fileName else { return nil }
        let url = picturesFolder.appendingPathComponent(picture.meetingID.uuidString, isDirectory: true)
            .appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    @discardableResult
    public func deletePictureFiles(takenBefore date: Date) throws -> Int {
        let old = try writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT id, meeting_id, file_name FROM meeting_pictures WHERE file_name IS NOT NULL AND taken_at < ?",
                arguments: [date.timeIntervalSince1970]
            )
        }
        for row in old {
            let meeting: String = row["meeting_id"]
            let name: String = row["file_name"]
            try? FileManager.default.removeItem(
                at: picturesFolder.appendingPathComponent(meeting, isDirectory: true).appendingPathComponent(name)
            )
        }
        try writer.write { db in
            try db.execute(
                sql: "UPDATE meeting_pictures SET file_name = NULL WHERE file_name IS NOT NULL AND taken_at < ?",
                arguments: [date.timeIntervalSince1970]
            )
        }
        return old.count
    }

    public func setPictureTexts(_ pictures: [MeetingPicture], ofMeeting id: UUID) throws {
        let files = try writer.write { db in
            let kept = Set(pictures.map(\.id.uuidString))
            let here = try Row.fetchAll(
                db, sql: "SELECT id, file_name FROM meeting_pictures WHERE meeting_id = ?", arguments: [id.uuidString]
            )
            var files: [String] = []
            for row in here {
                let gone: String = row["id"]
                guard !kept.contains(gone) else { continue }
                let name: String? = row["file_name"]
                if let name { files.append(name) }
                try db.execute(sql: "DELETE FROM meeting_pictures WHERE id = ?", arguments: [gone])
            }
            for picture in pictures {
                try db.execute(
                    sql: """
                        INSERT INTO meeting_pictures (id, meeting_id, at_seconds, body, file_name, taken_at)
                        VALUES (?, ?, ?, ?, NULL, ?)
                        ON CONFLICT(id) DO UPDATE SET body = excluded.body, at_seconds = excluded.at_seconds
                        """,
                    arguments: [
                        picture.id.uuidString, id.uuidString, picture.at, picture.text,
                        picture.takenAt.timeIntervalSince1970,
                    ]
                )
            }
            return files
        }
        // A picture another Mac deleted, as with the turn it was taken in, loses its file here too.
        removePictureFiles(files, ofMeeting: id)
    }

    public func deletePictures(_ ids: Set<UUID>, ofMeeting id: UUID) throws {
        guard !ids.isEmpty else { return }
        let files = try writer.write { db in
            var files: [String] = []
            for picture in ids {
                let arguments: StatementArguments = [picture.uuidString, id.uuidString]
                let match = "FROM meeting_pictures WHERE id = ? AND meeting_id = ?"
                if let name = try String.fetchOne(db, sql: "SELECT file_name \(match)", arguments: arguments) {
                    files.append(name)
                }
                try db.execute(sql: "DELETE \(match)", arguments: arguments)
            }
            return files
        }
        removePictureFiles(files, ofMeeting: id)
    }

    private func removePictureFiles(_ names: [String], ofMeeting id: UUID) {
        let folder = picturesFolder.appendingPathComponent(id.uuidString, isDirectory: true)
        for name in names {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}
