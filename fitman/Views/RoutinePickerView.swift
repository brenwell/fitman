import SwiftUI

// Cycling palette for the per-routine accent strips
private let routinePalette: [Color] = [
    Color(red: 1.0,  green: 0.28, blue: 0.02),  // orange
    Color(red: 0.75, green: 1.0,  blue: 0.0),   // lime
    Color(red: 0.0,  green: 0.85, blue: 1.0),   // cyan
    Color(red: 1.0,  green: 0.20, blue: 0.50),  // hot pink
    Color(red: 1.0,  green: 0.70, blue: 0.0),   // amber
    Color(red: 0.60, green: 0.30, blue: 1.0),   // violet
]

struct RoutineListView: View {
    var store: Store
    var settings: AppSettings
    @State private var editingRoutine: RoutineData?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            List(selection: Binding(
                get: { store.selectedRoutineData?.persistentModelID },
                set: { id in
                    if let id, let found = store.routines.first(where: { $0.persistentModelID == id }) {
                        store.selectRoutine(found)
                    }
                }
            )) {
                ForEach(store.routines) { routine in
                    let idx = store.routines.firstIndex(where: { $0.persistentModelID == routine.persistentModelID }) ?? 0
                    let accent = routinePalette[idx % routinePalette.count]
                    let count  = routine.exercises?.filter(\.enabled).count ?? 0

                    NavigationLink(value: routine) {
                        HStack(spacing: 0) {
                            // Left accent strip
                            RoundedRectangle(cornerRadius: 3)
                                .fill(accent)
                                .frame(width: 4, height: 42)
                                .padding(.leading, 4)
                                .padding(.trailing, 14)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(routine.label)
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                let exerciseLabel = count == 1 ? "1 exercise" : "\(count) exercises"
                                HStack(spacing: 6) {
                                    Text(exerciseLabel)
                                    Text("·")
                                    Text(routine.totalDurationString)
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.38))
                            }

                            Spacer()
                        }
                        .padding(.vertical, 10)
                    }
                    .listRowBackground(Color.white.opacity(0.05))
                    .listRowSeparatorTint(Color.white.opacity(0.07))
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            store.selectRoutine(routine)
                            store.deleteSelected()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        Button {
                            store.duplicate(routine)
                        } label: {
                            Label("Duplicate", systemImage: "doc.on.doc")
                        }
                        .tint(accent)
                    }
                }
                .onMove { store.moveRoutines(from: $0, to: $1) }
            }
            .scrollContentBackground(.hidden)
        }
        .preferredColorScheme(.dark)
        .navigationTitle("Routines")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .toolbarColorScheme(.dark)
        .toolbar {
#if os(iOS)
            ToolbarItem(placement: .principal) {
                Text("Routines")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
#endif
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { store.addRoutine() } label: {
                        Label("New Routine", systemImage: "plus")
                    }
                    Divider()
                    NavigationLink {
                        HistoryView()
                    } label: {
                        Label("History", systemImage: "calendar")
                    }
                    NavigationLink {
                        SettingsView(settings: settings, store: store)
                    } label: {
                        Label("Settings", systemImage: "gear")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
            }
        }
        .sheet(item: $editingRoutine) { routine in
            NavigationStack {
                EditRoutineView(store: store, routine: routine, settings: settings)
            }
        }
    }
}
