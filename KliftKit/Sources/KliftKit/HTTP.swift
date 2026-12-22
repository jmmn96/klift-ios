import Foundation

/// One HTTP round trip. Tests replace it.
public protocol HTTP: Sendable {
    func send(_ request: URLRequest) async throws -> (body: Data, status: Int)
}

public struct LiveHTTP: HTTP {
    private let session: URLSession

    public init() {
        // Ephemeral: no cookies and no copy of answers on disk. The log is personal data.
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 35 // API Gateway gives up after 30 s
        session = URLSession(configuration: config)
    }

    public func send(_ request: URLRequest) async throws -> (body: Data, status: Int) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw KliftError.badAnswer }
            return (data, http.statusCode)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError where [.timedOut, .networkConnectionLost, .badServerResponse].contains(error.code) {
            throw KliftError.noAnswer // the request may have arrived
        } catch is URLError {
            throw KliftError.offline
        }
    }
}

extension URLRequest {
    /// A form POST. Every character outside the unreserved set is escaped, so `+` and `&` in a token survive.
    static func form(_ url: URL, _ fields: [String: String]) -> URLRequest {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func escape(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: safe) ?? "" }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.sorted { $0.key < $1.key }
            .map { "\(escape($0.key))=\(escape($0.value))" }.joined(separator: "&").utf8)
        return request
    }
}
