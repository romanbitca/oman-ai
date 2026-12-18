import Foundation
import Observation
import OmanCore

/// Google Calendar for meetings: names a recording after the event it overlaps, keeps who was invited, and lists the
/// calls coming up. It only reads the calendar.
@MainActor
@Observable
public final class MeetingCalendarController {
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let parts: MeetingCalendarServices?
    /// Called after a meeting's name or people changed, so OmanAI's window reads its list again.
    @ObservationIgnored public var onChange: @MainActor () -> Void = {}
    @ObservationIgnored var now: () -> Date = Date.init
    /// How often the calendar is asked whether an event changed, such as a call cancelled shortly before it. The
    /// question fetches next to nothing; the calls coming up are read again only when something changed.
    @ObservationIgnored var checkInterval: TimeInterval = 60
    /// How long the calls coming up are kept without a change before they are read again anyway, as the week ahead
    /// moves on.
    @ObservationIgnored var comingUpInterval: TimeInterval = 30 * 60
    /// A check asks for changes from this long before the last reading, in case the Mac's clock runs ahead of
    /// Google's.
    static let clockSlack: TimeInterval = 30
    /// How far ahead Coming Up looks.
    @ObservationIgnored var comingUpSpan: TimeInterval = 7 * 24 * 60 * 60
    @ObservationIgnored private var comingUpReadAt: Date?
    @ObservationIgnored private var comingUpCheckedAt: Date?
    /// The name the calendar gave each meeting while OmanAI runs, so a better match found later may replace it.
    @ObservationIgnored private var givenTitles: [UUID: String] = [:]
    /// Counts each meeting's lookups, so an earlier lookup that answers late doesn't undo a later one.
    @ObservationIgnored private var lookups: [UUID: Int] = [:]

    /// The account signed in, or nil.
    public private(set) var account: CalendarAccount?
    public private(set) var isSigningIn = false
    /// The calendars the person sees, their own first, once Settings asked for them.
    public private(set) var calendars: [CalendarInfo] = []
    /// The events with a call link from now to a week ahead, soonest first.
    public private(set) var upcoming: [CalendarEvent] = []
    /// Whether `upcoming` was read since signing in, so that an empty list means no calls rather than not known yet.
    public private(set) var hasReadUpcoming = false
    /// What went wrong last, as a sentence for Settings.
    public private(set) var problem: String?
    /// Goes up whenever a meeting's people are saved, so that a page showing them reads them again.
    public private(set) var peopleChanges = 0

    public init(services: AppServices) {
        self.services = services
        parts = services.calendar
        account = parts?.calendar.account()
    }

    public var isSignedIn: Bool { account != nil }

    /// The calendars chosen in Settings; none means the account's own.
    private var chosenCalendars: [String] {
        (try? services.settings.preferences().meetingCalendars) ?? []
    }

    // MARK: Signing in

    /// Opens Google's page, and once the person signed in, reads their calendars and what's coming up.
    public func signIn() async {
        guard let parts, !isSigningIn else { return }
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            account = try await parts.calendar.signIn()
            problem = nil
            await loadCalendars()
            await readComingUp(force: true)
        } catch CalendarProblem.cancelled {
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Forgets the sign-in. The people already kept with meetings stay.
    public func signOut() async {
        guard let parts else { return }
        account = nil
        calendars = []
        upcoming = []
        hasReadUpcoming = false
        problem = nil
        comingUpReadAt = nil
        comingUpCheckedAt = nil
        await parts.calendar.signOut()
    }

    /// Reads the calendars the person sees, for Settings.
    public func loadCalendars() async {
        guard let parts, account != nil else { return }
        do {
            calendars = try await parts.calendar.calendars()
            problem = nil
        } catch {
            handle(error)
        }
    }

    /// The chosen calendars, as Settings shows them: their IDs, or the account's own when none still there is chosen.
    public func chosen(from ids: [String]) -> Set<String> {
        let known = Set(ids).intersection(calendars.map(\.id))
        if known.isEmpty, let own = calendars.first(where: \.isPrimary) ?? calendars.first {
            return [own.id]
        }
        return known
    }

    // MARK: Coming up

    /// Reads the calls coming up: at most once a minute, and only when the calendar says an event changed since
    /// the last reading, or that reading is half an hour old.
    public func readComingUp(force: Bool = false) async {
        guard let parts, account != nil else {
            upcoming = []
            hasReadUpcoming = false
            return
        }
        let now = now()
        if !force, let read = comingUpReadAt {
            if now.timeIntervalSince(comingUpCheckedAt ?? read) < checkInterval { return }
            if now.timeIntervalSince(read) < comingUpInterval {
                comingUpCheckedAt = now
                do {
                    let since = read.addingTimeInterval(-Self.clockSlack)
                    guard try await parts.calendar.changes(in: chosenCalendars, since: since) else { return }
                } catch {
                    handle(error)
                    return
                }
            }
        }
        comingUpReadAt = now
        comingUpCheckedAt = now
        do {
            let events = try await parts.calendar.events(
                in: chosenCalendars, from: now, to: now.addingTimeInterval(comingUpSpan)
            )
            upcoming = events.filter { $0.callLink != nil }
            hasReadUpcoming = true
            problem = nil
        } catch {
            comingUpReadAt = nil
            handle(error)
        }
    }

    /// Keeps the calls coming up fresh: OmanAI does while it runs, and the lists that show them while they do.
    public func followComingUp() async {
        while !Task.isCancelled {
            await readComingUp()
            try? await Task.sleep(for: .seconds(checkInterval))
        }
    }

    /// The next calls that haven't ended at this moment.
    public func comingUp(at date: Date, limit: Int = 3) -> [CalendarEvent] {
        MeetingCalendarMatch.comingUp(upcoming, now: date, limit: limit)
    }

    // MARK: Meetings

    /// The people invited to a meeting, from its calendar event.
    public func people(ofMeeting id: UUID) -> [CalendarPerson] {
        (try? parts?.people.people(ofMeeting: id)) ?? []
    }

    /// Meetings came from elsewhere, as from iCloud, and may have brought people: a page showing them reads them again.
    public func peopleMayHaveChanged() {
        peopleChanges += 1
    }

    /// Finds the event a recording overlaps: its guests are kept with the meeting, and its name replaces the meeting's
    /// while that is still the one OmanAI gave it: the app's, the call window's, or an earlier event's. Called when a
    /// recording starts and again when it stops, when the whole call is known. Returns whether an event was found.
    @discardableResult
    public func nameMeeting(_ id: UUID, windowTitle: String?) async -> Bool {
        guard let parts, account != nil, let store = services.meetings?.store,
              let meeting = try? store.meeting(id: id)
        else { return false }
        let lookup = (lookups[id] ?? 0) + 1
        lookups[id] = lookup
        let start = meeting.startedAt
        let end = meeting.endedAt ?? start
        let events: [CalendarEvent]
        do {
            events = try await parts.calendar.events(
                in: chosenCalendars, from: start, to: end.addingTimeInterval(MeetingCalendarMatch.earlyJoin)
            )
        } catch {
            handle(error)
            return false
        }
        guard lookups[id] == lookup,
              let event = MeetingCalendarMatch.event(for: start, end: end, app: meeting.app, in: events),
              // Read again after the wait: the meeting may have been renamed or deleted meanwhile.
              var current = try? store.meeting(id: id)
        else { return false }
        let automatic = Set([(current.app ?? .mac).untitledCall, windowTitle, givenTitles[id]].compactMap { $0 })
        var changed = false
        if !event.title.isEmpty, current.title == event.title || automatic.contains(current.title) {
            givenTitles[id] = event.title
            if current.title != event.title {
                current.title = event.title
                changed = true
            }
        }
        // A repeating event's other times suggest the folder.
        if let series = event.seriesID, current.calendarSeries != series {
            current.calendarSeries = series
            changed = true
        }
        if changed { try? store.saveMeeting(current) }
        try? parts.people.setPeople(event.people, ofMeeting: id)
        peopleChanges += 1
        onChange()
        return true
    }

    private func handle(_ error: any Error) {
        if case CalendarProblem.signedOut = error {
            account = nil
            calendars = []
            upcoming = []
            hasReadUpcoming = false
        }
        problem = error.localizedDescription
    }
}
