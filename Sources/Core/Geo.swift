import Foundation

enum Geo {
    static let erdradius = 6_371_000.0

    static func distanz(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let p1 = lat1 * .pi / 180, p2 = lat2 * .pi / 180
        let dp = p2 - p1, dl = (lon2 - lon1) * .pi / 180
        let h = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * erdradius * asin(min(1, sqrt(h)))
    }

    /// Acht Sektoren in deutscher Kurzform.
    static let sektoren = ["N", "NO", "O", "SO", "S", "SW", "W", "NW"]
    /// EAWS-Codes in derselben Reihenfolge.
    static let eawsCodes = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

    static func sektorIndex(_ grad: Double) -> Int {
        let g = (grad.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return Int((g + 22.5) / 45) % 8
    }

    static func sektor(_ grad: Double) -> String { sektoren[sektorIndex(grad)] }

    static func deutschAusEAWS(_ code: String) -> String {
        if let i = eawsCodes.firstIndex(of: code.uppercased()) { return sektoren[i] }
        return code
    }

    static func kurzAusWort(_ wort: String) -> String {
        let w = wort.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "")
        let tab: [String: String] = ["nord": "N", "nordost": "NO", "ost": "O", "südost": "SO", "sued": "S", "süd": "S",
                                     "südwest": "SW", "west": "W", "nordwest": "NW", "suedost": "SO", "suedwest": "SW"]
        if let k = tab[w] { return k }
        if sektoren.contains(wort.uppercased()) { return wort.uppercased() }
        return ""
    }

    static func meterText(_ m: Double) -> String {
        if m >= 1000 { return String(format: "%.1f km", m / 1000).replacingOccurrences(of: ".", with: ",") }
        return "\(Int(m.rounded())) m"
    }

    static func hoehenText(_ h: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "de_AT")
        return (f.string(from: NSNumber(value: h)) ?? "\(h)") + " m"
    }

    /// Punkt-in-Polygon (Ring als [[lon, lat]]).
    static func enthaelt(_ ring: [[Double]], lat: Double, lon: Double) -> Bool {
        var drin = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let xi = ring[i][0], yi = ring[i][1], xj = ring[j][0], yj = ring[j][1]
            if (yi > lat) != (yj > lat), lon < (xj - xi) * (lat - yi) / (yj - yi + 1e-12) + xi {
                drin.toggle()
            }
            j = i
        }
        return drin
    }
}
