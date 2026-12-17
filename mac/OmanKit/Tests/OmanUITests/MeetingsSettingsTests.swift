#if os(macOS)
import AppKit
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

    /// Meetings is in three parts and Dictation in five, each named on the control at the top of its page.
    @Test func thePagesInPartsNameTheirParts() {
        #expect(MeetingSettingsPart.allCases.map(\.title) == ["Recording", "Calendar & Names", "Transcripts"])
        #expect(DictationPage.allCases.map(\.title) == ["Model", "Look", "Words", "Tidy", "Sound"])
    }

    /// A meeting's page asks for a part of the Meetings page, such as Calendar & Names for the names hint: Settings
    /// opens there, not on the first part, and on the same part when it is open on another page.
    @Test func settingsOpensOnThePartOfMeetingsAskedFor() throws {
        let model = Harness().makeSettings()
        model.reload()
        let window = SettingsWindow.make(model: model)
        defer { window.close() }
        let tabs = try #require(window.contentViewController as? NSTabViewController)
        let meetings = try #require(SettingsPage.allCases.firstIndex(of: .meetings))
        #expect(tabs.selectedTabViewItemIndex != meetings)
        #expect(model.meetingsPart == .recording)

        SettingsWindow.showMeetings(.names, in: window)
        #expect(tabs.selectedTabViewItemIndex == meetings)
        #expect(model.meetingsPart == .names)

        tabs.selectedTabViewItemIndex = 0
        SettingsWindow.showMeetings(.recording, in: window)
        #expect(tabs.selectedTabViewItemIndex == meetings)
        #expect(model.meetingsPart == .recording)
    }
}
#endif
