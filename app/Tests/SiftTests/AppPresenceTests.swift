import Testing

@testable import Sift

struct AppPresenceTests {
    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)])
    func siftIsInTheDockWhenAskedOrWhileAWindowIsOpen(showsInDock: Bool, hasOpenWindow: Bool) {
        let policy = AppPresence.policy(showsInDock: showsInDock, hasOpenWindow: hasOpenWindow)
        #expect(policy == (showsInDock || hasOpenWindow ? .regular : .accessory))
    }

    @Test func onlySwitchingToSiftWithNothingOpenOpensAWindow() {
        func opens(_ inDock: Bool, _ window: Bool, _ otherwise: Bool) -> Bool {
            AppPresence.opensWindow(
                showsInDock: inDock, hasOpenWindow: window, activatedOtherwise: otherwise)
        }
        #expect(opens(true, false, false))
        #expect(!opens(false, false, false))
        #expect(!opens(true, true, false))
        #expect(!opens(true, false, true))
    }
}
