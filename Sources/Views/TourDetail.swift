import SwiftUI
import MapKit
import Charts

struct TrackAbschnitt: Identifiable {
    let id: Int
    let klasse: Int
    let punkte: [TrackPunkt]
}

func abschnitte(_ p: [TrackPunkt]) -> [TrackAbschnitt] {
    guard !p.isEmpty else { return [] }
    var out: [TrackAbschnitt] = []
    var akt: [TrackPunkt] = [p[0]]
    var klasse = Risiko.neigungsKlasse(p[0].neigung)
    for q in p.dropFirst() {
        let k = Risiko.neigungsKlasse(q.neigung)
        akt.append(q)
        if k != klasse {
            out.append(TrackAbschnitt(id: out.count, klasse: klasse, punkte: akt))
            akt = [q]
            klasse = k
        }
    }
    if akt.count > 1 { out.append(TrackAbschnitt(id: out.count, klasse: klasse, punkte: akt)) }
    return out
}

struct TourDetail: View {
    let tour: Tour
    @EnvironmentObject var daten: DatenStore
    @EnvironmentObject var lawine: LawinenDienst
    @State private var wetterGipfel: WetterJetzt? = nil
    @State private var wetterStart: WetterJetzt? = nil
    @State private var wetterTage: Wetter.Taeglich? = nil
    @State private var gpxURL: URL? = nil
    @State private var vollbild = false
    @State private var wetterFehler = false
    @State private var stunden: [StundenWert] = []
    @State private var darueber: [Double]? = nil
    @State private var loeschenFragen = false
    @Environment(\.dismiss) private var schliessen
    @ObservedObject private var offline = OfflineDienst.shared
    @AppStorage("grundkarte") private var grundkarte: Grundkarte = .apple

    private var punkte: [TrackPunkt] { tour.punkte }
    private var bulletin: Bulletin? { lawine.bulletin(fuer: tour) }

    var body: some View {
        let p = punkte
        let risiko = Risiko.tour(p, bulletin: bulletin)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TourKarte(tour: tour, punkte: p, kritisch: risiko.kritisch, darueber: darueber)
                    .frame(height: 340)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusL, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        Button { vollbild = true } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(width: 36, height: 36)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .padding(10)
                    }
                    .overlay(alignment: .bottomLeading) { NeigungsLegende(mitGelaende: darueber != nil).padding(10) }

                kopf
                kennzahlen
                lawinenKarte(risiko)
                LawinenGelaendeKarte(tour: tour, abschnitte: lawinenAbschnitte(p, darueber ?? []), gesamt: Double(tour.laengeM),
                                     rechnet: darueber == nil, gpxURL: gpxURL)
                if tour.skidepot == nil && tour.fuss == nil && tour.skidepotHinweis == nil && tour.eigener != true {
                    Flaeche {
                        VStack(alignment: .leading, spacing: 6) {
                            Ueberschrift("Skidepot und zu Fuß")
                            Text("Für diese Tour gibt es keine offenen Angaben zu Skidepot oder Gehpassagen. Skitourenguru rechnet sie selbst und gibt sie nur mit Zustimmung frei.")
                                .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                        }
                    }
                }
                if tour.skidepot != nil || tour.fuss != nil || tour.skidepotHinweis != nil {
                    Flaeche {
                        VStack(alignment: .leading, spacing: 8) {
                            Ueberschrift("Skidepot und zu Fuß")
                            if let d = tour.skidepot, let p = punkte.min(by: { Geo.distanz($0.lat, $0.lon, d[0], d[1]) < Geo.distanz($1.lat, $1.lon, d[0], d[1]) }) {
                                Label("Skidepot bei \(Geo.hoehenText(Int(p.hoehe))), nach \(Geo.meterText(p.distanz))", systemImage: "figure.skiing.downhill")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            if let f = tour.fuss, !f.isEmpty {
                                Label("Fußpassage in der Karte gepunktet", systemImage: "figure.walk").font(.system(size: 14))
                            }
                            if let h = tour.skidepotHinweis {
                                Text("„\(h)“").font(.system(size: 14)).foregroundStyle(Theme.text.opacity(0.9))
                            }
                            Text("Lage: \(tour.skidepotQuelle ?? "Skitourenguru"). Vor Ort nach Verhältnissen entscheiden.")
                                .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                        }
                    }
                }
                if let b = tour.beschreibung {
                    BeschreibungsKarte(tour: tour, b: b)
                    if !b.bilder.isEmpty { BilderLeiste(bilder: b.bilder) }
                }
                profil
                steilstellen(p)
                wetter
                pruefung
                aktionen
                Text("Lesehilfe, keine Entscheidung. Hangneigung allein sagt nicht, ob ein Hang hält. Ersetzt weder Ausbildung noch LVS, Schaufel und Sonde.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
                    .padding(.top, 4)
            }
            .padding(16)
            .foregroundStyle(Theme.text)
        }
        .background(Theme.bg)
        .navigationTitle(tour.berg ?? tour.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { daten.favoritUmschalten(tour) } label: {
                    Image(systemName: daten.istFavorit(tour) ? "star.fill" : "star")
                        .foregroundStyle(daten.istFavorit(tour) ? Theme.warning : Theme.text)
                }
            }
        }
        .fullScreenCover(isPresented: $vollbild) {
            ZStack(alignment: .topTrailing) {
                TourKarte(tour: tour, punkte: p, kritisch: risiko.kritisch, darueber: darueber).ignoresSafeArea()
                Button { vollbild = false } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .bold))
                        .frame(width: 42, height: 42).background(.ultraThinMaterial, in: Circle())
                }
                .padding()
            }
        }
        .task {
            gpxURL = try? GPXExport.datei(tour)
            if let d = tour.darueber, d.count == punkte.count {
                darueber = d
            } else {
                darueber = await Gelaende.shared.gelaendeDarueber(punkte)
            }
            await lawine.aktualisieren()
            await wetterLaden()
        }
        .confirmationDialog("Eigenen Track löschen?", isPresented: $loeschenFragen, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { daten.eigeneLoeschen(tour); schliessen() }
        }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 6) {
            Ueberschrift([tour.gebirge, Regionen.name(tour.hauptRegion)].compactMap { $0 }.joined(separator: " · "))
            Text(tour.name)
                .font(.system(size: 28, weight: .bold))
                .tracking(-0.5)
            HStack(spacing: 8) {
                if let s = tour.schwierigkeit {
                    AmpelKapsel(text: [s, tour.bewertung.map { "(\($0))" } ?? tour.skala].compactMap { $0 }.joined(separator: " "),
                                farbe: Theme.schwierigkeit(tour.schwierigkeitsKlasse))
                }
                AmpelKapsel(text: tour.istGeprueft ? "Track geprüft" : "Track mit Hinweis", farbe: tour.istGeprueft ? Theme.success : Theme.warning)
            }
        }
    }

    private var kennzahlen: some View {
        Flaeche {
            Grid(horizontalSpacing: 12, verticalSpacing: 16) {
                GridRow {
                    Kennzahl(wert: "\(tour.hoehenmeterAnzeige) hm", titel: "Aufstieg", symbol: "arrow.up.right")
                    Kennzahl(wert: Geo.hoehenText(tour.gipfelAnzeige), titel: "Gipfel", symbol: "mountain.2")
                    Kennzahl(wert: Geo.meterText(Double(tour.laengeM)), titel: "Strecke", symbol: "point.topleft.down.to.point.bottomright.curvepath")
                }
                GridRow {
                    Kennzahl(wert: tour.aufstiegszeit.map { "\($0) h" } ?? "–", titel: "Aufstieg", symbol: "clock")
                    Kennzahl(wert: tour.expositionen.isEmpty ? "–" : tour.expositionen.joined(separator: " "), titel: "Exposition", symbol: "safari")
                    Kennzahl(wert: steilsteStelle >= 60 ? "60°+" : "\(Int(steilsteStelle.rounded()))°", titel: "Steilste", symbol: "triangle.lefthalf.filled")
                }
            }
        }
    }

    private var steilsteStelle: Double { punkte.map(\.neigung).max() ?? 0 }

    private func lawinenKarte(_ r: TourRisiko) -> some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Ueberschrift("Lawinenlage für diese Tour")
                    Spacer()
                    if let t = lawine.fuerTag { Text(Datum.tag(t)).font(.system(size: 12)).foregroundStyle(Theme.textMuted) }
                }
                if let b = bulletin {
                    HStack(alignment: .center, spacing: 16) {
                        HoehenStufenSymbol(oben: b.stufeOben, unten: b.stufeUnten, grenze: b.hoehengrenze)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            AmpelKapsel(text: r.ampel.text, farbe: Theme.ampel(r.ampel))
                            if r.meterRot > 0 {
                                Text("\(Int(r.meterRot)) m über dem Richtwert").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                            }
                        }
                    }
                    if let k = r.kritisch {
                        Text("Steilste Stelle im Verhältnis zum Richtwert: \(Int(k.neigung.rounded()))° bei \(Geo.hoehenText(Int(k.hoehe))), \(Geo.sektor(k.exposition)), nach \(Geo.meterText(k.distanz)).")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.text.opacity(0.9))
                    }
                    let alle = b.echteProbleme
                    if !alle.isEmpty {
                        Divider().overlay(Theme.border)
                        ForEach(alle) { pr in
                            ProblemZeile(problem: pr, betrifftMich: r.probleme.contains { $0.problemType == pr.problemType })
                        }
                    }
                    Divider().overlay(Theme.border)
                    BerichtText(bulletin: b)
                } else {
                    Text(lawine.laedt ? "Bericht wird geladen …" : "Für diese Tour liegt kein Lawinenbericht vor.")
                        .font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                }
            }
        }
    }

    private var profil: some View {
        let p = punkte
        let ab = abschnitte(p)
        let lo = (p.map(\.hoehe).min() ?? 0) - 40
        let hi = (p.map(\.hoehe).max() ?? 1000) + 60
        return Flaeche {
            VStack(alignment: .leading, spacing: 10) {
                Ueberschrift("Höhenprofil nach Steilheit")
                Chart {
                    ForEach(Array(p.enumerated()), id: \.offset) { _, q in
                        AreaMark(x: .value("km", q.distanz / 1000), yStart: .value("unten", lo), yEnd: .value("Höhe", q.hoehe))
                            .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.25), Theme.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    }
                    ForEach(ab) { a in
                        ForEach(Array(a.punkte.enumerated()), id: \.offset) { _, q in
                            LineMark(x: .value("km", q.distanz / 1000), y: .value("Höhe", q.hoehe), series: .value("Abschnitt", a.id))
                                .foregroundStyle(Theme.neigung(a.klasse))
                                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        }
                    }
                    if let g = bulletin?.hoehengrenze, g > lo, g < hi {
                        RuleMark(y: .value("Grenze", g))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .foregroundStyle(Theme.textMuted)
                            .annotation(position: .top, alignment: .leading) {
                                Text("Höhengrenze \(Int(g)) m").font(.system(size: 10)).foregroundStyle(Theme.textMuted)
                            }
                    }
                }
                .chartYScale(domain: lo...hi)
                .chartXAxisLabel("km")
                .chartYAxis { AxisMarks(position: .leading) }
                .frame(height: 190)
                NeigungsLegende()
            }
        }
    }

    private func steilstellen(_ p: [TrackPunkt]) -> some View {
        var m30 = 0.0, m35 = 0.0, m40 = 0.0
        for i in 1..<max(1, p.count) {
            let d = p[i].distanz - p[i - 1].distanz
            if p[i].neigung >= 30 { m30 += d }
            if p[i].neigung >= 35 { m35 += d }
            if p[i].neigung >= 40 { m40 += d }
        }
        return Flaeche {
            VStack(alignment: .leading, spacing: 12) {
                Ueberschrift("Steilheit entlang des Tracks")
                HStack {
                    Kennzahl(wert: Geo.meterText(m30), titel: "ab 30°")
                    Kennzahl(wert: Geo.meterText(m35), titel: "ab 35°")
                    Kennzahl(wert: Geo.meterText(m40), titel: "ab 40°")
                }
                Text("Gemessen am Geländemodell (DGM Kärnten 1 m, gerechnet auf rund 3 m und auf rund 20 m geglättet). Spitzkehren und Rücken können flacher sein als angezeigt.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
        }
    }

    private var wetter: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 12) {
                Ueberschrift("Bergwetter")
                if let g = wetterGipfel {
                    HStack(alignment: .top) {
                        wetterSpalte("Gipfel \(tour.gipfelAnzeige) m", g)
                        if let s = wetterStart { wetterSpalte("Start \(Int(punkte.first?.hoehe ?? 0)) m", s) }
                    }
                    if !stunden.isEmpty {
                        Divider().overlay(Theme.border)
                        Text("Gipfel, nächste 24 Stunden (Wind km/h, Neuschnee cm)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textMuted)
                        StundenLeiste(werte: stunden)
                    }
                    if let d = wetterTage {
                        Divider().overlay(Theme.border)
                        ForEach(Array(d.time.enumerated()), id: \.offset) { i, tag in
                            if i >= 1 {
                                HStack {
                                    Text(wochentag(tag)).font(.system(size: 14, weight: .semibold)).frame(width: 90, alignment: .leading)
                                    Label("\(fmt(d.snowfall_sum[i])) cm", systemImage: "snowflake")
                                    Spacer()
                                    Text("\(fmt(d.temperature_2m_min[i]))° / \(fmt(d.temperature_2m_max[i]))°")
                                    Label("\(fmt(d.wind_speed_10m_max[i]))", systemImage: "wind")
                                }
                                .font(.system(size: 13).monospacedDigit())
                            }
                        }
                    }
                    Text("Open-Meteo, Modelle für die angegebene Höhe.").font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                } else if wetterFehler {
                    Text("Wetter gerade nicht erreichbar.").font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                } else {
                    ProgressView().tint(Theme.textMuted)
                }
            }
        }
    }

    private func wetterSpalte(_ titel: String, _ w: WetterJetzt) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titel).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textMuted)
            Text("\(fmt(w.temperatur))°").font(.zahlMittel)
            Text("Wind \(fmt(w.wind)) km/h, Böen \(fmt(w.boeen))").font(.system(size: 12))
            Text("Neuschnee 24 h: \(fmt(w.neuschnee24h)) cm").font(.system(size: 12))
            if let n = w.nullgrad { Text("Nullgradgrenze \(Int(n)) m").font(.system(size: 12)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pruefung: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 8) {
                Ueberschrift("Track und Quelle")
                Text(tour.quelle).font(.system(size: 14, weight: .semibold))
                if !tour.hinweis.isEmpty {
                    Label(tour.hinweis, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.warning)
                } else {
                    Label("Start, Gipfelhöhe und Höhenmeter passen zu den Eckdaten.", systemImage: "checkmark.seal")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.success)
                }
                if !tour.url.isEmpty, let u = URL(string: tour.url) {
                    Link(destination: u) {
                        Label("Beschreibung auf \(tour.eckdatenQuelle)", systemImage: "safari")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .tint(Theme.accent)
                }
            }
        }
    }

    private var aktionen: some View {
        VStack(spacing: 10) {
            if let u = gpxURL {
                ShareLink(item: u) {
                    Label("GPX teilen oder an Garmin senden", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PrimaerKnopf())
            }
            Button {
                let ziel = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: tour.startLat, longitude: tour.startLon)))
                ziel.name = "Start: \(tour.name)"
                ziel.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
            } label: {
                Label("Anfahrt zum Ausgangspunkt", systemImage: "car")
            }
            .buttonStyle(SekundaerKnopf())
            Button { offlineSpeichern() } label: {
                if offline.laeuft {
                    HStack { ProgressView(value: offline.fortschritt).tint(Theme.accent); Text("\(Int(offline.fortschritt * 100)) %") }
                } else {
                    Label("Tour offline speichern", systemImage: "arrow.down.circle")
                }
            }
            .buttonStyle(SekundaerKnopf())
            .disabled(offline.laeuft)
            if let m = offline.meldung { Text(m).font(.system(size: 13)).foregroundStyle(Theme.textMuted) }
            if tour.eigener == true {
                Button(role: .destructive) { loeschenFragen = true } label: { Label("Eigenen Track löschen", systemImage: "trash") }
                    .buttonStyle(SekundaerKnopf())
            }
            Text("Garmin: in der Garmin-Connect-App über Teilen öffnen, oder am Computer unter Strecken > Importieren. Offline: Gelände, Steilheit, Grundkarte (\(grundkarte.titel)) und Bilder rund um die Tour.")
                .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
        }
    }

    private func offlineSpeichern() {
        let p = punkte
        guard let a = p.map(\.lat).min(), let b = p.map(\.lat).max(), let c = p.map(\.lon).min(), let d = p.map(\.lon).max() else { return }
        let rLat = 0.012, rLon = 0.018   // rund 1,3 km Rand
        let bilder = (tour.beschreibung?.bilder ?? []).flatMap { [URL(string: $0.vorschau), URL(string: $0.url)] }.compactMap { $0 }
        offline.laden(name: tour.name, nord: b + rLat, sued: a - rLat, west: c - rLon, ost: d + rLon, grundkarte: grundkarte, bilder: bilder)
    }

    private func wetterLaden() async {
        let gipfel = punkte.max { $0.hoehe < $1.hoehe }
        if let g = gipfel, let w = try? await WetterDienst.laden(lat: g.lat, lon: g.lon, hoehe: g.hoehe) {
            wetterGipfel = WetterDienst.jetzt(w)
            wetterTage = w.daily
            stunden = StundenWetter.werte(w)
        }
        if let s = punkte.first, let w = try? await WetterDienst.laden(lat: s.lat, lon: s.lon, hoehe: s.hoehe) {
            wetterStart = WetterDienst.jetzt(w)
        }
        if wetterGipfel == nil { wetterFehler = true }
    }

    private func fmt(_ d: Double?) -> String { d.map { String(Int($0.rounded())) } ?? "–" }

    private func wochentag(_ s: String) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        guard let d = f.date(from: s) else { return s }
        let o = DateFormatter(); o.locale = Locale(identifier: "de_AT"); o.dateFormat = "EEEE"
        return Calendar.current.isDateInToday(d) ? "Heute" : (Calendar.current.isDateInTomorrow(d) ? "Morgen" : o.string(from: d))
    }
}

/// 3D-Karte mit dem Track, gefärbt nach Steilheit
struct TourKarte: View {
    let tour: Tour
    let punkte: [TrackPunkt]
    let kritisch: TrackPunkt?
    var darueber: [Double]? = nil
    /// Kameraabstand in Metern: weit draußen werden die Linien schmaler
    @State private var abstand: Double = 6000

    private var faktor: CGFloat { CGFloat(min(1, max(0.35, 4500 / max(abstand, 1)))) }

    var body: some View {
        let ab = abschnitte(punkte)
        let f = faktor
        let gelaende = lawinenAbschnitte(punkte, darueber ?? [])
        let alle = punkte.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        Map(initialPosition: startPosition) {
            // Lawinengelände als breiter roter Schatten unter dem Track (wie die Markierungen bei Skitourenguru)
            ForEach(gelaende) { g in
                let teil = punkte.filter { $0.distanz >= g.von.distanz && $0.distanz <= g.bis.distanz }
                MapPolyline(coordinates: teil.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                    .stroke((g.nurDarueber ? Theme.warning : Theme.danger).opacity(0.4), style: StrokeStyle(lineWidth: 20 * f, lineCap: .round, lineJoin: .round))
            }
            // Vorschau B: weißer Rand, darauf die ganze Linie nach Steilheit gefärbt
            MapPolyline(coordinates: alle)
                .stroke(Color.white, style: StrokeStyle(lineWidth: max(2.5, 8.5 * f), lineCap: .round, lineJoin: .round))
            ForEach(ab) { a in
                MapPolyline(coordinates: a.punkte.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                    .stroke(Theme.neigungLinie(a.klasse), style: StrokeStyle(lineWidth: max(1.5, 5 * f), lineCap: .round, lineJoin: .round))
            }
            // Lawinenzeichen am Beginn jedes Abschnitts im Lawinengelände
            ForEach(gelaende) { g in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: g.von.lat, longitude: g.von.lon), anchor: .bottom) {
                    LawinenZeichen(gelb: g.nurDarueber).frame(width: 26, height: 23)
                }
            }
            // Fußpassagen und Skidepot (Skitourenguru)
            ForEach(Array(fussAbschnitte.enumerated()), id: \.offset) { _, f in
                MapPolyline(coordinates: f)
                    .stroke(Color.black, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 6]))
            }
            if let f = fussAbschnitte.first?.first {
                Annotation("Zu Fuß", coordinate: f) {
                    Image(systemName: "figure.walk").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white).padding(5).background(Color.black.opacity(0.85), in: Circle())
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                }
            }
            if let d = tour.skidepot, d.count >= 2 {
                Annotation("Skidepot", coordinate: CLLocationCoordinate2D(latitude: d[0], longitude: d[1])) {
                    Image(systemName: "figure.skiing.downhill").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white).padding(5).background(Theme.accent.opacity(0.95), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white, lineWidth: 1.5))
                }
            }
            if let s = punkte.first {
                Annotation("Start", coordinate: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon)) {
                    Image(systemName: "flag.fill").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.onAccent).padding(6).background(Theme.accent, in: Circle())
                }
            }
            if let g = punkte.max(by: { $0.hoehe < $1.hoehe }) {
                Annotation(Geo.hoehenText(Int(g.hoehe)), coordinate: CLLocationCoordinate2D(latitude: g.lat, longitude: g.lon)) {
                    Image(systemName: "mountain.2.fill").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.bg).padding(6).background(Theme.text, in: Circle())
                }
            }
            if let k = kritisch, k.neigung >= 30 {
                Annotation("\(Int(k.neigung.rounded()))°", coordinate: CLLocationCoordinate2D(latitude: k.lat, longitude: k.lon)) {
                    Image(systemName: "exclamationmark").font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.white).padding(6).background(Theme.danger, in: Circle())
                }
            }
        }
        .onMapCameraChange(frequency: .onEnd) { k in abstand = k.camera.distance }
        .mapStyle(.hybrid(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls { MapCompass(); MapPitchToggle(); MapScaleView() }
    }

    /// Fußpassagen als Koordinatenfolgen (aus dem Feld "fuss": Punktindizes von/bis)
    private var fussAbschnitte: [[CLLocationCoordinate2D]] {
        (tour.fuss ?? []).compactMap { a in
            guard a.count == 2, a[0] >= 0, a[1] < tour.track.count, a[0] < a[1] else { return nil }
            return tour.track[a[0]...a[1]].map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }
        }
    }

    private var startPosition: MapCameraPosition {
        let lats = punkte.map(\.lat), lons = punkte.map(\.lon)
        guard let a = lats.min(), let b = lats.max(), let c = lons.min(), let d = lons.max() else { return .automatic }
        let mitte = CLLocationCoordinate2D(latitude: (a + b) / 2, longitude: (c + d) / 2)
        let ausdehnung = max(Geo.distanz(a, c, b, d), 1500)
        return .camera(MapCamera(centerCoordinate: mitte, distance: ausdehnung * 2.4, heading: 0, pitch: 55))
    }
}

struct NeigungsLegende: View {
    var mitGelaende = false
    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<5, id: \.self) { k in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.neigungLinie(k)).frame(width: 12, height: 6)
                    Text(["<30°", "30°", "35°", "40°", "45°+"][k]).font(.system(size: 10, weight: .semibold))
                }
            }
            if mitGelaende {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.danger.opacity(0.5)).frame(width: 14, height: 8)
                    RoundedRectangle(cornerRadius: 3).fill(Theme.warning.opacity(0.5)).frame(width: 14, height: 8)
                    Text("Lawinengelände, darüber").font(.system(size: 10, weight: .semibold))
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .foregroundStyle(Theme.text)
    }
}
