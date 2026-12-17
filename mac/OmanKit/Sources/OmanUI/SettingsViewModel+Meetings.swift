import Foundation
import OmanCore

// MARK: - Meetings

extension SettingsViewModel {
    /// The meeting folders, for choosing which are exported.
    func meetingFolders() -> [MeetingFolder] {
        (try? services.meetings?.store.meetingFolders()) ?? []
    }

    #if os(macOS)
    /// What the meeting item in the menu bar shows, or Off for none. The item changes at once.
    func setMeetingMenuBar(_ display: MeetingMenuBarDisplay) {
        updatePreferences { $0.meetingMenuBar = display }
    }

    /// How the menu bar shows that a meeting is being recorded. A recording going on changes at once.
    func setMeetingRecordingLook(_ look: MeetingRecordingLook) {
        guard look != preferences.meetingRecordingLook else { return }
        updatePreferences { $0.meetingRecordingLook = look }
    }
    #endif

    /// Chooses the model that answers questions about a meeting. An open meeting's chat shows it at once.
    func setMeetingChatModel(_ chosen: WritingModel) {
        updatePreferences { $0.meetingChatModel = chosen }
    }

    /// Changes what is exported or where, and has the files written at once.
    func setMeetingExport(_ change: (inout AppPreferences) -> Void) {
        updatePreferences(change)
    }

    func exportsMeetingFolder(_ id: UUID) -> Bool {
        preferences.meetingExportFolders.contains(id)
    }

    func setExportsMeetingFolder(_ id: UUID, _ exports: Bool) {
        setMeetingExport { preferences in
            preferences.meetingExportFolders.removeAll { $0 == id }
            if exports { preferences.meetingExportFolders.append(id) }
        }
    }

    /// Whether the chosen export folder is there now. Google Drive's isn't while Drive isn't running.
    var meetingExportFolderIsMissing: Bool {
        guard let path = preferences.meetingExportFolder else { return false }
        var isFolder: ObjCBool = false
        return !(FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue)
    }

    #if os(macOS)
    /// Forgets the Google sign-in, and the calendars chosen with it.
    func signOutOfCalendar() {
        updatePreferences { $0.meetingCalendars = [] }
        guard let calendar = meetingCalendar else { return }
        Task { await calendar.signOut() }
    }

    /// The calendars that name meetings and fill Coming Up. Coming Up is read again at once.
    func chooseMeetingCalendars(_ ids: [String]) {
        updatePreferences { $0.meetingCalendars = ids }
        guard let calendar = meetingCalendar else { return }
        Task { await calendar.readComingUp(force: true) }
    }
    #endif
}
