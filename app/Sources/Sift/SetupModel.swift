import AVFoundation
import SiftKit
import SwiftUI

/// What setup needs from the Mac and from Claude.
struct SetupServices {
    var microphone: () -> AVAuthorizationStatus
    var requestMicrophone: () async -> Bool
    var hearsCallAudio: (Duration) async -> Bool
    var prepareSpeech: (@escaping @MainActor (Progress) -> Void) async throws -> Void
    var claudeStatus: () async throws -> ClaudeStatus
    var installClaude: () async throws -> Void
    var signInToClaude: () async throws -> Void
    var stopClaude: () -> Void
    var hasClaudeDesktop: () -> Bool
    var isConnected: (ClaudeApp) async throws -> Bool
    var connect: (ClaudeApp) async throws -> Void
    var hasRaycast: () -> Bool
    var isInRaycast: () -> Bool
    var addToRaycast: () async throws -> Void
    var browsers: () -> [Browser]
    var browserAccess: (_ id: String, _ asking: Bool) async -> Permissions.BrowserAccess
    var openPrivacySettings: (String) -> Void
}

struct Browser: Identifiable, Equatable {
    let id: String
    let name: String
    var access = Permissions.BrowserAccess.notAsked
    var isAsking = false
}

/// Walks a new owner through what Sift needs, one step at a time.
@Observable
final class SetupModel {
    enum Step: String, CaseIterable {
        case welcome, microphone, callAudio, speech, claude, browsers, notesFolder, askClaude, raycast, login, finish
    }

    enum Status: Equatable { case todo, working, done, blocked, failed(String) }

    enum ClaudeState: Equatable {
        case checking, notInstalled, installing, signedOut, signingIn, ready, problem(String)
    }

    enum Action: Equatable {
        case advance, allowMicrophone, openMicrophoneSettings, testCallAudio, openCallAudioSettings
        case downloadSpeech, installClaude, signIn, checkClaude, connectApps, addToRaycast, wait
    }

    private(set) var step: Step
    private(set) var microphone = Status.todo
    private(set) var callAudio = Status.todo
    private(set) var speech = Status.todo
    private(set) var speechDownload: Progress?
    private(set) var claude = ClaudeState.checking
    /// Which apps can read past meetings.
    private(set) var connections: [ClaudeApp: Status] = [:]
    private(set) var hasClaudeDesktop = false
    private(set) var hasRaycast = false
    private(set) var raycast = Status.todo
    private(set) var browsers: [Browser] = []
    var opensAtLogin = true

    @ObservationIgnored private let services: SetupServices
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var returnsToFinish = false
    @ObservationIgnored private var wentToCallAudioSettings = false
    @ObservationIgnored private var claudeTask: Task<Void, Never>?
    @ObservationIgnored private var connectionTasks: [ClaudeApp: Task<Void, Never>] = [:]

    init(services: SetupServices, defaults: UserDefaults = .standard) {
        self.services = services
        self.defaults = defaults
        // Turning on a permission can make macOS quit and reopen Sift partway through.
        step = defaults.string(forKey: "setupStep").flatMap(Step.init) ?? .welcome
        if defaults.bool(forKey: "hasHeardCallAudio") { callAudio = .done }
        checkRaycast()
    }

    // MARK: Moving between steps

    var steps: [Step] {
        Step.allCases.filter { $0 != .raycast || hasRaycast || step == .raycast }
    }

    var action: Action {
        switch step {
        case .microphone:
            switch microphone {
            case .done: .advance
            case .working: .wait
            case .blocked: .openMicrophoneSettings
            case .todo, .failed: .allowMicrophone
            }
        case .callAudio:
            switch callAudio {
            case .done: .advance
            case .working: .wait
            case .blocked: .openCallAudioSettings
            case .todo, .failed: .testCallAudio
            }
        case .speech:
            if case .failed = speech { .downloadSpeech } else { .advance }
        case .claude:
            switch claude {
            case .ready: .advance
            case .checking, .installing, .signingIn: .wait
            case .notInstalled: .installClaude
            case .signedOut: .signIn
            case .problem: .checkClaude
            }
        case .askClaude:
            if apps.contains(where: { connections[$0] == .working }) {
                .wait
            } else {
                apps.isEmpty || isFullyConnected ? .advance : .connectApps
            }
        case .raycast:
            switch raycast {
            case .done: .advance
            case .working: .wait
            case .todo, .blocked, .failed: hasRaycast ? .addToRaycast : .advance
            }
        case .welcome, .browsers, .notesFolder, .login, .finish: .advance
        }
    }

    func perform(_ action: Action) {
        switch action {
        case .advance: advance()
        case .allowMicrophone: allowMicrophone()
        case .openMicrophoneSettings: services.openPrivacySettings("Privacy_Microphone")
        case .testCallAudio: testCallAudio()
        case .openCallAudioSettings:
            wentToCallAudioSettings = true
            services.openPrivacySettings("Privacy_ScreenCapture")
        case .downloadSpeech: downloadSpeech()
        case .installClaude: installClaude()
        case .signIn: signIn()
        case .checkClaude: checkClaude()
        case .connectApps: for app in apps where connections[app] != .done { connect(app) }
        case .addToRaycast: addToRaycast()
        case .wait: break
        }
    }

    func advance() {
        let next = steps.firstIndex(of: step)! + 1
        show(returnsToFinish ? .finish : steps.dropFirst(next).first ?? .finish)
    }

    func goBack() {
        let index = steps.firstIndex(of: step)!
        if index > 0 { show(steps[index - 1]) }
    }

    /// Opens one step to put something right, and then returns to the end.
    func fix(_ step: Step) {
        show(step)
        returnsToFinish = true
    }

    func restart() { show(.welcome) }

    func finish() { defaults.removeObject(forKey: "setupStep") }

    private func show(_ step: Step) {
        returnsToFinish = false
        self.step = step
        defaults.set(step.rawValue, forKey: "setupStep")
        refresh()
    }

    /// What Sift cannot do its job without, and does not have yet.
    var missing: [Step] {
        var missing: [Step] = []
        if microphone != .done { missing.append(.microphone) }
        if callAudio != .done { missing.append(.callAudio) }
        if speech != .done && speech != .working { missing.append(.speech) }
        if ![.ready, .checking, .installing].contains(claude) { missing.append(.claude) }
        return missing
    }

    // MARK: Checking

    /// Catches up with whatever changed in System Settings or the browser.
    func refresh() {
        if microphone != .working {
            microphone =
                switch services.microphone() {
                case .authorized: .done
                case .denied, .restricted: .blocked
                default: .todo
                }
        }
        if step == .callAudio && callAudio == .blocked && wentToCallAudioSettings {
            testCallAudio(waitingUpTo: .seconds(4))
        }
        if ![.installing, .signingIn].contains(claude) { checkClaude() }
        hasClaudeDesktop = services.hasClaudeDesktop()
        for app in ClaudeApp.all where connections[app] != .working { checkConnection(app) }
        checkRaycast()
        refreshBrowsers()
        // Returns at once when the model is already here, so this also serves as the check.
        if speech == .todo && steps.firstIndex(of: step)! >= steps.firstIndex(of: .speech)! {
            downloadSpeech()
        }
    }

    private func allowMicrophone() {
        microphone = .working
        Task { microphone = await services.requestMicrophone() ? .done : .blocked }
    }

    /// The default is long enough to read and answer the permission question the first time.
    func testCallAudio(waitingUpTo limit: Duration = .seconds(20)) {
        guard callAudio != .working else { return }
        callAudio = .working
        wentToCallAudioSettings = false
        Task { callAudioHeard(await services.hearsCallAudio(limit)) }
    }

    /// macOS cannot say whether call audio is allowed, so the last answer is remembered.
    func callAudioHeard(_ heard: Bool) {
        callAudio = heard ? .done : .blocked
        defaults.set(heard, forKey: "hasHeardCallAudio")
    }

    private func downloadSpeech() {
        speech = .working
        Task {
            do {
                try await services.prepareSpeech { self.speechDownload = $0 }
                speech = .done
            } catch { speech = .failed(error.localizedDescription) }
            speechDownload = nil
        }
    }

    // MARK: Claude

    func checkClaude() {
        if case .problem = claude { claude = .checking }
        changeClaude {}
    }

    private func installClaude() {
        claude = .installing
        changeClaude { try await self.services.installClaude() }
    }

    private func signIn() {
        claude = .signingIn
        changeClaude { try await self.services.signInToClaude() }
    }

    func stopClaude() {
        claudeTask?.cancel()
        services.stopClaude()
        claude = .checking
        checkClaude()
    }

    private func changeClaude(_ work: @escaping () async throws -> Void) {
        claudeTask?.cancel()
        claudeTask = Task {
            var result: ClaudeState
            do {
                try await work()
                result =
                    switch try await services.claudeStatus() {
                    case .notInstalled: .notInstalled
                    case .signedOut: .signedOut
                    case .ready: .ready
                    }
            } catch { result = .problem(error.localizedDescription) }
            // A stopped or repeated check must not overwrite the one that replaced it.
            if (try? await Task.sleep(for: .zero)) != nil { claude = result }
        }
    }

    // MARK: Apps that can read past meetings

    var apps: [ClaudeApp] {
        ClaudeApp.all.filter { app in
            switch app {
            case .code: ![.notInstalled, .installing].contains(claude)
            case .desktop: hasClaudeDesktop
            }
        }
    }

    var isFullyConnected: Bool {
        !apps.isEmpty && apps.allSatisfy { connections[$0] == .done }
    }

    private func checkConnection(_ app: ClaudeApp) {
        connectionTasks[app]?.cancel()
        connectionTasks[app] = Task {
            guard let connected = try? await services.isConnected(app), !Task.isCancelled else {
                return
            }
            if connected {
                connections[app] = .done
            } else if connections[app] == .done {
                connections[app] = .todo
            }
        }
    }

    func connect(_ app: ClaudeApp) {
        connectionTasks[app]?.cancel()
        connections[app] = .working
        connectionTasks[app] = Task {
            do {
                try await services.connect(app)
                connections[app] = .done
            } catch { connections[app] = .failed(error.localizedDescription) }
        }
    }

    // MARK: Raycast

    private func checkRaycast() {
        hasRaycast = services.hasRaycast()
        guard raycast != .working else { return }
        if services.isInRaycast() {
            raycast = .done
        } else if raycast == .done {
            raycast = .todo
        }
    }

    private func addToRaycast() {
        raycast = .working
        Task {
            do {
                try await services.addToRaycast()
                raycast = .done
            } catch { raycast = .failed(error.localizedDescription) }
        }
    }

    // MARK: Browsers

    private func refreshBrowsers() {
        let known = browsers
        browsers = services.browsers().map { browser in
            known.first { $0.id == browser.id } ?? browser
        }
        for browser in browsers where !browser.isAsking {
            Task { set(await services.browserAccess(browser.id, false), for: browser.id) }
        }
    }

    func allowBrowser(_ id: String) {
        guard let index = browsers.firstIndex(where: { $0.id == id }), !browsers[index].isAsking
        else { return }
        browsers[index].isAsking = true
        Task {
            let access = await services.browserAccess(id, true)
            if let index = browsers.firstIndex(where: { $0.id == id }) {
                browsers[index].isAsking = false
            }
            set(access, for: id)
        }
    }

    private func set(_ access: Permissions.BrowserAccess, for id: String) {
        guard let index = browsers.firstIndex(where: { $0.id == id }), !browsers[index].isAsking
        else { return }
        // A browser that was closed has not taken back its answer.
        if access == .notRunning && [.allowed, .denied].contains(browsers[index].access) { return }
        browsers[index].access = access
    }

    func openAutomationSettings() { services.openPrivacySettings("Privacy_Automation") }
}

extension SetupServices {
    static func live(_ engine: Engine) -> Self {
        Self(
            microphone: { Permissions.microphone },
            requestMicrophone: { await Permissions.requestMicrophone() },
            hearsCallAudio: { await Permissions.canHearCallAudio(waitingUpTo: $0) },
            prepareSpeech: { downloading in
                try await Transcriber.prepare { progress in
                    await MainActor.run { downloading(progress) }
                }
            },
            claudeStatus: { try await offMain { try engine.claudeStatus() } },
            installClaude: { try await offMain { try engine.installClaude() } },
            signInToClaude: { try await offMain { try engine.signInToClaude() } },
            stopClaude: { engine.cancelClaudeSetup() },
            hasClaudeDesktop: {
                NSWorkspace.shared.urlForApplication(
                    withBundleIdentifier: "com.anthropic.claudefordesktop") != nil
            },
            isConnected: { app in
                guard let server = MeetingAccess.server?.path else { return false }
                return try await offMain { try engine.isConnected(app: app, server: server) }
            },
            connect: { app in
                guard let server = MeetingAccess.server?.path else { throw MeetingAccess.NotInstalled() }
                try await offMain { try engine.connect(app: app, server: server) }
            },
            hasRaycast: { Raycast.isSupported },
            isInRaycast: { Raycast.hasSift },
            addToRaycast: { try await Raycast.addSift() },
            browsers: {
                engine.supportedBrowsers().compactMap { id in
                    NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map {
                        Browser(id: id, name: $0.deletingPathExtension().lastPathComponent)
                    }
                }
            },
            browserAccess: { id, asking in
                if asking { await open(id) }
                return await Permissions.browserAccess(id, asking: asking)
            },
            openPrivacySettings: AppModel.openPrivacySettings)
    }

    /// macOS can only ask about a browser that is running.
    private static func open(_ bundleID: String) async {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}
