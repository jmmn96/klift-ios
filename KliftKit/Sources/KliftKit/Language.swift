import Foundation

/// The language the app is shown in: the phone's, or the one chosen for Klift in Settings of iOS (klift ADR 0077).
/// English is the key of every text. What is stored, sent or compared stays English.
public enum Language: Sendable, CaseIterable {
    case english, spanish

    /// For tests, which run side by side: `Language.$override.withValue(.spanish) { … }`.
    @TaskLocal public static var override: Language?

    public static var current: Language {
        override ?? (Bundle.main.preferredLocalizations.first?.hasPrefix("es") == true ? .spanish : .english)
    }

    /// For lists and numbers. It follows the language, not the region of the phone.
    var locale: Locale { Locale(identifier: self == .spanish ? "es_ES" : "en_GB") }

    var code: String { self == .spanish ? "es" : "en" }
}

/// All text of KliftKit goes through this. The app uses `Text("…")` and `String(localized:)`.
public func tr(_ key: String.LocalizationValue) -> String {
    guard let language = Language.override else { return String(localized: key, bundle: .module) }
    if let path = Bundle.module.path(forResource: language.code, ofType: "lproj"), let bundle = Bundle(path: path) {
        return String(localized: key, bundle: bundle, locale: language.locale)
    }
    // English is the key: a table that doesn't exist gives it back, whatever the language of the phone
    if language == .english { return String(localized: key, table: "Keys", bundle: .module, locale: language.locale) }
    return String(localized: key, bundle: .module)
}

/// What is counted. Each one has two whole texts, so no ending is ever added by hand.
public enum Noun: Sendable, CaseIterable {
    case run, set, lift, hiddenCharacter, newExercise, exercise, session, rep, easyRun, day, wod, routine, restDay
}

/// "1 set", "3 sets".
public func counted(_ n: Int, _ noun: Noun) -> String {
    let one = n == 1
    return switch noun {
    case .run: one ? tr("1 run") : tr("\(n) runs")
    case .set: one ? tr("1 set") : tr("\(n) sets")
    case .lift: one ? tr("1 lift") : tr("\(n) lifts")
    case .hiddenCharacter: one ? tr("1 hidden character") : tr("\(n) hidden characters")
    case .newExercise: one ? tr("1 new exercise") : tr("\(n) new exercises")
    case .exercise: one ? tr("1 exercise") : tr("\(n) exercises")
    case .session: one ? tr("1 session") : tr("\(n) sessions")
    case .rep: one ? tr("1 rep") : tr("\(n) reps")
    case .easyRun: one ? tr("1 easy run") : tr("\(n) easy runs")
    case .day: one ? tr("1 day") : tr("\(n) days")
    case .wod: one ? tr("1 WOD") : tr("\(n) WODs")
    case .routine: one ? tr("1 routine") : tr("\(n) routines")
    case .restDay: one ? tr("1 rest day") : tr("\(n) rest days")
    }
}

/// A number to look at: "102,5" in Spanish. For a draft, a file or the server use `plain`.
public func shown(_ number: Double) -> String {
    let text = plain(number)
    return Language.current == .spanish ? text.replacingOccurrences(of: ".", with: ",") : text
}

/// "quads, glutes and abs"; in Spanish with "y", or "e" before an i sound.
public func listed(_ words: [String]) -> String {
    words.formatted(.list(type: .and).locale(Language.current.locale))
}
