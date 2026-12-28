import Testing

@testable import Sift

@Suite(.serialized)
struct PanelTests {
    let panel = PanelController()

    func ask(_ app: String) {
        panel.show(.ask(app: app), actions: .init(), call: app)
    }

    @Test func anOfferComesBackAfterOtherNews() {
        ask("Zoom")
        panel.show(.ready(title: "Earlier"), actions: .init())
        #expect(panel.content == .ready(title: "Earlier") && panel.isAsking)
        panel.dismiss()
        #expect(panel.content == .ask(app: "Zoom") && panel.isPill)
        panel.dismiss()
        #expect(panel.content == nil && !panel.isAsking)
    }

    @Test func anOfferEndsWithItsCallEvenWhileCovered() {
        ask("Zoom")
        panel.show(.ready(title: "Earlier"), actions: .init())
        panel.withdraw(call: "Zoom")
        #expect(panel.content == .ready(title: "Earlier") && !panel.isAsking)
        panel.dismiss()
        #expect(panel.content == nil)
    }

    @Test func askingAgainAboutTheSameCallLeavesOneOffer() {
        ask("Zoom")
        ask("Zoom")
        panel.dismiss()
        #expect(panel.content == nil && !panel.isAsking)

        ask("Zoom")
        panel.show(.ready(title: "Earlier"), actions: .init())
        ask("Zoom")
        panel.dismiss()
        #expect(panel.content == nil && !panel.isAsking)
    }

    @Test func aLinkHasToBeConfirmed() {
        #expect(PanelContent.askForLink.primaryLabel == "Start Sift")
        #expect(PanelContent.askForLink.secondaryLabel == "Not Now")
    }

    @Test func aCrashCanBeReportedOrDismissed() {
        #expect(PanelContent.crashed.primaryLabel == "Report…")
        #expect(PanelContent.crashed.secondaryLabel == "Dismiss")
    }

    @Test func aFailedStartGoesAwayWhenTheCallEnds() {
        panel.show(.problem("No microphone", action: "Try Again"), actions: .init(), call: "Zoom")
        panel.withdraw(call: "Slack")
        #expect(panel.content != nil)
        panel.withdraw(call: "Zoom")
        #expect(panel.content == nil)
    }
}
