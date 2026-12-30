import SanjayaInput
import SanjayaProtocol
import SwiftUI

/// The keyboard that is also the trackpad. All decisions are in `TouchReader`; this feeds it touches and draws the keys.
struct KeyboardSurface: UIViewRepresentable {
    let send: (Message) -> Void
    let isOn: Bool

    func makeUIView(context: Context) -> KeyboardView { KeyboardView(send) }

    func updateUIView(_ view: KeyboardView, context: Context) {
        view.send = send
        view.isOn = isOn
    }
}

final class KeyboardView: UIView {
    var send: (Message) -> Void
    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            alpha = isOn ? 1 : 0.4
            // The Mac has let go of everything by itself when the session ended.
            if !isOn { perform(reader.reset()) }
        }
    }

    private var reader = TouchReader()
    private var keyboard = KeyboardLayout(size: .zero)
    private var numbers: [ObjectIdentifier: Int] = [:]
    private var nextNumber = 0
    private var timer: CADisplayLink?
    private var drawn: (Set<Key>, Set<UInt16>) = ([], [])
    private let tick = UIImpactFeedbackGenerator(style: .light)
    private let grab = UIImpactFeedbackGenerator(style: .heavy)

    init(_ send: @escaping (Message) -> Void) {
        self.send = send
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .black
        contentMode = .redraw
        alpha = 0.4
        isAccessibilityElement = true
        accessibilityLabel = "Mac keyboard and trackpad"
        accessibilityTraits = .allowsDirectInteraction
        NotificationCenter.default.addObserver(
            self, selector: #selector(letGo), name: UIApplication.willResignActiveNotification, object: nil)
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

    @objc private func letGo() {
        numbers = [:]
        perform(reader.reset())
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isOn else { return }
        tick.prepare()
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            nextNumber += 1
            numbers[ObjectIdentifier(touch)] = nextNumber
            let point = touch.location(in: self)
            perform(reader.began(nextNumber, at: point, on: keyboard.key(at: point), time: touch.timestamp))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let number = numbers[ObjectIdentifier(touch)] else { continue }
            perform(reader.moved(number, to: touch.location(in: self), time: touch.timestamp))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let number = numbers.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            perform(reader.ended(number, time: touch.timestamp))
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { letGo() }

    private func perform(_ outputs: [TouchReader.Output]) {
        for output in outputs {
            switch output {
            case .send(let message): send(message)
            case .tick: tick.impactOccurred()
            case .grab: grab.impactOccurred()
            }
        }
        if reader.needsTime, timer == nil {
            let timer = CADisplayLink(target: self, selector: #selector(timePassed))
            timer.add(to: .main, forMode: .common)
            self.timer = timer
        } else if !reader.needsTime {
            timer?.invalidate()
            timer = nil
        }
        // Drawing every key takes time that the next touch would wait for.
        let new = (reader.pressed, reader.heldModifiers)
        if new != drawn {
            drawn = new
            setNeedsDisplay()
        }
    }

    // Touch times and this one are both seconds since the device started.
    @objc private func timePassed() { perform(reader.advance(to: CACurrentMediaTime())) }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { letGo() }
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
