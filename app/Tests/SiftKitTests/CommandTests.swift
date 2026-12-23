import Foundation
import Testing

@testable import SiftKit

struct CommandTests {
    @Test(arguments: [("sift://start", Command.start), ("SIFT://Toggle", .toggle), ("sift://library/", .library)])
    func understandsLinks(link: String, command: Command) {
        #expect(Command(URL(string: link)!) == command)
    }

    @Test(arguments: ["sift://discard", "sift:start", "https://start", "sift://"])
    func ignoresAnythingElse(link: String) {
        #expect(URL(string: link).flatMap(Command.init) == nil)
    }
}
