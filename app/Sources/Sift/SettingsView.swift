import SiftKit
import SwiftUI

/// The sections of Settings, listed down the left side of the window.
enum SettingsPane: String, CaseIterable, Identifiable {
    case general, notes, templates, recordings, sync, connections

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .notes: "Notes"
        case .templates: "Templates"
        case .recordings: "Recordings"
        case .sync: "Sync"
        case .connections: "Connections"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .notes: "note.text"
        case .templates: "doc.on.doc"
        case .recordings: "waveform"
        case .sync: "arrow.triangle.2.circlepath"
        case .connections: "link"
        }
    }

    var summary: String? {
        switch self {
        case .templates:
            "Sift follows the one that fits each call. If none does, you get Sift's usual notes."
        case .sync:
            "Sift works without it. If you turn it on, your notes and transcripts are encrypted on this Mac with a passphrase only you know, then sent to the web so you can read and share them there. The audio never leaves this Mac."
        case .connections: "Other apps that can start Sift or read your meetings."
        default: nil
        }
    }

    /// Whether a line is drawn above this one in the list, to set it apart from the group before.
    var startsGroup: Bool { self == .notes || self == .sync }

    /// Sync stays out of the list until it is switched on for this copy of Sift.
    static func shown(syncAvailable: Bool) -> [SettingsPane] {
        allCases.filter { $0 != .sync || syncAvailable }
    }
}

struct SettingsView: View {
    @Bindable var model: AppModel
    @AppStorage("settingsPane") private var pane = SettingsPane.general
    @State private var copied: ConnectedApp?
    @State private var canReadZoom = ZoomPeople.isAllowed

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(pane.title).font(.title3.weight(.semibold))
                    if let summary = pane.summary {
                        Text(summary)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 26)
                .padding(.bottom, 4)
                ScrollView {
                    VStack(alignment: .leading, spacing: 30) {
                        if let problem = model.settingsProblem {
                            Label(problem, systemImage: "exclamationmark.triangle")
                        }
                        content
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .settingsPane()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: model.sync.phase) { _, phase in
            // Coming back from the browser lands on the step that needs attention.
            if phase != .off, SyncModel.isAvailable() { pane = .sync }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPane.shown(syncAvailable: SyncModel.isAvailable())) { item in
                if item.startsGroup {
                    Divider().padding(.vertical, 8).padding(.horizontal, 10)
                }
                Button {
                    pane = item
                } label: {
                    Label(item.title, systemImage: item.symbol)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 7)
                        .padding(.horizontal, 10)
                        .background(
                            pane == item ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                            in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .fontWeight(pane == item ? .semibold : .regular)
                .accessibilityAddTraits(pane == item ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 22)
        .frame(width: 188)
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .general: general
        case .notes: notes
        case .templates: TemplatesSection(library: model.library)
        case .recordings: recordings
        case .sync: SyncSection(model: model.sync)
        case .connections: connections
        }
    }

    @ViewBuilder private var notes: some View {
        SettingsGroup {
            LabeledContent("Notes folder") {
                HStack {
                    Text(model.library.folderURL.displayPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Change…") { model.changeNotesFolder() }
                        .accessibilityLabel("Change notes folder")
                        .disabled(!model.canChangeNotesFolder)
                }
            }
            LabeledContent("Your name") {
                TextField("Your name", text: $model.preferences.ownerName, prompt: Text(NSFullUserName()))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
            }
        }
        SettingsGroup("Who writes them") {
            LabeledContent("Notes are written by") {
                Picker("Notes are written by", selection: $model.preferences.provider) {
                    ForEach(Provider.all, id: \.self) { Text($0.name).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .tint(.primary)
            }
            LabeledContent("Model") {
                Picker("Model", selection: notesModel) {
                    ForEach(NotesModel.choices(for: provider, including: notesModel.wrappedValue), id: \.self) {
                        Text(NotesModel.label($0)).tag($0)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .tint(.primary)
            }
            LabeledContent("\(provider.name) status") { assistantStatus }
            Toggle(isOn: $model.preferences.useCalendar) {
                Text("Look up calls in Google Calendar")
                Text(
                    provider == .claude
                        ? "Adds the meeting's title and who was invited, if Google Calendar is connected to your Claude account. Connect Google Drive too for the full names of people your calendar lists only by address."
                        : "Works only when Claude writes your notes, because it uses your Claude account.")
            }
            .disabled(provider != .claude)
        }
    }

    @ViewBuilder private var recordings: some View {
        SettingsGroup {
            LabeledContent {
                Picker("Keep audio for", selection: $model.preferences.audioRetentionDays) {
                    ForEach(AudioRetention.choices(including: model.preferences.audioRetentionDays), id: \.self) {
                        Text(AudioRetention.label($0)).tag($0)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .tint(.primary)
            } label: {
                Text("Keep audio for")
                Text("Older audio is deleted once a day. Notes and transcripts are kept.")
            }
            LabeledContent {
                if canReadZoom {
                    Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button("Allow…") { ZoomPeople.askForAccess() }
                        .accessibilityLabel("Allow Sift to read names from Zoom")
                }
            } label: {
                Text("Use Zoom's names")
                Text("During a Zoom call, Sift reads who is there and who is unmuted, to show who is talking. macOS calls this Accessibility access.")
            }
            .watchesZoomAccess($canReadZoom)
        }
    }

    @ViewBuilder private var general: some View {
        SettingsGroup {
            LabeledContent("Appearance") {
                Picker("Appearance", selection: $model.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .tint(.primary)
            }
            Toggle("Open at login", isOn: $model.opensAtLogin)
            Toggle(isOn: $model.showsInDock) {
                Text("Show in the Dock and app switcher")
                Text("Sift is always in the menu bar.")
            }
        }
        if model.updater.isAvailable {
            SettingsGroup("Updates") { UpdateSettings(updater: model.updater) }
        }
        SettingsGroup("About") {
            LabeledContent("Permissions and setup") {
                Button("Run Setup Again…") {
                    model.setup.restart()
                    model.showSetup()
                }
            }
            LabeledContent("Version") {
                HStack {
                    Text(AppVersion.label(Bundle.main.infoDictionary ?? [:]))
                        .textSelection(.enabled)
                    if model.updater.isAvailable {
                        Button("Check for Updates…") { model.updater.check() }
                    }
                }
            }
        }
    }

    @ViewBuilder private var connections: some View {
        if model.setup.hasRaycast {
            SettingsGroup("Raycast") {
                LabeledContent("Sift's commands") {
                    if model.setup.raycast == .done {
                        Label("Added", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Add…") {
                            model.setup.fix(.raycast)
                            model.showSetup()
                        }
                        .accessibilityLabel("Add Sift to Raycast")
                    }
                }
            }
        }
        SettingsGroup("Claude and ChatGPT") {
            ForEach(Provider.all, id: \.self, content: location)
            if let server = MeetingAccess.server {
                LabeledContent {
                    Menu(model.setup.isFullyConnected ? "Connected" : "Connect") {
                        if !model.setup.isFullyConnected {
                            Button("Connect…") {
                                model.setup.fix(.connect)
                                model.showSetup()
                            }
                            Divider()
                        }
                        ForEach(ConnectedApp.all, id: \.self) { app in
                            Button("Copy Setup for \(app.name)") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(
                                    app.setup(server: server.path), forType: .string)
                                copied = app
                            }
                        }
                    }
                    .fixedSize()
                    .tint(.primary)
                    .accessibilityLabel("Use your meetings in other apps")
                } label: {
                    Text("Use your meetings in other apps")
                    Text(
                        copied?.nextStep
                            ?? "Lets Claude or ChatGPT search and read your notes and transcripts when you ask about them. They can't change them. Those include other people's words, so check what an app wants to do before you approve it."
                    )
                }
            }
        }
    }

    private var provider: Provider { model.preferences.provider }

    private var notesModel: Binding<String> {
        provider == .claude ? $model.preferences.notesModel : $model.preferences.openaiModel
    }

    private func location(of provider: Provider) -> some View {
        let path = provider == .claude ? $model.preferences.claudePath : $model.preferences.codexPath
        return LabeledContent {
            Menu(path.wrappedValue.isEmpty ? "Automatic" : "Custom") {
                Button("Find Automatically") { path.wrappedValue = "" }
                Button("Choose…") { model.chooseTool(for: provider) }
            }
            .fixedSize()
            .tint(.primary)
            .accessibilityLabel("Where Sift looks for \(provider.tool)")
        } label: {
            Text("Where Sift looks for \(provider.tool)")
            if !path.wrappedValue.isEmpty {
                Text(URL(filePath: path.wrappedValue).displayPath)
            }
        }
    }

    @ViewBuilder private var assistantStatus: some View {
        switch model.setup.assistant {
        case .ready:
            Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .checking: Text("Checking…")
        case .installing: Text("Installing…")
        case .signingIn: Text("Signing in…")
        case .notInstalled: needsSetup("Not installed")
        case .signedOut: needsSetup("Signed out")
        case .problem(let reason): needsSetup(reason)
        }
    }

    private func needsSetup(_ status: String) -> some View {
        HStack {
            Text(status)
            Button("Set Up…") {
                model.setup.fix(.assistant)
                model.showSetup()
            }
            .accessibilityLabel("Set up \(provider.name)")
        }
    }
}

/// The `sift-mcp` program inside Sift, which other apps read past meetings through.
enum MeetingAccess {
    struct NotInstalled: LocalizedError {
        let errorDescription: String? =
            "Move Sift to your Applications folder, open it from there, and try again."
    }

    /// Missing when Sift runs from a disk image or from where macOS puts a fresh download, both of
    /// which are read-only and go away.
    static let server: URL? = {
        let url = Bundle.main.url(forAuxiliaryExecutable: "sift-mcp")
        let volume = try? url?.resourceValues(forKeys: [.volumeIsReadOnlyKey])
        return volume?.volumeIsReadOnly == true ? nil : url
    }()
}

extension ConnectedApp {
    static let all: [ConnectedApp] = [.claudeDesktop, .claudeCode, .chatGpt]

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude Desktop"
        case .chatGpt: "ChatGPT and Codex"
        }
    }

    var nextStep: String {
        switch self {
        case .claudeCode: "Copied. Paste it in Terminal and press Return."
        case .chatGpt:
            "Copied. Paste it in Terminal and press Return. If ChatGPT is open, quit it and open it again."
        case .claudeDesktop:
            "Copied. In Claude, choose Settings → Developer → Edit Config, paste it into that file, and reopen Claude. If the file already lists servers, add only the sift entry to them."
        }
    }

    func setup(server: String) -> String {
        let quoted = "'\(server.replacing("'", with: "'\\''"))'"
        switch self {
        case .claudeCode: return "claude mcp add --scope user sift -- \(quoted)"
        case .chatGpt: return "codex mcp add sift -- \(quoted)"
        case .claudeDesktop:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
            let config = ["mcpServers": ["sift": ["command": server]]]
            return String(decoding: try! encoder.encode(config), as: UTF8.self)
        }
    }
}

enum NotesModel {
    static func choices(for provider: Provider, including current: String) -> [String] {
        let known =
            switch provider {
            case .claude: ["opus", "sonnet", "haiku"]
            case .openAi: ["", "gpt-6.2-sol", "gpt-6-luna"]
            }
        return known.contains(current) ? known : known + [current]
    }

    static func label(_ model: String) -> String {
        switch model {
        case "opus": "Claude Opus, most thorough"
        case "sonnet": "Claude Sonnet, quicker"
        case "haiku": "Claude Haiku, quickest"
        case "": "OpenAI's latest, most thorough"
        case "gpt-6.2-sol": "GPT-6.2 Sol, quicker"
        case "gpt-6-luna": "GPT-6 Luna, quickest"
        default: model
        }
    }
}

enum AppVersion {
    /// Builds from main carry their commit, because their version number is not a release's.
    static func label(_ info: [String: Any]) -> String {
        let build = info["CFBundleVersion"] as? String ?? "?"
        if let commit = info["SiftCommit"] as? String {
            return "Unreleased build \(build) (\(commit))"
        }
        return "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(build))"
    }
}

enum AudioRetention {
    static func choices(including current: UInt32) -> [UInt32] {
        Set([1, 7, 14, 30, 90, current]).sorted()
    }

    static func label(_ days: UInt32) -> String { days == 1 ? "1 day" : "\(days) days" }
}
