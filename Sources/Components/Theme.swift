import SwiftUI

/// Farben und Schrift aus replica/design/tokens.json (Rollen nach dem Vorbild der First-Chair-Bildsprache).
enum Theme {
    static let bg = Color(hex: 0x0B0B0D)
    static let surface = Color(hex: 0x17181C)
    static let surfaceDim = Color(hex: 0x1F2025)
    static let border = Color.white.opacity(0.10)
    static let borderStark = Color.white.opacity(0.18)
    static let text = Color(hex: 0xF5F5F7)
    static let textMuted = Color(hex: 0x8E8E93)
    static let textFaint = Color(hex: 0x7C7C82)
    static let accent = Color(hex: 0x7FD4FF)
    static let onAccent = Color(hex: 0x0B0B0D)
    static let danger = Color(hex: 0xFF453A)
    static let warning = Color(hex: 0xFFB340)
    static let success = Color(hex: 0x30D158)

    static func eaws(_ s: Int) -> Color {
        switch s {
        case 1: return Color(hex: 0xCCFF66)
        case 2: return Color(hex: 0xFFFF00)
        case 3: return Color(hex: 0xFF9900)
        case 4: return Color(hex: 0xFF0000)
        case 5: return Color(hex: 0x8B0000)
        default: return Color(hex: 0x3A3B40)
        }
    }

    static func onEaws(_ s: Int) -> Color { s == 5 || s == 0 ? .white : Color(hex: 0x0B0B0D) }

    static func ampel(_ a: Ampel) -> Color {
        switch a {
        case .gruen: return success
        case .gelb: return warning
        case .rot: return danger
        case .grau: return textFaint
        }
    }

    /// Farben der Neigungsklassen (unter 30, 30–35, 35–40, 40–45, ab 45 Grad)
    static func neigung(_ klasse: Int) -> Color {
        switch klasse {
        case 0: return Color(hex: 0x7FD4FF)
        case 1: return Color(hex: 0xFFD60A)
        case 2: return Color(hex: 0xFF9F0A)
        case 3: return Color(hex: 0xFF453A)
        default: return Color(hex: 0xBF5AF2)
        }
    }

    /// Farben der Schwierigkeit (Klasse aus der Bewertung von bergsteigen.com)
    static func schwierigkeit(_ k: Int) -> Color {
        switch k {
        case 1: return Color(hex: 0x30D158)   // grün: 1 bis 1-2
        case 2: return Color(hex: 0x0A84FF)   // blau: 2
        case 3: return Color(hex: 0xFF9F0A)   // orange: 2-3 bis 3
        case 4: return Color(hex: 0xFF453A)   // rot: 3-4 bis 4
        case 5: return Color(hex: 0xBF5AF2)   // violett: ab 4-5
        default: return Color(hex: 0x8E8E93)
        }
    }

    /// Linienfarben für Tracks auf dem Satellitenbild: flache Abschnitte weiß statt hellblau, damit sie sich vom Schnee abheben.
    static func neigungLinie(_ klasse: Int) -> Color {
        klasse == 0 ? Color.white : neigung(klasse)
    }

    static let radiusS: CGFloat = 10
    static let radiusM: CGFloat = 16
    static let radiusL: CGFloat = 24
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

extension Font {
    static let caption0 = Font.system(size: 12, weight: .semibold)
    static let zahlGross = Font.system(size: 48, weight: .bold, design: .default).monospacedDigit()
    static let zahlMittel = Font.system(size: 28, weight: .bold).monospacedDigit()
}

/// Großbuchstaben-Beschriftung über Abschnitten
struct Ueberschrift: View {
    let text: String
    var farbe: Color = Theme.textMuted
    init(_ text: String, farbe: Color = Theme.textMuted) { self.text = text; self.farbe = farbe }
    var body: some View {
        Text(text.uppercased())
            .font(.caption0)
            .tracking(1.0)
            .foregroundStyle(farbe)
    }
}

/// Glas-Karte mit feiner Kante oben, wie die Karten im Vorbild
struct GlasKarte<Inhalt: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var inhalt: () -> Inhalt
    var body: some View {
        inhalt()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.radiusL, style: .continuous))
            .background(Theme.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.radiusL, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusL, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 20, y: 10)
    }
}

/// Fläche für Abschnitte in Listen und Detailseiten
struct Flaeche<Inhalt: View>: View {
    @ViewBuilder var inhalt: () -> Inhalt
    var body: some View {
        inhalt()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusM, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct PrimaerKnopf: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.accent, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct SekundaerKnopf: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.surfaceDim, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}
