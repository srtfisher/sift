import SwiftUI

struct TrashView: View {
    let model: LibraryModel
    @State private var deleting: TrashedMeeting?

    var body: some View {
        Group {
            if model.trashed.isEmpty {
                ContentUnavailableView("No meetings in the Trash", systemImage: "trash")
            } else {
                List {
                    Section {
                        ForEach(model.trashed) { row($0) }
                    } footer: {
                        Text("Meetings stay here until you empty the Trash in Finder.")
                            .font(.brand(.caption1)).foregroundStyle(.secondary)
                    }
                }
            }
        }
        // macOS doesn't tell apps when the Trash is emptied.
        .task {
            while (try? await Task.sleep(for: .seconds(2))) != nil { model.checkTrash() }
        }
        .navigationTitle("Trash")
        .confirmationDialog(
            "Permanently delete “\(deleting?.title ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { meeting in
            Button("Delete", role: .destructive) { model.deleteFromTrash(meeting) }
        } message: { _ in
            Text("This deletes the notes, transcript and recording. You can't undo it.")
        }
    }

    private func row(_ meeting: TrashedMeeting) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(meeting.title).lineLimit(1)
                Text("Deleted \(meeting.trashedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.brand(.caption1)).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Put Back") { model.putBack(meeting) }
                .accessibilityLabel("Put back \(meeting.title)")
            Button("Delete Immediately…", systemImage: "trash") { deleting = meeting }
                .labelStyle(.iconOnly)
                .help("Delete Immediately…")
                .accessibilityLabel("Delete \(meeting.title) immediately")
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Put Back") { model.putBack(meeting) }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([meeting.notes])
            }
            Divider()
            Button("Delete Immediately…", role: .destructive) { deleting = meeting }
        }
    }
}
