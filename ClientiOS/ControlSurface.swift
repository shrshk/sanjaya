import SanjayaInput
import SanjayaProtocol
import SwiftUI

/// The trackpad and the keyboard in one place. The keys fade away when a finger moves the pointer and come back when
/// there is something to type into. On the bare trackpad light follows each finger, and a click sends out a ring.
struct ControlSurface: UIViewRepresentable {
    let model: ClientModel
    let isOn: Bool
    let showsKeys: Bool

    func makeUIView(context: Context) -> ControlView { ControlView(model) }

    func updateUIView(_ view: ControlView, context: Context) {
        view.isOn = isOn
        view.showsKeys = showsKeys
    }
}

final class ControlView: TouchSurface {
    var showsKeys = false {
        didSet {
            guard showsKeys != oldValue else { return }
            if showsKeys { keys.isFlipped = false }
            glow.fade("opacity", from: showsKeys ? 1 : 0, to: showsKeys ? 0 : 1, seconds: 0.2)
            // They go from under the finger that points, and come from the space bar.
            let origin = showsKeys ? CGPoint(x: keys.bounds.midX, y: keys.bounds.maxY) : pad.convert(lastPlace, to: keys.layer)
            keys.setShown(showsKeys, from: origin)
        }
    }

    private let model: ClientModel
    private let keys = KeysView()
    private let pad = CAGradientLayer()
    private let glow = CALayer()
    /// Very faint, like the mark on a laptop. It goes with the glow when the keys come.
    private let mark = CAShapeLayer()
    private var lights: [ObjectIdentifier: CALayer] = [:]
    private var lastPlace = CGPoint.zero
    private static let color = UIColor.systemIndigo

    init(_ model: ClientModel) {
        self.model = model
        super.init { [model] in model.send($0) }
        accessibilityLabel = "Mac keyboard and trackpad"
        pad.colors = [UIColor(white: 0.17, alpha: 1).cgColor, UIColor(white: 0.11, alpha: 1).cgColor]
        pad.borderColor = UIColor(white: 1, alpha: 0.1).cgColor
        pad.borderWidth = 1
        pad.cornerRadius = 16
        pad.cornerCurve = .continuous
        pad.masksToBounds = true
        layer.addSublayer(pad)
        pad.addSublayer(glow)
        mark.fillColor = UIColor(white: 1, alpha: 0.055).cgColor
        glow.addSublayer(mark)
        addSubview(keys)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let frame = bounds.insetBy(dx: 4, dy: 3)
        guard frame != pad.frame, !frame.isNull else { return }
        // Turning or folding the phone moves the keys away from under the fingers.
        letGo()
        CALayer.atOnce {
            pad.frame = frame
            glow.frame = pad.bounds
            let width = min(pad.bounds.width * 0.2, 130)
            let place = pad.bounds.insetBy(dx: (pad.bounds.width - width) / 2, dy: 0)
            let path = CGMutablePath()
            path.addPath(Logo.lids(in: place))
            path.addPath(Logo.wheel(in: place))
            mark.path = path
        }
        keys.frame = frame.insetBy(dx: 5, dy: 5)
        keys.layoutIfNeeded()
        reader.keySlop = keys.isCompact ? TouchReader.thumbSlop : 8
    }

    /// Without the keys only a modifier that is still down can be touched, to let go of it.
    override func key(at point: CGPoint) -> Key? {
        let key = keys.key(at: convert(point, to: keys))
        return showsKeys || key?.usage.map(reader.heldModifiers.contains) ?? false ? key : nil
    }

    override func flip() { keys.isFlipped.toggle() }
    override func zoom(_ factor: CGFloat) { model.onZoom?(factor) }

    // MARK: Light

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        model.isTouched = true
        // First what the Mac needs, then what looks nice.
        super.touchesBegan(touches, with: event)
        if isOn {
            for touch in touches {
                let light = Self.light()
                lights[ObjectIdentifier(touch)] = light
                CALayer.atOnce {
                    light.position = place(of: touch)
                    glow.addSublayer(light)
                }
                light.fade("opacity", from: 0, to: 1, seconds: 0.12)
                if !UIAccessibility.isReduceMotionEnabled { light.fade("transform.scale", from: 0.5, to: 1, seconds: 0.18) }
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { lastPlace = place(of: touch) }
        super.touchesMoved(touches, with: event)
        CALayer.atOnce {
            for touch in touches { lights[ObjectIdentifier(touch)]?.position = place(of: touch) }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { lastPlace = place(of: touch) }
        super.touchesEnded(touches, with: event)
        for touch in touches {
            if let light = lights.removeValue(forKey: ObjectIdentifier(touch)) { fade(light) }
        }
        if lights.isEmpty { model.isTouched = false }
    }

    override func letGo() {
        lights.values.forEach(fade)
        lights = [:]
        model.isTouched = false
        super.letGo()
    }

    override func changed(_ outputs: [TouchReader.Output]) {
        keys.show(pressed: reader.pressed, held: reader.heldModifiers)
        for case .send(let message) in outputs {
            switch message {
            case .pointerMove: model.isPointing()
            case .button(_, isDown: false, _) where !showsKeys: ring(at: lastPlace)
            default: break
            }
        }
        // Holding or swiping has taken hold of something: the light stays bigger until the finger lifts.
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
        light.fade("opacity", from: 1, to: 0, seconds: 0.35)
        CATransaction.commit()
    }

    private func ring(at place: CGPoint) {
        let ring = CALayer()
        ring.bounds = CGRect(x: 0, y: 0, width: 110, height: 110)
        ring.cornerRadius = 55
        ring.borderWidth = 2
        ring.borderColor = Self.color.cgColor
        CALayer.atOnce {
            ring.position = place
            pad.addSublayer(ring)
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        ring.fade("opacity", from: 0.9, to: 0, seconds: 0.4)
        if !UIAccessibility.isReduceMotionEnabled { ring.fade("transform.scale", from: 0.3, to: 1, seconds: 0.4) }
        CATransaction.commit()
    }
}
