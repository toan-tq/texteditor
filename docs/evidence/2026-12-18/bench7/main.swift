import AppKit
setvbuf(stdout, nil, _IONBF, 0)
func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func ms(_ t0: UInt64) -> Double { Double(now() - t0) / 1e6 }
func drainMain() { for _ in 0..<5 { CFRunLoopRunInMode(.defaultMode, 0, false) } }
let line = "int value = compute(a, b); // some comment text here\n"
var content = ""; while content.utf8.count < 50_000_000 { content += String(repeating: line, count: 1000) }
for nonContig in [false, true] {
    autoreleasepool {
    let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
    let e = EditorView(frame: NSRect(origin: .zero, size: sv.contentSize))
    e.isVerticallyResizable = true; e.autoresizingMask = [.width]; e.textContainer?.widthTracksTextView = true; e.allowsUndo = true
    sv.documentView = e
    let w = NSWindow(contentRect: sv.frame, styleMask: [.titled], backing: .buffered, defer: true); w.contentView = sv
    e.layoutManager!.allowsNonContiguousLayout = nonContig       // also forces TextKit 1
    let doc = TabDocument(); doc.language = .plain; e.tabDocument = doc
    let hl = SyntaxHighlighter(); hl.tabDocument = doc; e.textStorage!.delegate = hl
    doc.savedContent = "unrelated"           // keep markDirty on its O(1) path
    e.string = content
    drainMain()
    var call = 1e9, idle = 1e9
    for _ in 0..<3 {
        var t = now(); e.insertText("x", replacementRange: NSRange(location: 500, length: 0)); call = min(call, ms(t))
        t = now(); drainMain(); idle = min(idle, ms(t))
    }
    print(String(format: "  50 MB, allowsNonContiguousLayout=%@: insertText call %7.2f ms + next runloop turns %7.2f ms",
                 nonContig ? "true " : "false", call, idle))
    }
}
