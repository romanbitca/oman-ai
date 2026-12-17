#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The Home page of OmanAI's window: dictation and meetings side by side for a stretch of time, four numbers from
/// both, the year at a glance, and the newest of both in one list.
struct HomeView: View {
    @Bindable var model: HomeViewModel
    /// Week, Month and All Time sit beside the title when the toolbar holds the pages' tabs, and in the toolbar
    /// otherwise.
    var showsPeriodChips = true
    @State private var metric = HomeSummary.MapMetric.words
    @State private var naming: MeetingNaming?
    var calendar = Calendar.current
    /// For drawing the window as it looks with the pointer on the line, on today's square and on a transcript.
    var showsPointer = false
    /// The step of the line to draw the pointer on; the busiest one when nil.
    var pointedStep: Int?

    private var summary: HomeSummary { model.summary }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HomePageTitle(
                    title: summary.period.pageTitle, detail: model.periodRange,
                    period: showsPeriodChips ? $model.period : nil
                )
                .padding(.bottom, 14)

                HomeColumns(spans: [3, 3]) {
                    HomeDictationCard(
                        summary: summary, calendar: calendar, keys: model.dictationKeys,
                        keysAreHeld: model.dictationKeysAreHeld, openSettings: { model.openSettings() },
                        // The busiest step, so the note has something to say.
                        pointingAt: showsPointer
                            ? pointedStep.map { min($0, summary.steps.count - 1) }
                                ?? summary.steps.indices.max { summary.steps[$0].words < summary.steps[$1].words }
                            : nil
                    )
                    HomeMeetingsCard(
                        summary: summary, calendar: calendar, meetingCalendar: model.meetingsController?.calendar,
                        openCalendarSettings: { model.openMeetingSettings(.names) }
                    )
                }

                HomeColumns(spans: [1, 1, 1, 1], columns: 4) {
                    HomeSmallTile.streak(summary, calendar: calendar)
                    HomeSmallTile.speed(summary)
                    HomeSmallTile.youSpoke(summary)
                    HomeSmallTile.topFolder(summary)
                }
                .padding(.top, HomeMetrics.gap)

                HomeMapCard(
                    summary: summary, metric: $metric, calendar: calendar, metrics: HomeSummary.MapMetric.allCases,
                    isLabelled: true,
                    pointingAt: showsPointer ? summary.map.indices.last.map { .init(week: $0, day: max(summary.map[$0].count - 1, 0)) } : nil
                )
                .padding(.top, HomeMetrics.gap)

                HomeRecent(
                    model: model, naming: $naming,
                    pointingAt: showsPointer ? model.recentAllDays.first?.items.dropFirst().first?.id : nil
                )
                .padding(.top, 22)
            }
            .padding(.horizontal, HomeMetrics.sideMargin)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .frame(maxWidth: HomeMetrics.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(HomePalette.ink)
        .background(HomePalette.page)
        .meetingNaming($naming, model: model)
        .onReceive(NotificationCenter.default.publisher(for: Platform.didBecomeActive)) { _ in
            model.refresh()
        }
        .withoutSystemWritingTools()
    }
}
#endif
