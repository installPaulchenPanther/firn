import Foundation
import Security

/// Legt GPX-Tracks als geheimen Gist auf GitHub ab, damit Skitourenguru sie über
/// https://www.skitourenguru.com/?gpxurl=<Rohadresse> direkt laden kann.
/// Geheim heißt: nicht gelistet, aber jeder mit der Adresse kann den Track sehen.
/// Der GitHub-Schlüssel (nur Recht "gist") liegt im Schlüsselbund des iPhones.
enum GistDienst {
    private static let dienst = "com.firn.skitouren.github"
    private static let konto = "gist-token"
    private static let zuordnungKey = "gist.zuordnung"   // Tour-ID -> [gistID, rawURL, Track-Prüfsumme]

    // MARK: Schlüsselbund

    static var hatSchluessel: Bool { schluessel() != nil }

    static func schluessel() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: dienst,
                                kSecAttrAccount as String: konto, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var r: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    @discardableResult
    static func speichern(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        loeschenSchluessel()
        guard !t.isEmpty else { return false }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: dienst,
                                kSecAttrAccount as String: konto, kSecValueData as String: Data(t.utf8),
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func loeschenSchluessel() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: dienst, kSecAttrAccount as String: konto]
        SecItemDelete(q as CFDictionary)
    }

    // MARK: GitHub

    enum Fehler: LocalizedError {
        case keinSchluessel, abgelehnt(Int), antwort
        var errorDescription: String? {
            switch self {
            case .keinSchluessel: return "Kein GitHub-Schlüssel hinterlegt (Mehr > Skitourenguru)."
            case .abgelehnt(let c): return c == 401 || c == 403 ? "GitHub lehnt den Schlüssel ab. Er braucht das Recht „gist“." : "GitHub antwortet mit Fehler \(c)."
            case .antwort: return "Die Antwort von GitHub war unerwartet."
            }
        }
    }

    private static func anfrage(_ pfad: String, methode: String, body: Data? = nil) throws -> URLRequest {
        guard let s = schluessel() else { throw Fehler.keinSchluessel }
        var r = URLRequest(url: URL(string: "https://api.github.com" + pfad)!)
        r.httpMethod = methode
        r.setValue("Bearer \(s)", forHTTPHeaderField: "Authorization")
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let b = body { r.httpBody = b; r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        r.timeoutInterval = 30
        return r
    }

    /// Prüft den Schlüssel mit einer kleinen Abfrage der eigenen Gists.
    static func pruefen() async throws {
        let (_, a) = try await URLSession.shared.data(for: try anfrage("/gists?per_page=1", methode: "GET"))
        let c = (a as? HTTPURLResponse)?.statusCode ?? 0
        guard c == 200 else { throw Fehler.abgelehnt(c) }
    }

    private static var zuordnung: [String: [String]] {
        get { (UserDefaults.standard.dictionary(forKey: zuordnungKey) as? [String: [String]]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: zuordnungKey) }
    }

    static var anzahl: Int { zuordnung.count }

    /// Legt den Track als geheimen Gist ab (oder nimmt den schon vorhandenen) und gibt den Skitourenguru-Link zurück.
    static func skitourenguruLink(_ tour: Tour) async throws -> URL {
        let gpx = GPXExport.text(tour, mitPunkten: false)
        // stabile Prüfsumme (FNV-1a), hashValue ändert sich bei jedem App-Start
        var h: UInt64 = 0xcbf29ce484222325
        for b in gpx.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        let pruef = String(h, radix: 16)
        let raw: String
        if let v = zuordnung[tour.id], v.count == 3, v[2] == pruef {
            raw = v[1]
        } else {
            let name = GPXExport.dateiname(tour)
            let body = try JSONSerialization.data(withJSONObject: [
                "description": "Firn: \(tour.name) (für Skitourenguru)",
                "public": false,
                "files": [name: ["content": gpx]],
            ])
            let (d, a) = try await URLSession.shared.data(for: try anfrage("/gists", methode: "POST", body: body))
            let c = (a as? HTTPURLResponse)?.statusCode ?? 0
            guard c == 201 else { throw Fehler.abgelehnt(c) }
            guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let id = j["id"] as? String,
                  let files = j["files"] as? [String: Any],
                  let f = files.values.first as? [String: Any],
                  let r = f["raw_url"] as? String else { throw Fehler.antwort }
            raw = r
            var z = zuordnung
            z[tour.id] = [id, r, pruef]
            zuordnung = z
        }
        var k = URLComponents(string: "https://www.skitourenguru.com/")!
        k.queryItems = [URLQueryItem(name: "gpxurl", value: raw)]
        // '&' und '=' der Rohadresse sicher kodieren
        k.percentEncodedQuery = k.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let u = k.url else { throw Fehler.antwort }
        return u
    }

    /// Löscht alle von Firn angelegten Gists auf GitHub.
    static func alleLoeschen() async -> Int {
        var geloescht = 0
        var z = zuordnung
        for (tour, v) in z {
            guard let id = v.first, let r = try? anfrage("/gists/\(id)", methode: "DELETE") else { continue }
            if let (_, a) = try? await URLSession.shared.data(for: r), [204, 404].contains((a as? HTTPURLResponse)?.statusCode ?? 0) {
                z[tour] = nil
                geloescht += 1
            }
        }
        zuordnung = z
        return geloescht
    }
}
