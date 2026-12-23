/// "115 kg × 5" in the parts of the scoreboard: numbers are large, units and words are small.
/// Together the parts are the whole text again, so VoiceOver reads what it always did.
public func boardParts(_ value: String) -> [(text: String, isNumber: Bool)] {
    value.split(separator: " ", omittingEmptySubsequences: false).enumerated().map { index, word in
        ((index == 0 ? "" : " ") + word, word.contains(where: \.isNumber))
    }
}
