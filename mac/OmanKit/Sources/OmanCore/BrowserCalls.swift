import Foundation

/// What says that an app is in a call, from surest to least sure.
public enum CallEvidence: String, Equatable, Sendable {
    /// A call app, such as Zoom, uses the microphone.
    case app
    /// A browser uses the microphone, and one of its windows shows a meeting.
    case window
    /// A browser uses the microphone, and a Google Meet page that OmanAI's extension runs in has a call open.
    case meetPage
    /// A browser uses the microphone while an event with a call link goes on in the calendar.
    case calendar
    /// A browser has used the microphone for a while, and nothing says what for. It may be a call, so OmanAI offers
    /// to record it, but never records it by itself.
    case microphone

    /// Whether it surely is a call, so that a recording may start by itself.
    public var isSure: Bool { self != .microphone }

    /// How much it says: a window or an app says most.
    var weight: Int {
        switch self {
        case .app, .window: 3
        case .meetPage: 2
        case .calendar: 1
        case .microphone: 0
        }
    }
}

extension DetectedCall {
    /// Whether this word on a call says more than `other`, said of the same call: the same app's sound, from surer
    /// evidence, or the same app with a name where it had none.
    public func saysMore(than other: DetectedCall) -> Bool {
        guard soundSources == other.soundSources, self != other else { return false }
        if evidence.weight != other.evidence.weight { return evidence.weight > other.evidence.weight }
        return app == other.app && other.title == nil && title != nil
    }
}

/// What else tells which call a browser is in, when none of its windows says.
public struct BrowserCallClues: Equatable, Sendable {
    /// The codes of the Google Meet calls whose pages OmanAI's extension heard from in the last few seconds.
    public var meetCodes: [String]
    /// The calendar's events, of which those with a call link around now count.
    public var events: [CalendarEvent]

    public init(meetCodes: [String] = [], events: [CalendarEvent] = []) {
        self.meetCodes = meetCodes
        self.events = events
    }
}

/// Which call a browser that uses the microphone is in when none of its windows shows a meeting, as when the browser
/// names its windows after itself or they are on another desktop.
public enum BrowserCalls {
    /// How long a browser uses the microphone, with nothing that says what for, before OmanAI asks if it's a call.
    public static let listeningLeast: TimeInterval = 15
    /// An event's call counts from this long before the event starts.
    public static let earlyJoin: TimeInterval = 5 * 60

    /// The call: a Meet call whose page OmanAI's extension runs in, named after its calendar event; else the event
    /// with a call link going on now; else, once the browser has listened for `listeningLeast`, a call in the browser
    /// that nothing names. Nil before then.
    /// - Parameters:
    ///   - browser: The browser, for a call nothing names.
    ///   - listeningFor: How long the browser has used the microphone without a break.
    public static func call(
        in browser: MeetingApp,
        soundSources: [String],
        listeningFor: TimeInterval,
        now: Date,
        clues: BrowserCallClues
    ) -> DetectedCall? {
        let events = clues.events.filter { event in
            event.callApp != nil && event.start.addingTimeInterval(-earlyJoin) <= now && event.end > now
        }
        if !clues.meetCodes.isEmpty {
            let coded = clues.meetCodes.lazy.compactMap { code in
                events.first { $0.callLink.flatMap(CallLinks.meetCode(of:)) == code }
            }.first
            // A Meet call with a code no event has may still be the Meet event on now, joined from another link.
            let event = coded ?? soonest(events.filter { $0.callApp == .meet }, now: now)
            return DetectedCall(
                app: .meet, title: event.flatMap(title(of:)), soundSources: soundSources, evidence: .meetPage
            )
        }
        if let event = soonest(events, now: now), let app = event.callApp {
            return DetectedCall(app: app, title: title(of: event), soundSources: soundSources, evidence: .calendar)
        }
        guard listeningFor >= listeningLeast else { return nil }
        return DetectedCall(app: browser, title: nil, soundSources: soundSources, evidence: .microphone)
    }

    /// The event that started last, or starts soonest: the one a call joined now is most likely for.
    private static func soonest(_ events: [CalendarEvent], now: Date) -> CalendarEvent? {
        events.min { first, second in
            let firstGap = abs(first.start.timeIntervalSince(now))
            let secondGap = abs(second.start.timeIntervalSince(now))
            return firstGap == secondGap ? first.title < second.title : firstGap < secondGap
        }
    }

    private static func title(of event: CalendarEvent) -> String? {
        let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }
}
