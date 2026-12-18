import Foundation
import Observation
import OmanCore

/// Implemented by the app shell: the small window in a corner of the screen, the menu bar icon while a meeting is
/// recorded, and OmanAI's window.
@MainActor
public protocol MeetingPresenting: AnyObject {
    /// Shows the controller's `card`.
    func showMeetingCard()
    func hideMeetingCard()
    /// While a meeting is recorded, the menu bar icon shows for how long.
    func setMeetingRecording(_ recording: Bool)
    /// Opens OmanAI's window on a meeting.
    func openMeeting(_ id: UUID)
}

/// What the small window in the corner of the screen says.
public enum MeetingCard: Equatable, Sendable {
    /// A call started: Record, or Not Now.
    case offer(DetectedCall)
    /// Recording started by itself, as Settings asks: Stop.
    case recording(DetectedCall)
    /// The call ended and its transcript is saved: Open and Copy.
    case ready(Meeting)
    /// No transcript could be written: Open.
    case failed(Meeting)
}

/// Records meetings and writes their transcripts: notices calls and offers to record them, records the microphone
/// and the call's sound, and once the call ends has Parakeet write down what was said. Only the text is kept.
@MainActor
@Observable
public final class MeetingsController {
    /// The meeting being recorded.
    public struct Recording: Equatable {
        public let id: UUID
        public let startedAt: Date
        public var app: MeetingApp
        /// The call OmanAI noticed, when it started for one or found one while it ran: the recording stops when the
        /// call ends.
        public var call: DetectedCall?
        /// What was said so far, with Live text on.
        public var liveTurns: [MeetingTurn] = []
        public var isLive: Bool
    }

    nonisolated static let english = DictationLanguage(id: "en")
    /// Quieter than this, as a root mean square, live text doesn't read the sound.
    nonisolated static let silence: Float = 0.004

    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let parts: MeetingServices?
    @ObservationIgnored public weak var presenter: (any MeetingPresenting)?
    /// Called whenever a meeting is added or changes, so OmanAI's window reads its list again.
    @ObservationIgnored public var onChange: @MainActor () -> Void = {}
    @ObservationIgnored private var levelTask: Task<Void, Never>?
    @ObservationIgnored private var liveTask: Task<Void, Never>?
    @ObservationIgnored private var pictureTask: Task<Void, Never>?
    /// The text of the last picture kept in this recording, to tell whether the screen changed.
    @ObservationIgnored private var lastPictureText: String?
    /// When the last picture of the person's own share was taken, so each one is read once.
    @ObservationIgnored private var lastOwnFrameAt: Date?
    /// When the extension was last asked for pictures of the person's own share.
    @ObservationIgnored private var framesAskedAt: Date?
    @ObservationIgnored private var callEndTask: Task<Void, Never>?
    @ObservationIgnored private var cardTask: Task<Void, Never>?
    @ObservationIgnored private var downloadTask: Task<Void, any Error>?
    @ObservationIgnored private var liveWords: [MeetingSpeaker: [TimedWord]] = [:]
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var isStopping = false
    @ObservationIgnored private var exportObserver: (any NSObjectProtocol)?
    /// What the last export run was asked to write, and where.
    @ObservationIgnored private var lastExportSettings: MeetingExportSettings?
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    @ObservationIgnored private var exportsAgain = false
    @ObservationIgnored private var exportRetry: Task<Void, Never>?
    /// How long a missing export folder, such as Google Drive's while Drive isn't running, waits to be tried again.
    @ObservationIgnored var exportRetryDelay: Duration = .seconds(300)
    /// How long a call app may go without the microphone before its call counts as over, when tests make it short.
    /// Otherwise Settings says, as a call app that restarts its sound isn't the end.
    @ObservationIgnored var callEndDelay: Duration?
    @ObservationIgnored var liveInterval: Duration = .seconds(10)
    /// Tests look at the window faster than Settings allows.
    @ObservationIgnored var pictureInterval: Duration?
    @ObservationIgnored var cardDuration: Duration = .seconds(20)
    @ObservationIgnored var startedCardDuration: Duration = .seconds(6)
    @ObservationIgnored var now: () -> Date = Date.init

    public private(set) var recording: Recording?
    /// How loud each side is, while recording.
    public private(set) var levels = MeetingLevels()
    /// Why a side isn't being recorded, while recording.
    public private(set) var recordingProblem: String?
    /// The call going on now, when OmanAI noticed one.
    public private(set) var call: DetectedCall?
    public private(set) var card: MeetingCard?
    /// Meetings whose transcripts are being written now.
    public private(set) var writing: Set<UUID> = []
    /// How far the speech model's download has come, while it downloads for meetings.
    public private(set) var modelDownload: Double?
    /// Why a recording couldn't start, as a sentence for the person.
    public private(set) var error: String?
    /// How the last export to the folder went, for Settings.
    public private(set) var exportOutcome: MeetingExportOutcome = .off
    /// Google Calendar, which names recordings and lists the calls coming up, in builds that can.
    public let calendar: MeetingCalendarController?

    public init(services: AppServices) {
        self.services = services
        parts = services.meetings
        calendar = services.calendar == nil ? nil : MeetingCalendarController(services: services)
        calendar?.onChange = { [weak self] in
            self?.onChange()
            // A meeting the calendar named, or gave people, gets its exported file written again.
            self?.exportMeetings()
        }
    }

    /// Whether meetings can be recorded on this Mac: macOS 14.4 or later.
    public var isAvailable: Bool { parts?.recorder.canRecord == true }

    public var isRecording: Bool { recording != nil }

    /// The name of the meeting being recorded, as it is saved now: a call's, its event's, or the person's.
    public var recordingTitle: String? {
        guard let recording, let meeting = try? parts?.store.meeting(id: recording.id) else { return nil }
        return meeting.title
    }

    private var preferences: AppPreferences {
        (try? services.settings.preferences()) ?? AppPreferences()
    }

    /// Starts watching for calls, and writes the transcripts of meetings that were recorded when OmanAI last quit.
    public func start() {
        if exportObserver == nil {
            exportObserver = NotificationCenter.default.addObserver(
                forName: PreferencesStore.didChange, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.exportSettingsMayHaveChanged() }
            }
        }
        exportMeetings()
        deleteOldPictures()
        nameRecentMeetings()
        guard let parts, parts.recorder.canRecord else { return }
        parts.watcher?.onChange = { [weak self] call in self?.callChanged(call) }
        parts.watcher?.clues = { [weak self] in self?.browserClues() ?? BrowserCallClues() }
        parts.watcher?.start()
        finishLeftovers()
    }

    // MARK: Calls

    func callChanged(_ found: DetectedCall?) {
        guard let found else {
            guard call != nil, callEndTask == nil else { return }
            let delay = callEndDelay ?? .seconds(preferences.meetingAutoStop.seconds)
            callEndTask = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                await self?.callEnded()
            }
            return
        }
        callEndTask?.cancel()
        callEndTask = nil
        let previous = call
        // The same call, said again with more: its app's sound is the same.
        let isSame = previous?.soundSources == found.soundSources
        call = found
        if let recording, let recorded = recording.call, recorded.soundSources == found.soundSources {
            refineRecording(with: found)
            return
        }
        if recording != nil, recording?.call == nil {
            adopt(found)
            return
        }
        var isOffered = false
        if case .offer = card { isOffered = true }
        if isOffered { show(.offer(found)) }
        guard recording == nil else { return }
        let start = preferences.meetingCallStart
        if !isSame {
            switch start {
            case .ask:
                show(.offer(found))
            case .recordRightAway:
                // A call only the microphone told of is offered: it may be no call at all.
                if found.evidence.isSure { record(found, startedByItself: true) } else { show(.offer(found)) }
            case .doNothing:
                break
            }
        } else if isOffered, start == .recordRightAway, found.evidence.isSure, previous?.evidence.isSure == false {
            // Offered while only the microphone told of it, and now something says it is a call.
            record(found, startedByItself: true)
        }
    }

    /// A surer or fuller word on the call being recorded, from its app's sound, says its app, and names it while it
    /// still has the name OmanAI gave it: an untitled call's, or the name the call had.
    private func refineRecording(with found: DetectedCall) {
        guard var active = recording, let recorded = active.call, found != recorded else { return }
        let untitled = active.app.untitledCall
        let given = Set([untitled, recorded.title].compactMap { $0 })
        active.call = found
        active.app = found.app
        recording = active
        change(active.id) { meeting in
            meeting.app = found.app
            if let title = found.title, given.contains(meeting.title) {
                meeting.title = title
            } else if meeting.title == untitled {
                meeting.title = found.app.untitledCall
            }
        }
        if found.app != recorded.app || found.title != recorded.title {
            nameFromCalendar(active.id, windowTitle: found.title)
        }
    }

    /// A recording started before OmanAI noticed the call, or with no call going on, takes the call found while it
    /// runs: it is named after the call, unless it has a name, and stops when the call ends. A call only the
    /// microphone told of isn't taken: an in-person meeting recorded by hand doesn't stop because a browser listened.
    private func adopt(_ found: DetectedCall) {
        guard var active = recording, active.call == nil, found.evidence.isSure else { return }
        let untitled = active.app.untitledCall
        active.app = found.app
        active.call = found
        recording = active
        change(active.id) { meeting in
            meeting.app = found.app
            if meeting.title == untitled { meeting.title = found.title ?? found.app.untitledCall }
        }
        nameFromCalendar(active.id, windowTitle: found.title)
    }

    /// What tells a browser's call apart when none of its windows names one: the Meet pages OmanAI's extension heard
    /// from, and the calendar's calls.
    private func browserClues() -> BrowserCallClues {
        BrowserCallClues(meetCodes: parts?.shares?.meetingCodes(now: now()) ?? [], events: calendar?.upcoming ?? [])
    }

    private func callEnded() async {
        callEndTask = nil
        call = nil
        if case .offer = card { hideCard() }
        if case .recording = card { hideCard() }
        if recording?.call != nil, preferences.meetingAutoStop != .never {
            await stop()
        }
    }

    // MARK: Recording

    /// Records the call going on, or with none, the microphone and everything the Mac plays.
    public func record() {
        record(call, startedByItself: false)
    }

    private func record(_ call: DetectedCall?, startedByItself: Bool) {
        guard parts != nil, recording == nil, !isStarting, !isStopping else { return }
        isStarting = true
        Task { [weak self] in
            guard let self else { return }
            // The microphone is the person's side, so macOS is asked for it first, the one time it asks.
            if self.services.system.microphoneAccess == .notDetermined {
                _ = await self.services.system.requestMicrophoneAccess()
            }
            self.isStarting = false
            self.begin(call, startedByItself: startedByItself)
        }
    }

    private func begin(_ call: DetectedCall?, startedByItself: Bool) {
        guard let parts, recording == nil else { return }
        guard parts.recorder.canRecord else {
            error = "Recording meetings needs macOS 14.4 or later."
            return
        }
        let preferences = self.preferences
        let app = call?.app ?? .mac
        let meeting = Meeting(title: call?.title ?? app.untitledCall, startedAt: now(), app: app, state: .recording)
        let isLive = preferences.meetingText == .live
        do {
            try parts.store.saveMeeting(meeting)
            do {
                try parts.recorder.start(meetingID: meeting.id, soundSources: call?.soundSources ?? [], keepsLiveAudio: isLive)
            } catch {
                try? parts.store.deleteMeeting(id: meeting.id)
                throw error
            }
        } catch {
            self.error = Self.describe(error)
            onChange()
            return
        }
        error = nil
        recording = Recording(id: meeting.id, startedAt: meeting.startedAt, app: app, call: call, isLive: isLive)
        recordingProblem = parts.recorder.problem
        liveWords = [:]
        // The line that offered the call, or one for a call recorded by itself, shrinks to the time and Stop for a
        // moment. A recording started anywhere else shows no line.
        let wasOffered = if case .offer = card { true } else { false }
        if let call, startedByItself || wasOffered {
            show(.recording(call), for: startedCardDuration)
        } else if card != nil {
            hideCard()
        }
        presenter?.setMeetingRecording(true)
        followLevels()
        if isLive { readLiveText() }
        takePictures()
        // A first meeting fetches the speech model while the call runs, so its transcript can be written at the end.
        Task { [weak self] in try? await self?.readyModel() }
        onChange()
        nameFromCalendar(meeting.id, windowTitle: call?.title)
    }

    /// Stops recording and writes the transcript.
    public func stop() async {
        guard let parts, let active = recording, !isStopping else { return }
        isStopping = true
        levelTask?.cancel()
        liveTask?.cancel()
        pictureTask?.cancel()
        if framesAskedAt != nil {
            parts.shares?.setWantsFrames(false, now: now())
            framesAskedAt = nil
        }
        await parts.recorder.stop()
        recording = nil
        levels = MeetingLevels()
        recordingProblem = nil
        isStopping = false
        if case .recording = card { hideCard() }
        presenter?.setMeetingRecording(false)
        let ended = now()
        change(active.id) { meeting in
            meeting.endedAt = ended
            meeting.state = .transcribing
        }
        write(active.id)
        nameFromCalendar(active.id, windowTitle: active.call?.title)
    }

    /// The calendar's event for the recording names it and says who was invited: once when it starts, and again
    /// when it stops, with the whole call to match.
    private func nameFromCalendar(_ id: UUID, windowTitle: String?) {
        guard let calendar else { return }
        Task { await calendar.nameMeeting(id, windowTitle: windowTitle) }
    }

    /// Stop, from a button.
    public func stopRecording() {
        Task { await stop() }
    }

    private func followLevels() {
        levelTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let parts = self.parts, self.recording != nil else { return }
                // Set only when they changed: each set redraws what shows them, even with the same value.
                let levels = parts.recorder.levels
                if levels != self.levels { self.levels = levels }
                let problem = parts.recorder.problem
                if problem != self.recordingProblem { self.recordingProblem = problem }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    // MARK: Screen pictures

    /// Looks at the call's window every few seconds while recording, and keeps the looks with something to read.
    /// In a Meet call with the browser extension, only while someone shares: the call's window while someone else
    /// does, and the pictures the extension sends of the person's own share, the whole screen too. In Teams on the
    /// web the extension tells only of the person's own share, so the others' shares are found by their text.
    private func takePictures() {
        lastPictureText = nil
        lastOwnFrameAt = nil
        framesAskedAt = nil
        let timing = preferences.meetingPictures
        guard let parts, parts.pictures != nil, let looker = parts.looker, let seconds = timing.interval,
              looker.canLook else { return }
        let interval = pictureInterval ?? .seconds(seconds)
        pictureTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { return }
                await self.lookAtCall(with: looker, timing: timing)
            }
        }
    }

    /// The share the extension tells of for this call, asking it for pictures of the person's own share while
    /// recording. Nil outside Meet and Teams, and without word from the extension.
    private func currentShare(in call: DetectedCall) -> MeetShare? {
        guard call.app == .meet || call.app == .teams, let shares = parts?.shares else { return nil }
        let date = now()
        // The ask lasts three minutes, so it is repeated every minute.
        if framesAskedAt.map({ date.timeIntervalSince($0) >= 60 }) ?? true {
            shares.setWantsFrames(true, now: date)
            framesAskedAt = date
        }
        return shares.share(now: date)
    }

    private func lookAtCall(with looker: any CallWindowLooking, timing: MeetingPictureTiming) async {
        // Not once the call's app lets go of the microphone, while the recording waits to see whether the call
        // ended: what the app shows then, such as Zoom's home with the person's calendar, isn't the call.
        guard callEndTask == nil else { return }
        guard let active = recording, parts?.pictures != nil, let call = active.call ?? self.call else { return }
        let look: ScreenLook?
        var fewest = ScreenText.fewestWords
        switch currentShare(in: call) {
        case nil:
            // In Meet the extension tells of every share once it reads the call's page, so while it is heard, no
            // word on shares means it can't see one: nothing is pictured, rather than the people's tiles.
            if call.app == .meet, extensionIsHeard() { return }
            look = try? await looker.look(at: call)
        case .nobody?:
            return
        case .others?:
            look = try? await looker.look(at: call)
            fewest = 1
        case .ownWindowOrTab?, .ownScreen?:
            guard let frame = parts?.shares?.ownShareFrame(after: lastOwnFrameAt, now: now()) else { return }
            lastOwnFrameAt = frame.at
            look = ScreenLook(jpeg: frame.jpeg, text: (try? await looker.text(inJPEG: frame.jpeg)) ?? "")
            fewest = 1
        }
        guard let look, let pictures = parts?.pictures,
              ScreenText.isWorthKeeping(look.text, after: lastPictureText, timing: timing, fewest: fewest),
              recording?.id == active.id else { return }
        let taken = now()
        let picture = MeetingPicture(
            meetingID: active.id, at: taken.timeIntervalSince(active.startedAt), text: look.text, takenAt: taken
        )
        guard (try? pictures.addPicture(picture, jpeg: look.jpeg)) != nil else { return }
        lastPictureText = look.text
    }

    /// How long after the extension's last message it still counts as running: its Meet pages say something every
    /// few seconds during a call.
    static let extensionQuiet: TimeInterval = 120

    private func extensionIsHeard() -> Bool {
        guard let heard = parts?.names?.lastHeard() else { return false }
        return now().timeIntervalSince(heard) < Self.extensionQuiet
    }

    /// Deletes pictures older than Settings keeps them, leaving their text.
    public func deleteOldPictures() {
        guard let pictures = parts?.pictures, let cutoff = preferences.meetingPictureKeeping.cutoff(now: now()) else {
            return
        }
        _ = try? pictures.deletePictureFiles(takenBefore: cutoff)
    }

    /// A meeting's pictures, in the order they were taken.
    public func pictures(of meetingID: UUID) -> [MeetingPicture] {
        (try? parts?.pictures?.pictures(ofMeeting: meetingID)) ?? []
    }

    /// Where a picture's file is, while it is kept.
    public func pictureFile(_ picture: MeetingPicture) -> URL? {
        parts?.pictures?.pictureFile(picture)
    }

    // MARK: Live text

    private func readLiveText() {
        let interval = liveInterval
        liveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { return }
                await self.readLive()
            }
        }
    }

    /// Reads the newest sound of each side and adds its words. Live text never waits for the model's download: until
    /// it is ready, the words come at the end.
    private func readLive() async {
        guard let parts, recording != nil,
              await services.speech?.status(of: .parakeetEnglishV2, language: Self.english) == .ready
        else { return }
        for (speaker, chunk) in parts.recorder.takeLiveAudio(final: false) {
            guard Self.energy(of: chunk.samples) > Self.silence,
                  let words = try? await parts.transcriber.words(in: chunk.samples)
            else { continue }
            liveWords[speaker, default: []] += words.map { $0.shifted(by: chunk.start) }
        }
        guard var active = recording else { return }
        active.liveTurns = MeetingTurns.build(you: liveWords[.you] ?? [], others: liveWords[.others] ?? [])
        recording = active
    }

    static func energy(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples {
            sum += sample * sample
        }
        return (sum / Float(samples.count)).squareRoot()
    }

    // MARK: Export

    /// Settings changed what is exported, or where: the files are written at once. Any other change writes nothing.
    private func exportSettingsMayHaveChanged() {
        guard MeetingExportSettings(preferences) != lastExportSettings else { return }
        exportMeetings()
    }

    /// Writes the meetings' files into the export folder, off the main thread: new transcripts, and meetings renamed
    /// or moved since. A run asked for while one is going runs once it ends.
    public func exportMeetings() {
        guard let exporter = parts?.exporter else { return }
        guard exportTask == nil else {
            exportsAgain = true
            return
        }
        let settings = MeetingExportSettings(preferences)
        lastExportSettings = settings
        exportTask = Task { [weak self] in
            let outcome = await exporter.run(settings)
            guard let self else { return }
            self.exportOutcome = outcome
            self.exportTask = nil
            if self.exportsAgain {
                self.exportsAgain = false
                self.exportMeetings()
            } else if outcome == .folderMissing {
                self.retryExport()
            }
        }
    }

    private func retryExport() {
        exportRetry?.cancel()
        let delay = exportRetryDelay
        exportRetry = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.exportMeetings()
        }
    }

    // MARK: Transcripts

    /// Writes the transcript of a meeting whose transcript couldn't be written, from its kept sound.
    public func tryAgain(_ id: UUID) {
        change(id) { meeting in
            meeting.state = .transcribing
            meeting.problem = nil
        }
        write(id)
    }

    private func write(_ id: UUID) {
        guard parts != nil, !writing.contains(id) else { return }
        writing.insert(id)
        Task { [weak self] in await self?.transcribe(id) }
    }

    private func transcribe(_ id: UUID) async {
        guard let parts else { return }
        defer {
            writing.remove(id)
            onChange()
        }
        do {
            try await readyModel()
            guard let sound = parts.recorder.sound(of: id) else {
                throw MeetingProblem("The recording's sound is gone, so its words can't be written.")
            }
            // The speaker split runs beside the reading: they use different models, so neither waits for the other.
            let call = sound.others
            let splitter = parts.voices
            async let split = Self.voices(in: call, by: splitter)
            var you: [TimedWord] = []
            if let url = sound.you { you = try await parts.transcriber.words(inFile: url) }
            var others: [TimedWord] = []
            if let url = call { others = try await parts.transcriber.words(inFile: url) }
            let found = await split
            // Without the speaker split, as when its model can't be downloaded, the others are one side.
            let voices = others.isEmpty ? [] : found
            // Deleted while its words were written: nothing is kept, sound included.
            guard try parts.store.meeting(id: id) != nil else {
                parts.recorder.deleteSound(of: id)
                return
            }
            // Who the call's page showed speaking names the others: first the words no voice took, then the voices.
            let meeting = try parts.store.meeting(id: id)
            let speech = meeting.flatMap { meeting in
                parts.names?.speech(from: meeting.startedAt, to: meeting.startedAt.addingTimeInterval(sound.duration))
            } ?? []
            var turns = MeetingTurns.build(
                you: you, others: others, voices: voices, speech: speech, startedAt: meeting?.startedAt
            )
            if let meeting, !speech.isEmpty {
                turns = MeetNames.apply(speech, to: turns, startedAt: meeting.startedAt)
            }
            turns = await Self.spelling(turns, preferences)
            // Deleted while the words were spelled: as above.
            guard try parts.store.meeting(id: id) != nil else {
                parts.recorder.deleteSound(of: id)
                return
            }
            try parts.store.setTurns(turns, ofMeeting: id)
            change(id) { meeting in
                meeting.state = .ready
                meeting.problem = nil
                if meeting.endedAt == nil { meeting.endedAt = meeting.startedAt.addingTimeInterval(sound.duration) }
            }
            parts.recorder.deleteSound(of: id)
            deleteOldPictures()
            if let meeting = try? parts.store.meeting(id: id) {
                show(.ready(meeting), for: cardDuration)
            }
            exportMeetings()
        } catch {
            let problem = Self.describe(error)
            change(id) { meeting in
                meeting.state = .failed
                meeting.problem = problem
            }
            if let meeting = try? parts.store.meeting(id: id) {
                show(.failed(meeting), for: cardDuration)
            }
        }
        let delay = preferences.modelUnloadDelay.seconds
        Task { [services] in await services.speech?.unloadModels(after: delay) }
    }

    /// The turns with the person's own words written their way, as in a dictation, off the main thread: an hour of
    /// talk holds thousands of words.
    nonisolated private static func spelling(_ turns: [MeetingTurn], _ preferences: AppPreferences) async -> [MeetingTurn] {
        let words = preferences.dictationWords
        guard !words.isEmpty else { return turns }
        let heard = preferences.dictationHeardAs
        return await Task.detached(priority: .userInitiated) {
            MeetingTurns.spelling(turns, words: words, heard: heard)
        }.value
    }

    /// The voices in the call's side, or none without a split or when it fails.
    nonisolated private static func voices(
        in url: URL?, by splitter: (any MeetingVoiceSplitting)?
    ) async -> [VoiceStretch] {
        guard let url, let splitter else { return [] }
        return (try? await splitter.voices(inFile: url)) ?? []
    }

    /// The meetings of the last week, while the extension's notes of who spoke are kept, take the names those notes
    /// give and an earlier OmanAI didn't, off the main thread.
    private func nameRecentMeetings() {
        guard let parts, let names = parts.names else { return }
        let store = parts.store
        let since = now().addingTimeInterval(-MeetSpeechLog.keep)
        Task { [weak self] in
            let changed = await Task.detached(priority: .utility) {
                MeetNames.nameAgain(in: store, from: names, since: since)
            }.value
            guard let self, !changed.isEmpty else { return }
            self.onChange()
            self.exportMeetings()
        }
    }

    /// Meetings that were being recorded, or waited for their words, when OmanAI quit get their transcripts now.
    private func finishLeftovers() {
        guard let parts, let all = try? parts.store.meetings() else { return }
        for meeting in all where meeting.state == .recording || meeting.state == .transcribing {
            guard let sound = parts.recorder.sound(of: meeting.id) else {
                change(meeting.id) { meeting in
                    meeting.state = .failed
                    meeting.endedAt = meeting.endedAt ?? meeting.startedAt
                    meeting.problem = "The recording was lost when OmanAI quit."
                }
                continue
            }
            change(meeting.id) { meeting in
                meeting.state = .transcribing
                if meeting.endedAt == nil { meeting.endedAt = meeting.startedAt.addingTimeInterval(sound.duration) }
            }
            write(meeting.id)
        }
    }

    /// Makes sure Parakeet TDT v2 is downloaded, downloading it once for every meeting that waits.
    private func readyModel() async throws {
        guard let speech = services.speech else {
            throw MeetingProblem("This build has no speech model to write meetings with.")
        }
        switch await speech.status(of: .parakeetEnglishV2, language: Self.english) {
        case .ready:
            return
        case .unavailable(let reason):
            throw MeetingProblem(reason)
        case .needsDownload:
            if let downloadTask {
                try await downloadTask.value
                return
            }
            modelDownload = 0
            let report: @Sendable (Double) -> Void = { [weak self] progress in
                Task { @MainActor in self?.downloadProgressed(progress) }
            }
            let task = Task { try await speech.download(.parakeetEnglishV2, language: Self.english, progress: report) }
            downloadTask = task
            defer {
                downloadTask = nil
                modelDownload = nil
            }
            try await task.value
        }
    }

    private func downloadProgressed(_ progress: Double) {
        guard modelDownload != nil else { return }
        modelDownload = progress
    }

    // MARK: Card

    private func show(_ card: MeetingCard, for duration: Duration? = nil) {
        cardTask?.cancel()
        cardTask = nil
        self.card = card
        presenter?.showMeetingCard()
        guard let duration else { return }
        cardTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.hideCard()
        }
    }

    public func hideCard() {
        cardTask?.cancel()
        cardTask = nil
        guard card != nil else { return }
        card = nil
        presenter?.hideMeetingCard()
    }

    /// The card's Open: OmanAI's window on the meeting.
    public func open(_ id: UUID) {
        hideCard()
        presenter?.openMeeting(id)
    }

    // MARK: Copying

    /// The transcript as text, with the meeting's title and when it was.
    public func transcriptText(of meeting: Meeting, style: MeetingCopyStyle = .full) -> String? {
        guard let turns = try? parts?.store.turns(ofMeeting: meeting.id), !turns.isEmpty else { return nil }
        return MeetingTranscript.text(of: turns, style: style, heading: MeetingText.heading(of: meeting))
    }

    @discardableResult
    public func copyTranscript(of meeting: Meeting, style: MeetingCopyStyle = .full) -> Bool {
        guard let text = transcriptText(of: meeting, style: style) else { return false }
        services.system.copyToClipboard(text)
        return true
    }

    // MARK: Helpers

    /// Reads the meeting as it is saved now, so a name or folder changed in the window meanwhile is kept, changes it
    /// and saves it.
    private func change(_ id: UUID, _ body: (inout Meeting) -> Void) {
        guard let parts, var meeting = try? parts.store.meeting(id: id) else { return }
        body(&meeting)
        try? parts.store.saveMeeting(meeting)
        onChange()
    }

    static func describe(_ error: any Error) -> String {
        if let error = error as? DictationError { return error.message }
        return error.localizedDescription
    }
}

/// Something about a meeting that went wrong, as a sentence for the person.
struct MeetingProblem: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}

/// How a meeting is named in text.
public enum MeetingText {
    /// The lines above a copied transcript: its title, and when and where it was.
    public static func heading(of meeting: Meeting) -> [String] {
        var when = meeting.startedAt.formatted(.dateTime.day().month(.wide).year()) + ", "
            + meeting.startedAt.formatted(date: .omitted, time: .shortened)
        if let end = meeting.endedAt {
            when += "–" + end.formatted(date: .omitted, time: .shortened)
        }
        if let app = meeting.app, app != .mac {
            when += " · " + app.name
        }
        return [meeting.title, when]
    }

    /// What a chat about the meeting starts from: its heading, then who was invited, from the calendar.
    public static func chatHeading(of meeting: Meeting, people: [CalendarPerson]) -> [String] {
        heading(of: meeting) + (people.isEmpty ? [] : ["Invited: " + CalendarPerson.list(people)])
    }
}
