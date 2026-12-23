import SiftKit
import SwiftUI

@Observable
final class LibraryModel {
    enum Page { case notes, jottings, transcript }

    /// Selects the call being recorded. No folder can have this name.
    static let liveID = "/live"
    static let askID = "/ask"
    static let offlineMessage = "You're offline. Try again when you're connected."

    private(set) var meetings: [ArchivedMeeting] = []
    private(set) var recent: [ArchivedMeeting] = []
    private(set) var allTags: [String] = []
    private(set) var templates: [Template] = []
    private(set) var isSuggestingTags = false
    private(set) var hasLoaded = false
    var waiting: [Recording] = []
    var isWriting = false
    /// Who writes the notes.
    var provider = Provider.claude
    /// Requests hang for minutes without a connection, so requests are refused up front.
    var isOnline = true { didSet { ask.isOnline = isOnline } }
    var deletingRecording: Recording?
    /// Set to move the keyboard to a field, which clears it once it has.
    var wantsSearch = false
    var wantsChange = false
    private(set) var live: LiveModel?
    let ask: AskModel
    /// Every meeting by folder, whatever the search field is showing.
    private(set) var known: [String: ArchivedMeeting] = [:]
    /// The recording whose notes should open here as soon as they are written.
    private var awaited: String?
    /// Meetings whose new notes the owner hasn't opened yet, by id.
    private var unopened: Set<String> = []
    /// The meeting whose new notes are being shown off right now, by id.
    private(set) var arriving: String?
    /// Whether any of the library window can be seen.
    var isInView = false
    var query = "" { didSet { if query != oldValue { refresh() } } }

    private(set) var selection: String?
    private(set) var meeting: ArchivedMeeting?
    private(set) var notes = ""
    private(set) var transcript: String?
    private(set) var jottings: String?
    private(set) var canUndoRevision = false
    private(set) var revising: Set<String> = []
    var page = Page.notes
    var message: String? { didSet { undoTrash = nil } }
    /// Puts back the meeting named in `message`, right after it went to the Trash.
    private(set) var undoTrash: (() -> Void)?
    var confirmingDelete: ArchivedMeeting?

    @ObservationIgnored var retry: () -> Void = {}
    @ObservationIgnored var startRecording: () -> Void = {}
    @ObservationIgnored var stopRecording: () -> Void = {}
    @ObservationIgnored private var opensNextRecording = false
    @ObservationIgnored var deleteRecording: (Recording) -> Void = { _ in }
    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private var revision = ""
    @ObservationIgnored private var hasUnsavedText = false
    @ObservationIgnored private var hasWarnedAboutLosingText = false
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var refreshing = 0
    @ObservationIgnored private var watcher: FolderWatcher?

    init(engine: Engine) {
        self.engine = engine
        ask = AskModel { try engine.ask(question: $0, conversation: $1) }
    }

    var folderURL: URL { URL(filePath: engine.notesDir()) }

    // MARK: List

    func refresh() {
        watchFolder()
        refreshing += 1
        let request = refreshing
        let query = query
        Task { [engine] in
            do {
                let (found, tags) = try await offMain {
                    (try engine.search(query: query), try engine.tags())
                }
                guard request == refreshing else { return }
                meetings = found
                allTags = tags
                if query.isEmpty {
                    recent = Array(found.prefix(5))
                    known = Dictionary(found.map { ($0.folder, $0) }) { first, _ in first }
                }
                if let current = found.first(where: { $0.folder == selection }) { meeting = current }
                if selection == nil, let first = found.first, query.isEmpty { select(first.folder) }
            } catch { message = error.localizedDescription }
            hasLoaded = true
        }
    }

    private func watchFolder() {
        guard watcher == nil, FileManager.default.fileExists(atPath: folderURL.path) else { return }
        watcher = FolderWatcher(path: folderURL.path) { [weak self] in
            MainActor.assumeIsolated { self?.catchUp() }
        }
    }

    /// Shows whatever changed in the notes folder. File events can arrive late, so this also runs
    /// when the owner comes back to the window.
    func catchUp() {
        refresh()
        reconcile()
    }

    var canChangeFolder: Bool { revising.isEmpty }

    /// Shows the notes folder after it moved, staying on the same meeting if it came along.
    func folderChanged() {
        let previous = selection
        watcher = nil
        message = nil
        query = ""
        meetings = []
        recent = []
        selection = nil
        meeting = nil
        if previous == Self.liveID || previous == Self.askID {
            selection = previous
        } else if let previous,
            FileManager.default.fileExists(atPath: folderURL.appending(path: previous).path)
        {
            select(previous)
        }
        refresh()
    }

    // MARK: Live

    /// Records without a call and shows it, for someone seeing Sift for the first time.
    func tryRecording() {
        opensNextRecording = true
        startRecording()
    }

    func beginLive(_ live: LiveModel) {
        self.live = live
        if opensNextRecording { select(Self.liveID) }
        opensNextRecording = false
    }

    func endLive(discarded: Bool) {
        live?.saveNow()
        if selection == Self.liveID {
            if discarded { leaveLive(for: nil) } else { awaited = live?.recording.id }
        }
        live = nil
    }

    /// Opens finished notes in place of the call they came from, if that is still on screen.
    func finished(_ recording: Recording) {
        if recording.folder != nil { unopened.insert(recording.id) }
        guard awaited == recording.id else { return }
        awaited = nil
        if selection == Self.liveID { leaveLive(for: recording.folder) }
    }

    var awaitsArrival: Bool {
        isInView && page == .notes && meeting?.id.map(unopened.contains) == true
    }

    func beginArrival(animated: Bool) {
        guard awaitsArrival, let id = meeting?.id else { return }
        unopened.remove(id)
        guard animated else { return }
        arriving = id
        Task {
            try? await Task.sleep(for: .seconds(ArrivalPath.duration + 0.4))
            if arriving == id { arriving = nil }
        }
    }

    func gaveUp(on recording: Recording) {
        guard awaited == recording.id else { return }
        awaited = nil
        if selection == Self.liveID { leaveLive(for: nil) }
    }

    private func leaveLive(for folder: String?) {
        selection = nil
        if let folder { select(folder) } else { refresh() }
    }

    // MARK: Selected meeting

    func select(_ folder: String?) {
        guard folder != selection else { return }
        message = nil
        saveNow()
        if hasUnsavedText && !hasWarnedAboutLosingText {
            hasWarnedAboutLosingText = true
            message = "\(message ?? "These notes could not be saved.") Copy them first, or choose the other meeting again to leave them behind."
            return
        }
        selection = folder
        meeting = folder.flatMap { folder in
            meetings.first { $0.folder == folder } ?? known[folder]
        }
        if folder?.hasPrefix("/") != true { load() }
    }

    private func load() {
        hasUnsavedText = false
        hasWarnedAboutLosingText = false
        guard let selection else { return }
        do {
            show(try engine.read(folder: selection))
        } catch {
            self.selection = nil
            meeting = nil
            message = error.localizedDescription
        }
    }

    private func show(_ text: MeetingText) {
        notes = text.notes
        revision = text.revision
        transcript = text.transcript
        jottings = text.jottings
        if page == .jottings && jottings == nil { page = .notes }
        canUndoRevision = selection.map { engine.canUndo(folder: $0) } ?? false
    }

    /// Picks up a change made in another app.
    private func reconcile() {
        guard let selection, !selection.hasPrefix("/"), !revising.contains(selection) else { return }
        guard let onDisk = try? engine.read(folder: selection) else {
            followRename()
            if !hasUnsavedText { load() }
            return
        }
        guard onDisk.revision != revision || onDisk.transcript != transcript else { return }
        if hasUnsavedText { saveNow() } else { show(onDisk) }
    }

    func edit(_ text: String, in folder: String) {
        guard folder == selection else { return }
        notes = text
        hasUnsavedText = true
        saving?.cancel()
        saving = Task {
            guard (try? await Task.sleep(for: .seconds(0.6))) != nil else { return }
            saveNow()
        }
    }

    @discardableResult
    func saveNow() -> Bool {
        saving?.cancel()
        guard hasUnsavedText else { return true }
        followRename()
        guard let selection else { return false }
        do {
            switch try engine.save(folder: selection, notes: notes, basedOn: revision) {
            case .written(let revision):
                self.revision = revision
                hasUnsavedText = false
                canUndoRevision = engine.canUndo(folder: selection)
            case .keptCopy(let file):
                message = "These notes changed in another app. What you typed here is in “\(file)”."
                load()
            }
        } catch { message = error.localizedDescription }
        return !hasUnsavedText
    }

    /// Finds the selected meeting again if its folder was renamed in Finder.
    private func followRename() {
        guard let folder = selection, let id = meeting?.id,
            !FileManager.default.fileExists(atPath: folderURL.appending(path: folder).path),
            let moved = try? engine.search(query: "").first(where: { $0.id == id })
        else { return }
        selection = moved.folder
        meeting = moved
    }

    // MARK: Changing notes

    func requestChange() {
        page = .notes
        wantsChange = true
    }

    func revise(_ instruction: String) {
        saveNow()
        guard let folder = selection, !hasUnsavedText, !revising.contains(folder) else { return }
        message = nil
        guard checkConnection() else { return }
        change(folder) { try $0.revise(folder: folder, instruction: instruction) }
    }

    /// Writes the notes again from the transcript, following a template.
    func rewrite(with template: String) {
        saveNow()
        guard let folder = selection, !hasUnsavedText, !revising.contains(folder) else { return }
        message = nil
        guard checkConnection() else { return }
        change(folder) { try $0.rewrite(folder: folder, template: template) }
    }

    func undoRevision() {
        saveNow()
        guard let folder = selection else { return }
        change(folder) { try $0.undo(folder: folder) }
    }

    private func checkConnection() -> Bool {
        if !isOnline { message = Self.offlineMessage }
        return isOnline
    }

    private func change(
        _ folder: String, _ work: @escaping @Sendable (Engine) throws -> MeetingText
    ) {
        revising.insert(folder)
        Task { [engine] in
            do {
                let text = try await offMain { try work(engine) }
                if selection == folder { withAnimation { show(text) } }
            } catch {
                if selection == folder { message = error.localizedDescription }
            }
            revising.remove(folder)
            reconcile()
        }
    }

    // MARK: Templates

    func loadTemplates() {
        do { templates = try engine.templates() } catch { message = error.localizedDescription }
    }

    func saveTemplate(_ template: Template, replacing: String?) throws {
        try engine.saveTemplate(replacing: replacing, template: template)
        loadTemplates()
    }

    func deleteTemplate(_ name: String) throws {
        try engine.deleteTemplate(name: name)
        loadTemplates()
    }

    // MARK: People

    /// Newest first.
    func meetings(with person: Person) -> [ArchivedMeeting] {
        known.values
            .filter { $0.people.contains { $0.isSame(as: person) } }
            .sorted { ($0.startedAt ?? 0) > ($1.startedAt ?? 0) }
    }

    func askAbout(_ person: Person) {
        select(Self.askID)
        ask.ask("What have I discussed with \(person.name), and is anything still open between us?")
    }

    // MARK: Tags

    /// Tags to offer while the owner types one into the search field.
    var tagSuggestions: [String] {
        guard let word = query.split(separator: " ").last, word.hasPrefix("#") else { return [] }
        let typed = word.dropFirst().lowercased()
        return Array(allTags.filter { $0.hasPrefix(typed) && $0 != typed }.prefix(8))
    }

    func addTag(_ tag: String) {
        guard let meeting else { return }
        setTags(meeting.tags + [tag], of: meeting.folder)
    }

    func removeTag(_ tag: String) {
        guard let meeting else { return }
        setTags(meeting.tags.filter { $0 != tag }, of: meeting.folder)
    }

    func suggestTags() {
        guard let folder = selection, !isSuggestingTags, checkConnection() else { return }
        isSuggestingTags = true
        Task { [engine] in
            do {
                let (tags, all) = try await offMain {
                    (try engine.suggestTags(folder: folder), try engine.search(query: ""))
                }
                let current = all.first { $0.folder == folder }?.tags ?? []
                setTags(current + tags, of: folder)
            } catch { message = error.localizedDescription }
            isSuggestingTags = false
        }
    }

    private func setTags(_ tags: [String], of folder: String) {
        do {
            let saved = try engine.setTags(folder: folder, tags: tags)
            if meeting?.folder == folder { meeting?.tags = saved }
            if let index = meetings.firstIndex(where: { $0.folder == folder }) {
                meetings[index].tags = saved
            }
            refresh()
        } catch { message = error.localizedDescription }
    }

    // MARK: Deleting

    func canDelete(_ folder: String) -> Bool { !revising.contains(folder) }

    func trash(_ meeting: ArchivedMeeting) {
        let folder = meeting.folder
        guard canDelete(folder) else { return }
        if folder == selection { saveNow() }
        var moved: [(from: URL, to: URL)] = []
        do {
            for path in try engine.folders(folder: folder) {
                var trashed: NSURL?
                let url = URL(filePath: path)
                try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
                if let trashed { moved.append((url, trashed as URL)) }
            }
        } catch {
            _ = Self.putBack(moved)
            message = error.localizedDescription
            return
        }
        removeFromList(folder)
        message = "“\(meeting.title)” is in the Trash."
        undoTrash = { [weak self] in
            guard let self else { return }
            if Self.putBack(moved) {
                message = nil
                query = ""
                refresh()
                select(folder)
            } else {
                message = "That meeting could not be put back. Look for it in the Trash."
            }
        }
    }

    func deletePermanently(_ meeting: ArchivedMeeting) {
        guard canDelete(meeting.folder) else { return }
        do {
            try engine.delete(folder: meeting.folder)
            removeFromList(meeting.folder)
            message = nil
        } catch { message = error.localizedDescription }
    }

    private static func putBack(_ moved: [(from: URL, to: URL)]) -> Bool {
        moved.allSatisfy { (try? FileManager.default.moveItem(at: $0.to, to: $0.from)) != nil }
    }

    /// Moves on to the next meeting, or the one before when the last was deleted.
    private func removeFromList(_ folder: String) {
        let index = meetings.firstIndex { $0.folder == folder }
        meetings.removeAll { $0.folder == folder }
        recent.removeAll { $0.folder == folder }
        if selection == folder {
            saving?.cancel()
            hasUnsavedText = false
            selection = nil
            meeting = nil
            if let index, !meetings.isEmpty {
                select(meetings[min(index, meetings.count - 1)].folder)
            }
        }
        refresh()
    }

    // MARK: Actions

    func showInFinder() {
        guard let selection else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folderURL.appending(path: selection)])
    }

    func copy() {
        let text = switch page {
        case .notes: notes
        case .jottings: jottings ?? ""
        case .transcript: transcript ?? ""
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
