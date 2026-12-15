import Foundation

/// Whether OmanAI learns a word when the person fixes how a dictation wrote it.
public enum FixLearning: String, Codable, CaseIterable, Sendable, Identifiable {
    /// The pill asks before the word is added.
    case askFirst
    /// The word is added, and the pill offers Undo.
    case withoutAsking
    case off

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .askFirst: "Ask first"
        case .withoutAsking: "Without asking"
        case .off: "Off"
        }
    }
}

/// What OmanAI knows about one of the person's words besides its spelling.
public struct DictationWordNote: Codable, Equatable, Sendable {
    /// What models wrote for it before, which is always written the person's way from then on.
    public var heardAs: [String]
    /// Learned from a fix rather than typed into Settings.
    public var learned: Bool

    public init(heardAs: [String] = [], learned: Bool = false) {
        self.heardAs = heardAs
        self.learned = learned
    }
}

/// A word the person wrote their way in place of what a model heard.
public struct WordFix: Equatable, Hashable, Sendable {
    public var written: String
    public var heard: String

    public init(written: String, heard: String) {
        self.written = written
        self.heard = heard
    }
}

/// Finding, in a field the person edited after a dictation, the words they fixed.
public enum WordFixes {
    /// Longer dictations and fields aren't compared, to keep the reading cheap.
    static let mostWords = 300
    static let mostCharacters = 200_000

    /// The pasted words as they stand now in the field. `before` is the field's text just after the paste, which
    /// ends with `pasted` where the cursor was, and `after` its text now. Nil when the text before the words was
    /// changed, or the words can't be found: then nothing is learned.
    public static func edited(pasted: String, before: String, after: String) -> String? {
        let pasted = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pasted.isEmpty, before.count <= mostCharacters, after.count <= mostCharacters,
              let range = before.range(of: pasted, options: .backwards)
        else {
            return nil
        }
        let head = before[..<range.lowerBound]
        var tail = before[range.upperBound...]
        // Words pasted at the end of the field, the space after them included, are often typed on from.
        if tail.allSatisfy(\.isWhitespace) { tail = "" }
        guard after.hasPrefix(head), after.hasSuffix(tail), after.count >= head.count + tail.count else { return nil }
        let start = after.index(after.startIndex, offsetBy: head.count)
        let end = after.index(after.endIndex, offsetBy: -tail.count)
        let edited = String(after[start..<end])
        return edited.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : edited
    }

    /// The words the person replaced with a close spelling: "Tony" with "Toni", "cube control" with "kubectl".
    /// A rewording, a new word that is ordinary English in lower case, a number or a capital at the start of a
    /// sentence is not a fix. `isCommonWord` says whether a word in lower case is in the dictionary.
    public static func fixes(pasted: String, edited: String, isCommonWord: (String) -> Bool) -> [WordFix] {
        let old = pasted.split(whereSeparator: \.isWhitespace).map(String.init)
        let new = edited.split(whereSeparator: \.isWhitespace).map(String.init)
        guard old.count <= mostWords, new.count <= mostWords + 50 else { return [] }
        var found: [WordFix] = []
        for (removed, inserted) in replacements(old, new) {
            guard (1...3).contains(removed.count), (1...3).contains(inserted.count) else { continue }
            let heard = bare(removed.joined(separator: " "))
            let written = bare(inserted.joined(separator: " "))
            if let fix = fix(heard: heard, written: written, isCommonWord: isCommonWord), !found.contains(fix) {
                found.append(fix)
            }
        }
        return found
    }

    static func fix(heard: String, written: String, isCommonWord: (String) -> Bool) -> WordFix? {
        guard !heard.isEmpty, !written.isEmpty, heard != written, written.count <= 40 else { return nil }
        // A number changed is a different number, not a spelling.
        guard written.contains(where: \.isLetter) else { return nil }
        let heardKey = key(heard)
        let writtenKey = key(written)
        guard !writtenKey.isEmpty else { return nil }
        let hasCapital = written.contains(where: \.isUppercase)
        let isPlainEnglish = !hasCapital && !written.contains(where: \.isNumber)
            && written.split(separator: " ").allSatisfy { isCommonWord(String($0)) }
        if isPlainEnglish { return nil }
        if heardKey == writtenKey {
            // Only capitals, spaces or punctuation differ: learn "OmanAI" for "Oman AI", but not "The" for "the".
            let onlyFirstLetter = heard.dropFirst() == written.dropFirst() && !heard.contains(" ")
            if onlyFirstLetter, isCommonWord(written.lowercased()) { return nil }
            return WordFix(written: written, heard: heard)
        }
        guard DictationText.similarity(heardKey, writtenKey) >= 0.5 else { return nil }
        return WordFix(written: written, heard: heard)
    }

    /// Runs of removed words each followed by the words put in their place, from the longest common run of words.
    static func replacements(_ old: [String], _ new: [String]) -> [(removed: [String], inserted: [String])] {
        let n = old.count
        let m = new.count
        guard n > 0, m > 0 else { return [] }
        var lengths = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                lengths[i][j] = old[i] == new[j] ? lengths[i + 1][j + 1] + 1 : max(lengths[i + 1][j], lengths[i][j + 1])
            }
        }
        var result: [(removed: [String], inserted: [String])] = []
        var removed: [String] = []
        var inserted: [String] = []
        func close() {
            if !removed.isEmpty, !inserted.isEmpty { result.append((removed, inserted)) }
            removed = []
            inserted = []
        }
        var i = 0
        var j = 0
        while i < n || j < m {
            if i < n, j < m, old[i] == new[j] {
                close()
                i += 1
                j += 1
            } else if j < m, i == n || lengths[i][j + 1] >= lengths[i + 1][j] {
                inserted.append(new[j])
                j += 1
            } else {
                removed.append(old[i])
                i += 1
            }
        }
        close()
        return result
    }

    /// The word without the punctuation around it: "Toni," is "Toni".
    static func bare(_ text: String) -> String {
        text.trimmingCharacters(in: .punctuationCharacters.union(.symbols).union(.whitespaces))
    }

    public static func key(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}

extension AppPreferences {
    /// Adds a word the person fixed, with what was heard for it, or notes the new hearing on a word already there.
    public mutating func learn(_ fix: WordFix, learned: Bool = true) {
        let written = fix.written
        if let existing = dictationWords.first(where: { $0 == written }) {
            var note = dictationWordNotes[existing] ?? DictationWordNote()
            if !note.heardAs.contains(where: { WordFixes.key($0) == WordFixes.key(fix.heard) }) {
                note.heardAs.append(fix.heard)
            }
            dictationWordNotes[existing] = note
            return
        }
        // Another spelling of the word gives way to the new one.
        if let other = dictationWords.firstIndex(where: { $0.lowercased() == written.lowercased() }) {
            dictationWordNotes[dictationWords[other]] = nil
            dictationWords.remove(at: other)
        }
        dictationWords.append(written)
        let heardAs = WordFixes.key(fix.heard) == WordFixes.key(written) ? [] : [fix.heard]
        dictationWordNotes[written] = DictationWordNote(heardAs: heardAs, learned: learned)
    }

    /// Takes back a word just learned: gone if it came only from that fix, or without that hearing if it was there.
    public mutating func unlearn(_ fix: WordFix) {
        guard var note = dictationWordNotes[fix.written] else { return }
        note.heardAs.removeAll { $0 == fix.heard }
        if note.learned, note.heardAs.isEmpty {
            dictationWords.removeAll { $0 == fix.written }
            dictationWordNotes[fix.written] = nil
        } else {
            dictationWordNotes[fix.written] = note
        }
    }

    /// The heard forms of each word, for writing them the person's way.
    public var dictationHeardAs: [String: [String]] {
        dictationWordNotes.filter { !$0.value.heardAs.isEmpty }.mapValues(\.heardAs)
    }

    /// The person's spellings that the writing tools keep, when Settings says so.
    public var spellingsToKeep: [String] {
        writingKeepsYourWords ? dictationWords : []
    }
}

/// A list pasted into Settings: words one to a line or between commas, and "heard → written" pairs.
public enum WordListImport {
    public static func parse(_ text: String) -> [WordFix] {
        var result: [WordFix] = []
        let arrows = ["→", "->", "=>"]
        for line in text.split(whereSeparator: \.isNewline) {
            let line = String(line).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if let arrow = arrows.first(where: { line.contains($0) }) {
                let parts = line.components(separatedBy: arrow).map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { continue }
                result.append(WordFix(written: parts[1], heard: parts[0]))
                continue
            }
            for word in line.split(whereSeparator: { $0 == "," || $0 == "\t" || $0 == ";" }) {
                let word = word.trimmingCharacters(in: .whitespaces)
                guard !word.isEmpty, word.count <= 40 else { continue }
                result.append(WordFix(written: word, heard: word))
            }
        }
        return result
    }
}
