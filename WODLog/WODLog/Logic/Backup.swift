import Foundation
import SwiftData

/// Full JSON backup of everything the user logged. Restoring merges: entries already present are skipped.
enum Backup {
    struct Lift: Codable {
        var id: UUID; var date: Date; var liftName: String; var reps: Int; var weightLb: Double; var notes: String
    }

    struct Workout: Codable {
        var id: UUID; var date: Date; var wodGuid: String?; var title: String; var wodText: String
        var benchmarkName: String?; var scoreType: String; var timeSeconds: Int?; var rounds: Int?; var reps: Int?
        var loadLb: Double?; var repsPerRound: Int?; var scoreText: String; var isRx: Bool
        var scaledNotes: String?; var notes: String; var keywords: [String]?; var effort: Int?
        var durationSeconds: Int?; var healthWorkoutID: String?
        var lifts: [Lift]
    }

    struct Metric: Codable {
        var id: UUID; var date: Date; var name: String; var kind: String; var value: Double; var notes: String
    }

    struct File: Codable {
        var version = 1
        var exported: Date
        var workouts: [Workout]
        var lifts: [Lift]          // lifts logged on their own
        var metrics: [Metric]?
    }

    private static func dto(_ l: LiftEntry) -> Lift {
        Lift(id: l.id, date: l.date, liftName: l.liftName, reps: l.reps, weightLb: l.weightLb, notes: l.notes)
    }

    static func export(logs: [WorkoutLog], lifts: [LiftEntry], metrics: [MetricEntry]) throws -> URL {
        let file = File(
            exported: Date(),
            workouts: logs.map { w in
                Workout(id: w.id, date: w.date, wodGuid: w.wodGuid, title: w.title, wodText: w.wodText,
                        benchmarkName: w.benchmarkName, scoreType: w.scoreTypeRaw, timeSeconds: w.timeSeconds,
                        rounds: w.rounds, reps: w.reps, loadLb: w.loadLb, repsPerRound: w.repsPerRound,
                        scoreText: w.scoreText, isRx: w.isRx, scaledNotes: w.scaledNotes, notes: w.notes,
                        keywords: w.keywords, effort: w.effort, durationSeconds: w.durationSeconds,
                        healthWorkoutID: w.healthWorkoutID, lifts: w.lifts.map(dto))
            },
            lifts: lifts.filter { $0.workout == nil }.map(dto),
            metrics: metrics.map { Metric(id: $0.id, date: $0.date, name: $0.name, kind: $0.kindRaw, value: $0.value, notes: $0.notes) }
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(file)

        let day = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("WODLog-Backup-\(day).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Returns how many items were added.
    @MainActor
    static func restore(from url: URL, into context: ModelContext) throws -> Int {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(File.self, from: Data(contentsOf: url))

        let existingLogs = Set(try context.fetch(FetchDescriptor<WorkoutLog>()).map(\.id))
        let existingLifts = Set(try context.fetch(FetchDescriptor<LiftEntry>()).map(\.id))
        let existingMetrics = Set(try context.fetch(FetchDescriptor<MetricEntry>()).map(\.id))
        var added = 0

        func makeLift(_ l: Lift, workout: WorkoutLog?) -> LiftEntry {
            let e = LiftEntry(date: l.date, liftName: l.liftName, reps: l.reps, weightLb: l.weightLb, notes: l.notes, workout: workout)
            e.id = l.id
            return e
        }

        for w in file.workouts where !existingLogs.contains(w.id) {
            let log = WorkoutLog()
            log.id = w.id; log.date = w.date; log.wodGuid = w.wodGuid; log.title = w.title; log.wodText = w.wodText
            log.benchmarkName = w.benchmarkName; log.scoreTypeRaw = w.scoreType; log.timeSeconds = w.timeSeconds
            log.rounds = w.rounds; log.reps = w.reps; log.loadLb = w.loadLb; log.repsPerRound = w.repsPerRound
            log.scoreText = w.scoreText; log.isRx = w.isRx; log.scaledNotes = w.scaledNotes ?? ""; log.notes = w.notes
            log.keywords = w.keywords ?? []; log.effort = w.effort; log.durationSeconds = w.durationSeconds
            log.healthWorkoutID = w.healthWorkoutID
            context.insert(log)
            for l in w.lifts where !existingLifts.contains(l.id) {
                context.insert(makeLift(l, workout: log))
            }
            if log.keywords.isEmpty { log.refreshKeywords() }
            added += 1
        }
        for l in file.lifts where !existingLifts.contains(l.id) {
            context.insert(makeLift(l, workout: nil))
            added += 1
        }
        for m in file.metrics ?? [] where !existingMetrics.contains(m.id) {
            let e = MetricEntry(date: m.date, name: m.name, kind: MetricKind(rawValue: m.kind) ?? .reps, value: m.value, notes: m.notes)
            e.id = m.id
            context.insert(e)
            added += 1
        }
        try context.save()
        return added
    }
}
