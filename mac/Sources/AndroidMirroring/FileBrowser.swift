import Cocoa
import MirrorCore

/// The phone's shared storage in a window: open, copy, add and delete files without a cable or MTP.
final class FileBrowserController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private static var shared: FileBrowserController?

    private let table = NSTableView()
    private let pathLabel = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private var folder = PhoneFiles.root
    private var files: [PhoneFile] = []
    /// Increased with each listing, so that a slow answer for an earlier folder is ignored.
    private var request = 0

    static func present() {
        AppLock.shared.unlock { ok in
            guard ok else { return }
            let browser = shared ?? FileBrowserController()
            shared = browser
            browser.showWindow(nil)
            browser.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            browser.reload()
        }
    }

    static func closeAll() { shared?.close() }

    private init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 460),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "Phone Files"
        w.minSize = NSSize(width: 460, height: 300)
        w.isReleasedWhenClosed = false
        w.center()
        super.init(window: w)
        w.delegate = self
        buildUI()
        w.setFrameAutosaveName("PhoneFiles")
    }
    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) { Self.shared = nil }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        return b
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }
        pathLabel.lineBreakMode = .byTruncatingHead
        pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [button("Up", #selector(goUp)), pathLabel])
        let actions = NSStackView(views: [
            button("Copy to Downloads", #selector(download)), button("Add Files…", #selector(addFiles)),
            button("New Folder…", #selector(newFolder)), button("Delete…", #selector(deleteSelected)), button("Refresh", #selector(reload))
        ])
        status.textColor = .secondaryLabelColor
        status.font = NSFont.systemFont(ofSize: 11)
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for (id, title, width) in [("name", "Name", 330), ("size", "Size", 90), ("date", "Changed", 160)] as [(String, String, CGFloat)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openClicked)
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.registerForDraggedTypes([.fileURL])
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true

        for v in [bar, scroll, actions, status] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            bar.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            actions.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),
            actions.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            status.topAnchor.constraint(equalTo: actions.bottomAnchor, constant: 6),
            status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            status.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            status.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10)
        ])
    }

    // MARK: Listing

    private var serial: String? { DeviceManager.shared.activeDevice?.serial }

    @objc private func reload() { show(folder) }

    private func show(_ path: String) {
        guard let serial = serial else { status.stringValue = "Connect your phone first"; return }
        request += 1
        let current = request
        status.stringValue = "Loading…"
        ADBTool.shared.listFiles(serial: serial, folder: path) { [weak self] list in
            guard let self = self, self.request == current else { return }
            guard let list = list else { self.status.stringValue = "Your phone doesn't allow opening this folder"; return }
            self.folder = path
            self.files = list
            self.pathLabel.stringValue = "Phone" + path.dropFirst(PhoneFiles.root.count).replacingOccurrences(of: "/", with: " ▸ ")
            self.status.stringValue = list.count == 1 ? "1 item" : "\(list.count) items"
            self.table.reloadData()
        }
    }

    @objc private func goUp() { show(PhoneFiles.parent(folder)) }

    private var selected: [PhoneFile] { table.selectedRowIndexes.filter { files.indices.contains($0) }.map { files[$0] } }

    // MARK: Actions

    @objc private func openClicked() {
        guard files.indices.contains(table.clickedRow) else { return }
        let file = files[table.clickedRow]
        guard let path = PhoneFiles.join(folder, file.name) else { return }
        if file.isFolder { show(path); return }
        // Opens a copy. Changes to it stay on the Mac.
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("PhoneFiles-\(UUID().uuidString)")
        guard let serial = serial, (try? FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)) != nil else { return }
        let destination = temporary.appendingPathComponent(SharedFile.safeName(file.name))
        status.stringValue = "Opening \(file.name)…"
        ADBTool.shared.copyFromPhone(serial: serial, path: path, to: destination) { [weak self] ok in
            self?.status.stringValue = ok ? "" : "Couldn't open \(file.name)"
            if ok { NSWorkspace.shared.open(destination) }
        }
    }

    @objc private func download() {
        guard let serial = serial, let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        copyNext(selected, folder: folder, serial: serial, to: downloads, done: [])
    }

    /// One at a time, so that two items can't be given the same free name.
    private func copyNext(_ rest: [PhoneFile], folder: String, serial: String, to downloads: URL, done: [URL]) {
        guard let file = rest.first else {
            if !done.isEmpty {
                status.stringValue = done.count == 1 ? "Copied \(done[0].lastPathComponent) to Downloads" : "Copied \(done.count) items to Downloads"
                NSWorkspace.shared.activateFileViewerSelecting(done)
            }
            return
        }
        guard let path = PhoneFiles.join(folder, file.name) else { return }
        status.stringValue = "Copying \(file.name)…"
        let destination = SharedFile.uniqueURL(in: downloads, name: file.name)
        ADBTool.shared.copyFromPhone(serial: serial, path: path, to: destination) { [weak self] ok in
            guard ok else { self?.status.stringValue = "Couldn't copy \(file.name)"; return }
            self?.copyNext(Array(rest.dropFirst()), folder: folder, serial: serial, to: downloads, done: done + [destination])
        }
    }

    @objc private func addFiles() {
        guard let window = window else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK { self?.upload(panel.urls) }
        }
    }

    private func upload(_ urls: [URL]) {
        guard let url = urls.first, let serial = serial else { return }
        status.stringValue = "Sending \(url.lastPathComponent)…"
        ADBTool.shared.send(serial: serial, url: url, to: folder) { [weak self] ok, message in
            guard ok else { self?.status.stringValue = message; return }
            if urls.count > 1 { self?.upload(Array(urls.dropFirst())) } else { self?.reload() }
        }
    }

    @objc private func newFolder() {
        guard let window = window else { return }
        let alert = NSAlert()
        alert.messageText = "New Folder"
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Name"
        alert.accessoryView = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self = self, response == .alertFirstButtonReturn, let serial = self.serial else { return }
            guard let path = PhoneFiles.join(self.folder, field.stringValue.trimmingCharacters(in: .whitespaces)) else {
                self.status.stringValue = "That name can't be used"
                return
            }
            ADBTool.shared.runFileCommand(serial: serial, "mkdir \(shellQuote(path))") { ok in
                if ok { self.reload() } else { self.status.stringValue = "Couldn't create the folder" }
            }
        }
    }

    @objc private func deleteSelected() {
        let items = selected
        guard let window = window, !items.isEmpty else { return }
        let commands = items.compactMap { PhoneFiles.join(folder, $0.name).flatMap { PhoneFiles.deleteCommand($0) } }
        guard commands.count == items.count else {
            status.stringValue = "The phone's main folders can't be deleted here"
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = items.count == 1 ? "Delete “\(items[0].name)” from your phone?" : "Delete \(items.count) items from your phone?"
        alert.informativeText = "They don't go to a trash folder, so this can't be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self = self, response == .alertFirstButtonReturn, let serial = self.serial else { return }
            ADBTool.shared.runFileCommand(serial: serial, commands.joined(separator: " && ")) { ok in
                self.reload()
                if !ok { FloatingBannerManager.shared.showMessage(title: "Not everything was deleted", body: "Your phone didn't allow it.") }
            }
        }
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { files.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard files.indices.contains(row) else { return nil }
        let file = files[row]
        switch tableColumn?.identifier.rawValue {
        case "name":
            let icon = NSImageView()
            icon.image = NSImage(systemSymbolName: file.isFolder ? "folder.fill" : "doc", accessibilityDescription: file.isFolder ? "Folder" : "File")
            let label = NSTextField(labelWithString: file.name)
            label.lineBreakMode = .byTruncatingMiddle
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let stack = NSStackView(views: [icon, label])
            stack.spacing = 6
            return stack
        case "size":
            return NSTextField(labelWithString: file.isFolder ? "–" : ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file))
        default:
            return NSTextField(labelWithString: DateFormatter.localizedString(from: file.modified, dateStyle: .medium, timeStyle: .short))
        }
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        tableView.setDropRow(-1, dropOperation: .on) // the whole table: files go into the folder that's open
        return .copy
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return false }
        upload(urls)
        return true
    }
}
