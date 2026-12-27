import SwiftUI

extension Lawinenwissen {
    static let app: Lawinenwissen? = {
        guard let url = Bundle.main.url(forResource: "lawinenwissen", withExtension: "json"),
              let daten = try? Data(contentsOf: url) else { return nil }
        return laden(aus: daten)
    }()
}

/// Notfall, Alarmzeichen, Lawinenprobleme und Beurteilung auf einer Seite. Funktioniert ohne Netz.
struct LawinenwissenAnsicht: View {
    let wissen: Lawinenwissen

    var body: some View {
        ScrollView {
            LawinenwissenInhalt(wissen: wissen).padding(16)
        }
        .background(Theme.bg)
        .navigationTitle("Lawinenwissen")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct LawinenwissenInhalt: View {
    let wissen: Lawinenwissen

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            notfall
            alarm
            Flaeche {
                VStack(alignment: .leading, spacing: 16) {
                    Ueberschrift("Die fünf Lawinenprobleme")
                    ForEach(wissen.probleme, id: \.self) { problem($0) }
                }
            }
            liste("Drei Arten von Lawinen", wissen.arten)
            liste("Vor jedem Hang", wissen.faktoren.punkte, einleitung: wissen.faktoren.text)
            Flaeche {
                VStack(alignment: .leading, spacing: 8) {
                    Ueberschrift("Schneeprofil")
                    Text(wissen.schneeprofil).font(.system(size: 14))
                }
            }
            Text(wissen.hinweis).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
            VStack(alignment: .leading, spacing: 8) {
                Ueberschrift("Quellen, Stand \(wissen.stand)")
                ForEach(wissen.quellen, id: \.self) { q in
                    if let url = URL(string: q.url) {
                        Link(destination: url) {
                            Text(q.titel).font(.system(size: 12)).foregroundStyle(Theme.accent).multilineTextAlignment(.leading)
                        }
                    }
                }
            }
        }
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var notfall: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 14) {
                Ueberschrift("Notfall: Lawine verschüttet jemanden", farbe: Theme.danger)
                HStack(spacing: 10) {
                    ForEach(wissen.notfall.nummern, id: \.self) { n in
                        if let url = URL(string: "tel:\(n.nummer)") {
                            Link(destination: url) {
                                Label("\(n.nummer) anrufen", systemImage: "phone.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(Theme.onAccent)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(Theme.danger, in: Capsule())
                            }
                            .accessibilityLabel("\(n.titel) \(n.nummer) anrufen")
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(wissen.notfall.nummern, id: \.self) { n in
                        Text("\(n.nummer) \(n.titel): \(n.text)").font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                    }
                }
                Text(wissen.notfall.zeit).font(.system(size: 15, weight: .semibold))
                ForEach(Array(wissen.notfall.schritte.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(i + 1)")
                            .font(.system(size: 14, weight: .bold)).monospacedDigit()
                            .foregroundStyle(Theme.danger)
                            .frame(width: 26, height: 26)
                            .background(Theme.surfaceDim, in: Circle())
                        punkt(s)
                    }
                }
            }
        }
    }

    private var alarm: some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 10) {
                Ueberschrift("Alarmzeichen", farbe: Theme.warning)
                ForEach(wissen.alarmzeichen.punkte, id: \.self) { p in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 13)).foregroundStyle(Theme.warning)
                        Text(p).font(.system(size: 15, weight: .semibold))
                    }
                }
                Text(wissen.alarmzeichen.text).font(.system(size: 14))
                Text(wissen.alarmzeichen.anstieg).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
            }
        }
    }

    private func problem(_ p: Lawinenwissen.Problem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: Lawine.symbol(p.typ)).frame(width: 22).foregroundStyle(Theme.accent)
                Text(Lawine.problemName(p.typ)).font(.system(size: 16, weight: .semibold))
                Spacer()
                Text(p.kurz)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Theme.surfaceDim, in: Capsule())
            }
            zeile("Erkennen", p.erkennen)
            zeile("Dauer", p.dauer)
            zeile("Verhalten", p.tun)
        }
    }

    private func zeile(_ titel: String, _ text: String) -> some View {
        (Text("\(titel): ").foregroundColor(Theme.textMuted) + Text(text)).font(.system(size: 14))
    }

    private func punkt(_ p: Lawinenwissen.Punkt) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(p.titel).font(.system(size: 15, weight: .semibold))
            Text(p.text).font(.system(size: 14)).foregroundStyle(Theme.text.opacity(0.85))
        }
    }

    private func liste(_ titel: String, _ punkte: [Lawinenwissen.Punkt], einleitung: String? = nil) -> some View {
        Flaeche {
            VStack(alignment: .leading, spacing: 12) {
                Ueberschrift(titel)
                if let e = einleitung { Text(e).font(.system(size: 14)) }
                ForEach(punkte, id: \.self) { punkt($0) }
            }
        }
    }
}
