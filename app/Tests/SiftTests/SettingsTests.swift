import Foundation
import SiftKit
import Testing

@testable import Sift

struct SettingsTests {
    @Test func appearanceFollowsTheSystemUnlessChosen() {
        #expect(Appearance(stored: nil) == .system && Appearance(stored: "sepia") == .system)
        #expect(Appearance.system.nsAppearance == nil)
        #expect(Appearance(stored: "light").nsAppearance?.name == .aqua)
        #expect(Appearance(stored: "dark").nsAppearance?.name == .darkAqua)
    }

    @Test func aValueSetByHandStaysAChoice() {
        #expect(NotesModel.choices(for: .claude, including: "opus") == ["opus", "sonnet", "haiku"])
        #expect(
            NotesModel.choices(for: .claude, including: "claude-opus-5-5").last == "claude-opus-5-5")
        #expect(NotesModel.choices(for: .openAi, including: "").first == "")
        #expect(NotesModel.choices(for: .openAi, including: "gpt-x").last == "gpt-x")
        #expect(AudioRetention.choices(including: 7) == [1, 7, 14, 30, 90])
        #expect(AudioRetention.choices(including: 10) == [1, 7, 10, 14, 30, 90])
    }

    @Test func versionTellsAReleaseFromABuildOfMain() {
        var info = ["CFBundleShortVersionString": "0.2.0", "CFBundleVersion": "57"]
        #expect(AppVersion.label(info) == "0.2.0 (57)")
        info["SiftCommit"] = "0be52f8"
        #expect(AppVersion.label(info) == "Unreleased build 57 (0be52f8)")
    }

    @Test func setupForAnAppWorksWhereverSiftIsInstalled() throws {
        let server = "/Users/al/Al's Apps/Sift.app/Contents/MacOS/sift-mcp"
        #expect(
            ConnectedApp.claudeCode.setup(server: server)
                == "claude mcp add --scope user sift -- '/Users/al/Al'\\''s Apps/Sift.app/Contents/MacOS/sift-mcp'"
        )
        #expect(
            ConnectedApp.chatGpt.setup(server: server)
                == "codex mcp add sift -- '/Users/al/Al'\\''s Apps/Sift.app/Contents/MacOS/sift-mcp'"
        )
        let json = Data(ConnectedApp.claudeDesktop.setup(server: server).utf8)
        let config = try JSONDecoder().decode([String: [String: [String: String]]].self, from: json)
        #expect(config == ["mcpServers": ["sift": ["command": server]]])
    }
}
