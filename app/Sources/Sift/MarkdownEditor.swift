import SwiftUI

/// Edits plain Markdown while showing headings, bullets and checkboxes as they are meant to look.
struct MarkdownEditor: NSViewRepresentable {
    struct Header: Equatable {
        let title: String
        let subtitle: String
    }

    let text: String
    let isEditable: Bool
    let header: Header
    let onEdit: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let view = MarkdownTextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        view.string = text
        view.header = header
        view.restyle()
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? MarkdownTextView else { return }
        context.coordinator.onEdit = onEdit
        view.isEditable = isEditable
        view.header = header
        if view.string != text {
            let selection = view.selectedRange()
            view.string = text
            view.undoManager?.removeAllActions()
            view.restyle()
            let end = (text as NSString).length
            view.setSelectedRange(NSRange(location: min(selection.location, end), length: 0))
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onEdit: (String) -> Void = { _ in }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? MarkdownTextView else { return }
            view.restyle()
            onEdit(view.string)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            (notification.object as? MarkdownTextView)?.restyleIfLineChanged()
        }

        func textView(
            _ textView: NSTextView, willChangeSelectionFromCharacterRange old: NSRange,
            toCharacterRange new: NSRange
        ) -> NSRange {
            guard new.length == 0, let view = textView as? MarkdownTextView else { return new }
            return NSRange(location: view.skippingMarker(new.location), length: 0)
        }
    }
}

final class MarkdownTextView: NSTextView {
    private enum Kind { case bullet, task(done: Bool), heading }
    private struct Block {
        let line: NSRange
        let marker: NSRange
        let kind: Kind
    }

    private static let blockPattern = try! NSRegularExpression(
        pattern: #"^([ \t]*)(?:(#{1,6}) +|[-*] \[([ xX])\] |[-*] )"#)
    private static let boldPattern = try! NSRegularExpression(pattern: #"\*\*(?=\S)(.+?)\*\*"#)
    private static let indent: CGFloat = 26
    private static let columnWidth: CGFloat = 640

    private var blocks: [Block] = []
    private var activeLine = NSRange(location: NSNotFound, length: 0)
    private let titleField = NSTextField(wrappingLabelWithString: "")
    private let subtitleField = NSTextField(wrappingLabelWithString: "")

    var header = MarkdownEditor.Header(title: "", subtitle: "") {
        didSet {
            guard header != oldValue else { return }
            titleField.stringValue = header.title
            subtitleField.stringValue = header.subtitle
            needsLayout = true
        }
    }

    convenience init(usingTextLayoutManager: Bool) {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        self.init(frame: .zero, textContainer: container)
        isRichText = false
        allowsUndo = true
        drawsBackground = false
        isVerticallyResizable = true
        autoresizingMask = [.width]
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        isContinuousSpellCheckingEnabled = true
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        insertionPointColor = NSColor(Color.siftAccent)
        setAccessibilityLabel("Notes")
        titleField.font = .systemFont(ofSize: 28, weight: .bold)
        subtitleField.textColor = .secondaryLabelColor
        subtitleField.font = .systemFont(ofSize: 13)
        for field in [titleField, subtitleField] {
            field.isSelectable = true
            addSubview(field)
        }
    }

    // MARK: Layout

    override func layout() {
        let side = max(32, (bounds.width - Self.columnWidth) / 2)
        let width = max(0, bounds.width - side * 2)
        let title = titleField.sizeThatFits(NSSize(width: width, height: .greatestFiniteMagnitude))
        let subtitle = subtitleField.sizeThatFits(
            NSSize(width: width, height: .greatestFiniteMagnitude))
        titleField.frame = NSRect(x: side - 2, y: 28, width: width, height: title.height)
        subtitleField.frame = NSRect(
            x: side - 2, y: titleField.frame.maxY + 6, width: width, height: subtitle.height)
        let inset = NSSize(width: side, height: subtitleField.frame.maxY + 22)
        if textContainerInset != inset { textContainerInset = inset }
        super.layout()
    }

    // MARK: Styling

    func restyleIfLineChanged() {
        if currentLine != activeLine { restyle() }
    }

    private var currentLine: NSRange {
        (string as NSString).lineRange(for: selectedRange())
    }

    func restyle() {
        guard let storage = textStorage, !hasMarkedText() else { return }
        let text = string as NSString
        activeLine = currentLine
        blocks = []
        storage.beginEditing()
        storage.setAttributes(
            Self.attributes(), range: NSRange(location: 0, length: text.length))
        var start = 0
        while start < text.length {
            let line = text.lineRange(for: NSRange(location: start, length: 0))
            style(line, in: storage)
            start = NSMaxRange(line)
        }
        storage.endEditing()
        typingAttributes = Self.attributes()
        needsDisplay = true
    }

    private static func attributes(
        size: CGFloat = 14, weight: NSFont.Weight = .regular, indent: CGFloat = 0,
        before: CGFloat = 0
    ) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        paragraph.paragraphSpacing = 3
        paragraph.paragraphSpacingBefore = before
        paragraph.firstLineHeadIndent = indent
        paragraph.headIndent = indent
        return [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
    }

    private func style(_ line: NSRange, in storage: NSTextStorage) {
        let hidden: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 0.1), .foregroundColor: NSColor.clear,
        ]
        if line.length <= 1 {
            storage.setAttributes(Self.attributes(size: 6), range: line)
            return
        }
        if let match = Self.blockPattern.firstMatch(in: string, range: line) {
            let kind: Kind
            if match.range(at: 2).location != NSNotFound {
                kind = .heading
                storage.setAttributes(
                    Self.attributes(size: 17, weight: .semibold, before: 10), range: line)
            } else {
                let box = match.range(at: 3)
                let done = box.location != NSNotFound && (string as NSString).substring(with: box) != " "
                kind = box.location == NSNotFound ? .bullet : .task(done: done)
                let depth = CGFloat(match.range(at: 1).length / 2)
                storage.setAttributes(
                    Self.attributes(indent: Self.indent * (depth + 1)), range: line)
                if done {
                    storage.addAttributes(
                        [
                            .foregroundColor: NSColor.secondaryLabelColor,
                            .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        ], range: line)
                }
            }
            storage.addAttributes(hidden, range: match.range)
            blocks.append(Block(line: line, marker: match.range, kind: kind))
        }
        for match in Self.boldPattern.matches(in: string, range: line) {
            let size = (storage.attribute(.font, at: match.range(at: 1).location, effectiveRange: nil) as? NSFont)?.pointSize
            storage.addAttribute(
                .font, value: NSFont.systemFont(ofSize: size ?? 14, weight: .semibold),
                range: match.range(at: 1))
            guard !NSEqualRanges(line, activeLine) else { continue }
            for start in [match.range.location, NSMaxRange(match.range) - 2] {
                storage.addAttributes(hidden, range: NSRange(location: start, length: 2))
            }
        }
    }

    // MARK: Bullets and checkboxes

    private func markerRect(_ block: Block) -> NSRect? {
        guard let layoutManager, NSMaxRange(block.marker) <= (string as NSString).length else {
            return nil
        }
        let glyph = layoutManager.glyphIndexForCharacter(at: block.marker.location)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        let line = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        let origin = textContainerOrigin
        return NSRect(
            x: line.minX + origin.x - Self.indent, y: line.minY + origin.y, width: Self.indent,
            height: 18)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        for block in blocks {
            guard let rect = markerRect(block), rect.intersects(dirtyRect) else { continue }
            switch block.kind {
            case .heading: break
            case .bullet:
                NSColor.secondaryLabelColor.setFill()
                NSBezierPath(ovalIn: NSRect(x: rect.minX + 6, y: rect.midY - 2.5, width: 5, height: 5))
                    .fill()
            case .task(let done):
                let color = done ? NSColor(Color.siftAccent) : .secondaryLabelColor
                let style = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
                    .applying(.init(paletteColors: done ? [.white, color] : [color]))
                NSImage(
                    systemSymbolName: done ? "checkmark.circle.fill" : "circle",
                    accessibilityDescription: nil)?
                    .withSymbolConfiguration(style)?
                    .draw(in: NSRect(x: rect.minX, y: rect.midY - 8, width: 16, height: 16))
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let clicked = blocks.first { block in
            guard case .task = block.kind else { return false }
            return markerRect(block)?.contains(point) ?? false
        }
        guard isEditable, let clicked, case .task(let done) = clicked.kind else {
            super.mouseDown(with: event)
            return
        }
        let box = NSRange(location: NSMaxRange(clicked.marker) - 3, length: 1)
        replace(box, with: done ? " " : "x")
    }

    private func replace(_ range: NSRange, with text: String) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
    }

    // MARK: Typing

    private func block(at location: Int) -> Block? {
        blocks.first {
            location >= $0.line.location && location <= NSMaxRange($0.marker)
        }
    }

    /// Keeps the insertion point out of hidden markers, where typing would break them.
    func skippingMarker(_ location: Int) -> Int {
        block(at: location).map { NSMaxRange($0.marker) } ?? location
    }

    override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, let block = block(at: selection.location) {
            replace(block.marker, with: "")
        } else {
            super.deleteBackward(sender)
        }
    }

    override func moveLeft(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, let block = block(at: selection.location) {
            setSelectedRange(NSRange(location: max(0, block.line.location - 1), length: 0))
        } else {
            super.moveLeft(sender)
        }
    }

    override func insertNewline(_ sender: Any?) {
        let location = selectedRange().location
        let list = blocks.first {
            if case .heading = $0.kind { return false }
            return location >= NSMaxRange($0.marker) && location <= NSMaxRange($0.line)
                && NSEqualRanges($0.line, currentLine)
        }
        guard let list else {
            super.insertNewline(sender)
            return
        }
        let text = string as NSString
        let content = text.substring(
            with: NSRange(
                location: NSMaxRange(list.marker),
                length: NSMaxRange(list.line) - NSMaxRange(list.marker)))
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            replace(list.marker, with: "")
        } else {
            let marker = text.substring(with: list.marker)
                .replacingOccurrences(of: "[x]", with: "[ ]", options: .caseInsensitive)
            insertText("\n" + marker, replacementRange: selectedRange())
        }
    }
}
