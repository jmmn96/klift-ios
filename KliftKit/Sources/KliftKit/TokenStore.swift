import Foundation
import Security

/// What stays on the phone between launches. The config is kept too, so a refresh needs no extra call.
public struct SavedSignIn: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var config: SignInConfig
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
