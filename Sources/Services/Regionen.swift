import Foundation
import CoreLocation

/// Lawinen-Mikroregionen Kärnten (EAWS, CC0), im App-Paket als regionen_at02.json.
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
        guard let url = Bundle.main.url(forResource: "regionen_at02", withExtension: "json"),
              let d = try? Data(contentsOf: url),
              let r = try? JSONDecoder().decode([Mikroregion].self, from: d) else { return [] }
        return r
    }()

    static func name(_ id: String?) -> String {
        guard let id = id else { return "Außerhalb Kärntens" }
        return alle.first { $0.id == id }?.name ?? id
    }

    static func region(bei c: CLLocationCoordinate2D) -> Mikroregion? {
        alle.first { $0.enthaelt(c) }
    }
}
