import Cocoa

struct BannerButton {
    let title: String
    var isPrimary = false
    var isDestructive = false
    let action: () -> Void
}

struct BannerContent {
    var tag = UUID().uuidString
    let icon: NSImage
    let title: String
    let meta: String
    let body: String
    var buttons: [BannerButton] = []
    /// Set to offer a Reply field.
    var onReply: ((String) -> Void)?
    /// A call banner stays until the call ends.
    var staysUntilRemoved = false
    var onClick: () -> Void = {}
}

final class BannerPanel: NSPanel {
    var acceptsTyping = false
    override var canBecomeKey: Bool { acceptsTyping }
    override var canBecomeMain: Bool { false }
}

final class NotificationBannerView: NSView, NSTextFieldDelegate {
    static let width: CGFloat = 356
    private let content: BannerContent
    private let onClose: () -> Void
    private let onHover: (Bool) -> Void
    private let onResize: () -> Void
    private let background = NSVisualEffectView()
    private let closeButton = NSButton(title: "", target: nil, action: nil)
    private let row = NSStackView()
    private let replyField = NSTextField(string: "")
    private(set) var isReplying = false

    var preferredHeight: CGFloat { row.arrangedSubviews.isEmpty ? 78 : 114 }

    init(content: BannerContent, onClose: @escaping () -> Void, onHover: @escaping (Bool) -> Void, onResize: @escaping () -> Void) {
        self.content = content
        self.onClose = onClose
        self.onHover = onHover
        self.onResize = onResize
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 78))
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func label(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = NSFont.systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.lineBreakMode = .byTruncatingTail
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }

    private func setup() {
        background.frame = bounds
        background.autoresizingMask = [.width, .height]
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 18
        background.layer?.masksToBounds = true
        addSubview(background)

        let iconView = NSImageView(image: content.icon)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        let title = label(content.title, size: 13, weight: .semibold, color: .labelColor)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let meta = label(content.meta, size: 11, weight: .regular, color: .secondaryLabelColor)
        meta.setContentHuggingPriority(.required, for: .horizontal)
        let body = NSTextField(wrappingLabelWithString: content.body)
        body.font = NSFont.systemFont(ofSize: 12.5)
        body.textColor = .labelColor
        body.maximumNumberOfLines = 2
        body.lineBreakMode = .byTruncatingTail
        body.cell?.truncatesLastVisibleLine = true
        body.isSelectable = false
        body.translatesAutoresizingMaskIntoConstraints = false

        closeButton.target = self
        closeButton.action = #selector(closeTapped)
        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close")
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.alphaValue = 0
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        row.orientation = .horizontal
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        showButtons()

        for v in [iconView, title, meta, body, row, closeButton] as [NSView] { background.addSubview(v) }
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 14),
            iconView.topAnchor.constraint(equalTo: background.topAnchor, constant: 18),
            iconView.widthAnchor.constraint(equalToConstant: 42),
            iconView.heightAnchor.constraint(equalToConstant: 42),
            title.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            title.topAnchor.constraint(equalTo: background.topAnchor, constant: 13),
            meta.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 8),
            meta.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -14),
            meta.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            body.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            body.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            body.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -14),
            row.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            row.trailingAnchor.constraint(lessThanOrEqualTo: background.trailingAnchor, constant: -14),
            row.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -10),
            closeButton.topAnchor.constraint(equalTo: background.topAnchor, constant: 5),
            closeButton.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 5)
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("\(content.meta): \(content.title). \(content.body)")
    }

    private func clearRow() {
        row.arrangedSubviews.forEach { row.removeArrangedSubview($0); $0.removeFromSuperview() }
    }

    private func showButtons() {
        clearRow()
        for (i, b) in content.buttons.prefix(3).enumerated() {
            let button = NSButton(title: b.title, target: self, action: #selector(buttonTapped(_:)))
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.tag = i
            if b.isPrimary { button.bezelColor = .systemGreen }
            if b.isDestructive { button.bezelColor = .systemRed }
            row.addArrangedSubview(button)
        }
        if content.onReply != nil {
            let button = NSButton(title: "Reply", target: self, action: #selector(beginReply))
            button.bezelStyle = .rounded
            button.controlSize = .small
            row.addArrangedSubview(button)
        }
    }

    @objc private func beginReply() {
        isReplying = true
        clearRow()
        replyField.placeholderString = "Reply to \(content.title)"
        replyField.delegate = self
        replyField.widthAnchor.constraint(equalToConstant: 210).isActive = true
        let send = NSButton(title: "Send", target: self, action: #selector(sendReply))
        send.bezelStyle = .rounded
        send.controlSize = .small
        row.addArrangedSubview(replyField)
        row.addArrangedSubview(send)
        (window as? BannerPanel)?.acceptsTyping = true
        window?.makeKey()
        window?.makeFirstResponder(replyField)
        onHover(true)
        onResize()
    }

    @objc private func sendReply() {
        let text = replyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        content.onReply?(text)
        onClose()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) { sendReply(); return true }
        if selector == #selector(NSResponder.cancelOperation(_:)) { onClose(); return true }
        return false
    }

    @objc private func buttonTapped(_ sender: NSButton) {
        guard content.buttons.indices.contains(sender.tag) else { return }
        content.buttons[sender.tag].action()
        onClose()
    }

    override func mouseEntered(with event: NSEvent) { onHover(true); fadeClose(0.92) }
    override func mouseExited(with event: NSEvent) { if !isReplying { onHover(false) }; fadeClose(0) }
    override func mouseDown(with event: NSEvent) {
        guard !isReplying else { return }
        onClose()
        content.onClick()
    }
    @objc private func closeTapped() { onClose() }

    private func fadeClose(_ alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            closeButton.animator().alphaValue = alpha
        }
    }
}

/// Shows our own banners in the top-right corner. Unlike system notifications, they can carry each app's real icon.
final class FloatingBannerManager {
    static let shared = FloatingBannerManager()

    private struct Active {
        let tag: String
        let panel: BannerPanel
        let view: NotificationBannerView
        let stays: Bool
        var dismissal: DispatchWorkItem?
    }

    private var active: [Active] = []
    var preferredAppearance: NSAppearance?

    /// A short message from the app itself.
    func showMessage(title: String, body: String, onClick: @escaping () -> Void = {}) {
        show(BannerContent(icon: NSApp.applicationIconImage, title: title, meta: Branding.appName, body: body, onClick: onClick))
    }

    func show(_ content: BannerContent) {
        guard let screen = NSScreen.main else { return }
        dismiss(tag: content.tag) // an update replaces the banner it updates
        if active.count >= 4, let oldest = active.last(where: { !$0.stays && !$0.view.isReplying }) { dismiss(tag: oldest.tag) }

        let visible = screen.visibleFrame
        let panel = BannerPanel(
            contentRect: NSRect(x: visible.maxX + 20, y: visible.maxY - 92, width: NotificationBannerView.width, height: 78),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.appearance = preferredAppearance
        let tag = content.tag
        let view = NotificationBannerView(
            content: content,
            onClose: { [weak self] in self?.dismiss(tag: tag) },
            onHover: { [weak self] in self?.setHover(tag: tag, hovering: $0) },
            onResize: { [weak self] in self?.relayout() })
        panel.contentView = view
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSSound(named: NSSound.Name(content.staysUntilRemoved ? "Submarine" : "Pop"))?.play()

        active.insert(Active(tag: tag, panel: panel, view: view, stays: content.staysUntilRemoved, dismissal: nil), at: 0)
        relayout()
        if !content.staysUntilRemoved { scheduleDismissal(tag: tag, after: 5.5) }
    }

    func dismiss(tag: String) {
        guard let i = active.firstIndex(where: { $0.tag == tag }) else { return }
        let entry = active.remove(at: i)
        entry.dismissal?.cancel()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            entry.panel.animator().alphaValue = 0
            entry.panel.animator().setFrame(entry.panel.frame.offsetBy(dx: 40, dy: 0), display: true)
        }, completionHandler: { entry.panel.orderOut(nil) })
        relayout()
    }

    func dismissAll() {
        for entry in active {
            entry.dismissal?.cancel()
            entry.panel.orderOut(nil)
        }
        active.removeAll()
    }

    private func setHover(tag: String, hovering: Bool) {
        guard let i = active.firstIndex(where: { $0.tag == tag }) else { return }
        active[i].dismissal?.cancel()
        active[i].dismissal = nil
        if !hovering && !active[i].stays { scheduleDismissal(tag: tag, after: 2.2) }
    }

    private func scheduleDismissal(tag: String, after delay: TimeInterval) {
        guard let i = active.firstIndex(where: { $0.tag == tag }) else { return }
        let work = DispatchWorkItem { [weak self] in self?.dismiss(tag: tag) }
        active[i].dismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func relayout() {
        guard let visible = NSScreen.main?.visibleFrame else { return }
        var top = visible.maxY - 14
        for entry in active {
            let height = entry.view.preferredHeight
            let frame = NSRect(x: visible.maxX - NotificationBannerView.width - 16, y: top - height, width: NotificationBannerView.width, height: height)
            top -= height + 10
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                entry.panel.animator().alphaValue = 1
                entry.panel.animator().setFrame(frame, display: true)
            }
        }
    }
}
