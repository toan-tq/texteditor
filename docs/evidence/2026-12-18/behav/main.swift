import AppKit
setvbuf(stdout, nil, _IONBF, 0)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func lineStart(_ s: NSString, _ line: Int) -> Int {
    var l = 0, i = 0
    while l < line && i < s.length { if s.character(at: i) == 10 { l += 1 }; i += 1 }
    return i
}
func lineOf(_ s: NSString, _ off: Int) -> Int { s.lineNumber(at: off) }

// ---------------- A. Find Next semantics ----------------
print("== A. Find Next / Find Previous semantics ==")
do {
    let wc = MainWindowController()
    wc.window?.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    let vc = wc.editorTabVC; _ = vc.view
    let editor = vc.activeEditor!
    var lines: [String] = []
    for i in 0..<200 { lines.append(i % 50 == 10 ? "line \(i) has foo here" : "line \(i) plain text") }
    editor.string = lines.joined(separator: "\n")          // 'foo' on lines 10, 60, 110, 160 (0-based)
    let ns = editor.string as NSString
    let panel = FindPanelController(withReplace: false)

    // A1: caret at start of line 62 -> nearest 'foo' is the one BEHIND it (line 60).
    editor.setSelectedRange(NSRange(location: lineStart(ns, 62), length: 0))
    vc.findPanel(panel, findNext: "foo", options: FindOptions())
    pump(0.3)
    var sel = editor.selectedRange()
    print("  A1 caret on line 62, first Find Next selected line \(lineOf(ns, sel.location)) (an editor would pick line 110)")

    // A2: now move the caret far down and press Find Next again.
    editor.setSelectedRange(NSRange(location: lineStart(ns, 150), length: 0))
    vc.findPanel(panel, findNext: "foo", options: FindOptions())
    pump(0.3)
    sel = editor.selectedRange()
    print("  A2 caret moved to line 150, Find Next selected line \(lineOf(ns, sel.location)) (an editor would pick line 160)")
}

// ---------------- B. Typing in the editor while the Find panel is open ----------------
print("\n== B. Typing in the editor while the Find panel is open ==")
do {
    let wc = MainWindowController()
    wc.window?.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    let vc = wc.editorTabVC; _ = vc.view
    let editor = vc.activeEditor!
    editor.string = "first foo line\nsecond line\nthird line where I am typing\nfourth foo line\n"
    // select 'foo' so the panel is prefilled with it, then open the panel (as Cmd+F does)
    let ns0 = editor.string as NSString
    editor.setSelectedRange(ns0.range(of: "foo"))
    vc.showFindPanel(nil)
    for w in NSApp.windows where w is NSPanel { (w as! NSPanel).hidesOnDeactivate = false; w.setFrameOrigin(NSPoint(x: -30000, y: -29000)); w.orderFront(nil) }
    pump(0.5)
    let panelVisible = NSApp.windows.contains { $0 is NSPanel && $0.isVisible }
    print("  find panel visible: \(panelVisible)")
    // user clicks into line 3 and types "abc"
    let typeAt = (editor.string as NSString).range(of: "typing").location
    editor.setSelectedRange(NSRange(location: typeAt, length: 0))
    for ch in ["a", "b", "c"] { editor.insertText(ch, replacementRange: editor.selectedRange()) }
    let caretAfterTyping = editor.selectedRange()
    print("  right after typing: selection = \(caretAfterTyping)  (caret, length 0)")
    pump(0.6)   // user pauses 0.6 s
    let after = editor.selectedRange()
    let selText = (editor.string as NSString).substring(with: after)
    print("  0.6 s later:        selection = \(after) text=\"\(selText)\"")
    // user types one more character
    editor.insertText("Z", replacementRange: editor.selectedRange())
    print("  after typing 'Z' the document is:\n" + (editor.string as String).split(separator: "\n").map { "      | " + $0 }.joined(separator: "\n"))
}

// ---------------- C. Single Replace vs Replace All with a lookaround regex ----------------
print("\n== C. Replace (single) vs Replace All, regex with lookbehind (?<=a)b -> X ==")
do {
    let wc = MainWindowController()
    wc.window?.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    let vc = wc.editorTabVC; _ = vc.view
    let editor = vc.activeEditor!
    let panel = FindPanelController(withReplace: true)
    var opts = FindOptions(); opts.useRegex = true
    editor.string = "ab cb ab"
    editor.setSelectedRange(NSRange(location: 0, length: 0))
    vc.findPanel(panel, replace: "(?<=a)b", with: "X", options: opts)   // 1st click: finds + selects
    pump(0.3)
    vc.findPanel(panel, replace: "(?<=a)b", with: "X", options: opts)   // 2nd click: replaces
    pump(0.3)
    print("  after single Replace : \"\(editor.string)\"   (expected \"aX cb ab\")")
    editor.string = "ab cb ab"
    vc.findPanel(panel, replaceAll: "(?<=a)b", with: "X", options: opts)
    pump(0.3)
    print("  after Replace All    : \"\(editor.string)\"   (expected \"aX cb aX\")")
}

// ---------------- D. Undo after the buffer is swapped (what loadFile does) ----------------
print("\n== D. Undo stack survives a programmatic buffer swap (loadFile path) ==")
do {
    let wc = MainWindowController()
    wc.window?.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    let vc = wc.editorTabVC; _ = vc.view
    let editor = vc.activeEditor!
    editor.string = "0123456789\n"
    editor.setSelectedRange(NSRange(location: 5, length: 0))
    editor.insertText("HELLO", replacementRange: NSRange(location: 5, length: 0))   // a user edit
    editor.breakUndoCoalescing()
    print("  before swap: \"\(editor.string.replacingOccurrences(of: "\n", with: "\\n"))\" canUndo=\(editor.undoManager?.canUndo ?? false)")
    editor.string = "The file was rewritten on disk by Replace in Files\n"   // what loadFile assigns
    print("  after swap : canUndo=\(editor.undoManager?.canUndo ?? false)")
    editor.undoManager?.undo()
    print("  after Cmd+Z: \"\(editor.string.replacingOccurrences(of: "\n", with: "\\n"))\"")
}

// ---------------- E. Find in Files filters ----------------
print("\n== E. Find in Files (FileSearchService) filters ==")
let root = URL(fileURLWithPath: CommandLine.arguments[1])
func run(_ folder: URL, exclude: String, label: String) {
    var rows: [DirSearchResult] = []; var done = false; var summary = FileSearchService.Summary()
    let req = FileSearchService.Request(needle: "needle", replacement: nil, folder: folder,
                                        fileTypes: "*", exclude: exclude, options: FileSearchService.Options())
    FileSearchService.shared.start(req, onBatch: { rows += $0 }, onProgress: { _ in },
                                   onFinish: { summary = $0; done = true })
    while !done { pump(0.05) }
    let files = Set(rows.map { $0.fileURL.path.replacingOccurrences(of: root.resolvingSymlinksInPath().path + "/", with: "") }).sorted()
    print("  [\(label)] failure=\(summary.failure ?? "nil") matches=\(summary.matches) files=\(files)")
}
let nodePreset = "node_modules;dist;build;.next;coverage;*.min.js;*.map;package-lock.json;yarn.lock"
let cppPreset  = "build;out;tests;CMakeFiles;*.o;*.obj;*.a;*.lib;*.so;*.dylib;*.dll;*.exe;*.moc;*.qrc;moc_*;ui_*;qrc_*"
run(root, exclude: "", label: "no exclude      ")
run(root, exclude: nodePreset, label: "Node.js preset  ")
run(root, exclude: cppPreset, label: "default C++/Qt  ")
run(URL(fileURLWithPath: "/no/such/folder"), exclude: "", label: "missing folder  ")
run(URL(fileURLWithPath: "~/Documents"), exclude: "", label: "tilde path      ")
exit(0)
