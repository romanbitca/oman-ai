#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import Foundation
import OmanCore

/// Words the person fixed after a dictation, offered in the pill to be learned.
public struct LearnOffer: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// Learn or Cancel.
        case asking
        /// Learned on the person's click: the pill says so for a moment.
        case learned
        /// Learned without asking: Undo for a moment.
        case learnedUndoable
    }

    public var fixes: [WordFix]
    public var state: State

    public var text: String {
        let names = fixes.map(\.written)
        switch state {
        case .asking:
            if let fix = fixes.first, fixes.count == 1 {
                return "Learn \u{201C}\(fix.written)\u{201D}? Heard as \u{201C}\(fix.heard)\u{201D}"
            }
            return "Learn \(fixes.count) words? \(names.joined(separator: ", "))"
        case .learned:
            return fixes.count == 1 ? "Learned \(names[0])" : "Learned \(names.joined(separator: ", "))"
        case .learnedUndoable:
            return fixes.count == 1 ? "Learned \u{201C}\(names[0])\u{201D}" : "Learned \(names.joined(separator: ", "))"
        }
    }
}

/// How long OmanAI watches a field after a paste, and how long the pill shows what it found.
public struct LearnTiming: Sendable {
    public var watchFor: Duration = .seconds(60)
    public var checkEvery: Duration = .milliseconds(500)
    public var offerShownFor: Duration = .seconds(8)
    public var learnedShownFor: Duration = .seconds(2)
    public var undoShownFor: Duration = .seconds(4)

    public init() {}
}

/// The field a dictation went into, watched for a minute for words the person fixes.
struct FieldWatch {
    var pasted: String
    var before: String
    var latest: String
}

enum WordChecker {
    /// Whether macOS's spelling dictionary knows the word, as typed in lower case.
    @MainActor static func isCommonWord(_ word: String) -> Bool {
        #if canImport(AppKit)
        let checker = NSSpellChecker.shared
        let range = checker.checkSpelling(of: word, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
        #else
        let range = UITextChecker().rangeOfMisspelledWord(
            in: word, range: NSRange(location: 0, length: (word as NSString).length), startingAt: 0, wrap: false, language: "en"
        )
        #endif
        return range.location == NSNotFound
    }
}

extension DictationController {
    // MARK: Watching the field

    /// After words went into another app's field, reads that field again for a minute, only to compare the words
    /// OmanAI pasted, keeping nothing. A field that can't be read, a password field, a terminal, or Learn from my
    /// fixes turned off watch nothing.
    func startWatchingField(pasted: String, app: SourceApp?) {
        stopWatchingField()
        guard preferences.learnsFromFixes != .off, let app, !SensitiveApps.isTerminal(bundleID: app.bundleID) else {
            return
        }
        let timing = learnTiming
        watchTask = Task { [weak self] in
            guard let self, let before = await self.services.system.watchField(in: app), !Task.isCancelled else { return }
            self.fieldWatch = FieldWatch(pasted: pasted, before: before, latest: before)
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: timing.watchFor)
            while clock.now < deadline {
                try? await Task.sleep(for: timing.checkEvery)
                guard !Task.isCancelled else { return }
                guard let field = await self.services.system.watchedField() else { break }
                guard !Task.isCancelled else { return }
                self.fieldWatch?.latest = field.text
                // Leaving the field ends the watch: the fixes, if any, are done.
                if !field.hasFocus { break }
            }
            guard !Task.isCancelled else { return }
            self.endWatch()
        }
    }

    func stopWatchingField() {
        watchTask?.cancel()
        watchTask = nil
        fieldWatch = nil
        services.system.stopWatchingField()
    }

    /// A new take begins: what was fixed so far is offered once that take is over.
    func watchEndsForNewTake() {
        if learnOffer != nil {
            learnTask?.cancel()
            learnOffer = nil
        }
        guard fieldWatch != nil else {
            stopWatchingField()
            return
        }
        watchTask?.cancel()
        endWatch(offerNow: false)
    }

    /// Compares the words pasted with what the field holds now, and offers what was fixed.
    func endWatch(offerNow: Bool = true) {
        let watch = fieldWatch
        stopWatchingField()
        guard let watch,
              let edited = WordFixes.edited(pasted: watch.pasted, before: watch.before, after: watch.latest)
        else {
            return
        }
        let current = (try? services.settings.preferences()) ?? preferences
        let fixes = WordFixes.fixes(pasted: watch.pasted, edited: edited, isCommonWord: isCommonWord)
            .filter { !Self.alreadyKnows($0, current) }
        guard !fixes.isEmpty else { return }
        pendingLearn = (pendingLearn ?? []) + fixes.filter { !(pendingLearn ?? []).contains($0) }
        if offerNow { offerPendingFixes() }
    }

    static func alreadyKnows(_ fix: WordFix, _ preferences: AppPreferences) -> Bool {
        guard preferences.dictationWords.contains(fix.written) else { return false }
        if WordFixes.key(fix.heard) == WordFixes.key(fix.written) { return true }
        return preferences.dictationWordNotes[fix.written]?.heardAs.contains(fix.heard) == true
    }

    // MARK: The offer

    /// Shows what was fixed, if anything waits and the pill is free.
    func offerPendingFixes() {
        guard let fixes = pendingLearn, !fixes.isEmpty, phase == .idle, tidyLine == nil, notice == nil else { return }
        pendingLearn = nil
        noticeTask?.cancel()
        let current = (try? services.settings.preferences()) ?? preferences
        if current.learnsFromFixes == .withoutAsking {
            learn(fixes)
            showOffer(LearnOffer(fixes: fixes, state: .learnedUndoable), for: learnTiming.undoShownFor)
        } else {
            showOffer(LearnOffer(fixes: fixes, state: .asking), for: learnTiming.offerShownFor)
        }
    }

    /// Hides the pill once idle, unless fixed words wait to be offered.
    func hidePillOrOffer() {
        if pendingLearn?.isEmpty == false, phase == .idle {
            offerPendingFixes()
            if learnOffer != nil { return }
        }
        presenter?.hideDictationPill()
    }

    private func showOffer(_ offer: LearnOffer, for duration: Duration) {
        learnTask?.cancel()
        learnOffer = offer
        presenter?.showDictationPill(at: position)
        learnTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard let self, !Task.isCancelled, self.phase == .idle else { return }
            self.learnOffer = nil
            self.presenter?.hideDictationPill()
        }
    }

    /// The pill's Learn.
    public func learnOfferedWords() {
        guard let offer = learnOffer, offer.state == .asking else { return }
        learn(offer.fixes)
        showOffer(LearnOffer(fixes: offer.fixes, state: .learned), for: learnTiming.learnedShownFor)
    }

    /// The pill's Cancel, or Undo after words were learned without asking.
    public func dismissLearnOffer() {
        guard let offer = learnOffer else { return }
        if offer.state == .learnedUndoable {
            var stored = (try? services.settings.preferences()) ?? preferences
            for fix in offer.fixes { stored.unlearn(fix) }
            try? services.settings.setPreferences(stored)
        }
        learnTask?.cancel()
        learnOffer = nil
        presenter?.hideDictationPill()
    }

    /// The pointer is on the offer: it stays until the pointer leaves.
    public func keepOfferOpen(_ open: Bool) {
        guard let offer = learnOffer else { return }
        learnTask?.cancel()
        guard !open else { return }
        showOffer(offer, for: offer.state == .asking ? learnTiming.offerShownFor : learnTiming.learnedShownFor)
    }

    private func learn(_ fixes: [WordFix]) {
        var stored = (try? services.settings.preferences()) ?? preferences
        for fix in fixes { stored.learn(fix) }
        try? services.settings.setPreferences(stored)
    }
}
