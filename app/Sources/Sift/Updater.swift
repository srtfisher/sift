import Sparkle
import SwiftUI

/// Checks for new versions of Sift and installs them, without getting in the way of a call.
@Observable
final class Updater: NSObject {
    struct Activity {
        var isOnCall = false
        /// Recording or writing notes, which quitting would cut short.
        var isWorking = false
    }

    enum Status: Equatable {
        case upToDate
        case available(String)
        case waitingToInstall
    }

    private(set) var isAvailable = false
    private(set) var status = Status.upToDate
    private(set) var isShowingUpdate = false
    @ObservationIgnored var activity: () -> Activity = { Activity() }
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var install: (() -> Void)?

    /// Builds made by hand have no feed, so a release never replaces them.
    static func canUpdate(_ info: [String: Any]) -> Bool { info["SUFeedURL"] != nil }

    func start() {
        guard Self.canUpdate(Bundle.main.infoDictionary ?? [:]) else { return }
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        isAvailable = true
    }

    func check() { controller?.checkForUpdates(nil) }

    var checksAutomatically: Bool {
        get {
            access(keyPath: \.checksAutomatically)
            return controller?.updater.automaticallyChecksForUpdates ?? false
        }
        set {
            withMutation(keyPath: \.checksAutomatically) {
                controller?.updater.automaticallyChecksForUpdates = newValue
            }
        }
    }

    var installsAutomatically: Bool {
        get {
            access(keyPath: \.installsAutomatically)
            return controller?.updater.automaticallyDownloadsUpdates ?? false
        }
        set {
            withMutation(keyPath: \.installsAutomatically) {
                controller?.updater.automaticallyDownloadsUpdates = newValue
            }
        }
    }

    /// Returns whether the install has to wait for `installWhenIdle`.
    func postpone(_ install: @escaping () -> Void) -> Bool {
        guard activity().isWorking else { return false }
        self.install = install
        status = .waitingToInstall
        return true
    }

    func installWhenIdle() {
        guard let install, !activity().isWorking else { return }
        self.install = nil
        install()
    }

    func shouldShowScheduledUpdate() -> Bool {
        let activity = activity()
        return !activity.isOnCall && !activity.isWorking
    }

    func found(_ version: String, isShown: Bool) {
        status = .available(version)
        isShowingUpdate = isShown
    }

    func finished() {
        isShowingUpdate = false
        if install == nil { status = .upToDate }
    }
}

extension Updater: SPUUpdaterDelegate {
    func updater(
        _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        postpone(installHandler)
    }
}

extension Updater: SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        shouldShowScheduledUpdate()
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        found(update.displayVersionString, isShown: handleShowingUpdate)
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        isShowingUpdate = true
    }

    func standardUserDriverWillFinishUpdateSession() { finished() }
}

/// Opens Sparkle's window, which says whether there is an update and offers to install it.
struct UpdateButton: View {
    let updater: Updater?

    var body: some View {
        if let updater, updater.isAvailable {
            switch updater.status {
            case .upToDate: Button("Check for Updates…") { updater.check() }
            case .available(let version): Button("Update to Sift \(version)…") { updater.check() }
            case .waitingToInstall: Text("Sift will update when your notes are done")
            }
        }
    }
}

struct UpdateSettings: View {
    @Bindable var updater: Updater

    var body: some View {
        Toggle(isOn: $updater.checksAutomatically) {
            Text("Check for updates automatically")
            Text("Once a day, and never in the middle of a call.")
        }
        Toggle(isOn: $updater.installsAutomatically) {
            Text("Install updates automatically")
            Text("New versions are ready the next time you open Sift.")
        }
        .disabled(!updater.checksAutomatically)
    }
}
