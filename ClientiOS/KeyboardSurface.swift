import SanjayaInput
import SanjayaProtocol
import SwiftUI

/// The keyboard that is also a trackpad.
struct KeyboardSurface: UIViewRepresentable {
    let send: (Message) -> Void
    let isOn: Bool

    func makeUIView(context: Context) -> KeyboardView { KeyboardView(send) }

    func updateUIView(_ view: KeyboardView, context: Context) {
        view.send = send
        view.isOn = isOn
    }
}

final class KeyboardView: TouchSurface {
    private var keyboard = KeyboardLayout(size: .zero)
    private var drawn: (Set<Key>, Set<UInt16>) = ([], [])

    override init(_ send: @escaping (Message) -> Void) {
        super.init(send)
        contentMode = .redraw
        accessibilityLabel = "Mac keyboard and trackpad"
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let new = KeyboardLayout(size: bounds.size)
        // Turning or folding the phone moves the keys away from under the fingers.
        if new.keys.first?.frame != keyboard.keys.first?.frame { letGo() }
        keyboard = new
        setNeedsDisplay()
    }

    override func key(at point: CGPoint) -> Key? { keyboard.key(at: point) }

    override func changed(_ outputs: [TouchReader.Output]) {
        // Drawing every key takes time that the next touch would wait for.
        let new = (reader.pressed, reader.heldModifiers)
        if new != drawn {
            drawn = new
            setNeedsDisplay()
        }
    }

    // MARK: Drawing

    override func draw(_ rect: CGRect) {
        let pressed = reader.pressed
        for placed in keyboard.keys {
            let key = placed.key
            let usage = key.usage ?? 0
            let isDown = pressed.contains(key) || reader.heldModifiers.contains(usage)
            (isDown ? UIColor.systemIndigo : UIColor(white: key.isModifier ? 0.13 : 0.18, alpha: 1)).setFill()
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
