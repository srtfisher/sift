import AppKit
import SiftKit
import SwiftUI
import Testing

@testable import Sift

struct MenuTests {
    @Test(arguments: [(0, "0m"), (59, "59m"), (60, "1h"), (61, "1h 1m"), (125, "2h 5m")])
    func longCallsAreCountedInHours(minutes: Int, shown: String) {
        #expect(MenuBarLabel.length(minutes, .narrow) == shown)
    }

    @Test func recentMeetingsShowTheirDay() throws {
        let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: .now))
        let meeting = ArchivedMeeting(
            folder: "A", id: "A", title: "Daily Scrum",
            startedAt: Int64(yesterday.timeIntervalSince1970 * 1000), app: nil, attendees: [],
            people: [], location: nil, eventLink: nil, tags: [], hasOpenItems: false, snippet: nil)
        let menu = NSHostingMenu(rootView: RecentMeetingButton(meeting: meeting) {})
        menu.update()
        let item = try #require(menu.items.first)
        #expect(item.title == "Daily Scrum")
        #expect(item.subtitle == "Yesterday")
    }
}
