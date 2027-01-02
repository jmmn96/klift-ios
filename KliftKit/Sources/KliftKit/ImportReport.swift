import Foundation

/// What an import did, or would do (klift ADR 0015).
public struct ImportReport: Decodable, Equatable, Sendable {
    public struct Issue: Decodable, Equatable, Sendable {
        public let row: Int
        public let column: String?
        public let message: String
        public var text: String {
            let why = ServerText.importIssue(message)
            return column.map { tr("Row \(row), \($0): \(why)") } ?? tr("Row \(row): \(why)")
        }
    }

    public let importId: UUID?
    public let entries: Int
    public let sets: Int
    public let duplicates: Int
    public let firstDate: String?
    public let lastDate: String?
    public let exercises: Int
    public let sessions: Int
    public let missingExercises: [String]
    public let createdExercises: [String]
    public let errors: [Issue]
    public let moreErrors: Int

    /// Every row is right, there is something new, and every exercise is known or may be made.
    public func canImport(creatingMissing: Bool) -> Bool { errors.isEmpty && entries > 0 && (missingExercises.isEmpty || creatingMissing) }
}

/// The last import on this phone, so it can be undone.
public struct LastImport: Codable, Equatable, Sendable {
    public let id: UUID
    public let entries: Int
    public let day: String
    public init(id: UUID, entries: Int, day: String) { (self.id, self.entries, self.day) = (id, entries, day) }
}
