import Cocoa

// MARK: - Custom macOS Hover Bar Controls

final class TrafficDotButton: NSButton {
    private let dotColor: NSColor
    private let symbolText: String
    private var hovered = false

    init(color: NSColor, symbol: String, target: AnyObject?, action: Selector) {
        self.dotColor = color
        self.symbolText = symbol
        super.init(frame: NSRect(x: 0, y: 0, width: 12, height: 12))
        self.isBordered = false
        self.title = ""
        self.target = target
        self.action = action
        setAccessibilityLabel(symbol == "×" ? "Close" : "Minimize")
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        dotColor.setFill()
        NSBezierPath(ovalIn: bounds).fill()
        if hovered {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9, weight: .bold),
                .foregroundColor: NSColor.black.withAlphaComponent(0.65)
            ]
            let s = NSAttributedString(string: symbolText, attributes: attrs)
            let sz = s.size()
            s.draw(at: NSPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2 - 0.5))
        }
    }
}

final class HoverIconButton: NSButton {
    init(symbol: String, tooltip: String, target: AnyObject?, action: Selector) {
        super.init(frame: NSRect(x: 0, y: 0, width: 25, height: 24))
        self.isBordered = false
        self.title = ""
        self.toolTip = tooltip
        self.target = target
        self.action = action
        updateSymbol(symbol, tooltip: tooltip)
        self.contentTintColor = NSColor.white.withAlphaComponent(0.88)
        self.wantsLayer = true
        self.layer?.cornerRadius = 6
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
    }
    required init?(coder: NSCoder) { fatalError() }

    func updateSymbol(_ symbol: String, tooltip: String? = nil) {
        let cfg = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
        self.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip ?? self.toolTip)?.withSymbolConfiguration(cfg)
        if let t = tooltip { self.toolTip = t }
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
    }
    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    func setActiveTint(_ active: Bool) {
        contentTintColor = active ? NSColor.systemTeal : NSColor.white.withAlphaComponent(0.88)
    }
}

final class DraggableView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

final class PhoneWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Bluetooth-Style Nearby Card

final class NearbyDeviceRowView: NSView {
    private let phone: NearbyPhone
    private let onConnect: (NearbyPhone) -> Void
    private let onPairPIN: (NearbyPhone, String) -> Void
    private var pinField: NSTextField?

    init(phone: NearbyPhone, onConnect: @escaping (NearbyPhone) -> Void, onPairPIN: @escaping (NearbyPhone, String) -> Void) {
        self.phone = phone
        self.onConnect = onConnect
        self.onPairPIN = onPairPIN
        super.init(frame: .zero)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        layer?.cornerRadius = 14
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        let sym = phone.isPairingMode ? "wave.3.right.circle.fill" : "candybarphone"
        let cfg = NSImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        icon.image = NSImage(systemSymbolName: sym, accessibilityDescription: "Phone")?.withSymbolConfiguration(cfg)
        icon.contentTintColor = phone.isPairingMode ? .systemGreen : .systemTeal
        icon.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: phone.displayName)
        title.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        title.textColor = .white
        title.lineBreakMode = .byTruncatingTail

        let sub = NSTextField(labelWithString: phone.isPairingMode ? "Ready to pair. Enter the 6-digit code." : (phone.isPairedKnown ? "Paired" : "On your Wi-Fi"))
        sub.font = NSFont.systemFont(ofSize: 10.5)
        sub.textColor = NSColor.white.withAlphaComponent(0.55)

        let textStack = NSStackView(views: [title, sub])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1
        textStack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(icon)
        addSubview(textStack)

        if phone.isPairingMode {
            let field = NSTextField(string: "")
            field.placeholderString = "6-digit code"
            field.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            field.translatesAutoresizingMaskIntoConstraints = false
            self.pinField = field

            let pairBtn = NSButton(title: "Pair", target: self, action: #selector(pairTapped))
            pairBtn.bezelStyle = .rounded
            pairBtn.controlSize = .small
            pairBtn.translatesAutoresizingMaskIntoConstraints = false

            addSubview(field)
            addSubview(pairBtn)

            NSLayoutConstraint.activate([
                heightAnchor.constraint(equalToConstant: 78),
                icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
                icon.topAnchor.constraint(equalTo: topAnchor, constant: 12),

                textStack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
                textStack.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
                textStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

                field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
                field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
                field.trailingAnchor.constraint(equalTo: pairBtn.leadingAnchor, constant: -8),

                pairBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
                pairBtn.centerYAnchor.constraint(equalTo: field.centerYAnchor)
            ])
        } else {
            let btn = NSButton(title: "Connect", target: self, action: #selector(connectTapped))
            btn.bezelStyle = .rounded
            btn.controlSize = .small
            btn.translatesAutoresizingMaskIntoConstraints = false
            addSubview(btn)

            NSLayoutConstraint.activate([
                heightAnchor.constraint(equalToConstant: 52),
                icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
                icon.centerYAnchor.constraint(equalTo: centerYAnchor),

                textStack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
                textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
                textStack.trailingAnchor.constraint(lessThanOrEqualTo: btn.leadingAnchor, constant: -8),

                btn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
                btn.centerYAnchor.constraint(equalTo: centerYAnchor)
            ])
        }
    }

    @objc private func connectTapped() { onConnect(phone) }
    @objc private func pairTapped() { onPairPIN(phone, pinField?.stringValue ?? "") }
}

