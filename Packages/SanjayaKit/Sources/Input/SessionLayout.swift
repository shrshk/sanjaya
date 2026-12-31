import CoreGraphics

/// How the screen is shared out when it is not folded like a laptop.
public enum SessionLayout {
    /// What the bar and a keyboard that can be typed on need.
    static let controls: CGFloat = 300

    /// The picture gets the height it can use, as long as the keys keep enough.
    public static func pictureHeight(in space: CGSize) -> CGFloat {
        min(space.width * 0.65, max(space.height / 2, space.height - controls))
    }
}
