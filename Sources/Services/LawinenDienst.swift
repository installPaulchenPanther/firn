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

    /// Bulletins der Nachbarn, die eine Region aus der App betreffen
    var nachbarn: [Bulletin] {
        let ids = Set(Regionen.alle.map(\.id))
        return bulletins.filter { b in
            !b.regions.contains { $0.regionID.hasPrefix("AT-02") } && b.regions.contains { ids.contains($0.regionID) }
        }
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
                let (roh, antwort) = try await URLSession.shared.data(from: url)
                guard (antwort as? HTTPURLResponse)?.statusCode == 200 else { continue }
                var alle = try JSONDecoder().decode(EAWSAntwort.self, from: roh).bulletins
                // Nachbarn (Slowenien, Friaul, Venetien, Südtirol, Tirol) für denselben Tag, Fehler stören nicht
                await withTaskGroup(of: [Bulletin].self) { g in
                    for r in Regionen.berichte.dropFirst() {
                        g.addTask {
                            guard let u = URL(string: "https://static.avalanche.report/eaws_bulletins/\(d)/\(d)-\(r).de.json"),
                                  let (x, a) = try? await URLSession.shared.data(from: u),
                                  (a as? HTTPURLResponse)?.statusCode == 200,
                                  let e = try? JSONDecoder().decode(EAWSAntwort.self, from: x) else { return [] }
                            return e.bulletins
                        }
                    }
                    for await b in g { alle += b }
                }
                // Nachbarberichte enthalten teils dieselben Bulletins (z. B. Tirol und Kärnten): doppelte entfernen
                var gesehen = Set<String>()
                alle = alle.filter { gesehen.insert($0.bulletinID).inserted }
                let daten = (try? JSONEncoder().encode(EAWSAntwort(bulletins: alle))) ?? roh
                bulletins = alle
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
