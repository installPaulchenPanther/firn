import Foundation

/// Bergwetter nach Höhe von Open-Meteo (offen, ohne Schlüssel).
struct Wetter: Codable {
    struct Stuendlich: Codable {
        let time: [String]
        let temperature_2m: [Double?]
        let snowfall: [Double?]
        let wind_speed_10m: [Double?]
        let wind_gusts_10m: [Double?]
        let wind_direction_10m: [Double?]
        let freezing_level_height: [Double?]
        let cloud_cover: [Double?]
    }
    struct Taeglich: Codable {
        let time: [String]
        let snowfall_sum: [Double?]
        let temperature_2m_max: [Double?]
        let temperature_2m_min: [Double?]
        let wind_speed_10m_max: [Double?]
    }
    let elevation: Double?
    let hourly: Stuendlich
    let daily: Taeglich
}

struct WetterJetzt {
    let temperatur: Double?
    let wind: Double?
    let boeen: Double?
    let windRichtung: Double?
    let nullgrad: Double?
    let wolken: Double?
    let neuschnee24h: Double
}

enum WetterDienst {
    static func laden(lat: Double, lon: Double, hoehe: Double) async throws -> Wetter {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", lat)),
            .init(name: "longitude", value: String(format: "%.4f", lon)),
            .init(name: "elevation", value: String(format: "%.0f", hoehe)),
            .init(name: "hourly", value: "temperature_2m,snowfall,wind_speed_10m,wind_gusts_10m,wind_direction_10m,freezing_level_height,cloud_cover"),
            .init(name: "daily", value: "snowfall_sum,temperature_2m_max,temperature_2m_min,wind_speed_10m_max"),
            .init(name: "timezone", value: "Europe/Vienna"),
            .init(name: "forecast_days", value: "3"),
            .init(name: "past_days", value: "1"),
        ]
        let (d, r) = try await URLSession.shared.data(from: c.url!)
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Wetter.self, from: d)
    }

    /// Wind der letzten 24 Stunden (km/h, Richtung woher)
    static func wind24h(_ w: Wetter) -> [(tempo: Double, richtung: Double)] {
        let idx = stunde(w)
        guard idx < w.hourly.wind_speed_10m.count, idx < w.hourly.wind_direction_10m.count else { return [] }
        return (max(0, idx - 23)...idx).compactMap { i in
            guard let t = w.hourly.wind_speed_10m[i], let r = w.hourly.wind_direction_10m[i] else { return nil }
            return (tempo: t, richtung: r)
        }
    }

    /// Index der laufenden Stunde
    private static func stunde(_ w: Wetter) -> Int {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Vienna")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let jetzt = Date()
        var idx = 0
        for (i, t) in w.hourly.time.enumerated() {
            if let d = f.date(from: t), d <= jetzt { idx = i }
        }
        return idx
    }

    static func jetzt(_ w: Wetter) -> WetterJetzt {
        let idx = stunde(w)
        let von = max(0, idx - 23)
        let neu = w.hourly.snowfall[von...idx].compactMap { $0 }.reduce(0, +)
        return WetterJetzt(temperatur: w.hourly.temperature_2m[idx], wind: w.hourly.wind_speed_10m[idx],
                           boeen: w.hourly.wind_gusts_10m[idx], windRichtung: w.hourly.wind_direction_10m[idx],
                           nullgrad: w.hourly.freezing_level_height[idx], wolken: w.hourly.cloud_cover[idx],
                           neuschnee24h: neu)
    }
}
