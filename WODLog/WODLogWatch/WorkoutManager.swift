import Foundation
import HealthKit
import WatchKit

/// Runs the watch timer and round counter. A HealthKit workout session keeps the app running
/// with your wrist down (so haptics still fire) and records heart rate and calories.
final class WorkoutManager: NSObject, ObservableObject {
    enum Phase { case idle, countdown, running, paused, finished }

    // Configuration
    @Published var mode: WatchMode = .forTime
    @Published var minutes = 10            // AMRAP / EMOM length
    @Published var capMinutes = 0          // For Time cap, 0 = none
    @Published var intervalSeconds = 60    // EMOM interval
    @Published var title = ""

    // State
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var now = Date()
    @Published var rounds = 0
    @Published var extraReps = 0
    @Published private(set) var splits: [TimeInterval] = []
    @Published private(set) var heartRate: Double?
    @Published private(set) var capped = false
    @Published private(set) var healthSaved = false

    private var phaseStart = Date()
    private var accumulated: TimeInterval = 0
    private var timer: Timer?
    private var lastCue = ""

    private let countdownLength = 5.0
    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    // MARK: Derived

    var elapsed: TimeInterval {
        accumulated + (phase == .running ? now.timeIntervalSince(phaseStart) : 0)
    }

    var totalLength: TimeInterval? {
        switch mode {
        case .forTime: return capMinutes > 0 ? Double(capMinutes * 60) : nil
        case .amrap, .emom: return Double(minutes * 60)
        case .counter: return nil
        }
    }

    var countdownRemaining: TimeInterval { max(0, countdownLength - now.timeIntervalSince(phaseStart)) }

    var emomRounds: Int { max(1, minutes * 60 / max(intervalSeconds, 1)) }
    var emomIndex: Int { min(Int(elapsed) / max(intervalSeconds, 1), emomRounds - 1) }
    var emomRemaining: TimeInterval {
        Double(intervalSeconds) - elapsed.truncatingRemainder(dividingBy: Double(max(intervalSeconds, 1)))
    }

    var clockText: String {
        if phase == .countdown { return "\(Int(ceil(countdownRemaining)))" }
        if mode == .amrap, let total = totalLength { return Self.format(max(0, total - elapsed)) }
        return Self.format(elapsed)
    }

    var lastSplit: TimeInterval? {
        guard let last = splits.last else { return nil }
        return last - (splits.count > 1 ? splits[splits.count - 2] : 0)
    }

    // MARK: Setup

    func configure(from wod: WatchWOD?) {
        guard let wod else { return }
        title = wod.title
        mode = wod.mode
        minutes = wod.minutes
        capMinutes = wod.capMinutes
        intervalSeconds = wod.intervalSeconds
    }

    func requestHealthAuthorization() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned), HKObjectType.workoutType()]
        healthStore.requestAuthorization(toShare: share, read: read) { _, _ in }
    }

    // MARK: Controls

    func start() {
        rounds = 0; extraReps = 0; splits = []; accumulated = 0; capped = false; healthSaved = false
        heartRate = nil; lastCue = ""; lastCueSet = []
        now = Date()
        phaseStart = now
        phase = .countdown
        startHealthSession()
        WKInterfaceDevice.current().play(.start)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func dropChip() {
        guard phase == .running else { return }
        rounds += 1
        splits.append(elapsed)
        WKInterfaceDevice.current().play(.directionUp)
    }

    func undoChip() {
        guard rounds > 0 else { return }
        rounds -= 1
        if !splits.isEmpty { splits.removeLast() }
        WKInterfaceDevice.current().play(.directionDown)
    }

    func pause() {
        guard phase == .running else { return }
        accumulated = elapsed
        phase = .paused
        session?.pause()
    }

    func resume() {
        guard phase == .paused else { return }
        phaseStart = Date()
        now = phaseStart
        phase = .running
        session?.resume()
    }

    func end() {
        finish(capped: false)
    }

    /// Builds the result to send to the phone and returns to the start screen.
    func makeResult() -> WatchResult {
        var r = WatchResult(mode: mode)
        r.title = title
        r.seconds = Int(elapsed.rounded())
        r.rounds = rounds
        r.reps = extraReps
        r.capped = capped
        r.healthSaved = healthSaved
        return r
    }

    func reset() {
        timer?.invalidate()
        timer = nil
        phase = .idle
        accumulated = 0
    }

    // MARK: Clock

    private func tick() {
        now = Date()
        switch phase {
        case .countdown:
            let left = Int(ceil(countdownRemaining))
            cue("cd-\(left)", when: left <= 3 && left > 0, .click)
            if countdownRemaining <= 0 {
                phaseStart = now
                phase = .running
                WKInterfaceDevice.current().play(.start)
            }
        case .running:
            let t = elapsed
            if let total = totalLength {
                let left = Int(ceil(total - t))
                cue("end-\(left)", when: left <= 3 && left > 0, .click)
                if t >= total {
                    finish(capped: mode == .forTime)
                    accumulated = total
                    return
                }
            }
            if mode == .emom {
                let index = Int(t) / max(intervalSeconds, 1)
                cue("emom-\(index)", when: index > 0, .start)
                let left = Int(ceil(emomRemaining))
                cue("emom-\(index)-\(left)", when: index < emomRounds - 1 && left <= 3 && left > 0, .click)
            }
        default:
            break
        }
    }

    /// Plays a haptic once per key.
    private func cue(_ key: String, when condition: Bool, _ type: WKHapticType) {
        guard condition, key != lastCue, !lastCueSet.contains(key) else { return }
        lastCue = key
        lastCueSet.insert(key)
        WKInterfaceDevice.current().play(type)
    }
    private var lastCueSet = Set<String>()

    private func finish(capped: Bool) {
        if phase == .running { accumulated = elapsed }
        self.capped = capped
        phase = .finished
        timer?.invalidate()
        timer = nil
        lastCueSet = []
        WKInterfaceDevice.current().play(.stop)
        endHealthSession()
    }

    static func format(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Health

    private func startHealthSession() {
        guard HKHealthStore.isHealthDataAvailable(),
              healthStore.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .crossTraining
        config.locationType = .indoor
        do {
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: config)
            builder.delegate = self
            self.session = session
            self.builder = builder
            let start = Date()
            session.startActivity(with: start)
            builder.beginCollection(withStart: start) { _, _ in }
        } catch {
            session = nil
            builder = nil
        }
    }

    private func endHealthSession() {
        guard let session, let builder else { return }
        session.end()
        builder.endCollection(withEnd: Date()) { [weak self] _, _ in
            builder.finishWorkout { workout, _ in
                DispatchQueue.main.async {
                    self?.healthSaved = workout != nil
                    self?.session = nil
                    self?.builder = nil
                }
            }
        }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let hrType = HKQuantityType(.heartRate)
        guard collectedTypes.contains(hrType),
              let bpm = workoutBuilder.statistics(for: hrType)?.mostRecentQuantity()?
                .doubleValue(for: HKUnit.count().unitDivided(by: .minute())) else { return }
        DispatchQueue.main.async { self.heartRate = bpm }
    }
}
