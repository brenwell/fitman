import SwiftUI

struct EditRoutineView: View {
    var store: Store
    var routine: RoutineData
    var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section(header: FitmanSectionHeader(title: "Routine")) {
                HStack {
                    Text("Name")
                    Spacer()
                    TextField("Routine name", text: Binding(
                        get: { routine.label },
                        set: { store.updateRoutineLabel($0) }
                    ))
                    .multilineTextAlignment(.trailing)
                }
                .fitmanRow()
                HStack {
                    Text("Gap between exercises")
                    Spacer()
                    TextField("seconds", value: Binding(
                        get: { routine.gap },
                        set: { store.updateRoutineGap(String($0)) }
                    ), format: .number)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 60)
                    Text("s")
                        .foregroundStyle(.secondary)
                }
                .fitmanRow()
                Toggle("Play sounds", isOn: Binding(
                    get: { settings.playSounds },
                    set: { settings.playSounds = $0 }
                ))
                .fitmanRow()
                Toggle("Play announcements", isOn: Binding(
                    get: { settings.playAnnouncements },
                    set: { settings.playAnnouncements = $0 }
                ))
                .fitmanRow()
            }

            Section(header: FitmanSectionHeader(title: "Exercises")) {
                ForEach(routine.sortedExercises) { exercise in
                    ExerciseRowView(store: store, exercise: exercise)
                        .fitmanRow()
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                store.removeExercise(exercise)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button {
                                store.duplicateExercise(exercise)
                            } label: {
                                Label("Duplicate", systemImage: "plus.square.on.square")
                            }
                            .tint(.indigo)
                        }
                }
                .onDelete { indexSet in
                    let sorted = routine.sortedExercises
                    indexSet.forEach { store.removeExercise(sorted[$0]) }
                }
                .onMove { store.moveExercises(from: $0, to: $1) }

                Button {
                    store.addExercise()
                } label: {
                    HStack(spacing: 12) {
                        // Match the 32×32 radio button size from ExerciseRowView
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 22))
                            .frame(width: 32, height: 32)
                            .foregroundStyle(stateAccentColor(.playing))
                        Text("Add Exercise")
                            .foregroundStyle(stateAccentColor(.playing))
                    }
                }
                .fitmanRow()
            }
        }
        .fitmanForm()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Edit Routine")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .toolbar {
#if os(iOS)
            ToolbarItem(placement: .principal) {
                Text("Edit Routine")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
#endif
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }
}

// MARK: - Exercise row

private struct ExerciseRowView: View {
    var store: Store
    var exercise: ExerciseData

    var body: some View {
        HStack(spacing: 12) {
            // Glowing circle enable/disable button
            Button {
                store.updateExerciseEnabled(!exercise.enabled, exercise: exercise)
            } label: {
                let color = exercise.enabled
                    ? stateAccentColor(.playing)
                    : Color.white.opacity(0.18)
                ZStack {
                    Circle()
                        .fill(color.opacity(0.15))
                        .frame(width: 32, height: 32)
                    Circle()
                        .strokeBorder(color, lineWidth: 2)
                        .frame(width: 32, height: 32)
                    if exercise.enabled {
                        Circle()
                            .fill(color)
                            .frame(width: 10, height: 10)
                            .shadow(color: color.opacity(0.8), radius: 6)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: exercise.enabled)
            }
            .buttonStyle(.plain)

            TextField("Exercise name", text: Binding(
                get: { exercise.label },
                set: { store.updateExerciseLabel($0, exercise: exercise) }
            ))
            .foregroundStyle(exercise.enabled ? .white : .white.opacity(0.3))

            TextField("s", value: Binding(
                get: { exercise.duration },
                set: { store.updateExerciseDuration(String($0), exercise: exercise) }
            ), format: .number)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 52)
            .foregroundStyle(exercise.enabled ? .white : .white.opacity(0.3))

            Text("s")
                .foregroundStyle(.secondary)
        }
    }
}
