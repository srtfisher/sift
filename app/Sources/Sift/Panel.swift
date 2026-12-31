import SiftKit
import SwiftUI

enum PanelContent: Equatable {
    case ask(app: String)
    /// Something other than Sift's own buttons wants to record.
    case askForLink
    /// Sift stopped partway through a recording that no call app was part of.
    case askToResume
    case recording
    case resumed
    case writing
    case ready(title: String)
    case nothingSaid
    case offline
    case folderChanged(String)
    case problem(String, action: String?)
    case crashed
}

struct PanelActions {
    var primary: () -> Void = {}
    var dismiss: () -> Void = {}
}

/// The small floating panel at the top right. It never takes focus from the call.
@Observable
final class PanelController {
    private(set) var content: PanelContent?
    private(set) var isPill = false
    @ObservationIgnored private var actions = PanelActions()
    /// The call this panel is about. It goes away when the call ends.
    @ObservationIgnored private var call: String?
    /// An offer to record that something else is briefly covering.
    @ObservationIgnored private var covered: (content: PanelContent, actions: PanelActions, call: String?)?
    @ObservationIgnored private var window: NSPanel?
    @ObservationIgnored private var timer: Task<Void, Never>?

    var isAsking: Bool { askingCall != nil }

    var askingCall: String? {
        if case .ask(let app) = content { return app }
        return covered?.call
    }

    func show(
        _ content: PanelContent, actions: PanelActions, call: String? = nil,
        for duration: Duration? = nil
    ) {
        timer?.cancel()
        if covered?.content == content { covered = nil }
        if let current = self.content, case .ask = current, current != content {
            covered = (current, self.actions, self.call)
        }
        self.actions = actions
        self.call = call
        let window = window ?? makeWindow()
        self.window = window
        place(window)
        window.orderFrontRegardless()
        withAnimation(Self.motion) {
            isPill = false
            self.content = content
        }
        NSAccessibility.post(
            element: window, notification: .announcementRequested,
            userInfo: [.announcement: content.announcement, .priority: NSAccessibilityPriorityLevel.high.rawValue])

        if let duration {
            after(duration) { $0.close() }
        } else if case .ask = content {
            after(.seconds(20)) { $0.shrink() }
        }
    }

    private func close() {
        timer?.cancel()
        if let covered {
            self.covered = nil
            actions = covered.actions
            call = covered.call
            withAnimation(Self.motion) {
                content = covered.content
                isPill = true
            }
            return
        }
        withAnimation(Self.motion) { content = nil }
        after(.seconds(0.6)) { $0.window?.orderOut(nil) }
    }

    func primary() {
        let action = actions.primary
        close()
        action()
    }

    func dismiss() {
        let action = actions.dismiss
        close()
        action()
    }

    /// Takes back anything shown about a call that is over or already being recorded.
    func withdraw(call: String?) {
        guard let call else { return }
        if covered?.call == call { covered = nil }
        if self.call == call { close() }
    }

    private func shrink() {
        withAnimation(Self.motion) { isPill = true }
    }

    private func after(_ delay: Duration, _ action: @escaping (PanelController) -> Void) {
        timer = Task { [weak self] in
            guard (try? await Task.sleep(for: delay)) != nil, let self else { return }
            action(self)
        }
    }

    private static var motion: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .easeOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.22)
    }

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 220),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = FirstClickHostingView(rootView: PanelView(panel: self).branded())
        return panel
    }

    private func place(_ window: NSWindow) {
        guard let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        window.setFrameTopLeftPoint(NSPoint(x: area.maxX - window.frame.width, y: area.maxY))
    }
}

final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension PanelContent {
    var title: String {
        switch self {
        case .ask(let app): "You're in a call on \(app)"
        case .askForLink: "Start taking notes?"
        case .askToResume: "Keep recording?"
        case .recording: "Sift is listening"
        case .resumed: "Sift is listening again"
        case .writing: "Writing your notes"
        case .ready(let title): title
        case .nothingSaid: "No notes this time"
        case .offline: "You're offline"
        case .folderChanged: "Notes folder changed"
        case .problem: "Sift needs a hand"
        case .crashed: "Sift quit unexpectedly"
        }
    }

    var detail: String {
        switch self {
        case .ask: "Want Sift to take notes?"
        case .askForLink: "A link or another app asked Sift to record."
        case .askToResume: "Sift stopped partway through a recording."
        case .resumed: "It stopped partway through your call, and is carrying on with the same recording."
        case .recording: "Your notes come after the call. Jot down anything you want in them."
        case .writing: "They'll be ready in a few minutes."
        case .ready: "Your notes are ready."
        case .nothingSaid: "Nobody said anything Sift could hear."
        case .offline: "The call is saved. Your notes will come when you're back online."
        case .folderChanged(let folder): "Sift now keeps your notes in \(folder)."
        case .problem(let message, _): message
        case .crashed: "You can report it to help get it fixed. You'll see the report before it's sent."
        }
    }

    var primaryLabel: String? {
        switch self {
        case .ask, .askForLink: "Start Sift"
        case .askToResume: "Keep Recording"
        case .recording, .resumed: "Open Notepad"
        case .ready: "Open Notes"
        case .problem(_, let action): action
        case .crashed: "Report…"
        default: nil
        }
    }

    var secondaryLabel: String? {
        switch self {
        case .ask, .askForLink: "Not Now"
        case .askToResume: "Write Notes"
        case .ready, .problem, .crashed: "Dismiss"
        default: nil
        }
    }

    var image: Image {
        switch self {
        case .ask, .askForLink, .askToResume, .ready: Image(nsImage: SiftMark.image(size: 24))
        case .recording, .resumed: Image(systemName: "waveform")
        case .writing: Image(systemName: "text.append")
        case .nothingSaid: Image(systemName: "moon.zzz")
        case .offline: Image(systemName: "wifi.slash")
        case .folderChanged: Image(systemName: "folder")
        case .problem, .crashed: Image(systemName: "exclamationmark.triangle")
        }
    }

    var announcement: String { "\(title). \(detail)" }
}

/// The system styles look disabled in the panel, and in any window while the call app is in front.
struct AlwaysActiveButtonStyle: ButtonStyle {
    let isPrimary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.brand(.callout, .medium))
            .foregroundStyle(isPrimary ? .white : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                isPrimary ? AnyShapeStyle(Color.siftFill) : AnyShapeStyle(.primary.opacity(0.1)),
                in: .capsule
            )
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct PanelView: View {
    let panel: PanelController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
            if let content = panel.content {
                Group {
                    if panel.isPill { pill } else { card(content) }
                }
                .transition(
                    reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(12)
    }

    private var pill: some View {
        HStack(spacing: 2) {
            Button(action: panel.primary) {
                Label {
                    Text("Start Sift")
                } icon: {
                    Image(nsImage: SiftMark.image(size: 16))
                }
                    .font(.brand(.callout, .medium))
                    .padding(.leading, 12)
                    .padding(.vertical, 8)
            }
            Button("Not Now", systemImage: "xmark", action: panel.dismiss)
                .labelStyle(.iconOnly)
                .font(.brand(.caption1, .semibold))
                .foregroundStyle(.secondary)
                .padding(10)
        }
        .buttonStyle(.plain)
        .contentShape(.capsule)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func card(_ content: PanelContent) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 8) {
                content.image
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.sift)
                    .symbolEffect(
                        .variableColor.iterative, isActive: [.recording, .resumed].contains(content) && !reduceMotion)
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)
                if case .ready = content, !reduceMotion { SettlingDots() }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(content.title).font(.brand(.headline)).lineLimit(2)
                Text(content.detail)
                    .font(.brand(.callout))
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                if content.primaryLabel != nil || content.secondaryLabel != nil {
                    HStack(spacing: 8) {
                        if let label = content.primaryLabel {
                            Button(label, action: panel.primary)
                                .buttonStyle(AlwaysActiveButtonStyle(isPrimary: true))
                        }
                        if let label = content.secondaryLabel {
                            Button(label, action: panel.dismiss)
                                .buttonStyle(AlwaysActiveButtonStyle(isPrimary: false))
                        }
                    }
                    .padding(.top, 10)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: 330)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}
