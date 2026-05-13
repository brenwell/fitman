import SwiftUI

// MARK: - Shared accent colour — all workout views key off this

func stateAccentColor(_ state: RoutineState) -> Color {
    switch state {
    case .playing:    return Color(red: 0.0,  green: 0.90, blue: 0.30)  // electric green
    case .countingIn: return Color(red: 1.0,  green: 0.92, blue: 0.0)   // yellow
    case .paused:     return Color(red: 0.0,  green: 0.85, blue: 1.0)   // cyan
    default:          return Color(red: 0.0,  green: 0.90, blue: 0.30)  // green (initial = ready to go)
    }
}

struct ProgressCircleView: View {
    var routine: RoutineModel
    @State private var glowPulse: Double = 0

    var body: some View {
        let strokeWidth: CGFloat = 26
        let progress = routine.duration > 0
            ? CGFloat(routine.elapsed / routine.duration)
            : 0
        let color = stateAccentColor(routine.state)

        ZStack {
            // Track ring
            Circle()
                .stroke(Color.white.opacity(0.07), lineWidth: strokeWidth)

            // Soft breathing glow behind the arc (blurred, wider)
            // .drawingGroup() flattens into a single Metal texture before blurring,
            // avoiding a per-frame off-screen render pass on the trimmed arc path.
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: strokeWidth + 20, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .drawingGroup()
                .blur(radius: 18 + CGFloat(glowPulse) * 10)
                .opacity(0.35 + glowPulse * 0.15)
                .animation(.linear(duration: 1.0 / 60.0), value: progress)

            // Crisp progress arc on top
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1.0 / 60.0), value: progress)
                .animation(.easeInOut(duration: 0.4), value: color)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                glowPulse = 1
            }
        }
    }
}
