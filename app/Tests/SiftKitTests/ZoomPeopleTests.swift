import Testing

@testable import SiftKit

struct ZoomPeopleTests {
    let owner = "Sean Fisher"
    let me = "Sean Fisher (he/him), Computer audio muted, Video on"
    let marcus = "Marcus Lee, Computer audio muted, Video off"
    let priya = "Shah, Priya | Acme, Computer audio unmuted, Video on"

    func panel(_ count: Int) -> String { "Open participants panel, closed, \(count) participants" }

    @Test func findsWhoIsUnmuted() {
        let all = ["Gallery view", me, marcus, priya, "Mute my audio", panel(3)]
        #expect(ZoomPeople.unmuted(in: all, owner: owner) == ["Shah, Priya | Acme"])
        #expect(ZoomPeople.unmuted(in: [me, marcus, panel(2)], owner: owner) == [])
    }

    @Test func readsTheNamesOfWhoeverIsInView() {
        #expect(ZoomPeople.names(in: ["Gallery view", me, marcus, panel(5)]) == ["Sean Fisher (he/him)", "Marcus Lee"])
    }

    @Test func saysNothingUnlessEveryoneIsInView() {
        #expect(ZoomPeople.unmuted(in: [me, priya, panel(3)], owner: owner) == nil)
        #expect(ZoomPeople.unmuted(in: [me, priya], owner: owner) == nil)
    }

    @Test func saysNothingWhenTheOwnerCannotBeToldApart() {
        #expect(ZoomPeople.unmuted(in: [marcus, priya, panel(2)], owner: owner) == nil)
    }
}
