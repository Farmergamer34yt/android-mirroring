import XCTest
@testable import MirrorCore

final class CodeDetectorTests: XCTestCase {
    func testFindsCodes() {
        let cases: [(String, String)] = [
            ("123456 is your verification code.", "123456"),
            ("G-482913 is your Google verification code.", "482913"),
            ("Your login code: 123-456. Don't share it.", "123456"),
            ("Use 4821 as your OTP for card ending 9931 at Shop", "4821"),
            ("Your one-time passcode is 55512345, valid for 10 minutes", "55512345"),
            ("您的验证码是 839201", "839201"),
            ("Code 7731\n@example.com #7731", "7731")
        ]
        for (text, code) in cases { XCTAssertEqual(CodeDetector.find(in: text), code, text) }
    }
    func testIgnoresOtherNumbers() {
        for text in ["Call me on 4155550100", "See you in 2027", "Your code is on its way", "Use code SAVE20 for $1500 off",
                     "Track it: https://x.co/code/123456", "Verification failed for +1 415 555 0100 ext", "Pay 1,234.56 with your PIN"] {
            XCTAssertNil(CodeDetector.find(in: text), text)
        }
    }
}

final class PhoneFilesTests: XCTestCase {
    func testPathsStayInSharedStorage() {
        XCTAssertEqual(PhoneFiles.checked("/sdcard//DCIM/"), "/sdcard/DCIM")
        for bad in ["/data/x", "/sdcard/../data", "sdcard/x", "/sdcardx", "/sdcard/a\nb"] { XCTAssertNil(PhoneFiles.checked(bad), bad) }
        XCTAssertNil(PhoneFiles.join("/sdcard", "../x"))
        XCTAssertEqual(PhoneFiles.parent("/sdcard/a/b"), "/sdcard/a")
        XCTAssertEqual(PhoneFiles.parent("/sdcard"), "/sdcard")
        for bad in ["/sdcard", "/sdcard/", "/sdcard/DCIM", "/sdcard/./DCIM", "/data/a/b"] { XCTAssertNil(PhoneFiles.deleteCommand(bad), bad) }
        XCTAssertEqual(PhoneFiles.deleteCommand("/sdcard/Download/it's"), "rm -rf -- '/sdcard/Download/it'\\''s'")
    }

    /// Runs the real commands in a real shell, on awkward names.
    func testListingAndFreeNamesInAShell() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("files-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Zoo folder"), withIntermediateDirectories: true)
        for name in ["photo 10.jpg", "photo 2.jpg", "it's | odd $HOME.txt", ".hidden", "noext"] {
            try Data("hello".utf8).write(to: dir.appendingPathComponent(name))
        }
        #if os(Linux) // macOS has a different stat; Android's matches Linux's
        let list = PhoneFiles.parse(ProcessRunner.run("/bin/sh", ["-c", PhoneFiles.listCommand(dir.path)]).out)
        XCTAssertEqual(list.map { $0.name }, ["Zoo folder", "it's | odd $HOME.txt", "noext", "photo 2.jpg", "photo 10.jpg"])
        XCTAssertTrue(list[0].isFolder)
        XCTAssertEqual(list[1].size, 5)
        XCTAssertLessThan(abs(list[1].modified.timeIntervalSinceNow), 60)
        #endif
        func free(_ name: String) -> String {
            String(ProcessRunner.run("/bin/sh", ["-c", PhoneFiles.freePathCommand(folder: dir.path, name: name)]).out.dropFirst(dir.path.count + 1))
        }
        XCTAssertEqual(free("new.txt"), "new.txt")
        XCTAssertEqual(free("photo 2.jpg"), "photo 2 2.jpg")
        XCTAssertEqual(free("it's | odd $HOME.txt"), "it's | odd $HOME 2.txt")
        XCTAssertEqual(free("noext"), "noext 2")
        XCTAssertEqual(free(".hidden"), ".hidden 2")
    }

    func testDetailsAndBatteryWatch() {
        let d = PhoneDetails("""
        android=16
        maker=google
        model=Pixel 9
        patch=2026-12-05
        MemTotal:       11760472 kB
        MemAvailable:    4200000 kB
          temperature: 312
        df=/dev/block/dm-50 115249236 60000000 55000000 53% /data
        """)
        XCTAssertEqual(d.model, "Google Pixel 9")
        XCTAssertEqual(d.android, "16")
        XCTAssertEqual(d.batteryCelsius, 31.2)
        XCTAssertEqual(d.memoryTotal, 11760472 * 1024)
        XCTAssertEqual(d.storageUsed, 60000000 * 1024)

        var w = BatteryWatch()
        let levels = [(50, false), (20, false), (19, false), (10, false), (9, false), (12, true), (18, false)]
        XCTAssertEqual(levels.map { w.warning(for: BatteryState(percent: $0.0, charging: $0.1)) }, [nil, 20, nil, 10, nil, nil, 18])
    }
}

final class MovieWriterTests: XCTestCase {
    /// ffmpeg decodes every frame of the finished movies. Without it, the test is skipped.
    private var tools: (ffmpeg: String, ffprobe: String)? {
        ["/usr/bin", "/usr/local/bin", "/opt/homebrew/bin"].first { FileManager.default.isExecutableFile(atPath: $0 + "/ffmpeg") }
            .map { ($0 + "/ffmpeg", $0 + "/ffprobe") }
    }

    private func avcc(_ unit: Data) -> Data { var d = Data(); d.putBE(UInt32(unit.count)); return d + unit }

    func testAMovieThatRealPlayersAccept() throws {
        guard let t = tools else { throw XCTSkip("ffmpeg isn't installed") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("movie-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // Two sizes, as when the phone is rotated. One slice a frame, so each slice is a frame.
        let recorder = ScreenRecorder { dir.appendingPathComponent("part\($0).mov") }
        for (n, size) in ["128x256", "256x128"].enumerated() {
            let raw = dir.appendingPathComponent("\(n).h264")
            let made = ProcessRunner.run(t.ffmpeg, ["-v", "error", "-f", "lavfi", "-i", "testsrc=s=\(size):r=30:d=2", "-c:v", "libx264",
                                                    "-x264-params", "slices=1:bframes=0:keyint=20:scenecut=0", "-threads", "1", "-pix_fmt", "yuv420p", raw.path])
            guard made.ok else { throw XCTSkip("this ffmpeg can't encode H.264") }
            var sps = Data(), pps = Data(), frame: UInt64 = 0
            let base = 5_000_000 + UInt64(n) * 10_000_000
            for unit in Scrcpy.nalUnits(try Data(contentsOf: raw)) {
                switch unit[unit.startIndex] & 0x1F {
                case 7: sps = unit
                case 8: pps = unit
                case 1, 5:
                    let wh = size.split(separator: "x").map { Int($0)! }
                    recorder.video(avcc(unit), sps: sps, pps: pps, width: wh[0], height: wh[1],
                                   ptsMicros: base + frame * 1_000_000 / 30, keyFrame: unit[unit.startIndex] & 0x1F == 5)
                    frame += 1
                default: break
                }
            }
            XCTAssertEqual(frame, 60)
            // Half a second of sound, a one-second gap, then half a second more.
            let tone = Data((0..<1920).map { UInt8($0 % 251) }) // 480 frames, 10 ms
            for i in 0..<100 { recorder.audio(tone, ptsMicros: base + UInt64(i * 10_000 + (i >= 50 ? 1_000_000 : 0))) }
        }
        let done = expectation(description: "finished")
        var files: [URL] = []
        recorder.finish { files = $0; XCTAssertNil($1); done.fulfill() }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(files.map { $0.lastPathComponent }, ["part1.mov", "part2.mov"])

        for (file, expected) in zip(files, ["h264,128,256", "h264,256,128"]) {
            let decoded = ProcessRunner.run(t.ffmpeg, ["-v", "warning", "-i", file.path, "-f", "null", "-"])
            XCTAssertEqual(decoded.err.components(separatedBy: "\n").filter { !$0.isEmpty && !$0.contains("Guessed Channel Layout") }, [])
            let video = ProcessRunner.run(t.ffprobe, ["-v", "error", "-count_frames", "-select_streams", "v", "-show_entries",
                                                      "stream=codec_name,width,height,nb_read_frames", "-of", "csv=p=0", file.path]).out
            XCTAssertEqual(video.trimmingCharacters(in: .whitespacesAndNewlines), expected + ",60")
            let sound = ProcessRunner.run(t.ffprobe, ["-v", "error", "-select_streams", "a", "-show_entries",
                                                      "stream=codec_name,sample_rate,channels,duration", "-of", "csv=p=0", file.path]).out
            XCTAssertEqual(sound.trimmingCharacters(in: .whitespacesAndNewlines), "pcm_s16le,48000,2,2.000000")
        }
    }

    func testNothingRecordedLeavesNoFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        let w = try MovieWriter(url: url, width: 100, height: 200, sps: Data([0x67, 66, 0, 30]), pps: Data([0x68, 1]))
        try w.appendVideo(Data([0, 0, 0, 1, 0x41]), ptsMicros: 1, keyFrame: false)
        XCTAssertFalse(try w.finish())
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
