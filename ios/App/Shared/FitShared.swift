import Foundation
import Security
#if canImport(ActivityKit) && os(iOS)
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
    /// Kalorije treninga danas (Zdravlje), osvežava ih i pozadina.
    var burnKcal: Int = 0
    /// Ključ sledećeg obroka (kako ga app zove) za dugme „Pojedeno“.
    var nextMealKey: String = ""
    /// Obroci označeni kao pojedeni na widgetu; app ih upiše pri otvaranju.
    var pendingMealsDone: [String] = []

    enum CodingKeys: String, CodingKey {
        case date, kcalEaten, kcalGoal, proteinEaten, proteinGoal, waterMl, waterGoalMl, steps, stepsGoal
        case nextMeal, nextMealTime, updatedAt, pendingWaterMl, burnKcal, nextMealKey, pendingMealsDone
    }

    init(date: String = "", kcalEaten: Int = 0, kcalGoal: Int = 0, proteinEaten: Int = 0, proteinGoal: Int = 0,
         waterMl: Int = 0, waterGoalMl: Int = 2500, steps: Int = 0, stepsGoal: Int = 10000,
         nextMeal: String = "", nextMealTime: String = "", updatedAt: Double = 0, pendingWaterMl: Int = 0) {
        self.date = date
        self.kcalEaten = kcalEaten
        self.kcalGoal = kcalGoal
        self.proteinEaten = proteinEaten
        self.proteinGoal = proteinGoal
        self.waterMl = waterMl
        self.waterGoalMl = waterGoalMl
        self.steps = steps
        self.stepsGoal = stepsGoal
        self.nextMeal = nextMeal
        self.nextMealTime = nextMealTime
        self.updatedAt = updatedAt
        self.pendingWaterMl = pendingWaterMl
    }

    /// Stari snimci (pre novih polja) se i dalje čitaju.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = (try? c.decode(String.self, forKey: .date)) ?? ""
        kcalEaten = (try? c.decode(Int.self, forKey: .kcalEaten)) ?? 0
        kcalGoal = (try? c.decode(Int.self, forKey: .kcalGoal)) ?? 0
        proteinEaten = (try? c.decode(Int.self, forKey: .proteinEaten)) ?? 0
        proteinGoal = (try? c.decode(Int.self, forKey: .proteinGoal)) ?? 0
        waterMl = (try? c.decode(Int.self, forKey: .waterMl)) ?? 0
        waterGoalMl = (try? c.decode(Int.self, forKey: .waterGoalMl)) ?? 2500
        steps = (try? c.decode(Int.self, forKey: .steps)) ?? 0
        stepsGoal = (try? c.decode(Int.self, forKey: .stepsGoal)) ?? 10000
        nextMeal = (try? c.decode(String.self, forKey: .nextMeal)) ?? ""
        nextMealTime = (try? c.decode(String.self, forKey: .nextMealTime)) ?? ""
        updatedAt = (try? c.decode(Double.self, forKey: .updatedAt)) ?? 0
        pendingWaterMl = (try? c.decode(Int.self, forKey: .pendingWaterMl)) ?? 0
        burnKcal = (try? c.decode(Int.self, forKey: .burnKcal)) ?? 0
        nextMealKey = (try? c.decode(String.self, forKey: .nextMealKey)) ?? ""
        pendingMealsDone = (try? c.decode([String].self, forKey: .pendingMealsDone)) ?? []
    }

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
        fresh.burnKcal = 0
        fresh.nextMealKey = ""
        fresh.pendingMealsDone = []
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

#if canImport(ActivityKit) && os(iOS)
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
