import Foundation

/// A copy of the log on the phone, so the app opens at once while the database wakes, or without a connection
/// (klift ADR 0023). It is the whole log: it can't be read while the phone is locked, stays out of backups, and is
/// deleted whenever the sign-in screen shows.
public struct LogCopy: Sendable {
    private struct Kept: Codable { let version: Int; let log: Log }
    /// Raise it when `Log` changes shape. An older copy is then ignored.
    private static let version = 5

    private let file: URL
    public init(folder: URL = .applicationSupportDirectory) { file = folder.appending(path: "log-copy.json") }

    /// Nil when there is none, or none that can be used now.
    public func load() -> Log? {
        guard let data = try? Data(contentsOf: file), let kept = try? API.decoder.decode(Kept.self, from: data) else { return nil }
        return kept.version == Self.version ? kept.log : nil
    }

    public func save(_ log: Log) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUnlessOpen]
        #else
        let options: Data.WritingOptions = .atomic // a Mac only runs the tests, also with its screen locked
        #endif
        try API.encoder.encode(Kept(version: Self.version, log: log)).write(to: file, options: options)
        var url = file, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    public func clear() throws {
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }
}
