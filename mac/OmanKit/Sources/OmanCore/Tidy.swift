import Foundation

/// How dictated words are tidied in an app: not at all, keeping how the person writes, or in one of their styles.
public enum TidyChoice: Codable, Hashable, Sendable {
    /// Exactly what was said, with only filler removal and Your words.
    case asSaid
    case asWritten
    case style(UUID)
}

/// Which model tidies dictated words.
public enum TidyEngine: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Apple's model where Apple Intelligence is on, otherwise Claude when a key is saved.
    case automatic
    case apple
    case claude

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .automatic: "Automatic"
        case .apple: "Apple's model, on this Mac"
        case .claude: "Claude"
        }
    }
}
