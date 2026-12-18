import AppKit
import AuthenticationServices
import CryptoKit
import Foundation
import OmanCore

/// Google Calendar, read only, over HTTPS with no Google library. Signing in opens Google's page, which macOS shows in
/// Safari or a sheet; the sign-in is kept in the Keychain, and an hour's access is fetched with it when needed.
public final class GoogleCalendar: CalendarProviding, @unchecked Sendable {
    /// OmanAI's client in its Google Cloud project: an iOS client, which has no secret, as for any app on a device.
    public static let clientID = "830369802702-augn1cok02e3r9ahr7u4vvv82jflg36n.apps.googleusercontent.com"
    static let eventsScope = "https://www.googleapis.com/auth/calendar.events.readonly"
    static let calendarListScope = "https://www.googleapis.com/auth/calendar.calendarlist.readonly"

    /// Google sends its answer to the client ID turned around, which the sign-in session catches.
    static var redirectScheme: String { clientID.split(separator: ".").reversed().joined(separator: ".") }
    static var redirectURI: String { "\(redirectScheme):/oauth2redirect" }

    private static let authorizationEndpoint = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")
    private static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")
    private static let revokeEndpoint = URL(string: "https://oauth2.googleapis.com/revoke")
    private static let apiBase = "https://www.googleapis.com/calendar/v3/"

    /// What the Keychain keeps.
    struct StoredSignIn: Codable, Equatable {
        var refreshToken: String
        var email: String?
        var scopes: [String]
    }

    private struct Access {
        let token: String
        let expires: Date
    }

    private let secrets: any SecretStoring
    private let session: URLSession
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var stored: StoredSignIn?
    private var didLoad = false
    private var access: Access?

    public init(secrets: any SecretStoring, session: URLSession = .shared, now: @escaping @Sendable () -> Date = Date.init) {
        self.secrets = secrets
        self.session = session
        self.now = now
    }

    // MARK: Signing in

    public func account() -> CalendarAccount? {
        storedSignIn().map { CalendarAccount(email: $0.email) }
    }

    @MainActor
    public func signIn() async throws -> CalendarAccount {
        let verifier = Self.randomText(bytes: 32)
        let state = Self.randomText(bytes: 16)
        guard let url = Self.authorizationURL(challenge: Self.challenge(for: verifier), state: state) else {
            throw CalendarProblem.failed("OmanAI couldn't open Google's page.")
        }
        let callback = try await GoogleSignInPage().present(url, scheme: Self.redirectScheme)
        let code = try Self.code(from: callback, state: state)
        let reply = try await token([
            "client_id": Self.clientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": Self.redirectURI,
        ])
        guard let refreshToken = reply.refreshToken else {
            throw CalendarProblem.failed("Google didn't let OmanAI stay signed in. Try again.")
        }
        let scopes = reply.scope?.split(separator: " ").map(String.init) ?? [Self.eventsScope]
        guard scopes.contains(Self.eventsScope) else {
            await revoke(refreshToken)
            throw CalendarProblem.eventsNotAllowed
        }
        lock.withLock { access = Access(token: reply.accessToken, expires: now().addingTimeInterval(reply.lifetime)) }
        var signIn = StoredSignIn(refreshToken: refreshToken, email: nil, scopes: scopes)
        signIn.email = await email(listing: scopes.contains(Self.calendarListScope))
        do {
            try secrets.save(JSONEncoder().encode(signIn))
        } catch {
            await revoke(refreshToken)
            throw CalendarProblem.failed("OmanAI couldn't keep the sign-in in the Keychain: \(error.localizedDescription)")
        }
        lock.withLock {
            stored = signIn
            didLoad = true
        }
        return CalendarAccount(email: signIn.email)
    }

    public func signOut() async {
        let refreshToken = storedSignIn()?.refreshToken
        forget()
        if let refreshToken { await revoke(refreshToken) }
    }

    /// The page Google shows: which account, then what OmanAI may see.
    static func authorizationURL(challenge: String, state: String) -> URL? {
        guard let endpoint = authorizationEndpoint,
              var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        else { return nil }
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: [eventsScope, calendarListScope].joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "prompt", value: "select_account consent"),
        ]
        return components.url
    }

    /// The code in Google's answer, once its state is the one sent.
    static func code(from callback: URL, state: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { throw CalendarProblem.failed("Google's answer didn't match. Try again.") }
        if let error = value("error") {
            throw error == "access_denied" ? CalendarProblem.cancelled : CalendarProblem.failed("Google said: \(error).")
        }
        guard let code = value("code"), !code.isEmpty else { throw CalendarProblem.failed("Google sent no sign-in.") }
        return code
    }

    /// PKCE's challenge: the verifier's SHA-256, as URL-safe Base64 without padding.
    static func challenge(for verifier: String) -> String {
        urlSafe(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func randomText(bytes: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        return urlSafe(Data((0..<bytes).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    private static func urlSafe(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: Reading the calendar

    public func calendars() async throws -> [CalendarInfo] {
        guard let signIn = storedSignIn() else { throw CalendarProblem.signedOut }
        guard signIn.scopes.contains(Self.calendarListScope) else {
            return [CalendarInfo(id: "primary", name: signIn.email ?? "Your calendar", isPrimary: true)]
        }
        let list: CalendarListReply = try await get(
            "users/me/calendarList", query: [URLQueryItem(name: "maxResults", value: "250")]
        )
        let shown = list.items.filter { $0.hidden != true && $0.deleted != true }
        let calendars = shown.map { entry in
            CalendarInfo(id: entry.id, name: entry.summaryOverride ?? entry.summary ?? entry.id, isPrimary: entry.primary == true)
        }
        return calendars.filter(\.isPrimary) + calendars.filter { !$0.isPrimary }
    }

    public func events(in calendars: [String], from start: Date, to end: Date) async throws -> [CalendarEvent] {
        var events: [CalendarEvent] = []
        for calendar in calendars.isEmpty ? ["primary"] : calendars {
            do {
                events += try await self.events(inCalendar: calendar, from: start, to: end)
            } catch GoogleCalendarError.notFound {
                // A calendar removed, or unshared, since it was chosen.
                continue
            }
        }
        return events.sorted { $0.start < $1.start }
    }

    private func events(inCalendar calendar: String, from start: Date, to end: Date) async throws -> [CalendarEvent] {
        let times = ISO8601DateFormatter()
        var events: [CalendarEvent] = []
        var page: String?
        // Two pages of 250 are more than a week of anyone's calls.
        for _ in 0..<2 {
            var query = [
                URLQueryItem(name: "singleEvents", value: "true"),
                URLQueryItem(name: "orderBy", value: "startTime"),
                URLQueryItem(name: "timeMin", value: times.string(from: start)),
                URLQueryItem(name: "timeMax", value: times.string(from: end)),
                URLQueryItem(name: "maxResults", value: "250"),
            ]
            if let page { query.append(URLQueryItem(name: "pageToken", value: page)) }
            let reply: EventsReply = try await get("calendars/\(Self.pathPart(calendar))/events", query: query)
            events += reply.items.compactMap { Self.event(from: $0, calendarID: calendar) }
            guard let next = reply.nextPageToken else { break }
            page = next
        }
        return events
    }

    public func changes(in calendars: [String], since date: Date) async throws -> Bool {
        let times = ISO8601DateFormatter()
        for calendar in calendars.isEmpty ? ["primary"] : calendars {
            // One event changed since is enough to know, and only its id comes back. Deleted ones count: they are
            // the cancelled.
            let query = [
                URLQueryItem(name: "updatedMin", value: times.string(from: date)),
                URLQueryItem(name: "showDeleted", value: "true"),
                URLQueryItem(name: "maxResults", value: "1"),
                URLQueryItem(name: "fields", value: "items(id)"),
            ]
            do {
                let reply: ChangesReply = try await get("calendars/\(Self.pathPart(calendar))/events", query: query)
                if !reply.items.isEmpty { return true }
            } catch GoogleCalendarError.notFound {
                continue
            }
        }
        return false
    }

    /// The event as meetings use it, or nil for one that lasts all day, was cancelled, was declined, or is only time
    /// marked out, such as Focus time.
    static func event(from item: EventsReply.Item, calendarID: String) -> CalendarEvent? {
        guard item.status != "cancelled",
              !["outOfOffice", "focusTime", "workingLocation", "birthday"].contains(item.eventType ?? ""),
              let start = item.start?.dateTime.flatMap(date(from:)),
              let end = item.end?.dateTime.flatMap(date(from:)),
              end > start
        else { return nil }
        let attendees = item.attendees ?? []
        if attendees.contains(where: { $0.isSelf == true && $0.responseStatus == "declined" }) { return nil }
        let people = attendees.compactMap { attendee -> CalendarPerson? in
            guard attendee.isSelf != true, attendee.resource != true, attendee.responseStatus != "declined",
                  let email = attendee.email, !email.isEmpty
            else { return nil }
            return CalendarPerson(name: attendee.displayName, email: email)
        }
        // The call Google Calendar added, or one from an add-on such as Zoom's; else a call's link in the place or
        // the notes, as Teams and Zoom invitations write them.
        let video = item.conferenceData?.entryPoints?.first { $0.entryPointType == "video" }?.uri
        let link = [item.hangoutLink, video].compactMap { $0.flatMap { URL(string: $0) } }.first { $0.scheme == "https" }
            ?? CallLinks.first(in: item.location ?? "")
            ?? CallLinks.first(in: item.description ?? "")
        return CalendarEvent(
            id: item.id,
            calendarID: calendarID,
            title: item.summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            start: start,
            end: end,
            people: people,
            callLink: link,
            seriesID: item.recurringEventId.flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    /// A time as Google writes it, such as "2026-12-16T16:00:00+01:00", with or without fractions of a second.
    static func date(from text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }

    /// A calendar's ID inside a URL's path. IDs hold "@", and some "#".
    private static func pathPart(_ id: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~@")
        return id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
    }

    /// The account's address: its own calendar's ID. Without the calendar list, the name Google gives that calendar,
    /// which is the address unless the person renamed it.
    private func email(listing: Bool) async -> String? {
        if listing, let entry: CalendarListReply.Entry = try? await get("users/me/calendarList/primary", query: []) {
            return entry.id.contains("@") ? entry.id : nil
        }
        let reply: EventsReply? = try? await get(
            "calendars/primary/events", query: [URLQueryItem(name: "maxResults", value: "1")]
        )
        return reply?.summary.flatMap { $0.contains("@") ? $0 : nil }
    }

    // MARK: Requests

    private func storedSignIn() -> StoredSignIn? {
        lock.withLock {
            if !didLoad {
                stored = (try? secrets.load()).flatMap { try? JSONDecoder().decode(StoredSignIn.self, from: $0) }
                didLoad = true
            }
            return stored
        }
    }

    private func forget() {
        lock.withLock {
            stored = nil
            didLoad = true
            access = nil
        }
        try? secrets.delete()
    }

    /// An access token good for at least another minute, fetched with the sign-in when the last one ran out.
    private func accessToken() async throws -> String {
        let current = lock.withLock { access }
        if let current, current.expires > now().addingTimeInterval(60) { return current.token }
        guard let signIn = storedSignIn() else { throw CalendarProblem.signedOut }
        do {
            let reply = try await token([
                "client_id": Self.clientID,
                "grant_type": "refresh_token",
                "refresh_token": signIn.refreshToken,
            ])
            lock.withLock { access = Access(token: reply.accessToken, expires: now().addingTimeInterval(reply.lifetime)) }
            return reply.accessToken
        } catch GoogleCalendarError.rejected("invalid_grant") {
            // The person ended OmanAI's access in their Google account, or Google did.
            forget()
            throw CalendarProblem.signedOut
        }
    }

    private func get<Reply: Decodable>(_ path: String, query: [URLQueryItem]) async throws -> Reply {
        guard var components = URLComponents(string: Self.apiBase + path) else {
            throw CalendarProblem.failed("OmanAI made a wrong address for Google Calendar.")
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw CalendarProblem.failed("OmanAI made a wrong address for Google Calendar.") }
        for attempt in 0..<2 {
            let token = try await accessToken()
            var request = URLRequest(url: url)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await send(request)
            switch response.statusCode {
            case 200..<300:
                do {
                    return try JSONDecoder().decode(Reply.self, from: data)
                } catch {
                    throw CalendarProblem.failed("Google Calendar sent something OmanAI can't read.")
                }
            case 401 where attempt == 0:
                // The access ran out early: fetch another once.
                lock.withLock { access = nil }
            case 403 where Self.reason(in: data) == "insufficientPermissions":
                throw CalendarProblem.eventsNotAllowed
            case 404:
                throw GoogleCalendarError.notFound
            default:
                throw CalendarProblem.failed(Self.message(in: data, status: response.statusCode))
            }
        }
        throw CalendarProblem.signedOut
    }

    private func token(_ form: [String: String]) async throws -> TokenReply {
        guard let endpoint = Self.tokenEndpoint else { throw CalendarProblem.failed("OmanAI couldn't reach Google.") }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.formBody(form).utf8)
        let (data, response) = try await send(request)
        guard (200..<300).contains(response.statusCode) else {
            let error = (try? JSONDecoder().decode(TokenErrorReply.self, from: data))?.error ?? "status \(response.statusCode)"
            throw GoogleCalendarError.rejected(error)
        }
        guard let reply = try? JSONDecoder().decode(TokenReply.self, from: data) else {
            throw CalendarProblem.failed("Google sent something OmanAI can't read.")
        }
        return reply
    }

    private func revoke(_ token: String) async {
        guard let endpoint = Self.revokeEndpoint else { return }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.formBody(["token": token]).utf8)
        _ = try? await send(request)
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw CalendarProblem.failed("Google sent something OmanAI can't read.")
            }
            return (data, http)
        } catch let error as URLError {
            throw CalendarProblem.failed("OmanAI couldn't reach Google Calendar: \(error.localizedDescription)")
        }
    }

    static func formBody(_ form: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.keys.sorted().map { key in
            let value = form[key] ?? ""
            return "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&")
    }

    private static func reason(in data: Data) -> String? {
        (try? JSONDecoder().decode(APIErrorReply.self, from: data))?.error.errors?.first?.reason
    }

    private static func message(in data: Data, status: Int) -> String {
        let said = (try? JSONDecoder().decode(APIErrorReply.self, from: data))?.error.message
        return "Google Calendar said: \(said ?? "error \(status)")"
    }
}

enum GoogleCalendarError: Error, Equatable {
    case notFound
    /// Google's token endpoint said no, with its reason, such as "invalid_grant".
    case rejected(String)
}

// MARK: - Google's replies

struct TokenReply: Decodable {
    let accessToken: String
    let expiresIn: Double?
    let refreshToken: String?
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case scope
    }

    /// An hour unless Google says otherwise.
    var lifetime: TimeInterval { expiresIn ?? 3600 }
}

struct TokenErrorReply: Decodable {
    let error: String
}

struct APIErrorReply: Decodable {
    struct Body: Decodable {
        struct Detail: Decodable {
            let reason: String?
        }

        let message: String?
        let errors: [Detail]?
    }

    let error: Body
}

struct CalendarListReply: Decodable {
    struct Entry: Decodable {
        let id: String
        let summary: String?
        let summaryOverride: String?
        let primary: Bool?
        let hidden: Bool?
        let deleted: Bool?
    }

    let items: [Entry]

    enum CodingKeys: String, CodingKey { case items }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        items = try values.decodeIfPresent([Entry].self, forKey: .items) ?? []
    }
}

/// The events changed since a time, by id alone.
struct ChangesReply: Decodable {
    struct Entry: Decodable {
        let id: String?
    }

    let items: [Entry]

    enum CodingKeys: String, CodingKey { case items }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        items = try values.decodeIfPresent([Entry].self, forKey: .items) ?? []
    }
}

struct EventsReply: Decodable {
    struct Time: Decodable {
        let dateTime: String?
        let date: String?
    }

    struct Attendee: Decodable {
        let email: String?
        let displayName: String?
        let isSelf: Bool?
        let resource: Bool?
        let responseStatus: String?

        enum CodingKeys: String, CodingKey {
            case email, displayName, resource, responseStatus
            case isSelf = "self"
        }
    }

    struct Conference: Decodable {
        struct EntryPoint: Decodable {
            let entryPointType: String?
            let uri: String?
        }

        let entryPoints: [EntryPoint]?
    }

    struct Item: Decodable {
        let id: String
        let status: String?
        let summary: String?
        let start: Time?
        let end: Time?
        let attendees: [Attendee]?
        let hangoutLink: String?
        let conferenceData: Conference?
        let location: String?
        let description: String?
        let eventType: String?
        /// For one time of a repeating event, the repeating event's id.
        let recurringEventId: String?
    }

    /// The calendar's name.
    let summary: String?
    let items: [Item]
    let nextPageToken: String?

    enum CodingKeys: String, CodingKey { case summary, items, nextPageToken }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        summary = try values.decodeIfPresent(String.self, forKey: .summary)
        items = try values.decodeIfPresent([Item].self, forKey: .items) ?? []
        nextPageToken = try values.decodeIfPresent(String.self, forKey: .nextPageToken)
    }
}

// MARK: - The sign-in page

/// Google's page, which macOS shows in Safari or a sheet over OmanAI's window, and closes when Google sends the
/// person back.
@MainActor
private final class GoogleSignInPage: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func present(_ url: URL, scheme: String) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let finish = Finish(continuation)
            let handler: @Sendable (URL?, (any Error)?) -> Void = { callback, error in
                if let callback {
                    finish.resume(returning: callback)
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    finish.resume(throwing: CalendarProblem.cancelled)
                } else {
                    let reason = error?.localizedDescription ?? "Google's page closed."
                    finish.resume(throwing: CalendarProblem.failed("Signing in didn't work: \(reason)"))
                }
            }
            let session: ASWebAuthenticationSession
            if #available(macOS 14.4, *) {
                session = ASWebAuthenticationSession(url: url, callback: .customScheme(scheme), completionHandler: handler)
            } else {
                session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme, completionHandler: handler)
            }
            session.presentationContextProvider = self
            // The browser's own sign-ins, so that an account already signed in to Google needs no password.
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            if !session.start() {
                finish.resume(throwing: CalendarProblem.failed("macOS couldn't open Google's page."))
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeKey } ?? ASPresentationAnchor()
    }
}

/// Resumes a continuation once, whichever of its ends comes first.
private final class Finish: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, any Error>?

    init(_ continuation: CheckedContinuation<URL, any Error>) {
        self.continuation = continuation
    }

    func resume(returning url: URL) {
        take()?.resume(returning: url)
    }

    func resume(throwing error: any Error) {
        take()?.resume(throwing: error)
    }

    private func take() -> CheckedContinuation<URL, any Error>? {
        lock.withLock {
            let waiting = continuation
            continuation = nil
            return waiting
        }
    }
}
