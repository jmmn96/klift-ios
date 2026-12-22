import AuthenticationServices
import KliftKit
import SwiftUI

@Observable
final class AppModel {
    private(set) var isSignedIn = false
    private(set) var isBusy = false
    private(set) var sessions: [TrainingSession]?
    var problem: String?

    private let account: Account
    private let api: API

    init() {
        let http = LiveHTTP()
        account = Account(store: KeychainTokenStore(), http: http)
        api = API(base: Self.server, http: http, account: account)
        // Read at once, so a signed-in user never sees the sign-in screen flash by.
        isSignedIn = (try? KeychainTokenStore().load()) != nil
    }

    /// Set in Config/Local.xcconfig.
    private static var server: URL {
        guard let host = Bundle.main.object(forInfoDictionaryKey: "KliftAPIHost") as? String,
              !host.isEmpty, let url = URL(string: "https://\(host)") else {
            fatalError("KLIFT_API_HOST is missing: see README.md")
        }
        return url
    }

    func signIn(with browser: WebAuthenticationSession) async {
        await run {
            let attempt = try SignInAttempt(config: try await self.api.signInConfig())
            // Ephemeral: no cookie is left behind, so signing out here really asks for the password next time.
            let callback = try await browser.authenticate(using: attempt.url, callback: .customScheme(SignInAttempt.scheme),
                                                          preferredBrowserSession: .ephemeral, additionalHeaderFields: [:])
            try await self.account.finish(attempt, callback: callback)
            self.isSignedIn = true
        }
    }

    func signOut() async {
        await run {
            try await self.account.signOut()
            self.sessions = nil
            self.isSignedIn = false
        }
    }

    func loadSessions() async {
        await run { self.sessions = try await self.api.latestSessions() }
    }

    private func run(_ work: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        problem = nil
        defer { isBusy = false }
        do {
            try await work()
        } catch is CancellationError {
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
        } catch KliftError.notSignedIn {
            sessions = nil
            isSignedIn = false
            problem = KliftError.notSignedIn.localizedDescription
        } catch {
            problem = error.localizedDescription
        }
    }
}
