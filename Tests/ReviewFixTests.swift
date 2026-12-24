import AppKit

/// Test cho các lỗi trong docs/review-2026-12-24.md.
enum ReviewFixTests {

    static func all() {
        testReplacementEscapes()
        testWindows1252()
        testReadOnlyFolder()
        testCrashRecovery()
        testColumnTyping()
        testPaste()
        testLanguages()
        testChosenEncoding()
        testWideFilesInSearch()
        testSearchScope()
    }

    /// Mục 9: chuỗi thay thế viết kiểu EmEditor.
    static func testReplacementEscapes() {
        EditIndexTests.expect("a\\nb\\t\\2$1".expandingEscapes == "a\nb\t$2$1", "\\n, \\t, \\2 được đổi, $1 giữ nguyên")
        EditIndexTests.expect("a\\r\\nb\\rc".expandingEscapes == "a\nb\nc", "\\r\\n và \\r là một lần xuống dòng")
        EditIndexTests.expect("a\r\nb".hasNewline && !"ab".hasNewline, "thấy xuống dòng cả khi là CRLF")
        EditIndexTests.expect("\\\\n \\$5".expandingEscapes == "\\\\n \\$5", "\\\\ và \\$ giữ nguyên")
    }

    /// Mục 19: dấu ngoặc cong và ký hiệu € của Windows-1252.
    static func testWindows1252() {
        let decoded = try? FileService.decode(Data([0x93, 0x41, 0x94, 0x20, 0x80]))
        EditIndexTests.expect(decoded?.text == "\u{201C}A\u{201D} \u{20AC}", "0x93, 0x94, 0x80 là “ ” €")
    }

    /// Mục 18: thư mục chỉ đọc nhưng file ghi được.
    static func testReadOnlyFolder() {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = folder.appendingPathComponent("conf.ini")
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data("old".utf8).write(to: url)
        chmod(folder.path, 0o555)
        _ = try? FileService.shared.saveFile(content: "new", to: url)
        chmod(folder.path, 0o755)
        EditIndexTests.expect((try? String(contentsOf: url, encoding: .utf8)) == "new", "lưu được file trong thư mục chỉ đọc")
        try? fm.removeItem(at: folder)
    }

    /// Mục 4: một file backup hỏng không kéo theo file khác, và chỉ xoá bản cũ khi được yêu cầu.
    static func testCrashRecovery() {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let crashed = root.appendingPathComponent("crashed")
        try? fm.createDirectory(at: crashed, withIntermediateDirectories: true)
        try? Data(#"{"order":1,"content":"b"}"#.utf8).write(to: crashed.appendingPathComponent("1.json"))
        try? Data([0xC3, 0x28, 0xFF]).write(to: crashed.appendingPathComponent("2.json"))
        try? Data(#"{"order":0,"content":"a"}"#.utf8).write(to: crashed.appendingPathComponent("3.json"))

        let running = CrashRecoveryService(root: root, legacyFolder: nil)
        running.write([.init(id: UUID(), version: 1, backup: .init(order: 9, path: nil, content: "đang mở"))], wait: true)

        let next = CrashRecoveryService(root: root, legacyFolder: nil)
        let old = next.leftovers()
        EditIndexTests.expect(old.backups.map(\.content) == ["a", "b"], "file hỏng và bản app đang chạy bị bỏ qua")
        EditIndexTests.expect(fm.fileExists(atPath: crashed.appendingPathComponent("1.json").path), "đọc xong chưa xoá gì")
        next.discard(old.files)
        EditIndexTests.expect(fm.fileExists(atPath: crashed.appendingPathComponent("2.json").path), "file hỏng được giữ lại")
        running.cleanup()

        // Không tạo được thư mục (ở đây vì "root" lại là một file) thì phải báo là chưa ghi được.
        let blocked = CrashRecoveryService(root: crashed.appendingPathComponent("2.json"), legacyFolder: nil)
        let tab = CrashRecoveryService.TabSnapshot(id: UUID(), version: 1, backup: .init(order: 0, path: nil, content: "x"))
        EditIndexTests.expect(!blocked.write([tab], wait: true), "ghi hỏng thì báo để bản cũ không bị xoá")
        try? fm.removeItem(at: root)
    }
    /// Mục 29: gõ, xoá và gõ tiếng Việt trên một cột.
    static func testColumnTyping() {
        let typing = NSRange(location: NSNotFound, length: 0)
        let view = ColumnTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        view.string = "aa\nbb\ncc\n"
        view.selectColumns([0, 3, 6].map { NSRange(location: $0, length: 1) })
        view.insertText("x", replacementRange: typing)
        view.insertText("y", replacementRange: typing)
        EditIndexTests.expect(view.string == "xya\nxyb\nxyc\n", "gõ hai chữ vào cột")
        view.deleteBackward(nil)
        EditIndexTests.expect(view.string == "xa\nxb\nxc\n", "xoá lùi trong cột")
        view.setMarkedText("vie", selectedRange: NSRange(location: 3, length: 0), replacementRange: typing)
        view.insertText("việt", replacementRange: typing)
        EditIndexTests.expect(view.string == "xviệta\nxviệtb\nxviệtc\n", "bộ gõ chốt chữ thì mọi dòng đều có")
    }

    /// Mục 5 và 29: dán. `readSelection(from:)` là hàm mà lệnh Paste gọi; nó tự chọn kiểu dữ liệu.
    static func testPaste() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let view = ColumnTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        view.isRichText = false
        func paste(_ text: String) {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            _ = view.readSelection(from: pasteboard)
        }
        paste("a\r\nb\r\n")
        EditIndexTests.expect(view.string == "a\nb\n", "dán chữ từ Windows: CRLF thành LF")
        view.selectColumns([0, 2].map { NSRange(location: $0, length: 1) })
        paste("1\r\n2")
        EditIndexTests.expect(view.string == "1\n2\n", "dán hai dòng vào cột hai dòng")
    }

    /// Mục 20: nhận ngôn ngữ, và dấu /* trong chuỗi `…` không mở chú thích.
    static func testLanguages() {
        let found = ["a.sql", "a.YML", "a.html", "a.kt", "Makefile", "a.log"].map(SyntaxLanguage.detect(fileName:))
        EditIndexTests.expect(found == [.sql, .config, .html, .kotlin, .bash, .plain], "nhận ngôn ngữ theo tên file")

        func state(after line: String, _ language: SyntaxLanguage) -> LineState {
            Array(line.utf16).withUnsafeBufferPointer { LineScanner.scan($0, language, LineState()) { _, _, _, _ in } }
        }
        EditIndexTests.expect(state(after: "glob(`dist/*.js`)", .javascript) == LineState(), "/* trong chuỗi `…`")
        EditIndexTests.expect(state(after: "int a; /* mở", .cCpp).open == .blockComment, "/* thật thì mở chú thích")
        EditIndexTests.expect(state(after: "<script>", .html).section == .script, "bên trong <script> là JavaScript")
    }

    /// Mục 30: đọc theo bảng mã người dùng chọn.
    static func testChosenEncoding() {
        guard let japanese = FileService.TextEncoding.all.first(where: { $0.displayName.contains("Shift-JIS") }) else { return }
        let bytes = Data([0x93, 0xFA, 0x96, 0x7B])
        let decoded = try? FileService.decode(bytes, as: japanese)
        EditIndexTests.expect(decoded?.text == "日本", "đọc Shift-JIS")
        EditIndexTests.expect("日本".data(using: japanese.stringEncoding) == bytes, "ghi lại đúng từng byte")
        EditIndexTests.expect((try? FileService.decode(Data([0xFF, 0x41]), as: .utf8)) == nil, "đọc không được thì báo lỗi")

        // Windows-1258 viết "ế" bằng hai byte: "ê" rồi tới dấu sắc.
        let written = FileService.encode("Tiếng Việt", as: .windows1258)
        EditIndexTests.expect(written == Data([0x54, 0x69, 0xEA, 0xEC, 0x6E, 0x67, 0x20, 0x56, 0x69, 0xEA, 0xF2, 0x74]),
                              "chữ Việt gõ từ bàn phím ghi được theo Windows-1258")
        EditIndexTests.expect(FileService.encode("日", as: .windows1258) == nil, "không chứa được thì báo, không bỏ ký tự")
    }

    /// Mục 14: tìm và thay trong file UTF-16, file ẩn chỉ khi được yêu cầu.
    static func testWideFilesInSearch() {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let wide = folder.appendingPathComponent("wide.txt")
        let text = "a\r\nneedle đây\r\n"
        _ = try? FileService.shared.saveFile(content: text, to: wide, encoding: .utf16LE, hasBOM: true)
        try? Data("needle".utf8).write(to: folder.appendingPathComponent(".env"))

        func run(_ options: FileSearchService.Options, replacement: String? = nil) -> Int {
            var summary: FileSearchService.Summary?
            let request = FileSearchService.Request(needle: "needle", replacement: replacement, folder: folder,
                                                    fileTypes: "*", exclude: "", options: options)
            FileSearchService.shared.start(request, onBatch: { _ in }, onProgress: { _ in }, onFinish: { summary = $0 })
            while summary == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            return summary?.matches ?? 0
        }
        EditIndexTests.expect(run(.init()) == 1, "tìm được trong file UTF-16, bỏ qua file ẩn")
        EditIndexTests.expect(run(.init(includeHidden: true)) == 2, "bật Hidden Files thì thấy cả .env")
        _ = run(.init(), replacement: "kim")
        let after = try? FileService.shared.readFile(at: wide)
        EditIndexTests.expect(after?.content == "a\nkim đây\n" && after?.encoding == .utf16LE && after?.lineEnding == .crlf,
                              "thay xong vẫn là UTF-16, CRLF")
        try? fm.removeItem(at: folder)
    }

    /// Mục 31: vùng "In Selection" đi theo văn bản khi có sửa đổi ở trước, ở trong và ở sau nó.
    static func testSearchScope() {
        let doc = TabDocument()
        let text = NSMutableString(string: "0123456789\nabcdefghij\n")
        doc.rebuildLineIndex(from: text)
        doc.searchScope = NSRange(location: 5, length: 10)
        func edit(_ range: NSRange, _ new: String) {
            text.replaceCharacters(in: range, with: new)
            let length = (new as NSString).length
            doc.updateLineStartOffsets(editedRange: NSRange(location: range.location, length: length),
                                       delta: length - range.length, newText: text)
        }
        edit(NSRange(location: 2, length: 0), "xx")
        EditIndexTests.expect(doc.searchScope == NSRange(location: 7, length: 10), "chèn phía trước: dời đi")
        edit(NSRange(location: 8, length: 3), "")
        EditIndexTests.expect(doc.searchScope == NSRange(location: 7, length: 7), "xoá bên trong: co lại")
        edit(NSRange(location: 16, length: 1), "yyyy")
        EditIndexTests.expect(doc.searchScope == NSRange(location: 7, length: 7), "sửa phía sau: giữ nguyên")
    }
}
