import AppKit
setvbuf(stdout, nil, _IONBF, 0)
func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func ms(_ t0: UInt64) -> Double { Double(now() - t0) / 1e6 }
func drainMain() -> Double {           // run deferred main-queue work (e.g. highlighter's async pass)
    let t = now()
    for _ in 0..<5 { CFRunLoopRunInMode(.defaultMode, 0, false) }
    return ms(t)
}
let cBlock = """
/* Copyright header block comment
 * spanning several lines */
#include <stdio.h>
static int counter = 0;   // a global
typedef struct node { int value; struct node *next; } node_t;
int sum_list(const node_t *head) {
    int total = 0;
    while (head != NULL) { total += head->value * 2 + 0x1F; head = head->next; }
    return total; /* done */
}
void print_message(const char *msg) { printf("message: %s, count=%d\\n", msg, counter++); }

"""
func makeText(mb: Double) -> String {
    var s = ""; while s.utf8.count < Int(mb * 1_000_000) { s += cBlock }; return s
}

/// Same wiring as EditorTabViewController.createNewTab + makeEditorScrollView.
func makeTab() -> (EditorView, TabDocument, SyntaxHighlighter, NSWindow) {
    let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
    scrollView.hasVerticalScroller = true
    let editor = EditorView(frame: NSRect(origin: .zero, size: scrollView.contentSize))
    editor.minSize = NSSize(width: 0, height: scrollView.contentSize.height)
    editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    editor.isVerticallyResizable = true
    editor.autoresizingMask = [.width]
    editor.textContainer?.widthTracksTextView = true
    editor.allowsUndo = true
    scrollView.documentView = editor
    if let ruler = LineNumberRulerView(textView: editor) {
        scrollView.verticalRulerView = ruler; scrollView.hasVerticalRuler = true; scrollView.rulersVisible = true
    }
    let window = NSWindow(contentRect: scrollView.frame, styleMask: [.titled], backing: .buffered, defer: true)
    window.contentView = scrollView
    let doc = TabDocument(); let hl = SyntaxHighlighter()
    hl.tabDocument = doc; editor.textStorage?.delegate = hl; editor.tabDocument = doc
    return (editor, doc, hl, window)
}

// ---- TextKit version check ----
do {
    let tv = EditorView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    print("== TextKit check ==")
    print("  EditorView(frame:) textLayoutManager != nil (TextKit 2)? \(tv.textLayoutManager != nil)")
    let lm = tv.layoutManager
    print("  after touching .layoutManager -> TextKit 2 still? \(tv.textLayoutManager != nil); allowsNonContiguousLayout = \(lm?.allowsNonContiguousLayout ?? false)")
}

// ---- H4: file-open pipeline (main-thread part of loadFile) ----
print("\n== H4: open pipeline on the main thread (mirrors EditorTabViewController.loadFile) ==")
for mb in [1.0, 5.0, 10.0] {
    let content = makeText(mb: mb)
    let (editor, doc, hl, win) = makeTab(); _ = win
    doc.language = .cCpp
    var fullAttrPasses = 0
    let obs = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification,
                                                     object: editor.textStorage, queue: nil) { n in
        let ts = n.object as! NSTextStorage
        if ts.editedMask.contains(.editedAttributes), !ts.editedMask.contains(.editedCharacters),
           ts.editedRange.length >= ts.length - 2 { fullAttrPasses += 1 }
    }
    let t0 = now()
    doc.savedContent = content
    editor.string = content                       // delegate: rebuild index + schedule deferred highlight
    let tSet = ms(t0)
    let t1 = now()
    editor.applyEditorFont(AppTheme.monoFont)
    editor.textColor = NSColor.black
    let tFont = ms(t1)
    let t2 = now()
    hl.highlightAll(in: editor.textStorage!)       // synchronous full highlight
    let tHL = ms(t2)
    let passesBeforeDrain = fullAttrPasses
    let tDeferred = drainMain()                    // the deferred pass scheduled by didProcessEditing
    print(String(format: "  %4.0f MB: string= %7.1f ms | font %6.1f ms | highlightAll %7.1f ms | deferred pass %7.1f ms | TOTAL %7.1f ms",
                 mb, tSet, tFont, tHL, tDeferred, tSet + tFont + tHL + tDeferred))
    print("         full-document highlight passes: \(passesBeforeDrain) synchronous + \(fullAttrPasses - passesBeforeDrain - 0) after runloop turn (font/textColor passes excluded? see note)")
    NotificationCenter.default.removeObserver(obs)
}

// ---- H5: contiguous vs non-contiguous layout: jump to end of document ----
print("\n== H5: layout needed to show the END of the document (Go to line / Find near EOF / Cmd+Down) ==")
for nonContiguous in [false, true] {
    let content = makeText(mb: 10)
    let (editor, _, _, win) = makeTab(); _ = win
    editor.layoutManager!.allowsNonContiguousLayout = nonContiguous
    editor.string = content
    let t = now()
    let len = editor.textStorage!.length
    editor.layoutManager!.ensureLayout(forCharacterRange: NSRange(location: len - 1, length: 1))
    print(String(format: "  10 MB, allowsNonContiguousLayout=%@ : ensureLayout(last char) %8.1f ms", nonContiguous ? "true " : "false", ms(t)))
}

// ---- H6a: keystroke latency: type a char then delete it (typo fix) ----
print("\n== H6a: per-keystroke latency through EditorView (didChangeText -> markDirty) ==")
for mb in [1.0, 10.0, 50.0] {
    let content = makeText(mb: mb)
    let (editor, doc, _, win) = makeTab(); _ = win
    doc.language = .plain
    doc.savedContent = content
    editor.string = content
    _ = drainMain()
    var tIns = 1e9, tDel = 1e9
    for _ in 0..<3 {
        var t = now(); editor.insertText("x", replacementRange: NSRange(location: 500, length: 0)); tIns = min(tIns, ms(t))
        t = now(); editor.insertText("", replacementRange: NSRange(location: 500, length: 1)); tDel = min(tDel, ms(t))
        _ = drainMain()
    }
    print(String(format: "  %4.0f MB: insert 'x' %7.2f ms   |  delete it again (length == saved) %8.2f ms   dirty=%@",
                 mb, tIns, tDel, doc.isDirty ? "true" : "false"))
}

// ---- H6b: Replace All exactly as doReplaceAll does it (one insertText per match) ----
print("\n== H6b: Replace All, one insertText per match (current doReplaceAll loop) ==")
for (repl, label) in [("bar", "same length  foo->bar "), ("fooo", "longer       foo->fooo")] {
    let line = "alpha foo beta gamma delta epsilon\n"      // 1 match per 35 chars
    let content = String(repeating: line, count: 2_000)    // ~70 KB, 2k matches
    let (editor, doc, _, win) = makeTab(); _ = win
    doc.language = .plain; doc.savedContent = content
    editor.string = content
    _ = drainMain()
    let ns = editor.textStorage!.mutableString
    var matches: [NSRange] = []
    var r = ns.range(of: "foo")
    while r.location != NSNotFound { matches.append(r); r = ns.range(of: "foo", range: NSRange(location: NSMaxRange(r), length: ns.length - NSMaxRange(r))) }
    let t = now()
    editor.undoManager?.beginUndoGrouping()
    for m in matches.reversed() { editor.setSelectedRange(m); editor.insertText(repl, replacementRange: m) }
    editor.undoManager?.endUndoGrouping()
    let total = ms(t)
    print(String(format: "  %@ : %d matches in 70 KB -> %8.1f ms  (%.3f ms/match)", label, matches.count, total, total / Double(matches.count)))
}

// ---- H6c: alternative: one edit for the whole Replace All ----
print("\n== H6c: alternative Replace All = build result once, single replaceCharacters ==")
do {
    let line = "alpha foo beta gamma delta epsilon\n"
    let content = String(repeating: line, count: 2_000)
    let (editor, doc, _, win) = makeTab(); _ = win
    doc.language = .plain; doc.savedContent = content
    editor.string = content
    _ = drainMain()
    let t = now()
    let ns = editor.textStorage!.mutableString
    let result = ns.replacingOccurrences(of: "foo", with: "bar")
    let full = NSRange(location: 0, length: ns.length)
    if editor.shouldChangeText(in: full, replacementString: result) {
        editor.textStorage!.replaceCharacters(in: full, with: result)
        editor.didChangeText()
    }
    print(String(format: "  2000 matches in 70 KB -> %8.1f ms (one undo step)", ms(t)))
}
