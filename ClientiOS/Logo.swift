import SwiftUI

/// The eye with the chariot wheel and its flag, as in docs/logo/sanjaya.svg. The numbers are that drawing's own.
enum Logo {
    /// The eye without the flag, with the wheel in the middle so that it can turn in place.
    private static let size = CGSize(width: 1092, height: 624)
    private static let middle = CGPoint(x: 617, y: 714)

    static func height(forWidth width: CGFloat) -> CGFloat { width * size.height / size.width }
    /// How far the flag stands above the eye.
    static func flagHeight(forWidth width: CGFloat) -> CGFloat { width * 221 / size.width }

    static func lids(in rect: CGRect) -> CGPath {
        let outside = shape(from: (99, 744), [
            (230, 540, 410, 402, 613, 402), (860, 402, 965, 640, 1098, 640), (1122, 640, 1144, 630, 1163, 610),
            (1100, 790, 880, 1026, 608, 1026), (300, 1026, 190, 760, 99, 744),
        ])
        let inside = shape(from: (107, 740), [
            (290, 560, 450, 464, 620, 464), (860, 464, 950, 667, 1074, 667), (1092, 667, 1108, 663, 1122, 656),
            (930, 830, 800, 967, 615, 967), (400, 967, 230, 735, 107, 740),
        ])
        return fitted(outside.subtracting(inside), rect)
    }

    static func wheel(in rect: CGRect) -> CGPath {
        var path = circle(213).copy(strokingWithWidth: 40, lineCap: .butt, lineJoin: .round, miterLimit: 1).union(circle(57))
        for spoke in 0..<8 {
            let line = CGMutablePath()
            line.addLines(between: [CGPoint(x: -16, y: -40), CGPoint(x: -24.5, y: -200), CGPoint(x: 24.5, y: -200), CGPoint(x: 16, y: -40)])
            line.closeSubpath()
            var turn = CGAffineTransform(translationX: middle.x, y: middle.y).rotated(by: CGFloat(spoke) * .pi / 4)
            path = path.union(line.copy(using: &turn) ?? line)
        }
        let star = CGMutablePath()
        star.move(to: CGPoint(x: middle.x, y: middle.y - 49))
        for (x, y, bendX, bendY) in [(49.0, 0.0, 1.0, -1.0), (0, 49, 1, 1), (-49, 0, -1, 1), (0, -49, -1, -1)] {
            star.addQuadCurve(
                to: CGPoint(x: middle.x + x, y: middle.y + y), control: CGPoint(x: middle.x + bendX * 9.8, y: middle.y + bendY * 9.8))
        }
        return fitted(path.subtracting(star), rect)
    }

    static func pole(in rect: CGRect) -> CGPath {
        fitted(CGPath(roundedRect: CGRect(x: 612, y: 181, width: 32, height: 240), cornerWidth: 16, cornerHeight: 16, transform: nil), rect)
    }

    static func flag(in rect: CGRect) -> CGPath {
        fitted(shape(from: (640, 212), [
            (690, 190, 740, 195, 790, 222), (850, 255, 890, 285, 950, 277), (990, 271, 1020, 262, 1069, 285),
            (1020, 278, 985, 300, 950, 320), (880, 355, 820, 342, 770, 328), (720, 312, 680, 318, 640, 352),
        ]), rect)
    }

    private typealias Curve = (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)

    private static func shape(from start: (CGFloat, CGFloat), _ curves: [Curve]) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: start.0, y: start.1))
        for c in curves {
            path.addCurve(to: CGPoint(x: c.4, y: c.5), control1: CGPoint(x: c.0, y: c.1), control2: CGPoint(x: c.2, y: c.3))
        }
        path.closeSubpath()
        return path
    }

    private static func circle(_ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
    }

    private static func fitted(_ path: CGPath, _ rect: CGRect) -> CGPath {
        let scale = min(rect.width / size.width, rect.height / size.height)
        var move = CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: scale, y: scale)
            .translatedBy(x: -middle.x, y: -middle.y)
        return path.copy(using: &move) ?? path
    }
}

/// The logo in its colors. The wheel turns while something is under way.
struct LogoView: View {
    var width: CGFloat = 96
    var isTurning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let rect = CGRect(x: 0, y: 0, width: width, height: Logo.height(forWidth: width))
        ZStack {
            Path(Logo.lids(in: rect))
            Path(Logo.pole(in: rect))
            Path(Logo.flag(in: rect)).foregroundStyle(Color(red: 1, green: 0.353, blue: 0.122))
            TimelineView(.animation(paused: !isTurning || reduceMotion)) { time in
                Path(Logo.wheel(in: rect))
                    .rotationEffect(.degrees(isTurning ? time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) * 90 : 0))
            }
        }
        // Gold is hard to see on white.
        .foregroundStyle(colorScheme == .dark ? Color(red: 1, green: 0.761, blue: 0.102) : Color(red: 0.071, green: 0.02, blue: 0.247))
        .frame(width: rect.width, height: rect.height)
        .padding(.top, Logo.flagHeight(forWidth: width))
        .accessibilityHidden(true)
    }
}
