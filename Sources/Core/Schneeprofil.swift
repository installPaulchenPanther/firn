import Foundation

/// Schneeprofile der Lawinenwarndienste über avalanche.report (profiles-app, offen, ohne Anmeldung).
/// Liste als JSON, einzelnes Profil als CAAML-XML. Alles gilt nur für die Messstelle.
struct ProfilEintrag: Codable, Identifiable, Hashable {
    let id: String
    let dateTime: String?
    let latitude: Double?
    let longitude: Double?
    let regionId: String?
    let location: String?
    let elevation: Double?
    let aspect: String?
    let snowHeight: Double?
    let ectScore: String?
    let rbScore: String?
    let stability: String?
    let slopeAngleDeg: Double?

    var datum: Date? { dateTime.flatMap(Datum.iso) }
    var stabilitaet: Stabilitaet { Stabilitaet(rawValue: stability ?? "") ?? .ohneTest }

    /// Liste einzeln lesen, damit ein fehlerhafter Datensatz nicht alle kostet. Nur Einträge mit Ort und Datum.
    static func liste(aus daten: Data) -> [ProfilEintrag]? {
        guard let roh = try? JSONSerialization.jsonObject(with: daten) as? [Any] else { return nil }
        return roh.compactMap { e in
            guard let x = try? JSONSerialization.data(withJSONObject: e),
                  let p = try? JSONDecoder().decode(ProfilEintrag.self, from: x),
                  p.latitude != nil, p.longitude != nil, p.datum != nil else { return nil }
            return p
        }
    }

    /// Alter in ganzen Kalendertagen (0 = heute)
    func alter(jetzt: Date = Date()) -> Int {
        guard let d = datum else { return 999 }
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return k.dateComponents([.day], from: k.startOfDay(for: d), to: k.startOfDay(for: jetzt)).day ?? 999
    }

    static func alterText(_ tage: Int) -> String {
        switch tage {
        case ..<1: return "heute"
        case 1: return "gestern"
        default: return "vor \(tage) Tagen"
        }
    }

    static func alterKurz(_ tage: Int) -> String { tage < 1 ? "heute" : (tage == 1 ? "gestern" : "\(tage) T") }
}

/// Klasse aus den Stabilitätstests, vergeben von avalanche.report. Der schwächste Test zählt.
enum Stabilitaet: String, Codable {
    case gut = "good", mittel = "fair", schwach = "poor", sehrSchwach = "very-poor", ohneTest = "no-test"
    var text: String {
        switch self {
        case .gut: return "Gut"
        case .mittel: return "Mittel"
        case .schwach: return "Schwach"
        case .sehrSchwach: return "Sehr schwach"
        case .ohneTest: return "Ohne Test"
        }
    }
}

struct SchneeSchicht: Identifiable, Equatable {
    /// Tiefe ab der Schneeoberfläche in cm
    var oben = 0.0
    var dicke = 0.0
    var korn = ""
    var kornZweit = ""
    var groesse: Double? = nil
    var groesseMax: Double? = nil
    var haerte = ""
    var feuchte = ""
    var id: Double { oben }
    var unten: Double { oben + dicke }
}

struct StabilitaetsTest: Identifiable, Equatable {
    var id = 0
    var art = ""        // ECT, RB, CT, KBT, PST
    var ergebnis = ""   // z. B. ECTP17
    var tiefe: Double? = nil
    var bemerkung: String? = nil
}

struct SchneeTemperatur: Equatable { let tiefe: Double; let grad: Double }

struct Schneeprofil {
    var gesamt: Double? = nil
    var luft: Double? = nil
    var bemerkung: String? = nil
    var schichten: [SchneeSchicht] = []
    var temperaturen: [SchneeTemperatur] = []
    var tests: [StabilitaetsTest] = []

    /// Tiefe des Profils: gemessene Schneehöhe oder das untere Ende der letzten Schicht
    var tiefe: Double { max(gesamt ?? 0, schichten.map(\.unten).max() ?? 0) }

    /// Schichten, an deren Rand ein Test gebrochen ist (Bruchtiefe höchstens 1 cm neben der Schicht)
    func brueche(in s: SchneeSchicht) -> [StabilitaetsTest] {
        tests.filter { t in
            guard let d = t.tiefe, !Lesehilfe.keinBruch(t.ergebnis) else { return false }
            return d >= s.oben - 0.01 && d < s.unten - 0.01
        }
    }

    static func lesen(_ daten: Data) -> Schneeprofil? {
        let l = CAAMLLeser()
        let x = XMLParser(data: daten)
        x.delegate = l
        guard x.parse(), l.istProfil else { return nil }
        l.profil.schichten.sort { $0.oben < $1.oben }
        l.profil.temperaturen.sort { $0.tiefe < $1.tiefe }
        return l.profil
    }
}

/// Liest CAAML 6 (SnowProfileIACS). Der Namensraum vor dem Doppelpunkt wird ignoriert.
private final class CAAMLLeser: NSObject, XMLParserDelegate {
    var profil = Schneeprofil()
    var istProfil = false
    private var pfad: [String] = []
    private var text = ""
    private var schicht = SchneeSchicht()
    private var temperaturTiefe: Double? = nil
    private var temperatur: Double? = nil
    private var test = StabilitaetsTest()

    private static let testArten = ["ExtColumnTest": "ECT", "RBlockTest": "RB", "ComprTest": "CT", "KBTest": "KBT", "PropSawTest": "PST"]

    private func kurz(_ n: String) -> String { n.split(separator: ":").last.map(String.init) ?? n }
    private var testArt: String? { pfad.compactMap { Self.testArten[$0] }.first }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        let n = kurz(name)
        pfad.append(n)
        text = ""
        if n == "SnowProfile" { istProfil = true }
        if n == "Layer" && !pfad.contains("stbTests") { schicht = SchneeSchicht() }
        if n == "failedOn" { test = StabilitaetsTest(art: testArt ?? "") }
        if n == "Obs" { temperaturTiefe = nil; temperatur = nil }
        if n == "noFailure", let a = testArt {
            profil.tests.append(StabilitaetsTest(id: profil.tests.count, art: a, ergebnis: a + "X"))
        }
    }

    func parser(_ parser: XMLParser, foundCharacters s: String) { text += s }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let n = kurz(name)
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let zahl = Double(t)
        defer { if !pfad.isEmpty { pfad.removeLast() }; text = "" }

        if pfad.contains("stbTests") {
            switch n {
            case "depthTop": test.tiefe = zahl
            case "testScore": test.ergebnis = t
            case "comment": if !t.isEmpty { test.bemerkung = t }
            case "failedOn":
                // Kompressionstest: manche Profile nennen nur die Zahl der Schläge
                if !test.ergebnis.isEmpty, Double(test.ergebnis) != nil { test.ergebnis = test.art + test.ergebnis }
                if test.ergebnis.isEmpty { test.ergebnis = test.art }
                test.id = profil.tests.count
                profil.tests.append(test)
            default: break
            }
            return
        }
        if pfad.contains("stratProfile") {
            switch n {
            case "depthTop": schicht.oben = zahl ?? 0
            case "thickness": schicht.dicke = zahl ?? 0
            case "grainFormPrimary": schicht.korn = t
            case "grainFormSecondary": schicht.kornZweit = t
            case "avg": schicht.groesse = zahl
            case "avgMax": schicht.groesseMax = zahl
            case "hardness": schicht.haerte = t
            case "wetness": schicht.feuchte = t
            case "Layer": if schicht.dicke > 0 { profil.schichten.append(schicht) }
            default: break
            }
            return
        }
        if pfad.contains("tempProfile") {
            switch n {
            case "depth": temperaturTiefe = zahl
            case "snowTemp": temperatur = zahl
            case "Obs": if let d = temperaturTiefe, let g = temperatur { profil.temperaturen.append(SchneeTemperatur(tiefe: d, grad: g)) }
            default: break
            }
            return
        }
        switch n {
        case "airTempPres": profil.luft = zahl
        case "height" where pfad.contains("hS"): profil.gesamt = zahl
        case "comment" where pfad.count == 3 && !t.isEmpty: profil.bemerkung = t
        default: break
        }
    }
}

/// Übersetzt die Kürzel eines Schneeprofils (IACS-Klassifikation) in Worte.
enum Lesehilfe {
    struct Eintrag: Identifiable, Equatable {
        let kuerzel: String
        let name: String
        let text: String
        var id: String { kuerzel }
    }

    static let kornformen: [Eintrag] = [
        .init(kuerzel: "PP", name: "Neuschnee", text: "Frisch gefallene Kristalle, locker."),
        .init(kuerzel: "PPgp", name: "Graupel", text: "Kleine runde Körner aus Schauern. Können wie Kugeln wirken, wenn sie eingeschneit werden."),
        .init(kuerzel: "DF", name: "Filziger Schnee", text: "Neuschnee, der sich zersetzt oder vom Wind zerbrochen wurde. Die Kristallform ist noch teils erkennbar."),
        .init(kuerzel: "RG", name: "Rundkörniger Schnee", text: "Kleine runde Körner, gut verbunden. Bildet oft das Brett über einer Schwachschicht."),
        .init(kuerzel: "FC", name: "Kantiger Schnee", text: "Eckige Kristalle, schlecht verbunden. Typische Schwachschicht im Altschnee."),
        .init(kuerzel: "FCxr", name: "Kantiger Schnee, abgerundet", text: "Kantige Körner, die sich wieder abrunden und langsam besser verbinden."),
        .init(kuerzel: "DH", name: "Schwimmschnee", text: "Große Becherkristalle ohne Halt, oft bodennah. Bleibt lange eine Schwachschicht."),
        .init(kuerzel: "SH", name: "Oberflächenreif", text: "Glitzernde Reifkristalle. Eingeschneit eine der tückischsten Schwachschichten."),
        .init(kuerzel: "MF", name: "Schmelzformen", text: "Schnee, der angetaut ist. Nass verliert er an Festigkeit, gefroren ist er hart."),
        .init(kuerzel: "MFcr", name: "Schmelzkruste", text: "Angetauter Schnee, der zu einer Kruste gefroren ist. Darunter und darüber bilden sich oft Schwachschichten."),
        .init(kuerzel: "IF", name: "Eis", text: "Eislamelle aus gefrorenem Schmelzwasser oder Regen."),
        .init(kuerzel: "MM", name: "Maschinenschnee", text: "Kunstschnee oder bearbeiteter Schnee."),
    ]

    static let haerten: [Eintrag] = [
        .init(kuerzel: "F", name: "Faust", text: "Sehr weich. Die Faust lässt sich hineindrücken."),
        .init(kuerzel: "4F", name: "Vier Finger", text: "Weich. Vier Finger lassen sich hineindrücken."),
        .init(kuerzel: "1F", name: "Ein Finger", text: "Mittelhart. Ein Finger geht hinein."),
        .init(kuerzel: "P", name: "Bleistift", text: "Hart. Nur ein Bleistift geht hinein."),
        .init(kuerzel: "K", name: "Messer", text: "Sehr hart. Nur ein Messer geht hinein."),
        .init(kuerzel: "I", name: "Eis", text: "So hart, dass auch ein Messer nicht hineingeht."),
    ]

    static let feuchten: [Eintrag] = [
        .init(kuerzel: "D", name: "Trocken", text: "Unter 0 °C. Lässt sich kaum zu einem Schneeball formen."),
        .init(kuerzel: "M", name: "Feucht", text: "Bei 0 °C. Klebt, Wasser ist nicht zu sehen."),
        .init(kuerzel: "W", name: "Nass", text: "Bei 0 °C. Wasser ist mit der Lupe zu sehen, lässt sich aber nicht auspressen."),
        .init(kuerzel: "V", name: "Sehr nass", text: "Wasser lässt sich mit der Hand auspressen."),
        .init(kuerzel: "S", name: "Schneematsch", text: "Vollgesogen mit Wasser."),
    ]

    static func korn(_ k: String) -> Eintrag? {
        if let e = kornformen.first(where: { $0.kuerzel == k }) { return e }
        // Unterform unbekannt: Hauptgruppe (erste zwei Buchstaben)
        return kornformen.first { $0.kuerzel == String(k.prefix(2)) }
    }

    /// "4F-1F" -> "Vier Finger bis ein Finger"
    static func bereich(_ k: String, _ liste: [Eintrag]) -> String? {
        let teile = k.split(separator: "-").map(String.init)
        let namen = teile.compactMap { t in liste.first { $0.kuerzel == t }?.name }
        guard namen.count == teile.count, let erster = namen.first else { return nil }
        if namen.count == 1 { return erster }
        return erster + " bis " + namen[1].prefix(1).lowercased() + namen[1].dropFirst()
    }

    /// 1 (Faust) bis 6 (Eis), Zwischenwerte wie 2,5 für "4F-1F"
    static func haerteWert(_ k: String) -> Double? {
        let w = k.split(separator: "-").compactMap { t in haerten.firstIndex { $0.kuerzel == String(t) } }.map { Double($0 + 1) }
        return w.isEmpty ? nil : w.reduce(0, +) / Double(w.count)
    }

    static func groesse(_ mm: Double) -> String {
        switch mm {
        case ..<0.2: return "sehr fein"
        case ..<0.5: return "fein"
        case ..<1: return "mittel"
        case ..<2: return "grob"
        case ..<5: return "sehr grob"
        default: return "extrem grob"
        }
    }

    static func keinBruch(_ e: String) -> Bool {
        let s = e.uppercased()
        return s == "ECTX" || s == "RB7" || s == "CTN" || s == "CTX" || s == "KBTX" || s == "KBT-NF" || s == "PSTX"
    }

    private static func schlaege(_ s: String) -> Int? {
        let z = s.reversed().prefix { $0.isNumber }.reversed()
        return z.isEmpty ? nil : Int(String(z))
    }

    /// Woher die Schläge kommen: 1 bis 10 Handgelenk, 11 bis 20 Ellbogen, 21 bis 30 Schulter
    private static func arm(_ n: Int) -> String {
        n <= 10 ? "aus dem Handgelenk" : (n <= 20 ? "aus dem Ellbogen" : "aus der Schulter")
    }

    static func testName(_ art: String) -> String {
        switch art {
        case "ECT": return "Erweiterter Säulentest"
        case "RB": return "Rutschblock"
        case "CT": return "Kompressionstest"
        case "KBT": return "Kleiner Blocktest"
        case "PST": return "Sägetest"
        default: return "Stabilitätstest"
        }
    }

    /// Was das Kürzel bedeutet, in ein bis zwei Sätzen
    static func test(_ t: StabilitaetsTest) -> String {
        let e = t.ergebnis.uppercased()
        let n = schlaege(e)
        if t.art == "ECT" || e.hasPrefix("ECT") {
            if e.hasPrefix("ECTPV") { return "Der Bruch lief schon beim Freilegen durch den ganzen Block. Schwächstes mögliches Ergebnis." }
            if e.hasPrefix("ECTX") { return "Kein Bruch nach 30 Schlägen." }
            if e.hasPrefix("ECTP"), let n = n {
                if n == 0 { return "Der Bruch lief sofort durch den ganzen Block." }
                return "Nach \(n) \(n == 1 ? "Schlag" : "Schlägen") (\(arm(n))) lief der Bruch durch den ganzen Block. Ein Bruch kann sich hier also ausbreiten."
            }
            if e.hasPrefix("ECTN"), let n = n {
                return "Bruch nach \(n) \(n == 1 ? "Schlag" : "Schlägen") (\(arm(max(1, n)))), er lief aber nicht durch den ganzen Block."
            }
        }
        if t.art == "RB" || e.hasPrefix("RB"), let n = n {
            switch n {
            case 1: return "Der Block löste sich schon beim Freilegen."
            case 2: return "Der Block löste sich beim Betreten."
            case 3: return "Der Block löste sich beim Wippen."
            case 4: return "Der Block löste sich beim ersten Sprung."
            case 5: return "Der Block löste sich beim zweiten oder dritten Sprung."
            case 6: return "Der Block löste sich erst beim Springen ohne Ski."
            default: return "Der Block löste sich nicht."
            }
        }
        if t.art == "CT" {
            if e == "CTV" { return "Bruch schon beim Freilegen der Säule." }
            if keinBruch(e) { return "Kein Bruch nach 30 Schlägen." }
            if let n = n { return "Bruch nach \(n) \(n == 1 ? "Schlag" : "Schlägen") (\(arm(max(1, n)))). Sagt nichts darüber, ob sich ein Bruch ausbreitet." }
        }
        if t.art == "KBT" {
            if keinBruch(e) { return "Kein Bruch." }
            let kraft = e.contains("LIGHT") ? "leichten" : (e.contains("MODERATE") ? "mittleren" : (e.contains("STRONG") ? "kräftigen" : ""))
            let flaeche = e.contains("SMOOTH") ? "glatt" : (e.contains("ROUGH") ? "rau" : (e.contains("STEPPED") ? "gestuft" : ""))
            if !kraft.isEmpty { return "Bruch bei \(kraft) Schlägen" + (flaeche.isEmpty ? "." : ", die Bruchfläche war \(flaeche).") }
        }
        return "Ergebnis laut Profil: \(t.ergebnis)."
    }

    static let quelle = "Kürzel nach der internationalen Schneeklassifikation (IACS)."
}
