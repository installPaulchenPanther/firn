import Foundation

/// Datenpaket, das aus "Skitouren-Daten.json" geladen wird (erzeugt am Mac mit tools/datenpaket.py).
struct DatenPaket: Codable {
    let version: Int
    let erstellt: String
    let anzahl: Int
    let hinweis: String?
    let touren: [Tour]
}

struct Tour: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let url: String
    let quelle: String
    let eckdatenQuelle: String
    let gebirge: String?
    let berg: String?
    let gipfelhoehe: Int?
    let hoehenmeter: Int?
    let schwierigkeit: String?
    let skala: String?
    let ausrichtung: String?
    let aufstiegszeit: String?
    let start: [Double]
    let pruefung: String
    let hinweis: String
    let regionen: [String]
    let laengeM: Int
    let aufstiegTrackM: Int
    let hoechsterPunktM: Int
    let tiefsterPunktM: Int
    let maxNeigung: Double
    /// Punkte: [lat, lon, höhe, neigung, exposition]
    let track: [[Double]]

    static func == (a: Tour, b: Tour) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct TrackPunkt: Hashable {
    let lat: Double
    let lon: Double
    let hoehe: Double
    let neigung: Double
    let exposition: Double
    /// Strecke vom Start in Metern
    let distanz: Double
}

enum Schwierigkeit: String, CaseIterable, Identifiable {
    case leicht = "Leicht", mittel = "Mittel", schwer = "Schwer"
    var id: String { rawValue }
}

extension Tour {
    var startLat: Double { start.first ?? 0 }
    var startLon: Double { start.count > 1 ? start[1] : 0 }

    var punkte: [TrackPunkt] {
        var out: [TrackPunkt] = []
        out.reserveCapacity(track.count)
        var d = 0.0
        var vorher: [Double]? = nil
        for p in track where p.count >= 5 {
            if let v = vorher { d += Geo.distanz(v[0], v[1], p[0], p[1]) }
            out.append(TrackPunkt(lat: p[0], lon: p[1], hoehe: p[2], neigung: p[3], exposition: p[4], distanz: d))
            vorher = p
        }
        // Neigung über fünf Punkte glätten (Median), damit einzelne Felspixel neben dem Track nicht durchschlagen
        if out.count > 4 {
            var g = out
            for i in 2..<(out.count - 2) {
                let w = [out[i - 2].neigung, out[i - 1].neigung, out[i].neigung, out[i + 1].neigung, out[i + 2].neigung].sorted()[2]
                let q = out[i]
                // über 60° ist Fels (Gipfelgrate im Geländemodell), für die Anzeige auf 60° begrenzt
                g[i] = TrackPunkt(lat: q.lat, lon: q.lon, hoehe: q.hoehe, neigung: min(w, 60), exposition: q.exposition, distanz: q.distanz)
            }
            return g
        }
        return out.map { TrackPunkt(lat: $0.lat, lon: $0.lon, hoehe: $0.hoehe, neigung: min($0.neigung, 60), exposition: $0.exposition, distanz: $0.distanz) }
    }

    var hoehenmeterAnzeige: Int { hoehenmeter ?? aufstiegTrackM }
    var gipfelAnzeige: Int { gipfelhoehe ?? hoechsterPunktM }

    var schwierigkeitsStufe: Schwierigkeit? {
        guard let s = schwierigkeit?.lowercased() else { return nil }
        if s.hasPrefix("leicht") { return .leicht }
        if s.hasPrefix("mittel") { return .mittel }
        if s.hasPrefix("schwer") || s.hasPrefix("sehr") { return .schwer }
        return nil
    }

    /// Hauptexposition: aus den Eckdaten, sonst aus den steilen Hängen der oberen Tourhälfte.
    var expositionen: [String] {
        if let a = ausrichtung, !a.isEmpty {
            return a.components(separatedBy: CharacterSet(charactersIn: ",/"))
                .map { Geo.kurzAusWort($0.trimmingCharacters(in: .whitespaces)) }
                .filter { !$0.isEmpty }
        }
        let p = punkte
        guard let lo = p.map(\.hoehe).min(), let hi = p.map(\.hoehe).max() else { return [] }
        let grenze = lo + (hi - lo) * 0.5
        var sx = 0.0, sy = 0.0
        for q in p where q.hoehe >= grenze && q.neigung >= 20 {
            let g = q.neigung - 15
            sx += g * sin(q.exposition * .pi / 180)
            sy += g * cos(q.exposition * .pi / 180)
        }
        if sx == 0 && sy == 0 { return [] }
        let w = (atan2(sx, sy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return [Geo.sektor(w)]
    }

    var istGeprueft: Bool { pruefung == "gruen" }
    var hauptRegion: String? { regionen.first }
}
