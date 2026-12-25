import AppKit
import SwiftUI

/// The same colors as page.css: a clean background, one dark shape, and heat only on what is chosen.
enum Palette {
    static let back = pair(0xFFFFFF, 0x0C0E13)
    static let ink = pair(0x15181F, 0xF3F4F7)
    static let onInk = pair(0xFFFFFF, 0x15181F)
    static let soft = pair(0x59606D, 0xA0A7B4)
    static let text = pair(0x2B303A, 0xD3D7DF)
    static let mark = pair(0xC2540A, 0xFF8A3D)
    static let code = pair(0x7A3FE0, 0xC9A2FF)
    static let mist = pair(0xF1F2F5, 0x1A1D25)
    static let mistHover = pair(0xE6E8ED, 0x262A34)
    static let panel = pair(0x15181F, 0x1A1D25)
    static let hot = solid(0xFF8A3D)
    static let hotOnInk = pair(0xFF8A3D, 0xC2540A)
    static let onHot = solid(0x15181F)
    /// From cool to hot, like the finger in BetterTrackPad.
    static let heat: [Color] = [0xBE2864, 0xF03E30, 0xFF841C, 0xFFD054, 0xFFF6D2].map { solid($0) }

    static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { native($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light) })
    }
    private static func solid(_ hex: UInt32) -> Color { Color(nsColor: native(hex)) }
    private nonisolated static func native(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

extension Font {
    static func wide(_ size: CGFloat, _ weight: Weight = .bold) -> Font { .system(size: size, weight: weight).width(.expanded) }
}

extension Animation {
    static let liquid = Animation.spring(duration: 0.42, bounce: 0.3)
}

/// The button of the app: a full pill. With only an icon, a circle.
struct Pill: ButtonStyle {
    enum Tone { case hot, dark, mist, ghost }
    var tone = Tone.mist
    var isRound = false
    @State private var isHovered = false

    private var colors: (Color, Color) {
        switch tone {
        case .hot: (Palette.hot, Palette.onHot)
        case .dark: (Palette.ink, Palette.onInk)
        case .mist: (isHovered ? Palette.mistHover : Palette.mist, Palette.ink)
        case .ghost: (.white.opacity(isHovered ? 0.2 : 0.11), .white)
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, isRound ? 0 : 15)
            .frame(width: isRound ? 36 : nil, height: 36)
            .foregroundStyle(colors.1)
            .background(colors.0, in: .capsule)
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.liquid, value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}
