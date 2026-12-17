import Foundation
import Testing
@testable import OmanCore
@testable import OmanMCP
@testable import OmanStorage

/// Claude Code's read-only access to the meetings: the MCP messages, the tools, and the switch in Settings.
@Suite struct MCPServerTests {
    private let utc = TimeZone(identifier: "UTC") ?? .current
    /// 15 December 2026, 14:00 UTC.
    private let start = Date(timeIntervalSince1970: 1_797_343_200)

    /// A database on disk with two meetings, one in a folder, opened again read-only for the server.
    private func withServer(access: Bool = true, _ body: (MCPServer, Meeting) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("oman-mcp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("writing.sqlite").path
        let database = try OmanDatabase.open(path: path)
        let clients = MeetingFolder(name: "Clients", createdAt: start)
        try database.saveMeetingFolder(clients)
        let pricing = Meeting(
            title: "Pricing review", startedAt: start, endedAt: start.addingTimeInterval(1_800), app: .meet,
            folderID: clients.id
        )
        let standUp = Meeting(title: "Stand-up", startedAt: start.addingTimeInterval(-86_400), endedAt: start.addingTimeInterval(-85_500))
        try database.saveMeeting(pricing)
        try database.saveMeeting(standUp)
        try database.setTurns([
            MeetingTurn(start: 12, end: 20, speaker: .others, text: "Can billing start in February?"),
            MeetingTurn(start: 82, end: 95, speaker: .you, text: "I will check with finance."),
        ], ofMeeting: pricing.id)
        try database.setTurns([
            MeetingTurn(start: 3, end: 5, speaker: .you, text: "Shipping today."),
            MeetingTurn(start: 6, end: 9, speaker: MeetingSpeaker(rawValue: "José Díaz"), text: "Same here."),
        ], ofMeeting: standUp.id)
        try database.setPeople([CalendarPerson(name: "Dana Lee", email: "dana@example.com")], ofMeeting: pricing.id)
        var preferences = try database.preferences()
        preferences.meetingClaudeAccess = access
        try database.setPreferences(preferences)

        let server = MCPServer(timeZone: utc, locale: Locale(identifier: "en_GB")) {
            try OmanDatabase.openReadOnly(path: path)
        }
        try body(server, pricing)
    }

    private func object(_ line: String?) throws -> [String: Any] {
        let line = try #require(line)
        return try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
    }

    private func callTool(_ server: MCPServer, _ name: String, _ arguments: [String: Any] = [:]) throws -> (text: String, isError: Bool) {
        let request: [String: Any] = [
            "jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": ["name": name, "arguments": arguments],
        ]
        let reply = try object(server.handle(MCPServer.encode(request)))
        #expect(reply["id"] as? Int == 7)
        let result = try #require(reply["result"] as? [String: Any])
        let content = try #require(result["content"] as? [[String: Any]])
        return (try #require(content.first?["text"] as? String), result["isError"] as? Bool ?? false)
    }

    @Test func itIntroducesItselfAndListsItsTools() throws {
        try withServer { server, _ in
            let hello = try object(server.handle(
                #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"claude-code","version":"2"}}}"#
            ))
            let result = try #require(hello["result"] as? [String: Any])
            #expect(result["protocolVersion"] as? String == "2025-06-18")
            #expect((result["serverInfo"] as? [String: Any])?["name"] as? String == "omanai")
            #expect(server.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)

            let list = try object(server.handle(#"{"jsonrpc":"2.0","id":"2","method":"tools/list"}"#))
            #expect(list["id"] as? String == "2")
            let tools = try #require((list["result"] as? [String: Any])?["tools"] as? [[String: Any]])
            #expect(tools.compactMap { $0["name"] as? String } == ["list_folders", "list_meetings", "search_meetings", "get_transcript", "get_screen_text"])

            let unknown = try object(server.handle(#"{"jsonrpc":"2.0","id":3,"method":"resources/list"}"#))
            #expect((unknown["error"] as? [String: Any])?["code"] as? Int == -32601)
            let broken = try object(server.handle("not json"))
            #expect((broken["error"] as? [String: Any])?["code"] as? Int == -32700)
        }
    }

    @Test func meetingsAreListedFoundAndRead() throws {
        try withServer { server, pricing in
            let folders = try callTool(server, "list_folders")
            #expect(folders.text.contains(#""name":"Clients""#))
            #expect(folders.text.contains(#""meetings_in_no_folder":1"#))

            let all = try callTool(server, "list_meetings")
            #expect(all.text.contains("Pricing review") && all.text.contains("Stand-up"))
            let inFolder = try callTool(server, "list_meetings", ["folder": "clients"])
            #expect(inFolder.text.contains("Pricing review") && !inFolder.text.contains("Stand-up"))
            let today = try callTool(server, "list_meetings", ["from": "2026-12-15", "to": "2026-12-15"])
            #expect(today.text.contains(#""total":1"#))
            #expect(try callTool(server, "list_meetings", ["from": "15/12"]).isError)

            let found = try callTool(server, "search_meetings", ["query": "finance"])
            #expect(found.text.contains("[01:22] You: I will check with finance."))
            #expect(!found.text.contains("Stand-up"))

            let transcript = try callTool(server, "get_transcript", ["meeting_id": pricing.id.uuidString])
            #expect(!transcript.isError)
            #expect(transcript.text.hasPrefix("# Pricing review"))
            #expect(transcript.text.contains("**[00:12] Others:** Can billing start in February?"))
            #expect(try callTool(server, "get_transcript", ["meeting_id": UUID().uuidString]).isError)
        }
    }

    /// A person is found by the calendar's name or email for them, or by a name they spoke under, without case or
    /// accents mattering.
    @Test func meetingsAreListedByPerson() throws {
        try withServer { server, pricing in
            for text in ["dana", "DANA LEE", "example.com"] {
                let answer = try callTool(server, "list_meetings", ["person": text])
                #expect(answer.text.contains("Pricing review") && !answer.text.contains("Stand-up"), "\(text)")
            }
            let spoke = try callTool(server, "list_meetings", ["person": "jose diaz"])
            #expect(spoke.text.contains("Stand-up") && !spoke.text.contains("Pricing review"))
            #expect(try callTool(server, "list_meetings", ["person": "Speaker"]).text.contains(#""total":0"#))
            #expect(try callTool(server, "list_meetings", ["person": "You"]).text.contains(#""total":0"#))
            #expect(try callTool(server, "list_meetings", ["person": " "]).text.contains(#""total":2"#))

            let transcript = try callTool(server, "get_transcript", ["meeting_id": pricing.id.uuidString])
            #expect(transcript.text.contains("- People: Dana Lee"))
        }
    }

    /// A day written another way is refused, so Claude Code learns its filter didn't apply.
    @Test func aDayNotWrittenAsYearMonthDayIsRefused() throws {
        try withServer { server, _ in
            for text in ["16-12-2026", "2026-02-30", "2026-1-5", "2026-12-15T10:00"] {
                let answer = try callTool(server, "list_meetings", ["from": text])
                #expect(answer.isError, "\(text)")
                #expect(answer.text.contains("YYYY-MM-DD"), "\(text)")
            }
            #expect(try callTool(server, "list_meetings", ["to": "2026-12-15"]).text.contains(#""total":2"#))
        }
    }

    @Test func withAccessOffEveryToolSaysWhereToTurnItOn() throws {
        try withServer(access: false) { server, _ in
            let answer = try callTool(server, "list_meetings")
            #expect(answer.isError)
            #expect(answer.text.contains("Settings › Meetings › Transcripts › Claude Code access"))
        }
    }

    @Test func theHelpersDatabaseCanBeReadButNotWritten() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("oman-mcp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("writing.sqlite").path
        let database = try OmanDatabase.open(path: path)
        try database.saveMeeting(Meeting(title: "Stand-up", startedAt: start))

        let readOnly = try OmanDatabase.openReadOnly(path: path)
        #expect(try readOnly.meetings().map(\.title) == ["Stand-up"])
        #expect(throws: (any Error).self) { try readOnly.saveMeeting(Meeting(title: "Not kept", startedAt: start)) }
    }
}
