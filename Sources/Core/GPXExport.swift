import Foundation

enum GPXExport {
    /// GPX mit Track. `mitPunkten`: Wegpunkte für Skidepot, Gehpassagen und Beginn von Lawinengelände
    /// (Garmin-Uhren und die meisten Apps zeigen sie als Punkte auf der Strecke).
    static func text(_ tour: Tour, mitPunkten: Bool = true) -> String {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        s += "<gpx version=\"1.1\" creator=\"Firn\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n"
        s += "  <metadata><name>\(esc(tour.name))</name></metadata>\n"
        if mitPunkten {
            for w in wegpunkte(tour) {
                s += String(format: "  <wpt lat=\"%.6f\" lon=\"%.6f\">", w.lat, w.lon)
                s += "<name>\(esc(w.name))</name><desc>\(esc(w.text))</desc><sym>\(w.symbol)</sym></wpt>\n"
            }
        }
        s += "  <trk><name>\(esc(tour.name))</name><type>backcountry_skiing</type><trkseg>\n"
        for p in tour.track where p.count >= 3 {
            s += String(format: "    <trkpt lat=\"%.6f\" lon=\"%.6f\"><ele>%.0f</ele></trkpt>\n", p[0], p[1], p[2])
        }
        s += "  </trkseg></trk>\n</gpx>\n"
        return s
    }

    struct Wegpunkt { let lat: Double; let lon: Double; let name: String; let text: String; let symbol: String }

    static func wegpunkte(_ tour: Tour) -> [Wegpunkt] {
        var w: [Wegpunkt] = []
        let tr = tour.track
        if let d = tour.skidepot, d.count == 2 {
            let q = (tour.skidepotQuelle ?? "").contains("geschätzt") ? "geschätzt" : "Skitourenguru"
            w.append(Wegpunkt(lat: d[0], lon: d[1], name: "Skidepot", text: "Skidepot (\(q))", symbol: "Flag, Blue"))
        }
        for f in tour.fuss ?? [] where f.count == 2 && f[0] >= 0 && f[1] < tr.count && tr[f[0]].count >= 3 {
            w.append(Wegpunkt(lat: tr[f[0]][0], lon: tr[f[0]][1], name: "Zu Fuss", text: "Beginn Gehpassage bei \(Int(tr[f[0]][2])) m", symbol: "Trail Head"))
            w.append(Wegpunkt(lat: tr[f[1]][0], lon: tr[f[1]][1], name: "Gehpassage Ende", text: "Ende Gehpassage bei \(Int(tr[f[1]][2])) m", symbol: "Flag, Green"))
        }
        // Lawinengelände nur aus Skitourenguru, eigene Rechnung nicht als Wegpunkt
        if false, let d = tour.darueber, d.count == tr.count {
            var i = 0, n = 0
            while i < d.count && n < 8 {
                if d[i] >= 30 {
                    var j = i
                    while j + 1 < d.count && d[j + 1] >= 30 { j += 1 }
                    if j - i >= 3 && tr[i].count >= 3 && tr[j].count >= 3 {
                        w.append(Wegpunkt(lat: tr[i][0], lon: tr[i][1], name: "Lawinengelaende",
                                          text: "Lawinengelände von \(Int(tr[i][2])) bis \(Int(tr[j][2])) m", symbol: "Danger Area"))
                        n += 1
                    }
                    i = j + 1
                } else { i += 1 }
            }
        }
        return w
    }

    /// Kurzer Text für die Beschreibung einer Garmin-Strecke
    static func hinweisText(_ tour: Tour) -> String {
        wegpunkte(tour).map(\.text).joined(separator: "; ")
    }

    static func dateiname(_ tour: Tour) -> String {
        let erlaubt = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let n = String(tour.name.unicodeScalars.filter { erlaubt.contains($0) })
        return n.replacingOccurrences(of: " ", with: "_") + ".gpx"
    }

    /// Schreibt die GPX-Datei in den temporären Ordner und gibt die URL zurück.
    static func datei(_ tour: Tour) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(dateiname(tour))
        try text(tour).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
