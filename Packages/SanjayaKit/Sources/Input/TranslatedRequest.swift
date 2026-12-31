import Foundation

/// What a translated request looks like, and whether it can be trusted.
public enum TranslatedRequest {
    /// One line, without the full stop that speech recognition puts at the end: the model made "Close the notes.p." of one.
    static func asked(_ request: String) -> String {
        let line = request.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(line.reversed().drop { " .।,'’\"”".contains($0) }.reversed())
    }

    /// The model writes "Don 't close it ." and marks what it does not know with "<unk>".
    static func tidied(_ english: String) -> String {
        var text = english.replacingOccurrences(of: "<unk>", with: "").replacingOccurrences(of: "⋅", with: "")
        text = text.replacing(/\s+(['’]\w)/) { String($0.1) }
        text = text.replacing(/\s+([.,?!])/) { String($0.1) }
        text = text.replacing(/"\s*(.*?)\s*"/) { "\"\($0.1)\"" }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// False when the request says not to do something and the English does not. The model loses the "not" of some Telugu
    /// verbs: "నోట్స్ మూయకు" (do not close Notes) became "Close Notes". Doing the opposite is worse than asking again, so
    /// this errs on that side.
    public static func keepsNot(_ request: String, in english: String) -> Bool {
        if english.contains(/(?i)\b(not|never|no|without|avoid|stop|cannot)\b|n['’]t\b/) { return true }
        let words = request.precomposedStringWithCanonicalMapping.lowercased()
            .split { $0.isWhitespace || $0.isPunctuation || $0 == "।" }.map { String($0).replacingOccurrences(of: "\u{200C}", with: "") }
        if !Set(words).isDisjoint(with: ["मत", "न", "ना", "नहीं", "नही", "mat", "nahi", "nahin", "వద్దు", "కాదు", "vaddu"]) { return false }
        // A Telugu verb comes last and carries the "not" in its ending.
        guard let verb = words.last?.unicodeScalars else { return true }
        return !["కు", "కండి", "వద్దు", "ొద్దు", "కూడదు"].contains { String(verb).utf8.reversed().starts(with: $0.utf8.reversed()) }
    }
}
