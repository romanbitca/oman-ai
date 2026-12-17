import Foundation
import GRDB
import OmanCore

extension OmanDatabase: MeetingPeopleStore {
    public func people(ofMeeting id: UUID) throws -> [CalendarPerson] {
        try writer.read { db in
            try Row.fetchAll(
                db,
                sql: "SELECT name, email FROM meeting_people WHERE meeting_id = ? ORDER BY position",
                arguments: [id.uuidString]
            ).map { row in CalendarPerson(name: row["name"], email: row["email"]) }
        }
    }

    public func peopleByMeeting() throws -> [UUID: [CalendarPerson]] {
        try writer.read { db in
            var people: [UUID: [CalendarPerson]] = [:]
            for row in try Row.fetchAll(
                db, sql: "SELECT meeting_id, name, email FROM meeting_people ORDER BY meeting_id, position"
            ) {
                people[try Self.uuid(from: row["meeting_id"]), default: []]
                    .append(CalendarPerson(name: row["name"], email: row["email"]))
            }
            return people
        }
    }

    public func setPeople(_ people: [CalendarPerson], ofMeeting id: UUID) throws {
        try writer.write { db in
            try db.execute(sql: "DELETE FROM meeting_people WHERE meeting_id = ?", arguments: [id.uuidString])
            // A meeting deleted meanwhile keeps no people.
            guard try Bool.fetchOne(
                db, sql: "SELECT EXISTS (SELECT 1 FROM meetings WHERE id = ?)", arguments: [id.uuidString]
            ) == true else { return }
            for (position, person) in people.enumerated() {
                try db.execute(
                    sql: "INSERT INTO meeting_people (meeting_id, position, name, email) VALUES (?, ?, ?, ?)",
                    arguments: [id.uuidString, position, person.name, person.email]
                )
            }
        }
    }
}

extension OmanDatabase {
    /// The meetings a person was in: invited by a name or email that holds the text, or speaking under a name that
    /// holds it. Case and accents don't count. A database from before the calendar has no people, only names.
    public func meetingIDs(withPerson text: String) throws -> Set<UUID> {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return [] }
        func holds(_ value: String?) -> Bool {
            value?.range(of: wanted, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        return try writer.read { db in
            var found = Set<UUID>()
            if try db.tableExists("meeting_people") {
                for row in try Row.fetchAll(db, sql: "SELECT meeting_id, name, email FROM meeting_people")
                where holds(row["name"]) || holds(row["email"]) {
                    found.insert(try Self.uuid(from: row["meeting_id"]))
                }
            }
            for row in try Row.fetchAll(db, sql: "SELECT DISTINCT meeting_id, speaker FROM meeting_turns") {
                let speaker = MeetingSpeaker(rawValue: row["speaker"])
                if speaker.isNamed, holds(speaker.name) { found.insert(try Self.uuid(from: row["meeting_id"])) }
            }
            return found
        }
    }
}
