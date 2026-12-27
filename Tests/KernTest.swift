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

        // Lawinenwissen: Datei lesbar, alle fünf Probleme bekannt, Notrufnummern da, PC hat dieselbe Fassung
        let wissenDaten = try Data(contentsOf: URL(fileURLWithPath: "Resources/lawinenwissen.json"))
        if let w = Lawinenwissen.laden(aus: wissenDaten) {
            pruefe(w.probleme.map(\.typ) == ["new_snow", "wind_slab", "persistent_weak_layers", "wet_snow", "gliding_snow"], "Lawinenprobleme")
            pruefe(w.probleme.allSatisfy { Lawine.problemName($0.typ) != $0.typ }, "Namen der Lawinenprobleme")
            pruefe(w.notfall.nummern.map(\.nummer) == ["140", "112"] && w.notfall.schritte.count == 7, "Notfall")
            pruefe(w.quellen.allSatisfy { URL(string: $0.url)?.scheme == "https" }, "Quellen")
        } else { pruefe(false, "Lawinenwissen nicht lesbar") }
        pruefe((try? Data(contentsOf: URL(fileURLWithPath: "web/daten/lawinenwissen.json"))) == wissenDaten, "Lawinenwissen am PC ist eine andere Fassung")

        // Lagebericht am Punkt
        let altschnee = Lawinenproblem(problemType: "persistent_weak_layers", aspects: ["N", "NE", "E"],
                                       elevation: Hoehengrenze(lowerBound: "2000", upperBound: nil), validTimePeriod: nil, comment: nil)
        let pb = Bulletin(bulletinID: "p", publicationTime: nil, validTime: nil, regions: [],
                          dangerRatings: [Gefahrenbewertung(mainValue: "considerable", elevation: Hoehengrenze(lowerBound: "2000", upperBound: nil), validTimePeriod: nil),
                                          Gefahrenbewertung(mainValue: "moderate", elevation: Hoehengrenze(lowerBound: nil, upperBound: "2000"), validTimePeriod: nil)],
                          avalancheProblems: [altschnee], avalancheActivity: nil, snowpackStructure: nil, weatherForecast: nil, tendency: nil, unscheduled: nil)
        let u1 = Punktbericht.bewerte(neigung: 36, hoehe: 2300, exposition: 45, bulletin: pb)
        pruefe(u1.lage == .unguenstig && u1.stufe == 3 && u1.richtwert == 34 && u1.ampel == .rot, "Punkt ungünstig")
        let u2 = Punktbericht.bewerte(neigung: 30, hoehe: 2300, exposition: 200, bulletin: pb)
        pruefe(u2.lage == .ungenannt && u2.ampel == .gruen && u2.probleme[0].hoehePasst && !u2.probleme[0].richtungPasst, "Punkt Südhang")
        let u3 = Punktbericht.bewerte(neigung: 33, hoehe: 1930, exposition: 45, bulletin: pb)
        pruefe(u3.lage == .unguenstig && u3.stufe == 3 && u3.probleme[0].knapp, "Punkt knapp unter der Höhengrenze zählt dazu")
        let u4 = Punktbericht.bewerte(neigung: 33, hoehe: 1800, exposition: 45, bulletin: pb)
        pruefe(u4.lage == .ungenannt && u4.stufe == 2, "Punkt klar unter der Höhengrenze")
        pruefe(Punktbericht.bewerte(neigung: 33, hoehe: 2300, exposition: 118, bulletin: pb).lage == .unguenstig, "Punkt knapp neben Ost")
        pruefe(Punktbericht.bewerte(neigung: 4, hoehe: 2300, exposition: 45, bulletin: pb).lage == .ungenanntFlach, "Punkt flach")
        pruefe(Punktbericht.bewerte(neigung: 40, hoehe: 2300, exposition: 45, bulletin: nil).lage == .ohneBericht, "Punkt ohne Bericht")
        // nie milder als die Ampel der Karte
        for n in stride(from: 20.0, through: 50, by: 5) {
            for h in stride(from: 1500.0, through: 2500, by: 50) {
                for e in stride(from: 0.0, to: 360, by: 15) {
                    let a = Punktbericht.bewerte(neigung: n, hoehe: h, exposition: e, bulletin: pb).ampel
                    let b = Risiko.bewerte(neigung: n, hoehe: h, exposition: e, bulletin: pb).ampel
                    pruefe(a >= b, "Punkt milder als Karte bei \(n)° \(h) m \(e)°")
                }
            }
        }
        // Wind und Sonne
        let wind = Punktbericht.hauptwind([(40, 350), (40, 10), (5, 180)])
        pruefe(wind != nil && wind!.stunden == 2 && (wind!.richtung < 1 || wind!.richtung > 359), "Hauptwind über Nord")
        pruefe(Punktbericht.hauptwind([(8, 90)]) == nil, "Schwacher Wind")
        pruefe(Punktbericht.windLage(exposition: 180, windAus: 0) == .lee && Punktbericht.windLage(exposition: 10, windAus: 350) == .luv
               && Punktbericht.windLage(exposition: 90, windAus: 0) == .quer, "Lee und Luv")
        let mittag = Datum.iso("2026-12-21T11:05:00Z")!   // wahrer Mittag bei 14° Ost
        let so = Punktbericht.sonne(mittag, lat: 46.8, lon: 14)
        pruefe(abs(so.hoehe - (90 - 46.8 - 23.44)) < 0.6 && abs(so.azimut - 180) < 2, "Sonnenstand \(so)")
        pruefe(Punktbericht.sonnenZeit(tag: mittag, lat: 46.8, lon: 14, neigung: 35, exposition: 0) == nil, "Nordhang im Dezember ohne Sonne")
        let sued = Punktbericht.sonnenZeit(tag: mittag, lat: 46.8, lon: 14, neigung: 35, exposition: 180)
        pruefe((sued?.minuten ?? 0) > 420, "Südhang im Dezember")

        // Schneeprofil
        let caaml = """
        <?xml version="1.0"?><c:SnowProfile xmlns:c="http://caaml.org/Schemas/SnowProfileIACS/v6.0.4"><c:metaData><c:comment>Test</c:comment></c:metaData>
        <c:snowProfileResultsOf><c:SnowProfileMeasurements dir="top down"><c:weatherCond><c:airTempPres uom="degC">-3</c:airTempPres></c:weatherCond>
        <c:snowPackCond><c:hS><c:Components><c:height uom="cm">80</c:height></c:Components></c:hS></c:snowPackCond>
        <c:stratProfile><c:Layer><c:depthTop uom="cm">38</c:depthTop><c:thickness uom="cm">42</c:thickness><c:grainFormPrimary>DH</c:grainFormPrimary>
        <c:grainSize uom="mm"><c:Components><c:avg>3</c:avg><c:avgMax>4</c:avgMax></c:Components></c:grainSize><c:hardness uom="">F-4F</c:hardness><c:wetness uom="">M</c:wetness></c:Layer>
        <c:Layer><c:depthTop uom="cm">0</c:depthTop><c:thickness uom="cm">38</c:thickness><c:grainFormPrimary>RGwp</c:grainFormPrimary><c:hardness uom="">1F</c:hardness><c:wetness uom="">D</c:wetness></c:Layer></c:stratProfile>
        <c:tempProfile><c:Obs><c:depth uom="cm">0</c:depth><c:snowTemp uom="degC">-5.5</c:snowTemp></c:Obs></c:tempProfile>
        <c:stbTests><c:ExtColumnTest><c:failedOn><c:Layer><c:metaData><c:comment>am Rand</c:comment></c:metaData><c:depthTop uom="cm">38</c:depthTop></c:Layer><c:Results><c:testScore>ECTP17</c:testScore></c:Results></c:failedOn></c:ExtColumnTest>
        <c:ComprTest><c:failedOn><c:Layer><c:depthTop uom="cm">38</c:depthTop></c:Layer><c:Results><c:testScore>7</c:testScore></c:Results></c:failedOn></c:ComprTest>
        <c:KBTest><c:noFailure/></c:KBTest></c:stbTests></c:SnowProfileMeasurements></c:snowProfileResultsOf></c:SnowProfile>
        """
        if let sp = Schneeprofil.lesen(Data(caaml.utf8)) {
            pruefe(sp.tiefe == 80 && sp.schichten.count == 2 && sp.schichten[0].korn == "RGwp" && sp.schichten[1].groesse == 3, "Profil Schichten")
            pruefe(sp.luft == -3 && sp.bemerkung == "Test" && sp.temperaturen == [SchneeTemperatur(tiefe: 0, grad: -5.5)], "Profil Kopf")
            pruefe(sp.tests.map(\.ergebnis) == ["ECTP17", "CT7", "KBTX"] && sp.tests[0].bemerkung == "am Rand" && sp.tests[0].tiefe == 38, "Profil Tests")
            pruefe(sp.brueche(in: sp.schichten[1]).count == 2 && sp.brueche(in: sp.schichten[0]).isEmpty, "Bruch gehört zur Schicht darunter")
            pruefe(Lesehilfe.test(sp.tests[0]).hasPrefix("Nach 17 Schlägen (aus dem Ellbogen) lief der Bruch durch"), "ECTP17 erklärt")
            pruefe(Lesehilfe.korn("RGwp")?.name == "Rundkörniger Schnee" && Lesehilfe.korn("MFcr")?.name == "Schmelzkruste", "Kornform")
        } else { pruefe(false, "Schneeprofil nicht lesbar") }
        pruefe(Schneeprofil.lesen(Data("<html></html>".utf8)) == nil, "Kein Profil")
        pruefe(Lesehilfe.bereich("4F-1F", Lesehilfe.haerten) == "Vier Finger bis ein Finger" && Lesehilfe.haerteWert("4F-1F") == 2.5, "Handhärte")
        pruefe(Lesehilfe.bereich("", Lesehilfe.haerten) == nil && Lesehilfe.haerteWert("") == nil, "Handhärte leer")
        let pl = ProfilEintrag.liste(aus: Data(#"[{"id":"a","dateTime":"2026-12-26T23:30:00.000Z","latitude":46.9,"longitude":12.7,"stability":"very-poor"},{"id":"b"},{"id":5}]"#.utf8))
        pruefe(pl?.count == 1 && pl?[0].stabilitaet == .sehrSchwach && pl?[0].alter(jetzt: Datum.iso("2026-12-27T20:00:00Z")!) == 0, "Profilliste, Alter nach Wiener Zeit")
        // echte Profile, falls ein Ordner angegeben ist
        if let ordner = ProcessInfo.processInfo.environment["PROFILE"], let namen = try? FileManager.default.contentsOfDirectory(atPath: ordner) {
            for n in namen where n.hasSuffix(".xml") {
                let sp = Schneeprofil.lesen(try Data(contentsOf: URL(fileURLWithPath: ordner + "/" + n)))
                pruefe(sp != nil, "Profil \(n)")
                for s in sp?.schichten ?? [] { pruefe(s.korn.isEmpty || Lesehilfe.korn(s.korn) != nil, "Kornform \(s.korn)"); pruefe(s.haerte.isEmpty || Lesehilfe.bereich(s.haerte, Lesehilfe.haerten) != nil, "Härte \(s.haerte)"); pruefe(s.feuchte.isEmpty || Lesehilfe.bereich(s.feuchte, Lesehilfe.feuchten) != nil, "Feuchte \(s.feuchte)") }
                print(n, sp?.schichten.count ?? -1, "Schichten |", (sp?.tests ?? []).map { $0.ergebnis + ": " + Lesehilfe.test($0) }.joined(separator: " | "))
            }
        }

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
