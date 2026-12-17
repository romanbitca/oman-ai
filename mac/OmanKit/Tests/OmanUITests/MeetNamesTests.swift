import CryptoKit
import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// Names from Google Meet, through the Chrome extension, on the voices the speaker split found.
@Suite struct MeetNamesTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    static func said(_ name: String, _ from: TimeInterval, _ to: TimeInterval, isSelf: Bool = false) -> MeetSpeech {
        MeetSpeech(name: name, start: at(from), end: at(to), isSelf: isSelf)
    }

    static let turns = [
        MeetingTurn(start: 0, end: 3, speaker: .you, text: "Hi all."),
        MeetingTurn(start: 4, end: 10, speaker: .speaker(1), text: "Hello."),
        MeetingTurn(start: 11, end: 15, speaker: .speaker(2), text: "Morning."),
        MeetingTurn(start: 16, end: 20, speaker: .speaker(1), text: "Shall we?"),
    ]

    @Test func eachVoiceTakesTheNameMeetShowedWhileItSpoke() {
        let speech = [Self.said("Ana Lee", 3.8, 10.2), Self.said("Ben", 11, 15), Self.said("Ana Lee", 16, 19.5)]
        let named = MeetNames.apply(speech, to: Self.turns, startedAt: Self.start)
        #expect(named.map(\.speaker.name) == ["You", "Ana Lee", "Ben", "Ana Lee"])
        #expect(named.map(\.text) == Self.turns.map(\.text))
    }

    @Test func aVoiceNoNameClearlyOwnsKeepsItsNumber() {
        // Ben and Cleo each showed speaking for half of Speaker 2's time, and only a moment over Speaker 1's.
        let speech = [Self.said("Ben", 11, 13), Self.said("Cleo", 13, 15.2), Self.said("Ana", 4, 5)]
        let named = MeetNames.apply(speech, to: Self.turns, startedAt: Self.start)
        #expect(named.map(\.speaker.name) == ["You", "Speaker 1", "Ben", "Speaker 1"])
    }

    @Test func thePersonAtThisMacIsNeverGivenToAnotherVoice() {
        let speech = [Self.said("Roman", 4, 20, isSelf: true)]
        #expect(MeetNames.apply(speech, to: Self.turns, startedAt: Self.start) == Self.turns)
    }

    @Test func othersAreNamedOnlyWhenOnePersonDidNearlyAllTheTalking() {
        let others = [MeetingTurn(start: 0, end: 10, speaker: .others, text: "Long talk.")]
        let one = [Self.said("Ana", 0, 9), Self.said("Ben", 9, 10)]
        #expect(MeetNames.apply(one, to: others, startedAt: Self.start).map(\.speaker.name) == ["Ana"])
        let two = [Self.said("Ana", 0, 6), Self.said("Ben", 6, 10)]
        #expect(MeetNames.apply(two, to: others, startedAt: Self.start).map(\.speaker.name) == ["Others"])
    }

    @Test func oneVoiceHeardAsTwoGetsTheSameNameTwice() {
        let speech = [Self.said("Ana", 4, 15)]
        let named = MeetNames.apply(speech, to: Self.turns, startedAt: Self.start)
        #expect(named.map(\.speaker.name) == ["You", "Ana", "Ana", "Ana"])
    }

    @Test func namesThatWouldReadAsOmanAIsOwnAreLeftOut() {
        #expect(MeetingSpeaker.named("You") == nil)
        #expect(MeetingSpeaker.named("others") == nil)
        #expect(MeetingSpeaker.named("Speaker 1")?.name == "Speaker 1", "Spaced, it isn't a raw value of OmanAI's")
        #expect(MeetingSpeaker.named("speaker2") == nil)
        #expect(MeetingSpeaker.named("  ") == nil)
        #expect(MeetingSpeaker.named("Ana Lee (Presentation)")?.name == "Ana Lee")
        #expect(MeetingSpeaker.named("Ana")?.isNamed == true)
        #expect(MeetingSpeaker.speaker(1).isNamed == false)
        #expect(MeetingSpeaker.you.isNamed == false)
        let speech = [Self.said("You", 4, 20)]
        #expect(MeetNames.apply(speech, to: Self.turns, startedAt: Self.start) == Self.turns)
    }

    @Test func aMomentOfOverlapIsChance() {
        let speech = [Self.said("Ana", 9, 10.5)]
        #expect(MeetNames.apply(speech, to: Self.turns, startedAt: Self.start) == Self.turns)
    }

    @Test func eachOthersTurnTakesThePersonShownSpeakingThroughIt() {
        // Voices not told apart, so the page's showing names each turn: from a quarter second before it to a second
        // after it, as the page lags the sound.
        let turns = [
            MeetingTurn(start: 0, end: 4, speaker: .you, text: "Shall we start?"),
            MeetingTurn(start: 5, end: 10, speaker: .others, text: "Yes, the plan is ready."),
            MeetingTurn(start: 11, end: 14, speaker: .others, text: "I have a question."),
            MeetingTurn(start: 15, end: 16, speaker: .others, text: "Mm."),
            MeetingTurn(start: 18, end: 24, speaker: .others, text: "Both at once."),
        ]
        let speech = [
            Self.said("Ana", 5.4, 10.6), Self.said("Ben", 11.5, 14.2), Self.said("Ana", 18.2, 21), Self.said("Ben", 21, 24.5),
        ]
        let named = MeetNames.apply(speech, to: turns, startedAt: Self.start)
        #expect(named.map(\.speaker.name) == ["You", "Ana", "Ben", "Others", "Others"])
    }

    @Test func thePersonAtThisMacIsFoundWhenTheirTileIsNotMarked() {
        // The page showed the person at this Mac speaking through their own turns, under their name and unmarked,
        // a little late, so their showing runs into the next turn.
        let turns = [
            MeetingTurn(start: 0, end: 6, speaker: .you, text: "Let me share my screen."),
            MeetingTurn(start: 6.2, end: 7, speaker: .others, text: "Sure."),
            MeetingTurn(start: 9, end: 15, speaker: .you, text: "Here it is."),
        ]
        let speech = [Self.said("Dana", 0.4, 7.4), Self.said("Ana", 6.6, 7.6), Self.said("Dana", 9.3, 15.2)]
        let heard = HeardSpeakers(speech, startedAt: Self.start, you: turns.filter { $0.speaker == .you })
        #expect(heard.mine == ["Dana"])
        #expect(MeetNames.apply(speech, to: turns, startedAt: Self.start).map(\.speaker.name) == ["You", "Ana", "You"])
    }

    @Test func presentationTilesAndRedrawsAreNoSpeech() {
        // The page came back to the front at 10 and redrew every tile; only Ben went on speaking.
        let speech = [
            Self.said("Ana", 10, 11), Self.said("Ana Lee (Presentation)", 10, 14), Self.said("Dana (Your presentation)", 10, 14),
            Self.said("Ben", 10.1, 14.5), Self.said("Cleo", 10.1, 11.2),
        ]
        let heard = HeardSpeakers(speech, startedAt: Self.start, you: [])
        #expect(heard.stretches == [HeardSpeakers.Stretch(name: "Ben", start: 11.5, end: 14.5)])
        let turns = [MeetingTurn(start: 10, end: 14, speaker: .others, text: "Next slide, please.")]
        #expect(MeetNames.apply(speech, to: turns, startedAt: Self.start).map(\.speaker.name) == ["Ben"])
        #expect(MeetNames.isPresentation("Ana Lee (Presentation)"))
        #expect(MeetNames.isPresentation("Dana (Your presentation)"))
        #expect(!MeetNames.isPresentation("Ana Lee"))
    }

    @Test func aTurnTheSplitGaveTheWrongVoiceTakesThePersonShown() {
        let turns = [
            MeetingTurn(start: 0, end: 10, speaker: .speaker(1), text: "A long point."),
            MeetingTurn(start: 12, end: 20, speaker: .speaker(1), text: "Another long point."),
            MeetingTurn(start: 22, end: 26, speaker: .speaker(1), text: "A short reply."),
        ]
        let speech = [Self.said("Ana", 0.3, 10.5), Self.said("Ana", 12.4, 20.3), Self.said("Ben", 22.5, 26.4)]
        #expect(MeetNames.apply(speech, to: turns, startedAt: Self.start).map(\.speaker.name) == ["Ana", "Ana", "Ben"])
    }

    @Test func turnsNamedBeforeStayAsTheyAre() {
        let turns = [
            MeetingTurn(start: 0, end: 5, speaker: MeetingSpeaker(rawValue: "Ben"), text: "Named by the person."),
            MeetingTurn(start: 6, end: 9, speaker: .others, text: "Not yet named."),
        ]
        let speech = [Self.said("Ana", 0, 9.5)]
        #expect(MeetNames.apply(speech, to: turns, startedAt: Self.start).map(\.speaker.name) == ["Ben", "Ana"])
    }

    @Test func wordsNoVoiceTookGoToThePeopleShown() {
        // The split placed none of these words. Ana speaks, then Ben answers without a pause, and the page shows
        // each a little late: "Sounds" falls between them and goes with the nearest word the page placed.
        let others = [
            TimedWord("So", start: 1, end: 1.2), TimedWord("the", start: 1.3, end: 1.4), TimedWord("plan.", start: 1.5, end: 2),
            TimedWord("Sounds", start: 2.3, end: 2.6), TimedWord("good", start: 2.7, end: 3),
            TimedWord("to", start: 3.1, end: 3.2), TimedWord("me.", start: 3.3, end: 3.8),
            TimedWord("Unseen.", start: 9, end: 9.5),
        ]
        let speech = [Self.said("Ana", 1.5, 2.6), Self.said("Ben", 2.8, 4.3)]
        let turns = MeetingTurns.build(you: [], others: others, speech: speech, startedAt: Self.start)
        #expect(turns.map(\.speaker.name) == ["Ana", "Ben", "Others"])
        #expect(turns.map(\.text) == ["So the plan.", "Sounds good to me.", "Unseen."])
        #expect(MeetingTurns.build(you: [], others: others).map(\.speaker) == [.others, .others], "Without the page")
    }

    @Test func recentMeetingsTakeTheNamesTheyMissed() throws {
        let store = FakeMeetingStore()
        let now = Self.at(100_000)
        let since = now.addingTimeInterval(-MeetSpeechLog.keep)
        let turns = [
            MeetingTurn(start: 0, end: 5, speaker: .others, text: "Hello, all."),
            MeetingTurn(start: 6, end: 8, speaker: MeetingSpeaker(rawValue: "Ben"), text: "Hi."),
        ]
        let recent = Meeting(title: "Weekly", startedAt: Self.at(1000), endedAt: Self.at(1060), app: .meet)
        let zoom = Meeting(title: "Zoom call", startedAt: Self.at(2000), endedAt: Self.at(2060), app: .zoom)
        let old = Meeting(title: "Old", startedAt: Self.at(-8 * 86_400), endedAt: Self.at(-8 * 86_400 + 60), app: .meet)
        for meeting in [recent, zoom, old] {
            try store.saveMeeting(meeting)
            try store.setTurns(turns, ofMeeting: meeting.id)
        }
        let source = FakeMeetNames(relative: [
            MeetSpeech(name: "Ana", start: Date(timeIntervalSince1970: 0.3), end: Date(timeIntervalSince1970: 5.2)),
        ])
        #expect(MeetNames.nameAgain(in: store, from: source, since: since) == [recent.id])
        #expect(try store.turns(ofMeeting: recent.id).map(\.speaker.name) == ["Ana", "Ben"])
        #expect(try store.turns(ofMeeting: zoom.id) == turns)
        #expect(try store.turns(ofMeeting: old.id) == turns)
        #expect(MeetNames.nameAgain(in: store, from: source, since: since).isEmpty, "Once named, nothing changes")
    }
}

@Suite struct MeetSpeechLogTests {
    static func temporaryLog() -> MeetSpeechLog {
        MeetSpeechLog(directory: FileManager.default.temporaryDirectory.appendingPathComponent("meet-\(UUID().uuidString)"))
    }

    @Test func speechIsKeptAndFoundByTime() throws {
        let log = Self.temporaryLog()
        let start = MeetNamesTests.start
        try log.append([MeetNamesTests.said("Ana", 10, 20), MeetNamesTests.said("Ben", 100, 110)])
        try log.append([MeetNamesTests.said("Cleo", 30, 40, isSelf: true)])
        let found = log.speech(from: start, to: start.addingTimeInterval(50))
        #expect(found.map(\.name) == ["Ana", "Cleo"])
        #expect(found.last?.isSelf == true)
        #expect(found.first?.start == start.addingTimeInterval(10))
        #expect(log.speech(from: start.addingTimeInterval(200), to: start.addingTimeInterval(300)).isEmpty)
    }

    @Test func aStretchFiledTheDayBeforeIsFound() throws {
        let log = Self.temporaryLog()
        let midnight = Date(timeIntervalSince1970: 1_800_057_600) // 00:00 UTC
        try log.append([MeetSpeech(name: "Ana", start: midnight.addingTimeInterval(-5), end: midnight.addingTimeInterval(5))])
        #expect(log.speech(from: midnight, to: midnight.addingTimeInterval(60)).map(\.name) == ["Ana"])
    }

    @Test func whenTheExtensionWasLastHeardFrom() throws {
        let log = Self.temporaryLog()
        #expect(log.lastHeard() == nil)
        try log.markHeard(at: MeetNamesTests.start)
        #expect(log.lastHeard() == MeetNamesTests.start)
    }

    @Test func oldDaysAreDeleted() throws {
        let log = Self.temporaryLog()
        let now = MeetNamesTests.start
        try log.append([MeetSpeech(name: "Old", start: now.addingTimeInterval(-10 * 86_400), end: now.addingTimeInterval(-10 * 86_400 + 5))])
        try log.append([MeetSpeech(name: "New", start: now.addingTimeInterval(-60), end: now)])
        log.prune(now: now)
        let files = try FileManager.default.contentsOfDirectory(atPath: log.directory.path).filter { $0.hasPrefix("speech-") }
        #expect(files.count == 1)
        #expect(log.speech(from: now.addingTimeInterval(-120), to: now).map(\.name) == ["New"])
    }
}

@Suite struct MeetHostTests {
    @Test func messagesAreCutFromTheBytesHoweverTheyArrive() {
        let one = Data(#"{"type":"hello"}"#.utf8)
        let two = Data(#"{"type":"speech","items":[]}"#.utf8)
        let bytes = NativeMessaging.frame(one) + NativeMessaging.frame(two)
        var reader = NativeMessaging.Reader()
        var messages: [Data] = []
        for byte in bytes { messages += reader.append(Data([byte])) }
        #expect(messages == [one, two])
        #expect(NativeMessaging.frame(one).prefix(4) == Data([16, 0, 0, 0]))
    }

    @Test func aMessageTooLargeStopsTheReader() {
        var reader = NativeMessaging.Reader()
        #expect(reader.append(Data([0xFF, 0xFF, 0xFF, 0x7F, 1, 2])).isEmpty)
        #expect(reader.isBroken)
    }

    @Test func helloIsAnsweredAndSpeechKept() throws {
        let log = MeetSpeechLogTests.temporaryLog()
        let now = MeetNamesTests.start
        let host = MeetHost(log: log, now: { now })
        let reply = try #require(host.handle(Data(#"{"type":"hello","version":"1.0.0"}"#.utf8)))
        #expect(String(decoding: reply, as: UTF8.self) == #"{"app":"OmanAI","type":"hello"}"#)
        #expect(log.lastHeard() == now)
        let ms = now.timeIntervalSince1970 * 1000
        let speech: [String: Any] = [
            "type": "speech",
            "items": [
                ["name": " Ana Lee ", "start": ms, "end": ms + 4000, "self": false, "meeting": "abc-defg-hij"],
                ["name": "Too long", "start": ms, "end": ms + 3_600_000],
                ["name": "Backwards", "start": ms + 10, "end": ms],
                ["name": "", "start": ms, "end": ms + 1000],
                ["name": "Last year", "start": ms - 400 * 86_400_000, "end": ms - 400 * 86_400_000 + 1000],
                ["start": ms, "end": ms + 1000],
            ],
        ]
        #expect(host.handle(try JSONSerialization.data(withJSONObject: speech)) == nil)
        let kept = log.speech(from: now.addingTimeInterval(-60), to: now.addingTimeInterval(60))
        #expect(kept == [MeetSpeech(name: "Ana Lee", start: now, end: now.addingTimeInterval(4), meeting: "abc-defg-hij")])
        #expect(host.handle(Data("not json".utf8)) == nil)
    }
}

/// Screen shares, as the extension tells them, and the pictures of the person's own shared window or tab.
@Suite struct FileStampTests {
    @Test func aFileReplacedAtItsPathHasAnotherStamp() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("omanai-chrome")
        try Data("first".utf8).write(to: file)
        let first = try #require(FileStamp.of(file.path))
        #expect(FileStamp.of(file.path) == first, "The same file keeps its stamp")

        try Data("second".utf8).write(to: file, options: .atomic)
        #expect(FileStamp.of(file.path) != first, "A new file in its place")
        try FileManager.default.removeItem(at: file)
        #expect(FileStamp.of(file.path) == nil)
    }
}

@Suite struct MeetShareTests {
    private static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])

    private func handle(_ log: MeetSpeechLog, at date: Date, _ message: [String: Any]) throws -> [String: Any]? {
        let host = MeetHost(log: log, now: { date })
        guard let reply = host.handle(try JSONSerialization.data(withJSONObject: message)) else { return nil }
        return try JSONSerialization.jsonObject(with: reply) as? [String: Any]
    }

    private func share(_ tab: Int, _ presenting: String, surface: String? = nil) -> [String: Any] {
        var message: [String: Any] = ["type": "share", "tab": tab, "presenting": presenting, "meeting": "abc-defg-hij"]
        if let surface { message["surface"] = surface }
        return message
    }

    @Test func theShareOfEveryTabIsKeptAndTheWholeScreenWins() throws {
        let log = MeetSpeechLogTests.temporaryLog()
        let shares = MeetShareLog(directory: log.directory)
        let now = MeetNamesTests.start
        #expect(shares.share(now: now) == nil)

        let reply = try handle(log, at: now, share(7, "unknown"))
        #expect(reply?["type"] as? String == "share")
        #expect(reply?["tab"] as? Int == 7)
        #expect(reply?["frames"] as? Bool == false)
        #expect(shares.share(now: now) == nil, "A page that hasn't seen a share yet can't tell")

        _ = try handle(log, at: now, share(7, "others"))
        _ = try handle(log, at: now, share(8, "none"))
        #expect(shares.share(now: now) == .others)
        _ = try handle(log, at: now, share(8, "self", surface: "monitor"))
        #expect(shares.share(now: now) == .ownScreen)
        _ = try handle(log, at: now, share(8, "self"))
        #expect(shares.share(now: now) == .ownScreen, "A share the browser didn't name counts as the whole screen")
        _ = try handle(log, at: now, share(8, "self", surface: "browser"))
        #expect(shares.share(now: now) == .ownWindowOrTab)
        _ = try handle(log, at: now, share(8, "none"))
        _ = try handle(log, at: now, share(7, "none"))
        #expect(shares.share(now: now) == .nobody)
        #expect(shares.share(now: now.addingTimeInterval(16)) == nil, "Quiet tabs left their calls")

        #expect(try handle(log, at: now, ["type": "share", "tab": "7", "presenting": "none"]) == nil)
        #expect(try handle(log, at: now, ["type": "share", "tab": 7, "presenting": "everyone"]) == nil)
    }

    @Test func picturesOfTheOwnShareAreKeptOnlyWhileOmanAIAsks() throws {
        let log = MeetSpeechLogTests.temporaryLog()
        let shares = MeetShareLog(directory: log.directory)
        let now = MeetNamesTests.start
        let frame: [String: Any] = ["type": "share-frame", "tab": 7, "jpeg": Self.jpeg.base64EncodedString()]

        #expect(try handle(log, at: now, share(7, "self", surface: "window"))?["frames"] as? Bool == false)
        #expect(try handle(log, at: now, frame) == nil)
        #expect(shares.ownShareFrame(after: nil, now: now) == nil, "Not asked for")

        shares.setWantsFrames(true, now: now)
        #expect(try handle(log, at: now, share(7, "self", surface: "window"))?["frames"] as? Bool == true)
        #expect(try handle(log, at: now, share(9, "self", surface: "monitor"))?["frames"] as? Bool == true,
                "The whole screen is pictured too: it is what the call sees")
        _ = try handle(log, at: now, share(9, "none"))
        #expect(try handle(log, at: now, share(8, "others"))?["frames"] as? Bool == false)
        _ = try handle(log, at: now, frame)
        let kept = try #require(shares.ownShareFrame(after: nil, now: now))
        #expect(kept.jpeg == Self.jpeg)
        #expect(kept.at == now)
        #expect(shares.ownShareFrame(after: now, now: now) == nil, "Each picture is read once")
        #expect(shares.ownShareFrame(after: nil, now: now.addingTimeInterval(11)) == nil, "Old pictures are left")

        let later = now.addingTimeInterval(2)
        _ = try handle(log, at: later, share(7, "self", surface: "window"))
        _ = try handle(log, at: later, ["type": "share-frame", "tab": 7, "jpeg": Data("not a picture".utf8).base64EncodedString()])
        _ = try handle(log, at: later, ["type": "share-frame", "tab": 8, "jpeg": Self.jpeg.base64EncodedString()])
        #expect(shares.ownShareFrame(after: now, now: later) == nil, "Only a JPEG, and only from the sharing tab")
        _ = try handle(log, at: later, frame)
        #expect(shares.ownShareFrame(after: now, now: later)?.at == later)
        let names = try FileManager.default.contentsOfDirectory(atPath: log.directory.path)
        #expect(names.filter { $0.hasPrefix("own-share-") }.count == 1, "Only the newest picture is kept")

        _ = try handle(log, at: later, share(7, "none"))
        #expect(shares.ownShareFrame(after: nil, now: later) == nil, "Deleted when the share stops")
        _ = try handle(log, at: later, share(7, "self", surface: "window"))
        _ = try handle(log, at: later, frame)
        shares.setWantsFrames(false, now: later)
        #expect(shares.ownShareFrame(after: nil, now: later) == nil, "Deleted when OmanAI stops asking")
        #expect(try handle(log, at: later, share(7, "self", surface: "window"))?["frames"] as? Bool == false)
        shares.setWantsFrames(true, now: now)
        #expect(
            try handle(log, at: now.addingTimeInterval(181), share(7, "self", surface: "window"))?["frames"] as? Bool
                == false,
            "An ask OmanAI doesn't repeat runs out"
        )
    }
}

@Suite struct ChromeExtensionSetupTests {
    static func folders() throws -> (support: URL, bundled: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("chrome-\(UUID().uuidString)")
        let support = root.appendingPathComponent("Support")
        let bundled = root.appendingPathComponent("ChromeExtension")
        try FileManager.default.createDirectory(at: bundled, withIntermediateDirectories: true)
        try Data(#"{"version":"1.0.0"}"#.utf8).write(to: bundled.appendingPathComponent("manifest.json"))
        for folder in ["Google/Chrome", "com.ardia.browser/Chromium", "Mozilla"] {
            try FileManager.default.createDirectory(at: support.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        return (support, bundled)
    }

    @Test func theManifestIsWrittenForEachBrowserFoundAndTheExtensionCopied() throws {
        let (support, bundled) = try Self.folders()
        let setup = ChromeExtensionSetup(support: support, helper: URL(fileURLWithPath: "/Apps/OmanAI.app/Contents/MacOS/omanai-chrome"), bundled: bundled)
        #expect(!setup.isSetUp)
        let browsers = try setup.install()
        #expect(browsers.map(\.name) == ["Google Chrome", "Ardia", "Firefox"])
        let firefoxURL = support.appendingPathComponent("Mozilla/NativeMessagingHosts/com.romanbitca.oman.meet.json")
        let firefox = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: firefoxURL)) as? [String: Any])
        #expect(firefox["allowed_extensions"] as? [String] == ["meet@oman-ai.romanbitca.com"])
        #expect(firefox["allowed_origins"] == nil)
        let firefoxCopy = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: setup.firefoxFolder.appendingPathComponent("manifest.json"))) as? [String: Any]
        )
        #expect(firefoxCopy["version"] as? String == "1.0.0")
        #expect(setup.isSetUp)
        let url = support.appendingPathComponent("Google/Chrome/NativeMessagingHosts/com.romanbitca.oman.meet.json")
        let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(manifest["name"] as? String == "com.romanbitca.oman.meet")
        #expect(manifest["path"] as? String == "/Apps/OmanAI.app/Contents/MacOS/omanai-chrome")
        #expect(manifest["type"] as? String == "stdio")
        #expect(manifest["allowed_origins"] as? [String] == [
            "chrome-extension://eiopiopdklpnodiceiooakjabdicdiil/",
            "chrome-extension://agijkgcmlihbfpmnjknhmkljfdjdgmam/",
        ])
        #expect(!FileManager.default.fileExists(atPath: support.appendingPathComponent("Arc").path), "Only browsers that are here")
        #expect(FileManager.default.fileExists(atPath: setup.folder.appendingPathComponent("manifest.json").path))
    }

    @Test func refreshFollowsOmanAIOnceSetUpAndNeverBefore() throws {
        let (support, bundled) = try Self.folders()
        let before = ChromeExtensionSetup(support: support, helper: URL(fileURLWithPath: "/Old/omanai-chrome"), bundled: bundled)
        before.refresh()
        #expect(!before.isSetUp)
        try before.install()
        try Data(#"{"version":"1.1.0"}"#.utf8).write(to: bundled.appendingPathComponent("manifest.json"))
        let moved = ChromeExtensionSetup(support: support, helper: URL(fileURLWithPath: "/New/omanai-chrome"), bundled: bundled)
        moved.refresh()
        let url = support.appendingPathComponent("com.ardia.browser/Chromium/NativeMessagingHosts/com.romanbitca.oman.meet.json")
        let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(manifest["path"] as? String == "/New/omanai-chrome")
        let copied = try String(contentsOf: moved.folder.appendingPathComponent("manifest.json"), encoding: .utf8)
        #expect(copied.contains("1.1.0"))
    }

    @Test func firefoxGetsABackgroundScriptItsIDAndNoKey() throws {
        let chrome = Data(#"{"key":"abc","minimum_chrome_version":"116","background":{"service_worker":"background.js"},"version":"1.0.0"}"#.utf8)
        let firefox = try #require(
            JSONSerialization.jsonObject(with: ChromeExtensionSetup.firefoxManifest(from: chrome)) as? [String: Any]
        )
        #expect(firefox["key"] == nil)
        #expect(firefox["minimum_chrome_version"] == nil)
        #expect((firefox["background"] as? [String: Any])?["scripts"] as? [String] == ["background.js"])
        #expect((firefox["background"] as? [String: Any])?["service_worker"] == nil)
        let gecko = (firefox["browser_specific_settings"] as? [String: Any])?["gecko"] as? [String: Any]
        #expect(gecko?["id"] as? String == "meet@oman-ai.romanbitca.com")
        #expect(firefox["version"] as? String == "1.0.0")
    }

    @Test func theExtensionIDMatchesTheKeyInItsManifest() throws {
        // The id Chrome gives an extension loaded by hand comes from the key in its manifest.json.
        let manifestURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ChromeExtension/manifest.json")
        let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        let key = try #require((manifest["key"] as? String).flatMap { Data(base64Encoded: $0) })
        #expect(ChromeExtensionSetup.extensionIDs.first == ChromeIDTesting.id(ofKey: key))
    }
}

#if os(macOS)
@Suite struct ChromeExtensionStateTests {
    @Test func theRowSaysWhereTheExtensionStands() {
        #expect(ChromeExtensionState.of(isSetUp: false, lastHeard: nil) == .notInstalled)
        #expect(ChromeExtensionState.of(isSetUp: true, lastHeard: nil) == .waitingToLoad)
        let heard = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(ChromeExtensionState.of(isSetUp: false, lastHeard: heard) == .installed(lastHeard: heard))
        #expect(ChromeExtensionState.notInstalled.button == "Add to Chrome…")
        #expect(ChromeExtensionState.notInstalled.detail() == "Not installed.")
        let detail = ChromeExtensionState.installed(lastHeard: heard).detail(now: heard.addingTimeInterval(120))
        #expect(detail == "Installed, last heard from 2 minutes ago.")
        #expect(ChromeExtensionState.notInstalled.footer.hasSuffix("Nothing leaves this Mac."))
        #expect(ChromeExtensionState.waitingToLoad.footer.hasPrefix("To finish, open the browser's Extensions page"))
    }
}
#endif


enum ChromeIDTesting {
    /// Chrome's extension id: the first 16 bytes of the key's SHA-256, each half-byte written as a letter from a to p.
    static func id(ofKey key: Data) -> String {
        let digest = SHA256.hash(data: key).prefix(16)
        return String(digest.flatMap { byte in [byte >> 4, byte & 0x0F] }.map { Character(UnicodeScalar(UInt8(97) + $0)) })
    }
}

#if os(macOS)
@Suite struct MeetingNamesHintTests {
    @Test func offeredOnlyForAMeetOrTeamsCallWithNumberedSpeakersWhileTheExtensionIsMissing() {
        let meet = Meeting(title: "Review", startedAt: MeetNamesTests.start, app: .meet)
        let numbered = MeetNamesTests.turns
        let named = numbered.map { turn in
            var turn = turn
            if turn.speaker != .you { turn.speaker = MeetingSpeaker.named("Ana") ?? turn.speaker }
            return turn
        }
        #expect(MeetingNamesHint.applies(to: meet, turns: numbered, lastHeard: nil))
        #expect(!MeetingNamesHint.applies(to: meet, turns: numbered, lastHeard: MeetNamesTests.start))
        #expect(!MeetingNamesHint.applies(to: meet, turns: named, lastHeard: nil))
        let zoom = Meeting(title: "Review", startedAt: MeetNamesTests.start, app: .zoom)
        #expect(!MeetingNamesHint.applies(to: zoom, turns: numbered, lastHeard: nil))
        let teams = Meeting(title: "Review", startedAt: MeetNamesTests.start, app: .teams)
        #expect(MeetingNamesHint.applies(to: teams, turns: numbered, lastHeard: nil))
    }
}
#endif
