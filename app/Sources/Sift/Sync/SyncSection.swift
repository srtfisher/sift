import SiftKit
import SwiftUI

/// Sync in Settings: turning it on, the passphrase, and what needs a decision.
struct SyncSection: View {
    @Bindable var model: SyncModel
    @State private var server = ""
    @State private var usesOwnServer = false
    @State private var askingForPassphrase: PassphraseSheet.Purpose?

    var body: some View {
        SettingsGroup {
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
            }
            switch model.phase {
            case .off: off
            case .connecting: connecting
            case .needsPassphrase(let isNew): needsPassphrase(isNew: isNew)
            case .on: on
            }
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
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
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
            .buttonStyle(.borderedProminent)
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
        if !model.status.aiApps.isEmpty {
            LabeledContent {
                Label("On", systemImage: "exclamationmark.shield").foregroundStyle(.orange)
            } label: {
                Text("AI apps can read your notes")
                Text("\(model.status.aiApps.formatted(.list(type: .and))) can read your synced notes through Sift's server. Disconnect an app from your account on the web.")
            }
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
    @State private var isShown = false
    @State private var isWorking = false
    @FocusState private var focused: Field?

    private enum Field { case passphrase, again }

    private var isNew: Bool { purpose != .enter }
    private var isLongEnough: Bool { passphrase.count >= PassphraseStrength.minimumLength }
    private var matches: Bool { !again.isEmpty && passphrase == again }
    private var isReady: Bool { isNew ? isLongEnough && matches : !passphrase.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: purpose == .enter ? "lock.open" : "lock.shield")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 44, height: 44)
                    .background(.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title3.weight(.semibold))
                    Text(explanation)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                field("Passphrase", text: $passphrase, focus: .passphrase)
                if isNew {
                    PassphraseStrengthMeter(passphrase: passphrase)
                    field("Type it again", text: $again, focus: .again)
                    VStack(alignment: .leading, spacing: 4) {
                        requirement("At least \(PassphraseStrength.minimumLength) characters", met: isLongEnough)
                        requirement("Both entries match", met: matches)
                    }
                }
                Toggle("Show passphrase", isOn: $isShown).toggleStyle(.checkbox)
            }

            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                if isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(action: submit) {
                    Text(actionTitle).frame(minWidth: 70)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!isReady || isWorking)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 460)
        .onAppear {
            model.problem = nil
            focused = .passphrase
        }
    }

    /// A labeled field that hides what is typed unless the owner asks to see it.
    private func field(_ label: String, text: Binding<String>, focus: Field) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.callout.weight(.medium))
            Group {
                if isShown {
                    TextField(label, text: text)
                } else {
                    SecureField(label, text: text)
                }
            }
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .controlSize(.large)
            .focused($focused, equals: focus)
            .onSubmit { if isReady { submit() } }
        }
    }

    private func requirement(_ text: String, met: Bool) -> some View {
        Label(text, systemImage: met ? "checkmark.circle.fill" : "circle")
            .font(.callout)
            .foregroundStyle(met ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
    }

    private var title: String {
        switch purpose {
        case .choose: "Choose a passphrase"
        case .enter: "Enter your passphrase"
        case .change: "Choose a new passphrase"
        }
    }

    private var actionTitle: String {
        switch purpose {
        case .choose: "Turn On Sync"
        case .enter: "Unlock"
        case .change: "Change"
        }
    }

    private var explanation: String {
        switch purpose {
        case .choose:
            "It encrypts your notes before they leave this Mac. Only you know it, so nobody else can read them, and nobody can reset it for you."
        case .enter:
            "This account already has a passphrase. It opens your notes, and it stays on this Mac."
        case .change:
            "You'll use the new one on the web and on any other Mac from now on. Your notes don't need to be sent again."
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

/// "Sync Now" in the menu bar menu. Only there while sync is on.
struct SyncMenuItem: View {
    let sync: SyncModel

    var body: some View {
        if sync.phase == .on, sync.status.enabled {
            Button(sync.isSyncing ? "Syncing…" : "Sync Now") { sync.requestSync() }
                .disabled(sync.isSyncing)
        }
    }
}
