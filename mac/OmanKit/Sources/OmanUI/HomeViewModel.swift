import Foundation
import Observation
import OmanCore

/// OmanAI's own window: what it did for the person in a stretch of time, and their transcripts.
@MainActor
@Observable
public final class HomeViewModel {
    /// The window's pages, listed in the sidebar or in the toolbar's tabs.
    public enum Page: String, CaseIterable, Identifiable, Sendable {
        case home, dictations

        public var id: String { rawValue }

        var title: String {
            switch self {
            case .home: "Home"
            case .dictations: "Dictations"
            }
        }

        var symbol: String {
            switch self {
            case .home: "house"
            case .dictations: "waveform"
            }
        }
    }

    /// The transcripts of one day, under its heading.
    struct Day: Identifiable, Equatable {
        let title: String
        let items: [SavedDictation]
        var id: String { title }
    }

    /// Posted by Settings when the window's layout is chosen, so an open window switches at once.
    public static let layoutDidChange = Notification.Name("OmanHomeLayoutDidChange")

    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private var copiedTask: Task<Void, Never>?
    @ObservationIgnored private var counts: [DictationCount] = []
    @ObservationIgnored private var actions: [WritingAction] = []
    @ObservationIgnored private var appURLs: [String: URL?] = [:]
    @ObservationIgnored private var now = Date()
    @ObservationIgnored private var calendar = Calendar.current
    /// Opens Settings. The app shell, which owns that window, sets it.
    @ObservationIgnored public var openSettings: @MainActor () -> Void = {}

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
    /// The keys that proofread a selection and that dictate, as Settings shows them, for the tiles that invite.
    private(set) var proofreadKeys: String?
    private(set) var dictationKeys: String?
    /// Transcripts shown in full.
    var expanded: Set<UUID> = []
    var search = "" {
        didSet { if search != oldValue { shownCount = pageSize } }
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
