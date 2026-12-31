import Foundation
import Testing

@testable import SiftKit

struct CommandTests {
    @Test(arguments: [("sift://start", Command.start), ("SIFT://Toggle", .toggle), ("sift://library/", .library),
        ("sift://settings", .settings),
    ])
    func understandsLinks(link: String, command: Command) {
        #expect(Command(URL(string: link)!) == command)
    }

    @Test(arguments: ["sift://discard", "sift:start", "https://start", "sift://"])
    func ignoresAnythingElse(link: String) {
        #expect(URL(string: link).flatMap(Command.init) == nil)
    }
}

struct SyncLinkTests {
    @Test func readsTheCodeFromTheLinkTheApprovalPageOpens() {
        #expect(SyncLink(URL(string: "sift://sync/connected?code=abc123")!)?.code == "abc123")
        #expect(SyncLink(URL(string: "SIFT://Sync/connected?code=abc123&extra=1")!)?.code == "abc123")
    }

    @Test(arguments: [
        "sift://sync/connected", "sift://sync/connected?code=", "sift://sync/other?code=abc",
        "sift://start?code=abc", "https://sync/connected?code=abc",
    ])
    func ignoresAnythingElse(link: String) {
        #expect(SyncLink(URL(string: link)!) == nil)
    }
}
