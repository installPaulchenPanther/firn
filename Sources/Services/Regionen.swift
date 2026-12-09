import Foundation
import CoreLocation

/// Lawinen-Mikroregionen (EAWS, CC0) für Kärnten, Slowenien, Friaul, Veneto (Norden), Südtirol (Osten) und Osttirol, im App-Paket als regionen.json.
struct Mikroregion: Codable, Identifiable {
    let id: String
    let name: String
    /// Polygone: [Polygon][Ring][Punkt][lon, lat]
    let polygone: [[[[Double]]]]

    func enthaelt(_ c: CLLocationCoordinate2D) -> Bool {
        for poly in polygone {
            guard let aussen = poly.first else { continue }
            if Geo.enthaelt(aussen, lat: c.latitude, lon: c.longitude)
                && !poly.dropFirst().contains(where: { Geo.enthaelt($0, lat: c.latitude, lon: c.longitude) }) {
                return true
            }
        }
        return false
    }
}

enum Regionen {
    static let alle: [Mikroregion] = {
        guard let url = Bundle.main.url(forResource: "regionen", withExtension: "json"),
              let d = try? Data(contentsOf: url),
              let r = try? JSONDecoder().decode([Mikroregion].self, from: d) else { return [] }
        return r
    }()

    static func name(_ id: String?) -> String {
        guard let id = id else { return "Ohne Lawinenregion" }
        return alle.first { $0.id == id }?.name ?? id
    }

    /// Land bzw. Lawinenwarndienst zu einer Regionskennung
    static func land(_ id: String) -> String {
        if id.hasPrefix("AT-02") { return "Kärnten" }
        if id.hasPrefix("AT-07") { return "Tirol" }
        if id.hasPrefix("SI") { return "Slowenien" }
        if id.hasPrefix("IT-36") { return "Friaul" }
        if id.hasPrefix("IT-34") { return "Venetien" }
        if id.hasPrefix("IT-32-BZ") { return "Südtirol" }
        return id
    }

    static let berichte = ["AT-02", "SI", "IT-36", "IT-34", "IT-32-BZ", "AT-07"]

    static func region(bei c: CLLocationCoordinate2D) -> Mikroregion? {
        alle.first { $0.enthaelt(c) }
    }
}
