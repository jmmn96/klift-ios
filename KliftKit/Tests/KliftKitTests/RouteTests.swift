import Foundation
import Testing
@testable import KliftKit

private let retiro = RoutePoint(40.4153, -3.6845)

/// Streets every 100 m, north–south and east–west, with the start on a crossing.
private actor Grid: Walks {
    private(set) var calls = 0

    func walk(from: RoutePoint, to: RoutePoint) -> [RoutePoint] {
        calls += 1
        let north = 100 / RoutePoint.metresPerDegree, east = north / cos(retiro.latitude * .pi / 180)
        func corner(_ p: RoutePoint) -> (Double, Double) {
            (retiro.latitude + ((p.latitude - retiro.latitude) / north).rounded() * north,
             retiro.longitude + ((p.longitude - retiro.longitude) / east).rounded() * east)
        }
        let a = corner(from), b = corner(to)
        return [RoutePoint(a.0, a.1), RoutePoint(a.0, b.1), RoutePoint(b.0, b.1)]
    }
}

private actor Refusing: Walks {
    let error: any Error
    private(set) var calls = 0
    init(_ error: any Error) { self.error = error }
    func walk(from: RoutePoint, to: RoutePoint) throws -> [RoutePoint] { calls += 1; throw error }
}

/// Always the same short way, whatever is asked.
private actor Stuck: Walks {
    private(set) var calls = 0
    func walk(from: RoutePoint, to: RoutePoint) -> [RoutePoint] { calls += 1; return [retiro, retiro.moved(50, heading: 0)] }
}

/// The legs it was given, one after the other.
private actor Legs: Walks {
    var legs: [[RoutePoint]]
    init(_ legs: [[RoutePoint]]) { self.legs = legs }
    func walk(from: RoutePoint, to: RoutePoint) -> [RoutePoint] { legs.removeFirst() }
}

private func run(_ extra: String = "") -> String {
    #"{"id":"00000000-0000-0000-0001-000000000001","performed_on":"2026-12-22","started_at":null,"distance_m":5000,"duration_s":1800,"kind":"easy","ascent_m":null,"avg_hr":null,"rpe":null,"notes":"","source":"manual","external_id":null,"created_at":"2026-12-22T10:00:00Z"\#(extra)}"#
}
private func planned(_ extra: String = "") -> String {
    #"{"id":"00000000-0000-0000-0002-000000000001","planned_on":"2026-12-29","kind":"run","title":"","notes":"","routine_id":null,"run_kind":"easy","distance_m":5000,"duration_s":null,"source":"self","status":"planned","steps":[]\#(extra)}"#
}
private func routeLog(run: String? = nil, planned: String? = nil, consent: String? = nil) throws -> Log {
    var json = logJSON().replacingOccurrences(of: #""runs":[],"planned":[]"#, with: #""runs":[\#(run ?? "")],"planned":[\#(planned ?? "")]"#)
    if let consent { json = #"{"consent":\#(consent),"# + json.dropFirst() }
    return try API.decoder.decode(Log.self, from: Data(json.utf8))
}
private func sent(_ value: some Encodable) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: API.encoder.encode(value)) as? [String: Any])
}
private func text(_ value: some Encodable) throws -> String { String(decoding: try API.encoder.encode(value), as: UTF8.self) }

@Suite struct LoopTests {
    @Test(arguments: [3000, 5000, 10_000, 15_000]) func aLoopFitsAndStartsAndEndsWhereYouAre(metres: Int) async throws {
        let loop = try #require(try await LoopFinder(walks: Grid()).loop(from: retiro, metres: metres, try: 0))
        #expect(abs(loop.metres - metres) * 100 <= metres * 7 && loop.twice <= 0.10 && loop.metres == loop.line.metres)
        #expect(loop.corners.first == retiro && loop.corners.last == retiro && loop.corners.count == (metres <= 12_000 ? 5 : 7))
        #expect(loop.line.first!.distance(to: retiro) <= 100 && loop.line.last!.distance(to: retiro) <= 100)
        #expect(zip(loop.line, loop.line.dropFirst()).allSatisfy { $0.distance(to: $1) <= 20 })
        #expect(loop.next > 0 && loop.next <= LoopFinder.headings)
        // the kept corners give the same line again
        #expect(try await line(of: .suggested(loop.corners), walks: Grid()) == loop.line)
    }

    @Test func theSameNumberIsTheSameLoopAndTheNextAnotherOne() async throws {
        let finder = LoopFinder(walks: Grid())
        let first = try #require(try await finder.loop(from: retiro, metres: 5000, try: 0))
        #expect(try await finder.loop(from: retiro, metres: 5000, try: 0) == first)
        let other = try #require(try await finder.loop(from: retiro, metres: 5000, try: first.next))
        #expect(other.corners != first.corners)
    }

    @Test func givesUpAfterFiveHeadings() async throws {
        let water = Refusing(WalkError.noWay), stuck = Stuck()
        #expect(try await LoopFinder(walks: water).loop(from: retiro, metres: 5000, try: 0) == nil)
        #expect(await water.calls == 5)
        #expect(try await LoopFinder(walks: stuck).loop(from: retiro, metres: 5000, try: 0) == nil)
        #expect(await stuck.calls == 5 * 3 * 4)
    }

    @Test func theLimitBeingOfflineAndStoppingAreThrown() async throws {
        let busy = Refusing(WalkError.tooManyRequests)
        await #expect(throws: WalkError.tooManyRequests) { try await LoopFinder(walks: busy).loop(from: retiro, metres: 5000, try: 0) }
        #expect(await busy.calls == 1)
        await #expect(throws: URLError.self) { try await LoopFinder(walks: Refusing(URLError(.notConnectedToInternet))).loop(from: retiro, metres: 5000, try: 0) }
        let stopped = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await LoopFinder(walks: Grid()).loop(from: retiro, metres: 5000, try: 0)
        }
        await #expect(throws: CancellationError.self) { try await stopped.value }
    }

    @Test func aDeadEndAtACornerIsCutOffButNotInADrawing() async throws {
        func at(_ east: Double, _ north: Double) -> RoutePoint { retiro.moved(east, heading: .pi / 2).moved(north, heading: 0) }
        let end = at(200, 100)
        let legs = [[at(0, 0), at(200, 0), end], [end, at(200, 0), at(400, 0)]]
        let cut = try await line(of: .suggested([at(0, 0), end, at(400, 0)]), walks: Legs(legs))
        #expect(abs(cut.metres - 400) <= 20 && cut.allSatisfy { $0.distance(to: end) > 80 })
        let whole = try await line(of: .drawn([at(0, 0), end, at(400, 0)]), walks: Legs(legs))
        #expect(abs(whole.metres - 600) <= 5 && whole.contains(end))
        #expect(try await line(of: .gpx([at(0, 0), end]), walks: Refusing(WalkError.noWay)) == [at(0, 0), end])
    }
}

@Suite struct RouteCodingTests {
    @Test func aPointIsAPairOfFiveDecimals() throws {
        #expect(try text([RoutePoint(40.415301234, -3.684498765)]) == "[[40.4153,-3.6845]]")
        #expect(try API.decoder.decode([RoutePoint].self, from: Data("[[40.4153,-3.6845]]".utf8)) == [retiro])
        #expect(abs(retiro.distance(to: retiro.moved(1000, heading: 1)) - 1000) < 2)
    }

    @Test func aRouteGoesWithARunOnlyWhenSet() throws {
        var body = RunBody(performedOn: "2026-12-22", distanceM: 5000, durationS: 1800)
        #expect(try sent(body)["route"] == nil)
        body.route = .drawn([retiro, retiro])
        let route = try #require(try sent(body)["route"] as? [String: Any])
        #expect(route["by"] as? String == "corners" && route["source"] as? String == "drawn" && (route["points"] as? [[Double]])?.count == 2)
        body.route = .takenOff
        #expect((try sent(body)["route"] as? [String: Any])?["points"] as? [[Double]] == [])
        #expect(RunRoute.suggested([retiro]).by == .corners && RunRoute.health([retiro]).by == .line && RunRoute.health([retiro]).source == .health)
    }

    @Test func wordsOfANewerServerDoNotFail() throws {
        let route = try API.decoder.decode(RunRoute.self, from: Data(#"{"by":"tiles","source":"strava","points":[[40.4153,-3.6845]]}"#.utf8))
        #expect(route.by == .unknown && route.source == .unknown && route.points == [retiro])
    }

    @Test func aDraftCarriesItAndAnOldOneOpens() throws {
        var draft = RunDraft(today: "2026-12-22")
        let old = try JSONDecoder().decode(RunDraft.self, from: JSONEncoder().encode(draft))
        #expect(old.route == nil && !old.isDirty)
        draft.route = .gpx([retiro, retiro.moved(100, heading: 0)])
        #expect(draft.isDirty)
        #expect(try JSONDecoder().decode(RunDraft.self, from: JSONEncoder().encode(draft)) == draft)
        (draft.distance, draft.minutes) = ("5", "30")
        #expect(try draft.body().route == draft.route)
        let editing = RunDraft(editing: try routeLog(run: run(#","has_route":true"#)).runs[0])
        #expect(try editing.route == nil && editing.body().route == nil)
    }

    @Test func anOlderServerAndCopyStillOpen() throws {
        let old = try routeLog(run: run(), planned: planned())
        #expect(old.runs[0].hasRoute == nil && old.planned[0].body.hasRoute == nil && old.consent == nil)
        #expect(!old.knowsRoutes && !old.needsToAgreeToRoutes)
        // version 1 of the notice: a server without routes
        let before = try routeLog(consent: #"{"version":1,"agreed":null,"needed":true}"#)
        #expect(!before.knowsRoutes && !before.needsToAgreeToRoutes)
        let new = try routeLog(run: run(#","has_route":true"#), planned: planned(#","has_route":false"#), consent: #"{"version":2,"agreed":1,"needed":true}"#)
        #expect(new.runs[0].hasRoute == true && new.planned[0].body.hasRoute == false && new.knowsRoutes && new.needsToAgreeToRoutes)
        #expect(try routeLog(consent: #"{"version":2,"agreed":2,"needed":false}"#).knowsRoutes)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try LogCopy(folder: folder).save(new)
        let back = try #require(LogCopy(folder: folder).load())
        #expect(back.runs == new.runs && back.planned == new.planned && back.consent == new.consent)
    }

    @Test func aPlannedRunKeepsItsRouteUnlessItIsAnotherRun() throws {
        var body = try routeLog(planned: planned(#","has_route":true"#)).planned[0].body
        body.status = "done"
        var out = try sent(body.checked())
        #expect(out["has_route"] == nil && out["route"] == nil)
        body.route = .suggested([retiro, retiro])
        out = try sent(body.checked())
        #expect(out["route"] != nil && out["has_route"] == nil)
        body.change(distance: 5000, .easy)
        #expect(body.hasRoute == true)
        body.change(distance: 6000, .easy)
        #expect(body.hasRoute == false)
        body.kind = .gym
        #expect(try body.checked().route == nil)
    }

    @Test func howFarToSuggest() throws {
        var body = PlannedBody(on: "2026-12-29", .run)
        #expect(body.metresToSuggest == nil)
        body.durationS = 1950
        #expect(body.metresToSuggest == 5000) // at 6:30 /km
        (body.paceFastS, body.paceSlowS) = (290, 310)
        #expect(body.metresToSuggest == 6500)
        let steps = #"[{"block":1,"repeats":1,"kind":"warmup","distance_m":1500},{"block":2,"repeats":6,"kind":"work","distance_m":400},{"block":2,"repeats":6,"kind":"recovery","duration_s":78},{"block":3,"repeats":1,"kind":"cooldown","duration_s":300,"pace_fast_s":300,"pace_slow_s":300}]"#
        body.steps = try API.decoder.decode([RunStep].self, from: Data(steps.utf8))
        #expect(body.metresToSuggest == 1500 + 2400 + 1200 + 1000)
        body.distanceM = 8000
        #expect(body.metresToSuggest == 8000)
        body.runKind = .race
        #expect(body.metresToSuggest == nil)
        (body.runKind, body.distanceM) = (.long, 50_000)
        #expect(body.metresToSuggest == nil)
        (body.kind, body.distanceM) = (.gym, 5000)
        #expect(body.metresToSuggest == nil)
    }

    @Test func saysWhenARouteStartsFarAway() {
        let route = RunRoute.drawn([retiro, retiro])
        #expect(route.startsFar(from: retiro.moved(900, heading: 0)) == nil && RunRoute.takenOff.startsFar(from: retiro) == nil)
        #expect(abs(route.startsFar(from: retiro.moved(42_000, heading: 0))! - 42_000) < 100)
    }

    @Test func asksForRoutesAndAgrees() async throws {
        let id = UUID()
        let http = FakeHTTP([(#"{"by":"line","source":"gpx","points":[[40.4153,-3.6845],[40.416,-3.6845]]}"#, 200), ("{}", 404),
                             ("{}", 200), (#"{"version":2,"agreed":2,"needed":false}"#, 200)])
        let api = SaveTests().api(http)
        #expect(try await api.route(of: id)?.points.count == 2)
        #expect(try await api.route(ofPlanned: id) == nil)
        #expect(try await api.agree(version: 2) == Consent(version: 2, agreed: 2, needed: false))
        let requests = await http.asked
        #expect(requests[0].url!.path.hasSuffix("runs/\(id.uuidString.lowercased())/route") && requests[1].url!.path.hasSuffix("planned/\(id.uuidString.lowercased())/route"))
        let body = try #require(try JSONSerialization.jsonObject(with: requests.last!.httpBody!) as? [String: Any])
        #expect(requests.last!.httpMethod == "PUT" && body["version"] as? Int == 2)
        #expect(["old_enough", "in_offered_country", "health_data"].allSatisfy { body[$0] as? Bool == true })
    }

    @Test func aRefusedRouteSaysWhy() async throws {
        let api = SaveTests().api(FakeHTTP([("{}", 200), (#"{"detail":"Agree first"}"#, 403)]))
        var body = RunBody(performedOn: "2026-12-22", distanceM: 5000, durationS: 1800)
        body.route = .drawn([retiro, retiro])
        await #expect(throws: KliftError.refused("Agree first")) { try await api.add(body) }
    }

    @Test func aPlanWhoseAnswerGotLostIsFoundDespiteItsRoute() async throws {
        let lost = logJSON().replacingOccurrences(of: #""planned":[]"#, with: #""planned":[\#(planned(#","has_route":true"#))]"#)
        let api = SaveTests().api(FakeHTTP([("{}", 200), ("", 500), (lost, 200)]))
        var body = try routeLog(planned: planned()).planned[0].body
        body.route = .suggested([retiro, retiro])
        #expect(try await api.save(body, id: nil, in: try routeLog()).body.hasRoute == true)
    }
}

@Suite struct GPXTests {
    private func gpx(_ inside: String, head: String = "") -> Data {
        Data(#"<?xml version="1.0"?>\#(head)<gpx xmlns="http://www.topografix.com/GPX/1/1" version="1.1">\#(inside)</gpx>"#.utf8)
    }
    private let points = #"<trkpt lat="40.4153" lon="-3.6845"><ele>650</ele><time>2026-12-22T10:00:00Z</time></trkpt><trkpt lat="40.4163" lon="-3.6845"/>"#
    private func problem(_ data: Data) -> String? {
        do { _ = try GPXFile.read(data); return nil } catch { return (error as? DraftProblem)?.message }
    }

    @Test func readsTheTrackElseTheRoute() throws {
        let track = [retiro, RoutePoint(40.4163, -3.6845)]
        #expect(try GPXFile.read(gpx("<metadata><name>Park</name></metadata><rte><rtept lat=\"1\" lon=\"2\"/></rte><trk><trkseg>\(points)</trkseg></trk>")) == track)
        #expect(try GPXFile.read(gpx("<rte><rtept lat=\"40.4153\" lon=\"-3.6845\"/><rtept lat=\"999\" lon=\"0\"/><rtept lat=\"40.4163\" lon=\"-3.6845\"/></rte>")) == track)
    }

    @Test func saysWhatIsWrong() {
        #expect(problem(Data("not xml".utf8)) == "That is not a GPX file")
        #expect(problem(Data("<kml><trkpt lat=\"1\" lon=\"2\"/></kml>".utf8)) == "That is not a GPX file")
        #expect(problem(gpx("<trk><trkseg>\(points)")) == "That is not a GPX file") // broken
        #expect(problem(gpx("<wpt lat=\"40\" lon=\"-3\"/>")) == "That file has no route in it")
        #expect(problem(Data()) == "That is not a GPX file")
        #expect(problem(Data(count: 10_000_001)) == "That file is too large")
    }

    @Test func declaredEntitiesAreRefused() {
        let inside = "<name>&a;</name><trk><trkseg>\(points)</trkseg></trk>"
        #expect(problem(gpx(inside, head: #"<!DOCTYPE gpx [<!ENTITY a "aaaa">]>"#)) == "That is not a GPX file")
        #expect(problem(gpx(inside, head: #"<!DOCTYPE gpx [<!ENTITY a SYSTEM "file:///etc/hosts">]>"#)) == "That is not a GPX file")
    }

    @Test func simplifyKeepsTheShapeAndTheEnds() {
        // 1 km north, then 1 km east, a point every metre
        let turn = retiro.moved(1000, heading: 0)
        let line = (0...1000).map { retiro.moved(Double($0), heading: 0) } + (1...1000).map { turn.moved(Double($0), heading: .pi / 2) }
        let short = line.simplified(to: 500)
        #expect(short.count <= 500 && short.first == line.first && short.last == line.last && short.contains { $0.distance(to: turn) < 2 })
        #expect(abs(short.metres - line.metres) < 20)
        let three = line.simplified(to: 3)
        #expect(three.count == 3 && three[1].distance(to: turn) < 2)
        #expect(Array(line.prefix(10)).simplified(to: 500) == Array(line.prefix(10)))
        // a long zigzag comes to exactly what fits
        let zigzag = (0..<5000).map { retiro.moved(Double($0) * 3, heading: 0).moved($0 % 2 == 0 ? 0 : 20, heading: .pi / 2) }
        #expect(RunRoute.gpx(zigzag).points.count == 500)
    }
}

@Suite struct BroughtRouteTests {
    /// A route that came along from the planned run is no change of yours: Cancel doesn't ask. Another one, or one you added, does.
    @Test func aRouteThatCameAlongLeavesTheDraftClean() throws {
        var draft = RunDraft(doing: PlannedWorkout(id: UUID(), body: PlannedBody(on: "2026-12-29", .run)), today: "2026-12-29")
        #expect(!draft.isDirty && !draft.hasBrought)
        draft.bring(.suggested([retiro, RoutePoint(40.42, -3.6845), retiro]))
        #expect(!draft.isDirty && draft.hasBrought)
        let kept = try JSONDecoder().decode(RunDraft.self, from: JSONEncoder().encode(draft))
        #expect(kept == draft && !kept.isDirty)
        draft.route = .drawn([retiro, RoutePoint(40.42, -3.6845)])
        #expect(draft.isDirty)
        draft.route = nil // taken off: it isn't fetched again
        #expect(!draft.isDirty && draft.hasBrought)
    }
}
