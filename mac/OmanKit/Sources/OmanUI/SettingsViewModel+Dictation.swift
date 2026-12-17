import Foundation
import OmanCore

// MARK: - Dictation

extension SettingsViewModel {
    /// Asks every model what it can do here, and reads the kept transcripts again.
    func reloadDictation() {
        microphoneAccess = services.system.microphoneAccess
        guard let speech = services.speech else { return }
        let preferences = self.preferences
        let chosen = preferences.dictationModel
        dictationTask?.cancel()
        dictationTask = Task { [weak self] in
            let microphones = await speech.microphones()
            self?.microphones = microphones
            var statuses: [DictationModel: DictationModelStatus] = [:]
            var codes: [DictationModel: Set<String>] = [:]
            var chosenLanguages: [DictationLanguage] = []
            var chosenLanguage = DictationLanguage.automatic
            var byModel: [DictationModel: [DictationLanguage]] = [:]
            for candidate in DictationModel.allCases {
                let languages = await speech.languages(for: candidate)
                byModel[candidate] = languages
                var language: DictationLanguage
                if let saved = preferences.dictationLanguage(for: candidate) {
                    language = saved
                } else {
                    language = await speech.defaultLanguage(for: candidate)
                }
                // A choice the model no longer offers falls back to its default.
                if !languages.isEmpty, !languages.contains(language) {
                    language = await speech.defaultLanguage(for: candidate)
                }
                statuses[candidate] = await speech.status(of: candidate, language: language)
                codes[candidate] = Set(await speech.spokenLanguages(of: candidate).map(Self.languageCode))
                if candidate == chosen {
                    chosenLanguages = languages
                    chosenLanguage = language
                }
            }
            guard let self, !Task.isCancelled, self.preferences.dictationModel == chosen else { return }
            self.modelStatuses = statuses
            self.modelLanguageCodes = codes
            self.languagesByModel = byModel
            self.dictationLanguages = chosenLanguages
            self.dictationLanguage = chosenLanguage
        }
    }

    static func languageCode(_ identifier: String) -> String {
        DictationLanguage.code(of: identifier)
    }

    /// A model that is ready is chosen at once; one still to download is downloaded, then chosen.
    func chooseModel(_ model: DictationModel) {
        switch modelStatuses[model] {
        case .ready, .none:
            setDictationModel(model)
        case .needsDownload:
            if model == .apple {
                setDictationModel(model)
            } else {
                downloadModel(model)
            }
        case .unavailable:
            break
        }
    }

    func setDictationModel(_ model: DictationModel) {
        guard model != preferences.dictationModel else { return }
        dictationError = nil
        dictationLanguages = []
        dictationLanguage = nil
        updatePreferences { $0.dictationModel = model }
        reloadDictation()
        DictationController.prepareChosenModel(services: services)
    }

    func setDictationLanguage(_ language: DictationLanguage) {
        guard language != dictationLanguage else { return }
        dictationError = nil
        updatePreferences { $0.setDictationLanguage(language, for: $0.dictationModel) }
        dictationLanguage = language
        reloadDictation()
        DictationController.prepareChosenModel(services: services)
    }

    /// Downloads a model, or the chosen language of Apple's, and chooses it once it is in place.
    func downloadModel(_ model: DictationModel) {
        guard let speech = services.speech, downloadingModel == nil else { return }
        let language = model == preferences.dictationModel
            ? (dictationLanguage ?? .automatic)
            : (preferences.dictationLanguage(for: model) ?? .automatic)
        let download = UUID()
        downloadID = download
        dictationError = nil
        downloadingModel = model
        downloadProgress = 0
        // Settings lives as long as the app, so holding on to it for the length of a download is fine.
        let report: @Sendable (Double) -> Void = { value in
            Task { @MainActor in self.noteProgress(value, of: download) }
        }
        downloadTask = Task {
            var succeeded = false
            do {
                try await speech.download(model, language: language, progress: report)
                succeeded = true
            } catch is CancellationError {
            } catch {
                if downloadID == download {
                    dictationError = (error as? DictationError)?.message ?? error.localizedDescription
                }
            }
            guard downloadID == download else { return }
            downloadID = nil
            downloadingModel = nil
            downloadProgress = nil
            downloadTask = nil
            if succeeded, model != preferences.dictationModel {
                setDictationModel(model)
            } else {
                reloadDictation()
                if succeeded {
                    DictationController.prepareChosenModel(services: services)
                }
            }
        }
    }

    private func noteProgress(_ value: Double, of download: UUID) {
        guard downloadID == download, let progress = downloadProgress else { return }
        downloadProgress = max(progress, min(value, 1))
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadID = nil
        downloadingModel = nil
        downloadProgress = nil
    }

    /// Deletes a downloaded model's files. Removing the chosen one goes back to Apple's.
    func removeModel(_ model: DictationModel) {
        guard let speech = services.speech, model.isDownloaded else { return }
        dictationTask = Task { [weak self] in
            do {
                try await speech.removeDownload(of: model)
            } catch {
                self?.dictationError = error.localizedDescription
            }
            guard let self else { return }
            if self.preferences.dictationModel == model {
                self.setDictationModel(.apple)
            } else {
                self.reloadDictation()
            }
        }
    }

    func allowMicrophone() {
        guard services.system.microphoneAccess == .notDetermined else {
            services.system.openMicrophoneSettings()
            return
        }
        Task { [weak self] in
            guard let self else { return }
            _ = await self.services.system.requestMicrophoneAccess()
            self.microphoneAccess = self.services.system.microphoneAccess
        }
    }

    /// Adds what was typed, which may be several words split by commas, leaving out ones already there.
    func addDictationWords() {
        let typed = newDictationWord
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        newDictationWord = ""
        guard !typed.isEmpty else { return }
        updatePreferences { preferences in
            for word in typed where !preferences.dictationWords.contains(where: { $0.lowercased() == word.lowercased() }) {
                preferences.dictationWords.append(word)
            }
        }
    }

    func removeDictationWord(_ word: String) {
        updatePreferences {
            $0.dictationWords.removeAll { $0 == word }
            $0.dictationWordNotes[word] = nil
        }
    }

    /// Adds the words of a pasted list, and what models hear for those given as "heard → written".
    func addWordList(_ text: String) {
        let fixes = WordListImport.parse(text)
        guard !fixes.isEmpty else { return }
        updatePreferences { preferences in
            for fix in fixes { preferences.learn(fix, learned: false) }
        }
    }

    /// The model that tidies dictated words with the engine chosen, or nil when none can.
    var tidyModel: WritingModel? {
        DictationTidy.model(
            engine: preferences.tidyEngine,
            appleUnavailable: unavailableReason(for: .appleOnDevice),
            hasAPIKey: hasAPIKey
        )
    }

    /// Why nothing tidies, for the Words page.
    var tidyUnavailableReason: String? {
        DictationTidy.unavailableReason(
            engine: preferences.tidyEngine,
            appleUnavailable: unavailableReason(for: .appleOnDevice),
            hasAPIKey: hasAPIKey
        )
    }

    /// What leaves the Mac with the model that tidies.
    var tidyPrivacyLine: String {
        switch tidyModel {
        case .appleOnDevice: "Apple's model tidies your words on this Mac. Nothing leaves it."
        case .some: "Your words, never the sound, are sent to Claude to be tidied, as text from the panel is."
        case nil: "Nothing tidies your words yet."
        }
    }
}
