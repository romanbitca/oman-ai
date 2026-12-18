import Foundation
import Observation
import OmanCore

/// OmanAI's own window: what it did for the person in a stretch of time, and their transcripts. The Meetings page's
/// part is in HomeViewModel+Meetings. Swift's `private(set)` reaches one file only, so what that file changes has an
/// internal setter; nothing but this model sets it.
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
            case .dictations: "Dictation"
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
    /// Opens Settings on a part of its Meetings page, for a meeting's page that names a setting there.
    @ObservationIgnored public var openMeetingSettings: @MainActor (MeetingSettingsPart) -> Void = { _ in }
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
    /// Whether the meetings list has been read. Each change to the meetings reads it again; until one comes, the
    /// window's read reads it.
    @ObservationIgnored var hasReadMeetings = false
    /// The read under way off the main thread. A newer read, or one on the main thread, drops what it finds.
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// Each stretch's summary, made with every read, so that choosing another stretch shows it at once.
    @ObservationIgnored private var summaries: [HomeSummary.Period: HomeSummary] = [:]
    @ObservationIgnored private var activityObserver: (any NSObjectProtocol)?

    /// The page on show. Each page starts without a search. Choosing a page leaves Write.
    public var page = Page.home {
        didSet {
            if page != oldValue {
                search = ""
                stopSelectingMeetings()
            }
            isWriting = false
        }
    }
    /// Whether the Write page is on show, over the page it was opened from, which the sidebar and the tabs keep.
    var isWriting = false {
        didSet { if oldValue, !isWriting { write?.leave() } }
    }
    /// The Write page's text, result and choices, made the first time it opens and kept while OmanAI runs.
    private(set) var write: WriteModel?
    /// Where the window puts its pages, as chosen in Settings.
    public private(set) var layout = HomeLayout.sidebar
    private(set) var summary = HomeSummary()
    private(set) var transcripts: [SavedDictation] = []
    /// The transcripts that match the search, in their words or their app's name.
    private(set) var shownTranscripts: [SavedDictation] = []
    /// Every transcript that matches the search, day by day, for the Dictations page.
    private(set) var allDays: [Day] = []
    /// What Home's Recent lists. Choosing again starts from the first few.
    var recentKind = HomeRecentKind.all {
        didSet {
            guard recentKind != oldValue else { return }
            shownCount = pageSize
            listRecent()
        }
    }
    /// Everything Home's Recent lists, newest first, day by day.
    private(set) var recentAllDays: [HomeRecentDay] = []
    /// How many dictations and meetings Home's Recent lists in all.
    private(set) var recentTotal = 0
    /// Who was in each meeting, for its row.
    var meetingPeople: [UUID: [String]] = [:]
    /// The folder suggested for each meeting in none, from the meetings in folders, while Settings lets it suggest.
    var folderSuggestions: [UUID: FolderSuggestion] = [:]
    /// For the meetings in no folder that no folder fits, a folder to make, as from a repeating calendar event.
    var newFolderSuggestions: [UUID: NewFolderSuggestion] = [:]
    /// The folder chosen on Unfiled for a meeting, in place of the one suggested, until the meeting is moved. Nil is
    /// Choose Folder.
    var filingChoices: [UUID: UUID?] = [:]
    /// Whether Settings lets the window suggest folders.
    private(set) var suggestsFolders = true
    /// Who each meeting's event invited and the names its call gave, as read last, to suggest folders again from.
    @ObservationIgnored var suggestionPeople: (invited: [UUID: [CalendarPerson]], speakers: [UUID: [String]])
        = ([:], [:])
    private(set) var history: DictationHistory = .all
    var error: String?
    var copiedID: UUID?
    /// The meetings kept, newest first, and their folders, in the order they were made.
    var meetings: [Meeting] = []
    var folders: [MeetingFolder] = []
    /// The meetings on show: the chosen folder's, and of those, the ones whose name, app or words hold the search.
    var shownMeetings: [Meeting] = []
    /// The meetings on show day by day, newest first.
    var meetingDays: [MeetingDay] = []
    /// Which meetings the Meetings page lists: all, those in no folder, or one folder's.
    var meetingShelf = MeetingShelf.all {
        didSet {
            guard meetingShelf != oldValue else { return }
            stopSelectingMeetings()
            listMeetings()
        }
    }
    /// Whether the Meetings list is selecting meetings, to move, copy or delete several together.
    var isSelectingMeetings = false
    /// The meetings selected in the list.
    var selectedMeetings: Set<UUID> = []
    /// The meeting clicked last while selecting, from which a Shift-click selects every meeting in between.
    @ObservationIgnored var meetingAnchor: UUID?
    /// Whether the selected meetings were just copied, for a moment.
    var copiedSelection = false
    /// The meeting open on the Meetings page, or nil for the list.
    var openMeetingID: UUID? {
        didSet { if openMeetingID != oldValue { openMeetingChanged() } }
    }
    /// The open meeting's transcript.
    var openTurns: [MeetingTurn] = [] {
        didSet { if openTurns != oldValue { listTurns() } }
    }
    /// The open meeting's screen pictures, in the order they were taken.
    var openPictures: [MeetingPicture] = [] {
        didSet { if openPictures != oldValue { listTurns() } }
    }
    /// Words to find in the open meeting's transcript. Turns selected that it hides are let go, so that Delete only
    /// deletes turns on show.
    var transcriptSearch = "" {
        didSet {
            guard transcriptSearch != oldValue else { return }
            listTurns()
            keepShownSelection()
        }
    }
    /// The open meeting's turns that hold the words searched for, or all of them.
    var shownTurns: [ShownTurn] = []
    /// The pictures shown with each turn, by the turn's index.
    var picturesByTurn: [Int: [MeetingPicture]] = [:]
    /// How long each side talked in the open meeting.
    var openTalkTime: [MeetingTalkTime] = []
    /// Whether the open meeting's page is selecting turns, to delete them together.
    var isSelectingTurns = false
    /// The turns selected, by their place in the transcript.
    var selectedTurns: Set<Int> = []
    /// The turn clicked last while selecting, from which a Shift-click selects every turn in between.
    @ObservationIgnored var selectionAnchor: Int?
    /// The first turn that holds the search's words in each meeting that has one, shown under the meeting's name.
    private(set) var meetingLines: [UUID: MeetingTurn] = [:]
    /// A turn just copied, by its place in the transcript.
    var copiedTurn: Int?
    /// Whether the open meeting's sound is still kept, so its transcript can be written again after a failure.
    var openSoundKept = false
    /// The chat under the open meeting, once it has a transcript.
    var meetingChat: MeetingChatModel?
    /// A turn a time in a chat answer pointed to, by its place in the transcript, lit for a moment.
    var litTurn: Int?
    /// Asks the transcript to scroll to a turn; changes with each jump, so the same turn can be jumped to again.
    var turnJump: TurnJump?
    @ObservationIgnored var litTask: Task<Void, Never>?
    /// A choice made in Settings, such as the meeting chat's model or how many transcripts show, shows at once.
    @ObservationIgnored private var preferencesObserver: (any NSObjectProtocol)?
    /// The keys that proofread a selection and that dictate, as Settings shows them, for the tiles that invite.
    private(set) var proofreadKeys: String?
    private(set) var dictationKeys: String?
    /// Whether `dictationKeys` is held while speaking, or pressed once to start and again to stop.
    private(set) var dictationKeysAreHeld = true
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
        write?.panel.reloadChoices()
    }

    /// What the window shows from the settings.
    private func apply(_ preferences: AppPreferences) {
        history = preferences.dictationHistory
        setPageSize(preferences.homeTranscripts)
        layout = preferences.homeLayout
        proofreadKeys = preferences.combo(for: .proofread)?.displayString
        dictationKeys = (preferences.dictationHoldKey ?? preferences.dictationLongKey)?.displayName
            ?? (preferences.combo(for: .dictateHold) ?? preferences.combo(for: .dictateLong))?.displayString
        dictationKeysAreHeld = preferences.dictationHoldKey != nil
            || (preferences.dictationLongKey == nil && preferences.combo(for: .dictateHold) != nil)
        meetingChat?.preferencesChanged()
        if preferences.meetingSuggestsFolders != suggestsFolders {
            suggestsFolders = preferences.meetingSuggestsFolders
            suggestFolders()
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

    /// The drawn part of Home's Recent, day by day: the first of `recentAllDays`, without writing a heading again.
    var recentDays: [HomeRecentDay] {
        var left = shownCount
        var days: [HomeRecentDay] = []
        for day in recentAllDays where left > 0 {
            let items = Array(day.items.prefix(left))
            days.append(HomeRecentDay(title: day.title, items: items))
            left -= items.count
        }
        return days
    }

    /// How many more Show More would reveal in Home's Recent.
    var recentHidden: Int { max(recentTotal - shownCount, 0) }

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
        listRecent()
    }

    /// Puts the dictations and meetings Home's Recent lists under their days, without the search, which Home hasn't.
    /// Done when either list or the choice changes, never while the list is drawn.
    func listRecent() {
        let items = HomeRecentList.items(dictations: transcripts, meetings: meetings, kind: recentKind)
        let days = Self.byDay(items, date: \.date, now: now, calendar: calendar).map {
            HomeRecentDay(title: $0.title, items: $0.items)
        }
        if days != recentAllDays { recentAllDays = days }
        if items.count != recentTotal { recentTotal = items.count }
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
        let meetings = services.meetings?.store
        let signpost = Signposts.begin(.windowRead)
        let read = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    try HomeData.read(dictations: dictations, actions: actions, meetings: meetings, now: now, calendar: calendar)
                }
            }.value
            Signposts.end(.windowRead, signpost)
            guard !Task.isCancelled, let self else { return }
            self.reading = nil
            switch result {
            case .success(let data):
                self.show(data, now: now, calendar: calendar)
                self.error = nil
                // After OmanAI opens, no change to the meetings has read their list yet.
                if !self.hasReadMeetings {
                    do {
                        try self.reloadMeetings()
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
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
            let data = try HomeData.read(
                dictations: services.dictations, actions: services.actions, meetings: services.meetings?.store,
                now: now, calendar: calendar
            )
            show(data, now: now, calendar: calendar)
            try reloadMeetings()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Waits for the read under way, and for the one that replaced it if a change, such as another window's on the
    /// shared notification center, started a new read meanwhile: the replaced read shows nothing. For tests.
    func readingSettled() async {
        while let read = reading {
            await read.value
            if reading == read { return }
        }
    }

    /// A dictation was kept, counted or deleted, or a text was written: an open window reads again, a closed one once
    /// it opens.
    private func activityChanged() {
        isStale = true
        refresh()
    }

    /// Data came from iCloud or a backup: the meetings are read again at once, the rest off the main thread.
    public func savedDataChanged() {
        meetingsChanged()
    }

    /// A meeting ended, moved or went: Home's numbers are read again off the main thread, as after a dictation.
    func meetingNumbersChanged() {
        isStale = true
        refresh()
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

    // MARK: Write

    /// The Write page, as it was left, or empty the first time: the toolbar's Write.
    public func openWrite() {
        writeModel().open()
        isWriting = true
    }

    /// The Write page on a text of the person's: a dictation, or turns of a meeting.
    func openWrite(with text: String) {
        writeModel().begin(with: text)
        isWriting = true
    }

    /// Back to the page Write was opened from.
    func closeWrite() {
        isWriting = false
    }

    private func writeModel() -> WriteModel {
        if let write { return write }
        let made = WriteModel(services: services) { [weak self] in self?.openSettings() }
        write = made
        return made
    }

    // MARK: Searching

    /// Typing waits for a pause before the lists follow. A search cleared, as on a new page, clears them at once.
    private func searchChanged() {
        searching?.cancel()
        searching = nil
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            applySearch("", saying: [:])
            return
        }
        let delay = searchDelay
        searching = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled, let self else { return }
            let found = await self.firstTurns(saying: query)
            guard !Task.isCancelled else { return }
            self.applySearch(query, saying: found)
        }
    }

    /// Waits for the search typed to be applied. For tests.
    func searchSettled() async {
        await searching?.value
    }

    /// The first turn that holds the words in each meeting, found off the main thread. Only the Meetings page looks.
    private func firstTurns(saying query: String) async -> [UUID: MeetingTurn] {
        guard page == .meetings, !query.isEmpty, let store = services.meetings?.store else { return [:] }
        return await Task.detached(priority: .userInitiated) {
            (try? store.firstTurns(saying: query)) ?? [:]
        }.value
    }

    /// Filters both lists by the words, the meetings also by what was found said in them, in one step.
    private func applySearch(_ query: String, saying found: [UUID: MeetingTurn]) {
        if query != appliedSearch {
            appliedSearch = query
            shownCount = pageSize
            listTranscripts()
        }
        if found != meetingLines { meetingLines = found }
        listMeetings()
    }

    /// Looks for the search's words again after the meetings changed. While typing goes on, the search under way
    /// looks once it pauses.
    func searchMeetingsAgain() {
        let query = appliedSearch
        guard page == .meetings, !query.isEmpty,
              search.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
        searching?.cancel()
        searching = Task { [weak self] in
            guard let self else { return }
            let found = await self.firstTurns(saying: query)
            guard !Task.isCancelled else { return }
            self.applySearch(query, saying: found)
        }
    }
}

/// What the window reads from the database, read and summed up off the main thread.
struct HomeData: Sendable {
    var transcripts: [SavedDictation] = []
    var summaries: [HomeSummary.Period: HomeSummary] = [:]

    /// The transcripts kept, and every stretch's summary of everything counted and of the meetings.
    static func read(
        dictations: (any DictationStore)?, actions: (any ActionStore)?, meetings: (any MeetingStore)? = nil,
        now: Date, calendar: Calendar
    ) throws -> HomeData {
        let transcripts = try dictations?.savedDictations() ?? []
        let counts = try dictations?.dictationCounts(since: .distantPast) ?? []
        let written = try actions?.actions(since: .distantPast) ?? []
        let met = try meetings?.meetings() ?? []
        let folders = try meetings?.meetingFolders() ?? []
        let talk = try meetings?.talkByMeeting() ?? [:]
        var summaries: [HomeSummary.Period: HomeSummary] = [:]
        for period in HomeSummary.Period.allCases {
            summaries[period] = HomeSummary.make(
                counts: counts, actions: written, meetings: met, talk: talk, folders: folders,
                period: period, now: now, calendar: calendar
            )
        }
        return HomeData(transcripts: transcripts, summaries: summaries)
    }
}
