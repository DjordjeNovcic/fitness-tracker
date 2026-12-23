import WidgetKit
import SwiftUI
import AppIntents
import ActivityKit

private let brand = Color(red: 0.11, green: 0.42, blue: 0.47)
private let waterTint = Color(red: 0.20, green: 0.55, blue: 0.85)

// MARK: - Podaci

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: FitWidgetSnapshot
    let hasData: Bool
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: Date(), snapshot: .sample, hasData: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        if let stored = FitSharedStore.load() {
            completion(TodayEntry(date: Date(), snapshot: stored.forToday(), hasData: true))
        } else {
            completion(TodayEntry(date: Date(), snapshot: .sample, hasData: context.isPreview))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let stored = FitSharedStore.load()
        let entry = TodayEntry(date: Date(), snapshot: stored?.forToday() ?? FitWidgetSnapshot(date: FitWidgetSnapshot.todayKey), hasData: stored != nil)
        // Posle ponoći dan kreće od nule, pa se widget tad sam osveži.
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        completion(Timeline(entries: [entry], policy: .after(midnight.addingTimeInterval(60))))
    }
}

// MARK: - Dugme „+250 ml“ (radi bez otvaranja aplikacije)

struct WidgetAddWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Čaša vode"
    static var description = IntentDescription("Dodaje 250 ml vode; Fit Tracker ga upiše kad ga sledeći put otvoriš.")

    func perform() async throws -> some IntentResult {
        var snapshot = (FitSharedStore.load() ?? FitWidgetSnapshot(date: FitWidgetSnapshot.todayKey)).forToday()
        snapshot.waterMl += 250
        snapshot.pendingWaterMl += 250
        FitSharedStore.save(snapshot)
        return .result()
    }
}

// MARK: - Dugme „Pojedeno“ za sledeći obrok

struct WidgetMealDoneIntent: AppIntent {
    static var title: LocalizedStringResource = "Obrok pojeden"
    static var description = IntentDescription("Označi sledeći obrok kao pojeden; Fit Tracker ga upiše kad ga sledeći put otvoriš.")

    func perform() async throws -> some IntentResult {
        var snapshot = (FitSharedStore.load() ?? FitWidgetSnapshot(date: FitWidgetSnapshot.todayKey)).forToday()
        guard !snapshot.nextMealKey.isEmpty else { return .result() }
        let action = "meal-done|\(snapshot.date)|\(snapshot.nextMealKey)"
        if !snapshot.pendingMealsDone.contains(action) {
            snapshot.pendingMealsDone.append(action)
        }
        snapshot.nextMeal = ""
        snapshot.nextMealTime = ""
        snapshot.nextMealKey = ""
        FitSharedStore.save(snapshot)
        return .result()
    }
}

// MARK: - Prikaz

private func formatNumber(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: "sr_Latn_RS")
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

private func liters(_ ml: Int) -> String {
    let value = Double(ml) / 1000
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "sr_Latn_RS")
    formatter.maximumFractionDigits = 1
    formatter.minimumFractionDigits = 0
    return (formatter.string(from: NSNumber(value: value)) ?? "\(value)") + " L"
}

private func progress(_ value: Int, _ goal: Int) -> Double {
    guard goal > 0 else { return 0 }
    return min(1, max(0, Double(value) / Double(goal)))
}

struct KcalRing: View {
    let snapshot: FitWidgetSnapshot
    var lineWidth: CGFloat = 9

    var body: some View {
        let left = snapshot.kcalGoal - snapshot.kcalEaten
        ZStack {
            Circle().stroke(brand.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress(snapshot.kcalEaten, snapshot.kcalGoal))
                .stroke(brand, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(formatNumber(abs(left)))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(left >= 0 ? "kcal ostalo" : "kcal preko")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
        }
    }
}

struct WaterButton: View {
    var compact = false

    var body: some View {
        Button(intent: WidgetAddWaterIntent()) {
            Label(compact ? "+250" : "+250 ml", systemImage: "drop.fill")
                .font(.system(size: compact ? 12 : 13, weight: .semibold))
                .labelStyle(.titleAndIcon)
                .frame(maxWidth: .infinity)
        }
        .tint(waterTint)
        .buttonStyle(.bordered)
    }
}

struct MealDoneButton: View {
    let snapshot: FitWidgetSnapshot

    var body: some View {
        Button(intent: WidgetMealDoneIntent()) {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold))
                Text("\(snapshot.nextMeal)\(snapshot.nextMealTime.isEmpty ? "" : " \(snapshot.nextMealTime)")")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
        }
        .tint(.green)
        .buttonStyle(.bordered)
    }
}

struct MetricRow: View {
    let icon: String
    let tint: Color
    let title: String
    let value: String
    let fraction: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(value).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            }
            ProgressView(value: fraction).tint(tint)
        }
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry

    var body: some View {
        let snapshot = entry.snapshot
        switch family {
        case .accessoryCircular:
            Gauge(value: progress(snapshot.kcalEaten, snapshot.kcalGoal)) {
                Image(systemName: "fork.knife")
            } currentValueLabel: {
                Text(formatNumber(max(0, snapshot.kcalGoal - snapshot.kcalEaten)))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
            }
            .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("Fit Tracker").font(.system(size: 12, weight: .semibold))
                Text("\(formatNumber(max(0, snapshot.kcalGoal - snapshot.kcalEaten))) kcal ostalo")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Text("Voda \(liters(snapshot.waterMl)) od \(liters(snapshot.waterGoalMl))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        case .accessoryInline:
            Text("\(formatNumber(max(0, snapshot.kcalGoal - snapshot.kcalEaten))) kcal · \(liters(snapshot.waterMl))")
        case .systemMedium:
            HStack(spacing: 14) {
                KcalRing(snapshot: snapshot, lineWidth: 10)
                    .frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 7) {
                    MetricRow(icon: "bolt.fill", tint: .orange, title: "Proteini",
                              value: "\(snapshot.proteinEaten)/\(snapshot.proteinGoal) g",
                              fraction: progress(snapshot.proteinEaten, snapshot.proteinGoal))
                    MetricRow(icon: "drop.fill", tint: waterTint, title: "Voda",
                              value: "\(liters(snapshot.waterMl))/\(liters(snapshot.waterGoalMl))",
                              fraction: progress(snapshot.waterMl, snapshot.waterGoalMl))
                    MetricRow(icon: "figure.walk", tint: .green, title: "Koraci",
                              value: formatNumber(snapshot.steps),
                              fraction: progress(snapshot.steps, snapshot.stepsGoal))
                    HStack(spacing: 6) {
                        if !snapshot.nextMeal.isEmpty && !snapshot.nextMealKey.isEmpty {
                            MealDoneButton(snapshot: snapshot)
                        } else if snapshot.burnKcal > 0 {
                            Label("\(formatNumber(snapshot.burnKcal)) kcal trening", systemImage: "flame.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.orange)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        } else {
                            Spacer(minLength: 0)
                        }
                        WaterButton(compact: true).frame(width: 84)
                    }
                }
            }
        default:
            VStack(spacing: 8) {
                KcalRing(snapshot: snapshot)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 4) {
                    Image(systemName: "drop.fill").font(.system(size: 10)).foregroundStyle(waterTint)
                    Text(liters(snapshot.waterMl)).font(.system(size: 11, weight: .semibold, design: .rounded))
                    Spacer(minLength: 0)
                }
                WaterButton(compact: true)
            }
        }
    }
}

struct TodayWidget: Widget {
    let kind = "FitTodayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Danas")
        .description("Kalorije, proteini, voda i koraci za danas, sa dugmićima za čašu vode i sledeći obrok.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Tajmer odmora (Live Activity)

private func countdownRange(_ endsAt: Date) -> ClosedRange<Date> {
    let now = Date()
    return now...max(now, endsAt)
}

struct RestTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestTimerAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(brand)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Odmor").font(.system(size: 15, weight: .semibold))
                    Text(context.state.label).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(timerInterval: countdownRange(context.state.endsAt), countsDown: true)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 96, alignment: .trailing)
            }
            .padding(16)
            .activityBackgroundTint(Color(.systemBackground).opacity(0.85))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Odmor", systemImage: "timer").font(.system(size: 15, weight: .semibold))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: countdownRange(context.state.endsAt), countsDown: true)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .frame(width: 80, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.label).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(brand)
            } compactTrailing: {
                Text(timerInterval: countdownRange(context.state.endsAt), countsDown: true)
                    .monospacedDigit()
                    .frame(width: 44)
            } minimal: {
                Image(systemName: "timer").foregroundStyle(brand)
            }
        }
    }
}

@main
struct FitWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        RestTimerLiveActivity()
    }
}
