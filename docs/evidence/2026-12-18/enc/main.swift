import AppKit
setvbuf(stdout, nil, _IONBF, 0)
let dir = URL(fileURLWithPath: CommandLine.arguments[1])

print("== F. Decoding non-UTF-8 files ==")
// Windows-1252 text with smart quotes and a euro sign: “Hello” – 5€
let cp1252: [UInt8] = [0x93] + Array("Hello".utf8) + [0x94, 0x20, 0x96, 0x20, 0x35, 0x80]
if let r = try? FileService.decode(Data(cp1252)) {
    let scalars = r.text.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
    print("  Windows-1252 bytes decoded as \(r.encoding.displayName): \(scalars)")
    print("  correct would be: “Hello” – 5€  (U+201C … U+201D U+2013 U+20AC)")
}
// Vietnamese in Windows-1258 ("Việt" = V i 0xEA 0xF2 t  -> ê + combining dot below)
let cp1258: [UInt8] = [0x56, 0x69, 0xEA, 0xF2, 0x74]
if let r = try? FileService.decode(Data(cp1258)) { print("  Windows-1258 \"Việt\" decoded as \(r.encoding.displayName): \"\(r.text)\"") }
// Shift-JIS "日本" = 93 FA 96 7B
let sjis: [UInt8] = [0x93, 0xFA, 0x96, 0x7B]
if let r = try? FileService.decode(Data(sjis)) { print("  Shift-JIS \"日本\" decoded as \(r.encoding.displayName): \"\(r.text)\"") }

print("\n== G. Saving an ISO-8859-1 document after typing Vietnamese ==")
do {
    _ = try FileService.shared.saveFile(content: "Xin chào Việt Nam", to: dir.appendingPathComponent("latin1.txt"), encoding: .isoLatin1)
    print("  saved OK")
} catch { print("  save threw: \(error.localizedDescription)") }

print("\n== H. Mixed line endings round trip (open + save without editing) ==")
let mixed = dir.appendingPathComponent("mixed.txt")
try! Data("a\r\nb\r\nc\nd\r\n".utf8).write(to: mixed)
let read = try! FileService.shared.readFile(at: mixed)
try! FileService.shared.saveFile(content: read.content, to: mixed, lineEnding: read.lineEnding, encoding: read.encoding, hasBOM: read.hasBOM)
let after = try! Data(contentsOf: mixed)
print("  before: 61 0d 0a 62 0d 0a 63 0a 64 0d 0a")
print("  after : " + after.map { String(format: "%02x", $0) }.joined(separator: " "))

print("\n== I. Dark Mode contrast of hard-coded colours ==")
func rgb(_ c: NSColor, _ a: NSAppearance) -> (Double, Double, Double, Double) {
    var out = (0.0, 0.0, 0.0, 1.0)
    a.performAsCurrentDrawingAppearance {
        let s = c.usingColorSpace(.sRGB)!
        out = (Double(s.redComponent), Double(s.greenComponent), Double(s.blueComponent), Double(s.alphaComponent))
    }
    return out
}
func lum(_ c: (Double, Double, Double)) -> Double {
    func ch(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    return 0.2126 * ch(c.0) + 0.7152 * ch(c.1) + 0.0722 * ch(c.2)
}
func contrast(fg: NSColor, bg: NSColor, _ a: NSAppearance) -> Double {
    let f = rgb(fg, a), b = rgb(bg, a)
    let blended = (f.0 * f.3 + b.0 * (1 - f.3), f.1 * f.3 + b.1 * (1 - f.3), f.2 * f.3 + b.2 * (1 - f.3))
    let l1 = lum(blended), l2 = lum((b.0, b.1, b.2))
    return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
}
let dark = NSAppearance(named: .darkAqua)!, light = NSAppearance(named: .aqua)!
let pairs: [(String, NSColor, NSColor)] = [
    ("Status bar text (secondaryLabel on AppTheme.statusBg)", .secondaryLabelColor, AppTheme.statusBg),
    ("Unselected tab title (secondaryLabel on white 0.88)", .secondaryLabelColor, NSColor(white: 0.88, alpha: 1)),
    ("Find Results header (secondaryLabel on AppTheme.lineNumBg)", .secondaryLabelColor, AppTheme.lineNumBg),
]
for (name, fg, bg) in pairs {
    print(String(format: "  %-60@ light %.2f:1   dark %.2f:1", name as NSString, contrast(fg: fg, bg: bg, light), contrast(fg: fg, bg: bg, dark)))
}
print("  (WCAG minimum for normal text is 4.5:1)")
