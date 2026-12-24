import Foundation

/// Language definitions ported from Java SyntaxHighlighter.java.
/// Each case carries its own keyword set, type set, and comment-style flags.
enum SyntaxLanguage: String, CaseIterable {
    case cCpp
    case java
    case python
    case javascript
    case typescript
    case go
    case rust
    case bash
    case markdown
    case plain
    case csharp, swift, kotlin, php, ruby
    case sql, json, config, html, xml, css, scss

    // MARK: - Detection

    private static let byExtension: [SyntaxLanguage: String] = [
        .cCpp: "c h cpp cc cxx hpp hxx m mm", .csharp: "cs", .java: "java", .kotlin: "kt kts", .swift: "swift",
        .javascript: "js jsx mjs cjs", .typescript: "ts tsx mts cts", .python: "py pyw pyi", .ruby: "rb rake gemspec",
        .php: "php phtml", .go: "go", .rust: "rs", .bash: "sh bash zsh ksh fish command", .sql: "sql",
        .json: "json jsonc webmanifest", .markdown: "md markdown", .css: "css", .scss: "scss less",
        .html: "html htm xhtml vue svelte jsp asp aspx", .xml: "xml svg plist xsd xsl xslt xaml csproj storyboard xib",
        .config: "yml yaml toml ini cfg conf properties env",
    ]
    private static let byName: [SyntaxLanguage: String] = [
        .bash: ".bashrc .bash_profile .zshrc .zprofile .profile dockerfile makefile",
        .ruby: "gemfile rakefile podfile", .config: ".env .gitignore .gitconfig .editorconfig .npmrc",
    ]
    private static func lookupTable(_ lists: [SyntaxLanguage: String]) -> [String: SyntaxLanguage] {
        var table: [String: SyntaxLanguage] = [:]
        for (language, list) in lists { for key in words(list) { table[key] = language } }
        return table
    }
    private static let extensionTable = lookupTable(byExtension)
    private static let nameTable = lookupTable(byName)

    /// Đoán ngôn ngữ từ tên file.
    static func detect(fileName: String) -> SyntaxLanguage {
        let name = fileName.lowercased()
        return nameTable[name] ?? extensionTable[(name as NSString).pathExtension] ?? .plain
    }

    /// Thứ tự trong menu View > Syntax: Plain Text trước, còn lại theo bảng chữ cái.
    static let menuOrder = [plain] + allCases.filter { $0 != .plain }
        .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }

    /// Tên trong menu View > Syntax.
    var displayName: String {
        switch self {
        case .plain: return "Plain Text"
        case .cCpp: return "C/C++"
        case .csharp: return "C#"
        case .javascript: return "JavaScript"
        case .typescript: return "TypeScript"
        case .config: return "INI/YAML/TOML"
        case .php, .sql, .json, .html, .xml, .css, .scss: return rawValue.uppercased()
        default: return rawValue.capitalized
        }
    }

    // MARK: - Quy tắc của từng ngôn ngữ, dùng trong LineScanner

    /// Chú thích `#` tới hết dòng.
    var usesHashComments: Bool { [.python, .bash, .ruby, .php].contains(self) }

    /// Chú thích `//` và `/* */`. JSON không có chú thích, nhưng tsconfig.json và các file cấu hình tương tự thì có.
    var usesCStyleComments: Bool {
        [.cCpp, .csharp, .java, .kotlin, .swift, .javascript, .typescript, .php, .go, .rust, .json].contains(self)
    }
    var hasBlockComments: Bool { usesCStyleComments || self == .sql }

    /// Chuỗi nhiều dòng viết bằng ba dấu nháy kép.
    var hasTripleQuotes: Bool { [.python, .swift, .kotlin, .java, .csharp].contains(self) }
    /// Chuỗi nhiều dòng viết bằng dấu `.
    var hasBacktickStrings: Bool { [.javascript, .typescript, .go].contains(self) }
    var hasRegexLiterals: Bool { [.javascript, .typescript, .ruby].contains(self) }
    /// `#include`, `#region`, `#if` ở đầu dòng.
    var hasPreprocessor: Bool { [.cCpp, .csharp, .swift].contains(self) }

    /// Dấu cho lệnh Toggle Comment. `close` rỗng: chú thích tới hết dòng.
    var commentMarks: (open: String, close: String)? {
        switch self {
        case .plain: return nil
        case .html, .xml, .markdown: return ("<!--", "-->")
        case .css: return ("/*", "*/")
        case .sql: return ("--", "")
        case .python, .bash, .ruby, .config: return ("#", "")
        default: return ("//", "")
        }
    }

    /// Loại của một chữ: từ khoá, tên có sẵn (kiểu dữ liệu, hàm), hay chữ thường.
    func kind(ofWord word: String) -> TokenKind {
        let key = self == .sql ? word.uppercased() : self == .config ? word.lowercased() : word
        return keywords.contains(key) ? .keyword : types.contains(key) ? .name : .word
    }

    // MARK: - Keywords

    /// Language-specific keyword set (ported verbatim from Java per-language sets).
    var keywords: Set<String> {
        switch self {
        case .cCpp:
            return Self.cCppKeywords
        case .java:
            return Self.javaKeywords
        case .python:
            return Self.pythonKeywords
        case .javascript:
            return Self.javascriptKeywords
        case .typescript:
            return Self.typescriptKeywords
        case .go:
            return Self.goKeywords
        case .rust:
            return Self.rustKeywords
        case .bash:
            return Self.bashKeywords
        case .csharp: return Self.csharpKeywords
        case .swift: return Self.swiftKeywords
        case .kotlin: return Self.kotlinKeywords
        case .php: return Self.phpKeywords
        case .ruby: return Self.rubyKeywords
        case .sql: return Self.sqlKeywords
        case .json: return ["true", "false", "null"]
        case .config: return ["true", "false", "null", "yes", "no", "on", "off"]
        case .markdown, .plain, .html, .xml, .css, .scss:
            return []
        }
    }

    // MARK: - Types

    /// Language-specific built-in type set (ported verbatim from Java).
    var types: Set<String> {
        switch self {
        case .cCpp:
            return Self.cCppTypes
        case .java:
            return Self.javaTypes
        case .python:
            return Self.pythonTypes
        case .javascript:
            return Self.javascriptTypes
        case .typescript:
            return Self.typescriptTypes
        case .go:
            return Self.goTypes
        case .rust:
            return Self.rustTypes
        case .bash:
            return Self.bashTypes
        case .csharp: return Self.csharpTypes
        case .swift, .kotlin: return Self.swiftTypes
        case .sql: return Self.sqlTypes
        default:
            return []
        }
    }

    // MARK: - Per-Language Keyword Sets

    private static let cCppKeywords: Set<String> = [
        "auto", "break", "case", "catch", "class", "const", "constexpr", "continue",
        "default", "delete", "do", "else", "enum", "explicit", "extern",
        "false", "for", "friend", "goto", "if", "inline", "namespace",
        "new", "noexcept", "nullptr", "operator", "override", "private", "protected", "public",
        "return", "sizeof", "static", "static_cast", "dynamic_cast", "reinterpret_cast", "const_cast",
        "struct", "switch", "template", "this", "throw", "true", "try",
        "typedef", "typeid", "typename", "union", "using", "virtual", "volatile", "while", "final"
    ]

    private static let javaKeywords: Set<String> = [
        "abstract", "assert", "break", "case", "catch", "class", "const", "continue",
        "default", "do", "else", "enum", "extends", "false", "final", "finally",
        "for", "goto", "if", "implements", "import", "instanceof", "interface",
        "native", "new", "null", "package", "private", "protected", "public",
        "return", "static", "strictfp", "super", "switch", "synchronized",
        "this", "throw", "throws", "transient", "true", "try", "volatile", "while",
        "yield", "record", "sealed", "permits", "var"
    ]

    private static let pythonKeywords: Set<String> = [
        "False", "None", "True", "and", "as", "assert", "async", "await",
        "break", "class", "continue", "def", "del", "elif", "else", "except",
        "finally", "for", "from", "global", "if", "import", "in", "is",
        "lambda", "nonlocal", "not", "or", "pass", "raise", "return",
        "try", "while", "with", "yield", "match", "case"
    ]

    private static let javascriptKeywords: Set<String> = [
        "async", "await", "break", "case", "catch", "class", "const", "continue",
        "debugger", "default", "delete", "do", "else", "export", "extends",
        "false", "finally", "for", "function", "if", "import", "in",
        "instanceof", "let", "new", "null", "of", "return", "static",
        "switch", "this", "throw", "true", "try", "typeof", "undefined",
        "var", "void", "while", "with", "yield"
    ]

    private static let typescriptKeywords: Set<String> = {
        var ts = javascriptKeywords
        ts.formUnion([
            "abstract", "as", "declare", "enum", "implements", "interface",
            "keyof", "namespace", "never", "readonly", "type", "unknown", "any",
            "infer", "is", "module", "require", "asserts", "override"
        ])
        return ts
    }()

    private static let goKeywords: Set<String> = [
        "break", "case", "chan", "const", "continue", "default", "defer",
        "else", "fallthrough", "for", "func", "go", "goto", "if", "import",
        "interface", "map", "package", "range", "return", "select", "struct",
        "switch", "type", "var"
    ]

    private static let rustKeywords: Set<String> = [
        "as", "async", "await", "break", "const", "continue", "crate", "dyn",
        "else", "enum", "extern", "false", "fn", "for", "if", "impl", "in",
        "let", "loop", "match", "mod", "move", "mut", "pub", "ref", "return",
        "self", "Self", "static", "struct", "super", "trait", "true", "type",
        "unsafe", "use", "where", "while", "macro_rules"
    ]

    private static let bashKeywords: Set<String> = [
        "if", "then", "else", "elif", "fi", "case", "esac", "for", "select",
        "while", "until", "do", "done", "in", "function", "time",
        "break", "continue", "return", "exit", "export", "readonly",
        "declare", "local", "typeset", "unset", "shift", "trap",
        "eval", "exec", "source"
    ]

    // MARK: - Từ khoá của các ngôn ngữ mới

    private static func words(_ list: String) -> Set<String> { Set(list.split(separator: " ").map(String.init)) }

    private static let csharpKeywords = words("abstract as async await base break case catch checked class const continue "
        + "default delegate do else enum event explicit extern false finally fixed for foreach get goto if implicit in init "
        + "interface internal is lock nameof namespace new null operator out override params partial private protected public "
        + "readonly record ref required return sealed set sizeof stackalloc static struct switch this throw true try typeof "
        + "unchecked unsafe using value var virtual void volatile when where while with yield")
    private static let csharpTypes = words("bool byte char decimal double dynamic float int long nint nuint object sbyte short "
        + "string uint ulong ushort Action Boolean Console DateTime Dictionary Exception Func Guid IEnumerable IList Int32 Int64 "
        + "List Math Nullable Object String Task TimeSpan Tuple Type")
    private static let swiftKeywords = words("actor any as associatedtype async await borrowing break case catch class consuming "
        + "continue convenience default defer deinit didSet do dynamic else enum extension fallthrough false fileprivate final for "
        + "func get guard if import in indirect infix init inout internal is isolated lazy let mutating nil nonisolated nonmutating "
        + "open operator optional override postfix precedencegroup prefix private protocol public repeat required rethrows return "
        + "self Self set some static struct subscript super switch throw throws true try typealias unowned var weak where while willSet")
    private static let kotlinKeywords = words("abstract actual annotation as break by catch class companion const constructor "
        + "continue crossinline data do else enum expect external false final finally for fun get if import in infix init inline "
        + "inner interface internal is lateinit noinline null object open operator out override package private protected public "
        + "reified return sealed set super suspend tailrec this throw true try typealias val value var vararg when where while")
    /// Dùng chung cho Swift và Kotlin.
    private static let swiftTypes = words("Any AnyObject Array Bool Boolean Byte Character Codable Data Date Decodable Dictionary "
        + "Double Encodable Equatable Error Float Hashable Identifiable Int Int8 Int16 Int32 Int64 IntArray List Long Map "
        + "MutableList MutableMap Never Nothing Optional Pair Result Sequence Set Short String UInt UInt8 UInt16 UInt32 UInt64 "
        + "Unit URL UUID Void")
    private static let phpKeywords = words("abstract and array as bool break callable case catch class clone const continue declare "
        + "default do echo else elseif empty enum extends false final finally float fn for foreach function global goto if implements "
        + "include include_once instanceof insteadof int interface isset iterable list match mixed namespace never new null object or "
        + "parent print private protected public readonly require require_once return self static string switch this throw trait true "
        + "try unset use var void while xor yield")
    private static let rubyKeywords = words("alias and attr_accessor attr_reader attr_writer begin break case class def defined do "
        + "else elsif end ensure extend false for if in include loop module next nil not or private protected public raise redo "
        + "require require_relative rescue retry return self super then true undef unless until when while yield")
    private static let sqlKeywords = words("ADD ALL ALTER ANALYZE AND ANY AS ASC AUTO_INCREMENT BEFORE BEGIN BETWEEN BY CASCADE CASE "
        + "CHECK COLUMN COMMIT CONSTRAINT CREATE CROSS CURSOR DATABASE DECLARE DEFAULT DELETE DESC DISTINCT DROP EACH ELSE END EXCEPT "
        + "EXEC EXECUTE EXISTS EXPLAIN FETCH FOR FOREIGN FROM FULL FUNCTION GO GRANT GROUP HAVING IDENTITY IF ILIKE IN INDEX INNER "
        + "INSERT INTERSECT INTO IS JOIN KEY LEFT LIKE LIMIT MERGE NATURAL NOT NULL OF OFFSET ON OR ORDER OUTER OVER PARTITION PRIMARY "
        + "PROCEDURE REFERENCES REPLACE RETURN RETURNING RETURNS REVOKE RIGHT ROLLBACK ROW ROWS SCHEMA SELECT SEQUENCE SET TABLE TEMPORARY "
        + "THEN TO TOP TRANSACTION TRIGGER TRUNCATE UNION UNIQUE UPDATE USE USING VALUES VIEW WHEN WHERE WHILE WITH TRUE FALSE")
    private static let sqlTypes = words("BIGINT BINARY BIT BLOB BOOLEAN BYTEA CHAR DATE DATETIME DATETIME2 DECIMAL DOUBLE FLOAT INT "
        + "INTEGER INTERVAL JSON JSONB LONGTEXT MONEY NCHAR NUMERIC NVARCHAR REAL SERIAL SMALLINT TEXT TIME TIMESTAMP TINYINT "
        + "UNIQUEIDENTIFIER UUID VARBINARY VARCHAR AVG CAST COALESCE CONCAT CONVERT COUNT LOWER MAX MIN NOW ROUND SUBSTRING SUM TRIM UPPER")

    // MARK: - Per-Language Type Sets

    private static let cCppTypes: Set<String> = [
        "void", "int", "char", "short", "long", "float", "double",
        "unsigned", "signed", "bool", "string", "wstring",
        "vector", "map", "set", "list", "array", "deque", "stack", "queue",
        "pair", "tuple", "size_t", "ptrdiff_t",
        "uint8_t", "uint16_t", "uint32_t", "uint64_t",
        "int8_t", "int16_t", "int32_t", "int64_t", "nullptr_t", "FILE"
    ]

    private static let javaTypes: Set<String> = [
        "void", "boolean", "byte", "char", "short", "int", "long", "float", "double",
        "String", "Integer", "Long", "Double", "Float", "Boolean", "Character", "Byte", "Short",
        "Object", "Class", "List", "Map", "Set", "ArrayList", "HashMap", "HashSet",
        "LinkedList", "TreeMap", "Optional", "Stream", "Collection", "Iterable",
        "Iterator", "Comparable", "Runnable", "Thread", "Exception", "Error"
    ]

    private static let pythonTypes: Set<String> = [
        "int", "float", "str", "bool", "list", "dict", "tuple", "set",
        "bytes", "bytearray", "complex", "frozenset", "range", "type", "object",
        "super", "print", "len", "isinstance", "issubclass", "property",
        "staticmethod", "classmethod", "enumerate", "zip", "map", "filter",
        "sorted", "reversed", "any", "all", "open", "input",
        "Exception", "ValueError", "TypeError", "KeyError", "IndexError",
        "AttributeError", "RuntimeError", "StopIteration", "NotImplementedError"
    ]

    private static let javascriptTypes: Set<String> = [
        "Array", "Boolean", "Date", "Error", "Function", "JSON", "Map", "Math",
        "Number", "Object", "Promise", "Proxy", "RegExp", "Set", "String",
        "Symbol", "WeakMap", "WeakSet", "BigInt", "Infinity", "NaN",
        "console", "window", "document", "globalThis"
    ]

    // TypeScript shares the same built-in type set as JavaScript.
    private static let typescriptTypes: Set<String> = javascriptTypes

    private static let goTypes: Set<String> = [
        "bool", "byte", "complex64", "complex128", "error",
        "float32", "float64", "int", "int8", "int16", "int32", "int64",
        "rune", "string", "uint", "uint8", "uint16", "uint32", "uint64", "uintptr",
        "nil", "true", "false", "iota", "any",
        "append", "cap", "close", "copy", "delete", "imag",
        "len", "make", "new", "panic", "print", "println", "real", "recover"
    ]

    private static let rustTypes: Set<String> = [
        "i8", "i16", "i32", "i64", "i128", "isize",
        "u8", "u16", "u32", "u64", "u128", "usize",
        "f32", "f64", "bool", "char", "str",
        "String", "Vec", "Box", "Option", "Result", "Some", "None", "Ok", "Err",
        "HashMap", "HashSet", "Rc", "Arc", "Cell", "RefCell", "Mutex", "Pin", "Future"
    ]

    private static let bashTypes: Set<String> = [
        "echo", "printf", "read", "test", "cd", "pwd", "let",
        "true", "false", "alias", "type", "command", "builtin",
        "getopts", "wait", "kill", "bg", "fg", "jobs", "umask"
    ]
}
