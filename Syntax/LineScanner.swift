import Foundation

/// Loại chữ mà bộ quét tìm được trong một dòng.
enum TokenKind {
    case word           // chữ thường; bộ tô màu tra tiếp bảng từ khoá của ngôn ngữ
    case keyword        // thẻ HTML, selector CSS, [mục] trong file INI
    case name           // khoá JSON và YAML, thuộc tính HTML và CSS
    case string, comment, number
    case special        // #include, @decorator, $BIEN, @media
}

/// Dòng trước để dở cái gì, nên dòng này phải đọc tiếp cái đó.
struct LineState: Equatable {
    enum Open: UInt8 {
        case nothing
        case blockComment                   // /* … */
        case tripleDouble, tripleSingle     // """ … """ và ''' … '''
        case double, single                 // chuỗi thường, dòng kết thúc bằng dấu \ nên nối sang dòng sau
        case backtick                       // ` … ` của JavaScript, TypeScript, Go
        case fence                          // khối ``` của Markdown
        case markupComment                  // <!-- … -->
        case tag, scriptTag, styleTag       // thẻ HTML chưa có dấu >
    }
    /// File HTML và PHP có nhiều ngôn ngữ xen nhau.
    enum Section: UInt8 { case main, script, style, php }

    var open = Open.nothing
    var section = Section.main
}

/// Đọc từng dòng code. Cùng một hàm vừa cho biết chữ nào tô màu gì, vừa cho biết trạng
/// thái ở đầu dòng sau, nên hai thứ đó không thể lệch nhau.
enum LineScanner {
    typealias Line = UnsafeBufferPointer<unichar>
    typealias Emit = (_ from: Int, _ to: Int, _ kind: TokenKind, _ language: SyntaxLanguage) -> Void

    static func scan(_ u: Line, _ language: SyntaxLanguage, _ state: LineState, _ emit: Emit) -> LineState {
        switch language {
        case .plain:
            return state
        case .markdown:
            return scanFence(u, state)
        case .html, .xml, .php:
            return scanMarkup(u, language, state, emit)
        case .css, .scss:
            return LineState(open: scanCSS(u, 0, u.count, language, state.open, emit))
        case .config:
            scanConfig(u, emit)
            return state
        default:
            return LineState(open: scanCode(u, 0, u.count, language, state.open, emit))
        }
    }

    // MARK: - Code kiểu C, Python, Bash, SQL, JSON…

    private static func scanCode(_ u: Line, _ from: Int, _ end: Int, _ lang: SyntaxLanguage,
                                 _ open: LineState.Open, _ emit: Emit) -> LineState.Open {
        var i = from
        if open != .nothing {
            guard let close = endOf(open, u, from, end, lang) else {
                if from < end { emit(from, end, open == .blockComment ? .comment : .string, lang) }
                return (open == .double || open == .single) && !endsWithBackslash(u, from, end) ? .nothing : open
            }
            emit(from, close, open == .blockComment ? .comment : .string, lang)
            i = close
        }

        while i < end {
            let c = u[i]
            let start = i
            if isWordStart(c) {
                repeat { i += 1 } while i < end && isWordPart(u[i])
                emit(start, i, .word, lang)
                continue
            }
            let next: unichar = i + 1 < end ? u[i + 1] : 0

            switch c {
            case 0x2F /* / */ where next == 0x2F && lang.usesCStyleComments,
                 0x2D /* - */ where next == 0x2D && lang == .sql:
                emit(i, end, .comment, lang)
                return .nothing

            case 0x23 /* # */ where next == 0x5B && (lang == .rust || lang == .php):       // #[derive(Debug)]
                i = closing(u, i, end, 0x5D, escapes: false) ?? end
                emit(start, i, .special, lang)

            case 0x23 where lang.usesHashComments && (lang != .bash || i == from || isBlank(u[i - 1])):
                emit(i, end, .comment, lang)
                return .nothing

            case 0x2F where next == 0x2A && lang.hasBlockComments:
                guard let close = endOf(.blockComment, u, i + 2, end, lang) else {
                    emit(i, end, .comment, lang)
                    return .blockComment
                }
                emit(i, close, .comment, lang)
                i = close

            case 0x2F where lang.hasRegexLiterals && startsValue(u, from, i):
                guard let close = endOfRegex(u, i + 1, end) else { i += 1; continue }
                emit(i, close, .string, lang)
                i = close

            case 0x22 /* " */, 0x27 /* ' */:
                if next == c, i + 2 < end, u[i + 2] == c, c == 0x22 ? lang.hasTripleQuotes : lang == .python {
                    let kind: LineState.Open = c == 0x22 ? .tripleDouble : .tripleSingle
                    guard let close = endOf(kind, u, i + 3, end, lang) else {
                        emit(i, end, .string, lang)
                        return kind
                    }
                    emit(i, close, .string, lang)
                    i = close
                    continue
                }
                // Rust: 'a là tên một lifetime, không phải chuỗi.
                if lang == .rust, c == 0x27, next != 0x5C, i + 2 >= end || u[i + 2] != 0x27 { i += 1; continue }
                let escapes = lang != .sql && !(lang == .bash && c == 0x27)
                guard let close = closing(u, i + 1, end, c, escapes: escapes) else {
                    emit(i, end, .string, lang)
                    return escapes && endsWithBackslash(u, i, end) ? (c == 0x22 ? .double : .single) : .nothing
                }
                emit(i, close, lang == .json && isFollowedByColon(u, close, end) ? .name : .string, lang)
                i = close

            case 0x60 /* ` */ where lang.hasBacktickStrings:
                guard let close = endOf(.backtick, u, i + 1, end, lang) else {
                    emit(i, end, .string, lang)
                    return .backtick
                }
                emit(i, close, .string, lang)
                i = close

            case 0x30...0x39,
                 0x2E /* . */ where isDigit(next):
                repeat { i += 1 } while i < end && (isWordPart(u[i]) || (u[i] == 0x2E && i + 1 < end && isDigit(u[i + 1])))
                emit(start, i, .number, lang)

            case 0x23 where lang.hasPreprocessor && u[from..<i].allSatisfy(isBlank):
                repeat { i += 1 } while i < end && isWordPart(u[i])
                emit(start, i, .special, lang)

            case 0x40 /* @ */ where lang == .csharp && next == 0x22:
                i = closing(u, i + 2, end, 0x22, escapes: false) ?? end     // @"C:\thư mục"
                emit(start, i, .string, lang)

            case 0x40 where isWordStart(next) && lang != .bash && (i == from || !isWordPart(u[i - 1])):
                repeat { i += 1 } while i < end && (isWordPart(u[i]) || (u[i] == 0x2E && i + 1 < end && isWordStart(u[i + 1])))
                emit(start, i, .special, lang)

            case 0x24 /* $ */ where next != 0 && (lang == .bash || lang == .php && isWordStart(next)):
                i += 1
                if next == 0x7B /* { */ {
                    i = closing(u, i, end, 0x7D, escapes: false) ?? end
                } else if isWordPart(next) {
                    while i < end && isWordPart(u[i]) { i += 1 }
                } else {
                    i += 1
                }
                emit(start, i, .special, lang)

            default:
                i += 1
            }
        }
        return .nothing
    }

    // MARK: - HTML, XML, PHP

    private static func scanMarkup(_ u: Line, _ lang: SyntaxLanguage, _ state: LineState, _ emit: Emit) -> LineState {
        let end = u.count
        var state = state
        var i = 0
        while i < end {
            switch (state.section, state.open) {
            case (.script, _), (.style, _):
                // Code bên trong thẻ, tới thẻ đóng. Thẻ đóng thì đọc như thẻ thường.
                let isScript = state.section == .script
                let stop = find(isScript ? "</script" : "</style", in: u, from: i) ?? end
                state.open = isScript ? scanCode(u, i, stop, .javascript, state.open, emit)
                                      : scanCSS(u, i, stop, .css, state.open, emit)
                if stop < end { state = LineState() }
                i = stop
                if stop < end { i = openTag(u, i, lang, &state, emit) }

            case (.php, _):
                let stop = find("?>", in: u, from: i) ?? end
                state.open = scanCode(u, i, stop, .php, state.open, emit)
                i = stop
                if stop < end {
                    emit(stop, stop + 2, .special, lang)
                    i = stop + 2
                    state = LineState()
                }

            case (.main, .markupComment):
                guard let close = find("-->", in: u, from: i) else {
                    emit(i, end, .comment, lang)
                    return state
                }
                emit(i, close + 3, .comment, lang)
                i = close + 3
                state.open = .nothing

            case (.main, .tag), (.main, .scriptTag), (.main, .styleTag):
                i = scanAttributes(u, i, lang, &state, emit)

            default:
                i = scanText(u, i, lang, &state, emit)
            }
        }
        return state
    }

    /// Chữ nằm ngoài thẻ, tới thẻ kế tiếp.
    private static func scanText(_ u: Line, _ from: Int, _ lang: SyntaxLanguage,
                                 _ state: inout LineState, _ emit: Emit) -> Int {
        let end = u.count
        var i = from
        while i < end {
            if u[i] == 0x26 /* & */ {
                var stop = i + 1
                while stop < end, isWordPart(u[stop]) || u[stop] == 0x23 { stop += 1 }
                if stop < end, stop > i + 1, u[stop] == 0x3B /* ; */ { emit(i, stop + 1, .number, lang) }   // &nbsp;
                i = stop
                continue
            }
            guard u[i] == 0x3C /* < */ else { i += 1; continue }

            if starts(with: "<!--", u, i) {
                // Chỉ tô bốn ký tự mở; vòng lặp ngoài đọc tiếp phần còn lại.
                emit(i, i + 4, .comment, lang)
                state.open = .markupComment
                return i + 4
            }
            if lang == .php, starts(with: "<?", u, i) {
                let stop = starts(with: "<?php", u, i) ? i + 5 : starts(with: "<?=", u, i) ? i + 3 : i + 2
                emit(i, stop, .special, lang)
                state.section = .php
                return stop
            }
            let next: unichar = i + 1 < end ? u[i + 1] : 0
            if next == 0x21 /* ! */ || next == 0x3F /* ? */ {
                let stop = closing(u, i, end, 0x3E, escapes: false) ?? end      // <!DOCTYPE …>, <?xml …?>
                emit(i, stop, .special, lang)
                i = stop
                continue
            }
            if next == 0x2F /* / */ || isWordStart(next) { return openTag(u, i, lang, &state, emit) }
            i += 1
        }
        return i
    }

    /// Đọc `<ten` hoặc `</ten`, chưa đọc thuộc tính.
    private static func openTag(_ u: Line, _ from: Int, _ lang: SyntaxLanguage,
                                _ state: inout LineState, _ emit: Emit) -> Int {
        var i = from + 1
        while i < u.count, isNamePart(u[i]) || u[i] == 0x2F && i == from + 1 { i += 1 }
        emit(from, i, .keyword, lang)
        state.open = .tag
        if lang != .xml, i - from == 7, starts(with: "<script", u, from) { state.open = .scriptTag }
        if lang != .xml, i - from == 6, starts(with: "<style", u, from) { state.open = .styleTag }
        return i
    }

    /// Đọc các thuộc tính của thẻ, tới dấu >.
    private static func scanAttributes(_ u: Line, _ from: Int, _ lang: SyntaxLanguage,
                                       _ state: inout LineState, _ emit: Emit) -> Int {
        let end = u.count
        var i = from
        while i < end {
            let c = u[i]
            let start = i
            if c == 0x3E /* > */ {
                emit(i, i + 1, .keyword, lang)
                state.section = state.open == .scriptTag ? .script : state.open == .styleTag ? .style : .main
                state.open = .nothing
                return i + 1
            }
            if c == 0x22 || c == 0x27 {
                i = closing(u, i + 1, end, c, escapes: false) ?? end
                emit(start, i, .string, lang)
            } else if isNamePart(c) {
                while i < end, isNamePart(u[i]) { i += 1 }
                emit(start, i, .name, lang)
            } else {
                i += 1
            }
        }
        return i
    }

    // MARK: - CSS

    private static func scanCSS(_ u: Line, _ from: Int, _ end: Int, _ lang: SyntaxLanguage,
                                _ open: LineState.Open, _ emit: Emit) -> LineState.Open {
        var i = from
        if open == .blockComment {
            guard let close = endOf(open, u, from, end, lang) else {
                if from < end { emit(from, end, .comment, lang) }
                return open
            }
            emit(from, close, .comment, lang)
            i = close
        }

        var atStart = true      // đang chờ một selector hoặc tên thuộc tính
        while i < end {
            let c = u[i]
            let next: unichar = i + 1 < end ? u[i + 1] : 0
            let start = i
            switch c {
            case 0x20, 0x09:
                i += 1
            case 0x7B /* { */, 0x7D /* } */, 0x3B /* ; */:
                atStart = true
                i += 1
            case 0x2F /* / */ where next == 0x2A:
                guard let close = endOf(.blockComment, u, i + 2, end, lang) else {
                    emit(i, end, .comment, lang)
                    return .blockComment
                }
                emit(i, close, .comment, lang)
                i = close
            case 0x2F where next == 0x2F && lang == .scss && (i == from || u[i - 1] != 0x3A):       // không phải url(http://…)
                emit(i, end, .comment, lang)
                return .nothing
            case 0x22, 0x27:
                i = closing(u, i + 1, end, c, escapes: true) ?? end
                emit(start, i, .string, lang)
            case 0x40 /* @ */, 0x21 /* ! */:
                repeat { i += 1 } while i < end && isNamePart(u[i]) && u[i] != 0x3A
                emit(start, i, .special, lang)      // @media, !important
                atStart = false
            case _ where atStart:
                atStart = false
                while i < end, isNamePart(u[i]) && u[i] != 0x3A || u[i] == 0x24 { i += 1 }
                if i > start, isProperty(u, i, end) {
                    emit(start, i, .name, lang)
                } else {
                    // Selector: tới dấu { hoặc hết dòng.
                    while i < end, u[i] != 0x7B, !(u[i] == 0x2F && i + 1 < end && u[i + 1] == 0x2A) { i += 1 }
                    var stop = i
                    while stop > start, isBlank(u[stop - 1]) { stop -= 1 }
                    emit(start, stop, .keyword, lang)
                }
            case 0x23 /* # */ where isWordPart(next),
                 0x30...0x39,
                 0x2E /* . */ where isDigit(next):
                repeat { i += 1 } while i < end && (isWordPart(u[i]) || u[i] == 0x2E || u[i] == 0x25)
                emit(start, i, .number, lang)       // #ff8800, 12px, 50%
            case _ where isNamePart(c):
                while i < end, isNamePart(u[i]) { i += 1 }
            default:
                i += 1
            }
        }
        return .nothing
    }

    /// `color: red;` là thuộc tính, `a:hover {` là selector. `at` đứng ngay sau tên.
    private static func isProperty(_ u: Line, _ at: Int, _ end: Int) -> Bool {
        guard isFollowedByColon(u, at, end) else { return false }
        for i in at..<end {
            if u[i] == 0x7B { return false }
            if u[i] == 0x3B || u[i] == 0x7D { return true }
        }
        var colon = at
        while u[colon] != 0x3A { colon += 1 }
        return colon + 1 == end || isBlank(u[colon + 1])
    }

    // MARK: - YAML, INI, TOML, .properties, .env

    private static func scanConfig(_ u: Line, _ emit: Emit) {
        let end = u.count
        var i = 0
        // Thụt lề, và dấu "- " của danh sách YAML.
        while i < end, isBlank(u[i]) || u[i] == 0x2D && (i + 1 == end || isBlank(u[i + 1])) { i += 1 }
        guard i < end else { return }

        if u[i] == 0x23 || u[i] == 0x3B {
            emit(i, end, .comment, .config)
            return
        }
        if u[i] == 0x5B /* [ */, let last = (i..<end).last(where: { !isBlank(u[$0]) }), u[last] == 0x5D {
            emit(i, last + 1, .keyword, .config)
            return
        }

        // Khoá: tới dấu "=" hoặc dấu ":" có khoảng trắng theo sau.
        var stop = u[i] == 0x22 || u[i] == 0x27 ? closing(u, i + 1, end, u[i], escapes: true) ?? end : i
        while stop < end, u[stop] != 0x3D, !(u[stop] == 0x3A && (stop + 1 == end || isBlank(u[stop + 1]))),
              !(u[stop] == 0x23 && isBlank(u[stop - 1])) { stop += 1 }
        if stop < end, u[stop] != 0x23 {
            if stop > i { emit(i, stop, .name, .config) }
            i = stop + 1
        }

        while i < end {
            let c = u[i]
            let start = i
            let startsWord = i == 0 || isBlank(u[i - 1]) || [0x3A, 0x3D, 0x2C, 0x5B, 0x7B, 0x28].contains(u[i - 1])
            if c == 0x23, startsWord {
                emit(i, end, .comment, .config)
                return
            }
            if c == 0x22 || c == 0x27, startsWord {
                i = closing(u, i + 1, end, c, escapes: c == 0x22) ?? end
                emit(start, i, .string, .config)
            } else if isDigit(c), startsWord {
                while i < end, !isBlank(u[i]), u[i] != 0x2C, u[i] != 0x5D, u[i] != 0x7D { i += 1 }
                emit(start, i, .number, .config)
            } else if isWordStart(c) {
                while i < end, isWordPart(u[i]) { i += 1 }
                emit(start, i, .word, .config)
            } else {
                i += 1
            }
        }
    }

    // MARK: - Markdown

    /// Dòng bắt đầu bằng ``` mở hoặc đóng một khối code. Màu do MarkdownHighlighter lo.
    private static func scanFence(_ u: Line, _ state: LineState) -> LineState {
        var i = 0
        while i < u.count, isBlank(u[i]) { i += 1 }
        guard starts(with: "```", u, i) else { return state }
        return LineState(open: state.open == .fence ? .nothing : .fence)
    }

    // MARK: - Hàm phụ

    /// Vị trí ngay sau dấu đóng của `open`, hoặc nil nếu hết dòng mà chưa đóng.
    private static func endOf(_ open: LineState.Open, _ u: Line, _ from: Int, _ end: Int, _ lang: SyntaxLanguage) -> Int? {
        switch open {
        case .blockComment:
            var i = from
            while i + 1 < end {
                if u[i] == 0x2A, u[i + 1] == 0x2F { return i + 2 }
                i += 1
            }
            return nil
        case .tripleDouble: return closing(u, from, end, 0x22, count: 3, escapes: true)
        case .tripleSingle: return closing(u, from, end, 0x27, count: 3, escapes: true)
        case .double: return closing(u, from, end, 0x22, escapes: true)
        case .single: return closing(u, from, end, 0x27, escapes: true)
        default: return closing(u, from, end, 0x60, escapes: lang != .go)
        }
    }

    /// Vị trí ngay sau dấu đóng `quote`. `escapes`: ký tự đứng sau \ không tính.
    private static func closing(_ u: Line, _ from: Int, _ end: Int, _ quote: unichar,
                                count: Int = 1, escapes: Bool) -> Int? {
        var i = from
        while i + count <= end {
            if u[i] == 0x5C, escapes { i += 2; continue }
            if u[i] == quote, count == 1 || (u[i + 1] == quote && u[i + 2] == quote) { return i + count }
            i += 1
        }
        return nil
    }

    /// Regex của JavaScript. Dấu / nằm trong [ ] không phải dấu đóng.
    private static func endOfRegex(_ u: Line, _ from: Int, _ end: Int) -> Int? {
        var i = from
        var inBrackets = false
        while i < end {
            switch u[i] {
            case 0x5C: i += 1
            case 0x5B: inBrackets = true
            case 0x5D: inBrackets = false
            case 0x2F where !inBrackets:
                repeat { i += 1 } while i < end && isWordPart(u[i])
                return i
            default: break
            }
            i += 1
        }
        return nil
    }

    /// Dấu / là phép chia nếu đứng sau một giá trị, là regex nếu đứng ở chỗ cần một giá trị.
    private static func startsValue(_ u: Line, _ from: Int, _ at: Int) -> Bool {
        var i = at
        while i > from, isBlank(u[i - 1]) { i -= 1 }
        guard i > from else { return true }
        guard isWordPart(u[i - 1]) else {
            return ![0x29, 0x5D, 0x7D, 0x22, 0x27, 0x60, 0x3C].contains(u[i - 1])       // ) ] } " ' ` <
        }
        let stop = i
        while i > from, isWordPart(u[i - 1]) { i -= 1 }
        return ["return", "typeof", "case"].contains(String(decoding: u[i..<stop], as: UTF16.self))
    }

    /// Số dấu \ ở cuối dòng là lẻ: dấu cuối cùng đang nối sang dòng sau.
    private static func endsWithBackslash(_ u: Line, _ from: Int, _ end: Int) -> Bool {
        var i = end
        while i > from, u[i - 1] == 0x5C { i -= 1 }
        return (end - i) % 2 == 1
    }

    private static func isFollowedByColon(_ u: Line, _ at: Int, _ end: Int) -> Bool {
        var i = at
        while i < end, isBlank(u[i]) { i += 1 }
        return i < end && u[i] == 0x3A
    }

    /// `word` viết thường; văn bản thì viết hoa hay thường đều khớp.
    private static func starts(with word: StaticString, _ u: Line, _ at: Int) -> Bool {
        guard at + word.utf8CodeUnitCount <= u.count else { return false }
        for k in 0..<word.utf8CodeUnitCount {
            let c = u[at + k]
            guard (0x41...0x5A ~= c ? c + 32 : c) == unichar(word.utf8Start[k]) else { return false }
        }
        return true
    }

    private static func find(_ word: StaticString, in u: Line, from: Int) -> Int? {
        var i = from
        while i < u.count {
            if u[i] == unichar(word.utf8Start[0]), starts(with: word, u, i) { return i }
            i += 1
        }
        return nil
    }

    private static func isBlank(_ c: unichar) -> Bool { c == 0x20 || c == 0x09 }
    private static func isDigit(_ c: unichar) -> Bool { c >= 0x30 && c <= 0x39 }
    /// Chữ cái, dấu gạch dưới, và mọi ký tự ngoài ASCII.
    private static func isWordStart(_ c: unichar) -> Bool {
        (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || c == 0x5F || c >= 0x80
    }
    private static func isWordPart(_ c: unichar) -> Bool { isWordStart(c) || isDigit(c) }
    /// Tên thẻ và thuộc tính có thể chứa - và :
    private static func isNamePart(_ c: unichar) -> Bool { isWordPart(c) || c == 0x2D || c == 0x3A }
}
