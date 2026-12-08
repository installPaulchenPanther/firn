import Foundation

/// Risiko-Ampel nach der Idee von Skitourenguru, eigene einfache Rechnung:
/// Hangneigung am Punkt gegen den Richtwert der Gefahrenstufe in dieser Höhe,
/// verschärft, wenn ein Lawinenproblem Höhe und Exposition des Punkts trifft.
/// Eine Lesehilfe, kein Urteil.
enum Ampel: Int, Comparable {
    case grau = -1, gruen = 0, gelb = 1, rot = 2
    static func < (a: Ampel, b: Ampel) -> Bool { a.rawValue < b.rawValue }

    var text: String {
        switch self {
        case .grau: return "Kein Bericht"
        case .gruen: return "Unter dem Richtwert"
        case .gelb: return "Nahe am Richtwert"
        case .rot: return "Steiler als der Richtwert"
        }
    }
}

struct PunktBewertung {
    let ampel: Ampel
    let stufe: Int
    let referenz: Double
    let probleme: [Lawinenproblem]
}

struct TourRisiko {
    let ampel: Ampel
    /// Meter des Tracks über dem Richtwert
    let meterRot: Double
    let meterGelb: Double
    let maxStufe: Int
    /// Stelle mit dem größten Überschuss über den Richtwert
    let kritisch: TrackPunkt?
    let probleme: [Lawinenproblem]
}

enum Risiko {
    static func bewerte(neigung: Double, hoehe: Double, exposition: Double, bulletin: Bulletin?) -> PunktBewertung {
        guard let b = bulletin else { return PunktBewertung(ampel: .grau, stufe: 0, referenz: 40, probleme: []) }
        let s = b.stufe(hoehe: hoehe)
        let ref = Lawine.referenzwinkel(s)
        let pr = b.probleme(hoehe: hoehe, exposition: exposition)
        var a: Ampel = .gruen
        if neigung > ref {
            a = (pr.isEmpty && s < 3) ? .gelb : .rot
        } else if neigung > ref - 3 {
            a = .gelb
        }
        if s >= 4 && neigung >= 30 { a = .rot }
        return PunktBewertung(ampel: a, stufe: s, referenz: ref, probleme: pr)
    }

    /// Bewertet eine ganze Tour. Ein Abschnitt zählt erst ab 50 m Länge, damit einzelne Ausreißer nicht kippen.
    static func tour(_ punkte: [TrackPunkt], bulletin: Bulletin?) -> TourRisiko {
        guard let b = bulletin, punkte.count > 1 else {
            return TourRisiko(ampel: .grau, meterRot: 0, meterGelb: 0, maxStufe: 0, kritisch: nil, probleme: [])
        }
        var meterRot = 0.0, meterGelb = 0.0
        var laufRot = 0.0, laufGelb = 0.0, maxLaufRot = 0.0, maxLaufGelb = 0.0
        var kritisch: TrackPunkt? = nil
        var besterUeberschuss = -Double.infinity
        var probleme: [String: Lawinenproblem] = [:]
        var maxStufe = 0
        for i in 1..<punkte.count {
            let p = punkte[i]
            let seg = p.distanz - punkte[i - 1].distanz
            let w = bewerte(neigung: p.neigung, hoehe: p.hoehe, exposition: p.exposition, bulletin: b)
            maxStufe = max(maxStufe, w.stufe)
            for pr in w.probleme { probleme[pr.problemType] = pr }
            let ueber = p.neigung - w.referenz
            if ueber > besterUeberschuss { besterUeberschuss = ueber; kritisch = p }
            switch w.ampel {
            case .rot:
                meterRot += seg; laufRot += seg; laufGelb += seg
            case .gelb:
                meterGelb += seg; laufGelb += seg; laufRot = 0
            default:
                laufRot = 0; laufGelb = 0
            }
            maxLaufRot = max(maxLaufRot, laufRot)
            maxLaufGelb = max(maxLaufGelb, laufGelb)
        }
        let ampel: Ampel = maxLaufRot >= 50 ? .rot : (maxLaufGelb >= 50 ? .gelb : .gruen)
        return TourRisiko(ampel: ampel, meterRot: meterRot, meterGelb: meterGelb, maxStufe: maxStufe,
                          kritisch: kritisch, probleme: Array(probleme.values).sorted { $0.problemType < $1.problemType })
    }

    /// Neigungsklasse für Farben auf Karte und Profil.
    static func neigungsKlasse(_ g: Double) -> Int {
        if g < 30 { return 0 }
        if g < 35 { return 1 }
        if g < 40 { return 2 }
        if g < 45 { return 3 }
        return 4
    }
}
