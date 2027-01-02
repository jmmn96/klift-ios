import Foundation
import KliftKit
import Testing

/// The rules of the redesign (klift ADR 0037): scoreboard numbers, one meaning for red, and text you can read.
@Suite struct LookTests {
    @Test(arguments: [
        ("115 kg × 5", ["115", " 5"]), ("8 reps", ["8"]), ("2 h 6 min", ["2", " 6"]), ("4:32", ["4:32"]), ("−1.5 kg", ["−1.5"]), ("+2,5 kg", ["+2,5"]),
        ("15 rounds + 4 reps", ["15", " 4"]), ("Best single 90 kg", [" 90"]), ("–", []), ("", []),
    ])
    func numbersAreLarge(value: String, large: [String]) {
        #expect(boardParts(value).filter(\.isNumber).map(\.text) == large)
    }

    @Test(arguments: ["115 kg × 5", "Best 100 kg × 5", "2 h 6 min", " spaces  stay ", "–", ""])
    func theTextStaysTheSame(value: String) {
        #expect(boardParts(value).map(\.text).joined() == value)
    }

    // MARK: Contrast. At least 4.5:1, Apple's minimum for text up to 17 pt

    @Test func accentIsReadable() throws {
        let accent = try accents()
        #expect(accent.count == 4) // light, dark, and both with increased contrast
        for (name, color) in accent {
            let grounds = name.hasPrefix("dark") ? [0x000000, 0x1c1c1e, 0x2c2c2e, mat, card.dark] : [0xffffff, 0xf2f2f7, chalk, card.light] // the system's grouped backgrounds, and chalk and card
            for ground in grounds { #expect(contrast(color, ground) >= 4.5, "\(name) on \(String(ground, radix: 16))") }
        }
        for name in ["light", "dark"] { #expect(accent[name + " high"] != accent[name]) }
    }

    @Test func filledButtonsAreReadable() throws {
        let accent = try accents()
        let found = try #require(try source("Klift/Style.swift").firstMatch(of: /onAccent = Color\(light: 0x(\w{6}), dark: 0x(\w{6})\)/))
        for look in ["light", "light high"] { #expect(contrast(try #require(accent[look]), Int(found.1, radix: 16)!) >= 4.5) }
        for look in ["dark", "dark high"] { #expect(contrast(try #require(accent[look]), Int(found.2, radix: 16)!) >= 4.5) }
    }

    @Test func quietTextIsReadable() throws {
        let found = try #require(try source("Klift/Style.swift").firstMatch(of: /quiet = Color\(light: 0x(\w{6}), dark: 0x(\w{6}), lightHigh: 0x(\w{6}), darkHigh: 0x(\w{6})\)/))
        let light = [0xffffff, 0xf2f2f7, chalk, card.light], dark = [0x000000, 0x1c1c1e, 0x2c2c2e, mat, card.dark]
        for (hex, grounds) in [(found.1, light), (found.3, light), (found.2, dark), (found.4, dark)] {
            for ground in grounds { #expect(contrast(Int(hex, radix: 16)!, ground) >= 4.5, "\(hex) on \(String(ground, radix: 16))") }
        }
    }

    @Test func mainButtonIsReadable() throws {
        let found = try #require(try source("Shared/RestTime.swift").firstMatch(of: /kliftRed = Color\(red: ([\d.]+), green: ([\d.]+), blue: ([\d.]+)\)/))
        let red = [found.1, found.2, found.3].reduce(0) { $0 << 8 | Int((Double($1)! * 255).rounded()) }
        #expect(red == 0xd7261e)
        #expect(contrast(red, 0xffffff) >= 4.5)
    }

    // MARK: Your colour (klift ADR 0067)

    /// `mat` is also the chalk of dark mode.
    private let rubber = 0x15171b, mat = 0x24272d, chalk = 0xececE8, card = (light: 0xffffff, dark: 0x30343c)

    /// A shape needs 3:1, and so do large letters. On chalk a light colour gets a dark edge instead.
    @Test(arguments: YourColour.allCases) func yourColourCanBeSeen(colour: YourColour) {
        let hex = Int(colour.hex)
        #expect(contrast(hex, rubber) >= 3)
        #expect(contrast(hex, mat) >= 2.7)
        #expect(contrast(hex, chalk) >= 3 || colour.isLight)
        #expect(contrast(hex, colour.isLight ? rubber : 0xffffff) >= 4.5, "text on \(colour)")
    }

    @Test func yourColourIsNeverRed() {
        for colour in YourColour.allCases {
            let (red, green, blue) = (colour.hex >> 16 & 255, colour.hex >> 8 & 255, colour.hex & 255)
            #expect(!(red > 180 && green < 90 && blue < 90))
        }
    }

    @Test func yourLetter() throws {
        #expect(Me(name: " álex ").letter == "Á")
        #expect(Me(name: "  ").letter == nil)
        let kept = try JSONDecoder().decode(Me.self, from: Data(#"{"name": "Alex", "colour": "a new one"}"#.utf8))
        #expect(kept == Me(name: "Alex"))
    }

    /// Kept before there were two views of a session: it opens, and you are asked.
    @Test func meOfAnOlderVersionOpens() throws {
        func read(_ json: String) throws -> Me { try JSONDecoder().decode(Me.self, from: Data(json.utf8)) }
        #expect(try read(#"{"name": "Alex", "colour": "green"}"#) == Me(name: "Alex", colour: .green))
        #expect(try read(#"{"name": "Alex", "colour": "green"}"#).sessionLook == nil)
        var me = Me(name: "Alex")
        me.sessionLook = .oneAtATime
        #expect(try JSONDecoder().decode(Me.self, from: JSONEncoder().encode(me)) == me)
        let newer = try read(#"{"name": "Alex", "colour": "blue", "sessionLook": "a new one"}"#)
        #expect(newer.sessionLook == .list && newer.name == "Alex")
    }

    // MARK: The shared helpers. A screen that goes around them brings back the old red

    @Test func screensUseTheHelpers() throws {
        let rules: [(what: String, pattern: String, allowed: Set<String>)] = [
            ("a filled button: use mainAction() or filledAction()", "borderedProminent|glassProminent", ["Style.swift"]),
            ("red text: use Problem(text) for errors", #"foregroundStyle\((Color)?\.red\)"#, ["Style.swift"]),
            ("Klift's red as text or symbol: it is too dark on a dark card", #"foregroundStyle\((Color)?\.kliftRed\)"#, []),
            ("a colour that crashes off the main thread: use Color(light:dark:), or @Sendable", #"(?<!-> )UIColor \{(?! @Sendable)"#, []),
            ("the system's grey, too light on white: use Color.quiet", #"foregroundStyle\((Color)?\.secondary\)|Color\.secondary|AnyShapeStyle\(\.secondary\)|\? (Color)?\.primary : \.secondary"#, []),
            ("a change of the log that no screen hears of: wait for the answer first, then change the log (klift-ios #44)", #"log\?\.\w+(\(| = )(try )?await"#, []),
            ("a wand or sparkles: Klift's suggestions follow fixed rules (klift ADR 0061)", "wand\\.and|\"sparkle", []),
            ("\"my\" on a button or a title: Klift talks to you (klift ADR 0061)", #"(Button|navigationTitle|Label|Toggle)\("[^"]*\b(my|My)\b"#, []),
            ("orange or green for a state: filled is done", #"Color\.(orange|green)|foregroundStyle\(\.(orange|green)\)"#, []),
        ]
        let folder = root.appending(path: "Klift"), files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
        #expect(files.count > 20)
        for file in files {
            for (number, line) in try source("Klift/" + file).split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                for rule in rules where !rule.allowed.contains(file) {
                    #expect(line.range(of: rule.pattern, options: .regularExpression) == nil, "\(file):\(number + 1) has \(rule.what)")
                }
            }
        }
    }

    // MARK: Reading the app's files

    private let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardized

    private func source(_ path: String) throws -> String { try String(contentsOf: root.appending(path: path), encoding: .utf8) }

    /// "light", "dark", "light high" and "dark high" of the accent colour, as 0xRRGGBB.
    private func accents() throws -> [String: Int] {
        struct File: Decodable {
            struct Item: Decodable {
                struct Look: Decodable { let appearance, value: String }
                struct Value: Decodable { let components: [String: String] }
                let appearances: [Look]?
                let color: Value
            }
            let colors: [Item]
        }
        let data = try Data(contentsOf: root.appending(path: "Klift/Assets.xcassets/AccentColor.colorset/Contents.json"))
        return try JSONDecoder().decode(File.self, from: data).colors.reduce(into: [:]) { all, item in
            let looks = Set((item.appearances ?? []).map(\.value))
            let parts = ["red", "green", "blue"].compactMap { item.color.components[$0].flatMap { Int($0.dropFirst(2), radix: 16) } }
            try #require(parts.count == 3) // written as 0xD7
            let color = parts.reduce(0) { $0 << 8 | $1 }
            all[(looks.contains("dark") ? "dark" : "light") + (looks.contains("high") ? " high" : "")] = color
        }
    }

    /// The contrast of WCAG 2: 1 is none, 21 is black on white.
    private func contrast(_ a: Int, _ b: Int) -> Double {
        func light(_ color: Int) -> Double {
            zip([16, 8, 0], [0.2126, 0.7152, 0.0722]).reduce(0) { sum, part in
                let value = Double(color >> part.0 & 255) / 255
                return sum + part.1 * (value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4))
            }
        }
        let both = [light(a), light(b)].sorted()
        return (both[1] + 0.05) / (both[0] + 0.05)
    }

    @Test func contrastIsRight() {
        #expect(abs(contrast(0x000000, 0xffffff) - 21) < 0.01)
        #expect(contrast(0xd7261e, 0x1c1c1e) < 4.5) // the old red text on a dark card: why the accent colour changed
    }
}
