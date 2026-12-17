import SwiftUI
import SwiftData

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutLog.date, order: .reverse) private var logs: [WorkoutLog]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @State private var editing: WorkoutLog?
    @State private var search = ""

    /// Keywords across all logs, most used first.
    private var allKeywords: [String] {
        var counts: [String: (name: String, count: Int)] = [:]
        for k in logs.flatMap(\.keywords) {
            counts[k.lowercased(), default: (k, 0)].count += 1
        }
        return counts.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }.map(\.name)
    }

    private var filtered: [WorkoutLog] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return logs }
        // An exact keyword (e.g. tapped chip "Row") matches by keyword only, so "Ring Row" workouts don't show up.
        if allKeywords.contains(where: { $0.caseInsensitiveCompare(q) == .orderedSame }) {
            return logs.filter { $0.keywords.contains { $0.caseInsensitiveCompare(q) == .orderedSame } }
        }
        return logs.filter {
            $0.title.localizedCaseInsensitiveContains(q)
                || $0.wodText.localizedCaseInsensitiveContains(q)
                || ($0.benchmarkName ?? "").localizedCaseInsensitiveContains(q)
                || $0.notes.localizedCaseInsensitiveContains(q)
                || $0.scaledNotes.localizedCaseInsensitiveContains(q)
                || $0.keywords.contains { $0.localizedCaseInsensitiveContains(q) }
                || (q.caseInsensitiveCompare("rx") == .orderedSame && $0.isRx)
                || (q.caseInsensitiveCompare("scaled") == .orderedSame && !$0.isRx)
        }
    }

    private var suggestions: [String] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let matches = q.isEmpty ? allKeywords : allKeywords.filter { $0.localizedCaseInsensitiveContains(q) }
        return Array(matches.prefix(8))
    }

    var body: some View {
        NavigationStack {
            Group {
                if logs.isEmpty {
                    ContentUnavailableView("No workouts yet", systemImage: "figure.run",
                                           description: Text("Log today's WOD from the WOD tab."))
                } else {
                    List {
                        if !allKeywords.isEmpty {
                            keywordChips
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                        }
                        if filtered.isEmpty {
                            Text("No workouts match “\(search)”.").foregroundStyle(.secondary)
                        }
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
                    .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                                prompt: "Search workouts, movements, notes")
                    .searchSuggestions {
                        ForEach(suggestions, id: \.self) { k in
                            Label(k, systemImage: "tag").searchCompletion(k)
                        }
                    }
                }
            }
            .navigationTitle("History")
            .sheet(item: $editing) { log in LogWorkoutView(wod: nil, existing: log) }
            .task {
                // Workouts logged before keywords existed get them now.
                var changed = false
                for log in logs where log.keywords.isEmpty {
                    log.refreshKeywords()
                    changed = changed || !log.keywords.isEmpty
                }
                if changed { try? context.save() }
            }
        }
    }

    private var keywordChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(allKeywords.prefix(15)), id: \.self) { k in
                    let selected = k.caseInsensitiveCompare(search) == .orderedSame
                    Button {
                        search = selected ? "" : k
                    } label: {
                        Text(k)
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(selected ? Color.accentColor : Color.secondary.opacity(0.15), in: Capsule())
                            .foregroundStyle(selected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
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
                if let e = log.effort {
                    Text("RPE \(e)")
                        .font(.caption.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(LogWorkoutView.effortColor(e).opacity(0.25), in: Capsule())
                }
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
            if !log.keywords.isEmpty {
                Text(log.keywords.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .lineLimit(1)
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
