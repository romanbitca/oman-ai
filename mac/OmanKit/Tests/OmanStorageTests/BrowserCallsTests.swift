import Foundation
import Testing
@testable import OmanCore

@Suite struct BrowserCallsTests {
    private let now = Date(timeIntervalSince1970: 1_797_000_000)
    private let ardia = MeetingApp.browser(named: "Ardia")
    private let sources = ["com.ardia.browser"]

    private func event(
        _ title: String, from start: Double, to end: Double, link: String? = "https://meet.google.com/abc-defg-hij"
    ) -> CalendarEvent {
        CalendarEvent(
            id: UUID().uuidString, calendarID: "me", title: title, start: now.addingTimeInterval(start * 60),
            end: now.addingTimeInterval(end * 60), callLink: link.flatMap(URL.init(string:))
        )
    }

    private func call(listeningFor: TimeInterval = 2, _ clues: BrowserCallClues) -> DetectedCall? {
        BrowserCalls.call(in: ardia, soundSources: sources, listeningFor: listeningFor, now: now, clues: clues)
    }

    @Test func aCalendarCallGoingOnNamesTheBrowsersCallAtOnce() {
        let standUp = event("Developer stand-up", from: -1, to: 14)
        let found = call(BrowserCallClues(events: [standUp, event("Later", from: 60, to: 90)]))
        #expect(found == DetectedCall(app: .meet, title: "Developer stand-up", soundSources: sources, evidence: .calendar))
        // Joined a few minutes early.
        let early = call(BrowserCallClues(events: [event("Design sync", from: 4, to: 34, link: "https://teams.microsoft.com/l/meetup-join/19%3a")]))
        #expect(early?.app == .teams)
        #expect(early?.title == "Design sync")
    }

    @Test func eventsWithoutACallLinkOrNotNowSayNothing() {
        let clues = BrowserCallClues(events: [
            event("Focus time", from: -10, to: 50, link: nil),
            event("Ended", from: -40, to: -1),
            event("Too early", from: 6, to: 30),
            event("Docs link", from: -1, to: 30, link: "https://docs.google.com/document/d/1"),
        ])
        #expect(call(clues) == nil)
    }

    @Test func ofTwoEventsTheOneThatStartedNearestToNowWins() {
        let long = event("Office hours", from: -120, to: 60)
        let standUp = event("Stand-up", from: -2, to: 13)
        #expect(call(BrowserCallClues(events: [long, standUp]))?.title == "Stand-up")
    }

    @Test func aMeetPageTheExtensionHeardFromIsAMeetCallNamedByItsEvent() {
        let other = event("Pricing", from: -3, to: 27, link: "https://meet.google.com/xyz-wxyz-xyz")
        let coded = event("Weekly with Lumen", from: -20, to: 10)
        let found = call(BrowserCallClues(meetCodes: ["abc-defg-hij"], events: [other, coded]))
        #expect(found == DetectedCall(app: .meet, title: "Weekly with Lumen", soundSources: sources, evidence: .meetPage))
        // A code no event has: the Meet event on now, else no name.
        #expect(call(BrowserCallClues(meetCodes: ["qqq-qqqq-qqq"], events: [other]))?.title == "Pricing")
        let zoom = event("Zoom call", from: -1, to: 30, link: "https://zoom.us/j/123")
        let unnamed = call(BrowserCallClues(meetCodes: ["qqq-qqqq-qqq"], events: [zoom]))
        #expect(unnamed == DetectedCall(app: .meet, title: nil, soundSources: sources, evidence: .meetPage))
    }

    @Test func withNothingToSayAListeningBrowserIsOfferedAfterAWhile() {
        #expect(call(listeningFor: 14, BrowserCallClues()) == nil)
        let found = call(listeningFor: 15, BrowserCallClues())
        #expect(found == DetectedCall(app: ardia, title: nil, soundSources: sources, evidence: .microphone))
        #expect(found?.evidence.isSure == false)
        #expect(ardia.untitledCall == "Ardia call")
    }

    @Test func aSurerWordOnTheSameCallSaysMore() {
        let heard = DetectedCall(app: ardia, title: nil, soundSources: sources, evidence: .microphone)
        let planned = DetectedCall(app: .meet, title: "Stand-up", soundSources: sources, evidence: .calendar)
        let page = DetectedCall(app: .meet, title: nil, soundSources: sources, evidence: .meetPage)
        let window = DetectedCall(app: .meet, title: nil, soundSources: sources)
        let named = DetectedCall(app: .meet, title: "Stand-up", soundSources: sources)
        #expect(planned.saysMore(than: heard))
        #expect(page.saysMore(than: planned))
        #expect(window.saysMore(than: page))
        #expect(named.saysMore(than: window))
        #expect(!window.saysMore(than: named))
        #expect(!heard.saysMore(than: planned))
        #expect(!named.saysMore(than: named))
        let chrome = DetectedCall(app: .meet, title: "Stand-up", soundSources: ["com.google.Chrome"])
        #expect(!chrome.saysMore(than: heard), "Another browser's sound is another call")
    }

    @Test func theExtensionsMeetCodesAreTheFreshOnesNewestFirst() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = MeetShareLog(directory: directory)
        try log.setShare(nil, tab: "1", meeting: "abc-defg-hij", now: now.addingTimeInterval(-30))
        try log.setShare(.nobody, tab: "2", meeting: "xyz-wxyz-xyz", now: now.addingTimeInterval(-4))
        try log.setShare(nil, tab: "3", meeting: "qqq-qqqq-qqq", now: now.addingTimeInterval(-1))
        try log.setShare(nil, tab: "4", meeting: "qqq-qqqq-qqq", now: now.addingTimeInterval(-2))
        try log.setShare(nil, tab: "5", meeting: nil, now: now)
        #expect(log.meetingCodes(now: now) == ["qqq-qqqq-qqq", "xyz-wxyz-xyz"])
    }
}
