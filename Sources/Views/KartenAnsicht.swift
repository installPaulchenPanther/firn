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
    case steilheit, lawinengelaende, regionen, touren
    var id: String { rawValue }
    var titel: String {
        switch self {
        case .steilheit: return "Steilheit"
        case .lawinengelaende: return "Lawinengelände"
        case .regionen: return "Lawinenlage"
        case .touren: return "Touren"
        }
    }
    var frage: String {
        switch self {
        case .steilheit: return "Wie steil ist es?"
        case .lawinengelaende: return "Wo ist Lawinengelände?"
        case .regionen: return "Welche Stufe gilt wo?"
        case .touren: return "Welche Touren gibt es hier?"
        }
    }
    var erklaerung: String {
        switch self {
        case .steilheit: return "Hangneigung farbig: gelb ab 30°, orange ab 35°, rot ab 40°, violett ab 45°. Ein Faktor, kein Urteil."
        case .lawinengelaende: return "Hänge ab 30° schraffiert. Achte auch darauf, was über dir liegt und wo eine Lawine auslaufen würde."
        case .regionen: return "Die Mikroregionen des Lawinenberichts in der Farbe der heutigen Gefahrenstufe."
        case .touren: return "Alle Skitouren mit Track. Tippe auf einen Startpunkt."
        }
    }
    var symbol: String {
        switch self {
        case .steilheit: return "triangle.lefthalf.filled"
        case .lawinengelaende: return "exclamationmark.triangle"
        case .regionen: return "map"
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
    private var aufgabe: Task<Void, Never>? = nil
    private var zaehler = 0

    func fliege(zu c: CLLocationCoordinate2D, abstand: Double = 6000) {
        zaehler += 1
        kameraZiel = (c, abstand, zaehler)
    }

    func messen(_ c: CLLocationCoordinate2D, lawine: LawinenDienst) {
        aufgabe?.cancel()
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
    @EnvironmentObject var daten: DatenStore
    @EnvironmentObject var lawine: LawinenDienst
    @StateObject private var modell = KartenModell()
    @StateObject private var standort = Standort()
    @State private var gewaehlt: Tour? = nil
    @State private var ebenenWahl = false

    var body: some View {
        ZStack {
            KarteUIKit(modell: modell, touren: daten.touren, bulletins: lawine.bulletins,
                       zeigeStandort: standort.erlaubt,
                       zentrum: { c in modell.messen(c, lawine: lawine) },
                       tourGewaehlt: { id in gewaehlt = daten.touren.first { $0.id == id } })
                .ignoresSafeArea()

            Zielkreuz(ampel: modell.info.ampel)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                obereLeiste
                if modell.zoom < 11.5 && (modell.ebenen.contains(.steilheit) || modell.ebenen.contains(.lawinengelaende)) {
                    Text("Näher zoomen, um Steilheit und Lawinengelände zu sehen")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(Theme.text)
                        .padding(.top, 8)
                }
                Spacer()
                PositionsKarte(info: modell.info, berichtTag: lawine.fuerTag)
                    .onLongPressGesture(minimumDuration: 0.35) { ebenenWahl = true }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
        }
        .sheet(item: $gewaehlt) { t in
            NavigationStack { TourDetail(tour: t) }
                .presentationDetents([.large])
        }
        .sheet(isPresented: $ebenenWahl) {
            EbenenAuswahl(ebenen: $modell.ebenen)
                .presentationDetents([.medium, .large])
                .presentationBackground(.ultraThinMaterial)
        }
        .task { await lawine.aktualisieren() }
    }

    private var obereLeiste: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(KartenEbene.allCases) { e in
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
            }
            .padding(.trailing, 12)
        }
        .padding(.top, 6)
        .onChange(of: standort.position) { _, p in
            if modell.folgeStandort, let p = p { modell.fliege(zu: p.coordinate, abstand: 3000) }
        }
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
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Ueberschrift("Ebenen")
                .padding(.top, 20)
            ForEach(KartenEbene.allCases) { e in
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
            Spacer()
        }
        .padding(.horizontal, 20)
    }
}

// MARK: - MKMapView-Brücke

final class TourMarke: NSObject, MKAnnotation {
    let tourID: String
    let coordinate: CLLocationCoordinate2D
    let title: String?
    init(_ t: Tour) {
        tourID = t.id
        coordinate = CLLocationCoordinate2D(latitude: t.startLat, longitude: t.startLon)
        title = t.name
    }
}

final class TourLinie: MKPolyline { var tourID = "" }
final class RegionsFlaeche: MKPolygon { var regionID = ""; var stufe = 0 }

struct KarteUIKit: UIViewRepresentable {
    @ObservedObject var modell: KartenModell
    let touren: [Tour]
    let bulletins: [Bulletin]
    let zeigeStandort: Bool
    let zentrum: (CLLocationCoordinate2D) -> Void
    let tourGewaehlt: (String) -> Void

    func makeCoordinator() -> Koordinator { Koordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let k = MKMapView()
        k.delegate = context.coordinator
        k.preferredConfiguration = MKHybridMapConfiguration(elevationStyle: .flat)
        k.pointOfInterestFilter = .excludingAll
        k.showsCompass = false
        k.showsScale = true
        k.register(MKMarkerAnnotationView.self, forAnnotationViewWithReuseIdentifier: "tour")
        let wisch = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Koordinator.gewischt(_:)))
        wisch.delegate = context.coordinator
        k.addGestureRecognizer(wisch)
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
        let tourStand = tourSoll ? touren.count : 0
        if c.tourStand != tourStand {
            k.removeOverlays(k.overlays.filter { $0 is TourLinie })
            k.removeAnnotations(k.annotations.filter { $0 is TourMarke })
            if tourSoll {
                var linien: [MKOverlay] = []
                for t in touren {
                    let pts = t.track.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }
                    let l = TourLinie(coordinates: pts, count: pts.count)
                    l.tourID = t.id
                    linien.append(l)
                }
                k.addOverlays(linien, level: .aboveLabels)
                k.addAnnotations(touren.map(TourMarke.init))
            }
            c.tourStand = tourStand
        }
    }

    final class Koordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var eltern: KarteUIKit
        var dreiD = false
        var letztesZiel = 0
        var regionStand = ""
        var tourStand = -1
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
            if let l = overlay as? TourLinie {
                let r = MKPolylineRenderer(polyline: l)
                r.strokeColor = UIColor(Theme.accent)
                r.lineWidth = 3
                r.lineCap = .round
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ k: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard annotation is TourMarke else { return nil }
            let v = k.dequeueReusableAnnotationView(withIdentifier: "tour", for: annotation) as! MKMarkerAnnotationView
            v.markerTintColor = UIColor(Theme.accent)
            v.glyphImage = UIImage(systemName: "figure.skiing.crosscountry")
            v.glyphTintColor = UIColor(Theme.onAccent)
            v.displayPriority = .defaultLow
            v.clusteringIdentifier = "touren"
            v.titleVisibility = .adaptive
            return v
        }

        func mapView(_ k: MKMapView, didSelect annotation: MKAnnotation) {
            if let m = annotation as? TourMarke {
                k.deselectAnnotation(annotation, animated: false)
                eltern.tourGewaehlt(m.tourID)
            } else if let cl = annotation as? MKClusterAnnotation {
                k.showAnnotations(cl.memberAnnotations, animated: true)
            }
        }

        func mapView(_ k: MKMapView, regionDidChangeAnimated animated: Bool) {
            // Zielkreuz sitzt 60 pt über der Mitte
            let p = CGPoint(x: k.bounds.midX, y: k.bounds.midY - 60)
            eltern.zentrum(k.convert(p, toCoordinateFrom: k))
            let breite = Double(k.bounds.width)
            let z = log2(360 * breite / (max(k.region.span.longitudeDelta, 0.0001) * 256))
            let m = eltern.modell
            Task { @MainActor in m.zoom = z }
        }

        @objc func gewischt(_ g: UIPanGestureRecognizer) {
            if g.state == .began {
                let m = eltern.modell
                Task { @MainActor in m.folgeStandort = false }
            }
        }

        func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }
    }
}
