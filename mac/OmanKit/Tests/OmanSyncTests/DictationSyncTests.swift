import CloudKit
import Foundation
import OmanCore
import Testing

@testable import OmanSync

final class MemoryDictations: DictationStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [SavedDictation] = []
    private var counts: [DictationCount] = []

    func recordDictationCount(_ count: DictationCount) throws { lock.withLock { counts.append(count) } }
    func dictationCounts(since date: Date) throws -> [DictationCount] { lock.withLock { counts.filter { $0.date >= date } } }

    func saveDictation(_ dictation: SavedDictation) throws {
        lock.withLock {
            stored.removeAll { $0.id == dictation.id }
            stored.append(dictation)
            stored.sort { $0.date > $1.date }
        }
    }

    func savedDictations() throws -> [SavedDictation] { lock.withLock { stored } }
    func latestDictation() throws -> SavedDictation? { lock.withLock { stored.first } }
    func deleteDictation(id: UUID) throws { lock.withLock { stored.removeAll { $0.id == id } } }
    func deleteAllDictations() throws { lock.withLock { stored.removeAll() } }
    func trimDictations(keepingNewest count: Int) throws { lock.withLock { stored = Array(stored.prefix(count)) } }
}

private func date(_ seconds: TimeInterval) -> Date {
    Date(timeIntervalSince1970: 1_800_000_000 + seconds)
}

private func dictation(_ seconds: TimeInterval, _ text: String = "Hello") -> SavedDictation {
    SavedDictation(date: date(seconds), text: text, duration: 2, model: "parakeet", language: "en", appName: "Notes")
}

@Suite struct DictationSyncTests {
    private func make() -> (SyncingDictationStore, MemoryDictations, SyncLedger, ChangeLog) {
        let base = MemoryDictations()
        let ledger = SyncLedger(fileURL: nil)
        let log = ChangeLog()
        let store = SyncingDictationStore(store: base, ledger: ledger, now: { date(500) }, changed: { log.add($0) })
        return (store, base, ledger, log)
    }

    @Test func aDictationGoesThroughARecordWhole() {
        let said = SavedDictation(
            date: date(10), text: "Send it today.", duration: 3.5, model: "parakeet", language: "en",
            appName: "Mail", heardText: "um send it today"
        )
        let record = CKRecord(
            recordType: SyncRecords.Kind.dictation.rawValue,
            recordID: SyncRecords.recordID(SyncRecords.recordName(.dictation, said.id.uuidString))
        )
        SyncRecords.write(said, modified: date(20), into: record)
        #expect(SyncRecords.dictation(from: record) == said)
        #expect(SyncRecords.modified(record) == date(20))

        let bare = SavedDictation(date: date(10), text: "Hi", duration: 1, model: "apple", language: nil, appName: nil)
        let other = CKRecord(
            recordType: SyncRecords.Kind.dictation.rawValue,
            recordID: SyncRecords.recordID(SyncRecords.recordName(.dictation, bare.id.uuidString))
        )
        SyncRecords.write(bare, modified: date(20), into: other)
        #expect(SyncRecords.dictation(from: other) == bare)
    }

    @Test func eachDictationKeptOrDeletedHereIsSent() throws {
        let (store, _, ledger, log) = make()
        let first = dictation(0)
        try store.saveDictation(first)
        let name = SyncRecords.recordName(.dictation, first.id.uuidString)
        #expect(log.all == [name])
        #expect(ledger.item(name) == SyncMerge.Item(modified: date(500)))

        try store.saveDictation(first)
        #expect(log.all == [name], "The same dictation again sends nothing")

        try store.deleteDictation(id: first.id)
        #expect(log.all == [name, name])
        #expect(ledger.item(name)?.isDeleted == true)
    }

    @Test func deletingAllSendsADeletionForEach() throws {
        let (store, base, ledger, log) = make()
        let one = dictation(0), two = dictation(1)
        try base.saveDictation(one)
        try base.saveDictation(two)
        try store.deleteAllDictations()
        #expect(Set(log.all) == [
            SyncRecords.recordName(.dictation, one.id.uuidString), SyncRecords.recordName(.dictation, two.id.uuidString),
        ])
        #expect(ledger.deletedItemNames.count == 2)
    }

    @Test func whatTheKeepLimitDropsGoesFromThisDeviceOnly() throws {
        let (store, _, ledger, log) = make()
        let old = dictation(0), new = dictation(1)
        try store.saveDictation(old)
        try store.saveDictation(new)
        try store.trimDictations(keepingNewest: 1)
        #expect(try store.savedDictations() == [new])
        #expect(log.all.count == 2, "Trimming sends nothing")
        #expect(ledger.item(SyncRecords.recordName(.dictation, old.id.uuidString)) == nil)
        #expect(ledger.deletedItemNames.isEmpty)
    }

    @Test func aDictationFromAnotherDeviceIsKeptAsThisDeviceKeepsItsOwn() throws {
        let base = MemoryDictations()
        #expect(!SyncingDictationStore.keep(dictation(0), in: base, history: .off))
        #expect(try base.savedDictations().isEmpty)

        let newest = (1...10).map { dictation(TimeInterval(100 + $0)) }
        for each in newest { try base.saveDictation(each) }
        let older = dictation(50)
        _ = SyncingDictationStore.keep(older, in: base, history: .last10)
        #expect(try base.savedDictations().count == 10)
        #expect(try !base.savedDictations().contains(older), "Older than the ten kept here")

        let newer = dictation(200)
        #expect(SyncingDictationStore.keep(newer, in: base, history: .last10))
        #expect(try base.savedDictations().first == newer)
        #expect(try base.savedDictations().count == 10)

        #expect(SyncingDictationStore.keep(older, in: base, history: .all))
        #expect(try base.savedDictations().count == 11)
    }
}
