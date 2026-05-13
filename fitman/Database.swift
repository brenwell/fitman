import Foundation
import SwiftData

// MARK: - SwiftData Models
// CloudKit rules: all attributes need default values; all relationships must be
// optional and have an inverse.

@Model
final class ExerciseData {
    var label: String = ""
    var duration: Int = 30
    var enabled: Bool = true
    var orderIndex: Int = 0
    // Inverse of RoutineData.exercises — required by CloudKit
    var routine: RoutineData?

    init(label: String, duration: Int, enabled: Bool, orderIndex: Int = 0) {
        self.label = label
        self.duration = duration
        self.enabled = enabled
        self.orderIndex = orderIndex
    }
}

@Model
final class RoutineData {
    var label: String = ""
    var gap: Int = 6
    var isCurrent: Bool = false
    var sortIndex: Int = 0
    // Optional + inverse reference satisfies CloudKit requirements
    @Relationship(deleteRule: .cascade, inverse: \ExerciseData.routine)
    var exercises: [ExerciseData]? = []

    init(label: String, gap: Int, isCurrent: Bool = false, exercises: [ExerciseData] = []) {
        self.label = label
        self.gap = gap
        self.isCurrent = isCurrent
        self.exercises = exercises
    }

    var sortedExercises: [ExerciseData] {
        (exercises ?? []).sorted { $0.orderIndex < $1.orderIndex }
    }
}

// MARK: - In-memory value types (used by RoutineModel / workout logic)

struct Exercise: Identifiable {
    let id: UUID
    var label: String
    var duration: Int
    var enabled: Bool
}

typealias Exercises = [Exercise]

// MARK: - Conversion helpers

extension RoutineData {
    func toExercises() -> Exercises {
        sortedExercises.map {
            Exercise(id: UUID(), label: $0.label, duration: $0.duration, enabled: $0.enabled)
        }
    }

    var totalDurationString: String {
        let enabled = toExercises().filter(\.enabled)
        return calculateTotalDuration(exercises: enabled, gap: gap)
    }
}

// MARK: - Legacy JSON persistence (for migration from old database.json)

struct PersistedExercise: Codable {
    var label: String
    var duration: Int
    var enabled: Bool
}

struct PersistedRoutine: Codable {
    var label: String
    var gap: Int
    var exercises: [PersistedExercise]
}

struct PersistedDatabase: Codable {
    var routines: [PersistedRoutine]
    var modified: String
    var current: Int
}

func loadLegacyDatabase() -> PersistedDatabase? {
    let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    let savedURL = docsDir.appendingPathComponent("database.json")
    guard let data = try? Data(contentsOf: savedURL),
          let db = try? JSONDecoder().decode(PersistedDatabase.self, from: data) else {
        return nil
    }
    return db
}

func deleteLegacyDatabase() {
    let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    let savedURL = docsDir.appendingPathComponent("database.json")
    try? FileManager.default.removeItem(at: savedURL)
}

// MARK: - Workout history

@Model
final class WorkoutLog {
    var date: Date = Date()
    var routineLabel: String = ""
    var exerciseCount: Int = 0
    var totalSeconds: Int = 0

    init(date: Date, routineLabel: String, exerciseCount: Int, totalSeconds: Int) {
        self.date = date
        self.routineLabel = routineLabel
        self.exerciseCount = exerciseCount
        self.totalSeconds = totalSeconds
    }
}


// MARK: - In-memory value types (used by RoutineModel / workout logic)

