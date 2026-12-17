import Foundation

/// A stretch in which Google Meet showed someone speaking, as OmanAI's Chrome extension saw it. Times are the Mac's
/// clock, so they line up with a recording's start.
public struct MeetSpeech: Codable, Equatable, Sendable {
    public var name: String
    public var start: Date
    public var end: Date
    /// The person at this Mac, whose words are already "You".
    public var isSelf: Bool
    /// The meeting's code, such as abc-defg-hij.
    public var meeting: String?

    public init(name: String, start: Date, end: Date, isSelf: Bool = false, meeting: String? = nil) {
        self.name = name
        self.start = start
        self.end = end
        self.isSelf = isSelf
        self.meeting = meeting
    }
}

/// Where the names come from: the speech the extension reported, and when it was last heard from.
public protocol MeetNameSource: Sendable {
    func speech(from start: Date, to end: Date) -> [MeetSpeech]
    /// When the extension last reached OmanAI, or nil when it never has.
    func lastHeard() -> Date?
}

extension MeetingSpeaker {
    /// A person the call named. Their name is the raw value, so an OmanAI that doesn't know names shows it as it is.
    /// Nil for a name that would read as You, Others or Speaker 1, 2, 3.
    public static func named(_ name: String) -> MeetingSpeaker? {
        let name = MeetNames.clean(name)
        guard !name.isEmpty else { return nil }
        let speaker = MeetingSpeaker(rawValue: name)
        let lower = name.lowercased()
        guard lower != MeetingSpeaker.you.rawValue, lower != MeetingSpeaker.others.rawValue,
              MeetingSpeaker(rawValue: lower).number == nil
        else { return nil }
        return speaker
    }

    /// Whether this is a person the call named, not You, Others or a numbered voice.
    public var isNamed: Bool { self != .you && self != .others && number == nil }

    /// The names of the people who spoke in these turns, in the order they first spoke, each once.
    public static func namedInOrder(_ turns: [MeetingTurn]) -> [String] {
        var seen = Set<MeetingSpeaker>()
        var names: [String] = []
        for turn in turns.sorted(by: { $0.start < $1.start }) where turn.speaker.isNamed {
            if seen.insert(turn.speaker).inserted { names.append(turn.speaker.name) }
        }
        return names
    }

    /// The speaker a name typed on the meeting page means: Others and Speaker 2 when those words are typed, else a
    /// person by the name as typed. Nil for an empty name, and for You, which is only ever the microphone.
    public static func typed(_ text: String) -> MeetingSpeaker? {
        let name = MeetNames.clean(text)
        let lower = name.lowercased()
        guard !name.isEmpty, lower != MeetingSpeaker.you.rawValue else { return nil }
        if lower == MeetingSpeaker.others.rawValue { return .others }
        let compact = lower.replacingOccurrences(of: " ", with: "")
        if let number = MeetingSpeaker(rawValue: compact).number { return .speaker(number) }
        return named(name)
    }
}

public enum MeetNames {
    /// Less shared time than this between a voice and a name is chance.
    static let least: TimeInterval = 2
    /// The share of a voice's named time one name must have to give it its name.
    static let share = 0.5
    /// Others, everyone when the voices couldn't be told apart, is named only when one person did nearly all the talking.
    static let othersShare = 0.8

    /// A name as Meet shows it, trimmed, with the labels Meet adds to it taken off.
    public static func clean(_ name: String) -> String {
        var name = name.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        for label in ["(Presentation)", "(presentation)", "(You)", "(you)"] where name.hasSuffix(label) {
            name = String(name.dropLast(label.count)).trimmingCharacters(in: .whitespaces)
        }
        return String(name.prefix(80))
    }

    /// The turns, with each of the others' voices named after the person Meet showed speaking for most of its time,
    /// when that person has at least half of it. A voice whose time no name clearly owns keeps its number. Two voices
    /// can get the same name, when the speaker split heard one person as two.
    public static func apply(_ speech: [MeetSpeech], to turns: [MeetingTurn], startedAt: Date) -> [MeetingTurn] {
        let others = speech.filter { !$0.isSelf && $0.end > $0.start }
        guard !others.isEmpty else { return turns }
        var overlap: [MeetingSpeaker: [String: TimeInterval]] = [:]
        for turn in turns where turn.speaker != .you && turn.end > turn.start {
            let start = startedAt.addingTimeInterval(turn.start)
            let end = startedAt.addingTimeInterval(turn.end)
            for stretch in others where stretch.start < end && stretch.end > start {
                let shared = min(stretch.end, end).timeIntervalSince(max(stretch.start, start))
                let name = clean(stretch.name)
                guard !name.isEmpty else { continue }
                overlap[turn.speaker, default: [:]][name, default: 0] += shared
            }
        }
        var names: [MeetingSpeaker: MeetingSpeaker] = [:]
        for (speaker, byName) in overlap {
            let total = byName.values.reduce(0, +)
            guard let best = byName.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }),
                  best.value >= least,
                  best.value >= total * (speaker == .others ? othersShare : share),
                  let named = MeetingSpeaker.named(best.key)
            else { continue }
            names[speaker] = named
        }
        guard !names.isEmpty else { return turns }
        return turns.map { turn in
            var turn = turn
            if let named = names[turn.speaker] { turn.speaker = named }
            return turn
        }
    }
}

/// Chrome's native messaging: each message is JSON after its length, four bytes in the Mac's byte order.
public enum NativeMessaging {
    /// Chrome sends at most 64 MB; the extension's messages are small, so anything larger is refused.
    public static let largest = 1_000_000

    public static func frame(_ message: Data) -> Data {
        var length = UInt32(message.count).littleEndian
        var data = Data(bytes: &length, count: 4)
        data.append(message)
        return data
    }

    /// Collects bytes as they come and hands out whole messages.
    public struct Reader: Sendable {
        private var buffer = Data()
        public private(set) var isBroken = false

        public init() {}

        public mutating func append(_ bytes: Data) -> [Data] {
            guard !isBroken else { return [] }
            buffer.append(bytes)
            var messages: [Data] = []
            while buffer.count >= 4 {
                let length = buffer.prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
                guard length <= NativeMessaging.largest else {
                    isBroken = true
                    buffer = Data()
                    return messages
                }
                guard buffer.count >= 4 + length else { break }
                messages.append(Data(buffer.dropFirst(4).prefix(length)))
                buffer = Data(buffer.dropFirst(4 + length))
            }
            return messages
        }
    }
}

/// The speech the extension reported, kept beside the database a file a day, and when it was last heard from. The
/// helper Chrome starts writes it; OmanAI reads it when a meeting's transcript is written. Nothing leaves the Mac.
public struct MeetSpeechLog: MeetNameSource {
    public let directory: URL
    /// Files older than this are deleted when the helper writes.
    public static let keep: TimeInterval = 7 * 86_400

    public init(directory: URL) {
        self.directory = directory
    }

    /// ~/Library/Application Support/oman/MeetSpeech, beside the database.
    public static var standard: MeetSpeechLog {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return MeetSpeechLog(directory: support.appendingPathComponent("oman/MeetSpeech", isDirectory: true))
    }

    private var heardURL: URL { directory.appendingPathComponent("heard.json") }

    private static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private func file(for date: Date) -> URL {
        directory.appendingPathComponent("speech-\(Self.day.string(from: date)).jsonl")
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }()

    public func append(_ speech: [MeetSpeech]) throws {
        guard !speech.isEmpty else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (url, items) in Dictionary(grouping: speech, by: { file(for: $0.start) }) {
            var lines = Data()
            for item in items {
                lines.append(try Self.encoder.encode(item))
                lines.append(0x0A)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: lines)
            } else {
                try lines.write(to: url, options: .atomic)
            }
        }
    }

    public func speech(from start: Date, to end: Date) -> [MeetSpeech] {
        guard end >= start else { return [] }
        // A stretch is filed by its start, so one that began the day before the window is looked for there too.
        var days: [URL] = []
        var day = start.addingTimeInterval(-86_400)
        while day <= end.addingTimeInterval(86_400) {
            let url = file(for: day)
            if !days.contains(url) { days.append(url) }
            day = day.addingTimeInterval(86_400)
        }
        var found: [MeetSpeech] = []
        for url in days {
            guard let data = try? Data(contentsOf: url) else { continue }
            for line in data.split(separator: 0x0A) {
                guard let item = try? Self.decoder.decode(MeetSpeech.self, from: Data(line)) else { continue }
                if item.start < end && item.end > start { found.append(item) }
            }
        }
        return found.sorted { $0.start < $1.start }
    }

    public func markHeard(at date: Date = Date()) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encoder.encode(["heard": date]).write(to: heardURL, options: .atomic)
    }

    public func lastHeard() -> Date? {
        guard let data = try? Data(contentsOf: heardURL) else { return nil }
        return (try? Self.decoder.decode([String: Date].self, from: data))?["heard"]
    }

    /// Deletes the days older than `keep`.
    public func prune(now: Date = Date()) {
        let oldest = "speech-\(Self.day.string(from: now.addingTimeInterval(-Self.keep))).jsonl"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in files where name.hasPrefix("speech-") && name < oldest {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }
}

/// What the helper Chrome starts makes of one message from the extension.
public enum MeetMessages {
    /// A stretch longer than this is a stuck indicator, not speech.
    static let longest: TimeInterval = 30 * 60

    /// The speech in a "speech" message, with anything malformed or implausible left out. Times are milliseconds
    /// since 1970.
    public static func speech(in message: [String: Any], now: Date = Date()) -> [MeetSpeech] {
        guard message["type"] as? String == "speech", let items = message["items"] as? [[String: Any]] else {
            return []
        }
        return items.prefix(500).compactMap { item in
            guard let rawName = item["name"] as? String,
                  let startMS = (item["start"] as? NSNumber)?.doubleValue,
                  let endMS = (item["end"] as? NSNumber)?.doubleValue
            else { return nil }
            let name = MeetNames.clean(rawName)
            let start = Date(timeIntervalSince1970: startMS / 1000)
            let end = Date(timeIntervalSince1970: endMS / 1000)
            guard !name.isEmpty, end > start, end.timeIntervalSince(start) <= longest,
                  abs(start.timeIntervalSince(now)) < 86_400
            else { return nil }
            let meeting = (item["meeting"] as? String).map { String($0.prefix(40)) }
            return MeetSpeech(name: name, start: start, end: end, isSelf: item["self"] as? Bool ?? false, meeting: meeting)
        }
    }
}

/// The helper Chrome starts for the extension: it answers a hello, keeps the speech it is sent, and keeps what it
/// is told about screen shares with the pictures of the person's own share.
public struct MeetHost: Sendable {
    public static let name = "com.romanbitca.oman.meet"
    public let log: MeetSpeechLog
    public let now: @Sendable () -> Date

    public init(log: MeetSpeechLog, now: @escaping @Sendable () -> Date = { Date() }) {
        self.log = log
        self.now = now
    }

    /// The reply to one message, or nil when it needs none.
    public func handle(_ message: Data) -> Data? {
        guard let object = try? JSONSerialization.jsonObject(with: message) as? [String: Any],
              let type = object["type"] as? String
        else { return nil }
        let date = now()
        try? log.markHeard(at: date)
        switch type {
        case "hello":
            log.prune(now: date)
            return try? JSONSerialization.data(withJSONObject: ["type": "hello", "app": "OmanAI"], options: .sortedKeys)
        case "speech":
            try? log.append(MeetMessages.speech(in: object, now: date))
            return nil
        case "share":
            guard let (share, tab, meeting) = MeetMessages.share(in: object) else { return nil }
            try? shares.setShare(share, tab: tab, meeting: meeting, now: date)
            let reply: [String: Any] = [
                "type": "share", "tab": object["tab"] ?? NSNull(), "frames": shares.wantsFrames(fromTab: tab, now: date),
            ]
            return try? JSONSerialization.data(withJSONObject: reply, options: .sortedKeys)
        case "share-frame":
            guard let (jpeg, tab) = MeetMessages.shareFrame(in: object) else { return nil }
            _ = try? shares.keepFrame(jpeg, fromTab: tab, now: date)
            return nil
        default:
            return nil
        }
    }

    /// Where the extension's word on screen shares is kept, beside the speech.
    public var shares: MeetShareLog { MeetShareLog(directory: log.directory) }

    /// Reads messages from standard input until Chrome closes it, and writes the replies to standard output.
    public func run() {
        var reader = NativeMessaging.Reader()
        let input = FileHandle.standardInput
        let output = FileHandle.standardOutput
        while true {
            let bytes = input.availableData
            if bytes.isEmpty { return }
            for message in reader.append(bytes) {
                if let reply = handle(message) { output.write(NativeMessaging.frame(reply)) }
            }
            if reader.isBroken { return }
        }
    }
}
