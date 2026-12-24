import AppKit

/// Các lệnh làm việc theo dòng. Mỗi lệnh sửa văn bản đúng một lần nên luôn là MỘT bước Undo.
extension EditorView {

    /// Vùng đang chọn. Khi chọn theo cột thì tính từ vùng đầu tới vùng cuối, nên các lệnh theo
    /// dòng tác động lên mọi dòng của cột.
    private var selectionSpan: NSRange {
        guard let ranges = columnRanges else { return selectedRange() }
        return NSUnionRange(ranges[0], ranges[ranges.count - 1])
    }

    /// Thay các dòng đang chọn bằng kết quả của `change`.
    private func editLines(_ change: ([String]) -> [String]) {
        let text = string as NSString
        let selection = selectionSpan
        let block = text.lineRange(for: selection)
        var lines = text.substring(with: block).components(separatedBy: "\n")
        let endsWithNewline = lines.count > 1 && lines.last == ""
        if endsWithNewline { lines.removeLast() }

        let output = change(lines).joined(separator: "\n") + (endsWithNewline ? "\n" : "")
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
        let block = text.lineRange(for: selection)
        let copy = text.substring(with: block)
        let added = copy.hasSuffix("\n") ? copy : "\n" + copy
        insertText(added, replacementRange: NSRange(location: NSMaxRange(block), length: 0))
        setSelectedRange(NSRange(location: selection.location + (added as NSString).length,
                                 length: selection.length))
    }

    @objc func deleteLines(_ sender: Any?) {
        insertText("", replacementRange: (string as NSString).lineRange(for: selectionSpan))
    }

    @objc func cutLines(_ sender: Any?) {
        setSelectedRange((string as NSString).lineRange(for: selectionSpan))
        cut(sender)
    }

    @objc func moveLinesUp(_ sender: Any?) { moveLines(up: true) }
    @objc func moveLinesDown(_ sender: Any?) { moveLines(up: false) }

    private func moveLines(up: Bool) {
        let text = string as NSString
        let selection = selectionSpan
        let block = text.lineRange(for: selection)
        guard up ? block.location > 0 : NSMaxRange(block) < text.length else { return }
        let neighbour = text.lineRange(for: NSRange(location: up ? block.location - 1 : NSMaxRange(block), length: 0))

        var first = text.substring(with: up ? block : neighbour)
        var second = text.substring(with: up ? neighbour : block)
        if !first.hasSuffix("\n") {
            // Dòng cuối file không có \n: chuyển \n của dòng kia sang cho nó.
            first += "\n"
            second.removeLast()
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
