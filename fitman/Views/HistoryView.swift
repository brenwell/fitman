import SwiftUI
import SwiftData

struct HistoryView: View {
    @Query(sort: \WorkoutLog.date, order: .reverse) private var logs: [WorkoutLog]
    @State private var displayedMonth = Date()
    @State private var selectedDay: DateComponents?

    private let calendar = Calendar.current
    private let accent = Color(red: 0.0, green: 0.90, blue: 0.30)

    private var monthLogs: [WorkoutLog] {
        logs.filter { calendar.isDate($0.date, equalTo: displayedMonth, toGranularity: .month) }
    }

    private var selectedLogs: [WorkoutLog] {
        guard let day = selectedDay, let date = calendar.date(from: day) else { return monthLogs }
        return logs.filter { calendar.isDate($0.date, inSameDayAs: date) }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if logs.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 20) {
                        monthNavigation
                        calendarGrid
                        Divider()
                            .background(Color.white.opacity(0.08))
                        logList
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 40)
                }
            }
        }
        .preferredColorScheme(.dark)
        .navigationTitle("History")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("History")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
#endif
        .toolbarColorScheme(.dark)
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(.white.opacity(0.18))
            Text("No workouts yet")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.35))
            Text("Complete a routine to see your history here")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.2))
                .multilineTextAlignment(.center)
        }
        .padding(40)
    }

    // MARK: - Month navigation

    private var monthNavigation: some View {
        HStack {
            Button {
                displayedMonth = calendar.date(byAdding: .month, value: -1, to: displayedMonth) ?? displayedMonth
                selectedDay = nil
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)

            Spacer()

            Text(displayedMonth, format: .dateTime.month(.wide).year())
                .font(.system(size: 18, weight: .black, design: .rounded))
                .foregroundStyle(.white)

            Spacer()

            Button {
                let next = calendar.date(byAdding: .month, value: 1, to: displayedMonth) ?? displayedMonth
                if calendar.compare(next, to: Date(), toGranularity: .month) != .orderedDescending {
                    displayedMonth = next
                    selectedDay = nil
                }
            } label: {
                let canAdvance = {
                    let next = calendar.date(byAdding: .month, value: 1, to: displayedMonth) ?? displayedMonth
                    return calendar.compare(next, to: Date(), toGranularity: .month) != .orderedDescending
                }()
                Image(systemName: "chevron.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(canAdvance ? .white.opacity(0.6) : .white.opacity(0.15))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Calendar grid

    private var calendarGrid: some View {
        let days = calendarDays()
        let dayNames = ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]

        return VStack(spacing: 6) {
            // Day-of-week header
            HStack(spacing: 0) {
                ForEach(dayNames, id: \.self) { name in
                    Text(name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.22))
                        .frame(maxWidth: .infinity)
                }
            }

            // Day cells
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7),
                spacing: 4
            ) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    HistoryDayCell(
                        day: day,
                        calendar: calendar,
                        displayedMonth: displayedMonth,
                        logs: logs,
                        isSelected: selectedDay == day,
                        accent: accent
                    ) {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            selectedDay = (selectedDay == day) ? nil : day
                        }
                    }
                }
            }
        }
    }

    private func calendarDays() -> [DateComponents] {
        var result: [DateComponents] = []
        guard let monthStart = calendar.date(
            from: calendar.dateComponents([.year, .month], from: displayedMonth)
        ) else { return result }

        let leadingBlanks = calendar.component(.weekday, from: monthStart) - 1
        let daysInMonth   = calendar.range(of: .day, in: .month, for: displayedMonth)?.count ?? 0

        for _ in 0..<leadingBlanks { result.append(DateComponents()) }

        let year  = calendar.component(.year,  from: displayedMonth)
        let month = calendar.component(.month, from: displayedMonth)
        for day in 1...daysInMonth {
            var dc = DateComponents()
            dc.year  = year
            dc.month = month
            dc.day   = day
            result.append(dc)
        }
        return result
    }

    // MARK: - Log list

    private var logList: some View {
        VStack(alignment: .leading, spacing: 10) {
            let listLogs = selectedDay != nil ? selectedLogs : monthLogs

            if listLogs.isEmpty {
                Text(selectedDay != nil ? "No workouts on this day" : "No workouts this month")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.28))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                ForEach(listLogs) { log in
                    WorkoutLogRow(log: log, accent: accent)
                }
            }
        }
    }
}

// MARK: - Day cell

private struct HistoryDayCell: View {
    let day: DateComponents
    let calendar: Calendar
    let displayedMonth: Date
    let logs: [WorkoutLog]
    let isSelected: Bool
    let accent: Color
    let onTap: () -> Void

    private var date: Date? {
        guard day.day != nil else { return nil }
        return calendar.date(from: day)
    }

    private var workoutCount: Int {
        guard let d = date else { return 0 }
        return logs.filter { calendar.isDate($0.date, inSameDayAs: d) }.count
    }

    var body: some View {
        if let d = date {
            let count = workoutCount
            let inMonth = calendar.isDate(d, equalTo: displayedMonth, toGranularity: .month)
            let isToday = calendar.isDateInToday(d)

            Button(action: onTap) {
                ZStack {
                    if isSelected {
                        Circle().strokeBorder(accent, lineWidth: 2)
                    } else if isToday {
                        Circle().fill(Color.white.opacity(0.09))
                    }

                    VStack(spacing: 2) {
                        Text("\(day.day!)")
                            .font(.system(size: 14, weight: isToday ? .black : .regular))
                            .foregroundStyle(
                                inMonth
                                    ? (isToday ? .white : .white.opacity(0.75))
                                    : .white.opacity(0.18)
                            )

                        if count > 0 {
                            HStack(spacing: 2) {
                                ForEach(0..<min(count, 3), id: \.self) { _ in
                                    Circle()
                                        .fill(accent)
                                        .frame(width: 4, height: 4)
                                }
                            }
                        } else {
                            Color.clear.frame(height: 6)
                        }
                    }
                }
                .frame(height: 44)
            }
            .buttonStyle(.plain)
        } else {
            Color.clear.frame(height: 44)
        }
    }
}

// MARK: - Log row

private struct WorkoutLogRow: View {
    let log: WorkoutLog
    let accent: Color

    private var durationString: String {
        let s = log.totalSeconds
        return s < 3600
            ? String(format: "%d:%02d", s / 60, s % 60)
            : String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(log.date, format: .dateTime.hour().minute())
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.35))
                Text(log.date, format: .dateTime.weekday(.abbreviated))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.2))
            }
            .frame(width: 50, alignment: .trailing)

            RoundedRectangle(cornerRadius: 2)
                .fill(accent)
                .frame(width: 3, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text(log.routineLabel)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                HStack(spacing: 10) {
                    Label("\(log.exerciseCount) exercises", systemImage: "figure.run")
                    Label(durationString, systemImage: "clock")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
                .labelStyle(.titleAndIcon)
            }

            Spacer()
        }
        .padding(12)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
