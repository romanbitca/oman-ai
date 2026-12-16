#if os(macOS)
import AppKit
import Foundation
import SwiftUI
import Testing
@testable import OmanCore
@testable import OmanUI

/// The one line in the corner, measured as its window measures it.
@MainActor
@Suite struct MeetingCardViewTests {
    static let call = DetectedCall(
        app: .meet, title: "Pricing review with Northwind", soundSources: ["com.google.Chrome"]
    )
    static let lineHeight = MeetingCardView.height + 2 * MeetingCardView.margin

    private func size(of controller: MeetingsController) -> CGSize {
        NSHostingView(rootView: MeetingCardView(controller: controller)).fittingSize
    }

    @Test func aCallItsRecordingAndItsTranscriptAreEachOneLine() async throws {
        let harness = MeetingHarness()
        harness.transcriber.setWords(you: [TimedWord("Hello.", start: 1, end: 1.5)], others: [])
        let controller = harness.makeController()
        controller.start()

        harness.watcher.report(Self.call)
        #expect(controller.card == .offer(Self.call))
        let offer = size(of: controller)
        #expect(offer.height == Self.lineHeight)

        controller.record()
        #expect(await eventually { controller.isRecording })
        #expect(controller.card == .recording(Self.call))
        let recording = size(of: controller)
        #expect(recording.height == Self.lineHeight)
        // It shrinks to the time and Stop.
        #expect(recording.width < offer.width)

        await controller.stop()
        #expect(await eventually {
            if case .ready = controller.card { return true }
            return false
        })
        #expect(size(of: controller).height == Self.lineHeight)
    }

    /// The widths of the board the line was drawn from, measured in a browser: 362.9, 259.5 and 273.3 points.
    @Test func eachLineIsAsWideAsOnTheBoard() async throws {
        let harness = MeetingHarness()
        harness.transcriber.setWords(you: [TimedWord("Hello.", start: 1, end: 1.5)], others: [])
        let controller = harness.makeController()
        controller.start()
        func width() -> CGFloat { size(of: controller).width - 2 * MeetingCardView.margin }

        harness.watcher.report(Self.call)
        #expect(abs(width() - 362.9) < 3)
        controller.record()
        #expect(await eventually { controller.isRecording })
        #expect(abs(width() - 259.5) < 3)
        await controller.stop()
        #expect(await eventually {
            if case .ready = controller.card { return true }
            return false
        })
        #expect(abs(width() - 273.3) < 3)
    }

    @Test func noTranscriptIsOneLine() async throws {
        let harness = MeetingHarness()
        harness.transcriber.fail(with: DictationError.failed("Parakeet stopped."))
        let controller = harness.makeController()
        controller.record()
        #expect(await eventually { controller.isRecording })
        await controller.stop()
        #expect(await eventually {
            if case .failed = controller.card { return true }
            return false
        })
        #expect(size(of: controller).height == Self.lineHeight)
    }

    @Test func aLongCallNameIsCutShort() {
        let harness = MeetingHarness()
        let controller = harness.makeController()
        controller.start()
        harness.watcher.report(Self.call)
        let short = size(of: controller)

        let long = DetectedCall(
            app: .meet, title: String(repeating: "Quarterly planning with everyone ", count: 6),
            soundSources: ["com.google.Chrome"]
        )
        harness.watcher.report(long)
        #expect(controller.card == .offer(long))
        let cut = size(of: controller)
        #expect(cut.height == Self.lineHeight)
        #expect(cut.width > short.width)
        // The icon, the name at its longest, Record and Not Now, with the gaps, the ends and the window's margin.
        #expect(cut.width <= 2 * MeetingCardView.margin + 9 + 24 + 8 + MeetingCardView.titleWidth + 8 + 100 + 8 + 32 + 6)
    }
}
#endif
