import Foundation
import OmanCore

// MARK: - Meetings

/// Which meetings the Meetings page lists: every one, those in no folder, or one folder's.
enum MeetingShelf: Hashable, Sendable {
    case all
    case unfiled
    case folder(UUID)
}

extension HomeViewModel {
    /// A row of the sidebar: a page, or the Meetings page on a shelf of meetings.
    enum SidebarItem: Hashable {
        case page(Page)
        case meetings(MeetingShelf)
    }

    /// A turn of the open meeting's transcript, by its place in it.
    struct ShownTurn: Identifiable, Equatable {
        let id: Int
        let turn: MeetingTurn
    }

    /// A request to scroll the transcript to a turn.
    struct TurnJump: Equatable {
        let id = UUID()
        let turn: Int
    }

    var sidebarItem: SidebarItem {
        page == .meetings ? .meetings(meetingShelf) : .page(page)
    }

    func choose(_ item: SidebarItem) {
        switch item {
        case .page(let page): self.page = page
        case .meetings(let shelf): showMeetings(shelf)
        }
    }

    /// The Meetings page, listing the shelf's meetings.
    func showMeetings(_ shelf: MeetingShelf) {
        meetingShelf = shelf
        openMeetingID = nil
        page = .meetings
    }

    /// The Meetings page on All Meetings, as the meeting item in the menu bar opens it.
    public func showAllMeetings() {
        showMeetings(.all)
    }

    /// Opens a meeting on the Meetings page.
    public func showMeeting(_ id: UUID) {
        page = .meetings
        openMeetingID = id
    }

    var openMeeting: Meeting? {
        guard let openMeetingID else { return nil }
        return meetings.first { $0.id == openMeetingID }
    }

    /// Lists the shelf's meetings that hold the search, under their days, and lets go of selected meetings no longer
    /// listed. Done when any of those changes, never while the list is drawn.
    func listMeetings() {
        let onShelf = meetings.filter { isOnShelf($0, meetingShelf) }
        let query = appliedSearch
        let shown = query.isEmpty ? onShelf : onShelf.filter { meeting in
            meeting.title.localizedCaseInsensitiveContains(query)
                || (meeting.app?.name.localizedCaseInsensitiveContains(query) ?? false)
                || meetingLines[meeting.id] != nil
        }
        let days = Self.byDay(shown, date: \.startedAt, now: now, calendar: calendar).map {
            MeetingDay(title: $0.title, items: $0.items)
        }
        if shown != shownMeetings { shownMeetings = shown }
        if days != meetingDays { meetingDays = days }
        if !selectedMeetings.isEmpty {
            let kept = selectedMeetings.intersection(shown.map(\.id))
            if kept != selectedMeetings { selectedMeetings = kept }
        }
        listRecent()
    }

    /// Whether a meeting is listed on a shelf. A meeting whose folder was deleted on another Mac is in none.
    private func isOnShelf(_ meeting: Meeting, _ shelf: MeetingShelf) -> Bool {
        switch shelf {
        case .all: true
        case .unfiled: folder(meeting.folderID) == nil
        case .folder(let id): meeting.folderID == id
        }
    }

    /// How many meetings a shelf holds.
    func meetingCount(_ shelf: MeetingShelf) -> Int {
        shelf == .all ? meetings.count : meetings.filter { isOnShelf($0, shelf) }.count
    }

    func folder(_ id: UUID?) -> MeetingFolder? {
        guard let id else { return nil }
        return folders.first { $0.id == id }
    }

    /// The Meetings page's title: All Meetings, Unfiled or the folder's name.
    var meetingsTitle: String {
        switch meetingShelf {
        case .all: "All Meetings"
        case .unfiled: "Unfiled"
        case .folder(let id): folder(id)?.name ?? "All Meetings"
        }
    }

    /// Works out what the open meeting's page shows: the turns that hold the search, the pictures under each turn
    /// and the talk time. Done when the transcript, its pictures or the search change, never while the page is drawn.
    func listTurns() {
        let query = transcriptSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = openTurns.enumerated().compactMap { index, turn -> ShownTurn? in
            guard query.isEmpty || turn.text.localizedCaseInsensitiveContains(query) else { return nil }
            return ShownTurn(id: index, turn: turn)
        }
        if shown != shownTurns { shownTurns = shown }
        let byTurn = ScreenText.byTurn(openPictures, turns: openTurns)
        if byTurn != picturesByTurn { picturesByTurn = byTurn }
        let talk = MeetingTalkTime.of(openTurns)
        if talk != openTalkTime { openTalkTime = talk }
    }

    /// Where a picture's file is, while this Mac keeps it.
    func pictureFile(_ picture: MeetingPicture) -> URL? {
        services.meetings?.pictures?.pictureFile(picture)
    }

    /// The meeting being recorded now, when the window's open meeting is it.
    var openRecording: MeetingsController.Recording? {
        guard let recording = meetingsController?.recording, recording.id == openMeetingID else { return nil }
        return recording
    }

    /// Reads the meetings again after the recording changed one, at once, and Home's numbers off the main thread.
    public func meetingsChanged() {
        do {
            try reloadMeetings()
        } catch {
            self.error = error.localizedDescription
        }
        meetingNumbersChanged()
    }

    func reloadMeetings() throws {
        guard let store = services.meetings?.store else { return }
        meetings = try store.meetings()
        folders = try store.meetingFolders()
        hasReadMeetings = true
        let invited = (try? services.calendar?.people.peopleByMeeting()) ?? [:]
        let speakers = (try? store.speakerNamesByMeeting()) ?? [:]
        let people = HomeRecentList.people(invited: invited, speakers: speakers)
        if people != meetingPeople { meetingPeople = people }
        suggestionPeople = (invited, speakers)
        suggestFolders()
        if case .folder(let id) = meetingShelf, folder(id) == nil {
            meetingShelf = .all
        }
        if let id = openMeetingID {
            if meetings.contains(where: { $0.id == id }) { readOpenMeeting() } else { openMeetingID = nil }
        }
        listMeetings()
        searchMeetingsAgain()
        // A recording asked for from the window opens in it once it starts, or not at all when it couldn't.
        if opensNextRecording, let controller = meetingsController {
            if let recording = controller.recording {
                opensNextRecording = false
                showMeeting(recording.id)
            } else if controller.error != nil {
                opensNextRecording = false
            }
        }
    }

    func openMeetingChanged() {
        if openMeetingID != nil { stopSelectingMeetings() }
        stopSelectingTurns()
        transcriptSearch = ""
        copiedTurn = nil
        litTurn = nil
        turnJump = nil
        meetingChat?.close()
        meetingChat = nil
        readOpenMeeting()
    }

    private func readOpenMeeting() {
        guard let id = openMeetingID, let parts = services.meetings else {
            stopSelectingTurns()
            openTurns = []
            openPictures = []
            openSoundKept = false
            return
        }
        let turns = (try? parts.store.turns(ofMeeting: id)) ?? []
        // Turns are selected by their place, which means another turn once the transcript changed, as by iCloud.
        if turns != openTurns {
            selectedTurns = []
            selectionAnchor = nil
        }
        openTurns = turns
        openPictures = (try? parts.pictures?.pictures(ofMeeting: id)) ?? []
        openSoundKept = openMeeting?.state == .failed && parts.recorder.sound(of: id) != nil
        if openMeeting?.state != .ready || openTurns.isEmpty { stopSelectingTurns() }
        makeMeetingChat()
    }

    /// The chat comes with a transcript that has words, and stays while the meeting is open, so a reload doesn't
    /// stop an answer being written.
    private func makeMeetingChat() {
        guard let id = openMeetingID, openMeeting?.state == .ready, !openTurns.isEmpty,
              services.meetings?.chat != nil, services.meetings?.chats != nil
        else {
            meetingChat?.close()
            meetingChat = nil
            return
        }
        guard meetingChat?.meetingID != id else { return }
        meetingChat = MeetingChatModel(meetingID: id, services: services) { [weak self] in
            guard let self, let meeting = self.openMeeting else { return ([], []) }
            let people = (try? self.services.calendar?.people.people(ofMeeting: meeting.id)) ?? []
            return (MeetingText.chatHeading(of: meeting, people: people), self.openTurns)
        }
    }

    /// Scrolls the transcript to the turn said at a time an answer cites, and lights it for a moment.
    func jump(toSecond seconds: TimeInterval) {
        guard let index = MeetingChat.turnIndex(at: seconds, in: openTurns) else { return }
        // A search could hide the turn.
        transcriptSearch = ""
        litTurn = index
        turnJump = TurnJump(turn: index)
        litTask?.cancel()
        litTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.litTurn = nil
        }
    }

    // MARK: Recording

    /// Record, from the window: the call going on, or with none, the microphone and everything the Mac plays. The
    /// window shows the recording once it starts.
    func record() {
        guard let controller = meetingsController, !controller.isRecording else { return }
        opensNextRecording = true
        controller.record()
    }

    func stopRecording() {
        meetingsController?.stopRecording()
    }

    /// Writes a failed meeting's transcript again, from its kept sound.
    func tryAgain(_ id: UUID) {
        meetingsController?.tryAgain(id)
        openSoundKept = false
    }

    // MARK: Changing meetings

    /// Changes the meetings or their folders, then reads them again, and Home's numbers after them. The transcripts
    /// stay as read.
    private func changeMeetings(_ body: () throws -> Void) {
        do {
            try body()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        meetingsChanged()
    }

    func renameMeeting(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        changeMeeting(id) { $0.title = name }
    }

    func moveMeeting(_ id: UUID, to folder: UUID?) {
        changeMeeting(id) { $0.folderID = folder }
    }

    /// Deletes a meeting, its transcript and any sound kept of it. The one being recorded is stopped first, by Stop.
    func deleteMeeting(_ id: UUID) {
        guard let parts = services.meetings, meetingsController?.recording?.id != id else { return }
        changeMeetings { try parts.store.deleteMeeting(id: id) }
        // A transcript being written deletes the sound itself once it finds the meeting gone.
        if meetingsController?.writing.contains(id) != true {
            parts.recorder.deleteSound(of: id)
        }
    }

    /// Puts meetings in a folder, or in none with nil, as dragging them onto it does.
    func moveMeetings(_ ids: [UUID], to folder: UUID?) {
        guard let store = services.meetings?.store, !ids.isEmpty else { return }
        changeMeetings {
            for id in ids {
                // As saved now, so a change the recording made meanwhile is kept.
                guard var meeting = try store.meeting(id: id), meeting.folderID != folder else { continue }
                meeting.folderID = folder
                try store.saveMeeting(meeting)
            }
        }
        meetingsController?.exportMeetings()
    }

    // MARK: Suggested folders

    /// Works out a folder for each meeting in none from the meetings in folders, else a folder to make for it, or
    /// none while Settings says not to, and forgets what was chosen on Unfiled for meetings now in a folder.
    func suggestFolders() {
        var found: [UUID: FolderSuggestion] = [:]
        var new: [UUID: NewFolderSuggestion] = [:]
        if suggestsFolders {
            let ownEmail = meetingsController?.calendar?.account?.email
            let skipping = Set([meetingsController?.recording?.id].compactMap { $0 })
            found = FolderSuggestions.suggestions(
                for: meetings,
                folders: folders,
                invited: suggestionPeople.invited,
                speakers: suggestionPeople.speakers,
                ownEmail: ownEmail,
                skipping: skipping
            )
            new = FolderSuggestions.newFolders(
                for: meetings,
                folders: folders,
                existing: found,
                invited: suggestionPeople.invited,
                speakers: suggestionPeople.speakers,
                ownEmail: ownEmail,
                skipping: skipping
            )
        }
        if found != folderSuggestions { folderSuggestions = found }
        if new != newFolderSuggestions { newFolderSuggestions = new }
        if !filingChoices.isEmpty {
            let unfiled = Set(meetings.filter { folder($0.folderID) == nil }.map(\.id))
            let kept = filingChoices.filter { unfiled.contains($0.key) }
            if kept.count != filingChoices.count { filingChoices = kept }
        }
    }

    /// The folder suggested for a meeting, while it is still there.
    func suggestedFolder(for id: UUID) -> MeetingFolder? {
        folder(folderSuggestions[id]?.folderID)
    }

    /// The folder offered to a meeting in none, and why: one suggested from the meetings in folders, else one to
    /// make. `there` says "there" for the folder, as beside a pop-up that names it.
    func folderOffer(for id: UUID, there: Bool = false) -> FolderOffer? {
        if let folder = suggestedFolder(for: id), let found = folderSuggestions[id] {
            return FolderOffer(
                folderName: folder.name, reason: found.reasonText(folderName: folder.name, there: there), isNew: false
            )
        }
        guard let new = newFolderSuggestions[id], folder(named: new.name) == nil else { return nil }
        return FolderOffer(folderName: new.name, reason: new.reasonText, isNew: true, action: new.actionText)
    }

    /// Puts a meeting in the folder suggested for it, or makes the folder proposed for it and moves into it every
    /// meeting proposed for that folder that is still in none.
    func fileSuggested(_ id: UUID) {
        if let folder = suggestedFolder(for: id) {
            moveMeetings([id], to: folder.id)
        } else if let new = newFolderSuggestions[id] {
            makeSuggestedFolder(new)
        }
    }

    /// Makes the folder proposed for meetings in none, or takes one with its name made meanwhile, and moves into it
    /// the meetings proposed for it that are still in none. Returns the folder.
    @discardableResult
    func makeSuggestedFolder(_ suggestion: NewFolderSuggestion) -> UUID? {
        guard let folderID = folder(named: suggestion.name)?.id ?? newFolder(named: suggestion.name) else {
            return nil
        }
        let unfiled = Set(meetings.filter { folder($0.folderID) == nil }.map(\.id))
        moveMeetings(suggestion.meetings.filter { unfiled.contains($0) }, to: folderID)
        return folderID
    }

    /// The folder with this name, compared without case, accents or punctuation.
    private func folder(named name: String) -> MeetingFolder? {
        let key = FolderSuggestions.nameKey(name)
        return folders.first { FolderSuggestions.nameKey($0.name) == key }
    }

    /// The folder Unfiled shows for a meeting, to move it to: the one chosen there, else the one suggested.
    func filingTarget(_ id: UUID) -> MeetingFolder? {
        if let chosen = filingChoices[id] { return folder(chosen) }
        return suggestedFolder(for: id)
    }

    /// Chooses the folder Unfiled shows for a meeting, or Choose Folder with nil. Nothing moves until Move.
    func chooseFiling(_ folder: UUID?, for id: UUID) {
        filingChoices[id] = .some(folder)
    }

    /// Moves a meeting on Unfiled to the folder shown for it.
    func file(_ id: UUID) {
        guard let folder = filingTarget(id) else { return }
        moveMeetings([id], to: folder.id)
    }

    /// The meetings listed on Unfiled that have a folder shown to move them to, or one proposed to make.
    var fileableMeetings: [UUID] {
        guard meetingShelf == .unfiled else { return [] }
        return shownMeetings.map(\.id).filter { id in
            filingTarget(id) != nil || (filingChoices[id] == nil && newFolderSuggestions[id] != nil)
        }
    }

    /// Moves every meeting listed on Unfiled to the folder shown for it, and makes the folders proposed for the
    /// rest with them in, as File Suggested does.
    func fileAllShown() {
        var moves: [UUID: [UUID]] = [:]
        var proposed: [(key: String, suggestion: NewFolderSuggestion, ids: [UUID])] = []
        for id in fileableMeetings {
            if let target = filingTarget(id) {
                moves[target.id, default: []].append(id)
            } else if let new = newFolderSuggestions[id] {
                let key = FolderSuggestions.nameKey(new.name)
                if let index = proposed.firstIndex(where: { $0.key == key }) {
                    proposed[index].ids.append(id)
                } else {
                    proposed.append((key, new, [id]))
                }
            }
        }
        // Folder by folder in the sidebar's order, so the same moves always happen the same way.
        for folder in folders {
            guard let ids = moves[folder.id] else { continue }
            moveMeetings(ids, to: folder.id)
        }
        // Only the meetings listed, as File Suggested says how many it moves.
        for made in proposed {
            makeSuggestedFolder(NewFolderSuggestion(name: made.suggestion.name, reason: made.suggestion.reason, meetings: made.ids))
        }
    }

    /// The meetings a drag from a meeting's row carries: the selected ones, in the list's order, when it is one of
    /// them, else that meeting alone.
    func draggedMeetings(from id: UUID) -> [UUID] {
        guard isSelectingMeetings, selectedMeetings.contains(id) else { return [id] }
        let selected = selectedMeetings
        return shownMeetings.map(\.id).filter { selected.contains($0) }
    }

    /// Reads the meeting as saved now, so a change the recording made meanwhile is kept, changes it and saves it.
    private func changeMeeting(_ id: UUID, _ body: (inout Meeting) -> Void) {
        guard let store = services.meetings?.store else { return }
        changeMeetings {
            guard var meeting = try store.meeting(id: id) else { return }
            body(&meeting)
            try store.saveMeeting(meeting)
        }
        // A renamed or moved meeting's exported file follows it.
        meetingsController?.exportMeetings()
    }

    // MARK: Selecting meetings

    /// Starts selecting meetings in the list, with none selected, to move, copy or delete several together.
    func selectMeetings() {
        isSelectingMeetings = true
        selectedMeetings = []
        meetingAnchor = nil
    }

    /// Stops selecting meetings, changing none.
    func stopSelectingMeetings() {
        isSelectingMeetings = false
        selectedMeetings = []
        meetingAnchor = nil
        copiedSelection = false
    }

    /// Whether a meeting can be selected: any but the one being recorded, which only Stop ends.
    func canSelect(_ meeting: Meeting) -> Bool {
        meetingsController?.recording?.id != meeting.id
    }

    /// Selects a meeting, or lets it go when it was selected. With `extending`, as with Shift held, every meeting
    /// listed from the one clicked last to this one is selected.
    func toggleMeeting(_ id: UUID, extending: Bool = false) {
        guard isSelectingMeetings, let meeting = shownMeetings.first(where: { $0.id == id }), canSelect(meeting) else {
            return
        }
        let listed = shownMeetings.filter { canSelect($0) }.map(\.id)
        if extending, let anchor = meetingAnchor, anchor != id,
           let from = listed.firstIndex(of: anchor), let to = listed.firstIndex(of: id) {
            selectedMeetings.formUnion(listed[min(from, to)...max(from, to)])
        } else if selectedMeetings.contains(id) {
            selectedMeetings.remove(id)
        } else {
            selectedMeetings.insert(id)
        }
        meetingAnchor = id
    }

    /// Puts the selected meetings in a folder, or in none with nil, and stops selecting.
    func moveSelectedMeetings(to folder: UUID?) {
        let selected = selectedMeetings
        moveMeetings(shownMeetings.map(\.id).filter { selected.contains($0) }, to: folder)
        stopSelectingMeetings()
    }

    /// Makes a folder with the selected meetings in it, and stops selecting. Nothing happens for a name of only
    /// spaces.
    func moveSelectedMeetings(toNewFolderNamed name: String) {
        guard let folder = newFolder(named: name) else { return }
        moveSelectedMeetings(to: folder)
    }

    /// The selected meetings that have a transcript to copy, oldest first.
    private var selectedTranscripts: [Meeting] {
        shownMeetings.filter { selectedMeetings.contains($0.id) && $0.state == .ready && canSelect($0) }.reversed()
    }

    var canCopySelectedMeetings: Bool { !selectedTranscripts.isEmpty }

    /// Copies the selected meetings' transcripts, oldest first, each with its title and when it was, and says so on
    /// Copy for a moment. Selecting goes on, so they can be moved or deleted next.
    func copySelectedMeetings() {
        guard let store = services.meetings?.store else { return }
        let texts = selectedTranscripts.compactMap { meeting -> String? in
            guard let turns = try? store.turns(ofMeeting: meeting.id), !turns.isEmpty else { return nil }
            return MeetingTranscript.text(of: turns, style: .full, heading: MeetingText.heading(of: meeting))
        }
        guard !texts.isEmpty else { return }
        services.system.copyToClipboard(texts.joined(separator: "\n\n\n"))
        // One copy shows as copied at a time, as they share the moment.
        copiedID = nil
        copiedSelection = true
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.copiedSelection = false
        }
    }

    /// Deletes the selected meetings, their transcripts and any sound kept of them, and stops selecting. The one being
    /// recorded can't be selected.
    func deleteSelectedMeetings() {
        guard let parts = services.meetings else { return }
        let doomed = shownMeetings.filter { selectedMeetings.contains($0.id) && canSelect($0) }.map(\.id)
        guard !doomed.isEmpty else { return }
        changeMeetings {
            for id in doomed { try parts.store.deleteMeeting(id: id) }
        }
        // A transcript being written deletes the sound itself once it finds the meeting gone.
        for id in doomed where meetingsController?.writing.contains(id) != true {
            parts.recorder.deleteSound(of: id)
        }
        stopSelectingMeetings()
    }

    // MARK: Deleting turns

    /// Starts selecting turns of the open meeting, with none selected, to delete several together.
    func selectTurns() {
        guard openMeeting?.state == .ready, !openTurns.isEmpty else { return }
        isSelectingTurns = true
        selectedTurns = []
        selectionAnchor = nil
    }

    /// Stops selecting turns, deleting nothing.
    func stopSelectingTurns() {
        isSelectingTurns = false
        selectedTurns = []
        selectionAnchor = nil
    }

    /// Selects a turn, or lets it go when it was selected. With `extending`, as with Shift held, every turn on show
    /// from the one clicked last to this one is selected.
    func toggleTurn(_ index: Int, extending: Bool = false) {
        guard isSelectingTurns, openTurns.indices.contains(index) else { return }
        if extending, let anchor = selectionAnchor, anchor != index {
            let between = min(anchor, index)...max(anchor, index)
            selectedTurns.formUnion(shownTurns.map(\.id).filter { between.contains($0) })
        } else if selectedTurns.contains(index) {
            selectedTurns.remove(index)
        } else {
            selectedTurns.insert(index)
        }
        selectionAnchor = index
    }

    /// The selected turns on the Write page, in the order they were said: their words alone when one voice said them
    /// all, and each with who said it otherwise. Selecting stops.
    func openSelectedTurnsInWrite() {
        let turns = selectedTurns.sorted().compactMap { openTurns.indices.contains($0) ? openTurns[$0] : nil }
        guard !turns.isEmpty else { return }
        let voices = Set(turns.map(\.speaker))
        let text = MeetingTranscript.text(of: turns, style: voices.count > 1 ? .withoutTimes : .textOnly)
        stopSelectingTurns()
        openWrite(with: text)
    }

    /// The screen pictures shown under the selected turns, which are deleted with them.
    var picturesOfSelectedTurns: [MeetingPicture] {
        let byTurn = picturesByTurn
        return selectedTurns.sorted().flatMap { byTurn[$0] ?? [] }
    }

    /// Deletes the selected turns from the open meeting's transcript, with the screen pictures shown under them, and
    /// stops selecting. The other turns keep their times. The exported file is written again, and iCloud sends the
    /// shorter transcript.
    func deleteSelectedTurns() {
        guard let id = openMeetingID, let parts = services.meetings, openMeeting?.state == .ready else { return }
        let turns = openTurns
        let doomed = selectedTurns.filter { turns.indices.contains($0) }
        guard !doomed.isEmpty else { return }
        let pictures = Set(picturesOfSelectedTurns.map(\.id))
        let kept = turns.indices.filter { !doomed.contains($0) }.map { turns[$0] }
        changeMeetings {
            // A transcript that changed meanwhile, as from another Mac, isn't overwritten: the page shows it instead.
            guard try parts.store.turns(ofMeeting: id) == turns else { return }
            // The pictures go first, so iCloud never sends the shorter transcript with them.
            try parts.pictures?.deletePictures(pictures, ofMeeting: id)
            try parts.store.setTurns(kept, ofMeeting: id)
        }
        stopSelectingTurns()
        meetingsController?.exportMeetings()
    }

    // MARK: Naming speakers

    /// Gives every turn `speaker` said in the open meeting the name typed: a person's name, or Others or Speaker 2
    /// when those are typed. You stays the microphone's. The rename is made on the transcript as saved now, so a change
    /// from another Mac meanwhile is kept. The exported file is written again, and iCloud sends the transcript.
    func renameSpeaker(_ speaker: MeetingSpeaker, to text: String) {
        guard speaker != .you, let id = openMeetingID, let store = services.meetings?.store,
              openMeeting?.state == .ready, let name = MeetingSpeaker.typed(text), name != speaker else { return }
        changeMeetings {
            let turns = try store.turns(ofMeeting: id)
            guard turns.contains(where: { $0.speaker == speaker }) else { return }
            try store.setTurns(MeetingTurns.renaming(speaker, to: name, in: turns), ofMeeting: id)
        }
        meetingsController?.exportMeetings()
    }

    /// Lets go of selected turns the search hides.
    func keepShownSelection() {
        guard !selectedTurns.isEmpty else { return }
        selectedTurns.formIntersection(shownTurns.map(\.id))
    }

    // MARK: Folders

    /// Makes a folder and returns it, or nil for a name of only spaces.
    @discardableResult
    func newFolder(named name: String) -> UUID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let store = services.meetings?.store else { return nil }
        let folder = MeetingFolder(name: name, createdAt: Date())
        changeMeetings { try store.saveMeetingFolder(folder) }
        return folders.contains { $0.id == folder.id } ? folder.id : nil
    }

    func renameFolder(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let store = services.meetings?.store, var folder = folder(id) else { return }
        folder.name = name
        changeMeetings { try store.saveMeetingFolder(folder) }
        meetingsController?.exportMeetings()
    }

    /// Deletes a folder. Its meetings stay, in no folder.
    func deleteFolder(_ id: UUID) {
        guard let store = services.meetings?.store else { return }
        if meetingShelf == .folder(id) { meetingShelf = .all }
        changeMeetings { try store.deleteMeetingFolder(id: id) }
        meetingsController?.exportMeetings()
    }

    /// Puts the folders at `offsets` before the one at `destination`, as the sidebar's drag gives them, and keeps
    /// that order.
    func moveFolders(from offsets: IndexSet, to destination: Int) {
        guard let store = services.meetings?.store else { return }
        let before = folders
        let after = MeetingFolder.moving(before, from: offsets, to: destination)
        let changed = after.filter { folder in before.first { $0.id == folder.id } != folder }
        guard !changed.isEmpty else { return }
        changeMeetings {
            for folder in changed { try store.saveMeetingFolder(folder) }
        }
    }

    /// Puts a folder in another's place, as dropping one folder on another in the Tabs layout does.
    func moveFolder(_ id: UUID, toPlaceOf target: UUID) {
        guard let from = folders.firstIndex(where: { $0.id == id }),
              let to = folders.firstIndex(where: { $0.id == target }), from != to else { return }
        moveFolders(from: IndexSet(integer: from), to: to > from ? to + 1 : to)
    }

    // MARK: Copying

    /// Copies a meeting's transcript with its title and when it was, or only its words.
    func copyMeeting(_ meeting: Meeting, style: MeetingCopyStyle = .full) {
        guard let store = services.meetings?.store,
              let turns = try? store.turns(ofMeeting: meeting.id), !turns.isEmpty
        else { return }
        let text = MeetingTranscript.text(of: turns, style: style, heading: MeetingText.heading(of: meeting))
        services.system.copyToClipboard(text)
        showCopied(meeting.id)
    }

    /// Copies what live text has written so far of the meeting being recorded.
    func copyLiveText() {
        guard let recording = meetingsController?.recording, !recording.liveTurns.isEmpty else { return }
        let heading = meetings.first { $0.id == recording.id }.map(MeetingText.heading(of:)) ?? []
        services.system.copyToClipboard(MeetingTranscript.text(of: recording.liveTurns, style: .full, heading: heading))
        showCopied(recording.id)
    }

    /// Copies one turn's words.
    func copyTurn(_ shown: ShownTurn) {
        services.system.copyToClipboard(shown.turn.text)
        copiedTurn = shown.id
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.copiedTurn = nil
        }
    }

    private func showCopied(_ id: UUID) {
        copiedID = id
        copiedSelection = false
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.copiedID = nil
        }
    }
}
