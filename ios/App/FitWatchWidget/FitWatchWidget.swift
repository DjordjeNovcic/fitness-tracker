import WidgetKit
import SwiftUI

/// Komplikacije za brojčanik sata (i Smart Stack): preostale kalorije, voda,
/// proteini. Čitaju snimak „Danas“ koji aplikacija na satu sačuva kad ga
/// dobije od telefona (FitSharedStore, zajednički keychain).
struct WatchEntry: TimelineEntry {
    let date: Date
    let snapshot: FitWidgetSnapshot
}

struct WatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchEntry {
        WatchEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchEntry) -> Void) {
        let stored = FitSharedStore.load()?.forToday()
        completion(WatchEntry(date: Date(), snapshot: stored ?? .sample))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntry>) -> Void) {
        let snapshot = FitSharedStore.load()?.forToday() ?? FitWidgetSnapshot(date: FitWidgetSnapshot.todayKey)
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        // Posle ponoći brojevi kreću od nule.
        completion(Timeline(entries: [WatchEntry(date: Date(), snapshot: snapshot)], policy: .after(midnight.addingTimeInterval(60))))
    }
}

private let kcalGradient = Gradient(colors: [Color(red: 1.0, green: 0.70, blue: 0.42), Color(red: 1.0, green: 0.37, blue: 0.54)])
private let proteinColor = Color(red: 0.50, green: 0.89, blue: 0.69)
private let waterColor = Color(red: 0.49, green: 0.78, blue: 1.0)
private let petrol = Color(red: 0.04, green: 0.26, blue: 0.32)

private func number(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: "sr_Latn_RS")
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

private func liters(_ ml: Int) -> String {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "sr_Latn_RS")
    formatter.maximumFractionDigits = 1
    formatter.minimumFractionDigits = 0
    return (formatter.string(from: NSNumber(value: Double(ml) / 1000)) ?? "0") + " L"
}

private func fraction(_ value: Int, _ goal: Int) -> Double {
    guard goal > 0 else { return 0 }
    return min(1, max(0, Double(value) / Double(goal)))
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchEntry

    var body: some View {
        let snapshot = entry.snapshot
        let left = max(0, snapshot.kcalGoal - snapshot.kcalEaten)
        let kcalFraction = fraction(snapshot.kcalEaten, snapshot.kcalGoal)
        switch family {
        case .accessoryCircular:
            Gauge(value: kcalFraction) {
                Image(systemName: "fork.knife")
            } currentValueLabel: {
                Text(number(left))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
            }
            .gaugeStyle(.accessoryCircular)
            .tint(kcalGradient)
        case .accessoryCorner:
            Text(number(left))
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .widgetCurvesContent()
                .widgetLabel {
                    Gauge(value: kcalFraction) {
                        Text("kcal")
                    }
                    .tint(kcalGradient)
                }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "fork.knife")
                    Text("\(number(left)) kcal ostalo")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Gauge(value: kcalFraction) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .tint(kcalGradient)
                HStack(spacing: 8) {
                    Label("\(snapshot.proteinEaten)/\(snapshot.proteinGoal) g", systemImage: "bolt.fill")
                        .foregroundStyle(proteinColor)
                    Label(liters(snapshot.waterMl), systemImage: "drop.fill")
                        .foregroundStyle(waterColor)
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
        default:
            Text("\(number(left)) kcal · \(liters(snapshot.waterMl))")
        }
    }
}

struct FitComplication: Widget {
    let kind = "FitWatchComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchProvider()) { entry in
            ComplicationView(entry: entry)
                .containerBackground(petrol.gradient, for: .widget)
        }
        .configurationDisplayName("Fit Tracker")
        .description("Preostale kalorije, proteini i voda za danas.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct FitWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        FitComplication()
    }
}
