import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// On 18 December 2026 the maintainer found that OmanAI could take minutes to offer to record a Meet call in their
/// browser, and didn't stop the recording when the call ended: the browser's windows didn't say which page they
/// showed. The calendar, OmanAI's extension and the microphone now say it.
@MainActor
@Suite struct BrowserCallDetectionTests {
    static let sources = ["com.ardia.browser"]
    static let heard = DetectedCall(
        app: .browser(named: "Ardia"), title: nil, soundSources: sources, evidence: .microphone
    )
    static let planned = DetectedCall(app: .meet, title: "Developer stand-up", soundSources: sources, evidence: .calendar)

    @Test func aCallOnlyTheMicrophoneToldOfIsOfferedAndRecordedOnceMoreSaysItIsOne() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingCallStart = .recordRightAway }
        let controller = harness.makeController()
        controller.start()
        harness.watcher.report(Self.heard)
        #expect(controller.card == .offer(Self.heard))
        try await Task.sleep(for: .milliseconds(50))
        #expect(!controller.isRecording)

        harness.watcher.report(Self.planned)
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        #expect(try harness.store.meeting(id: id)?.title == "Developer stand-up")
        #expect(try harness.store.meeting(id: id)?.app == .meet)
        #expect(controller.card == .recording(Self.planned))
        #expect(harness.recorder.started.first?.sources == Self.sources)
        #expect(harness.recorder.started.count == 1)

        harness.watcher.report(nil)
        #expect(await eventually { !controller.isRecording }, "It stops when the browser stops listening")
    }

    @Test func anOfferPutAsideStaysPutAside() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingCallStart = .recordRightAway }
        let controller = harness.makeController()
        controller.start()
        harness.watcher.report(Self.heard)
        controller.hideCard()
        harness.watcher.report(Self.planned)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!controller.isRecording)
        #expect(controller.card == nil)
        #expect(controller.call == Self.planned)
    }

    @Test func theOfferSaysTheSurerWordAndTheRecordingTakesIt() async throws {
        let harness = MeetingHarness()
        let controller = harness.makeController()
        controller.start()
        harness.watcher.report(Self.heard)
        #expect(controller.card == .offer(Self.heard))
        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        #expect(try harness.store.meeting(id: id)?.title == "Ardia call")
        #expect(try harness.store.meeting(id: id)?.app == .browser(named: "Ardia"))

        let page = DetectedCall(app: .meet, title: nil, soundSources: Self.sources, evidence: .meetPage)
        harness.watcher.report(page)
        #expect(try harness.store.meeting(id: id)?.title == "Google Meet call")
        #expect(controller.recording?.app == .meet)
        harness.watcher.report(DetectedCall(app: .meet, title: "Design review", soundSources: Self.sources))
        #expect(try harness.store.meeting(id: id)?.title == "Design review")
        #expect(controller.recording?.call?.evidence == .window)

        // A name the person gave stays.
        var renamed = try #require(try harness.store.meeting(id: id))
        renamed.title = "Our review"
        try harness.store.saveMeeting(renamed)
        harness.watcher.report(DetectedCall(app: .meet, title: "Design review (2)", soundSources: Self.sources))
        #expect(try harness.store.meeting(id: id)?.title == "Our review")
        #expect(harness.recorder.started.count == 1)
        await controller.stop()
    }

    @Test func aRecordingStartedByHandTakesOnlyACallSomethingVouchesFor() async throws {
        let harness = MeetingHarness()
        try harness.setPreferences { $0.meetingCallStart = .doNothing }
        let controller = harness.makeController()
        controller.start()
        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)

        harness.watcher.report(Self.heard)
        #expect(controller.recording?.call == nil)
        harness.watcher.report(nil)
        try await Task.sleep(for: .milliseconds(150))
        #expect(controller.isRecording, "An in-person meeting doesn't stop because a browser listened")

        harness.watcher.report(Self.planned)
        #expect(controller.recording?.call == Self.planned)
        #expect(try harness.store.meeting(id: id)?.title == "Developer stand-up")
        harness.watcher.report(nil)
        #expect(await eventually { !controller.isRecording })
    }

    @Test func theWatcherIsToldTheCalendarsCallsAndTheExtensionsMeetPages() async throws {
        let harness = MeetingHarness()
        let now = Date()
        let calendar = FakeCalendar(account: CalendarAccount(email: "sam@example.com"))
        let standUp = CalendarEvent(
            id: "standup", calendarID: "sam@example.com", title: "Developer stand-up", start: now.addingTimeInterval(-60),
            end: now.addingTimeInterval(14 * 60), callLink: URL(string: "https://meet.google.com/abc-defg-hij")
        )
        calendar.update { $0.events = [standUp] }
        harness.calendar = calendar
        let shares = FakeShares()
        shares.setMeetingCodes(["abc-defg-hij"])
        harness.shares = shares
        let controller = harness.makeController()
        controller.start()
        await controller.calendar?.readComingUp(force: true)
        let clues = try #require(harness.watcher.clues?())
        #expect(clues.meetCodes == ["abc-defg-hij"])
        #expect(clues.events == [standUp])
    }
}
