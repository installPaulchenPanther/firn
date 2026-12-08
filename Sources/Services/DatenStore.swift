import Foundation
import SwiftUI

/// Hält die Touren. Die Daten liegen nicht in der App, sondern werden einmal aus
/// "Skitouren-Daten.json" importiert (z. B. aus OneDrive über die Dateien-App).
@MainActor
final class DatenStore: ObservableObject {
    @Published private(set) var touren: [Tour] = []
    @Published private(set) var stand: String? = nil
    @Published var fehler: String? = nil
    @Published var favoriten: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "favoriten") ?? [])

    static let dateiname = "Skitouren-Daten.json"

    private var zielURL: URL {
        let ordner = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        return ordner.appendingPathComponent(Self.dateiname)
    }

    init() { laden() }

    func laden() {
        var quelle: URL? = nil
        if FileManager.default.fileExists(atPath: zielURL.path) {
            quelle = zielURL
        } else if let b = Bundle.main.url(forResource: "Skitouren-Daten", withExtension: "json") {
            quelle = b
        } else {
            // Datei über die Dateien-App in den Dokumente-Ordner der App gelegt?
            let doku = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(Self.dateiname)
            if FileManager.default.fileExists(atPath: doku.path) { quelle = doku }
        }
        guard let q = quelle else { return }
        do {
            let paket = try JSONDecoder().decode(DatenPaket.self, from: Data(contentsOf: q))
            touren = paket.touren.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
            stand = paket.erstellt
        } catch {
            fehler = "Die Tourdaten konnten nicht gelesen werden: \(error.localizedDescription)"
        }
    }

    func importieren(von url: URL) {
        let zugriff = url.startAccessingSecurityScopedResource()
        defer { if zugriff { url.stopAccessingSecurityScopedResource() } }
        do {
            let daten = try Data(contentsOf: url)
            _ = try JSONDecoder().decode(DatenPaket.self, from: daten)
            try daten.write(to: zielURL, options: .atomic)
            fehler = nil
            laden()
        } catch {
            fehler = "Das ist keine gültige Tourdaten-Datei: \(error.localizedDescription)"
        }
    }

    func istFavorit(_ t: Tour) -> Bool { favoriten.contains(t.id) }

    func favoritUmschalten(_ t: Tour) {
        if favoriten.contains(t.id) { favoriten.remove(t.id) } else { favoriten.insert(t.id) }
        UserDefaults.standard.set(Array(favoriten), forKey: "favoriten")
    }

    var gebirge: [String] {
        Array(Set(touren.compactMap { $0.gebirge })).sorted()
    }
}
