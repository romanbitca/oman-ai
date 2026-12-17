import Foundation
import OmanCore
import Testing
@testable import OmanStorage

/// The database, counting the reads that reach it.
private final class CountingSettings: AppSettingsStore, @unchecked Sendable {
    let database: OmanDatabase
    private let lock = NSLock()
    private var readCount = 0

    init(_ database: OmanDatabase) {
        self.database = database
    }

    var reads: Int { lock.withLock { readCount } }

    func selectedModel() throws -> WritingModel { try database.selectedModel() }
    func setSelectedModel(_ model: WritingModel) throws { try database.setSelectedModel(model) }

    func preferences() throws -> AppPreferences {
        lock.withLock { readCount += 1 }
        return try database.preferences()
    }

    func setPreferences(_ preferences: AppPreferences) throws {
        try database.setPreferences(preferences)
    }
}

private final class Tally: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}

@MainActor
struct PreferencesStoreTests {
    @Test func theDatabaseIsReadOnce() throws {
        let base = CountingSettings(try OmanDatabase.inMemory())
        let store = PreferencesStore(base: base)
        for _ in 0..<5 { _ = try store.preferences() }
        try store.updatePreferences { $0.quality = .best }
        #expect(try store.preferences().quality == .best)
        #expect(base.reads == 1)
    }

    @Test func eachChangeIsSavedAtOnce() throws {
        let database = try OmanDatabase.inMemory()
        let store = PreferencesStore(base: database)
        try store.updatePreferences { $0.dictationHistory = .last10 }
        #expect(try database.preferences().dictationHistory == .last10)
        var replaced = try store.preferences()
        replaced.quality = .balanced
        try store.setPreferences(replaced)
        #expect(try database.preferences() == replaced)
    }

    /// Settings read the settings when it opened, then the dictation pill chose another model. A switch flipped in
    /// Settings afterwards used to save Settings' older copy whole, and so put the old model back.
    @Test func aChangeKeepsWhatWasChangedElsewhere() throws {
        let database = try OmanDatabase.inMemory()
        let store = PreferencesStore(base: database)
        let seenBySettings = try store.preferences()
        try store.updatePreferences { $0.dictationModel = .whisper }
        try store.updatePreferences { $0.keepsPanelOpen = !seenBySettings.keepsPanelOpen }
        let saved = try database.preferences()
        #expect(saved.dictationModel == .whisper)
        #expect(saved.keepsPanelOpen != seenBySettings.keepsPanelOpen)
        #expect(try store.preferences() == saved)
    }

    @Test func listenersAreToldOnlyOfARealChange() throws {
        let store = PreferencesStore(base: try OmanDatabase.inMemory())
        let told = Tally()
        let observer = NotificationCenter.default.addObserver(
            forName: PreferencesStore.didChange, object: store, queue: nil
        ) { _ in told.add() }
        defer { NotificationCenter.default.removeObserver(observer) }

        let before = try store.preferences()
        try store.updatePreferences { $0.quality = before.quality }
        try store.setPreferences(before)
        #expect(told.value == 0)
        try store.updatePreferences { $0.quality = before.quality == .best ? .fast : .best }
        #expect(told.value == 1)
    }

    @Test func aChangeOffTheMainThreadIsToldOnIt() async throws {
        let store = PreferencesStore(base: try OmanDatabase.inMemory())
        let onMain = Tally()
        let observer = NotificationCenter.default.addObserver(
            forName: PreferencesStore.didChange, object: store, queue: nil
        ) { _ in if Thread.isMainThread { onMain.add() } }
        defer { NotificationCenter.default.removeObserver(observer) }

        _ = try await Task.detached { try store.updatePreferences { $0.quality = .best } }.value
        for _ in 0..<100 where onMain.value == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(onMain.value == 1)
    }
}
