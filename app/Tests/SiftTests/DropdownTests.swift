import AppKit
import SwiftUI
import Testing

@testable import Sift

@Suite(.serialized)
struct DropdownTests {
    final class Trigger { var press: () -> Void = {} }

    struct Host: View {
        let state: Trigger
        @State private var isOpen = false
        var body: some View {
            Text("Open").dropdown(isPresented: $isOpen) {
                Text("Card").frame(width: 120, height: 60)
            }
            .onAppear { state.press = { isOpen.toggle() } }
            .frame(width: 300, height: 200)
        }
    }

    func settle(until done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func opensClosesAndOpensAgain() async throws {
        let state = Trigger()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Host(state: state))
        window.orderBack(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        defer { window.close() }
        var card: NSWindow? { window.childWindows?.first }

        for _ in 0..<2 {
            state.press()
            try await settle { card != nil }
            #expect(card?.frame.size == NSSize(width: 120, height: 60))
            state.press()
            try await settle { card == nil }
            #expect(card == nil)
        }
    }
}
