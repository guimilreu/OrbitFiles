// Draws the app icon: a sheet with dots in orbit around it, hotter as they come closer.
// Usage: swift scripts/make-icon.swift Resources/AppIcon.icns [docs/icon.png]
import AppKit

func draw(_ pixels: Int) -> Data {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(pixels) / 1024
    context.scaleBy(x: k, y: k)
    func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    let shape = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12 * k), blur: 28 * k, color: color(0, 0.32))
    context.addPath(shape)
    context.setFillColor(color(0x15181F))
    context.fillPath()
    context.restoreGState()
    context.addPath(shape)
    context.clip()
    let gradient = CGGradient(colorsSpace: nil, colors: [color(0x353E4C), color(0x15181F)] as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Small sizes get fewer and bigger dots.
    let count = pixels <= 32 ? 10 : pixels <= 64 ? 14 : 18
    let ramp: [UInt32] = [0xBE2864, 0xF03E30, 0xFF6A26, 0xFF8A3D, 0xFFB03A]
    let tilt = CGFloat.pi / 7
    func ring(isFront: Bool) {
        for index in 0..<count {
            let angle = 2 * CGFloat.pi * (CGFloat(index) + 0.5) / CGFloat(count)
            guard (sin(angle) < 0) == isFront else { continue }
            let near = (1 - sin(angle)) / 2
            let x = 335 * cos(angle), y = 138 * sin(angle)
            let center = CGPoint(x: 512 + x * cos(tilt) - y * sin(tilt), y: 512 + x * sin(tilt) + y * cos(tilt))
            let radius = (12 + 27 * near) * (count == 18 ? 1 : count == 14 ? 1.35 : 1.6)
            // A dark rim keeps the dots apart from the sheet they pass over.
            if isFront {
                let rim = radius + 13
                context.setFillColor(color(0x20262F))
                context.fillEllipse(in: CGRect(x: center.x - rim, y: center.y - rim, width: rim * 2, height: rim * 2))
            }
            context.setFillColor(color(ramp[min(ramp.count - 1, Int(near * CGFloat(ramp.count)))]))
            context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        }
    }
    ring(isFront: false)
    let left: CGFloat = -152, right: CGFloat = 152, top: CGFloat = 214, bottom: CGFloat = -214, fold: CGFloat = 104, round: CGFloat = 46
    context.saveGState()
    context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.1, d: 1, tx: 512, ty: 512))
    let sheet = CGMutablePath()
    sheet.move(to: CGPoint(x: left + round, y: top))
    sheet.addLine(to: CGPoint(x: right - fold, y: top))
    sheet.addLine(to: CGPoint(x: right, y: top - fold))
    sheet.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: left, y: bottom), radius: round)
    sheet.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left, y: top), radius: round)
    sheet.addArc(tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: right, y: top), radius: round)
    sheet.closeSubpath()
    context.addPath(sheet)
    context.setFillColor(color(0xFFFFFF))
    context.fillPath()
    // The folded corner.
    let corner = CGMutablePath()
    corner.move(to: CGPoint(x: right - fold, y: top))
    corner.addArc(tangent1End: CGPoint(x: right - fold, y: top - fold), tangent2End: CGPoint(x: right, y: top - fold), radius: 34)
    corner.addLine(to: CGPoint(x: right, y: top - fold))
    corner.closeSubpath()
    context.addPath(corner)
    context.setFillColor(color(0xBFC6D2))
    context.fillPath()
    // Two lines of text, where there is room for them.
    if pixels > 64 {
        context.setFillColor(color(0x20262F))
        for (y, width) in [(CGFloat(82), CGFloat(120)), (CGFloat(14), CGFloat(190))] {
            context.addPath(CGPath(roundedRect: CGRect(x: left + 54, y: y, width: width, height: 34), cornerWidth: 17, cornerHeight: 17, transform: nil))
        }
        context.fillPath()
    }
    context.restoreGState()
    ring(isFront: true)
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
if CommandLine.arguments.count > 2 { try draw(256).write(to: URL(fileURLWithPath: CommandLine.arguments[2])) }
let set = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", output.path]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
