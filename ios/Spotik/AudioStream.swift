import AVFoundation
import Accelerate

/// Receives raw PCM (s16le, 44.1 kHz stereo, 20 ms chunks) over WebSocket and plays it
/// through AVAudioEngine with a ~60 ms jitter buffer.
///
/// The engine runs for the whole app lifetime (silence when idle) so iOS keeps the app
/// alive in the background and lock-screen commands keep working.
final class AudioStream: NSObject {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100, channels: 2, interleaved: false)!

    private let lock = NSLock()
    private var queuedFrames = 0
    private var playing = false
    private var epoch = 0  // bumped on flush so completions of dropped buffers are ignored
    /// Jitter buffer: playback starts once this much audio is queued, and restarts after an underrun.
    private var primeFrames: Int { 44100 * AppSettings.shared.buffer.rawValue / 1000 }
    private let maxFrames = 44100 * 4  // beyond 4 s behind real time: drop and resync to live

    private var task: URLSessionWebSocketTask?
    private var session: URLSession?
    private var url: URL?
    private var generation = 0
    var onConnection: ((Bool) -> Void)?

    override init() {
        super.init()
        engine.attach(node)
        engine.attach(Equalizer.shared.unit)
        engine.connect(node, to: Equalizer.shared.unit, format: format)
        engine.connect(Equalizer.shared.unit, to: engine.mainMixerNode, format: format)
        NotificationCenter.default.addObserver(self, selector: #selector(interruption(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(configChanged),
                                               name: .AVAudioEngineConfigurationChange, object: engine)
    }

    // MARK: connection

    func connect(url: URL, session: URLSession) {
        disconnect()
        self.url = url
        self.session = session
        startEngine()
        open(generation: generation)
    }

    func disconnect() {
        generation += 1
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        flush()
    }

    private func open(generation gen: Int) {
        guard gen == generation, let url, let session else { return }
        let t = session.webSocketTask(with: url)
        task = t
        t.resume()
        receive(t, gen)
    }

    private func receive(_ t: URLSessionWebSocketTask, _ gen: Int) {
        t.receive { [weak self] result in
            guard let self, gen == self.generation else { return }
            switch result {
            case .success(let msg):
                self.onConnection?(true)
                switch msg {
                case .data(let d): self.enqueue(d)
                case .string(let h): NSLog("SPOTIK audio header %@", h)
                @unknown default: break
                }
                self.receive(t, gen)
            case .failure(let e):
                NSLog("SPOTIK audio ws failed: %@", String(describing: e))
                self.onConnection?(false)
                self.flush()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.open(generation: gen) }
            }
        }
    }

    // MARK: playback

    private func enqueue(_ data: Data) {
        let frames = data.count / 4
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return }

        lock.lock()
        let tooMuch = queuedFrames > maxFrames
        lock.unlock()
        if tooMuch { flush() }  // fell far behind (network stall): jump back to live
        lock.lock()
        queuedFrames += frames
        let ep = epoch
        lock.unlock()

        buf.frameLength = AVAudioFrameCount(frames)
        let l = buf.floatChannelData![0], r = buf.floatChannelData![1]
        // Int16 interleaved -> Float deinterleaved, vectorised (Accelerate) to keep CPU and heat low.
        var scale: Float = 1 / 32768
        data.withUnsafeBytes { raw in
            let src = raw.bindMemory(to: Int16.self).baseAddress!
            var tmp = [Float](repeating: 0, count: frames * 2)
            vDSP_vflt16(src, 1, &tmp, 1, vDSP_Length(frames * 2))
            vDSP_vsmul(tmp, 2, &scale, l, 1, vDSP_Length(frames))
            tmp.withUnsafeBufferPointer { vDSP_vsmul($0.baseAddress! + 1, 2, &scale, r, 1, vDSP_Length(frames)) }
        }
        node.scheduleBuffer(buf, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            self?.played(frames, ep)
        }

        lock.lock()
        let shouldStart = !playing && queuedFrames >= primeFrames
        if shouldStart { playing = true }
        lock.unlock()
        if shouldStart { NSLog("SPOTIK audio node.play engineRunning=%d", engine.isRunning); node.play() }
    }

    private func played(_ frames: Int, _ ep: Int) {
        lock.lock()
        guard ep == epoch else { lock.unlock(); return }
        queuedFrames = max(0, queuedFrames - frames)
        let starved = queuedFrames == 0 && playing
        if starved { playing = false }
        lock.unlock()
        // Underrun: pause the node so the next audio is re-primed instead of glitching.
        if starved { node.pause() }
    }

    /// Drop everything buffered locally (pause / seek / skip should react instantly).
    func flush() {
        lock.lock()
        epoch += 1
        lock.unlock()
        node.stop()
        lock.lock()
        queuedFrames = 0
        playing = false
        lock.unlock()
    }

    // MARK: engine / session

    func startEngine() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default)
        try? s.setPreferredIOBufferDuration(0.1)  // we stream, not play live: big IO buffers = far fewer wakeups, less heat
        do { try s.setActive(true) } catch { NSLog("SPOTIK session activate failed: %@", String(describing: error)) }
        do { if !engine.isRunning { try engine.start() } } catch { NSLog("SPOTIK engine start failed: %@", String(describing: error)) }
    }

    /// Idle for a while: release the audio hardware and the socket (battery). `connect` brings it back.
    func suspend() {
        generation += 1
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        flush()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        onConnection?(false)
    }

    var isSuspended: Bool { task == nil }

    @objc private func configChanged() {
        flush()
        startEngine()
    }

    @objc private func interruption(_ n: Notification) {
        guard let v = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: v) == .ended else { return }
        flush()
        startEngine()
    }
}
