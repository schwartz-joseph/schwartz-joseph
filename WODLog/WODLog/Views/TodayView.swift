import SwiftUI
import SwiftData
import WidgetKit

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CachedWOD.date, order: .reverse) private var wods: [CachedWOD]
    @Query private var logs: [WorkoutLog]

    @State private var selection: String?
    @State private var loading = false
    @State private var errorText: String?
    @State private var loggingWOD: CachedWOD?
    @State private var showManualLog = false
    @State private var timerWOD: CachedWOD?
    @State private var showFreeTimer = false

    var body: some View {
        NavigationStack {
            Group {
                if wods.isEmpty {
                    if loading {
                        ProgressView("Loading WOD…")
                    } else {
                        ContentUnavailableView {
                            Label("No WOD loaded", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text(errorText ?? "Couldn't reach the gym's feed.")
                        } actions: {
                            Button("Try Again") { Task { await refresh() } }
                        }
                    }
                } else {
                    TabView(selection: $selection) {
                        ForEach(wods) { wod in
                            WODCard(wod: wod,
                                    logs: logs.filter { $0.wodGuid == wod.guid },
                                    onLog: { loggingWOD = wod },
                                    onTimer: { timerWOD = wod },
                                    onRefresh: { await refresh() })
                                .tag(Optional(wod.guid))
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }
            }
            .navigationTitle("850 CrossFit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if loading { ProgressView() } else {
                        Button { Task { await refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFreeTimer = true } label: { Label("Timer", systemImage: "stopwatch") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showManualLog = true } label: { Label("Log other workout", systemImage: "plus") }
                }
            }
            .task {
                if selection == nil { selection = Self.defaultSelection(wods.map { (guid: $0.guid, date: $0.date) }) }
                await refresh()
            }
            .sheet(item: $loggingWOD) { wod in LogWorkoutView(wod: wod) }
            .sheet(isPresented: $showManualLog) { LogWorkoutView(wod: nil) }
            .fullScreenCover(item: $timerWOD) { TimerView(wod: $0) }
            .fullScreenCover(isPresented: $showFreeTimer) { TimerView(wod: nil) }
        }
    }

    @MainActor
    private func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let items = try await WODFeedService.fetch()
            for item in items {
                if let existing = wods.first(where: { $0.guid == item.guid }) {
                    existing.title = item.title
                    existing.body = item.body
                    existing.date = item.date
                    existing.link = item.link
                } else {
                    context.insert(CachedWOD(guid: item.guid, title: item.title, date: item.date, body: item.body, link: item.link))
                }
            }
            try? context.save()
            WidgetCenter.shared.reloadAllTimelines()
            errorText = nil
            if selection == nil || !wods.contains(where: { $0.guid == selection }) {
                selection = Self.defaultSelection(items.map { (guid: $0.guid, date: $0.date) })
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// Today's WOD if posted, otherwise the most recent one at or before today, otherwise the newest.
    static func defaultSelection(_ items: [(guid: String, date: Date)]) -> String? {
        let cal = Calendar.current
        if let today = items.first(where: { cal.isDateInToday($0.date) }) { return today.guid }
        let endOfToday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))!
        return items.filter { $0.date < endOfToday }.max(by: { $0.date < $1.date })?.guid
            ?? items.max(by: { $0.date < $1.date })?.guid
    }
}

private struct WODCard: View {
    let wod: CachedWOD
    let logs: [WorkoutLog]
    let onLog: () -> Void
    let onTimer: () -> Void
    let onRefresh: () async -> Void
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb

    var body: some View {
        let analysis = WODAnalyzer.analyze(wod.body)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(wod.date, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.title2.bold())
                    if Calendar.current.isDateInToday(wod.date) {
                        Text("TODAY").font(.caption.bold()).foregroundStyle(.tint)
                    } else if Calendar.current.isDateInTomorrow(wod.date) {
                        Text("TOMORROW").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 8) {
                    if let name = analysis.benchmarkName {
                        Tag(text: name, systemImage: "star.fill", color: .orange)
                    }
                    Tag(text: analysis.scoreType.label, systemImage: "stopwatch", color: .blue)
                }

                Text(wod.body)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))

                let lifts = WODAnalyzer.lifts(in: wod.body)
                if analysis.benchmarkName != nil || !lifts.isEmpty {
                    PastResultsView(benchmarkName: analysis.benchmarkName,
                                    liftNames: lifts,
                                    repTarget: analysis.repMax,
                                    highlightGuid: wod.guid)
                }

                ForEach(logs) { log in
                    HStack {
                        Label("Logged: \(log.scoreDescription(unit)) \(log.isRx ? "Rx" : "Scaled")", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Spacer()
                        ShareWorkoutButton(log: log)
                            .buttonStyle(.bordered)
                    }
                    .font(.headline)
                }

                Button(action: onLog) {
                    Label(logs.isEmpty ? "Log It" : "Log Again", systemImage: "square.and.pencil")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button(action: onTimer) {
                    Label("Start Timer", systemImage: "stopwatch")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Text("Swipe for other days")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            .padding()
        }
        .refreshable { await onRefresh() }
    }
}

struct Tag: View {
    let text: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.bold())
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}
