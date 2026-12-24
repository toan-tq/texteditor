import AppKit

// ---------- helpers ----------
func ms(_ t0: UInt64) -> Double { Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6 }
func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func time(_ label: String, repeats: Int = 1, _ body: () -> Void) -> Double {
    var best = Double.greatestFiniteMagnitude
    for _ in 0..<repeats { let t = now(); body(); best = min(best, ms(t)) }
    print(String(format: "  %-62@ %9.2f ms", label as NSString, best))
    return best
}
let cBlock = """
/* Copyright header block comment
 * spanning several lines */
#include <stdio.h>
#include <stdlib.h>

static int counter = 0;   // a global

typedef struct node {
    int value;
    struct node *next;
} node_t;

int sum_list(const node_t *head) {
    int total = 0;
    while (head != NULL) {
        total += head->value * 2 + 0x1F;
        head = head->next;
    }
    return total; /* done */
}

void print_message(const char *msg) {
    printf("message: %s, count=%d\\n", msg, counter++);
}

"""
func makeText(mb: Double) -> String {
    let target = Int(mb * 1_000_000)
    var s = ""
    s.reserveCapacity(target + cBlock.utf8.count)
    while s.utf8.count < target { s += cBlock }
    return s
}

let args = CommandLine.arguments
let sizes: [Double] = [1, 10, 50]

print("== H1: NSTextView.string access cost (Swift bridging) ==")
for mb in sizes {
    let text = makeText(mb: mb)
    let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    tv.string = text
    var sink = 0
    print(" doc \(Int(mb)) MB")
    _ = time("textView.string (as NSString).length", repeats: 5) { sink &+= (tv.string as NSString).length }
    _ = time("textView.textStorage!.length", repeats: 5) { sink &+= tv.textStorage!.length }
    _ = time("textView.textStorage!.mutableString.length", repeats: 5) { sink &+= tv.textStorage!.mutableString.length }
    if sink == 42 { print(sink) }
}

print("\n== H2: dirty check when lengths are equal (EditorView.markDirty) ==")
for mb in sizes {
    let text = makeText(mb: mb)
    let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    tv.string = text
    let saved = text   // like doc.savedContent
    var eq = false
    print(" doc \(Int(mb)) MB")
    _ = time("current code: len check + (tv.string == savedContent)", repeats: 3) {
        let cur = tv.string as NSString
        let s = saved as NSString
        eq = cur.length == s.length && tv.string == saved
    }
    let savedNS = NSString(string: saved)
    _ = time("NSString isEqual(to:) on storage vs NSString copy", repeats: 3) {
        eq = tv.textStorage!.mutableString.isEqual(to: savedNS as String)
    }
    if !eq { print("  (unexpected: not equal)") }
}

print("\n== H3: TabDocument.rebuildLineIndex (character(at:) per char) ==")
for mb in sizes {
    let text = makeText(mb: mb)
    let ts = NSTextStorage(string: text)
    let ns = ts.mutableString as NSString
    let doc = TabDocument()
    print(" doc \(Int(mb)) MB")
    _ = time("current rebuildLineIndex(from: NSString)", repeats: 3) { doc.rebuildLineIndex(from: ns) }
    var offsets: [Int] = []
    _ = time("alternative: getCharacters into 64K buffer chunks", repeats: 3) {
        offsets = [0]; offsets.reserveCapacity(ns.length / 40)
        let n = ns.length; let chunk = 65536
        var buf = [unichar](repeating: 0, count: chunk)
        var base = 0
        while base < n {
            let len = min(chunk, n - base)
            buf.withUnsafeMutableBufferPointer { p in
                ns.getCharacters(p.baseAddress!, range: NSRange(location: base, length: len))
                for i in 0..<len where p[i] == 0x0A { offsets.append(base + i + 1) }
            }
            base += len
        }
    }
    if offsets != doc.lineStartOffsets { print("  MISMATCH") }
}

print("\n== H8: LineNumberRulerView.lineStart() backward walk on one long line ==")
for mb in [1.0, 10.0] {
    let line = String(repeating: "abcdefghij", count: Int(mb * 100_000)) + "\n"
    let ts = NSTextStorage(string: line)
    let text = ts.string as NSString
    let start = text.length - 2
    _ = time("lineStart walk from end of a \(Int(mb)) MB line (per ruler redraw)", repeats: 3) {
        var i = start
        while i > 0 && text.character(at: i - 1) != 10 { i -= 1 }
        if i == 12345 { print(i) }
    }
}
