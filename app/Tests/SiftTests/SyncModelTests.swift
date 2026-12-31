import AppKit
import Foundation
import SiftKit
import SwiftUI
import Testing

@testable import Sift

/// Stands in for the core and the server behind it.
nonisolated private final class FakeSync: SyncBackend, @unchecked Sendable {
    var status = SyncStatus(
        signedIn: false, enabled: false, email: nil, server: "https://siftnotes.xyz", lastSyncedAt: nil,
        paused: nil, missing: [], refused: [], aiApps: [])
    var hasKey = false
    var finished: [(code: String, verifier: String)] = []
    var runs = 0
    var deleted: [String] = []
    var whileRunning: (() -> Void)?
    var failures: UInt32 = 0

    func syncStatus() -> SyncStatus { status }
    func syncSetServer(server: String) throws { status.server = server }
    func syncBeginConnect(deviceName: String) -> ConnectRequest {
        ConnectRequest(url: "https://siftnotes.xyz/devices/connect?name=\(deviceName)", verifier: "the-verifier")
    }
    func syncFinishConnect(code: String, verifier: String) throws -> String {
        finished.append((code, verifier))
        status.signedIn = true
        status.email = "priya@example.com"
        return "device-token"
    }
    func syncHasKey(token: String) throws -> Bool { hasKey }
    func syncCreateKey(token: String, passphrase: String) throws -> Data {
        guard passphrase.count >= 4 else { throw SiftError.Sync(message: "A passphrase needs at least 4 characters.") }
        hasKey = true
        status.enabled = true
        return Data(repeating: 7, count: 32)
    }
    func syncUnlock(token: String, passphrase: String) throws -> Data {
        guard passphrase == "correct horse battery" else {
            throw SiftError.Sync(message: "That passphrase isn't right. Check it and try again.")
        }
        status.enabled = true
        return Data(repeating: 7, count: 32)
    }
    func syncChangePassphrase(token: String, masterKey: Data, passphrase: String) throws {}
    func syncNow(token: String, masterKey: Data) throws -> SyncReport {
        runs += 1
        whileRunning?()
        whileRunning = nil
        return SyncReport(pushed: 1, deleted: 0, failed: failures)
    }
    func syncMarkDeleted(folder: String) throws { deleted.append(folder) }
    func syncRemoveFromWeb(token: String, syncId: String) throws {}
    func syncAgain(token: String, syncId: String) throws {}
    func syncSetEnabled(enabled: Bool) throws { status.enabled = enabled }
    func syncDisconnect() throws {
        status.signedIn = false
        status.enabled = false
        status.email = nil
    }
}

struct SyncModelTests {
    private func model(_ backend: FakeSync, secrets: MemorySecrets = MemorySecrets()) -> (SyncModel, () -> [URL]) {
        var opened: [URL] = []
        let model = SyncModel(backend: backend, secrets: secrets, deviceName: "Priya's Mac") { opened.append($0) }
        return (model, { opened })
    }

    @Test func turningSyncOnOpensTheApprovalPage() {
        let (model, opened) = model(FakeSync())

        model.turnOn()

        #expect(opened().map(\.absoluteString) == ["https://siftnotes.xyz/devices/connect?name=Priya's%20Mac"])
        #expect(model.phase == .connecting)
    }

    @Test func theConnectedLinkFinishesSignInWithTheStoredVerifier() async {
        let backend = FakeSync()
        let secrets = MemorySecrets()
        let (model, _) = model(backend, secrets: secrets)
        model.turnOn()

        await model.follow(SyncLink(URL(string: "sift://sync/connected?code=one-time")!)!)

        #expect(backend.finished.map(\.code) == ["one-time"] && backend.finished.map(\.verifier) == ["the-verifier"])
        #expect(secrets.read(SyncModel.tokenKey) == Data("device-token".utf8))
        #expect(model.phase == .needsPassphrase(isNew: true))
    }

    @Test func aLinkWithNoPendingRequestIsIgnored() async {
        let backend = FakeSync()
        let (model, _) = model(backend)

        await model.follow(SyncLink(URL(string: "sift://sync/connected?code=from-somewhere-else")!)!)

        #expect(backend.finished.isEmpty)
        #expect(model.phase == .off)
    }

    @Test func aLinkIsOnlyUsedOnce() async {
        let backend = FakeSync()
        let (model, _) = model(backend)
        model.turnOn()
        let link = SyncLink(URL(string: "sift://sync/connected?code=one-time")!)!

        await model.follow(link)
        await model.follow(link)

        #expect(backend.finished.count == 1)
    }

    @Test func anAccountThatHasAPassphraseIsAskedForItNotForANewOne() async {
        let backend = FakeSync()
        backend.hasKey = true
        let (model, _) = model(backend)
        model.turnOn()
        await model.follow(SyncLink(URL(string: "sift://sync/connected?code=one-time")!)!)
        #expect(model.phase == .needsPassphrase(isNew: false))

        await model.submit(passphrase: "not the passphrase")
        #expect(model.problem == "That passphrase isn't right. Check it and try again.")
        #expect(model.phase == .needsPassphrase(isNew: false))

        await model.submit(passphrase: "correct horse battery")
        #expect(model.phase == .on && model.problem == nil)
    }

    @Test func theMasterKeyAndTokenAreStoredAndRemovedOnSignOut() async {
        let backend = FakeSync()
        let secrets = MemorySecrets()
        let (model, _) = model(backend, secrets: secrets)
        model.turnOn()
        await model.follow(SyncLink(URL(string: "sift://sync/connected?code=one-time")!)!)

        await model.submit(passphrase: "a long enough passphrase")

        #expect(secrets.read(SyncModel.keyKey) == Data(repeating: 7, count: 32))
        #expect(model.phase == .on)
        #expect(backend.runs == 1, "the first sync starts once the key exists")

        await model.signOut()

        #expect(secrets.read(SyncModel.keyKey) == nil && secrets.read(SyncModel.tokenKey) == nil)
        #expect(model.phase == .off)
    }

    @Test func aSecondSyncRequestDuringARunRunsOnceMoreNotTwice() async {
        let backend = FakeSync()
        let secrets = MemorySecrets()
        secrets.write(SyncModel.tokenKey, Data("device-token".utf8))
        secrets.write(SyncModel.keyKey, Data(repeating: 7, count: 32))
        backend.status.signedIn = true
        backend.status.enabled = true
        let (model, _) = model(backend, secrets: secrets)
        backend.whileRunning = {
            Task { @MainActor in
                model.requestSync()
                model.requestSync()
                model.requestSync()
            }
        }

        await model.sync()
        await model.idle()

        #expect(backend.runs == 2)
    }

    @Test func syncDoesNothingWhileOffOrLocked() async {
        let backend = FakeSync()
        let (model, _) = model(backend)

        await model.sync()
        #expect(backend.runs == 0)

        backend.status.signedIn = true
        backend.status.enabled = true
        await model.sync()
        #expect(backend.runs == 0, "no key in the Keychain yet")
    }

    @Test func aDeletedMeetingIsMarkedOnlyWhileSyncIsOn() {
        let backend = FakeSync()
        let (model, _) = model(backend)

        model.markDeleted("2026-12-22 1400 Weekly sync")
        #expect(backend.deleted.isEmpty)

        backend.status.signedIn = true
        backend.status.enabled = true
        model.reload()
        model.markDeleted("2026-12-22 1400 Weekly sync")
        #expect(backend.deleted == ["2026-12-22 1400 Weekly sync"])
    }

    @Test func anInterruptedFirstSetupStillLetsTheOwnerChooseAPassphrase() async {
        let backend = FakeSync()
        let secrets = MemorySecrets()
        secrets.write(SyncModel.tokenKey, Data("device-token".utf8))
        backend.status.signedIn = true
        let (model, _) = model(backend, secrets: secrets)
        #expect(model.phase == .needsPassphrase(isNew: false), "after a restart Sift does not know yet")

        await model.submit(passphrase: "a long enough passphrase")

        #expect(model.phase == .on && model.problem == nil)
        #expect(secrets.read(SyncModel.keyKey) != nil)
    }

    @Test func aRunWithFailuresSaysSoAndTriesAgainLater() async {
        let backend = FakeSync()
        let secrets = MemorySecrets()
        secrets.write(SyncModel.tokenKey, Data("device-token".utf8))
        secrets.write(SyncModel.keyKey, Data(repeating: 7, count: 32))
        backend.status.signedIn = true
        backend.status.enabled = true
        backend.failures = 2
        let (model, _) = model(backend, secrets: secrets)

        await model.sync()

        #expect(model.problem == "Some meetings couldn't be synced yet. Sift will try again.")
        #expect(model.retryDelay == .seconds(120))
        await model.sync()
        #expect(model.retryDelay == .seconds(600))

        backend.failures = 0
        await model.sync()
        #expect(model.problem == nil && model.retryDelay == nil)
    }

    @Test func theMenuOffersSyncNowOnlyWhileSyncIsOn() async throws {
        let backend = FakeSync()
        let secrets = MemorySecrets()
        let (model, _) = model(backend, secrets: secrets)
        let off = NSHostingMenu(rootView: SyncMenuItem(sync: model))
        off.update()
        #expect(off.items.isEmpty)

        secrets.write(SyncModel.tokenKey, Data("device-token".utf8))
        secrets.write(SyncModel.keyKey, Data(repeating: 7, count: 32))
        backend.status.signedIn = true
        backend.status.enabled = true
        model.reload()
        let on = NSHostingMenu(rootView: SyncMenuItem(sync: model))
        on.update()
        let item = try #require(on.items.first)
        #expect(item.title == "Sync Now" && item.isEnabled)

        model.requestSync()
        await model.idle()
        #expect(backend.runs == 1)
    }

    @Test func theSectionIsHiddenUnlessSyncAvailableIsSet() {
        let defaults = UserDefaults(suiteName: "sync-model-tests-\(UUID())")!
        #expect(!SyncModel.isAvailable(defaults))
        defaults.set(true, forKey: "syncAvailable")
        #expect(SyncModel.isAvailable(defaults))
    }
}

struct PassphraseStrengthTests {
    @Test func strengthGrowsWithLengthAndVariety() {
        #expect(PassphraseStrength("") == nil)
        #expect(PassphraseStrength("abcd") == .weak)
        #expect(PassphraseStrength("aaaaaaaaaaaaaaaa") == .weak, "repeats add nothing")
        #expect(PassphraseStrength("blue-kite7") == .fair)
        #expect(PassphraseStrength("correct horse") == .good)
        #expect(PassphraseStrength("correct horse battery staple") == .strong)
    }

    @Test func settingsListsSyncOnlyWhenItIsAvailable() {
        #expect(!SettingsPane.shown(syncAvailable: false).contains(.sync))
        #expect(SettingsPane.shown(syncAvailable: true).map(\.title)
            == ["General", "Notes", "Templates", "Recordings", "Sync", "Connections"])
    }
}
