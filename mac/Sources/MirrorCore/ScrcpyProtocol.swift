import Foundation

/// Wire format of scrcpy-server. The format changes between releases and the server refuses a client whose
/// version differs, so the app ships the exact server this file was written against.
public enum Scrcpy {
    public static let version = "5.2"
    public static let serverSHA256 = "24c077cb675b72adfa759e9d46a561585201a999fba172e196de85c71aae7e56"
    public static let clipboardMaxBytes = (1 << 18) - 14
    public static let textMaxBytes = 300

    public static func serverArguments(
        scid: UInt32, audio: Bool, maxSize: Int, bitRate: Int, maxFPS: Int,
        turnScreenOffOnClose: Bool, newDisplay: NewDisplay?
    ) -> [String] {
        var args = [
            "scid=\(String(format: "%08x", scid))",
            "log_level=info",
            "tunnel_forward=true",
            "video_codec=h264",
            "max_size=\(maxSize)",
            "video_bit_rate=\(bitRate)",
            "max_fps=\(maxFPS)",
            "audio=\(audio)",
            "control=true",
            "send_device_meta=false",
            "send_stream_meta=true",
            "send_frame_meta=true",
            "send_dummy_byte=true",
            "clipboard_autosync=true",
            "cleanup=true"
        ]
        if audio { args.append("audio_codec=raw") }
        if let d = newDisplay {
            args += ["new_display=\(d.width)x\(d.height)/\(d.dpi)", "flex_display=true",
                     "vd_destroy_content=true", "vd_system_decorations=false",
                     "display_ime_policy=local", "power_on=false"]
        } else {
            // keep_active stops the phone from locking itself while it's being used from the Mac.
            args += ["stay_awake=true", "keep_active=true", "power_on=true", "power_off_on_close=\(turnScreenOffOnClose)"]
        }
        return args
    }

    public struct NewDisplay: Equatable {
        public let width: Int, height: Int, dpi: Int
        public init(width: Int, height: Int, dpi: Int) {
            self.width = width; self.height = height; self.dpi = dpi
        }
    }

    // MARK: Phone to Mac

    public static let codecH264: UInt32 = 0x68323634
    public static let codecRawAudio: UInt32 = 0x00726177

    public enum Header: Equatable {
        /// Sent at the start of the stream and whenever the video size changes.
        case session(width: Int, height: Int)
        case config(size: Int)
        case media(ptsMicros: UInt64, keyFrame: Bool, size: Int)
    }

    public static func header(_ d: Data) -> Header? {
        guard d.count == 12 else { return nil }
        let flags = d.be64(0)
        if flags & (1 << 63) != 0 {
            return .session(width: Int(d.be32(4)), height: Int(d.be32(8)))
        }
        let size = Int(d.be32(8))
        if flags & (1 << 62) != 0 { return .config(size: size) }
        return .media(ptsMicros: flags & ((1 << 61) - 1), keyFrame: flags & (1 << 61) != 0, size: size)
    }

    /// Splits an Annex B H.264 packet into its NAL units, without start codes.
    public static func nalUnits(_ data: Data) -> [Data] {
        var units: [Data] = []
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            let n = b.count
            var start = -1
            var i = 0
            while i + 2 < n {
                if b[i + 2] > 1 { i += 3; continue }
                guard b[i] == 0, b[i + 1] == 0, b[i + 2] == 1 else { i += 1; continue }
                if start >= 0 {
                    let end = b[i - 1] == 0 ? i - 1 : i
                    if end > start { units.append(Data(b[start..<end])) }
                }
                i += 3
                start = i
            }
            if start >= 0, start < n { units.append(Data(b[start..<n])) }
        }
        return units
    }

    // MARK: Mac to phone

    public enum TouchAction: UInt8 { case down = 0, up = 1, move = 2 }

    public static func touch(_ action: TouchAction, pointer: UInt64, x: Int, y: Int, width: Int, height: Int) -> Data {
        var m = Data([2, action.rawValue])
        m.putBE(pointer)
        m.putPosition(x, y, width, height)
        m.putBE(action == .up ? UInt16(0) : UInt16(0xFFFF))
        m.putBE(UInt32(0)) // action button: mouse only
        m.putBE(UInt32(0)) // buttons: mouse only
        return m
    }

    /// - Parameters h, v: wheel notches. The wire value covers ±16, so ±1 notch must be scaled down.
    public static func scroll(x: Int, y: Int, width: Int, height: Int, h: Double, v: Double) -> Data {
        func fixed(_ notches: Double) -> Int16 {
            let n = max(-1, min(1, notches / 16))
            return Int16(max(-32768, min(32767, (n * 32768).rounded())))
        }
        var m = Data([3])
        m.putPosition(x, y, width, height)
        m.putBE(fixed(h))
        m.putBE(fixed(v))
        m.putBE(UInt32(0))
        return m
    }

    public static func key(_ code: UInt32, down: Bool, repeatCount: UInt32 = 0, meta: UInt32 = 0) -> Data {
        var m = Data([0, down ? 0 : 1])
        m.putBE(code)
        m.putBE(repeatCount)
        m.putBE(meta)
        return m
    }

    public static func text(_ s: String) -> Data { Data([1]) + string32(truncate(s, textMaxBytes)) }

    public static func setClipboard(_ s: String, sequence: UInt64, paste: Bool) -> Data {
        var m = Data([9])
        m.putBE(sequence)
        m.append(paste ? 1 : 0)
        return m + string32(truncate(s, clipboardMaxBytes))
    }

    public static func backOrScreenOn(down: Bool) -> Data { Data([4, down ? 0 : 1]) }
    public static let expandNotifications = Data([5])
    public static let expandQuickSettings = Data([6])
    public static func setDisplayPower(_ on: Bool) -> Data { Data([10, on ? 1 : 0]) }
    public static let rotate = Data([11])
    public static let resetVideo = Data([17])

    public static func startApp(_ package: String) -> Data {
        let name = Data(package.utf8.prefix(255))
        return Data([16, UInt8(name.count)]) + name
    }

    public static func resizeDisplay(width: Int, height: Int) -> Data {
        var m = Data([21])
        m.putBE(UInt16(clamping: width))
        m.putBE(UInt16(clamping: height))
        return m
    }

    public static func scanFile(_ path: String) -> Data { Data([22]) + string32(Data(path.utf8)) }

    private static func string32(_ d: Data) -> Data {
        var m = Data()
        m.putBE(UInt32(d.count))
        return m + d
    }

    /// Cuts at a character boundary, never inside a multi-byte character.
    static func truncate(_ s: String, _ maxBytes: Int) -> Data {
        let utf8 = Data(s.utf8)
        guard utf8.count > maxBytes else { return utf8 }
        var end = maxBytes
        while end > 0, utf8[end] & 0xC0 == 0x80 { end -= 1 }
        return utf8.prefix(end)
    }
}

public extension Data {
    func be32(_ offset: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 << 8 | UInt32(self[startIndex + offset + $1]) }
    }
    func be64(_ offset: Int) -> UInt64 { UInt64(be32(offset)) << 32 | UInt64(be32(offset + 4)) }

    mutating func putBE<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
    mutating func putPosition(_ x: Int, _ y: Int, _ width: Int, _ height: Int) {
        putBE(Int32(clamping: x))
        putBE(Int32(clamping: y))
        putBE(UInt16(clamping: width))
        putBE(UInt16(clamping: height))
    }
}

/// Maps points in the view to video pixels, allowing for letterboxing.
public struct Viewport: Equatable {
    public let viewWidth: Double, viewHeight: Double, videoWidth: Int, videoHeight: Int
    public init(viewWidth: Double, viewHeight: Double, videoWidth: Int, videoHeight: Int) {
        self.viewWidth = viewWidth; self.viewHeight = viewHeight
        self.videoWidth = videoWidth; self.videoHeight = videoHeight
    }
    /// The origin is the top-left corner. Points outside the picture snap to its edge.
    public func videoPoint(x: Double, y: Double) -> (x: Int, y: Int)? {
        guard viewWidth > 1, viewHeight > 1, videoWidth > 0, videoHeight > 0, x.isFinite, y.isFinite else { return nil }
        let scale = min(viewWidth / Double(videoWidth), viewHeight / Double(videoHeight))
        let px = (x - (viewWidth - Double(videoWidth) * scale) / 2) / scale
        let py = (y - (viewHeight - Double(videoHeight) * scale) / 2) / scale
        return (Int(max(0, min(Double(videoWidth - 1), px))), Int(max(0, min(Double(videoHeight - 1), py))))
    }
}
