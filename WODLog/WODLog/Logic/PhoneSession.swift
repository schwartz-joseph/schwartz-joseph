import Foundation
import WatchConnectivity

/// iPhone side of the watch connection: sends today's WOD, receives finished workouts.
final class PhoneSession: NSObject, ObservableObject {
    static let shared = PhoneSession()

    /// Watch results waiting to be logged (kept across launches).
    @Published private(set) var pending: [WatchResult] = []

    private let storeKey = "pendingWatchResults"
    private var lastSent: WatchWOD?

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: storeKey),
           let saved = try? JSONDecoder().decode([WatchResult].self, from: data) {
            pending = saved
        }
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func sendWOD(_ wod: CachedWOD) {
        let a = WODAnalyzer.analyze(wod.body)
        let mode: WatchMode
        if a.emomMinutes != nil { mode = .emom }
        else if a.scoreType == .roundsReps { mode = .amrap }
        else { mode = .forTime }
        var message = WatchWOD(title: a.benchmarkName ?? wod.title, body: wod.body, date: wod.date, mode: mode,
                               minutes: a.emomMinutes ?? a.amrapMinutes ?? 10,
                               capMinutes: a.timeCapMinutes ?? 0,
                               intervalSeconds: a.emomIntervalSeconds ?? 60)
        message.weightUnit = UserDefaults.standard.string(forKey: "weightUnit") ?? "lb"
        guard message != lastSent else { return }
        lastSent = message
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        try? session.updateApplicationContext(message.dictionary)
    }

    func remove(_ result: WatchResult) {
        pending.removeAll { $0.id == result.id }
        save()
    }

    fileprivate func add(_ result: WatchResult) {
        guard !pending.contains(where: { $0.id == result.id }) else { return }
        pending.append(result)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(pending) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }
}

extension PhoneSession: WCSessionDelegate {
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            // Re-send the WOD now that the session is ready.
            if let last = self.lastSent, session.isPaired, session.isWatchAppInstalled {
                try? session.updateApplicationContext(last.dictionary)
            }
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let result = WatchResult(userInfo) else { return }
        DispatchQueue.main.async { self.add(result) }
    }
}

extension WatchResult {
    /// What the log form should be pre-filled with.
    var timerResult: TimerResult {
        if let r = recorder, let metric = RoundMetric(rawValue: r.metric) {
            switch metric {
            case .time:
                return TimerResult(scoreType: .time, seconds: Int(r.finalValue.rounded()), durationSeconds: seconds, notes: r.summary)
            case .reps:
                return TimerResult(scoreType: .reps, reps: Int(r.finalValue.rounded()), durationSeconds: seconds, notes: r.summary)
            case .weight:
                return TimerResult(scoreType: .load, durationSeconds: seconds, load: r.finalValue, notes: r.summary)
            case .calories, .distance, .other:
                return TimerResult(scoreType: .other, durationSeconds: seconds, scoreText: r.finalText, notes: r.summary)
            }
        }
        switch mode {
        case .forTime where !capped:
            return TimerResult(scoreType: .time, seconds: seconds, durationSeconds: seconds, healthSaved: healthSaved)
        case .forTime, .amrap, .counter:
            return TimerResult(scoreType: .roundsReps, rounds: rounds, reps: reps, durationSeconds: seconds, healthSaved: healthSaved)
        case .emom:
            return TimerResult(scoreType: .other, durationSeconds: seconds, healthSaved: healthSaved)
        }
    }
}
