import CoreGraphics
import SanjayaInput
import Testing

/// A 600 by 400 picture in a view with room at its sides.
private func zoomed() -> PictureZoom {
    var zoom = PictureZoom()
    zoom.fit(CGRect(x: 100, y: 0, width: 600, height: 400), in: CGRect(x: 0, y: 0, width: 800, height: 400))
    return zoom
}

@Test func thePointBetweenTheFingersStays() {
    var zoom = zoomed()
    zoom.zoom(by: 2, at: CGPoint(x: 400, y: 100))
    #expect(zoom.frame == CGRect(x: -200, y: -100, width: 1200, height: 800))
}

@Test func zoomingStopsAtTheWholePictureAndAtFiveTimes() {
    var zoom = zoomed()
    zoom.zoom(by: 100, at: CGPoint(x: 400, y: 200))
    #expect(zoom.scale == 5)
    zoom.zoom(by: 0.001, at: CGPoint(x: 0, y: 0))
    #expect(zoom.frame == CGRect(x: 100, y: 0, width: 600, height: 400))
}

@Test func noGapOpensAtTheEdges() {
    var zoom = zoomed()
    zoom.zoom(by: 2, at: CGPoint(x: 400, y: 200))
    zoom.pan(by: CGPoint(x: 5000, y: -5000))
    #expect(zoom.frame == CGRect(x: 0, y: -400, width: 1200, height: 800))
}

@Test func thePointerIsKeptInView() {
    var zoom = zoomed()
    zoom.zoom(by: 4, at: CGPoint(x: 400, y: 200))
    let before = zoom.frame
    zoom.reveal(CGPoint(x: 0.5, y: 0.5))
    #expect(zoom.frame == before)
    zoom.reveal(CGPoint(x: 1, y: 0))
    #expect(zoom.frame.maxX == 800 && zoom.frame.minY == 0)
}

@Test func foldingKeepsWhatWasInTheMiddle() {
    var zoom = zoomed()
    zoom.zoom(by: 4, at: CGPoint(x: 400, y: 200))
    zoom.pan(by: CGPoint(x: 240, y: 160))
    zoom.fit(CGRect(x: 0, y: 0, width: 300, height: 200), in: CGRect(x: 0, y: 0, width: 300, height: 200))
    #expect(abs((150 - zoom.frame.minX) / zoom.frame.width - 0.4) < 0.001)
    #expect(abs((100 - zoom.frame.minY) / zoom.frame.height - 0.4) < 0.001)
}

@Test func onlyAZoomedPictureIsCut() {
    var zoom = zoomed()
    #expect(!zoom.isCut)
    zoom.zoom(by: 1.2, at: CGPoint(x: 400, y: 200))
    #expect(zoom.isCut)
}
