import SwiftUI

/// With no file open: the dark panel, a sheet lit up in the dots, and a place to drop.
struct Welcome: View {
    let reader: Reader
    let isTargeted: Bool

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Dots(isTargeted: isTargeted)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: -6) {
                    ForEach(isTargeted ? ["Let go"] : ["Drop your", "files here"], id: \.self) { Text($0) }
                }
                .font(.wide(50, .black))
                .tracking(-1.5)
                .fixedSize()
                .accessibilityElement(children: .combine)
                Text("Markdown, PDF, Excel, CSV, Word, books, images and code").font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                HStack(spacing: 8) {
                    Button("Open file") { reader.openPanel() }.buttonStyle(Pill(tone: .hot))
                    Button("New file") { reader.create() }.buttonStyle(Pill(tone: .ghost))
                    ForEach(reader.recents.prefix(3), id: \.self) { url in
                        Button { reader.open(url) } label: { Text(url.lastPathComponent).truncationMode(.middle).frame(maxWidth: 150).fixedSize() }
                            .buttonStyle(Pill(tone: .ghost))
                            .help(url.path)
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(40)
        }
        .background(Palette.panel)
        .clipShape(.rect(cornerRadius: 44, style: .continuous))
        .padding([.horizontal, .bottom], 14)
        .animation(.liquid, value: isTargeted)
    }
}

private struct Dots: View {
    let isTargeted: Bool
    @State private var finger: CGPoint?
    @State private var warmth = 0.0

    var body: some View {
        Mesh(finger: finger ?? .zero, warmth: warmth, glow: isTargeted ? 1 : 0)
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    if finger == nil { finger = point }
                    withAnimation(.spring(duration: 0.3, bounce: 0.2)) { finger = point; warmth = 1 }
                case .ended:
                    withAnimation(.easeOut(duration: 0.6)) { warmth = 0 }
                }
            }
            .accessibilityHidden(true)
    }
}

private struct Mesh: View, Animatable {
    var finger: CGPoint
    var warmth: Double
    var glow: Double

    var animatableData: AnimatablePair<CGPoint.AnimatableData, AnimatablePair<Double, Double>> {
        get { .init(finger.animatableData, .init(warmth, glow)) }
        set { (finger.animatableData, warmth, glow) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

    var body: some View {
        Canvas { context, size in
            let step = 25.0, columns = Int((size.width - 30) / step), rows = Int((size.height - 30) / step)
            let left = (size.width - Double(columns - 1) * step) / 2, top = (size.height - Double(rows - 1) * step) / 2
            // The sheet takes 13 x 17 dots at the top right, with a folded corner and three lines of text.
            let originColumn = columns - 16, originRow = 2
            for row in 0..<max(0, rows) {
                for column in 0..<max(0, columns) {
                    let x = left + Double(column) * step, y = top + Double(row) * step
                    let c = column - originColumn, r = row - originRow
                    var heat = 0.0
                    if (0...12).contains(c), (0...16).contains(r), c - r <= 8 {
                        let isFold = c >= 9 && r <= 4, isText = [7, 10].contains(r) && (3...9).contains(c) || r == 13 && (3...6).contains(c)
                        if !isText, !isFold || c - r == 8 || r == 4 || c == 9 { heat = 0.16 + 0.8 * Double(c + 16 - r) / 28 + glow * 0.2 }
                    }
                    let distance = hypot(x - finger.x, y - finger.y)
                    heat = min(1, max(heat, warmth * exp(-distance * distance / 7000)))
                    let isHot = heat > 0.12
                    let radius = isHot ? 2.5 + heat * 8 : 1.4
                    let color = isHot ? Palette.heat[min(4, Int(heat * 5))] : Color.white.opacity(0.2)
                    context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
                }
            }
        }
    }
}
