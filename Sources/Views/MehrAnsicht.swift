import SwiftUI
import UniformTypeIdentifiers

struct MehrAnsicht: View {
    @EnvironmentObject var daten: DatenStore
    @EnvironmentObject var lawine: LawinenDienst
    @State private var importOffen = false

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
                    VStack(alignment: .leading, spacing: 10) {
                        Ueberschrift("So liest du die App")
                        zeile("triangle.lefthalf.filled", "Steilheit", "Gelb ab 30°, orange ab 35°, rot ab 40°, violett ab 45°.")
                        zeile("scope", "Zielrahmen", "Die Positionskarte zeigt Neigung, Höhe und Exposition in der Kartenmitte und vergleicht sie mit dem Richtwert der heutigen Gefahrenstufe.")
                        zeile("circle.lefthalf.filled", "Richtwert", "Stufe 1: 40°, Stufe 2: 39°, Stufe 3: 34°, Stufe 4: 29°. Eine Lesehilfe nach der Reduktionsmethode, keine Freigabe.")
                        zeile("exclamationmark.triangle", "Risiko-Ampel", "Rot: ein Abschnitt von mindestens 50 m ist steiler als der Richtwert und dort trifft ein Lawinenproblem Höhe und Exposition, oder es gilt Stufe 3 und mehr. Ab Stufe 4 ist jeder Hang ab 30° rot. Gelb: steiler als der Richtwert ohne passendes Problem bei Stufe 1 bis 2, oder bis 3° darunter.")
                    }
                }

                Flaeche {
                    VStack(alignment: .leading, spacing: 10) {
                        Ueberschrift("Daten und Lizenzen")
                        quelle("Lawinenbericht", "Lawinenwarndienst Kärnten über avalanche.report (EAWS), CC BY 4.0")
                        quelle("Lawinenregionen", "EAWS Micro-Regions, CC0")
                        quelle("Geländemodell", "AWS Terrain Tiles (Mapzen, u. a. Copernicus, BEV), offen")
                        quelle("Wetter", "Open-Meteo, CC BY 4.0")
                        quelle("Karte und 3D", "Apple Maps")
                        quelle("Tracks", "bergsteigen.com, Outdooractive, Garmin Connect. Nur private Nutzung, nicht Teil der App.")
                        quelle("Eckdaten", "bergsteigen.com, bergwelten.com")
                    }
                }

                Flaeche {
                    VStack(alignment: .leading, spacing: 8) {
                        Ueberschrift("Wichtig")
                        Text("Firn ersetzt keine Ausbildung, kein LVS-Gerät, keine Schaufel und keine Sonde. Die App zeigt Gelände neben dem Bericht. Die Entscheidung triffst du vor Ort.")
                            .font(.system(size: 14))
                    }
                }
                Text("Firn 0.1 · privat").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
            .padding(16)
            .foregroundStyle(Theme.text)
        }
        .background(Theme.bg)
        .navigationTitle("Mehr")
        .fileImporter(isPresented: $importOffen, allowedContentTypes: [.json]) { r in
            if case .success(let url) = r { daten.importieren(von: url) }
        }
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
