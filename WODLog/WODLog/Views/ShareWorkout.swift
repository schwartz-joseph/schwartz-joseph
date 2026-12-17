import SwiftUI
import SwiftData

/// Share button that renders a 4:5 image card (Instagram-friendly) of a logged workout.
struct ShareWorkoutButton: View {
    let log: WorkoutLog
    var compact = false

    @Query private var allLogs: [WorkoutLog]
    @Query private var allLifts: [LiftEntry]
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                ShareLink(item: image,
                          subject: Text(title),
                          message: Text(shareText),
                          preview: SharePreview(title, image: image)) {
                    label
                }
            } else {
                label.foregroundStyle(.secondary)
            }
        }
        .task(id: renderKey) { image = render() }
    }

    @ViewBuilder private var label: some View {
        if compact {
            Image(systemName: "square.and.arrow.up")
        } else {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }

    private var title: String {
        log.benchmarkName ?? (log.title.isEmpty ? "Workout" : log.title)
    }

    private var renderKey: String {
        "\(log.id)|\(log.scoreDescription(unit))|\(log.isRx)|\(log.scaledNotes)|\(log.lifts.count)|\(prLines.count)|\(unit.rawValue)"
    }

    private var shareText: String {
        var parts = [title]
        let score = log.scoreDescription(unit)
        if !score.isEmpty { parts.append(score) }
        parts.append(log.isRx ? "Rx" : "Scaled")
        var text = parts.joined(separator: " · ")
        if !prLines.isEmpty { text += " 🏆 New PR!" }
        return text + "\n#crossfit #wod"
    }

    /// PRs this workout holds: best score for its named workout/division, or best weight for a lift at a rep count.
    private var prLines: [String] {
        var lines: [String] = []
        if let key = log.benchmarkKey {
            let same = allLogs.filter { $0.benchmarkKey == key && $0.isRx == log.isRx && $0.scoreType == log.scoreType && $0.rankValue != nil }
            if same.count > 1, same.max(by: { $0.rankValue! < $1.rankValue! })?.id == log.id {
                lines.append("\(log.benchmarkName ?? "") PR")
            }
        }
        for lift in log.lifts {
            let same = allLifts.filter { $0.key == lift.key && $0.reps == lift.reps }
            if same.count > 1, same.max(by: { $0.weightLb < $1.weightLb })?.id == lift.id {
                lines.append("\(lift.liftName) \(lift.reps)RM PR")
            }
        }
        return lines
    }

    @MainActor
    private func render() -> Image? {
        let renderer = ImageRenderer(content: ShareCard(log: log, unit: unit, prLines: prLines))
        renderer.scale = 3   // 360×450 pt → 1080×1350 px
        guard let ui = renderer.uiImage else { return nil }
        return Image(uiImage: ui)
    }
}

/// The image that gets shared. Avoids materials/blur, which ImageRenderer can't draw.
struct ShareCard: View {
    let log: WorkoutLog
    let unit: WeightUnit
    let prLines: [String]

    private var title: String {
        log.benchmarkName ?? (log.title.isEmpty ? "Workout" : log.title)
    }

    /// WOD text without the line that just repeats the named workout (e.g. “Kelly”).
    private var wodBody: String {
        let name = (log.benchmarkName ?? "").lowercased()
        return log.wodText
            .components(separatedBy: .newlines)
            .filter { line in
                let t = line.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters).union(CharacterSet(charactersIn: "“”\"")))
                return name.isEmpty || t.lowercased() != name
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var liftsText: String {
        log.lifts.sorted { $0.date < $1.date }
            .map { "\($0.liftName) \($0.reps)×\(unit.format($0.weightLb))" }
            .joined(separator: "  ·  ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "dumbbell.fill")
                Text("WOD LOG").font(.system(size: 12, weight: .heavy)).tracking(2)
                Spacer()
                Text(log.date, format: .dateTime.month(.abbreviated).day().year())
                    .font(.system(size: 12, weight: .semibold))
            }
            .opacity(0.85)

            Text(title)
                .font(.system(size: 36, weight: .heavy))
                .lineLimit(2)
                .minimumScaleFactor(0.5)

            if !wodBody.isEmpty {
                Text(wodBody)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(9)
                    .minimumScaleFactor(0.7)
                    .opacity(0.92)
            }

            Spacer(minLength: 0)

            let score = log.scoreDescription(unit)
            if !score.isEmpty {
                Text(score)
                    .font(.system(size: 56, weight: .black))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
            }

            HStack(spacing: 8) {
                pill(log.isRx ? "RX" : "SCALED")
                if !prLines.isEmpty { pill("🏆 NEW PR") }
            }

            if !liftsText.isEmpty {
                Text(liftsText)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
            }

            if !log.isRx && !log.scaledNotes.isEmpty {
                Text("Scaled: \(log.scaledNotes)")
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(2)
                    .opacity(0.9)
            }
        }
        .foregroundStyle(.white)
        .padding(28)
        .frame(width: 360, height: 450, alignment: .topLeading)
        .background(
            LinearGradient(colors: [Color(red: 1.0, green: 0.54, blue: 0.12), Color(red: 0.84, green: 0.15, blue: 0.12)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .heavy))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.22), in: Capsule())
    }
}
