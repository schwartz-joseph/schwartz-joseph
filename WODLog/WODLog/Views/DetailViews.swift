import SwiftUI
import SwiftData
import Charts

// MARK: - Lift detail

struct LiftDetailView: View {
    let liftKey: String
    let title: String

    @Environment(\.modelContext) private var context
    @Query(sort: \LiftEntry.date) private var allLifts: [LiftEntry]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @State private var metricReps = 0   // 0 = estimated 1RM, otherwise a rep count
    @State private var addingLift = false
    @State private var plateTarget: PlateTarget?

    private var entries: [LiftEntry] { allLifts.filter { $0.key == liftKey } }
    private var summary: Records.LiftSummary { Records.LiftSummary(key: liftKey, name: title, entries: entries) }

    private struct Point: Identifiable {
        let id: UUID
        let date: Date
        let value: Double
    }

    private var points: [Point] {
        entries
            .filter { metricReps == 0 || $0.reps == metricReps }
            .map { Point(id: $0.id, date: $0.date, value: unit.fromLb(metricReps == 0 ? $0.estimated1RM : $0.weightLb)) }
    }

    var body: some View {
        List {
            Section("Rep maxes") {
                ForEach(summary.repCounts, id: \.self) { r in
                    if let best = summary.best(reps: r) {
                        HStack {
                            Text("\(r)RM").bold().frame(width: 50, alignment: .leading)
                            Text(unit.format(best.weightLb))
                            Spacer()
                            Text(best.date, format: .dateTime.month(.abbreviated).day().year(.twoDigits))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                HStack {
                    Text("Est. 1RM").bold()
                    Spacer()
                    Text(unit.format(summary.bestEstimated1RM))
                }
            }

            Section("Progress") {
                Picker("Show", selection: $metricReps) {
                    Text("Est. 1RM").tag(0)
                    ForEach(summary.repCounts, id: \.self) { Text("\($0)RM").tag($0) }
                }
                if points.count < 2 {
                    Text("Log this lift a couple more times to see a trend.").foregroundStyle(.secondary)
                }
                if !points.isEmpty {
                    Chart(points) { p in
                        LineMark(x: .value("Date", p.date), y: .value(unit.rawValue, p.value))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Date", p.date), y: .value(unit.rawValue, p.value))
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 220)
                }
            }

            Section {
                let base = summary.bestEstimated1RM
                ForEach([95, 90, 85, 80, 75, 70, 65, 60, 50], id: \.self) { pct in
                    Button {
                        plateTarget = PlateTarget(weight: (unit.fromLb(base * Double(pct) / 100) / (unit == .lb ? 5 : 2.5)).rounded() * (unit == .lb ? 5 : 2.5))
                    } label: {
                        HStack {
                            Text("\(pct)%")
                            Spacer()
                            Text(unit.format(base * Double(pct) / 100)).monospacedDigit()
                            Image(systemName: "circle.grid.cross").foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
            } header: {
                Text("Percentages")
            } footer: {
                Text("Based on your best estimated 1RM. Tap a row for plates.")
            }

            Section("All entries") {
                ForEach(Array(entries.reversed())) { e in
                    HStack {
                        Text("\(e.reps) × \(unit.format(e.weightLb))")
                        Spacer()
                        Text(e.date, format: .dateTime.month(.abbreviated).day().year(.twoDigits))
                            .foregroundStyle(.secondary)
                    }
                }
                .onDelete { offsets in
                    let items = Array(entries.reversed())
                    offsets.forEach { context.delete(items[$0]) }
                    try? context.save()
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            Button { addingLift = true } label: { Image(systemName: "plus") }
        }
        .sheet(isPresented: $addingLift) { AddLiftView(presetName: title) }
        .sheet(item: $plateTarget) { PlateCalculatorView(target: $0.weight) }
    }
}

// MARK: - Named workout detail

struct BenchmarkDetailView: View {
    let benchmarkKey: String
    let title: String

    @Query(sort: \WorkoutLog.date) private var allLogs: [WorkoutLog]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @State private var editing: WorkoutLog?

    private var logs: [WorkoutLog] { allLogs.filter { $0.benchmarkKey == benchmarkKey } }
    private var summary: Records.BenchmarkSummary { Records.BenchmarkSummary(key: benchmarkKey, name: title, logs: logs) }

    /// The score type used most for this workout; charts only plot that type.
    private var mainType: ScoreType {
        Dictionary(grouping: logs, by: \.scoreType).max(by: { $0.value.count < $1.value.count })?.key ?? .other
    }

    private var yLabel: String {
        switch mainType {
        case .time: return "Minutes"
        case .roundsReps: return "Rounds"
        case .load: return unit.rawValue
        case .reps: return "Reps"
        case .other: return ""
        }
    }

    private func plotValue(_ log: WorkoutLog) -> Double? {
        guard let v = log.chartValue else { return nil }
        return mainType == .load ? unit.fromLb(v) : v
    }

    var body: some View {
        List {
            Section("Bests") {
                HStack {
                    Text("Rx").bold()
                    Spacer()
                    Text(summary.bestRx?.scoreDescription(unit) ?? "—")
                }
                HStack {
                    Text("Scaled").bold()
                    Spacer()
                    Text(summary.bestScaled?.scoreDescription(unit) ?? "—")
                }
            }

            let plotted = logs.filter { $0.scoreType == mainType && plotValue($0) != nil }
            if !plotted.isEmpty {
                Section {
                    Chart(plotted) { log in
                        PointMark(x: .value("Date", log.date), y: .value(yLabel, plotValue(log) ?? 0))
                            .foregroundStyle(by: .value("Division", log.isRx ? "Rx" : "Scaled"))
                            .symbolSize(80)
                        LineMark(x: .value("Date", log.date), y: .value(yLabel, plotValue(log) ?? 0))
                            .foregroundStyle(by: .value("Division", log.isRx ? "Rx" : "Scaled"))
                    }
                    .chartYScale(domain: .automatic(includesZero: false, reversed: mainType == .time))
                    .chartYAxisLabel(yLabel)
                    .frame(height: 220)
                } header: {
                    Text("Progress")
                } footer: {
                    if mainType == .time { Text("Faster times plot higher.") }
                }
            }

            Section("History") {
                ForEach(Array(logs.reversed())) { log in
                    Button { editing = log } label: { WorkoutRow(log: log, unit: unit) }
                        .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(title)
        .sheet(item: $editing) { log in LogWorkoutView(wod: nil, existing: log) }
    }
}
