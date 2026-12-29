import HealthKit
import KliftKit

/// Reads running workouts from Apple Health, where Garmin Connect and the Apple Watch put them. It never writes there.
enum Health {
    private static let store = HKHealthStore()
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// iOS shows its own screen, once. It doesn't tell the app what was refused: then there are simply no runs.
    static func ask(runs: Bool = false, sleep: Bool = false) async throws {
        var types: Set<HKObjectType> = []
        if runs { types.formUnion([HKObjectType.workoutType(), HKQuantityType(.distanceWalkingRunning)]) }
        if sleep { types.insert(HKCategoryType(.sleepAnalysis)) }
        try await store.requestAuthorization(toShare: [], read: types)
    }

    /// Last night and the two weeks before. Used on this iPhone only.
    static func sleep(now: Date) async throws -> SleepNights {
        let predicate = HKQuery.predicateForSamples(withStart: Calendar.current.date(byAdding: .day, value: -16, to: now), end: nil)
        let found = try await HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)) // not the time in bed or awake
        return SleepNights(asleep: found.filter { asleep.contains($0.value) }.map { DateInterval(start: $0.startDate, end: $0.endDate) }, now: now)
    }

    static func runs(since start: Date) async throws -> [HealthRun] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .running), HKQuery.predicateForSamples(withStart: start, end: nil),
        ])
        let found = try await HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        return found.map { workout in
            // the total is for apps that store it without samples
            let distance = workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity() ?? workout.totalDistance
            return HealthRun(id: workout.uuid, start: workout.startDate, seconds: workout.duration, metres: distance?.doubleValue(for: .meter()) ?? 0)
        }
    }
}
