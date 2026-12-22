import AuthenticationServices
import KliftKit
import SwiftUI

@Observable
final class AppModel: LiftActions {
    /// Nil while the tokens can't be read: a button on the lock screen can start the app while the iPhone is locked.
    private(set) var isSignedIn: Bool?
    private(set) var isBusy = false
    private(set) var log: Log?
    var tab = AppTab.train
    var trainPath: [Route] = []
    var problem: String?

    /// The lift in the editor. Every change is kept on the phone, so closing the app loses nothing.
    var draft: LiftDraft? {
        didSet {
            guard draft != oldValue else { return }
            try? drafts.save(draft)
            RestClock.shared.show(status(of: draft))
        }
    }

    /// The WOD result and the routine being written. Kept like the lift.
    var wodDraft: WodDraft? {
        didSet { if wodDraft != oldValue { try? wodDrafts.save(wodDraft) } }
    }
    var routineDraft: RoutineDraft? {
        didSet { if routineDraft != oldValue { try? routineDrafts.save(routineDraft) } }
    }

    /// What is left of a routine or a repeated session.
    private(set) var plan: Plan? {
        didSet { if plan != oldValue { try? plans.save(plan) } }
    }

    private let store: any TokenStore
    private let account: Account
    private let api: API
    private let drafts = KeptFile<LiftDraft>("lift-draft")
    private let plans = KeptFile<Plan>("plan")
    private let wodDrafts = KeptFile<WodDraft>("wod-draft")
    private let routineDrafts = KeptFile<RoutineDraft>("routine-draft")

    init() {
        let http = LiveHTTP()
        #if DEBUG
        // Kept until you sign out: iOS starts the app without this setting for a button on the lock screen.
        if let given = ProcessInfo.processInfo.environment["KLIFT_LOCAL_SERVER"] { UserDefaults.standard.set(given, forKey: "localServer") }
        let local = UserDefaults.standard.string(forKey: "localServer").flatMap(URL.init(string:))
        #else
        let local: URL? = nil
        #endif
        store = local == nil ? KeychainTokenStore() : LocalServerStore()
        account = Account(store: store, http: http)
        api = API(base: local ?? Self.server, http: http, account: account)
        RestClock.shared.actions = self
        readSignIn() // at once, so a signed-in user never sees the sign-in screen flash by
    }

    /// Again when the app comes to the front, for when it was started while locked.
    func readSignIn() {
        guard isSignedIn == nil else { return }
        do { isSignedIn = try store.load() != nil } catch let error as KeychainError where error.isLocked {} catch { isSignedIn = false }
    }

    /// Set in Config/Local.xcconfig.
    private static var server: URL {
        guard let host = Bundle.main.object(forInfoDictionaryKey: "KliftAPIHost") as? String,
              !host.isEmpty, let url = URL(string: "https://\(host)") else {
            fatalError("KLIFT_API_HOST is missing: see README.md")
        }
        return url
    }

    // MARK: Sign-in

    func signIn(with browser: WebAuthenticationSession) async {
        await run {
            let attempt = try SignInAttempt(config: try await self.api.signInConfig())
            // Ephemeral: no cookie is left behind, so signing out here really asks for the password next time.
            let callback = try await browser.authenticate(using: attempt.url, callback: .customScheme(SignInAttempt.scheme),
                                                          preferredBrowserSession: .ephemeral, additionalHeaderFields: [:])
            try await self.account.finish(attempt, callback: callback)
            self.isSignedIn = true
        }
    }

    func signOut() async {
        await run {
            try self.drafts.save(nil)
            try self.plans.save(nil)
            try self.wodDrafts.save(nil)
            try self.routineDrafts.save(nil)
            try await self.account.signOut()
            self.plan = nil
            UserDefaults.standard.removeObject(forKey: "localServer") // debug builds only
            RestClock.shared.stop()
            RestClock.shared.show(nil)
            self.showSignIn()
        }
    }

    private func showSignIn() {
        (log, trainPath, tab, isSignedIn) = (nil, [], .train, false)
        (draft, wodDraft, routineDraft) = (nil, nil, nil)
    }

    // MARK: The log

    func load() async {
        await run {
            let log = try await self.api.log()
            guard self.log == nil else {
                self.log = log
                return
            }
            let (wod, routine) = (try self.wodDrafts.load(), try self.routineDrafts.load())
            let (kept, plan) = (try self.drafts.load(), try self.plans.load()) // before anything is shown: a try again reads them too
            self.log = log
            self.plan = plan.flatMap { log.session($0.sessionId) == nil ? nil : $0 }
            // Back to where you were at the gym: the open session, and the lift that was being logged.
            if let kept {
                if log.session(kept.sessionId) != nil {
                    self.trainPath = [.session(kept.sessionId)]
                    self.draft = kept
                } else {
                    try self.drafts.save(nil)
                }
            } else if let open = self.openSession {
                self.trainPath = [.session(open.id)]
            }
            if self.draft == nil {
                RestClock.shared.show(nil)
                (self.wodDraft, self.routineDraft) = (wod, wod == nil ? routine : nil)
            }
        }
    }

    // MARK: Sessions

    /// The session to continue, if one is under way.
    var openSession: TrainingSession? { log?.latestSessions.first { $0.isOpen(at: .now) } }

    func show(_ session: UUID) {
        tab = .train
        trainPath = [.session(session)]
    }

    /// Starts a session now, or adds one for an earlier day. A plan lists what to do in it.
    func startSession(title: String, on day: String? = nil, plan items: [PlanItem] = []) async {
        await run {
            let known = Set(self.log?.sessions.map(\.id) ?? [])
            let session: TrainingSession
            do {
                session = try await self.api.startSession(title: title, on: day)
            } catch KliftError.notConfirmed {
                // It may have been made all the same: look before anyone makes a second one.
                let fresh = try await self.api.log()
                self.log = fresh
                guard let made = fresh.latestSessions.first(where: { !known.contains($0.id) }) else { throw KliftError.notConfirmed }
                session = made
            }
            self.log?.put(session)
            if !items.isEmpty { self.plan = Plan(sessionId: session.id, items: items) }
            self.show(session.id)
        }
    }

    func repeatSession(_ session: TrainingSession) async {
        guard let log else { return }
        await startSession(title: session.title, plan: log.planToRepeat(session.id))
    }

    func start(_ routine: Routine) async {
        guard let log else { return }
        await startSession(title: routine.name, plan: log.plan(of: routine))
    }

    func start(_ suggestion: DueMuscles.Suggestion) async {
        switch suggestion.source {
        case .session(let session): await repeatSession(session)
        case .routine(let routine): await start(routine)
        }
    }

    func steps(of session: UUID) -> [Plan.Step] {
        guard let plan, let log, plan.sessionId == session else { return [] }
        return plan.steps(in: log)
    }

    func skip(_ step: Plan.Step) { plan?.skip(step) }

    @discardableResult
    func finish(_ session: TrainingSession) async -> Bool {
        await run { self.log?.put(try await self.api.finish(session)) }
    }

    @discardableResult
    func update(_ session: UUID, _ body: API.SessionBody) async -> Bool {
        await run {
            self.log?.put(try await self.api.update(session, body))
            if let fresh = try? await self.api.log() { self.log = fresh } // a new date moves its lifts, and with them the records
        }
    }

    @discardableResult
    func delete(_ session: UUID) async -> Bool {
        await run {
            try await self.api.deleteSession(session)
            self.log?.removeSession(session)
            if self.plan?.sessionId == session { self.plan = nil }
            if let fresh = try? await self.api.log() { self.log = fresh }
        }
    }

    // MARK: Body

    @discardableResult
    func weighIn(_ kg: Double, on day: String) async -> Bool {
        await run { self.log?.put(try await self.api.weighIn(kg, on: day)) }
    }

    func deleteWeighIn(_ day: String) async {
        await run {
            try await self.api.deleteWeighIn(day)
            self.log?.removeWeighIn(day)
        }
    }

    func setBodyType(_ type: String) async {
        await run { self.log?.settings = try await self.api.setBodyType(type) }
    }

    // MARK: Rest

    /// Ticks a set, or takes the tick away. A tick starts the rest (klift ADR 0019).
    func toggleDone(_ set: DraftSet, number: Int) {
        change { $0.toggleDone(set.id) }
        if !set.isDone { startRest(after: set, number: number) }
    }

    private func startRest(after set: DraftSet, number: Int) {
        guard let lift = RestClock.shared.lift ?? status(of: draft) else { return }
        RestClock.shared.start(set.isWarmup ? Settings.warmupRest : lift.rest, "\(set.isWarmup ? "Warm-up" : "Set \(number)") · \(lift.exercise)")
    }

    private func status(of draft: LiftDraft?, problem: String? = nil) -> LiftStatus? {
        guard let draft, let exercise = draft.exercise else { return nil }
        // Without the log, as when the lock screen started the app, the time from before still holds.
        let rest = log.map { $0.settings.exerciseRest[exercise.id] ?? $0.settings.restS } ?? RestClock.shared.lift?.rest ?? 120
        var status = draft.status(rest: rest)
        status?.problem = problem
        return status
    }

    /// Changes the lift being logged. A button on the lock screen can start the app without loading the log:
    /// then the change goes to the kept copy, which opens later.
    private func change(_ edit: (inout LiftDraft) -> Void) {
        if var open = draft {
            edit(&open)
            draft = open
        } else if log == nil, var kept = try? drafts.load() {
            edit(&kept)
            try? drafts.save(kept)
            RestClock.shared.show(status(of: kept))
        }
    }

    // MARK: From the lock screen

    func doneNextSet() {
        var done: (number: Int, set: DraftSet)?
        change { draft in
            done = draft.next
            if let done { draft.toggleDone(done.set.id) }
        }
        if let done { startRest(after: done.set, number: done.number) }
    }

    func nudgeNextSet(by kg: Double) {
        let bar = UserDefaults.standard.object(forKey: "bar") as? Double ?? 20
        change { draft in if let next = draft.next { draft.nudge(next.set.id, by: kg, bar: bar) } }
    }

    func saveFromLockScreen() async {
        readSignIn()
        if log == nil { await load() }
        if draft != nil { await saveLift() }
        if let problem { RestClock.shared.show(status(of: (try? drafts.load()) ?? draft, problem: problem)) }
    }

    func setDefaultRest(_ seconds: Int) async {
        await run { self.log?.settings = try await self.api.setDefaultRest(seconds) }
    }

    func setRest(_ seconds: Int?, of exercise: Int) async {
        await run {
            try await self.api.setRest(seconds, of: exercise)
            self.log?.settings.setRest(seconds, of: exercise)
            RestClock.shared.show(self.status(of: self.draft))
        }
    }

    /// Records over the whole log. The copy on the phone stops at the last 2,000 lifts.
    func records(_ exercise: Int) async throws -> ExerciseRecords { try await api.records(exercise) }

    // MARK: The lift in the editor

    func pick(_ exercise: Exercise, planned: [PlannedSets] = []) {
        guard let log, let draft, let session = log.session(draft.sessionId) else { return }
        self.draft?.pick(exercise, lastTime: log.lastTime(exercise.id, before: session), planned: planned)
    }

    func saveLift() async {
        await run {
            guard let draft = self.draft, let log = self.log else { return }
            let entry = try await self.api.save(draft, in: log) { marked in
                try await MainActor.run {
                    try self.drafts.save(marked)
                    self.draft = marked
                }
            }
            if draft.entryId == nil {
                self.log?.add(entry)
            } else {
                self.log?.put(entry)
                await self.refreshBests([draft.exerciseBefore, entry.exercise.id])
            }
            self.draft = nil
        }
    }

    func deleteLift() async {
        await run {
            guard let draft = self.draft, let id = draft.entryId else { return }
            try await self.api.deleteEntry(id)
            self.log?.removeEntry(id)
            await self.refreshBests([draft.exerciseBefore])
            self.draft = nil
        }
    }

    // MARK: WODs, routines and your own exercises

    func saveWod() async {
        await run {
            guard let draft = self.wodDraft, let log = self.log else { return }
            let saved = try await self.api.save(draft, in: log) { marked in
                try await MainActor.run {
                    try self.wodDrafts.save(marked)
                    self.wodDraft = marked
                }
            }
            if let wod = saved.wod { self.log?.put(wod) }
            self.log?.put(saved.result)
            self.wodDraft = nil
            // Without a session the server chose or made one
            if let id = saved.result.sessionId, self.log?.session(id) == nil, let fresh = try? await self.api.log() { self.log = fresh }
        }
    }

    func deleteWod() async {
        await run {
            guard let id = self.wodDraft?.resultId else { return }
            try await self.api.deleteResult(id)
            self.log?.removeResult(id)
            self.wodDraft = nil
        }
    }

    func saveRoutine() async {
        await run {
            guard let draft = self.routineDraft, let log = self.log else { return }
            let routine = try await self.api.save(draft, in: log) { marked in
                try await MainActor.run {
                    try self.routineDrafts.save(marked)
                    self.routineDraft = marked
                }
            }
            self.log?.put(routine)
            self.routineDraft = nil
        }
    }

    func deleteRoutine(_ id: UUID) async {
        await run {
            try await self.api.deleteRoutine(id)
            self.log?.removeRoutine(id)
            self.routineDraft = nil
        }
    }

    func create(_ exercise: NewExercise) async -> Exercise? {
        var made: Exercise?
        await run {
            let new = try await self.api.create(exercise)
            self.log?.put(new)
            made = new
        }
        return made
    }

    private func refreshBests(_ exercises: Set<Int?>) async {
        for id in exercises.compactMap(\.self) {
            if let records = try? await api.records(id) { log?.setBests(records, of: id) }
        }
    }

    // MARK: -

    /// False when it did not work. `problem` then says why.
    @discardableResult
    private func run(_ work: () async throws -> Void) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        problem = nil
        defer { isBusy = false }
        do {
            try await work()
            return true
        } catch is CancellationError {
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
        } catch KliftError.notSignedIn {
            // What is being written stays on the phone: it opens again after signing in.
            let (kept, wod, routine) = (draft, wodDraft, routineDraft)
            showSignIn()
            if let kept { try? drafts.save(kept) }
            if let wod { try? wodDrafts.save(wod) }
            if let routine { try? routineDrafts.save(routine) }
            RestClock.shared.show(status(of: kept, problem: "Open Klift to sign in"))
            problem = KliftError.notSignedIn.localizedDescription
        } catch {
            problem = error.localizedDescription
        }
        return false
    }
}
