import SwiftUI
import SwiftData

struct ToolsView: View {
    @Query(sort: \CachedWOD.date, order: .reverse) private var wods: [CachedWOD]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb

    @State private var timerWOD: CachedWOD?
    @State private var showTimer = false
    @State private var showChipCounter = false
    @State private var showScoreRecorder = false
    @State private var showPlateCalculator = false
    @State private var showPlateCounter = false

    private var todaysWOD: CachedWOD? {
        guard let guid = TodayView.defaultSelection(wods.map { (guid: $0.guid, date: $0.date) }) else { return nil }
        return wods.first { $0.guid == guid }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let wod = todaysWOD {
                        Button { timerWOD = wod } label: {
                            ToolRow(title: "Timer for today's WOD",
                                    subtitle: WODAnalyzer.analyze(wod.body).benchmarkName ?? wod.title,
                                    systemImage: "stopwatch.fill", color: .orange)
                        }
                    }
                    Button { showTimer = true } label: {
                        ToolRow(title: "Timer", subtitle: "For Time, AMRAP or EMOM, with a round counter",
                                systemImage: "stopwatch", color: .orange)
                    }
                } header: {
                    Text("Timer")
                }

                Section {
                    Button { showChipCounter = true } label: {
                        ToolRow(title: "Chip counter", subtitle: "Tap to drop a chip for each round, with splits",
                                systemImage: "circle.circle.fill", color: .green)
                    }
                    Button { showScoreRecorder = true } label: {
                        ToolRow(title: "Score recorder", subtitle: "Score each round, then total, average, best or worst",
                                systemImage: "list.number", color: .green)
                    }
                } header: {
                    Text("Scoring")
                }

                Section {
                    Button { showPlateCalculator = true } label: {
                        ToolRow(title: "Plate calculator", subtitle: "Enter a weight, see the plates to load",
                                systemImage: "circle.grid.cross", color: .blue)
                    }
                    Button { showPlateCounter = true } label: {
                        ToolRow(title: "Plate counter", subtitle: "Tap the plates on the bar, see the weight",
                                systemImage: "plus.forwardslash.minus", color: .blue)
                    }
                } header: {
                    Text("Barbell")
                }
            }
            .navigationTitle("Tools")
            .fullScreenCover(item: $timerWOD) { TimerView(wod: $0) }
            .fullScreenCover(isPresented: $showTimer) { TimerView(wod: nil) }
            .fullScreenCover(isPresented: $showChipCounter) { ChipCounterView(wod: todaysWOD) }
            .sheet(isPresented: $showScoreRecorder) { ScoreRecorderView(wod: todaysWOD) }
            .sheet(isPresented: $showPlateCalculator) { PlateCalculatorView(target: unit == .lb ? 135 : 60) }
            .sheet(isPresented: $showPlateCounter) { PlateCounterView() }
        }
    }
}

private struct ToolRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(color, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }
}
