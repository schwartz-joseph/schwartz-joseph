import SwiftUI
import SwiftData
import Charts

/// Log a skill or conditioning test: max unbroken reps, a row/run time, a hold.
struct AddMetricView: View {
    var presetName: String = ""

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var allMetrics: [MetricEntry]

    @State private var name = ""
    @State private var kind: MetricKind = .reps
    @State private var reps: Int?
    @State private var minutes: Int?
    @State private var seconds: Int?
    @State private var date = Date()
    @State private var notes = ""
    @State private var prMessage: String?

    private var suggestions: [String] {
        var seen = Set<String>()
        let used = Records.metricSummaries(allMetrics).map(\.name)
        return (used + MetricCatalog.known.map(\.name) + (name.isEmpty ? [] : [name]))
            .filter { seen.insert($0.lowercased()).inserted }
    }

    private var value: Double? {
        if kind.isTime {
            let total = (minutes ?? 0) * 60 + (seconds ?? 0)
            return total > 0 ? Double(total) : nil
        }
        return reps.flatMap { $0 > 0 ? Double($0) : nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Test", selection: $name) {
                        Text("Choose…").tag("")
                        ForEach(suggestions, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Or type your own (e.g. Max Wall Walks)", text: $name)
                        .textInputAutocapitalization(.words)
                    Picker("Scored as", selection: $kind) {
                        ForEach(MetricKind.allCases) { Text($0.label).tag($0) }
                    }
                }

                Section("Result") {
                    if kind.isTime {
                        HStack {
                            TextField("min", value: $minutes, format: .number)
                                .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            Text(":")
                            TextField("sec", value: $seconds, format: .number)
                                .keyboardType(.numberPad)
                            Text("min : sec").foregroundStyle(.secondary)
                        }
                    } else {
                        NumberRow(label: "Reps", value: $reps)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }

                Section("Notes") {
                    TextField("Optional", text: $notes, axis: .vertical)
                }
            }
            .navigationTitle("Log Skill / Test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).bold()
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || value == nil)
                }
            }
            .onAppear { if name.isEmpty { name = presetName } }
            .onChange(of: name) { _, new in
                // Known tests set their own scoring; custom ones keep whatever was picked.
                if let k = MetricCatalog.kind(for: new) ?? Records.metricSummaries(allMetrics).first(where: { $0.key == new.lowercased() })?.kind {
                    kind = k
                }
            }
            .alert("🎉 New PR!", isPresented: Binding(get: { prMessage != nil }, set: { if !$0 { prMessage = nil } })) {
                Button("Let's go") { dismiss() }
            } message: {
                Text(prMessage ?? "")
            }
        }
    }

    private func save() {
        guard let value else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let message = Records.metricPRMessage(name: trimmed, kind: kind, value: value, existing: allMetrics)
        context.insert(MetricEntry(date: date, name: trimmed, kind: kind, value: value, notes: notes))
        try? context.save()
        if let message { prMessage = message } else { dismiss() }
    }
}

struct MetricDetailView: View {
    let metricKey: String
    let title: String

    @Environment(\.modelContext) private var context
    @Query(sort: \MetricEntry.date) private var allMetrics: [MetricEntry]
    @State private var adding = false

    private var entries: [MetricEntry] { allMetrics.filter { $0.key == metricKey } }
    private var kind: MetricKind { entries.last?.kind ?? .reps }

    var body: some View {
        List {
            if let best = entries.max(by: { $0.rank < $1.rank }) {
                Section("Best") {
                    HStack {
                        Text(best.formatted).font(.title2.bold())
                        Spacer()
                        Text(best.date, format: .dateTime.month(.abbreviated).day().year(.twoDigits))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if entries.count > 1 {
                Section("Progress") {
                    Chart(entries) { e in
                        LineMark(x: .value("Date", e.date), y: .value(kind.isTime ? "Minutes" : "Reps", plotValue(e)))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Date", e.date), y: .value(kind.isTime ? "Minutes" : "Reps", plotValue(e)))
                    }
                    .chartYScale(domain: .automatic(includesZero: false, reversed: kind == .fastestTime))
                    .chartYAxisLabel(kind.isTime ? "Minutes" : "Reps")
                    .frame(height: 200)
                }
            }

            Section("All entries") {
                ForEach(Array(entries.reversed())) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(e.formatted)
                            Spacer()
                            Text(e.date, format: .dateTime.month(.abbreviated).day().year(.twoDigits))
                                .foregroundStyle(.secondary)
                        }
                        if !e.notes.isEmpty {
                            Text(e.notes).font(.caption).foregroundStyle(.secondary)
                        }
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
            Button { adding = true } label: { Image(systemName: "plus") }
        }
        .sheet(isPresented: $adding) { AddMetricView(presetName: title) }
    }

    private func plotValue(_ e: MetricEntry) -> Double {
        kind.isTime ? e.value / 60 : e.value
    }
}
