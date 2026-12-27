import SwiftUI
import MapKit

/// Werte für die Positionskarte: was am Zielkreuz (Kartenmitte) oder am eigenen Standort gilt.
struct PositionsInfo: Equatable {
    var hoehe: Double? = nil
    var neigung: Double? = nil
    var exposition: Double? = nil
    var regionID: String? = nil
    var stufe: Int = 0
    var referenz: Double = 40
    var probleme: [String] = []
    var ampel: Ampel = .grau
    var laedt = false
}

enum KartenEbene: String, CaseIterable, Identifiable {
    case steilheit, kagis, lawinengelaende, regionen, profile, ereignisse, touren
    var id: String { rawValue }
    /// Ebenen zur Auswahl. Die eigene Schraffur "Lawinengelände" ist ausgeblendet: typisches Lawinengelände nur von Skitourenguru.
    static var sichtbar: [KartenEbene] { allCases.filter { $0 != .lawinengelaende } }
    var titel: String {
        switch self {
        case .steilheit: return "Steilheit"
        case .kagis: return "Neigung KAGIS"
        case .lawinengelaende: return "Lawinengelände"
        case .regionen: return "Lawinenlage"
        case .profile: return "Schneeprofile"
        case .ereignisse: return "Lawinen abgegangen"
        case .touren: return "Touren"
        }
    }
    var frage: String {
        switch self {
        case .steilheit: return "Wie steil ist es?"
        case .kagis: return "Was sagt die Neigungskarte des Landes?"
        case .lawinengelaende: return "Wo ist Lawinengelände?"
        case .regionen: return "Welche Stufe gilt wo?"
        case .profile: return "Wie ist die Schneedecke aufgebaut?"
        case .ereignisse: return "Wo sind schon Lawinen abgegangen?"
        case .touren: return "Welche Touren gibt es hier?"
        }
    }
    var erklaerung: String {
        switch self {
        case .steilheit: return "Hangneigung farbig: gelb ab 30°, orange ab 35°, rot ab 40°, violett ab 45°. Ein Faktor, kein Urteil."
        case .kagis: return "Neigungskarte des Landes Kärnten (KAGIS, Laserscan): orange 31 bis 39° (60 bis 80 %), rot 39 bis 45°, violett über 45°. Braucht Netz, nur private Nutzung."
        case .lawinengelaende: return "Hänge ab 30° schraffiert. Achte auch darauf, was über dir liegt und wo eine Lawine auslaufen würde."
        case .regionen: return "Die Mikroregionen des Lawinenberichts in der Farbe der heutigen Gefahrenstufe."
        case .profile: return "Schneeprofile der letzten drei Wochen. Farbe nach Stabilität an der Messstelle: grün gut, gelb mittel, orange schwach, rot sehr schwach, grau ohne Test. Darunter steht das Alter. Tippen öffnet das Profil."
        case .ereignisse: return "Gemeldete Lawinen aus LAWIS (Kärnten und Osttirol). Rot umrandet: dieser Winter, grau: die drei Winter davor. Tippen zeigt die Einzelheiten."
        case .touren: return "Stecknadel am Start, Punkt mit Namen am Gipfel. Farbe nach Schwierigkeit (bergsteigen.com): grün 1 bis 1-2, blau 2, orange 2-3 bis 3, rot 3-4 bis 4, violett ab 4-5. Die Kapsel zeigt die Höhenmeter."
        }
    }
    var symbol: String {
        switch self {
        case .steilheit: return "triangle.lefthalf.filled"
        case .kagis: return "square.stack.3d.down.right"
        case .lawinengelaende: return "exclamationmark.triangle"
        case .regionen: return "map"
        case .profile: return "chart.bar.doc.horizontal"
        case .ereignisse: return "exclamationmark.triangle.fill"
        case .touren: return "point.topleft.down.to.point.bottomright.curvepath"
        }
    }
}

@MainActor
final class KartenModell: ObservableObject {
    @Published var info = PositionsInfo()
    @Published var ebenen: Set<KartenEbene> = [.steilheit, .touren]
    @Published var dreiD = false
    @Published var folgeStandort = false
    @Published var zoom: Double = 8
    @Published var kameraZiel: (CLLocationCoordinate2D, Double, Int)? = nil  // Ziel, Abstand, Zähler
    /// sichtbarer Ausschnitt (für Offline-Download)
    var sichtbar: MKCoordinateRegion? = nil
    /// Punkt im Zielrahmen, für den die Positionskarte gerade gilt
    private(set) var ziel: CLLocationCoordinate2D? = nil
    private var aufgabe: Task<Void, Never>? = nil
    private var zaehler = 0

    func fliege(zu c: CLLocationCoordinate2D, abstand: Double = 6000) {
        zaehler += 1
        kameraZiel = (c, abstand, zaehler)
    }

    func messen(_ c: CLLocationCoordinate2D, lawine: LawinenDienst) {
        aufgabe?.cancel()
        ziel = c
        info.laedt = true
        aufgabe = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
            async let h = Gelaende.shared.hoehe(lat: c.latitude, lon: c.longitude)
            async let n = Gelaende.shared.neigung(lat: c.latitude, lon: c.longitude)
            let (hoehe, neig) = await (h, n)
            if Task.isCancelled { return }
            let region = Regionen.region(bei: c)?.id
            let bulletin = lawine.bulletin(fuer: region)
            var i = PositionsInfo()
            i.hoehe = hoehe
            i.neigung = neig?.grad
            i.exposition = neig?.exposition
            i.regionID = region
            if let hh = hoehe, let ng = neig {
                let w = Risiko.bewerte(neigung: ng.grad, hoehe: hh, exposition: ng.exposition, bulletin: bulletin)
                i.stufe = w.stufe
                i.referenz = w.referenz
                i.ampel = w.ampel
                i.probleme = (bulletin?.echteProbleme ?? []).map { Lawine.problemName($0.problemType) }
                if !w.probleme.isEmpty {
                    let hier = Set(w.probleme.map { Lawine.problemName($0.problemType) })
                    i.probleme = i.probleme.sorted { hier.contains($0) && !hier.contains($1) }
                }
            } else if let b = bulletin {
                i.stufe = b.maxStufe
            }
            info = i
        }
    }
}

struct KartenAnsicht: View {
    /// Zählt hoch, wenn das Widget angetippt wurde: zum eigenen Standort springen
    var standortWunsch = 0
    @EnvironmentObject var daten: DatenStore
    @EnvironmentObject var lawine: LawinenDienst
    @StateObject private var modell = KartenModell()
    @StateObject private var standort = Standort()
    @State private var gewaehlt: Tour? = nil
    @State private var ebenenWahl = false
    @State private var sucheOffen = false
    @State private var gipfelTouren: [Tour]? = nil
    @State private var listeOffen = false
    @State private var ereignis: LawinenEreignis? = nil
    @ObservedObject private var ereignisse = LawinenEreignisDienst.shared
    @ObservedObject private var profile = ProfilDienst.shared
    @State private var profil: ProfilEintrag? = nil
    @State private var punkt: GewaehlterPunkt? = nil
    @State private var offlineFragen = false
    @State private var berichtOffen = false
    @AppStorage("grundkarte") private var grundkarte: Grundkarte = .apple
    @ObservedObject private var offline = OfflineDienst.shared

    var body: some View {
        ZStack {
            KarteUIKit(modell: modell, touren: daten.alle, bulletins: lawine.bulletins, ereignisse: ereignisse.ereignisse,
                       ereignisGewaehlt: { e in ereignis = e },
                       profile: profile.profile, profilGewaehlt: { p in profil = p },
                       punkt: punkt, punktGewaehlt: { c in punkt = GewaehlterPunkt(lat: c.latitude, lon: c.longitude) },
                       zeigeStandort: standort.erlaubt, grundkarte: grundkarte,
                       zentrum: { c in modell.messen(c, lawine: lawine) },
                       tourGewaehlt: { id in gewaehlt = daten.alle.first { $0.id == id } },
                       gipfelGewaehlt: { ids in
                           let t = daten.alle.filter { ids.contains($0.id) }
                           if t.count == 1 { gewaehlt = t.first } else { gipfelTouren = t }
                       })
                .ignoresSafeArea()

            Zielkreuz(ampel: modell.info.ampel)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                obereLeiste
                if offline.laeuft {
                    HStack(spacing: 10) {
                        ProgressView(value: offline.fortschritt).tint(Theme.accent).frame(width: 120)
                        Text("Offline \(Int(offline.fortschritt * 100)) %").font(.system(size: 13, weight: .semibold).monospacedDigit())
                        Button("Stopp") { offline.abbrechen() }.font(.system(size: 13, weight: .semibold))
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .foregroundStyle(Theme.text)
                    .padding(.top, 8)
                } else if let m = offline.meldung {
                    Text(m).font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(Theme.text)
                        .padding(.top, 8)
                        .onTapGesture { offline.meldung = nil }
                        .task { try? await Task.sleep(nanoseconds: 6_000_000_000); offline.meldung = nil }
                }
                if modell.zoom < 12.5 && (modell.ebenen.contains(.steilheit) || modell.ebenen.contains(.lawinengelaende) || modell.ebenen.contains(.kagis)) {
                    Text("Näher zoomen, um Steilheit und Lawinengelände zu sehen")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(Theme.text)
                        .padding(.top, 8)
                }
                Spacer()
                if let b = lawine.bulletin(fuer: modell.info.regionID), let h = b.schlagzeile {
                    Button { berichtOffen = true } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.bubble").foregroundStyle(Theme.eaws(b.maxStufe))
                            Text(h).font(.system(size: 13, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textMuted)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous))
                        .foregroundStyle(Theme.text)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                    .accessibilityHint("Zeigt den ganzen Text des Lawinenwarndienstes")
                }
                PositionsKarte(info: modell.info, berichtTag: lawine.fuerTag)
                    .onTapGesture { if let z = modell.ziel { punkt = GewaehlterPunkt(lat: z.latitude, lon: z.longitude) } }
                    .onLongPressGesture(minimumDuration: 0.35) { ebenenWahl = true }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Zeigt, was der Lawinenbericht für diesen Punkt sagt")
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
        }
        .sheet(item: $gewaehlt) { t in
            NavigationStack { TourDetail(tour: t) }
                .presentationDetents([.large])
        }
        .sheet(isPresented: $sucheOffen) {
            TourSuche(touren: daten.alle) { t in
                sucheOffen = false
                modell.fliege(zu: CLLocationCoordinate2D(latitude: t.startLat, longitude: t.startLon), abstand: 7000)
                Task { try? await Task.sleep(nanoseconds: 700_000_000); gewaehlt = t }
            }
            .presentationDetents([.large])
        }
        .sheet(isPresented: Binding(get: { gipfelTouren != nil }, set: { if !$0 { gipfelTouren = nil } })) {
            TourSuche(touren: gipfelTouren ?? [], titel: "\(gipfelTouren?.count ?? 0) Touren hier") { t in
                gipfelTouren = nil
                Task { try? await Task.sleep(nanoseconds: 500_000_000); gewaehlt = t }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $ereignis) { e in
            EreignisDetail(ereignis: e).presentationDetents([.medium, .large])
        }
        .sheet(item: $profil) { p in
            NavigationStack { SchneeprofilAnsicht(eintrag: p) }
        }
        .sheet(item: $punkt) { p in
            NavigationStack { PunktAnsicht(punkt: p) }.presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $listeOffen) {
            let mitte = modell.sichtbar?.center ?? CLLocationCoordinate2D(latitude: 46.78, longitude: 13.75)
            TourSuche(touren: inDerNaehe, titel: "\(inDerNaehe.count) Touren in der Nähe", bezug: mitte) { t in
                listeOffen = false
                modell.fliege(zu: CLLocationCoordinate2D(latitude: t.startLat, longitude: t.startLon), abstand: 7000)
                Task { try? await Task.sleep(nanoseconds: 700_000_000); gewaehlt = t }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $berichtOffen) {
            if let b = lawine.bulletin(fuer: modell.info.regionID) {
                NavigationStack { BulletinDetail(bulletin: b) }
            }
        }
        .confirmationDialog("Sichtbares Gebiet offline speichern?", isPresented: $offlineFragen, titleVisibility: .visible) {
            Button("Gebiet speichern") { gebietSpeichern() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Geländemodell, Steilheit, Grundkarte „\(grundkarte.titel)“ und Tourbilder für den Ausschnitt. Apple Satellit selbst kann nicht offline gespeichert werden, dafür unter Ebenen eine Österreich-Karte wählen.")
        }
        .sheet(isPresented: $ebenenWahl) {
            EbenenAuswahl(ebenen: $modell.ebenen, grundkarte: $grundkarte)
                .presentationDetents([.medium, .large])
                .presentationBackground(.ultraThinMaterial)
        }
        .task {
            await lawine.aktualisieren()
            await ereignisse.aktualisieren()
            await profile.aktualisieren()
        }
        .onChange(of: standortWunsch) { _, _ in
            punkt = nil
            standort.starten()
            modell.folgeStandort = true
            if let p = standort.position { modell.fliege(zu: p.coordinate, abstand: 3000) }
        }
    }

    private var obereLeiste: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(KartenEbene.sichtbar) { e in
                        Button {
                            if modell.ebenen.contains(e) { modell.ebenen.remove(e) } else { modell.ebenen.insert(e) }
                        } label: {
                            Label(e.titel, systemImage: e.symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .foregroundStyle(modell.ebenen.contains(e) ? Theme.onAccent : Theme.text)
                                .background(modell.ebenen.contains(e) ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
                                .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            VStack(spacing: 8) {
                rundKnopf("magnifyingglass") { sucheOffen = true }
                rundKnopf("list.bullet") { listeOffen = true }
                rundKnopf(modell.dreiD ? "view.2d" : "view.3d") { modell.dreiD.toggle() }
                rundKnopf(modell.folgeStandort ? "location.fill" : "location") {
                    if modell.folgeStandort {
                        modell.folgeStandort = false
                    } else {
                        standort.starten()
                        modell.folgeStandort = true
                        if let p = standort.position { modell.fliege(zu: p.coordinate, abstand: 3000) }
                    }
                }
                rundKnopf("square.3.layers.3d") { ebenenWahl = true }
                rundKnopf(offline.laeuft ? "arrow.down.circle.dotted" : "arrow.down.circle") { if !offline.laeuft { offlineFragen = true } }
            }
            .padding(.trailing, 12)
        }
        .padding(.top, 6)
        .onChange(of: standort.position) { _, p in
            if modell.folgeStandort, let p = p { modell.fliege(zu: p.coordinate, abstand: 3000) }
        }
    }

    /// Touren im sichtbaren Ausschnitt, nach Abstand zur Kartenmitte. Ist keine sichtbar, alle nach Abstand.
    private var inDerNaehe: [Tour] {
        guard let r = modell.sichtbar else { return daten.alle }
        let c = r.center
        let drin = daten.alle.filter {
            abs($0.startLat - c.latitude) < r.span.latitudeDelta / 2 && abs($0.startLon - c.longitude) < r.span.longitudeDelta / 2
        }
        let basis = drin.isEmpty ? daten.alle : drin
        return basis.sorted { Geo.distanz($0.startLat, $0.startLon, c.latitude, c.longitude) < Geo.distanz($1.startLat, $1.startLon, c.latitude, c.longitude) }
    }

    private func gebietSpeichern() {
        guard let r = modell.sichtbar else { return }
        let nord = r.center.latitude + r.span.latitudeDelta / 2, sued = r.center.latitude - r.span.latitudeDelta / 2
        let west = r.center.longitude - r.span.longitudeDelta / 2, ost = r.center.longitude + r.span.longitudeDelta / 2
        let drin = daten.alle.filter { $0.startLat < nord && $0.startLat > sued && $0.startLon > west && $0.startLon < ost }
        let bilder = drin.flatMap { ($0.beschreibung?.bilder ?? []).map(\.vorschau) }.compactMap(URL.init(string:))
        let name = modell.info.regionID.map { Regionen.name($0) } ?? "Gebiet"
        offline.laden(name: name, nord: nord, sued: sued, west: west, ost: ost, grundkarte: grundkarte, bilder: bilder)
    }

    private func rundKnopf(_ symbol: String, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 42, height: 42)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Theme.border, lineWidth: 1))
        }
    }
}

/// Zielrahmen in der Kartenmitte (wie die Aiming Box im Vorbild)
struct Zielkreuz: View {
    let ampel: Ampel
    var body: some View {
        let farbe = ampel == .grau ? Theme.text : Theme.ampel(ampel)
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(farbe.opacity(0.9), style: StrokeStyle(lineWidth: 2, dash: [10, 8]))
                .frame(width: 64, height: 64)
            Circle().fill(farbe).frame(width: 6, height: 6)
        }
        .shadow(color: .black.opacity(0.6), radius: 4)
        .offset(y: -60)
    }
}

/// Die Positionskarte unten: Stufe, große Neigungszahl, Richtwert, Höhe, Exposition, Probleme, Region
struct PositionsKarte: View {
    let info: PositionsInfo
    let berichtTag: Date?

    var body: some View {
        GlasKarte(padding: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    StufenSymbol(stufe: info.stufe, groesse: 26)
                    Text(Lawine.stufenName(info.stufe))
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text("ZIEL")
                        .font(.system(size: 11, weight: .heavy)).tracking(1.2)
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.accent, in: Capsule())
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(info.neigung.map { "\(Int($0.rounded()))°" } ?? "–")
                        .font(.zahlGross)
                        .foregroundStyle(info.ampel == .grau ? Theme.text : Theme.ampel(info.ampel))
                        .contentTransition(.numericText())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(info.stufe > 0 ? "Richtwert ab \(Int(info.referenz))°" : "Kein Bericht geladen")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textMuted)
                        Text(hoeheText)
                            .font(.system(size: 16, weight: .semibold).monospacedDigit())
                    }
                    Spacer()
                    if info.laedt { ProgressView().tint(Theme.textMuted) }
                }
                Label("Antippen: Lage an diesem Hang", systemImage: "hand.tap")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
                if !info.probleme.isEmpty {
                    Text(info.probleme.joined(separator: " · "))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.85))
                        .lineLimit(1)
                }
                HStack {
                    Ueberschrift(Regionen.name(info.regionID))
                    Spacer()
                    if let t = berichtTag { Ueberschrift(Datum.tag(t)) }
                }
            }
            .foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }

    private var hoeheText: String {
        var teile: [String] = []
        if let h = info.hoehe { teile.append(Geo.hoehenText(Int(h.rounded()))) }
        if let e = info.exposition { teile.append(Geo.sektor(e)) }
        return teile.isEmpty ? "–" : teile.joined(separator: " · ")
    }
}

struct EbenenAuswahl: View {
    @Binding var ebenen: Set<KartenEbene>
    @Binding var grundkarte: Grundkarte
    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            Ueberschrift("Ebenen")
                .padding(.top, 20)
            ForEach(KartenEbene.sichtbar) { e in
                Button {
                    if ebenen.contains(e) { ebenen.remove(e) } else { ebenen.insert(e) }
                } label: {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: e.symbol)
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 36, height: 36)
                            .background(ebenen.contains(e) ? Theme.accent : Theme.surfaceDim, in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(ebenen.contains(e) ? Theme.onAccent : Theme.text)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(e.titel).font(.system(size: 16, weight: .semibold))
                            Text(e.frage).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent)
                            Text(e.erklaerung).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                        }
                        Spacer()
                        Image(systemName: ebenen.contains(e) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(ebenen.contains(e) ? Theme.accent : Theme.textFaint)
                    }
                    .foregroundStyle(Theme.text)
                }
            }
            Ueberschrift("Grundkarte").padding(.top, 10)
            ForEach(Grundkarte.allCases) { g in
                Button { grundkarte = g } label: {
                    HStack(spacing: 14) {
                        Image(systemName: g == .apple ? "globe.europe.africa" : (g == .orthofoto ? "photo" : (g == .karte ? "map" : "mountain.2")))
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 36, height: 36)
                            .background(grundkarte == g ? Theme.accent : Theme.surfaceDim, in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(grundkarte == g ? Theme.onAccent : Theme.text)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(g.titel).font(.system(size: 16, weight: .semibold))
                            Text(g.hinweis).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                        }
                        Spacer()
                        Image(systemName: grundkarte == g ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(grundkarte == g ? Theme.accent : Theme.textFaint)
                    }
                    .foregroundStyle(Theme.text)
                }
            }
            Text("Österreich-Karten: basemap.at, CC BY 4.0. Hangneigung: Mapterhorn, DGM Kärnten 1 m, CC BY 4.0.")
                .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        }
    }
}

// MARK: - MKMapView-Brücke

final class TourMarke: NSObject, MKAnnotation {
    let tourID: String
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let klasse: Int
    let hoehenmeter: Int
    let eigener: Bool
    /// Bei kleinem Zoom zu Gruppen zusammenfassen, nah dran alle einzeln zeigen
    var gruppieren = true
    /// Platz im Fächer (Index, Anzahl), wenn mehrere Touren fast am selben Ort starten
    var faecher: (Int, Int) = (0, 1)
    init(_ t: Tour) {
        tourID = t.id
        coordinate = CLLocationCoordinate2D(latitude: t.startLat, longitude: t.startLon)
        title = t.name
        klasse = t.schwierigkeitsKlasse
        hoehenmeter = t.hoehenmeterAnzeige
        eigener = t.eigener == true
    }
}

/// Gipfel mit Namen. Mehrere Touren auf denselben Gipfel teilen sich einen Punkt.
final class GipfelMarke: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let tourIDs: [String]
    let klasse: Int
    init(name: String, coordinate: CLLocationCoordinate2D, tourIDs: [String], klasse: Int) {
        self.coordinate = coordinate
        title = name
        self.tourIDs = tourIDs
        self.klasse = klasse
    }

    /// Gipfel aller Touren, zusammengefasst, wenn sie weniger als 250 m auseinander liegen.
    static func aus(_ touren: [Tour]) -> [GipfelMarke] {
        var gruppen: [(lat: Double, lon: Double, hoehe: Double, name: String, ids: [String], klasse: Int)] = []
        for t in touren {
            guard let g = t.gipfelPunkt else { continue }
            if let i = gruppen.firstIndex(where: { Geo.distanz($0.lat, $0.lon, g[0], g[1]) < 250 }) {
                gruppen[i].ids.append(t.id)
                gruppen[i].klasse = max(gruppen[i].klasse, t.schwierigkeitsKlasse)
                if g[2] > gruppen[i].hoehe { gruppen[i].lat = g[0]; gruppen[i].lon = g[1]; gruppen[i].hoehe = g[2] }
            } else {
                gruppen.append((g[0], g[1], g[2], t.berg ?? t.name, [t.id], t.schwierigkeitsKlasse))
            }
        }
        return gruppen.map {
            GipfelMarke(name: $0.name, coordinate: CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon), tourIDs: $0.ids, klasse: $0.klasse)
        }
    }
}

enum MarkenFarbe {
    static func ui(_ klasse: Int) -> UIColor { UIColor(Theme.schwierigkeit(klasse)) }
}

/// Startmarke: Stecknadel mit dunklem Kopf, Rand in der Farbe der Schwierigkeit, Skitouren-Symbol,
/// daneben eine Kapsel mit den Höhenmetern. Die Spitze zeigt genau auf den Start.
final class TourMarkenAnsicht: MKAnnotationView {
    static let kennung = "tourmarke"
    private static var bilder: [String: (UIImage, CGPoint)] = [:]

    override var annotation: MKAnnotation? {
        didSet {
            if let m = annotation as? TourMarke {
                clusteringIdentifier = m.gruppieren ? "touren" : nil
                setze(m)
            }
        }
    }

    func setze(_ m: TourMarke) {
        let (b, versatz) = Self.bild(klasse: m.klasse, hm: m.hoehenmeter, eigener: m.eigener, stapel: 1)
        image = b
        // aufgefächert: Nadeln im Kreis um den gemeinsamen Start
        let (i, n) = m.faecher
        if n > 1 {
            let r = 22.0 + 3.0 * Double(n)
            let w = 2 * Double.pi * Double(i) / Double(n) - Double.pi / 2
            centerOffset = CGPoint(x: versatz.x + r * cos(w), y: versatz.y + r * sin(w))
        } else {
            centerOffset = versatz
        }
        displayPriority = m.gruppieren ? .defaultHigh : .required
        collisionMode = .circle
        accessibilityLabel = "\(m.title ?? "Tour"), \(Tour.klassenNamen[max(0, min(5, m.klasse))]), \(m.hoehenmeter) Höhenmeter"
    }

    static func bild(klasse: Int, hm: Int, eigener: Bool, stapel: Int) -> (UIImage, CGPoint) {
        let key = "\(klasse)-\(hm)-\(eigener)-\(stapel)"
        if let b = bilder[key] { return b }
        let farbe = MarkenFarbe.ui(klasse)
        let text = (stapel > 1 ? "\(stapel) Touren" : "\(hm) hm") as NSString
        let attr: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: UIColor.white]
        let tg = text.size(withAttributes: attr)
        let kapselB = tg.width + 12, kapselH: CGFloat = 18
        let pinB: CGFloat = 28, pinH: CGFloat = 38
        let breite = pinB + 2 + kapselB + 2, hoehe = pinH + 2
        let bild = UIGraphicsImageRenderer(size: CGSize(width: breite, height: hoehe)).image { ctx in
            let c = ctx.cgContext
            // Stecknadel: Kreis oben, Spitze unten
            let r: CGFloat = pinB / 2 - 2
            let mitte = CGPoint(x: pinB / 2 + 1, y: r + 2)
            let pfad = UIBezierPath()
            pfad.addArc(withCenter: mitte, radius: r, startAngle: .pi * 0.78, endAngle: .pi * 0.22, clockwise: true)
            pfad.addLine(to: CGPoint(x: mitte.x, y: pinH))
            pfad.close()
            c.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.6).cgColor)
            UIColor(Theme.bg).setFill()
            pfad.fill()
            c.setShadow(offset: .zero, blur: 0, color: nil)
            farbe.setStroke()
            pfad.lineWidth = 3
            pfad.lineJoinStyle = .round
            pfad.stroke()
            let name = eigener ? "person.fill" : "figure.skiing.crosscountry"
            let konf = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
            if let s = UIImage(systemName: name, withConfiguration: konf)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                s.draw(in: CGRect(x: mitte.x - s.size.width / 2, y: mitte.y - s.size.height / 2, width: s.size.width, height: s.size.height))
            }
            // Höhenmeter-Kapsel rechts neben dem Kopf
            let kapsel = CGRect(x: pinB + 2, y: mitte.y - kapselH / 2, width: kapselB, height: kapselH)
            let kp = UIBezierPath(roundedRect: kapsel.insetBy(dx: 1, dy: 1), cornerRadius: kapselH / 2)
            UIColor(Theme.bg).withAlphaComponent(0.9).setFill()
            kp.fill()
            farbe.setStroke()
            kp.lineWidth = 1.5
            kp.stroke()
            text.draw(at: CGPoint(x: kapsel.minX + 6, y: kapsel.midY - tg.height / 2), withAttributes: attr)
        }
        // Spitze (x = Mitte der Nadel, y = unten) auf die Koordinate legen
        let versatz = CGPoint(x: breite / 2 - (pinB / 2 + 1), y: -hoehe / 2)
        bilder[key] = (bild, versatz)
        return (bild, versatz)
    }
}

/// Gipfelpunkt mit Namen: kleiner Punkt in der Farbe der schwersten Tour auf diesen Gipfel.
final class GipfelAnsicht: MKAnnotationView {
    static let kennung = "gipfel"
    override var annotation: MKAnnotation? {
        didSet {
            guard let g = annotation as? GipfelMarke else { return }
            let (b, versatz) = Self.bild(name: g.title ?? "", klasse: g.klasse)
            image = b
            centerOffset = versatz
            displayPriority = .defaultLow
            collisionMode = .rectangle
            clusteringIdentifier = nil
            accessibilityLabel = "Gipfel \(g.title ?? ""), \(g.tourIDs.count) Touren"
        }
    }

    static func bild(name: String, klasse: Int) -> (UIImage, CGPoint) {
        let attr: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: UIColor.white]
        let tg = (name as NSString).size(withAttributes: attr)
        let d: CGFloat = 14
        let breite = d + 6 + tg.width + 4, hoehe = max(d + 4, tg.height + 4)
        let bild = UIGraphicsImageRenderer(size: CGSize(width: breite, height: hoehe)).image { ctx in
            let c = ctx.cgContext
            let punkt = CGRect(x: 2, y: (hoehe - d) / 2, width: d, height: d)
            c.setFillColor(MarkenFarbe.ui(klasse).cgColor)
            c.fillEllipse(in: punkt)
            c.setStrokeColor(UIColor.white.cgColor)
            c.setLineWidth(2)
            c.strokeEllipse(in: punkt.insetBy(dx: 1, dy: 1))
            c.setShadow(offset: CGSize(width: 0, height: 0), blur: 3, color: UIColor.black.cgColor)
            (name as NSString).draw(at: CGPoint(x: d + 6, y: (hoehe - tg.height) / 2), withAttributes: attr)
        }
        // Punkt auf die Koordinate legen
        return (bild, CGPoint(x: breite / 2 - (2 + d / 2), y: 0))
    }
}

/// Mehrere Touren mit fast demselben Start (Parkplatz): eine Marke mit Anzahl, Tippen zeigt die Liste.
final class StapelMarke: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let tourIDs: [String]
    var title: String? { "\(tourIDs.count) Touren" }
    init(_ marken: [TourMarke]) {
        let n = Double(marken.count)
        coordinate = CLLocationCoordinate2D(latitude: marken.map(\.coordinate.latitude).reduce(0, +) / n,
                                            longitude: marken.map(\.coordinate.longitude).reduce(0, +) / n)
        tourIDs = marken.map(\.tourID)
    }
}

final class StapelAnsicht: MKAnnotationView {
    static let kennung = "stapel"
    override var annotation: MKAnnotation? {
        didSet {
            guard let s = annotation as? StapelMarke else { return }
            image = TourGruppenAnsicht.bild(anzahl: s.tourIDs.count)
            centerOffset = .zero
            displayPriority = .required
            collisionMode = .circle
            clusteringIdentifier = nil
            accessibilityLabel = "\(s.tourIDs.count) Touren am selben Start"
        }
    }
}

/// Gruppe mehrerer Startmarken: dunkler Kreis mit weißem Ring und Anzahl.
final class TourGruppenAnsicht: MKAnnotationView {
    static let kennung = "tourgruppe"
    override var annotation: MKAnnotation? {
        didSet {
            guard let g = annotation as? MKClusterAnnotation else { return }
            image = Self.bild(anzahl: g.memberAnnotations.count)
            centerOffset = .zero
            displayPriority = .defaultHigh
            collisionMode = .circle
        }
    }

    static func bild(anzahl: Int) -> UIImage {
        let d: CGFloat = anzahl < 10 ? 34 : 40
        return UIGraphicsImageRenderer(size: CGSize(width: d + 6, height: d + 6)).image { ctx in
            let c = ctx.cgContext
            let kreis = CGRect(x: 3, y: 3, width: d, height: d)
            c.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.6).cgColor)
            c.setFillColor(UIColor(Theme.bg).withAlphaComponent(0.92).cgColor)
            c.fillEllipse(in: kreis)
            c.setShadow(offset: .zero, blur: 0, color: nil)
            c.setStrokeColor(UIColor.white.cgColor)
            c.setLineWidth(2)
            c.strokeEllipse(in: kreis.insetBy(dx: 1, dy: 1))
            let text = "\(anzahl)" as NSString
            let attr: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14, weight: .bold), .foregroundColor: UIColor.white]
            let g = text.size(withAttributes: attr)
            text.draw(at: CGPoint(x: kreis.midX - g.width / 2, y: kreis.midY - g.height / 2), withAttributes: attr)
        }
    }
}

/// Abgegangene Lawine: kleines Warndreieck, rot umrandet aus diesem Winter, grau aus früheren Wintern.
final class EreignisAnsicht: MKAnnotationView {
    static let kennung = "ereignis"
    override var annotation: MKAnnotation? {
        didSet {
            guard let m = annotation as? EreignisMarke else { return }
            image = Self.bild(aktuell: m.ereignis.dieseSaison)
            displayPriority = .required
            collisionMode = .circle
            clusteringIdentifier = nil
            accessibilityLabel = "Lawine \(m.title ?? ""), \(m.ereignis.publicData.dateTime?.prefix(10) ?? "")"
        }
    }

    static func bild(aktuell: Bool) -> UIImage {
        let w: CGFloat = 26, h: CGFloat = 23
        return UIGraphicsImageRenderer(size: CGSize(width: w + 4, height: h + 4)).image { ctx in
            let c = ctx.cgContext
            let d = UIBezierPath()
            d.move(to: CGPoint(x: w / 2 + 2, y: 2)); d.addLine(to: CGPoint(x: w + 1, y: h + 1)); d.addLine(to: CGPoint(x: 3, y: h + 1)); d.close()
            c.setShadow(offset: CGSize(width: 0, height: 1), blur: 2, color: UIColor.black.withAlphaComponent(0.6).cgColor)
            (aktuell ? UIColor(red: 1, green: 0.84, blue: 0.04, alpha: 1) : UIColor(white: 0.85, alpha: 1)).setFill(); d.fill()
            c.setShadow(offset: .zero, blur: 0, color: nil)
            (aktuell ? UIColor(Theme.danger) : UIColor(white: 0.35, alpha: 1)).setStroke(); d.lineWidth = 2.2; d.lineJoinStyle = .round; d.stroke()
            let hang = UIBezierPath()
            hang.move(to: CGPoint(x: w * 0.24 + 2, y: h * 0.86 + 2)); hang.addLine(to: CGPoint(x: w * 0.56 + 2, y: h * 0.42 + 2)); hang.addLine(to: CGPoint(x: w * 0.78 + 2, y: h * 0.86 + 2)); hang.close()
            UIColor.black.setFill(); hang.fill()
            UIColor.white.setFill()
            for (x, y, r) in [(0.40, 0.70, 1.6), (0.50, 0.78, 1.4), (0.58, 0.66, 1.1)] {
                c.fillEllipse(in: CGRect(x: w * x + 2 - r, y: h * y + 2 - r, width: r * 2, height: r * 2))
            }
        }
    }
}

/// Schneeprofil: Kreis in der Farbe der Stabilität, darunter das Alter.
final class ProfilAnsicht: MKAnnotationView {
    static let kennung = "profil"
    override var annotation: MKAnnotation? {
        didSet {
            guard let m = annotation as? ProfilMarke else { return }
            let alter = m.eintrag.alter()
            image = Self.bild(m.eintrag.stabilitaet, alter: ProfilEintrag.alterKurz(alter))
            centerOffset = CGPoint(x: 0, y: 8)
            displayPriority = .required
            collisionMode = .circle
            clusteringIdentifier = nil
            accessibilityLabel = "Schneeprofil \(m.title ?? ""), \(ProfilEintrag.alterText(alter)), Stabilität \(m.eintrag.stabilitaet.text)"
        }
    }

    static func bild(_ s: Stabilitaet, alter: String) -> UIImage {
        let d: CGFloat = 26
        let attr: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: UIColor.white]
        let tg = (alter as NSString).size(withAttributes: attr)
        let breite = max(d + 4, tg.width + 10), hoehe = d + 4 + 16
        return UIGraphicsImageRenderer(size: CGSize(width: breite, height: hoehe)).image { ctx in
            let c = ctx.cgContext
            let kreis = CGRect(x: (breite - d) / 2, y: 2, width: d, height: d)
            UIColor(Theme.stabilitaet(s)).setFill()
            c.fillEllipse(in: kreis)
            UIColor.white.setStroke()
            c.setLineWidth(2)
            c.strokeEllipse(in: kreis.insetBy(dx: 1, dy: 1))
            // drei Schichten als Zeichen
            UIColor(Theme.bg).setFill()
            for (i, b) in [12.0, 8.0, 14.0].enumerated() {
                c.fill(CGRect(x: kreis.minX + 6, y: kreis.minY + 7 + CGFloat(i) * 5, width: CGFloat(b), height: 3))
            }
            let kapsel = CGRect(x: (breite - tg.width - 8) / 2, y: d + 5, width: tg.width + 8, height: 14)
            UIColor(Theme.bg).withAlphaComponent(0.85).setFill()
            UIBezierPath(roundedRect: kapsel, cornerRadius: 7).fill()
            (alter as NSString).draw(at: CGPoint(x: kapsel.minX + 4, y: kapsel.midY - tg.height / 2), withAttributes: attr)
        }
    }
}

final class TourLinie: MKPolyline { var tourID = "" }
final class TourRand: MKPolyline {}
final class RegionsFlaeche: MKPolygon { var regionID = ""; var stufe = 0 }

struct KarteUIKit: UIViewRepresentable {
    @ObservedObject var modell: KartenModell
    let touren: [Tour]
    let bulletins: [Bulletin]
    let ereignisse: [LawinenEreignis]
    let ereignisGewaehlt: (LawinenEreignis) -> Void
    let profile: [ProfilEintrag]
    let profilGewaehlt: (ProfilEintrag) -> Void
    let punkt: GewaehlterPunkt?
    let punktGewaehlt: (CLLocationCoordinate2D) -> Void
    let zeigeStandort: Bool
    let grundkarte: Grundkarte
    let zentrum: (CLLocationCoordinate2D) -> Void
    let tourGewaehlt: (String) -> Void
    let gipfelGewaehlt: ([String]) -> Void

    func makeCoordinator() -> Koordinator { Koordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let k = MKMapView()
        k.delegate = context.coordinator
        k.preferredConfiguration = MKHybridMapConfiguration(elevationStyle: .flat)
        k.pointOfInterestFilter = .excludingAll
        k.showsCompass = false
        k.showsScale = true
        k.register(TourMarkenAnsicht.self, forAnnotationViewWithReuseIdentifier: TourMarkenAnsicht.kennung)
        k.register(TourGruppenAnsicht.self, forAnnotationViewWithReuseIdentifier: TourGruppenAnsicht.kennung)
        k.register(GipfelAnsicht.self, forAnnotationViewWithReuseIdentifier: GipfelAnsicht.kennung)
        k.register(EreignisAnsicht.self, forAnnotationViewWithReuseIdentifier: EreignisAnsicht.kennung)
        k.register(StapelAnsicht.self, forAnnotationViewWithReuseIdentifier: StapelAnsicht.kennung)
        let wisch = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Koordinator.gewischt(_:)))
        wisch.delegate = context.coordinator
        k.addGestureRecognizer(wisch)
        k.register(ProfilAnsicht.self, forAnnotationViewWithReuseIdentifier: ProfilAnsicht.kennung)
        // Hang antippen: Lagebericht am Punkt. Doppeltippen bleibt Zoomen.
        let tipp = UITapGestureRecognizer(target: context.coordinator, action: #selector(Koordinator.getippt(_:)))
        tipp.delegate = context.coordinator
        let doppelt = UITapGestureRecognizer(target: nil, action: nil)
        doppelt.numberOfTapsRequired = 2
        doppelt.delegate = context.coordinator
        k.addGestureRecognizer(doppelt)
        tipp.require(toFail: doppelt)
        k.addGestureRecognizer(tipp)
        k.setRegion(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 46.78, longitude: 13.75),
                                       span: MKCoordinateSpan(latitudeDelta: 1.1, longitudeDelta: 1.8)), animated: false)
        return k
    }

    func updateUIView(_ k: MKMapView, context: Context) {
        let c = context.coordinator
        c.eltern = self
        k.showsUserLocation = zeigeStandort

        if c.dreiD != modell.dreiD {
            c.dreiD = modell.dreiD
            k.preferredConfiguration = MKHybridMapConfiguration(elevationStyle: modell.dreiD ? .realistic : .flat)
            let cam = k.camera.copy() as! MKMapCamera
            cam.pitch = modell.dreiD ? 62 : 0
            k.setCamera(cam, animated: true)
        }

        if let z = modell.kameraZiel, z.2 != c.letztesZiel {
            c.letztesZiel = z.2
            let cam = MKMapCamera(lookingAtCenter: z.0, fromDistance: z.1, pitch: modell.dreiD ? 62 : 0, heading: k.camera.heading)
            k.setCamera(cam, animated: true)
        }

        // Grundkarte (basemap.at) unter allen anderen Ebenen
        if c.grundkarte != grundkarte {
            k.removeOverlays(k.overlays.filter { $0 is GrundkartenEbene })
            if grundkarte != .apple { k.insertOverlay(GrundkartenEbene(grundkarte), at: 0, level: .aboveRoads) }
            c.grundkarte = grundkarte
        }

        // Neigungskarte KAGIS
        let kagisSoll = modell.ebenen.contains(.kagis)
        let kagisDa = k.overlays.first { $0 is KagisEbene }
        if kagisSoll && kagisDa == nil { k.addOverlay(KagisEbene(), level: .aboveLabels) }
        if !kagisSoll, let v = kagisDa { k.removeOverlay(v) }

        // Geländeebenen
        for e in [Gelaende.Ebene.steilheit, .lawinengelaende] {
            let soll = modell.ebenen.contains(e == .steilheit ? .steilheit : .lawinengelaende)
            let vorhanden = k.overlays.compactMap { $0 as? GelaendeEbene }.first { $0.ebene == e }
            if soll && vorhanden == nil { k.addOverlay(GelaendeEbene(e), level: .aboveLabels) }
            if !soll, let v = vorhanden { k.removeOverlay(v) }
        }

        // Regionen nach Gefahrenstufe
        let regionSchluessel = bulletins.map(\.id).joined()
        let regionSoll = modell.ebenen.contains(.regionen)
        if !regionSoll || c.regionStand != regionSchluessel {
            k.removeOverlays(k.overlays.filter { $0 is RegionsFlaeche })
            c.regionStand = ""
        }
        if regionSoll && c.regionStand.isEmpty {
            var neu: [MKOverlay] = []
            for r in Regionen.alle {
                let s = bulletins.first { $0.gilt(fuer: r.id) }?.maxStufe ?? 0
                for poly in r.polygone {
                    guard let aussen = poly.first else { continue }
                    let pts = aussen.map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) }
                    let f = RegionsFlaeche(coordinates: pts, count: pts.count)
                    f.regionID = r.id
                    f.stufe = s
                    neu.append(f)
                }
            }
            k.addOverlays(neu, level: .aboveRoads)
            c.regionStand = regionSchluessel
        }

        // Touren
        let tourSoll = modell.ebenen.contains(.touren)
        let tourStand = tourSoll ? "\(touren.count)-\(touren.first?.id ?? "")" : ""
        if c.tourStand != tourStand {
            k.removeOverlays(k.overlays.filter { $0 is TourLinie || $0 is TourRand })
            if tourSoll {
                var raender: [MKOverlay] = []
                var linien: [MKOverlay] = []
                for t in touren {
                    let pts = t.track.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }
                    raender.append(TourRand(coordinates: pts, count: pts.count))
                    let l = TourLinie(coordinates: pts, count: pts.count)
                    l.tourID = t.id
                    linien.append(l)
                }
                k.addOverlays(raender, level: .aboveLabels)
                k.addOverlays(linien, level: .aboveLabels)
            }
            c.tourStand = tourStand
        }
        // Abgegangene Lawinen
        let ereignisStand = modell.ebenen.contains(.ereignisse) ? "\(ereignisse.count)-\(ereignisse.first?.id ?? "")" : ""
        if c.ereignisStand != ereignisStand {
            k.removeAnnotations(k.annotations.filter { $0 is EreignisMarke })
            if !ereignisStand.isEmpty { k.addAnnotations(ereignisse.compactMap(EreignisMarke.init)) }
            c.ereignisStand = ereignisStand
        }

        // Schneeprofile
        let profilStand = modell.ebenen.contains(.profile) ? "\(profile.count)-\(profile.first?.id ?? "")" : ""
        if c.profilStand != profilStand {
            k.removeAnnotations(k.annotations.filter { $0 is ProfilMarke })
            if !profilStand.isEmpty { k.addAnnotations(profile.compactMap(ProfilMarke.init)) }
            c.profilStand = profilStand
        }

        // Angetippter Punkt
        if c.punktID != punkt?.id {
            k.removeAnnotations(k.annotations.filter { $0 is PunktMarke })
            if let p = punkt { k.addAnnotation(PunktMarke(CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon))) }
            c.punktID = punkt?.id
        }

        // Marken: weit draußen Gruppen (wie vorher), ab Zoom 11 einzeln.
        // Touren mit fast demselben Start (unter 80 m) bleiben dann eine Gruppe mit Anzahl, Tippen zeigt die Liste.
        let gruppieren = modell.zoom < 11
        let markenStand = tourSoll ? tourStand + (gruppieren ? "-g" : "-e") : ""
        if c.markenStand != markenStand {
            k.removeAnnotations(k.annotations.filter { $0 is TourMarke || $0 is GipfelMarke || $0 is StapelMarke })
            if tourSoll {
                let marken = touren.map(TourMarke.init)
                k.addAnnotations(GipfelMarke.aus(touren))
                if gruppieren {
                    k.addAnnotations(marken)
                } else {
                    // nah dran jede Tour einzeln; Touren mit fast demselben Start (unter 80 m) im Kreis um den Start aufgefächert
                    var frei = marken
                    while let m = frei.first {
                        let nah = frei.filter { Geo.distanz($0.coordinate.latitude, $0.coordinate.longitude, m.coordinate.latitude, m.coordinate.longitude) < 80 }
                        frei.removeAll { x in nah.contains { $0 === x } }
                        for (i, x) in nah.enumerated() {
                            x.gruppieren = false
                            x.faecher = (i, nah.count)
                        }
                    }
                    k.addAnnotations(marken)
                }
            }
            c.markenStand = markenStand
        }
    }

    final class Koordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var eltern: KarteUIKit
        var dreiD = false
        var letztesZiel = 0
        var regionStand = ""
        var tourStand = "-"
        var markenStand = "-"
        var ereignisStand = "-"
        var profilStand = "-"
        var punktID: UUID? = nil
        var grundkarte: Grundkarte = .apple
        init(_ e: KarteUIKit) { eltern = e }

        func mapView(_ k: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let g = overlay as? GelaendeEbene {
                let r = MKTileOverlayRenderer(tileOverlay: g)
                r.alpha = g.ebene == .steilheit ? 0.85 : 0.9
                return r
            }
            if let f = overlay as? RegionsFlaeche {
                let r = MKPolygonRenderer(polygon: f)
                r.fillColor = UIColor(Theme.eaws(f.stufe)).withAlphaComponent(f.stufe == 0 ? 0.05 : 0.28)
                r.strokeColor = UIColor(Theme.eaws(f.stufe)).withAlphaComponent(0.8)
                r.lineWidth = 1
                return r
            }
            if let g = overlay as? KagisEbene {
                let r = MKTileOverlayRenderer(tileOverlay: g)
                r.alpha = 0.9
                return r
            }
            if let g = overlay as? GrundkartenEbene {
                return MKTileOverlayRenderer(tileOverlay: g)
            }
            if let l = overlay as? TourRand {
                let r = MKPolylineRenderer(polyline: l)
                r.strokeColor = UIColor.black.withAlphaComponent(0.7)
                r.lineWidth = 6
                r.lineCap = .round
                r.lineJoin = .round
                return r
            }
            if let l = overlay as? TourLinie {
                let r = MKPolylineRenderer(polyline: l)
                r.strokeColor = UIColor(Theme.accent)
                r.lineWidth = 3
                r.lineCap = .round
                r.lineJoin = .round
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ k: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKClusterAnnotation {
                return k.dequeueReusableAnnotationView(withIdentifier: TourGruppenAnsicht.kennung, for: annotation)
            }
            if annotation is StapelMarke {
                return k.dequeueReusableAnnotationView(withIdentifier: StapelAnsicht.kennung, for: annotation)
            }
            if annotation is EreignisMarke {
                return k.dequeueReusableAnnotationView(withIdentifier: EreignisAnsicht.kennung, for: annotation)
            }
            if annotation is ProfilMarke {
                return k.dequeueReusableAnnotationView(withIdentifier: ProfilAnsicht.kennung, for: annotation)
            }
            if annotation is GipfelMarke {
                return k.dequeueReusableAnnotationView(withIdentifier: GipfelAnsicht.kennung, for: annotation)
            }
            guard annotation is TourMarke else { return nil }
            return k.dequeueReusableAnnotationView(withIdentifier: TourMarkenAnsicht.kennung, for: annotation)
        }

        func mapView(_ k: MKMapView, didSelect annotation: MKAnnotation) {
            if let m = annotation as? TourMarke {
                k.deselectAnnotation(annotation, animated: false)
                // mehrere Touren mit fast demselben Start: Liste zeigen
                eltern.tourGewaehlt(m.tourID)
            } else if let st = annotation as? StapelMarke {
                k.deselectAnnotation(annotation, animated: false)
                eltern.gipfelGewaehlt(st.tourIDs)
            } else if let e = annotation as? EreignisMarke {
                k.deselectAnnotation(annotation, animated: false)
                eltern.ereignisGewaehlt(e.ereignis)
            } else if let p = annotation as? ProfilMarke {
                k.deselectAnnotation(annotation, animated: false)
                eltern.profilGewaehlt(p.eintrag)
            } else if let g = annotation as? GipfelMarke {
                k.deselectAnnotation(annotation, animated: false)
                eltern.gipfelGewaehlt(g.tourIDs)
            } else if let cl = annotation as? MKClusterAnnotation {
                k.deselectAnnotation(annotation, animated: false)
                let lats = cl.memberAnnotations.map(\.coordinate.latitude), lons = cl.memberAnnotations.map(\.coordinate.longitude)
                let ausdehnung = Geo.distanz(lats.min() ?? 0, lons.min() ?? 0, lats.max() ?? 0, lons.max() ?? 0)
                if ausdehnung < 500 {
                    // Starts liegen fast übereinander: Zoomen hilft nicht, also Liste
                    eltern.gipfelGewaehlt(cl.memberAnnotations.compactMap { ($0 as? TourMarke)?.tourID })
                } else {
                    k.showAnnotations(cl.memberAnnotations, animated: true)
                }
            }
        }

        func mapView(_ k: MKMapView, regionDidChangeAnimated animated: Bool) {
            // Zielkreuz sitzt 60 pt über der Mitte
            let p = CGPoint(x: k.bounds.midX, y: k.bounds.midY - 60)
            eltern.zentrum(k.convert(p, toCoordinateFrom: k))
            let breite = Double(k.bounds.width)
            let z = log2(360 * breite / (max(k.region.span.longitudeDelta, 0.0001) * 256))
            let m = eltern.modell
            let r = k.region
            Task { @MainActor in
                m.zoom = z
                m.sichtbar = r
            }
        }

        @objc func gewischt(_ g: UIPanGestureRecognizer) {
            if g.state == .began {
                let m = eltern.modell
                Task { @MainActor in m.folgeStandort = false }
            }
        }

        @objc @MainActor func getippt(_ g: UITapGestureRecognizer) {
            guard g.state == .ended, let k = g.view as? MKMapView else { return }
            let ort = g.location(in: k)
            // Tippen auf eine Marke öffnet die Marke, nicht den Hang
            var v = k.hitTest(ort, with: nil)
            while let x = v, x !== k {
                if x is MKAnnotationView || x is UIControl { return }
                v = x.superview
            }
            // Weit herausgezoomt trifft der Finger keinen einzelnen Hang
            guard eltern.modell.zoom >= 12.5 else { return }
            eltern.punktGewaehlt(k.convert(ort, toCoordinateFrom: k))
        }

        func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }
    }
}
