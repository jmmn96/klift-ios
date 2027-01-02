import Foundation

/// The signed-in user's tokens: gets them, keeps them fresh and gives them up at sign-out.
public actor Account {
    private struct TokenAnswer: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Double?
    }

    private let store: any TokenStore
    private let http: any HTTP
    private let now: @Sendable () -> Date
    private var refreshing: Task<String, any Error>?

    public init(store: any TokenStore, http: any HTTP, now: @escaping @Sendable () -> Date = { Date() }) {
        (self.store, self.http, self.now) = (store, http, now)
    }

    public var isSignedIn: Bool { get throws { try store.load() != nil } }

    /// Trades the code Cognito returned for tokens.
    public func finish(_ attempt: SignInAttempt, callback: URL) async throws {
        let code = try attempt.code(from: callback)
        let signIn = try await tokens(attempt.config, previous: nil, [
            "grant_type": "authorization_code", "code": code,
            "redirect_uri": SignInAttempt.redirect, "code_verifier": attempt.verifier,
        ])
        try store.save(signIn)
    }

    /// The token of the sign-in just before the account is deleted: of the same person, who typed the password just now. It can delete the
    /// sign-in, so it is given back and never stored (klift ADR 0062).
    public func deletionToken(_ attempt: SignInAttempt, callback: URL) async throws -> String {
        let code = try attempt.code(from: callback)
        let token = try await tokens(attempt.config, previous: nil, [
            "grant_type": "authorization_code", "code": code, "client_id": attempt.clientId,
            "redirect_uri": SignInAttempt.redirect, "code_verifier": attempt.verifier,
        ]).accessToken
        guard let now = Claims(token), let me = try store.load()?.userId, now.sub == me else { throw KliftError.anotherAccount }
        guard let made = now.iat, let typed = now.auth_time, made - typed < 300 else { throw KliftError.signInFailed(tr("Klift needs a new sign-in for this. Nothing was deleted.")) }
        return token
    }

    /// The last step, after the data: the sign-in itself, at Cognito, with the user's own token. Three tries: without it the email address stays there.
    public func deleteSignIn(_ token: String, _ attempt: SignInAttempt) async throws {
        guard let url = attempt.config.deleteSignIn?.url else { throw KliftError.cannotDeleteAccount }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-amz-json-1.1", forHTTPHeaderField: "Content-Type")
        request.setValue("AWSCognitoIdentityProviderService.DeleteUser", forHTTPHeaderField: "X-Amz-Target")
        request.httpBody = try JSONEncoder().encode(["AccessToken": token])
        for _ in 1...3 where (try? await http.send(request))?.status == 200 { return }
        throw KliftError.signInNotDeleted
    }

    /// A valid access token, refreshed in its last minute. Calls at the same moment share one refresh.
    public func accessToken() async throws -> String {
        if let refreshing { return try await refreshing.value }
        guard let saved = try store.load() else { throw KliftError.notSignedIn }
        if now() < saved.expiresAt.addingTimeInterval(-60) { return saved.accessToken }
        let task = Task { try await refresh(saved) }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    /// Before a sign-out: whoever waits for a new token stops waiting. The sign-in itself stays.
    public func stopRefreshing() { refreshing?.cancel() }

    /// Clears the phone first, then revokes the refresh token (klift ADR 0017). Offline, the phone
    /// is still cleared and the token dies when it expires.
    public func signOut() async throws {
        _ = try? await refreshing?.value // a refresh in flight would save new tokens after the clear
        let saved = try store.load()
        try store.clear()
        guard let saved, let token = saved.refreshToken, let url = saved.config.revokeUrl else { return }
        var request = URLRequest.form(url, ["token": token, "client_id": saved.config.clientId])
        request.timeoutInterval = 5
        _ = try? await http.send(request)
    }

    private func refresh(_ saved: SavedSignIn) async throws -> String {
        guard let token = saved.refreshToken else {
            try store.clear()
            throw KliftError.notSignedIn
        }
        do {
            let fresh = try await tokens(saved.config, previous: token,
                                         ["grant_type": "refresh_token", "refresh_token": token])
            try store.save(fresh)
            return fresh.accessToken
        } catch KliftError.server(400), KliftError.server(401) {
            // Cognito refused the refresh token: expired or revoked. Any other failure keeps the sign-in.
            try store.clear()
            throw KliftError.notSignedIn
        }
    }

    private func tokens(_ config: SignInConfig, previous: String?, _ fields: [String: String]) async throws -> SavedSignIn {
        let all = ["client_id": config.clientId].merging(fields) { $1 }
        let (body, status) = try await http.send(.form(config.tokenUrl, all))
        guard status == 200 else { throw KliftError.server(status) }
        guard let answer = try? JSONDecoder().decode(TokenAnswer.self, from: body) else { throw KliftError.badAnswer }
        return SavedSignIn(accessToken: answer.access_token, refreshToken: answer.refresh_token ?? previous,
                           expiresAt: now().addingTimeInterval(answer.expires_in ?? 3600), config: config)
    }
}
