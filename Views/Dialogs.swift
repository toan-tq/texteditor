import AppKit

// Hộp thoại trượt ra từ cửa sổ soạn thảo thay vì nằm rời giữa màn hình. Vẫn chờ người dùng trả lời
// rồi mới chạy tiếp, giống `runModal`, nên chỗ gọi không phải viết lại theo kiểu completion handler.

private extension NSWindow {
    /// Cửa sổ đang ẩn, đang thu nhỏ hoặc đã có một hộp thoại khác thì không gắn thêm được: macOS sẽ
    /// xếp hàng hộp mới, còn ta thì chờ một hộp chưa hiện ra.
    var canShowSheet: Bool { isVisible && !isMiniaturized && attachedSheet == nil }
}

extension NSAlert {
    @discardableResult
    func runSheet(on parent: NSWindow?) -> NSApplication.ModalResponse {
        guard let parent = parent, parent.canShowSheet else { return runModal() }
        beginSheetModal(for: parent) { NSApp.stopModal(withCode: $0) }
        let response = NSApp.runModal(for: window)
        window.orderOut(nil)        // dọn ngay, vì có thể mở tiếp hộp khác
        return response
    }
}

extension NSSavePanel {
    /// Dùng được cho cả hộp mở file, vì `NSOpenPanel` là lớp con.
    func runSheet(on parent: NSWindow?) -> NSApplication.ModalResponse {
        guard let parent = parent, parent.canShowSheet else { return runModal() }
        beginSheetModal(for: parent) { NSApp.stopModal(withCode: $0) }
        let response = NSApp.runModal(for: self)
        orderOut(nil)
        return response
    }
}

/// Hộp hỏi lưu khi đóng tab hoặc thoát. Không dùng `NSAlert` vì nó xếp chồng ba nút lên nhau.
final class SaveChangesPanel: NSPanel {

    enum Choice: Int { case save, discard, cancel }

    static func ask(_ question: String, details: String, saveTitle: String, on parent: NSWindow?) -> Choice {
        let panel = SaveChangesPanel(question: question, details: details, saveTitle: saveTitle)
        let sheetParent = parent.flatMap { $0.canShowSheet ? $0 : nil }
        if let sheetParent = sheetParent { sheetParent.beginSheet(panel) } else { panel.center() }
        let response = NSApp.runModal(for: panel)
        sheetParent?.endSheet(panel)
        panel.orderOut(nil)
        return Choice(rawValue: response.rawValue) ?? .cancel
    }

    private init(question: String, details: String, saveTitle: String) {
        super.init(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        isReleasedWhenClosed = false

        let icon = NSImageView(image: NSApp.applicationIconImage)
        let title = NSTextField(wrappingLabelWithString: question)
        title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let text = NSTextField(wrappingLabelWithString: details)
        text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        text.textColor = .secondaryLabelColor
        for label in [title, text] {
            label.isSelectable = false
            label.preferredMaxLayoutWidth = 336
        }

        let discard = button("Don’t Save", .discard, key: "d", modifiers: .command)
        let cancel = button("Cancel", .cancel, key: "\u{1b}")
        let save = button(saveTitle, .save, key: "\r")

        let content = NSView()
        for view in [icon, title, text, discard, cancel, save] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: 440),
            icon.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            icon.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            icon.widthAnchor.constraint(equalToConstant: 48),
            icon.heightAnchor.constraint(equalToConstant: 48),

            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 16),
            title.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            text.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            text.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            text.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),

            save.topAnchor.constraint(greaterThanOrEqualTo: text.bottomAnchor, constant: 20),
            save.topAnchor.constraint(greaterThanOrEqualTo: icon.bottomAnchor, constant: 16),
            save.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            save.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            cancel.trailingAnchor.constraint(equalTo: save.leadingAnchor, constant: -10),
            cancel.centerYAnchor.constraint(equalTo: save.centerYAnchor),
            discard.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            discard.centerYAnchor.constraint(equalTo: save.centerYAnchor),
            save.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
            cancel.widthAnchor.constraint(equalTo: save.widthAnchor),
        ])
        contentView = content
        setContentSize(content.fittingSize)
        initialFirstResponder = save
        defaultButtonCell = save.cell as? NSButtonCell      // nút màu xanh, nhận phím Return
    }

    private func button(_ title: String, _ choice: Choice, key: String,
                        modifiers: NSEvent.ModifierFlags = []) -> NSButton {
        let button = NSButton(title: title, target: self, action: #selector(choose(_:)))
        button.tag = choice.rawValue
        button.keyEquivalent = key
        button.keyEquivalentModifierMask = modifiers
        return button
    }

    @objc private func choose(_ sender: NSButton) {
        NSApp.stopModal(withCode: NSApplication.ModalResponse(sender.tag))
    }
}
