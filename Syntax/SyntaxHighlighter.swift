import AppKit

/// Tô màu cú pháp. Có hai việc tách rời:
///
/// 1. Trạng thái đầu mỗi dòng (`TabDocument.lineStates`): dòng trước có để dở chú thích
///    hay chuỗi nào không. Tính cho cả file một lần lúc mở, sau đó mỗi lần sửa chỉ tính
///    lại vài dòng.
/// 2. Màu: chỉ tô những dòng sắp hiện ra màn hình (`colorIfNeeded`). Tô cả một file code
///    20 MB mất gần 2 giây, trong khi màn hình chỉ chứa được vài chục dòng.
class SyntaxHighlighter: NSObject, NSTextStorageDelegate {

    weak var tabDocument: TabDocument?

    /// Dòng dài hơn mức này (JSON, JS nén) thì không tô: tô một dòng 2 MB làm app đứng.
    private static let longestColoredLine = 20_000

    /// Đánh dấu phần chữ đã tô. Dấu là một thuộc tính của văn bản nên tự đi theo chữ khi
    /// văn bản bị sửa; không phải tự dịch vị trí.
    private static let colored = NSAttributedString.Key("TextEditorColored")

    /// Phần văn bản đã sửa trong nhịp này, chờ tô ở nhịp sau.
    private var pendingDirtyRange: NSRange?
    private var highlightScheduled = false

    // MARK: - Khi văn bản đổi

    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                     range editedRange: NSRange, changeInLength delta: Int) {
        // Chỉ quan tâm khi chữ đổi, không phải khi chính lớp này đặt màu.
        guard editedMask.contains(.editedCharacters) else { return }

        tabDocument?.updateLineStartOffsets(editedRange: editedRange, delta: delta,
                                            newText: textStorage.string as NSString)

        // Nhiều lần sửa trong cùng một nhịp thì gộp lại. `pending` tính theo văn bản trước
        // lần sửa này, nên phần cuối của nó đã bị đẩy đi `delta` ký tự.
        var dirty = editedRange
        if let pending = pendingDirtyRange {
            let start = min(pending.location, dirty.location)
            let end = max(NSMaxRange(pending) + delta, NSMaxRange(dirty))
            dirty = NSRange(location: start, length: end - start)
        }
        pendingDirtyRange = dirty

        // Không đổi thuộc tính ngay tại đây: làm vậy sẽ xoá dấu gạch chân mà bộ gõ tiếng
        // Việt đang dùng để theo dõi chữ gõ dở, và chữ đó bị mất. Sang nhịp sau thì
        // `hasMarkedText()` mới cho kết quả đúng.
        guard !highlightScheduled else { return }
        highlightScheduled = true
        DispatchQueue.main.async { [weak self, weak textStorage] in
            guard let self = self, let storage = textStorage else { return }
            self.highlightScheduled = false
            // Đang gõ dở một chữ: để nguyên, lần sửa kế tiếp sẽ gộp cả phần này.
            guard let dirty = self.pendingDirtyRange, !self.isComposing(in: storage) else { return }
            self.pendingDirtyRange = nil
            self.update(dirty, in: storage)
        }
    }

    private func update(_ dirty: NSRange, in storage: NSTextStorage) {
        guard let doc = tabDocument, doc.language != .plain else { return }
        // Gõ "/*" làm đổi màu mọi dòng phía dưới. Chỉ cần bỏ dấu "đã tô" của chúng,
        // dòng nào hiện ra thì sẽ được tô lại.
        if let flipped = refreshLineStates(in: storage, document: doc) { forget(flipped, in: storage) }
        if dirty.length < Self.longestColoredLine {
            color(dirty, in: storage, document: doc)
        } else {
            forget(dirty, in: storage)
        }
    }

    // MARK: - Hàm cho nơi khác gọi

    /// Nội dung, font hoặc ngôn ngữ vừa đổi: bỏ hết màu cũ. Màu mới được tô khi dòng hiện ra.
    func reset(in storage: NSTextStorage) {
        pendingDirtyRange = nil
        guard let doc = tabDocument, storage.length > 0 else { return }
        storage.setAttributes(baseAttributes(in: storage, at: 0), range: NSRange(location: 0, length: storage.length))
        refreshLineStates(in: storage, document: doc)
    }

    /// Tô ngay cả file. Chậm với file lớn, chỉ dùng khi in và trong test.
    func highlightAll(in storage: NSTextStorage) {
        reset(in: storage)
        guard let doc = tabDocument, doc.language != .plain else { return }
        color(NSRange(location: 0, length: storage.length), in: storage, document: doc)
    }

    /// Tô những dòng sắp hiện ra mà chưa tô, kèm một màn hình ở trên và ở dưới để khi cuộn
    /// không thấy chữ đen.
    func colorIfNeeded(_ visible: NSRange, in storage: NSTextStorage) {
        guard let doc = tabDocument, doc.language != .plain, visible.length > 0, NSMaxRange(visible) <= storage.length,
              // Còn một lượt sửa chưa xử lý thì trạng thái các dòng chưa đúng; lượt đó sẽ tô.
              pendingDirtyRange == nil, !isColored(visible, in: storage), !isComposing(in: storage) else { return }
        let margin = min(visible.length, Self.longestColoredLine)
        let start = max(0, visible.location - margin)
        let end = min(storage.length, NSMaxRange(visible) + margin)

        var missing: [NSRange] = []
        storage.enumerateAttribute(Self.colored, in: NSRange(location: start, length: end - start)) { mark, range, _ in
            if mark == nil { missing.append(range) }
        }
        for range in missing where !isColored(range, in: storage) { color(range, in: storage, document: doc) }
    }

    // MARK: - Tô

    private func isColored(_ range: NSRange, in storage: NSTextStorage) -> Bool {
        var run = NSRange()
        return storage.attribute(Self.colored, at: range.location, longestEffectiveRange: &run, in: range) != nil && run == range
    }

    private func forget(_ range: NSRange, in storage: NSTextStorage) {
        let range = NSIntersectionRange(range, NSRange(location: 0, length: storage.length))
        if range.length > 0 { storage.removeAttribute(Self.colored, range: range) }
    }

    /// Font và khoảng cách tab, không có màu. Khoảng cách tab nằm trong paragraph style.
    private func baseAttributes(in storage: NSTextStorage, at location: Int) -> [NSAttributedString.Key: Any] {
        var base: [NSAttributedString.Key: Any] = [.font: AppTheme.monoFont]
        base[.paragraphStyle] = storage.attribute(.paragraphStyle, at: location, effectiveRange: nil)
        return base
    }

    /// Tô lại trọn những dòng mà `range` chạm tới.
    private func color(_ range: NSRange, in storage: NSTextStorage, document doc: TabDocument) {
        guard storage.length > 0, doc.lineStates.count == doc.lineStartOffsets.count else { return }
        let text = storage.string as NSString
        let starts = doc.lineStartOffsets
        var base = baseAttributes(in: storage, at: min(range.location, storage.length - 1))
        base[Self.colored] = true

        storage.beginEditing()
        for line in doc.lineIndex(forCharOffset: range.location)...doc.lineIndex(forCharOffset: NSMaxRange(range)) {
            let start = starts[line]
            let next = line + 1 < starts.count ? starts[line + 1] : text.length
            guard next > start, next - start <= Self.longestColoredLine else { continue }
            // Một lệnh `setAttributes` cho cả dòng nhanh hơn gỡ rồi thêm từng thuộc tính.
            storage.setAttributes(base, range: NSRange(location: start, length: next - start))

            let content = NSRange(location: start, length: text.character(at: next - 1) == 0x0A ? next - start - 1 : next - start)
            if doc.language == .markdown {
                MarkdownHighlighter.highlightMarkdownLine(text.substring(with: content), offset: start,
                                                          inCodeBlock: doc.lineStates[line].open == .fence, in: storage)
                continue
            }
            Self.withCharacters(of: text, in: content) { characters in
                _ = LineScanner.scan(characters, doc.language, doc.lineStates[line]) { from, to, kind, language in
                    let token = NSRange(location: start + from, length: to - from)
                    let kind = kind == .word ? language.kind(ofWord: text.substring(with: token)) : kind
                    if let style = Self.style(for: kind) { storage.addAttributes(style, range: token) }
                }
            }
        }
        storage.endEditing()
    }

    private static func style(for kind: TokenKind) -> [NSAttributedString.Key: Any]? {
        switch kind {
        case .word:    return nil
        case .keyword: return [.foregroundColor: AppTheme.kwColor, .font: AppTheme.monoFontBold]
        case .name:    return [.foregroundColor: AppTheme.typeColor]
        case .string:  return [.foregroundColor: AppTheme.stringColor]
        case .comment: return [.foregroundColor: AppTheme.commentColor, .font: AppTheme.monoFontItalic]
        case .number:  return [.foregroundColor: AppTheme.numberColor]
        case .special: return [.foregroundColor: AppTheme.preprocColor]
        }
    }

    // MARK: - Trạng thái đầu dòng

    /// Tính lại trạng thái của những dòng vừa sửa. Trả về phần văn bản có trạng thái đổi
    /// theo, là phần phải tô lại dù người dùng không sửa vào đó.
    @discardableResult
    func refreshLineStates(in storage: NSTextStorage, document doc: TabDocument) -> NSRange? {
        guard doc.language != .plain, let dirty = doc.syntaxDirtyLines else { return nil }
        doc.clearSyntaxDirty()
        let starts = doc.lineStartOffsets
        var first = min(max(dirty.from, 0), starts.count - 1)
        var through = min(dirty.through, starts.count - 1)
        if doc.lineStates.count != starts.count {
            // Không còn khớp với số dòng thì không đoạn nào dùng lại được.
            doc.lineStates = Array(repeating: LineState(), count: starts.count)
            first = 0
            through = starts.count - 1
        }
        guard let changed = Self.rescan(storage.string as NSString, doc.language, starts: starts,
                                        states: &doc.lineStates, from: first, through: through) else { return nil }
        let end = changed.upperBound + 1 < starts.count ? starts[changed.upperBound + 1] : storage.length
        return NSRange(location: starts[changed.lowerBound], length: end - starts[changed.lowerBound])
    }

    /// Đọc từ dòng `first` xuống. Dừng khi đã qua dòng `through` và trạng thái tính được
    /// trùng với trạng thái đang có: từ đó trở xuống không có gì đổi.
    static func rescan(_ text: NSString, _ language: SyntaxLanguage, starts: [Int], states: inout [LineState],
                       from first: Int, through: Int) -> ClosedRange<Int>? {
        if first == 0 { states[0] = LineState() }
        var changed: ClosedRange<Int>?
        var line = first
        while line + 1 < starts.count {
            let content = NSRange(location: starts[line], length: starts[line + 1] - 1 - starts[line])
            let next = withCharacters(of: text, in: content) {
                LineScanner.scan($0, language, states[line]) { _, _, _, _ in }
            }
            line += 1
            if states[line] != next {
                states[line] = next
                changed = (changed?.lowerBound ?? line)...line
            } else if line > through {
                break
            }
        }
        return changed
    }

    /// Chép một dòng ra vùng nhớ liền nhau rồi mới đọc: nhanh hơn nhiều so với gọi
    /// `character(at:)` cho từng ký tự.
    private static func withCharacters<T>(of text: NSString, in range: NSRange,
                                          _ body: (UnsafeBufferPointer<unichar>) -> T) -> T {
        withUnsafeTemporaryAllocation(of: unichar.self, capacity: max(range.length, 1)) { buffer in
            text.getCharacters(buffer.baseAddress!, range: range)
            return body(UnsafeBufferPointer(rebasing: buffer[..<range.length]))
        }
    }

    private func isComposing(in storage: NSTextStorage) -> Bool {
        storage.layoutManagers.contains { $0.textContainers.contains { $0.textView?.hasMarkedText() == true } }
    }
}
