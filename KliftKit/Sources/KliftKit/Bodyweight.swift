import Foundation

public struct WeighIn: Decodable, Equatable, Sendable, Identifiable {
    public let measuredOn: String
    public let weightKg: Double
    public var id: String { measuredOn }
}

/// Weigh-ins, oldest first, with the average of the 7 days up to each one.
public struct WeightTrend: Sendable {
    public struct Point: Identifiable, Sendable { public let weighIn: WeighIn; public let date: Date; public let average: Double; public var id: String { weighIn.id } }

    public let points: [Point]

    public init(_ weighIns: [WeighIn]) {
        let dated = weighIns.compactMap { w in calendarDate(w.measuredOn).map { (w, $0) } }.sorted { $0.1 < $1.1 }
        points = dated.map { weighIn, date in
            let window = dated.filter { $0.1 <= date && days($0.1, date) < 7 }.map(\.0.weightKg)
            return Point(weighIn: weighIn, date: date, average: window.reduce(0, +) / Double(window.count))
        }
    }

    /// The change of the average against the last weigh-in at least 4 weeks earlier.
    public var fourWeekChange: Double? {
        guard let last = points.last, let before = points.last(where: { days($0.date, last.date) >= 28 }) else { return nil }
        return last.average - before.average
    }
}

private func days(_ from: Date, _ to: Date) -> Int { gregorian.dateComponents([.day], from: from, to: to).day ?? 0 }
