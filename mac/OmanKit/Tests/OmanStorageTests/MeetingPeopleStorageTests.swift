import Foundation
import Testing
@testable import OmanCore
@testable import OmanStorage

/// The people invited to a meeting, from its calendar event, as the database keeps them.
@Suite struct MeetingPeopleStorageTests {
    private let dana = CalendarPerson(name: "Dana Lee", email: "dana@example.com")
    private let sam = CalendarPerson(name: nil, email: "sam@example.com")

    private func meeting() -> Meeting {
        Meeting(
            title: "Pricing review", startedAt: Date(timeIntervalSince1970: 1_797_343_200),
            endedAt: Date(timeIntervalSince1970: 1_797_345_000), app: .meet
        )
    }

    @Test func peopleAreKeptInTheCalendarsOrderAndReplacedWhole() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = meeting()
        try database.saveMeeting(meeting)
        #expect(try database.people(ofMeeting: meeting.id).isEmpty)

        try database.setPeople([dana, sam], ofMeeting: meeting.id)
        #expect(try database.people(ofMeeting: meeting.id) == [dana, sam])

        try database.setPeople([sam], ofMeeting: meeting.id)
        #expect(try database.people(ofMeeting: meeting.id) == [sam])
    }

    @Test func everyMeetingsPeopleAreReadAtOnceInTheCalendarsOrder() throws {
        let database = try OmanDatabase.inMemory()
        let pricing = meeting()
        let alone = Meeting(title: "Focus", startedAt: Date(timeIntervalSince1970: 1_797_350_000), app: .mac)
        try database.saveMeeting(pricing)
        try database.saveMeeting(alone)
        try database.setPeople([sam, dana], ofMeeting: pricing.id)

        let people = try database.peopleByMeeting()
        #expect(people == [pricing.id: [sam, dana]])
        #expect(people[pricing.id] == (try database.people(ofMeeting: pricing.id)))
    }

    @Test func peopleGoWithTheirMeeting() throws {
        let database = try OmanDatabase.inMemory()
        let meeting = meeting()
        try database.saveMeeting(meeting)
        try database.setPeople([dana], ofMeeting: meeting.id)

        try database.deleteMeeting(id: meeting.id)
        #expect(try database.people(ofMeeting: meeting.id).isEmpty)

        // A meeting deleted before its event was found keeps no one.
        try database.setPeople([dana], ofMeeting: meeting.id)
        #expect(try database.people(ofMeeting: meeting.id).isEmpty)
    }

    @Test func theExportFileSaysWhoWasInvited() async throws {
        let database = try OmanDatabase.inMemory()
        var meeting = meeting()
        meeting.state = .ready
        try database.saveMeeting(meeting)
        try database.setTurns([MeetingTurn(start: 1, end: 3, speaker: .you, text: "Hello.")], ofMeeting: meeting.id)
        try database.setPeople([dana, sam], ofMeeting: meeting.id)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("oman-people-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let exporter = MeetingExporter(
            store: database, people: database, ledgerURL: root.appendingPathComponent(".ledger.json"),
            timeZone: TimeZone(identifier: "UTC") ?? .current, locale: Locale(identifier: "en_GB")
        )
        let outcome = await exporter.run(MeetingExportSettings(scope: .allMeetings, folder: root))
        #expect(outcome == .written(1))
        let name = MeetingExport.fileName(of: meeting, timeZone: TimeZone(identifier: "UTC") ?? .current)
        let text = try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
        #expect(text.contains("- App: Google Meet\n- People: Dana Lee, sam@example.com\n"))
    }

    @Test func aBackupCarriesThePeopleWithTheirMeeting() throws {
        let source = try OmanDatabase.inMemory()
        let meeting = meeting()
        try source.saveMeeting(meeting)
        try source.setPeople([dana, sam], ofMeeting: meeting.id)
        let data = try source.exportBackup([.meetings], device: nil)

        let target = try OmanDatabase.inMemory()
        _ = try target.importBackup(data, parts: [.meetings], styles: target, actions: target, settings: target)
        #expect(try target.people(ofMeeting: meeting.id) == [dana, sam])

        // Again, nothing doubles.
        _ = try target.importBackup(data, parts: [.meetings], styles: target, actions: target, settings: target)
        #expect(try target.people(ofMeeting: meeting.id) == [dana, sam])
    }
}

/// One secret in the Keychain, such as the Google Calendar sign-in.
@Suite struct KeychainSecretStoreTests {
    @Test func savesReplacesAndDeletes() throws {
        let store = KeychainSecretStore(service: "com.romanbitca.oman.tests.\(UUID().uuidString)", account: "secret")
        defer { try? store.delete() }
        #expect(try store.load() == nil)

        try store.save(Data("first".utf8))
        #expect(try store.load() == Data("first".utf8))
        try store.save(Data("second".utf8))
        #expect(try store.load() == Data("second".utf8))

        try store.delete()
        #expect(try store.load() == nil)
        // Deleting what isn't there is fine.
        try store.delete()
    }
}
