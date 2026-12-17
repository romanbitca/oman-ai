import Foundation
import OmanCore
import OmanStorage

/// OmanAI's MCP server for Claude Code: reads the meetings kept on this Mac, and changes nothing. Claude Code starts
/// it as `omanai-mcp` and talks to it over standard input and output, one JSON-RPC message a line. It answers only
/// while Settings › Meetings › Transcripts › Claude Code access is on.
public struct MCPServer: Sendable {
    public static let name = "omanai"
    public static let version = "1.0.0"
    /// The MCP versions this server speaks, newest first. A client asking for another gets the newest.
    static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    private let openDatabase: @Sendable () throws -> OmanDatabase
    private let timeZone: TimeZone
    private let locale: Locale

    public init(
        timeZone: TimeZone = .current,
        locale: Locale = .current,
        openDatabase: @escaping @Sendable () throws -> OmanDatabase
    ) {
        self.openDatabase = openDatabase
        self.timeZone = timeZone
        self.locale = locale
    }

    /// The server for OmanAI's own database, or the one named by OMANAI_DATABASE.
    public static func standard() -> MCPServer {
        let path = ProcessInfo.processInfo.environment["OMANAI_DATABASE"] ?? OmanDatabase.defaultPath
        return MCPServer {
            guard FileManager.default.fileExists(atPath: path) else { throw ToolFailure.noDatabase }
            return try OmanDatabase.openReadOnly(path: path)
        }
    }

    /// Reads messages from standard input until it closes, and writes each answer on a line of its own.
    public func run() {
        while let line = readLine(strippingNewline: true) {
            guard let answer = handle(line) else { continue }
            FileHandle.standardOutput.write(Data((answer + "\n").utf8))
        }
    }

    // MARK: Messages

    /// The answer to one message, or nil for a notification, which gets none.
    public func handle(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)),
              let message = object as? [String: Any]
        else {
            return Self.encode(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        let id = message["id"]
        guard let method = message["method"] as? String else {
            // An answer from the client to a request of ours; this server sends none.
            return nil
        }
        let params = message["params"] as? [String: Any] ?? [:]
        let isNotification = id == nil
        let reply: [String: Any]
        switch method {
        case "initialize":
            reply = ["result": initialize(params)]
        case "ping":
            reply = ["result": [String: Any]()]
        case "tools/list":
            reply = ["result": ["tools": Self.tools]]
        case "tools/call":
            reply = ["result": call(params)]
        default:
            if isNotification { return nil }
            reply = ["error": ["code": -32601, "message": "Method not found: \(method)"]]
        }
        guard !isNotification else { return nil }
        var full = reply
        full["jsonrpc"] = "2.0"
        full["id"] = id ?? NSNull()
        return Self.encode(full)
    }

    private func initialize(_ params: [String: Any]) -> [String: Any] {
        let asked = params["protocolVersion"] as? String
        let version = asked.flatMap { Self.protocolVersions.contains($0) ? $0 : nil } ?? Self.protocolVersions[0]
        return [
            "protocolVersion": version,
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": ["name": Self.name, "version": Self.version],
            "instructions": """
                Reads the meeting transcripts OmanAI recorded on this Mac. Use list_meetings (by folder, day or \
                person) or search_meetings to find a meeting, then get_transcript to read it and get_screen_text for \
                what was on screen. "You" is the Mac's owner; "Speaker 1", "Speaker 2" and so on are the other voices, \
                told apart by sound, or "Others" when they couldn't be. A person's name in their place is the one \
                Google Meet or Teams showed for whoever spoke then, or one the owner gave that voice. "People" are \
                those the calendar invited, who may not have joined or spoken. Times are from the meeting's start.
                """,
        ]
    }

    // MARK: Tools

    static var tools: [[String: Any]] {
        [
        [
            "name": "list_folders",
            "description": "Lists the folders the meetings are kept in, with how many meetings each holds.",
            "inputSchema": ["type": "object", "properties": [String: Any]()],
        ],
        [
            "name": "list_meetings",
            "description": "Lists meetings, newest first, with their id, title, start, length, app and folder.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "folder": ["type": "string", "description": "A folder's name or id. Leave out for all meetings."],
                    "person": [
                        "type": "string",
                        "description": "Part of a name or email: meetings the calendar invited them to, or they "
                            + "spoke in under that name.",
                    ],
                    "from": ["type": "string", "description": "The first day, as YYYY-MM-DD."],
                    "to": ["type": "string", "description": "The last day, as YYYY-MM-DD."],
                    "limit": ["type": "integer", "description": "At most this many. Default 50."],
                ],
            ],
        ],
        [
            "name": "search_meetings",
            "description": "Finds meetings whose title, transcript or screen text holds these words, with the turns and "
                + "screen text that hold them.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "query": ["type": "string", "description": "The words to find."],
                    "limit": ["type": "integer", "description": "At most this many meetings. Default 20."],
                ],
                "required": ["query"],
            ],
        ],
        [
            "name": "get_transcript",
            "description": "One meeting's transcript as Markdown: its title, when it was, who was invited, and each "
                + "turn with its time.",
            "inputSchema": [
                "type": "object",
                "properties": ["meeting_id": ["type": "string", "description": "The meeting's id."]],
                "required": ["meeting_id"],
            ],
        ],
        [
            "name": "get_screen_text",
            "description": "The text read from pictures of the call's window in one meeting, such as slides, each with "
                + "the time it was on screen.",
            "inputSchema": [
                "type": "object",
                "properties": ["meeting_id": ["type": "string", "description": "The meeting's id."]],
                "required": ["meeting_id"],
            ],
        ],
        ]
    }

    enum ToolFailure: LocalizedError {
        case noDatabase
        case accessOff
        case unknownTool(String)
        case missing(String)
        case notFound(String)
        case badDate(String)

        var errorDescription: String? {
            switch self {
            case .noDatabase: "OmanAI has no data on this Mac yet."
            case .accessOff:
                "Claude Code access is off. Turn it on in OmanAI: Settings › Meetings › Transcripts › Claude Code access."
            case .unknownTool(let name): "There is no tool named \(name)."
            case .missing(let name): "\(name) is needed."
            case .notFound(let what): "No meeting or folder matches \(what)."
            case .badDate(let text): "\(text) isn't a date written as YYYY-MM-DD."
            }
        }
    }

    private func call(_ params: [String: Any]) -> [String: Any] {
        let name = params["name"] as? String ?? ""
        let arguments = params["arguments"] as? [String: Any] ?? [:]
        do {
            let database = try openDatabase()
            guard try database.preferences().meetingClaudeAccess else { throw ToolFailure.accessOff }
            let text: String
            switch name {
            case "list_folders": text = try listFolders(database)
            case "list_meetings": text = try listMeetings(database, arguments)
            case "search_meetings": text = try searchMeetings(database, arguments)
            case "get_transcript": text = try transcript(database, arguments)
            case "get_screen_text": text = try screenText(database, arguments)
            default: throw ToolFailure.unknownTool(name)
            }
            return ["content": [["type": "text", "text": text]], "isError": false]
        } catch {
            return ["content": [["type": "text", "text": error.localizedDescription]], "isError": true]
        }
    }

    private func listFolders(_ database: OmanDatabase) throws -> String {
        let meetings = try database.meetings()
        let folders = try database.meetingFolders().map { folder -> [String: Any] in
            ["id": folder.id.uuidString, "name": folder.name, "meetings": meetings.filter { $0.folderID == folder.id }.count]
        }
        return Self.encode(["folders": folders, "meetings_in_no_folder": meetings.filter { $0.folderID == nil }.count])
    }

    private func listMeetings(_ database: OmanDatabase, _ arguments: [String: Any]) throws -> String {
        let folders = try database.meetingFolders()
        var meetings = try database.meetings().filter { $0.state == .ready }
        if let folder = arguments["folder"] as? String, !folder.isEmpty {
            guard let found = folders.first(where: {
                $0.id.uuidString.caseInsensitiveCompare(folder) == .orderedSame
                    || $0.name.localizedCaseInsensitiveCompare(folder) == .orderedSame
            }) else { throw ToolFailure.notFound(folder) }
            meetings = meetings.filter { $0.folderID == found.id }
        }
        if let person = (arguments["person"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !person.isEmpty {
            let theirs = try database.meetingIDs(withPerson: person)
            meetings = meetings.filter { theirs.contains($0.id) }
        }
        if let from = arguments["from"] as? String, !from.isEmpty {
            let day = try startOfDay(from)
            meetings = meetings.filter { $0.startedAt >= day }
        }
        if let to = arguments["to"] as? String, !to.isEmpty {
            let end = try startOfDay(to).addingTimeInterval(86_400)
            meetings = meetings.filter { $0.startedAt < end }
        }
        let limit = max(Self.integer(arguments["limit"]) ?? 50, 1)
        let names = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0.name) })
        return Self.encode(["meetings": meetings.prefix(limit).map { describe($0, folders: names) }, "total": meetings.count])
    }

    private func searchMeetings(_ database: OmanDatabase, _ arguments: [String: Any]) throws -> String {
        guard let query = (arguments["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !query.isEmpty
        else { throw ToolFailure.missing("query") }
        let saying = try database.meetingIDs(saying: query)
        let names = Dictionary(uniqueKeysWithValues: try database.meetingFolders().map { ($0.id, $0.name) })
        let found = try database.meetings().filter { meeting in
            meeting.state == .ready && (saying.contains(meeting.id) || meeting.title.localizedCaseInsensitiveContains(query)
                || pictures(database, meeting.id).contains { $0.text.localizedCaseInsensitiveContains(query) })
        }
        let limit = max(Self.integer(arguments["limit"]) ?? 20, 1)
        let results = try found.prefix(limit).map { meeting -> [String: Any] in
            var item = describe(meeting, folders: names)
            let turns = try database.turns(ofMeeting: meeting.id).filter { $0.text.localizedCaseInsensitiveContains(query) }
            item["matches"] = turns.prefix(5).map { "[\(MeetingFormat.clock($0.start))] \($0.speaker.name): \($0.text)" }
            let screen = pictures(database, meeting.id).filter { $0.text.localizedCaseInsensitiveContains(query) }
            if !screen.isEmpty {
                item["screen_matches"] = screen.prefix(5).map { "[\(MeetingFormat.clock($0.at))] \($0.text)" }
            }
            return item
        }
        return Self.encode(["meetings": results, "total": found.count])
    }

    private func transcript(_ database: OmanDatabase, _ arguments: [String: Any]) throws -> String {
        guard let text = arguments["meeting_id"] as? String, !text.isEmpty else { throw ToolFailure.missing("meeting_id") }
        guard let id = UUID(uuidString: text), let meeting = try database.meeting(id: id) else {
            throw ToolFailure.notFound(text)
        }
        let turns = try database.turns(ofMeeting: id)
        // A database from before the calendar has no table for the people invited.
        let people = (try? database.people(ofMeeting: id)) ?? []
        return MeetingExport.markdown(of: meeting, turns: turns, people: people, timeZone: timeZone, locale: locale)
    }

    private func screenText(_ database: OmanDatabase, _ arguments: [String: Any]) throws -> String {
        guard let text = arguments["meeting_id"] as? String, !text.isEmpty else { throw ToolFailure.missing("meeting_id") }
        guard let id = UUID(uuidString: text), try database.meeting(id: id) != nil else { throw ToolFailure.notFound(text) }
        let lines = ScreenText.transcriptLines(of: pictures(database, id))
        return lines.isEmpty ? "No screen text was kept for this meeting." : lines
    }

    /// A database from before screen pictures has no table for them, and this helper never migrates it.
    private func pictures(_ database: OmanDatabase, _ id: UUID) -> [MeetingPicture] {
        (try? database.pictures(ofMeeting: id)) ?? []
    }

    private func describe(_ meeting: Meeting, folders: [UUID: String]) -> [String: Any] {
        let iso = ISO8601DateFormatter()
        iso.timeZone = timeZone
        iso.formatOptions = [.withInternetDateTime]
        var item: [String: Any] = [
            "id": meeting.id.uuidString,
            "title": meeting.title,
            "started_at": iso.string(from: meeting.startedAt),
            "minutes": Int((meeting.duration() / 60).rounded()),
        ]
        if let app = meeting.app, app != .mac { item["app"] = app.name }
        if let folder = meeting.folderID.flatMap({ folders[$0] }) { item["folder"] = folder }
        return item
    }

    /// The start of a day written as YYYY-MM-DD. Anything else is refused, where 16-12-2026 read as the year 16
    /// and 2026-02-30 as 2 March.
    private func startOfDay(_ text: String) throws -> Date {
        guard let match = text.wholeMatch(of: #/([0-9]{4})-([0-9]{2})-([0-9]{2})/#),
              let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
        else { throw ToolFailure.badDate(text) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            throw ToolFailure.badDate(text)
        }
        let found = calendar.dateComponents([.year, .month, .day], from: date)
        guard found.year == year, found.month == month, found.day == day else { throw ToolFailure.badDate(text) }
        return date
    }

    private static func integer(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? Double { return Int(number) }
        if let text = value as? String { return Int(text) }
        return nil
    }

    static func encode(_ object: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
