import Foundation
import SwiftData

// MARK: - Score type

enum ScoreType: String, Codable, CaseIterable, Identifiable {
    case time, roundsReps, load, reps, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .time: return "For Time"
        case .roundsReps: return "AMRAP (Rounds + Reps)"
        case .load: return "Load (Lift)"
        case .reps: return "Max Reps"
        case .other: return "Other / Notes"
        }
    }
}

// MARK: - Weight units (all weights are stored in pounds)

enum WeightUnit: String, CaseIterable, Identifiable {
    case lb, kg
    var id: String { rawValue }

    static let kgPerLb = 0.45359237

    func fromLb(_ lb: Double) -> Double { self == .lb ? lb : lb * Self.kgPerLb }
    func toLb(_ value: Double) -> Double { self == .lb ? value : value / Self.kgPerLb }

    func format(_ lb: Double) -> String {
        let v = fromLb(lb)
        let rounded = (v * 10).rounded() / 10
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
        return "\(text) \(rawValue)"
    }
}

// MARK: - Cached WOD from the gym feed

@Model
final class CachedWOD {
    @Attribute(.unique) var guid: String
    var title: String
    var date: Date
    var body: String
    var link: String

    init(guid: String, title: String, date: Date, body: String, link: String) {
        self.guid = guid
        self.title = title
        self.date = date
        self.body = body
        self.link = link
    }
}

// MARK: - A logged workout

@Model
final class WorkoutLog {
    var id: UUID = UUID()
    var date: Date = Date()
    var wodGuid: String?
    var title: String = ""
    var wodText: String = ""
    var benchmarkName: String?
    var scoreTypeRaw: String = ScoreType.other.rawValue
    var timeSeconds: Int?
    var rounds: Int?
    var reps: Int?
    var loadLb: Double?
    var repsPerRound: Int?
    var scoreText: String = ""
    var isRx: Bool = true
    var scaledNotes: String = ""
    var keywords: [String] = []
    var notes: String = ""

    @Relationship(deleteRule: .cascade, inverse: \LiftEntry.workout)
    var lifts: [LiftEntry] = []

    init() {}

    var scoreType: ScoreType {
        get { ScoreType(rawValue: scoreTypeRaw) ?? .other }
        set { scoreTypeRaw = newValue.rawValue }
    }

    func refreshKeywords() {
        keywords = WODAnalyzer.keywords(benchmark: benchmarkName, text: wodText, lifts: lifts.map(\.liftName))
    }

    var benchmarkKey: String? {
        guard let name = benchmarkName?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        return name.lowercased()
    }

    /// Bigger is always better. nil when the score can't be compared.
    var rankValue: Double? {
        switch scoreType {
        case .time: return timeSeconds.map { -Double($0) }
        case .roundsReps:
            guard rounds != nil || reps != nil else { return nil }
            return Double(rounds ?? 0) * 10_000 + Double(reps ?? 0)
        case .load: return loadLb
        case .reps: return reps.map(Double.init)
        case .other: return nil
        }
    }

    /// Value used to plot progress over time.
    var chartValue: Double? {
        switch scoreType {
        case .time: return timeSeconds.map { Double($0) / 60 }
        case .roundsReps:
            guard rounds != nil || reps != nil else { return nil }
            let perRound = Double(max(repsPerRound ?? 100, 1))
            return Double(rounds ?? 0) + Double(reps ?? 0) / perRound
        case .load: return loadLb
        case .reps: return reps.map(Double.init)
        case .other: return nil
        }
    }

    func scoreDescription(_ unit: WeightUnit) -> String {
        switch scoreType {
        case .time:
            guard let s = timeSeconds else { return scoreText }
            return Self.formatTime(s)
        case .roundsReps:
            guard rounds != nil || reps != nil else { return scoreText }
            return "\(rounds ?? 0) rds + \(reps ?? 0)"
        case .load:
            guard let l = loadLb else { return scoreText }
            return unit.format(l)
        case .reps:
            guard let r = reps else { return scoreText }
            return "\(r) reps"
        case .other:
            return scoreText
        }
    }

    static func formatTime(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

// MARK: - A single lift set (part of a workout, or logged on its own)

@Model
final class LiftEntry {
    var id: UUID = UUID()
    var date: Date = Date()
    var liftName: String = ""
    var reps: Int = 1
    var weightLb: Double = 0
    var notes: String = ""
    var workout: WorkoutLog?

    init(date: Date, liftName: String, reps: Int, weightLb: Double, notes: String = "", workout: WorkoutLog? = nil) {
        self.date = date
        self.liftName = liftName
        self.reps = reps
        self.weightLb = weightLb
        self.notes = notes
        self.workout = workout
    }

    var key: String { liftName.trimmingCharacters(in: .whitespaces).lowercased() }

    /// Epley estimate.
    var estimated1RM: Double {
        reps <= 1 ? weightLb : weightLb * (1 + Double(reps) / 30)
    }
}
