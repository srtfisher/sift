import SiftKit
import SwiftUI

struct AskView: View {
    let library: LibraryModel
    @State private var question = ""
    @FocusState private var isFocused: Bool

    private var ask: AskModel { library.ask }

    private static let ideas = [
        "What did I say I would do this week?",
        "What have we decided lately?",
        "Which questions are still open?",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ask your meetings").font(.brand(size: 28, .bold))
                    Text("\(library.provider.name) reads your past notes and transcripts to answer.")
                        .foregroundStyle(.secondary)
                }
                if ask.exchanges.isEmpty && ask.pending == nil { suggestions }
                // By index, a row could look for its exchange after the conversation was cleared.
                ForEach(Array(ask.exchanges.enumerated()), id: \.offset) { _, exchange in
                    ExchangeView(exchange: exchange, library: library)
                }
                if let pending = ask.pending {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(pending).font(.brand(.headline))
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Looking through your meetings…").foregroundStyle(.secondary)
                        }
                    }
                }
                if let problem = ask.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
        }
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .safeAreaInset(edge: .bottom) { field }
        .navigationTitle("Ask")
        .toolbar(removing: .title)
        .toolbar {
            ToolbarSpacer(.flexible)
            ToolbarItem {
                Button("New Conversation", systemImage: "square.and.pencil", action: ask.startOver)
                    .help("Start a new conversation")
                    .disabled(ask.exchanges.isEmpty && ask.pending == nil)
            }
        }
        .onAppear { isFocused = true }
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Self.ideas, id: \.self) { idea in
                Button { ask.ask(idea) } label: {
                    Text(idea).padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.quaternary.opacity(0.7), in: .capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            TextField("Ask about your meetings", text: $question)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onSubmit(send)
            if !question.isEmpty {
                Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .font(.title2).foregroundStyle(.sift)
                    .disabled(ask.pending != nil)
            }
        }
        .frame(height: 22)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: 620)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    private func send() {
        if ask.ask(question) { question = "" }
    }
}

private struct ExchangeView: View {
    let exchange: Exchange
    let library: LibraryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(exchange.question).font(.brand(.headline))
            VStack(alignment: .leading, spacing: 7) {
                ForEach(lines.indices, id: \.self) { index in
                    let line = lines[index]
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if line.isBullet { Text("•").foregroundStyle(.secondary) }
                        Text(line.text)
                    }
                    .padding(.top, line.startsParagraph ? 5 : 0)
                }
            }
            .font(.brand(size: 14))
            .lineSpacing(4)
            if !sources.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(sources, id: \.folder) { meeting in
                        Button { library.select(meeting.folder) } label: {
                            Label(meeting.title, systemImage: "doc.text")
                                .font(.brand(.caption1))
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(.quaternary.opacity(0.7), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .help(meeting.date?.formatted(date: .complete, time: .shortened) ?? "")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
            }
        }
    }

    private var sources: [ArchivedMeeting] {
        exchange.sources.compactMap { library.known[$0] }
    }

    private var lines: [AnswerLine] { AnswerLine.parse(exchange.answer) }
}

struct AnswerLine: Equatable {
    let text: AttributedString
    let isBullet: Bool
    let startsParagraph: Bool

    static func parse(_ markdown: String) -> [AnswerLine] {
        var lines: [AnswerLine] = []
        var afterBlank = false
        for raw in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                afterBlank = true
                continue
            }
            let marker = ["- [ ] ", "- [x] ", "- ", "* "].first { line.hasPrefix($0) }
            let content = String(line.dropFirst(marker?.count ?? 0))
            let options = AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace)
            lines.append(
                AnswerLine(
                    text: (try? AttributedString(markdown: content, options: options))
                        .map(withoutDisguisedLinks) ?? AttributedString(content),
                    isBullet: marker != nil, startsParagraph: afterBlank && !lines.isEmpty))
            afterBlank = false
        }
        return lines
    }

    /// What other people said or sent can steer an answer, so a link must show where it goes.
    private static func withoutDisguisedLinks(_ text: AttributedString) -> AttributedString {
        var safe = text
        for run in text.runs {
            guard let link = run.link else { continue }
            let isPlain = link.absoluteString == String(text[run.range].characters)
            if !isPlain || link.scheme != "https" { safe[run.range].link = nil }
        }
        return safe
    }
}
