import CoreMedia
import Foundation
import MirrorCore

/// All calls arrive on the main thread.
protocol ScrcpySessionDelegate: AnyObject {
    func session(_ session: ScrcpySession, didUpdateVideoSize width: Int, height: Int)
    func session(_ session: ScrcpySession, didProduceSampleBuffer sampleBuffer: CMSampleBuffer)
    func sessionDidConnect(_ session: ScrcpySession)
    func session(_ session: ScrcpySession, didDisconnect reason: String)
    func session(_ session: ScrcpySession, didReceiveClipboard text: String)
}

/// One mirrored display: the phone's own screen, or a separate one for a single app.
final class ScrcpySession {
    struct Options {
        var audio = true
        var highQuality = true
        var maxFPS = 60
        var turnScreenOffOnClose = false
        /// Opens this app on a display of its own instead of mirroring the phone's screen.
        var app: (package: String, display: Scrcpy.NewDisplay)?
    }

    weak var delegate: ScrcpySessionDelegate?
    let device: AndroidDevice
    private let options: Options

    private let lock = NSLock()
    private var stopped = false
    private var process: Process?
    private var sockets: [LoopbackSocket] = []
    private var control: LoopbackSocket?
    private var size = (width: 0, height: 0)
    private var lastError = ""
    private var activeRecorder: ScreenRecorder?

    private let writer = DispatchQueue(label: "mirror.control", qos: .userInteractive)
    private let audioPlayer = AudioPlayer()
    // Used only on the video thread.
    private var sps: Data?
    private var pps: Data?
    private var format: CMFormatDescription?
    private var clipboardSequence: UInt64 = 0

    init(device: AndroidDevice, options: Options) {
        self.device = device
        self.options = options
    }

    var videoSize: (width: Int, height: Int) { lock.lock(); defer { lock.unlock() }; return size }
    var isAudioMuted: Bool {
        get { audioPlayer.isMuted }
        set { audioPlayer.isMuted = newValue }
    }

    /// Set to record this session, or nil to stop feeding the recorder.
    var recorder: ScreenRecorder? {
        get { lock.lock(); defer { lock.unlock() }; return activeRecorder }
        set {
            lock.lock()
            activeRecorder = newValue
            lock.unlock()
            if newValue != nil { resetVideo() } // a movie has to begin with a key frame
        }
    }

    func start() { spawn("mirror.video") { [self] in run() } }

    /// Returns at once. The phone's side ends by itself when the connection closes.
    func stop() {
        lock.lock()
        let first = !stopped
        stopped = true
        let open = sockets
        let running = process
        sockets.removeAll()
        control = nil
        process = nil
        lock.unlock()
        guard first else { return }
        audioPlayer.stop()
        // Anything still queued, such as turning the phone's screen back on, goes out before the connection closes.
        writer.async { open.forEach { $0.shutdown() } }
        // If the connection has stalled, that write never finishes, so don't rely on it.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { open.forEach { $0.shutdown() } }
        // The server restores the phone's settings after the connection closes, so give it a moment.
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if let p = running, p.isRunning { p.terminate() }
        }
    }

    private func spawn(_ name: String, _ body: @escaping () -> Void) {
        let t = Thread(block: body)
        t.name = name
        t.qualityOfService = .userInteractive
        t.start()
    }

    private var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }

    private func adopt(_ s: LoopbackSocket, isControl: Bool = false) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if stopped { return false }
        sockets.append(s)
        if isControl { control = s }
        return true
    }

    private func fail(_ reason: String) {
        lock.lock()
        let wasStopped = stopped
        lock.unlock()
        guard !wasStopped else { return }
        stop()
        DispatchQueue.main.async { self.delegate?.session(self, didDisconnect: reason) }
    }

    // MARK: Starting

    private func run() {
        let adb = ADBTool.shared
        guard !adb.adbPath.isEmpty, !adb.serverPath.isEmpty else {
            fail("This copy of the app is incomplete. Download it again.")
            return
        }
        // A random name and a free port, so that sessions never collide with each other or with scrcpy itself.
        let scid = UInt32.random(in: 1...0x7FFF_FFFF)
        let id = String(format: "%08x", scid)
        let jar = "/data/local/tmp/mirroring-server-\(id).jar"
        guard adb.run(["-s", device.serial, "push", adb.serverPath, jar], timeout: 20).ok,
              let port = adb.forward(serial: device.serial, to: "localabstract:scrcpy_\(id)") else {
            fail("Couldn't reach your phone. Unlock it and check the connection.")
            return
        }
        defer { adb.removeForward(serial: device.serial, port: port) }

        let arguments = Scrcpy.serverArguments(
            scid: scid, audio: options.audio, maxSize: options.highQuality ? 1920 : 1280,
            bitRate: options.highQuality ? 12_000_000 : 4_000_000, maxFPS: options.maxFPS,
            turnScreenOffOnClose: options.turnScreenOffOnClose, newDisplay: options.app?.display)
        let command = "CLASSPATH=\(jar) app_process / com.genymobile.scrcpy.Server \(Scrcpy.version) " + arguments.joined(separator: " ")
        guard let server = launch(adb.adbPath, ["-s", device.serial, "shell", command]) else {
            fail("Couldn't start mirroring")
            return
        }

        // The server takes a moment to start listening. adb accepts the connection before then and closes it again,
        // so only the first byte proves that the server is there.
        var video: LoopbackSocket?
        for _ in 0..<100 {
            if isStopped { return }
            if let s = LoopbackSocket(port: port), s.read(1) != nil { video = s; break }
            if !server.isRunning { break }
            Thread.sleep(forTimeInterval: 0.1)
        }
        guard let videoSocket = video, adopt(videoSocket) else {
            fail(explain(lastErrorText))
            return
        }
        // The order matters: video, audio, control.
        if options.audio {
            guard let s = LoopbackSocket(port: port), adopt(s) else { fail("The connection was interrupted"); return }
            spawn("mirror.audio") { [self] in readAudio(s) }
        }
        guard let c = LoopbackSocket(port: port), adopt(c, isControl: true) else { fail("The connection was interrupted"); return }
        spawn("mirror.control.read") { [self] in readControl(c) }

        if let app = options.app { send(Scrcpy.startApp(app.package)) }
        readVideo(videoSocket)
        fail(lastErrorText.isEmpty ? "Your phone disconnected" : explain(lastErrorText))
    }

    private func launch(_ path: String, _ arguments: [String]) -> Process? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        for isError in [false, true] {
            let pipe = Pipe()
            if isError { p.standardError = pipe } else { p.standardOutput = pipe }
            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil; return }
                for line in String(decoding: data, as: UTF8.self).components(separatedBy: .newlines) where line.contains("ERROR") {
                    self?.lastErrorText = line.replacingOccurrences(of: "[server] ERROR: ", with: "").trimmingCharacters(in: .whitespaces)
                }
            }
        }
        lock.lock()
        defer { lock.unlock() }
        guard !stopped, (try? p.run()) != nil else { return nil }
        process = p
        return p
    }

    private var lastErrorText: String {
        get { lock.lock(); defer { lock.unlock() }; return lastError }
        set { lock.lock(); lastError = newValue; lock.unlock() }
    }

    private func explain(_ error: String) -> String {
        if error.isEmpty { return "Your phone didn't answer. Unlock it and try again." }
        if error.contains("INJECT_EVENTS") {
            return "Your phone blocks control from a computer. In Developer options, turn on “USB debugging (Security settings)”."
        }
        return error
    }

    // MARK: Video

    private func readVideo(_ s: LoopbackSocket) {
        guard s.read(4)?.be32(0) == Scrcpy.codecH264 else { return }
        var connected = false
        while let raw = s.read(12), let header = Scrcpy.header(raw) {
            switch header {
            case .session(let w, let h):
                setSize(w, h)
                if !connected {
                    connected = true
                    DispatchQueue.main.async { self.delegate?.sessionDidConnect(self) }
                }
            case .config(let n):
                guard n > 0, n < 32 << 20, let packet = s.read(n) else { return }
                decode(packet, ptsMicros: 0, keyFrame: false)
            case .media(let pts, let key, let n):
                guard n > 0, n < 32 << 20, let packet = s.read(n) else { return }
                decode(packet, ptsMicros: pts, keyFrame: key)
            }
        }
    }

    private func setSize(_ w: Int, _ h: Int) {
        guard (16...16384).contains(w), (16...16384).contains(h) else { return }
        lock.lock()
        let changed = size != (w, h)
        size = (w, h)
        lock.unlock()
        if changed { DispatchQueue.main.async { self.delegate?.session(self, didUpdateVideoSize: w, height: h) } }
    }

    private func decode(_ packet: Data, ptsMicros: UInt64, keyFrame: Bool) {
        var avcc = Data(capacity: packet.count + 16)
        var newParameters = false
        for unit in Scrcpy.nalUnits(packet) {
            switch (unit.first ?? 0) & 0x1F {
            case 7: sps = unit; newParameters = true
            case 8: pps = unit; newParameters = true
            default:
                withUnsafeBytes(of: UInt32(unit.count).bigEndian) { avcc.append(contentsOf: $0) }
                avcc.append(unit)
            }
        }
        if newParameters, let s = sps, let p = pps { format = makeFormat(s, p) ?? format }
        if !avcc.isEmpty, let r = recorder, let s = sps, let p = pps {
            let picture = videoSize
            r.video(avcc, sps: s, pps: p, width: picture.width, height: picture.height, ptsMicros: ptsMicros, keyFrame: keyFrame)
        }
        guard !avcc.isEmpty, let f = format, let sample = makeSample(avcc, f) else { return }
        DispatchQueue.main.async { self.delegate?.session(self, didProduceSampleBuffer: sample) }
    }

    private func makeFormat(_ sps: Data, _ pps: Data) -> CMFormatDescription? {
        var result: CMFormatDescription?
        sps.withUnsafeBytes { (s: UnsafeRawBufferPointer) in
            pps.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
                let pointers = [s.bindMemory(to: UInt8.self).baseAddress!, p.bindMemory(to: UInt8.self).baseAddress!]
                let sizes = [sps.count, pps.count]
                _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault, parameterSetCount: 2, parameterSetPointers: pointers,
                    parameterSetSizes: sizes, nalUnitHeaderLength: 4, formatDescriptionOut: &result)
            }
        }
        return result
    }

    private func makeSample(_ data: Data, _ format: CMFormatDescription) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: data.count, blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil, offsetToData: 0, dataLength: data.count, flags: 0, blockBufferOut: &block) == kCMBlockBufferNoErr,
            let buffer = block else { return nil }
        let copied = data.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: buffer, offsetIntoDestination: 0, dataLength: data.count)
        }
        guard copied == kCMBlockBufferNoErr else { return nil }
        var sample: CMSampleBuffer?
        var length = data.count
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .invalid, decodeTimeStamp: .invalid)
        guard CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault, dataBuffer: buffer, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &length,
            sampleBufferOut: &sample) == noErr, let result = sample else { return nil }
        // Show each frame as soon as it arrives instead of scheduling it.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(result, createIfNecessary: true), CFArrayGetCount(attachments) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return result
    }

    // MARK: Audio

    private func readAudio(_ s: LoopbackSocket) {
        // Any other value means that this phone can't share its audio (Android 10 and earlier). Video carries on.
        guard s.read(4)?.be32(0) == Scrcpy.codecRawAudio else { return }
        while let raw = s.read(12), let header = Scrcpy.header(raw) {
            switch header {
            case .session: continue
            case .config(let n): guard n >= 0, n < 1 << 20, s.read(n) != nil else { return }
            case .media(let pts, _, let n):
                guard n > 0, n < 4 << 20, let pcm = s.read(n) else { return }
                audioPlayer.enqueueRawPCM(pcm)
                recorder?.audio(pcm, ptsMicros: pts)
            }
        }
    }

    // MARK: Control

    private func readControl(_ s: LoopbackSocket) {
        while let type = s.read(1)?.first {
            switch type {
            case 0:
                guard let n = s.read(4)?.be32(0), n <= 1 << 18, let data = s.read(Int(n)) else { return }
                let text = String(decoding: data, as: UTF8.self)
                DispatchQueue.main.async { self.delegate?.session(self, didReceiveClipboard: text) }
            case 1: guard s.read(8) != nil else { return }
            case 2:
                guard let h = s.read(4) else { return }
                guard s.read(Int(h[h.startIndex + 2]) << 8 | Int(h[h.startIndex + 3])) != nil else { return }
            default: return
            }
        }
    }

    private func send(_ message: Data) {
        lock.lock()
        let c = control
        lock.unlock()
        guard let socket = c else { return }
        writer.async { socket.write(message) }
    }

    static let finger = UInt64(bitPattern: -2)
    static let secondFinger = UInt64(bitPattern: -3)

    func touch(_ action: Scrcpy.TouchAction, at p: (x: Int, y: Int), pointer: UInt64 = ScrcpySession.finger) {
        let s = videoSize
        send(Scrcpy.touch(action, pointer: pointer, x: p.x, y: p.y, width: s.width, height: s.height))
    }

    func scroll(at p: (x: Int, y: Int), h: Double, v: Double) {
        let s = videoSize
        send(Scrcpy.scroll(x: p.x, y: p.y, width: s.width, height: s.height, h: h, v: v))
    }

    func press(_ code: UInt32, meta: UInt32 = 0) {
        send(Scrcpy.key(code, down: true, meta: meta) + Scrcpy.key(code, down: false, meta: meta))
    }

    func key(_ code: UInt32, down: Bool, repeatCount: UInt32 = 0, meta: UInt32 = 0) {
        send(Scrcpy.key(code, down: down, repeatCount: repeatCount, meta: meta))
    }

    func type(_ text: String) { send(Scrcpy.text(text)) }

    func setClipboard(_ text: String, paste: Bool) {
        clipboardSequence += 1
        send(Scrcpy.setClipboard(text, sequence: clipboardSequence, paste: paste))
    }

    func backOrScreenOn() { send(Scrcpy.backOrScreenOn(down: true) + Scrcpy.backOrScreenOn(down: false)) }
    func expandNotifications() { send(Scrcpy.expandNotifications) }
    func expandQuickSettings() { send(Scrcpy.expandQuickSettings) }
    func setDisplayPower(_ on: Bool) { send(Scrcpy.setDisplayPower(on)) }
    func rotate() { send(Scrcpy.rotate) }
    func resetVideo() { send(Scrcpy.resetVideo) }
    func resizeDisplay(width: Int, height: Int) { send(Scrcpy.resizeDisplay(width: width, height: height)) }
}
