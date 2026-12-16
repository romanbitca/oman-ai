import CoreGraphics
import Foundation
import OmanCore
import Testing
@testable import SystemBridge

@Suite struct CallWindowLookerTests {
    private func window(_ id: Int, pid: Int32, title: String = "", width: Double = 1200, height: Double = 800) -> [String: Any] {
        [
            "kCGWindowLayer": 0, "kCGWindowNumber": CGWindowID(id), "kCGWindowOwnerPID": pid, "kCGWindowName": title,
            "kCGWindowBounds": ["Width": width, "Height": height],
        ]
    }

    private let bundles: [Int32: String] = [
        1: "com.google.Chrome", 2: "us.zoom.xos", 3: "com.apple.Notes", 4: "com.apple.Safari", 5: "com.microsoft.teams2",
    ]

    @Test func inABrowserTheMeetingsWindowIsPictured() {
        let call = DetectedCall(app: .meet, title: nil, soundSources: ["com.google.Chrome"])
        let windows = [
            window(10, pid: 3, title: "Meet - Notes"),
            window(11, pid: 1, title: "Inbox - Google Chrome"),
            window(12, pid: 1, title: "Meet - Pricing review - Google Chrome"),
        ]
        #expect(CallWindowLooker.callWindowID(in: windows, for: call) { bundles[$0] } == 12)
        #expect(CallWindowLooker.callWindowID(in: Array(windows.prefix(2)), for: call) { bundles[$0] } == nil)
    }

    @Test func aCallAppsLargestWindowIsPictured() {
        let call = DetectedCall(app: .teams, title: nil, soundSources: ["com.microsoft.teams"])
        let windows = [
            window(20, pid: 5, width: 300, height: 200),
            window(21, pid: 5, width: 1400, height: 900),
            window(22, pid: 5, width: 100, height: 60),
        ]
        #expect(CallWindowLooker.callWindowID(in: windows, for: call) { bundles[$0] } == 21)
    }

    /// Zoom's home window, with the person's calendar and chats, was pictured on 17 December 2026 once the call
    /// ended and while its meeting window was minimized.
    @Test func inZoomOnlyTheMeetingWindowIsPictured() {
        let call = DetectedCall(app: .zoom, title: nil, soundSources: ["us.zoom"])
        let home = window(40, pid: 2, title: "Zoom Workplace", width: 1600, height: 1000)
        let meeting = window(41, pid: 2, title: "Zoom Meeting", width: 1318, height: 1083)
        let webinar = window(42, pid: 2, title: "Zoom ウェビナー", width: 900, height: 700)
        #expect(CallWindowLooker.callWindowID(in: [home, meeting], for: call) { bundles[$0] } == 41)
        #expect(CallWindowLooker.callWindowID(in: [home], for: call) { bundles[$0] } == nil)
        #expect(CallWindowLooker.callWindowID(in: [home, webinar], for: call) { bundles[$0] } == 42)
    }

    @Test func safarisCallIsHeardInWebKitAndSeenInSafari() {
        let call = DetectedCall(app: .meet, title: nil, soundSources: ["com.apple.WebKit"])
        let windows = [window(30, pid: 4, title: "Meet - Weekly sync")]
        #expect(CallWindowLooker.callWindowID(in: windows, for: call) { bundles[$0] } == 30)
    }
}
