import AppKit
setvbuf(stdout, nil, _IONBF, 0)
func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func ms(_ t0: UInt64) -> Double { Double(now() - t0) / 1e6 }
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
let fixed = CommandLine.arguments[1] == "patched"
let withRuler = CommandLine.arguments[2] == "ruler"
var content = ""; let mbArg = Double(CommandLine.arguments[3])!
while content.utf8.count < Int(mbArg * 1_000_000) { content += String(repeating: cBlock, count: 100) }
let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
let e = EditorView(frame: NSRect(origin: .zero, size: sv.contentSize))
e.minSize = NSSize(width: 0, height: sv.contentSize.height)
e.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
e.isVerticallyResizable = true; e.autoresizingMask = [.width]; e.textContainer?.widthTracksTextView = true; e.allowsUndo = true
sv.documentView = e
if withRuler, let ruler = LineNumberRulerView(textView: e) { sv.verticalRulerView = ruler; sv.hasVerticalRuler = true; sv.rulersVisible = true }
let w = NSWindow(contentRect: sv.frame, styleMask: [.titled], backing: .buffered, defer: true); w.contentView = sv
_ = e.layoutManager
let doc = TabDocument(); doc.language = .cCpp; e.tabDocument = doc
let hlA = SyntaxHighlighter(), hlB = SyntaxHighlighterFixed(); hlA.tabDocument = doc; hlB.tabDocument = doc
e.textStorage!.delegate = fixed ? (hlB as NSTextStorageDelegate) : hlA
var t = now()
doc.savedContent = content; e.string = content; e.applyEditorFont(AppTheme.monoFont); e.textColor = .black
if fixed { hlB.highlightAll(in: e.textStorage!) } else { hlA.highlightAll(in: e.textStorage!) }
let syncMs = ms(t)
var drain = 0.0
for _ in 0..<6 {
    t = now(); CFRunLoopRunInMode(.defaultMode, 0, false); drain += ms(t)
}
print(String(format: "  %.0f MB %@ (ruler=%@): highlightAll %7.0f ms + deferred runloop work %8.0f ms = %8.0f ms before the UI is free", mbArg, fixed ? "patched" : "current", withRuler ? "yes" : "no", syncMs, drain, syncMs + drain))
