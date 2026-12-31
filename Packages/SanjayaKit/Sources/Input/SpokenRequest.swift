import Foundation

/// Makes what was said easier for Skyfall. It does "close Notes" at once, but not "Hey Sanjaya, close Notes", and it has no
/// word order for Hindi or Telugu, where the verb comes last: "notes close karo".
public enum SpokenRequest {
    /// Apps that people ask for before they are open.
    public static let commonApps = [
        "Notes", "Safari", "Chrome", "Finder", "Mail", "Messages", "Calendar", "Reminders", "Photos", "Music", "Maps", "Terminal",
        "Preview", "Calculator", "WhatsApp", "Slack",
    ]
    private static let greetings: Set = ["hey", "hi", "hello", "ok", "okay", "हे", "हाय", "अरे", "హే", "హాయ్"]
    private static let names: Set = ["sanjay", "sanjaya", "sanjai", "संजय", "संजया", "సంజయ", "సంజయ్", "సంజయా"]
    private static let verbs: [String: Set<String>] = [
        "open": ["open", "kholo", "khol", "खोलो", "खोल", "खोलें", "ओपन", "ఓపెన్", "తెరువు", "తెరవండి", "తెరవు"],
        "close": [
            "close", "band", "bandh", "बंद", "बन्द", "क्लोज", "क्लोज़", "క్లోజ్", "మూసెయ్యి", "మూసేయి", "మూసేయ్", "మూసివేయి", "మూసెయ్",
        ],
    ]
    private static let helpers: Set = [
        "karo", "kar", "do", "kardo", "करो", "कर", "दो", "कर दो", "करें", "करिए", "कीजिए", "दीजिए", "cheyyi", "cheyi", "chey",
        "cheyandi", "చెయ్యి", "చేయి", "చేయ", "చేయ్", "చెయ్", "చేయండి", "చెయ్యండి",
    ]
    private static let extras: Set = ["app", "ko", "को", "ऐप", "యాప్", "ని", "ను"]

    public static func tidied(_ said: String, apps: [String]) -> String {
        var words = said.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.count > 1, greetings.contains(plain(words[0])), names.contains(plain(words[1])) {
            words.removeFirst(2)
        } else if let first = words.first, names.contains(plain(first)) {
            words.removeFirst()
        }
        guard !words.isEmpty else { return said }
        return verbFirst(words.map(plain), apps: apps + commonApps) ?? words.joined(separator: " ")
    }

    /// "notes close karo" is "close Notes". Only for an app that is known, so nothing else changes its meaning.
    private static func verbFirst(_ words: [String], apps: [String]) -> String? {
        for after in 0...2 where words.count >= after + 2 {
            let end = words.suffix(after)
            // An English recognizer writes "karo" and "cheyyi" in many ways.
            let isMisheard = after == 1 && end.allSatisfy { $0.count <= 5 && "ckgj".contains($0.prefix(1)) }
            guard end.allSatisfy(helpers.contains) || isMisheard else { continue }
            let verb = words[words.count - 1 - after]
            guard let action = verbs.first(where: { $0.value.contains(verb) })?.key else { continue }
            let name = words.dropLast(after + 1).filter { !extras.contains($0) }.joined(separator: " ")
            return app(called: name, in: apps).map { "\(action) \($0)" }
        }
        return nil
    }

    private static func app(called name: String, in apps: [String]) -> String? {
        guard !name.isEmpty else { return nil }
        if let same = apps.first(where: { plain($0) == name }) { return same }
        // In its own script a name is compared by its consonants: नोट्स is n-t-s, like Notes.
        guard !name.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        let sound = consonants(name)
        let close = apps.filter { consonants($0) == sound }
        return sound.count > 1 && Set(close).count == 1 ? close[0] : nil
    }

    private static func plain(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters).precomposedStringWithCanonicalMapping
    }

    private static func consonants(_ name: String) -> String {
        let latin = (name.applyingTransform(.toLatin, reverse: false) ?? name).lowercased()
            .precomposedStringWithCanonicalMapping.replacingOccurrences(of: "ṁ", with: "n")
            .folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "ph", with: "f")
        let same: [Character: Character] = ["c": "k", "q": "k", "z": "s", "w": "v"]
        var sound = ""
        for letter in latin where letter.isASCII && letter.isLetter && !"aeiouyh".contains(letter) {
            let letter = same[letter] ?? letter
            if sound.last != letter { sound.append(letter) }
        }
        return sound
    }
}
