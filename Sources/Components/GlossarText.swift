import SwiftUI

extension Glossar {
    /// Glossar aus dem App-Paket (einmal geladen)
    static let app: Glossar? = {
        guard let url = Bundle.main.url(forResource: "glossar", withExtension: "json"),
              let d = try? Data(contentsOf: url) else { return nil }
        return Glossar.laden(aus: d)
    }()
}

/// Berichtstext, in dem Fachbegriffe markiert sind. Tippen oder länger draufhalten zeigt die Erklärung,
/// am Mac reicht es, mit der Maus kurz darauf zu bleiben.
struct GlossarText: View {
    let text: String
    var groesse: CGFloat = 15
    var gewicht: Font.Weight = .regular
    var farbe: Color = Theme.text

    var body: some View {
        if let g = Glossar.app {
            VStack(alignment: .leading, spacing: groesse * 0.6) {
                ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, absatz in
                    if absatz.trimmingCharacters(in: .whitespaces).isEmpty {
                        EmptyView()
                    } else {
                        Fluss(abstand: groesse * 0.28, zeilenabstand: groesse * 0.22) {
                            ForEach(Array(Self.gruppen(g.teile(absatz)).enumerated()), id: \.offset) { _, gruppe in
                                HStack(spacing: 0) {
                                    ForEach(Array(gruppe.enumerated()), id: \.offset) { _, teil in
                                        switch teil {
                                        case let .text(s):
                                            Text(s).font(.system(size: groesse, weight: gewicht)).foregroundStyle(farbe)
                                        case let .begriff(w, b):
                                            BegriffWort(wort: w, begriff: b, groesse: groesse, gewicht: gewicht, farbe: farbe)
                                        }
                                    }
                                }
                                .fixedSize()
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(text).font(.system(size: groesse, weight: gewicht)).foregroundStyle(farbe)
        }
    }

    /// Wörter mit allem, was ohne Leerzeichen daran hängt (Satzzeichen, Klammern), als eine Gruppe.
    /// So bricht die Zeile nie zwischen einem Begriff und seinem Punkt um.
    static func gruppen(_ teile: [Glossar.Teil]) -> [[Glossar.Teil]] {
        var out: [[Glossar.Teil]] = []
        var aktuell: [Glossar.Teil] = []
        func abschliessen() { if !aktuell.isEmpty { out.append(aktuell); aktuell = [] } }
        for teil in teile {
            switch teil {
            case .begriff:
                aktuell.append(teil)
            case let .text(s):
                var wort = ""
                for z in s {
                    if z.isWhitespace {
                        if !wort.isEmpty { aktuell.append(.text(wort)); wort = "" }
                        abschliessen()
                    } else {
                        wort.append(z)
                    }
                }
                if !wort.isEmpty { aktuell.append(.text(wort)) }
            }
        }
        abschliessen()
        return out
    }
}

/// Ein erklärter Begriff im Text: gepunktet unterstrichen, öffnet ein Fenster mit der Erklärung.
struct BegriffWort: View {
    let wort: String
    let begriff: Glossar.Begriff
    var groesse: CGFloat = 15
    var gewicht: Font.Weight = .regular
    var farbe: Color = Theme.text
    @State private var zeigen = false
    #if targetEnvironment(macCatalyst)
    @State private var perMaus = false
    @State private var mausAufKarte = false
    @State private var mausZaehler = 0
    #endif

    var body: some View {
        basis
        #if targetEnvironment(macCatalyst)
            // Mac: mit der Maus kurz auf dem Wort bleiben öffnet dieselbe Karte wie am iPhone
            .onHover { drauf in
                mausZaehler += 1
                let stand = mausZaehler
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: drauf ? 400_000_000 : 450_000_000)
                    guard stand == mausZaehler else { return }
                    if drauf, !zeigen { perMaus = true; zeigen = true }
                    if !drauf, perMaus, !mausAufKarte { zeigen = false; perMaus = false }
                }
            }
            .onChange(of: zeigen) { _, offen in if !offen { perMaus = false } }
        #endif
            .popover(isPresented: $zeigen, arrowEdge: .bottom) {
                BegriffKarte(begriff: begriff)
                    .presentationCompactAdaptation(.popover)
                    .presentationBackground(Theme.surface)
                #if targetEnvironment(macCatalyst)
                    .onHover { drin in
                        mausAufKarte = drin
                        if !drin && perMaus {
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 400_000_000)
                                if !mausAufKarte && perMaus { zeigen = false; perMaus = false }
                            }
                        }
                    }
                #endif
            }
    }

    private var basis: some View {
        Text(wort)
            .font(.system(size: groesse, weight: gewicht))
            .foregroundStyle(farbe)
            .underline(true, pattern: .dot, color: Theme.accent)
            .contentShape(Rectangle())
            .onTapGesture { zeigen = true }
            .onLongPressGesture(minimumDuration: 0.35, maximumDistance: 12) { zeigen = true }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Erklärung zu \(begriff.titel)")
    }

    /// Kurzfassung für den Hinweis am Mac, wenn die Maus auf dem Wort bleibt
    static func kurz(_ b: Glossar.Begriff) -> String {
        let erster = b.text.first ?? ""
        let text = erster.count > 280 ? String(erster.prefix(277)) + " …" : erster
        return "\(b.titel): \(text)"
    }
}

/// Fenster mit der Erklärung, scrollt bei langen Texten
struct BegriffKarte: View {
    let begriff: Glossar.Begriff

    var body: some View {
        ViewThatFits(in: .vertical) {
            BegriffInhalt(begriff: begriff).frame(width: 320, alignment: .leading)
            ScrollView { BegriffInhalt(begriff: begriff).frame(width: 320, alignment: .leading) }
        }
        .frame(width: 320)
        .frame(maxHeight: 480)
        .background(Theme.surface)
        .preferredColorScheme(.dark)
    }
}

/// Überschrift, Erklärung, Bild, Quelle
struct BegriffInhalt: View {
    let begriff: Glossar.Begriff

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(begriff.titel)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(begriff.text.enumerated()), id: \.offset) { _, absatz in
                Text(absatz)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.text.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let s = begriff.bild, let url = URL(string: s) {
                AsyncImage(url: url) { bild in
                    bild.resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusS, style: .continuous))
                } placeholder: {
                    RoundedRectangle(cornerRadius: Theme.radiusS, style: .continuous)
                        .fill(Theme.surfaceDim)
                        .frame(height: 150)
                }
                .frame(maxHeight: 200)
            }
            Text("Quelle: Glossar der Europäischen Lawinenwarndienste (EAWS)")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textMuted)
        }
        .padding(16)
    }
}

/// Name eines Lawinenproblems; mit Erklärung, wenn das Glossar eine hat
struct ProblemName: View {
    let typ: String
    var body: some View {
        if let b = Glossar.app?.problem(typ) {
            BegriffWort(wort: Lawine.problemName(typ), begriff: b, groesse: 16, gewicht: .semibold)
        } else {
            Text(Lawine.problemName(typ)).font(.system(size: 16, weight: .semibold))
        }
    }
}

/// Fließtext aus einzelnen Wortgruppen mit Zeilenumbruch
struct Fluss: Layout {
    var abstand: CGFloat = 4
    var zeilenabstand: CGFloat = 3

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        anordnen(breite: proposal.width ?? .infinity, subviews).groesse
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let lage = anordnen(breite: bounds.width, subviews).punkte
        for (i, p) in lage.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }

    private func anordnen(breite: CGFloat, _ subviews: Subviews) -> (punkte: [CGPoint], groesse: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, zeile: CGFloat = 0, weitestes: CGFloat = 0
        var punkte: [CGPoint] = []
        for s in subviews {
            let g = s.sizeThatFits(.unspecified)
            if x > 0 && x + g.width > breite {
                x = 0
                y += zeile + zeilenabstand
                zeile = 0
            }
            punkte.append(CGPoint(x: x, y: y))
            weitestes = max(weitestes, x + g.width)
            x += g.width + abstand
            zeile = max(zeile, g.height)
        }
        return (punkte, CGSize(width: breite.isFinite ? breite : weitestes, height: y + zeile))
    }
}

/// Alle Begriffe zum Nachschlagen, mit Suche
struct GlossarListe: View {
    @State private var suche = ""

    private var treffer: [Glossar.Begriff] {
        let alle = Glossar.app?.liste ?? []
        let s = Tour.normalisiere(suche.trimmingCharacters(in: .whitespaces))
        guard !s.isEmpty else { return alle }
        return alle.filter { Tour.normalisiere($0.titel).contains(s) || Tour.normalisiere($0.text.joined(separator: " ")).contains(s) }
    }

    var body: some View {
        List(treffer) { b in
            NavigationLink {
                ScrollView { BegriffInhalt(begriff: b).frame(maxWidth: 560, alignment: .leading) }
                    .background(Theme.surface)
                    .navigationTitle(b.titel)
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(b.titel).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(b.text.first ?? "").font(.system(size: 13)).foregroundStyle(Theme.textMuted).lineLimit(2)
                }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        .searchable(text: $suche, prompt: "Begriff suchen")
        .navigationTitle("Begriffe erklärt")
    }
}
