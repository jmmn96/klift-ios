import Foundation

/// If you can still enter a race, as far as Klift knows (klift ADR 0054).
public enum RaceEntry: Equatable, Sendable {
    /// Nobody can enter by themselves any more, also after a ballot.
    case full
    case closed(String)
    /// The last day to enter. `usually` is the organiser's rule for all their races, not a day they gave for this one.
    case closes(String, usually: Bool)
    /// Not open yet, or between two sales.
    case later
    /// Open, and the organiser doesn't say until when.
    case open
    case unknown
}

extension CityRace {
    public func entry(now: Date) -> RaceEntry {
        if entries == "full" { return .full }
        if let closesOn { return closesOn < calendarDay(now) ? .closed(closesOn) : .closes(closesOn, usually: closesUsually ?? false) }
        return switch entries { case "later": .later; case "open": .open; default: .unknown }
    }

    /// Only with a day from the organiser: Klift never guesses one.
    public func canRemind(now: Date) -> Bool {
        if case .closes = entry(now: now) { heldOn > calendarDay(now) } else { false }
    }
}

/// A notification, at a time on this phone's clock.
public struct RaceAlert: Equatable, Identifiable, Sendable {
    /// The race's.
    public let id: String
    public let at: DateComponents
    public let title, body: String
}

/// A race you want to hear about a week before entries close. It stays on this phone, like the city you look at: the server never learns it.
/// It has the race itself, so that the banner needs no connection.
public struct RaceReminder: Codable, Equatable, Identifiable, Sendable {
    static let days = 7, hour = 10

    public let race: CityRace

    public init(_ race: CityRace) { self.race = race }

    public var id: String { race.id }

    /// A week before the last day to enter.
    public var firstDay: String? { race.closesOn.flatMap(calendarDate).map { calendarDay($0, addingDays: -Self.days) } }

    /// The banner on Today: in the last week, and not for a race that is full.
    public func isDue(now: Date) -> Bool {
        guard race.canRemind(now: now), let firstDay else { return false }
        return firstDay <= calendarDay(now)
    }

    /// Nil when its moment is over, or when there is nothing left to enter.
    public func alert(now: Date, checkedOn: String) -> RaceAlert? {
        guard case .closes(let day, let usually) = race.entry(now: now), race.canRemind(now: now), let firstDay, let first = calendarDate(firstDay) else { return nil }
        var at = gregorian.dateComponents([.year, .month, .day], from: first)
        at.hour = Self.hour
        guard let moment = gregorian.date(from: at), moment > now else { return nil }
        // It was made days ago, so it says when Klift looked: the race can be full by now.
        let places = race.entries == "open" ? tr("There were places left on \(Self.text(checkedOn)).") : tr("Klift doesn't know if there are places left.")
        let closes = Self.text(day, weekday: true), held = Self.text(race.heldOn)
        return RaceAlert(id: id, at: at, title: tr("\(race.name): a week left to enter"),
                         body: usually ? tr("Entries usually close on \(closes). \(places) The race is on \(held).")
                             : tr("Entries close on \(closes). \(places) The race is on \(held)."))
    }

    private static func text(_ day: String, weekday: Bool = false) -> String {
        let style = Date.FormatStyle.dateTime.day().month(.wide)
        return calendarDate(day)?.formatted(weekday ? style.weekday(.wide) : style) ?? day
    }
}

extension [RaceReminder] {
    /// With what the new list says: a race can be full, and its days can move. One that is over, or that Klift took off the list, goes away.
    public func updated(with list: RaceList, now: Date) -> [RaceReminder] {
        compactMap { old in
            guard let race = list.race(like: old.race), race.heldOn > calendarDay(now) else { return nil }
            if case .closed = race.entry(now: now) { return nil }
            return RaceReminder(race)
        }
    }

    public func due(now: Date) -> [RaceReminder] {
        filter { $0.isDue(now: now) }.sorted { ($0.race.closesOn ?? "", $0.race.heldOn) < ($1.race.closesOn ?? "", $1.race.heldOn) }
    }

    /// The first ones first. iOS keeps no more than 64 for an app, and the rest timer needs one.
    public func alerts(now: Date, checkedOn: String) -> [RaceAlert] {
        sorted { ($0.firstDay ?? "") < ($1.firstDay ?? "") }.compactMap { $0.alert(now: now, checkedOn: checkedOn) }.prefix(50).map(\.self)
    }
}

extension RaceList {
    /// The same race. When its day moved its id is another one, and the name has to tell: some are held every month, so only if there is one nearby.
    func race(like old: CityRace) -> CityRace? {
        if let same = races.first(where: { $0.id == old.id }) { return same }
        guard let day = calendarDate(old.heldOn) else { return nil }
        let near = calendarDay(day, addingDays: -60)...calendarDay(day, addingDays: 60)
        let named = races.filter { $0.city == old.city && $0.name == old.name && near.contains($0.heldOn) }
        return named.count == 1 ? named[0] : nil
    }
}
