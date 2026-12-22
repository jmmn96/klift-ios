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

    public func finish(_ session: TrainingSession) async throws -> TrainingSession {
        let end = max(now(), session.startedAt ?? .distantPast) // the web may run on a clock a little ahead
        return try await update(session.id, SessionBody(performedOn: session.performedOn, title: session.title, notes: session.notes,
                                                        startedAt: session.startedAt, endedAt: end))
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
        guard let exercise = draft.exercise else { throw DraftProblem(message: "Pick an exercise") }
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
        }
    }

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

    private func update(_ id: UUID, _ body: EntryBody) async throws -> Entry {
        try decode(try await write("PUT", "entries/\(id.uuidString.lowercased())", body))
    }

    /// The first try arrived. If the sets were changed since, it gets the new ones.
    private func match(_ entry: Entry, _ body: EntryBody) async throws -> Entry {
        entry.sets == body.sets && entry.notes == body.notes ? entry : try await update(entry.id, body)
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
        if lastAnswer.map({ now().timeIntervalSince($0) > 240 }) ?? true {
            _ = try await read(try await request("settings"))
            lastAnswer = now()
        }
        var request = try await request(path, method)
        if let body {
            request.httpBody = try Self.encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let answer: (body: Data, status: Int)
        do { answer = try await http.send(request) } catch KliftError.noAnswer { throw KliftError.notConfirmed }
        switch answer.status {
        case 200...299:
            lastAnswer = now()
            return answer.body
        case 401: throw KliftError.notSignedIn
        case 500, 502, 503, 504: throw KliftError.notConfirmed
        default: throw KliftError.server(answer.status)
        }
    }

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
}
