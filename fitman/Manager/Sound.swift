import AVFoundation
#if os(iOS)
import UIKit
#endif

// MARK: - UncheckedSendable

/// Wraps a non-Sendable value for safe capture in @Sendable closures where the
/// underlying API is documented as thread-safe (e.g. AVAudioPlayerNode.stop())
/// but Swift's type system cannot verify it.
private struct UncheckedSendable<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

// MARK: - SoundEngine

/// Single always-running AVAudioEngine.
///
/// All sound effects are pre-loaded at startup as PCM buffers.
/// Playing a sound is a lock-free buffer schedule — no file I/O, no allocation,
/// nothing that can stall the main thread or cause animation jitter.
///
/// The running engine also keeps the AVAudioSession alive during background
/// execution via a looping silent buffer.
@MainActor
final class SoundEngine {
    static let shared = SoundEngine()

    /// The one true format for all buffers and node connections.
    /// Fixed at compile time — never mutated — so every buffer, node connection,
    /// primer, and synthesised sound is guaranteed to match.
    private static let canonicalFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false
    )!

    private var engine          = AVAudioEngine()
    private var soundPlayer     = AVAudioPlayerNode()
    private var keepAlivePlayer = AVAudioPlayerNode()

    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var silentBuffer: AVAudioPCMBuffer?
    private var keepAliveRunning = false
    private var isActivated = false
    private var isGraphBuilt = false
    /// Active sound theme — set this to match AppSettings.soundTheme before workouts start.
    var currentTheme: SoundTheme = .ice

    private init() {
        // Only load PCM buffers from disk — no AVAudioEngine, no audio session touch.
        // The engine graph is built lazily in activate() so the app does not
        // claim the audio session until a workout actually starts.
        loadBuffers()
        addSystemObservers()
    }

    // MARK: - Setup

    private func setupSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: .mixWithOthers)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("SoundEngine: audio session setup failed: \(error)")
        }
    }

    private func loadBuffers() {
        // Load WAV files and normalise all to canonicalFormat so every buffer
        // scheduled on soundPlayer has exactly the same format as the node connection.
        // If files have different channel counts (e.g. mono vs stereo) we convert.
        for name in ["select", "tile-turn", "big-win"] {
            guard let buf = loadWAVBuffer(name: name) else { continue }
            buffers["ice-\(name)"] = buf
        }

        // Ember theme: synthesized using canonicalFormat so they always match.
        if let b = makeEmberBeep(),     b.frameLength > 0 { buffers["ember-select"]    = b }
        if let b = makeEmberSweep(),    b.frameLength > 0 { buffers["ember-tile-turn"] = b }
        if let b = makeEmberArpeggio(), b.frameLength > 0 { buffers["ember-big-win"]   = b }

        // Silent keep-alive buffer (0.5 s of zeros).
        let fmt = SoundEngine.canonicalFormat
        let keepAliveFrames = AVAudioFrameCount(fmt.sampleRate * 0.5)
        if let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: keepAliveFrames) {
            buf.frameLength = keepAliveFrames
            silentBuffer = buf
        }
    }

    /// Load one WAV and convert to canonicalFormat regardless of the source format.
    /// canonicalFormat is a static constant so this is always deterministic.
    private func loadWAVBuffer(name: String) -> AVAudioPCMBuffer? {
        let fmt = SoundEngine.canonicalFormat
        guard
            let url  = Bundle.main.url(forResource: name, withExtension: "wav",
                                       subdirectory: "Sounds"),
            let file = try? AVAudioFile(forReading: url)
        else { return nil }

        let fileFormat = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)

        // Fast path: source already matches.
        if fileFormat == fmt {
            guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frameCount)
            else { return nil }
            try? file.read(into: buf)
            return buf.frameLength > 0 ? buf : nil
        }

        // Slow path: convert channel count / sample rate to match canonicalFormat.
        guard
            let native    = AVAudioPCMBuffer(pcmFormat: fileFormat, frameCapacity: frameCount),
            let converter = AVAudioConverter(from: fileFormat, to: fmt)
        else { return nil }
        try? file.read(into: native)
        guard native.frameLength > 0 else { return nil }

        let ratio     = fmt.sampleRate / fileFormat.sampleRate
        let outFrames = AVAudioFrameCount(Double(native.frameLength) * ratio) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: outFrames)
        else { return nil }

        var inputDone = false
        let nativeRef = UncheckedSendable(native)
        converter.convert(to: output, error: nil) { _, outStatus in
            if inputDone { outStatus.pointee = .endOfStream; return nil }
            inputDone = true
            outStatus.pointee = .haveData
            return nativeRef.value
        }
        return output.frameLength > 0 ? output : nil
    }

    private func buildGraph() {
        guard !isGraphBuilt else { return }
        isGraphBuilt = true
        let fmt = SoundEngine.canonicalFormat
        engine.attach(soundPlayer)
        engine.attach(keepAlivePlayer)
        engine.connect(soundPlayer,     to: engine.mainMixerNode, format: fmt)
        engine.connect(keepAlivePlayer, to: engine.mainMixerNode, format: fmt)
    }

    private func startEngine() {
        buildGraph()  // no-op if already built
        guard !engine.isRunning else { return }
        do {
            setupSession()
            // Reset node state before starting so stale scheduled buffers don't block output
            soundPlayer.stop()
            keepAlivePlayer.stop()
            try engine.start()
            // Don't call soundPlayer.play() here — starting a node with no buffer
            // renders undefined samples and causes an audible pop.
            if keepAliveRunning { scheduleKeepAliveLoop() }
        } catch {
            print("SoundEngine: engine start failed: \(error)")
        }
    }

    /// Fully tear down and rebuild the engine + nodes.
    /// Required after AVAudioSessionMediaServicesWereResetNotification.
    private func rebuild() {
        engine.stop()
        engine = AVAudioEngine()
        soundPlayer = AVAudioPlayerNode()
        keepAlivePlayer = AVAudioPlayerNode()
        isGraphBuilt = false
        buildGraph()
        startEngine()  // startEngine calls setupSession() internally
    }

    // MARK: - Keep-alive loop (using .loops option — no callback chain to break)

    private func scheduleKeepAliveLoop() {
        guard let buffer = silentBuffer else { return }
        // .loops makes AVAudioEngine reschedule the buffer automatically — no
        // completion-handler chain that can be dropped when the app is suspended.
        keepAlivePlayer.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        if !keepAlivePlayer.isPlaying { keepAlivePlayer.play() }
    }

    // MARK: - System observers

    private func addSystemObservers() {
        let nc = NotificationCenter.default

        // Audio session interrupted (phone call, Siri, other app)
        // queue: nil — AVFoundation delivers on its own thread. Task{@MainActor}
        // is the correct way to hop to the actor without unsafeForcedSync.
        nc.addObserver(forName: AVAudioSession.interruptionNotification,
                       object: AVAudioSession.sharedInstance(),
                       queue: nil) { [weak self] note in
            Task { @MainActor [weak self] in
                guard let info = note.userInfo,
                      let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
                if type == .ended {
                    try? AVAudioSession.sharedInstance().setActive(true)
                    self?.startEngine()
                }
            }
        }

        // Audio route changed (headphones, Bluetooth)
        nc.addObserver(forName: AVAudioSession.routeChangeNotification,
                       object: AVAudioSession.sharedInstance(),
                       queue: nil) { [weak self] note in
            Task { @MainActor [weak self] in
                guard let info = note.userInfo,
                      let reasonValue = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
                switch reason {
                case .oldDeviceUnavailable, .newDeviceAvailable, .unknown:
                    self?.startEngine()
                default: break
                }
            }
        }

        // Media server crashed and restarted — graph must be fully rebuilt
        nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                       object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in self?.rebuild() }
        }

        // AVAudioEngine stopped itself due to a hardware configuration change
        // (sample rate change, hardware swap, etc.).  Without this observer the
        // engine stays stopped and the next scheduleBuffer call hits a node whose
        // _outputFormat is in an indeterminate state, triggering the channel-count
        // assertion.  Resetting isGraphBuilt forces buildGraph() to reconnect all
        // nodes with canonicalFormat before the engine restarts.
        nc.addObserver(forName: .AVAudioEngineConfigurationChange,
                       object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isGraphBuilt = false
                if self.isActivated || self.keepAliveRunning { self.startEngine() }
            }
        }

#if os(iOS)
        // App returned from background — engine may have been silently stopped.
        // Only restart if a routine was actively using audio (isActivated).
        nc.addObserver(forName: UIApplication.willEnterForegroundNotification,
                       object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard self?.isActivated == true else { return }
                try? AVAudioSession.sharedInstance().setActive(true)
                self?.startEngine()
            }
        }

        // App is about to be terminated — stop nodes cleanly to avoid hardware buzz
        nc.addObserver(forName: UIApplication.willTerminateNotification,
                       object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in self?.gracefulShutdown() }
        }
#endif
    }

    private func gracefulShutdown() {
        keepAlivePlayer.stop()
        soundPlayer.stop()
        engine.stop()
        // Do not call setActive(false) — deactivating the session causes its own
        // hardware pop. The OS cleans up the session on process termination.
    }

    // MARK: - Session lifecycle

    /// Activate the audio session and start the engine.
    /// Call this when a routine begins — before any sounds are played.
    func activate(then completion: (() -> Void)? = nil) {
        isActivated = true
        let alreadyRunning = engine.isRunning
        startEngine()
        guard let completion else { return }
        if alreadyRunning {
            // Pipeline already warm — fire immediately.
            completion()
        } else {
            // Schedule a 512-frame (~10.7 ms at 48 kHz) silent primer with .dataRendered callback.
            // This fires only after the hardware DAC has actually rendered the
            // buffer, which guarantees the pipeline is warm before the first
            // real sound is scheduled — no arbitrary delay needed.
            let fmt = SoundEngine.canonicalFormat
            guard let primer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 512) else {
                completion()
                return
            }
            primer.frameLength = 512
            soundPlayer.scheduleBuffer(primer, at: nil, options: [],
                                       completionCallbackType: .dataRendered) { _ in
                // Do NOT call stop() here — this callback fires on the render thread
                // which holds AVFoundation's internal lock. stop() tries to acquire
                // the same lock → EXC_BREAKPOINT. The primer drains naturally;
                // the player has no more buffers queued so it goes idle on its own.
                Task { @MainActor in completion() }
            }
            if !soundPlayer.isPlaying { soundPlayer.play() }
        }
    }

    /// Stop the engine and release the audio session so other apps can resume.
    /// Call this when a routine ends (after all sounds have finished rendering).
    func deactivate() {
        isActivated = false
        keepAliveRunning = false
        keepAlivePlayer.stop()
        soundPlayer.stop()
        deactivateEngineAndSession()
    }

    /// Stops the engine and deactivates the AVAudioSession.
    /// Called from a render-thread callback after the soundPlayer has already been
    /// stopped on the render thread — only engine/session teardown happens here.
    private func deactivateEngineAndSession() {
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Play a queued sound and then deactivate the session once it has fully rendered.
    /// Use this for the final sound at the end of a routine.
    func playQueuedThenDeactivate(_ name: String, muted: Bool = false) {
        let key = "\(currentTheme.rawValue)-\(name)"
        guard !muted, let buffer = buffers[key], buffer.frameLength > 0 else { deactivate(); return }
        startEngine()
        soundPlayer.scheduleBuffer(buffer, at: nil, options: [],
                                   completionCallbackType: .dataRendered) { [weak self] _ in
            // Do NOT call stop() here — render-thread callbacks must not acquire
            // AVFoundation's internal lock. deactivateEngineAndSession() calls
            // engine.stop() on the main actor which stops all nodes cleanly.
            Task { @MainActor [weak self] in self?.deactivateEngineAndSession() }
        }
        if !soundPlayer.isPlaying { soundPlayer.play() }
    }

    // MARK: - Playback

    func play(_ name: String, muted: Bool = false) {
        let key = "\(currentTheme.rawValue)-\(name)"
        guard !muted, let buffer = buffers[key], buffer.frameLength > 0 else { return }
        startEngine()
        soundPlayer.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !soundPlayer.isPlaying { soundPlayer.play() }
    }

    func playQueued(_ name: String, muted: Bool = false) {
        let key = "\(currentTheme.rawValue)-\(name)"
        guard !muted, let buffer = buffers[key], buffer.frameLength > 0 else { return }
        startEngine()
        soundPlayer.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !soundPlayer.isPlaying { soundPlayer.play() }
    }

    // MARK: - Ember theme synthesis

    /// Bright 1320 Hz tick — an octave above the original, snappy and positive.
    private func makeEmberBeep() -> AVAudioPCMBuffer? {
        let fmt = SoundEngine.canonicalFormat
        let sr  = fmt.sampleRate
        let n   = AVAudioFrameCount(sr * 0.09)
        guard let buf  = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n),
              let data = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = n
        let attackEnd    = Int(sr * 0.006)
        let decayEnd     = attackEnd + Int(sr * 0.020)
        let sustainLvl: Float = 0.55
        let releaseStart = Int(n) - Int(sr * 0.045)
        for i in 0..<Int(n) {
            let t = Double(i) / sr
            // 1320 Hz root + octave harmonic — bright, clear tick
            let osc = Float(sin(2 * .pi * 1320 * t)) + Float(sin(4 * .pi * 1320 * t)) * 0.12
            let env: Float
            if i < attackEnd {
                env = Float(i) / Float(max(attackEnd, 1))
            } else if i < decayEnd {
                let d = Float(i - attackEnd) / Float(decayEnd - attackEnd)
                env = 1.0 - d * (1.0 - sustainLvl)
            } else if i >= releaseStart {
                let r = Float(i - releaseStart) / Float(max(Int(n) - releaseStart, 1))
                env = sustainLvl * max(0, 1 - r)
            } else {
                env = sustainLvl
            }
            data[i] = osc * env * 0.65
        }
        return buf
    }

    /// Exponential frequency sweep 880→1760 Hz (full octave up) — used for exercise transitions.
    private func makeEmberSweep() -> AVAudioPCMBuffer? {
        let fmt = SoundEngine.canonicalFormat
        let sr  = fmt.sampleRate
        let n   = AVAudioFrameCount(sr * 0.38)
        guard let buf  = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n),
              let data = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = n
        let attackEnd    = Int(sr * 0.012)
        let releaseStart = Int(n) - Int(sr * 0.120)
        let sustainLvl: Float = 0.70
        var phase = 0.0
        for i in 0..<Int(n) {
            let t    = Double(i) / Double(n)        // normalised position 0…1
            let freq = 880.0 * pow(1760.0 / 880.0, t) // 880→1760 Hz full-octave glide
            phase += 2 * .pi * freq / sr
            let osc = Float(sin(phase)) + Float(sin(2 * phase)) * 0.10
            let env: Float
            if i < attackEnd {
                env = Float(i) / Float(max(attackEnd, 1))
            } else if i >= releaseStart {
                let r = Float(i - releaseStart) / Float(max(Int(n) - releaseStart, 1))
                env = sustainLvl * max(0, 1 - r)
            } else {
                env = sustainLvl
            }
            data[i] = osc * env * 0.68
        }
        return buf
    }

    /// Celebratory C6→E6→G6→C7→E7 fanfare with tremolo shimmer on the final note.
    private func makeEmberArpeggio() -> AVAudioPCMBuffer? {
        let fmt = SoundEngine.canonicalFormat
        let sr  = fmt.sampleRate
        let n   = AVAudioFrameCount(sr * 2.0)
        guard let buf  = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n),
              let data = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = n
        for i in 0..<Int(n) { data[i] = 0 }
        let notes: [(freq: Double, start: Double, dur: Double)] = [
            (1046.50, 0.00, 0.38),  // C6
            (1318.51, 0.16, 0.38),  // E6
            (1567.98, 0.32, 0.38),  // G6
            (2093.00, 0.48, 0.55),  // C7
            (2637.02, 0.64, 1.20),  // E7 — long shimmer tail
        ]
        let totalFrames  = Int(n)
        let shimmerStart = Int(sr * 0.64)  // frame at which the final note begins
        for note in notes {
            let startFrame   = Int(sr * note.start)
            let noteFrames   = Int(sr * note.dur)
            let attackEnd    = Int(sr * 0.008)
            let releaseStart = noteFrames - Int(sr * 0.180)
            let sustainLvl: Float = 0.62
            for j in 0..<noteFrames {
                let i = startFrame + j
                guard i < totalFrames else { break }
                let t   = Double(j) / sr
                let osc = Float(sin(2 * .pi * note.freq * t))
                        + Float(sin(4 * .pi * note.freq * t)) * 0.08
                var env: Float
                if j < attackEnd {
                    env = Float(j) / Float(max(attackEnd, 1))
                } else if j >= releaseStart {
                    let r = Float(j - releaseStart) / Float(max(noteFrames - releaseStart, 1))
                    env = sustainLvl * max(0, 1 - r)
                } else {
                    env = sustainLvl
                }
                // 9 Hz tremolo shimmer on the final high note
                if i >= shimmerStart {
                    env *= Float(1.0 + 0.18 * sin(2 * .pi * 9.0 * Double(i) / sr))
                }
                data[i] += osc * env * 0.48
            }
        }
        // Normalise to prevent clipping at overlapping sections.
        let peak = (0..<totalFrames).map { abs(data[$0]) }.max() ?? 1
        if peak > 0.88 {
            let scale = Float(0.88) / peak
            for i in 0..<totalFrames { data[i] *= scale }
        }
        return buf
    }

    // MARK: - Background keep-alive

    func startKeepAlive() {
        guard !keepAliveRunning else { return }
        keepAliveRunning = true
        startEngine()  // ensure engine is running before scheduling keep-alive
        scheduleKeepAliveLoop()
    }

    func stopKeepAlive() {
        guard keepAliveRunning else { return }
        keepAliveRunning = false
        // Stop immediately.  Scheduling an extra buffer here (.interruptsAtLoop)
        // risks a channel-count assertion if the node's output format is in flux
        // (e.g. just after an AVAudioEngineConfigurationChange).  A plain stop()
        // is safe from any thread and never triggers a format check.
        keepAlivePlayer.stop()
    }
}

// MARK: - Public Sound interface (unchanged call sites)

@MainActor
struct Sound {
    static func playCount(elapsed: Double) { playCount() }
    static func playCount()               { SoundEngine.shared.play("select") }

    static func playEnd(elapsed: Double)   { playStartOrEnd() }
    static func playStart(elapsed: Double) { playStartOrEnd() }
    static func playStartOrEnd()           { SoundEngine.shared.play("tile-turn") }

    static func playComplete(elapsed: Double) { playComplete() }
    static func playComplete()             { SoundEngine.shared.play("big-win") }

    static func startSilentLoop()          { SoundEngine.shared.startKeepAlive() }
    static func stopSilentLoop()           { SoundEngine.shared.stopKeepAlive() }
    static func activate(then completion: (() -> Void)? = nil) { SoundEngine.shared.activate(then: completion) }
    static func deactivate()               { SoundEngine.shared.deactivate() }
    static func playCompleteThenDeactivate(muted: Bool = false) {
        SoundEngine.shared.playQueuedThenDeactivate("big-win", muted: muted)
    }
}
