/// The size to capture at: the Mac's shape, no larger than the space the phone has for it, and never larger than the Mac's
/// own screen. Pixels the phone cannot show only cost time.
public func pictureSize(ofScreen screen: (width: Int, height: Int), in space: (width: Int, height: Int)?) -> (width: Int, height: Int) {
    guard let space, space.width > 0, space.height > 0, screen.width > 0, screen.height > 0 else { return screen }
    let scale = min(Double(space.width) / Double(screen.width), Double(space.height) / Double(screen.height), 1)
    if scale == 1 { return screen }
    // Encoders want even sizes. The lower limit is for a phone that sends nonsense.
    func even(_ side: Int) -> Int { max(Int((Double(side) * scale / 2).rounded()) * 2, 160) }
    return (even(screen.width), even(screen.height))
}
