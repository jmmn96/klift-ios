import Foundation
import Testing
@testable import KliftKit

/// noon is Friday 25 December 2026. klift ADR 0054.
private func race(_ id: String = "getafe", on heldOn: String = "2027-01-31", closes: String? = "2027-01-25", usually: Bool = false, _ entries: String? = "open", name: String = "Getafe Half") throws -> CityRace {
    let day = closes.map { "\"\($0)\"" } ?? "null", state = entries.map { "\"\($0)\"" } ?? "null"
    return try API.decoder.decode(CityRace.self, from: Data(#"{"id":"\#(id)","city":"madrid","held_on":"\#(heldOn)","starts_at":null,"name":"\#(name)","place":"Getafe","distances_m":[21097],"url":"https://example.org","closes_on":\#(day),"closes_usually":\#(usually),"entries":\#(state)}"#.utf8))
}
private func list(_ races: CityRace...) -> RaceList { RaceList(checkedOn: "2026-12-26", cities: [], races: races) }
/// Noon, some days after 25 December.
private func later(_ days: Int) -> Date { noon.addingTimeInterval(Double(days) * 86_400) }

@Suite struct RaceReminderTests {
    @Test func whetherYouCanStillEnter() throws {
        #expect(try race().entry(now: noon) == .closes("2027-01-25", usually: false) && race(usually: true).entry(now: later(31)) == .closes("2027-01-25", usually: true)) // the last day counts
        #expect(try race().entry(now: later(32)) == .closed("2027-01-25"))
        #expect(try race("a", "full").entry(now: noon) == .full && race("a", "full").entry(now: later(32)) == .full)
        #expect(try race(closes: nil).entry(now: noon) == .open && race(closes: nil, "later").entry(now: noon) == .later && race(closes: nil, nil).entry(now: noon) == .unknown)
        #expect(try race(closes: nil, "a word from the future").entry(now: noon) == .unknown)
        // an older server, or the list that an older app kept
        let old = try API.decoder.decode(CityRace.self, from: Data(#"{"id":"a","city":"leeds","held_on":"2027-06-13","starts_at":null,"name":"Leeds 10K","place":"Leeds","distances_m":[10000],"url":"https://example.org"}"#.utf8))
        #expect(old.entry(now: noon) == .unknown && !old.canRemind(now: noon))
    }

    @Test func onlyARaceWithADayCanRemindYou() throws {
        #expect(try race().canRemind(now: noon))
        #expect(try !race(closes: nil).canRemind(now: noon) && !race(closes: "2027-01-25", "full").canRemind(now: noon) && !race().canRemind(now: later(32)))
        #expect(try !race(on: "2026-12-25", closes: "2026-12-25").canRemind(now: noon)) // it is today: too late for a week's notice
    }

    @Test func theAlertComesAWeekBeforeAtTen() throws {
        let alert = try #require(try RaceReminder(race()).alert(now: noon, checkedOn: "2026-12-26"))
        #expect(alert.at == DateComponents(year: 2027, month: 1, day: 18, hour: 10) && alert.id == "getafe")
        #expect(alert.title == "Getafe Half: a week left to enter" && alert.body.contains("Entries close on") && alert.body.contains("There were places left on"))
        let unsure = try #require(try RaceReminder(race(usually: true, nil)).alert(now: noon, checkedOn: "2026-12-26"))
        #expect(unsure.body.contains("Entries usually close on") && unsure.body.contains("doesn't know if there are places left"))
    }

    @Test func noAlertWhenItIsFullOrTooLate() throws {
        func alert(_ race: CityRace, _ now: Date) -> RaceAlert? { RaceReminder(race).alert(now: now, checkedOn: "2026-12-26") }
        #expect(try alert(race(closes: "2027-01-25", "full"), noon) == nil && alert(race(closes: nil), noon) == nil)
        #expect(try alert(race(), later(23)) != nil && alert(race(), later(25)) == nil && alert(race(), later(40)) == nil) // less than a week: the banner is there at once
    }

    @Test func theBannerIsThereInTheLastWeek() throws {
        let reminder = try RaceReminder(race())
        #expect(reminder.firstDay == "2027-01-18")
        #expect(!reminder.isDue(now: later(23)) && reminder.isDue(now: later(24)) && reminder.isDue(now: later(31)) && !reminder.isDue(now: later(32)))
        #expect(try !RaceReminder(race(closes: "2027-01-25", "full")).isDue(now: later(24)))
        let both = try [RaceReminder(race("b", closes: "2027-01-28")), RaceReminder(race("a")), RaceReminder(race("c", closes: "2027-01-10"))]
        #expect(both.due(now: later(28)).map(\.id) == ["a", "b"])
    }

    @Test func theNewListChangesTheReminder() throws {
        let old = try [RaceReminder(race())], full = try old.updated(with: list(race(closes: "2027-01-25", "full")), now: noon)
        #expect(full.count == 1 && full.due(now: later(24)).isEmpty && full.alerts(now: noon, checkedOn: "2026-12-26").isEmpty) // it stays: places can come back
        #expect(try full.updated(with: list(race()), now: noon).alerts(now: noon, checkedOn: "2026-12-26").count == 1)
        #expect(try old.updated(with: list(race(closes: "2027-01-20")), now: noon)[0].firstDay == "2027-01-13")
        #expect(try old.updated(with: list(race("other", name: "Other")), now: noon).isEmpty) // off the list
        #expect(try old.updated(with: list(race()), now: later(32)).isEmpty) // over
    }

    @Test func aRaceThatMovedIsFoundByItsName() throws {
        let old = try [RaceReminder(race())], moved = try race("new", on: "2027-02-07", closes: "2027-02-01")
        #expect(old.updated(with: list(moved), now: noon).map(\.id) == ["new"])
        #expect(try old.updated(with: list(moved, race("third", on: "2027-02-28", closes: "2027-02-22")), now: noon).isEmpty) // which one?
        #expect(try old.updated(with: list(race("far", on: "2027-06-07", closes: "2027-06-01")), now: noon).isEmpty)
    }

    @Test func theSoonestAlertsFitInWhatIOSKeeps() throws {
        let many = try (0..<70).map { try RaceReminder(race("\($0)", on: "2027-12-31", closes: calendarDay(noon, addingDays: 300 - $0))) }
        let alerts = many.alerts(now: noon, checkedOn: "2026-12-26")
        #expect(alerts.count == 50 && alerts[0].id == "69")
    }

    @Test func aReminderIsKeptOnThePhone() throws {
        let reminder = try RaceReminder(race())
        #expect(try JSONDecoder().decode([RaceReminder].self, from: JSONEncoder().encode([reminder])) == [reminder])
    }
}
