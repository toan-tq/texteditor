import AppKit

/// Test cần cả cửa sổ soạn thảo: tab, lệnh theo dòng, nạp lại file. Cửa sổ nằm ngoài màn hình.
enum EditorWindowTests {

    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private static var window: NSWindow?

    static func all() {
        _ = NSApplication.shared
        // Không đụng tới cài đặt và danh sách file gần đây của người dùng.
        let suite = "TextEditorTests-\(UUID().uuidString)"
        EditorSettings.store = UserDefaults(suiteName: suite) ?? .standard
        PersistenceService.shared.configDir = folder.appendingPathComponent("config")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            window = nil
            EditorSettings.store.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        EditIndexTests.run("replace in files keeps what was typed meanwhile", testReloadAfterReplaceInFiles)
        EditIndexTests.run("find next after closing a tab", testFindNextAfterClosingTab)
        EditIndexTests.run("line commands with mixed line endings", testLineCommandsWithMixedEndings)
        EditIndexTests.run("a result opens in its own tab", testResultWhileSwitchingTabs)
        EditIndexTests.run("reopen after close all", testReopenAfterCloseAll)
        EditIndexTests.run("whole word next to punctuation", testWholeWordNextToPunctuation)
        EditIndexTests.run("replace after replace in files", testReplaceAfterReload)
        EditIndexTests.run("restore after another program changed the file", testRestoreAfterFileChanged)
        EditIndexTests.run("shift home and end keep the anchor", testShiftHomeEnd)
        EditIndexTests.run("vietnamese in decomposed form", testDecomposedVietnamese)
        EditIndexTests.run("replace in files reports files it cannot write", testReplaceReportsFailures)
    }

    // MARK: - Hàm phụ

    private static func makeEditor() -> EditorTabViewController {
        let controller = EditorTabViewController()
        window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 800, height: 600),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window?.isReleasedWhenClosed = false
        window?.contentViewController = controller
        return controller
    }

    private static func write(_ name: String, _ text: String) -> URL {
        let url = folder.appendingPathComponent(name)
        try? Data(text.utf8).write(to: url)
        return url
    }

    private static func wait(until done: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !done(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    private static func open(_ url: URL, in controller: EditorTabViewController) {
        var isOpen = false
        controller.openOrFocusTab(url: url) { _ in isOpen = true }
        wait { isOpen }
    }

    // MARK: - Test

    static func testReloadAfterReplaceInFiles() {
        let typed = write("typed.txt", "foo\n"), clean = write("clean.txt", "1\nfoo\n3\n")
        let controller = makeEditor()
        open(typed, in: controller)
        open(clean, in: controller)
        let (first, second) = (controller.tabs[0], controller.tabs[1])
        second.document.bookmarks = [1]
        second.editorView.scrollToLine(3)

        for url in [typed, clean] { _ = write(url.lastPathComponent, url == typed ? "bar\n" : "1\nbar\n3\n") }
        first.editorView.insertText("mới ", replacementRange: NSRange(location: 0, length: 0))
        controller.reloadTabs(matching: Set([typed, clean].map(FileSearchService.canonicalPath)))
        wait { second.editorView.string.contains("bar") && first.document.externalChange != nil }

        EditIndexTests.expectEqual(first.editorView.string, "mới foo\n", "chữ vừa gõ còn nguyên")
        EditIndexTests.expect(first.document.isDirty && first.document.externalChange == .modified, "và có cảnh báo")
        EditIndexTests.expectEqual(second.editorView.string, "1\nbar\n3\n", "tab không sửa thì được nạp lại")
        EditIndexTests.expectEqual(second.document.bookmarks, [1], "giữ bookmark")
        EditIndexTests.expectEqual(second.editorView.currentLineNumber(), 2, "giữ vị trí con trỏ")
    }

    static func testFindNextAfterClosingTab() {
        let controller = makeEditor()
        open(write("one.txt", "foo aaa foo\n"), in: controller)
        open(write("two.txt", "0123456789 foo\n"), in: controller)
        controller.activateTab(at: 0)
        controller.findPanel(FindPanelController(), findNext: "foo", options: FindOptions())
        wait { controller.activeEditor?.selectedText() == "foo" }
        controller.closeTab(at: 0)
        controller.findNext(nil)
        wait { controller.activeEditor?.selectedText() != nil }
        EditIndexTests.expectEqual(controller.activeEditor?.selectedText(), "foo", "Cmd+G chọn đúng trong tab thế chỗ")
    }

    static func testLineCommandsWithMixedEndings() {
        let controller = makeEditor()
        guard let editor = controller.activeEditor else { return }
        func result(_ text: String, _ selection: NSRange, _ command: (EditorView) -> Void) -> String {
            editor.string = text
            editor.setSelectedRange(selection)
            command(editor)
            return editor.string
        }
        let mixed = "a\nb\r\nc\r\nd"
        let onB = NSRange(location: 2, length: 0), both = NSRange(location: 2, length: 6)
        // Phải chạy trước mọi phép có ký tự ngoài ASCII: lỗi này chỉ hiện khi cả văn bản là ASCII.
        EditIndexTests.expectEqual(result(mixed, both) { $0.insertTab(nil) }, "a\n\tb\r\n\tc\r\nd", "Tab thụt lề, không xoá dòng")
        EditIndexTests.expectEqual(result(mixed, onB) { $0.duplicateLines(nil) }, "a\nb\r\nb\r\nc\r\nd", "nhân đôi dòng CRLF")
        EditIndexTests.expectEqual(result(mixed, onB) { $0.moveLinesDown(nil) }, "a\nc\r\nb\r\nd", "chuyển dòng CRLF xuống")
        EditIndexTests.expectEqual(result(mixed, NSRange(location: 8, length: 0)) { $0.moveLinesUp(nil) },
                                   "a\nb\r\nd\r\nc", "chuyển dòng cuối file lên")
        EditIndexTests.expectEqual(result("a\nb", NSRange(location: 2, length: 0)) { $0.moveLinesUp(nil) }, "b\na", "file chỉ có LF")
        EditIndexTests.expectEqual(result("a\nx\u{2028}z", NSRange(location: 2, length: 0)) { $0.moveLinesUp(nil) },
                                   "x\u{2028}z\na", "U+2028 không ngắt dòng, giống chỉ mục dòng của app")
        controller.activeDocument?.language = .html
        EditIndexTests.expectEqual(result(mixed, onB) { $0.toggleComment(nil) }, "a\n<!-- b -->\r\nc\r\nd", "chú thích nằm trước \\r")
        EditIndexTests.expectEqual(result("<!-- b -->\r\n", NSRange()) { $0.toggleComment(nil) }, "b\r\n", "gỡ chú thích")
    }

    static func testResultWhileSwitchingTabs() {
        let small = write("small.txt", "1\n2\n3\n")
        let big = write("big.txt", (1...100_000).map { "dòng \($0)" }.joined(separator: "\n"))
        let controller = makeEditor()
        open(small, in: controller)
        for line in [30, 40] {
            controller.dirSearchResults(controller.dirResultsView,
                                        didSelectResult: DirSearchResult(fileURL: big, lineNumber: line, lineText: ""))
        }
        controller.activateTab(at: 0)
        wait { !controller.tabs[1].document.isLoading }
        EditIndexTests.expectEqual(controller.tabs[0].editorView.currentLineNumber(), 0, "tab đang xem không bị cuộn")
        EditIndexTests.expectEqual(controller.tabs[1].editorView.currentLineNumber(), 39, "tới kết quả bấm sau cùng")
    }

    static func testReopenAfterCloseAll() {
        let url = write("closed.txt", "x\n")
        let controller = makeEditor()
        open(url, in: controller)
        controller.closeAllTabs()
        controller.reopenClosedFile(nil)
        EditIndexTests.expectEqual(controller.activeDocument?.fileURL, url, "mở lại được file sau Close All")
        wait { controller.activeDocument?.isLoading == false }
    }

    static func testWholeWordNextToPunctuation() {
        let words = folder.appendingPathComponent("words")
        try? FileManager.default.createDirectory(at: words, withIntermediateDirectories: true)
        _ = write("words/a.txt", "“needle”\nneedle–\n(needle)\nneedleđ\nđneedle\n")
        var summary: FileSearchService.Summary?
        let request = FileSearchService.Request(needle: "needle", replacement: nil, folder: words, fileTypes: "*",
                                                exclude: "", options: .init(wholeWord: true))
        FileSearchService.shared.start(request, onBatch: { _ in }, onProgress: { _ in }, onFinish: { summary = $0 })
        wait { summary != nil }
        EditIndexTests.expectEqual(summary?.matches, 3, "“ ” – không phải chữ, đ là chữ")
    }

    static func testReplaceAfterReload() {
        let url = write("stale.txt", "aaaa\nneedle one\n")
        let controller = makeEditor(), panel = FindPanelController()
        open(url, in: controller)
        controller.findPanel(panel, findNext: "needle", options: FindOptions())
        wait { controller.activeEditor?.selectedText() == "needle" }
        _ = write("stale.txt", "0123456789\naaaa\nneedle one\n")
        controller.reloadTabs(matching: [FileSearchService.canonicalPath(url)])
        wait { controller.activeEditor?.string.hasPrefix("0123") == true }
        for _ in 1...2 {
            controller.findPanel(panel, replace: "needle", with: "X", options: FindOptions())
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        EditIndexTests.expectEqual(controller.activeEditor?.string, "0123456789\naaaa\nX one\n", "Replace không ghi vào chỗ khớp cũ")
    }

    static func testRestoreAfterFileChanged() {
        let url = write("crash.txt", "v1\r\n")
        let before = makeEditor()
        open(url, in: before)
        before.activeEditor?.insertText("của tôi ", replacementRange: NSRange(location: 0, length: 0))
        guard let snapshot = before.dirtySnapshots().first,
              let json = try? JSONEncoder().encode(snapshot.backup),
              let backup = try? JSONDecoder().decode(CrashRecoveryService.Backup.self, from: json) else {
            return EditIndexTests.expect(false, "có bản sao lưu")
        }
        func restored(_ backup: CrashRecoveryService.Backup) -> TabDocument? {
            let controller = makeEditor()
            controller.restoreTab(backup)
            EditIndexTests.expectEqual(controller.activeEditor?.string, "của tôi v1\n", "chữ được khôi phục")
            return controller.activeDocument
        }
        EditIndexTests.expect(restored(backup)?.externalChange == nil, "file không đổi thì không cảnh báo")
        _ = write("crash.txt", "v2 của chương trình khác\r\n")
        let changed = restored(backup)
        EditIndexTests.expect(changed?.externalChange == .modified, "file đã đổi thì cảnh báo")
        EditIndexTests.expect(changed?.diskState != FileService.diskState(of: url), "và Cmd+S sẽ hỏi trước khi ghi đè")
        try? FileManager.default.removeItem(at: url)
        EditIndexTests.expect(restored(backup)?.lineEnding == .crlf, "file đã bị xoá: vẫn lưu lại bằng CRLF")

        let old = Data(#"{"order":0,"content":"của tôi v1\n"}"#.utf8)
        let oldBackup = try? JSONDecoder().decode(CrashRecoveryService.Backup.self, from: old)
        EditIndexTests.expect(oldBackup.map { restored($0)?.isDirty == true } == true, "đọc được bản sao lưu của phiên bản cũ")
    }

    static func testShiftHomeEnd() {
        let controller = makeEditor()
        guard let editor = controller.activeEditor else { return }
        editor.string = "abcdefgh\nijkl\n"
        func press(_ key: UInt16, from start: NSRange, _ prepare: (EditorView) -> Void = { _ in }) -> NSRange {
            editor.setSelectedRange(start)
            prepare(editor)
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0,
                                               windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                               isARepeat: false, keyCode: key) else { return NSRange() }
            editor.keyDown(with: event)
            return editor.selectedRange()
        }
        let right: (EditorView) -> Void = { $0.moveRightAndModifySelection(nil); $0.moveRightAndModifySelection(nil) }
        let left: (EditorView) -> Void = { $0.moveLeftAndModifySelection(nil); $0.moveLeftAndModifySelection(nil) }
        let at4 = NSRange(location: 4, length: 0), word = NSRange(location: 3, length: 3)
        EditIndexTests.expectEqual(press(KeyCode.home, from: at4, right), NSRange(location: 0, length: 4), "chọn sang phải rồi Shift+Home")
        EditIndexTests.expectEqual(press(KeyCode.end, from: at4, left), NSRange(location: 4, length: 4), "chọn sang trái rồi Shift+End")
        EditIndexTests.expectEqual(press(KeyCode.home, from: at4) { $0.moveDownAndModifySelection(nil) },
                                   NSRange(location: 4, length: 5), "chọn xuống dòng dưới rồi Shift+Home")
        EditIndexTests.expectEqual(press(KeyCode.end, from: word), NSRange(location: 3, length: 5), "từ đang chọn không bị bỏ mất (End)")
        EditIndexTests.expectEqual(press(KeyCode.home, from: word), NSRange(location: 0, length: 6), "từ đang chọn không bị bỏ mất (Home)")
    }

    static func testDecomposedVietnamese() {
        let text = "Tiếng Việt đường"
        let composed = FileService.encode(text.precomposedStringWithCanonicalMapping, as: .windows1258)
        EditIndexTests.expect(composed != nil, "Windows-1258 chứa được tiếng Việt")
        EditIndexTests.expectEqual(FileService.encode(text.decomposedStringWithCanonicalMapping, as: .windows1258), composed,
                                   "chữ dạng NFD ghi ra giống dạng NFC")
    }

    static func testReplaceReportsFailures() {
        let latin = folder.appendingPathComponent("latin")
        try? FileManager.default.createDirectory(at: latin, withIntermediateDirectories: true)
        try? "cé foo\n".data(using: .isoLatin1)?.write(to: latin.appendingPathComponent("a.txt"))
        var summary: FileSearchService.Summary?
        let request = FileSearchService.Request(needle: "foo", replacement: "tiếng", folder: latin, fileTypes: "*",
                                                exclude: "", options: .init())
        FileSearchService.shared.start(request, onBatch: { _ in }, onProgress: { _ in }, onFinish: { summary = $0 })
        wait { summary != nil }
        EditIndexTests.expectEqual(summary?.failedPaths.count, 1, "báo file không ghi được")
        EditIndexTests.expectEqual(summary?.matches, 0, "không tính là đã thay")
    }
}
