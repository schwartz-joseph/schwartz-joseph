import SwiftUI
import UIKit

enum RoundMetric: String, CaseIterable, Identifiable {
    case reps, time, weight, calories, distance, other
    var id: String { rawValue }

    var label: String {
        switch self {
        case .reps: return "Reps"
        case .time: return "Time"
        case .weight: return "Weight"
        case .calories: return "Calories"
        case .distance: return "Distance (m)"
        case .other: return "Other number"
        }
    }

    var defaultScoring: RoundScoring { .total }
}

enum RoundScoring: String, CaseIterable, Identifiable {
    case total, average, highest, lowest
    var id: String { rawValue }

    func label(for metric: RoundMetric) -> String {
        switch self {
        case .total: return "Total"
        case .average: return "Average"
        case .highest: return metric == .time ? "Slowest" : "Highest"
        case .lowest: return metric == .time ? "Fastest" : "Lowest"
        }
    }
}

/// Records a score for each round, then totals or summarizes them into a final score.
struct ScoreRecorderView: View {
    let wod: CachedWOD?

    @Environment(\.dismiss) private var dismiss
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb

    @State private var name = ""
    @State private var metric: RoundMetric = .reps
    @State private var scoring: RoundScoring = .total
    @State private var values: [Double] = []

    @State private var entry: Double?
    @State private var entryMinutes: Int?
    @State private var entrySeconds: Int?
    @FocusState private var entryFocused: Bool

    // Round clock for time scoring: each "Round done" records the time since the last one.
    @State private var roundStart: Date?
    @State private var now = Date()
    private let tick = Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()

    @State private var logWOD: CachedWOD?
    @State private var logOther = false
    @State private var closeAfterLog = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What's scored? (e.g. Cal row per round)", text: $name)
                    Picker("Each round", selection: $metric) {
                        ForEach(RoundMetric.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Final score", selection: $scoring) {
                        ForEach(RoundScoring.allCases) { Text($0.label(for: metric)).tag($0) }
                    }
                } header: {
                    Text("Setup")
                }

                entrySection

                if !values.isEmpty {
                    Section("Rounds") {
                        ForEach(values.indices, id: \.self) { i in
                            HStack {
                                Text("Round \(i + 1)")
                                Spacer()
                                if values.count > 1 && values[i] == values.max() {
                                    Image(systemName: "arrow.up").foregroundStyle(.green)
                                } else if values.count > 1 && values[i] == values.min() {
                                    Image(systemName: "arrow.down").foregroundStyle(.red)
                                }
                                Text(format(values[i])).monospacedDigit().bold()
                            }
                        }
                        .onDelete { values.remove(atOffsets: $0) }
                    }

                    Section("Score") {
                        ForEach(RoundScoring.allCases) { s in
                            HStack {
                                Text(s.label(for: metric))
                                Spacer()
                                Text(format(value(for: s))).monospacedDigit()
                                if s == scoring {
                                    Image(systemName: "star.fill").foregroundStyle(.orange)
                                }
                            }
                            .font(s == scoring ? .headline : .body)
                            .contentShape(Rectangle())
                            .onTapGesture { scoring = s }
                        }
                    }

                    Section {
                        if let wod {
                            Button {
                                logWOD = wod
                            } label: {
                                Label("Log as today's WOD", systemImage: "square.and.pencil")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                        }
                        Button(wod == nil ? "Log It" : "Log as another workout") { logOther = true }
                        Button("Clear rounds", role: .destructive) {
                            values.removeAll()
                            roundStart = nil
                        }
                    } footer: {
                        Text("Tap a score above to make it the final score. Round scores go in the workout notes.")
                    }
                }
            }
            .navigationTitle("Score Recorder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Add round") { addEntry() }.bold()
                }
            }
            .onReceive(tick) { now = $0 }
            .onChange(of: metric) { _, m in
                scoring = m.defaultScoring
                values.removeAll()
                roundStart = nil
            }
            .sheet(item: $logWOD, onDismiss: closeIfLogged) { w in
                LogWorkoutView(wod: w, prefill: result, onSaved: { closeAfterLog = true })
            }
            .sheet(isPresented: $logOther, onDismiss: closeIfLogged) {
                LogWorkoutView(wod: nil, prefill: result, onSaved: { closeAfterLog = true })
            }
        }
    }

    // MARK: Entry

    @ViewBuilder private var entrySection: some View {
        Section {
            if metric == .time {
                VStack(spacing: 10) {
                    Text(roundStart.map { WorkoutLog.formatTime(Int(now.timeIntervalSince($0))) } ?? "0:00")
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .frame(maxWidth: .infinity)
                    Button {
                        if let start = roundStart {
                            values.append(now.timeIntervalSince(start).rounded())
                            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                        }
                        roundStart = Date()
                    } label: {
                        Text(roundStart == nil ? "Start round clock" : "Round done")
                            .font(.title3.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    if roundStart != nil {
                        Button("Stop clock") { roundStart = nil }
                            .font(.subheadline)
                    }
                }
                .padding(.vertical, 4)

                HStack {
                    Text("Or type it")
                    Spacer()
                    TextField("min", value: $entryMinutes, format: .number)
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 50)
                        .focused($entryFocused)
                    Text(":")
                    TextField("sec", value: $entrySeconds, format: .number)
                        .keyboardType(.numberPad).frame(width: 50)
                        .focused($entryFocused)
                    Button("Add") { addEntry() }.buttonStyle(.bordered)
                }
            } else {
                HStack {
                    TextField(unitLabel, value: $entry, format: .number)
                        .keyboardType(.decimalPad)
                        .font(.title2.bold())
                        .focused($entryFocused)
                    Text(unitLabel).foregroundStyle(.secondary)
                    Button("Add") { addEntry() }
                        .buttonStyle(.borderedProminent)
                }
                if let last = values.last {
                    Button("Same as last round (\(format(last)))") { values.append(last) }
                        .font(.subheadline)
                }
            }
        } header: {
            Text("Round \(values.count + 1)")
        }
    }

    private var unitLabel: String {
        switch metric {
        case .reps: return "reps"
        case .weight: return unit.rawValue
        case .calories: return "cal"
        case .distance: return "m"
        case .time, .other: return ""
        }
    }

    private func addEntry() {
        if metric == .time {
            let total = (entryMinutes ?? 0) * 60 + (entrySeconds ?? 0)
            guard total > 0 else { return }
            values.append(Double(total))
            entryMinutes = nil
            entrySeconds = nil
        } else {
            guard let v = entry, v > 0 else { return }
            values.append(v)
            entry = nil
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    // MARK: Scoring

    private func value(for s: RoundScoring) -> Double {
        guard !values.isEmpty else { return 0 }
        switch s {
        case .total: return values.reduce(0, +)
        case .average: return values.reduce(0, +) / Double(values.count)
        case .highest: return values.max() ?? 0
        case .lowest: return values.min() ?? 0
        }
    }

    private func format(_ v: Double) -> String {
        switch metric {
        case .time: return WorkoutLog.formatTime(Int(v.rounded()))
        default:
            let n = (v * 10).rounded() / 10
            let s = n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n)
            return unitLabel.isEmpty ? s : "\(s) \(unitLabel)"
        }
    }

    private var result: TimerResult {
        let final = value(for: scoring)
        let title = name.trimmingCharacters(in: .whitespaces)
        let rounds = values.map(format).joined(separator: ", ")
        let summary = "\(title.isEmpty ? "Round scores" : title): \(rounds) → \(scoring.label(for: metric).lowercased()) \(format(final))"
        let duration = metric == .time ? Int(values.reduce(0, +)) : 0

        switch metric {
        case .time:
            return TimerResult(scoreType: .time, seconds: Int(final.rounded()), durationSeconds: duration, notes: summary)
        case .reps:
            return TimerResult(scoreType: .reps, reps: Int(final.rounded()), durationSeconds: duration, notes: summary)
        case .weight:
            return TimerResult(scoreType: .load, durationSeconds: duration, load: final, notes: summary)
        case .calories, .distance, .other:
            return TimerResult(scoreType: .other, durationSeconds: duration, scoreText: format(final), notes: summary)
        }
    }

    private func closeIfLogged() {
        if closeAfterLog { dismiss() }
    }
}

/// Phone version of the watch's chip counter: tap to add a round, with a running clock and splits.
struct ChipCounterView: View {
    let wod: CachedWOD?

    @Environment(\.dismiss) private var dismiss
    @State private var start: Date?
    @State private var stoppedAt: Date?
    @State private var rounds = 0
    @State private var extraReps = 0
    @State private var splits: [TimeInterval] = []
    @State private var now = Date()
    @State private var logWOD: CachedWOD?
    @State private var logOther = false
    @State private var closeAfterLog = false
    private let tick = Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()

    private var elapsed: TimeInterval {
        guard let start else { return 0 }
        return (stoppedAt ?? now).timeIntervalSince(start)
    }

    private var running: Bool { start != nil && stoppedAt == nil }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(TimerView.format(elapsed))
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()

                Button {
                    if start == nil {
                        start = Date()
                        now = start ?? Date()
                        Feedback.go()
                    } else if running {
                        rounds += 1
                        splits.append(elapsed)
                        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                    }
                } label: {
                    VStack(spacing: 6) {
                        Text(start == nil ? "START" : "\(rounds)")
                            .font(.system(size: start == nil ? 48 : 96, weight: .heavy, design: .rounded))
                        Text(start == nil ? "Tap to start the clock" : (running ? "TAP = +1 ROUND" : "STOPPED"))
                            .font(.headline)
                        if let last = lastSplit {
                            Text("Last round \(TimerView.format(last))").font(.subheadline)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.orange.opacity(running || start == nil ? 0.9 : 0.4), in: RoundedRectangle(cornerRadius: 28))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                HStack(spacing: 12) {
                    Button("Undo", systemImage: "arrow.uturn.backward") {
                        guard rounds > 0 else { return }
                        rounds -= 1
                        if !splits.isEmpty { splits.removeLast() }
                    }
                    .disabled(rounds == 0)
                    .buttonStyle(.bordered)

                    if running {
                        Button("Stop", systemImage: "stop.fill") {
                            stoppedAt = Date()
                            Feedback.finish()
                        }
                        .buttonStyle(.borderedProminent).tint(.red)
                    } else if start != nil {
                        Button("Reset", role: .destructive) {
                            start = nil; stoppedAt = nil; rounds = 0; extraReps = 0; splits = []
                        }
                        .buttonStyle(.bordered)
                    }
                }

                if start != nil && !running {
                    Stepper("+ \(extraReps) extra reps", value: $extraReps, in: 0...500)
                    HStack {
                        if let wod {
                            Button("Log as today's WOD") { logWOD = wod }
                                .buttonStyle(.borderedProminent)
                        }
                        Button(wod == nil ? "Log It" : "Log other") { logOther = true }
                            .buttonStyle(.bordered)
                    }
                }
            }
            .padding()
            .navigationTitle("Chip Counter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .onReceive(tick) { now = $0 }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .sheet(item: $logWOD, onDismiss: closeIfLogged) { w in
                LogWorkoutView(wod: w, prefill: result, onSaved: { closeAfterLog = true })
            }
            .sheet(isPresented: $logOther, onDismiss: closeIfLogged) {
                LogWorkoutView(wod: nil, prefill: result, onSaved: { closeAfterLog = true })
            }
        }
    }

    private var lastSplit: TimeInterval? {
        guard let last = splits.last else { return nil }
        return last - (splits.count > 1 ? splits[splits.count - 2] : 0)
    }

    private var result: TimerResult {
        TimerResult(scoreType: .roundsReps, rounds: rounds, reps: extraReps, durationSeconds: Int(elapsed.rounded()))
    }

    private func closeIfLogged() {
        if closeAfterLog { dismiss() }
    }
}
