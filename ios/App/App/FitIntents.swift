import Foundation
import AppIntents

// Siri, Prečice, Spotlight i dugme Action. Svaka radnja otvori aplikaciju i
// stavi radnju u red (FitActionQueue); app.js je primeni kad su podaci učitani.

@available(iOS 16.0, *)
struct AddWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Dodaj čašu vode"
    static var description = IntentDescription("Upisuje 250 ml vode za danas u Fit Tracker.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        FitActionQueue.enqueue("water-250")
        return .result()
    }
}

@available(iOS 16.0, *)
struct AddCoffeeIntent: AppIntent {
    static var title: LocalizedStringResource = "Dodaj šoljicu kafe"
    static var description = IntentDescription("Upisuje jednu šoljicu kafe za danas u Fit Tracker.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        FitActionQueue.enqueue("coffee-1")
        return .result()
    }
}

@available(iOS 16.0, *)
struct BreatheIntent: AppIntent {
    static var title: LocalizedStringResource = "Vežba disanja"
    static var description = IntentDescription("Otvara vežbu disanja 4-7-8 u Fit Tracker-u.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        FitActionQueue.enqueue("breathe")
        return .result()
    }
}

@available(iOS 16.0, *)
struct OpenTodayIntent: AppIntent {
    static var title: LocalizedStringResource = "Otvori Danas"
    static var description = IntentDescription("Otvara današnji plan u Fit Tracker-u.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        FitActionQueue.enqueue("open-today")
        return .result()
    }
}

@available(iOS 16.0, *)
struct FitShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddWaterIntent(),
            phrases: [
                "Dodaj čašu vode u \(.applicationName)",
                "Voda u \(.applicationName)",
                "Add water in \(.applicationName)",
                "Log water in \(.applicationName)"
            ]
        )
        AppShortcut(
            intent: AddCoffeeIntent(),
            phrases: [
                "Dodaj kafu u \(.applicationName)",
                "Add coffee in \(.applicationName)"
            ]
        )
        AppShortcut(
            intent: BreatheIntent(),
            phrases: [
                "Vežba disanja u \(.applicationName)",
                "Breathe with \(.applicationName)"
            ]
        )
        AppShortcut(
            intent: OpenTodayIntent(),
            phrases: [
                "Otvori danas u \(.applicationName)",
                "Show today in \(.applicationName)"
            ]
        )
    }
}
