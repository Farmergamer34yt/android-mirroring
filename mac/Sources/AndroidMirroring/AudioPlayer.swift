import AVFoundation
import Foundation

final class AudioPlayer {
    private let audioQueue = DispatchQueue(label: "android.mirror.audio.engine", qos: .userInteractive)
    private let countLock = NSLock()
    private var pendingBuffers = 0
    private var isStoppedFlag = false
    private var isMutedFlag = false

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    private var engineRunning = false
    private var observer: NSObjectProtocol?

    var isMuted: Bool {
        get {
            countLock.lock()
            let v = isMutedFlag
            countLock.unlock()
            return v
        }
        set {
            countLock.lock()
            isMutedFlag = newValue
            countLock.unlock()
            audioQueue.async { [weak self] in
                self?.playerNode.volume = newValue ? 0.0 : 1.0
            }
        }
    }

    init() {
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)
        // The engine stops itself when the output changes, for example when headphones connect.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            guard let self = self else { return }
            self.audioQueue.async {
                self.playerNode.stop()
                self.engineRunning = false // the next packet starts it again
            }
        }
    }

    deinit { if let o = observer { NotificationCenter.default.removeObserver(o) } }

    func enqueueRawPCM(_ data: Data) {
        let frameCount = data.count / 4 // 48kHz, stereo, 16-bit LE
        guard frameCount > 0 else { return }

        countLock.lock()
        if isStoppedFlag || pendingBuffers >= 6 {
            countLock.unlock()
            return
        }
        pendingBuffers += 1
        let muted = isMutedFlag
        countLock.unlock()

        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)),
              let channels = buffer.floatChannelData else {
            decrementPending()
            return
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        let left = channels[0]
        let right = channels[1]
        let scale: Float = 1.0 / 32768.0

        data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: Int16.self).baseAddress else { return }
            for i in 0..<frameCount {
                left[i] = Float(Int16(littleEndian: ptr[i * 2])) * scale
                right[i] = Float(Int16(littleEndian: ptr[i * 2 + 1])) * scale
            }
        }

        audioQueue.async { [weak self] in
            guard let self = self else { return }
            self.countLock.lock()
            let stopped = self.isStoppedFlag
            self.countLock.unlock()
            if stopped {
                self.decrementPending()
                return
            }

            if !self.engineRunning {
                do {
                    try self.engine.start()
                    self.playerNode.volume = muted ? 0.0 : 1.0
                    self.playerNode.play()
                    self.engineRunning = true
                } catch {
                    self.decrementPending()
                    return
                }
            }

            // Never acquire any AVAudioEngine lock inside completion handler — countLock only!
            self.playerNode.scheduleBuffer(buffer) { [weak self] in
                self?.decrementPending()
            }
        }
    }

    private func decrementPending() {
        countLock.lock()
        if pendingBuffers > 0 { pendingBuffers -= 1 }
        countLock.unlock()
    }

    func stop() {
        countLock.lock()
        if isStoppedFlag {
            countLock.unlock()
            return
        }
        isStoppedFlag = true
        countLock.unlock()

        // Async teardown on engine queue so caller (video thread / main thread) NEVER deadlocks
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            if self.engineRunning {
                self.playerNode.stop()
                self.engine.stop()
                self.engineRunning = false
            }
            self.countLock.lock()
            self.pendingBuffers = 0
            self.countLock.unlock()
        }
    }
}
