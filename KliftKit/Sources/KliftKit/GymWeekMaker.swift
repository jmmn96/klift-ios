import Foundation

/// "Let Klift make my routines" (klift ADR 0056): a routine for each gym day, by the fixed rules of `RoutineMaker`. A proposal: nothing is saved
/// until you accept it. The days share one count of sets, so a muscle that had little on one day comes first on the next.
public struct GymWeekPlan: Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case fullBody, upper, lower, chestShoulders, backArms, legs

        var name: String {
            switch self {
            case .fullBody: tr("Full body")
            case .upper: tr("Upper body")
            case .lower: tr("Lower body")
            case .chestShoulders: tr("Chest and shoulders")
            case .backArms: tr("Back and arms")
            case .legs: tr("Legs and core")
            }
        }
        /// Keys of `RoutineGroup`.
        var groups: Set<String> {
            switch self {
            case .fullBody: ["legs", "chest", "back", "shoulders"]
            case .upper: ["chest", "back", "shoulders", "arms"]
            case .lower, .legs: ["legs", "core"]
            case .chestShoulders: ["chest", "shoulders"]
            case .backArms: ["back", "arms"]
            }
        }
        var isForLegs: Bool { self == .lower || self == .legs }
    }

    public struct Choice: Identifiable, Sendable {
        /// Of the routine that is made when you accept it.
        public let id: UUID
        public let routine: RoutineMaker
    }

    public struct Day: Identifiable, Sendable {
        /// 1 = Monday.
        public let weekday: Int
        /// "Full body A". Empty on a day without a routine.
        public let name: String
        public let kind: Kind?
        public let choices: [Choice]
        public fileprivate(set) var index = 0
        public var made: Choice? { choices.indices.contains(index) ? choices[index] : nil }
        public var id: Int { weekday }
    }

    public private(set) var days: [Day] = []

    /// The most days that get a routine. On a seventh day you rest.
    public static let mostDays = 6

    /// What is trained on how many days (the owner, 26 Dec 2026): the whole body up to three, upper and lower body with four, more divided from five.
    static func kinds(_ count: Int) -> [Kind] {
        switch count {
        case ...0: []
        case 1...3: Array(repeating: .fullBody, count: count)
        case 4: [.upper, .lower, .upper, .lower]
        case 5: [.upper, .lower, .chestShoulders, .backArms, .legs]
        default: [.chestShoulders, .backArms, .legs, .chestShoulders, .backArms, .legs]
        }
    }

    /// `wish.groups` is not used: the days decide that.
    public init(_ weekdays: Set<Int>, _ wish: RoutineMaker.Wish, log: Log, now: Date) {
        let chosen = weekdays.filter { (1...7).contains($0) }.sorted(), trained = Array(chosen.prefix(Self.mostDays))
        let kinds = Self.inOrder(Self.kinds(trained.count), on: trained, around: Self.bigRunDays(log, now: now))
        var week: [Muscle: Double] = [:], used = Set<Int>(), taken = Set(log.routines.map { Log.normal($0.name) }), times: [Kind: Int] = [:]
        for (weekday, kind) in zip(trained, kinds) {
            var wish = wish
            wish.groups = kind.groups
            let all = RoutineMaker.choices(wish, log: log, now: now, week: week).filter { !$0.items.isEmpty }
            // First the one that has the least in common with the days before it. The order stays the same on a tie
            func shared(_ made: RoutineMaker) -> Int { made.items.count { used.contains($0.id) } }
            let choices = all.enumerated().sorted { (shared($0.element), $0.offset) < (shared($1.element), $1.offset) }.map { Choice(id: UUID(), routine: $0.element) }
            var name = kind.name
            if kinds.count(where: { $0 == kind }) > 1 { name += " \(["A", "B", "C"][times[kind, default: 0]])" }
            times[kind, default: 0] += 1
            name = ([name] + (2...99).map { "\(name) \($0)" }).first { !taken.contains(Log.normal($0)) } ?? name
            taken.insert(Log.normal(name))
            days.append(Day(weekday: weekday, name: choices.isEmpty ? "" : name, kind: kind, choices: choices))
            for item in choices.first?.routine.items ?? [] {
                used.insert(item.id)
                for (muscle, sets) in item.work { week[muscle, default: 0] += sets }
            }
        }
        days += chosen.dropFirst(Self.mostDays).map { Day(weekday: $0, name: "", kind: nil, choices: []) }
    }

    /// Other exercises for one day. The other days stay.
    public mutating func change(_ weekday: Int) {
        guard let i = days.firstIndex(where: { $0.weekday == weekday }), days[i].choices.count > 1 else { return }
        days[i].index = (days[i].index + 1) % days[i].choices.count
    }

    /// Working sets in the week for each muscle, a secondary one as half.
    public var sets: [Muscle: Double] {
        days.reduce(into: [:]) { sum, day in for item in day.made?.routine.items ?? [] { for (muscle, sets) in item.work { sum[muscle, default: 0] += sets } } }
    }

    /// The weekdays of the long and hard runs in the plan of the next four weeks.
    static func bigRunDays(_ log: Log, now: Date) -> Set<Int> {
        let last = calendarDay(now, addingDays: 28)
        return Set(log.upcoming(now: now).filter { $0.body.kind == .run && $0.body.isBig && $0.body.runKind != .race && $0.body.plannedOn <= last }.compactMap { weekday(of: $0.body.plannedOn) })
    }

    /// The same kinds in turn, but starting with another one when that keeps leg days away from the day before a long or hard run, and then from the
    /// day itself.
    static func inOrder(_ kinds: [Kind], on days: [Int], around runs: Set<Int>) -> [Kind] {
        func cost(_ order: [Kind]) -> Int {
            zip(order, days).reduce(0) { $0 + ($1.0.isForLegs ? (runs.contains($1.1 % 7 + 1) ? 2 : 0) + (runs.contains($1.1) ? 1 : 0) : 0) }
        }
        let turns = kinds.indices.map { Array(kinds[$0...] + kinds[..<$0]) }
        return turns.enumerated().min { (cost($0.element), $0.offset) < (cost($1.element), $1.offset) }?.element ?? kinds
    }
}

extension RoutineMaker.Item {
    /// The sets this gives each muscle: whole ones for a primary muscle, half ones for a secondary.
    var work: [(Muscle, Double)] {
        exercise.primaryMuscles.compactMap(Muscle.init).map { ($0, Double(sets)) } + exercise.secondaryMuscles.compactMap(Muscle.init).map { ($0, Double(sets) / 2) }
    }
}
