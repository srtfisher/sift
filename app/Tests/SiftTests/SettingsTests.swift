import Foundation
import Testing

@testable import Sift

struct SettingsTests {
    @Test func aValueSetByHandStaysAChoice() {
        #expect(NotesModel.choices(including: "opus") == ["opus", "sonnet", "haiku"])
        #expect(NotesModel.choices(including: "claude-opus-5-5").last == "claude-opus-5-5")
        #expect(AudioRetention.choices(including: 7) == [1, 7, 14, 30, 90])
        #expect(AudioRetention.choices(including: 10) == [1, 7, 10, 14, 30, 90])
    }

    @Test func setupForClaudeWorksWhereverSiftIsInstalled() throws {
        let server = "/Users/al/Al's Apps/Sift.app/Contents/MacOS/sift-mcp"
        #expect(
            MeetingAccess.claudeCode.setup(server: server)
                == "claude mcp add --scope user sift -- '/Users/al/Al'\\''s Apps/Sift.app/Contents/MacOS/sift-mcp'"
        )
        let json = Data(MeetingAccess.claudeDesktop.setup(server: server).utf8)
        let config = try JSONDecoder().decode([String: [String: [String: String]]].self, from: json)
        #expect(config == ["mcpServers": ["sift": ["command": server]]])
    }
}
