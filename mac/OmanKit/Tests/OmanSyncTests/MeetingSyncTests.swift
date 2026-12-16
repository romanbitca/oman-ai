import CloudKit
import Foundation
import OmanCore
import Testing

@testable import OmanSync

final class MemoryMeetings: MeetingStore, MeetingChatStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Meeting] = []
    private var turnsByMeeting: [UUID: [MeetingTurn]] = [:]
    private var folders: [MeetingFolder] = []
    private var messages: [(meeting: UUID, message: MeetingChatMessage)] = []

    func meetings() throws -> [Meeting] { lock.withLock { stored } }
    func meeting(id: UUID) throws -> Meeting? { lock.withLock { stored.first { $0.id == id } } }

    func saveMeeting(_ meeting: Meeting) throws {
        lock.withLock {
            if let index = stored.firstIndex(where: { $0.id == meeting.id }) {
                stored[index] = meeting
            } else {
                stored.append(meeting)
            }
        }
    }

    func deleteMeeting(id: UUID) throws {
        lock.withLock {
            stored.removeAll { $0.id == id }
            messages.removeAll { $0.meeting == id }
        }
    }

    func turns(ofMeeting id: UUID) throws -> [MeetingTurn] { lock.withLock { turnsByMeeting[id] ?? [] } }
    func setTurns(_ turns: [MeetingTurn], ofMeeting id: UUID) throws { lock.withLock { turnsByMeeting[id] = turns } }
    func meetingIDs(saying text: String) throws -> Set<UUID> { [] }
    func meetingFolders() throws -> [MeetingFolder] { lock.withLock { folders } }

    func saveMeetingFolder(_ folder: MeetingFolder) throws {
        lock.withLock {
            folders.removeAll { $0.id == folder.id }
            folders.append(folder)
        }
    }

    func deleteMeetingFolder(id: UUID) throws {
        lock.withLock {
            folders.removeAll { $0.id == id }
            for index in stored.indices where stored[index].folderID == id { stored[index].folderID = nil }
        }
    }

    func chats(ofMeeting id: UUID) throws -> [MeetingChatSummary] {
        lock.withLock {
            var seen: [UUID] = []
            for entry in messages where entry.meeting == id && !seen.contains(entry.message.chatID) {
                seen.append(entry.message.chatID)
            }
            return seen.map { MeetingChatSummary(id: $0, title: "", startedAt: Date()) }
        }
    }

    func chatMessages(inChat id: UUID) throws -> [MeetingChatMessage] {
        lock.withLock { messages.map(\.message).filter { $0.chatID == id } }
    }

    func meetingID(ofChat id: UUID) throws -> UUID? {
        lock.withLock { messages.first { $0.message.chatID == id }?.meeting }
    }

    func addChatMessage(_ message: MeetingChatMessage, toMeeting meetingID: UUID) throws {
        lock.withLock { messages.append((meetingID, message)) }
    }

    func deleteChat(id: UUID) throws { lock.withLock { messages.removeAll { $0.message.chatID == id } } }
}

private func date(_ seconds: TimeInterval) -> Date {
    Date(timeIntervalSince1970: seconds)
}

@Suite struct MeetingRecordTests {
    private func record(_ kind: SyncRecords.Kind, _ id: UUID) -> CKRecord {
        CKRecord(recordType: kind.rawValue, recordID: SyncRecords.recordID(SyncRecords.recordName(kind, id.uuidString)))
    }

    @Test func aMeetingWithItsTranscriptComesBackWhole() {
        let meeting = Meeting(
            title: "Pricing review", startedAt: date(1_000), endedAt: date(4_600), app: .meet, folderID: UUID()
        )
        let turns = [
            MeetingTurn(start: 0, end: 4.5, speaker: .you, text: "Shall we start?"),
            MeetingTurn(start: 5, end: 9, speaker: MeetingSpeaker(rawValue: "speaker1"), text: "Yes."),
        ]
        let record = record(.meeting, meeting.id)
        SyncRecords.write(meeting, turns: turns, modified: date(5), into: record)
        let back = SyncRecords.meeting(from: record)
        #expect(back?.meeting == meeting)
        #expect(back?.turns == turns)
        #expect(SyncRecords.modified(record) == date(5))
    }

    @Test func screenTextGoesWithTheMeetingAndThePicturesDont() {
        let meeting = Meeting(title: "Slides", startedAt: date(0))
        let screen = [MeetingPicture(meetingID: meeting.id, at: 12, text: "Agenda", fileName: "a.jpg", takenAt: date(12))]
        let record = record(.meeting, meeting.id)
        SyncRecords.write(meeting, turns: [], screen: screen, modified: date(1), into: record)
        let back = SyncRecords.screen(from: record, meetingID: meeting.id)
        #expect(back.map(\.text) == ["Agenda"])
        #expect(back.map(\.id) == screen.map(\.id))
        #expect(back.first?.fileName == nil)
    }

    @Test func aLongTranscriptIsPackedSmall() throws {
        let turns = (0..<2_000).map {
            MeetingTurn(start: Double($0) * 2, end: Double($0) * 2 + 1.5, speaker: .others, text: "We talked about the plan for next week, item \($0).")
        }
        let meeting = Meeting(title: "Long", startedAt: date(0))
        let record = record(.meeting, meeting.id)
        SyncRecords.write(meeting, turns: turns, modified: date(1), into: record)
        let packed = try #require(record.encryptedValues["turns"] as? Data)
        #expect(packed.count < 200_000, "A record holds 1 MB")
        #expect(SyncRecords.meeting(from: record)?.turns == turns)
    }

    @Test func aFolderAndAChatComeBackWhole() {
        let folder = MeetingFolder(name: "Clients", createdAt: date(30))
        let folderRecord = record(.meetingFolder, folder.id)
        SyncRecords.write(folder, modified: date(2), into: folderRecord)
        #expect(SyncRecords.meetingFolder(from: folderRecord) == folder)

        let chatID = UUID()
        let meetingID = UUID()
        let messages = [
            MeetingChatMessage(chatID: chatID, role: .person, text: "What did we decide?", createdAt: date(10)),
            MeetingChatMessage(chatID: chatID, role: .claude, text: "To ship [01:12].", createdAt: date(11), model: "haiku"),
        ]
        let chatRecord = record(.meetingChat, chatID)
        SyncRecords.write(chatMessages: messages, meetingID: meetingID, modified: date(3), into: chatRecord)
        let back = SyncRecords.meetingChat(from: chatRecord)
        #expect(back?.meetingID == meetingID)
        #expect(back?.messages == messages)
    }

    @Test func aChatContinuedOnTwoDevicesKeepsEveryMessage() {
        let chatID = UUID()
        let shared = MeetingChatMessage(chatID: chatID, role: .person, text: "Q1", createdAt: date(1))
        let answered = MeetingChatMessage(id: UUID(), chatID: chatID, role: .claude, text: "A1 in full", createdAt: date(2))
        var partial = answered
        partial.text = "A1"
        let here = MeetingChatMessage(chatID: chatID, role: .person, text: "Q2 here", createdAt: date(3))
        let there = MeetingChatMessage(chatID: chatID, role: .person, text: "Q2 there", createdAt: date(4))

        let merged = SyncMerge.mergedChat(local: [shared, partial, here], remote: [shared, answered, there])
        #expect(merged.messages == [shared, answered, here, there])
        #expect(merged.sendsLocal)

        let same = SyncMerge.mergedChat(local: [shared], remote: [shared, answered])
        #expect(same.messages == [shared, answered])
        #expect(!same.sendsLocal)
    }
}

@Suite struct SyncingMeetingStoresTests {
    private func make() -> (SyncingMeetingStores, MemoryMeetings, SyncLedger, ChangeLog) {
        let base = MemoryMeetings()
        let ledger = SyncLedger(fileURL: nil)
        let log = ChangeLog()
        let stores = SyncingMeetingStores(
            meetings: base, chats: base, ledger: ledger, now: { date(100) }, changed: { log.add($0) }
        )
        return (stores, base, ledger, log)
    }

    @Test func aMeetingIsNotedOnlyOnceItsTranscriptIsSaved() throws {
        let (stores, _, ledger, log) = make()
        var meeting = Meeting(title: "Sync", startedAt: date(0), state: .recording)
        try stores.saveMeeting(meeting)
        meeting.state = .transcribing
        try stores.saveMeeting(meeting)
        try stores.setTurns([MeetingTurn(start: 0, end: 1, speaker: .you, text: "Hi")], ofMeeting: meeting.id)
        #expect(log.all.isEmpty, "A meeting being recorded or written stays here")

        meeting.state = .ready
        try stores.saveMeeting(meeting)
        let name = SyncRecords.recordName(.meeting, meeting.id.uuidString)
        #expect(log.all == [name])
        #expect(ledger.item(name) == SyncMerge.Item(modified: date(100)))

        try stores.setTurns([MeetingTurn(start: 0, end: 1, speaker: .you, text: "Hi")], ofMeeting: meeting.id)
        #expect(log.all == [name], "The same transcript again sends nothing")
        try stores.setTurns([MeetingTurn(start: 0, end: 1, speaker: .you, text: "Hello")], ofMeeting: meeting.id)
        #expect(log.all == [name, name])
    }

    @Test func deletingAMeetingDeletesItsChatsToo() throws {
        let (stores, base, ledger, log) = make()
        let meeting = Meeting(title: "Gone", startedAt: date(0))
        try base.saveMeeting(meeting)
        let chatID = UUID()
        try base.addChatMessage(MeetingChatMessage(chatID: chatID, role: .person, text: "Q"), toMeeting: meeting.id)

        try stores.deleteMeeting(id: meeting.id)
        let meetingName = SyncRecords.recordName(.meeting, meeting.id.uuidString)
        let chatName = SyncRecords.recordName(.meetingChat, chatID.uuidString)
        #expect(log.all == [meetingName, chatName])
        #expect(ledger.item(meetingName)?.isDeleted == true)
        #expect(ledger.item(chatName)?.isDeleted == true)
    }

    @Test func deletingAFolderSendsItsMeetingsWithoutIt() throws {
        let (stores, base, _, log) = make()
        let folder = MeetingFolder(name: "Clients")
        try stores.saveMeetingFolder(folder)
        let meeting = Meeting(title: "In it", startedAt: date(0), folderID: folder.id)
        try base.saveMeeting(meeting)

        try stores.deleteMeetingFolder(id: folder.id)
        let folderName = SyncRecords.recordName(.meetingFolder, folder.id.uuidString)
        #expect(log.all == [folderName, folderName, SyncRecords.recordName(.meeting, meeting.id.uuidString)])
        #expect(try base.meeting(id: meeting.id)?.folderID == nil)
    }

    @Test func eachChatMessageSendsItsChat() throws {
        let (stores, base, _, log) = make()
        let meeting = Meeting(title: "Ask", startedAt: date(0))
        try base.saveMeeting(meeting)
        let chatID = UUID()
        try stores.addChatMessage(MeetingChatMessage(chatID: chatID, role: .person, text: "Q"), toMeeting: meeting.id)
        #expect(log.all == [SyncRecords.recordName(.meetingChat, chatID.uuidString)])
        #expect(try stores.meetingID(ofChat: chatID) == meeting.id)
    }
}
