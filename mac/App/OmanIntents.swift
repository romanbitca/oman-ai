import AppIntents
import Foundation
import OmanCore
import OmanUI

// The Mac's own action for Shortcuts. The writing actions, which the iPhone has too, are in Intents/WritingIntents.swift.

enum IntentDictationModel: String, AppEnum {
    case apple
    case parakeetEnglish = "parakeet-unified-en"
    case nemotron = "nemotron-unified"
    case parakeet = "parakeet-v3"
    case parakeetEnglishV2 = "parakeet-tdt-v2"
    case whisperLarge = "whisper-large-v3"
    case whisper = "whisper-large-v3-turbo"
    case parakeetSmall = "parakeet-redux"
    case whisperSmall = "whisper-small"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Dictation Model"
    static let caseDisplayRepresentations: [IntentDictationModel: DisplayRepresentation] = [
        .apple: "Apple",
        .parakeetEnglish: "Parakeet Unified",
        .nemotron: "Nemotron Unified",
        .parakeet: "Parakeet Ultra",
        .parakeetEnglishV2: "Parakeet TDT v2",
        .whisperLarge: "Whisper Large v3",
        .whisper: "Whisper Large v3 Turbo",
        .parakeetSmall: "Parakeet Redux",
        .whisperSmall: "Whisper Small",
    ]

    var model: DictationModel? { DictationModel(rawValue: rawValue) }
}

struct DictateIntent: AppIntent {
    static let title: LocalizedStringResource = "Dictate"
    static let description = IntentDescription(
        "Listens in OmanAI's pill until you click Done, and gives back your words instead of putting them in at the cursor."
    )
    static let openAppWhenRun = false

    @Parameter(title: "Model") var model: IntentDictationModel?
    @Parameter(title: "Language", description: "A language code such as en or ro. Empty for the one in Settings.")
    var language: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Dictate") {
            \.$model
            \.$language
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let runner = try await OmanShortcuts.ready()
        let code = language?.trimmingCharacters(in: .whitespaces) ?? ""
        let words = try await runner.dictate(
            model: model?.model, language: code.isEmpty ? nil : DictationLanguage(id: code)
        )
        return .result(value: words)
    }
}
