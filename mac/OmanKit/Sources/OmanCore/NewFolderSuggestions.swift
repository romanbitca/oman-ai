import Foundation

/// A folder not made yet, proposed for meetings in no folder that belong together, when no folder there is suggested
/// for them: the times of one repeating calendar event, meetings with one name, a project's name in theirs, or people
/// from one company. It is only proposed: one click makes the folder and moves them into it.
public struct NewFolderSuggestion: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// The meetings are times of one repeating calendar event.
        case series
        /// The meetings have the same name.
        case sameName
        /// The folder's name is in the meetings' names, as a project's is.
        case project
        /// People from this company, by the domain of their email, were in the meetings.
        case company(domain: String)
    }

    /// The folder's name, as it would be made.
    public var name: String
    public var reason: Reason
    /// The meetings in no folder that it would hold, newest first.
    public var meetings: [UUID]

    public init(name: String, reason: Reason, meetings: [UUID]) {
        self.name = name
        self.reason = reason
        self.meetings = meetings
    }

    /// Why, as the window says it: "Repeats in your calendar", "3 meetings have this name".
    public var reasonText: String {
        let count = meetings.count
        switch reason {
        case .series:
            return count > 1 ? "Repeats in your calendar, \(count) meetings so far" : "Repeats in your calendar"
        case .sameName:
            return "\(count) meetings have this name"
        case .project:
            return "“\(name)” is in the names of \(count) meetings"
        case .company(let domain):
            return "People from \(domain) in \(count) meetings"
        }
    }

    /// What making it does, for the pointer's help: "Makes the folder “Stand-up” and moves 3 meetings into it."
    public var actionText: String {
        let what = meetings.count == 1 ? "this meeting" : "\(meetings.count) meetings"
        return "Makes the folder “\(name)” and moves \(what) into it."
    }
}

extension FolderSuggestions {
    /// The fewest meetings in no folder that share a name or a project's word before a folder is proposed for them.
    static let fewestAlike = 2
    /// The fewest meetings in no folder with people from one company before a folder is proposed for it.
    static let fewestFromCompany = 3
    /// The longest name a proposed folder gets, in characters.
    static let longestName = 40

    /// New folders for the meetings in no folder that `existing` suggests none for, by meeting. In this order: the
    /// times of one repeating calendar event, even one; two or more meetings with the same name; two or more with
    /// a project's name in theirs; three or more with people from one company. A name a folder already has is never
    /// proposed again.
    /// - Parameters:
    ///   - existing: The folders suggested from the meetings in folders, which win.
    ///   - invited: Who each meeting's calendar event invited, without the person signed in.
    ///   - speakers: The names each meeting's call gave its speakers.
    ///   - ownEmail: The person's own address: their company's domain, and their name in it, say nothing of a meeting.
    ///   - skipping: Meetings to leave without one, such as the one being recorded.
    public static func newFolders(
        for meetings: [Meeting],
        folders: [MeetingFolder],
        existing: [UUID: FolderSuggestion],
        invited: [UUID: [CalendarPerson]],
        speakers: [UUID: [String]],
        ownEmail: String? = nil,
        skipping: Set<UUID> = []
    ) -> [UUID: NewFolderSuggestion] {
        let folderIDs = Set(folders.map(\.id))
        var left = meetings
            .filter { meeting in
                meeting.folderID.map(folderIDs.contains) != true && existing[meeting.id] == nil
                    && !skipping.contains(meeting.id) && meeting.state != .recording
            }
            .sorted { $0.startedAt > $1.startedAt }
        guard !left.isEmpty else { return [:] }
        let taken = Set(folders.map { nameKey($0.name) })
        var found: [UUID: NewFolderSuggestion] = [:]

        /// Whether the folder was proposed: never under a name a folder already has.
        @discardableResult
        func propose(_ name: String?, _ reason: NewFolderSuggestion.Reason, for group: [Meeting]) -> Bool {
            guard let name, !taken.contains(nameKey(name)) else { return false }
            let ids = group.map(\.id)
            for id in ids { found[id] = NewFolderSuggestion(name: name, reason: reason, meetings: ids) }
            let done = Set(ids)
            left.removeAll { done.contains($0.id) }
            return true
        }

        // One repeating calendar event: its newest time's name.
        let series = Dictionary(grouping: left.filter { !($0.calendarSeries ?? "").isEmpty }) { $0.calendarSeries ?? "" }
        for group in series.values.sorted(by: { $0[0].startedAt > $1[0].startedAt }) {
            let name = group.lazy.filter { !isUntitled($0) }.compactMap { folderName(fromTitle: $0.title) }.first
            propose(name, .series, for: group)
        }

        // The same name, twice or more.
        let named = Dictionary(grouping: left.filter { isNameworthy(words(of: $0.title)) && !isUntitled($0) }) {
            words(of: $0.title).joined(separator: " ")
        }
        for group in named.values.filter({ $0.count >= fewestAlike }).sorted(by: { $0[0].startedAt > $1[0].startedAt }) {
            propose(folderName(fromTitle: group[0].title), .sameName, for: group)
        }

        // A project's name in theirs.
        let own = ownEmail.flatMap { $0.split(separator: "@").first.map { String($0).lowercased() } }
        var passed: Set<String> = []
        while let project = bestProject(in: left, invited: invited, speakers: speakers, ownName: own, passing: passed) {
            if !propose(project.name, .project, for: project.meetings) { passed.insert(project.word) }
        }

        // People from one company.
        let ownDomain = ownEmail.flatMap(domain(of:))
        var passedCompanies: Set<String> = []
        while true {
            var byDomain: [String: [Meeting]] = [:]
            for meeting in left {
                for company in companies(of: meeting.id, invited: invited, ownDomain: ownDomain)
                where !passedCompanies.contains(company) {
                    byDomain[company, default: []].append(meeting)
                }
            }
            // The company with the most meetings, the first by name of two with as many.
            let best = byDomain.filter { $0.value.count >= fewestFromCompany }
                .max { $0.value.count == $1.value.count ? $0.key > $1.key : $0.value.count < $1.value.count }
            guard let (company, group) = best else { break }
            if !propose(companyName(of: company), .company(domain: company), for: group) { passedCompanies.insert(company) }
        }
        return found
    }

    // MARK: Names

    /// How two folder names are compared: without case, accents or punctuation.
    public static func nameKey(_ name: String) -> String {
        words(of: name).joined(separator: " ")
    }

    /// A title that can name a folder: two words or more, or a word that says what the meeting is about, and not the
    /// name OmanAI gives a call it couldn't name.
    static func isNameworthy(_ words: [String]) -> Bool {
        let title = words.joined(separator: " ")
        guard !title.isEmpty, !untitled.contains(title) else { return false }
        return words.count >= 2 || !telling(words).isEmpty
    }

    /// A folder's name from a meeting's title, without the dates and numbers that tell its times apart: "Design
    /// review (Dec 18)" is "Design review". Nil when nothing is left, or for the name of a call OmanAI couldn't name.
    static func folderName(fromTitle title: String) -> String? {
        var name = title.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        // Brackets that hold a number, such as "(12/18)" or "[#4]".
        name = name.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*\d[^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        let month = "(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\\.?"
        let dated = "(?:\\d{1,4}[/.\\-]\\d{1,2}(?:[/.\\-]\\d{2,4})?|#?\\d+|\\d{1,2}(?:st|nd|rd|th)?\\s+\(month)"
            + "|\(month)\\s+\\d{1,2}(?:st|nd|rd|th)?(?:,?\\s+\\d{4})?)"
        // Dates and numbers at the end, after a separator or not: "Weekly 12/14", "Sync – 18 Dec", "Retro #12". Not
        // the end of "1:1" or "v2.1", which are part of the name.
        name = name.replacingOccurrences(
            of: "(?:\\s*[\\-–—|:·,]?\\s*(?<![\\w:.])\(dated))+\\s*$", with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: " -–—|:·,/"))
        guard isNameworthy(words(of: name)) else { return nil }
        if name.count > longestName {
            let cut = name.prefix(longestName)
            name = cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)
            // A name cut short doesn't end in "with the".
            while let space = name.lastIndex(of: " "),
                  joiningWords.contains(name[name.index(after: space)...].lowercased()) {
                name = String(name[..<space])
            }
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: " -–—|:·,/"))
        }
        return name.isEmpty ? nil : name
    }

    /// A company's name from its domain: "acme.com" and "mail.acme.co.uk" are "Acme".
    static func companyName(of domain: String) -> String? {
        var labels = domain.lowercased().split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return nil }
        labels.removeLast()
        // "co.uk", "com.au": the label before the country is part of its ending.
        if labels.count >= 2, ["co", "com", "org", "net", "ac", "gov", "edu"].contains(labels[labels.count - 1]) {
            labels.removeLast()
        }
        guard let name = labels.last, !name.isEmpty else { return nil }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Words that join others, which a name cut short shouldn't end in.
    static let joiningWords: Set<String> = [
        "a", "about", "an", "and", "at", "for", "from", "in", "of", "on", "or", "our", "the", "to", "with", "your",
    ]

    // MARK: Projects

    /// Months and days, which date a meeting rather than say what it is about.
    static let dateWords: Set<String> = [
        "jan", "january", "feb", "february", "mar", "march", "apr", "april", "may", "jun", "june", "jul", "july",
        "aug", "august", "sep", "sept", "september", "oct", "october", "nov", "november", "dec", "december",
        "mon", "monday", "tue", "tuesday", "wed", "wednesday", "thu", "thursday", "fri", "friday", "sat", "saturday",
        "sun", "sunday", "today", "tomorrow", "week", "month", "year",
    ]

    /// The word most meetings in no folder share in their names, as a project's do, with the run of words around it
    /// that all of them have, such as "Project Atlas". Never a person's name, the person's own, or a date.
    private static func bestProject(
        in meetings: [Meeting], invited: [UUID: [CalendarPerson]], speakers: [UUID: [String]], ownName: String?,
        passing passed: Set<String>
    ) -> (word: String, name: String, meetings: [Meeting])? {
        var byWord: [String: [Meeting]] = [:]
        for meeting in meetings {
            let title = words(of: meeting.title)
            guard isNameworthy(title), !isUntitled(meeting) else { continue }
            let people = Set(personWords(of: meeting.id, invited: invited, speakers: speakers))
            for word in telling(title) where !people.contains(word) && !dateWords.contains(word) && !passed.contains(word) {
                if let ownName, word.count >= 4, ownName.contains(word) { continue }
                byWord[word, default: []].append(meeting)
            }
        }
        var best: (word: String, name: String, meetings: [Meeting], words: Int)?
        for (word, group) in byWord.sorted(by: { $0.key < $1.key }) where group.count >= fewestAlike {
            guard let phrase = sharedRun(around: word, in: group) else { continue }
            let better = best.map { current in
                if group.count != current.meetings.count { return group.count > current.meetings.count }
                if phrase.words != current.words { return phrase.words > current.words }
                return phrase.name.count > current.name.count
            } ?? true
            if better { best = (word, phrase.name, group, phrase.words) }
        }
        return best.map { ($0.word, $0.name, $0.meetings) }
    }

    /// The longest run of words around `word` that every title in `group` has, without the words that only say
    /// what kind of meeting it is at its ends, written as the newest title writes it.
    private static func sharedRun(around word: String, in group: [Meeting]) -> (name: String, words: Int)? {
        let titles = group.map { words(of: $0.title) }
        guard let first = titles.first, let seed = first.firstIndex(of: word) else { return nil }
        func everyoneHas(_ run: ArraySlice<String>) -> Bool {
            titles.allSatisfy { title in
                guard title.count >= run.count else { return false }
                return (0...(title.count - run.count)).contains { Array(title[$0..<($0 + run.count)]) == Array(run) }
            }
        }
        var lower = seed
        var upper = seed + 1
        while lower > 0, everyoneHas(first[(lower - 1)..<upper]) { lower -= 1 }
        while upper < first.count, everyoneHas(first[lower..<(upper + 1)]) { upper += 1 }
        while lower < seed, commonWords.contains(first[lower]) { lower += 1 }
        while upper > seed + 1, commonWords.contains(first[upper - 1]) { upper -= 1 }
        guard let name = originalText(of: lower..<upper, in: group[0].title) else { return nil }
        return (name, upper - lower)
    }

    /// The words at `range` of a title's words, as the title writes them, with what stands between them: words
    /// 0..<3 of "Developer Stand-up: notes" are "Developer Stand-up".
    static func originalText(of range: Range<Int>, in title: String) -> String? {
        var spans: [Range<String.Index>] = []
        var start: String.Index?
        var index = title.startIndex
        while index < title.endIndex {
            let character = title[index]
            if character.isLetter || character.isNumber {
                if start == nil { start = index }
            } else if let begun = start {
                spans.append(begun..<index)
                start = nil
            }
            index = title.index(after: index)
        }
        if let start { spans.append(start..<title.endIndex) }
        // The words that are only numbers, which `words(of:)` leaves out.
        spans.removeAll { title[$0].allSatisfy(\.isNumber) }
        guard range.lowerBound >= 0, range.upperBound <= spans.count, !range.isEmpty else { return nil }
        let text = String(title[spans[range.lowerBound].lowerBound..<spans[range.upperBound - 1].upperBound])
        return text.isEmpty ? nil : text
    }

    /// The words of the names of a meeting's people, which are never a project's.
    private static func personWords(
        of id: UUID, invited: [UUID: [CalendarPerson]], speakers: [UUID: [String]]
    ) -> [String] {
        let names = (invited[id] ?? []).flatMap { person -> [String] in
            let local = person.email.split(separator: "@").first.map(String.init) ?? ""
            return [person.name ?? "", local]
        } + (speakers[id] ?? [])
        return names.flatMap { words(of: $0) }
    }

    /// The companies of a meeting's invited people, by domain: not the person's own, and not free mail.
    private static func companies(of id: UUID, invited: [UUID: [CalendarPerson]], ownDomain: String?) -> Set<String> {
        Set((invited[id] ?? []).compactMap { person in
            guard let company = domain(of: person.email), company != ownDomain, !freeMail.contains(company),
                  !company.hasSuffix("calendar.google.com")
            else { return nil }
            return company
        })
    }
}
