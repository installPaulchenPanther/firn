import Foundation
import MapKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Neigungskarte des Landes Kärnten (KAGIS, Dienst "Geländehöhe", Ebene "Neigungskarte", aus dem Laserscan).
/// Klassen in Prozent: 60–80 % (31–39°) orange, 80–100 % (39–45°) rot, über 100 % (über 45°) violett.
/// Firn zeigt nur diese drei steilen Klassen, flachere Klassen werden durchsichtig. Nur private Nutzung.
enum Kagis {
    static let dienst = "https://gis.ktn.gv.at/webgisapi/rest/services/ags_gelaende/getmap"
    /// Grobe Grenzen von Kärnten, außerhalb wird nichts abgefragt
    static let nord = 47.15, sued = 46.35, west = 12.6, ost = 15.1

    static func datei(z: Int, x: Int, y: Int, offline: Bool) -> URL {
        let basis = offline ? Offline.basis : FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return Gelaende.ordner(basis, "kagis_neigung").appendingPathComponent("\(z)_\(x)_\(y).png")
    }

    static func mercator(z: Int, x: Int, y: Int) -> (Double, Double, Double, Double) {
        let welt = 20037508.342789244
        let groesse = 2 * welt / pow(2.0, Double(z))
        let x0 = -welt + Double(x) * groesse
        let y1 = welt - Double(y) * groesse
        return (x0, y1 - groesse, x0 + groesse, y1)
    }

    static func kachel(z: Int, x: Int, y: Int) async -> Data? {
        if let d = try? Data(contentsOf: datei(z: z, x: x, y: y, offline: true)) { return d }
        let cache = datei(z: z, x: x, y: y, offline: false)
        if let d = try? Data(contentsOf: cache) { return d }
        let lonW = Gelaende.laenge(z: z, x: Double(x)), lonO = Gelaende.laenge(z: z, x: Double(x + 1))
        let latN = Gelaende.breite(z: z, y: Double(y)), latS = Gelaende.breite(z: z, y: Double(y + 1))
        if lonO < west || lonW > ost || latS > nord || latN < sued { return Gelaende.leerePNG }
        let (a, b, c, d) = mercator(z: z, x: x, y: y)
        let px = 512
        let aufloesung = (c - a) / Double(px)
        let massstab = Int(aufloesung / 0.00028 * cos(((latN + latS) / 2) * .pi / 180))
        var k = URLComponents(string: dienst)!
        k.queryItems = [
            .init(name: "f", value: "bin"),
            .init(name: "width", value: "\(px)"), .init(name: "height", value: "\(px)"),
            .init(name: "bbox", value: String(format: "%.2f,%.2f,%.2f,%.2f", a, b, c, d)),
            .init(name: "layers", value: "3"), .init(name: "crs", value: "3857"),
            .init(name: "scale", value: "\(min(massstab, 70000))"),
        ]
        guard let url = k.url,
              let (roh, r) = try? await URLSession.shared.data(from: url),
              (r as? HTTPURLResponse)?.statusCode == 200,
              let bild = umfaerben(roh) else { return nil }
        try? bild.write(to: cache, options: .atomic)
        return bild
    }

    /// Nur die Klassen ab 60 % behalten, mit eigener Deckkraft.
    static func umfaerben(_ daten: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(daten as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 0, to: px.count, by: 4) {
            let (r, g, b, a) = (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]), Int(px[i + 3]))
            var neu: (Int, Int, Int, Int) = (0, 0, 0, 0)
            if a > 200 {
                if r > 240 && abs(g - 200) < 20 && b < 130 { neu = (255, 159, 10, 140) }        // 60–80 %
                else if r > 240 && abs(g - 100) < 20 && b < 130 { neu = (255, 59, 48, 155) }    // 80–100 %
                else if r > 200 && g < 130 && b > 230 { neu = (191, 90, 242, 165) }             // über 100 %
            }
            px[i] = UInt8(neu.0 * neu.3 / 255); px[i + 1] = UInt8(neu.1 * neu.3 / 255)
            px[i + 2] = UInt8(neu.2 * neu.3 / 255); px[i + 3] = UInt8(neu.3)
        }
        guard let ctx2 = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let aus = ctx2.makeImage() else { return nil }
        let out = NSMutableData()
        guard let ziel = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(ziel, aus, nil)
        return CGImageDestinationFinalize(ziel) ? out as Data : nil
    }
}

final class KagisEbene: MKTileOverlay {
    init() {
        super.init(urlTemplate: nil)
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 13
        maximumZ = 18
        canReplaceMapContent = false
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let (z, x, y) = (path.z, path.x, path.y)
        Task.detached(priority: .userInitiated) {
            result(await Kagis.kachel(z: z, x: x, y: y) ?? Gelaende.leerePNG, nil)
        }
    }
}
