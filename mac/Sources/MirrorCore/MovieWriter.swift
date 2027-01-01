import Foundation

/// Writes H.264 video and 16-bit PCM sound into a QuickTime movie without re-encoding either.
///
/// Packets go straight to disk as they arrive. Only the sample tables stay in memory (about 20 bytes a frame), and
/// they're written at the end, when the movie's length is known.
public final class MovieWriter {
    public static let sampleRate = 48_000
    private static let bytesPerFrame = 4
    private static let videoScale = 90_000

    public let url: URL
    public let width: Int, height: Int
    private let sps: Data, pps: Data
    private let file: FileHandle
    private var offset: UInt64

    private var origin: UInt64?
    private var videoTimes: [UInt64] = []
    private var videoSizes: [UInt32] = []
    private var videoOffsets: [UInt64] = []
    private var keyFrames: [UInt32] = []

    private var soundOffsets: [UInt64] = []
    private var soundFrames: [UInt32] = []
    private var totalSound = 0
    private var silence: UInt64?

    private let mdatStart: UInt64

    public init(url: URL, width: Int, height: Int, sps: Data, pps: Data) throws {
        guard sps.count >= 4, !pps.isEmpty else { throw CocoaError(.fileWriteUnknown) }
        self.url = url
        self.width = width
        self.height = height
        self.sps = sps
        self.pps = pps
        let ftyp = Self.box("ftyp") { $0.append(contentsOf: Array("qt  ".utf8)); $0.putBE(UInt32(0x200)); $0.append(contentsOf: Array("qt  ".utf8)) }
        guard FileManager.default.createFile(atPath: url.path, contents: ftyp) else { throw CocoaError(.fileWriteNoPermission) }
        file = try FileHandle(forWritingTo: url)
        try file.seekToEnd()
        mdatStart = UInt64(ftyp.count)
        // A size of 1 means that the real, 64-bit size follows. It's filled in at the end.
        var mdat = Data()
        mdat.putBE(UInt32(1))
        mdat.append(contentsOf: Array("mdat".utf8))
        mdat.putBE(UInt64(16))
        try file.write(contentsOf: mdat)
        offset = mdatStart + 16
    }

    public var hasVideo: Bool { !videoSizes.isEmpty }

    /// - Parameter avcc: one frame, each NAL unit preceded by its 4-byte length.
    public func appendVideo(_ avcc: Data, ptsMicros: UInt64, keyFrame: Bool) throws {
        // Nothing can be decoded before the first key frame.
        if videoSizes.isEmpty && !keyFrame { return }
        if origin == nil { origin = ptsMicros }
        let time = ptsMicros - min(ptsMicros, origin!)
        // Time must move forwards, or players drop the frame.
        videoTimes.append(max(time, (videoTimes.last ?? 0) + (videoTimes.isEmpty ? 0 : 1)))
        videoSizes.append(UInt32(avcc.count))
        videoOffsets.append(offset)
        if keyFrame { keyFrames.append(UInt32(videoSizes.count)) }
        try write(avcc)
    }

    /// - Parameter pcm: 48 kHz, stereo, signed 16-bit, little-endian.
    public func appendAudio(_ pcm: Data, ptsMicros: UInt64) throws {
        guard let origin = origin, ptsMicros >= origin else { return } // sound from before the first picture
        let frames = pcm.count / Self.bytesPerFrame
        guard frames > 0 else { return }
        // Packets have small timing jitter, which is ignored. A real gap is filled so that sound stays in step.
        let expected = Int((ptsMicros - origin) * UInt64(Self.sampleRate) / 1_000_000)
        if expected - totalSound > Self.sampleRate / 20 { try appendSilence(expected - totalSound) }
        addSound(offset, frames)
        try write(pcm.prefix(frames * Self.bytesPerFrame))
    }

    /// One second of silence is stored once, and every gap points to it.
    private func appendSilence(_ frames: Int) throws {
        if silence == nil {
            silence = offset
            try write(Data(count: Self.sampleRate * Self.bytesPerFrame))
        }
        var left = frames
        while left > 0 {
            let n = min(left, Self.sampleRate)
            addSound(silence!, n)
            left -= n
        }
    }

    private func addSound(_ at: UInt64, _ frames: Int) {
        soundOffsets.append(at)
        soundFrames.append(UInt32(frames))
        totalSound += frames
    }

    private func write(_ d: Data) throws {
        try file.write(contentsOf: d)
        offset += UInt64(d.count)
    }

    /// - Parameter tailMicros: how long the last frame stayed on screen. A phone sends no frames while nothing moves.
    /// - Returns: false, leaving no file behind, when nothing was recorded.
    @discardableResult
    public func finish(tailMicros: UInt64 = 33_333) throws -> Bool {
        guard hasVideo else {
            try file.close()
            try FileManager.default.removeItem(at: url)
            return false
        }
        let end = videoTimes.last! + max(1_000, tailMicros)
        let length = max(end, UInt64(totalSound) * 1_000_000 / UInt64(Self.sampleRate))
        try file.write(contentsOf: moov(videoMicros: end, movieMicros: length))
        try file.seek(toOffset: mdatStart + 8)
        var size = Data()
        size.putBE(offset - mdatStart)
        try file.write(contentsOf: size)
        try file.close()
        return true
    }

    // MARK: Boxes

    private static func box(_ type: String, _ body: (inout Data) -> Void) -> Data {
        var content = Data()
        body(&content)
        var d = Data()
        d.putBE(UInt32(content.count + 8))
        d.append(contentsOf: Array(type.utf8))
        return d + content
    }

    private static func zeros(_ n: Int) -> Data { Data(count: n) }

    private static func putMatrix(_ d: inout Data) {
        for v in [0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x4000_0000] as [UInt32] { d.putBE(v) }
    }

    private func moov(videoMicros: UInt64, movieMicros: UInt64) -> Data {
        Self.box("moov") { d in
            d += Self.box("mvhd") { h in
                h += Self.zeros(12)
                h.putBE(UInt32(1000))
                h.putBE(UInt32(clamping: movieMicros / 1000))
                h.putBE(UInt32(0x10000)) // normal speed
                h.putBE(UInt16(0x100)) // full volume
                h += Self.zeros(10)
                Self.putMatrix(&h)
                h += Self.zeros(24)
                h.putBE(UInt32(3)) // next track
            }
            d += videoTrack(videoMicros)
            if totalSound > 0 { d += soundTrack() }
        }
    }

    private func track(id: UInt32, millis: UInt64, scale: UInt32, duration: UInt64, kind: String, header: Data, tables: Data) -> Data {
        Self.box("trak") { d in
            d += Self.box("tkhd") { h in
                h.putBE(UInt32(3)) // enabled, in the movie
                h += Self.zeros(8)
                h.putBE(id)
                h += Self.zeros(4)
                h.putBE(UInt32(clamping: millis))
                h += Self.zeros(12)
                h.putBE(kind == "soun" ? UInt16(0x100) : UInt16(0))
                h += Self.zeros(2)
                Self.putMatrix(&h)
                h.putBE(kind == "vide" ? UInt32(width) << 16 : UInt32(0))
                h.putBE(kind == "vide" ? UInt32(height) << 16 : UInt32(0))
            }
            d += Self.box("mdia") { m in
                m += Self.box("mdhd") { h in
                    h.putBE(UInt32(1) << 24) // version 1 has a 64-bit duration, so long recordings fit
                    h += Self.zeros(16)
                    h.putBE(scale)
                    h.putBE(duration)
                    h.putBE(UInt16(0x55C4)) // no particular language
                    h += Self.zeros(2)
                }
                m += Self.box("hdlr") { h in
                    h += Self.zeros(4)
                    h.append(contentsOf: Array("mhlr\(kind)".utf8))
                    h += Self.zeros(13)
                }
                m += Self.box("minf") { i in
                    i += header
                    i += Self.box("hdlr") { h in
                        h += Self.zeros(4)
                        h.append(contentsOf: Array("dhlrurl ".utf8))
                        h += Self.zeros(13)
                    }
                    i += Self.box("dinf") { x in
                        x += Self.box("dref") { r in
                            r += Self.zeros(4)
                            r.putBE(UInt32(1))
                            r += Self.box("url ") { $0.putBE(UInt32(1)) } // the data is in this file
                        }
                    }
                    i += Self.box("stbl") { $0 += tables }
                }
            }
        }
    }

    private func videoTrack(_ micros: UInt64) -> Data {
        func scaled(_ t: UInt64) -> UInt64 { t * UInt64(Self.videoScale) / 1_000_000 }
        var tables = Self.box("stsd") { s in
            s += Self.zeros(4)
            s.putBE(UInt32(1))
            s += Self.box("avc1") { v in
                v += Self.zeros(6)
                v.putBE(UInt16(1))
                v += Self.zeros(16)
                v.putBE(UInt16(width))
                v.putBE(UInt16(height))
                v.putBE(UInt32(0x480000)) // 72 dpi
                v.putBE(UInt32(0x480000))
                v += Self.zeros(4)
                v.putBE(UInt16(1))
                v += Self.zeros(32)
                v.putBE(UInt16(24))
                v.putBE(UInt16(0xFFFF))
                v += Self.box("avcC") { c in
                    c.append(1)
                    c += sps.dropFirst().prefix(3) // profile, compatibility, level
                    c.append(contentsOf: [0xFF, 0xE1])
                    c.putBE(UInt16(sps.count))
                    c += sps
                    c.append(1)
                    c.putBE(UInt16(pps.count))
                    c += pps
                }
            }
        }
        // Scale the times rather than the durations, so that rounding never adds up.
        let ticks = (videoTimes + [micros]).map(scaled)
        tables += Self.runs("stts", zip(ticks.dropFirst(), ticks).map { UInt32(clamping: $0 - $1) })
        tables += Self.list("stss", keyFrames)
        tables += Self.box("stsc") { s in
            s += Self.zeros(4)
            for v in [1, 1, 1, 1] as [UInt32] { s.putBE(v) } // every chunk holds one frame
        }
        tables += Self.box("stsz") { s in
            s += Self.zeros(8)
            s.putBE(UInt32(videoSizes.count))
            videoSizes.forEach { s.putBE($0) }
        }
        tables += Self.offsets(videoOffsets)
        let header = Self.box("vmhd") { $0.putBE(UInt32(1)); $0 += Self.zeros(8) }
        return track(id: 1, millis: micros / 1000, scale: UInt32(Self.videoScale), duration: scaled(micros), kind: "vide", header: header, tables: tables)
    }

    private func soundTrack() -> Data {
        var tables = Self.box("stsd") { s in
            s += Self.zeros(4)
            s.putBE(UInt32(1))
            s += Self.box("sowt") { a in // little-endian PCM
                a += Self.zeros(6)
                a.putBE(UInt16(1))
                a += Self.zeros(8)
                a.putBE(UInt16(2))
                a.putBE(UInt16(16))
                a += Self.zeros(4)
                a.putBE(UInt32(Self.sampleRate) << 16)
            }
        }
        tables += Self.box("stts") { s in
            s += Self.zeros(4)
            for v in [1, UInt32(totalSound), 1] as [UInt32] { s.putBE(v) }
        }
        var chunks: [UInt32] = []
        for (i, n) in soundFrames.enumerated() where i == 0 || soundFrames[i - 1] != n { chunks += [UInt32(i + 1), n, 1] }
        tables += Self.box("stsc") { s in
            s += Self.zeros(4)
            s.putBE(UInt32(chunks.count / 3))
            chunks.forEach { s.putBE($0) }
        }
        tables += Self.box("stsz") { s in
            s += Self.zeros(4)
            s.putBE(UInt32(Self.bytesPerFrame))
            s.putBE(UInt32(totalSound))
        }
        tables += Self.offsets(soundOffsets)
        let header = Self.box("smhd") { $0 += Self.zeros(8) }
        return track(id: 2, millis: UInt64(totalSound) * 1000 / UInt64(Self.sampleRate), scale: UInt32(Self.sampleRate),
                     duration: UInt64(totalSound), kind: "soun", header: header, tables: tables)
    }

    private static func list(_ type: String, _ values: [UInt32]) -> Data {
        box(type) { s in
            s += zeros(4)
            s.putBE(UInt32(values.count))
            values.forEach { s.putBE($0) }
        }
    }

    private static func offsets(_ values: [UInt64]) -> Data {
        box("co64") { s in
            s += zeros(4)
            s.putBE(UInt32(values.count))
            values.forEach { s.putBE($0) }
        }
    }

    /// Run-length encodes equal neighbours, as `stts` expects.
    private static func runs(_ type: String, _ values: [UInt32]) -> Data {
        var pairs: [(count: UInt32, value: UInt32)] = []
        for v in values {
            if let last = pairs.last, last.value == v { pairs[pairs.count - 1].count += 1 } else { pairs.append((1, v)) }
        }
        return box(type) { s in
            s += zeros(4)
            s.putBE(UInt32(pairs.count))
            for p in pairs { s.putBE(p.count); s.putBE(p.value) }
        }
    }
}

/// Records a mirroring session. A movie has one picture size, so rotating the phone starts a new file.
public final class ScreenRecorder {
    private let queue = DispatchQueue(label: "mirror.recorder", qos: .userInitiated)
    private let nextURL: (Int) -> URL
    private var writer: MovieWriter?
    private var parameters = Data()
    private var lastFrame = Date()
    private var files: [URL] = []
    private var part = 0
    private var failure: Error?
    private var finished = false

    /// - Parameter nextURL: where to save each part, counting from 1.
    public init(nextURL: @escaping (Int) -> URL) { self.nextURL = nextURL }

    public func video(_ avcc: Data, sps: Data, pps: Data, width: Int, height: Int, ptsMicros: UInt64, keyFrame: Bool) {
        queue.async { [self] in
            guard !finished, failure == nil else { return }
            do {
                if sps + pps != parameters || writer == nil {
                    guard keyFrame else { return }
                    try closePart()
                    part += 1
                    writer = try MovieWriter(url: nextURL(part), width: width, height: height, sps: sps, pps: pps)
                    parameters = sps + pps
                }
                try writer?.appendVideo(avcc, ptsMicros: ptsMicros, keyFrame: keyFrame)
                lastFrame = Date()
            } catch { failure = error }
        }
    }

    public func audio(_ pcm: Data, ptsMicros: UInt64) {
        queue.async { [self] in
            guard !finished, failure == nil else { return }
            do { try writer?.appendAudio(pcm, ptsMicros: ptsMicros) } catch { failure = error }
        }
    }

    private func closePart() throws {
        guard let w = writer else { return }
        writer = nil
        if try w.finish(tailMicros: UInt64(max(0, Date().timeIntervalSince(lastFrame)) * 1_000_000)) { files.append(w.url) }
    }

    /// Waits until everything received so far is on disk, for when the app is about to quit.
    public func wait() { queue.sync {} }

    /// Completes on a background queue with the finished files, and an error if recording stopped early.
    public func finish(completion: @escaping ([URL], Error?) -> Void) {
        queue.async { [self] in
            guard !finished else { return }
            finished = true
            do { try closePart() } catch { failure = failure ?? error }
            completion(files, failure)
        }
    }
}
