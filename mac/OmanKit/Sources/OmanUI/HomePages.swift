#if os(macOS)
import AppKit
import OmanCore
import SwiftUI

/// The page on show in OmanAI's window, whichever layout holds it, or Write over it.
struct HomePages: View {
    @Bindable var model: HomeViewModel
    let layout: HomeLayout

    var body: some View {
        Group {
            if model.isWriting, let write = model.write {
                WritePage(model: model, write: write, layout: layout)
            } else {
                switch model.page {
                case .home: HomeView(model: model, showsPeriodChips: layout == .tabs)
                case .dictations: HomeDictationsPage(model: model, showsPeriodChips: layout == .tabs)
                case .meetings: MeetingsPage(model: model, layout: layout)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HomePalette.page)
    }
}

/// The Dictation page: four numbers of the stretch's dictating and writing, then every transcript kept, with the
/// menu of how many to keep beside the list's heading and the search at its right.
struct HomeDictationsPage: View {
    @Bindable var model: HomeViewModel
    /// Week, Month and All Time sit beside the title when the toolbar holds the pages' tabs.
    var showsPeriodChips = false

    private var summary: HomeSummary { model.summary }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HomePageTitle(
                    title: HomeViewModel.Page.dictations.title, detail: summary.period.title,
                    period: showsPeriodChips ? $model.period : nil
                )
                .padding(.bottom, 14)
                HomeColumns(spans: [1, 1, 1, 1], columns: 4) {
                    HomeSmallTile.timeSaved(summary)
                    HomeSmallTile.fixes(summary)
                    HomeSmallTile.english(summary)
                    HomeSmallTile.apps(summary)
                }
                HomeTranscripts(model: model, title: "Dictations", isFullPage: true)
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

/// The sidebar of the Sidebar layout: the pages, as a Mac sidebar lists them, then All Meetings, Unfiled and the
/// meetings' folders, with New Folder at the foot. Meetings dragged onto Unfiled or a folder move there, and folders
/// are dragged to put them in order.
struct HomeSidebar: View {
    @Bindable var model: HomeViewModel
    @State private var naming: MeetingNaming?
    /// Where meetings being dragged would drop.
    @State private var target: MeetingShelf?

    var body: some View {
        List(selection: Binding<HomeViewModel.SidebarItem?>(
            get: { model.sidebarItem },
            // A click on the empty part of the list chooses nothing; the page stays.
            set: { item in if let item { model.choose(item) } }
        )) {
            ForEach([HomeViewModel.Page.home, .dictations]) { page in
                Label(page.title, systemImage: page.symbol)
                    .tag(HomeViewModel.SidebarItem.page(page))
            }
            Section("Meetings") {
                Label("All Meetings", systemImage: HomeViewModel.Page.meetings.symbol)
                    .badge(model.meetingCount(.all))
                    .tag(HomeViewModel.SidebarItem.meetings(.all))
                shelf("Unfiled", symbol: "tray", .unfiled)
                ForEach(model.folders) { folder in
                    shelf(folder.name, symbol: "folder", .folder(folder.id))
                        .contextMenu { MeetingFolderMenuItems(model: model, folder: folder, naming: $naming) }
                }
                .onMove { offsets, destination in model.moveFolders(from: offsets, to: destination) }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                naming = .newFolder
            } label: {
                Label("New Folder", systemImage: "plus.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .help("Makes a folder for meetings")
        }
        .meetingNaming($naming, model: model)
    }

    /// Unfiled or a folder, which takes meetings dropped on it.
    private func shelf(_ title: String, symbol: String, _ shelf: MeetingShelf) -> some View {
        Label(title, systemImage: symbol)
            // The whole row takes the drop, not only the name.
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background {
                if target == shelf {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(HomePalette.accentPale)
                        .padding(.horizontal, -6)
                        .padding(.vertical, -3)
                }
            }
            .meetingsDropTarget(shelf, model: model, isTargeted: Binding(
                get: { target == shelf },
                set: { inside in
                    if inside { target = shelf } else if target == shelf { target = nil }
                }
            ))
            .badge(model.meetingCount(shelf))
            .tag(HomeViewModel.SidebarItem.meetings(shelf))
    }
}
#endif
