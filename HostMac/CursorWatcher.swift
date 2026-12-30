import AppKit
import SanjayaProtocol
import SanjayaTransport

/// Tells the phone what the pointer looks like and where it is, so that the phone can draw it without waiting for video.
@MainActor
final class CursorWatcher {
    private let link: Link
    private let injector: InputInjector
    private var timer: Timer?
    private var ticks = 0
    private var image: Data?
    private var place: CursorPlace?

    /// Nil when macOS does not say what the pointer looks like. Apple has announced that for a later version.
    init?(_ link: Link, _ injector: InputInjector) {
        guard NSCursor.currentSystem != nil else { return nil }
        self.link = link
        self.injector = injector
        look()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() { timer?.invalidate() }

    private func look() {
        if ticks % 3 == 0 { sendShape() }
        ticks += 1
        sendPlace()
    }

    private func sendShape() {
        guard let cursor = NSCursor.currentSystem else { return }
        let size = cursor.image.size
        var frame = CGRect(origin: .zero, size: size)
        // Twice the size in points is enough for a small screen.
        let hints: [NSImageRep.HintKey: Any] = [.ctm: AffineTransform(scale: 2)]
        guard let picture = cursor.image.cgImage(forProposedRect: &frame, context: nil, hints: hints),
              let pixels = picture.dataProvider?.data as Data?, pixels != image else { return }
        image = pixels
        guard let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]),
              png.count <= CursorShape.largestImage else { return }
        link.send(.cursorShape(CursorShape(
            hotX: Float(cursor.hotSpot.x), hotY: Float(cursor.hotSpot.y), width: Float(size.width), height: Float(size.height),
            png: png)))
    }

    private func sendPlace() {
        let known = injector.place
        let screen = CGDisplayBounds(CGMainDisplayID())
        // Just after a move the system may still say the old place.
        let isFresh = CACurrentMediaTime() - known.time < 0.2
        guard let point = isFresh ? known.point : CGEvent(source: nil)?.location else { return }
        let new = CursorPlace(
            x: Float(point.x - screen.minX), y: Float(point.y - screen.minY), displayWidth: Float(screen.width),
            displayHeight: Float(screen.height), moves: known.moves)
        guard new != place else { return }
        place = new
        link.send(.cursorPlace(new))
    }
}
