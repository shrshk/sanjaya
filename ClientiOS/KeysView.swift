import SanjayaInput
import UIKit

/// Draws the keys. The touches go to `ControlView`. Each key is a layer whose label is drawn once, so a key press only
/// changes a color, and the system's own process runs every animation. No touch has to wait for either.
final class KeysView: UIView {
    private final class Cap {
        let key: Key
        let layer = CALayer()
        var isDown = false
        var isVisible = false
        var popup: CALayer?
        init(_ key: Key) { self.key = key }
    }

    private var keyboard = KeyboardLayout(size: .zero)
    private var caps: [Cap] = []
    private var isShown = false
    var isCompact: Bool { keyboard.isCompact }
    /// Shows the rarer keys, where not all of them fit.
    var isFlipped = false {
        didSet { if isFlipped != oldValue { rebuild() } }
    }
    private var held: Set<UInt16> = []

    init() {
        super.init(frame: .zero)
        isOpaque = false
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != keyboard.size { rebuild() }
    }

    private func rebuild() {
        keyboard = KeyboardLayout(size: bounds.size, isFlipped: isFlipped)
        layer.sublayers = nil
        caps = keyboard.keys.map(makeCap)
    }

    /// A little beside the keys still means the nearest one.
    func key(at point: CGPoint) -> Key? {
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        return keyboard.key(at: CGPoint(x: min(max(point.x, 0), bounds.width - 1), y: min(max(point.y, 0), bounds.height - 1)))
    }

    /// The keys come and go as a wave that starts at `origin`. They work from the first moment.
    func setShown(_ shown: Bool, from origin: CGPoint) {
        isShown = shown
        let farthest = max(hypot(bounds.width, bounds.height), 1)
        let calm = UIAccessibility.isReduceMotionEnabled
        for cap in caps where cap.isVisible != isVisible(cap) {
            cap.isVisible.toggle()
            let distance = hypot(cap.layer.position.x - origin.x, cap.layer.position.y - origin.y) / farthest
            let delay = calm ? 0 : distance * (shown ? 0.16 : 0.12)
            let to: Float = cap.isVisible ? 1 : 0
            cap.layer.fade("opacity", from: cap.layer.presentation()?.opacity ?? 1 - to, to: to, seconds: shown ? 0.16 : 0.2, after: delay)
            if !calm { cap.layer.fade("transform.scale", from: shown ? 0.82 : 1, to: shown ? 1 : 0.9, seconds: 0.2, after: delay) }
            if !shown { drop(cap) }
        }
    }

    /// Down is instant. Only letting go fades.
    func show(pressed: Set<Key>, held: Set<UInt16>) {
        self.held = held
        for cap in caps {
            let isHeld = cap.key.usage.map(held.contains) ?? false
            let isDown = isHeld || pressed.contains(cap.key)
            if isDown != cap.isDown {
                cap.isDown = isDown
                let color = Self.color(of: cap)
                if isDown {
                    cap.layer.removeAnimation(forKey: "backgroundColor")
                    CALayer.atOnce { cap.layer.backgroundColor = color }
                    if isShown, !cap.key.isModifier, cap.key.label.count == 1 { lift(cap) }
                } else {
                    cap.layer.fade("backgroundColor", from: UIColor.systemIndigo.cgColor, to: color, seconds: 0.22)
                    drop(cap)
                }
            }
            // A modifier that is still down stays when the others go.
            if !isShown, cap.isVisible != isHeld {
                cap.isVisible = isHeld
                cap.layer.fade("opacity", from: isHeld ? 0 : 1, to: isHeld ? 1 : 0, seconds: 0.15)
            }
        }
    }

    private func isVisible(_ cap: Cap) -> Bool { isShown || cap.key.usage.map(held.contains) ?? false }

    // MARK: Popup

    /// The label above the finger that covers its key.
    private func lift(_ cap: Cap) {
        let popup = CALayer()
        let size = CGSize(width: max(cap.layer.bounds.width * 1.25, 44), height: 52)
        popup.bounds = CGRect(origin: .zero, size: size)
        popup.position = CGPoint(
            x: min(max(cap.layer.position.x, size.width / 2), bounds.width - size.width / 2),
            y: cap.layer.position.y - cap.layer.bounds.height / 2 - size.height / 2 - 6)
        popup.backgroundColor = UIColor.systemIndigo.cgColor
        popup.cornerRadius = 12
        popup.cornerCurve = .continuous
        popup.zPosition = 1
        popup.contents = cap.layer.contents
        popup.contentsGravity = .resizeAspect
        popup.contentsScale = cap.layer.contentsScale
        cap.popup?.removeFromSuperlayer()
        cap.popup = popup
        CALayer.atOnce { layer.addSublayer(popup) }
        if !UIAccessibility.isReduceMotionEnabled { popup.fade("transform.scale", from: 0.7, to: 1, seconds: 0.08) }
    }

    private func drop(_ cap: Cap) {
        guard let popup = cap.popup else { return }
        cap.popup = nil
        CATransaction.begin()
        CATransaction.setCompletionBlock { popup.removeFromSuperlayer() }
        popup.fade("opacity", from: 1, to: 0, seconds: 0.14, after: 0.04)
        CATransaction.commit()
    }

    // MARK: Drawing

    private func makeCap(_ placed: KeyboardLayout.Placed) -> Cap {
        let cap = Cap(placed.key)
        cap.isDown = cap.key.usage.map(held.contains) ?? false
        cap.isVisible = isVisible(cap)
        let frame = placed.frame.insetBy(dx: 2, dy: 2)
        CALayer.atOnce {
            cap.layer.frame = frame
            cap.layer.cornerRadius = 7
            cap.layer.cornerCurve = .continuous
            cap.layer.backgroundColor = Self.color(of: cap)
            cap.layer.borderWidth = 0.5
            cap.layer.borderColor = UIColor(white: 1, alpha: 0.08).cgColor
            cap.layer.contents = Self.label(placed.key, frame.size)
            cap.layer.contentsScale = traitCollection.displayScale
            cap.layer.opacity = cap.isVisible ? 1 : 0
            layer.addSublayer(cap.layer)
        }
        return cap
    }

    private static func color(of cap: Cap) -> CGColor {
        cap.isDown ? UIColor.systemIndigo.cgColor : UIColor(white: cap.key.isModifier ? 0.2 : 0.26, alpha: 1).cgColor
    }

    private static func label(_ key: Key, _ size: CGSize) -> CGImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let frame = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let points = min(size.height * 0.4, key.label.count > 2 ? 12 : key.upper == nil ? 22 : 19)
            if let upper = key.upper {
                draw(upper, in: frame.offsetBy(dx: 0, dy: -size.height * 0.2), size: points * 0.8, color: .lightGray)
                draw(key.label, in: frame.offsetBy(dx: 0, dy: size.height * 0.18), size: points, color: .white)
            } else {
                draw(key.label, in: frame, size: points, color: .white)
            }
        }.cgImage
    }

    private static func draw(_ text: String, in frame: CGRect, size: CGFloat, color: UIColor) {
        let text = NSAttributedString(
            string: text, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color])
        let needed = text.size()
        text.draw(at: CGPoint(x: frame.midX - needed.width / 2, y: frame.midY - needed.height / 2))
    }
}

extension CALayer {
    /// Sets the value now and animates only what is seen.
    func fade(_ path: String, from: Any, to: Any, seconds: Double, after delay: Double = 0) {
        CALayer.atOnce { setValue(to, forKeyPath: path) }
        let animation = CABasicAnimation(keyPath: path)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = seconds
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        if delay > 0 {
            animation.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay
            animation.fillMode = .backwards
        }
        add(animation, forKey: path)
    }

    static func atOnce(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
