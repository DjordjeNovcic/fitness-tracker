import Foundation
import UIKit
import LocalAuthentication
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
        CAPPluginMethod(name: "takePendingActions", returnType: CAPPluginReturnPromise)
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
        call.resolve(["actions": FitActionQueue.drain()])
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
