import Foundation
import Testing
@testable import OmanCore
@testable import OmanStorage

private final class Heard: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}

/// The database says when what OmanAI's window counts and lists changed, so that the window reads only then.
@MainActor
struct ActivityChangesTests {
    @Test func eachChangeToTheTranscriptsTheCountsOrTheTextsWrittenIsTold() throws {
        let database = try OmanDatabase.inMemory()
        let heard = Heard()
        let observer = NotificationCenter.default.addObserver(
            forName: ActivityChanges.didChange, object: database, queue: nil
        ) { _ in heard.add() }
        defer { NotificationCenter.default.removeObserver(observer) }

        let said = SavedDictation(date: Date(), text: "Hello", duration: 1, model: "apple", language: nil, appName: nil)
        try database.saveDictation(said)
        try database.recordDictationCount(DictationCount(date: Date(), words: 1, duration: 1, appName: nil))
        let action = WritingAction(date: Date(), kind: .proofread, model: "apple-on-device", appName: nil, applied: false, changes: 1)
        try database.recordAction(action)
        try database.markActionApplied(id: action.id)
        try database.trimDictations(keepingNewest: 5)
        try database.deleteDictation(id: said.id)
        try database.deleteAllDictations()
        #expect(heard.value == 7)

        // Reading, and changing anything else, says nothing.
        _ = try database.savedDictations()
        _ = try database.dictationCounts(since: .distantPast)
        try database.updatePreferences { $0.quality = .best }
        #expect(heard.value == 7)
    }
}
