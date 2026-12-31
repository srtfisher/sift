import SiftKit
import SwiftUI

@main
struct SiftApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            if let model = delegate.model {
                MenuContent(model: model)
            } else {
                Text(delegate.launchProblem ?? "Sift is starting…")
                Button("Open Sift's Data Folder") { NSWorkspace.shared.open(AppDelegate.dataFolder) }
                Button("Report a Problem…") { ProblemReporter.open() }
                Button("Quit Sift") { NSApp.terminate(nil) }
            }
        } label: {
            MenuBarLabel(model: delegate.model)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Sift") { delegate.model?.showAbout() }
                UpdateButton(updater: delegate.model?.updater)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { delegate.model?.showSettings() }
                    .keyboardShortcut(",")
            }
            // Without a document window, SwiftUI leaves out the menu that has Close.
            CommandGroup(before: .windowSize) {
                Button("Close") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut("w")
            }
            MeetingCommands(model: delegate.model)
            CommandGroup(replacing: .help) {}
        }
    }
}

@Observable
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var model: AppModel?
    private(set) var launchProblem: String?

    static let dataFolder: URL = {
        if let folder = ProcessInfo.processInfo.environment["SIFT_DATA_DIR"] {
            return URL(filePath: folder)
        }
        return URL.applicationSupportDirectory.appending(path: "Sift")
    }()

    func applicationWillFinishLaunching(_ notification: Notification) {
        do {
            let engine = try Engine(dataDir: Self.dataFolder.path, ownerName: NSFullUserName())
            model = AppModel(engine: engine)
            model?.updatePresence()
        } catch {
            launchProblem = error.localizedDescription
            ProblemReporter.note(error)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model?.expectActivation()
        model?.launch()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        model?.follow(urls)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model?.becameActive()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // `hasVisibleWindows` also counts the floating panel.
        guard let model, !model.hasOpenWindow else { return true }
        model.openMainWindow()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.quit()
    }
}

struct MenuBarLabel: View {
    let model: AppModel?

    var body: some View {
        if let minutes = model?.minutesRecorded {
            HStack {
                ListeningMark()
                Text(Self.length(minutes, .narrow)).monospacedDigit()
            }
            .accessibilityLabel("Sift, recording for \(Self.length(minutes, .wide))")
        } else {
            Image(nsImage: SiftMark.image())
                .accessibilityLabel(model?.isWriting == true ? "Sift, writing notes" : "Sift")
        }
    }

    static func length(_ minutes: Int, _ width: Duration.UnitsFormatStyle.UnitWidth) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: width))
    }
}

struct MenuContent: View {
    let model: AppModel

    var body: some View {
        if let active = model.active {
            Button("Open Notepad") { model.openNotepad() }
            Button("Stop and Write Notes") { model.stop() }
            Button("Stop and Discard") { model.discard() }
            Text(active.recording.app.map { "Recording \($0)" } ?? "Recording")
        } else {
            Button("Start Recording") { model.start(app: model.currentCall) }
        }
        if model.isWriting { Text("Writing notes…") }
        if !model.waiting.isEmpty && !model.isWriting {
            Button("Try Unfinished Notes Again") { model.tryAgain() }
        }
        if let browser = model.blockedBrowser {
            Button("Let Sift Notice Calls in \(browser)…") { model.setup.openAutomationSettings() }
        }
        Divider()
        ForEach(model.library.recent, id: \.folder) { meeting in
            RecentMeetingButton(meeting: meeting) { model.openLibrary(selecting: meeting.folder) }
        }
        Button("All Meetings") { model.openLibrary() }
        SyncMenuItem(sync: model.sync)
        Divider()
        Button("Show Notes Folder") { model.showNotesFolder() }
        Button("Change Notes Folder…") { model.changeNotesFolder() }
            .disabled(!model.canChangeNotesFolder)
        Divider()
        if !model.isSetUp { Button("Finish Setting Up Sift…") { model.showSetup() } }
        UpdateButton(updater: model.updater)
        Button("Settings…") { model.showSettings() }
            .keyboardShortcut(",")
        Button("About Sift") { model.showAbout() }
        Button("Report a Problem…") { ProblemReporter.open() }
        Button("Quit Sift") { NSApp.terminate(nil) }
    }
}

struct RecentMeetingButton: View {
    let meeting: ArchivedMeeting
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Text(meeting.title)
            // A menu shows a second text as the item's subtitle.
            if let date = meeting.date { Text(date.dayTitle) }
        }
    }
}
