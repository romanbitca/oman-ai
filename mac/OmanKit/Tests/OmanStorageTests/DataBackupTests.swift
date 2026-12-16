import Foundation
import Testing
@testable import OmanCore
@testable import OmanStorage

@Suite struct DataBackupTests {
    /// A Mac with one of everything, as the file comes from.
    private func filledDatabase() throws -> (OmanDatabase, Meeting) {
        let database = try OmanDatabase.inMemory()
        try database.save(WritingStyle(name: "Warm", note: "Short", samples: [StyleSample(text: "Hi there!")]))
        try database.saveCustomAction(CustomAction(name: "Bullets", instruction: "Make a list"))
        var preferences = AppPreferences()
        preferences.meetingChatModel = .sonnet
        try database.setPreferences(preferences)
        try database.saveDictation(SavedDictation(
            date: Date(timeIntervalSince1970: 1_000), text: "Buy milk", duration: 2, model: "parakeet",
            language: "en", appName: "Notes"
        ))
        let folder = MeetingFolder(name: "Clients")
        try database.saveMeetingFolder(folder)
        let meeting = Meeting(
            title: "Pricing review", startedAt: Date(timeIntervalSince1970: 5_000),
            endedAt: Date(timeIntervalSince1970: 6_800), app: .zoom, folderID: folder.id
        )
        try database.saveMeeting(meeting)
        try database.setTurns([MeetingTurn(start: 1, end: 4, speaker: .you, text: "Forty seats.")], ofMeeting: meeting.id)
        try database.addChatMessage(
            MeetingChatMessage(chatID: UUID(), role: .person, text: "How many seats?"), toMeeting: meeting.id
        )
        try database.record(UsageEntry(
            date: Date(timeIntervalSince1970: 2_000), model: "claude-haiku-5-5", tokens: TokenUsage(input: 10, output: 5),
            cost: 0.001
        ))
        return (database, meeting)
    }

    @Test func aFileCarriesEverythingChosenAndNoKey() throws {
        let (database, _) = try filledDatabase()
        let summary = try database.backupSummary()
        #expect(summary[.styles] == "1")
        #expect(summary[.meetings] == "1 in 1 folder")
        #expect(summary[.chats] == "1")
        #expect(summary[.spending]?.hasPrefix("Since ") == true)

        let data = try database.exportBackup(Set(BackupPart.allCases), device: "Mac mini")
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"format\":\"omanai-backup\""))
        #expect(!text.lowercased().contains("api_key"))

        let info = try OmanDatabase.inMemory().readBackup(data)
        #expect(info.device == "Mac mini")
        #expect(info.counts[.styles] == BackupCount(total: 1, new: 1))
        #expect(info.counts[.dictations] == BackupCount(total: 1, new: 1))
        #expect(info.counts[.meetings] == BackupCount(total: 1, new: 1))
        #expect(info.counts[.chats] == BackupCount(total: 1, new: 1))
        #expect(info.counts[.spending] == BackupCount(total: 1, new: 1))
        #expect(info.counts[.settings] == BackupCount(total: 1, new: 1))
    }

    @Test func importAddsWhatIsMissingAndSkipsWhatIsThere() throws {
        let (source, meeting) = try filledDatabase()
        let data = try source.exportBackup(Set(BackupPart.allCases), device: nil)
        let target = try OmanDatabase.inMemory()
        try target.save(WritingStyle(name: "Mine"))

        // Reading counts only; nothing is added yet.
        _ = try target.readBackup(data)
        #expect(try target.meetings().isEmpty)

        let first = try target.importBackup(
            data, parts: Set(BackupPart.allCases), styles: target, actions: target, settings: target
        )
        #expect(first[.meetings] == BackupCount(total: 1, new: 1))
        #expect(try target.loadStyles().map(\.name).sorted() == ["Mine", "Warm"])
        #expect(try target.loadStyles().first { $0.name == "Warm" }?.samples.map(\.text) == ["Hi there!"])
        #expect(try target.loadCustomActions().map(\.name) == ["Bullets"])
        #expect(try target.preferences().meetingChatModel == .sonnet)
        #expect(try target.savedDictations().map(\.text) == ["Buy milk"])
        #expect(try target.meeting(id: meeting.id) == meeting)
        #expect(try target.turns(ofMeeting: meeting.id).map(\.text) == ["Forty seats."])
        #expect(try target.chats(ofMeeting: meeting.id).count == 1)
        #expect(try target.meetingFolders().map(\.name) == ["Clients"])

        let again = try target.importBackup(
            data, parts: Set(BackupPart.allCases), styles: target, actions: target, settings: target
        )
        #expect(again[.styles] == BackupCount(total: 1, new: 0))
        #expect(again[.dictations] == BackupCount(total: 1, new: 0))
        #expect(again[.meetings] == BackupCount(total: 1, new: 0))
        #expect(again[.chats] == BackupCount(total: 1, new: 0))
        #expect(again[.spending] == BackupCount(total: 1, new: 0))
        #expect(try target.loadStyles().count == 2)
    }

    @Test func onlyTheChosenPartsGoInAndChatsNeedTheirMeeting() throws {
        let (source, meeting) = try filledDatabase()
        let data = try source.exportBackup([.dictations, .chats], device: nil)
        let target = try OmanDatabase.inMemory()
        let counts = try target.importBackup(
            data, parts: [.chats, .settings], styles: target, actions: target, settings: target
        )
        #expect(counts[.settings] == nil)
        #expect(counts[.dictations] == nil)
        #expect(counts[.chats] == BackupCount(total: 1, new: 0))
        #expect(try target.savedDictations().isEmpty)
        #expect(try target.chats(ofMeeting: meeting.id).isEmpty)
    }

    @Test func screenTextGoesWithTheMeetingsAndThePicturesOnlyWhenTicked() throws {
        let (source, meeting) = try filledDatabase()
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])
        let kept = MeetingPicture(meetingID: meeting.id, at: 2, text: "Q3 plan", takenAt: Date(timeIntervalSince1970: 5_002))
        let textOnly = MeetingPicture(meetingID: meeting.id, at: 3, text: "Agenda", takenAt: Date(timeIntervalSince1970: 5_003))
        try source.addPicture(kept, jpeg: jpeg)
        try source.addPicture(textOnly, jpeg: nil)
        #expect(try source.backupSummary()[.pictures]?.hasPrefix("1 (") == true)
        #expect(BackupPart.allCases.filter { !$0.isExportedByDefault } == [.pictures])

        // Without the pictures, the text comes and no file is promised.
        let withoutPictures = try source.exportBackup([.meetings], device: nil)
        let first = try OmanDatabase.inMemory()
        _ = try first.importBackup(withoutPictures, parts: [.meetings], styles: first, actions: first, settings: first)
        let texts = try first.pictures(ofMeeting: meeting.id)
        #expect(texts.map(\.text) == ["Q3 plan", "Agenda"])
        #expect(texts.allSatisfy { $0.fileName == nil })

        // With them, the file comes beside its row, and again adds nothing.
        let withPictures = try source.exportBackup([.meetings, .pictures], device: nil)
        #expect(try first.readBackup(withPictures).counts[.pictures] == BackupCount(total: 1, new: 1))
        let added = try first.importBackup(
            withPictures, parts: [.meetings, .pictures], styles: first, actions: first, settings: first
        )
        #expect(added[.pictures] == BackupCount(total: 1, new: 1))
        let picture = try #require(try first.pictures(ofMeeting: meeting.id).first { $0.id == kept.id })
        let file = try #require(first.pictureFile(picture))
        #expect(try Data(contentsOf: file) == jpeg)
        let again = try first.importBackup(
            withPictures, parts: [.meetings, .pictures], styles: first, actions: first, settings: first
        )
        #expect(again[.pictures] == BackupCount(total: 1, new: 0))

        // A picture whose meeting isn't here is skipped.
        let second = try OmanDatabase.inMemory()
        let skipped = try second.importBackup(withPictures, parts: [.pictures], styles: second, actions: second, settings: second)
        #expect(skipped[.pictures] == BackupCount(total: 1, new: 0))
        #expect(try second.pictures(ofMeeting: meeting.id).isEmpty)
    }

    @Test func aPictureFileNameThatIsAPathIsRefused() throws {
        let (source, meeting) = try filledDatabase()
        let picture = MeetingPicture(meetingID: meeting.id, at: 2, text: "x", takenAt: Date(timeIntervalSince1970: 5_002))
        try source.addPicture(picture, jpeg: Data([0xFF, 0xD8, 0xFF]))
        let data = try source.exportBackup([.meetings, .pictures], device: nil)
        let tampered = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\"\(picture.id.uuidString).jpg\"", with: "\"..\\/..\\/escape.jpg\"")
        #expect(tampered != String(decoding: data, as: UTF8.self))
        let target = try OmanDatabase.inMemory()
        let counts = try target.importBackup(
            Data(tampered.utf8), parts: [.meetings, .pictures], styles: target, actions: target, settings: target
        )
        #expect(counts[.pictures] == BackupCount(total: 1, new: 0))
        #expect(try target.pictures(ofMeeting: meeting.id).first?.fileName == nil)
    }

    @Test func otherFilesAreRefused() throws {
        let database = try OmanDatabase.inMemory()
        #expect(throws: BackupError.notABackup) { try database.readBackup(Data("{}".utf8)) }
        let newer = Data(#"{"format":"omanai-backup","version":99,"createdAt":0,"tables":{}}"#.utf8)
        #expect(throws: BackupError.tooNew) { try database.readBackup(newer) }
        #expect(DataBackup.fileName(at: Date(timeIntervalSince1970: 0), timeZone: TimeZone(identifier: "UTC")!)
            == "OmanAI 1970-01-01.omanai")
    }
}
