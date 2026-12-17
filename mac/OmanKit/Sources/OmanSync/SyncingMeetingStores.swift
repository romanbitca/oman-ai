import Foundation
import OmanCore

/// Stands in front of the database's meetings, folders and chats, as `SyncingStores` does for templates. Each change
/// to a meeting with its transcript, a folder or a chat is noted in the ledger with its date and passed on to be sent.
/// A meeting being recorded or written isn't noted: it is, once its transcript is saved. The people invited to a
/// meeting go in its record, so a change to them is a change to the meeting.
public final class SyncingMeetingStores: MeetingStore, MeetingChatStore, MeetingPeopleStore, Sendable {
    private let meetingStore: any MeetingStore
    private let chatStore: any MeetingChatStore
    private let peopleStore: (any MeetingPeopleStore)?
    private let ledger: SyncLedger
    private let now: @Sendable () -> Date
    private let changed: @Sendable (_ recordName: String) -> Void

    public init(
        meetings: any MeetingStore,
        chats: any MeetingChatStore,
        people: (any MeetingPeopleStore)? = nil,
        ledger: SyncLedger,
        now: @escaping @Sendable () -> Date = { Date() },
        changed: @escaping @Sendable (_ recordName: String) -> Void
    ) {
        self.meetingStore = meetings
        self.chatStore = chats
        self.peopleStore = people
        self.ledger = ledger
        self.now = now
        self.changed = changed
    }

    // MARK: Meetings

    public func meetings() throws -> [Meeting] { try meetingStore.meetings() }
    public func meeting(id: UUID) throws -> Meeting? { try meetingStore.meeting(id: id) }
    public func turns(ofMeeting id: UUID) throws -> [MeetingTurn] { try meetingStore.turns(ofMeeting: id) }
    public func meetingIDs(saying text: String) throws -> Set<UUID> { try meetingStore.meetingIDs(saying: text) }
    public func firstTurns(saying text: String) throws -> [UUID: MeetingTurn] { try meetingStore.firstTurns(saying: text) }
    public func meetingFolders() throws -> [MeetingFolder] { try meetingStore.meetingFolders() }
    public func talkByMeeting() throws -> [UUID: MeetingTalk] { try meetingStore.talkByMeeting() }
    public func speakerNamesByMeeting() throws -> [UUID: [String]] { try meetingStore.speakerNamesByMeeting() }

    public func saveMeeting(_ meeting: Meeting) throws {
        let before = try? meetingStore.meeting(id: meeting.id)
        try meetingStore.saveMeeting(meeting)
        if meeting.state == .ready, before != meeting { note(.meeting, meeting.id, deleted: false) }
    }

    public func deleteMeeting(id: UUID) throws {
        // Its chats go with it, here by the database and in iCloud by their own deletions.
        let chatIDs = ((try? chatStore.chats(ofMeeting: id)) ?? []).map(\.id)
        let wasSynced = (try? meetingStore.meeting(id: id))?.state == .ready
        try meetingStore.deleteMeeting(id: id)
        if wasSynced || ledger.item(SyncRecords.recordName(.meeting, id.uuidString)) != nil {
            note(.meeting, id, deleted: true)
        }
        for chatID in chatIDs { note(.meetingChat, chatID, deleted: true) }
    }

    public func setTurns(_ turns: [MeetingTurn], ofMeeting id: UUID) throws {
        let before = try? meetingStore.turns(ofMeeting: id)
        try meetingStore.setTurns(turns, ofMeeting: id)
        if before != turns, (try? meetingStore.meeting(id: id))?.state == .ready { note(.meeting, id, deleted: false) }
    }

    public func saveMeetingFolder(_ folder: MeetingFolder) throws {
        let before = try? meetingStore.meetingFolders().first { $0.id == folder.id }
        try meetingStore.saveMeetingFolder(folder)
        if before != folder { note(.meetingFolder, folder.id, deleted: false) }
    }

    public func deleteMeetingFolder(id: UUID) throws {
        // Its meetings stay, in no folder: each is a change to send.
        let inFolder = ((try? meetingStore.meetings()) ?? []).filter { $0.folderID == id && $0.state == .ready }
        try meetingStore.deleteMeetingFolder(id: id)
        note(.meetingFolder, id, deleted: true)
        for meeting in inFolder { note(.meeting, meeting.id, deleted: false) }
    }

    // MARK: People

    public func people(ofMeeting id: UUID) throws -> [CalendarPerson] { try peopleStore?.people(ofMeeting: id) ?? [] }
    public func peopleByMeeting() throws -> [UUID: [CalendarPerson]] { try peopleStore?.peopleByMeeting() ?? [:] }

    public func setPeople(_ people: [CalendarPerson], ofMeeting id: UUID) throws {
        guard let peopleStore else { return }
        let before = try? peopleStore.people(ofMeeting: id)
        try peopleStore.setPeople(people, ofMeeting: id)
        if before != people, (try? meetingStore.meeting(id: id))?.state == .ready { note(.meeting, id, deleted: false) }
    }

    // MARK: Chats

    public func chats(ofMeeting id: UUID) throws -> [MeetingChatSummary] { try chatStore.chats(ofMeeting: id) }
    public func chatMessages(inChat id: UUID) throws -> [MeetingChatMessage] { try chatStore.chatMessages(inChat: id) }
    public func meetingID(ofChat id: UUID) throws -> UUID? { try chatStore.meetingID(ofChat: id) }

    public func addChatMessage(_ message: MeetingChatMessage, toMeeting meetingID: UUID) throws {
        try chatStore.addChatMessage(message, toMeeting: meetingID)
        note(.meetingChat, message.chatID, deleted: false)
    }

    public func deleteChat(id: UUID) throws {
        try chatStore.deleteChat(id: id)
        note(.meetingChat, id, deleted: true)
    }

    private func note(_ kind: SyncRecords.Kind, _ id: UUID, deleted: Bool) {
        let name = SyncRecords.recordName(kind, id.uuidString)
        ledger.setItem(SyncMerge.Item(modified: now(), isDeleted: deleted), for: name)
        changed(name)
    }
}
