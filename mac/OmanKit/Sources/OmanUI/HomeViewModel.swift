import Foundation
import Observation
import OmanCore

/// OmanAI's own window: what it did for the person in a stretch of time, and their transcripts.
@MainActor
@Observable
public final class HomeViewModel {
    /// The window's pages, listed in the sidebar or in the toolbar's tabs.
    public enum Page: String, CaseIterable, Identifiable, Sendable {
        case home, dictations, meetings

        public var id: String { rawValue }

        var title: String {
            switch self {
            case .home: "Home"
            case .dictations: "Dictations"
            case .meetings: "Meetings"
            }
        }

        var symbol: String {
            switch self {
            case .home: "house"
            case .dictations: "waveform"
            case .meetings: "person.2"
            }
        }
    }

    /// The meetings of one day, under its heading.
    struct MeetingDay: Identifiable, Equatable {
        let title: String
        let items: [Meeting]
        var id: String { title }
    }

    /// The transcripts of one day, under its heading.
    struct Day: Identifiable, Equatable {
        let title: String
        let items: [SavedDictation]
        var id: String { title }
    }

    /// Posted by Settings when the window's layout is chosen, so an open window switches at once.
    public static let layoutDidChange = Notification.Name("OmanHomeLayoutDidChange")
    /// Posted after Import Data… added something, so the window shows it.
    public static let dataDidImport = Notification.Name("OmanDataDidImport")

    @ObservationIgnored let services: AppServices
    @ObservationIgnored var copiedTask: Task<Void, Never>?
    @ObservationIgnored private var counts: [DictationCount] = []
    @ObservationIgnored private var actions: [WritingAction] = []
    @ObservationIgnored private var appURLs: [String: URL?] = [:]
    @ObservationIgnored var now = Date()
    @ObservationIgnored var calendar = Calendar.current
    /// Opens Settings. The app shell, which owns that window, sets it.
    @ObservationIgnored public var openSettings: @MainActor () -> Void = {}
    /// Records meetings. The app shell sets it, on a Mac that can.
    @ObservationIgnored public weak var meetingsController: MeetingsController?
    /// A recording asked for from the window opens in it once it starts.
    @ObservationIgnored var opensNextRecording = false

    /// The page on show. Each page starts without a search.
    public var page = Page.home {
        didSet { if page != oldValue { search = "" } }
    }
    /// Where the window puts its pages, as chosen in Settings.
    public private(set) var layout = HomeLayout.sidebar
    private(set) var summary = HomeSummary()
    private(set) var transcripts: [SavedDictation] = []
    private(set) var history: DictationHistory = .all
    private(set) var error: String?
    private(set) var copiedID: UUID?
    /// The meetings kept, newest first, and their folders, in the order they were made.
    private(set) var meetings: [Meeting] = []
    private(set) var folders: [MeetingFolder] = []
    /// The Meetings page lists one folder's meetings, or all of them with nil.
    var meetingFolder: UUID?
    /// The meeting open on the Meetings page, or nil for the list.
    var openMeetingID: UUID? {
        didSet { if openMeetingID != oldValue { openMeetingChanged() } }
    }
    /// The open meeting's transcript.
    private(set) var openTurns: [MeetingTurn] = []
    /// The open meeting's screen pictures, in the order they were taken.
    private(set) var openPictures: [MeetingPicture] = []
    /// Words to find in the open meeting's transcript. Turns selected that it hides are let go, so that Delete only
    /// deletes turns on show.
    var transcriptSearch = "" {
        didSet { if transcriptSearch != oldValue { keepShownSelection() } }
    }
    /// Whether the open meeting's page is selecting turns, to delete them together.
    private(set) var isSelectingTurns = false
    /// The turns selected, by their place in the transcript.
    private(set) var selectedTurns: Set<Int> = []
    /// The turn clicked last while selecting, from which a Shift-click selects every turn in between.
    @ObservationIgnored private var selectionAnchor: Int?
    /// The meetings whose transcripts hold the search's words.
    private(set) var meetingsSaying: Set<UUID> = []
    /// A turn just copied, by its place in the transcript.
    private(set) var copiedTurn: Int?
    /// Whether the open meeting's sound is still kept, so its transcript can be written again after a failure.
    private(set) var openSoundKept = false
    /// The chat under the open meeting, once it has a transcript.
    private(set) var meetingChat: MeetingChatModel?
    /// A turn a time in a chat answer pointed to, by its place in the transcript, lit for a moment.
    private(set) var litTurn: Int?
    /// Asks the transcript to scroll to a turn; changes with each jump, so the same turn can be jumped to again.
    private(set) var turnJump: TurnJump?
    @ObservationIgnored var litTask: Task<Void, Never>?
    /// A model chosen in Settings › Meetings shows in the open meeting's chat at once.
    @ObservationIgnored private var chatModelObserver: (any NSObjectProtocol)?
    /// The keys that proofread a selection and that dictate, as Settings shows them, for the tiles that invite.
    private(set) var proofreadKeys: String?
    private(set) var dictationKeys: String?
    /// Transcripts shown in full.
    var expanded: Set<UUID> = []
    var search = "" {
        didSet {
            guard search != oldValue else { return }
            shownCount = pageSize
            findMeetingsSaying()
        }
    }
    /// How many transcripts show at first and how many more each Show More adds, as chosen in Settings.
    private(set) var pageSize = AppPreferences.homeTranscriptChoices[0]
    /// How many of the matching transcripts are drawn. Only these are laid out, so hundreds kept don't slow the window.
    private(set) var shownCount = AppPreferences.homeTranscriptChoices[0]
    var period = HomeSummary.Period.week {
        didSet { if period != oldValue { summarize() } }
    }

    public init(services: AppServices) {
        self.services = services
        chatModelObserver = NotificationCenter.default.addObserver(
            forName: MeetingChatModel.modelDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.meetingChat?.preferencesChanged() }
        }
    }

    /// The transcripts that match the search, in their words or their app's name.
    var shownTranscripts: [SavedDictation] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return transcripts }
        return transcripts.filter {
            $0.text.localizedCaseInsensitiveContains(query) || ($0.appName?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    /// How many matching transcripts Show More would still reveal.
    var hiddenCount: Int { max(shownTranscripts.count - shownCount, 0) }

    func showMore() {
        shownCount += pageSize
    }

    /// Back to the first few, for when the window opens again.
    public func showFirstTranscripts() {
        shownCount = pageSize
    }

    /// Reads only what Settings may have changed about the window while it was open: how many transcripts to show,
    /// and its layout.
    public func readWindowPreferences() {
        guard let preferences = try? services.settings.preferences() else { return }
        setPageSize(preferences.homeTranscripts)
        layout = preferences.homeLayout
    }

    private func setPageSize(_ size: Int) {
        guard size != pageSize else { return }
        pageSize = size
        shownCount = size
    }

    /// The drawn transcripts day by day, newest first.
    var days: [Day] { days(of: shownTranscripts.prefix(shownCount)) }

    /// Every transcript that matches the search, day by day, for the Dictations page.
    var allDays: [Day] { days(of: shownTranscripts[...]) }

    /// The days the stretch on show covers, such as "14 – 20 December", or since when it counts for All time.
    var periodRange: String? {
        let interval: DateInterval?
        switch period {
        case .week: interval = calendar.dateInterval(of: .weekOfYear, for: now)
        case .month: interval = calendar.dateInterval(of: .month, for: now)
        case .all:
            return summary.countedSince.map { "Since \($0.formatted(.dateTime.month(.wide).year()))" }
        }
        guard let interval else { return nil }
        // The interval ends at the next stretch's first moment; its last day is the one before.
        let last = interval.end.addingTimeInterval(-1)
        return (interval.start..<last).formatted(.interval.day().month(.wide))
    }

    private func days(of transcripts: ArraySlice<SavedDictation>) -> [Day] {
        var days: [Day] = []
        var title = ""
        var items: [SavedDictation] = []
        for dictation in transcripts {
            let heading = HomeFormat.day(dictation.date, now: now, calendar: calendar)
            if heading != title, !items.isEmpty {
                days.append(Day(title: title, items: items))
                items = []
            }
            title = heading
            items.append(dictation)
        }
        if !items.isEmpty { days.append(Day(title: title, items: items)) }
        return days
    }

    public func reload(now: Date = Date(), calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
        do {
            transcripts = try services.dictations?.savedDictations() ?? []
            counts = try services.dictations?.dictationCounts(since: .distantPast) ?? []
            actions = try services.actions?.actions(since: .distantPast) ?? []
            let preferences = (try? services.settings.preferences()) ?? AppPreferences()
            history = preferences.dictationHistory
            setPageSize(preferences.homeTranscripts)
            layout = preferences.homeLayout
            proofreadKeys = preferences.combo(for: .proofread)?.displayString
            dictationKeys = (preferences.dictationHoldKey ?? preferences.dictationLongKey)?.displayName
                ?? (preferences.combo(for: .dictateHold) ?? preferences.combo(for: .dictateLong))?.displayString
            expanded.formIntersection(transcripts.map(\.id))
            try reloadMeetings()
            meetingChat?.preferencesChanged()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        summarize()
    }

    private func summarize() {
        summary = HomeSummary.make(counts: counts, actions: actions, period: period, now: now, calendar: calendar)
    }

    /// Where the app a dictation went into is, for its icon. Looked up once for each name.
    func appURL(named name: String?) -> URL? {
        guard let name, !name.isEmpty else { return nil }
        if let known = appURLs[name] { return known }
        let url = services.system.applicationURL(named: name)
        appURLs[name] = url
        return url
    }

    func copy(_ dictation: SavedDictation) {
        services.system.copyToClipboard(dictation.text)
        copiedID = dictation.id
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.copiedID = nil
        }
    }

    func toggleExpanded(_ id: UUID) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    func delete(id: UUID) {
        change { try services.dictations?.deleteDictation(id: id) }
    }

    func deleteAll() {
        change { try services.dictations?.deleteAllDictations() }
    }

    /// How many transcripts the choice would delete now. None keeps the old ones and only stops keeping more.
    func transcriptsDeleted(by history: DictationHistory) -> Int {
        guard history != .off, let limit = history.limit else { return 0 }
        return max(transcripts.count - limit, 0)
    }

    func setHistory(_ history: DictationHistory) {
        do {
            var preferences = try services.settings.preferences()
            preferences.dictationHistory = history
            try services.settings.setPreferences(preferences)
            self.history = history
        } catch {
            self.error = error.localizedDescription
            return
        }
        guard transcriptsDeleted(by: history) > 0, let limit = history.limit else { return }
        change { try services.dictations?.trimDictations(keepingNewest: limit) }
    }

    private func change(_ body: () throws -> Void) {
        do {
            try body()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        reload(now: now, calendar: calendar)
    }
}

// MARK: - Meetings

extension HomeViewModel {
    /// A row of the sidebar: a page, or the Meetings page on every meeting (nil) or on one folder.
    enum SidebarItem: Hashable {
        case page(Page)
        case meetings(folder: UUID?)
    }

    /// A turn of the open meeting's transcript, by its place in it.
    struct ShownTurn: Identifiable, Equatable {
        let id: Int
        let turn: MeetingTurn
    }

    /// A request to scroll the transcript to a turn.
    struct TurnJump: Equatable {
        let id = UUID()
        let turn: Int
    }

    var sidebarItem: SidebarItem {
        page == .meetings ? .meetings(folder: meetingFolder) : .page(page)
    }

    func choose(_ item: SidebarItem) {
        switch item {
        case .page(let page): self.page = page
        case .meetings(let folder): showMeetings(in: folder)
        }
    }

    /// The Meetings page, listing one folder's meetings, or all of them with nil.
    func showMeetings(in folder: UUID?) {
        meetingFolder = folder
        openMeetingID = nil
        page = .meetings
    }

    /// The Meetings page on All Meetings, as the meeting item in the menu bar opens it.
    public func showAllMeetings() {
        showMeetings(in: nil)
    }

    /// Opens a meeting on the Meetings page.
    public func showMeeting(_ id: UUID) {
        page = .meetings
        openMeetingID = id
    }

    var openMeeting: Meeting? {
        guard let openMeetingID else { return nil }
        return meetings.first { $0.id == openMeetingID }
    }

    /// The meetings on show: the chosen folder's, and of those, the ones whose name, app or words hold the search.
    var shownMeetings: [Meeting] {
        let inFolder = meetingFolder.map { folder in meetings.filter { $0.folderID == folder } } ?? meetings
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return inFolder }
        return inFolder.filter { meeting in
            meeting.title.localizedCaseInsensitiveContains(query)
                || (meeting.app?.name.localizedCaseInsensitiveContains(query) ?? false)
                || meetingsSaying.contains(meeting.id)
        }
    }

    /// The meetings on show day by day, newest first.
    var meetingDays: [MeetingDay] {
        var days: [MeetingDay] = []
        var title = ""
        var items: [Meeting] = []
        for meeting in shownMeetings {
            let heading = HomeFormat.day(meeting.startedAt, now: now, calendar: calendar)
            if heading != title, !items.isEmpty {
                days.append(MeetingDay(title: title, items: items))
                items = []
            }
            title = heading
            items.append(meeting)
        }
        if !items.isEmpty { days.append(MeetingDay(title: title, items: items)) }
        return days
    }

    /// How many meetings a folder holds, or how many there are in all with nil.
    func meetingCount(in folder: UUID?) -> Int {
        guard let folder else { return meetings.count }
        return meetings.filter { $0.folderID == folder }.count
    }

    func folder(_ id: UUID?) -> MeetingFolder? {
        guard let id else { return nil }
        return folders.first { $0.id == id }
    }

    /// The Meetings page's title: the folder's name, or All Meetings.
    var meetingsTitle: String { folder(meetingFolder)?.name ?? "All Meetings" }

    /// The open meeting's turns that hold the words searched for, or all of them.
    var shownTurns: [ShownTurn] {
        let query = transcriptSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return openTurns.enumerated().compactMap { index, turn in
            guard query.isEmpty || turn.text.localizedCaseInsensitiveContains(query) else { return nil }
            return ShownTurn(id: index, turn: turn)
        }
    }

    /// The pictures shown with each turn, by the turn's index.
    var picturesByTurn: [Int: [MeetingPicture]] {
        ScreenText.byTurn(openPictures, turns: openTurns)
    }

    /// Where a picture's file is, while this Mac keeps it.
    func pictureFile(_ picture: MeetingPicture) -> URL? {
        services.meetings?.pictures?.pictureFile(picture)
    }

    /// The meeting being recorded now, when the window's open meeting is it.
    var openRecording: MeetingsController.Recording? {
        guard let recording = meetingsController?.recording, recording.id == openMeetingID else { return nil }
        return recording
    }

    /// Reads the meetings again after the recording changed one, without the rest of the window.
    public func meetingsChanged() {
        do {
            try reloadMeetings()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func reloadMeetings() throws {
        guard let store = services.meetings?.store else { return }
        meetings = try store.meetings()
        folders = try store.meetingFolders()
        if let folder = meetingFolder, !folders.contains(where: { $0.id == folder }) {
            meetingFolder = nil
        }
        if let id = openMeetingID {
            if meetings.contains(where: { $0.id == id }) { readOpenMeeting() } else { openMeetingID = nil }
        }
        findMeetingsSaying()
        // A recording asked for from the window opens in it once it starts, or not at all when it couldn't.
        if opensNextRecording, let controller = meetingsController {
            if let recording = controller.recording {
                opensNextRecording = false
                showMeeting(recording.id)
            } else if controller.error != nil {
                opensNextRecording = false
            }
        }
    }

    func openMeetingChanged() {
        stopSelectingTurns()
        transcriptSearch = ""
        copiedTurn = nil
        litTurn = nil
        turnJump = nil
        meetingChat?.close()
        meetingChat = nil
        readOpenMeeting()
    }

    private func readOpenMeeting() {
        guard let id = openMeetingID, let parts = services.meetings else {
            stopSelectingTurns()
            openTurns = []
            openPictures = []
            openSoundKept = false
            return
        }
        let turns = (try? parts.store.turns(ofMeeting: id)) ?? []
        // Turns are selected by their place, which means another turn once the transcript changed, as by iCloud.
        if turns != openTurns {
            selectedTurns = []
            selectionAnchor = nil
        }
        openTurns = turns
        openPictures = (try? parts.pictures?.pictures(ofMeeting: id)) ?? []
        openSoundKept = openMeeting?.state == .failed && parts.recorder.sound(of: id) != nil
        if openMeeting?.state != .ready || openTurns.isEmpty { stopSelectingTurns() }
        makeMeetingChat()
    }

    /// The chat comes with a transcript that has words, and stays while the meeting is open, so a reload doesn't
    /// stop an answer being written.
    private func makeMeetingChat() {
        guard let id = openMeetingID, openMeeting?.state == .ready, !openTurns.isEmpty,
              services.meetings?.chat != nil, services.meetings?.chats != nil
        else {
            meetingChat?.close()
            meetingChat = nil
            return
        }
        guard meetingChat?.meetingID != id else { return }
        meetingChat = MeetingChatModel(meetingID: id, services: services) { [weak self] in
            guard let self, let meeting = self.openMeeting else { return ([], []) }
            let people = (try? self.services.calendar?.people.people(ofMeeting: meeting.id)) ?? []
            return (MeetingText.chatHeading(of: meeting, people: people), self.openTurns)
        }
    }

    /// Scrolls the transcript to the turn said at a time an answer cites, and lights it for a moment.
    func jump(toSecond seconds: TimeInterval) {
        guard let index = MeetingChat.turnIndex(at: seconds, in: openTurns) else { return }
        // A search could hide the turn.
        transcriptSearch = ""
        litTurn = index
        turnJump = TurnJump(turn: index)
        litTask?.cancel()
        litTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.litTurn = nil
        }
    }

    /// Finds the meetings whose transcripts hold the search's words. Only the Meetings page searches them.
    func findMeetingsSaying() {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard page == .meetings, !query.isEmpty, let store = services.meetings?.store else {
            if !meetingsSaying.isEmpty { meetingsSaying = [] }
            return
        }
        meetingsSaying = (try? store.meetingIDs(saying: query)) ?? []
    }

    // MARK: Recording

    /// Record, from the window: the call going on, or with none, the microphone and everything the Mac plays. The
    /// window shows the recording once it starts.
    func record() {
        guard let controller = meetingsController, !controller.isRecording else { return }
        opensNextRecording = true
        controller.record()
    }

    func stopRecording() {
        meetingsController?.stopRecording()
    }

    /// Writes a failed meeting's transcript again, from its kept sound.
    func tryAgain(_ id: UUID) {
        meetingsController?.tryAgain(id)
        openSoundKept = false
    }

    // MARK: Changing meetings

    func renameMeeting(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        changeMeeting(id) { $0.title = name }
    }

    func moveMeeting(_ id: UUID, to folder: UUID?) {
        changeMeeting(id) { $0.folderID = folder }
    }

    /// Deletes a meeting, its transcript and any sound kept of it. The one being recorded is stopped first, by Stop.
    func deleteMeeting(_ id: UUID) {
        guard let parts = services.meetings, meetingsController?.recording?.id != id else { return }
        change { try parts.store.deleteMeeting(id: id) }
        // A transcript being written deletes the sound itself once it finds the meeting gone.
        if meetingsController?.writing.contains(id) != true {
            parts.recorder.deleteSound(of: id)
        }
    }

    /// Reads the meeting as saved now, so a change the recording made meanwhile is kept, changes it and saves it.
    private func changeMeeting(_ id: UUID, _ body: (inout Meeting) -> Void) {
        guard let store = services.meetings?.store else { return }
        change {
            guard var meeting = try store.meeting(id: id) else { return }
            body(&meeting)
            try store.saveMeeting(meeting)
        }
        // A renamed or moved meeting's exported file follows it.
        meetingsController?.exportMeetings()
    }

    // MARK: Deleting turns

    /// Starts selecting turns of the open meeting, with none selected, to delete several together.
    func selectTurns() {
        guard openMeeting?.state == .ready, !openTurns.isEmpty else { return }
        isSelectingTurns = true
        selectedTurns = []
        selectionAnchor = nil
    }

    /// Stops selecting turns, deleting nothing.
    func stopSelectingTurns() {
        isSelectingTurns = false
        selectedTurns = []
        selectionAnchor = nil
    }

    /// Selects a turn, or lets it go when it was selected. With `extending`, as with Shift held, every turn on show
    /// from the one clicked last to this one is selected.
    func toggleTurn(_ index: Int, extending: Bool = false) {
        guard isSelectingTurns, openTurns.indices.contains(index) else { return }
        if extending, let anchor = selectionAnchor, anchor != index {
            let between = min(anchor, index)...max(anchor, index)
            selectedTurns.formUnion(shownTurns.map(\.id).filter { between.contains($0) })
        } else if selectedTurns.contains(index) {
            selectedTurns.remove(index)
        } else {
            selectedTurns.insert(index)
        }
        selectionAnchor = index
    }

    /// The screen pictures shown under the selected turns, which are deleted with them.
    var picturesOfSelectedTurns: [MeetingPicture] {
        let byTurn = picturesByTurn
        return selectedTurns.sorted().flatMap { byTurn[$0] ?? [] }
    }

    /// Deletes the selected turns from the open meeting's transcript, with the screen pictures shown under them, and
    /// stops selecting. The other turns keep their times. The exported file is written again, and iCloud sends the
    /// shorter transcript.
    func deleteSelectedTurns() {
        guard let id = openMeetingID, let parts = services.meetings, openMeeting?.state == .ready else { return }
        let turns = openTurns
        let doomed = selectedTurns.filter { turns.indices.contains($0) }
        guard !doomed.isEmpty else { return }
        let pictures = Set(picturesOfSelectedTurns.map(\.id))
        let kept = turns.indices.filter { !doomed.contains($0) }.map { turns[$0] }
        change {
            // A transcript that changed meanwhile, as from another Mac, isn't overwritten: the page shows it instead.
            guard try parts.store.turns(ofMeeting: id) == turns else { return }
            // The pictures go first, so iCloud never sends the shorter transcript with them.
            try parts.pictures?.deletePictures(pictures, ofMeeting: id)
            try parts.store.setTurns(kept, ofMeeting: id)
        }
        stopSelectingTurns()
        meetingsController?.exportMeetings()
    }

    // MARK: Naming speakers

    /// Gives every turn `speaker` said in the open meeting the name typed: a person's name, or Others or Speaker 2
    /// when those are typed. You stays the microphone's. The rename is made on the transcript as saved now, so a change
    /// from another Mac meanwhile is kept. The exported file is written again, and iCloud sends the transcript.
    func renameSpeaker(_ speaker: MeetingSpeaker, to text: String) {
        guard speaker != .you, let id = openMeetingID, let store = services.meetings?.store,
              openMeeting?.state == .ready, let name = MeetingSpeaker.typed(text), name != speaker else { return }
        change {
            let turns = try store.turns(ofMeeting: id)
            guard turns.contains(where: { $0.speaker == speaker }) else { return }
            try store.setTurns(MeetingTurns.renaming(speaker, to: name, in: turns), ofMeeting: id)
        }
        meetingsController?.exportMeetings()
    }

    /// Lets go of selected turns the search hides.
    private func keepShownSelection() {
        guard !selectedTurns.isEmpty else { return }
        selectedTurns.formIntersection(shownTurns.map(\.id))
    }

    // MARK: Folders

    /// Makes a folder and returns it, or nil for a name of only spaces.
    @discardableResult
    func newFolder(named name: String) -> UUID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let store = services.meetings?.store else { return nil }
        let folder = MeetingFolder(name: name, createdAt: Date())
        change { try store.saveMeetingFolder(folder) }
        return folders.contains { $0.id == folder.id } ? folder.id : nil
    }

    func renameFolder(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let store = services.meetings?.store, var folder = folder(id) else { return }
        folder.name = name
        change { try store.saveMeetingFolder(folder) }
        meetingsController?.exportMeetings()
    }

    /// Deletes a folder. Its meetings stay, in no folder.
    func deleteFolder(_ id: UUID) {
        guard let store = services.meetings?.store else { return }
        if meetingFolder == id { meetingFolder = nil }
        change { try store.deleteMeetingFolder(id: id) }
        meetingsController?.exportMeetings()
    }

    // MARK: Copying

    /// Copies a meeting's transcript with its title and when it was, or only its words.
    func copyMeeting(_ meeting: Meeting, style: MeetingCopyStyle = .full) {
        guard let store = services.meetings?.store,
              let turns = try? store.turns(ofMeeting: meeting.id), !turns.isEmpty
        else { return }
        let text = MeetingTranscript.text(of: turns, style: style, heading: MeetingText.heading(of: meeting))
        services.system.copyToClipboard(text)
        showCopied(meeting.id)
    }

    /// Copies what live text has written so far of the meeting being recorded.
    func copyLiveText() {
        guard let recording = meetingsController?.recording, !recording.liveTurns.isEmpty else { return }
        let heading = meetings.first { $0.id == recording.id }.map(MeetingText.heading(of:)) ?? []
        services.system.copyToClipboard(MeetingTranscript.text(of: recording.liveTurns, style: .full, heading: heading))
        showCopied(recording.id)
    }

    /// Copies one turn's words.
    func copyTurn(_ shown: ShownTurn) {
        services.system.copyToClipboard(shown.turn.text)
        copiedTurn = shown.id
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.copiedTurn = nil
        }
    }

    private func showCopied(_ id: UUID) {
        copiedID = id
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.copiedID = nil
        }
    }
}
