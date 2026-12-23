import AppKit
import Testing

@testable import Sift

struct SiftMarkTests {
    @Test func menuBarIconFollowsTheMenuBarColor() {
        #expect(SiftMark.image().isTemplate && SiftMark.image(isListening: true).isTemplate)
    }

    @Test func drawingStaysInsideTheGrid() {
        let grid = CGRect(x: 0, y: 0, width: SiftMark.grid, height: SiftMark.grid)
        #expect(grid.contains(SiftMark.bubble().boundingBoxOfPath))
        #expect(grid.contains(SiftMark.drop.boundingBoxOfPath))
        #expect(grid.contains(SiftMark.listening.boundingBoxOfPath))
    }

    @Test func holesGoAllTheWayThrough() {
        let hole = CGPoint(x: 10.1, y: 2.9)
        #expect(!SiftMark.bubble().contains(hole))
        #expect(SiftMark.bubble(holes: false).contains(hole))
    }
}
