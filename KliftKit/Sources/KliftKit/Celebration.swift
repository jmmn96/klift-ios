import Foundation

/// A new record, as the screen and the shared image show it (klift ADR 0022). It holds nothing else about you.
public struct Celebration: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let title: String
    public let big: String
    public let unit: String
    public let gain: String
    public let old: String
    public let oldDay: String?
    public let day: String
    /// To draw the bar. Nil for lifts without one.
    public let barWeight: Double?
    /// The old best, to count up from. Nil for WODs: a time isn't one number.
    public let from: Double?

    /// `bests` is everything logged before this lift.
    public init?(_ entry: Entry, before bests: Bests?) {
        switch bests?.record(in: entry.sets) {
        case .weight(let set, let old):
            (big, unit, gain) = (shown(set.weightKg), "kg × \(entry.exercise.times(set.reps))", "+\(shown(set.weightKg - old.weightKg)) kg")
            (self.old, oldDay) = (entry.exercise.text(old.weightKg, old.reps), old.performedOn)
            (barWeight, from) = (entry.exercise.isBarbell ? set.weightKg : nil, old.weightKg)
        case .reps(let reps, let old):
            (big, unit, gain, self.old, oldDay, barWeight) = (String(reps), entry.exercise.timed ? "s" : tr("reps"), "+\(entry.exercise.times(reps - old))", entry.exercise.count(old), nil, nil)
            from = Double(old)
        case nil: return nil
        }
        (title, day) = (entry.exercise.shownName, entry.performedOn)
    }

    /// A result is a record when it beats the best one of the same named WOD and scale.
    public init?(_ result: WodResult, beating best: WodResult?) {
        guard result.wodId != nil, let best, best.scale == result.scale, result.isBetter(than: best) else { return nil }
        (title, big, unit, day) = ("\(result.title) (\(result.scaleName))", ServerText.score(result.score), "", result.performedOn)
        (old, oldDay, barWeight, from) = (ServerText.score(best.score), best.performedOn, nil, nil)
        gain = switch result.scoreType {
        case "time": if let new = result.timeS, let old = best.timeS, !result.capped, !best.capped { tr("\(clockText(Double(old - new))) faster") } else { "" }
        case "reps": "+\((result.reps ?? 0) - (best.reps ?? 0))"
        case "load": "+\(shown((result.loadKg ?? 0) - (best.loadKg ?? 0))) kg"
        case "calories", "distance": "+\(shown((result.amount ?? 0) - (best.amount ?? 0)))"
        default: "" // rounds and reps: no one number says it
        }
    }
}
