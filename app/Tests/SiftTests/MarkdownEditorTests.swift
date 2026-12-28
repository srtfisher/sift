import AppKit
import Testing

@testable import Sift

@Suite(.serialized)
struct MarkdownEditorTests {
    let coordinator = MarkdownEditor.Coordinator()
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled],
        backing: .buffered, defer: true)

    func editor(_ text: String, cursorAfter found: String) -> MarkdownTextView {
        window.isReleasedWhenClosed = false
        let view = MarkdownTextView(usingTextLayoutManager: false)
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        view.delegate = coordinator
        window.contentView?.addSubview(view)
        view.string = text
        view.restyle()
        let range = (text as NSString).range(of: found)
        view.setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
        return view
    }

    func type(_ text: String, in view: MarkdownTextView) {
        for character in text {
            view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    @Test(arguments: ["XYZ", "é🎉👩‍👩‍👧 ok"])
    func typingAboveAListItemStaysOnItsLine(text: String) {
        let view = editor("- one\n- two", cursorAfter: "one")
        type(text, in: view)
        #expect(view.string == "- one\(text)\n- two")
    }

    @Test func returnContinuesATaskList() {
        let view = editor("- [x] one\n- [ ] two", cursorAfter: "one")
        view.insertNewline(nil)
        type("new", in: view)
        #expect(view.string == "- [x] one\n- [ ] new\n- [ ] two")
    }

    @Test func returnAboveATaskStartsAPlainLine() {
        let view = editor("intro\n- [ ] two", cursorAfter: "intro")
        view.insertNewline(nil)
        type("new", in: view)
        #expect(view.string == "intro\nnew\n- [ ] two")
    }

    @Test func returnOnAnEmptyItemEndsTheList() {
        let view = editor("- one\n- ", cursorAfter: "one\n- ")
        view.insertNewline(nil)
        #expect(view.string == "- one\n")
    }

    @Test func deletingAtTheStartRemovesTheWholeMarker() {
        for delete in [#selector(NSTextView.deleteBackward), #selector(NSTextView.deleteWordBackward)] {
            let view = editor("- [ ] one\n- [ ] two", cursorAfter: "one\n- [ ] ")
            view.doCommand(by: delete)
            #expect(view.string == "- [ ] one\ntwo")
        }
    }

    @Test func aSelectionTakesInWholeMarkers() {
        let view = editor("- [ ] one\n- [ ] two", cursorAfter: "one\n- [ ] ")
        view.moveLeftAndModifySelection(nil)
        view.deleteBackward(nil)
        #expect(view.string == "- [ ] one\ntwo")
    }

    @Test func theCursorSkipsHiddenMarkers() {
        let view = editor("# Title\ntext", cursorAfter: "text")
        view.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(view.selectedRange().location == 2)
        view.setSelectedRange(NSRange(location: 8, length: 0))
        view.moveLeft(nil)
        #expect(view.selectedRange().location == 7)
    }

    @Test func checkboxesShowAPointingHand() throws {
        let view = editor("- [ ] one\n- plain", cursorAfter: "one")
        view.layoutSubtreeIfNeeded()
        func cursor(x: CGFloat, line: Int) throws -> NSCursor {
            let y = view.textContainerOrigin.y + 9 + CGFloat(line) * 25
            let event = try #require(
                NSEvent.mouseEvent(
                    with: .mouseMoved, location: view.convert(NSPoint(x: x, y: y), to: nil),
                    modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 0, pressure: 0))
            NSCursor.arrow.set()
            view.mouseMoved(with: event)
            return NSCursor.current
        }
        let box = view.textContainerOrigin.x + 8
        #expect(try cursor(x: box, line: 0) == .pointingHand)
        #expect(try cursor(x: box + 40, line: 0) != .pointingHand)
        #expect(try cursor(x: box, line: 1) != .pointingHand)
        view.isEditable = false
        #expect(try cursor(x: box, line: 0) != .pointingHand)
    }

    @Test func undoBelongsToOneMeeting() {
        let first = editor("first", cursorAfter: "first")
        type("!", in: first)
        let other = MarkdownEditor.Coordinator()
        let second = MarkdownTextView(usingTextLayoutManager: false)
        second.delegate = other
        window.contentView?.addSubview(second)
        second.string = "second"
        second.restyle()
        #expect(second.undoManager !== first.undoManager)
        #expect(second.undoManager?.canUndo == false)
        first.undoManager?.undo()
        #expect(first.string == "first" && second.string == "second")
    }
}
