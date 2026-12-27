import SwiftUI

struct LawinenAnsicht: View {
    @EnvironmentObject var lawine: LawinenDienst

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                kopf
                if lawine.kaernten.isEmpty {
                    Flaeche {
                        Text(lawine.laedt ? "Bericht wird geladen …" : (lawine.fehler ?? "Kein Bericht vorhanden."))
                            .foregroundStyle(Theme.textMuted)
                    }
                }
                ForEach(lawine.kaernten) { b in
                    NavigationLink(value: b.bulletinID) {
                        BulletinZeile(bulletin: b)
                    }
                    .buttonStyle(.plain)
                }
                if !lawine.nachbarn.isEmpty {
                    Ueberschrift("Nachbarregionen").padding(.top, 8)
                    ForEach(lawine.nachbarn) { b in
                        NavigationLink(value: b.bulletinID) {
                            BulletinZeile(bulletin: b)
                        }
                        .buttonStyle(.plain)
                    }
                }
                NavigationLink {
                    ProfilListe()
                } label: {
                    Flaeche {
                        HStack(spacing: 12) {
                            Image(systemName: "chart.bar.doc.horizontal").foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Schneeprofile").font(.system(size: 15, weight: .semibold))
                                Text("Wie die Schneedecke aufgebaut ist, Schicht für Schicht erklärt.")
                                    .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.textMuted)
                        }
                    }
                }
                .buttonStyle(.plain)
                if let w = Lawinenwissen.app {
                    NavigationLink {
                        LawinenwissenAnsicht(wissen: w)
                    } label: {
                        Flaeche {
                            HStack(spacing: 12) {
                                Image(systemName: "cross.case.fill").foregroundStyle(Theme.danger)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Notfall und Lawinenwissen").font(.system(size: 15, weight: .semibold))
                                    Text("Rettung Schritt für Schritt, Alarmzeichen, Lawinenprobleme. Geht ohne Netz.")
                                        .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Theme.textMuted)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                Gefahrenskala()
                NavigationLink {
                    GlossarListe()
                } label: {
                    Flaeche {
                        HStack {
                            Label("Begriffe erklärt", systemImage: "book")
                                .font(.system(size: 15, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.textMuted)
                        }
                    }
                }
                .buttonStyle(.plain)
                Text("Quelle: Lawinenwarndienste Kärnten und Nachbarn über avalanche.report (EAWS), Lizenz CC BY 4.0. Immer den vollständigen Bericht lesen.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
            }
            .padding(16)
            .foregroundStyle(Theme.text)
        }
        .background(Theme.bg)
        .navigationTitle("Lawinenbericht")
        .navigationDestination(for: String.self) { id in
            if let b = lawine.bulletins.first(where: { $0.bulletinID == id }) { BulletinDetail(bulletin: b) }
        }
        .refreshable { await lawine.aktualisieren(erzwingen: true) }
        .task { await lawine.aktualisieren() }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 6) {
            Ueberschrift("Kärnten")
            Text(lawine.fuerTag.map { Datum.tag($0) } ?? "Lawinenbericht")
                .font(.system(size: 28, weight: .bold))
            HStack(spacing: 6) {
                if let g = lawine.geladenAm { Text("Geladen \(Datum.uhrzeit(g))") }
                if lawine.istAlt { Text("· älter als 6 Stunden").foregroundStyle(Theme.warning) }
            }
            .font(.system(size: 13))
            .foregroundStyle(Theme.textMuted)
            if let f = lawine.fehler { Text(f).font(.system(size: 13)).foregroundStyle(Theme.warning) }
        }
    }
}

struct BulletinZeile: View {
    let bulletin: Bulletin
    /// Regionen aus dem App-Gebiet, mit Land davor, wenn es nicht Kärnten ist
    private var regionenText: String {
        let ids = Set(Regionen.alle.map(\.id))
        let r = bulletin.regions.filter { ids.contains($0.regionID) }
        guard let erste = r.first else { return "" }
        let land = Regionen.land(erste.regionID)
        let namen = r.map { Regionen.name($0.regionID) }.joined(separator: " · ")
        return land == "Kärnten" ? namen : "\(land): \(namen)"
    }
    var body: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    StufenZeile(stufe: bulletin.maxStufe)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.textMuted)
                }
                HoehenStufenSymbol(oben: bulletin.stufeOben, unten: bulletin.stufeUnten, grenze: bulletin.hoehengrenze)
                if !bulletin.echteProbleme.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(bulletin.echteProbleme) { p in
                            Label(Lawine.problemName(p.problemType), systemImage: Lawine.symbol(p.problemType))
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Theme.surfaceDim, in: Capsule())
                        }
                    }
                }
                if let h = bulletin.schlagzeile {
                    Text(h).font(.system(size: 14)).foregroundStyle(Theme.text.opacity(0.9)).lineLimit(3)
                }
                Text(regionenText)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(3)
            }
        }
    }
}

struct BulletinDetail: View {
    let bulletin: Bulletin
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Flaeche {
                    VStack(alignment: .leading, spacing: 14) {
                        Ueberschrift("Gefahrenstufe")
                        StufenZeile(stufe: bulletin.maxStufe)
                        HoehenStufenSymbol(oben: bulletin.stufeOben, unten: bulletin.stufeUnten, grenze: bulletin.hoehengrenze)
                        HStack {
                            Text("Richtwert der Hangneigung:")
                            Text(bulletin.stufeOben == bulletin.stufeUnten ? "ab \(Int(Lawine.referenzwinkel(bulletin.maxStufe)))°" :
                                 "oben ab \(Int(Lawine.referenzwinkel(bulletin.stufeOben)))°, unten ab \(Int(Lawine.referenzwinkel(bulletin.stufeUnten)))°")
                                .bold()
                        }
                        .font(.system(size: 14))
                    }
                }
                Text("Gepunktet unterstrichene Begriffe antippen oder länger draufhalten, dann kommt die Erklärung.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
                if !(bulletin.avalancheProblems ?? []).isEmpty {
                    Flaeche {
                        VStack(alignment: .leading, spacing: 14) {
                            Ueberschrift("Lawinenprobleme")
                            ForEach(bulletin.avalancheProblems ?? []) { p in
                                ProblemZeile(problem: p)
                                if let c = Lawine.sauber(p.comment) {
                                    GlossarText(text: c, groesse: 13, farbe: Theme.textMuted)
                                }
                            }
                        }
                    }
                }
                textBlock("Gefahrenbeurteilung", bulletin.avalancheActivity)
                textBlock("Schneedecke", bulletin.snowpackStructure)
                textBlock("Wetter", bulletin.weatherForecast)
                ForEach(Array((bulletin.tendency ?? []).enumerated()), id: \.offset) { _, t in
                    if let c = Lawine.sauber(t.highlights ?? t.comment) {
                        Flaeche {
                            VStack(alignment: .leading, spacing: 8) {
                                Ueberschrift("Tendenz")
                                GlossarText(text: c, groesse: 15)
                            }
                        }
                    }
                }
                Flaeche {
                    VStack(alignment: .leading, spacing: 6) {
                        Ueberschrift("Regionen")
                        ForEach(bulletin.regions, id: \.regionID) { r in
                            Text(Regionen.alle.contains { $0.id == r.regionID } ? Regionen.name(r.regionID) : (r.name ?? r.regionID))
                                .font(.system(size: 14))
                                .foregroundStyle(Regionen.alle.contains { $0.id == r.regionID } ? Theme.text : Theme.textMuted)
                        }
                    }
                }
                if let v = bulletin.veroeffentlicht {
                    Text("Veröffentlicht \(Datum.uhrzeit(v))\(bulletin.gueltigBis.map { ", gültig bis \(Datum.uhrzeit($0))" } ?? "")")
                        .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                }
            }
            .padding(16)
            .foregroundStyle(Theme.text)
        }
        .background(Theme.bg)
        .navigationTitle("Bericht")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func textBlock(_ titel: String, _ t: BulletinText?) -> some View {
        if let t = t, (t.highlightsSauber ?? t.commentSauber) != nil {
            Flaeche {
                VStack(alignment: .leading, spacing: 8) {
                    Ueberschrift(titel)
                    if let h = t.highlightsSauber { GlossarText(text: h, groesse: 16, gewicht: .semibold) }
                    if let c = t.commentSauber { GlossarText(text: c, groesse: 15, farbe: Theme.text.opacity(0.9)) }
                }
            }
        }
    }
}

/// Die fünfstufige Gefahrenskala mit dem Hinweis aus dem Vorbild: Stufe 3 sieht harmlos aus.
struct Gefahrenskala: View {
    var body: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 12) {
                Ueberschrift("Gefahrenskala")
                HStack(spacing: 6) {
                    ForEach(1...5, id: \.self) { s in
                        VStack(spacing: 6) {
                            StufenSymbol(stufe: s, groesse: 34)
                            Text(Lawine.stufenName(s)).font(.system(size: 10, weight: .semibold)).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                Text("Fast die Hälfte der Lawinentoten gibt es bei Stufe 3. Sie sieht oft harmlos aus.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textMuted)
            }
        }
    }
}
