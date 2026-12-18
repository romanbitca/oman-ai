#if os(macOS)
import Foundation
import Testing
@testable import OmanUI

@Suite struct TalkTimeViewTests {
    @Test func aSideThatBarelySpokeStillHasAPartToPointAt() {
        let widths = MeetingTalkTimeView.widths(of: [0.9, 0.099, 0.001], room: 400, narrowest: 4)
        #expect(widths[2] == 4)
        #expect(abs(widths.reduce(0, +) - 400) < 0.001, "The added width comes from the widest part")
        #expect(abs(widths[1] - 39.6) < 0.001)
        #expect(MeetingTalkTimeView.widths(of: [0.5, 0.5], room: 100, narrowest: 4) == [50, 50])
    }

    @Test func thePointerFindsThePartUnderIt() {
        let widths: [CGFloat] = [50, 30, 20]
        #expect(MeetingTalkTimeView.part(at: 0, widths: widths, gap: 2) == 0)
        #expect(MeetingTalkTimeView.part(at: 51, widths: widths, gap: 2) == 0, "The gap after a part is the part's")
        #expect(MeetingTalkTimeView.part(at: 52, widths: widths, gap: 2) == 1)
        #expect(MeetingTalkTimeView.part(at: 90, widths: widths, gap: 2) == 2)
        #expect(MeetingTalkTimeView.part(at: 500, widths: widths, gap: 2) == 2)
        #expect(MeetingTalkTimeView.part(at: 10, widths: [], gap: 2) == nil)
    }
}
#endif
