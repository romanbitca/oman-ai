import Foundation
import GRDB
import OmanCore

/// A backup file: JSON with the rows of each table chosen, column by column, so that a newer OmanAI can still read an
/// older file and an older one skips columns it doesn't know.
struct BackupFile: Codable {
    static let format = "omanai-backup"
    static let version = 1

    var format: String
    var version: Int
    var createdAt: Date
    var device: String?
    var tables: [String: [[String: BackupValue]]]

    static func decode(_ data: Data) throws -> BackupFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let file = try? decoder.decode(BackupFile.self, from: data), file.format == format else {
            throw BackupError.notABackup
        }
        guard file.version <= version else { throw BackupError.tooNew }
        return file
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}

enum BackupValue: Codable, Hashable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)

    init(_ value: DatabaseValue) {
        switch value.storage {
        case .null: self = .null
        case .int64(let number): self = .integer(number)
        case .double(let number): self = .real(number)
        case .string(let text): self = .text(text)
        case .blob(let data): self = .text(data.base64EncodedString())
        }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let number = try? container.decode(Int64.self) {
            self = .integer(number)
        } else if let number = try? container.decode(Double.self) {
            self = .real(number)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .integer(let number): try container.encode(number)
        case .real(let number): try container.encode(number)
        case .text(let text): try container.encode(text)
        }
    }

    var databaseValue: DatabaseValue {
        switch self {
        case .null: .null
        case .integer(let number): number.databaseValue
        case .real(let number): number.databaseValue
        case .text(let text): text.databaseValue
        }
    }
}

extension OmanDatabase: DataBackingUp {
    /// Each part's tables, parents first. The template last chosen in each app stays with this Mac.
    static let backupTables: [BackupPart: [String]] = [
        .settings: ["settings"],
        .styles: ["styles", "style_samples"],
        .actions: ["custom_actions"],
        .dictations: ["dictations", "dictation_counts"],
        .meetings: ["meeting_folders", "meetings", "meeting_turns", "meeting_people", "meeting_pictures"],
        .chats: ["meeting_chat_messages"],
        .pictures: [pictureFilesTable],
        .spending: ["api_usage", "writing_actions"],
    ]

    /// Not a table: the screen pictures' files, one row each with the picture's id, its meeting, its file's name and
    /// the JPEG in Base64. Their rows, with the text, go with the meetings.
    static let pictureFilesTable = "meeting_picture_files"

    public func backupSummary() throws -> [BackupPart: String] {
        try writer.read { db in
            func count(_ sql: String) throws -> Int { try Int.fetchOne(db, sql: sql) ?? 0 }
            let numbers = NumberFormatter()
            numbers.numberStyle = .decimal
            func number(_ value: Int) -> String { numbers.string(from: NSNumber(value: value)) ?? String(value) }

            let meetings = try count("SELECT COUNT(*) FROM meetings")
            let folders = try count("SELECT COUNT(*) FROM meeting_folders")
            let since = try Double.fetchOne(
                db,
                sql: "SELECT MIN(t) FROM (SELECT MIN(created_at) AS t FROM api_usage UNION ALL "
                    + "SELECT MIN(created_at) FROM writing_actions)"
            )
            let spending: String
            if let since {
                let formatter = DateFormatter()
                formatter.setLocalizedDateFormatFromTemplate("dMMMMyyyy")
                spending = "Since \(formatter.string(from: Date(timeIntervalSince1970: since)))"
            } else {
                spending = "Nothing yet"
            }
            let files = try Row.fetchAll(
                db, sql: "SELECT meeting_id, file_name FROM meeting_pictures WHERE file_name IS NOT NULL"
            ).compactMap { row -> Int? in
                pictureFileSize(meeting: row["meeting_id"], name: row["file_name"])
            }
            let pictures = files.isEmpty
                ? "0"
                : "\(number(files.count)) (\(ByteCountFormatter.string(fromByteCount: Int64(files.reduce(0, +)), countStyle: .file)))"
            return [
                .settings: "All of them",
                .styles: number(try count("SELECT COUNT(*) FROM styles")),
                .actions: number(try count("SELECT COUNT(*) FROM custom_actions")),
                .dictations: number(try count("SELECT COUNT(*) FROM dictations")),
                .meetings: folders == 0
                    ? number(meetings)
                    : "\(number(meetings)) in \(number(folders)) folder\(folders == 1 ? "" : "s")",
                .chats: number(try count("SELECT COUNT(DISTINCT chat_id) FROM meeting_chat_messages")),
                .pictures: pictures,
                .spending: spending,
            ]
        }
    }

    public func exportBackup(_ parts: Set<BackupPart>, device: String?) throws -> Data {
        let tables = try writer.read { db in
            var tables: [String: [[String: BackupValue]]] = [:]
            for part in BackupPart.allCases where parts.contains(part) {
                for table in Self.backupTables[part] ?? [] {
                    if table == Self.pictureFilesTable {
                        tables[table] = try pictureFileRows(db: db)
                        continue
                    }
                    // A row number of this Mac's means nothing on another. A picture's file comes with Screen
                    // pictures or not at all.
                    let skipped: Set<String> = switch table {
                    case "api_usage": ["id"]
                    case "meeting_pictures": ["file_name"]
                    default: []
                    }
                    tables[table] = try Row.fetchAll(db, sql: "SELECT * FROM \(table)").map { row in
                        var values: [String: BackupValue] = [:]
                        for (column, value) in row where !skipped.contains(column) {
                            values[column] = BackupValue(value)
                        }
                        return values
                    }
                }
            }
            return tables
        }
        return try BackupFile(
            format: BackupFile.format, version: BackupFile.version, createdAt: Date(), device: device, tables: tables
        ).encoded()
    }

    public func readBackup(_ data: Data) throws -> BackupFileInfo {
        let file = try BackupFile.decode(data)
        let counts = try apply(file, parts: Set(BackupPart.allCases), stores: nil)
        return BackupFileInfo(createdAt: file.createdAt, device: file.device, counts: counts)
    }

    public func importBackup(
        _ data: Data, parts: Set<BackupPart>,
        styles: any StyleStore, actions: any CustomActionStore, settings: any AppSettingsStore
    ) throws -> [BackupPart: BackupCount] {
        let counts = try apply(BackupFile.decode(data), parts: parts, stores: (styles, actions, settings))
        // Dictations and their counts may have come with it.
        ActivityChanges.announce(from: self)
        return counts
    }

    /// Counts what each part would add and, given stores, adds it. Parts the file doesn't hold are left out.
    private func apply(
        _ file: BackupFile, parts: Set<BackupPart>,
        stores: (styles: any StyleStore, actions: any CustomActionStore, settings: any AppSettingsStore)?
    ) throws -> [BackupPart: BackupCount] {
        let chosen = BackupPart.allCases.filter { part in
            parts.contains(part) && (Self.backupTables[part] ?? []).contains { file.tables[$0] != nil }
        }
        var counts: [BackupPart: BackupCount] = [:]

        // Styles, actions and settings are read back through a scratch database, so that they arrive as the
        // stores know them and go in through the stores.
        let typed = chosen.filter { [.settings, .styles, .actions].contains($0) }
        if !typed.isEmpty {
            let scratch = try OmanDatabase.inMemory()
            try scratch.writer.write { db in
                for part in typed {
                    for table in Self.backupTables[part] ?? [] {
                        _ = try Self.insert(file.tables[table] ?? [], into: table, db: db)
                    }
                }
            }
            for part in typed {
                switch part {
                case .styles:
                    let here = Set(try (stores?.styles ?? self).loadStyles().map(\.id))
                    let theirs = try scratch.loadStyles()
                    let new = theirs.filter { !here.contains($0.id) }
                    if let stores { for style in new { try stores.styles.save(style) } }
                    counts[part] = BackupCount(total: theirs.count, new: new.count)
                case .actions:
                    let here = Set(try (stores?.actions ?? self).loadCustomActions().map(\.id))
                    let theirs = try scratch.loadCustomActions()
                    let new = theirs.filter { !here.contains($0.id) }
                    if let stores { for action in new { try stores.actions.saveCustomAction(action) } }
                    counts[part] = BackupCount(total: theirs.count, new: new.count)
                case .settings:
                    let keys = Set((file.tables["settings"] ?? []).compactMap { row -> String? in
                        if case .text(let key) = row["key"] { return key }
                        return nil
                    })
                    if let stores {
                        if keys.contains(Self.preferencesKey) {
                            try stores.settings.setPreferences(scratch.preferences())
                        }
                        if keys.contains(Self.selectedModelKey) {
                            try stores.settings.setSelectedModel(scratch.selectedModel())
                        }
                    }
                    let has = keys.isEmpty ? 0 : 1
                    counts[part] = BackupCount(total: has, new: has)
                default:
                    break
                }
            }
        }

        // The rest goes straight into the tables, in one transaction that a count only rolls back.
        let plain = chosen.filter { ![.settings, .styles, .actions].contains($0) }
        guard !plain.isEmpty else { return counts }
        try writer.writeWithoutTransaction { db in
            try db.inTransaction {
                for part in plain {
                    if part == .pictures {
                        counts[part] = try attachPictureFiles(
                            file.tables[Self.pictureFilesTable] ?? [], db: db, writing: stores != nil
                        )
                        continue
                    }
                    var total = 0
                    var new = 0
                    for table in Self.backupTables[part] ?? [] {
                        let rows = file.tables[table] ?? []
                        let added = try Self.insert(rows, into: table, db: db)
                        switch (part, table) {
                        case (.dictations, "dictations"), (.meetings, "meetings"), (.spending, "api_usage"):
                            total = rows.count
                            new = added.count
                        case (.chats, _):
                            total = Set(rows.compactMap { $0["chat_id"] }).count
                            new = Set(added.compactMap { $0["chat_id"] }).count
                        default:
                            break
                        }
                    }
                    counts[part] = BackupCount(total: total, new: new)
                }
                return stores == nil ? .rollback : .commit
            }
        }
        return counts
    }

    /// Adds the rows that aren't here and returns them. Only columns this table has are written; a turn, a chat or a
    /// person whose meeting isn't here is skipped, and a meeting whose folder isn't here goes in no folder.
    private static func insert(
        _ rows: [[String: BackupValue]], into table: String, db: Database
    ) throws -> [[String: BackupValue]] {
        let columns = Set(try db.columns(in: table).map(\.name))
        var added: [[String: BackupValue]] = []
        for var row in rows {
            row = row.filter { columns.contains($0.key) }
            if ["meeting_turns", "meeting_chat_messages", "meeting_people", "meeting_pictures"].contains(table) {
                guard let meeting = row["meeting_id"],
                      try Bool.fetchOne(
                          db, sql: "SELECT EXISTS(SELECT 1 FROM meetings WHERE id = ?)",
                          arguments: [meeting.databaseValue]
                      ) == true
                else { continue }
            }
            if table == "meetings", let folder = row["folder_id"], folder != .null,
               try Bool.fetchOne(
                   db, sql: "SELECT EXISTS(SELECT 1 FROM meeting_folders WHERE id = ?)",
                   arguments: [folder.databaseValue]
               ) != true {
                row["folder_id"] = .null
            }
            if table == "api_usage" {
                row["id"] = nil
                let same = try Bool.fetchOne(
                    db,
                    sql: "SELECT EXISTS(SELECT 1 FROM api_usage WHERE created_at = ? AND model = ? AND cost_usd = ?)",
                    arguments: [
                        (row["created_at"] ?? .null).databaseValue, (row["model"] ?? .null).databaseValue,
                        (row["cost_usd"] ?? .null).databaseValue,
                    ]
                )
                if same == true { continue }
            }
            guard !row.isEmpty else { continue }
            let names = row.keys.sorted()
            let quoted = names.map { "\"\($0)\"" }.joined(separator: ", ")
            let marks = Array(repeating: "?", count: names.count).joined(separator: ", ")
            try db.execute(
                sql: "INSERT OR IGNORE INTO \(table) (\(quoted)) VALUES (\(marks))",
                arguments: StatementArguments(names.map { row[$0]?.databaseValue ?? .null })
            )
            if db.changesCount > 0 { added.append(row) }
        }
        return added
    }

    private func pictureFileURL(meeting: String, name: String) -> URL {
        picturesFolder.appendingPathComponent(meeting, isDirectory: true).appendingPathComponent(name)
    }

    /// The size of a picture's file, or nil when it is gone.
    private func pictureFileSize(meeting: String, name: String) -> Int? {
        let url = pictureFileURL(meeting: meeting, name: name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    }

    /// Each picture's file that is still here, read into a row.
    private func pictureFileRows(db: Database) throws -> [[String: BackupValue]] {
        try Row.fetchAll(
            db, sql: "SELECT id, meeting_id, file_name FROM meeting_pictures WHERE file_name IS NOT NULL ORDER BY rowid"
        ).compactMap { row -> [String: BackupValue]? in
            let id: String = row["id"]
            let meeting: String = row["meeting_id"]
            let name: String = row["file_name"]
            guard let jpeg = try? Data(contentsOf: pictureFileURL(meeting: meeting, name: name)) else { return nil }
            return [
                "id": .text(id),
                "meeting_id": .text(meeting),
                "file_name": .text(name),
                "jpeg": .text(jpeg.base64EncodedString()),
            ]
        }
    }

    /// Puts each picture's file beside its row when the row is here and has no file yet, writing only when
    /// `writing`. A file whose picture isn't here is skipped, as a chat whose meeting isn't.
    private func attachPictureFiles(
        _ rows: [[String: BackupValue]], db: Database, writing: Bool
    ) throws -> BackupCount {
        var new = 0
        for row in rows {
            guard case .text(let id) = row["id"], case .text(let meeting) = row["meeting_id"],
                  case .text(let name) = row["file_name"], case .text(let base64) = row["jpeg"],
                  // A name from the file goes into a path, so only a plain file name is taken.
                  !name.isEmpty, !name.contains("/"), !name.hasPrefix("."),
                  UUID(uuidString: meeting) != nil,
                  let here = try Row.fetchOne(
                      db, sql: "SELECT file_name FROM meeting_pictures WHERE id = ? AND meeting_id = ?",
                      arguments: [id, meeting]
                  )
            else { continue }
            let current: String? = here["file_name"]
            if let current, pictureFileSize(meeting: meeting, name: current) != nil { continue }
            new += 1
            guard writing, let jpeg = Data(base64Encoded: base64) else { continue }
            let url = pictureFileURL(meeting: meeting, name: name)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try jpeg.write(to: url, options: .atomic)
            try db.execute(
                sql: "UPDATE meeting_pictures SET file_name = ? WHERE id = ?", arguments: [name, id]
            )
        }
        return BackupCount(total: rows.count, new: new)
    }
}
