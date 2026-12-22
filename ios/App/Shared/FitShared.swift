import Foundation
import Security
#if canImport(ActivityKit)
import ActivityKit
#endif

/// „Danas“ za widget. App ga upisuje (FitApp.updateWidget), widget ga čita.
/// Deli se preko zajedničke keychain grupe (TEAMID.com.djordjenovcic.fittracker.shared),
/// jer ona, za razliku od App Group-a, ne traži registraciju na developer portalu.
struct FitWidgetSnapshot: Codable {
    var date: String = ""
    var kcalEaten: Int = 0
    var kcalGoal: Int = 0
    var proteinEaten: Int = 0
    var proteinGoal: Int = 0
    var waterMl: Int = 0
    var waterGoalMl: Int = 2500
    var steps: Int = 0
    var stepsGoal: Int = 10000
    var nextMeal: String = ""
    var nextMealTime: String = ""
    var updatedAt: Double = 0
    /// Čaše vode dodate iz widgeta; app ih upiše pri sledećem otvaranju.
    var pendingWaterMl: Int = 0

    static var todayKey: String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    /// Posle ponoći: ciljevi ostaju, dnevni brojevi kreću od nule.
    func forToday() -> FitWidgetSnapshot {
        let today = FitWidgetSnapshot.todayKey
        guard date != today else { return self }
        var fresh = self
        fresh.date = today
        fresh.kcalEaten = 0
        fresh.proteinEaten = 0
        fresh.waterMl = 0
        fresh.steps = 0
        fresh.nextMeal = ""
        fresh.nextMealTime = ""
        fresh.pendingWaterMl = 0
        return fresh
    }

    static var sample: FitWidgetSnapshot {
        FitWidgetSnapshot(date: todayKey, kcalEaten: 1240, kcalGoal: 2100, proteinEaten: 96, proteinGoal: 160,
                          waterMl: 1500, waterGoalMl: 3000, steps: 6421, stepsGoal: 10000,
                          nextMeal: "Ručak", nextMealTime: "14:00", updatedAt: 0, pendingWaterMl: 0)
    }
}

enum FitSharedStore {
    private static let service = "com.djordjenovcic.fittracker.widget"
    private static let account = "today"

    /// TEAMID iz Info.plist-a (build podešavanje DEVELOPMENT_TEAM).
    private static var accessGroup: String? {
        guard let team = Bundle.main.object(forInfoDictionaryKey: "FitTeamID") as? String,
              !team.isEmpty, !team.hasPrefix("$") else { return nil }
        return "\(team).com.djordjenovcic.fittracker.shared"
    }

    private static func baseQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if let group = accessGroup {
            query[kSecAttrAccessGroup as String] = group
        }
        return query
    }

    static func load() -> FitWidgetSnapshot? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var output: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &output) == errSecSuccess,
              let data = output as? Data else { return nil }
        return try? JSONDecoder().decode(FitWidgetSnapshot.self, from: data)
    }

    @discardableResult
    static func save(_ snapshot: FitWidgetSnapshot) -> Bool {
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        let query = baseQuery()
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            attributes.forEach { add[$0.key] = $0.value }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        return status == errSecSuccess
    }
}

#if canImport(ActivityKit)
/// Tajmer odmora između serija: Live Activity na zaključanom ekranu i u
/// Dynamic Island-u. Odbrojavanje crta sam sistem (Text(timerInterval:)).
@available(iOS 16.1, *)
struct RestTimerAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var endsAt: Date
        var label: String
    }

    var title: String
}
#endif
