import XCTest
@testable import MirrorCore

final class ProcessRunnerTests: XCTestCase {
    func testLargeOutputDoesNotDeadlock() {
        let r = ProcessRunner.run("/bin/sh", ["-c", "i=0; while [ $i -lt 20000 ]; do echo 'a line of output from the phone'; i=$((i+1)); done"], timeout: 20)
        XCTAssertEqual(r.code, 0)
        XCTAssertEqual(r.stdout.count, 20000 * 32)
    }
    func testTimeoutAndMissingBinary() {
        let start = Date()
        XCTAssertEqual(ProcessRunner.run("/bin/sh", ["-c", "sleep 9"], timeout: 0.4).code, CommandResult.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        XCTAssertEqual(ProcessRunner.run("/nope", []).code, CommandResult.launchFailed)
    }
    #if os(macOS) // On Linux, Foundation waits for descendants too.
    func testDaemonHoldingPipesDoesNotBlock() {
        let start = Date()
        let r = ProcessRunner.run("/bin/sh", ["-c", "sleep 8 & echo started"], timeout: 5)
        XCTAssertEqual(r.out, "started\n")
        XCTAssertLessThan(Date().timeIntervalSince(start), 4)
    }
    #endif
    func testShellQuoteSurvivesAShell() {
        let text = "it's $HOME `echo INJECTED`; echo INJECTED \"x\"\n& ünïcode"
        XCTAssertEqual(ProcessRunner.run("/bin/sh", ["-c", "printf %s " + shellQuote(text)]).out, text)
    }
}

final class ParsingTests: XCTestCase {
    func testDevices() {
        let r = DeviceParsing.devices("""
        * daemon started successfully
        List of devices attached
        2A111FDH200ABC         device usb:1-1 product:x model:Pixel_9_Pro device:caiman transport_id:1
        192.168.1.20:5555      device product:x model:Pixel_9_Pro device:caiman transport_id:2
        adb-2A111-xyz._adb-tls-connect._tcp device model:Pixel_8 transport_id:4
        ZZZ                    unauthorized usb:1-2 transport_id:3
        QQQ                    offline
        """)
        XCTAssertEqual(r.ready.map(\.model), ["Pixel 9 Pro", "Pixel 9 Pro", "Pixel 8"])
        XCTAssertEqual(r.ready.map(\.isWireless), [false, true, true])
        XCTAssertEqual(r.unauthorizedCount, 1)
    }
    func testSamePhone() {
        let usb = AndroidDevice(serial: "A", model: "m", isWireless: false, hardwareID: "H")
        XCTAssertTrue(usb.isSamePhone(as: AndroidDevice(serial: "1.2.3.4:5", model: "m", isWireless: true, hardwareID: "H")))
        XCTAssertFalse(usb.isSamePhone(as: AndroidDevice(serial: "B", model: "m", isWireless: false)))
    }
    func testParcelResults() {
        XCTAssertTrue(DeviceParsing.parcelSucceeded("Result: Parcel(00000000    '....')"))
        // The old check accepted this failure because of the offset label.
        XCTAssertFalse(DeviceParsing.parcelSucceeded("Result: Parcel(\n  0x00000000: ffffffff 0000001e 00650053 00750063 '........S.e.c.u.'\n"))
        XCTAssertFalse(DeviceParsing.parcelSucceeded("cmd: Can't find service: isms"))
    }
    func testBatteryAndAddress() {
        XCTAssertEqual(DeviceParsing.battery("  AC powered: false\n  status: 2\n  level: 81\n"), BatteryState(percent: 81, charging: true))
        XCTAssertEqual(DeviceParsing.lanAddress("10.0.0.0/24 dev tun0 src 10.0.0.2\n192.168.1.0/24 dev wlan0 proto kernel src 192.168.1.20\n"), "192.168.1.20")
    }
    func testContentRowsKeepCommasAndLineBreaks() {
        let out = "Row: 0 _id=5, address=+14155550100, read=0, body=Hi, address=fake\nsecond line, read=9\nRow: 1 _id=6, address=NULL, read=1, body=\nRow: soon\n"
        let rows = ContentRows.parse(out, columns: ["_id", "address", "read", "body"])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0]["address"], "+14155550100")
        XCTAssertEqual(rows[0]["body"], "Hi, address=fake\nsecond line, read=9")
        XCTAssertNil(rows[1]["address"])
        XCTAssertEqual(rows[1]["body"], "\nRow: soon")
        XCTAssertTrue(ContentRows.parse("No result found.\n", columns: ["_id"]).isEmpty)
    }
    func testPhoneNumbers() {
        XCTAssertEqual(PhoneNumbers.key("+1 (415) 555-0100"), PhoneNumbers.key("4155550100"))
        XCTAssertEqual(PhoneNumbers.key("22395"), "22395")
        XCTAssertEqual(PhoneNumbers.key("VERIZON2"), "verizon2")
        XCTAssertEqual(PhoneNumbers.format("+14155550100"), "+1 (415) 555-0100")
        XCTAssertEqual(PhoneNumbers.format("+447700900123"), "+447700900123")
    }
    func testNotificationDump() {
        let dump = """
        Current Notification Manager state:
          Notification List:
            NotificationRecord(0x0a: pkg=com.whatsapp user=UserHandle{0} id=1 tag=a tag importance=4 key=0|com.whatsapp|1|a tag|10200: Notification(channel=x))
              flags=0x10
              category=msg
              mCreationTimeMs=1790000000000
              mUpdateTimeMs=1790000060000
              extras={
                android.title=String (Ana)
                android.text=String (First line
        second (line))
              }
            NotificationRecord(0x0b: pkg=com.android.systemui key=0|com.android.systemui|1|null|1: Notification(x))
              android.title=String (USB debugging)
            NotificationRecord(0x0c: pkg=com.music key=0|com.music|1|null|2: Notification(x))
              flags=0x62
              android.title=String (Playing)
            NotificationRecord(0x0d: pkg=com.bank key=0|com.bank|1|null|3: Notification(x))
              flags=0x10
              android.title=String [length=14]
              android.text=String (Paid)
          mArchive=Archive
            NotificationRecord(0x0e: pkg=com.old key=9: Notification(x))
              android.title=String (Old)
        """
        let items = NotificationDump.parse(dump)
        XCTAssertEqual(items.map(\.package), ["com.whatsapp", "com.bank"])
        XCTAssertEqual(items[0].key, "0|com.whatsapp|1|a tag|10200")
        XCTAssertEqual(items[0].body, "First line\nsecond (line)")
        XCTAssertEqual(items[0].postTime, Date(timeIntervalSince1970: 1_790_000_060))
        XCTAssertEqual(items[1].title, "")
        XCTAssertNil(items[1].postTime)
        // Parsing twice must give equal results, or every poll would show the same banner again.
        XCTAssertEqual(items, NotificationDump.parse(dump))
    }
    func testSharedFileChecks() {
        let folder = "/sdcard/Android/data/app.mirroring.connector/files/outbox/"
        XCTAssertTrue(SharedFile.isAllowed(remotePath: folder + "id/photo.jpg"))
        XCTAssertFalse(SharedFile.isAllowed(remotePath: folder + "../../x"))
        XCTAssertFalse(SharedFile.isAllowed(remotePath: "/data/local/tmp/x"))
        XCTAssertEqual(SharedFile.safeName("../../.ssh/authorized_keys"), "authorized_keys")
        XCTAssertEqual(SharedFile.safeName(".zshrc"), "zshrc")
        XCTAssertEqual(SharedFile.safeName(".."), "Shared file")
    }
}

final class ScrcpyTests: XCTestCase {
    func testHeaders() {
        var d = Data(); d.putBE(UInt32(0x8000_0000)); d.putBE(UInt32(1080)); d.putBE(UInt32(2400))
        XCTAssertEqual(Scrcpy.header(d), .session(width: 1080, height: 2400))
        d = Data(); d.putBE(UInt64(1) << 62); d.putBE(UInt32(30))
        XCTAssertEqual(Scrcpy.header(d), .config(size: 30))
        d = Data(); d.putBE((UInt64(1) << 61) | 123_456); d.putBE(UInt32(999))
        XCTAssertEqual(Scrcpy.header(d), .media(ptsMicros: 123_456, keyFrame: true, size: 999))
        XCTAssertNil(Scrcpy.header(Data([1])))
    }
    func testNALUnits() {
        let d = Data([0, 0, 0, 1, 0x67, 1, 0, 2, 0, 0, 0, 1, 0x68, 9, 0, 0, 1, 0x65, 7, 0, 0, 3, 1])
        XCTAssertEqual(Scrcpy.nalUnits(d), [Data([0x67, 1, 0, 2]), Data([0x68, 9]), Data([0x65, 7, 0, 0, 3, 1])])
        XCTAssertEqual(Scrcpy.nalUnits(Data([1, 2, 3])), [])
        XCTAssertEqual(Scrcpy.nalUnits(Data()), [])
    }
    func testTextIsCutBetweenCharacters() {
        let cut = Scrcpy.truncate(String(repeating: "é", count: 200), 301)
        XCTAssertEqual(cut.count, 300)
        XCTAssertNotNil(String(data: cut, encoding: .utf8))
    }
    func testViewport() {
        let v = Viewport(viewWidth: 500, viewHeight: 1000, videoWidth: 1000, videoHeight: 1000)
        XCTAssertEqual(v.videoPoint(x: 250, y: 500)?.x, 500)
        XCTAssertEqual(v.videoPoint(x: 0, y: 0)?.y, 0)
        XCTAssertEqual(v.videoPoint(x: 500, y: 1000)?.x, 999)
        XCTAssertNil(Viewport(viewWidth: 0, viewHeight: 0, videoWidth: 1, videoHeight: 1).videoPoint(x: 1, y: 1))
    }

    func testServerArgumentsAreSafeForAShell() {
        for display in [nil, Scrcpy.NewDisplay(width: 800, height: 1600, dpi: 320)] {
            let args = Scrcpy.serverArguments(scid: 0xAB, audio: true, maxSize: 1920, bitRate: 1, maxFPS: 60, turnScreenOffOnClose: true, newDisplay: display)
            XCTAssertTrue(args.contains("scid=000000ab"))
            XCTAssertEqual(args.contains("new_display=800x1600/320"), display != nil)
            for a in args { XCTAssertNotNil(a.range(of: "^[a-z_0-9]+=[a-z0-9/]+$", options: .regularExpression), a) }
        }
    }

    /// Writes every control message to a file, for a decoder built from scrcpy's own source to read back.
    func testWriteControlMessages() throws {
        guard let path = ProcessInfo.processInfo.environment["CONTROL_DUMP"] else { throw XCTSkip("CONTROL_DUMP isn't set") }
        let all: [Data] = [
            Scrcpy.touch(.down, pointer: UInt64(bitPattern: -2), x: 100, y: 200, width: 1080, height: 2400),
            Scrcpy.touch(.up, pointer: UInt64(bitPattern: -3), x: 5, y: 6, width: 1080, height: 2400),
            Scrcpy.scroll(x: 1, y: 2, width: 1080, height: 2400, h: 0, v: -1),
            Scrcpy.key(3, down: true, repeatCount: 2, meta: 0x1000),
            Scrcpy.text("héllo"),
            Scrcpy.setClipboard("clip ✓", sequence: 7, paste: true),
            Scrcpy.backOrScreenOn(down: false),
            Scrcpy.expandNotifications, Scrcpy.expandQuickSettings,
            Scrcpy.setDisplayPower(false), Scrcpy.rotate, Scrcpy.resetVideo,
            Scrcpy.startApp("com.whatsapp"), Scrcpy.resizeDisplay(width: 900, height: 1600),
            Scrcpy.scanFile("/sdcard/Download/a b.jpg")
        ]
        try all.reduce(Data(), +).write(to: URL(fileURLWithPath: path))
    }
}

/// Runs only when CONNECTOR_PORT points at the Kotlin test harness, so both real implementations are tested together.
final class ConnectorInteropTests: XCTestCase {
    func testAgainstKotlin() throws {
        guard let port = ProcessInfo.processInfo.environment["CONNECTOR_PORT"].flatMap(UInt16.init) else {
            throw XCTSkip("CONNECTOR_PORT isn't set")
        }
        let c = try XCTUnwrap(ConnectorClient(port: port))
        var ticks: [Int] = []
        let allTicks = expectation(description: "events")
        let closed = expectation(description: "closed")
        c.onEvent = { name, data in
            if name == "tick" { ticks.append(data.int("i")); if ticks.count == 1500 { allTicks.fulfill() } }
        }
        c.onClose = { closed.fulfill() }
        c.start()
        let text = "Multi\nline \"quoted\" 👩‍👩‍👧 \u{2028} \\ end"
        XCTAssertEqual(try c.call("echo", ["text": text]).get().string("text"), text)
        XCTAssertEqual(try c.call("big", ["n": 2_000_000]).get().string("blob").utf8.count, 6_000_000)
        for (cmd, expected) in [("fail", "no such thing"), ("denied", "Permission needed on the phone"), ("zzz", "Unknown command: zzz")] {
            guard case .failure(let e) = c.call(cmd) else { return XCTFail(cmd) }
            XCTAssertEqual(e, .remote(expected))
        }
        // A slow command must not hold up a later one.
        let slow = expectation(description: "slow")
        let start = Date()
        c.request("slow") { _ in slow.fulfill() }
        _ = c.call("echo", ["text": "x"])
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        guard case .failure(.timedOut) = c.call("slow", timeout: 0.1) else { return XCTFail("timeout") }
        _ = c.call("events", ["n": 1500])
        wait(for: [slow, allTicks], timeout: 10)
        XCTAssertEqual(ticks, Array(0..<1500))
        _ = c.call("bye", timeout: 3)
        wait(for: [closed], timeout: 5)
        guard case .failure(.disconnected) = c.call("echo", ["text": "x"]) else { return XCTFail("after close") }
    }
}
