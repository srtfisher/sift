import SwiftUI
import Testing

@testable import Sift

struct FlowLayoutTests {
    @Test func wrapsWhatDoesNotFit() {
        func height(width: CGFloat) -> CGFloat {
            let view = FlowLayout(spacing: 6) {
                ForEach(0..<4, id: \.self) { _ in Color.clear.frame(width: 50, height: 20) }
            }
            return NSHostingController(rootView: view)
                .sizeThatFits(in: NSSize(width: width, height: 500)).height
        }
        #expect(height(width: 400) == 20)
        #expect(height(width: 120) == 46)
    }
}
