import Foundation
import CoreGraphics
import ImageIO
import MapKit
import UniformTypeIdentifiers

/// Geländemodell aus den offenen AWS Terrain Tiles (Terrarium-Kodierung).
/// Liefert Höhe und Hangneigung für Punkte und rendert die Steilheits- und Lawinengelände-Ebenen.
actor Gelaende {
    static let shared = Gelaende()
    static let quellZoom = 14

    private struct Schluessel: Hashable { let z: Int; let x: Int; let y: Int }
    private var speicher: [Schluessel: [Float]] = [:]
    private var reihenfolge: [Schluessel] = []
    private let maxKacheln = 90

    private var ordner: URL {
        let o = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("gelaende", isDirectory: true)
        try? FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        return o
    }

    // MARK: Kacheln

    private func kachel(_ z: Int, _ x: Int, _ y: Int) async -> [Float]? {
        let k = Schluessel(z: z, x: x, y: y)
        if let h = speicher[k] { return h }
        let datei = ordner.appendingPathComponent("\(z)_\(x)_\(y).png")
        var daten = try? Data(contentsOf: datei)
        if daten == nil, let url = URL(string: "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/\(z)/\(x)/\(y).png") {
            if let (d, r) = try? await URLSession.shared.data(from: url), (r as? HTTPURLResponse)?.statusCode == 200 {
                daten = d
                try? d.write(to: datei, options: .atomic)
            }
        }
        guard let d = daten, let h = Self.dekodiere(d) else { return nil }
        speicher[k] = h
        reihenfolge.append(k)
        if reihenfolge.count > maxKacheln {
            let alt = reihenfolge.removeFirst()
            speicher[alt] = nil
        }
        return h
    }

    /// Terrarium-PNG roh auslesen (ohne Farbumrechnung, sonst stimmen die Höhen nicht).
    static func dekodiere(_ data: Data) -> [Float]? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let cf = img.dataProvider?.data,
              let ptr = CFDataGetBytePtr(cf) else { return nil }
        let w = img.width, h = img.height
        let bpp = img.bitsPerPixel / 8
        let bpr = img.bytesPerRow
        guard w == 256, h == 256, bpp >= 3 else { return nil }
        var out = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let o = y * bpr + x * bpp
                out[y * w + x] = Float(ptr[o]) * 256 + Float(ptr[o + 1]) + Float(ptr[o + 2]) / 256 - 32768
            }
        }
        return out
    }

    // MARK: Punktabfragen

    static func pixel(_ lat: Double, _ lon: Double, z: Int) -> (Double, Double) {
        let n = pow(2.0, Double(z)) * 256
        let x = (lon + 180) / 360 * n
        let r = lat * .pi / 180
        let y = (1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * n
        return (x, y)
    }

    private func wert(_ gx: Int, _ gy: Int, z: Int) async -> Float? {
        guard let t = await kachel(z, gx >> 8, gy >> 8) else { return nil }
        return t[(gy & 255) * 256 + (gx & 255)]
    }

    func hoehe(lat: Double, lon: Double) async -> Double? {
        let z = Self.quellZoom
        let (px, py) = Self.pixel(lat, lon, z: z)
        let x0 = Int(px), y0 = Int(py)
        let fx = px - Double(x0), fy = py - Double(y0)
        guard let a = await wert(x0, y0, z: z), let b = await wert(x0 + 1, y0, z: z),
              let c = await wert(x0, y0 + 1, z: z), let d = await wert(x0 + 1, y0 + 1, z: z) else { return nil }
        let oben = Double(a) * (1 - fx) + Double(b) * fx
        let unten = Double(c) * (1 - fx) + Double(d) * fx
        return oben * (1 - fy) + unten * fy
    }

    /// Hangneigung (Grad) und Exposition (Grad, 0 = Nord) nach Horn über 3x3 Pixel.
    func neigung(lat: Double, lon: Double) async -> (grad: Double, exposition: Double)? {
        let z = Self.quellZoom
        let (px, py) = Self.pixel(lat, lon, z: z)
        let x = Int(px.rounded()), y = Int(py.rounded())
        var v = [Double](repeating: 0, count: 9)
        var i = 0
        for dy in -1...1 {
            for dx in -1...1 {
                guard let w = await wert(x + dx, y + dy, z: z) else { return nil }
                v[i] = Double(w); i += 1
            }
        }
        let zelle = 156543.03392 * cos(lat * .pi / 180) / pow(2.0, Double(z))
        return Self.horn(v, zelle: zelle)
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

    // MARK: Ebenen für die Karte

    enum Ebene: String, CaseIterable, Identifiable {
        case steilheit, lawinengelaende
        var id: String { rawValue }
    }

    private var neigungsCache: [Schluessel: [Float]] = [:]
    private var neigungsReihenfolge: [Schluessel] = []

    private func neigungsRaster(_ z: Int, _ x: Int, _ y: Int) async -> [Float]? {
        let k = Schluessel(z: z, x: x, y: y)
        if let n = neigungsCache[k] { return n }
        guard let h = await kachel(z, x, y) else { return nil }
        let lat = Self.breite(z: z, y: Double(y) + 0.5)
        let zelle = 156543.03392 * cos(lat * .pi / 180) / pow(2.0, Double(z))
        var out = [Float](repeating: 0, count: 256 * 256)
        func at(_ xx: Int, _ yy: Int) -> Double { Double(h[min(255, max(0, yy)) * 256 + min(255, max(0, xx))]) }
        for yy in 0..<256 {
            for xx in 0..<256 {
                let v = [at(xx - 1, yy - 1), at(xx, yy - 1), at(xx + 1, yy - 1),
                         at(xx - 1, yy), 0, at(xx + 1, yy),
                         at(xx - 1, yy + 1), at(xx, yy + 1), at(xx + 1, yy + 1)]
                out[yy * 256 + xx] = Float(Self.horn(v, zelle: zelle).grad)
            }
        }
        neigungsCache[k] = out
        neigungsReihenfolge.append(k)
        if neigungsReihenfolge.count > 80 { neigungsCache[neigungsReihenfolge.removeFirst()] = nil }
        return out
    }

    static func breite(z: Int, y: Double) -> Double {
        let n = .pi - 2 * .pi * y / pow(2.0, Double(z))
        return atan(sinh(n)) * 180 / .pi
    }

    /// Rendert eine Kartenkachel (PNG) für die gewünschte Ebene.
    func ebenenKachel(z: Int, x: Int, y: Int, ebene: Ebene) async -> Data? {
        let qz = Self.quellZoom
        // Neigung immer aus den feinsten Kacheln (Zoom 14), damit Hänge beim Rauszoomen nicht flacher wirken
        var raster: [Int: [Float]] = [:]   // Schlüssel: dx * 64 + dy
        let teiler = z < qz ? (1 << (qz - z)) : 1      // Quellkacheln je Achse
        let faktor = z > qz ? (1 << (z - qz)) : 1      // Vergrößerung über Zoom 14
        let bx = z < qz ? x * teiler : x / faktor
        let by = z < qz ? y * teiler : y / faktor
        for dx in 0..<teiler {
            for dy in 0..<teiler {
                guard let n = await neigungsRaster(qz, bx + dx, by + dy) else { return nil }
                raster[dx * 64 + dy] = n
            }
        }
        let ox = z > qz ? (x % faktor) * 256 / faktor : 0
        let oy = z > qz ? (y % faktor) * 256 / faktor : 0
        var px = [UInt8](repeating: 0, count: 256 * 256 * 4)
        for yy in 0..<256 {
            for xx in 0..<256 {
                let g: Double
                if z < qz {
                    // größte Neigung im Block, damit steile Rinnen sichtbar bleiben
                    let gx = xx * teiler, gy = yy * teiler
                    var m: Float = 0
                    var sy = gy
                    while sy < gy + teiler {
                        var sx = gx
                        while sx < gx + teiler {
                            if let n = raster[(sx >> 8) * 64 + (sy >> 8)] { m = max(m, n[(sy & 255) * 256 + (sx & 255)]) }
                            sx += max(1, teiler / 2)
                        }
                        sy += max(1, teiler / 2)
                    }
                    g = Double(m)
                } else {
                    let n = raster[0]!
                    g = Double(n[(oy + yy / faktor) * 256 + ox + xx / faktor])
                }
                let o = (yy * 256 + xx) * 4
                var r: UInt8 = 0, gr: UInt8 = 0, b: UInt8 = 0, a: UInt8 = 0
                switch ebene {
                case .steilheit:
                    switch Risiko.neigungsKlasse(g) {
                    case 1: (r, gr, b, a) = (255, 214, 10, 120)
                    case 2: (r, gr, b, a) = (255, 159, 10, 140)
                    case 3: (r, gr, b, a) = (255, 69, 58, 150)
                    case 4: (r, gr, b, a) = (191, 90, 242, 160)
                    default: break
                    }
                case .lawinengelaende:
                    if g >= 30 {
                        let schraffur = ((xx + yy) % 10) < 3
                        (r, gr, b, a) = (255, 59, 48, schraffur ? 200 : 70)
                    }
                }
                // vormultipliziertes Alpha
                px[o] = UInt8(Int(r) * Int(a) / 255)
                px[o + 1] = UInt8(Int(gr) * Int(a) / 255)
                px[o + 2] = UInt8(Int(b) * Int(a) / 255)
                px[o + 3] = a
            }
        }
        return Self.png(px)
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
}

/// Kachel-Ebene für MKMapView, gerechnet auf dem iPhone aus dem Geländemodell.
final class GelaendeEbene: MKTileOverlay {
    let ebene: Gelaende.Ebene

    init(_ ebene: Gelaende.Ebene) {
        self.ebene = ebene
        super.init(urlTemplate: nil)
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 12
        maximumZ = 18
        canReplaceMapContent = false
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let e = ebene
        Task {
            let d = await Gelaende.shared.ebenenKachel(z: path.z, x: path.x, y: path.y, ebene: e)
            result(d ?? Gelaende.leer, nil)
        }
    }
}

extension Gelaende {
    static let leer: Data = png([UInt8](repeating: 0, count: 256 * 256 * 4)) ?? Data()
}
