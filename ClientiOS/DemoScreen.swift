import SanjayaInput
import SanjayaProtocol
import UIKit

/// Runs the pretend Mac on this device and draws it into the same picture a real one would fill.
@MainActor
final class DemoScreen {
    private var mac = DemoMac()
    private let video: VideoSink
    private var isDrawing = false
    private var buffers: CVPixelBufferPool?
    private static let scale: CGFloat = 2
    private static let icons = Dictionary(uniqueKeysWithValues: DemoMac.everyApp.map { ($0.id, icon($0.id)) })

    init(_ video: VideoSink) {
        self.video = video
        CVPixelBufferPoolCreate(
            nil, nil,
            [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey: Int(DemoMac.size.width * Self.scale),
                kCVPixelBufferHeightKey: Int(DemoMac.size.height * Self.scale), kCVPixelBufferIOSurfacePropertiesKey: [:],
            ] as CFDictionary, &buffers)
        draw()
    }

    var greeting: [Message] {
        mac.greeting + Self.icons.compactMap { id, icon in icon.pngData().map { .appIcon(app: id, png: $0) } } + [Self.arrow]
    }

    func take(_ message: Message) -> [Message] {
        let before = mac
        let answers = mac.take(message)
        // The pointer is drawn elsewhere, so a move alone changes nothing here.
        if before.windows != mac.windows || before.desktop != mac.desktop || before.note != mac.note || before.isTyping != mac.isTyping
            || before.scrolled != mac.scrolled || before.showsAllApps != mac.showsAllApps
        {
            drawSoon()
        }
        return answers
    }

    /// Several messages in one turn of the main thread make one picture.
    private func drawSoon() {
        guard !isDrawing else { return }
        isDrawing = true
        Task {
            isDrawing = false
            draw()
        }
    }

    private func draw() {
        var made: CVPixelBuffer?
        guard let buffers, CVPixelBufferPoolCreatePixelBuffer(nil, buffers, &made) == kCVReturnSuccess, let buffer = made else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let height = CVPixelBufferGetHeight(buffer)
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: CVPixelBufferGetWidth(buffer), height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: Self.scale, y: -Self.scale)
        UIGraphicsPushContext(context)
        paint(context)
        UIGraphicsPopContext()
        video.show(buffer)
    }

    // MARK: Painting

    private func paint(_ context: CGContext) {
        let screen = CGRect(origin: .zero, size: DemoMac.size)
        let sky: [UIColor] = mac.desktop == 0 ? [.init(hex: 0x2B1B5A), .init(hex: 0x7B4FD0)] : [.init(hex: 0x0F3B4C), .init(hex: 0x2FA39A)]
        gradient(context, screen, sky)
        for window in mac.windows where window.desktop == mac.desktop { paint(window, context) }
        UIColor.black.withAlphaComponent(0.35).setFill()
        UIRectFill(CGRect(x: 0, y: 0, width: screen.width, height: DemoMac.menuBar))
        text("Demo Mac", at: CGPoint(x: 14, y: 5), 13, .semibold, .white)
        text(mac.front?.name ?? "", at: CGPoint(x: 100, y: 5), 13, .regular, .white)
        text("Desktop \(mac.desktop + 1) of \(DemoMac.desktops)", at: CGPoint(x: 900, y: 5), 13, .regular, .white)
        guard mac.showsAllApps else { return }
        UIColor.black.withAlphaComponent(0.88).setFill()
        UIRectFillUsingBlendMode(screen, .normal)
        for (at, app) in DemoMac.everyApp.enumerated() {
            let frame = DemoMac.allAppsFrame(at)
            Self.icons[app.id]?.draw(in: CGRect(x: frame.midX - 44, y: frame.minY + 8, width: 88, height: 88))
            text(app.name, in: CGRect(x: frame.minX, y: frame.minY + 106, width: frame.width, height: 24), 16, .medium, .white, .center)
        }
    }

    private func paint(_ window: DemoMac.Window, _ context: CGContext) {
        let isFront = window.id == mac.front?.id
        let shape = UIBezierPath(roundedRect: window.frame, cornerRadius: 11)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 8), blur: isFront ? 36 : 14, color: UIColor.black.withAlphaComponent(0.5).cgColor)
        UIColor.white.setFill()
        shape.fill()
        context.restoreGState()
        context.saveGState()
        shape.addClip()
        UIColor(white: isFront ? 0.91 : 0.96, alpha: 1).setFill()
        UIRectFill(CGRect(x: window.frame.minX, y: window.frame.minY, width: window.frame.width, height: DemoMac.titleBar))
        (isFront ? UIColor.systemRed : UIColor.lightGray).setFill()
        UIBezierPath(ovalIn: DemoMac.closeButton(window).insetBy(dx: 5.5, dy: 5.5)).fill()
        text(
            window.name, in: CGRect(x: window.frame.minX, y: window.frame.minY + 6, width: window.frame.width, height: 20), 13, .semibold,
            isFront ? .darkGray : .lightGray, .center)
        let body = CGRect(
            x: window.frame.minX, y: window.frame.minY + DemoMac.titleBar, width: window.frame.width, height: window.frame.height - DemoMac.titleBar)
        UIRectClip(body)
        switch window.id {
        case DemoMac.guide: paintGuide(body)
        case DemoMac.notes: paintNotes(body)
        default: paintClock(body)
        }
        context.restoreGState()
    }

    private static let guideLines = [
        ("Move", "Slide a finger on the trackpad."), ("Click", "Tap. Tap with two fingers for a right click."),
        ("Scroll", "Slide two fingers up. This page goes on."), ("Type", "Click in Notes. The keyboard comes up by itself."),
        ("Move a window", "Hold on its title until it buzzes, then slide."), ("Switch apps", "Tap an icon in the bar along the fold."),
        ("Switch desktops", "Swipe with three fingers. There is a clock on the next one."),
        ("Zoom", "Pinch on the trackpad or on the picture."), ("Open or close apps", "The grid button shows them all. ⌘Q closes one."),
        ("Leave", "Open the ⋯ menu and choose Leave the Demo."),
    ]

    private func paintGuide(_ body: CGRect) {
        var y = body.minY + 24 - mac.scrolled
        text("Try Sanjaya", at: CGPoint(x: body.minX + 28, y: y), 32, .bold, .black)
        y += 46
        text(
            "This is a pretend Mac inside your phone. Nothing here is real, and nothing leaves it.",
            in: CGRect(x: body.minX + 28, y: y, width: body.width - 56, height: 44), 15, .regular, .gray)
        y += 62
        for (title, detail) in Self.guideLines {
            text(title, at: CGPoint(x: body.minX + 28, y: y), 19, .semibold, .init(hex: 0x5B34B8))
            text(detail, in: CGRect(x: body.minX + 28, y: y + 26, width: body.width - 56, height: 44), 16, .regular, .darkGray)
            y += 78
        }
    }

    private func paintNotes(_ body: CGRect) {
        UIColor(hex: 0xFFFBEA).setFill()
        UIRectFill(body)
        let area = body.insetBy(dx: 22, dy: 20)
        if mac.note.isEmpty, !mac.isTyping { return text("Click here and type", in: area, 19, .regular, .lightGray) }
        // The end of a long note stays in view.
        let words = NSAttributedString(
            string: mac.note + (mac.isTyping ? "▏" : ""), attributes: [.font: UIFont.systemFont(ofSize: 19), .foregroundColor: UIColor.black])
        let height = words.boundingRect(with: CGSize(width: area.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, context: nil)
            .height.rounded(.up)
        let top = min(area.minY, area.maxY - height)
        words.draw(with: CGRect(x: area.minX, y: top, width: area.width, height: height), options: .usesLineFragmentOrigin, context: nil)
    }

    private func paintClock(_ body: CGRect) {
        let center = CGPoint(x: body.midX, y: body.midY), radius: CGFloat = 112
        UIColor(white: 0.95, alpha: 1).setFill()
        UIBezierPath(arcCenter: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: true).fill()
        func hand(_ turn: Double, _ length: CGFloat, _ width: CGFloat, from start: CGFloat = 0, _ color: UIColor) {
            let angle = CGFloat(turn * 2 * .pi) - .pi / 2, path = UIBezierPath()
            path.move(to: CGPoint(x: center.x + cos(angle) * start, y: center.y + sin(angle) * start))
            path.addLine(to: CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length))
            path.lineWidth = width
            path.lineCapStyle = .round
            color.setStroke()
            path.stroke()
        }
        for hour in 0..<12 { hand(Double(hour) / 12, radius - 8, 3, from: radius - 20, .gray) }
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let minute = Double(now.minute ?? 0) / 60
        hand((Double((now.hour ?? 0) % 12) + minute) / 12, 58, 7, .black)
        hand(minute, 88, 5, .init(hex: 0x5B34B8))
    }

    private func gradient(_ context: CGContext, _ area: CGRect, _ colors: [UIColor]) {
        guard let gradient = CGGradient(colorsSpace: nil, colors: colors.map(\.cgColor) as CFArray, locations: nil) else { return }
        context.drawLinearGradient(gradient, start: area.origin, end: CGPoint(x: area.maxX, y: area.maxY), options: [])
    }

    private func text(_ words: String, at spot: CGPoint, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor) {
        (words as NSString).draw(at: spot, withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    }

    private func text(
        _ words: String, in area: CGRect, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor, _ alignment: NSTextAlignment = .natural
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        (words as NSString).draw(
            in: area, withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style])
    }

    private static func icon(_ app: Int32) -> UIImage {
        let (symbol, color): (String, Int) = switch app {
        case DemoMac.guide: ("book.fill", 0x5B34B8)
        case DemoMac.notes: ("pencil.line", 0xD98A00)
        default: ("clock.fill", 0x1F7F78)
        }
        let area = CGRect(x: 0, y: 0, width: 88, height: 88)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(bounds: area, format: format).image { _ in
            UIColor(hex: color).setFill()
            UIBezierPath(roundedRect: area.insetBy(dx: 4, dy: 4), cornerRadius: 19).fill()
            guard let mark = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 38, weight: .medium))?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            else { return }
            mark.draw(at: CGPoint(x: 44 - mark.size.width / 2, y: 44 - mark.size.height / 2))
        }
    }

    private static var arrow: Message {
        let size = CGSize(width: 18, height: 25)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let path = UIBezierPath()
            for (at, spot) in [(2, 2), (2, 19), (6, 15.2), (9, 22), (12, 20.6), (9.2, 14), (14.6, 14)].enumerated() {
                let point = CGPoint(x: spot.0, y: spot.1)
                if at == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.close()
            path.lineWidth = 2
            path.lineJoinStyle = .round
            UIColor.white.setStroke()
            path.stroke()
            UIColor.black.setFill()
            path.fill()
        }
        return .cursorShape(CursorShape(hotX: 2, hotY: 2, width: Float(size.width), height: Float(size.height), png: image.pngData() ?? Data()))
    }
}

private extension UIColor {
    convenience init(hex: Int) {
        self.init(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
