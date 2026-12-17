import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// Home's Recent as the window reads it: both lists in one, the choice between them, Show More, and who was in each
/// meeting.
@MainActor
@Suite struct HomeRecentModelTests {
    private let now = Date(timeIntervalSince1970: 1_797_386_400)

    private func dictation(_ text: String, hoursAgo: Double) -> SavedDictation {
        SavedDictation(
            date: now.addingTimeInterval(-hoursAgo * 3_600), text: text, duration: 2, model: "apple", language: nil,
            appName: nil
        )
    }

    private func meeting(_ title: String, hoursAgo: Double) -> Meeting {
        let start = now.addingTimeInterval(-hoursAgo * 3_600)
        return Meeting(title: title, startedAt: start, endedAt: start.addingTimeInterval(1_800), app: .teams)
    }

    @Test func recentListsBothNewestFirstAndEachChoiceStartsFromTheFirstFew() async throws {
        let harness = MeetingHarness()
        let said = (0..<7).map { dictation("Said \($0)", hoursAgo: Double($0 + 1)) }
        harness.base.dictations.seed(said)
        let review = meeting("Design review", hoursAgo: 1.5)
        let standUp = meeting("Stand-up", hoursAgo: 5.5)
        try harness.store.saveMeeting(review)
        try harness.store.saveMeeting(standUp)
        let home = HomeViewModel(services: harness.services)
        home.searchDelay = .zero
        home.reload(now: now)

        let everything = [
            said[0].id, review.id, said[1].id, said[2].id, said[3].id, said[4].id, standUp.id, said[5].id, said[6].id,
        ]
        #expect(home.recentAllDays.flatMap(\.items).map(\.id) == everything)
        #expect(home.recentTotal == 9)
        #expect(home.recentDays.flatMap(\.items).map(\.id) == Array(everything.prefix(5)))
        #expect(home.recentHidden == 4)

        home.showMore()
        #expect(home.recentDays.flatMap(\.items).map(\.id) == everything)
        #expect(home.recentHidden == 0)

        home.recentKind = .meetings
        #expect(home.recentDays.flatMap(\.items).map(\.id) == [review.id, standUp.id])
        #expect(home.recentTotal == 2)
        #expect(home.recentHidden == 0)

        home.recentKind = .dictations
        #expect(home.recentDays.flatMap(\.items).map(\.id) == said.prefix(5).map(\.id))
        #expect(home.recentHidden == 2)

        // Home has no search: what the Dictation page looks for leaves Recent as it is.
        home.search = "Said 3"
        await home.searchSettled()
        #expect(home.shownTranscripts.map(\.text) == ["Said 3"])
        #expect(home.recentTotal == 7)
    }

    @Test func aMeetingsPeopleAreThoseInvitedElseThoseTheCallNamed() throws {
        let harness = MeetingHarness()
        harness.calendar = FakeCalendar()
        let review = meeting("Design review", hoursAgo: 2)
        let standUp = meeting("Stand-up", hoursAgo: 4)
        let alone = meeting("Notes to self", hoursAgo: 6)
        for item in [review, standUp, alone] { try harness.store.saveMeeting(item) }
        try harness.people.setPeople([
            CalendarPerson(name: "Dana Kim", email: "dana@example.com"),
            CalendarPerson(name: nil, email: "theo@example.com"),
        ], ofMeeting: review.id)
        let priya = try #require(MeetingSpeaker.named("Priya Nair"))
        try harness.store.setTurns(
            [MeetingTurn(start: 0, end: 4, speaker: priya, text: "Shall we start?")], ofMeeting: review.id
        )
        try harness.store.setTurns([
            MeetingTurn(start: 0, end: 4, speaker: .you, text: "Morning."),
            MeetingTurn(start: 4, end: 9, speaker: priya, text: "Morning, all."),
            MeetingTurn(start: 9, end: 12, speaker: .speaker(2), text: "Hi."),
        ], ofMeeting: standUp.id)
        let home = HomeViewModel(services: harness.services)
        home.reload(now: now)

        #expect(home.meetingPeople[review.id] == ["Dana Kim", "theo@example.com"])
        #expect(home.meetingPeople[standUp.id] == ["Priya Nair"])
        #expect(home.meetingPeople[alone.id] == nil)
        #expect(
            HomeFormat.meetingRowDetail(standUp, people: home.meetingPeople[standUp.id] ?? [], isRecording: false)
                == "30 min · Priya Nair"
        )
    }
}
