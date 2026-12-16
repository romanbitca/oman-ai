import AppIntents
import Foundation
import OmanCore
import OmanUI

/// Where the actions for Shortcuts find the running app's runner, which the app sets at launch: the menu bar
/// coordinator on the Mac, the app itself on the iPhone. This file is in both apps; the Mac's Dictate is in
/// App/OmanIntents.swift.
@MainActor
enum OmanShortcuts {
    static var runner: ShortcutRunner?

    /// The runner, waiting a moment for an app that Shortcuts has only just started.
    static func ready() async throws -> ShortcutRunner {
        for _ in 0..<40 {
            if let runner { return runner }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw ShortcutsUnavailable()
    }
}

struct ShortcutsUnavailable: LocalizedError {
    var errorDescription: String? { "OmanAI is still starting. Try again in a moment." }
}

// MARK: Choices

enum IntentWritingModel: String, AppEnum {
    case asInSettings
    case apple

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Model"
    // Literals, which Xcode reads out for Shortcuts.
    #if os(macOS)
    static let caseDisplayRepresentations: [IntentWritingModel: DisplayRepresentation] = [
        .asInSettings: "As in Settings",
        .apple: "Apple's model, on this Mac",
    ]
    #else
    static let caseDisplayRepresentations: [IntentWritingModel: DisplayRepresentation] = [
        .asInSettings: "As in Settings",
        .apple: "Apple's model, on this device",
    ]
    #endif

    var shortcutModel: ShortcutModel { self == .apple ? .apple : .asInSettings }
}

struct StyleEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Style"
    static let defaultQuery = StyleQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct StyleQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [StyleEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [StyleEntity] {
        let runner = try await OmanShortcuts.ready()
        return await MainActor.run { runner.styles().map { StyleEntity(id: $0.id, name: $0.name) } }
    }
}

struct ActionEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Action"
    static let defaultQuery = ActionQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ActionQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [ActionEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ActionEntity] {
        let runner = try await OmanShortcuts.ready()
        return await MainActor.run { runner.actions().map { ActionEntity(id: $0.id, name: $0.name) } }
    }
}

// MARK: Actions

struct ProofreadTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Proofread Text"
    static let description = IntentDescription(
        "Corrects the spelling, grammar and punctuation of the text and changes nothing else, as the panel's Proofread does."
    )
    static let openAppWhenRun = false

    @Parameter(title: "Text") var text: String
    @Parameter(title: "Style") var style: StyleEntity?
    @Parameter(title: "Model", default: .asInSettings) var model: IntentWritingModel

    static var parameterSummary: some ParameterSummary {
        Summary("Proofread \(\.$text)") {
            \.$style
            \.$model
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let runner = try await OmanShortcuts.ready()
        return .result(value: try await runner.proofread(text, styleID: style?.id, model: model.shortcutModel))
    }
}

struct RewriteTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Rewrite Text"
    static let description = IntentDescription("Rewrites the text, in one of your styles or as written, following an instruction if given.")
    static let openAppWhenRun = false

    @Parameter(title: "Text") var text: String
    @Parameter(title: "Style") var style: StyleEntity?
    @Parameter(title: "Instruction") var instruction: String?
    @Parameter(title: "Model", default: .asInSettings) var model: IntentWritingModel

    static var parameterSummary: some ParameterSummary {
        Summary("Rewrite \(\.$text)") {
            \.$style
            \.$instruction
            \.$model
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let runner = try await OmanShortcuts.ready()
        let result = try await runner.rewrite(text, styleID: style?.id, instruction: instruction, model: model.shortcutModel)
        return .result(value: result)
    }
}

struct RunActionIntent: AppIntent {
    static let title: LocalizedStringResource = "Run Action"
    static let description = IntentDescription("Runs one of the actions you made in OmanAI's Settings on the text.")
    static let openAppWhenRun = false

    @Parameter(title: "Action") var action: ActionEntity
    @Parameter(title: "Text") var text: String
    @Parameter(title: "Model", default: .asInSettings) var model: IntentWritingModel

    static var parameterSummary: some ParameterSummary {
        Summary("Run \(\.$action) on \(\.$text)") {
            \.$model
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let runner = try await OmanShortcuts.ready()
        return .result(value: try await runner.run(actionID: action.id, on: text, model: model.shortcutModel))
    }
}

struct ExplainTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Explain Text"
    static let description = IntentDescription("Says how the text will be understood by the person it is written for.")
    static let openAppWhenRun = false

    @Parameter(title: "Text") var text: String
    @Parameter(title: "Model", default: .asInSettings) var model: IntentWritingModel

    static var parameterSummary: some ParameterSummary {
        Summary("Explain \(\.$text)") {
            \.$model
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let runner = try await OmanShortcuts.ready()
        return .result(value: try await runner.explain(text, model: model.shortcutModel))
    }
}

struct GetLastTranscriptIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Last Transcript"
    static let description = IntentDescription("Gives the words of your last dictation.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let runner = try await OmanShortcuts.ready()
        return .result(value: try runner.lastTranscript())
    }
}
