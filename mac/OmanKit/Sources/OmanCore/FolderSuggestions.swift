import Foundation

/// A folder proposed for a meeting in none, and why. It comes from the meetings already in folders, on this Mac, and
/// is only ever shown: nothing files a meeting but the person.
public struct FolderSuggestion: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// The meeting's calendar event repeats, and `count` of its other times are in the folder.
        case series(count: Int)
        /// Mostly the same people were in `count` of the folder's meetings.
        case people(count: Int)
        /// People from the same company, by the domain of their email, were in `count` of the folder's meetings.
        case company(domain: String, count: Int)
        /// `count` of the folder's meetings are named like it.
        case name(count: Int)
        /// The folder's name is in the meeting's.
        case folderName
    }

    public var folderID: UUID
    public var reason: Reason

    public init(folderID: UUID, reason: Reason) {
        self.folderID = folderID
        self.reason = reason
    }
}

extension FolderSuggestion {
    /// Why the folder is suggested, as the window says it: "Same people as 6 meetings in Clients", or with `there`,
    /// beside something that already names the folder, "Same people as 6 meetings there".
    public func reasonText(folderName: String, there: Bool = false) -> String {
        let place = there ? "there" : "in \(folderName)"
        switch reason {
        case .series(let count): return "Same calendar series as \(Self.meetings(count)) \(place)"
        case .people(let count): return "Same people as \(Self.meetings(count)) \(place)"
        case .company(let domain, let count): return "People from \(domain), like \(Self.meetings(count)) \(place)"
        case .name(let count): return "Named like \(Self.meetings(count)) \(place)"
        case .folderName: return "Has “\(folderName)” in its name"
        }
    }

    private static func meetings(_ count: Int) -> String {
        count == 1 ? "1 meeting" : "\(count.formatted()) meetings"
    }
}

/// Works out a folder for each meeting in none, from the meetings in folders, in this order: the same calendar series,
/// mostly the same people, people from the same company, then a name like theirs or the folder's name in its own.
/// Where the meetings point to several folders and none clearly holds the most, a rule finds nothing and the next one
/// is tried; when no rule finds a folder, there is no suggestion.
public enum FolderSuggestions {
    /// The suggestions for the meetings in no folder, or in a folder no longer there, by meeting.
    /// - Parameters:
    ///   - invited: Who each meeting's calendar event invited, without the person signed in.
    ///   - speakers: The names each meeting's call gave its speakers, for a meeting with nobody invited.
    ///   - ownEmail: The person's own address. Their company's domain says nothing of a meeting.
    ///   - skipping: Meetings to leave without one, such as the one being recorded.
    public static func suggestions(
        for meetings: [Meeting],
        folders: [MeetingFolder],
        invited: [UUID: [CalendarPerson]],
        speakers: [UUID: [String]],
        ownEmail: String? = nil,
        skipping: Set<UUID> = []
    ) -> [UUID: FolderSuggestion] {
        let folderIDs = Set(folders.map(\.id))
        let filed = meetings.filter { $0.folderID.map(folderIDs.contains) == true }
        let unfiled = meetings.filter {
            $0.folderID.map(folderIDs.contains) != true && !skipping.contains($0.id) && $0.state != .recording
        }
        // A folder with no meetings yet can still be named in a meeting's title.
        guard !folders.isEmpty, !unfiled.isEmpty else { return [:] }
        let index = Index(
            filed: filed, folders: folders, invited: invited, speakers: speakers,
            ownDomain: ownEmail.flatMap(domain(of:))
        )
        var found: [UUID: FolderSuggestion] = [:]
        for meeting in unfiled {
            if let suggestion = index.suggestion(for: meeting) { found[meeting.id] = suggestion }
        }
        return found
    }

    // MARK: Words

    /// A title's words as the name rule compares them: lower case, without accents or punctuation, and without
    /// numbers, which are most often dates.
    static func words(of title: String) -> [String] {
        title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { word in !word.allSatisfy(\.isNumber) }
    }

    /// Words that say what kind of meeting it is, not what it is about, so two titles sharing one aren't alike.
    static let commonWords: Set<String> = [
        "about", "agenda", "all", "and", "brainstorm", "call", "calls", "catch", "catchup", "chat", "check", "daily",
        "demo", "discussion", "follow", "followup", "for", "from", "google", "hands", "huddle", "intro",
        "introduction", "kick", "kickoff", "meet", "meeting", "meetings", "memo", "microsoft", "monthly", "new",
        "off", "one", "our", "plan", "planning", "quarterly", "quick", "recording", "retro", "retrospective", "review",
        "session", "stand", "standup", "status", "sync", "talk", "teams", "the", "this", "time", "untitled", "update",
        "updates", "voice", "webex", "weekly", "with", "workshop", "zoom", "your",
    ]

    /// The words of a title that can say which folder it belongs in.
    static func telling(_ words: [String]) -> Set<String> {
        Set(words.filter { $0.count >= 3 && !commonWords.contains($0) })
    }

    /// Whether a meeting still has the name OmanAI gave it for want of one, such as "Safari call" for a call in a
    /// browser that nothing named.
    static func isUntitled(_ meeting: Meeting) -> Bool {
        meeting.title == (meeting.app ?? .mac).untitledCall
    }

    /// The names OmanAI gives a call it couldn't name, which say nothing of what it was.
    static let untitled: Set<String> = Set(
        ([MeetingApp.meet, .teams, .zoom, .slack, .faceTime, .webex, .mac] + CallApps.callApps.map { $0.app })
            .map { words(of: $0.untitledCall).joined(separator: " ") }
    )

    // MARK: Companies

    /// Domains of mail anyone can have, which say nothing of a company.
    static let freeMail: Set<String> = [
        "126.com", "163.com", "aol.com", "fastmail.com", "gmail.com", "gmx.com", "gmx.de", "gmx.net", "googlemail.com",
        "hey.com", "hotmail.com", "icloud.com", "live.com", "mac.com", "mail.ru", "me.com", "msn.com", "outlook.com",
        "pm.me", "proton.me", "protonmail.com", "qq.com", "web.de", "yahoo.com", "yandex.com", "yandex.ru",
        "ymail.com", "zoho.com",
    ]

    static func domain(of email: String) -> String? {
        let parts = email.lowercased().split(separator: "@")
        guard parts.count == 2, parts[1].contains(".") else { return nil }
        return String(parts[1])
    }

    // MARK: The meetings in folders

    /// What the meetings in folders say, gathered once for all the meetings in none.
    private struct Index {
        let invited: [UUID: [CalendarPerson]]
        let speakers: [UUID: [String]]
        let ownDomain: String?
        /// Each folder's name as words, longest first.
        let folderNames: [(id: UUID, words: [String])]
        /// The folder each filed meeting is in.
        var folderOf: [UUID: UUID] = [:]
        var series: [String: [UUID]] = [:]
        /// The keys of each filed meeting's people, and how many people.
        var keys: [UUID: Set<String>] = [:]
        var peopleCount: [UUID: Int] = [:]
        var byKey: [String: [UUID]] = [:]
        var byDomain: [String: [UUID]] = [:]
        var byTitle: [String: [UUID]] = [:]
        var byWord: [String: [UUID]] = [:]

        init(
            filed meetings: [Meeting], folders: [MeetingFolder], invited: [UUID: [CalendarPerson]],
            speakers: [UUID: [String]], ownDomain: String?
        ) {
            self.invited = invited
            self.speakers = speakers
            self.ownDomain = ownDomain
            folderNames = folders.map { (id: $0.id, words: FolderSuggestions.words(of: $0.name)) }
                .filter { !$0.words.isEmpty }
                .sorted { $0.words.count > $1.words.count }
            for meeting in meetings {
                guard let folder = meeting.folderID else { continue }
                folderOf[meeting.id] = folder
                if let series = meeting.calendarSeries, !series.isEmpty {
                    self.series[series, default: []].append(meeting.id)
                }
                let people = people(of: meeting.id)
                let union = people.reduce(into: Set<String>()) { $0.formUnion($1) }
                keys[meeting.id] = union
                peopleCount[meeting.id] = people.count
                for key in union { byKey[key, default: []].append(meeting.id) }
                for domain in companies(of: meeting.id) { byDomain[domain, default: []].append(meeting.id) }
                guard !FolderSuggestions.isUntitled(meeting) else { continue }
                let words = FolderSuggestions.words(of: meeting.title)
                let title = words.joined(separator: " ")
                if !title.isEmpty, !FolderSuggestions.untitled.contains(title) {
                    byTitle[title, default: []].append(meeting.id)
                }
                for word in FolderSuggestions.telling(words) { byWord[word, default: []].append(meeting.id) }
            }
        }

        func suggestion(for meeting: Meeting) -> FolderSuggestion? {
            bySeries(meeting) ?? byPeople(meeting) ?? byCompany(meeting) ?? byName(meeting)
        }

        // MARK: The rules

        private func bySeries(_ meeting: Meeting) -> FolderSuggestion? {
            guard let series = meeting.calendarSeries, !series.isEmpty,
                  let winner = clearWinner(self.series[series] ?? [])
            else { return nil }
            return FolderSuggestion(folderID: winner.folder, reason: .series(count: winner.count))
        }

        /// Meetings count as having the same people when two in three of the larger meeting's people were in both.
        private func byPeople(_ meeting: Meeting) -> FolderSuggestion? {
            let people = people(of: meeting.id)
            guard !people.isEmpty else { return nil }
            let candidates = Set(people.flatMap { person in person.flatMap { byKey[$0] ?? [] } })
            let alike = candidates.filter { id in
                guard let others = keys[id], let count = peopleCount[id], count > 0 else { return false }
                let shared = people.filter { !$0.isDisjoint(with: others) }.count
                return shared * 3 >= max(people.count, count) * 2
            }
            guard let winner = clearWinner(Array(alike)) else { return nil }
            return FolderSuggestion(folderID: winner.folder, reason: .people(count: winner.count))
        }

        /// A company's meetings can be in several folders, so one folder must hold two in three of them.
        private func byCompany(_ meeting: Meeting) -> FolderSuggestion? {
            let companies = companies(of: meeting.id)
            guard !companies.isEmpty else { return nil }
            let meetings = Set(companies.flatMap { byDomain[$0] ?? [] })
            guard let winner = clearWinner(Array(meetings), share: 2.0 / 3.0) else { return nil }
            // Named by the company with the most meetings in the folder, the first by name of two with as many.
            var named: (domain: String, count: Int)?
            for domain in companies.sorted() {
                let count = (byDomain[domain] ?? []).filter { folderOf[$0] == winner.folder }.count
                if count > (named?.count ?? 0) { named = (domain, count) }
            }
            guard let named else { return nil }
            return FolderSuggestion(folderID: winner.folder, reason: .company(domain: named.domain, count: winner.count))
        }

        /// The same title, then the folder's name in the title, then a word of the title that only one folder's
        /// meetings have.
        private func byName(_ meeting: Meeting) -> FolderSuggestion? {
            let words = FolderSuggestions.words(of: meeting.title)
            let title = words.joined(separator: " ")
            guard !title.isEmpty, !FolderSuggestions.untitled.contains(title), !FolderSuggestions.isUntitled(meeting)
            else { return nil }
            if let winner = clearWinner(byTitle[title] ?? []) {
                return FolderSuggestion(folderID: winner.folder, reason: .name(count: winner.count))
            }
            if let folder = folderNamed(in: words) {
                return FolderSuggestion(folderID: folder, reason: .folderName)
            }
            var pointed: [UUID: Set<UUID>] = [:]
            for word in FolderSuggestions.telling(words) {
                let meetings = byWord[word] ?? []
                let folders = Set(meetings.compactMap { folderOf[$0] })
                guard folders.count == 1, let folder = folders.first else { continue }
                pointed[folder, default: []].formUnion(meetings)
            }
            guard pointed.count == 1, let only = pointed.first else { return nil }
            return FolderSuggestion(folderID: only.key, reason: .name(count: only.value.count))
        }

        /// The folder whose whole name is in the title's words, the longest name where several are.
        private func folderNamed(in words: [String]) -> UUID? {
            let found = folderNames.filter { folder in
                // "Hiring" is in "Hiring sync", but "Team" isn't in "Teamwork".
                guard folder.words.count <= words.count, folder.words.joined().count >= 3 else { return false }
                return (0...(words.count - folder.words.count)).contains { start in
                    Array(words[start..<(start + folder.words.count)]) == folder.words
                }
            }
            guard let longest = found.first else { return nil }
            // Two names as long as each other leave it open.
            if found.dropFirst().contains(where: { $0.words.count == longest.words.count }) { return nil }
            return longest.id
        }

        // MARK: Parts

        /// The folder holding more than `share` of these meetings, and how many it holds.
        private func clearWinner(_ meetings: [UUID], share: Double = 0.5) -> (folder: UUID, count: Int)? {
            var counts: [UUID: Int] = [:]
            for id in meetings { if let folder = folderOf[id] { counts[folder, default: 0] += 1 } }
            let total = counts.values.reduce(0, +)
            guard let best = counts.max(by: { $0.value < $1.value }), best.value > 0,
                  Double(best.value) > Double(total) * share
            else { return nil }
            return (best.key, best.value)
        }

        /// A meeting's people, each as the keys that can find them: those invited by address and by name, else the
        /// speakers the call named.
        private func people(of id: UUID) -> [Set<String>] {
            if let people = invited[id], !people.isEmpty {
                return people.map { person in
                    var keys: Set<String> = ["e:" + person.email.lowercased()]
                    if let name = person.name.flatMap(Self.nameKey) { keys.insert(name) }
                    return keys
                }
            }
            return Set((speakers[id] ?? []).compactMap(Self.nameKey)).map { [$0] }
        }

        private static func nameKey(_ name: String) -> String? {
            let words = FolderSuggestions.words(of: name)
            return words.isEmpty ? nil : "n:" + words.joined(separator: " ")
        }

        /// The companies of a meeting's invited people, by domain: not the person's own, and not free mail.
        private func companies(of id: UUID) -> Set<String> {
            Set((invited[id] ?? []).compactMap { person in
                guard let company = FolderSuggestions.domain(of: person.email), company != ownDomain,
                      !FolderSuggestions.freeMail.contains(company), !company.hasSuffix("calendar.google.com")
                else { return nil }
                return company
            })
        }
    }
}
