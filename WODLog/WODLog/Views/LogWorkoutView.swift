import SwiftUI
import SwiftData

struct LiftDraft: Identifiable {
    var id = UUID()
    var name: String = ""
    var reps: Int = 1
    var weight: Double?      // in the user's display unit
}

/// Logs a feed WOD (`wod`), a custom workout (both nil), or edits an existing log (`existing`).
struct LogWorkoutView: View {
    let wod: CachedWOD?
    var existing: WorkoutLog? = nil
    var prefill: TimerResult? = nil
    var onSaved: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var allLogs: [WorkoutLog]
    @Query private var allLifts: [LiftEntry]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb

    @State private var didSetup = false
    @State private var date = Date()
    @State private var title = ""
    @State private var wodText = ""
    @State private var wodGuid: String?
    @State private var benchmarkName = ""
    @State private var scoreType: ScoreType = .other
    @State private var minutes = 0
    @State private var seconds = 0
    @State private var rounds: Int?
    @State private var reps: Int?
    @State private var scoreText = ""
    @State private var repsPerRound: Int?
    @State private var isRx = true
    @State private var scaledNotes = ""
    @State private var notes = ""
    @State private var effort: Int?
    @State private var durationSeconds: Int?
    @State private var healthSavedByWatch = false
    @State private var primaryLift = LiftDraft()
    @State private var extraLifts: [LiftDraft] = []
    @State private var prMessages: [String] = []
    @State private var showPRAlert = false
    @State private var plateRowID: UUID?

    var body: some View {
        NavigationStack {
            Form {
                workoutSection
                scoreSection
                if !pastLiftNames.isEmpty || !benchmarkName.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section("Past results") {
                        PastResultsView(benchmarkName: benchmarkName,
                                        liftNames: pastLiftNames,
                                        repTarget: scoreType == .load ? primaryLift.reps : nil,
                                        excludeLogID: existing?.id,
                                        showLinks: false)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                liftsSection
                effortSection
                Section("Notes") {
                    TextField("How did it feel? Weights used, scaling…", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                }
                if let existing {
                    Section {
                        ShareWorkoutButton(log: existing)
                    } footer: {
                        Text("Shares a picture of this result. Save first if you've made changes.")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? "Log Workout" : "Edit Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).bold() }
            }
            .onAppear(perform: setup)
            .sheet(isPresented: Binding(get: { plateRowID != nil }, set: { if !$0 { plateRowID = nil } })) {
                PlateCounterView(onUse: { total in setWeight(total, for: plateRowID) })
            }
            .alert("🎉 New PR!", isPresented: $showPRAlert) {
                Button("Let's go") { dismiss(); onSaved?() }
            } message: {
                Text(prMessages.joined(separator: "\n"))
            }
        }
    }

    // MARK: Sections

    @ViewBuilder private var workoutSection: some View {
        Section("Workout") {
            if wod != nil {
                Text(title).font(.headline)
                DisclosureGroup("Show WOD") {
                    Text(wodText).font(.callout)
                }
            } else {
                TextField("Title (e.g. Open Gym)", text: $title)
                TextField("Workout description", text: $wodText, axis: .vertical)
                    .lineLimit(2...10)
            }
            DatePicker("Date", selection: $date, displayedComponents: .date)
            HStack {
                Text("Named workout")
                TextField("e.g. Fran", text: $benchmarkName)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
            }
        }
    }

    @ViewBuilder private var scoreSection: some View {
        Section {
            Picker("Score type", selection: $scoreType) {
                ForEach(ScoreType.allCases) { Text($0.label).tag($0) }
            }

            switch scoreType {
            case .time:
                HStack(spacing: 0) {
                    Picker("Minutes", selection: $minutes) {
                        ForEach(0..<120, id: \.self) { Text("\($0) min").tag($0) }
                    }
                    .frame(maxWidth: .infinity).clipped()
                    Picker("Seconds", selection: $seconds) {
                        ForEach(0..<60, id: \.self) { Text(String(format: "%02d sec", $0)).tag($0) }
                    }
                    .frame(maxWidth: .infinity).clipped()
                }
                .pickerStyle(.wheel)
                .frame(height: 130)
            case .roundsReps:
                NumberRow(label: "Rounds", value: $rounds)
                NumberRow(label: "Extra reps", value: $reps)
            case .load:
                liftRow($primaryLift)
            case .reps:
                NumberRow(label: "Reps", value: $reps)
            case .other:
                TextField("Score", text: $scoreText)
            }

            Toggle("Rx", isOn: $isRx.animation())
            if !isRx {
                TextField("How did you scale? (e.g. 35 lb KB, ring rows, banded pull-ups)", text: $scaledNotes, axis: .vertical)
                    .lineLimit(2...6)
            }
        } header: {
            Text("Score")
        } footer: {
            if let best = previousBest {
                Text("Previous best (\(isRx ? "Rx" : "Scaled")): \(best.scoreDescription(unit)) on \(best.date.formatted(date: .abbreviated, time: .omitted))")
            }
        }
    }

    @ViewBuilder private var liftsSection: some View {
        Section {
            ForEach($extraLifts) { $row in liftRow($row) }
                .onDelete { extraLifts.remove(atOffsets: $0) }
            Button {
                extraLifts.append(LiftDraft(name: extraLifts.last?.name ?? "", reps: extraLifts.last?.reps ?? 1))
            } label: {
                Label("Add lift / set", systemImage: "plus.circle")
            }
        } header: {
            Text(scoreType == .load ? "Other sets" : "Strength / lifts")
        } footer: {
            Text("Lifts logged here count toward your PRs.")
        }
    }

    private var effortSection: some View {
        Section {
            HStack(spacing: 4) {
                ForEach(1...10, id: \.self) { n in
                    Button {
                        effort = effort == n ? nil : n
                    } label: {
                        Text("\(n)")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(n == effort ? Self.effortColor(n) : Color.secondary.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(n == effort ? Color.white : Color.primary)
                    }
                    .buttonStyle(.borderless)
                }
            }
        } header: {
            Text("Effort (RPE)")
        } footer: {
            Text(effort.map { "\($0): \(Self.effortLabel($0))" } ?? "How hard did it feel? 1 = easy, 10 = all-out. Tap again to clear.")
        }
    }

    static func effortLabel(_ n: Int) -> String {
        switch n {
        case ...3: return "Easy"
        case 4...5: return "Moderate"
        case 6...7: return "Hard"
        case 8...9: return "Very hard"
        default: return "All-out"
        }
    }

    static func effortColor(_ n: Int) -> Color {
        switch n {
        case ...3: return .green
        case 4...5: return .yellow
        case 6...7: return .orange
        default: return .red
        }
    }

    private func liftRow(_ row: Binding<LiftDraft>) -> some View {
        HStack {
            Menu {
                ForEach(liftSuggestions, id: \.self) { name in
                    Button(name) { row.wrappedValue.name = name }
                }
            } label: {
                Image(systemName: "list.bullet.circle")
            }
            TextField("Lift", text: row.name)
                .textInputAutocapitalization(.words)
            TextField("Reps", value: row.reps, format: .number)
                .keyboardType(.numberPad)
                .frame(width: 44)
                .multilineTextAlignment(.trailing)
            Text("×").foregroundStyle(.secondary)
            TextField(unit.rawValue, value: row.weight, format: .number)
                .keyboardType(.decimalPad)
                .frame(width: 64)
                .multilineTextAlignment(.trailing)
            Text(unit.rawValue).foregroundStyle(.secondary)
            Button {
                plateRowID = row.wrappedValue.id
            } label: {
                Image(systemName: "circle.grid.cross")
            }
            .buttonStyle(.borderless)
        }
    }

    /// Fills a lift row's weight from the plate counter.
    private func setWeight(_ weight: Double, for id: UUID?) {
        guard let id else { return }
        if primaryLift.id == id {
            primaryLift.weight = weight
        } else if let i = extraLifts.firstIndex(where: { $0.id == id }) {
            extraLifts[i].weight = weight
        }
    }

    // MARK: Helpers

    /// Lifts to show history for: the main lift, any added sets, and lifts named in the WOD.
    private var pastLiftNames: [String] {
        var names = WODAnalyzer.lifts(in: wodText)
        if scoreType == .load { names.insert(primaryLift.name, at: 0) }
        names += extraLifts.map(\.name)
        return names.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private var liftSuggestions: [String] {
        let used = Records.liftSummaries(allLifts).map(\.name)
        var seen = Set<String>()
        return (used + WODAnalyzer.knownLifts).filter { seen.insert($0.lowercased()).inserted }
    }

    private var previousBest: WorkoutLog? {
        let key = benchmarkName.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return nil }
        return allLogs
            .filter { $0.id != existing?.id && $0.benchmarkKey == key && $0.isRx == isRx && $0.scoreType == scoreType && $0.rankValue != nil }
            .max(by: { $0.rankValue! < $1.rankValue! })
    }

    private func setup() {
        guard !didSetup else { return }
        didSetup = true

        if let log = existing {
            date = log.date
            title = log.title
            wodText = log.wodText
            wodGuid = log.wodGuid
            benchmarkName = log.benchmarkName ?? ""
            scoreType = log.scoreType
            if let t = log.timeSeconds { minutes = t / 60; seconds = t % 60 }
            rounds = log.rounds
            reps = log.reps
            scoreText = log.scoreText
            repsPerRound = log.repsPerRound
            isRx = log.isRx
            scaledNotes = log.scaledNotes
            notes = log.notes
            effort = log.effort
            durationSeconds = log.durationSeconds
            var drafts = log.lifts.sorted { $0.date < $1.date }.map {
                LiftDraft(name: $0.liftName, reps: $0.reps, weight: unit.fromLb($0.weightLb))
            }
            if log.scoreType == .load, !drafts.isEmpty { primaryLift = drafts.removeFirst() }
            extraLifts = drafts
            return
        }

        if let wod {
            let a = WODAnalyzer.analyze(wod.body)
            date = wod.date
            title = wod.title
            wodText = wod.body
            wodGuid = wod.guid
            benchmarkName = a.benchmarkName ?? ""
            scoreType = a.scoreType
            repsPerRound = a.repsPerRound
            primaryLift = LiftDraft(name: a.liftName ?? "", reps: a.repMax ?? 1)
        }

        if let p = prefill {
            durationSeconds = p.durationSeconds
            healthSavedByWatch = p.healthSaved
            if p.scoreType != .other || scoreType == .other || p.scoreText != nil { scoreType = p.scoreType }
            if let t = p.seconds { minutes = t / 60; seconds = t % 60 }
            if p.rounds != nil { rounds = p.rounds }
            if p.reps != nil { reps = p.reps }
            if let t = p.scoreText { scoreText = t }
            if let l = p.load { primaryLift.weight = l }
            if let n = p.notes, !n.isEmpty { notes = notes.isEmpty ? n : notes + "\n" + n }
        }
    }

    private func save() {
        let log = existing ?? WorkoutLog()
        let otherLogs = allLogs.filter { $0.id != log.id }
        let otherLifts = allLifts.filter { $0.workout?.id != log.id }

        log.date = date
        log.title = title.isEmpty ? (benchmarkName.isEmpty ? "Workout" : benchmarkName) : title
        log.wodText = wodText
        log.wodGuid = wodGuid
        let bench = benchmarkName.trimmingCharacters(in: .whitespaces)
        log.benchmarkName = bench.isEmpty ? nil : bench
        log.scoreType = scoreType
        log.isRx = isRx
        log.scaledNotes = isRx ? "" : scaledNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        log.notes = notes
        log.effort = effort
        log.durationSeconds = durationSeconds
        log.repsPerRound = repsPerRound
        log.timeSeconds = nil; log.rounds = nil; log.reps = nil; log.loadLb = nil; log.scoreText = ""

        var drafts = extraLifts
        switch scoreType {
        case .time: log.timeSeconds = minutes * 60 + seconds
        case .roundsReps: log.rounds = rounds ?? 0; log.reps = reps ?? 0
        case .load:
            if let w = primaryLift.weight { log.loadLb = unit.toLb(w) }
            drafts.insert(primaryLift, at: 0)
        case .reps: log.reps = reps
        case .other: log.scoreText = scoreText
        }

        var messages: [String] = []
        if let m = Records.benchmarkPRMessage(log, existing: otherLogs, unit: unit) { messages.append(m) }

        if existing == nil { context.insert(log) }
        let oldLifts = log.lifts
        oldLifts.forEach { context.delete($0) }

        var pending = otherLifts
        for d in drafts {
            let name = d.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, let w = d.weight, w > 0, d.reps > 0 else { continue }
            let weightLb = unit.toLb(w)
            if let m = Records.liftPRMessage(name: name, reps: d.reps, weightLb: weightLb, existing: pending, unit: unit) {
                messages.append(m)
            }
            let entry = LiftEntry(date: date, liftName: name, reps: d.reps, weightLb: weightLb, workout: log)
            context.insert(entry)
            pending.append(entry)
        }
        log.keywords = WODAnalyzer.keywords(
            benchmark: log.benchmarkName,
            text: wodText,
            lifts: drafts.filter { $0.weight != nil }.map(\.name))
        try? context.save()
        if healthSavedByWatch, log.healthWorkoutID == nil {
            log.healthWorkoutID = "watch"
            try? context.save()
        }
        HealthSync.saveIfEnabled(log)

        if messages.isEmpty {
            dismiss()
            onSaved?()
        } else {
            prMessages = messages
            showPRAlert = true
        }
    }
}

struct NumberRow: View {
    let label: String
    @Binding var value: Int?

    var body: some View {
        HStack {
            Text(label)
            TextField("0", value: $value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
        }
    }
}
