import Cocoa
import MirrorCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var mirror: MirrorWindowController!
    private var messages: MessagesWindowController!
    private var settings: SettingsWindowController!
    private var menuBar: MenuBarController!
    private var hiddenByLock: [NSWindow] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)
        mirror = MirrorWindowController()
        messages = MessagesWindowController()
        messages.mirrorController = mirror
        settings = SettingsWindowController()
        menuBar = MenuBarController()

        mirror.onVisibilityChanged = { [weak self] in self?.messages.handleDeviceUpdate() }
        mirror.onOpenLauncher = { [weak self] in self?.openLauncher() }
        mirror.onOpenMessages = { [weak self] in self?.showMessages() }
        mirror.onOpenSettings = { [weak self] in self?.showSettings() }
        messages.onOpenSettings = { [weak self] in self?.showSettings() }
        settings.onMenuBarChange = { [weak self] in self?.menuBar.applyPreference() }
        settings.onMirrorChange = { [weak self] in self?.mirror.applySettings() }
        settings.onAppearanceChange = { [weak self] in self?.messages.applySavedAppearance() }
        settings.onPair = { [weak self] in self?.pair() }
        menuBar.onShowPhone = { [weak self] in self?.showPhone() }
        menuBar.onShowMessages = { [weak self] in self?.showMessages() }
        menuBar.onSettings = { [weak self] in self?.showSettings() }
        AppLauncher.shared.onOpen = { [weak self] app, ownWindow in
            guard let dev = DeviceManager.shared.activeDevice else { return }
            AppLock.shared.unlock { ok in
                guard ok else { return }
                if ownWindow { AppWindowController.show(app, device: dev) } else { self?.mirror.openApp(app.packageName) }
            }
        }
        DeviceManager.shared.notifications.onOpen = { [weak self] item in
            AppLock.shared.unlock { ok in if ok { self?.messages.open(item) } }
        }

        buildMenu()
        DeviceManager.shared.start()
        if Prefs.openAtLaunch != "phone" { showMessages() }
        if Prefs.openAtLaunch != "messages" { showPhone() }

        _ = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.quitIfNothingIsOpen() }
        }

        // Don't leave messages on show when the Mac wakes up.
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(lock), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(lock), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    }

    @objc private func lock() {
        guard Prefs.requireUnlock, hiddenByLock.isEmpty else { return }
        AppWindowController.closeAll()
        FileBrowserController.closeAll()
        mirror.endSession()
        hiddenByLock = [mirror.window, messages.window].compactMap { $0 }.filter { $0.isVisible }
        hiddenByLock.forEach { $0.orderOut(nil) }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard !hiddenByLock.isEmpty else { return }
        AppLock.shared.unlock { [weak self] ok in
            guard let self = self, ok else { return }
            let windows = self.hiddenByLock
            self.hiddenByLock = []
            windows.forEach { $0.makeKeyAndOrderFront(nil) }
            if windows.contains(where: { $0 === self.mirror.window }) { self.mirror.presentMirrorWindow() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag && hiddenByLock.isEmpty { Prefs.openAtLaunch == "messages" ? showMessages() : showPhone() }
        return true
    }

    /// Closing the last window quits, unless Settings says to keep running.
    private func quitIfNothingIsOpen() {
        guard !Prefs.keepRunning, hiddenByLock.isEmpty, !mirror.isOpen, !messages.isOpen,
              !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) && !($0 is NSPanel) }) else { return }
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppWindowController.closeAll()
        mirror.endSession()
        mirror.waitForRecording()
        AndroidMessageStore.shared.save()
        DeviceManager.shared.stop()
    }

    // MARK: Actions

    @objc private func showPhone() { mirror.presentMirrorWindow() }
    @objc private func showMessages() {
        AppLock.shared.unlock { [weak self] ok in
            guard ok else { return }
            self?.messages.showWindow(nil)
            self?.messages.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
    @objc private func showSettings() {
        settings.showWindow(nil)
        settings.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func openLauncher() { AppLauncher.shared.toggle(over: mirror.window) }
    @objc private func pair() { mirror.actionShowQRPairing() }
    @objc private func newMessage() { showMessages(); messages.startNewCompose() }
    /// The phone window has no title bar, so the standard close and minimize commands don't work on it.
    @objc private func closeWindow() {
        if NSApp.keyWindow === mirror.window { mirror.closePhoneWindow() } else { NSApp.keyWindow?.performClose(nil) }
    }
    @objc private func minimizeWindow() { NSApp.keyWindow?.miniaturize(nil) }
    @objc private func sync() { messages.syncMessagesNow() }
    @objc private func ringPhone() { ConnectorManager.shared.toggleRinging() }
    @objc private func setUpConnector() { ConnectorSetup.present(over: NSApp.keyWindow) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(ringPhone) {
            item.title = ConnectorManager.shared.isRinging ? "Stop Ringing" : "Ring My Phone"
            return ConnectorManager.shared.isConnected
        }
        return true
    }

    private func buildMenu() {
        let main = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let m = NSMenu(title: title)
            item.submenu = m
            main.addItem(item)
            return m
        }
        @discardableResult
        func add(_ m: NSMenu, _ title: String, _ action: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = target
            m.addItem(i)
            return i
        }
        let name = Branding.appName

        let app = menu(name)
        add(app, "About \(name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        app.addItem(.separator())
        add(app, "Settings…", #selector(showSettings), ",", target: self)
        add(app, "Pair New Phone…", #selector(pair), "p", [.command, .shift], target: self)
        add(app, "Set Up the Connector…", #selector(setUpConnector), target: self)
        app.addItem(.separator())
        add(app, "Hide \(name)", #selector(NSApplication.hide(_:)), "h")
        add(app, "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        add(app, "Show All", #selector(NSApplication.unhideAllApplications(_:)))
        app.addItem(.separator())
        add(app, "Quit \(name)", #selector(NSApplication.terminate(_:)), "q")

        let file = menu("File")
        add(file, "New Message", #selector(newMessage), "n", target: self)
        add(file, "Phone Files", #selector(MirrorWindowController.actionFiles), "f", [.command, .shift], target: mirror)
        add(file, "Sync Now", #selector(sync), "r", target: self)
        file.addItem(.separator())
        add(file, "Close Window", #selector(closeWindow), "w", target: self)

        let edit = menu("Edit")
        add(edit, "Undo", Selector(("undo:")), "z")
        add(edit, "Redo", Selector(("redo:")), "z", [.command, .shift])
        edit.addItem(.separator())
        add(edit, "Cut", #selector(NSText.cut(_:)), "x")
        add(edit, "Copy", #selector(NSText.copy(_:)), "c")
        add(edit, "Paste", #selector(NSText.paste(_:)), "v")
        add(edit, "Select All", #selector(NSText.selectAll(_:)), "a")

        let view = menu("View")
        add(view, "Home Screen", #selector(MirrorWindowController.actionHome), "1", target: mirror)
        add(view, "App Switcher", #selector(MirrorWindowController.actionRecents), "2", target: mirror)
        add(view, "Search Apps…", #selector(openLauncher), "3", target: self)
        add(view, "Back", #selector(MirrorWindowController.actionBack), "[", target: mirror)
        view.addItem(.separator())
        add(view, "Notification Shade", #selector(MirrorWindowController.actionNotifications), "4", target: mirror)
        add(view, "Quick Settings", #selector(MirrorWindowController.actionQuickSettings), "5", target: mirror)
        view.addItem(.separator())
        add(view, "Actual Size", #selector(MirrorWindowController.actionActualSize), "0", target: mirror)
        add(view, "Larger", #selector(MirrorWindowController.actionLarger), "+", target: mirror)
        add(view, "Smaller", #selector(MirrorWindowController.actionSmaller), "-", target: mirror)
        add(view, "Keep in Front", #selector(MirrorWindowController.actionToggleAlwaysOnTop), "t", target: mirror)

        add(view, "Watch Only", #selector(MirrorWindowController.actionToggleWatchOnly), target: mirror)

        let phone = menu("Phone")
        add(phone, "Take Screenshot", #selector(MirrorWindowController.actionScreenshot), "s", target: mirror)
        add(phone, "Copy Screenshot", #selector(MirrorWindowController.actionCopyScreenshot), "s", [.command, .shift], target: mirror)
        add(phone, "Record Screen", #selector(MirrorWindowController.actionToggleRecording), "r", [.command, .option], target: mirror)
        add(phone, "Rotate", #selector(MirrorWindowController.actionRotate), target: mirror)
        add(phone, "Turn the Phone's Own Screen On or Off", #selector(MirrorWindowController.actionTogglePhoneScreen), "l", target: mirror)
        add(phone, "Lock or Wake", #selector(MirrorWindowController.actionLock), "l", [.command, .shift], target: mirror)
        phone.addItem(.separator())
        add(phone, "Volume Up", #selector(MirrorWindowController.actionVolumeUp), target: mirror)
        add(phone, "Volume Down", #selector(MirrorWindowController.actionVolumeDown), target: mirror)
        add(phone, "Mute on This Mac", #selector(MirrorWindowController.actionToggleMute), target: mirror)
        phone.addItem(.separator())
        add(phone, "Ring My Phone", #selector(ringPhone), target: self)
        phone.addItem(.separator())
        add(phone, "Disconnect", #selector(MirrorWindowController.actionDisconnect), "d", [.command, .shift], target: mirror)
        add(phone, "Reconnect", #selector(MirrorWindowController.actionReconnect), "r", [.command, .shift], target: mirror)

        let window = menu("Window")
        add(window, "Phone", #selector(showPhone), "m", [.command, .shift], target: self)
        add(window, "Messages and Notifications", #selector(showMessages), "m", [.command, .option], target: self)
        window.addItem(.separator())
        add(window, "Minimize", #selector(minimizeWindow), "m", target: self)
        add(window, "Zoom", #selector(NSWindow.performZoom(_:)))
        NSApp.mainMenu = main
        NSApp.windowsMenu = window
    }
}

Prefs.register()
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
