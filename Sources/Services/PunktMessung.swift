import Foundation

/// Werte an einem einzelnen Punkt, sparsam gerechnet.
extension Gelaende {
    /// Höhe, Neigung und Hangrichtung nur aus einem kleinen Ausschnitt (14 mal 14 Pixel) um den Punkt.
    /// Gleiches Verfahren wie `rechneNeigung`, aber höchstens eine Kachel gleichzeitig im Speicher:
    /// Widgets dürfen nur rund 30 MB belegen.
    static func punktSparsam(lat: Double, lon: Double) async -> (hoehe: Double, grad: Double, exposition: Double)? {
        let z = quellZoom, rand = 6, w = 2 * rand + 2
        let (px, py) = pixel(lat, lon, z: z)
        let bx = Int((px - 0.5).rounded(.down)), by = Int((py - 0.5).rounded(.down))
        let fx = px - 0.5 - Double(bx), fy = py - 0.5 - Double(by)
        var h = [Double](repeating: .nan, count: w * w)
        let links = bx - rand, oben = by - rand
        for ty in (oben / n)...((oben + w - 1) / n) {
            for tx in (links / n)...((links + w - 1) / n) {
                guard let k = await ladeHoehen(Schluessel(z: z, x: tx, y: ty)) else { continue }
                for y in 0..<w {
                    for x in 0..<w where (links + x) / n == tx && (oben + y) / n == ty {
                        h[y * w + x] = Double(k[(oben + y - ty * n) * n + (links + x - tx * n)])
                    }
                }
            }
        }
        if h.contains(where: \.isNaN) { return nil }
        // dreimal Binomialfilter, der Rand schrumpft je Durchgang um einen Pixel
        var s = h
        for d in 1...3 {
            let q = s
            for y in d..<(w - d) {
                for x in d..<(w - d) {
                    let o = y * w + x
                    let a = q[o - w - 1] + 2 * q[o - w] + q[o - w + 1]
                    let b = 2 * q[o - 1] + 4 * q[o] + 2 * q[o + 1]
                    let c = q[o + w - 1] + 2 * q[o + w] + q[o + w + 1]
                    s[o] = (a + b + c) / 16
                }
            }
        }
        let zelle = 40075016.686 * cos(lat * .pi / 180) / (Double(n) * pow(2.0, Double(z)))
        func umfeld(_ r: [Double], _ x: Int, _ y: Int) -> [Double] {
            var v: [Double] = []
            for dy in -1...1 { for dx in -1...1 { v.append(r[(y + dy * 3) * w + x + dx * 3]) } }
            return v
        }
        func misch(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
            (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy
        }
        let m = rand
        func grad(_ x: Int, _ y: Int) -> Double { horn(umfeld(s, x, y), zelle: zelle * 3).grad }
        let g = misch(grad(m, m), grad(m + 1, m), grad(m, m + 1), grad(m + 1, m + 1))
        let hoehe = misch(h[m * w + m], h[m * w + m + 1], h[(m + 1) * w + m], h[(m + 1) * w + m + 1])
        let u00 = umfeld(h, m, m), u10 = umfeld(h, m + 1, m), u01 = umfeld(h, m, m + 1), u11 = umfeld(h, m + 1, m + 1)
        let u = (0..<9).map { misch(u00[$0], u10[$0], u01[$0], u11[$0]) }
        return (hoehe, g, horn(u, zelle: zelle * 3).exposition)
    }

    struct HangDarueber: Equatable, Sendable { let grad: Double; let abstand: Double }

    /// Steilster Hang (30 bis 55°) oberhalb des Punkts, von dem es ohne Gegenanstieg zum Punkt hinuntergeht.
    /// Nur eine Aussage über die Steilheit, keine Auslaufberechnung.
    func hangDarueber(lat: Double, lon: Double, radius: Double = 400) async -> HangDarueber? {
        let z = Self.quellZoom
        let mLat = 1 / 111_000.0, mLon = 1 / (111_000.0 * cos(lat * .pi / 180))
        var raster: [Schluessel: [UInt8]] = [:], hoehenR: [Schluessel: [Float]] = [:]
        for dy in [-1.0, 0, 1] {
            for dx in [-1.0, 0, 1] {
                let (px, py) = Self.pixel(lat + dy * radius * mLat, lon + dx * radius * mLon, z: z)
                let k = Schluessel(z: z, x: Int(px) / Self.n, y: Int(py) / Self.n)
                if raster[k] == nil { raster[k] = await neigungsRaster(k) }
                if hoehenR[k] == nil { hoehenR[k] = await hoehenKachel(k) }
            }
        }
        func probe(_ r: Double, _ w: Double) -> (g: Double, h: Double)? {
            let (px, py) = Self.pixel(lat + cos(w) * r * mLat, lon + sin(w) * r * mLon, z: z)
            let k = Schluessel(z: z, x: Int(px) / Self.n, y: Int(py) / Self.n)
            guard let ra = raster[k], let ho = hoehenR[k] else { return nil }
            let lx = px - Double(k.x * Self.n) - 0.5, ly = py - Double(k.y * Self.n) - 0.5
            return (Double(Self.bilinear(ra, lx, ly)) / 4, Double(Self.bilinear(ho, lx, ly)))
        }
        guard let basis = probe(0, 0)?.h else { return nil }
        var treffer: [(g: Double, r: Double)] = []
        for i in 0..<48 {
            let w = Double(i) / 48 * 2 * .pi
            var vorher = basis
            for r in stride(from: 25.0, through: radius, by: 25) {
                guard let p = probe(r, w) else { break }
                if p.h < vorher - 5 { break }   // Gegenanstieg: von dort läuft nichts mehr hierher
                vorher = max(vorher, p.h)
                if p.h > basis + 20, p.g >= 30, p.g <= 55 { treffer.append((p.g, r)) }
            }
        }
        guard treffer.count >= 5 else { return nil }
        // zweitsteilster Zehntelwert statt Höchstwert, damit einzelne Felsstufen nicht zählen
        let g = treffer.map(\.g).sorted()[Int(Double(treffer.count - 1) * 0.9)]
        return HangDarueber(grad: g, abstand: treffer.map(\.r).min() ?? 0)
    }
}
