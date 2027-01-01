import Cocoa

protocol MessagingDockDelegate: AnyObject {
    func messagingDock(_ dock: MessagingDockView, didSelect platform: MessagingPlatform)
}

final class MessagingPillButton: NSButton {
    let platform: MessagingPlatform
    private var isSelectedApp = false
    private var isHovered = false

    init(platform: MessagingPlatform, target: AnyObject?, action: Selector) {
        self.platform = platform
        super.init(frame: .zero)
        self.isBordered = false
        self.title = ""
        self.target = target
        self.action = action
        self.toolTip = platform.name

        updateIcon()
        self.imagePosition = .imageOnly
        setAccessibilityLabel(platform.name)

        self.wantsLayer = true
        self.layer?.cornerRadius = 11
        self.layer?.masksToBounds = true
        self.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            self.widthAnchor.constraint(equalToConstant: 32),
            self.heightAnchor.constraint(equalToConstant: 28)
        ])

        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
    }
    required init?(coder: NSCoder) { fatalError() }

    func updateIcon() {
        image = AppIconRenderer.shared.iconImage(for: platform.packageName ?? "", size: 22)
    }

    func setSelected(_ selected: Bool) {
        isSelectedApp = selected
        updateVisuals()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateVisuals()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateVisuals()
    }

    private func updateVisuals() {
        if isSelectedApp {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.22).cgColor
            layer?.borderWidth = 1
            layer?.borderColor = NSColor.white.withAlphaComponent(0.4).cgColor
        } else if isHovered {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
            layer?.borderWidth = 0
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
            layer?.borderWidth = 0
        }
    }
}

final class MessagingDockView: NSVisualEffectView {
    weak var dockDelegate: MessagingDockDelegate?

    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private var buttons: [MessagingPillButton] = []
    private(set) var platforms: [MessagingPlatform] = []
    private var activeID: String?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        NotificationCenter.default.addObserver(self, selector: #selector(iconsChanged), name: .phoneIconsDidChange, object: nil)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.cornerRadius = 18
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor

        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 6
        stackView.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let docView = NSView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(stackView)
        scrollView.documentView = docView
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            stackView.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: docView.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
            docView.heightAnchor.constraint(equalTo: scrollView.heightAnchor)
        ])
    }

    func configure(platforms: [MessagingPlatform]) {
        self.platforms = platforms
        buttons.forEach { stackView.removeArrangedSubview($0); $0.removeFromSuperview() }
        buttons.removeAll()

        for p in platforms {
            let btn = MessagingPillButton(platform: p, target: self, action: #selector(appClicked(_:)))
            btn.setSelected(p.id == activeID)
            stackView.addArrangedSubview(btn)
            buttons.append(btn)
        }
    }

    func markActive(id: String) {
        activeID = id
        for b in buttons {
            b.setSelected(b.platform.id == id)
        }
    }

    @objc private func iconsChanged() { buttons.forEach { $0.updateIcon() } }

    @objc private func appClicked(_ sender: MessagingPillButton) {
        markActive(id: sender.platform.id)
        dockDelegate?.messagingDock(self, didSelect: sender.platform)
    }
}
