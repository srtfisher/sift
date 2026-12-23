import AVFoundation
import Foundation
import SiftKit
import Testing

@testable import Sift

final class FakeMac {
    var microphone = AVAuthorizationStatus.notDetermined
    var grantsMicrophone = true
    var hearsCallAudio = true
    var assistant = AssistantStatus.ready
    var assistantError: String?
    var apps = Set(ConnectedApp.all)
    var asked: [Provider] = []
    var connected: Set<ConnectedApp> = []
    var hasRaycast = true
    var isInRaycast = false
    var raycastError: String?
    var connectionErrors: [ConnectedApp: String] = [:]
    var installs = 0
    var chimes = 0
    var opened: [String] = []
    var access = Permissions.BrowserAccess.notAsked

    struct Problem: LocalizedError { let errorDescription: String? }

    var services: SetupServices {
        SetupServices(
            microphone: { self.microphone },
            requestMicrophone: {
                self.microphone = self.grantsMicrophone ? .authorized : .denied
                return self.grantsMicrophone
            },
            hearsCallAudio: { _ in
                self.chimes += 1
                return self.hearsCallAudio
            },
            prepareSpeech: { _ in },
            status: { provider in
                self.asked.append(provider)
                if let error = self.assistantError { throw Problem(errorDescription: error) }
                return self.assistant
            },
            install: { _ in
                self.installs += 1
                self.assistant = .signedOut
            },
            signIn: { _ in self.assistant = .ready },
            stop: {},
            hasApp: { self.apps.contains($0) },
            isConnected: { self.connected.contains($0) },
            connect: { app in
                if let error = self.connectionErrors[app] { throw Problem(errorDescription: error) }
                self.connected.insert(app)
            },
            hasRaycast: { self.hasRaycast },
            isInRaycast: { self.isInRaycast },
            addToRaycast: {
                if let error = self.raycastError { throw Problem(errorDescription: error) }
                self.isInRaycast = true
            },
            browsers: { [Browser(id: "safari", name: "Safari")] },
            browserAccess: { _, _ in self.access },
            openPrivacySettings: { self.opened.append($0) })
    }
}

struct SetupModelTests {
    let mac = FakeMac()
    let defaults = UserDefaults(suiteName: "sift-tests-\(UUID().uuidString)")!

    func model(at step: SetupModel.Step? = nil) -> SetupModel {
        if let step { defaults.set(step.rawValue, forKey: "setupStep") }
        return SetupModel(services: mac.services, defaults: defaults)
    }

    func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    @Test func everyStepIsReachableInOrder() {
        let setup = model()
        var seen = [setup.step]
        while setup.step != .finish {
            setup.advance()
            seen.append(setup.step)
        }
        #expect(seen == SetupModel.Step.allCases)
        setup.goBack()
        #expect(setup.step == .login)
    }

    @Test func whatIsAlreadyAllowedIsNotAskedAgain() async throws {
        mac.microphone = .authorized
        defaults.set(true, forKey: "hasHeardCallAudio")
        let setup = model()
        setup.advance()
        #expect(setup.step == .microphone && setup.action == .advance)
        setup.advance()
        #expect(setup.step == .callAudio && setup.action == .advance)
        setup.advance()
        setup.advance()
        try await wait { setup.assistant == .ready }
        #expect(setup.action == .advance && mac.chimes == 0)
    }

    @Test func aDeniedMicrophoneLeadsToSettingsAndIsNoticedOnReturn() async throws {
        mac.grantsMicrophone = false
        let setup = model(at: .microphone)
        setup.refresh()
        setup.perform(setup.action)
        try await wait { setup.microphone == .blocked }
        setup.perform(setup.action)
        #expect(mac.opened == ["Privacy_Microphone"])
        mac.microphone = .authorized
        setup.refresh()
        #expect(setup.action == .advance)
    }

    @Test func callAudioIsTestedAgainOnlyAfterAVisitToSettings() async throws {
        mac.hearsCallAudio = false
        let setup = model(at: .callAudio)
        setup.perform(setup.action)
        try await wait { setup.callAudio == .blocked }
        setup.refresh()
        #expect(mac.chimes == 1)
        setup.perform(setup.action)
        mac.hearsCallAudio = true
        setup.refresh()
        try await wait { setup.callAudio == .done }
        #expect(mac.chimes == 2)
        #expect(model().callAudio == .done)
    }

    @Test func theAssistantIsInstalledThenSignedIn() async throws {
        mac.assistant = .notInstalled
        let setup = model(at: .assistant)
        setup.refresh()
        try await wait { setup.assistant == .notInstalled }
        #expect(mac.installs == 0 && setup.action == .install)
        setup.perform(.install)
        #expect(setup.action == .wait)
        try await wait { setup.assistant == .signedOut }
        setup.perform(setup.action)
        try await wait { setup.assistant == .ready }
        #expect(mac.installs == 1)
    }

    @Test func aProblemCanBeCheckedAgain() async throws {
        mac.assistantError = "Needs an update."
        let setup = model(at: .assistant)
        setup.refresh()
        try await wait { setup.assistant == .problem("Needs an update.") }
        mac.assistantError = nil
        setup.perform(setup.action)
        try await wait { setup.assistant == .ready }
    }

    @Test func choosingAnotherProviderChecksThatOne() async throws {
        let setup = model(at: .assistant)
        setup.refresh()
        try await wait { setup.assistant == .ready }
        mac.assistant = .signedOut
        setup.use(.openAi)
        #expect(setup.assistant == .checking)
        try await wait { setup.assistant == .signedOut }
        #expect(mac.asked.last == .openAi && setup.action == .signIn)
    }

    @Test func theEndListsWhatIsMissingAndReturnsAfterFixingIt() async throws {
        mac.assistant = .signedOut
        mac.microphone = .authorized
        let setup = model(at: .speech)
        setup.goBack()
        setup.advance()
        try await wait { setup.assistant == .signedOut && setup.speech == .done }
        #expect(setup.missing == [.callAudio, .assistant])
        setup.fix(.callAudio)
        setup.perform(setup.action)
        try await wait { setup.callAudio == .done }
        setup.advance()
        #expect(setup.step == .finish)
        #expect(!setup.missing.contains(.callAudio))
    }

    @Test func setupResumesWhereItWasUntilFinished() {
        let setup = model()
        setup.advance()
        setup.advance()
        #expect(model().step == .callAudio)
        setup.finish()
        #expect(model().step == .welcome)
    }

    @Test func meetingsAreConnectedOnlyWhenAsked() async throws {
        mac.connectionErrors = [.claudeDesktop: "Try again.", .chatGpt: "Not now."]
        let setup = model(at: .connect)
        setup.refresh()
        try await wait { setup.assistant == .ready }
        #expect(setup.action == .connectApps && mac.connected.isEmpty)
        setup.perform(setup.action)
        try await wait { setup.connections == [.claudeCode: .done, .claudeDesktop: .failed("Try again."), .chatGpt: .failed("Not now.")] }
        mac.connectionErrors = [:]
        setup.perform(setup.action)
        try await wait { setup.action == .advance }
        #expect(mac.connected == Set(ConnectedApp.all))
        mac.connected = [.claudeCode]
        setup.refresh()
        try await wait { setup.action == .connectApps }
    }

    @Test func onlyInstalledAppsAreOffered() {
        mac.apps = [.claudeDesktop]
        let setup = model(at: .connect)
        setup.refresh()
        #expect(setup.apps == [.claudeDesktop])
        mac.apps = []
        setup.refresh()
        #expect(setup.apps.isEmpty && setup.action == .advance)
    }

    @Test func siftIsAddedToRaycastOnlyWhenAsked() async throws {
        mac.raycastError = "Try again."
        let setup = model(at: .raycast)
        setup.refresh()
        #expect(setup.action == .addToRaycast && !mac.isInRaycast)
        setup.perform(setup.action)
        try await wait { setup.raycast == .failed("Try again.") }
        mac.raycastError = nil
        setup.perform(setup.action)
        try await wait { setup.raycast == .done }
        #expect(setup.action == .advance)
        mac.isInRaycast = false
        setup.refresh()
        #expect(setup.action == .addToRaycast)
    }

    @Test func raycastIsSkippedWhenItIsNotInstalled() {
        mac.hasRaycast = false
        let setup = model(at: .connect)
        setup.advance()
        #expect(setup.step == .login)
        setup.goBack()
        #expect(setup.step == .connect && !setup.steps.contains(.raycast))
    }

    @Test func setupCarriesOnWhenRaycastIsRemovedPartway() {
        mac.hasRaycast = false
        let setup = model(at: .raycast)
        #expect(setup.steps.contains(.raycast) && setup.action == .advance)
        setup.advance()
        #expect(setup.step == .login)
    }

    @Test func everyRaycastCommandOpensALinkSiftKnows() throws {
        struct Manifest: Decodable {
            struct Command: Decodable { let name: String }
            let commands: [Command]
        }
        let folder = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../raycast").standardized
        let manifest = try JSONDecoder().decode(
            Manifest.self, from: Data(contentsOf: folder.appending(path: "package.json")))
        #expect(!manifest.commands.isEmpty)
        for command in manifest.commands {
            let script = try String(
                contentsOf: folder.appending(path: "\(command.name).js"), encoding: .utf8)
            #expect(script.contains("\"sift://\(command.name)\""))
            #expect(Command(rawValue: command.name) != nil)
        }
    }

    @Test func aClosedBrowserKeepsItsLastAnswer() async throws {
        mac.access = .allowed
        let setup = model(at: .browsers)
        setup.refresh()
        try await wait { setup.browsers.first?.access == .allowed }
        mac.access = .notRunning
        setup.refresh()
        try await Task.sleep(for: .milliseconds(50))
        #expect(setup.browsers.first?.access == .allowed)
    }
}
