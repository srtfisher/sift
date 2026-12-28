import CoreGraphics
import Testing

@testable import Sift

struct ScrollPinTests {
    func place(_ offset: CGFloat, of content: CGFloat) -> ScrollPin.Place {
        .init(offset: offset, visible: 100, content: content)
    }

    @Test func followsNewLinesUntilTheReaderScrollsUp() {
        var pin = ScrollPin()
        let moves = [
            (place(400, of: 500), place(400, of: 600), true),
            (place(500, of: 600), place(300, of: 600), false),
            (place(300, of: 600), place(300, of: 700), false),
            (place(300, of: 700), place(600, of: 700), false),
            (place(600, of: 700), place(600, of: 800), true),
        ]
        for (old, new, scrolls) in moves {
            let result = pin.move(from: old, to: new)
            #expect(result == scrolls)
        }
    }

    @Test func aLineGoingAwayIsNotScrollingUp() {
        var pin = ScrollPin()
        _ = pin.move(from: place(400, of: 500), to: place(200, of: 450))
        #expect(pin.isPinned)
    }
}
