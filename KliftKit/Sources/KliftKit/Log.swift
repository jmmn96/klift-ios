import Foundation

public struct Exercise: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let category: String
    public let equipment: String
    public let unilateral: Bool
    public let aliases: [String]

    /// The usual jump in weight. Nil for lifts that are often done without weight.
    public var step: Double? { ["barbell": 2.5, "dumbbell": 2, "kettlebell": 4][equipment] }
}

public enum Side: String, Codable, Sendable { case left = "L", right = "R" }

public struct LiftSet: Codable, Equatable, Sendable {
    public var weightKg: Double // per hand for dumbbells, per bell for kettlebells
    public var reps: Int
    public var rpe: Double?
    public var side: Side?
    public var isWarmup: Bool
}

public struct Entry: Decodable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sessionId: UUID?
    public let performedOn: String
    public let exercise: Exercise
    public let notes: String
    public let sets: [LiftSet]
    public let createdAt: Date

    /// "100×5 ×3, 105×3 @9 · +2 warm-up", as on the web.
    public var summary: String {
        let work = sets.filter { !$0.isWarmup }, warmups = sets.count - work.count
        var parts: [(text: String, count: Int)] = []
        for set in work.isEmpty ? sets : work {
            var text = set.weightKg > 0 ? "\(plain(set.weightKg))×\(set.reps)" : "\(set.reps) reps"
            if let side = set.side { text += " \(side.rawValue)" }
            if let rpe = set.rpe { text += " @\(plain(rpe))" }
            if parts.last?.text == text { parts[parts.count - 1].count += 1 } else { parts.append((text, 1)) }
        }
        return parts.map { $0.count > 1 ? "\($0.text) ×\($0.count)" : $0.text }.joined(separator: ", ")
            + (warmups > 0 && !work.isEmpty ? " · +\(warmups) warm-up" : "")
    }
}

public struct WodResult: Decodable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sessionId: UUID?
    public let title: String
    public let score: String
    public let scale: String
    public let notes: String
    public let createdAt: Date

    public var scaleName: String { ["rx": "Rx", "rx_plus": "Rx+", "scaled": "Scaled"][scale] ?? scale }
}

public struct TrainingSession: Decodable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let performedOn: String // a calendar day, "2026-12-22": no time and no time zone
    public let title: String
    public let notes: String
    public let startedAt: Date?
    public let endedAt: Date?
    public let createdAt: Date

    public var name: String { title.isEmpty ? "Session" : title }

    /// Noon on that day here, for showing it. Nil if the server sent something else.
    public var day: Date? {
        let parts = performedOn.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return gregorian.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// Started and not finished. After a day it was forgotten: finishing it now would log a 24-hour session.
    public func isOpen(at now: Date) -> Bool {
        guard let startedAt, endedAt == nil else { return false }
        return now.timeIntervalSince(startedAt) < 24 * 3600
    }

    /// Earlier sessions are read-only in the app (klift ADR 0026). One that runs past midnight is still open.
    public func isEditable(at now: Date) -> Bool { performedOn == calendarDay(now) || isOpen(at: now) }

    /// Whole minutes from start to finish.
    public var minutes: Int? {
        guard let startedAt, let endedAt else { return nil }
        return Int((endedAt.timeIntervalSince(startedAt) / 60).rounded())
    }
}

/// The user's log, as `/api/v1/bootstrap` returns it.
public struct Log: Decodable, Equatable, Sendable {
    public private(set) var exercises: [Exercise]
    public private(set) var sessions: [TrainingSession]
    public private(set) var entries: [Entry]
    public private(set) var results: [WodResult]

    public func session(_ id: UUID) -> TrainingSession? { sessions.first { $0.id == id } }

    /// Newest first.
    public var latestSessions: [TrainingSession] {
        sessions.sorted { ($0.performedOn, $0.createdAt) > ($1.performedOn, $1.createdAt) }
    }

    public func entries(in session: UUID) -> [Entry] {
        entries.filter { $0.sessionId == session }.sorted { $0.createdAt < $1.createdAt }
    }

    public func results(in session: UUID) -> [WodResult] {
        results.filter { $0.sessionId == session }.sorted { $0.createdAt < $1.createdAt }
    }

    /// The last time this exercise was done in another session, up to this session's day.
    public func lastTime(_ exercise: Int, before session: TrainingSession) -> Entry? {
        entries.filter { $0.exercise.id == exercise && $0.sessionId != session.id && $0.performedOn <= session.performedOn }
            .max { ($0.performedOn, $0.createdAt) < ($1.performedOn, $1.createdAt) }
    }

    /// The exercises logged last, each once. A new log gets the common ones.
    public func recentExercises(_ count: Int = 12) -> [Exercise] {
        var seen = Set<Int>()
        let known = Dictionary(exercises.map { ($0.id, $0) }) { first, _ in first }
        let recent = entries.sorted { ($0.performedOn, $0.createdAt) > ($1.performedOn, $1.createdAt) }
            .filter { seen.insert($0.exercise.id).inserted }.compactMap { known[$0.exercise.id] }
        if !recent.isEmpty { return Array(recent.prefix(count)) }
        return ["Snatch", "Clean & jerk", "Power clean", "Front squat", "Back squat"]
            .compactMap { name in exercises.first { $0.name == name } }
    }

    /// Search by name or alias: exact first, then what starts with the words, then what contains them all.
    /// Ties go to the exercise used most, then the shorter name.
    public func search(_ text: String, limit: Int = 30) -> [Exercise] {
        let query = Self.normal(text), words = query.split(separator: " ")
        guard !words.isEmpty else { return [] }
        let uses = Dictionary(entries.map { ($0.exercise.id, 1) }, uniquingKeysWith: +)
        return exercises.compactMap { exercise -> (rank: (Int, Int, Int), exercise: Exercise)? in
            let scores = ([exercise.name] + exercise.aliases).map(Self.normal).compactMap { name in
                name == query ? 0 : name.hasPrefix(query) ? 1 : words.allSatisfy { name.contains($0) } ? 2 : nil
            }
            return scores.min().map { (($0, -(uses[exercise.id] ?? 0), exercise.name.count), exercise) }
        }
        .sorted { $0.rank < $1.rank }.prefix(limit).map(\.exercise)
    }

    public mutating func put(_ entry: Entry) {
        if let i = entries.firstIndex(where: { $0.id == entry.id }) { entries[i] = entry } else { entries.append(entry) }
    }

    public mutating func put(_ session: TrainingSession) {
        if let i = sessions.firstIndex(where: { $0.id == session.id }) { sessions[i] = session } else { sessions.append(session) }
    }

    public mutating func removeEntry(_ id: UUID) { entries.removeAll { $0.id == id } }

    private static func normal(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "&", with: " and ")
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: " ")
    }
}

private let gregorian = Calendar(identifier: .gregorian)

/// The phone's calendar day, written as the API writes it.
public func calendarDay(_ date: Date) -> String {
    let parts = gregorian.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
}

/// 100, 102.5 or 61.25: at most two decimals, and none that say nothing.
public func plain(_ number: Double) -> String {
    let rounded = (number * 100).rounded() / 100
    return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
}
