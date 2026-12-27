import WidgetKit
import SwiftUI
import AppIntents

@main
struct FirnWidgets: WidgetBundle {
    var body: some Widget { StandortWidget() }
}

struct StandortEintrag: TimelineEntry {
    let date: Date
    let stand: WidgetStand?
    let problem: WidgetProblem?
}

struct StandortAnbieter: TimelineProvider {
    func placeholder(in context: Context) -> StandortEintrag {
        StandortEintrag(date: Date(), stand: .beispiel, problem: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (StandortEintrag) -> Void) {
        completion(StandortEintrag(date: Date(), stand: context.isPreview ? .beispiel : WidgetStand.letzter, problem: nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StandortEintrag>) -> Void) {
        Task {
            let r = await StandortMessung.messen()
            // iOS entscheidet, wie oft es wirklich misst. Der Knopf misst sofort.
            let naechste = Date().addingTimeInterval(r.problem == nil ? 20 * 60 : 10 * 60)
            completion(Timeline(entries: [StandortEintrag(date: Date(), stand: r.stand, problem: r.problem)], policy: .after(naechste)))
        }
    }
}

/// Knopf im Widget: misst neu, ohne die App zu öffnen
struct NeuMessen: AppIntent {
    static var title: LocalizedStringResource = "Standort neu messen"
    func perform() async throws -> some IntentResult { .result() }
}

struct StandortWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "standort", provider: StandortAnbieter()) { e in
            StandortWidgetAnsicht(eintrag: e)
                .containerBackground(for: .widget) { Theme.bg }
                .widgetURL(URL(string: "firn://standort"))
        }
        .configurationDisplayName("Wo bin ich?")
        .description("Hangneigung, Höhe, Hangrichtung und Gefahrenstufe an deinem Standort.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct StandortWidgetAnsicht: View {
    let eintrag: StandortEintrag
    @Environment(\.widgetFamily) private var groesse

    var body: some View {
        switch groesse {
        case .accessoryInline:
            Text(eintrag.stand.map { "\(Int($0.neigung.rounded()))° · \(WidgetText.ort($0)) · Stufe \($0.stufe > 0 ? "\($0.stufe)" : "–")" } ?? "Firn: kein Standort")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text(eintrag.stand.map { "\(Int($0.neigung.rounded()))°" } ?? "–").font(.system(size: 20, weight: .bold))
                    Text(eintrag.stand.map { $0.stufe > 0 ? "St. \($0.stufe)" : "–" } ?? "").font(.system(size: 11, weight: .semibold))
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                if let s = eintrag.stand {
                    Text("\(Int(s.neigung.rounded()))°  \(WidgetText.ort(s))").font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(s.stufe > 0 ? "Stufe \(s.stufe), \(Lawine.stufenName(s.stufe))" : "Kein Bericht").font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(WidgetText.zeit(s, eintrag.problem)).font(.system(size: 12)).lineLimit(1)
                } else {
                    Text("Firn").font(.system(size: 15, weight: .bold))
                    Text("Noch kein Standort").font(.system(size: 13))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            if let s = eintrag.stand {
                WidgetInhalt(stand: s, problem: eintrag.problem, breit: groesse == .systemMedium)
                    .overlay(alignment: .topTrailing) {
                        Button(intent: NeuMessen()) {
                            Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accent)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Neu messen")
                        .offset(x: 6, y: -5)
                    }
            } else {
                WidgetLeer(problem: eintrag.problem)
            }
        }
    }
}
