import Foundation

enum GPXExport {
    static func text(_ tour: Tour) -> String {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        s += "<gpx version=\"1.1\" creator=\"Firn\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n"
        s += "  <metadata><name>\(esc(tour.name))</name></metadata>\n"
        s += "  <trk><name>\(esc(tour.name))</name><type>backcountry_skiing</type><trkseg>\n"
        for p in tour.track where p.count >= 3 {
            s += String(format: "    <trkpt lat=\"%.6f\" lon=\"%.6f\"><ele>%.0f</ele></trkpt>\n", p[0], p[1], p[2])
        }
        s += "  </trkseg></trk>\n</gpx>\n"
        return s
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
