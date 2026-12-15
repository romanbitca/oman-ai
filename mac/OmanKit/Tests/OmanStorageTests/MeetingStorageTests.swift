import Foundation
import GRDB
import Testing
@testable import OmanCore
@testable import OmanStorage

@Suite struct MeetingStorageTests {
    private func meeting(_ title: String, at seconds: TimeInterval, folder: UUID? = nil) -> Meeting {
        Meeting(
            title: title, startedAt: Date(timeIntervalSince1970: seconds),
            endedAt: Date(timeIntervalSince1970: seconds + 1_800), app: .zoom, folderID: folder
        )
    }

    @Test func turnsAreKeptAsTextWithTheirTimes() throws {
        let database = try OmanDatabase.inMemory()
        let columns = try database.writer.read { db in try db.columns(in: "meeting_turns").map(\.name) }
        #expect(columns == ["meeting_id", "position", "start_seconds", "end_seconds", "speaker", "body"])
    }

    @Test func meetingsComeBackNewestFirstAsSaved() throws {
        let database = try OmanDatabase.inMemory()
        let older = meeting("Stand-up", at: 1_000)
        var newer = meeting("Pricing review", at: 5_000)
        newer.state = .failed
        newer.problem = "Parakeet stopped."
        let recording = Meeting(title: "Meeting", startedAt: Date(timeIntervalSince1970: 9_000), app: .mac, state: .recording)
        try database.saveMeeting(older)
        try database.saveMeeting(newer)
        try database.saveMeeting(recording)

        #expect(try database.meetings() == [recording, newer, older])
        #expect(try database.meeting(id: newer.id) == newer)
        #expect(try database.meeting(id: UUID()) == nil)
    }

    @Test func turnsAreReplacedWholeAndKeptWhenTheMeetingChanges() throws {
        let database = try OmanDatabase.inMemory()
        var pricing = meeting("Pricing review", at: 5_000)
        try database.saveMeeting(pricing)
        let first = [
            MeetingTurn(start: 12, end: 15.5, speaker: .others, text: "Thanks for the time."),
            MeetingTurn(start: 16, end: 18, speaker: .you, text: "Forty seats."),
        ]
        try database.setTurns(first, ofMeeting: pricing.id)
        #expect(try database.turns(ofMeeting: pricing.id) == first)

        // Saving the meeting again, as a rename does, keeps its transcript.
        pricing.title = "Pricing, round two"
        try database.saveMeeting(pricing)
        #expect(try database.turns(ofMeeting: pricing.id) == first)
        #expect(try database.meeting(id: pricing.id)?.title == "Pricing, round two")

        let second = [MeetingTurn(start: 1, end: 2, speaker: .you, text: "Hello.")]
        try database.setTurns(second, ofMeeting: pricing.id)
        #expect(try database.turns(ofMeeting: pricing.id) == second)
    }

    @Test func searchFindsTheWordsAsTyped() throws {
        let database = try OmanDatabase.inMemory()
        let pricing = meeting("Pricing review", at: 5_000)
        let standUp = meeting("Stand-up", at: 1_000)
        try database.saveMeeting(pricing)
        try database.saveMeeting(standUp)
        try database.setTurns([MeetingTurn(start: 1, end: 2, speaker: .others, text: "A 40% discount.")], ofMeeting: pricing.id)
        try database.setTurns([MeetingTurn(start: 1, end: 2, speaker: .you, text: "Hello all, done_today.")], ofMeeting: standUp.id)

        #expect(try database.meetingIDs(saying: "40%") == [pricing.id])
        #expect(try database.meetingIDs(saying: "HELLO") == [standUp.id])
        #expect(try database.meetingIDs(saying: "done_today") == [standUp.id])
        // % and _ are themselves, not any letters.
        #expect(try database.meetingIDs(saying: "4_%").isEmpty)
        #expect(try database.meetingIDs(saying: "%").count == 1)
        #expect(try database.meetingIDs(saying: "  ").isEmpty)
    }

    @Test func foldersKeepTheirOrderAndLeaveTheirMeetingsWhenDeleted() throws {
        let database = try OmanDatabase.inMemory()
        var clients = MeetingFolder(name: "Clients", createdAt: Date(timeIntervalSince1970: 100))
        let team = MeetingFolder(name: "Team", createdAt: Date(timeIntervalSince1970: 200))
        try database.saveMeetingFolder(team)
        try database.saveMeetingFolder(clients)
        #expect(try database.meetingFolders().map(\.name) == ["Clients", "Team"])

        clients.name = "Customers"
        try database.saveMeetingFolder(clients)
        #expect(try database.meetingFolders().map(\.name) == ["Customers", "Team"])

        let pricing = meeting("Pricing review", at: 5_000, folder: clients.id)
        try database.saveMeeting(pricing)
        try database.deleteMeetingFolder(id: clients.id)
        #expect(try database.meetingFolders() == [team])
        #expect(try database.meeting(id: pricing.id)?.folderID == nil)
    }

    @Test func aDeletedMeetingTakesItsTranscriptWithIt() throws {
        let database = try OmanDatabase.inMemory()
        let pricing = meeting("Pricing review", at: 5_000)
        try database.saveMeeting(pricing)
        try database.setTurns([MeetingTurn(start: 1, end: 2, speaker: .you, text: "Hello.")], ofMeeting: pricing.id)
        try database.deleteMeeting(id: pricing.id)

        #expect(try database.meetings().isEmpty)
        let left = try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM meeting_turns") }
        #expect(left == 0)
    }
}
