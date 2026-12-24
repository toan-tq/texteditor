import Foundation

extension String {
    /// Có ký tự xuống dòng hay không. Đừng dùng `contains("\n")`: Swift coi "\r\n" là MỘT ký tự
    /// nên "a\r\nb".contains("\n") là false.
    var hasNewline: Bool { utf8.contains(0x0A) }

    /// Đổi chuỗi thay thế viết theo kiểu EmEditor sang kiểu NSRegularExpression:
    /// `\n`, `\t` thành ký tự thật, `\1` thành `$1`. Các dãy khác (`\\`, `\$`) giữ nguyên.
    /// `\r\n` và `\r` cũng là một lần xuống dòng, vì buffer chỉ dùng LF.
    var expandingEscapes: String {
        var output = ""
        var rest = makeIterator()
        while let c = rest.next() {
            guard c == "\\", let next = rest.next() else { output.append(c); continue }
            switch next {
            case "n": output.append("\n")
            case "r": output.append("\r")
            case "t": output.append("\t")
            case "0"..."9": output.append("$"); output.append(next)
            default: output.append(c); output.append(next)
            }
        }
        return output.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}

extension NSString {
    /// Returns the 0-based line number for the given character index.
    func lineNumber(at charIndex: Int) -> Int {
        var line = 0
        let end = min(charIndex, length)
        for i in 0..<end {
            if character(at: i) == 0x0A { line += 1 }
        }
        return line
    }

    /// Returns the total number of lines in the string (1-based).
    var lineCount: Int {
        var count = 1
        for i in 0..<length {
            if character(at: i) == 0x0A { count += 1 }
        }
        return count
    }

    /// Returns `true` if the range represents a whole word (not surrounded by alphanumerics or underscore).
    func isWholeWord(range: NSRange) -> Bool {
        let start = range.location
        let end = range.location + range.length
        if start > 0 {
            let ch = character(at: start - 1)
            if let s = Unicode.Scalar(ch),
               CharacterSet.alphanumerics.contains(s) || ch == 0x5F { return false }
        }
        if end < length {
            let ch = character(at: end)
            if let s = Unicode.Scalar(ch),
               CharacterSet.alphanumerics.contains(s) || ch == 0x5F { return false }
        }
        return true
    }
}
