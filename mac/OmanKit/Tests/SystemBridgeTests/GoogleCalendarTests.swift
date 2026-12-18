import Foundation
import Testing
@testable import OmanCore
@testable import SystemBridge

/// Answers Google's endpoints for one test: each session carries its test's ID, so tests can run side by side.
final class GoogleStub: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest, String) -> (status: Int, body: String)

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]
    nonisolated(unsafe) private static var seen: [String: [(request: URLRequest, body: String)]] = [:]

    static func session(_ handler: @escaping Handler) -> (session: URLSession, id: String) {
        let id = UUID().uuidString
        lock.withLock { handlers[id] = handler }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GoogleStub.self]
        configuration.httpAdditionalHeaders = ["X-Stub": id]
        return (URLSession(configuration: configuration), id)
    }

    static func requests(_ id: String) -> [(request: URLRequest, body: String)] {
        lock.withLock { seen[id] ?? [] }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: "X-Stub") ?? ""
        let body = String(decoding: Self.body(of: request), as: UTF8.self)
        let handler = Self.lock.withLock {
            Self.seen[id, default: []].append((request, body))
            return Self.handlers[id]
        }
        let reply: (status: Int, body: String) = handler?(request, body) ?? (500, "{}")
        guard let url = request.url,
              let response = HTTPURLResponse(
                  url: url, statusCode: reply.status, httpVersion: "HTTP/1.1",
                  headerFields: ["Content-Type": "application/json"]
              )
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(contentsOf: buffer[0..<count])
        }
        return data
    }
}

/// The Keychain item, in memory.
final class MemorySecret: SecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    init(_ data: Data? = nil) {
        self.data = data
    }

    var stored: Data? { lock.withLock { data } }

    func load() throws -> Data? { lock.withLock { data } }
    func save(_ data: Data) throws { lock.withLock { self.data = data } }
    func delete() throws { lock.withLock { data = nil } }
}

@Suite struct GoogleCalendarTests {
    private static let signIn = GoogleCalendar.StoredSignIn(
        refreshToken: "1//refresh", email: "sam@example.com",
        scopes: [GoogleCalendar.eventsScope, GoogleCalendar.calendarListScope]
    )

    private func secret(_ signIn: GoogleCalendar.StoredSignIn? = signIn) throws -> MemorySecret {
        try MemorySecret(signIn.map { try JSONEncoder().encode($0) })
    }

    private static let token = #"{"access_token": "ya29.access", "expires_in": 3599, "token_type": "Bearer"}"#

    @Test func googlesPageAsksOnlyToReadAndComesBackToOmanAI() throws {
        let url = try #require(GoogleCalendar.authorizationURL(challenge: "challenge", state: "state"))
        let items = Dictionary(
            uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .map { ($0.name, $0.value ?? "") }
        )
        #expect(url.host == "accounts.google.com")
        #expect(items["client_id"] == GoogleCalendar.clientID)
        #expect(items["redirect_uri"] == "com.googleusercontent.apps.830369802702-augn1cok02e3r9ahr7u4vvv82jflg36n:/oauth2redirect")
        #expect(items["scope"] == "https://www.googleapis.com/auth/calendar.events.readonly "
            + "https://www.googleapis.com/auth/calendar.calendarlist.readonly")
        #expect(items["response_type"] == "code")
        #expect(items["code_challenge"] == "challenge")
        #expect(items["code_challenge_method"] == "S256")
        #expect(items["state"] == "state")
        #expect(items["client_secret"] == nil)
    }

    @Test func theChallengeIsTheStandardsOwn() {
        // RFC 7636, appendix B.
        #expect(GoogleCalendar.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
            == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func googlesAnswerCountsOnlyWithItsState() throws {
        let scheme = GoogleCalendar.redirectScheme
        let good = try #require(URL(string: "\(scheme):/oauth2redirect?state=abc&code=4/xyz&scope=x"))
        #expect(try GoogleCalendar.code(from: good, state: "abc") == "4/xyz")
        #expect(throws: CalendarProblem.self) { try GoogleCalendar.code(from: good, state: "other") }
        let denied = try #require(URL(string: "\(scheme):/oauth2redirect?state=abc&error=access_denied"))
        #expect(throws: CalendarProblem.cancelled) { try GoogleCalendar.code(from: denied, state: "abc") }
    }

    @Test func eventsAreReadAsMeetingsUseThem() throws {
        let json = """
            {"summary": "sam@example.com", "items": [
              {"id": "meet", "status": "confirmed", "summary": "Sprint review",
               "start": {"dateTime": "2026-12-16T16:00:00+01:00"}, "end": {"dateTime": "2026-12-16T16:30:00+01:00"},
               "hangoutLink": "https://meet.google.com/abc-defg-hij",
               "attendees": [
                 {"email": "sam@example.com", "self": true, "responseStatus": "accepted"},
                 {"email": "dana@example.com", "displayName": "Dana Lee", "responseStatus": "accepted"},
                 {"email": "alex@example.com", "responseStatus": "needsAction"},
                 {"email": "lee@example.com", "responseStatus": "declined"},
                 {"email": "room@resource.calendar.google.com", "resource": true}
               ]},
              {"id": "allday", "summary": "Holiday", "start": {"date": "2026-12-17"}, "end": {"date": "2026-12-18"}},
              {"id": "gone", "status": "cancelled", "summary": "Moved",
               "start": {"dateTime": "2026-12-16T10:00:00Z"}, "end": {"dateTime": "2026-12-16T10:30:00Z"}},
              {"id": "no", "summary": "Declined",
               "start": {"dateTime": "2026-12-16T11:00:00Z"}, "end": {"dateTime": "2026-12-16T11:30:00Z"},
               "attendees": [{"email": "sam@example.com", "self": true, "responseStatus": "declined"}]},
              {"id": "focus", "summary": "Focus time", "eventType": "focusTime",
               "start": {"dateTime": "2026-12-16T12:00:00Z"}, "end": {"dateTime": "2026-12-16T13:00:00Z"}},
              {"id": "teams", "summary": "Vendor call",
               "start": {"dateTime": "2026-12-16T14:00:00.000Z"}, "end": {"dateTime": "2026-12-16T15:00:00.000Z"},
               "description": "<p>Join: <a href=\\"https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc%40thread.v2/0?context=x\\">Join the meeting now</a></p> https://teams.microsoft.com/l/channel/general"},
              {"id": "zoom", "summary": "Contract call", "recurringEventId": "contracts",
               "start": {"dateTime": "2026-12-16T17:00:00Z"}, "end": {"dateTime": "2026-12-16T17:45:00Z"},
               "conferenceData": {"entryPoints": [{"entryPointType": "phone", "uri": "tel:+1-555"},
                                                  {"entryPointType": "video", "uri": "https://us02web.zoom.us/j/123456"}]}},
              {"id": "lunch", "start": {"dateTime": "2026-12-16T12:00:00Z"}, "end": {"dateTime": "2026-12-16T13:00:00Z"},
               "location": "The cafe"}
            ]}
            """
        let reply = try JSONDecoder().decode(EventsReply.self, from: Data(json.utf8))
        let events = reply.items.compactMap { GoogleCalendar.event(from: $0, calendarID: "primary") }
        #expect(events.map(\.id) == ["meet", "teams", "zoom", "lunch"])

        let meet = events[0]
        #expect(meet.title == "Sprint review")
        #expect(meet.start == Date(timeIntervalSince1970: 1_797_433_200))
        #expect(meet.end.timeIntervalSince(meet.start) == 1_800)
        #expect(meet.people == [
            CalendarPerson(name: "Dana Lee", email: "dana@example.com"),
            CalendarPerson(name: nil, email: "alex@example.com"),
        ])
        #expect(meet.callApp == .meet)
        #expect(events[1].callApp == .teams)
        #expect(events[1].callLink?.absoluteString.hasPrefix("https://teams.microsoft.com/l/meetup-join/") == true)
        #expect(events[2].callLink?.absoluteString == "https://us02web.zoom.us/j/123456")
        // One time of a repeating event knows the repeating one; the others don't repeat.
        #expect(events[2].seriesID == "contracts")
        #expect(events[0].seriesID == nil)
        #expect(events[3].title.isEmpty)
        #expect(events[3].callLink == nil)
    }

    @Test func theSignInFetchesAccessThenTheEvents() async throws {
        let (session, id) = GoogleStub.session { request, _ in
            if request.url?.host == "oauth2.googleapis.com" { return (200, Self.token) }
            return (200, #"{"items": [{"id": "a", "summary": "Stand-up", "start": {"dateTime": "2026-12-21T09:30:00Z"}, "end": {"dateTime": "2026-12-21T09:45:00Z"}, "hangoutLink": "https://meet.google.com/abc-defg-hij"}]}"#)
        }
        let calendar = GoogleCalendar(secrets: try secret(), session: session)
        #expect(calendar.account() == CalendarAccount(email: "sam@example.com"))

        let start = Date(timeIntervalSince1970: 1_797_000_000)
        let events = try await calendar.events(in: [], from: start, to: start.addingTimeInterval(3_600))
        #expect(events.map(\.title) == ["Stand-up"])
        _ = try await calendar.events(in: [], from: start, to: start.addingTimeInterval(3_600))

        let requests = GoogleStub.requests(id)
        // The access is fetched once and used for both readings.
        #expect(requests.count == 3)
        #expect(requests[0].request.httpMethod == "POST")
        #expect(requests[0].body.contains("grant_type=refresh_token"))
        #expect(requests[0].body.contains("refresh_token=1%2F%2Frefresh"))
        #expect(!requests[0].body.contains("client_secret"))
        let read = requests[1].request
        #expect(read.url?.path == "/calendar/v3/calendars/primary/events")
        #expect(read.value(forHTTPHeaderField: "Authorization") == "Bearer ya29.access")
        let query = URLComponents(url: try #require(read.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(URLQueryItem(name: "singleEvents", value: "true")))
        #expect(query.contains(URLQueryItem(name: "timeMin", value: "2026-12-11T14:40:00Z")))
    }

    @Test func aCheckForChangesAsksForOneEventChangedSinceIncludingDeletedOnes() async throws {
        let (session, id) = GoogleStub.session { request, _ in
            if request.url?.host == "oauth2.googleapis.com" { return (200, Self.token) }
            if request.url?.path.contains("/quiet@group") == true { return (200, "{}") }
            if request.url?.path.contains("/gone@group") == true {
                return (404, #"{"error": {"message": "Not Found", "errors": [{"reason": "notFound"}]}}"#)
            }
            return (200, #"{"items": [{"id": "cancelled-standup"}]}"#)
        }
        let calendar = GoogleCalendar(secrets: try secret(), session: session)
        let since = Date(timeIntervalSince1970: 1_797_000_000)
        #expect(try await calendar.changes(in: ["quiet@group.calendar.google.com"], since: since) == false)
        #expect(try await calendar.changes(in: ["gone@group.calendar.google.com", "quiet@group.calendar.google.com"], since: since) == false)
        #expect(try await calendar.changes(in: ["quiet@group.calendar.google.com", "work@group.calendar.google.com"], since: since))
        #expect(try await calendar.changes(in: [], since: since))

        let checks = GoogleStub.requests(id).filter { $0.request.url?.host != "oauth2.googleapis.com" }
        let last = try #require(checks.last?.request.url)
        #expect(last.path == "/calendar/v3/calendars/primary/events")
        let query = URLComponents(url: last, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(URLQueryItem(name: "updatedMin", value: "2026-12-11T14:40:00Z")))
        #expect(query.contains(URLQueryItem(name: "showDeleted", value: "true")))
        #expect(query.contains(URLQueryItem(name: "maxResults", value: "1")))
        #expect(query.contains(URLQueryItem(name: "fields", value: "items(id)")))
    }

    @Test func aSignInGoogleEndedSignsOut() async throws {
        let (session, _) = GoogleStub.session { _, _ in (400, #"{"error": "invalid_grant"}"#) }
        let secret = try secret()
        let calendar = GoogleCalendar(secrets: secret, session: session)
        await #expect(throws: CalendarProblem.signedOut) {
            try await calendar.events(in: [], from: Date(), to: Date().addingTimeInterval(60))
        }
        #expect(secret.stored == nil)
        #expect(calendar.account() == nil)
    }

    @Test func aCalendarThatIsGoneIsSkipped() async throws {
        let (session, _) = GoogleStub.session { request, _ in
            if request.url?.host == "oauth2.googleapis.com" { return (200, Self.token) }
            if request.url?.path.contains("/gone@group") == true {
                return (404, #"{"error": {"message": "Not Found", "errors": [{"reason": "notFound"}]}}"#)
            }
            return (200, #"{"items": [{"id": "b", "summary": "Family dinner", "start": {"dateTime": "2026-12-21T18:00:00Z"}, "end": {"dateTime": "2026-12-21T19:00:00Z"}}]}"#)
        }
        let calendar = GoogleCalendar(secrets: try secret(), session: session)
        let events = try await calendar.events(
            in: ["gone@group.calendar.google.com", "family@group.calendar.google.com"],
            from: Date(), to: Date().addingTimeInterval(60)
        )
        #expect(events.map(\.calendarID) == ["family@group.calendar.google.com"])
    }

    @Test func anotherErrorIsSaidInGooglesWords() async throws {
        let (session, _) = GoogleStub.session { request, _ in
            if request.url?.host == "oauth2.googleapis.com" { return (200, Self.token) }
            return (500, #"{"error": {"message": "Backend Error", "errors": [{"reason": "backendError"}]}}"#)
        }
        let calendar = GoogleCalendar(secrets: try secret(), session: session)
        await #expect(throws: CalendarProblem.failed("Google Calendar said: Backend Error")) {
            try await calendar.events(in: [], from: Date(), to: Date().addingTimeInterval(60))
        }
    }

    @Test func calendarsPutTheAccountsOwnFirstAndLeaveHiddenOnesOut() async throws {
        let (session, id) = GoogleStub.session { request, _ in
            if request.url?.host == "oauth2.googleapis.com" { return (200, Self.token) }
            return (200, """
                {"items": [
                  {"id": "family@group.calendar.google.com", "summary": "Family"},
                  {"id": "sam@example.com", "summary": "sam@example.com", "primary": true},
                  {"id": "work@group.calendar.google.com", "summary": "Team", "summaryOverride": "Work"},
                  {"id": "old@group.calendar.google.com", "summary": "Old", "hidden": true}
                ]}
                """)
        }
        let calendar = GoogleCalendar(secrets: try secret(), session: session)
        let calendars = try await calendar.calendars()
        #expect(calendars.map(\.name) == ["sam@example.com", "Family", "Work"])
        #expect(calendars.first?.isPrimary == true)
        #expect(GoogleStub.requests(id).last?.request.url?.path == "/calendar/v3/users/me/calendarList")
    }

    @Test func withoutTheListOnlyTheAccountsOwnCalendarIsOffered() async throws {
        let narrow = GoogleCalendar.StoredSignIn(refreshToken: "1//r", email: nil, scopes: [GoogleCalendar.eventsScope])
        let calendar = GoogleCalendar(secrets: try secret(narrow))
        let calendars = try await calendar.calendars()
        #expect(calendars == [CalendarInfo(id: "primary", name: "Your calendar", isPrimary: true)])
    }

    @Test func signingOutForgetsAndEndsTheSignInAtGoogle() async throws {
        let (session, id) = GoogleStub.session { _, _ in (200, "{}") }
        let secret = try secret()
        let calendar = GoogleCalendar(secrets: secret, session: session)
        await calendar.signOut()
        #expect(secret.stored == nil)
        #expect(calendar.account() == nil)
        let revoke = try #require(GoogleStub.requests(id).first)
        #expect(revoke.request.url?.absoluteString == "https://oauth2.googleapis.com/revoke")
        #expect(revoke.body == "token=1%2F%2Frefresh")
    }

    @Test func formsAreWrittenAsGoogleReadsThem() {
        #expect(GoogleCalendar.formBody(["b": "x y/z", "a": "1"]) == "a=1&b=x%20y%2Fz")
    }
}
