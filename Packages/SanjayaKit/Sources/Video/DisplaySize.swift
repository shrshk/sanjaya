/// A size a display can be set to. Fewer points on the same glass make everything larger.
public struct DisplaySize: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var pixelWidth: Int

    public init(width: Int, height: Int, pixelWidth: Int) {
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
    }
}

/// The size that comes closest to text `scale` times as large, among those just as sharp and of the same shape.
/// Nil when none has larger text.
public func displaySize(withTextScaledBy scale: Double, from normal: DisplaySize, in sizes: [DisplaySize]) -> DisplaySize? {
    func shape(_ size: DisplaySize) -> Double { Double(size.width) / Double(size.height) }
    func distance(_ size: DisplaySize) -> Double { abs(Double(size.width) - Double(normal.width) / scale) }
    return sizes
        .filter {
            $0.height > 0 && $0.width < normal.width && $0.pixelWidth * normal.width == normal.pixelWidth * $0.width
                && abs(shape($0) - shape(normal)) < 0.02
        }
        .min { distance($0) < distance($1) }
}
