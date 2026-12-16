#if os(macOS)
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import OmanCore
@testable import OmanUI

/// Settings › Meetings and Settings › General › Data, as found when testing them on the Mac.
@MainActor
@Suite struct MeetingsSettingsTests {
    /// A file Export Data… wrote can be chosen in Import Data…: the type the Mac gives it from its extension is one
    /// the open panel allows.
    @Test func aBackupFileCanBeChosenToImport() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("oman-backup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(DataBackup.fileName(at: Date()))
        try Data("{}".utf8).write(to: file)

        let type = try #require(try file.resourceValues(forKeys: [.contentTypeKey]).contentType)
        #expect(type.conforms(to: DataBackupSection.fileType))
        #expect(DataBackupSection.fileType.preferredFilenameExtension == DataBackup.fileExtension)
    }

    /// Claude Code keeps the helper for every project, not only for the folder the line is run in.
    @Test func theSetupLineAddsTheHelperForEveryProject() {
        let line = MeetingsSettingsView.setupLine
        #expect(line.hasPrefix("claude mcp add --scope user omanai -- "))
        #expect(line.contains("/Contents/MacOS/omanai-mcp"))
    }
}
#endif
