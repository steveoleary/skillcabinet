// Draws the app icon: a filing cabinet with its top drawer open and a skill card in it.
// Usage: swift scripts/make-icon.swift <out-dir>   (writes the AppIcon.appiconset into it)
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Sources/SkillCabinet/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func draw(size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * s, y: y * s, width: w * s, height: h * s) }

    // Background tile (macOS icon grid: 824pt square inset 100pt).
    let tile = NSBezierPath(roundedRect: r(100, 100, 824, 824), xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: color(0x2D3A8C), ending: color(0x6C4BD8))!.draw(in: tile, angle: 90)

    // Cabinet body with a soft shadow.
    let shadow = NSShadow()
    shadow.shadowColor = color(0x000000, 0.35)
    shadow.shadowBlurRadius = 30 * s
    shadow.shadowOffset = NSSize(width: 0, height: -14 * s)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    let body = NSBezierPath(roundedRect: r(272, 190, 480, 600), xRadius: 36 * s, yRadius: 36 * s)
    NSGradient(starting: color(0xF2C38B), ending: color(0xD9935A))!.draw(in: body, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Two closed drawers.
    for y: CGFloat in [226, 410] {
        let drawer = NSBezierPath(roundedRect: r(306, y, 412, 150), xRadius: 20 * s, yRadius: 20 * s)
        color(0xE7A96D).setFill(); drawer.fill()
        color(0xB86F3A, 0.6).setStroke(); drawer.lineWidth = 5 * s; drawer.stroke()
        let handle = NSBezierPath(roundedRect: r(452, y + 62, 120, 26), xRadius: 13 * s, yRadius: 13 * s)
        color(0x6B3E1E).setFill(); handle.fill()
    }

    // Open top drawer: the cavity, then the drawer front pulled towards us.
    let cavity = NSBezierPath(roundedRect: r(306, 594, 412, 160), xRadius: 20 * s, yRadius: 20 * s)
    color(0x5A3418).setFill(); cavity.fill()

    // Skill cards standing in the drawer.
    let cards: [(CGFloat, CGFloat, UInt32)] = [(340, 0, 0xFFFFFF), (420, 0, 0xFFF4D6), (500, 0, 0xFFFFFF), (580, 0, 0xE8F0FF)]
    for (index, card) in cards.enumerated() {
        let height: CGFloat = index == 1 ? 250 : 190
        let rect = r(card.0, 640, 104, height)
        let path = NSBezierPath(roundedRect: rect, xRadius: 12 * s, yRadius: 12 * s)
        color(card.2).setFill(); path.fill()
        color(0x000000, 0.12).setStroke(); path.lineWidth = 3 * s; path.stroke()
        // A tab on top of each card.
        let tab = NSBezierPath(roundedRect: r(card.0 + 14, 640 + height - 22, 46, 34), xRadius: 8 * s, yRadius: 8 * s)
        color(index == 1 ? 0xFFB020 : 0x8FA6FF).setFill(); tab.fill()
    }
    // A sparkle on the raised card.
    let star = NSBezierPath()
    let cx = 472 * s, cy = 790 * s, big = 34 * s, small = 9 * s
    for i in 0..<8 {
        let angle = CGFloat(i) * .pi / 4 + .pi / 2
        let radius = i % 2 == 0 ? big : small
        let point = CGPoint(x: cx + cos(angle) * radius, y: cy + sin(angle) * radius)
        if i == 0 { star.move(to: point) } else { star.line(to: point) }
    }
    star.close()
    color(0xFFB020).setFill(); star.fill()

    let front = NSBezierPath(roundedRect: r(286, 560, 452, 112), xRadius: 22 * s, yRadius: 22 * s)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSGradient(starting: color(0xF6CB97), ending: color(0xE3A066))!.draw(in: front, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    let handle = NSBezierPath(roundedRect: r(452, 602, 120, 28), xRadius: 14 * s, yRadius: 14 * s)
    color(0x6B3E1E).setFill(); handle.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try draw(size: CGFloat(pixels)).write(to: outDir.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: outDir.appendingPathComponent("Contents.json"))
print("wrote \(images.count) icons to \(outDir.path)")
