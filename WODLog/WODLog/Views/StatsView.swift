import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query(sort: \WorkoutLog.date) private var logs: [WorkoutLog]
    @Query(sort: \LiftEntry.date) private var lifts: [LiftEntry]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @State private var exportURL: URL?
    @State private var exportError: String?

    var body: some View {
        let dates = Records.activityDates(logs: logs, lifts: lifts)
        let weekly = Records.weeklyCounts(dates)
        let cal = Calendar.current
        let thisMonth = dates.filter { cal.isDate($0, equalTo: Date(), toGranularity: .month) }.count

        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        StatTile(value: "\(dates.count)", label: "Sessions")
                        StatTile(value: "\(thisMonth)", label: "This month")
                        StatTile(value: "\(Records.weekStreak(dates))", label: "Week streak")
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                Section("Sessions per week") {
                    Chart(weekly) { w in
                        BarMark(x: .value("Week", w.weekStart, unit: .weekOfYear), y: .value("Sessions", w.count))
                    }
                    .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
                    .frame(height: 180)
                }

                let summaries = Records.liftSummaries(lifts)
                if !summaries.isEmpty {
                    Section("Lift trends (est. 1RM)") {
                        ForEach(summaries) { s in
                            NavigationLink {
                                LiftDetailView(liftKey: s.key, title: s.name)
                            } label: {
                                LiftTrendRow(summary: s, unit: unit)
                            }
                        }
                    }
                }

                let benchmarks = Records.benchmarkSummaries(logs)
                if !benchmarks.isEmpty {
                    Section("Named workouts") {
                        ForEach(benchmarks) { b in
                            NavigationLink {
                                BenchmarkDetailView(benchmarkKey: b.key, title: b.name)
                            } label: {
                                HStack {
                                    Text(b.name)
                                    Spacer()
                                    Text("\(b.logs.count) logged").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section {
                    Picker("Weight unit", selection: $unit) {
                        ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Export all data (CSV)", systemImage: "square.and.arrow.up")
                        }
                    } else if let exportError {
                        Text(exportError).foregroundStyle(.red)
                    }
                } header: {
                    Text("Settings")
                } footer: {
                    Text("The CSV opens in Numbers, Excel or Google Sheets.")
                }
            }
            .navigationTitle("Progress")
            .task(id: "\(logs.count)-\(lifts.count)-\(unit.rawValue)") {
                do {
                    exportURL = try Records.writeCSV(logs: logs, lifts: lifts, unit: unit)
                } catch {
                    exportError = error.localizedDescription
                }
            }
        }
    }
}

private struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.title.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct LiftTrendRow: View {
    let summary: Records.LiftSummary
    let unit: WeightUnit

    var body: some View {
        let sorted = summary.entries.sorted { $0.date < $1.date }
        HStack {
            VStack(alignment: .leading) {
                Text(summary.name)
                Text(unit.format(summary.bestEstimated1RM)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if sorted.count > 1 {
                Chart(sorted) { e in
                    LineMark(x: .value("Date", e.date), y: .value("1RM", e.estimated1RM))
                        .interpolationMethod(.monotone)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(width: 90, height: 32)
            }
        }
    }
}
