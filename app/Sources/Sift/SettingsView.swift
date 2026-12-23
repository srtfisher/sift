import SiftKit
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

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
