import Foundation
import Testing

@testable import Sift

struct ArrivalTests {
    let times = stride(from: 0, through: ArrivalPath.duration, by: 0.02)

    @Test func dotsStayClearOfTheTextUntilTheyAreInLine() {
        let area = CGRect(x: 440, y: 60, width: 250, height: 100)
        let path = ArrivalPath(freeArea: area, lineY: 182, start: 35)
        for time in times {
            for dot in (0..<ArrivalPath.count).map({ path.dot($0, at: time) })
            where dot.opacity > 0 && dot.point.y < 181 {
                #expect(dot.point.x >= area.minX && dot.point.x <= area.maxX)
            }
        }
    }

    @Test func withoutEmptySpaceDotsKeepToTheLine() {
        let area = CGRect(x: 380, y: 60, width: 20, height: 100)
        let path = ArrivalPath(freeArea: area, lineY: 182, start: 35)
        for time in times {
            #expect((0..<ArrivalPath.count).allSatisfy { path.dot($0, at: time).point.y == 182 })
        }
    }

    @Test(arguments: [20.0, 250.0])
    func everyDotLeavesForTheSidebar(width: Double) {
        let area = CGRect(x: 440, y: 60, width: width, height: 100)
        let path = ArrivalPath(freeArea: area, lineY: 182, start: 35)
        for index in 0..<ArrivalPath.count {
            #expect(path.dot(index, at: ArrivalPath.duration).point.x < 0)
        }
    }
}
