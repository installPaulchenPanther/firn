import SwiftUI

struct TourFilter: Equatable {
    var suche = ""
    var schwierigkeiten: Set<Schwierigkeit> = []
    var minHm: Double = 0
    var maxHm: Double = 3000
    var gebirge: String? = nil
    var region: String? = nil
    var expositionen: Set<String> = []
    var nurGeprueft = false
    var nurFavoriten = false
    var risikoHeute: Ampel? = nil

    var aktiv: Int {
        var n = 0
        if !schwierigkeiten.isEmpty { n += 1 }
        if minHm > 0 || maxHm < 3000 { n += 1 }
        if gebirge != nil { n += 1 }
        if region != nil { n += 1 }
        if !expositionen.isEmpty { n += 1 }
        if nurGeprueft { n += 1 }
        if nurFavoriten { n += 1 }
        if risikoHeute != nil { n += 1 }
        return n
    }
}

enum Sortierung: String, CaseIterable, Identifiable {
    case name = "Name", hoehenmeter = "Höhenmeter", gipfel = "Gipfelhöhe", risiko = "Lawinenlage"
    var id: String { rawValue }
}

struct TourenListe: View {
    @EnvironmentObject var daten: DatenStore
    @EnvironmentObject var lawine: LawinenDienst
    @State private var filter = TourFilter()
    @State private var sortierung: Sortierung = .name
    @State private var filterOffen = false
    @State private var gpxOffen = false

    private var risiken: [String: TourRisiko] {
        var r: [String: TourRisiko] = [:]
        for t in daten.alle { r[t.id] = Risiko.tour(t.punkte, bulletin: lawine.bulletin(fuer: t)) }
        return r
    }

    var body: some View {
        let risiko = risiken
        let liste = gefiltert(risiko)
        Group {
            if daten.touren.isEmpty && daten.eigene.isEmpty {
                DatenFehlen()
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        HStack {
                            Ueberschrift("\(liste.count) von \(daten.alle.count) Touren")
                            Spacer()
                            Menu {
                                Picker("Sortierung", selection: $sortierung) {
                                    ForEach(Sortierung.allCases) { Text($0.rawValue).tag($0) }
                                }
                            } label: {
                                Label(sortierung.rawValue, systemImage: "arrow.up.arrow.down")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        .padding(.horizontal, 4)
                        ForEach(liste) { t in
                            NavigationLink(value: t) {
                                TourZeile(tour: t, risiko: risiko[t.id], favorit: daten.istFavorit(t))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 30)
                }
                .searchable(text: $filter.suche, placement: .navigationBarDrawer(displayMode: .always), prompt: "Gipfel, Tour, Gebirge, Talort")
            }
        }
        .background(Theme.bg)
        .navigationTitle("Skitouren")
        .navigationDestination(for: Tour.self) { TourDetail(tour: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { gpxOffen = true } label: {
                    if daten.importLaeuft { ProgressView() } else { Label("GPX prüfen", systemImage: "doc.badge.plus") }
                }
                .accessibilityLabel("Eigenen GPX-Track importieren und prüfen")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { filterOffen = true } label: {
                    Image(systemName: filter.aktiv > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .overlay(alignment: .topTrailing) {
                            if filter.aktiv > 0 {
                                Text("\(filter.aktiv)").font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Theme.onAccent)
                                    .frame(width: 14, height: 14).background(Theme.accent, in: Circle())
                                    .offset(x: 6, y: -6)
                            }
                        }
                }
            }
        }
        .sheet(isPresented: $filterOffen) {
            FilterAnsicht(filter: $filter, gebirge: daten.gebirge)
                .presentationDetents([.large])
        }
        .task { await lawine.aktualisieren() }
        .fileImporter(isPresented: $gpxOffen, allowedContentTypes: GPXTyp.typen) { r in
            if case .success(let url) = r {
                Task {
                    if let t = await daten.gpxImportieren(von: url) { neu = t }
                }
            }
        }
        .navigationDestination(item: $neu) { TourDetail(tour: $0) }
        .alert("GPX-Import", isPresented: Binding(get: { daten.fehler != nil && !daten.touren.isEmpty }, set: { if !$0 { daten.fehler = nil } })) {
            Button("OK", role: .cancel) { daten.fehler = nil }
        } message: { Text(daten.fehler ?? "") }
    }

    @State private var neu: Tour? = nil

    private func gefiltert(_ risiko: [String: TourRisiko]) -> [Tour] {
        var l = daten.alle.filter { t in
            if !filter.suche.isEmpty && !t.passt(zu: filter.suche) { return false }
            if !filter.schwierigkeiten.isEmpty {
                guard let s = t.schwierigkeitsStufe, filter.schwierigkeiten.contains(s) else { return false }
            }
            let hm = Double(t.hoehenmeterAnzeige)
            if hm < filter.minHm || (filter.maxHm < 3000 && hm > filter.maxHm) { return false }
            if let g = filter.gebirge, t.gebirge != g { return false }
            if let r = filter.region, !t.regionen.contains(r) { return false }
            if !filter.expositionen.isEmpty && filter.expositionen.isDisjoint(with: Set(t.expositionen)) { return false }
            if filter.nurGeprueft && !t.istGeprueft { return false }
            if filter.nurFavoriten && !daten.istFavorit(t) { return false }
            if let a = filter.risikoHeute {
                guard let r = risiko[t.id]?.ampel, r != .grau, r <= a else { return false }
            }
            return true
        }
        switch sortierung {
        case .name: break
        case .hoehenmeter: l.sort { $0.hoehenmeterAnzeige < $1.hoehenmeterAnzeige }
        case .gipfel: l.sort { $0.gipfelAnzeige > $1.gipfelAnzeige }
        case .risiko: l.sort { rang(risiko[$0.id]) < rang(risiko[$1.id]) }
        }
        return l
    }

    private func rang(_ r: TourRisiko?) -> Int {
        guard let a = r?.ampel, a != .grau else { return 9 }
        return a.rawValue
    }
}

struct TourZeile: View {
    let tour: Tour
    let risiko: TourRisiko?
    let favorit: Bool

    var body: some View {
        HStack(spacing: 14) {
            MiniProfil(tour: tour)
                .frame(width: 64, height: 44)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(tour.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                    if favorit { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Theme.warning) }
                }
                Text([tour.gebirge, tour.schwierigkeit].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
                HStack(spacing: 12) {
                    Label("\(tour.hoehenmeterAnzeige) hm", systemImage: "arrow.up.right")
                    Label(Geo.hoehenText(tour.gipfelAnzeige), systemImage: "mountain.2")
                    if !tour.expositionen.isEmpty { Label(tour.expositionen.joined(separator: " "), systemImage: "safari") }
                }
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.text.opacity(0.8))
            }
            Spacer(minLength: 0)
            VStack(spacing: 6) {
                if let r = risiko, r.ampel != .grau {
                    StufenSymbol(stufe: r.maxStufe, groesse: 22)
                    Circle().fill(Theme.ampel(r.ampel)).frame(width: 10, height: 10)
                }
                if tour.eigener == true {
                    Image(systemName: "person.crop.circle").font(.system(size: 13)).foregroundStyle(Theme.accent)
                } else if !tour.istGeprueft {
                    Image(systemName: "exclamationmark.circle").font(.system(size: 13)).foregroundStyle(Theme.warning)
                }
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous).strokeBorder(Theme.schwierigkeit(tour.schwierigkeitsKlasse), lineWidth: 2))
        .contentShape(Rectangle())
    }
}

/// Kleines Höhenprofil für die Liste, gefärbt nach Steilheit
struct MiniProfil: View {
    let tour: Tour
    var body: some View {
        Canvas { ctx, size in
            let p = tour.punkte
            guard p.count > 1, let lo = p.map(\.hoehe).min(), let hi = p.map(\.hoehe).max(), hi > lo, let ende = p.last?.distanz, ende > 0 else { return }
            func pt(_ q: TrackPunkt) -> CGPoint {
                CGPoint(x: q.distanz / ende * size.width, y: size.height - (q.hoehe - lo) / (hi - lo) * (size.height - 4) - 2)
            }
            var flaeche = Path()
            flaeche.move(to: CGPoint(x: 0, y: size.height))
            for q in p { flaeche.addLine(to: pt(q)) }
            flaeche.addLine(to: CGPoint(x: size.width, y: size.height))
            ctx.fill(flaeche, with: .color(Theme.accent.opacity(0.12)))
            for i in 1..<p.count {
                var s = Path()
                s.move(to: pt(p[i - 1])); s.addLine(to: pt(p[i]))
                ctx.stroke(s, with: .color(Theme.neigung(Risiko.neigungsKlasse(p[i].neigung))), lineWidth: 1.8)
            }
        }
        .background(Theme.surfaceDim, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct FilterAnsicht: View {
    @Binding var filter: TourFilter
    let gebirge: [String]
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    abschnitt("Schwierigkeit") {
                        HStack(spacing: 8) {
                            ForEach(Schwierigkeit.allCases) { s in
                                chip(s.rawValue, an: filter.schwierigkeiten.contains(s)) {
                                    if filter.schwierigkeiten.contains(s) { filter.schwierigkeiten.remove(s) } else { filter.schwierigkeiten.insert(s) }
                                }
                            }
                        }
                    }
                    abschnitt("Höhenmeter: \(Int(filter.minHm)) bis \(filter.maxHm >= 3000 ? "beliebig" : "\(Int(filter.maxHm))")") {
                        VStack {
                            Slider(value: $filter.minHm, in: 0...2500, step: 100) { Text("Mindestens") }
                                .onChange(of: filter.minHm) { _, v in if filter.maxHm < v + 100 { filter.maxHm = min(3000, v + 100) } }
                            Slider(value: $filter.maxHm, in: 300...3000, step: 100) { Text("Höchstens") }
                                .onChange(of: filter.maxHm) { _, v in if filter.minHm > v - 100 { filter.minHm = max(0, v - 100) } }
                        }
                        .tint(Theme.accent)
                    }
                    abschnitt("Exposition") {
                        HStack(spacing: 18) {
                            ExpositionsRose(aktiv: Set(filter.expositionen.compactMap { s in Geo.sektoren.firstIndex(of: s).map { Geo.eawsCodes[$0] } }))
                                .frame(width: 110, height: 110)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 8) {
                                ForEach(Geo.sektoren, id: \.self) { s in
                                    chip(s, an: filter.expositionen.contains(s)) {
                                        if filter.expositionen.contains(s) { filter.expositionen.remove(s) } else { filter.expositionen.insert(s) }
                                    }
                                }
                            }
                        }
                    }
                    abschnitt("Gebirge") {
                        Picker("Gebirge", selection: $filter.gebirge) {
                            Text("Alle").tag(String?.none)
                            ForEach(gebirge, id: \.self) { Text($0).tag(String?.some($0)) }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.accent)
                    }
                    abschnitt("Lawinenregion") {
                        Picker("Lawinenregion", selection: $filter.region) {
                            Text("Alle").tag(String?.none)
                            ForEach(Regionen.alle.sorted { $0.name < $1.name }) { r in Text(r.name).tag(String?.some(r.id)) }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.accent)
                    }
                    abschnitt("Lawinenlage heute") {
                        HStack(spacing: 8) {
                            chip("Alle", an: filter.risikoHeute == nil) { filter.risikoHeute = nil }
                            chip("Nur grün", an: filter.risikoHeute == .gruen) { filter.risikoHeute = .gruen }
                            chip("Grün und gelb", an: filter.risikoHeute == .gelb) { filter.risikoHeute = .gelb }
                        }
                    }
                    Toggle("Nur geprüfte Tracks", isOn: $filter.nurGeprueft).tint(Theme.accent)
                    Toggle("Nur Favoriten", isOn: $filter.nurFavoriten).tint(Theme.accent)
                }
                .padding(20)
                .foregroundStyle(Theme.text)
            }
            .background(Theme.bg)
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Zurücksetzen") { filter = TourFilter(suche: filter.suche) } }
                ToolbarItem(placement: .topBarTrailing) { Button("Fertig") { schliessen() }.bold() }
            }
        }
    }

    private func abschnitt<I: View>(_ titel: String, @ViewBuilder _ inhalt: () -> I) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Ueberschrift(titel)
            inhalt()
        }
    }

    private func chip(_ text: String, an: Bool, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .frame(minWidth: 44)
                .foregroundStyle(an ? Theme.onAccent : Theme.text)
                .background(an ? Theme.accent : Theme.surfaceDim, in: Capsule())
        }
    }
}

struct DatenFehlen: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "tray.and.arrow.down")
                .font(.system(size: 40))
                .foregroundStyle(Theme.accent)
            Text("Noch keine Tourdaten")
                .font(.system(size: 20, weight: .bold))
            Text("Importiere die Datei \"Skitouren-Daten.json\" unter Mehr. Sie liegt in deinem OneDrive im Ordner „Firn App“.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textMuted)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.text)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }
}
