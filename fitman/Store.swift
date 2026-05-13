import SwiftUI
import SwiftData
import Observation

@Observable
@MainActor
final class Store {
    var routines: [RoutineData] = []
    var selectedRoutine: RoutineModel?
    var selectedRoutineData: RoutineData?
    var errorMessage: String?

    private var modelContext: ModelContext
    private var settings: AppSettings

    init(modelContext: ModelContext, settings: AppSettings) {
        self.modelContext = modelContext
        self.settings = settings
        loadRoutines()
    }

    // MARK: - Load

    func loadRoutines() {
        let descriptor = FetchDescriptor<RoutineData>(
            sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.label)]
        )
        routines = (try? modelContext.fetch(descriptor)) ?? []
        // First launch after sortIndex migration: assign sequential indexes
        if routines.count > 1 && routines.allSatisfy({ $0.sortIndex == 0 }) {
            for (i, r) in routines.enumerated() { r.sortIndex = i }
            try? modelContext.save()
        }
        let current = routines.first(where: { $0.isCurrent }) ?? routines.first
        if let current {
            selectRoutine(current)
        }
    }

    func selectRoutine(_ data: RoutineData) {
        selectedRoutine?.stop()
        selectedRoutineData = data
        selectedRoutine = makeRoutineModel(from: data)
    }

    // MARK: - CRUD

    func addRoutine() {
        let ex = ExerciseData(label: "New Exercise", duration: 30, enabled: true, orderIndex: 0)
        let routine = RoutineData(label: "New Routine", gap: Int(settings.gap), exercises: [ex])
        modelContext.insert(routine)
        save()
        loadRoutines()
        selectRoutine(routine)
    }

    func duplicate(_ routine: RoutineData) {
        let exercises = routine.sortedExercises.enumerated().map { i, e in
            ExerciseData(label: e.label, duration: e.duration, enabled: e.enabled, orderIndex: i)
        }
        let copy = RoutineData(label: "\(routine.label) Copy", gap: routine.gap, exercises: exercises)
        copy.sortIndex = (routines.map(\.sortIndex).max() ?? 0) + 1
        modelContext.insert(copy)
        save()
        loadRoutines()
        selectRoutine(copy)
    }

    func moveRoutines(from source: IndexSet, to destination: Int) {
        routines.move(fromOffsets: source, toOffset: destination)
        for (i, r) in routines.enumerated() { r.sortIndex = i }
        save()
    }

    func deleteSelected() {
        guard let data = selectedRoutineData else { return }
        modelContext.delete(data)
        save()
        loadRoutines()
    }

    func resetToDefaults() {
        routines.forEach { modelContext.delete($0) }
        try? modelContext.save()
        seedIfNeeded(context: modelContext)
        loadRoutines()
    }

    // MARK: - Routine editing

    func updateRoutineLabel(_ label: String) {
        guard let data = selectedRoutineData else { return }
        data.label = label
        save()
        refreshSelectedRoutineModel()
    }

    func updateRoutineGap(_ gap: String) {
        guard let data = selectedRoutineData, let g = Int(gap) else { return }
        data.gap = g
        save()
        refreshSelectedRoutineModel()
    }

    // MARK: - Exercise editing

    func addExercise() {
        guard let data = selectedRoutineData else { return }
        let nextIndex = (data.exercises ?? []).count
        let ex = ExerciseData(label: "New Exercise", duration: 30, enabled: true, orderIndex: nextIndex)
        if data.exercises == nil { data.exercises = [] }
        data.exercises?.append(ex)
        save()
        refreshSelectedRoutineModel()
    }

    func removeExercise(_ exercise: ExerciseData) {
        guard let data = selectedRoutineData else { return }
        data.exercises?.removeAll { $0.persistentModelID == exercise.persistentModelID }
        modelContext.delete(exercise)
        reindexExercises(data)
        save()
        refreshSelectedRoutineModel()
    }

    func duplicateExercise(_ exercise: ExerciseData) {
        guard let data = selectedRoutineData else { return }
        let nextIndex = (data.exercises ?? []).count
        let copy = ExerciseData(label: exercise.label, duration: exercise.duration,
                                enabled: exercise.enabled, orderIndex: nextIndex)
        if data.exercises == nil { data.exercises = [] }
        data.exercises?.append(copy)
        save()
        refreshSelectedRoutineModel()
    }

    func updateExerciseLabel(_ label: String, exercise: ExerciseData) {
        guard !label.isEmpty else { return }
        exercise.label = label
        save()
        refreshSelectedRoutineModel()
    }

    func updateExerciseDuration(_ duration: String, exercise: ExerciseData) {
        guard let d = Int(duration) else { return }
        exercise.duration = d
        save()
        refreshSelectedRoutineModel()
    }

    func updateExerciseEnabled(_ enabled: Bool, exercise: ExerciseData) {
        exercise.enabled = enabled
        save()
        refreshSelectedRoutineModel()
    }

    func moveExercises(from source: IndexSet, to destination: Int) {
        guard let data = selectedRoutineData else { return }
        var sorted = data.sortedExercises
        sorted.move(fromOffsets: source, toOffset: destination)
        reindexExercises(sortedList: sorted)
        save()
        refreshSelectedRoutineModel()
    }

    // MARK: - Persistence

    func save() {
        try? modelContext.save()
    }

    // MARK: - Helpers

    private func makeRoutineModel(from data: RoutineData) -> RoutineModel {
        let speaker = Speaker(voiceIdentifier: settings.voiceIdentifier, rate: settings.speechRate)
        let model = RoutineModel(
            routine: data,
            speaker: speaker,
            announcementInterval: settings.announceInterval
        )
        model.playSounds = settings.playSounds
        model.playAnnouncements = settings.playAnnouncements
        model.onComplete = { @MainActor [weak self, weak model] in
            guard let self, let model else { return }
            self.logWorkoutCompletion(model)
        }
        return model
    }

    private func logWorkoutCompletion(_ model: RoutineModel) {
        let count = model.enabledExercises.count
        let totalSeconds = model.enabledExercises.reduce(0) { $0 + $1.duration }
            + max(0, count - 1) * Int(model.durationBetween)
        let log = WorkoutLog(
            date: Date(),
            routineLabel: model.routine.label,
            exerciseCount: count,
            totalSeconds: totalSeconds
        )
        modelContext.insert(log)
        try? modelContext.save()
    }

    private func refreshSelectedRoutineModel() {
        guard let data = selectedRoutineData else { return }
        selectedRoutine = makeRoutineModel(from: data)
    }

    private func reindexExercises(_ data: RoutineData) {
        reindexExercises(sortedList: data.sortedExercises)
    }

    private func reindexExercises(sortedList: [ExerciseData]) {
        for (i, ex) in sortedList.enumerated() {
            ex.orderIndex = i
        }
    }
}
