import Foundation
import WatchConnectivity
import UIKit
import LocalAuthentication
import WidgetKit
import ActivityKit
import Capacitor

/// Red radnji koje stižu spolja (Siri, prečice, dugme Action), dok WebView
/// možda još nije spreman. JS ih pokupi sa takePendingActions.
enum FitActionQueue {
    static let key = "ft.pendingActions"
    static let notification = Notification.Name("FitTrackerPendingAction")

    static func enqueue(_ action: String) {
        let defaults = UserDefaults.standard
        var list = defaults.stringArray(forKey: key) ?? []
        list.append(action)
        defaults.set(Array(list.suffix(20)), forKey: key)
        NotificationCenter.default.post(name: notification, object: nil)
    }

    static func drain() -> [String] {
        let defaults = UserDefaults.standard
        let list = defaults.stringArray(forKey: key) ?? []
        defaults.removeObject(forKey: key)
        return list
    }
}

/// Stvari na nivou aplikacije: Face ID zaključavanje, otvaranje Podešavanja i
/// Zdravlja, radnje iz Siri/prečica.
@objc(FitAppPlugin)
public class FitAppPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "FitAppPlugin"
    public let jsName = "FitApp"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "openSystem", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "biometryType", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "authenticate", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "takePendingActions", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "updateWidget", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "startRestTimer", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "endRestTimer", returnType: CAPPluginReturnPromise)
    ]

    private var observer: NSObjectProtocol?

    override public func load() {
        observer = NotificationCenter.default.addObserver(forName: FitActionQueue.notification, object: nil, queue: .main) { [weak self] _ in
            self?.notifyListeners("pendingAction", data: [:])
        }
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    @objc func takePendingActions(_ call: CAPPluginCall) {
        var actions = FitActionQueue.drain()
        // Čaše vode dodate dugmetom na widgetu.
        if var snapshot = FitSharedStore.load(), snapshot.pendingWaterMl > 0 || !snapshot.pendingMealsDone.isEmpty {
            if snapshot.date == FitWidgetSnapshot.todayKey {
                let glasses = min(20, snapshot.pendingWaterMl / 250)
                actions.append(contentsOf: Array(repeating: "water-250", count: glasses))
            }
            // Obroci označeni na widgetu (JS sam proveri datum).
            actions.append(contentsOf: snapshot.pendingMealsDone)
            snapshot.pendingWaterMl = 0
            snapshot.pendingMealsDone = []
            FitSharedStore.save(snapshot)
        }
        call.resolve(["actions": actions])
    }

    /// Snimak „Danas“ za widget. Čuva čaše dodate na widgetu koje app još
    /// nije pokupila, da broj na widgetu ne skoči unazad.
    @objc func updateWidget(_ call: CAPPluginCall) {
        let previous = FitSharedStore.load()
        var snapshot = FitWidgetSnapshot()
        snapshot.date = call.getString("date") ?? FitWidgetSnapshot.todayKey
        snapshot.kcalEaten = call.getInt("kcalEaten") ?? 0
        snapshot.kcalGoal = call.getInt("kcalGoal") ?? 0
        snapshot.proteinEaten = call.getInt("proteinEaten") ?? 0
        snapshot.proteinGoal = call.getInt("proteinGoal") ?? 0
        snapshot.waterGoalMl = call.getInt("waterGoalMl") ?? 2500
        snapshot.steps = call.getInt("steps") ?? 0
        snapshot.stepsGoal = call.getInt("stepsGoal") ?? 10000
        snapshot.nextMeal = call.getString("nextMeal") ?? ""
        snapshot.nextMealTime = call.getString("nextMealTime") ?? ""
        snapshot.nextMealKey = call.getString("nextMealKey") ?? ""
        snapshot.burnKcal = call.getInt("burnKcal") ?? 0
        snapshot.updatedAt = Date().timeIntervalSince1970
        let pending = (previous?.date == snapshot.date) ? (previous?.pendingWaterMl ?? 0) : 0
        snapshot.pendingWaterMl = pending
        // Obrok označen na widgetu, a app ga još nije pokupila: ne vraćaj dugme.
        let pendingMeals = (previous?.date == snapshot.date) ? (previous?.pendingMealsDone ?? []) : []
        snapshot.pendingMealsDone = pendingMeals
        if pendingMeals.contains(where: { $0.hasSuffix("|\(snapshot.nextMealKey)") }) {
            snapshot.nextMeal = ""
            snapshot.nextMealTime = ""
            snapshot.nextMealKey = ""
        }
        snapshot.waterMl = (call.getInt("waterMl") ?? 0) + pending
        let saved = FitSharedStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        FitWatchLink.shared.send(snapshot)
        call.resolve(["saved": saved])
    }

    /// { seconds, label } → Live Activity sa odbrojavanjem odmora.
    @objc func startRestTimer(_ call: CAPPluginCall) {
        let seconds = max(5, min(3600, call.getInt("seconds") ?? 90))
        let label = call.getString("label") ?? "Sledeća serija"
        guard #available(iOS 16.2, *) else {
            call.resolve(["started": false])
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            call.resolve(["started": false, "reason": "disabled"])
            return
        }
        let endsAt = Date().addingTimeInterval(TimeInterval(seconds))
        Task {
            for activity in Activity<RestTimerAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            let state = RestTimerAttributes.ContentState(endsAt: endsAt, label: label)
            let content = ActivityContent(state: state, staleDate: endsAt.addingTimeInterval(5))
            do {
                _ = try Activity.request(attributes: RestTimerAttributes(title: "Odmor"), content: content, pushType: nil)
                call.resolve(["started": true])
            } catch {
                call.resolve(["started": false, "reason": error.localizedDescription])
            }
        }
    }

    @objc func endRestTimer(_ call: CAPPluginCall) {
        guard #available(iOS 16.2, *) else {
            call.resolve()
            return
        }
        Task {
            for activity in Activity<RestTimerAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            call.resolve()
        }
    }

    /// Otvara Podešavanja aplikacije (dozvole za obaveštenja) ili app Zdravlje.
    @objc func openSystem(_ call: CAPPluginCall) {
        let target = call.getString("target") ?? "settings"
        let address = target == "health" ? "x-apple-health://" : UIApplication.openSettingsURLString
        DispatchQueue.main.async {
            guard let url = URL(string: address) else {
                call.resolve(["opened": false])
                return
            }
            UIApplication.shared.open(url, options: [:]) { opened in
                call.resolve(["opened": opened])
            }
        }
    }

    @objc func biometryType(_ call: CAPPluginCall) {
        let context = LAContext()
        var error: NSError?
        let canUse = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        var type = "none"
        switch context.biometryType {
        case .faceID: type = "faceID"
        case .touchID: type = "touchID"
        default: type = canUse ? "passcode" : "none"
        }
        call.resolve(["type": type, "available": canUse])
    }

    /// Face ID / Touch ID, sa šifrom telefona kao rezervom.
    @objc func authenticate(_ call: CAPPluginCall) {
        let reason = call.getString("reason") ?? "Otključaj Fit Tracker"
        DispatchQueue.main.async {
            let context = LAContext()
            context.localizedCancelTitle = "Otkaži"
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, error in
                if success {
                    call.resolve(["ok": true])
                } else {
                    let code = (error as? LAError)?.code
                    call.resolve(["ok": false, "cancelled": code == .userCancel || code == .appCancel || code == .systemCancel])
                }
            }
        }
    }
}


/// Veza sa Apple Watch-om. Telefon šalje poslednji snimak „Danas“
/// (applicationContext: sat uvek ima najnovije, i kad nije bio u dometu).
/// Sat šalje radnje („water-250“, „meal-done|datum|obrok“) koje idu istim
/// putem kao dugmad na widgetu: u snimak, pa ih app upiše pri otvaranju.
final class FitWatchLink: NSObject, WCSessionDelegate {
    static let shared = FitWatchLink()
    private var pending: FitWidgetSnapshot?

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ snapshot: FitWidgetSnapshot) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            pending = snapshot
            return
        }
        guard session.isPaired, session.isWatchAppInstalled,
              let data = try? JSONEncoder().encode(snapshot) else { return }
        try? session.updateApplicationContext(["snapshot": data, "sentAt": Date().timeIntervalSince1970])
    }

    private func handle(_ payload: [String: Any]) {
        guard let action = payload["action"] as? String else { return }
        DispatchQueue.main.async {
            var snapshot = (FitSharedStore.load() ?? FitWidgetSnapshot(date: FitWidgetSnapshot.todayKey)).forToday()
            if action == "water-250" {
                snapshot.waterMl += 250
                snapshot.pendingWaterMl += 250
            } else if action.hasPrefix("meal-done|") {
                if !snapshot.pendingMealsDone.contains(action) {
                    snapshot.pendingMealsDone.append(action)
                }
                if action.hasSuffix("|\(snapshot.nextMealKey)") {
                    snapshot.nextMeal = ""
                    snapshot.nextMealTime = ""
                    snapshot.nextMealKey = ""
                }
            } else {
                return
            }
            FitSharedStore.save(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
            self.send(snapshot)
            // Ako je app otvorena, JS odmah pokupi (takePendingActions).
            NotificationCenter.default.post(name: FitActionQueue.notification, object: nil)
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let snapshot = pending {
            pending = nil
            DispatchQueue.main.async { self.send(snapshot) }
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        handle(message)
        replyHandler(["ok": true])
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }
}
