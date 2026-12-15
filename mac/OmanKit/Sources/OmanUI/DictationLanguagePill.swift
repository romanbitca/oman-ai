import OmanCore
import SwiftUI

/// The pill's chip and its list: the model and the language listening, each switched in the middle of a
/// dictation, keeping the words heard so far. And, on the line after the words went in, hearing them again with
/// another model.
extension DictationPillView {
    /// The model and the language after the seconds, such as "Whisper Turbo · RO". A click shows the languages and
    /// the models in place of the words.
    var modelChip: some View {
        Button {
            choosingModel.toggle()
        } label: {
            HStack(spacing: 4) {
                // With ten minutes on the clock and Cancel, ✨ and Done beside it, the longest names are up to seven
                // points too wide for the card's row, so they shrink a little then.
                Text(controller.chipText)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(choosingModel ? 180 : 0))
            }
            .padding(.horizontal, 10)
            .frame(height: DictationPillMetrics.control)
            .contentShape(Capsule())
        }
        .buttonStyle(LiquidPressStyle())
        .liquidGlass(in: Capsule(), interactive: true)
        .help("The model listening and its language. Click to listen in another language, or with another model.")
        .accessibilityLabel(
            "Model, \(controller.listeningModel.displayName), language, \(controller.listeningLanguage.displayName)"
        )
        .accessibilityHint("Shows the languages and models you can listen with")
    }

    /// The languages first, as capsules, then the ready models. Choosing either switches at once: the words heard
    /// so far stay, and what follows is heard the new way.
    var modelList: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 8) {
                if controller.languageChoices.count > 1 || !controller.otherLanguages.isEmpty {
                    languageSection
                }
                if controller.readyModels.count > 1 {
                    modelSection
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: DictationPillMetrics.wordsMaxHeight + 60)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            listHeading("Language")
            FlowLayout(spacing: 6) {
                ForEach(controller.languageChoices) { choice in
                    languageCapsule(choice)
                }
                if !controller.otherLanguages.isEmpty {
                    otherLanguagesMenu
                }
            }
            if controller.languageChoices.contains(where: \.needsDownload) {
                Text("A greyed language needs a download first, in Settings, Dictation.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The language listening is white with black text, as an "on" control is in Control Center.
    private func languageCapsule(_ choice: LanguageChoice) -> some View {
        let isOn = choice.language == controller.chosenLanguage
        return Button {
            choosingModel = false
            controller.switchLanguage(to: choice.language)
        } label: {
            Text(choice.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(isOn ? Color.black : Color.primary)
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background { if isOn { Capsule().fill(Color.white) } }
                .contentShape(Capsule())
        }
        .buttonStyle(LiquidPressStyle())
        .liquidGlass(in: Capsule(), interactive: !isOn)
        .disabled(choice.needsDownload)
        .opacity(choice.needsDownload ? 0.4 : 1)
        .help(choice.needsDownload ? "Download in Settings" : "Listen in \(choice.language.displayName)")
        .accessibilityLabel(choice.language.displayName)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var otherLanguagesMenu: some View {
        Menu {
            ForEach(controller.otherLanguages) { choice in
                Button(choice.name) {
                    choosingModel = false
                    controller.switchLanguage(to: choice.language)
                }
            }
        } label: {
            Text("Other…")
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 11)
                .frame(height: 26)
                .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(LiquidPressStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .liquidGlass(in: Capsule(), interactive: true)
        .help("The other languages this model knows")
    }

    private var modelSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            listHeading("Model")
            ForEach(controller.readyModels) { model in
                Button {
                    choosingModel = false
                    controller.switchModel(to: model)
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(model.displayName)
                                .font(.system(size: 13, weight: .medium))
                            Text(detail(of: model))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if model == controller.listeningModel {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(LiquidPressStyle())
                .accessibilityLabel("\(model.displayName), \(detail(of: model))")
                .accessibilityAddTraits(model == controller.listeningModel ? .isSelected : [])
            }
        }
    }

    /// Which of the person's languages the model knows, or else how fast it is.
    private func detail(of model: DictationModel) -> String {
        let theirs = controller.theirLanguagesByModel[model] ?? ""
        return theirs.isEmpty ? model.pace : theirs
    }

    private func listHeading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Hearing the last take again

    /// On the line after the words went in: the models that can hear them again.
    var hearAgainChip: some View {
        Menu {
            Section("Hear it again with") {
                ForEach(controller.hearAgainModels) { model in
                    Button(model.displayName) { controller.hearAgain(with: model) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "ear")
                    .font(.system(size: 11, weight: .semibold))
                Text("Hear again")
                    .font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 10)
            .frame(height: DictationPillMetrics.control)
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(LiquidPressStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .liquidGlass(in: Capsule(), interactive: true)
        // The line stays while the pointer is on it, so the menu can be opened and read.
        .onHover { controller.keepLineOpen($0) }
        .help("Have another model hear what you said, kept for a minute in memory only")
        .accessibilityLabel("Hear again with another model")
    }
}
