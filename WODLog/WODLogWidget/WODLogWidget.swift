import WidgetKit
import SwiftUI

struct WODEntry: TimelineEntry {
    let date: Date
    let wod: FeedWOD?
}

struct WODProvider: TimelineProvider {
    static let sample = FeedWOD(guid: "sample", title: "Thursday", date: Date(),
                                body: "“Kelly”\n\n5 rounds for time:\n400-m run\n30 box jumps 24/20\n30 wall-ball shots 20/14",
                                link: "")

    func placeholder(in context: Context) -> WODEntry {
        WODEntry(date: Date(), wod: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (WODEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task {
            let items = (try? await WODFeedService.fetch()) ?? []
            completion(WODEntry(date: Date(), wod: Self.wod(for: Date(), in: items) ?? Self.sample))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WODEntry>) -> Void) {
        Task {
            let now = Date()
            let cal = Calendar.current
            guard let items = try? await WODFeedService.fetch() else {
                // Offline: try again in 30 minutes.
                completion(Timeline(entries: [WODEntry(date: now, wod: nil)], policy: .after(now.addingTimeInterval(1800))))
                return
            }
            // Today's WOD now, and tomorrow's at midnight if it's already posted.
            var entries = [WODEntry(date: now, wod: Self.wod(for: now, in: items))]
            let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
            if let tomorrow = items.first(where: { cal.isDate($0.date, inSameDayAs: midnight) }) {
                entries.append(WODEntry(date: midnight, wod: tomorrow))
            }
            // Refresh every 2 hours so a newly posted WOD shows up.
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(2 * 3600))))
        }
    }

    /// The WOD dated `day`, otherwise the latest one on or before it.
    static func wod(for day: Date, in items: [FeedWOD]) -> FeedWOD? {
        let cal = Calendar.current
        if let exact = items.first(where: { cal.isDate($0.date, inSameDayAs: day) }) { return exact }
        let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: day))!
        return items.filter { $0.date < end }.max(by: { $0.date < $1.date })
    }
}

struct WODWidgetView: View {
    let entry: WODEntry
    @Environment(\.widgetFamily) private var family

    private var lines: [String] {
        (entry.wod?.body ?? "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var lineLimit: Int {
        switch family {
        case .systemSmall: return 6
        case .systemMedium: return 6
        case .accessoryRectangular: return 3
        default: return 18
        }
    }

    var body: some View {
        Group {
            if family == .accessoryRectangular {
                VStack(alignment: .leading, spacing: 1) {
                    Text("WOD").font(.caption2.bold())
                    Text(lines.prefix(3).joined(separator: " · "))
                        .font(.caption2)
                        .lineLimit(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(entry.wod.map { $0.date.formatted(.dateTime.weekday(.wide)) } ?? "WOD")
                            .font(.caption.weight(.heavy))
                            .textCase(.uppercase)
                            .opacity(0.85)
                        Spacer()
                        Image(systemName: "dumbbell.fill").font(.caption).opacity(0.85)
                    }
                    if entry.wod == nil {
                        Text("Couldn't load today's WOD. Open the app to retry.")
                            .font(.caption)
                    } else {
                        Text(lines.prefix(lineLimit).joined(separator: "\n"))
                            .font(family == .systemSmall ? .caption : .subheadline)
                            .fontWeight(.medium)
                            .minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .containerBackground(for: .widget) {
            if family == .accessoryRectangular {
                Color.clear
            } else {
                LinearGradient(colors: [Color(red: 1.0, green: 0.54, blue: 0.12), Color(red: 0.84, green: 0.15, blue: 0.12)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

struct WODWidget: Widget {
    let kind = "WODWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WODProvider()) { entry in
            WODWidgetView(entry: entry)
        }
        .configurationDisplayName("Today's WOD")
        .description("The workout of the day from 850 CrossFit.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

@main
struct WODLogWidgetBundle: WidgetBundle {
    var body: some Widget {
        WODWidget()
    }
}
