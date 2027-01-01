import Cocoa
import MirrorCore
import ServiceManagement

/// A checkbox that remembers what it does.
private final class SettingCheckbox: NSButton {
    private var changed: (Bool) -> Void = { _ in }
    convenience init(_ title: String, on: Bool, changed: @escaping (Bool) -> Void) {
        self.init(frame: .zero)
        setButtonType(.switch)
        self.title = title
        self.changed = changed
        state = on ? .on : .off
        target = self
        action = #selector(toggled)
    }
    @objc private func toggled() { changed(state == .on) }
}

private final class SettingPopup: NSPopUpButton {
    private var values: [String] = []
    private var changed: (String) -> Void = { _ in }
    convenience init(_ choices: [(value: String, title: String)], selected: String, changed: @escaping (String) -> Void) {
        self.init(frame: .zero, pullsDown: false)
        values = choices.map { $0.value }
        self.changed = changed
        addItems(withTitles: choices.map { $0.title })
        selectItem(at: values.firstIndex(of: selected) ?? 0)
        target = self
        action = #selector(picked)
    }
    @objc private func picked() { if values.indices.contains(indexOfSelectedItem) { changed(values[indexOfSelectedItem]) } }
}

private final class SettingButton: NSButton {
    private var pressed: () -> Void = {}
    convenience init(_ title: String, pressed: @escaping () -> Void) {
        self.init(frame: .zero)
        setButtonType(.momentaryPushIn)
        self.title = title
        self.pressed = pressed
        bezelStyle = .rounded
        target = self
        action = #selector(tapped)
    }
    @objc private func tapped() { pressed() }
}

private final class SettingsPane: NSViewController {
    private let build: () -> [NSView]
    init(_ title: String, _ build: @escaping () -> [NSView]) {
        self.build = build
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }
    required init?(coder: NSCoder) { fatalError() }

    private let stack = NSStackView()

    override func loadView() {
        let v = NSView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: v.topAnchor, constant: 22),
            stack.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -28),
            stack.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -24),
            v.widthAnchor.constraint(equalToConstant: 540)
        ])
        view = v
        reload()
    }

    /// Shows changes made elsewhere since the pane was last open.
    override func viewWillAppear() { super.viewWillAppear(); reload() }

    func reload() {
        guard isViewLoaded else { return }
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        build().forEach { stack.addArrangedSubview($0) }
        preferredContentSize = view.fittingSize
    }
}

final class SettingsWindowController: NSWindowController {
    var onMenuBarChange: (() -> Void)?
    var onMirrorChange: (() -> Void)?
    var onAppearanceChange: (() -> Void)?
    var onPair: (() -> Void)?
    private var panes: [SettingsPane] = []

    init() {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        let w = NSWindow(contentViewController: tabs)
        w.styleMask = [.titled, .closable]
        w.title = "Settings"
        w.isReleasedWhenClosed = false
        super.init(window: w)
        let list: [(String, String, () -> [NSView])] = [
            ("General", "gearshape", { [weak self] in self?.general() ?? [] }),
            ("Phone Screen", "candybarphone", { [weak self] in self?.mirroring() ?? [] }),
            ("Notifications", "bell", { [weak self] in self?.notifications() ?? [] }),
            ("Connection", "wifi", { [weak self] in self?.connection() ?? [] }),
            ("Privacy", "hand.raised", { [weak self] in self?.privacy() ?? [] })
        ]
        for (title, symbol, build) in list {
            let pane = SettingsPane(title, build)
            panes.append(pane)
            let tab = NSTabViewItem(viewController: pane)
            tab.label = title
            tab.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(tab)
        }
        w.center()
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged), name: .connectorDidChange, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Not while typing an address, which a reload would erase.
    @objc private func stateChanged() {
        guard window?.isVisible == true, !(window?.firstResponder is NSTextView) else { return }
        panes.forEach { $0.reload() }
    }

    private func note(_ text: String) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.font = NSFont.systemFont(ofSize: 11)
        l.textColor = .secondaryLabelColor
        l.preferredMaxLayoutWidth = 480
        return l
    }

    private func row(_ title: String, _ control: NSView) -> NSView {
        let s = NSStackView(views: [NSTextField(labelWithString: title), control])
        s.spacing = 8
        return s
    }

    private func general() -> [NSView] {
        [
            row("When the app opens, show:", SettingPopup([("phone", "Phone screen"), ("messages", "Messages and notifications"), ("both", "Both")],
                                                         selected: Prefs.openAtLaunch) { Prefs.openAtLaunch = $0 }),
            row("Appearance of Messages:", SettingPopup([("system", "Same as macOS"), ("light", "Light"), ("dark", "Dark")],
                                                        selected: Prefs.appearance) { [weak self] in Prefs.appearance = $0; self?.onAppearanceChange?() }),
            SettingCheckbox("Show in the menu bar", on: Prefs.showMenuBarItem) { [weak self] in Prefs.showMenuBarItem = $0; self?.onMenuBarChange?() },
            SettingCheckbox("Open when I log in", on: SMAppService.mainApp.status == .enabled) { [weak self] on in
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    FloatingBannerManager.shared.showMessage(title: "Couldn't change login items", body: error.localizedDescription)
                    self?.panes.forEach { $0.reload() }
                }
            },
            SettingCheckbox("Keep running when all windows are closed", on: Prefs.keepRunning) { Prefs.keepRunning = $0 },
            note("Notifications and calls from your phone keep arriving while the app is running.")
        ]
    }

    private func mirroring() -> [NSView] {
        [
            SettingCheckbox("Keep the phone's own screen off while mirroring", on: Prefs.phoneScreenOff) { [weak self] in Prefs.phoneScreenOff = $0; self?.onMirrorChange?() },
            note("Nobody near the phone can see what you're doing. The phone stays unlocked, so keep it with you."),
            SettingCheckbox("Play the phone's sound on this Mac", on: Prefs.audio) { [weak self] in Prefs.audio = $0; self?.onMirrorChange?() },
            note("Needs Android 11 or later. Calls always stay on the phone."),
            SettingCheckbox("High picture quality", on: Prefs.highQuality) { [weak self] in Prefs.highQuality = $0; self?.onMirrorChange?() },
            note("Turn this off if the picture stutters on slow Wi-Fi."),
            row("Frames per second, at most:", SettingPopup([("30", "30"), ("60", "60"), ("120", "120")], selected: "\(Prefs.maxFPS)") { [weak self] value in
                Prefs.maxFPS = Int(value) ?? 60
                self?.onMirrorChange?()
            }),
            SettingCheckbox("Share the clipboard while the phone screen is open", on: Prefs.syncClipboard) { Prefs.syncClipboard = $0 },
            SettingCheckbox("Show messaging apps below the phone", on: Prefs.showMessagingDock) { [weak self] in Prefs.showMessagingDock = $0; self?.onMirrorChange?() }
        ]
    }

    private func notifications() -> [NSView] {
        let monitor = DeviceManager.shared.notifications
        var views: [NSView] = [
            SettingCheckbox("Show banners for new notifications", on: Prefs.bannersEnabled) { Prefs.bannersEnabled = $0 },
            row("Style:", SettingPopup([("app", "This app's own banners"), ("system", "macOS Notification Center")], selected: Prefs.bannerStyle) { [weak self] value in
                Prefs.bannerStyle = value
                if value == "system" {
                    monitor.requestSystemPermission { granted in
                        guard !granted else { return }
                        Prefs.bannerStyle = "app"
                        self?.panes.forEach { $0.reload() }
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
                    }
                }
            }),
            note("Notification Center follows your Focus settings. This app's own banners show even during a Focus."),
            SettingCheckbox("Copy sign-in codes to the clipboard as they arrive", on: Prefs.autoCopyCodes) { Prefs.autoCopyCodes = $0 },
            SettingCheckbox("Warn me when the phone's battery is low", on: Prefs.batteryAlerts) { Prefs.batteryAlerts = $0 },
            SettingButton("Show a Test Banner") { monitor.sendTest() }
        ]
        let muted = Prefs.mutedPackages.sorted()
        if muted.isEmpty {
            views.append(note("To stop banners from one app, Control-click one of its notifications."))
        } else {
            views.append(NSTextField(labelWithString: "No banners from these apps:"))
            for package in muted {
                let name = AppIconRenderer.shared.visual(for: package).displayName
                views.append(row(name, SettingButton("Allow Again") { [weak self] in
                    Prefs.mutedPackages.remove(package)
                    self?.panes.forEach { $0.reload() }
                }))
            }
        }
        return views
    }

    private func connection() -> [NSView] {
        let dm = DeviceManager.shared
        var views: [NSView] = [NSTextField(labelWithString: dm.statusSummary)]
        let result = note("")
        for dev in dm.knownDevices where dm.knownDevices.count > 1 && dev.serial != dm.activeDevice?.serial {
            views.append(SettingButton("Use \(dev.model) (\(dev.isWireless ? "Wi-Fi" : "USB"))") { dm.setActiveDevice(dev) })
        }
        views.append(SettingButton("Pair a Phone with a QR Code…") { [weak self] in self?.onPair?() })
        if let dev = dm.activeDevice {
            views.append(SettingButton("Phone Details") {
                result.stringValue = "Reading…"
                ADBTool.shared.phoneDetails(serial: dev.serial) { details in
                    result.stringValue = details.map { Self.describe($0) } ?? "Your phone didn't answer"
                }
            })
        }
        if dm.activeDevice?.isWireless == false {
            views.append(SettingButton("Switch from USB to Wi-Fi") {
                result.stringValue = "Switching…"
                dm.switchUSBToWiFi { _, message in result.stringValue = message }
            })
        }
        let address = NSTextField(string: "")
        address.placeholderString = "192.168.1.20:5555"
        address.widthAnchor.constraint(equalToConstant: 180).isActive = true
        address.setAccessibilityLabel("Phone address")
        let connect = SettingButton("Connect") {
            let a = address.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !a.isEmpty else { return }
            result.stringValue = "Connecting…"
            dm.connectManually(a) { _, message in result.stringValue = message }
        }
        let manual = NSStackView(views: [NSTextField(labelWithString: "Phone's address:"), address, connect])
        views.append(manual)
        views.append(note("Only needed on networks where your phone doesn't appear by itself. The address is on the phone's Wireless debugging screen."))
        views.append(result)
        return views
    }

    private static func describe(_ d: PhoneDetails) -> String {
        func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        var lines = [d.model, "Android \(d.android), security update \(d.patch)"]
        if d.storageTotal > 0 { lines.append("Storage: \(size(d.storageTotal - d.storageUsed)) free of \(size(d.storageTotal))") }
        if d.memoryTotal > 0 { lines.append("Memory: \(size(d.memoryFree)) free of \(size(d.memoryTotal))") }
        if let c = d.batteryCelsius { lines.append("Battery temperature: \(String(format: "%.1f", c)) °C") }
        return lines.joined(separator: "\n")
    }

    private func privacy() -> [NSView] {
        let c = ConnectorManager.shared
        let state: String
        switch c.state {
        case .noPhone: state = "Connect a phone to check the Connector."
        case .checking: state = "Checking the Connector…"
        case .notInstalled: state = "The Connector isn't installed on this phone."
        case .installing: state = "Installing the Connector…"
        case .needsAccess: state = "The Connector is installed but needs notification access."
        case .connected: state = "Connector \(c.connectorVersion) is connected."
        case .failed(let m): state = m
        }
        var views: [NSView] = [
            SettingCheckbox("Require Touch ID or password to see the phone and messages", on: Prefs.requireUnlock) { [weak self] on in
                // Turning it off needs the same proof as getting in.
                if on { Prefs.requireUnlock = true } else { AppLock.shared.unlock { ok in
                    if ok { Prefs.requireUnlock = false }
                    self?.panes.forEach { $0.reload() }
                } }
            },
            SettingCheckbox("Keep a copy of messages on this Mac", on: Prefs.saveMessages) {
                Prefs.saveMessages = $0
                if !$0 { AndroidMessageStore.shared.deleteSavedMessages(); AndroidMessageStore.shared.sourceChanged(force: true) }
            },
            note("The copy makes conversations appear at once when the app opens. It stays on this Mac, readable by your user account."),
            NSTextField(labelWithString: state)
        ]
        switch c.state {
        case .connected:
            if c.connectorVersion != Branding.version {
                views.append(SettingButton("Update the Connector to \(Branding.version)") { [weak self] in
                    c.install { ok, message in
                        if !ok { FloatingBannerManager.shared.showMessage(title: "The Connector wasn't updated", body: message) }
                        self?.panes.forEach { $0.reload() }
                    }
                })
            }
            views.append(NSStackView(views: [
                SettingButton("Permissions on Phone") { c.openOnPhone() },
                SettingButton("Uninstall the Connector") { c.uninstall { _ in } }
            ]))
        case .notInstalled, .needsAccess, .failed:
            views.append(SettingButton("Set Up the Connector…") { [weak self] in ConnectorSetup.present(over: self?.window) })
        default: break
        }
        return views
    }
}
