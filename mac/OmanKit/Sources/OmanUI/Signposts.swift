import os

/// Marks in Instruments' Points of Interest for the waits people notice: OmanAI starting, its window opening and
/// reading what it shows, Settings opening, and a dictation key until the microphone listens.
@MainActor
public enum Signposts {
    public enum Wait: Sendable {
        case launch, windowOpen, windowRead, settingsOpen, keyToListening
    }

    private static let poster = OSSignposter(
        logHandle: OSLog(subsystem: "com.romanbitca.oman", category: .pointsOfInterest)
    )

    public static func begin(_ wait: Wait) -> OSSignpostIntervalState {
        let id = poster.makeSignpostID()
        // Each name must be written out: signposts take only fixed text.
        switch wait {
        case .launch: return poster.beginInterval("Launch", id: id)
        case .windowOpen: return poster.beginInterval("Window open", id: id)
        case .windowRead: return poster.beginInterval("Window read", id: id)
        case .settingsOpen: return poster.beginInterval("Settings open", id: id)
        case .keyToListening: return poster.beginInterval("Key to listening", id: id)
        }
    }

    public static func end(_ wait: Wait, _ state: OSSignpostIntervalState) {
        switch wait {
        case .launch: poster.endInterval("Launch", state)
        case .windowOpen: poster.endInterval("Window open", state)
        case .windowRead: poster.endInterval("Window read", state)
        case .settingsOpen: poster.endInterval("Settings open", state)
        case .keyToListening: poster.endInterval("Key to listening", state)
        }
    }
}
