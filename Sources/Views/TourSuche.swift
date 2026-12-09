import SwiftUI

/// Suche auf der Karte: Tour tippen, die Karte fliegt hin und öffnet die Vorschau.
struct TourSuche: View {
    let touren: [Tour]
    var titel = "Tour suchen"
    let gewaehlt: (Tour) -> Void
    @State private var text = ""
    @FocusState private var fokus: Bool
    @Environment(\.dismiss) private var schliessen

    private var treffer: [Tour] {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return touren }
        return touren.filter { $0.passt(zu: t) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(treffer) { t in
                    Button { gewaehlt(t) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                            Text([t.gebirge, t.beschreibung?.ausgangspunkt, "\(t.hoehenmeterAnzeige) hm"].compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
                if treffer.isEmpty {
                    Text("Keine Tour gefunden. Versuche den Gipfel, das Gebirge oder den Talort.")
                        .font(.system(size: 14)).foregroundStyle(Theme.textMuted)
                        .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(titel)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Gipfel, Tour, Gebirge, Talort")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fertig") { schliessen() } } }
        }
    }
}
