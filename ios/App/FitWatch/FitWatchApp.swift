import SwiftUI
import WatchConnectivity
import WidgetKit

/// Fit Tracker na satu: „Danas“ stiže sa telefona (WatchConnectivity,
/// applicationContext = poslednji snimak), a dugmad šalju radnju nazad
/// (čaša vode, obrok pojeden). Telefon ih upiše isto kao dugmad na widgetu.
@main
struct FitWatchApp: App {
    @StateObject private var model = WatchModel.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(model)
        }
    }
}

final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchModel()
    private static let storeKey = "ft.watch.snapshot"

    @Published var snapshot: FitWidgetSnapshot

    override init() {
        if let data = UserDefaults.standard.data(forKey: WatchModel.storeKey),
           let stored = try? JSONDecoder().decode(FitWidgetSnapshot.self, from: data) {
            snapshot = stored
        } else {
            snapshot = FitWidgetSnapshot(date: FitWidgetSnapshot.todayKey)
        }
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    var today: FitWidgetSnapshot { snapshot.forToday() }
    var hasData: Bool { snapshot.updatedAt > 0 }

    private func save(_ value: FitWidgetSnapshot) {
        snapshot = value
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: WatchModel.storeKey)
        }
        // Komplikacije čitaju isti snimak.
        FitSharedStore.save(value)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func apply(_ context: [String: Any]) {
        guard let data = context["snapshot"] as? Data,
              let incoming = try? JSONDecoder().decode(FitWidgetSnapshot.self, from: data) else { return }
        DispatchQueue.main.async {
            self.save(incoming)
        }
    }

    func addWater() {
        var value = today
        value.waterMl += 250
        save(value)
        send(["action": "water-250"])
    }

    func mealDone() {
        var value = today
        guard !value.nextMealKey.isEmpty else { return }
        let action = "meal-done|\(value.date)|\(value.nextMealKey)"
        value.nextMeal = ""
        value.nextMealTime = ""
        value.nextMealKey = ""
        save(value)
        send(["action": action])
    }

    /// Odmah ako je telefon dostupan, inače u red (stigne čim se povežu).
    private func send(_ payload: [String: Any]) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { _ in
                session.transferUserInfo(payload)
            }
        } else {
            session.transferUserInfo(payload)
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        apply(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        apply(applicationContext)
    }
}

// MARK: - Izgled

private let petrol = LinearGradient(
    colors: [Color(red: 0.055, green: 0.345, blue: 0.412), Color(red: 0.027, green: 0.192, blue: 0.235)],
    startPoint: .top, endPoint: .bottom
)
private let kcalColors = [Color(red: 1.0, green: 0.70, blue: 0.42), Color(red: 1.0, green: 0.37, blue: 0.54)]
private let proteinColor = Color(red: 0.50, green: 0.89, blue: 0.69)
private let waterColor = Color(red: 0.49, green: 0.78, blue: 1.0)

private func number(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: "sr_Latn_RS")
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

private func liters(_ ml: Int) -> String {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "sr_Latn_RS")
    formatter.maximumFractionDigits = 2
    formatter.minimumFractionDigits = 0
    return (formatter.string(from: NSNumber(value: Double(ml) / 1000)) ?? "0") + " L"
}

private func fraction(_ value: Int, _ goal: Int) -> Double {
    guard goal > 0 else { return 0 }
    return min(1, max(0, Double(value) / Double(goal)))
}

struct WatchRootView: View {
    @EnvironmentObject private var model: WatchModel

    var body: some View {
        if !model.hasData {
            VStack(spacing: 8) {
                Image(systemName: "iphone")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(proteinColor)
                Text("Otvori Fit Tracker na telefonu")
                    .font(.system(size: 15, weight: .semibold))
                    .multilineTextAlignment(.center)
                Text("Sat dobije današnje brojeve čim se aplikacija na telefonu učita.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .containerBackground(petrol, for: .navigation)
        } else {
            let today = model.today
            TabView {
                KcalPage(snapshot: today)
                    .containerBackground(petrol, for: .tabView)
                WaterPage(snapshot: today, add: model.addWater)
                    .containerBackground(petrol, for: .tabView)
                MealPage(snapshot: today, done: model.mealDone)
                    .containerBackground(petrol, for: .tabView)
            }
            .tabViewStyle(.verticalPage)
        }
    }
}

struct KcalPage: View {
    let snapshot: FitWidgetSnapshot

    var body: some View {
        let left = snapshot.kcalGoal - snapshot.kcalEaten
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 11)
                Circle()
                    .trim(from: 0, to: fraction(snapshot.kcalEaten, snapshot.kcalGoal))
                    .stroke(AngularGradient(colors: kcalColors, center: .center),
                            style: StrokeStyle(lineWidth: 11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Circle()
                    .inset(by: 14)
                    .trim(from: 0, to: fraction(snapshot.proteinEaten, snapshot.proteinGoal))
                    .stroke(proteinColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(number(abs(left)))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(left >= 0 ? "kcal ostalo" : "kcal preko")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 22)
            }
            .frame(maxHeight: 120)
            HStack(spacing: 10) {
                Label("\(snapshot.proteinEaten)/\(snapshot.proteinGoal) g", systemImage: "bolt.fill")
                    .foregroundStyle(proteinColor)
                if snapshot.burnKcal > 0 {
                    Label(number(snapshot.burnKcal), systemImage: "flame.fill")
                        .foregroundStyle(.orange)
                }
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .navigationTitle("Danas")
    }
}

struct WaterPage: View {
    let snapshot: FitWidgetSnapshot
    let add: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "drop.fill").foregroundStyle(waterColor)
                Text(liters(snapshot.waterMl))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text("/ \(liters(snapshot.waterGoalMl))")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: fraction(snapshot.waterMl, snapshot.waterGoalMl))
                .tint(waterColor)
            Button(action: add) {
                Label("+250 ml", systemImage: "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(waterColor.opacity(0.85))
            Label("\(number(snapshot.steps)) koraka", systemImage: "figure.walk")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .navigationTitle("Voda")
    }
}

struct MealPage: View {
    let snapshot: FitWidgetSnapshot
    let done: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if snapshot.nextMeal.isEmpty || snapshot.nextMealKey.isEmpty {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(proteinColor)
                Text("Nema obroka na čekanju")
                    .font(.system(size: 15, weight: .semibold))
                    .multilineTextAlignment(.center)
                Text("\(number(snapshot.kcalEaten)) od \(number(snapshot.kcalGoal)) kcal")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                Text("Sledeće")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(snapshot.nextMeal)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !snapshot.nextMealTime.isEmpty {
                    Label(snapshot.nextMealTime, systemImage: "clock")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Button(action: done) {
                    Label("Pojedeno", systemImage: "checkmark")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
            }
        }
        .padding(.horizontal, 4)
        .navigationTitle("Obrok")
    }
}
