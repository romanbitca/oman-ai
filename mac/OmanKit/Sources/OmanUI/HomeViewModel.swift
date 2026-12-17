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

    /// Posted after Import Data… added something, so the window shows it.
    public static let dataDidImport = Notification.Name("OmanDataDidImport")

    @ObservationIgnored let services: AppServices
    @ObservationIgnored var copiedTask: Task<Void, Never>?
    @ObservationIgnored private var appURLs: [String: URL?] = [:]
    @ObservationIgnored var now = Date()
    @ObservationIgnored var calendar = Calendar.current
    /// Opens Settings. The app shell, which owns that window, sets it.
    @ObservationIgnored public var openSettings: @MainActor () -> Void = {}
    /// Records meetings. The app shell sets it, on a Mac that can.
    @ObservationIgnored public weak var meetingsController: MeetingsController?
    /// A recording asked for from the window opens in it once it starts.
    @ObservationIgnored var opensNextRecording = false
    /// Whether the window is on show. Until it is, and once it closes, a change is only noted, and read when it shows.
    @ObservationIgnored public var isShown = false
    /// Whether what the window shows changed since it was read, as it has before the first read.
    @ObservationIgnored private var isStale = true
    /// Whether the window has read what it shows, so that it can open at once with that while it reads again.
    @ObservationIgnored public private(set) var hasRead = false
    /// The read under way off the main thread. A newer read, or one on the main thread, drops what it finds.
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// Each stretch's summary, made with every read, so that choosing another stretch shows it at once.
    @ObservationIgnored private var summaries: [HomeSummary.Period: HomeSummary] = [:]
    @ObservationIgnored private var activityObserver: (any NSObjectProtocol)?

    /// The page on show. Each page starts without a search.
    public var page = Page.home {
        didSet { if page != oldValue { search = "" } }
    }
    /// Where the window puts its pages, as chosen in Settings.
    public private(set) var layout = HomeLayout.sidebar
    private(set) var summary = HomeSummary()
    private(set) var transcripts: [SavedDictation] = []
    /// The transcripts that match the search, in their words or their app's name.
    private(set) var shownTranscripts: [SavedDictation] = []
    /// Every transcript that matches the search, day by day, for the Dictations page.
    private(set) var allDays: [Day] = []
    private(set) var history: DictationHistory = .all
    private(set) var error: String?
    private(set) var copiedID: UUID?
    /// The meetings kept, newest first, and their folders, in the order they were made.
    private(set) var meetings: [Meeting] = []
    private(set) var folders: [MeetingFolder] = []
    /// The meetings on show: the chosen folder's, and of those, the ones whose name, app or words hold the search.
    private(set) var shownMeetings: [Meeting] = []
    /// The meetings on show day by day, newest first.
    private(set) var meetingDays: [MeetingDay] = []
    /// The Meetings page lists one folder's meetings, or all of them with nil.
    var meetingFolder: UUID? {
        didSet { if meetingFolder != oldValue { listMeetings() } }
    }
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
    /// A choice made in Settings, such as the meeting chat's model or how many transcripts show, shows at once.
    @ObservationIgnored private var preferencesObserver: (any NSObjectProtocol)?
    /// The keys that proofread a selection and that dictate, as Settings shows them, for the tiles that invite.
    private(set) var proofreadKeys: String?
    private(set) var dictationKeys: String?
    /// Transcripts shown in full.
    var expanded: Set<UUID> = []
    /// What is typed in the page's search field. The lists follow it once typing pauses.
    var search = "" {
        didSet { if search != oldValue { searchChanged() } }
    }
    /// The words the lists are filtered by: the search, once typing paused and the meetings' words were looked through.
    private(set) var appliedSearch = ""
    /// How long the search waits for typing to pause before it looks. Tests set it to zero.
    @ObservationIgnored var searchDelay: Duration = .milliseconds(200)
    /// The search waiting for typing to pause, or looking through the meetings' words off the main thread.
    @ObservationIgnored private var searching: Task<Void, Never>?
    /// How many transcripts show at first and how many more each Show More adds, as chosen in Settings.
    private(set) var pageSize = AppPreferences.homeTranscriptChoices[0]
    /// How many of the matching transcripts are drawn. Only these are laid out, so hundreds kept don't slow the window.
    private(set) var shownCount = AppPreferences.homeTranscriptChoices[0]
    var period = HomeSummary.Period.week {
        didSet { if period != oldValue, let made = summaries[period] { summary = made } }
    }

    /// `activity` is where the database says what changed; tests give each window one of its own.
    public init(services: AppServices, activity: NotificationCenter = .default) {
        self.services = services
        preferencesObserver = NotificationCenter.default.addObserver(
            forName: PreferencesStore.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.preferencesChanged() }
        }
        activityObserver = activity.addObserver(
            forName: ActivityChanges.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.activityChanged() }
        }
    }

    private func preferencesChanged() {
        guard let preferences = try? services.settings.preferences() else { return }
        apply(preferences)
    }

    /// What the window shows from the settings.
    private func apply(_ preferences: AppPreferences) {
        history = preferences.dictationHistory
        setPageSize(preferences.homeTranscripts)
        layout = preferences.homeLayout
        proofreadKeys = preferences.combo(for: .proofread)?.displayString
        dictationKeys = (preferences.dictationHoldKey ?? preferences.dictationLongKey)?.displayName
            ?? (preferences.combo(for: .dictateHold) ?? preferences.combo(for: .dictateLong))?.displayString
        meetingChat?.preferencesChanged()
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

    /// The drawn transcripts day by day, newest first: the first of `allDays`, without writing a heading again.
    var days: [Day] {
        var left = shownCount
        var days: [Day] = []
        for day in allDays where left > 0 {
            let items = Array(day.items.prefix(left))
            days.append(Day(title: day.title, items: items))
            left -= items.count
        }
        return days
    }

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

    /// Items, newest first, under their days' headings. A day's heading is written once, not for each item.
    static func byDay<Item>(
        _ items: [Item], date: (Item) -> Date, now: Date, calendar: Calendar
    ) -> [(title: String, items: [Item])] {
        var days: [(title: String, items: [Item])] = []
        var day: DateInterval?
        for item in items {
            let when = date(item)
            if let day, when >= day.start, when < day.end, !days.isEmpty {
                days[days.count - 1].items.append(item)
                continue
            }
            day = calendar.dateInterval(of: .day, for: when)
            let title = HomeFormat.day(when, now: now, calendar: calendar)
            if title == days.last?.title {
                days[days.count - 1].items.append(item)
            } else {
                days.append((title, [item]))
            }
        }
        return days
    }

    /// Filters the transcripts by the search and puts them under their days. Done when either changes, never while
    /// the list is drawn.
    private func listTranscripts() {
        let query = appliedSearch
        let shown = query.isEmpty ? transcripts : transcripts.filter {
            $0.text.localizedCaseInsensitiveContains(query) || ($0.appName?.localizedCaseInsensitiveContains(query) ?? false)
        }
        let days = Self.byDay(shown, date: \.date, now: now, calendar: calendar).map { Day(title: $0.title, items: $0.items) }
        if shown != shownTranscripts { shownTranscripts = shown }
        if days != allDays { allDays = days }
    }

    // MARK: Reading

    /// Reads what the window shows again, off the main thread, when something changed since it was read or the day
    /// did, and only while the window is open. Returns the read, or nil when there was nothing to read.
    @discardableResult
    public func refresh(now: Date = Date(), calendar: Calendar = .current) -> Task<Void, Never>? {
        let isNewDay = !calendar.isDate(now, inSameDayAs: self.now)
        guard isShown, isStale || isNewDay else { return nil }
        isStale = false
        reading?.cancel()
        let dictations = services.dictations
        let actions = services.actions
        let signpost = Signposts.begin(.windowRead)
        let read = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try HomeData.read(dictations: dictations, actions: actions, now: now, calendar: calendar) }
            }.value
            Signposts.end(.windowRead, signpost)
            guard !Task.isCancelled, let self else { return }
            self.reading = nil
            switch result {
            case .success(let data):
                self.show(data, now: now, calendar: calendar)
                self.error = nil
            case .failure(let error):
                self.error = error.localizedDescription
                self.isStale = true
            }
        }
        reading = read
        return read
    }

    /// Reads everything the window shows here and now, on the main thread, meetings too. The window itself reads with
    /// `refresh()`.
    public func reload(now: Date = Date(), calendar: Calendar = .current) {
        reading?.cancel()
        reading = nil
        isStale = false
        do {
            let data = try HomeData.read(dictations: services.dictations, actions: services.actions, now: now, calendar: calendar)
            show(data, now: now, calendar: calendar)
            try reloadMeetings()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Waits for the read under way. For tests.
    func readingSettled() async {
        await reading?.value
    }

    /// A dictation was kept, counted or deleted, or a text was written: an open window reads again, a closed one once
    /// it opens.
    private func activityChanged() {
        isStale = true
        refresh()
    }

    /// Data came from iCloud or a backup: the meetings are read again at once, the rest off the main thread.
    public func savedDataChanged() {
        isStale = true
        refresh()
        meetingsChanged()
    }

    /// Puts what was read on show.
    private func show(_ data: HomeData, now: Date, calendar: Calendar) {
        let isNewDay = !calendar.isDate(now, inSameDayAs: self.now)
        self.now = now
        self.calendar = calendar
        hasRead = true
        if data.transcripts != transcripts { transcripts = data.transcripts }
        summaries = data.summaries
        let made = data.summaries[period] ?? HomeSummary()
        if made != summary { summary = made }
        apply((try? services.settings.preferences()) ?? AppPreferences())
        expanded.formIntersection(transcripts.map(\.id))
        listTranscripts()
        // From a new day, the meetings' days are headed Today and Yesterday afresh.
        if isNewDay { listMeetings() }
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
        changeTranscripts({ try services.dictations?.deleteDictation(id: id) }) { $0.filter { $0.id != id } }
    }

    func deleteAll() {
        changeTranscripts({ try services.dictations?.deleteAllDictations() }) { _ in [] }
    }

    /// How many transcripts the choice would delete now. None keeps the old ones and only stops keeping more.
    func transcriptsDeleted(by history: DictationHistory) -> Int {
        guard history != .off, let limit = history.limit else { return 0 }
        return max(transcripts.count - limit, 0)
    }

    func setHistory(_ history: DictationHistory) {
        do {
            try services.settings.updatePreferences { $0.dictationHistory = history }
            self.history = history
        } catch {
            self.error = error.localizedDescription
            return
        }
        guard transcriptsDeleted(by: history) > 0, let limit = history.limit else { return }
        // The newest come first.
        changeTranscripts({ try services.dictations?.trimDictations(keepingNewest: limit) }) { Array($0.prefix(limit)) }
    }

    /// Deletes transcripts, then lists those left without reading them all again. The numbers are counted apart from
    /// the transcripts, so they stay.
    private func changeTranscripts(_ body: () throws -> Void, leaving left: ([SavedDictation]) -> [SavedDictation]) {
        do {
            try body()
            transcripts = left(transcripts)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        expanded.formIntersection(transcripts.map(\.id))
        listTranscripts()
    }

    /// Changes the meetings or their folders, then reads them again. The transcripts and the numbers stay as read.
    private func changeMeetings(_ body: () throws -> Void) {
        do {
            try body()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        meetingsChanged()
    }

    // MARK: Searching

    /// Typing waits for a pause before the lists follow. A search cleared, as on a new page, clears them at once.
    private func searchChanged() {
        searching?.cancel()
        searching = nil
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            applySearch("", saying: [])
            return
        }
        let delay = searchDelay
        searching = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled, let self else { return }
            let found = await self.meetingIDs(saying: query)
            guard !Task.isCancelled else { return }
            self.applySearch(query, saying: found)
        }
    }

    /// Waits for the search typed to be applied. For tests.
    func searchSettled() async {
        await searching?.value
    }

    /// The meetings whose transcripts hold the words, found off the main thread. Only the Meetings page looks.
    private func meetingIDs(saying query: String) async -> Set<UUID> {
        guard page == .meetings, !query.isEmpty, let store = services.meetings?.store else { return [] }
        return await Task.detached(priority: .userInitiated) {
            (try? store.meetingIDs(saying: query)) ?? []
        }.value
    }

    /// Filters both lists by the words, the meetings also by what was found said in them, in one step.
    private func applySearch(_ query: String, saying found: Set<UUID>) {
        if query != appliedSearch {
            appliedSearch = query
            shownCount = pageSize
            listTranscripts()
        }
        if found != meetingsSaying { meetingsSaying = found }
        listMeetings()
    }

    /// Looks for the search's words again after the meetings changed. While typing goes on, the search under way
    /// looks once it pauses.
    private func searchMeetingsAgain() {
        let query = appliedSearch
        guard page == .meetings, !query.isEmpty,
              search.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
        searching?.cancel()
        searching = Task { [weak self] in
            guard let self else { return }
            let found = await self.meetingIDs(saying: query)
            guard !Task.isCancelled else { return }
            self.applySearch(query, saying: found)
        }
    }
}

/// What the window reads from the database, read and summed up off the main thread.
struct HomeData: Sendable {
    var transcripts: [SavedDictation] = []
    var summaries: [HomeSummary.Period: HomeSummary] = [:]

    /// The transcripts kept, and every stretch's summary of everything counted.
    static func read(
        dictations: (any DictationStore)?, actions: (any ActionStore)?, now: Date, calendar: Calendar
    ) throws -> HomeData {
        let transcripts = try dictations?.savedDictations() ?? []
        let counts = try dictations?.dictationCounts(since: .distantPast) ?? []
        let written = try actions?.actions(since: .distantPast) ?? []
        var summaries: [HomeSummary.Period: HomeSummary] = [:]
        for period in HomeSummary.Period.allCases {
            summaries[period] = HomeSummary.make(counts: counts, actions: written, period: period, now: now, calendar: calendar)
        }
        return HomeData(transcripts: transcripts, summaries: summaries)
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

    /// Lists the chosen folder's meetings that hold the search, under their days. Done when any of those changes,
    /// never while the list is drawn.
    func listMeetings() {
        let inFolder = meetingFolder.map { folder in meetings.filter { $0.folderID == folder } } ?? meetings
        let query = appliedSearch
        let shown = query.isEmpty ? inFolder : inFolder.filter { meeting in
            meeting.title.localizedCaseInsensitiveContains(query)
                || (meeting.app?.name.localizedCaseInsensitiveContains(query) ?? false)
                || meetingsSaying.contains(meeting.id)
        }
        let days = Self.byDay(shown, date: \.startedAt, now: now, calendar: calendar).map {
            MeetingDay(title: $0.title, items: $0.items)
        }
        if shown != shownMeetings { shownMeetings = shown }
        if days != meetingDays { meetingDays = days }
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
        listMeetings()
        searchMeetingsAgain()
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
        changeMeetings { try parts.store.deleteMeeting(id: id) }
        // A transcript being written deletes the sound itself once it finds the meeting gone.
        if meetingsController?.writing.contains(id) != true {
            parts.recorder.deleteSound(of: id)
        }
    }

    /// Reads the meeting as saved now, so a change the recording made meanwhile is kept, changes it and saves it.
    private func changeMeeting(_ id: UUID, _ body: (inout Meeting) -> Void) {
        guard let store = services.meetings?.store else { return }
        changeMeetings {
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
        changeMeetings {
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
        changeMeetings {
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
        changeMeetings { try store.saveMeetingFolder(folder) }
        return folders.contains { $0.id == folder.id } ? folder.id : nil
    }

    func renameFolder(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let store = services.meetings?.store, var folder = folder(id) else { return }
        folder.name = name
        changeMeetings { try store.saveMeetingFolder(folder) }
        meetingsController?.exportMeetings()
    }

    /// Deletes a folder. Its meetings stay, in no folder.
    func deleteFolder(_ id: UUID) {
        guard let store = services.meetings?.store else { return }
        if meetingFolder == id { meetingFolder = nil }
        changeMeetings { try store.deleteMeetingFolder(id: id) }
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
