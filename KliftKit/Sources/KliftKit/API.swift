import Foundation

/// Calls to `/api/v1`. It sends the access token only (klift ADR 0017).
public actor API {
    private let base: URL
    private let http: any HTTP
    private let account: Account
    private let now: @Sendable () -> Date
    private let wait: @Sendable (Duration) async throws -> Void
    private var lastAnswer: Date? // from the database, not just the server

    public init(base: URL, http: any HTTP, account: Account, now: @escaping @Sendable () -> Date = { Date() },
                wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        (self.base, self.http, self.account, self.now, self.wait) = (base, http, account, now, wait)
    }

    public func signInConfig() async throws -> SignInConfig {
        let data = try await read(URLRequest(url: base.appending(path: "api/v1/config")))
        guard let config = try? JSONDecoder().decode(SignInConfig.self, from: data), config.usesHTTPS else {
            throw KliftError.badAnswer
        }
        return config
    }

    /// Everything the app shows, in one call.
    public func log() async throws -> Log {
        let data = try await read(try await request("bootstrap"))
        lastAnswer = now()
        return try decode(data)
    }

    /// Today's session starts now. One for an earlier day has no times.
    public func startSession(title: String, on day: String? = nil) async throws -> TrainingSession {
        let today = calendarDay(now()), day = day ?? today
        return try decode(try await write("POST", "sessions", SessionBody(
            performedOn: day, title: title.trimmed, notes: "", startedAt: day == today ? now() : nil, endedAt: nil)))
    }

    /// One session, and what is logged in it.
    func session(_ id: UUID) async throws -> (TrainingSession, logged: Set<UUID>) {
        struct Logged: Decodable {
            struct Row: Decodable { let id: UUID }
            let entries, results: [Row]
        }
        let data = try await read(try await request("sessions/\(id.uuidString.lowercased())"))
        lastAnswer = now()
        let logged: Logged = try decode(data)
        return (try decode(data), Set((logged.entries + logged.results).map(\.id)))
    }

    func finish(_ session: TrainingSession, at end: Date) async throws -> TrainingSession {
        let done = session.ended(at: end)
        return try await update(done.id, SessionBody(performedOn: done.performedOn, title: done.title, notes: done.notes, startedAt: done.startedAt, endedAt: done.endedAt))
    }

    /// PUT replaces every field, so the ones that stay the same are sent too. A new date moves the lifts and WODs.
    public func update(_ id: UUID, _ body: SessionBody) async throws -> TrainingSession {
        try decode(try await write("PUT", "sessions/\(id.uuidString.lowercased())", body))
    }

    /// Deletes its lifts and WOD results too.
    public func deleteSession(_ id: UUID) async throws { try await delete("sessions/\(id.uuidString.lowercased())") }

    public func records(_ exercise: Int) async throws -> ExerciseRecords {
        try decode(try await read(try await request("exercises/\(exercise)/records")))
    }

    public func weighIn(_ kg: Double, on day: String) async throws -> WeighIn {
        struct Body: Encodable { let weightKg: Double }
        return try decode(try await write("PUT", "bodyweight/\(day)", Body(weightKg: kg)))
    }

    public func deleteWeighIn(_ day: String) async throws { try await delete("bodyweight/\(day)") }

    /// Changes only the body type: the rest times stay as they are.
    public func setBodyType(_ type: String) async throws -> Settings {
        struct Body: Encodable { let bodyType: String }
        return try decode(try await write("PUT", "settings", Body(bodyType: type)))
    }

    public func setDefaultRest(_ seconds: Int) async throws -> Settings {
        struct Body: Encodable { let restS: Int }
        return try decode(try await write("PUT", "settings", Body(restS: seconds)))
    }

    /// Nil: this exercise uses the default rest again.
    public func setRest(_ seconds: Int?, of exercise: Int) async throws {
        struct Body: Encodable { let restS: Int? }
        _ = try await write("PUT", "exercises/\(exercise)/rest", Body(restS: seconds))
    }

    /// Saves a lift, and never twice. A new lift can arrive while its answer gets lost on the way back, so
    /// before another try the log is read again: if the lift is there, that one is used. `keep` stores the
    /// draft before the first try, so this also holds when the app is closed in between.
    public func save(_ draft: LiftDraft, in log: Log, keep: @Sendable (LiftDraft) async throws -> Void) async throws -> Entry {
        guard let exercise = draft.exercise else { throw DraftProblem(message: tr("Pick an exercise")) }
        let body = EntryBody(sessionId: draft.sessionId, exerciseId: exercise.id, notes: draft.notes.trimmed, sets: try draft.setsToSave())
        if let id = draft.entryId { return try await update(id, body) }

        var before = Set(log.entries(in: draft.sessionId).map(\.id))
        if let tried = draft.before {
            before = tried
            if let arrived = try await self.log().arrived(body, before) { return try await match(arrived, body) }
        } else {
            var marked = draft
            marked.before = before
            try await keep(marked)
        }
        do {
            return try decode(try await write("POST", "entries", body))
        } catch KliftError.notConfirmed {
            guard let fresh = try? await self.log(), let arrived = fresh.arrived(body, before) else { throw KliftError.notConfirmed }
            return try await match(arrived, body)
        } catch {
            if draft.before == nil, Self.neverArrived(error) { try? await keep(draft) }
            throw error
        }
    }

    /// Saves a WOD result, and never twice: the same way as `save(_:in:keep:)` for a lift. A class WOD that should get a
    /// name is saved as a named one first.
    public func save(_ draft: WodDraft, in log: Log, keep: @Sendable (WodDraft) async throws -> Void) async throws -> (result: WodResult, wod: Wod?) {
        var draft = draft, made: Wod?
        _ = try draft.body() // say what is missing before anything is sent
        if draft.wodId == nil, draft.savesAsNamed, draft.resultId == nil {
            let wod = try await createWod(name: draft.title.trimmed, type: draft.type, text: draft.text.trimmed, muscles: draft.muscles)
            draft.named(wod.id)
            made = wod
            try await keep(draft)
        }
        let body = try draft.body()
        if let id = draft.resultId { return (try decode(try await write("PUT", "wod-results/\(id.uuidString.lowercased())", body)), made) }

        var before = Set(log.results.map(\.id))
        if let tried = draft.before {
            before = tried
            if let arrived = try await self.log().arrived(body, before) { return (try await match(arrived, body), made) }
        } else {
            var marked = draft
            marked.before = before
            try await keep(marked)
        }
        do {
            return (try decode(try await write("POST", "wod-results", body)), made)
        } catch KliftError.notConfirmed {
            guard let fresh = try? await self.log(), let arrived = fresh.arrived(body, before) else { throw KliftError.notConfirmed }
            return (try await match(arrived, body), made)
        } catch {
            if draft.before == nil, Self.neverArrived(error) { try? await keep(draft) }
            throw error
        }
    }

    // MARK: Runs and the schedule (klift ADR 0033)

    public func save(_ profile: TrainingProfile) async throws -> TrainingProfile { try decode(try await write("PUT", "profile", profile)) }

    /// Saves a run, and never twice: the same way as `save(_:in:keep:)` for a lift.
    public func save(_ draft: RunDraft, in log: Log, keep: @Sendable (RunDraft) async throws -> Void) async throws -> Run {
        let body = try draft.body()
        func replace(_ id: UUID) async throws -> Run { try decode(try await write("PUT", "runs/\(id.uuidString.lowercased())", body)) }
        if let id = draft.runId { return try await replace(id) }
        let before = draft.before ?? Set(log.allRuns.map(\.id))
        func arrived(_ log: Log) -> Run? { log.allRuns.first { !before.contains($0.id) && $0.source == "manual" && $0.performedOn == body.performedOn } }
        if draft.before != nil {
            if let made = arrived(try await self.log()) { return try await replace(made.id) }
        } else {
            var marked = draft
            marked.before = before
            try await keep(marked)
        }
        do {
            return try decode(try await write("POST", "runs", body))
        } catch KliftError.notConfirmed {
            guard let fresh = try? await self.log(), let made = arrived(fresh) else { throw KliftError.notConfirmed }
            return try await replace(made.id)
        } catch {
            if draft.before == nil, Self.neverArrived(error) { try? await keep(draft) }
            throw error
        }
    }

    /// A run from Apple Health. The server stores it once, so sending it again is safe.
    public func add(_ run: RunBody) async throws -> Run { try decode(try await write("POST", "runs", run)) }

    public func deleteRun(_ id: UUID) async throws { try await delete("runs/\(id.uuidString.lowercased())") }

    /// Klift's proposal from `day` on. The server saves nothing.
    public func proposal(from day: String) async throws -> [PlannedBody] {
        var request = try await request("plan/runs")
        request.url?.append(queryItems: [.init(name: "start", value: day)])
        return try decode(try await read(request))
    }

    /// Nil when the server doesn't know paces yet.
    public func goalCheck(from day: String) async throws -> GoalCheck? {
        var request = try await request("plan/goal")
        request.url?.append(queryItems: [.init(name: "start", value: day)])
        do { return try decode(try await read(request)) } catch KliftError.server(404) { return nil }
    }

    /// Nil when the server doesn't know predictions yet.
    public func predictions(on day: String) async throws -> RacePredictions? {
        var request = try await request("runs/predictions")
        request.url?.append(queryItems: [.init(name: "on", value: day)])
        do { return try decode(try await read(request)) } catch KliftError.server(404) { return nil }
    }

    public func rate(_ run: Run, rpe: Int?, feel: RunFeel?) async throws -> Run {
        try decode(try await write("PUT", "runs/\(run.id.uuidString.lowercased())", run.rated(rpe: rpe, feel: feel)))
    }

    /// Saves an accepted proposal, all or nothing. It replaces what Klift planned from `day` on, so sending it again is safe.
    public func accept(_ plan: [PlannedBody], from day: String) async throws -> [PlannedWorkout] {
        struct Body: Encodable { let workouts: [PlannedBody]; let replaceFrom: String }
        return try decode(try await write("POST", "planned/batch", Body(workouts: try plan.map { try $0.checked() }, replaceFrom: day)))
    }

    /// Adds to the schedule, but never twice, or changes what is on it.
    public func save(_ workout: PlannedBody, id: UUID?, in log: Log) async throws -> PlannedWorkout {
        let body = try workout.checked()
        if let id { return try decode(try await write("PUT", "planned/\(id.uuidString.lowercased())", body)) }
        let before = Set(log.planned.map(\.id))
        do {
            return try decode(try await write("POST", "planned", body))
        } catch KliftError.notConfirmed {
            guard let made = try? await self.log().planned.first(where: { !before.contains($0.id) && $0.body.withoutRoute == body.withoutRoute }) else { throw KliftError.notConfirmed }
            return made
        }
    }

    public func deletePlanned(_ id: UUID) async throws { try await delete("planned/\(id.uuidString.lowercased())") }

    public func deleteResult(_ id: UUID) async throws { try await delete("wod-results/\(id.uuidString.lowercased())") }

    /// One that was made before, but whose answer got lost, is found by its name.
    private func createWod(name: String, type: ScoreType, text: String, muscles: WorkedMuscles) async throws -> Wod {
        struct Body: Encodable { let name: String; let scoreType: ScoreType; let description: String; let primaryMuscles, secondaryMuscles: [String] }
        do {
            return try decode(try await write("POST", "wods", Body(name: name, scoreType: type, description: text, primaryMuscles: muscles.primaryMuscles, secondaryMuscles: muscles.secondaryMuscles)))
        } catch KliftError.notConfirmed {
            guard let made = try await log().wods.first(where: { $0.name == name && $0.category == "custom" }) else { throw KliftError.notConfirmed }
            return made
        }
    }

    public func setMuscles(_ choice: WorkedMuscles, of exercise: Exercise) async throws -> Exercise {
        try decode(try await write("PUT", "exercises/\(exercise.id)/muscles", choice))
    }

    public func setMuscles(_ choice: WorkedMuscles, of wod: Wod) async throws -> Wod {
        try decode(try await write("PUT", "wods/\(wod.id)/muscles", choice))
    }

    /// Every lift as CSV (klift ADR 0015).
    public func exportLifts() async throws -> Data { try await read(try await request("export/lifts.csv")) }

    /// Everything Klift stores about you, as one JSON file (klift ADR 0041).
    public func exportAll() async throws -> Data { try await read(try await request("export/all.json")) }

    /// Deletes everything Klift stores about you, all or nothing. The sign-in stays (klift ADR 0041). Again is safe, for when the answer got lost.
    /// Not through `delete(_:)`: there a 404 means that it is gone already, and here that nothing was deleted.
    public func deleteAllData() async throws {
        do { _ = try await write("DELETE", "me/data", Optional<String>.none) } catch KliftError.notConfirmed { throw KliftError.deleteNotConfirmed }
    }

    /// Everything, and the server refuses every sign-in from before now (klift ADR 0062). Not through `write`: its small read would be refused
    /// too when this is sent again. Again is safe, so a database that wakes gets it three times.
    public func deleteAccount() async throws {
        for attempt in 1...3 {
            let status: Int
            do { status = try await http.send(try await request("me", "DELETE")).status } catch KliftError.noAnswer { throw KliftError.deleteNotConfirmed }
            switch status {
            case 200...299: return
            case 401: throw KliftError.notSignedIn
            case 500...599: if attempt < 3 { try await wait(.seconds(2)) }
            default: throw KliftError.server(status)
            }
        }
        throw KliftError.deleteNotConfirmed
    }

    /// A check first, then all or nothing. Lifts that are in the log already are skipped, so trying again is safe.
    public func importLifts(_ csv: Data, isCheck: Bool, createMissing: Bool = false) async throws -> ImportReport {
        try decode(try await write("POST", "import/lifts.csv", query: [.init(name: "dry_run", value: "\(isCheck)"), .init(name: "create_missing", value: "\(createMissing)")],
                                   data: csv, type: "text/csv"))
    }

    /// Deletes every lift an import added.
    public func undoImport(_ id: UUID) async throws { try await delete("imports/\(id.uuidString.lowercased())") }

    public func create(_ exercise: NewExercise) async throws -> Exercise {
        do {
            return try decode(try await write("POST", "exercises", exercise))
        } catch KliftError.notConfirmed {
            guard let made = try await log().exercises.first(where: { $0.name == exercise.name && $0.custom }) else { throw KliftError.notConfirmed }
            return made
        }
    }

    /// Replaces the whole routine, or makes a new one, but never twice.
    public func save(_ draft: RoutineDraft, in log: Log, keep: @Sendable (RoutineDraft) async throws -> Void) async throws -> Routine {
        let body = try draft.body(in: log)
        func replace(_ id: UUID) async throws -> Routine { try decode(try await write("PUT", "routines/\(id.uuidString.lowercased())", body)) }
        if let id = draft.routineId { return try await replace(id) }

        let before = draft.before ?? Set(log.routines.map(\.id))
        func arrived(_ log: Log) -> Routine? { log.routines.first { $0.name == body.name && !before.contains($0.id) } }
        if draft.before != nil {
            if let made = arrived(try await self.log()) { return try await replace(made.id) }
        } else {
            var marked = draft
            marked.before = before
            try await keep(marked)
        }
        do {
            return try decode(try await write("POST", "routines", body))
        } catch KliftError.notConfirmed {
            guard let fresh = try? await self.log(), let made = arrived(fresh) else { throw KliftError.notConfirmed }
            return made
        } catch {
            if draft.before == nil, Self.neverArrived(error) { try? await keep(draft) }
            throw error
        }
    }

    public func deleteRoutine(_ id: UUID) async throws { try await delete("routines/\(id.uuidString.lowercased())") }

    public func deleteEntry(_ id: UUID) async throws { try await delete("entries/\(id.uuidString.lowercased())") }

    // MARK: -

    public struct SessionBody: Encodable, Sendable {
        let performedOn, title, notes: String
        let startedAt, endedAt: Date?

        public init(performedOn: String, title: String, notes: String, startedAt: Date?, endedAt: Date?) {
            (self.performedOn, self.title, self.notes) = (performedOn, title.trimmed, notes.trimmed)
            (self.startedAt, self.endedAt) = (startedAt, endedAt)
        }
    }

    private func delete(_ path: String) async throws {
        do { _ = try await write("DELETE", path, Optional<String>.none) } catch KliftError.server(404) {} // already gone
    }

    struct EntryBody: Encodable { let sessionId: UUID; let exerciseId: Int; let notes: String; let sets: [LiftSet] }

    /// For the requests in other files.
    func get<T: Decodable>(_ path: String) async throws -> T { try decode(try await read(try await request(path))) }
    func put<T: Decodable>(_ path: String, _ body: some Encodable) async throws -> T { try decode(try await write("PUT", path, body)) }
    func remove(_ path: String) async throws { try await delete(path) }

    private func update(_ id: UUID, _ body: EntryBody) async throws -> Entry {
        try decode(try await write("PUT", "entries/\(id.uuidString.lowercased())", body))
    }

    /// The first try arrived. If the sets were changed since, it gets the new ones.
    private func match(_ entry: Entry, _ body: EntryBody) async throws -> Entry {
        entry.sets == body.sets && entry.notes == body.notes ? entry : try await update(entry.id, body)
    }

    /// The first try arrived. The same result again is harmless, so it always gets what is on the phone now.
    private func match(_ result: WodResult, _ body: ResultBody) async throws -> WodResult {
        try decode(try await write("PUT", "wod-results/\(result.id.uuidString.lowercased())", body))
    }

    private func request(_ path: String, _ method: String = "GET") async throws -> URLRequest {
        var request = URLRequest(url: base.appending(path: "api/v1/\(path)"))
        request.httpMethod = method
        request.setValue("Bearer \(try await account.accessToken())", forHTTPHeaderField: "Authorization")
        return request
    }

    /// Reads can be repeated: a paused database can outlast API Gateway's 30 s, so 503 and 504 are tried again.
    private func read(_ request: URLRequest) async throws -> Data {
        for attempt in 1...3 {
            let (body, status) = try await http.send(request)
            switch status {
            case 200: return body
            case 401: throw KliftError.notSignedIn
            case 503, 504: if attempt < 3 { try await wait(.seconds(2)) }
            default: throw KliftError.server(status)
            }
        }
        throw KliftError.databaseAsleep
    }

    /// Writes go out once. The database pauses after 5 idle minutes, which is a normal rest between lifts,
    /// so after 4 a small read wakes it first.
    private func write(_ method: String, _ path: String, _ body: (some Encodable)?) async throws -> Data {
        try await write(method, path, data: try body.map { try Self.encoder.encode($0) }, type: "application/json")
    }

    private func write(_ method: String, _ path: String, query: [URLQueryItem] = [], data: Data?, type: String) async throws -> Data {
        if lastAnswer.map({ now().timeIntervalSince($0) > 240 }) ?? true {
            _ = try await read(try await request("settings"))
            lastAnswer = now()
        }
        var request = try await request(path, method)
        if !query.isEmpty { request.url?.append(queryItems: query) }
        if let data {
            request.httpBody = data
            request.setValue(type, forHTTPHeaderField: "Content-Type")
        }
        let answer: (body: Data, status: Int)
        do { answer = try await http.send(request) } catch KliftError.noAnswer { throw KliftError.notConfirmed }
        switch answer.status {
        case 200...299:
            lastAnswer = now()
            return answer.body
        case 401: throw KliftError.notSignedIn
        case 500, 502, 503, 504: throw KliftError.notConfirmed
        case 403, 409, 422: throw (try? JSONDecoder().decode(Refusal.self, from: answer.body)).map { KliftError.refused(ServerText.refusal($0.detail)) } ?? .server(answer.status)
        default: throw KliftError.server(answer.status)
        }
    }

    /// The server said no, or was never asked. Then the draft loses its mark: with it, a later try could take something
    /// that was logged on another device for this one, and write over it. A draft that already had its mark keeps it: that
    /// earlier try may still have arrived.
    private static func neverArrived(_ error: any Error) -> Bool {
        switch error as? KliftError {
        case .refused, .notSignedIn, .offline, .noAnswer, .databaseAsleep, .locked: true // a save without an answer is `notConfirmed`
        case .server: (error as? KliftError)?.isFinal == true
        case .notConfirmed, .deleteNotConfirmed, .cannotDeleteAccount, .anotherAccount, .signInNotDeleted, .badAnswer, .signInFailed, nil: false
        }
    }

    /// FastAPI's own checks answer with a list instead; those are for programmers.
    private struct Refusal: Decodable { let detail: String }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try Self.decoder.decode(T.self, from: data) } catch { throw KliftError.badAnswer }
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var value = encoder.singleValueContainer()
            try value.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            for fraction in [true, false] { // Python leaves the fraction out when it is zero
                if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: fraction)) { return date }
            }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a time: \(text)"))
        }
        return decoder
    }()
}

extension Log {
    /// A lift of this exercise that was not in the session before the first try to save it.
    func arrived(_ body: API.EntryBody, _ before: Set<UUID>) -> Entry? {
        entries(in: body.sessionId).last { $0.exercise.id == body.exerciseId && !before.contains($0.id) }
    }

    /// A result of the same WOD on the same day that was not there before the first try to save it.
    func arrived(_ body: ResultBody, _ before: Set<UUID>) -> WodResult? {
        results.last { !before.contains($0.id) && $0.performedOn == body.performedOn && $0.wodId == body.wodId && (body.title == nil || $0.title == body.title) }
    }
}
