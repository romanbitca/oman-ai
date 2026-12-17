#if os(macOS)
import AppKit
import Observation
import OmanCore
import os
import SwiftUI

/// OmanAI's own window, opened from the menu bar icon's menu or by opening OmanAI again. Its pages, Home,
/// Dictation and Meetings, are listed in a sidebar or as tabs in the toolbar, as chosen in Settings, and the toolbar
/// opens Write, records a meeting and opens Settings. Search is in the Dictation and Meetings pages, over what they
/// list.
@MainActor
public final class HomeWindowController: NSWindowController, NSToolbarDelegate, NSWindowDelegate {
    private let model: HomeViewModel
    private var layout: HomeLayout

    static let settingsItem = NSToolbarItem.Identifier("OmanHomeSettings")
    static let periodItem = NSToolbarItem.Identifier("OmanHomePeriod")
    static let pagesItem = NSToolbarItem.Identifier("OmanHomePages")
    static let recordItem = NSToolbarItem.Identifier("OmanHomeRecord")
    static let writeItem = NSToolbarItem.Identifier("OmanHomeWrite")

    static let sidebarWidth: CGFloat = 200

    public init(model: HomeViewModel) {
        self.model = model
        layout = model.layout
        let window = NSWindow(
            contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
        )
        window.title = "OmanAI"
        window.titleVisibility = .hidden
        // The bar above the page is the page's own colour, so the window reads as one sheet.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = HomePalette.pageNSColor
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        install(layout)
        let visible = NSScreen.main?.visibleFrame.height ?? HomeMetrics.windowSize.height
        window.setContentSize(NSSize(
            width: HomeMetrics.windowSize.width + extraWidth(for: layout),
            height: min(HomeMetrics.windowSize.height, visible - 80)
        ))
        placeSidebar()
        window.center()

        NotificationCenter.default.addObserver(
            self, selector: #selector(preferencesChanged), name: PreferencesStore.didChange, object: nil
        )
        watchModel()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        // Never made from a nib.
        fatalError("init(coder:) is not used")
    }

    // MARK: Layout

    /// The width the sidebar adds to the window.
    private func extraWidth(for layout: HomeLayout) -> CGFloat {
        layout == .sidebar ? Self.sidebarWidth : 0
    }

    /// Gives the sidebar the width the window grew by. Left alone, the split view gives it its minimum and the
    /// page its rest, so the page would be wider than in the Tabs layout.
    private func placeSidebar() {
        guard layout == .sidebar, let split = window?.contentViewController as? NSSplitViewController else { return }
        split.splitView.layoutSubtreeIfNeeded()
        split.splitView.setPosition(Self.sidebarWidth, ofDividerAt: 0)
    }

    /// Puts the pages in the window as `layout` lays them out, with its toolbar.
    private func install(_ layout: HomeLayout) {
        guard let window else { return }
        let pages = NSHostingController(rootView: HomePages(model: model, layout: layout))
        // The window keeps the size it is given; the pages fit themselves to it.
        pages.sizingOptions = []
        switch layout {
        case .sidebar:
            let sidebarHost = NSHostingController(rootView: HomeSidebar(model: model))
            sidebarHost.sizingOptions = []
            let sidebar = NSSplitViewItem(sidebarWithViewController: sidebarHost)
            sidebar.minimumThickness = 170
            sidebar.maximumThickness = 280
            sidebar.canCollapse = true
            let content = NSSplitViewItem(viewController: pages)
            content.minimumThickness = HomeMetrics.minWindowSize.width
            let split = NSSplitViewController()
            split.addSplitViewItem(sidebar)
            split.addSplitViewItem(content)
            // The sidebar runs to the top of the window, under the traffic lights.
            window.styleMask.insert(.fullSizeContentView)
            window.contentViewController = split
        case .tabs:
            window.styleMask.remove(.fullSizeContentView)
            window.contentViewController = pages
        }
        window.contentMinSize = NSSize(
            width: HomeMetrics.minWindowSize.width + extraWidth(for: layout), height: HomeMetrics.minWindowSize.height
        )

        let toolbar = NSToolbar(identifier: "OmanHome.\(layout.rawValue)")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.centeredItemIdentifiers = [layout == .sidebar ? Self.periodItem : Self.pagesItem]
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        updateToolbar()
    }

    /// Switches to the layout chosen in Settings, if it changed. The page area keeps its width: the window grows or
    /// shrinks by the sidebar, within the screen.
    private func followChosenLayout() {
        let chosen = model.layout
        guard chosen != layout, let window else { return }
        let frame = window.frame
        let change = extraWidth(for: chosen) - extraWidth(for: layout)
        layout = chosen
        install(chosen)
        var target = frame
        target.size.width = max(frame.width + change, window.contentMinSize.width)
        if let visible = window.screen?.visibleFrame {
            target.size.width = min(target.width, visible.width)
            target.origin.x = min(max(target.minX, visible.minX), visible.maxX - target.width)
        }
        window.setFrame(target, display: true)
        placeSidebar()
        restFocus()
    }

    /// A layout chosen in Settings switches an open window at once. Any other change leaves the layout as it is.
    @objc private func preferencesChanged() {
        model.readWindowPreferences()
        followChosenLayout()
    }

    // MARK: Toolbar

    private static let periodTitles = HomeSummary.Period.allCases.map(\.chipTitle)

    public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        // Record is there in builds that record meetings.
        let buttons = [Self.writeItem] + (model.meetingsController == nil ? [] : [Self.recordItem]) + [Self.settingsItem]
        let end: [NSToolbarItem.Identifier]
        if #available(macOS 26.0, *) {
            // A space makes each button its own piece of glass: without it, AppKit puts buttons side by side on one.
            end = Array(buttons.map { [$0] }.joined(separator: [NSToolbarItem.Identifier.space]))
        } else {
            end = buttons
        }
        switch layout {
        case .sidebar:
            return [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, Self.periodItem, .flexibleSpace] + end
        case .tabs:
            return [.flexibleSpace, Self.pagesItem, .flexibleSpace] + end
        }
    }

    public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    public func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Self.settingsItem:
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")
            item.label = "Settings"
            item.toolTip = "OmanAI Settings"
            item.isBordered = true
            item.target = self
            item.action = #selector(openSettings)
            return item
        case Self.recordItem:
            let item = NSToolbarItem(itemIdentifier: identifier)
            // SwiftUI, so that it turns into Stop with the time as the recording runs.
            item.view = NSHostingView(rootView: MeetingRecordButton(model: model))
            item.label = "Record"
            return item
        case Self.writeItem:
            let item = NSToolbarItem(itemIdentifier: identifier)
            // SwiftUI, so that it has its word beside its symbol as Record has.
            item.view = NSHostingView(rootView: WriteToolbarButton(model: model))
            item.label = "Write"
            return item
        case Self.periodItem:
            let group = NSToolbarItemGroup(
                itemIdentifier: identifier, titles: Self.periodTitles, selectionMode: .selectOne,
                labels: Self.periodTitles, target: self, action: #selector(periodChosen(_:))
            )
            group.label = "Period"
            group.controlRepresentation = .expanded
            group.selectedIndex = HomeSummary.Period.allCases.firstIndex(of: model.period) ?? 0
            return group
        case Self.pagesItem:
            let titles = HomeViewModel.Page.allCases.map(\.title)
            let group = NSToolbarItemGroup(
                itemIdentifier: identifier, titles: titles, selectionMode: .selectOne,
                labels: titles, target: self, action: #selector(pageChosen(_:))
            )
            group.label = "Pages"
            group.controlRepresentation = .expanded
            group.selectedIndex = HomeViewModel.Page.allCases.firstIndex(of: model.page) ?? 0
            return group
        default:
            return nil
        }
    }

    @objc private func periodChosen(_ sender: NSToolbarItemGroup) {
        let periods = HomeSummary.Period.allCases
        guard periods.indices.contains(sender.selectedIndex) else { return }
        model.period = periods[sender.selectedIndex]
    }

    @objc private func pageChosen(_ sender: NSToolbarItemGroup) {
        let pages = HomeViewModel.Page.allCases
        guard pages.indices.contains(sender.selectedIndex) else { return }
        model.page = pages[sender.selectedIndex]
    }

    @objc func openSettings() {
        model.openSettings()
    }

    /// Whether a page counts over a stretch of time, which Week, Month and All Time choose.
    static func showsPeriod(_ page: HomeViewModel.Page) -> Bool {
        page != .meetings
    }

    /// Keeps the toolbar in step with the page: Week, Month and All Time belong to Home and Dictation, and in the
    /// sidebar layout they are in the toolbar only while one of those is on show, and not Write over it.
    private func updateToolbar() {
        guard let toolbar = window?.toolbar else { return }
        if layout == .sidebar {
            let index = toolbar.items.firstIndex { $0.itemIdentifier == Self.periodItem }
            let shows = Self.showsPeriod(model.page) && !model.isWriting
            if shows, index == nil,
               let space = toolbar.items.firstIndex(where: { $0.itemIdentifier == .flexibleSpace }) {
                toolbar.insertItem(withItemIdentifier: Self.periodItem, at: space + 1)
            } else if !shows, let index {
                toolbar.removeItem(at: index)
            }
        }
        for item in toolbar.items {
            guard let group = item as? NSToolbarItemGroup else { continue }
            if item.itemIdentifier == Self.periodItem {
                group.selectedIndex = HomeSummary.Period.allCases.firstIndex(of: model.period) ?? 0
            } else if item.itemIdentifier == Self.pagesItem {
                group.selectedIndex = HomeViewModel.Page.allCases.firstIndex(of: model.page) ?? 0
            }
        }
    }

    /// Follows the page and the period, which the sidebar and the pages change as well as the toolbar, and Write.
    private func watchModel() {
        withObservationTracking {
            _ = model.page
            _ = model.period
            _ = model.isWriting
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.updateToolbar()
                self?.watchModel()
            }
        }
    }

    // MARK: Showing

    /// Brings the window to the front, with what it read before while it reads again off the main thread, if anything
    /// changed. The first time, it opens once it has read, so that it never opens empty. Nothing in it starts with the
    /// keyboard: left to AppKit, the search field would take it, and show its ring, every time the window opens.
    public func show() {
        let signpost = Signposts.begin(.windowOpen)
        model.isShown = true
        model.showFirstTranscripts()
        followChosenLayout()
        NSApp.activate()
        let read = model.refresh()
        guard let read, !model.hasRead else {
            bringToFront(signpost)
            return
        }
        Task { [weak self] in
            await read.value
            self?.bringToFront(signpost)
        }
    }

    private func bringToFront(_ signpost: OSSignpostIntervalState) {
        window?.makeKeyAndOrderFront(nil)
        restFocus()
        Signposts.end(.windowOpen, signpost)
    }

    /// A closed window reads nothing until it opens again; a change meanwhile is only noted. A microphone still
    /// listening on the Write page stops, and what it heard stays.
    public func windowWillClose(_ notification: Notification) {
        model.isShown = false
        model.write?.leave()
    }

    /// Picks up what changed elsewhere while the window was behind, such as how many transcripts to show, chosen in
    /// Settings, which doesn't make the app active again.
    public func windowDidBecomeKey(_ notification: Notification) {
        model.readWindowPreferences()
        followChosenLayout()
    }

    /// Hands the keyboard back to the window itself.
    func restFocus() {
        window?.makeFirstResponder(nil)
    }
}
#endif
