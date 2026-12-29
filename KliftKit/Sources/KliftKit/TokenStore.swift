import Foundation
import Security

/// What stays on the phone between launches. The config is kept too, so a refresh needs no extra call.
public struct SavedSignIn: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var config: SignInConfig

    /// Whose sign-in this is: the `sub` of the access token. The server checks the token; this only says whose work is on the phone.
    public var userId: String? { Claims(accessToken)?.sub }

    /// Cognito names someone from Sign in with Apple after it (klift ADR 0062).
    public var isApple: Bool { Claims(accessToken)?.username?.lowercased().hasPrefix("signinwithapple_") ?? false }
}

/// What an access token says. Only to compare: the server checks it.
struct Claims: Decodable {
    let sub: String
    var username: String?
    var iat, auth_time: Double?

    init?(_ token: String) {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        let text = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let whole = text.padding(toLength: (text.count + 3) / 4 * 4, withPad: "=", startingAt: 0)
        guard let claims = Data(base64Encoded: whole).flatMap({ try? JSONDecoder().decode(Claims.self, from: $0) }) else { return nil }
        self = claims
    }
}

public protocol TokenStore: Sendable {
    func load() throws -> SavedSignIn?
    func save(_ signIn: SavedSignIn) throws
    func clear() throws
}

public struct KeychainError: Error {
    let status: OSStatus
    /// The iPhone is locked: the tokens are there, but can't be read now.
    public var isLocked: Bool { status == errSecInteractionNotAllowed }
}

/// Keychain only, never UserDefaults or a file. "ThisDeviceOnly" keeps it out of backups and iCloud.
public struct KeychainTokenStore: TokenStore {
    private let service: String
    public init(service: String = "klift.sign-in") { self.service = service }

    private var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "tokens",
         kSecUseDataProtectionKeychain: true]
    }

    public func load() throws -> SavedSignIn? {
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = found as? Data else { throw KeychainError(status: status) }
        return try? JSONDecoder().decode(SavedSignIn.self, from: data) // unreadable = sign in again
    }

    public func save(_ signIn: SavedSignIn) throws {
        let values: [CFString: Any] = [kSecValueData: try JSONEncoder().encode(signIn),
                                       kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(item as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item.merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func clear() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}
