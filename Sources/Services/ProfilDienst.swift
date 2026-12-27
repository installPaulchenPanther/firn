import Foundation
import MapKit

/// Lädt Schneeprofile der letzten drei Wochen (avalanche.report) für das Gebiet der App.
@MainActor
final class ProfilDienst: ObservableObject {
    static let shared = ProfilDienst()
    nonisolated static let basis = "https://avalanche.report/profiles-app/api/profiles"
    nonisolated static let tage = 21

    @Published private(set) var profile: [ProfilEintrag] = []
    private var geladenAm: Date? = nil

    private nonisolated static var ordner: URL {
        Gelaende.ordner(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0], "schneeprofile")
    }
    private nonisolated static var listenDatei: URL { ordner.appendingPathComponent("liste.json") }

    init() {
        if let d = try? Data(contentsOf: Self.listenDatei), let p = ProfilEintrag.liste(aus: d) { profile = Self.gefiltert(p) }
    }

    nonisolated static func gefiltert(_ p: [ProfilEintrag]) -> [ProfilEintrag] {
        p.filter {
            guard let la = $0.latitude, let lo = $0.longitude else { return false }
            return la > 46.2 && la < 47.2 && lo > 12.0 && lo < 15.3 && $0.alter() <= tage
        }
        .sorted { ($0.datum ?? .distantPast) > ($1.datum ?? .distantPast) }
    }

    func aktualisieren() async {
        if let g = geladenAm, Date().timeIntervalSince(g) < 3600 { return }
        let bis = Date().addingTimeInterval(86400), von = Date().addingTimeInterval(-Double(Self.tage) * 86400)
        guard let u = URL(string: "\(Self.basis)/export?format=json&dateFrom=\(Datum.dateiDatum(von))&dateTo=\(Datum.dateiDatum(bis))"),
              let (d, a) = try? await URLSession.shared.data(from: u),
              (a as? HTTPURLResponse)?.statusCode == 200,
              let p = ProfilEintrag.liste(aus: d) else { return }
        profile = Self.gefiltert(p)
        geladenAm = Date()
        if let klein = try? JSONEncoder().encode(profile) { try? klein.write(to: Self.listenDatei, options: .atomic) }
    }

    /// Einzelnes Profil. Einmal geöffnete Profile bleiben auf dem iPhone. `neu` ist false, wenn nur die gespeicherte Fassung da ist.
    nonisolated static func laden(_ id: String) async -> (profil: Schneeprofil, neu: Bool)? {
        let name = String(id.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" })
        let datei = ordner.appendingPathComponent(name + ".xml")
        if let pfad = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let u = URL(string: "\(basis)/\(pfad)?format=xml"),
           let (d, a) = try? await URLSession.shared.data(from: u),
           (a as? HTTPURLResponse)?.statusCode == 200, let p = Schneeprofil.lesen(d) {
            try? d.write(to: datei, options: .atomic)
            return (p, true)
        }
        if let d = try? Data(contentsOf: datei), let p = Schneeprofil.lesen(d) { return (p, false) }
        return nil
    }

    /// Nächste Profile zu einem Punkt (bis 15 km, höchstens 14 Tage alt)
    func inDerNaehe(lat: Double, lon: Double) -> [(eintrag: ProfilEintrag, abstand: Double)] {
        profile.filter { $0.alter() <= 14 }
            .map { ($0, Geo.distanz(lat, lon, $0.latitude ?? 0, $0.longitude ?? 0)) }
            .filter { $0.1 <= 15_000 }
            .sorted { $0.1 < $1.1 }
            .prefix(3).map { (eintrag: $0.0, abstand: $0.1) }
    }
}

final class ProfilMarke: NSObject, MKAnnotation {
    let eintrag: ProfilEintrag
    let coordinate: CLLocationCoordinate2D
    var title: String? { eintrag.location }
    init?(_ e: ProfilEintrag) {
        guard let la = e.latitude, let lo = e.longitude else { return nil }
        eintrag = e
        coordinate = CLLocationCoordinate2D(latitude: la, longitude: lo)
    }
}

/// Der angetippte Punkt im Gelände
final class PunktMarke: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    var title: String? { "Gewählter Punkt" }
    init(_ c: CLLocationCoordinate2D) { coordinate = c }
}
