import CoreGraphics

/// How the screen is shared out when it is not folded like a laptop: the picture has all of it above the bar, and the pad
/// slides over the lower part.
public enum SessionLayout {
    public static let bar: CGFloat = 42
    /// Enough for a keyboard that can be typed on.
    static let pad: CGFloat = 258

    /// The pad takes what a picture of full width leaves, and more than that only when it needs it.
    public static func padHeight(in space: CGSize) -> CGFloat {
        max(min(pad, space.height / 2 - bar), space.height - bar - space.width * 0.65)
    }
}
