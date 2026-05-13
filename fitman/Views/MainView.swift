import SwiftUI

struct WorkoutView: View {
    var store: Store
    var routine: RoutineData
    var settings: AppSettings
    @State private var editingRoutine: RoutineData?

    private var model: RoutineModel? { store.selectedRoutine }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // Stat bar — mirrors the footer label row, sits just below the nav bar
                if let model {
                    WorkoutStatBar(model: model)
                        .padding(.horizontal, 32)
                        .padding(.top, 32)
                        .padding(.bottom, 4)
                }

                // Ring fills most of the screen, info sits inside it
                GeometryReader { geo in
                    let size = min(geo.size.width, geo.size.height) * 0.82
                    ZStack {
                        if let model {
                            ProgressCircleView(routine: model)
                                .frame(width: size, height: size)
                            ExerciseInfoView(routine: model)
                                .frame(maxWidth: size * 0.72)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if let model {
                    WorkoutFooterView(model: model)
                }
            }

            // Full-screen celebration overlay
            if let model, model.state == .finished {
                CelebrationView(totalDuration: model.totalDuration) {
                    model.reset()
                }
                .ignoresSafeArea()
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .navigationTitle(routine.label)
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(routine.label)
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
#endif
        .toolbarColorScheme(.dark)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editingRoutine = routine } label: {
                    Image(systemName: "list.bullet")
                }
                .tint(.white)
            }
        }
        .sheet(item: $editingRoutine) { r in
            NavigationStack {
                EditRoutineView(store: store, routine: r, settings: settings)
            }
        }
        .onKeyPress(.space)      { model?.togglePause(); return .handled }
        .onKeyPress(.leftArrow)  { model?.previous();    return .handled }
        .onKeyPress(.rightArrow) { model?.next();        return .handled }
        .onAppear {
            if let r = store.routines.first(where: { $0.persistentModelID == routine.persistentModelID }) {
                store.selectRoutine(r)
            }
            model?.playSounds = settings.playSounds
            model?.playAnnouncements = settings.playAnnouncements
        }
        .onChange(of: settings.playSounds) { _, v in model?.playSounds = v }
        .onChange(of: settings.playAnnouncements) { _, v in model?.playAnnouncements = v }
    }
}

// MARK: - Footer

private struct WorkoutFooterView: View {
    var model: RoutineModel

    var body: some View {
        let accent = stateAccentColor(model.state)

        VStack(spacing: 0) {
            // Next exercise — centered, slides up from below on exercise change
            ZStack {
                Text(model.enabledExercises[safe: model.currentExerciseIndex + 1]?.label ?? "")
                    .id("next-\(model.currentExerciseIndex)")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .move(edge: .top).combined(with: .opacity)
                    ))
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 32)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .animation(.spring(duration: 0.4, bounce: 0.15), value: model.currentExerciseIndex)

            // Controls
            HStack(spacing: 52) {
                // Previous
                Button { model.previous() } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 52, height: 52)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                // Play / Pause — large glowing primary button
                Button { model.togglePause() } label: {
                    Image(systemName: playPauseIcon)
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 88, height: 88)
                        .background(accent)
                        .clipShape(Circle())
                        .shadow(color: accent.opacity(0.55), radius: 22, x: 0, y: 0)
                }
                .buttonStyle(.plain)
                .animation(.easeInOut(duration: 0.3), value: accent)

                // Next
                Button { model.next() } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 52, height: 52)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 36)
        }
    }

    private var playPauseIcon: String {
        switch model.state {
        case .playing, .countingIn: return "pause.fill"
        default: return "play.fill"
        }
    }
}

// MARK: - Workout stat bar (elapsed + total in nav area)

struct WorkoutStatBar: View {
    var model: RoutineModel

    var body: some View {
        ZStack {
            // Counter — centered, animates on exercise change
            Text("\(model.currentExerciseIndex + 1) / \(model.enabledExercises.count)")
                .font(.system(size: 22, weight: .black, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .animation(.spring(duration: 0.4, bounce: 0.15), value: model.currentExerciseIndex)

            // Elapsed + Duration — flanking sides
            HStack {
                statItem(label: elapsedString)
                Spacer()
                statItem(label: model.totalDuration)
            }
        }
    }

    /// Seconds elapsed across all completed exercises + current exercise.
    private var elapsedSeconds: Int {
        let completedExercises = model.enabledExercises.prefix(model.currentExerciseIndex)
        let completedSecs = completedExercises.reduce(0) { $0 + $1.duration }
        // Add gap durations for completed count-ins
        let gapSecs = model.currentExerciseIndex * Int(model.durationBetween)
        let currentSecs = Int(model.elapsed)
        return completedSecs + gapSecs + currentSecs
    }

    private var elapsedString: String {
        let s = elapsedSeconds
        if s < 3600 {
            return String(format: "%d:%02d", s / 60, s % 60)
        }
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    @ViewBuilder
    private func statItem(label: String) -> some View {
        Text(label)
            .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(.white.opacity(0.40))
    }
}

// MARK: - Color helper (kept for any callsite that still uses it)

extension Color {
    init(uiCompatible name: String) {
        self = Color(name)
    }
}

