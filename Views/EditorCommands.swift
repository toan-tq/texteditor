import AppKit

/// Các lệnh làm việc theo dòng. Mỗi lệnh sửa văn bản đúng một lần nên luôn là MỘT bước Undo.
extension EditorView {

    /// Vùng đang chọn. Khi chọn theo cột thì tính từ vùng đầu tới vùng cuối, nên các lệnh theo
    /// dòng tác động lên mọi dòng của cột.
    private var selectionSpan: NSRange {
        guard let ranges = columnRanges else { return selectedRange() }
        return NSUnionRange(ranges[0], ranges[ranges.count - 1])
    }

    /// Các dòng mà `range` chạm tới, kể cả ký tự xuống dòng. Chỉ "\n" là hết dòng, giống chỉ mục dòng
    /// của app. `NSString.lineRange` còn ngắt ở U+2028 và "\r" đơn lẻ, tức là cắt đôi một dòng.
    private func lines(touching range: NSRange) -> NSRange {
        let text = string as NSString
        let before = text.range(of: "\n", options: [.literal, .backwards], range: NSRange(location: 0, length: range.location))
        let start = before.location == NSNotFound ? 0 : NSMaxRange(before)
        var end = NSMaxRange(range)
        if range.length == 0 || text.character(at: end - 1) != 0x0A {
            let after = text.range(of: "\n", options: .literal, range: NSRange(location: end, length: text.length - end))
            end = after.location == NSNotFound ? text.length : NSMaxRange(after)
        }
        return NSRange(location: start, length: end - start)
    }

    /// Ký tự xuống dòng ở cuối `block`. Rỗng nếu đó là dòng cuối file và không có xuống dòng.
    /// File lẫn hai kiểu thì buffer vẫn còn "\r\n", nên không được cho rằng luôn là "\n".
    private func lineEnding(of block: NSRange) -> String {
        let tail = (string as NSString).substring(with: block).utf16.suffix(2)
        guard tail.last == 0x0A else { return "" }
        return tail.count == 2 && tail.first == 0x0D ? "\r\n" : "\n"
    }

    /// Thay các dòng đang chọn bằng kết quả của `change`. Số dòng trả về phải bằng số dòng nhận vào.
    private func editLines(_ change: ([String]) -> [String]) {
        let text = string as NSString
        let selection = selectionSpan
        let block = lines(touching: selection)
        var lines = text.substring(with: block).components(separatedBy: "\n")
        let endsWithNewline = lines.count > 1 && lines.last == ""
        if endsWithNewline { lines.removeLast() }

        // Dòng kết thúc bằng "\r\n" còn "\r" ở cuối: cất đi rồi trả lại, để dấu chú thích đóng và
        // phép thử dòng trống không tính cả nó.
        let returns = lines.map { $0.utf8.last == 0x0D ? "\r" : "" }
        let changed = change(zip(lines, returns).map { String($0.dropLast($1.count)) })
        let output = zip(changed, returns).map { $0 + $1 }.joined(separator: "\n") + (endsWithNewline ? "\n" : "")
        insertText(output, replacementRange: block)

        let length = (output as NSString).length
        if selection.length == 0 {
            // Chỉ có con trỏ: giữ nó ở đúng chữ cũ, không chọn cả dòng.
            let caret = max(block.location, selection.location + length - block.length)
            setSelectedRange(NSRange(location: caret, length: 0))
        } else {
            setSelectedRange(NSRange(location: block.location, length: length))
        }
    }

    // MARK: - Thụt lề

    @objc func indentLines(_ sender: Any?) {
        editLines { $0.map { $0.isEmpty ? $0 : EditorSettings.indent + $0 } }
    }

    @objc func unindentLines(_ sender: Any?) {
        editLines { lines in
            lines.map { line in
                if line.hasPrefix("\t") { return String(line.dropFirst()) }
                return String(line.dropFirst(min(EditorSettings.tabWidth, line.prefix { $0 == " " }.count)))
            }
        }
    }

    // MARK: - Nhân đôi, xoá, cắt, di chuyển dòng

    @objc func duplicateLines(_ sender: Any?) {
        let text = string as NSString
        let selection = selectionSpan
        let block = lines(touching: selection)
        let copy = text.substring(with: block)
        let added = lineEnding(of: block).isEmpty ? "\n" + copy : copy
        insertText(added, replacementRange: NSRange(location: NSMaxRange(block), length: 0))
        setSelectedRange(NSRange(location: selection.location + (added as NSString).length,
                                 length: selection.length))
    }

    @objc func deleteLines(_ sender: Any?) {
        insertText("", replacementRange: lines(touching: selectionSpan))
    }

    @objc func cutLines(_ sender: Any?) {
        setSelectedRange(lines(touching: selectionSpan))
        cut(sender)
    }

    @objc func moveLinesUp(_ sender: Any?) { moveLines(up: true) }
    @objc func moveLinesDown(_ sender: Any?) { moveLines(up: false) }

    private func moveLines(up: Bool) {
        let text = string as NSString
        let selection = selectionSpan
        let block = lines(touching: selection)
        guard up ? block.location > 0 : NSMaxRange(block) < text.length else { return }
        let neighbour = lines(touching: NSRange(location: up ? block.location - 1 : NSMaxRange(block), length: 0))

        let (upper, lower) = up ? (neighbour, block) : (block, neighbour)
        var first = text.substring(with: lower)
        var second = text.substring(with: upper)
        if lineEnding(of: lower).isEmpty {
            // Dòng cuối file không có xuống dòng: chuyển xuống dòng của dòng kia sang cho nó.
            let ending = lineEnding(of: upper)
            first += ending
            second = (second as NSString).substring(to: upper.length - (ending as NSString).length)
        }
        let both = NSUnionRange(block, neighbour)
        insertText(first + second, replacementRange: both)

        let start = up ? both.location : both.location + (first as NSString).length
        setSelectedRange(NSRange(location: start + selection.location - block.location, length: selection.length))
    }

    // MARK: - Chữ hoa, chữ thường

    @objc func makeUppercase(_ sender: Any?) { convertSelection { $0.uppercased() } }
    @objc func makeLowercase(_ sender: Any?) { convertSelection { $0.lowercased() } }

    private func convertSelection(_ convert: (String) -> String) {
        let text = string as NSString
        if let ranges = columnRanges {
            replaceColumns(ranges, with: ranges.map { convert(text.substring(with: $0)) })
            return
        }
        let selection = selectedRange()
        guard selection.length > 0 else { return }
        let output = convert(text.substring(with: selection))
        insertText(output, replacementRange: selection)
        setSelectedRange(NSRange(location: selection.location, length: (output as NSString).length))
    }

    // MARK: - Chú thích

    /// Đặt hoặc gỡ dấu chú thích ở mỗi dòng: `// …`, `# …`, `<!-- … -->`, `/* … */`.
    @objc func toggleComment(_ sender: Any?) {
        guard let marks = tabDocument?.language.commentMarks else {
            NSSound.beep()
            return
        }
        let close = marks.close.isEmpty ? "" : " " + marks.close
        editLines { lines in
            let isBlank = { (line: String) in line.allSatisfy(\.isWhitespace) }
            let used = lines.filter { !isBlank($0) }
            let allCommented = !used.isEmpty && used.allSatisfy { $0.drop(while: \.isWhitespace).hasPrefix(marks.open) }
            return lines.map { line in
                if isBlank(line) { return line }
                if !allCommented { return marks.open + " " + line + close }
                let indent = line.prefix(while: \.isWhitespace)
                var rest = line.dropFirst(indent.count + marks.open.count)
                if rest.hasPrefix(" ") { rest = rest.dropFirst() }
                for end in [close, marks.close] where !end.isEmpty && rest.hasSuffix(end) {
                    rest = rest.dropLast(end.count)
                    break
                }
                return String(indent + rest)
            }
        }
    }
}
