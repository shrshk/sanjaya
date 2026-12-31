import Foundation

/// Takes a greeting off what was said: "Hey Sanjaya, close Notes" is "close Notes". Skyfall gets everything else as it was
/// said. Words of a language belong in Skyfall, not here.
public enum SpokenRequest {
    private static let greetings: Set = ["hey", "hi", "hello", "ok", "okay", "हे", "हाय", "अरे", "హే", "హాయ్"]
    private static let names: Set = ["sanjay", "sanjaya", "sanjai", "संजय", "संजया", "సంజయ", "సంజయ్", "సంజయా"]

    public static func withoutGreeting(_ said: String) -> String {
        let words = said.split(whereSeparator: \.isWhitespace)
        var greeting = 0
        if words.count > 1, greetings.contains(plain(words[0])), names.contains(plain(words[1])) {
            greeting = 2
        } else if let first = words.first, names.contains(plain(first)) {
            greeting = 1
        }
        guard greeting > 0, words.count > greeting else { return said }
        return String(said[words[greeting].startIndex...])
    }

    private static func plain(_ word: Substring) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters).precomposedStringWithCanonicalMapping
    }
}
