import ServiceManagement
import SiftKit
import SwiftUI

@Observable
final class AppModel {
    struct Active {
        let recording: Recording
        let recorder: CallRecorder
        let activity: NSObjectProtocol
    }

    private(set) var active: Active?
    private var calls: [String] = []
    /// Calls already recorded, stopped or declined, which must not be offered again.
    private var settledCalls: Set<String> = []
    private(set) var minutesRecorded: Int?
    private(set) var isWriting = false
    private(set) var waiting: [Recording] = []
    private(set) var blockedBrowser: String?
    let library: LibraryModel

    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private let panel = PanelController()
    @ObservationIgnored private let tabReader = TabReader()
    @ObservationIgnored private var openTabs: [String: [String]] = [:]
    @ObservationIgnored private var readingTabs: Set<String> = []
    @ObservationIgnored private var needsAnotherPass = false
    @ObservationIgnored private var lastCleanup = Date.distantPast
    @ObservationIgnored private var windows: [String: NSWindow] = [:]
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var hasCheckedCallAudio = false
    @ObservationIgnored private var noNap: NSObjectProtocol?

    init(engine: Engine) {
        self.engine = engine
        library = LibraryModel(engine: engine)
        library.retry = { [weak self] in self?.processWaiting() }
    }

    func launch() {
        // App Nap would delay noticing a call by up to a minute.
        noNap = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Noticing calls")
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }

        do { try engine.recover() } catch { report(error) }
        library.refresh()
        watching = Task { [weak self] in
            repeat {
                self?.watchForCalls()
            } while (try? await Task.sleep(for: .seconds(2), tolerance: .seconds(0.5))) != nil
        }
        if UserDefaults.standard.bool(forKey: "isSetUp") {
            processWaiting()
        } else {
            showWelcome()
        }
    }

    func perform(_ command: Command) {
        switch command {
        case .start: start(app: currentCall)
        case .stop: stop()
        case .toggle: active == nil ? start(app: currentCall) : stop()
        case .library: openLibrary()
        }
    }

    // MARK: Calls

    var currentCall: String? { calls.last }

    private func watchForCalls() {
        if Date.now.timeIntervalSince(lastCleanup) > 86_400 {
            lastCleanup = .now
            try? engine.deleteOldAudio()
        }
        let processes = ProcessMonitor.snapshot()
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
        guard !recorder.hasHeardCall else { return }
        panel.show(
            .problem(
                "Sift hasn't heard the other side yet. If someone has been talking, allow System Audio Recording for Sift.",
                action: "Open Settings"),
            actions: .init(primary: { Self.openPrivacySettings("Privacy_ScreenCapture") }))
    }

    private func joined(_ app: String) {
        calls.append(app)
        offerToRecord()
    }

    private func left(_ app: String) {
        calls.removeAll { $0 == app }
        settledCalls.remove(app)
        panel.withdraw(call: app)
        if active?.recording.app == app { stop() } else { offerToRecord() }
    }

    private func offerToRecord() {
        guard active == nil, !panel.isAsking,
            let app = calls.last(where: { !settledCalls.contains($0) })
        else { return }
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
        var begun: Recording?
        do {
            let recording = try engine.begin(app: app)
            begun = recording
            let recorder = try CallRecorder(
                micURL: URL(filePath: recording.micPath), callURL: URL(filePath: recording.callPath))
            try recorder.start()
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Recording a call")
            active = Active(recording: recording, recorder: recorder, activity: activity)
            minutesRecorded = 0
            hasCheckedCallAudio = false
            if let app { settledCalls.insert(app) }
            panel.withdraw(call: panel.askingCall)
            panel.show(.recording, actions: .init(), for: .seconds(3))
        } catch {
            if let begun { try? engine.discard(id: begun.id) }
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
        guard let recording = endRecording() else { return }
        do { try engine.discard(id: recording.id) } catch { report(error) }
        offerToRecord()
    }

    private struct Ended {
        let id: String
        let finish: () throws -> Void
    }

    private func endRecording() -> Ended? {
        guard let active else { return nil }
        let onSpeakers = active.recorder.stop()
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
            while let next = refreshWaiting().first(where: { !failed.contains($0.id) }) {
                do {
                    announce(try await NotesPipeline(engine: engine).run(next))
                } catch {
                    failed.insert(next.id)
                    panel.show(
                        .problem(
                            "The notes for \(next.displayTitle) aren't done. \(error.localizedDescription)",
                            action: "Try Again"),
                        actions: .init(primary: { [weak self] in self?.processWaiting() }))
                }
                library.refresh()
            }
            isWriting = false
            library.isWriting = false
            if needsAnotherPass {
                needsAnotherPass = false
                processWaiting()
            }
        }
        library.isWriting = true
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
        panel.show(.problem(error.localizedDescription, action: nil), actions: .init())
    }

    // MARK: Windows

    func openLibrary(selecting folder: String? = nil) {
        library.refresh()
        if let folder { library.select(folder) }
        let window = open("library", title: "Sift", size: NSSize(width: 980, height: 680)) {
            LibraryView(model: library)
        }
        window.minSize = NSSize(width: 720, height: 460)
    }

    func showWelcome() {
        let window = open("welcome", title: "Set Up Sift", size: NSSize(width: 480, height: 560)) {
            WelcomeView(engine: engine) { [weak self] opensAtLogin in
                self?.opensAtLogin = opensAtLogin
                UserDefaults.standard.set(true, forKey: "isSetUp")
                self?.windows["welcome"]?.close()
                self?.processWaiting()
            }
        }
        window.styleMask.remove(.resizable)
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
            let controller = NSHostingController(rootView: content().tint(.sift))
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
            ) { [weak self] _ in MainActor.assumeIsolated { self?.library.catchUp() } }
            windows[id] = window
            return window
        }()
        // A menu bar app is missing from the Dock and app switcher unless it asks for them.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private func closed(_ id: String) {
        if id == "library" { library.saveNow() }
        if !windows.contains(where: { $0.key != id && $0.value.isVisible }) {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: Settings

    func showNotesFolder() {
        try? FileManager.default.createDirectory(
            at: library.folderURL, withIntermediateDirectories: true)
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
                "They are in \(Self.displayPath(library.folderURL)). If you leave them there, Sift will stop listing them."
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
                    .folderChanged(Self.displayPath(folder)), actions: .init(), for: .seconds(5))
            } catch { report(error) }
        }
    }

    private static func displayPath(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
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
                } catch { report(error) }
            }
        }
    }

    func openAutomationSettings() { Self.openPrivacySettings("Privacy_Automation") }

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
