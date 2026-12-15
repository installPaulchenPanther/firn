import Foundation

@main
struct KernTest {
    static func main() throws {
        var fehler = 0
        func pruefe(_ b: Bool, _ t: String) { if !b { print("FEHLER:", t); fehler += 1 } }

        // Geo
        pruefe(Geo.sektor(0) == "N" && Geo.sektor(44) == "NO" && Geo.sektor(180) == "S" && Geo.sektor(350) == "N", "Sektoren")
        pruefe(abs(Geo.distanz(46.6, 13.6, 46.61, 13.6) - 1112) < 5, "Distanz")
        pruefe(Geo.kurzAusWort("Nordost") == "NO", "Ausrichtung Wort")

        // Suche und Berichtstext
        let probe = beispiel().touren[0]
        pruefe(probe.passt(zu: "test") && probe.passt(zu: "TEST") && !probe.passt(zu: "dobratsch"), "Suche einfach")
        pruefe(Tour.normalisiere("Kölnbreinspitze") == Tour.normalisiere("koelnbreinspitze"), "Suche Umlaute")
        pruefe(Lawine.sauber("Erster Satz. <br/> <br/> Zweiter Satz.") == "Erster Satz.\n\nZweiter Satz.", "Bericht ohne HTML")

        // Datenpaket
        let pfad = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "data/Skitouren-Daten.json"
        let mitDaten = FileManager.default.fileExists(atPath: pfad)
        let paket = mitDaten ? try JSONDecoder().decode(DatenPaket.self, from: Data(contentsOf: URL(fileURLWithPath: pfad))) : beispiel()
        if mitDaten { pruefe(paket.touren.count >= 100, "Anzahl Touren \(paket.touren.count)") }
        if mitDaten {
            var ohneRegion = 0
            for tour in paket.touren {
                pruefe(tour.track.count >= 20, "\(tour.name): zu wenige Punkte")
                pruefe(tour.track.allSatisfy { $0.count == 5 && $0[2] > 300 && $0[2] < 4000 && $0[3] >= 0 && $0[3] <= 90 && $0[4] >= 0 && $0[4] <= 360 },
                       "\(tour.name): Punktwerte außerhalb des Bereichs")
                if tour.regionen.isEmpty { ohneRegion += 1 }
                for f in tour.fuss ?? [] {
                    pruefe(f.count == 2 && f[0] >= 0 && f[0] < f[1] && f[1] < tour.track.count, "\(tour.name): Fußpassage außerhalb des Tracks")
                }
                if let d = tour.darueber { pruefe(d.count == tour.track.count, "\(tour.name): Gelände darüber passt nicht zum Track") }
                if let s = tour.skidepot { pruefe(s.count == 2, "\(tour.name): Skidepot ohne Koordinate") }
                let geglaettet = tour.punkte.map(\.neigung).max() ?? 0
                pruefe(geglaettet <= 60, "\(tour.name): geglättete Neigung \(Int(geglaettet))°")
            }
            pruefe(ohneRegion == 0, "Touren ohne Region: \(ohneRegion)")
            pruefe(Set(paket.touren.map(\.id)).count == paket.touren.count, "doppelte IDs")
        }
        let t = paket.touren[0]
        let p = t.punkte
        pruefe(p.count >= 3 && p.last!.distanz > 100, "Punkte und Distanz")

        // Lawinenbericht
        if CommandLine.arguments.count > 2 {
            let b = try JSONDecoder().decode(EAWSAntwort.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
            pruefe(!b.bulletins.isEmpty, "Bulletins")
            var zaehl: [Ampel: Int] = [:]
            for tour in paket.touren {
                let bul = b.bulletins.first { bb in tour.regionen.contains { bb.gilt(fuer: $0) } }
                let r = Risiko.tour(tour.punkte, bulletin: bul)
                zaehl[r.ampel, default: 0] += 1
            }
            print("Risiko heute:", zaehl.map { "\($0.key): \($0.value)" }.sorted().joined(separator: ", "))
            let erste = b.bulletins[0]
            print("Bulletin 1: Stufe oben \(erste.stufeOben), unten \(erste.stufeUnten), Grenze \(erste.hoehengrenze ?? -1), Probleme:", erste.echteProbleme.map { Lawine.problemName($0.problemType) })
        }

        // Risiko-Regeln mit künstlichem Bericht
        let json = """
        {"bulletins":[{"bulletinID":"x","regions":[{"regionID":"AT-02-13"}],
         "dangerRatings":[{"mainValue":"considerable","elevation":{"lowerBound":"2000"}},{"mainValue":"moderate","elevation":{"upperBound":"2000"}}],
         "avalancheProblems":[{"problemType":"wind_slab","aspects":["N","NE","E"],"elevation":{"lowerBound":"2000"}}]}]}
        """
        let kb = try JSONDecoder().decode(EAWSAntwort.self, from: Data(json.utf8)).bulletins[0]
        pruefe(kb.stufe(hoehe: 2100) == 3 && kb.stufe(hoehe: 1500) == 2, "Stufe nach Höhe")
        pruefe(Risiko.bewerte(neigung: 36, hoehe: 2100, exposition: 10, bulletin: kb).ampel == .rot, "rot: steil + Problem")
        pruefe(Risiko.bewerte(neigung: 36, hoehe: 1500, exposition: 10, bulletin: kb).ampel == .gruen, "grün unten, Stufe 2")
        pruefe(Risiko.bewerte(neigung: 32, hoehe: 2100, exposition: 180, bulletin: kb).ampel == .gelb, "gelb knapp unter Richtwert")
        pruefe(Risiko.bewerte(neigung: 25, hoehe: 2100, exposition: 10, bulletin: nil).ampel == .grau, "grau ohne Bericht")
        pruefe(kb.probleme(hoehe: 2100, exposition: 180).isEmpty, "Problem nicht auf Süd")

        // Beispiel-Tour ohne Datenpaket
        _ = beispiel

        // Glossar: Erklärungen zu Begriffen im Bericht
        if let gd = try? Data(contentsOf: URL(fileURLWithPath: "Resources/glossar.json")), let gl = Glossar.laden(aus: gd) {
            pruefe(gl.begriffe.count >= 100, "Glossar: zu wenige Begriffe")
            let st = gl.teile("Lawinen können im kantig aufgebauten Altschnee anreißen. Wummgeräusche beim Betreten der Schneedecke. Anrisse.")
            let gefunden = st.compactMap { t -> String? in if case let .begriff(w, _) = t { return w }; return nil }
            pruefe(gefunden.contains("kantig") && gefunden.contains("Schneedecke") && gefunden.contains("Wummgeräusche"), "Glossar findet Begriffe: \(gefunden)")
            pruefe(!gefunden.contains("Risse"), "Glossar nur am Wortanfang")
            let zusammen = st.map { t -> String in switch t { case let .text(s): return s; case let .begriff(w, _): return w } }.joined()
            pruefe(zusammen.hasPrefix("Lawinen können im kantig") && zusammen.hasSuffix("Anrisse."), "Glossar verliert keinen Text")
            pruefe(gl.begriff(fuer: "Triebschnee") != nil, "Glossar Lawinenproblem")
        } else {
            pruefe(false, "Glossar fehlt")
        }

        // Wann fahren
        let flach = Saison.bewerte(beispiel().touren[0], bulletin: nil)
        pruefe(flach.zeit.hasPrefix("Hochwinter") && flach.heute.isEmpty, "Wann fahren flach: \(flach.zeit)")
        let r0 = beispiel().touren[0]
        let rinne = Tour(id: "r", name: "Testspitze Nordrinne", url: "", quelle: "", eckdatenQuelle: "", gebirge: nil, berg: nil, gipfelhoehe: 2400,
                         hoehenmeter: 900, schwierigkeit: "Schwer", skala: nil, ausrichtung: "Nord", aufstiegszeit: nil, start: r0.start,
                         pruefung: "gruen", hinweis: "", regionen: r0.regionen, laengeM: 300, aufstiegTrackM: 900, hoechsterPunktM: 2400,
                         tiefsterPunktM: 1500, maxNeigung: 42, track: [[46.600, 13.6, 1500, 25, 0], [46.601, 13.6, 2000, 40, 0], [46.602, 13.6, 2400, 42, 0]])
        let wr = Saison.bewerte(rinne, bulletin: kb)
        pruefe(wr.rinne && wr.zeit.hasPrefix("Vor allem Frühjahr") && wr.gruende.contains { $0.hasPrefix("Nordhänge") } && !wr.heute.isEmpty, "Wann fahren Rinne")

        // GPX
        let g = GPXExport.text(t)
        pruefe(g.contains("<trkpt") && g.contains("</gpx>"), "GPX")

        print(fehler == 0 ? "OK alle Prüfungen" : "\(fehler) Fehler")
        if fehler > 0 { exit(1) }
    }

    static func beispiel() -> DatenPaket {
        let tour = Tour(id: "t", name: "Test", url: "", quelle: "", eckdatenQuelle: "", gebirge: nil, berg: nil, gipfelhoehe: 2000,
                        hoehenmeter: 500, schwierigkeit: "Leicht", skala: nil, ausrichtung: "Nord", aufstiegszeit: nil, start: [46.6, 13.6],
                        pruefung: "gruen", hinweis: "", regionen: ["AT-02-13"], laengeM: 300, aufstiegTrackM: 500, hoechsterPunktM: 2000,
                        tiefsterPunktM: 1500, maxNeigung: 36,
                        track: [[46.600, 13.6, 1500, 20, 0], [46.601, 13.6, 1700, 32, 0], [46.602, 13.6, 2000, 36, 0]])
        return DatenPaket(version: 1, erstellt: "", anzahl: 1, hinweis: nil, touren: [tour])
    }
}
