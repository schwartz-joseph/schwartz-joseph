import SwiftUI
import AudioToolbox
import UIKit

enum TimerMode: String, CaseIterable, Identifiable {
    case forTime = "For Time"
    case amrap = "AMRAP"
    case emom = "EMOM"
    var id: String { rawValue }
}

/// Result handed to the log form when a timed workout ends.
struct TimerResult {
    var scoreType: ScoreType
    var seconds: Int?
    var rounds: Int?
    var reps: Int?
    var durationSeconds: Int
    var healthSaved = false   // the watch already saved this workout to Health
    var scoreText: String? = nil
    var load: Double? = nil      // display unit
    var notes: String? = nil
}

struct TimerView: View {
    let wod: CachedWOD?

    @Environment(\.dismiss) private var dismiss

    // Setup
    @State private var mode: TimerMode = .forTime
    @State private var capMinutes = 0          // For Time; 0 = no cap
    @State private var amrapMinutes = 10
    @State private var emomMinutes = 10
    @State private var emomInterval = 60       // seconds
    @State private var didSetup = false

    // Run state
    enum Phase { case setup, countdown, running, paused, finished }
    @State private var phase: Phase = .setup
    @State private var now = Date()
    @State private var phaseStart = Date()     // countdown or run segment start
    @State private var accumulated: TimeInterval = 0
    @State private var rounds = 0
    @State private var extraReps = 0
    @State private var roundSplits: [TimeInterval] = []
    @State private var lastBeepSecond = -1
    @State private var capped = false
    @State private var lastEmomIndex = 0
    @State private var lastEmomKey = ""

    // Logging
    @State private var showLog = false
    @State private var closeAfterLog = false

    private let countdownLength = 10.0

    var body: some View {
        // The modifier chain is split across `content` and `body` so the compiler can type-check it quickly.
        content
            .sheet(isPresented: $showLog, onDismiss: logDismissed) {
                LogWorkoutView(wod: wod, prefill: result, onSaved: { closeAfterLog = true })
            }
    }

    private var navigationTitle: String {
        wod?.title ?? "Timer"
    }

    private var keepsScreenAwake: Bool {
        switch phase {
        case .countdown, .running, .paused: return true
        case .setup, .finished: return false
        }
    }

    private func logDismissed() {
        if closeAfterLog { dismiss() }
    }

    private var phaseView: some View {
        Group {
            switch phase {
            case .setup: setupView
            case .finished: finishedView
            default: runningView
            }
        }
    }

    private var content: some View {
        NavigationStack {
            phaseView
                .navigationTitle(navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
        .onAppear(perform: setup)
        .task {
            // Tick every 0.1 s while the view is on screen; cancelled automatically on disappear.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                now = Date()
                update()
            }
        }
        .onChange(of: phase) {
            UIApplication.shared.isIdleTimerDisabled = keepsScreenAwake
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // MARK: Setup

    private var setupView: some View {
        Form {
            Section {
                Picker("Mode", selection: $mode) {
                    ForEach(TimerMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch mode {
                case .forTime:
                    Stepper(capMinutes == 0 ? "No time cap" : "Time cap: \(capMinutes) min", value: $capMinutes, in: 0...90)
                case .amrap:
                    Stepper("Length: \(amrapMinutes) min", value: $amrapMinutes, in: 1...60)
                case .emom:
                    Stepper("Every \(intervalLabel(emomInterval))", value: $emomInterval, in: 15...300, step: 15)
                    Stepper("Total: \(emomMinutes) min", value: $emomMinutes, in: 1...60)
                }
            } footer: {
                Text("Starts with a 10-second countdown. Tap the big button to count rounds, like dropping a chip.")
            }

            if let wod {
                Section("Workout") {
                    Text(wod.body).font(.callout)
                }
            }

            Section {
                Button {
                    start()
                } label: {
                    Text("Start")
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
    }

    private func setup() {
        guard !didSetup else { return }
        didSetup = true
        guard let wod else { return }
        let a = WODAnalyzer.analyze(wod.body)
        if let m = a.emomMinutes {
            mode = .emom
            emomMinutes = m
            emomInterval = a.emomIntervalSeconds ?? 60
        } else if a.scoreType == .roundsReps {
            mode = .amrap
            amrapMinutes = a.amrapMinutes ?? 10
        } else {
            mode = .forTime
            capMinutes = a.timeCapMinutes ?? 0
        }
    }

    // MARK: Running

    private var runningView: some View {
        VStack(spacing: 20) {
            Text(statusLine)
                .font(.headline)
                .foregroundStyle(.secondary)

            Text(clockText)
                .font(.system(size: 88, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(phase == .countdown ? Color.orange : Color.primary)

            if mode == .emom, phase != .countdown {
                Text("Interval \(emomRoundIndex + 1) of \(emomTotalRounds) · \(Int(ceil(emomIntervalRemaining)))s left")
                    .font(.title3.bold())
            }

            Spacer(minLength: 0)

            if mode != .emom {
                roundButton
            }

            HStack(spacing: 16) {
                if phase == .running {
                    Button("Pause") { pause() }
                        .buttonStyle(.bordered).controlSize(.large)
                } else if phase == .paused {
                    Button("Resume") { resume() }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
                if phase == .running || phase == .paused {
                    Button(mode == .forTime ? "Done" : "End") { finish(capped: false) }
                        .buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
                }
            }
        }
        .padding()
    }

    private var roundButton: some View {
        VStack(spacing: 8) {
            Button {
                guard phase == .running else { return }
                rounds += 1
                roundSplits.append(elapsed)
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            } label: {
                VStack(spacing: 4) {
                    Text("\(rounds)")
                        .font(.system(size: 64, weight: .heavy, design: .rounded))
                    Text("TAP = +1 ROUND")
                        .font(.caption.bold())
                    if let split = lastSplit {
                        Text("Last round \(Self.format(split))").font(.caption)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 190)
                .background(Color.accentColor.opacity(phase == .running ? 0.9 : 0.4), in: RoundedRectangle(cornerRadius: 24))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            Button("Undo round", systemImage: "arrow.uturn.backward") {
                guard rounds > 0 else { return }
                rounds -= 1
                if !roundSplits.isEmpty { roundSplits.removeLast() }
            }
            .font(.subheadline)
            .disabled(rounds == 0)
        }
    }

    // MARK: Finished

    private var finishedView: some View {
        Form {
            Section("Result") {
                switch mode {
                case .forTime:
                    HStack {
                        Text(capped ? "Time capped" : "Time")
                        Spacer()
                        Text(Self.format(elapsed)).font(.title2.bold()).monospacedDigit()
                    }
                    if capped {
                        Stepper("Rounds completed: \(rounds)", value: $rounds, in: 0...500)
                        Stepper("Extra reps: \(extraReps)", value: $extraReps, in: 0...500)
                    }
                case .amrap:
                    Stepper("Rounds: \(rounds)", value: $rounds, in: 0...500)
                    Stepper("Extra reps: \(extraReps)", value: $extraReps, in: 0...500)
                case .emom:
                    Text("Completed \(emomMinutes) min EMOM")
                }
            }

            if !roundSplits.isEmpty {
                Section("Round splits") {
                    ForEach(Array(roundSplits.enumerated()), id: \.offset) { i, t in
                        let previous = i == 0 ? 0 : roundSplits[i - 1]
                        HStack {
                            Text("Round \(i + 1)")
                            Spacer()
                            Text(Self.format(t - previous)).monospacedDigit()
                            Text("(\(Self.format(t)))").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }

            Section {
                Button {
                    showLog = true
                } label: {
                    Label("Log It", systemImage: "square.and.pencil")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Button("Reset timer", role: .destructive) { reset() }
            }
        }
    }

    private var result: TimerResult {
        let total = Int(elapsed.rounded())
        switch mode {
        case .forTime where !capped:
            return TimerResult(scoreType: .time, seconds: total, durationSeconds: total)
        case .forTime, .amrap:
            return TimerResult(scoreType: .roundsReps, rounds: rounds, reps: extraReps, durationSeconds: total)
        case .emom:
            return TimerResult(scoreType: .other, durationSeconds: total)
        }
    }

    // MARK: Clock logic

    private var elapsed: TimeInterval {
        accumulated + (phase == .running ? now.timeIntervalSince(phaseStart) : 0)
    }

    private var totalLength: TimeInterval? {
        switch mode {
        case .forTime: return capMinutes > 0 ? Double(capMinutes * 60) : nil
        case .amrap: return Double(amrapMinutes * 60)
        case .emom: return Double(emomMinutes * 60)
        }
    }

    private var emomTotalRounds: Int { max(1, emomMinutes * 60 / max(emomInterval, 1)) }
    private var emomRoundIndex: Int { min(Int(elapsed) / max(emomInterval, 1), emomTotalRounds - 1) }
    private var emomIntervalRemaining: TimeInterval {
        Double(emomInterval) - elapsed.truncatingRemainder(dividingBy: Double(emomInterval))
    }

    private var countdownRemaining: TimeInterval {
        max(0, countdownLength - now.timeIntervalSince(phaseStart))
    }

    private var clockText: String {
        if phase == .countdown { return "\(Int(ceil(countdownRemaining)))" }
        if mode == .amrap, let total = totalLength { return Self.format(max(0, total - elapsed)) }
        return Self.format(elapsed)
    }

    private var statusLine: String {
        switch phase {
        case .countdown: return "Get ready"
        case .paused: return "Paused"
        default:
            switch mode {
            case .forTime: return capMinutes > 0 ? "For time · \(capMinutes) min cap" : "For time"
            case .amrap: return "AMRAP \(amrapMinutes) · time left"
            case .emom: return "EMOM \(emomMinutes) min"
            }
        }
    }

    private var lastSplit: TimeInterval? {
        guard let last = roundSplits.last else { return nil }
        let previous = roundSplits.count > 1 ? roundSplits[roundSplits.count - 2] : 0
        return last - previous
    }

    private func start() {
        rounds = 0; extraReps = 0; roundSplits = []; accumulated = 0; capped = false
        lastBeepSecond = -1
        lastEmomIndex = 0
        lastEmomKey = ""
        now = Date()
        phaseStart = now
        phase = .countdown
    }

    private func update() {
        switch phase {
        case .countdown:
            let left = Int(ceil(countdownRemaining))
            if left <= 3, left > 0, left != lastBeepSecond {
                lastBeepSecond = left
                Feedback.tick()
            }
            if countdownRemaining <= 0 {
                phaseStart = now
                phase = .running
                lastBeepSecond = -1
                Feedback.go()
            }
        case .running:
            let t = elapsed
            if let total = totalLength {
                // Beep the last 3 seconds of the workout.
                let left = Int(ceil(total - t))
                if left <= 3, left > 0, left != lastBeepSecond {
                    lastBeepSecond = left
                    Feedback.tick()
                }
                if t >= total {
                    finish(capped: mode == .forTime)
                    accumulated = total
                    return
                }
            }
            if mode == .emom {
                let index = Int(t) / max(emomInterval, 1)
                if index != lastEmomIndex {
                    // A new interval started.
                    lastEmomIndex = index
                    Feedback.go()
                } else if index < emomTotalRounds - 1 {
                    // Count down the last 3 seconds of each interval (the final one is covered above).
                    let left = Int(ceil(emomIntervalRemaining))
                    let key = "\(index)-\(left)"
                    if left <= 3, left > 0, key != lastEmomKey {
                        lastEmomKey = key
                        Feedback.tick()
                    }
                }
            }
        default:
            break
        }
    }

    private func pause() {
        accumulated = elapsed
        phase = .paused
    }

    private func resume() {
        phaseStart = Date()
        now = phaseStart
        phase = .running
    }

    private func finish(capped: Bool) {
        if phase == .running { accumulated = elapsed }
        self.capped = capped
        phase = .finished
        Feedback.finish()
    }

    private func reset() {
        phase = .setup
        accumulated = 0
        rounds = 0
        extraReps = 0
        roundSplits = []
    }

    private func intervalLabel(_ seconds: Int) -> String {
        seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }

    static func format(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Sounds + haptics. System sounds follow the ring/silent switch; haptics always play.
enum Feedback {
    static func tick() {
        AudioServicesPlaySystemSound(1057)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func go() {
        AudioServicesPlaySystemSound(1005)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func finish() {
        AudioServicesPlaySystemSound(1005)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
