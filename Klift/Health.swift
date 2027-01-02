import HealthKit
import KliftKit

/// Reads workouts from Apple Health, where Garmin Connect and the Apple Watch put them: runs, and the others if you ask. It never writes there.
enum Health {
    private static let store = HKHealthStore()
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// iOS shows its own screen, once. It doesn't tell the app what was refused: then there is simply nothing.
    static func ask(runs: Bool = false, workouts: Bool = false, sleep: Bool = false, routes: Bool = false) async throws {
        var types: Set<HKObjectType> = []
        if workouts { types.insert(HKObjectType.workoutType()) }
        if runs { types.formUnion([HKObjectType.workoutType(), HKQuantityType(.distanceWalkingRunning)]) }
        if routes { types.formUnion([HKObjectType.workoutType(), HKSeriesType.workoutRoute()]) }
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

    /// All but runs, which have their own way in, and what a watch starts by itself or is no training, like walks.
    static func workouts(since start: Date) async throws -> [HealthWorkout] {
        let found = try await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: nil))], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        return found.compactMap { workout in
            kind(of: workout.workoutActivityType).map { HealthWorkout(id: workout.uuid, start: workout.startDate, seconds: workout.duration, kind: $0.0, title: $0.1) }
        }
    }

    /// Nil = left out.
    private static func kind(of type: HKWorkoutActivityType) -> (ActivityKind, String)? {
        switch type {
        case .running, .walking, .wheelchairWalkPace, .wheelchairRunPace, .cooldown, .preparationAndRecovery: nil
        case .cycling, .handCycling: (.cycling, "")
        case .swimming: (.swimming, "")
        case .yoga, .mindAndBody: (.yoga, "")
        case .pilates, .barre: (.pilates, "")
        case .flexibility: (.stretching, "")
        case .traditionalStrengthTraining, .functionalStrengthTraining: (.other, "Strength training")
        case .highIntensityIntervalTraining: (.other, "HIIT")
        case .crossTraining, .mixedCardio: (.other, "Cross training")
        case .coreTraining: (.other, "Core training")
        case .rowing: (.other, "Rowing")
        case .elliptical: (.other, "Elliptical")
        case .stairs, .stairClimbing, .stepTraining: (.other, "Stairs")
        case .hiking: (.other, "Hiking")
        case .climbing: (.other, "Climbing")
        case .jumpRope: (.other, "Jump rope")
        case .boxing, .kickboxing, .martialArts: (.other, "Martial arts")
        case .tennis: (.other, "Tennis")
        case .soccer: (.other, "Soccer")
        case .basketball: (.other, "Basketball")
        case .badminton: (.other, "Badminton")
        case .volleyball: (.other, "Volleyball")
        case .golf: (.other, "Golf")
        case .cardioDance, .socialDance: (.other, "Dance")
        case .downhillSkiing, .crossCountrySkiing: (.other, "Skiing")
        case .snowboarding: (.other, "Snowboarding")
        case .skatingSports: (.other, "Skating")
        case .surfingSports: (.other, "Surfing")
        case .paddleSports: (.other, "Paddling")
        default: (.other, "Workout")
        }
    }

    /// The line of a workout, where it was recorded well. Empty when it has none.
    static func route(of id: UUID) async throws -> [RoutePoint] {
        let workouts = try await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: []).result(for: store)
        guard let workout = workouts.first else { return [] }
        let routes = try await HKSampleQueryDescriptor(predicates: [.sample(type: HKSeriesType.workoutRoute(), predicate: HKQuery.predicateForObjects(from: workout))],
                                                       sortDescriptors: [SortDescriptor(\HKSample.startDate)]).result(for: store)
        var line: [RoutePoint] = []
        for case let route as HKWorkoutRoute in routes {
            for try await place in HKWorkoutRouteQueryDescriptor(route).results(for: store) where (0...50).contains(place.horizontalAccuracy) {
                line.append(RoutePoint(place.coordinate.latitude, place.coordinate.longitude))
            }
        }
        return line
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
