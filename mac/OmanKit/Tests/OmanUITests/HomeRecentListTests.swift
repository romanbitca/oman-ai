import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// Home's Recent: one list of dictations and meetings, and what a meeting's row says.
@Suite struct HomeRecentListTests {
    private let start = Date(timeIntervalSince1970: 1_797_343_200)

    private func dictation(_ text: String, minutes: Double) -> SavedDictation {
        SavedDictation(
            date: start.addingTimeInterval(minutes * 60), text: text, duration: 12, model: "parakeet", language: "en",
            appName: "Slack"
        )
    }

    private func meeting(_ title: String, minutes: Double, length: Double? = 30, state: MeetingState = .ready) -> Meeting {
        let begun = start.addingTimeInterval(minutes * 60)
        return Meeting(
            title: title, startedAt: begun, endedAt: length.map { begun.addingTimeInterval($0 * 60) }, app: .teams,
            state: state
        )
    }

    @Test func dictationsAndMeetingsAreOneListNewestFirstOrOneOfThem() {
        let early = dictation("Thanks for the update.", minutes: 0)
        let late = dictation("Can you send the numbers?", minutes: 90)
        let standUp = meeting("Stand-up", minutes: 30)
        let review = meeting("Design review", minutes: 120)

        let all = HomeRecentList.items(dictations: [late, early], meetings: [review, standUp], kind: .all)
        #expect(all.map(\.id) == [review.id, late.id, standUp.id, early.id])
        #expect(all.map(\.date) == [review.startedAt, late.date, standUp.startedAt, early.date])

        let dictations = HomeRecentList.items(dictations: [late, early], meetings: [review, standUp], kind: .dictations)
        #expect(dictations == [.dictation(late), .dictation(early)])
        let meetings = HomeRecentList.items(dictations: [late, early], meetings: [review, standUp], kind: .meetings)
        #expect(meetings == [.meeting(review), .meeting(standUp)])
        #expect(HomeRecentKind.allCases.map(\.title) == ["All", "Dictations", "Meetings"])
    }

    @Test func aMeetingsPeopleAreThoseInvitedElseThoseTheCallNamed() {
        let invited = UUID()
        let named = UUID()
        let both = UUID()
        let people = HomeRecentList.people(
            invited: [
                invited: [CalendarPerson(name: "Dana Kim", email: "dana@example.com"), CalendarPerson(name: nil, email: "theo@example.com")],
                both: [CalendarPerson(name: "Priya Nair", email: "priya@example.com")],
                UUID(): [],
            ],
            speakers: [named: ["Sam Lee"], both: ["Someone Else"]]
        )
        #expect(people == [invited: ["Dana Kim", "theo@example.com"], named: ["Sam Lee"], both: ["Priya Nair"]])
    }

    @Test func aMeetingsRowSaysHowLongItRanAndWhoWasThere() {
        let pricing = meeting("Pricing review", minutes: 0, length: 56)
        #expect(HomeFormat.meetingRowDetail(pricing, people: [], isRecording: false) == "56 min")
        #expect(HomeFormat.meetingRowDetail(pricing, people: ["Priya Nair"], isRecording: false) == "56 min · Priya Nair")
        #expect(HomeFormat.meetingRowDetail(pricing, people: ["Dana Kim", "Theo Park"], isRecording: false)
            == "56 min · Dana Kim, Theo Park")
        let six = ["A", "B", "C", "D", "E", "F"]
        #expect(HomeFormat.meetingRowDetail(meeting("Stand-up", minutes: 0, length: 14), people: six, isRecording: false)
            == "14 min · 6 people")
        #expect(HomeFormat.meetingRowDetail(meeting("Design", minutes: 0, length: 75), people: [], isRecording: false)
            == "1 h 15 min")

        let live = meeting("Stand-up", minutes: 0, length: nil, state: .recording)
        #expect(HomeFormat.meetingRowDetail(live, people: six, isRecording: true) == "Recording now")
        #expect(HomeFormat.meetingRowDetail(meeting("Call", minutes: 0, state: .transcribing), people: [], isRecording: false)
            == "Writing the transcript…")
        #expect(HomeFormat.meetingRowDetail(meeting("Call", minutes: 0, state: .failed), people: [], isRecording: false)
            == "No transcript")
    }

    @Test func aRowInTheMeetingsListNamesWhoWasThere() {
        let ready = meeting("Design review", minutes: 0)
        #expect(HomeFormat.meetingPeople([]) == nil)
        #expect(HomeFormat.meetingPeople(["Priya Nair"]) == "Priya Nair")
        #expect(HomeFormat.meetingPeople(["Dana Kim", "Theo Park"]) == "Dana Kim, Theo Park")
        #expect(HomeFormat.meetingPeople(["Maya Lindt", "Jonas Weber", "Sam Ortiz", "Lena Hart", "Omar Diaz"])
            == "Maya Lindt, Jonas Weber and 3 more")
        #expect(HomeFormat.meetingPeople(Array(repeating: "Someone", count: 6)) == "6 people")
        #expect(HomeFormat.meetingListDetail(ready, people: ["Dana Kim"], isRecording: false) == "Dana Kim")
        // With nobody known, where it was recorded.
        #expect(HomeFormat.meetingListDetail(ready, people: [], isRecording: false) == "Microsoft Teams")
        var onThisMac = ready
        onThisMac.app = .mac
        #expect(HomeFormat.meetingListDetail(onThisMac, people: [], isRecording: false) == "Recorded on this Mac")
        #expect(HomeFormat.meetingListDetail(ready, people: ["Dana Kim"], isRecording: true) == "Recording now")
        #expect(HomeFormat.meetingListDetail(meeting("Call", minutes: 0, state: .failed), people: ["Dana Kim"],
            isRecording: false) == "No transcript")
    }

    @Test func aSearchShowsTheWordsFoundWithWhoSaidThem() throws {
        let dana = MeetingSpeaker(rawValue: "Dana Kim")
        let short = MeetingTurn(start: 0, end: 4, speaker: dana, text: "Can billing start in February?")
        let line = try #require(HomeFormat.searchLine(short, matching: " february "))
        #expect(line == MeetingSearchLine(speaker: "Dana Kim", before: "Can billing start in ", match: "February", after: "?"))

        // A long start is cut at a word, so the words found stay in sight; lines become spaces.
        let long = MeetingTurn(
            start: 0, end: 9, speaker: .you,
            text: "We went through every line of the\nquarterly numbers yesterday and the invoice for Northwind is late."
        )
        let cut = try #require(HomeFormat.searchLine(long, matching: "invoice"))
        #expect(cut.speaker == "You")
        #expect(cut.before == "…numbers yesterday and the ")
        #expect(cut.before.count <= HomeFormat.searchLead + 1)
        #expect(cut.match == "invoice")
        #expect(cut.after == " for Northwind is late.")
        #expect(HomeFormat.searchLine(long, matching: "the quarterly")?.before == "…went through every line of ")
        #expect(HomeFormat.searchLine(long, matching: "refund") == nil)
        #expect(HomeFormat.searchLine(long, matching: "  ") == nil)
    }
}
