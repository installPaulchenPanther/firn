import SwiftUI

/// Abschnitt "Wann fahren?" auf der Tourseite (Regeln in Core/Saison.swift)
struct WannFahrenKarte: View {
    let tour: Tour
    let bulletin: Bulletin?

    var body: some View {
        let w = Saison.bewerte(tour, bulletin: bulletin)
        Flaeche {
            VStack(alignment: .leading, spacing: 10) {
                Ueberschrift("Wann fahren?")
                Label(w.zeit, systemImage: "calendar")
                    .font(.system(size: 16, weight: .semibold))
                ForEach(Array(w.gruende.enumerated()), id: \.offset) { _, g in
                    punkt(g)
                }
                if !w.heute.isEmpty {
                    Text("Heute").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent).padding(.top, 2)
                    ForEach(Array(w.heute.enumerated()), id: \.offset) { _, g in
                        punkt(g)
                    }
                }
                Text("Faustregeln aus Steilheit, Exposition, Höhe und Geländeform. Sie ersetzen nicht den Bericht und den Blick vor Ort.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
            }
        }
    }

    private func punkt(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(Theme.textMuted).frame(width: 5, height: 5).offset(y: -2)
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(Theme.text.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
