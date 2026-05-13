import SwiftUI
import SwiftData

// App root — seeding and Store injection happen here.
struct AppRootView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var settings = AppSettings()
    @State private var store: Store?

    var body: some View {
        Group {
            if let store {
                RootNavigationView(store: store, settings: settings)
                    .environment(
                        \.locale,
                        settings.languageOverride.isEmpty
                            ? .current
                            : Locale(identifier: settings.languageOverride)
                    )
                    .onAppear { SoundEngine.shared.currentTheme = settings.soundTheme }
                    .onChange(of: settings.soundTheme) { SoundEngine.shared.currentTheme = $1 }
            } else {
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .task {
                        seedIfNeeded(context: modelContext)
                        store = Store(modelContext: modelContext, settings: settings)
                    }
            }
        }
    }
}

// MARK: - Root navigation layout

struct RootNavigationView: View {
    var store: Store
    var settings: AppSettings

    @State private var selectedRoutineID: PersistentIdentifier?
    @State private var editingRoutine: RoutineData?

    var body: some View {
#if os(iOS)
        iOSRootView(store: store, settings: settings, editingRoutine: $editingRoutine)
#else
        macOSRootView(store: store, settings: settings, editingRoutine: $editingRoutine)
#endif
    }
}

// MARK: - iOS layout

private struct iOSRootView: View {
    var store: Store
    var settings: AppSettings
    @Binding var editingRoutine: RoutineData?
    @State private var path = NavigationPath()

    private var activeModel: RoutineModel? {
        guard let m = store.selectedRoutine,
              m.state != .stopped, m.state != .finished else { return nil }
        return m
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                RoutineListView(store: store, settings: settings)

                // Mini now-playing bar — only when on the list with an active session
                if path.isEmpty, let model = activeModel,
                   let data = store.selectedRoutineData {
                    NowPlayingBar(model: model) {
                        path.append(data)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(1)
                }
            }
            .navigationDestination(for: RoutineData.self) { routine in
                WorkoutView(store: store, routine: routine, settings: settings)
            }
            .sheet(item: $editingRoutine) { routine in
                NavigationStack {
                    EditRoutineView(store: store, routine: routine, settings: settings)
                }
            }
        }
        .animation(.spring(duration: 0.35), value: activeModel != nil)
    }
}

// MARK: - Now-playing mini bar

private struct NowPlayingBar: View {
    var model: RoutineModel
    var onTap: () -> Void

    private var accent: Color { stateAccentColor(model.state) }

    var body: some View {
        let exercise = model.enabledExercises[safe: model.currentExerciseIndex]
        let progress = model.duration > 0 ? min(model.elapsed / model.duration, 1.0) : 0.0
        let isPlaying = model.state == .playing || model.state == .countingIn

        VStack(spacing: 0) {
            // Thin progress line at the top
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.08))
                    Rectangle().fill(accent)
                        .frame(width: geo.size.width * CGFloat(progress))
                }
            }
            .frame(height: 2)

            HStack(spacing: 14) {
                Circle()
                    .fill(accent)
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.routine.label)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(exercise?.label ?? (model.state == .countingIn ? "Get ready…" : ""))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                }

                Spacer()

                Text("\(model.currentExerciseIndex + 1)/\(model.enabledExercises.count)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.38))

                Button {
                    model.togglePause()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(accent)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.ultraThinMaterial)
        .background(Color.black.opacity(0.6))
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }
}

// MARK: - macOS layout

private struct macOSRootView: View {
    var store: Store
    var settings: AppSettings
    @Binding var editingRoutine: RoutineData?

    var body: some View {
        NavigationSplitView {
            RoutineListView(store: store, settings: settings)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220)
        } detail: {
            if let model = store.selectedRoutine {
                WorkoutView(store: store, routine: store.selectedRoutineData!, settings: settings)
                    .toolbar {
                        ToolbarItem(placement: .automatic) {
                            Button { editingRoutine = store.selectedRoutineData } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                        }
                    }
            } else {
                Text("Select a routine")
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(item: $editingRoutine) { routine in
            NavigationStack {
                EditRoutineView(store: store, routine: routine, settings: settings)
            }
            .frame(minWidth: 500, minHeight: 400)
        }
    }
}

