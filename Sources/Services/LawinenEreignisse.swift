import Foundation
import MapKit

/// Abgegangene Lawinen aus LAWIS über avalanche.report (/api/incidents): Kärnten und Osttirol,
/// diese und die drei letzten Saisonen. Wird auf dem iPhone zwischengespeichert, damit es offline bleibt.
struct LawinenEreignis: Codable, Identifiable, Hashable {
    let id: String
    let publicData: Daten

    struct Daten: Codable, Hashable {
        let dateTime: String?
        let location: String?
        let latitude: Double?
        let longitude: Double?
        let avalancheRegion: String?
        let dangerRating: String?
        let avalancheType: String?
        let avalancheSize: String?
        let relevantAvalancheProblem: String?
        let avalancheLength: Double?
        let startZoneAspect: String?
        let startZoneElevation: Double?
        let startZoneIncline: Double?
        let trigger: String?
        let involvementsFatalitiesBurials: Beteiligte?
        let incidentDescription: [String: String]?
    }

    struct Beteiligte: Codable, Hashable {
        let numberInvolved: Int?
        let fatalities: Int?
        let injuredSurvivors: Int?
        let fullyBuried: Int?
        let partlyBuried: Int?
    }

    static func == (a: LawinenEreignis, b: LawinenEreignis) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var datum: Date? { publicData.dateTime.flatMap(Datum.iso) }

    /// true, wenn das Ereignis aus diesem Winter stammt (ab 1. Oktober)
    var dieseSaison: Bool {
        guard let d = datum else { return false }
        return d >= LawinenEreignisDienst.saisonBeginn(LawinenEreignisDienst.saisonJahr())
    }

    var groesseText: String {
        switch publicData.avalancheSize {
        case "small": return "klein"
        case "medium": return "mittel"
        case "large": return "groß"
        case "very_large": return "sehr groß"
        case "extreme": return "extrem groß"
        default: return "Größe unbekannt"
        }
    }

    var artText: String {
        switch publicData.avalancheType {
        case "slab": return "Schneebrett"
        case "loose": return "Lockerschneelawine"
        case "glide": return "Gleitschneelawine"
        default: return "Lawine"
        }
    }

    var beteiligteText: String? {
        guard let b = publicData.involvementsFatalitiesBurials, let n = b.numberInvolved, n > 0 else { return nil }
        var t = ["\(n) beteiligt"]
        if let x = b.fullyBuried, x > 0 { t.append("\(x) ganz verschüttet") }
        if let x = b.partlyBuried, x > 0 { t.append("\(x) teilverschüttet") }
        if let x = b.injuredSurvivors, x > 0 { t.append("\(x) verletzt") }
        if let x = b.fatalities, x > 0 { t.append("\(x) tot") }
        return t.joined(separator: ", ")
    }
}

@MainActor
final class LawinenEreignisDienst: ObservableObject {
    static let shared = LawinenEreignisDienst()
    @Published private(set) var ereignisse: [LawinenEreignis] = []
    @Published private(set) var laedt = false
    private var geladenAm: Date? = nil

    private var cacheURL: URL {
        let o = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        return o.appendingPathComponent("lawinenereignisse.json")
    }

    init() {
        if let d = try? Data(contentsOf: cacheURL), let e = try? JSONDecoder().decode([LawinenEreignis].self, from: d) { ereignisse = e }
    }

    /// Saison beginnt am 1. Oktober: Dezember 2026 gehört zur Saison 2026
    nonisolated static func saisonJahr(_ d: Date = Date()) -> Int {
        let k = Calendar(identifier: .gregorian)
        let j = k.component(.year, from: d), m = k.component(.month, from: d)
        return m >= 10 ? j : j - 1
    }

    nonisolated static func saisonBeginn(_ jahr: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: jahr, month: 10, day: 1)) ?? Date()
    }

    func aktualisieren() async {
        if let g = geladenAm, Date().timeIntervalSince(g) < 3 * 3600 { return }
        laedt = true
        defer { laedt = false }
        let jahr = Self.saisonJahr()
        var alle: [LawinenEreignis] = []
        var fehler = false
        await withTaskGroup(of: [LawinenEreignis]?.self) { g in
            for r in ["AT-02", "AT-07"] {
                for y in (jahr - 3)...jahr {
                    g.addTask {
                        guard let u = URL(string: "https://avalanche.report/api/incidents?region=\(r)&seasonYear=\(y)"),
                              let (d, a) = try? await URLSession.shared.data(from: u),
                              (a as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                        // einzeln dekodieren, damit ein fehlerhafter Datensatz nicht die ganze Saison kostet
                        guard let roh = try? JSONSerialization.jsonObject(with: d) as? [Any] else { return nil }
                        return roh.compactMap { e in
                            guard let x = try? JSONSerialization.data(withJSONObject: e) else { return nil }
                            return try? JSONDecoder().decode(LawinenEreignis.self, from: x)
                        }
                    }
                }
            }
            for await e in g { if let e = e { alle += e } else { fehler = true } }
        }
        // nur das Gebiet der App (Kärnten, Osttirol, Grenzgebiete)
        alle = alle.filter {
            guard let la = $0.publicData.latitude, let lo = $0.publicData.longitude else { return false }
            return la > 46.2 && la < 47.2 && lo > 12.0 && lo < 15.3
        }
        // fehlt eine Abfrage, die bisher gespeicherten Ereignisse behalten und nur ergänzen
        if fehler { alle += ereignisse }
        if alle.isEmpty { return }
        var gesehen = Set<String>()
        ereignisse = alle.filter { gesehen.insert($0.id).inserted }.sorted { ($0.datum ?? .distantPast) > ($1.datum ?? .distantPast) }
        geladenAm = Date()
        if let d = try? JSONEncoder().encode(ereignisse) { try? d.write(to: cacheURL, options: .atomic) }
    }
}

final class EreignisMarke: NSObject, MKAnnotation {
    let ereignis: LawinenEreignis
    let coordinate: CLLocationCoordinate2D
    var title: String? { ereignis.publicData.location }
    init?(_ e: LawinenEreignis) {
        guard let la = e.publicData.latitude, let lo = e.publicData.longitude else { return nil }
        ereignis = e
        coordinate = CLLocationCoordinate2D(latitude: la, longitude: lo)
    }
}
