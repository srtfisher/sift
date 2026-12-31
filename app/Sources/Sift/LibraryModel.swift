import SiftKit
import SwiftUI

@Observable
final class LibraryModel {
    enum Page { case notes, jottings, transcript }

    /// Selects the call being recorded. No folder can have this name.
    static let liveID = "/live"
    static let askID = "/ask"
    static let trashID = "/trash"
    /// Selects a call whose notes aren't written yet.
    static func waitingID(_ recording: Recording) -> String { "/waiting/\(recording.id)" }
    static let offlineMessage = "You're offline. Try again when you're connected."

    private(set) var meetings: [ArchivedMeeting] = []
    private(set) var recent: [ArchivedMeeting] = []
    private(set) var trashed: [TrashedMeeting] = []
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
    /// Everyone in any meeting, whoever is in the most first.
    private(set) var allPeople: [Person] = []
    /// Meetings whose new notes the owner hasn't opened yet, by id.
    private var unopened: Set<String> = []
    /// The meeting whose new notes are being shown off right now, by id.
    private(set) var arriving: String?
    /// How many calls there are, while the owner is being told they reached a hundred.
    private(set) var milestone: Int?
    /// Whether any of the library window can be seen.
    var isInView = false
    var query = "" { didSet { if query != oldValue { list() } } }

    private(set) var selection: String?
    private(set) var meeting: ArchivedMeeting?
    private(set) var notes = ""
    private(set) var transcript: String?
    private(set) var transcriptLines: [TranscriptLine] = []
    private(set) var jottings: String?
    /// How long the selected call was.
    private(set) var minutes: Int?
    private(set) var canUndoRevision = false
    private(set) var revising: Set<String> = []
    var page = Page.notes
    private var copied: (folder: String?, page: Page)?
    @ObservationIgnored private var copiedReset: Task<Void, Never>?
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
    @ObservationIgnored private let trashLog: TrashLog
    @ObservationIgnored private let defaults: UserDefaults
    /// Nothing opens by itself after a deletion, until the owner picks something.
    @ObservationIgnored private var staysUnselected = false
    @ObservationIgnored private var revision = ""
    @ObservationIgnored private var hasUnsavedText = false
    @ObservationIgnored private var hasWarnedAboutLosingText = false
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var isListing = false
    @ObservationIgnored private var needsListing = false
    @ObservationIgnored private var watcher: FolderWatcher?
    /// Called when the notes folder changed, and just before a meeting is trashed or deleted.
    @ObservationIgnored var notesChanged: () -> Void = {}
    @ObservationIgnored var willDelete: (String) -> Void = { _ in }

    init(engine: Engine, dataFolder: URL, defaults: UserDefaults = .standard) {
        self.engine = engine
        self.defaults = defaults
        trashLog = TrashLog(file: dataFolder.appending(path: "trash.json"))
        ask = AskModel { try engine.ask(question: $0, conversation: $1) }
    }

    var folderURL: URL { URL(filePath: engine.notesDir()) }

    // MARK: List

    func refresh() {
        watchFolder()
        checkTrash()
        list()
    }

    /// Leaves the Trash when its last meeting goes. Someone can still open it empty from the menu.
    func checkTrash() {
        let latest = trashLog.load()
        guard trashed != latest else { return }
        trashed = latest
        if latest.isEmpty && selection == Self.trashID {
            selection = nil
            staysUnselected = true
        }
    }

    /// Reads the notes folder one pass at a time. Changes that come during a pass share the next.
    private func list() {
        needsListing = true
        guard !isListing else { return }
        isListing = true
        Task { [engine] in
            while needsListing {
                needsListing = false
                let query = query
                do {
                    let found = try await offMain { try engine.browse(query: query) }
                    if needsListing { continue }
                    show(found, for: query)
                } catch { message = error.localizedDescription }
                hasLoaded = true
            }
            isListing = false
        }
    }

    private func show(_ listing: Listing, for query: String) {
        let found = listing.meetings
        if meetings != found { meetings = found }
        if allTags != listing.tags { allTags = listing.tags }
        if query.isEmpty {
            recent = Array(found.prefix(5))
            known = Dictionary(found.map { ($0.folder, $0) }) { first, _ in first }
            allPeople = Self.people(in: found)
        }
        if let current = found.first(where: { $0.folder == selection }), current != meeting {
            meeting = current
        }
        if selection == nil, !staysUnselected, let first = found.first, query.isEmpty {
            select(first.folder)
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
        notesChanged()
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
        if previous?.hasPrefix("/") == true {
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
        live?.end()
        if selection == Self.liveID, let live {
            if discarded { leave(for: nil) } else { selection = Self.waitingID(live.recording) }
        }
        live = nil
    }

    /// Opens finished notes in place of the call they came from, if that is still on screen.
    func finished(_ recording: Recording) {
        if recording.folder != nil { unopened.insert(recording.id) }
        if selection == Self.waitingID(recording) { leave(for: recording.folder) }
    }

    var awaitsArrival: Bool {
        isInView && page == .notes && meeting?.id.map(unopened.contains) == true
    }

    func beginArrival(animated: Bool) {
        guard awaitsArrival, let id = meeting?.id else { return }
        unopened.remove(id)
        guard animated else { return celebrateHundredthCall() }
        arriving = id
        Task {
            try? await Task.sleep(for: .seconds(ArrivalPath.duration + 0.4))
            if arriving == id { arriving = nil }
            celebrateHundredthCall()
        }
    }

    private func celebrateHundredthCall() {
        let key = "hasCelebratedHundredthCall"
        guard known.count >= 100, !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        milestone = known.count
    }

    func dismissMilestone() { milestone = nil }

    func gaveUp(on recording: Recording) {
        if selection == Self.waitingID(recording) { leave(for: nil) }
    }

    private func leave(for folder: String?) {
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
        staysUnselected = false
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
        if transcript != text.transcript {
            transcript = text.transcript
            transcriptLines = SiftCore.transcriptLines(transcript: transcript ?? "")
        }
        jottings = text.jottings
        minutes = text.minutes.map(Int.init)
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

    var ownerName: String { engine.ownerName() }

    /// People to offer while the owner types a name into the search field, with or without an `@`.
    var peopleSuggestions: [Person] {
        let last = query.split(separator: " ").last.map(String.init) ?? ""
        let typed = last.hasPrefix("@") ? last : query
        let term = personHandle(name: typed)
        guard typed.hasPrefix("@") || (term.count > 1 && !typed.contains("#")) else { return [] }
        return Array(
            allPeople.filter {
                let handle = personHandle(name: $0.name)
                return ![$0.searchTerm, "@\(handle)"].contains(typed) && "-\(handle)".contains("-\(term)")
            }.prefix(8))
    }

    private static func people(in meetings: [ArchivedMeeting]) -> [Person] {
        let all = Dictionary(grouping: meetings.flatMap(\.people), by: \.key).values
        return all.sorted { ($1.count, $0[0].name) < ($0.count, $1[0].name) }.map { $0[0] }
    }

    func showMeetings(with person: Person) {
        query = person.searchTerm
    }

    /// Newest first.
    func meetings(with person: Person) -> [ArchivedMeeting] {
        known.values
            .filter { $0.people.contains { $0.isSame(as: person) } }
            .sorted { ($0.startedAt ?? 0) > ($1.startedAt ?? 0) }
    }

    /// Fills in people the calendar only gave an address for. Tried again at the next launch.
    func findNames() {
        Task { [engine] in
            if (try? await offMain { try engine.findNames() }) == true { refresh() }
        }
    }

    /// Uses this name for the person in every meeting. An empty name goes back to the original.
    func rename(_ person: Person, to name: String) {
        guard let email = person.email else { return }
        do {
            try engine.renamePerson(email: email, name: name)
            refresh()
        } catch { message = error.localizedDescription }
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
        willDelete(folder)
        var moves: [TrashedMeeting.Move] = []
        let item: TrashedMeeting
        do {
            for path in try engine.folders(folder: folder) {
                var trashed: NSURL?
                let url = URL(filePath: path)
                try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
                if let trashed { moves.append(.init(from: url, to: trashed as URL)) }
            }
            item = TrashedMeeting(
                title: meeting.title, startedAt: meeting.startedAt, folder: folder, moves: moves)
            try trashLog.add(item)
        } catch {
            for move in moves { try? FileManager.default.moveItem(at: move.to, to: move.from) }
            message = error.localizedDescription
            return
        }
        removeFromList(folder)
        notesChanged()
        message = "“\(meeting.title)” is in the Trash."
        undoTrash = { [weak self] in self?.putBack(item) }
    }

    /// Returns a meeting to the notes folder, wherever that is now, and opens it.
    func putBack(_ item: TrashedMeeting) {
        do {
            try item.putBack(at: folderURL.appending(path: item.folder))
        } catch {
            message = "That meeting could not be put back. \(error.localizedDescription)"
            checkTrash()
            return
        }
        message = nil
        query = ""
        refresh()
        select(item.folder)
    }

    func deleteFromTrash(_ item: TrashedMeeting) {
        do { try item.deletePermanently() } catch { message = error.localizedDescription }
        checkTrash()
    }

    func deletePermanently(_ meeting: ArchivedMeeting) {
        guard canDelete(meeting.folder) else { return }
        willDelete(meeting.folder)
        do {
            try engine.delete(folder: meeting.folder)
            removeFromList(meeting.folder)
            notesChanged()
            message = nil
        } catch { message = error.localizedDescription }
    }

    private func removeFromList(_ folder: String) {
        meetings.removeAll { $0.folder == folder }
        recent.removeAll { $0.folder == folder }
        if selection == folder {
            saving?.cancel()
            hasUnsavedText = false
            selection = nil
            meeting = nil
            staysUnselected = true
        }
        refresh()
    }

    // MARK: Actions

    func showInFinder() {
        guard let selection else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folderURL.appending(path: selection)])
    }

    var hasCopied: Bool {
        copied != nil && copied?.folder == selection && copied?.page == page
    }

    func copy(to pasteboard: NSPasteboard = .general) {
        let text = switch page {
        case .notes: notes
        case .jottings: jottings ?? ""
        case .transcript: transcript ?? ""
        }
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else { return }
        copied = (selection, page)
        copiedReset?.cancel()
        copiedReset = Task {
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            copied = nil
        }
    }
}
