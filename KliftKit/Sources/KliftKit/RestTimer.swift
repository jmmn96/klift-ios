import Foundation

/// One countdown: the rest after a set, or a general timer (klift ADR 0019). It holds the time it ends,
/// not a counter, so closing the app or locking the phone loses nothing.
public struct RestTimer: Codable, Hashable, Sendable {
    public enum Phase: Codable, Hashable, Sendable {
        case running(until: Date)
        case paused(left: TimeInterval)
        case over(at: Date)
    }

    public private(set) var phase: Phase
    public private(set) var total: TimeInterval
    public let label: String
    public let doneText: String

    /// Nil for 0 seconds: that means no timer.
    public init?(seconds: Int, label: String, doneText: String = "Rest over", now: Date) {
        guard seconds > 0 else { return nil }
        (total, self.label, self.doneText) = (TimeInterval(seconds), label, doneText)
        phase = .running(until: now.addingTimeInterval(total))
    }

    public func left(at now: Date) -> TimeInterval {
        switch phase {
        case .running(let until): max(0, until.timeIntervalSince(now))
        case .paused(let left): left
        case .over: 0
        }
    }

    /// The last ten seconds: get ready. Only then the rest is red (klift ADR 0061).
    public func isEnding(at now: Date) -> Bool { !isOver && left(at: now) <= 10 }

    /// How full the screen is, 1 to 0. The last ten seconds start again from full: what is left of two minutes by then can't be seen.
    public func level(at now: Date) -> Double { min(1, left(at: now) / (isEnding(at: now) ? 10 : max(1, total))) }

    public var isOver: Bool { if case .over = phase { true } else { false } }
    public var isPaused: Bool { if case .paused = phase { true } else { false } }
    public var end: Date? { if case .running(let until) = phase { until } else { nil } }

    /// From when the full time would have started until the end, for the system's countdown views.
    public var span: ClosedRange<Date>? { end.map { $0.addingTimeInterval(-total)...$0 } }

    /// Turns a running timer that has ended into one that is over.
    public mutating func check(at now: Date) {
        if let end, end <= now { phase = .over(at: end) }
    }

    /// 15 seconds more or less. A timer that is over starts again with that time.
    public mutating func add(_ seconds: Int, at now: Date) {
        check(at: now)
        if isOver {
            guard let again = RestTimer(seconds: seconds, label: label, doneText: doneText, now: now) else { return }
            self = again
            return
        }
        let new = max(0, left(at: now) + TimeInterval(seconds))
        total = max(total, new)
        phase = new == 0 ? .over(at: now) : isPaused ? .paused(left: new) : .running(until: now.addingTimeInterval(new))
    }

    public mutating func togglePause(at now: Date) {
        check(at: now)
        switch phase {
        case .running: phase = .paused(left: left(at: now))
        case .paused(let left): phase = .running(until: now.addingTimeInterval(left))
        case .over: break
        }
    }

    /// An old "Rest over" says nothing any more.
    public func isStale(at now: Date) -> Bool {
        if case .over(let at) = phase { now.timeIntervalSince(at) > 600 } else { false }
    }
}

/// 2:05
public func clockText(_ seconds: TimeInterval) -> String {
    let whole = Int(seconds.rounded(.up))
    return "\(whole / 60):" + String(format: "%02d", whole % 60)
}

extension Settings {
    public static let warmupRest = 60
    /// The choices on the web, in seconds.
    public static let restSteps = [30, 45, 60, 75, 90, 120, 150, 180, 210, 240, 300, 360, 480, 600, 900]

    /// Seconds to rest after a set. The exercise's own time, else the default; warm-ups always 60 s. 0 = no timer.
    public func rest(after set: DraftSet, of exercise: Int) -> Int {
        set.isWarmup ? Self.warmupRest : exerciseRest[exercise] ?? restS
    }

    public mutating func setRest(_ seconds: Int?, of exercise: Int) { exerciseRest[exercise] = seconds }
}
