import Foundation

public struct TrainingSession: Decodable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let performedOn: String // a calendar day, "2026-12-22": no time and no time zone
    public let title: String

    enum CodingKeys: String, CodingKey { case id, performedOn = "performed_on", title }

    /// Noon on that day here, for showing it. Nil if the server sent something else.
    public var day: Date? {
        let parts = performedOn.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar(identifier: .gregorian)
            .date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }
}

/// Calls to `/api/v1`. It sends the access token only (klift ADR 0017).
public struct API: Sendable {
    private let base: URL
    private let http: any HTTP
    private let account: Account
    private let wait: @Sendable (Duration) async throws -> Void

    public init(base: URL, http: any HTTP, account: Account,
                wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        (self.base, self.http, self.account, self.wait) = (base, http, account, wait)
    }

    public func signInConfig() async throws -> SignInConfig {
        let config: SignInConfig = try decode(try await send(URLRequest(url: base.appending(path: "api/v1/config"))))
        guard config.usesHTTPS else { throw KliftError.badAnswer }
        return config
    }

    /// Newest first.
    public func latestSessions(limit: Int = 20) async throws -> [TrainingSession] {
        let url = base.appending(path: "api/v1/sessions").appending(queryItems: [.init(name: "limit", value: "\(limit)")])
        var request = URLRequest(url: url)
        request.setValue("Bearer \(try await account.accessToken())", forHTTPHeaderField: "Authorization")
        return try decode(try await send(request))
    }

    /// For reads only: a paused database can outlast API Gateway's 30 s, so 503 and 504 are tried again.
    private func send(_ request: URLRequest) async throws -> Data {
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

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw KliftError.badAnswer }
    }
}
