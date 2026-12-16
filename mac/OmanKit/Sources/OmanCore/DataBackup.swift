import Foundation

/// What a backup file can hold, each a checkbox in Export Data… and Import Data…. The API key is never one: it stays
/// in this Mac's Keychain.
public enum BackupPart: String, CaseIterable, Codable, Sendable, Identifiable {
    case settings
    case styles
    case actions
    case dictations
    case meetings
    case chats
    /// The pictures' files. Their text goes with the meetings.
    case pictures
    case spending

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .settings: "Settings"
        case .styles: "Styles"
        case .actions: "Actions"
        case .dictations: "Dictations"
        case .meetings: "Meetings and folders"
        case .chats: "Chats"
        case .pictures: "Screen pictures"
        case .spending: "Spending"
        }
    }

    /// Ticked when Export Data… opens. Screen pictures can make the file hundreds of times larger, so they wait to
    /// be ticked.
    public var isExportedByDefault: Bool { self != .pictures }
}

/// What a backup file holds of one part, and how much of it isn't on this Mac yet.
public struct BackupCount: Equatable, Sendable {
    public let total: Int
    public let new: Int

    public init(total: Int, new: Int) {
        self.total = total
        self.new = new
    }
}

/// A backup file read before it is imported: when and where it was made, and what it holds.
public struct BackupFileInfo: Sendable {
    public let createdAt: Date
    public let device: String?
    /// What importing each part would add. Settings count 1 when the file has them: they replace this Mac's.
    public let counts: [BackupPart: BackupCount]

    public init(createdAt: Date, device: String?, counts: [BackupPart: BackupCount]) {
        self.createdAt = createdAt
        self.device = device
        self.counts = counts
    }
}

public enum BackupError: LocalizedError, Equatable {
    case notABackup
    case tooNew

    public var errorDescription: String? {
        switch self {
        case .notABackup: "This file isn't an OmanAI backup."
        case .tooNew: "This backup was made by a newer OmanAI. Update OmanAI, then import it again."
        }
    }
}

/// Writes and reads backup files. Importing adds what isn't here and skips what is, so nothing here is deleted;
/// only settings, when chosen, replace this Mac's.
public protocol DataBackingUp: Sendable {
    /// What each part holds on this Mac, as Export Data… shows it: "6", "36 in 4 folders", "120 (48 MB)",
    /// "Since 1 November".
    func backupSummary() throws -> [BackupPart: String]
    func exportBackup(_ parts: Set<BackupPart>, device: String?) throws -> Data
    func readBackup(_ data: Data) throws -> BackupFileInfo
    /// Styles, actions and settings go through these stores, so that iCloud notes them like any change.
    func importBackup(
        _ data: Data, parts: Set<BackupPart>,
        styles: any StyleStore, actions: any CustomActionStore, settings: any AppSettingsStore
    ) throws -> [BackupPart: BackupCount]
}

public enum DataBackup {
    /// The file's extension, as in "OmanAI 2026-12-15.omanai".
    public static let fileExtension = "omanai"

    public static func fileName(at date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return "OmanAI \(formatter.string(from: date)).\(fileExtension)"
    }
}
