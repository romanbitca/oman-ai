import Foundation

/// Someone invited to a calendar event.
public struct CalendarPerson: Hashable, Codable, Sendable {
    /// The name the calendar has for them, when it has one.
    public var name: String?
    public var email: String

    public init(name: String?, email: String) {
        self.name = name
        self.email = email
    }

    /// The name the calendar has, else the email.
    public var displayName: String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? email : trimmed
    }

    /// "Dana Lee, Sam Park and sam@example.com".
    public static func list(_ people: [CalendarPerson]) -> String {
        let names = people.map(\.displayName)
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}

/// The Google account signed in for the calendar.
public struct CalendarAccount: Equatable, Codable, Sendable {
    /// Unknown when Google didn't say.
    public var email: String?

    public init(email: String?) {
        self.email = email
    }
}

/// One of the calendars the person sees in Google Calendar.
public struct CalendarInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public var name: String
    /// The account's own calendar, which is read when no other is chosen.
    public var isPrimary: Bool

    public init(id: String, name: String, isPrimary: Bool) {
        self.id = id
        self.name = name
        self.isPrimary = isPrimary
    }
}

/// An event from the calendar, as meetings use it: its name, when it is, who is invited and the call to join.
public struct CalendarEvent: Identifiable, Equatable, Sendable {
    public let id: String
    public var calendarID: String
    /// Empty for an event with no title.
    public var title: String
    public var start: Date
    public var end: Date
    /// The guests, without the person signed in, rooms or anyone who declined.
    public var people: [CalendarPerson]
    /// The link that joins the event's call, when it has one.
    public var callLink: URL?
    /// For one time of a repeating event, that event's id, the same for every time; nil for an event that doesn't
    /// repeat.
    public var seriesID: String?

    public init(
        id: String,
        calendarID: String,
        title: String,
        start: Date,
        end: Date,
        people: [CalendarPerson] = [],
        callLink: URL? = nil,
        seriesID: String? = nil
    ) {
        self.id = id
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.people = people
        self.callLink = callLink
        self.seriesID = seriesID
    }

    /// The app the call link opens, when OmanAI knows it.
    public var callApp: MeetingApp? { callLink.flatMap(CallLinks.app(of:)) }
}

/// Something that went wrong with the calendar, as a sentence for the person.
public enum CalendarProblem: LocalizedError, Equatable, Sendable {
    /// The person closed Google's page without signing in.
    case cancelled
    /// Google no longer accepts the sign-in, as when it was ended from the Google account. The person signs in again.
    case signedOut
    /// The person left "View events" unticked on Google's page.
    case eventsNotAllowed
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .cancelled:
            "Signing in was cancelled."
        case .signedOut:
            "Google ended OmanAI's access to your calendar. Sign in again to name meetings from it."
        case .eventsNotAllowed:
            "OmanAI can only name meetings if it may see your events. Sign in again and leave that box ticked."
        case .failed(let message):
            message
        }
    }
}

/// Reads the person's calendar, only to name meetings and list the calls coming up. On the Mac it is Google Calendar.
public protocol CalendarProviding: AnyObject, Sendable {
    /// The account signed in on this Mac, or nil.
    func account() -> CalendarAccount?
    /// Opens Google's page to sign in, over OmanAI's window.
    @MainActor func signIn() async throws -> CalendarAccount
    /// Forgets the sign-in on this Mac and tells Google to end it.
    func signOut() async
    /// The calendars the person sees, their own first.
    func calendars() async throws -> [CalendarInfo]
    /// The events in these calendars, or the account's own when none is given, that overlap this stretch, soonest
    /// first. Events that last all day, were cancelled, or that the person declined are left out.
    func events(in calendars: [String], from start: Date, to end: Date) async throws -> [CalendarEvent]
    /// Whether any event in these calendars, or the account's own, changed since `date`: was added, moved, renamed,
    /// cancelled or answered. Asked every minute, so it fetches next to nothing.
    func changes(in calendars: [String], since date: Date) async throws -> Bool
}

/// Keeps one secret, such as the calendar's sign-in, in the Keychain: never in settings, backups or iCloud.
public protocol SecretStoring: Sendable {
    func load() throws -> Data?
    func save(_ data: Data) throws
    func delete() throws
}

/// Keeps the people invited to each meeting, from its calendar event.
public protocol MeetingPeopleStore: Sendable {
    /// In the calendar's order.
    func people(ofMeeting id: UUID) throws -> [CalendarPerson]
    /// Puts these people in place of the meeting's.
    func setPeople(_ people: [CalendarPerson], ofMeeting id: UUID) throws
    /// Every meeting's people at once, each in the calendar's order, for the lists. Meetings with none are left out.
    func peopleByMeeting() throws -> [UUID: [CalendarPerson]]
}

/// What naming meetings from the calendar needs.
public struct MeetingCalendarServices: Sendable {
    public let calendar: any CalendarProviding
    public let people: any MeetingPeopleStore

    public init(calendar: any CalendarProviding, people: any MeetingPeopleStore) {
        self.calendar = calendar
        self.people = people
    }
}

/// Which event a recorded call belongs to, and which calls are coming up.
public enum MeetingCalendarMatch {
    /// People join a call up to this long before its event starts.
    public static let earlyJoin: TimeInterval = 10 * 60

    /// The event a call from `start` to `end` belongs to, or nil. Only an event with a call link or someone else
    /// invited counts, so that a block such as "Focus time" never names a call, and never one whose link opens
    /// another app than the call's. An event whose Meet link has the call's code wins; then one whose link opens the
    /// call's app; then one with any call link; then the rest. Among those, the one that overlaps the call longest,
    /// then the one that starts nearest to it.
    public static func event(
        for start: Date,
        end: Date,
        app: MeetingApp?,
        meetCode: String? = nil,
        in events: [CalendarEvent]
    ) -> CalendarEvent? {
        let end = max(end, start)
        let knownApp = app == .mac ? nil : app
        let candidates = events.filter { event in
            guard event.callLink != nil || !event.people.isEmpty,
                  event.start.addingTimeInterval(-earlyJoin) <= end,
                  event.end > start
            else { return false }
            if let knownApp, let linked = event.callApp, linked != knownApp { return false }
            return true
        }
        if let meetCode,
           let coded = candidates.first(where: { $0.callLink.flatMap(CallLinks.meetCode(of:)) == meetCode }) {
            return coded
        }
        func rank(_ event: CalendarEvent) -> Int {
            guard event.callLink != nil else { return 0 }
            return knownApp != nil && event.callApp == knownApp ? 2 : 1
        }
        func overlap(_ event: CalendarEvent) -> TimeInterval {
            min(event.end, end).timeIntervalSince(max(event.start, start))
        }
        return candidates.min { first, second in
            if rank(first) != rank(second) { return rank(first) > rank(second) }
            if overlap(first) != overlap(second) { return overlap(first) > overlap(second) }
            return abs(first.start.timeIntervalSince(start)) < abs(second.start.timeIntervalSince(start))
        }
    }

    /// The next events with a call link that haven't ended, soonest first. An event in two calendars shows once.
    public static func comingUp(_ events: [CalendarEvent], now: Date, limit: Int = 3) -> [CalendarEvent] {
        var seen = Set<String>()
        return events
            .filter { $0.callLink != nil && $0.end > now }
            .sorted { $0.start == $1.start ? $0.title < $1.title : $0.start < $1.start }
            .filter { seen.insert($0.id).inserted }
            .prefix(limit)
            .map { $0 }
    }
}

/// The links that join a call, as calendar events carry them.
public enum CallLinks {
    /// The first link in this text that joins a call in an app OmanAI knows.
    public static func first(in text: String) -> URL? {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: range) {
            guard let url = match.url, url.scheme == "https" || url.scheme == "http", app(of: url) != nil else { continue }
            return url
        }
        return nil
    }

    /// The app a call link opens: Google Meet, Microsoft Teams, Zoom or Webex. Other links to those sites, such as a
    /// Teams channel or Zoom's home page, aren't calls.
    public static func app(of url: URL) -> MeetingApp? {
        guard let host = url.host?.lowercased() else { return nil }
        let path = url.path.lowercased()
        if host == "meet.google.com" { return meetCode(of: url) != nil ? .meet : nil }
        if host == "teams.microsoft.com" {
            return path.hasPrefix("/l/meetup-join/") || path.hasPrefix("/meet/") ? .teams : nil
        }
        if host == "teams.live.com" { return path.hasPrefix("/meet/") ? .teams : nil }
        if host == "zoom.us" || host.hasSuffix(".zoom.us") || host == "zoomgov.com" || host.hasSuffix(".zoomgov.com") {
            return path.hasPrefix("/j/") || path.hasPrefix("/my/") || path.hasPrefix("/w/") ? .zoom : nil
        }
        if host.hasSuffix(".webex.com") { return path.hasPrefix("/meet/") || path.contains("j.php") ? .webex : nil }
        return nil
    }

    /// A Meet link's code, such as "abc-defg-hij".
    public static func meetCode(of url: URL) -> String? {
        guard url.host?.lowercased() == "meet.google.com" else { return nil }
        let code = url.pathComponents.dropFirst().first?.lowercased() ?? ""
        return code.range(of: #"^[a-z]{3}-[a-z]{4}-[a-z]{3}$"#, options: .regularExpression) != nil ? code : nil
    }
}
