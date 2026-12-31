import Carbon.HIToolbox
@testable import SanjayaInput
import Testing

@Test func everyKeyOnTheKeyboardHasItsOwnMacKey() {
    let usages = Set([(750, false), (400, false), (400, true)].flatMap { width, isFlipped in
        KeyboardLayout(size: .init(width: width, height: 300), isFlipped: isFlipped).keys.compactMap(\.key.usage)
    })
    let codes = usages.compactMap(MacKeyCodes.code)
    #expect(codes.count == usages.count)
    #expect(Set(codes).count == codes.count)
}

@Test(arguments: [
    (0x04, kVK_ANSI_A), (0x0F, kVK_ANSI_L), (0x1D, kVK_ANSI_Z), (0x22, kVK_ANSI_5), (0x23, kVK_ANSI_6), (0x27, kVK_ANSI_0),
    (0x28, kVK_Return), (0x2C, kVK_Space), (0x31, kVK_ANSI_Backslash), (0x3E, kVK_F5), (0x45, kVK_F12), (0x4F, kVK_RightArrow),
    (0x52, kVK_UpArrow), (0xE3, kVK_Command), (0xE6, kVK_RightOption),
])
func keysMatchApplesNames(usage: Int, code: Int) {
    #expect(MacKeyCodes.code(for: UInt16(usage)) == UInt16(code))
}
