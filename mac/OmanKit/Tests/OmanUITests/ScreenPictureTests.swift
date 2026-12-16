import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// Which looks at the call's window are kept, and how long.
@Suite struct ScreenTextTests {
    private let slide = "Quarterly pricing review agenda: basic plan twelve dollars, team plan thirty dollars, "
        + "enterprise plan custom quote, discounts for annual billing, next steps owners dates"

    @Test func aWindowWithFewWordsIsNotKept() {
        #expect(!ScreenText.isWorthKeeping("Dana  Lee  Sam  Mute  Leave call", after: nil, timing: .whenChanged))
        #expect(ScreenText.isWorthKeeping(slide, after: nil, timing: .whenChanged))
    }

    @Test func theSameSlideIsKeptOnceWhenTheScreenChanges() {
        let sameWithClock = slide + " 14:02"
        #expect(!ScreenText.isWorthKeeping(sameWithClock, after: slide, timing: .whenChanged))
        let next = "Roadmap for next quarter: calendar names, speaker labels, screen pictures, iCloud sync, export "
            + "folder, backup file, chat per meeting, Claude Code access"
        #expect(ScreenText.isWorthKeeping(next, after: slide, timing: .whenChanged))
    }

    @Test func onATimerAnyChangeIsKept() {
        #expect(ScreenText.isWorthKeeping(slide + " 14:02", after: slide, timing: .every10Seconds))
        #expect(!ScreenText.isWorthKeeping(slide, after: slide, timing: .every10Seconds))
    }

    @Test func picturesAreKeptForTheChosenTime() {
        let now = Date(timeIntervalSince1970: 100 * 86_400)
        #expect(MeetingPictureKeeping.week.cutoff(now: now) == Date(timeIntervalSince1970: 93 * 86_400))
        #expect(MeetingPictureKeeping.month.cutoff(now: now) == Date(timeIntervalSince1970: 70 * 86_400))
        #expect(MeetingPictureKeeping.forever.cutoff(now: now) == nil)
        #expect(MeetingPictureTiming.off.interval == nil)
        #expect(MeetingPictureTiming.whenChanged.interval == 2)
        #expect(AppPreferences().meetingPictures == .whenChanged)
        #expect(AppPreferences().meetingPictureKeeping == .month)
    }
}

final class FakePictureStore: MeetingPictureStore, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var added: [(MeetingPicture, Data?)] = []
    private(set) var deletedBefore: [Date] = []

    func pictures(ofMeeting id: UUID) throws -> [MeetingPicture] {
        lock.withLock { added.map(\.0).filter { $0.meetingID == id } }
    }

    func addPicture(_ picture: MeetingPicture, jpeg: Data?) throws { lock.withLock { added.append((picture, jpeg)) } }
    func pictureFile(_ picture: MeetingPicture) -> URL? { nil }

    func deletePictureFiles(takenBefore date: Date) throws -> Int {
        lock.withLock { deletedBefore.append(date) }
        return 0
    }

    func setPictureTexts(_ pictures: [MeetingPicture], ofMeeting id: UUID) throws {}

    func deletePictures(_ ids: Set<UUID>, ofMeeting id: UUID) throws {
        lock.withLock { added.removeAll { ids.contains($0.0.id) && $0.0.meetingID == id } }
    }
}

final class FakeLooker: CallWindowLooking, @unchecked Sendable {
    private let lock = NSLock()
    private var looks: [ScreenLook] = []
    private(set) var calls: [DetectedCall] = []
    var canLook = true

    func setLooks(_ looks: [ScreenLook]) { lock.withLock { self.looks = looks } }

    func look(at call: DetectedCall) async throws -> ScreenLook? {
        lock.withLock {
            calls.append(call)
            return looks.isEmpty ? nil : looks.removeFirst()
        }
    }
}

@MainActor
@Suite struct MeetingPictureTakingTests {
    private static let call = DetectedCall(app: .meet, title: "Pricing review", soundSources: ["com.google.Chrome"])
    private static let slide = ScreenText.transcriptLines(of: []) + (0..<30).map { "word\($0)" }.joined(separator: " ")
    private static let nextSlide = (30..<60).map { "word\($0)" }.joined(separator: " ")

    private func harness(_ looker: FakeLooker, _ pictures: FakePictureStore) -> MeetingHarness {
        let harness = MeetingHarness()
        harness.pictures = pictures
        harness.looker = looker
        return harness
    }

    @Test func eachNewSlideIsKeptOnceWithItsTimeAndText() async throws {
        let looker = FakeLooker()
        looker.setLooks([
            ScreenLook(jpeg: Data([1]), text: "Dana Lee Mute"),
            ScreenLook(jpeg: Data([2]), text: Self.slide),
            ScreenLook(jpeg: Data([3]), text: Self.slide),
            ScreenLook(jpeg: Data([4]), text: Self.nextSlide),
        ])
        let pictures = FakePictureStore()
        let harness = harness(looker, pictures)
        let controller = harness.makeController()
        controller.pictureInterval = .milliseconds(10)
        controller.start()
        harness.watcher.report(Self.call)
        controller.record()
        #expect(await eventually { controller.isRecording })
        let id = try #require(controller.recording?.id)
        #expect(await eventually { looker.calls.count >= 5 })
        await controller.stop()

        #expect(pictures.added.map(\.0.text) == [Self.slide, Self.nextSlide])
        #expect(pictures.added.map(\.1) == [Data([2]), Data([4])])
        #expect(pictures.added.allSatisfy { $0.0.meetingID == id })
        #expect(looker.calls.first == Self.call)
        #expect(await eventually { !pictures.deletedBefore.isEmpty }, "Old pictures are deleted once a meeting is written")
    }

    @Test func withPicturesOffOrNoScreenRecordingNothingIsLookedAt() async throws {
        for setup in [0, 1] {
            let looker = FakeLooker()
            let pictures = FakePictureStore()
            let harness = harness(looker, pictures)
            if setup == 0 {
                try harness.setPreferences { $0.meetingPictures = .off }
            } else {
                looker.canLook = false
            }
            let controller = harness.makeController()
            controller.pictureInterval = .milliseconds(10)
            controller.start()
            harness.watcher.report(Self.call)
            controller.record()
            #expect(await eventually { controller.isRecording })
            try await Task.sleep(for: .milliseconds(80))
            await controller.stop()
            #expect(looker.calls.isEmpty)
        }
    }
}
