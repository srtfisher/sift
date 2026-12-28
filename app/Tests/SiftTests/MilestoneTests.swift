import Foundation
import Testing

@testable import Sift

struct MilestoneTests {
    @Test func everyPieceFallsOutOfATallWindowBeforeTheMessageGoes() {
        let window = CGSize(width: 1200, height: 2000)
        for index in 0..<Confetti.count {
            #expect(Confetti.piece(index, at: MilestoneView.duration, in: window).point.y > window.height)
        }
    }
}
