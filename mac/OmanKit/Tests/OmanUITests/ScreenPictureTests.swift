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
    /// The JPEGs whose text was read, and the text each gives.
    private(set) var read: [Data] = []
    var texts: [Data: String] = [:]
    var canLook = true

    func setLooks(_ looks: [ScreenLook]) { lock.withLock { self.looks = looks } }

    func look(at call: DetectedCall) async throws -> ScreenLook? {
        lock.withLock {
            calls.append(call)
            return looks.isEmpty ? nil : looks.removeFirst()
        }
    }

    func text(inJPEG jpeg: Data) async throws -> String {
        lock.withLock {
            read.append(jpeg)
            return texts[jpeg] ?? ""
        }
    }
}

/// What the browser extension says about shares, set by the test, with the pictures of the person's own share.
final class FakeShares: MeetShareSource, @unchecked Sendable {
    private let lock = NSLock()
    private var current: MeetShare?
    private var frame: (jpeg: Data, at: Date)?
    private(set) var wants: [Bool] = []

    func set(_ share: MeetShare?, frame: (jpeg: Data, at: Date)? = nil) {
        lock.withLock {
            current = share
            self.frame = frame
        }
    }

    func share(now: Date) -> MeetShare? { lock.withLock { current } }

    func ownShareFrame(after date: Date?, now: Date) -> (jpeg: Data, at: Date)? {
        lock.withLock {
            guard let frame, date.map({ frame.at > $0 }) ?? true else { return nil }
            return frame
        }
    }

    func setWantsFrames(_ wants: Bool, now: Date) { lock.withLock { self.wants.append(wants) } }

    private var codes: [String] = []

    func setMeetingCodes(_ codes: [String]) { lock.withLock { self.codes = codes } }

    func meetingCodes(now: Date) -> [String] { lock.withLock { codes } }
}

@MainActor
@Suite struct MeetingPictureTakingTests {
    private static let call = DetectedCall(app: .meet, title: "Pricing review", soundSources: ["com.google.Chrome"])
    private static let slide = ScreenText.transcriptLines(of: []) + (0..<30).map { "word\($0)" }.joined(separator: " ")
    private static let nextSlide = (30..<60).map { "word\($0)" }.joined(separator: " ")

    private func harness(_ looker: FakeLooker, _ pictures: FakePictureStore, shares: FakeShares? = nil) -> MeetingHarness {
        let harness = MeetingHarness()
        harness.pictures = pictures
        harness.looker = looker
        harness.shares = shares
        return harness
    }

    /// Records the call until the looker was asked `looks` times, or the extension's pictures were read `reads` times.
    private func record(
        _ harness: MeetingHarness, call: DetectedCall = Self.call, until done: @escaping () -> Bool
    ) async throws -> MeetingsController {
        let controller = harness.makeController()
        controller.pictureInterval = .milliseconds(10)
        controller.start()
        harness.watcher.report(call)
        controller.record()
        #expect(await eventually { controller.isRecording })
        #expect(await eventually(done))
        await controller.stop()
        return controller
    }

    @Test func withTheExtensionTheWindowIsPicturedOnlyWhileSomeoneElseShares() async throws {
        let looker = FakeLooker()
        let pictures = FakePictureStore()
        let shares = FakeShares()
        shares.set(.nobody)
        let harness = harness(looker, pictures, shares: shares)
        looker.setLooks([ScreenLook(jpeg: Data([1]), text: "Budget 2027 draft")])
        let controller = harness.makeController()
        controller.pictureInterval = .milliseconds(10)
        controller.start()
        harness.watcher.report(Self.call)
        controller.record()
        #expect(await eventually { controller.isRecording })
        try await Task.sleep(for: .milliseconds(80))
        #expect(looker.calls.isEmpty, "No one shares")

        shares.set(.others)
        #expect(await eventually { !pictures.added.isEmpty })
        await controller.stop()
        #expect(pictures.added.map(\.0.text) == ["Budget 2027 draft"], "A share's few words are kept")
        #expect(shares.wants.first == true)
        #expect(shares.wants.last == false, "Pictures of the own share are no longer wanted after the recording")
    }

    @Test func theOwnShareIsPicturedFromTheExtensionTheWholeScreenToo() async throws {
        let looker = FakeLooker()
        let pictures = FakePictureStore()
        let shares = FakeShares()
        let harness = harness(looker, pictures, shares: shares)
        let screen = Data([0xFF, 0xD8, 0xFF, 6])
        let slide = Data([0xFF, 0xD8, 0xFF, 7])
        looker.texts = [screen: "Q3 numbers", slide: "Roadmap: calendar names"]
        shares.set(.ownScreen, frame: (screen, Date()))
        let controller = harness.makeController()
        controller.pictureInterval = .milliseconds(10)
        controller.start()
        harness.watcher.report(Self.call)
        controller.record()
        #expect(await eventually { controller.isRecording })
        #expect(await eventually { pictures.added.count == 1 }, "The whole screen is pictured: it is what the call sees")

        shares.set(.ownWindowOrTab, frame: (slide, Date().addingTimeInterval(1)))
        #expect(await eventually { pictures.added.count == 2 })
        try await Task.sleep(for: .milliseconds(50))
        await controller.stop()
        #expect(looker.calls.isEmpty, "The call's window isn't pictured while the person shares")
        #expect(looker.read == [screen, slide], "Each picture the extension sends is read once")
        #expect(pictures.added.map(\.0.text) == ["Q3 numbers", "Roadmap: calendar names"])
        #expect(pictures.added.map(\.1) == [screen, slide])
    }

    @Test func inMeetWhileTheExtensionIsHeardNoWordOnSharesMeansNoPictures() async throws {
        let looker = FakeLooker()
        let pictures = FakePictureStore()
        let shares = FakeShares()
        shares.set(nil)
        looker.setLooks([ScreenLook(jpeg: Data([2]), text: Self.slide)])
        let harness = harness(looker, pictures, shares: shares)
        harness.names = FakeMeetNames(relative: [], heard: Date())
        let controller = harness.makeController()
        controller.pictureInterval = .milliseconds(10)
        controller.start()
        harness.watcher.report(Self.call)
        controller.record()
        #expect(await eventually { controller.isRecording })
        try await Task.sleep(for: .milliseconds(80))
        #expect(looker.calls.isEmpty, "The people's tiles aren't pictured while the extension can't see a share")
        await controller.stop()
        #expect(pictures.added.isEmpty)
    }

    @Test func outsideMeetOrWithoutWordFromTheExtensionTextDecides() async throws {
        let cases: [(DetectedCall, MeetShare?)] = [
            (DetectedCall(app: .zoom, title: "Pricing review", soundSources: ["us.zoom.xos"]), .nobody),
            (Self.call, nil),
        ]
        for (call, share) in cases {
            let looker = FakeLooker()
            let pictures = FakePictureStore()
            let shares = FakeShares()
            shares.set(share)
            looker.setLooks([
                ScreenLook(jpeg: Data([1]), text: "Dana Lee Mute"),
                ScreenLook(jpeg: Data([2]), text: Self.slide),
            ])
            let harness = harness(looker, pictures, shares: shares)
            _ = try await record(harness, call: call) { looker.calls.count >= 3 }
            #expect(pictures.added.map(\.0.text) == [Self.slide])
        }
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

    @Test func nothingIsPicturedOnceTheCallsAppLetsGoOfTheMicrophone() async throws {
        let looker = FakeLooker()
        let pictures = FakePictureStore()
        let harness = harness(looker, pictures)
        let controller = harness.makeController()
        controller.pictureInterval = .milliseconds(10)
        controller.callEndDelay = .seconds(60)
        controller.start()
        harness.watcher.report(Self.call)
        controller.record()
        #expect(await eventually { controller.isRecording })
        #expect(await eventually { looker.calls.count >= 2 })

        harness.watcher.report(nil)
        let looked = looker.calls.count
        looker.setLooks([ScreenLook(jpeg: Data([9]), text: Self.slide)])
        try await Task.sleep(for: .milliseconds(100))
        // One look may have begun before the microphone was let go.
        #expect(looker.calls.count <= looked + 1)
        #expect(pictures.added.isEmpty)

        harness.watcher.report(Self.call)
        #expect(await eventually { looker.calls.count > looked + 1 }, "Looking goes on when the call comes back")
        await controller.stop()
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
