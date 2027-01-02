import AuthenticationServices
import KliftKit
import SwiftUI
import UIKit
import WidgetKit

@Observable
final class AppModel: LiftActions {
    /// Nil while the tokens can't be read: a button on the lock screen can start the app while the iPhone is locked.
    private(set) var isSignedIn: Bool?
    private(set) var isBusy = false
    private(set) var log: Log? {
        didSet {
            keepCopy()
            tidySheet()
        }
    }
    /// The log shown is the copy on this phone: the fresh one is not in yet, or can't be reached (klift ADR 0023).
    private(set) var isCopy = false
    private(set) var isRefreshing = false
    /// Sessions finished or deleted here, and lifts, that the server doesn't have yet (klift ADR 0042, 0069). The log shows them as done.
    private(set) var unsent: [Unsent] = [] {
        didSet { if unsent != oldValue { try? unsentFile.save(unsent.isEmpty ? nil : unsent) } }
    }
    /// They have been waiting for more than a moment: say so.
    private(set) var isWaiting = false
    /// When the app last came to the front. Without it, a screen that was left open would not see that hours went by.
    private(set) var now = AppModel.clock
    /// When you said that you were still training, by session.
    private(set) var wentOn = AppModel.keptWentOn {
        didSet { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: wentOn.map { ($0.key.uuidString, $0.value) }), forKey: "wentOn") }
    }
    private static var keptWentOn: [UUID: Date] {
        let kept = UserDefaults.standard.dictionary(forKey: "wentOn") as? [String: Date] ?? [:]
        return Dictionary(uniqueKeysWithValues: kept.compactMap { id, date in UUID(uuidString: id).map { ($0, date) } })
    }
    /// Which of today's runs you checked in for.
    var checkedIn = (try? KeptFile<CheckedIn>("checked-in").load()) ?? CheckedIn() {
        didSet { if checkedIn != oldValue { try? checkedInFile.save(checkedIn) } }
    }
    /// Your colour and what Klift calls you. Only on this phone: never send them (klift ADR 0067).
    var me = (try? KeptFile<Me>("me").load()) ?? Me() {
        didSet {
            guard me != oldValue else { return }
            try? meFile.save(me)
            keepCopy() // the widgets have your colour
        }
    }
    /// A new record to show, once the screen it was saved from has closed.
    var celebration: Celebration?
    /// Shown once, right after a session is finished.
    var summary: SessionSummary?
    var tab = AppTab.today
    var todayPath: [Route] = []
    /// What the Calendar shows: a month, 0 is this one, and the day that was tapped.
    var calendar = CalendarSpot()
    var calendarPath: [Route] = []
    /// What the Run tab shows, and the races of every city (klift ADR 0053).
    var run = RunSpot()
    var runPath: [Route] = []
    private(set) var raceList: RaceList?
    private(set) var racesProblem: String?
    /// Race times your runs point to (klift ADR 0074). Not kept: the server works them out again.
    private(set) var predictions: RacePredictions?
    private(set) var predictionsProblem: String?
    /// The run you are asked about.
    var ratingRun: Run?
    /// The races you want to hear about before entries close. Only on this phone: never send them (klift ADR 0054).
    private(set) var raceReminders: [RaceReminder] = [] {
        didSet { if hasReadReminders, raceReminders != oldValue { try? reminderFile.save(raceReminders.isEmpty ? nil : raceReminders) } }
    }
    /// False before the first unlock after a restart: nothing may be saved over them then.
    private var hasReadReminders = false
    var problem: String?

    /// The lifts of the open session, as one list (klift ADR 0069). Kept on the phone: what is typed or ticked and not sent yet is here.
    private(set) var sheet: SessionSheet? {
        didSet {
            guard sheet != oldValue else { return }
            try? sheets.save(sheet)
            showOnLockScreen()
        }
    }
    /// The lift that kept the session from being finished: the list scrolls there.
    var flagged: UUID?

    /// The lift in the editor: one of a session that is over. Every change is kept on the phone, so closing the app loses nothing.
    var draft: LiftDraft? {
        didSet { if draft != oldValue { try? drafts.save(draft) } }
    }

    /// Refused by the server after its session was closed: they open in the editor, one at a time, so nothing is lost.
    private var refused: [LiftDraft] = [] {
        didSet { if refused != oldValue { try? refusedFile.save(refused.isEmpty ? nil : refused) } }
    }

    /// The WOD result and the routine being written. Kept like the lift.
    var wodDraft: WodDraft? {
        didSet { if wodDraft != oldValue { try? wodDrafts.save(wodDraft) } }
    }
    /// The workout text that Apple's model is reading now.
    private(set) var readingWod: String?
    /// The one it could not read. Save tries again.
    private(set) var unreadableWod: String?
    @ObservationIgnored private var wodReading: Task<[WodMove]?, Never>?
    /// "Make me a routine" is open. It can be opened from Today and from Library.
    var isMakingRoutine = false
    /// The plan that "Change plan" shows.
    var changingPlan: PlannedWorkout?
    /// "Add lifting" is open for this day (klift-ios #127).
    var liftingDay: LiftingDay?
    /// The planned run whose route is open (klift ADR 0078).
    var routing: PlannedWorkout?
    /// A run was saved without the route of its plan.
    var routeNote: String?
    /// Plans on their way to another day. The screens show them there before the server has them.
    private(set) var moving: [UUID: String] = [:]
    /// What was moved last, for the note with Undo.
    var moved: MovedPlan?
    var routineDraft: RoutineDraft? {
        didSet {
            if routineDraft != oldValue { try? routineDrafts.save(routineDraft) }
            if routineDraft == nil { isRoutineForPlan = false }
        }
    }
    /// The routine being written is for the plan that is open. That plan shows the editor then, and not the app behind it: it can't show two sheets.
    private(set) var isRoutineForPlan = false

    func writeForPlan(_ draft: RoutineDraft) { (isRoutineForPlan, routineDraft) = (true, draft) }

    var runDraft: RunDraft? {
        didSet { if runDraft != oldValue { try? runDrafts.save(runDraft) } }
    }

    var activityDraft: ActivityDraft? {
        didSet { if activityDraft != oldValue { try? activityDrafts.save(activityDraft) } }
    }

    /// The stretching session that is under way (klift ADR 0068). Kept until it is saved or thrown away.
    var stretchClock: StretchClock? {
        didSet { if stretchClock != oldValue { try? stretchClocks.save(stretchClock) } }
    }
    /// The session that is shown as a list before it starts. Not kept on the phone: nothing is done yet.
    var stretchToSee: StretchSession?
    /// The goal that is being measured.
    var measuring: StretchGoal?
    /// Measured once the screen of the session is gone: two at once don't show.
    private var measuresNext: StretchGoal?

    /// Klift reads runs from Apple Health on this iPhone. Off until you turn it on.
    private(set) var readsHealth = UserDefaults.standard.bool(forKey: "readsHealth") {
        didSet { UserDefaults.standard.set(readsHealth, forKey: "readsHealth") }
    }
    /// New runs from Apple Health bring their route (klift ADR 0078). Off until you turn it on.
    private(set) var readsRoutes = UserDefaults.standard.bool(forKey: "readsRoutes") {
        didSet { UserDefaults.standard.set(readsRoutes, forKey: "readsRoutes") }
    }
    /// Klift reads other workouts from Apple Health too (klift ADR 0070). Nil = never asked: who said yes to runs did not say yes to this.
    private(set) var readsWorkouts = UserDefaults.standard.object(forKey: "readsWorkouts") as? Bool {
        didSet { UserDefaults.standard.set(readsWorkouts, forKey: "readsWorkouts") }
    }
    /// The check-in may use your sleep from Apple Health. It is read when the check-in opens, and never kept or sent.
    private(set) var readsSleep = UserDefaults.standard.bool(forKey: "readsSleep") {
        didSet { UserDefaults.standard.set(readsSleep, forKey: "readsSleep") }
    }
    /// A switch for Apple Health was used on this iPhone, or its card on Today was closed. Until then Today asks.
    private(set) var hasAnsweredHealth = ["healthAnswered", "readsHealth", "readsWorkouts", "readsSleep"].contains(where: UserDefaults.standard.bool) {
        didSet { UserDefaults.standard.set(hasAnsweredHealth, forKey: "healthAnswered") }
    }
    private(set) var isReadingHealth = false
    private(set) var healthNote: String?

    /// What is left of a routine or a repeated session.
    private(set) var plan: Plan? {
        didSet { if plan != oldValue { try? plans.save(plan) } }
    }

    private let store: any TokenStore
    private let account: Account
    let api: API
    private let drafts = KeptFile<LiftDraft>("lift-draft")
    private let plans = KeptFile<Plan>("plan")
    private let copies = LogCopy()
    private var copying: Task<Void, Never>?
    private var refreshing: Task<Void, any Error>?
    /// What `run` is doing now. Sign out stops it.
    private var working: Task<Bool, Never>?
    private let unsentFile = KeptFile<[Unsent]>("unsent")
    private var sending: Task<Void, any Error>?
    private var retrying: Task<Void, Never>?
    private let sheets = KeptFile<SessionSheet>("session-sheet")
    private let refusedFile = KeptFile<[LiftDraft]>("refused-lifts")
    /// The lift that is on its way to the server.
    private var sendingLift: UUID?
    /// The lift the server refused last: when it arrives after all, the problem is over.
    private var refusedLift: UUID?
    /// What arrived while the log was being fetched: that answer may not have it yet.
    private var landed: [Landed] = []
    private var fetching = 0
    /// Waits for you to stop typing in a lift that is saved already.
    private var typing: Task<Void, Never>?
    private var isTidying = false
    private let wodDrafts = KeptFile<WodDraft>("wod-draft")
    private let routineDrafts = KeptFile<RoutineDraft>("routine-draft")
    private let runDrafts = KeptFile<RunDraft>("run-draft")
    private let activityDrafts = KeptFile<ActivityDraft>("activity-draft")
    private let stretchClocks = KeptFile<StretchClock>("stretching")
    private let raceFile = KeptFile<RaceList>("races")
    private let healthFile = KeptFile<HealthChoice>("health-choice")
    private let checkedInFile = KeptFile<CheckedIn>("checked-in")
    private let meFile = KeptFile<Me>("me")
    private let reminderFile = KeptFile<[RaceReminder]>("race-reminders")

    init() {
        let http = LiveHTTP()
        #if DEBUG
        // Kept until you sign out: iOS starts the app without this setting for a button on the lock screen.
        if let given = ProcessInfo.processInfo.environment["KLIFT_LOCAL_SERVER"] { UserDefaults.standard.set(given, forKey: "localServer") }
        let local = UserDefaults.standard.string(forKey: "localServer").flatMap(URL.init(string:))
        let localUser = ProcessInfo.processInfo.environment["KLIFT_LOCAL_USER"]
        #else
        let local: URL? = nil, localUser: String? = nil
        #endif
        store = local == nil ? KeychainTokenStore() : LocalServerStore(user: localUser)
        account = Account(store: store, http: http)
        web = local ?? Self.server
        api = API(base: web, http: http, account: account)
        RestClock.shared.actions = self
        readSignIn() // at once, so a signed-in user never sees the sign-in screen flash by
        #if DEBUG
        // A UI test says which view of a session it wants, or that it wants to be asked (README.md: UI test).
        // After the sign-in is read: someone new clears the phone, and the choice with it
        if let look = ProcessInfo.processInfo.environment["KLIFT_SESSION_LOOK"] {
            if look == "ask" { me.sessionLook = nil } else if let look = SessionLook(rawValue: look) { me.sessionLook = look }
        }
        #endif
    }

    /// The time, or some hours later for a test of a forgotten session.
    private static var clock: Date {
        #if DEBUG
        if let hours = ProcessInfo.processInfo.environment["KLIFT_HOURS_LATER"].flatMap(Double.init) { return .now.addingTimeInterval(hours * 3600) }
        #endif
        return .now
    }

    /// Whenever the app comes to the front.
    func cameToFront() {
        readSignIn()
        now = Self.clock
        tidySheet() // the session may have closed by itself meanwhile
        if log != nil { keepSending() }
        readReminders()
        if isSignedIn == true, !raceReminders.isEmpty { Task { await loadRaces() } }
        Task { await readHealth() }
    }

    /// Again when the app comes to the front, for when it was started while locked.
    func readSignIn() {
        guard isSignedIn == nil else { return }
        do {
            let saved = try store.load()
            // The app was closed between a new sign-in and the clearing that goes with it. No owner yet: an update of the app.
            if let user = saved?.userId, user != owner {
                let health = try? healthFile.load()
                if owner != nil { try clearPhone() }
                restore(health, for: user)
                owner = user
            }
            isSignedIn = saved != nil
            if saved == nil { try? clearWidgets() } // the Keychain outlives an app that was deleted
        } catch let error as KeychainError where error.isLocked {} catch { isSignedIn = false }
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
        await run(needsFresh: false) {
            let attempt = try SignInAttempt(config: try await self.api.signInConfig())
            // Ephemeral: no cookie is left behind, so signing out here really asks for the password next time.
            let callback = try await browser.authenticate(using: attempt.url, callback: .customScheme(SignInAttempt.scheme),
                                                          preferredBrowserSession: .ephemeral, additionalHeaderFields: [:])
            try await self.account.finish(attempt, callback: callback)
            // After a refused refresh token, what was being written waits here for the same person, and for nobody else.
            let user = try self.store.load()?.userId, health = try? self.healthFile.load()
            if user == nil || user != self.owner {
                do { try self.clearPhone() } catch {
                    try? await self.account.signOut()
                    throw error
                }
                self.restore(health, for: user)
            }
            self.owner = user
            self.farewell = nil
            self.isSignedIn = true
        }
    }

    /// Also while something waits for an answer, such as a database that is waking: that stops first, or its answer would
    /// come in after the phone is cleared. Your choice about Apple Health waits for you, unless your data was deleted.
    func signOut(isDeleted: Bool = false) async {
        stopWaiting() // first: who waits for one of these is not stopped by being cancelled itself
        await account.stopRefreshing()
        while let working {
            working.cancel()
            _ = await working.value
        }
        await run(needsFresh: false) {
            let health = isDeleted ? nil : self.owner.map {
                HealthChoice(user: $0, runs: self.readsHealth, sleep: self.readsSleep, isAnswered: self.hasAnsweredHealth, deletedRuns: UserDefaults.standard.stringArray(forKey: "deletedHealthRuns") ?? [], workouts: self.readsWorkouts, routes: self.readsRoutes)
            }
            try self.clearPhone()
            try self.healthFile.save(health)
            try await self.account.signOut()
            self.owner = nil
            UserDefaults.standard.removeObject(forKey: "localServer") // debug builds only
            self.showSignIn()
        }
    }

    /// The same person is back: Apple Health is as they left it. For anyone else it is deleted.
    private func restore(_ health: HealthChoice?, for user: String?) {
        if let mine = health?.for(user) {
            (readsHealth, readsSleep, hasAnsweredHealth) = (mine.runs, mine.sleep, mine.isAnswered)
            readsWorkouts = mine.workouts
            readsRoutes = mine.routes == true
            UserDefaults.standard.set(mine.deletedRuns, forKey: "deletedHealthRuns")
        }
        try? healthFile.save(nil)
    }

    /// Whose work is on this phone. It stays when the sign-in ends by itself, so that only the same person gets the drafts back.
    private var owner: String? {
        get { UserDefaults.standard.string(forKey: "owner") }
        set { UserDefaults.standard.set(newValue, forKey: "owner") }
    }

    /// Everything that belongs to one person. Something new that is kept on the phone goes here too.
    private func clearPhone() throws {
        me = Me() // first: a change of it starts a new copy, which must not come after this
        stopWaiting()
        try drafts.save(nil)
        try sheets.save(nil)
        try refusedFile.save(nil)
        (sheet, refused, landed, flagged, refusedLift) = (nil, [], [], nil, nil)
        try plans.save(nil)
        try wodDrafts.save(nil)
        try routineDrafts.save(nil)
        try runDrafts.save(nil)
        try activityDrafts.save(nil)
        try stretchClocks.save(nil)
        (stretchClock, stretchToSee, measuring, measuresNext) = (nil, nil, nil, nil)
        try unsentFile.save(nil)
        try raceFile.save(nil)
        try reminderFile.save(nil)
        checkedIn = CheckedIn()
        try checkedInFile.save(nil)
        try meFile.save(nil)
        try healthFile.save(nil)
        try copies.clear()
        try clearWidgets()
        (raceReminders, raceList, racesAskedOn) = ([], nil, nil)
        (predictions, predictionsProblem, predictedFrom, ratingRun) = (nil, nil, nil, nil)
        RaceAlerts.shared.clear()
        (unsent, isWaiting, wentOn, plan) = ([], false, [:], nil)
        (draft, wodDraft, routineDraft, runDraft, activityDraft) = (nil, nil, nil, nil, nil)
        wodReading?.cancel()
        (readingWod, unreadableWod) = (nil, nil)
        (readsHealth, readsSleep, hasAnsweredHealth, healthNote) = (false, false, false, nil)
        readsWorkouts = nil
        readsRoutes = false
        for key in ["readsHealth", "readsWorkouts", "readsRoutes", "readsSleep", "healthAnswered", "deletedHealthRuns", "helpCardClosed", "wentOn", "raceCity", "skippedRun", "lastImport", "sawFirstDay", "sawMonth"] { UserDefaults.standard.removeObject(forKey: key) }
        RestClock.shared.stop()
        RestClock.shared.show(nil)
    }

    private func stopWaiting() {
        refreshing?.cancel()
        copying?.cancel()
        retrying?.cancel()
        sending?.cancel()
        (sending, sendingLift) = (nil, nil) // a try that ends late leaves the next one alone
        typing?.cancel()
    }

    private func showSignIn() {
        stopWaiting()
        (log, todayPath, tab, isSignedIn, isCopy, celebration) = (nil, [], .today, false, false, nil)
        (sheet, refused, landed, flagged, refusedLift) = (nil, [], [], nil, nil)
        (calendar, calendarPath, run, runPath) = (CalendarSpot(), [], RunSpot(), [])
        try? copies.clear()
        try? clearWidgets()
        UserDefaults.standard.removeObject(forKey: "lastImport")
        (draft, wodDraft, routineDraft, runDraft, activityDraft) = (nil, nil, nil, nil, nil)
        (stretchClock, stretchToSee, measuring, measuresNext) = (nil, nil, nil, nil)
        (summary, changingPlan, liftingDay, isMakingRoutine, isFirstDay, firstLift) = (nil, nil, nil, false, false, nil)
        (moving, moved, routing, routeNote) = ([:], nil, nil, nil)
    }

    // MARK: The log

    /// Shows the copy on this phone at once, if there is one, and gets the fresh log.
    func load() async {
        if log == nil, let copy = copies.load() { _ = try? open(copy, isCopy: true) }
        if log == nil {
            await run(needsFresh: false) { try await self.refresh() }
        } else if !isBusy {
            do {
                try await refresh()
                problem = nil
            } catch {
                show(error)
            }
        }
        if log != nil {
            queueLifts()
            presentRefused()
            keepSending()
        }
        await readHealth()
    }

    /// The server's log, with what it doesn't have yet. What was waiting when it was asked for may arrive while the answer is on its way.
    private func freshLog() async throws -> Log {
        let waiting = unsent
        fetching += 1
        defer {
            fetching -= 1
            if fetching == 0 { landed = [] }
        }
        let from = landed.count
        var fresh = try await api.log()
        for arrival in landed.dropFirst(from) {
            switch arrival {
            case .saved(let entry, true): fresh.add(entry)
            case .saved(let entry, false): fresh.put(entry)
            case .removed(let id): fresh.removeEntry(id)
            case .session(let session): fresh.put(session)
            case .gone(let id): fresh.removeSession(id)
            }
        }
        // A lift only as it waits now: an older version of it, or one removed since, would come back
        return fresh.with(waiting.filter { old in old.isSession && !unsent.contains { $0.id == old.id } } + unsent)
    }

    /// Everyone who needs the fresh log at the same moment waits for one answer.
    private func refresh() async throws {
        if let refreshing { return try await refreshing.value }
        isRefreshing = true
        let task = Task {
            let fresh = try await self.freshLog()
            try Task.checkCancellation() // signed out meanwhile
            self.isCopy = false // first: the copy on the phone is written when the log changes, but never from a copy
            if self.log == nil { _ = try self.open(fresh, isCopy: false) } else { self.log = fresh }
            if fresh.isFirstDay, !UserDefaults.standard.bool(forKey: "sawFirstDay") { self.isFirstDay = true }
        }
        refreshing = task
        defer { (refreshing, isRefreshing) = (nil, false) }
        try await task.value
    }

    /// The first log after a launch: back to where you were at the gym, the open session and what was being written.
    /// False for a copy that misses that session: showing it would throw the lift away.
    private func open(_ log: Log, isCopy: Bool) throws -> Bool {
        let (wod, routine, run, activity) = (try wodDrafts.load(), try routineDrafts.load(), try runDrafts.load(), try activityDrafts.load())
        let (kept, plan, waiting) = (try drafts.load(), try plans.load(), try unsentFile.load() ?? []) // before anything is shown: a try again reads them too
        let stretch = try stretchClocks.load()
        let (sheet, refused) = (try sheets.load(), try refusedFile.load() ?? [])
        if isCopy, [kept?.sessionId, plan?.sessionId, wod?.sessionId, sheet?.sessionId].compactMap(\.self).contains(where: { log.session($0) == nil }) { return false }
        let log = log.with(waiting)
        (unsent, isWaiting) = (waiting, !waiting.isEmpty)
        // All before the log: it is what the sheet follows, and a copy may not take anything out of it
        (self.isCopy, self.refused, self.sheet) = (isCopy, refused, sheet)
        self.plan = plan.flatMap { log.session($0.sessionId) == nil ? nil : $0 }
        self.log = log
        if let kept {
            if log.session(kept.sessionId) == nil {
                try drafts.save(nil)
            } else {
                todayPath = [.session(kept.sessionId)]
                // An older version logged a lift in a screen of its own: it is part of the list now
                if kept.entryId == nil, var sheet = self.sheet, sheet.sessionId == kept.sessionId {
                    sheet.adopt(kept, in: log)
                    try sheets.save(sheet) // before the draft goes
                    self.sheet = sheet
                    try drafts.save(nil)
                } else {
                    draft = kept
                }
            }
        } else if let open = openSession {
            todayPath = [.session(open.id)]
        }
        showOnLockScreen()
        if draft == nil {
            // one sheet at a time: the others stay kept, and open the next time
            (wodDraft, routineDraft) = (wod, wod == nil ? routine : nil)
            if wod == nil, routine == nil { (runDraft, activityDraft) = (run, run == nil ? activity : nil) }
            if wod == nil, routine == nil, run == nil, activity == nil, openSession == nil, stretchToSee == nil, var stretch {
                stretch.stop() // the app was closed: it waits, paused
                stretchClock = stretch
            }
        }
        return true
    }

    /// Writes the copy a moment after the last change, off the main thread.
    private func keepCopy() {
        copying?.cancel()
        guard let log, !isCopy else { return }
        var seen = wentOn
        for (session, date) in touched { seen[session] = max(seen[session] ?? date, date) }
        copying = Task.detached { [copies, me, seen] in
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { try? copies.save(log) }
            let glance = Glance(log, me: me, now: .now, wentOn: seen)
            guard let store = GlanceStore(), (try? store.load()) != glance, !Task.isCancelled else { return } // the check is last: a sign-out empties it
            try? store.save(glance)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// Nothing of you stays on the Home Screen after signing out.
    private func clearWidgets() throws {
        try GlanceStore()?.save(nil)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// A widget was tapped. It only says which screen to show.
    func open(widget url: URL) {
        guard url.scheme == "klift-widget", log != nil, !isFirstDay else { return }
        switch url.host() {
        case "week": (tab, todayPath) = (.today, [.week(0)])
        case "tomorrow": show(day: calendarDay(.now, addingDays: 1))
        case "race" where log?.showsRuns == true: (tab, runPath, run.part) = (.run, [], .races)
        default: (tab, todayPath) = (.today, openSession.map { [.session($0.id)] } ?? [])
        }
    }

    // MARK: Sessions

    /// The session to continue, if one is under way.
    var openSession: TrainingSession? { log?.latestSessions.first { $0.isOpen(at: now) } }

    /// The open session went quiet: ask if it is over.
    func forgotten(_ session: TrainingSession) -> Forgotten? { log?.forgotten(session, now: now, wentOn: wentOn[session.id], touched: touched[session.id]) }

    /// When a set was last ticked or typed in on this phone, by session.
    var touched: [UUID: Date] { sheet.flatMap { sheet in sheet.touchedAt.map { [sheet.sessionId: $0] } } ?? [:] }

    func goOn(with session: TrainingSession) {
        now = Self.clock
        wentOn = [session.id: now]
    }

    /// The screen of the open session shows: it has the rest itself.
    var isOnSession: Bool { tab == .today && openSession.map { todayPath.last == .session($0.id) } == true }

    /// A session is open, and this is neither its screen nor the first one, which has a card for it.
    var isAwayFromSession: Bool { openSession != nil && !(tab == .today && (todayPath.isEmpty || todayPath.last == openSession.map { .session($0.id) })) }

    func show(_ session: UUID) {
        tab = .today
        todayPath = [.session(session)]
    }

    /// Opens the Calendar on a day.
    func show(day: String) {
        calendar = CalendarSpot(month: TrainingMonth.offset(of: day, now: .now), day: day)
        calendarPath = []
        tab = .calendar
    }

    /// Starts a session now, or adds one for an earlier day. A plan lists what to do in it.
    /// True when the session is there.
    @discardableResult
    func startSession(title: String, on day: String? = nil, plan items: [PlanItem] = []) async -> Bool {
        await run {
            let session = try await self.make(title, on: day)
            if !items.isEmpty { self.plan = Plan(sessionId: session.id, items: items) }
            self.log?.put(session)
            // Again, with the plan: the look for a session that was not confirmed may have made it without
            if let log = self.log, self.sheet?.sessionId == session.id { self.sheet = SessionSheet(session, items: items, in: log, unsent: self.unsent) }
            self.show(session.id)
        }
    }

    private func make(_ title: String, on day: String?) async throws -> TrainingSession {
        let known = Set(log?.sessions.map(\.id) ?? [])
        let made: TrainingSession
        do {
            made = try await api.startSession(title: title, on: day)
        } catch KliftError.notConfirmed {
            // It may have been made all the same: look before anyone makes a second one.
            let fresh = try await freshLog()
            log = fresh
            guard let found = fresh.latestSessions.first(where: { !known.contains($0.id) }) else { throw KliftError.notConfirmed }
            made = found
        }
        // A log that is on its way was asked for before this one was there: without it, its lifts would be thrown away
        if fetching > 0 { landed.append(.session(made)) }
        return made
    }

    // MARK: The first day (klift ADR 0067)

    /// Asked once, and only with the fresh log: a copy could be of before you logged something.
    private(set) var isFirstDay = false
    private var firstLift: LiftDraft?

    func leaveFirstDay() {
        UserDefaults.standard.set(true, forKey: "sawFirstDay")
        (isFirstDay, firstLift, problem) = (false, nil, nil)
    }

    /// Saves the answers. After a failure it goes on where it was: what arrived is not sent again.
    func finishFirstDay(level: HelpLevel?, set: FirstSet?) async {
        let isDone = await run {
            if let level, self.log?.profile == nil {
                let saved = try await self.api.save(TrainingProfile(level: level))
                self.log?.profile = saved
            }
            guard let set else { return }
            if self.firstLift == nil {
                let session = try await self.make("", on: set.day)
                self.log?.put(session)
                self.firstLift = set.lift(in: session.id)
            }
            guard let lift = self.firstLift, let log = self.log else { return }
            let entry = try await self.api.save(lift, in: log) { marked in await MainActor.run { self.firstLift = marked } }
            self.log?.add(entry)
        }
        if isDone { leaveFirstDay() }
    }

    func repeatSession(_ session: TrainingSession) async {
        guard let log else { return }
        await startSession(title: session.title, plan: log.planToRepeat(session.id))
    }

    @discardableResult
    func start(_ routine: Routine) async -> Bool {
        guard let log else { return false }
        return await startSession(title: routine.name, plan: log.plan(of: routine))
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

    /// Done at once on this phone, and sent when the server answers (klift ADR 0042). False when a lift has to be put right first.
    @discardableResult
    func finish(_ session: TrainingSession, at end: Date = .now) -> Bool {
        if let sheet, sheet.sessionId == session.id {
            if let lift = sheet.firstProblem, let message = lift.draft.problem {
                (flagged, problem) = (lift.id, "\(lift.draft.exercise?.shownName ?? String(localized: "A lift")): \(message)")
                show(session.id)
                return false
            }
            queueLifts(all: true) // before the end: they arrive first
            self.sheet = nil
        }
        change(Unsent(finishing: session, at: end))
        summary = log.flatMap { SessionSummary(session.id, in: $0) }
        return true
    }

    func delete(_ session: TrainingSession) {
        guard let log else { return }
        if draft?.sessionId == session.id { draft = nil }
        refused.removeAll { $0.sessionId == session.id }
        // Its lifts go with it. A new one that is on its way, or may have arrived, is looked for and removed first
        var queue = unsent
        for item in unsent {
            guard let lift = item.draft, lift.sessionId == session.id else { continue }
            if lift.entryId == nil { queue.remove(lift, isSending: sendingLift == item.id) } else { queue.removeAll { $0.id == item.id && !$0.isSession } }
        }
        unsent = queue
        if sheet?.sessionId == session.id { sheet = nil }
        change(Unsent(deleting: session, in: log))
        if plan?.sessionId == session.id { plan = nil }
    }

    private func change(_ item: Unsent) {
        problem = nil
        unsent = unsent.filter { $0.id != item.id } + [item] // a delete takes the place of a finish
        log = log?.with([item])
        keepSending()
    }

    @discardableResult
    func update(_ session: UUID, _ body: API.SessionBody) async -> Bool {
        await run {
            let saved = try await self.api.update(session, body)
            self.log?.put(saved)
            if let fresh = try? await self.freshLog() { self.log = fresh } // a new date moves its lifts, and with them the records
        }
    }

    /// Tries until everything has arrived, less and less often.
    private func keepSending() {
        retrying?.cancel()
        guard !unsent.isEmpty else { return }
        retrying = Task {
            let time = ExtraTime()
            defer { time.end() }
            let saying = Task { // most are sent within a moment: no note for those
                try await Task.sleep(for: .seconds(1.5))
                self.isWaiting = !self.unsent.isEmpty
            }
            defer { saying.cancel() }
            var pause = 5.0
            while !Task.isCancelled {
                if !isBusy {
                    do { try await send() } catch KliftError.notSignedIn { return show(KliftError.notSignedIn) } catch {}
                    if unsent.isEmpty { return }
                }
                try? await Task.sleep(for: .seconds(pause))
                pause = min(pause * 2, 300)
            }
        }
    }

    /// One try. Everyone who asks at the same moment waits for the same one.
    private func send() async throws {
        if let sending { return try await sending.value }
        let task = Task {
            defer { if !Task.isCancelled { self.sending = nil } }
            while !Task.isCancelled, let first = self.unsent.first {
                // A lift needs the fresh log: it says what was there before the first try
                if !first.isSession, self.isCopy || self.refreshing != nil { try await self.refresh() }
                try Task.checkCancellation()
                guard let item = self.unsent.first else { break }
                self.sendingLift = item.isSession ? nil : item.id
                defer { if !Task.isCancelled { self.sendingLift = nil } }
                do {
                    let answer = try await self.api.send(item, in: self.log) { marked in
                        try await MainActor.run {
                            try Task.checkCancellation()
                            self.unsent.mark(marked)
                            try self.unsentFile.save(self.unsent) // before the try
                        }
                    }
                    try Task.checkCancellation() // signed out meanwhile
                    await self.took(answer, of: item)
                } catch let error as KliftError where error.isFinal && !Task.isCancelled {
                    await self.gaveUp(item, error)
                } catch let error as DraftProblem where !Task.isCancelled {
                    await self.gaveUp(item, error)
                }
            }
        }
        sending = task
        try await task.value
    }

    private func took(_ answer: Unsent.Answer, of item: Unsent) async {
        switch answer {
        case .finished(let session):
            arrived(item)
            if fetching > 0 { landed.append(.session(session)) }
            if !unsent.contains(where: { $0.id == item.id }) { log?.put(session) } // else: deleted meanwhile
        case .gone:
            arrived(item)
            if fetching > 0 { landed.append(.gone(item.id)) }
            log?.removeSession(item.id)
            if item.isDelete { await lookAgain() } // a best can go down
        case .kept:
            arrived(item)
            await lookAgain()
            problem = String(localized: "\(item.name) is not deleted: another device logged something in it. Look at it first.")
        case .lift(let entry):
            await took(entry, of: item)
        case .removed(let entry):
            unsent.removeAll { $0.id == item.id && !$0.isSession && $0.draft == nil }
            if unsent.isEmpty { isWaiting = false }
            guard let entry else { return }
            if fetching > 0 { landed.append(.removed(entry)) }
            log?.removeEntry(entry)
            await lookAgain()
        }
    }

    /// The server has a lift. The sheet first: should the app close in between, the lift that still waits is found, not sent twice.
    private func took(_ entry: Entry, of item: Unsent) async {
        guard let sent = item.draft else { return }
        let isNew = sent.entryId == nil
        sheet?.saved(item.id, as: entry)
        if draft?.liftId == item.id { draft?.saved(as: entry) }
        let arrival = unsent.arrived(item, as: entry)
        if unsent.isEmpty { isWaiting = false }
        if refusedLift == item.id { (refusedLift, problem) = (nil, nil) }
        // In one change of the log: in between, the sheet would miss the lift
        if var next = log {
            next.removeEntry(item.id) // as it showed while it waited
            if arrival == .removed {
                next.removeEntry(entry.id)
            } else {
                if isNew { next.add(entry) } else { next.put(entry) }
                if fetching > 0 { landed.append(.saved(entry, isNew: isNew)) }
                next = next.with(unsent.filter { !$0.isSession })
            }
            log = next
        }
        if !isNew { await refreshBests([sent.exerciseBefore, entry.exercise.id]) }
    }

    /// The server said no, for good.
    private func gaveUp(_ item: Unsent, _ error: any Error) async {
        if item.isSession {
            arrived(item)
            await lookAgain()
            problem = item.isDelete ? String(localized: "\(item.name) is not deleted: \(error.localizedDescription)") : String(localized: "\(item.name) is not finished: \(error.localizedDescription)")
        } else if var lift = item.draft {
            guard unsent.refused(item) else { return } // changed meanwhile: that is tried
            if unsent.isEmpty { isWaiting = false }
            if lift.entryId == nil { log?.removeEntry(item.id) }
            // With its session still open it is in the list. Else it opens in the editor
            if sheet?.sessionId != lift.sessionId {
                if error as? KliftError == .server(404) { lift.asNew() }
                refused.append(lift)
            }
            await lookAgain()
            (refusedLift, problem) = (item.id, String(localized: "\(item.name) is not saved: \(error.localizedDescription)"))
            presentRefused()
        } else {
            unsent.removeAll { $0 == item }
            await lookAgain()
            problem = String(localized: "\(item.name) is not removed: \(error.localizedDescription)")
        }
    }

    /// Asks for the log once more. An answer that is on its way was asked for before this change: that one goes first, and doesn't count.
    private func lookAgain() async {
        _ = try? await refreshing?.value
        if let fresh = try? await freshLog() { (isCopy, log) = (false, fresh) }
    }

    private func arrived(_ item: Unsent) {
        unsent.removeAll { $0 == item }
        if unsent.isEmpty { isWaiting = false }
    }

    // MARK: Body

    @discardableResult
    func weighIn(_ kg: Double, on day: String) async -> Bool {
        await run {
            let saved = try await self.api.weighIn(kg, on: day)
            self.log?.put(saved)
        }
    }

    func deleteWeighIn(_ day: String) async {
        await run {
            try await self.api.deleteWeighIn(day)
            self.log?.removeWeighIn(day)
        }
    }

    func setBodyType(_ type: String) async {
        await run {
            let saved = try await self.api.setBodyType(type)
            self.log?.settings = saved
        }
    }

    // MARK: The open session (klift ADR 0069)

    /// The sheet follows the log: a new one for the open session, and one that is over is sent off.
    private func tidySheet() {
        guard !isTidying, let log else { return }
        isTidying = true
        defer { isTidying = false }
        // Nothing is taken away on the word of the copy on this phone
        if var next = sheet, !isCopy {
            if log.session(next.sessionId) == nil {
                sheet = nil
            } else if next.sessionId != openSession?.id {
                closeSheet()
            } else {
                next.match(log, unsent: unsent)
                sheet = next
            }
        }
        if sheet == nil, let session = openSession {
            sheet = SessionSheet(session, items: plan?.sessionId == session.id ? plan?.items ?? [] : [], in: self.log ?? log, unsent: unsent)
        }
    }

    /// Its session ended by itself or on another device: everything that was done is sent.
    private func closeSheet() {
        guard let closing = sheet, let log else { return }
        var queue = unsent
        for lift in closing.toSend(all: true, queued: Set(queue.map(\.id))) { queue.queue(lift.draft, savedAt: Self.clock) }
        refused += closing.lifts.filter { $0.draft.problem != nil }.map(\.draft)
        let isMore = queue != unsent
        unsent = queue // kept before the sheet goes
        sheet = nil
        if isMore {
            self.log = log.with(queue.filter { !$0.isSession })
            keepSending()
        }
        presentRefused()
    }

    /// Puts the lifts that are ready in the queue. Nothing waits for the server.
    func queueLifts(all: Bool = false) {
        guard let sheet, var next = log, next.session(sheet.sessionId) != nil else { return }
        var queue = unsent
        let queued = Set(queue.filter { !$0.isSession }.map(\.id))
        for lift in sheet.toSend(all: all, queued: queued) { queue.queue(lift.draft, savedAt: Self.clock) }
        // Every tick taken away before it arrived: it doesn't go
        for lift in sheet.lifts where queued.contains(lift.id) && lift.draft.entryId == nil && !lift.draft.needsSending && lift.draft.problem == nil {
            queue.remove(lift.draft, isSending: sendingLift == lift.id)
            next.removeEntry(lift.id)
        }
        guard queue != unsent else { return }
        unsent = queue
        log = next.with(queue.filter { !$0.isSession })
        keepSending()
    }

    /// A lift that is saved already, or on its way, is sent again a moment after the last change.
    private func queueSoon(_ lift: UUID) {
        guard sheet?.lift(lift)?.draft.entryId != nil || unsent.contains(where: { $0.id == lift }) else { return }
        typing?.cancel()
        typing = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { queueLifts() }
        }
    }

    /// The app leaves the screen: it may not come back.
    func leftScreen() {
        typing?.cancel()
        queueLifts()
    }

    /// Typing and the other changes to one lift of the list.
    func edit(_ lift: UUID, _ change: (inout LiftDraft) -> Void) {
        sheet?.edit(lift, now: Self.clock, change)
        fixed(lift)
        queueSoon(lift)
    }

    private func fixed(_ lift: UUID) {
        if flagged == lift, sheet?.lift(lift)?.draft.problem == nil { (flagged, problem) = (nil, nil) }
    }

    /// Ticks a set, or takes the tick away. A tick starts the rest (klift ADR 0019).
    func toggleDone(_ set: DraftSet, number: Int, of lift: UUID) {
        guard let exercise = sheet?.lift(lift)?.draft.exercise else { return }
        let seconds = rest(of: exercise)
        sheet?.toggleDone(set.id, of: lift, in: log, now: Self.clock)
        if !set.isDone { startRest(after: set, number: number, of: exercise, seconds: seconds) }
        fixed(lift)
        queueLifts()
    }

    func addSet(to lift: UUID) {
        sheet?.addSet(to: lift, now: Self.clock)
        queueSoon(lift)
    }

    @discardableResult
    func addLift(_ exercise: Exercise) -> UUID? {
        guard let log else { return nil }
        return sheet?.add(exercise, in: log)
    }

    func change(_ exercise: Exercise, of lift: UUID) {
        guard let log else { return }
        sheet?.change(exercise, of: lift, in: log)
        queueSoon(lift)
    }

    func removeLift(_ lift: UUID) {
        guard var next = sheet, let gone = next.lift(lift) else { return }
        next.remove(lift)
        var queue = unsent
        queue.remove(gone.draft, isSending: sendingLift == lift)
        unsent = queue
        sheet = next
        // Or a sheet made again from the plan would bring it back
        if let step = steps(of: next.sessionId).first(where: { if case .lift(gone.draft.exercise?.id, _) = $0.item { true } else { false } }), gone.draft.entryId == nil { skip(step) }
        if var log {
            log.removeEntry(lift)
            if let entry = gone.draft.entryId { log.removeEntry(entry) }
            self.log = log
        }
        flagged = flagged == lift ? nil : flagged
        keepSending()
    }

    // MARK: Rest

    private func rest(of exercise: Exercise) -> Int {
        // Without the log, as when the lock screen started the app, the time from before still holds.
        log.map { $0.settings.exerciseRest[exercise.id] ?? $0.settings.restS } ?? RestClock.shared.lift?.rest ?? 120
    }

    private func startRest(after set: DraftSet, number: Int, of exercise: Exercise, seconds: Int) {
        RestClock.shared.start(set.isWarmup ? Settings.warmupRest : seconds, "\(set.isWarmup ? String(localized: "rest.warmup", defaultValue: "Warm-up") : String(localized: "Set \(number)")) · \(exercise.shownName)")
    }

    private func status(of sheet: SessionSheet?, problem: String? = nil) -> LiftStatus? {
        // Not for a session that went quiet: the app asks about that one first
        if let session = sheet.flatMap({ log?.session($0.sessionId) }), forgotten(session) != nil { return nil }
        var status = sheet?.status { rest(of: $0) }
        status?.problem = problem
        return status
    }

    private func showOnLockScreen() { RestClock.shared.show(status(of: sheet)) }

    // MARK: From the lock screen

    /// Changes the open session. A button on the lock screen can start the app without loading the log:
    /// then the change goes to the kept copy, which opens later.
    private func changeSheet(_ edit: (inout SessionSheet) -> Void) {
        if var open = sheet {
            edit(&open)
            sheet = open
        } else if log == nil, var kept = try? sheets.load() {
            edit(&kept)
            try? sheets.save(kept)
            RestClock.shared.show(status(of: kept))
        }
    }

    func doneNextSet() {
        var done: (set: DraftSet, number: Int, exercise: Exercise, seconds: Int)?
        changeSheet { sheet in
            guard let current = sheet.current, let exercise = current.lift.draft.exercise else { return }
            done = (current.set, current.number, exercise, rest(of: exercise))
            sheet.toggleDone(current.set.id, of: current.lift.id, in: log, now: Self.clock)
        }
        if let done { startRest(after: done.set, number: done.number, of: done.exercise, seconds: done.seconds) }
        queueLifts() // nothing without the log: it goes when the app opens
    }

    func nudgeNextSet(by kg: Double) {
        let bar = UserDefaults.standard.object(forKey: "bar") as? Double ?? 20
        changeSheet { sheet in
            if let current = sheet.current { sheet.edit(current.lift.id, now: Self.clock) { $0.nudge(current.set.id, by: kg, bar: bar) } }
        }
    }

    /// From an activity of an older version, which had a Save button.
    func saveFromLockScreen() async {
        readSignIn()
        if log == nil { await load() }
        queueLifts(all: true)
        try? await send()
        if let problem = sheet?.firstProblem?.draft.problem ?? problem { RestClock.shared.show(status(of: sheet, problem: problem)) }
    }

    func setDefaultRest(_ seconds: Int) async {
        await run {
            let saved = try await self.api.setDefaultRest(seconds)
            self.log?.settings = saved
        }
    }

    func setRest(_ seconds: Int?, of exercise: Int) async {
        await run {
            try await self.api.setRest(seconds, of: exercise)
            self.log?.settings.setRest(seconds, of: exercise)
            self.showOnLockScreen()
        }
    }

    /// Records over the whole log. The copy on the phone stops at the last 2,000 lifts.
    func records(_ exercise: Int) async throws -> ExerciseRecords { try await api.records(exercise) }

    // MARK: The lift in the editor

    /// A lift of a session that is over, to change it. One that still waits opens as it waits.
    func open(_ entry: Entry) {
        guard let session = entry.sessionId else { return }
        problem = nil
        draft = unsent.first { $0.draft != nil && ($0.id == entry.id || $0.draft?.entryId == entry.id) }?.draft ?? LiftDraft(editing: entry, in: session)
    }

    /// A new lift in a session that is over.
    func addPastLift(to session: UUID) {
        problem = nil
        draft = LiftDraft(sessionId: session)
    }

    /// The next refused one, once the editor is free.
    func presentRefused() {
        guard draft == nil, !isCopy, let log else { return }
        var waiting = refused.filter { log.session($0.sessionId) != nil }
        if !waiting.isEmpty { draft = waiting.removeFirst() }
        refused = waiting
    }

    /// Would Cancel lose anything?
    var isDraftChanged: Bool {
        guard let draft else { return false }
        if draft.entryId == nil, let waiting = unsent.first(where: { $0.id == draft.liftId })?.draft {
            return (draft.sets, draft.notes, draft.exercise) != (waiting.sets, waiting.notes, waiting.exercise)
        }
        return draft.isDirty
    }

    func pick(_ exercise: Exercise) {
        guard let log, var draft, let session = log.session(draft.sessionId) else { return }
        log.pick(exercise, in: &draft, on: session.performedOn)
        self.draft = draft
    }

    /// The tick of a set in the editor.
    func toggleDone(_ set: DraftSet, number: Int) {
        draft?.toggleDone(set.id)
        if !set.isDone, let exercise = draft?.exercise { startRest(after: set, number: number, of: exercise, seconds: rest(of: exercise)) }
    }

    /// Done at once on this phone, and sent when the server answers.
    func saveLift() {
        guard var lift = draft, let log else { return }
        do { try lift.check() } catch { return show(error) }
        problem = nil
        if lift.entryId != nil, !lift.needsSending { return draft = nil }
        let isNew = lift.entryId == nil && lift.liftId == nil
        let id = lift.liftId ?? lift.entryId ?? UUID()
        lift.liftId = id
        var queue = unsent
        queue.queue(lift, savedAt: Self.clock)
        let next = log.with(queue.filter { !$0.isSession })
        if isNew, let entry = next.entries.first(where: { $0.id == id }) { celebration = Celebration(entry, before: log.bests[entry.exercise.id]) }
        unsent = queue
        self.log = next
        draft = nil
        keepSending()
    }

    func deleteLift() {
        guard let lift = draft, lift.entryId != nil || lift.liftId != nil else { return }
        var queue = unsent
        queue.remove(lift, isSending: sendingLift != nil && sendingLift == lift.liftId)
        unsent = queue
        if var log {
            if let id = lift.liftId { log.removeEntry(id) }
            if let id = lift.entryId { log.removeEntry(id) }
            self.log = log
        }
        draft = nil
        keepSending()
    }

    // MARK: WODs, routines and your own exercises

    /// The movements in a workout, or nil when the model could not. The same text is never read twice at once: the editor and
    /// Save share the reading.
    private func moves(in text: String) async -> [WodMove]? {
        if text != readingWod {
            wodReading?.cancel()
            readingWod = text
            wodReading = Task {
                let moves = try? await WodReader.read(text)
                if Task.isCancelled { return nil }
                (readingWod, unreadableWod) = (nil, moves == nil ? text : nil)
                return moves
            }
        }
        return await wodReading?.value
    }

    /// Reads the text of the class WOD being written, for its muscles (klift ADR 0059). Nothing is sent but the muscles.
    func readWod() async {
        guard let draft = wodDraft, draft.needsReading, WodReader.isAvailable else { return }
        let text = draft.text.trimmed
        guard let moves = await moves(in: text), let log else { return }
        wodDraft?.put(log.reading(of: moves, in: text))
    }

    /// Reads what is not read yet, but never holds up a save for more than 8 seconds. A failure saves without muscles.
    private func readWodBeforeSaving() async {
        let (done, finish) = AsyncStream.makeStream(of: Void.self)
        Task { await readWod(); finish.yield() }
        let limit = Task { try? await Task.sleep(for: .seconds(8)); finish.yield() }
        for await _ in done { break }
        limit.cancel()
        // too late from here: what is sent stays as it is
        wodReading?.cancel()
        readingWod = nil
    }

    /// For a WOD of your own that has no muscles. False when no movement was found in its text.
    func readMuscles(of wod: Wod) async -> Bool {
        guard let moves = await moves(in: wod.description.trimmed), let log else { return false }
        let muscles = log.reading(of: moves, in: wod.description).muscles
        if muscles.isEmpty { return false }
        await setMuscles(muscles, of: wod) // says what went wrong itself
        return true
    }

    func saveWod() async {
        await run {
            try self.wodDraft?.check()
            await self.readWodBeforeSaving()
            guard let draft = self.wodDraft, let log = self.log else { return }
            let saved = try await self.api.save(draft, in: log) { marked in
                try await MainActor.run {
                    try self.wodDrafts.save(marked)
                    self.wodDraft = marked
                }
            }
            if let wod = saved.wod { self.log?.put(wod) }
            if draft.resultId == nil, let id = saved.result.wodId {
                self.celebration = Celebration(saved.result, beating: self.log?.bestResults(of: id).first { $0.scale == saved.result.scale })
            }
            self.log?.put(saved.result)
            self.wodDraft = nil
            // Without a session the server chose or made one
            if let id = saved.result.sessionId, self.log?.session(id) == nil, let fresh = try? await self.freshLog() { self.log = fresh }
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

    /// Gives the saved routine, or nil when it didn't work.
    @discardableResult
    func saveRoutine() async -> Routine? {
        var saved: Routine?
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
            saved = routine
        }
        return saved
    }

    /// Saves a routine without opening the editor. `keep` gets the draft with a mark, so that trying again doesn't make a second one.
    func save(_ draft: RoutineDraft, keep: @escaping @MainActor (RoutineDraft) -> Void) async -> Routine? {
        var saved: Routine?
        await run {
            guard let log = self.log else { return }
            let routine = try await self.api.save(draft, in: log) { marked in await MainActor.run { keep(marked) } }
            self.log?.put(routine)
            saved = routine
        }
        return saved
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

    func setMuscles(_ choice: WorkedMuscles, of exercise: Exercise) async -> Bool {
        await run {
            let saved = try await self.api.setMuscles(choice, of: exercise)
            self.log?.put(saved)
        }
    }

    @discardableResult
    func setMuscles(_ choice: WorkedMuscles, of wod: Wod) async -> Bool {
        await run {
            let saved = try await self.api.setMuscles(choice, of: wod)
            self.log?.put(saved)
        }
    }

    // MARK: Runs and the schedule (klift ADR 0033)

    func saveRun() async {
        await run {
            guard let log = self.log else { return }
            await self.bringRoute()
            let lostRoute = self.awaitsRoute
            guard let draft = self.runDraft else { return }
            let saved = try await self.api.save(draft, in: log) { marked in
                try await MainActor.run {
                    try self.runDrafts.save(marked)
                    self.runDraft = marked
                }
            }
            self.log?.put(saved)
            self.runDraft = nil
            if lostRoute { self.routeNote = String(localized: "The run is saved, but the route of the plan didn't come along.") }
            // The run is saved by now. If this fails, a run on the planned day still counts as doing it.
            if let id = draft.plannedId, var plan = self.log?.planned.first(where: { $0.id == id })?.body {
                plan.status = "done"
                if let done = try? await self.api.save(plan, id: id, in: log) { self.log?.put(done) }
            }
        }
    }

    func deleteRun() async {
        await run {
            guard let id = self.runDraft?.runId else { return }
            try await self.api.deleteRun(id)
            if let known = self.log?.run(id)?.externalId { self.keepAway(known) }
            self.log?.removeRun(id)
            self.runDraft = nil
        }
    }

    /// How hard a run was and how you felt.
    func rate(_ run: Run, rpe: Int?, feel: RunFeel?) async -> Bool {
        await self.run { // the newest version of it: it can be changed since the question came up
            let saved = try await self.api.rate(self.log?.run(run.id) ?? run, rpe: rpe, feel: feel)
            self.log?.put(saved)
        }
    }

    /// What the predictions depend on. Another day counts too: runs of more than six weeks ago drop out.
    struct PredictionBasis: Equatable { let runs: [Run]; let profile: TrainingProfile?; let day: String }
    var predictionBasis: PredictionBasis? {
        guard let log, !isCopy else { return nil }
        return PredictionBasis(runs: log.runs, profile: log.profile, day: calendarDay(now))
    }
    private var predictedFrom: PredictionBasis?

    /// Asks again only when something changed.
    func loadPredictions() async {
        guard let basis = predictionBasis, basis != predictedFrom else { return }
        predictionsProblem = nil
        do {
            let fresh = try await api.predictions(on: basis.day)
            guard predictionBasis == basis else { return } // signed out or changed meanwhile: that asks again by itself
            (predictions, predictedFrom) = (fresh, basis)
        } catch is CancellationError {
        } catch KliftError.notSignedIn {
            show(KliftError.notSignedIn)
        } catch {
            predictionsProblem = error.localizedDescription
        }
    }

    /// The list on this phone at once, and a new one when it is from another day. Without a connection the old one is as good.
    func loadRaces() async {
        if raceList == nil { raceList = try? raceFile.load() }
        guard raceList == nil || racesAskedOn != calendarDay(.now) else { return }
        racesProblem = nil
        do {
            guard let fresh = try await api.races() else { return racesProblem = String(localized: "This server has no race calendar yet.") }
            use(fresh)
        } catch is CancellationError {
        } catch KliftError.notSignedIn {
            show(KliftError.notSignedIn)
        } catch {
            if raceList == nil { racesProblem = error.localizedDescription }
        }
    }
    private var racesAskedOn: String?

    private func use(_ fresh: RaceList) {
        (raceList, racesAskedOn) = (fresh, calendarDay(.now))
        try? raceFile.save(fresh)
        readReminders()
        raceReminders = raceReminders.updated(with: fresh, now: now)
        setAlerts()
    }

    // MARK: Before entries close (klift ADR 0054)

    private func readReminders() {
        guard !hasReadReminders, let kept = try? reminderFile.load() ?? [] else { return }
        raceReminders = kept
        hasReadReminders = true
    }

    private func setAlerts(mayAsk: Bool = false) {
        guard hasReadReminders else { return }
        RaceAlerts.shared.sync(raceReminders.alerts(now: now, checkedOn: raceList?.checkedOn ?? calendarDay(now)), mayAsk: mayAsk)
    }

    func remind(of race: CityRace) {
        readReminders()
        raceReminders = raceReminders.filter { $0.id != race.id } + [RaceReminder(race)]
        setAlerts(mayAsk: true)
    }

    /// Also when you close the banner on Today: you know now.
    func forget(_ race: CityRace) {
        raceReminders.removeAll { $0.id == race.id }
        setAlerts()
    }

    /// iOS woke the app for a moment. It says nothing when this fails, such as with a locked iPhone: the tokens can't be read then.
    func checkRacesInBackground() async {
        readReminders()
        guard !raceReminders.isEmpty else { return }
        RaceAlerts.askForCheck()
        now = Self.clock
        guard let fresh = try? await api.races() else { return }
        use(fresh)
        await RaceAlerts.shared.settle()
    }

    /// Opens a race in the calendar of its city.
    func show(_ race: CityRace) {
        UserDefaults.standard.set(race.city, forKey: "raceCity")
        run = RunSpot(part: .races, month: TrainingMonth.offset(of: race.heldOn, now: .now), day: race.heldOn)
        runPath = []
        tab = .run
    }

    /// From its notification.
    func openRace(_ id: String) {
        RaceAlerts.shared.opened = nil
        guard log?.showsRuns == true, let race = raceReminders.first(where: { $0.id == id })?.race else { return }
        show(race)
    }

    /// Into your plan. It takes the place of the race Klift planned for that day.
    func plan(_ race: CityRace, _ metres: Int) async {
        guard let log else { return }
        let (plan, id) = log.plan(for: race, metres)
        await save(plan, id: id)
    }

    func plan(_ race: SeriesRace, on day: String) async {
        guard let log else { return }
        let (plan, id) = log.plan(for: race, on: day, country: race.countryName)
        await save(plan, id: id)
    }

    /// This run was that race of the lists, or none of them.
    @discardableResult
    func set(_ run: Run, as race: SeriesRace?) async -> Bool {
        var draft = RunDraft(editing: run)
        draft.raceKey = race?.key ?? ""
        return await self.run {
            guard let log = self.log else { return }
            let saved = try await self.api.save(draft, in: log) { _ in }
            self.log?.put(saved)
        }
    }

    /// After accepting a run plan: back to where it was opened from. Today shows the week.
    func leaveRunPlan() {
        switch tab {
        case .run: runPath = []
        case .calendar: calendarPath = []
        default: todayPath = [.week(0)]
        }
    }

    // MARK: Other activities (klift ADR 0046)

    func saveActivity() async {
        await run {
            guard let draft = self.activityDraft else { return }
            let saved = try await self.api.save(draft)
            self.log?.put(saved)
            self.activityDraft = nil
        }
    }

    func deleteActivity() async {
        await run {
            guard let id = self.activityDraft?.id else { return }
            try await self.api.deleteActivity(id)
            self.keepAway(id.uuidString) // also with the switch off: it may be turned on again
            self.log?.removeActivity(id)
            self.activityDraft = nil
        }
    }

    // MARK: Stretching (klift ADR 0068)

    /// Shows the session as a list first. One that was left with something done in it opens again instead, paused: it is never thrown away by starting
    /// another.
    func startStretching(_ session: StretchSession) {
        problem = nil
        if var kept = stretchClock ?? (try? stretchClocks.load()), kept.held(at: .now) > 0 {
            kept.stop()
            stretchClock = kept
        } else {
            stretchToSee = session
        }
    }

    /// Start on that list.
    func beginStretching() {
        guard let session = stretchToSee else { return }
        stretchClock = StretchClock(session, now: .now) // before the list goes, so the cover stays
        stretchToSee = nil
    }

    /// When saving fails the clock stays and the problem shows, so nothing is lost.
    func finishStretching(feel: StretchFeel?) async {
        await run {
            guard let clock = self.stretchClock else { return }
            let saved = try await self.api.save(clock, feel: feel, now: .now)
            self.log?.put(saved)
            if let goal = clock.session.goal, let progress = self.log.flatMap({ StretchProgress($0, now: .now) }), progress.goal == goal, progress.wantsCheck { self.measuresNext = goal }
            self.stretchClock = nil
        }
    }

    func measureNext() { (measuring, measuresNext) = (measuresNext, nil) }

    func saveStretchPlan(_ plan: StretchPlan) async -> Bool {
        await run {
            let saved = try await self.api.save(plan)
            self.log?.put(saved)
        }
    }

    func deleteStretchPlan() async -> Bool {
        await run {
            try await self.api.deleteStretchPlan()
            self.log?.removeStretchPlan()
        }
    }

    func saveCheck(_ check: StretchCheck) async -> Bool {
        await run {
            let saved = try await self.api.save(check)
            self.log?.put(saved)
        }
    }

    func deleteCheck(_ check: StretchCheck) async -> Bool {
        await run {
            try await self.api.deleteCheck(check)
            self.log?.removeCheck(check)
        }
    }

    func save(_ profile: TrainingProfile) async -> Bool {
        await run {
            let saved = try await self.api.save(profile)
            self.log?.profile = saved
            UserDefaults.standard.removeObject(forKey: "hasNotAskedAboutRuns")
        }
    }

    func proposal(from day: String) async -> (plan: [PlannedBody], goal: GoalCheck?)? {
        var answer: ([PlannedBody], GoalCheck?)?
        await run { answer = (try await self.api.proposal(from: day), try await self.api.goalCheck(from: day)) }
        return answer
    }

    func accept(_ plan: [PlannedBody], from day: String) async -> Bool {
        await run {
            let saved = try await self.api.accept(plan, from: day)
            self.log?.accept(saved, from: day)
        }
    }

    @discardableResult
    func save(_ plan: PlannedBody, id: UUID? = nil) async -> Bool {
        await run {
            guard let log = self.log else { return }
            let isNew = id.map { id in log.toDo(on: plan.weeklyOn ?? plan.plannedOn).contains { $0.id == id && $0.isWeekly } } ?? true // a day of the weekly plan has no row yet
            let saved = try await self.api.save(plan, id: isNew ? nil : id, in: log)
            self.log?.put(saved)
        }
    }

    /// Today's run after the check-in, and the runs that follow it (klift ADR 0077), today's first. One by one, so that nothing else of the plan is touched. When one
    /// doesn't get through, the same call sends only what is left.
    func save(_ plans: [(id: UUID, body: PlannedBody)]) async -> Bool {
        await run {
            for plan in plans {
                guard let log = self.log, let now = log.planned.first(where: { $0.id == plan.id }), now.body != plan.body else { continue } // there already, or deleted
                let saved = try await self.api.save(plan.body, id: plan.id, in: log)
                self.log?.put(saved)
            }
        }
    }

    /// The gym days that repeat every week (klift ADR 0056).
    @discardableResult
    func saveGymWeek(_ week: GymWeekBody) async -> Bool {
        let isFirst = log?.profile == nil
        return await run {
            let saved = try await self.api.save(week)
            self.log?.put(saved)
            if isFirst { UserDefaults.standard.set(true, forKey: "hasNotAskedAboutRuns") } // the server had to answer the first question: Today still asks it
        }
    }

    /// The routines Klift made for the week. Their ids are made already, so trying again never makes a second one.
    func accept(_ week: GymWeekPlan) async -> Bool {
        guard let log else { return false }
        do { return await saveGymWeek(try GymWeekBody(week, in: log, from: calendarDay(now))) } catch {
            show(error)
            return false
        }
    }

    func mark(_ workout: PlannedWorkout, _ status: String) async {
        var plan = workout.body
        plan.status = status
        await save(plan, id: workout.id)
    }

    /// Moves a plan to another day. It waits for a change that is still being saved, so you can move one run after the other. `run` says why it didn't work.
    func move(_ workout: PlannedWorkout, to day: String, isDragged: Bool = false, isUndo: Bool = false) async {
        guard day != workout.body.plannedOn else { return }
        moving[workout.id] = day
        while isBusy, moving[workout.id] == day { try? await Task.sleep(for: .milliseconds(100)) }
        guard moving[workout.id] == day else { return } // moved again meanwhile, or signed out
        defer { if moving[workout.id] == day { moving[workout.id] = nil } }
        guard let now = log?.planned.first(where: { $0.id == workout.id }) ?? (workout.isWeekly ? workout : nil), now.body.plannedOn != day else { return }
        var plan = now.body
        plan.plannedOn = day
        if await save(plan, id: workout.id) {
            // a day of the weekly plan has a row of its own from now on
            let id = workout.isWeekly ? log?.planned.first { $0.body.weeklyOn == plan.weeklyOn && $0.body.kind == plan.kind }?.id ?? workout.id : workout.id
            moved = isUndo ? nil : MovedPlan(id: id, kind: plan.kind, name: plan.name, day: day, from: now.body.plannedOn, isDragged: isDragged)
        }
    }

    func undoMove() async {
        guard let last = moved, let workout = log?.planned.first(where: { $0.id == last.id }) else { return }
        moved = nil
        await move(workout, to: last.from, isUndo: true)
    }

    func deletePlanned(_ id: UUID) async {
        await run {
            try await self.api.deletePlanned(id)
            self.log?.removePlanned(id)
        }
    }

    /// Or Apple Health would bring a deleted one back.
    private func keepAway(_ id: String) {
        UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "deletedHealthRuns") ?? []) + [id], forKey: "deletedHealthRuns")
    }

    /// From the card on Today: runs, other workouts and sleep, with one question of iOS. With "Weights only" there are other workouts only.
    func turnOnHealth() async {
        healthNote = nil
        do {
            let runs = log?.showsRuns == true
            try await Health.ask(runs: runs, workouts: true, sleep: runs)
            if runs { (readsHealth, readsSleep) = (true, true) }
            (readsWorkouts, hasAnsweredHealth) = (true, true)
            await readHealth()
        } catch {
            healthNote = String(localized: "Apple Health can't be used: \(error.localizedDescription)")
        }
    }

    func leaveHealthOff() { hasAnsweredHealth = true }

    /// The answer to the notice, so that the screens know at once.
    func put(_ consent: Consent) { log?.consent = consent }

    func setReadsRoutes(_ on: Bool) async {
        healthNote = nil
        guard on else { return readsRoutes = false }
        do {
            try await Health.ask(routes: true)
            readsRoutes = true
        } catch {
            healthNote = String(localized: "Apple Health can't be used: \(error.localizedDescription)")
        }
    }

    func setReadsHealth(_ on: Bool) async {
        healthNote = nil
        guard on else { return (readsHealth, hasAnsweredHealth) = (false, true) }
        do {
            try await Health.ask(runs: true)
            (readsHealth, hasAnsweredHealth) = (true, true)
            await readHealth()
        } catch {
            healthNote = String(localized: "Apple Health can't be used: \(error.localizedDescription)")
        }
    }

    func setReadsWorkouts(_ on: Bool) async {
        healthNote = nil
        guard on else {
            readsWorkouts = false
            return hasAnsweredHealth = true
        }
        do {
            try await Health.ask(workouts: true)
            (readsWorkouts, hasAnsweredHealth) = (true, true)
            await readHealth()
        } catch {
            healthNote = String(localized: "Apple Health can't be used: \(error.localizedDescription)")
        }
    }

    func setReadsSleep(_ on: Bool) async {
        healthNote = nil
        guard on else { return (readsSleep, hasAnsweredHealth) = (false, true) }
        do {
            try await Health.ask(sleep: true)
            (readsSleep, hasAnsweredHealth) = (true, true)
        } catch {
            healthNote = String(localized: "Apple Health can't be used: \(error.localizedDescription)")
        }
    }

    /// Adds the runs and other workouts of the last eight weeks that are not in the log. The server stores each once, so a lost answer
    /// does no harm: the rest comes in the next time. A problem with one doesn't stop the other.
    func readHealth() async {
        guard let log, readsHealth && log.showsRuns || readsWorkouts == true, !isReadingHealth, !isCopy else { return }
        isReadingHealth = true
        defer { isReadingHealth = false }
        let since = Calendar.current.date(byAdding: .day, value: -56, to: .now) ?? .now
        var runs: (found: Int, added: Int)?, workouts: (found: Int, added: Int)?, problem: String?
        if readsHealth && log.showsRuns {
            do {
                let found = try await Health.runs(since: since)
                let new = log.missing(found, ignored: Set(UserDefaults.standard.stringArray(forKey: "deletedHealthRuns") ?? []))
                for var body in new {
                    if readsRoutes, self.log?.knowsRoutes == true, self.log?.needsToAgreeToRoutes == false { body.route = await healthRoute(body.externalId) }
                    let run = try await api.add(body)
                    guard readsHealth else { return } // signed out meanwhile
                    self.log?.put(run)
                }
                runs = (found.count, new.count)
            } catch {
                problem = String(localized: "Some runs could not be read: \(error.localizedDescription)")
            }
        }
        if readsWorkouts == true {
            do {
                let found = try await Health.workouts(since: since)
                // the log as it is now: the runs above took a while
                let new = (self.log ?? log).missing(found, ignored: Set(UserDefaults.standard.stringArray(forKey: "deletedHealthRuns") ?? []), now: .now)
                for workout in new {
                    let activity = try await api.add(workout)
                    guard readsWorkouts == true else { return }
                    self.log?.put(activity)
                }
                workouts = (found.count, new.count)
            } catch {
                problem = String(localized: "Some workouts could not be read: \(error.localizedDescription)")
            }
        }
        healthNote = problem ?? KliftKit.healthNote(runs: runs, workouts: workouts)
    }

    // MARK: Your data (klift ADR 0015, 0041)

    func exportLifts() async -> Data? {
        var csv: Data?
        await run(needsFresh: false) { csv = try await self.api.exportLifts() }
        return csv
    }

    func exportAll() async -> Data? {
        var json: Data?
        await run(needsFresh: false) { json = try await self.api.exportAll() }
        return json
    }

    /// Everything on the server, and then this phone as at a sign-out. What was waiting to be sent is not sent first: it goes too.
    func deleteAllData() async {
        guard !isBusy else { return }
        stopWaiting()
        if await run(needsFresh: false, { try await self.api.deleteAllData() }) {
            await signOut(isDeleted: true)
        } else if log != nil {
            keepSending()
        }
    }

    /// The log and the sign-in (klift ADR 0062). Nothing goes before the new sign-in. Then the data first: when the sign-in can't be deleted after
    /// that, it still works, and this can be done again.
    func deleteAccount(with browser: WebAuthenticationSession) async {
        guard !isBusy else { return }
        stopWaiting()
        var end: (token: String, attempt: SignInAttempt, isApple: Bool)?
        let isDeleted = await run(needsFresh: false) {
            guard let saved = try self.store.load() else { throw KliftError.notSignedIn }
            let attempt = try SignInAttempt(toDelete: saved, config: try await self.api.signInConfig())
            let callback = try await browser.authenticate(using: attempt.url, callback: .customScheme(SignInAttempt.scheme),
                                                          preferredBrowserSession: .ephemeral, additionalHeaderFields: [:])
            end = (try await self.account.deletionToken(attempt, callback: callback), attempt, saved.isApple)
            try await self.api.deleteAccount()
        }
        guard isDeleted, let end else {
            if log != nil { keepSending() }
            return
        }
        var left: String?
        do { try await account.deleteSignIn(end.token, end.attempt) } catch { left = KliftError.signInNotDeleted.localizedDescription }
        await signOut(isDeleted: true)
        if let left { problem = left } else { farewell = end.isApple ? .apple : .email }
    }

    /// The account was deleted a moment ago: the sign-in page says so.
    enum Farewell { case email, apple }
    private(set) var farewell: Farewell?

    func checkImport(_ csv: Data) async -> ImportReport? {
        var report: ImportReport?
        await run { report = try await self.api.importLifts(csv, isCheck: true) }
        return report
    }

    func importLifts(_ csv: Data, creatingMissing: Bool) async -> ImportReport? {
        var report: ImportReport?
        await run {
            report = try await self.api.importLifts(csv, isCheck: false, createMissing: creatingMissing)
            self.log = try await self.freshLog()
        }
        return report
    }

    func undoImport(_ id: UUID) async -> Bool {
        await run {
            try await self.api.undoImport(id)
            self.log = try await self.freshLog()
        }
    }

    /// Where the web app is: it draws the lifts.
    let web: URL

    private func refreshBests(_ exercises: Set<Int?>) async {
        for id in exercises.compactMap(\.self) {
            if let records = try? await api.records(id) { log?.setBests(records, of: id) }
        }
    }

    // MARK: -

    /// `work` waits for the answer first and then changes the log, on a line of its own. With the wait inside the change, the change begins before
    /// it: the screens look at that moment, and hear nothing when the answer comes (klift-ios #44).
    ///
    /// False when it did not work. `problem` then says why. A change needs the fresh log first: made on the copy, it
    /// could be lost under the answer that is still on its way. Only finishing and deleting a session don't wait (klift ADR 0042).
    @discardableResult
    func run(needsFresh: Bool = true, _ work: @escaping () async throws -> Void) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        problem = nil
        let task = Task {
            defer { (isBusy, working) = (false, nil) }
            do {
                if needsFresh {
                    if isCopy || refreshing != nil { try await refresh() }
                    // first what is waiting, so an older finish never arrives after a newer change
                    if !unsent.isEmpty { do { try await send() } catch KliftError.notConfirmed, KliftError.server { } }
                }
                try await work()
                return true
            } catch {
                if !Task.isCancelled { show(error) }
                return false
            }
        }
        working = task
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    private func show(_ error: any Error) {
        switch error {
        case is CancellationError: break
        case let error as ASWebAuthenticationSessionError where error.code == .canceledLogin: break
        case KliftError.notSignedIn:
            // What is being written stays on the phone: it opens again after signing in.
            let (kept, wod, routine, run, activity, stretch) = (draft, wodDraft, routineDraft, runDraft, activityDraft, stretchClock)
            let (list, waiting) = (sheet, refused)
            showSignIn()
            if let list { try? sheets.save(list) }
            if !waiting.isEmpty { try? refusedFile.save(waiting) }
            if let stretch { try? stretchClocks.save(stretch) }
            if let kept { try? drafts.save(kept) }
            if let wod { try? wodDrafts.save(wod) }
            if let routine { try? routineDrafts.save(routine) }
            if let run { try? runDrafts.save(run) }
            if let activity { try? activityDrafts.save(activity) }
            RestClock.shared.show(status(of: list, problem: String(localized: "Open Klift to sign in")))
            problem = KliftError.notSignedIn.localizedDescription
        default: problem = error.localizedDescription
        }
    }
}

/// A change that arrived while the log was being fetched.
private enum Landed {
    case session(TrainingSession)
    case gone(UUID)
    case saved(Entry, isNew: Bool)
    case removed(UUID)
}

struct MovedPlan: Equatable {
    let id: UUID
    let kind: PlannedKind
    let name, day, from: String
    /// In the week of the Run tab: the note is there then, and not over it.
    let isDragged: Bool
}

/// iOS stops an app soon after you leave it. This asks for the half minute that waking the database can take.
private final class ExtraTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() { id = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() } }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
