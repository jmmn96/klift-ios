import Foundation

public enum KliftError: Error, Equatable {
    case notSignedIn
    case signInFailed(String)
    case offline
    case noAnswer
    case notConfirmed
    case databaseAsleep
    case server(Int)
    case badAnswer
    case locked
}

extension KliftError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notSignedIn: "Sign in to continue."
        case .signInFailed(let why): "Sign-in did not finish: \(why)"
        case .offline: "Klift can't be reached. Check your connection and try again."
        case .noAnswer: "Klift took too long to answer. Try again."
        case .notConfirmed: "Klift didn't confirm that this was saved. It is still on your phone: tap Save again."
        case .databaseAsleep: "The database is still waking up. Try again in a moment."
        case .server(let status): "The server answered with an error (\(status)). Try again."
        case .locked: "Klift can't read the lift you were logging while the iPhone is locked. Unlock it and try again."
        case .badAnswer: "The server sent something this version of the app can't read."
        }
    }
}
