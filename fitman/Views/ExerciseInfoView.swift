import SwiftUI
#if canImport(CoreMotion)
import CoreMotion
#endif

struct ExerciseInfoView: View {
    var routine: RoutineModel

    @ViewBuilder
    var body: some View {
        ZStack {
            switch routine.state {
            case .stopped:
                StoppedView(
                    label: routine.routine.label,
                    totalDuration: routine.totalDuration,
                    buttonLabel: "Start",
                    action: { routine.start() }
                )
            case .finished:
                EmptyView()
            case .countingIn:
                CountInView(routine: routine)
            default:
                ExerciseView(routine: routine)
            }
        }
    }
}

// MARK: - Stopped / Finished

private struct StoppedView: View {
    var label: String
    var totalDuration: String
    var buttonLabel: String
    var action: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text(label)
                .font(.system(size: 38, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text(totalDuration)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
            Button(action: action) {
                Text(buttonLabel)
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 44)
                    .padding(.vertical, 14)
                    .background(Color.white)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding()
    }
}

// MARK: - Celebration (finished)

private let confettiColors: [Color] = [
    Color(red: 0.0,  green: 0.90, blue: 0.30),
    Color(red: 1.0,  green: 0.92, blue: 0.0),
    Color(red: 0.0,  green: 0.85, blue: 1.0),
    Color(red: 1.0,  green: 0.30, blue: 0.70),
    .white,
]

/// Physics-based confetti simulation. Gravity is read from the accelerometer on iOS
/// so particles react to tilting the device.
@Observable
private final class ConfettiSim {
    struct Particle: Identifiable {
        let id = UUID()
        let color: Color
        let size: CGFloat
        var x: CGFloat       // 0…1 of view width
        var y: CGFloat       // 0…1 of view height (0 = top)
        var vx: CGFloat
        var vy: CGFloat
        var angle: Double    // degrees
        let spin: Double     // degrees/s
    }

    var particles: [Particle] = []
    var gx: CGFloat = 0.0
    var gy: CGFloat = 0.6   // default gentle downward pull

    private var lastDate: Date?

#if canImport(CoreMotion)
    private let motion = CMMotionManager()

    func startMotion() {
        guard motion.isAccelerometerAvailable else { return }
        motion.accelerometerUpdateInterval = 1.0 / 60.0
        motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            self?.gx =  CGFloat(data.acceleration.x) * 0.55
            self?.gy = CGFloat(-data.acceleration.y) * 0.55
        }
    }

    func stopMotion() {
        motion.stopAccelerometerUpdates()
    }
#else
    func startMotion() {}
    func stopMotion() {}
#endif

    func spawn(count: Int = 70) {
        particles = (0..<count).map { _ in
            Particle(
                color: confettiColors.randomElement()!,
                size: CGFloat.random(in: 7...14),
                x: CGFloat.random(in: 0...1),
                y: CGFloat.random(in: -0.5...0),
                vx: CGFloat.random(in: -0.12...0.12),
                vy: CGFloat.random(in: 0.08...0.28),
                angle: Double.random(in: 0...360),
                spin: Double.random(in: -280...280)
            )
        }
    }

    func step(date: Date) {
        guard let last = lastDate else { lastDate = date; return }
        let dt = CGFloat(min(date.timeIntervalSince(last), 1.0 / 20.0))
        lastDate = date

        for i in particles.indices {
            particles[i].vx = (particles[i].vx + gx * dt) * 0.997
            particles[i].vy = (particles[i].vy + max(gy, 0.04) * dt) * 0.997
            particles[i].x += particles[i].vx * dt
            particles[i].y += particles[i].vy * dt
            particles[i].angle += particles[i].spin * Double(dt)
            // Wrap horizontally
            if particles[i].x < -0.05 { particles[i].x = 1.05 }
            if particles[i].x >  1.05 { particles[i].x = -0.05 }
            // Recycle from bottom
            if particles[i].y > 1.15 {
                particles[i].y  = CGFloat.random(in: -0.3...0)
                particles[i].x  = CGFloat.random(in: 0...1)
                particles[i].vx = CGFloat.random(in: -0.12...0.12)
                particles[i].vy = CGFloat.random(in: 0.08...0.28)
            }
        }
    }
}

struct CelebrationView: View {
    var totalDuration: String
    var action: () -> Void

    @State private var sim = ConfettiSim()
    @State private var labelScale: CGFloat = 0.4
    @State private var labelOpacity: Double = 0

    var body: some View {
        ZStack {
            // Physics confetti rendered via Canvas (no extra views per particle)
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    for p in sim.particles {
                        let transform = CGAffineTransform(
                            translationX: p.x * size.width,
                            y: p.y * size.height
                        ).rotated(by: p.angle * .pi / 180)
                        let rect = CGRect(
                            x: -p.size / 2, y: -p.size * 0.275,
                            width: p.size, height: p.size * 0.55
                        )
                        let path = Path(roundedRect: rect, cornerRadius: 2)
                            .applying(transform)
                        context.fill(path, with: .color(p.color))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: timeline.date) { _, date in sim.step(date: date) }
            }
            .allowsHitTesting(false)

            // Central message
            VStack(spacing: 16) {
                Text("DONE!")
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: stateAccentColor(.playing).opacity(0.8), radius: 20)
                Text(totalDuration)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.45))
                Button(action: action) {
                    Text("Again")
                        .font(.system(size: 18, weight: .black, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 44)
                        .padding(.vertical, 14)
                        .background(Color.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .scaleEffect(labelScale)
            .opacity(labelOpacity)
        }
        .onAppear {
            sim.spawn()
            sim.startMotion()
            withAnimation(.spring(duration: 0.5, bounce: 0.4)) {
                labelScale = 1.0
                labelOpacity = 1.0
            }
        }
        .onDisappear { sim.stopMotion() }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }
}

// MARK: - Count-in (gap between exercises)

private struct CountInView: View {
    var routine: RoutineModel
    @State private var bounceScale: CGFloat = 1.0

    var body: some View {
        let remaining     = max(0.0, routine.duration - routine.elapsed)
        let timeRemaining = Int(ceil(remaining))
        let showCountdown = timeRemaining >= 1 && timeRemaining <= 2
        let accent = stateAccentColor(.countingIn)
        let curr = routine.enabledExercises[safe: routine.currentExerciseIndex]

        VStack(spacing: 12) {
            Text(curr?.label ?? "")
                .font(.system(size: 28, weight: .black, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
                .lineLimit(2)

            if showCountdown {
                Text("\(timeRemaining)")
                    .font(.system(size: 88, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(accent)
                    .shadow(color: accent.opacity(0.7), radius: 18)
                    .scaleEffect(bounceScale)
            } else {
                Text("Get ready")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.3))
            }
        }
        .padding(.horizontal, 16)
        .onChange(of: timeRemaining) { _, new in
            guard new >= 1 && new <= 2 else { return }
            bounceScale = 1.45
            withAnimation(.spring(duration: 0.35, bounce: 0.65)) { bounceScale = 1.0 }
        }
    }
}

// MARK: - Active exercise

private struct ExerciseView: View {
    var routine: RoutineModel

    var body: some View {
        let curr = routine.enabledExercises[safe: routine.currentExerciseIndex]
        let next = routine.enabledExercises[safe: routine.currentExerciseIndex + 1]
        let timeRemaining = max(0, Int(ceil(routine.duration - routine.elapsed)))
        let accent = stateAccentColor(routine.state)

        VStack(spacing: 4) {
            // Countdown — smooth digit roll
            Text("\(timeRemaining)")
                .font(.system(size: 48, weight: .black, design: .rounded).monospacedDigit())
                .foregroundStyle(accent)
                .shadow(color: accent.opacity(0.55), radius: 10)
                .contentTransition(.numericText(countsDown: true))
                .animation(.spring(duration: 0.25), value: timeRemaining)

            // Exercise name — slides in from below on change
            Text(curr?.label ?? "")
                .font(.system(size: 44, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.4)
                .lineLimit(2)
                .id(routine.currentExerciseIndex)
                .transition(.asymmetric(
                    insertion: .push(from: .bottom),
                    removal:   .push(from: .top)
                ))

        }
        .padding(.horizontal, 16)
    }
}
