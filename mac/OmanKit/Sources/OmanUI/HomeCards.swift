#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

// MARK: The two cards

/// One of Home's two cards on the Mac: what it is about, a large figure, the stretch drawn step by step, and under a
/// hairline, what to do next.
struct HomeCard<Content: View, Footer: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    static var footerHeight: CGFloat { 44 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HomeMetrics.tileRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            Rectangle().fill(HomePalette.line).frame(height: 1)
            HStack(spacing: 0) { footer }
                .font(.system(size: 13.5))
                .lineLimit(1)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, minHeight: Self.footerHeight, maxHeight: Self.footerHeight, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(HomePalette.card)
        .clipShape(shape)
        .overlay { shape.strokeBorder(HomePalette.edge, lineWidth: 1) }
        .shadow(color: HomePalette.shadow, radius: 10, x: 0, y: 6)
    }
}

/// A card's large figure: numbers in bold with their units small beside them, as "5 h 44 min".
struct HomeCardFigure: View {
    let parts: [(value: String, unit: String)]
    var isQuiet = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                Text(part.value)
                    .font(.system(size: 46, weight: .bold))
                    .tracking(-1.4)
                    .foregroundStyle(isQuiet ? HomePalette.soft : HomePalette.ink)
                    .contentTransition(.numericText())
                    .padding(.leading, index > 0 ? 10 : 0)
                if !part.unit.isEmpty {
                    Text(part.unit)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(HomePalette.dim)
                        .padding(.leading, 5)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(height: 54, alignment: .bottomLeading)
    }
}

/// What a card is about, over its figure.
private struct HomeCardLabel<Icon: View>: View {
    let title: String
    @ViewBuilder var icon: Icon

    var body: some View {
        HStack(spacing: 6) {
            icon
            Text(title).font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(HomePalette.dim)
    }
}

/// What was dictated in the stretch: the words, how many dictations and fixes, the line of the stretch's words,
/// and the key that dictates.
struct HomeDictationCard: View {
    let summary: HomeSummary
    let calendar: Calendar
    let keys: String?
    let keysAreHeld: Bool
    let openSettings: () -> Void
    /// A step to draw as if the pointer were on it.
    var pointingAt: Int?

    var body: some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 0) {
                HomeCardLabel(title: "Dictation") {
                    DictationWave(amplitude: 1)
                        .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .frame(width: 15, height: 15)
                }
                HomeCardFigure(
                    parts: [(summary.words.formatted(), summary.words == 1 ? "word" : "words")],
                    isQuiet: summary.words == 0
                )
                .padding(.top, 2)
                Text(HomeFormat.dictationDetail(summary))
                    .font(.system(size: 14))
                    .foregroundStyle(HomePalette.dim)
                    .lineLimit(1)
                    .padding(.top, 1)
            }
            .accessibilityElement(children: .combine)
            HomeVoice(
                values: summary.steps.map(\.words), nowIndex: summary.todayStep,
                labels: HomeFormat.lineLabels(summary, calendar: calendar), reachesEdges: false,
                pointingAt: pointingAt
            ) { HomeFormat.lineStep(summary, at: $0, calendar: calendar, countsFixes: false) }
            .padding(.top, 6)
        } footer: {
            if let keys {
                HStack(spacing: 9) {
                    HomeKeycap(keys: keys)
                    Text(keysAreHeld ? "Hold to dictate into any app" : "Press to dictate into any app, and again to stop")
                        .foregroundStyle(HomePalette.dim)
                }
                .accessibilityElement(children: .combine)
            } else {
                Button(action: openSettings) {
                    Text("Choose a key to dictate with in Settings")
                        .foregroundStyle(HomePalette.accent)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A key as a keyboard draws it: its name in a small rounded box.
struct HomeKeycap: View {
    let keys: String

    var body: some View {
        Text(keys)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(HomePalette.ink)
            .padding(.horizontal, 7)
            .frame(minWidth: 26, minHeight: 22)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(HomePalette.card)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(HomePalette.track, lineWidth: 1)
            }
            .fixedSize()
    }
}

/// The meetings of the stretch: their time, how many, a bar for each step, and the next call in the calendar.
struct HomeMeetingsCard: View {
    let summary: HomeSummary
    let calendar: Calendar
    /// Google Calendar, in builds that read it.
    let meetingCalendar: MeetingCalendarController?
    let openCalendarSettings: () -> Void
    /// A step to draw as if the pointer were on it.
    var pointingAt: Int?

    var body: some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 0) {
                HomeCardLabel(title: "Meetings") {
                    Image(systemName: HomeViewModel.Page.meetings.symbol).font(.system(size: 12, weight: .bold))
                }
                HomeCardFigure(
                    parts: HomeFormat.durationParts(summary.meetings.seconds), isQuiet: summary.meetings.count == 0
                )
                .padding(.top, 2)
                Text(HomeFormat.meetingsDetail(summary))
                    .font(.system(size: 14))
                    .foregroundStyle(HomePalette.dim)
                    .lineLimit(1)
                    .padding(.top, 1)
            }
            .accessibilityElement(children: .combine)
            HomeMeetingBars(summary: summary, calendar: calendar, pointingAt: pointingAt)
                .padding(.top, 6)
        } footer: {
            HomeNextCall(calendar: meetingCalendar, openSettings: openCalendarSettings)
        }
    }
}

/// A bar for each step of the stretch, as tall as its time in meetings: today's in the accent, the others lighter,
/// and the days still to come a short line. Pointing at a bar says what it held.
struct HomeMeetingBars: View {
    let summary: HomeSummary
    let calendar: Calendar
    @State private var hovered: Int?

    private static let top: CGFloat = 13
    private static let tipGap: CGFloat = 10
    private static let tipEdge: CGFloat = 8

    init(summary: HomeSummary, calendar: Calendar, pointingAt: Int? = nil) {
        self.summary = summary
        self.calendar = calendar
        _hovered = State(initialValue: pointingAt)
    }

    var body: some View {
        let steps = summary.steps
        let peak = max(steps.map(\.meetingSeconds).max() ?? 0, 1)
        let labels = HomeFormat.lineLabels(summary, calendar: calendar)
        GeometryReader { proxy in
            let width = proxy.size.width
            let step = width / CGFloat(max(steps.count, 1))
            let barWidth = min(26, max(step * 0.58, 2))
            let base = HomeVoice.lineHeight
            ZStack(alignment: .topLeading) {
                Group {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: base))
                        path.addLine(to: CGPoint(x: width, y: base))
                    }
                    .stroke(HomePalette.line, lineWidth: 1)

                    ForEach(Array(steps.enumerated()), id: \.offset) { index, item in
                        let x = step * (CGFloat(index) + 0.5)
                        let isNow = index == summary.todayStep
                        if item.meetingSeconds > 0, !HomeFormat.isToCome(summary, at: index) {
                            let height = max((base - Self.top) * CGFloat(item.meetingSeconds / peak), 4)
                            RoundedRectangle(cornerRadius: min(6, barWidth / 3), style: .continuous)
                                .fill(isNow || hovered == index ? HomePalette.accent : HomePalette.accentSoft)
                                .frame(width: barWidth, height: height)
                                .position(x: x, y: base - height / 2 - 1)
                        } else {
                            // A day with no meeting, or one still to come.
                            Capsule()
                                .fill(HomePalette.off)
                                .frame(width: barWidth, height: 3)
                                .position(x: x, y: base - 2.5)
                        }
                    }

                    ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                        let x = step * (CGFloat(label.step) + 0.5)
                        Group {
                            if label.isNow {
                                Text(label.text).fontWeight(.bold).foregroundStyle(HomePalette.ink)
                            } else {
                                Text(label.text).foregroundStyle(HomePalette.soft)
                            }
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .fixedSize()
                        // Kept inside the card at its two ends.
                        .position(
                            x: min(max(x, label.text.count > 4 ? 52 : 38), width - (label.text.count > 4 ? 52 : 38)),
                            y: HomeVoice.height - 18
                        )
                    }
                }
                .accessibilityHidden(true)

                if let hovered, steps.indices.contains(hovered) {
                    let x = step * (CGFloat(hovered) + 0.5)
                    let height = steps[hovered].meetingSeconds > 0
                        ? max((base - Self.top) * CGFloat(steps[hovered].meetingSeconds / peak), 4) : 3
                    let said = HomeFormat.meetingStep(summary, at: hovered, calendar: calendar)
                    HomeTip(title: said.when, text: said.what)
                        // Beside the bar where there is room, else on its other side, and never past the card.
                        .alignmentGuide(.leading) { size in
                            var left = x + barWidth / 2 + Self.tipGap
                            if left + size.width > width - Self.tipEdge { left = x - barWidth / 2 - Self.tipGap - size.width }
                            return -min(max(left, Self.tipEdge), max(width - Self.tipEdge - size.width, Self.tipEdge))
                        }
                        .alignmentGuide(.top) { size in -max(base - height - size.height / 2, 0) }
                        .allowsHitTesting(false)
                }

                Color.clear
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case let .active(location):
                            guard !steps.isEmpty, width > 0 else { return }
                            hovered = min(max(Int(location.x / step), 0), steps.count - 1)
                        case .ended:
                            hovered = nil
                        }
                    }
            }
        }
        .frame(height: HomeVoice.height)
    }
}

/// The next call in Google Calendar, with its times and app and how soon it starts; a click joins it. Before the
/// calendar is connected, a way to connect it.
struct HomeNextCall: View {
    let calendar: MeetingCalendarController?
    let openSettings: () -> Void

    var body: some View {
        Group {
            if let calendar, calendar.isSignedIn {
                TimelineView(.everyMinute) { context in
                    if let event = calendar.comingUp(at: context.date, limit: 1).first {
                        call(event, now: context.date)
                    } else {
                        Label(calendar.hasReadUpcoming ? "No calls coming up this week" : "Reading your calendar…", systemImage: "calendar")
                            .foregroundStyle(HomePalette.soft)
                    }
                }
                .task { await calendar.followComingUp() }
            } else if calendar != nil {
                Button(action: openSettings) {
                    Label("Connect Google Calendar to see your next call", systemImage: "calendar")
                        .foregroundStyle(HomePalette.accent)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Opens Settings, Meetings")
            } else {
                Text("Press Record when a call starts").foregroundStyle(HomePalette.soft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func call(_ event: CalendarEvent, now: Date) -> some View {
        let times = MeetingsComingUp.times(event)
        // Where the line is too narrow, the app goes first, then the times, then the name is cut short.
        return ViewThatFits(in: .horizontal) {
            line(event, detail: times + " · " + MeetingsComingUp.appName(event), now: now)
            line(event, detail: times, now: now)
            line(event, detail: nil, now: now)
        }
        .contentShape(Rectangle())
        .onTapGesture { join(event) }
        .help(event.callLink == nil ? MeetingsComingUp.title(event) : "Join in \(MeetingsComingUp.appName(event))")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { join(event) }
    }

    private func line(_ event: CalendarEvent, detail: String?, now: Date) -> some View {
        let relative = MeetingsComingUp.relative(event, now: now)
        return HStack(spacing: 8) {
            Image(systemName: "calendar").foregroundStyle(HomePalette.dim)
            Text(MeetingsComingUp.title(event))
                .fontWeight(.semibold)
                .foregroundStyle(HomePalette.ink)
            if let detail {
                Text(detail).foregroundStyle(HomePalette.dim).monospacedDigit()
            }
            Spacer(minLength: 8)
            Text(relative ?? MeetingsComingUp.day(event.start, now: now))
                .fontWeight(relative == nil ? .regular : .semibold)
                .foregroundStyle(relative == nil ? HomePalette.dim : HomePalette.accent)
                .monospacedDigit()
                .fixedSize()
        }
        .lineLimit(1)
    }

    private func join(_ event: CalendarEvent) {
        guard let link = event.callLink else { return }
        NSWorkspace.shared.open(link)
    }
}

// MARK: Small tiles

/// A tile of a row of four: what it is about, a figure with its unit, and a note under it. Where the window is narrow,
/// the unit and the note take the shorter forms given after the longest, and the unit goes last.
struct HomeSmallTile: View {
    let symbol: String
    let title: String
    let value: String
    /// Longest first.
    var units: [String] = []
    /// Longest first.
    let notes: [String]
    /// A dash for nothing yet, drawn quieter.
    var isQuiet = false
    var help: String?

    var body: some View {
        HomeTile(height: HomeMetrics.smallTileHeight) {
            VStack(alignment: .leading, spacing: 0) {
                HomeLabel(symbol: symbol, title: title)
                ViewThatFits(in: .horizontal) {
                    ForEach(units, id: \.self) { unit in figure(unit) }
                    figure(nil)
                }
                .padding(.top, 7)
                ViewThatFits(in: .horizontal) {
                    ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                        Text(note).lineLimit(1)
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(HomePalette.dim)
                .padding(.top, 5)
            }
            .help(help ?? "")
            .accessibilityElement(children: .combine)
        }
    }

    private func figure(_ unit: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value)
                .font(.system(size: 30, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(isQuiet ? HomePalette.soft : HomePalette.ink)
                .contentTransition(.numericText())
                .lineLimit(1)
            if let unit {
                Text(unit)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(HomePalette.dim)
                    .lineLimit(1)
            }
        }
    }
}

extension HomeSmallTile {
    /// Days in a row of dictating or writing.
    static func streak(_ summary: HomeSummary, calendar: Calendar) -> HomeSmallTile {
        let days = summary.streak.days
        return HomeSmallTile(
            symbol: "flame", title: "Streak", value: days.formatted(), units: [HomeFormat.days(days)],
            notes: HomeFormat.streakNotes(summary.streak, calendar: calendar), isQuiet: days == 0,
            help: "Days in a row on which you dictated or wrote with OmanAI."
        )
    }

    static func speed(_ summary: HomeSummary) -> HomeSmallTile {
        HomeSmallTile(
            symbol: "bolt", title: "Speed", value: summary.speed?.formatted() ?? "–",
            units: ["words a minute", "a minute"], notes: HomeFormat.speedNotes(summary), isQuiet: summary.speed == nil,
            help: "Against typing at \(Int(HomeSummary.typingSpeed)) words a minute, the usual figure for an adult."
        )
    }

    static func youSpoke(_ summary: HomeSummary) -> HomeSmallTile {
        let share = summary.meetings.yourShare
        return HomeSmallTile(
            symbol: "person", title: "You Spoke", value: share.map(HomeFormat.percent) ?? "–",
            units: ["of the time"], notes: HomeFormat.youSpokeNotes(summary), isQuiet: share == nil,
            help: "How much of the talk in your meetings was yours, from their transcripts."
        )
    }

    static func topFolder(_ summary: HomeSummary) -> HomeSmallTile {
        let top = summary.meetings.topFolder
        return HomeSmallTile(
            symbol: "folder", title: "Top Folder", value: top?.name ?? "–",
            notes: HomeFormat.topFolderNotes(summary), isQuiet: top == nil,
            help: "The folder whose meetings took the most time."
        )
    }

    static func timeSaved(_ summary: HomeSummary) -> HomeSmallTile {
        let saved = HomeFormat.saved(minutes: summary.minutesSaved)
        return HomeSmallTile(
            symbol: "clock", title: "Time Saved", value: saved.value, units: [saved.unit],
            notes: summary.words > 0
                ? ["Compared with typing it", "Against typing"]
                : [HomeFormat.nothing("Nothing dictated", in: summary.period), "Nothing yet"],
            isQuiet: summary.minutesSaved == 0,
            help: "Typing is taken as \(Int(HomeSummary.typingSpeed)) words a minute, the usual figure for an adult."
        )
    }

    static func fixes(_ summary: HomeSummary) -> HomeSmallTile {
        let fixes = summary.fixes
        return HomeSmallTile(
            symbol: "checkmark", title: "Fixes", value: fixes.total.formatted(),
            notes: [HomeFormat.fixesDetail(fixes, period: summary.period)], isQuiet: fixes.total == 0,
            help: "Texts OmanAI wrote that you put back into an app with Replace or Insert."
        )
    }

    static func english(_ summary: HomeSummary) -> HomeSmallTile {
        let average = summary.english?.average
        return HomeSmallTile(
            symbol: "text.badge.checkmark", title: "Your English", value: average.map(HomeFormat.corrections) ?? "–",
            units: average == nil ? [] : ["per proofread"], notes: HomeFormat.englishNotes(summary), isQuiet: average == nil,
            help: "How many places a proofread changed, on average. Fewer is better. Only the number is kept, never the words."
        )
    }

    static func apps(_ summary: HomeSummary) -> HomeSmallTile {
        let top = summary.apps.first
        return HomeSmallTile(
            symbol: "square.grid.2x2", title: summary.hero == .fixes ? "Where You Fix" : "Where You Dictate",
            value: top?.name ?? "–", notes: HomeFormat.appNotes(summary), isQuiet: top == nil
        )
    }
}

// MARK: Titles

/// A page's title with what it covers beside it, and in the Tabs layout, Week, Month and All Time at the right.
struct HomePageTitle: View {
    let title: String
    let detail: String?
    /// The stretch, where the page chooses it beside its title.
    var period: Binding<HomeSummary.Period>?

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title)
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.4)
                    .contentTransition(.opacity)
                if let detail {
                    Text(detail)
                        .font(.system(size: 15))
                        .foregroundStyle(HomePalette.soft)
                        .contentTransition(.opacity)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if let period {
                HomeChips(values: HomeSummary.Period.allCases, selection: period) { $0.chipTitle }
            }
        }
    }
}
#endif
