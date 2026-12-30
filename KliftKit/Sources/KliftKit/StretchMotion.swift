import Foundation

/// How the drawing of a stretch moves (klift ADR 0068): from where it starts into the hold, held there, back, a short wait, and round again.
public enum StretchMotion {
    public static let into = 1.6, held = 2.4, back = 1.2, wait = 0.5
    public static let round = into + held + back + wait

    /// How far into the hold it is after so many seconds: 0 is where it starts, 1 is the hold. Eased, so nothing starts or stops with a jerk.
    public static func depth(after seconds: Double) -> Double {
        let t = max(0, seconds).truncatingRemainder(dividingBy: round)
        func eased(_ x: Double) -> Double { x * x * (3 - 2 * x) }
        if t < into { return eased(t / into) }
        if t < into + held { return 1 }
        if t < into + held + back { return 1 - eased((t - into - held) / back) }
        return 0
    }
}

/// The frames of one drawing as numbers, read once, so that nothing is read while it moves. Each frame is text in the format of `StretchData`: a line
/// per layer, what it is and the width of its line, then its paths. A point moves straight from one frame to the next, so all frames must have the same
/// layers and the same path commands.
public struct StretchFrames: Sendable {
    public struct Layer: Sendable {
        public let kind: String
        public let width: Double
        /// The commands of each path, without the numbers.
        public let paths: [[Character]]
    }

    public let layers: [Layer]
    /// The numbers of all paths in the order of the commands, one list per frame.
    private let numbers: [[Double]]

    /// Nil without a frame, or when the frames don't fit together.
    public init?(_ frames: [String]) {
        let read = frames.compactMap(Self.read)
        guard let first = read.first, read.count == frames.count, read.allSatisfy({ $0.shape == first.shape }) else { return nil }
        layers = first.layers
        numbers = read.map(\.numbers)
    }

    /// The numbers at a depth from 0, the first frame, to 1, the last one.
    public func numbers(at depth: Double) -> [Double] {
        let place = min(1, max(0, depth)) * Double(numbers.count - 1), i = min(Int(place), numbers.count - 2)
        guard i >= 0 else { return numbers[0] }
        let part = place - Double(i)
        return zip(numbers[i], numbers[i + 1]).map { $0 + ($1 - $0) * part }
    }

    /// How many numbers follow a command. These are the ones the app draws.
    public static func count(of command: Character) -> Int? {
        switch command { case "M", "L": 2; case "Q": 4; case "C": 6; case "Z": 0; default: nil }
    }

    private struct Frame {
        var layers: [Layer] = []
        var numbers: [Double] = []
        /// What all frames of a drawing have in common.
        var shape: [String] { layers.map { "\($0.kind) \($0.width) \($0.paths.map { String($0) }.joined(separator: "|"))" } }
    }

    private static func read(_ text: String) -> Frame? {
        var frame = Frame()
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "|"), head = parts[0].split(separator: " ")
            guard head.count == 2, let width = Double(head[1]) else { return nil }
            var paths: [[Character]] = []
            for part in parts.dropFirst() {
                let scanner = Scanner(string: String(part))
                var commands: [Character] = []
                while !scanner.isAtEnd {
                    guard let command = scanner.scanCharacter(), let count = count(of: command) else { return nil }
                    commands.append(command)
                    for _ in 0..<count {
                        guard let number = scanner.scanDouble() else { return nil }
                        frame.numbers.append(number)
                    }
                }
                paths.append(commands)
            }
            frame.layers.append(Layer(kind: String(head[0]), width: width, paths: paths))
        }
        return frame.layers.isEmpty ? nil : frame
    }
}
