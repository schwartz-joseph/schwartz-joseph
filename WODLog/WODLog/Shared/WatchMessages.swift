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

    var dictionary: [String: Any] {
        ["title": title, "body": body, "date": date.timeIntervalSince1970, "mode": mode.rawValue,
         "minutes": minutes, "cap": capMinutes, "interval": intervalSeconds]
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

    var summary: String {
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
