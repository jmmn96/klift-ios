import Foundation

/// Keeps the lift being logged on the phone, so it survives the app being closed between sets.
public struct DraftStore: Sendable {
    private let file: URL

    public init(folder: URL = .applicationSupportDirectory) { file = folder.appending(path: "lift-draft.json") }

    public func load() -> LiftDraft? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(LiftDraft.self, from: $0) }
    }

    /// Nil deletes it.
    public func save(_ draft: LiftDraft?) throws {
        guard let draft else {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            return
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(draft).write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
        var url = file, values = URLResourceValues()
        values.isExcludedFromBackup = true // personal, and stale by the time a backup is restored
        try url.setResourceValues(values)
    }
}
