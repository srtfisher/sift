import SwiftUI

/// The Meeting menu, where people can find what Sift does and its shortcuts.
struct MeetingCommands: Commands {
    let model: AppModel?

    var body: some Commands {
        CommandMenu("Meeting") {
            if let model {
                let library = model.library
                if model.active == nil {
                    Button("Start Recording") { model.start(app: model.currentCall) }
                        .keyboardShortcut("r", modifiers: [.command, .shift])
                } else {
                    Button("Stop and Write Notes") { model.stop() }
                        .keyboardShortcut("r", modifiers: [.command, .shift])
                    Button("Open Notepad") { model.openNotepad() }
                }
                Divider()
                Button("Search Meetings") { model.inLibrary { $0.wantsSearch = true } }
                    .keyboardShortcut("k")
                Button("Ask Your Meetings") {
                    model.inLibrary { $0.select(LibraryModel.askID) }
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(library.known.isEmpty)
                Button("Show Trash") { model.inLibrary { $0.select(LibraryModel.trashID) } }
                Divider()
                Group {
                    Button("Show Notes") { library.page = .notes }.keyboardShortcut("1")
                    Button("Show Transcript") { library.page = .transcript }.keyboardShortcut("2")
                    Button("Show My Notes") { library.page = .jottings }
                        .keyboardShortcut("3")
                        .disabled(library.jottings == nil)
                    Divider()
                    Button("Ask \(library.provider.name) to Change Notes") { library.requestChange() }
                        .keyboardShortcut("k", modifiers: [.command, .shift])
                    Button("Undo \(library.provider.name)'s Edit") { library.undoRevision() }
                        .disabled(!library.canUndoRevision)
                    Button("Copy Notes or Transcript") { library.copy() }
                        .keyboardShortcut("c", modifiers: [.command, .shift])
                    Button("Show in Finder") { library.showInFinder() }
                    Divider()
                    Button("Move to Trash") { library.meeting.map(library.trash) }
                }
                .disabled(library.meeting == nil || !model.isLibraryInFront)
            }
        }
    }
}
