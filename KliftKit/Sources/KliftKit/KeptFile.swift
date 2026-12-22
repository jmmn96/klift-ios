import Foundation

/// One value kept on the phone, such as the lift being logged. It is deleted at sign-out.
public struct KeptFile<Value: Codable & Sendable>: Sendable {
    #if os(iOS)
    private static var options: Data.WritingOptions { [.atomic, .completeFileProtectionUnlessOpen] }
    #else
    private static var options: Data.WritingOptions { .atomic } // a Mac only runs the tests, also with its screen locked
    #endif

    private let file: URL

    public init(_ name: String, folder: URL = .applicationSupportDirectory) { file = folder.appending(path: name + ".json") }

    /// Nil when nothing is kept. It throws when something is, but can't be read: iOS encrypts the file while
    /// the phone is locked. Treating that as "nothing" would lose a lift.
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
        try JSONEncoder().encode(value).write(to: file, options: Self.options)
        var url = file, values = URLResourceValues()
        values.isExcludedFromBackup = true // personal, and stale by the time a backup is restored
        try url.setResourceValues(values)
    }
}
