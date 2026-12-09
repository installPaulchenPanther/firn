import Foundation
import UniformTypeIdentifiers

/// Liest einen GPX-Track (trkpt, rtept oder wpt) und macht daraus eine eigene Tour mit Prüfbericht:
/// Höhe, Hangneigung, Exposition und Gelände darüber aus dem Geländemodell, Lawinenregion, Länge und Höhenmeter.
enum GPXImport {
    final class Leser: NSObject, XMLParserDelegate {
        var punkte: [(Double, Double)] = []
        var name: String? = nil
        private var imNamen = false
        private var tiefe = 0
        private var text = ""
        private var trk: [(Double, Double)] = [], rte: [(Double, Double)] = [], wpt: [(Double, Double)] = []

        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
            let el = e.lowercased()
            if ["trkpt", "rtept", "wpt"].contains(el), let la = a["lat"].flatMap(Double.init), let lo = a["lon"].flatMap(Double.init) {
                switch el {
                case "trkpt": trk.append((la, lo))
                case "rtept": rte.append((la, lo))
                default: wpt.append((la, lo))
                }
            }
            if el == "name" && name == nil { imNamen = true; text = "" }
        }

        func parser(_ p: XMLParser, foundCharacters s: String) { if imNamen { text += s } }

        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            if e.lowercased() == "name" && imNamen {
                imNamen = false
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { name = t }
            }
        }

        func fertig() { punkte = !trk.isEmpty ? trk : (!rte.isEmpty ? rte : wpt) }
    }

    enum Fehler: LocalizedError {
        case leer, ausserhalb
        var errorDescription: String? {
            switch self {
            case .leer: return "In der Datei steht kein Track."
            case .ausserhalb: return "Das Geländemodell ist nicht erreichbar. Ohne Netz geht die Prüfung nur in offline gespeicherten Gebieten."
            }
        }
    }

    static func lesen(_ daten: Data) -> (name: String?, punkte: [(Double, Double)]) {
        let l = Leser()
        let p = XMLParser(data: daten)
        p.delegate = l
        p.parse()
        l.fertig()
        return (l.name, l.punkte)
    }

    /// Ausdünnen (mindestens 15 m Abstand, höchstens rund 500 Punkte) und grobe Tracks auf 40 m verdichten.
    static func aufbereiten(_ pts: [(Double, Double)]) -> [(Double, Double)] {
        guard pts.count > 1 else { return pts }
        var dicht: [(Double, Double)] = [pts[0]]
        for (a, b) in zip(pts, pts.dropFirst()) {
            let d = Geo.distanz(a.0, a.1, b.0, b.1)
            let n = Int(d / 40)
            if n > 0 {
                for k in 1...n {
                    let f = Double(k) / Double(n + 1)
                    dicht.append((a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f))
                }
            }
            dicht.append(b)
        }
        var gesamt = 0.0
        for (a, b) in zip(dicht, dicht.dropFirst()) { gesamt += Geo.distanz(a.0, a.1, b.0, b.1) }
        let schritt = max(15, gesamt / 500)
        var out = [dicht[0]]
        var acc = 0.0
        for (a, b) in zip(dicht, dicht.dropFirst()) {
            acc += Geo.distanz(a.0, a.1, b.0, b.1)
            if acc >= schritt { out.append(b); acc = 0 }
        }
        if let l = dicht.last, out.count > 1, out.last! != l { out.append(l) }
        return out
    }

    static func tour(aus daten: Data, dateiname: String, regionBei: (Double, Double) -> String?) async throws -> Tour {
        let (name, roh) = lesen(daten)
        guard roh.count >= 2 else { throw Fehler.leer }
        let pts = aufbereiten(roh)
        var track: [[Double]] = []
        var tp: [TrackPunkt] = []
        var laenge = 0.0
        for (i, p) in pts.enumerated() {
            guard let h = await Gelaende.shared.hoehe(lat: p.0, lon: p.1) else { throw Fehler.ausserhalb }
            let n = await Gelaende.shared.neigung(lat: p.0, lon: p.1)
            if i > 0 { laenge += Geo.distanz(pts[i - 1].0, pts[i - 1].1, p.0, p.1) }
            let g = (n?.grad ?? 0), e = (n?.exposition ?? 0)
            track.append([p.0, p.1, h.rounded(), (g * 10).rounded() / 10, e.rounded()])
            tp.append(TrackPunkt(lat: p.0, lon: p.1, hoehe: h, neigung: g, exposition: e, distanz: laenge))
        }
        let darueber = await Gelaende.shared.gelaendeDarueber(tp).map { ($0 * 10).rounded() / 10 }
        var regionen: [String: Int] = [:]
        for (i, p) in pts.enumerated() where i % 10 == 0 {
            if let r = regionBei(p.0, p.1) { regionen[r, default: 0] += 1 }
        }
        let hoehen = track.map { $0[2] }
        var auf = 0.0
        var ref = hoehen[0]
        for h in hoehen.dropFirst() {
            if h > ref + 5 { auf += h - ref; ref = h } else if h < ref - 5 { ref = h }
        }
        let titel = name ?? (dateiname as NSString).deletingPathExtension
        let jetzt = ISO8601DateFormatter().string(from: Date())
        return Tour(id: "eigen-" + UUID().uuidString, name: titel, url: "", quelle: "Eigener Track (\(dateiname)), importiert \(String(jetzt.prefix(10)))",
                    eckdatenQuelle: "eigener Track", gebirge: "Eigene Tracks", berg: titel, gipfelhoehe: nil, hoehenmeter: nil,
                    schwierigkeit: nil, skala: nil, ausrichtung: nil, aufstiegszeit: nil, start: [pts[0].0, pts[0].1],
                    pruefung: "eigen", hinweis: "Eigener Track. Höhe, Neigung und Gelände aus dem Geländemodell gerechnet.",
                    regionen: regionen.sorted { $0.value > $1.value }.map(\.key), laengeM: Int(laenge), aufstiegTrackM: Int(auf),
                    hoechsterPunktM: Int(hoehen.max() ?? 0), tiefsterPunktM: Int(hoehen.min() ?? 0),
                    maxNeigung: track.map { $0[3] }.max() ?? 0, track: track,
                    darueber: darueber, skitourenguru: nil, eigener: true)
    }
}

enum GPXTyp {
    /// GPX hat keinen festen Systemtyp, deshalb über die Endung plus XML als Ersatz
    static var typen: [UTType] {
        var t: [UTType] = []
        if let g = UTType(filenameExtension: "gpx") { t.append(g) }
        if let g = UTType("com.topografix.gpx") { t.append(g) }
        t.append(.xml)
        return t
    }
}
