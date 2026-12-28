import SwiftUI

extension View {
    /// Shows a card below this view until the owner clicks elsewhere, scrolls or presses Escape.
    func dropdown(isPresented: Binding<Bool>, @ViewBuilder card: () -> some View) -> some View {
        background(DropdownAnchor(isPresented: isPresented, card: AnyView(card())))
    }
}

private struct DropdownAnchor: NSViewRepresentable {
    @Binding var isPresented: Bool
    let card: AnyView

    func makeCoordinator() -> DropdownPresenter { DropdownPresenter() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.anchor = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.dismiss = { self.isPresented = false }
        // Read here, because SwiftUI only tracks what is read before this function returns.
        let isPresented = isPresented
        // The anchor has no window yet while it is first being built.
        DispatchQueue.main.async { [coordinator = context.coordinator] in
            isPresented ? coordinator.show(card) : coordinator.close()
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: DropdownPresenter) {
        coordinator.close()
    }
}

/// Borderless panels refuse the keyboard, and cards can have text fields.
private final class CardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class DropdownPresenter {
    weak var anchor: NSView?
    var dismiss: () -> Void = {}
    private var panel: NSPanel?
    private var hosting: FirstClickHostingView<AnyView>?
    private var monitor: Any?
    private var observer: NSObjectProtocol?

    func show(_ card: AnyView) {
        let view = AnyView(
            card.onGeometryChange(for: CGSize.self, of: \.size) { [weak self] in self?.place($0) })
        if let hosting {
            hosting.rootView = view
            return
        }
        guard let window = anchor?.window else { return }
        let hosting = FirstClickHostingView(rootView: view)
        let panel = CardPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.appearance = window.effectiveAppearance
        panel.contentView = hosting
        self.hosting = hosting
        self.panel = panel
        place(hosting.fittingSize)
        window.addChildWindow(panel, ordered: .above)
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
        ) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? true } ? event : nil
        }
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.dismiss() } }
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let panel {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        (monitor, observer, panel, hosting) = (nil, nil, nil, nil)
    }

    private func place(_ size: CGSize) {
        guard let anchor, let window = anchor.window, let panel else { return }
        let origin = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let screen = window.screen?.visibleFrame ?? origin
        let x = min(origin.minX, screen.maxX - size.width - 8)
        let y = max(origin.minY - 6 - size.height, screen.minY + 8)
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
        panel.invalidateShadow()
    }

    /// Returns whether the event should carry on to whatever it was meant for.
    private func handle(_ event: NSEvent) -> Bool {
        if event.type == .keyDown {
            guard event.keyCode == 53 else { return true }
            dismiss()
            return false
        }
        guard event.window !== panel else { return true }
        dismiss()
        guard event.type == .leftMouseDown, let anchor, event.window === anchor.window else {
            return true
        }
        // Otherwise the button that opened the card would open it again.
        return !anchor.bounds.contains(anchor.convert(event.locationInWindow, from: nil))
    }
}
