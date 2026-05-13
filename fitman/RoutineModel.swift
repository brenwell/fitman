import SwiftUI
import Observation
import AVFoundation

enum RoutineState {
    case stopped
    case countingIn
    case playing
    case paused
    case finished
}

@Observable
@MainActor
class RoutineModel {

    var routine: RoutineData
    var enabledExercises: Exercises

    var currentExerciseIndex: Int = 0
    var state: RoutineState = .stopped
    var duration: Double = 0.0
    var elapsed: Double = 0.0
    var durationBetween: Double
    var announcementInterval: Int
    var totalDuration: String = "n/a"
    var playSounds: Bool = true
    var playAnnouncements: Bool = true
    var onComplete: (@MainActor () -> Void)?

    private var speaker: Speaker
    private var runner: TaskRunner = TaskRunner()
    private var prevState: RoutineState = .stopped
    private var speechBundle: Bundle = .main

    init(routine: RoutineData, speaker: Speaker, announcementInterval: Int) {
        self.routine = routine
        self.durationBetween = Double(routine.gap)
        self.announcementInterval = announcementInterval
        self.speaker = speaker
        self.enabledExercises = routine.toExercises().filter { $0.enabled }
        self.totalDuration = calculateTotalDuration(exercises: self.enabledExercises, gap: Int(Double(routine.gap)))
        // Derive bundle from the selected voice's language so announcements match the voice locale
        if let voiceLanguage = AVSpeechSynthesisVoice(identifier: speaker.voiceIdentifier)?.language {
            let langCode = Locale(identifier: voiceLanguage).languageCode ?? voiceLanguage
            if let path = Bundle.main.path(forResource: langCode, ofType: "lproj"),
               let bundle = Bundle(path: path) {
                self.speechBundle = bundle
            }
        }
    }

    func start() {
        Sound.activate {
            SoundEngine.shared.play("tile-turn", muted: !self.playSounds)
            self.playCountIn()
            disableScreenSleep()
        }
    }

    func playCountIn() {
        withAnimation(.easeInOut(duration: 0.3)) { state = .countingIn }
        guard let exercise = enabledExercises[safe: currentExerciseIndex] else {
            reset()
            return
        }
        let tasks = buildCountInTasks(exercise: exercise, duration: durationBetween)
        runner.start(tasks: tasks, duration: Int(durationBetween),
                     onProgress: onProgress, onComplete: playExercise)
    }

    func playExercise() {
        Sound.playStartOrEnd()
        withAnimation(.easeInOut(duration: 0.3)) { state = .playing }
        let exercise = enabledExercises[currentExerciseIndex]
        let tasks = buildExerciseTasks(exercise: exercise, interval: announcementInterval)
        runner.start(tasks: tasks, duration: exercise.duration,
                     onProgress: onProgress, onComplete: onExerciseDone)
    }

    // Called when auto-sequencing completes an exercise
    func onExerciseDone() {
        if enabledExercises.count <= currentExerciseIndex + 1 {
            finish()
        } else {
            withAnimation(.spring(duration: 0.4, bounce: 0.15)) { currentExerciseIndex += 1 }
            playCountIn()
        }
    }

    /// Skip forward: move to next exercise, always start fresh with count-in.
    func next() {
        guard enabledExercises.count > currentExerciseIndex + 1 else { return }
        runner.stop()
        withAnimation(.spring(duration: 0.4, bounce: 0.15)) { currentExerciseIndex += 1 }
        if state == .playing || state == .countingIn || state == .paused {
            elapsed = 0.0
            duration = 0.0
            playCountIn()
        }
    }

    /// Back: restart current exercise from 0, or go to previous if within 1 s of start.
    func previous() {
        let isNearStart = elapsed < 1.0
        let isFirst = currentExerciseIndex == 0

        if isNearStart && isFirst {
            // At the very beginning — back to initial stopped state
            runner.stop()
            withAnimation(.easeInOut(duration: 0.3)) { state = .stopped }
            elapsed = 0.0
            duration = 0.0
            Sound.deactivate()
            return
        }

        if isNearStart && !isFirst {
            // Within 1 s of start and not the first — go to previous exercise
            runner.stop()
            withAnimation(.spring(duration: 0.4, bounce: 0.15)) { currentExerciseIndex -= 1 }
        }
        // else: restart current exercise (index unchanged)

        if state == .playing || state == .countingIn || state == .paused {
            elapsed = 0.0
            duration = 0.0
            playCountIn()
        }
    }

    func togglePause() {
        switch state {
        case .stopped:   start()
        case .paused:    resume()
        case .finished:  reset()
        default:         pause()
        }
    }

    func pause() {
        prevState = state
        withAnimation(.easeInOut(duration: 0.3)) { state = .paused }
        runner.pause()
        speaker.pauseSpeech()
        enableScreenSleep()
    }

    func resume() {
        withAnimation(.easeInOut(duration: 0.3)) { state = prevState }
        runner.resume()
        speaker.resumeSpeech()
        disableScreenSleep()
    }

    func stop() {
        state = .stopped
        runner.stop()
        speaker.stopSpeech()
        enableScreenSleep()
        Sound.deactivate()
    }

    func finish() {
        runner.stop()
        enableScreenSleep()
        Sound.playCompleteThenDeactivate(muted: !playSounds)
        withAnimation(.easeInOut(duration: 0.3)) { state = .finished }
        onComplete?()
    }

    func reset() {
        currentExerciseIndex = 0
        state = .stopped
        prevState = .stopped
        duration = 0.0
        elapsed = 0.0
    }

    private func onProgress(elapsed: Double, duration: Double) {
        self.elapsed = elapsed
        self.duration = duration
    }

    private func buildCountInTasks(exercise: Exercise, duration: Double) -> [TimerTask] {
        [
            TimerTask(elapsed: 0.0,              action: speakExerciseAnnouncement(label: exercise.label, duration: exercise.duration)),
            TimerTask(elapsed: duration - 2.0,   action: { [weak self] _ in SoundEngine.shared.play("select",    muted: !(self?.playSounds ?? true)) }),
            TimerTask(elapsed: duration - 1.0,   action: { [weak self] _ in SoundEngine.shared.play("select",    muted: !(self?.playSounds ?? true)) }),
        ]
    }

    private func buildExerciseTasks(exercise: Exercise, interval: Int) -> [TimerTask] {
        var tasks: [TimerTask] = []
        let dur = Double(exercise.duration)
        if interval > 0 {
            for i in stride(from: interval, to: Int(dur), by: interval) {
                let remaining = "\(Int(dur) - i)"
                tasks.append(TimerTask(elapsed: Double(i), action: speakProgress(text: remaining)))
            }
        }
        tasks += [
            TimerTask(elapsed: dur - 3.0, action: { [weak self] _ in SoundEngine.shared.play("select",    muted: !(self?.playSounds ?? true)) }),
            TimerTask(elapsed: dur - 2.0, action: { [weak self] _ in SoundEngine.shared.play("select",    muted: !(self?.playSounds ?? true)) }),
            TimerTask(elapsed: dur - 1.0, action: { [weak self] _ in SoundEngine.shared.play("tile-turn", muted: !(self?.playSounds ?? true)) }),
        ]
        return tasks
    }

    private func speakProgress(text: String) -> (Double) -> Void {
        { [weak self] _ in self?.speaker.say(text, muted: !(self?.playAnnouncements ?? true)) }
    }

    private func speakExerciseAnnouncement(label: String, duration: Int) -> (Double) -> Void {
        let format = speechBundle.localizedString(forKey: "exercise_announcement_format", value: "%@ for %d seconds", table: nil)
        let text = String(format: format, label, duration)
        return { [weak self] _ in self?.speaker.say(text, muted: !(self?.playAnnouncements ?? true)) }
    }
}

// MARK: - Helpers

func calculateTotalDuration(exercises: Exercises, gap: Int) -> String {
    let exerciseSeconds = exercises.filter { $0.enabled }.reduce(0) { $0 + $1.duration }
    let gapSeconds = max(0, exercises.count - 1) * gap
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = [.hour, .minute, .second]
    formatter.unitsStyle = .abbreviated
    return formatter.string(from: TimeInterval(exerciseSeconds + gapSeconds)) ?? "n/a"
}


