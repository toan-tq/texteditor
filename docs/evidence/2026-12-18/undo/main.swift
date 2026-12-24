import AppKit
setvbuf(stdout, nil, _IONBF, 0)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func show(_ e: NSTextView) -> String { "\"" + e.string.trimmingCharacters(in: .newlines) + "\"" }

func makeTwoTabs() -> (EditorTabViewController, EditorView, EditorView, MainWindowController) {
    let wc = MainWindowController()
    wc.window?.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    let vc = wc.editorTabVC; _ = vc.view
    let a = vc.activeEditor!
    a.string = "Tab A original text\n"
    vc.createNewTab()
    let b = vc.activeEditor!
    b.string = "Tab B original text\n"
    return (vc, a, b, wc)
}

print("== U1. Which undo manager does each tab use while it is active? ==")
do {
    let (vc, a, b, wc) = makeTwoTabs(); _ = wc
    vc.activateTab(at: 0); let ua = a.undoManager
    vc.activateTab(at: 1); let ub = b.undoManager
    print("  tab A's manager === tab B's manager: \(ua === ub)   (window's own manager: \(ua === wc.window?.undoManager))")
    vc.activateTab(at: 0)
    print("  hidden tab B's undoManager while A is active: \(b.undoManager == nil ? "nil" : "non-nil")")
}

print("\n== U2. Cmd+Z in tab B after editing tab A ==")
do {
    let (vc, a, b, wc) = makeTwoTabs(); _ = wc
    vc.activateTab(at: 0)
    a.insertText(" EDITED", replacementRange: NSRange(location: 3, length: 0)); a.breakUndoCoalescing()
    print("  tab A after edit: \(show(a))")
    vc.activateTab(at: 1)
    b.undoManager?.undo()           // Edit > Undo while tab B is the active tab
    print("  after Cmd+Z in tab B -> tab A: \(show(a))   tab B: \(show(b))")
}

print("\n== U3. Reloading the ACTIVE tab wipes the undo history of the other tabs ==")
do {
    let (vc, a, b, wc) = makeTwoTabs(); _ = wc
    vc.activateTab(at: 0)
    a.insertText(" EDITED", replacementRange: NSRange(location: 3, length: 0)); a.breakUndoCoalescing()
    vc.activateTab(at: 1)
    b.undoManager?.removeAllActions()          // reloadFromDisk(index: active) line 782
    vc.activateTab(at: 0)
    print("  tab A canUndo after tab B was reloaded: \(a.undoManager?.canUndo ?? false)   (was true before)")
}

print("\n== U4. Reloading a BACKGROUND tab does not clear its undo actions ==")
do {
    let (vc, a, b, wc) = makeTwoTabs(); _ = wc
    vc.activateTab(at: 0)
    a.string = "0123456789\n"
    a.insertText("HELLO", replacementRange: NSRange(location: 5, length: 0)); a.breakUndoCoalescing()
    vc.activateTab(at: 1)                       // user looks at tab B; tab A's file changes on disk
    a.undoManager?.removeAllActions()          // reloadFromDisk(tab A): a.undoManager is nil here -> no-op
    a.string = "The file was changed by another program\n"
    vc.activateTab(at: 0)
    a.undoManager?.undo()
    print("  tab A after Cmd+Z: \(show(a))")
    _ = b
}

print("\n== M. Markdown strikethrough is never cleared ==")
do {
    let ts = NSTextStorage(string: "~~gone~~ text\n")
    let doc = TabDocument(); doc.language = .markdown
    doc.rebuildLineIndex(from: ts.string)
    let hl = SyntaxHighlighter(); hl.tabDocument = doc; ts.delegate = hl
    hl.highlightAll(in: ts)
    ts.replaceCharacters(in: NSRange(location: 6, length: 2), with: "")   // user deletes the closing ~~
    hl.highlightAll(in: ts)
    let s = ts.attribute(.strikethroughStyle, at: 3, effectiveRange: nil)
    print("  text now \"~~gone text\" -> strikethrough still on 'o': \(s != nil)")
}

print("\n== N. Shift loop of updateLineStartOffsets: current loop vs unsafe buffer ==")
final class Holder { var a: [Int] = Array(0..<1_252_862) }
let h = Holder()
var t = DispatchTime.now().uptimeNanoseconds
for _ in 0..<5 { for i in 1..<h.a.count { h.a[i] += 1 } }
print(String(format: "  class-property loop (as in TabDocument): %.2f ms per keystroke", Double(DispatchTime.now().uptimeNanoseconds - t) / 5e6))
t = DispatchTime.now().uptimeNanoseconds
for _ in 0..<5 { h.a.withUnsafeMutableBufferPointer { p in for i in 1..<p.count { p[i] += 1 } } }
print(String(format: "  withUnsafeMutableBufferPointer:          %.2f ms per keystroke", Double(DispatchTime.now().uptimeNanoseconds - t) / 5e6))
exit(0)
