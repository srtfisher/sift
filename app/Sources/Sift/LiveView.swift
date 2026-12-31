import SiftKit
import SwiftUI

/// A notepad beside the live transcript.
struct LiveView: View {
    let live: LiveModel
    let stop: () -> Void
    @AppStorage("showsLiveTranscript") private var showsTranscript = true

    var body: some View {
        MarkdownEditor(
            text: live.jottings, isEditable: true, header: header, takesFocus: true
        ) { live.edit($0) }
        .id(live.recording.id)
        .safeAreaInset(edge: .bottom) { controls }
        .inspector(isPresented: $showsTranscript) {
            LiveTranscriptView(live: live)
                .inspectorColumnWidth(min: 240, ideal: 300, max: 460)
        }
        .navigationTitle(live.recording.displayTitle)
        .toolbar(removing: .title)
        .toolbar {
            ToolbarSpacer(.flexible)
            ToolbarItem {
                Button(
                    showsTranscript ? "Hide Transcript" : "Show Transcript",
                    systemImage: "sidebar.right"
                ) { showsTranscript.toggle() }
                .help(showsTranscript ? "Hide the live transcript" : "Show the live transcript")
            }
        }
    }

    private var header: MarkdownEditor.Header {
        .init(
            title: live.recording.displayTitle,
            subtitle: live.savingProblem
                ?? "Jot down what matters. Sift builds the notes around it and fills in the rest.")
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Image(systemName: "record.circle.fill").foregroundStyle(.red).accessibilityHidden(true)
            Text(live.recording.date, style: .timer)
                .monospacedDigit()
                .accessibilityLabel("Recording time")
            Spacer()
            Button("Stop and Write Notes", action: stop)
                .buttonStyle(AlwaysActiveButtonStyle(isPrimary: true))
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: 420)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }
}

/// Keeps the newest line in view until the reader scrolls up, and again once they return to the end.
struct ScrollPin: Equatable {
    struct Place: Equatable {
        var offset: CGFloat
        var visible: CGFloat
        var content: CGFloat
        var isAtEnd: Bool { offset + visible >= content - 20 }
    }

    private(set) var isPinned = true

    /// Returns whether to scroll back to the end.
    mutating func move(from old: Place, to new: Place) -> Bool {
        if new.isAtEnd {
            isPinned = true
        } else if new.offset < old.offset - 1, new.content >= old.content {
            isPinned = false
        }
        return isPinned && !new.isAtEnd
    }
}

private struct LiveTranscriptView: View {
    let live: LiveModel
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var pin = ScrollPin()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                // Looking lines up by index crashes when one goes away while its row is redrawn.
                ForEach(Array(live.lines.enumerated()), id: \.offset) { _, line in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.isOwner ? "You" : line.speaker)
                            .font(.brand(.caption1, .semibold))
                            .foregroundStyle(line.isOwner ? AnyShapeStyle(.sift) : AnyShapeStyle(.secondary))
                        Text(line.text).font(.brand(.callout)).lineSpacing(3)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollPosition($position)
        .onScrollGeometryChange(for: ScrollPin.Place.self) {
            .init(
                offset: $0.visibleRect.minY, visible: $0.visibleRect.height,
                content: $0.contentSize.height)
        } action: { old, new in
            if pin.move(from: old, to: new) { position.scrollTo(edge: .bottom) }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if live.recording.app == "Zoom" { ZoomAccessOffer() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if live.hasTranscriptProblem && !live.lines.isEmpty {
                Label(
                    "The live transcript stopped. Your recording isn't affected.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.brand(.caption1))
                .foregroundStyle(.secondary)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.bar)
            }
        }
        .overlay {
            if live.hasTranscriptProblem && live.lines.isEmpty {
                ContentUnavailableView(
                    "No live transcript", systemImage: "text.bubble",
                    description: Text("Your recording isn't affected. The full transcript comes after the call."))
            } else if live.lines.isEmpty {
                ContentUnavailableView(
                    "Listening", systemImage: "waveform",
                    description: Text("Words appear here as people talk."))
            }
        }
        .task(id: live.recording.id) { await live.followTranscript() }
    }
}

/// Holds the place of a call's notes from the moment it ends until they are ready.
struct WritingView: View {
    @Bindable var model: LibraryModel

    var body: some View {
        if model.isWriting {
            ContentUnavailableView {
                ProgressView().controlSize(.large).padding(.bottom, 6)
                Text("Writing your notes")
            } description: {
                Text("They'll open here in a few minutes.")
            }
        } else if !model.isOnline {
            ContentUnavailableView(
                "You're offline", systemImage: "wifi.slash",
                description: Text("The call is saved. Your notes will open here when you're back online."))
        } else {
            ContentUnavailableView {
                Label("Your notes aren't done", systemImage: "exclamationmark.triangle")
            } description: {
                Text("The recording is safe, and Sift will keep trying every few minutes.")
            } actions: {
                Button("Try Again", action: model.retry)
            }
        }
    }
}
