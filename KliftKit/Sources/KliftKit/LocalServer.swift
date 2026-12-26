import Foundation

/// For a Klift server on this Mac with AUTH_MODE=dev, which has one user and reads no token.
/// Only debug builds use it (`KLIFT_LOCAL_SERVER`, see README.md). It holds no real token.
public struct LocalServerStore: TokenStore {
    private let token: String
    /// A name plays the part of that user on this phone. The server knows only one.
    public init(user: String? = nil) {
        token = user.map { "local.\(Data(#"{"sub":"\#($0)"}"#.utf8).base64EncodedString()).local" } ?? "local"
    }
    public func load() -> SavedSignIn? {
        let none = URL(string: "https://localhost")!
        return SavedSignIn(accessToken: token, refreshToken: nil, expiresAt: .distantFuture,
                           config: SignInConfig(clientId: "local", authorizeUrl: none, tokenUrl: none, revokeUrl: nil, scope: ""))
    }
    public func save(_ signIn: SavedSignIn) {}
    public func clear() {}
}
