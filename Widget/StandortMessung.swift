import Foundation
import CoreLocation

/// Was das Widget zeigt. Wird gespeichert, damit ohne Netz oder Standort der letzte Stand bleibt.
struct WidgetStand: Codable, Equatable {
    /// Zeitpunkt der Standortmessung
    var zeit: Date
    var lat: Double
    var lon: Double
    var hoehe: Double
    var neigung: Double
    var exposition: Double
    var region: String?
    var regionName: String
    var stufe: Int
    var richtwert: Double
    var ampel: Int
    var unguenstig: Bool
    var probleme: [String]
    /// Tag, für den der Lawinenbericht gilt
    var berichtTag: Date?

    static let beispiel = WidgetStand(zeit: Date(), lat: 46.9, lon: 13.4, hoehe: 2140, neigung: 32, exposition: 45, region: "AT-02",
                                      regionName: "Region", stufe: 2, richtwert: 39, ampel: 0, unguenstig: true,
                                      probleme: ["Triebschnee"], berichtTag: Date())

    private static let schluessel = "widget.stand"
    static var letzter: WidgetStand? {
        UserDefaults.standard.data(forKey: schluessel).flatMap { try? JSONDecoder().decode(WidgetStand.self, from: $0) }
    }
    func sichern() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.schluessel) }
    }
}

enum WidgetProblem: String { case keineFreigabe, keinStandort, keineDaten }

/// Fragt den Standort einmal ab. Antwortet nach spätestens acht Sekunden, notfalls mit dem letzten bekannten Ort.
@MainActor
final class OrtAbfrage: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var antwort: CheckedContinuation<CLLocation?, Never>? = nil

    static func erlaubt() -> Bool {
        let m = CLLocationManager()
        return [.authorizedWhenInUse, .authorizedAlways].contains(m.authorizationStatus) && m.isAuthorizedForWidgetUpdates
    }

    func ort() async -> CLLocation? {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        return await withCheckedContinuation { c in
            antwort = c
            manager.requestLocation()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                self.fertig(self.manager.location)
            }
        }
    }

    private func fertig(_ l: CLLocation?) {
        antwort?.resume(returning: l)
        antwort = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let l = locations.last
        Task { @MainActor in self.fertig(l) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.fertig(self.manager.location) }
    }
}

enum StandortMessung {
    /// Misst neu. Klappt etwas nicht, kommt der letzte Stand mit dem Grund zurück.
    static func messen() async -> (stand: WidgetStand?, problem: WidgetProblem?) {
        guard await OrtAbfrage.erlaubt() else { return (WidgetStand.letzter, .keineFreigabe) }
        guard let ort = await OrtAbfrage().ort() else { return (WidgetStand.letzter, .keinStandort) }
        let c = ort.coordinate
        guard let p = await Gelaende.punktSparsam(lat: c.latitude, lon: c.longitude) else { return (WidgetStand.letzter, .keineDaten) }
        let region = Regionen.region(bei: c)
        var b: (bulletin: Bulletin, tag: Date)? = nil
        if let r = region { b = await bericht(region: r.id) }
        let u = Punktbericht.bewerte(neigung: p.grad, hoehe: p.hoehe, exposition: p.exposition, bulletin: b?.bulletin)
        let s = WidgetStand(zeit: ort.timestamp, lat: c.latitude, lon: c.longitude, hoehe: p.hoehe, neigung: p.grad, exposition: p.exposition,
                            region: region?.id, regionName: region?.name ?? "Ohne Lawinenregion", stufe: u.stufe, richtwert: u.richtwert,
                            ampel: u.ampel.rawValue, unguenstig: u.lage == .unguenstig,
                            probleme: u.probleme.filter(\.trifftZu).map { Lawine.problemName($0.problem.problemType) }, berichtTag: b?.tag)
        s.sichern()
        return (s, nil)
    }

    /// Nur der Bericht des eigenen Landes. Ohne Netz der zuletzt geladene, aber höchstens vom Vortag.
    static func bericht(region: String) async -> (bulletin: Bulletin, tag: Date)? {
        guard let land = Regionen.berichte.first(where: { region.hasPrefix($0) }) else { return nil }
        for tag in Lawine.berichtTage(Date()) {
            let d = Datum.dateiDatum(tag)
            let datei = Gelaende.ordner(Gelaende.cacheBasis, "berichte").appendingPathComponent("\(d)-\(land).json")
            var roh: Data? = nil
            if let u = URL(string: "https://static.avalanche.report/eaws_bulletins/\(d)/\(d)-\(land).de.json") {
                var anfrage = URLRequest(url: u)
                anfrage.timeoutInterval = 10
                if let (x, a) = try? await URLSession.shared.data(for: anfrage), (a as? HTTPURLResponse)?.statusCode == 200 {
                    roh = x
                    try? x.write(to: datei, options: .atomic)
                }
            }
            if roh == nil { roh = try? Data(contentsOf: datei) }
            if let r = roh, let e = try? JSONDecoder().decode(EAWSAntwort.self, from: r),
               let b = e.bulletins.first(where: { $0.gilt(fuer: region) }) { return (b, tag) }
        }
        return nil
    }
}
