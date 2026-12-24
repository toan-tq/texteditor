import AppKit

/// Sửa nhiều dòng cùng lúc: giữ Option và kéo chuột để chọn một cột, rồi gõ, xoá hoặc dán.
/// Kéo thẳng xuống, không sang ngang, thì được một con trỏ trên mỗi dòng.
///
/// NSTextView tự chọn được nhiều vùng, nhưng khi gõ chỉ sửa vùng đầu tiên, và không giữ được
/// nhiều con trỏ rỗng. Lớp này làm nốt hai việc đó.
class ColumnTextView: NSTextView {

    /// Các con trỏ phụ, xếp từ trên xuống. Con trỏ thật của NSTextView luôn nằm DƯỚI chúng, nên
    /// bộ gõ tiếng Việt soạn chữ ở con trỏ thật không làm các con trỏ phụ sai vị trí.
    private(set) var extraCarets: [Int] = []

    /// Đang soạn dở một chữ bằng bộ gõ: con trỏ thật thay đổi nhưng phải giữ các con trỏ phụ.
    private var isComposing = false

    /// Các vùng của cột đang chọn, từ trên xuống. `nil` khi chỉ có một vùng như bình thường.
    var columnRanges: [NSRange]? {
        if !extraCarets.isEmpty {
            return (extraCarets + [selectedRange().location]).map { NSRange(location: $0, length: 0) }
        }
        return selectedRanges.count > 1 ? selectedRanges.map(\.rangeValue) : nil
    }

    /// Thay mỗi vùng bằng chuỗi tương ứng, tất cả là MỘT bước Undo. `selection` là vùng được chọn
    /// lại khi Undo, không ghi thì chọn lại chính các vùng vừa thay.
    func replaceColumns(_ ranges: [NSRange], with strings: [String], selectionAfterUndo selection: [NSRange]? = nil) {
        guard let storage = textStorage else { return }
        breakUndoCoalescing()
        // Undo chạy ngược thứ tự đăng ký: trả lại chữ trước, rồi mới chọn lại cột.
        undoManager?.registerUndo(withTarget: self) { $0.selectColumns(selection ?? ranges) }
        guard shouldChangeText(inRanges: ranges.map { NSValue(range: $0) }, replacementStrings: strings) else { return }

        // Từ dưới lên, để vị trí của các vùng phía trên không bị dịch.
        storage.beginEditing()
        for (range, string) in zip(ranges, strings).reversed() { storage.replaceCharacters(in: range, with: string) }
        storage.endEditing()
        didChangeText()

        var shift = 0
        selectColumns(zip(ranges, strings).map { range, string in
            shift += (string as NSString).length - range.length
            return NSRange(location: NSMaxRange(range) + shift, length: 0)
        })
    }

    func selectColumns(_ ranges: [NSRange]) {
        let filled = ranges.filter { $0.length > 0 }
        guard filled.isEmpty else {
            setSelectedRanges(filled.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
            return
        }
        guard let last = ranges.last else { return }
        setSelectedRange(last)
        var carets: [Int] = []
        for range in ranges.dropLast() where range.location != carets.last && range.location != last.location {
            carets.append(range.location)
        }
        extraCarets = carets
        needsDisplay = true
    }

    // Chọn chỗ khác, hoặc sửa bằng lệnh khác, thì các con trỏ phụ hết tác dụng.

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        if !isComposing { extraCarets = [] }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
    }

    override func didChangeText() {
        if !isComposing { extraCarets = [] }
        super.didChangeText()
    }

    // MARK: - Gõ và xoá

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let isTyping = hasMarkedText() || replacementRange.location == NSNotFound
        guard isTyping, !isComposing, columnRanges != nil else {
            return super.insertText(string, replacementRange: replacementRange)
        }
        // Bộ gõ vừa chốt một chữ: bỏ bản nháp ở con trỏ thật, rồi chèn chữ đó vào mọi con trỏ.
        if hasMarkedText() { compose("", replacing: markedRange()) }
        let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        if let ranges = columnRanges { replaceColumns(ranges, with: ranges.map { _ in text }) }
    }

    override func insertNewline(_ sender: Any?) {
        guard columnRanges != nil else { return super.insertNewline(sender) }
        insertText("\n", replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    override func insertTab(_ sender: Any?) {
        guard columnRanges != nil else { return super.insertTab(sender) }
        insertText(EditorSettings.indent, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    override func deleteBackward(_ sender: Any?) {
        if !deleteInColumns(forward: false) { super.deleteBackward(sender) }
    }

    override func deleteForward(_ sender: Any?) {
        if !deleteInColumns(forward: true) { super.deleteForward(sender) }
    }

    private func deleteInColumns(forward: Bool) -> Bool {
        guard !hasMarkedText(), var ranges = columnRanges else { return false }
        if ranges.allSatisfy({ $0.length == 0 }) {
            // Mỗi con trỏ xoá một ký tự. Ở đầu dòng thì thôi, để hai dòng không dính vào nhau.
            let text = string as NSString
            ranges = ranges.map { caret in
                let index = forward ? caret.location : caret.location - 1
                guard index >= 0, index < text.length, text.character(at: index) != 0x0A else { return caret }
                return text.rangeOfComposedCharacterSequence(at: index)
            }
            guard ranges.contains(where: { $0.length > 0 }) else { return true }
        }
        replaceColumns(ranges, with: ranges.map { _ in "" })
        return true
    }

    // MARK: - Chép, cắt, dán cột

    /// Ghi kèm vào clipboard để lúc dán biết chữ này được chép từ một cột.
    private static let columnMark = NSPasteboard.PasteboardType("texteditor.column")

    override func copy(_ sender: Any?) {
        guard let text = columnText else { return super.copy(sender) }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        pasteboard.setString("1", forType: Self.columnMark)
    }

    override func cut(_ sender: Any?) {
        guard let ranges = columnRanges, ranges.contains(where: { $0.length > 0 }) else { return super.cut(sender) }
        copy(sender)
        replaceColumns(ranges, with: ranges.map { _ in "" })
    }

    /// Chữ của cột đang chọn. Dòng quá ngắn nên không có gì được chọn vẫn tính là một dòng trống,
    /// để lúc dán các dòng không bị lệch nhau. `nil` nếu các vùng được chọn rải rác bằng phím ⌘.
    private var columnText: String? {
        guard let ranges = columnRanges, ranges.contains(where: { $0.length > 0 }) else { return nil }
        let text = string as NSString
        let left = column(of: ranges[0].location, in: text)
        var rows = [text.substring(with: ranges[0])]
        for (range, next) in zip(ranges, ranges.dropFirst()) {
            // Đoạn giữa hai vùng = phần cuối dòng trên + các dòng bị bỏ qua + phần đầu dòng dưới.
            let gap = NSRange(location: NSMaxRange(range), length: next.location - NSMaxRange(range))
            let parts = text.substring(with: gap).components(separatedBy: "\n")
            let skipped = parts.dropFirst().dropLast()
            guard parts.count > 1, skipped.allSatisfy({ walk(from: 0, in: $0 as NSString).column <= left }) else { return nil }
            rows += skipped.map { _ in "" }
            rows.append(text.substring(with: next))
        }
        return rows.joined(separator: "\n")
    }

    /// Cả lệnh Paste lẫn thả chữ vào vùng soạn thảo đều đi qua đây.
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        // Lệnh Paste vẫn truyền tên kiểu cũ "NSStringPboardType", không phải `.string`.
        guard type == .string || type.rawValue == "NSStringPboardType",
              let raw = pboard.string(forType: .string) else {
            return super.readSelection(from: pboard, type: type)
        }
        // Văn bản chép từ Windows có CRLF, trong khi buffer chỉ được chứa LF. Phải soi `utf8`: Swift
        // coi "\r\n" là MỘT ký tự nên "a\r\nb".contains("\r") là false.
        let isFromWindows = raw.utf8.contains(0x0D)
        let text = isFromWindows ? raw.replacingOccurrences(of: "\r\n", with: "\n")
                                      .replacingOccurrences(of: "\r", with: "\n") : raw
        if pasteIntoColumns(text, from: pboard) { return true }
        guard isFromWindows else { return super.readSelection(from: pboard, type: type) }
        breakUndoCoalescing()
        insertText(text, replacementRange: selectedRange())
        breakUndoCoalescing()
        return true
    }

    /// Dán khi đang chọn cột, hoặc khi chữ được chép từ một cột. Trả về `false` thì dán bình thường.
    private func pasteIntoColumns(_ text: String, from pasteboard: NSPasteboard) -> Bool {
        let ranges = columnRanges
        guard ranges != nil || pasteboard.availableType(from: [Self.columnMark]) != nil else { return false }
        var lines = text.components(separatedBy: "\n")
        if lines.count > 1, lines.last == "" { lines.removeLast() }

        if let ranges = ranges, lines.count == 1 {
            replaceColumns(ranges, with: ranges.map { _ in lines[0] })
        } else if let ranges = ranges, lines.count == ranges.count {
            replaceColumns(ranges, with: lines)
        } else {
            pasteBlock(lines)
        }
        return true
    }

    /// Dán thành một khối: dòng đầu vào chỗ con trỏ, mỗi dòng sau xuống một dòng, thẳng cột với nó.
    /// Dòng ngắn quá thì thêm dấu cách, hết văn bản thì thêm dòng.
    private func pasteBlock(_ lines: [String]) {
        let text = string as NSString
        let selection = columnRanges ?? [selectedRange()]
        let left = column(of: selection[0].location, in: text)
        var waiting = selection[...]
        var ranges: [NSRange] = [], strings: [String] = [], added = ""

        // Một vị trí trên dòng đang xét; `nil` khi đã hết văn bản.
        var row: Int? = text.lineRange(for: NSRange(location: selection[0].location, length: 0)).location
        var number = 0
        while number < lines.count || !waiting.isEmpty {
            let line = number < lines.count ? lines[number] : ""
            number += 1
            guard var position = row else {
                added += "\n" + (line.isEmpty ? "" : String(repeating: " ", count: left) + line)
                continue
            }
            if let range = waiting.first, range.location <= endOfLine(position, in: text) {
                waiting.removeFirst()
                ranges.append(range)
                strings.append(line)
                position = NSMaxRange(range)
            } else if !line.isEmpty {
                let spot = walk(from: position, in: text) { _, column in column < left }
                ranges.append(NSRange(location: spot.index, length: 0))
                strings.append(String(repeating: " ", count: max(0, left - spot.column)) + line)
            }
            let end = endOfLine(position, in: text)
            row = end < text.length ? end + 1 : nil
        }
        if !added.isEmpty {
            if let last = ranges.last, NSMaxRange(last) == text.length {
                strings[strings.count - 1] += added
            } else {
                ranges.append(NSRange(location: text.length, length: 0))
                strings.append(added)
            }
        }
        replaceColumns(ranges, with: strings, selectionAfterUndo: selection)
        // Trước khi dán chỉ có một con trỏ thì dán xong cũng chỉ còn một.
        if selection.count == 1 { setSelectedRange(selectedRange()) }
    }

    private func endOfLine(_ index: Int, in text: NSString) -> Int {
        let rest = NSRange(location: index, length: text.length - index)
        let newline = text.range(of: "\n", options: .literal, range: rest)
        return newline.location == NSNotFound ? text.length : newline.location
    }

    /// Số cột tính từ đầu dòng tới `index`.
    private func column(of index: Int, in text: NSString) -> Int {
        let start = text.lineRange(for: NSRange(location: index, length: 0)).location
        return walk(from: start, in: text) { position, _ in position < index }.column
    }

    /// Đi từ đầu dòng, từng chữ một, chừng nào `goOn` còn đúng. Tab nhảy tới mốc kế tiếp.
    private func walk(from lineStart: Int, in text: NSString,
                      while goOn: (_ index: Int, _ column: Int) -> Bool = { _, _ in true }) -> (index: Int, column: Int) {
        let tab = EditorSettings.tabWidth
        var index = lineStart, column = 0
        while index < text.length, text.character(at: index) != 0x0A, goOn(index, column) {
            column += text.character(at: index) == 0x09 ? tab - column % tab : 1
            index = NSMaxRange(text.rangeOfComposedCharacterSequence(at: index))
        }
        return (index, column)
    }

    // MARK: - Bộ gõ tiếng Việt

    // Bộ gõ chỉ soạn được ở một chỗ, nên nó soạn ở con trỏ thật. Tới lúc chốt, `insertText`
    // mới chèn chữ đó vào mọi con trỏ.

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if !hasMarkedText(), let ranges = columnRanges, ranges.contains(where: { $0.length > 0 }) {
            replaceColumns(ranges, with: ranges.map { _ in "" })
        }
        compose(string, selecting: selectedRange, replacing: replacementRange)
    }

    /// AppKit gọi lồng `unmarkText`, `insertText` và `setMarkedText` vào nhau, nên phải trả cờ
    /// về giá trị cũ chứ không đặt thẳng thành `false`.
    private func compose(_ string: Any, selecting selection: NSRange = NSRange(), replacing range: NSRange) {
        let before = isComposing
        isComposing = true
        super.setMarkedText(string, selectedRange: selection, replacementRange: range)
        isComposing = before
    }

    override func unmarkText() {
        guard hasMarkedText(), !isComposing, !extraCarets.isEmpty else { return super.unmarkText() }
        insertText((string as NSString).substring(with: markedRange()),
                   replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    // MARK: - Option + kéo thẳng xuống

    override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        let pressed = characterIndexForInsertion(at: start)
        let isDraggingText = selectedRanges.contains { NSLocationInRange(pressed, $0.rangeValue) }
        super.mouseDown(with: event)        // chạy tới khi nhả chuột mới trả về

        guard event.modifierFlags.contains(.option), !isDraggingText,
              let release = NSApp.currentEvent, release.type == .leftMouseUp else { return }
        let end = convert(release.locationInWindow, from: nil)
        let letter = ("m" as NSString).size(withAttributes: [.font: font as Any])
        // Có kéo sang ngang thì NSTextView đã chọn đúng cột rồi.
        guard abs(end.x - start.x) < letter.width / 2, abs(end.y - start.y) > letter.height / 2 else { return }
        placeCarets(atX: start.x, from: min(start.y, end.y), to: max(start.y, end.y), letterWidth: letter.width)
    }

    private func placeCarets(atX x: CGFloat, from top: CGFloat, to bottom: CGFloat, letterWidth: CGFloat) {
        guard let layoutManager = layoutManager, let container = textContainer else { return }
        let origin = textContainerOrigin
        let area = NSRect(x: 0, y: top - origin.y, width: bounds.width, height: bottom - top)
        var carets: [NSRange] = []
        let glyphs = layoutManager.glyphRange(forBoundingRect: area, in: container)
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { line, used, _, _, _ in
            // Dòng ngắn, không tới chỗ đang kéo, thì bỏ qua.
            guard used.maxX - container.lineFragmentPadding + letterWidth / 2 >= x - origin.x else { return }
            let index = self.characterIndexForInsertion(at: NSPoint(x: x, y: line.midY + origin.y))
            carets.append(NSRange(location: index, length: 0))
        }
        if !carets.isEmpty { selectColumns(carets) }
    }

    /// Vẽ các con trỏ phụ. Chúng đứng yên, chỉ con trỏ thật nhấp nháy.
    func drawExtraCarets() {
        guard !extraCarets.isEmpty, let layoutManager = layoutManager, let container = textContainer else { return }
        let area = visibleRect.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: area, in: container)
        let visible = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        insertionPointColor.setFill()
        for caret in extraCarets where caret >= visible.location && caret <= NSMaxRange(visible) {
            var count = 0
            let none = NSRange(location: NSNotFound, length: 0)
            guard let rects = layoutManager.rectArray(forCharacterRange: NSRange(location: caret, length: 0),
                                                      withinSelectedCharacterRange: none, in: container,
                                                      rectCount: &count), count > 0 else { continue }
            var rect = rects[0].offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            rect.size.width = 1
            rect.fill()
        }
    }
}
