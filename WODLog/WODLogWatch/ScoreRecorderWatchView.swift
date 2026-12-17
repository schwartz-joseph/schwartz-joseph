import SwiftUI
import WatchKit

/// Watch score recorder: dial in each round with the Digital Crown (or use the round clock for times),
/// then send the final score to the iPhone.
struct ScoreRecorderWatchView: View {
    @EnvironmentObject private var session: WatchSession
    @Environment(\.dismiss) private var dismiss

    @State private var metric: RoundMetric = .reps
    @State private var scoring: RoundScoring = .total
    @State private var values: [Double] = []
    @State private var roundStart: Date?
    @State private var showEntry = false
    @State private var sent = false

    private var unit: String { session.wod?.weightUnit ?? "lb" }

    var body: some View {
        List {
            Section {
                Picker("Each round", selection: $metric) {
                    ForEach(RoundMetric.allCases) { Text($0.label).tag($0) }
                }
                Picker("Final score", selection: $scoring) {
                    ForEach(RoundScoring.allCases) { Text($0.label(for: metric)).tag($0) }
                }
            }

            Section {
                if metric == .time {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(roundStart.map { metric.format(context.date.timeIntervalSince($0), weightUnit: unit) } ?? "0:00")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                    }
                    Button(roundStart == nil ? "Start round clock" : "Round done") {
                        let now = Date()
                        if let start = roundStart {
                            values.append(now.timeIntervalSince(start).rounded())
                            WKInterfaceDevice.current().play(.directionUp)
                        } else {
                            WKInterfaceDevice.current().play(.start)
                        }
                        roundStart = now
                    }
                    .font(.headline)
                    .listItemTint(.orange)
                    if roundStart != nil {
                        Button("Stop clock") { roundStart = nil }
                    }
                }
                Button {
                    showEntry = true
                } label: {
                    Label(metric == .time ? "Type a time" : "Add round \(values.count + 1)", systemImage: "plus.circle.fill")
                        .font(metric == .time ? .body : .headline)
                }
                .listItemTint(metric == .time ? .gray : .orange)
            } header: {
                Text("Round \(values.count + 1)")
            }

            if !values.isEmpty {
                Section("Rounds") {
                    ForEach(values.indices, id: \.self) { i in
                        HStack {
                            Text("R\(i + 1)")
                            Spacer()
                            Text(metric.format(values[i], weightUnit: unit)).bold().monospacedDigit()
                        }
                    }
                    .onDelete { values.remove(atOffsets: $0) }
                }

                Section("Score") {
                    ForEach(RoundScoring.allCases) { s in
                        Button {
                            scoring = s
                        } label: {
                            HStack {
                                Text(s.label(for: metric))
                                Spacer()
                                Text(metric.format(s.value(of: values), weightUnit: unit)).monospacedDigit()
                                if s == scoring { Image(systemName: "star.fill").foregroundStyle(.orange) }
                            }
                            .font(s == scoring ? .headline : .body)
                        }
                    }
                }

                Section {
                    Button {
                        session.send(makeResult())
                        sent = true
                        WKInterfaceDevice.current().play(.success)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { dismiss() }
                    } label: {
                        Label(sent ? "Sent to iPhone" : "Send to iPhone", systemImage: sent ? "checkmark" : "iphone")
                    }
                    .listItemTint(.orange)
                    .disabled(sent)
                    Button("Clear rounds", role: .destructive) {
                        values.removeAll()
                        roundStart = nil
                    }
                } footer: {
                    Text("Then tap Log It on your iPhone's WOD tab.")
                }
            }
        }
        .navigationTitle("Scores")
        .onChange(of: metric) { _, m in
            scoring = m.defaultScoring
            values.removeAll()
            roundStart = nil
        }
        .sheet(isPresented: $showEntry) {
            CrownEntryView(metric: metric, unit: unit, initial: values.last ?? (metric == .weight ? (unit == "kg" ? 40 : 95) : 0)) {
                values.append($0)
                WKInterfaceDevice.current().play(.directionUp)
            }
        }
    }

    private func makeResult() -> WatchResult {
        let final = scoring.value(of: values)
        let label = scoring.label(for: metric)
        let rounds = values.map { metric.format($0, weightUnit: unit) }.joined(separator: ", ")
        var r = WatchResult(mode: .counter)
        r.title = session.wod?.title ?? "Score recorder"
        r.rounds = values.count
        r.seconds = metric == .time ? Int(values.reduce(0, +)) : 0
        r.recorder = RecordedScore(metric: metric.rawValue,
                                   values: values,
                                   finalValue: final,
                                   finalText: metric.format(final, weightUnit: unit),
                                   scoringLabel: label,
                                   summary: "\(metric.label) per round: \(rounds) → \(label.lowercased()) \(metric.format(final, weightUnit: unit))")
        return r
    }
}

/// Full-screen number entry driven by the Digital Crown.
struct CrownEntryView: View {
    let metric: RoundMetric
    let unit: String
    let initial: Double
    let onAdd: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var value: Double = 0

    private var step: Double { metric == .time ? 5 : metric.step(unit: unit) }

    var body: some View {
        VStack(spacing: 6) {
            Text(metric.format(value, weightUnit: unit))
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .focusable(true)
                .digitalCrownRotation($value, from: 0, through: metric == .time ? 3600 : 5000, by: step,
                                      sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            Text("Turn the crown").font(.caption2).foregroundStyle(.secondary)
            HStack {
                Button { value = max(0, value - step) } label: { Image(systemName: "minus") }
                Button { value += step } label: { Image(systemName: "plus") }
            }
            Button("Add") {
                guard value > 0 else { return }
                onAdd(value)
                dismiss()
            }
            .tint(.orange)
            .font(.headline)
        }
        .onAppear { value = initial }
    }
}
