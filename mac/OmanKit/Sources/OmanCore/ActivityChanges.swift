import Foundation

/// What OmanAI's window counts and lists changed: a dictation was kept, counted or deleted, or a text was written. The
/// database says so after each change, and the window reads them again, off the main thread, only then.
public enum ActivityChanges {
    public static let didChange = Notification.Name("OmanActivityDidChange")

    /// Posts `didChange` from the store that changed, on the main thread: at once when called there, otherwise on its
    /// next turn, so that the writer never waits for it.
    public static func announce(from store: any AnyObject & Sendable) {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: didChange, object: store)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: didChange, object: store)
            }
        }
    }
}
