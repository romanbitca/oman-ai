#if os(macOS)
import Foundation
import OmanCore

/// The meeting item in the menu bar, beside OmanAI's icon: when the next call today starts, or how long a recording
/// has run. A click on it lists today's calls, each joined with a click, beside Record. What it shows is worked out
/// here, and the app draws it.
public enum MeetingMenuBar {
    /// The widest a call's name may be in the menu bar, in points. A longer one is cut short with "…".
    public static let titleWidth: CGFloat = 120

    /// The most calls the item's menu lists.
    static let menuLimit = 12

    /// What the item shows.
    public enum Label: Equatable, Sendable {
        /// No item: Settings turned it off, or this Mac can neither record nor read a calendar.
        case hidden
        /// The calendar's symbol alone: Google Calendar isn't signed in, or hasn't been read yet.
        case symbolOnly
        /// No call is left today.
        case noMeetings
        /// The next call today and when it starts. Settings says whether its name shows.
        case next(CalendarEvent, when: Start, showsTitle: Bool)
        /// A meeting is being recorded, for this long: "12:48", shown in this look, which is never Off.
        case recording(clock: String, look: MeetingRecordingLook)
    }

    /// When the next call starts, as the item says it.
    public enum Start: Equatable, Sendable {
        /// It started and hasn't ended.
        case now
        /// Within the hour: "in 25 min".
        case inMinutes(Int)
        /// Later today: "at 16:00".
        case at(Date)
    }

    /// A call in the item's menu: its name, and under it its times, its app and how soon it starts.
    public struct Row: Equatable, Sendable {
        /// "Design sync", or "No title".
        public let title: String
        /// "16:00 – 16:30 · Google Meet · in 25 min".
        public let detail: String
        /// What clicking it opens.
        public let link: URL?
        /// "Join in Google Meet".
        public let help: String
    }

    /// What the item shows now.
    /// - Parameters:
    ///   - canRecord: whether this Mac records meetings, for which the item's menu has Record.
    ///   - calendarSignedIn: whether Google Calendar is signed in, or nil in a build without it.
    ///   - upcoming: the calls coming up as the calendar last read them, or nil while they aren't known.
    ///   - recordingLook: how a recording shows. Off shows what the item shows when nothing is recorded.
    ///   - recordingSince: when the meeting being recorded started.
    public static func label(
        display: MeetingMenuBarDisplay,
        recordingLook: MeetingRecordingLook = .dotAndTime,
        canRecord: Bool,
        calendarSignedIn: Bool?,
        upcoming: [CalendarEvent]?,
        recordingSince: Date?,
        now: Date,
        calendar: Calendar = .current
    ) -> Label {
        guard display != .off else { return .hidden }
        if let recordingSince, recordingLook != .off {
            return .recording(clock: MeetingFormat.clock(now.timeIntervalSince(recordingSince)), look: recordingLook)
        }
        guard let calendarSignedIn else { return canRecord ? .symbolOnly : .hidden }
        guard calendarSignedIn, let upcoming else { return .symbolOnly }
        guard let next = today(upcoming, now: now, calendar: calendar).first else { return .noMeetings }
        return .next(next, when: start(of: next, now: now), showsTitle: display == .titleAndTime)
    }

    /// Today's calls that haven't ended, soonest first. An event in two calendars shows once.
    public static func today(_ events: [CalendarEvent], now: Date, calendar: Calendar = .current) -> [CalendarEvent] {
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return MeetingCalendarMatch.comingUp(events, now: now, limit: .max).filter { $0.start < midnight }
    }

    /// When a call starts, as the item and its menu say it. As in Coming Up, "in N min" is for the coming hour.
    static func start(of event: CalendarEvent, now: Date) -> Start {
        if event.start <= now { return .now }
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        return minutes <= 60 ? .inMinutes(minutes) : .at(event.start)
    }

    /// The words beside the item's symbol, or nil for none: "Design sync in 25 min", "in 25 min" or "at 16:00". With no
    /// call left today the symbol stands alone, and its help tag says so.
    /// A name wider than `titleWidth`, as `measure` gives a text's width in the menu bar's font, is cut short.
    public static func text(of label: Label, measure: (String) -> CGFloat) -> String? {
        switch label {
        case .hidden, .symbolOnly, .recording, .noMeetings:
            return nil
        case .next(let event, let when, let showsTitle):
            guard showsTitle else { return words(when, afterName: false) }
            return shortened(MeetingsComingUp.title(event), to: titleWidth, measure: measure) + " "
                + words(when, afterName: true)
        }
    }

    /// "in 25 min", "at 16:00", or "Now", which is "now" after a name: "Design sync now".
    static func words(
        _ start: Start,
        afterName: Bool,
        timeStyle: Date.FormatStyle = Date.FormatStyle(date: .omitted, time: .shortened)
    ) -> String {
        switch start {
        case .now: afterName ? "now" : "Now"
        case .inMinutes(let minutes): "in \(minutes) min"
        case .at(let date): "at " + date.formatted(timeStyle)
        }
    }

    /// The item's help tag: the whole name of the next call with its times and app, as a name may be cut short, or
    /// the name of the meeting being recorded.
    public static func help(of label: Label, recording title: String? = nil) -> String? {
        switch label {
        case .hidden: nil
        case .symbolOnly: "Meetings"
        case .noMeetings: "No more meetings today"
        case .next(let event, _, _):
            MeetingsComingUp.title(event) + ", " + MeetingsComingUp.times(event) + " · " + MeetingsComingUp.appName(event)
        case .recording: title.map { "Recording “\($0)”" } ?? "Recording a meeting"
        }
    }

    /// What VoiceOver says for the item. The next call's name is said with Time Only too, and the name of the
    /// meeting being recorded.
    public static func spoken(_ label: Label, recording title: String? = nil) -> String {
        switch label {
        case .hidden: return ""
        case .symbolOnly: return "Meetings"
        case .noMeetings: return "No more meetings today"
        case .next(let event, let when, _):
            let time = switch when {
            case .now: "now"
            case .inMinutes(let minutes): minutes == 1 ? "in 1 minute" : "in \(minutes) minutes"
            case .at: words(when, afterName: true)
            }
            return "Next meeting: \(MeetingsComingUp.title(event)), \(time)"
        case .recording(let clock, _):
            return title.map { "Recording \($0), \(clock)" } ?? "Recording a meeting, \(clock)"
        }
    }

    /// The meeting being recorded, first in the item's menu: its name, and under it its app and since when.
    public struct RecordingRow: Equatable, Sendable {
        /// "Developer stand-up".
        public let title: String
        /// "Google Meet · since 10:01 · 3 min".
        public let detail: String
        /// What clicking it does.
        public let help: String
    }

    public static func recordingRow(
        title: String,
        app: MeetingApp?,
        since: Date,
        now: Date,
        timeStyle: Date.FormatStyle = Date.FormatStyle(date: .omitted, time: .shortened)
    ) -> RecordingRow {
        let shown = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts: [String] = []
        // A recording of the whole Mac has no app to name.
        if let app, app != .mac { parts.append(app.name) }
        parts.append("since " + since.formatted(timeStyle))
        let minutes = Int(max(now.timeIntervalSince(since), 0) / 60)
        parts.append(minutes < 1 ? "under a minute" : "\(minutes) min")
        return RecordingRow(
            title: shown.isEmpty ? "No title" : shown,
            detail: parts.joined(separator: " · "),
            help: "Open this meeting in OmanAI"
        )
    }

    /// Where a label goes, by the room the menu bar leaves the item.
    public enum Placement: Equatable, Sendable {
        /// The item shows this label: the one asked for, or the next call without its name.
        case item(Label)
        /// The recording shows on OmanAI's icon instead, and the item is hidden.
        case icon
    }

    /// How wide the item may be, in points: from its right edge to the notch, as status items fill the menu bar from
    /// the right and one that reaches the notch is hidden behind it or the menu bar's "«". None for an item macOS
    /// hides. Nil when nothing limits it: a screen without a notch, or an item not yet laid out.
    /// - Parameters:
    ///   - itemFrame: the item's window, in screen points.
    ///   - besideNotch: the screen's `auxiliaryTopRightArea`, the menu bar's part right of the notch.
    ///   - isShown: whether macOS shows the item, when that is known. macOS 27 also hides items right of the notch,
    ///     when the items beside it don't all fit.
    public static func room(itemFrame: CGRect, besideNotch: CGRect?, isShown: Bool? = nil) -> CGFloat? {
        guard itemFrame.width > 0 else { return nil }
        if isShown == false { return 0 }
        guard let besideNotch else { return nil }
        return itemFrame.maxX - besideNotch.minX
    }

    /// Where a label goes when the item has `room`: a next call whose name doesn't fit shows its time only, and a
    /// recording that doesn't fit moves to OmanAI's icon, so that it is never hidden. `width` gives how wide the item
    /// is with a label.
    public static func placement(of label: Label, room: CGFloat?, width: (Label) -> CGFloat) -> Placement {
        guard let room else { return .item(label) }
        switch label {
        case .next(let event, let when, true) where width(label) > room:
            return .item(.next(event, when: when, showsTitle: false))
        case .recording where width(label) > room:
            return .icon
        default:
            return .item(label)
        }
    }

    /// The name cut short with "…", at a character, so that it is at most `width` wide.
    static func shortened(_ title: String, to width: CGFloat, measure: (String) -> CGFloat) -> String {
        guard measure(title) > width else { return title }
        var characters = Array(title)
        while !characters.isEmpty {
            characters.removeLast()
            let cut = String(characters).trimmingCharacters(in: .whitespaces) + "…"
            if measure(cut) <= width { return cut }
        }
        return "…"
    }

    /// Today's calls for the item's menu, soonest first. A call going on says "Now", and the first one still to
    /// come says how soon it starts within the hour.
    public static func rows(_ events: [CalendarEvent], now: Date, calendar: Calendar = .current) -> [Row] {
        var saidHowSoon = false
        return today(events, now: now, calendar: calendar).prefix(menuLimit).map { event in
            var detail = MeetingsComingUp.times(event) + " · " + MeetingsComingUp.appName(event)
            switch start(of: event, now: now) {
            case .now:
                detail += " · Now"
            case .inMinutes(let minutes) where !saidHowSoon:
                detail += " · in \(minutes) min"
                saidHowSoon = true
            default:
                saidHowSoon = true
            }
            return Row(
                title: MeetingsComingUp.title(event),
                detail: detail,
                link: event.callLink,
                help: "Join in \(MeetingsComingUp.appName(event))"
            )
        }
    }
}
#endif
