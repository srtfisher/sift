import Network
import ServiceManagement
import SiftKit
import SwiftUI

@Observable
final class AppModel {
    struct Active {
        let recording: Recording
        let recorder: CallRecorder
        let activity: NSObjectProtocol
        /// The recording stops when this call ends.
        var call: String?
        /// Whether Sift quit unexpectedly partway through.
        let wasInterrupted: Bool
    }

    private(set) var active: Active?
    private var calls: [String] = []
    /// Calls already recorded, stopped or declined, which must not be offered again.
    private var settledCalls: Set<String> = []
    /// A recording cut short moments ago, until its call turns up again or doesn't.
    private var interrupted: Recording?
    private(set) var minutesRecorded: Int?
    private(set) var isWriting = false
    private(set) var waiting: [Recording] = []
    private(set) var blockedBrowser: String?
    private(set) var isSetUp = UserDefaults.standard.bool(forKey: "isSetUp")
    private(set) var settingsProblem: String?
    private(set) var isLibraryInFront = false
    let library: LibraryModel
    let sync: SyncModel
    let setup: SetupModel
    let updater = Updater()

    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private let panel = PanelController()
    @ObservationIgnored private let tabReader = TabReader()
    @ObservationIgnored private var openTabs: [String: [String]] = [:]
    @ObservationIgnored private var readingTabs: Set<String> = []
    @ObservationIgnored private var needsAnotherPass = false
    @ObservationIgnored private let network = NWPathMonitor()
    @ObservationIgnored private var retrying: Task<Void, Never>?
    /// Recordings whose problem the owner has already been told about.
    @ObservationIgnored private var reported: Set<String> = []
    @ObservationIgnored private var lastCleanup = Date.distantPast
    @ObservationIgnored private var windows: [String: NSWindow] = [:]
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var hasCheckedCallAudio = false
    /// What has already been said to be wrong with the current recording.
    @ObservationIgnored private var warnedAbout: Set<RecordingProblem> = []
    @ObservationIgnored private var noNap: NSObjectProtocol?
    @ObservationIgnored private var expectsActivationUntil = Date.distantPast

    init(engine: Engine) {
        self.engine = engine
        library = LibraryModel(engine: engine, dataFolder: AppDelegate.dataFolder)
        sync = SyncModel(
            backend: engine, secrets: Keychain(), deviceName: Host.current().localizedName ?? "Mac"
        ) { NSWorkspace.shared.open($0) }
        let preferences = engine.preferences()
        self.preferences = preferences
        appearance = Appearance(stored: UserDefaults.standard.string(forKey: "appearance"))
        setup = SetupModel(services: .live(engine), provider: preferences.provider)
        library.provider = preferences.provider
        library.retry = { [weak self] in self?.tryAgain() }
        library.notesChanged = { [weak self] in self?.sync.requestSync(after: .seconds(5)) }
        library.willDelete = { [weak self] in self?.sync.markDeleted($0) }
        library.deleteRecording = { [weak self] in self?.deleteWaiting($0) }
        library.startRecording = { [weak self] in self?.start(app: nil) }
        library.stopRecording = { [weak self] in self?.stop() }
        updater.activity = { [weak self] in
            guard let self else { return .init() }
            return .init(
                isOnCall: currentCall != nil,
                isWorking: active != nil || interrupted != nil || isWriting)
        }
    }

    func launch() {
        NSApp.appearance = appearance.nsAppearance
        // App Nap would delay noticing a call by up to a minute.
        noNap = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Noticing calls")
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }

        network.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status != .unsatisfied
            Task { @MainActor in self?.connectionChanged(isOnline: isOnline) }
        }
        network.start(queue: .global(qos: .utility))

        do { interrupted = try engine.recover() } catch { report(error) }
        library.refresh()
        watching = Task { [weak self] in
            repeat {
                await self?.watchForCalls()
            } while (try? await Task.sleep(for: .seconds(2), tolerance: .seconds(0.5))) != nil
        }
        if isSetUp {
            processWaiting()
            library.findNames()
        } else {
            showSetup()
        }
        waitToResume()
        offerToReportCrash()
        updater.start()
        sync.requestSync()
    }

    func perform(_ command: Command) {
        switch command {
        case .start: askToStart()
        case .stop: stop()
        case .toggle: active == nil ? askToStart() : stop()
        case .library: openLibrary()
        case .notepad: openNotepad()
        case .settings: showSettings()
        }
    }

    func follow(_ links: [URL]) {
        expectActivation()
        links.compactMap(Command.init).forEach(perform)
        if let link = links.lazy.compactMap(SyncLink.init).first {
            Task {
                await sync.follow(link)
                showSettings()
            }
        }
    }

    // MARK: Calls

    var currentCall: String? { calls.last }

    private func watchForCalls() async {
        updater.installWhenIdle()
        if Date.now.timeIntervalSince(lastCleanup) > 86_400 {
            lastCleanup = .now
            try? engine.deleteOldAudio()
        }
        let processes = await ProcessMonitor.snapshot()
        if let active {
            let elapsed = Date.now.timeIntervalSince(active.recording.date)
            minutesRecorded = Int(elapsed / 60)
            let othersArePlaying = processes.contains {
                $0.output && $0.bundleId != Bundle.main.bundleIdentifier
            }
            if elapsed > 120 && !hasCheckedCallAudio && othersArePlaying {
                checkCallAudio(active.recorder)
            }
        }
        await warnAboutProblem()
        let browsers = engine.browsersToCheck(processes: processes)
        openTabs = openTabs.filter { browsers.contains($0.key) }
        browsers.forEach(readTabs)
        let pages = openTabs.map { BrowserTabs(bundleId: $0.key, urls: $0.value) }
        for event in engine.observe(processes: processes, tabs: pages) {
            switch event {
            case .joined(let app): joined(app)
            case .left(let app): left(app)
            }
        }
    }

    /// Runs on its own, because a permission question can leave it waiting for minutes.
    private func readTabs(of browser: String) {
        guard readingTabs.insert(browser).inserted else { return }
        Task {
            do {
                openTabs[browser] = try await tabReader.urls(in: browser)
                blockedBrowser = nil
            } catch TabReader.Failure.notAllowed {
                openTabs[browser] = []
                let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser)
                blockedBrowser = app?.deletingPathExtension().lastPathComponent ?? "Your Browser"
            } catch {
                // The browser was busy. Its last known tabs are a better guess than none.
            }
            readingTabs.remove(browser)
        }
    }

    private func checkCallAudio(_ recorder: CallRecorder) {
        hasCheckedCallAudio = true
        setup.callAudioHeard(recorder.hasHeardCall)
        guard !recorder.hasHeardCall else { return }
        panel.show(
            .problem(
                "Sift hasn't heard the other side yet. If someone has been talking, allow System Audio Recording for Sift.",
                action: "Open Settings"),
            actions: .init(primary: { Self.openPrivacySettings("Privacy_ScreenCapture") }))
    }

    private func warnAboutProblem() async {
        guard let recorder = active?.recorder, let problem = await recorder.problem(),
            active?.recorder === recorder, warnedAbout.insert(problem).inserted
        else { return }
        panel.show(.problem(problem.message, action: nil), actions: .init())
    }

    private func joined(_ app: String) {
        calls.append(app)
        // It takes a few seconds to notice a call, and the owner can be quicker to press Start.
        if let active, active.call == nil,
            active.recording.app == app || Date.now.timeIntervalSince(active.recording.date) < 10
        {
            self.active?.call = app
            settledCalls.insert(app)
        }
        if active == nil, interrupted?.app == app { start(app: app) } else { offerToRecord() }
    }

    private func left(_ app: String) {
        calls.removeAll { $0 == app }
        settledCalls.remove(app)
        panel.withdraw(call: app)
        if active?.call == app { stop() } else { offerToRecord() }
    }

    private func offerToRecord() {
        guard active == nil, interrupted == nil, !panel.isAsking,
            let app = calls.last(where: { !settledCalls.contains($0) })
        else { return }
        ask(about: app)
    }

    /// Any app or web page can open a `sift://` link, so a link alone never starts a recording.
    private func askToStart() {
        guard active == nil else { return }
        if let currentCall {
            ask(about: currentCall)
        } else {
            panel.show(
                .askForLink,
                actions: .init(primary: { [weak self] in self?.start(app: self?.currentCall) }),
                for: .seconds(20))
        }
    }

    private func ask(about app: String) {
        panel.show(
            .ask(app: app),
            actions: .init(
                primary: { [weak self] in self?.start(app: app) },
                dismiss: { [weak self] in
                    self?.settledCalls.insert(app)
                    self?.offerToRecord()
                }),
            call: app)
    }

    // MARK: Picking up after a crash

    /// Noticing a call takes a few seconds, and in a browser it can take longer.
    private func waitToResume() {
        guard let interrupted else { return }
        let wait = Duration.seconds(interrupted.app == nil ? 60 : 30)
        if interrupted.app == nil {
            panel.show(
                .askToResume,
                actions: .init(
                    primary: { [weak self] in self?.start(app: self?.currentCall) },
                    dismiss: { [weak self] in self?.giveUpResuming() }),
                for: wait)
        }
        Task { [weak self] in
            try? await Task.sleep(for: wait)
            self?.giveUpResuming()
        }
    }

    private func giveUpResuming() {
        guard let recording = interrupted else { return }
        interrupted = nil
        close(recording)
        offerToRecord()
    }

    private func close(_ recording: Recording) {
        do {
            try engine.close(id: recording.id)
            processWaiting()
        } catch { report(error) }
    }

    /// The interrupted recording, if starting to record now means carrying on with it.
    private func takeInterrupted(for app: String?) -> Recording? {
        guard let recording = interrupted else { return nil }
        interrupted = nil
        if app == nil || recording.app == nil || app == recording.app { return recording }
        close(recording)
        return nil
    }

    // MARK: Recording

    func start(app: String?) {
        guard active == nil else { return }
        Task {
            guard await Permissions.requestMicrophone() else {
                panel.show(
                    .problem("Sift needs the microphone to take notes.", action: "Open Settings"),
                    actions: .init(primary: { Self.openPrivacySettings("Privacy_Microphone") }))
                return
            }
            // The call may have ended while the permission question was open.
            guard active == nil, app.map(calls.contains) ?? true else { return }
            begin(app: app)
        }
    }

    private func begin(app: String?) {
        let resumed = takeInterrupted(for: app)
        var begun: Recording?
        do {
            let recording = try resumed ?? engine.begin(app: app)
            begun = recording
            let mic = URL(filePath: recording.micPath)
            let call = URL(filePath: recording.callPath)
            let recorder =
                try resumed.map { try CallRecorder(resumingMic: mic, call: call, begunAt: $0.date) }
                ?? CallRecorder(micURL: mic, callURL: call)
            try recorder.start()
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Recording a call")
            active = Active(
                recording: recording, recorder: recorder, activity: activity, call: app,
                wasInterrupted: resumed != nil)
            minutesRecorded = Int(Date.now.timeIntervalSince(recording.date) / 60)
            hasCheckedCallAudio = false
            warnedAbout = []
            if let app { settledCalls.insert(app) }
            panel.withdraw(call: panel.askingCall)
            let live = LiveModel(engine: engine, recording: recording) { recorder.elapsed }
            live.followPeople()
            library.beginLive(live)
            panel.show(
                resumed == nil ? .recording : .resumed,
                actions: .init(primary: { [weak self] in self?.openNotepad() }), for: .seconds(8))
        } catch {
            if let resumed {
                close(resumed)
            } else if let begun {
                try? engine.discard(id: begun.id)
            }
            panel.show(
                .problem(error.localizedDescription, action: "Try Again"),
                actions: .init(primary: { [weak self] in self?.start(app: app) }), call: app)
        }
    }

    func stop() {
        guard let recording = endRecording() else { return }
        do {
            try recording.finish()
            panel.show(.writing, actions: .init(), for: .seconds(3))
            processWaiting()
        } catch { report(error) }
        offerToRecord()
    }

    func discard() {
        guard let recording = endRecording(discarding: true) else { return }
        do { try engine.discard(id: recording.id) } catch { report(error) }
        offerToRecord()
    }

    private struct Ended {
        let id: String
        let finish: () throws -> Void
    }

    private func endRecording(discarding: Bool = false) -> Ended? {
        guard let active else { return nil }
        // How the call was played before a crash is unknown, and assuming speakers catches echo.
        let onSpeakers = active.recorder.stop() || active.wasInterrupted
        library.endLive(discarded: discarding)
        ProcessInfo.processInfo.endActivity(active.activity)
        self.active = nil
        minutesRecorded = nil
        let id = active.recording.id
        return Ended(id: id) { [engine] in
            _ = try engine.finish(id: id, onSpeakers: onSpeakers)
        }
    }

    // MARK: Notes

    func processWaiting() {
        guard !isWriting else {
            needsAnotherPass = true
            return
        }
        isWriting = true
        Task {
            var failed: Set<String> = []
            let pipeline = NotesPipeline(engine: engine)
            while let next = refreshWaiting().first(where: { !failed.contains($0.id) }) {
                do {
                    let transcribed = try await pipeline.transcribe(
                        next, findingEvent: library.isOnline)
                    guard library.isOnline || transcribed.stage != .transcribed else {
                        failed.insert(next.id)
                        if reported.insert(next.id).inserted {
                            panel.show(.offline, actions: .init(), for: .seconds(10))
                        }
                        continue
                    }
                    let done = try await pipeline.writeNotes(transcribed)
                    reported.remove(done.id)
                    library.finished(done)
                    announce(done)
                } catch {
                    failed.insert(next.id)
                    ProblemReporter.note(error)
                    if library.isOnline && reported.insert(next.id).inserted {
                        panel.show(
                            .problem(
                                "The notes for \(next.displayTitle) aren't done. \(error.localizedDescription)",
                                action: "Try Again"),
                            actions: .init(primary: { [weak self] in self?.tryAgain() }))
                    }
                }
                library.refresh()
            }
            isWriting = false
            library.isWriting = false
            if needsAnotherPass {
                needsAnotherPass = false
                processWaiting()
            } else if !refreshWaiting().isEmpty && library.isOnline {
                retryLater()
            }
        }
        library.isWriting = true
    }

    func tryAgain() {
        reported = []
        processWaiting()
    }

    private func retryLater() {
        retrying?.cancel()
        retrying = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(600))) != nil else { return }
            self?.processWaiting()
        }
    }

    private func connectionChanged(isOnline: Bool) {
        let isBack = isOnline && !library.isOnline
        library.isOnline = isOnline
        if isBack { sync.requestSync() }
        if isBack && isSetUp && !refreshWaiting().isEmpty { processWaiting() }
    }

    private func deleteWaiting(_ recording: Recording) {
        guard !isWriting else { return }
        do { try engine.discard(id: recording.id) } catch { report(error) }
        library.gaveUp(on: recording)
        refreshWaiting()
    }

    @discardableResult
    private func refreshWaiting() -> [Recording] {
        waiting = (try? engine.unfinished()) ?? []
        library.waiting = waiting
        return waiting
    }

    private func announce(_ recording: Recording) {
        guard let folder = recording.folder else {
            panel.show(.nothingSaid, actions: .init(), for: .seconds(5))
            return
        }
        panel.show(
            .ready(title: recording.displayTitle),
            actions: .init(primary: { [weak self] in self?.openLibrary(selecting: folder) }),
            for: .seconds(20))
    }

    private func report(_ error: Error) {
        ProblemReporter.note(error)
        panel.show(
            .problem(error.localizedDescription, action: "Report…"),
            actions: .init(primary: { ProblemReporter.open() }))
    }

    /// macOS takes a few seconds to write a crash down, and the panel may be asking to carry on.
    private func offerToReportCrash() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard ProblemReporter.findCrash() != nil, let self,
                active == nil, interrupted == nil, panel.content == nil
            else { return }
            ProblemReporter.offeredCrash()
            panel.show(.crashed, actions: .init(primary: { ProblemReporter.open() }))
        }
    }

    // MARK: Windows

    func inLibrary(_ action: (LibraryModel) -> Void) {
        openLibrary()
        action(library)
    }

    func openNotepad() {
        openLibrary(selecting: active == nil ? nil : LibraryModel.liveID)
    }

    func openLibrary(selecting folder: String? = nil) {
        library.refresh()
        if let folder { library.select(folder) }
        let window = open("library", title: "Sift", size: NSSize(width: 980, height: 680)) {
            LibraryView(model: library)
        }
        window.minSize = NSSize(width: 720, height: 460)
    }

    func showSetup() {
        if isSetUp { setup.opensAtLogin = opensAtLogin }
        setup.refresh()
        let window = open("setup", title: "Set Up Sift", size: NSSize(width: 540, height: 560)) {
            SetupView(setup: setup, model: self)
        }
        window.styleMask.remove(.resizable)
    }

    func finishSetup() {
        setup.finish()
        isSetUp = true
        UserDefaults.standard.set(true, forKey: "isSetUp")
        windows["setup"]?.close()
        processWaiting()
    }

    func showSettings() {
        setup.refresh()
        let window = open("settings", title: "Sift Settings", size: NSSize(width: 780, height: 580)) {
            SettingsView(model: self)
        }
        window.minSize = NSSize(width: 680, height: 420)
        // A size remembered from the old, narrower Settings would squeeze the sidebar layout.
        if window.frame.width < 680 {
            window.setContentSize(NSSize(width: 780, height: 580))
            window.center()
        }
    }

    func showAbout() {
        expectActivation()
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(
            options: About.options(info: Bundle.main.infoDictionary ?? [:]))
    }

    /// Opens the window someone looking for Sift most likely wants.
    func openMainWindow() {
        if isSetUp { openLibrary() } else { showSetup() }
    }

    private func open(
        _ id: String, title: String, size: NSSize, @ViewBuilder content: () -> some View
    ) -> NSWindow {
        let window = windows[id] ?? {
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            window.title = title
            window.isReleasedWhenClosed = false
            let controller = NSHostingController(rootView: content().branded())
            // Otherwise the window grows to fit the notes, past the edge of the screen.
            controller.sizingOptions = []
            window.contentViewController = controller
            window.setContentSize(size)
            window.center()
            window.setFrameAutosaveName(id)
            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.closed(id) } }
            NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.cameToFront(id) } }
            if id == "library" {
                NotificationCenter.default.addObserver(
                    forName: NSWindow.didChangeOcclusionStateNotification, object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        self?.library.isInView = window?.occlusionState.contains(.visible) ?? false
                    }
                }
            }
            windows[id] = window
            return window
        }()
        NSApp.setActivationPolicy(AppPresence.policy(showsInDock: showsInDock, hasOpenWindow: true))
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private func isOpen(_ window: NSWindow) -> Bool { window.isVisible || window.isMiniaturized }

    var hasOpenWindow: Bool { windows.values.contains(where: isOpen) }

    func updatePresence() {
        NSApp.setActivationPolicy(
            AppPresence.policy(showsInDock: showsInDock, hasOpenWindow: hasOpenWindow))
    }

    func expectActivation() { expectsActivationUntil = .now + 1 }

    func becameActive() {
        if ["setup", "settings"].compactMap({ windows[$0] }).contains(where: isOpen) {
            setup.refresh()
        }
        Task {
            // A link that activated Sift can arrive just after the activation.
            try? await Task.sleep(for: .seconds(0.2))
            guard
                AppPresence.opensWindow(
                    showsInDock: showsInDock, hasOpenWindow: hasOpenWindow,
                    activatedOtherwise: NSApp.modalWindow != nil || updater.isShowingUpdate
                        || expectsActivationUntil > .now)
            else { return }
            openMainWindow()
        }
    }

    private func cameToFront(_ id: String) {
        isLibraryInFront = id == "library"
        library.catchUp()
    }

    private func closed(_ id: String) {
        if id == "library" { isLibraryInFront = false }
        if id == "library" { library.saveNow() }
        // The closing window still counts as visible here.
        let hasOther = windows.contains { $0.key != id && isOpen($0.value) }
        NSApp.setActivationPolicy(
            AppPresence.policy(showsInDock: showsInDock, hasOpenWindow: hasOther))
    }

    // MARK: Settings

    var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            do {
                try engine.changePreferences(new: preferences)
                settingsProblem = nil
                library.provider = preferences.provider
                if preferences.provider != oldValue.provider {
                    setup.use(preferences.provider)
                } else if preferences.claudePath != oldValue.claudePath
                    || preferences.codexPath != oldValue.codexPath
                {
                    setup.refresh()
                }
            } catch {
                preferences = oldValue
                settingsProblem = error.localizedDescription
            }
        }
    }

    var appearance: Appearance {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "appearance")
            NSApp.appearance = appearance.nsAppearance
        }
    }

    var showsInDock = UserDefaults.standard.bool(forKey: "showsInDock") {
        didSet {
            UserDefaults.standard.set(showsInDock, forKey: "showsInDock")
            updatePresence()
        }
    }

    var canChangeNotesFolder: Bool { !isWriting && library.canChangeFolder }

    func chooseTool(for provider: Provider) {
        let chooser = NSOpenPanel()
        chooser.message = "Choose the \(provider == .claude ? "claude" : "codex") command."
        chooser.prompt = "Choose"
        chooser.showsHiddenFiles = true
        guard chooser.runModal() == .OK, let file = chooser.url else { return }
        switch provider {
        case .claude: preferences.claudePath = file.path
        case .openAi: preferences.codexPath = file.path
        }
    }

    /// For a sign-in that needs a code instead of returning to Sift.
    func signInWithTerminal() {
        setup.stopAssistant()
        do {
            let command = try engine.signInCommand(provider: preferences.provider)
            let script = FileManager.default.temporaryDirectory.appending(path: "Sign in to \(preferences.provider.name).command")
            try "#!/bin/sh\n\(command)\n".write(
                to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o700], ofItemAtPath: script.path)
            NSWorkspace.shared.open(script)
        } catch { report(error) }
    }

    func showNotesFolder() {
        try? FileManager.default.createDirectory(
            at: library.folderURL, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        NSWorkspace.shared.open(library.folderURL)
    }

    func changeNotesFolder() {
        NSApp.activate()
        let chooser = NSOpenPanel()
        chooser.canChooseFiles = false
        chooser.canChooseDirectories = true
        chooser.canCreateDirectories = true
        chooser.directoryURL = library.folderURL.deletingLastPathComponent()
        chooser.message = "Choose a folder for your meeting notes."
        chooser.prompt = "Choose"
        guard chooser.runModal() == .OK, let folder = chooser.url else { return }

        let count = (try? engine.search(query: "").count) ?? 0
        var movesMeetings = false
        if count > 0 {
            let question = NSAlert()
            question.messageText = count == 1 ? "Move your meeting too?" : "Move your \(count) meetings too?"
            question.informativeText =
                "They are in \(library.folderURL.displayPath). If you leave them there, Sift will stop listing them."
            question.addButton(withTitle: "Move")
            question.addButton(withTitle: "Leave Them There")
            question.addButton(withTitle: "Cancel")
            switch question.runModal() {
            case .alertFirstButtonReturn: movesMeetings = true
            case .alertSecondButtonReturn: break
            default: return
            }
        }
        guard library.canChangeFolder, library.saveNow() else {
            openLibrary()
            return
        }
        Task { [engine, movesMeetings] in
            do {
                try await offMain {
                    try engine.changeNotesDir(path: folder.path, moveMeetings: movesMeetings)
                }
                library.folderChanged()
                panel.show(
                    .folderChanged(folder.displayPath), actions: .init(), for: .seconds(5))
            } catch { report(error) }
        }
    }

    var opensAtLogin: Bool {
        get {
            access(keyPath: \.opensAtLogin)
            return SMAppService.mainApp.status == .enabled
        }
        set {
            guard newValue != opensAtLogin else { return }
            withMutation(keyPath: \.opensAtLogin) {
                do {
                    if newValue {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    if newValue && SMAppService.mainApp.status == .requiresApproval {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                } catch { report(error) }
            }
        }
    }

    static func openPrivacySettings(_ pane: String) {
        let link = "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        URL(string: link).map { _ = NSWorkspace.shared.open($0) }
    }

    func quit() {
        library.saveNow()
        try? endRecording()?.finish()
        engine.cancel()
    }
}
