import SiftKit
import SwiftUI

/// Sync in Settings: turning it on, the passphrase, and what needs a decision.
struct SyncSection: View {
    @Bindable var model: SyncModel
    @State private var server = ""
    @State private var usesOwnServer = false
    @State private var askingForPassphrase: PassphraseSheet.Purpose?

    var body: some View {
        Section {
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
            }
            switch model.phase {
            case .off: off
            case .connecting: connecting
            case .needsPassphrase(let isNew): needsPassphrase(isNew: isNew)
            case .on: on
            }
        } header: {
            Text("Sync")
            Text(
                "Sift works without it. If you turn it on, your notes and transcripts are encrypted on this Mac with a passphrase only you know, then sent to the web so you can read and share them there. The audio never leaves this Mac."
            )
        }
        .onAppear {
            model.reload()
            usesOwnServer = model.status.server != SyncSection.siftServer
            server = usesOwnServer ? model.status.server : ""
        }
        .sheet(item: $askingForPassphrase) { PassphraseSheet(purpose: $0, model: model) }
    }

    static let siftServer = "https://siftnotes.xyz"

    @ViewBuilder private var off: some View {
        Toggle(isOn: $usesOwnServer) {
            Text("Use my own server")
            Text("For a copy of Sift's web app that you host yourself.")
        }
        .onChange(of: usesOwnServer) { _, own in
            if !own {
                server = ""
                model.setServer("")
            }
        }
        if usesOwnServer {
            TextField("Server address", text: $server, prompt: Text("https://notes.example.com"))
                .onSubmit { model.setServer(server) }
        }
        Button("Turn On Sync…") {
            if usesOwnServer { model.setServer(server) }
            if model.problem == nil { model.turnOn() }
        }
    }

    @ViewBuilder private var connecting: some View {
        LabeledContent("Finish signing in in your browser") {
            Button("Cancel") { model.cancelConnecting() }
        }
    }

    @ViewBuilder private func needsPassphrase(isNew: Bool) -> some View {
        LabeledContent(model.status.email ?? "Signed in") {
            Button(isNew ? "Choose a Passphrase…" : "Enter Your Passphrase…") {
                askingForPassphrase = isNew ? .choose : .enter
            }
        }
        Button("Sign Out of This Mac") { Task { await model.signOut() } }
    }

    @ViewBuilder private var on: some View {
        LabeledContent(model.status.email ?? "Signed in") {
            if model.isSyncing {
                ProgressView().controlSize(.small)
            } else {
                Text(lastSynced).foregroundStyle(.secondary)
            }
        }
        if model.status.server != SyncSection.siftServer {
            LabeledContent("Server", value: model.status.server)
        }
        if let paused = model.status.paused {
            Label(paused, systemImage: "pause.circle")
        }
        Toggle(
            "Sync new and changed notes",
            isOn: Binding(
                get: { model.status.enabled },
                set: { $0 ? model.turnOn() : model.turnOff() }))
        ForEach(model.status.missing, id: \.syncId) { meeting in
            LabeledContent {
                Button("Remove from Web") { Task { await model.removeFromWeb(meeting) } }
            } label: {
                Text(meeting.title)
                Text("On the web, but no longer in your notes folder.")
            }
        }
        ForEach(model.status.refused, id: \.syncId) { meeting in
            LabeledContent {
                Button("Sync Again") { Task { await model.syncAgain(meeting) } }
            } label: {
                Text(meeting.title)
                Text("Deleted from the web by another Mac. It is still on this one.")
            }
        }
        HStack {
            Button("Sync Now") { model.requestSync() }.disabled(model.isSyncing || !model.status.enabled)
            Button("Change Passphrase…") { askingForPassphrase = .change }
            Spacer()
            Button("Sign Out of This Mac") { Task { await model.signOut() } }
        }
    }

    private var lastSynced: String {
        guard let time = model.status.lastSyncedAt else { return "Not synced yet" }
        let date = Date(timeIntervalSince1970: Double(time) / 1000)
        return "Synced " + date.formatted(.relative(presentation: .named))
    }
}

private struct PassphraseSheet: View {
    enum Purpose: String, Identifiable {
        case choose, enter, change
        var id: String { rawValue }
    }

    let purpose: Purpose
    let model: SyncModel
    @Environment(\.dismiss) private var dismiss
    @State private var passphrase = ""
    @State private var again = ""
    @State private var isWorking = false

    private var needsConfirmation: Bool { purpose != .enter }
    private var isReady: Bool {
        purpose == .enter ? !passphrase.isEmpty : passphrase.count >= 12 && passphrase == again
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SecureField(needsConfirmation ? "Passphrase, at least 12 characters" : "Passphrase", text: $passphrase)
            if needsConfirmation {
                SecureField("Type it again", text: $again)
            }
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button(purpose == .enter ? "Unlock" : "Save") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isReady || isWorking)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 420)
    }

    private var title: String {
        switch purpose {
        case .choose: "Choose a passphrase"
        case .enter: "Enter your passphrase"
        case .change: "Choose a new passphrase"
        }
    }

    private var explanation: String {
        switch purpose {
        case .choose:
            "Your notes are encrypted with it before they leave this Mac. Nobody else can read them, and nobody can reset it for you. You'll need it to read your notes on the web."
        case .enter:
            "This account already has a passphrase. It opens your notes, and it stays on this Mac."
        case .change:
            "You'll use the new passphrase on the web and on any other Mac from now on. Your notes don't need to be sent again."
        }
    }

    private func submit() {
        isWorking = true
        Task {
            if purpose == .change {
                if await model.changePassphrase(to: passphrase) { dismiss() }
            } else {
                await model.submit(passphrase: passphrase)
                if model.phase == .on { dismiss() }
            }
            isWorking = false
        }
    }
}
