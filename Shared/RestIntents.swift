import AppIntents

/// The buttons on the Live Activity. `LiveActivityIntent` runs in the app, without opening it.
struct AddRestIntent: LiveActivityIntent {
    nonisolated static let title: LocalizedStringResource = LocalizedStringResource("Change the rest time", table: "Shared")
    nonisolated static let isDiscoverable = false
    @Parameter(title: LocalizedStringResource("Seconds", table: "Shared")) var seconds: Int

    init() {}
    init(_ seconds: Int) { self.seconds = seconds }

    @MainActor func perform() async throws -> some IntentResult {
        RestClock.shared.add(seconds)
        await RestClock.shared.settle()
        return .result()
    }
}

struct PauseRestIntent: LiveActivityIntent {
    nonisolated static let title: LocalizedStringResource = LocalizedStringResource("Pause or resume the rest", table: "Shared")
    nonisolated static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        RestClock.shared.togglePause()
        await RestClock.shared.settle()
        return .result()
    }
}

struct StopRestIntent: LiveActivityIntent {
    nonisolated static let title: LocalizedStringResource = LocalizedStringResource("Skip the rest", table: "Shared")
    nonisolated static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        RestClock.shared.stop()
        await RestClock.shared.settle()
        return .result()
    }
}

/// Ticks the next set. The rest starts, as when you tick it in the app.
struct DoneSetIntent: LiveActivityIntent {
    nonisolated static let title: LocalizedStringResource = LocalizedStringResource("Set done", table: "Shared")
    nonisolated static let isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        RestClock.shared.actions?.doneNextSet()
        await RestClock.shared.settle()
        return .result()
    }
}

struct NudgeSetIntent: LiveActivityIntent {
    nonisolated static let title: LocalizedStringResource = LocalizedStringResource("Change the weight", table: "Shared")
    nonisolated static let isDiscoverable = false
    @Parameter(title: LocalizedStringResource("kg", table: "Shared")) var kg: Double

    init() {}
    init(_ kg: Double) { self.kg = kg }

    @MainActor func perform() async throws -> some IntentResult {
        RestClock.shared.actions?.nudgeNextSet(by: kg)
        await RestClock.shared.settle()
        return .result()
    }
}

/// Saves the lift. iOS asks for Face ID first when the iPhone is locked: the sign-in tokens can't be read before that.
struct SaveLiftIntent: LiveActivityIntent {
    nonisolated static let title: LocalizedStringResource = LocalizedStringResource("Save the lift", table: "Shared")
    nonisolated static let isDiscoverable = false
    nonisolated static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        await RestClock.shared.actions?.saveFromLockScreen()
        await RestClock.shared.settle()
        return .result()
    }
}
