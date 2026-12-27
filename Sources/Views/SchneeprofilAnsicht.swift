import SwiftUI

extension Theme {
    static func stabilitaet(_ s: Stabilitaet) -> Color {
        switch s {
        case .gut: return success
        case .mittel: return Color(hex: 0xFFD60A)
        case .schwach: return Color(hex: 0xFF9F0A)
        case .sehrSchwach: return danger
        case .ohneTest: return textMuted
        }
    }

    /// Schichtfarbe nach Kornform. Mögliche Schwachschichten (kantig, Schwimmschnee, Reif) in warmen Tönen.
    static func korn(_ k: String) -> Color {
        if k.hasPrefix("MFcr") { return Color(hex: 0x9C8CFF) }
        switch String(k.prefix(2)) {
        case "PP": return Color(hex: 0xE8F4FF)
        case "DF": return Color(hex: 0xB9DCF5)
        case "RG": return Color(hex: 0x7FB2DA)
        case "FC": return Color(hex: 0xF2B880)
        case "DH": return Color(hex: 0xE58F65)
        case "SH": return Color(hex: 0xF27FA5)
        case "MF": return Color(hex: 0xC3BCF2)
        case "IF": return Color(hex: 0x6E8BFF)
        default: return Color(hex: 0x9AA0A8)
        }
    }
}

/// Ein Schneeprofil zum Lesen: Schichten als Bild, jede Schicht erklärt, Tests in Worten.
struct SchneeprofilAnsicht: View {
    let eintrag: ProfilEintrag
    @State private var profil: Schneeprofil? = nil
    @State private var gespeichert = false
    @State private var fertig = false
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                kopf
                if let p = profil {
                    if gespeichert {
                        Text("Ohne Netz, gespeicherte Fassung.").font(.system(size: 13)).foregroundStyle(Theme.warning)
                    }
                    ProfilInhalt(profil: p)
                } else if fertig {
                    Flaeche { Text("Das Profil lässt sich gerade nicht laden.").foregroundStyle(Theme.textMuted) }
                } else {
                    ProgressView().tint(Theme.textMuted).frame(maxWidth: .infinity, minHeight: 160)
                }
                Text("Quelle: Lawinenwarndienste über avalanche.report. \(Lesehilfe.quelle)")
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
            .padding(20)
            .foregroundStyle(Theme.text)
        }
        .background(Theme.bg)
        .navigationTitle("Schneeprofil")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fertig") { schliessen() } } }
        .task(id: eintrag.id) {
            if let r = await ProfilDienst.laden(eintrag.id) { profil = r.profil; gespeichert = !r.neu }
            fertig = true
        }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(eintrag.location ?? "Schneeprofil").font(.system(size: 24, weight: .bold))
            if let d = eintrag.datum {
                Text("\(Datum.tag(d)), \(ProfilEintrag.alterText(eintrag.alter()))")
                    .font(.system(size: 14)).foregroundStyle(eintrag.alter() > 7 ? Theme.warning : Theme.textMuted)
            }
            HStack {
                Kennzahl(wert: eintrag.elevation.map { Geo.hoehenText(Int($0)) } ?? "–", titel: "Höhe")
                Kennzahl(wert: eintrag.aspect.map { Geo.deutschAusEAWS($0) } ?? "–", titel: "Richtung")
                Kennzahl(wert: eintrag.slopeAngleDeg.map { "\(Int($0))°" } ?? "–", titel: "Neigung")
            }
            AmpelKapsel(text: "Stabilität: \(eintrag.stabilitaet.text)", farbe: Theme.stabilitaet(eintrag.stabilitaet))
            Text("Gilt nur für diese Messstelle. Ein paar Meter weiter kann es anders aussehen.")
                .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
        }
    }
}

/// Alle Profile der letzten drei Wochen im Gebiet, neueste zuerst.
struct ProfilListe: View {
    @ObservedObject private var dienst = ProfilDienst.shared
    @State private var offen: ProfilEintrag? = nil

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if dienst.profile.isEmpty {
                    Flaeche { Text("Keine Schneeprofile aus den letzten drei Wochen geladen.").foregroundStyle(Theme.textMuted) }
                }
                ForEach(dienst.profile) { p in
                    Button { offen = p } label: { ProfilZeile(eintrag: p) }.buttonStyle(.plain)
                }
                Text("Farbe nach Stabilität an der Messstelle. Quelle: Lawinenwarndienste über avalanche.report.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
            .padding(16)
            .foregroundStyle(Theme.text)
        }
        .background(Theme.bg)
        .navigationTitle("Schneeprofile")
        .sheet(item: $offen) { p in NavigationStack { SchneeprofilAnsicht(eintrag: p) } }
        .task { await dienst.aktualisieren() }
    }
}

struct ProfilZeile: View {
    let eintrag: ProfilEintrag
    var body: some View {
        Flaeche {
            HStack(spacing: 12) {
                Circle().fill(Theme.stabilitaet(eintrag.stabilitaet)).frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(eintrag.location ?? "Schneeprofil").font(.system(size: 15, weight: .semibold)).lineLimit(2)
                    Text(unten).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Theme.textMuted)
            }
        }
    }

    private var unten: String {
        [ProfilEintrag.alterText(eintrag.alter()), eintrag.elevation.map { Geo.hoehenText(Int($0)) },
         eintrag.aspect.map { Geo.deutschAusEAWS($0) }, eintrag.stabilitaet.text.lowercased()]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

struct ProfilInhalt: View {
    let profil: Schneeprofil
    @State var auswahl = 0
    @State private var hilfe: HilfeThema? = nil
    @State private var laeuft: Int? = nil
    @State private var schlag = 0
    @State private var gebrochen: Int? = nil
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !profil.schichten.isEmpty {
                Text("\(Int(profil.tiefe)) cm Schnee, \(profil.schichten.count) Schichten. Balken nach rechts: je länger, desto härter.")
                    .font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                SchichtBild(profil: profil, auswahl: $auswahl, bruchTiefe: bruchTiefe)
                    .frame(height: 300)
                if let i = laeuft, let t = profil.tests.first(where: { $0.id == i }) {
                    Text("\(Lesehilfe.testName(t.art)): Schlag \(schlag)").font(.system(size: 14, weight: .semibold).monospacedDigit())
                }
                schichtKarte
            }
            if !profil.tests.isEmpty { testKarte }
            if let b = profil.bemerkung {
                Flaeche {
                    VStack(alignment: .leading, spacing: 6) {
                        Ueberschrift("Bemerkung")
                        Text(b).font(.system(size: 15))
                    }
                }
            }
        }
        .sheet(item: $hilfe) { h in LesehilfeListe(thema: h).presentationDetents([.medium, .large]) }
    }

    private var bruchTiefe: Double? { gebrochen.flatMap { i in profil.tests.first { $0.id == i }?.tiefe } }

    private var schichtKarte: some View {
        let s = profil.schichten[min(auswahl, profil.schichten.count - 1)]
        return Flaeche {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Ueberschrift("Schicht \(auswahl + 1) von \(profil.schichten.count)")
                    Spacer()
                    knopf("chevron.up", "Schicht darüber", auswahl > 0) { auswahl -= 1 }
                    knopf("chevron.down", "Schicht darunter", auswahl < profil.schichten.count - 1) { auswahl += 1 }
                }
                Text("\(zahl(s.oben)) bis \(zahl(s.unten)) cm unter der Oberfläche, \(zahl(s.dicke)) cm dick")
                    .font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                zeile("Kornform", Lesehilfe.korn(s.korn)?.name ?? (s.korn.isEmpty ? "keine Angabe" : s.korn), .korn(Lesehilfe.korn(s.korn)?.kuerzel ?? ""))
                zeile("Handhärte", Lesehilfe.bereich(s.haerte, Lesehilfe.haerten) ?? "keine Angabe", .haerte(s.haerte))
                if let g = s.groesse { zeile("Korngröße", "\(zahl(g)) mm, \(Lesehilfe.groesse(g))", nil) }
                zeile("Feuchte", Lesehilfe.bereich(s.feuchte, Lesehilfe.feuchten) ?? "keine Angabe", .feuchte(s.feuchte))
                if let t = temperatur(s) { zeile("Temperatur", "\(zahl(t.grad)) °C in \(zahl(t.tiefe)) cm Tiefe", nil) }
                ForEach(profil.brueche(in: s)) { t in
                    Label("\(t.ergebnis): Bruch am oberen Rand oder in dieser Schicht", systemImage: "bolt.horizontal")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.danger)
                }
            }
        }
    }

    private var testKarte: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 14) {
                Ueberschrift("Tests")
                ForEach(profil.tests) { t in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Lesehilfe.testName(t.art)).font(.system(size: 15, weight: .semibold))
                            Text([t.ergebnis, t.tiefe.map { "in \(zahl($0)) cm Tiefe" }].compactMap { $0 }.joined(separator: " "))
                                .font(.system(size: 13, weight: .medium).monospaced()).foregroundStyle(Theme.accent)
                            Text(Lesehilfe.test(t)).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                            if let b = t.bemerkung { Text("„\(b)“").font(.system(size: 13)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true) }
                        }
                        Spacer(minLength: 0)
                        if t.tiefe != nil && !Lesehilfe.keinBruch(t.ergebnis) {
                            Button { nachspielen(t) } label: {
                                Image(systemName: laeuft == t.id ? "hourglass" : "play.fill")
                                    .frame(width: 40, height: 40)
                                    .background(Theme.accent, in: Circle()).foregroundStyle(Theme.onAccent)
                            }
                            .disabled(laeuft != nil)
                            .accessibilityLabel("Test im Bild zeigen")
                        }
                    }
                }
                Text("Der Ablauf im Bild ist schematisch.").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
        }
    }

    /// Zählt die Schläge hoch und zeigt dann den Bruch im Bild.
    private func nachspielen(_ t: StabilitaetsTest) {
        let ziffern = t.ergebnis.reversed().prefix { $0.isNumber }.reversed()
        let n = t.art == "RB" ? 0 : min(30, Int(String(ziffern)) ?? 0)
        gebrochen = nil
        if let d = t.tiefe, let i = profil.schichten.firstIndex(where: { d >= $0.oben - 0.01 && d < $0.unten - 0.01 }) { auswahl = i }
        guard n > 0, !ruhig else { withAnimation(ruhig ? nil : .easeOut(duration: 0.4)) { gebrochen = t.id }; return }
        laeuft = t.id
        schlag = 0
        Task { @MainActor in
            for s in 1...n {
                schlag = s
                try? await Task.sleep(nanoseconds: 130_000_000)
            }
            laeuft = nil
            withAnimation(.easeOut(duration: 0.4)) { gebrochen = t.id }
        }
    }

    private func temperatur(_ s: SchneeSchicht) -> SchneeTemperatur? {
        profil.temperaturen.first { $0.tiefe >= s.oben && $0.tiefe < s.unten }
    }

    private func zahl(_ d: Double) -> String {
        d == d.rounded() ? "\(Int(d))" : String(format: "%g", (d * 100).rounded() / 100).replacingOccurrences(of: ".", with: ",")
    }

    private func knopf(_ symbol: String, _ name: String, _ an: Bool, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Image(systemName: symbol).font(.system(size: 14, weight: .bold))
                .frame(width: 44, height: 36).background(Theme.surfaceDim, in: Capsule())
        }
        .disabled(!an).opacity(an ? 1 : 0.35).accessibilityLabel(name)
    }

    @ViewBuilder private func zeile(_ titel: String, _ wert: String, _ thema: HilfeThema?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(titel).font(.system(size: 14)).foregroundStyle(Theme.textMuted).frame(width: 96, alignment: .leading)
            Text(wert).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let t = thema {
                Button { hilfe = t } label: { Image(systemName: "info.circle").foregroundStyle(Theme.accent).frame(width: 32, height: 28).contentShape(Rectangle()) }
                    .accessibilityLabel("\(titel) erklärt")
            }
        }
    }
}

/// Schichten von oben nach unten. Höhe = Dicke, Länge = Handhärte, Farbe = Kornform.
struct SchichtBild: View {
    let profil: Schneeprofil
    @Binding var auswahl: Int
    var bruchTiefe: Double? = nil

    var body: some View {
        GeometryReader { geo in
            let lagen = Self.lagen(profil.schichten, hoehe: geo.size.height)
            let links: CGFloat = 44
            let breite = geo.size.width - links
            ZStack(alignment: .topLeading) {
                ForEach(Array(profil.schichten.enumerated()), id: \.offset) { i, s in
                    let anteil = CGFloat((Lesehilfe.haerteWert(s.haerte) ?? 1) / 6)
                    let ueberBruch = bruchTiefe.map { s.oben < $0 - 0.01 } ?? false
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Theme.korn(s.korn))
                        .overlay {
                            if i == auswahl { RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Theme.accent, lineWidth: 3) }
                        }
                        .frame(width: max(36, breite * anteil), height: max(2, lagen[i + 1] - lagen[i] - 1.5))
                        .offset(x: links + (ueberBruch ? 16 : 0), y: lagen[i])
                    if i == 0 || lagen[i] - lagen[i - 1] >= 13 {
                        Text("\(Int(s.oben))").font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(Theme.textMuted)
                            .frame(width: links - 8, alignment: .trailing)
                            .offset(y: min(lagen[i], geo.size.height - 13))
                    }
                }
                ForEach(profil.tests.filter { $0.tiefe != nil && !Lesehilfe.keinBruch($0.ergebnis) }) { t in
                    let y = Self.position(t.tiefe ?? 0, profil.schichten, lagen)
                    let aktiv = bruchTiefe == t.tiefe
                    Rectangle().fill(Theme.danger).frame(width: breite, height: aktiv ? 4 : 1.5).offset(x: links, y: y - 1)
                }
                Color.clear.contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { g in
                        if let i = (0..<profil.schichten.count).last(where: { lagen[$0] <= g.location.y }) { auswahl = i }
                    })
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Schneeprofil mit \(profil.schichten.count) Schichten. Mit den Pfeilen darunter von Schicht zu Schicht.")
    }

    /// Obere Kanten der Schichten in Punkten. Dünne Schichten bekommen mindestens 12 Punkte, damit sie sichtbar und antippbar sind.
    static func lagen(_ s: [SchneeSchicht], hoehe: CGFloat) -> [CGFloat] {
        guard !s.isEmpty else { return [0, hoehe] }
        let mindest = min(12, hoehe / CGFloat(s.count))
        let summe = CGFloat(s.map(\.dicke).reduce(0, +))
        let frei = max(0, hoehe - mindest * CGFloat(s.count))
        var out: [CGFloat] = [0]
        for x in s { out.append(out.last! + mindest + (summe > 0 ? frei * CGFloat(x.dicke) / summe : 0)) }
        return out
    }

    static func position(_ tiefe: Double, _ s: [SchneeSchicht], _ lagen: [CGFloat]) -> CGFloat {
        for (i, x) in s.enumerated() where tiefe < x.unten {
            let t = x.dicke > 0 ? max(0, (tiefe - x.oben) / x.dicke) : 0
            return lagen[i] + CGFloat(t) * (lagen[i + 1] - lagen[i])
        }
        return lagen.last ?? 0
    }
}

enum HilfeThema: Identifiable {
    case korn(String), haerte(String), feuchte(String)
    var id: String { titel }
    var titel: String {
        switch self {
        case .korn: return "Kornform"
        case .haerte: return "Handhärte"
        case .feuchte: return "Feuchte"
        }
    }
    var eintraege: [Lesehilfe.Eintrag] {
        switch self {
        case .korn: return Lesehilfe.kornformen
        case .haerte: return Lesehilfe.haerten
        case .feuchte: return Lesehilfe.feuchten
        }
    }
    /// Kürzel der gewählten Schicht, bei "4F-1F" beide
    var aktiv: Set<String> {
        switch self {
        case .korn(let k), .haerte(let k), .feuchte(let k): return Set(k.split(separator: "-").map(String.init))
        }
    }
}

struct LesehilfeListe: View {
    let thema: HilfeThema
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(thema.titel).font(.system(size: 22, weight: .bold)).padding(.top, 8)
                ForEach(thema.eintraege) { e in
                    let hier = thema.aktiv.contains(e.kuerzel)
                    HStack(alignment: .top, spacing: 12) {
                        Text(e.kuerzel).font(.system(size: 13, weight: .bold).monospaced()).frame(width: 44, alignment: .leading)
                            .foregroundStyle(hier ? Theme.accent : Theme.textMuted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hier ? "\(e.name) (diese Schicht)" : e.name).font(.system(size: 15, weight: .semibold))
                            Text(e.text).font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(hier ? Theme.accent.opacity(0.14) : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusS, style: .continuous))
                }
            }
            .padding(20)
            .foregroundStyle(Theme.text)
        }
        .background(Theme.bg)
    }
}
