import CoreGraphics

/// Where a picture lies in a view that shows it whole or up to five times as large. It never leaves a gap it could fill.
/// The view can be smaller than the picture at its normal size. Then the picture can also shrink until all of it shows.
public struct PictureZoom: Equatable, Sendable {
    public static let most: CGFloat = 5
    public private(set) var frame = CGRect.zero
    public private(set) var scale: CGFloat = 1
    /// The whole picture, and the view around it.
    private var whole = CGRect.zero
    private var bounds = CGRect.zero

    public init() {}

    /// Some of the picture is outside the view.
    public var isCut: Bool { frame.width > bounds.width + 0.5 || frame.height > bounds.height + 0.5 }

    private var least: CGFloat {
        guard whole.width > 0, whole.height > 0 else { return 1 }
        return min(1, bounds.width / whole.width, bounds.height / whole.height)
    }

    /// For a new size of the picture or the view. What was in the middle stays there.
    public mutating func fit(_ whole: CGRect, in bounds: CGRect) {
        guard whole != self.whole || bounds != self.bounds else { return }
        let middle = frame.isEmpty ? CGPoint(x: 0.5, y: 0.5)
            : CGPoint(x: (self.bounds.midX - frame.minX) / frame.width, y: (self.bounds.midY - frame.minY) / frame.height)
        self.whole = whole
        self.bounds = bounds
        scale = max(scale, least)
        let size = CGSize(width: whole.width * scale, height: whole.height * scale)
        place(CGPoint(x: bounds.midX - middle.x * size.width, y: bounds.midY - middle.y * size.height), size)
    }

    /// `point` stays where it is.
    public mutating func zoom(by factor: CGFloat, at point: CGPoint) {
        guard factor.isFinite, factor > 0 else { return }
        let new = min(max(scale * factor, least), Self.most), change = new / scale
        scale = new
        place(
            CGPoint(x: point.x - (point.x - frame.minX) * change, y: point.y - (point.y - frame.minY) * change),
            CGSize(width: whole.width * new, height: whole.height * new))
    }

    public mutating func pan(by distance: CGPoint) {
        place(CGPoint(x: frame.minX + distance.x, y: frame.minY + distance.y), frame.size)
    }

    /// Moves the picture just enough to keep `point`, from 0, 0 to 1, 1 on it, away from the view's edges.
    public mutating func reveal(_ point: CGPoint) {
        let room = bounds.insetBy(dx: bounds.width * 0.15, dy: bounds.height * 0.15)
        let x = frame.minX + point.x * frame.width, y = frame.minY + point.y * frame.height
        pan(by: CGPoint(x: min(max(x, room.minX), room.maxX) - x, y: min(max(y, room.minY), room.maxY) - y))
    }

    private mutating func place(_ origin: CGPoint, _ size: CGSize) {
        func fitted(_ start: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            length <= high - low ? (low + high - length) / 2 : min(max(start, high - length), low)
        }
        frame = CGRect(
            origin: CGPoint(
                x: fitted(origin.x, size.width, bounds.minX, bounds.maxX), y: fitted(origin.y, size.height, bounds.minY, bounds.maxY)),
            size: size)
    }
}
