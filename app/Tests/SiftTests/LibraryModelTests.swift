import AppKit
import SiftKit
import Testing

@testable import Sift

struct LibraryModelTests {
    let data: URL
    let notes: URL
    let model: LibraryModel
    let engine: Engine

    init() throws {
        data = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        notes = data.appending(path: "Notes")
        for name in ["A", "B"] {
            let folder = notes.appending(path: name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try "---\nid: \"\(name)\"\ntitle: \"\(name)\"\n---\n\nnotes \(name)"
                .write(to: folder.appending(path: "Notes.md"), atomically: true, encoding: .utf8)
        }
        try "notes_dir = \"\(notes.path)\""
            .write(to: data.appending(path: "config.toml"), atomically: true, encoding: .utf8)
        engine = try Engine(dataDir: data.path, ownerName: "Sean")
        model = LibraryModel(engine: engine, dataFolder: data)
    }

    func onDisk(_ folder: String) -> String? {
        try? String(contentsOf: notes.appending(path: "\(folder)/Notes.md"), encoding: .utf8)
    }

    func loadList() async throws {
        model.refresh()
        for _ in 0..<200 where model.meetings.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.meetings.count == 2)
    }

    func finish(_ id: String) {
        model.finished(
            Recording(
                id: id, app: nil, title: id, startedAt: 0, stage: .noted, micPath: "", callPath: "",
                folder: id))
    }

    @Test func copyingShowsOnlyOnWhatWasCopied() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try await loadList()
        model.select("A")
        #expect(!model.hasCopied)
        model.copy(to: pasteboard)
        #expect(model.hasCopied)
        #expect(pasteboard.string(forType: .string) == model.notes)
        model.page = .transcript
        #expect(!model.hasCopied)
        model.page = .notes
        model.select("B")
        #expect(!model.hasCopied)
        model.select("A")
        for _ in 0..<400 where model.hasCopied { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!model.hasCopied)
    }

    @Test func renamingSomeoneShowsInTheOpenMeeting() async throws {
        try "---\nid: \"A\"\ntitle: \"A\"\nattendees: [\"mleeds@acme.com\"]\n---\n\nnotes"
            .write(to: notes.appending(path: "A/Notes.md"), atomically: true, encoding: .utf8)
        try await loadList()
        model.select("A")
        let person = try #require(model.meeting?.people.first)
        #expect(person.name == "Mleeds")
        model.rename(person, to: "Marc Leeds")
        for _ in 0..<200 where model.meeting?.people.first?.name != "Marc Leeds" {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.meeting?.people.first?.name == "Marc Leeds")
    }

    @Test func typingANameOffersThePersonAndFindsTheirMeetings() async throws {
        try "---\nid: \"A\"\ntitle: \"A\"\nattendees: [\"Priya Shah <priya@acme.com>\"]\n---\n\nnotes"
            .write(to: notes.appending(path: "A/Notes.md"), atomically: true, encoding: .utf8)
        try "---\nid: \"B\"\ntitle: \"B\"\n---\n\nPriya Shah was mentioned"
            .write(to: notes.appending(path: "B/Notes.md"), atomically: true, encoding: .utf8)
        try await loadList()
        for query in ["shah", "Priya Sh", "@pri", "budget @shah", "@"] {
            model.query = query
            #expect(model.peopleSuggestions.map(\.name) == ["Priya Shah"], "\(query)")
        }
        for query in ["", "p", "riya", "#priya", "@priya-shah"] {
            model.query = query
            #expect(model.peopleSuggestions.isEmpty, "\(query)")
        }
        model.showMeetings(with: try #require(model.allPeople.first))
        for _ in 0..<200 where model.meetings.count != 1 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.meetings.map(\.folder) == ["A"])
    }

    @Test func newNotesArriveOnceWhenTheyAreSeen() async throws {
        try await loadList()
        finish("A")
        model.select("A")
        #expect(!model.awaitsArrival)
        model.isInView = true
        model.page = .transcript
        #expect(!model.awaitsArrival)
        model.page = .notes
        #expect(model.awaitsArrival)
        model.beginArrival(animated: true)
        #expect(model.arriving == "A" && !model.awaitsArrival)
        model.select("B")
        #expect(!model.awaitsArrival)
    }

    @Test func reduceMotionUsesUpTheArrival() async throws {
        try await loadList()
        finish("A")
        model.isInView = true
        model.select("A")
        model.beginArrival(animated: false)
        #expect(model.arriving == nil && !model.awaitsArrival)
    }

    @Test(arguments: [(97, nil), (98, 100), (140, 142)])
    func theHundredthCallIsCelebratedOnce(more: Int, expected: Int?) async throws {
        for number in 0..<more {
            let folder = notes.appending(path: "Call \(number)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try "---\nid: \"\(number)\"\ntitle: \"\(number)\"\n---\n\nnotes"
                .write(to: folder.appending(path: "Notes.md"), atomically: true, encoding: .utf8)
        }
        let defaults = UserDefaults(suiteName: "sift-tests-\(UUID().uuidString)")!
        let model = LibraryModel(engine: engine, dataFolder: data, defaults: defaults)
        model.refresh()
        for _ in 0..<500 where model.known.count < more + 2 { try await Task.sleep(for: .milliseconds(10)) }
        model.isInView = true
        for (id, milestone) in [("A", expected), ("B", nil)] {
            model.finished(
                Recording(
                    id: id, app: nil, title: id, startedAt: 0, stage: .noted, micPath: "", callPath: "",
                    folder: id))
            model.select(id)
            model.beginArrival(animated: false)
            #expect(model.milestone == milestone)
            model.dismissMilestone()
        }
    }

    @Test func aLateEditFromAnotherMeetingIsIgnored() {
        model.select("A")
        model.select("B")
        model.edit("notes A changed", in: "A")
        model.saveNow()
        #expect(model.notes == "notes B")
        #expect(onDisk("B")?.hasSuffix("notes B") == true)
    }

    @Test func switchingMeetingsSavesFirst() {
        model.select("A")
        model.edit("edited", in: "A")
        model.select("B")
        #expect(onDisk("A")?.hasSuffix("---\n\nedited") == true)
        #expect(model.notes == "notes B")
    }

    @Test func typingSurvivesARenameInFinder() async throws {
        try await loadList()
        model.select("A")
        model.edit("edited", in: "A")
        try FileManager.default.moveItem(
            at: notes.appending(path: "A"), to: notes.appending(path: "Renamed"))
        model.saveNow()
        #expect(model.selection == "Renamed")
        #expect(onDisk("Renamed")?.hasSuffix("edited") == true)
    }

    @Test func textThatCannotBeSavedIsNotDroppedSilently() throws {
        model.select("A")
        model.edit("edited", in: "A")
        try FileManager.default.removeItem(at: notes.appending(path: "A"))
        model.select("B")
        #expect(model.selection == "A" && model.notes == "edited" && model.message != nil)
        model.select("B")
        #expect(model.selection == "B" && model.notes == "notes B")
    }

    @Test func theOpenMeetingFollowsAMovedFolder() throws {
        model.select("A")
        model.edit("edited", in: "A")
        #expect(model.saveNow())
        let new = notes.deletingLastPathComponent().appending(path: "Moved")
        try engine.changeNotesDir(path: new.path, moveMeetings: true)
        model.folderChanged()
        #expect(model.selection == "A" && model.notes == "edited")
        #expect(FileManager.default.fileExists(atPath: new.appending(path: "B/Notes.md").path))
    }

    @Test func leavingMeetingsBehindClearsTheSelection() throws {
        model.select("A")
        let new = notes.deletingLastPathComponent().appending(path: "Empty")
        try engine.changeNotesDir(path: new.path, moveMeetings: false)
        model.folderChanged()
        #expect(model.selection == nil && onDisk("A") != nil)
    }

    @Test func tagsAreSavedWithoutDisturbingUnsavedTyping() async throws {
        try await loadList()
        model.select("A")
        model.edit("edited", in: "A")
        model.addTag("#Q1 Hiring")
        model.addTag("q1-hiring")
        #expect(model.meeting?.tags == ["q1-hiring"])
        #expect(model.saveNow() && model.message == nil)
        #expect(onDisk("A") == "---\nid: \"A\"\ntitle: \"A\"\ntags: [q1-hiring]\n---\n\nedited")
        model.removeTag("q1-hiring")
        #expect(onDisk("A")?.contains("tags") == false)
    }

    @Test func typingAHashOffersTags() async throws {
        try await loadList()
        model.select("A")
        model.addTag("hiring")
        for _ in 0..<200 where model.allTags.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        model.query = "budget #hi"
        #expect(model.tagSuggestions == ["hiring"])
        model.query = "#hiring"
        #expect(model.tagSuggestions.isEmpty)
    }

    @Test func templatesCanBeRenamedAndDeleted() throws {
        model.loadTemplates()
        let original = try #require(model.templates.first)
        try model.saveTemplate(
            Template(name: "Board meeting", instructions: "Add a Votes section."),
            replacing: original.name)
        #expect(model.templates.contains { $0.name == "Board meeting" })
        #expect(!model.templates.contains { $0.name == original.name })
        let count = model.templates.count
        #expect(throws: (any Error).self) {
            try model.saveTemplate(
                Template(name: "Board meeting", instructions: "x"), replacing: nil)
        }
        try model.deleteTemplate("Board meeting")
        #expect(model.templates.count == count - 1)
    }

    @Test func claudeIsNotAskedWhileOffline() {
        model.select("A")
        model.isOnline = false
        model.revise("shorter")
        #expect(model.revising.isEmpty && model.message == LibraryModel.offlineMessage)
        model.message = nil
        model.suggestTags()
        #expect(!model.isSuggestingTags && model.message == LibraryModel.offlineMessage)
        #expect(!model.ask.ask("Anything?") && model.ask.problem == LibraryModel.offlineMessage)
        model.edit("still works", in: "A")
        #expect(model.saveNow())
    }

    @Test func askingForAChangeShowsTheNotesFirst() {
        model.select("A")
        model.page = .transcript
        model.requestChange()
        #expect(model.page == .notes && model.wantsChange)
    }

    /// Runs a shell script in place of `claude`.
    func fakeClaude(_ body: String) throws {
        let script = notes.deletingLastPathComponent().appending(path: "claude")
        try "#!/bin/sh\n\(body)\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: script.path)
        var preferences = engine.preferences()
        preferences.claudePath = script.path
        try engine.changePreferences(new: preferences)
    }

    @Test func claudeStoppingEarlyIsAnErrorAndNotACrash() throws {
        try String(repeating: "word ", count: 200_000).write(
            to: notes.appending(path: "A/Notes.md"), atomically: true, encoding: .utf8)
        try fakeClaude("exec 0<&-\nsleep 0.2\nexit 1")
        #expect(throws: (any Error).self) {
            try engine.revise(folder: "A", instruction: "shorter")
        }
    }

    @Test func suggestedTagsKeepOnesAddedMeanwhile() async throws {
        try await loadList()
        try fakeClaude(
            "cat > /dev/null; sleep 0.3; echo '{\"structured_output\":{\"tags\":[\"launch\"]}}'")
        model.select("A")
        model.query = "nothing matches this"
        for _ in 0..<200 where !model.meetings.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        model.suggestTags()
        model.addTag("hiring")
        for _ in 0..<500 where model.isSuggestingTags { try await Task.sleep(for: .milliseconds(10)) }
        #expect(onDisk("A")?.contains("tags: [hiring, launch]") == true)
    }

    @Test func trashingCanBeUndone() async throws {
        try await loadList()
        model.select("A")
        model.edit("edited", in: "A")
        model.trash(try #require(model.meeting))
        #expect(onDisk("A") == nil && model.selection == nil && model.message != nil)
        let undo = try #require(model.undoTrash)
        undo()
        #expect(onDisk("A")?.hasSuffix("edited") == true)
        #expect(model.selection == "A" && model.notes == "edited" && model.message == nil)
    }

    @Test func nothingOpensByItselfAfterTrashing() async throws {
        try await loadList()
        model.select("A")
        model.trash(try #require(model.meeting))
        model.refresh()
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.meetings.map(\.folder) == ["B"] && model.selection == nil)
        model.trashed.forEach(model.deleteFromTrash)
    }

    @Test func aTrashedMeetingCanBePutBackAfterReopeningSift() async throws {
        try await loadList()
        model.select("A")
        model.trash(try #require(model.meeting))
        let reopened = LibraryModel(engine: engine, dataFolder: data)
        reopened.refresh()
        let item = try #require(reopened.trashed.first)
        #expect(item.title == "A")
        reopened.putBack(item)
        #expect(onDisk("A")?.hasSuffix("notes A") == true)
        #expect(reopened.selection == "A" && reopened.trashed.isEmpty)
    }

    @Test func emptyingTheTrashElsewhereLeavesTheTrash() async throws {
        let bin = data.appending(path: "Trash")
        let log = TrashLog(file: data.appending(path: "trash.json"))
        for name in ["C", "D"] {
            let trashed = bin.appending(path: name)
            try FileManager.default.createDirectory(at: trashed, withIntermediateDirectories: true)
            try log.add(
                .init(
                    title: name, startedAt: nil, folder: name,
                    moves: [.init(from: notes.appending(path: name), to: trashed)]))
        }
        try await loadList()
        model.select(LibraryModel.trashID)
        try FileManager.default.removeItem(at: bin.appending(path: "C"))
        model.checkTrash()
        #expect(model.trashed.map(\.title) == ["D"] && model.selection == LibraryModel.trashID)
        try FileManager.default.removeItem(at: bin.appending(path: "D"))
        model.checkTrash()
        #expect(model.trashed.isEmpty && model.selection == nil)
        try await loadList()
        #expect(model.selection == nil)
        model.select(LibraryModel.trashID)
        model.checkTrash()
        #expect(model.selection == LibraryModel.trashID)
    }

    @Test func puttingBackNeverReplacesAnotherMeeting() async throws {
        try await loadList()
        model.select("A")
        model.trash(try #require(model.meeting))
        let folder = notes.appending(path: "A")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "newer".write(
            to: folder.appending(path: "Notes.md"), atomically: true, encoding: .utf8)
        let item = try #require(model.trashed.first)
        model.putBack(item)
        #expect(onDisk("A") == "newer" && model.trashed == [item] && model.message != nil)
        model.deleteFromTrash(item)
        #expect(model.trashed.isEmpty && !FileManager.default.fileExists(atPath: item.notes.path))
    }

    @Test func deletingForGoodLeavesNothingSelected() async throws {
        try await loadList()
        let doomed = try #require(model.meetings.first)
        let other = try #require(model.meetings.last)
        model.select(doomed.folder)
        model.deletePermanently(doomed)
        #expect(onDisk(doomed.folder) == nil && onDisk(other.folder) != nil)
        #expect(model.selection == nil && model.undoTrash == nil)
    }

    @Test func theConflictMessageOutlivesSwitchingMeetings() throws {
        model.select("A")
        model.edit("mine", in: "A")
        try "theirs".write(
            to: notes.appending(path: "A/Notes.md"), atomically: true, encoding: .utf8)
        model.select("B")
        #expect(model.selection == "B" && model.message?.contains("Sift copy") == true)
        #expect(onDisk("A") == "theirs")
    }
}
