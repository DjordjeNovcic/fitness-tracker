import UIKit
import Capacitor

/// Glavni ekran aplikacije: Capacitor WebView + plugin-i koji žive u samom
/// app projektu (nisu npm paketi), pa se registruju ručno.
class MainViewController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(FitHealthPlugin())
        bridge?.registerPluginInstance(FitAppPlugin())
    }
}
