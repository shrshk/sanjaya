import SanjayaProtocol
import UIKit

/// The Mac's pointer, drawn here. It moves with the finger at once, and the Mac's word replaces the guess when it has caught
/// up with every move that was sent.
@MainActor
final class Pointer {
    let layer = CALayer()
    /// Where the picture is, in the coordinates of the layer around this one.
    var picture = CGRect.zero { didSet { if picture != oldValue { draw() } } }
    /// The pointer went somewhere, from 0, 0 to 1, 1 on the picture.
    var onMove: ((CGPoint) -> Void)?
    var spot: CGPoint? { place.map { CGPoint(x: CGFloat($0.x / $0.displayWidth), y: CGFloat($0.y / $0.displayHeight)) } }
    private var shape: CursorShape?
    private var place: CursorPlace?
    private var moves: UInt32 = 0

    init() {
        layer.isHidden = true
        layer.contentsGravity = .resize
    }

    func reset() {
        (shape, place, moves) = (nil, nil, 0)
        draw()
    }

    func sending(_ message: Message) {
        switch message {
        case .pointerMove(let dx, let dy):
            moves &+= 1
            if let place { move(x: place.x + dx, y: place.y + dy) }
        case .pointerTo(let x, let y):
            moves &+= 1
            if let place { move(x: x * place.displayWidth, y: y * place.displayHeight) }
        default: break
        }
    }

    func take(_ new: CursorShape) {
        guard let image = UIImage(data: new.png)?.cgImage else { return }
        shape = new
        layer.contents = image
        draw()
    }

    func take(_ new: CursorPlace) {
        guard new.moves == moves, new.displayWidth > 0, new.displayHeight > 0 else { return }
        place = new
        draw()
        if let spot { onMove?(spot) }
    }

    private func move(x: Float, y: Float) {
        guard let old = place else { return }
        // The Mac keeps the pointer on its display in the same way.
        place?.x = min(max(x, 0), old.displayWidth - 1)
        place?.y = min(max(y, 0), old.displayHeight - 1)
        draw()
        if let spot { onMove?(spot) }
    }

    private func draw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let shape, let place, picture.width > 0 else {
            layer.isHidden = true
            return
        }
        let scale = picture.width / CGFloat(place.displayWidth)
        layer.isHidden = false
        layer.frame = CGRect(
            x: picture.minX + CGFloat(place.x - shape.hotX) * scale, y: picture.minY + CGFloat(place.y - shape.hotY) * scale,
            width: CGFloat(shape.width) * scale, height: CGFloat(shape.height) * scale)
    }
}
