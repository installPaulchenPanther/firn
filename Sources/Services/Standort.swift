import Foundation
import CoreLocation

@MainActor
final class Standort: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var position: CLLocation? = nil
    @Published private(set) var erlaubt: Bool = false
    private let manager = CLLocationManager()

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

    func stoppen() { manager.stopUpdatingLocation() }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        Task { @MainActor in self.position = l }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        Task { @MainActor in
            self.erlaubt = [.authorizedWhenInUse, .authorizedAlways].contains(s)
            if self.erlaubt { self.manager.startUpdatingLocation() }
        }
    }
}
