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
