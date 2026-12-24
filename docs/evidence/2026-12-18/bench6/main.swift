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
func makeText(mb: Double) -> String { var s = ""; while s.utf8.count < Int(mb * 1_000_000) { s += String(repeating: cBlock, count: 100) }; return s }

/// Same wiring as makeEditorScrollView, and forced into TextKit 1 the way the app is
/// (the app reads `layoutManager` in drawBackground / the ruler on first draw).
func makeEditor() -> (EditorView, NSWindow) {
    let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
    sv.hasVerticalScroller = true
    let e = EditorView(frame: NSRect(origin: .zero, size: sv.contentSize))
    e.minSize = NSSize(width: 0, height: sv.contentSize.height)
    e.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    e.isVerticallyResizable = true; e.autoresizingMask = [.width]; e.textContainer?.widthTracksTextView = true
    e.allowsUndo = true
    sv.documentView = e
    if let ruler = LineNumberRulerView(textView: e) { sv.verticalRulerView = ruler; sv.hasVerticalRuler = true; sv.rulersVisible = true }
    let w = NSWindow(contentRect: sv.frame, styleMask: [.titled], backing: .buffered, defer: true)
    w.contentView = sv
    _ = e.layoutManager                    // -> TextKit 1, like the running app
    precondition(e.textLayoutManager == nil)
    return (e, w)
}

let which = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "all"

if which == "all" || which == "key" {
print("== T1. Keystroke latency, TextKit 1 (as in the app) ==")
for mb in [1.0, 10.0, 50.0] where true {
    autoreleasepool {
    let content = makeText(mb: mb)
    let (e, w) = makeEditor(); _ = w
    let doc = TabDocument(); doc.language = .plain; e.tabDocument = doc
    let hl = SyntaxHighlighter(); hl.tabDocument = doc; e.textStorage!.delegate = hl
    doc.savedContent = content
    e.string = content
    hl.highlightAll(in: e.textStorage!)
    _ = drainMain()
    var ins = 1e9, del = 1e9
    for _ in 0..<3 {
        var t = now(); e.insertText("x", replacementRange: NSRange(location: 500, length: 0)); _ = drainMain(); ins = min(ins, ms(t))
        t = now(); e.insertText("", replacementRange: NSRange(location: 500, length: 1)); _ = drainMain(); del = min(del, ms(t))
    }
    print(String(format: "  %4.0f MB plain text: insert 'x' %8.2f ms | delete it again (length == saved) %8.2f ms   dirty=%@", mb, ins, del, doc.isDirty ? "true" : "false"))
    }
}
}

if which == "all" || which == "replace" {
print("\n== T2. Replace All, TextKit 1: one insertText per match (current) vs one edit ==")
let line = "alpha foo beta gamma delta epsilon\n"
for (repl, label) in [("bar", "same length foo->bar "), ("fooo", "longer      foo->fooo")] {
    autoreleasepool {
    let content = String(repeating: line, count: 2_000)   // 70 KB, 2,000 matches
    let (e, w) = makeEditor(); _ = w
    let doc = TabDocument(); doc.language = .plain; e.tabDocument = doc
    let hl = SyntaxHighlighter(); hl.tabDocument = doc; e.textStorage!.delegate = hl
    doc.savedContent = content; e.string = content; _ = drainMain()
    let ns = e.textStorage!.mutableString
    var matches: [NSRange] = []
    var r = ns.range(of: "foo")
    while r.location != NSNotFound { matches.append(r); r = ns.range(of: "foo", range: NSRange(location: NSMaxRange(r), length: ns.length - NSMaxRange(r))) }
    let t = now()
    e.undoManager?.beginUndoGrouping()
    for m in matches.reversed() { e.setSelectedRange(m); e.insertText(repl, replacementRange: m) }
    e.undoManager?.endUndoGrouping()
    let loop = ms(t) + drainMain()
    print(String(format: "  %@: %d matches / 70 KB -> current loop %8.1f ms", label, matches.count, loop))
    }
}
autoreleasepool {
    let content = String(repeating: line, count: 2_000)
    let (e, w) = makeEditor(); _ = w
    let doc = TabDocument(); doc.language = .plain; e.tabDocument = doc
    let hl = SyntaxHighlighter(); hl.tabDocument = doc; e.textStorage!.delegate = hl
    doc.savedContent = content; e.string = content; _ = drainMain()
    let ns = e.textStorage!.mutableString
    var matches: [NSRange] = []
    var r = ns.range(of: "foo")
    while r.location != NSNotFound { matches.append(r); r = ns.range(of: "foo", range: NSRange(location: NSMaxRange(r), length: ns.length - NSMaxRange(r))) }
    let t = now()
    let strings = Array(repeating: "bar", count: matches.count)
    if e.shouldChangeText(inRanges: matches.map { NSValue(range: $0) }, replacementStrings: strings) {
        e.textStorage!.beginEditing()
        for m in matches.reversed() { e.textStorage!.replaceCharacters(in: m, with: "bar") }
        e.textStorage!.endEditing()
        e.didChangeText()
    }
    let one = ms(t) + drainMain()
    print(String(format: "  alternative (shouldChangeText(inRanges:) + beginEditing/endEditing): %d matches -> %8.1f ms, result ok=%@, canUndo=%@",
                 matches.count, one, (e.string as NSString).range(of: "foo").location == NSNotFound ? "true" : "false",
                 (e.undoManager?.canUndo ?? false) ? "true" : "false"))
}
}

if which == "all" || which == "hl" {
print("\n== T3. Open pipeline + re-highlight, TextKit 1: current vs patched (setAttributes) ==")
for mb in [1.0, 2.0, 5.0] {
    let content = makeText(mb: mb)
    for fixed in [false, true] {
        autoreleasepool {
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
        let t2 = now()
        if fixed { hlB.highlightAll(in: e.textStorage!) } else { hlA.highlightAll(in: e.textStorage!) }
        let rehl = ms(t2)
        print(String(format: "  %3.0f MB %@: open sync %7.0f ms + deferred pass %8.0f ms | re-highlight already-coloured doc %8.0f ms",
                     mb, fixed ? "patched" : "current", sync, deferred, rehl))
        }
    }
}
}
