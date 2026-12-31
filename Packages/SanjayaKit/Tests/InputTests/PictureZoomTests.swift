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

/// The pad covers the lower half of a view that the picture fills.
private func covered() -> PictureZoom {
    var zoom = PictureZoom()
    let whole = CGRect(x: 0, y: 0, width: 600, height: 400)
    zoom.fit(whole, in: whole)
    zoom.fit(whole, in: CGRect(x: 0, y: 0, width: 600, height: 200))
    return zoom
}

@Test func thePictureKeepsItsSizeWhenThePadCoversSomeOfIt() {
    var zoom = covered()
    #expect(zoom.frame.size == CGSize(width: 600, height: 400) && zoom.isCut)
    zoom.reveal(CGPoint(x: 0.5, y: 1))
    #expect(zoom.frame.maxY == 200)
    zoom.reveal(CGPoint(x: 0.5, y: 0))
    #expect(zoom.frame.minY == 0)
}

@Test func allOfThePictureCanBeSeenAboveThePad() {
    var zoom = covered()
    zoom.zoom(by: 0.01, at: CGPoint(x: 300, y: 100))
    #expect(zoom.frame == CGRect(x: 150, y: 0, width: 300, height: 200) && !zoom.isCut)
    let whole = CGRect(x: 0, y: 0, width: 600, height: 400)
    zoom.fit(whole, in: whole)
    #expect(zoom.frame == whole)
}
