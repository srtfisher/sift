import SwiftUI

/// Shown once, over the notes that bring the library to a hundred calls.
struct MilestoneView: View {
    let calls: Int
    let dismiss: () -> Void
    @State private var started = Date.now
    @State private var hasLanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let duration: TimeInterval = 7

    var body: some View {
        ZStack(alignment: .top) {
            if !reduceMotion {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        Confetti.draw(
                            in: context, size: size, at: timeline.date.timeIntervalSince(started))
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            Button(action: dismiss) {
                HStack(spacing: 12) {
                    Image(nsImage: SiftMark.image(size: 28)).foregroundStyle(Color.siftFill)
                    Text("\(calls) calls. You okay?")
                        .font(Font(BrandFont.title(size: 24)))
                        .foregroundStyle(Color(nsColor: .siftNavy))
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(Color(nsColor: .siftButter), in: .capsule)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            .padding(.top, 28)
            .scaleEffect(hasLanded || reduceMotion ? 1 : 0.4)
            .opacity(hasLanded ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { withAnimation(.spring(duration: 0.55, bounce: 0.45)) { hasLanded = true } }
        .task {
            AccessibilityNotification.Announcement("\(calls) calls. You okay?").post()
            guard (try? await Task.sleep(for: .seconds(Self.duration))) != nil else { return }
            dismiss()
        }
    }
}

/// Dots and pills that burst from behind the message and fall out of the window.
nonisolated enum Confetti {
    static let count = 110

    struct Piece {
        let point: CGPoint
        let angle: Double
        let size: CGSize
    }

    static func piece(_ index: Int, at time: TimeInterval, in size: CGSize) -> Piece {
        func random(_ seed: Double) -> Double {
            let value = sin(Double(index + 1) * seed) * 43758.5453
            return value - value.rounded(.down)
        }
        let time = max(0, time - 0.1 - random(4.1414) * 0.35)
        let drift = (random(12.9898) - 0.5) * size.width * 1.1
        let lift = 180 + random(78.233) * 420
        let radius = 3.5 + random(39.425) * 4.5
        let slowing = 1 - exp(-1.6 * time)
        return Piece(
            point: CGPoint(
                x: size.width / 2 + drift * slowing,
                y: 58 - lift * time * exp(-1.4 * time) + 150 * time * time),
            angle: (random(93.989) - 0.5) * 9 * time,
            size: CGSize(width: index % 3 == 0 ? radius * 4.4 : radius * 2, height: radius * 2))
    }

    static func draw(in context: GraphicsContext, size: CGSize, at time: TimeInterval) {
        let colors: [NSColor] = [
            .siftTomato, .siftButter, .siftDot, .dynamic(light: 0x7FB2C6, dark: 0xFFFFFF),
        ]
        for index in 0..<count {
            let piece = piece(index, at: time, in: size)
            var context = context
            context.translateBy(x: piece.point.x, y: piece.point.y)
            context.rotate(by: .radians(piece.angle))
            context.fill(
                Path(
                    roundedRect: CGRect(
                        x: -piece.size.width / 2, y: -piece.size.height / 2,
                        width: piece.size.width, height: piece.size.height),
                    cornerRadius: piece.size.height / 2),
                with: .color(Color(nsColor: colors[index % 4])))
        }
    }
}
