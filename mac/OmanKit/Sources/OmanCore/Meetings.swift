import Foundation

/// The app a call runs in, as the meetings list names it and draws its badge.
public struct MeetingApp: Hashable, Codable, Sendable, Identifiable {
    /// A short key, such as "meet", kept with the meeting.
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public static let meet = MeetingApp(id: "meet", name: "Google Meet")
    public static let teams = MeetingApp(id: "teams", name: "Microsoft Teams")
    public static let zoom = MeetingApp(id: "zoom", name: "Zoom")
    public static let slack = MeetingApp(id: "slack", name: "Slack")
    public static let faceTime = MeetingApp(id: "facetime", name: "FaceTime")
    public static let webex = MeetingApp(id: "webex", name: "Webex")
    /// No call app was found, so everything the Mac plays is recorded.
    public static let mac = MeetingApp(id: "mac", name: "This Mac")

    /// A call in a browser that nothing named, by the browser's name: "Safari", "Google Chrome".
    public static func browser(named name: String) -> MeetingApp {
        MeetingApp(id: browserID, name: name)
    }

    public static let browserID = "browser"

    /// The title a call gets when its window doesn't name it.
    public var untitledCall: String {
        self == .mac ? "Meeting" : "\(name) call"
    }
}

/// A call another app is in, as OmanAI notices it: the app uses the microphone, and for a browser one of its windows
/// shows a meeting, or something else says it is in one.
public struct DetectedCall: Equatable, Sendable {
    public let app: MeetingApp
    /// The call's name, from its window or its calendar event, when one gives it.
    public let title: String?
    /// The beginnings of the bundle identifiers whose sound is the call's, such as "com.google.Chrome", so that its
    /// helper processes count too.
    public let soundSources: [String]
    /// What says it is a call.
    public let evidence: CallEvidence

    public init(app: MeetingApp, title: String?, soundSources: [String], evidence: CallEvidence = .window) {
        self.app = app
        self.title = title
        self.soundSources = soundSources
        self.evidence = evidence
    }
}

/// How far along a meeting is.
public enum MeetingState: String, Codable, Sendable {
    /// Its sound is being recorded.
    case recording
    /// The call ended and its transcript is being written, or waits for the speech model.
    case transcribing
    case ready
    /// No transcript could be written. The sound is kept, so it can be tried again.
    case failed
}

public struct Meeting: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var startedAt: Date
    /// Nil while it is recorded.
    public var endedAt: Date?
    public var app: MeetingApp?
    public var folderID: UUID?
    public var state: MeetingState
    /// Why no transcript could be written, as a sentence for the person.
    public var problem: String?
    /// The repeating Google Calendar event its event is one of, by that event's id, or nil when it had none or none
    /// was found. Saving a meeting without one keeps the one saved.
    public var calendarSeries: String?

    public init(
        id: UUID = UUID(),
        title: String,
        startedAt: Date,
        endedAt: Date? = nil,
        app: MeetingApp? = nil,
        folderID: UUID? = nil,
        state: MeetingState = .ready,
        problem: String? = nil,
        calendarSeries: String? = nil
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.app = app
        self.folderID = folderID
        self.state = state
        self.problem = problem
        self.calendarSeries = calendarSeries
    }

    /// How long it ran, or has run until `now` while it is recorded.
    public func duration(now: Date = Date()) -> TimeInterval {
        max((endedAt ?? now).timeIntervalSince(startedAt), 0)
    }
}

public struct MeetingFolder: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var createdAt: Date
    /// Where the person put it among the folders, from 0, or nil until they first move one.
    public var position: Int?

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date(), position: Int? = nil) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.position = position
    }

    /// The folders after moving those at `offsets` to before the one at `destination`, as a list's drag gives them,
    /// each with its new place. Moving folders to where they are changes nothing.
    public static func moving(_ folders: [MeetingFolder], from offsets: IndexSet, to destination: Int) -> [MeetingFolder] {
        let moved = folders.indices.filter { offsets.contains($0) }.map { folders[$0] }
        let rest = folders.indices.filter { !offsets.contains($0) }.map { folders[$0] }
        let place = folders.indices.filter { $0 < destination && !offsets.contains($0) }.count
        let order = Array(rest[..<place]) + moved + Array(rest[place...])
        guard order.map(\.id) != folders.map(\.id) else { return folders }
        return order.enumerated().map { index, folder in
            var placed = folder
            placed.position = index
            return placed
        }
    }
}

/// Who said a turn: the person, from their microphone, and the others on the call, from the call's sound. The others
/// are Speaker 1, 2, 3 in the order they first spoke, or all "Others" when their voices couldn't be told apart.
public struct MeetingSpeaker: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let you = MeetingSpeaker(rawValue: "you")
    public static let others = MeetingSpeaker(rawValue: "others")

    /// The nth voice in the call's sound, counted from 1.
    public static func speaker(_ number: Int) -> MeetingSpeaker {
        MeetingSpeaker(rawValue: "speaker\(number)")
    }

    /// Which voice this is, for Speaker 1, 2, 3; nil for You and Others.
    public var number: Int? {
        guard rawValue.hasPrefix("speaker") else { return nil }
        return Int(rawValue.dropFirst("speaker".count)).flatMap { $0 > 0 ? $0 : nil }
    }

    public var name: String {
        switch self {
        case .you: "You"
        case .others: "Others"
        default: number.map { "Speaker \($0)" } ?? rawValue
        }
    }
}

/// What one side said without a long pause, with when it began and ended, in seconds from the meeting's start.
public struct MeetingTurn: Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public var speaker: MeetingSpeaker
    public var text: String

    public init(start: TimeInterval, end: TimeInterval, speaker: MeetingSpeaker, text: String) {
        self.start = start
        self.end = end
        self.speaker = speaker
        self.text = text
    }
}

/// A word the speech model heard, with when, in seconds.
public struct TimedWord: Equatable, Sendable {
    public var text: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(_ text: String, start: TimeInterval, end: TimeInterval) {
        self.text = text
        self.start = start
        self.end = end
    }

    public func shifted(by seconds: TimeInterval) -> TimedWord {
        TimedWord(text, start: start + seconds, end: end + seconds)
    }
}

/// Words from the two sides, made into turns.
public enum MeetingTurns {
    /// A pause this long starts a new turn, even when the same side goes on.
    public static let pause: TimeInterval = 1.5
    /// A turn that has run this long ends at its next full stop, so a long stretch of talk reads in paragraphs.
    public static let longTurn: TimeInterval = 60

    /// Each side is cut into turns at its pauses, and the turns of both are put in the order they began. When both
    /// begin together, the person's comes first. With `voices`, the stretches of the call's sound in which each
    /// other voice spoke, the others' words are told apart as Speaker 1, 2, 3. With `speech`, who the call's page
    /// showed speaking from the browser extension, the words no voice took go to those people by name.
    public static func build(
        you: [TimedWord], others: [TimedWord], voices: [VoiceStretch] = [], speech: [MeetSpeech] = [],
        startedAt: Date? = nil
    ) -> [MeetingTurn] {
        var all = turns(of: MeetingEcho.remove(from: you, heard: others), speaker: .you)
        let heard = startedAt.flatMap { speech.isEmpty ? nil : HeardSpeakers(speech, startedAt: $0, you: all) }
        for (speaker, words) in MeetingVoices.split(others, by: voices) {
            if speaker == .others, let heard, !heard.stretches.isEmpty {
                for (person, part) in heard.split(words) { all += turns(of: part, speaker: person) }
            } else {
                all += turns(of: words, speaker: speaker)
            }
        }
        return all.enumerated().sorted { first, second in
            if first.element.start != second.element.start { return first.element.start < second.element.start }
            if first.element.speaker != second.element.speaker { return first.element.speaker == .you }
            return first.offset < second.offset
        }.map(\.element)
    }

    /// The turns, with every one `speaker` said given to `name` instead, as when the person names a voice. Two voices
    /// given one name become one person; their turns stay as they were cut.
    public static func renaming(_ speaker: MeetingSpeaker, to name: MeetingSpeaker, in turns: [MeetingTurn]) -> [MeetingTurn] {
        turns.map { turn in
            var turn = turn
            if turn.speaker == speaker { turn.speaker = name }
            return turn
        }
    }

    /// The turns with the person's own words, such as names, written their way, as a dictation writes them: what a
    /// model wrote for one before, or a close spelling of it. Anyone's turns, since anyone can say them.
    public static func spelling(_ turns: [MeetingTurn], words: [String], heard: [String: [String]]) -> [MeetingTurn] {
        guard words.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return turns }
        return turns.map { turn in
            var turn = turn
            turn.text = DictationText.applying(words, heard: heard, to: turn.text)
            return turn
        }
    }

    static func turns(of words: [TimedWord], speaker: MeetingSpeaker) -> [MeetingTurn] {
        var turns: [MeetingTurn] = []
        var current: [TimedWord] = []
        func flush() {
            guard let first = current.first, let last = current.last else { return }
            let text = current.map(\.text).joined(separator: " ")
            turns.append(MeetingTurn(start: first.start, end: last.end, speaker: speaker, text: text))
            current = []
        }
        for word in words.sorted(by: { $0.start < $1.start }) where !word.text.isEmpty {
            if let first = current.first, let last = current.last {
                let paused = word.start - last.end >= pause
                let sentenceEnded = last.text.last.map { ".?!".contains($0) } ?? false
                if paused || (last.end - first.start >= longTurn && sentenceEnded) {
                    flush()
                }
            }
            current.append(word)
        }
        flush()
        return turns
    }
}

/// How a transcript is copied.
public enum MeetingCopyStyle: String, CaseIterable, Sendable {
    /// The title and date, then each turn with its time and who said it.
    case full
    /// The title and date, then each turn with who said it.
    case withoutTimes
    /// The words alone, a paragraph a turn.
    case textOnly
}

public enum MeetingTranscript {
    /// The transcript as text to paste. `heading` is the meeting's title and when it was, line by line.
    public static func text(of turns: [MeetingTurn], style: MeetingCopyStyle, heading: [String] = []) -> String {
        let body: [String] = turns.map { turn in
            switch style {
            case .full: "[\(MeetingFormat.clock(turn.start))] \(turn.speaker.name): \(turn.text)"
            case .withoutTimes: "\(turn.speaker.name): \(turn.text)"
            case .textOnly: turn.text
            }
        }
        let top = style == .textOnly ? "" : heading.filter { !$0.isEmpty }.joined(separator: "\n")
        return ([top] + body).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

public enum MeetingFormat {
    /// A time into the meeting: "04:12", or "1:02:09" from the first hour on.
    public static func clock(_ seconds: TimeInterval) -> String {
        let whole = max(Int(seconds.rounded(.down)), 0)
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        let rest = whole % 60
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return hours > 0 ? "\(hours):\(two(minutes)):\(two(rest))" : "\(two(minutes)):\(two(rest))"
    }

    /// How long a meeting ran: "28 min", "1 h 12 min", or "under a minute".
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        guard minutes > 0 else { return "under a minute" }
        guard minutes >= 60 else { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}

/// Where live text cuts the sound it reads, so that no word is cut in two.
public enum MeetingAudioCut {
    /// The start of the quietest tenth of a second in the last `within` seconds of `samples`, at 16,000 a second.
    public static func quietestPoint(in samples: [Float], sampleRate: Double = 16_000, within: TimeInterval = 2) -> Int {
        let step = max(Int(sampleRate / 10), 1)
        guard samples.count > step else { return samples.count }
        let from = max(samples.count - Int(within * sampleRate), 0)
        var best = samples.count
        var quietest = Float.greatestFiniteMagnitude
        var start = from
        while start + step <= samples.count {
            var sum: Float = 0
            for index in start..<(start + step) {
                sum += samples[index] * samples[index]
            }
            if sum < quietest {
                quietest = sum
                best = start
            }
            start += step / 2
        }
        return best
    }
}

/// What the person keeps about their meetings. Only text is kept: the sound is deleted once its transcript is saved.
public protocol MeetingStore: Sendable {
    /// Newest first, without their turns.
    func meetings() throws -> [Meeting]
    func meeting(id: UUID) throws -> Meeting?
    /// Adds the meeting, or changes everything but its turns.
    func saveMeeting(_ meeting: Meeting) throws
    func deleteMeeting(id: UUID) throws
    /// In the order they were said.
    func turns(ofMeeting id: UUID) throws -> [MeetingTurn]
    /// Puts these turns in place of the meeting's.
    func setTurns(_ turns: [MeetingTurn], ofMeeting id: UUID) throws
    /// The meetings with these words in their turns, for search.
    func meetingIDs(saying text: String) throws -> Set<UUID>
    /// The first turn with these words in each meeting that has one, for the line a search shows under the meeting.
    func firstTurns(saying text: String) throws -> [UUID: MeetingTurn]
    /// In the order the person put them, then those not yet moved in the order they were made.
    func meetingFolders() throws -> [MeetingFolder]
    func saveMeetingFolder(_ folder: MeetingFolder) throws
    /// The folder's meetings stay, in no folder.
    func deleteMeetingFolder(id: UUID) throws
    /// How long the person and everyone together talked in each meeting that has turns, for the window's numbers.
    func talkByMeeting() throws -> [UUID: MeetingTalk]
    /// The people the call named as speakers in each meeting, in the order they first spoke, for the lists. You,
    /// Others and the numbered voices are left out, and so are meetings with none.
    func speakerNamesByMeeting() throws -> [UUID: [String]]
}

extension MeetingStore {
    /// Reads the turns of each meeting found. The database finds the turns in one query instead.
    public func firstTurns(saying text: String) throws -> [UUID: MeetingTurn] {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return [:] }
        var found: [UUID: MeetingTurn] = [:]
        for id in try meetingIDs(saying: words) {
            if let turn = try turns(ofMeeting: id).first(where: { $0.text.localizedCaseInsensitiveContains(words) }) {
                found[id] = turn
            }
        }
        return found
    }

    /// Reads each meeting's turns. The database sums them in one query instead.
    public func talkByMeeting() throws -> [UUID: MeetingTalk] {
        var talk: [UUID: MeetingTalk] = [:]
        for meeting in try meetings() {
            let turns = try turns(ofMeeting: meeting.id)
            if !turns.isEmpty { talk[meeting.id] = MeetingTalk.of(turns) }
        }
        return talk
    }

    /// Reads each meeting's turns. The database reads only the speakers, in one query.
    public func speakerNamesByMeeting() throws -> [UUID: [String]] {
        var names: [UUID: [String]] = [:]
        for meeting in try meetings() {
            let named = MeetingSpeaker.namedInOrder(try turns(ofMeeting: meeting.id))
            if !named.isEmpty { names[meeting.id] = named }
        }
        return names
    }
}

/// How long the person, and everyone together, talked in a meeting: the length of the turns, so silence doesn't count,
/// as talk time counts it.
public struct MeetingTalk: Equatable, Sendable {
    public var you: TimeInterval
    public var all: TimeInterval

    public init(you: TimeInterval, all: TimeInterval) {
        self.you = you
        self.all = all
    }

    public static func of(_ turns: [MeetingTurn]) -> MeetingTalk {
        var talk = MeetingTalk(you: 0, all: 0)
        for turn in turns {
            let seconds = max(turn.end - turn.start, 0)
            talk.all += seconds
            if turn.speaker == .you { talk.you += seconds }
        }
        return talk
    }
}

/// How loud each side of a recording is now, from 0 to 1.
public struct MeetingLevels: Equatable, Sendable {
    public var you: Float
    public var others: Float

    public init(you: Float = 0, others: Float = 0) {
        self.you = you
        self.others = others
    }
}

/// A stretch of one side's sound, for live text: 16,000 samples a second, starting `start` seconds after the
/// recording began.
public struct MeetingAudioChunk: Equatable, Sendable {
    public var start: TimeInterval
    public var samples: [Float]

    public init(start: TimeInterval, samples: [Float]) {
        self.start = start
        self.samples = samples
    }
}

/// The two sides of a recorded meeting, as sound files kept until its transcript is saved.
public struct MeetingSound: Equatable, Sendable {
    public var you: URL?
    public var others: URL?
    /// The longer side's length, in seconds.
    public var duration: TimeInterval

    public init(you: URL?, others: URL?, duration: TimeInterval) {
        self.you = you
        self.others = others
        self.duration = duration
    }
}

/// Records a meeting's two sides: the microphone and the call's sound. Implemented in OmanSpeech.
@MainActor
public protocol MeetingRecording: AnyObject {
    /// Whether another app's sound can be recorded here: macOS 14.4 or later.
    var canRecord: Bool { get }
    /// Starts writing the microphone and the sound of the processes whose bundle identifiers begin with one of
    /// `soundSources`, or everything the Mac plays when there are none. With `keepsLiveAudio`, the newest sound is kept
    /// in memory too, for live text. Throws when neither side can be recorded.
    func start(meetingID: UUID, soundSources: [String], keepsLiveAudio: Bool) throws
    var levels: MeetingLevels { get }
    /// Why one side isn't being recorded, as a sentence for the person, or nil when both are.
    var problem: String? { get }
    /// Each side's sound since the last time, up to a quiet moment, or all of it when `final`.
    func takeLiveAudio(final: Bool) -> [MeetingSpeaker: MeetingAudioChunk]
    /// Stops and closes the files.
    func stop() async
    /// A meeting's sound files, repaired if OmanAI quit while recording; nil when there are none.
    func sound(of meetingID: UUID) -> MeetingSound?
    /// Deletes a meeting's sound, once its transcript is saved.
    func deleteSound(of meetingID: UUID)
}

/// Notices calls. Implemented in OmanSpeech, from which apps use the microphone.
@MainActor
public protocol CallWatching: AnyObject {
    /// Called with the call when one starts or its name is found, and with nil when no app uses the microphone for
    /// a call any more.
    var onChange: (@MainActor (DetectedCall?) -> Void)? { get set }
    /// What else tells which call a browser that uses the microphone is in, when none of its windows says: asked
    /// while one does.
    var clues: (@MainActor () -> BrowserCallClues)? { get set }
    func start()
    func stop()
}

/// Writes down what was said in a meeting. Implemented by the speech service, with Parakeet TDT v2.
public protocol MeetingTranscribing: Sendable {
    /// The words in a recorded side, with their times from the file's start.
    func words(inFile url: URL) async throws -> [TimedWord]
    /// The words in a stretch of sound at 16,000 samples a second, with their times from its start.
    func words(in samples: [Float]) async throws -> [TimedWord]
}

/// Everything meetings need, in builds that can record them.
@MainActor
public struct MeetingServices {
    public let store: any MeetingStore
    public let recorder: any MeetingRecording
    public let watcher: (any CallWatching)?
    public let transcriber: any MeetingTranscribing
    /// Keeps each meeting's chats.
    public let chats: (any MeetingChatStore)?
    /// Answers questions about a meeting, through Claude.
    public let chat: (any MeetingChatting)?
    /// Writes the meetings' Markdown files into the export folder chosen in Settings.
    public let exporter: MeetingExporter?
    /// Tells the voices in the call's sound apart, as Speaker 1, 2, 3. Without it, they are all Others.
    public let voices: (any MeetingVoiceSplitting)?
    /// Keeps the pictures of the call's window, and their text.
    public let pictures: (any MeetingPictureStore)?
    /// Takes those pictures. Without it, or without Screen Recording, none are taken.
    public let looker: (any CallWindowLooking)?
    /// Who Google Meet showed speaking, from OmanAI's Chrome extension, to name Speaker 1, 2, 3.
    public let names: (any MeetNameSource)?
    /// When a screen is shared in a Meet call, and pictures of the person's own shared window or tab, from the same
    /// extension. Without it, the text read in the call's window decides which pictures are kept.
    public let shares: (any MeetShareSource)?

    public init(
        store: any MeetingStore,
        recorder: any MeetingRecording,
        watcher: (any CallWatching)?,
        transcriber: any MeetingTranscribing,
        chats: (any MeetingChatStore)? = nil,
        chat: (any MeetingChatting)? = nil,
        exporter: MeetingExporter? = nil,
        voices: (any MeetingVoiceSplitting)? = nil,
        pictures: (any MeetingPictureStore)? = nil,
        looker: (any CallWindowLooking)? = nil,
        names: (any MeetNameSource)? = nil,
        shares: (any MeetShareSource)? = nil
    ) {
        self.store = store
        self.recorder = recorder
        self.watcher = watcher
        self.transcriber = transcriber
        self.chats = chats
        self.chat = chat
        self.exporter = exporter
        self.voices = voices
        self.pictures = pictures
        self.looker = looker
        self.names = names
        self.shares = shares
    }
}

/// What happens when OmanAI notices a call.
public enum MeetingCallStart: String, Codable, CaseIterable, Sendable, Identifiable {
    /// A small window in the corner offers to record.
    case ask
    case recordRightAway
    case doNothing

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ask: "Ask Me"
        case .recordRightAway: "Record Right Away"
        case .doNothing: "Do Nothing"
        }
    }
}

/// Which corner of the screen the call's window shows in.
public enum MeetingCardCorner: String, Codable, CaseIterable, Sendable, Identifiable {
    case bottomRight
    /// Under the menu bar, where the panel opens.
    case topRight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bottomRight: "Bottom Right"
        case .topRight: "Top Right"
        }
    }
}

/// What the meeting item in the menu bar, beside OmanAI's icon, says about the next call today.
public enum MeetingMenuBarDisplay: String, Codable, CaseIterable, Sendable, Identifiable {
    /// "Design sync in 25 min".
    case titleAndTime
    /// "in 25 min".
    case timeOnly
    /// No second item in the menu bar.
    case off

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .titleAndTime: "Title and Time"
        case .timeOnly: "Time Only"
        case .off: "Off"
        }
    }
}

/// When a call's recording stops by itself, once the call's app no longer uses the microphone. A call app that restarts
/// its sound takes a moment, so the call isn't over at once.
public enum MeetingAutoStop: String, Codable, CaseIterable, Sendable, Identifiable {
    case after10Seconds
    case after30Seconds
    case after1Minute
    /// The recording goes on until it is stopped by hand.
    case never

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .after10Seconds: "After 10 Seconds"
        case .after30Seconds: "After 30 Seconds"
        case .after1Minute: "After 1 Minute"
        case .never: "Never"
        }
    }

    /// How long the call's app goes without the microphone before the call counts as over. With Never the call
    /// still ends, after 30 seconds, for the window that offered to record it.
    public var seconds: Int {
        switch self {
        case .after10Seconds: 10
        case .after30Seconds, .never: 30
        case .after1Minute: 60
        }
    }
}

/// How the menu bar shows that a meeting is being recorded: in red beside OmanAI's icon, or on the icon itself when
/// the meeting item is off or has no room.
public enum MeetingRecordingLook: String, Codable, CaseIterable, Sendable, Identifiable {
    /// A white dot and how long: "● 12:48".
    case dotAndTime
    /// The dot alone.
    case dotOnly
    /// How long alone: "12:48".
    case timeOnly
    /// Nothing: the menu bar looks as it does when nothing is recorded.
    case off

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dotAndTime: "Dot and Time"
        case .dotOnly: "Dot Only"
        case .timeOnly: "Time Only"
        case .off: "Off"
        }
    }

    /// Whether the red sign has the dot, which is OmanAI's wave on the icon.
    public var showsDot: Bool { self == .dotAndTime || self == .dotOnly }

    /// Whether the red sign says how long the recording has run.
    public var showsTime: Bool { self == .dotAndTime || self == .timeOnly }
}

/// When a meeting's words are written.
public enum MeetingTextTiming: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Once the call ends: nothing reads the sound while the call runs.
    case afterCall
    /// During the call too, every few seconds. The transcript is written again from the whole sound at the end.
    case live

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .afterCall: "After the Call"
        case .live: "Live"
        }
    }
}

/// Which apps hold calls, and how their windows name them.
public enum CallApps {
    /// Apps that are in a call whenever they use the microphone, by the start of their bundle identifier.
    public static let callApps: [(bundlePrefix: String, app: MeetingApp)] = [
        ("us.zoom", .zoom),
        ("com.microsoft.teams", .teams),
        ("com.tinyspeck.slackmacgap", .slack),
        ("com.apple.FaceTime", .faceTime),
        ("Cisco-Systems.Spark", .webex),
        ("com.webex", .webex),
    ]

    /// Browsers, in which a call is a meeting page: Google Meet or Teams on the web.
    public static let browsers: [String] = [
        "com.google.Chrome", "com.microsoft.edgemac", "company.thebrowser.Browser", "com.brave.Browser",
        "com.apple.Safari", "org.mozilla.firefox", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
        "company.thebrowser.dia", "com.ardia.browser", "org.chromium.Chromium", "ai.perplexity.comet",
        "com.pushplaylabs.sidekick", "com.kagi.kagimacOS", "app.zen-browser.zen", "net.waterfox.waterfox",
        "org.torproject.torbrowser", "com.naver.Whale", "ru.yandex.desktop.yandex-browser",
    ]

    /// Safari plays and hears through WebKit's own processes.
    public static let safariSound = "com.apple.WebKit"

    public static func callApp(forBundleID id: String) -> (bundlePrefix: String, app: MeetingApp)? {
        callApps.first { id.hasPrefix($0.bundlePrefix) }
    }

    /// The browser a process belongs to: Chrome's helpers count as Chrome.
    public static func browser(forBundleID id: String) -> String? {
        if id.hasPrefix(safariSound) { return "com.apple.Safari" }
        return browsers.first { id.hasPrefix($0) }
    }

    /// The meeting a window's title shows, with the meeting's name when it has one: "Meet - Weekly sync" or
    /// "Weekly sync | Microsoft Teams". Nil for a window that isn't a meeting.
    public static func meeting(inWindowTitle raw: String) -> (app: MeetingApp, title: String?)? {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Some browsers add their own name, or the profile's, after the page's title.
        for suffix in [" - Google Chrome", " - Microsoft Edge", " - Brave", " - Arc"] where title.hasSuffix(suffix) {
            title = String(title.dropLast(suffix.count))
        }
        for prefix in ["Meet - ", "Meet – ", "Meet — "] where title.hasPrefix(prefix) {
            return (.meet, meetName(String(title.dropFirst(prefix.count))))
        }
        for suffix in [" - Google Meet", " – Google Meet", " — Google Meet"] where title.hasSuffix(suffix) {
            return (.meet, meetName(String(title.dropLast(suffix.count))))
        }
        if title == "Google Meet" || title.contains("meet.google.com") { return (.meet, nil) }
        // Teams on the web: "Weekly sync | Microsoft Teams", which a browser may follow with its profile and its
        // name, as Edge's "- Work - Microsoft Edge", and the free Teams with "(free)".
        for marker in [" | Microsoft Teams", " - Microsoft Teams"] {
            guard let range = title.range(of: marker) else { continue }
            let rest = title[range.upperBound...]
            guard rest.isEmpty || rest.hasPrefix(" - ") || rest.hasPrefix(" – ") || rest.hasPrefix(" (") else { continue }
            let name = String(title[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            return (.teams, teamsPages.contains(teamsPage(name)) ? nil : name)
        }
        if title == "Microsoft Teams" || title.hasPrefix("Microsoft Teams (") || title.hasPrefix("Microsoft Teams - ") {
            return (.teams, nil)
        }
        return nil
    }

    /// The titles of the window that holds the call, for an app whose other windows can be larger, as Zoom's home
    /// window is, with the person's calendar and chats. Nil for an app whose largest window is its call.
    public static func callWindowTitles(of app: MeetingApp) -> Set<String>? {
        app == .zoom ? zoomCallWindows : nil
    }

    /// Zoom's meeting and webinar windows, in each of Zoom's languages, as its own strings name them.
    static let zoomCallWindows: Set<String> = [
        "Zoom Meeting", "Zoom Webinar", "Zoom-Webinar", "Reunión de Zoom", "Seminario web de Zoom", "Réunion Zoom",
        "Webinaire Zoom", "Riunione Zoom", "Webinar Zoom", "Zoom ミーティング", "Zoom ウェビナー", "Zoom 회의",
        "Zoom 웨비나", "Zoom-vergadering", "Spotkanie Zoom", "Webinar w Zoomie", "Reunião Zoom", "Конференция Zoom",
        "Вебинар Zoom", "Zoom-möte", "Zoom Toplantısı", "Zoom Web Semineri", "Cuộc họp Zoom",
        "Hội thảo trực tuyến Zoom", "Zoom会议", "Zoom网络研讨会", "Zoom會議", "Zoom網路研討會",
    ]

    /// A Meet call's code, such as "abc-defg-hij", says nothing about the call.
    private static func meetName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let isCode = trimmed.range(of: #"^[a-z]{3}-[a-z]{4}-[a-z]{3}$"#, options: .regularExpression) != nil
        return trimmed.isEmpty || isCode ? nil : trimmed
    }

    /// Teams' own pages, which aren't the name of a call.
    private static let teamsPages: Set<String> = ["chat", "calendar", "teams", "activity", "calls", "meet", "files", "home"]

    /// "(2) Chat" is the Chat page with two unread.
    private static func teamsPage(_ name: String) -> String {
        name.replacingOccurrences(of: #"^\(\d+\)\s*"#, with: "", options: .regularExpression).lowercased()
    }
}

/// How long each side talked in a meeting: the length of its turns, so silence doesn't count.
public struct MeetingTalkTime: Equatable, Sendable {
    public let speaker: MeetingSpeaker
    public let seconds: TimeInterval
    /// Of all the talk, from 0 to 1.
    public let share: Double
    /// When the side first spoke among the sides, from 0.
    public let firstSpoke: Int

    public init(speaker: MeetingSpeaker, seconds: TimeInterval, share: Double, firstSpoke: Int = 0) {
        self.speaker = speaker
        self.seconds = seconds
        self.share = share
        self.firstSpoke = firstSpoke
    }

    /// Each side that spoke, the one who talked most first. When two talked as long, the person comes first.
    public static func of(_ turns: [MeetingTurn]) -> [MeetingTalkTime] {
        var seconds: [MeetingSpeaker: TimeInterval] = [:]
        var order: [MeetingSpeaker] = []
        for turn in turns {
            if seconds[turn.speaker] == nil { order.append(turn.speaker) }
            seconds[turn.speaker, default: 0] += max(turn.end - turn.start, 0)
        }
        let total = seconds.values.reduce(0, +)
        guard total > 0 else { return [] }
        return order.enumerated()
            .map { index, speaker in
                MeetingTalkTime(
                    speaker: speaker, seconds: seconds[speaker] ?? 0, share: (seconds[speaker] ?? 0) / total,
                    firstSpoke: index
                )
            }
            .enumerated()
            .sorted { first, second in
                if first.element.seconds != second.element.seconds { return first.element.seconds > second.element.seconds }
                if (first.element.speaker == .you) != (second.element.speaker == .you) { return first.element.speaker == .you }
                return first.offset < second.offset
            }
            .map(\.element)
    }

    /// Whole percents that add up to 100, largest remainders rounded up.
    public static func percents(of times: [MeetingTalkTime]) -> [Int] {
        let raw = times.map { $0.share * 100 }
        var whole = raw.map { Int($0.rounded(.down)) }
        let missing = 100 - whole.reduce(0, +)
        let byRemainder = raw.indices.sorted { (raw[$0] - Double(whole[$0])) > (raw[$1] - Double(whole[$1])) }
        for index in byRemainder.prefix(max(missing, 0)) { whole[index] += 1 }
        return times.isEmpty ? [] : whole
    }

    /// The colour each side wears, by its place among `count` colours, or nil for grey. A side keeps its colour
    /// whoever talked longer: the person has the first, the others the next ones in the order they first spoke, and
    /// "Others", whose voices couldn't be told apart, grey, as do sides past the last colour.
    public static func colors(of times: [MeetingTalkTime], count: Int) -> [Int?] {
        let named = times.filter { $0.speaker != .you && $0.speaker != .others }.sorted { $0.firstSpoke < $1.firstSpoke }
        var slots: [MeetingSpeaker: Int] = [:]
        for (index, time) in named.enumerated() where index + 1 < count {
            slots[time.speaker] = index + 1
        }
        return times.map { time in
            time.speaker == .you ? (count > 0 ? 0 : nil) : slots[time.speaker]
        }
    }

    /// "You 18 min (43%), Others 24 min (57%)"
    public static func summary(of times: [MeetingTalkTime]) -> String {
        zip(times, percents(of: times)).map { time, percent in
            "\(time.speaker.name) \(MeetingFormat.duration(time.seconds)) (\(percent)%)"
        }.joined(separator: ", ")
    }
}

/// A stretch of the call's sound in which one voice spoke, as the speaker split found it. `voice` is the split's own
/// name for it, which means nothing outside one meeting.
public struct VoiceStretch: Equatable, Sendable {
    public var voice: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(voice: String, start: TimeInterval, end: TimeInterval) {
        self.voice = voice
        self.start = start
        self.end = end
    }
}

/// Tells the voices in the call's sound apart. Implemented in OmanSpeech with FluidAudio's offline speaker split, on
/// the Mac. No voiceprint is kept: each meeting starts again from Speaker 1.
public protocol MeetingVoiceSplitting: Sendable {
    /// The stretches in which each voice spoke in a recorded side.
    func voices(inFile url: URL) async throws -> [VoiceStretch]
}

public enum MeetingVoices {
    /// A word this far from every voice's stretch goes to the nearest one all the same.
    static let reach: TimeInterval = 2

    /// The others' words, each given to the voice that spoke longest during it, or else the nearest one. The voices
    /// are numbered in the order they first spoke. Without voices, every word is the Others'.
    public static func split(_ words: [TimedWord], by voices: [VoiceStretch]) -> [(MeetingSpeaker, [TimedWord])] {
        guard !voices.isEmpty else { return words.isEmpty ? [] : [(.others, words)] }
        let stretches = voices.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        var numbers: [String: Int] = [:]
        var bySpeaker: [Int: [TimedWord]] = [:]
        var unplaced: [TimedWord] = []
        for word in words.sorted(by: { $0.start < $1.start }) {
            guard let voice = voice(of: word, in: stretches) else {
                unplaced.append(word)
                continue
            }
            let number = numbers[voice] ?? {
                let next = numbers.count + 1
                numbers[voice] = next
                return next
            }()
            bySpeaker[number, default: []].append(word)
        }
        var result = bySpeaker.keys.sorted().map { (MeetingSpeaker.speaker($0), bySpeaker[$0] ?? []) }
        if !unplaced.isEmpty { result.append((.others, unplaced)) }
        return result
    }

    private static func voice(of word: TimedWord, in stretches: [VoiceStretch]) -> String? {
        var overlap: [String: TimeInterval] = [:]
        for stretch in stretches where stretch.start < word.end && stretch.end > word.start {
            overlap[stretch.voice, default: 0] += min(stretch.end, word.end) - max(stretch.start, word.start)
        }
        if let best = overlap.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) {
            return best.key
        }
        let middle = (word.start + word.end) / 2
        let nearest = stretches.min { distance(middle, $0) < distance(middle, $1) }
        guard let nearest, distance(middle, nearest) <= reach else { return nil }
        return nearest.voice
    }

    private static func distance(_ time: TimeInterval, _ stretch: VoiceStretch) -> TimeInterval {
        time < stretch.start ? stretch.start - time : max(time - stretch.end, 0)
    }
}

/// Without headphones the microphone also hears the call from the Mac's speakers, so the others' words come out
/// under You too. Those echoes are found by their words: a stretch of the microphone's words that the call's sound
/// said the same way at about the same time.
public enum MeetingEcho {
    /// How far apart the two sides may put the same word. The speakers' delay is a fraction of this; the rest is
    /// how differently the speech model times the two recordings.
    static let reach: TimeInterval = 1.5
    /// A run of at least this many words heard on both sides is an echo. Fewer, such as both saying "okay", is chance.
    static let run = 3

    public static func remove(from you: [TimedWord], heard others: [TimedWord]) -> [TimedWord] {
        guard !you.isEmpty, !others.isEmpty else { return you }
        let mine = you.sorted { $0.start < $1.start }
        let theirs = others.map { (word: key($0.text), start: $0.start) }.filter { !$0.word.isEmpty }
        let heard = mine.map { word -> Bool in
            let text = key(word.text)
            guard !text.isEmpty else { return false }
            return theirs.contains { $0.word == text && abs($0.start - word.start) <= reach }
        }
        // A run of heard words, allowing one word between them that the two sides wrote differently.
        var echo = [Bool](repeating: false, count: mine.count)
        var index = 0
        while index < mine.count {
            guard heard[index] else {
                index += 1
                continue
            }
            var end = index
            var matched = 1
            var next = index + 1
            while next < mine.count {
                if heard[next] {
                    end = next
                    matched += 1
                    next += 1
                } else if next + 1 < mine.count, heard[next + 1] {
                    end = next + 1
                    matched += 1
                    next += 2
                } else {
                    break
                }
            }
            if matched >= run {
                for position in index...end { echo[position] = true }
            }
            index = end + 1
        }
        return zip(mine, echo).filter { !$0.1 }.map(\.0)
    }

    static func key(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}
