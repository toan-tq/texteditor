# TextEditor

A native macOS text editor built with **Swift + AppKit** — for those who love **Notepad++** but have to work on Mac.

Not a code editor. Not an IDE. Just a **fast, lightweight text editor** with the features you actually need — like Notepad++ or EmEditor on Windows. If you switched from Windows to Mac and miss the simplicity of opening files, searching across folders, and editing with tabs and bookmarks without loading a 500MB Electron app, this is for you.

**What makes it feel like home:**
- Find & Replace dialog with Match Case, Whole Word, Regex — not hidden behind a toolbar
- **Find in Files (grep)** with file type filters and exclude presets, just like EmEditor/Notepad++
- Bookmarks with F2/Shift+F2 navigation
- Tabbed editing with middle-click to close
- Syntax highlighting for 21 languages
- Column editing: Option-drag, then type, delete or paste on every line
- No project files, no workspace, no config — just open and edit

## Features

### Editor
- **Tabbed editing** — open multiple files, drag-drop reorder, middle-click to close, context menu (Close, Close All to Left/Right, Copy Full Path, Copy File Name, Reveal in Finder)
- **Smart tab titles** — disambiguates same-name files by showing parent directory (e.g. `src/main.cpp` vs `tests/main.cpp`)
- **Line numbers** — auto-width gutter with bookmark highlights
- **Current line highlight** — soft blue background on the active line
- **Auto-indent** — Enter copies leading whitespace from the current line
- **Word wrap** — No Wrap (Cmd+1), Wrap by Window (Cmd+3)
- **Column editing** — Option-drag to select a column; drag straight down for one caret per line; Esc to leave
- **Line commands** — duplicate, cut, delete, move, indent, toggle comment (Edit menu)
- **Tab width and spaces for tabs** — Edit > Tab Width, Edit > Insert Spaces for Tabs
- **Marks** — show line ends, tabs and end of file (View > Marks)
- **Matching brackets** — highlighted next to the caret; Ctrl+] jumps to the other one
- **Font selection** — View > Font via NSFontPanel
- **Status bar** — line, column, selected characters, totals, encoding, line endings
- **Undo/Redo** — native NSUndoManager (Cmd+Z / Cmd+Shift+Z)

### Syntax Highlighting
21 languages with keyword, type, string, comment, and number colorization. The language comes from the file name; pick another one in View > Syntax.

| Language | Extensions |
|----------|-----------|
| C/C++/ObjC | `.c` `.h` `.cpp` `.cc` `.cxx` `.hpp` `.hxx` `.m` `.mm` |
| C#, Java, Kotlin, Swift | `.cs` `.java` `.kt` `.kts` `.swift` |
| JavaScript, TypeScript | `.js` `.jsx` `.mjs` `.cjs` `.ts` `.tsx` `.mts` `.cts` |
| Python, Ruby, PHP | `.py` `.pyw` `.pyi` `.rb` `.php` and similar |
| Go, Rust | `.go` `.rs` |
| Bash | `.sh` `.bash` `.zsh` `.ksh` `.fish`, `Makefile`, `Dockerfile` |
| HTML, XML, CSS, SCSS | `.html` `.htm` `.vue` `.xml` `.svg` `.plist` `.css` `.scss` `.less` and similar |
| JSON, SQL | `.json` `.jsonc` `.sql` and similar |
| INI/YAML/TOML | `.ini` `.conf` `.yml` `.yaml` `.toml` `.properties` `.env` and similar |
| Markdown | `.md` `.markdown` |

Constructs that span lines are followed: block comments, triple-quoted and backtick strings, `<script>` and `<style>` in HTML, fenced code blocks.

### Find & Replace (Cmd+F / Cmd+Opt+F)
- **Modeless floating panel** with toggle between Find and Replace modes
- **Incremental search** — highlights update as you type
- **Match highlighting** — yellow (all matches), orange (current match)
- **Match counter** — "3 of 15" with navigation
- **Find Next/Prev** (Cmd+G / Cmd+Shift+G) with wrap-around
- **Replace / Replace All** — single undo group for Replace All
- **Options** — Match Case, Whole Word, Regex, Wrap Around, In Selection
- **History** — the last 20 search and replacement texts
- **Regex replacement** — `\1` or `$1`, `\n`, `\t`

### Find in Files (Cmd+Shift+F)
- **File Types filter** (e.g. `*.java;*.py`), **Exclude presets** (C++/Qt, Python, Node.js, Java, Swift)
- **Parallel search** — up to 8 concurrent threads, non-blocking UI
- **Live results** — streamed to table every 200ms
- **5,000 match limit** with Stop button
- **Results panel** — split pane with File/Line/Content columns, double-click to open, F4 / Shift+F4 for the next / previous result
- **Replace in Files** (Cmd+Opt+Shift+F)
- **UTF-16 and UTF-32 files** are searched too; hidden files when **Hidden Files** is checked
- **Go to Line** (Cmd+L)

### File Operations
- **Open** (Cmd+O) — multi-select, binary file filtering (60+ extensions)
- **Save / Save As** (Cmd+S / Cmd+Shift+S)
- **Open Recent** — persisted across app restarts
- **Encoding** — UTF-8, UTF-16, UTF-32, Windows-1252 and ISO-8859-1 are detected; File > Reopen with Encoding for the rest (Windows-1258, Shift-JIS, GB18030, ...)
- **Save with Encoding / Line Endings** — File menu
- **Print** (Cmd+P)
- **Drag & Drop** — drop files on the text to open them
- **Async file loading** — large files loaded off the main thread

### Bookmarks
- **Toggle** (Cmd+F2) — bookmark current line
- **Navigate** (F2 / Shift+F2) — next/previous with wraparound
- **Clear All** — remove all bookmarks in current tab
- Visual highlight in line number gutter

### Crash Recovery
- Auto-backup every 10 seconds
- Unchanged tabs are not written again
- Each running copy of the app has its own backup folder, in `~/Library/Application Support/TextEditor/Backups`
- Restore unsaved work on next launch
- Cleanup on normal exit

### macOS Integration
- Native window chrome with document-edited indicator
- Proxy icon in title bar (Cmd+click for path)
- Programmatic menu bar with standard macOS shortcuts
- NSFontPanel for font selection
- Finder file-open events
- Terminates after last window closed

## Keyboard Shortcuts

| Action | Shortcut |
|--------|----------|
| New | Cmd+N |
| Open | Cmd+O |
| Save | Cmd+S |
| Save As | Cmd+Shift+S |
| Close Tab | Cmd+W |
| Find | Cmd+F |
| Replace | Cmd+Opt+F |
| Find Next | Cmd+G |
| Find Previous | Cmd+Shift+G |
| Find in Files | Cmd+Shift+F |
| Go to Line | Cmd+L |
| Toggle Bookmark | Cmd+F2 |
| Next Bookmark | F2 |
| Previous Bookmark | Shift+F2 |
| Undo | Cmd+Z |
| Redo | Cmd+Shift+Z |
| Reopen Closed File | Cmd+Shift+T |
| Next / Previous Tab | Ctrl+Tab / Ctrl+Shift+Tab |
| Save All | Cmd+Opt+S |
| Replace in Files | Cmd+Opt+Shift+F |
| Next / Previous Result | Cmd+' or F4 / Cmd+Shift+' or Shift+F4 |
| Clear Find Highlight | Opt+F3, Esc |
| Indent / Unindent | Tab, Cmd+] / Shift+Tab, Cmd+[ |
| Duplicate Line | Cmd+Opt+Shift+Down |
| Cut / Delete Lines | Cmd+Opt+X / Cmd+Shift+L |
| Move Line Up / Down | Cmd+Opt+[ / Cmd+Opt+] |
| Uppercase / Lowercase | Cmd+Shift+U / Cmd+U |
| Toggle Comment | Cmd+/ |
| Go to Matching Bracket | Ctrl+] |
| No Wrap / Wrap by Window | Cmd+1 / Cmd+3 |
| Zoom In / Out / Reset | Cmd++ / Cmd+- / Cmd+0 |
| Print | Cmd+P |

## Build

### Requirements
- macOS 13.0+
- Xcode 15+ (Swift 5, AppKit)

### Build & Run

```bash
# Command line
xcodebuild -project TextEditor.xcodeproj -scheme TextEditor -configuration Release build

# Or open in Xcode
open TextEditor.xcodeproj
```

### Install

```bash
# Build and copy to /Applications
xcodebuild -project TextEditor.xcodeproj -scheme TextEditor -configuration Release build
cp -R ~/Library/Developer/Xcode/DerivedData/TextEditor-*/Build/Products/Release/TextEditor.app /Applications/
```

## Architecture

Fully programmatic AppKit (no storyboards/nibs). Key design decisions:

- **Per-tab state** — each tab owns a `TabDocument` (model), `EditorView` (NSTextView subclass), `NSScrollView` with `LineNumberRulerView`, and a dedicated `SyntaxHighlighter` (NSTextStorageDelegate)
- **Lazy highlighting** — only the lines on screen are colored; `TabDocument.lineStates` keeps the state at the start of each line, so any line can be scanned on its own
- **O(log n) line lookups** — `TabDocument.lineStartOffsets` array updated incrementally on each edit, enabling binary search for line/column calculations instead of scanning from the start of the file
- **Thread-safe concurrency** — Find in Files uses `OperationQueue` with `AtomicCounter`/`AtomicFlag`/`ThreadSafeArray` for lock-free result streaming
- **Debounced find** — find highlights update 300ms after typing stops, not on every keystroke

## Project Structure

```
texteditor/
├── App/
│   ├── AppDelegate.swift              # @main entry point, lifecycle
│   └── MainMenu.swift                 # Programmatic menu bar (8 menus)
│
├── Models/
│   ├── TabDocument.swift              # Per-tab state, line-start cache, syntax caches
│   └── SyntaxLanguage.swift           # 21-language keyword/type sets, rules + detection
│
├── Views/
│   ├── MainWindowController.swift     # Window setup, crash recovery
│   ├── EditorTabViewController.swift  # Tab management, file ops, find/replace, bookmarks
│   ├── TabBarView.swift               # Custom-drawn tab bar with drag-drop
│   ├── ColumnTextView.swift           # NSTextView with column editing and paste
│   ├── EditorView.swift               # The text area of a tab
│   ├── EditorCommands.swift           # Line commands
│   ├── EditorDecorations.swift        # Marks and matching brackets
│   ├── LineNumberRulerView.swift      # Line numbers + bookmark highlights
│   ├── StatusBarView.swift            # Cursor position + document stats
│   ├── FindPanelController.swift      # Modeless Find/Replace panel
│   ├── FindInFilesController.swift    # Find in Files dialog
│   └── DirSearchResultsView.swift     # Search results table
│
├── Syntax/
│   ├── LineScanner.swift              # Splits one line into tokens
│   ├── SyntaxHighlighter.swift        # Colors the lines on screen, keeps line states
│   └── MarkdownHighlighter.swift      # Markdown-specific highlighting
│
├── Services/
│   ├── FileService.swift              # File I/O, encoding fallback, binary detection
│   ├── CrashRecoveryService.swift     # Periodic backup, one folder per running copy
│   └── PersistenceService.swift       # Recent files + directory history
│
├── Utilities/
│   ├── EditorSettings.swift           # Saved settings and search history
│   ├── ConcurrencyHelpers.swift       # AtomicCounter, AtomicFlag, ThreadSafeArray, KeyCode
│   ├── StringLineHelpers.swift        # NSString extensions (lineNumber, lineCount, isWholeWord)
│   └── NSTextStorageExtensions.swift  # Safe attribute application with range validation
│
└── Theme/
    └── AppTheme.swift                 # Centralized colors + fonts
```
