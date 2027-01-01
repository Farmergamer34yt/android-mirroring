import Cocoa
import MirrorCore

private final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

/// Searches the phone's apps and opens one. Return opens it in the phone window, Command-Return in its own window.
final class AppLauncher: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    static let shared = AppLauncher()
    var onOpen: ((PhoneApp, _ ownWindow: Bool) -> Void)?

    private let panel = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 400),
                                      styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
    private let field = NSTextField(string: "")
    private let table = NSTableView()
    private let hint = NSTextField(labelWithString: "↩ Open on phone    ⌘↩ Open in its own window")
    private var apps: [PhoneApp] = []
    private var shown: [PhoneApp] = []
    private var loadedFor = ""

    private override init() {
        super.init()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.delegate = self
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { panel.standardWindowButton(b)?.isHidden = true }

        field.placeholderString = "Search apps on your phone"
        field.font = NSFont.systemFont(ofSize: 20)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        field.setAccessibilityLabel("Search apps on your phone")

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("app"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 40
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelected)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        hint.font = NSFont.systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor

        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.state = .active
        panel.contentView = effect
        for v in [field, scroll, hint] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            effect.addSubview(v)
        }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: effect.topAnchor, constant: 16),
            field.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 18),
            field.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -18),
            scroll.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -8),
            scroll.bottomAnchor.constraint(equalTo: hint.topAnchor, constant: -8),
            hint.centerXAnchor.constraint(equalTo: effect.centerXAnchor),
            hint.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -10)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(iconsChanged), name: .phoneIconsDidChange, object: nil)
    }

    func toggle(over window: NSWindow?) {
        if panel.isVisible { panel.orderOut(nil); return }
        guard DeviceManager.shared.activeDevice != nil else { NSSound.beep(); return }
        load()
        field.stringValue = ""
        filter()
        if let f = window?.frame, window?.isVisible == true {
            panel.setFrameOrigin(NSPoint(x: f.midX - 210, y: f.midY - 120))
        } else { panel.center() }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    private func load() {
        guard let dev = DeviceManager.shared.activeDevice else { return }
        let source = "\(dev.serial)|\(ConnectorManager.shared.isConnected)"
        if loadedFor != source { apps = [] }
        loadedFor = source
        let received: ([PhoneApp]) -> Void = { [weak self] list in
            guard let self = self, self.loadedFor == source, !list.isEmpty else { return }
            self.apps = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            self.filter()
        }
        if ConnectorManager.shared.isConnected {
            ConnectorManager.shared.request("apps", timeout: 25) { r in
                if case .success(let d) = r { received(d.list("apps").map { PhoneApp(packageName: $0.string("package"), name: $0.string("name")) }) }
            }
        } else {
            ADBTool.shared.launchableApps(serial: dev.serial, completion: received)
        }
    }

    private func filter() {
        let q = field.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { shown = apps } else {
            // Names that start with the search come first, then names with a word that does, then the rest.
            func rank(_ a: PhoneApp) -> Int? {
                let n = a.name.lowercased()
                if n.hasPrefix(q) { return 0 }
                if n.components(separatedBy: " ").contains(where: { $0.hasPrefix(q) }) { return 1 }
                return n.contains(q) ? 2 : nil
            }
            shown = [0, 1, 2].flatMap { r in apps.filter { rank($0) == r } }
        }
        table.reloadData()
        if !shown.isEmpty { select(0) }
    }

    private func select(_ row: Int) {
        guard shown.indices.contains(row) else { return }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    @objc private func openSelected() { open(ownWindow: NSEvent.modifierFlags.contains(.command)) }

    private func open(ownWindow: Bool) {
        guard shown.indices.contains(table.selectedRow) else { return }
        let app = shown[table.selectedRow]
        panel.orderOut(nil)
        onOpen?(app, ownWindow)
    }

    @objc private func iconsChanged() {
        guard panel.isVisible else { return }
        let row = table.selectedRow
        table.reloadData()
        select(row)
    }

    func controlTextDidChange(_ obj: Notification) { filter() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): select(min(table.selectedRow + 1, shown.count - 1)); return true
        case #selector(NSResponder.moveUp(_:)): select(max(table.selectedRow - 1, 0)); return true
        case #selector(NSResponder.insertNewline(_:)): open(ownWindow: NSEvent.modifierFlags.contains(.command)); return true
        case #selector(NSResponder.cancelOperation(_:)): panel.orderOut(nil); return true
        default:
            // Command-Return arrives under another name.
            if NSEvent.modifierFlags.contains(.command), NSApp.currentEvent?.keyCode == 36 { open(ownWindow: true); return true }
            return false
        }
    }

    func windowDidResignKey(_ notification: Notification) { panel.orderOut(nil) }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let app = shown[row]
        let cell = NSTableCellView()
        let icon = NSImageView(image: AppIconRenderer.shared.iconImage(for: app.packageName, size: 28))
        let name = NSTextField(labelWithString: app.name)
        name.font = NSFont.systemFont(ofSize: 14)
        name.lineBreakMode = .byTruncatingTail
        for v in [icon, name] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(v) }
        cell.textField = name
        cell.imageView = icon
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 28),
            icon.heightAnchor.constraint(equalToConstant: 28),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            name.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            name.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -6)
        ])
        return cell
    }
}
