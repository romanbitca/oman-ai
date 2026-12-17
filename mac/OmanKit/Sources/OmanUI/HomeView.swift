#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import OmanCore
import SwiftUI

/// The Home page of OmanAI's window: what it did for the person in a stretch of time, the year at a glance, and
/// their recent dictations.
struct HomeView: View {
    @Bindable var model: HomeViewModel
    /// Week, Month and All Time sit beside the title when the toolbar holds the pages' tabs, and in the toolbar
    /// otherwise.
    var showsPeriodChips = true
    @State private var metric = HomeSummary.MapMetric.words
    var calendar = Calendar.current
    /// For drawing the window as it looks with the pointer on the line, on today's square and on a transcript.
    var showsPointer = false
    /// The step of the line to draw the pointer on; the busiest one when nil.
    var pointedStep: Int?

    private var summary: HomeSummary { model.summary }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text(summary.period.title)
                        .font(.system(size: 26, weight: .bold))
                        .tracking(-0.4)
                        .contentTransition(.opacity)
                    Spacer(minLength: 8)
                    if showsPeriodChips {
                        HomeChips(values: HomeSummary.Period.allCases, selection: $model.period) { $0.chipTitle }
                    } else if let range = model.periodRange {
                        Text(range)
                            .font(.system(size: 14))
                            .foregroundStyle(HomePalette.soft)
                            .contentTransition(.opacity)
                    }
                }
                .padding(.bottom, 14)

                HomeColumns(spans: [4, 2]) {
                    HomeHeroTile(
                        summary: summary, calendar: calendar,
                        dictationKeys: model.dictationKeys, proofreadKeys: model.proofreadKeys,
                        // The busiest step, so the note has something to say.
                        pointingAt: showsPointer
                            ? pointedStep.map { min($0, summary.steps.count - 1) }
                                ?? summary.steps.indices.max { summary.steps[$0].words < summary.steps[$1].words }
                            : nil
                    )
                    VStack(spacing: HomeMetrics.gap) {
                        ForEach(Array(summary.smallTiles.enumerated()), id: \.offset) { _, tile in
                            switch tile {
                            case .streak: HomeStreakTile(streak: summary.streak, calendar: calendar)
                            case .speed: HomeSpeedTile(summary: summary, period: summary.period)
                            case .dictateTip: HomeDictateTipTile(keys: model.dictationKeys)
                            }
                        }
                    }
                }

                let wide = summary.wideTiles
                HomeColumns(spans: Array(repeating: 6 / max(wide.count, 1), count: wide.count)) {
                    ForEach(Array(wide.enumerated()), id: \.offset) { _, tile in
                        switch tile {
                        case .timeSaved: HomeTimeSavedTile(summary: summary)
                        case .fixes: HomeFixesTile(fixes: summary.fixes, period: summary.period)
                        case .english: HomeEnglishTile(summary: summary)
                        case .apps: HomeAppsTile(summary: summary) { model.appURL(named: $0) }
                        case .englishInvite: HomeEnglishInviteTile(keys: model.proofreadKeys, isAlone: wide.count == 1)
                        }
                    }
                }
                .padding(.top, HomeMetrics.gap)

                HomeMapCard(
                    summary: summary, metric: $metric, calendar: calendar,
                    pointingAt: showsPointer ? summary.map.indices.last.map { .init(week: $0, day: max(summary.map[$0].count - 1, 0)) } : nil
                )
                .padding(.top, HomeMetrics.gap)

                HomeTranscripts(
                    model: model, title: "Recent Dictations",
                    pointingAt: showsPointer ? model.transcripts.dropFirst().first?.id : nil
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
        .onReceive(NotificationCenter.default.publisher(for: Platform.didBecomeActive)) { _ in
            model.refresh()
        }
        .withoutSystemWritingTools()
    }
}
