import Foundation

/// Training that is not lifting, a WOD or a run (klift ADR 0046).
public enum ActivityKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case functional = "hyrox", pilates, yoga, stretching, cycling, swimming, other // the word in the API stays (klift ADR 0075)

    public var id: String { rawValue }
    /// For the screen.
    public var name: String {
        switch self {
        case .functional: tr("Functional fitness")
        case .pilates: tr("Pilates")
        case .yoga: tr("Yoga")
        case .stretching: tr("Stretching")
        case .cycling: tr("Cycling")
        case .swimming: tr("Swimming")
        case .other: tr("Something else")
        }
    }

    /// The English title: what is stored, sent and compared (klift ADR 0077).
    public var apiTitle: String {
        switch self {
        case .functional: "Functional fitness"
        case .pilates: "Pilates"
        case .yoga: "Yoga"
        case .stretching: "Stretching"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .other: "Something else"
        }
    }

    /// Klift can't know if your legs are tired after it, so it asks.
    public var asksAboutLegs: Bool { self == .cycling || self == .other }

    /// One this version doesn't know is something else: the log must still open.
    public init(from decoder: any Decoder) throws {
        self = ActivityKind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }
}

/// It makes a trained day, and counts for nothing else: no records, no muscles and no kilometres. Stretching doesn't even make one (klift ADR 0068).
public struct Activity: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let performedOn: String
    public let kind: ActivityKind
    public let title: String
    public let durationS: Int?
    public let rpe: Double?
    public let notes: String
    public let createdAt: Date
    /// What a stretching session was. Nil for all others, and from a server that doesn't know it.
    public let stretch: StretchDone?

    public var isTraining: Bool { kind != .stretching }
    public var name: String { !title.isEmpty ? ServerText.activity(title) : kind == .other ? tr("Activity") : kind.name }

    /// `name` as it is stored and compared: in English.
    var apiName: String { !title.isEmpty ? title : kind == .other ? "Activity" : kind.apiTitle }
}

/// What someone does on a day of the week, besides lifting and WODs.
public struct OtherDay: Codable, Hashable, Sendable {
    public var day: Int // 1 = Monday
    public var kind: ActivityKind
    public var title: String
    public var tiredLegs: Bool
    public init(day: Int, kind: ActivityKind, title: String = "", tiredLegs: Bool = false) { (self.day, self.kind, self.title, self.tiredLegs) = (day, kind, title, tiredLegs) }
}

/// The activity being typed or changed. Kept on the phone until it is saved. Its id is made here, so saving it twice stores it once.
public struct ActivityDraft: Codable, Equatable, Sendable {
    public let id: UUID
    public let isNew: Bool
    public var day: String
    public var kind: ActivityKind
    public var title = "", hours = "", minutes = "", rpe = "", notes = ""
    /// Sent back as it was.
    public var stretch: StretchDone?

    public init(today: String) { (id, isNew, day, kind) = (UUID(), true, today, .pilates) }

    /// From the schedule: a plan has a name only.
    public init(doing planned: PlannedWorkout, today: String) {
        (id, isNew, day) = (UUID(), true, min(planned.body.plannedOn, today))
        kind = ActivityKind(named: planned.body.title)
        title = kind == .other ? planned.body.title : ""
    }

    public init(editing activity: Activity) {
        (id, isNew, day, kind, title, notes, stretch) = (activity.id, false, activity.performedOn, activity.kind, activity.title, activity.notes, activity.stretch)
        if let time = activity.durationS { (hours, minutes) = (time >= 3600 ? String(time / 3600) : "", String(time / 60 % 60)) }
        rpe = activity.rpe.map(plain) ?? ""
    }

    public var isDirty: Bool { !isNew || !(title + hours + minutes + rpe + notes).trimmed.isEmpty }

    struct Body: Encodable, Equatable {
        let performedOn: String, kind: ActivityKind, title: String, durationS: Int?, rpe: Double?, notes: String
        var stretch: StretchDone? = nil
    }

    func body() throws -> Body {
        func whole(_ text: String, _ most: Double, _ problem: String) throws -> Int {
            if text.trimmed.isEmpty { return 0 }
            guard let value = parseNumber(text), (0...most).contains(value), value == value.rounded() else { throw DraftProblem(message: problem) }
            return Int(value)
        }
        if kind == .other, title.trimmed.isEmpty { throw DraftProblem(message: tr("Give it a name")) }
        let time = try whole(hours, 72, tr("Check the hours")) * 3600 + whole(minutes, 4320, tr("Check the minutes")) * 60
        guard time <= 259_200 else { throw DraftProblem(message: tr("Check the time")) }
        let effort = rpe.trimmed.isEmpty ? nil : parseNumber(rpe)
        if !rpe.trimmed.isEmpty, effort.map({ (1...10).contains($0) }) != true { throw DraftProblem(message: tr("How hard it was runs from 1 to 10")) }
        return Body(performedOn: day, kind: kind, title: kind == .other ? title.trimmed : "", durationS: time == 0 ? nil : time, rpe: effort, notes: notes.trimmed, stretch: kind == .stretching ? stretch : nil)
    }
}

extension ActivityKind {
    /// "yoga" is yoga, and a name Klift doesn't know is something else.
    public init(named name: String) {
        let key = activityKey(name)
        self = Self.allCases.first { kind in
            kind != .other && (activityKey(kind.apiTitle) == key || activityKey(Language.$override.withValue(.spanish) { kind.name }) == key)
        } ?? .other
    }
}

/// To compare what is typed in either language: without accents.
func activityKey(_ text: String) -> String { Log.normal(text.folding(options: .diacriticInsensitive, locale: nil)) }

extension Log {
    /// Newest first.
    public var latestActivities: [Activity] { activities.sorted { ($0.performedOn, $0.createdAt) > ($1.performedOn, $1.createdAt) } }

    public mutating func put(_ activity: Activity) {
        if let i = activities.firstIndex(where: { $0.id == activity.id }) { activities[i] = activity } else { activities.append(activity) }
    }

    public mutating func removeActivity(_ id: UUID) { activities.removeAll { $0.id == id } }

    /// Those whose name or notes match. All of them for no text.
    public func activities(matching filter: String) -> [Activity] {
        let query = activityKey(filter)
        return query.isEmpty ? latestActivities : latestActivities.filter { activity in
            let spanish = Language.$override.withValue(.spanish) { "\(activity.name) \(activity.kind.name)" }
            return activityKey("\(activity.apiName) \(activity.kind.apiTitle) \(spanish) \(activity.notes)").contains(query)
        }
    }

    /// Every day you trained on. Stretching alone is no training.
    var trainedOn: [String] { sessions.map(\.performedOn) + runs.map(\.performedOn) + activities.filter(\.isTraining).map(\.performedOn) }
    /// Every day something was logged on, to go back to.
    var loggedOn: [String] { sessions.map(\.performedOn) + runs.map(\.performedOn) + activities.map(\.performedOn) }
}

extension API {
    /// Makes it or replaces it. After a lost answer the same one can go again.
    public func save(_ draft: ActivityDraft) async throws -> Activity { try await put("activities/\(draft.id.uuidString.lowercased())", try draft.body()) }
    public func deleteActivity(_ id: UUID) async throws { try await remove("activities/\(id.uuidString.lowercased())") }
}

extension KeyedDecodingContainer {
    /// A copy on the phone, or a server, from before there were activities has none.
    func decode(_ type: [Activity].Type, forKey key: Key) throws -> [Activity] { try decodeIfPresent(type, forKey: key) ?? [] }
}

extension TrainingProfile {
    /// Everything on one day of the week, in the order of the list: lifting, the WOD, then the others.
    public func training(on day: Int) -> [String] {
        (gymDays.contains(day) ? [tr("Lifting")] : []) + (wodDays.contains(day) ? [tr("WOD")] : [])
            + ActivityKind.allCases.flatMap { kind in (otherDays ?? []).filter { $0.day == day && $0.kind == kind }.map { $0.title.isEmpty ? kind.name : $0.title } }
    }

    public func does(_ kind: ActivityKind, on day: Int? = nil) -> Bool { otherDays?.contains { $0.kind == kind && (day == nil || $0.day == day) } == true }

    /// Switches an activity on a day on or off. A name and the answer about the legs hold for all its days.
    public mutating func toggle(_ kind: ActivityKind, on day: Int) {
        var days = otherDays ?? []
        if does(kind, on: day) { days.removeAll { $0.kind == kind && $0.day == day } } else {
            let known = days.first { $0.kind == kind }
            days.append(OtherDay(day: day, kind: kind, title: known?.title ?? "", tiredLegs: known?.tiredLegs ?? false))
        }
        otherDays = days
    }

    public mutating func setTiredLegs(_ isTired: Bool, after kind: ActivityKind) { otherDays = otherDays?.map { var day = $0; if day.kind == kind { day.tiredLegs = isTired }; return day } }
    public mutating func setTitle(_ title: String) { otherDays = otherDays?.map { var day = $0; if day.kind == .other { day.title = title }; return day } }
}
