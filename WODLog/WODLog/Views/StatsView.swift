import SwiftUI
import SwiftData
import Charts
import UniformTypeIdentifiers

struct StatsView: View {
    @Query(sort: \WorkoutLog.date) private var logs: [WorkoutLog]
    @Query(sort: \LiftEntry.date) private var lifts: [LiftEntry]
    @Query(sort: \MetricEntry.date) private var metrics: [MetricEntry]
    @Environment(\.modelContext) private var context
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @AppStorage(HealthSync.enabledKey) private var healthEnabled = false
    @AppStorage(HealthSync.classMinutesKey) private var classMinutes = 60
    @State private var exportURL: URL?
    @State private var backupURL: URL?
    @State private var exportError: String?
    @State private var showImporter = false
    @State private var restoreMessage: String?
    @State private var showPlates = false
    @State private var showPlateCounter = false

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

                let efforts = Records.weeklyEffort(logs)
                if efforts.contains(where: { $0.average != nil }) {
                    Section("Average effort (RPE) per week") {
                        Chart(efforts.filter { $0.average != nil }) { w in
                            LineMark(x: .value("Week", w.weekStart, unit: .weekOfYear), y: .value("RPE", w.average ?? 0))
                                .interpolationMethod(.monotone)
                            PointMark(x: .value("Week", w.weekStart, unit: .weekOfYear), y: .value("RPE", w.average ?? 0))
                        }
                        .chartYScale(domain: 1...10)
                        .frame(height: 160)
                    }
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

                Section("Tools") {
                    Button {
                        showPlates = true
                    } label: {
                        Label("Plate calculator (weight → plates)", systemImage: "circle.grid.cross")
                    }
                    Button {
                        showPlateCounter = true
                    } label: {
                        Label("Plate counter (plates → weight)", systemImage: "plus.forwardslash.minus")
                    }
                }

                Section {
                    Picker("Weight unit", selection: $unit) {
                        ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if HealthSync.isAvailable {
                        Toggle(isOn: $healthEnabled) {
                            Label("Save workouts to Apple Health", systemImage: "heart.fill")
                        }
                        .onChange(of: healthEnabled) { _, on in
                            guard on else { return }
                            Task {
                                let ok = await HealthSync.requestAuthorization()
                                if !ok {
                                    healthEnabled = false
                                    restoreMessage = "Health access wasn't allowed. You can turn it on in the Health app → Sharing → Apps → WOD Log."
                                }
                            }
                        }
                        if healthEnabled {
                            Stepper("Workout length: \(classMinutes) min", value: $classMinutes, in: 10...180, step: 5)
                        }
                    }
                } header: {
                    Text("Settings")
                } footer: {
                    if healthEnabled {
                        Text("Each logged workout is saved to Health as a Cross Training workout of this length. Leave this off if your Apple Watch already records your classes, or they'll count twice.")
                    }
                }

                Section {
                    if let backupURL {
                        ShareLink(item: backupURL) {
                            Label("Back up all data", systemImage: "externaldrive.badge.icloud")
                        }
                    }
                    Button {
                        showImporter = true
                    } label: {
                        Label("Restore from backup", systemImage: "arrow.counterclockwise.icloud")
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Export to spreadsheet (CSV)", systemImage: "tablecells")
                        }
                    }
                    if let exportError {
                        Text(exportError).foregroundStyle(.red)
                    }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Back up saves one file. Choose “Save to Files” and put it in iCloud Drive. Restore adds anything from a backup that isn't already in the app, so it's safe to run more than once.")
                }
            }
            .navigationTitle("Progress")
            .task(id: "\(logs.count)-\(lifts.count)-\(metrics.count)-\(unit.rawValue)") {
                do {
                    exportURL = try Records.writeCSV(logs: logs, lifts: lifts, metrics: metrics, unit: unit)
                    backupURL = try Backup.export(logs: logs, lifts: lifts, metrics: metrics)
                } catch {
                    exportError = error.localizedDescription
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    do {
                        let n = try Backup.restore(from: url, into: context)
                        restoreMessage = n == 0 ? "Everything in that backup is already in the app." : "Restored \(n) item\(n == 1 ? "" : "s")."
                    } catch {
                        restoreMessage = "Couldn't read that backup: \(error.localizedDescription)"
                    }
                case .failure(let error):
                    restoreMessage = error.localizedDescription
                }
            }
            .alert("WOD Log", isPresented: Binding(get: { restoreMessage != nil }, set: { if !$0 { restoreMessage = nil } })) {
                Button("OK") { restoreMessage = nil }
            } message: {
                Text(restoreMessage ?? "")
            }
            .sheet(isPresented: $showPlateCounter) { PlateCounterView() }
            .sheet(isPresented: $showPlates) {
                PlateCalculatorView(target: unit == .lb ? 135 : 60)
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
