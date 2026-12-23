import SwiftUI

/// Sift's logo for the menu bar while it records, with the holes running along the S
/// for a moment every 10 seconds.
struct ListeningMark: View {
    static let frames = (0..<12).map { SiftMark.image(of: SiftMark.flowing(CGFloat($0) / 12)) }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frame = 0

    var body: some View {
        Image(nsImage: reduceMotion ? SiftMark.image() : Self.frames[frame])
            .task(id: reduceMotion) {
                frame = 0
                guard !reduceMotion else { return }
                // Moving all the time would take about 14% of a CPU core for as long as the call lasts.
                repeat {
                    for step in 1...Self.frames.count * 2 {
                        guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
                        frame = step % Self.frames.count
                    }
                } while (try? await Task.sleep(for: .seconds(7.6))) != nil
            }
    }
}
