import Foundation

public enum KliftError: Error, Equatable {
    case notSignedIn
    case signInFailed(String)
    case offline
    case noAnswer
    case notConfirmed
    case deleteNotConfirmed
    case cannotDeleteAccount, anotherAccount, signInNotDeleted
    case databaseAsleep
    case server(Int)
    /// The server says what is wrong, such as "'Snatch' already exists".
    case refused(String)
    case badAnswer
    case locked

    /// The server understood it and said no: the same again gets the same answer.
    public var isFinal: Bool {
        switch self {
        case .refused: true
        case .server(let status): (400..<500).contains(status) && ![408, 429].contains(status)
        default: false
        }
    }
}

extension KliftError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notSignedIn: "Sign in to continue."
        case .signInFailed(let why): "Sign-in did not finish: \(why)"
        case .offline: "Klift can't be reached. Check your connection and try again."
        case .noAnswer: "Klift took too long to answer. Try again."
        case .notConfirmed: "Klift didn't confirm that this was saved. It is still on your phone: try again."
        case .deleteNotConfirmed: "Klift didn't confirm that your data was deleted. Try again: it does no harm if it was."
        case .cannotDeleteAccount: "Klift can't delete accounts from the app yet. Write to the address in the privacy notice."
        case .anotherAccount: "That was another account. Nothing was deleted."
        case .signInNotDeleted: "Your data is deleted, but your sign-in and email address aren't yet. Sign in, and choose Delete my account in Settings again."
        case .databaseAsleep: "The database is still waking up. Try again in a moment."
        case .server(let status): "The server answered with an error (\(status)). Try again."
        case .locked: "Klift can't read the lift you were logging yet. Unlock the iPhone and try again."
        case .refused(let why): why
        case .badAnswer: "The server sent something this version of the app can't read."
        }
    }
}
