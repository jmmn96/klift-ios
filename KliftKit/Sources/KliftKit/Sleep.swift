import Foundation

/// Hours asleep last night, and what is usual. Two devices can record the same night, so overlapping time counts once.
public struct SleepNights: Equatable, Sendable {
    public let last: Double?
    /// The average of the two weeks before, from at least five nights.
    public let usual: Double?

    /// `asleep` is every stretch of sleep of the last weeks. A night runs from six in the evening to six in the evening.
    public init(asleep: [DateInterval], now: Date, calendar: Calendar = .current) {
        guard let noonToday = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now) else { (last, usual) = (nil, nil); return }
        func hours(_ back: Int) -> Double? {
            guard let end = calendar.date(byAdding: .day, value: -back, to: noonToday), let start = calendar.date(byAdding: .day, value: -1, to: end) else { return nil }
            var total = 0.0, until = start
            for stretch in asleep.sorted(by: { $0.start < $1.start }) where stretch.end > start && stretch.start < end {
                let from = max(stretch.start, until), to = min(stretch.end, end)
                if to > from { total += to.timeIntervalSince(from); until = to }
            }
            return total >= 3600 ? total / 3600 : nil // less is a nap, or a watch that was not worn
        }
        last = hours(0)
        let before = (1...14).compactMap(hours)
        usual = before.count >= 5 ? before.reduce(0, +) / Double(before.count) : nil
    }
}

/// What the on-device model read in the runner's own words.
public struct Feeling: Equatable, Sendable {
    public var hasPain, isIll, isTired: Bool
    public var soreness: Soreness?
    public var minutes: Int?
    public init(hasPain: Bool, isIll: Bool, isTired: Bool, soreness: Soreness?, minutes: Int?) {
        (self.hasPain, self.isIll, self.isTired, self.soreness, self.minutes) = (hasPain, isIll, isTired, soreness, minutes)
    }
}

extension CheckIn {
    /// Adds what the model read. It never takes away what was tapped. A time only counts when the words name one: the model once made 30
    /// minutes of "30 km".
    public mutating func add(_ read: Feeling, from words: String) {
        hasPain = hasPain || read.hasPain
        isIll = isIll || read.isIll
        isTired = isTired || read.isTired
        if let new = read.soreness, new == .very || soreness == .none { soreness = new }
        if let time = read.minutes, (5...300).contains(time), words.lowercased().contains(#/min|hour|hora|\d\s*h\b/#) { minutes = time }
    }
}
