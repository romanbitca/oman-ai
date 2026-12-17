import Foundation
import Testing
@testable import OmanCore
@testable import OmanUI

/// OmanAI's window reads the database off the main thread, and only when something it shows changed.
@MainActor
@Suite struct WindowReadingTests {
    /// Counts how often the window reads the transcripts kept.
    final class CountingDictations: DictationStore, @unchecked Sendable {
        let base = FakeDictations()
        private let lock = NSLock()
        private var reads = 0

        var readCount: Int { lock.withLock { reads } }

        func recordDictationCount(_ count: DictationCount) throws { try base.recordDictationCount(count) }
        func dictationCounts(since date: Date) throws -> [DictationCount] { try base.dictationCounts(since: date) }
        func saveDictation(_ dictation: SavedDictation) throws { try base.saveDictation(dictation) }
        func savedDictations() throws -> [SavedDictation] {
            lock.withLock { reads += 1 }
            return try base.savedDictations()
        }
        func latestDictation() throws -> SavedDictation? { try base.latestDictation() }
        func deleteDictation(id: UUID) throws { try base.deleteDictation(id: id) }
        func deleteAllDictations() throws { try base.deleteAllDictations() }
        func trimDictations(keepingNewest count: Int) throws { try base.trimDictations(keepingNewest: count) }
    }

    private func dictation(_ seconds: TimeInterval, _ text: String) -> SavedDictation {
        SavedDictation(date: Date(timeIntervalSince1970: seconds), text: text, duration: 2, model: "apple", language: nil, appName: nil)
    }

    /// Where each test's database says what changed, apart from the other tests running alongside.
    private let activity = NotificationCenter()

    private func makeHome(_ store: CountingDictations, harness: Harness) -> HomeViewModel {
        let services = harness.services
        let home = HomeViewModel(services: AppServices(
            writing: services.writing, styles: services.styles, settings: services.settings, apiKeys: services.apiKeys,
            system: services.system, dictations: store, actions: services.actions
        ), activity: activity)
        home.searchDelay = .zero
        return home
    }

    @Test func theOpenWindowReadsAgainOnlyAfterAChange() async throws {
        let harness = Harness()
        let store = CountingDictations()
        store.base.seed([dictation(1, "First")])
        let home = makeHome(store, harness: harness)

        // A window not on show reads nothing.
        #expect(home.refresh() == nil)
        #expect(store.readCount == 0)

        home.isShown = true
        await home.refresh()?.value
        #expect(store.readCount == 1)
        #expect(home.transcripts.map(\.text) == ["First"])
        #expect(home.hasRead)

        // Opened again with nothing changed, it reads nothing.
        #expect(home.refresh() == nil)
        #expect(store.readCount == 1)

        // A dictation kept elsewhere: the database says so, and the open window reads again.
        try store.saveDictation(dictation(2, "Second"))
        activity.post(name: ActivityChanges.didChange, object: store)
        await home.readingSettled()
        #expect(store.readCount == 2)
        #expect(home.transcripts.map(\.text) == ["Second", "First"])
    }

    /// OmanAI opened with meetings kept, and nothing has changed them since: the window's first read lists them and
    /// their folders, as a change to the meetings would.
    @Test func theFirstReadListsTheMeetingsKept() async throws {
        let harness = MeetingHarness()
        let folder = MeetingFolder(name: "Clients")
        try harness.store.saveMeetingFolder(folder)
        let start = Date().addingTimeInterval(-7_200)
        let review = Meeting(
            title: "Design review", startedAt: start, endedAt: start.addingTimeInterval(1_800), app: .teams,
            folderID: folder.id
        )
        let standUp = Meeting(title: "Stand-up", startedAt: start.addingTimeInterval(-86_400), app: .teams)
        try harness.store.saveMeeting(review)
        try harness.store.saveMeeting(standUp)
        let home = HomeViewModel(services: harness.services, activity: activity)

        home.isShown = true
        home.refresh()
        await home.readingSettled()
        #expect(home.meetings.map(\.id) == [review.id, standUp.id])
        #expect(home.folders.map(\.id) == [folder.id])
        #expect(home.meetingCount(.all) == 2)
        #expect(home.meetingCount(.folder(folder.id)) == 1)
        #expect(home.meetingCount(.unfiled) == 1)
    }

    @Test func aClosedWindowNotesAChangeAndReadsItWhenItOpens() async throws {
        let harness = Harness()
        let store = CountingDictations()
        let home = makeHome(store, harness: harness)
        home.isShown = true
        await home.refresh()?.value
        home.isShown = false

        try store.saveDictation(dictation(1, "While closed"))
        activity.post(name: ActivityChanges.didChange, object: store)
        await home.readingSettled()
        #expect(store.readCount == 1)
        #expect(home.transcripts.isEmpty)

        home.isShown = true
        await home.refresh()?.value
        #expect(store.readCount == 2)
        #expect(home.transcripts.map(\.text) == ["While closed"])
    }

    @Test func aNewDayReadsAgainForItsHeadings() async throws {
        let harness = Harness()
        let store = CountingDictations()
        let home = makeHome(store, harness: harness)
        home.isShown = true
        let today = Date()
        await home.refresh(now: today)?.value
        #expect(home.refresh(now: today) == nil)

        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: today))
        await home.refresh(now: tomorrow)?.value
        #expect(store.readCount == 2)
    }

    @Test func transcriptsDeletedInTheWindowGoWithoutReadingThemAllAgain() throws {
        let harness = Harness()
        let store = CountingDictations()
        let said = (0..<12).map { dictation(TimeInterval(60 * $0), "Said \($0)") }
        store.base.seed(said)
        let home = makeHome(store, harness: harness)
        home.reload()
        #expect(store.readCount == 1)

        home.delete(id: said[11].id)
        #expect(home.transcripts.first?.text == "Said 10")
        // Keeping ten deletes the oldest.
        home.setHistory(.last10)
        #expect(home.transcripts.map(\.text) == (1...10).reversed().map { "Said \($0)" })
        #expect(home.shownTranscripts.count == 10)
        #expect(Set(store.base.saved.map(\.id)) == Set(home.transcripts.map(\.id)))

        home.deleteAll()
        #expect(home.transcripts.isEmpty)
        #expect(home.allDays.isEmpty)
        #expect(store.readCount == 1)
    }

    @Test func anotherStretchShowsAtOnceWithoutReading() async throws {
        let harness = Harness()
        let store = CountingDictations()
        let home = makeHome(store, harness: harness)
        home.reload()
        home.period = .all
        #expect(home.summary.period == .all)
        home.period = .month
        #expect(home.summary.period == .month)
        #expect(store.readCount == 1)
    }

    @Test func theSearchWaitsForTypingToPause() async throws {
        let harness = Harness()
        let store = CountingDictations()
        store.base.seed((0..<12).map { dictation(TimeInterval(60 * $0), "Said \($0)") })
        let home = makeHome(store, harness: harness)
        home.searchDelay = .milliseconds(50)
        home.reload()

        home.search = "S"
        home.search = "Sa"
        home.search = "Said 1"
        // Nothing is filtered while the typing goes on.
        #expect(home.appliedSearch.isEmpty)
        #expect(home.shownTranscripts.count == 12)
        await home.searchSettled()
        #expect(home.appliedSearch == "Said 1")
        #expect(home.shownTranscripts.map(\.text) == ["Said 11", "Said 10", "Said 1"])

        // Clearing it shows everything at once.
        home.search = ""
        #expect(home.shownTranscripts.count == 12)
    }

    @Test func daysAreHeadedOnceEachAsBefore() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Chisinau"))
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
        }
        let now = try at(17, 9)
        let dates = [try at(17, 8), try at(17, 0, 1), try at(16, 23, 59), try at(16, 7), try at(3, 12), try at(2, 12)]

        let days = HomeViewModel.byDay(dates, date: { $0 }, now: now, calendar: calendar)

        #expect(days.map(\.title) == [
            "Today", "Yesterday",
            HomeFormat.day(try at(3, 12), now: now, calendar: calendar),
            HomeFormat.day(try at(2, 12), now: now, calendar: calendar),
        ])
        #expect(days.map(\.items.count) == [2, 2, 1, 1])
        #expect(HomeViewModel.byDay([Date](), date: { $0 }, now: now, calendar: calendar).isEmpty)
    }
}
