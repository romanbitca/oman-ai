import CoreGraphics
import Testing
@testable import SystemBridge

@Suite struct MenuBarItemsTests {
    /// Where macOS 27 put a status item it showed, and one it hid behind "«" with a frame that still looked on
    /// screen, as measured on a MacBook: Accessibility listed only the first.
    @Test func anItemIsShownOnlyWhenAccessibilityListsIt() {
        let shown = CGRect(x: 1164, y: 1084, width: 32, height: 33)
        let hidden = CGRect(x: 1051, y: 1084, width: 35, height: 33)
        let spans: [ClosedRange<CGFloat>] = [1168...1192, 1128...1162]
        #expect(MenuBarItems.isShown(shown, among: spans))
        #expect(!MenuBarItems.isShown(hidden, among: spans))
        #expect(MenuBarItems.isShown(shown, among: [1172...1196]), "A few points off, as Accessibility rounds")
        #expect(!MenuBarItems.isShown(shown, among: [1178...1202]))
    }

    /// A hidden item's window can be wide and lie across a shown item, with its middle on the shown one's.
    @Test func aWideHiddenItemLyingAcrossAShownOneIsNotShown() {
        let hidden = CGRect(x: 1083, y: 1084, width: 194, height: 33)
        #expect(!MenuBarItems.isShown(hidden, among: [1168...1192]))
        #expect(MenuBarItems.isShown(hidden, among: [1087...1273]))
    }
}
