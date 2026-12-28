import Foundation
import Testing

@testable import SiftKit

struct LiveNamesTests {
    @Test func reopeningTheTranscriptDoesNotAskAgainSooner() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")
        let names = LiveNames(engine: engine, recording: try engine.begin(app: nil)) { 0 }
        await names.ask(mic: [], call: [], turns: [])
        #expect(!names.isDueToAsk && names.current.nextAsk > .now + .seconds(60))
    }

    @Test func keepsOnlyChangesInWhoIsUnmuted() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sift-\(UUID().uuidString)")
        let engine = try Engine(dataDir: folder.path, ownerName: "Sean")
        let names = LiveNames(engine: engine, recording: try engine.begin(app: "Zoom")) { 0 }
        for (time, unmuted) in [(0.0, nil), (1, ["Priya"]), (2, ["Priya"]), (3, nil), (4, nil)] as [(Double, [String]?)] {
            names.note(unmuted, at: time)
        }
        #expect(names.current.presence.map(\.start) == [1, 3])
    }
}
