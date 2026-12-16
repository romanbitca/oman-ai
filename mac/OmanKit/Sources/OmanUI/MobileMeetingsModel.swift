import Foundation
import Observation
import OmanCore

/// The iPhone's Meetings tab: the meetings iCloud brought from a Mac, to read and copy. The iPhone records none, and
/// changes or deletes none.
@MainActor
@Observable
public final class MobileMeetingsModel {
    /// Meetings with a transcript, newest first.
    public private(set) var meetings: [Meeting] = []
    public private(set) var folders: [MeetingFolder] = []
    /// Matches titles, folders, the people invited and what was said.
    public var search = ""
    /// A meeting or a turn just copied, for the button's Copied.
    public private(set) var copiedID: String?

    @ObservationIgnored private let store: (any MeetingStore)?
    @ObservationIgnored private let people: (any MeetingPeopleStore)?
    @ObservationIgnored private let system: any SystemBridging
    @ObservationIgnored private var copiedTask: Task<Void, Never>?
    /// The last search of what was said, so a redraw doesn't ask the database again.
    @ObservationIgnored private var said: (text: String, ids: Set<UUID>)?

    public init(store: (any MeetingStore)?, people: (any MeetingPeopleStore)?, system: any SystemBridging) {
        self.store = store
        self.people = people
        self.system = system
    }

    public func reload() {
        meetings = ((try? store?.meetings()) ?? [])
            .filter { $0.state == .ready }
            .sorted { $0.startedAt > $1.startedAt }
        folders = (try? store?.meetingFolders()) ?? []
        said = nil
    }

    /// The meetings the search finds, by day, newest first.
    public func days(calendar: Calendar = .current) -> [(day: Date, meetings: [Meeting])] {
        var days: [(day: Date, meetings: [Meeting])] = []
        for meeting in shown {
            let day = calendar.startOfDay(for: meeting.startedAt)
            if days.last?.day == day {
                days[days.count - 1].meetings.append(meeting)
            } else {
                days.append((day, [meeting]))
            }
        }
        return days
    }

    var shown: [Meeting] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return meetings }
        let saying = saidIn(text)
        return meetings.filter { meeting in
            meeting.title.localizedStandardContains(text)
                || folderName(of: meeting)?.localizedStandardContains(text) == true
                || invited(to: meeting).contains { $0.displayName.localizedStandardContains(text) }
                || saying.contains(meeting.id)
        }
    }

    public func folderName(of meeting: Meeting) -> String? {
        guard let id = meeting.folderID else { return nil }
        return folders.first { $0.id == id }?.name
    }

    public func invited(to meeting: Meeting) -> [CalendarPerson] {
        (try? people?.people(ofMeeting: meeting.id)) ?? []
    }

    public func turns(of meeting: Meeting) -> [MeetingTurn] {
        (try? store?.turns(ofMeeting: meeting.id)) ?? []
    }

    /// "14:00 · 32 min", or the start alone for a meeting without an end.
    public static func time(of meeting: Meeting) -> String {
        let start = meeting.startedAt.formatted(date: .omitted, time: .shortened)
        guard let end = meeting.endedAt else { return start }
        let minutes = max(1, Int((end.timeIntervalSince(meeting.startedAt) / 60).rounded()))
        return "\(start) · \(minutes) min"
    }

    /// Copies the transcript with its title and when it was, as on the Mac.
    public func copy(_ meeting: Meeting, style: MeetingCopyStyle = .full) {
        let turns = turns(of: meeting)
        guard !turns.isEmpty else { return }
        system.copyToClipboard(MeetingTranscript.text(of: turns, style: style, heading: MeetingText.heading(of: meeting)))
        showCopied(meeting.id.uuidString)
    }

    /// Copies one turn's words.
    public func copy(_ turn: MeetingTurn, at index: Int, of meeting: Meeting) {
        system.copyToClipboard(turn.text)
        showCopied(Self.turnID(index, of: meeting))
    }

    public static func turnID(_ index: Int, of meeting: Meeting) -> String {
        "\(meeting.id.uuidString)#\(index)"
    }

    private func saidIn(_ text: String) -> Set<UUID> {
        if let said, said.text == text { return said.ids }
        let ids = (try? store?.meetingIDs(saying: text)) ?? []
        said = (text, ids)
        return ids
    }

    private func showCopied(_ id: String) {
        copiedID = id
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.copiedID = nil
        }
    }
}
