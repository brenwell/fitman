import SwiftUI
import SwiftData

@main
struct FitmanApp: App {
    let container: ModelContainer

    init() {
        let schema = Schema([RoutineData.self, ExerciseData.self, WorkoutLog.self])
        let config = ModelConfiguration(
            schema: schema,
            cloudKitDatabase: .automatic
        )
        do {
            container = try ModelContainer(for: schema, configurations: config)
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .modelContainer(container)
        }
#if os(macOS)
        .defaultSize(width: 700, height: 500)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
#endif
    }
}
