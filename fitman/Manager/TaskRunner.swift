import Foundation
import QuartzCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct TimerTask {
    var elapsed: Double
    var action: @MainActor (Double) -> Void
}

// Execute all pending tasks whose scheduled time has passed.
@MainActor
private func runDueTasks(tasks: [TimerTask], elapsed: Double) -> [TimerTask] {
    var remaining = tasks
    while let next = remaining.first, elapsed > next.elapsed {
        remaining.removeFirst()
        next.action(next.elapsed)
    }
    return remaining
}

/// Drives workout timing.
/// - **Foreground**: uses CADisplayLink (vsync-locked, 60/120 fps) for smooth UI.
/// - **Background / screen locked**: switches to a 10 Hz Timer so timing continues
///   as long as the audio background mode keeps the app alive.
@MainActor
class TaskRunner {
    private var elapsed: Double = 0.0
    private var lastTimestamp: CFTimeInterval = 0
    private var isPaused: Bool = false

    private var displayLink: CADisplayLink?
    private var bgTimer: Timer?          // used only while app is backgrounded

    private var progressHandler: (@MainActor (Double, Double) -> Void)?
    private var completeHandler: (@MainActor () -> Void)?
    private var remainingTasks: [TimerTask] = []
    private var targetDuration: Double = 0

    nonisolated(unsafe) private var bgObserver: Any?
    nonisolated(unsafe) private var fgObserver: Any?

    deinit {
        removeLifecycleObservers()
    }

    // MARK: - Tick (shared by both CADisplayLink and background Timer)

    private func advance(now: CFTimeInterval) {
        guard !isPaused else { return }

        elapsed += now - lastTimestamp
        lastTimestamp = now

        if elapsed >= targetDuration {
            let handler = completeHandler
            stop()
            // Call directly — TaskRunner is @MainActor so we're already on the
            // main actor. withAnimation and @Observable mutations are safe here.
            handler?()
            return
        }

        remainingTasks = runDueTasks(tasks: remainingTasks, elapsed: elapsed)
        progressHandler?(elapsed, targetDuration)
    }

    /// `nonisolated` so the @objc entry from CADisplayLink/Timer does not trigger
    /// the Swift Concurrency @MainActor isolation check (which causes unsafeForcedSync).
    /// The display link is added to RunLoop.main so it always fires on the main thread;
    /// assumeIsolated correctly asserts this without doing a synchronous hop.
    @objc nonisolated private func displayLinkTick(_ link: CADisplayLink) {
        let ts = link.timestamp
        MainActor.assumeIsolated { self.advance(now: ts) }
    }

    @objc nonisolated private func timerTick() {
        let ts = CACurrentMediaTime()
        MainActor.assumeIsolated { self.advance(now: ts) }
    }

    // MARK: - Foreground / background switch

    private func switchToBackgroundTimer() {
        displayLink?.invalidate()
        displayLink = nil
        guard bgTimer == nil else { return }
        // Keep the AVAudioSession alive so iOS doesn't suspend the app between sounds
        Sound.startSilentLoop()
        // 10 Hz is fine for background — smooth UI not needed
        let t = Timer(timeInterval: 0.1, target: self,
                      selector: #selector(timerTick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        bgTimer = t
    }

    private func switchToDisplayLink() {
        bgTimer?.invalidate()
        bgTimer = nil
        Sound.stopSilentLoop()
        guard displayLink == nil else { return }
        lastTimestamp = CACurrentMediaTime()   // resync — don't count background wall-time
        let link = CADisplayLink(target: self, selector: #selector(displayLinkTick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    // MARK: - Lifecycle observers

    private func addLifecycleObservers() {
        removeLifecycleObservers()
        let nc = NotificationCenter.default
#if os(iOS)
        let bgName = UIApplication.didEnterBackgroundNotification
        let fgName = UIApplication.willEnterForegroundNotification
#else
        let bgName = NSApplication.didResignActiveNotification
        let fgName = NSApplication.willBecomeActiveNotification
#endif
        bgObserver = nc.addObserver(forName: bgName, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isPaused else { return }
                self.switchToBackgroundTimer()
            }
        }
        fgObserver = nc.addObserver(forName: fgName, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isPaused else { return }
                self.switchToDisplayLink()
            }
        }
    }

    nonisolated private func removeLifecycleObservers() {
        if let o = bgObserver { NotificationCenter.default.removeObserver(o) }
        if let o = fgObserver { NotificationCenter.default.removeObserver(o) }
        bgObserver = nil
        fgObserver = nil
    }

    // MARK: - Public API

    private func perform(
        tasks: [TimerTask],
        duration: Int,
        onProgress: @escaping @MainActor (Double, Double) -> Void,
        onComplete: @escaping @MainActor () -> Void
    ) {
        self.progressHandler = onProgress
        self.completeHandler = onComplete
        self.remainingTasks = tasks
        self.targetDuration = Double(duration)
        self.lastTimestamp = CACurrentMediaTime()

        addLifecycleObservers()

        let link = CADisplayLink(target: self, selector: #selector(displayLinkTick(_:)))
        link.add(to: .main, forMode: .common)
        self.displayLink = link
    }

    func start(
        tasks: [TimerTask],
        duration: Int,
        onProgress: @escaping @MainActor (Double, Double) -> Void,
        onComplete: @escaping @MainActor () -> Void
    ) {
        stop()
        elapsed = 0.0
        isPaused = false
        perform(tasks: tasks, duration: duration, onProgress: onProgress, onComplete: onComplete)
    }

    func resume() {
        lastTimestamp = CACurrentMediaTime()
        isPaused = false
    }

    func pause() {
        isPaused = true
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        bgTimer?.invalidate()
        bgTimer = nil
        Sound.stopSilentLoop()
        elapsed = 0.0
        progressHandler = nil
        completeHandler = nil
        removeLifecycleObservers()
    }
}

