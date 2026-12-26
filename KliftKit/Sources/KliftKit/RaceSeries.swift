import Foundation

/// A race of a list to complete (klift ADR 0057). A run says that it was this one with `Run.raceKey`.
public struct SeriesRace: Codable, Identifiable, Equatable, Sendable {
    public let key, name, city, country: String
    public let distanceM: Int
    public let url: URL
    /// The next one, and the second day when there are two. Nil when Klift has no day from the organiser.
    public let heldOn, lastDay: String?
    /// "open", "full" or "later", on the day Klift checked.
    public let entries: String?
    /// A run from before doesn't count in this list.
    public let countsFrom: String?
    public var id: String { key }

    /// The days it can be planned on. None when it is over, until Klift has the next one.
    public func days(now: Date) -> [String] {
        guard let heldOn else { return [] }
        return ([heldOn] + (lastDay.map { [$0] } ?? [])).filter { $0 >= calendarDay(now) }
    }

    /// As it goes into the plan.
    public func plan(on day: String, country: String) -> PlannedBody {
        var body = PlannedBody(on: day, .run)
        (body.runKind, body.distanceM, body.title, body.notes) = (.race, distanceM, name, "\(city), \(country)")
        return body
    }

    /// The same race by its name: "London Marathon, Sunday" is the London Marathon.
    func isNamed(_ title: String?) -> Bool { title.map { Log.normal($0).hasPrefix(Log.normal(name)) } ?? false }
}

/// Races to complete, such as the SuperHalfs.
public struct RaceSeries: Codable, Identifiable, Equatable, Sendable {
    public let id, name: String
    /// Empty when Klift chose the races.
    public let organiser: String
    /// How many different ones complete it.
    public let needed: Int
    public let url: URL?
    public let note: String
    public let races: [SeriesRace]
}

/// How far you are with a list: from the runs in your log, and nothing else.
public struct SeriesProgress: Sendable {
    public struct Item: Identifiable, Sendable {
        public let race: SeriesRace
        /// Your fastest one that counts.
        public let best: Run?
        /// You ran it, but before this list counted it.
        public let early: Run?
        public var id: String { race.key }
    }

    public let series: RaceSeries
    /// Fastest first.
    public let done: [Item]
    /// The next one first, and those without a day at the end.
    public let left: [Item]
    public var count: Int { min(done.count, series.needed) }
    public var isComplete: Bool { done.count >= series.needed }

    public init(_ series: RaceSeries, log: Log, now: Date) {
        self.series = series
        let runs = Dictionary(grouping: log.races.filter { $0.raceKey?.isEmpty == false }) { $0.raceKey ?? "" }
        let items = series.races.map { race in
            let mine = (runs[race.key] ?? []).sorted { ($0.durationS, $0.performedOn) < ($1.durationS, $1.performedOn) }
            let best = mine.first { run in race.countsFrom.map { run.performedOn >= $0 } ?? true }
            return Item(race: race, best: best, early: best == nil ? mine.first : nil)
        }
        done = items.filter { $0.best != nil }.sorted { ($0.best?.durationS ?? 0, $0.race.name) < ($1.best?.durationS ?? 0, $1.race.name) }
        left = items.filter { $0.best == nil }.sorted { ($0.race.days(now: now).first ?? "9", $0.race.name) < ($1.race.days(now: now).first ?? "9", $1.race.name) }
    }
}

extension RaceList {
    public func series(_ id: String) -> RaceSeries? { series?.first { $0.id == id } }

    /// The list you are furthest with, one you haven't completed first. Nil before the first race.
    public func furthest(_ log: Log, now: Date) -> SeriesProgress? {
        func part(_ progress: SeriesProgress) -> Double { progress.isComplete ? 0 : Double(progress.count) / Double(max(1, progress.series.needed)) }
        let started = (series ?? []).map { SeriesProgress($0, log: log, now: now) }.filter { $0.count > 0 }
        return started.max { part($0) < part($1) }
    }

    /// The key of a planned race, by its name, its distance and its day.
    func key(of plan: PlannedBody) -> String? {
        guard plan.runKind == .race else { return nil }
        return (series ?? []).flatMap(\.races).first { race in
            race.isNamed(plan.title) && plan.distanceM == race.distanceM && race.heldOn.map { $0 <= plan.plannedOn && plan.plannedOn <= race.lastDay ?? $0 } ?? false
        }?.key
    }
}

extension Log {
    /// Every time you ran it, newest first.
    public func runs(of race: SeriesRace) -> [Run] { races.filter { $0.raceKey == race.key } }

    /// Races in your log that could be this one: about the same distance, and not another race of the lists. One with its name first.
    public func candidates(for race: SeriesRace) -> [Run] {
        let all = races.filter { $0.raceKey?.isEmpty != false && abs($0.distanceM - race.distanceM) * 20 <= race.distanceM }
        return all.filter { race.isNamed($0.title) } + all.filter { !race.isNamed($0.title) }
    }

    /// The day it is in your plan.
    public func planned(_ race: SeriesRace, now: Date) -> String? {
        let days = race.days(now: now)
        return planned.first { $0.body.runKind == .race && $0.body.status == "planned" && days.contains($0.body.plannedOn) && race.isNamed($0.body.title) }?.body.plannedOn
    }

    /// As with a race of a city: it takes the place of the one Klift planned that day.
    public func plan(for race: SeriesRace, on day: String, country: String) -> (body: PlannedBody, replacing: UUID?) { fitted(race.plan(on: day, country: country)) }
}
