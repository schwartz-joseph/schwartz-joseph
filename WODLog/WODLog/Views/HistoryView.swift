import SwiftUI
import SwiftData

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutLog.date, order: .reverse) private var logs: [WorkoutLog]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @State private var editing: WorkoutLog?
    @State private var search = ""

    private var filtered: [WorkoutLog] {
        guard !search.isEmpty else { return logs }
        return logs.filter {
            $0.title.localizedCaseInsensitiveContains(search)
                || $0.wodText.localizedCaseInsensitiveContains(search)
                || ($0.benchmarkName ?? "").localizedCaseInsensitiveContains(search)
                || $0.notes.localizedCaseInsensitiveContains(search)
                || $0.scaledNotes.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if logs.isEmpty {
                    ContentUnavailableView("No workouts yet", systemImage: "figure.run",
                                           description: Text("Log today's WOD from the WOD tab."))
                } else {
                    List {
                        ForEach(filtered) { log in
                            Button { editing = log } label: { WorkoutRow(log: log, unit: unit) }
                                .buttonStyle(.plain)
                        }
                        .onDelete { offsets in
                            let items = filtered
                            offsets.forEach { context.delete(items[$0]) }
                            try? context.save()
                        }
                    }
                    .searchable(text: $search, prompt: "Search workouts, movements, notes")
                }
            }
            .navigationTitle("History")
            .sheet(item: $editing) { log in LogWorkoutView(wod: nil, existing: log) }
        }
    }
}

struct WorkoutRow: View {
    let log: WorkoutLog
    let unit: WeightUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(log.benchmarkName ?? log.title).font(.headline)
                Spacer()
                Text(log.date, format: .dateTime.month(.abbreviated).day().year(.twoDigits))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                let score = log.scoreDescription(unit)
                if !score.isEmpty { Text(score).font(.subheadline.bold()) }
                Text(log.isRx ? "Rx" : "Scaled")
                    .font(.caption.bold())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((log.isRx ? Color.green : Color.gray).opacity(0.2), in: Capsule())
            }
            if !log.lifts.isEmpty {
                Text(log.lifts.sorted { $0.date < $1.date }
                        .map { "\($0.liftName) \($0.reps)×\(unit.format($0.weightLb))" }
                        .joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !log.isRx && !log.scaledNotes.isEmpty {
                Text("Scaled: \(log.scaledNotes)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if !log.notes.isEmpty {
                Text(log.notes).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .contentShape(Rectangle())
    }
}
