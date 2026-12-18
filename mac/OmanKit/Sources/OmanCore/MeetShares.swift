import Foundation

/// Whether a screen is shared in a Google Meet or Teams call, as OmanAI's browser extension last said.
public enum MeetShare: String, Codable, Equatable, Sendable {
    /// No one shares.
    case nobody
    /// Someone else shares, so the call's window shows it.
    case others
    /// The person at this Mac shares a window or a browser tab. The extension sends pictures of it while OmanAI
    /// records.
    case ownWindowOrTab
    /// The person at this Mac shares the whole screen, or something the browser didn't name. Pictured as a window
    /// or tab is: it is what the others in the call see.
    case ownScreen

    /// The person at this Mac shares something, which the extension pictures.
    public var isOwn: Bool { self == .ownWindowOrTab || self == .ownScreen }

    /// Which share wins when several tabs say something: the person's own first.
    var weight: Int {
        switch self {
        case .ownScreen: 3
        case .ownWindowOrTab: 2
        case .others: 1
        case .nobody: 0
        }
    }
}

/// What the extension says about screen shares, and the pictures of the person's own share that it sends.
/// Implemented by `MeetShareLog`, beside the speech the extension reports.
public protocol MeetShareSource: Sendable {
    /// The share in the Meet calls open now, or nil when no Meet call has said anything for a while, as without the
    /// extension: then OmanAI goes by the text it reads in the call's window.
    func share(now: Date) -> MeetShare?
    /// The newest picture of the person's own share, when it came after `date` and is recent.
    func ownShareFrame(after date: Date?, now: Date) -> (jpeg: Data, at: Date)?
    /// Asks the extension for pictures of the person's own share while recording, or stops asking and deletes any
    /// kept.
    func setWantsFrames(_ wants: Bool, now: Date)
    /// The codes of the Meet calls whose pages said something lately, newest first: a call's page says something
    /// every few seconds.
    func meetingCodes(now: Date) -> [String]
}

extension MeetShareSource {
    public func meetingCodes(now: Date) -> [String] { [] }
}

/// The extension's word on shares, in files beside its speech: each Meet tab's share, the newest picture of the
/// person's own share, and whether OmanAI wants such pictures. The helper the browser starts writes the first two;
/// OmanAI writes the third. Nothing leaves the Mac.
public struct MeetShareLog: MeetShareSource {
    public let directory: URL
    /// A tab that said nothing for this long has left its call, or the extension stopped.
    public static let fresh: TimeInterval = 15
    /// A picture older than this is of a share that may have changed.
    public static let frameFresh: TimeInterval = 10
    /// How long a request for pictures lasts unless OmanAI repeats it, so a stopped OmanAI stops them.
    public static let wantFor: TimeInterval = 180
    /// The largest picture kept. The extension sends at most 1,920 pixels on the long edge.
    public static let largestFrame = 900_000

    public init(directory: URL) {
        self.directory = directory
    }

    /// Beside the speech the extension reports.
    public static var standard: MeetShareLog { MeetShareLog(directory: MeetSpeechLog.standard.directory) }

    private var stateURL: URL { directory.appendingPathComponent("share.json") }
    private var wantsURL: URL { directory.appendingPathComponent("share-wanted.json") }
    private static let framePrefix = "own-share-"

    struct TabState: Codable, Equatable {
        /// Nil while the tab can't tell yet, before it has seen any share.
        var share: MeetShare?
        var at: Date
        var meeting: String?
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

    func tabs() -> [String: TabState] {
        guard let data = try? Data(contentsOf: stateURL) else { return [:] }
        return (try? Self.decoder.decode([String: TabState].self, from: data)) ?? [:]
    }

    // MARK: Written by the helper

    /// Keeps one tab's share, nil while it can't tell, dropping tabs that went quiet. When no tab shares anything of
    /// the person's own any more, its pictures are deleted.
    public func setShare(_ share: MeetShare?, tab: String, meeting: String?, now: Date) throws {
        var tabs = tabs().filter { now.timeIntervalSince($0.value.at) < 60 }
        tabs[tab] = TabState(share: share, at: now, meeting: meeting)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encoder.encode(tabs).write(to: stateURL, options: .atomic)
        if !tabs.values.contains(where: { $0.share?.isOwn == true }) { deleteFrames() }
    }

    /// Whether the helper should take pictures of this tab's own share: OmanAI asked for them, and the tab last said
    /// the person shares something.
    public func wantsFrames(fromTab tab: String, now: Date) -> Bool {
        guard let until = wantedUntil(), until > now else { return false }
        guard let state = tabs()[tab], state.share?.isOwn == true else { return false }
        return now.timeIntervalSince(state.at) < Self.fresh
    }

    /// Keeps a picture of the person's own share in place of the last one. Anything that isn't a JPEG of a
    /// reasonable size is refused.
    @discardableResult
    public func keepFrame(_ jpeg: Data, fromTab tab: String, now: Date) throws -> Bool {
        guard wantsFrames(fromTab: tab, now: now), jpeg.count <= Self.largestFrame,
              jpeg.starts(with: [0xFF, 0xD8, 0xFF])
        else { return false }
        let name = Self.framePrefix + String(Int64((now.timeIntervalSince1970 * 1000).rounded())) + ".jpg"
        try jpeg.write(to: directory.appendingPathComponent(name), options: .atomic)
        deleteFrames(except: name)
        return true
    }

    private func frameNames() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasPrefix(Self.framePrefix) && $0.hasSuffix(".jpg") }
    }

    private func deleteFrames(except kept: String? = nil) {
        for name in frameNames() where name != kept {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private func wantedUntil() -> Date? {
        guard let data = try? Data(contentsOf: wantsURL) else { return nil }
        return (try? Self.decoder.decode([String: Date].self, from: data))?["until"]
    }

    // MARK: Read by OmanAI

    public func share(now: Date) -> MeetShare? {
        let current = tabs().values.filter { abs(now.timeIntervalSince($0.at)) < Self.fresh }
        return current.compactMap(\.share).max { $0.weight < $1.weight }
    }

    public func meetingCodes(now: Date) -> [String] {
        let current = tabs().values.filter { abs(now.timeIntervalSince($0.at)) < Self.fresh }
        var codes: [String] = []
        for tab in current.sorted(by: { $0.at > $1.at }) {
            if let code = tab.meeting, !code.isEmpty, !codes.contains(code) { codes.append(code) }
        }
        return codes
    }

    public func ownShareFrame(after date: Date?, now: Date) -> (jpeg: Data, at: Date)? {
        let newest = frameNames().compactMap { name -> (String, Date)? in
            let stamp = name.dropFirst(Self.framePrefix.count).dropLast(".jpg".count)
            return Double(stamp).map { (name, Date(timeIntervalSince1970: $0 / 1000)) }
        }.max { $0.1 < $1.1 }
        guard let (name, at) = newest, now.timeIntervalSince(at) < Self.frameFresh else { return nil }
        if let date, at <= date { return nil }
        guard let jpeg = try? Data(contentsOf: directory.appendingPathComponent(name)) else { return nil }
        return (jpeg, at)
    }

    public func setWantsFrames(_ wants: Bool, now: Date) {
        if wants {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? Self.encoder.encode(["until": now.addingTimeInterval(Self.wantFor)]).write(to: wantsURL, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: wantsURL)
            deleteFrames()
        }
    }
}

extension MeetMessages {
    /// The share a "share" message tells of, and the tab it came from. The extension says who presents, "none",
    /// "others" or "self", or "unknown" before its page has seen any share, and for the person's own share what the
    /// browser shares: "window", "browser" for a tab, or "monitor" for the whole screen.
    public static func share(in message: [String: Any]) -> (share: MeetShare?, tab: String, meeting: String?)? {
        guard message["type"] as? String == "share", let tab = tabKey(message["tab"]) else { return nil }
        let share: MeetShare?
        switch message["presenting"] as? String {
        case "unknown": share = nil
        case "none": share = .nobody
        case "others": share = .others
        case "self":
            let surface = message["surface"] as? String
            share = surface == "window" || surface == "browser" ? .ownWindowOrTab : .ownScreen
        default: return nil
        }
        let meeting = (message["meeting"] as? String).map { String($0.prefix(40)) }
        return (share, tab, meeting)
    }

    /// The JPEG in a "share-frame" message, sent as Base64, and the tab it came from.
    public static func shareFrame(in message: [String: Any]) -> (jpeg: Data, tab: String)? {
        guard message["type"] as? String == "share-frame", let tab = tabKey(message["tab"]),
              let text = message["jpeg"] as? String, text.count <= MeetShareLog.largestFrame * 4 / 3 + 4,
              let jpeg = Data(base64Encoded: text)
        else { return nil }
        return (jpeg, tab)
    }

    /// A browser tab's id, a number, as text. Anything else is refused.
    static func tabKey(_ value: Any?) -> String? {
        if let number = value as? NSNumber, number.doubleValue == number.doubleValue.rounded() {
            return String(number.int64Value)
        }
        return nil
    }
}
