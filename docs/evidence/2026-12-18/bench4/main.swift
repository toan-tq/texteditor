import AppKit
setvbuf(stdout, nil, _IONBF, 0)
func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func ms(_ t0: UInt64) -> Double { Double(now() - t0) / 1e6 }
func drainMain() -> Double { let t = now(); for _ in 0..<5 { CFRunLoopRunInMode(.defaultMode, 0, false) }; return ms(t) }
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
func makeText(mb: Double) -> String { var s = ""; while s.utf8.count < Int(mb * 1_000_000) { s += cBlock }; return s }

func makeEditor() -> (EditorView, NSWindow) {
    let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
    let e = EditorView(frame: NSRect(origin: .zero, size: sv.contentSize))
    e.isVerticallyResizable = true; e.autoresizingMask = [.width]; e.textContainer?.widthTracksTextView = true
    e.allowsUndo = true
    sv.documentView = e
    let w = NSWindow(contentRect: sv.frame, styleMask: [.titled], backing: .buffered, defer: true)
    w.contentView = sv
    return (e, w)
}

print("== J. Same open pipeline, current SyntaxHighlighter vs. patched (setAttributes) ==")
for mb in [1.0, 2.0, 5.0] {
    let content = makeText(mb: mb)
    for fixed in [false, true] {
        let (e, w) = makeEditor(); _ = w
        let doc = TabDocument(); doc.language = .cCpp; e.tabDocument = doc
        let hlA = SyntaxHighlighter(), hlB = SyntaxHighlighterFixed()
        hlA.tabDocument = doc; hlB.tabDocument = doc
        e.textStorage!.delegate = fixed ? (hlB as NSTextStorageDelegate) : hlA
        let t0 = now()
        doc.savedContent = content
        e.string = content
        e.applyEditorFont(AppTheme.monoFont); e.textColor = .black
        if fixed { hlB.highlightAll(in: e.textStorage!) } else { hlA.highlightAll(in: e.textStorage!) }
        let sync = ms(t0)
        let deferred = drainMain()
        // a later keystroke in the middle of the highlighted file (insert + deferred one-line highlight)
        let mid = e.textStorage!.length / 2
        var key = 1e9
        for _ in 0..<3 {
            let t = now()
            e.insertText("x", replacementRange: NSRange(location: mid, length: 0))
            _ = drainMain()
            key = min(key, ms(t))
        }
        // re-highlight the whole (already highlighted) document, as View > Font does for every tab
        let t2 = now()
        if fixed { hlB.highlightAll(in: e.textStorage!) } else { hlA.highlightAll(in: e.textStorage!) }
        let rehl = ms(t2)
        print(String(format: "  %3.0f MB %@: open sync %7.0f ms + deferred %8.0f ms | keystroke %6.1f ms | re-highlight (font change) %8.0f ms",
                     mb, fixed ? "patched" : "current", sync, deferred, key, rehl))
    }
}

print("\n== K. Line-index upkeep per keystroke near the top of a large file (TabDocument.updateLineStartOffsets) ==")
for mb in [10.0, 50.0] {
    let content = makeText(mb: mb)
    let ts = NSTextStorage(string: content)
    let doc = TabDocument(); doc.language = .cCpp
    doc.rebuildLineIndex(from: ts.mutableString as NSString)
    doc.blockCommentLineStarts = Array(repeating: false, count: doc.lineStartOffsets.count)
    var tChar = 1e9, tNL = 1e9
    for _ in 0..<5 {
        ts.replaceCharacters(in: NSRange(location: 10, length: 0), with: "x")
        var t = now()
        doc.updateLineStartOffsets(editedRange: NSRange(location: 10, length: 1), delta: 1, newText: ts.mutableString as NSString)
        tChar = min(tChar, ms(t))
        ts.replaceCharacters(in: NSRange(location: 10, length: 0), with: "\n")
        t = now()
        doc.updateLineStartOffsets(editedRange: NSRange(location: 10, length: 1), delta: 1, newText: ts.mutableString as NSString)
        tNL = min(tNL, ms(t))
    }
    print(String(format: "  %3.0f MB (%d lines): type a char %.2f ms | press Enter %.2f ms", mb, doc.lineStartOffsets.count, tChar, tNL))
}

print("\n== L. Crash-recovery hashing cost (CrashRecoveryService: snap.content.hashValue, every 10 s per dirty tab) ==")
for mb in [10.0, 50.0] {
    let (e, w) = makeEditor(); _ = w
    e.string = makeText(mb: mb)
    e.insertText("x", replacementRange: NSRange(location: 5, length: 0))
    let snap = e.string
    let t = now(); let h = snap.hashValue; let el = ms(t)
    print(String(format: "  %3.0f MB dirty tab: hashValue %7.0f ms of CPU (background thread)", mb, el)); if h == 0 { print("") }
}
