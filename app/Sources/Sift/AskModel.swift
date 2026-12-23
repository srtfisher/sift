import SiftKit
import SwiftUI

/// A conversation about past meetings. It lasts until Sift quits or the owner starts another.
@Observable
final class AskModel {
    private(set) var exchanges: [Exchange] = []
    /// The question Claude is working on.
    private(set) var pending: String?
    private(set) var problem: String?

    @ObservationIgnored private let answer: @Sendable (String, [Exchange]) throws -> Exchange
    @ObservationIgnored private var conversation = 0
    @ObservationIgnored var isOnline = true

    init(answer: @escaping @Sendable (String, [Exchange]) throws -> Exchange) {
        self.answer = answer
    }

    /// Returns whether the question was taken.
    @discardableResult
    func ask(_ text: String) -> Bool {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, pending == nil else { return false }
        guard isOnline else {
            problem = LibraryModel.offlineMessage
            return false
        }
        pending = question
        problem = nil
        let conversation = conversation
        Task { [answer, exchanges] in
            let result: Result<Exchange, any Error>
            do {
                result = .success(try await offMain { try answer(question, exchanges) })
            } catch { result = .failure(error) }
            guard conversation == self.conversation else { return }
            pending = nil
            switch result {
            case .success(let exchange): self.exchanges.append(exchange)
            case .failure(let error): problem = error.localizedDescription
            }
        }
        return true
    }

    func startOver() {
        conversation += 1
        exchanges = []
        pending = nil
        problem = nil
    }
}
