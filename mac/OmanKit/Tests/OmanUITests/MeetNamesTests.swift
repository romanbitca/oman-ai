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
        #expect(manifest["allowed_origins"] as? [String] == ["chrome-extension://eiopiopdklpnodiceiooakjabdicdiil/"])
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
        #expect(ChromeExtensionState.notInstalled.detail() == "Not installed. It puts names on Speaker 1, 2, 3 in Google Meet.")
        let detail = ChromeExtensionState.installed(lastHeard: heard).detail(now: heard.addingTimeInterval(120))
        #expect(detail.hasPrefix("Installed, last heard from 2 minutes ago."))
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
    @Test func offeredOnlyForAMeetCallWithNumberedSpeakersWhileTheExtensionIsMissing() {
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
    }
}
#endif
