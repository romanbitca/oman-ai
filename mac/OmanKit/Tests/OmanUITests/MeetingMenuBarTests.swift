#if os(macOS)
import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

private let meetLink = URL(string: "https://meet.google.com/abc-defg-hij")
private let zoomLink = URL(string: "https://us02web.zoom.us/j/81234567890?pwd=abc")

/// 16 December 2026, 10:00 UTC.
private let ten = Date(timeIntervalSince1970: 1_797_415_200)

/// Days begin at midnight UTC, wherever the tests run.
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
    return calendar
}()

private func call(_ id: String, _ title: String, from minutes: Double, to end: Double, link: URL? = meetLink) -> CalendarEvent {
    CalendarEvent(
        id: id, calendarID: "primary", title: title, start: ten.addingTimeInterval(minutes * 60),
        end: ten.addingTimeInterval(end * 60), callLink: link
    )
}

/// Characters 7 points wide, so that the 120 points a name may take hold 17 of them.
private func measure(_ text: String) -> CGFloat {
    CGFloat(text.count) * 7
}

/// The meeting item in the menu bar: what it says, and the calls its menu lists.
@Suite struct MeetingMenuBarTests {
    private func label(
        _ display: MeetingMenuBarDisplay = .titleAndTime,
        look: MeetingRecordingLook = .dotAndTime,
        canRecord: Bool = true,
        signedIn: Bool? = true,
        upcoming: [CalendarEvent]? = [],
        recordingSince: Date? = nil
    ) -> MeetingMenuBar.Label {
        MeetingMenuBar.label(
            display: display, recordingLook: look, canRecord: canRecord, calendarSignedIn: signedIn,
            upcoming: upcoming, recordingSince: recordingSince, now: ten, calendar: utc
        )
    }

    @Test func theNextCallTodaySaysHowSoonItStarts() {
        let sync = call("sync", "Design sync", from: 24.5, to: 55)
        let later = call("later", "Planning", from: 120, to: 150, link: zoomLink)
        let shown = label(upcoming: [later, sync])
        #expect(shown == .next(sync, when: .inMinutes(25), showsTitle: true))
        #expect(MeetingMenuBar.text(of: shown, measure: measure) == "Design sync in 25 min")
        #expect(MeetingMenuBar.text(of: label(.timeOnly, upcoming: [later, sync]), measure: measure) == "in 25 min")
        #expect(MeetingMenuBar.spoken(shown) == "Next meeting: Design sync, in 25 minutes")
    }

    @Test func aCallMoreThanAnHourAwaySaysItsTime() {
        let planning = call("planning", "Planning", from: 90, to: 120)
        let shown = label(upcoming: [planning])
        #expect(shown == .next(planning, when: .at(planning.start), showsTitle: true))
        #expect(label(upcoming: [call("hour", "Review", from: 60, to: 90)]) != .noMeetings)
        let style = Date.FormatStyle(
            date: .omitted, time: .shortened, locale: Locale(identifier: "en_GB"), timeZone: utc.timeZone
        )
        #expect(MeetingMenuBar.words(.at(planning.start), afterName: true, timeStyle: style) == "at 11:30")
        #expect(MeetingMenuBar.start(of: call("hour", "Review", from: 60, to: 90), now: ten) == .inMinutes(60))
    }

    @Test func aCallGoingOnIsNow() {
        let standup = call("standup", "Stand-up", from: -5, to: 10)
        let sync = call("sync", "Design sync", from: 20, to: 50)
        let shown = label(upcoming: [sync, standup])
        #expect(shown == .next(standup, when: .now, showsTitle: true))
        #expect(MeetingMenuBar.text(of: shown, measure: measure) == "Stand-up now")
        #expect(MeetingMenuBar.text(of: label(.timeOnly, upcoming: [standup]), measure: measure) == "Now")
    }

    @Test func noCallLeftTodayLeavesTheSymbolAlone() {
        let ended = call("ended", "Stand-up", from: -40, to: -10)
        let tomorrow = call("tomorrow", "Review", from: 14 * 60, to: 14 * 60 + 30)
        let lunch = call("lunch", "Lunch", from: 60, to: 120, link: nil)
        let shown = label(upcoming: [ended, tomorrow, lunch])
        #expect(shown == .noMeetings)
        #expect(MeetingMenuBar.text(of: shown, measure: measure) == nil)
        #expect(MeetingMenuBar.help(of: shown) == "No more meetings today")
        #expect(label(.timeOnly) == .noMeetings)
        // A call that started yesterday and goes on is today's.
        let overnight = call("overnight", "Launch watch", from: -11 * 60, to: 60)
        #expect(label(upcoming: [overnight]) == .next(overnight, when: .now, showsTitle: true))
    }

    @Test func untilTheCalendarIsReadOnlyTheSymbolShows() {
        #expect(label(signedIn: false) == .symbolOnly)
        #expect(label(upcoming: nil) == .symbolOnly)
        // A build without the calendar still has Record in the item's menu, on a Mac that can record.
        #expect(label(signedIn: nil) == .symbolOnly)
        #expect(label(canRecord: false, signedIn: nil) == .hidden)
        #expect(MeetingMenuBar.text(of: .symbolOnly, measure: measure) == nil)
    }

    @Test func offShowsNothingAndARecordingShowsHowLong() {
        let sync = call("sync", "Design sync", from: 25, to: 55)
        #expect(label(.off, upcoming: [sync]) == .hidden)
        let since = ten.addingTimeInterval(-(12 * 60 + 48))
        #expect(label(.off, upcoming: [sync], recordingSince: since) == .hidden)
        #expect(label(upcoming: [sync], recordingSince: since) == .recording(clock: "12:48", look: .dotAndTime))
        #expect(label(.timeOnly, signedIn: false, recordingSince: since) == .recording(clock: "12:48", look: .dotAndTime))
        #expect(MeetingMenuBar.text(of: .recording(clock: "12:48", look: .dotAndTime), measure: measure) == nil)
        #expect(MeetingMenuBar.spoken(.recording(clock: "12:48", look: .dotAndTime)) == "Recording a meeting, 12:48")
    }

    /// On 18 December 2026 the maintainer asked to see which meeting is recorded with a click on the red sign.
    @Test func theMenuAndTheSignSayWhichMeetingIsRecorded() {
        let since = ten.addingTimeInterval(-(3 * 60 + 20))
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_GB"), timeZone: .gmt)
        let row = MeetingMenuBar.recordingRow(title: "Developer stand-up", app: .meet, since: since, now: ten, timeStyle: style)
        #expect(row.title == "Developer stand-up")
        #expect(row.detail == "Google Meet · since \(since.formatted(style)) · 3 min")
        #expect(row.help == "Open this meeting in OmanAI")
        let mac = MeetingMenuBar.recordingRow(title: " ", app: .mac, since: ten.addingTimeInterval(-20), now: ten, timeStyle: style)
        #expect(mac.title == "No title")
        #expect(mac.detail == "since \(ten.addingTimeInterval(-20).formatted(style)) · under a minute")

        let label = MeetingMenuBar.Label.recording(clock: "03:20", look: .dotOnly)
        #expect(MeetingMenuBar.help(of: label, recording: "Developer stand-up") == "Recording “Developer stand-up”")
        #expect(MeetingMenuBar.help(of: label) == "Recording a meeting")
        #expect(MeetingMenuBar.spoken(label, recording: "Developer stand-up") == "Recording Developer stand-up, 03:20")
    }

    /// On 17 December 2026 the maintainer asked to choose how the red sign looks: without the time, the time alone,
    /// or nothing at all.
    @Test func aRecordingShowsInTheLookSettingsHasOrNotAtAll() {
        let sync = call("sync", "Design sync", from: -2, to: 28)
        let since = ten.addingTimeInterval(-(5 * 60 + 7))
        for look in [MeetingRecordingLook.dotAndTime, .dotOnly, .timeOnly] {
            #expect(label(look: look, upcoming: [sync], recordingSince: since) == .recording(clock: "05:07", look: look))
        }
        // Off: the item says what it says when nothing is recorded, and Off for the item still hides it.
        #expect(label(look: .off, upcoming: [sync], recordingSince: since) == .next(sync, when: .now, showsTitle: true))
        #expect(label(look: .off, signedIn: false, recordingSince: since) == .symbolOnly)
        #expect(label(.off, look: .off, upcoming: [sync], recordingSince: since) == .hidden)
        // The time is still said to VoiceOver when the sign has only the dot.
        #expect(MeetingMenuBar.spoken(.recording(clock: "05:07", look: .dotOnly)) == "Recording a meeting, 05:07")
    }

    @Test func theSignIsACircleWithTheDotAloneAndAsWideAsTheTimeWithIt() throws {
        let item = { (look: MeetingRecordingLook) in MeetingRecordingSign.layout(look, onIcon: false, clockWidth: 33.2) }
        let icon = { (look: MeetingRecordingLook) in MeetingRecordingSign.layout(look, onIcon: true, clockWidth: 33.2) }
        // The item's dot and time are drawn where they were before the choice.
        #expect(item(.dotAndTime) == .init(width: 61, mark: CGRect(x: 7, y: 5.5, width: 7, height: 7), clockX: 19))
        #expect(item(.dotOnly) == .init(width: 18, mark: CGRect(x: 5.5, y: 5.5, width: 7, height: 7), clockX: nil))
        #expect(item(.timeOnly) == .init(width: 50, mark: nil, clockX: 8))
        // On the icon the wave stands for the dot, as the icon showed it before.
        #expect(icon(.dotAndTime) == .init(width: 66, mark: CGRect(x: 7, y: 2.5, width: 13, height: 13), clockX: 24))
        #expect(icon(.dotOnly) == .init(width: 27, mark: CGRect(x: 7, y: 2.5, width: 13, height: 13), clockX: nil))
        #expect(icon(.timeOnly) == item(.timeOnly))
        #expect(MeetingRecordingSign.image(clock: "05:07", look: .off, onIcon: false) == nil)
        let dot = try #require(MeetingRecordingSign.image(clock: "05:07", look: .dotOnly, onIcon: false))
        #expect(dot.size == CGSize(width: 18, height: 18))
        let both = try #require(MeetingRecordingSign.image(clock: "05:07", look: .dotAndTime, onIcon: true))
        #expect(both.size.height == 18)
        #expect(both.size.width > dot.size.width)
    }

    @Test func aLongNameIsCutShortAndKeptWholeInTheHelpTag() {
        let long = call("long", "Weekly sync with the design team", from: 10, to: 40)
        #expect(MeetingMenuBar.text(of: label(upcoming: [long]), measure: measure) == "Weekly sync with… in 10 min")
        let help = MeetingMenuBar.help(of: label(upcoming: [long]))
        #expect(help == "Weekly sync with the design team, " + MeetingsComingUp.times(long) + " · Google Meet")
        #expect(MeetingMenuBar.spoken(label(.timeOnly, upcoming: [long]))
            == "Next meeting: Weekly sync with the design team, in 10 minutes")
        #expect(MeetingMenuBar.shortened("Sync", to: 120, measure: measure) == "Sync")
        #expect(MeetingMenuBar.shortened("Sync", to: 5, measure: measure) == "…")
        #expect(MeetingMenuBar.text(of: label(upcoming: [call("x", "", from: 10, to: 40)]), measure: measure)
            == "No title in 10 min")
    }

    /// On 17 December 2026 a Zoom call's own items pushed the recording's time behind a MacBook's notch, so that
    /// nothing in the menu bar showed the call was recorded.
    @Test func whatHasNoRoomBesideTheNotchIsShortenedOrMovesToTheIcon() {
        let besideNotch = CGRect(x: 956.5, y: 1085, width: 771.5, height: 32)
        let item = CGRect(x: 1069, y: 1084, width: 90, height: 33)
        #expect(MeetingMenuBar.room(itemFrame: item, besideNotch: besideNotch) == 202.5)
        #expect(MeetingMenuBar.room(itemFrame: item, besideNotch: nil) == nil, "No notch, no limit")
        #expect(MeetingMenuBar.room(itemFrame: .zero, besideNotch: besideNotch) == nil, "Not laid out yet")
        #expect(MeetingMenuBar.room(itemFrame: item, besideNotch: besideNotch, isShown: false) == 0)
        #expect(MeetingMenuBar.room(itemFrame: .zero, besideNotch: besideNotch, isShown: false) == nil)
        #expect(MeetingMenuBar.room(itemFrame: item, besideNotch: nil, isShown: false) == 0, "Hidden without a notch")
        #expect(MeetingMenuBar.room(itemFrame: item, besideNotch: besideNotch, isShown: true) == 202.5)

        let next = call("a", "Design sync with the platform team", from: 25, to: 55)
        let named = MeetingMenuBar.Label.next(next, when: .inMinutes(25), showsTitle: true)
        let unnamed = MeetingMenuBar.Label.next(next, when: .inMinutes(25), showsTitle: false)
        let recording = MeetingMenuBar.Label.recording(clock: "12:48", look: .dotAndTime)
        let width: (MeetingMenuBar.Label) -> CGFloat = { label in
            switch label {
            case .next(_, _, true): 190
            case .next: 80
            case .recording: 70
            default: 33
            }
        }
        #expect(MeetingMenuBar.placement(of: named, room: 200, width: width) == .item(named))
        #expect(MeetingMenuBar.placement(of: named, room: 120, width: width) == .item(unnamed))
        #expect(MeetingMenuBar.placement(of: named, room: nil, width: width) == .item(named))
        #expect(MeetingMenuBar.placement(of: unnamed, room: 40, width: width) == .item(unnamed))
        #expect(MeetingMenuBar.placement(of: recording, room: 70, width: width) == .item(recording))
        #expect(MeetingMenuBar.placement(of: recording, room: 40, width: width) == .icon)
        #expect(MeetingMenuBar.placement(of: recording, room: -30, width: width) == .icon)
        #expect(MeetingMenuBar.placement(of: .noMeetings, room: -30, width: width) == .item(.noMeetings))
    }

    @Test func theMenuListsTodaysCallsWithTheirTimesAndApps() {
        let standup = call("standup", "Stand-up", from: -5, to: 10)
        let sync = call("sync", "Design sync", from: 25, to: 55)
        let vendor = call("vendor", "", from: 45, to: 75, link: zoomLink)
        let planning = call("planning", "Planning", from: 120, to: 150)
        let tomorrow = call("tomorrow", "Review", from: 24 * 60, to: 24 * 60 + 30)
        let ended = call("ended", "Check-in", from: -60, to: -30)
        let rows = MeetingMenuBar.rows([tomorrow, planning, vendor, sync, standup, ended], now: ten, calendar: utc)
        #expect(rows.map(\.title) == ["Stand-up", "Design sync", "No title", "Planning"])
        #expect(rows[0].detail == MeetingsComingUp.times(standup) + " · Google Meet · Now")
        #expect(rows[1].detail == MeetingsComingUp.times(sync) + " · Google Meet · in 25 min")
        // Only the first call still to come says how soon.
        #expect(rows[2].detail == MeetingsComingUp.times(vendor) + " · Zoom")
        #expect(rows[3].detail == MeetingsComingUp.times(planning) + " · Google Meet")
        #expect(rows[1].link == meetLink)
        #expect(rows[2].help == "Join in Zoom")
        // A call more than an hour away says nothing of how soon, and the ones after it don't either.
        let later = MeetingMenuBar.rows([planning, tomorrow], now: ten, calendar: utc)
        #expect(later.map(\.detail) == [MeetingsComingUp.times(planning) + " · Google Meet"])
    }

    @Test func settingsFromBeforeShowTheTitleAndTheTime() throws {
        let older = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(older.meetingMenuBar == .titleAndTime)
        var chosen = AppPreferences()
        chosen.meetingMenuBar = .timeOnly
        let read = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(chosen))
        #expect(read.meetingMenuBar == .timeOnly)
        #expect(MeetingMenuBarDisplay.allCases.map(\.displayName) == ["Title and Time", "Time Only", "Off"])
    }

    @Test func settingsFromBeforeShowTheDotAndTheTime() throws {
        let older = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(older.meetingRecordingLook == .dotAndTime)
        var chosen = AppPreferences()
        chosen.meetingRecordingLook = .dotOnly
        let read = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(chosen))
        #expect(read.meetingRecordingLook == .dotOnly)
        let unknown = try JSONDecoder().decode(AppPreferences.self, from: Data(#"{"meetingRecordingLook":"glow"}"#.utf8))
        #expect(unknown.meetingRecordingLook == .dotAndTime)
        #expect(MeetingRecordingLook.allCases.map(\.displayName) == ["Dot and Time", "Dot Only", "Time Only", "Off"])
        #expect(MeetingRecordingLook.allCases.filter(\.showsDot) == [.dotAndTime, .dotOnly])
        #expect(MeetingRecordingLook.allCases.filter(\.showsTime) == [.dotAndTime, .timeOnly])
    }

    @Test @MainActor func settingsKeepsTheChoice() throws {
        let harness = MeetingHarness()
        let settings = SettingsViewModel(services: harness.services)
        settings.reload()
        #expect(settings.preferences.meetingMenuBar == .titleAndTime)
        settings.setMeetingMenuBar(.off)
        #expect(try harness.base.settings.preferences().meetingMenuBar == .off)
        #expect(settings.preferences.meetingMenuBar == .off)
        #expect(settings.preferences.meetingRecordingLook == .dotAndTime)
        settings.setMeetingRecordingLook(.timeOnly)
        #expect(try harness.base.settings.preferences().meetingRecordingLook == .timeOnly)
        #expect(settings.preferences.meetingRecordingLook == .timeOnly)
    }

    @Test @MainActor func theCallsAreKnownOnceTheCalendarIsRead() async throws {
        let harness = MeetingHarness()
        let calendar = FakeCalendar(account: CalendarAccount(email: "sam@example.com"))
        calendar.update { $0.eventsError = .failed("The Mac is offline.") }
        harness.calendar = calendar
        let meetings = harness.makeController()
        let controller = try #require(meetings.calendar)
        #expect(!controller.hasReadUpcoming)
        // A reading that failed leaves them unknown, so the item doesn't say "No meetings".
        await controller.readComingUp()
        #expect(!controller.hasReadUpcoming)

        calendar.update { $0.eventsError = nil }
        await controller.readComingUp(force: true)
        #expect(controller.hasReadUpcoming)
        await controller.signOut()
        #expect(!controller.hasReadUpcoming)
    }
}
#endif
