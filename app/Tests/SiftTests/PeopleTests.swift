import SiftKit
import Testing

@testable import Sift

struct PeopleTests {
    func person(_ name: String, _ email: String? = nil) -> Person { Person(name: name, email: email) }

    @Test func groupsByOrganizationLargestFirst() {
        let groups = PeopleGroup.groups(of: [
            person("Zed"), person("Al", "al@small.co"), person("Bo", "bo@big.com"),
            person("Cy", "cy@big.com"), person("Bo", "bo@big.com"),
        ])
        #expect(groups.map(\.name) == ["big.com", "small.co", "No email address"])
        #expect(groups.map(\.people.count) == [2, 1, 1])
        #expect(PeopleGroup.groups(of: [person("Zed")]).map(\.name) == [nil])
    }

    @Test func matchesPeopleAcrossOldAndNewMeetings() {
        let priya = person("Priya Shah", "priya@acme.com")
        #expect(priya.isSame(as: person("P. Shah", "priya@acme.com")))
        #expect(priya.isSame(as: person("priya shah")))
        #expect(!priya.isSame(as: person("Priya Shah", "priya@other.com")))
    }

    @Test(arguments: [("Priya Shah", "PS"), ("Ana de la Cruz", "AC"), ("priya", "P"), ("", "")])
    func initialsComeFromTheFirstAndLastNames(name: String, initials: String) {
        #expect(person(name).initials == initials)
    }

    @Test func colorsRepeatOnlyWhenTheyRunOut() {
        let people = ["Sean Fisher", "Al", "Bo", "Cy", "Di", "Ed", "Flo"].map { person($0) }
        let colors = AvatarColors(people: people, owner: "Sean Fisher")
        #expect(colors.isOwner(people[0]))
        #expect(Set(people[1...5].map { colors[$0] }) == Set(AvatarColors.palette))
        #expect(AvatarColors.palette.contains(colors[people[6]]))
        #expect(!AvatarColors.palette.contains(colors[people[0]]))
    }
}
