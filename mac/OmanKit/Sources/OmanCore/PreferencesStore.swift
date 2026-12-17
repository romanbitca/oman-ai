import Foundation

/// The one copy of the settings that every part of the app reads and changes. It is read from the store beneath it
/// once, kept in memory, and saved there with each change. Each change is made to the settings as they are now, so
/// a choice made in one place, such as the model in the dictation pill, is never put back by another place's older
/// copy, such as Settings'.
public final class PreferencesStore: AppSettingsStore, @unchecked Sendable {
    /// Posted with the store after its settings changed, whoever changed them, on the main thread.
    public static let didChange = Notification.Name("OmanPreferencesDidChange")

    private let base: any AppSettingsStore
    private let lock = NSLock()
    /// Nil until first read. Only touched with the lock held.
    private var kept: AppPreferences?

    public init(base: any AppSettingsStore) {
        self.base = base
    }

    public func selectedModel() throws -> WritingModel {
        try base.selectedModel()
    }

    public func setSelectedModel(_ model: WritingModel) throws {
        try base.setSelectedModel(model)
    }

    public func preferences() throws -> AppPreferences {
        try lock.withLock { try current() }
    }

    public func setPreferences(_ preferences: AppPreferences) throws {
        try updatePreferences { $0 = preferences }
    }

    @discardableResult
    public func updatePreferences(_ change: (inout AppPreferences) -> Void) throws -> AppPreferences {
        let (changed, after) = try lock.withLock { () throws -> (Bool, AppPreferences) in
            let before = try current()
            var after = before
            change(&after)
            guard after != before else { return (false, after) }
            try base.setPreferences(after)
            kept = after
            return (true, after)
        }
        if changed { announce() }
        return after
    }

    /// The lock must be held.
    private func current() throws -> AppPreferences {
        if let kept { return kept }
        let read = try base.preferences()
        kept = read
        return read
    }

    /// Told after the lock is let go, so that whoever listens can read the settings, or change them, at once.
    private func announce() {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: Self.didChange, object: self)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.didChange, object: self)
            }
        }
    }
}
