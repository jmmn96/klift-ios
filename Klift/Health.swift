import HealthKit
import KliftKit

/// Reads running workouts from Apple Health, where Garmin Connect and the Apple Watch put them. It never writes there.
enum Health {
    private static let store = HKHealthStore()
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// iOS shows its own screen, once. It doesn't tell the app what was refused: then there are simply no runs.
    static func ask() async throws {
        try await store.requestAuthorization(toShare: [], read: [HKObjectType.workoutType(), HKQuantityType(.distanceWalkingRunning)])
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
