import Foundation

/// One value kept on the phone, such as the lift being logged. It is deleted at sign-out. It can be read while the
/// iPhone is locked, because sets are ticked from the lock screen (klift ADR 0030). Never put a token in one.
public struct KeptFile<Value: Codable & Sendable>: Sendable {
    private let file: URL

    public init(_ name: String, folder: URL = .applicationSupportDirectory) { file = folder.appending(path: name + ".json") }

    /// Nil when nothing is kept. It throws when something is, but can't be read, as before the first unlock after a
    /// restart. Treating that as "nothing" would lose a lift.
    public func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        guard let data = try? Data(contentsOf: file) else { throw KliftError.locked }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    /// Nil deletes it.
    public func save(_ value: Value?) throws {
        guard let value else {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            return
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var url = file, values = URLResourceValues()
        values.isExcludedFromBackup = true // personal, and stale by the time a backup is restored
        try url.setResourceValues(values)
    }
}
