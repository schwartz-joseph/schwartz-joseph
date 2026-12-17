import SwiftUI

@main
struct WODLogWatchApp: App {
    @StateObject private var session = WatchSession.shared
    @StateObject private var workout = WorkoutManager()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(workout)
                .onAppear {
                    session.activate()
                    workout.requestHealthAuthorization()
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        switch workout.phase {
        case .idle: NavigationStack { HomeView() }
        case .finished: FinishedView()
        default: NavigationStack { RunView() }
        }
    }
}

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject private var session: WatchSession
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        List {
            if let wod = session.wod {
                Section {
                    Button {
                        workout.configure(from: wod)
                        workout.start()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Start \(suggestedLabel(wod))").font(.headline)
                            Text(wod.title).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .listItemTint(.orange)
                } header: {
                    Text("Today")
                }
            }

            Section("Timers") {
                ForEach(WatchMode.allCases) { mode in
                    NavigationLink(mode.label) { SetupView(mode: mode) }
                }
            }

            Section("Scoring") {
                NavigationLink {
                    ScoreRecorderWatchView()
                } label: {
                    Label("Score Recorder", systemImage: "list.number")
                }
            }

            if let wod = session.wod {
                Section("Today's WOD") {
                    Text(wod.body).font(.footnote)
                }
            } else {
                Text("Open WOD Log on your iPhone to send today's WOD.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("WOD Log")
    }

    private func suggestedLabel(_ wod: WatchWOD) -> String {
        switch wod.mode {
        case .amrap: return "AMRAP \(wod.minutes)"
        case .emom: return "EMOM \(wod.minutes)"
        case .forTime: return wod.capMinutes > 0 ? "For Time (\(wod.capMinutes) cap)" : "For Time"
        case .counter: return "Counter"
        }
    }
}

struct SetupView: View {
    let mode: WatchMode
    @EnvironmentObject private var session: WatchSession
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        List {
            switch mode {
            case .counter:
                Text("Counts rounds with a stopwatch. Tap the screen to drop a chip.")
                    .font(.footnote)
            case .forTime:
                Stepper(workout.capMinutes == 0 ? "No cap" : "Cap \(workout.capMinutes) min",
                        value: $workout.capMinutes, in: 0...90)
            case .amrap:
                Stepper("\(workout.minutes) min", value: $workout.minutes, in: 1...60)
            case .emom:
                Stepper("Every \(intervalLabel)", value: $workout.intervalSeconds, in: 15...300, step: 15)
                Stepper("\(workout.minutes) min total", value: $workout.minutes, in: 1...60)
            }
            Button("Start") {
                workout.mode = mode
                workout.title = session.wod?.title ?? mode.label
                workout.start()
            }
            .font(.headline)
            .listItemTint(.orange)
        }
        .navigationTitle(mode.label)
    }

    private var intervalLabel: String {
        let s = workout.intervalSeconds
        return s % 60 == 0 ? "\(s / 60) min" : "\(s / 60):\(String(format: "%02d", s % 60))"
    }
}

// MARK: - Running

struct RunView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @State private var showControls = false

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(workout.clockText)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(workout.phase == .countdown ? Color.orange : Color.primary)
                Spacer()
                if let hr = workout.heartRate {
                    Label("\(Int(hr))", systemImage: "heart.fill")
                        .font(.footnote.bold())
                        .foregroundStyle(.red)
                }
            }

            if workout.mode == .emom && workout.phase != .countdown {
                Text("Int \(workout.emomIndex + 1)/\(workout.emomRounds) · \(Int(ceil(workout.emomRemaining)))s")
                    .font(.footnote)
            }

            // The whole lower area is the "chip" button.
            Button {
                workout.dropChip()
            } label: {
                VStack(spacing: 0) {
                    Text("\(workout.rounds)")
                        .font(.system(size: 56, weight: .heavy, design: .rounded))
                    Text(workout.phase == .paused ? "PAUSED" : "TAP = +1 ROUND")
                        .font(.system(size: 11, weight: .bold))
                    if let split = workout.lastSplit {
                        Text("last \(WorkoutManager.format(split))").font(.system(size: 11))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.orange.opacity(workout.phase == .running ? 0.85 : 0.35),
                            in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(workout.phase != .running)
        }
        .padding(.horizontal, 4)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showControls = true } label: { Image(systemName: "ellipsis") }
            }
        }
        .sheet(isPresented: $showControls) {
            List {
                if workout.phase == .running {
                    Button("Pause", systemImage: "pause.fill") { workout.pause(); showControls = false }
                } else if workout.phase == .paused {
                    Button("Resume", systemImage: "play.fill") { workout.resume(); showControls = false }
                }
                Button("Undo round", systemImage: "arrow.uturn.backward") { workout.undoChip(); showControls = false }
                    .disabled(workout.rounds == 0)
                Button("End workout", systemImage: "stop.fill", role: .destructive) {
                    showControls = false
                    workout.end()
                }
            }
        }
    }
}

// MARK: - Finished

struct FinishedView: View {
    @EnvironmentObject private var session: WatchSession
    @EnvironmentObject private var workout: WorkoutManager
    @State private var sent = false

    var body: some View {
        List {
            Section {
                Text(headline).font(.title3.bold())
                if workout.mode != .forTime || workout.capped {
                    Stepper("\(workout.rounds) rounds", value: $workout.rounds, in: 0...500)
                    Stepper("+ \(workout.extraReps) reps", value: $workout.extraReps, in: 0...500)
                }
            }

            Section {
                Button {
                    session.send(workout.makeResult())
                    sent = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { workout.reset() }
                } label: {
                    Label(sent ? "Sent to iPhone" : "Send to iPhone", systemImage: sent ? "checkmark" : "iphone")
                }
                .listItemTint(.orange)
                .disabled(sent)

                Button("Discard", role: .destructive) { workout.reset() }
            } footer: {
                Text("Then tap Log It on your iPhone's WOD tab.")
            }
        }
    }

    private var headline: String {
        let time = WorkoutManager.format(workout.elapsed)
        switch workout.mode {
        case .forTime: return workout.capped ? "Capped at \(time)" : time
        case .amrap: return "AMRAP done"
        case .emom: return "EMOM done · \(time)"
        case .counter: return "\(time)"
        }
    }
}
