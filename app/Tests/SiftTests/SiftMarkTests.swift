import AppKit
import Testing

@testable import Sift

struct SiftMarkTests {
    @Test func menuBarIconFollowsTheMenuBarColor() {
        #expect(SiftMark.image().isTemplate && ListeningMark.frames.allSatisfy(\.isTemplate))
    }

    @Test func drawingStaysInsideTheGrid() {
        let grid = CGRect(x: 0, y: 0, width: SiftMark.grid, height: SiftMark.grid)
        #expect(grid.contains(SiftMark.bubble().boundingBoxOfPath))
        #expect(grid.contains(SiftMark.drop.boundingBoxOfPath))
    }

    @Test func holesGoAllTheWayThrough() {
        let hole = CGPoint(x: 10.1, y: 2.9)
        #expect(!SiftMark.bubble().contains(hole))
        #expect(SiftMark.bubble(holes: false).contains(hole))
    }

    @Test func movingHolesNeverChangeTheOutline() {
        let outline = SiftMark.bubble().union(SiftMark.drop).boundingBoxOfPath
        for phase in stride(from: 0, through: 1, by: 0.125) {
            let box = SiftMark.flowing(phase).boundingBoxOfPath
            #expect(abs(box.width - outline.width) < 0.01 && abs(box.height - outline.height) < 0.01)
        }
        let middle = CGPoint(x: 9, y: 7.9)
        let isOpen = stride(from: 0, to: 1, by: 0.125).map { !SiftMark.flowing($0).contains(middle) }
        #expect(isOpen.contains(true) && isOpen.contains(false))
    }
}
