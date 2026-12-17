import CloudKit
import Foundation
import OmanCore

/// What OmanAI keeps in the person's own iCloud, in a zone of its own: a record for each template and each action,
/// one for the settings that follow the person, one for each meeting with its transcript, each meeting folder and
/// each chat about a meeting, and one for each dictation kept. What they wrote is in encrypted fields, which iCloud encrypts on
/// the device with keys only the person's devices hold; only the dates of changes are readable to iCloud.
public enum SyncRecords {
    public static let zoneName = "OmanAI"
    /// The name of the one settings record.
    public static let settingsName = "shared"

    public enum Kind: String, Sendable, CaseIterable {
        case style = "Style"
        case action = "Action"
        case settings = "Settings"
        case meeting = "Meeting"
        case meetingFolder = "MeetingFolder"
        case meetingChat = "MeetingChat"
        case dictation = "Dictation"
    }

    public static var zoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
    }

    /// The record's name: its kind, a dot, and the template's or action's identifier.
    public static func recordName(_ kind: Kind, _ name: String) -> String {
        "\(kind.rawValue).\(name)"
    }

    public static func recordID(_ recordName: String) -> CKRecord.ID {
        CKRecord.ID(recordName: recordName, zoneID: zoneID)
    }

    public static var settingsRecordName: String { recordName(.settings, settingsName) }

    /// The kind and name a record's name stands for, or nil for one OmanAI didn't make.
    public static func parse(_ recordName: String) -> (kind: Kind, name: String)? {
        let parts = recordName.split(separator: ".", maxSplits: 1)
        guard parts.count == 2, let kind = Kind(rawValue: String(parts[0])), !parts[1].isEmpty else { return nil }
        return (kind, String(parts[1]))
    }

    /// When the record's content last changed, as the device that changed it said.
    public static func modified(_ record: CKRecord) -> Date {
        record["modified"] as? Date ?? SyncMerge.unknownDate
    }

    // MARK: The parts iCloud needs to see a save as a change to a record it has

    public static func systemFields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    /// An empty record with the given system fields, to fill in and save.
    public static func record(systemFields data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    // MARK: Templates

    private struct Sample: Codable {
        var id: UUID
        var text: String
    }

    public static func write(_ style: WritingStyle, modified: Date, into record: CKRecord) {
        record.encryptedValues["name"] = style.name
        record.encryptedValues["note"] = style.note
        record.encryptedValues["samples"] = try? JSONEncoder().encode(
            style.samples.map { Sample(id: $0.id, text: $0.text) }
        )
        record["modified"] = modified
    }

    public static func style(from record: CKRecord) -> WritingStyle? {
        guard let (kind, name) = parse(record.recordID.recordName), kind == .style,
              let id = UUID(uuidString: name) else { return nil }
        let samples = (record.encryptedValues["samples"] as? Data)
            .flatMap { try? JSONDecoder().decode([Sample].self, from: $0) } ?? []
        return WritingStyle(
            id: id,
            name: record.encryptedValues["name"] as? String ?? "",
            note: record.encryptedValues["note"] as? String ?? "",
            samples: samples.map { StyleSample(id: $0.id, text: $0.text) }
        )
    }

    // MARK: Actions

    public static func write(_ action: CustomAction, modified: Date, into record: CKRecord) {
        record.encryptedValues["name"] = action.name
        record.encryptedValues["instruction"] = action.instruction
        record.encryptedValues["output"] = action.output.rawValue
        record["modified"] = modified
    }

    public static func action(from record: CKRecord) -> CustomAction? {
        guard let (kind, name) = parse(record.recordID.recordName), kind == .action,
              let id = UUID(uuidString: name) else { return nil }
        return CustomAction(
            id: id,
            name: record.encryptedValues["name"] as? String ?? "",
            instruction: record.encryptedValues["instruction"] as? String ?? "",
            output: (record.encryptedValues["output"] as? String).flatMap(CustomAction.Output.init(rawValue:)) ?? .paste
        )
    }

    // MARK: Settings

    /// Writes each field's value as one JSON object, and when each changed as another.
    public static func write(_ settings: SyncMerge.Settings, into record: CKRecord) {
        var values: [String: Any] = [:]
        for (name, data) in settings.fields {
            values[name] = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
        }
        record.encryptedValues["values"] = try? JSONSerialization.data(withJSONObject: values, options: .sortedKeys)
        record.encryptedValues["dates"] = try? JSONEncoder().encode(
            settings.dates.mapValues(\.timeIntervalSince1970)
        )
        record["modified"] = settings.dates.values.max() ?? SyncMerge.unknownDate
    }

    public static func settings(from record: CKRecord) -> SyncMerge.Settings? {
        guard let (kind, _) = parse(record.recordID.recordName), kind == .settings,
              let valuesData = record.encryptedValues["values"] as? Data,
              let values = (try? JSONSerialization.jsonObject(with: valuesData)) as? [String: Any],
              let datesData = record.encryptedValues["dates"] as? Data,
              let seconds = try? JSONDecoder().decode([String: Double].self, from: datesData) else { return nil }
        var fields: [String: Data] = [:]
        for (name, value) in values {
            fields[name] = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])
        }
        return SyncMerge.Settings(fields: fields, dates: seconds.mapValues { Date(timeIntervalSince1970: $0) })
    }

    // MARK: Meetings

    private struct Turn: Codable {
        var start: TimeInterval
        var end: TimeInterval
        var speaker: String
        var text: String
    }

    /// A transcript is about 50 KB an hour as JSON, and much less once compressed: a record holds 1 MB.
    static func packed<T: Encodable>(_ value: T) -> Data? {
        guard let json = try? JSONEncoder().encode(value) else { return nil }
        return try? (json as NSData).compressed(using: .lzfse) as Data
    }

    static func unpacked<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data, let json = try? (data as NSData).decompressed(using: .lzfse) as Data else { return nil }
        return try? JSONDecoder().decode(type, from: json)
    }

    private struct ScreenTextEntry: Codable {
        var id: UUID
        var at: TimeInterval
        var text: String
        var takenAt: Date
    }

    private struct Person: Codable {
        var name: String?
        var email: String
    }

    /// Only a meeting with its transcript is synced: one being recorded or written stays on the Mac doing it. Its
    /// screen pictures' text goes with it; the pictures stay on the Mac that took them. The people invited, from the
    /// calendar, go with it when the device keeps them, as an empty list when there are none.
    public static func write(
        _ meeting: Meeting, turns: [MeetingTurn], screen: [MeetingPicture] = [], people: [CalendarPerson]? = nil,
        modified: Date, into record: CKRecord
    ) {
        record.encryptedValues["screen"] = screen.isEmpty ? nil : packed(
            screen.map { ScreenTextEntry(id: $0.id, at: $0.at, text: $0.text, takenAt: $0.takenAt) }
        )
        if let people {
            record.encryptedValues["people"] = packed(people.map { Person(name: $0.name, email: $0.email) })
        }
        record.encryptedValues["title"] = meeting.title
        record.encryptedValues["startedAt"] = meeting.startedAt.timeIntervalSince1970
        record.encryptedValues["endedAt"] = meeting.endedAt?.timeIntervalSince1970
        record.encryptedValues["appID"] = meeting.app?.id
        record.encryptedValues["appName"] = meeting.app?.name
        record.encryptedValues["folderID"] = meeting.folderID?.uuidString
        record.encryptedValues["series"] = meeting.calendarSeries
        record.encryptedValues["turns"] = packed(
            turns.map { Turn(start: $0.start, end: $0.end, speaker: $0.speaker.rawValue, text: $0.text) }
        )
        record["modified"] = modified
    }

    /// The text of the meeting's screen pictures, without the pictures.
    public static func screen(from record: CKRecord, meetingID: UUID) -> [MeetingPicture] {
        (unpacked([ScreenTextEntry].self, from: record.encryptedValues["screen"] as? Data) ?? []).map {
            MeetingPicture(id: $0.id, meetingID: meetingID, at: $0.at, text: $0.text, takenAt: $0.takenAt)
        }
    }

    /// The people invited to the meeting, or nil when the record has none written, as from an OmanAI before they
    /// synced: then the people this device keeps stay.
    public static func people(from record: CKRecord) -> [CalendarPerson]? {
        unpacked([Person].self, from: record.encryptedValues["people"] as? Data)?.map {
            CalendarPerson(name: $0.name, email: $0.email)
        }
    }

    public static func meeting(from record: CKRecord) -> (meeting: Meeting, turns: [MeetingTurn])? {
        guard let (kind, name) = parse(record.recordID.recordName), kind == .meeting,
              let id = UUID(uuidString: name),
              let started = record.encryptedValues["startedAt"] as? Double,
              let turns = unpacked([Turn].self, from: record.encryptedValues["turns"] as? Data) else { return nil }
        let appID = record.encryptedValues["appID"] as? String
        let appName = record.encryptedValues["appName"] as? String
        let meeting = Meeting(
            id: id,
            title: record.encryptedValues["title"] as? String ?? "",
            startedAt: Date(timeIntervalSince1970: started),
            endedAt: (record.encryptedValues["endedAt"] as? Double).map(Date.init(timeIntervalSince1970:)),
            app: appID.map { MeetingApp(id: $0, name: appName ?? $0) },
            folderID: (record.encryptedValues["folderID"] as? String).flatMap(UUID.init(uuidString:)),
            state: .ready,
            calendarSeries: record.encryptedValues["series"] as? String
        )
        return (meeting, turns.map {
            MeetingTurn(start: $0.start, end: $0.end, speaker: MeetingSpeaker(rawValue: $0.speaker), text: $0.text)
        })
    }

    public static func write(_ folder: MeetingFolder, modified: Date, into record: CKRecord) {
        record.encryptedValues["name"] = folder.name
        record.encryptedValues["createdAt"] = folder.createdAt.timeIntervalSince1970
        record.encryptedValues["position"] = folder.position
        record["modified"] = modified
    }

    public static func meetingFolder(from record: CKRecord) -> MeetingFolder? {
        guard let (kind, name) = parse(record.recordID.recordName), kind == .meetingFolder,
              let id = UUID(uuidString: name) else { return nil }
        return MeetingFolder(
            id: id,
            name: record.encryptedValues["name"] as? String ?? "",
            createdAt: Date(timeIntervalSince1970: record.encryptedValues["createdAt"] as? Double ?? 0),
            position: record.encryptedValues["position"] as? Int
        )
    }

    private struct ChatMessage: Codable {
        var id: UUID
        var role: String
        var text: String
        var createdAt: Date
        var model: String?
    }

    /// A chat: the meeting it is about, and its messages.
    public static func write(
        chatMessages messages: [MeetingChatMessage], meetingID: UUID, modified: Date, into record: CKRecord
    ) {
        record.encryptedValues["meetingID"] = meetingID.uuidString
        record.encryptedValues["messages"] = packed(messages.map {
            ChatMessage(id: $0.id, role: $0.role.rawValue, text: $0.text, createdAt: $0.createdAt, model: $0.model)
        })
        record["modified"] = modified
    }

    public static func meetingChat(from record: CKRecord) -> (meetingID: UUID, messages: [MeetingChatMessage])? {
        guard let (kind, name) = parse(record.recordID.recordName), kind == .meetingChat,
              let chatID = UUID(uuidString: name),
              let meetingID = (record.encryptedValues["meetingID"] as? String).flatMap(UUID.init(uuidString:)),
              let messages = unpacked([ChatMessage].self, from: record.encryptedValues["messages"] as? Data)
        else { return nil }
        // A role written by a later version is left out, as the database does.
        return (meetingID, messages.compactMap { message in
            MeetingChatRole(rawValue: message.role).map {
                MeetingChatMessage(
                    id: message.id, chatID: chatID, role: $0, text: message.text, createdAt: message.createdAt,
                    model: message.model
                )
            }
        })
    }

    // MARK: Dictations

    public static func write(_ dictation: SavedDictation, modified: Date, into record: CKRecord) {
        record.encryptedValues["date"] = dictation.date.timeIntervalSince1970
        record.encryptedValues["text"] = dictation.text
        record.encryptedValues["duration"] = dictation.duration
        record.encryptedValues["model"] = dictation.model
        record.encryptedValues["language"] = dictation.language
        record.encryptedValues["appName"] = dictation.appName
        record.encryptedValues["heardText"] = dictation.heardText
        record["modified"] = modified
    }

    public static func dictation(from record: CKRecord) -> SavedDictation? {
        guard let (kind, name) = parse(record.recordID.recordName), kind == .dictation,
              let id = UUID(uuidString: name),
              let date = record.encryptedValues["date"] as? Double,
              let text = record.encryptedValues["text"] as? String else { return nil }
        return SavedDictation(
            id: id,
            date: Date(timeIntervalSince1970: date),
            text: text,
            duration: record.encryptedValues["duration"] as? Double ?? 0,
            model: record.encryptedValues["model"] as? String ?? "",
            language: record.encryptedValues["language"] as? String,
            appName: record.encryptedValues["appName"] as? String,
            heardText: record.encryptedValues["heardText"] as? String
        )
    }
}
