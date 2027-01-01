import AVFoundation
import Cocoa
import CoreMedia
import MirrorCore

protocol MirrorScreenDelegate: AnyObject {
    func mirrorScreenDidDropFiles(_ urls: [URL])
    func mirrorScreenDidPaste()
}

/// Shows the phone's screen, and turns the mouse, trackpad and keyboard into touches and typing.
final class MirrorScreenView: NSView, NSTextInputClient {
    weak var session: ScrcpySession?
    /// Shows the phone without letting clicks or typing reach it.
    var isWatchOnly = false
    private var input: ScrcpySession? { isWatchOnly ? nil : session }
    weak var interactionDelegate: MirrorScreenDelegate?

    private let displayLayer = AVSampleBufferDisplayLayer()
    private let dropBorder = CAShapeLayer()
    private var pressing = false
    private var swipe: NSPoint?
    private var swipeAllowed = false
    private var pinchCenter: NSPoint?
    private var pinchDistance: CGFloat = 0
    private var heldKeys: [UInt16: UInt32] = [:]
    private var composing = NSMutableAttributedString(string: "")

    var cornerRadius: CGFloat = 36 {
        didSet { layer?.cornerRadius = cornerRadius }
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.cornerRadius = cornerRadius
        layer?.masksToBounds = true
        displayLayer.videoGravity = .resizeAspect
        layer?.addSublayer(displayLayer)
        dropBorder.fillColor = NSColor.systemBlue.withAlphaComponent(0.14).cgColor
        dropBorder.strokeColor = NSColor.systemBlue.cgColor
        dropBorder.lineWidth = 4
        dropBorder.isHidden = true
        layer?.addSublayer(dropBorder)
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Phone screen")
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = bounds
        dropBorder.path = CGPath(roundedRect: bounds.insetBy(dx: 3, dy: 3), cornerWidth: max(0, cornerRadius - 3), cornerHeight: max(0, cornerRadius - 3), transform: nil)
        CATransaction.commit()
    }

    // MARK: Video

    func enqueue(_ sample: CMSampleBuffer) {
        if #available(macOS 14.0, *) {
            let renderer = displayLayer.sampleBufferRenderer
            if renderer.status == .failed { renderer.flush(); session?.resetVideo() } // decoding restarts at a key frame
            renderer.enqueue(sample)
        } else {
            if displayLayer.status == .failed { displayLayer.flush(); session?.resetVideo() }
            displayLayer.enqueue(sample)
        }
    }

    func clearScreen() {
        if #available(macOS 14.0, *) {
            displayLayer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        } else {
            displayLayer.flushAndRemoveImage()
        }
    }

    // MARK: Mouse

    private func videoPoint(_ p: NSPoint) -> (x: Int, y: Int)? {
        guard let size = input?.videoSize else { return nil }
        return Viewport(viewWidth: Double(bounds.width), viewHeight: Double(bounds.height), videoWidth: size.width, videoHeight: size.height)
            .videoPoint(x: Double(p.x), y: Double(p.y))
    }

    private func location(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let p = videoPoint(location(event)) else { return }
        pressing = true
        input?.touch(.down, at: p)
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressing, let p = videoPoint(location(event)) else { return }
        input?.touch(.move, at: p)
    }

    override func mouseUp(with event: NSEvent) {
        guard pressing, let p = videoPoint(location(event)) else { return }
        pressing = false
        input?.touch(.up, at: p)
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        input?.backOrScreenOn()
    }

    // MARK: Trackpad

    override func scrollWheel(with event: NSEvent) {
        let p = location(event)
        if event.phase.contains(.began) { swipeAllowed = true }

        // A sideways two-finger swipe becomes a finger dragging, because Android home screens and photo galleries
        // turn pages for a finger but not for a scroll wheel.
        if swipe != nil {
            if event.phase.contains(.changed) { moveSwipe(by: event) }
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) { endSwipe() }
            return
        }
        if swipeAllowed, !pressing, event.phase.contains(.changed),
           abs(event.scrollingDeltaX) > 1.5, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) * 1.6 {
            beginSwipe(at: p)
            moveSwipe(by: event)
            return
        }
        if event.phase.contains(.changed), abs(event.scrollingDeltaY) > 2 { swipeAllowed = false } // it's a vertical scroll

        guard let v = videoPoint(p) else { return }
        let unit = event.hasPreciseScrollingDeltas ? 0.1 : 1.0 // trackpads report points, wheels report notches
        let h = Double(event.scrollingDeltaX) * unit, vertical = Double(event.scrollingDeltaY) * unit
        if h != 0 || vertical != 0 { input?.scroll(at: v, h: h, v: vertical) }
    }

    private func beginSwipe(at p: NSPoint) {
        // Starting at the very edge would trigger Android's Back gesture.
        let inset = bounds.width * 0.1
        let start = NSPoint(x: max(inset, min(bounds.width - inset, p.x)), y: p.y)
        swipe = start
        if let v = videoPoint(start) { input?.touch(.down, at: v) }
    }

    private func moveSwipe(by event: NSEvent) {
        guard var p = swipe else { return }
        p.x = max(1, min(bounds.width - 1, p.x + event.scrollingDeltaX))
        swipe = p
        if let v = videoPoint(p) { input?.touch(.move, at: v) }
    }

    private func endSwipe() {
        if let p = swipe, let v = videoPoint(p) { input?.touch(.up, at: v) }
        swipe = nil
        swipeAllowed = false
    }

    /// Pinching moves two fingers apart or together around the pointer.
    override func magnify(with event: NSEvent) {
        if event.phase.contains(.began) {
            pinchCenter = location(event)
            pinchDistance = 110
            touchPinch(.down)
        } else if event.phase.contains(.changed), pinchCenter != nil {
            pinchDistance = max(24, min(max(bounds.width, 60), pinchDistance * (1 + event.magnification)))
            touchPinch(.move)
        } else if event.phase.contains(.ended) || event.phase.contains(.cancelled), pinchCenter != nil {
            touchPinch(.up)
            pinchCenter = nil
        }
    }

    private func touchPinch(_ action: Scrcpy.TouchAction) {
        guard let c = pinchCenter,
              let a = videoPoint(NSPoint(x: c.x - pinchDistance / 2, y: c.y)),
              let b = videoPoint(NSPoint(x: c.x + pinchDistance / 2, y: c.y)) else { return }
        input?.touch(action, at: a)
        input?.touch(action, at: b, pointer: ScrcpySession.secondFinger)
    }

    // MARK: Keyboard

    private static let ctrl: UInt32 = 0x3000
    @objc func paste(_ sender: Any?) { if !isWatchOnly { interactionDelegate?.mirrorScreenDidPaste() } }
    @objc func copy(_ sender: Any?) { input?.press(278) }
    @objc func cut(_ sender: Any?) { input?.press(277) }
    @objc override func selectAll(_ sender: Any?) { input?.press(29, meta: Self.ctrl) }
    @objc func undo(_ sender: Any?) { input?.press(54, meta: Self.ctrl) }
    @objc func redo(_ sender: Any?) { input?.press(54, meta: Self.ctrl | 0x41) }

    /// macOS key codes to Android key codes, for keys that aren't text.
    private static let keys: [UInt16: UInt32] = [
        36: 66, 76: 66, 51: 67, 117: 112, 53: 111, 48: 61, 123: 21, 124: 22, 125: 20, 126: 19,
        115: 122, 119: 123, 116: 92, 121: 93
    ]

    override func keyDown(with event: NSEvent) {
        guard let session = input else { return }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods.contains(.command) { super.keyDown(with: event); return }
        if composing.length == 0, let code = Self.keys[event.keyCode] {
            if event.keyCode == 53 { session.press(4); return } // Escape goes back
            var meta: UInt32 = 0
            if mods.contains(.shift) { meta |= 0x41 }
            if mods.contains(.option) { meta |= Self.ctrl } // Option and arrow moves by word, as on the Mac
            heldKeys[event.keyCode] = code
            session.key(code, down: true, repeatCount: event.isARepeat ? 1 : 0, meta: meta)
            return
        }
        // Everything else goes through macOS text input, so that accents, other languages and the emoji picker work.
        interpretKeyEvents([event])
    }

    override func keyUp(with event: NSEvent) {
        if let code = heldKeys.removeValue(forKey: event.keyCode) { session?.key(code, down: false) }
    }

    override func resignFirstResponder() -> Bool {
        for code in heldKeys.values { session?.key(code, down: false) }
        heldKeys.removeAll()
        return super.resignFirstResponder()
    }

    override func doCommand(by selector: Selector) {} // stops the alert sound for keys that do nothing

    func insertText(_ string: Any, replacementRange: NSRange) {
        composing = NSMutableAttributedString(string: "")
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        guard !text.isEmpty else { return }
        // Android can type Latin letters directly. Anything else has to be pasted.
        if text.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value < 0x180 && $0.value != 127 }) {
            input?.type(text)
        } else {
            input?.setClipboard(text, paste: true)
        }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        composing = NSMutableAttributedString(string: (string as? NSAttributedString)?.string ?? (string as? String) ?? "")
    }
    func unmarkText() { composing = NSMutableAttributedString(string: "") }
    func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }
    func markedRange() -> NSRange { composing.length > 0 ? NSRange(location: 0, length: composing.length) : NSRange(location: NSNotFound, length: 0) }
    func hasMarkedText() -> Bool { composing.length > 0 }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func characterIndex(for point: NSPoint) -> Int { 0 }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        // The phone doesn't say where its cursor is, so put the emoji picker near the middle.
        guard let w = window else { return .zero }
        return w.convertToScreen(convert(NSRect(x: bounds.midX, y: bounds.midY, width: 1, height: 20), to: nil))
    }

    // MARK: Dropping files

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard input != nil else { return [] }
        dropBorder.isHidden = false
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { dropBorder.isHidden = true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropBorder.isHidden = true
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return false }
        interactionDelegate?.mirrorScreenDidDropFiles(urls)
        return true
    }
}
