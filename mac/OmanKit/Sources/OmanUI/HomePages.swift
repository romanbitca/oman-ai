#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The page on show in OmanAI's window, whichever layout holds it.
struct HomePages: View {
    @Bindable var model: HomeViewModel
    let layout: HomeLayout

    var body: some View {
        Group {
            switch model.page {
            case .home: HomeView(model: model, showsPeriodChips: layout == .tabs)
            case .dictations: HomeDictationsPage(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HomePalette.page)
    }
}

/// Every transcript kept, with the search and the menu of how many to keep beside the page's title.
struct HomeDictationsPage: View {
    @Bindable var model: HomeViewModel

    var body: some View {
        ScrollView {
            HomeTranscripts(model: model, title: "Dictations", isFullPage: true)
                .padding(.horizontal, HomeMetrics.sideMargin)
                .padding(.top, 6)
                .padding(.bottom, 24)
                .frame(maxWidth: HomeMetrics.maxContentWidth)
                .frame(maxWidth: .infinity)
        }
        .foregroundStyle(HomePalette.ink)
        .background(HomePalette.page)
        .onReceive(NotificationCenter.default.publisher(for: Platform.didBecomeActive)) { _ in
            model.reload()
        }
        .withoutSystemWritingTools()
    }
}

/// The sidebar of the Sidebar layout: the pages, as a Mac sidebar lists them.
struct HomeSidebar: View {
    @Bindable var model: HomeViewModel

    var body: some View {
        List(selection: Binding<HomeViewModel.Page?>(
            get: { model.page },
            // A click on the empty part of the list chooses nothing; the page stays.
            set: { page in if let page { model.page = page } }
        )) {
            ForEach(HomeViewModel.Page.allCases) { page in
                Label(page.title, systemImage: page.symbol).tag(page as HomeViewModel.Page?)
            }
        }
        .listStyle(.sidebar)
    }
}
#endif
