import Foundation

/// Lädt den Lawinenbericht für Kärnten (EAWS, CAAMLv6, deutsch) von avalanche.report.
/// Der Bericht erscheint gegen 17 Uhr für den Folgetag und wird morgens aktualisiert.
@MainActor
final class LawinenDienst: ObservableObject {
    @Published private(set) var bulletins: [Bulletin] = []
    @Published private(set) var fuerTag: Date? = nil
    @Published private(set) var geladenAm: Date? = nil
    @Published private(set) var laedt = false
    @Published var fehler: String? = nil

    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("lawinenbericht.json")
    }

    init() { ausCache() }

    func bulletin(fuer region: String?) -> Bulletin? {
        guard let r = region else { return nil }
        return bulletins.first { $0.gilt(fuer: r) }
    }

    func bulletin(fuer tour: Tour) -> Bulletin? {
        for r in tour.regionen { if let b = bulletin(fuer: r) { return b } }
        return nil
    }

    /// Bulletins, die Kärntner Regionen enthalten
    var kaernten: [Bulletin] {
        bulletins.filter { b in b.regions.contains { $0.regionID.hasPrefix("AT-02") } }
    }

    var istAlt: Bool {
        guard let g = geladenAm else { return true }
        if Date().timeIntervalSince(g) > 6 * 3600 { return true }
        // Ab 17 Uhr erscheint der Bericht für morgen: neu laden, wenn noch der heutige angezeigt wird
        var kal = Calendar(identifier: .gregorian)
        kal.timeZone = TimeZone(identifier: "Europe/Vienna")!
        if kal.component(.hour, from: Date()) >= 17, let t = fuerTag, !kal.isDateInTomorrow(t),
           Date().timeIntervalSince(g) > 15 * 60 { return true }
        return false
    }

    func aktualisieren(erzwingen: Bool = false) async {
        if !erzwingen && !istAlt && !bulletins.isEmpty { return }
        laedt = true
        defer { laedt = false }
        let jetzt = Date()
        var kal = Calendar(identifier: .gregorian)
        kal.timeZone = TimeZone(identifier: "Europe/Vienna")!
        let stunde = kal.component(.hour, from: jetzt)
        var tage: [Date] = []
        if stunde >= 17, let morgen = kal.date(byAdding: .day, value: 1, to: jetzt) { tage.append(morgen) }
        tage.append(jetzt)
        if let gestern = kal.date(byAdding: .day, value: -1, to: jetzt) { tage.append(gestern) }
        for tag in tage {
            let d = Datum.dateiDatum(tag)
            guard let url = URL(string: "https://static.avalanche.report/eaws_bulletins/\(d)/\(d)-AT-02.de.json") else { continue }
            do {
                let (daten, antwort) = try await URLSession.shared.data(from: url)
                guard (antwort as? HTTPURLResponse)?.statusCode == 200 else { continue }
                let a = try JSONDecoder().decode(EAWSAntwort.self, from: daten)
                bulletins = a.bulletins
                fuerTag = tag
                geladenAm = Date()
                fehler = nil
                try? daten.write(to: cacheURL, options: .atomic)
                UserDefaults.standard.set(geladenAm, forKey: "lawine.geladen")
                UserDefaults.standard.set(tag, forKey: "lawine.tag")
                return
            } catch {
                continue
            }
        }
        fehler = bulletins.isEmpty ? "Kein Lawinenbericht erreichbar." : "Keine Verbindung. Angezeigt wird der zuletzt gespeicherte Bericht."
    }

    private func ausCache() {
        guard let d = try? Data(contentsOf: cacheURL), let a = try? JSONDecoder().decode(EAWSAntwort.self, from: d) else { return }
        bulletins = a.bulletins
        geladenAm = UserDefaults.standard.object(forKey: "lawine.geladen") as? Date
        fuerTag = UserDefaults.standard.object(forKey: "lawine.tag") as? Date
    }
}
