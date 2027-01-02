import Foundation
import Testing
@testable import KliftKit

/// English and Spanish (klift ADR 0080). These read files of the repo, so they also say what has no Spanish yet.
struct LanguageTests {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardized

    static func text(_ path: String) -> String { (try? String(contentsOf: root.appending(path: path), encoding: .utf8)) ?? "" }

    /// What isn't done yet: one file name a line in `Localization/todo-*.txt`, and `names` for the Spanish names.
    static var todo: Set<String> {
        let folder = root.appending(path: "Localization")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return Set(files.filter { $0.hasPrefix("todo-") }.flatMap { text("Localization/\($0)").split(whereSeparator: \.isNewline).map(String.init) })
    }

    static var spanishIsOn: Bool { text("Klift.xcodeproj/project.pbxproj").contains(#/knownRegions = \([^)]*\bes,/#) }

    static let catalogs = ["Klift/Localizable.xcstrings", "Klift/InfoPlist.xcstrings", "KliftWidgets/Localizable.xcstrings",
                           "Shared/Shared.xcstrings", "KliftKit/Sources/KliftKit/Localizable.xcstrings"]

    // MARK: The source

    /// A line that has to stay as it is says so with `// data` (sent, stored or compared) or `// not shown`.
    static func problems(in file: String, line: String, isScreen: Bool) -> [String] {
        let code = line.trimmingCharacters(in: .whitespaces)
        if code.hasPrefix("//") || code.contains("// data") || code.contains("// not shown") { return [] }
        let isTwoKeys = code.contains("// two keys") // each side of the ternary is a whole text of its own
        var found: [String] = []
        if code.contains("Locale(identifier:") && file != "Language.swift" { found.append("a fixed locale") }
        if !isTwoKeys, code.contains(#/== 1 \? "/#) { found.append("a plural made by hand: use counted") }
        guard isScreen else { return found }
        if code.contains(#/\bplain\(/#) { found.append("plain( shows a point in Spanish too: use shown") }
        if code.contains(#/\bexercise\.name\b/#) { found.append("exercise.name: use shownName") }
        for match in code.matches(of: #/(InfoRow\(title:|Problem\(|Figures\(|board\()\s*"((?:\\.|[^"\\])*)"/#) {
            var words = String(match.output.2).replacing(#/\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)/#, with: "")
            words = words.replacing(#/\b(kg|km|min|h|m|s)\b/#, with: "")
            if words.contains(#/[A-Za-z]{2}/#) { found.append("text that is never translated: use String(localized:)") }
        }
        return found
    }

    @Test func nothingOnAScreenSkipsTranslation() throws {
        let todo = Self.todo
        var wrong: [String] = []
        for folder in ["Klift", "KliftWidgets", "Shared", "KliftKit/Sources/KliftKit"] {
            let files = try FileManager.default.contentsOfDirectory(atPath: Self.root.appending(path: folder).path)
            for file in files.filter({ $0.hasSuffix(".swift") && !todo.contains($0) }).sorted() {
                for (number, line) in Self.text("\(folder)/\(file)").components(separatedBy: "\n").enumerated() {
                    wrong += Self.problems(in: file, line: line, isScreen: !folder.hasPrefix("KliftKit")).map { "\(folder)/\(file):\(number + 1) \($0)" }
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.joined(separator: "\n"))")
    }

    @Test func theScanFindsWhatItShould() {
        func count(_ line: String) -> Int { Self.problems(in: "A.swift", line: line, isScreen: true).count }
        #expect(count(#"Text("\(n) \(n == 1 ? "set" : "sets")")"#) == 1)
        #expect(count(#"Problem("Not sent")"#) == 1)
        #expect(count(#"board("\(shown(weight)) kg × \(reps)")"#) == 0)
        #expect(count(#"draft.weight = plain(weight) // data"#) == 0)
        #expect(count(#"Text(exercise.name)"#) == 1)
    }

    // MARK: The catalogs

    struct Catalog: Decodable {
        struct Entry: Decodable {
            struct Localization: Decodable {
                struct Unit: Decodable { let state, value: String }
                let stringUnit: Unit?
            }
            let localizations: [String: Localization]?
        }
        let strings: [String: Entry]
    }

    static func specifiers(_ text: String) -> [Int: Substring] {
        var result: [Int: Substring] = [:], position = 0
        for match in text.matches(of: #/%(?:(\d+)\$)?(%|[-+#0]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|z)?[@diuxXfFeEgGcs])/#) where match.output.2 != "%" {
            position += 1
            result[match.output.1.flatMap { Int($0) } ?? position] = match.output.2
        }
        return result
    }

    @Test(.enabled(if: LanguageTests.spanishIsOn), arguments: LanguageTests.catalogs)
    func everyTextHasSpanish(path: String) throws {
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(Self.text(path).utf8))
        #expect(!catalog.strings.isEmpty)
        for (key, entry) in catalog.strings {
            guard key.replacing(#/%(\d+\$)?[-+#0]*\d*(\.\d+)?(hh|h|ll|l|q|z)?[@diuxXfFeEgGcs]/#, with: "").contains(where: \.isLetter) else { continue }
            let unit = entry.localizations?["es"]?.stringUnit
            #expect(unit?.state == "translated" && unit?.value.isEmpty == false, "no Spanish: \(key)")
            guard let spanish = unit?.value else { continue }
            // A key with a defaultValue is not the English text, so the placeholders are those of its English.
            let english = entry.localizations?["en"]?.stringUnit?.value ?? key
            if !path.contains("InfoPlist") { #expect(Self.specifiers(english) == Self.specifiers(spanish), "placeholders differ: \(key) → \(spanish)") }
            #expect(!spanish.lowercased().contains(#/\b(usted|ustedes)\b/#), "informal tú: \(spanish)")
            if key.count < 30 { #expect(!spanish.lowercased().contains(#/\b(mi|mis)\b/#), "no \"mi\" on a button or title: \(spanish)") }
        }
    }

    // MARK: The names

    struct Catalogue: Decodable {
        struct Item: Decodable { let name, category, equipment: String }
        let exercises: [Item]
    }
    struct Group: Decodable { let key: String }
    struct Routines: Decodable { let routine_groups: [Group] }

    static func tests(_ file: String) -> Data { Data(text("KliftKit/Tests/KliftKitTests/\(file)").utf8) }

    @Test(.enabled(if: !LanguageTests.todo.contains("names")))
    func everyBuiltInNameHasSpanish() throws {
        let exercises = try JSONDecoder().decode(Catalogue.self, from: Self.tests("catalogue.json")).exercises
        let groups = try JSONDecoder().decode(Routines.self, from: Self.tests("routine-groups.json")).routine_groups
        func missing(_ names: [String], _ table: [String: String]) -> [String] {
            Set(names).filter { table[$0] == nil && !SpanishNames.kept.contains($0) }.sorted()
        }
        #expect(missing(exercises.map(\.name), SpanishNames.exercises) == [])
        #expect(missing(exercises.map(\.category), SpanishNames.categories) == [])
        #expect(missing(exercises.map(\.equipment), SpanishNames.equipment) == [])
        #expect(missing(groups.map(\.key), SpanishNames.routineGroups) == [])
        let shownNames = exercises.map { SpanishNames.exercises[$0.name] ?? $0.name }.map { $0.lowercased() }
        #expect(Dictionary(grouping: shownNames, by: \.self).filter { $0.value.count > 1 }.keys.sorted() == [], "two exercises with one name")
    }

    // MARK: The helpers

    @Test func numbersFollowTheLanguage() {
        Language.$override.withValue(.english) { #expect(shown(102.5) == "102.5") }
        Language.$override.withValue(.spanish) {
            #expect(shown(102.5) == "102,5")
            #expect(parseNumber(shown(61.25)) == 61.25)
            #expect(shown(100) == "100")
        }
    }

    @Test func listsFollowTheLanguage() {
        Language.$override.withValue(.english) { #expect(listed(["quads", "glutes", "abs"]) == "quads, glutes and abs") }
        Language.$override.withValue(.spanish) {
            #expect(listed(["pecho", "espalda", "brazos"]) == "pecho, espalda y brazos")
        }
    }

    @Test func countsHaveTheirEnding() {
        Language.$override.withValue(.english) {
            #expect(counted(1, .set) == "1 set")
            #expect(counted(3, .easyRun) == "3 easy runs")
            #expect(counted(2, .wod) == "2 WODs")
        }
    }
}
