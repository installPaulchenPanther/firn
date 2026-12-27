import SwiftUI

/// Inhalt des Widgets, ohne WidgetKit, damit er sich auch am Mac als Bild prüfen lässt.
struct WidgetInhalt: View {
    let stand: WidgetStand
    let problem: WidgetProblem?
    var breit = false

    private var ampel: Color { Theme.ampel(Ampel(rawValue: stand.ampel) ?? .grau) }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    WidgetStufe(stufe: stand.stufe, groesse: 22)
                    Text(Lawine.stufenName(stand.stufe)).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                Text("\(Int(stand.neigung.rounded()))°")
                    .font(.system(size: 42, weight: .bold).monospacedDigit()).foregroundStyle(ampel)
                Text(WidgetText.ort(stand)).font(.system(size: 14, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Text(WidgetText.zeit(stand, problem)).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(problem == nil ? Theme.textMuted : Theme.warning).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if breit {
                VStack(alignment: .leading, spacing: 6) {
                    Text(stand.regionName).font(.system(size: 13, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                    if stand.stufe > 0 {
                        Text(stand.unguenstig ? "Ungünstig: \(PunktUrteil.aufzaehlung(stand.probleme))" : "Kein gemeldetes Problem trifft Höhe und Richtung")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(stand.unguenstig ? Theme.warning : Theme.textMuted)
                            .lineLimit(3).minimumScaleFactor(0.8)
                        Text("Richtwert \(Int(stand.richtwert))°").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                    } else {
                        Text("Kein Lawinenbericht").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                    }
                    Spacer(minLength: 0)
                    Text(WidgetText.bericht(stand)).font(.system(size: 11)).foregroundStyle(Theme.textMuted).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(Theme.text)
    }
}

struct WidgetStufe: View {
    let stufe: Int
    let groesse: CGFloat
    var body: some View {
        Text(stufe > 0 ? "\(stufe)" : "–")
            .font(.system(size: groesse * 0.6, weight: .heavy))
            .foregroundStyle(Theme.onEaws(stufe))
            .frame(width: groesse, height: groesse)
            .background(Theme.eaws(stufe), in: RoundedRectangle(cornerRadius: groesse * 0.22, style: .continuous))
            .accessibilityLabel("Gefahrenstufe \(stufe)")
    }
}

/// Solange noch nie gemessen wurde
struct WidgetLeer: View {
    let problem: WidgetProblem?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "location.slash").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.accent)
            Text(problem == .keineFreigabe ? "Standort erlauben" : "Noch kein Standort").font(.system(size: 15, weight: .bold))
            Text(problem == .keineFreigabe ? "Firn öffnen und das Standortsymbol antippen." : "Antippen öffnet die Karte.")
                .font(.system(size: 12)).foregroundStyle(Theme.textMuted).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum WidgetText {
    static func ort(_ s: WidgetStand) -> String {
        Geo.hoehenText(Int(s.hoehe.rounded())) + " · " + (s.neigung < Punktbericht.flach ? "flach" : Geo.sektor(s.exposition))
    }

    /// Uhrzeit der Messung, an anderen Tagen mit Datum
    static func zeit(_ s: WidgetStand, _ p: WidgetProblem?) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_AT")
        f.timeZone = TimeZone(identifier: "Europe/Vienna")
        f.dateFormat = Calendar.current.isDateInToday(s.zeit) ? "HH:mm" : "d.M. HH:mm"
        let t = f.string(from: s.zeit)
        return p == nil ? "Gemessen \(t)" : "Letzter Stand \(t)"
    }

    static func bericht(_ s: WidgetStand) -> String {
        guard let t = s.berichtTag else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_AT")
        f.timeZone = TimeZone(identifier: "Europe/Vienna")
        f.dateFormat = "EE d.M."
        return "Bericht für \(f.string(from: t))"
    }
}
