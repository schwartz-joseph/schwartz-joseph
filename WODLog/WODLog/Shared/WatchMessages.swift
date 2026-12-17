import Foundation

// Shared by the iPhone app and the watch app (compiled into both targets).

/// Timer modes the watch can run.
enum WatchMode: String, Codable, CaseIterable, Identifiable {
    case counter, forTime, amrap, emom
    var id: String { rawValue }

    var label: String {
        switch self {
        case .counter: return "Chip Counter"
        case .forTime: return "For Time"
        case .amrap: return "AMRAP"
        case .emom: return "EMOM"
        }
    }
}

/// Today's WOD, sent iPhone → watch as application context.
struct WatchWOD: Equatable {
    var title: String
    var body: String
    var date: Date
    var mode: WatchMode
    var minutes: Int        // AMRAP / EMOM length
    var capMinutes: Int     // For Time cap, 0 = none
    var intervalSeconds: Int
    var weightUnit = "lb"   // the phone's lb/kg setting

    var dictionary: [String: Any] {
        ["title": title, "body": body, "date": date.timeIntervalSince1970, "mode": mode.rawValue,
         "minutes": minutes, "cap": capMinutes, "interval": intervalSeconds, "unit": weightUnit]
    }

    init(title: String, body: String, date: Date, mode: WatchMode, minutes: Int, capMinutes: Int, intervalSeconds: Int) {
        self.title = title; self.body = body; self.date = date; self.mode = mode
        self.minutes = minutes; self.capMinutes = capMinutes; self.intervalSeconds = intervalSeconds
    }

    init?(_ d: [String: Any]) {
        guard let title = d["title"] as? String, let body = d["body"] as? String else { return nil }
        self.title = title
        self.body = body
        self.date = Date(timeIntervalSince1970: d["date"] as? Double ?? Date().timeIntervalSince1970)
        self.mode = WatchMode(rawValue: d["mode"] as? String ?? "") ?? .forTime
        self.minutes = d["minutes"] as? Int ?? 10
        self.capMinutes = d["cap"] as? Int ?? 0
        self.intervalSeconds = d["interval"] as? Int ?? 60
        self.weightUnit = d["unit"] as? String ?? "lb"
    }
}

/// A finished workout, sent watch → iPhone with transferUserInfo (delivered even if the phone app is closed).
struct WatchResult: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var title = ""
    var mode: WatchMode
    var seconds = 0          // elapsed workout time
    var rounds = 0
    var reps = 0
    var capped = false
    var healthSaved = false
    var recorder: RecordedScore?   // set when this came from the score recorder

    var summary: String {
        if let r = recorder {
            return "\(r.scoringLabel) \(r.finalText) · \(r.values.count) rounds"
        }
        let time = String(format: "%d:%02d", seconds / 60, seconds % 60)
        switch mode {
        case .forTime where !capped: return "\(time) for time"
        case .forTime: return "Capped · \(rounds) rds + \(reps)"
        case .amrap: return "\(rounds) rds + \(reps) (AMRAP)"
        case .emom: return "EMOM done · \(time)"
        case .counter: return "\(rounds) rounds in \(time)"
        }
    }

    var dictionary: [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return ["result": data]
    }

    init(mode: WatchMode) { self.mode = mode }

    init?(_ d: [String: Any]) {
        guard let data = d["result"] as? Data,
              let r = try? JSONDecoder().decode(WatchResult.self, from: data) else { return nil }
        self = r
    }
}

// MARK: - Score recorder

/// Score recorder result: one value per round plus the chosen final score.
struct RecordedScore: Codable, Equatable {
    var metric: String          // RoundMetric raw value
    var values: [Double]
    var finalValue: Double
    var finalText: String
    var scoringLabel: String    // e.g. "Total", "Fastest"
    var summary: String         // round-by-round text for the workout notes
}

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

extension RoundMetric {
    /// Default step for the watch's Digital Crown.
    func step(unit: String) -> Double {
        switch self {
        case .weight: return unit == "kg" ? 2.5 : 5
        case .distance: return 10
        case .time: return 1
        default: return 1
        }
    }

    func unitLabel(weightUnit: String) -> String {
        switch self {
        case .reps: return "reps"
        case .weight: return weightUnit
        case .calories: return "cal"
        case .distance: return "m"
        case .time, .other: return ""
        }
    }

    func format(_ v: Double, weightUnit: String) -> String {
        if self == .time {
            let s = max(0, Int(v.rounded()))
            return String(format: "%d:%02d", s / 60, s % 60)
        }
        let n = (v * 10).rounded() / 10
        let text = n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n)
        let u = unitLabel(weightUnit: weightUnit)
        return u.isEmpty ? text : "\(text) \(u)"
    }
}

extension RoundScoring {
    func value(of values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        switch self {
        case .total: return values.reduce(0, +)
        case .average: return values.reduce(0, +) / Double(values.count)
        case .highest: return values.max() ?? 0
        case .lowest: return values.min() ?? 0
        }
    }
}
