import AppIntents
import SwiftUI
import WidgetKit

@main
struct OmanControls: WidgetBundle {
    var body: some Widget {
        DictateControl()
    }
}

/// For Control Center, the Lock Screen and the Action button: opens OmanAI on Dictate, listening, as its microphone
/// button would.
struct DictateControl: ControlWidget {
    static let kind = "com.romanbitca.oman.controls.dictate"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenOmanIntent(.dictate)) {
                Label("Dictate", systemImage: "waveform")
            }
        }
        .displayName("Dictate with OmanAI")
        .description("Opens OmanAI and starts listening.")
    }
}
