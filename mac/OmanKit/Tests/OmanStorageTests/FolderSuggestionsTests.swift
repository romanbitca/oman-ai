import Foundation
import Testing
@testable import OmanCore

@Suite struct FolderSuggestionsTests {
    private let clients = MeetingFolder(name: "Clients")
    private let team = MeetingFolder(name: "Team")
    private let hiring = MeetingFolder(name: "Hiring")
    private let ones = MeetingFolder(name: "1:1s")
    private var folders: [MeetingFolder] { [clients, team, hiring, ones] }

    private func meeting(_ title: String, in folder: MeetingFolder? = nil, series: String? = nil) -> Meeting {
        Meeting(
            title: title, startedAt: Date(timeIntervalSince1970: 1_797_000_000), endedAt: Date(timeIntervalSince1970: 1_797_001_800),
            app: .meet, folderID: folder?.id, calendarSeries: series
        )
    }

    private func person(_ name: String, at domain: String = "example.com") -> CalendarPerson {
        CalendarPerson(name: name, email: name.lowercased().replacingOccurrences(of: " ", with: ".") + "@" + domain)
    }

    @Test func theSameCalendarSeriesComesFirst() {
        let unfiled = meeting("Weekly sync", series: "weekly")
        let filed = [
            meeting("Weekly sync", in: team, series: "weekly"),
            meeting("Weekly sync", in: team, series: "weekly"),
            // The same people meet in Clients too, but the series says more.
            meeting("Pricing review", in: clients),
        ]
        let invited = [unfiled.id: [person("Dana Kim")], filed[2].id: [person("Dana Kim")]]
        let found = FolderSuggestions.suggestions(
            for: [unfiled] + filed, folders: folders, invited: invited, speakers: [:]
        )
        #expect(found[unfiled.id] == FolderSuggestion(folderID: team.id, reason: .series(count: 2)))
        #expect(found.count == 1)
    }

    @Test func mostlyTheSamePeopleSuggestTheirFolder() {
        let unfiled = meeting("Contract questions")
        let pricing = meeting("Pricing review", in: clients)
        let kickOff = meeting("Kick-off", in: clients)
        // One of the two people alone: a 1:1 with Dana isn't a meeting with Dana and Theo.
        let oneToOnes = (0..<3).map { _ in meeting("Catch-up", in: ones) }
        var invited = [
            unfiled.id: [person("Dana Kim"), person("Theo Park")],
            pricing.id: [person("Dana Kim"), person("Theo Park")],
            kickOff.id: [person("Dana Kim"), person("Theo Park"), person("Mia Chen")],
        ]
        for meeting in oneToOnes { invited[meeting.id] = [person("Dana Kim")] }
        let found = FolderSuggestions.suggestions(
            for: [unfiled, pricing, kickOff] + oneToOnes, folders: folders, invited: invited, speakers: [:]
        )
        #expect(found[unfiled.id] == FolderSuggestion(folderID: clients.id, reason: .people(count: 2)))
    }

    @Test func namesTheCallGaveCountWhenNobodyWasInvited() {
        let unfiled = meeting("Untitled")
        let pricing = meeting("Pricing review", in: clients)
        let found = FolderSuggestions.suggestions(
            for: [unfiled, pricing], folders: folders,
            invited: [pricing.id: [person("Dana Kim"), person("Theo Park")]],
            speakers: [unfiled.id: ["Dana Kim", "Théo Park"]]
        )
        #expect(found[unfiled.id] == FolderSuggestion(folderID: clients.id, reason: .people(count: 1)))
    }

    @Test func peopleSplitEvenlyBetweenFoldersSuggestNothing() {
        let unfiled = meeting("Planning")
        let first = meeting("Roadmap", in: team)
        let second = meeting("Budget", in: clients)
        let people = [person("Dana Kim"), person("Theo Park")]
        let found = FolderSuggestions.suggestions(
            for: [unfiled, first, second], folders: folders,
            invited: [unfiled.id: people, first.id: people, second.id: people], speakers: [:]
        )
        #expect(found.isEmpty)
    }

    @Test func peopleFromTheSameCompanySuggestItsFolder() {
        let unfiled = meeting("Contract")
        let call = meeting("Intro", in: clients)
        let colleagues = meeting("Roadmap", in: team)
        let found = FolderSuggestions.suggestions(
            for: [unfiled, call, colleagues], folders: folders,
            invited: [
                // Someone new from Lumen, a colleague, and someone on free mail.
                unfiled.id: [person("Sam Ortiz", at: "lumen.io"), person("Ana Ruiz", at: "acme.com"), person("Lee", at: "gmail.com")],
                call.id: [person("Ola Berg", at: "lumen.io")],
                colleagues.id: [person("Bo Lund", at: "acme.com"), person("Kim Ek", at: "gmail.com")],
            ],
            speakers: [:],
            ownEmail: "sam@acme.com"
        )
        #expect(found[unfiled.id] == FolderSuggestion(folderID: clients.id, reason: .company(domain: "lumen.io", count: 1)))
    }

    @Test func theCompanyMustMostlyBeInOneFolder() {
        let unfiled = meeting("Contract")
        let one = meeting("Intro", in: clients)
        let other = meeting("Partner sync", in: team)
        let found = FolderSuggestions.suggestions(
            for: [unfiled, one, other], folders: folders,
            invited: [
                unfiled.id: [person("Sam Ortiz", at: "lumen.io")],
                one.id: [person("Ola Berg", at: "lumen.io")],
                other.id: [person("Mia Chen", at: "lumen.io")],
            ],
            speakers: [:]
        )
        #expect(found.isEmpty)
    }

    @Test func aNameLikeTheirsOrTheFoldersOwnSuggestsIt() {
        let weekly = meeting("Weekly with Northwind 12/14")
        let hiringSync = meeting("Hiring sync")
        let interview = meeting("Interview: backend engineer")
        let shared = meeting("Lumen pricing")
        let filed = [
            meeting("Weekly with Northwind 12/07", in: clients),
            meeting("Interview: designer", in: hiring),
            meeting("Lumen launch", in: clients),
            meeting("Lumen offsite", in: team),
        ]
        let found = FolderSuggestions.suggestions(
            for: [weekly, hiringSync, interview, shared] + filed, folders: folders, invited: [:], speakers: [:]
        )
        #expect(found[weekly.id] == FolderSuggestion(folderID: clients.id, reason: .name(count: 1)))
        #expect(found[hiringSync.id] == FolderSuggestion(folderID: hiring.id, reason: .folderName))
        #expect(found[interview.id] == FolderSuggestion(folderID: hiring.id, reason: .name(count: 1)))
        // "Lumen" is in two folders' meetings, and "pricing" in none.
        #expect(found[shared.id] == nil)
    }

    @Test func wordsThatOnlySayWhatKindOfMeetingSuggestNothing() {
        let untitled = meeting("Google Meet call")
        let review = meeting("Weekly review")
        let filed = [meeting("Google Meet call", in: team), meeting("Weekly sync", in: team)]
        let found = FolderSuggestions.suggestions(
            for: [untitled, review] + filed, folders: folders, invited: [:], speakers: [:]
        )
        #expect(found.isEmpty)
    }

    @Test func onlyMeetingsInNoFolderGetOneAndNotWhileRecorded() {
        let gone = MeetingFolder(name: "Old")
        let orphan = meeting("Interview: data engineer", in: gone)
        let recording = meeting("Interview: frontend engineer")
        var live = recording
        live.state = .recording
        let filed = meeting("Interview: designer", in: hiring)
        let skipped = meeting("Interview: tester")
        let found = FolderSuggestions.suggestions(
            for: [orphan, live, filed, skipped], folders: folders, invited: [:], speakers: [:], skipping: [skipped.id]
        )
        // A meeting in a folder deleted on another Mac is in none.
        #expect(found[orphan.id]?.folderID == hiring.id)
        #expect(found[live.id] == nil)
        #expect(found[skipped.id] == nil)
        #expect(found[filed.id] == nil)
        #expect(FolderSuggestions.suggestions(for: [orphan], folders: [], invited: [:], speakers: [:]).isEmpty)
    }

    @Test func theReasonNamesTheFolderOrPointsToTheOneShownBesideIt() {
        func text(_ reason: FolderSuggestion.Reason, there: Bool = false) -> String {
            FolderSuggestion(folderID: UUID(), reason: reason).reasonText(folderName: "Clients", there: there)
        }
        #expect(text(.people(count: 6)) == "Same people as 6 meetings in Clients")
        #expect(text(.people(count: 6), there: true) == "Same people as 6 meetings there")
        #expect(text(.series(count: 1)) == "Same calendar series as 1 meeting in Clients")
        #expect(text(.company(domain: "lumen.io", count: 4), there: true) == "People from lumen.io, like 4 meetings there")
        #expect(text(.name(count: 2)) == "Named like 2 meetings in Clients")
        #expect(text(.folderName, there: true) == "Has “Clients” in its name")
    }
}
