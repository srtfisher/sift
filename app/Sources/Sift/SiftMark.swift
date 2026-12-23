import AppKit

/// Sift's logo: a speech bubble bent into an S, with strainer holes and a falling drop.
/// Drawn on an 18-point grid with the origin at the top left. `scripts/make-icon.swift` also uses it.
nonisolated enum SiftMark {
    static let grid: CGFloat = 18

    static var drop: CGPath {
        CGPath(ellipseIn: CGRect(x: 0.5, y: 15.6, width: 2.2, height: 2.2), transform: nil)
    }

    static func bubble(holes: Bool = true) -> CGPath {
        let spine = CGMutablePath()
        spine.move(to: CGPoint(x: 14, y: 2.9))
        spine.addLine(to: CGPoint(x: 6.8, y: 2.9))
        spine.addArc(
            center: CGPoint(x: 6.8, y: 5.4), radius: 2.5, startAngle: -.pi / 2, endAngle: .pi / 2,
            clockwise: true)
        spine.addLine(to: CGPoint(x: 11.2, y: 7.9))
        spine.addArc(
            center: CGPoint(x: 11.2, y: 10.4), radius: 2.5, startAngle: -.pi / 2,
            endAngle: .pi / 2, clockwise: false)
        spine.addLine(to: CGPoint(x: 7, y: 12.9))

        let tail = CGMutablePath()
        tail.addLines(between: [
            CGPoint(x: 5.4, y: 12.6), CGPoint(x: 4, y: 16.3), CGPoint(x: 8.8, y: 14.7),
        ])
        tail.closeSubpath()
        let roundedTail = tail.union(
            tail.copy(strokingWithWidth: 0.5, lineCap: .round, lineJoin: .round, miterLimit: 1))

        let bubble = spine
            .copy(strokingWithWidth: 4, lineCap: .round, lineJoin: .round, miterLimit: 1)
            .union(roundedTail)
        guard holes else { return bubble }

        let centers: [(CGFloat, CGFloat)] = [
            (13.6, 2.9), (10.1, 2.9), (6.6, 2.9), (4.35, 5.4), (6.9, 7.9), (10.6, 7.9),
            (13.65, 10.3), (11.6, 12.9), (8.1, 12.9),
        ]
        let punched = CGMutablePath()
        for (x, y) in centers {
            punched.addEllipse(in: CGRect(x: x - 0.85, y: y - 0.85, width: 1.7, height: 1.7))
        }
        return bubble.subtracting(punched)
    }

    /// The logo wearing headphones, for while Sift is recording.
    static var listening: CGPath {
        let band = CGMutablePath()
        band.addArc(
            center: CGPoint(x: 9, y: 8.4), radius: 7.6, startAngle: .pi, endAngle: 0,
            clockwise: false)
        let cups = CGMutablePath()
        for x in [0.0, 15] {
            cups.addRoundedRect(
                in: CGRect(x: x, y: 7.2, width: 3, height: 5.4), cornerWidth: 1.4,
                cornerHeight: 1.4)
        }
        func stroked(_ path: CGPath, _ width: CGFloat) -> CGPath {
            path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
        }
        let scale = 0.74
        var toFit = CGAffineTransform(translationX: 9 * (1 - scale), y: grid * (1 - scale))
            .scaledBy(x: scale, y: scale)
        let mark = bubble(holes: false).union(drop).copy(using: &toFit)!
        let gap = stroked(cups, 1.4).union(cups).union(stroked(band, 2.9))
        return mark.subtracting(gap).union(stroked(band, 1.4)).union(cups)
    }

    /// A template image, so macOS picks black or white to suit the background.
    static func image(size: CGFloat = grid, isListening: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: size / grid, y: size / grid)
            if isListening {
                context.addPath(listening)
            } else {
                context.addPath(bubble())
                context.addPath(drop)
            }
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }
}
