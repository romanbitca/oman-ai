import AppIntents

/// The screens of OmanAI that a control, the Action button or Shortcuts can open.
enum OmanScreen: String, AppEnum {
    case dictate
    case write
    case meetings

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Screen"
    static let caseDisplayRepresentations: [OmanScreen: DisplayRepresentation] = [
        .dictate: "Dictate, listening",
        .write: "Write",
        .meetings: "Meetings",
    ]
}

/// Opens OmanAI on one of its screens; on Dictate it starts listening at once. This file is in the app and in the
/// controls extension, since the system opens the app from a control only with an intent both have. It runs in the
/// app.
struct OpenOmanIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open OmanAI"
    static let description = IntentDescription("Opens OmanAI on Dictate, listening, or on Write or Meetings.")

    @Parameter(title: "Screen", default: .dictate) var target: OmanScreen

    init() {}

    init(_ screen: OmanScreen) {
        target = screen
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        OmanScreenOpener.open?(target)
        return .result()
    }
}

/// Set by the app when it starts. The controls extension never runs the intent, so there it stays nil.
@MainActor
enum OmanScreenOpener {
    static var open: ((OmanScreen) -> Void)?
}
