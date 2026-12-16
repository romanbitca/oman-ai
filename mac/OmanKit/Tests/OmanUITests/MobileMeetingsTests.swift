import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// The iPhone's Meetings tab: the Mac's meetings from iCloud, by day, to search, read and copy.
@MainActor
@Suite struct MobileMeetingsTests {
    private let harness = MeetingHarness()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    private func meeting(_ title: String, at seconds: TimeInterval, state: MeetingState = .ready, folder: UUID? = nil)
        throws -> Meeting {
        let meeting = Meeting(
            title: title, startedAt: Date(timeIntervalSince1970: seconds),
            endedAt: Date(timeIntervalSince1970: seconds + 1_920), app: .meet, folderID: folder, state: state
        )
        try harness.store.saveMeeting(meeting)
        return meeting
    }

    private func model() -> MobileMeetingsModel {
        let model = MobileMeetingsModel(store: harness.store, people: harness.people, system: harness.base.system)
        model.reload()
        return model
    }

    @Test func onlyMeetingsWithATranscriptShowNewestFirstByDay() throws {
        let first = try meeting("Stand-up", at: 86_400 * 3 + 3_600)
        let second = try meeting("Pricing review", at: 86_400 * 3 + 7_200)
        let older = try meeting("Kickoff", at: 86_400 + 3_600)
        _ = try meeting("Being written", at: 86_400 * 3 + 9_000, state: .transcribing)

        let days = model().days(calendar: calendar)
        #expect(days.map(\.meetings).map { $0.map(\.id) } == [[second.id, first.id], [older.id]])
        #expect(days.first?.day == Date(timeIntervalSince1970: 86_400 * 3))
    }

    @Test func theSearchFindsTitlesFoldersPeopleAndWhatWasSaid() throws {
        let folder = MeetingFolder(name: "Clients")
        try harness.store.saveMeetingFolder(folder)
        let pricing = try meeting("Pricing review", at: 1_000, folder: folder.id)
        let standUp = try meeting("Stand-up", at: 2_000)
        try harness.store.setTurns(
            [MeetingTurn(start: 0, end: 3, speaker: .others, text: "The invoice goes out Friday.")], ofMeeting: standUp.id
        )
        let sync = try meeting("Weekly sync", at: 3_000)
        try harness.people.setPeople([CalendarPerson(name: "Dana Lee", email: "dana@example.com")], ofMeeting: sync.id)

        let model = model()
        model.search = "pricing"
        #expect(model.shown.map(\.id) == [pricing.id])
        model.search = "clients"
        #expect(model.shown.map(\.id) == [pricing.id])
        model.search = "invoice"
        #expect(model.shown.map(\.id) == [standUp.id])
        model.search = "Dana"
        #expect(model.shown.map(\.id) == [sync.id])
        model.search = "  "
        #expect(model.shown.count == 3)
    }

    @Test func aTranscriptOrATurnIsCopiedAsOnTheMac() throws {
        let meeting = try meeting("Pricing review", at: 1_000)
        let turns = [
            MeetingTurn(start: 5, end: 9, speaker: .you, text: "Shall we start?"),
            MeetingTurn(start: 10, end: 14, speaker: .speaker(1), text: "Yes."),
        ]
        try harness.store.setTurns(turns, ofMeeting: meeting.id)
        let model = model()

        model.copy(meeting)
        let expected = MeetingTranscript.text(of: turns, style: .full, heading: MeetingText.heading(of: meeting))
        #expect(harness.base.system.copied == [expected])
        #expect(model.copiedID == meeting.id.uuidString)

        model.copy(meeting, style: .textOnly)
        #expect(harness.base.system.copied.last == "Shall we start?\n\nYes.")

        model.copy(turns[1], at: 1, of: meeting)
        #expect(harness.base.system.copied.last == "Yes.")
        #expect(model.copiedID == MobileMeetingsModel.turnID(1, of: meeting))
        #expect(MobileMeetingsModel.time(of: meeting).hasSuffix("· 32 min"))
    }
}
