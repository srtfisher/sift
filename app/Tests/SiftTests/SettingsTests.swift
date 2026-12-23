import Testing

@testable import Sift

struct SettingsTests {
    @Test func aValueSetByHandStaysAChoice() {
        #expect(NotesModel.choices(including: "opus") == ["opus", "sonnet", "haiku"])
        #expect(NotesModel.choices(including: "claude-opus-5-5").last == "claude-opus-5-5")
        #expect(AudioRetention.choices(including: 7) == [1, 7, 14, 30, 90])
        #expect(AudioRetention.choices(including: 10) == [1, 7, 10, 14, 30, 90])
    }
}
