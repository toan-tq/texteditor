import AppKit
func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func ms(_ t0: UInt64) -> Double { Double(now() - t0) / 1e6 }

print("== Is NSTextView.string a snapshot or a live view? ==")
let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
tv.string = "hello world"
let snapshot = tv.string                 // what CrashRecoveryService captures
tv.textStorage!.replaceCharacters(in: NSRange(location: 0, length: 5), with: "HELLO")
print("  snapshot after later edit: \"\(snapshot)\"  (live view if it shows HELLO)")
let copied = String(tv.string.utf16.map { Character(UnicodeScalar($0)!) })
_ = copied

print("\n== markDirty equal-length compare, realistic: savedContent is a separate native String ==")
let block = String(repeating: "int value = compute(a, b); // comment xyz\n", count: 1)
for mb in [1, 10, 50] {
    var text = ""
    while text.utf8.count < mb * 1_000_000 { text += block }
    let saved = String(decoding: Array(text.utf8), as: UTF8.self)   // distinct native buffer, like FileService output
    let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    editor.string = text
    // simulate: user typed one char then deleted it -> content equals saved again
    editor.textStorage!.replaceCharacters(in: NSRange(location: 10, length: 0), with: "x")
    editor.textStorage!.replaceCharacters(in: NSRange(location: 10, length: 1), with: "")
    var best = 1e9; var eq = false
    for _ in 0..<3 {
        let t = now()
        let cur = editor.string as NSString
        let s = saved as NSString
        eq = cur.length == s.length && editor.string == saved      // exact code of EditorView.markDirty
        best = min(best, ms(t))
    }
    print(String(format: "  %2d MB  equal-content compare: %8.2f ms  (equal=%@)", mb, best, eq ? "true" : "false"))

    // same length but different last char (e.g. replace one char at end)
    editor.textStorage!.replaceCharacters(in: NSRange(location: editor.textStorage!.length - 2, length: 1), with: "Q")
    best = 1e9
    for _ in 0..<3 {
        let t = now()
        let cur = editor.string as NSString
        let s = saved as NSString
        eq = cur.length == s.length && editor.string == saved
        best = min(best, ms(t))
    }
    print(String(format: "  %2d MB  diff-at-end compare:   %8.2f ms  (equal=%@)", mb, best, eq ? "true" : "false"))

    // first access of (saved as NSString).length on a fresh native string (UTF-16 count)
    let fresh = String(decoding: Array(text.utf8), as: UTF8.self)
    let t2 = now(); let l = (fresh as NSString).length; let first = ms(t2)
    let t3 = now(); let l2 = (fresh as NSString).length; let second = ms(t3)
    print(String(format: "  %2d MB  (savedContent as NSString).length first call %.2f ms, second %.2f ms", mb, first, second))
    if l != l2 { print("?") }
}
