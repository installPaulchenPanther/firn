import Foundation

/// Kurzwissen zu Lawinen und Ablauf im Notfall. Datei Resources/lawinenwissen.json,
/// gleiche Kopie für den PC in web/daten. Liegt in der App und braucht kein Netz.
struct Lawinenwissen: Decodable {
    struct Punkt: Decodable, Hashable { let titel: String; let text: String }
    struct Nummer: Decodable, Hashable { let nummer: String; let titel: String; let text: String }
    struct Quelle: Decodable, Hashable { let titel: String; let url: String }
    struct Notfall: Decodable { let zeit: String; let nummern: [Nummer]; let schritte: [Punkt] }
    struct Alarm: Decodable { let text: String; let punkte: [String]; let anstieg: String }
    struct Faktoren: Decodable { let text: String; let punkte: [Punkt] }
    /// typ wie im Lawinenbericht (problemType)
    struct Problem: Decodable, Hashable { let typ, kurz, erkennen, dauer, tun: String }

    let stand: String
    let hinweis: String
    let notfall: Notfall
    let alarmzeichen: Alarm
    let arten: [Punkt]
    let probleme: [Problem]
    let faktoren: Faktoren
    let schneeprofil: String
    let quellen: [Quelle]

    static func laden(aus daten: Data) -> Lawinenwissen? { try? JSONDecoder().decode(Lawinenwissen.self, from: daten) }
}
