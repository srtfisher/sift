import Foundation
import SiftKit
import Testing

@testable import Sift

struct LiveModelTests {
    let engine: Engine
    let library: LibraryModel
    let live: LiveModel

    init() throws {
        let data = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        let folder = data.appending(path: "Notes/A")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "notes A".write(
            to: folder.appending(path: "Notes.md"), atomically: true, encoding: .utf8)
        try "notes_dir = \"\(data.path)/Notes\""
            .write(to: data.appending(path: "config.toml"), atomically: true, encoding: .utf8)
        engine = try Engine(dataDir: data.path, ownerName: "Sean")
        library = LibraryModel(engine: engine, dataFolder: data)
        live = LiveModel(engine: engine, recording: try engine.begin(app: "Zoom"))
        library.beginLive(live)
    }

    func line(_ text: String, at start: Double) -> LiveLine {
        LiveLine(speaker: "Them", isOwner: false, start: start, text: text)
    }

    @Test func typingIsSavedWhenTheCallEnds() throws {
        live.edit("- pricing")
        library.endLive(discarded: false)
        #expect(library.live == nil)
        #expect(try engine.jottings(id: live.recording.id) == "- pricing")
    }

    @Test func theViewWaitsForTheNotesThenOpensThem() {
        library.select(LibraryModel.liveID)
        library.endLive(discarded: false)
        #expect(library.selection == LibraryModel.waitingID(live.recording))
        var done = live.recording
        done.folder = "A"
        library.finished(done)
        #expect(library.selection == "A" && library.notes == "notes A")
    }

    @Test func finishedNotesDoNotInterruptAnotherMeeting() {
        library.select(LibraryModel.liveID)
        library.endLive(discarded: false)
        library.select("A")
        var done = live.recording
        done.folder = "Other"
        library.finished(done)
        #expect(library.selection == "A")
    }

    @Test func deletingAnUnfinishedCallLeavesItsPlaceholder() {
        library.select(LibraryModel.liveID)
        library.endLive(discarded: false)
        library.gaveUp(on: live.recording)
        #expect(library.selection != LibraryModel.waitingID(live.recording))
    }

    @Test func aWaitingCallCanBePickedAndOpensItsOwnNotes() throws {
        library.endLive(discarded: false)
        library.select("A")
        library.select(LibraryModel.waitingID(live.recording))
        #expect(library.selection == LibraryModel.waitingID(live.recording))
        #expect(library.meeting == nil && library.message == nil)
        var other = try engine.begin(app: "Meet")
        other.folder = "Other"
        library.finished(other)
        #expect(library.selection == LibraryModel.waitingID(live.recording))
        var done = live.recording
        done.folder = "A"
        library.finished(done)
        #expect(library.selection == "A" && library.notes == "notes A")
    }

    @Test func tryingItOutOpensTheRecording() throws {
        library.endLive(discarded: true)
        library.startRecording = {}
        library.tryRecording()
        library.beginLive(live)
        #expect(library.selection == LibraryModel.liveID)
        library.endLive(discarded: true)
        library.select("A")
        library.beginLive(live)
        #expect(library.selection == "A")
    }

    @Test func discardingLeavesTheLiveView() {
        library.select(LibraryModel.liveID)
        library.endLive(discarded: true)
        #expect(library.selection != LibraryModel.liveID)
    }

    @Test func reopeningTheTranscriptKeepsTextUntilItCatchesUp() {
        live.show([line("early", at: 0), line("late", at: 60)])
        live.show([line("early", at: 0)])
        #expect(live.lines.count == 2)
        live.show([line("early", at: 0), line("late", at: 60), line("new", at: 70)])
        #expect(live.lines.count == 3)
    }
}
