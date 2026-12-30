import SanjayaInput
import SanjayaProtocol
import SwiftUI

/// A plain trackpad. Light follows each finger, and a click sends out a ring.
struct TrackpadSurface: UIViewRepresentable {
    let send: (Message) -> Void
    let isOn: Bool

    func makeUIView(context: Context) -> TrackpadView { TrackpadView(send) }

    func updateUIView(_ view: TrackpadView, context: Context) {
        view.send = send
        view.isOn = isOn
    }
}

final class TrackpadView: TouchSurface {
    private let pad = CAGradientLayer()
    private var lights: [ObjectIdentifier: CALayer] = [:]
    private var lastPlace = CGPoint.zero
    private static let color = UIColor.systemIndigo

    override init(_ send: @escaping (Message) -> Void) {
        super.init(send)
        accessibilityLabel = "Mac trackpad"
        pad.colors = [UIColor(white: 0.17, alpha: 1).cgColor, UIColor(white: 0.11, alpha: 1).cgColor]
        pad.borderColor = UIColor(white: 1, alpha: 0.1).cgColor
        pad.borderWidth = 1
        pad.cornerRadius = 22
        pad.cornerCurve = .continuous
        pad.masksToBounds = true
        layer.addSublayer(pad)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        withoutAnimation { pad.frame = bounds.insetBy(dx: 10, dy: 8) }
    }

    // MARK: Light

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if isOn {
            for touch in touches {
                let light = Self.light()
                lights[ObjectIdentifier(touch)] = light
                withoutAnimation {
                    light.position = place(of: touch)
                    pad.addSublayer(light)
                }
                animate(light, "opacity", from: 0, to: 1, seconds: 0.12)
                if !UIAccessibility.isReduceMotionEnabled { animate(light, "transform.scale", from: 0.5, to: 1, seconds: 0.18) }
            }
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        withoutAnimation {
            for touch in touches { lights[ObjectIdentifier(touch)]?.position = place(of: touch) }
        }
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            lastPlace = place(of: touch)
            if let light = lights.removeValue(forKey: ObjectIdentifier(touch)) { fade(light) }
        }
        super.touchesEnded(touches, with: event)
    }

    override func letGo() {
        lights.values.forEach(fade)
        lights = [:]
        super.letGo()
    }

    override func changed(_ outputs: [TouchReader.Output]) {
        if outputs.contains(.tick) { ring(at: lastPlace) }
        // Holding has taken hold of something: the light stays bigger until the finger lifts.
        if outputs.contains(.grab) { lights.values.forEach { $0.setValue(1.35, forKeyPath: "transform.scale") } }
    }

    private func place(of touch: UITouch) -> CGPoint { layer.convert(touch.location(in: self), to: pad) }

    private static func light() -> CALayer {
        let light = CAGradientLayer()
        light.type = .radial
        light.startPoint = CGPoint(x: 0.5, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 1)
        light.colors = [0.75, 0.25, 0].map { color.withAlphaComponent($0).cgColor }
        light.locations = [0, 0.4, 1]
        light.bounds = CGRect(x: 0, y: 0, width: 150, height: 150)
        return light
    }

    private func fade(_ light: CALayer) {
        CATransaction.begin()
        CATransaction.setCompletionBlock { light.removeFromSuperlayer() }
        animate(light, "opacity", from: 1, to: 0, seconds: 0.35)
        CATransaction.commit()
    }

    private func ring(at place: CGPoint) {
        let ring = CALayer()
        ring.bounds = CGRect(x: 0, y: 0, width: 110, height: 110)
        ring.cornerRadius = 55
        ring.borderWidth = 2
        ring.borderColor = Self.color.cgColor
        withoutAnimation {
            ring.position = place
            pad.addSublayer(ring)
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        animate(ring, "opacity", from: 0.9, to: 0, seconds: 0.4)
        if !UIAccessibility.isReduceMotionEnabled { animate(ring, "transform.scale", from: 0.3, to: 1, seconds: 0.4) }
        CATransaction.commit()
    }

    private func animate(_ layer: CALayer, _ path: String, from: Double, to: Double, seconds: Double) {
        withoutAnimation { layer.setValue(to, forKeyPath: path) }
        let animation = CABasicAnimation(keyPath: path)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = seconds
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(animation, forKey: path)
    }

    private func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
