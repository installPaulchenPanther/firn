import Foundation
import CoreGraphics
import ImageIO
import MapKit
import UniformTypeIdentifiers

/// Geländemodell für Höhe, Hangneigung und die Ebenen Steilheit und Lawinengelände.
///
/// Quelle seit Build 4: Mapterhorn (Terrarium, 512 px WebP). In Kärnten steckt dort das 1-m-DGM des Landes Kärnten
/// (CC BY 4.0). Gerechnet wird auf Zoom 14 mit 512 px, also rund 3,3 m je Pixel, nach leichter Glättung.
/// Ersatz, falls Mapterhorn nicht erreichbar ist: AWS Terrain Tiles (10-m-DGM, 256 px, hochgerechnet).
///
/// Schneller und glatter als Build 3:
/// - Rechnen läuft parallel außerhalb des Actors, der Actor verwaltet nur die Zwischenspeicher.
/// - Jede Kachel wird nur einmal geladen, auch bei gleichzeitigen Anfragen.
/// - Fertige Ebenen-Kacheln liegen als PNG auf dem iPhone und erscheinen beim nächsten Mal sofort.
/// - Ränder kommen aus den Nachbarkacheln, über Zoom 15 wird die Neigung bilinear interpoliert.
actor Gelaende {
    static let shared = Gelaende()
    static let quellZoom = 14
    static let n = 512
    /// Version der gerechneten Ebenen. Bei Änderungen am Verfahren erhöhen, dann werden alte PNG nicht mehr benutzt.
    static let ebenenVersion = 6

    struct Schluessel: Hashable, Sendable { let z: Int; let x: Int; let y: Int }

    private var hoehen: [Schluessel: [Float]] = [:]
    private var hoehenFolge: [Schluessel] = []
    private var hoehenLaufend: [Schluessel: Task<[Float]?, Never>] = [:]
    /// Neigung in Viertelgrad (0 bis 255 = 63,75°), spart Speicher
    private var neigungen: [Schluessel: [UInt8]] = [:]
    private var neigungsFolge: [Schluessel] = []
    private var neigungLaufend: [Schluessel: Task<[UInt8]?, Never>] = [:]
    private let maxHoehen = 48
    private let maxNeigungen = 110

    // MARK: Ordner

    static var cacheBasis: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0] }
    static var cacheOrdner: URL { ordner(cacheBasis, "gelaende2") }
    static var ebenenCache: URL { ordner(cacheBasis, "ebenen") }
    /// Offline-Gebiete liegen in Application Support, damit iOS sie nicht von selbst löscht.
    static var offlineHoehen: URL { ordner(Offline.basis, "gelaende2") }
    static var offlineEbenen: URL { ordner(Offline.basis, "ebenen") }

    static func ordner(_ basis: URL, _ name: String) -> URL {
        let o = basis.appendingPathComponent(name, isDirectory: true)
        if !FileManager.default.fileExists(atPath: o.path) {
            try? FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        }
        return o
    }

    // MARK: Höhenkacheln

    func hoehenKachel(_ k: Schluessel) async -> [Float]? {
        if let h = hoehen[k] { return h }
        if let t = hoehenLaufend[k] { return await t.value }
        let t = Task.detached(priority: .userInitiated) { await Gelaende.ladeHoehen(k) }
        hoehenLaufend[k] = t
        let h = await t.value
        hoehenLaufend[k] = nil
        if let h = h {
            hoehen[k] = h
            hoehenFolge.append(k)
            if hoehenFolge.count > maxHoehen { hoehen[hoehenFolge.removeFirst()] = nil }
        }
        return h
    }

    static func hoehenDatei(_ k: Schluessel, offline: Bool) -> URL {
        (offline ? offlineHoehen : cacheOrdner).appendingPathComponent("\(k.z)_\(k.x)_\(k.y).webp")
    }

    static func mapterhornURL(_ k: Schluessel) -> URL? {
        URL(string: "https://tiles.mapterhorn.com/\(k.z)/\(k.x)/\(k.y).webp")
    }

    static func awsURL(_ k: Schluessel) -> URL? {
        URL(string: "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/\(k.z)/\(k.x)/\(k.y).png")
    }

    /// Rohdaten einer Höhenkachel aus dem Netz (Mapterhorn, sonst AWS). Für den Offline-Download.
    static func ladeRoh(_ k: Schluessel) async -> Data? {
        for url in [mapterhornURL(k), awsURL(k)].compactMap({ $0 }) {
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            if let (d, r) = try? await URLSession.shared.data(for: req),
               (r as? HTTPURLResponse)?.statusCode == 200, dekodiere(d) != nil {
                return d
            }
        }
        return nil
    }

    /// Liest die Kachel aus dem Offline-Ordner, dem Zwischenspeicher oder aus dem Netz.
    static func ladeHoehen(_ k: Schluessel) async -> [Float]? {
        if let d = try? Data(contentsOf: hoehenDatei(k, offline: true)), let h = dekodiere(d) { return h }
        let datei = hoehenDatei(k, offline: false)
        if let d = try? Data(contentsOf: datei), let h = dekodiere(d) { return h }
        guard let d = await ladeRoh(k) else { return nil }
        try? d.write(to: datei, options: .atomic)
        return dekodiere(d)
    }

    /// Terrarium-Bild (PNG oder WebP, 256 oder 512 px) roh auslesen, ohne Farbumrechnung.
    /// Ergebnis immer 512x512 Höhen in Metern.
    static func dekodiere(_ data: Data) -> [Float]? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cf = img.dataProvider?.data,
              let ptr = CFDataGetBytePtr(cf) else { return nil }
        let w = img.width, h = img.height
        let bpp = img.bitsPerPixel / 8
        let bpr = img.bytesPerRow
        guard w == h, w == 256 || w == 512, bpp >= 3, CFDataGetLength(cf) >= bpr * h else { return nil }
        // Lage von R, G, B im Pixel
        var ir = 0, ig = 1, ib = 2
        let alpha = img.alphaInfo
        let little = img.bitmapInfo.contains(.byteOrder32Little)
        if bpp == 4 {
            let alphaVorne = alpha == .premultipliedFirst || alpha == .first || alpha == .noneSkipFirst
            switch (alphaVorne, little) {
            case (false, false): (ir, ig, ib) = (0, 1, 2)   // RGBA
            case (true, false): (ir, ig, ib) = (1, 2, 3)    // ARGB
            case (true, true): (ir, ig, ib) = (2, 1, 0)     // BGRA
            case (false, true): (ir, ig, ib) = (3, 2, 1)    // ABGR
            }
        }
        var roh = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let o = y * bpr + x * bpp
                roh[y * w + x] = Float(ptr[o + ir]) * 256 + Float(ptr[o + ig]) + Float(ptr[o + ib]) / 256 - 32768
            }
        }
        if w == 512 { return roh }
        // 256 px (Ersatzquelle) bilinear auf 512 hochrechnen
        var out = [Float](repeating: 0, count: 512 * 512)
        for y in 0..<512 {
            let fy = max(0, min(254.999, (Double(y) + 0.5) / 2 - 0.5))
            let y0 = Int(fy); let ty = Float(fy - Double(y0))
            for x in 0..<512 {
                let fx = max(0, min(254.999, (Double(x) + 0.5) / 2 - 0.5))
                let x0 = Int(fx); let tx = Float(fx - Double(x0))
                let a = roh[y0 * 256 + x0], b = roh[y0 * 256 + x0 + 1]
                let c = roh[(y0 + 1) * 256 + x0], d = roh[(y0 + 1) * 256 + x0 + 1]
                out[y * 512 + x] = (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty
            }
        }
        return out
    }

    // MARK: Neigungsraster (Zoom 14, 512 px, mit Nachbarn und Glättung)

    func neigungsRaster(_ k: Schluessel) async -> [UInt8]? {
        if let r = neigungen[k] { return r }
        if let t = neigungLaufend[k] { return await t.value }
        let t = Task.detached(priority: .userInitiated) { () -> [UInt8]? in
            var kacheln = [[Float]?](repeating: nil, count: 9)
            await withTaskGroup(of: (Int, [Float]?).self) { g in
                for dy in -1...1 {
                    for dx in -1...1 {
                        let nk = Schluessel(z: k.z, x: k.x + dx, y: k.y + dy)
                        let i = (dy + 1) * 3 + (dx + 1)
                        g.addTask { (i, await Gelaende.shared.hoehenKachel(nk)) }
                    }
                }
                for await (i, h) in g { kacheln[i] = h }
            }
            guard kacheln[4] != nil else { return nil }
            let lat = Gelaende.breite(z: k.z, y: Double(k.y) + 0.5)
            let zelle = 40075016.686 * cos(lat * .pi / 180) / (Double(Gelaende.n) * pow(2.0, Double(k.z)))
            return Gelaende.rechneNeigung(kacheln, zelle: zelle)
        }
        neigungLaufend[k] = t
        let r = await t.value
        neigungLaufend[k] = nil
        if let r = r {
            neigungen[k] = r
            neigungsFolge.append(k)
            if neigungsFolge.count > maxNeigungen { neigungen[neigungsFolge.removeFirst()] = nil }
        }
        return r
    }

    /// 3x3 Kacheln (Index dy*3+dx, Mitte = 4) -> Neigung der Mitte in Viertelgrad, 512x512.
    /// Drei Durchgänge Binomialfilter (etwa Gauß mit 1,2 px, rund 4 m), dann Horn über 3 Pixel Abstand (rund 20 m Basis).
    /// So zeigt die Karte Hänge im Maßstab, der für Lawinen zählt, und nicht jeden Felsblock.
    static func rechneNeigung(_ k: [[Float]?], zelle: Double) -> [UInt8] {
        let n = Gelaende.n
        let pad = 8, w = n + 2 * pad
        let mitte = k[4]!
        var p = [Float](repeating: 0, count: w * w)
        for yy in 0..<w {
            for xx in 0..<w {
                var x = xx - pad, y = yy - pad
                var tx = 1, ty = 1
                if x < 0 { tx = 0; x += n } else if x >= n { tx = 2; x -= n }
                if y < 0 { ty = 0; y += n } else if y >= n { ty = 2; y -= n }
                if let t = k[ty * 3 + tx] {
                    p[yy * w + xx] = t[y * n + x]
                } else {
                    let cx = min(n - 1, max(0, xx - pad)), cy = min(n - 1, max(0, yy - pad))
                    p[yy * w + xx] = mitte[cy * n + cx]
                }
            }
        }
        var s = p
        for _ in 0..<3 {
            let q = s
            for yy in 1..<(w - 1) {
                for xx in 1..<(w - 1) {
                    let o = yy * w + xx
                    let a = q[o - w - 1] + 2 * q[o - w] + q[o - w + 1]
                    let b = 2 * q[o - 1] + 4 * q[o] + 2 * q[o + 1]
                    let c = q[o + w - 1] + 2 * q[o + w] + q[o + w + 1]
                    s[o] = (a + b + c) / 16
                }
            }
        }
        var out = [UInt8](repeating: 0, count: n * n)
        let d = 3
        let acht = Float(8 * zelle * Double(d))
        for y in 0..<n {
            for x in 0..<n {
                let o = (y + pad) * w + (x + pad)
                let a = s[o - d * w - d], b = s[o - d * w], c = s[o - d * w + d]
                let l = s[o - d], r = s[o + d]
                let g = s[o + d * w - d], h = s[o + d * w], i = s[o + d * w + d]
                let dzdx = ((c + 2 * r + i) - (a + 2 * l + g)) / acht
                let dzdy = ((g + 2 * h + i) - (a + 2 * b + c)) / acht
                let grad = atan((dzdx * dzdx + dzdy * dzdy).squareRoot()) * 180 / .pi
                out[y * n + x] = UInt8(min(255, max(0, (grad * 4).rounded())))
            }
        }
        return out
    }

    // MARK: Punktabfragen

    /// Globale Pixelkoordinate auf Zoom z bei 512 px je Kachel.
    static func pixel(_ lat: Double, _ lon: Double, z: Int) -> (Double, Double) {
        let s = pow(2.0, Double(z)) * Double(n)
        let x = (lon + 180) / 360 * s
        let r = lat * .pi / 180
        let y = (1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * s
        return (x, y)
    }

    func hoehe(lat: Double, lon: Double) async -> Double? {
        let z = Self.quellZoom
        let (px, py) = Self.pixel(lat, lon, z: z)
        let k = Schluessel(z: z, x: Int(px) / Self.n, y: Int(py) / Self.n)
        guard let h = await hoehenKachel(k) else { return nil }
        return Double(Self.bilinear(h, px - Double(k.x * Self.n) - 0.5, py - Double(k.y * Self.n) - 0.5))
    }

    /// Hangneigung (Grad, aus dem geglätteten Raster wie die Karte) und Exposition (Grad, 0 = Nord, über rund 20 m).
    func neigung(lat: Double, lon: Double) async -> (grad: Double, exposition: Double)? {
        let z = Self.quellZoom
        let (px, py) = Self.pixel(lat, lon, z: z)
        let k = Schluessel(z: z, x: Int(px) / Self.n, y: Int(py) / Self.n)
        guard let r = await neigungsRaster(k), let h = await hoehenKachel(k) else { return nil }
        let lx = px - Double(k.x * Self.n) - 0.5, ly = py - Double(k.y * Self.n) - 0.5
        let g = Double(Self.bilinear(r, lx, ly)) / 4
        let zelle = 40075016.686 * cos(lat * .pi / 180) / (Double(Self.n) * pow(2.0, Double(z)))
        let schritt = 3.0
        // Am Kachelrand fehlen hier die Nachbarpixel, die Hangrichtung wäre dort bis zu 30° falsch
        if min(lx, ly) < schritt || max(lx, ly) > Double(Self.n) - 2 - schritt, let p = await Self.punktSparsam(lat: lat, lon: lon) {
            return (g, p.exposition)
        }
        var v = [Double](repeating: 0, count: 9)
        var i = 0
        for dy in -1...1 {
            for dx in -1...1 {
                v[i] = Double(Self.bilinear(h, lx + Double(dx) * schritt, ly + Double(dy) * schritt)); i += 1
            }
        }
        return (g, Self.horn(v, zelle: zelle * schritt).exposition)
    }

    static func horn(_ v: [Double], zelle: Double) -> (grad: Double, exposition: Double) {
        let (a, b, c, d, f, g, h, i) = (v[0], v[1], v[2], v[3], v[5], v[6], v[7], v[8])
        let dzdx = ((c + 2 * f + i) - (a + 2 * d + g)) / (8 * zelle)
        let dzdySued = ((g + 2 * h + i) - (a + 2 * b + c)) / (8 * zelle)
        let dzdyNord = -dzdySued
        let grad = atan(sqrt(dzdx * dzdx + dzdyNord * dzdyNord)) * 180 / .pi
        var expo = atan2(-dzdx, -dzdyNord) * 180 / .pi
        if expo < 0 { expo += 360 }
        return (grad, expo)
    }

    static func bilinear(_ r: [Float], _ x: Double, _ y: Double) -> Float {
        let m = Double(n - 1) - 0.001
        let cx = min(m, max(0, x)), cy = min(m, max(0, y))
        let x0 = Int(cx), y0 = Int(cy)
        let fx = Float(cx - Double(x0)), fy = Float(cy - Double(y0))
        let a = r[y0 * n + x0], b = r[y0 * n + x0 + 1]
        let c = r[(y0 + 1) * n + x0], d = r[(y0 + 1) * n + x0 + 1]
        return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy
    }

    static func bilinear(_ r: [UInt8], _ x: Double, _ y: Double) -> Float {
        let m = Double(n - 1) - 0.001
        let cx = min(m, max(0, x)), cy = min(m, max(0, y))
        let x0 = Int(cx), y0 = Int(cy)
        let fx = Float(cx - Double(x0)), fy = Float(cy - Double(y0))
        let a = Float(r[y0 * n + x0]), b = Float(r[y0 * n + x0 + 1])
        let c = Float(r[(y0 + 1) * n + x0]), d = Float(r[(y0 + 1) * n + x0 + 1])
        return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy
    }

    static func breite(z: Int, y: Double) -> Double {
        let m = .pi - 2 * .pi * y / pow(2.0, Double(z))
        return atan(sinh(m)) * 180 / .pi
    }

    static func laenge(z: Int, x: Double) -> Double { x / pow(2.0, Double(z)) * 360 - 180 }

    // MARK: Lawinengelände entlang einer Route (Idee der Markierungen bei Skitourenguru)

    /// Für jeden Punkt die größte Hangneigung (30 bis 55°) im Gelände darüber (bis `radius` Meter entfernt, mindestens 20 m höher, mindestens 5 Treffer),
    /// mindestens aber die Neigung am Punkt selbst. So zählt auch ein flacher Talboden unter steilen Hängen als Lawinengelände.
    /// `wald`: optional Waldmaske. Im Wald zählt die Steilheit am Punkt nicht, und bewaldete Hänge darüber zählen nicht,
    /// weil im dichten Wald kaum Schneebrettlawinen anbrechen (Waldschneisen und Lawinenstriche sind kein Wald).
    func gelaendeDarueber(_ punkte: [TrackPunkt], radius: Double = 100, wald: (@Sendable (Double, Double) -> Bool)? = nil) async -> [Double] {
        guard !punkte.isEmpty else { return [] }
        let z = Self.quellZoom
        var noetig = Set<Schluessel>()
        let rand = radius / 111_000 * 1.6
        for p in punkte {
            for (la, lo) in [(p.lat - rand, p.lon - rand), (p.lat + rand, p.lon + rand), (p.lat - rand, p.lon + rand), (p.lat + rand, p.lon - rand), (p.lat, p.lon)] {
                let (px, py) = Self.pixel(la, lo, z: z)
                noetig.insert(Schluessel(z: z, x: Int(px) / Self.n, y: Int(py) / Self.n))
            }
        }
        var raster: [Schluessel: [UInt8]] = [:]
        var hoehenR: [Schluessel: [Float]] = [:]
        for k in noetig {
            if let r = await neigungsRaster(k) { raster[k] = r }
            if let h = await hoehenKachel(k) { hoehenR[k] = h }
        }
        func probe(_ la: Double, _ lo: Double) -> (Float, Float)? {
            let (px, py) = Self.pixel(la, lo, z: z)
            let k = Schluessel(z: z, x: Int(px) / Self.n, y: Int(py) / Self.n)
            guard let r = raster[k], let h = hoehenR[k] else { return nil }
            let lx = px - Double(k.x * Self.n) - 0.5, ly = py - Double(k.y * Self.n) - 0.5
            return (Self.bilinear(r, lx, ly) / 4, Self.bilinear(h, lx, ly))
        }
        let ringe: [Double] = Array(stride(from: 25.0, through: radius, by: 25))
        var out = [Double](repeating: 0, count: punkte.count)
        for (i, p) in punkte.enumerated() {
            // Schutz durch Wald nur unter 1800 m (darüber Latschen und lichter Lärchenwald)
            let waldgrenze = 1800.0
            var m = (p.hoehe < waldgrenze && (wald?(p.lat, p.lon) ?? false)) ? 0 : p.neigung
            var treffer = 0
            var mDrueber = 0.0
            let mLat = 1 / 111_000.0, mLon = 1 / (111_000.0 * cos(p.lat * .pi / 180))
            let basis = probe(p.lat, p.lon)?.1 ?? Float(p.hoehe)
            for r in ringe {
                let anzahl = r < 60 ? 8 : 16
                for s in 0..<anzahl {
                    let w = Double(s) / Double(anzahl) * 2 * .pi
                    let qLat = p.lat + cos(w) * r * mLat, qLon = p.lon + sin(w) * r * mLon
                    guard let (g, h) = probe(qLat, qLon) else { continue }
                    if Double(h) < waldgrenze, let wa = wald, wa(qLat, qLon) { continue }
                    // nur Hänge, auf denen Schnee liegen bleibt (30 bis 55°), Felswände zählen nicht
                    if h > basis + 20 && g >= 30 && g <= 55 { treffer += 1; mDrueber = max(mDrueber, Double(g)) }
                }
            }
            if treffer >= 5 { m = max(m, mDrueber) }
            out[i] = min(m, 60)
        }
        return out
    }

    // MARK: Ebenen für die Karte

    enum Ebene: String, CaseIterable, Identifiable, Sendable {
        case steilheit, lawinengelaende
        var id: String { rawValue }
    }

    static func ebenenDatei(z: Int, x: Int, y: Int, ebene: Ebene, offline: Bool) -> URL {
        (offline ? offlineEbenen : ebenenCache).appendingPathComponent("v\(ebenenVersion)_\(ebene.rawValue)_\(z)_\(x)_\(y).png")
    }

    /// Liefert eine Kartenkachel (PNG). Zuerst Offline-Ordner, dann Zwischenspeicher, sonst neu gerechnet.
    static func ebenenKachel(z: Int, x: Int, y: Int, ebene: Ebene) async -> Data? {
        if let d = try? Data(contentsOf: ebenenDatei(z: z, x: x, y: y, ebene: ebene, offline: true)) { return d }
        let datei = ebenenDatei(z: z, x: x, y: y, ebene: ebene, offline: false)
        if let d = try? Data(contentsOf: datei) { return d }
        guard let d = await rendere(z: z, x: x, y: y, ebene: ebene) else { return nil }
        try? d.write(to: datei, options: .atomic)
        return d
    }

    /// Rechnet eine 256-px-Kachel der Ebene. Läuft außerhalb des Actors, also parallel auf allen Kernen.
    static func rendere(z: Int, x: Int, y: Int, ebene: Ebene) async -> Data? {
        let qz = quellZoom
        // Quellpixel je Ausgabepixel
        let s = pow(2.0, Double(qz - z)) * Double(n) / 256
        let gx0 = Double(x * 256) * s, gy0 = Double(y * 256) * s
        let sx0 = Int(gx0) / n, sy0 = Int(gy0) / n
        let sx1 = Int(gx0 + 256 * s - 0.001) / n, sy1 = Int(gy0 + 256 * s - 0.001) / n
        var raster: [Schluessel: [UInt8]] = [:]
        await withTaskGroup(of: (Schluessel, [UInt8]?).self) { g in
            for sy in sy0...sy1 {
                for sx in sx0...sx1 {
                    let k = Schluessel(z: qz, x: sx, y: sy)
                    g.addTask { (k, await Gelaende.shared.neigungsRaster(k)) }
                }
            }
            for await (k, r) in g { if let r = r { raster[k] = r } }
        }
        if raster.isEmpty || Task.isCancelled { return nil }
        func wertMax(_ gx: Double, _ gy: Double) -> Float {
            // größte Neigung im Block, damit steile Rinnen beim Rauszoomen sichtbar bleiben
            let schritt = max(1.0, s / 3)
            var m: Float = 0
            var yy = gy
            while yy < gy + s {
                var xx = gx
                while xx < gx + s {
                    let k = Schluessel(z: qz, x: Int(xx) / n, y: Int(yy) / n)
                    if let r = raster[k] {
                        let px = Int(xx) - k.x * n, py = Int(yy) - k.y * n
                        m = max(m, Float(r[py * n + px]))
                    }
                    xx += schritt
                }
                yy += schritt
            }
            return m / 4
        }
        func wertFein(_ gx: Double, _ gy: Double) -> Float {
            let k = Schluessel(z: qz, x: Int(gx) / n, y: Int(gy) / n)
            guard let r = raster[k] else { return 0 }
            return bilinear(r, gx - Double(k.x * n), gy - Double(k.y * n)) / 4
        }
        var px = [UInt8](repeating: 0, count: 256 * 256 * 4)
        var leer = true
        for yy in 0..<256 {
            for xx in 0..<256 {
                let g: Float
                if s > 1.01 {
                    g = wertMax(gx0 + Double(xx) * s, gy0 + Double(yy) * s)
                } else {
                    g = wertFein(gx0 + (Double(xx) + 0.5) * s - 0.5, gy0 + (Double(yy) + 0.5) * s - 0.5)
                }
                var r = 0, gr = 0, b = 0, a = 0
                switch ebene {
                case .steilheit:
                    switch Risiko.neigungsKlasse(Double(g)) {
                    case 1: (r, gr, b, a) = (255, 214, 10, 125)
                    case 2: (r, gr, b, a) = (255, 159, 10, 145)
                    case 3: (r, gr, b, a) = (255, 69, 58, 155)
                    case 4: (r, gr, b, a) = (191, 90, 242, 165)
                    default: break
                    }
                case .lawinengelaende:
                    if g >= 30 {
                        let schraffur = ((xx + yy) % 10) < 3
                        (r, gr, b, a) = (255, 59, 48, schraffur ? 200 : 70)
                    }
                }
                if a > 0 {
                    leer = false
                    let o = (yy * 256 + xx) * 4
                    px[o] = UInt8(r * a / 255)
                    px[o + 1] = UInt8(gr * a / 255)
                    px[o + 2] = UInt8(b * a / 255)
                    px[o + 3] = UInt8(a)
                }
            }
        }
        return leer ? leerePNG : png(px)
    }

    static func png(_ px: [UInt8]) -> Data? {
        var daten = px
        guard let ctx = CGContext(data: &daten, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 256 * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let img = ctx.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    static let leerePNG: Data = png([UInt8](repeating: 0, count: 256 * 256 * 4)) ?? Data()

    /// Zwischenspeicher der gerechneten Ebenen leeren.
    static func ebenenCacheLeeren() {
        try? FileManager.default.removeItem(at: ebenenCache)
        try? FileManager.default.removeItem(at: cacheOrdner)
    }
}

/// Kachel-Ebene für MKMapView, gerechnet auf dem iPhone aus dem Geländemodell.
final class GelaendeEbene: MKTileOverlay {
    let ebene: Gelaende.Ebene

    init(_ ebene: Gelaende.Ebene) {
        self.ebene = ebene
        super.init(urlTemplate: nil)
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 13
        maximumZ = 19
        canReplaceMapContent = false
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let e = ebene
        let (z, x, y) = (path.z, path.x, path.y)
        Task.detached(priority: .userInitiated) {
            let d = await Gelaende.ebenenKachel(z: z, x: x, y: y, ebene: e)
            result(d ?? Gelaende.leerePNG, nil)
        }
    }
}
