import CryptoKit
import Foundation
import Security

/// The answer of `/api/v1/config`: how to sign in. Nothing in it is secret.
public struct SignInConfig: Codable, Equatable, Sendable {
    public let clientId: String
    public let authorizeUrl: URL
    public let tokenUrl: URL
    public let revokeUrl: URL?
    public let scope: String

    enum CodingKeys: String, CodingKey {
        case clientId = "client_id", authorizeUrl = "authorize_url", tokenUrl = "token_url"
        case revokeUrl = "revoke_url", scope
    }

    /// Codes and tokens go to these addresses, so none may be plain http.
    var usesHTTPS: Bool { [authorizeUrl, tokenUrl, revokeUrl].compactMap(\.self).allSatisfy { $0.scheme == "https" } }
}

/// One attempt to sign in: Authorization Code with PKCE (RFC 7636), as in the web app.
public struct SignInAttempt: Sendable {
    public static let scheme = "klift"
    static let redirect = "klift://auth" // on Cognito's list of addresses (klift ADR 0026)

    public let config: SignInConfig
    let verifier: String
    let state: String

    public init(config: SignInConfig) throws {
        self.init(config: config, verifier: try Self.random(48), state: try Self.random(16))
    }

    init(config: SignInConfig, verifier: String, state: String) {
        (self.config, self.verifier, self.state) = (config, verifier, state)
    }

    public var url: URL {
        config.authorizeUrl.appending(queryItems: [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: config.clientId),
            .init(name: "redirect_uri", value: Self.redirect),
            .init(name: "scope", value: config.scope),
            .init(name: "state", value: state),
            .init(name: "code_challenge", value: Self.challenge(for: verifier)),
            .init(name: "code_challenge_method", value: "S256"),
        ])
    }

    /// The one-time code in the address Cognito returned to. An answer to another attempt is refused.
    func code(from callback: URL) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard callback.scheme == Self.scheme, callback.host() == "auth", value("state") == state else {
            throw KliftError.signInFailed("the answer did not match the request.")
        }
        if let error = value("error") { throw KliftError.signInFailed(value("error_description") ?? error) }
        guard let code = value("code"), !code.isEmpty else { throw KliftError.signInFailed("no code came back.") }
        return code
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func random(_ count: Int) throws -> String {
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
        guard status == errSecSuccess else { throw KliftError.signInFailed("no secure random numbers.") }
        return base64URL(bytes)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
