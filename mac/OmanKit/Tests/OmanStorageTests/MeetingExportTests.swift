import Foundation
import Testing
@testable import OmanCore
@testable import OmanStorage

/// Meetings written as Markdown files into a folder, kept up to date as they are renamed and moved.
@Suite struct MeetingExportTests {
    private let utc = TimeZone(identifier: "UTC") ?? .current
    private let english = Locale(identifier: "en_GB")

    private let turns = [
        MeetingTurn(start: 12, end: 20, speaker: .others, text: "Thanks for joining."),
        MeetingTurn(start: 82, end: 95, speaker: .you, text: "I will send the form by Friday."),
    ]

    /// 15 December 2026, 14:00 UTC.
    private let start = Date(timeIntervalSince1970: 1_797_343_200)

    private func meeting(_ title: String, folder: UUID? = nil, minutes: Double = 0) -> Meeting {
        Meeting(
            title: title, startedAt: start.addingTimeInterval(minutes * 60),
            endedAt: start.addingTimeInterval(minutes * 60 + 1_800), app: .meet, folderID: folder
        )
    }

    private func files(in root: URL) -> [String] {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        var found: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            if url.pathExtension == "md" {
                found.append(String(url.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1)))
            }
        }
        return found.sorted()
    }

    @Test func aFileIsNamedByWhenTheMeetingStartedAndItsTitle() {
        #expect(MeetingExport.fileName(of: meeting("Pricing review with Northwind"), timeZone: utc)
            == "2026-12-15 14.00 Pricing review with Northwind.md")
        #expect(MeetingExport.safeName("a/b: c", fallback: "x") == "a-b- c")
        #expect(MeetingExport.safeName("  ...  ", fallback: "Meeting") == "Meeting")
    }

    @Test func theFileHoldsTheTitleWhenWhereAndEachTurnWithoutTheChat() {
        let text = MeetingExport.markdown(of: meeting("Pricing review"), turns: turns, timeZone: utc, locale: english)
        #expect(text.hasPrefix(
            "# Pricing review\n\n- Date: 15 December 2026, 14:00–14:30\n- Length: 30 min\n- App: Google Meet\n"
                + "- Talk time: You under a minute (62%), Others under a minute (38%)\n"
        ))
        #expect(text.contains("## Transcript\n\n**[00:12] Others:** Thanks for joining.\n\n**[01:22] You:** I will send the form by Friday.\n"))
    }

    @Test func theTextReadOnScreenFollowsTheTurnItWasTakenInAsAQuote() {
        let id = UUID()
        let pictures = [
            MeetingPicture(meetingID: id, at: 90, text: "Q4 pricing\n\nPro: $12"),
            MeetingPicture(meetingID: id, at: 3, text: "Welcome"),
            MeetingPicture(meetingID: id, at: 40, text: ""),
        ]
        let text = MeetingExport.markdown(
            of: meeting("Pricing review"), turns: turns, pictures: pictures, timeZone: utc, locale: english
        )
        #expect(text.contains(
            "**[00:12] Others:** Thanks for joining.\n\n> **[00:03] On screen:**\n> Welcome\n\n"
                + "**[01:22] You:** I will send the form by Friday.\n\n"
                + "> **[01:30] On screen:**\n> Q4 pricing\n>\n> Pro: $12\n"
        ))
        // A picture whose text is empty adds nothing.
        #expect(!text.contains("[00:40]"))
    }

    @Test func aPictureReadAfterTheFileWasWrittenRewritesIt() async throws {
        try await withFoldersAsync { root, ledger in
            let database = try OmanDatabase.inMemory()
            let pricing = meeting("Pricing review")
            try database.saveMeeting(pricing)
            try database.setTurns(turns, ofMeeting: pricing.id)
            let exporter = MeetingExporter(
                store: database, pictures: database, ledgerURL: ledger, timeZone: utc, locale: english
            )
            let settings = MeetingExportSettings(scope: .allMeetings, folder: root)
            #expect(await exporter.run(settings) == .written(1))

            try database.addPicture(MeetingPicture(meetingID: pricing.id, at: 30, text: "Agenda"), jpeg: nil)
            #expect(await exporter.run(settings) == .written(1))
            let file = root.appendingPathComponent("2026-12-15 14.00 Pricing review.md")
            let written = try String(contentsOf: file, encoding: .utf8)
            #expect(written.contains("> **[00:30] On screen:**\n> Agenda\n"))
        }
    }

    @Test func readyMeetingsAreWrittenOnceAndFoldersBecomeSubfolders() async throws {
        try await withFoldersAsync { root, ledger in
            let database = try OmanDatabase.inMemory()
            let clients = MeetingFolder(name: "Clients", createdAt: start)
            try database.saveMeetingFolder(clients)
            let pricing = meeting("Pricing review", folder: clients.id)
            let standUp = meeting("Stand-up", minutes: 60)
            var recording = meeting("Still going", minutes: 120)
            recording.state = .recording
            for item in [pricing, standUp, recording] {
                try database.saveMeeting(item)
                try database.setTurns(turns, ofMeeting: item.id)
            }
            let exporter = MeetingExporter(store: database, ledgerURL: ledger, timeZone: utc, locale: english)
            let settings = MeetingExportSettings(scope: .allMeetings, folder: root)

            #expect(await exporter.run(settings) == .written(2))
            #expect(files(in: root) == [
                "2026-12-15 15.00 Stand-up.md",
                "Clients/2026-12-15 14.00 Pricing review.md",
            ])
            // Nothing changed, so nothing is written again.
            #expect(await exporter.run(settings) == .written(0))

            let chosen = MeetingExportSettings(scope: .chosenFolders, folder: root, folders: [clients.id])
            #expect(await exporter.run(chosen) == .written(0))
            #expect(await exporter.run(MeetingExportSettings(scope: .off, folder: root)) == .off)
        }
    }

    @Test func aRenamedOrMovedMeetingMovesItsFileAndADeletedOneLeavesIt() async throws {
        try await withFoldersAsync { root, ledger in
            let database = try OmanDatabase.inMemory()
            let clients = MeetingFolder(name: "Clients", createdAt: start)
            try database.saveMeetingFolder(clients)
            var pricing = meeting("Pricing review")
            try database.saveMeeting(pricing)
            try database.setTurns(turns, ofMeeting: pricing.id)
            let exporter = MeetingExporter(store: database, ledgerURL: ledger, timeZone: utc, locale: english)
            let settings = MeetingExportSettings(scope: .allMeetings, folder: root)
            _ = await exporter.run(settings)

            pricing.title = "Pricing, round two"
            pricing.folderID = clients.id
            try database.saveMeeting(pricing)
            #expect(await exporter.run(settings) == .written(1))
            #expect(files(in: root) == ["Clients/2026-12-15 14.00 Pricing, round two.md"])

            try database.deleteMeeting(id: pricing.id)
            #expect(await exporter.run(settings) == .written(0))
            #expect(files(in: root) == ["Clients/2026-12-15 14.00 Pricing, round two.md"])
        }
    }

    @Test func aFileChangedByHandIsLeftWhenItsMeetingMoves() async throws {
        try await withFoldersAsync { root, ledger in
            let database = try OmanDatabase.inMemory()
            var pricing = meeting("Pricing review")
            try database.saveMeeting(pricing)
            try database.setTurns(turns, ofMeeting: pricing.id)
            let exporter = MeetingExporter(store: database, ledgerURL: ledger, timeZone: utc, locale: english)
            let settings = MeetingExportSettings(scope: .allMeetings, folder: root)
            _ = await exporter.run(settings)
            let written = root.appendingPathComponent("2026-12-15 14.00 Pricing review.md")
            try Data("my own notes".utf8).write(to: written)

            pricing.title = "Renamed"
            try database.saveMeeting(pricing)
            _ = await exporter.run(settings)
            #expect(files(in: root) == ["2026-12-15 14.00 Pricing review.md", "2026-12-15 14.00 Renamed.md"])
        }
    }

    @Test func twoMeetingsWithOneNameGetNumbers() async throws {
        try await withFoldersAsync { root, ledger in
            let database = try OmanDatabase.inMemory()
            for _ in 0..<2 {
                let item = meeting("Sync")
                try database.saveMeeting(item)
                try database.setTurns(turns, ofMeeting: item.id)
            }
            let exporter = MeetingExporter(store: database, ledgerURL: ledger, timeZone: utc, locale: english)
            #expect(await exporter.run(MeetingExportSettings(scope: .allMeetings, folder: root)) == .written(2))
            #expect(files(in: root) == ["2026-12-15 14.00 Sync 2.md", "2026-12-15 14.00 Sync.md"])
        }
    }

    @Test func aMissingFolderWritesNothingUntilItIsBack() async throws {
        try await withFoldersAsync { root, ledger in
            let database = try OmanDatabase.inMemory()
            let item = meeting("Pricing review")
            try database.saveMeeting(item)
            try database.setTurns(turns, ofMeeting: item.id)
            let exporter = MeetingExporter(store: database, ledgerURL: ledger, timeZone: utc, locale: english)
            let missing = root.appendingPathComponent("Not there")
            #expect(await exporter.run(MeetingExportSettings(scope: .allMeetings, folder: missing)) == .folderMissing)
            try FileManager.default.createDirectory(at: missing, withIntermediateDirectories: true)
            #expect(await exporter.run(MeetingExportSettings(scope: .allMeetings, folder: missing)) == .written(1))
        }
    }

    @Test func settingsFromBeforeExportExportNothing() throws {
        let older = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(older.meetingExport == .off)
        #expect(older.meetingExportFolder == nil)
        #expect(MeetingExportSettings(older).scope == .off)
    }

    private func withFoldersAsync(_ body: (URL, URL) async throws -> Void) async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("oman-export-\(UUID().uuidString)")
        let root = base.appendingPathComponent("Drive", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try await body(root, base.appendingPathComponent("support/MeetingExport.json"))
    }
}

@Suite struct MeetingTalkTimeTests {
    @Test func talkTimeCountsTurnsNotSilenceAndPutsTheMostTalkFirst() {
        let turns = [
            MeetingTurn(start: 0, end: 60, speaker: .you, text: "a"),
            MeetingTurn(start: 100, end: 220, speaker: .others, text: "b"),
            MeetingTurn(start: 300, end: 360, speaker: .you, text: "c"),
            MeetingTurn(start: 400, end: 460, speaker: MeetingSpeaker(rawValue: "Dana"), text: "d"),
        ]
        let talk = MeetingTalkTime.of(turns)
        #expect(talk.map(\.speaker) == [.you, .others, MeetingSpeaker(rawValue: "Dana")])
        #expect(talk.map(\.seconds) == [120, 120, 60])
        #expect(MeetingTalkTime.percents(of: talk) == [40, 40, 20])
        #expect(MeetingTalkTime.summary(of: talk) == "You 2 min (40%), Others 2 min (40%), Dana 1 min (20%)")
        #expect(MeetingTalkTime.of([]).isEmpty)
    }

    /// On 18 December 2026 the maintainer couldn't tell the sides apart: they were shades of one blue, given by
    /// rank. Each side now keeps a colour of its own, by who it is.
    @Test func eachSideKeepsItsColourWhoeverTalkedLonger() {
        let dana = MeetingSpeaker(rawValue: "Dana")
        let theo = MeetingSpeaker(rawValue: "Theo")
        let turns = [
            MeetingTurn(start: 0, end: 10, speaker: theo, text: "a"),
            MeetingTurn(start: 10, end: 100, speaker: dana, text: "b"),
            MeetingTurn(start: 100, end: 130, speaker: .you, text: "c"),
            MeetingTurn(start: 130, end: 140, speaker: .others, text: "d"),
        ]
        let talk = MeetingTalkTime.of(turns)
        #expect(talk.map(\.speaker) == [dana, .you, theo, .others])
        #expect(talk.map(\.firstSpoke) == [1, 2, 0, 3])
        // The person first; Theo spoke before Dana; Others grey.
        #expect(MeetingTalkTime.colors(of: talk, count: 8) == [2, 0, 1, nil])
        // Past the last colour, grey.
        #expect(MeetingTalkTime.colors(of: talk, count: 2) == [nil, 0, 1, nil])
        #expect(MeetingTalkTime.colors(of: talk, count: 0) == [nil, nil, nil, nil])
    }

    @Test func percentsAlwaysAddUpToAHundred() {
        let thirds = ["a", "b", "c"].map { MeetingTalkTime(speaker: MeetingSpeaker(rawValue: $0), seconds: 1, share: 1.0 / 3) }
        #expect(MeetingTalkTime.percents(of: thirds).reduce(0, +) == 100)
    }
}
