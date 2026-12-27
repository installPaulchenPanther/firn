import Foundation

// MARK: - EAWS-Lawinenbericht (CAAMLv6 JSON)

struct EAWSAntwort: Codable {
    let bulletins: [Bulletin]
}

struct Bulletin: Codable, Identifiable {
    let bulletinID: String
    var id: String { bulletinID }
    let publicationTime: String?
    let validTime: Zeitraum?
    let regions: [BulletinRegion]
    let dangerRatings: [Gefahrenbewertung]?
    let avalancheProblems: [Lawinenproblem]?
    let avalancheActivity: BulletinText?
    let snowpackStructure: BulletinText?
    let weatherForecast: BulletinText?
    let tendency: [Tendenz]?
    let unscheduled: Bool?
}

struct Zeitraum: Codable { let startTime: String?; let endTime: String? }
struct BulletinRegion: Codable, Hashable { let regionID: String; let name: String? }
struct Hoehengrenze: Codable, Hashable { let lowerBound: String?; let upperBound: String? }
struct Gefahrenbewertung: Codable, Hashable {
    let mainValue: String
    let elevation: Hoehengrenze?
    let validTimePeriod: String?
}
struct Lawinenproblem: Codable, Hashable, Identifiable {
    let problemType: String
    let aspects: [String]?
    let elevation: Hoehengrenze?
    let validTimePeriod: String?
    let comment: String?
    var id: String { problemType + (elevation?.lowerBound ?? "") + (elevation?.upperBound ?? "") + (validTimePeriod ?? "") }
}
struct BulletinText: Codable, Hashable { let highlights: String?; let comment: String? }
struct Tendenz: Codable, Hashable { let tendencyType: String?; let comment: String?; let highlights: String? }

enum Lawine {
    /// Waldgrenze, wenn der Bericht "treeline" statt einer Zahl nennt (Kärnten, grob).
    static let waldgrenze = 1900.0

    static func stufe(_ wert: String) -> Int {
        switch wert {
        case "low": return 1
        case "moderate": return 2
        case "considerable": return 3
        case "high": return 4
        case "very_high": return 5
        default: return 0
        }
    }

    static let stufenNamen = ["Keine Angabe", "Gering", "Mäßig", "Erheblich", "Groß", "Sehr groß"]

    static func stufenName(_ s: Int) -> String { stufenNamen[max(0, min(5, s))] }

    /// Richtwert der Hangneigung je Gefahrenstufe (Lesehilfe nach der elementaren Reduktionsmethode).
    static func referenzwinkel(_ s: Int) -> Double {
        switch s {
        case 1: return 40
        case 2: return 39
        case 3: return 34
        case 4: return 29
        case 5: return 0
        default: return 40
        }
    }

    static func problemName(_ typ: String) -> String {
        switch typ {
        case "new_snow": return "Neuschnee"
        case "wind_slab": return "Triebschnee"
        case "persistent_weak_layers": return "Altschnee"
        case "wet_snow": return "Nassschnee"
        case "gliding_snow": return "Gleitschnee"
        case "favourable_situation": return "Günstige Situation"
        case "cornices": return "Wechten"
        case "no_distinct_avalanche_problem": return "Kein ausgeprägtes Problem"
        default: return typ
        }
    }

    static func symbol(_ typ: String) -> String {
        switch typ {
        case "new_snow": return "snowflake"
        case "wind_slab": return "wind"
        case "persistent_weak_layers": return "square.stack.3d.down.right"
        case "wet_snow": return "drop"
        case "gliding_snow": return "arrow.down.right"
        case "favourable_situation": return "checkmark.circle"
        default: return "exclamationmark.triangle"
        }
    }

    static func grenze(_ s: String?) -> Double? {
        guard let s = s else { return nil }
        if s == "treeline" { return waldgrenze }
        return Double(s)
    }

    static func passtHoehe(_ e: Hoehengrenze?, _ h: Double) -> Bool {
        guard let e = e else { return true }
        if let lo = grenze(e.lowerBound), h < lo { return false }
        if let hi = grenze(e.upperBound), h > hi { return false }
        return true
    }

    static func hoehenText(_ e: Hoehengrenze?) -> String {
        guard let e = e else { return "alle Höhen" }
        if let lo = e.lowerBound { return "über " + (lo == "treeline" ? "der Waldgrenze" : "\(lo) m") }
        if let hi = e.upperBound { return "unter " + (hi == "treeline" ? "der Waldgrenze" : "\(hi) m") }
        return "alle Höhen"
    }

    /// Tage, für die ein Bericht gesucht wird: ab 17 Uhr zuerst morgen, dann heute, dann gestern.
    static func berichtTage(_ jetzt: Date) -> [Date] {
        var kal = Calendar(identifier: .gregorian)
        kal.timeZone = TimeZone(identifier: "Europe/Vienna")!
        var tage: [Date] = []
        if kal.component(.hour, from: jetzt) >= 17, let morgen = kal.date(byAdding: .day, value: 1, to: jetzt) { tage.append(morgen) }
        tage.append(jetzt)
        if let gestern = kal.date(byAdding: .day, value: -1, to: jetzt) { tage.append(gestern) }
        return tage
    }

    static func zeitText(_ p: String?) -> String? {
        switch p {
        case "earlier": return "vormittags"
        case "later": return "nachmittags"
        default: return nil
        }
    }
}

extension Bulletin {
    var maxStufe: Int { (dangerRatings ?? []).map { Lawine.stufe($0.mainValue) }.max() ?? 0 }

    /// Gefahrenstufe für eine Höhe (höchster passender Wert, ganztags oder beide Tageshälften).
    func stufe(hoehe: Double) -> Int {
        let passend = (dangerRatings ?? []).filter { Lawine.passtHoehe($0.elevation, hoehe) }
        return passend.map { Lawine.stufe($0.mainValue) }.max() ?? maxStufe
    }

    /// Höhengrenze, an der sich die Stufe ändert (falls der Bericht eine nennt).
    var hoehengrenze: Double? {
        for r in dangerRatings ?? [] {
            if let lo = Lawine.grenze(r.elevation?.lowerBound) { return lo }
            if let hi = Lawine.grenze(r.elevation?.upperBound) { return hi }
        }
        return nil
    }

    var stufeOben: Int {
        guard let g = hoehengrenze else { return maxStufe }
        return stufe(hoehe: g + 1)
    }

    var stufeUnten: Int {
        guard let g = hoehengrenze else { return maxStufe }
        return stufe(hoehe: g - 1)
    }

    var echteProbleme: [Lawinenproblem] {
        (avalancheProblems ?? []).filter { $0.problemType != "favourable_situation" && $0.problemType != "no_distinct_avalanche_problem" }
    }

    /// Probleme, die an einem Punkt (Höhe, Exposition in Grad) gelten.
    func probleme(hoehe: Double, exposition: Double) -> [Lawinenproblem] {
        let code = Geo.eawsCodes[Geo.sektorIndex(exposition)]
        return echteProbleme.filter { p in
            Lawine.passtHoehe(p.elevation, hoehe) && ((p.aspects ?? []).isEmpty || (p.aspects ?? []).contains(code))
        }
    }

    func gilt(fuer region: String) -> Bool { regions.contains { $0.regionID == region } }

    var gueltigBis: Date? { validTime?.endTime.flatMap(Datum.iso) }
    var veroeffentlicht: Date? { publicationTime.flatMap(Datum.iso) }
}

enum Datum {
    static func iso(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    static func tag(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_AT")
        f.dateFormat = "EEEE, d. MMMM"
        return f.string(from: d)
    }

    static func uhrzeit(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_AT")
        f.dateFormat = "d.M. HH:mm"
        return f.string(from: d)
    }

    static func dateiDatum(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Vienna")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
}


extension Lawine {
    /// Texte von avalanche.report enthalten HTML-Umbrüche. Für die Anzeige in Absätze umwandeln.
    static func sauber(_ s: String?) -> String? {
        guard var t = s, !t.isEmpty else { return nil }
        for br in ["<br/>", "<br />", "<br>", "<BR/>"] { t = t.replacingOccurrences(of: br, with: "\n") }
        while let r = t.range(of: "<[^>]+>", options: .regularExpression) { t.removeSubrange(r) }
        for (a, b) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
                       ("&ndash;", "–"), ("&auml;", "ä"), ("&ouml;", "ö"), ("&uuml;", "ü"), ("&Auml;", "Ä"), ("&Ouml;", "Ö"),
                       ("&Uuml;", "Ü"), ("&szlig;", "ß"), ("&deg;", "°"), ("&amp;", "&")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        // numerische Zeichencodes wie &#228;
        while let r = t.range(of: "&#[0-9]{2,5};", options: .regularExpression) {
            let zahl = t[r].dropFirst(2).dropLast()
            if let n = UInt32(zahl), let u = Unicode.Scalar(n) { t.replaceSubrange(r, with: String(Character(u))) } else { t.removeSubrange(r) }
        }
        let zeilen = t.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var out: [String] = []
        for z in zeilen where !(z.isEmpty && (out.last?.isEmpty ?? true)) { out.append(z) }
        let ergebnis = out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return ergebnis.isEmpty ? nil : ergebnis
    }
}

extension BulletinText {
    var highlightsSauber: String? { Lawine.sauber(highlights) }
    var commentSauber: String? { Lawine.sauber(comment) }
}

extension Bulletin {
    /// Das Wichtigste aus dem Bericht in einem Satz (Schlagzeile des Lawinenwarndienstes).
    var schlagzeile: String? {
        avalancheActivity?.highlightsSauber ?? snowpackStructure?.highlightsSauber ?? avalancheActivity?.commentSauber
    }
}
