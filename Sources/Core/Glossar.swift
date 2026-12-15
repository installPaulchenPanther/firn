import Foundation

/// Erklärungen zu Fachbegriffen im Lawinenbericht (EAWS-Glossar, wie auf avalanche.report).
/// Datei Resources/glossar.json, erzeugt mit Scripts/glossar.py.
struct Glossar: Decodable {
    struct Begriff: Decodable, Identifiable, Hashable {
        var id: String = ""
        let titel: String
        let text: [String]
        let bild: String?

        private enum CodingKeys: String, CodingKey { case titel, text, bild }
    }

    /// Teil eines Berichtstextes: normaler Text oder ein erklärter Begriff
    enum Teil: Hashable {
        case text(String)
        case begriff(String, Begriff)
    }

    let quelle: String
    let begriffe: [String: Begriff]
    /// Wort im Bericht -> Kennung, längste Wörter zuerst
    let phrasen: [[String]]

    private enum CodingKeys: String, CodingKey { case quelle, begriffe, phrasen }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        quelle = try c.decode(String.self, forKey: .quelle)
        var b = try c.decode([String: Begriff].self, forKey: .begriffe)
        for (k, v) in b { var n = v; n.id = k; b[k] = n }
        begriffe = b
        phrasen = try c.decode([[String]].self, forKey: .phrasen)
    }

    static func laden(aus daten: Data) -> Glossar? { try? JSONDecoder().decode(Glossar.self, from: daten) }

    /// Alle Begriffe alphabetisch
    var liste: [Begriff] { begriffe.values.sorted { $0.titel.localizedCompare($1.titel) == .orderedAscending } }

    /// Begriff zu einem Wort, z. B. für die Namen der Lawinenprobleme
    func begriff(fuer wort: String) -> Begriff? {
        phrasen.first { $0.count == 2 && $0[0] == wort }.flatMap { begriffe[$0[1]] }
    }

    /// Erklärung zu einem Lawinenproblem aus dem Bericht (problemType)
    func problem(_ typ: String) -> Begriff? {
        let kennung: String
        switch typ {
        case "new_snow": kennung = "new-snow-problem"
        case "wind_slab": kennung = "wind-slab-problem"
        case "persistent_weak_layers": kennung = "persistent-weak-layers"
        case "wet_snow": kennung = "wet-snow-problem"
        case "gliding_snow": kennung = "gliding-snow-problem"
        case "cornices": return begriffe.first { $0.key.contains("cornice") }?.value
        default: return nil
        }
        return begriffe[kennung]
    }

    /// Zerlegt einen Text in normale Stücke und erklärte Begriffe.
    /// Ein Begriff zählt nur am Wortanfang ("Risse" nicht in "Anrisse"), darf aber weitergehen ("kantig" in "kantigen").
    func teile(_ text: String) -> [Teil] {
        let zeichen = Array(text)
        var ergebnis: [Teil] = []
        var puffer = ""
        var i = 0
        let woerter: [(Array<Character>, String)] = phrasen.compactMap { $0.count == 2 ? (Array($0[0]), $0[1]) : nil }
        while i < zeichen.count {
            let amWortanfang = i == 0 || !zeichen[i - 1].isLetter
            var treffer: (Int, String)? = nil
            if amWortanfang && zeichen[i].isLetter {
                for (w, gid) in woerter where w.count <= zeichen.count - i && w.first == zeichen[i] {
                    if Array(zeichen[i..<(i + w.count)]) == w { treffer = (w.count, gid); break }
                }
            }
            if let (laenge, gid) = treffer, let b = begriffe[gid] {
                if !puffer.isEmpty { ergebnis.append(.text(puffer)); puffer = "" }
                ergebnis.append(.begriff(String(zeichen[i..<(i + laenge)]), b))
                i += laenge
            } else {
                puffer.append(zeichen[i])
                i += 1
            }
        }
        if !puffer.isEmpty { ergebnis.append(.text(puffer)) }
        return ergebnis
    }
}
