import AppKit

/// Sao lưu định kỳ các tab chưa lưu để khôi phục khi app bị tắt đột ngột.
///
/// Mỗi lần chạy app có một thư mục riêng, mỗi tab là một file chứa đủ thông tin
/// (đường dẫn + nội dung). Nhờ vậy một file hỏng không kéo theo file khác, hai
/// bản app chạy cùng lúc không xoá backup của nhau, và không còn `index.txt`
/// để bị lệch với các file `.bak`.
final class CrashRecoveryService {

    static let shared = CrashRecoveryService()

    struct Backup: Codable {
        var order: Int         // thứ tự tab
        var path: String?      // nil = tab chưa đặt tên
        var content: String
        // Các mục dưới đây không có trong bản sao lưu của phiên bản cũ.
        var diskState: FileService.DiskState?       // file trông thế nào khi tab đọc hoặc ghi nó lần cuối
        var lineEnding: FileService.LineEnding?
        var encoding: String?                       // TextEncoding.displayName
        var hasBOM: Bool?
        var keepsEncoding: Bool?
    }

    struct TabSnapshot {
        let id: UUID           // TabDocument.backupID
        let version: Int       // TabDocument.version
        let backup: Backup
    }

    private let root: URL
    private let legacyFolder: URL?
    private let session: URL
    private var sessionLock: Int32?
    private let queue = DispatchQueue(label: "TextEditor.backup", qos: .utility)
    private var written: [UUID: Int] = [:]      // chỉ đụng tới bên trong `queue`
    private var timer: Timer?

    init(root: URL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TextEditor/Backups"),
         legacyFolder: URL? = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".visualgit/backups")) {
        self.root = root
        self.legacyFolder = legacyFolder
        session = root.appendingPathComponent(UUID().uuidString)
    }

    // MARK: - Ghi

    /// `dirtyTabs` chạy trên luồng chính và chỉ trả về các tab chưa lưu.
    func start(dirtyTabs: @escaping () -> [TabSnapshot]) {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.write(dirtyTabs())
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Ghi các tab đã đổi, xoá backup của tab đã lưu hoặc đã đóng.
    /// `wait: true` = ghi xong mới trả về, và trả về `false` nếu có tab không ghi được (đĩa đầy…).
    @discardableResult
    func write(_ tabs: [TabSnapshot], wait: Bool = false) -> Bool {
        let work = { [self] () -> Bool in
            let fm = FileManager.default
            var allSaved = true
            if !tabs.isEmpty, sessionLock == nil {
                try? fm.createDirectory(at: session, withIntermediateDirectories: true)
                sessionLock = Self.lock(session)
            }
            for tab in tabs {
                let url = file(tab.id)
                if written[tab.id] == tab.version, fm.fileExists(atPath: url.path) { continue }
                guard let data = try? JSONEncoder().encode(tab.backup),
                      (try? data.write(to: url, options: .atomic)) != nil else {
                    allSaved = false
                    continue
                }
                written[tab.id] = tab.version
            }
            let keep = Set(tabs.map(\.id))
            for id in written.keys where !keep.contains(id) {
                try? fm.removeItem(at: file(id))
                written[id] = nil
            }
            return allSaved
        }
        if wait { return queue.sync(execute: work) }
        queue.async { _ = work() }
        return true
    }

    /// Gọi khi người dùng thoát app bình thường.
    func cleanup() {
        stop()
        queue.sync {
            try? FileManager.default.removeItem(at: session)
            written.removeAll()
            if let fd = sessionLock { close(fd) }
            sessionLock = nil
        }
    }

    // MARK: - Khôi phục

    /// Đọc backup do các lần chạy trước để lại. Hàm này KHÔNG xoá gì. File nào
    /// đọc lỗi thì bỏ qua và để nguyên trên đĩa.
    func leftovers() -> (backups: [Backup], files: [URL]) {
        let fm = FileManager.default
        var found: [(Backup, URL)] = []
        for folder in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            // Còn bị khoá = bản app tạo ra thư mục này vẫn đang chạy.
            guard folder.lastPathComponent != session.lastPathComponent,
                  let fd = Self.lock(folder) else { continue }
            close(fd)
            for url in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where url.pathExtension == "json" {
                if let data = try? Data(contentsOf: url),
                   let backup = try? JSONDecoder().decode(Backup.self, from: data) {
                    found.append((backup, url))
                }
            }
        }
        found += legacyLeftovers()
        found.sort { $0.0.order < $1.0.order }
        return (found.map(\.0), found.map(\.1))
    }

    /// Xoá các backup cũ. Chỉ gọi SAU khi `write(_:wait: true)` đã ghi lại được hết nội dung.
    func discard(_ files: [URL]) {
        let fm = FileManager.default
        for url in files { try? fm.removeItem(at: url) }
        for folder in Set(files.map { $0.deletingLastPathComponent() }) {
            let rest = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
            if rest.allSatisfy({ $0 == ".lock" || $0 == "index.txt" }) { try? fm.removeItem(at: folder) }
        }
    }

    /// Backup kiểu cũ ở ~/.visualgit/backups (index.txt + N.bak), để không bỏ rơi
    /// người dùng đang nâng cấp. Có thể xoá hàm này sau vài phiên bản.
    private func legacyLeftovers() -> [(Backup, URL)] {
        guard let folder = legacyFolder,
              let index = try? String(contentsOf: folder.appendingPathComponent("index.txt"), encoding: .utf8) else { return [] }
        return index.split(separator: "\n").enumerated().compactMap { i, path in
            let url = folder.appendingPathComponent("\(i).bak")
            guard let data = try? Data(contentsOf: url) else { return nil }
            return (Backup(order: i, path: path == "UNTITLED" ? nil : String(path),
                           content: String(decoding: data, as: UTF8.self)), url)
        }
    }

    // MARK: - Phụ trợ

    private func file(_ id: UUID) -> URL {
        session.appendingPathComponent(id.uuidString + ".json")
    }

    /// Khoá thư mục cho tới khi tiến trình kết thúc. Kể cả khi app bị kill, hệ
    /// điều hành cũng tự nhả khoá. Trả về nil nếu bản app khác đang giữ khoá.
    private static func lock(_ folder: URL) -> Int32? {
        let fd = open(folder.appendingPathComponent(".lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return nil
        }
        return fd
    }
}
