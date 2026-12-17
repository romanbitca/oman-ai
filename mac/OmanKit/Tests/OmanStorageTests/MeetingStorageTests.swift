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

    @Test func searchFindsTheFirstTurnWithTheWordsInEachMeeting() throws {
        let database = try OmanDatabase.inMemory()
        let pricing = meeting("Pricing review", at: 5_000)
        let standUp = meeting("Stand-up", at: 1_000)
        try database.saveMeeting(pricing)
        try database.saveMeeting(standUp)
        let invoice = MeetingTurn(start: 12, end: 15, speaker: MeetingSpeaker(rawValue: "Dana Kim"), text: "The invoice went out.")
        try database.setTurns(
            [
                MeetingTurn(start: 1, end: 2, speaker: .you, text: "Shall we start?"),
                invoice,
                MeetingTurn(start: 20, end: 22, speaker: .you, text: "And the second invoice?"),
            ],
            ofMeeting: pricing.id
        )
        try database.setTurns([MeetingTurn(start: 1, end: 2, speaker: .you, text: "A 40% discount.")], ofMeeting: standUp.id)

        #expect(try database.firstTurns(saying: "INVOICE") == [pricing.id: invoice])
        #expect(try database.firstTurns(saying: "40%")[standUp.id]?.text == "A 40% discount.")
        #expect(try database.firstTurns(saying: "4_%").isEmpty)
        #expect(try database.firstTurns(saying: " ").isEmpty)
        #expect(Set(try database.firstTurns(saying: "a").keys) == [pricing.id, standUp.id])
    }

    @Test func foldersComeInTheOrderTheyWereDraggedTo() throws {
        let database = try OmanDatabase.inMemory()
        let clients = MeetingFolder(name: "Clients", createdAt: Date(timeIntervalSince1970: 100))
        let team = MeetingFolder(name: "Team", createdAt: Date(timeIntervalSince1970: 200))
        let hiring = MeetingFolder(name: "Hiring", createdAt: Date(timeIntervalSince1970: 300))
        for folder in [clients, team, hiring] { try database.saveMeetingFolder(folder) }
        let columns = try database.writer.read { db in try db.columns(in: "meeting_folders").map(\.name) }
        #expect(columns.contains("position"))

        // Hiring dragged to the top.
        let moved = MeetingFolder.moving(try database.meetingFolders(), from: [2], to: 0)
        #expect(moved.map(\.name) == ["Hiring", "Clients", "Team"])
        #expect(moved.map(\.position) == [0, 1, 2])
        for folder in moved { try database.saveMeetingFolder(folder) }
        #expect(try database.meetingFolders().map(\.name) == ["Hiring", "Clients", "Team"])

        // A new folder, and one saved without a place, as by an older version on another Mac, come last and keep it.
        let oneOnOnes = MeetingFolder(name: "1:1s", createdAt: Date(timeIntervalSince1970: 50))
        try database.saveMeetingFolder(oneOnOnes)
        var renamed = clients
        renamed.name = "Customers"
        try database.saveMeetingFolder(renamed)
        #expect(try database.meetingFolders().map(\.name) == ["Hiring", "Customers", "Team", "1:1s"])

        // Moving a folder to where it is changes nothing.
        let folders = try database.meetingFolders()
        #expect(MeetingFolder.moving(folders, from: [1], to: 1) == folders)
        #expect(MeetingFolder.moving(folders, from: [1], to: 2) == folders)
        #expect(MeetingFolder.moving(folders, from: [0], to: 4).map(\.name) == ["Customers", "Team", "1:1s", "Hiring"])
        #expect(MeetingFolder.moving(folders, from: [0, 2], to: 4).map(\.name) == ["Customers", "1:1s", "Hiring", "Team"])
    }

    @Test func aMeetingKeepsItsCalendarSeriesWhenSavedWithoutOne() throws {
        let database = try OmanDatabase.inMemory()
        var standUp = meeting("Stand-up", at: 1_000)
        try database.saveMeeting(standUp)
        #expect(try database.meeting(id: standUp.id)?.calendarSeries == nil)

        standUp.calendarSeries = "standup"
        try database.saveMeeting(standUp)
        #expect(try database.meeting(id: standUp.id)?.calendarSeries == "standup")
        // As the recording saves the meeting it began with, or an older OmanAI syncs it.
        let stopped = Meeting(
            id: standUp.id, title: standUp.title, startedAt: standUp.startedAt, endedAt: standUp.endedAt, app: standUp.app
        )
        try database.saveMeeting(stopped)
        #expect(try database.meetings().first?.calendarSeries == "standup")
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

    @Test func talkIsSummedForEachMeetingAsItsTurnsAre() throws {
        let database = try OmanDatabase.inMemory()
        let pricing = meeting("Pricing review", at: 5_000)
        let standUp = meeting("Stand-up", at: 1_000)
        let silent = meeting("Nobody spoke", at: 9_000)
        try database.saveMeeting(pricing)
        try database.saveMeeting(standUp)
        try database.saveMeeting(silent)
        try database.setTurns([
            MeetingTurn(start: 0, end: 30, speaker: .you, text: "Hello."),
            MeetingTurn(start: 30, end: 120, speaker: .speaker(1), text: "Thanks."),
            MeetingTurn(start: 120, end: 150, speaker: .you, text: "Forty seats."),
            // A turn whose end came before its start counts for nothing, as talk time has it.
            MeetingTurn(start: 160, end: 150, speaker: .others, text: "Odd."),
        ], ofMeeting: pricing.id)
        try database.setTurns([MeetingTurn(start: 1, end: 11, speaker: .others, text: "Morning.")], ofMeeting: standUp.id)

        let talk = try database.talkByMeeting()
        #expect(talk == [pricing.id: MeetingTalk(you: 60, all: 150), standUp.id: MeetingTalk(you: 0, all: 10)])
        // The same as reading each meeting's turns.
        let byTurns = try database.meetings().reduce(into: [UUID: MeetingTalk]()) { talk, meeting in
            let turns = try database.turns(ofMeeting: meeting.id)
            if !turns.isEmpty { talk[meeting.id] = MeetingTalk.of(turns) }
        }
        #expect(talk == byTurns)
    }

    @Test func theNamedSpeakersOfEachMeetingAreReadInTheOrderTheyFirstSpoke() throws {
        let database = try OmanDatabase.inMemory()
        let named = meeting("Design review", at: 5_000)
        let unnamed = meeting("Stand-up", at: 1_000)
        try database.saveMeeting(named)
        try database.saveMeeting(unnamed)
        try database.setTurns([
            MeetingTurn(start: 0, end: 10, speaker: .you, text: "Hello."),
            MeetingTurn(start: 10, end: 20, speaker: MeetingSpeaker(rawValue: "Theo Park"), text: "Hi."),
            MeetingTurn(start: 20, end: 30, speaker: .speaker(2), text: "Morning."),
            MeetingTurn(start: 30, end: 40, speaker: MeetingSpeaker(rawValue: "Dana Kim"), text: "Shall we start?"),
            MeetingTurn(start: 40, end: 50, speaker: MeetingSpeaker(rawValue: "Theo Park"), text: "Yes."),
        ], ofMeeting: named.id)
        try database.setTurns([
            MeetingTurn(start: 0, end: 10, speaker: .others, text: "Morning."),
        ], ofMeeting: unnamed.id)

        let names = try database.speakerNamesByMeeting()
        #expect(names == [named.id: ["Theo Park", "Dana Kim"]])
        // The same as reading each meeting's turns.
        #expect(names[named.id] == MeetingSpeaker.namedInOrder(try database.turns(ofMeeting: named.id)))
    }
}

@Suite struct MeetingChatStorageTests {
    private func savedMeeting(in database: OmanDatabase) throws -> Meeting {
        let meeting = Meeting(title: "Pricing review", startedAt: Date(timeIntervalSince1970: 5_000), app: .meet)
        try database.saveMeeting(meeting)
        return meeting
    }

    @Test func aChatComesBackInOrderAndIsNamedByItsFirstQuestion() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = try savedMeeting(in: database)
        let chat = UUID()
        let question = MeetingChatMessage(
            chatID: chat, role: .person, text: "What did I promise to do?\nList it.",
            createdAt: Date(timeIntervalSince1970: 6_000)
        )
        let answer = MeetingChatMessage(
            chatID: chat, role: .claude, text: "- Send the order form. [01:22]",
            createdAt: Date(timeIntervalSince1970: 6_002), model: "claude-haiku-5-5"
        )
        try database.addChatMessage(question, toMeeting: meeting.id)
        try database.addChatMessage(answer, toMeeting: meeting.id)

        #expect(try database.chatMessages(inChat: chat) == [question, answer])
        #expect(try database.chats(ofMeeting: meeting.id) == [
            MeetingChatSummary(id: chat, title: "What did I promise to do?", startedAt: question.createdAt),
        ])
    }

    @Test func chatsAreListedNewestFirstAndOnlyForTheirMeeting() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = try savedMeeting(in: database)
        let other = Meeting(title: "Stand-up", startedAt: Date(timeIntervalSince1970: 1_000))
        try database.saveMeeting(other)
        let older = UUID()
        let newer = UUID()
        try database.addChatMessage(
            MeetingChatMessage(chatID: older, role: .person, text: "Who spoke first?", createdAt: Date(timeIntervalSince1970: 10)),
            toMeeting: meeting.id
        )
        try database.addChatMessage(
            MeetingChatMessage(chatID: newer, role: .person, text: "Any dates?", createdAt: Date(timeIntervalSince1970: 20)),
            toMeeting: meeting.id
        )
        try database.addChatMessage(
            MeetingChatMessage(chatID: UUID(), role: .person, text: "Elsewhere", createdAt: Date(timeIntervalSince1970: 30)),
            toMeeting: other.id
        )

        #expect(try database.chats(ofMeeting: meeting.id).map(\.id) == [newer, older])
    }

    @Test func anAnswerSavedAgainIsChangedNotAdded() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = try savedMeeting(in: database)
        let chat = UUID()
        var answer = MeetingChatMessage(chatID: chat, role: .claude, text: "Four", createdAt: Date(timeIntervalSince1970: 1))
        try database.addChatMessage(answer, toMeeting: meeting.id)
        answer.text = "Four things."
        try database.addChatMessage(answer, toMeeting: meeting.id)

        #expect(try database.chatMessages(inChat: chat) == [answer])
    }

    @Test func deletingAChatOrItsMeetingDeletesItsMessages() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = try savedMeeting(in: database)
        let first = UUID()
        let second = UUID()
        try database.addChatMessage(MeetingChatMessage(chatID: first, role: .person, text: "One"), toMeeting: meeting.id)
        try database.addChatMessage(MeetingChatMessage(chatID: second, role: .person, text: "Two"), toMeeting: meeting.id)

        try database.deleteChat(id: first)
        #expect(try database.chatMessages(inChat: first).isEmpty)
        #expect(try database.chats(ofMeeting: meeting.id).map(\.id) == [second])

        try database.deleteMeeting(id: meeting.id)
        let left = try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM meeting_chat_messages") }
        #expect(left == 0)
    }
}
