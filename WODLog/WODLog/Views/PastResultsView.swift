import SwiftUI
import SwiftData

/// Past results for a named workout and/or lifts, to compare against and pick target weights.
struct PastResultsView: View {
    var benchmarkName: String?
    var liftNames: [String]
    var repTarget: Int? = nil          // e.g. 5 for a 5-rep max day
    var excludeLogID: UUID? = nil      // the log being edited
    var highlightGuid: String? = nil   // entries from this WOD are marked "today"
    var showLinks = true

    @Query(sort: \WorkoutLog.date, order: .reverse) private var allLogs: [WorkoutLog]
    @Query(sort: \LiftEntry.date, order: .reverse) private var allLifts: [LiftEntry]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @State private var plateTarget: PlateTarget?

    private var benchmarkKey: String? {
        let k = (benchmarkName ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        return k.isEmpty ? nil : k
    }

    private var uniqueLiftNames: [String] {
        var seen = Set<String>()
        return liftNames
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let key = benchmarkKey, let name = benchmarkName {
                benchmarkBlock(key: key, name: name.trimmingCharacters(in: .whitespaces))
            }
            ForEach(uniqueLiftNames, id: \.self) { name in
                liftBlock(name: name)
            }
        }
        .sheet(item: $plateTarget) { PlateCalculatorView(target: $0.weight) }
    }

    // MARK: Named workout

    @ViewBuilder
    private func benchmarkBlock(key: String, name: String) -> some View {
        let logs = allLogs.filter { $0.benchmarkKey == key && $0.id != excludeLogID }
        let summary = Records.BenchmarkSummary(key: key, name: name, logs: logs)

        VStack(alignment: .leading, spacing: 8) {
            Label("\(name): your history", systemImage: "star.fill")
                .font(.headline).foregroundStyle(.orange)

            if logs.isEmpty {
                Text("First time logging \(name). This one sets your baseline.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    if let rx = summary.bestRx {
                        Tag(text: "Best Rx \(rx.scoreDescription(unit))", systemImage: "trophy.fill", color: .orange)
                    }
                    if let sc = summary.bestScaled {
                        Tag(text: "Best Scaled \(sc.scoreDescription(unit))", systemImage: "trophy", color: .gray)
                    }
                }
                ForEach(logs.prefix(6)) { log in
                    HStack(alignment: .firstTextBaseline) {
                        Text(dateLabel(log.date, guid: log.wodGuid))
                            .font(.subheadline).foregroundStyle(.secondary)
                            .frame(width: 92, alignment: .leading)
                        Text(log.scoreDescription(unit)).font(.subheadline.bold())
                        Text(log.isRx ? "Rx" : "Scaled").font(.caption).foregroundStyle(.secondary)
                        if isBest(log, summary) { Image(systemName: "trophy.fill").font(.caption).foregroundStyle(.orange) }
                        Spacer()
                    }
                    if !log.isRx && !log.scaledNotes.isEmpty {
                        Text(log.scaledNotes).font(.caption).foregroundStyle(.secondary).padding(.leading, 92)
                    }
                }
                if showLinks {
                    NavigationLink("All \(name) results & chart") {
                        BenchmarkDetailView(benchmarkKey: key, title: name)
                    }
                    .font(.subheadline)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func isBest(_ log: WorkoutLog, _ s: Records.BenchmarkSummary) -> Bool {
        let best = log.isRx ? s.bestRx : s.bestScaled
        return best?.id == log.id && s.logs.count > 1
    }

    // MARK: Lifts

    @ViewBuilder
    private func liftBlock(name: String) -> some View {
        let key = name.lowercased()
        let entries = allLifts.filter { $0.key == key && (excludeLogID == nil || $0.workout?.id != excludeLogID) }
        let summary = Records.LiftSummary(key: key, name: name, entries: entries)
        let sessions = Self.sessions(entries)

        VStack(alignment: .leading, spacing: 8) {
            Label("\(name): your history", systemImage: "dumbbell.fill")
                .font(.headline).foregroundStyle(.blue)

            if entries.isEmpty {
                Text("No \(name) logged yet. Add your lifts when you log, or enter old PRs from the PRs tab.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    if let r = repTarget, let best = summary.best(reps: r) {
                        Tag(text: "Best \(r)RM \(unit.format(best.weightLb))", systemImage: "trophy.fill", color: .orange)
                    } else if let best = summary.best(reps: 1) {
                        Tag(text: "Best 1RM \(unit.format(best.weightLb))", systemImage: "trophy.fill", color: .orange)
                    }
                    Tag(text: "Est. 1RM \(unit.format(summary.bestEstimated1RM))", systemImage: "function", color: .blue)
                }

                if let r = repTarget, r > 1, summary.best(reps: r) == nil {
                    // Estimate a target for this rep count from the best estimated 1RM (inverse Epley).
                    let estimate = summary.bestEstimated1RM / (1 + Double(r) / 30)
                    Text("No \(r)RM yet. Estimated from your 1RM: about \(unit.format(estimate)).")
                        .font(.caption).foregroundStyle(.secondary)
                }

                ForEach(sessions.prefix(5), id: \.date) { s in
                    HStack(alignment: .firstTextBaseline) {
                        Text(dateLabel(s.date, guid: s.guid))
                            .font(.subheadline).foregroundStyle(.secondary)
                            .frame(width: 92, alignment: .leading)
                        Text(s.sets.map { "\($0.reps)×\(unit.format($0.weightLb))" }.joined(separator: ", "))
                            .font(.subheadline)
                        Spacer()
                    }
                }

                Text("Targets from est. 1RM · tap for plates")
                    .font(.caption.bold()).foregroundStyle(.secondary)
                    .padding(.top, 4)
                HStack {
                    ForEach([60, 70, 75, 80, 85, 90], id: \.self) { pct in
                        let lb = summary.bestEstimated1RM * Double(pct) / 100
                        Button {
                            plateTarget = PlateTarget(weight: roundedDisplay(lb))
                        } label: {
                            VStack(spacing: 2) {
                                Text("\(pct)%").font(.caption2).foregroundStyle(.secondary)
                                Text(shortWeight(lb))
                                    .font(.caption.bold()).monospacedDigit()
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderless)
                    }
                }

                if showLinks {
                    NavigationLink("All \(name) data & chart") {
                        LiftDetailView(liftKey: key, title: name)
                    }
                    .font(.subheadline)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private struct Session {
        let date: Date
        let guid: String?
        let sets: [LiftEntry]
    }

    /// Groups lift entries by calendar day, newest first.
    private static func sessions(_ entries: [LiftEntry]) -> [Session] {
        let cal = Calendar.current
        return Dictionary(grouping: entries, by: { cal.startOfDay(for: $0.date) })
            .map { day, sets in
                Session(date: day,
                        guid: sets.compactMap { $0.workout?.wodGuid }.first,
                        sets: sets.sorted { $0.weightLb < $1.weightLb })
            }
            .sorted { $0.date > $1.date }
    }

    /// Rounded to the nearest 5 lb / 2.5 kg, the smallest jump most gyms can load.
    private func roundedDisplay(_ lb: Double) -> Double {
        let step = unit == .lb ? 5.0 : 2.5
        return (unit.fromLb(lb) / step).rounded() * step
    }

    private func shortWeight(_ lb: Double) -> String {
        let v = roundedDisplay(lb)
        return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }

    private func dateLabel(_ date: Date, guid: String?) -> String {
        if let g = highlightGuid, guid == g { return "Today's WOD" }
        if Calendar.current.isDateInToday(date) { return "Today" }
        return date.formatted(.dateTime.month(.abbreviated).day().year(.twoDigits))
    }
}
