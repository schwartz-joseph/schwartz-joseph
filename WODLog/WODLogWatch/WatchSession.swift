import Foundation
import WatchConnectivity

/// Watch side of the connection: receives today's WOD, sends finished workouts to the phone.
final class WatchSession: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchSession()

    @Published var wod: WatchWOD?

    private let cacheKey = "lastWOD"

    override init() {
        super.init()
        if let d = UserDefaults.standard.dictionary(forKey: cacheKey) { wod = WatchWOD(d) }
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Queued delivery: arrives even if the phone app isn't running.
    func send(_ result: WatchResult) {
        guard WCSession.isSupported() else { return }
        WCSession.default.transferUserInfo(result.dictionary)
    }

    private func receive(_ context: [String: Any]) {
        guard let w = WatchWOD(context) else { return }
        UserDefaults.standard.set(context, forKey: cacheKey)
        DispatchQueue.main.async { self.wod = w }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if !session.receivedApplicationContext.isEmpty { receive(session.receivedApplicationContext) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }
}
