import Foundation

public struct CommandResult {
    public let code: Int32
    public let stdout: Data
    public let stderr: Data

    public init(code: Int32, stdout: Data, stderr: Data) {
        self.code = code
        self.stdout = stdout
        self.stderr = stderr
    }

    public var out: String { String(decoding: stdout, as: UTF8.self) }
    public var err: String { String(decoding: stderr, as: UTF8.self) }
    /// stdout and stderr joined and trimmed, for matching adb's human-readable replies.
    public var combined: String { (out + " " + err).trimmingCharacters(in: .whitespacesAndNewlines) }
    public var ok: Bool { code == 0 }

    public static let timedOut: Int32 = -2
    public static let launchFailed: Int32 = -1
}

/// Runs a child process while draining both pipes.
///
/// The pipes must be read while the child is running: a child that writes more than the pipe
/// buffer (64 KB) blocks until someone reads, so waiting for exit first deadlocks.
public enum ProcessRunner {
    private static let queue = DispatchQueue(label: "mirror.process.io", qos: .userInitiated, attributes: .concurrent)

    private final class Buffer {
        private let lock = NSLock()
        private var data = Data()
        func append(_ chunk: Data) { lock.lock(); data.append(chunk); lock.unlock() }
        var value: Data { lock.lock(); defer { lock.unlock() }; return data }
    }

    /// - Parameter timeout: seconds before the child is killed, or nil to wait for as long as it takes.
    public static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval? = 12) -> CommandResult {
        guard !executable.isEmpty else {
            return CommandResult(code: CommandResult.launchFailed, stdout: Data(), stderr: Data("executable not found".utf8))
        }
        let process = Process()
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice // `adb shell` would otherwise read our stdin

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            return CommandResult(code: CommandResult.launchFailed, stdout: Data(), stderr: Data(error.localizedDescription.utf8))
        }

        let outBuffer = Buffer()
        let errBuffer = Buffer()
        let readers = DispatchGroup()
        for (pipe, buffer) in [(outPipe, outBuffer), (errPipe, errBuffer)] {
            queue.async(group: readers) {
                while true {
                    let chunk = pipe.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                }
            }
        }

        if let timeout = timeout, exited.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
            }
            return CommandResult(code: CommandResult.timedOut, stdout: outBuffer.value, stderr: Data("command timed out".utf8))
        } else if timeout == nil {
            exited.wait()
        }
        // A daemon started by the child (the adb server) may hold the pipes open, so don't wait for EOF forever.
        _ = readers.wait(timeout: .now() + 2)
        return CommandResult(code: process.terminationStatus, stdout: outBuffer.value, stderr: errBuffer.value)
    }
}

/// Quotes a string for the *device's* shell: `adb shell` joins its arguments with spaces and re-parses them.
public func shellQuote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}
