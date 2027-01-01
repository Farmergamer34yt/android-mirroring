import Cocoa
import MirrorCore

// MARK: - Dynamic Theme Palette (True Deep Dark Mode + Crisp Apple Light Mode)

struct AppTheme {
    let isDark: Bool

    var windowBg: NSColor {
        isDark ? NSColor(srgbRed: 0.075, green: 0.076, blue: 0.084, alpha: 1) : NSColor.white
    }
    var sidebarBg: NSColor {
        isDark ? NSColor(srgbRed: 0.110, green: 0.112, blue: 0.125, alpha: 1) : NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1)
    }
    var cardBg: NSColor {
        isDark ? NSColor(srgbRed: 0.155, green: 0.158, blue: 0.175, alpha: 1) : NSColor(srgbRed: 0.94, green: 0.94, blue: 0.955, alpha: 1)
    }
    var cardHoverBg: NSColor {
        isDark ? NSColor(srgbRed: 0.195, green: 0.198, blue: 0.218, alpha: 1) : NSColor(srgbRed: 0.90, green: 0.90, blue: 0.92, alpha: 1)
    }
    var pillBg: NSColor {
        isDark ? NSColor(srgbRed: 0.15, green: 0.152, blue: 0.17, alpha: 1) : NSColor(srgbRed: 0.93, green: 0.93, blue: 0.945, alpha: 1)
    }
    var glassBtnBg: NSColor {
        isDark ? NSColor(srgbRed: 0.175, green: 0.178, blue: 0.198, alpha: 0.95) : NSColor(srgbRed: 0.97, green: 0.97, blue: 0.98, alpha: 0.92)
    }
    var border: NSColor {
        isDark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.09)
    }
    var incomingBubble: NSColor {
        isDark ? NSColor(srgbRed: 0.165, green: 0.168, blue: 0.185, alpha: 1) : NSColor(srgbRed: 0.91, green: 0.91, blue: 0.93, alpha: 1)
    }
    var outgoingBubble: NSColor {
        isDark ? NSColor(srgbRed: 0.14, green: 0.72, blue: 0.27, alpha: 1) : NSColor(srgbRed: 0.16, green: 0.80, blue: 0.27, alpha: 1)
    }
    var appleBlue: NSColor {
        isDark ? NSColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: 1) : NSColor(srgbRed: 0.0, green: 0.48, blue: 1.0, alpha: 1)
    }
    var textPrimary: NSColor {
        isDark ? NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1) : NSColor(srgbRed: 0.08, green: 0.08, blue: 0.10, alpha: 1)
    }
    var textSecondary: NSColor {
        isDark ? NSColor(srgbRed: 0.62, green: 0.62, blue: 0.66, alpha: 1) : NSColor(srgbRed: 0.44, green: 0.44, blue: 0.48, alpha: 1)
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

// MARK: - Circular Contact Avatar

final class ContactAvatarView: NSView {
    private var initials: String = ""
    private var gradientColors: (NSColor, NSColor) = (.systemBlue, .systemTeal)
    private var appPackageForBadge: String?

    private static let palettes: [(NSColor, NSColor)] = [
        (NSColor(srgbRed: 0.44, green: 0.72, blue: 0.98, alpha: 1), NSColor(srgbRed: 0.22, green: 0.50, blue: 0.92, alpha: 1)),
        (NSColor(srgbRed: 0.96, green: 0.55, blue: 0.44, alpha: 1), NSColor(srgbRed: 0.86, green: 0.34, blue: 0.30, alpha: 1)),
        (NSColor(srgbRed: 0.42, green: 0.82, blue: 0.58, alpha: 1), NSColor(srgbRed: 0.20, green: 0.66, blue: 0.40, alpha: 1)),
        (NSColor(srgbRed: 0.72, green: 0.56, blue: 0.96, alpha: 1), NSColor(srgbRed: 0.52, green: 0.36, blue: 0.86, alpha: 1)),
        (NSColor(srgbRed: 0.96, green: 0.72, blue: 0.32, alpha: 1), NSColor(srgbRed: 0.88, green: 0.52, blue: 0.18, alpha: 1)),
        (NSColor(srgbRed: 0.56, green: 0.60, blue: 0.66, alpha: 1), NSColor(srgbRed: 0.42, green: 0.45, blue: 0.50, alpha: 1))
    ]

    func configure(name: String, appPackage: String? = nil) {
        self.appPackageForBadge = appPackage
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = cleaned.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        if let first = words.first, first.first?.isLetter == true {
            if words.count >= 2, let second = words.last?.first, second.isLetter {
                initials = "\(first.prefix(1).uppercased())\(String(second).uppercased())"
            } else {
                initials = String(first.prefix(1)).uppercased()
            }
        } else {
            initials = ""
        }
        gradientColors = Self.palettes[Int(stableHash(cleaned) % UInt64(Self.palettes.count))]
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let circleRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(ovalIn: circleRect)
        NSGradient(starting: gradientColors.0, ending: gradientColors.1)!.draw(in: path, angle: -90)

        if !initials.isEmpty {
            let fontSize = round(bounds.width * 0.40)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let s = NSAttributedString(string: initials, attributes: attrs)
            let sz = s.size()
            s.draw(at: NSPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2))
        }

        if let pkg = appPackageForBadge {
            let bSize = max(16, bounds.width * 0.40)
            let bRect = NSRect(x: bounds.maxX - bSize, y: bounds.minY, width: bSize, height: bSize)
            let icon = AppIconRenderer.shared.iconImage(for: pkg, size: bSize)
            icon.draw(in: bRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
    }
}

// MARK: - Glass Circle Button (Dynamically Themed for True Dark Mode)

final class GlassCircleButton: NSButton {
    private var theme = AppTheme(isDark: false)
    private var isHovered = false

    init(symbol: String, tooltip: String, size: CGFloat = 30, target: AnyObject?, action: Selector) {
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        self.isBordered = false
        self.title = ""
        self.toolTip = tooltip
        self.target = target
        self.action = action
        updateSymbol(symbol, size: size)
        self.wantsLayer = true
        self.layer?.cornerRadius = size / 2
        self.layer?.borderWidth = 0.8
        self.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size)
        ])
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
    }
    required init?(coder: NSCoder) { fatalError() }

    func updateSymbol(_ symbol: String, size: CGFloat = 30) {
        let cfg = NSImage.SymbolConfiguration(pointSize: size * 0.45, weight: .medium)
        self.image = NSImage(systemSymbolName: symbol, accessibilityDescription: self.toolTip)?.withSymbolConfiguration(cfg)
    }

    func applyTheme(_ theme: AppTheme, activeTint: NSColor? = nil) {
        self.theme = theme
        contentTintColor = activeTint ?? theme.textPrimary
        updateBg()
    }

    private func updateBg() {
        layer?.backgroundColor = isHovered ? theme.cardHoverBg.cgColor : theme.glassBtnBg.cgColor
        layer?.borderColor = theme.border.cgColor
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; updateBg() }
    override func mouseExited(with event: NSEvent) { isHovered = false; updateBg() }
}

// MARK: - Conversation Row

final class ConversationRowView: NSView {
    let thread: ChatThread
    private let onSelect: (ChatThread) -> Void
    private let theme: AppTheme
    private let isSelectedRow: Bool

    init(thread: ChatThread, selected: Bool, theme: AppTheme, onSelect: @escaping (ChatThread) -> Void) {
        self.thread = thread
        self.isSelectedRow = selected
        self.theme = theme
        self.onSelect = onSelect
        super.init(frame: .zero)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.backgroundColor = isSelectedRow ? theme.appleBlue.cgColor : NSColor.clear.cgColor
        translatesAutoresizingMaskIntoConstraints = false

        let unreadDot = NSView()
        unreadDot.wantsLayer = true
        unreadDot.layer?.cornerRadius = 4
        unreadDot.layer?.backgroundColor = (isSelectedRow ? NSColor.white : theme.appleBlue).cgColor
        unreadDot.isHidden = !thread.hasUnread
        unreadDot.translatesAutoresizingMaskIntoConstraints = false

        let avatar = ContactAvatarView()
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.configure(name: thread.displayName, appPackage: thread.isSMS ? nil : thread.packageName)

        let nameLbl = NSTextField(labelWithString: thread.displayName)
        nameLbl.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        nameLbl.textColor = isSelectedRow ? .white : theme.textPrimary
        nameLbl.lineBreakMode = .byTruncatingTail
        nameLbl.translatesAutoresizingMaskIntoConstraints = false

        let dateLbl = NSTextField(labelWithString: Self.formatListDate(thread.lastDate))
        dateLbl.font = NSFont.systemFont(ofSize: 11.5)
        dateLbl.textColor = isSelectedRow ? NSColor.white.withAlphaComponent(0.88) : theme.textSecondary
        dateLbl.setContentCompressionResistancePriority(.required, for: .horizontal)
        dateLbl.translatesAutoresizingMaskIntoConstraints = false

        let previewText = thread.isSMS ? thread.lastPreview : "\(thread.sourceName): \(thread.lastPreview)"
        let previewLbl = NSTextField(wrappingLabelWithString: previewText.isEmpty ? "No messages" : previewText)
        previewLbl.font = NSFont.systemFont(ofSize: 12.5)
        previewLbl.textColor = isSelectedRow ? NSColor.white.withAlphaComponent(0.90) : theme.textSecondary
        previewLbl.maximumNumberOfLines = 2
        previewLbl.lineBreakMode = .byTruncatingTail
        previewLbl.translatesAutoresizingMaskIntoConstraints = false

        let sep = NSView()
        sep.wantsLayer = true
        sep.layer?.backgroundColor = theme.border.cgColor
        sep.isHidden = isSelectedRow
        sep.translatesAutoresizingMaskIntoConstraints = false

        addSubview(unreadDot)
        addSubview(avatar)
        addSubview(nameLbl)
        addSubview(dateLbl)
        addSubview(previewLbl)
        addSubview(sep)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 68),
            unreadDot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            unreadDot.centerYAnchor.constraint(equalTo: centerYAnchor),
            unreadDot.widthAnchor.constraint(equalToConstant: 8),
            unreadDot.heightAnchor.constraint(equalToConstant: 8),

            avatar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            avatar.centerYAnchor.constraint(equalTo: centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 40),
            avatar.heightAnchor.constraint(equalToConstant: 40),

            nameLbl.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 11),
            nameLbl.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            nameLbl.trailingAnchor.constraint(lessThanOrEqualTo: dateLbl.leadingAnchor, constant: -8),

            dateLbl.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            dateLbl.centerYAnchor.constraint(equalTo: nameLbl.centerYAnchor),

            previewLbl.leadingAnchor.constraint(equalTo: nameLbl.leadingAnchor),
            previewLbl.topAnchor.constraint(equalTo: nameLbl.bottomAnchor, constant: 2),
            previewLbl.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            sep.leadingAnchor.constraint(equalTo: nameLbl.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            sep.bottomAnchor.constraint(equalTo: bottomAnchor),
            sep.heightAnchor.constraint(equalToConstant: 0.7)
        ])
    }

    override func mouseDown(with event: NSEvent) { onSelect(thread) }

    private static func formatListDate(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            let df = DateFormatter(); df.timeStyle = .short; return df.string(from: date)
        }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if let weekAgo = cal.date(byAdding: .day, value: -6, to: Date()), date >= weekAgo {
            let df = DateFormatter(); df.dateFormat = "EEEE"; return df.string(from: date)
        }
        let df = DateFormatter(); df.dateStyle = .short; return df.string(from: date)
    }
}

// MARK: - Notification Card

final class NotificationFeedCard: NSView, NSTextFieldDelegate {
    private let item: AndroidNotificationItem
    private let theme: AppTheme
    private let onOpen: (AndroidNotificationItem) -> Void
    private let buttons = NSStackView()
    private let replyField = NSTextField(string: "")
    /// While someone is typing a reply, the list must not be rebuilt.
    private(set) var isReplying = false

    init(item: AndroidNotificationItem, theme: AppTheme, onOpen: @escaping (AndroidNotificationItem) -> Void) {
        self.item = item
        self.theme = theme
        self.onOpen = onOpen
        super.init(frame: .zero)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func button(_ title: String, _ action: Selector, tag: Int = 0) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.controlSize = .small
        b.tag = tag
        return b
    }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = theme.cardBg.cgColor
        layer?.cornerRadius = 14
        layer?.borderWidth = 0.8
        layer?.borderColor = theme.border.cgColor
        translatesAutoresizingMaskIntoConstraints = false

        let iconView = NSImageView()
        iconView.image = AppIconRenderer.shared.iconImage(for: item.packageName, size: 38)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let titleLbl = NSTextField(labelWithString: item.title)
        titleLbl.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        titleLbl.textColor = theme.textPrimary
        titleLbl.lineBreakMode = .byTruncatingTail
        titleLbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let time = item.date.map { " • " + Self.relativeTime($0) } ?? ""
        let subLbl = NSTextField(labelWithString: item.appName + time)
        subLbl.font = NSFont.systemFont(ofSize: 11)
        subLbl.textColor = theme.textSecondary

        let textStack = NSStackView(views: [titleLbl, subLbl])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 3
        textStack.translatesAutoresizingMaskIntoConstraints = false
        if !item.body.isEmpty {
            let bodyLbl = NSTextField(wrappingLabelWithString: item.body)
            bodyLbl.font = NSFont.systemFont(ofSize: 12.5)
            bodyLbl.textColor = theme.textPrimary
            bodyLbl.maximumNumberOfLines = 4
            bodyLbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            textStack.addArrangedSubview(bodyLbl)
        }
        if let p = item.progress {
            let bar = NSProgressIndicator()
            bar.style = .bar
            bar.isIndeterminate = false
            bar.minValue = 0
            bar.maxValue = 1
            bar.doubleValue = p
            bar.widthAnchor.constraint(equalToConstant: 260).isActive = true
            textStack.addArrangedSubview(bar)
        }
        buttons.orientation = .horizontal
        buttons.spacing = 8
        showButtons()
        textStack.addArrangedSubview(buttons)

        let clearBtn = NSButton(title: "", target: self, action: #selector(clearTapped))
        clearBtn.isBordered = false
        clearBtn.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear notification")
        clearBtn.contentTintColor = theme.textSecondary
        clearBtn.toolTip = "Clear"
        clearBtn.isHidden = !item.clearable
        clearBtn.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(textStack)
        addSubview(clearBtn)
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            iconView.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            iconView.widthAnchor.constraint(equalToConstant: 38),
            iconView.heightAnchor.constraint(equalToConstant: 38),
            textStack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            textStack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            textStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: clearBtn.leadingAnchor, constant: -12),
            clearBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            clearBtn.topAnchor.constraint(equalTo: topAnchor, constant: 14)
        ])

        let menu = NSMenu()
        let muted = Prefs.mutedPackages.contains(item.packageName)
        let mute = NSMenuItem(title: muted ? "Show Banners from \(item.appName)" : "Don't Show Banners from \(item.appName)", action: #selector(toggleMute), keyEquivalent: "")
        mute.target = self
        menu.addItem(mute)
        self.menu = menu
    }

    private func clearButtons() {
        buttons.arrangedSubviews.forEach { buttons.removeArrangedSubview($0); $0.removeFromSuperview() }
    }

    private func showButtons() {
        clearButtons()
        buttons.addArrangedSubview(button("Open on Phone", #selector(openTapped)))
        if item.canReply { buttons.addArrangedSubview(button("Reply", #selector(replyTapped))) }
        for (i, a) in item.actions.prefix(2).enumerated() { buttons.addArrangedSubview(button(a.title, #selector(actionTapped(_:)), tag: i)) }
    }

    @objc private func replyTapped() {
        isReplying = true
        clearButtons()
        replyField.placeholderString = "Reply to \(item.conversation)"
        replyField.delegate = self
        replyField.widthAnchor.constraint(equalToConstant: 320).isActive = true
        buttons.addArrangedSubview(replyField)
        buttons.addArrangedSubview(button("Send", #selector(sendReply)))
        buttons.addArrangedSubview(button("Cancel", #selector(cancelReply)))
        window?.makeFirstResponder(replyField)
    }

    @objc private func sendReply() {
        let text = replyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        replyField.isEnabled = false
        DeviceManager.shared.notifications.reply(to: item.key, text: text) { [weak self] ok, error in
            guard let self = self else { return }
            self.replyField.isEnabled = true
            if ok { self.cancelReply() } else {
                FloatingBannerManager.shared.showMessage(title: "Reply not sent", body: error)
            }
        }
    }

    @objc private func cancelReply() {
        isReplying = false
        replyField.stringValue = ""
        showButtons()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) { sendReply(); return true }
        if selector == #selector(NSResponder.cancelOperation(_:)) { cancelReply(); return true }
        return false
    }

    @objc private func openTapped() { onOpen(item) }
    @objc private func clearTapped() { DeviceManager.shared.notifications.clear(item) }
    @objc private func actionTapped(_ sender: NSButton) {
        guard item.actions.indices.contains(sender.tag) else { return }
        DeviceManager.shared.notifications.perform(item.actions[sender.tag], on: item)
    }
    @objc private func toggleMute(_ sender: NSMenuItem) {
        if Prefs.mutedPackages.contains(item.packageName) { Prefs.mutedPackages.remove(item.packageName) }
        else { Prefs.mutedPackages.insert(item.packageName) }
        sender.title = Prefs.mutedPackages.contains(item.packageName) ? "Show Banners from \(item.appName)" : "Don't Show Banners from \(item.appName)"
    }

    private static func relativeTime(_ date: Date) -> String {
        let secs = Int(Date().timeIntervalSince(date))
        if secs < 60 { return "Just now" }
        if secs < 3600 { return "\(secs / 60)m ago" }
        let df = DateFormatter()
        df.timeStyle = .short
        if !Calendar.current.isDateInToday(date) { df.dateStyle = .short }
        return df.string(from: date)
    }
}

// MARK: - Apple Speech Bubble (Dynamic Dark & Light Mode)

final class SpeechBubbleShapeView: NSView {
    let isOutgoing: Bool
    let showTail: Bool
    let theme: AppTheme

    init(isOutgoing: Bool, showTail: Bool, theme: AppTheme) {
        self.isOutgoing = isOutgoing
        self.showTail = showTail
        self.theme = theme
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let fillColor: NSColor = isOutgoing ? theme.outgoingBubble : theme.incomingBubble
        let tailInset: CGFloat = 5
        let bodyRect = NSRect(x: isOutgoing ? 0 : tailInset, y: 0, width: max(20, bounds.width - tailInset), height: bounds.height)
        let r = min(17, min(bodyRect.width, bodyRect.height) / 2)
        fillColor.setFill()
        NSBezierPath(roundedRect: bodyRect, xRadius: r, yRadius: r).fill()

        if showTail {
            let tail = NSBezierPath()
            if isOutgoing {
                let bx = bodyRect.maxX
                tail.move(to: NSPoint(x: bx - 8, y: 2))
                tail.curve(to: NSPoint(x: bounds.maxX, y: 0), controlPoint1: NSPoint(x: bx - 1, y: 0), controlPoint2: NSPoint(x: bounds.maxX - 1, y: 0))
                tail.curve(to: NSPoint(x: bx, y: 12), controlPoint1: NSPoint(x: bx + 1, y: 4), controlPoint2: NSPoint(x: bx, y: 8))
                tail.close()
            } else {
                let bx = bodyRect.minX
                tail.move(to: NSPoint(x: bx + 8, y: 2))
                tail.curve(to: NSPoint(x: 0, y: 0), controlPoint1: NSPoint(x: bx + 1, y: 0), controlPoint2: NSPoint(x: 1, y: 0))
                tail.curve(to: NSPoint(x: bx, y: 12), controlPoint1: NSPoint(x: bx - 1, y: 4), controlPoint2: NSPoint(x: bx, y: 8))
                tail.close()
            }
            fillColor.setFill()
            tail.fill()
        }
    }
}

final class MessageBubbleRowView: NSView {
    init(message: ChatMessage, showTail: Bool, senderCaption: String?, statusCaption: String?, theme: AppTheme) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = message.isOutgoing ? .trailing : .leading
        outer.spacing = 4
        outer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(outer)

        if let sender = senderCaption {
            let l = NSTextField(labelWithString: sender)
            l.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
            l.textColor = theme.textSecondary
            outer.addArrangedSubview(l)
        }

        if let partId = message.mmsImagePartId {
            let imgView = NSImageView()
            imgView.wantsLayer = true
            imgView.layer?.cornerRadius = 16
            imgView.layer?.masksToBounds = true
            imgView.layer?.backgroundColor = theme.incomingBubble.cgColor
            imgView.imageScaling = .scaleProportionallyUpOrDown
            imgView.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                imgView.widthAnchor.constraint(equalToConstant: 240),
                imgView.heightAnchor.constraint(equalToConstant: 180)
            ])
            outer.addArrangedSubview(imgView)
            imgView.setAccessibilityLabel("Photo")
            AndroidMessageStore.shared.loadImage(partId) { [weak imgView] img in
                if let img = img { imgView?.image = img }
            }
        }

        if !message.body.isEmpty {
            let bubble = SpeechBubbleShapeView(isOutgoing: message.isOutgoing, showTail: showTail, theme: theme)
            let tf = NSTextField(wrappingLabelWithString: message.body)
            tf.font = NSFont.systemFont(ofSize: 13.5)
            tf.textColor = message.isOutgoing ? .white : theme.textPrimary
            tf.isSelectable = true
            tf.preferredMaxLayoutWidth = 390
            tf.translatesAutoresizingMaskIntoConstraints = false
            bubble.addSubview(tf)

            let lp: CGFloat = message.isOutgoing ? 13 : 18
            let rp: CGFloat = message.isOutgoing ? 18 : 13
            NSLayoutConstraint.activate([
                tf.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 7.5),
                tf.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -7.5),
                tf.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: lp),
                tf.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -rp),
                bubble.widthAnchor.constraint(lessThanOrEqualToConstant: 430)
            ])
            outer.addArrangedSubview(bubble)
        }

        if let caption = statusCaption, !caption.isEmpty {
            let cap = NSTextField(labelWithString: caption)
            cap.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
            cap.textColor = caption.hasPrefix("Not") ? .systemRed : theme.textSecondary
            outer.addArrangedSubview(cap)
        }

        if message.isOutgoing {
            NSLayoutConstraint.activate([
                outer.topAnchor.constraint(equalTo: topAnchor, constant: 1),
                outer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
                outer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
                outer.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 80)
            ])
        } else {
            NSLayoutConstraint.activate([
                outer.topAnchor.constraint(equalTo: topAnchor, constant: 1),
                outer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
                outer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
                outer.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -80)
            ])
        }
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Messages and Notifications Window

final class MessagesWindowController: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    weak var mirrorController: MirrorWindowController?
    var onOpenSettings: (() -> Void)?

    enum PrimaryMode: Int {
        case rcsFull = 0       // Google Messages for web
        case directChats = 1   // text messages, and chats from other apps
        case notifications = 2 // every notification on the phone
    }

    private var currentMode: PrimaryMode = .rcsFull
    private var currentTheme = AppTheme(isDark: true)

    // Unified Top Chrome Bar
    private let topBar = NSVisualEffectView()
    private let topDivider = NSView()
    private let phoneStatusBtn = NSButton(title: "Searching…", target: nil, action: nil)
    private let modeSegment = NSSegmentedControl(labels: ["Google Messages", "All Chats", "Notifications"], trackingMode: .selectOne, target: nil, action: nil)
    private var composeBtn: GlassCircleButton!
    private var themeToggleBtn: GlassCircleButton!
    private var phoneScreenBtn: GlassCircleButton!
    private var disconnectBtn: GlassCircleButton!

    // Main Content Host
    private let contentHost = NSView()

    // Mode 0: Apple-Skinned Full RCS / SMS / MMS Sync View
    private let rcsSyncVC = AppleStyledMessagesSyncView()

    // Mode 1: Native Swift Split-Pane (Sidebar + Native Speech Bubbles)
    private let directSplitRoot = NSView()
    private let sidebarWidth: CGFloat = 296
    private let sidebarView = NSVisualEffectView()
    private let sidebarDivider = NSView()
    private let searchContainer = NSView()
    private let searchField = NSTextField(string: "")
    private let filterBtn = NSButton(title: "", target: nil, action: nil)
    private let threadScroll = NSScrollView()
    private let threadStack = NSStackView()
    private let emptySidebarLbl = NSTextField(wrappingLabelWithString: "")

    private let rightChatPane = NSView()
    private let chatHeader = NSVisualEffectView()
    private let chatHeaderDivider = NSView()
    private let headerAvatar = ContactAvatarView()
    private let headerNameBtn = NSButton(title: "Messages", target: nil, action: nil)
    private let composeToBar = NSVisualEffectView()
    private let composeToField = NSTextField(string: "")
    private let chatScroll = NSScrollView()
    private let chatStack = NSStackView()
    private let emptyChatStack = NSStackView()
    private let emptyChatTitle = NSTextField(labelWithString: "No Conversation Selected")
    private let emptyChatSub = NSTextField(wrappingLabelWithString: "Text messages and chats from other apps appear here when your phone connects.")
    private let switchToRCSBtn = NSButton(title: "Open Google Messages", target: nil, action: nil)

    private let composerBar = NSVisualEffectView()
    private var attachBtn: GlassCircleButton!
    private let inputPill = NSView()
    private let messageField = NSTextField(string: "")
    private let emojiBtn = NSButton(title: "", target: nil, action: nil)
    private let sendBtn = NSButton(title: "", target: nil, action: nil)

    // Mode 2: All Phone Notifications View
    private let notifRoot = NSView()
    private let notifToolbar = NSStackView()
    private let notifFilterSeg = NSSegmentedControl(labels: ["All", "Messages", "Other Apps"], trackingMode: .selectOne, target: nil, action: nil)
    private let notifBannersCheck = NSButton(checkboxWithTitle: "Show Banners", target: nil, action: nil)
    private let connectorBtn = NSButton(title: "Set Up Replies…", target: nil, action: nil)
    private let notifScroll = NSScrollView()
    private let notifStack = NSStackView()
    private let notifEmptyLbl = NSTextField(wrappingLabelWithString: "No notifications. New ones from your phone will appear here.")

    private var selectedThreadId: String?
    private var isComposingNew = false
    private var directFilter = "all"
    private var searchQuery = ""
    private var notifFilterIdx = 0
    private var contactMatches: [(name: String, number: String)] = []
    private let composeHint = NSTextField(labelWithString: "")

    init() {
        let rect = NSRect(x: 0, y: 0, width: 1060, height: 740)
        let win = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "Messages"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.minSize = NSSize(width: 780, height: 540)
        win.isReleasedWhenClosed = false
        win.center()

        super.init(window: win)
        win.setFrameAutosaveName("Messages")
        win.delegate = self
        buildUI()
        applySavedAppearance()
        observeState()
        switchToMode(PrimaryMode(rawValue: UserDefaults.standard.integer(forKey: "MessagesTab")) ?? .rcsFull)
        // Follow macOS when it changes between light and dark.
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { if Prefs.appearance == "system" { self?.applySavedAppearance() } }
        }
    }
    private var appearanceObservation: NSKeyValueObservation?
    private var shownTranscript: (id: String?, messages: [ChatMessage], composing: Bool)?
    private var shownThreads: [ChatThread]?
    private var shownSelection: String?

    var isOpen: Bool { window?.isVisible == true || window?.isMiniaturized == true }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Appearance (True Deep Dark Mode + Crisp Light Mode)

    func applySavedAppearance() {
        let mode = Prefs.appearance
        let isDark: Bool
        switch mode {
        case "dark":
            window?.appearance = NSAppearance(named: .darkAqua)
            isDark = true
        case "light":
            window?.appearance = NSAppearance(named: .aqua)
            isDark = false
        default:
            window?.appearance = nil
            isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
        applyTheme(AppTheme(isDark: isDark))
    }

    func setAppearanceMode(_ mode: String) {
        Prefs.appearance = mode
        applySavedAppearance()
    }

    @objc func toggleDarkLightMode() {
        setAppearanceMode(currentTheme.isDark ? "light" : "dark")
    }

    private func applyTheme(_ theme: AppTheme) {
        currentTheme = theme
        let appAppearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        FloatingBannerManager.shared.preferredAppearance = appAppearance

        window?.backgroundColor = theme.windowBg
        topBar.appearance = appAppearance
        topDivider.layer?.backgroundColor = theme.border.cgColor

        contentHost.layer?.backgroundColor = theme.windowBg.cgColor
        directSplitRoot.layer?.backgroundColor = theme.windowBg.cgColor
        sidebarView.appearance = appAppearance
        sidebarView.layer?.backgroundColor = theme.sidebarBg.cgColor
        sidebarDivider.layer?.backgroundColor = theme.border.cgColor
        rightChatPane.layer?.backgroundColor = theme.windowBg.cgColor
        chatHeader.appearance = appAppearance
        chatHeaderDivider.layer?.backgroundColor = theme.border.cgColor
        composeToBar.appearance = appAppearance
        composerBar.appearance = appAppearance
        notifRoot.layer?.backgroundColor = theme.windowBg.cgColor

        searchContainer.layer?.backgroundColor = theme.pillBg.cgColor
        searchContainer.layer?.borderColor = theme.border.cgColor
        searchField.textColor = theme.textPrimary
        filterBtn.contentTintColor = theme.textSecondary

        inputPill.layer?.backgroundColor = theme.pillBg.cgColor
        inputPill.layer?.borderColor = theme.border.cgColor
        messageField.textColor = theme.textPrimary
        emojiBtn.contentTintColor = theme.textSecondary

        headerNameBtn.contentTintColor = theme.textPrimary
        headerNameBtn.layer?.backgroundColor = theme.glassBtnBg.cgColor
        headerNameBtn.layer?.borderColor = theme.border.cgColor

        phoneStatusBtn.layer?.backgroundColor = theme.pillBg.cgColor
        phoneStatusBtn.layer?.borderColor = theme.border.cgColor

        emptySidebarLbl.textColor = theme.textSecondary
        emptyChatTitle.textColor = theme.textPrimary
        emptyChatSub.textColor = theme.textSecondary
        notifEmptyLbl.textColor = theme.textSecondary

        composeBtn.applyTheme(theme)
        themeToggleBtn.updateSymbol(theme.isDark ? "sun.max.fill" : "moon.fill")
        themeToggleBtn.applyTheme(theme)
        let screenOpen = mirrorController?.window?.isVisible == true
        phoneScreenBtn.applyTheme(theme, activeTint: screenOpen ? theme.appleBlue : nil)
        disconnectBtn.applyTheme(theme)
        attachBtn.applyTheme(theme)

        rcsSyncVC.setDarkMode(theme.isDark)
        handleDeviceUpdate()
        shownThreads = nil
        shownTranscript = nil
        reloadDirectSidebar()
        reloadDirectTranscript(scrollToBottom: false)
        reloadNotificationsFeed(force: true)
    }

    // MARK: Build UI

    private func buildUI() {
        guard let content = window?.contentView else { return }

        // 1. Unified Apple Top Chrome Bar
        topBar.material = .titlebar
        topBar.blendingMode = .withinWindow
        topBar.state = .active
        topBar.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(topBar)

        topDivider.wantsLayer = true
        topDivider.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(topDivider)

        contentHost.wantsLayer = true
        contentHost.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(contentHost)

        // Left: Phone Status Pill (beside traffic lights)
        phoneStatusBtn.target = self
        phoneStatusBtn.action = #selector(showPhoneMenu(_:))
        phoneStatusBtn.isBordered = false
        phoneStatusBtn.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        phoneStatusBtn.wantsLayer = true
        phoneStatusBtn.layer?.cornerRadius = 11
        phoneStatusBtn.layer?.borderWidth = 0.7
        phoneStatusBtn.translatesAutoresizingMaskIntoConstraints = false

        // Center: Clean macOS Segmented Mode Switcher
        modeSegment.selectedSegment = 0
        modeSegment.segmentStyle = .rounded
        modeSegment.target = self
        modeSegment.action = #selector(modeSegmentChanged(_:))
        modeSegment.translatesAutoresizingMaskIntoConstraints = false

        // Right: Compose, Dark/Light Toggle, Phone Screen, Disconnect/Menu
        composeBtn = GlassCircleButton(symbol: "square.and.pencil", tooltip: "New Message (⌘N)", target: self, action: #selector(startNewCompose))
        themeToggleBtn = GlassCircleButton(symbol: "sun.max.fill", tooltip: "Switch Light / Dark Mode", target: self, action: #selector(toggleDarkLightMode))
        phoneScreenBtn = GlassCircleButton(symbol: "candybarphone", tooltip: "Show / Hide Phone Screen (⇧⌘M)", target: self, action: #selector(togglePhoneScreen))
        disconnectBtn = GlassCircleButton(symbol: "ellipsis", tooltip: "More", target: self, action: #selector(showPhoneMenu(_:)))

        let rightStack = NSStackView(views: [composeBtn, themeToggleBtn, phoneScreenBtn, disconnectBtn])
        rightStack.orientation = .horizontal
        rightStack.spacing = 7
        rightStack.translatesAutoresizingMaskIntoConstraints = false

        topBar.addSubview(phoneStatusBtn)
        topBar.addSubview(modeSegment)
        topBar.addSubview(rightStack)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: content.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 48),

            topDivider.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            topDivider.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            topDivider.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            topDivider.heightAnchor.constraint(equalToConstant: 1),

            contentHost.topAnchor.constraint(equalTo: topDivider.bottomAnchor),
            contentHost.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            contentHost.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            contentHost.bottomAnchor.constraint(equalTo: content.bottomAnchor),

            phoneStatusBtn.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 78),
            phoneStatusBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            phoneStatusBtn.heightAnchor.constraint(equalToConstant: 24),

            modeSegment.centerXAnchor.constraint(equalTo: topBar.centerXAnchor),
            modeSegment.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            rightStack.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -14),
            rightStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor)
        ])

        buildDirectSplitView()
        buildNotificationsView()
    }

    private func buildDirectSplitView() {
        directSplitRoot.wantsLayer = true
        directSplitRoot.translatesAutoresizingMaskIntoConstraints = false

        sidebarView.material = .sidebar
        sidebarView.blendingMode = .withinWindow
        sidebarView.state = .active
        sidebarView.wantsLayer = true
        sidebarView.translatesAutoresizingMaskIntoConstraints = false
        directSplitRoot.addSubview(sidebarView)

        sidebarDivider.wantsLayer = true
        sidebarDivider.translatesAutoresizingMaskIntoConstraints = false
        directSplitRoot.addSubview(sidebarDivider)

        rightChatPane.wantsLayer = true
        rightChatPane.translatesAutoresizingMaskIntoConstraints = false
        directSplitRoot.addSubview(rightChatPane)

        // Search pill + Filter icon
        searchContainer.wantsLayer = true
        searchContainer.layer?.cornerRadius = 15
        searchContainer.layer?.borderWidth = 0.7
        searchContainer.translatesAutoresizingMaskIntoConstraints = false

        let searchIcon = NSImageView()
        let sCfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search")?.withSymbolConfiguration(sCfg)
        searchIcon.contentTintColor = .secondaryLabelColor
        searchIcon.translatesAutoresizingMaskIntoConstraints = false

        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = NSFont.systemFont(ofSize: 13)
        searchField.placeholderString = "Search"
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchContainer.addSubview(searchIcon)
        searchContainer.addSubview(searchField)

        filterBtn.target = self
        filterBtn.action = #selector(showFilterMenu(_:))
        filterBtn.isBordered = false
        let fCfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        filterBtn.image = NSImage(systemSymbolName: "line.3.horizontal.decrease", accessibilityDescription: "Filter")?.withSymbolConfiguration(fCfg)
        filterBtn.translatesAutoresizingMaskIntoConstraints = false

        threadScroll.drawsBackground = false
        threadScroll.hasVerticalScroller = true
        threadScroll.borderType = .noBorder
        threadScroll.translatesAutoresizingMaskIntoConstraints = false

        let threadDoc = FlippedView()
        threadDoc.translatesAutoresizingMaskIntoConstraints = false
        threadStack.orientation = .vertical
        threadStack.alignment = .width
        threadStack.spacing = 2
        threadStack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 16, right: 8)
        threadStack.translatesAutoresizingMaskIntoConstraints = false
        threadDoc.addSubview(threadStack)
        threadScroll.documentView = threadDoc

        emptySidebarLbl.font = NSFont.systemFont(ofSize: 12.5)
        emptySidebarLbl.alignment = .center
        emptySidebarLbl.maximumNumberOfLines = 4
        emptySidebarLbl.translatesAutoresizingMaskIntoConstraints = false

        sidebarView.addSubview(searchContainer)
        sidebarView.addSubview(filterBtn)
        sidebarView.addSubview(threadScroll)
        sidebarView.addSubview(emptySidebarLbl)

        // Right Chat Pane
        chatScroll.drawsBackground = false
        chatScroll.hasVerticalScroller = true
        chatScroll.borderType = .noBorder
        chatScroll.translatesAutoresizingMaskIntoConstraints = false

        let chatDoc = FlippedView()
        chatDoc.translatesAutoresizingMaskIntoConstraints = false
        chatStack.orientation = .vertical
        chatStack.alignment = .width
        chatStack.spacing = 4
        chatStack.edgeInsets = NSEdgeInsets(top: 76, left: 0, bottom: 70, right: 0)
        chatStack.translatesAutoresizingMaskIntoConstraints = false
        chatDoc.addSubview(chatStack)
        chatScroll.documentView = chatDoc
        rightChatPane.addSubview(chatScroll)

        // Empty State
        emptyChatTitle.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
        emptyChatSub.font = NSFont.systemFont(ofSize: 13)
        emptyChatSub.alignment = .center
        emptyChatSub.maximumNumberOfLines = 3
        switchToRCSBtn.target = self
        switchToRCSBtn.action = #selector(jumpToRCSTab)
        switchToRCSBtn.bezelStyle = .rounded

        emptyChatStack.orientation = .vertical
        emptyChatStack.alignment = .centerX
        emptyChatStack.spacing = 10
        emptyChatStack.translatesAutoresizingMaskIntoConstraints = false
        emptyChatStack.addArrangedSubview(emptyChatTitle)
        emptyChatStack.addArrangedSubview(emptyChatSub)
        emptyChatStack.addArrangedSubview(switchToRCSBtn)
        rightChatPane.addSubview(emptyChatStack)

        // Floating Contact Header
        chatHeader.material = .headerView
        chatHeader.blendingMode = .withinWindow
        chatHeader.state = .active
        chatHeader.translatesAutoresizingMaskIntoConstraints = false
        rightChatPane.addSubview(chatHeader)

        chatHeaderDivider.wantsLayer = true
        chatHeaderDivider.translatesAutoresizingMaskIntoConstraints = false
        rightChatPane.addSubview(chatHeaderDivider)

        headerAvatar.translatesAutoresizingMaskIntoConstraints = false
        headerNameBtn.target = self
        headerNameBtn.action = #selector(showContactMenu(_:))
        headerNameBtn.isBordered = false
        headerNameBtn.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        headerNameBtn.wantsLayer = true
        headerNameBtn.layer?.cornerRadius = 10
        headerNameBtn.layer?.borderWidth = 0.7
        headerNameBtn.translatesAutoresizingMaskIntoConstraints = false

        let hStack = NSStackView(views: [headerAvatar, headerNameBtn])
        hStack.orientation = .vertical
        hStack.alignment = .centerX
        hStack.spacing = 2
        hStack.translatesAutoresizingMaskIntoConstraints = false
        chatHeader.addSubview(hStack)

        // Compose To Bar
        composeToBar.material = .headerView
        composeToBar.blendingMode = .withinWindow
        composeToBar.state = .active
        composeToBar.isHidden = true
        composeToBar.translatesAutoresizingMaskIntoConstraints = false

        let toLbl = NSTextField(labelWithString: "To:")
        toLbl.font = NSFont.systemFont(ofSize: 13)
        toLbl.textColor = .secondaryLabelColor
        toLbl.translatesAutoresizingMaskIntoConstraints = false

        composeToField.isBordered = false
        composeToField.drawsBackground = false
        composeToField.focusRingType = .none
        composeToField.font = NSFont.systemFont(ofSize: 13)
        composeToField.placeholderString = "Name or phone number"
        composeToField.delegate = self
        composeToField.translatesAutoresizingMaskIntoConstraints = false

        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(cancelNewCompose))
        cancelBtn.bezelStyle = .rounded
        cancelBtn.controlSize = .small
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false

        composeToBar.addSubview(toLbl)
        composeToBar.addSubview(composeToField)
        composeToBar.addSubview(cancelBtn)
        composeHint.font = NSFont.systemFont(ofSize: 12)
        composeHint.textColor = .secondaryLabelColor
        composeHint.lineBreakMode = .byTruncatingTail
        composeHint.translatesAutoresizingMaskIntoConstraints = false
        composeToBar.addSubview(composeHint)
        rightChatPane.addSubview(composeToBar)

        // Bottom Composer Pill
        composerBar.material = .headerView
        composerBar.blendingMode = .withinWindow
        composerBar.state = .active
        composerBar.translatesAutoresizingMaskIntoConstraints = false
        rightChatPane.addSubview(composerBar)

        attachBtn = GlassCircleButton(symbol: "plus", tooltip: "Send a File to Your Phone's Downloads", size: 30, target: self, action: #selector(attachFileTapped))

        inputPill.wantsLayer = true
        inputPill.layer?.cornerRadius = 17
        inputPill.layer?.borderWidth = 0.9
        inputPill.translatesAutoresizingMaskIntoConstraints = false

        messageField.isBordered = false
        messageField.drawsBackground = false
        messageField.focusRingType = .none
        messageField.font = NSFont.systemFont(ofSize: 13.5)
        messageField.placeholderString = "Text Message"
        messageField.delegate = self
        messageField.translatesAutoresizingMaskIntoConstraints = false

        sendBtn.target = self
        sendBtn.action = #selector(sendCurrentMessage)
        sendBtn.isBordered = false
        let sndCfg = NSImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        sendBtn.image = NSImage(systemSymbolName: "arrow.up.circle.fill", accessibilityDescription: "Send")?.withSymbolConfiguration(sndCfg)
        sendBtn.contentTintColor = NSColor(srgbRed: 0.16, green: 0.80, blue: 0.27, alpha: 1)
        sendBtn.isHidden = true
        sendBtn.translatesAutoresizingMaskIntoConstraints = false

        emojiBtn.target = self
        emojiBtn.action = #selector(openEmojiPicker)
        emojiBtn.isBordered = false
        let emCfg = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        emojiBtn.image = NSImage(systemSymbolName: "face.smiling", accessibilityDescription: "Emoji")?.withSymbolConfiguration(emCfg)
        emojiBtn.translatesAutoresizingMaskIntoConstraints = false

        inputPill.addSubview(messageField)
        inputPill.addSubview(sendBtn)
        composerBar.addSubview(attachBtn)
        composerBar.addSubview(inputPill)
        composerBar.addSubview(emojiBtn)

        NSLayoutConstraint.activate([
            sidebarView.leadingAnchor.constraint(equalTo: directSplitRoot.leadingAnchor),
            sidebarView.topAnchor.constraint(equalTo: directSplitRoot.topAnchor),
            sidebarView.bottomAnchor.constraint(equalTo: directSplitRoot.bottomAnchor),
            sidebarView.widthAnchor.constraint(equalToConstant: sidebarWidth),

            sidebarDivider.leadingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            sidebarDivider.topAnchor.constraint(equalTo: directSplitRoot.topAnchor),
            sidebarDivider.bottomAnchor.constraint(equalTo: directSplitRoot.bottomAnchor),
            sidebarDivider.widthAnchor.constraint(equalToConstant: 1),

            rightChatPane.leadingAnchor.constraint(equalTo: sidebarDivider.trailingAnchor),
            rightChatPane.trailingAnchor.constraint(equalTo: directSplitRoot.trailingAnchor),
            rightChatPane.topAnchor.constraint(equalTo: directSplitRoot.topAnchor),
            rightChatPane.bottomAnchor.constraint(equalTo: directSplitRoot.bottomAnchor),

            searchContainer.topAnchor.constraint(equalTo: sidebarView.topAnchor, constant: 12),
            searchContainer.leadingAnchor.constraint(equalTo: sidebarView.leadingAnchor, constant: 12),
            searchContainer.trailingAnchor.constraint(equalTo: filterBtn.leadingAnchor, constant: -8),
            searchContainer.heightAnchor.constraint(equalToConstant: 30),

            searchIcon.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor, constant: 10),
            searchIcon.centerYAnchor.constraint(equalTo: searchContainer.centerYAnchor),
            searchField.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor, constant: 6),
            searchField.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor, constant: -10),
            searchField.centerYAnchor.constraint(equalTo: searchContainer.centerYAnchor),

            filterBtn.trailingAnchor.constraint(equalTo: sidebarView.trailingAnchor, constant: -12),
            filterBtn.centerYAnchor.constraint(equalTo: searchContainer.centerYAnchor),
            filterBtn.widthAnchor.constraint(equalToConstant: 24),
            filterBtn.heightAnchor.constraint(equalToConstant: 24),

            threadScroll.topAnchor.constraint(equalTo: searchContainer.bottomAnchor, constant: 8),
            threadScroll.leadingAnchor.constraint(equalTo: sidebarView.leadingAnchor),
            threadScroll.trailingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            threadScroll.bottomAnchor.constraint(equalTo: sidebarView.bottomAnchor),

            threadDoc.widthAnchor.constraint(equalTo: threadScroll.widthAnchor),
            threadStack.topAnchor.constraint(equalTo: threadDoc.topAnchor),
            threadStack.leadingAnchor.constraint(equalTo: threadDoc.leadingAnchor),
            threadStack.trailingAnchor.constraint(equalTo: threadDoc.trailingAnchor),
            threadStack.bottomAnchor.constraint(equalTo: threadDoc.bottomAnchor),

            emptySidebarLbl.centerXAnchor.constraint(equalTo: threadScroll.centerXAnchor),
            emptySidebarLbl.centerYAnchor.constraint(equalTo: threadScroll.centerYAnchor),
            emptySidebarLbl.leadingAnchor.constraint(equalTo: sidebarView.leadingAnchor, constant: 22),
            emptySidebarLbl.trailingAnchor.constraint(equalTo: sidebarView.trailingAnchor, constant: -22),

            chatScroll.topAnchor.constraint(equalTo: rightChatPane.topAnchor),
            chatScroll.leadingAnchor.constraint(equalTo: rightChatPane.leadingAnchor),
            chatScroll.trailingAnchor.constraint(equalTo: rightChatPane.trailingAnchor),
            chatScroll.bottomAnchor.constraint(equalTo: rightChatPane.bottomAnchor),

            chatDoc.widthAnchor.constraint(equalTo: chatScroll.widthAnchor),
            chatStack.topAnchor.constraint(equalTo: chatDoc.topAnchor),
            chatStack.leadingAnchor.constraint(equalTo: chatDoc.leadingAnchor),
            chatStack.trailingAnchor.constraint(equalTo: chatDoc.trailingAnchor),
            chatStack.bottomAnchor.constraint(equalTo: chatDoc.bottomAnchor),

            emptyChatStack.centerXAnchor.constraint(equalTo: rightChatPane.centerXAnchor),
            emptyChatStack.centerYAnchor.constraint(equalTo: rightChatPane.centerYAnchor),
            emptyChatStack.widthAnchor.constraint(lessThanOrEqualToConstant: 360),

            chatHeader.topAnchor.constraint(equalTo: rightChatPane.topAnchor),
            chatHeader.leadingAnchor.constraint(equalTo: rightChatPane.leadingAnchor),
            chatHeader.trailingAnchor.constraint(equalTo: rightChatPane.trailingAnchor),
            chatHeader.heightAnchor.constraint(equalToConstant: 64),

            chatHeaderDivider.topAnchor.constraint(equalTo: chatHeader.bottomAnchor),
            chatHeaderDivider.leadingAnchor.constraint(equalTo: rightChatPane.leadingAnchor),
            chatHeaderDivider.trailingAnchor.constraint(equalTo: rightChatPane.trailingAnchor),
            chatHeaderDivider.heightAnchor.constraint(equalToConstant: 1),

            headerAvatar.widthAnchor.constraint(equalToConstant: 30),
            headerAvatar.heightAnchor.constraint(equalToConstant: 30),
            headerNameBtn.heightAnchor.constraint(equalToConstant: 20),
            hStack.centerXAnchor.constraint(equalTo: chatHeader.centerXAnchor),
            hStack.centerYAnchor.constraint(equalTo: chatHeader.centerYAnchor),

            composeToBar.topAnchor.constraint(equalTo: chatHeaderDivider.bottomAnchor),
            composeToBar.leadingAnchor.constraint(equalTo: rightChatPane.leadingAnchor),
            composeToBar.trailingAnchor.constraint(equalTo: rightChatPane.trailingAnchor),
            composeToBar.heightAnchor.constraint(equalToConstant: 38),
            toLbl.leadingAnchor.constraint(equalTo: composeToBar.leadingAnchor, constant: 16),
            toLbl.centerYAnchor.constraint(equalTo: composeToBar.centerYAnchor),
            composeToField.leadingAnchor.constraint(equalTo: toLbl.trailingAnchor, constant: 8),
            composeToField.widthAnchor.constraint(equalToConstant: 200),
            composeHint.leadingAnchor.constraint(equalTo: composeToField.trailingAnchor, constant: 8),
            composeHint.trailingAnchor.constraint(lessThanOrEqualTo: cancelBtn.leadingAnchor, constant: -8),
            composeHint.centerYAnchor.constraint(equalTo: composeToBar.centerYAnchor),
            composeToField.centerYAnchor.constraint(equalTo: composeToBar.centerYAnchor),
            cancelBtn.trailingAnchor.constraint(equalTo: composeToBar.trailingAnchor, constant: -14),
            cancelBtn.centerYAnchor.constraint(equalTo: composeToBar.centerYAnchor),

            composerBar.leadingAnchor.constraint(equalTo: rightChatPane.leadingAnchor),
            composerBar.trailingAnchor.constraint(equalTo: rightChatPane.trailingAnchor),
            composerBar.bottomAnchor.constraint(equalTo: rightChatPane.bottomAnchor),
            composerBar.heightAnchor.constraint(equalToConstant: 54),

            attachBtn.leadingAnchor.constraint(equalTo: composerBar.leadingAnchor, constant: 14),
            attachBtn.centerYAnchor.constraint(equalTo: composerBar.centerYAnchor),
            inputPill.leadingAnchor.constraint(equalTo: attachBtn.trailingAnchor, constant: 10),
            inputPill.trailingAnchor.constraint(equalTo: emojiBtn.leadingAnchor, constant: -10),
            inputPill.centerYAnchor.constraint(equalTo: composerBar.centerYAnchor),
            inputPill.heightAnchor.constraint(equalToConstant: 34),
            messageField.leadingAnchor.constraint(equalTo: inputPill.leadingAnchor, constant: 14),
            messageField.trailingAnchor.constraint(equalTo: sendBtn.leadingAnchor, constant: -6),
            messageField.centerYAnchor.constraint(equalTo: inputPill.centerYAnchor),
            sendBtn.trailingAnchor.constraint(equalTo: inputPill.trailingAnchor, constant: -5),
            sendBtn.centerYAnchor.constraint(equalTo: inputPill.centerYAnchor),
            sendBtn.widthAnchor.constraint(equalToConstant: 26),
            sendBtn.heightAnchor.constraint(equalToConstant: 26),
            emojiBtn.trailingAnchor.constraint(equalTo: composerBar.trailingAnchor, constant: -14),
            emojiBtn.centerYAnchor.constraint(equalTo: composerBar.centerYAnchor),
            emojiBtn.widthAnchor.constraint(equalToConstant: 26),
            emojiBtn.heightAnchor.constraint(equalToConstant: 26)
        ])
    }

    private func buildNotificationsView() {
        notifRoot.wantsLayer = true
        notifRoot.translatesAutoresizingMaskIntoConstraints = false

        notifFilterSeg.selectedSegment = 0
        notifFilterSeg.segmentStyle = .rounded
        notifFilterSeg.target = self
        notifFilterSeg.action = #selector(notifFilterChanged(_:))

        notifBannersCheck.target = self
        notifBannersCheck.action = #selector(toggleMacBanners)
        notifBannersCheck.state = Prefs.bannersEnabled ? .on : .off

        let testBtn = NSButton(title: "Clear All", target: self, action: #selector(clearAllNotifications))
        testBtn.bezelStyle = .rounded
        testBtn.controlSize = .small

        connectorBtn.target = self
        connectorBtn.action = #selector(setUpConnector)
        connectorBtn.bezelStyle = .rounded
        connectorBtn.controlSize = .small

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        notifToolbar.orientation = .horizontal
        notifToolbar.alignment = .centerY
        notifToolbar.spacing = 10
        notifToolbar.translatesAutoresizingMaskIntoConstraints = false
        notifToolbar.addArrangedSubview(notifFilterSeg)
        notifToolbar.addArrangedSubview(spacer)
        notifToolbar.addArrangedSubview(notifBannersCheck)
        notifToolbar.addArrangedSubview(testBtn)
        notifToolbar.addArrangedSubview(connectorBtn)
        notifRoot.addSubview(notifToolbar)

        notifScroll.drawsBackground = false
        notifScroll.hasVerticalScroller = true
        notifScroll.borderType = .noBorder
        notifScroll.translatesAutoresizingMaskIntoConstraints = false

        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        notifStack.orientation = .vertical
        notifStack.alignment = .width
        notifStack.spacing = 10
        notifStack.edgeInsets = NSEdgeInsets(top: 8, left: 22, bottom: 24, right: 22)
        notifStack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(notifStack)
        notifScroll.documentView = doc
        notifRoot.addSubview(notifScroll)

        notifEmptyLbl.font = NSFont.systemFont(ofSize: 13)
        notifEmptyLbl.alignment = .center
        notifEmptyLbl.maximumNumberOfLines = 3
        notifEmptyLbl.translatesAutoresizingMaskIntoConstraints = false
        notifRoot.addSubview(notifEmptyLbl)

        NSLayoutConstraint.activate([
            notifToolbar.topAnchor.constraint(equalTo: notifRoot.topAnchor, constant: 14),
            notifToolbar.leadingAnchor.constraint(equalTo: notifRoot.leadingAnchor, constant: 22),
            notifToolbar.trailingAnchor.constraint(equalTo: notifRoot.trailingAnchor, constant: -22),

            notifScroll.topAnchor.constraint(equalTo: notifToolbar.bottomAnchor, constant: 10),
            notifScroll.leadingAnchor.constraint(equalTo: notifRoot.leadingAnchor),
            notifScroll.trailingAnchor.constraint(equalTo: notifRoot.trailingAnchor),
            notifScroll.bottomAnchor.constraint(equalTo: notifRoot.bottomAnchor),

            doc.widthAnchor.constraint(equalTo: notifScroll.widthAnchor),
            notifStack.topAnchor.constraint(equalTo: doc.topAnchor),
            notifStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            notifStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            notifStack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),

            notifEmptyLbl.centerXAnchor.constraint(equalTo: notifRoot.centerXAnchor),
            notifEmptyLbl.centerYAnchor.constraint(equalTo: notifRoot.centerYAnchor),
            notifEmptyLbl.widthAnchor.constraint(lessThanOrEqualToConstant: 360)
        ])
    }

    // MARK: Mode Switching

    @objc private func modeSegmentChanged(_ sender: NSSegmentedControl) {
        if let m = PrimaryMode(rawValue: sender.selectedSegment) {
            UserDefaults.standard.set(m.rawValue, forKey: "MessagesTab")
            switchToMode(m)
        }
    }

    @objc private func jumpToRCSTab() { switchToMode(.rcsFull) }

    func switchToMode(_ mode: PrimaryMode) {
        currentMode = mode
        modeSegment.selectedSegment = mode.rawValue
        contentHost.subviews.forEach { $0.removeFromSuperview() }

        let childView: NSView
        switch mode {
        case .rcsFull:
            childView = rcsSyncVC.view
            rcsSyncVC.ensureLoaded(darkMode: currentTheme.isDark)
        case .directChats:
            childView = directSplitRoot
            reloadDirectSidebar()
            reloadDirectTranscript(scrollToBottom: true)
        case .notifications:
            childView = notifRoot
            reloadNotificationsFeed()
        }

        childView.translatesAutoresizingMaskIntoConstraints = false
        contentHost.addSubview(childView)
        NSLayoutConstraint.activate([
            childView.topAnchor.constraint(equalTo: contentHost.topAnchor),
            childView.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),
            childView.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            childView.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor)
        ])
    }

    // MARK: State Observation

    private func observeState() {
        NotificationCenter.default.addObserver(self, selector: #selector(handleDeviceUpdate), name: .deviceManagerDidUpdate, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleMessagesUpdate), name: .messageStoreDidUpdate, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleNotificationsUpdate), name: .deviceManagerDidUpdateNotifications, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleIconsUpdate), name: .phoneIconsDidChange, object: nil)
        handleDeviceUpdate()
        handleMessagesUpdate()
        handleNotificationsUpdate()
    }

    @objc private func handleIconsUpdate() {
        shownThreads = nil
        reloadDirectSidebar()
        reloadNotificationsFeed(force: true)
    }

    @objc func handleDeviceUpdate() {
        let dm = DeviceManager.shared
        if let dev = dm.activeDevice {
            phoneStatusBtn.title = "  ● \(dev.model)\(dm.batteryText.map { " • " + $0 } ?? "")  "
            phoneStatusBtn.contentTintColor = NSColor(srgbRed: 0.16, green: 0.80, blue: 0.32, alpha: 1)
        } else if dm.isManuallyDisconnected {
            phoneStatusBtn.title = "  ○ Disconnected  "
            phoneStatusBtn.contentTintColor = currentTheme.textSecondary
        } else if dm.unauthorizedCount > 0 {
            phoneStatusBtn.title = "  ● Tap Allow on Your Phone  "
            phoneStatusBtn.contentTintColor = .systemOrange
        } else {
            phoneStatusBtn.title = "  ○ Not Connected  "
            phoneStatusBtn.contentTintColor = currentTheme.textSecondary
        }

        let screenOpen = mirrorController?.window?.isVisible == true
        phoneScreenBtn.applyTheme(currentTheme, activeTint: screenOpen ? currentTheme.appleBlue : nil)
        connectorBtn.isHidden = dm.activeDevice == nil || ConnectorManager.shared.isConnected
        updateComposer()
        ConnectorSetup.offerIfNeeded(over: window)
    }

    @objc private func handleMessagesUpdate() {
        if selectedThreadId == nil && !isComposingNew, let first = filteredThreads().first {
            selectedThreadId = first.id
        }
        if window?.isKeyWindow == true, currentMode == .directChats, let id = selectedThreadId { AndroidMessageStore.shared.markRead(id) }
        reloadDirectSidebar()
        reloadDirectTranscript(scrollToBottom: false)
    }

    @objc private func handleNotificationsUpdate() {
        let count = DeviceManager.shared.notifications.items.filter { !$0.isSilent && !$0.isLive }.count
        modeSegment.setLabel(count > 0 ? "Notifications (\(count))" : "Notifications", forSegment: 2)
        reloadNotificationsFeed()
        updateComposer()
    }

    // MARK: Direct Chats Rendering

    private func filteredThreads() -> [ChatThread] {
        var list = AndroidMessageStore.shared.threads
        switch directFilter {
        case "sms": list = list.filter { $0.isSMS }
        case "apps": list = list.filter { !$0.isSMS }
        case "unread": list = list.filter { $0.hasUnread }
        default: break
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.displayName.lowercased().contains(q)
                || $0.address.lowercased().contains(q)
                || $0.lastPreview.lowercased().contains(q)
                || $0.sourceName.lowercased().contains(q)
            }
        }
        return list
    }

    private func reloadDirectSidebar() {
        let list = Array(filteredThreads().prefix(200))
        let selection = isComposingNew ? nil : selectedThreadId
        guard list != shownThreads || selection != shownSelection || list.isEmpty else { return }
        shownThreads = list
        shownSelection = selection
        threadStack.arrangedSubviews.forEach { threadStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        emptySidebarLbl.isHidden = !list.isEmpty

        if list.isEmpty {
            if !searchQuery.isEmpty { emptySidebarLbl.stringValue = "No conversations match “\(searchQuery)”." }
            else if AndroidMessageStore.shared.smsAccessBlocked {
                emptySidebarLbl.stringValue = "Your phone doesn't let this app read text messages. Set up the Connector, or use the Google Messages tab."
            } else { emptySidebarLbl.stringValue = "Conversations appear here when your phone connects." }
            return
        }

        for thread in list {
            let row = ConversationRowView(
                thread: thread,
                selected: thread.id == selectedThreadId && !isComposingNew,
                theme: currentTheme
            ) { [weak self] picked in
                self?.selectThread(picked)
            }
            threadStack.addArrangedSubview(row)
        }
    }

    func selectThread(_ thread: ChatThread) {
        isComposingNew = false
        composeToBar.isHidden = true
        selectedThreadId = thread.id
        AndroidMessageStore.shared.markRead(thread.id)
        reloadDirectSidebar()
        reloadDirectTranscript(scrollToBottom: true)
        updateComposer()
        window?.makeFirstResponder(messageField)
    }

    /// Says how a message will be sent, before it's typed.
    private func updateComposer() {
        guard !isComposingNew, let thread = currentThread() else { messageField.placeholderString = "Text Message"; return }
        if AndroidMessageStore.shared.replyKey(for: thread) != nil {
            messageField.placeholderString = "Reply in \(thread.isSMS ? "Messages" : thread.sourceName)"
        } else if thread.isSMS && !thread.isGroup { messageField.placeholderString = "Text Message (SMS)" }
        else { messageField.placeholderString = "Finish on your phone in \(thread.isGroup ? "Messages" : thread.sourceName)" }
    }


    /// Opens a clicked notification: chats open here, and everything else opens on the phone's screen.
    func open(_ item: AndroidNotificationItem) {
        let id = "\(item.packageName)|\(item.conversation.lowercased())"
        let name = item.conversation.lowercased()
        if item.isMessaging, let match = AndroidMessageStore.shared.threads.first(where: { $0.id == id })
            ?? AndroidMessageStore.shared.threads.first(where: { $0.isSMS && item.appName.contains("Messages") && $0.displayName.lowercased() == name }) {
            showWindow(nil)
            window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            switchToMode(.directChats)
            selectThread(match)
        } else { mirrorController?.openApp(item.packageName) }
    }

    private func currentThread() -> ChatThread? {
        guard let id = selectedThreadId else { return nil }
        return AndroidMessageStore.shared.threads.first { $0.id == id }
    }

    private func reloadDirectTranscript(scrollToBottom: Bool) {
        let current = isComposingNew ? nil : currentThread()
        let next = (id: current?.id, messages: Array((current?.messages ?? []).suffix(120)), composing: isComposingNew)
        if let old = shownTranscript, old.id == next.id, old.messages == next.messages, old.composing == next.composing {
            if scrollToBottom { scrollTranscriptToBottom() }
            return
        }
        // Keep someone's place if they've scrolled up to read, unless this is a different conversation.
        let follow = scrollToBottom || shownTranscript?.id != next.id || isTranscriptAtBottom
        shownTranscript = next
        chatStack.arrangedSubviews.forEach { chatStack.removeArrangedSubview($0); $0.removeFromSuperview() }

        if isComposingNew {
            emptyChatStack.isHidden = true
            headerAvatar.configure(name: "New")
            headerNameBtn.title = "  New Message  "
            return
        }

        guard let thread = currentThread() else {
            emptyChatStack.isHidden = false
            headerAvatar.configure(name: "Messages")
            headerNameBtn.title = "  All Chats  "
            return
        }

        emptyChatStack.isHidden = true
        headerAvatar.configure(name: thread.displayName, appPackage: thread.isSMS ? nil : thread.packageName)
        headerNameBtn.title = "  \(thread.displayName) ›  "

        let msgs = next.messages
        let isGroup = thread.isGroup || Set(msgs.filter { !$0.isOutgoing }.map { $0.senderName }).count > 1
        var lastHeaderDate: Date?
        for (idx, msg) in msgs.enumerated() {
            if lastHeaderDate == nil || msg.date.timeIntervalSince(lastHeaderDate!) > 1800 {
                let tsLbl = NSTextField(labelWithString: Self.formatDividerTimestamp(msg.date))
                tsLbl.font = NSFont.systemFont(ofSize: 11, weight: .medium)
                tsLbl.textColor = currentTheme.textSecondary
                let wrap = NSView()
                wrap.translatesAutoresizingMaskIntoConstraints = false
                tsLbl.translatesAutoresizingMaskIntoConstraints = false
                wrap.addSubview(tsLbl)
                NSLayoutConstraint.activate([
                    tsLbl.centerXAnchor.constraint(equalTo: wrap.centerXAnchor),
                    tsLbl.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 10),
                    tsLbl.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -6)
                ])
                chatStack.addArrangedSubview(wrap)
                lastHeaderDate = msg.date
            }
            let isLastInGroup = (idx + 1 >= msgs.count) || msgs[idx + 1].isOutgoing != msg.isOutgoing
            let isFirstInGroup = idx == 0 || msgs[idx - 1].senderName != msg.senderName
            let sender = isGroup && !msg.isOutgoing && isFirstInGroup ? msg.senderName : nil
            // Show only what's known. Android doesn't tell us whether a text message was delivered.
            let caption = msg.status == "Sent" && idx != msgs.count - 1 ? nil : msg.status
            chatStack.addArrangedSubview(MessageBubbleRowView(message: msg, showTail: isLastInGroup, senderCaption: sender, statusCaption: caption, theme: currentTheme))
        }

        if follow { scrollTranscriptToBottom() }
    }

    private var isTranscriptAtBottom: Bool {
        guard let doc = chatScroll.documentView else { return true }
        return chatScroll.contentView.bounds.maxY >= doc.frame.height - 60
    }

    private func scrollTranscriptToBottom() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let doc = self.chatScroll.documentView else { return }
            doc.layoutSubtreeIfNeeded()
            let bottomY = max(0, doc.frame.height - self.chatScroll.contentView.bounds.height)
            self.chatScroll.contentView.scroll(to: NSPoint(x: 0, y: bottomY))
            self.chatScroll.reflectScrolledClipView(self.chatScroll.contentView)
        }
    }

    // MARK: All Notifications Rendering

    @objc private func notifFilterChanged(_ sender: NSSegmentedControl) {
        notifFilterIdx = sender.selectedSegment
        reloadNotificationsFeed()
    }

    private var shownNotifications: [AndroidNotificationItem]?

    private func reloadNotificationsFeed(force: Bool = false) {
        let all = DeviceManager.shared.notifications.items
        let filtered: [AndroidNotificationItem]
        switch notifFilterIdx {
        case 1: filtered = all.filter { $0.isMessaging }
        case 2: filtered = all.filter { !$0.isMessaging }
        default: filtered = all
        }
        guard force || filtered != shownNotifications else { return }
        // Don't take a half-written reply away. The list catches up at the next change.
        if notifStack.arrangedSubviews.contains(where: { ($0 as? NotificationFeedCard)?.isReplying == true }) { return }
        shownNotifications = filtered
        notifStack.arrangedSubviews.forEach { notifStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        notifEmptyLbl.isHidden = !filtered.isEmpty
        for item in filtered {
            notifStack.addArrangedSubview(NotificationFeedCard(item: item, theme: currentTheme) { [weak self] in self?.open($0) })
        }
    }

    // MARK: NSTextFieldDelegate & Actions

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        if field === searchField {
            searchQuery = field.stringValue
            reloadDirectSidebar()
        } else if field === composeToField {
            showContactSuggestions()
        } else if field === messageField {
            sendBtn.isHidden = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if control === messageField { sendCurrentMessage(); return true }
            if control === composeToField { window?.makeFirstResponder(messageField); return true }
        }
        return false
    }

    /// Offers matching contacts while a name is typed into the To field.
    private func showContactSuggestions() {
        contactMatches = AndroidMessageStore.shared.searchContacts(composeToField.stringValue)
        composeHint.stringValue = contactMatches.first.map { "↩ \($0.name), \(PhoneNumbers.format($0.number))" } ?? ""
    }

    /// The number for what's in the To field: the best matching contact, or the number itself.
    private func composeAddress() -> String? {
        let typed = composeToField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if PhoneNumbers.isDialable(typed) { return typed }
        return contactMatches.first?.number
    }

    @objc func sendCurrentMessage() {
        let text = messageField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let store = AndroidMessageStore.shared

        if !isComposingNew, let thread = currentThread() {
            if let key = store.replyKey(for: thread) {
                clearMessageField()
                store.reply(in: thread, notificationKey: key, body: text)
                return
            }
            if !thread.isSMS || thread.isGroup {
                // Only the app itself can send this one, so open it with the text ready to paste.
                clearMessageField()
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                mirrorController?.openApp(thread.packageName)
                mirrorController?.showToast("Your text is copied. Paste it with ⌘V.")
                return
            }
            clearMessageField()
            sendSMS(text, to: thread.address)
            return
        }
        guard isComposingNew, let address = composeAddress() else {
            composeHint.stringValue = "Enter a phone number or a contact's name"
            window?.makeFirstResponder(composeToField)
            return
        }
        clearMessageField()
        isComposingNew = false
        composeToBar.isHidden = true
        selectedThreadId = PhoneNumbers.key(address)
        sendSMS(text, to: address)
    }

    private func clearMessageField() {
        messageField.stringValue = ""
        sendBtn.isHidden = true
    }

    private func sendSMS(_ text: String, to address: String) {
        AndroidMessageStore.shared.sendSMS(to: address, body: text) { [weak self] needsPhone in
            guard needsPhone else { return }
            guard let serial = DeviceManager.shared.activeDevice?.serial else {
                self?.messageField.stringValue = text // don't lose what they wrote
                self?.sendBtn.isHidden = false
                FloatingBannerManager.shared.showMessage(title: "Message not sent", body: "Connect your phone and try again.")
                return
            }
            self?.showPhoneScreenDocked()
            ADBTool.shared.openComposer(serial: serial, to: address, body: text)
            self?.mirrorController?.showToast("Press Send on your phone to send this")
        }
    }

    @objc func startNewCompose() {
        if currentMode == .rcsFull {
            rcsSyncVC.triggerNewChat()
            return
        }
        switchToMode(.directChats)
        isComposingNew = true
        composeToField.stringValue = ""
        composeHint.stringValue = ""
        contactMatches = []
        composeToBar.isHidden = false
        reloadDirectSidebar()
        reloadDirectTranscript(scrollToBottom: false)
        window?.makeFirstResponder(composeToField)
    }

    @objc private func cancelNewCompose() {
        isComposingNew = false
        composeToBar.isHidden = true
        reloadDirectSidebar()
        reloadDirectTranscript(scrollToBottom: true)
    }

    @objc private func attachFileTapped() {
        guard let serial = DeviceManager.shared.activeDevice?.serial else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            ADBTool.shared.send(serial: serial, url: url) { _, message in
                FloatingBannerManager.shared.showMessage(title: Branding.appName, body: message)
            }
        }
    }

    @objc private func openEmojiPicker() {
        window?.makeFirstResponder(messageField)
        NSApp.orderFrontCharacterPalette(nil)
    }

    @objc private func showFilterMenu(_ sender: NSButton) {
        let menu = NSMenu()
        for (title, key) in [("All Chats", "all"), ("SMS & MMS", "sms"), ("Other Apps", "apps"), ("Unread", "unread")] {
            let mi = NSMenuItem(title: title, action: #selector(selectFilter(_:)), keyEquivalent: "")
            mi.target = self; mi.representedObject = key; mi.state = (directFilter == key) ? .on : .off
            menu.addItem(mi)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func selectFilter(_ sender: NSMenuItem) {
        if let key = sender.representedObject as? String { directFilter = key; reloadDirectSidebar() }
    }

    @objc func syncMessagesNow() {
        AndroidMessageStore.shared.syncNow()
        DeviceManager.shared.notifications.reload()
        if currentMode == .rcsFull { rcsSyncVC.reload() }
    }

    @objc private func showContactMenu(_ sender: NSButton) {
        guard let thread = currentThread() else { return }
        let menu = NSMenu()
        if !thread.address.isEmpty {
            let call = NSMenuItem(title: "Call from Phone", action: #selector(callActiveContact), keyEquivalent: "")
            call.target = self; menu.addItem(call)
        }
        let openPhone = NSMenuItem(title: "Open in Phone Screen", action: #selector(openActiveOnPhone), keyEquivalent: "")
        openPhone.target = self; menu.addItem(openPhone)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func callActiveContact() {
        guard let serial = DeviceManager.shared.activeDevice?.serial, let addr = currentThread()?.address, !addr.isEmpty else { return }
        showPhoneScreenDocked()
        ADBTool.shared.openDialer(serial: serial, number: addr)
    }

    @objc private func openActiveOnPhone() {
        guard let thread = currentThread() else { return }
        showPhoneScreenDocked()
        if let serial = DeviceManager.shared.activeDevice?.serial {
            if thread.isSMS && !thread.address.isEmpty {
                ADBTool.shared.openComposer(serial: serial, to: thread.address, body: nil)
            } else { mirrorController?.openApp(thread.packageName) }
        }
    }

    @objc func showPhoneMenu(_ sender: NSView) {
        let dm = DeviceManager.shared
        let menu = NSMenu()

        let status = NSMenuItem(title: dm.statusSummary, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        if dm.activeDevice != nil {
            let screenOpen = mirrorController?.window?.isVisible == true
            let scr = NSMenuItem(title: screenOpen ? "Hide Phone Screen" : "Show Phone Screen", action: #selector(togglePhoneScreen), keyEquivalent: "")
            scr.target = self; menu.addItem(scr)

            if dm.activeDevice?.isWireless == false {
                let wifi = NSMenuItem(title: "Switch from USB to Wi-Fi", action: #selector(switchUSBToWiFi), keyEquivalent: "")
                wifi.target = self; menu.addItem(wifi)
            }

            let disc = NSMenuItem(title: "Disconnect Mobile", action: #selector(disconnectMobile), keyEquivalent: "")
            disc.target = self; menu.addItem(disc)
        } else {
            let recon = NSMenuItem(title: "Reconnect Mobile", action: #selector(reconnectMobile), keyEquivalent: "")
            recon.target = self; menu.addItem(recon)
        }

        let qr = NSMenuItem(title: "Pair Phone Wirelessly (QR Code)…", action: #selector(openQRPairing), keyEquivalent: "")
        qr.target = self; menu.addItem(qr)

        if dm.activeDevice != nil && !ConnectorManager.shared.isConnected {
            let c = NSMenuItem(title: "Set Up the Connector…", action: #selector(setUpConnector), keyEquivalent: "")
            c.target = self; menu.addItem(c)
        }
        menu.addItem(.separator())
        let banners = NSMenuItem(title: "Show Notification Banners", action: #selector(toggleMacBanners), keyEquivalent: "")
        banners.target = self; banners.state = Prefs.bannersEnabled ? .on : .off
        menu.addItem(banners)

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: "")
        settings.target = self; menu.addItem(settings)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc func disconnectMobile() {
        DeviceManager.shared.disconnectCurrentDevice()
        handleDeviceUpdate()
        reloadDirectSidebar()
        reloadNotificationsFeed()
    }

    @objc func reconnectMobile() {
        DeviceManager.shared.reconnect()
        handleDeviceUpdate()
    }

    @objc private func switchUSBToWiFi() {
        DeviceManager.shared.switchUSBToWiFi { _, message in
            FloatingBannerManager.shared.showMessage(title: Branding.appName, body: message)
        }
    }
    @objc private func setUpConnector() { ConnectorSetup.present(over: window) }
    @objc private func openSettings() { onOpenSettings?() }
    @objc private func clearAllNotifications() { DeviceManager.shared.notifications.clearAll() }

    @objc private func toggleMacBanners() {
        Prefs.bannersEnabled.toggle()
        notifBannersCheck.state = Prefs.bannersEnabled ? .on : .off
    }

    @objc func togglePhoneScreen() {
        guard let mirror = mirrorController else { return }
        if mirror.window?.isVisible == true {
            mirror.closePhoneWindow()
        } else {
            showPhoneScreenDocked()
        }
        handleDeviceUpdate()
    }

    func showPhoneScreenDocked() {
        guard let mirror = mirrorController else { return }
        if let mainWin = window, let mirrorWin = mirror.window, let screen = mainWin.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            var x = mainWin.frame.maxX + 16
            if x + mirrorWin.frame.width > visible.maxX {
                x = max(visible.minX + 12, visible.maxX - mirrorWin.frame.width - 16)
            }
            let y = round(mainWin.frame.midY - mirrorWin.frame.height / 2)
            let clampedY = max(visible.minY + 12, min(y, visible.maxY - mirrorWin.frame.height - 12))
            mirrorWin.setFrameOrigin(NSPoint(x: x, y: clampedY))
        }
        mirror.presentMirrorWindow()
        handleDeviceUpdate()
    }

    @objc func openQRPairing() { mirrorController?.actionShowQRPairing() }

    private static func formatDividerTimestamp(_ date: Date) -> String {
        let cal = Calendar.current
        let tf = DateFormatter(); tf.timeStyle = .short
        if cal.isDateInToday(date) { return "Today \(tf.string(from: date))" }
        if cal.isDateInYesterday(date) { return "Yesterday \(tf.string(from: date))" }
        let df = DateFormatter(); df.dateFormat = "MMM d, h:mm a"; return df.string(from: date)
    }
}
