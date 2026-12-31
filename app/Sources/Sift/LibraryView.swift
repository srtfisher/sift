import SiftKit
import SwiftUI

struct LibraryView: View {
    @Bindable var model: LibraryModel

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 270, max: 360)
        } detail: {
            Group {
                if model.selection == LibraryModel.askID {
                    AskView(library: model)
                } else if model.selection == LibraryModel.trashID {
                    TrashView(model: model)
                } else if model.selection == LibraryModel.liveID, let live = model.live {
                    LiveView(live: live, stop: model.stopRecording)
                } else if model.selection?.hasPrefix("/") == true {
                    WritingView(model: model)
                } else if model.selection != nil {
                    MeetingDetail(model: model)
                } else {
                    nothingSelected.navigationTitle("Sift")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top) { banner }
            .overlay {
                if let calls = model.milestone {
                    MilestoneView(calls: calls, dismiss: model.dismissMilestone).transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.3), value: model.milestone)
            .background(Color(nsColor: .siftPaper), ignoresSafeAreaEdges: .all)
            .toolbarBackground(Color(nsColor: .siftPaper), for: .windowToolbar)
        }
        .confirmationDialog(
            "Delete this recording?",
            isPresented: Binding(
                get: { model.deletingRecording != nil },
                set: { if !$0 { model.deletingRecording = nil } }),
            presenting: model.deletingRecording
        ) { recording in
            Button("Delete", role: .destructive) { model.deleteRecording(recording) }
        } message: { recording in
            Text("“\(recording.displayTitle)” has no notes yet, so nothing of it will be left. You can't undo this.")
        }
        .confirmationDialog(
            "Permanently delete “\(model.confirmingDelete?.title ?? "")”?",
            isPresented: Binding(
                get: { model.confirmingDelete != nil },
                set: { if !$0 { model.confirmingDelete = nil } }),
            presenting: model.confirmingDelete
        ) { meeting in
            Button("Delete", role: .destructive) { model.deletePermanently(meeting) }
        } message: { _ in
            Text("This deletes the notes, transcript, recording and anything else in the meeting's folder. You can't undo it.")
        }
    }

    @ViewBuilder private var nothingSelected: some View {
        if !model.hasLoaded {
            Color.clear
        } else if let message = model.message, model.undoTrash == nil {
            ContentUnavailableView(
                "That meeting can't be opened", systemImage: "doc.questionmark",
                description: Text(message))
        } else if model.meetings.isEmpty && model.query.isEmpty {
            ContentUnavailableView {
                Label {
                    Text("Your notes will appear here")
                } icon: {
                    Image(nsImage: SiftMark.image(size: 48))
                }
            } description: {
                Text("Join a call and Sift will offer to take notes. To see how it works first, record yourself saying a few sentences.")
            } actions: {
                Button("Try It Now", action: model.tryRecording)
                    .buttonStyle(AlwaysActiveButtonStyle(isPrimary: true))
            }
        } else {
            ContentUnavailableView("Pick a meeting", systemImage: "sidebar.left")
        }
    }

    @ViewBuilder private var banner: some View {
        if let message = model.message {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(message).font(.brand(.callout)).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if let undo = model.undoTrash { Button("Undo", action: undo) }
                Button("Dismiss", systemImage: "xmark") { model.message = nil }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
            }
            .padding(12)
            .background(.regularMaterial, in: .rect(cornerRadius: 10))
            .padding(.horizontal, 20)
            .padding(.top, 6)
        }
    }
}

private struct Sidebar: View {
    @Bindable var model: LibraryModel
    @FocusState private var isSearching: Bool

    var body: some View {
        List(selection: Binding(get: { model.selection }, set: { model.select($0) })) {
            if !model.known.isEmpty {
                Label {
                    Text("Ask Your Meetings").font(.brand(.body, .medium))
                } icon: {
                    Image(nsImage: SiftMark.image(size: 22))
                        .foregroundStyle(Color(nsColor: .siftTomato))
                }
                .tag(LibraryModel.askID)
                .listRowBackground(rowBackground(LibraryModel.askID))
            }
            if !model.trashed.isEmpty || model.selection == LibraryModel.trashID {
                Label("Trash", systemImage: "trash")
                    .font(.brand(.body))
                    .badge(model.trashed.count)
                    .tag(LibraryModel.trashID)
            }
            if let live = model.live {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(live.recording.displayTitle).font(.brand(.body)).lineLimit(1)
                            Text(live.recording.date, style: .timer)
                                .font(.brand(.caption1)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "record.circle.fill")
                            .accessibilityLabel("Recording")
                    }
                    .padding(.vertical, 2)
                    .marked(by: MeetingDot(kind: .selected))
                    .tag(LibraryModel.liveID)
                    .listRowBackground(rowBackground(LibraryModel.liveID))
                } header: {
                    heading("Now")
                }
            }
            if !model.waiting.isEmpty {
                Section {
                    ForEach(model.waiting, id: \.id) { recording in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(recording.displayTitle).font(.brand(.body)).lineLimit(1)
                                Text(recording.date, format: .dateTime.weekday().hour().minute())
                                    .font(.brand(.caption1)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.isWriting { ProgressView().controlSize(.small) }
                        }
                        .marked(by: MeetingDot(kind: .writing))
                        .tag(LibraryModel.waitingID(recording))
                        .listRowBackground(rowBackground(LibraryModel.waitingID(recording)))
                        .contextMenu {
                            Button("Delete Recording…", role: .destructive) {
                                model.deletingRecording = recording
                            }
                            .disabled(model.isWriting)
                        }
                    }
                    if !model.isWriting && model.isOnline { Button("Try Again", action: model.retry) }
                } header: {
                    heading(
                        model.isWriting
                            ? "Writing Notes"
                            : model.isOnline ? "Waiting" : "Waiting for the Internet")
                }
            }
            ForEach(days, id: \.title) { day in
                Section {
                    ForEach(day.meetings, id: \.folder) { row($0) }
                } header: {
                    heading(day.title)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(nsColor: .siftSidebar), ignoresSafeAreaEdges: .all)
        .onDeleteCommand { if let meeting = model.meeting { model.trash(meeting) } }
        .searchable(text: $model.query, placement: .sidebar, prompt: "Search, #tag, @person  ⌘K")
        .searchFocused($isSearching)
        .background {
            // A menu item has room for one shortcut, and people expect ⌘F to search too.
            Button("Search Meetings") { isSearching = true }
                .keyboardShortcut("f")
                .hidden()
        }
        .onChange(of: model.wantsSearch, initial: true) {
            guard model.wantsSearch else { return }
            model.wantsSearch = false
            isSearching = true
        }
        .searchSuggestions {
            ForEach(model.tagSuggestions, id: \.self) { tag in
                Text(tag).searchCompletion("#\(tag)")
            }
            ForEach(model.peopleSuggestions, id: \.key) { person in
                Label(person.name, systemImage: "person").searchCompletion(person.searchTerm)
            }
        }
        .overlay {
            if model.hasLoaded && model.meetings.isEmpty && !model.query.isEmpty {
                ContentUnavailableView.search(text: model.query)
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.brand(.subheadline, .semibold))
    }

    private func row(_ meeting: ArchivedMeeting) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(meeting.title).font(.brand(.body)).lineLimit(1)
            Group {
                if let snippet = meeting.snippet {
                    Text(snippet).lineLimit(2)
                } else {
                    Text(
                        [meeting.date?.formatted(date: .omitted, time: .shortened), meeting.app]
                            .compactMap(\.self).joined(separator: " · "))
                }
            }
            .font(.brand(.caption1))
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .marked(by: dot(for: meeting))
        .accessibilityElement(children: .combine)
        .accessibilityValue(meeting.hasOpenItems ? "Has open action items" : "")
        .tag(meeting.folder)
        .listRowBackground(rowBackground(meeting.folder))
        .contextMenu {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([
                    model.folderURL.appending(path: meeting.folder)
                ])
            }
            Divider()
            Button("Move to Trash") { model.trash(meeting) }
                .disabled(!model.canDelete(meeting.folder))
            Button("Delete Immediately…", role: .destructive) { model.confirmingDelete = meeting }
                .disabled(!model.canDelete(meeting.folder))
        }
    }

    private func dot(for meeting: ArchivedMeeting) -> MeetingDot {
        MeetingDot(
            kind: model.selection == meeting.folder
                ? .selected : meeting.hasOpenItems ? .open : .plain,
            isArriving: model.arriving != nil && model.arriving == meeting.id)
    }

    private func rowBackground(_ id: String) -> some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Color(nsColor: .siftSelection))
            .padding(.horizontal, 10)
            // Hides the system's own selection, which would show at the corners.
            .background(Color(nsColor: .siftSidebar))
            .opacity(model.selection == id ? 1 : 0)
    }

    private var days: [(title: String, meetings: [ArchivedMeeting])] {
        var days: [(title: String, meetings: [ArchivedMeeting])] = []
        for meeting in model.meetings {
            let title = meeting.date?.dayTitle ?? "No Date"
            if days.last?.title == title {
                days[days.count - 1].meetings.append(meeting)
            } else if let index = days.firstIndex(where: { $0.title == title }) {
                days[index].meetings.append(meeting)
            } else {
                days.append((title, [meeting]))
            }
        }
        return days
    }
}

private struct MeetingDetail: View {
    @Bindable var model: LibraryModel
    @State private var instruction = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isAsking: Bool

    private var isRevising: Bool { model.selection.map(model.revising.contains) ?? false }

    var body: some View {
        Group {
            switch model.page {
            case .notes:
                MarkdownEditor(
                    text: model.notes, isEditable: !isRevising, header: header,
                    accessory: AnyView(MeetingDetails(model: model, showsTags: true)),
                    isArriving: model.arriving != nil && model.arriving == model.meeting?.id
                ) {
                    [folder = model.selection] in
                    if let folder { model.edit($0, in: folder) }
                }
                .id(model.selection)
                .opacity(isRevising ? 0.45 : 1)
                .animation(.easeOut(duration: 0.25), value: isRevising)
                .safeAreaInset(edge: .bottom) { askBar }
            case .jottings:
                MarkdownEditor(
                    text: model.jottings ?? "", isEditable: false, header: header,
                    accessory: AnyView(MeetingDetails(model: model))
                ) { _ in }
                    .id(model.selection)
            case .transcript:
                TranscriptView(
                    transcript: model.transcript, lines: model.transcriptLines, title: title,
                    details: MeetingDetails(model: model))
            }
        }
        .onChange(of: model.awaitsArrival, initial: true) {
            if model.awaitsArrival { model.beginArrival(animated: !reduceMotion) }
        }
        .onAppear(perform: model.loadTemplates)
        .navigationTitle(title)
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Show", selection: $model.page) {
                    Text("Notes").tag(LibraryModel.Page.notes)
                    if model.jottings != nil {
                        Text("My Notes").tag(LibraryModel.Page.jottings)
                    }
                    Text("Transcript").tag(LibraryModel.Page.transcript)
                }
                .pickerStyle(.segmented)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Menu("Rewrite Notes", systemImage: "arrow.trianglehead.2.clockwise") {
                    Section("Write These Notes Again As") {
                        ForEach(model.templates, id: \.name) { template in
                            Button(template.name) { model.rewrite(with: template.name) }
                        }
                    }
                }
                .help("Write these notes again with a template")
                .disabled(
                    isRevising || model.templates.isEmpty || model.page != .notes
                        || (model.transcript ?? "").isEmpty && (model.jottings ?? "").isEmpty)
                Button(
                    model.hasCopied ? "Copied" : "Copy",
                    systemImage: model.hasCopied ? "checkmark" : "doc.on.doc"
                ) { model.copy() }
                    .contentTransition(.symbolEffect(.replace))
                    .help(model.page == .transcript ? "Copy the transcript" : "Copy the notes")
                Button("Show in Finder", systemImage: "folder", action: model.showInFinder)
                    .help("Show in Finder")
                Button("Move to Trash", systemImage: "trash") {
                    if let meeting = model.meeting { model.trash(meeting) }
                }
                .disabled(isRevising || model.meeting == nil)
                .help("Move to Trash")
            }
        }
    }

    private var title: String { model.meeting?.title ?? model.selection ?? "" }

    private var header: MarkdownEditor.Header { .init(title: title) }

    private var askBar: some View {
        HStack(spacing: 10) {
            if isRevising {
                ProgressView().controlSize(.small)
                Text("\(model.provider.name) is writing…").foregroundStyle(.secondary)
                Spacer()
            } else {
                TextField("Ask \(model.provider.name) to change these notes", text: $instruction)
                    .textFieldStyle(.plain)
                    .focused($isAsking)
                    .onSubmit(ask)
                if model.canUndoRevision && instruction.isEmpty {
                    Button("Undo \(model.provider.name)'s Edit", action: model.undoRevision)
                        .buttonStyle(.borderless)
                }
                if !instruction.isEmpty {
                    Button("Send", systemImage: "arrow.up.circle.fill", action: ask)
                        .labelStyle(.iconOnly).buttonStyle(.plain)
                        .font(.title2).foregroundStyle(.sift)
                }
            }
        }
        .frame(height: 22)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: 620)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .onChange(of: model.wantsChange, initial: true) {
            guard model.wantsChange else { return }
            model.wantsChange = false
            isAsking = true
        }
    }

    private func ask() {
        let request = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else { return }
        instruction = ""
        model.revise(request)
    }
}

private struct TranscriptView: View {
    let transcript: String?
    let lines: [TranscriptLine]
    let title: String
    let details: MeetingDetails

    private var plain: String? { lines.isEmpty ? transcript : nil }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(AttributedString(BrandFont.title(title)))
                    details
                }
                .padding(.bottom, 8)
                if let plain { Text(plain) }
                if lines.isEmpty && plain == nil {
                    Text("There is no transcript for this meeting.").foregroundStyle(.secondary)
                }
                ForEach(lines.indices, id: \.self) { index in
                    let line = lines[index]
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(line.speaker).font(.brand(.headline))
                            Text(line.time).font(.brand(.caption1)).monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Text(line.text).font(.brand(size: 14)).lineSpacing(4)
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
        }
    }
}
