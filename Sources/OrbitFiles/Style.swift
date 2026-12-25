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
    static let read = solid(0xFFAB2E)
    static let number = pair(0xC2255C, 0xFF7D9C)
    /// Behind the pages of a PDF, which are white in both looks.
    static let canvas = pair(0xE6E8ED, 0x1A1D25)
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

/// The sign of each kind of file, for its tab.
extension Kind {
    var symbol: String {
        switch self {
        case .markdown: "number"
        case .table, .workbook: "tablecells.fill"
        case .json: "curlybraces"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .svg, .image: "photo.fill"
        case .pdf: "doc.richtext.fill"
        case .word, .rich: "text.alignleft"
        case .book: "book.fill"
        case .notebook: "flask.fill"
        }
    }

    /// Bright on the dark pill of the light look, deep on the light pill of the dark one.
    var color: Color {
        switch self {
        case .markdown: Palette.pair(0xFF8A3D, 0xC2540A)
        case .table, .workbook: Palette.pair(0x2FD587, 0x0B8A4F)
        case .json: Palette.pair(0xFFD054, 0x9A6B00)
        case .code: Palette.pair(0xB98AFF, 0x7A3FE0)
        case .svg, .image: Palette.pair(0xFF7DB8, 0xC2255C)
        case .pdf: Palette.pair(0xFF6B6D, 0xC9252D)
        case .word, .rich: Palette.pair(0x7D9DFF, 0x2F5BE0)
        case .book: Palette.pair(0xFFAB2E, 0xA85A00)
        case .notebook: Palette.pair(0x5CD6E8, 0x0B7C8E)
        }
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
