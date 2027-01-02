import Foundation

// Routes of runs (klift ADR 0078). Apple's licence forbids keeping its lines, so a route that Apple made is kept as the corner
// points that Klift chose, or you tapped, and the line is asked again each time. A line from a file or Apple Health is yours.

/// A place: latitude and longitude, to 5 decimals (about a metre). `[lat, lon]` in the API.
public struct RoutePoint: Codable, Hashable, Sendable {
    public let latitude, longitude: Double

    public init(_ latitude: Double, _ longitude: Double) {
        (self.latitude, self.longitude) = ((latitude * 100_000).rounded() / 100_000, (longitude * 100_000).rounded() / 100_000)
    }

    public init(from decoder: any Decoder) throws {
        var pair = try decoder.unkeyedContainer()
        self.init(try pair.decode(Double.self), try pair.decode(Double.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var pair = encoder.unkeyedContainer()
        try pair.encode(latitude)
        try pair.encode(longitude)
    }

    static let metresPerDegree = 111_320.0

    /// In metres. Flat earth around the two (equirectangular): far better than needed for a run.
    public func distance(to other: RoutePoint) -> Double {
        let north = (latitude - other.latitude) * Self.metresPerDegree
        let east = (longitude - other.longitude) * Self.metresPerDegree * cos((latitude + other.latitude) / 2 * .pi / 180)
        return (north * north + east * east).squareRoot()
    }

    /// The point so many metres away. The heading is in radians, clockwise from north.
    func moved(_ metres: Double, heading: Double) -> RoutePoint {
        RoutePoint(latitude + metres * cos(heading) / Self.metresPerDegree,
                   longitude + metres * sin(heading) / (Self.metresPerDegree * cos(latitude * .pi / 180)))
    }
}

/// A route as the server keeps it, and as it is sent with a run or a planned run. Nil there = it stays as it is; `takenOff` removes it.
public struct RunRoute: Codable, Equatable, Sendable {
    /// `corners`: the line is walked again from these points. `line`: the points are the line.
    public enum By: String, Codable, Sendable {
        case corners, line, unknown
        public init(from decoder: any Decoder) throws { self = By(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown }
    }
    public enum Source: String, Codable, Sendable {
        case klift, drawn, gpx, health, unknown
        public init(from decoder: any Decoder) throws { self = Source(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown }
    }

    /// The most the server takes of a line and of corner points.
    public static let maxPoints = 500, maxCorners = 50

    public let by: By
    public let source: Source
    public let points: [RoutePoint]

    private init(_ by: By, _ source: Source, _ points: [RoutePoint]) { (self.by, self.source, self.points) = (by, source, points) }

    /// A suggestion that was accepted: `Loop.corners`.
    public static func suggested(_ corners: [RoutePoint]) -> RunRoute { RunRoute(.corners, .klift, corners) }
    /// The points you tapped, at most `maxCorners`.
    public static func drawn(_ points: [RoutePoint]) -> RunRoute { RunRoute(.corners, .drawn, points) }
    /// A line of a GPX file, made short enough here.
    public static func gpx(_ line: [RoutePoint]) -> RunRoute { RunRoute(.line, .gpx, line.simplified(to: maxPoints)) }
    /// A line of Apple Health, made short enough here.
    public static func health(_ line: [RoutePoint]) -> RunRoute { RunRoute(.line, .health, line.simplified(to: maxPoints)) }
    /// Takes the route off a run. Not called `none`: on an optional that would mean nil, which leaves it. The server ignores the words.
    public static let takenOff = RunRoute(.line, .gpx, [])

    /// Metres from `here` to where it starts, when that is more than 1 km.
    public func startsFar(from here: RoutePoint) -> Int? {
        guard let start = points.first else { return nil }
        let metres = start.distance(to: here)
        return metres > 1000 ? Int(metres.rounded()) : nil
    }
}

/// Walking directions. The app asks Apple Maps; tests fake it. `walk` returns the line from one point to the other.
/// Throw `WalkError.noWay` only when there is no way between them: any other error stops the search and reaches the screen.
public protocol Walks: Sendable {
    func walk(from: RoutePoint, to: RoutePoint) async throws -> [RoutePoint]
}

public enum WalkError: LocalizedError, Equatable {
    /// Such as across water.
    case noWay
    /// Apple's limit on how often it is asked.
    case tooManyRequests

    public var errorDescription: String? {
        switch self {
        case .noWay: tr("There is no way to walk there.")
        case .tooManyRequests: tr("Apple Maps is busy. Try again in a minute.")
        }
    }
}

extension Walks {
    /// The line through these points, with points at most 15 m apart. `cutting`: where the way into a point is also the way out, it is cut off.
    func line(through points: [RoutePoint], cutting: Bool) async throws -> [RoutePoint] {
        var line: [RoutePoint] = []
        for (from, to) in zip(points, points.dropFirst()) where from != to {
            try Task.checkCancellation()
            let leg = try await walk(from: from, to: to)
            guard !leg.isEmpty else { throw WalkError.noWay }
            var rest = leg.sampled(every: 15)[...]
            if cutting {
                while line.count > 2, rest.count > 2, line[line.count - 2].distance(to: rest[rest.startIndex + 1]) < 18 {
                    line.removeLast()
                    rest.removeFirst()
                }
            }
            if line.last == rest.first { rest = rest.dropFirst() }
            line += rest
        }
        return line
    }
}

/// The line to show for a kept route. A suggested one loses its dead ends, as when it was found; a drawn one keeps every way
/// you tapped, also there and back. Keep it in memory only.
public func line(of route: RunRoute, walks: any Walks) async throws -> [RoutePoint] {
    switch route.by {
    case .corners: try await walks.line(through: route.points, cutting: route.source == .klift)
    case .line, .unknown: route.points
    }
}

/// A suggested loop.
public struct Loop: Equatable, Sendable {
    /// Start, corner points, start again: what is kept.
    public let corners: [RoutePoint]
    /// Apple's way along them: shown, never kept or sent.
    public let line: [RoutePoint]
    /// The length of the line.
    public let metres: Int
    /// The part of it, 0 to 1, that is run twice.
    public let twice: Double
    /// What to give as `try` for another route.
    public let next: Int
}

/// Finds a loop of a given length that starts and ends where you are: corner points on a circle through the start, walked by `Walks`.
/// The same number gives the same loop.
public struct LoopFinder: Sendable {
    /// Headings tried before giving up. After nil, `try + headings` goes on with other ones.
    public static let headings = 5

    private let walks: any Walks
    public init(walks: any Walks) { self.walks = walks }

    public func loop(from start: RoutePoint, metres: Int, try number: Int) async throws -> Loop? {
        for number in number..<number + Self.headings {
            if let found = try await attempt(from: start, wanted: Double(metres), number: number) { return found }
        }
        return nil
    }

    /// One heading: the circle grows or shrinks, at most three times, until the length fits.
    private func attempt(from start: RoutePoint, wanted: Double, number: Int) async throws -> Loop? {
        let heading = (Double(number) * 137.5 + 20) * .pi / 180
        let count = wanted <= 12_000 ? 3 : 5
        var radius = wanted / (2 * .pi * 1.25), best: (off: Double, loop: Loop)?
        for _ in 0..<3 {
            let centre = start.moved(radius, heading: heading)
            let corners = [start] + (1...count).map { centre.moved(radius, heading: heading + .pi + Double($0) * 2 * .pi / Double(count + 1)) } + [start]
            let line: [RoutePoint]
            do { line = try await walks.line(through: corners, cutting: true) } catch WalkError.noWay { break }
            let got = line.length
            guard got > 0, let first = line.first, let last = line.last else { break }
            let off = abs(got - wanted) / wanted
            if off <= 0.07, first.distance(to: start) <= 100, last.distance(to: start) <= 100, off < best?.off ?? 1 {
                let twice = line.twice
                if twice <= 0.10 { best = (off, Loop(corners: corners, line: line, metres: Int(got.rounded()), twice: twice, next: number + 1)) }
            }
            if off <= 0.05 { break }
            radius *= wanted / got
        }
        return best?.loop
    }
}

extension [RoutePoint] {
    /// The length of the line through them.
    var length: Double { zip(self, dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) } }
    /// The same, in whole metres.
    public var metres: Int { Int(length.rounded()) }

    /// Extra points on the straight parts, so that no two are more than this apart.
    func sampled(every metres: Double) -> [RoutePoint] {
        guard var from = first else { return [] }
        var out = [from]
        for to in dropFirst() {
            let parts = Swift.max(1, Int((from.distance(to: to) / metres).rounded(.up)))
            for part in 1..<parts {
                let t = Double(part) / Double(parts)
                out.append(RoutePoint(from.latitude + (to.latitude - from.latitude) * t, from.longitude + (to.longitude - from.longitude) * t))
            }
            out.append(to)
            from = to
        }
        return out
    }

    /// As metres east and north of the first point.
    private var flat: [(x: Double, y: Double)] {
        guard let first else { return [] }
        let east = RoutePoint.metresPerDegree * cos(first.latitude * .pi / 180)
        return map { (($0.longitude - first.longitude) * east, ($0.latitude - first.latitude) * RoutePoint.metresPerDegree) }
    }

    /// The part of the points that has another one within 12 m which is more than 12 points along. The first and last 8 don't count.
    var twice: Double {
        guard count > 16 else { return 0 }
        let p = flat, inner = 9..<(count - 8)
        let again = inner.count { i in
            inner.contains { k in
                guard abs(k - i) > 12 else { return false }
                let x = p[i].x - p[k].x, y = p[i].y - p[k].y
                return x * x + y * y < 144
            }
        }
        return Double(again) / Double(count)
    }

    /// At most `most` points with the same shape (Douglas–Peucker, adding the point furthest off first). The first and last stay.
    public func simplified(to most: Int) -> [RoutePoint] {
        guard count > most, most >= 2 else { return self }
        let p = flat
        /// The point between two kept ones that is furthest from the straight line between them.
        func furthest(_ a: Int, _ b: Int) -> (a: Int, b: Int, at: Int, off: Double) {
            let dx = p[b].x - p[a].x, dy = p[b].y - p[a].y, long = dx * dx + dy * dy
            var found = (a: a, b: b, at: a, off: 0.0)
            for i in Swift.stride(from: a + 1, to: b, by: 1) {
                let t = long > 0 ? Swift.min(1, Swift.max(0, ((p[i].x - p[a].x) * dx + (p[i].y - p[a].y) * dy) / long)) : 0
                let x = p[i].x - p[a].x - t * dx, y = p[i].y - p[a].y - t * dy, off = x * x + y * y
                if off > found.off { (found.at, found.off) = (i, off) }
            }
            return found
        }
        var kept = [0, count - 1], parts = [furthest(0, count - 1)]
        while kept.count < most, let i = parts.indices.max(by: { parts[$0].off < parts[$1].off }), parts[i].off > 0 {
            let part = parts[i]
            kept.append(part.at)
            parts[i] = furthest(part.a, part.at)
            parts.append(furthest(part.at, part.b))
        }
        return kept.sorted().map { self[$0] }
    }
}

extension PlannedBody {
    /// How long a loop to suggest for this planned run: its distance, else what its steps or time add up to at their pace, else at 6:30 /km.
    /// Nil for a race, for what isn't a run, and outside 1 to 45 km.
    public var metresToSuggest: Int? {
        guard kind == .run, runKind != .race else { return nil }
        func metres(_ seconds: Int, _ fast: Int?, _ slow: Int?) -> Double {
            let pace = fast.flatMap { fast in slow.map { Double(fast + $0) / 2 } } ?? 390
            return Double(seconds) * 1000 / Swift.max(1, pace)
        }
        var total = Double(distanceM ?? 0)
        if total == 0 {
            total = steps.reduce(0) { sum, step in
                sum + Double(Swift.max(1, step.repeats)) * (step.distanceM.map(Double.init) ?? metres(step.durationS ?? 0, step.paceFastS, step.paceSlowS))
            }
        }
        if total == 0 { total = metres(durationS ?? 0, paceFastS, paceSlowS) }
        let whole = Int(total.rounded())
        return (1_000...45_000).contains(whole) ? whole : nil
    }
}

/// The privacy notice: the version it has now, the newest one you agreed to, and if the server asks you to agree (klift ADR 0043).
public struct Consent: Codable, Equatable, Sendable {
    public let version: Int
    public let agreed: Int?
    public let needed: Bool
}

extension Log {
    /// The version of the notice that says routes are kept.
    private static let routesSince = 2

    /// Show nothing about routes when false: the server would not keep them.
    public var knowsRoutes: Bool {
        (consent?.version ?? 0) >= Self.routesSince || runs.contains { $0.hasRoute != nil } || planned.contains { $0.body.hasRoute != nil }
    }

    /// Ask before a route is kept, or the server refuses it. Looking at a suggestion is free.
    public var needsToAgreeToRoutes: Bool { consent.map { $0.needed && $0.version >= Self.routesSince } ?? false }
}

extension API {
    /// Nil when it has none.
    public func route(of run: UUID) async throws -> RunRoute? { try await route("runs/\(run.uuidString.lowercased())/route") }
    public func route(ofPlanned planned: UUID) async throws -> RunRoute? { try await route("planned/\(planned.uuidString.lowercased())/route") }

    private func route(_ path: String) async throws -> RunRoute? {
        do { return try await get(path) } catch KliftError.server(404) { return nil }
    }

    /// Agrees to this version of the notice: the one `Log.consent` has. The server takes it only with all three statements true, so the
    /// screen that calls this must say them: 16 or older, in the United Kingdom or Spain, and Klift may store training, bodyweight and heart rate.
    public func agree(version: Int) async throws -> Consent {
        struct Body: Encodable { let version: Int; let oldEnough, inOfferedCountry, healthData: Bool }
        return try await put("consent", Body(version: version, oldEnough: true, inOfferedCountry: true, healthData: true))
    }
}
