import SwiftUI

/// Where each dot is while new notes arrive: scattered, then in a line, then off to the sidebar.
nonisolated struct ArrivalPath {
    static let count = 22
    static let duration: TimeInterval = 2.6
    private static let spacing: CGFloat = 16
    private static let lineRadius: CGFloat = 3

    /// The empty space beside the title. Without enough of it, dots keep to the line.
    let freeArea: CGRect
    let lineY: CGFloat
    /// Where the line begins.
    let start: CGFloat

    struct Dot {
        let point: CGPoint
        let radius: CGFloat
        let opacity: Double
    }

    /// Looks random but is the same every time, from 0 to 1.
    private static func scatter(_ index: Int, _ seed: Double) -> CGFloat {
        let value = sin(Double(index + 1) * seed) * 43758.5453
        return CGFloat(value - value.rounded(.down))
    }

    func dot(_ index: Int, at time: TimeInterval) -> Dot {
        let progress = min(1, max(0, (time - 0.15 - Double(index) * 0.014) / 2.1))
        func part(_ from: Double, _ to: Double) -> CGFloat {
            CGFloat(min(1, max(0, (progress - from) / (to - from))))
        }
        let isNarrow = freeArea.width < 140
        let height = Self.scatter(index, 78.233)
        let nudge = Self.scatter(index, 12.9898)
        let size: CGFloat = [2.5, 4.5, 3, 5.5, 3.5][index % 5]
        let scattered =
            isNarrow
            ? CGPoint(x: freeArea.maxX + 10 + CGFloat(index) * Self.spacing, y: lineY)
            : CGPoint(
                x: freeArea.minX + freeArea.width * (CGFloat(index) + nudge) / CGFloat(Self.count),
                y: freeArea.minY + freeArea.height * height)
        let inLine = start + CGFloat(index) * Self.spacing
        let away = start + CGFloat(Self.count) * Self.spacing + 10

        let appear = 1 - pow(1 - part(0, 0.3), 2)
        let drop = pow(part(0.3, 0.44), 2)
        let gather = 1 - pow(1 - part(0.44, 0.62), 3)
        let leave = pow(part(0.7, 1), 2)
        return Dot(
            point: CGPoint(
                x: scattered.x + (inLine - scattered.x) * gather - away * leave,
                y: scattered.y - (isNarrow ? 0 : 24 * (1 - appear)) + (lineY - scattered.y) * drop),
            radius: size + (Self.lineRadius - size) * drop,
            opacity: isNarrow ? 1 : appear)
    }
}

/// Plays once over the top of new notes. Clicks go through it.
final class ArrivalView: NSHostingView<ArrivalDots> {
    init(path: ArrivalPath) {
        super.init(rootView: ArrivalDots(path: path))
        sizingOptions = []
        // The toolbar's safe area would push the dots down onto the text partway through.
        safeAreaRegions = []
        setAccessibilityHidden(true)
    }

    @available(*, unavailable)
    required init(rootView: ArrivalDots) { fatalError() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct ArrivalDots: View {
    let path: ArrivalPath
    @State private var started = Date.now

    private static let colors: [NSColor] = [
        .siftTomato, .siftButter, .siftDot, .dynamic(light: 0x7FB2C6, dark: 0xFFFFFF),
    ]

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, _ in
                let time = timeline.date.timeIntervalSince(started)
                for index in 0..<ArrivalPath.count {
                    let dot = path.dot(index, at: time)
                    context.opacity = dot.opacity
                    context.fill(
                        Path(
                            ellipseIn: CGRect(
                                x: dot.point.x - dot.radius, y: dot.point.y - dot.radius,
                                width: dot.radius * 2, height: dot.radius * 2)),
                        with: .color(Color(nsColor: Self.colors[(index * 3 + index / 5) % 4])))
                }
            }
        }
    }
}

/// The panel's version: four dots drop into line under the S.
struct SettlingDots: View {
    @State private var hasSettled = false

    private static let starts: [CGSize] = [
        .init(width: 18, height: -60), .init(width: -9, height: -54),
        .init(width: 30, height: -78), .init(width: 6, height: -92),
    ]
    private static let colors: [NSColor] = [
        .siftTomato, .siftButter, .siftDot, .dynamic(light: 0x7FB2C6, dark: 0xFFFFFF),
    ]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(0..<4, id: \.self) { index in
                Circle().fill(Color(nsColor: Self.colors[index]))
                    .frame(width: 6, height: 6)
                    .offset(hasSettled ? .zero : Self.starts[index])
                    .opacity(hasSettled ? 1 : 0)
                    .animation(
                        .timingCurve(0.3, 0, 0.2, 1, duration: 0.8).delay(0.35 + Double(index) * 0.09),
                        value: hasSettled)
            }
        }
        .onAppear { hasSettled = true }
        .accessibilityHidden(true)
    }
}
