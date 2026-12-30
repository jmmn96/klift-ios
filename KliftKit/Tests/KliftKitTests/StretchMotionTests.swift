import Foundation
import Testing
@testable import KliftKit

@Suite struct StretchListTests {
    @Test func theLineAndTheRows() {
        let session = StretchSession(.toeTouch, stage: 1, holdS: 30)
        #expect(session.summary == "\(session.minutes) min · 3 stretches · 30 s each · 2 rounds")
        #expect(session.rows.map(\.id) == ["calf", "strap", "soft_fold"])
        #expect(session.rows.map(\.sides) == ["Left and right", "Left and right", nil])
        #expect(session.rows.allSatisfy { $0.time == "2 × 30 s" })
        #expect(StretchSession(.wholeBody).summary.contains("6 stretches"))
    }
}

@Suite struct StretchMotionTests {
    @Test func intoTheHoldAndBack() {
        #expect(StretchMotion.depth(after: 0) == 0)
        #expect(StretchMotion.depth(after: 0.8) == 0.5)
        #expect(StretchMotion.depth(after: 1.6) == 1 && StretchMotion.depth(after: 3.9) == 1)
        #expect(abs(StretchMotion.depth(after: 4.6) - 0.5) < 0.001)
        #expect(StretchMotion.depth(after: 5.3) == 0)
        #expect(StretchMotion.depth(after: StretchMotion.round + 2) == 1)
    }

    @Test func aPointMovesStraightBetweenTwoFrames() throws {
        let frames = try #require(StretchFrames(["skin 3.4|M0 0 L10 0 Z\nline 1|M0 0 Q1 1 2 2", "skin 3.4|M0 4 L20 0 Z\nline 1|M0 0 Q1 1 2 2", "skin 3.4|M0 8 L20 0 Z\nline 1|M0 0 Q1 1 2 2"]))
        #expect(frames.layers.map(\.kind) == ["skin", "line"] && frames.layers[0].paths == [["M", "L", "Z"]])
        #expect(Array(frames.numbers(at: 0.25).prefix(4)) == [0, 2, 15, 0])
        #expect(frames.numbers(at: 1)[1] == 8 && frames.numbers(at: 2)[1] == 8 && frames.numbers(at: -1)[1] == 0)
        #expect(StretchFrames(["skin 3.4|M0 0"])?.numbers(at: 0.5) == [0, 0])
    }

    @Test func framesThatDoNotFit() {
        let first = "skin 3.4|M0 0 L10 0 Z"
        for other in ["skin 3.4|M0 0 Q1 1 10 0 Z", "suit 3.4|M0 0 L10 0 Z", "skin 2|M0 0 L10 0 Z", "skin 3.4|M0 0 L10 Z", "skin 3.4|M0 0 A1 1", "skin 3.4|M0,0 L10,0 Z", first + "\n" + first] {
            #expect(StretchFrames([first, other]) == nil, "\(other)")
        }
        #expect(StretchFrames([]) == nil && StretchFrames([first, first]) != nil)
    }

    /// What Scripts/stretches.js made: every frame of every stretch, as the app reads it.
    @Test func everyDrawingOfTheAppMoves() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Klift/StretchData.swift").standardized
        let source = try String(contentsOf: file, encoding: .utf8)
        #expect(source.utf8.count < 520_000)
        let drawings = try #require(source.components(separatedBy: "static let frames").last)
        var frames: [String: [String]] = [:], id = "", frame: [String]?
        for line in drawings.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasSuffix(": [") { id = String(line.dropFirst().prefix { $0 != "\"" }) }
            else if line == "\"\"\"" { frame = [] }
            else if line == "\"\"\"," { frames[id, default: []].append(try #require(frame).joined(separator: "\n")); frame = nil }
            else { frame?.append(line) }
        }
        #expect(Set(frames.keys) == Set(Stretch.all.map(\.id)))
        for (id, frames) in frames {
            #expect((3...6).contains(frames.count), "\(id)")
            #expect(StretchFrames(frames) != nil, "\(id)")
        }
    }
}
