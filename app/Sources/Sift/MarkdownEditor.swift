import SwiftUI

/// Edits plain Markdown while showing headings, bullets and checkboxes as they are meant to look.
struct MarkdownEditor: NSViewRepresentable {
    struct Header: Equatable {
        let title: String
        var subtitle = ""
    }

    let text: String
    let isEditable: Bool
    let header: Header
    var accessory: AnyView?
    var takesFocus = false
    /// Set when these notes were just written, to play the dots over them once.
    var isArriving = false
    let onEdit: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let view = MarkdownTextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        context.coordinator.onEdit = onEdit
        view.string = text
        view.header = header
        view.setAccessory(accessory)
        view.restyle()
        scroll.documentView = view
        if isArriving { view.playArrival() }
        if takesFocus {
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? MarkdownTextView else { return }
        context.coordinator.onEdit = onEdit
        view.isEditable = isEditable
        view.header = header
        view.setAccessory(accessory)
        if isArriving { view.playArrival() }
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
        // The window's shared undo manager would undo typing in whichever meeting was open before.
        private let undoManager = UndoManager()

        func undoManager(for view: NSTextView) -> UndoManager? { undoManager }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? MarkdownTextView else { return }
            view.finishEdit()
            onEdit(view.string)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            (notification.object as? MarkdownTextView)?.restyleIfLineChanged()
        }

        func textView(
            _ textView: NSTextView, willChangeSelectionFromCharacterRange old: NSRange,
            toCharacterRange new: NSRange
        ) -> NSRange {
            (textView as? MarkdownTextView)?.avoidingMarkers(new) ?? new
        }
    }
}

final class MarkdownTextView: NSTextView {
    private enum Arrival { case none, waiting, played }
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
    /// While text is changing, `blocks` still describes the old text.
    private var isMidEdit = false
    private var activeLine = NSRange(location: NSNotFound, length: 0)
    private let titleField = NSTextField(wrappingLabelWithString: "")
    private let subtitleField = NSTextField(wrappingLabelWithString: "")
    private var accessory: NSHostingController<AnyView>?
    private var accessoryWidth: CGFloat = 0
    private var arrival = Arrival.none

    var header = MarkdownEditor.Header(title: "") {
        didSet {
            guard header != oldValue else { return }
            titleField.attributedStringValue = BrandFont.title(header.title)
            subtitleField.stringValue = header.subtitle
            subtitleField.isHidden = header.subtitle.isEmpty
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
        subtitleField.textColor = .secondaryLabelColor
        subtitleField.font = BrandFont.font(size: 14)
        for field in [titleField, subtitleField] {
            field.isSelectable = true
            // Otherwise selecting the title replaces its spacing with the field's own.
            field.allowsEditingTextAttributes = true
            addSubview(field)
        }
    }

    // MARK: Layout

    /// AppKit scrolls to the insertion point whenever the width changes, even while the window is
    /// first laid out, which would open notes scrolled past their title.
    override func setFrameSize(_ size: NSSize) {
        let clip = enclosingScrollView?.contentView
        let origin = clip?.bounds.origin
        super.setFrameSize(size)
        guard !isMidEdit, let clip, let origin, clip.bounds.origin != origin else { return }
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    /// Places a view between the header and the text.
    func setAccessory(_ view: AnyView?) {
        let view = view.map { view in
            AnyView(
                view.onGeometryChange(for: CGFloat.self, of: \.size.height) { [weak self] _ in
                    self?.needsLayout = true
                }
                .onPreferenceChange(AccessoryWidth.self) { [weak self] width in
                    MainActor.assumeIsolated { self?.accessoryWidth = width }
                })
        }
        if let view, let accessory {
            accessory.rootView = view
        } else {
            accessory?.view.removeFromSuperview()
            accessory = view.map(NSHostingController.init)
            accessory?.sizingOptions = []
            if let accessory { addSubview(accessory.view) }
        }
        needsLayout = true
    }

    override func layout() {
        let side = max(32, (bounds.width - Self.columnWidth) / 2)
        let width = max(0, bounds.width - side * 2)
        let title = titleField.sizeThatFits(NSSize(width: width, height: .greatestFiniteMagnitude))
        titleField.frame = NSRect(x: side - 2, y: 28, width: width, height: title.height)
        var bottom = titleField.frame.maxY
        if !subtitleField.isHidden {
            let subtitle = subtitleField.sizeThatFits(
                NSSize(width: width, height: .greatestFiniteMagnitude))
            subtitleField.frame = NSRect(
                x: side - 2, y: bottom + 8, width: width, height: subtitle.height)
            bottom = subtitleField.frame.maxY
        }
        if let accessory {
            let size = accessory.sizeThatFits(
                in: NSSize(width: width, height: .greatestFiniteMagnitude))
            accessory.view.frame = NSRect(
                x: side, y: bottom + 12, width: width, height: size.height)
            bottom = accessory.view.frame.maxY
        }
        let inset = NSSize(width: side, height: bottom + 22)
        if textContainerInset != inset { textContainerInset = inset }
        super.layout()
        startArrivalWhenPlaced()
    }

    func playArrival() {
        guard arrival == .none else { return }
        arrival = .waiting
        needsLayout = true
    }

    /// New notes can be asked to arrive before they are in the window or have their real width.
    private func startArrivalWhenPlaced() {
        guard arrival == .waiting, window != nil, bounds.width > 200 else { return }
        arrival = .played
        // The title and tags get their final places by the end of this layout.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let side = textContainerInset.width
            let lineY = textContainerInset.height - 11
            let text = [titleField, subtitleField].map {
                $0.sizeThatFits(NSSize(width: self.bounds.width - side * 2, height: .infinity)).width
            }
            let left = side + max(accessoryWidth, text.max() ?? 0) + 24
            let area = NSRect(
                x: left, y: titleField.frame.minY + 6, width: max(0, bounds.width - 20 - left),
                height: max(0, lineY - 22 - titleField.frame.minY))
            let dots = ArrivalView(path: ArrivalPath(freeArea: area, lineY: lineY, start: side))
            dots.frame = NSRect(x: 0, y: 0, width: bounds.width, height: lineY + 11)
            addSubview(dots)
            DispatchQueue.main.asyncAfter(deadline: .now() + ArrivalPath.duration + 0.1) {
                dots.removeFromSuperview()
            }
        }
    }

    /// A text view reports only its text, which would hide the header and the accessory from VoiceOver.
    override func accessibilityChildren() -> [Any]? {
        let header: [NSView] = [titleField, subtitleField] + [accessory?.view].compactMap(\.self)
        return header.filter { !$0.isHidden } + (super.accessibilityChildren() ?? [])
    }

    // MARK: Styling

    func restyleIfLineChanged() {
        if !isMidEdit && currentLine != activeLine { restyle() }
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
        size: CGFloat = 14, weight: BrandFont.Weight = .regular, indent: CGFloat = 0,
        before: CGFloat = 0
    ) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        paragraph.paragraphSpacing = 3
        paragraph.paragraphSpacingBefore = before
        paragraph.firstLineHeadIndent = indent
        paragraph.headIndent = indent
        return [
            .font: BrandFont.font(size: size, weight),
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
                .font, value: BrandFont.font(size: size ?? 14, .semibold),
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
                guard done else {
                    let circle = NSBezierPath(
                        ovalIn: NSRect(x: rect.minX + 1.5, y: rect.midY - 6.5, width: 13, height: 13))
                    NSColor.siftButter.setFill()
                    circle.lineWidth = 1
                    circle.fill()
                    NSColor.siftButterEdge.setStroke()
                    circle.stroke()
                    continue
                }
                let style = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
                    .applying(.init(paletteColors: [.white, NSColor(Color.siftFill)]))
                NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(style)?
                    .draw(in: NSRect(x: rect.minX, y: rect.midY - 8, width: 16, height: 16))
            }
        }
    }

    private func checkbox(under event: NSEvent) -> Block? {
        guard isEditable else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        return blocks.first { block in
            guard case .task = block.kind else { return false }
            return markerRect(block)?.contains(point) ?? false
        }
    }

    override func mouseMoved(with event: NSEvent) {
        if checkbox(under: event) == nil { super.mouseMoved(with: event) } else { NSCursor.pointingHand.set() }
    }

    override func cursorUpdate(with event: NSEvent) {
        if checkbox(under: event) == nil { super.cursorUpdate(with: event) } else { NSCursor.pointingHand.set() }
    }

    override func mouseDown(with event: NSEvent) {
        guard let clicked = checkbox(under: event), case .task(let done) = clicked.kind else {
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

    /// Keeps the insertion point and the ends of a selection out of hidden markers, where typing
    /// or deleting would break them.
    func avoidingMarkers(_ range: NSRange) -> NSRange {
        guard !isMidEdit, !hasMarkedText() else { return range }
        if range.length == 0 {
            let location = block(at: range.location).map { NSMaxRange($0.marker) }
            return NSRange(location: location ?? range.location, length: 0)
        }
        return blocks.reduce(range) { range, block in
            let shared = NSIntersectionRange(range, block.marker)
            return shared.length > 0 && shared.length < block.marker.length
                ? NSUnionRange(range, block.marker) : range
        }
    }

    override func shouldChangeText(in range: NSRange, replacementString text: String?) -> Bool {
        let allowed = super.shouldChangeText(in: range, replacementString: text)
        isMidEdit = allowed
        return allowed
    }

    func finishEdit() {
        restyle()
        guard !hasMarkedText() else { return }
        isMidEdit = false
        let selection = selectedRange()
        let adjusted = avoidingMarkers(selection)
        if adjusted != selection { setSelectedRange(adjusted) }
    }

    override func deleteBackward(_ sender: Any?) {
        if !deleteMarker() { super.deleteBackward(sender) }
    }

    override func deleteWordBackward(_ sender: Any?) {
        if !deleteMarker() { super.deleteWordBackward(sender) }
    }

    override func deleteToBeginningOfLine(_ sender: Any?) {
        if !deleteMarker() { super.deleteToBeginningOfLine(sender) }
    }

    private func deleteMarker() -> Bool {
        let selection = selectedRange()
        guard selection.length == 0, let block = block(at: selection.location) else { return false }
        replace(block.marker, with: "")
        return true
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
