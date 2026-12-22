import AuthenticationServices
import KliftKit
import SwiftUI

@Observable
final class AppModel {
    private(set) var isSignedIn = false
    private(set) var isBusy = false
    private(set) var log: Log?
    var path: [UUID] = [] // the open session
    var problem: String?

    /// The lift in the editor. Every change is kept on the phone, so closing the app loses nothing.
    var draft: LiftDraft? {
        didSet { if draft != oldValue { try? drafts.save(draft) } }
    }

    private let account: Account
    private let api: API
    private let drafts = DraftStore()

    init() {
        let http = LiveHTTP()
        #if DEBUG
        let local = ProcessInfo.processInfo.environment["KLIFT_LOCAL_SERVER"].flatMap(URL.init(string:))
        #else
        let local: URL? = nil
        #endif
        let store: any TokenStore = local == nil ? KeychainTokenStore() : LocalServerStore()
        account = Account(store: store, http: http)
        api = API(base: local ?? Self.server, http: http, account: account)
        // Read at once, so a signed-in user never sees the sign-in screen flash by.
        isSignedIn = (try? store.load()) != nil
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
            try await self.account.signOut()
            self.showSignIn()
        }
    }

    private func showSignIn() {
        (log, path, isSignedIn) = (nil, [], false)
        draft = nil
    }

    // MARK: The log

    func load() async {
        await run {
            let log = try await self.api.log()
            self.log = log
            guard self.draft == nil, let kept = self.drafts.load() else { return }
            // Back to the lift that was open when the app closed. Its session can be gone or over by now.
            if let session = log.session(kept.sessionId), session.isEditable(at: .now) {
                self.path = [session.id]
                self.draft = kept
            } else {
                try self.drafts.save(nil)
            }
        }
    }

    /// The session to continue, if one is under way.
    var openSession: TrainingSession? { log?.latestSessions.first { $0.isOpen(at: .now) } }

    func startSession(title: String) async {
        await run {
            let session: TrainingSession
            do {
                session = try await self.api.startSession(title: title)
            } catch KliftError.notConfirmed {
                // It may have started all the same: look before anyone starts a second one.
                self.log = try await self.api.log()
                guard let started = self.openSession else { throw KliftError.notConfirmed }
                session = started
            }
            self.log?.put(session)
            self.path = [session.id]
        }
    }

    func finish(_ session: TrainingSession) async {
        await run {
            self.log?.put(try await self.api.finish(session))
            self.path = []
        }
    }

    // MARK: The lift in the editor

    func pick(_ exercise: Exercise) {
        guard let log, let draft, let session = log.session(draft.sessionId) else { return }
        self.draft?.pick(exercise, lastTime: log.lastTime(exercise.id, before: session))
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
            self.log?.put(entry)
            self.draft = nil
        }
    }

    func deleteLift() async {
        await run {
            guard let id = self.draft?.entryId else { return }
            try await self.api.deleteEntry(id)
            self.log?.removeEntry(id)
            self.draft = nil
        }
    }

    // MARK: -

    private func run(_ work: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        problem = nil
        defer { isBusy = false }
        do {
            try await work()
        } catch is CancellationError {
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
        } catch KliftError.notSignedIn {
            // The lift being logged stays on the phone: it opens again after signing in.
            let kept = draft
            showSignIn()
            if let kept { try? drafts.save(kept) }
            problem = KliftError.notSignedIn.localizedDescription
        } catch {
            problem = error.localizedDescription
        }
    }
}
