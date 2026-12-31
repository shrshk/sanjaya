import SanjayaInput
import SanjayaProtocol
import UIKit

/// Feeds touches to a `TouchReader`, which makes all the decisions, and sends what comes out.
/// The keyboard and the trackpad add what is under a finger and how it looks.
class TouchSurface: UIView {
    var send: (Message) -> Void
    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            alpha = isOn ? 1 : 0.4
            // The Mac has let go of everything by itself when the session ended.
            if !isOn { letGo() }
        }
    }

    var reader = TouchReader()
    private var numbers: [ObjectIdentifier: Int] = [:]
    private var nextNumber = 0
    private var timer: CADisplayLink?
    private let tick = UIImpactFeedbackGenerator(style: .light)
    private let grab = UIImpactFeedbackGenerator(style: .heavy)

    init(_ send: @escaping (Message) -> Void) {
        self.send = send
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .black
        alpha = 0.4
        isAccessibilityElement = true
        accessibilityTraits = .allowsDirectInteraction
        NotificationCenter.default.addObserver(
            self, selector: #selector(letGo), name: UIApplication.willResignActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    /// Keeps the system's three-finger undo and copy gestures away from ours.
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

    func key(at point: CGPoint) -> Key? { nil }
    func zoom(_ factor: CGFloat) {}
    func flip() {}
    /// Called after every touch, with what came out of it.
    func changed(_ outputs: [TouchReader.Output]) {}

    @objc func letGo() {
        numbers = [:]
        perform(reader.reset())
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isOn else { return }
        tick.prepare()
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            nextNumber += 1
            numbers[ObjectIdentifier(touch)] = nextNumber
            let point = touch.location(in: self)
            perform(reader.began(nextNumber, at: point, on: key(at: point), time: touch.timestamp))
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
            case .zoom(let factor): zoom(factor)
            case .flip: flip()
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
        changed(outputs)
    }

    // Touch times and this one are both seconds since the device started.
    @objc private func timePassed() { perform(reader.advance(to: CACurrentMediaTime())) }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { letGo() }
    }
}
