import Testing

@testable import Sift

struct UpdaterTests {
    @Test func onlyBuildsWithAFeedUpdateThemselves() {
        #expect(!Updater.canUpdate(["CFBundleVersion": "1"]))
        #expect(Updater.canUpdate(["SUFeedURL": "https://example.com/appcast.xml"]))
    }

    @Test func aScheduledUpdateStaysInTheMenuDuringACall() {
        let updater = Updater()
        #expect(updater.shouldShowScheduledUpdate())
        updater.activity = { .init(isOnCall: true) }
        #expect(!updater.shouldShowScheduledUpdate())
        updater.activity = { .init(isWorking: true) }
        #expect(!updater.shouldShowScheduledUpdate())

        updater.found("0.2.0", isShown: false)
        #expect(updater.status == .available("0.2.0") && !updater.isShowingUpdate)
        updater.finished()
        #expect(updater.status == .upToDate)
    }

    @Test func installingWaitsUntilTheNotesAreWritten() {
        let updater = Updater()
        var isWorking = true
        var installs = 0
        updater.activity = { .init(isWorking: isWorking) }

        #expect(updater.postpone { installs += 1 })
        updater.installWhenIdle()
        updater.finished()
        #expect(installs == 0 && updater.status == .waitingToInstall)

        isWorking = false
        updater.installWhenIdle()
        updater.installWhenIdle()
        #expect(installs == 1)
    }

    @Test func installingStartsAtOnceWhenIdle() {
        let updater = Updater()
        #expect(!updater.postpone { Issue.record("Sparkle installs by itself") })
        #expect(updater.status == .upToDate)
    }
}
