import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// A TCP connection to a port on this Mac that adb forwards to the phone.
///
/// `shutdown()` may be called from any thread and unblocks readers. The descriptor is closed only when the last
/// reference goes away, so a reader can never touch a descriptor number that has been reused.
public final class LoopbackSocket {
    private let fd: Int32
    private let writeLock = NSLock()

    public init?(port: UInt16) {
        #if canImport(Darwin)
        let s = socket(AF_INET, SOCK_STREAM, 0)
        #else
        let s = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard s >= 0 else { return nil }
        var one: Int32 = 1
        let len = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(s, Int32(IPPROTO_TCP), TCP_NODELAY, &one, len)
        var addr = sockaddr_in()
        #if canImport(Darwin)
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, len)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr)
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard r == 0 else { _ = closeDescriptor(s); return nil }
        fd = s
    }

    deinit { _ = closeDescriptor(fd) }

    #if canImport(Darwin)
    private static let shutBoth = SHUT_RDWR
    private static let sendFlags: Int32 = 0
    #else
    private static let shutBoth = Int32(SHUT_RDWR)
    private static let sendFlags = Int32(MSG_NOSIGNAL)
    #endif

    public func shutdown() { _ = shutdownDescriptor(fd, Self.shutBoth) }

    /// Reads exactly `count` bytes, or returns nil at end of stream.
    public func read(_ count: Int) -> Data? {
        if count == 0 { return Data() }
        guard count > 0 else { return nil }
        var buffer = Data(count: count)
        let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
            var done = 0
            while done < count {
                let n = recv(fd, raw.baseAddress! + done, count - done, 0)
                if n > 0 { done += n } else if n < 0 && errno == EINTR { continue } else { return false }
            }
            return true
        }
        return ok ? buffer : nil
    }

    /// Reads whatever is available, up to `max` bytes. nil at end of stream.
    public func readSome(max: Int = 65536) -> Data? {
        var buffer = Data(count: max)
        while true {
            let n = buffer.withUnsafeMutableBytes { recv(fd, $0.baseAddress!, max, 0) }
            if n > 0 { return buffer.prefix(n) }
            if n < 0 && errno == EINTR { continue }
            return nil
        }
    }

    @discardableResult
    public func write(_ data: Data) -> Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        return data.withUnsafeBytes { raw -> Bool in
            var done = 0
            while done < raw.count {
                let n = send(fd, raw.baseAddress! + done, raw.count - done, Self.sendFlags)
                if n > 0 { done += n } else if n < 0 && errno == EINTR { continue } else { return false }
            }
            return true
        }
    }
}

private func closeDescriptor(_ fd: Int32) -> Int32 { close(fd) }
private func shutdownDescriptor(_ fd: Int32, _ how: Int32) -> Int32 { shutdown(fd, how) }
