import SwiftUI
import UniformTypeIdentifiers

struct MehrAnsicht: View {
    @EnvironmentObject var daten: DatenStore
    @EnvironmentObject var lawine: LawinenDienst
    @State private var importOffen = false
    @State private var gpxOffen = false
    @State private var loeschenFragen = false
    @State private var neu: Tour? = nil
    @ObservedObject private var offline = OfflineDienst.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Flaeche {
                    VStack(alignment: .leading, spacing: 12) {
                        Ueberschrift("Tourdaten")
                        if daten.touren.isEmpty {
                            Text("Noch keine Daten importiert.").foregroundStyle(Theme.textMuted)
                        } else {
                            Text("\(daten.touren.count) Touren, Stand \(daten.stand ?? "–")").font(.system(size: 16, weight: .semibold))
                            Text("\(daten.touren.filter(\.istGeprueft).count) Tracks geprüft, \(daten.touren.filter { !$0.istGeprueft }.count) mit Hinweis.")
                                .font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                        }
                        Button { importOffen = true } label: {
                            Label(daten.touren.isEmpty ? "Skitouren-Daten.json importieren" : "Neue Datei importieren", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(PrimaerKnopf())
                        Text("Die Datei liegt in OneDrive im Ordner „Firn App“. Die Tracks bleiben auf deinem iPhone.")
                            .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                        if let f = daten.fehler { Text(f).font(.system(size: 13)).foregroundStyle(Theme.danger) }
                    }
                }

                Flaeche {
                    VStack(alignment: .leading, spacing: 12) {
                        Ueberschrift("Eigener GPX-Track")
                        Text("Track importieren und prüfen: Steilheit, Lawinengelände entlang der Route, Lawinenlage, Wetter. Danach an Skitourenguru übergeben: Firn legt die Datei bereit und öffnet die Seite, dort die Datei auswählen.")
                            .font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                        Button { gpxOffen = true } label: {
                            if daten.importLaeuft { ProgressView() } else { Label("GPX-Datei prüfen", systemImage: "doc.badge.plus") }
                        }
                        .buttonStyle(SekundaerKnopf())
                        if !daten.eigene.isEmpty {
                            Text("\(daten.eigene.count) eigene Tracks, in der Tourenliste unter „Eigene Tracks“.").font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                        }
                    }
                }

                #if targetEnvironment(macCatalyst)
                // Der GitHub-Schlüssel liegt im Schlüsselbund. Die unsignierte Mac-App darf ihn dort nicht ablegen.
                Flaeche {
                    VStack(alignment: .leading, spacing: 8) {
                        Ueberschrift("Skitourenguru")
                        Text("Die Übergabe eines Tracks an Skitourenguru geht nur am iPhone. Am Mac die GPX teilen und auf skitourenguru.com unter „Route zeichnen“ laden.")
                            .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                    }
                }
                #else
                SkitourenguruEinstellung()
                #endif

                Flaeche {
                    VStack(alignment: .leading, spacing: 12) {
                        Ueberschrift("Offline")
                        Text("Auf der Karte mit dem Pfeil nach unten ein Gebiet speichern oder auf einer Tourseite „Tour offline speichern“. Gespeichert werden Geländemodell, Steilheit, Grundkarte und Tourbilder. Tourdaten und der letzte Lawinenbericht sind immer auf dem iPhone.")
                            .font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                        if offline.gebiete.isEmpty {
                            Text("Noch keine Gebiete gespeichert.").font(.system(size: 14))
                        } else {
                            ForEach(offline.gebiete) { g in
                                HStack {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(g.name).font(.system(size: 15, weight: .semibold))
                                        Text("\(Datum.tag(g.datum)) · \(g.grundkarte?.titel ?? "ohne Grundkarte")").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                                    }
                                }
                            }
                        }
                        Text("Belegt: \(offline.belegtMB) MB").font(.system(size: 13, weight: .semibold))
                        if !offline.gebiete.isEmpty {
                            Button(role: .destructive) { loeschenFragen = true } label: { Label("Alle Offline-Daten löschen", systemImage: "trash") }
                                .buttonStyle(SekundaerKnopf())
                        }
                        Button { Gelaende.ebenenCacheLeeren() } label: { Label("Zwischenspeicher der Hangneigung leeren", systemImage: "arrow.counterclockwise") }
                            .font(.system(size: 14, weight: .semibold))
                            .tint(Theme.accent)
                    }
                }

                Flaeche {
                    VStack(alignment: .leading, spacing: 10) {
                        Ueberschrift("So liest du die App")
                        zeile("triangle.lefthalf.filled", "Steilheit", "Gelb ab 30°, orange ab 35°, rot ab 40°, violett ab 45°.")
                        zeile("scope", "Zielrahmen", "Die Positionskarte zeigt Neigung, Höhe und Exposition in der Kartenmitte und vergleicht sie mit dem Richtwert der heutigen Gefahrenstufe.")
                        zeile("circle.lefthalf.filled", "Richtwert", "Stufe 1: 40°, Stufe 2: 39°, Stufe 3: 34°, Stufe 4: 29°. Eine Lesehilfe nach der Reduktionsmethode, keine Freigabe.")
                        zeile("mountain.2", "Lawinengelände", "Auf der Tourseite rot hinterlegt: der Track ist ab 30° steil. Gelb: der Track ist flacher, aber bis 100 m daneben liegen höhere Hänge ab 30°. Idee nach Skitourenguru, eigene Rechnung aus dem 1-m-Geländemodell.")
                        zeile("exclamationmark.triangle", "Risiko-Ampel", "Rot: ein Abschnitt von mindestens 50 m ist steiler als der Richtwert und dort trifft ein Lawinenproblem Höhe und Exposition, oder es gilt Stufe 3 und mehr. Ab Stufe 4 ist jeder Hang ab 30° rot. Gelb: steiler als der Richtwert ohne passendes Problem bei Stufe 1 bis 2, oder bis 3° darunter.")
                    }
                }

                Flaeche {
                    VStack(alignment: .leading, spacing: 10) {
                        Ueberschrift("Daten und Lizenzen")
                        quelle("Lawinenbericht", "Lawinenwarndienste Kärnten, Slowenien (ARSO), Friaul, Venetien, Südtirol und Tirol über avalanche.report (EAWS), CC BY 4.0")
                        quelle("Lawinenregionen", "EAWS Micro-Regions, CC0")
                        quelle("Geländemodell", "© Mapterhorn, DGM Kärnten 1 m (Land Kärnten, CC BY 4.0), BEV ALS-DGM. Ersatz: AWS Terrain Tiles")
                        quelle("Grundkarten", "basemap.at (Orthofoto, Karte, Relief), CC BY 4.0")
                        quelle("Neigungskarte KAGIS", "Land Kärnten, KAGIS (Dienst Geländehöhe), nur private Nutzung")
                        quelle("Skitourenguru", "Routenlinks aus dem offenen Routenarchiv (Petzl Foundation, Skitourenguru), CC BY-ND 4.0, private Nutzung")
                        quelle("Wetter", "Open-Meteo, CC BY 4.0")
                        quelle("Karte und 3D", "Apple Maps")
                        quelle("Tracks", "bergsteigen.com, Outdooractive, Garmin Connect. Nur private Nutzung, nicht Teil der App.")
                        quelle("Eckdaten, Beschreibungen, Bilder", "bergsteigen.com (Abo, nur private Nutzung), bergwelten.com")
                    }
                }

                Flaeche {
                    VStack(alignment: .leading, spacing: 8) {
                        Ueberschrift("Wichtig")
                        Text("Firn ersetzt keine Ausbildung, kein LVS-Gerät, keine Schaufel und keine Sonde. Die App zeigt Gelände neben dem Bericht. Die Entscheidung triffst du vor Ort.")
                            .font(.system(size: 14))
                    }
                }
                Text("Firn \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · Build \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–") · privat").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
            .padding(16)
            .foregroundStyle(Theme.text)
        }
        .background(Theme.bg)
        .navigationTitle("Mehr")
        .fileImporter(isPresented: $importOffen, allowedContentTypes: [.json]) { r in
            if case .success(let url) = r { daten.importieren(von: url) }
        }
        .background {
            Color.clear
                .fileImporter(isPresented: $gpxOffen, allowedContentTypes: GPXTyp.typen) { r in
                    if case .success(let url) = r { Task { neu = await daten.gpxImportieren(von: url) } }
                }
        }
        .navigationDestination(item: $neu) { TourDetail(tour: $0) }
        .confirmationDialog("Alle Offline-Daten löschen?", isPresented: $loeschenFragen, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { offline.allesLoeschen() }
        }
        .onAppear { offline.groesseAktualisieren() }
    }

    private func zeile(_ symbol: String, _ titel: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(titel).font(.system(size: 15, weight: .semibold))
                Text(text).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
            }
        }
    }

    private func quelle(_ titel: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titel).font(.system(size: 14, weight: .semibold))
            Text(text).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
        }
    }
}
