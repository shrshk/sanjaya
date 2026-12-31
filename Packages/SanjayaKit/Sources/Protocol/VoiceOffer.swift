/// Voice is off until somebody turns it on at the host, and every language but English is one more choice, because each needs
/// models in memory. English needs nothing: the phone's own recognition writes it down.
public struct VoiceOffer: Equatable, Sendable {
    public var isOn: Bool
    /// Besides English.
    public var languages: Set<SpokenLanguage>

    public init(isOn: Bool = false, languages: Set<SpokenLanguage> = []) {
        self.isOn = isOn
        self.languages = languages
    }

    /// What is left of a choice on this host: nothing without the assistant, and only English without the translator.
    public func possible(hasAssistant: Bool, canTranslate: Bool) -> VoiceOffer {
        guard isOn, hasAssistant else { return VoiceOffer() }
        return VoiceOffer(isOn: true, languages: canTranslate ? languages : [])
    }

    /// The stored and sent form: bit 0 is voice itself, then one bit for each language.
    public var bits: UInt8 { languages.reduce(isOn ? 1 : 0) { $0 | 2 << $1.rawValue } }

    public init(bits: UInt8) {
        self.init(isOn: bits & 1 == 1, languages: Set(SpokenLanguage.allCases.filter { bits & 2 << $0.rawValue != 0 }))
    }
}
