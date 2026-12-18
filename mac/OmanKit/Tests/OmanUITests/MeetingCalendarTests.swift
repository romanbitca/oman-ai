import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

private let dana = CalendarPerson(name: "Dana Lee", email: "dana@example.com")
private let lee = CalendarPerson(name: nil, email: "lee@example.com")
private let meetLink = URL(string: "https://meet.google.com/abc-defg-hij")
private let otherMeetLink = URL(string: "https://meet.google.com/xyz-abcd-efg")
private let zoomLink = URL(string: "https://us02web.zoom.us/j/81234567890?pwd=abc")

/// 16 December 2026, 16:00 UTC.
private let four = Date(timeIntervalSince1970: 1_797_436_800)

private func event(
    _ id: String, _ title: String, from minutes: Double, to end: Double, at time: Date = four,
    people: [CalendarPerson] = [], link: URL? = nil, series: String? = nil
) -> CalendarEvent {
    CalendarEvent(
        id: id, calendarID: "primary", title: title, start: time.addingTimeInterval(minutes * 60),
        end: time.addingTimeInterval(end * 60), people: people, callLink: link, seriesID: series
    )
}

/// Which event a call belongs to, and the links that join calls.
@Suite struct MeetingCalendarMatchTests {
    private let sync = event("sync", "Design sync", from: 0, to: 30, people: [dana], link: meetLink)
    private let planning = event("planning", "Planning", from: 30, to: 60, people: [lee], link: meetLink)
    private let focus = event("focus", "Focus time", from: -60, to: 120)
    private let lunch = event("lunch", "Lunch with Dana", from: 0, to: 60, people: [dana])

    @Test func aCallTakesTheEventItOverlaps() {
        let events = [focus, sync, planning]
        let call = four.addingTimeInterval(2 * 60)
        #expect(MeetingCalendarMatch.event(for: call, end: call, app: .meet, in: events) == sync)
        // Focus time, with no one invited and no call, never names one.
        #expect(MeetingCalendarMatch.event(for: four.addingTimeInterval(-30 * 60), end: four, app: .meet, in: [focus]) == nil)
    }

    @Test func aCallJoinedEarlyTakesTheEventAboutToStart() {
        let early = four.addingTimeInterval(-8 * 60)
        #expect(MeetingCalendarMatch.event(for: early, end: early, app: .meet, in: [sync]) == sync)
        let tooEarly = four.addingTimeInterval(-15 * 60)
        #expect(MeetingCalendarMatch.event(for: tooEarly, end: tooEarly, app: .meet, in: [sync]) == nil)
    }

    @Test func anEventWhoseLinkOpensAnotherAppIsNotTheCall() {
        let call = four.addingTimeInterval(5 * 60)
        #expect(MeetingCalendarMatch.event(for: call, end: call, app: .zoom, in: [sync]) == nil)
        // A recording of the whole Mac can be any call.
        #expect(MeetingCalendarMatch.event(for: call, end: call, app: .mac, in: [sync]) == sync)
        #expect(MeetingCalendarMatch.event(for: call, end: call, app: nil, in: [sync]) == sync)
        // An event with only people invited fits any call.
        #expect(MeetingCalendarMatch.event(for: call, end: call, app: .zoom, in: [sync, lunch]) == lunch)
    }

    @Test func theCallsOwnLinkWinsOverPeopleOnly() {
        let call = four.addingTimeInterval(5 * 60)
        let zoom = event("zoom", "Vendor call", from: 0, to: 30, link: zoomLink)
        #expect(MeetingCalendarMatch.event(for: call, end: call, app: .meet, in: [lunch, sync]) == sync)
        #expect(MeetingCalendarMatch.event(for: call, end: call, app: .zoom, in: [lunch, zoom]) == zoom)
    }

    @Test func theMeetCodeWins() {
        let other = event("other", "Office hours", from: 0, to: 60, link: otherMeetLink)
        let call = four.addingTimeInterval(5 * 60)
        #expect(MeetingCalendarMatch.event(for: call, end: call, app: .meet, in: [other, sync]) == other)
        #expect(MeetingCalendarMatch.event(for: call, end: call, app: .meet, meetCode: "abc-defg-hij", in: [other, sync]) == sync)
    }

    @Test func atTheEndTheEventTheCallSpentLongestInWins() {
        let start = four.addingTimeInterval(25 * 60)
        #expect(MeetingCalendarMatch.event(for: start, end: start, app: .meet, in: [sync, planning]) == sync)
        let end = four.addingTimeInterval(62 * 60)
        #expect(MeetingCalendarMatch.event(for: start, end: end, app: .meet, in: [sync, planning]) == planning)
    }

    @Test func comingUpKeepsTheNextCallsThatHaventEnded() {
        let ended = event("ended", "Stand-up", from: -40, to: -25, link: meetLink)
        let now = event("now", "Design sync", from: -5, to: 25, link: meetLink)
        let noLink = event("no-link", "Lunch", from: 30, to: 90, people: [dana])
        let later = event("later", "Planning", from: 60, to: 90, link: zoomLink)
        var twice = later
        twice.calendarID = "work@group.calendar.google.com"
        let tomorrow = event("tomorrow", "Review", from: 24 * 60, to: 24 * 60 + 30, link: meetLink)
        let last = event("last", "Retro", from: 48 * 60, to: 48 * 60 + 30, link: meetLink)
        let events = [last, tomorrow, twice, later, noLink, now, ended]
        #expect(MeetingCalendarMatch.comingUp(events, now: four).map(\.id) == ["now", "later", "tomorrow"])
    }

    @Test func callLinksAreTheOnesThatJoinACall() throws {
        func app(_ text: String) throws -> MeetingApp? {
            try CallLinks.app(of: #require(URL(string: text)))
        }
        #expect(try app("https://meet.google.com/abc-defg-hij?authuser=0") == .meet)
        #expect(try app("https://meet.google.com/landing") == nil)
        #expect(try app("https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc%40thread.v2/0") == .teams)
        #expect(try app("https://teams.microsoft.com/meet/123456?p=abc") == .teams)
        #expect(try app("https://teams.live.com/meet/9876") == .teams)
        #expect(try app("https://teams.microsoft.com/l/channel/19%3aabc/General") == nil)
        #expect(try app("https://us02web.zoom.us/j/81234567890?pwd=abc") == .zoom)
        #expect(try app("https://zoom.us/my/dana") == .zoom)
        #expect(try app("https://zoom.us/pricing") == nil)
        #expect(try app("https://acme.webex.com/meet/dana") == .webex)
        #expect(try app("https://acme.webex.com/acme/j.php?MTID=m123") == .webex)
        #expect(try app("https://example.com/j/123") == nil)

        #expect(try CallLinks.meetCode(of: #require(meetLink)) == "abc-defg-hij")
        let invitation = """
            Dana is inviting you to a scheduled Zoom meeting.
            Home page: https://zoom.us/
            Join Zoom Meeting
            https://us02web.zoom.us/j/81234567890?pwd=abc

            Meeting ID: 812 3456 7890
            """
        #expect(CallLinks.first(in: invitation)?.absoluteString == "https://us02web.zoom.us/j/81234567890?pwd=abc")
        #expect(CallLinks.first(in: "Agenda: https://example.com/notes") == nil)
    }
}

/// Google Calendar for meetings: signing in, Coming Up, and naming recordings.
@MainActor
@Suite struct MeetingCalendarControllerTests {
    private static let call = DetectedCall(app: .meet, title: "Sprint review", soundSources: ["com.google.Chrome"])

    @discardableResult
    private func signedIn(_ harness: MeetingHarness, events: [CalendarEvent] = []) -> FakeCalendar {
        let calendar = FakeCalendar(account: CalendarAccount(email: "sam@example.com"))
        calendar.update { $0.events = events }
        harness.calendar = calendar
        return calendar
    }

    @Test func withoutTheCalendarThereIsNothingToShow() {
        let harness = MeetingHarness()
        #expect(harness.makeController().calendar == nil)
    }

    @Test func signingInReadsTheCalendarsAndTheCallsComingUp() async throws {
        let harness = MeetingHarness()
        let calendar = FakeCalendar()
        let work = CalendarInfo(id: "work@group.calendar.google.com", name: "Work", isPrimary: false)
        let soon = event("soon", "Design sync", from: 20, to: 50, at: Date(), link: meetLink)
        let lunch = event("lunch", "Lunch", from: 60, to: 120, at: Date(), people: [dana])
        calendar.update { state in
            state.calendars.append(work)
            state.events = [soon, lunch]
        }
        harness.calendar = calendar
        let controller = try #require(harness.makeController().calendar)
        #expect(!controller.isSignedIn)

        await controller.signIn()
        #expect(controller.account == CalendarAccount(email: "sam@example.com"))
        #expect(controller.calendars.map(\.name) == ["sam@example.com", "Work"])
        #expect(controller.upcoming.map(\.id) == ["soon"])
        #expect(controller.problem == nil)
        // None chosen reads the account's own calendar.
        #expect(controller.chosen(from: []) == ["sam@example.com"])
        #expect(controller.chosen(from: ["gone@group.calendar.google.com", work.id]) == [work.id])
    }

    @Test func closingGooglesPageSaysNothingAndAnotherProblemSaysWhat() async throws {
        let harness = MeetingHarness()
        let calendar = FakeCalendar()
        calendar.update { $0.signInError = .cancelled }
        harness.calendar = calendar
        let controller = try #require(harness.makeController().calendar)
        await controller.signIn()
        #expect(!controller.isSignedIn)
        #expect(controller.problem == nil)

        calendar.update { $0.signInError = .eventsNotAllowed }
        await controller.signIn()
        #expect(controller.problem == CalendarProblem.eventsNotAllowed.localizedDescription)
    }

    /// On 18 December 2026 the maintainer cancelled a call 10 to 20 minutes before it and still saw it in OmanAI:
    /// the calls were read again only every 5 minutes. Now the calendar is asked every minute whether anything
    /// changed, which fetches next to nothing, and read again when something did.
    @Test func comingUpIsCheckedForChangesEveryMinuteAndReadAgainWhenOneChanged() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingCalendars = ["work@group.calendar.google.com"] }
        let calendar = signedIn(harness)
        let controller = try #require(harness.makeController().calendar)
        var clock = four
        controller.now = { clock }

        await controller.readComingUp()
        await controller.readComingUp()
        #expect(calendar.current.reads == [["work@group.calendar.google.com"]])
        #expect(calendar.current.checks.isEmpty)

        clock = clock.addingTimeInterval(61)
        await controller.readComingUp()
        await controller.readComingUp()
        // From a little before the reading, in case the Mac's clock runs ahead.
        #expect(calendar.current.checks == [four.addingTimeInterval(-30)])
        #expect(calendar.current.reads.count == 1)

        calendar.update { $0.changedAt = clock }
        clock = clock.addingTimeInterval(61)
        await controller.readComingUp()
        #expect(calendar.current.checks.count == 2)
        #expect(calendar.current.reads.count == 2)

        // Unchanged for half an hour, they are read anyway: the week ahead moves on.
        clock = clock.addingTimeInterval(30 * 60)
        await controller.readComingUp()
        #expect(calendar.current.checks.count == 2)
        #expect(calendar.current.reads.count == 3)
        await controller.readComingUp(force: true)
        #expect(calendar.current.reads.count == 4)
    }

    @Test func aCancelledCallGoesFromComingUpWithinAMinute() async throws {
        let harness = MeetingHarness()
        let standUp = event("standup", "Stand-up", from: 15, to: 30, at: four, link: meetLink)
        let calendar = signedIn(harness, events: [standUp, event("review", "Design review", from: 90, to: 120, at: four, link: meetLink)])
        let controller = try #require(harness.makeController().calendar)
        var clock = four
        controller.now = { clock }
        await controller.readComingUp()
        #expect(controller.comingUp(at: clock).map(\.title) == ["Stand-up", "Design review"])

        clock = clock.addingTimeInterval(20)
        calendar.update { state in
            state.events.removeAll { $0.id == "standup" }
            state.changedAt = clock
        }
        clock = clock.addingTimeInterval(41)
        await controller.readComingUp()
        #expect(controller.comingUp(at: clock).map(\.title) == ["Design review"])
    }

    @Test func aSignInGoogleEndedShowsAsSignedOut() async throws {
        let harness = MeetingHarness()
        let calendar = signedIn(harness, events: [event("soon", "Design sync", from: 20, to: 50, at: Date(), link: meetLink)])
        let controller = try #require(harness.makeController().calendar)
        await controller.readComingUp()
        #expect(controller.upcoming.count == 1)

        calendar.update { $0.eventsError = .signedOut }
        await controller.readComingUp(force: true)
        #expect(!controller.isSignedIn)
        #expect(controller.upcoming.isEmpty)
        #expect(controller.problem == CalendarProblem.signedOut.localizedDescription)
    }

    @Test func aRecordingIsNamedAfterItsEventAndKeepsWhoWasInvited() async throws {
        let harness = MeetingHarness()
        let now = Date()
        signedIn(harness, events: [event("sync", "Design sync", from: -2, to: 28, at: now, people: [dana], link: meetLink)])
        let controller = harness.makeController()
        controller.start()
        harness.watcher.report(Self.call)
        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)

        #expect(await eventually { (try? harness.store.meeting(id: id))?.title == "Design sync" })
        #expect(try harness.people.people(ofMeeting: id) == [dana])
        #expect(controller.calendar?.people(ofMeeting: id) == [dana])
        await controller.stop()
        #expect(try harness.store.meeting(id: id)?.title == "Design sync")
    }

    @Test func aNameThePersonGaveIsKept() async throws {
        let harness = MeetingHarness()
        let now = Date()
        signedIn(harness, events: [
            event("sync", "Design sync", from: -2, to: 28, at: now, people: [dana], link: meetLink, series: "syncs"),
        ])
        let meeting = Meeting(title: "Pricing with Dana", startedAt: now, app: .meet, state: .recording)
        try harness.store.saveMeeting(meeting)
        let controller = try #require(harness.makeController().calendar)

        #expect(await controller.nameMeeting(meeting.id, windowTitle: "Sprint review"))
        #expect(try harness.store.meeting(id: meeting.id)?.title == "Pricing with Dana")
        #expect(try harness.people.people(ofMeeting: meeting.id) == [dana])
        // The repeating event it is one of is kept, for the folder its other times are in.
        #expect(try harness.store.meeting(id: meeting.id)?.calendarSeries == "syncs")
    }

    @Test func aBetterEventFoundAtTheEndRenamesTheRecording() async throws {
        let harness = MeetingHarness()
        let start = Date()
        signedIn(harness, events: [
            event("sync", "Design sync", from: -25, to: 5, at: start, people: [dana], link: meetLink),
            event("planning", "Planning", from: 5, to: 35, at: start, people: [lee], link: meetLink),
        ])
        var meeting = Meeting(title: MeetingApp.meet.untitledCall, startedAt: start, app: .meet, state: .recording)
        try harness.store.saveMeeting(meeting)
        let controller = try #require(harness.makeController().calendar)

        #expect(await controller.nameMeeting(meeting.id, windowTitle: nil))
        #expect(try harness.store.meeting(id: meeting.id)?.title == "Design sync")

        meeting.title = "Design sync"
        meeting.endedAt = start.addingTimeInterval(35 * 60)
        try harness.store.saveMeeting(meeting)
        #expect(await controller.nameMeeting(meeting.id, windowTitle: nil))
        #expect(try harness.store.meeting(id: meeting.id)?.title == "Planning")
        #expect(try harness.people.people(ofMeeting: meeting.id) == [lee])
    }

    @Test func signedOutNothingIsLookedUp() async throws {
        let harness = MeetingHarness()
        let calendar = FakeCalendar()
        harness.calendar = calendar
        let meeting = Meeting(title: "Call", startedAt: Date(), app: .meet, state: .recording)
        try harness.store.saveMeeting(meeting)
        let controller = try #require(harness.makeController().calendar)
        let named = await controller.nameMeeting(meeting.id, windowTitle: nil)
        #expect(!named)
        #expect(calendar.current.reads.isEmpty)
    }

    @Test func settingsKeepTheChosenCalendarsAndSigningOutForgetsThem() async throws {
        let harness = MeetingHarness()
        let calendar = signedIn(harness)
        let meetings = harness.makeController()
        let settings = SettingsViewModel(services: harness.services)
        settings.meetingCalendar = meetings.calendar
        settings.reload()

        settings.chooseMeetingCalendars(["sam@example.com", "work@group.calendar.google.com"])
        #expect(try harness.base.settings.preferences().meetingCalendars == ["sam@example.com", "work@group.calendar.google.com"])
        #expect(await eventually { calendar.current.reads.last == ["sam@example.com", "work@group.calendar.google.com"] })

        settings.signOutOfCalendar()
        #expect(try harness.base.settings.preferences().meetingCalendars.isEmpty)
        #expect(await eventually { calendar.current.signOuts == 1 })
        #expect(meetings.calendar?.isSignedIn == false)
    }

    @Test func comingUpSaysHowSoonAndNamesTheDay() {
        let soon = event("soon", "Design sync", from: 28.5, to: 60, link: meetLink)
        #expect(MeetingsComingUp.relative(soon, now: four) == "in 29 min")
        #expect(MeetingsComingUp.relative(event("late", "Review", from: 90, to: 120), now: four) == nil)
        #expect(MeetingsComingUp.relative(event("now", "Review", from: -5, to: 20), now: four) == "Now")

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        #expect(MeetingsComingUp.day(four.addingTimeInterval(3_600), now: four, calendar: utc) == "Today")
        #expect(MeetingsComingUp.day(four.addingTimeInterval(86_400), now: four, calendar: utc) == "Tomorrow")
        #expect(MeetingsComingUp.title(event("x", "", from: 0, to: 30)) == "No title")
        #expect(MeetingsComingUp.appName(event("x", "", from: 0, to: 30, link: zoomLink)) == "Zoom")
    }

    @Test func manyGuestsAreCounted() {
        let people = (1...8).map { CalendarPerson(name: "Person \($0)", email: "p\($0)@example.com") }
        #expect(MeetingPeopleLine.text(Array(people.prefix(3))) == "Person 1, Person 2 and Person 3")
        #expect(MeetingPeopleLine.text(people) == "Person 1, Person 2, Person 3, Person 4, Person 5 and 3 more")
    }
}
