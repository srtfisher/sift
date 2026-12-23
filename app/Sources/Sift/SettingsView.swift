import SiftKit
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var copied: ClaudeApp?

    var body: some View {
        Form {
            if let problem = model.settingsProblem {
                Label(problem, systemImage: "exclamationmark.triangle")
            }
            Section("Notes") {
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
                TextField(
                    "Your name", text: $model.preferences.ownerName,
                    prompt: Text(NSFullUserName()))
                Picker("Notes are written by", selection: $model.preferences.notesModel) {
                    ForEach(NotesModel.choices(including: model.preferences.notesModel), id: \.self) {
                        Text(NotesModel.label($0)).tag($0)
                    }
                }
                Toggle(isOn: $model.preferences.useCalendar) {
                    Text("Look up calls in Google Calendar")
                    Text("Adds the meeting's title and who was invited, if Google Calendar is connected to your Claude account.")
                }
            }
            TemplatesSection(library: model.library)
            Section("Recordings") {
                Picker(selection: $model.preferences.audioRetentionDays) {
                    ForEach(AudioRetention.choices(including: model.preferences.audioRetentionDays), id: \.self) {
                        Text(AudioRetention.label($0)).tag($0)
                    }
                } label: {
                    Text("Keep audio for")
                    Text("Older audio is deleted once a day. Notes and transcripts are kept.")
                }
            }
            Section("General") {
                Toggle("Open at login", isOn: $model.opensAtLogin)
                Toggle(isOn: $model.showsInDock) {
                    Text("Show in the Dock and app switcher")
                    Text("Sift is always in the menu bar.")
                }
                LabeledContent("Permissions and setup") {
                    Button("Run Setup Again…") {
                        model.setup.restart()
                        model.showSetup()
                    }
                }
            }
            if model.setup.hasRaycast {
                Section("Raycast") {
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
            Section("Claude") {
                LabeledContent("Status") { claudeStatus }
                LabeledContent {
                    Menu(model.preferences.claudePath.isEmpty ? "Automatic" : "Custom") {
                        Button("Find Automatically") { model.preferences.claudePath = "" }
                        Button("Choose…") { model.chooseClaude() }
                    }
                    .fixedSize()
                    .accessibilityLabel("Where Sift looks for Claude")
                } label: {
                    Text("Where Sift looks for Claude")
                    if !model.preferences.claudePath.isEmpty {
                        Text(URL(filePath: model.preferences.claudePath).displayPath)
                    }
                }
                if let server = MeetingAccess.server {
                    LabeledContent {
                        Menu(model.setup.isFullyConnected ? "Connected" : "Connect") {
                            if !model.setup.isFullyConnected {
                                Button("Connect…") {
                                    model.setup.fix(.askClaude)
                                    model.showSetup()
                                }
                                Divider()
                            }
                            ForEach(ClaudeApp.all, id: \.self) { app in
                                Button("Copy Setup for \(app.name)") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(
                                        app.setup(server: server.path), forType: .string)
                                    copied = app
                                }
                            }
                        }
                        .fixedSize()
                        .accessibilityLabel("Use your meetings in Claude")
                    } label: {
                        Text("Use your meetings in Claude")
                        Text(
                            copied?.nextStep
                                ?? "Lets Claude search and read your notes and transcripts when you ask about them. It can't change them. They include other people's words, so check what Claude wants to do before you approve it."
                        )
                    }
                }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
    }

    @ViewBuilder private var claudeStatus: some View {
        switch model.setup.claude {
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
                model.setup.fix(.claude)
                model.showSetup()
            }
            .accessibilityLabel("Set up Claude")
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

extension ClaudeApp {
    static let all: [ClaudeApp] = [.desktop, .code]

    var name: String {
        switch self {
        case .code: "Claude Code"
        case .desktop: "Claude Desktop"
        }
    }

    var nextStep: String {
        switch self {
        case .code: "Copied. Paste it in Terminal and press Return."
        case .desktop:
            "Copied. In Claude, choose Settings → Developer → Edit Config, paste it into that file, and reopen Claude. If the file already lists servers, add only the sift entry to them."
        }
    }

    func setup(server: String) -> String {
        switch self {
        case .code:
            let quoted = server.replacing("'", with: "'\\''")
            return "claude mcp add --scope user sift -- '\(quoted)'"
        case .desktop:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
            let config = ["mcpServers": ["sift": ["command": server]]]
            return String(decoding: try! encoder.encode(config), as: UTF8.self)
        }
    }
}

enum NotesModel {
    static func choices(including current: String) -> [String] {
        let known = ["opus", "sonnet", "haiku"]
        return known.contains(current) ? known : known + [current]
    }

    static func label(_ model: String) -> String {
        switch model {
        case "opus": "Claude Opus, most thorough"
        case "sonnet": "Claude Sonnet, quicker"
        case "haiku": "Claude Haiku, quickest"
        default: model
        }
    }
}

enum AudioRetention {
    static func choices(including current: UInt32) -> [UInt32] {
        Set([1, 7, 14, 30, 90, current]).sorted()
    }

    static func label(_ days: UInt32) -> String { days == 1 ? "1 day" : "\(days) days" }
}
