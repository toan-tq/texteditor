import AppKit

class EditorView: ColumnTextView {
    weak var statusUpdateDelegate: StatusBarView?
    var tabDocument: TabDocument?

    override init(frame: NSRect) {
        super.init(frame: frame)
        commonInit()
    }

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        textColor = .black
        backgroundColor = NSColor(red: 250/255.0, green: 250/255.0, blue: 250/255.0, alpha: 1)
        drawsBackground = true
        insertionPointColor = .black
        isRichText = false
        applyEditorFont(AppTheme.monoFont)
        typingAttributes[.foregroundColor] = NSColor.black

        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        // Cắt/dán "thông minh" tự thêm bớt dấu cách, gợi ý chữ mờ chen vào lúc gõ.
        smartInsertDeleteEnabled = false
        if #available(macOS 14.0, *) { inlinePredictionType = .no }

        NotificationCenter.default.addObserver(self, selector: #selector(selectionDidChange(_:)),
                                               name: NSTextView.didChangeSelectionNotification, object: self)
    }

    /// Applies `newFont` and rebuilds the tab stops from *its* advance width.
    ///
    /// The two have to move together: the tab interval is a pixel distance
    /// derived from a character width, so setting `font` alone leaves every
    /// tab in the document measured against the previous font — a switch to a
    /// wider face makes a tab render as less than the four columns it was
    /// meant to be, and indentation stops lining up.
    func applyEditorFont(_ newFont: NSFont) {
        font = newFont

        let paragraphStyle = NSMutableParagraphStyle()
        let charWidth = ("m" as NSString).size(withAttributes: [.font: newFont]).width
        paragraphStyle.defaultTabInterval = charWidth * CGFloat(EditorSettings.tabWidth)
        paragraphStyle.tabStops = []
        defaultParagraphStyle = paragraphStyle

        typingAttributes[.font] = newFont
        typingAttributes[.paragraphStyle] = paragraphStyle

        // `defaultParagraphStyle` only covers text laid down from here on;
        // text already in the storage carries the old style as an attribute.
        // This is an attribute-only edit, so the highlighter's delegate —
        // which acts on `.editedCharacters` — leaves the line index alone.
        if let storage = textStorage, storage.length > 0 {
            storage.addAttribute(.paragraphStyle, value: paragraphStyle,
                                 range: NSRange(location: 0, length: storage.length))
        }
    }

    // MARK: - Current line highlight

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        drawCurrentLine()
        drawMatchingBrackets()
        drawExtraCarets()
        drawMarks()
    }

    private func drawCurrentLine() {
        guard let layoutManager = layoutManager, let textContainer = textContainer else { return }

        let cursorPos = selectedRange().location
        let text = string as NSString
        guard text.length > 0, cursorPos <= text.length else { return }
        let lineRange = text.lineRange(for: NSRange(location: cursorPos, length: 0))
        let glyphRange = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
        guard glyphRange.location != NSNotFound else { return }
        var lineRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        lineRect.origin.x = 0
        lineRect.size.width = bounds.width
        lineRect.origin.y += textContainerOrigin.y

        AppTheme.currentLineBg.setFill()
        lineRect.fill()
    }

    // MARK: - Auto-indent

    override func insertNewline(_ sender: Any?) {
        let text = string as NSString
        let cursorPos = selectedRange().location
        guard cursorPos <= text.length, columnRanges == nil else {
            super.insertNewline(sender)
            return
        }
        // Chỉ chép phần thụt lề nằm TRƯỚC con trỏ.
        let lineStart = text.lineRange(for: NSRange(location: cursorPos, length: 0)).location
        var end = lineStart
        while end < cursorPos, text.character(at: end) == 0x20 || text.character(at: end) == 0x09 { end += 1 }
        let indent = text.substring(with: NSRange(location: lineStart, length: end - lineStart))
        insertText("\n" + indent, replacementRange: selectedRange())
    }

    // MARK: - Phím Tab, Home, End, Esc

    override func insertTab(_ sender: Any?) {
        if (string as NSString).substring(with: selectedRange()).hasNewline {
            indentLines(sender)
        } else if EditorSettings.insertsSpaces, columnRanges == nil {
            // Thêm vừa đủ dấu cách để tới nấc thụt lề kế tiếp.
            let caret = selectedRange().location
            let column = caret - (string as NSString).lineRange(for: NSRange(location: caret, length: 0)).location
            let count = EditorSettings.tabWidth - column % EditorSettings.tabWidth
            insertText(String(repeating: " ", count: count), replacementRange: selectedRange())
        } else {
            super.insertTab(sender)
        }
    }

    override func insertBacktab(_ sender: Any?) { unindentLines(sender) }

    override func cancelOperation(_ sender: Any?) {
        if columnRanges != nil {
            setSelectedRange(NSRange(location: selectedRange().location, length: 0))
            return
        }
        nextResponder?.tryToPerform(#selector(EditorTabViewController.clearFindHighlight(_:)), with: sender)
    }

    /// macOS mặc định chỉ cuộn màn hình khi bấm Home/End, con trỏ đứng yên.
    override func keyDown(with event: NSEvent) {
        // Đang gõ dở một chữ tiếng Việt thì để bộ gõ xử lý.
        guard !hasMarkedText() else { return super.keyDown(with: event) }
        let flags = event.modifierFlags.intersection([.command, .option, .control])
        let extend = event.modifierFlags.contains(.shift)
        switch (event.keyCode, flags) {
        case (KeyCode.home, []): extend ? extendSelection(forward: false, moveToStartOfText) : moveToStartOfText()
        case (KeyCode.end, []): extend ? extendSelection(forward: true) { moveToEndOfLine(nil) } : moveToEndOfLine(nil)
        case (KeyCode.home, .command): extend ? extendSelection(forward: false) { moveToBeginningOfDocument(nil) } : moveToBeginningOfDocument(nil)
        case (KeyCode.end, .command): extend ? extendSelection(forward: true) { moveToEndOfDocument(nil) } : moveToEndOfDocument(nil)
        default: super.keyDown(with: event)
        }
    }

    /// Lệnh "Home or Start of Text" của EmEditor: về chữ đầu tiên của dòng; đang ở đó
    /// rồi thì về đầu dòng. "Dòng" là dòng trên màn hình, nên đúng cả với dòng dài đang
    /// bị Word Wrap ngắt ra.
    private func moveToStartOfText() {
        let text = string as NSString
        let before = selectedRange()
        moveToBeginningOfLine(nil)
        let lineStart = selectedRange().location
        var firstText = lineStart
        while firstText < text.length, text.character(at: firstText) == 0x20 || text.character(at: firstText) == 0x09 { firstText += 1 }
        let target = NSRange(location: before.location == firstText ? lineStart : firstText, length: 0)
        // `.downstream`: chỗ ngắt dòng vừa là cuối dòng trên vừa là đầu dòng dưới; ta cần dòng dưới.
        setSelectedRange(target, affinity: .downstream, stillSelecting: false)
        scrollRangeToVisible(target)
    }

    /// Giữ Shift: đầu neo của vùng chọn đứng yên, đầu kia đi theo `move`. Các hàm
    /// `…AndModifySelection` của macOS thì chỉ nới thêm: chọn 2–4 rồi Shift+Home ra 0–4, trong khi
    /// EmEditor ra 0–2.
    private func extendSelection(forward: Bool, _ move: () -> Void) {
        let before = selectedRange()
        var anchor = before.location
        if before.length > 0 {
            // NSTextView không cho hỏi đầu nào là neo, nên thử dịch một ký tự xem đầu nào chạy.
            // Phải thử theo hướng của phím: vùng chọn chưa có neo (nhấp đúp, kết quả Find) sẽ nới ra
            // theo hướng đó, nhờ vậy từ đang chọn không bị bỏ mất.
            forward ? moveRightAndModifySelection(nil) : moveLeftAndModifySelection(nil)
            let leftEndMoves = forward ? selectedRange().location != before.location
                                       : NSMaxRange(selectedRange()) == NSMaxRange(before)
            anchor = leftEndMoves ? NSMaxRange(before) : before.location
            setSelectedRange(NSRange(location: leftEndMoves ? before.location : NSMaxRange(before), length: 0))
        }
        move()
        let target = selectedRange().location
        guard target != anchor else { return setSelectedRange(NSRange(location: anchor, length: 0)) }

        // Chừa lại một ký tự rồi để NSTextView tự đi nốt, nhờ vậy nó biết đầu nào đang chạy và
        // Shift+mũi tên sau đó tiếp tục đúng chiều.
        let text = string as NSString
        if target > anchor {
            let last = text.rangeOfComposedCharacterSequence(at: target - 1).location
            setSelectedRange(NSRange(location: anchor, length: max(0, last - anchor)))
            moveRightAndModifySelection(nil)
        } else {
            let next = NSMaxRange(text.rangeOfComposedCharacterSequence(at: target))
            setSelectedRange(NSRange(location: min(next, anchor), length: max(0, anchor - next)))
            moveLeftAndModifySelection(nil)
        }
        scrollRangeToVisible(NSRange(location: target, length: 0))
    }

    /// Khi chỉ dàn trang phần đang nhìn thấy (xem `chooseLayoutMode`), TextKit bỏ qua dòng đầu
    /// file cho tới lần dò toạ độ đầu tiên. Lúc đó mọi dòng bị đẩy xuống một dòng, làm cú nhấp
    /// chuột hoặc phím mũi tên rơi vào dòng bên cạnh. Dàn trang sẵn dòng đầu thì không còn dịch.
    override func viewWillDraw() {
        if let storage = textStorage, storage.length > 0 {
            layoutManager?.ensureLayout(forCharacterRange: NSRange(location: 0, length: 1))
        }
        colorVisibleText()
        super.viewWillDraw()
    }

    /// Khi cuộn, macOS có thể dùng lại phần đã vẽ sẵn ngoài màn hình mà không gọi `viewWillDraw`.
    /// Phải chờ sang nhịp sau vì thông báo này có thể tới giữa lúc văn bản đang được sửa.
    @objc private func didScroll(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.colorVisibleText() }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        guard let clipView = superview as? NSClipView else { return }
        clipView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(didScroll(_:)),
                                               name: NSView.boundsDidChangeNotification, object: clipView)
    }

    /// Tô màu phần đang nhìn thấy, nếu chưa tô.
    func colorVisibleText() {
        guard let layoutManager = layoutManager, let container = textContainer, let storage = textStorage,
              let highlighter = storage.delegate as? SyntaxHighlighter, storage.length > 0 else { return }
        let rect = visibleRect.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: container)
        highlighter.colorIfNeeded(layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil), in: storage)
    }

    /// Nhấp đúp vào `obj.field` chỉ chọn `field`. macOS coi dấu chấm nằm giữa hai chữ là
    /// một phần của từ; ở đây chỉ giữ cách đó cho số như `3.14`.
    override func selectionRange(forProposedRange proposed: NSRange, granularity: NSSelectionGranularity) -> NSRange {
        let word = super.selectionRange(forProposedRange: proposed, granularity: granularity)
        guard granularity == .selectByWord, word.length > 1 else { return word }
        let text = string as NSString
        func isDigit(_ i: Int) -> Bool { i >= 0 && i < text.length && (0x30...0x39).contains(text.character(at: i)) }
        func isSeparator(_ i: Int) -> Bool { text.character(at: i) == 0x2E && !(isDigit(i - 1) && isDigit(i + 1)) }

        var start = min(max(proposed.location, word.location), NSMaxRange(word) - 1)
        var end = max(start + 1, min(NSMaxRange(proposed), NSMaxRange(word)))
        if isSeparator(start), proposed.length == 0 { return NSRange(location: start, length: 1) }
        while start > word.location, !isSeparator(start - 1) { start -= 1 }
        while end < NSMaxRange(word), !isSeparator(end) { end += 1 }
        return NSRange(location: start, length: end - start)
    }

    // MARK: - Kéo-thả

    /// Thả file vào vùng soạn thảo = mở file, không phải chèn đường dẫn.
    var onFilesDropped: (([URL]) -> Void)?

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !files.isEmpty else { return super.performDragOperation(sender) }
        onFilesDropped?(files)
        return true
    }

    // MARK: - Word wrap

    var wordWrapEnabled: Bool = true {
        didSet {
            guard let scrollView = enclosingScrollView else { return }
            if wordWrapEnabled {
                isHorizontallyResizable = false
                scrollView.hasHorizontalScroller = false
                textContainer?.widthTracksTextView = true
                // Lúc tắt wrap khung chữ đã giãn theo dòng dài nhất; phải thu nó về
                // bề rộng vùng nhìn thì chữ mới ngắt dòng lại.
                let clip = scrollView.contentView
                let width = clip.bounds.width - clip.contentInsets.left - clip.contentInsets.right
                setFrameSize(NSSize(width: width, height: frame.height))
            } else {
                textContainer?.widthTracksTextView = false
                textContainer?.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
                isHorizontallyResizable = true
                scrollView.hasHorizontalScroller = true
            }
            needsDisplay = true
            needsLayout = true
        }
    }

    @objc private func selectionDidChange(_ notification: Notification) {
        // Tab nền không nằm trong cửa sổ; nó không được ghi vào thanh trạng thái.
        if window != nil { statusUpdateDelegate?.updateFromTextView(self) }
        needsDisplay = true
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    // MARK: - Dirty tracking

    func markDirty() {
        guard let doc = tabDocument else { return }
        // Syntax caches are invalidated per-line by the text-storage delegate;
        // doing it wholesale here forced a full-document rescan per keystroke.

        // Recompute dirty state by comparing against savedContent so an
        // undo back to the on-disk state clears the dirty marker. Length
        // check is O(1) and short-circuits the O(n) full-string compare
        // when the user is typing forward.
        let cur = string as NSString
        let saved = doc.savedContent as NSString
        // NSString's own comparison, not Swift's `==`: between an NSString and
        // a native String that goes through the Unicode-aware slow path, about
        // 6x slower (a 50 MB file cost ~1.9 s per keystroke that kept the
        // length unchanged, e.g. deleting a character just typed).
        let isClean = cur.length == saved.length && cur.isEqual(to: doc.savedContent)
        let shouldBeDirty = !isClean

        if doc.isDirty != shouldBeDirty {
            doc.isDirty = shouldBeDirty
            NotificationCenter.default.post(name: .editorDidChange, object: self)
        }
    }

    override func didChangeText() {
        super.didChangeText()
        tabDocument?.version += 1
        markDirty()
    }

    // MARK: - Navigation helpers

    /// Returns the 0-based line number at the current insertion point.
    func currentLineNumber() -> Int {
        let location = selectedRange().location
        if let doc = tabDocument, !doc.lineStartOffsets.isEmpty {
            return doc.lineIndex(forCharOffset: min(location, (string as NSString).length))
        }
        let content = string as NSString
        var line = 0
        var i = 0
        while i < location && i < content.length {
            if content.character(at: i) == 0x0A { line += 1 }
            i += 1
        }
        return line
    }

    /// Scrolls to the given 1-based line number and places the cursor there.
    func scrollToLine(_ lineNumber: Int) {
        let content = string as NSString
        let targetStart: Int

        if let doc = tabDocument, !doc.lineStartOffsets.isEmpty {
            // O(1) via the line index. Past the last line, land on it rather
            // than on the very end of the document.
            let index = min(max(lineNumber - 1, 0), doc.lineStartOffsets.count - 1)
            targetStart = min(doc.lineStartOffsets[index], content.length)
        } else {
            var currentLine = 1
            var scan = 0
            for i in 0..<content.length {
                if currentLine == lineNumber {
                    scan = i
                    break
                }
                if content.character(at: i) == 0x0A {
                    currentLine += 1
                    if currentLine == lineNumber {
                        scan = i + 1
                        break
                    }
                }
            }
            targetStart = currentLine < lineNumber ? content.length : scan
        }

        setSelectedRange(NSRange(location: targetStart, length: 0))
        scrollRangeToVisible(NSRange(location: targetStart, length: 0))
    }
}

extension Notification.Name {
    static let editorDidChange = Notification.Name("editorDidChange")
}
