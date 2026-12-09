import Foundation
import MapKit
import ImageIO
import UniformTypeIdentifiers

/// Grundkarte unter den Ebenen. Apple Satellit kann iOS nicht für fremde Apps offline speichern,
/// die Karten von basemap.at (CC BY 4.0) schon.
enum Grundkarte: String, CaseIterable, Identifiable, Codable, Sendable {
    case apple, orthofoto, karte, relief
    var id: String { rawValue }
    var titel: String {
        switch self {
        case .apple: return "Apple Satellit"
        case .orthofoto: return "Orthofoto Österreich"
        case .karte: return "Karte Österreich"
        case .relief: return "Relief Österreich"
        }
    }
    var hinweis: String {
        switch self {
        case .apple: return "Mit 3D, braucht Netz."
        case .orthofoto: return "Luftbild 30 cm von basemap.at, offline speicherbar."
        case .karte: return "Straßen, Wege, Hütten von basemap.at, offline speicherbar."
        case .relief: return "Geländeschummerung von basemap.at, offline speicherbar."
        }
    }
    /// Vorlage mit {z}/{y}/{x} (Reihenfolge von basemap.at)
    var vorlage: String? {
        switch self {
        case .apple: return nil
        case .orthofoto: return "https://mapsneu.wien.gv.at/basemap/bmaporthofoto30cm/normal/google3857/{z}/{y}/{x}.jpeg"
        case .karte: return "https://mapsneu.wien.gv.at/basemap/bmaphidpi/normal/google3857/{z}/{y}/{x}.jpeg"
        case .relief: return "https://mapsneu.wien.gv.at/basemap/bmapgelaende/grau/google3857/{z}/{y}/{x}.jpeg"
        }
    }
    var maxZoom: Int { self == .relief ? 17 : 19 }

    func url(z: Int, x: Int, y: Int) -> URL? {
        guard let v = vorlage else { return nil }
        return URL(string: v.replacingOccurrences(of: "{z}", with: "\(z)").replacingOccurrences(of: "{y}", with: "\(y)").replacingOccurrences(of: "{x}", with: "\(x)"))
    }

    func datei(z: Int, x: Int, y: Int, offline: Bool) -> URL {
        let basis = offline ? Offline.basis : FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return Gelaende.ordner(basis, "grundkarte_\(rawValue)").appendingPathComponent("\(z)_\(x)_\(y).jpg")
    }

    func kachel(z: Int, x: Int, y: Int) async -> Data? {
        if let d = try? Data(contentsOf: datei(z: z, x: x, y: y, offline: true)) { return d }
        let cache = datei(z: z, x: x, y: y, offline: false)
        if let d = try? Data(contentsOf: cache) { return d }
        if let u = url(z: z, x: x, y: y),
           let (d, r) = try? await URLSession.shared.data(from: u),
           (r as? HTTPURLResponse)?.statusCode == 200 {
            try? d.write(to: cache, options: .atomic)
            return d
        }
        // Ohne Netz über Zoom 16: gespeicherte Kachel einer kleineren Zoomstufe vergrößern
        return vergroessert(z: z, x: x, y: y)
    }

    private func vergroessert(z: Int, x: Int, y: Int) -> Data? {
        guard z > 10 else { return nil }
        for stufen in 1...min(6, z - 10) {
            let pz = z - stufen, px = x >> stufen, py = y >> stufen
            let teile = 1 << stufen
            var daten: Data? = try? Data(contentsOf: datei(z: pz, x: px, y: py, offline: true))
            if daten == nil { daten = try? Data(contentsOf: datei(z: pz, x: px, y: py, offline: false)) }
            guard let d = daten, let src = CGImageSourceCreateWithData(d as CFData, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
            let w = CGFloat(img.width) / CGFloat(teiler(teile))
            let rect = CGRect(x: CGFloat(x - (px << stufen)) * w, y: CGFloat(y - (py << stufen)) * w, width: w, height: w)
            guard let aus = img.cropping(to: rect.integral) else { continue }
            let out = NSMutableData()
            guard let ziel = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(ziel, aus, nil)
            return CGImageDestinationFinalize(ziel) ? out as Data : nil
        }
        return nil
    }

    private func teiler(_ n: Int) -> Int { max(1, n) }
}

final class GrundkartenEbene: MKTileOverlay {
    let art: Grundkarte
    init(_ art: Grundkarte) {
        self.art = art
        super.init(urlTemplate: nil)
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 5
        maximumZ = art.maxZoom
        canReplaceMapContent = true
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let a = art
        let (z, x, y) = (path.z, path.x, path.y)
        Task.detached(priority: .userInitiated) {
            if let d = await a.kachel(z: z, x: x, y: y) { result(d, nil) } else { result(nil, URLError(.notConnectedToInternet)) }
        }
    }
}

struct OfflineGebiet: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var nord: Double, sued: Double, west: Double, ost: Double
    var datum: Date
    var grundkarte: Grundkarte?
    var kacheln: Int
}

/// Lädt Gebiete für die Nutzung ohne Netz: Geländemodell, vorgerechnete Steilheit, Grundkarte und Tourbilder.
/// Tourdaten und der letzte Lawinenbericht liegen ohnehin auf dem iPhone.
enum Offline {
    static var basis: URL {
        let o = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("offline", isDirectory: true)
        if !FileManager.default.fileExists(atPath: o.path) {
            try? FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        }
        return o
    }

    static func kachel(_ lat: Double, _ lon: Double, z: Int) -> (Int, Int) {
        let n = pow(2.0, Double(z))
        let x = Int((lon + 180) / 360 * n)
        let r = lat * .pi / 180
        let y = Int((1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * n)
        return (x, y)
    }

    static func kacheln(nord: Double, sued: Double, west: Double, ost: Double, z: Int, rand: Int = 0) -> [(Int, Int)] {
        let (x0, y0) = kachel(nord, west, z: z)
        let (x1, y1) = kachel(sued, ost, z: z)
        var out: [(Int, Int)] = []
        for y in (min(y0, y1) - rand)...(max(y0, y1) + rand) {
            for x in (min(x0, x1) - rand)...(max(x0, x1) + rand) { out.append((x, y)) }
        }
        return out
    }

    static func anzahlHoehenkacheln(nord: Double, sued: Double, west: Double, ost: Double) -> Int {
        kacheln(nord: nord, sued: sued, west: west, ost: ost, z: Gelaende.quellZoom, rand: 1).count
    }

    static func belegt() -> Int64 {
        guard let e = FileManager.default.enumerator(at: basis, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var summe: Int64 = 0
        for case let u as URL in e {
            summe += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return summe
    }
}

@MainActor
final class OfflineDienst: ObservableObject {
    static let shared = OfflineDienst()
    @Published private(set) var gebiete: [OfflineGebiet] = []
    @Published private(set) var laeuft = false
    @Published private(set) var fortschritt: Double = 0
    @Published var meldung: String? = nil
    @Published private(set) var belegtMB: Int = 0
    private var aufgabe: Task<Void, Never>? = nil

    static let maxHoehenkacheln = 450

    init() {
        if let d = UserDefaults.standard.data(forKey: "offline.gebiete"),
           let g = try? JSONDecoder().decode([OfflineGebiet].self, from: d) { gebiete = g }
        groesseAktualisieren()
    }

    private func speichern() {
        if let d = try? JSONEncoder().encode(gebiete) { UserDefaults.standard.set(d, forKey: "offline.gebiete") }
    }

    func groesseAktualisieren() {
        Task.detached(priority: .utility) {
            let b = Offline.belegt()
            await MainActor.run { self.belegtMB = Int(b / 1_000_000) }
        }
    }

    func abbrechen() { aufgabe?.cancel() }

    private func setze(_ f: Double, _ g: Double) { fortschritt = f / max(1, g) }

    /// Lädt ein Gebiet. Grundkarte bis Zoom 16, Steilheit vorgerechnet bis Zoom 15, Gelände bis 1 m Auflösung.
    func laden(name: String, nord: Double, sued: Double, west: Double, ost: Double, grundkarte: Grundkarte, bilder: [URL]) {
        guard !laeuft else { return }
        let anzahl = Offline.anzahlHoehenkacheln(nord: nord, sued: sued, west: west, ost: ost)
        if anzahl > Self.maxHoehenkacheln {
            meldung = "Das Gebiet ist zu groß. Bitte näher zoomen (höchstens rund 30 × 30 km)."
            return
        }
        laeuft = true
        fortschritt = 0
        meldung = nil
        aufgabe = Task {
            let hoehen = Offline.kacheln(nord: nord, sued: sued, west: west, ost: ost, z: Gelaende.quellZoom, rand: 1)
            var ebenen: [(Int, Int, Int)] = []
            for z in 13...15 {
                for (x, y) in Offline.kacheln(nord: nord, sued: sued, west: west, ost: ost, z: z) { ebenen.append((z, x, y)) }
            }
            var karte: [(Int, Int, Int)] = []
            if grundkarte != .apple {
                for z in 10...16 {
                    for (x, y) in Offline.kacheln(nord: nord, sued: sued, west: west, ost: ost, z: z) { karte.append((z, x, y)) }
                }
            }
            let gesamt = Double(hoehen.count + ebenen.count + karte.count + bilder.count)
            var fertig = 0.0
            var fehler = 0

            // 1. Geländemodell, je 6 parallel
            for teil in stride(from: 0, to: hoehen.count, by: 6) {
                if Task.isCancelled { break }
                let stueck = Array(hoehen[teil..<min(teil + 6, hoehen.count)])
                let ergebnisse = await withTaskGroup(of: Bool.self) { g -> [Bool] in
                    for (x, y) in stueck {
                        g.addTask {
                            let k = Gelaende.Schluessel(z: Gelaende.quellZoom, x: x, y: y)
                            let ziel = Gelaende.hoehenDatei(k, offline: true)
                            if FileManager.default.fileExists(atPath: ziel.path) { return true }
                            if let d = try? Data(contentsOf: Gelaende.hoehenDatei(k, offline: false)) {
                                try? d.write(to: ziel, options: .atomic); return true
                            }
                            guard let d = await Gelaende.ladeRoh(k) else { return false }
                            try? d.write(to: ziel, options: .atomic)
                            return true
                        }
                    }
                    var r: [Bool] = []
                    for await ok in g { r.append(ok) }
                    return r
                }
                for ok in ergebnisse { if !ok { fehler += 1 }; fertig += 1; self.setze(fertig, gesamt) }
            }
            // 2. Steilheit vorrechnen (aus den eben geladenen Höhen)
            for teil in stride(from: 0, to: ebenen.count, by: 4) {
                if Task.isCancelled { break }
                let stueck = Array(ebenen[teil..<min(teil + 4, ebenen.count)])
                await withTaskGroup(of: Void.self) { g in
                    for (z, x, y) in stueck {
                        g.addTask {
                            let ziel = Gelaende.ebenenDatei(z: z, x: x, y: y, ebene: .steilheit, offline: true)
                            if FileManager.default.fileExists(atPath: ziel.path) { return }
                            if let d = await Gelaende.ebenenKachel(z: z, x: x, y: y, ebene: .steilheit) {
                                try? d.write(to: ziel, options: .atomic)
                            }
                        }
                    }
                }
                for _ in stueck { fertig += 1; self.setze(fertig, gesamt) }
            }
            // 3. Grundkarte
            for teil in stride(from: 0, to: karte.count, by: 8) {
                if Task.isCancelled { break }
                let stueck = Array(karte[teil..<min(teil + 8, karte.count)])
                await withTaskGroup(of: Void.self) { g in
                    for (z, x, y) in stueck {
                        g.addTask {
                            let ziel = grundkarte.datei(z: z, x: x, y: y, offline: true)
                            if FileManager.default.fileExists(atPath: ziel.path) { return }
                            if let d = await grundkarte.kachel(z: z, x: x, y: y) { try? d.write(to: ziel, options: .atomic) }
                        }
                    }
                }
                for _ in stueck { fertig += 1; self.setze(fertig, gesamt) }
            }
            // 4. Tourbilder
            for u in bilder {
                if Task.isCancelled { break }
                _ = await BildSpeicher.daten(u, offline: true)
                fertig += 1; self.setze(fertig, gesamt)
            }
            if Task.isCancelled {
                meldung = "Abgebrochen. Bereits geladene Teile bleiben gespeichert."
            } else {
                let g = OfflineGebiet(id: UUID().uuidString, name: name, nord: nord, sued: sued, west: west, ost: ost,
                                      datum: Date(), grundkarte: grundkarte == .apple ? nil : grundkarte, kacheln: Int(gesamt))
                gebiete.insert(g, at: 0)
                speichern()
                meldung = fehler > 0 ? "Gespeichert, \(fehler) Geländekacheln fehlen (kein Netz?)." : "„\(name)“ ist offline verfügbar."
            }
            laeuft = false
            groesseAktualisieren()
        }
    }

    /// Löscht alle Offline-Gebiete. Einzelne Gebiete teilen sich Kacheln, deshalb nur gesamt.
    func allesLoeschen() {
        try? FileManager.default.removeItem(at: Offline.basis)
        gebiete = []
        speichern()
        groesseAktualisieren()
        meldung = "Offline-Daten gelöscht."
    }
}

/// Bilder der Touren: Zwischenspeicher auf dem iPhone, für Offline-Gebiete dauerhaft.
enum BildSpeicher {
    static func datei(_ u: URL, offline: Bool) -> URL {
        let basis = offline ? Offline.basis : FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let name = u.path.replacingOccurrences(of: "/", with: "_")
        return Gelaende.ordner(basis, "bilder").appendingPathComponent(String(name.suffix(120)))
    }

    static func daten(_ u: URL, offline: Bool = false) async -> Data? {
        let off = datei(u, offline: true)
        if let d = try? Data(contentsOf: off) { return d }
        let cache = datei(u, offline: false)
        if let d = try? Data(contentsOf: cache) {
            if offline { try? d.write(to: off, options: .atomic) }
            return d
        }
        guard let (d, r) = try? await URLSession.shared.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        try? d.write(to: offline ? off : cache, options: .atomic)
        return d
    }
}
