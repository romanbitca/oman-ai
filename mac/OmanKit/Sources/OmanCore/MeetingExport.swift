import Foundation

/// Which meetings are written to the export folder.
public enum MeetingExportScope: String, Codable, CaseIterable, Sendable, Identifiable {
    case off
    case allMeetings
    /// Only the meetings in the folders chosen in Settings.
    case chosenFolders

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .allMeetings: "All Meetings"
        case .chosenFolders: "Chosen Folders"
        }
    }
}

/// What the export needs from Settings.
public struct MeetingExportSettings: Equatable, Sendable {
    public var scope: MeetingExportScope
    /// The folder on the Mac the files go into, such as the one Google Drive for desktop keeps.
    public var folder: URL?
    /// With `.chosenFolders`, the meeting folders whose meetings are written.
    public var folders: Set<UUID>

    public init(scope: MeetingExportScope, folder: URL?, folders: Set<UUID> = []) {
        self.scope = scope
        self.folder = folder
        self.folders = folders
    }

    public init(_ preferences: AppPreferences) {
        self.init(
            scope: preferences.meetingExport,
            folder: preferences.meetingExportFolder.map { URL(fileURLWithPath: $0, isDirectory: true) },
            folders: Set(preferences.meetingExportFolders)
        )
    }
}

/// How an export run went.
public enum MeetingExportOutcome: Equatable, Sendable {
    case off
    /// Files written or rewritten, which can be none when everything was up to date.
    case written(Int)
    /// The folder isn't there, as when Google Drive isn't running. The files are written on a later run.
    case folderMissing
    case failed(String)
}

/// One Markdown file per meeting, without its chat: what goes in it and what it is named.
public enum MeetingExport {
    /// "2026-12-15 14.00 Pricing review with Northwind.md"
    public static func fileName(of meeting: Meeting, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        return "\(formatter.string(from: meeting.startedAt)) \(safeName(meeting.title, fallback: "Meeting")).md"
    }

    /// A name that works as a file or folder name on the Mac and in Google Drive: no slashes or colons, no leading
    /// dot, and not too long.
    public static func safeName(_ name: String, fallback: String) -> String {
        var cleaned = name.components(separatedBy: .newlines).joined(separator: " ")
        for character in ["/", ":", "\\"] {
            cleaned = cleaned.replacingOccurrences(of: character, with: "-")
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespaces)
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        if cleaned.count > 100 { cleaned = String(cleaned.prefix(100)).trimmingCharacters(in: .whitespaces) }
        return cleaned.isEmpty ? fallback : cleaned
    }

    /// The file's text: the title, when it was, how long, in which app, who was invited and who talked how long, then
    /// each turn with its time. The text read on screen goes after the turn it was taken in, as a quote with its own
    /// time.
    public static func markdown(
        of meeting: Meeting,
        turns: [MeetingTurn],
        people: [CalendarPerson] = [],
        pictures: [MeetingPicture] = [],
        timeZone: TimeZone = .current,
        locale: Locale = .current
    ) -> String {
        var lines = ["# \(meeting.title)", ""]
        let date = Date.FormatStyle(date: .long, time: .omitted, locale: locale, timeZone: timeZone)
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
        var when = meeting.startedAt.formatted(date) + ", " + meeting.startedAt.formatted(time)
        if let end = meeting.endedAt {
            when += "–" + end.formatted(time)
        }
        lines.append("- Date: \(when)")
        if meeting.endedAt != nil {
            lines.append("- Length: \(MeetingFormat.duration(meeting.duration()))")
        }
        if let app = meeting.app, app != .mac {
            lines.append("- App: \(app.name)")
        }
        if !people.isEmpty {
            lines.append("- People: \(people.map(\.displayName).joined(separator: ", "))")
        }
        let talk = MeetingTalkTime.of(turns)
        if !talk.isEmpty {
            lines.append("- Talk time: \(MeetingTalkTime.summary(of: talk))")
        }
        lines += ["", "## Transcript", ""]
        let screens = ScreenText.byTurn(pictures.filter { !$0.text.isEmpty }, turns: turns)
        for (index, turn) in turns.enumerated() {
            lines.append("**[\(MeetingFormat.clock(turn.start))] \(turn.speaker.name):** \(turn.text)")
            lines.append("")
            for picture in screens[index] ?? [] {
                lines.append("> **[\(MeetingFormat.clock(picture.at))] On screen:**")
                for line in picture.text.components(separatedBy: .newlines) {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    lines.append(trimmed.isEmpty ? ">" : "> \(trimmed)")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// A stable fingerprint of a file's text, FNV-1a over its bytes, so a run can tell what changed since the last.
    /// Swift's own hashing changes from launch to launch.
    public static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}

/// Writes the meetings' Markdown files into the export folder, and keeps them up to date: a renamed or moved meeting
/// rewrites its file, and a deleted one leaves it. A small ledger next to the database remembers what was written
/// where, so a run only writes what changed.
public actor MeetingExporter {
    struct Ledger: Codable, Equatable {
        struct Entry: Codable, Equatable {
            /// The file's path inside the export folder.
            var path: String
            var fingerprint: String
        }

        /// The export folder these entries are in. Choosing another starts over there.
        var folder: String
        var entries: [UUID: Entry]
    }

    private let store: any MeetingStore
    private let people: (any MeetingPeopleStore)?
    private let pictures: (any MeetingPictureStore)?
    private let ledgerURL: URL
    private let timeZone: TimeZone
    private let locale: Locale
    private var files: FileManager { .default }

    public init(
        store: any MeetingStore,
        people: (any MeetingPeopleStore)? = nil,
        pictures: (any MeetingPictureStore)? = nil,
        ledgerURL: URL,
        timeZone: TimeZone = .current,
        locale: Locale = .current
    ) {
        self.store = store
        self.people = people
        self.pictures = pictures
        self.ledgerURL = ledgerURL
        self.timeZone = timeZone
        self.locale = locale
    }

    /// Writes every meeting the settings cover whose file is missing or out of date.
    @discardableResult
    public func run(_ settings: MeetingExportSettings) -> MeetingExportOutcome {
        guard settings.scope != .off, let root = settings.folder else { return .off }
        var isFolder: ObjCBool = false
        guard files.fileExists(atPath: root.path, isDirectory: &isFolder), isFolder.boolValue else {
            return .folderMissing
        }
        do {
            var ledger = readLedger()
            if ledger.folder != root.standardizedFileURL.path {
                ledger = Ledger(folder: root.standardizedFileURL.path, entries: [:])
            }
            let folders = Dictionary(uniqueKeysWithValues: try store.meetingFolders().map { ($0.id, $0) })
            let meetings = try store.meetings()
            // Deleted meetings leave their files, and the ledger forgets them.
            let kept = Set(meetings.map(\.id))
            ledger.entries = ledger.entries.filter { kept.contains($0.key) }

            var taken = Set<String>()
            var written = 0
            for meeting in meetings.sorted(by: { $0.startedAt < $1.startedAt }) where covers(meeting, settings) {
                let turns = try store.turns(ofMeeting: meeting.id)
                guard !turns.isEmpty else { continue }
                let path = freePath(for: meeting, in: folders, taken: &taken)
                let invited = (try? people?.people(ofMeeting: meeting.id)) ?? []
                let screen = (try? pictures?.pictures(ofMeeting: meeting.id)) ?? []
                let text = MeetingExport.markdown(
                    of: meeting, turns: turns, people: invited, pictures: screen, timeZone: timeZone, locale: locale
                )
                let fingerprint = MeetingExport.fingerprint(text)
                let url = root.appendingPathComponent(path)
                let old = ledger.entries[meeting.id]
                if let old, old.path == path, old.fingerprint == fingerprint, files.fileExists(atPath: url.path) {
                    continue
                }
                try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(text.utf8).write(to: url, options: .atomic)
                if let old, old.path != path {
                    removeOldFile(root.appendingPathComponent(old.path), ifStill: old.fingerprint, in: root)
                }
                ledger.entries[meeting.id] = Ledger.Entry(path: path, fingerprint: fingerprint)
                written += 1
            }
            try writeLedger(ledger)
            return .written(written)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func covers(_ meeting: Meeting, _ settings: MeetingExportSettings) -> Bool {
        guard meeting.state == .ready else { return false }
        switch settings.scope {
        case .off: return false
        case .allMeetings: return true
        case .chosenFolders: return meeting.folderID.map(settings.folders.contains) ?? false
        }
    }

    /// The meeting's path in the export folder: in a subfolder named after its OmanAI folder, if it has one. Two
    /// meetings that would get the same name get " 2", " 3" after the second's.
    private func freePath(for meeting: Meeting, in folders: [UUID: MeetingFolder], taken: inout Set<String>) -> String {
        let name = MeetingExport.fileName(of: meeting, timeZone: timeZone)
        let directory = meeting.folderID.flatMap { folders[$0] }.map { MeetingExport.safeName($0.name, fallback: "Folder") }
        let stem = String(name.dropLast(3))
        var number = 1
        while true {
            let file = number == 1 ? name : "\(stem) \(number).md"
            let path = directory.map { "\($0)/\(file)" } ?? file
            if taken.insert(path.lowercased()).inserted { return path }
            number += 1
        }
    }

    /// A file left behind by a rename or a move goes, unless someone changed it since it was written.
    private func removeOldFile(_ url: URL, ifStill fingerprint: String, in root: URL) {
        guard let data = files.contents(atPath: url.path),
              MeetingExport.fingerprint(String(decoding: data, as: UTF8.self)) == fingerprint
        else { return }
        try? files.removeItem(at: url)
        // A subfolder emptied by the move goes too.
        let parent = url.deletingLastPathComponent()
        if parent.standardizedFileURL.path != root.standardizedFileURL.path,
           (try? files.contentsOfDirectory(atPath: parent.path))?.isEmpty == true {
            try? files.removeItem(at: parent)
        }
    }

    private func readLedger() -> Ledger {
        guard let data = try? Data(contentsOf: ledgerURL),
              let ledger = try? JSONDecoder().decode(Ledger.self, from: data)
        else { return Ledger(folder: "", entries: [:]) }
        return ledger
    }

    private func writeLedger(_ ledger: Ledger) throws {
        try files.createDirectory(at: ledgerURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(ledger).write(to: ledgerURL, options: .atomic)
    }
}
