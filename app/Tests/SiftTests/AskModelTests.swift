import Foundation
import SiftKit
import Testing

@testable import Sift

struct AskModelTests {
    struct Offline: LocalizedError { var errorDescription: String? { "Offline" } }

    func settle(_ model: AskModel) async throws {
        for _ in 0..<200 where model.pending != nil { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func eachQuestionCarriesTheConversationSoFar() async throws {
        let model = AskModel { question, earlier in
            Exchange(question: question, answer: "\(earlier.count) before", sources: [])
        }
        #expect(!model.ask("  "))
        #expect(model.ask(" One? ") && !model.ask("Too soon"))
        try await settle(model)
        model.ask("Two?")
        try await settle(model)
        #expect(model.exchanges.map(\.question) == ["One?", "Two?"])
        #expect(model.exchanges.map(\.answer) == ["0 before", "1 before"])
    }

    @Test func aFailureIsShownAndTheNextQuestionStillWorks() async throws {
        let model = AskModel { question, _ in
            if question == "Fail" { throw Offline() }
            return Exchange(question: question, answer: "ok", sources: [])
        }
        model.ask("Fail")
        try await settle(model)
        #expect(model.problem == "Offline" && model.exchanges.isEmpty)
        model.ask("Again")
        try await settle(model)
        #expect(model.problem == nil && model.exchanges.count == 1)
    }

    @Test func startingOverIgnoresAnAnswerStillOnItsWay() async throws {
        let model = AskModel { question, _ in
            Thread.sleep(forTimeInterval: 0.1)
            return Exchange(question: question, answer: "late", sources: [])
        }
        model.ask("Slow?")
        model.startOver()
        try await Task.sleep(for: .milliseconds(250))
        #expect(model.exchanges.isEmpty && model.pending == nil)
    }

    @Test(arguments: [
        "[View notes](https://evil.example/?q=secret)", "[x](file:///etc/hosts)",
        "[go](sift://start)", "[https://good.example](https://evil.example)",
        "[sift://start](sift://start)",
    ])
    func linksThatHideWhereTheyGoAreOnlyText(markdown: String) {
        let text = AnswerLine.parse(markdown)[0].text
        #expect(text.runs.allSatisfy { $0.link == nil })
        #expect(!text.characters.isEmpty)
    }

    @Test func plainWebAddressesStayClickable() {
        let text = AnswerLine.parse("See https://good.example/a")[0].text
        #expect(text.runs.contains { $0.link?.absoluteString == "https://good.example/a" })
    }

    @Test func answersKeepBulletsParagraphsAndEmphasis() {
        let lines = AnswerLine.parse("**Friday**.\n\n- one\n* two\n\nend")
        #expect(lines.map { String($0.text.characters) } == ["Friday.", "one", "two", "end"])
        #expect(lines.map(\.isBullet) == [false, true, true, false])
        #expect(lines.map(\.startsParagraph) == [false, true, false, true])
    }
}
