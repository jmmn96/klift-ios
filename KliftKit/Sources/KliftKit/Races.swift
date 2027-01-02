import Foundation

/// A race someone can enter, from the list Klift keeps by hand (klift ADR 0053).
public struct CityRace: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let city: String
    public let heldOn: String
    /// "09:30:00", there. Nil when the organiser doesn't say it.
    public let startsAt: String?
    public let name, place: String
    public let distancesM: [Int]
    public let url: URL
    /// The last day to enter, and if that is only the organiser's usual rule (klift ADR 0054). Nil when they don't say it, or for a server that doesn't know it.
    public let closesOn: String?
    public let closesUsually: Bool?
    /// "open", "full" or "later", on the day Klift checked. Ask `entry(now:)`.
    public let entries: String?

    /// Hours and minutes there.
    public var start: DateComponents? {
        guard let parts = startsAt?.split(separator: ":").compactMap({ Int($0) }), parts.count >= 2 else { return nil }
        return DateComponents(hour: parts[0], minute: parts[1])
    }

    /// As it goes into the plan.
    public func plan(_ metres: Int) -> PlannedBody {
        var body = PlannedBody(on: heldOn, .run)
        (body.runKind, body.distanceM, body.title, body.notes) = (.race, metres, name, place)
        return body
    }
}

public struct RaceCity: Codable, Identifiable, Hashable, Sendable {
    public let id, name, country: String
}

/// The races of every city, the same for everybody. The server never learns which city you look at.
public struct RaceList: Codable, Equatable, Sendable {
    /// When Klift last looked at the site of every organiser.
    public let checkedOn: String
    public let cities: [RaceCity]
    public let races: [CityRace]
    /// Lists of races to complete (klift ADR 0057). Nil from a server that doesn't have them.
    public internal(set) var series: [RaceSeries]?

    /// The first day first.
    public func races(in city: String) -> [CityRace] {
        races.filter { $0.city == city }.enumerated().sorted { ($0.element.heldOn, $0.offset) < ($1.element.heldOn, $1.offset) }.map(\.element)
    }

    /// The months the calendar goes through: 0 is this one.
    public func months(in city: String, now: Date) -> ClosedRange<Int> {
        let all = races(in: city).map { TrainingMonth.offset(of: $0.heldOn, now: now) }
        return min(0, all.first ?? 0)...max(0, all.last ?? 0)
    }
}

/// A month of whole weeks, Monday to Sunday, with the days only.
public struct MonthDays: Equatable, Sendable {
    /// "2026-12"
    public let month: String
    public let weeks: [[String]]

    public init(_ offset: Int, now: Date) {
        let first = TrainingMonth.first(of: offset, now: now), last = calendarDay(TrainingMonth.first(of: offset + 1, now: now), addingDays: -1)
        month = String(calendarDay(first).prefix(7))
        weeks = (TrainingMonth.week(of: calendarDay(first), now: now)...TrainingMonth.week(of: last, now: now)).map { thisWeek(now, addingWeeks: $0) }
    }

    public func contains(_ day: String) -> Bool { day.hasPrefix(month) }
}

/// The distances races are compared at. A race within 3% of one counts for it: a watch never measures exactly 10 km.
public enum RaceDistance: Int, CaseIterable, Identifiable, Sendable {
    case five = 5_000, ten = 10_000, fifteen = 15_000, half = 21_097, marathon = 42_195

    public var id: Int { rawValue }
    public var name: String { switch self { case .half: tr("Half marathon"); case .marathon: tr("Marathon"); default: kilometres(rawValue) } }

    public init?(metres: Int) {
        guard let found = Self.allCases.first(where: { abs(metres - $0.rawValue) * 100 <= $0.rawValue * 3 }) else { return nil }
        self = found
    }
}

/// "Half marathon" or "8 km".
public func distanceName(_ metres: Int) -> String { RaceDistance(rawValue: metres)?.name ?? kilometres(metres) }

extension Log {
    /// The runs of the last 400 days, and every race from before.
    var allRuns: [Run] { runs + (olderRaces ?? []) }

    public func run(_ id: UUID) -> Run? { allRuns.first { $0.id == id } }

    /// Every race you ran, newest first.
    public var races: [Run] {
        allRuns.filter { $0.kind == .race }.sorted { ($0.performedOn, $0.startedAt ?? $0.createdAt) > ($1.performedOn, $1.startedAt ?? $1.createdAt) }
    }

    /// Your fastest race at each distance: real times only, never one worked out from another distance (klift ADR 0005). The first one keeps a tie.
    public var raceBests: [(distance: RaceDistance, run: Run)] {
        let all = Dictionary(grouping: races) { RaceDistance(metres: $0.distanceM) }
        return RaceDistance.allCases.compactMap { distance in
            all[distance]?.min { ($0.durationS, $0.performedOn) < ($1.durationS, $1.performedOn) }.map { (distance, $0) }
        }
    }

    /// The next race in your plan.
    public func nextRace(now: Date) -> PlannedWorkout? { upcoming(now: now).first { $0.body.runKind == .race } }

    /// The race is in your plan, and still to run.
    public func isPlanned(_ race: CityRace) -> Bool {
        planned.contains { $0.body.runKind == .race && $0.body.status == "planned" && $0.body.plannedOn == race.heldOn && $0.body.title == race.name }
    }

    /// The race Klift planned for that day from your goal. The one you choose takes its place: nobody runs two.
    public func kliftRace(on day: String) -> PlannedWorkout? {
        planned.first { $0.body.runKind == .race && $0.body.status == "planned" && $0.body.source != "self" && $0.body.plannedOn == day }
    }

    /// What to save to have a race in your plan, and the planned run it replaces. The pace Klift gave its race stays for the same distance.
    public func plan(for race: CityRace, _ metres: Int) -> (body: PlannedBody, replacing: UUID?) {
        fitted(race.plan(metres))
    }

    func fitted(_ race: PlannedBody) -> (body: PlannedBody, replacing: UUID?) {
        var body = race
        guard let klifts = kliftRace(on: race.plannedOn) else { return (body, nil) }
        if let distance = race.distanceM.flatMap({ RaceDistance(metres: $0) }), klifts.body.distanceM.flatMap({ RaceDistance(metres: $0) }) == distance {
            (body.paceFastS, body.paceSlowS) = (klifts.body.paceFastS, klifts.body.paceSlowS)
        }
        return (body, klifts.id)
    }

    /// A proposal, and the race in it that you have in your plan yourself.
    public func split(_ proposal: [PlannedBody]) -> (plan: [PlannedBody], own: [PlannedBody]) {
        let mine = Set(planned.filter { $0.body.runKind == .race && $0.body.status == "planned" && $0.body.source == "self" }.map(\.body.plannedOn))
        func isMine(_ body: PlannedBody) -> Bool { body.runKind == .race && mine.contains(body.plannedOn) }
        return (proposal.filter { !isMine($0) }, proposal.filter(isMine))
    }
}

extension API {
    /// Nil when the server doesn't have the list yet.
    public func races() async throws -> RaceList? {
        do { return try await get("races") } catch KliftError.server(404) { return nil }
    }
}
