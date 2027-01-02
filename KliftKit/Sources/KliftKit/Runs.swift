import Foundation

public enum RunKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case easy, long, tempo, intervals, race, other

    public var id: String { rawValue }
    /// For the screen.
    public var name: String {
        switch self {
        case .easy: tr("Easy run")
        case .long: tr("Long run")
        case .tempo: tr("Tempo run")
        case .intervals: tr("Intervals")
        case .race: tr("Race")
        case .other: tr("Run")
        }
    }

    /// The English title: what is stored, sent and compared (klift ADR 0080).
    public var apiTitle: String {
        switch self {
        case .easy: "Easy run"
        case .long: "Long run"
        case .tempo: "Tempo run"
        case .intervals: "Intervals"
        case .race: "Race"
        case .other: "Run"
        }
    }

    /// One this version doesn't know is just a run: the log must still open.
    public init(from decoder: any Decoder) throws {
        self = RunKind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }
}

/// A run stands on its own, not in a session (klift ADR 0033).
public struct Run: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let performedOn: String
    public let startedAt: Date?
    public let distanceM: Int
    public let durationS: Int
    public let kind: RunKind
    public let ascentM: Int?
    public let avgHr: Int?
    public let rpe: Double?
    /// 1 very weak to 5 very strong (klift ADR 0074). Nil when you didn't say, and from a server that doesn't know it.
    public let feel: Int?
    /// The race it was (klift ADR 0053). Nil from a server that doesn't know names.
    public let title: String?
    /// Which race of the lists it was (klift ADR 0057). Empty when it is none, nil from a server that doesn't know them.
    public let raceKey: String?
    public let notes: String
    public let source: String
    public let externalId: String?
    public let createdAt: Date
    /// The points are not in the log: `API.route(of:)`. Nil from a server that doesn't know routes.
    public let hasRoute: Bool?

    /// Its race, or what kind of run it was.
    public var name: String { title.flatMap { $0.isEmpty ? nil : $0 } ?? kind.name }

    /// "5:12 /km"
    public var pace: String { "\(clock(Int((Double(durationS) * 1000 / Double(max(1, distanceM))).rounded()))) /km" }
}

public func kilometres(_ metres: Int) -> String { "\(shown(Double(metres) / 1000)) km" }

/// 32:05, or 1:02:05.
public func clock(_ seconds: Int) -> String {
    let (h, m, s) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

/// What the server gets for a run.
public struct RunBody: Encodable, Equatable, Sendable {
    public var performedOn: String
    public var startedAt: Date?
    public var distanceM, durationS: Int
    public var kind = RunKind.easy
    public var ascentM, avgHr: Int?
    public var rpe: Double?
    /// 0 = not said. Nil leaves it as it is on the server.
    public var feel: Int?
    public var title = ""
    /// Nil leaves it as it is on the server.
    public var raceKey: String?
    public var notes = ""
    public var source: String?
    public var externalId: String?
    /// Nil leaves it as it is on the server, `RunRoute.takenOff` removes it.
    public var route: RunRoute?
}

/// The run being typed or changed. Numbers stay text, as typed. It is kept on the phone until it is saved or thrown away.
public struct RunDraft: Codable, Equatable, Sendable {
    public let runId: UUID?
    /// The planned run it was opened from: that one is done when this is saved.
    public let plannedId: UUID?
    public var day: String
    public var kind = RunKind.easy
    public var distance = "", hours = "", minutes = "", seconds = "", heartRate = "", rpe = "", notes = ""
    /// Only a race has a name. Optional, or a run that was being typed before an update would not open again.
    private var raceName: String?
    public var title: String { get { raceName ?? "" } set { raceName = newValue } }
    /// A race of the lists that it was. "" takes it off, nil leaves it.
    public var raceKey: String?
    /// Optional for the same reason as the name of a race.
    public var feel: RunFeel?
    /// Set to give it a route or take it off. Nil leaves what the server has. Optional for the same reason too.
    public var route: RunRoute?
    /// The one that came along from the planned run: that is no change of yours.
    private var broughtRoute: RunRoute?
    public var hasBrought: Bool { broughtRoute != nil }
    public mutating func bring(_ route: RunRoute) { (self.route, broughtRoute) = (route, route) }
    private var ascentM: Int?
    private var startedAt: Date?
    private var startedOn: String?
    /// The runs there were before the first try to save this one, as in `LiftDraft`.
    var before: Set<UUID>?

    public init(today: String, kind: RunKind = .easy) { (runId, plannedId, day, self.kind) = (nil, nil, today, kind) }

    /// A race of the list that you ran.
    public init(ran race: CityRace, _ metres: Int) {
        (runId, plannedId, day, kind) = (nil, nil, race.heldOn, .race)
        (distance, title) = (plain(Double(metres) / 1000), race.name)
    }

    /// A race of a list that you ran, on a day you still have to choose.
    public init(ran race: SeriesRace, today: String) {
        (runId, plannedId, day, kind) = (nil, nil, today, .race)
        (distance, title, raceKey) = (plain(Double(race.distanceM) / 1000), race.name, race.key)
    }

    public init(doing planned: PlannedWorkout, today: String, races: RaceList? = nil) {
        (runId, plannedId, day) = (nil, planned.id, min(planned.body.plannedOn, today))
        kind = planned.body.runKind ?? .easy
        if kind == .race { (title, raceKey) = (planned.body.title, races?.key(of: planned.body)) }
        distance = planned.body.distanceM.map { plain(Double($0) / 1000) } ?? ""
    }

    public init(editing run: Run) {
        (runId, plannedId, day, kind) = (run.id, nil, run.performedOn, run.kind)
        distance = plain(Double(run.distanceM) / 1000)
        (hours, minutes, seconds) = (run.durationS >= 3600 ? String(run.durationS / 3600) : "", String(run.durationS / 60 % 60), String(run.durationS % 60))
        (heartRate, rpe, notes) = (run.avgHr.map(String.init) ?? "", run.rpe.map(plain) ?? "", run.notes)
        (ascentM, startedAt, startedOn, raceName) = (run.ascentM, run.startedAt, run.performedOn, run.title)
        feel = run.felt
    }

    public var isDirty: Bool { runId != nil || feel != nil || (route != nil && route != broughtRoute) || !(hours + minutes + seconds + heartRate + rpe + notes + (plannedId == nil ? distance + title : "")).trimmed.isEmpty }

    func body() throws -> RunBody {
        func whole(_ text: String, _ most: Double, _ problem: String) throws -> Int {
            if text.trimmed.isEmpty { return 0 }
            guard let value = parseNumber(text), (0...most).contains(value), value == value.rounded() else { throw DraftProblem(message: problem) }
            return Int(value)
        }
        guard let km = parseNumber(distance), km >= 0.01, km <= 500 else { throw DraftProblem(message: tr("Enter the distance in km")) }
        let time = try whole(hours, 72, tr("Check the hours")) * 3600 + whole(minutes, 4320, tr("Check the minutes")) * 60 + whole(seconds, 59, tr("Seconds run from 0 to 59"))
        guard (1...259_200).contains(time) else { throw DraftProblem(message: tr("Enter the time")) }
        let heart = try whole(heartRate, 250, tr("Check the heart rate"))
        if heart != 0, heart < 30 { throw DraftProblem(message: tr("Check the heart rate")) }
        let effort = rpe.trimmed.isEmpty ? nil : parseNumber(rpe)
        if !rpe.trimmed.isEmpty, effort.map({ (1...10).contains($0) }) != true { throw DraftProblem(message: tr("RPE runs from 1 to 10")) }
        let name = kind == .race ? title.trimmed : ""
        if name.unicodeScalars.count > 120 { throw DraftProblem(message: tr("Use a shorter name for the race")) }
        // a run moved to another day has no start time that fits
        return RunBody(performedOn: day, startedAt: day == startedOn ? startedAt : nil, distanceM: Int((km * 1000).rounded()), durationS: time, kind: kind,
                       ascentM: ascentM, avgHr: heart == 0 ? nil : heart, rpe: effort, feel: feel?.rawValue ?? 0, title: name, raceKey: kind == .race ? raceKey : nil, notes: notes.trimmed, route: route)
    }
}

/// A run found in Apple Health.
public struct HealthRun: Sendable {
    public let id: UUID
    public let start: Date
    public let seconds, metres: Double
    public init(id: UUID, start: Date, seconds: Double, metres: Double) { (self.id, self.start, self.seconds, self.metres) = (id, start, seconds, metres) }
}

extension Log {
    /// Newest first.
    public var latestRuns: [Run] { runs.sorted { ($0.performedOn, $0.startedAt ?? $0.createdAt) > ($1.performedOn, $1.startedAt ?? $1.createdAt) } }

    public mutating func put(_ run: Run) {
        if let i = olderRaces?.firstIndex(where: { $0.id == run.id }) {
            if run.kind == .race { olderRaces?[i] = run; return }
            olderRaces?.remove(at: i)
        }
        if let i = runs.firstIndex(where: { $0.id == run.id }) { runs[i] = run } else { runs.append(run) }
    }

    public mutating func removeRun(_ id: UUID) {
        runs.removeAll { $0.id == id }
        olderRaces?.removeAll { $0.id == id }
    }

    /// Runs whose kind or notes match. All of them for no text.
    public func runs(matching filter: String) -> [Run] {
        let query = activityKey(filter)
        return query.isEmpty ? latestRuns : latestRuns.filter { run in
            let spanish = Language.$override.withValue(.spanish) { "\(run.kind.name) carrera" }
            return activityKey("\(run.kind.apiTitle) run \(spanish) \(run.title ?? "") \(run.notes)").contains(query)
        }
    }

    /// The runs of Apple Health that are not in the log yet, oldest first. Left out: ones deleted in Klift before (`ignored`), the
    /// same run recorded by a second watch, and one that was typed in: the same day, and within 5% of the distance.
    public func missing(_ found: [HealthRun], ignored: Set<String>) -> [RunBody] {
        let known = Set(runs.compactMap(\.externalId)).union(ignored)
        var taken = runs.compactMap { run in run.startedAt.map { ($0, $0.addingTimeInterval(Double(run.durationS))) } }
        var new: [RunBody] = []
        for run in found.sorted(by: { $0.start < $1.start }) {
            let metres = Int(run.metres.rounded()), seconds = Int(run.seconds.rounded()), day = calendarDay(run.start), end = run.start.addingTimeInterval(run.seconds)
            guard (100...500_000).contains(metres), (1...259_200).contains(seconds), !known.contains(run.id.uuidString) else { continue }
            if taken.contains(where: { run.start < $0.1 && $0.0 < end }) { continue }
            if runs.contains(where: { $0.source == "manual" && $0.performedOn == day && abs($0.distanceM - metres) * 20 <= metres }) { continue }
            taken.append((run.start, end))
            let plan = planned.first { $0.body.kind == .run && $0.body.plannedOn == day }?.body, kind = plan?.runKind ?? .easy
            new.append(RunBody(performedOn: day, startedAt: run.start, distanceM: metres, durationS: seconds, kind: kind, title: kind == .race ? plan?.title ?? "" : "", source: "health", externalId: run.id.uuidString))
        }
        return new
    }
}
