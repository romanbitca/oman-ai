import Foundation
import OmanCore

/// Stands in front of the database's dictations, as `SyncingStores` does for templates. A dictation kept or deleted
/// here is noted in the ledger with its date and passed on to be sent. What the keep limit drops goes from this device
/// only, since each device keeps as many as it is set to. The counts behind the numbers in OmanAI's window stay with
/// each device.
public final class SyncingDictationStore: DictationStore, Sendable {
    private let store: any DictationStore
    private let ledger: SyncLedger
    private let now: @Sendable () -> Date
    private let changed: @Sendable (_ recordName: String) -> Void

    public init(
        store: any DictationStore,
        ledger: SyncLedger,
        now: @escaping @Sendable () -> Date = { Date() },
        changed: @escaping @Sendable (_ recordName: String) -> Void
    ) {
        self.store = store
        self.ledger = ledger
        self.now = now
        self.changed = changed
    }

    public func recordDictationCount(_ count: DictationCount) throws { try store.recordDictationCount(count) }
    public func dictationCounts(since date: Date) throws -> [DictationCount] { try store.dictationCounts(since: date) }
    public func savedDictations() throws -> [SavedDictation] { try store.savedDictations() }
    public func latestDictation() throws -> SavedDictation? { try store.latestDictation() }
    public func dictation(id: UUID) throws -> SavedDictation? { try store.dictation(id: id) }

    public func saveDictation(_ dictation: SavedDictation) throws {
        let before = try? store.dictation(id: dictation.id)
        try store.saveDictation(dictation)
        if before != dictation { note(dictation.id, deleted: false) }
    }

    public func deleteDictation(id: UUID) throws {
        try store.deleteDictation(id: id)
        note(id, deleted: true)
    }

    public func deleteAllDictations() throws {
        let ids = ((try? store.savedDictations()) ?? []).map(\.id)
        try store.deleteAllDictations()
        for id in ids { note(id, deleted: true) }
    }

    public func trimDictations(keepingNewest count: Int) throws {
        let before = Set(((try? store.savedDictations()) ?? []).map(\.id))
        try store.trimDictations(keepingNewest: count)
        let after = Set(((try? store.savedDictations()) ?? []).map(\.id))
        // Dropped here only: nothing is sent, and what this device noted about them is forgotten.
        for id in before.subtracting(after) {
            ledger.setItem(nil, for: SyncRecords.recordName(.dictation, id.uuidString))
        }
    }

    /// Keeps a dictation from another device as this device keeps its own: not at all when it keeps none, and only
    /// while it is among the newest it keeps. Goes straight to the database, so nothing is sent back.
    static func keep(_ dictation: SavedDictation, in store: any DictationStore, history: DictationHistory) -> Bool {
        guard history != .off else { return false }
        // Dictations aren't changed once kept, so one already here is the same.
        if (try? store.dictation(id: dictation.id)) != nil { return true }
        guard (try? store.saveDictation(dictation)) != nil else { return false }
        if let limit = history.limit { try? store.trimDictations(keepingNewest: limit) }
        return true
    }

    private func note(_ id: UUID, deleted: Bool) {
        let name = SyncRecords.recordName(.dictation, id.uuidString)
        ledger.setItem(SyncMerge.Item(modified: now(), isDeleted: deleted), for: name)
        changed(name)
    }
}
