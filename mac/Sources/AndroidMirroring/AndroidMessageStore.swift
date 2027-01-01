import Cocoa
import MirrorCore

struct ChatMessage: Codable, Equatable {
    var id: String
    var threadKey: String
    var senderName: String
    var body: String
    var date: Date
    var isOutgoing: Bool
    var isRead: Bool
    var mmsImagePartId: String?
    /// For messages sent from this Mac: "Sending…", "Sent", or why it failed.
    var status: String?
}

struct ChatThread: Codable, Equatable {
    var id: String            // the last ten digits of a phone number, "group:<id>", or "package|name"
    var displayName: String
    var address: String       // empty for groups and other apps
    var packageName: String
    var sourceName: String
    var isSMS: Bool
    var hasUnread: Bool
    var messages: [ChatMessage]

    var lastDate: Date { messages.last?.date ?? .distantPast }
    var lastPreview: String {
        guard let m = messages.last else { return "" }
        return m.body.isEmpty ? "Photo" : m.body
    }
    var isGroup: Bool { id.hasPrefix("group:") }
}

extension Notification.Name {
    static let messageStoreDidUpdate = Notification.Name("AndroidMessageStoreDidUpdate")
}

/// Text messages, plus conversations from other apps pieced together from their notifications.
/// Use from the main thread.
final class AndroidMessageStore {
    static let shared = AndroidMessageStore()

    private(set) var threads: [ChatThread] = []
    private(set) var smsAccessBlocked = false

    private var serial: String?
    private var timer: Timer?
    private var isSyncing = false
    private var syncAgain = false
    /// Increased when the phone changes, so that a slow reply from the last one is ignored.
    private var generation = 0
    private var newestSync: Date?
    private var syncingWithConnector: Bool?
    private var contacts: [String: String] = [:]
    private var smsMessages: [String: ChatMessage] = [:]
    private var threadInfo: [String: (name: String, address: String)] = [:]
    /// Sent from this Mac, and not yet seen in the phone's own message list.
    private var outbox: [ChatMessage] = []
    private var appThreads: [String: ChatThread] = [:]
    private var readUpTo: [String: Date] = [:]
    private var images: [String: NSImage] = [:]
    private var saveWork: DispatchWorkItem?

    private static let smsApps: Set<String> = ["com.google.android.apps.messaging", "com.samsung.android.messaging"]
    private let cacheFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AndroidMirroring", isDirectory: true)
    private var cacheURL: URL { cacheFolder.appendingPathComponent("messages_v3.json") }

    private struct Cache: Codable {
        var sms: [ChatMessage]
        var names: [String: [String]]
        var apps: [ChatThread]
        var read: [String: Date]
    }

    private init() {
        // The copy that versions before 3.0 kept, which had no access limits of its own.
        try? FileManager.default.removeItem(at: cacheFolder.appendingPathComponent("messages_cache.json"))
        load()
        rebuild()
        NotificationCenter.default.addObserver(self, selector: #selector(notificationsUpdated), name: .deviceManagerDidUpdateNotifications, object: nil)
    }

    // MARK: Syncing

    func start(serial: String) {
        stop()
        self.serial = serial
        sourceChanged()
    }

    func stop() {
        generation += 1
        timer?.invalidate()
        timer = nil
        serial = nil
        isSyncing = false
        syncAgain = false
        newestSync = nil
        syncingWithConnector = nil
    }

    /// Called when a phone starts, and when the Connector connects or disconnects.
    func sourceChanged(force: Bool = false) {
        let connector = ConnectorManager.shared.isConnected
        guard serial != nil, force || connector != syncingWithConnector else { return }
        syncingWithConnector = connector
        timer?.invalidate()
        // The Connector says when something changes. Without it, look regularly.
        timer = Timer.scheduledTimer(withTimeInterval: connector ? 300 : 10, repeats: true) { [weak self] _ in self?.syncNow() }
        newestSync = nil
        syncNow()
    }

    func syncNow() {
        guard let serial = serial else { return }
        if isSyncing { syncAgain = true; return }
        isSyncing = true
        let generation = self.generation
        let full = newestSync == nil
        // After the first full sync, fetch only the last day again to pick up new messages and changed read marks.
        let since = full ? Date().addingTimeInterval(-365 * 86400) : (newestSync ?? Date()).addingTimeInterval(-86400)

        if ConnectorManager.shared.isConnected {
            let finish = { [weak self] in
                ConnectorManager.shared.request("sms.list", ["since": Int(since.timeIntervalSince1970 * 1000), "limit": 3000], timeout: 60) { r in
                    guard let self = self, self.generation == generation else { return }
                    switch r {
                    case .success(let d): self.merge(connector: d, since: since)
                    case .failure: self.finishSync(blocked: ConnectorManager.shared.isConnected)
                    }
                }
            }
            guard full else { finish(); return }
            ConnectorManager.shared.request("contacts", timeout: 30) { [weak self] r in
                guard let self = self, self.generation == generation else { return }
                if case .success(let d) = r { self.setContacts(d.list("contacts").map { ($0.string("name"), $0.string("number")) }) }
                finish()
            }
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let adb = ADBTool.shared
            var people: [(String, String)]?
            if full {
                let r = adb.queryContent(serial: serial, uri: "content://com.android.contacts/data/phones", columns: ["data1", "display_name"])
                people = ContentRows.parse(r.out, columns: ["data1", "display_name"]).compactMap { row in
                    guard let number = row["data1"], let name = row["display_name"] else { return nil }
                    return (name, number)
                }
            }
            let columns = ["_id", "address", "date", "type", "read", "body"] // the message text must be last
            let ms = Int(since.timeIntervalSince1970 * 1000)
            let r = adb.queryContent(serial: serial, uri: "content://sms", columns: columns, whereClause: "date > \(ms)", sort: "date DESC", timeout: 45)
            let rows = ContentRows.parse(r.out, columns: columns)
            let blocked = r.combined.contains("Permission Denial") || r.combined.contains("SecurityException")
            DispatchQueue.main.async {
                guard let self = self, self.generation == generation else { return }
                if let p = people, !p.isEmpty { self.setContacts(p) }
                if blocked || !r.ok { self.finishSync(blocked: blocked); return }
                self.merge(rows: rows, since: since)
            }
        }
    }

    private func finishSync(blocked: Bool) {
        isSyncing = false
        let changed = blocked != smsAccessBlocked
        smsAccessBlocked = blocked
        if changed { NotificationCenter.default.post(name: .messageStoreDidUpdate, object: nil) }
        if syncAgain { syncAgain = false; syncNow() }
    }

    private func setContacts(_ list: [(String, String)]) {
        contacts = Dictionary(list.map { (PhoneNumbers.key($0.1), $0.0) }, uniquingKeysWith: { first, _ in first })
    }

    private func merge(connector d: ConnectorClient.Payload, since: Date) {
        var people: [Int: [String]] = [:]
        for t in d.list("threads") { people[t.int("id")] = t["recipients"] as? [String] ?? [] }
        var fresh: [ChatMessage] = []
        for m in d.list("messages") {
            guard let date = m.date("date") else { continue }
            let recipients = people[m.int("thread")] ?? []
            let sender = m.string("address")
            let key: String
            if recipients.count > 1 {
                key = "group:\(m.int("thread"))"
                threadInfo[key] = (recipients.map { contactName(for: $0) ?? PhoneNumbers.format($0) }.joined(separator: ", "), "")
            } else {
                let address = recipients.first ?? sender
                guard !address.isEmpty else { continue }
                key = PhoneNumbers.key(address)
                threadInfo[key] = (contactName(for: address) ?? PhoneNumbers.format(address), address)
            }
            fresh.append(message(id: m.string("id"), key: key, sender: sender, body: m.string("body"), date: date,
                                 type: m.int("type"), read: m.bool("read"), image: m["image"] as? String))
        }
        store(fresh, since: since)
    }

    private func merge(rows: [[String: String]], since: Date) {
        var fresh: [ChatMessage] = []
        for row in rows {
            guard let id = row["_id"], let address = row["address"], !address.isEmpty,
                  let ms = row["date"].flatMap(Double.init), let type = row["type"].flatMap(Int.init), type != 3 else { continue }
            let key = PhoneNumbers.key(address)
            threadInfo[key] = (contactName(for: address) ?? PhoneNumbers.format(address), address)
            fresh.append(message(id: "sms-\(id)", key: key, sender: address, body: row["body"] ?? "",
                                 date: Date(timeIntervalSince1970: ms / 1000), type: type, read: row["read"] == "1", image: nil))
        }
        store(fresh, since: since)
    }

    /// Types: 1 received, 2 sent, 4 and 6 on their way, 5 failed.
    private func message(id: String, key: String, sender: String, body: String, date: Date, type: Int, read: Bool, image: String?) -> ChatMessage {
        let outgoing = type != 1
        return ChatMessage(
            id: id, threadKey: key, senderName: outgoing ? "Me" : (contactName(for: sender) ?? PhoneNumbers.format(sender)),
            body: body, date: date, isOutgoing: outgoing, isRead: read || outgoing, mmsImagePartId: image,
            status: type == 5 ? "Not sent" : (type == 4 || type == 6 ? "Sending…" : nil))
    }

    private func store(_ fresh: [ChatMessage], since: Date) {
        // Whatever the phone no longer lists in this period was deleted there.
        smsMessages = smsMessages.filter { $0.value.date <= since }
        for m in fresh { smsMessages[m.id] = m }
        outbox.removeAll { sent in
            fresh.contains { $0.isOutgoing && $0.threadKey == sent.threadKey && $0.body == sent.body && abs($0.date.timeIntervalSince(sent.date)) < 300 }
        }
        newestSync = fresh.map { $0.date }.max() ?? newestSync ?? Date()
        finishSync(blocked: false)
        rebuild()
    }

    // MARK: Conversations from notifications

    @objc private func notificationsUpdated() {
        for item in DeviceManager.shared.notifications.items where item.isMessaging && !item.isRinging {
            let key = "\(item.packageName)|\(item.conversation.lowercased())"
            let lines = item.history.isEmpty
                ? [AndroidNotificationItem.HistoryLine(sender: item.title, mine: false, text: item.body, date: item.date ?? Date())]
                : item.history
            var thread = appThreads[key] ?? ChatThread(
                id: key, displayName: item.conversation, address: "", packageName: item.packageName,
                sourceName: Self.smsApps.contains(item.packageName) ? "RCS" : item.appName,
                isSMS: false, hasUnread: false, messages: [])
            for line in lines where !line.text.isEmpty && !Self.contains(thread.messages, line.text, line.date) {
                thread.messages.append(ChatMessage(
                    id: "app-" + String(stableHash("\(key)|\(line.date.timeIntervalSince1970)|\(line.text)"), radix: 36),
                    threadKey: key, senderName: line.mine ? "Me" : (line.sender.isEmpty ? item.conversation : line.sender),
                    body: line.text, date: line.date, isOutgoing: line.mine, isRead: line.mine, mmsImagePartId: nil, status: nil))
            }
            thread.messages.sort { $0.date < $1.date }
            thread.messages = Array(thread.messages.suffix(300))
            appThreads[key] = thread
        }
        rebuild()
    }

    private static func contains(_ messages: [ChatMessage], _ body: String, _ date: Date) -> Bool {
        messages.suffix(80).contains { $0.body == body && abs($0.date.timeIntervalSince(date)) < 120 }
    }

    /// The live notification through which a conversation can be answered.
    func replyKey(for thread: ChatThread) -> String? {
        guard ConnectorManager.shared.isConnected else { return nil }
        return DeviceManager.shared.notifications.items.first { item in
            guard item.canReply else { return false }
            if thread.isSMS {
                return Self.smsApps.contains(item.packageName) && item.conversation.lowercased() == thread.displayName.lowercased()
            }
            return "\(item.packageName)|\(item.conversation.lowercased())" == thread.id
        }?.key
    }

    // MARK: Combining

    private func rebuild() {
        var combined: [String: ChatThread] = [:]
        for m in Array(smsMessages.values) + outbox.filter({ !$0.threadKey.contains("|") }) {
            if combined[m.threadKey] == nil {
                let info = threadInfo[m.threadKey] ?? (m.threadKey, m.threadKey)
                combined[m.threadKey] = ChatThread(
                    id: m.threadKey, displayName: info.name, address: info.address,
                    packageName: "com.google.android.apps.messaging", sourceName: "SMS", isSMS: true, hasUnread: false, messages: [])
            }
            combined[m.threadKey]?.messages.append(m)
        }
        for app in appThreads.values {
            // RCS chats aren't in the phone's SMS list, so show them in the same person's SMS conversation.
            if Self.smsApps.contains(app.packageName),
               let match = combined.first(where: { $0.value.isSMS && $0.value.displayName.lowercased() == app.displayName.lowercased() })?.key {
                let existing = combined[match]!.messages
                combined[match]!.messages += app.messages.filter { !Self.contains(existing.sorted { $0.date < $1.date }, $0.body, $0.date) }
            } else {
                var t = app
                t.messages += outbox.filter { $0.threadKey == app.id }
                combined[app.id] = t
            }
        }
        var next: [ChatThread] = []
        for var thread in combined.values {
            thread.messages.sort { (a: ChatMessage, b: ChatMessage) -> Bool in a.date < b.date }
            let read: Date = readUpTo[thread.id] ?? Date.distantPast
            thread.hasUnread = thread.messages.suffix(20).contains { (m: ChatMessage) -> Bool in
                !m.isOutgoing && !m.isRead && m.date > read
            }
            next.append(thread)
        }
        next.sort { (a: ChatThread, b: ChatThread) -> Bool in
            let first = a.lastDate, second = b.lastDate
            return first == second ? a.id < b.id : first > second
        }

        guard next != threads else { return }
        threads = next
        NotificationCenter.default.post(name: .messageStoreDidUpdate, object: nil)
        scheduleSave()
    }

    func markRead(_ id: String) {
        guard let t = threads.first(where: { $0.id == id }), t.hasUnread else { return }
        readUpTo[id] = t.lastDate
        rebuild()
    }

    // MARK: Contacts

    func contactName(for address: String) -> String? { contacts[PhoneNumbers.key(address)] }

    func searchContacts(_ query: String) -> [(name: String, number: String)] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        return contacts.filter { $0.value.lowercased().contains(q) || $0.key.contains(q) }
            .map { (name: $0.value, number: $0.key) }.sorted { $0.name < $1.name }.prefix(8).map { $0 }
    }

    // MARK: Sending

    /// Sends a text message. If this phone can't send from here, `needsPhone` is true and nothing was sent.
    func sendSMS(to address: String, body: String, completion: @escaping (_ needsPhone: Bool) -> Void) {
        guard let serial = serial else { completion(true); return }
        let key = PhoneNumbers.key(address)
        if threadInfo[key] == nil { threadInfo[key] = (contactName(for: address) ?? PhoneNumbers.format(address), address) }
        let token = addToOutbox(key: key, body: body)
        if ConnectorManager.shared.isConnected && ConnectorManager.shared.permissions["sendSms"] == true {
            ConnectorManager.shared.request("sms.send", ["to": address, "text": body, "token": token], timeout: 20) { [weak self] r in
                if case .failure(let e) = r {
                    // After a timeout the message may have gone, so say so rather than risk sending it twice.
                    self?.setStatus(token, e == .timedOut || e == .disconnected ? "Not confirmed. Check your phone." : "Not sent: \(e.message)")
                }
                completion(false)
            }
            return
        }
        ADBTool.shared.sendSMSDirect(serial: serial, to: address, body: body) { [weak self] ok in
            if ok {
                self?.setStatus(token, "Sent")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.syncNow() }
            } else {
                self?.outbox.removeAll { $0.id == token }
                self?.rebuild()
            }
            completion(!ok)
        }
    }

    /// Answers through the app's own notification, which works for RCS, WhatsApp, Signal and most others.
    func reply(in thread: ChatThread, notificationKey: String, body: String) {
        let token = addToOutbox(key: thread.id, body: body)
        DeviceManager.shared.notifications.reply(to: notificationKey, text: body) { [weak self] ok, error in
            self?.setStatus(token, ok ? "Sent" : "Not sent: \(error)")
        }
    }

    func sendStatus(token: String, state: String, error: String) {
        setStatus(token, state == "sent" ? "Sent" : "Not sent: \(error)")
        if state == "sent" { syncNow() }
    }

    private func addToOutbox(key: String, body: String) -> String {
        let token = "local-" + UUID().uuidString
        outbox.append(ChatMessage(id: token, threadKey: key, senderName: "Me", body: body, date: Date(),
                                  isOutgoing: true, isRead: true, mmsImagePartId: nil, status: "Sending…"))
        rebuild()
        return token
    }

    private func setStatus(_ token: String, _ status: String) {
        guard let i = outbox.firstIndex(where: { $0.id == token }) else { return }
        outbox[i].status = status
        rebuild()
    }

    // MARK: Pictures

    func cachedImage(_ part: String) -> NSImage? { images[part] }

    func loadImage(_ part: String, completion: @escaping (NSImage?) -> Void) {
        if let hit = images[part] { completion(hit); return }
        let done: (Data?) -> Void = { [weak self] data in
            let image = data.flatMap { NSImage(data: $0) }
            if let i = image { self?.images[part] = i }
            completion(image)
        }
        if ConnectorManager.shared.isConnected {
            ConnectorManager.shared.request("sms.image", ["part": part], timeout: 40) { r in
                if case .success(let d) = r { done(Data(base64Encoded: d.string("image"))) } else { done(nil) }
            }
        } else if let serial = serial, part.allSatisfy({ $0.isNumber }) {
            DispatchQueue.global(qos: .utility).async {
                let data = ADBTool.shared.readContent(serial: serial, uri: "content://mms/part/\(part)")
                DispatchQueue.main.async { done(data) }
            }
        } else { done(nil) }
    }

    // MARK: The copy on this Mac

    private func scheduleSave() {
        guard Prefs.saveMessages, saveWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.saveWork = nil; self?.save() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    func save() {
        guard Prefs.saveMessages else { return }
        let recent = smsMessages.values.sorted { $0.date > $1.date }.prefix(3000)
        let cache = Cache(sms: Array(recent), names: threadInfo.mapValues { [$0.name, $0.address] }, apps: Array(appThreads.values), read: readUpTo)
        guard let data = try? JSONEncoder().encode(cache) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: cacheFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: cacheURL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cacheURL.path) // for this user only
    }

    private func load() {
        guard Prefs.saveMessages, let data = try? Data(contentsOf: cacheURL),
              let c = try? JSONDecoder().decode(Cache.self, from: data) else { return }
        smsMessages = Dictionary(c.sms.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        threadInfo = c.names.compactMapValues { $0.count == 2 ? ($0[0], $0[1]) : nil }
        appThreads = Dictionary(c.apps.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        readUpTo = c.read
    }

    func deleteSavedMessages() {
        saveWork?.cancel()
        saveWork = nil
        try? FileManager.default.removeItem(at: cacheURL)
        smsMessages.removeAll()
        appThreads.removeAll()
        images.removeAll()
        newestSync = nil
        rebuild()
        saveWork?.cancel()
        saveWork = nil
    }
}
