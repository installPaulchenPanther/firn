import SwiftUI

/// Gefahrenstufe als farbiges Quadrat mit Zahl (EAWS-Farben)
struct StufenSymbol: View {
    let stufe: Int
    var groesse: CGFloat = 28
    var body: some View {
        Text(stufe > 0 ? "\(stufe)" : "–")
            .font(.system(size: groesse * 0.55, weight: .heavy).monospacedDigit())
            .foregroundStyle(Theme.onEaws(stufe))
            .frame(width: groesse, height: groesse)
            .background(Theme.eaws(stufe), in: RoundedRectangle(cornerRadius: groesse * 0.22, style: .continuous))
            .accessibilityLabel("Gefahrenstufe \(stufe), \(Lawine.stufenName(stufe))")
    }
}

/// Stufe mit Wort, z. B. [3] Erheblich
struct StufenZeile: View {
    let stufe: Int
    var body: some View {
        HStack(spacing: 8) {
            StufenSymbol(stufe: stufe, groesse: 24)
            Text(Lawine.stufenName(stufe))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.text)
        }
    }
}

/// Zweigeteiltes Berg-Symbol: Stufe oberhalb und unterhalb der Höhengrenze (wie im EAWS-Bericht)
struct HoehenStufenSymbol: View {
    let oben: Int
    let unten: Int
    var grenze: Double?
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                BergForm().fill(Theme.eaws(unten))
                BergForm().fill(Theme.eaws(oben)).mask(
                    VStack(spacing: 0) { Rectangle(); Color.clear }
                )
                if grenze != nil {
                    Rectangle().fill(Theme.bg).frame(height: 1.5)
                }
            }
            .frame(width: 44, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                if let g = grenze, oben != unten {
                    Text("über \(Int(g)) m: \(oben)").font(.system(size: 13, weight: .semibold))
                    Text("darunter: \(unten)").font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                } else {
                    Text("alle Höhen: \(oben)").font(.system(size: 13, weight: .semibold))
                }
            }
            .foregroundStyle(Theme.text)
        }
    }
}

struct BergForm: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.minY + r.height * 0.12))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.55, y: r.minY + r.height * 0.38))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.70, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Ampel-Kapsel (Prüfung oder Risiko)
struct AmpelKapsel: View {
    let text: String
    let farbe: Color
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(farbe).frame(width: 7, height: 7)
            Text(text).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(farbe.opacity(0.16), in: Capsule())
        .overlay(Capsule().strokeBorder(farbe.opacity(0.45), lineWidth: 1))
    }
}

/// Expositionsrose mit acht Sektoren
struct ExpositionsRose: View {
    let aktiv: Set<String>      // EAWS-Codes N, NE, ...
    var farbe: Color = Theme.accent
    var markierung: Double? = nil  // eigene Exposition in Grad
    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    let code = Geo.eawsCodes[i]
                    SektorForm(index: i)
                        .fill(aktiv.contains(code) ? farbe.opacity(0.9) : Theme.surfaceDim)
                    SektorForm(index: i).stroke(Theme.bg, lineWidth: 1.5)
                }
                if let m = markierung {
                    let w = (m - 90) * .pi / 180
                    Path { p in
                        p.move(to: c)
                        p.addLine(to: CGPoint(x: c.x + cos(w) * r * 1.05, y: c.y + sin(w) * r * 1.05))
                    }
                    .stroke(Theme.text, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
                Text("N").font(.system(size: max(8, r * 0.28), weight: .bold))
                    .foregroundStyle(Theme.textMuted)
                    .position(x: c.x, y: c.y - r - max(8, r * 0.28) * 0.7)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(.top, 8)
        .accessibilityLabel("Expositionen: " + aktiv.map { Geo.deutschAusEAWS($0) }.joined(separator: ", "))
    }
}

struct SektorForm: Shape {
    let index: Int
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        let rad = min(r.width, r.height) / 2
        let mitte = Double(index) * 45 - 90
        var p = Path()
        p.move(to: c)
        p.addArc(center: c, radius: rad, startAngle: .degrees(mitte - 22.5), endAngle: .degrees(mitte + 22.5), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Kennzahl mit Beschriftung, z. B. 1.240 hm / Aufstieg
struct Kennzahl: View {
    let wert: String
    let titel: String
    var symbol: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if let s = symbol { Image(systemName: s).font(.system(size: 11, weight: .semibold)) }
                Text(titel.uppercased()).font(.caption0).tracking(0.8)
            }
            .foregroundStyle(Theme.textMuted)
            Text(wert)
                .font(.system(size: 20, weight: .bold).monospacedDigit())
                .foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Lawinenproblem mit Symbol, Rose und Höhe
struct ProblemZeile: View {
    let problem: Lawinenproblem
    var betrifftMich: Bool? = nil
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ExpositionsRose(aktiv: Set(problem.aspects ?? []), farbe: Theme.warning)
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: Lawine.symbol(problem.problemType))
                    Text(Lawine.problemName(problem.problemType)).font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(Theme.text)
                Text(([(problem.aspects ?? []).map { Geo.deutschAusEAWS($0) }.joined(separator: " · "),
                       Lawine.hoehenText(problem.elevation),
                       Lawine.zeitText(problem.validTimePeriod)].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: ", "))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textMuted)
            }
            Spacer(minLength: 0)
            if let b = betrifftMich {
                Text(b ? "BETRIFFT DICH" : "NICHT HIER")
                    .font(.system(size: 10, weight: .bold)).tracking(0.6)
                    .foregroundStyle(b ? Theme.onAccent : Theme.textMuted)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(b ? Theme.warning : Theme.surfaceDim, in: Capsule())
            }
        }
    }
}
