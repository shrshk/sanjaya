import CoreGraphics
import Testing
@testable import SanjayaInput

/// Closed, open and upright, open and sideways, iPad both ways, and an iPhone on its side.
@Test(arguments: [
    CGSize(width: 440, height: 660), CGSize(width: 690, height: 920), CGSize(width: 920, height: 690),
    CGSize(width: 820, height: 1180), CGSize(width: 1180, height: 820), CGSize(width: 850, height: 400),
])
func bothPartsAlwaysHaveRoom(space: CGSize) {
    let picture = SessionLayout.pictureHeight(in: space)
    #expect(picture >= min(space.width * 0.65, space.height / 2))
    #expect(space.height - picture >= min(SessionLayout.controls, space.height / 2))
}
