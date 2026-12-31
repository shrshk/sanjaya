import Testing
@testable import SanjayaProtocol

@Test func voiceIsOffUntilChosen() {
    #expect(VoiceOffer(bits: 0) == VoiceOffer())
    #expect(!VoiceOffer().possible(hasAssistant: true, canTranslate: true).isOn)
}

@Test(arguments: [VoiceOffer(isOn: true), VoiceOffer(isOn: true, languages: [.telugu]), VoiceOffer(isOn: false, languages: [.hindi, .telugu])])
func aChoiceIsKept(choice: VoiceOffer) { #expect(VoiceOffer(bits: choice.bits) == choice) }

@Test func nothingIsOfferedThatCannotWork() {
    let choice = VoiceOffer(isOn: true, languages: [.hindi])
    #expect(choice.possible(hasAssistant: true, canTranslate: true) == choice)
    #expect(choice.possible(hasAssistant: false, canTranslate: true) == VoiceOffer())
    #expect(choice.possible(hasAssistant: true, canTranslate: false) == VoiceOffer(isOn: true))
    #expect(VoiceOffer(isOn: false, languages: [.hindi]).possible(hasAssistant: true, canTranslate: true) == VoiceOffer())
}
