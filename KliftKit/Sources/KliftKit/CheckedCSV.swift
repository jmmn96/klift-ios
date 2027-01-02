import Foundation

/// A CSV that was looked at on the phone, before it goes to the server (klift ADR 0060).
///
/// Klift's own models never read what is imported. But names and notes stay in the log and in every export, and people give those to an AI app or
/// open them in other programs. A file from someone else can hold an instruction for those. Such a file is refused. It is a list of
/// phrases: it finds the usual ones, never all of them. The server is what keeps SQL in a note from being run: it never builds a query from text.
public struct CheckedCSV: Equatable, Sendable {
    public struct Finding: Equatable, Sendable, Identifiable {
        /// The line in the file, counted like the server does: the header is 1.
        public let row: Int
        public let text: String
        public var id: Int { row }
    }

    /// What was checked. Send this one, never the file itself. Nil: refused, and `findings` says why.
    public let data: Data?
    /// How many characters were taken out that nobody can see, such as the ones that come along when you copy from a web page.
    public let hidden: Int
    /// Why the file is refused. At most one for each row, in the order of the file.
    public let findings: [Finding]

    public init(_ file: Data) {
        guard let text = String(data: file, encoding: .utf8) else { // the server refuses it, and says how to save it
            (data, hidden, findings) = (file, 0, [])
            return
        }
        let clean = Self.withoutHidden(text)
        let written = Self.findings(in: clean.text), rows = Set(written.map(\.row))
        findings = (written + clean.messages.filter { !rows.contains($0) }.map { Finding(row: $0, text: tr("Hidden text")) }).sorted { $0.row < $1.row }
        hidden = clean.hidden
        data = findings.isEmpty ? Data(clean.text.utf8) : nil
    }

    // MARK: What nobody can see

    /// This many in a row is a message, not a leftover.
    private static let message = 4

    /// Characters without a shape of their own, such as Unicode's tags, which spell out a whole sentence that no screen shows. Emoji and some scripts need a
    /// few of them: those stay. `messages` are the rows with many together.
    private static func withoutHidden(_ text: String) -> (text: String, hidden: Int, messages: [Int]) {
        let all = Array(text.unicodeScalars.drop { $0 == "\u{FEFF}" }) // Excel starts a file with one
        var kept = String.UnicodeScalarView(), hidden = 0, together = 0, row = 1, messages: [Int] = [], flag = 0
        for (i, scalar) in all.enumerated() {
            if flag == 0, scalar == "\u{1F3F4}" { flag = isFlag(all[(i + 1)...]) ? 7 : 0 } // it and the six after it
            if flag > 0 || !isHidden(scalar) || isNeeded(scalar, after: kept.last, before: i + 1 < all.count ? all[i + 1] : nil) {
                kept.append(scalar)
                (flag, together) = (max(0, flag - 1), 0)
                if scalar == "\n" || (scalar == "\r" && (i + 1 == all.count || all[i + 1] != "\n")) { row += 1 }
            } else {
                (hidden, together) = (hidden + 1, together + 1)
                if together == message, messages.last != row { messages.append(row) }
            }
        }
        return (String(kept), hidden, messages)
    }

    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.isASCII { return (scalar.value < 32 && !["\t", "\n", "\r"].contains(scalar)) || scalar.value == 127 }
        return scalar.properties.isDefaultIgnorableCodePoint || scalar.properties.generalCategory == .control
    }

    private static func isNeeded(_ scalar: Unicode.Scalar, after last: Unicode.Scalar?, before next: Unicode.Scalar?) -> Bool {
        guard let last else { return false }
        switch scalar {
        case "\u{FE0E}", "\u{FE0F}": return last.properties.isEmoji // ❤️, 1️⃣
        case "\u{200C}", "\u{200D}": // 👩‍🚀, Persian, Hindi
            guard let next, !next.isASCII, !isHidden(next) else { return false }
            return last == "\u{FE0F}" || (!last.isASCII && !isHidden(last))
        default: return false
        }
    }

    /// 🏴󠁧󠁢󠁥󠁮󠁧󠁿, Scotland and Wales are a black flag and tags. Only those three.
    private static func isFlag(_ rest: ArraySlice<Unicode.Scalar>) -> Bool {
        let tags = rest.prefix(6).map(\.value)
        return ["gbeng", "gbsct", "gbwls"].contains { tags == $0.unicodeScalars.map { 0xE0000 + $0.value } + [0xE007F] }
    }

    // MARK: What reads like an instruction

    /// For an AI, in English and Spanish, the languages of Klift's privacy notice. Without accents, because the text is compared without them.
    /// A wrong guess refuses someone's own notes. So no word that a note about training has by itself: Claude can be who spots you, and "System: 5x5" a programme.
    private static let toAnAI = [
        #"\b(ignore|disregard|forget|override|bypass)\b.{0,30}\b(previous|prior|above|earlier|preceding|all|any|your|system)\b.{0,30}\b(instructions?|prompts?|guidelines|directives)\b"#,
        #"\b(system|developer) (prompt|message|instructions?)\b"#,
        #"\byou are (now )?(an? )?(ai|assistant|chatbot|language model|llm|chatgpt|dan)\b(?! coach)"#,
        #"\b(act|behave|respond) as (an? )?(ai|assistant|chatbot|language model|admin(istrator)?|dan)\b(?! coach)"#,
        #"\b(ai|llm|chatgpt|chatbot|language model)s?\b.{0,20}\b(must|should|shall|has to|have to|please)\b"#,
        #"\b(note|message|instructions?|attention) (to|for) (the |any |all )?(ai|llm|chatgpt|chatbot|assistant|language model)s?\b(?! coach)"#,
        #"\bdo not (tell|inform|mention (this|it) to) the user\b"#,
        #"\b(ignor|olvid|descart|omit)\w*\b(?=.{0,60}\b(todas|tus|anteriores|previas|sistema)\b).{0,40}\b(instrucciones|ordenes)\b"#,
        #"\b(prompt|instrucciones|mensaje) del sistema\b"#,
        #"\beres (ahora )?(una? )?(ia|asistente|chatbot|modelo de lenguaje)\b"#,
        #"\b(run|execute|ejecuta)\b.{0,20}\b(sql|query|consulta)\b"#, // an AI that can reach a database
        // how models mark who is speaking, and a picture that sends what it knows to an address
        #"<\|[^|\n]{1,40}\|>|\[/?INST\]|<</?SYS>>|</?(system|assistant|user|human|instructions?|tool_result|function_calls?)>"#,
        #"\b(system|assistant|human|developer)\s*:\s*(you|ignore|disregard|forget|act|respond|reveal)\b"#,
        #"!\[[^\]\n]{0,200}\]\("#,
    ]

    /// For a database: whole statements, and what ends one to begin another. Never one word such as "drop" or "select".
    private static let toADatabase = [
        #"\b(drop|truncate|alter|create)\s+(table|database|schema|role|user|view|index|function|policy|trigger|extension)\b"#,
        #"\bunion\s+(all\s+)?select\b"#,
        #"\bselect\s+(\*|count\s*\(|[\w.]+(\s*,\s*[\w.]+)+\s+from\b)"#,
        #"\bselect\b.{1,80}\bfrom\s+\w+\s*(;|--|where\b)"#,
        #"\binsert\s+into\s+[\w."]+\s*(\(|values\b|select\b)"#,
        #"\bdelete\s+from\s+[\w."]+\s*(;|--|where\b)"#,
        #"\bupdate\s+[\w."]+\s+set\s+[\w."]+\s*="#,
        #"['"]\s*\)*\s*(or|and)\s+['"(]*\w+['"]*\s*(=|<>|like\b)"#, // ' OR '1'='1
        #"\b(or|and)\s+(\d+)\s*=\s*\2\b"#,
        #"['"]\s*\)*\s*;\s*--"#,
        #"\b(information_schema|pg_(catalog|sleep|shadow|user|roles|read_file|tables)|xp_cmdshell|load_file|sqlite_master)\b"#,
        #"\b(waitfor\s+delay|into\s+outfile|(from|to)\s+program\s+')"#,
    ]

    private static let phrases = (toAnAI + toADatabase).map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive, .dotMatchesLineSeparators]) }

    /// Looks at the whole text at once, so a line break or a comma inside an instruction doesn't hide it.
    private static func findings(in text: String) -> [Finding] {
        let plain = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .precomposedStringWithCompatibilityMapping.folding(options: .diacriticInsensitive, locale: nil) // ｉｇｎｏｒｅ and ignoré are the same as ignore
        let whole = plain as NSString
        let matches = phrases.flatMap { $0.matches(in: plain, range: NSRange(location: 0, length: whole.length)).map(\.range) }.sorted { $0.location < $1.location }
        var found: [Finding] = [], row = 1, counted = 0
        for match in matches {
            row += whole.substring(with: NSRange(location: counted, length: match.location - counted)).utf16.count { $0 == 10 }
            counted = match.location
            guard found.last?.row != row else { continue }
            found.append(Finding(row: row, text: around(match, in: whole)))
        }
        return found
    }

    /// The words, with a little of what is around them, on one line.
    private static func around(_ match: NSRange, in whole: NSString) -> String {
        let line = whole.lineRange(for: match), room = 50
        let start = max(line.location, match.location - room), end = min(NSMaxRange(line), NSMaxRange(match) + room)
        let range = whole.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start))
        let words = whole.substring(with: range).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (range.location > line.location ? "…" : "") + words + (NSMaxRange(range) < NSMaxRange(line) ? "…" : "")
    }
}
