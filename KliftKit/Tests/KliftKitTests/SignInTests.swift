import Foundation
import Testing
@testable import KliftKit

let config = SignInConfig(clientId: "client", authorizeUrl: URL(string: "https://id.example/oauth2/authorize")!,
                          tokenUrl: URL(string: "https://id.example/oauth2/token")!,
                          revokeUrl: URL(string: "https://id.example/oauth2/revoke")!, scope: "openid email")
let start = Date(timeIntervalSince1970: 1_800_000_000)

final class MemoryStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: SavedSignIn?
    init(_ value: SavedSignIn? = nil) { self.value = value }
    func load() -> SavedSignIn? { lock.withLock { value } }
    func save(_ signIn: SavedSignIn) { lock.withLock { value = signIn } }
    func clear() { lock.withLock { value = nil } }
}

/// Answers from a list and remembers what was asked. An empty list means offline.
actor FakeHTTP: HTTP {
    private var answers: [(String, Int)]
    private let delay: Duration
    private(set) var asked: [URLRequest] = []
    init(_ answers: [(String, Int)], delay: Duration = .zero) { (self.answers, self.delay) = (answers, delay) }
    func send(_ request: URLRequest) async throws -> (body: Data, status: Int) {
        asked.append(request)
        guard !answers.isEmpty else { throw KliftError.offline }
        let (body, status) = answers.removeFirst()
        if delay > .zero { try await Task.sleep(for: delay) }
        return (Data(body.utf8), status)
    }
    func bodies() -> [String] { asked.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) } }
}

func saved(expiresIn seconds: TimeInterval, refresh: String? = "r1") -> SavedSignIn {
    SavedSignIn(accessToken: "a1", refreshToken: refresh, expiresAt: start.addingTimeInterval(seconds), config: config)
}

@Suite struct SignInAttemptTests {
    let attempt = SignInAttempt(config: config, verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk", state: "s1")

    @Test func challengeMatchesTheExampleInRFC7636() {
        #expect(SignInAttempt.challenge(for: attempt.verifier) == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func addressCarriesTheChallengeAndNeverTheVerifier() throws {
        let items = try #require(URLComponents(url: attempt.url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value) })
        #expect(query["redirect_uri"] == "klift://auth")
        #expect(query["code_challenge_method"] == "S256")
        #expect(query["state"] == "s1")
        #expect(!attempt.url.absoluteString.contains(attempt.verifier))
    }

    @Test func everyAttemptIsDifferentAndLongEnough() throws {
        let a = try SignInAttempt(config: config), b = try SignInAttempt(config: config)
        #expect(a.verifier != b.verifier && a.state != b.state)
        #expect((43...128).contains(a.verifier.count)) // the length RFC 7636 allows
    }

    @Test func readsTheCode() throws {
        #expect(try attempt.code(from: URL(string: "klift://auth?code=c1&state=s1")!) == "c1")
    }

    @Test(arguments: ["klift://auth?code=c1&state=other", "klift://auth?code=c1", "klift://auth?state=s1",
                      "klift://else?code=c1&state=s1", "other://auth?code=c1&state=s1",
                      "klift://auth?error=access_denied&state=s1"])
    func refusesAnyOtherAnswer(_ address: String) {
        #expect(throws: KliftError.self) { try attempt.code(from: URL(string: address)!) }
    }
}

@Suite struct AccountTests {
    let fresh = #"{"access_token":"a2","expires_in":3600}"#
    func account(_ store: MemoryStore, _ http: FakeHTTP) -> Account { Account(store: store, http: http, now: { start }) }

    @Test func signInSavesTheTokensAndSendsTheVerifier() async throws {
        let store = MemoryStore(), http = FakeHTTP([(#"{"access_token":"a1","refresh_token":"r1","expires_in":3600}"#, 200)])
        let attempt = SignInAttempt(config: config, verifier: "v1", state: "s1")
        try await account(store, http).finish(attempt, callback: URL(string: "klift://auth?code=c%2B1&state=s1")!)
        #expect(store.load() == saved(expiresIn: 3600))
        #expect(await http.bodies() == ["client_id=client&code=c%2B1&code_verifier=v1&grant_type=authorization_code&redirect_uri=klift%3A%2F%2Fauth"])
    }

    @Test func aValidTokenNeedsNoCall() async throws {
        let http = FakeHTTP([])
        #expect(try await account(MemoryStore(saved(expiresIn: 61)), http).accessToken() == "a1")
        #expect(await http.asked.isEmpty)
    }

    @Test func refreshKeepsTheOldRefreshTokenWhenNoneComesBack() async throws {
        let store = MemoryStore(saved(expiresIn: 59))
        #expect(try await account(store, FakeHTTP([(fresh, 200)])).accessToken() == "a2")
        #expect(store.load()?.refreshToken == "r1")
    }

    @Test func callsAtTheSameMomentShareOneRefresh() async throws {
        let http = FakeHTTP([(fresh, 200)], delay: .milliseconds(50))
        let account = account(MemoryStore(saved(expiresIn: 0)), http)
        let tokens = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<8 { group.addTask { try await account.accessToken() } }
            return try await group.reduce(into: Set<String>()) { $0.insert($1) }
        }
        #expect(tokens == ["a2"])
        #expect(await http.asked.count == 1)
    }

    @Test func offlineOrABrokenServerKeepsTheSignIn() async throws {
        for (answers, error) in [([], KliftError.offline), ([("", 500)], .server(500))] {
            let store = MemoryStore(saved(expiresIn: 0))
            await #expect(throws: error) { try await account(store, FakeHTTP(answers)).accessToken() }
            #expect(store.load() != nil)
        }
    }

    @Test func aRefusedRefreshTokenEndsTheSignIn() async throws {
        let store = MemoryStore(saved(expiresIn: 0))
        await #expect(throws: KliftError.notSignedIn) {
            try await account(store, FakeHTTP([(#"{"error":"invalid_grant"}"#, 400)])).accessToken()
        }
        #expect(store.load() == nil)
    }

    @Test func signOutClearsThePhoneAndRevokes() async throws {
        let store = MemoryStore(saved(expiresIn: 3600)), http = FakeHTTP([("", 200)])
        try await account(store, http).signOut()
        #expect(store.load() == nil)
        #expect(await http.asked.first?.url == config.revokeUrl)
        #expect(await http.bodies() == ["client_id=client&token=r1"])
    }

    @Test func signOutWorksOffline() async throws {
        let store = MemoryStore(saved(expiresIn: 3600))
        try await account(store, FakeHTTP([])).signOut()
        #expect(store.load() == nil)
    }

    @Test func signOutDuringARefreshLeavesNothingBehind() async throws {
        let store = MemoryStore(saved(expiresIn: 0)), http = FakeHTTP([(fresh, 200), ("", 200)], delay: .milliseconds(50))
        let account = account(store, http)
        async let token = account.accessToken()
        while await http.asked.isEmpty { await Task.yield() }
        try await account.signOut()
        _ = try? await token
        #expect(store.load() == nil)
    }
}

@Suite struct APITests {
    let list = #"[{"id":"6F9619FF-8B86-4011-B42D-00CF4FC964FF","performed_on":"2026-12-21","title":"Snatch","notes":""}]"#
    func api(_ http: FakeHTTP, _ store: MemoryStore = MemoryStore(saved(expiresIn: 3600))) -> API {
        API(base: URL(string: "https://klift.example")!, http: http,
            account: Account(store: store, http: http, now: { start }), wait: { _ in })
    }

    @Test func readsSessionsWithTheAccessToken() async throws {
        let http = FakeHTTP([(list, 200)])
        let sessions = try await api(http).latestSessions(limit: 5)
        #expect(sessions.map(\.title) == ["Snatch"])
        let day = try #require(sessions.first?.day)
        #expect(Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: day)
                == DateComponents(year: 2026, month: 12, day: 21))
        let request = try #require(await http.asked.first)
        #expect(request.url?.absoluteString == "https://klift.example/api/v1/sessions?limit=5")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer a1")
    }

    @Test func waitsForASleepingDatabase() async throws {
        #expect(try await api(FakeHTTP([("", 503), ("", 504), (list, 200)])).latestSessions().count == 1)
        await #expect(throws: KliftError.databaseAsleep) {
            try await api(FakeHTTP([("", 503), ("", 503), ("", 503)])).latestSessions()
        }
    }

    @Test func aRefusedTokenAsksForSignIn() async {
        await #expect(throws: KliftError.notSignedIn) { try await api(FakeHTTP([("", 401)])).latestSessions() }
    }

    @Test func refusesSignInAddressesWithoutHTTPS() async throws {
        func answer(_ scheme: String) -> String {
            #"{"auth_mode":"oidc","client_id":"c","authorize_url":"https://i/a","token_url":"\#(scheme)://i/t","revoke_url":null,"scope":"openid"}"#
        }
        #expect(try await api(FakeHTTP([(answer("https"), 200)])).signInConfig().clientId == "c")
        await #expect(throws: KliftError.badAnswer) { try await api(FakeHTTP([(answer("http"), 200)])).signInConfig() }
    }
}
