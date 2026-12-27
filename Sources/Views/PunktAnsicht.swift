import SwiftUI
import CoreLocation

/// Ein angetippter Hang (oder der Punkt im Zielrahmen).
struct GewaehlterPunkt: Identifiable, Equatable {
    let id = UUID()
    let lat: Double
    let lon: Double
    static func == (a: GewaehlterPunkt, b: GewaehlterPunkt) -> Bool { a.id == b.id }
}

/// Lagebericht am Punkt: was der regionale Bericht für genau diese Höhe und Hangrichtung sagt.
struct PunktAnsicht: View {
    let punkt: GewaehlterPunkt
    @EnvironmentObject var lawine: LawinenDienst
    @ObservedObject private var profile = ProfilDienst.shared
    @State private var hoehe: Double? = nil
    @State private var neigung: Double? = nil
    @State private var exposition: Double? = nil
    @State private var darueber: Gelaende.HangDarueber? = nil
    @State private var darueberFertig = false
    @State private var wetter: Wetter? = nil
    @State private var fertig = false
    @State private var profilOffen: ProfilEintrag? = nil

    private var region: String? { Regionen.region(bei: CLLocationCoordinate2D(latitude: punkt.lat, longitude: punkt.lon))?.id }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let h = hoehe, let n = neigung, let e = exposition {
                    let b = lawine.bulletin(fuer: region)
                    let u = Punktbericht.bewerte(neigung: n, hoehe: h, exposition: e, bulletin: b)
                    kopf(u, n, h, e)
                    if !u.probleme.isEmpty { probleme(u, e) }
                    darueberKarte
                    if let w = wetter { WetterAmHang(wetter: w, neigung: n, exposition: e, lat: punkt.lat, lon: punkt.lon) }
                    profileKarte
                    Text(Punktbericht.hinweis)
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.warning)
                    if let b = b {
                        NavigationLink { BulletinDetail(bulletin: b) } label: { Text("Ganzen Bericht lesen") }
                            .buttonStyle(PrimaerKnopf())
                    }
                } else if fertig {
                    Flaeche { Text("Für diesen Punkt gibt es ohne Netz keine Geländedaten.").foregroundStyle(Theme.textMuted) }
                } else {
                    HStack(spacing: 10) { ProgressView().tint(Theme.textMuted); Text("Hang wird gemessen …").foregroundStyle(Theme.textMuted) }
                        .frame(maxWidth: .infinity, minHeight: 120)
                }
            }
            .padding(20)
            .foregroundStyle(Theme.text)
        }
        .background(Theme.bg)
        .navigationTitle("Lage an diesem Hang")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $profilOffen) { p in
            NavigationStack { SchneeprofilAnsicht(eintrag: p) }
        }
        .task(id: punkt.id) { await messen() }
    }

    private func messen() async {
        let g = Gelaende.shared
        async let h = g.hoehe(lat: punkt.lat, lon: punkt.lon)
        async let n = g.neigung(lat: punkt.lat, lon: punkt.lon)
        let (hh, nn) = await (h, n)
        hoehe = hh; neigung = nn?.grad; exposition = nn?.exposition
        fertig = true
        guard let hoeheM = hh else { return }
        darueber = await g.hangDarueber(lat: punkt.lat, lon: punkt.lon)
        darueberFertig = true
        wetter = try? await WetterDienst.laden(lat: punkt.lat, lon: punkt.lon, hoehe: hoeheM)
        await profile.aktualisieren()
    }

    private func kopf(_ u: PunktUrteil, _ n: Double, _ h: Double, _ e: Double) -> some View {
        let farbe: Color = u.lage == .unguenstig ? Theme.danger : (u.lage == .ohneBericht ? Theme.textMuted : Theme.text)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                StufenSymbol(stufe: u.stufe, groesse: 26)
                Text(Lawine.stufenName(u.stufe)).font(.system(size: 15, weight: .semibold))
                Spacer()
                if let t = lawine.fuerTag, u.lage != .ohneBericht { Ueberschrift(Datum.tag(t)) }
            }
            Text(u.titel).font(.system(size: 30, weight: .bold)).foregroundStyle(farbe)
            Text(u.satz).font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Kennzahl(wert: "\(Int(n.rounded()))°", titel: "Neigung")
                Kennzahl(wert: Geo.hoehenText(Int(h.rounded())), titel: "Höhe")
                Kennzahl(wert: n < Punktbericht.flach ? "flach" : Geo.sektor(e), titel: "Richtung")
            }
            if u.stufe > 0 {
                AmpelKapsel(text: "\(u.ampel.text): \(Int(u.richtwert))°", farbe: Theme.ampel(u.ampel))
                Text("Richtwert der Hangneigung bei dieser Stufe nach der elementaren Reduktionsmethode.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
        }
    }

    private func probleme(_ u: PunktUrteil, _ e: Double) -> some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 14) {
                Ueberschrift("Probleme im Bericht")
                ForEach(u.probleme) { p in
                    VStack(alignment: .leading, spacing: 8) {
                        ProblemZeile(problem: p.problem, betrifftMich: p.trifftZu)
                        HStack(spacing: 14) {
                            passt("Höhe", p.hoehePasst)
                            passt("Hangrichtung \(Geo.sektor(e))", p.richtungPasst)
                        }
                    }
                }
            }
        }
    }

    private func passt(_ t: String, _ ja: Bool) -> some View {
        Label(ja ? "\(t) passt" : "\(t) passt nicht", systemImage: ja ? "checkmark" : "xmark")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(ja ? Theme.warning : Theme.textMuted)
    }

    private var darueberKarte: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 6) {
                Ueberschrift("Über dir")
                if let d = darueber {
                    Text("Darüber wird es bis \(Int(d.grad.rounded()))° steil, ab etwa \(Int(d.abstand)) m Entfernung.")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Bricht der Hang dort, kann die Lawine bis hierher laufen, auch wenn es hier flach ist.")
                        .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                } else if darueberFertig {
                    Text("Im Umkreis von 400 m liegt direkt darüber kein Hang ab 30°.").font(.system(size: 15))
                    Text("Große Lawinen können von weiter oben kommen.").font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                } else {
                    Text("Wird gemessen …").font(.system(size: 15)).foregroundStyle(Theme.textMuted)
                }
            }
        }
    }

    @ViewBuilder private var profileKarte: some View {
        let nah = profile.inDerNaehe(lat: punkt.lat, lon: punkt.lon)
        if !nah.isEmpty {
            Flaeche {
                VStack(alignment: .leading, spacing: 12) {
                    Ueberschrift("Schneeprofile in der Nähe")
                    ForEach(nah, id: \.eintrag.id) { p in
                        Button { profilOffen = p.eintrag } label: {
                            HStack(spacing: 10) {
                                Circle().fill(Theme.stabilitaet(p.eintrag.stabilitaet)).frame(width: 12, height: 12)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.eintrag.location ?? "Schneeprofil").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                                    Text("\(ProfilEintrag.alterText(p.eintrag.alter())), \(Geo.meterText(p.abstand)) entfernt, \(p.eintrag.stabilitaet.text.lowercased())")
                                        .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").foregroundStyle(Theme.textMuted)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// Wind, Neuschnee und Sonne, bezogen auf die Hangrichtung.
struct WetterAmHang: View {
    let wetter: Wetter
    let neigung: Double
    let exposition: Double
    let lat: Double
    let lon: Double

    var body: some View {
        let j = WetterDienst.jetzt(wetter)
        Flaeche {
            VStack(alignment: .leading, spacing: 12) {
                Ueberschrift("Wetter an diesem Hang")
                zeile("wind", windText)
                zeile("snowflake", j.neuschnee24h >= 0.5 ? "Neuschnee in 24 Stunden: \(Int(j.neuschnee24h.rounded())) cm" : "Kein Neuschnee in den letzten 24 Stunden")
                zeile("sun.max", sonnenText)
                Text("Wettermodell Open-Meteo, keine Messung am Hang. Der Schatten der Berge ringsum ist nicht eingerechnet.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
        }
    }

    private func zeile(_ symbol: String, _ t: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: 22)
            Text(t).font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var windText: String {
        guard let w = Punktbericht.hauptwind(WetterDienst.wind24h(wetter)) else { return "Wenig Wind in den letzten 24 Stunden" }
        let aus = "Wind zuletzt aus \(Geo.sektor(w.richtung))"
        if neigung < Punktbericht.flach { return aus }
        switch Punktbericht.windLage(exposition: exposition, windAus: w.richtung) {
        case .lee: return "\(aus). Der Hang liegt im Lee, hier sammelt sich eher Triebschnee."
        case .luv: return "\(aus). Der Hang liegt im Luv, hier wird eher abgeweht."
        case .quer: return "\(aus), quer zum Hang. Triebschnee sammelt sich in Rinnen und Mulden."
        }
    }

    private var sonnenText: String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Europe/Vienna")
        f.dateFormat = "HH:mm"
        guard let s = Punktbericht.sonnenZeit(tag: Date(), lat: lat, lon: lon, neigung: neigung, exposition: exposition) else {
            return "Heute keine direkte Sonne auf diesem Hang"
        }
        return "Sonne heute von \(f.string(from: s.von)) bis \(f.string(from: s.bis)) Uhr"
    }
}
