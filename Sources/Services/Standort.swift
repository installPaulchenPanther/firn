import Foundation
import CoreLocation
import WidgetKit

@MainActor
final class Standort: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var position: CLLocation? = nil
    @Published private(set) var erlaubt: Bool = false
    private let manager = CLLocationManager()
    private var widgetStand: CLLocation? = nil

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        erlaubt = [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus)
    }

    func starten() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
    }

    /// Bei offener App misst das Widget mit: nach 100 m oder zehn Minuten.
    private func widgetAuffrischen(_ l: CLLocation) {
        if let v = widgetStand, l.distance(from: v) < 100, l.timestamp.timeIntervalSince(v.timestamp) < 600 { return }
        widgetStand = l
        WidgetCenter.shared.reloadTimelines(ofKind: "standort")
    }

    func stoppen() { manager.stopUpdatingLocation() }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        Task { @MainActor in self.position = l; self.widgetAuffrischen(l) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        Task { @MainActor in
            self.erlaubt = [.authorizedWhenInUse, .authorizedAlways].contains(s)
            if self.erlaubt { self.manager.startUpdatingLocation() }
        }
    }
}
