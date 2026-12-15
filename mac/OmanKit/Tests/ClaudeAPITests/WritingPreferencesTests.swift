import Foundation
import OmanCore
import Testing

@testable import ClaudeAPI

struct WritingPreferencesTests {
    private func body(of request: WritingRequest) throws -> [String: Any] {
        let urlRequest = try RequestBuilder.messagesRequest(for: request, apiKey: "test-key")
        let data = try #require(urlRequest.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test(arguments: [
        (WritingQuality.fast, "low"),
        (WritingQuality.balanced, "medium"),
        (WritingQuality.best, "high"),
    ])
    func qualitySetsTheEffort(quality: WritingQuality, effort: String) throws {
        let json = try body(of: WritingRequest(task: .rewrite(text: "hi", instruction: nil), quality: quality))
        #expect((json["output_config"] as? [String: Any])?["effort"] as? String == effort)
    }

    @Test func preferencesAppearInRewriteAndCompose() {
        for task in [WritingTask.rewrite(text: "hi", instruction: nil), .compose(request: "say hi", selectedText: nil)] {
            let text = PromptBuilder.userText(
                for: WritingRequest(task: task, outputLanguage: "English", customInstructions: "No exclamation marks."),
                code: "CODE"
            )
            #expect(text.contains("<preferences-CODE>Write in English.\nNo exclamation marks.</preferences-CODE>"))
        }
    }

    @Test func proofreadIgnoresPreferences() {
        let text = PromptBuilder.userText(
            for: WritingRequest(task: .proofread(text: "hi"), outputLanguage: "English", customInstructions: "Be brief."),
            code: "CODE"
        )
        #expect(!text.contains("<preferences"))
    }

    @Test func tidyKeepsTheWordingAndIgnoresPreferences() throws {
        let request = WritingRequest(task: .tidy(text: "Um so yeah. New paragraph. Thanks."), outputLanguage: "English", customInstructions: "Be brief.")
        let text = PromptBuilder.userText(for: request, code: "CODE")
        #expect(!text.contains("<preferences"))
        #expect(text.contains("<source_text-CODE>Um so yeah. New paragraph. Thanks.</source_text-CODE>"))
        #expect(text.contains("never reword"))
        #expect(text.contains("\"Thursday, no, Friday\""))
        #expect(text.contains("numbered list"))
        #expect(text.contains("Use capital letters and punctuation as careful writing does."))
        // Thought through first, as a proofread is, and not told to answer at once.
        let json = try body(of: request)
        #expect((json["output_config"] as? [String: Any])?["effort"] as? String == "high")
        let system = PromptBuilder.systemBlocks(for: request).map(\.text).joined()
        #expect(!system.contains("begin your visible answer immediately"))
    }

    @Test func tidyFollowsATemplatesHabits() {
        let texting = WritingStyle(name: "Texting", samples: [StyleSample(text: "cant talk rn"), StyleSample(text: "im on my way")])
        let request = WritingRequest(task: .tidy(text: "I can't talk right now."), style: texting)
        let text = PromptBuilder.userText(for: request, code: "CODE")
        #expect(text.contains("They start sentences in lower case"))
        #expect(text.contains("They leave apostrophes out"))
        #expect(PromptBuilder.systemBlocks(for: request).count == 2)
    }

    @Test func onDeviceTidyKeepsTheWording() {
        let request = WritingRequest(task: .tidy(text: "first eggs second milk"), model: .appleOnDevice, customInstructions: "Be brief.")
        let instructions = AppleOnDeviceClient.instructions(for: request)
        #expect(instructions.contains("Never reword"))
        #expect(!instructions.contains("Be brief."))
        #expect(AppleOnDeviceClient.prompt(for: request) == "Tidy this dictated text and change nothing else:\n\nfirst eggs second milk")
    }

    @Test func tidyNeverTranslatesUnlessAKeyWritesInAnotherLanguage() {
        let plain = PromptBuilder.userText(for: WritingRequest(task: .tidy(text: "Bună ziua")), code: "CODE")
        #expect(plain.contains("summarise, translate, answer"))
        #expect(plain.contains("Reply with the tidied text only."))

        let english = PromptBuilder.userText(for: WritingRequest(task: .tidy(text: "Bună ziua", writingIn: "English")), code: "CODE")
        #expect(!english.contains("translate, answer"))
        #expect(english.contains("The person chose to write this in English. After tidying, write the text in English"))
        #expect(english.contains("Reply with the finished text only."))
        #expect(english.contains("<source_text-CODE>Bună ziua</source_text-CODE>"))

        let texting = WritingStyle(name: "Texting", samples: [StyleSample(text: "cant talk rn")])
        let styled = PromptBuilder.userText(
            for: WritingRequest(task: .tidy(text: "Bună ziua", writingIn: "English"), style: texting), code: "CODE"
        )
        #expect(styled.contains("write the text in English"))
        #expect(styled.contains("They start sentences in lower case"))
    }

    @Test func onDeviceTidyWritesInTheKeysLanguage() {
        let request = WritingRequest(task: .tidy(text: "bună ziua", writingIn: "English"), model: .appleOnDevice)
        #expect(AppleOnDeviceClient.instructions(for: request).contains("Then write the tidied text in English"))
        #expect(AppleOnDeviceClient.prompt(for: request) == "Tidy this dictated text and write it in English, changing nothing else:\n\nbună ziua")
    }

    @Test func theWritingToolsAreToldTheSpellingsInTheText() {
        let request = WritingRequest(task: .proofread(text: "Ask Toni to run kubectl."), spellings: ["Toni", "kubectl", "Priya"])
        let text = PromptBuilder.userText(for: request, code: "CODE")
        #expect(text.contains("The person spells these words their own way: \"Toni\", \"kubectl\". Wherever one of them"))
        #expect(!text.contains("Priya"))
        let none = WritingRequest(task: .proofread(text: "Nothing here."), spellings: ["Toni"])
        #expect(!PromptBuilder.userText(for: none, code: "CODE").contains("own way"))
        let apple = WritingRequest(task: .tidy(text: "ask toni"), model: .appleOnDevice, spellings: ["Toni"])
        #expect(AppleOnDeviceClient.instructions(for: apple).contains("\"Toni\""))
        var preferences = AppPreferences()
        preferences.dictationWords = ["Toni"]
        #expect(preferences.spellingsToKeep == ["Toni"])
        preferences.writingKeepsYourWords = false
        #expect(preferences.spellingsToKeep.isEmpty)
    }

    @Test func blankPreferencesAddNothing() {
        let text = PromptBuilder.userText(
            for: WritingRequest(task: .rewrite(text: "hi", instruction: nil), outputLanguage: "  ", customInstructions: ""),
            code: "CODE"
        )
        #expect(!text.contains("<preferences"))
    }

    @Test func preferencesStayOutOfTheCachedStyleBlock() {
        let style = WritingStyle(name: "Slack", samples: [StyleSample(text: "yep")])
        let plain = WritingRequest(task: .rewrite(text: "hi", instruction: nil), style: style)
        let tuned = WritingRequest(
            task: .rewrite(text: "hi", instruction: nil),
            style: style,
            outputLanguage: "English",
            customInstructions: "Be brief."
        )
        #expect(PromptBuilder.systemBlocks(for: plain).map(\.text) == PromptBuilder.systemBlocks(for: tuned).map(\.text))
    }

    @Test func onDeviceRequestsDropTheScreenshot() {
        let shot = ScreenshotAttachment(jpegData: Data([1]), pixelWidth: 1, pixelHeight: 1)
        let request = WritingRequest(
            task: .rewrite(text: "hi", instruction: nil),
            context: WritingContext(screenshot: shot),
            model: .appleOnDevice
        )
        #expect(AppleOnDeviceClient.fitted(request).context.screenshot == nil)
    }

    @Test func onDeviceRequestsKeepOnlyTheSamplesThatFit() {
        let sample = String(repeating: "a", count: AppleOnDeviceClient.sampleCharacterBudget / 2)
        let style = WritingStyle(name: "Long", samples: (0..<5).map { _ in StyleSample(text: sample) })
        let request = WritingRequest(task: .rewrite(text: "hi", instruction: nil), style: style, model: .appleOnDevice)
        #expect(AppleOnDeviceClient.fitted(request).style?.samples.count == 2)
    }

    @Test func onDeviceInstructionsCarryTheStyleExamples() {
        let style = WritingStyle(name: "Slack", note: "no emoji", samples: [StyleSample(text: "yep on it")])
        let text = AppleOnDeviceClient.instructions(
            for: WritingRequest(task: .rewrite(text: "hi", instruction: nil), style: style, model: .appleOnDevice)
        )
        #expect(text.contains("- yep on it"))
        #expect(text.contains("Also: no emoji"))
    }

    @Test func onDeviceProofreadTakesATemplatesHabitsButNoPreferences() {
        let style = WritingStyle(name: "Slack", samples: [StyleSample(text: "yep on it")])
        let request = WritingRequest(
            task: .proofread(text: "hi"),
            style: style,
            model: .appleOnDevice,
            outputLanguage: "English",
            customInstructions: "Be brief."
        )
        let text = AppleOnDeviceClient.instructions(for: request)
        #expect(text.contains("- yep on it"))
        #expect(text.contains("casing and punctuation habits"))
        #expect(!text.contains("English"))
        #expect(!text.contains("Be brief."))
        #expect(AppleOnDeviceClient.prompt(for: request).contains("Match the casing and punctuation of the examples"))
    }

    /// Asked to "use capital letters" the way a person does, Apple's model wrote the whole text in capitals.
    @Test func onDeviceProofreadNeverSaysToUseCapitalLetters() {
        let style = WritingStyle(name: "Slack", samples: [StyleSample(text: "yep on it")])
        let request = WritingRequest(task: .proofread(text: "hi"), style: style, model: .appleOnDevice)
        let all = AppleOnDeviceClient.instructions(for: request) + AppleOnDeviceClient.prompt(for: request)
        #expect(!all.localizedCaseInsensitiveContains("capital"))
    }

    @Test func onDeviceProofreadWithoutATemplateOnlyCorrects() {
        let request = WritingRequest(task: .proofread(text: "hi"), model: .appleOnDevice)
        #expect(AppleOnDeviceClient.prompt(for: request) == "Fix only the spelling, grammar and punctuation in this text:\n\nhi")
        #expect(!AppleOnDeviceClient.instructions(for: request).contains("Examples"))
    }

    @Test func onDevicePromptUsesPlainSentencesNotTags() {
        let prompt = AppleOnDeviceClient.prompt(
            for: WritingRequest(task: .compose(request: "a thank-you note", selectedText: "the report"), model: .appleOnDevice)
        )
        #expect(prompt.contains("Write this: a thank-you note"))
        #expect(prompt.contains("For reference:\nthe report"))
        #expect(!prompt.contains("<"))
    }

    @Test func onDeviceExplainAsksHowTheReaderUnderstandsTheText() {
        let style = WritingStyle(name: "Slack", samples: [StyleSample(text: "yep on it")])
        let request = WritingRequest(
            task: .explain(text: "can we move it?"),
            style: style,
            context: WritingContext(pastedText: "Lunch on Friday?"),
            model: .appleOnDevice,
            outputLanguage: "English"
        )
        let instructions = AppleOnDeviceClient.instructions(for: request)
        #expect(instructions.contains("check how a text they wrote will be understood"))
        #expect(!instructions.contains("Reply with only the finished text"))
        #expect(!instructions.contains("yep on it"))
        #expect(!instructions.contains("English"))

        let prompt = AppleOnDeviceClient.prompt(for: request)
        #expect(prompt.contains("How will the reader understand this text?\n\ncan we move it?"))
        #expect(prompt.contains("Background, for understanding only:\nLunch on Friday?"))
    }

    @Test func onDeviceModelNeverGoesToAnthropicHeaders() throws {
        let urlRequest = try RequestBuilder.messagesRequest(
            for: WritingRequest(task: .rewrite(text: "hi", instruction: nil), model: .appleOnDevice),
            apiKey: "test-key"
        )
        #expect(urlRequest.value(forHTTPHeaderField: "anthropic-beta") == nil)
    }
}
