import Foundation

public enum KliftError: Error, Equatable {
    case notSignedIn
    case signInFailed(String)
    case offline
    case databaseAsleep
    case server(Int)
    case badAnswer
}

extension KliftError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notSignedIn: "Sign in to continue."
        case .signInFailed(let why): "Sign-in did not finish: \(why)"
        case .offline: "Klift can't be reached. Check your connection and try again."
        case .databaseAsleep: "The database is still waking up. Try again in a moment."
        case .server(let status): "The server answered with an error (\(status)). Try again."
        case .badAnswer: "The server sent something this version of the app can't read."
        }
    }
}
