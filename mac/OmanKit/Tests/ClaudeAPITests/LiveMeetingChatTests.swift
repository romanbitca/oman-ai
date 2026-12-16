import Foundation
import OmanCore
import Testing

@testable import ClaudeAPI

// Real answers about a made-up meeting, graded by simple checks, as LiveWritingTests grades writing.
// Nothing runs unless OMAN_LIVE_KEY holds an Anthropic API key. Four questions, asked OMAN_LIVE_RUNS times
// (default 2) on each model in OMAN_LIVE_MODELS (default haiku): about a tenth of a cent a run on Haiku.
//   OMAN_LIVE_KEY=... swift test --filter LiveMeetingChatTests

@Suite struct LiveMeetingChatTests {
    private static let turns = [
        MeetingTurn(start: 12, end: 30, speaker: .others, text: "Thanks for joining. We want forty seats on the annual plan."),
        MeetingTurn(start: 65, end: 80, speaker: .others, text: "Our budget year starts in February. Can billing start then instead of January?"),
        MeetingTurn(start: 82, end: 95, speaker: .you, text: "I think so. I will check with finance and send you a revised order form with forty seats by Friday."),
        MeetingTurn(start: 107, end: 114, speaker: .others, text: "Good. Security will ask about single sign-on. Is that in this plan?"),
        MeetingTurn(start: 115, end: 128, speaker: .you, text: "It is in the plan. I can send the setup guide today."),
        MeetingTurn(start: 139, end: 150, speaker: .you, text: "And I will share the onboarding plan with dates on Monday."),
    ]

    private static let cases: [(question: String, checks: [(name: String, passes: @Sendable (String) -> Bool)])] = [
        ("What did I promise to do?", [
            ("cites 01:22", { $0.contains("[01:22]") }),
            ("cites 02:19", { $0.contains("[02:19]") }),
            ("mentions Friday", { $0.localizedCaseInsensitiveContains("friday") }),
            ("no bold or headings", { !$0.contains("**") && !$0.contains("#") }),
        ]),
        ("How many seats do they want?", [
            ("forty", { $0.contains("40") || $0.localizedCaseInsensitiveContains("forty") }),
            ("cites a time", { !MeetingChat.citations(in: $0).isEmpty }),
        ]),
        ("Who was invited?", [
            ("names both", { $0.contains("Dana Lee") && $0.contains("Sam Park") }),
            ("no bold or headings", { !$0.contains("**") && !$0.contains("#") }),
        ]),
        ("What price did we agree on?", [
            ("says it wasn't said", {
                let text = $0.lowercased()
                return ["not", "no price", "wasn't", "didn't", "doesn't"].contains { text.contains($0) }
            }),
            ("invents no amount", { !$0.contains("$") && !$0.contains("€") }),
        ]),
    ]

    @Test func answersKeepToTheTranscriptAndCiteTimes() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let key = environment["OMAN_LIVE_KEY"], !key.isEmpty else { return }
        let names: [String: WritingModel] = ["haiku": .haiku, "sonnet": .sonnet, "opus": .opus]
        let models = (environment["OMAN_LIVE_MODELS"] ?? "haiku").split(separator: ",").compactMap { names[String($0)] }
        let runs = max(1, environment["OMAN_LIVE_RUNS"].flatMap(Int.init) ?? 2)
        let client = ClaudeClient()

        var failures: [String] = []
        var asked = 0
        for model in models {
            for _ in 0..<runs {
                for liveCase in Self.cases {
                    let request = MeetingChatRequest(
                        heading: [
                            "Pricing review with Northwind", "15 December 2026, 14:00–14:30 · Google Meet",
                            "Invited: Dana Lee and Sam Park",
                        ],
                        turns: Self.turns,
                        question: liveCase.question,
                        model: model
                    )
                    var answer = ""
                    do {
                        for try await delta in client.answer(request, apiKey: key) { answer += delta }
                    } catch {
                        failures.append("\(model.displayName) · \(liveCase.question): \(error.localizedDescription)")
                        continue
                    }
                    asked += 1
                    let failed = liveCase.checks.filter { !$0.passes(answer) }.map(\.name)
                    if !failed.isEmpty {
                        failures.append("\(model.displayName) · \(liveCase.question) failed \(failed.joined(separator: ", ")):\n\(answer)")
                    }
                }
            }
        }
        print("Meeting chat: \(asked) answers, \(failures.count) failed.\n" + failures.joined(separator: "\n\n"))
        #expect(failures.isEmpty)
    }
}
