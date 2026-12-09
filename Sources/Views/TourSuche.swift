import SwiftUI
import CoreLocation

/// Liste von Touren (Suche, Touren in der Nähe, Touren am selben Start oder Gipfel).
/// Jede Zeile hat einen Rahmen und ein Symbol in der Farbe der Schwierigkeit wie die Stecknadeln auf der Karte.
struct TourSuche: View {
    let touren: [Tour]
    var titel = "Tour suchen"
    var bezug: CLLocationCoordinate2D? = nil
    let gewaehlt: (Tour) -> Void
    @State private var text = ""
    @Environment(\.dismiss) private var schliessen

    private var treffer: [Tour] {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return touren }
        return touren.filter { $0.passt(zu: t) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    SchwierigkeitsLegende().padding(.bottom, 4)
                    ForEach(treffer) { t in
                        Button { gewaehlt(t) } label: { zeile(t) }
                            .buttonStyle(.plain)
                    }
                    if treffer.isEmpty {
                        Text("Keine Tour gefunden. Versuche den Gipfel, das Gebirge oder den Talort.")
                            .font(.system(size: 14)).foregroundStyle(Theme.textMuted).padding(.top, 20)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
            .background(Theme.bg)
            .navigationTitle(titel)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Gipfel, Tour, Gebirge, Talort")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fertig") { schliessen() } } }
        }
    }

    private func zeile(_ t: Tour) -> some View {
        let farbe = Theme.schwierigkeit(t.schwierigkeitsKlasse)
        return HStack(spacing: 12) {
            ZStack {
                Circle().fill(Theme.bg)
                Circle().strokeBorder(farbe, lineWidth: 3)
                Image(systemName: t.eigener == true ? "person.fill" : "figure.skiing.crosscountry")
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(t.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(2)
                Text([Tour.klassenNamen[max(0, min(5, t.schwierigkeitsKlasse))] + (t.bewertung.map { " (\($0))" } ?? ""),
                      "\(t.hoehenmeterAnzeige) hm", t.gebirge].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 13)).foregroundStyle(Theme.textMuted).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let b = bezug {
                Text(Geo.meterText(Geo.distanz(b.latitude, b.longitude, t.startLat, t.startLon)))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.textMuted)
            }
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous).strokeBorder(farbe, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }
}

/// Farben der Schwierigkeit nach bergsteigen.com, wie auf der Karte
struct SchwierigkeitsLegende: View {
    var body: some View {
        HStack(spacing: 10) {
            ForEach(1...5, id: \.self) { k in
                HStack(spacing: 4) {
                    Circle().strokeBorder(Theme.schwierigkeit(k), lineWidth: 2.5).frame(width: 11, height: 11)
                    Text(["", "1–1-2", "2", "2-3–3", "3-4–4", "ab 4-5"][k]).font(.system(size: 11, weight: .semibold))
                }
            }
        }
        .foregroundStyle(Theme.textMuted)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
