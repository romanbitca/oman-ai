import Foundation
@testable import OmanCore
@testable import OmanUI

final class FakeMeetingStore: MeetingStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [UUID: Meeting] = [:]
    private var turnsByMeeting: [UUID: [MeetingTurn]] = [:]
    private var folderList: [MeetingFolder] = []

    func meetings() throws -> [Meeting] {
        lock.withLock { stored.values.sorted { $0.startedAt > $1.startedAt } }
    }

    func meeting(id: UUID) throws -> Meeting? {
        lock.withLock { stored[id] }
    }

    func saveMeeting(_ meeting: Meeting) throws {
        lock.withLock {
            var meeting = meeting
            // As the database does: a meeting saved without its series keeps the one saved.
            if meeting.calendarSeries == nil { meeting.calendarSeries = stored[meeting.id]?.calendarSeries }
            stored[meeting.id] = meeting
        }
    }

    func deleteMeeting(id: UUID) throws {
        lock.withLock {
            stored[id] = nil
            turnsByMeeting[id] = nil
        }
    }

    func turns(ofMeeting id: UUID) throws -> [MeetingTurn] {
        lock.withLock { turnsByMeeting[id] ?? [] }
    }

    func setTurns(_ turns: [MeetingTurn], ofMeeting id: UUID) throws {
        lock.withLock { turnsByMeeting[id] = turns }
    }

    func meetingIDs(saying text: String) throws -> Set<UUID> {
        lock.withLock {
            Set(turnsByMeeting.filter { _, turns in turns.contains { $0.text.localizedCaseInsensitiveContains(text) } }.keys)
        }
    }

    /// As the database orders them: by the place the person gave them, then the rest in the order they were made.
    func meetingFolders() throws -> [MeetingFolder] {
        lock.withLock {
            folderList.enumerated().sorted { lhs, rhs in
                switch (lhs.element.position, rhs.element.position) {
                case let (left?, right?): left != right ? left < right : lhs.offset < rhs.offset
                case (.some, nil): true
                case (nil, .some): false
                case (nil, nil): lhs.offset < rhs.offset
                }
            }.map(\.element)
        }
    }

    func saveMeetingFolder(_ folder: MeetingFolder) throws {
        lock.withLock {
            if let index = folderList.firstIndex(where: { $0.id == folder.id }) {
                folderList[index] = folder
            } else {
                folderList.append(folder)
            }
        }
    }

    func deleteMeetingFolder(id: UUID) throws {
        lock.withLock {
            folderList.removeAll { $0.id == id }
            for (key, meeting) in stored where meeting.folderID == id {
                var unfiled = meeting
                unfiled.folderID = nil
                stored[key] = unfiled
            }
        }
    }
}

final class FakeMeetingChatStore: MeetingChatStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [(meeting: UUID, message: MeetingChatMessage)] = []

    func chats(ofMeeting id: UUID) throws -> [MeetingChatSummary] {
        lock.withLock {
            var seen: [UUID: MeetingChatSummary] = [:]
            for (meeting, message) in stored where meeting == id && seen[message.chatID] == nil {
                let question = stored.first { $0.message.chatID == message.chatID && $0.message.role == .person }
                seen[message.chatID] = MeetingChatSummary(
                    id: message.chatID, title: MeetingChat.title(of: question?.message.text ?? ""),
                    startedAt: message.createdAt
                )
            }
            return seen.values.sorted { $0.startedAt > $1.startedAt }
        }
    }

    func chatMessages(inChat id: UUID) throws -> [MeetingChatMessage] {
        lock.withLock { stored.map(\.message).filter { $0.chatID == id } }
    }

    func meetingID(ofChat id: UUID) throws -> UUID? {
        lock.withLock { stored.first { $0.message.chatID == id }?.meeting }
    }

    func addChatMessage(_ message: MeetingChatMessage, toMeeting meetingID: UUID) throws {
        lock.withLock {
            if let index = stored.firstIndex(where: { $0.message.id == message.id }) {
                stored[index].message = message
            } else {
                stored.append((meetingID, message))
            }
        }
    }

    func deleteChat(id: UUID) throws {
        lock.withLock { stored.removeAll { $0.message.chatID == id } }
    }
}

/// Answers questions about a meeting with scripted words, or holds the answer open until it is let go.
final class FakeMeetingChat: MeetingChatting, @unchecked Sendable {
    private let lock = NSLock()
    private var deltas: [String] = ["Done."]
    private var error: (any Error)?
    private var holds = false
    private var asked: [(request: MeetingChatRequest, key: String)] = []
    private var open: AsyncThrowingStream<String, Error>.Continuation?

    var requests: [MeetingChatRequest] { lock.withLock { asked.map(\.request) } }
    var keys: [String] { lock.withLock { asked.map(\.key) } }

    func script(_ deltas: [String], error: (any Error)? = nil, holds: Bool = false) {
        lock.withLock {
            self.deltas = deltas
            self.error = error
            self.holds = holds
        }
    }

    /// Ends an answer that was held open.
    func release() {
        lock.withLock { open }?.finish()
    }

    func answer(_ request: MeetingChatRequest, apiKey: String) -> AsyncThrowingStream<String, Error> {
        let (deltas, error, holds) = lock.withLock {
            asked.append((request, apiKey))
            return (self.deltas, self.error, self.holds)
        }
        return AsyncThrowingStream { continuation in
            for delta in deltas { continuation.yield(delta) }
            if holds {
                lock.withLock { open = continuation }
            } else if let error {
                continuation.finish(throwing: error)
            } else {
                continuation.finish()
            }
        }
    }
}

@MainActor
final class FakeMeetingRecorder: MeetingRecording {
    var canRecord = true
    var levels = MeetingLevels()
    var problem: String?
    var startError: (any Error)?
    private(set) var started: [(id: UUID, sources: [String], live: Bool)] = []
    private(set) var stops = 0
    private(set) var active: UUID?
    /// Each meeting's sound, as the files a recording leaves.
    var sounds: [UUID: MeetingSound] = [:]
    private(set) var deleted: [UUID] = []
    /// What the next reading of live text gets.
    var liveAudio: [MeetingSpeaker: MeetingAudioChunk] = [:]

    func start(meetingID: UUID, soundSources: [String], keepsLiveAudio: Bool) throws {
        if let startError { throw startError }
        started.append((meetingID, soundSources, keepsLiveAudio))
        active = meetingID
        let folder = URL(fileURLWithPath: "/tmp/oman-test-recordings/\(meetingID.uuidString)")
        sounds[meetingID] = MeetingSound(
            you: folder.appendingPathComponent("you.wav"), others: folder.appendingPathComponent("others.wav"), duration: 60
        )
    }

    func takeLiveAudio(final: Bool) -> [MeetingSpeaker: MeetingAudioChunk] {
        defer { liveAudio = [:] }
        return liveAudio
    }

    func stop() async {
        stops += 1
        active = nil
    }

    func sound(of meetingID: UUID) -> MeetingSound? {
        meetingID == active ? nil : sounds[meetingID]
    }

    func deleteSound(of meetingID: UUID) {
        deleted.append(meetingID)
        sounds[meetingID] = nil
    }
}

@MainActor
final class FakeCallWatcher: CallWatching {
    var onChange: (@MainActor (DetectedCall?) -> Void)?
    var clues: (@MainActor () -> BrowserCallClues)?
    private(set) var isWatching = false

    func start() { isWatching = true }
    func stop() { isWatching = false }

    /// As the watcher reports a call starting, being named, or ending.
    func report(_ call: DetectedCall?) {
        onChange?(call)
    }
}

final class FakeTranscriber: MeetingTranscribing, @unchecked Sendable {
    private let lock = NSLock()
    private var byFile: [String: [TimedWord]] = [:]
    private var live: [TimedWord] = []
    private var error: (any Error)?

    /// The words of each side's file, by its name.
    func setWords(you: [TimedWord], others: [TimedWord]) {
        lock.withLock { byFile = ["you.wav": you, "others.wav": others] }
    }

    func setLiveWords(_ words: [TimedWord]) {
        lock.withLock { live = words }
    }

    func fail(with error: (any Error)?) {
        lock.withLock { self.error = error }
    }

    func words(inFile url: URL) async throws -> [TimedWord] {
        try lock.withLock {
            if let error { throw error }
            return byFile[url.lastPathComponent] ?? []
        }
    }

    func words(in samples: [Float]) async throws -> [TimedWord] {
        lock.withLock { live }
    }
}

final class FakeVoiceSplitter: MeetingVoiceSplitting, @unchecked Sendable {
    private let lock = NSLock()
    private var stretches: [VoiceStretch] = []
    private(set) var files: [String] = []
    var fails = false

    func setVoices(_ voices: [VoiceStretch]) { lock.withLock { stretches = voices } }

    func voices(inFile url: URL) async throws -> [VoiceStretch] {
        try lock.withLock {
            files.append(url.lastPathComponent)
            if fails { throw CocoaError(.fileReadUnknown) }
            return stretches
        }
    }
}

@MainActor
final class FakeMeetingPresenter: MeetingPresenting {
    private(set) var shown = 0
    private(set) var hidden = 0
    private(set) var recordingStates: [Bool] = []
    private(set) var opened: [UUID] = []

    func showMeetingCard() { shown += 1 }
    func hideMeetingCard() { hidden += 1 }
    func setMeetingRecording(_ recording: Bool) { recordingStates.append(recording) }
    func openMeeting(_ id: UUID) { opened.append(id) }
}

/// The test harness with meetings: a store, a recorder, a call watcher and a transcriber, all fakes.
@MainActor
final class MeetingHarness {
    let base = Harness()
    let store = FakeMeetingStore()
    let recorder = FakeMeetingRecorder()
    let watcher = FakeCallWatcher()
    let transcriber = FakeTranscriber()
    let presenter = FakeMeetingPresenter()
    let chats = FakeMeetingChatStore()
    let chat = FakeMeetingChat()
    let voices = FakeVoiceSplitter()
    var pictures: (any MeetingPictureStore)?
    var looker: (any CallWindowLooking)?
    /// Google Calendar, which builds without it don't have.
    var calendar: FakeCalendar?
    let people = FakeMeetingPeople()
    var names: (any MeetNameSource)?
    var shares: (any MeetShareSource)?

    var services: AppServices {
        AppServices(
            writing: base.writing,
            styles: base.styles,
            settings: base.settings,
            apiKeys: base.keys,
            system: base.system,
            updates: base.updates,
            usage: base.usage,
            speech: base.speech,
            dictations: base.dictations,
            actions: base.actions,
            customActions: base.customActions,
            meetings: MeetingServices(
                store: store, recorder: recorder, watcher: watcher, transcriber: transcriber, chats: chats, chat: chat,
                voices: voices, pictures: pictures, looker: looker, names: names, shares: shares
            ),
            calendar: calendar.map { MeetingCalendarServices(calendar: $0, people: people) }
        )
    }

    /// A controller with short waits, so a call ends and live text reads in milliseconds.
    func makeController() -> MeetingsController {
        let controller = MeetingsController(services: services)
        controller.presenter = presenter
        controller.callEndDelay = .milliseconds(50)
        controller.liveInterval = .milliseconds(20)
        controller.cardDuration = .seconds(30)
        controller.startedCardDuration = .seconds(30)
        return controller
    }

    func setPreferences(_ change: (inout AppPreferences) -> Void) throws {
        var preferences = try base.settings.preferences()
        change(&preferences)
        try base.settings.setPreferences(preferences)
    }
}

/// Google Calendar with scripted events.
final class FakeCalendar: CalendarProviding, @unchecked Sendable {
    struct State {
        var account: CalendarAccount?
        /// The account signing in gives, or the problem it throws.
        var signsInAs = CalendarAccount(email: "sam@example.com")
        var signInError: CalendarProblem?
        var calendars = [CalendarInfo(id: "sam@example.com", name: "sam@example.com", isPrimary: true)]
        var events: [CalendarEvent] = []
        var eventsError: CalendarProblem?
        /// The calendars each reading of events asked for.
        var reads: [[String]] = []
        var signOuts = 0
        /// When an event last changed.
        var changedAt: Date?
        /// The times each check for changes asked from.
        var checks: [Date] = []
    }

    private let lock = NSLock()
    private var state = State()

    init(account: CalendarAccount? = nil) {
        state.account = account
    }

    var current: State { lock.withLock { state } }

    func update(_ change: (inout State) -> Void) {
        lock.withLock { change(&state) }
    }

    func account() -> CalendarAccount? { current.account }

    @MainActor
    func signIn() async throws -> CalendarAccount {
        try lock.withLock {
            if let error = state.signInError { throw error }
            state.account = state.signsInAs
            return state.signsInAs
        }
    }

    func signOut() async {
        update { state in
            state.account = nil
            state.signOuts += 1
        }
    }

    func calendars() async throws -> [CalendarInfo] { current.calendars }

    func events(in calendars: [String], from start: Date, to end: Date) async throws -> [CalendarEvent] {
        try lock.withLock {
            state.reads.append(calendars)
            if let error = state.eventsError { throw error }
            return state.events.filter { $0.start < end && $0.end > start }
        }
    }

    func changes(in calendars: [String], since date: Date) async throws -> Bool {
        try lock.withLock {
            state.checks.append(date)
            if let error = state.eventsError { throw error }
            return state.changedAt.map { $0 >= date } ?? false
        }
    }
}

final class FakeMeetingPeople: MeetingPeopleStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [UUID: [CalendarPerson]] = [:]

    func people(ofMeeting id: UUID) throws -> [CalendarPerson] {
        lock.withLock { stored[id] ?? [] }
    }

    func setPeople(_ people: [CalendarPerson], ofMeeting id: UUID) throws {
        lock.withLock { stored[id] = people }
    }

    func peopleByMeeting() throws -> [UUID: [CalendarPerson]] {
        lock.withLock { stored.filter { !$0.value.isEmpty } }
    }
}

/// Meet's speech, given as times from the recording's start (written as seconds since 1970).
struct FakeMeetNames: MeetNameSource {
    let relative: [MeetSpeech]
    var heard: Date? = nil

    func speech(from start: Date, to end: Date) -> [MeetSpeech] {
        relative.map { item in
            var item = item
            item.start = start.addingTimeInterval(item.start.timeIntervalSince1970)
            item.end = start.addingTimeInterval(item.end.timeIntervalSince1970)
            return item
        }
    }

    func lastHeard() -> Date? { heard }
}
