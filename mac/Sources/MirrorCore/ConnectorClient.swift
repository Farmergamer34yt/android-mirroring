import Foundation

/// Talks to the Mirroring Connector app on the phone.
///
/// Each message is one line of JSON. Requests carry an `id` that the reply repeats. Events carry `event`.
/// The connection runs through adb, so it exists only for a phone that has authorised this Mac.
public final class ConnectorClient {
    public static let package = "app.mirroring.connector"
    public static let socketName = "localabstract:mirroring-connector"
    public static let protocolVersion = 1
    static let maxLine = 32 << 20

    public typealias Payload = [String: Any]
    public enum Failure: Error, Equatable {
        case disconnected
        case timedOut
        case remote(String)
        public var message: String {
            switch self {
            case .disconnected: return "The phone disconnected"
            case .timedOut: return "The phone didn't answer in time"
            case .remote(let m): return m
            }
        }
    }

    /// Called on a background queue.
    public var onEvent: ((String, Payload) -> Void)?
    public var onClose: (() -> Void)?

    private let socket: LoopbackSocket
    private let lock = NSLock()
    private var nextID = 1
    private var pending: [Int: (Result<Payload, Failure>) -> Void] = [:]
    private var closed = false
    private let timers = DispatchQueue(label: "mirror.connector.timers")
    private let writer = DispatchQueue(label: "mirror.connector.write")

    public init?(port: UInt16) {
        guard let s = LoopbackSocket(port: port) else { return nil }
        socket = s
    }

    /// Starts reading. Set `onEvent` and `onClose` first.
    public func start() {
        let thread = Thread { [self] in readLoop() }
        thread.name = "mirror.connector.read"
        thread.start()
    }

    public func close() { socket.shutdown() }

    public func request(_ cmd: String, _ args: Payload = [:], timeout: TimeInterval = 15,
                        completion: @escaping (Result<Payload, Failure>) -> Void) {
        lock.lock()
        if closed { lock.unlock(); completion(.failure(.disconnected)); return }
        let id = nextID
        nextID += 1
        pending[id] = completion
        lock.unlock()

        var message = args
        message["id"] = id
        message["cmd"] = cmd
        guard JSONSerialization.isValidJSONObject(message),
              var line = try? JSONSerialization.data(withJSONObject: message) else {
            finish(id, .failure(.remote("Invalid request")))
            return
        }
        line.append(0x0A)
        let packet = line
        writer.async { [self] in
            if !socket.write(packet) { finish(id, .failure(.disconnected)) }
        }
        timers.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(id, .failure(.timedOut)) }
    }

    /// Blocking form, for background queues only.
    public func call(_ cmd: String, _ args: Payload = [:], timeout: TimeInterval = 15) -> Result<Payload, Failure> {
        let done = DispatchSemaphore(value: 0)
        var result: Result<Payload, Failure> = .failure(.timedOut)
        request(cmd, args, timeout: timeout) { result = $0; done.signal() }
        done.wait()
        return result
    }

    private func finish(_ id: Int, _ result: Result<Payload, Failure>) {
        lock.lock()
        let completion = pending.removeValue(forKey: id)
        lock.unlock()
        completion?(result)
    }

    private func readLoop() {
        var buffer = Data()
        var scanned = 0
        while let chunk = socket.readSome() {
            buffer.append(chunk)
            while let nl = buffer[(buffer.startIndex + scanned)...].firstIndex(of: 0x0A) {
                handle(buffer[buffer.startIndex..<nl])
                buffer = Data(buffer[(nl + 1)...])
                scanned = 0
            }
            scanned = buffer.count
            if buffer.count > Self.maxLine { break }
        }
        socket.shutdown()
        lock.lock()
        closed = true
        let waiting = pending
        pending.removeAll()
        lock.unlock()
        waiting.values.forEach { $0(.failure(.disconnected)) }
        onClose?()
    }

    private func handle(_ line: Data) {
        guard let message = (try? JSONSerialization.jsonObject(with: line)) as? Payload else { return }
        if let event = message["event"] as? String {
            onEvent?(event, message["data"] as? Payload ?? [:])
        } else if let id = message["id"] as? Int {
            if message["ok"] as? Bool == true {
                finish(id, .success(message["data"] as? Payload ?? [:]))
            } else {
                finish(id, .failure(.remote(message["error"] as? String ?? "Unknown error")))
            }
        }
    }
}

public extension Dictionary where Key == String, Value == Any {
    func string(_ k: String) -> String { self[k] as? String ?? "" }
    func int(_ k: String) -> Int { (self[k] as? NSNumber)?.intValue ?? 0 }
    func bool(_ k: String) -> Bool { self[k] as? Bool ?? false }
    func list(_ k: String) -> [[String: Any]] { self[k] as? [[String: Any]] ?? [] }
    /// Milliseconds since 1970.
    func date(_ k: String) -> Date? {
        guard let ms = (self[k] as? NSNumber)?.doubleValue, ms > 0 else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }
}

/// Files shared from the phone are copied out with `adb pull`. The path comes from the phone, so check it.
public enum SharedFile {
    static let folder = "/sdcard/Android/data/\(ConnectorClient.package)/files/outbox/"

    public static func isAllowed(remotePath: String) -> Bool {
        guard remotePath.hasPrefix(folder) else { return false }
        let rest = remotePath.dropFirst(folder.count)
        return !rest.isEmpty && !rest.components(separatedBy: "/").contains("..")
    }

    /// A plain file name that can't leave the download folder or become a hidden file.
    public static func safeName(_ raw: String) -> String {
        let last = raw.components(separatedBy: CharacterSet(charactersIn: "/\\:")).last ?? ""
        var name = String(last.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        while name.hasPrefix(".") { name.removeFirst() }
        name = String(name.prefix(180)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Shared file" : name
    }

    /// Never overwrites: "a.jpg" becomes "a 2.jpg".
    public static func uniqueURL(in directory: URL, name: String) -> URL {
        let safe = safeName(name)
        var url = directory.appendingPathComponent(safe)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }
}
