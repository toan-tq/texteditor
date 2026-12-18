import AppKit

/// Regression tests for bugs found in the 2026-12-18 audit that can be pinned
/// down without the window layer: the highlighter reset, tab-owned undo,
/// save-encoding checks and the Find in Files filters.
///
/// Shares the harness in `EditIndexTests`; run with `Tests/run.sh`.
enum RegressionTests {

    // MARK: - Highlighter

    /// The reset used to remove only `.foregroundColor` and `.font`, so a
    /// Markdown strikethrough survived deleting its closing `~~`.
    static func testHighlightResetDropsStaleAttributes() {
        let doc = TabDocument()
        doc.language = .markdown
        let highlighter = SyntaxHighlighter()
        highlighter.tabDocument = doc

        let ts = NSTextStorage(string: "~~gone text~~\n")
        doc.rebuildLineIndex(from: ts.string)
        highlighter.highlightAll(in: ts)
        EditIndexTests.expect(ts.attribute(.strikethroughStyle, at: 4, effectiveRange: nil) != nil,
                              "strikethrough applied while the closing marker is present")

        ts.replaceCharacters(in: NSRange(location: 11, length: 2), with: "")
        doc.rebuildLineIndex(from: ts.string)
        highlighter.highlightAll(in: ts)
        EditIndexTests.expect(ts.attribute(.strikethroughStyle, at: 4, effectiveRange: nil) == nil,
                              "strikethrough cleared once the closing marker is gone")
    }

    /// Tab stops live in the paragraph style; the reset must not throw them away.
    static func testHighlightResetKeepsParagraphStyle() {
        let doc = TabDocument()
        doc.language = .cCpp
        let highlighter = SyntaxHighlighter()
        highlighter.tabDocument = doc

        let style = NSMutableParagraphStyle()
        style.defaultTabInterval = 37
        let ts = NSTextStorage(string: "int x = 1;\n\treturn x;\n",
                               attributes: [.paragraphStyle: style])
        doc.rebuildLineIndex(from: ts.string)
        highlighter.highlightAll(in: ts)

        let kept = ts.attribute(.paragraphStyle, at: 12, effectiveRange: nil) as? NSParagraphStyle
        EditIndexTests.expectEqual(kept?.defaultTabInterval ?? 0, 37, "tab interval survives re-highlighting")
    }

    /// Re-highlighting a coloured document used to be quadratic in the number
    /// of attribute runs. The reset must leave one run per token, not grow them.
    static func testRehighlightingDoesNotFragmentRuns() {
        let doc = TabDocument()
        doc.language = .cCpp
        let highlighter = SyntaxHighlighter()
        highlighter.tabDocument = doc

        let line = "int main(void) { return 0; } /* c */ // end\n"
        let ts = NSTextStorage(string: String(repeating: line, count: 2_000))
        doc.rebuildLineIndex(from: ts.string)

        func runCount() -> Int {
            var n = 0
            ts.enumerateAttributes(in: NSRange(location: 0, length: ts.length), options: []) { _, _, _ in n += 1 }
            return n
        }
        highlighter.highlightAll(in: ts)
        let first = runCount()
        highlighter.highlightAll(in: ts)
        highlighter.highlightAll(in: ts)
        EditIndexTests.expectEqual(runCount(), first, "attribute runs after re-highlighting")
    }

    // MARK: - Undo

    static func testTabsOwnSeparateUndoManagers() {
        let a = TabDocument()
        let b = TabDocument()
        EditIndexTests.expect(a.undoManager !== b.undoManager, "each tab has its own undo manager")
        a.undoManager.removeAllActions()
        EditIndexTests.expect(!a.undoManager.canUndo, "a fresh manager has nothing to undo")
    }

    // MARK: - Saving and encodings

    static func testCanEncodeDetectsUnrepresentableText() {
        let fs = FileService.shared
        EditIndexTests.expect(fs.canEncode("caf\u{00E9}", as: .isoLatin1), "Latin-1 holds é")
        EditIndexTests.expect(!fs.canEncode("Vi\u{1EC7}t Nam", as: .isoLatin1), "Latin-1 cannot hold ệ")
        EditIndexTests.expect(fs.canEncode("Vi\u{1EC7}t Nam", as: .utf8), "UTF-8 holds ệ")
    }

    static func testSVGIsOpenedAsText() {
        EditIndexTests.expect(!FileService.isBinaryFile(URL(fileURLWithPath: "/tmp/logo.svg")),
                              ".svg is XML text, not a binary format")
        EditIndexTests.expect(FileService.isBinaryFile(URL(fileURLWithPath: "/tmp/photo.png")),
                              ".png is still binary")
    }

    // MARK: - Find in Files

    /// Runs one synchronous search and returns the matched file names.
    static func search(_ folder: URL, exclude: String)
        -> (files: [String], failure: String?) {
        var rows: [DirSearchResult] = []
        var summary = FileSearchService.Summary()
        var done = false
        let request = FileSearchService.Request(needle: "needle", replacement: nil, folder: folder,
                                                fileTypes: "*", exclude: exclude,
                                                options: FileSearchService.Options())
        FileSearchService.shared.start(request, onBatch: { rows += $0 }, onProgress: { _ in },
                                       onFinish: { summary = $0; done = true })
        let deadline = Date().addingTimeInterval(10)
        while !done && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let files = Set(rows.map { $0.fileURL.lastPathComponent }).sorted()
        return (files, summary.failure)
    }

    static func testFindInFilesFilters() {
        let root = FileIOTests.scratch.appendingPathComponent("search")
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for name in ["app.js", "package-lock.json", "logo.svg"] {
            try? "a needle here\n".write(to: root.appendingPathComponent(name),
                                         atomically: true, encoding: .utf8)
        }

        let all = search(root, exclude: "")
        EditIndexTests.expectEqual(all.files, ["app.js", "logo.svg", "package-lock.json"], "no exclude finds all three")

        let excluded = search(root, exclude: "node_modules;package-lock.json")
        EditIndexTests.expectEqual(excluded.files, ["app.js", "logo.svg"],
                                   "a plain exclude entry rules out a file of that name")

        let missing = search(root.appendingPathComponent("no-such-folder"), exclude: "")
        EditIndexTests.expect(missing.failure != nil, "a missing folder is reported, not searched as empty")
    }

    // MARK: - Entry point

    static func all() {
        EditIndexTests.run("highlight reset drops stale attributes", testHighlightResetDropsStaleAttributes)
        EditIndexTests.run("highlight reset keeps the paragraph style", testHighlightResetKeepsParagraphStyle)
        EditIndexTests.run("re-highlighting does not fragment runs", testRehighlightingDoesNotFragmentRuns)
        EditIndexTests.run("each tab has its own undo manager", testTabsOwnSeparateUndoManagers)
        EditIndexTests.run("canEncode spots unrepresentable text", testCanEncodeDetectsUnrepresentableText)
        EditIndexTests.run("svg opens as text", testSVGIsOpenedAsText)
        FileIOTests.makeScratch()
        defer { FileIOTests.cleanUpScratch() }
        EditIndexTests.run("find in files filters", testFindInFilesFilters)
    }
}
