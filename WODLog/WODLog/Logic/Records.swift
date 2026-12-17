import Foundation

enum Records {
    // MARK: Lifts

    struct LiftSummary: Identifiable {
        var id: String { key }
        let key: String
        let name: String
        let entries: [LiftEntry]

        var bestEstimated1RM: Double { entries.map(\.estimated1RM).max() ?? 0 }
        func best(reps: Int) -> LiftEntry? {
            entries.filter { $0.reps == reps }.max(by: { $0.weightLb < $1.weightLb })
        }
        var repCounts: [Int] { Array(Set(entries.map(\.reps))).sorted() }
        var lastDate: Date { entries.map(\.date).max() ?? .distantPast }
    }

    static func liftSummaries(_ lifts: [LiftEntry]) -> [LiftSummary] {
        Dictionary(grouping: lifts.filter { !$0.key.isEmpty }, by: \.key)
            .map { key, entries in
                let newest = entries.max(by: { $0.date < $1.date })!
                return LiftSummary(key: key, name: newest.liftName.trimmingCharacters(in: .whitespaces), entries: entries)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Named workouts

    struct BenchmarkSummary: Identifiable {
        var id: String { key }
        let key: String
        let name: String
        let logs: [WorkoutLog]

        var bestRx: WorkoutLog? { best(logs.filter(\.isRx)) }
        var bestScaled: WorkoutLog? { best(logs.filter { !$0.isRx }) }

        private func best(_ l: [WorkoutLog]) -> WorkoutLog? {
            l.filter { $0.rankValue != nil }.max(by: { $0.rankValue! < $1.rankValue! })
        }
    }

    static func benchmarkSummaries(_ logs: [WorkoutLog]) -> [BenchmarkSummary] {
        Dictionary(grouping: logs.filter { $0.benchmarkKey != nil }, by: { $0.benchmarkKey! })
            .map { key, logs in
                let newest = logs.max(by: { $0.date < $1.date })!
                return BenchmarkSummary(key: key, name: newest.benchmarkName ?? key, logs: logs)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: PR checks (run before saving; `existing` excludes the entry being saved)

    static func liftPRMessage(name: String, reps: Int, weightLb: Double,
                              existing: [LiftEntry], unit: WeightUnit) -> String? {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        let prior = existing.filter { $0.key == key && $0.reps == reps }.map(\.weightLb).max()
        guard let prior, weightLb > prior else { return nil }
        return "\(name) \(reps)RM: \(unit.format(weightLb)) (was \(unit.format(prior)))"
    }

    static func benchmarkPRMessage(_ candidate: WorkoutLog, existing: [WorkoutLog], unit: WeightUnit) -> String? {
        guard let key = candidate.benchmarkKey, let value = candidate.rankValue else { return nil }
        let prior = existing
            .filter { $0.benchmarkKey == key && $0.isRx == candidate.isRx && $0.scoreType == candidate.scoreType && $0.rankValue != nil }
            .max(by: { $0.rankValue! < $1.rankValue! })
        guard let prior, value > prior.rankValue! else { return nil }
        let tag = candidate.isRx ? "Rx" : "Scaled"
        return "\(candidate.benchmarkName ?? "") (\(tag)): \(candidate.scoreDescription(unit)) (was \(prior.scoreDescription(unit)))"
    }

    // MARK: Activity stats

    static func activityDates(logs: [WorkoutLog], lifts: [LiftEntry]) -> [Date] {
        logs.map(\.date) + lifts.filter { $0.workout == nil }.map(\.date)
    }

    /// Consecutive weeks (ending this week, or last week if nothing yet this week) with at least one session.
    static func weekStreak(_ dates: [Date], calendar: Calendar = .current, now: Date = Date()) -> Int {
        let weeks = Set(dates.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start })
        guard var week = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return 0 }
        if !weeks.contains(week) {
            week = calendar.date(byAdding: .weekOfYear, value: -1, to: week)!
        }
        var streak = 0
        while weeks.contains(week) {
            streak += 1
            week = calendar.date(byAdding: .weekOfYear, value: -1, to: week)!
        }
        return streak
    }

    struct WeekCount: Identifiable {
        var id: Date { weekStart }
        let weekStart: Date
        let count: Int
    }

    static func weeklyCounts(_ dates: [Date], weeks: Int = 12, calendar: Calendar = .current, now: Date = Date()) -> [WeekCount] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        let counts = Dictionary(grouping: dates.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start }, by: { $0 })
            .mapValues(\.count)
        return (0..<weeks).reversed().map { offset in
            let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek)!
            return WeekCount(weekStart: start, count: counts[start] ?? 0)
        }
    }

    struct WeekEffort: Identifiable {
        var id: Date { weekStart }
        let weekStart: Date
        let average: Double?
    }

    static func weeklyEffort(_ logs: [WorkoutLog], weeks: Int = 12, calendar: Calendar = .current, now: Date = Date()) -> [WeekEffort] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        let byWeek = Dictionary(grouping: logs.filter { $0.effort != nil }) {
            calendar.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date
        }
        return (0..<weeks).reversed().map { offset in
            let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek)!
            let values = (byWeek[start] ?? []).compactMap(\.effort)
            return WeekEffort(weekStart: start, average: values.isEmpty ? nil : Double(values.reduce(0, +)) / Double(values.count))
        }
    }

    // MARK: Skills

    struct MetricSummary: Identifiable {
        var id: String { key }
        let key: String
        let name: String
        let kind: MetricKind
        let entries: [MetricEntry]
        var best: MetricEntry? { entries.max(by: { $0.rank < $1.rank }) }
    }

    static func metricSummaries(_ metrics: [MetricEntry]) -> [MetricSummary] {
        Dictionary(grouping: metrics.filter { !$0.key.isEmpty }, by: \.key)
            .map { key, entries in
                let newest = entries.max(by: { $0.date < $1.date })!
                return MetricSummary(key: key, name: newest.name, kind: newest.kind, entries: entries)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func metricPRMessage(name: String, kind: MetricKind, value: Double, existing: [MetricEntry]) -> String? {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        let rank = kind == .fastestTime ? -value : value
        guard let prior = existing.filter({ $0.key == key && $0.kind == kind }).max(by: { $0.rank < $1.rank }),
              rank > prior.rank else { return nil }
        let formatted = kind.isTime ? WorkoutLog.formatTime(Int(value)) : "\(Int(value)) reps"
        return "\(name): \(formatted) (was \(prior.formatted))"
    }

    // MARK: CSV export

    static func csv(logs: [WorkoutLog], lifts: [LiftEntry], metrics: [MetricEntry] = [], unit: WeightUnit) -> String {
        let df = ISO8601DateFormatter()
        df.formatOptions = [.withFullDate]
        let w = "weight_\(unit.rawValue)"
        var rows = [["type", "date", "title", "named_workout", "score_type", "score", "rx", "scaling", "effort", "lift", "reps", w, "notes"]]
        for log in logs.sorted(by: { $0.date < $1.date }) {
            rows.append(["workout", df.string(from: log.date), log.title, log.benchmarkName ?? "",
                         log.scoreType.label, log.scoreDescription(unit), log.isRx ? "Rx" : "Scaled", log.scaledNotes, log.effort.map { String($0) } ?? "", "", "", "", log.notes])
        }
        for lift in lifts.sorted(by: { $0.date < $1.date }) {
            let weight = (unit.fromLb(lift.weightLb) * 10).rounded() / 10
            rows.append(["lift", df.string(from: lift.date), lift.workout?.title ?? "", "", "", "", "", "", "",
                         lift.liftName, String(lift.reps), String(weight), lift.notes])
        }
        for m in metrics.sorted(by: { $0.date < $1.date }) {
            rows.append(["skill", df.string(from: m.date), m.name, "", m.kind.label, m.formatted, "", "", "", "", "", "", m.notes])
        }
        return rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    private static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func writeCSV(logs: [WorkoutLog], lifts: [LiftEntry], metrics: [MetricEntry] = [], unit: WeightUnit) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("WODLog-export.csv")
        try csv(logs: logs, lifts: lifts, metrics: metrics, unit: unit).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
