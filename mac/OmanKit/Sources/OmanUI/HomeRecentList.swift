import Foundation
import OmanCore

/// What Home's Recent list shows: dictations and meetings together, or one of them.
enum HomeRecentKind: String, CaseIterable, Identifiable, Sendable {
    case all, dictations, meetings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .dictations: "Dictations"
        case .meetings: "Meetings"
        }
    }
}

/// A dictation or a meeting in Home's Recent list.
enum HomeRecentItem: Identifiable, Equatable, Sendable {
    case dictation(SavedDictation)
    case meeting(Meeting)

    var id: UUID {
        switch self {
        case .dictation(let dictation): dictation.id
        case .meeting(let meeting): meeting.id
        }
    }

    /// When it was dictated, or when the meeting began.
    var date: Date {
        switch self {
        case .dictation(let dictation): dictation.date
        case .meeting(let meeting): meeting.startedAt
        }
    }
}

/// The dictations and meetings of one day in Home's Recent list, under its heading.
struct HomeRecentDay: Identifiable, Equatable {
    let title: String
    let items: [HomeRecentItem]
    var id: String { title }
}

enum HomeRecentList {
    /// The dictations and meetings of `kind`, newest first. Two at the same moment keep a fixed order.
    static func items(dictations: [SavedDictation], meetings: [Meeting], kind: HomeRecentKind) -> [HomeRecentItem] {
        var items: [HomeRecentItem] = []
        if kind != .meetings { items += dictations.map(HomeRecentItem.dictation) }
        if kind != .dictations { items += meetings.map(HomeRecentItem.meeting) }
        return items.sorted { lhs, rhs in
            lhs.date != rhs.date ? lhs.date > rhs.date : lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Who was in each meeting, for its row: the people invited, from its calendar event, else the names the call
    /// gave its speakers.
    static func people(invited: [UUID: [CalendarPerson]], speakers: [UUID: [String]]) -> [UUID: [String]] {
        var names = speakers
        for (id, people) in invited where !people.isEmpty {
            names[id] = people.map(\.displayName)
        }
        return names
    }
}

extension HomeFormat {
    /// What a meeting's row says after its name: "56 min · Dana Kim, Theo Park", "14 min · 6 people", or how far it
    /// got while it has no transcript.
    static func meetingRowDetail(_ meeting: Meeting, people: [String], isRecording: Bool) -> String {
        if isRecording { return "Recording now" }
        switch meeting.state {
        case .recording, .transcribing:
            return "Writing the transcript…"
        case .failed:
            return "No transcript"
        case .ready:
            break
        }
        var parts = [MeetingFormat.duration(meeting.duration())]
        // Two names fit on the line; more are counted.
        if people.count > 2 {
            parts.append("\(people.count.formatted()) people")
        } else if !people.isEmpty {
            parts.append(people.joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }
}
