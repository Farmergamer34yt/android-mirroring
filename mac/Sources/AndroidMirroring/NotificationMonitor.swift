import Cocoa
import UserNotifications
import MirrorCore

struct AndroidNotificationItem: Equatable {
    struct Action: Equatable {
        let index: Int
        let title: String
    }
    struct HistoryLine: Equatable {
        let sender: String
        let mine: Bool
        let text: String
        let date: Date
    }

    var key = ""
    var packageName = ""
    var appName = ""
    var title = ""
    /// The person or group, without the latest sender's name.
    var conversation = ""
    var body = ""
    var date: Date?
    var isMessaging = false
    var isLive = false
    var isRinging = false
    var isSilent = false
    var alertsOnce = false
    var canReply = false
    var clearable = true
    /// 0 to 1 when the notification shows progress.
    var progress: Double?
    var actions: [Action] = []
    var history: [HistoryLine] = []

    /// A one-time sign-in code in the text.
    var code: String? { CodeDetector.find(in: body) }

    var fingerprint: String { "\(key)|\(title)|\(body)" }

    /// From the Connector.
    init(_ d: ConnectorClient.Payload) {
        key = d.string("key")
        packageName = d.string("package")
        appName = d.string("app")
        title = d.string("title").isEmpty ? appName : d.string("title")
        conversation = d.string("conversation").isEmpty ? title : d.string("conversation")
        body = d.string("text")
        date = d.date("time")
        isMessaging = d.bool("messaging")
        isLive = d.bool("live")
        isRinging = d.bool("ringing")
        isSilent = d.bool("silent")
        alertsOnce = d.bool("alertOnce")
        canReply = d.bool("canReply")
        clearable = d.bool("clearable")
        if d.int("progressMax") > 0 { progress = Double(d.int("progress")) / Double(d.int("progressMax")) }
        actions = d.list("actions").map { Action(index: $0.int("index"), title: $0.string("title")) }
        history = d.list("messages").compactMap { m in
            guard let date = m.date("time"), !m.string("text").isEmpty else { return nil }
            return HistoryLine(sender: m.string("sender"), mine: m.bool("mine"), text: m.string("text"), date: date)
        }
    }

    /// From `dumpsys`.
    init(_ d: DumpedNotification) {
        let visual = AppIconRenderer.shared.visual(for: d.package)
        key = d.key
        packageName = d.package
        appName = visual.displayName
        title = d.title.isEmpty ? appName : d.title
        conversation = title
        body = d.body
        date = d.postTime
        isMessaging = visual.isMessaging || d.category == "msg"
    }

    init(testMessage: String) {
        key = "test"
        packageName = "com.google.android.apps.messaging"
        appName = "Messages"
        title = "Test notification"
        body = testMessage
        date = Date()
    }
}

/// Collects the phone's notifications and shows them on the Mac. Use from the main thread.
///
/// The Connector sends notifications as they happen. Without it, this reads the phone's notification list every
/// few seconds, which works but can't reply, answer or clear.
final class NotificationMonitor: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: ((AndroidNotificationItem) -> Void)?
    private(set) var items: [AndroidNotificationItem] = []
    private(set) var systemPermission = false

    private var timer: Timer?
    private var serial: String?
    private var seen = Set<String>()
    private var seenKeys = Set<String>()
    private var dismissed = Set<String>()
    private var primed = false
    private var isPolling = false

    private static let categoryCode = "phone.code"
    private static let actionCopy = "copy"
    private static let categoryReply = "phone.reply"
    private static let actionReply = "reply"
    private static let actionClear = "clear"

    override init() {
        super.init()
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let reply = UNTextInputNotificationAction(identifier: Self.actionReply, title: "Reply", options: [], textInputButtonTitle: "Send", textInputPlaceholder: "Message")
        let clear = UNNotificationAction(identifier: Self.actionClear, title: "Clear on Phone", options: [])
        let copy = UNNotificationAction(identifier: Self.actionCopy, title: "Copy Code", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.categoryCode, actions: [copy, clear], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Self.categoryReply, actions: [reply, clear], intentIdentifiers: [], options: [])
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPermission), name: NSApplication.didBecomeActiveNotification, object: nil)
        refreshPermission()
    }

    @objc func refreshPermission() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async { self?.systemPermission = settings.authorizationStatus == .authorized }
        }
    }

    /// Asked only when someone chooses system notifications, not at first launch.
    func requestSystemPermission(completion: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
            DispatchQueue.main.async { self?.systemPermission = granted; completion(granted) }
        }
    }

    // MARK: Lifecycle

    func start(serial: String) {
        stop()
        self.serial = serial
        sourceChanged()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        serial = nil
        primed = false
        seen.removeAll()
        seenKeys.removeAll()
        dismissed.removeAll()
        FloatingBannerManager.shared.dismissAll()
        update([])
    }

    /// Called when the Connector connects or disconnects.
    func sourceChanged() {
        guard serial != nil else { return }
        if ConnectorManager.shared.isConnected {
            guard timer != nil || !primed else { return }
            timer?.invalidate()
            timer = nil
            // The two sources word things slightly differently, so without this, old notifications would look new.
            primed = false
            reload()
        } else if timer == nil {
            primed = false
            reload()
            timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.reload() }
        }
    }

    func reload() {
        guard let serial = serial else { return }
        if ConnectorManager.shared.isConnected {
            ConnectorManager.shared.request("notifications") { [weak self] r in
                guard let self = self, self.serial == serial, case .success(let d) = r else { return }
                self.apply(d.list("notifications").map { AndroidNotificationItem($0) })
            }
            return
        }
        guard !isPolling else { return }
        isPolling = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let parsed = NotificationDump.parse(ADBTool.shared.dumpNotifications(serial: serial))
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isPolling = false
                guard self.serial == serial, !ConnectorManager.shared.isConnected else { return }
                self.apply(parsed.map { AndroidNotificationItem($0) })
            }
        }
    }

    // MARK: Incoming

    private func apply(_ list: [AndroidNotificationItem]) {
        let current = list.filter { !dismissed.contains($0.key) }
        // Whatever was already on the phone when it connected isn't news.
        if primed { current.filter { !seen.contains($0.fingerprint) }.prefix(5).forEach { announce($0) } }
        // A call that's ringing right now is worth showing even so.
        if !primed { current.filter { $0.isRinging }.forEach { announce($0) } }
        current.forEach { remember($0) }
        primed = true
        update(current)
    }

    func received(_ d: ConnectorClient.Payload) {
        let item = AndroidNotificationItem(d)
        guard !item.key.isEmpty else { return }
        dismissed.remove(item.key)
        let isNew = !seen.contains(item.fingerprint)
        let quietUpdate = item.alertsOnce && seenKeys.contains(item.key)
        if isNew && !quietUpdate { announce(item) }
        if !item.isRinging { FloatingBannerManager.shared.dismiss(tag: "call-" + item.key) }
        remember(item)
        update([item] + items.filter { $0.key != item.key })
    }

    func removed(key: String) {
        FloatingBannerManager.shared.dismiss(tag: key)
        FloatingBannerManager.shared.dismiss(tag: "call-" + key)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [key])
        seenKeys.remove(key)
        update(items.filter { $0.key != key })
    }

    private func remember(_ item: AndroidNotificationItem) {
        seen.insert(item.fingerprint)
        seenKeys.insert(item.key)
    }

    private func update(_ list: [AndroidNotificationItem]) {
        let sorted = list.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        guard sorted != items else { return }
        items = sorted
        let unread = sorted.filter { !$0.isLive && !$0.isSilent }.count
        NSApp.dockTile.badgeLabel = unread == 0 ? nil : "\(unread)"
        NotificationCenter.default.post(name: .deviceManagerDidUpdateNotifications, object: nil)
    }

    // MARK: Acting on notifications

    func clear(_ item: AndroidNotificationItem) {
        if ConnectorManager.shared.isConnected {
            ConnectorManager.shared.request("notification.dismiss", ["key": item.key])
        } else if let serial = serial {
            dismissed.insert(item.key)
            ADBTool.shared.snoozeNotification(serial: serial, key: item.key)
        }
        removed(key: item.key)
    }

    func clearAll() { items.filter { $0.clearable && !$0.isLive }.forEach { clear($0) } }

    func reply(to key: String, text: String, completion: ((Bool, String) -> Void)? = nil) {
        ConnectorManager.shared.request("notification.reply", ["key": key, "text": text]) { r in
            switch r {
            case .success: completion?(true, "")
            case .failure(let e):
                if let completion = completion { completion(false, e.message) } else {
                    FloatingBannerManager.shared.showMessage(title: "Reply not sent", body: e.message)
                }
            }
        }
    }

    func perform(_ action: AndroidNotificationItem.Action, on item: AndroidNotificationItem) {
        ConnectorManager.shared.request("notification.action", ["key": item.key, "index": action.index]) { r in
            if case .failure(let e) = r { FloatingBannerManager.shared.showMessage(title: "“\(action.title)” didn't work", body: e.message) }
        }
    }

    private func handleCall(_ item: AndroidNotificationItem, accept: Bool) {
        ConnectorManager.shared.request(accept ? "call.answer" : "call.decline", ["key": item.key]) { r in
            if case .failure(let e) = r { FloatingBannerManager.shared.showMessage(title: "Couldn't \(accept ? "answer" : "decline")", body: e.message) }
        }
    }

    func sendTest() { deliver(AndroidNotificationItem(testMessage: "Notifications from your phone will look like this.")) }

    // MARK: Banners

    /// Marked as private, so that clipboard histories don't keep it and it isn't sent back to the phone.
    static func copyCode(_ code: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(code, forType: .string)
        pb.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    }

    private func announce(_ item: AndroidNotificationItem) {
        if Prefs.autoCopyCodes, !item.isSilent, let code = item.code { Self.copyCode(code) }
        if item.isRinging {
            guard !Prefs.mutedPackages.contains(item.packageName) else { return }
            FloatingBannerManager.shared.show(BannerContent(
                tag: "call-" + item.key, icon: AppIconRenderer.shared.iconImage(for: item.packageName, size: 42),
                title: item.title, meta: "Incoming call", body: "The call's sound stays on your phone.",
                buttons: [
                    BannerButton(title: "Answer", isPrimary: true) { [weak self] in self?.handleCall(item, accept: true) },
                    BannerButton(title: "Decline", isDestructive: true) { [weak self] in self?.handleCall(item, accept: false) }
                ], staysUntilRemoved: true))
            return
        }
        guard Prefs.bannersEnabled, !item.isSilent, !item.isLive, !Prefs.mutedPackages.contains(item.packageName),
              Date() >= Prefs.bannersPausedUntil else { return }
        deliver(item)
    }

    private func deliver(_ item: AndroidNotificationItem) {
        guard Prefs.bannerStyle == "system", systemPermission else {
            var banner = BannerContent(
                tag: item.key, icon: AppIconRenderer.shared.iconImage(for: item.packageName, size: 42),
                title: item.title, meta: item.appName, body: item.body,
                onClick: { [weak self] in self?.onOpen?(item) })
            if let code = item.code { banner.buttons = [BannerButton(title: "Copy \(code)", action: { Self.copyCode(code) })] }
            if item.canReply { banner.onReply = { [weak self] text in self?.reply(to: item.key, text: text) } }
            FloatingBannerManager.shared.show(banner)
            return
        }
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.subtitle = item.appName
        content.body = item.body
        content.sound = .default
        content.threadIdentifier = item.packageName
        content.userInfo = ["key": item.key]
        if item.code != nil { content.categoryIdentifier = Self.categoryCode }
        else if item.canReply { content.categoryIdentifier = Self.categoryReply }
        if let url = AppIconRenderer.shared.writeAttachmentPNG(for: item.packageName),
           let attachment = try? UNNotificationAttachment(identifier: "icon", url: url, options: nil) {
            content.attachments = [attachment]
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.key, content: content, trigger: nil), withCompletionHandler: nil)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let key = response.notification.request.content.userInfo["key"] as? String ?? ""
        let identifier = response.actionIdentifier
        let codeText = response.notification.request.content.body
        let text = (response as? UNTextInputNotificationResponse)?.userText ?? ""
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if identifier == Self.actionReply {
                self.reply(to: key, text: text)
            } else if identifier == Self.actionCopy {
                if let code = CodeDetector.find(in: codeText) { Self.copyCode(code) }
            } else if let item = self.items.first(where: { $0.key == key }) {
                if identifier == Self.actionClear { self.clear(item) }
                else if identifier == UNNotificationDefaultActionIdentifier { self.onOpen?(item) }
            }
        }
        completionHandler()
    }
}
