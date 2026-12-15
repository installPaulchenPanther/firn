import Foundation

/// "Wann fahren?": Faustregeln zur Jahres- und Tageszeit aus Steilheit, Exposition, Höhe und Geländeform,
/// dazu Hinweise aus dem heutigen Bericht. Gleiche Regeln wie web/js/saison.js. Lesehilfe, keine Freigabe.
struct WannFahren {
    let zeit: String
    let gruende: [String]
    let heute: [String]
    let rinne: Bool
    let steil: Double
}

enum Saison {
    private static let sued: Set<String> = ["SO", "S", "SW"]
    private static let nord: Set<String> = ["NW", "N", "NO"]

    /// Steilheit der oberen Tourhälfte (90. Perzentil), damit einzelne Felspixel nicht zählen
    static func steilheitOben(_ p: [TrackPunkt]) -> Double {
        guard let lo = p.map(\.hoehe).min(), let hi = p.map(\.hoehe).max() else { return 0 }
        let grenze = lo + (hi - lo) * 0.5
        let n = p.filter { $0.hoehe >= grenze }.map(\.neigung).sorted()
        guard !n.isEmpty else { return 0 }
        return n[min(n.count - 1, Int(Double(n.count) * 0.9))]
    }

    private static func passt(_ text: String, _ muster: String) -> Bool {
        text.range(of: muster, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func bewerte(_ t: Tour, bulletin: Bulletin?) -> WannFahren {
        let b = t.beschreibung
        let text = [t.name, b?.charakter, b?.route, b?.abfahrt].compactMap { $0 }.joined(separator: " ")
        let rinne = passt(text, "rinne|couloir|scharte")
        let gletscher = passt(text, "gletscher|kees\\b|firnfeld")
        let wald = passt(text, "wald|forst")
        let steil = steilheitOben(t.punkte)
        let expo = t.expositionen
        let istSued = expo.contains { sued.contains($0) }
        let istNord = expo.contains { nord.contains($0) }
        let hoch = t.gipfelAnzeige
        let tief = t.tiefsterPunktM
        let s = Int(steil.rounded())

        var gruende: [String] = []
        let zeit: String
        if rinne || steil >= 38 {
            zeit = "Vor allem Frühjahr (März bis Mai), bei Firn"
            gruende.append(rinne
                ? "Rinnen sind eng und steil. Im Hochwinter sammelt sich dort Triebschnee, und Lockerschnee rutscht nach. Im Frühjahr hat sich die Schneedecke durch Schmelzen und Wiedergefrieren gesetzt und ist meist besser verbunden. Darum gelten Rinnen als klassische Frühjahrsziele. Das stimmt als Faustregel."
                : "Die obere Hälfte ist bis etwa \(s)° steil. So steile Hänge sind im Hochwinter nur bei sehr stabiler Lage sinnvoll (Stufe 1, höchstens 2 ohne Altschneeproblem). Im Frühjahr mit Firn sind sie oft gut und sicherer zu fahren.")
            gruende.append("Im Hochwinter nur bei Stufe 1 oder 2 ohne Altschnee- und Triebschneeproblem in dieser Exposition, und nur wenn die Steilstelle einsehbar ist.")
        } else if steil < 30 && (tief < 1200 || wald || hoch < 2000) {
            zeit = "Hochwinter, sobald genug Schnee liegt (Dezember bis Februar)"
            gruende.append("Die Tour bleibt meist unter 30° und liegt eher tief (Gipfel \(hoch) m). Sie eignet sich auch bei höherer Gefahrenstufe und nach Neuschnee. Im Frühjahr fehlt unten oft schon der Schnee.")
        } else if steil < 30 {
            zeit = "Ganze Saison, auch bei angespannter Lage"
            gruende.append("Die Tour bleibt meist unter 30°. Sie geht im Hochwinter wie im Frühjahr. Wichtig bleibt, ob steilere Hänge darüber liegen.")
        } else {
            zeit = "Hochwinter bei stabiler Lage und Frühjahr"
            gruende.append("Die obere Hälfte ist bis etwa \(s)° steil. Im Hochwinter bei Stufe 1 oder 2 gut, im Frühjahr bei Firn.")
        }
        if istNord {
            gruende.append("Nordhänge halten Pulverschnee lange und bleiben im Frühjahr länger winterlich. Dort hält sich aber auch schwacher Altschnee (kantige Kristalle) am längsten. Im Bericht prüfen, ob ein Altschneeproblem für Nord gilt.")
        }
        if istSued {
            gruende.append("Südhänge firnen im Frühjahr zuerst. Nach einer klaren, kalten Nacht früh aufsteigen und abfahren, sobald die Oberfläche angetaut ist (etwa 1 bis 2 cm weich). Wird der Schnee tief sulzig, steigt die Gefahr von Nassschneelawinen, meist ab Mittag.")
        }
        if hoch >= 2800 || gletscher {
            gruende.append("Hochtouren und Gletscher gehen meist erst im Frühjahr bis Frühsommer (April bis Juni), wenn Spalten gut eingeschneit sind und die Tage lang sind.")
        }
        if tief >= 1600 {
            gruende.append("Der Start liegt hoch (\(tief) m). So bleibt die Tour bis weit ins Frühjahr fahrbar.")
        }

        var heute: [String] = []
        if let bu = bulletin {
            let pr = Set(bu.echteProbleme.map(\.problemType))
            let stufe = bu.maxStufe
            if pr.contains("wet_snow") || pr.contains("gliding_snow") {
                heute.append("Heute nennt der Bericht Nass- oder Gleitschnee: früh starten und vor der Erwärmung zurück sein.")
            }
            if pr.contains("persistent_weak_layers") && (rinne || steil >= 35) {
                heute.append("Heute gibt es ein Altschneeproblem. Für steile Rinnen und Hänge ist das ein klares Warnzeichen.")
            }
            if pr.contains("wind_slab") && rinne {
                heute.append("Heute gibt es Triebschnee. Rinnen füllen sich besonders schnell damit.")
            }
            if stufe >= 3 && (rinne || steil >= 35) {
                heute.append("Heute gilt Stufe \(stufe). Der Richtwert liegt bei \(Int(Lawine.referenzwinkel(stufe)))°, die Steilstellen dieser Tour liegen darüber.")
            }
            if heute.isEmpty {
                heute.append("Aus dem heutigen Bericht ergibt sich nichts Besonderes für Jahreszeit und Tageszeit. Ampel und Probleme oben trotzdem beachten.")
            }
        }
        return WannFahren(zeit: zeit, gruende: gruende, heute: heute, rinne: rinne, steil: steil)
    }
}
