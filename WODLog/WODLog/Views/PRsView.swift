import SwiftUI
import SwiftData

struct PRsView: View {
    enum Mode: String, CaseIterable { case lifts = "Lifts", benchmarks = "Named WODs", skills = "Skills" }

    @Query private var lifts: [LiftEntry]
    @Query private var logs: [WorkoutLog]
    @Query private var metrics: [MetricEntry]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @State private var mode: Mode = .lifts
    @State private var addingLift = false
    @State private var addingWorkout = false
    @State private var addingMetric = false

    var body: some View {
        NavigationStack {
            List {
                Picker("View", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                switch mode {
                case .lifts: liftList
                case .benchmarks: benchmarkList
                case .skills: skillList
                }
            }
            .navigationTitle("Personal Records")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Log a lift / old PR", systemImage: "dumbbell") { addingLift = true }
                        Button("Log a named workout", systemImage: "star") { addingWorkout = true }
                        Button("Log a skill / conditioning test", systemImage: "figure.gymnastics") { addingMetric = true }
                    } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $addingLift) { AddLiftView() }
            .sheet(isPresented: $addingWorkout) { LogWorkoutView(wod: nil) }
            .sheet(isPresented: $addingMetric) { AddMetricView() }
        }
    }

    @ViewBuilder private var liftList: some View {
        let summaries = Records.liftSummaries(lifts)
        if summaries.isEmpty {
            Text("No lifts yet. Tap + to enter a lift or your existing PRs.")
                .foregroundStyle(.secondary)
        }
        ForEach(summaries) { s in
            NavigationLink {
                LiftDetailView(liftKey: s.key, title: s.name)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(s.name).font(.headline)
                        Spacer()
                        Text("est. 1RM \(unit.format(s.bestEstimated1RM))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        ForEach([1, 3, 5], id: \.self) { r in
                            if let best = s.best(reps: r) {
                                Tag(text: "\(r)RM \(unit.format(best.weightLb))", systemImage: "trophy.fill", color: .orange)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var skillList: some View {
        let summaries = Records.metricSummaries(metrics)
        if summaries.isEmpty {
            Text("Track max unbroken pull-ups, double-unders, row and run times, holds and more. Tap + → Log a skill.")
                .foregroundStyle(.secondary)
        }
        ForEach(summaries) { s in
            NavigationLink {
                MetricDetailView(metricKey: s.key, title: s.name)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name).font(.headline)
                        Text("\(s.entries.count) logged").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let best = s.best {
                        Tag(text: best.formatted, systemImage: "trophy.fill", color: .orange)
                    }
                }
            }
        }
    }

    @ViewBuilder private var benchmarkList: some View {
        let summaries = Records.benchmarkSummaries(logs)
        if summaries.isEmpty {
            Text("No named workouts yet. They're added automatically when you log a WOD like “Fran” or “Kelly”.")
                .foregroundStyle(.secondary)
        }
        ForEach(summaries) { s in
            NavigationLink {
                BenchmarkDetailView(benchmarkKey: s.key, title: s.name)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(s.name).font(.headline)
                        Spacer()
                        Text("\(s.logs.count)×").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        if let rx = s.bestRx {
                            Tag(text: "Rx \(rx.scoreDescription(unit))", systemImage: "trophy.fill", color: .orange)
                        }
                        if let sc = s.bestScaled {
                            Tag(text: "Scaled \(sc.scoreDescription(unit))", systemImage: "trophy", color: .gray)
                        }
                    }
                }
            }
        }
    }
}

/// Log a standalone lift (open gym, or entering existing PRs).
struct AddLiftView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var allLifts: [LiftEntry]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb

    var presetName: String = ""
    @State private var name = ""
    @State private var reps: Int? = 1
    @State private var weight: Double?
    @State private var date = Date()
    @State private var notes = ""
    @State private var prMessage: String?
    @State private var showPlateCounter = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Lift", selection: $name) {
                        Text("Choose…").tag("")
                        ForEach(suggestions, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Or type a lift name", text: $name)
                        .textInputAutocapitalization(.words)
                    NumberRow(label: "Reps", value: $reps)
                    HStack {
                        Text("Weight")
                        TextField("0", value: $weight, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        Text(unit.rawValue).foregroundStyle(.secondary)
                        Button {
                            showPlateCounter = true
                        } label: {
                            Image(systemName: "circle.grid.cross")
                        }
                        .buttonStyle(.borderless)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
                Section("Notes") {
                    TextField("Optional", text: $notes, axis: .vertical)
                }
            }
            .navigationTitle("Log Lift")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).bold().disabled(!canSave)
                }
            }
            .onAppear { if name.isEmpty { name = presetName } }
            .sheet(isPresented: $showPlateCounter) {
                PlateCounterView(onUse: { weight = $0 })
            }
            .alert("🎉 New PR!", isPresented: Binding(get: { prMessage != nil }, set: { if !$0 { prMessage = nil } })) {
                Button("Let's go") { dismiss() }
            } message: {
                Text(prMessage ?? "")
            }
        }
    }

    private var suggestions: [String] {
        var seen = Set<String>()
        let all = Records.liftSummaries(allLifts).map(\.name) + WODAnalyzer.knownLifts + (name.isEmpty ? [] : [name])
        return all.filter { seen.insert($0.lowercased()).inserted }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && (weight ?? 0) > 0 && (reps ?? 0) > 0
    }

    private func save() {
        guard let w = weight, let r = reps else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let weightLb = unit.toLb(w)
        let message = Records.liftPRMessage(name: trimmed, reps: r, weightLb: weightLb, existing: allLifts, unit: unit)
        context.insert(LiftEntry(date: date, liftName: trimmed, reps: r, weightLb: weightLb, notes: notes))
        try? context.save()
        if let message { prMessage = message } else { dismiss() }
    }
}
