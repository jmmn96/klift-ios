import Foundation

/// The colour of your lifter and of the days you trained (klift ADR 0067). Red isn't one of them: it means "do this now", or work done on the body.
public enum YourColour: String, Codable, CaseIterable, Identifiable, Sendable {
    case blue, yellow, green, violet, pink, steel

    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .blue: tr("Blue")
        case .yellow: tr("Yellow")
        case .green: tr("Green")
        case .violet: tr("Violet")
        case .pink: tr("Pink")
        case .steel: tr("Steel")
        }
    }

    public var hex: UInt32 {
        switch self {
        case .blue: 0x2f66e6
        case .yellow: 0xf2c200
        case .green: 0x1a8243
        case .violet: 0x7d55e8
        case .pink: 0xf27bb0
        case .steel: 0xdde0e5
        }
    }

    /// Dark text goes on it, and on a light ground it needs a dark edge to be seen.
    public var isLight: Bool { [.yellow, .pink, .steel].contains(self) }

    /// A colour that this version doesn't know must not lose the name that is kept with it.
    public init(from decoder: any Decoder) throws { self = YourColour(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .blue }
}

/// The two views of an open session (klift ADR 0072).
public enum SessionLook: String, Codable, Sendable {
    case list, oneAtATime

    /// A view that this version doesn't know must not lose the name that is kept with it.
    public init(from decoder: any Decoder) throws { self = SessionLook(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .list }
}

/// How the app looks for you. It stays on this phone, is never sent, and is deleted at sign-out.
public struct Me: Codable, Equatable, Sendable {
    /// What Klift calls you. Empty when you didn't say.
    public var name = ""
    public var colour = YourColour.blue
    /// Nil until you were asked how you want to log.
    public var sessionLook: SessionLook?

    public init(name: String = "", colour: YourColour = .blue) { (self.name, self.colour) = (name, colour) }

    /// The one on your plate. Nil without a name.
    public var letter: String? { name.trimmed.first.map { String($0).uppercased() } }

    /// Long enough for a name, and short enough for a poster.
    public static let longestName = 24
}

/// A set you really did, from the first day (klift ADR 0067). It is saved as an ordinary session.
public struct FirstSet: Equatable, Sendable {
    public var exercise: Exercise
    public var weightKg: Double
    public var reps: Int
    public var day: String

    public init(_ exercise: Exercise, weightKg: Double, reps: Int, day: String) { (self.exercise, self.weightKg, self.reps, self.day) = (exercise, weightKg, reps, day) }

    public func lift(in session: UUID) -> LiftDraft {
        var draft = LiftDraft(sessionId: session)
        draft.pick(exercise, lastTime: nil)
        let set = draft.sets[0].id
        draft.type(plain(weightKg), in: .weight, of: set)
        draft.type(String(reps), in: .reps, of: set)
        return draft
    }
}

extension Log {
    /// Nothing was ever done, planned or answered here: the first day. Your own weight doesn't count, or a scale would take it away.
    public var isFirstDay: Bool {
        profile == nil && sessions.isEmpty && entries.isEmpty && results.isEmpty && runs.isEmpty && planned.isEmpty && activities.isEmpty && routines.isEmpty
            && stretchPlan == nil && (stretching?.checks ?? []).isEmpty
    }
}
