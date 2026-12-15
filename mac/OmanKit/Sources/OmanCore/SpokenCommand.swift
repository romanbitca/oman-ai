import Foundation

/// What words spoken with Say a change ask for. Words that name Proofread, Rewrite, Explain or one of the person's
/// own actions run it; anything else is an instruction, sent as if typed into Describe your change.
public enum SpokenCommand: Equatable, Sendable {
    case proofread
    case rewrite
    case explain
    case custom(CustomAction)
    case instruction(String)

    /// Matches the whole of what was said, ignoring case, accents, punctuation and a few words around a name, such
    /// as "please" or "it". A name inside a longer sentence is an instruction: "make it shorter like Rewrite does"
    /// isn't Rewrite.
    public static func match(_ words: String, actions: [CustomAction]) -> SpokenCommand {
        let said = normalized(words)
        guard !said.isEmpty else { return .instruction(words) }
        // The person's own actions first, so an action called "Proofread" is theirs.
        for action in actions where !action.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let name = normalized(action.name)
            if !name.isEmpty, said == name { return .custom(action) }
        }
        switch said {
        case "proofread", "proof read", "proofreading", "correct", "fix", "fix the spelling": return .proofread
        case "rewrite", "re write": return .rewrite
        case "explain": return .explain
        default: return .instruction(words.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Lower case, without accents, punctuation or extra spaces, and without the polite words around a name.
    static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let letters = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        var words = String(letters).split(separator: " ").map(String.init)
        let leading: Set<String> = ["please", "now", "just", "ok", "okay", "run", "do", "use"]
        let trailing: Set<String> = ["please", "it", "this", "that", "now", "the", "text", "selection"]
        while let first = words.first, leading.contains(first), words.count > 1 { words.removeFirst() }
        while let last = words.last, trailing.contains(last), words.count > 1 {
            words.removeLast()
        }
        return words.joined(separator: " ")
    }
}
