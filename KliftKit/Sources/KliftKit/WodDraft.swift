import Foundation

public enum ScoreType: String, Codable, CaseIterable, Identifiable, Sendable {
    case time, roundsReps = "rounds_reps", reps, load, calories, distance

    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .time: tr("Time")
        case .roundsReps: tr("Rounds + reps")
        case .reps: tr("Total reps")
        case .load: tr("Load (kg)")
        case .calories: tr("Calories")
        case .distance: tr("Distance (m)")
        }
    }
}

public enum Scale: String, Codable, CaseIterable, Identifiable, Sendable {
    case rx, scaled, rxPlus = "rx_plus"
    public var id: String { rawValue }
    public var name: String { switch self { case .rx: "Rx"; case .scaled: "Scaled"; case .rxPlus: "Rx+" } }
}

/// The WOD result being logged or changed. Numbers stay text, as typed. It is kept on the phone until it is
/// saved or thrown away.
public struct WodDraft: Codable, Equatable, Sendable {
    /// The session it was opened from. Nil: the server puts it in that day's session, or makes one (klift ADR 0016).
    public let sessionId: UUID?
    public let resultId: UUID?
    private let sessionDay: String?
    public var day: String
    /// A named WOD. Nil: a class WOD, typed in.
    public private(set) var wodId: Int?
    public var title = ""
    public var text = ""
    public var type = ScoreType.time { didSet { if type != oldValue { clearScore() } } }
    public var savesAsNamed = false
    public var minutes = "", seconds = "", rounds = "", reps = "", load = "", amount = ""
    public var isCapped = false
    public var scale = Scale.rx
    public var rpe = ""
    public var notes = ""
    /// Of a class WOD, or of the named one it is saved as: those picked by hand, else what was read in the text. Kept as optionals,
    /// so a draft of an older version still opens.
    public var muscles: WorkedMuscles { get { chosen ?? currentReading?.muscles ?? WorkedMuscles() } set { chosen = newValue } }
    /// Picked by hand, or saved before. It wins over a reading.
    private var chosen: WorkedMuscles?
    public private(set) var reading: WodReading?
    /// The reading, only while it is of the text as it is now.
    public var currentReading: WodReading? { wodId == nil && reading?.text == text.trimmed ? reading : nil }
    public var isChosenByHand: Bool { chosen != nil }
    public var needsReading: Bool { wodId == nil && !text.trimmed.isEmpty && chosen == nil && currentReading == nil }
    /// Ignored when the text has changed since it was read.
    public mutating func put(_ reading: WodReading) { if reading.text == text.trimmed { self.reading = reading } }
    /// Back to what the text says.
    public mutating func forgetChosen() { chosen = nil }
    /// The results there were before the first try to save this one, as in `LiftDraft`.
    var before: Set<UUID>?

    public init(session: TrainingSession?, today: String, wod: Wod? = nil) {
        (sessionId, resultId, sessionDay) = (session?.id, nil, session?.performedOn)
        day = session?.performedOn ?? today
        choose(wod)
    }

    public init(editing result: WodResult) {
        (sessionId, resultId, sessionDay, day, wodId) = (result.sessionId, result.id, result.performedOn, result.performedOn, result.wodId)
        (title, text) = (result.title, result.description)
        type = ScoreType(rawValue: result.scoreType) ?? .time
        if let time = result.timeS { (minutes, seconds) = (String(time / 60), String(time % 60)) }
        (rounds, reps) = (result.rounds.map(String.init) ?? "", result.reps.map(String.init) ?? "")
        (load, amount) = (result.loadKg.map(plain) ?? "", result.amount.map(plain) ?? "")
        (isCapped, scale) = (result.capped, Scale(rawValue: result.scale) ?? .rx)
        (rpe, notes) = (result.rpe.map(plain) ?? "", result.notes)
        chosen = WorkedMuscles(primary: result.primaryMuscles ?? [], secondary: result.secondaryMuscles ?? [])
    }

    /// Picks a named WOD, or nil for one typed in. The score fields are those of its score.
    public mutating func choose(_ wod: Wod?) {
        guard wod?.id != wodId || wod == nil else { return }
        wodId = wod?.id
        if let wod { type = ScoreType(rawValue: wod.scoreType) ?? .time }
        clearScore()
    }

    /// The WOD was saved under its name before the result: from now on it is that one.
    mutating func named(_ id: Int) { (wodId, savesAsNamed) = (id, false) }

    public var isDirty: Bool {
        resultId != nil || !(title + text + minutes + seconds + rounds + reps + load + amount + rpe + notes).trimmed.isEmpty || !muscles.isEmpty
    }

    /// Throws what is missing, so nobody waits for a reading to hear it.
    public func check() throws { _ = try body() }

    private mutating func clearScore() { (minutes, seconds, rounds, reps, load, amount, isCapped) = ("", "", "", "", "", "", false) }

    /// What the server gets, or what is missing. The same checks as `app/scoring.py`.
    func body() throws -> ResultBody {
        func whole(_ text: String, _ problem: String) throws -> Int {
            guard let value = parseNumber(text), (0...100_000).contains(value) else { throw DraftProblem(message: problem) }
            return Int(value.rounded())
        }
        func decimal(_ text: String, _ most: Double, _ problem: String) throws -> Double {
            guard let value = parseNumber(text), (0...most).contains(value) else { throw DraftProblem(message: problem) }
            return value
        }
        if wodId == nil, title.trimmed.isEmpty { throw DraftProblem(message: tr("Give the WOD a title")) }
        let effort = rpe.trimmed.isEmpty ? nil : parseNumber(rpe)
        if !rpe.trimmed.isEmpty, effort.map({ (1...10).contains($0) }) != true { throw DraftProblem(message: tr("RPE runs from 1 to 10")) }
        var body = ResultBody(sessionId: day == sessionDay ? sessionId : nil, performedOn: day, wodId: wodId, title: wodId == nil ? title.trimmed : nil,
                              description: wodId == nil ? text.trimmed : "", scoreType: wodId == nil ? type : nil, scale: scale, rpe: effort, notes: notes.trimmed)
        if wodId == nil { (body.primaryMuscles, body.secondaryMuscles) = (muscles.primaryMuscles, muscles.secondaryMuscles) }
        switch type {
        case .time where isCapped:
            body.capped = true
            body.reps = try whole(reps, tr("Enter the reps you finished"))
        case .time:
            let time = try (minutes.trimmed.isEmpty ? 0 : whole(minutes, tr("Check the minutes"))) * 60 + (seconds.trimmed.isEmpty ? 0 : whole(seconds, tr("Check the seconds")))
            guard (1...86_400).contains(time) else { throw DraftProblem(message: tr("Enter your time")) }
            body.timeS = time
        case .roundsReps:
            body.rounds = try whole(rounds, tr("Enter the rounds"))
            body.reps = reps.trimmed.isEmpty ? 0 : try whole(reps, tr("Check the extra reps"))
        case .reps: body.reps = try whole(reps, tr("Enter the total reps"))
        case .load: body.loadKg = try decimal(load, 1000, tr("Enter the load in kg"))
        case .calories: body.amount = try decimal(amount, 1_000_000, tr("Enter the calories"))
        case .distance: body.amount = try decimal(amount, 1_000_000, tr("Enter the metres"))
        }
        return body
    }
}

struct ResultBody: Encodable, Equatable {
    var sessionId: UUID?
    var performedOn: String
    var wodId: Int?
    var title: String?
    var description: String
    var scoreType: ScoreType?
    var scale: Scale
    var rpe: Double?
    var notes: String
    var capped = false
    var timeS: Int?, rounds: Int?, reps: Int?
    var loadKg: Double?, amount: Double?
    /// Not sent for a named WOD, which has its own.
    var primaryMuscles: [String]?, secondaryMuscles: [String]?
}
