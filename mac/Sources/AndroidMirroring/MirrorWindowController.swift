import Cocoa
import CoreMedia
import MirrorCore

/// The phone window: the mirrored screen, a toolbar that appears at the top, and the pairing screens.
final class MirrorWindowController: NSWindowController, NSWindowDelegate, ScrcpySessionDelegate, MirrorScreenDelegate, MessagingDockDelegate, NSMenuItemValidation {
    var onVisibilityChanged: (() -> Void)?
    var onOpenLauncher: (() -> Void)?
    var onOpenMessages: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    private static let actualHeight = 720.0
    private static let heights = 420.0...1400.0

    private let barHeight: CGFloat = 34
    private let barGap: CGFloat = 6
    private let dockHeight: CGFloat = 40
    private let dockGap: CGFloat = 8
    private let bezelPad: CGFloat = 11

    private let rootView = DraggableView()
    private let hoverBar = NSVisualEffectView()
    private let hoverBarDragOverlay = DraggableView()
    private let phoneBody = DraggableView()
    private let screenView = MirrorScreenView()
    private let messagingDock = MessagingDockView()
    private let statusOverlay = NSView()
    private let toastLabel = NSTextField(labelWithString: "")
    private var toastWork: DispatchWorkItem?

    private let deviceTitleLabel = NSTextField(labelWithString: Branding.appName)
    private var moreBtn: HoverIconButton!
    private var recordBtn: HoverIconButton!

    // Shown in place of the phone's screen while there's no connection.
    private let nearbyContainer = NSView()
    private let statusIconView = NSImageView()
    private let spinner = NSProgressIndicator()
    private let statusTitleLabel = NSTextField(labelWithString: "Connect Your Phone")
    private let statusSubtitleLabel = NSTextField(wrappingLabelWithString: "")
    private let nearbyStack = NSStackView()
    private let qrStartBtn = NSButton(title: "Pair New Phone with QR Code", target: nil, action: nil)
    private let usbHintLabel = NSTextField(wrappingLabelWithString: "Or connect a USB cable. Either way, first turn on Developer options on your phone: Settings → About phone → tap Build number seven times.")

    private let qrContainer = NSView()
    private let qrCard = NSView()
    private let qrImageView = NSImageView()
    private let qrTitleLabel = NSTextField(labelWithString: "Scan with Your Phone")
    private let qrStepsLabel = NSTextField(wrappingLabelWithString: "On your phone, open Settings → Developer options → Wireless debugging, then choose “Pair device with QR code”.\nThe phone's normal camera app can't read this code.")
    private let qrStatusLabel = NSTextField(wrappingLabelWithString: "")
    private let qrBackBtn = NSButton(title: "Back", target: nil, action: nil)

    private var session: ScrcpySession?
    private let clipboard = ClipboardSync()
    private var isConnected = false
    private var recorder: ScreenRecorder?
    /// Kept after it stops, so that quitting can wait for the file to be finished.
    private var lastRecorder: ScreenRecorder?
    /// Turned off by hand for this session, or by the setting.
    private var isPhoneScreenOff = false
    private var isAlwaysOnTop = false
    private var isAudioMuted = false
    private var isPairing = false
    private var shownNearby: [NearbyPhone]?
    private var retryWork: DispatchWorkItem?
    private var failures = 0
    private var currentAspect: CGFloat = 9.0 / 20.0
    private var hideBarWorkItem: DispatchWorkItem?
    private var isMenuOpen = false

    init() {
        let h = CGFloat(Prefs.phoneHeight)
        let win = PhoneWindow(contentRect: NSRect(x: 0, y: 0, width: round(h * 9 / 20) + 22, height: h + 40),
                              styleMask: [.borderless, .miniaturizable, .resizable], backing: .buffered, defer: false)
        win.title = Branding.appName
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.isReleasedWhenClosed = false
        win.collectionBehavior = [.managed, .fullScreenAuxiliary]
        win.center()
        super.init(window: win)
        win.delegate = self
        buildUI()
        fitWindow(animated: false)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(handleDeviceManagerUpdate), name: .deviceManagerDidUpdate, object: nil)
        center.addObserver(self, selector: #selector(handlePairingStatusUpdate), name: .deviceManagerDidUpdatePairingStatus, object: nil)
        center.addObserver(self, selector: #selector(handleManualDisconnect), name: .deviceManagerDidDisconnectManually, object: nil)
        // The phone drops the connection while the Mac sleeps, so connect again as soon as it wakes.
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(macDidWake), name: NSWorkspace.didWakeNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    var isOpen: Bool { window?.isVisible == true || window?.isMiniaturized == true }

    private var isDockVisible: Bool {
        isConnected && Prefs.showMessagingDock && !DeviceManager.shared.installedMessagingApps.isEmpty
    }

    // MARK: Views

    private func buildUI() {
        guard let win = window, let content = win.contentView else { return }
        rootView.wantsLayer = true
        rootView.frame = content.bounds
        rootView.autoresizingMask = [.width, .height]
        win.contentView = rootView

        hoverBar.material = .hudWindow
        hoverBar.blendingMode = .behindWindow
        hoverBar.state = .active
        hoverBar.wantsLayer = true
        hoverBar.layer?.cornerRadius = 13
        hoverBar.layer?.masksToBounds = true
        hoverBar.layer?.borderWidth = 1
        hoverBar.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        hoverBar.appearance = NSAppearance(named: .darkAqua)
        rootView.addSubview(hoverBar)
        hoverBarDragOverlay.autoresizingMask = [.width, .height]
        hoverBar.addSubview(hoverBarDragOverlay)

        let closeDot = TrafficDotButton(color: NSColor(calibratedRed: 1.0, green: 0.37, blue: 0.34, alpha: 1), symbol: "×", target: self, action: #selector(closePhoneWindow))
        let minDot = TrafficDotButton(color: NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.18, alpha: 1), symbol: "–", target: self, action: #selector(minimizeWindow))
        deviceTitleLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        deviceTitleLabel.textColor = NSColor.white.withAlphaComponent(0.9)
        deviceTitleLabel.lineBreakMode = .byTruncatingTail
        deviceTitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let back = HoverIconButton(symbol: "chevron.backward", tooltip: "Back (⌘[)", target: self, action: #selector(actionBack))
        let home = HoverIconButton(symbol: "circle.circle", tooltip: "Home Screen (⌘1)", target: self, action: #selector(actionHome))
        let recents = HoverIconButton(symbol: "square.on.square", tooltip: "App Switcher (⌘2)", target: self, action: #selector(actionRecents))
        let search = HoverIconButton(symbol: "magnifyingglass", tooltip: "Search Apps (⌘3)", target: self, action: #selector(actionSearch))
        recordBtn = HoverIconButton(symbol: "record.circle", tooltip: "Record Screen (⌥⌘R)", target: self, action: #selector(actionToggleRecording))
        moreBtn = HoverIconButton(symbol: "ellipsis.circle", tooltip: "More", target: self, action: #selector(showMoreMenu(_:)))
        let rightStack = NSStackView(views: [back, home, recents, search, recordBtn, moreBtn])
        rightStack.orientation = .horizontal
        rightStack.spacing = 2

        for v in [closeDot, minDot, deviceTitleLabel, rightStack] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            hoverBar.addSubview(v)
        }
        NSLayoutConstraint.activate([
            closeDot.leadingAnchor.constraint(equalTo: hoverBar.leadingAnchor, constant: 11),
            closeDot.centerYAnchor.constraint(equalTo: hoverBar.centerYAnchor),
            closeDot.widthAnchor.constraint(equalToConstant: 12),
            closeDot.heightAnchor.constraint(equalToConstant: 12),
            minDot.leadingAnchor.constraint(equalTo: closeDot.trailingAnchor, constant: 7),
            minDot.centerYAnchor.constraint(equalTo: hoverBar.centerYAnchor),
            minDot.widthAnchor.constraint(equalToConstant: 12),
            minDot.heightAnchor.constraint(equalToConstant: 12),
            deviceTitleLabel.leadingAnchor.constraint(equalTo: minDot.trailingAnchor, constant: 8),
            deviceTitleLabel.centerYAnchor.constraint(equalTo: hoverBar.centerYAnchor),
            deviceTitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: rightStack.leadingAnchor, constant: -4),
            rightStack.trailingAnchor.constraint(equalTo: hoverBar.trailingAnchor, constant: -6),
            rightStack.centerYAnchor.constraint(equalTo: hoverBar.centerYAnchor)
        ])

        phoneBody.wantsLayer = true
        phoneBody.layer?.backgroundColor = NSColor(calibratedRed: 0.10, green: 0.105, blue: 0.115, alpha: 1.0).cgColor
        phoneBody.layer?.cornerRadius = 46
        phoneBody.layer?.borderWidth = 1.25
        phoneBody.layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        rootView.addSubview(phoneBody)

        screenView.interactionDelegate = self
        phoneBody.addSubview(screenView)
        messagingDock.dockDelegate = self
        rootView.addSubview(messagingDock)

        statusOverlay.wantsLayer = true
        statusOverlay.layer?.backgroundColor = NSColor(calibratedRed: 0.05, green: 0.055, blue: 0.068, alpha: 1).cgColor
        statusOverlay.layer?.cornerRadius = 36
        statusOverlay.layer?.masksToBounds = true
        phoneBody.addSubview(statusOverlay)
        buildNearbyView()
        buildQRPairingView()
        qrContainer.isHidden = true

        toastLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        toastLabel.textColor = .white
        toastLabel.alignment = .center
        toastLabel.lineBreakMode = .byTruncatingMiddle
        toastLabel.wantsLayer = true
        toastLabel.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        toastLabel.layer?.cornerRadius = 12
        toastLabel.layer?.masksToBounds = true
        toastLabel.alphaValue = 0
        phoneBody.addSubview(toastLabel)

        layoutSubframes()
        showIdleStatus()
        rootView.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    private func buildNearbyView() {
        nearbyContainer.translatesAutoresizingMaskIntoConstraints = false
        statusOverlay.addSubview(nearbyContainer)
        NSLayoutConstraint.activate([
            nearbyContainer.leadingAnchor.constraint(equalTo: statusOverlay.leadingAnchor),
            nearbyContainer.trailingAnchor.constraint(equalTo: statusOverlay.trailingAnchor),
            nearbyContainer.topAnchor.constraint(equalTo: statusOverlay.topAnchor),
            nearbyContainer.bottomAnchor.constraint(equalTo: statusOverlay.bottomAnchor)
        ])

        let iconCfg = NSImage.SymbolConfiguration(pointSize: 42, weight: .thin)
        statusIconView.image = NSImage(systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: "Nearby")?.withSymbolConfiguration(iconCfg)
        statusIconView.contentTintColor = NSColor.systemTeal.withAlphaComponent(0.9)
        statusIconView.translatesAutoresizingMaskIntoConstraints = false

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.appearance = NSAppearance(named: .darkAqua)
        spinner.startAnimation(nil)
        spinner.translatesAutoresizingMaskIntoConstraints = false

        statusTitleLabel.font = NSFont.systemFont(ofSize: 19, weight: .semibold)
        statusTitleLabel.textColor = .white
        statusTitleLabel.alignment = .center
        statusTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        statusSubtitleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        statusSubtitleLabel.textColor = NSColor.white.withAlphaComponent(0.7)
        statusSubtitleLabel.alignment = .center
        statusSubtitleLabel.maximumNumberOfLines = 5
        statusSubtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        nearbyStack.orientation = .vertical
        nearbyStack.alignment = .width
        nearbyStack.spacing = 8
        nearbyStack.translatesAutoresizingMaskIntoConstraints = false

        qrStartBtn.target = self
        qrStartBtn.action = #selector(actionShowQRPairing)
        qrStartBtn.bezelStyle = .rounded
        qrStartBtn.controlSize = .large
        qrStartBtn.appearance = NSAppearance(named: .darkAqua)
        qrStartBtn.translatesAutoresizingMaskIntoConstraints = false

        usbHintLabel.font = NSFont.systemFont(ofSize: 10.5)
        usbHintLabel.textColor = NSColor.white.withAlphaComponent(0.6)
        usbHintLabel.alignment = .center
        usbHintLabel.maximumNumberOfLines = 5
        usbHintLabel.translatesAutoresizingMaskIntoConstraints = false

        nearbyContainer.addSubview(statusIconView)
        nearbyContainer.addSubview(spinner)
        nearbyContainer.addSubview(statusTitleLabel)
        nearbyContainer.addSubview(statusSubtitleLabel)
        nearbyContainer.addSubview(nearbyStack)
        nearbyContainer.addSubview(qrStartBtn)
        nearbyContainer.addSubview(usbHintLabel)

        NSLayoutConstraint.activate([
            statusIconView.centerXAnchor.constraint(equalTo: nearbyContainer.centerXAnchor),
            statusIconView.topAnchor.constraint(equalTo: nearbyContainer.topAnchor, constant: 62),

            statusTitleLabel.centerXAnchor.constraint(equalTo: nearbyContainer.centerXAnchor),
            statusTitleLabel.topAnchor.constraint(equalTo: statusIconView.bottomAnchor, constant: 16),
            statusTitleLabel.leadingAnchor.constraint(equalTo: nearbyContainer.leadingAnchor, constant: 22),
            statusTitleLabel.trailingAnchor.constraint(equalTo: nearbyContainer.trailingAnchor, constant: -22),

            statusSubtitleLabel.centerXAnchor.constraint(equalTo: nearbyContainer.centerXAnchor),
            statusSubtitleLabel.topAnchor.constraint(equalTo: statusTitleLabel.bottomAnchor, constant: 8),
            statusSubtitleLabel.leadingAnchor.constraint(equalTo: nearbyContainer.leadingAnchor, constant: 24),
            statusSubtitleLabel.trailingAnchor.constraint(equalTo: nearbyContainer.trailingAnchor, constant: -24),

            spinner.centerXAnchor.constraint(equalTo: nearbyContainer.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: statusSubtitleLabel.bottomAnchor, constant: 14),

            nearbyStack.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 16),
            nearbyStack.leadingAnchor.constraint(equalTo: nearbyContainer.leadingAnchor, constant: 18),
            nearbyStack.trailingAnchor.constraint(equalTo: nearbyContainer.trailingAnchor, constant: -18),

            qrStartBtn.centerXAnchor.constraint(equalTo: nearbyContainer.centerXAnchor),
            qrStartBtn.bottomAnchor.constraint(equalTo: usbHintLabel.topAnchor, constant: -16),

            usbHintLabel.centerXAnchor.constraint(equalTo: nearbyContainer.centerXAnchor),
            usbHintLabel.bottomAnchor.constraint(equalTo: nearbyContainer.bottomAnchor, constant: -28),
            usbHintLabel.leadingAnchor.constraint(equalTo: nearbyContainer.leadingAnchor, constant: 22),
            usbHintLabel.trailingAnchor.constraint(equalTo: nearbyContainer.trailingAnchor, constant: -22)
        ])
    }

    private func buildQRPairingView() {
        qrContainer.translatesAutoresizingMaskIntoConstraints = false
        statusOverlay.addSubview(qrContainer)
        NSLayoutConstraint.activate([
            qrContainer.leadingAnchor.constraint(equalTo: statusOverlay.leadingAnchor),
            qrContainer.trailingAnchor.constraint(equalTo: statusOverlay.trailingAnchor),
            qrContainer.topAnchor.constraint(equalTo: statusOverlay.topAnchor),
            qrContainer.bottomAnchor.constraint(equalTo: statusOverlay.bottomAnchor)
        ])

        qrTitleLabel.font = NSFont.systemFont(ofSize: 16.5, weight: .semibold)
        qrTitleLabel.textColor = .white
        qrTitleLabel.alignment = .center
        qrTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        qrCard.wantsLayer = true
        qrCard.layer?.backgroundColor = NSColor.white.cgColor
        qrCard.layer?.cornerRadius = 22
        qrCard.translatesAutoresizingMaskIntoConstraints = false

        qrImageView.imageScaling = .scaleProportionallyUpOrDown
        qrImageView.translatesAutoresizingMaskIntoConstraints = false
        qrCard.addSubview(qrImageView)

        qrStepsLabel.font = NSFont.systemFont(ofSize: 11.5)
        qrStepsLabel.textColor = NSColor.white.withAlphaComponent(0.75)
        qrStepsLabel.alignment = .center
        qrStepsLabel.maximumNumberOfLines = 8
        qrStepsLabel.translatesAutoresizingMaskIntoConstraints = false

        qrStatusLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        qrStatusLabel.textColor = .systemTeal
        qrStatusLabel.alignment = .center
        qrStatusLabel.maximumNumberOfLines = 3
        qrStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        qrBackBtn.target = self
        qrBackBtn.action = #selector(actionCancelQRPairing)
        qrBackBtn.bezelStyle = .rounded
        qrBackBtn.appearance = NSAppearance(named: .darkAqua)
        qrBackBtn.translatesAutoresizingMaskIntoConstraints = false

        qrContainer.addSubview(qrTitleLabel)
        qrContainer.addSubview(qrCard)
        qrContainer.addSubview(qrStepsLabel)
        qrContainer.addSubview(qrStatusLabel)
        qrContainer.addSubview(qrBackBtn)

        NSLayoutConstraint.activate([
            qrTitleLabel.centerXAnchor.constraint(equalTo: qrContainer.centerXAnchor),
            qrTitleLabel.topAnchor.constraint(equalTo: qrContainer.topAnchor, constant: 56),

            qrCard.centerXAnchor.constraint(equalTo: qrContainer.centerXAnchor),
            qrCard.topAnchor.constraint(equalTo: qrTitleLabel.bottomAnchor, constant: 18),
            qrCard.widthAnchor.constraint(equalToConstant: 212),
            qrCard.heightAnchor.constraint(equalToConstant: 212),

            qrImageView.leadingAnchor.constraint(equalTo: qrCard.leadingAnchor, constant: 16),
            qrImageView.trailingAnchor.constraint(equalTo: qrCard.trailingAnchor, constant: -16),
            qrImageView.topAnchor.constraint(equalTo: qrCard.topAnchor, constant: 16),
            qrImageView.bottomAnchor.constraint(equalTo: qrCard.bottomAnchor, constant: -16),

            qrStepsLabel.topAnchor.constraint(equalTo: qrCard.bottomAnchor, constant: 18),
            qrStepsLabel.leadingAnchor.constraint(equalTo: qrContainer.leadingAnchor, constant: 20),
            qrStepsLabel.trailingAnchor.constraint(equalTo: qrContainer.trailingAnchor, constant: -20),

            qrStatusLabel.topAnchor.constraint(equalTo: qrStepsLabel.bottomAnchor, constant: 14),
            qrStatusLabel.leadingAnchor.constraint(equalTo: qrContainer.leadingAnchor, constant: 20),
            qrStatusLabel.trailingAnchor.constraint(equalTo: qrContainer.trailingAnchor, constant: -20),

            qrBackBtn.centerXAnchor.constraint(equalTo: qrContainer.centerXAnchor),
            qrBackBtn.bottomAnchor.constraint(equalTo: qrContainer.bottomAnchor, constant: -28)
        ])
    }

    // MARK: Phone state

    @objc private func handleManualDisconnect() {
        endSession()
        showIdleStatus()
    }

    @objc private func macDidWake() {
        failures = 0
        DeviceManager.shared.pollForDevices()
        if isOpen && !isConnected { connectIfPossible() }
    }

    @objc private func handleDeviceManagerUpdate() {
        let dm = DeviceManager.shared
        if isConnected {
            deviceTitleLabel.stringValue = dm.statusSummary
            if messagingDock.platforms != dm.installedMessagingApps {
                messagingDock.configure(platforms: dm.installedMessagingApps)
                fitWindow(animated: false)
            }
            ConnectorSetup.offerIfNeeded(over: window)
            // The phone moved to another connection, for example from USB to Wi-Fi.
            if let s = session, let dev = dm.activeDevice, dev.serial != s.device.serial { connect(to: dev) }
            if dm.activeDevice == nil { endSession(); showIdleStatus() }
            return
        }
        rebuildNearbyCards(dm.nearbyPhones)
        guard isOpen else { return }
        if session == nil && retryWork == nil { showIdleStatus() }
        connectIfPossible()
    }

    private func connectIfPossible() {
        guard session == nil, retryWork == nil, let dev = DeviceManager.shared.activeDevice else { return }
        connect(to: dev)
    }

    private func showIdleStatus() {
        let dm = DeviceManager.shared
        statusIconView.isHidden = false
        if dm.isManuallyDisconnected {
            setStatus("Disconnected", "To connect again, choose Phone → Reconnect.", busy: false)
        } else if dm.unauthorizedCount > 0 {
            setStatus("Allow Debugging", "Unlock your phone and tap Allow. To skip this next time, select “Always allow from this computer”.", busy: true)
        } else {
            setStatus("Connect Your Phone", "Looking for Android phones on USB and Wi-Fi…", busy: true)
        }
    }

    private func setStatus(_ title: String, _ detail: String, busy: Bool) {
        statusTitleLabel.stringValue = title
        statusSubtitleLabel.stringValue = detail
        spinner.isHidden = !busy
        if busy { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    }

    @objc private func handlePairingStatusUpdate() {
        guard let status = DeviceManager.shared.lastPairingStatus else { return }
        qrStatusLabel.stringValue = status.message
        qrStatusLabel.textColor = status.succeeded ? .systemGreen : .systemTeal
        if qrContainer.isHidden && !isConnected { statusSubtitleLabel.stringValue = status.message }
    }

    private func rebuildNearbyCards(_ phones: [NearbyPhone]) {
        guard phones != shownNearby else { return } // a rebuild would erase a code that's being typed
        shownNearby = phones
        nearbyStack.arrangedSubviews.forEach { nearbyStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        for phone in phones.prefix(3) {
            nearbyStack.addArrangedSubview(NearbyDeviceRowView(
                phone: phone,
                onConnect: { [weak self] p in
                    self?.setStatus("Connecting", "Connecting to \(p.displayName)…", busy: true)
                    DeviceManager.shared.allowAutoConnectForPairing()
                    DeviceManager.shared.discovery.connectToNearby(p, silent: false)
                },
                onPairPIN: { p, code in DeviceManager.shared.discovery.pairWithPIN(phone: p, code: code) }))
        }
    }

    // MARK: Window

    func presentMirrorWindow() {
        AppLock.shared.unlock { [weak self] ok in
            guard let self = self, ok else { return }
            self.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
            self.window?.makeKeyAndOrderFront(nil)
            self.failures = 0
            self.handleDeviceManagerUpdate()
            self.onVisibilityChanged?()
        }
    }

    @objc func closePhoneWindow() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        actionCancelQRPairing()
        endSession()
        DispatchQueue.main.async { self.onVisibilityChanged?() }
    }

    func windowDidMiniaturize(_ notification: Notification) { onVisibilityChanged?() }
    func windowDidDeminiaturize(_ notification: Notification) { handleDeviceManagerUpdate() }

    /// Everything around the phone's picture.
    private var chrome: NSSize {
        NSSize(width: bezelPad * 2, height: bezelPad * 2 + barHeight + barGap + (isDockVisible ? dockHeight + dockGap : 0))
    }

    private func windowSize(pictureHeight h: CGFloat) -> NSSize {
        NSSize(width: max(290, round(h * currentAspect) + chrome.width), height: round(h) + chrome.height)
    }

    /// The connection and pairing screens need more room than a small phone picture does.
    private var minimumPicture: CGFloat { isConnected ? 220 : 600 }

    /// Dragging an edge keeps the phone's proportions.
    func windowWillResize(_ sender: NSWindow, to size: NSSize) -> NSSize {
        let widthChange = abs(size.width - sender.frame.width), heightChange = abs(size.height - sender.frame.height)
        let picture = widthChange > heightChange ? (size.width - chrome.width) / currentAspect : size.height - chrome.height
        let limit = (sender.screen ?? NSScreen.main)?.visibleFrame.height ?? 900
        return windowSize(pictureHeight: max(minimumPicture, min(limit - chrome.height, picture)))
    }

    func windowDidResize(_ notification: Notification) { layoutSubframes() }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard isConnected, let w = window else { return }
        let h = Double(w.frame.height - chrome.height + bezelPad * 2)
        // In landscape, remember the height that this would be in portrait.
        Prefs.phoneHeight = clampHeight(currentAspect > 1 ? h * Double(currentAspect) : h)
    }

    private func clampHeight(_ h: Double) -> Double { max(Self.heights.lowerBound, min(Self.heights.upperBound, h)) }

    private func fitWindow(animated: Bool) {
        guard let win = window else { return }
        let visible = (win.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 850)
        let long = CGFloat(Prefs.phoneHeight) - bezelPad * 2
        var height = currentAspect > 1 ? long / currentAspect : long
        height = min(max(height, minimumPicture), visible.height - chrome.height, (visible.width - chrome.width) / currentAspect)
        let size = windowSize(pictureHeight: height)
        let old = win.frame
        var origin = NSPoint(x: round(old.midX - size.width / 2), y: round(old.midY - size.height / 2))
        origin.x = max(visible.minX, min(visible.maxX - size.width, origin.x))
        origin.y = max(visible.minY, min(visible.maxY - size.height, origin.y))
        win.setFrame(NSRect(origin: origin, size: size), display: true, animate: animated && win.isVisible)
        layoutSubframes()
    }

    private func layoutSubframes() {
        let bounds = rootView.bounds
        let dockArea: CGFloat = isDockVisible ? dockHeight + dockGap : 0
        hoverBar.frame = NSRect(x: 6, y: bounds.height - barHeight, width: bounds.width - 12, height: barHeight)
        hoverBarDragOverlay.frame = hoverBar.bounds
        phoneBody.frame = NSRect(x: 0, y: dockArea, width: bounds.width, height: max(100, bounds.height - barHeight - barGap - dockArea))
        let inner = phoneBody.bounds.insetBy(dx: bezelPad, dy: bezelPad)
        screenView.frame = inner
        statusOverlay.frame = inner
        toastLabel.frame = NSRect(x: 24, y: 30, width: phoneBody.bounds.width - 48, height: 26)
        messagingDock.isHidden = !isDockVisible
        if isDockVisible {
            let width = min(bounds.width - 12, max(120, CGFloat(messagingDock.platforms.count) * 38 + 20))
            messagingDock.frame = NSRect(x: round((bounds.width - width) / 2), y: 0, width: width, height: dockHeight)
        }
    }

    override func mouseMoved(with event: NSEvent) { updateHoverBarVisibility(for: event) }
    override func mouseEntered(with event: NSEvent) { updateHoverBarVisibility(for: event) }
    override func mouseExited(with event: NSEvent) { scheduleHideHoverBar() }

    private func updateHoverBarVisibility(for event: NSEvent) {
        let loc = rootView.convert(event.locationInWindow, from: nil)
        let nearTop = loc.y >= rootView.bounds.height - (barHeight + barGap + 42)
        if nearTop || !isConnected {
            showHoverBar()
        } else {
            scheduleHideHoverBar()
        }
    }

    private func showHoverBar() {
        hideBarWorkItem?.cancel()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            hoverBar.animator().alphaValue = 1
        }
    }

    private func scheduleHideHoverBar() {
        guard isConnected, !isMenuOpen else { return }
        hideBarWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, self.isConnected, !self.isMenuOpen else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                self.hoverBar.animator().alphaValue = 0
            }
        }
        hideBarWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: item)
    }

    func showToast(_ message: String) {
        guard window?.isVisible == true else {
            FloatingBannerManager.shared.showMessage(title: Branding.appName, body: message)
            return
        }
        toastWork?.cancel()
        toastLabel.stringValue = message
        toastLabel.alphaValue = 1
        NSAccessibility.post(element: toastLabel, notification: .announcementRequested, userInfo: [.announcement: message])
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.3
                self?.toastLabel.animator().alphaValue = 0
            }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }

    // MARK: Session

    private func connect(to device: AndroidDevice) {
        endSession()
        isPairing = false
        qrContainer.isHidden = true
        nearbyContainer.isHidden = false
        statusOverlay.isHidden = false
        setStatus("Connecting", "Connecting to \(device.model)…", busy: true)
        deviceTitleLabel.stringValue = device.model
        showHoverBar()

        var options = ScrcpySession.Options()
        options.audio = Prefs.audio
        options.highQuality = Prefs.highQuality
        options.maxFPS = Prefs.maxFPS
        options.turnScreenOffOnClose = Prefs.phoneScreenOff
        let s = ScrcpySession(device: device, options: options)
        s.isAudioMuted = isAudioMuted
        s.delegate = self
        session = s
        screenView.session = s
        s.start()
    }

    func endSession() {
        retryWork?.cancel()
        retryWork = nil
        clipboard.stop()
        stopRecording()
        session?.stop() // the phone's screen comes back by itself
        session = nil
        isConnected = false
        isPhoneScreenOff = false
        screenView.session = nil
        screenView.isWatchOnly = false
        screenView.clearScreen()
        statusOverlay.isHidden = false
        deviceTitleLabel.stringValue = Branding.appName
        currentAspect = 9.0 / 20.0
        fitWindow(animated: false)
    }

    func session(_ session: ScrcpySession, didUpdateVideoSize width: Int, height: Int) {
        guard session === self.session else { return }
        let aspect = min(max(CGFloat(width) / CGFloat(height), 0.35), 2.8)
        guard abs(aspect - currentAspect) > 0.001 else { return }
        currentAspect = aspect
        fitWindow(animated: isConnected)
    }

    func session(_ session: ScrcpySession, didProduceSampleBuffer sampleBuffer: CMSampleBuffer) {
        if session === self.session { screenView.enqueue(sampleBuffer) }
    }

    func sessionDidConnect(_ session: ScrcpySession) {
        guard session === self.session else { return }
        isConnected = true
        failures = 0
        spinner.stopAnimation(nil)
        statusOverlay.isHidden = true
        window?.makeFirstResponder(screenView)
        messagingDock.configure(platforms: DeviceManager.shared.installedMessagingApps)
        fitWindow(animated: true)
        deviceTitleLabel.stringValue = DeviceManager.shared.statusSummary
        clipboard.start(session)
        if Prefs.phoneScreenOff {
            // The phone has to draw its first frame before its panel can be switched off.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self, self.session === session else { return }
                self.setPhoneScreen(off: true)
            }
        }
        scheduleHideHoverBar()
        ConnectorSetup.offerIfNeeded(over: window)
    }

    func session(_ session: ScrcpySession, didDisconnect reason: String) {
        guard session === self.session else { return }
        endSession()
        failures += 1
        setStatus("Reconnecting", reason, busy: true)
        showHoverBar()
        guard isOpen else { return }
        // Wait a little longer after each failure.
        let work = DispatchWorkItem { [weak self] in
            self?.retryWork = nil
            self?.handleDeviceManagerUpdate()
        }
        retryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + min(20, 2 * Double(failures)), execute: work)
    }

    func session(_ session: ScrcpySession, didReceiveClipboard text: String) { clipboard.receive(text) }

    // MARK: Files, pasting and apps

    func mirrorScreenDidPaste() { clipboard.paste() }

    func mirrorScreenDidDropFiles(_ urls: [URL]) {
        guard let dev = DeviceManager.shared.activeDevice else { return }
        showToast(urls.count == 1 ? "Sending \(urls[0].lastPathComponent)…" : "Sending \(urls.count) items…")
        for url in urls {
            ADBTool.shared.send(serial: dev.serial, url: url) { [weak self] _, message in self?.showToast(message) }
        }
    }

    func messagingDock(_ dock: MessagingDockView, didSelect platform: MessagingPlatform) {
        if let package = platform.packageName { openApp(package) }
    }

    /// Opens an app on the phone's screen and shows the phone window.
    func openApp(_ package: String) {
        guard let dev = DeviceManager.shared.activeDevice else { return }
        presentMirrorWindow()
        ADBTool.shared.launch(serial: dev.serial, packageName: package) { [weak self] ok in
            if !ok { self?.showToast("Couldn't open that app") }
        }
    }

    // MARK: Actions

    @objc func minimizeWindow() { window?.miniaturize(nil) }
    @objc func actionHome() { session?.press(3) }
    @objc func actionRecents() { session?.press(187) }
    @objc func actionSearch() { onOpenLauncher?() }
    @objc func actionBack() { session?.press(4) }
    @objc func actionNotifications() { session?.expandNotifications() }
    @objc func actionQuickSettings() { session?.expandQuickSettings() }
    @objc func actionRotate() { session?.rotate() }
    @objc func actionVolumeUp() { session?.press(24) }
    @objc func actionVolumeDown() { session?.press(25) }
    @objc func actionLock() { session?.press(26) }
    @objc func actionMessages() { onOpenMessages?() }
    @objc func actionFiles() { FileBrowserController.present() }
    @objc func actionSettings() { onOpenSettings?() }
    @objc func actionReconnect() { failures = 0; DeviceManager.shared.reconnect() }
    @objc func actionDisconnect() { DeviceManager.shared.disconnectCurrentDevice() }
    @objc func actionSetUpConnector() { ConnectorSetup.present(over: window) }

    @objc func actionLarger() { resize(by: 1.12) }
    @objc func actionSmaller() { resize(by: 1 / 1.12) }
    @objc func actionActualSize() { Prefs.phoneHeight = Self.actualHeight; fitWindow(animated: true) }
    private func resize(by factor: Double) {
        Prefs.phoneHeight = clampHeight(Prefs.phoneHeight * factor)
        fitWindow(animated: true)
    }

    private func setPhoneScreen(off: Bool) {
        isPhoneScreenOff = off
        session?.setDisplayPower(!off)
    }

    @objc func actionTogglePhoneScreen() {
        guard isConnected else { return }
        setPhoneScreen(off: !isPhoneScreenOff)
        showToast(isPhoneScreenOff ? "The phone's own screen is off" : "The phone's own screen is on")
    }

    @objc func actionToggleMute() {
        isAudioMuted.toggle()
        session?.isAudioMuted = isAudioMuted
        showToast(isAudioMuted ? "Phone sound muted" : "Phone sound on")
    }

    @objc func actionToggleAlwaysOnTop() {
        isAlwaysOnTop.toggle()
        window?.level = isAlwaysOnTop ? .floating : .normal
        window?.collectionBehavior = isAlwaysOnTop ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.managed, .fullScreenAuxiliary]
        showToast(isAlwaysOnTop ? "Stays in front of other windows" : "No longer stays in front")
    }

    @objc func actionScreenshot() {
        guard let dev = DeviceManager.shared.activeDevice else { return }
        ADBTool.shared.takeScreenshot(serial: dev.serial) { [weak self] url in
            self?.showToast(url == nil ? "Couldn't take a screenshot" : "Screenshot saved to your desktop")
        }
    }

    @objc func actionCopyScreenshot() {
        guard let dev = DeviceManager.shared.activeDevice else { return }
        ADBTool.shared.captureScreen(serial: dev.serial) { [weak self] png in
            guard let png = png else { self?.showToast("Couldn't take a screenshot"); return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setData(png, forType: .png)
            self?.showToast("Screenshot copied")
        }
    }

    /// For demonstrations: the picture stays live, but clicks and typing don't reach the phone.
    @objc func actionToggleWatchOnly() {
        guard isConnected else { return }
        screenView.isWatchOnly.toggle()
        showToast(screenView.isWatchOnly ? "Watch Only: clicks and typing are off" : "Clicks and typing are on")
    }

    @objc func actionToggleRecording() {
        if recorder != nil { stopRecording(); return }
        guard isConnected, let session = session else { return }
        guard let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first else { return }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = "Phone Recording \(df.string(from: Date()))"
        let r = ScreenRecorder { part in
            SharedFile.uniqueURL(in: movies, name: part == 1 ? "\(base).mov" : "\(base) part \(part).mov")
        }
        recorder = r
        lastRecorder = r
        session.recorder = r
        updateRecordButton()
        showToast(Prefs.audio ? "Recording the screen and sound" : "Recording the screen")
    }

    private func stopRecording() {
        guard let r = recorder else { return }
        recorder = nil
        session?.recorder = nil
        updateRecordButton()
        r.finish { files, error in
            DispatchQueue.main.async {
                guard let first = files.first else {
                    FloatingBannerManager.shared.showMessage(title: "Nothing was recorded", body: error?.localizedDescription ?? "The phone didn't send a picture.")
                    return
                }
                let name = files.count == 1 ? first.lastPathComponent : "\(files.count) files, one for each time the phone was turned"
                FloatingBannerManager.shared.showMessage(
                    title: error == nil ? "Recording saved to Movies" : "Recording stopped early, but was saved",
                    body: error?.localizedDescription ?? name,
                    onClick: { NSWorkspace.shared.activateFileViewerSelecting(files) })
            }
        }
    }

    /// For when the app is about to quit.
    func waitForRecording() { lastRecorder?.wait() }

    private func updateRecordButton() {
        let on = recorder != nil
        recordBtn.updateSymbol(on ? "stop.circle.fill" : "record.circle", tooltip: on ? "Stop Recording (⌥⌘R)" : "Record Screen (⌥⌘R)")
        recordBtn.contentTintColor = on ? NSColor.systemRed : NSColor.white.withAlphaComponent(0.88)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(actionToggleRecording) {
            item.title = recorder == nil ? "Record Screen" : "Stop Recording"
            return isConnected
        }
        if item.action == #selector(actionToggleWatchOnly) {
            item.state = screenView.isWatchOnly ? .on : .off
            return isConnected
        }
        return true
    }

    /// Settings that only take effect when a session starts.
    func applySettings() {
        if isConnected, let dev = DeviceManager.shared.activeDevice { connect(to: dev) } else { layoutSubframes() }
    }

    @objc func actionShowQRPairing() {
        AppLock.shared.unlock { [weak self] ok in
            guard let self = self, ok else { return }
            self.isPairing = true
            DeviceManager.shared.beginPairing()
            self.endSession()
            self.qrImageView.image = DeviceManager.shared.discovery.startQRPairingSession().image
            self.qrStatusLabel.stringValue = "Waiting for your phone…"
            self.qrStatusLabel.textColor = .systemTeal
            self.nearbyContainer.isHidden = true
            self.qrContainer.isHidden = false
            self.showHoverBar()
            self.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc func actionCancelQRPairing() {
        guard isPairing else { return }
        isPairing = false
        DeviceManager.shared.discovery.cancelQRPairingSession()
        DeviceManager.shared.cancelPairing()
        qrContainer.isHidden = true
        nearbyContainer.isHidden = false
        showIdleStatus()
    }

    @objc private func showMoreMenu(_ sender: NSView) {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, on: Bool = false, enabled: Bool = true) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
            i.isEnabled = enabled
            menu.addItem(i)
        }
        menu.autoenablesItems = false
        add("Notification Shade", #selector(actionNotifications), enabled: isConnected)
        add("Quick Settings", #selector(actionQuickSettings), enabled: isConnected)
        add("Take Screenshot", #selector(actionScreenshot), enabled: isConnected)
        add("Copy Screenshot", #selector(actionCopyScreenshot), enabled: isConnected)
        add(recorder == nil ? "Record Screen" : "Stop Recording", #selector(actionToggleRecording), enabled: isConnected)
        add("Rotate", #selector(actionRotate), enabled: isConnected)
        menu.addItem(.separator())
        add("Mute Phone Sound", #selector(actionToggleMute), on: isAudioMuted, enabled: isConnected && Prefs.audio)
        add("Phone's Own Screen Off", #selector(actionTogglePhoneScreen), on: isPhoneScreenOff, enabled: isConnected)
        add("Watch Only", #selector(actionToggleWatchOnly), on: screenView.isWatchOnly, enabled: isConnected)
        add("Keep in Front", #selector(actionToggleAlwaysOnTop), on: isAlwaysOnTop)
        menu.addItem(.separator())
        add("Messages and Notifications", #selector(actionMessages))
        add("Phone Files", #selector(actionFiles), enabled: DeviceManager.shared.activeDevice != nil)
        if DeviceManager.shared.activeDevice != nil && !ConnectorManager.shared.isConnected { add("Set Up the Connector…", #selector(actionSetUpConnector)) }
        add("Pair New Phone…", #selector(actionShowQRPairing))
        if DeviceManager.shared.isManuallyDisconnected { add("Reconnect", #selector(actionReconnect)) }
        else { add("Disconnect", #selector(actionDisconnect), enabled: DeviceManager.shared.activeDevice != nil) }
        add("Settings…", #selector(actionSettings))
        isMenuOpen = true
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: sender)
        isMenuOpen = false
        scheduleHideHoverBar()
    }
}
