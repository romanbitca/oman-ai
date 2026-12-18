import Foundation
import Testing
@testable import OmanCore

@Suite struct NewFolderSuggestionsTests {
    private let clients = MeetingFolder(name: "Clients")

    private func meeting(
        _ title: String, in folder: MeetingFolder? = nil, series: String? = nil, daysAgo: Double = 0
    ) -> Meeting {
        let start = Date(timeIntervalSince1970: 1_797_000_000 - daysAgo * 86_400)
        return Meeting(
            title: title, startedAt: start, endedAt: start.addingTimeInterval(1_800), app: .meet,
            folderID: folder?.id, calendarSeries: series
        )
    }

    private func person(_ name: String, at domain: String = "example.com") -> CalendarPerson {
        CalendarPerson(name: name, email: name.lowercased().replacingOccurrences(of: " ", with: ".") + "@" + domain)
    }

    private func newFolders(
        _ meetings: [Meeting], folders: [MeetingFolder] = [], existing: [UUID: FolderSuggestion] = [:],
        invited: [UUID: [CalendarPerson]] = [:], speakers: [UUID: [String]] = [:], ownEmail: String? = nil,
        skipping: Set<UUID> = []
    ) -> [UUID: NewFolderSuggestion] {
        FolderSuggestions.newFolders(
            for: meetings, folders: folders, existing: existing, invited: invited, speakers: speakers,
            ownEmail: ownEmail, skipping: skipping
        )
    }

    @Test func oneTimeOfARepeatingEventIsEnoughAndItsNameLosesTheDate() {
        let standUp = meeting("Developer Stand-up (Dec 18)", series: "standup")
        let found = newFolders([standUp])
        #expect(found[standUp.id] == NewFolderSuggestion(name: "Developer Stand-up", reason: .series, meetings: [standUp.id]))
        #expect(found[standUp.id]?.reasonText == "Repeats in your calendar")
        #expect(found[standUp.id]?.actionText == "Makes the folder “Developer Stand-up” and moves this meeting into it.")
    }

    @Test func theTimesOfOneEventGoTogetherNewestFirst() {
        let older = meeting("Weekly planning 12/11", series: "plan", daysAgo: 7)
        let newer = meeting("Weekly planning 12/18", series: "plan")
        let found = newFolders([older, newer])
        let expected = NewFolderSuggestion(name: "Weekly planning", reason: .series, meetings: [newer.id, older.id])
        #expect(found[older.id] == expected)
        #expect(found[newer.id] == expected)
        #expect(expected.reasonText == "Repeats in your calendar, 2 meetings so far")
    }

    @Test func twoMeetingsWithOneNameGetAFolder() {
        let first = meeting("Design review", daysAgo: 2)
        let second = meeting("Design Review")
        let alone = meeting("Budget questions")
        let found = newFolders([first, second, alone])
        // Named as the newest one writes it.
        #expect(found[first.id] == NewFolderSuggestion(name: "Design Review", reason: .sameName, meetings: [second.id, first.id]))
        #expect(found[alone.id] == nil)
        #expect(found[first.id]?.reasonText == "2 meetings have this name")
    }

    @Test func aProjectsNameInSeveralTitlesNamesTheFolder() {
        let kickOff = meeting("Project Atlas kick-off", daysAgo: 3)
        let review = meeting("Atlas design review", daysAgo: 1)
        let pricing = meeting("Pricing for Project Atlas")
        let found = newFolders([kickOff, review, pricing])
        // "Project" isn't in "Atlas design review", so the folder is "Atlas".
        #expect(found[kickOff.id]?.name == "Atlas")
        #expect(found[kickOff.id]?.reason == .project)
        #expect(Set(found[kickOff.id]?.meetings ?? []) == [kickOff.id, review.id, pricing.id])
        #expect(found[kickOff.id]?.reasonText == "“Atlas” is in the names of 3 meetings")
    }

    @Test func theWholeSharedPhraseNamesTheProject() {
        let first = meeting("Project Atlas kick-off", daysAgo: 1)
        let second = meeting("Pricing for Project Atlas")
        let found = newFolders([first, second])
        #expect(found[first.id]?.name == "Project Atlas")
        #expect(found[second.id]?.meetings == [second.id, first.id])
    }

    @Test func peoplesNamesAndTheOwnNameAreNeverAProject() {
        let first = meeting("Dana / Roman catch-up", daysAgo: 1)
        let second = meeting("Roman and Dana: hiring plan")
        let found = newFolders(
            [first, second],
            invited: [first.id: [person("Dana Kim")], second.id: [person("Dana Kim")]],
            ownEmail: "roman@example.org"
        )
        #expect(found.isEmpty)
    }

    @Test func datesAreNeverAProject() {
        let first = meeting("Friday demo prep", daysAgo: 7)
        let second = meeting("Friday budget call")
        #expect(newFolders([first, second]).isEmpty)
    }

    @Test func threeMeetingsWithOneCompanyGetItsFolder() {
        let meetings = (0..<3).map { meeting(["Contract", "Onboarding", "Questions"][$0], daysAgo: Double($0)) }
        var invited: [UUID: [CalendarPerson]] = [:]
        for (index, meeting) in meetings.enumerated() {
            invited[meeting.id] = [person(["Dana Kim", "Theo Park", "Mia Chen"][index], at: "mail.lumen.co.uk")]
        }
        let found = newFolders(meetings, invited: invited)
        #expect(found[meetings[0].id] == NewFolderSuggestion(
            name: "Lumen", reason: .company(domain: "mail.lumen.co.uk"), meetings: meetings.map(\.id)
        ))
        #expect(found[meetings[0].id]?.reasonText == "People from mail.lumen.co.uk in 3 meetings")
        // Two are not enough, and the person's own company or free mail never counts.
        #expect(newFolders(Array(meetings.prefix(2)), invited: invited).isEmpty)
        #expect(newFolders(meetings, invited: invited, ownEmail: "me@mail.lumen.co.uk").isEmpty)
        let free = Dictionary(uniqueKeysWithValues: meetings.map { ($0.id, [person("Ana Lee", at: "gmail.com")]) })
        #expect(newFolders(meetings, invited: free).isEmpty)
    }

    @Test func aNameAFolderHasIsNeverProposedAgain() {
        let hiring = meeting("Hiring sync", series: "hiring")
        #expect(newFolders([hiring], folders: [MeetingFolder(name: "Hiring  Sync")]).isEmpty)
        let atlas = MeetingFolder(name: "atlas")
        let project = [meeting("Atlas kick-off", daysAgo: 1), meeting("Atlas pricing")]
        #expect(newFolders(project, folders: [atlas]).isEmpty)
        // A folder named in their titles is suggested for them first, even with no meetings in it yet.
        let existing = FolderSuggestions.suggestions(for: project, folders: [atlas], invited: [:], speakers: [:])
        #expect(existing.count == 2)
        #expect(newFolders(project, folders: [atlas], existing: existing).isEmpty)
    }

    @Test func onlyMeetingsInNoFolderWithoutASuggestionGetOne() {
        let filed = meeting("Retro", in: clients, series: "retro", daysAgo: 7)
        let suggested = meeting("Retro", series: "retro", daysAgo: 1)
        var recording = meeting("Sprint retro", series: "sprint")
        recording.state = .recording
        let skipped = meeting("Board update", series: "board")
        let gone = meeting("Hiring sync", in: MeetingFolder(name: "Deleted"), series: "hiring")
        let found = newFolders(
            [filed, suggested, recording, skipped, gone], folders: [clients],
            existing: [suggested.id: FolderSuggestion(folderID: clients.id, reason: .series(count: 1))],
            skipping: [skipped.id]
        )
        #expect(found.keys.sorted { $0.uuidString < $1.uuidString } == [gone.id])
        #expect(found[gone.id]?.name == "Hiring sync")
    }

    @Test func untitledCallsAndKindsOfMeetingNameNothing() {
        let calls = [meeting(MeetingApp.meet.untitledCall, daysAgo: 1), meeting(MeetingApp.meet.untitledCall)]
        let kinds = [meeting("Weekly sync", daysAgo: 1), meeting("Sync")]
        #expect(newFolders(calls).isEmpty)
        #expect(newFolders([kinds[1], meeting("Sync", daysAgo: 1)]).isEmpty)
        #expect(newFolders(calls.map { var call = $0; call.calendarSeries = "call"; return call }).isEmpty)
        // Two words are a name even when both only say what kind of meeting it is.
        #expect(newFolders([kinds[0], meeting("Weekly sync", daysAgo: 2)]).count == 2)
    }

    @Test func aBrowserCallNothingNamedNamesNoFolder() {
        let calls = [0.0, 1.0].map { days -> Meeting in
            var call = meeting("Ardia call", daysAgo: days)
            call.app = .browser(named: "Ardia")
            return call
        }
        #expect(newFolders(calls).isEmpty)
        let filed = calls.map { call -> Meeting in
            var moved = call
            moved.folderID = clients.id
            return moved
        }
        let unfiled = meeting("Ardia call")
        var browserCall = unfiled
        browserCall.app = .browser(named: "Ardia")
        let found = FolderSuggestions.suggestions(for: filed + [browserCall], folders: [clients], invited: [:], speakers: [:])
        #expect(found.isEmpty)
    }

    @Test func folderNamesFromTitles() {
        #expect(FolderSuggestions.folderName(fromTitle: "Design review (Dec 18)") == "Design review")
        #expect(FolderSuggestions.folderName(fromTitle: "Design sync – 18 Dec") == "Design sync")
        #expect(FolderSuggestions.folderName(fromTitle: "Team 1:1 – 18 Dec") == "Team 1:1")
        #expect(FolderSuggestions.folderName(fromTitle: "Release v2.1 sync 12/18") == "Release v2.1 sync")
        #expect(FolderSuggestions.folderName(fromTitle: "Platform retro #12") == "Platform retro")
        #expect(FolderSuggestions.folderName(fromTitle: "Retro #12") == nil)
        #expect(FolderSuggestions.folderName(fromTitle: "Sync | 2026-12-18") == nil)
        #expect(FolderSuggestions.folderName(fromTitle: "StandUp: POD Standups") == "StandUp: POD Standups")
        #expect(FolderSuggestions.folderName(fromTitle: "Budget planning, December 18, 2026") == "Budget planning")
        #expect(FolderSuggestions.folderName(fromTitle: MeetingApp.zoom.untitledCall) == nil)
        let long = FolderSuggestions.folderName(
            fromTitle: "Quarterly business review with the regional sales leadership team"
        )
        #expect(long == "Quarterly business review")
        #expect((long?.count ?? 0) <= 40)
    }

    @Test func companyNamesFromDomains() {
        #expect(FolderSuggestions.companyName(of: "acme.com") == "Acme")
        #expect(FolderSuggestions.companyName(of: "mail.acme.co.uk") == "Acme")
        #expect(FolderSuggestions.companyName(of: "lumen.com.au") == "Lumen")
        #expect(FolderSuggestions.companyName(of: "localhost") == nil)
    }

    @Test func theWordsOfATitleAsItWritesThem() {
        #expect(FolderSuggestions.originalText(of: 0..<3, in: "Developer Stand-up: notes") == "Developer Stand-up")
        #expect(FolderSuggestions.originalText(of: 0..<2, in: "Developer Stand-up: notes") == "Developer Stand")
        #expect(FolderSuggestions.originalText(of: 1..<3, in: "Q4 Project Atlas – 12 review") == "Project Atlas")
        #expect(FolderSuggestions.originalText(of: 2..<4, in: "Pricing for Project Atlas") == "Project Atlas")
        #expect(FolderSuggestions.originalText(of: 3..<5, in: "Pricing for Project Atlas") == nil)
    }
}
