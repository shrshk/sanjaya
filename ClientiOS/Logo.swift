import SwiftUI

/// The eye with the wheel, as in docs/logo/sanjaya.svg, in one color.
enum Logo {
    /// How wide the drawing is in the icon, and how high.
    private static let size = CGSize(width: 832, height: 566)

    static func height(forWidth width: CGFloat) -> CGFloat { width * size.height / size.width }

    static func lids(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        for (y, start, end) in [(199.2, 211.35, 328.65), (-199.2, 148.65, 31.35)] {
            let lid = CGMutablePath()
            lid.addArc(
                center: CGPoint(x: 0, y: y), radius: 452, startAngle: start * .pi / 180, endAngle: end * .pi / 180, clockwise: y < 0)
            path.addPath(lid.copy(strokingWithWidth: 60, lineCap: .round, lineJoin: .round, miterLimit: 1))
        }
        return fitted(path, rect)
    }

    static func wheel(in rect: CGRect) -> CGPath {
        var path = CGPath(ellipseIn: CGRect(x: -150, y: -150, width: 300, height: 300), transform: nil)
            .copy(strokingWithWidth: 38, lineCap: .butt, lineJoin: .round, miterLimit: 1)
        for spoke in 0..<8 {
            let line = CGPath(rect: CGRect(x: -10, y: 30, width: 20, height: 115), transform: nil)
            var turn = CGAffineTransform(rotationAngle: (CGFloat(spoke) + 0.5) * .pi / 4)
            path = path.union(line.copy(using: &turn) ?? line)
        }
        return fitted(path.union(CGPath(ellipseIn: CGRect(x: -48, y: -48, width: 96, height: 96), transform: nil)), rect)
    }

    private static func fitted(_ path: CGPath, _ rect: CGRect) -> CGPath {
        let scale = min(rect.width / size.width, rect.height / size.height)
        var move = CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: scale, y: scale)
        return path.copy(using: &move) ?? path
    }
}

/// The wheel turns while something is under way.
struct LogoView: View {
    var width: CGFloat = 96
    var isTurning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rect = CGRect(x: 0, y: 0, width: width, height: Logo.height(forWidth: width))
        ZStack {
            Path(Logo.lids(in: rect))
            TimelineView(.animation(paused: !isTurning || reduceMotion)) { time in
                Path(Logo.wheel(in: rect))
                    .rotationEffect(.degrees(isTurning ? time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) * 90 : 0))
            }
        }
        .frame(width: rect.width, height: rect.height)
        .accessibilityHidden(true)
    }
}
