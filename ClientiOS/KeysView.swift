import SanjayaInput
import UIKit

/// Draws the keys. The touches go to `ControlView`.
final class KeysView: UIView {
    /// Shows only modifiers that are down. This one stays when the others fade.
    private let onlyHeld: Bool
    private var keyboard = KeyboardLayout(size: .zero)
    private var pressed: Set<Key> = []
    private var held: Set<UInt16> = []

    init(onlyHeld: Bool) {
        self.onlyHeld = onlyHeld
        super.init(frame: .zero)
        isOpaque = false
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        keyboard = KeyboardLayout(size: bounds.size)
        setNeedsDisplay()
    }

    /// A little beside the keys still means the nearest one.
    func key(at point: CGPoint) -> Key? {
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        return keyboard.key(at: CGPoint(x: min(max(point.x, 0), bounds.width - 1), y: min(max(point.y, 0), bounds.height - 1)))
    }

    func show(pressed: Set<Key>, held: Set<UInt16>) {
        // Drawing every key takes time that the next touch would wait for.
        guard held != self.held || (!onlyHeld && pressed != self.pressed) else { return }
        self.pressed = pressed
        self.held = held
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        for placed in keyboard.keys {
            let key = placed.key
            let isHeld = key.usage.map(held.contains) ?? false
            if onlyHeld, !isHeld { continue }
            let isDown = isHeld || pressed.contains(key)
            (isDown ? UIColor.systemIndigo : UIColor(white: key.isModifier ? 0.2 : 0.26, alpha: 1)).setFill()
            let frame = placed.frame.insetBy(dx: 2, dy: 2)
            UIBezierPath(roundedRect: frame, cornerRadius: 6).fill()
            let size = min(frame.height * 0.4, key.label.count > 2 ? 12 : 19)
            if let upper = key.upper {
                draw(upper, in: frame.offsetBy(dx: 0, dy: -frame.height * 0.2), size: size * 0.8, color: .lightGray)
                draw(key.label, in: frame.offsetBy(dx: 0, dy: frame.height * 0.18), size: size, color: .white)
            } else {
                draw(key.label, in: frame, size: size, color: .white)
            }
        }
    }

    private func draw(_ text: String, in frame: CGRect, size: CGFloat, color: UIColor) {
        let text = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color])
        let needed = text.size()
        text.draw(at: CGPoint(x: frame.midX - needed.width / 2, y: frame.midY - needed.height / 2))
    }
}
