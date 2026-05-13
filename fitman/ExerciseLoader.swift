import Foundation
import SwiftData

// Increment this when routines.json changes and you want to force a reseed
// (existing data is wiped and replaced from the bundle).
private let seedVersion = 2

// Seed the model container from the bundled routines.json on first launch,
// and auto-migrate any legacy database.json saved by the old macOS app.
@MainActor
func seedIfNeeded(context: ModelContext) {
    let storedVersion = UserDefaults.standard.integer(forKey: "seedVersion")
    let descriptor = FetchDescriptor<RoutineData>()
    let existing = (try? context.fetch(descriptor)) ?? []

    // First ever launch — also check for legacy migration
    if existing.isEmpty {
        if let legacy = loadLegacyDatabase() {
            importPersistedDatabase(legacy, into: context)
            deleteLegacyDatabase()
            UserDefaults.standard.set(seedVersion, forKey: "seedVersion")
            return
        }
        importFromBundle(into: context)
        return
    }

    // Reseed when version bumped (developer-triggered)
    if storedVersion < seedVersion {
        existing.forEach { context.delete($0) }
        try? context.save()
        importFromBundle(into: context)
    }
}

private func importFromBundle(into context: ModelContext) {
    guard let url = Bundle.main.url(forResource: "routines", withExtension: "json"),
          let data = try? Data(contentsOf: url),
          let db = try? JSONDecoder().decode(PersistedDatabase.self, from: data) else {
        return
    }
    importPersistedDatabase(db, into: context)
    UserDefaults.standard.set(seedVersion, forKey: "seedVersion")
}

private func importPersistedDatabase(_ db: PersistedDatabase, into context: ModelContext) {
    for (index, pr) in db.routines.enumerated() {
        let exercises = pr.exercises.enumerated().map { i, pe in
            ExerciseData(label: pe.label, duration: pe.duration, enabled: pe.enabled, orderIndex: i)
        }
        let routine = RoutineData(
            label: pr.label,
            gap: pr.gap,
            isCurrent: index == db.current,
            exercises: exercises
        )
        context.insert(routine)
    }
    try? context.save()
}
