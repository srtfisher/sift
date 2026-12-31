import Foundation
import SiftKit

/// The calls sync makes into the core, so tests can stand in for it.
nonisolated protocol SyncBackend: Sendable {
    func syncStatus() -> SyncStatus
    func syncSetServer(server: String) throws
    func syncBeginConnect(deviceName: String) -> ConnectRequest
    func syncFinishConnect(code: String, verifier: String) throws -> String
    func syncHasKey(token: String) throws -> Bool
    func syncCreateKey(token: String, passphrase: String) throws -> Data
    func syncUnlock(token: String, passphrase: String) throws -> Data
    func syncChangePassphrase(token: String, masterKey: Data, passphrase: String) throws
    func syncNow(token: String, masterKey: Data) throws -> SyncReport
    func syncMarkDeleted(folder: String) throws
    func syncRemoveFromWeb(token: String, syncId: String) throws
    func syncAgain(token: String, syncId: String) throws
    func syncSetEnabled(enabled: Bool) throws
    func syncDisconnect() throws
}

extension Engine: SyncBackend {}

/// Optional sync to the web: signing in, the passphrase, and when a sync runs.
@Observable
final class SyncModel {
    enum Phase: Equatable {
        case off
        /// The approval page is open in the browser.
        case connecting
        /// Signed in, and waiting for a passphrase: a new one, or the account's existing one.
        case needsPassphrase(isNew: Bool)
        case on
    }

    static let tokenKey = "token"
    static let keyKey = "master-key"

    /// Sync stays out of Settings until the release that launches it.
    static func isAvailable(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: "syncAvailable")
    }

    private(set) var phase = Phase.off
    private(set) var status: SyncStatus
    private(set) var isSyncing = false
    var problem: String?

    @ObservationIgnored private let backend: any SyncBackend
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let deviceName: String
    @ObservationIgnored private let open: (URL) -> Void
    @ObservationIgnored private var pending: ConnectRequest?
    @ObservationIgnored private var wantsAnother = false
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var delayed: Task<Void, Never>?
    @ObservationIgnored private var failedRuns = 0

    /// How long until the next try after a run that could not push everything.
    var retryDelay: Duration? {
        switch failedRuns {
        case 0: nil
        case 1: .seconds(120)
        case 2: .seconds(600)
        default: .seconds(3600)
        }
    }

    init(backend: any SyncBackend, secrets: any SecretStore, deviceName: String, open: @escaping (URL) -> Void) {
        self.backend = backend
        self.secrets = secrets
        self.deviceName = deviceName
        self.open = open
        status = backend.syncStatus()
        reload()
    }

    private var token: String? { secrets.read(Self.tokenKey).flatMap { String(data: $0, encoding: .utf8) } }
    private var key: Data? { secrets.read(Self.keyKey) }

    func reload() {
        status = backend.syncStatus()
        if case .connecting = phase { return }
        if !status.signedIn || token == nil {
            phase = .off
        } else if key == nil {
            if case .needsPassphrase = phase { return }
            phase = .needsPassphrase(isNew: false)
        } else {
            phase = .on
        }
    }

    func setServer(_ address: String) {
        attempt { try backend.syncSetServer(server: address) }
    }

    func turnOn() {
        problem = nil
        if status.signedIn, token != nil, key != nil {
            attempt { try backend.syncSetEnabled(enabled: true) }
            requestSync()
            return
        }
        let request = backend.syncBeginConnect(deviceName: deviceName)
        guard let url = URL(string: request.url)
            ?? request.url.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init)
        else { return }
        pending = request
        phase = .connecting
        open(url)
    }

    func cancelConnecting() {
        pending = nil
        reload()
    }

    /// Finishes signing in. A link that Sift did not ask for is ignored, whoever opened it.
    func follow(_ link: SyncLink) async {
        guard let request = pending else { return }
        pending = nil
        do {
            let backend = backend
            let token = try await offMain { try backend.syncFinishConnect(code: link.code, verifier: request.verifier) }
            secrets.write(Self.tokenKey, Data(token.utf8))
            let hasKey = try await offMain { try backend.syncHasKey(token: token) }
            status = backend.syncStatus()
            phase = .needsPassphrase(isNew: !hasKey)
        } catch {
            problem = error.syncMessage
            phase = .off
        }
    }

    func submit(passphrase: String) async {
        guard case .needsPassphrase = phase, let token else { return }
        problem = nil
        do {
            let backend = backend
            // Asked again here, because a setup that was interrupted leaves Sift not knowing
            // whether the account has a passphrase yet.
            let key = try await offMain {
                try backend.syncHasKey(token: token)
                    ? try backend.syncUnlock(token: token, passphrase: passphrase)
                    : try backend.syncCreateKey(token: token, passphrase: passphrase)
            }
            secrets.write(Self.keyKey, key)
            reload()
            await sync()
        } catch {
            problem = error.syncMessage
        }
    }

    func changePassphrase(to passphrase: String) async -> Bool {
        guard let token, let key else { return false }
        problem = nil
        do {
            let backend = backend
            try await offMain { try backend.syncChangePassphrase(token: token, masterKey: key, passphrase: passphrase) }
            return true
        } catch {
            problem = error.syncMessage
            return false
        }
    }

    /// Stops pushing. What is already on the web stays there.
    func turnOff() {
        attempt { try backend.syncSetEnabled(enabled: false) }
    }

    func signOut() async {
        // Turning sync off stops a run after the meeting it is on. Waiting for it keeps the
        // run from writing the account back after it has been forgotten.
        try? backend.syncSetEnabled(enabled: false)
        running?.cancel()
        await running?.value
        secrets.delete(Self.tokenKey)
        secrets.delete(Self.keyKey)
        failedRuns = 0
        attempt { try backend.syncDisconnect() }
    }

    func removeFromWeb(_ meeting: SyncedMeeting) async {
        await withToken { token, backend in try backend.syncRemoveFromWeb(token: token, syncId: meeting.syncId) }
    }

    func syncAgain(_ meeting: SyncedMeeting) async {
        await withToken { token, backend in try backend.syncAgain(token: token, syncId: meeting.syncId) }
        requestSync()
    }

    /// Call before a meeting's folder is trashed or deleted, so the web copy goes too.
    func markDeleted(_ folder: String) {
        guard status.signedIn, status.enabled else { return }
        try? backend.syncMarkDeleted(folder: folder)
    }

    /// Syncs soon. Asking again while a sync runs makes it run once more afterwards.
    func requestSync(after delay: Duration = .zero) {
        guard phase == .on, status.enabled else { return }
        if isSyncing {
            wantsAnother = true
            return
        }
        delayed?.cancel()
        delayed = Task { [weak self] in
            if delay > .zero, (try? await Task.sleep(for: delay)) == nil { return }
            await self?.sync()
        }
    }

    func sync() async {
        status = backend.syncStatus()
        guard phase == .on || (status.signedIn && key != nil), status.enabled, !isSyncing,
            let token, let key
        else { return }
        isSyncing = true
        let work = Task { [backend] in
            repeat {
                wantsAnother = false
                do {
                    let report = try await offMain { try backend.syncNow(token: token, masterKey: key) }
                    failedRuns = report.failed > 0 ? failedRuns + 1 : 0
                    problem = report.failed > 0 ? "Some meetings couldn't be synced yet. Sift will try again." : nil
                } catch {
                    failedRuns += 1
                    problem = error.syncMessage
                }
            } while wantsAnother && !Task.isCancelled
        }
        running = work
        await work.value
        isSyncing = false
        reload()
        // A request that arrived as the run was finishing would otherwise be lost.
        if wantsAnother {
            requestSync()
        } else if let retryDelay {
            requestSync(after: retryDelay)
        }
    }

    /// Waits for a sync that was asked for to finish. For tests.
    func idle() async {
        await delayed?.value
        await running?.value
    }

    private func withToken(_ work: @escaping @Sendable (String, any SyncBackend) throws -> Void) async {
        guard let token else { return }
        problem = nil
        do {
            let backend = backend
            try await offMain { try work(token, backend) }
        } catch {
            problem = error.syncMessage
        }
        reload()
    }

    private func attempt(_ work: () throws -> Void) {
        do {
            try work()
            problem = nil
        } catch {
            problem = error.syncMessage
        }
        reload()
    }
}

extension Error {
    /// The words the core wrote for the owner, without the error's type around them.
    var syncMessage: String {
        if let error = self as? SiftError, case .Sync(let message) = error { return message }
        return localizedDescription
    }
}
