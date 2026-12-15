import SwiftUI
import SafariServices

// MARK: - Bild aus dem Netz mit eigenem Zwischenspeicher (auch offline)

struct NetzBild: View {
    let url: URL?
    var fuellen = true
    @State private var bild: UIImage? = nil
    @State private var fehlt = false

    var body: some View {
        ZStack {
            Theme.surfaceDim
            if let b = bild {
                Image(uiImage: b).resizable().aspectRatio(contentMode: fuellen ? .fill : .fit)
            } else if fehlt {
                Image(systemName: "photo").foregroundStyle(Theme.textFaint)
            } else {
                ProgressView().tint(Theme.textMuted)
            }
        }
        .task(id: url) {
            guard let u = url else { fehlt = true; return }
            if let d = await BildSpeicher.daten(u), let b = UIImage(data: d) { bild = b } else { fehlt = true }
        }
    }
}

// MARK: - Beschreibung und Bilder von bergsteigen.com

struct BeschreibungsKarte: View {
    let tour: Tour
    let b: Beschreibung
    @State private var lang = false

    var body: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 12) {
                Ueberschrift("Beschreibung")
                if let c = b.charakter, !c.isEmpty {
                    Text(c).font(.system(size: 15)).lineLimit(lang ? nil : 5)
                }
                if lang {
                    abschnitt("Route", b.route)
                    abschnitt("Abfahrt", b.abfahrt)
                    abschnitt("Anfahrt", b.anreise)
                    if b.talort != nil || b.ausgangspunkt != nil {
                        VStack(alignment: .leading, spacing: 4) {
                            if let t = b.talort { Label("Talort: \(t)", systemImage: "house") }
                            if let a = b.ausgangspunkt { Label("Ausgangspunkt: \(a)", systemImage: "parkingsign") }
                        }
                        .font(.system(size: 14))
                    }
                }
                Button(lang ? "Weniger anzeigen" : "Ganze Beschreibung lesen") {
                    withAnimation(.easeInOut(duration: 0.2)) { lang.toggle() }
                }
                .font(.system(size: 14, weight: .semibold))
                .tint(Theme.accent)
                Text(quelle).font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
        }
    }

    private var quelle: String {
        var t = "Text: \(tour.eckdatenQuelle)"
        if let a = b.autor { t += ", \(a)" }
        if let s = b.infostand { t += ", Stand \(s)" }
        return t + ". Nur private Nutzung."
    }

    @ViewBuilder
    private func abschnitt(_ titel: String, _ text: String?) -> some View {
        if let t = text, !t.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(titel).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                Text(t).font(.system(size: 15))
            }
        }
    }
}

struct BilderLeiste: View {
    let bilder: [Bild]
    @State private var gewaehlt: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Ueberschrift("Bilder (\(bilder.count))")
                .padding(.horizontal, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(Array(bilder.enumerated()), id: \.offset) { i, b in
                        Button { gewaehlt = i } label: {
                            NetzBild(url: URL(string: b.vorschau))
                                .frame(width: 220, height: 130)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous))
                        }
                        .accessibilityLabel(b.titel)
                    }
                }
            }
        }
        .fullScreenCover(isPresented: Binding(get: { gewaehlt != nil }, set: { if !$0 { gewaehlt = nil } })) {
            BildGalerie(bilder: bilder, start: gewaehlt ?? 0) { gewaehlt = nil }
        }
    }
}

struct BildGalerie: View {
    let bilder: [Bild]
    let start: Int
    let schliessen: () -> Void
    @State private var seite = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $seite) {
                ForEach(Array(bilder.enumerated()), id: \.offset) { i, b in
                    VStack(spacing: 12) {
                        Spacer()
                        NetzBild(url: URL(string: b.url), fuellen: false)
                            .frame(maxWidth: .infinity)
                            .background(Color.black)
                        Text(b.titel).font(.system(size: 14)).foregroundStyle(Theme.text).padding(.horizontal, 20)
                        Spacer()
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            Button(action: schliessen) {
                Image(systemName: "xmark").font(.system(size: 16, weight: .bold))
                    .frame(width: 42, height: 42).background(.ultraThinMaterial, in: Circle())
            }
            .foregroundStyle(Theme.text)
            .padding()
        }
        .onAppear { seite = start }
    }
}

// MARK: - Lawinengelände entlang der Route

struct LawinenAbschnitt: Identifiable {
    let id: Int
    let von: TrackPunkt
    let bis: TrackPunkt
    let laenge: Double
    let maxSelbst: Double
    let maxDarueber: Double
    /// Track selbst flacher als 30°, aber steiles Gelände darüber
    var nurDarueber: Bool { maxSelbst < 30 }
}

/// Zusammenhängende Abschnitte im Lawinengelände (Track oder Gelände darüber ab 30°), ab 50 m Länge, Lücken unter 40 m überbrückt.
func lawinenAbschnitte(_ p: [TrackPunkt], _ d: [Double]) -> [LawinenAbschnitt] {
    guard p.count == d.count, p.count > 1 else { return [] }
    var out: [LawinenAbschnitt] = []
    var start: Int? = nil
    var letzte = 0
    func abschliessen(_ s: Int, _ e: Int) {
        let laenge = p[e].distanz - p[s].distanz
        guard laenge >= 50 else { return }
        let selbst = p[s...e].map(\.neigung).max() ?? 0
        let drueber = d[s...e].max() ?? 0
        out.append(LawinenAbschnitt(id: out.count, von: p[s], bis: p[e], laenge: laenge, maxSelbst: selbst, maxDarueber: drueber))
    }
    for i in p.indices {
        // d enthält schon die Steilheit am Punkt (außer im Wald), deshalb zählt nur d
        let drin = d[i] >= 30
        if drin {
            if start == nil { start = i }
            letzte = i
        } else if let s = start, p[i].distanz - p[letzte].distanz > 40 {
            abschliessen(s, letzte)
            start = nil
        }
    }
    if let s = start { abschliessen(s, letzte) }
    return out
}

struct LawinenGelaendeKarte: View {
    let tour: Tour
    let abschnitte: [LawinenAbschnitt]
    let gesamt: Double
    let rechnet: Bool
    let gpxURL: URL?
    @State private var stgHinweis = false
    @State private var safari: URL? = nil
    @State private var gistLaeuft = false
    @State private var gistFehler: String? = nil

    var body: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 12) {
                Ueberschrift("Typisches Lawinengelände (Skitourenguru)")
                if abschnitte.isEmpty && !rechnet {
                    Text("Firn zeigt typisches Lawinengelände nur aus den Daten von Skitourenguru und rechnet nichts selbst. Diese Daten gibt Skitourenguru nur mit Zustimmung frei, die Anfrage läuft. Bis dahin: Route oder Track direkt bei Skitourenguru ansehen.")
                        .font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                } else if rechnet {
                    HStack(spacing: 8) { ProgressView().tint(Theme.textMuted); Text("Gelände wird geprüft …").font(.system(size: 14)) }
                } else {
                    let summe = abschnitte.reduce(0) { $0 + $1.laenge }
                    HStack {
                        Kennzahl(wert: Geo.meterText(summe), titel: "im Lawinengelände")
                        Kennzahl(wert: "\(abschnitte.count)", titel: "Schlüsselstellen")
                        Kennzahl(wert: gesamt > 0 ? "\(Int((summe / gesamt * 100).rounded())) %" : "–", titel: "der Strecke")
                    }
                    ForEach(abschnitte.prefix(8)) { a in
                        HStack(alignment: .top, spacing: 10) {
                            Circle().fill(a.nurDarueber ? Theme.warning : Theme.danger).frame(width: 10, height: 10).padding(.top, 5)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(Geo.meterText(a.von.distanz)) bis \(Geo.meterText(a.bis.distanz)) · \(Geo.hoehenText(Int(a.von.hoehe))) bis \(Geo.hoehenText(Int(a.bis.hoehe)))")
                                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                Text(a.nurDarueber
                                     ? "Track flacher als 30°, aber Hänge bis \(Int(a.maxDarueber.rounded()))° darüber"
                                     : "Track bis \(Int(a.maxSelbst.rounded()))°, \(Geo.sektor(a.von.exposition))")
                                    .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                            }
                        }
                    }
                    Text("Rot: der Track selbst ist ab 30° steil. Gelb: der Track ist flacher, aber bis 100 m daneben liegen mindestens 20 m höher Hänge ab 30°, von denen eine Lawine kommen kann. Gerechnet aus dem Geländemodell (DGM Kärnten 1 m, auf rund 3 m), nach der Idee von Skitourenguru. Ersetzt nicht die Bewertung von Skitourenguru.")
                        .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                }
                Divider().overlay(Theme.border)
                if let s = tour.skitourenguru, let u = URL(string: s) {
                    Button { safari = u } label: {
                        Label("Diese Route bei Skitourenguru ansehen", systemImage: "safari")
                    }
                    .buttonStyle(SekundaerKnopf())
                }
                Button {
                    if GistDienst.hatSchluessel {
                        gistLaeuft = true
                        Task {
                            do { safari = try await GistDienst.skitourenguruLink(tour) } catch { gistFehler = error.localizedDescription }
                            gistLaeuft = false
                        }
                    } else {
                        if let g = gpxURL { GPXAblage.ablegen(g) }
                        stgHinweis = true
                    }
                } label: {
                    if gistLaeuft {
                        HStack(spacing: 8) { ProgressView(); Text("Track wird übergeben …") }
                    } else {
                        Label("Track bei Skitourenguru bewerten", systemImage: "checkmark.shield")
                    }
                }
                .buttonStyle(SekundaerKnopf())
                .disabled(gistLaeuft)
                if GistDienst.hatSchluessel {
                    Text("Firn legt den Track als geheimen Gist ab und öffnet ihn in Skitourenguru. Dort Gefahrenstufe, kritische Höhe und Hangrichtungen aus dem Bericht einstellen und „Start Bewertung“ tippen.")
                        .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                }
                if let f = gistFehler { Text(f).font(.system(size: 13)).foregroundStyle(Theme.danger) }
            }
        }
        .alert("Track bei Skitourenguru bewerten", isPresented: $stgHinweis) {
            Button("Skitourenguru öffnen") { safari = URL(string: "https://www.skitourenguru.com/rating-view") }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die GPX-Datei liegt jetzt in der Dateien-App unter Auf meinem iPhone > Firn. Bei Skitourenguru auf „Lade GPX-File“ tippen und die Datei „\(gpxURL?.lastPathComponent ?? "")“ wählen. Gefahrenstufe und Höhe dort aus dem Bericht eintragen. Schneller geht es mit einem GitHub-Schlüssel unter Mehr > Skitourenguru.")
        }
        .sheet(item: $safari) { u in SafariAnsicht(url: u).ignoresSafeArea() }
    }
}

extension URL: @retroactive Identifiable { public var id: String { absoluteString } }

struct SafariAnsicht: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let c = SFSafariViewController(url: url)
        c.preferredControlTintColor = UIColor(Theme.accent)
        c.preferredBarTintColor = UIColor(Theme.bg)
        return c
    }
    func updateUIViewController(_ c: SFSafariViewController, context: Context) {}
}

/// Legt GPX-Dateien in den Dokumente-Ordner der App (in der Dateien-App sichtbar unter Auf meinem iPhone > Firn).
enum GPXAblage {
    static func ablegen(_ quelle: URL) {
        let ziel = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(quelle.lastPathComponent)
        try? FileManager.default.removeItem(at: ziel)
        try? FileManager.default.copyItem(at: quelle, to: ziel)
    }
}

// MARK: - Lawinenbericht als Text

struct BerichtText: View {
    let bulletin: Bulletin
    @State private var offen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let h = bulletin.schlagzeile {
                GlossarText(text: h, groesse: 15, gewicht: .semibold)
            }
            if offen {
                if let c = bulletin.avalancheActivity?.commentSauber {
                    Text("Gefahrenbeurteilung").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                    GlossarText(text: c, groesse: 14)
                }
                if let c = bulletin.snowpackStructure?.commentSauber {
                    Text("Schneedecke").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                    GlossarText(text: c, groesse: 14)
                }
                ForEach(Array((bulletin.tendency ?? []).enumerated()), id: \.offset) { _, t in
                    if let c = Lawine.sauber(t.highlights ?? t.comment) {
                        Text("Tendenz").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                        GlossarText(text: c, groesse: 14)
                    }
                }
            }
            Button(offen ? "Text ausblenden" : "Was heute zu beachten ist") {
                withAnimation(.easeInOut(duration: 0.2)) { offen.toggle() }
            }
            .font(.system(size: 14, weight: .semibold))
            .tint(Theme.accent)
        }
    }
}

// MARK: - Stündliches Bergwetter

struct StundenWert: Identifiable {
    let id: Int
    let zeit: String
    let temperatur: Double?
    let wind: Double?
    let neuschnee: Double?
    let wolken: Double?
}

enum StundenWetter {
    /// Nächste 24 Stunden ab jetzt, alle 2 Stunden
    static func werte(_ w: Wetter) -> [StundenWert] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Vienna")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let jetzt = Date().addingTimeInterval(-3600)
        var out: [StundenWert] = []
        for (i, t) in w.hourly.time.enumerated() {
            guard let d = f.date(from: t), d >= jetzt, out.count < 13 else { continue }
            if out.isEmpty || i % 2 == 0 {
                out.append(StundenWert(id: i, zeit: String(t.suffix(5)), temperatur: w.hourly.temperature_2m[i], wind: w.hourly.wind_speed_10m[i],
                                       neuschnee: w.hourly.snowfall[i], wolken: w.hourly.cloud_cover[i]))
            }
        }
        return out
    }

    static func wolkenSymbol(_ c: Double?, schnee: Double?) -> String {
        if let s = schnee, s >= 0.2 { return "cloud.snow" }
        guard let c = c else { return "questionmark" }
        if c < 20 { return "sun.max" }
        if c < 60 { return "cloud.sun" }
        return "cloud"
    }
}

struct StundenLeiste: View {
    let werte: [StundenWert]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(werte) { w in
                    VStack(spacing: 5) {
                        Text(w.zeit).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textMuted)
                        Image(systemName: StundenWetter.wolkenSymbol(w.wolken, schnee: w.neuschnee))
                            .symbolRenderingMode(.multicolor).font(.system(size: 18)).frame(height: 22)
                        Text(w.temperatur.map { "\(Int($0.rounded()))°" } ?? "–").font(.system(size: 14, weight: .semibold).monospacedDigit())
                        Text(w.wind.map { "\(Int($0.rounded()))" } ?? "–").font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.textMuted)
                        if let s = w.neuschnee, s >= 0.1 {
                            Text(String(format: "%.1f", s).replacingOccurrences(of: ".", with: ",")).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.accent)
                        }
                    }
                    .frame(minWidth: 40)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Lawinenzeichen

/// Warnschild für typisches Lawinengelände: Dreieck mit Hang und Schneebrocken.
/// Rot umrandet, wenn der Track selbst steil ist, gelb, wenn nur das Gelände darüber steil ist.
struct LawinenZeichen: View {
    var gelb = false
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: w / 2, y: 1))
                    p.addLine(to: CGPoint(x: w - 1, y: h - 1))
                    p.addLine(to: CGPoint(x: 1, y: h - 1))
                    p.closeSubpath()
                }
                .fill(Color(hex: 0xFFD60A))
                Path { p in
                    p.move(to: CGPoint(x: w / 2, y: 1))
                    p.addLine(to: CGPoint(x: w - 1, y: h - 1))
                    p.addLine(to: CGPoint(x: 1, y: h - 1))
                    p.closeSubpath()
                }
                .stroke(gelb ? Color.black : Theme.danger, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                // Hang
                Path { p in
                    p.move(to: CGPoint(x: w * 0.22, y: h * 0.86))
                    p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.42))
                    p.addLine(to: CGPoint(x: w * 0.78, y: h * 0.86))
                    p.closeSubpath()
                }
                .fill(Color.black)
                // Schneebrocken
                Circle().fill(.white).frame(width: w * 0.12).position(x: w * 0.40, y: h * 0.70)
                Circle().fill(.white).frame(width: w * 0.10).position(x: w * 0.50, y: h * 0.78)
                Circle().fill(.white).frame(width: w * 0.08).position(x: w * 0.58, y: h * 0.66)
            }
            .shadow(color: .black.opacity(0.5), radius: 2)
        }
        .accessibilityLabel("Lawinengelände")
    }
}

// MARK: - Abgegangene Lawine (LAWIS)

struct EreignisDetail: View {
    let ereignis: LawinenEreignis
    private var d: LawinenEreignis.Daten { ereignis.publicData }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    LawinenZeichen(gelb: !ereignis.dieseSaison).frame(width: 34, height: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(d.location ?? "Lawine").font(.system(size: 22, weight: .bold))
                        Text([ereignis.datum.map { Datum.tag($0) }, d.avalancheRegion.map { Regionen.name($0) }].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                    }
                }
                Flaeche {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                        zeile("Art", "\(ereignis.artText), \(ereignis.groesseText)")
                        if let e = d.startZoneElevation { zeile("Anriss", "\(Int(e)) m\(d.startZoneAspect.map { ", \(Geo.deutschAusEAWS($0))" } ?? "")\(d.startZoneIncline.map { ", \(Int($0))°" } ?? "")") }
                        if let l = d.avalancheLength { zeile("Länge", "\(Int(l)) m") }
                        if let p = d.relevantAvalancheProblem { zeile("Problem", Lawine.problemName(p)) }
                        if let g = d.dangerRating { zeile("Gefahrenstufe", Lawine.stufenName(Lawine.stufe(g))) }
                        if let b = ereignis.beteiligteText { zeile("Beteiligte", b) }
                    }
                }
                if let t = d.incidentDescription?["de"] ?? d.incidentDescription?.values.first, !t.isEmpty {
                    Flaeche {
                        VStack(alignment: .leading, spacing: 6) {
                            Ueberschrift("Beschreibung")
                            Text(t).font(.system(size: 15))
                        }
                    }
                }
                Text("Quelle: LAWIS, Lawinenwarndienste Österreich, über avalanche.report.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
            .padding(20)
            .foregroundStyle(Theme.text)
        }
        .background(Theme.bg)
    }

    private func zeile(_ a: String, _ b: String) -> some View {
        GridRow {
            Text(a).font(.system(size: 14)).foregroundStyle(Theme.textMuted)
            Text(b).font(.system(size: 15, weight: .semibold))
        }
    }
}

// MARK: - Einstellung Skitourenguru (GitHub-Schlüssel für geheime Gists)

struct SkitourenguruEinstellung: View {
    @State private var eingabe = ""
    @State private var vorhanden = GistDienst.hatSchluessel
    @State private var meldung: String? = nil
    @State private var arbeitet = false
    @State private var anleitung: URL? = nil

    var body: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 12) {
                Ueberschrift("Skitourenguru")
                Text("Mit einem GitHub-Schlüssel legt Firn jeden Track als geheimen Gist ab und öffnet ihn mit einem Tipp in Skitourenguru. Geheim heißt: nicht gelistet, aber jeder mit der Adresse kann den Track sehen.")
                    .font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                if vorhanden {
                    Label("Schlüssel ist im Schlüsselbund gespeichert", systemImage: "key.fill").font(.system(size: 14, weight: .semibold))
                    HStack {
                        Button("Prüfen") { pruefen() }.buttonStyle(SekundaerKnopf())
                        Button("Entfernen", role: .destructive) {
                            GistDienst.loeschenSchluessel(); vorhanden = false; meldung = "Schlüssel entfernt."
                        }
                        .buttonStyle(SekundaerKnopf())
                    }
                    if GistDienst.anzahl > 0 {
                        Button(role: .destructive) {
                            arbeitet = true
                            Task {
                                let n = await GistDienst.alleLoeschen()
                                meldung = "\(n) Gists auf GitHub gelöscht."
                                arbeitet = false
                            }
                        } label: { Label("Alle \(GistDienst.anzahl) Firn-Gists löschen", systemImage: "trash") }
                        .buttonStyle(SekundaerKnopf())
                    }
                } else {
                    SecureField("GitHub-Schlüssel (Recht „gist“)", text: $eingabe)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Theme.surfaceDim, in: RoundedRectangle(cornerRadius: Theme.radiusS))
                    Button("Speichern und prüfen") {
                        GistDienst.speichern(eingabe)
                        eingabe = ""
                        vorhanden = GistDienst.hatSchluessel
                        pruefen()
                    }
                    .buttonStyle(PrimaerKnopf())
                    .disabled(eingabe.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button {
                        anleitung = URL(string: "https://github.com/settings/tokens/new?scopes=gist&description=Firn%20Skitourenguru")
                    } label: { Label("Schlüssel auf GitHub erstellen", systemImage: "safari") }
                    .font(.system(size: 14, weight: .semibold))
                    .tint(Theme.accent)
                    Text("Auf GitHub nur das Häkchen „gist“ setzen, Ablaufdatum wählen, „Generate token“ tippen und den Schlüssel hier einfügen.")
                        .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                }
                if arbeitet { ProgressView() }
                if let m = meldung { Text(m).font(.system(size: 13)).foregroundStyle(Theme.textMuted) }
            }
        }
        .sheet(item: $anleitung) { u in SafariAnsicht(url: u).ignoresSafeArea() }
    }

    private func pruefen() {
        arbeitet = true
        Task {
            do { try await GistDienst.pruefen(); meldung = "Schlüssel funktioniert." } catch { meldung = error.localizedDescription }
            arbeitet = false
        }
    }
}
