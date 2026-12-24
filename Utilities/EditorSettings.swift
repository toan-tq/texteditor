import AppKit

/// Các lựa chọn cần nhớ giữa những lần chạy.
enum EditorSettings {
    static var store = UserDefaults.standard      // test có thể thay bằng một bản riêng

    private static func value<T>(_ key: String, _ fallback: T) -> T { store.object(forKey: key) as? T ?? fallback }

    static var wordWrap: Bool {
        get { value("wordWrap", true) }
        set { store.set(newValue as Any, forKey: "wordWrap") }
    }

    static var font: NSFont? {
        get {
            guard let name = store.string(forKey: "fontName") else { return nil }
            return NSFont(name: name, size: store.double(forKey: "fontSize"))
        }
        set {
            store.set(newValue?.fontName, forKey: "fontName")
            store.set(Double(newValue?.pointSize ?? 0), forKey: "fontSize")
        }
    }

    // MARK: - Thụt lề

    static var tabWidth: Int {
        get { value("tabWidth", 4) }
        set { store.set(newValue as Any, forKey: "tabWidth") }
    }

    static var insertsSpaces: Bool {
        get { value("insertsSpaces", false) }
        set { store.set(newValue as Any, forKey: "insertsSpaces") }
    }

    /// Một bậc thụt lề: một ký tự tab, hoặc `tabWidth` dấu cách.
    static var indent: String { insertsSpaces ? String(repeating: " ", count: tabWidth) : "\t" }

    // MARK: - Hiển thị

    static var showsMarks: Bool {
        get { value("showsMarks", false) }
        set { store.set(newValue as Any, forKey: "showsMarks") }
    }

    // MARK: - Từ khoá đã dùng trong khung Find

    enum History: String { case find = "findHistory", replace = "replaceHistory" }

    static func history(_ kind: History) -> [String] { value(kind.rawValue, []) }

    /// Từ khoá mới nhất lên đầu, không lặp, giữ 20 cái.
    static func remember(_ text: String, in kind: History) {
        guard !text.isEmpty else { return }
        let others = history(kind).filter { $0 != text }
        store.set(Array(([text] + others).prefix(20)) as Any, forKey: kind.rawValue)
    }
}
