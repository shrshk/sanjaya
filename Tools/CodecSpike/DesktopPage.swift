#if DEBUG
import AppKit
import CoreText
import VideoToolbox

/// A desktop-like picture that is hard for a video encoder: small text scrolling past, a still sidebar, a moving photo,
/// and a switch between a light and a dark window three times a second.
struct DesktopPage {
    let width: Int
    let height: Int

    /// The loop repeats without a jump: `frameCount * scrollStep` pixels is a whole number of text blocks.
    static let frameCount = 40
    private static let scrollStep = 6
    private static let lineHeight = 40
    private static let lines = [
        "func reconnect(after delay: Duration) async throws -> Session {",
        "    guard let endpoint = saved.first(where: \\.isReachable) else { throw LinkError.offline }",
        "The quick brown fox jumps over the lazy dog. 0123456789 (){}[]<>;:,.!?",
        "2026-12-29 14:03:11  build finished in 12.4 s, 0 warnings, 318 tests passed",
        "    return try await transport.open(endpoint, timeout: .seconds(4))   // retried by the caller",
        "}",
    ]

    /// Pixel buffers in the format SCStream will deliver.
    func frames() throws -> [Frame] {
        var transfer: VTPixelTransferSession?
        try SpikeError.check(
            VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &transfer), "PixelTransferSessionCreate")
        let canvas = try makeBuffer(kCVPixelFormatType_32BGRA)
        return try (0..<Self.frameCount).map { index in
            CVPixelBufferLockBaseAddress(canvas, [])
            let context = CGContext(
                data: CVPixelBufferGetBaseAddress(canvas), width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(canvas), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            draw(in: context, scroll: index * Self.scrollStep, dark: index >= Self.frameCount / 2)
            drawPhoto(in: context, phase: Double(index) / Double(Self.frameCount))
            CVPixelBufferUnlockBaseAddress(canvas, [])
            let frame = try makeBuffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
            try SpikeError.check(VTPixelTransferSessionTransferImage(transfer!, from: canvas, to: frame), "TransferImage")
            return Frame(buffer: frame)
        }
    }

    private func makeBuffer(_ format: OSType) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        try SpikeError.check(
            CVPixelBufferCreate(nil, width, height, format, attributes, &buffer), "CVPixelBufferCreate")
        return buffer!
    }

    func draw(in context: CGContext, scroll: Int, dark: Bool = false) {
        context.setFillColor(CGColor(gray: dark ? 0.12 : 0.98, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let sidebar = width / 5
        drawText(in: context, x: sidebar + (dark ? 90 : 40), scroll: scroll, gray: dark ? 0.9 : 0.1)
        context.setFillColor(CGColor(red: 0.90, green: 0.92, blue: 0.95, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: sidebar, height: height))
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: 0, width: sidebar - 20, height: height))
        drawText(in: context, x: 30, scroll: 0, gray: 0.35)
        context.restoreGState()
    }

    private func drawText(in context: CGContext, x: Int, scroll: Int, gray: CGFloat) {
        // 13 pt on a 2x display.
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 26, weight: .regular),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1),
        ]
        let drawn = Self.lines.map { CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: attributes)) }
        for row in -drawn.count..<(height / Self.lineHeight + 1) {
            context.textPosition = CGPoint(x: x, y: row * Self.lineHeight + scroll)
            CTLineDraw(drawn[(row + drawn.count) % drawn.count], context)
        }
    }

    private func drawPhoto(in context: CGContext, phase: Double) {
        let area = CGRect(x: width * 13 / 20, y: height / 8, width: width / 4, height: height / 3)
        context.saveGState()
        context.clip(to: area)
        for ring in stride(from: 40, to: 0, by: -1) {
            let angle = 2 * .pi * (phase + Double(ring) / 40)
            context.setFillColor(CGColor(
                red: 0.5 + 0.5 * sin(angle), green: 0.5 + 0.4 * sin(angle + 2), blue: 0.5 + 0.5 * sin(angle + 4), alpha: 1))
            let radius = CGFloat(ring) * area.width / 60
            let center = CGPoint(x: area.midX + 120 * cos(2 * .pi * phase), y: area.midY + 80 * sin(2 * .pi * phase))
            context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        }
        context.restoreGState()
    }
}

/// A small square that moves at every refresh, so the display has a new frame each time.
@MainActor
final class MovingSquare {
    private let window: NSWindow

    init() {
        window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 240, height: 60), styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .floating
        window.isReleasedWhenClosed = false
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 60))
        view.wantsLayer = true
        let square = CALayer()
        square.frame = CGRect(x: 0, y: 10, width: 40, height: 40)
        square.backgroundColor = CGColor(red: 0.9, green: 0.4, blue: 0.1, alpha: 1)
        view.layer?.addSublayer(square)
        window.contentView = view
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = 20
        move.toValue = 220
        move.duration = 1
        move.autoreverses = true
        move.repeatCount = .infinity
        square.add(move, forKey: "move")
        window.orderFrontRegardless()
    }

    func close() { window.close() }
}

/// A window over the whole main display with the page scrolling in it.
@MainActor
final class ScrollingCover {
    private let window: NSWindow

    init(pixelWidth: Int, pixelHeight: Int) {
        let screen = NSScreen.screens[0]
        let travel = 240
        let page = DesktopPage(width: pixelWidth, height: pixelHeight + travel)
        let context = CGContext(
            data: nil, width: page.width, height: page.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
        page.draw(in: context, scroll: 0)

        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .screenSaver
        window.isReleasedWhenClosed = false
        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        let scale = screen.backingScaleFactor
        let layer = CALayer()
        layer.anchorPoint = .zero
        layer.bounds = CGRect(x: 0, y: 0, width: CGFloat(page.width) / scale, height: CGFloat(page.height) / scale)
        layer.contentsScale = scale
        layer.contents = context.makeImage()
        view.layer?.addSublayer(layer)
        window.contentView = view
        let scroll = CABasicAnimation(keyPath: "position.y")
        scroll.fromValue = -CGFloat(travel) / scale
        scroll.toValue = 0
        scroll.duration = Double(DesktopPage.frameCount) / 60
        scroll.repeatCount = .infinity
        layer.add(scroll, forKey: "scroll")
        window.orderFrontRegardless()
    }

    func close() { window.close() }
}
#endif
