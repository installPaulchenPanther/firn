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
    /// Beschreibung und Bilder (bergsteigen.com), fehlt bei älteren Datenpaketen
    var beschreibung: Beschreibung? = nil
    /// Größte Neigung im Gelände über jedem Trackpunkt (bis 100 m), wie die Lawinengelände-Markierung bei Skitourenguru
    var darueber: [Double]? = nil
    /// Link zur gleichen Route bei Skitourenguru, falls gefunden
    var skitourenguru: String? = nil
    /// Schwierigkeit nach bergsteigen.com, Aufstieg / Abfahrt, z. B. "3-4 / 3-4" (Bergwelten aus der SAC-Skala umgerechnet)
    var bewertung: String? = nil
    /// Fußpassagen als Punktindizes [von, bis] im Track (Skitourenguru)
    var fuss: [[Int]]? = nil
    /// Skidepot [lat, lon] (Skitourenguru)
    var skidepot: [Double]? = nil
    /// Satz aus der Beschreibung zu Skidepot oder Fußpassage
    var skidepotHinweis: String? = nil
    /// Woher die Lage stammt: "Skitourenguru" oder "geschätzt aus der Beschreibung und dem Gelände"
    var skidepotQuelle: String? = nil
    /// true bei einem selbst importierten GPX-Track
    var eigener: Bool? = nil

    static func == (a: Tour, b: Tour) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Beschreibung: Codable, Hashable {
    let charakter: String?
    let route: String?
    let abfahrt: String?
    let anreise: String?
    let talort: String?
    let ausgangspunkt: String?
    let infostand: String?
    let autor: String?
    let bilder: [Bild]
}

struct Bild: Codable, Hashable, Identifiable {
    let url: String
    let vorschau: String
    let titel: String
    var id: String { url }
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

    /// Klasse 1 bis 5 aus der Bewertung von bergsteigen.com (höchster Wert von Aufstieg und Abfahrt), 0 = unbekannt.
    /// 1: 1 bis 1-2, 2: 2, 3: 2-3 bis 3, 4: 3-4 bis 4, 5: ab 4-5
    var schwierigkeitsKlasse: Int {
        if let b = bewertung {
            var werte: [Double] = []
            for teil in b.components(separatedBy: "/") {
                let z = teil.trimmingCharacters(in: .whitespaces).components(separatedBy: "-").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                if !z.isEmpty { werte.append(z.reduce(0, +) / Double(z.count)) }
            }
            if let m = werte.max() {
                if m <= 1.5 { return 1 }
                if m <= 2 { return 2 }
                if m <= 3 { return 3 }
                if m <= 4 { return 4 }
                return 5
            }
        }
        switch schwierigkeitsStufe {
        case .leicht: return 2
        case .mittel: return 3
        case .schwer: return 4
        case nil: return 0
        }
    }

    static let klassenNamen = ["unbekannt", "sehr leicht", "leicht", "mittel", "schwer", "sehr schwer"]

    /// Gipfelpunkt: höchster Punkt des Tracks
    var gipfelPunkt: [Double]? { track.max { $0[2] < $1[2] } }

    /// Text für die Suche: ohne Umlaute und Akzente, klein geschrieben
    var suchText: String {
        let teile = [name, berg ?? "", gebirge ?? "", beschreibung?.talort ?? "", beschreibung?.ausgangspunkt ?? "", eigener == true ? "eigener track" : ""]
        return Tour.normalisiere(teile.joined(separator: " "))
    }

    static func normalisiere(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_AT"))
            .replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "ae", with: "a").replacingOccurrences(of: "oe", with: "o").replacingOccurrences(of: "ue", with: "u")
            .replacingOccurrences(of: "-", with: " ")
    }

    /// Passt die Tour zur Suche? Jedes Wort muss vorkommen, "oe" findet auch "ö".
    func passt(zu suche: String) -> Bool {
        let woerter = Tour.normalisiere(suche).split(separator: " ").map(String.init)
        guard !woerter.isEmpty else { return true }
        let heu = suchText
        return woerter.allSatisfy { heu.contains($0) }
    }
    var hauptRegion: String? { regionen.first }
}
