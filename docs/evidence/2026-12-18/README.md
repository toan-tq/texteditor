# Bằng chứng cho bản phân tích ngày 2026-12-18

Mỗi thư mục là một harness: một `main.swift` nhỏ, được biên dịch **cùng với source thật của app**
(`Models/ Services/ Syntax/ Theme/ Utilities/ Views/`), rồi chạy ngoài màn hình.
Không sửa file nào của app. Chạy từ thư mục gốc của repo:

```sh
docs/evidence/2026-12-18/run.sh <harness> [tham số...]
BUILD_ONLY=1 docs/evidence/2026-12-18/run.sh <harness>   # chỉ biên dịch
```

| Harness | Kiểm chứng | Lệnh | Thời gian chạy |
| --- | --- | --- | --- |
| behav | A (Find Next), B (gõ khi Find mở), C (Replace regex), D (undo sau loadFile), E (Find in Files) | `run.sh behav docs/evidence/2026-12-18/fsdata` | vài giây |
| undo | U1–U4 (undo dùng chung), M (gạch ngang Markdown), N (vòng lặp dịch offset) | `run.sh undo` | vài giây |
| enc | F (dò encoding), G (lưu ISO-8859-1), H (line ending hỗn hợp), I (tương phản Dark Mode) | `run.sh enc "$(mktemp -d)"` | vài giây |
| bench1 | H1 (`textView.string` O(1)), H3 (`rebuildLineIndex`), H8 (thước số dòng trên dòng dài) | `run.sh bench1` | ~1 phút |
| bench2 | snapshot `textView.string`; chi phí so sánh dirty | `run.sh bench2` | ~30 giây |
| bench3 | chỉ dùng: kiểm tra TextKit, H5 (`allowsNonContiguousLayout`). H4/H6 đo ở TextKit 2, không dùng | `run.sh bench3` | vài phút |
| bench4 | K (dịch line index), L (hash crash recovery). J đo ở TextKit 2, chỉ tham khảo | `run.sh bench4` | ~1–2 phút |
| bench6 | T1 (độ trễ phím, TextKit 1), T2 (Replace All). Cột "deferred" của T3 không dùng | `run.sh bench6 key` / `run.sh bench6 replace` | 1–8 phút |
| bench7 | gõ phím ở file 50 MB, bật/tắt non-contiguous layout | `run.sh bench7` | ~1 phút |
| bench8 | P1: mở file C, code hiện tại so với bản vá `setAttributes` | `run.sh bench8 current ruler 5` / `run.sh bench8 patched ruler 5` | 2–35 giây mỗi lần |

`SyntaxHighlighterFixed.swift` trong bench4/bench6/bench8 là bản sao của `Syntax/SyntaxHighlighter.swift`,
đổi tên class và chỉ thay dòng 118-120 bằng `setAttributes`.

Lưu ý:

- Đặt biến `HOME` không đổi được thư mục app ghi vào, vì code dùng `homeDirectoryForCurrentUser`.
  Các harness không gọi `startCrashRecovery()` và không mở file qua `openOrFocusTab`,
  nên không ghi gì vào `~/.visualgit`.
- `enc` ghi file `mixed.txt` vào thư mục được truyền vào: hãy truyền một thư mục tạm.
- Máy đo: Apple M1 Pro, macOS 27.2.1, `swiftc -O`. Đọc số theo bậc độ lớn.
