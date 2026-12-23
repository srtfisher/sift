import AVFoundation
import SiftKit
import SwiftUI

/// What setup needs from the Mac and from whoever writes the notes.
struct SetupServices {
    var microphone: () -> AVAuthorizationStatus
    var requestMicrophone: () async -> Bool
    var hearsCallAudio: (Duration) async -> Bool
    var prepareSpeech: (@escaping @MainActor (Progress) -> Void) async throws -> Void
    var status: (Provider) async throws -> AssistantStatus
    var install: (Provider) async throws -> Void
    var signIn: (Provider) async throws -> Void
    var stop: () -> Void
    var hasApp: (ConnectedApp) -> Bool
    var isConnected: (ConnectedApp) async throws -> Bool
    var connect: (ConnectedApp) async throws -> Void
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
        case welcome, microphone, callAudio, speech, assistant, browsers, notesFolder, connect, raycast, login, finish
    }

    enum Status: Equatable { case todo, working, done, blocked, failed(String) }

    enum AssistantState: Equatable {
        case checking, notInstalled, installing, signedOut, signingIn, ready, problem(String)
    }

    enum Action: Equatable {
        case advance, allowMicrophone, openMicrophoneSettings, testCallAudio, openCallAudioSettings
        case downloadSpeech, install, signIn, checkAssistant, connectApps, addToRaycast, wait
    }

    private(set) var step: Step
    private(set) var microphone = Status.todo
    private(set) var callAudio = Status.todo
    private(set) var speech = Status.todo
    private(set) var speechDownload: Progress?
    /// Who writes the notes.
    private(set) var provider: Provider
    private(set) var assistant = AssistantState.checking
    /// Which apps can read past meetings.
    private(set) var connections: [ConnectedApp: Status] = [:]
    /// The apps on this Mac that can read past meetings.
    private(set) var apps: [ConnectedApp] = []
    private(set) var hasRaycast = false
    private(set) var raycast = Status.todo
    private(set) var browsers: [Browser] = []
    var opensAtLogin = true

    @ObservationIgnored private let services: SetupServices
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var returnsToFinish = false
    @ObservationIgnored private var wentToCallAudioSettings = false
    @ObservationIgnored private var assistantTask: Task<Void, Never>?
    @ObservationIgnored private var connectionTasks: [ConnectedApp: Task<Void, Never>] = [:]

    init(services: SetupServices, provider: Provider = .claude, defaults: UserDefaults = .standard) {
        self.provider = provider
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
        case .assistant:
            switch assistant {
            case .ready: .advance
            case .checking, .installing, .signingIn: .wait
            case .notInstalled: .install
            case .signedOut: .signIn
            case .problem: .checkAssistant
            }
        case .connect:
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
        case .install: install()
        case .signIn: signIn()
        case .checkAssistant: checkAssistant()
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
        if ![.ready, .checking, .installing].contains(assistant) { missing.append(.assistant) }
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
        if !isSettingUpAssistant { checkAssistant() }
        findApps()
        for app in ConnectedApp.all where connections[app] != .working { checkConnection(app) }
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

    // MARK: Who writes the notes

    var isSettingUpAssistant: Bool { [.installing, .signingIn].contains(assistant) }

    func use(_ provider: Provider) {
        self.provider = provider
        stopAssistant()
    }

    func checkAssistant() {
        if case .problem = assistant { assistant = .checking }
        changeAssistant { _ in }
    }

    private func install() {
        assistant = .installing
        changeAssistant { try await self.services.install($0) }
    }

    private func signIn() {
        assistant = .signingIn
        changeAssistant { try await self.services.signIn($0) }
    }

    func stopAssistant() {
        assistantTask?.cancel()
        services.stop()
        assistant = .checking
        checkAssistant()
    }

    private func changeAssistant(_ work: @escaping (Provider) async throws -> Void) {
        assistantTask?.cancel()
        assistantTask = Task { [provider] in
            var result: AssistantState
            do {
                try await work(provider)
                result =
                    switch try await services.status(provider) {
                    case .notInstalled: .notInstalled
                    case .signedOut: .signedOut
                    case .ready: .ready
                    }
            } catch { result = .problem(error.localizedDescription) }
            // A stopped or repeated check must not overwrite the one that replaced it.
            guard (try? await Task.sleep(for: .zero)) != nil else { return }
            assistant = result
            findApps()
        }
    }

    // MARK: Apps that can read past meetings

    private func findApps() { apps = ConnectedApp.all.filter(services.hasApp) }

    var isFullyConnected: Bool {
        !apps.isEmpty && apps.allSatisfy { connections[$0] == .done }
    }

    private func checkConnection(_ app: ConnectedApp) {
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

    func connect(_ app: ConnectedApp) {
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
            status: { provider in try await offMain { try engine.status(provider: provider) } },
            install: { provider in try await offMain { try engine.install(provider: provider) } },
            signIn: { provider in try await offMain { try engine.signIn(provider: provider) } },
            stop: { engine.cancelSetup() },
            hasApp: { app in
                switch app {
                case .claudeCode: engine.isInstalled(provider: .claude)
                case .claudeDesktop:
                    NSWorkspace.shared.urlForApplication(
                        withBundleIdentifier: "com.anthropic.claudefordesktop") != nil
                case .chatGpt: engine.isInstalled(provider: .openAi)
                }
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
