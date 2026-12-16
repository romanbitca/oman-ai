#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// Coming Up over All Meetings, board 3: the next calls in the person's Google Calendar, by day. Clicking one joins
/// its call in the browser or its app.
struct MeetingsComingUp: View {
    let calendar: MeetingCalendarController
    @State private var hovered: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let events = calendar.comingUp(at: context.date)
            if !events.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Label("Coming Up", systemImage: "calendar")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(HomePalette.dim)
                        Spacer(minLength: 8)
                        Text("From Calendar")
                            .font(.system(size: 13))
                            .foregroundStyle(HomePalette.soft)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 2)
                    ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                        let sameDay = index > 0 && Calendar.current.isDate(event.start, inSameDayAs: events[index - 1].start)
                        row(event, day: sameDay ? nil : MeetingsComingUp.day(event.start, now: context.date),
                            relative: index == 0 ? MeetingsComingUp.relative(event, now: context.date) : nil,
                            showsLine: index > 0 && hovered != event.id && hovered != events[index - 1].id,
                            isToday: Calendar.current.isDate(event.start, inSameDayAs: context.date))
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 6)
                .meetingSheet()
            }
        }
    }

    private func row(_ event: CalendarEvent, day: String?, relative: String?, showsLine: Bool, isToday: Bool) -> some View {
        let isHovered = hovered == event.id
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(day ?? "")
                .font(.system(size: 13.5, weight: isToday ? .semibold : .regular))
                .foregroundStyle(isToday ? HomePalette.ink : HomePalette.dim)
                .frame(width: 96, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(HomePalette.accent)
                    .frame(width: 3, height: 16)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                Text(MeetingsComingUp.times(event))
                    .font(.system(size: MeetingsComingUp.timesFontSize))
                    .monospacedDigit()
                    .foregroundStyle(HomePalette.dim)
                    .frame(width: MeetingsComingUp.currentTimesWidth(), alignment: .leading)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(MeetingsComingUp.title(event))
                        .fontWeight(.semibold)
                        .layoutPriority(1)
                    Text(" · " + MeetingsComingUp.appName(event))
                        .foregroundStyle(HomePalette.dim)
                }
                .font(.system(size: 14))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let relative {
                    Text(relative)
                        .font(.system(size: 13.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(HomePalette.accent)
                }
            }
            .overlay(alignment: .top) {
                if showsLine {
                    Rectangle().fill(HomePalette.line).frame(height: 1).offset(y: -8)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isHovered ? HomePalette.hover : .clear)
        }
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hovered = event.id } else if hovered == event.id { hovered = nil }
        }
        .onTapGesture { join(event) }
        .help("Join in \(MeetingsComingUp.appName(event))")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { join(event) }
    }

    private func join(_ event: CalendarEvent) {
        guard let link = event.callLink else { return }
        NSWorkspace.shared.open(link)
    }

    /// "Today", "Tomorrow", else "Mon 21 Dec".
    static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    /// "16:00 – 16:30".
    nonisolated static func times(_ event: CalendarEvent) -> String {
        event.start.formatted(date: .omitted, time: .shortened) + " – " + event.end.formatted(date: .omitted, time: .shortened)
    }

    static let timesFontSize: CGFloat = 13.5
    @MainActor private static var timesWidths: [String: CGFloat] = [:]

    /// Wide enough for any two times of a day on this Mac's clock, so that the names line up.
    @MainActor static func currentTimesWidth() -> CGFloat {
        let locale = Locale.current
        let key = "\(locale.identifier) \(locale.hourCycle)"
        if let width = timesWidths[key] { return width }
        let width = timesWidth(locale: locale)
        timesWidths[key] = width
        return width
    }

    static func timesWidth(locale: Locale) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: timesFontSize, weight: .regular)
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: .gmt)
        // Each hour of a day at :58 takes in the widest hours and both halves of a 12-hour clock.
        let widest = (0..<24).map { hour in
            let time = Date(timeIntervalSinceReferenceDate: Double(hour * 3600 + 58 * 60)).formatted(style)
            return NSAttributedString(string: time, attributes: [.font: font]).size().width
        }.max() ?? 0
        let dash = NSAttributedString(string: " – ", attributes: [.font: font]).size().width
        return (widest * 2 + dash + 2).rounded(.up)
    }

    /// "in 28 min" for the next call within the hour, "Now" for one going on.
    static func relative(_ event: CalendarEvent, now: Date) -> String? {
        if event.start <= now { return "Now" }
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        return minutes <= 60 ? "in \(minutes) min" : nil
    }

    nonisolated static func title(_ event: CalendarEvent) -> String {
        event.title.isEmpty ? "No title" : event.title
    }

    nonisolated static func appName(_ event: CalendarEvent) -> String {
        event.callApp?.name ?? "Video call"
    }
}

/// Who was invited, from the meeting's calendar event, under its name.
struct MeetingPeopleLine: View {
    let model: HomeViewModel
    let meetingID: UUID
    @State private var people: [CalendarPerson] = []

    /// More than this many show as "and 4 more".
    private static let shown = 6

    var body: some View {
        let calendar = model.meetingsController?.calendar
        // A stack, not a Group, so that the task runs while there is no one to show yet.
        VStack(alignment: .leading, spacing: 0) {
            if !people.isEmpty {
                Label {
                    Text(Self.text(people))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "person.2")
                }
                .font(.system(size: 13.5))
                .foregroundStyle(HomePalette.dim)
                .help(people.map { $0.name == nil ? $0.email : "\($0.displayName) <\($0.email)>" }.joined(separator: "\n"))
                // Closer to the heading over it than the heading's own gap.
                .padding(.top, -8)
                .padding(.bottom, 18)
                .accessibilityLabel("Invited: \(CalendarPerson.list(people))")
            }
        }
        .task(id: "\(meetingID)-\(calendar?.peopleChanges ?? 0)") {
            people = calendar?.people(ofMeeting: meetingID) ?? []
        }
    }

    /// "Dana Lee, Sam Park and sam@example.com", or the first few "and 4 more".
    static func text(_ people: [CalendarPerson]) -> String {
        guard people.count > shown else { return CalendarPerson.list(people) }
        let names = people.prefix(shown - 1).map(\.displayName).joined(separator: ", ")
        return "\(names) and \(people.count - shown + 1) more"
    }
}
#endif
