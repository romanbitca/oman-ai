import Foundation
import OmanCore

// MARK: - Styles

extension SettingsViewModel {
    var selectedStyle: WritingStyle? { styles.first { $0.id == selectedStyleID } }

    var sampleSummary: String {
        let samples = selectedStyle?.samples ?? []
        let words = samples.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
        return "\(samples.count) \(samples.count == 1 ? "message" : "messages"), \(words) \(words == 1 ? "word" : "words")"
    }

    func selectStyle(_ id: UUID?) {
        guard id != selectedStyleID else { return }
        tryTask?.cancel()
        tryTask = nil
        selectedStyleID = id
        newSampleText = ""
        tryItText = ""
        tryItResult = ""
        tryItError = nil
        isTrying = false
    }

    func createStyle() {
        let style = WritingStyle(name: "New style")
        styles.append(style)
        persist(style)
        selectStyle(style.id)
    }

    func deleteSelectedStyle() {
        guard let id = selectedStyleID else { return }
        do {
            try services.styles.deleteStyle(id: id)
            styles.removeAll { $0.id == id }
            selectStyle(styles.first?.id)
            styleError = nil
            updatePreferences {
                $0.setCombo(nil, for: .style(id))
                if $0.defaultStyleID == id { $0.defaultStyleID = nil }
            }
            registerShortcuts()
        } catch {
            styleError = error.localizedDescription
        }
    }

    func updateName(_ name: String) {
        updateSelectedStyle { $0.name = name }
    }

    func updateNote(_ note: String) {
        updateSelectedStyle { $0.note = note }
    }

    func addSample() {
        let text = newSampleText.trimmed
        guard !text.isEmpty else { return }
        updateSelectedStyle { $0.samples.append(StyleSample(text: text)) }
        newSampleText = ""
    }

    func removeSample(id: UUID) {
        updateSelectedStyle { $0.samples.removeAll { $0.id == id } }
    }

    private func updateSelectedStyle(_ change: (inout WritingStyle) -> Void) {
        guard let index = styles.firstIndex(where: { $0.id == selectedStyleID }) else { return }
        change(&styles[index])
        persist(styles[index])
    }

    private func persist(_ style: WritingStyle) {
        do {
            try services.styles.save(style)
            styleError = nil
        } catch {
            styleError = error.localizedDescription
        }
    }

    // MARK: Your actions

    /// Makes a new action, to be edited in its sheet, and returns its identifier.
    @discardableResult
    func createCustomAction() -> UUID {
        let action = CustomAction(name: "New action")
        customActions.append(action)
        persist(action)
        return action.id
    }

    /// Every change is saved as it is made, as a style's are.
    func updateCustomAction(id: UUID, _ change: (inout CustomAction) -> Void) {
        guard let index = customActions.firstIndex(where: { $0.id == id }) else { return }
        change(&customActions[index])
        persist(customActions[index])
    }

    /// Its shortcut goes with it.
    func deleteCustomAction(id: UUID) {
        do {
            try services.customActions?.deleteCustomAction(id: id)
            customActions.removeAll { $0.id == id }
            customActionError = nil
            if recordingAction == .custom(id) {
                recordingAction = nil
            }
            updatePreferences { $0.setCombo(nil, for: .custom(id)) }
            registerShortcuts()
        } catch {
            customActionError = error.localizedDescription
        }
    }

    private func persist(_ action: CustomAction) {
        do {
            try services.customActions?.saveCustomAction(action)
            customActionError = nil
        } catch {
            customActionError = error.localizedDescription
        }
    }

    // MARK: Try it

    func tryIt() {
        let text = tryItText.trimmed
        guard !text.isEmpty, let style = selectedStyle else { return }
        tryTask?.cancel()
        tryItResult = ""
        tryItError = nil
        let writingModel = (try? services.settings.selectedModel()) ?? .default
        guard let apiKey = writingModel.isLocal ? "" : loadAPIKey() else {
            isTrying = false
            let isSaved = (try? services.apiKeys.hasAPIKey()) ?? false
            tryItError = (isSaved ? WritingError.unreadableAPIKey : WritingError.missingAPIKey).localizedDescription
            return
        }
        let request = WritingRequest(
            task: .rewrite(text: text, instruction: nil),
            style: style,
            model: writingModel,
            quality: preferences.quality,
            outputLanguage: preferences.outputLanguage,
            customInstructions: preferences.customInstructions
        )
        let stream = services.writing.stream(request, apiKey: apiKey)
        isTrying = true
        tryTask = Task { [weak self] in
            do {
                for try await delta in stream {
                    guard let self, !Task.isCancelled else { return }
                    self.tryItResult += delta
                }
                guard let self, !Task.isCancelled else { return }
                self.isTrying = false
            } catch is CancellationError {
                return
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.tryItResult = ""
                self.tryItError = error.localizedDescription
                self.isTrying = false
            }
        }
    }
}
