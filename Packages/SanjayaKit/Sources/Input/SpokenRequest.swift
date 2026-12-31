import Foundation

/// Takes a greeting off what was said: "Hey Sanjaya, close Notes" is "close Notes". Skyfall gets everything else as it was
/// said. The name alone stays, because a request can begin with a person: "Sanjay ko message bhejo".
public enum SpokenRequest {
    private static let greetings: Set = ["hey", "hi", "hello", "ok", "okay", "हे", "हाय", "अरे", "హే", "హాయ్"]
    private static let names: Set = ["sanjay", "sanjaya", "sanjai", "संजय", "संजया", "సంజయ", "సంజయ్", "సంజయా"]

    public static func withoutGreeting(_ said: String) -> String {
        let words = said.split(whereSeparator: \.isWhitespace)
        guard words.count > 2, greetings.contains(plain(words[0])), names.contains(plain(words[1])) else { return said }
        return String(said[words[2].startIndex...])
    }

    private static func plain(_ word: Substring) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters).precomposedStringWithCanonicalMapping
    }
}
