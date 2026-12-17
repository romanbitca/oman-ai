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

/// The line a search shows under a meeting in the Meetings list: who said the words, and the words around them, with
/// the part that matched apart so it can be drawn heavier.
struct MeetingSearchLine: Equatable, Sendable {
    let speaker: String
    let before: String
    let match: String
    let after: String
}

extension HomeFormat {
    /// Who was in a meeting, on its row in the Meetings list: "Dana Kim, Theo Park", "Maya Lindt, Jonas Weber and 3
    /// more", "6 people", or nil when nobody is known.
    static func meetingPeople(_ people: [String]) -> String? {
        switch people.count {
        case 0: nil
        case 1, 2: people.joined(separator: ", ")
        // Past five, two names say little about who was there.
        case 3...5: people.prefix(2).joined(separator: ", ") + " and \(people.count - 2) more"
        default: "\(people.count.formatted()) people"
        }
    }

    /// The second line of a meeting's row in the Meetings list: how far it got while it has no transcript, else who
    /// was there, else where it was recorded.
    static func meetingListDetail(_ meeting: Meeting, people: [String], isRecording: Bool) -> String {
        if isRecording { return "Recording now" }
        switch meeting.state {
        case .recording, .transcribing:
            return "Writing the transcript…"
        case .failed:
            return "No transcript"
        case .ready:
            if let names = meetingPeople(people) { return names }
            guard let app = meeting.app, app != .mac else { return "Recorded on this Mac" }
            return app.name
        }
    }

    /// How many letters of a turn a search line shows before the words found, at most, so they stay in sight.
    static let searchLead = 28

    /// The words of `turn` around the first place they hold `query`, on one line, or nil when they don't hold it. A
    /// long start is cut at a word, with an ellipsis; the end is left for the row to cut.
    static func searchLine(_ turn: MeetingTurn, matching query: String) -> MeetingSearchLine? {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = turn.text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard !words.isEmpty,
              let found = text.range(of: words, options: [.caseInsensitive, .diacriticInsensitive])
        else { return nil }
        var before = String(text[..<found.lowerBound])
        if before.count > searchLead {
            let tail = before.suffix(searchLead)
            // From the first whole word of the tail.
            let start = tail.firstIndex(where: \.isWhitespace).map { tail.index(after: $0) } ?? tail.startIndex
            before = "…" + tail[start...]
        }
        return MeetingSearchLine(
            speaker: turn.speaker.name,
            before: before,
            match: String(text[found]),
            after: String(text[found.upperBound...])
        )
    }
}
