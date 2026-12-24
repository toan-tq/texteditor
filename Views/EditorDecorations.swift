import AppKit

/// Những thứ vẽ thêm quanh chữ: dấu xuống dòng, dấu tab, [EOF], và khung quanh cặp ngoặc.
/// Chỉ vẽ phần đang nhìn thấy nên không chậm đi theo cỡ file.
extension EditorView {

    // MARK: - Dấu xuống dòng, tab, cuối file

    func drawMarks() {
        guard EditorSettings.showsMarks, let layoutManager = layoutManager, let container = textContainer else { return }
        let text = string as NSString
        let origin = textContainerOrigin
        let style: [NSAttributedString.Key: Any] = [.font: AppTheme.monoFont, .foregroundColor: AppTheme.markColor]

        let glyphs = layoutManager.glyphRange(forBoundingRect: visibleRect.offsetBy(dx: -origin.x, dy: -origin.y), in: container)
        for glyph in glyphs.location..<NSMaxRange(glyphs) {
            let index = layoutManager.characterIndexForGlyph(at: glyph)
            guard index < text.length else { break }
            let mark: String
            switch text.character(at: index) {
            case 0x0A:   mark = "↵"
            case 0x09:   mark = "→"
            case 0x3000: mark = "□"      // dấu cách rộng của tiếng Nhật, tiếng Trung
            default: continue
            }
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let x = line.minX + layoutManager.location(forGlyphAt: glyph).x
            (mark as NSString).draw(at: NSPoint(x: origin.x + x, y: origin.y + line.minY), withAttributes: style)
        }
        if NSMaxRange(glyphs) == layoutManager.numberOfGlyphs, let end = caretRect(at: text.length) {
            ("[EOF]" as NSString).draw(at: end.origin, withAttributes: style)
        }
    }

    /// Chỗ con trỏ đứng khi ở trước ký tự `index`.
    func caretRect(at index: Int) -> NSRect? {
        guard let layoutManager = layoutManager, let container = textContainer else { return nil }
        var count = 0
        let rects = layoutManager.rectArray(forCharacterRange: NSRange(location: index, length: 0),
                                            withinSelectedCharacterRange: NSRange(location: NSNotFound, length: 0),
                                            in: container, rectCount: &count)
        guard count > 0, let rect = rects?[0] else { return nil }
        return rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    // MARK: - Cặp ngoặc

    func drawMatchingBrackets() {
        // Hàm này chạy mỗi lần vẽ, nên chỉ tìm trong khoảng 50.000 ký tự quanh con trỏ (2 ms).
        guard let layoutManager = layoutManager, let container = textContainer,
              let pair = matchingBrackets(maxLength: 50_000) else { return }
        let area = visibleRect.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: area, in: container)
        let visible = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        AppTheme.bracketBg.setFill()
        for index in [pair.here, pair.other] where NSLocationInRange(index, visible) {
            guard let start = caretRect(at: index) else { continue }
            let width = (string as NSString).substring(with: NSRange(location: index, length: 1))
                .size(withAttributes: [.font: AppTheme.monoFont]).width
            NSRect(x: start.minX, y: start.minY, width: width, height: start.height).fill()
        }
    }

    /// Lệnh "Go to Matching Bracket": nhảy qua lại giữa hai dấu của một cặp.
    @objc func goToMatchingBracket(_ sender: Any?) {
        guard let pair = matchingBrackets(maxLength: .max) else { NSSound.beep(); return }
        // Đang ở ngoài hay ở trong dấu này thì sang bên kia cũng ở ngoài hay ở trong.
        let caret = selectedRange().location
        let target = caret == pair.here ? pair.other + 1 : pair.other
        setSelectedRange(NSRange(location: target, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    /// Dấu ngoặc ở ngay sau hoặc ngay trước con trỏ, và dấu đi cặp với nó. Tìm quá `maxLength` ký
    /// tự mà chưa thấy thì thôi.
    private func matchingBrackets(maxLength: Int) -> (here: Int, other: Int)? {
        guard let doc = tabDocument, selectedRange().length == 0 else { return nil }
        let text = string as NSString
        let caret = selectedRange().location
        for index in [caret, caret - 1] where index >= 0 && index < text.length {
            let c = text.character(at: index)
            guard let kind = Self.brackets.firstIndex(where: { $0.open == c || $0.close == c }) else { continue }
            let forward = Self.brackets[kind].open == c
            var line = doc.lineIndex(forCharOffset: index)
            guard lineRange(line, doc).length <= maxLength, let start = bracketsInLine(line, kind, doc).first(where: { $0.index == index }) else { return nil }

            var depth = 0
            var searched = 0
            while line >= 0, line < doc.lineStartOffsets.count {
                searched += lineRange(line, doc).length
                guard searched <= maxLength else { return nil }
                let found = bracketsInLine(line, kind, doc)
                for bracket in forward ? found : found.reversed() {
                    // Ngoặc trong chuỗi, chú thích chỉ đi cặp với ngoặc cũng trong chuỗi, chú thích.
                    guard forward ? bracket.index >= index : bracket.index <= index,
                          bracket.isQuoted == start.isQuoted else { continue }
                    depth += bracket.isOpen == forward ? 1 : -1
                    if depth == 0 { return (index, bracket.index) }
                }
                line += forward ? 1 : -1
            }
            return nil
        }
        return nil
    }

    private static let brackets: [(open: unichar, close: unichar)] = [(0x28, 0x29), (0x5B, 0x5D), (0x7B, 0x7D)]

    private func bracketsInLine(_ line: Int, _ kind: Int, _ doc: TabDocument) -> [(index: Int, isOpen: Bool, isQuoted: Bool)] {
        let range = lineRange(line, doc)
        var characters = [unichar](repeating: 0, count: range.length)
        (string as NSString).getCharacters(&characters, range: range)
        let (open, close) = Self.brackets[kind]
        var found: [(index: Int, isOpen: Bool, isQuoted: Bool)] = []
        for (offset, c) in characters.enumerated() where c == open || c == close {
            found.append((range.location + offset, c == open, false))
        }
        guard !found.isEmpty, doc.language != .plain, doc.lineStates.count == doc.lineStartOffsets.count else { return found }

        // Bộ tách từ trả về các khoảng theo thứ tự, nên chỉ cần đi một lượt qua `found`.
        var next = 0
        characters.withUnsafeBufferPointer { buffer in
            _ = LineScanner.scan(buffer, doc.language, doc.lineStates[line]) { from, to, token, _ in
                while next < found.count, found[next].index < range.location + from { next += 1 }
                while next < found.count, found[next].index < range.location + to {
                    found[next].isQuoted = token == .string || token == .comment
                    next += 1
                }
            }
        }
        return found
    }

    /// Dòng thứ `line`, không tính ký tự xuống dòng.
    private func lineRange(_ line: Int, _ doc: TabDocument) -> NSRange {
        let starts = doc.lineStartOffsets
        let end = line + 1 < starts.count ? starts[line + 1] - 1 : (string as NSString).length
        return NSRange(location: starts[line], length: max(0, end - starts[line]))
    }
}
