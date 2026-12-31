import CoreGraphics
import Testing
@testable import SanjayaInput

/// Closed, open and upright, open and sideways, iPad both ways, and an iPhone on its side.
@Test(arguments: [
    CGSize(width: 440, height: 660), CGSize(width: 690, height: 920), CGSize(width: 920, height: 690),
    CGSize(width: 820, height: 1180), CGSize(width: 1180, height: 820), CGSize(width: 850, height: 400),
])
func bothPartsAlwaysHaveRoom(space: CGSize) {
    let pad = SessionLayout.padHeight(in: space), picture = space.height - SessionLayout.bar - pad
    #expect(pad >= min(SessionLayout.pad, space.height / 2 - SessionLayout.bar))
    #expect(picture >= min(space.width * 0.65, space.height / 2) - 0.001)
}
