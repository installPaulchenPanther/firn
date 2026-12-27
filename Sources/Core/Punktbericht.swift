import Foundation

/// Lagebericht am Punkt: vergleicht den regionalen Bericht mit Höhe und Hangrichtung eines Hangs.
/// Eine Zuordnung, keine Messung der Schneedecke und keine Freigabe.
enum PunktLage: Equatable {
    case ohneBericht, ungenannt, ungenanntFlach, unguenstig
}

struct ProblemAmPunkt: Identifiable, Equatable {
    let problem: Lawinenproblem
    let hoehePasst: Bool
    let richtungPasst: Bool
    /// Knapp an der Grenze (Höhe unter 100 m, Hangrichtung unter 10°): wird wie "passt" behandelt
    let knapp: Bool
    var id: String { problem.id }
    var trifftZu: Bool { hoehePasst && richtungPasst }
}

struct PunktUrteil: Equatable {
    let lage: PunktLage
    let stufe: Int
    let richtwert: Double
    let ampel: Ampel
    let probleme: [ProblemAmPunkt]

    var titel: String {
        switch lage {
        case .ohneBericht: return "Kein Bericht"
        case .unguenstig: return "Ungünstig"
        case .ungenannt, .ungenanntFlach: return "Hier nicht genannt"
        }
    }

    /// Ein Satz, warum.
    var satz: String {
        switch lage {
        case .ohneBericht:
            return "Für diesen Punkt ist kein Lawinenbericht geladen."
        case .unguenstig:
            let namen = probleme.filter(\.trifftZu).map { Lawine.problemName($0.problem.problemType) }
            let liste = Self.aufzaehlung(namen)
            let knapp = probleme.contains { $0.trifftZu && $0.knapp } ? " Der Punkt liegt knapp an der Grenze, Firn zählt ihn dazu." : ""
            return "\(liste): Höhe und Hangrichtung passen zum Bericht.\(knapp)"
        case .ungenannt:
            return probleme.isEmpty
                ? "Der Bericht nennt heute kein Lawinenproblem mit Höhe und Hangrichtung."
                : "Kein gemeldetes Problem trifft Höhe und Hangrichtung zugleich. Das heißt nicht, dass der Hang sicher ist."
        case .ungenanntFlach:
            return "Flaches Gelände ohne klare Hangrichtung. Entscheidend ist, was darüber liegt."
        }
    }

    static func aufzaehlung(_ n: [String]) -> String {
        guard let letzter = n.last else { return "" }
        return n.count == 1 ? letzter : n.dropLast().joined(separator: ", ") + " und " + letzter
    }
}

enum Punktbericht {
    static let hoehenPuffer = 100.0
    static let richtungsPuffer = 10.0
    /// Darunter hat ein Punkt keine brauchbare Hangrichtung
    static let flach = 10.0

    static func pruefe(_ p: Lawinenproblem, hoehe: Double, exposition: Double) -> ProblemAmPunkt {
        let genauHoehe = Lawine.passtHoehe(p.elevation, hoehe)
        let nahHoehe = genauHoehe || Lawine.passtHoehe(p.elevation, hoehe + hoehenPuffer) || Lawine.passtHoehe(p.elevation, hoehe - hoehenPuffer)
        let codes = Set(p.aspects ?? [])
        func sektor(_ g: Double) -> Bool { codes.isEmpty || codes.contains(Geo.eawsCodes[Geo.sektorIndex(g)]) }
        let genauRichtung = sektor(exposition)
        let nahRichtung = genauRichtung || sektor(exposition + richtungsPuffer) || sektor(exposition - richtungsPuffer)
        return ProblemAmPunkt(problem: p, hoehePasst: nahHoehe, richtungPasst: nahRichtung,
                              knapp: nahHoehe && nahRichtung && !(genauHoehe && genauRichtung))
    }

    static func bewerte(neigung: Double, hoehe: Double, exposition: Double, bulletin: Bulletin?) -> PunktUrteil {
        guard let b = bulletin else {
            return PunktUrteil(lage: .ohneBericht, stufe: 0, richtwert: 40, ampel: .grau, probleme: [])
        }
        let probleme = b.echteProbleme.map { pruefe($0, hoehe: hoehe, exposition: exposition) }
        // Gefahrenstufe: knapp unter der Höhengrenze gilt vorsichtshalber die höhere Stufe
        let stufe = max(b.stufe(hoehe: hoehe), b.stufe(hoehe: hoehe + hoehenPuffer))
        let trifft = probleme.contains(where: \.trifftZu)
        let richtwert = Lawine.referenzwinkel(stufe)
        // gleiche Regel wie Risiko.bewerte, aber mit den Puffern
        var ampel: Ampel = .gruen
        if neigung > richtwert { ampel = (!trifft && stufe < 3) ? .gelb : .rot } else if neigung > richtwert - 3 { ampel = .gelb }
        if stufe >= 4 && neigung >= 30 { ampel = .rot }
        let lage: PunktLage = neigung < flach ? .ungenanntFlach : (trifft ? .unguenstig : .ungenannt)
        return PunktUrteil(lage: lage, stufe: stufe, richtwert: richtwert, ampel: ampel, probleme: probleme)
    }

    static let hinweis = "Entschieden wird vor Ort. Der Bericht gilt für die Region, nicht für den einzelnen Hang. Unter dem Richtwert heißt nicht sicher."

    // MARK: Wind

    enum WindLage: String { case lee = "Lee", luv = "Luv", quer = "quer zum Wind" }

    /// Mittlere Windrichtung (woher) der letzten Stunden, gewichtet mit der Verfrachtung (Geschwindigkeit hoch drei).
    /// Zählt nur Stunden ab 15 km/h, darunter wird kaum Schnee verfrachtet.
    static func hauptwind(_ stunden: [(tempo: Double, richtung: Double)]) -> (richtung: Double, stunden: Int)? {
        let stark = stunden.filter { $0.tempo >= 15 }
        guard !stark.isEmpty else { return nil }
        var x = 0.0, y = 0.0
        for s in stark {
            let g = s.tempo * s.tempo * s.tempo, w = s.richtung * .pi / 180
            x += g * sin(w); y += g * cos(w)
        }
        let grad = atan2(x, y) * 180 / .pi
        return (grad < 0 ? grad + 360 : grad, stark.count)
    }

    static func windLage(exposition: Double, windAus: Double) -> WindLage {
        let d = abs((exposition - windAus + 540).truncatingRemainder(dividingBy: 360) - 180)
        return d <= 60 ? .luv : (d >= 120 ? .lee : .quer)
    }

    // MARK: Sonne

    /// Sonnenstand (Höhe und Azimut in Grad) für einen Zeitpunkt, auf rund 1° genau.
    static func sonne(_ d: Date, lat: Double, lon: Double) -> (hoehe: Double, azimut: Double) {
        let tage = d.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545.0
        let rad = Double.pi / 180
        let g = (357.529 + 0.98560028 * tage) * rad
        let q = 280.459 + 0.98564736 * tage
        let l = (q + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
        let e = (23.439 - 0.00000036 * tage) * rad
        let ra = atan2(cos(e) * sin(l), cos(l))
        let dekl = asin(sin(e) * sin(l))
        let gmst = (18.697374558 + 24.06570982441908 * tage).truncatingRemainder(dividingBy: 24)
        let stunde = (gmst * 15 + lon) * rad - ra
        let p = lat * rad
        let h = asin(sin(p) * sin(dekl) + cos(p) * cos(dekl) * cos(stunde))
        var a = atan2(-sin(stunde), tan(dekl) * cos(p) - sin(p) * cos(stunde)) / rad
        if a < 0 { a += 360 }
        return (h / rad, a)
    }

    /// Von wann bis wann die Sonne an diesem Tag auf den Hang scheint. Den Schatten der Berge ringsum rechnet Firn nicht mit.
    static func sonnenZeit(tag: Date, lat: Double, lon: Double, neigung: Double, exposition: Double) -> (von: Date, bis: Date, minuten: Int)? {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Vienna")!
        let start = k.startOfDay(for: tag)
        let rad = Double.pi / 180
        var von: Date? = nil, bis: Date? = nil, minuten = 0
        for i in 0..<144 {
            let t = start.addingTimeInterval(Double(i) * 600)
            let s = sonne(t, lat: lat, lon: lon)
            guard s.hoehe > 2 else { continue }
            let einfall = cos(neigung * rad) * sin(s.hoehe * rad) + sin(neigung * rad) * cos(s.hoehe * rad) * cos((s.azimut - exposition) * rad)
            if einfall > 0.05 {
                if von == nil { von = t }
                bis = t
                minuten += 10
            }
        }
        guard let v = von, let b = bis else { return nil }
        return (v, b, minuten)
    }
}
