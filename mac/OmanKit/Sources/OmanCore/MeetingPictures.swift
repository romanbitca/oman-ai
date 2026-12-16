import Foundation

/// A picture of the call's window taken during a meeting, with the text Vision read in it. The picture itself stays
/// on the Mac that took it, and is deleted after the time Settings keeps pictures; its text stays with the meeting.
public struct MeetingPicture: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var meetingID: UUID
    /// Seconds from the meeting's start.
    public var at: TimeInterval
    public var text: String
    /// The JPEG's file name in the meeting's pictures folder, or nil once it was deleted or on another Mac.
    public var fileName: String?
    public var takenAt: Date

    public init(
        id: UUID = UUID(),
        meetingID: UUID,
        at: TimeInterval,
        text: String,
        fileName: String? = nil,
        takenAt: Date = Date()
    ) {
        self.id = id
        self.meetingID = meetingID
        self.at = at
        self.text = text
        self.fileName = fileName
        self.takenAt = takenAt
    }
}

/// Keeps the pictures of each meeting. Implemented by the database, with the JPEGs in a folder beside it.
public protocol MeetingPictureStore: Sendable {
    /// In the order they were taken.
    func pictures(ofMeeting id: UUID) throws -> [MeetingPicture]
    /// Saves the picture's row and, with `jpeg`, its file.
    func addPicture(_ picture: MeetingPicture, jpeg: Data?) throws
    /// Where a picture's file is, when it still has one.
    func pictureFile(_ picture: MeetingPicture) -> URL?
    /// Deletes the files of pictures taken before `date`, keeping their text. Returns how many were deleted.
    @discardableResult
    func deletePictureFiles(takenBefore date: Date) throws -> Int
    /// Puts these pictures' text in place of the meeting's, as when it comes from another Mac. Files here are kept.
    func setPictureTexts(_ pictures: [MeetingPicture], ofMeeting id: UUID) throws
    /// Deletes these pictures of the meeting, their files and their text, as when the turns they were taken in are
    /// deleted.
    func deletePictures(_ ids: Set<UUID>, ofMeeting id: UUID) throws
}

/// What a look at the call's window found.
public struct ScreenLook: Equatable, Sendable {
    public var jpeg: Data
    public var text: String

    public init(jpeg: Data, text: String) {
        self.jpeg = jpeg
        self.text = text
    }
}

/// Takes a picture of a call's window and reads its text, on the Mac. Implemented in SystemBridge with
/// ScreenCaptureKit and Vision.
public protocol CallWindowLooking: Sendable {
    /// Whether OmanAI may take pictures of other apps' windows: Screen Recording.
    var canLook: Bool { get }
    /// A picture of the window the call is in, or nil when there is none on screen.
    func look(at call: DetectedCall) async throws -> ScreenLook?
    /// The text in a picture of the person's own shared window or tab, which the browser extension sent.
    func text(inJPEG jpeg: Data) async throws -> String
}

/// How often pictures of the call's window are taken.
public enum MeetingPictureTiming: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Every 2 seconds, kept only when its text differs from the last one kept, so each slide is kept once.
    case whenChanged
    case every10Seconds
    case every30Seconds
    case everyMinute
    case off

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .whenChanged: "When the Screen Changes"
        case .every10Seconds: "Every 10 Seconds"
        case .every30Seconds: "Every 30 Seconds"
        case .everyMinute: "Every Minute"
        case .off: "Off"
        }
    }

    /// How long between looks; nil when off.
    public var interval: TimeInterval? {
        switch self {
        case .whenChanged: 2
        case .every10Seconds: 10
        case .every30Seconds: 30
        case .everyMinute: 60
        case .off: nil
        }
    }
}

/// How long pictures are kept. Their text stays as long as the meeting.
public enum MeetingPictureKeeping: String, Codable, CaseIterable, Sendable, Identifiable {
    case week
    case month
    case year
    case forever

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .week: "7 Days"
        case .month: "30 Days"
        case .year: "1 Year"
        case .forever: "Forever"
        }
    }

    /// Pictures taken before this are deleted; nil to keep every one.
    public func cutoff(now: Date) -> Date? {
        let days: Double
        switch self {
        case .week: days = 7
        case .month: days = 30
        case .year: days = 365
        case .forever: return nil
        }
        return now.addingTimeInterval(-days * 86_400)
    }
}

/// Which looks at the call's window are worth keeping.
public enum ScreenText {
    /// A window with fewer words, such as a grid of faces with their names, holds nothing to keep.
    public static let fewestWords = 20
    /// Pictures whose words overlap this much or more are the same slide.
    public static let sameSlide = 0.7

    public static func words(in text: String) -> Set<String> {
        Set(
            text.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count > 1 }
        )
    }

    /// Whether a look is kept: it has enough words, and with `whenChanged` they differ from the last kept look's.
    /// While the browser extension says a screen is shared, any word is enough.
    public static func isWorthKeeping(
        _ text: String, after last: String?, timing: MeetingPictureTiming, fewest: Int = fewestWords
    ) -> Bool {
        let now = words(in: text)
        guard now.count >= max(fewest, 1) else { return false }
        guard let last else { return true }
        let before = words(in: last)
        if timing != .whenChanged { return now != before }
        let shared = Double(now.intersection(before).count)
        let all = Double(now.union(before).count)
        return all == 0 || shared / all < sameSlide
    }

    /// Which turn each picture goes with, by the turn's index: the last turn that started at or before it, and the
    /// first turn for pictures taken before anyone spoke.
    public static func byTurn(_ pictures: [MeetingPicture], turns: [MeetingTurn]) -> [Int: [MeetingPicture]] {
        guard !pictures.isEmpty, !turns.isEmpty else { return [:] }
        var result: [Int: [MeetingPicture]] = [:]
        for picture in pictures.sorted(by: { $0.at < $1.at }) {
            let index = turns.lastIndex { $0.start <= picture.at } ?? 0
            result[index, default: []].append(picture)
        }
        return result
    }

    /// The pictures' text as lines for Claude: each picture's time, then what it shows.
    public static func transcriptLines(of pictures: [MeetingPicture]) -> String {
        pictures.filter { !$0.text.isEmpty }.map { picture in
            "[\(MeetingFormat.clock(picture.at))] Screen:\n\(picture.text)"
        }.joined(separator: "\n\n")
    }
}
